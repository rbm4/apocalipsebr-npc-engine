ProjectALife = ProjectALife or {}

local Ledger = {
    VERSION = 1,
    entries = {},
    order = {},
    activeByActor = {},
    cursor = 0,
    tickStamp = 0,
    maximumEntries = 256,

    priorityBudget = 16,
    priorityMs = 6,
    priorityMaxAge = 3,
    priorityCombatAge = 2,
    terminalRetentionMs = 30000,
    adapters = {},

    metrics = { begins = 0, refused = {} },
}
ProjectALife.ActionLedger = Ledger

local function nowMs()
    if type(Ledger.adapters.nowMs) == "function" then
        return Ledger.adapters.nowMs()
    end
    if type(getTimestampMs) == "function" then
        return getTimestampMs()
    end
    return math.floor(os.time() * 1000)
end

local function emit(category, fields)
    if type(Ledger.adapters.emit) == "function" then
        Ledger.adapters.emit(category, fields)
    end
end

local function finite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

local function integer(value)
    return finite(value) and value >= 0 and value == math.floor(value)
end

local function token(value, maximum)
    return type(value) == "string" and #value > 0 and #value <= maximum
end

local function actorKey(uid, generation)
    return uid .. ":" .. tostring(generation)
end

local function remove(operationId)
    local action = Ledger.entries[operationId]
    if action then
        local key = actorKey(action.uid, action.generation)
        if Ledger.activeByActor[key] == operationId then
            Ledger.activeByActor[key] = nil
        end
    end
    Ledger.entries[operationId] = nil
    for index, candidate in ipairs(Ledger.order) do
        if candidate == operationId then
            table.remove(Ledger.order, index)
            if Ledger.cursor >= index then
                Ledger.cursor = math.max(0, Ledger.cursor - 1)
            end
            return
        end
    end
end

local function makeRoom()
    if #Ledger.order < Ledger.maximumEntries then return true end
    for _, operationId in ipairs(Ledger.order) do
        local action = Ledger.entries[operationId]
        if action and action.status ~= "running" then
            remove(operationId)
            return true
        end
    end
    return false
end

local function settle(action, status, result, now)
    if action.status ~= "running" then
        return action.status == status and action.result == result,
            action.status == status and "already_terminal" or "terminal_conflict"
    end
    action.status = status
    action.result = result
    action.finishedAtMs = now or nowMs()
    Ledger.activeByActor[actorKey(action.uid, action.generation)] = nil
    emit("action_settled", {
        uid = action.uid,
        generation = action.generation,
        operationId = action.operationId,
        status = status,
        result = result,
    })
    return true
end

local function authorityKnown(action)
    if Ledger.authAction ~= action then return false end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf5_ledger_auth") == true
end

local function call(action, name)
    local watchdog = ProjectALife.Watchdog
    local binding = watchdog and watchdog.bindings[action.uid]
    if binding and action.kind ~= "spawn" and (binding.generation ~= action.generation
            or not watchdog.matches(binding)) then

        return true, false
    end

    local executor = ProjectALife.Executor
    if not authorityKnown(action) and executor ~= nil and type(executor.clientAuthority) == "function" and executor.clientAuthority() then
        local entry = executor.executed[action.uid]
        if entry == nil or not executor.authorityFor(entry.shell) then return true, false end
    end
    local ok, result = pcall(action[name], action)
    if not ok then
        action.lastError = tostring(result)
        emit("action_handler_failed", {
            uid = action.uid,
            operationId = action.operationId,
            handler = name,
            error = action.lastError,
        })
    end
    return ok, result
end

function Ledger.configure(adapters)
    Ledger.adapters = adapters or {}
end

function Ledger.reset()
    Ledger.entries = {}
    Ledger.order = {}
    Ledger.activeByActor = {}
    Ledger.cursor = 0

    Ledger.priorityCursor = 0
end

