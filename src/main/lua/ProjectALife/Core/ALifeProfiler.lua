ProjectALife = ProjectALife or {}

if ProjectALife.Profiler ~= nil then return ProjectALife.Profiler end

local Profiler = {
    on = false,
    sampling = false,
    sampleEvery = 8,
    windowMs = 60000,
    ringSize = 64,
    gapRingSize = 128,
    topCount = 8,
    holdMs = 5000,
    maxSlots = 48,
    maxMods = 40,
    maxSettingLines = 60,
    adapters = {},
    reasons = {},
    slots = {},
    order = {},
    ticks = {},
    tickOrder = {},
    handlers = {},
    handlerOrder = {},
    handlerTop = 12,
    ui = {},
    uiMarks = {},
    uiOrder = {},
    loudEvery = 1,
    gapHook = nil,
    summaryHook = nil,
    names = {},
    prevSub = {},
    topLevel = { zu_npc = true, zu_other = true, horde_zombie = true, rooms = true, anim_client = true },
    countdown = 0,
    frames = 0,
    sampled = 0,
    spans = 0,
    lastBeatMs = nil,
    windowAtMs = nil,
    onAtMs = nil,
    gapSum = 0,
    gapN = 0,
    gapMax = 0,
    gapOver33 = 0,
    gapOver50 = 0,
    gapRing = {},
    gapAt = 0,
    gapFill = 0,
    last = nil,
    lastLine = nil,
    attached = false,
    scratch = {},
    metrics = { windows = 0, lines = 0, slotsRefused = 0, attaches = 0, detaches = 0, reports = 0 },
}
ProjectALife.Profiler = Profiler

function Profiler.nowMs()
    if type(Profiler.adapters.nowMs) == "function" then return Profiler.adapters.nowMs() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Profiler.emit(text)
    if type(Profiler.adapters.emit) == "function" then return Profiler.adapters.emit(text) end
    local sd = ProjectALife.ServerDiag
    if sd ~= nil and Profiler.reporting == true and type(sd.sayReport) == "function" then return sd.sayReport("PERF", text) end
    if sd ~= nil then return sd.say("PERF", text) end
    print(text)
end

function Profiler.side()
    local client = type(isClient) == "function" and isClient() == true
    local server = type(isServer) == "function" and isServer() == true
    if server then return "server" end
    if client then return "client" end
    return "sp"
end

