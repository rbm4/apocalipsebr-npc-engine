require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Records/ALifeCombatQa3Data"

ProjectALife = ProjectALife or {}

local Qa3 = {
    data = ProjectALife.CombatQa3Data,
    gap = {},
    fightUntil = {},
    fled = {},
    fledCount = 0,
    classes = {},
    alarmAt = {},
    metrics = { chaseRuns = 0, chaseSprints = 0, chaseBoosts = 0, leads = 0, repaths = 0,
        corneredTurns = 0, corneredKept = 0, corneredSkipped = 0, raidKept = 0, flipKept = 0,
        alarms = 0, alarmMembers = 0, alarmSkipped = 0, memoryReads = 0 },
}
ProjectALife.CombatQa3 = Qa3

function Qa3.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function Qa3.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Qa3.sample(st, shell, target, distance, now)
    local combat = ProjectALife.Combat
    local sx, sy = combat.xyOf(shell)
    local tx, ty = combat.xyOf(target)
    if sx == nil or tx == nil then return false end
    local d = Qa3.data.chase
    if st.at == nil or st.target ~= target or now < st.at or now - st.at > d.staleMs then
        st.target, st.at, st.sx, st.sy, st.tx, st.ty, st.gap = target, now, sx, sy, tx, ty, distance
        st.tv, st.sv, st.closing, st.open, st.vx, st.vy, st.n = 0, 0, 0, 0, 0, 0, 0
        st.tier, st.tierAt, st.boost = 0, now, 1
        return true
    end
    local elapsed = now - st.at
    if elapsed < d.sampleMs then return true end
    local dt = elapsed / 1000
    local vx, vy = (tx - st.tx) / dt, (ty - st.ty) / dt
    local tv = math.sqrt(vx * vx + vy * vy)
    local sv = math.sqrt((sx - st.sx) ^ 2 + (sy - st.sy) ^ 2) / dt
    local closing = (st.gap - distance) / dt
    local ux, uy = tx - sx, ty - sy
    local length = math.sqrt(ux * ux + uy * uy)
    local open = length > 0.01 and (vx * ux + vy * uy) / length or 0
    if st.n == 0 then
        st.tv, st.sv, st.closing, st.open, st.vx, st.vy = tv, sv, closing, open, vx, vy
    else
        st.tv, st.sv, st.closing = st.tv * 0.5 + tv * 0.5, st.sv * 0.5 + sv * 0.5, st.closing * 0.5 + closing * 0.5
        st.open = st.open * 0.5 + open * 0.5
        st.vx, st.vy = st.vx * 0.5 + vx * 0.5, st.vy * 0.5 + vy * 0.5
    end
    st.n = st.n + 1
    st.at, st.sx, st.sy, st.tx, st.ty, st.gap = now, sx, sy, tx, ty, distance
    return true
end

function Qa3.tierFor(st, distance, now)
    local d = Qa3.data.chase
    local moving = st.open >= d.movingSpeed
    if not moving then
        st.tier, st.tierAt = 0, now
        return 0, false
    end
    local want = distance > d.sprintTiles and 2 or 1
    if st.n >= 2 and st.closing < d.closeFloor and st.tier >= want
            and st.tier < 2 and now - st.tierAt >= d.tierHoldMs then
        want = st.tier + 1
    end
    if want > st.tier then
        st.tier, st.tierAt = want, now
    elseif st.closing > d.closeFloor * 3 and st.n >= 2 and now - st.tierAt >= d.tierHoldMs * 2 and st.tier > want then
        st.tier, st.tierAt = st.tier - 1, now
    end
    return st.tier, moving
end

