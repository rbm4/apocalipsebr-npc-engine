require "ProjectALife/Combat/ALifeCombatCore"
require "ProjectALife/Combat/ALifeSuppression"
require "ProjectALife/Combat/ALifePushPlan"
require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Combat = ProjectALife.Combat

Combat.discipline = {
    selfDefence = 3,
    hitGraceMs = 4000,
    ambushSpring = 7,
    ambushCapMs = 20000,
    ambushGapMs = 5000,
    underFire = 25,
    threatOutTiles = 20,
}
Combat.disciplineMetrics = { stack = 0, ambush = 0, pinned = 0, released = 0, shots = 0, held = 0, pushSteps = 0, tactical = 0,
    retreatSteps = 0, retreatShots = 0 }
ProjectALife.CombatDiscipline = { metrics = Combat.disciplineMetrics }

function Combat.stackHeld(shell, now)
    local data = Combat.dataOf(shell)
    if data == nil then return false end
    now = tonumber(now) or Combat.nowMs()
    local untilMs = tonumber(data.ProjectALifeStackUntilMs)
    if untilMs == nil or now >= untilMs or data.ProjectALifeStackX == nil then return false end
    local goAt = tonumber(data.ProjectALifeStackGoAtMs)
    return goAt == nil or now < goAt
end

function Combat.disciplineDistance(shell, target)
    local sx, sy = Combat.xyOf(shell)
    local tx, ty = Combat.xyOf(target)
    if sx == nil or tx == nil then return nil end
    return math.sqrt((sx - tx) ^ 2 + (sy - ty) ^ 2)
end

function Combat.doorstackFixOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled("doorstack_fix") == true
end

function Combat.targetOutsideBuilding(shell, target)
    local data = Combat.dataOf(shell)
    if data == nil then return false end
    local gap = Combat.disciplineDistance(shell, target)
    if gap == nil or gap > Combat.discipline.threatOutTiles then return false end
    local tx, ty = Combat.xyOf(target)
    local tz = 0
    local targetBuilding, doorBuilding
    pcall(function()
        tz = target:getZ()
        local square = getCell():getGridSquare(math.floor(tx), math.floor(ty), math.floor(tz))
        targetBuilding = square ~= nil and square:getBuilding() or nil
    end)
    if targetBuilding == nil then return true end
    local fx, fy = tonumber(data.ProjectALifeStackFaceX), tonumber(data.ProjectALifeStackFaceY)
    if fx == nil or fy == nil then return false end
    pcall(function()
        local square = getCell():getGridSquare(math.floor(fx), math.floor(fy), math.floor(tonumber(data.ProjectALifeStackZ) or 0))
        doorBuilding = square ~= nil and square:getBuilding() or nil
    end)
    return doorBuilding ~= nil and doorBuilding ~= targetBuilding
end

