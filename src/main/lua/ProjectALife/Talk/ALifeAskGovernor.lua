require "ProjectALife/Compat/ALifeFeatureGate"

ProjectALife = ProjectALife or {}

local Gov = {
    option = "Talk_AskGovernor",
    gapOption = "Talk_AskGapSeconds",
    sameOption = "Talk_AskSameNpcGapSeconds",
    capOption = "Talk_LowValueAsksPerHour",
    gapDefault = 60,
    sameDefault = 180,
    capDefault = 4,
    hourMs = 3600000,
    dedupeMs = 5000,
    drivingKmh = 20,
    ranks = { danger = 4, orders = 3, trade = 2, greet = 1 },
    kindClass = { robbery = "danger", standoff = "danger", callout = "orders" },
    lowValue = { trade = true, greet = true },
    adapters = {},
    byPlayer = {},
    seen = {},
    metrics = { offered = 0, allowed = 0, dropped_danger = 0, dropped_orders = 0, dropped_trade = 0, dropped_greet = 0,
        by = {}, bySource = {} },
}
ProjectALife.AskGovernor = Gov

function Gov.reset()
    Gov.byPlayer, Gov.seen = {}, {}
    Gov.metrics = { offered = 0, allowed = 0, dropped_danger = 0, dropped_orders = 0, dropped_trade = 0, dropped_greet = 0,
        by = {}, bySource = {} }
end

function Gov.enabled()
    return ProjectALife.FeatureGate.flag(Gov.option, true)
end

function Gov.gapMs()
    return ProjectALife.FeatureGate.number(Gov.gapOption, Gov.gapDefault, 0, 600) * 1000
end

function Gov.sameGapMs()
    return ProjectALife.FeatureGate.number(Gov.sameOption, Gov.sameDefault, 0, 1800) * 1000
end

function Gov.hourlyCap()
    return math.floor(ProjectALife.FeatureGate.number(Gov.capOption, Gov.capDefault, 0, 60))
end

function Gov.classOf(ask)
    local class = ask.class
    if type(class) == "string" and Gov.ranks[class] ~= nil then return class end
    return Gov.kindClass[ask.kind] or "orders"
end

function Gov.groupKey(uid)
    if type(Gov.adapters.groupKey) == "function" then return Gov.adapters.groupKey(uid) end
    local group = ProjectALife.GroupAsk
    if group == nil or type(group.recordOf) ~= "function" or type(group.keyOf) ~= "function" then return nil end
    local ok, record = pcall(group.recordOf, uid)
    if not ok or record == nil then return nil end
    local good, key = pcall(group.keyOf, record, nil, Gov.nowMs())
    if good and key ~= nil then return tostring(key) end
    return nil
end

function Gov.nowMs()
    if type(Gov.adapters.nowMs) == "function" then return Gov.adapters.nowMs() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Gov.combat(player)
    if type(Gov.adapters.combat) == "function" then return Gov.adapters.combat(player) == true end
    if type(player.isAiming) == "function" and player:isAiming() == true then return true end
    local stats = type(player.getStats) == "function" and player:getStats() or nil
    if stats ~= nil and type(stats.getNumChasingZombies) == "function" and (tonumber(stats:getNumChasingZombies()) or 0) > 0 then
        return true
    end
    return false
end

function Gov.driving(player)
    if type(Gov.adapters.driving) == "function" then return Gov.adapters.driving(player) == true end
    if type(player.getVehicle) ~= "function" then return false end
    local car = player:getVehicle()
    if car == nil or type(car.getCurrentSpeedKmHour) ~= "function" then return false end
    return math.abs(tonumber(car:getCurrentSpeedKmHour()) or 0) >= Gov.drivingKmh
end

