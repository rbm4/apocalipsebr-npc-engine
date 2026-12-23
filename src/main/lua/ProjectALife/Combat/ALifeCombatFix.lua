require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Fix = {
    data = {
        rangeScale = 1.3,
        rangeCapTiles = 52,
        stackOfferGapMs = 2500,
        stackBudgetWindowMs = 500,
        stackBudgetCount = 3,
        stackPairMates = 1,
        stackMateRadius = 25,
        stackLogMax = 60,
        stackThreatTiles = 5,
        stackReuseMs = 1500,
        warHoldTiles = 40,
        warLogMax = 40,
    },
    offerAt = {},
    offerCount = 0,
    budgetAtMs = 0,
    budgetUsed = 0,
    logged = 0,
    warLogged = 0,
    driven = {},
    drivenCount = 0,
    metrics = {
        stackOffers = 0, stackThrottled = 0, stackBudgeted = 0, stackProposed = 0, stackRunning = 0,
        stackSteps = 0, stackPairs = 0, stackFarSearch = 0, stackDriven = 0, stackDriveRefused = 0, stackReused = 0, stackKept = 0, stackPhaseCleared = 0,
        stackRefusedBy = {}, stackOfferVia = {}, stackStepBy = {}, stackEndBy = {},
        npcwarAcquired = 0, npcwarHeld = 0, npcwarDropped = 0,
        npcwarRefusedBy = {}, npcwarDroppedBy = {}, npcwarAwareBy = {},
    },
}
ProjectALife.CombatFix = Fix

function Fix.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function Fix.count(map, key)
    map[key] = (map[key] or 0) + 1
end

function Fix.log(kind, text)
    local max = kind == "war" and Fix.data.warLogMax or Fix.data.stackLogMax
    local used = kind == "war" and Fix.warLogged or Fix.logged
    if used >= max then return end
    if kind == "war" then Fix.warLogged = used + 1 else Fix.logged = used + 1 end
    print("[ALIFE-COMBATFIX] " .. kind .. " " .. tostring(text))
end

function Fix.rangeScale()
    if not Fix.on("combatfix_range") then return 1 end
    return Fix.data.rangeScale
end

function Fix.scaled(tiles)
    local scale = Fix.rangeScale()
    if scale == 1 then return tiles end
    return math.min(Fix.data.rangeCapTiles, tiles * scale)
end

function Fix.mateCount(actor, shell)
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    local tactics = ProjectALife.SquadTactics
    if memory == nil or memory.groupId == nil or tactics == nil or type(tactics.livingMembers) ~= "function" then return 0 end
    local x, y = 0, 0
    pcall(function() x, y = shell:getX(), shell:getY() end)
    local count = tactics.livingMembers(memory.groupId, actor.uid, x, y, Fix.data.stackMateRadius)
    return tonumber(count) or 0
end

function Fix.pairAllowed(actor, shell, tier)
    if not Fix.on("combatfix_stack") or tier ~= "individual" then return false end
    local mates = Fix.mateCount(actor, shell)
    if mates >= Fix.data.stackPairMates then
        Fix.metrics.stackPairs = Fix.metrics.stackPairs + 1
        return true
    end
    return false
end

function Fix.nearBuilding(building, x, y)
    if not Fix.on("combatfix_stack") or building == nil then return x, y end
    local x1, y1, x2, y2
    pcall(function()
        local def = building:getDef()
        x1, y1, x2, y2 = def:getX(), def:getY(), def:getX2(), def:getY2()
    end)
    if x1 == nil then return x, y end
    local nx = math.max(x1, math.min(x2, x))
    local ny = math.max(y1, math.min(y2, y))
    if nx ~= x or ny ~= y then Fix.metrics.stackFarSearch = Fix.metrics.stackFarSearch + 1 end
    return nx, ny
end

function Fix.stackResult(ok, why, actor, now)
    local m = Fix.metrics
    if ok == true then
        m.stackProposed = m.stackProposed + 1
        Fix.log("stack", "proposed uid=" .. tostring(actor and actor.uid) .. " group=" .. tostring(actor and actor.memory and actor.memory.groupId))
        return
    end
    why = tostring(why or "unknown")
    if why == "already_running" then
        m.stackRunning = m.stackRunning + 1
        return
    end
    Fix.count(m.stackRefusedBy, why)
