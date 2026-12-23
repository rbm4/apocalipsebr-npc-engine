require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Near = {
    data = {
        nearTiles = 2.6,
        farTargetTiles = 5.0,
        nearScanMs = 600,
        nearHoldMs = 3000,
        backTiles = 3.2,
        backMinTiles = 1.3,
        backStep = 2.2,
        backGapMs = 2400,
        backLegMs = 1100,
        backSettleGain = 1.4,
        backWindowMs = 12000,
        backMax = 3,
        backCrowd = 3,
        backFacing = 0.2,
        rallyMinTiles = 2.5,
        rallyMaxTiles = 30,
        rallyKeepTiles = 3,
        rallyAhead = 0.2,
        traceMs = 2500,
        traceKeep = 200,
    },
    last = {},
    lastCount = 0,
    m = { near = 0, nearScans = 0, back = 0, backCapped = 0, backCrowd = 0, backNoPoint = 0, backSkipped = 0,
        rally = 0, rallyNone = 0 },
}
ProjectALife.CombatNear = Near

function Near.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function Near.note(uid, kind, now)
    if uid == nil then return end
    local last = Near.last
    if last[uid] == nil then
        if Near.lastCount >= Near.data.traceKeep then Near.last, Near.lastCount = {}, 0 end
        Near.lastCount = Near.lastCount + 1
    end
    Near.last[uid] = { kind = kind, atMs = now }
end

function Near.traceTag(uid, now)
    local hit = Near.last[uid]
    if hit == nil or now - hit.atMs > Near.data.traceMs then return nil end
    return hit.kind
end

function Near.zombieKind(body)
    local combat = ProjectALife.Combat
    return combat ~= nil and combat.kindOf(body) == "zombie"
end

function Near.closer(actor, shell, target, distance, aim, now)
    if not Near.on("combat9_near") then return nil end
    local data = Near.data
    if type(aim) ~= "table" or distance == nil or distance <= data.farTargetTiles then return nil end
    if now < (aim.c9NearAtMs or 0) or now < (aim.c9NearHoldMs or 0) then return nil end
    aim.c9NearAtMs = now + data.nearScanMs
    local combat = ProjectALife.Combat
    if combat == nil or not Near.zombieKind(target) then return nil end
    Near.m.nearScans = Near.m.nearScans + 1
    local list = combat.footZombies(shell, data.nearTiles)
    local best, bestDistance
    for index = 1, #list do
        local row = list[index]
        if row.body ~= target and (bestDistance == nil or row.distance < bestDistance) then
            best, bestDistance = row.body, row.distance
        end
    end
    if best == nil then return nil end
    aim.c9NearHoldMs = now + data.nearHoldMs
    Near.m.near = Near.m.near + 1
    Near.note(actor.uid, "near", now)
    return best
end

function Near.backReach(target)
    local combat = ProjectALife.Combat
    if combat ~= nil and type(combat.zombieKiteReach) == "function" then
        return combat.zombieKiteReach(target, Near.data.backTiles)
    end
    return Near.data.backTiles
end

function Near.back(actor, shell, target, weapon, aim, now, distance)
    if not Near.on("combat9_back") then return nil end
    local doctrine = ProjectALife.JuggernautDoctrine
    if doctrine ~= nil and doctrine.holdsGround(shell) then return doctrine.refuse("back_step") end
    local data = Near.data
    local reach = Near.backReach(target)
    if type(aim) ~= "table" or distance == nil or distance > reach + 1 then return nil end
    if now < (aim.c9BackAtMs or 0) then return nil end
    local combat = ProjectALife.Combat
    if combat == nil or not Near.zombieKind(target) then return nil end
    if combat.targetIsDown(target) then return nil end
    local flow = ProjectALife.CombatFlow
    local hold = ProjectALife.HoldAngle
    local d = shell:getModData()
    if combat.stackHeld(shell, now) or combat.pushActive(actor) or combat.limping(shell) == true
            or (hold ~= nil and (tonumber(hold.live) or 0) ~= 0) or combat.holdsPost(d)
            or (flow ~= nil and type(flow.lowPose) == "function" and flow.lowPose(shell, actor.uid, now)) then
        Near.m.backSkipped = Near.m.backSkipped + 1
        return nil
    end
    local list = combat.footZombies(shell, reach)
    local nearest
    for index = 1, #list do
        local row = list[index]
        if row.distance >= data.backMinTiles and (nearest == nil or row.distance < nearest.distance) then nearest = row end
    end
    if nearest == nil or nearest.facing < data.backFacing then return nil end
    for index = 1, #list do
        if list[index].distance < data.backMinTiles then return nil end
    end
    if #list >= data.backCrowd then
        Near.m.backCrowd = Near.m.backCrowd + 1
        return nil
    end
    if aim.c9WinAtMs == nil or now - aim.c9WinAtMs >= data.backWindowMs then aim.c9WinAtMs, aim.c9WinCount = now, 0 end
    if aim.c9WinCount >= data.backMax then
        Near.m.backCapped = Near.m.backCapped + 1
        return nil
    end
    local point = combat.backStepPoint(shell, nearest.body, data.backStep)
    if point ~= nil then point = combat.leashOffer(actor, point) end
    if point == nil then
        aim.c9BackAtMs = now + data.backGapMs
        Near.m.backNoPoint = Near.m.backNoPoint + 1
        return nil
    end
    aim.c9WinCount = aim.c9WinCount + 1
    aim.c9BackAtMs = now + data.backGapMs
    Near.m.back = Near.m.back + 1
    Near.note(actor.uid, "back", now)
    local endurance = ProjectALife.Endurance
    local sprint = endurance ~= nil and endurance.canSprint(actor, shell, now) == true
    return { x = point.x, y = point.y, z = point.z, pace = sprint and "run" or "walk",
        legMs = data.backLegMs, settle = distance + data.backSettleGain }