function Gov.talking(player, key)
    if type(Gov.adapters.talking) == "function" then return Gov.adapters.talking(player, key) == true end
    local talk = ProjectALife.Talk
    if talk == nil or type(talk.states) ~= "table" then return false end
    local prefix = tostring(key) .. ":"
    for name, state in pairs(talk.states) do
        if type(state) == "table" and state.menuOpen == true and string.sub(tostring(name), 1, #prefix) == prefix then return true end
    end
    return false
end

function Gov.stateFor(key)
    local state = Gov.byPlayer[key]
    if state == nil then
        state = { last = nil, perNpc = {}, perGroup = {}, low = {} }
        Gov.byPlayer[key] = state
    end
    return state
end

function Gov.sameSource(open, ask, owner)
    if open == nil then return false end
    if open.uid == ask.uid then return true end
    if owner ~= nil and owner(open.id) == owner(ask.id) then return true end
    local a, b = Gov.groupKey(open.uid), Gov.groupKey(ask.uid)
    return a ~= nil and a == b
end

function Gov.count(class, reason, source)
    local m = Gov.metrics
    local name = "dropped_" .. class
    m[name] = (m[name] or 0) + 1
    m.by[reason] = (m.by[reason] or 0) + 1
    if source ~= nil then m.bySource[source] = (m.bySource[source] or 0) + 1 end
end

function Gov.drop(ask, class, reason, now)
    local note = tostring(ask.uid) .. "|" .. class .. "|" .. reason
    local before = Gov.seen[note]
    Gov.seenCount = (Gov.seenCount or 0) + 1
    if Gov.seenCount > 256 then Gov.seen, Gov.seenCount = {}, 0 end
    Gov.seen[note] = now
    if before ~= nil and now - before < Gov.dedupeMs then return false, reason end
    Gov.count(class, reason, ask.kind)
    return false, reason
end

function Gov.admit(player, key, ask, now, open, owner)
    local m = Gov.metrics
    m.offered = m.offered + 1
    if not Gov.enabled() then
        m.allowed = m.allowed + 1
        return true, nil
    end
    local class = Gov.classOf(ask)
    local rank = Gov.ranks[class]
    local state = Gov.stateFor(key)
    if open ~= nil and now < open.expiresAtMs then
        if Gov.sameSource(open, ask, owner) then
            m.allowed = m.allowed + 1
            return true, nil
        end
        local openRank = Gov.ranks[open.class or Gov.kindClass[open.kind] or "orders"] or 3
        if rank <= openRank then return Gov.drop(ask, class, "open", now) end
    end
    if rank < Gov.ranks.danger then
        if Gov.combat(player) then return Gov.drop(ask, class, "combat", now) end
        if Gov.driving(player) then return Gov.drop(ask, class, "driving", now) end
        if Gov.talking(player, key) then return Gov.drop(ask, class, "talking", now) end
        local last = state.last
        if last ~= nil and last.rank >= rank and now - last.atMs < Gov.gapMs() and last.uid ~= ask.uid then
            local group = Gov.groupKey(ask.uid)
            if group == nil or group ~= last.group then return Gov.drop(ask, class, "gap", now) end
        end
        local sameAt = state.perNpc[ask.uid]
        if sameAt ~= nil and now - sameAt < Gov.sameGapMs() then return Gov.drop(ask, class, "same_npc", now) end
        local group = Gov.groupKey(ask.uid)
        local groupAt = group ~= nil and state.perGroup[group] or nil
        if groupAt ~= nil and now - groupAt < Gov.sameGapMs() then return Gov.drop(ask, class, "same_group", now) end
        if Gov.lowValue[class] == true then
            local fresh = {}
            for _, at in ipairs(state.low) do
                if now - at < Gov.hourMs then fresh[#fresh + 1] = at end
            end
            state.low = fresh
            if #fresh >= Gov.hourlyCap() then return Gov.drop(ask, class, "hourly_cap", now) end
        end
    end
    m.allowed = m.allowed + 1
    return true, nil
end

function Gov.record(key, ask, now)
    local state = Gov.stateFor(key)
    local class = Gov.classOf(ask)
    local group = Gov.groupKey(ask.uid)
    state.last = { uid = ask.uid, atMs = now, class = class, rank = Gov.ranks[class], group = group }
    state.perNpc[ask.uid] = now
    if group ~= nil then state.perGroup[group] = now end
    if Gov.lowValue[class] == true then state.low[#state.low + 1] = now end
end

return Gov
