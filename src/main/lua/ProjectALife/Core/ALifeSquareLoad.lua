require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Core/ALifePerf"
require "ProjectALife/Core/ALifeExperiments"
ProjectALife = ProjectALife or {}

if ProjectALife.SquareLoad ~= nil then return ProjectALife.SquareLoad end

local SquareLoad = {
    ring = {},
    head = 1,
    tail = 1,
    count = 0,
    capacity = 4096,
    consumers = {},
    consumerCount = 0,
    enabled = true,
    minPerFrame = 16,
    checkEvery = 8,
    baseBudgetMs = 2,
    fastMinPerFrame = 32,
    fastCheckEvery = 16,
    timeEvery = 8,
    timedCalls = 0,
    fast = false,
    bodiesFast = false,
    gated = false,
    SKIP_CHUNK = { skip = "chunk" },
    round = 0,
    stamp = 0,
    chunk = nil,
    posChunk = nil,
    posX = 0,
    posY = 0,
    lastError = nil,
    draining = false,
    inlineFrame = nil,
    inlineOn = false,
    inlineBodies = false,
    inlineRoundMs = 2,
    metrics = { queued = 0, drained = 0, inline = 0, stale = 0, overflow = 0, frames = 0, peak = 0, faults = 0, spentMs = 0,
        inlineGated = 0, inlineMs = 0 },
}
ProjectALife.SquareLoad = SquareLoad

function SquareLoad.nowMs()
    if type(SquareLoad.clock) == "function" then return SquareLoad.clock() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function SquareLoad.budgetMs()
    local perf = ProjectALife.Perf
    return SquareLoad.baseBudgetMs / (perf ~= nil and perf.scale("squareBudgetDivisor") or 1)
end

SquareLoad.needs = { body = true, building = true }

function SquareLoad.add(name, fn, opts)
    if type(name) ~= "string" or type(fn) ~= "function" then return false end
    local need = type(opts) == "table" and SquareLoad.needs[opts.need] == true and opts.need or nil
    for index = 1, SquareLoad.consumerCount do
        local row = SquareLoad.consumers[index]
        if row.name == name then
            row.fn, row.need, row.skipChunk, row.skipRound = fn, need, nil, nil
            return true
        end
    end
    SquareLoad.consumerCount = SquareLoad.consumerCount + 1
    SquareLoad.consumers[SquareLoad.consumerCount] = { name = name, fn = fn, label = name .. " LoadGridsquare", need = need }
    return true
end

function SquareLoad.remove(name)
    for index = 1, SquareLoad.consumerCount do
        if SquareLoad.consumers[index].name == name then
            table.remove(SquareLoad.consumers, index)
            SquareLoad.consumerCount = SquareLoad.consumerCount - 1
            return true
        end
    end
    return false
end

function SquareLoad.bodies(square)
    if square == nil or type(square.getStaticMovingObjects) ~= "function" then return nil, 0 end
    if SquareLoad.current ~= square then
        local list = square:getStaticMovingObjects()
        if list == nil or type(list.size) ~= "function" then return nil, 0 end
        return list, list:size()
    end
    if SquareLoad.bodyList == nil then
        local list = nil
        if SquareLoad.bodiesFast == true and type(square.getDeadBody) == "function" and square:getDeadBody() == nil then
            SquareLoad.bodyList, SquareLoad.bodySize = false, 0
            return nil, 0
        end
        list = square:getStaticMovingObjects()
        if list == nil or type(list.size) ~= "function" then
            SquareLoad.bodyList, SquareLoad.bodySize = false, 0
        else
            SquareLoad.bodyList, SquareLoad.bodySize = list, list:size()
        end
    end
    if SquareLoad.bodyList == false then return nil, 0 end
    return SquareLoad.bodyList, SquareLoad.bodySize
end

