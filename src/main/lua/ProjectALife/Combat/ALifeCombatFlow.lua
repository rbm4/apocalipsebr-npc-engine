require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Combat/ALifeCombatCore"
require "ProjectALife/Combat/ALifeCombatApproach"
require "ProjectALife/Combat/ALifeCombatLife"
require "ProjectALife/Combat/ALifeCombatManeuver"
require "ProjectALife/Combat/ALifeFlankPlan"

ProjectALife = ProjectALife or {}

local Flow = {
    data = {
        stepMinRange = 4.5,
        stepSize = 1.4,
        stepGapMs = 2600,
        stepJitterMs = 1800,
        stepLegMs = 1700,
        flipMs = 8000,
        drift = 4.5,
        pressFarFactor = 1.6,
        pressMinTiles = 9,
        pressStep = 2.6,
        pressSide = 0.8,
        pressGapMs = 2400,
        pressKeepFactor = 1.0,
        reactMs = 2000,
        reactSize = 2.4,
        reactGapMs = 1500,
        squadSlotMs = 1200,
        keepFactor = 0.85,
        allySpace = 1.8,
        lowAmmoShare = 0.34,
        faceMaxMs = 350,
        faceSnapMs = 150,
        faceContact = 2.2,
        movePercent = 70,
        maxRange = 24,
        retryMs = 600,
        anchorMax = 3.2,
        anchorReset = 8,
        returnDrift = 1.0,
        awaySlack = 0.6,
    },
    rows = { step = "combat5_step", press = "combat5_press", react = "combat5_react", face = "combat5_face" },
    poseRow = "fightpose_move",
    metrics = { offers = 0, steps = 0, presses = 0, reacts = 0, noPoint = 0, refused = 0, faceHeld = 0, faceSnaps = 0 },
    refusals = {},
    squad = {},
    seed = 20261105,
    shares = {},
    shareCount = 0,
}
ProjectALife.CombatFlow = Flow

function Flow.on(name)
    local experiments = ProjectALife.Experiments
    if experiments == nil or type(experiments.enabled) ~= "function" then return false end
    if experiments.enabled(name) == true then return true end
    return (name == Flow.rows.step or name == Flow.rows.react) and experiments.enabled(Flow.poseRow) == true
end

function Flow.poseOnly()
    local experiments = ProjectALife.Experiments
    if experiments == nil or type(experiments.enabled) ~= "function" then return false end
    return experiments.enabled(Flow.poseRow) == true and experiments.enabled(Flow.rows.step) ~= true
        and experiments.enabled(Flow.rows.react) ~= true
end

function Flow.share(uid)
    local text = tostring(uid)
    local cached = Flow.shares[text]
    if cached ~= nil then return cached end
    local hash = 5381
    for index = 1, #text do hash = (hash * 33 + string.byte(text, index)) % 2147483647 end
    for _ = 1, 3 do hash = (hash * 48271) % 2147483647 end
    if Flow.shareCount >= 512 then Flow.shares, Flow.shareCount = {}, 0 end
    Flow.shares[text], Flow.shareCount = hash % 100, Flow.shareCount + 1
    return hash % 100
end

function Flow.anyOn()
    local rows = Flow.rows
    return Flow.on(rows.step) or Flow.on(rows.press) or Flow.on(rows.react)
end

function Flow.reset()
    Flow.squad, Flow.refusals = {}, {}
    for key in pairs(Flow.metrics) do Flow.metrics[key] = 0 end
end

function Flow.roll(limit)
    Flow.seed = (Flow.seed * 1103515245 + 12345) % 2147483648
    return math.floor(Flow.seed / 2147483648 * limit)
end

function Flow.refuse(reason)
    Flow.metrics.refused = Flow.metrics.refused + 1
    Flow.refusals[reason] = (Flow.refusals[reason] or 0) + 1
    return nil
end

