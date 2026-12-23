require "ProjectALife/Core/ALifeProfiler"
require "ProjectALife/Core/ALifePerfLog"
require "ProjectALife/Core/ALifePerfLive"
ProjectALife = ProjectALife or {}

if ProjectALife.Perf ~= nil then return ProjectALife.Perf end

local Perf = {
    names = { "Ultra", "High", "Medium", "Low", "Minimal" },
    modes = { "Auto", "Ultra", "High", "Medium", "Low", "Minimal" },
    index = 1,
    mode = "auto",
    reason = nil,
    settings = {
        evalMs = 1000, smooth = 0.35, upFraction = 0.6, panicMs = 12, panicCount = 3,
        leaseMs = 5000, backoffMax = 4, backoffWindowMs = 120000, minSamples = 4,
        frameBudgetMs = 2, tickBudgetMs = 8, downSeconds = 10, upSeconds = 30,
        warmupSeconds = 60, warmupFast = 20, recoverSeconds = 180, stallMs = 1000,
    },
    knobs = {
        thinkBudget = { 24, 24, 20, 16, 12 },
        farIntervalMs = { 1500, 1800, 2400, 3500, 5000 },
        idleBeatScale = { 1, 1.25, 1.5, 2, 3 },
        footstepRefreshMs = { 250, 300, 400, 550, 800 },
        hordeFarIdleScale = { 1, 1, 1.5, 2, 3 },
        squareBudgetDivisor = { 1, 1, 1.5, 2, 3 },
    },
    budgets = {},
    budgetOrder = {},
    adapters = {},
    smoothedFrame = nil,
    smoothedTick = nil,
    history = {},
    overMs = 0,
    underMs = 0,
    goodMs = 0,
    warmUntilMs = nil,
    backoff = 1,
    lastDownAtMs = nil,
    lastUpAtMs = nil,
    lastEvalMs = nil,
    panicMark = 0,
    attached = false,
    metrics = { evals = 0, changes = 0, panics = 0, pinned = 0, lines = 0, warm = 0, stalls = 0, recovered = 0 },
}
ProjectALife.Perf = Perf

function Perf.nowMs()
    if type(Perf.adapters.nowMs) == "function" then return Perf.adapters.nowMs() end
    return ProjectALife.Profiler.nowMs()
end

function Perf.emit(text)
    if type(Perf.adapters.emit) == "function" then return Perf.adapters.emit(text) end
    print(text)
end

function Perf.side()
    return ProjectALife.Profiler.side()
end

function Perf.option(key, fallback, low, high)
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = type(vars) == "table" and tonumber(vars[key]) or nil
    if value == nil then return fallback end
    if value < low then return low end
    if value > high then return high end
    return value
end

function Perf.tier()
    return Perf.names[Perf.index]
end

function Perf.tierIndex()
    return Perf.index
end

function Perf.knob(name)
    local row = Perf.knobs[name]
    if row == nil then return nil end
    return row[Perf.index]
end

function Perf.scale(name)
    local row = Perf.knobs[name]
    if row == nil or row[1] == nil or row[1] == 0 then return 1 end
    return row[Perf.index] / row[1]
end

function Perf.background(uid)
    local loop = ProjectALife.DecisionLoop
    local lanes = loop ~= nil and loop.lanes or nil
    if type(lanes) ~= "table" or uid == nil or type(lanes.hot) ~= "table" or type(lanes.nearest2) ~= "table" then return false end
    local distance = lanes.nearest2[uid]
    if distance == nil or distance == math.huge or lanes.hot[uid] == true then return false end
    return true
end

function Perf.frameBudgetMs()
    return Perf.option("Perf_FrameBudgetMs", Perf.settings.frameBudgetMs, 1, 16)
end

function Perf.tickBudgetMs()
    return Perf.option("Perf_TickBudgetMs", Perf.settings.tickBudgetMs, 2, 50)
end

function Perf.pinnedIndex()
    if Perf.apiPin ~= nil then return Perf.apiPin end
    local value = math.floor(Perf.option("Perf_Tier", 1, 1, 6))
    if value <= 1 then return nil end
    return value - 1
end

function Perf.pin(name)
    Perf.apiPin = nil
    if type(name) == "number" then
        if name >= 1 and name <= #Perf.names then Perf.apiPin = math.floor(name) end
    elseif type(name) == "string" then
        for index = 1, #Perf.names do
            if string.lower(Perf.names[index]) == string.lower(name) then Perf.apiPin = index end
        end
    end
    return Perf.apiPin
end