function Qa3.chasePace(actor, shell, weapon, target, distance, pace, now, aim)
    if type(aim) ~= "table" or not Qa3.on("combatqa3_chase") then return pace end
    local combat = ProjectALife.Combat
    if weapon == nil or target == nil or distance == nil or combat.isRanged(weapon) or combat.targetIsDown(target) then
        return pace
    end
    local st = aim.qa3
    if st == nil then
        st = {}
        aim.qa3 = st
    end
    if not Qa3.sample(st, shell, target, distance, now) then return pace end
    local d = Qa3.data.chase
    local data = combat.dataOf(shell)
    if distance <= ProjectALife.MeleeCharge.reachOf(weapon, target) + d.reachSlack then
        st.tier, st.boost = 0, 1
        if data ~= nil then data.ProjectALifeChaseTempo = nil end
        return pace
    end
    local tier, moving = Qa3.tierFor(st, distance, now)
    if tier <= 0 or data == nil then return pace end
    if data.ProjectALifeWoundLeg == true or data.ProjectALifeDownedUntilMs ~= nil
            or data.ProjectALifeBleedOutAtMs ~= nil then return pace end
    local lungs = ProjectALife.Endurance.value(actor, shell, now)
    if lungs ~= nil and lungs <= d.jogFloor then return pace end
    data.ProjectALifeChargeRunUntilMs = now + d.leaseMs
    st.chaseAt = now
    local out = "run"
    Qa3.metrics.chaseRuns = Qa3.metrics.chaseRuns + 1
    if tier >= 2 and ProjectALife.Gait.grantBurst(actor, shell, target, now, distance, 0) then
        out = "sprint"
        Qa3.metrics.chaseSprints = Qa3.metrics.chaseSprints + 1
    end
    local boost = 1
    if tier >= 2 and moving and st.closing < d.closeFloor then
        boost = math.max(1, math.min(d.boostMax, st.open * (1 + d.margin) / math.max(st.sv, 0.5)))
    end
    st.boost = boost
    if boost > 1.001 then
        data.ProjectALifeChaseTempo = boost
        Qa3.metrics.chaseBoosts = Qa3.metrics.chaseBoosts + 1
    else
        data.ProjectALifeChaseTempo = nil
    end
    return out
end

function Qa3.chasing(aim, now)
    local st = type(aim) == "table" and aim.qa3 or nil
    return st ~= nil and st.tier ~= nil and st.tier >= 1 and st.chaseAt ~= nil
        and now >= st.chaseAt and now - st.chaseAt < Qa3.data.chase.staleMs
end

function Qa3.lead(aim, target, destination, now)
    if type(destination) ~= "table" or not Qa3.on("combatqa3_chase") or not Qa3.chasing(aim, now) then return destination end
    local st = aim.qa3
    local d = Qa3.data.chase
    if st.open < d.movingSpeed or st.target ~= target then return destination end
    local combat = ProjectALife.Combat
    local tx, ty, tz = combat.xyzOf(target)
    if tx == nil or (destination.x - tx) ^ 2 + (destination.y - ty) ^ 2 > d.leadTiles * d.leadTiles then return destination end
    local seconds = d.leadMs / 1000
    Qa3.metrics.leads = Qa3.metrics.leads + 1
    return { x = tx + st.vx * seconds, y = ty + st.vy * seconds, z = tz }
end

function Qa3.repath(shell, aim, now, repathMs, threshold)
    if not Qa3.chasing(aim, now) then return repathMs, threshold end
    local d = Qa3.data.chase
    Qa3.metrics.repaths = Qa3.metrics.repaths + 1
    return math.min(repathMs, d.repathMs), math.min(threshold, d.repathTiles)
end

function Qa3.distance(shell, target)
    local combat = ProjectALife.Combat
    local squared = combat.distanceSquared(shell, target)
    if squared == nil then return nil end
    return math.sqrt(squared)
end