end

function Near.contactFire(shell, aim, now, distance)
    if not Near.on("pbfire_contact_fire") or type(aim) ~= "table" then return false end
    if aim.pbShoveAt ~= nil and now - aim.pbShoveAt < 4000 and (tonumber(aim.lifeShots) or 0) <= (aim.pbShoveShots or 0) then
        return true
    end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.footZombies) ~= "function" then return false end
    return #combat.footZombies(shell, 1.6) >= 2
end

function Near.noteShove(aim, now, deadline)
    if not Near.on("pbfire_contact_fire") or type(aim) ~= "table" then return deadline end
    aim.pbShoveAt, aim.pbShoveShots = now, tonumber(aim.lifeShots) or 0
    return math.min(deadline, now + 350)
end

function Near.actorOf(shell)
    local ok, modData = pcall(shell.getModData, shell)
    local uid = ok and type(modData) == "table" and modData.ProjectALifeUID or nil
    local registry = ProjectALife.ActorRegistry
    if type(uid) ~= "string" or registry == nil then return nil end
    return (registry.peek or registry.read)(uid)
end

function Near.rally(shell, threat)
    if not Near.on("combat9_rally") then return nil end
    local now = type(getTimestampMs) == "function" and getTimestampMs() or 0
    local combat, tactics = ProjectALife.Combat, ProjectALife.SquadTactics
    if combat == nil or tactics == nil or shell == nil or threat == nil or not Near.zombieKind(threat) then return nil end
    local actor = Near.actorOf(shell)
    local memory = actor ~= nil and actor.memory or nil
    if type(memory) ~= "table" or memory.groupId == nil then return nil end
    local sx, sy, sz = combat.xyzOf(shell)
    local tx, ty = combat.xyOf(threat)
    if sx == nil or tx == nil then return nil end
    local data = Near.data
    local ax, ay = sx - tx, sy - ty
    local length = math.sqrt(ax * ax + ay * ay)
    if length < 0.1 then return nil end
    ax, ay = ax / length, ay / length
    local _, mates = tactics.livingMembers(memory.groupId, actor.uid, sx, sy, data.rallyMaxTiles)
    local best, bestDistance
    for index = 1, #mates do
        local mate = mates[index].shell
        local mx, my, mz = combat.xyzOf(mate)
        if mx ~= nil and math.abs((mz or 0) - (sz or 0)) < 1 then
            local dx, dy = mx - sx, my - sy
            local span = math.sqrt(dx * dx + dy * dy)
            if span >= data.rallyMinTiles and (dx * ax + dy * ay) / span >= data.rallyAhead
                    and (bestDistance == nil or span < bestDistance) then
                best, bestDistance = { x = mx, y = my, z = sz, span = span, dx = dx, dy = dy }, span
            end
        end
    end
    if best == nil then
        Near.m.rallyNone = Near.m.rallyNone + 1
        return nil
    end
    local keep = math.min(data.rallyKeepTiles, best.span * 0.5)
    local x, y = best.x - best.dx / best.span * keep, best.y - best.dy / best.span * keep
    Near.m.rally = Near.m.rally + 1
    Near.note(actor.uid, "rally", now)
    return { x = x, y = y, z = sz }