function SquareLoad.runOne(square)
    local probe = ProjectALife.Profiler
    local timed = probe.handlerSampling == true
    local weight = 1
    if timed and SquareLoad.fast == true then
        local calls = SquareLoad.timedCalls + 1
        if calls >= SquareLoad.timeEvery then
            calls = 0
            weight = SquareLoad.timeEvery
        else
            timed = false
        end
        SquareLoad.timedCalls = calls
    end
    local failure = nil
    SquareLoad.current, SquareLoad.bodyList = square, nil
    for index = 1, SquareLoad.consumerCount do
        local row = SquareLoad.consumers[index]
        local started = timed and probe.nowMs() or nil
        local ok, err = pcall(row.fn, square)
        if not ok then
            SquareLoad.metrics.faults = SquareLoad.metrics.faults + 1
            SquareLoad.lastError = row.name .. ": " .. tostring(err)
            local shown = err
            local guard = ProjectALife.Handlers
            if guard ~= nil and type(guard.rowFault) == "function" then shown = guard.rowFault(row, err) end
            if failure == nil then failure = shown end
        end
        if started ~= nil then probe.handlerSpan(row.label, started, weight) end
    end
    SquareLoad.current, SquareLoad.bodyList, SquareLoad.chunk = nil, nil, nil
    return failure
end

function SquareLoad.fault(row, err, failure)
    SquareLoad.metrics.faults = SquareLoad.metrics.faults + 1
    SquareLoad.lastError = row.name .. ": " .. tostring(err)
    local shown = err
    local guard = ProjectALife.Handlers
    if guard ~= nil and type(guard.rowFault) == "function" then shown = guard.rowFault(row, err) end
    if failure == nil then return shown end
    return failure
end

function SquareLoad.runGated(square, chunk)
    local probe = ProjectALife.Profiler
    local timed = probe.sampling == true
    local weight = 1
    if timed then
        local calls = SquareLoad.timedCalls + 1
        if calls >= SquareLoad.timeEvery then
            calls = 0
            weight = SquareLoad.timeEvery
        else
            timed = false
        end
        SquareLoad.timedCalls = calls
    end
    local failure = nil
    local round, skip = SquareLoad.round, SquareLoad.SKIP_CHUNK
    local consumers = SquareLoad.consumers
    local bodySize, building, buildingRead = nil, nil, false
    SquareLoad.current, SquareLoad.bodyList = square, nil
    for index = 1, SquareLoad.consumerCount do
        local row = consumers[index]
        if row.skipRound ~= round or row.skipChunk ~= chunk then
            local need, call = row.need, true
            if need == "body" then
                if bodySize == nil then
                    if SquareLoad.bodiesFast == true and square:getDeadBody() == nil then
                        SquareLoad.bodyList, SquareLoad.bodySize = false, 0
                        bodySize = 0
                    else
                        local _, size = SquareLoad.bodies(square)
                        bodySize = size
                    end
                end
                call = bodySize > 0
            elseif need == "building" then
                if not buildingRead then
                    buildingRead = true
                    local of = square.getBuilding
                    building = of ~= nil and of(square) or nil
                end
                call = building ~= nil
            end
            if call then
                local started = timed and probe.nowMs() or nil
                local ok, result = pcall(row.fn, square)
                if not ok then
                    failure = SquareLoad.fault(row, result, failure)
                elseif result == skip then
                    row.skipChunk, row.skipRound = chunk, round
                end
                if started ~= nil then probe.handlerSpan(row.label, started, weight) end
            end
        end
    end
    SquareLoad.current, SquareLoad.bodyList, SquareLoad.chunk = nil, nil, nil
    return failure
end

function SquareLoad.stale(square)
    local chunkOf = square.getChunk
    return chunkOf ~= nil and chunkOf(square) == nil
end