function Qa3.closing(uid, shell, target, now)
    local distance = Qa3.distance(shell, target)
    if distance == nil then return nil, 0 end
    local d = Qa3.data.cornered
    local row = Qa3.gap[uid]
    if row == nil or row.target ~= target or now < row.at or now - row.at > d.staleMs then
        Qa3.gap[uid] = { at = now, gap = distance, rate = 0, target = target }
        return distance, 0
    end
    local elapsed = now - row.at
    if elapsed >= d.sampleMs then
        row.rate = row.rate * 0.5 + ((row.gap - distance) / (elapsed / 1000)) * 0.5
        row.at, row.gap = now, distance
    end
    return distance, row.rate
end

function Qa3.modeOf(actor, now)
    local d = Qa3.data
    local cached = Qa3.classes[actor.uid]
    local class
    if cached ~= nil and now >= cached.atMs and now - cached.atMs < d.cornered.classCacheMs then
        class = cached.value
    else
        local fear = ProjectALife.ModuleFear
        if fear ~= nil and type(fear.memberClass) == "function" then
            local ok, value = pcall(fear.memberClass, actor)
            if ok and type(value) == "string" then class = value end
        end
        Qa3.classes[actor.uid] = { atMs = now, value = class or false }
        class = class or false
    end
    local mode = class and d.archetypes[class] or nil
    return mode or d.archetypes.default
end

function Qa3.pressed(actor, shell, threat, now)
    local combat = ProjectALife.Combat
    if threat == nil or shell == nil or type(threat.isDead) == "function" and threat:isDead() == true then return false end
    local d = Qa3.data.cornered
    local distance, rate = Qa3.closing(actor.uid, shell, threat, now)
    if distance == nil then return false end
    local _, _, sz = combat.xyzOf(shell)
    local _, _, tz = combat.xyzOf(threat)
    if sz == nil or tz == nil or math.abs(sz - tz) >= 0.4 then return false end
    local perception = ProjectALife.Perception
    if perception ~= nil and type(perception.visible) == "function" and perception.visible(shell, threat) ~= true then
        return false
    end
    if distance <= d.reachTiles then return true end
    if combat.peekKind(threat) == "zombie" or distance > d.tiles then return false end
    if rate >= d.closing then return true end
    local data = combat.dataOf(shell)
    return data ~= nil and data.ProjectALifeWoundLeg == true and rate > -0.05
end

function Qa3.within(shell, threat)
    if type(threat.isDead) == "function" and threat:isDead() == true then return false end
    local distance = Qa3.distance(shell, threat)
    return distance ~= nil and distance <= Qa3.data.cornered.tiles
end

function Qa3.healthRatio(actor, shell)
    local survival = ProjectALife.Survival
    if survival == nil or type(survival.healthRatio) ~= "function" then return 1 end
    local ok, ratio = pcall(survival.healthRatio, actor, shell)
    if ok and tonumber(ratio) ~= nil then return tonumber(ratio) end
    return 1
end

function Qa3.committed(actor)
    if type(actor) ~= "table" then return false end
    local memory = actor.memory
    if type(memory) ~= "table" then return false end
    local raid = Qa3.data.raid
    if raid.kinds[string.lower(tostring(memory.encounterKind or ""))] == true then return true end
    if raid.kinds[string.lower(tostring(memory.encounter or ""))] == true then return true end
    return raid.modes[string.lower(tostring(memory.adminMode or ""))] == true
end