function Flow.lowPose(shell, uid, now)
    local lab = ProjectALife.AnimationLab
    if lab ~= nil and type(lab.poseOf) == "function" and (lab.poseOf(shell) ~= nil or lab.rising(shell) == true) then
        return true
    end
    local bound = ProjectALife.StanceBound
    if bound ~= nil and type(bound.roleOf) == "function" and bound.roleOf(uid, now) ~= nil then return true end
    return false
end

function Flow.slot(actor, now, take)
    local memory = type(actor.memory) == "table" and actor.memory or nil
    local key = memory ~= nil and type(memory.groupId) == "string" and memory.groupId or actor.uid
    local row = Flow.squad[key]
    if row ~= nil and row.uid ~= actor.uid and now < row.untilMs then return false end
    if take then Flow.squad[key] = { uid = actor.uid, untilMs = now + Flow.data.squadSlotMs } end
    return true
end

function Flow.nearAlly(actor, list, x, y)
    local space = Flow.data.allySpace
    for index = 1, #list do
        local member = list[index]
        if member ~= nil and member.uid ~= actor.uid and member.shell ~= nil then
            local mx, my = ProjectALife.CombatLife.xy(member.shell)
            if mx ~= nil and (mx - x) ^ 2 + (my - y) ^ 2 < space * space then return true end
        end
    end
    return false
end

function Flow.lateralRefusal(combat, life, weapon, shell, distance, sx, sy, sz, tx, ty, tz)
    local limit = Flow.data.maxRange
    if type(combat.effectiveRange) == "function" then
        local range = tonumber(combat.effectiveRange(weapon, shell))
        if range ~= nil and range < limit then limit = range end
    end
    if distance > limit then return "range" end
    if not life.sees(sx, sy, sz, tx, ty, tz) then return "no_sight" end
    return nil
end

function Flow.sideToward(sx, sy, tx, ty, ax, ay, keep)
    local dx, dy = tx - sx, ty - sy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.5 then return keep end
    local pull = ((ax - sx) * -dy + (ay - sy) * dx) / length
    if pull > 0.05 then return 1 end
    if pull < -0.05 then return -1 end
    return keep
end

function Flow.point(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, side, lateral, forward, minKeep, maxReach, allies, anchor)
    local life, man = ProjectALife.CombatLife, ProjectALife.CombatManeuver
    local dx, dy = tx - sx, ty - sy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 1 then return nil end
    local ux, uy = dx / length, dy / length
    local x = sx - uy * side * lateral + ux * forward
    local y = sy + ux * side * lateral + uy * forward
    x, y = math.floor(x) + 0.5, math.floor(y) + 0.5
    if (x - sx) ^ 2 + (y - sy) ^ 2 < 1 then return Flow.refuse("pt_same") end
    local nd = math.sqrt((x - tx) ^ 2 + (y - ty) ^ 2)
    if nd < minKeep or nd > maxReach then return Flow.refuse("pt_band") end
    if anchor ~= nil then
        if nd > length + Flow.data.awaySlack then return Flow.refuse("pt_away") end
        local there = (x - anchor.x) ^ 2 + (y - anchor.y) ^ 2
        if there > Flow.data.anchorMax ^ 2 and there > (sx - anchor.x) ^ 2 + (sy - anchor.y) ^ 2 then
            return Flow.refuse("pt_anchor")
        end
    end
    if man.carBlocked(x, y, sz, tx, ty, tz) then return Flow.refuse("pt_car") end
    if life.crossesAlly(actor, allies, x, y, tx, ty) then return Flow.refuse("pt_line_ally") end
    if Flow.nearAlly(actor, allies, x, y) then return Flow.refuse("pt_near_ally") end
    if not life.walkable(shell, sx, sy, x, y, sz) then return Flow.refuse("pt_walk") end
    if not life.sees(x, y, sz, tx, ty, tz) then return Flow.refuse("pt_sight") end
    local point = { x = x, y = y, z = sz }
    if ProjectALife.Combat.leashOffer(actor, point) == nil then return Flow.refuse("pt_leash") end
    return point