end

function Near.qaLine()
    local m = Near.m
    return "CombatNear: near=" .. tostring(Near.on("combat9_near")) .. " back=" .. tostring(Near.on("combat9_back"))
        .. " rally=" .. tostring(Near.on("combat9_rally")) .. " retargets=" .. m.near .. " scans=" .. m.nearScans
        .. " backSteps=" .. m.back .. " capped=" .. m.backCapped .. " crowd=" .. m.backCrowd .. " noPoint=" .. m.backNoPoint
        .. " skipped=" .. m.backSkipped .. " rallies=" .. m.rally .. " rallyNone=" .. m.rallyNone
end

-- contact escape, contact legs, facing while holding or recovering (rows contact_escape_ranged, recover_threat_face)
Near.data.contactScanMs = 150
Near.data.contactNoShoveMs = 300
Near.data.contactNoShotMs = 600
Near.data.contactChainMs = 2000
Near.data.contactRetryMs = 400
Near.data.contactStepTiles = 2.0
Near.data.contactLegMs = 1000
Near.data.contactSettleGain = 1.4
Near.data.contactCrowdTiles = 2.5
Near.data.meleeContactTiles = 0.85
Near.data.meleeContactLeg = 0.6
Near.data.holdFaceTiles = 6
Near.data.recoverScanTiles = 6
Near.data.recoverChaseTiles = 4
Near.data.recoverScanMs = 250
Near.data.recoverMemoMs = 2000
Near.data.recoverFacing = 0.5
Near.data.recoverClosing = 0.3
Near.contactPhases = { aim = true, approach = true, recovery = true }
Near.turns = { 0, 0.785, -0.785, 1.571, -1.571 }
Near.watch = setmetatable({}, { __mode = "k" })
Near.cm = { contacts = 0, steps = 0, crowd = 0, shoves = 0, noShove = 0, capped = 0, chained = 0, noPoint = 0,
    refused = 0, legKept = 0, meleeLeg = 0, holdFaced = 0, faced = 0, chasers = 0, investigate = 0 }

function Near.contactOn()
    return Near.on("contact_escape_ranged")
end

function Near.faceOn()
    return Near.on("recover_threat_face")
end

function Near.shoveReach(combat)
    return tonumber((combat.settings or {}).shoveDistance) or 1.15
end

function Near.nearest(list)
    local best
    for index = 1, #list do
        local row = list[index]
        if best == nil or row.distance < best.distance then best = row end
    end
    return best
end

-- the shove the aim phase could throw now
function Near.shoveOpen(combat, actor, shell, body, gap, now)
    if gap >= Near.shoveReach(combat) or combat.targetIsDown(body) then return false end
    local discipline = ProjectALife.GunDiscipline
    if discipline ~= nil and type(discipline.switchOn) == "function" and not discipline.switchOn(actor) then return false end
    return combat.canShove(body) == true and combat.shoveReady(shell, now) == true
end

-- walkable point step tiles along (dx, dy), else 0.6 of it; nil when a wall cuts the leg
function Near.clearStep(combat, sx, sy, sz, dx, dy, step)
    for _, scale in ipairs({ 1, 0.6 }) do
        local move = step * scale
        local parts = math.max(1, math.ceil(move / 0.5))
        local px, py, ok = sx, sy, true
        for part = 1, parts do
            local qx, qy = sx + dx * move * part / parts, sy + dy * move * part / parts
            if (math.floor(qx) ~= math.floor(px) or math.floor(qy) ~= math.floor(py))
                    and not combat.stepClear(px, py, qx, qy, sz) then
                ok = false
                break
            end
            px, py = qx, qy
        end
        if ok then return { x = px, y = py, z = sz } end
    end
    return nil
end

-- away from the centroid of the zombies around the shell (from the contact one when alone or surrounded)
function Near.awayPoint(combat, shell, row, step)
    local sx, sy, sz = combat.xyzOf(shell)
    if sx == nil then return nil, false end
    local list = combat.footZombies(shell, Near.data.contactCrowdTiles)
    local cx, cy, count = 0, 0, 0
    for index = 1, #list do
        cx, cy, count = cx + list[index].x, cy + list[index].y, count + 1
    end
    local ax, ay
    if count >= 2 then ax, ay = sx - cx / count, sy - cy / count end
    if ax == nil or ax * ax + ay * ay < 0.0025 then ax, ay = sx - row.x, sy - row.y end
    local length = math.sqrt(ax * ax + ay * ay)
    if length < 0.05 then return nil, count >= 2 end
    ax, ay = ax / length, ay / length
    for _, turn in ipairs(Near.turns) do
        local c, s = math.cos(turn), math.sin(turn)
        local point = Near.clearStep(combat, sx, sy, sz, ax * c - ay * s, ax * s + ay * c, step)
        if point ~= nil then return point, count >= 2 end
    end
    return nil, count >= 2