function Qa3.keepFighting(actor, shell, threat, reason, ratio, now)
    if type(actor) ~= "table" or actor.uid == nil then return false end
    now = tonumber(now) or Qa3.nowMs()
    if ProjectALife.MeleeRules ~= nil then
        local stays, why = ProjectALife.MeleeRules.stays(actor, shell, threat, reason, ratio, now)
        if stays == true then return true, why end
    end
    if reason == "morale_broken" and ProjectALife.CrewMorale ~= nil and ProjectALife.CrewMorale.releases(actor, shell, now) then
        return false
    end
    if Qa3.on("combatqa3_raidcommit") and Qa3.committed(actor) then
        local health = tonumber(ratio) or Qa3.healthRatio(actor, shell)
        if health > Qa3.data.raid.lastResortHealth then
            Qa3.metrics.raidKept = Qa3.metrics.raidKept + 1
            return true, "raid_commit"
        end
    end
    if not Qa3.on("combatqa3_cornered") or threat == nil then return false end
    if Qa3.modeOf(actor, now) ~= "fight" then
        Qa3.metrics.corneredSkipped = Qa3.metrics.corneredSkipped + 1
        return false
    end
    local until_ = Qa3.fightUntil[actor.uid]
    if until_ ~= nil and now < until_ and Qa3.within(shell, threat) then
        Qa3.metrics.corneredKept = Qa3.metrics.corneredKept + 1
        return true, "cornered"
    end
    if Qa3.pressed(actor, shell, threat, now) then
        Qa3.fightUntil[actor.uid] = now + Qa3.data.cornered.holdMs
        Qa3.metrics.corneredKept = Qa3.metrics.corneredKept + 1
        return true, "cornered"
    end
    return false
end

function Qa3.cornered(actor, shell, state, now, begin)
    if type(state) ~= "table" or type(actor) ~= "table" or actor.uid == nil or type(begin) ~= "function" then return nil end
    if not Qa3.on("combatqa3_cornered") or state.threat == nil then return nil end
    now = tonumber(now) or Qa3.nowMs()
    if Qa3.modeOf(actor, now) ~= "fight" then
        Qa3.metrics.corneredSkipped = Qa3.metrics.corneredSkipped + 1
        return nil
    end
    if not Qa3.pressed(actor, shell, state.threat, now) then return nil end
    local turned = begin(actor, shell, state.threat, state.threatKind, "cornered")
    if turned == nil then return nil end
    Qa3.fightUntil[actor.uid] = now + Qa3.data.cornered.holdMs
    Qa3.metrics.corneredTurns = Qa3.metrics.corneredTurns + 1
    return turned
end

function Qa3.sweepFled(now)
    local keep = Qa3.data.flip.armedMs
    local live = 0
    for uid, row in pairs(Qa3.fled) do
        if now < row.at or now - row.at >= keep then
            Qa3.fled[uid] = nil
        else
            live = live + 1
        end
    end
    Qa3.fledCount = live
end

function Qa3.retreatVeto(actor, shell, threat, threatKind, now, reason, begin)
    if type(actor) ~= "table" or actor.uid == nil or type(begin) ~= "function" or threat == nil then return nil end
    now = tonumber(now) or Qa3.nowMs()
    local keep, why = Qa3.keepFighting(actor, shell, threat, reason, nil, now)
    if keep == true and reason ~= "elder_safety" then
        local held = begin(actor, shell, threat, threatKind, why)
        if held ~= nil then return held end
    end
    local flip = Qa3.data.flip
    if flip.reasons[reason] == true and Qa3.on("combatqa3_flip") then
        local key = tostring(threat)
        local row = Qa3.fled[actor.uid]
        local window = reason == "gun_fear" and flip.armedMs or flip.gapMs
        if row ~= nil and row.key == key and now >= row.at and now - row.at < window then
            local held = begin(actor, shell, threat, threatKind, "no_bounce")
            if held ~= nil then
                Qa3.metrics.flipKept = Qa3.metrics.flipKept + 1
                return held
            end
            return nil
        end
        Qa3.fled[actor.uid] = { at = now, key = key }
        Qa3.fledCount = Qa3.fledCount + 1
        if Qa3.fledCount > flip.sweepAt then Qa3.sweepFled(now) end
    end
    return nil
end

function Qa3.memoryMs(kind)
    if not Qa3.on("combatqa3_memory") then return nil end
    local memory = Qa3.data.memory
    if kind == "player" then
        Qa3.metrics.memoryReads = Qa3.metrics.memoryReads + 1
        return memory.playerMs
    end
    if kind == "actor" then
        Qa3.metrics.memoryReads = Qa3.metrics.memoryReads + 1
        return memory.actorMs
    end
    return nil
end