function Ledger.begin(specification)
    if type(specification) ~= "table" then return nil, "action_required" end
    if not token(specification.operationId, 128) then return nil, "operation_id_invalid" end
    if not token(specification.uid, 64) then return nil, "uid_invalid" end
    if not integer(specification.generation) then return nil, "generation_invalid" end
    if not token(specification.fingerprint, 256) then return nil, "fingerprint_invalid" end
    if not finite(specification.startedAtMs) or not finite(specification.deadlineAtMs)
        or specification.deadlineAtMs <= specification.startedAtMs then
        return nil, "deadline_invalid"
    end
    if type(specification.isComplete) ~= "function"
        or type(specification.cancel) ~= "function"
        or type(specification.recover) ~= "function" then
        return nil, "handlers_invalid"
    end
    local existing = Ledger.entries[specification.operationId]
    if existing then
        if existing.uid == specification.uid
            and existing.generation == specification.generation
            and existing.fingerprint == specification.fingerprint then
            return existing, "already_registered"
        end
        return nil, "operation_id_conflict"
    end
    local key = actorKey(specification.uid, specification.generation)
    if Ledger.activeByActor[key] then return nil, "actor_action_conflict" end
    if not makeRoom() then return nil, "ledger_capacity_reached" end
    local maximumRecoveries = specification.maximumRecoveries or 0
    local retryDelayMs = specification.retryDelayMs or 0
    if not integer(maximumRecoveries) or not finite(retryDelayMs) or retryDelayMs < 0 then
        return nil, "recovery_policy_invalid"
    end
    local action = {
        operationId = specification.operationId,
        uid = specification.uid,
        generation = specification.generation,
        kind = specification.kind or "unknown",
        fingerprint = specification.fingerprint,
        startedAtMs = specification.startedAtMs,
        deadlineAtMs = specification.deadlineAtMs,
        timeoutMs = specification.deadlineAtMs - specification.startedAtMs,
        isComplete = specification.isComplete,
        cancel = specification.cancel,
        recover = specification.recover,
        maximumRecoveries = maximumRecoveries,
        recoveryAttempts = 0,
        retryDelayMs = retryDelayMs,
        fallback = specification.fallback or "safe_dormant",
        status = "running",
    }
    Ledger.entries[action.operationId] = action
    Ledger.order[#Ledger.order + 1] = action.operationId
    Ledger.activeByActor[key] = action.operationId
    return action
end

local beginInternal = Ledger.begin
function Ledger.begin(specification)
    local action, reason = beginInternal(specification)
    Ledger.metrics.begins = Ledger.metrics.begins + 1
    if action == nil then
        local key = tostring(reason)
        Ledger.metrics.refused[key] = (Ledger.metrics.refused[key] or 0) + 1
    end
    return action, reason
end

function Ledger.complete(operationId, result)
    local action = Ledger.entries[operationId]
    if not action then return false, "action_not_found" end
    return settle(action, "complete", result or "complete")
end

function Ledger.fail(operationId, result)
    local action = Ledger.entries[operationId]
    if not action then return false, "action_not_found" end
    return settle(action, "failed", result or "failed")
end

function Ledger.cancelActor(uid, generation, reason)
    local operationId = Ledger.activeByActor[actorKey(uid, generation)]
    local action = operationId and Ledger.entries[operationId] or nil
    if not action then return 0 end
    call(action, "cancel")
    settle(action, "cancelled", reason or "actor_cancelled")
    return 1
end

function Ledger.failActor(uid, generation, reason)
    local operationId = Ledger.activeByActor[actorKey(uid, generation)]
    if not operationId then return 0 end
    Ledger.fail(operationId, reason or "actor_failed")
    return 1
end

function Ledger.get(operationId)
    return Ledger.entries[operationId]
end

local function inspect(action, now)
    if action.status ~= "running" then
        if action.finishedAtMs and now - action.finishedAtMs >= Ledger.terminalRetentionMs then
            remove(action.operationId)
        end
        return
    end
    local executor = ProjectALife.Executor
    if executor ~= nil and type(executor.clientAuthority) == "function" and executor.clientAuthority() then
        local entry = executor.executed[action.uid]
        if entry == nil or not executor.authorityFor(entry.shell) then return end
        Ledger.authAction = action
    end
    local completeOk, completed = call(action, "isComplete")
    if action.status ~= "running" then return end
    if completeOk and completed == true then
        settle(action, "complete", "predicate_satisfied", now)
        return
    end

    if not completeOk then
        action.callbackErrors = (action.callbackErrors or 0) + 1
        if action.callbackErrors >= 3 then
            call(action, "cancel")
            settle(action, "expired", "callback_error", now)
            return
        end
    else
        action.callbackErrors = nil
    end
    if now < action.deadlineAtMs then return end
    call(action, "cancel")
    if action.recoveryAttempts >= action.maximumRecoveries then
        settle(action, "expired", action.fallback, now)
        return
    end
    action.recoveryAttempts = action.recoveryAttempts + 1
    local recoveryOk, recovered = call(action, "recover")
    if not recoveryOk or recovered ~= true then
        settle(action, "expired", "recovery_failed", now)
        return
    end
    action.startedAtMs = now
    action.deadlineAtMs = now + math.max(action.timeoutMs, action.retryDelayMs)
end

local PRIORITY_KINDS = { combat = true, movement = true }

function Ledger.timedInspect(action, now)
    local started = nowMs()
    inspect(action, now)
    Ledger.authAction = nil
    local spent = nowMs() - started
    local probe = ProjectALife.Profiler
    if probe ~= nil and probe.on and ProjectALife.Experiments ~= nil and ProjectALife.Experiments.enabled("perfheavy_ledger_spans") then
        probe.tickSpan("ledger", tostring(action.kind), probe.nowMs() - spent)
    end
    if spent > 16 then
        local runtime = ProjectALife.Runtime
        if runtime ~= nil and type(runtime.noteDetail) == "function" then
            runtime.noteDetail("ledger:" .. tostring(action.kind), spent)
        end
    end
    if spent > (Ledger.metrics.worstInspectMs or 0) then Ledger.metrics.worstInspectMs = spent end
    return spent
end

function Ledger.regularCapMs()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf3_ledger_slice") ~= true then return nil end
    local priority = tonumber(Ledger.priorityMs)
    if priority == nil then return nil end
    return tonumber(Ledger.regularMs) or priority * 2
end

Ledger.budget = { ms = 4, hardMs = 12, regularMs = 2, regularMin = 1, costKeep = 0.7, retargetWaitMs = 600, stepMs = 16,
    committed = { aim = true, windup = true, recovery = true, cycle_action = true, reload_rack = true, draw = true,
        draw_reach = true, land = true, switch = true } }

-- fights with no player near wait gapTicks between checks (timed phases timedGapTicks)
Ledger.cold = { gapTicks = 4, timedGapTicks = 2, nearTiles = 60, staleMs = 5000 }

function Ledger.coldOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf29_cold_fights") == true
end

-- unknown or stale player distance reads as near
function Ledger.coldFight(action)
    if Ledger.coldLive ~= true or action.kind ~= "combat" or action.status ~= "running" then return false end
    local loop = ProjectALife.DecisionLoop
    local lanes = loop ~= nil and loop.lanes or nil
    if lanes == nil or lanes.nearest2 == nil then return false end
    local near2 = lanes.nearest2[action.uid]
    if near2 == nil or near2 >= math.huge then return false end
    local cold = Ledger.cold
    if nowMs() - (tonumber(lanes.distanceAtMs) or -math.huge) > cold.staleMs then return false end
    return near2 > cold.nearTiles * cold.nearTiles
end

function Ledger.coldGap(action)
    if Ledger.budget.committed[tostring(action.phase)] == true then return Ledger.cold.timedGapTicks end
    return Ledger.cold.gapTicks
end

function Ledger.coldHeld(action, stamp)
    if not Ledger.coldFight(action) then return false end
    local last = tonumber(action.servicedStamp)
    if last == nil or stamp - last >= Ledger.coldGap(action) then return false end
    Ledger.metrics.coldHeld = (Ledger.metrics.coldHeld or 0) + 1
    return true
end

-- ticks an action may wait: a fight in a timed phase 1, another fight combatAge, a walk maxAge
function Ledger.ageLimit(action, combatAge, maxAge)
    if action.kind ~= "combat" then return maxAge end
    if Ledger.coldFight(action) then return Ledger.coldGap(action) end
    if Ledger.budget.committed[tostring(action.phase)] == true then return 1 end
    return combatAge
end

-- no priority cap configured means the uncapped old walk
function Ledger.budgetOn()
    if Ledger.priorityMs == nil then return false end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("npcfight_ledger_budget") == true
end

function Ledger.clock()
    return nowMs()
end

-- after a tick past the budget, fights in a timed phase whose recent peak fits 4 ms run first
function Ledger.timedFirst(stamp, now)
    local B = Ledger.budget
    if (tonumber(Ledger.lastTickMs) or 0) < B.ms then return 0 end
    local served = 0
    for index = 1, #Ledger.order do
        local action = Ledger.entries[Ledger.order[index]]
        if action ~= nil and action.kind == "combat" and action.status == "running" and action.servicedStamp ~= stamp
                and not Ledger.coldHeld(action, stamp)
                and B.committed[tostring(action.phase)] == true
                and nowMs() - now + (tonumber(action.costMs) or B.ms) < B.ms then
            action.servicedStamp = stamp
            Ledger.costedInspect(action, now)
            served = served + 1
        end
    end
    if served > 0 then Ledger.metrics.timedFirst = (Ledger.metrics.timedFirst or 0) + served end
    return served
end

-- true while the running walk has spent its budget (combat defers a retarget scan then)
function Ledger.overBudget()
    local at = Ledger.walkAt
    return at ~= nil and nowMs() - at >= Ledger.budget.ms
end

-- the forecast is the recent peak: the last cost, or the old peak decayed when the last was cheaper
function Ledger.costedInspect(action, now)
    local spent = tonumber(Ledger.timedInspect(action, now)) or 0
    local decayed = (tonumber(action.costMs) or 0) * Ledger.budget.costKeep
    if spent > decayed then action.costMs = spent else action.costMs = decayed end
end

-- 1 = run it, 2 = it is not overdue: it waits and the walk goes on, 3 = overdue past the hard cap: stop here
function Ledger.budgetVerdict(action, spent, served, overdue)
    if served < 1 then return 1 end
    local B = Ledger.budget
    local cost = tonumber(action.costMs) or spent / served
    if spent + cost < B.ms then return 1 end
    if overdue and spent + cost < B.hardMs then return 1 end
    if not overdue then return 2 end
    return 3
end

-- the old walk order under one time budget: the first action always runs, the rest while their recent peak fits 4 ms,
-- overdue ones (see ageLimit, never inspected) while it fits 12 ms; the next tick starts at the first action that waited
function Ledger.budgetTick(budget)
    local B = Ledger.budget
    local maximum = math.min(#Ledger.order, math.max(1, math.floor(tonumber(budget) or 1)))
    local now = nowMs()
    Ledger.walkAt = now
    local processed = 0
    local stamp = (tonumber(Ledger.tickStamp) or 0) + 1
    Ledger.tickStamp = stamp
    local priorityBudget = math.max(1, math.min(Ledger.priorityBudget or 8, #Ledger.order))
    local maxAge = tonumber(Ledger.priorityMaxAge) or 3
    local combatAge = tonumber(Ledger.priorityCombatAge) or 2
    local priorityCount, visited, extended, carried = 0, 0, 0, 0
    local commit = tonumber(Ledger.priorityCursor) or 0
    local scan = commit
    local frozen, sliced = false, false
    local early = Ledger.timedFirst(stamp, now)
    local walked = 0
    priorityCount = early
    while priorityCount < priorityBudget and visited < #Ledger.order do
        scan = scan % #Ledger.order + 1
        visited = visited + 1
        local key = Ledger.order[scan]
        local action = Ledger.entries[key]
        if action ~= nil and action.servicedStamp ~= stamp and PRIORITY_KINDS[action.kind] == true
                and action.status == "running" and not Ledger.coldHeld(action, stamp) then
            local last = tonumber(action.servicedStamp)
            local overdue = last == nil or stamp - last >= Ledger.ageLimit(action, combatAge, maxAge)
            local spent = nowMs() - now
            local verdict = Ledger.budgetVerdict(action, spent, priorityCount, overdue)
            if verdict ~= 1 and walked == 0 and last ~= nil
                    and stamp - last >= 2 * Ledger.ageLimit(action, combatAge, maxAge) then verdict = 1 end
            if verdict ~= 1 then
                sliced = true
                carried = carried + 1
                if not frozen then
                    frozen = true
                    commit = scan - 1
                    if commit < 1 then commit = #Ledger.order end
                end
                if verdict == 3 then break end
            else
                if priorityCount >= 1 and spent >= B.ms then extended = extended + 1 end
                action.servicedStamp = stamp
                Ledger.costedInspect(action, now)
                priorityCount = priorityCount + 1
                walked = walked + 1
            end
        end
        if not frozen then commit = scan end
    end
    Ledger.priorityCursor = commit
    local metrics = Ledger.metrics
    if sliced then
        metrics.prioritySliced = (metrics.prioritySliced or 0) + 1
        metrics.priorityCarried = (metrics.priorityCarried or 0) + carried
    end
    if extended > 0 then metrics.priorityForced = (metrics.priorityForced or 0) + extended end
    local spentMs = nowMs() - now
    if spentMs > (metrics.priorityWorstMs or 0) then metrics.priorityWorstMs = spentMs end

    local regularAt, regular, fights = nowMs(), 0, false
    while processed < maximum and #Ledger.order > 0 do
        Ledger.cursor = (Ledger.cursor % #Ledger.order) + 1
        local key = Ledger.order[Ledger.cursor]
        local action = Ledger.entries[key]
        if action and action.servicedStamp ~= stamp and not Ledger.coldHeld(action, stamp)
                and not (sliced and PRIORITY_KINDS[action.kind] == true and action.status == "running") then
            action.servicedStamp = stamp
            Ledger.costedInspect(action, now)
            if PRIORITY_KINDS[action.kind] ~= true then regular = regular + 1 else fights = true end
        end
        processed = processed + 1
        if processed < maximum and regular >= B.regularMin and nowMs() - regularAt >= B.regularMs then
            metrics.regularSliced = (metrics.regularSliced or 0) + 1
            break
        end
        if fights and processed < maximum and nowMs() - now >= B.hardMs then
            metrics.regularCapped = (metrics.regularCapped or 0) + 1
            break
        end
    end
    Ledger.walkAt = nil
    local total = nowMs() - now
    Ledger.lastTickMs = total
    if total > (metrics.budgetWorstMs or 0) then metrics.budgetWorstMs = total end
    return processed + priorityCount
end

function Ledger.tick(budget)
    Ledger.coldLive = Ledger.coldOn()
    if Ledger.budgetOn() then return Ledger.budgetTick(budget) end
    local maximum = math.min(#Ledger.order, math.max(1, math.floor(tonumber(budget) or 1)))
    local now = nowMs()
    local processed = 0

    local stamp = (tonumber(Ledger.tickStamp) or 0) + 1
    Ledger.tickStamp = stamp

    local priorityBudget = math.max(1, math.min(Ledger.priorityBudget or 8, #Ledger.order))
    local capMs = tonumber(Ledger.priorityMs)
    local maxAge = tonumber(Ledger.priorityMaxAge) or 3
    local combatAge = tonumber(Ledger.priorityCombatAge) or 2
    local priorityCount, visited = 0, 0
    local commit = tonumber(Ledger.priorityCursor) or 0
    local scan = commit
    local frozen, sliced, forced, carried = false, false, 0, 0
    while priorityCount < priorityBudget and visited < #Ledger.order do
        scan = scan % #Ledger.order + 1
        visited = visited + 1
        local key = Ledger.order[scan]
        local action = Ledger.entries[key]
        local due = action ~= nil and action.servicedStamp ~= stamp and PRIORITY_KINDS[action.kind] == true
            and action.status == "running" and not Ledger.coldHeld(action, stamp)
        local serve = due
        if due and capMs ~= nil and priorityCount >= 1 and nowMs() - now >= capMs then
            local age = stamp - (tonumber(action.servicedStamp) or (stamp - 1))
            if age >= (action.kind == "combat" and combatAge or maxAge) and forced < 1 then
                forced = forced + 1
            else
                serve = false
                sliced = true
                carried = carried + 1
                if not frozen then
                    frozen = true
                    commit = scan - 1
                    if commit < 1 then commit = #Ledger.order end
                end
            end
        end
        if serve then
            action.servicedStamp = stamp
            Ledger.timedInspect(action, now)
            priorityCount = priorityCount + 1
        end
        if not frozen then commit = scan end
    end
    Ledger.priorityCursor = commit
    if sliced then
        local metrics = Ledger.metrics
        metrics.prioritySliced = (metrics.prioritySliced or 0) + 1
        metrics.priorityCarried = (metrics.priorityCarried or 0) + carried
        if forced > 0 then metrics.priorityForced = (metrics.priorityForced or 0) + forced end
    end
    local spentMs = nowMs() - now
    if spentMs > (Ledger.metrics.priorityWorstMs or 0) then Ledger.metrics.priorityWorstMs = spentMs end

    local capMs = Ledger.regularCapMs()
    while processed < maximum and #Ledger.order > 0 do
        Ledger.cursor = (Ledger.cursor % #Ledger.order) + 1
        local key = Ledger.order[Ledger.cursor]
        local action = Ledger.entries[key]
        if action and action.servicedStamp ~= stamp and not Ledger.coldHeld(action, stamp)
                and not (sliced and PRIORITY_KINDS[action.kind] == true and action.status == "running") then
            action.servicedStamp = stamp
            Ledger.timedInspect(action, now)
        end
        processed = processed + 1
        if capMs ~= nil and processed < maximum and nowMs() - now >= capMs then
            Ledger.metrics.regularSliced = (Ledger.metrics.regularSliced or 0) + 1
            break
        end
    end
    return processed + priorityCount
end

return Ledger