function Combat.disciplineHold(actor, shell, target, now)
    if shell == nil or target == nil then return nil end
    if Combat.kindOf(target) == "zombie" then return nil end
    local data = Combat.dataOf(shell)
    if data == nil then return nil end
    now = tonumber(now) or Combat.nowMs()
    local s = Combat.discipline
    local hitAt = tonumber(data.ProjectALifeLastHitAtMs)
    if hitAt ~= nil and now - hitAt <= s.hitGraceMs then return nil end
    local distance = Combat.disciplineDistance(shell, target)
    if distance == nil or distance <= s.selfDefence then return nil end
    if Combat.stackHeld(shell, now)
            and not (Combat.doorstackFixOn() and Combat.targetOutsideBuilding(shell, target)) then
        Combat.disciplineMetrics.stack = Combat.disciplineMetrics.stack + 1
        if ProjectALife.SquadSignal ~= nil then ProjectALife.SquadSignal.send(shell, "cease", nil) end
        return "stack"
    end
    if data.ProjectALifeConduct == "ambusher" and distance > s.ambushSpring
            and now < (tonumber(data.ProjectALifeHoldFireUntilMs) or 0) then
        local since = tonumber(data.ProjectALifeAmbushHoldSinceMs)
        local seen = tonumber(data.ProjectALifeAmbushHoldSeenMs)
        if since == nil or now < since or (seen ~= nil and now - seen > s.ambushGapMs) then
            since = now
            data.ProjectALifeAmbushHoldSinceMs = now
        end
        data.ProjectALifeAmbushHoldSeenMs = now
        if now - since < s.ambushCapMs then
            Combat.disciplineMetrics.ambush = Combat.disciplineMetrics.ambush + 1
            if ProjectALife.SquadSignal ~= nil then ProjectALife.SquadSignal.send(shell, "cease", nil) end
            return "ambush"
        end
        Combat.disciplineMetrics.released = Combat.disciplineMetrics.released + 1
        return nil
    end
    local suppression = ProjectALife.Suppression
    if suppression ~= nil and type(suppression.holdsFire) == "function"
            and suppression.holdsFire(shell, distance, now) then
        Combat.disciplineMetrics.pinned = Combat.disciplineMetrics.pinned + 1
        if ProjectALife.SquadSignal ~= nil then ProjectALife.SquadSignal.send(shell, "cease", nil) end
        return "pinned"
    end
    return nil
end

function Combat.underFire(shell, now)
    local suppression = ProjectALife.Suppression
    if suppression == nil or type(suppression.level) ~= "function" then return false end
    return suppression.level(shell, now) >= Combat.discipline.underFire
end

function Combat.pinnedDown(shell, now)
    local suppression = ProjectALife.Suppression
    return suppression ~= nil and type(suppression.pinned) == "function" and suppression.pinned(shell, now) == true
end

function Combat.suppressionAimScale(shell)
    local suppression = ProjectALife.Suppression
    if suppression == nil or type(suppression.aimScale) ~= "function" then return 1 end
    return suppression.aimScale(shell, Combat.nowMs())
end

function Combat.suppressionSettleMs(shell)
    local suppression = ProjectALife.Suppression
    if suppression == nil or type(suppression.settleMs) ~= "function" then return 0 end
    return suppression.settleMs(shell, Combat.nowMs())
end

function Combat.noteSuppressingShot(actor, shell, target, weapon, hit)
    local suppression = ProjectALife.Suppression
    if suppression == nil or type(suppression.noteNpcShot) ~= "function" then return 0 end
    return suppression.noteNpcShot(actor, shell, target, weapon, hit, Combat.nowMs())
end

Combat.moveFire = { cadenceMs = 650, aimScale = 0.72, reachShare = 0.85, lowAmmoShare = 0.34, kiteHoldMs = 4000,
    stuckMs = 3500, stuckStep = 0.5, stuckGap = 1.0 }
Combat.moveFireMetrics = Combat.disciplineMetrics

function Combat.fireAimScale(shell)
    local scale = Combat.suppressionAimScale(shell)
    local data = Combat.dataOf(shell)
    if data ~= nil and data.ProjectALifeMovingShot == true then scale = scale * Combat.moveFire.aimScale end
    return scale
end