end

function Fix.stackStep(actor, from, to, now, why)
    if from == to then return end
    local m = Fix.metrics
    m.stackSteps = m.stackSteps + 1
    Fix.count(m.stackStepBy, tostring(from) .. ">" .. tostring(to))
    if why ~= nil then Fix.count(m.stackEndBy, why) end
    Fix.log("stack", "step " .. tostring(from) .. ">" .. tostring(to) .. " uid=" .. tostring(actor and actor.uid)
        .. (why ~= nil and (" why=" .. why) or ""))
end

function Fix.stackOffer(actor, shell, target, now, via)
    if not Fix.on("combatfix_stack") then return false end
    local breach = ProjectALife.ModuleBreach
    if breach == nil or type(breach.propose) ~= "function" or type(actor) ~= "table" or actor.uid == nil then return false end
    local m = Fix.metrics
    now = tonumber(now) or 0
    m.stackOffers = m.stackOffers + 1
    local last = Fix.offerAt[actor.uid]
    if last ~= nil and now - last < Fix.data.stackOfferGapMs then
        m.stackThrottled = m.stackThrottled + 1
        return false
    end
    if now - Fix.budgetAtMs >= Fix.data.stackBudgetWindowMs then
        Fix.budgetAtMs, Fix.budgetUsed = now, 0
    end
    if Fix.budgetUsed >= Fix.data.stackBudgetCount then
        m.stackBudgeted = m.stackBudgeted + 1
        return false
    end
    Fix.budgetUsed = Fix.budgetUsed + 1
    if last == nil then
        if Fix.offerCount >= 200 then Fix.offerAt, Fix.offerCount = {}, 0 end
        Fix.offerCount = Fix.offerCount + 1
    end
    Fix.offerAt[actor.uid] = now
    Fix.count(m.stackOfferVia, tostring(via or "site"))
    local ok, proposed = pcall(breach.propose, actor, shell, target, now)
    return ok and proposed == true
end

function Fix.threatClose(shell, threat)
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.distanceSquared) ~= "function" then return false end
    local ok, flat = pcall(combat.distanceSquared, shell, threat)
    return ok and tonumber(flat) ~= nil and flat <= Fix.data.stackThreatTiles * Fix.data.stackThreatTiles
end

function Fix.stackHolds(actor, shell, state, now)
    if not Fix.on("combatfix_stack") or state.kind ~= "movement" then return false end
    local intent = tostring(state.intent or "")
    if intent ~= "cqb_stack" and intent ~= "cqb_flow" and intent ~= "cqb_flank" then return false end
    local data = type(shell.getModData) == "function" and shell:getModData() or nil
    local untilMs = type(data) == "table" and tonumber(data.ProjectALifeStackUntilMs) or nil
    if untilMs == nil or now >= untilMs then return false end
    local perception = ProjectALife.Perception
    local held = perception ~= nil and type(perception.engagements) == "table" and perception.engagements[actor.uid] or nil
    if type(held) == "table" and held.target ~= nil and Fix.threatClose(shell, held.target) then
        Fix.metrics.stackDriveRefused = Fix.metrics.stackDriveRefused + 1
        return false
    end
    Fix.metrics.stackKept = Fix.metrics.stackKept + 1
    return true
end

