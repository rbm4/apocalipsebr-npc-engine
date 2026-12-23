require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Combat/ALifeCombatCore"
require "ProjectALife/Combat/ALifeCombatApproach"
require "ProjectALife/Combat/ALifeCombatLife"
require "ProjectALife/Combat/ALifeCombatManeuver"
require "ProjectALife/Combat/ALifeFlankPlan"
require "ProjectALife/Behaviours/ALifeModuleCover"

ProjectALife = ProjectALife or {}

local Alive = {
    data = {
        laneRings = { 2, 3.5, 5, 7 },
        laneWideRings = { 2, 3.5, 5, 7, 9.5, 12 },
        laneBearings = 16,
        laneOps = 22,
        laneWideOps = 34,
        laneRetryMs = 600,
        laneMinMs = 1500,
        laneLegMs = 5500,
        laneSettleMs = 1500,
        laneRunBeyond = 3.5,
        holdExtendMs = 0,
        ignoreMs = 2500,
        bandLeadMs = 1400,
        bandMax = 3.5,
        trackBlend = 0.5,
        glanceChance = 40,
        glanceGapMs = 4500,
        glanceDegrees = 38,
        glanceStartMs = 120,
        glanceEndMs = 260,
        glanceReach = 6,
        glanceMinDistance = 6,
        calloutChance = 33,
        calloutGapMs = 14000,
        weaveMinRange = 5,
        weaveMaxRange = 16,
        weaveStep = 1.6,
        weaveGapMs = 2600,
        weaveJitterMs = 1600,
        weaveFlipMs = 8000,
        weaveDrift = 4.5,
        weaveLegMs = 1500,
        allyClear = 1.4,
        jogMinDistance = 4.5,
        jogMaxDistance = 12,
        squadMin = 3,
        squadStalemateMs = 2000,
        squadRosterMs = 1500,
        coverMinDistance = 3.5,
        coverHitMs = 4000,
        coverGapMs = 5000,
        coverHoldMs = 3500,
        coverRunBeyond = 3,
        pinRounds = 3,
        pinMinAmmo = 4,
        pinGapMs = 9000,
        pinCadenceMs = 380,
        pinTailMs = 150,
        pinRange = 28,
        freezeSquadMs = 300,
    },
    metrics = { lanes = 0, laneNone = 0, laneDelayMs = 0, holds = 0, glances = 0, callouts = 0, weaves = 0, weaveNone = 0,
        jogs = 0, squadGates = 0, covers = 0, pins = 0, freezes = 0 },
    rows = { lane = "combat4_lane", idle = "combat4_idle", weave = "combat4_weave", jog = "combat4_jog",
        squad = "combat4_squad", cover = "combat4_cover", pin = "combat4_pin", freeze = "combat4_freeze" },
    flanked = {},
    roster = {},
}
ProjectALife.CombatAlive = Alive

function Alive.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Alive.reset()
    Alive.flanked, Alive.roster = {}, {}
    for key in pairs(Alive.metrics) do Alive.metrics[key] = 0 end
end

function Alive.life()
    return ProjectALife.CombatLife
end

function Alive.person(target)
    local combat = ProjectALife.Combat
    return target ~= nil and combat.kindOf(target) ~= "zombie" and not combat.targetIsDown(target)
end

function Alive.track(aim, tx, ty, now)
    local t0 = aim.a4Tt
    if t0 == nil or now < t0 or now - t0 > 2500 then
        aim.a4Tx, aim.a4Ty, aim.a4Tt, aim.a4Vx, aim.a4Vy = tx, ty, now, 0, 0
        return
    end
    local dt = now - t0
    if dt < 250 then return end
    local k = Alive.data.trackBlend
    aim.a4Vx = (aim.a4Vx or 0) * (1 - k) + (tx - aim.a4Tx) * 1000 / dt * k
    aim.a4Vy = (aim.a4Vy or 0) * (1 - k) + (ty - aim.a4Ty) * 1000 / dt * k
    aim.a4Tx, aim.a4Ty, aim.a4Tt = tx, ty, now
end