end

function Near.contactStep(combat, actor, shell, target, aim, row, now)
    local d = Near.data
    local doctrine = ProjectALife.JuggernautDoctrine
    if (doctrine ~= nil and type(doctrine.holdsGround) == "function" and doctrine.holdsGround(shell))
            or combat.stackHeld(shell, now) or combat.pushActive(actor) or combat.holdsPost(combat.dataOf(shell)) then
        Near.cm.refused = Near.cm.refused + 1
        aim.ccRetryAtMs = now + d.contactRetryMs
        return nil
    end
    local step = d.contactStepTiles
    if combat.limping(shell) == true then step = step * 0.5 end
    local point, crowd = Near.awayPoint(combat, shell, row, step)
    if point ~= nil then point = combat.leashOffer(actor, point) end
    if point == nil then
        Near.cm.noPoint = Near.cm.noPoint + 1
        aim.ccRetryAtMs = now + d.contactRetryMs
        return nil
    end
    aim.kitePoint = point
    aim.kiteSettleDistance = 999
    if row.body == target then aim.kiteSettleDistance = row.distance + d.contactSettleGain end
    combat.setAimWalk(shell, false, "break_contact")
    local pace = "walk"
    local endurance = ProjectALife.Endurance
    if endurance ~= nil and type(endurance.canSprint) == "function" and endurance.canSprint(actor, shell, now) == true then
        pace = "run"
    end
    combat.pathToward(shell, point, pace, true)
    aim.ccStepAtMs, aim.ccSinceMs = now, nil
    Near.cm.steps = Near.cm.steps + 1
    if crowd then Near.cm.crowd = Near.cm.crowd + 1 end
    Near.note(actor.uid, "contact", now)
    return { kind = "step", phase = "kite", untilMs = now + d.contactLegMs, pace = pace }
end

-- gun carrier with a zombie inside shove reach: shove when one is open and the gun was silent contactNoShotMs,
-- else step away after contactNoShoveMs (at once right after an earlier step); nil = no change
function Near.contactEscape(actor, shell, target, weapon, aim, action, phase, distance, now)
    if type(aim) ~= "table" or not Near.contactOn() then return nil end
    local combat = ProjectALife.Combat
    if combat == nil or weapon == nil or Near.contactPhases[phase] ~= true or not combat.isRanged(weapon) then
        aim.ccSinceMs = nil
        return nil
    end
    local d = Near.data
    local reach = Near.shoveReach(combat)
    if (distance == nil or distance >= reach) and now < (tonumber(aim.ccScanAtMs) or 0) then return nil end
    aim.ccScanAtMs = now + d.contactScanMs
    local row = Near.nearest(combat.footZombies(shell, reach))
    if row == nil then
        aim.ccSinceMs = nil
        return nil
    end
    local since = tonumber(aim.ccSinceMs)
    if since == nil or now < since then Near.cm.contacts = Near.cm.contacts + 1 end
    local data = combat.dataOf(shell)
    local shotAt = data ~= nil and tonumber(data.ProjectALifeLastShotAtMs) or nil
    if since == nil or now < since or (shotAt ~= nil and shotAt > since)
            or (type(action) == "table" and action.rangedShove == true) then
        aim.ccSinceMs = now
        since = now
    end
    if now < (tonumber(aim.ccRetryAtMs) or 0) then return nil end
    local open = Near.shoveOpen(combat, actor, shell, row.body, row.distance, now)
    local chained = aim.ccStepAtMs ~= nil and now - aim.ccStepAtMs <= d.contactChainMs
    local wait = d.contactNoShotMs
    if not open then wait = d.contactNoShoveMs end
    if chained then wait = 0 end
    local held = now - since
    if held < wait then return nil end
    local plan
    if open then
        local discipline = ProjectALife.GunDiscipline
        if discipline ~= nil and type(discipline.contactShove) == "function" then
            plan = discipline.contactShove(combat, actor, shell, weapon, aim, row.body, row.distance, now)
        end
        if plan ~= nil then
            Near.cm.shoves = Near.cm.shoves + 1
            aim.ccSinceMs = nil
            return plan
        end
    end
    plan = Near.contactStep(combat, actor, shell, target, aim, row, now)
    if plan ~= nil then
        if chained then
            Near.cm.chained = Near.cm.chained + 1
        elseif open or held >= d.contactNoShotMs then
            Near.cm.capped = Near.cm.capped + 1
        else
            Near.cm.noShove = Near.cm.noShove + 1
        end
    end
    return plan
