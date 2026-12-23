require "ProjectALife/Compat/ALifeFeatureGate"

ProjectALife = ProjectALife or {}

local Hold = {
    resumeMaxAgeMs = 45000,
    resumeIntents = { patrol = true, roam = true, roamer = true, scavenge = true, collect_supplies = true,
        crew_regroup = true, looter = true },
    memos = {},
    metrics = { stamped = 0, refusedHostile = 0, refusedMounted = 0, resumed = 0, resumeDropped = 0, gated = 0 },
}
ProjectALife.TalkHold = Hold

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Hold.enabled()
    local gate = ProjectALife.FeatureGate
    if gate == nil or type(gate.flag) ~= "function" then return true end
    return gate.flag("Talk_HoldNpc", true)
end

function Hold.active(current, now)
    if type(current) ~= "table" then return false end
    return (tonumber(current.ProjectALifeTalkHoldUntilMs) or 0) > now
end

function Hold.mounted(shell)
    if shell == nil or type(shell.getVehicle) ~= "function" then return false end
    local ok, vehicle = pcall(shell.getVehicle, shell)
    return ok and vehicle ~= nil
end

function Hold.allowed(shell, stance)
    if stance == "hostile" then
        Hold.metrics.refusedHostile = Hold.metrics.refusedHostile + 1
        return false
    end
    if Hold.mounted(shell) then
        Hold.metrics.refusedMounted = Hold.metrics.refusedMounted + 1
        return false
    end
    return true
end

function Hold.dataOf(shell)
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    local ok, data = pcall(shell.getModData, shell)
    if ok and type(data) == "table" then return data end
    return nil
end

function Hold.stamp(shell, untilMs, stance)
    local data = Hold.dataOf(shell)
    if data == nil then return false end
    if not Hold.enabled() or not Hold.allowed(shell, stance) then
        data.ProjectALifeTalkHoldUntilMs = nil
        return false
    end
    data.ProjectALifeTalkHoldUntilMs = tonumber(untilMs)
    Hold.metrics.stamped = Hold.metrics.stamped + 1
    return true
end

function Hold.clear(shell)
    local data = Hold.dataOf(shell)
    if data ~= nil and data.ProjectALifeTalkHoldUntilMs ~= nil then data.ProjectALifeTalkHoldUntilMs = nil end
end

function Hold.remember(uid, state, now)
    if uid == nil or type(state) ~= "table" or state.kind ~= "movement" or type(state.goal) ~= "table" then return false end
    if Hold.resumeIntents[tostring(state.intent)] ~= true then return false end
    if Hold.memos[uid] ~= nil then return true end
    Hold.memos[uid] = { goal = { x = state.goal.x, y = state.goal.y, z = state.goal.z }, intent = state.intent,
        pace = state.goalPace, atMs = now }
    return true
end

function Hold.take(uid, now)
    local memo = Hold.memos[uid]
    if memo == nil then return nil end
    Hold.memos[uid] = nil
    if now - memo.atMs > Hold.resumeMaxAgeMs then
        Hold.metrics.resumeDropped = Hold.metrics.resumeDropped + 1
        return nil
    end
    return memo
end

function Hold.forget(uid)
    Hold.memos[uid] = nil
end