end

function Flow.offer(actor, shell, target, weapon, aim, now, distance)
    if type(aim) ~= "table" or target == nil or weapon == nil or distance == nil then return nil end
    if not Flow.anyOn() then return nil end
    local combat, d, life = ProjectALife.Combat, Flow.data, ProjectALife.CombatLife
    if not combat.isRanged(weapon) or combat.kindOf(target) == "zombie" or combat.targetIsDown(target) then return nil end
    local m = Flow.metrics
    m.offers = m.offers + 1
    local data = combat.dataOf(shell)
    local hitAt = data ~= nil and tonumber(data.ProjectALifeLastHitAtMs) or nil
    local reacting = hitAt ~= nil and now - hitAt <= d.reactMs and aim.c5ReactHit ~= hitAt and now >= (aim.c5ReactAt or 0)
    if not reacting and now < (aim.c5NextAt or 0) then return nil end
    local pose = Flow.poseOnly()
    if pose and Flow.share(actor.uid) >= (tonumber(d.movePercent) or 100) then return Flow.refuse("pose_pct") end
    if aim.hasFired ~= true then return Flow.refuse("not_fired") end
    if combat.stackHeld(shell, now) or combat.pushActive(actor) then return Flow.refuse("stack_push") end
    if combat.limping(shell) == true then return Flow.refuse("limp") end
    if combat.currentAmmo(weapon) <= 0 or aim.tacticalReload == true then return Flow.refuse("ammo") end
    if now < (aim.coverUntilMs or 0) then return Flow.refuse("cover") end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and flank.isFlanker(actor) then return Flow.refuse("flanker") end
    if Flow.lowPose(shell, actor.uid, now) then return Flow.refuse("pose") end
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return nil end
    local blocked = nil
    if pose then blocked = Flow.lateralRefusal(combat, life, weapon, shell, distance, sx, sy, sz, tx, ty, tz) end
    local standoff = combat.desiredRange(weapon, shell)
    local reach = combat.engagementReach(weapon, shell, target, distance) * 0.95
    local minKeep = math.min(math.max(d.stepMinRange, standoff * d.keepFactor), distance - 0.3)
    reach = math.max(reach, distance + 0.3)
    local kind, lateral, forward, gap
    if Flow.on(Flow.rows.react) and reacting and blocked == nil then
        aim.c5ReactHit, aim.c5ReactAt = hitAt, now + d.reactGapMs
        kind, lateral, forward, gap = "react", d.reactSize, 0, d.reactGapMs
    elseif now < (aim.c5NextAt or 0) then
        return nil
    elseif Flow.on(Flow.rows.press) and distance > standoff * d.pressFarFactor and distance > d.pressMinTiles
            and not combat.lowAmmo(shell, weapon) then
        kind, lateral, forward, gap = "press", d.pressSide, d.pressStep, d.pressGapMs
        minKeep = math.max(minKeep, standoff * d.pressKeepFactor)
    elseif Flow.on(Flow.rows.step) and distance >= d.stepMinRange and blocked == nil then
        kind, lateral, forward, gap = "step", d.stepSize, 0, d.stepGapMs
    else
        if blocked == "no_sight" then aim.c5NextAt = now + d.retryMs end
        if blocked ~= nil then return Flow.refuse(blocked) end
        return nil
    end
    if kind ~= "react" and not Flow.slot(actor, now, false) then return Flow.refuse("squad_slot") end
    aim.c5NextAt = now + gap + Flow.roll(d.stepJitterMs + 1)
    if aim.c5Target ~= target or aim.c5Side == nil then
        aim.c5Target, aim.c5AnchorX, aim.c5AnchorY = target, sx, sy
        aim.c5Side = Flow.roll(2) == 0 and 1 or -1
        aim.c5FlipAt = now + d.flipMs
    end
    if not pose and kind ~= "press" and now >= aim.c5FlipAt
            and (sx - aim.c5AnchorX) ^ 2 + (sy - aim.c5AnchorY) ^ 2 > d.drift * d.drift then
        aim.c5Side = -aim.c5Side
        aim.c5AnchorX, aim.c5AnchorY, aim.c5FlipAt = sx, sy, now + d.flipMs
    end
    if kind == "react" then aim.c5Side = -aim.c5Side end
    local anchor = nil
    if pose and kind ~= "press" then
        local off = (sx - aim.c5AnchorX) ^ 2 + (sy - aim.c5AnchorY) ^ 2
        if off > d.anchorReset * d.anchorReset then
            aim.c5AnchorX, aim.c5AnchorY, off = sx, sy, 0
        end
        anchor = { x = aim.c5AnchorX, y = aim.c5AnchorY }
        if off >= d.returnDrift * d.returnDrift then
            aim.c5Side = Flow.sideToward(sx, sy, tx, ty, anchor.x, anchor.y, aim.c5Side)
        end
    end
    local allies = life.allies(actor, tx, ty)
    local point = Flow.point(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, aim.c5Side, lateral, forward, minKeep, reach, allies, anchor)
    if point == nil then
        local other = -aim.c5Side
        point = Flow.point(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, other, lateral, forward, minKeep, reach, allies, anchor)
        if point ~= nil then aim.c5Side = other end
    end
    if point == nil and kind == "press" then
        point = Flow.point(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, aim.c5Side, d.stepSize, 0, minKeep, reach, allies)
        if point ~= nil then kind = "step" end
    end
    if point == nil then
        m.noPoint = m.noPoint + 1
        return nil
    end
    Flow.slot(actor, now, true)
    point.reason = "c5_" .. kind
    point.pace = "walk"
    if anchor ~= nil then point.pace = "guard" end
    point.legMs = d.stepLegMs
    if kind == "react" then m.reacts = m.reacts + 1 elseif kind == "press" then m.presses = m.presses + 1 else m.steps = m.steps + 1 end
    return point