function Profiler.newSlot(name)
    if #Profiler.order >= Profiler.maxSlots then
        Profiler.metrics.slotsRefused = Profiler.metrics.slotsRefused + 1
        return nil
    end
    local slot = { name = name, ms = 0, n = 0, sum = 0, calls = 0, max = 0, frames = 0,
        top = Profiler.topLevel[name] == true, ring = {}, ringAt = 0, ringFill = 0 }
    Profiler.slots[name] = slot
    Profiler.order[#Profiler.order + 1] = slot
    return slot
end

function Profiler.span(name, started)
    local slot = Profiler.slots[name] or Profiler.newSlot(name)
    if slot == nil then return end
    local elapsed = Profiler.nowMs() - started
    if elapsed < 0 then elapsed = 0 end
    slot.ms = slot.ms + elapsed
    slot.n = slot.n + 1
    Profiler.spans = Profiler.spans + 1
end

function Profiler.handlerSpan(name, started, weight)
    local row = Profiler.handlers[name]
    if row == nil then
        row = { name = name, ms = 0, n = 0, max = 0 }
        Profiler.handlers[name] = row
        Profiler.handlerOrder[#Profiler.handlerOrder + 1] = row
    end
    local elapsed = Profiler.nowMs() - started
    if elapsed < 0 then elapsed = 0 end
    weight = weight or 1
    row.ms = row.ms + elapsed * weight
    row.n = row.n + weight
    if elapsed > row.max then row.max = elapsed end
end

function Profiler.handlerRows(windowS, scale)
    local out = {}
    for index = 1, #Profiler.handlerOrder do
        local row = Profiler.handlerOrder[index]
        if row.n > 0 then
            out[#out + 1] = { name = row.name, perSec = row.ms * scale / windowS, per = row.ms / row.n,
                callsPerSec = row.n * scale / windowS, max = row.max }
        end
    end
    table.sort(out, function(left, right)
        if left.perSec ~= right.perSec then return left.perSec > right.perSec end
        return left.name < right.name
    end)
    return out
end

function Profiler.handlerLine(summary)
    local rows = summary.handlers
    if rows == nil or #rows == 0 then return nil end
    local total = 0
    for index = 1, #rows do total = total + rows[index].perSec end
    local parts = { "[ALIFE-PERF] hnd side=" .. summary.side .. " " .. tostring(math.floor(summary.windowS + 0.5)) .. "s total="
        .. string.format("%.1f", total) .. "ms/s top:" }
    for index = 1, math.min(Profiler.handlerTop, #rows) do
        local row = rows[index]
        parts[#parts + 1] = " " .. row.name .. "=" .. string.format("%.1f", row.perSec) .. "ms/s("
            .. string.format("%.3f", row.per) .. "ms x" .. string.format("%.0f", row.callsPerSec) .. "/s max" .. string.format("%.1f", row.max) .. ")"
    end
    return table.concat(parts)
end

function Profiler.tickSpan(group, name, started)
    local key = Profiler.names[group]
    if key == nil then key = {}; Profiler.names[group] = key end
    local full = key[name]
    if full == nil then full = group .. "." .. tostring(name); key[name] = full end
    local row = Profiler.ticks[full]
    if row == nil then
        row = { name = full, calls = 0, ms = 0, max = 0 }
        Profiler.ticks[full] = row
        Profiler.tickOrder[#Profiler.tickOrder + 1] = row
    end
    local elapsed = Profiler.nowMs() - started
    if elapsed < 0 then elapsed = 0 end
    row.calls = row.calls + 1
    row.ms = row.ms + elapsed
    if elapsed > row.max then row.max = elapsed end
end

function Profiler.uiSpan(name, started)
    local row = Profiler.ui[name]
    if row == nil then
        row = { name = name, calls = 0, ms = 0, max = 0 }
        Profiler.ui[name] = row
        Profiler.uiOrder[#Profiler.uiOrder + 1] = row
    end
    local elapsed = Profiler.nowMs() - started
    if elapsed < 0 then elapsed = 0 end
    row.calls = row.calls + 1
    row.ms = row.ms + elapsed
    if elapsed > row.max then row.max = elapsed end
end

function Profiler.uiBegin(name)
    Profiler.uiMarks[name] = Profiler.nowMs()
end

function Profiler.uiEnd(name)
    local started = Profiler.uiMarks[name]
    if started == nil then return end
    Profiler.uiMarks[name] = nil
    Profiler.uiSpan(name, started)
end

function Profiler.pushRing(slot, value)
    local size = Profiler.ringSize
    slot.ringAt = slot.ringAt % size + 1
    slot.ring[slot.ringAt] = value
    if slot.ringFill < size then slot.ringFill = slot.ringFill + 1 end
end

function Profiler.closeFrame()
    Profiler.sampling = false
    if Profiler.handlerSampling == true then Profiler.handlerSampled = (tonumber(Profiler.handlerSampled) or 0) + 1 end
    Profiler.handlerSampling = false
    Profiler.closedFrame = Profiler.frames
    Profiler.sampled = Profiler.sampled + 1
    for index = 1, #Profiler.order do
        local slot = Profiler.order[index]
        local spent = slot.ms
        slot.sum = slot.sum + spent
        slot.calls = slot.calls + slot.n
        if spent > slot.max then slot.max = spent end
        if slot.n > 0 then slot.frames = slot.frames + 1 end
        Profiler.pushRing(slot, spent)
        slot.ms, slot.n = 0, 0
    end
end

function Profiler.noteGap(gap)
    Profiler.gapSum = Profiler.gapSum + gap
    Profiler.gapN = Profiler.gapN + 1
    if gap > Profiler.gapMax then Profiler.gapMax = gap end
    if gap > 33 then Profiler.gapOver33 = Profiler.gapOver33 + 1 end
    if gap > 50 then Profiler.gapOver50 = Profiler.gapOver50 + 1 end
    Profiler.gapAt = Profiler.gapAt % Profiler.gapRingSize + 1
    Profiler.gapRing[Profiler.gapAt] = gap
    if Profiler.gapFill < Profiler.gapRingSize then Profiler.gapFill = Profiler.gapFill + 1 end
    local hook = Profiler.gapHook
    if hook ~= nil then hook(gap) end
end

function Profiler.percentile(values, count, fraction)
    if count <= 0 then return 0 end
    local scratch = Profiler.scratch
    for index = 1, count do scratch[index] = values[index] end
    for index = #scratch, count + 1, -1 do scratch[index] = nil end
    table.sort(scratch)
    local at = math.ceil(count * fraction)
    if at < 1 then at = 1 end
    if at > count then at = count end
    return scratch[at]
end

function Profiler.resetWindow(now)
    Profiler.windowAtMs = now
    Profiler.frames, Profiler.sampled, Profiler.spans = 0, 0, 0
    Profiler.handlerSampled = 0
    Profiler.gapSum, Profiler.gapN, Profiler.gapMax, Profiler.gapOver33, Profiler.gapOver50 = 0, 0, 0, 0, 0
    for index = 1, #Profiler.order do
        local slot = Profiler.order[index]
        slot.sum, slot.calls, slot.max, slot.frames = 0, 0, 0, 0
    end
    for index = 1, #Profiler.tickOrder do
        local row = Profiler.tickOrder[index]
        row.calls, row.ms, row.max = 0, 0, 0
    end
    for index = 1, #Profiler.handlerOrder do
        local row = Profiler.handlerOrder[index]
        row.ms, row.n, row.max = 0, 0, 0
    end
    for index = 1, #Profiler.uiOrder do
        local row = Profiler.uiOrder[index]
        row.calls, row.ms, row.max = 0, 0, 0
    end
    Profiler.snapshotSubsystems()
end

function Profiler.reset(now)
    Profiler.sampling = false
    Profiler.handlerSampling, Profiler.handlerPhase = false, 0
    Profiler.countdown = 0
    Profiler.lastBeatMs = nil
    Profiler.gapAt, Profiler.gapFill = 0, 0
    for index = 1, #Profiler.order do
        local slot = Profiler.order[index]
        slot.ms, slot.n, slot.ringAt, slot.ringFill = 0, 0, 0, 0
    end
    Profiler.resetWindow(now or Profiler.nowMs())
end

function Profiler.snapshotSubsystems()
    local runtime = ProjectALife.Runtime
    local subsystems = runtime ~= nil and type(runtime.metrics) == "table" and runtime.metrics.subsystems or nil
    local prev = {}
    if type(subsystems) == "table" then
        for name, timing in pairs(subsystems) do
            prev[name] = { calls = tonumber(timing.calls) or 0, ms = tonumber(timing.totalMs) or 0 }
        end
    end
    Profiler.prevSub = prev
end

function Profiler.attach()
    if Profiler.attached or type(Events) ~= "table" then return false end
    local event = Events.OnTickEvenPaused or Events.OnTick
    if event == nil or type(event.Add) ~= "function" then return false end
    event.Add(Profiler.beat)
    Profiler.attached, Profiler.event = true, event
    Profiler.metrics.attaches = Profiler.metrics.attaches + 1
    return true
end

function Profiler.detach()
    if not Profiler.attached then return false end
    local event = Profiler.event
    if event ~= nil and type(event.Remove) == "function" then event.Remove(Profiler.beat) end
    Profiler.attached, Profiler.event = false, nil
    Profiler.metrics.detaches = Profiler.metrics.detaches + 1
    return true
end

function Profiler.refresh(now)
    now = now or Profiler.nowMs()
    local live, expired = false, nil
    for reason, value in pairs(Profiler.reasons) do
        if value == true or (type(value) == "number" and value > now) then
            live = true
        else
            expired = expired or {}
            expired[#expired + 1] = reason
        end
    end
    if expired ~= nil then
        for index = 1, #expired do Profiler.reasons[expired[index]] = nil end
    end
    if live == Profiler.on then return live end
    Profiler.on = live
    if live then
        Profiler.onAtMs = now
        Profiler.reset(now)
        Profiler.attach()
    else
        Profiler.sampling = false
        Profiler.handlerSampling = false
        Profiler.detach()
    end
    return live
end

function Profiler.setForced(reason, flag)
    if flag == true then Profiler.reasons[reason] = true else Profiler.reasons[reason] = nil end
    return Profiler.refresh()
end

function Profiler.hold(reason, ms)
    local now = Profiler.nowMs()
    local until_ = now + (tonumber(ms) or Profiler.holdMs)
    local held = Profiler.reasons[reason]
    if held == true then return true end
    if type(held) == "number" and held - now >= (tonumber(ms) or Profiler.holdMs) * 0.5 then return Profiler.on end
    Profiler.reasons[reason] = until_
    return Profiler.refresh(now)
end

Profiler.offRow = "perf21_profiler_diag_only"
Profiler.handlerEvery = 2
Profiler.handlerSampling = false
Profiler.handlerSampled = 0
Profiler.handlerPhase = 0
Profiler.handlerFrameId = 0

function Profiler.offOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Profiler.offRow) == true
end

-- Diagnostics pref, blackbox recorder or a held admin report; no gate loaded keeps the old behaviour
function Profiler.handlerWanted()
    if Profiler.loud() then return true end
    local gate = ProjectALife.DiagGate
    if gate == nil or type(gate.on) ~= "function" then return true end
    return gate.on() == true
end

-- decided once per profiler sample; handler runners read only the flag
function Profiler.handlerTurn()
    if not Profiler.offOn() then return true end
    if not Profiler.handlerWanted() then
        Profiler.handlerPhase = 0
        return false
    end
    local phase = (tonumber(Profiler.handlerPhase) or 0) + 1
    if phase < Profiler.handlerEvery then
        Profiler.handlerPhase = phase
        return false
    end
    Profiler.handlerPhase = 0
    return true
end

function Profiler.handlerScale()
    if Profiler.offOn() then
        local n = tonumber(Profiler.handlerSampled) or 0
        if n > 0 then return Profiler.frames / n end
        return nil
    end
    if Profiler.sampled > 0 then return Profiler.frames / Profiler.sampled end
    return nil
end

function Profiler.handlerText()
    if not Profiler.offOn() then return "" end
    local wanted = "off"
    if Profiler.handlerWanted() then wanted = "on" end
    return " handlerEvery=" .. tostring(Profiler.sampleEvery * Profiler.handlerEvery) .. " handlerTiming=" .. wanted
end

function Profiler.beat()
    if not Profiler.on then return end
    local now = Profiler.nowMs()
    if Profiler.sampling then Profiler.closeFrame() end
    Profiler.frames = Profiler.frames + 1
    local last = Profiler.lastBeatMs
    if last ~= nil and now >= last then Profiler.noteGap(now - last) end
    Profiler.lastBeatMs = now
    if Profiler.frames % 30 == 0 and not Profiler.refresh(now) then return end
    if Profiler.windowAtMs == nil or now < Profiler.windowAtMs then
        Profiler.windowAtMs = now
    elseif now - Profiler.windowAtMs >= Profiler.windowMs then
        Profiler.summarize(now)
    end
    Profiler.countdown = Profiler.countdown - 1
    if Profiler.countdown <= 0 then
        Profiler.countdown = Profiler.sampleEvery
        Profiler.sampling = true
        Profiler.handlerSampling = Profiler.handlerTurn()
        if Profiler.handlerSampling then Profiler.handlerFrameId = (tonumber(Profiler.handlerFrameId) or 0) + 1 end
    end
end

function Profiler.subsystemRows(rows, windowS)
    local runtime = ProjectALife.Runtime
    local subsystems = runtime ~= nil and type(runtime.metrics) == "table" and runtime.metrics.subsystems or nil
    if type(subsystems) ~= "table" then return end
    for name, timing in pairs(subsystems) do
        local before = Profiler.prevSub[name] or { calls = 0, ms = 0 }
        local calls = (tonumber(timing.calls) or 0) - before.calls
        local spent = (tonumber(timing.totalMs) or 0) - before.ms
        if calls > 0 and spent >= 0 then
            rows[#rows + 1] = { name = "tick." .. tostring(name), perSec = spent / windowS, per = spent / calls,
                unit = "t", max = tonumber(timing.maximumMs) or 0, calls = calls }
        end
    end
end

function Profiler.census()
    local out = { bodies = 0, executed = 0, states = {}, lifecycle = {}, stateTotal = 0 }
    local fence = ProjectALife.AIFence
    if fence ~= nil and type(fence.owned) == "table" then
        for _ in pairs(fence.owned) do out.bodies = out.bodies + 1 end
    end
    local executor = ProjectALife.Executor
    if executor ~= nil and type(executor.order) == "table" then out.executed = #executor.order end
    local loop = ProjectALife.DecisionLoop
    if loop ~= nil and type(loop.states) == "table" then
        for _, state in pairs(loop.states) do
            local kind = type(state) == "table" and tostring(state.kind or "none") or "none"
            out.states[kind] = (out.states[kind] or 0) + 1
            out.stateTotal = out.stateTotal + 1
        end
    end
    local registry = ProjectALife.ActorRegistry
    if registry ~= nil and type(registry.records) == "table" then
        for _, actor in pairs(registry.records) do
            local life = type(actor) == "table" and tostring(actor.lifecycle or "none") or "none"
            out.lifecycle[life] = (out.lifecycle[life] or 0) + 1
        end
    end
    return out
end

function Profiler.sortedPairs(map)
    local names = {}
    for key in pairs(map) do names[#names + 1] = key end
    table.sort(names)
    return names
end

function Profiler.censusText(census)
    local parts = { "bodies=" .. tostring(census.bodies), "exec=" .. tostring(census.executed) }
    for _, kind in ipairs(Profiler.sortedPairs(census.states)) do
        parts[#parts + 1] = kind .. "=" .. tostring(census.states[kind])
    end
    local life = {}
    for _, kind in ipairs(Profiler.sortedPairs(census.lifecycle)) do
        life[#life + 1] = kind .. "=" .. tostring(census.lifecycle[kind])
    end
    if #life > 0 then parts[#parts + 1] = "life:" .. table.concat(life, ",") end
    return table.concat(parts, " ")
end

function Profiler.compose(now)
    now = now or Profiler.nowMs()
    local windowMs = now - (Profiler.windowAtMs or now)
    if windowMs < 1 then windowMs = 1 end
    local windowS = windowMs / 1000
    local summary = { side = Profiler.side(), atMs = now, windowMs = windowMs, windowS = windowS,
        frames = Profiler.frames, sampled = Profiler.sampled, every = Profiler.sampleEvery, rows = {} }
    local gapN = Profiler.gapN
    summary.gapAvg = gapN > 0 and Profiler.gapSum / gapN or 0
    summary.gapMax = Profiler.gapMax
    summary.gapOver33, summary.gapOver50 = Profiler.gapOver33, Profiler.gapOver50
    summary.gapP95 = Profiler.percentile(Profiler.gapRing, Profiler.gapFill, 0.95)
    summary.fps = summary.gapAvg > 0 and 1000 / summary.gapAvg or 0
    summary.spansPerSampled = Profiler.sampled > 0 and Profiler.spans / Profiler.sampled or 0
    local rows, total = summary.rows, 0
    if Profiler.sampled > 0 then
        local scale = Profiler.frames / Profiler.sampled
        for index = 1, #Profiler.order do
            local slot = Profiler.order[index]
            if slot.sum > 0 or slot.calls > 0 then
                local perFrame = slot.sum / Profiler.sampled
                rows[#rows + 1] = { name = slot.name, perSec = slot.sum * scale / windowS, per = perFrame,
                    unit = "f", max = slot.max, calls = slot.calls, nested = not slot.top }
                if slot.top then total = total + perFrame end
            end
        end
    end
    summary.frameMs = total
    for index = 1, #Profiler.tickOrder do
        local row = Profiler.tickOrder[index]
        if row.calls > 0 then
            rows[#rows + 1] = { name = row.name, perSec = row.ms / windowS, per = row.ms / row.calls,
                unit = "t", max = row.max, calls = row.calls }
        end
    end
    Profiler.subsystemRows(rows, windowS)
    table.sort(rows, function(left, right)
        if left.perSec ~= right.perSec then return left.perSec > right.perSec end
        return left.name < right.name
    end)
    summary.census = Profiler.census()
    local handlerScale = Profiler.handlerScale()
    summary.handlers = handlerScale ~= nil and Profiler.handlerRows(windowS, handlerScale) or {}
    local ui = {}
    for index = 1, #Profiler.uiOrder do
        local row = Profiler.uiOrder[index]
        if row.calls > 0 then
            ui[#ui + 1] = { name = row.name, perSec = row.ms / windowS, per = row.ms / row.calls,
                callsPerSec = row.calls / windowS, max = row.max }
        end
    end
    summary.ui = ui
    return summary
end

function Profiler.line(summary)
    local parts = { "[ALIFE-PERF] sum side=" .. summary.side .. " " .. tostring(math.floor(summary.windowS + 0.5)) .. "s"
        .. " frames=" .. tostring(summary.frames) .. " sampled=" .. tostring(summary.sampled)
        .. " fps=" .. string.format("%.1f", summary.fps)
        .. " gap=" .. string.format("%.1f", summary.gapAvg) .. "/" .. string.format("%.0f", summary.gapMax) .. "ms(avg/max)"
        .. " p95=" .. string.format("%.0f", summary.gapP95)
        .. " over33=" .. tostring(summary.gapOver33) .. " over50=" .. tostring(summary.gapOver50)
        .. " mod=" .. string.format("%.2f", summary.frameMs) .. "ms/f spans/f=" .. string.format("%.0f", summary.spansPerSampled) .. " top:" }
    local limit = math.min(Profiler.topCount, #summary.rows)
    for index = 1, limit do
        local row = summary.rows[index]
        parts[#parts + 1] = " " .. row.name .. "=" .. string.format("%.1f", row.perSec) .. "ms/s("
            .. string.format("%.2f", row.per) .. "ms/" .. row.unit .. " max" .. string.format("%.0f", row.max) .. ")"
    end
    if limit == 0 then parts[#parts + 1] = " none" end
    parts[#parts + 1] = " | npcs " .. Profiler.censusText(summary.census)
    return table.concat(parts)
end

function Profiler.loud()
    local reasons = Profiler.reasons
    return reasons.diagnostics == true or reasons.bench == true or reasons.report ~= nil
end

function Profiler.summarize(now)
    local summary = Profiler.compose(now)
    local line = Profiler.line(summary)
    Profiler.last, Profiler.lastLine = summary, line
    Profiler.metrics.windows = Profiler.metrics.windows + 1
    if summary.frames > 0 and Profiler.loud() and Profiler.metrics.windows % Profiler.loudEvery == 0 then
        Profiler.metrics.lines = Profiler.metrics.lines + 1
        Profiler.emit(line)
        local handlerLine = Profiler.handlerLine(summary)
        if handlerLine ~= nil then Profiler.emit(handlerLine) end
    end
    summary.handlerText = Profiler.handlerLine(summary)
    local hook = Profiler.summaryHook
    if hook ~= nil and summary.frames > 0 then hook(summary, now) end
    Profiler.resetWindow(now)
    return line
end

function Profiler.live()
    local out = { on = Profiler.on, rows = {}, sampled = Profiler.sampled, every = Profiler.sampleEvery }
    if not Profiler.on then return out end
    if Profiler.gapFill > 0 then
        local sum, max = 0, 0
        for index = 1, Profiler.gapFill do
            local gap = Profiler.gapRing[index]
            sum = sum + gap
            if gap > max then max = gap end
        end
        out.gapAvg, out.gapMax = sum / Profiler.gapFill, max
        out.fps = out.gapAvg > 0 and 1000 / out.gapAvg or 0
    end
    local total = 0
    for index = 1, #Profiler.order do
        local slot = Profiler.order[index]
        if slot.ringFill >= 4 then
            local sum = 0
            for at = 1, slot.ringFill do sum = sum + slot.ring[at] end
            local mean = sum / slot.ringFill
            if mean > 0 then
                out.rows[#out.rows + 1] = { name = slot.name, ms = mean, nested = not slot.top }
                if slot.top then total = total + mean end
            end
            out.ready = true
        end
    end
    out.frameMs = total
    table.sort(out.rows, function(left, right)
        if left.ms ~= right.ms then return left.ms > right.ms end
        return left.name < right.name
    end)
    return out
end

function Profiler.modsText()
    if type(getActivatedMods) ~= "function" then return "mods=unknown" end
    local list = getActivatedMods()
    if list == nil or type(list.size) ~= "function" or type(list.get) ~= "function" then return "mods=unknown" end
    local count, names = list:size(), {}
    for index = 0, math.min(count, Profiler.maxMods) - 1 do names[#names + 1] = tostring(list:get(index)) end
    local more = count > Profiler.maxMods and (" +" .. tostring(count - Profiler.maxMods) .. " more") or ""
    return "mods=" .. tostring(count) .. " " .. table.concat(names, ",") .. more
end

function Profiler.gameText()
    local core = type(getCore) == "function" and getCore() or nil
    if core == nil then return "game=unknown" end
    local text = "game="
    if type(core.getVersion) == "function" then text = text .. tostring(core:getVersion()) else text = text .. "unknown" end
    if type(core.getScreenWidth) == "function" and type(core.getScreenHeight) == "function" then
        text = text .. " screen=" .. tostring(core:getScreenWidth()) .. "x" .. tostring(core:getScreenHeight())
    end
    if type(core.getOptionMaxFPS) == "function" then text = text .. " fpsCap=" .. tostring(core:getOptionMaxFPS()) end
    return text
end

function Profiler.settingsLines()
    local lines = {}
    local runtime = ProjectALife.Runtime
    if runtime ~= nil then
        lines[#lines + 1] = "runtime enabled=" .. tostring(runtime.enabled) .. " started=" .. tostring(runtime.started)
            .. " tickIntervalMs=" .. tostring(runtime.tickIntervalMs) .. " tickBudget=" .. tostring(runtime.tickBudget)
    end
    lines[#lines + 1] = "profiler sampleEvery=" .. tostring(Profiler.sampleEvery) .. " windowMs=" .. tostring(Profiler.windowMs)
        .. " ringSize=" .. tostring(Profiler.ringSize) .. " holdMs=" .. tostring(Profiler.holdMs) .. Profiler.handlerText()
    local data = ProjectALife.AdminSettingsData
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    if type(data) ~= "table" or type(data.rows) ~= "table" or type(vars) ~= "table" then
        lines[#lines + 1] = "options: not readable here"
        return lines
    end
    local shown, changed = 0, 0
    for _, row in ipairs(data.rows) do
        local value = vars[row.key]
        if value ~= nil and value ~= row.default then
            changed = changed + 1
            if shown < Profiler.maxSettingLines then
                lines[#lines + 1] = "option " .. tostring(row.key) .. " = " .. tostring(value) .. " (default " .. tostring(row.default) .. ")"
                shown = shown + 1
            end
        end
    end
    if changed == 0 then lines[#lines + 1] = "options: all at their defaults" end
    if changed > shown then lines[#lines + 1] = "options: " .. tostring(changed - shown) .. " more changed, not shown" end
    return lines
end

function Profiler.runtimeLine()
    local runtime = ProjectALife.Runtime
    local metrics = runtime ~= nil and type(runtime.metrics) == "table" and runtime.metrics or nil
    if metrics == nil then return nil end
    local ram = ProjectALife.RamGuard
    local ramText = ram ~= nil and ram.runtimeText() or nil
    return "runtime ticks=" .. tostring(metrics.ticks) .. " lastTickMs=" .. tostring(metrics.lastTickMs)
        .. " maxTickMs=" .. tostring(metrics.maximumTickMs) .. " overruns=" .. tostring(metrics.overruns)
        .. " faults=" .. tostring(metrics.faults) .. " hitches=" .. tostring(metrics.hitchCount)
        .. (ramText ~= nil and (" " .. ramText) or "")
end

function Profiler.report(extra)
    Profiler.metrics.reports = Profiler.metrics.reports + 1
    local lines = { "[ALIFE-PERF] ===== A-Life performance report begin =====" }
    local version = ProjectALife.Version
    local build = type(version) == "table" and type(version.title) == "function" and version.title("A-Life") or "A-Life"
    lines[#lines + 1] = "[ALIFE-PERF] " .. tostring(build) .. " side=" .. Profiler.side() .. " profiler="
        .. (Profiler.on and "on" or "off") .. " atMs=" .. tostring(Profiler.nowMs())
    lines[#lines + 1] = "[ALIFE-PERF] " .. Profiler.gameText()
    lines[#lines + 1] = "[ALIFE-PERF] " .. Profiler.modsText()
    if Profiler.lastLine ~= nil then
        lines[#lines + 1] = Profiler.lastLine
    else
        lines[#lines + 1] = "[ALIFE-PERF] no full window yet (one line every " .. tostring(math.floor(Profiler.windowMs / 1000)) .. " s while the profiler is on)"
    end
    if Profiler.last ~= nil and Profiler.last.handlerText ~= nil then lines[#lines + 1] = Profiler.last.handlerText end
    if Profiler.on and Profiler.sampled > 0 then
        local partial = Profiler.compose(Profiler.nowMs())
        lines[#lines + 1] = (string.gsub(Profiler.line(partial), "sum side=", "now side=", 1))
        local partialHandlers = Profiler.handlerLine(partial)
        if partialHandlers ~= nil then lines[#lines + 1] = (string.gsub(partialHandlers, "hnd side=", "hnd-now side=", 1)) end
    end
    local registry = ProjectALife.Handlers
    if registry ~= nil and type(registry.line) == "function" then lines[#lines + 1] = "[ALIFE-PERF] " .. registry.line() end
    for _, line in ipairs(extra or {}) do lines[#lines + 1] = "[ALIFE-PERF] " .. tostring(line) end
    local runtimeLine = Profiler.runtimeLine()
    if runtimeLine ~= nil then lines[#lines + 1] = "[ALIFE-PERF] " .. runtimeLine end
    for _, line in ipairs(Profiler.settingsLines()) do lines[#lines + 1] = "[ALIFE-PERF] " .. line end
    lines[#lines + 1] = "[ALIFE-PERF] ===== end of report ====="
    return lines
end

function Profiler.dump(extra)
    local lines = Profiler.report(extra)
    Profiler.reporting = true
    Profiler.emit(table.concat(lines, "\n"))
    Profiler.reporting = false
    return lines
end

function Profiler.payload()
    local line = Profiler.lastLine
    return { side = Profiler.side(), on = Profiler.on, line = line, text = line ~= nil and string.sub(line, 14) or nil,
        atMs = Profiler.last ~= nil and Profiler.last.atMs or nil }
end

return Profiler