function Combat.fireOnMove(actor, shell, target, weapon, aim, now, distance)
    if weapon == nil or target == nil or type(aim) ~= "table" or not Combat.isRanged(weapon) then return false end
    local data = Combat.dataOf(shell)
    if data == nil or data.ProjectALifeAimWalk ~= true then return false end
    local jamming = ProjectALife.WeaponJamming
    if jamming ~= nil and type(jamming.isJammed) == "function" and jamming.isJammed(weapon) == true then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.active) == "table" and traversal.active[shell] ~= nil then return false end
    now = tonumber(now) or Combat.nowMs()
    if now < (tonumber(aim.moveShotAtMs) or 0) then return false end
    if Combat.currentAmmo(weapon) <= 0 then return false end
    if type(shell.isRunning) == "function" and shell:isRunning() == true then return false end
    distance = tonumber(distance) or Combat.disciplineDistance(shell, target)
    if distance == nil or distance > Combat.engagementReach(weapon, shell, target) * Combat.moveFire.reachShare then
        return false
    end
    if Combat.strikeHeld(actor, shell, target, now) then
        Combat.moveFireMetrics.held = Combat.moveFireMetrics.held + 1
        return false
    end
    if not Combat.muzzleOnTarget(shell, target) or not Combat.clearAttackLine(shell, target, weapon) then return false end
    local weapons = ProjectALife.Weapons
    local interval = weapons ~= nil and type(weapons.fireIntervalMs) == "function" and tonumber(weapons.fireIntervalMs(weapon)) or 0
    aim.moveShotAtMs = now + math.max(Combat.moveFire.cadenceMs, interval or 0)
    local before = Combat.metrics.shots or 0
    data.ProjectALifeMovingShot = true
    pcall(Combat.resolveAttack, actor, shell, target, false, "Shot")
    data.ProjectALifeMovingShot = nil
    if (Combat.metrics.shots or 0) > before then
        aim.hasFired = true
        Combat.moveFireMetrics.shots = Combat.moveFireMetrics.shots + 1
        local gunner = ProjectALife.ModuleGunner
        if gunner ~= nil and type(gunner.noteShot) == "function" then
            pcall(gunner.noteShot, data, now, Combat.moveFire.cadenceMs)
        end
        return true
    end
    return false
end

Combat.retreatFire = { minGap = 3.5, stopGap = 2.5 }

function Combat.faceSmooth(shell, target)
    local fence = ProjectALife.AIFence
    local x, y = Combat.xyOf(target)
    if fence ~= nil and type(fence.faceAimPoint) == "function" and x ~= nil then
        local coreLab = ProjectALife.Experiments
        if coreLab ~= nil and coreLab.enabled("core_face_smooth_fallback") == true then
            local ok, faced = pcall(fence.faceAimPoint, shell, x, y, Combat.nowMs())
            if ok and faced == true then return true end
            if type(fence.traverseLocked) == "function" then
                local read, locked = pcall(fence.traverseLocked, shell)
                if read and locked == true then return false end
            end
        elseif pcall(fence.faceAimPoint, shell, x, y, Combat.nowMs()) then
            return true
        end
    end
    if type(shell.faceThisObject) == "function" then pcall(shell.faceThisObject, shell, target) end
    return false
end

function Combat.retreatStep(actor, shell, target, weapon, aim, now, distance, point)
    local s = Combat.retreatFire
    distance = tonumber(distance)
    if weapon == nil or target == nil or point == nil or distance == nil or type(aim) ~= "table"
            or not Combat.isRanged(weapon) or Combat.currentAmmo(weapon) <= 0 or Combat.limping(shell) == true then
        aim.retreatBacking = nil
        return false
    end
    if distance < (aim.retreatBacking == true and s.stopGap or s.minGap) then
        aim.retreatBacking = nil
        return false
    end
    aim.retreatBacking = true
    Combat.moveFireMetrics.retreatSteps = Combat.moveFireMetrics.retreatSteps + 1
    Combat.setAimWalk(shell, true, "retreat_fire")
    Combat.faceTarget(shell, target)
    Combat.pathToward(shell, point, "walk", false)
    if Combat.fireOnMove(actor, shell, target, weapon, aim, now, distance) then
        Combat.moveFireMetrics.retreatShots = Combat.moveFireMetrics.retreatShots + 1
    end
    return true
end

function Combat.pushSlot(actor, shell, target, now)
    local push = ProjectALife.PushPlan
    if push == nil or type(push.slotFor) ~= "function" then return nil end
    if Combat.stackHeld(shell, now) then return nil end
    local ok, slot = pcall(push.slotFor, actor, shell, target, now)
    return ok and slot or nil
end

function Combat.pushActive(actor)
    local push = ProjectALife.PushPlan
    return push ~= nil and type(push.active) == "function" and push.active(actor) == true