function Qa3.crewOf(record, victimShell, player)
    local members = {}
    local registry, act = ProjectALife.ActorRegistry, ProjectALife.HostileAct
    local memory = type(record.memory) == "table" and record.memory or nil
    if registry == nil or act == nil or memory == nil or type(registry.each) ~= "function" then return members end
    local groupId, outpostId = memory.groupId, memory.outpostId
    if groupId == nil and outpostId == nil then return members end
    local vx, vy = act.xy(victimShell)
    if vx == nil and type(record.worldPosition) == "table" then
        vx, vy = tonumber(record.worldPosition.x), tonumber(record.worldPosition.y)
    end
    local reach = Qa3.data.alarm.tiles
    local relations = ProjectALife.Relations
    registry.each(function(other)
        if type(other) ~= "table" or other.lifecycle ~= "active" or other.uid == record.uid then return end
        local m = type(other.memory) == "table" and other.memory or {}
        if not ((groupId ~= nil and m.groupId == groupId) or (outpostId ~= nil and m.outpostId == outpostId)) then return end
        if type(m.guest) == "table" or type(m.visit) == "table" then return end
        local shell = act.shellFor(other.uid)
        if shell == nil or not act.alive(shell) then return end
        local sx, sy = act.xy(shell)
        if reach > 0 and vx ~= nil and sx ~= nil and (sx - vx) ^ 2 + (sy - vy) ^ 2 > reach * reach then return end
        local hostile = Qa3.committed(other)
        if not hostile and relations ~= nil and type(relations.hostileToPlayer) == "function" then
            local ok, answer = pcall(relations.hostileToPlayer, other, player)
            hostile = ok and answer == true
        end
        if hostile then members[#members + 1] = { record = other, shell = shell } end
    end)
    return members
end

function Qa3.alarm(player, record, victimShell, now, why)
    if player == nil or type(record) ~= "table" or not Qa3.on("combatqa3_alarm") then return 0 end
    local act = ProjectALife.HostileAct
    if act == nil or act.keyOf(player) == nil then return 0 end
    now = tonumber(now) or Qa3.nowMs()
    local memory = type(record.memory) == "table" and record.memory or {}
    local crew = tostring(memory.groupId or memory.outpostId or record.uid)
    local last = Qa3.alarmAt[crew]
    if last ~= nil and now >= last and now - last < Qa3.data.alarm.gapMs then return 0 end
    Qa3.alarmAt[crew] = now
    local members = Qa3.crewOf(record, victimShell, player)
    if #members == 0 then
        Qa3.metrics.alarmSkipped = Qa3.metrics.alarmSkipped + 1
        return 0
    end
    act.engage(members, player, now)
    local perception = ProjectALife.Perception
    if perception ~= nil and type(perception.noteAttacker) == "function" then
        for index = 1, #members do
            perception.noteAttacker(members[index].record.uid, player, Qa3.data.alarm.grudgeMs, "player")
        end
    end
    Qa3.metrics.alarms = Qa3.metrics.alarms + 1
    Qa3.metrics.alarmMembers = Qa3.metrics.alarmMembers + #members
    return #members
end

function Qa3.forget(uid)
    Qa3.gap[uid], Qa3.fightUntil[uid], Qa3.fled[uid], Qa3.classes[uid] = nil, nil, nil, nil
end

function Qa3.qaLine()
    local m = Qa3.metrics
    return "CombatQa3: chaseRuns=" .. m.chaseRuns .. " chaseSprints=" .. m.chaseSprints .. " boosts=" .. m.chaseBoosts
        .. " leads=" .. m.leads .. " repaths=" .. m.repaths .. " corneredTurns=" .. m.corneredTurns
        .. " corneredKept=" .. m.corneredKept .. " raidKept=" .. m.raidKept .. " flipKept=" .. m.flipKept
        .. " alarms=" .. m.alarms .. " alarmMembers=" .. m.alarmMembers
end

return Qa3