function SquareLoad.rowOn(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function SquareLoad.chunkPos(square)
    local chunk = SquareLoad.chunk
    if chunk == nil then return nil, nil end
    if SquareLoad.posChunk ~= chunk then
        SquareLoad.posChunk = chunk
        SquareLoad.posX, SquareLoad.posY = square:getX(), square:getY()
    end
    return SquareLoad.posX, SquareLoad.posY
end

-- perf26: overflow squares run inline with the drain context; a new round opens per ms or after a drain round.
function SquareLoad.inlineCtx(square)
    local lab = ProjectALife.Experiments
    local row = lab ~= nil and type(lab.features) == "table" and lab.features.perf26_square_inline_ctx or nil
    if type(row) ~= "table" or row.enabled ~= true then return false end
    local chunkOf = square.getChunk
    local chunk = chunkOf ~= nil and chunkOf(square) or nil
    if chunk == nil then return false end
    local now = SquareLoad.nowMs()
    if SquareLoad.inlineRound ~= SquareLoad.round or SquareLoad.inlineAt ~= now then
        SquareLoad.inlineAt = now
        SquareLoad.inlineOn = SquareLoad.rowOn("perfh_square_ctx")
        SquareLoad.inlineBodies = SquareLoad.inlineOn and SquareLoad.rowOn("perfh_square_bodies")
        if SquareLoad.inlineOn then
            SquareLoad.round, SquareLoad.stamp, SquareLoad.posChunk = SquareLoad.round + 1, now, nil
        end
        SquareLoad.inlineRound = SquareLoad.round
    end
    if SquareLoad.inlineOn ~= true then return false end
    SquareLoad.chunk = chunk
    return true
end

function SquareLoad.runInline(square)
    local wasFast, wasBodies = SquareLoad.fast, SquareLoad.bodiesFast
    SquareLoad.fast, SquareLoad.bodiesFast = true, SquareLoad.inlineBodies == true
    local failure = SquareLoad.runOne(square)
    SquareLoad.fast, SquareLoad.bodiesFast = wasFast, wasBodies
    return failure
end

-- The two inline paths share the inline round fields, so one square takes exactly one of them:
-- the gated one while perf18_square_gate is on (the same consumer gating as the drain), else the perf26 one.
function SquareLoad.gateInline()
    local lab = ProjectALife.Experiments
    local row = lab ~= nil and type(lab.features) == "table" and lab.features.perf18_square_gate or nil
    return type(row) == "table" and row.enabled == true
end

function SquareLoad.inlineGated(square)
    if SquareLoad.draining == true then return false end
    local guard = ProjectALife.Handlers
    local frame = guard ~= nil and guard.frameMs or nil
    if frame == nil then return false end
    if SquareLoad.inlineFrame ~= frame then
        SquareLoad.inlineFrame = frame
        SquareLoad.inlineOn = SquareLoad.rowOn("perfh_square_ctx") and SquareLoad.rowOn("perf18_square_gate")
        SquareLoad.inlineBodies = SquareLoad.inlineOn and SquareLoad.rowOn("perfh_square_bodies")
        SquareLoad.inlineRound = nil
    end
    if SquareLoad.inlineOn ~= true then return false end
    local chunkOf = square.getChunk
    local chunk = chunkOf ~= nil and chunkOf(square) or nil
    if chunk == nil then return false end
    local started = SquareLoad.nowMs()
    if SquareLoad.inlineRound == nil or SquareLoad.inlineRound ~= SquareLoad.round
            or started - SquareLoad.stamp >= SquareLoad.inlineRoundMs or started < SquareLoad.stamp then
        SquareLoad.round = SquareLoad.round + 1
        SquareLoad.inlineRound = SquareLoad.round
        SquareLoad.stamp = started
        SquareLoad.posChunk = nil
    end
    SquareLoad.fast, SquareLoad.bodiesFast, SquareLoad.gated, SquareLoad.chunk = true, SquareLoad.inlineBodies, true, chunk
    local failure = SquareLoad.runGated(square, chunk)
    SquareLoad.fast, SquareLoad.bodiesFast, SquareLoad.gated, SquareLoad.chunk = false, false, false, nil
    local metrics = SquareLoad.metrics
    metrics.inlineGated = metrics.inlineGated + 1
    metrics.inlineMs = metrics.inlineMs + math.max(0, SquareLoad.nowMs() - started)
    if failure ~= nil then error(failure, 0) end
    return true
end

function SquareLoad.onSquare(square)
    if square == nil or SquareLoad.consumerCount == 0 then return end
    local metrics = SquareLoad.metrics
    if SquareLoad.enabled ~= true or SquareLoad.count >= SquareLoad.capacity then
        if SquareLoad.enabled == true then metrics.overflow = metrics.overflow + 1 end
        metrics.inline = metrics.inline + 1
        if SquareLoad.gateInline() then
            if SquareLoad.inlineGated(square) then return end
        elseif SquareLoad.enabled == true and SquareLoad.inlineCtx(square) then
            local problem = SquareLoad.runInline(square)
            if problem ~= nil then error(problem, 0) end
            return
        end
        SquareLoad.fast, SquareLoad.bodiesFast, SquareLoad.chunk, SquareLoad.gated = false, false, nil, false
        local failure = SquareLoad.runOne(square)
        if failure ~= nil then error(failure, 0) end
        return
    end
    SquareLoad.ring[SquareLoad.tail] = square
    SquareLoad.tail = SquareLoad.tail % SquareLoad.capacity + 1
    local count = SquareLoad.count + 1
    SquareLoad.count = count
    metrics.queued = metrics.queued + 1
    if count > metrics.peak then metrics.peak = count end
end

function SquareLoad.drain(all)
    if SquareLoad.count == 0 then return 0 end
    SquareLoad.draining = true
    local metrics = SquareLoad.metrics
    metrics.frames = metrics.frames + 1
    local unlimited = all == true
    local started = SquareLoad.nowMs()
    local budget = SquareLoad.budgetMs()
    local done, failure = 0, nil
    local ring, capacity = SquareLoad.ring, SquareLoad.capacity
    local fast = SquareLoad.rowOn("perfh_square_ctx")
    local minPerFrame, checkEvery = SquareLoad.minPerFrame, SquareLoad.checkEvery
    SquareLoad.fast = fast
    SquareLoad.bodiesFast = fast and SquareLoad.rowOn("perfh_square_bodies")
    local gated = fast and SquareLoad.rowOn("perf18_square_gate")
    SquareLoad.gated = gated
    if fast then
        minPerFrame, checkEvery = SquareLoad.fastMinPerFrame, SquareLoad.fastCheckEvery
        SquareLoad.round = SquareLoad.round + 1
        SquareLoad.stamp = started
        SquareLoad.posChunk = nil
    end
    while SquareLoad.count > 0 do
        local head = SquareLoad.head
        local square = ring[head]
        ring[head] = nil
        SquareLoad.head = head % capacity + 1
        SquareLoad.count = SquareLoad.count - 1
        done = done + 1
        if fast then
            local chunkOf = square.getChunk
            local chunk = chunkOf ~= nil and chunkOf(square) or nil
            if chunkOf ~= nil and chunk == nil then
                metrics.stale = metrics.stale + 1
            else
                SquareLoad.chunk = chunk
                local problem
                if gated and chunk ~= nil then problem = SquareLoad.runGated(square, chunk) else problem = SquareLoad.runOne(square) end
                if problem ~= nil and failure == nil then failure = problem end
            end
        elseif SquareLoad.stale(square) then
            metrics.stale = metrics.stale + 1
        else
            local problem = SquareLoad.runOne(square)
            if problem ~= nil and failure == nil then failure = problem end
        end
        if not unlimited and done >= minPerFrame and done % checkEvery == 0
                and SquareLoad.nowMs() - started >= budget then break end
    end
    SquareLoad.chunk, SquareLoad.gated, SquareLoad.draining = nil, false, false
    metrics.drained = metrics.drained + done
    metrics.spentMs = metrics.spentMs + math.max(0, SquareLoad.nowMs() - started)
    if failure ~= nil then error(failure, 0) end
    return done
end

function SquareLoad.pending()
    return SquareLoad.count
end

function SquareLoad.reset()
    for index = 1, SquareLoad.capacity do SquareLoad.ring[index] = nil end
    SquareLoad.head, SquareLoad.tail, SquareLoad.count = 1, 1, 0
end

function SquareLoad.qaLine()
    local m = SquareLoad.metrics
    return "[ALIFE-QA] SquareLoad: queued=" .. m.queued .. " drained=" .. m.drained .. " stale=" .. m.stale
        .. " inline=" .. m.inline .. " overflow=" .. m.overflow .. " peak=" .. m.peak .. " pending=" .. SquareLoad.count
        .. " faults=" .. m.faults
end

local Handlers = ProjectALife.Handlers
Handlers.add("LoadGridsquare", "ALifeSquareLoad", SquareLoad.onSquare)
Handlers.add(Handlers.pausedEvent(), "ALifeSquareLoad", SquareLoad.drain)

return SquareLoad