end

function Flow.faceActive(shell, target)
    if not Flow.on(Flow.rows.face) then return false end
    local combat = ProjectALife.Combat
    if combat.kindOf(target) ~= "zombie" then return false end
    local sx, sy = combat.xyOf(shell)
    local tx, ty = combat.xyOf(target)
    if sx == nil or tx == nil then return false end
    local limit = Flow.data.faceContact
    return (sx - tx) ^ 2 + (sy - ty) ^ 2 <= limit * limit
end

function Flow.faceLimitMs(shell, target, limit)
    if Flow.faceActive(shell, target) then
        Flow.metrics.faceHeld = Flow.metrics.faceHeld + 1
        return math.min(limit, Flow.data.faceMaxMs)
    end
    return limit
end

function Flow.faceSnap(shell, target, waited)
    if waited >= Flow.data.faceSnapMs and Flow.faceActive(shell, target) then
        Flow.metrics.faceSnaps = Flow.metrics.faceSnaps + 1
        ProjectALife.Combat.faceTarget(shell, target)
    end
end

function Flow.qaLine()
    local m, parts = Flow.metrics, {}
    for reason, count in pairs(Flow.refusals) do parts[#parts + 1] = reason .. ":" .. count end
    table.sort(parts)
    return "[ALIFE-QA] CombatFlow: offers=" .. m.offers .. " steps=" .. m.steps .. " presses=" .. m.presses .. " reacts=" .. m.reacts
        .. " faceHeld=" .. m.faceHeld .. " faceSnaps=" .. m.faceSnaps .. " noPoint=" .. m.noPoint .. " refused=" .. m.refused .. " by={" .. table.concat(parts, ";") .. "}"
end

return Flow