function Perf.register(name, spec)
    local row = Perf.budgets[name]
    if row == nil then
        row = { name = name, used = nil }
        Perf.budgets[name] = row
        Perf.budgetOrder[#Perf.budgetOrder + 1] = row
    end
    spec = spec or {}
    row.frameMs = tonumber(spec.frameMs) or row.frameMs
    row.tickMs = tonumber(spec.tickMs) or row.tickMs
    row.slot = spec.slot or row.slot or name
    row.span = spec.span or row.span
    return row
end

function Perf.usage(name)
    local row = Perf.budgets[name]
    return row ~= nil and row.used or nil
end

function Perf.isOver(name)
    local row = Perf.budgets[name]
    if row == nil or row.used == nil then return false end
    local limit = row.frameMs or row.tickMs
    return limit ~= nil and row.used > limit
end

function Perf.lease(now)
    local side = Perf.side()
    if side == "server" then return end
    ProjectALife.Profiler.hold("perf", Perf.settings.leaseMs)
end

function Perf.liveView()
    if type(Perf.adapters.live) == "function" then return Perf.adapters.live() end
    return ProjectALife.Profiler.live()
end

function Perf.smoothInto(old, sample)
    if sample == nil then return old end
    if old == nil then return sample end
    local alpha = Perf.settings.smooth
    return old + (sample - old) * alpha
end

Perf.sampleWindow = 5

function Perf.tierOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perfa_tier") == true
end

function Perf.sustained(kind, sample)
    if sample == nil or not Perf.tierOn() then return sample end
    local hist = Perf.history[kind]
    if hist == nil then hist = {} Perf.history[kind] = hist end
    hist[#hist + 1] = sample
    if #hist > Perf.sampleWindow then table.remove(hist, 1) end
    local sorted = {}
    for index = 1, #hist do sorted[index] = hist[index] end
    table.sort(sorted)
    return sorted[math.ceil(#sorted / 2)]
end

function Perf.tickSample()
    if type(Perf.adapters.tickMs) == "function" then return Perf.adapters.tickMs() end
    local runtime = ProjectALife.Runtime
    local metrics = runtime ~= nil and type(runtime.metrics) == "table" and runtime.metrics or nil
    if metrics == nil or (tonumber(metrics.ticks) or 0) < 1 then return nil end
    return tonumber(metrics.lastTickMs)
end

function Perf.noteTickBudgets()
    local runtime = ProjectALife.Runtime
    local subsystems = runtime ~= nil and type(runtime.metrics) == "table" and runtime.metrics.subsystems or nil
    local probe = ProjectALife.Profiler
    local spans = probe ~= nil and type(probe.ticks) == "table" and probe.ticks or nil
    if type(subsystems) ~= "table" and spans == nil then return end
    for index = 1, #Perf.budgetOrder do
        local budget = Perf.budgetOrder[index]
        local timing, calls, total = nil, nil, nil
        if budget.tickMs ~= nil and budget.span ~= nil then
            timing = spans ~= nil and spans[budget.span] or nil
            if timing ~= nil then calls, total = tonumber(timing.calls) or 0, tonumber(timing.ms) or 0 end
        elseif budget.tickMs ~= nil and type(subsystems) == "table" then
            timing = subsystems[budget.slot]
            if timing ~= nil then calls, total = tonumber(timing.calls) or 0, tonumber(timing.totalMs) or 0 end
        end
        if timing ~= nil then
            local before = budget.prevCalls or 0
            if calls > before and total >= (budget.prevMs or 0) then
                budget.used = Perf.smoothInto(budget.used, (total - (budget.prevMs or 0)) / (calls - before))
            end
            budget.prevCalls, budget.prevMs = calls, total
        end
    end
end

function Perf.spikes()
    if type(Perf.adapters.spikes) == "function" then return Perf.adapters.spikes() end
    local profiler = ProjectALife.Profiler
    local fresh = profiler.sampled - Perf.panicMark
    if fresh <= 0 then return 0 end
    local size, tops, fill = profiler.ringSize, {}, 0
    for index = 1, #profiler.order do
        local slot = profiler.order[index]
        if slot.top then
            tops[#tops + 1] = slot
            if slot.ringFill > fill then fill = slot.ringFill end
        end
    end
    if fresh < fill then fill = fresh end
    local count, limit = 0, Perf.settings.panicMs
    for back = 0, fill - 1 do
        local sum = 0
        for index = 1, #tops do
            local slot = tops[index]
            if back < slot.ringFill then
                local at = slot.ringAt - back
                if at < 1 then at = at + size end
                sum = sum + (slot.ring[at] or 0)
            end
        end
        if sum > limit then count = count + 1 end
    end
    return count
end

function Perf.modeFloor()
    local options = ProjectALife.Options
    if type(options) ~= "table" or type(options.perfFloor) ~= "function" then return 0 end
    local floor = tonumber(options.perfFloor()) or 0
    if floor > #Perf.names then floor = #Perf.names end
    return floor
end

function Perf.modeStep(now)
    local options = ProjectALife.Options
    if type(options) == "table" and type(options.perfTick) == "function" then options.perfTick() end
    local floor = Perf.modeFloor()
    if floor > 0 and Perf.index < floor then Perf.setTier(floor, "perf_mode", "floor=" .. Perf.names[floor], now) end
end

function Perf.topOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perfcore_tier_top") == true
end

function Perf.topCost(now)
    local runtime = ProjectALife.Runtime
    local rows = runtime and runtime.metrics and runtime.metrics.subsystems or nil
    if type(rows) ~= "table" then return "" end
    Perf.topSeen = Perf.topSeen or {}
    local seen, best = Perf.topSeen, {}
    for name, row in pairs(rows) do
        local total, calls = tonumber(row.totalMs) or 0, tonumber(row.calls) or 0
        local old = seen[name]
        if old == nil then
            old = { total = 0, calls = 0 }
            seen[name] = old
        end
        local ms, count = total - old.total, calls - old.calls
        if ms < 0 or count < 0 then ms, count = total, calls end
        old.total, old.calls = total, calls
        if ms > 0 then
            local label = tostring(name)
            local at = #best + 1
            for slot = 1, #best do
                if ms > best[slot].ms or (ms == best[slot].ms and label < best[slot].name) then
                    at = slot
                    break
                end
            end
            if at <= 3 then
                table.insert(best, at, { name = label, ms = ms, calls = count })
                best[4] = nil
            end
        end
    end
    local since = Perf.topAtMs
    Perf.topAtMs = now
    if #best == 0 then return "" end
    local out = {}
    for slot = 1, #best do
        out[slot] = best[slot].name .. "=" .. string.format("%.1f", best[slot].ms) .. "ms(" .. tostring(best[slot].calls) .. ")"
    end
    local span = "start"
    if type(now) == "number" and type(since) == "number" and now >= since then
        span = string.format("%.1f", (now - since) / 1000) .. "s"
    end
    return "window=" .. span .. " " .. table.concat(out, " ")
end

function Perf.topLine(now)
    if not Perf.topOn() then return false end
    local text = Perf.topCost(now)
    if text == "" then return false end
    Perf.emit("[ALIFE-PERF] tier_top " .. Perf.names[Perf.index] .. " " .. text .. " side=" .. Perf.side())
    return true
end

function Perf.setTier(index, reason, detail, now)
    if index < 1 then index = 1 end
    if index > #Perf.names then index = #Perf.names end
    local floor = Perf.modeFloor()
    if index < floor then index = floor end
    if index == Perf.index then return false end
    local before = Perf.index
    Perf.index, Perf.reason = index, reason
    Perf.metrics.changes = Perf.metrics.changes + 1
    Perf.overMs, Perf.underMs, Perf.goodMs = 0, 0, 0
    Perf.panicMark = ProjectALife.Profiler.sampled
    Perf.panicStale = false
    if index > before then
        Perf.lastDownAtMs = now
        if Perf.lastUpAtMs ~= nil and now - Perf.lastUpAtMs <= Perf.settings.backoffWindowMs
            and Perf.backoff < Perf.settings.backoffMax then
            Perf.backoff = Perf.backoff * 2
        end
    else
        Perf.lastUpAtMs = now
    end
    Perf.refreshGuard()
    if Perf.guardActive == true then
        Perf.logChange(reason, detail, now)
        return true
    end
    Perf.metrics.lines = Perf.metrics.lines + 1
    Perf.emit("[ALIFE-PERF] tier " .. Perf.names[index] .. " <- " .. Perf.names[before] .. " " .. Perf.modeName()
        .. " reason=" .. tostring(reason) .. " " .. tostring(detail or "") .. " side=" .. Perf.side())
    Perf.topLine(now)
    return true
end

function Perf.modeName()
    if Perf.pinnedIndex() ~= nil then return "pinned" end
    return "auto"
end

function Perf.warmupSeconds()
    local value = Perf.option("Perf_WarmupSeconds", Perf.settings.warmupSeconds, 0, 300)
    if value == Perf.settings.warmupSeconds then
        local lab = ProjectALife.Experiments
        if lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf14_warmup") == true then
            return Perf.settings.warmupFast
        end
    end
    return value
end

function Perf.recoverSeconds()
    return Perf.option("Perf_RecoverSeconds", Perf.settings.recoverSeconds, 30, 3600)
end

function Perf.beginWarmup(now)
    now = tonumber(now) or Perf.nowMs()
    Perf.warmUntilMs = now + Perf.warmupSeconds() * 1000
    Perf.warmLeftMs = nil
    Perf.overMs, Perf.underMs, Perf.goodMs = 0, 0, 0
    Perf.smoothedFrame, Perf.smoothedTick = nil, nil
    Perf.history = {}
    return Perf.warmUntilMs
end

function Perf.warmPlay()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf31_warm_play") == true
end

-- warm-up counted in evaluated play time (clamped dt), pinned evaluations included; paused time and stall
-- evaluations (the ones the tier refuses to count after the warm-up) excluded
function Perf.warmCount(dt, rawDt)
    if not Perf.warmPlay() then return end
    if Perf.warmLeftMs == nil then
        Perf.warmLeftMs = Perf.warmupSeconds() * 1000
        return
    end
    if Perf.warmLeftMs <= 0 or type(isGamePaused) == "function" and isGamePaused() then return end
    local settings = Perf.settings
    if (tonumber(rawDt) or 0) > settings.evalMs + settings.stallMs then return end
    local view = Perf.liveView()
    if view ~= nil and (tonumber(view.gapMax) or 0) > settings.stallMs then return end
    Perf.warmLeftMs = Perf.warmLeftMs - dt
end

function Perf.warming(now)
    if not Perf.warmPlay() then return now < Perf.warmUntilMs end
    if Perf.warmLeftMs == nil then Perf.warmLeftMs = Perf.warmupSeconds() * 1000 end
    return Perf.warmLeftMs > 0
end

-- a panic at Minimal is stale after a full ring window without a hitch storm while the tick dominates
function Perf.notePanic(why, ready)
    local lab, probe = ProjectALife.Experiments, ProjectALife.Profiler
    local stale = false
    if lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perftier_panic_stale") == true and ready
        and why == "tick_time" and Perf.reason == "panic" and Perf.index == #Perf.names then
        local fresh = (tonumber(probe.sampled) or 0) - (tonumber(Perf.panicMark) or 0)
        stale = fresh >= (tonumber(probe.ringSize) or 64) and Perf.spikes() < Perf.settings.panicCount
    end
    Perf.panicStale = stale
    return stale
end

Perf.fine = { row = "perfplay_fps_relief", fps = 45, fpsKeep = 35, frameBelow = 0.6, tickScale = 2.5, on = false, hits = 0 }

function Perf.fineScale(view, frameRatio)
    local fine = Perf.fine
    local was = fine.on == true
    fine.on = false
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled(fine.row) ~= true then return 1 end
    if view == nil or frameRatio == nil or frameRatio >= fine.frameBelow then return 1 end
    local need = fine.fps
    if was then need = fine.fpsKeep end
    if (tonumber(view.fps) or 0) < need then return 1 end
    fine.on = true
    fine.hits = fine.hits + 1
    return fine.tickScale
end

function Perf.evaluate(now)
    now = now or Perf.nowMs()
    local settings = Perf.settings
    Perf.metrics.evals = Perf.metrics.evals + 1
    local rawDt = Perf.lastEvalMs ~= nil and now - Perf.lastEvalMs or 0
    local dt = rawDt
    if dt < 0 or dt > 10000 then dt = 0 end
    Perf.lastEvalMs = now
    Perf.refreshGuard()
    Perf.flushLine(now)
    Perf.tickTier(dt)
    Perf.modeStep(now)
    Perf.budgetTick(now)
    Perf.warmCount(dt, rawDt)
    local pinned = Perf.pinnedIndex()
    if pinned ~= nil then
        Perf.metrics.pinned = Perf.metrics.pinned + 1
        Perf.setTier(pinned, "pinned", "", now)
        Perf.reason = "pinned"
        return Perf.index
    end
    if Perf.reason == "pinned" then Perf.reason = "unpinned" end
    Perf.lease(now)
    if Perf.warmUntilMs == nil then Perf.beginWarmup(now) end
    if Perf.warming(now) then
        Perf.panicStale = false
        Perf.metrics.warm = Perf.metrics.warm + 1
        Perf.panicMark = ProjectALife.Profiler.sampled
        return Perf.index
    end
    local view = Perf.liveView()
    if rawDt > settings.evalMs + settings.stallMs or view ~= nil and (tonumber(view.gapMax) or 0) > settings.stallMs then
        Perf.panicStale = false
        Perf.metrics.stalls = Perf.metrics.stalls + 1
        Perf.panicMark = ProjectALife.Profiler.sampled
        return Perf.index
    end
    local frameRatio, tickRatio = nil, nil
    local ready = view ~= nil and view.on and view.ready
    if ready then
        Perf.smoothedFrame = Perf.smoothInto(Perf.smoothedFrame, Perf.sustained("frame", view.frameMs))
        local rows = view.rows or {}
        for index = 1, #Perf.budgetOrder do
            local budget = Perf.budgetOrder[index]
            if budget.frameMs ~= nil then
                local sample = 0
                for at = 1, #rows do
                    if rows[at].name == budget.slot then sample = rows[at].ms break end
                end
                budget.used = Perf.smoothInto(budget.used, sample)
            end
        end
        frameRatio = Perf.smoothedFrame / Perf.frameBudgetMs()
    end
    Perf.noteTickBudgets()
    local tick = Perf.tickSample()
    Perf.tickBudgetNow = Perf.tickBudgetMs() * Perf.fineScale(view, frameRatio)
    if tick ~= nil then
        Perf.smoothedTick = Perf.smoothInto(Perf.smoothedTick, Perf.sustained("tick", tick))
        tickRatio = Perf.smoothedTick / Perf.tickBudgetNow
    end
    local ratio, why, detail = nil, nil, nil
    if frameRatio ~= nil then
        ratio, why = frameRatio, "frame_time"
        detail = string.format("smoothed=%.2fms budget=%.2fms", Perf.smoothedFrame, Perf.frameBudgetMs())
    end
    if tickRatio ~= nil and (ratio == nil or tickRatio > ratio) then
        ratio, why = tickRatio, "tick_time"
        detail = string.format("smoothed=%.2fms budget=%.2fms", Perf.smoothedTick, Perf.tickBudgetNow)
    end
    if ratio == nil then return Perf.index end
    Perf.notePanic(why, ready)
    if ready and Perf.index < #Perf.names and Perf.spikes() >= settings.panicCount then
        Perf.metrics.panics = Perf.metrics.panics + 1
        Perf.setTier(Perf.index + 1, "panic", "frames over " .. tostring(settings.panicMs) .. "ms", now)
        return Perf.index
    end
    if ratio > 1 then
        Perf.overMs, Perf.underMs, Perf.goodMs = Perf.overMs + dt, 0, 0
        if Perf.overMs >= Perf.downSeconds() * 1000 and Perf.index < #Perf.names then
            Perf.setTier(Perf.index + 1, why, detail, now)
        end
    elseif ratio < settings.upFraction then
        Perf.overMs, Perf.underMs, Perf.goodMs = 0, Perf.underMs + dt, Perf.goodMs + dt
        if Perf.underMs >= Perf.upSeconds() * 1000 * Perf.backoff and Perf.index > 1 then
            Perf.setTier(Perf.index - 1, why, detail, now)
            if Perf.index == 1 then Perf.backoff = 1 end
        end
    else
        Perf.overMs, Perf.underMs, Perf.goodMs = 0, 0, Perf.goodMs + dt
    end
    if Perf.index > 1 and Perf.goodMs >= Perf.recoverSeconds() * 1000 * Perf.backoff then
        Perf.metrics.recovered = Perf.metrics.recovered + 1
        Perf.setTier(Perf.index - 1, "recovered", detail, now)
        if Perf.index == 1 then Perf.backoff = 1 end
    end
    return Perf.index
end

function Perf.downSeconds()
    return Perf.option("Perf_DownSeconds", Perf.settings.downSeconds, 1, 600)
end

function Perf.upSeconds()
    return Perf.option("Perf_UpSeconds", Perf.settings.upSeconds, 5, 3600)
end

function Perf.beat()
    local now = Perf.nowMs()
    local last = Perf.lastEvalMs
    if last ~= nil and now >= last and now - last < Perf.settings.evalMs then return end
    Perf.evaluate(now)
end

function Perf.attach()
    if Perf.attached or type(Events) ~= "table" then return false end
    local event = Events.OnTickEvenPaused or Events.OnTick
    if event == nil or type(event.Add) ~= "function" then return false end
    event.Add(Perf.beat)
    Perf.attached = true
    local started = Events.OnGameStart
    if started ~= nil and type(started.Add) == "function" then started.Add(Perf.beginWarmup) end
    return true
end

function Perf.statusText()
    local pinned = Perf.pinnedIndex()
    local text = "Performance: " .. Perf.names[Perf.index]
    if pinned ~= nil then return text .. " (pinned)" end
    if Perf.reason == nil or Perf.index == 1 then return text .. " (auto)" end
    local why = string.gsub(tostring(Perf.reason), "_", " ")
    return text .. " (auto, " .. why .. ")"
end

function Perf.snapshot()
    local rows = {}
    for index = 1, #Perf.budgetOrder do
        local row = Perf.budgetOrder[index]
        rows[#rows + 1] = { name = row.name, budget = row.frameMs or row.tickMs, used = row.used, over = Perf.isOver(row.name) }
    end
    return { tier = Perf.names[Perf.index], mode = Perf.modeName(), reason = Perf.reason, frameMs = Perf.smoothedFrame,
        tickMs = Perf.smoothedTick, frameBudgetMs = Perf.frameBudgetMs(), tickBudgetMs = Perf.tickBudgetMs(), rows = rows }
end

function Perf.reset()
    Perf.index, Perf.reason, Perf.apiPin = 1, nil, nil
    Perf.level, Perf.guardActive, Perf.skips, Perf.hits = 0, false, {}, {}
    Perf.lineIndex, Perf.linePending, Perf.lastLineMs, Perf.tierMs = 1, false, nil, { 0, 0, 0, 0, 0 }
    Perf.smoothedFrame, Perf.smoothedTick, Perf.overMs, Perf.underMs, Perf.goodMs = nil, nil, 0, 0, 0
    Perf.history = {}
    Perf.warmUntilMs = nil
    Perf.warmLeftMs, Perf.panicStale = nil, nil
    Perf.backoff, Perf.lastDownAtMs, Perf.lastUpAtMs, Perf.lastEvalMs = 1, nil, nil, nil
    Perf.panicMark = ProjectALife.Profiler.sampled
    Perf.budgetReset()
end

Perf.level = 0
Perf.guardActive = false
Perf.guardRow = "perf11_tier_actuators"
Perf.lineGapMs = 10000
Perf.lineIndex = 1
Perf.linePending = false
Perf.lastLineMs = nil
Perf.skips = {}
Perf.hits = {}
Perf.tierMs = { 0, 0, 0, 0, 0 }
Perf.pauseNames = { "animSweep", "chatter", "rumors" }
Perf.guardKnobs = {
    beat = { 1, 2, 2, 2, 2 },
    hordeFar = { 1, 1, 2, 2, 2 },
    hordeMid = { 1, 1, 2, 2, 2 },
    fenceCalm = { 1, 1, 1.5, 1.5, 1.5 },
    traffic = { 1, 1, 1, 2, 2 },
}
Perf.guardPause = {
    animSweep = { at = 3, most = 12 },
    chatter = { at = 3, most = 4 },
    rumors = { at = 3, most = 4 },
}
Perf.guardSteps = { "beats", "horde_far,horde_mid,fence_calm", "anim_sweeps,traffic,dialogue", "" }

function Perf.guardOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Perf.guardRow) == true
end

function Perf.refreshGuard()
    local active = Perf.guardOn()
    local level = 0
    if active then level = Perf.index - 1 end
    if level < 0 then level = 0 end
    if level > 4 then level = 4 end
    if level ~= Perf.level then Perf.skips = {} end
    Perf.guardActive, Perf.level = active, level
    return level
end

Perf.frameOnly = { hordeFar = true, hordeMid = true, fenceCalm = true }
Perf.frameKept = false
Perf.frameKeptHits = 0

function Perf.splitOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perftier_frame_split") == true
end

function Perf.frameCalm()
    local why = Perf.reason
    if why == "panic" and Perf.panicStale == true then why = "tick_time" end
    if (why ~= "tick_time" and why ~= "recovered") or Perf.smoothedFrame == nil or not Perf.splitOn() then
        Perf.frameKept = false
        return false
    end
    local budget = Perf.frameBudgetMs()
    local ratio = budget ~= nil and budget > 0 and Perf.smoothedFrame / budget or 2
    if ratio >= 1 then Perf.frameKept = false elseif ratio < 0.8 then Perf.frameKept = true end
    return Perf.frameKept == true
end

function Perf.shed(name)
    local level = Perf.level
    if level <= 0 then return 1 end
    local row = Perf.guardKnobs[name]
    if row == nil then return 1 end
    if Perf.frameOnly[name] == true and Perf.frameCalm() then
        Perf.frameKeptHits = Perf.frameKeptHits + 1
        return 1
    end
    return row[level + 1] or row[#row]
end

function Perf.pause(name)
    local level = Perf.level
    if level <= 0 then return false end
    local rule = Perf.guardPause[name]
    if rule == nil or level < rule.at then
        Perf.skips[name] = nil
        return false
    end
    local count = (Perf.skips[name] or 0) + 1
    if count > rule.most then
        Perf.skips[name] = nil
        return false
    end
    Perf.skips[name] = count
    Perf.hits[name] = (Perf.hits[name] or 0) + 1
    return true
end

function Perf.tickTier(dt)
    if dt > 0 then Perf.tierMs[Perf.index] = (Perf.tierMs[Perf.index] or 0) + dt end
end

function Perf.blame()
    local worst, top = nil, 1
    for index = 1, #Perf.budgetOrder do
        local row = Perf.budgetOrder[index]
        local limit = row.frameMs or row.tickMs
        if limit ~= nil and limit > 0 and row.used ~= nil and row.used / limit > top then
            worst, top = row.name, row.used / limit
        end
    end
    return worst
end

function Perf.shedList()
    local out = {}
    for step = 1, Perf.level do
        local text = Perf.guardSteps[step]
        if text ~= nil and text ~= "" then out[#out + 1] = text end
    end
    if #out == 0 then return "none" end
    return table.concat(out, ",")
end

function Perf.logChange(reason, detail, now)
    Perf.linePending = true
    Perf.lineReason, Perf.lineDetail = reason, detail
    return Perf.flushLine(now)
end

function Perf.flushLine(now)
    if Perf.linePending ~= true then return false end
    if Perf.lineIndex == Perf.index then
        Perf.linePending = false
        return false
    end
    local last = Perf.lastLineMs
    if last ~= nil and now >= last and now - last < Perf.lineGapMs then return false end
    local from = Perf.lineIndex
    Perf.linePending, Perf.lineIndex, Perf.lastLineMs = false, Perf.index, now
    local side = Perf.side()
    if side == "client" then return false end
    local text = "[ALIFE-PERF] tier " .. Perf.names[Perf.index] .. " <- " .. Perf.names[from] .. " " .. Perf.modeName()
        .. " reason=" .. tostring(Perf.lineReason) .. " " .. tostring(Perf.lineDetail or "") .. " level=" .. tostring(Perf.level)
        .. " shed=" .. Perf.shedList() .. " row=" .. tostring(Perf.blame()) .. " side=" .. side
    Perf.metrics.lines = Perf.metrics.lines + 1
    Perf.emit(text)
    Perf.topLine(now)
    return true
end

function Perf.guardLine()
    local parts = {
        "tier=" .. Perf.names[Perf.index],
        "level=" .. tostring(Perf.level),
        "actuators=" .. (Perf.guardActive == true and "on" or "off"),
        "mode=" .. Perf.modeName(),
        "reason=" .. tostring(Perf.reason),
        "shed=" .. Perf.shedList(),
    }
    if Perf.smoothedFrame ~= nil then
        parts[#parts + 1] = string.format("frame_ms=%.2f frame_budget_ms=%.2f", Perf.smoothedFrame, Perf.frameBudgetMs())
    end
    if Perf.splitOn() and Perf.smoothedTick ~= nil then
        parts[#parts + 1] = string.format("tick_ms=%.2f tick_budget_ms=%.2f over_s=%d good_s=%d/%d backoff=%d frame_kept=%s kept_hits=%d",
            Perf.smoothedTick, Perf.tickBudgetNow or Perf.tickBudgetMs(), math.floor(Perf.overMs / 1000), math.floor(Perf.goodMs / 1000),
            math.floor(Perf.recoverSeconds() * Perf.backoff), Perf.backoff, tostring(Perf.frameKept == true), Perf.frameKeptHits)
    end
    if Perf.panicStale ~= nil or Perf.warmLeftMs ~= nil then
        parts[#parts + 1] = "panic_stale=" .. tostring(Perf.panicStale == true) .. " warm_left_s="
            .. tostring(math.floor(math.max(0, Perf.warmLeftMs or 0) / 1000))
    end
    local nav = ProjectALife.DrivingNavigation
    if nav ~= nil and type(nav.frameStats) == "table" then
        local st = nav.frameStats
        parts[#parts + 1] = string.format("nav_short=%d nav_capped=%d nav_boosts=%d nav_searches=%d nav_partials=%d nav_backoffs=%d nav_credits=%d",
            st.shortSlices, st.cappedFrames, st.boosts, st.searches, st.partials, st.backoffs, st.credits or 0)
    end
    parts[#parts + 1] = "changes=" .. tostring(Perf.metrics.changes)
    local held = {}
    for index = 1, #Perf.pauseNames do
        local name = Perf.pauseNames[index]
        held[#held + 1] = name .. ":" .. tostring(Perf.hits[name] or 0)
    end
    parts[#parts + 1] = "paused=" .. table.concat(held, ",")
    local secs = {}
    for index = 1, #Perf.names do secs[index] = tostring(math.floor((Perf.tierMs[index] or 0) / 1000)) end
    parts[#parts + 1] = "tier_seconds=" .. table.concat(secs, "/")
    return table.concat(parts, " ")
end

Perf.budgetRow = "perf23_budget_governor"
Perf.budgetCapRow = "perf23_budget_cap"
Perf.budgetSteps = {
    { horde = 2, far = 1, idle = 1, cap = false, capStride = 1 },
    { horde = 2, far = 2, idle = 1, cap = false, capStride = 1 },
    { horde = 3, far = 3, idle = 2, cap = false, capStride = 1 },
    { horde = 3, far = 4, idle = 3, cap = true, capStride = 3 },
}
Perf.budget = {
    tier = 4, fpsBelow = 20, shareAbove = 0.25, downFps = 30, downShare = 0.125, upHoldMs = 5000, downHoldMs = 10000,
    backoffMax = 4, backoffWindowMs = 60000, freshSamples = 8, gapFrames = 32, hordeMaxGapMs = 500, fenceMaxGapMs = 400,
    farTiles = 10, contactTiles = 3, touchTiles = 1.5, hotMs = 1000, nearN = 6,
    step = 0, state = "off", why = "none", share = 0, fps = 0, gapMs = 0, modMs = 0, fresh = 0, ringAt = nil,
    pressSinceMs = nil, reliefSinceMs = nil, lastUpMs = nil, lastDownMs = nil, backoff = 1,
    holds = 0, ups = 0, downs = 0, resets = 0,
    horde = 1, far = 1, idle = 1, cap = 0, capStride = 1, hordeFrames = 1, fenceFrames = 1,
}

function Perf.budgetOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Perf.budgetRow) == true
end

function Perf.budgetTop()
    local lab = ProjectALife.Experiments
    local top = #Perf.budgetSteps
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled(Perf.budgetCapRow) ~= true then top = top - 1 end
    return top
end

function Perf.budgetFrames(maxGapMs, gapMs)
    if gapMs == nil or gapMs <= 0 then return 1 end
    local frames = math.floor(maxGapMs / gapMs) + 1
    if frames < 1 then return 1 end
    if frames > 8 then return 8 end
    return frames
end

function Perf.budgetKnobs()
    local b = Perf.budget
    local row = Perf.budgetSteps[b.step]
    if row == nil then
        b.horde, b.far, b.idle, b.cap, b.capStride = 1, 1, 1, 0, 1
        b.hordeFrames, b.fenceFrames = 1, 1
        return b
    end
    b.horde, b.far, b.idle, b.capStride = row.horde, row.far, row.idle, row.capStride
    b.cap = 0
    if row.cap == true then b.cap = b.nearN end
    b.hordeFrames = Perf.budgetFrames(b.hordeMaxGapMs, b.gapMs)
    b.fenceFrames = Perf.budgetFrames(b.fenceMaxGapMs, b.gapMs)
    return b
end

function Perf.budgetReset()
    local b = Perf.budget
    b.step, b.state, b.why, b.fresh, b.ringAt = 0, "off", "none", 0, nil
    b.pressSinceMs, b.reliefSinceMs, b.lastUpMs, b.lastDownMs, b.backoff = nil, nil, nil, nil, 1
    b.share, b.fps, b.gapMs, b.modMs = 0, 0, 0, 0
    Perf.budgetKnobs()
end

function Perf.budgetSample()
    if type(Perf.adapters.budgetSample) == "function" then return Perf.adapters.budgetSample() end
    local probe = ProjectALife.Profiler
    if probe == nil or probe.on ~= true or (tonumber(probe.gapFill) or 0) < 1 then return nil end
    local b = Perf.budget
    local size, at = probe.gapRingSize, probe.gapAt
    local count = math.min(b.gapFrames, probe.gapFill)
    local sum = 0
    for back = 0, count - 1 do
        local slot = at - back
        if slot < 1 then slot = slot + size end
        sum = sum + (probe.gapRing[slot] or 0)
    end
    local total, ringAt, ready = 0, nil, false
    for index = 1, #probe.order do
        local row = probe.order[index]
        if ringAt == nil then ringAt = row.ringAt end
        if row.top == true and row.ringFill > 0 then
            local n = math.min(b.freshSamples, row.ringFill)
            local part = 0
            for back = 0, n - 1 do
                local slot = row.ringAt - back
                if slot < 1 then slot = slot + probe.ringSize end
                part = part + (row.ring[slot] or 0)
            end
            total = total + part / n
            if n >= b.freshSamples then ready = true end
        end
    end
    return { gapMs = sum / count, modMs = total, ringAt = ringAt, ringSize = probe.ringSize, ready = ready }
end

function Perf.budgetFresh(sample)
    local b = Perf.budget
    local at = sample.ringAt
    if at == nil then return b.fresh end
    if b.ringAt ~= nil then
        local delta = at - b.ringAt
        if delta < 0 then delta = delta + (tonumber(sample.ringSize) or 64) end
        b.fresh = b.fresh + delta
    end
    b.ringAt = at
    return b.fresh
end

function Perf.budgetMove(step, now, why)
    local b = Perf.budget
    if step < 0 then step = 0 end
    if step == b.step then return false end
    local before = b.step
    if step > before then
        b.ups = b.ups + 1
        if b.lastDownMs ~= nil and now >= b.lastDownMs and now - b.lastDownMs <= b.backoffWindowMs and b.backoff < b.backoffMax then
            b.backoff = b.backoff * 2
        end
        b.lastUpMs = now
    else
        b.downs = b.downs + 1
        b.lastDownMs = now
    end
    b.step, b.why, b.fresh = step, why, 0
    b.pressSinceMs, b.reliefSinceMs = nil, nil
    Perf.budgetKnobs()
    Perf.emit("[ALIFE-PERF] budget step " .. tostring(step) .. " <- " .. tostring(before) .. " why=" .. tostring(why)
        .. string.format(" share=%.2f fps=%.1f", b.share, b.fps) .. " tier=" .. Perf.names[Perf.index] .. " side=" .. Perf.side())
    return true
end

function Perf.budgetTick(now)
    local b = Perf.budget
    if not Perf.budgetOn() or Perf.index < b.tier then
        if b.step ~= 0 then
            b.resets = b.resets + 1
            Perf.emit("[ALIFE-PERF] budget step 0 <- " .. tostring(b.step) .. " why=off tier=" .. Perf.names[Perf.index] .. " side=" .. Perf.side())
        end
        if b.step ~= 0 or b.state ~= "off" then Perf.budgetReset() end
        return 0
    end
    Perf.lease(now)
    local sample = Perf.budgetSample()
    if sample == nil or (tonumber(sample.gapMs) or 0) <= 0 then
        b.state = "wait"
        if b.step > 0 then
            if b.reliefSinceMs == nil or now < b.reliefSinceMs then b.reliefSinceMs = now end
            if now - b.reliefSinceMs >= b.downHoldMs * b.backoff then Perf.budgetMove(b.step - 1, now, "no_sample") end
        end
        return b.step
    end
    Perf.budgetFresh(sample)
    b.gapMs, b.modMs = sample.gapMs, tonumber(sample.modMs) or 0
    b.fps, b.share = 1000 / b.gapMs, b.modMs / b.gapMs
    local top = Perf.budgetTop()
    if b.step > top then Perf.budgetMove(top, now, "cap_off") end
    Perf.budgetKnobs()
    if sample.ready ~= true or b.fresh < b.freshSamples then
        b.state = "settle"
        if b.step > 0 then b.holds = b.holds + 1 end
        return b.step
    end
    local press = b.fps < b.fpsBelow and b.share > b.shareAbove
    local relief = b.fps >= b.downFps or b.share < b.downShare
    if press then
        b.reliefSinceMs = nil
        if b.pressSinceMs == nil or now < b.pressSinceMs then b.pressSinceMs = now end
        if b.step < top and now - b.pressSinceMs >= b.upHoldMs then
            Perf.budgetMove(b.step + 1, now, "press")
            b.state = "up"
            return b.step
        end
        b.state = "press"
    elseif relief and b.step > 0 then
        b.pressSinceMs = nil
        if b.reliefSinceMs == nil or now < b.reliefSinceMs then b.reliefSinceMs = now end
        if now - b.reliefSinceMs >= b.downHoldMs * b.backoff then
            Perf.budgetMove(b.step - 1, now, "relief")
            b.state = "down"
            return b.step
        end
        b.state = "relief"
    else
        b.pressSinceMs, b.reliefSinceMs = nil, nil
        b.state = "hold"
        if b.step == 0 then b.state = "idle" end
    end
    if b.step > 0 then b.holds = b.holds + 1 end
    if b.step == 0 and b.backoff > 1 and b.lastUpMs ~= nil and now - b.lastUpMs > 2 * b.backoffWindowMs then b.backoff = 1 end
    return b.step
end

function Perf.budgetHeldText()
    local horde, fence = ProjectALife.HordeRelations, ProjectALife.AIFence
    local hm, fm = {}, {}
    if horde ~= nil and type(horde.metrics) == "table" then hm = horde.metrics end
    if fence ~= nil and type(fence.metrics) == "table" then fm = fence.metrics end
    return " held_horde=" .. tostring(hm.budgetHeld or 0) .. " held_fence=" .. tostring(fm.budgetHeld or 0)
        .. " held_cap=" .. tostring(fm.budgetCapHeld or 0) .. " hot_fence=" .. tostring(fm.budgetHot or 0)
end

function Perf.budgetText()
    local b = Perf.budget
    return "state=" .. tostring(b.state) .. " step=" .. tostring(b.step) .. " share=" .. string.format("%.2f", b.share or 0)
        .. " fps=" .. string.format("%.1f", b.fps or 0) .. " mod_ms=" .. string.format("%.2f", b.modMs or 0)
        .. " holds=" .. tostring(b.holds) .. " ups=" .. tostring(b.ups) .. " downs=" .. tostring(b.downs)
        .. " resets=" .. tostring(b.resets) .. " backoff=" .. tostring(b.backoff) .. " why=" .. tostring(b.why)
        .. " horde_x=" .. tostring(b.horde) .. " far_x=" .. tostring(b.far) .. " idle_x=" .. tostring(b.idle)
        .. " cap=" .. tostring(b.cap) .. " tier=" .. tostring(Perf.names[Perf.index]) .. Perf.budgetHeldText()
end

Perf.register("zu_npc", { frameMs = 1.2 })
Perf.register("horde_zombie", { frameMs = 0.6 })
Perf.register("rooms", { frameMs = 0.15 })
Perf.register("drive_fleet", { tickMs = 0.5, span = "drive.fleet_server" })
Perf.register("drive_client", { tickMs = 1, span = "drive.fleet_client" })
Perf.register("car_actions", { tickMs = 0.4, span = "car.actions" })
Perf.register("car_leave", { tickMs = 0.4, span = "car.leave" })
Perf.register("car_reinforce", { tickMs = 0.3, span = "car.reinforce" })
Perf.register("car_arrivals", { tickMs = 0.4, span = "car.arrivals" })
Perf.register("vehicle_rules", { tickMs = 0.3, span = "car.rules" })
Perf.register("heli_orbit", { tickMs = 0.4, span = "heli.orbit_director" })
Perf.register("heli_support", { tickMs = 0.3, span = "heli.support_director" })
Perf.register("heli_client", { tickMs = 0.3, span = "heli.orbit_client" })
Perf.register("heli_light", { tickMs = 0.2, span = "heli.light" })
Perf.attach()

return Perf