end

-- a walking fall_back leg keeps going while a zombie is inside shove reach (no windup cancel)
function Near.keepLeg(combat, shell, target, weapon, tactic, distance)
    if tactic ~= "fall_back" or not Near.contactOn() or combat == nil or weapon == nil or not combat.isRanged(weapon) then
        return false
    end
    if combat.pathRequests[shell] == nil and not combat.pathLive(shell) then return false end
    local reach = Near.shoveReach(combat)
    if not (distance ~= nil and distance < reach and Near.zombieKind(target)) and #combat.footZombies(shell, reach) == 0 then
        return false
    end
    Near.cm.legKept = Near.cm.legKept + 1
    return true
end

-- melee back step with the target in contact: at least meleeContactLeg tiles away, else the body keeps its tile
function Near.meleeLeg(shell, target, point, gap)
    if type(point) ~= "table" or not Near.contactOn() then return point end
    local d = Near.data
    if gap == nil or gap >= d.meleeContactTiles then return point end
    local combat = ProjectALife.Combat
    if combat == nil then return point end
    local sx, sy, sz = combat.xyzOf(shell)
    local tx, ty = combat.xyOf(target)
    if sx == nil or tx == nil then return point end
    local px, py = point.x - sx, point.y - sy
    local leg = math.sqrt(px * px + py * py)
    if leg >= d.meleeContactLeg then return point end
    local dx, dy = sx - tx, sy - ty
    if leg > 0.01 then
        if px * dx + py * dy <= 0 then return point end
        dx, dy = px / leg, py / leg
    else
        local length = math.sqrt(dx * dx + dy * dy)
        if length < 0.05 then return point end
        dx, dy = dx / length, dy / length
    end
    local far = Near.clearStep(combat, sx, sy, sz, dx, dy, d.meleeContactLeg)
    if far == nil then return point end
    local fx, fy = far.x - sx, far.y - sy
    if fx * fx + fy * fy <= leg * leg then return point end
    if type(combat.footOccupied) == "function" and combat.footOccupied(shell, target, far.x, far.y, sz) then return point end
    Near.cm.meleeLeg = Near.cm.meleeLeg + 1
    return far
end

-- EdgeStuck hold: turn to the target before the early return
function Near.holdFace(shell, target, distance)
    if not Near.faceOn() then return false end
    local combat = ProjectALife.Combat
    if combat == nil or target == nil or distance == nil then return false end
    local reach = Near.data.holdFaceTiles
    if combat.targetIsGunman(target) then reach = tonumber(combat.settings.readyGuardRangeVersusGun) or 1.6 end
    if distance > reach then return false end
    combat.faceTarget(shell, target)
    Near.cm.holdFaced = Near.cm.holdFaced + 1
    return true
end

function Near.chasing(shell, row, before)
    local body = row.body
    if body ~= nil and type(body.getTarget) == "function" and body:getTarget() == shell then return true end
    if (tonumber(row.facing) or 0) >= Near.data.recoverFacing then return true end
    return before ~= nil and before - row.distance >= Near.data.recoverClosing
end