end

function Combat.pushStuck(actor, shell, aim, now, point)
    local x, y = Combat.xyOf(shell)
    if x == nil or tonumber(point.x) == nil then return false end
    local s = Combat.moveFire
    local gap = math.sqrt((x - point.x) ^ 2 + (y - point.y) ^ 2)
    local lastX, lastY = tonumber(aim.pushPosX), tonumber(aim.pushPosY)
    if lastX == nil or math.sqrt((x - lastX) ^ 2 + (y - lastY) ^ 2) >= s.stuckStep then
        aim.pushPosX, aim.pushPosY, aim.pushPosAtMs = x, y, now
        return false
    end
    if gap <= s.stuckGap or now - (tonumber(aim.pushPosAtMs) or now) < s.stuckMs then return false end
    aim.pushPosX, aim.pushPosY, aim.pushPosAtMs = nil, nil, nil
    local push = ProjectALife.PushPlan
    if push ~= nil and type(push.release) == "function" then push.release(actor, "stuck") end
    return true
end

function Combat.pushStep(actor, shell, target, weapon, aim, now, distance, slot)
    Combat.moveFireMetrics.pushSteps = Combat.moveFireMetrics.pushSteps + 1
    if ProjectALife.SquadSignal ~= nil then ProjectALife.SquadSignal.advance(shell) end
    Combat.setAimWalk(shell, true, "push")
    aim.nextKiteAtMs = math.max(tonumber(aim.nextKiteAtMs) or 0, now + Combat.moveFire.kiteHoldMs)
    Combat.setPhase(shell, "approach", "push", distance)
    if slot.hold == true or slot.point == nil then
        aim.pushPosX, aim.pushPosY, aim.pushPosAtMs = nil, nil, nil
        Combat.cancelPath(shell)
        Combat.pathRequests[shell] = nil
        Combat.faceTarget(shell, target)
        return true
    end
    if Combat.pushStuck(actor, shell, aim, now, slot.point) then return true end
    Combat.pathToward(shell, slot.point, "walk", false)
    if not Combat.fireOnMove(actor, shell, target, weapon, aim, now, distance)
            and not Combat.clearAttackLine(shell, target, weapon) then
        local push = ProjectALife.PushPlan
        if push ~= nil and type(push.coverFireFor) == "function" then push.coverFireFor(actor, shell, target, now) end
    end
    return true
end

function Combat.lowAmmo(shell, weapon)
    if weapon == nil or not Combat.isRanged(weapon) or type(weapon.getMaxAmmo) ~= "function" then return false end
    local capacity = tonumber(weapon:getMaxAmmo()) or 0
    local current = Combat.currentAmmo(weapon)
    if capacity <= 1 or current <= 0 or current > capacity * Combat.moveFire.lowAmmoShare then return false end
    local magazines = ProjectALife.MagazineState
    return magazines ~= nil and type(magazines.canReload) == "function" and magazines.canReload(shell, weapon) == true
end

function Combat.squadFree(actor, now)
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    if memory == nil then return true end
    if memory.walkWith ~= nil or memory.stance == "walkWith" then return false end
    local ordered = memory.orderedTo
    if type(ordered) == "table" and (tonumber(now) or Combat.nowMs()) < (tonumber(ordered.untilMs) or 0) then return false end
    return true
end

function Combat.proposeStackFromFire(actor, shell, target, now)
    local breach = ProjectALife.ModuleBreach
    if breach == nil or type(breach.proposeFromFire) ~= "function" then return false end
    local ok, proposed = pcall(breach.proposeFromFire, actor, shell, target, now)
    return ok and proposed == true
end

Combat.faceGate = { maxAlignMs = 600, minReach = 0.35 }

function Combat.faceBeforeSwing()
    return ProjectALife.FeatureGate.flag("Combat_FaceBeforeSwing", true)
end

function Combat.swingAngleDegrees()
    return ProjectALife.FeatureGate.number("Combat_SwingAngleDegrees", 35, 10, 90)
