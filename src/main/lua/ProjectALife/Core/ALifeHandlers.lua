require "ProjectALife/Core/ALifeProfiler"
require "ProjectALife/Core/ALifeFeatures"
ProjectALife = ProjectALife or {}

if ProjectALife.Handlers ~= nil then return ProjectALife.Handlers end

local Handlers = {
    events = {},
    byName = {},
    sampleEvery = { OnZombieUpdate = 16, LoadGridsquare = 16 },
    metrics = { adds = 0, removed = 0, replaced = 0, binds = 0, faults = 0, pausedSkips = 0, suppressed = 0, muted = 0, unmuted = 0,
        latched = 0, latchSkips = 0 },
    guard = { windowMs = 10000, muteAfter = 200, muteMs = 20000, logFirst = 3, logEvery = 100 },
    hotGuard = { windowMs = 10000, muteAfter = 10, muteMs = 20000, muteMaxMs = 300000, logFirst = 3, logEvery = 100 },
    latch = { after = 5, ms = 2000, maxMs = 60000 },
    latches = {},
    muted = {},
    lastError = nil,
    varargs = true,
}
ProjectALife.Handlers = Handlers

function Handlers.slot(event)
    local slot = Handlers.events[event]
    if slot == nil then
        slot = { event = event, list = {}, count = 0, bound = nil, phase = 0, live = 0,
            sampleEvery = Handlers.sampleEvery[event] or 1 }
        slot.run = Handlers.runner(slot)
        Handlers.events[event] = slot
    end
    return slot
end

function Handlers.guardOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("perferr_handler_guard") == true
end

function Handlers.hotOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("perfpass_hot") == true
end

function Handlers.activeGuard()
    if Handlers.hotOn() then return Handlers.hotGuard end
    return Handlers.guard
end

function Handlers.silent() end

function Handlers.muteSpan(entry, now, guard)
    if guard.muteMaxMs == nil then return guard.muteMs end
    local rounds = entry.muteRounds or 0
    if entry.lastMutedAt == nil or now - entry.lastMutedAt > guard.muteMaxMs * 2 then rounds = 0 end
    entry.muteRounds, entry.lastMutedAt = rounds + 1, now
    return math.min(guard.muteMaxMs, guard.muteMs * 2 ^ rounds)
end

