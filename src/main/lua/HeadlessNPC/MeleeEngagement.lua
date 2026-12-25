local Engagement = require "ProjectALife/Decisions/ALifeEngagementPolicy"
require "ProjectALife/Combat/ALifeCombat"
local Combat = ProjectALife.Combat

local STRIKE_RANGE = 1
local IMMEDIATE_RANGE = 2
local ENGAGE_RANGE = 6
local PRESSURE_RANGE = 8
local TIMEOUT_MS = 12000
local RETRY_MS = 4000

return function(port, shell)
    local encounter, retryAt, sequence, staggerHeld = nil, 0, 0, false
    local melee = {}

    function melee.stop(ms)
        if encounter == nil then return end
        if encounter.route ~= nil then port.cancelRoute(encounter.route) end
        if encounter.equip then port.cancelEquip() end
        encounter, retryAt = nil, ms + RETRY_MS
    end

    function melee.withdrawing(ms) return ms < retryAt end

    function melee.tick(ms, sample, canApproach)
        if sample.staggered then
            melee.stop(ms)
            if not staggerHeld and port.routeBusy() then port.stopMovement() end
            staggerHeld = true
            return "melee_staggered"
        end
        staggerHeld = false
        local target, distance, crowd = nil, nil, 0
        local retained, retainedDistance
        for _, seen in ipairs(sample.contacts) do
            if seen.zombie and seen.visible ~= false and seen.z == sample.z then
                local d = math.sqrt((seen.x - sample.x)^2 + (seen.y - sample.y)^2)
                if d <= PRESSURE_RANGE and not seen.staggered then crowd = crowd + 1 end
                local eligible = seen.kind == "SERVER_ZOMBIE" or seen.kind == "CLIENT_ZOMBIE"
                if encounter ~= nil and seen.identity == encounter.target and eligible
                        and d <= ENGAGE_RANGE then
                    retained, retainedDistance = seen, d
                end
                if eligible and d <= ENGAGE_RANGE and (target == nil
                        or (target.staggered == true and seen.staggered ~= true)
                        or ((target.staggered == true) == (seen.staggered == true) and d < distance)) then
                    target, distance = seen, d
                end
            end
        end
        local urgent = distance ~= nil and distance <= STRIKE_RANGE
            and (retainedDistance == nil or retainedDistance > STRIKE_RANGE or retained.staggered == true)
        if retained ~= nil and target ~= retained and (not urgent or not Combat.retargetRoom(encounter, urgent)) then
            target, distance = retained, retainedDistance
        end
        local closeSwitch = target ~= nil and canApproach and distance <= IMMEDIATE_RANGE and target.targetingActor
        if target == nil or (sample.firearmEquipmentConfirmed and not closeSwitch) or ms < retryAt
                or (not canApproach and distance > STRIKE_RANGE) then
            melee.stop(ms)
            return nil
        end
        local verdict = Engagement.evaluate({
            targetKind="zombie",
            immediateDanger=distance <= IMMEDIATE_RANGE,
            targetAttacking=target.targetingActor,
            exhausted=sample.endurance < .25,
            wounded=sample.health < .65 or (sample.bleedingParts or 0) > 0,
            outnumbered=crowd > 1,
            canEscape=true,
        })
        if (verdict ~= "defend" and verdict ~= "commit")
                or (port.sight ~= nil and port.sight(sample.x, sample.y, sample.z, target.x, target.y, target.z) ~= "clear")
                or (encounter ~= nil and ms >= encounter.deadline) then
            melee.stop(ms)
            return nil
        end
        if encounter == nil or encounter.target ~= target.identity then
            if encounter ~= nil then
                if not Combat.retargetRoom(encounter, urgent) then return "melee_ready" end
                if encounter.equip then port.cancelEquip() end
                if port.retarget ~= nil then port.retarget(encounter.target, target.identity) end
            end
            sequence = sequence + 1
            encounter = {target=target.identity, deadline=ms + TIMEOUT_MS}
            if port.routeBusy() then port.stopMovement() end
        end

        local targetBody = {
            getX=function() return target.x end,
            getY=function() return target.y end,
            getZ=function() return target.z end,
        }
        if not target.staggered then encounter.footed = nil end
        local route = encounter.route
        if route ~= nil then
            if route.status == "running" then
                if encounter.backstep then return "melee_footwork" end
                if distance <= STRIKE_RANGE or (target.x - encounter.x)^2 + (target.y - encounter.y)^2 >= 1 then
                    port.cancelRoute(route)
                    encounter.route = nil
                    return "melee_ready"
                end
                return "melee_approach"
            end
            encounter.route, encounter.backstep = nil, nil
            if route.status ~= "complete" then melee.stop(ms); return nil end
        end
        if port.routeBusy() then return "melee_ready" end
        if port.shove ~= nil and distance <= .85 and not target.staggered and target.targetingActor
                and Combat.canShove(targetBody) and (not sample.meleeEquipped or distance < .6)
                and (encounter.shoveAt == nil or ms - encounter.shoveAt >= 1250)
                and port.shove(target.identity) then
            encounter.shoveAt = ms
            return "melee_shove"
        end
        if encounter.shoveAt ~= nil and ms - encounter.shoveAt < 650 and not target.staggered then
            return "melee_ready"
        end

        if not sample.meleeEquipped then
            if port.equip == nil then melee.stop(ms); return nil end
            encounter.equip = true
            local result = port.equip("melee_equip", sample.x, sample.y, sample.z, sequence)
            if result == "failed" then melee.stop(ms); return nil end
            return "melee_equip"
        end
        if encounter.equip then
            port.cancelEquip()
            encounter.equip = nil
        end

        if canApproach and target.staggered and distance <= STRIKE_RANGE and not encounter.footed
                and port.approachClear ~= nil then
            encounter.footed = true
            local step = Combat.backStepPoint(shell, targetBody, 1, port.approachClear)
            if step ~= nil then
                encounter.route = port.route(step)
                if encounter.route ~= nil then
                    encounter.backstep = true
                    return "melee_footwork"
                end
            end
        end
        if distance <= STRIKE_RANGE then
            if port.strike(target.identity) then
                encounter.refusedAt = nil
                return "melee_strike"
            end
            encounter.refusedAt = encounter.refusedAt or ms
            if ms - encounter.refusedAt >= 750 then melee.stop(ms); return nil end
            return "melee_ready"
        end

        encounter.refusedAt = nil
        if port.approachClear ~= nil then
            local goal = Combat.meleeApproachTile(shell, targetBody, port.approachClear)
            if goal ~= nil then
                encounter.route = port.route(goal)
                if encounter.route == nil then melee.stop(ms); return nil end
                encounter.x, encounter.y = target.x, target.y
                return "melee_approach"
            end
        end
        -- Let a pursuing zombie close the last step when no adjacent tile is usable.
        if target.targetingActor then return "melee_ready" end
        melee.stop(ms)
        return nil
    end

    return melee
end