end

function Combat.facingErrorDegrees(shell, target)
    if shell == nil or target == nil or shell.getForwardDirection == nil then return nil end
    local sx, sy = Combat.xyOf(shell)
    local tx, ty = Combat.xyOf(target)
    if sx == nil or tx == nil then return nil end
    local forward = shell:getForwardDirection()
    if forward == nil then return nil end
    local fx, fy = forward:getX(), forward:getY()
    local dx, dy = tx - sx, ty - sy
    local reach, facing = math.sqrt(dx * dx + dy * dy), math.sqrt(fx * fx + fy * fy)
    if reach < Combat.faceGate.minReach or facing < 0.01 then return nil end
    local cosine = (fx * dx + fy * dy) / (reach * facing)
    if cosine > 1 then cosine = 1 elseif cosine < -1 then cosine = -1 end
    return math.deg(math.acos(cosine))
end

function Combat.faceNote(shell, target, kind, degrees, waitedMs, limit)
    local zfight = ProjectALife.ZFight
    if zfight ~= nil then pcall(zfight.noteGate, shell, target, kind, degrees, waitedMs, limit) end
end

function Combat.faceHold(shell, target, aim, now)
    if type(aim) ~= "table" or not Combat.faceBeforeSwing() then return false end
    local degrees = Combat.facingErrorDegrees(shell, target)
    if aim.alignTarget ~= target or (aim.alignLastMs ~= nil and now - aim.alignLastMs > 1000) then
        aim.alignTarget, aim.alignSinceMs = target, nil
    end
    aim.alignLastMs = now
    if degrees == nil then
        aim.alignSinceMs = nil
        return false
    end
    local limit = Combat.swingAngleDegrees()
    local metrics = Combat.metrics
    if degrees <= limit then
        if aim.alignSinceMs ~= nil then
            metrics.faceAligned = (metrics.faceAligned or 0) + 1
            Combat.faceNote(shell, target, "aligned", degrees, now - aim.alignSinceMs, limit)
            aim.alignSinceMs = nil
        end
        return false
    end
    if aim.alignSinceMs == nil then aim.alignSinceMs = now end
    local waited = now - aim.alignSinceMs
    local flow = ProjectALife.CombatFlow
    local limitMs = Combat.faceGate.maxAlignMs
    if flow ~= nil then limitMs = flow.faceLimitMs(shell, target, limitMs) end
    if waited >= limitMs then
        aim.alignSinceMs = nil
        metrics.faceTimeouts = (metrics.faceTimeouts or 0) + 1
        Combat.faceNote(shell, target, "timeout", degrees, waited, limit)
        return false
    end
    if waited == 0 then
        metrics.faceHolds = (metrics.faceHolds or 0) + 1
        Combat.faceNote(shell, target, "held", degrees, waited, limit)
    end
    Combat.faceSmooth(shell, target)
    if flow ~= nil then flow.faceSnap(shell, target, waited) end
    return true
end

function Combat.faceMelee(shell, target, weapon)
    Combat.faceTarget(shell, target)
    if weapon ~= nil and not Combat.isRanged(weapon) and Combat.faceBeforeSwing() then
        Combat.faceSmooth(shell, target)
    end
end

function Combat.zfightNoise(shell, verdict)
    local zfight = ProjectALife.ZFight
    if zfight ~= nil then pcall(zfight.noteNoise, shell, verdict) end
end

function Combat.zfightSwing(actor, shell, target, shove, hit)
    local zfight = ProjectALife.ZFight
    if zfight == nil or not zfight.active() or Combat.kindOf(target) ~= "zombie" then return end
    local mode = "swing"
    if shove == true then
        mode = "shove"
    elseif Combat.targetIsDown(target) then
        mode = "floor"
    end
    pcall(zfight.noteSwing, actor, shell, target, mode, hit, Combat.facingErrorDegrees(shell, target), Combat.nowMs())
end

return Combat