-- zombies within recoverScanTiles, memo per shell for recoverScanMs; closing = nearer than at the base scan,
-- which is kept up to recoverMemoMs old
function Near.recoverScan(shell, now)
    local combat = ProjectALife.Combat
    if combat == nil or shell == nil then return nil end
    local d = Near.data
    local memo = Near.watch[shell]
    if memo ~= nil and now >= memo.atMs and now - memo.atMs < d.recoverScanMs then return memo end
    local base, baseAt, seen = nil, nil, nil
    if memo ~= nil and now >= memo.atMs and now - memo.atMs <= d.recoverMemoMs then
        seen = memo.seen
        if memo.baseAtMs ~= nil and now >= memo.baseAtMs and now - memo.baseAtMs <= d.recoverMemoMs then
            base, baseAt = memo.base, memo.baseAtMs
        else
            base, baseAt = memo.gaps, memo.atMs
        end
    end
    local list = combat.footZombies(shell, d.recoverScanTiles)
    local gaps, nearest, chaser = {}, nil, nil
    for index = 1, #list do
        local row = list[index]
        local before = nil
        if base ~= nil then before = base[row.body] end
        gaps[row.body] = row.distance
        if nearest == nil or row.distance < nearest.distance then nearest = row end
        if row.distance <= d.recoverChaseTiles and Near.chasing(shell, row, before)
                and (chaser == nil or row.distance < chaser.distance) then chaser = row end
    end
    if base == nil then
        base, baseAt = gaps, now
    else
        for body, gap in pairs(gaps) do
            if base[body] == nil then base[body] = gap end
        end
    end
    memo = { atMs = now, gaps = gaps, base = base, baseAtMs = baseAt, nearest = nearest, chaser = chaser,
        seen = seen or {} }
    Near.watch[shell] = memo
    return memo
end

-- true once per body and kind while the scan memo lives (QA counters)
function Near.firstSeen(memo, kind, body)
    local seen = memo.seen[kind]
    if seen == nil then
        seen = setmetatable({}, { __mode = "k" })
        memo.seen[kind] = seen
    end
    if seen[body] == true then return false end
    seen[body] = true
    return true
end

-- recovering NPC: a zombie within recoverChaseTiles that targets, faces or closes on it
function Near.recoverChaser(shell, state, now)
    if type(state) ~= "table" or state.kind ~= "recovering" or not Near.faceOn() then return nil end
    local memo = Near.recoverScan(shell, now)
    if memo == nil or memo.chaser == nil then return nil end
    if Near.firstSeen(memo, "chaser", memo.chaser.body) then Near.cm.chasers = Near.cm.chasers + 1 end
    return memo.chaser.body
end

-- recovering NPC turns to the nearest zombie of the scan, else to the one it fled
function Near.recoverFace(shell, state, now)
    if type(state) ~= "table" or state.kind ~= "recovering" or not Near.faceOn() then return false end
    local combat = ProjectALife.Combat
    local memo = Near.recoverScan(shell, now)
    if combat == nil or memo == nil then return false end
    local body = nil
    if memo.nearest ~= nil then body = memo.nearest.body end
    local fled = state.threat
    if body == nil and Near.zombieKind(fled) and not (type(fled.isDead) == "function" and fled:isDead() == true) then
        body = fled
    end
    if body == nil then return false end
    combat.faceSmooth(shell, body)
    if Near.firstSeen(memo, "faced", body) then Near.cm.faced = Near.cm.faced + 1 end
    return true
end

-- investigate walk: a chaser within recoverChaseTiles becomes the passive scan threat,
-- unless the disengage lease covers it (outside shove reach)
function Near.investigateChaser(actor, shell, state, now)
    if type(state) ~= "table" or state.kind ~= "movement" or state.intent ~= "investigate" or not Near.faceOn() then
        return nil, nil
    end
    local memo = Near.recoverScan(shell, now)
    if memo == nil or memo.chaser == nil then return nil, nil end
    local chaser = memo.chaser
    local survival = ProjectALife.Survival
    if survival ~= nil and type(survival.avoidsTarget) == "function"
            and survival.avoidsTarget(actor, chaser.body, now, chaser.distance < Near.shoveReach(ProjectALife.Combat)) then
        return nil, nil
    end
    if Near.firstSeen(memo, "investigate", chaser.body) then Near.cm.investigate = Near.cm.investigate + 1 end
    if type(actor) == "table" then Near.note(actor.uid, "chaser", now) end
    return chaser.body, "zombie"
end

function Near.contactLine()
    local m = Near.cm
    return "contact escape=" .. tostring(Near.contactOn()) .. " face=" .. tostring(Near.faceOn())
        .. " contacts=" .. m.contacts .. " steps=" .. m.steps .. " crowd=" .. m.crowd .. " shoves=" .. m.shoves
        .. " noShove=" .. m.noShove .. " capped=" .. m.capped .. " chained=" .. m.chained .. " noPoint=" .. m.noPoint
        .. " refused=" .. m.refused .. " legKept=" .. m.legKept .. " meleeLeg=" .. m.meleeLeg .. " holdFaced=" .. m.holdFaced
        .. " recoverFaced=" .. m.faced .. " chasers=" .. m.chasers .. " investigate=" .. m.investigate
end

return Near