function Alive.lead(aim, tx, ty)
    local d = Alive.data
    local seconds = d.bandLeadMs / 1000
    local dx, dy = (aim.a4Vx or 0) * seconds, (aim.a4Vy or 0) * seconds
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.4 then return tx, ty, false end
    if length > d.bandMax then dx, dy = dx / length * d.bandMax, dy / length * d.bandMax end
    return tx + dx, ty + dy, true
end

function Alive.callout(shell, event, now)
    if not Alive.on(Alive.rows.idle) then return end
    local combat = ProjectALife.Combat
    local data = combat.dataOf(shell)
    local voice = ProjectALife.Voice
    if data == nil or voice == nil or type(voice.play) ~= "function" then return end
    if now < (tonumber(data.ProjectALifeA4VoiceAt) or 0) then return end
    data.ProjectALifeA4VoiceAt = now + Alive.data.calloutGapMs
    if Alive.life().roll(100) >= Alive.data.calloutChance then return end
    Alive.metrics.callouts = Alive.metrics.callouts + 1
    pcall(voice.play, shell, event)
end

function Alive.laneSearch(actor, shell, target, weapon, aim, now, distance, wide)
    local d = Alive.data
    local life, man, combat = Alive.life(), ProjectALife.CombatManeuver, ProjectALife.Combat
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return nil end
    local px, py, moving = Alive.lead(aim, tx, ty)
    local fx, fy = tx - sx, ty - sy
    local flen = math.sqrt(fx * fx + fy * fy)
    if flen < 0.5 then return nil end
    fx, fy = fx / flen, fy / flen
    local want = combat.desiredRange(weapon, shell)
    local reach = combat.maximumRange(weapon, shell)
    local allies = life.allies(actor, tx, ty)
    local side = aim.a4Side or 0
    local rings = wide and d.laneWideRings or d.laneRings
    local cands = {}
    for index = 1, #rings do
        local ring = rings[index]
        for k = 0, d.laneBearings - 1 do
            local angle = k * 6.2831853 / d.laneBearings
            local x = math.floor(sx + math.cos(angle) * ring) + 0.5
            local y = math.floor(sy + math.sin(angle) * ring) + 0.5
            local dx, dy = x - sx, y - sy
            if dx * dx + dy * dy >= 1 and not man.carBlocked(x, y, sz, tx, ty, tz)
                    and not (moving and man.carBlocked(x, y, sz, px, py, tz)) then
                local remain = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
                if remain <= reach then
                    local lateral = fx * dy - fy * dx
                    local forward = fx * dx + fy * dy
                    local cost = math.sqrt(dx * dx + dy * dy) + 0.3 * math.abs(remain - want) + (forward > 0 and 0 or 1)
                    if side ~= 0 and lateral * side < 0 then cost = cost + 1.2 end
                    cands[#cands + 1] = { x = x, y = y, cost = cost, lateral = lateral }
                end
            end
        end
    end
    table.sort(cands, function(a, b) return a.cost < b.cost end)
    local ops = wide and d.laneWideOps or d.laneOps
    for index = 1, #cands do
        if ops <= 0 then break end
        local c = cands[index]
        if not life.crossesAlly(actor, allies, c.x, c.y, tx, ty) and not man.nearAlly(actor, allies, c.x, c.y)
                and not man.allyBlocked(shell, c.x, c.y, sz, tx, ty) then
            ops = ops - 1
            if life.walkable(shell, sx, sy, c.x, c.y, sz) and life.allowed(actor, shell, { x = c.x, y = c.y, z = sz }, target, weapon) then
                ops = ops - 1
                local clear = life.sees(c.x, c.y, sz, tx, ty, tz)
                if clear and moving then
                    ops = ops - 1
                    clear = life.sees(c.x, c.y, sz, px, py, tz)
                end
                if clear then
                    if c.lateral ~= 0 then aim.a4Side = c.lateral > 0 and 1 or -1 end
                    return { x = c.x, y = c.y, z = sz }
                end
            end
        end
    end
    return nil
end

function Alive.laneOffer(actor, shell, target, weapon, aim, now, distance)
    if not Alive.on(Alive.rows.lane) or type(aim) ~= "table" then return nil end
    local man, d = ProjectALife.CombatManeuver, Alive.data
    if not man.shooterOk(actor, shell, target, weapon, now) or not Alive.person(target) then return nil end
    man.refresh(shell, aim, now)
    if aim.man3 ~= nil then return nil end
    if now - (aim.a4SeenMs or -1e12) > 1500 then aim.a4BlockedAt, aim.a4Wide = now, nil end
    aim.a4SeenMs = now
    local tx, ty = Alive.life().xy(target)
    if tx == nil then return nil end
    Alive.track(aim, tx, ty, now)
    if now < (aim.a4LaneAt or 0) or now < (aim.man3CoolUntil or 0) then return nil end
    aim.a4LaneAt = now + d.laneRetryMs
    local point = Alive.laneSearch(actor, shell, target, weapon, aim, now, distance, aim.a4Wide == true)
    if point == nil then
        Alive.metrics.laneNone = Alive.metrics.laneNone + 1
        return nil
    end
    local sx, sy = Alive.life().xy(shell)
    point.reason = "a4_lane"
    point.pace = (point.x - sx) ^ 2 + (point.y - sy) ^ 2 > d.laneRunBeyond ^ 2 and "run" or "walk"
    Alive.metrics.lanes = Alive.metrics.lanes + 1
    Alive.metrics.laneDelayMs = Alive.metrics.laneDelayMs + (now - (aim.a4BlockedAt or now))
    Alive.callout(shell, "LOST_TARGET", now)
    return man.begin(aim, "lane", point, now, d.laneMinMs, d.laneLegMs, target)
end

function Alive.blockedOffer(actor, shell, target, weapon, aim, now, distance, reason)
    local lane = Alive.laneOffer(actor, shell, target, weapon, aim, now, distance)
    if lane ~= nil then return lane end
    return ProjectALife.CombatManeuver.blockedOffer(actor, shell, target, weapon, aim, now, distance, reason)
end

function Alive.holdOn(aim, target, weapon, now, since, timeout)
    if not Alive.on(Alive.rows.lane) or type(aim) ~= "table" or since == nil then return false end
    local combat = ProjectALife.Combat
    if not combat.isRanged(weapon) or not Alive.person(target) then return false end
    if now - since >= timeout + Alive.data.holdExtendMs then
        aim.a4HoldCounted = nil
        return false
    end
    if aim.man3 ~= nil then return "lane" end
    aim.a4Wide = true
    if aim.a4HoldCounted ~= since then
        aim.a4HoldCounted = since
        Alive.metrics.holds = Alive.metrics.holds + 1
    end
    return true
end

function Alive.ignoreMs(default, target)
    if not Alive.on(Alive.rows.lane) or not Alive.person(target) then return default end
    return math.min(default, Alive.data.ignoreMs)
end

function Alive.weaveOffer(actor, shell, target, weapon, aim, now, distance)
    if not Alive.on(Alive.rows.weave) or type(aim) ~= "table" or aim.hasFired ~= true then return nil end
    local combat, d, life = ProjectALife.Combat, Alive.data, Alive.life()
    if not Alive.person(target) or combat.targetIsGunman(target) ~= true then return nil end
    if combat.stackHeld(shell, now) or combat.pushActive(actor) or combat.limping(shell) == true then return nil end
    if combat.currentAmmo(weapon) <= 0 or now < (aim.coverUntilMs or 0) then return nil end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and flank.isFlanker(actor) then return nil end
    if distance == nil or distance < d.weaveMinRange or distance > d.weaveMaxRange then return nil end
    if now < (aim.a4WeaveAt or 0) then return nil end
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return nil end
    aim.a4WeaveAt = now + d.weaveGapMs + life.roll(d.weaveJitterMs + 1)
    if aim.a4WeaveTarget ~= target or aim.a4AnchorX == nil then
        aim.a4WeaveTarget, aim.a4AnchorX, aim.a4AnchorY = target, sx, sy
        aim.a4Side = life.roll(2) == 0 and 1 or -1
        aim.a4FlipAt = now + d.weaveFlipMs
    end
    local drift = math.sqrt((sx - aim.a4AnchorX) ^ 2 + (sy - aim.a4AnchorY) ^ 2)
    if drift > d.weaveDrift and now >= aim.a4FlipAt then
        aim.a4Side = -aim.a4Side
        aim.a4AnchorX, aim.a4AnchorY, aim.a4FlipAt = sx, sy, now + d.weaveFlipMs
    end
    local allies = life.allies(actor, tx, ty)
    local man = ProjectALife.CombatManeuver
    local x, y = life.tangent(sx, sy, tx, ty, aim.a4Side, d.weaveStep)
    local point
    if x ~= nil then
        x, y = math.floor(x) + 0.5, math.floor(y) + 0.5
        if (x - sx) ^ 2 + (y - sy) ^ 2 >= 1 and not man.carBlocked(x, y, sz, tx, ty, tz)
                and not life.crossesAlly(actor, allies, x, y, tx, ty) and not man.nearAlly(actor, allies, x, y)
                and life.walkable(shell, sx, sy, x, y, sz) and life.sees(x, y, sz, tx, ty, tz)
                and life.allowed(actor, shell, { x = x, y = y, z = sz }, target, weapon) then
            point = { x = x, y = y, z = sz }
        end
    end
    if point == nil then
        Alive.metrics.weaveNone = Alive.metrics.weaveNone + 1
        return nil
    end
    point.reason = "a4_weave"
    point.pace = "walk"
    point.legMs = d.weaveLegMs
    Alive.metrics.weaves = Alive.metrics.weaves + 1
    return point
end

function Alive.idleOffer(actor, shell, target, weapon, aim, now, distance, deadlineMs)
    if not Alive.on(Alive.rows.idle) or type(aim) ~= "table" then return end
    local combat, d, life = ProjectALife.Combat, Alive.data, Alive.life()
    if not Alive.person(target) or combat.currentAmmo(weapon) <= 0 then return end
    if distance == nil or distance < d.glanceMinDistance or now < (aim.a4GlanceAt or 0) then return end
    if (deadlineMs or 0) - now < d.glanceStartMs + d.glanceEndMs + 200 then return end
    aim.a4GlanceAt = now + d.glanceGapMs + life.roll(d.glanceGapMs)
    if life.roll(100) >= d.glanceChance then return end
    local sx, sy = life.xy(shell)
    local tx, ty = life.xy(target)
    if sx == nil or tx == nil then return end
    local dx, dy = tx - sx, ty - sy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.5 then return end
    aim.a4GlanceSide = -(aim.a4GlanceSide or 1)
    local angle = aim.a4GlanceSide * d.glanceDegrees * 0.0174533
    local c, s = math.cos(angle), math.sin(angle)
    local ux, uy = dx / length, dy / length
    aim.a4GlanceX = sx + (ux * c - uy * s) * d.glanceReach
    aim.a4GlanceY = sy + (ux * s + uy * c) * d.glanceReach
    aim.a4GlanceFrom = now + d.glanceStartMs
    aim.a4GlanceUntil = deadlineMs - d.glanceEndMs
    Alive.metrics.glances = Alive.metrics.glances + 1
    Alive.callout(shell, "CONTACT_HOSTILE", now)
end

function Alive.glance(shell, aim, now)
    local untilMs = aim.a4GlanceUntil
    if untilMs == nil then return false end
    if now >= untilMs then
        aim.a4GlanceUntil = nil
        return false
    end
    if now < aim.a4GlanceFrom then return false end
    local fence = ProjectALife.AIFence
    return fence ~= nil and type(fence.faceAimPoint) == "function"
        and fence.faceAimPoint(shell, aim.a4GlanceX, aim.a4GlanceY, now) == true
end

function Alive.jog(actor, shell, target, weapon, distance, now)
    if not Alive.on(Alive.rows.jog) or target == nil or weapon == nil then return false end
    local combat, d = ProjectALife.Combat, Alive.data
    if distance == nil or distance < d.jogMinDistance or distance > d.jogMaxDistance then return false end
    if combat.targetIsGunman(target) == true or combat.targetIsDown(target) then return false end
    if combat.isRanged(weapon) and combat.kindOf(target) == "zombie" then return false end
    if combat.limping(shell) == true then return false end
    local endurance = ProjectALife.Endurance
    if endurance ~= nil and endurance.canSprint(actor, shell, now) ~= true then return false end
    Alive.metrics.jogs = Alive.metrics.jogs + 1
    return true
end

function Alive.flankStalemate(default, groupId, target)
    if not Alive.on(Alive.rows.squad) then return default end
    local key = tostring(groupId) .. "|" .. tostring(target)
    if Alive.flanked[key] then return default end
    local flank = ProjectALife.FlankPlan
    local now = flank.nowMs()
    local row = Alive.roster[groupId]
    if row == nil or now - row.at >= Alive.data.squadRosterMs then
        local tx, ty = ProjectALife.CombatLife.xy(target)
        local list = tx ~= nil and flank.members(groupId, tx, ty) or {}
        row = { at = now, count = #list }
        Alive.roster[groupId] = row
    end
    if row.count < Alive.data.squadMin then return default end
    if flank.plans[groupId] ~= nil then
        Alive.flanked[key] = true
        Alive.metrics.squadGates = Alive.metrics.squadGates + 1
    end
    return math.min(default, Alive.data.squadStalemateMs)
end

function Alive.coverOffer(actor, shell, target, weapon, aim, now, distance, hurt)
    if not Alive.on(Alive.rows.cover) or type(aim) ~= "table" then return nil end
    local combat, d = ProjectALife.Combat, Alive.data
    if now < (aim.a4CoverAt or 0) or now < (aim.coverUntilMs or 0) then return nil end
    if not Alive.person(target) or combat.targetIsGunman(target) ~= true then return nil end
    if distance == nil or distance < d.coverMinDistance then return nil end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and flank.isFlanker(actor) then return nil end
    local data = combat.dataOf(shell)
    local hitAt = data ~= nil and tonumber(data.ProjectALifeLastHitAtMs) or nil
    local struck = hitAt ~= nil and now - hitAt <= d.coverHitMs
    if not struck and not combat.underFire(shell, now) then return nil end
    aim.a4CoverAt = now + d.coverGapMs
    local acceptPeek = function(point)
        return combat.positionOfferAllowed(actor, shell, point, { ranged = true, weapon = weapon, target = target })
    end
    local cover = ProjectALife.ModuleCover
    local point = cover.find(shell, target, { range = combat.holdReach(weapon, shell, target) or 0, peek = true, corner = true,
        acceptPeek = acceptPeek })
    if point == nil then return nil end
    point.reason = "a4_cover"
    point.holdMs = d.coverHoldMs
    point.pace = point.toSelf > d.coverRunBeyond and "run" or "walk"
    if point.peek ~= nil then
        point.maneuver = true
        point.holdMs = cover.settings.peekHoldMs
        point.legMs = cover.settings.peekLegMs
    end
    Alive.metrics.covers = Alive.metrics.covers + 1
    return point
end

function Alive.pinOrder(actor, shell, target, now)
    if not Alive.on(Alive.rows.pin) or type(actor) ~= "table" or shell == nil or target == nil then return false end
    local combat, d, life = ProjectALife.Combat, Alive.data, Alive.life()
    local data = combat.dataOf(shell)
    if data == nil then return false end
    local carry = tostring(data.ProjectALifeWeaponClass or "")
    if carry ~= "handgun" and carry ~= "shotgun" then return false end
    if now < (tonumber(data.ProjectALifeSuppressCooldownUntilMs) or 0) or now < (tonumber(data.ProjectALifeA4PinAt) or 0) then return false end
    local tx, ty, tz
    if target.getX ~= nil then
        if not Alive.person(target) then return false end
        tx, ty, tz = life.xy(target)
    else
        tx, ty, tz = tonumber(target.x), tonumber(target.y), tonumber(target.z) or 0
    end
    local sx, sy, sz = life.xy(shell)
    if tx == nil or sx == nil or math.abs((tz or 0) - (sz or 0)) >= 0.4 then return false end
    if (tx - sx) ^ 2 + (ty - sy) ^ 2 > d.pinRange ^ 2 then return false end
    local weapon = combat.weaponFor(shell)
    if weapon == nil or not combat.isRanged(weapon) then return false end
    local rounds = combat.currentAmmo(weapon)
    if rounds < d.pinMinAmmo then return false end
    local weapons = ProjectALife.Weapons
    if weapons ~= nil and type(weapons.racksAfterShot) == "function" and weapons.racksAfterShot(weapon) == true then return false end
    local jamming = ProjectALife.WeaponJamming
    if jamming ~= nil and type(jamming.isJammed) == "function" and jamming.isJammed(weapon) == true then return false end
    local man = ProjectALife.CombatManeuver
    if not life.sees(sx, sy, sz, tx, ty, tz) and not man.carBlocked(sx, sy, sz, tx, ty, tz) then return false end
    data.ProjectALifeSuppressX, data.ProjectALifeSuppressY, data.ProjectALifeSuppressZ = tx, ty, tz or 0
    data.ProjectALifeSuppressTracking, data.ProjectALifeSuppressTargetIdentity = nil, nil
    data.ProjectALifeSuppressUntilMs = now + d.pinRounds * d.pinCadenceMs + d.pinTailMs
    data.ProjectALifeSuppressCooldownUntilMs = now + d.pinGapMs
    data.ProjectALifeA4PinAt = now + d.pinGapMs
    data.ProjectALifeSuppressNextShotAtMs = now
    data.ProjectALifeSuppressCadenceMs = d.pinCadenceMs
    data.ProjectALifeSuppressAutomatic = nil
    data.ProjectALifeSuppressOwnerUid = actor.uid
    data.ProjectALifeSuppressSupportUntilMs = nil
    data.ProjectALifeAimAtX, data.ProjectALifeAimAtY = tx, ty
    data.ProjectALifeAimWalk = true
    local animations = ProjectALife.Animations
    if animations ~= nil then
        pcall(animations.setCombatHold, shell, true)
        pcall(animations.apply, shell, carry == "handgun" and "ready_handgun" or "ready_rifle")
    end
    Alive.metrics.pins = Alive.metrics.pins + 1
    return true
end

function Alive.pinLead(actor, shell, data, lead, now)
    if not Alive.on(Alive.rows.pin) or now < (tonumber(data.ProjectALifeA4PinAt) or 0) then return end
    if lead.kind == "zombie" or lead.x == nil or lead.y == nil then return end
    local age = now - (tonumber(lead.atMs) or -1e12)
    if age < 400 or age > 4000 or data.ProjectALifeCombatPhase == nil then return end
    local _, _, sz = Alive.life().xy(shell)
    Alive.pinOrder(actor, shell, { x = lead.x, y = lead.y, z = tonumber(lead.z) or sz }, now)
end

function Alive.freezeMs(actor, shell, ms)
    if not Alive.on(Alive.rows.freeze) or type(actor) ~= "table" then return ms end
    local memory = type(actor.memory) == "table" and actor.memory or nil
    if memory == nil or type(memory.groupId) ~= "string" then return ms end
    local combat = ProjectALife.Combat
    local weapon = combat.weaponFor(shell)
    if weapon == nil or not combat.isRanged(weapon) then return ms end
    if ms <= Alive.data.freezeSquadMs then return ms end
    Alive.metrics.freezes = Alive.metrics.freezes + 1
    return Alive.data.freezeSquadMs
end

function Alive.qaLine()
    local m = Alive.metrics
    return "[ALIFE-QA] CombatAlive: lanes=" .. m.lanes .. " laneNone=" .. m.laneNone .. " laneDelayMs=" .. m.laneDelayMs
        .. " holds=" .. m.holds .. " glances=" .. m.glances .. " callouts=" .. m.callouts .. " weaves=" .. m.weaves
        .. " weaveNone=" .. m.weaveNone .. " jogs=" .. m.jogs .. " squadGates=" .. m.squadGates .. " covers=" .. m.covers
        .. " pins=" .. m.pins .. " freezes=" .. m.freezes
end

return Alive