function Handlers.mute(entry, now)
    local guard = Handlers.activeGuard()
    entry.original, entry.wasSafe = entry.fn, entry.safe
    entry.fn, entry.safe = Handlers.silent, true
    local muteMs = Handlers.muteSpan(entry, now, guard)
    entry.mutedUntil = now + muteMs
    Handlers.muted[#Handlers.muted + 1] = entry
    Handlers.metrics.muted = Handlers.metrics.muted + 1
    if type(print) == "function" then
        print("[ALIFE-HANDLERS] muted " .. tostring(entry.label or entry.name) .. " for " .. math.floor(muteMs / 1000)
            .. " s after " .. tostring(entry.windowCount) .. " errors: " .. tostring(Handlers.lastError))
    end
end

function Handlers.latchedCall(key, fn, a, b)
    local state = Handlers.latches[key]
    if state ~= nil and state.untilMs ~= nil then
        if (Handlers.clock() or 0) < state.untilMs then
            Handlers.metrics.latchSkips = Handlers.metrics.latchSkips + 1
            return true
        end
        state.untilMs = nil
    end
    local ok, err = pcall(fn, a, b)
    if ok then
        if state ~= nil then state.fails, state.trips = 0, 0 end
        return true
    end
    if state == nil then
        state = { fails = 0, trips = 0 }
        Handlers.latches[key] = state
    end
    state.fails = state.fails + 1
    state.lastError = err
    local latch = Handlers.latch
    if state.fails >= latch.after and Handlers.hotOn() then
        local span = math.min(latch.maxMs, latch.ms * 2 ^ state.trips)
        state.untilMs, state.trips, state.fails = (Handlers.clock() or 0) + span, state.trips + 1, 0
        Handlers.metrics.latched = Handlers.metrics.latched + 1
        if type(print) == "function" then
            print("[ALIFE-HANDLERS] paused " .. tostring(key) .. " for " .. math.floor(span / 1000) .. " s after "
                .. latch.after .. " failures in a row: " .. tostring(err))
        end
    end
    return false, err
end

function Handlers.rowFault(entry, err)
    if Handlers.guardOn() ~= true then return err end
    local guard, now = Handlers.activeGuard(), Handlers.clock() or 0
    local count = entry.windowCount
    if count == nil or now - (entry.windowAt or 0) >= guard.windowMs then
        entry.windowAt, entry.windowCount = now, 1
        return err
    end
    count = count + 1
    entry.windowCount = count
    if count >= guard.muteAfter and entry.original == nil then Handlers.mute(entry, now) end
    if count <= guard.logFirst or count % guard.logEvery == 0 then return err end
    Handlers.metrics.suppressed = Handlers.metrics.suppressed + 1
    return nil
end

function Handlers.fault(entry, err)
    entry.faults = entry.faults + 1
    Handlers.metrics.faults = Handlers.metrics.faults + 1
    Handlers.lastError = entry.label .. ": " .. tostring(err)
    return Handlers.rowFault(entry, err)
end

function Handlers.service()
    local list = Handlers.muted
    if #list == 0 then return 0 end
    local now = Handlers.clock() or 0
    local freed = 0
    for index = #list, 1, -1 do
        local row = list[index]
        if now >= (row.mutedUntil or 0) then
            local entry = row
            if row.event ~= nil then entry = Handlers.byName[row.event .. ":" .. tostring(row.name)] or row end
            if entry.original ~= nil then entry.fn, entry.safe = entry.original, entry.wasSafe end
            entry.original, entry.wasSafe, entry.mutedUntil = nil, nil, nil
            entry.windowCount, entry.windowAt = nil, nil
            row.original, row.wasSafe, row.mutedUntil = nil, nil, nil
            row.windowCount, row.windowAt = nil, nil
            table.remove(list, index)
            freed = freed + 1
            Handlers.metrics.unmuted = Handlers.metrics.unmuted + 1
        end
    end
    return freed
end

function Handlers.guardLine()
    local m = Handlers.metrics
    return "HandlerGuard on=" .. tostring(Handlers.guardOn()) .. " faults=" .. m.faults .. " suppressed=" .. m.suppressed
        .. " muted=" .. m.muted .. " unmuted=" .. m.unmuted .. " mutedNow=" .. #Handlers.muted .. " unbound=" .. (Handlers.metrics.unbound or 0) .. " last=" .. tostring(Handlers.lastError)
end

function Handlers.due(entry)
    local phase = entry.phase + 1
    if phase < entry.every then
        entry.phase = phase
        return false
    end
    entry.phase = 0
    return true
end

function Handlers.isPaused()
    return type(isGamePaused) == "function" and isGamePaused() == true
end

Handlers.allocRows = {}
Handlers.allocSinceMs = nil

-- perf21: at most one measured call per handler frame, round robin over that frame's calls
function Handlers.allocCap()
    local probe = ProjectALife.Profiler
    local frame = probe.handlerFrameId
    if Handlers.allocFrame ~= frame then
        Handlers.allocFrame = frame
        Handlers.allocCapped = type(probe.offOn) == "function" and probe.offOn() == true
        local span = math.max(1, tonumber(Handlers.allocSeen) or 1)
        Handlers.allocSpan = span
        Handlers.allocPick = (tonumber(Handlers.allocPick) or 0) % span + 1
        Handlers.allocSeen = 0
    end
    local seen = (tonumber(Handlers.allocSeen) or 0) + 1
    Handlers.allocSeen = seen
    if Handlers.allocCapped ~= true then return true end
    return seen == Handlers.allocPick
end

function Handlers.allocFramesPer()
    local probe = ProjectALife.Profiler
    return (tonumber(probe.sampleEvery) or 1) * (tonumber(probe.handlerEvery) or 1)
end

function Handlers.heapBefore()
    local tick = (Handlers.allocTick or 0) + 1
    Handlers.allocTick = tick
    if Handlers.allocFlag == nil or tick % 256 == 0 then
        local lab = ProjectALife.Experiments
        Handlers.allocFlag = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf14_alloc_attrib") == true
    end
    if Handlers.allocFlag ~= true and Handlers.allocSinceMs ~= nil then
        Handlers.allocRows = {}
        Handlers.allocSinceMs = nil
    end
    if Handlers.allocFlag ~= true or type(collectgarbage) ~= "function" then return nil end
    if Handlers.allocCap() ~= true then return nil end
    local ok, kb = pcall(collectgarbage, "count")
    if ok and type(kb) == "number" then return kb end
    return nil
end

function Handlers.heapAfter(label, before, weight)
    local ok, kb = pcall(collectgarbage, "count")
    if not ok or type(kb) ~= "number" then return end
    local grown = kb - before
    if grown <= 0 then return end
    if Handlers.allocCapped == true then weight = weight * (Handlers.allocSpan or 1) * Handlers.allocFramesPer() end
    local row = Handlers.allocRows[label]
    if row == nil then
        row = { kb = 0, n = 0 }
        Handlers.allocRows[label] = row
        if Handlers.allocSinceMs == nil then Handlers.allocSinceMs = Handlers.clock() end
    end
    row.kb, row.n = row.kb + grown * weight, row.n + weight
end

function Handlers.allocLine()
    local list = {}
    for label, row in pairs(Handlers.allocRows) do list[#list + 1] = { label = label, kb = row.kb, n = row.n } end
    if #list == 0 or Handlers.allocSinceMs == nil then return nil end
    table.sort(list, function(a, b)
        if a.kb ~= b.kb then return a.kb > b.kb end
        return a.label < b.label
    end)
    local span = math.max(1, ((Handlers.clock() or 0) - Handlers.allocSinceMs) / 1000)
    local parts = {}
    for index = 1, math.min(8, #list) do
        parts[index] = list[index].label .. "=" .. string.format("%.1f", list[index].kb / span) .. "KBs/" .. string.format("%.1f", list[index].kb / math.max(1, list[index].n)) .. "KBcall"
    end
    return "positive whole-VM heap growth per handler (noisy) spanS=" .. string.format("%.0f", span) .. " " .. table.concat(parts, ",")
end

function Handlers.timed(slot, list, count, paused, ...)
    local probe = ProjectALife.Profiler
    local failure = nil
    local profiling = probe.handlerSampling == true
    local trace = slot.traced == true and ProjectALife.SpikeTrace or nil
    local sampled = profiling and slot.sampleEvery == 1
    if profiling and not sampled then
        slot.phase = slot.phase + 1
        if slot.phase >= slot.sampleEvery then
            slot.phase = 0
            sampled = true
        end
    end
    for index = 1, count do
        local entry = list[index]
        if not (paused and entry.live) and (entry.every == 1 or Handlers.due(entry)) then
            local started = (sampled or trace ~= nil) and probe.nowMs() or nil
            local heap = sampled and Handlers.heapBefore() or nil
            if entry.safe then
                entry.fn(...)
            else
                local ok, err = pcall(entry.fn, ...)
                if not ok and failure == nil then failure = Handlers.fault(entry, err) end
            end
            if sampled then probe.handlerSpan(entry.label, started, slot.sampleEvery) end
            if trace ~= nil then trace.noteHnd(entry.label, probe.nowMs() - started) end
            if heap ~= nil then Handlers.heapAfter(entry.label, heap, slot.sampleEvery) end
        end
    end
    if failure ~= nil then error(failure, 0) end
end

-- One-argument runner: the hot one-argument events, and every event while row handlers_varargs is off.
function Handlers.runnerOne(slot)
    local probe = ProjectALife.Profiler
    return function(arg)
        local list, count = slot.list, slot.count
        if slot.simple == true and probe.handlerSampling ~= true and slot.traced ~= true then
            local failure = nil
            for index = 1, count do
                local entry = list[index]
                if entry.safe then
                    entry.fn(arg)
                else
                    local ok, err = pcall(entry.fn, arg)
                    if not ok and failure == nil then failure = Handlers.fault(entry, err) end
                end
            end
            if failure ~= nil then error(failure, 0) end
            return
        end
        local paused = slot.live > 0 and Handlers.isPaused()
        if probe.handlerSampling == true or slot.traced == true then return Handlers.timed(slot, list, count, paused, arg) end
        local failure = nil
        for index = 1, count do
            local entry = list[index]
            if not (paused and entry.live) and (entry.every == 1 or Handlers.due(entry)) then
                if entry.safe then
                    entry.fn(arg)
                else
                    local ok, err = pcall(entry.fn, arg)
                    if not ok and failure == nil then failure = Handlers.fault(entry, err) end
                end
            end
        end
        if failure ~= nil then error(failure, 0) end
    end
end

-- Engine events that carry at most one argument keep the one-argument runner (no vararg cost per call).
Handlers.narrow = { OnTick = true, OnTickEvenPaused = true, OnZombieUpdate = true, LoadGridsquare = true,
    ReuseGridsquare = true, OnRenderTick = true, OnPreUIDraw = true, OnPostUIDraw = true,
    OnPostRender = true, EveryOneMinute = true, EveryTenMinutes = true, EveryHours = true, EveryDays = true,
    OnKeyPressed = true, OnKeyStartPressed = true, OnKeyKeepPressed = true, OnZombieDead = true,
    OnGameStart = true, OnSave = true }

-- Every other event: each argument goes on to each handler through the vararg, no table per call.
function Handlers.runner(slot)
    local probe = ProjectALife.Profiler
    local one = Handlers.runnerOne(slot)
    if Handlers.narrow[slot.event] == true then return one end
    return function(...)
        if Handlers.varargs ~= true then return one((...)) end
        local list, count = slot.list, slot.count
        if slot.simple == true and probe.handlerSampling ~= true and slot.traced ~= true then
            local failure = nil
            for index = 1, count do
                local entry = list[index]
                if entry.safe then
                    entry.fn(...)
                else
                    local ok, err = pcall(entry.fn, ...)
                    if not ok and failure == nil then failure = Handlers.fault(entry, err) end
                end
            end
            if failure ~= nil then error(failure, 0) end
            return
        end
        local paused = slot.live > 0 and Handlers.isPaused()
        if probe.handlerSampling == true or slot.traced == true then return Handlers.timed(slot, list, count, paused, ...) end
        local failure = nil
        for index = 1, count do
            local entry = list[index]
            if not (paused and entry.live) and (entry.every == 1 or Handlers.due(entry)) then
                if entry.safe then
                    entry.fn(...)
                else
                    local ok, err = pcall(entry.fn, ...)
                    if not ok and failure == nil then failure = Handlers.fault(entry, err) end
                end
            end
        end
        if failure ~= nil then error(failure, 0) end
    end
end

function Handlers.varargsOn()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.features) ~= "table" or lab.features.handlers_varargs == nil then return true end
    return lab.enabled("handlers_varargs") == true
end

function Handlers.noteUnbound(event)
    local lab = ProjectALife.Experiments
    if lab == nil or lab.enabled("audfix_a18_unbound") ~= true then return end
    Handlers.unbound = Handlers.unbound or {}
    if Handlers.unbound[event] == true then return end
    Handlers.unbound[event] = true
    Handlers.metrics.unbound = (Handlers.metrics.unbound or 0) + 1
    print("[ALIFE-HANDLERS] event not available: " .. tostring(event))
end

function Handlers.bind(event)
    if type(Events) ~= "table" then return false end
    local source = Events[event]
    if source == nil or type(source.Add) ~= "function" then
        Handlers.noteUnbound(event)
        return false
    end
    local slot = Handlers.slot(event)
    if slot.bound == source then return true end
    source.Add(slot.run)
    slot.bound = source
    Handlers.metrics.binds = Handlers.metrics.binds + 1
    return true
end

function Handlers.pausedEvent()
    if type(Events) == "table" and Events.OnTickEvenPaused ~= nil then return "OnTickEvenPaused" end
    return "OnTick"
end

function Handlers.liveCount(list, count)
    local live = 0
    for index = 1, count do
        if list[index].live == true then live = live + 1 end
    end
    return live
end

function Handlers.put(slot, list, count)
    slot.list, slot.count = list, count
    slot.live = Handlers.liveCount(list, count)
    local simple = slot.live == 0
    for index = 1, count do
        if list[index].every ~= 1 then simple = false end
    end
    slot.simple = simple
end

function Handlers.without(list, count, skip)
    local out, kept = {}, 0
    for index = 1, count do
        if index ~= skip then
            kept = kept + 1
            out[kept] = list[index]
        end
    end
    return out, kept
end

function Handlers.add(event, name, fn, opts)
    if type(event) ~= "string" or type(name) ~= "string" or type(fn) ~= "function" then return nil end
    opts = opts or {}
    local slot = Handlers.slot(event)
    local raw = fn
    local feature = ProjectALife.Features ~= nil and ProjectALife.Features.handlers[name] or nil
    if feature ~= nil then fn = ProjectALife.Features.wrap(feature, raw) end
    local entry = { event = event, name = name, fn = fn, raw = raw, feature = feature, label = opts.label or (name .. " " .. event),
        every = math.max(1, math.floor(tonumber(opts.every) or 1)), phase = 0, safe = opts.safe == true,
        live = opts.live == true, faults = 0 }
    local list, count = {}, slot.count
    local at = nil
    for index = 1, count do
        list[index] = slot.list[index]
        if list[index].name == name then at = index end
    end
    if at ~= nil then
        list[at] = entry
        Handlers.metrics.replaced = Handlers.metrics.replaced + 1
    else
        count = count + 1
        list[count] = entry
    end
    Handlers.put(slot, list, count)
    Handlers.byName[event .. ":" .. name] = entry
    Handlers.metrics.adds = Handlers.metrics.adds + 1
    Handlers.bind(event)
    return entry
end

function Handlers.remove(event, which)
    local slot = Handlers.events[event]
    if slot == nil then return false end
    for index = 1, slot.count do
        local entry = slot.list[index]
        if entry.name == which or entry.fn == which or entry.raw == which then
            local list, count = Handlers.without(slot.list, slot.count, index)
            Handlers.put(slot, list, count)
            Handlers.byName[event .. ":" .. entry.name] = nil
            Handlers.metrics.removed = Handlers.metrics.removed + 1
            return true
        end
    end
    return false
end

function Handlers.replace(event, which, fn)
    local slot = Handlers.events[event]
    if slot == nil or type(fn) ~= "function" then return false end
    for index = 1, slot.count do
        local entry = slot.list[index]
        if entry.name == which or entry.fn == which or entry.raw == which then
            local copy = {}
            for key, value in pairs(entry) do copy[key] = value end
            copy.raw = fn
            copy.fn = entry.feature ~= nil and ProjectALife.Features.wrap(entry.feature, fn) or fn
            local list = {}
            for at = 1, slot.count do list[at] = slot.list[at] end
            list[index] = copy
            Handlers.put(slot, list, slot.count)
            Handlers.byName[event .. ":" .. entry.name] = copy
            Handlers.metrics.replaced = Handlers.metrics.replaced + 1
            return true
        end
    end
    return false
end

function Handlers.reset()
    Handlers.events, Handlers.byName, Handlers.frameMs, Handlers.muted = {}, {}, nil, {}
    Handlers.latches = {}
end

function Handlers.count(event)
    local slot = Handlers.events[event]
    return slot ~= nil and slot.count or 0
end

function Handlers.names(event)
    local out = {}
    local slot = Handlers.events[event]
    if slot ~= nil then
        for index = 1, slot.count do out[index] = slot.list[index].name end
    end
    return out
end

function Handlers.snapshot()
    local out = { events = 0, handlers = 0, faults = Handlers.metrics.faults, binds = Handlers.metrics.binds }
    for _, slot in pairs(Handlers.events) do
        out.events = out.events + 1
        out.handlers = out.handlers + slot.count
    end
    return out
end

function Handlers.line()
    local names = {}
    for event in pairs(Handlers.events) do names[#names + 1] = event end
    table.sort(names)
    local total, parts = 0, {}
    for index = 1, #names do
        local slot = Handlers.events[names[index]]
        total = total + slot.count
        parts[#parts + 1] = names[index] .. "=" .. slot.count
    end
    local text = "handlers events=" .. #names .. " total=" .. total .. " " .. table.concat(parts, " ")
    local loader = ProjectALife.SquareLoad
    if loader ~= nil and type(loader.qaLine) == "function" then text = text .. " | " .. string.gsub(loader.qaLine(), "^%[ALIFE%-QA%] ", "") end
    return text
end

function Handlers.stamp()
    if type(getTimestampMs) == "function" then Handlers.frameMs = getTimestampMs() end
    Handlers.varargs = Handlers.varargsOn()
    if #Handlers.muted > 0 then Handlers.service() end
end

function Handlers.clock()
    local stamp = Handlers.frameMs
    if stamp ~= nil then return stamp end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return nil
end

Handlers.add(Handlers.pausedEvent(), "ALifeHandlersClock", Handlers.stamp, { safe = true })

return Handlers