function Fix.stackDrive(actor, shell, threat, now, startMovement, setActivity)
    if not Fix.on("combatfix_stack") or type(startMovement) ~= "function" then return nil end
    local breach = ProjectALife.ModuleBreach
    if breach == nil or type(breach.decide) ~= "function" or type(shell.getModData) ~= "function" then return nil end
    local data = shell:getModData()
    local untilMs = type(data) == "table" and tonumber(data.ProjectALifeStackUntilMs) or nil
    if untilMs == nil or now >= untilMs then return nil end
    local m = Fix.metrics
    if threat ~= nil and Fix.threatClose(shell, threat) then
        m.stackDriveRefused = m.stackDriveRefused + 1
        return nil
    end
    local held = Fix.driven[actor.uid]
    local sx, sy = tonumber(data.ProjectALifeStackX), tonumber(data.ProjectALifeStackY)
    if held ~= nil and held.state.kind == "movement" and now - held.atMs < Fix.data.stackReuseMs
            and held.x == sx and held.y == sy and data.ProjectALifeStackGoAtMs == nil then
        m.stackReused = m.stackReused + 1
        return held.state
    end
    local combat = ProjectALife.Combat
    if tostring(data.ProjectALifeCombatPhase or "idle") ~= "idle" then
        data.ProjectALifeCombatPhase = "idle"
        if combat ~= nil and type(combat.pathRequests) == "table" then combat.pathRequests[shell] = nil end
        m.stackPhaseCleared = m.stackPhaseCleared + 1
    end
    local ok, state = pcall(breach.decide, actor, shell, { now = now, startMovement = startMovement, setActivity = setActivity })
    if ok and state ~= nil then
        m.stackDriven = m.stackDriven + 1
        if held == nil then
            if Fix.drivenCount >= 200 then Fix.driven, Fix.drivenCount = {}, 0 end
            Fix.drivenCount = Fix.drivenCount + 1
        end
        Fix.driven[actor.uid] = { state = state, atMs = now, x = sx, y = sy }
        return state
    end
    return nil
end

function Fix.warHoldRange(kind, range)
    if kind ~= "actor" or not Fix.on("combatfix_npcwar") then return range end
    local hold = Fix.data.warHoldTiles
    local tactics = ProjectALife.SquadTactics
    if type(tactics) == "table" and type(tactics.settings) == "table" and tonumber(tactics.settings.alarmRange) ~= nil then
        hold = math.max(hold, tonumber(tactics.settings.alarmRange))
    end
    hold = Fix.scaled(hold)
    if hold > range then return hold end
    return range
end

function Fix.warNote(kind, reason, actor, now)
    local m = Fix.metrics
    if kind == "refused" then
        Fix.count(m.npcwarRefusedBy, reason)
    elseif kind == "dropped" then
        m.npcwarDropped = m.npcwarDropped + 1
        Fix.count(m.npcwarDroppedBy, reason)
    elseif kind == "held" then
        m.npcwarHeld = m.npcwarHeld + 1
    elseif kind == "acquired" then
        m.npcwarAcquired = m.npcwarAcquired + 1
        Fix.log("war", "acquired uid=" .. tostring(actor and actor.uid) .. " via=" .. tostring(reason))
    end
end

function Fix.qaLine()
    local m = Fix.metrics
    local function flat(map)
        local out = {}
        for key, count in pairs(map) do out[#out + 1] = tostring(key) .. ":" .. tostring(count) end
        table.sort(out)
        return #out > 0 and table.concat(out, ",") or "-"
    end
    return "CombatFix: stack=" .. tostring(Fix.on("combatfix_stack")) .. " npcwar=" .. tostring(Fix.on("combatfix_npcwar"))
        .. " range=" .. tostring(Fix.on("combatfix_range")) .. " scale=" .. tostring(Fix.rangeScale())
        .. " stackOffers=" .. m.stackOffers .. " throttled=" .. m.stackThrottled .. " budgeted=" .. m.stackBudgeted
        .. " proposed=" .. m.stackProposed .. " running=" .. m.stackRunning .. " pairs=" .. m.stackPairs .. " farSearch=" .. m.stackFarSearch .. " driven=" .. m.stackDriven .. " reused=" .. m.stackReused .. " kept=" .. m.stackKept .. " phaseCleared=" .. m.stackPhaseCleared .. " driveRefused=" .. m.stackDriveRefused
        .. " steps=" .. flat(m.stackStepBy) .. " ended=" .. flat(m.stackEndBy) .. " via=" .. flat(m.stackOfferVia) .. " refused=" .. flat(m.stackRefusedBy)
        .. " | npcwar acquired=" .. m.npcwarAcquired .. " held=" .. m.npcwarHeld .. " dropped=" .. flat(m.npcwarDroppedBy)
        .. " refused=" .. flat(m.npcwarRefusedBy) .. " aware=" .. flat(m.npcwarAwareBy)
end

return Fix
