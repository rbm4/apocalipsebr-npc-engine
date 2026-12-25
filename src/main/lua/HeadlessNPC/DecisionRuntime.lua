-- The actual upstream scheduler runs on a single admitted actor. Physical operations
-- cross the companion actuator boundary; this facade represents observed player state.
require "ProjectALife/Companions/ALifeCompanionNeeds"
local Needs = ProjectALife.CompanionNeeds
local Decisions = require "ProjectALife/Decisions/ALifeDecisionLoop"
local Leader = ProjectALife.ModuleLeader
require "ProjectALife/Senses/ALifeStealth"
local Stealth = ProjectALife.Stealth
local FireManeuver = require "ProjectALife/Behaviours/ALifeFireManeuver"
local FloorSeek = require "ProjectALife/Combat/ALifeFloorSeek"
local Scavenging = require "HeadlessNPC/Scavenging"
local WorldClues = require "HeadlessNPC/WorldClues"
local MeleeEngagement = require "HeadlessNPC/MeleeEngagement"
local Registry = ProjectALife.ActorRegistry
local Watchdog = ProjectALife.Watchdog
local Ledger = ProjectALife.ActionLedger
local Profiles = ProjectALife.BehaviorProfiles

local function finiteNumber(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The isolated host can roam, retreat and request nearby server-owned melee.
-- Other combat, scavenging and group doctrines require additional authority ports.
local roamOverlays = {}
for id, enabled in pairs(Profiles.get("patrol").overlays) do roamOverlays[id] = enabled end
roamOverlays.patrolAnchor = nil
assert(Profiles.register({id="roam", label="Roam", summary="Roams near its home and retreats from threats.",
    mode="roam", roamWhenIdle=true, overlays=roamOverlays}))

return function(uid, x, y, z, callbacks, worldHours, month, nights, hour, companionId)
    local social
    local currentNearbyWorld
    local routine, routineResult, routineSequence = nil, nil, 0
    local configuredHaven, supplyTrip
    local observation = {x = x, y = y, z = z, health = 1, endurance = 1, now = 0,
        worldHours = worldHours or 0, month = month, nights = nights or 0, hour = hour or 0, alive = true}
    local threat, contacts = nil, {}
    local currentObservation, observationAgeMs
    local needWish, firearmPending, firearmRefreshBlock
    local firearmAimTarget, firearmBlocked
    local firearmWaitingForSample = false
    local firearmNextFireAtMs = 0
    local selfCareWasActive = false
    local function tickSelfCare(wish, safe)
        return callbacks.selfCare ~= nil and callbacks.selfCare(wish, safe) == true
    end
    local followName, leaderIdentity
    local nextFollowRetarget = 0
    local leader = {
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        getDirectionAngleRadians = function(self) return self.direction end,
        isDead = function(self) return not self.visible end,
    }
    local data, variables = {ProjectALifeUID = uid, ProjectALifeMaximumHealth = 1}, {}
    local function firearmItem(item, weapon)
        if item == nil then return nil end
        local wrapper = {
            getID = function() return item.id end,
            getFullType = function() return item.fullType end,
            getCurrentAmmoCount = function() return item.currentAmmo end,
            getMaxAmmo = function() return item.maxAmmo end,
            IsWeapon = function() return weapon end,
        }
        if weapon then
            wrapper.getMagazineType = function() return item.magazineType end
            wrapper.isContainsClip = function() return item.containsClip end
            wrapper.isRoundChambered = function() return item.roundChambered end
            wrapper.haveChamber = function() return item.hasChamber end
        end
        return wrapper
    end
    local function primaryFirearm()
        if currentObservation == nil or currentObservation.firearmEquipmentConfirmed ~= true
            or callbacks.nativePrimaryHandWeapon == nil then return nil end
        return firearmItem(callbacks.nativePrimaryHandWeapon(), true)
    end
    local shell = {
        getX = function() return observation.x end,
        getY = function() return observation.y end,
        getZ = function() return observation.z end,
        getPrimaryHandItem = primaryFirearm,
        getInventory = function()
            local weapon = primaryFirearm()
            if weapon == nil then return nil end
            local magazine = callbacks.nativeReloadMagazine ~= nil
                and firearmItem(callbacks.nativeReloadMagazine(), false) or nil
            local items = {}
            items.size = function() return magazine == nil and 1 or 2 end
            items.get = function(_, index)
                if index == 0 then return weapon end
                if index == 1 then return magazine end
                return nil
            end
            return {getItems = function() return items end}
        end,
        getForwardDirection = function()
            local direction = currentObservation and currentObservation.direction
            if direction == nil then return {getX = function() return 0 end, getY = function() return 0 end} end
            return {getX = function() return math.cos(direction) end, getY = function() return math.sin(direction) end}
        end,
        setTargetAndCurrentDirection = function(_, dx, dy)
            return currentObservation ~= nil and currentObservation.direction ~= nil
                and callbacks.face ~= nil and callbacks.face(dx, dy) == true
        end,
        getHealth = function() return observation.health end,
        isDead = function() return not observation.alive end,
        isOnFloor = function() return currentObservation ~= nil and currentObservation.onFloor == true end,
        isKnockedDown = function() return false end,
        isProne = function() return false end,
        isCrawling = function() return false end,
        getActionStateName = function() return currentObservation and currentObservation.gait or "idle" end,
        isSneaking = function() return currentObservation ~= nil and currentObservation.gait == "sneak" end,
        hasModData = function() return true end,
        getModData = function() return data end,
        getVariableString = function(_, key) return tostring(variables[key] or "") end,
        getVariableBoolean = function(_, key) return variables[key] == true end,
        setVariable = function(_, key, value) variables[key] = value end,
        getCurrentSquare = function() return nil end,
        getSquare = function() return nil end,
        getBuilding = function() return nil end,
    }
    local function now() return observation.now end
    -- Native geometry is owned by Java; upstream optional cell queries see an unavailable cell.
    getCell = function() return nil end
    getTimestampMs = now
    local clock = {getWorldAgeHours = function() return observation.worldHours end,
        getMonth = function() return observation.month end,
        getNightsSurvived = function() return observation.nights end,
        getTimeOfDay = function() return observation.hour end}
    getGameTime = function() return clock end
    local sequence = 0
    local activeSneakAction
    local function begin(actor, _, target, options)
        if type(target) ~= "table" then return nil, "no_target" end
        options = options or {}
        local pace = options.pace or "walk"
        local quietWalk = pace == "walk" and Stealth.stanceActive(data)
        if quietWalk then pace = "sneak" end
        local start = options.exact and callbacks.startExact or callbacks.start
        local accepted = start(target.x, target.y, target.z, pace)
        if not accepted then return nil, "headless_route_rejected" end
        sequence = sequence + 1
        local id = "headless_move:" .. sequence
        local action, reason = Ledger.begin({
            operationId = id, uid = actor.uid, generation = actor.generation,
            fingerprint = id, kind = "movement", startedAtMs = now(),
            deadlineAtMs = now() + (options.timeoutMs or 20000), maximumRecoveries = 0,
            isComplete = function()
                local status = callbacks.status()
                if status == "failed" then Ledger.fail(id, "headless_route_failed") end
                return status == "complete"
            end,
            cancel = callbacks.cancel,
            recover = function() return false end,
        })
        if action == nil then callbacks.cancel()
        else
            action.target = target
            activeSneakAction = quietWalk and action or nil
            if callbacks.setPace ~= nil then
                action.setPace = function(self, nextPace)
                    if self.status ~= "running" or not callbacks.setPace(nextPace) then return false end
                    if activeSneakAction == self then activeSneakAction = nil end
                    return true
                end
            end
        end
        return action, reason
    end
    Registry.configure({nowMs = now})
    local record = assert(Registry.create({uid = uid, operationId = "headless:" .. uid,
        fingerprint = uid, profileId = "headless", factionId = "companions", worldPosition = {x=x,y=y,z=z},
        memory = {companionId = companionId, personName = uid,
            behaviorProfile = "patrol", home = {x=x,y=y,z=z}, patrolRadius = 8}}))
    record = assert(Registry.beginSpawn(uid, record.revision))
    record = assert(Registry.activate(uid, record.revision, record.generation))
    data.ProjectALifeGeneration = record.generation
    assert(Watchdog.configure({nowMs = now, getActor = Registry.read,
        shellAlive = function() return observation.alive end,
        shellIdentity = function() return uid, record.generation end,
        recoverShell = function() return false end, detachShell = callbacks.cancel}))
    assert(Watchdog.bind(uid, record.generation, shell))
    Decisions.configure({nowMs = now, canAttack = false,
        activityHaven = function(actor)
            if routine == nil or actor.memory.activitySeq ~= routine.seq or currentObservation == nil
                or not currentObservation.complete or currentObservation.z ~= routine.anchor.z then return nil end
            return {remote=true, depot=routine.anchor}
        end,
        activityOutdoor = callbacks.outdoor,
        retreatPace = function(subject, contact, canSprint)
            if not canSprint then return "walk" end
            local dx, dy = contact:getX() - subject:getX(), contact:getY() - subject:getY()
            return dx * dx + dy * dy <= 16 and "sprint" or "run"
        end,
        immediateThreat = function(_, candidate, kind)
            return kind == "zombie" and candidate ~= nil and candidate.visible == true
        end,
        movement = {nowMs = now, begin = begin, cancelPath = callbacks.cancel},
        programs = {roamRadius = 20, roamLegTiles = 9, roamLegSpreadTiles = 4, roamTetherTiles = 16,
            loadedAt = callbacks.loadedAt},
        perception = {findThreat = function()
            if currentObservation == nil or threat == nil or not threat.visible then return nil end
            local dx, dy = threat.x - observation.x, threat.y - observation.y
            return threat, math.sqrt(dx * dx + dy * dy), "zombie"
        end, visible = function(_, candidate) return currentObservation ~= nil and candidate.visible == true end,
            players = function() return {} end},
        combat = {footZombies = function(_, radius)
            local list = {}
            for _, contact in pairs(contacts) do
                local dx, dy = observation.x - contact.x, observation.y - contact.y
                local distance = math.sqrt(dx * dx + dy * dy)
                if contact.visible and distance <= radius then
                    local facing = contact.direction ~= nil and distance > 0.01
                        and (math.cos(contact.direction) * dx + math.sin(contact.direction) * dy) / distance or 0
                    list[#list + 1] = {x=contact.x, y=contact.y, distance=distance, facing=facing, body=contact}
                end
            end
            return list
        end},
        survival = {retreat = true, retreatTarget = function(subject, contact, distance)
            if type(callbacks.tacticalRoute) == "function" and type(callbacks.tacticalSight) == "function" then
                local cover = FireManeuver.find(subject, contact, {
                    mode = "retreat",
                    distance = distance,
                    route = function(_, from, point)
                        if type(from) ~= "table" or type(point) ~= "table"
                            or not finiteNumber(from.x) or not finiteNumber(from.y) or not finiteNumber(from.z)
                            or not finiteNumber(point.x) or not finiteNumber(point.y) or not finiteNumber(point.z)
                            or math.abs(from.z - point.z) >= 0.4 then return false end
                        return callbacks.tacticalRoute(from.x, from.y, from.z,
                            point.x, point.y, point.z) == true
                    end,
                    ray = function(budget, x, y, z, targetX, targetY, targetZ)
                        if type(budget) ~= "table" or not finiteNumber(budget.left) or budget.left <= 0 then
                            return nil
                        end
                        budget.left = budget.left - 1
                        local sight = callbacks.tacticalSight(x, y, z, targetX, targetY, targetZ)
                        if sight == "blocked" or sight == "clear" then return sight end
                        return nil
                    end,
                })
                if type(cover) == "table" and finiteNumber(cover.x) and finiteNumber(cover.y)
                    and finiteNumber(cover.z) and math.abs(cover.z - subject:getZ()) < 0.4 then
                    return cover
                end
            end
            local goal = ProjectALife.Survival.directRetreatTarget(subject, contact, distance)
            if goal == nil or callbacks.retreatTarget == nil then return goal end
            return callbacks.retreatTarget(goal.x, goal.y, contact:getX(), contact:getY())
        end},
        endurance = {read = function() return observation.endurance end},
        players = function() return {} end,
    })
    -- These modules request capabilities whose authoritative ports are not connected yet.
    for _, id in ipairs({"healing", "medic", "scavenge", "search", "fortify", "gunner"}) do
        ProjectALife.ModuleRegistry.setEnabled(id, false)
    end
    local function applyContacts(sample)
        for _, contact in pairs(contacts) do contact.visible = false end
        local nextContacts = {}
        threat = nil
        for _, seen in ipairs(sample.contacts) do
            if seen.zombie then
                local contact = contacts[seen.identity]
                if contact == nil then
                    contact = {id = seen.id, data = {}}
                    function contact:getX() return self.x end
                    function contact:getY() return self.y end
                    function contact:getZ() return self.z end
                    function contact:isDead() return not self.visible end
                    function contact:getModData() return self.data end
                    function contact:getOnlineID() return self.id end
                    function contact:isZombie() return true end
                    function contact:getTarget() return self.targetingActor and shell or nil end
                end
                contact.x, contact.y, contact.z, contact.visible = seen.x, seen.y, seen.z, true
                contact.direction, contact.targetingActor = seen.direction, seen.targetingActor
                nextContacts[seen.identity] = contact
                if threat == nil then threat = contact end
            end
        end
        contacts = nextContacts
    end

    local function setOrder(kind, anchor, untilMs, player, source, slot)
        return Decisions.setOrder(uid, record.generation,
            {kind=kind, anchor=anchor, untilMs=untilMs, player=player, quiet=true,
                formationSlot=slot, source=source})
    end

    local function hasDirectOrder()
        local order = Decisions.orders[uid]
        return order ~= nil and order.source ~= "leader"
    end

    local function refreshFollow(sample, team)
        local order = Decisions.orders[uid]
        local automatic = team ~= nil and followName == nil and (order == nil or order.source == "leader")
        if followName == nil and not automatic then return end
        if automatic and (firearmPending ~= nil or selfCareWasActive) then return end
        local state = Decisions.states[uid]
        if state ~= nil and state.kind == "retreat" then return end
        local seen, formationSlot, source
        if automatic then
            local kind
            if sample == nil then
                kind = "hold"
            else
                kind, seen = Leader.connectionOrder(shell, team, order ~= nil and order.kind == "hold")
            end
            if kind == nil then
                Decisions.clearLeaderOrder(uid, record.generation)
                return
            end
            source = "leader"
            formationSlot = seen ~= nil and team.slot or nil
        elseif sample ~= nil then
            for _, contact in ipairs(sample.contacts) do
                if not contact.zombie and contact.playerKey == followName and contact.z == observation.z then
                    seen = contact
                    break
                end
            end
        end
        if seen == nil then
            if leader.visible or (automatic and order == nil) then
                if not setOrder("hold", {x=observation.x,y=observation.y,z=observation.z}, nil, nil, source) then
                    return
                end
                leader.visible, leaderIdentity = false, nil
            end
            return
        end
        leader.x, leader.y, leader.z, leader.direction, leader.visible = seen.x, seen.y, seen.z, seen.direction, true
        local changed = leaderIdentity ~= seen.identity or order == nil or order.kind ~= "follow"
        if not changed and state ~= nil and state.intent == "follow" and now() >= nextFollowRetarget then
            local goal = Decisions.followTarget(shell, seen, formationSlot)
            local previous = state.action and state.action.target
            changed = previous ~= nil and (goal.close == true
                or goal.z ~= previous.z or (goal.x - previous.x)^2 + (goal.y - previous.y)^2 >= 2.25)
        end
        if changed and setOrder("follow", nil, nil, leader, source, formationSlot) then
            leaderIdentity = seen.identity
            nextFollowRetarget = now() + 500
        end
    end
    local function cancelFirearmAttempt(attempt)
        if firearmPending ~= attempt then return false end
        firearmPending = nil
        firearmRefreshBlock = attempt.kind ~= "equip" and {lease = attempt.lease, sample = currentObservation} or nil
        firearmWaitingForSample = false
        firearmAimTarget = nil
        if type(callbacks.cancelFirearm) == "function" then
            pcall(callbacks.cancelFirearm, attempt.id, attempt.lease)
        end
        return true
    end
    local function retirePendingFirearm(reason)
        local attempt = firearmPending
        if attempt == nil then return false end
        cancelFirearmAttempt(attempt)
        local action = Ledger.get(attempt.id)
        local actorKey = uid .. ":" .. tostring(attempt.generation)
        if action ~= nil and action.status == "running" and Ledger.activeByActor[actorKey] == attempt.id then
            Ledger.cancelActor(uid, attempt.generation, reason)
        end
        return true
    end
    local function bodyUnavailable(sample)
        return sample == nil or not sample.alive or sample.asleep or sample.onFloor
    end
    local movementPort = {
        route = function(goal) return begin(record, shell, goal, {exact=true, timeoutMs=12000}) end,
        routeBusy = function()
            return callbacks.status() == "running" or Ledger.activeByActor[uid .. ":" .. record.generation] ~= nil
        end,
        cancelRoute = function(action)
            if action.status == "running" then Ledger.cancelActor(uid, record.generation, "scavenge_interrupted") end
        end,
    }
    local melee = MeleeEngagement({
        strike=callbacks.melee,
        shove=callbacks.shove,
        retarget=callbacks.meleeRetarget,
        equip=callbacks.outdoor,
        cancelEquip=callbacks.cancelOutdoor or function() end,
        sight=callbacks.tacticalSight,
        approachClear=callbacks.tacticalRoute,
        route=movementPort.route,
        routeBusy=movementPort.routeBusy,
        cancelRoute=movementPort.cancelRoute,
        stopMovement=function()
            Ledger.cancelActor(uid, record.generation, "melee_engagement")
            Decisions.states[uid] = nil
            if callbacks.status() == "running" then callbacks.cancel() end
        end,
    }, shell)
    local worldClues = WorldClues(movementPort, record, shell)
    local scavenger
    local descent, descentFloor, descentAt, descentObservedBy

    local function stopDescent()
        if descent ~= nil then movementPort.cancelRoute(descent) end
        descent, descentObservedBy = nil, nil
    end

    local function exploreDownstairs(ms, sample)
        if descent ~= nil then
            if descent.status == "running" then return true end
            if descent.status == "complete" then
                if sample.z == descent.target.z then
                    local current = Registry.peek(uid)
                    Registry.updateTransient(uid, current.revision, function(actor)
                        actor.memory.home = {x=sample.x, y=sample.y, z=sample.z}
                        actor.memory.travelLeg = nil
                    end, true)
                else
                    descentObservedBy = descentObservedBy or ms + 1500
                    if ms < descentObservedBy then return true end
                end
            end
            descent, descentObservedBy = nil, nil
        end
        if callbacks.downstairsLandings == nil or sample.z <= 0 or sample.z ~= math.floor(sample.z) then return false end
        if descentFloor ~= sample.z then
            descentFloor, descentAt = sample.z, ms + 8000
        end
        if ms < descentAt or movementPort.routeBusy() then return false end
        descentAt = ms + 30000
        local candidates = callbacks.downstairsLandings()
        for _ = 1, math.min(4, #candidates) do
            local goal = FloorSeek.closestPoint(candidates, sample.x, sample.y)
            descent = begin(record, shell, goal, {exact=true, timeoutMs=25000})
            if descent ~= nil then return true end
            for index, point in ipairs(candidates) do
                if point == goal then
                    table.remove(candidates, index)
                    break
                end
            end
        end
        return false
    end

    local function setRoutine(id, anchor, result, automatic)
        local fresh = Registry.peek(uid)
        routineSequence = routineSequence + 1
        local seq = routineSequence
        if not Registry.updateTransient(uid, fresh.revision, function(actor)
            actor.memory.activityId = id
            actor.memory.activitySeq = id ~= nil and seq or nil
            actor.memory.activityEvent = nil
            actor.memory.havenVisit = nil
        end, true) then return false end
        if callbacks.cancelOutdoor ~= nil then callbacks.cancelOutdoor() end
        routine = id ~= nil and {id=id, anchor=anchor, seq=seq, automatic=automatic} or nil
        routineResult = result
        return true
    end

    local CarBrain = require "ProjectALife/Driving/ALifeCarBrain"

    local function pauseRoutine()
        if routine ~= nil and (routine.id == "fish" or routine.id == "hunt" or routine.id == "fortify"
                or CarBrain.detachedOperation(routine.id)) then
            setRoutine(nil, nil, "interrupted")
        end
        local state = Decisions.states[uid]
        if state == nil or state.module ~= "activity" then return end
        if state.action ~= nil and state.action.status == "running" then
            Ledger.cancelActor(uid, record.generation, "headless_routine_interrupted")
        end
        Decisions.states[uid] = nil
    end
    local function selectSupplyRoutine(sample, needs, need, ready)
        if routine ~= nil and not routine.automatic then return end
        if configuredHaven == nil or sample.z ~= configuredHaven.z then return end
        if not ready or Decisions.orders[uid] ~= nil then
            if routine ~= nil then pauseRoutine() end
            return
        end
        if need == "eat" or need == "drink" then supplyTrip = true end
        if not supplyTrip or needs == nil then return end

        local supplied = needs.hunger < Needs.NEEDS.eatAt and needs.thirst < Needs.NEEDS.drinkAt
        if not supplied or need ~= nil then
            if routine ~= nil then
                pauseRoutine()
                setRoutine(nil, nil, "resupply_needed")
            end
        elseif routine == nil then
            Decisions.clearDirectOrder(uid, record.generation)
            setRoutine("return_base", configuredHaven, nil, true)
        end
    end

    if callbacks.startExact and callbacks.scavengeNeed and callbacks.requestContainer
        and callbacks.containerResult and callbacks.cancelContainer then
        scavenger = Scavenging({
            request = callbacks.requestContainer,
            result = callbacks.containerResult,
            cancelRequest = callbacks.cancelContainer,
            route = movementPort.route,
            routeBusy = movementPort.routeBusy,
            cancelRoute = movementPort.cancelRoute,
        })
    end
    local function liveFreshSample(sample, ageMs)
        return sample ~= nil and sample.alive == true and sample.asleep == false
            and sample.onFloor == false and sample.z == z
            and finiteNumber(sample.x) and finiteNumber(sample.y)
            and finiteNumber(ageMs) and ageMs >= 0 and ageMs < 1250
    end
    local function firearmRefreshRequired(lease, primary)
        local blocked = firearmRefreshBlock
        if blocked == nil then return false end
        if blocked.lease ~= lease then
            firearmRefreshBlock = nil
            firearmWaitingForSample = false
            firearmAimTarget, firearmBlocked = nil, nil
            firearmNextFireAtMs = 0
            return false
        end
        local sample = currentObservation
        if sample ~= nil and sample ~= blocked.sample and sample.generation == lease
                and sample.firearmEquipmentConfirmed == true and primary ~= nil
                and (blocked.equipId == nil or primary:getID() == blocked.equipId) then
            firearmRefreshBlock = nil
            firearmWaitingForSample = false
            return false
        end
        return true
    end
    local function firearmTargetCoordinates(sample, identity)
        if type(identity) ~= "string" or type(sample.contacts) ~= "table" then return nil, nil end
        for _, contact in ipairs(sample.contacts) do
            if contact.identity == identity and contact.kind == "SERVER_ZOMBIE" then
                return contact.x, contact.y
            end
        end
        return nil, nil
    end
    local function beginFirearm(kind, weaponId, targetId)
        if firearmPending ~= nil then return nil, "firearm_pending" end
        if type(callbacks.submitFirearm) ~= "function" then return nil, "transport_unavailable" end
        local sample = currentObservation
        if sample == nil or sample.alive ~= true or sample.asleep ~= false
            or sample.onFloor ~= false or sample.z ~= z then
            return nil, "body_unavailable"
        end
        local lease = sample.generation
        if type(lease) ~= "string" or lease == "" then return nil, "lease_unavailable" end
        if kind ~= "aim" and kind ~= "fire" and kind ~= "reload" and kind ~= "equip" then
            return nil, "kind_invalid"
        end
        if type(weaponId) ~= "number" or weaponId <= 0 or weaponId >= math.huge
            or weaponId ~= math.floor(weaponId) then
            return nil, "weapon_id_invalid"
        end
        local primary = shell:getPrimaryHandItem()
        if firearmRefreshRequired(lease, primary) then return nil, "refresh_required" end
        if type(callbacks.status) == "function" and callbacks.status() == "running" then
            return nil, "movement_running"
        end
        local actorKey = uid .. ":" .. tostring(record.generation)
        if Ledger.activeByActor[actorKey] ~= nil then return nil, "action_active" end
        if kind == "equip" then
            if sample.equipWeaponId ~= weaponId or targetId ~= nil then return nil, "equip_candidate_changed" end
        elseif primary == nil or type(primary.getID) ~= "function" or primary:getID() ~= weaponId then
            return nil, "primary_weapon_mismatch"
        end
        sequence = sequence + 1
        local id = "headless_firearm:" .. sequence
        local startedAtMs = now()
        local targetX, targetY = firearmTargetCoordinates(sample, targetId)
        local attempt = {
            id = id,
            lease = lease,
            generation = record.generation,
            kind = kind,
            weaponId = weaponId,
            targetIdentity = type(targetId) == "string" and targetId or nil,
            actorTileX = finiteNumber(sample.x) and math.floor(sample.x) or nil,
            actorTileY = finiteNumber(sample.y) and math.floor(sample.y) or nil,
            targetTileX = finiteNumber(targetX) and math.floor(targetX) or nil,
            targetTileY = finiteNumber(targetY) and math.floor(targetY) or nil,
        }
        local action, reason = Ledger.begin({
            operationId = id,
            uid = uid,
            generation = record.generation,
            fingerprint = id,
            kind = kind,
            startedAtMs = startedAtMs,
            deadlineAtMs = startedAtMs + (kind == "reload" and 5000 or 3000),
            maximumRecoveries = 0,
            isComplete = function() return false end,
            recover = function() return false end,
            cancel = function() cancelFirearmAttempt(attempt) end,
        })
        if action == nil then return nil, reason end
        firearmPending = attempt
        local ok, queued = pcall(callbacks.submitFirearm, id, lease, kind, weaponId, targetId)
        if not ok then
            cancelFirearmAttempt(attempt)
            Ledger.cancelActor(uid, record.generation, "local_submit_failed")
            return nil, "local_submit_failed"
        end
        if queued ~= true then
            if firearmPending == attempt then firearmPending = nil end
            Ledger.fail(id, "local_queue_rejected")
            return nil, "local_queue_rejected"
        end
        return id, "queued"
    end
    local function resolveFirearm(id, lease, outcome, detail)
        local attempt = firearmPending
        if attempt == nil or attempt.id ~= id or attempt.lease ~= lease
            or outcome ~= "rejected" and outcome ~= "resolved" then
            return false
        end
        local action = Ledger.get(id)
        local actorKey = uid .. ":" .. tostring(record.generation)
        if action == nil or action.status ~= "running" or Ledger.activeByActor[actorKey] ~= id then
            return false
        end
        firearmPending = nil
        firearmRefreshBlock = {lease = attempt.lease, sample = currentObservation}
        local settled
        if outcome == "rejected" then
            firearmWaitingForSample = false
            firearmAimTarget = nil
            if attempt.kind == "equip" then
                firearmRefreshBlock = nil
                firearmNextFireAtMs = now() + 1500
            end
            if (attempt.kind == "aim" or attempt.kind == "fire")
                and attempt.targetIdentity ~= nil and attempt.actorTileX ~= nil
                and attempt.actorTileY ~= nil and attempt.targetTileX ~= nil
                and attempt.targetTileY ~= nil then
                firearmBlocked = {
                    targetIdentity = attempt.targetIdentity,
                    actorTileX = attempt.actorTileX,
                    actorTileY = attempt.actorTileY,
                    targetTileX = attempt.targetTileX,
                    targetTileY = attempt.targetTileY,
                }
            end
            settled = Ledger.fail(id, detail or "server_rejected")
        else
            firearmWaitingForSample = true
            if attempt.kind == "equip" then
                firearmRefreshBlock.equipId = attempt.weaponId
                firearmRefreshBlock.deadline = now() + 3000
                firearmAimTarget = nil
            elseif attempt.kind == "aim" and attempt.targetIdentity ~= nil then
                firearmAimTarget = attempt.targetIdentity
            elseif attempt.kind == "fire" and detail == "empty" then
                firearmAimTarget = nil
            elseif attempt.kind == "fire" and (detail == "hit" or detail == "miss") then
                firearmNextFireAtMs = now() + 750
            end
            settled = Ledger.complete(id, detail or "server_resolved")
        end
        return settled == true
    end
    local function nearestFirearmTarget(sample)
        if type(sample.contacts) ~= "table" then return nil, nil end
        local nearest, nearestDistance
        for _, seen in ipairs(sample.contacts) do
            if seen.kind == "SERVER_ZOMBIE" and seen.zombie == true and seen.visible ~= false
                and type(seen.identity) == "string" and seen.identity ~= ""
                and seen.z == sample.z and finiteNumber(seen.x) and finiteNumber(seen.y) then
                local dx, dy = seen.x - sample.x, seen.y - sample.y
                local distance = math.sqrt(dx * dx + dy * dy)
                if finiteNumber(distance) and distance <= 8
                    and (nearestDistance == nil or distance < nearestDistance) then
                    nearest, nearestDistance = seen, distance
                end
            end
        end
        return nearest, nearestDistance
    end
    local function firearmAligned(sample, target, distance)
        if not finiteNumber(sample.direction) or distance <= 0 then return false end
        local dx, dy = target.x - sample.x, target.y - sample.y
        local dot = math.cos(sample.direction) * dx / distance
            + math.sin(sample.direction) * dy / distance
        return finiteNumber(dot) and dot >= 0.95
    end
    local function magazineForReload(weapon)
        if type(shell.getInventory) ~= "function" then return nil end
        local inventory = shell:getInventory()
        if inventory == nil or type(inventory.getItems) ~= "function" then return nil end
        local items = inventory:getItems()
        if items == nil or type(items.size) ~= "function" or items:size() < 2
            or type(items.get) ~= "function" then return nil end
        local magazine = items:get(1)
        if magazine == nil or type(magazine.IsWeapon) ~= "function"
            or magazine:IsWeapon() == true or type(magazine.getID) ~= "function"
            or type(magazine.getFullType) ~= "function"
            or type(magazine.getCurrentAmmoCount) ~= "function"
            or magazine:getID() == weapon:getID()
            or magazine:getFullType() ~= weapon:getMagazineType()
            or not finiteNumber(magazine:getCurrentAmmoCount())
            or magazine:getCurrentAmmoCount() <= 0 then
            return nil
        end
        return magazine
    end
    local function firearmWaitForObservation(sample, ageMs)
        local refresh = firearmRefreshBlock
        if not firearmWaitingForSample and (refresh == nil or refresh.equipId == nil) then return false end
        if refresh == nil then
            firearmWaitingForSample = false
            return false
        end
        if sample.generation ~= refresh.lease then
            firearmWaitingForSample = false
            firearmRefreshBlock = nil
            firearmAimTarget, firearmBlocked = nil, nil
            firearmNextFireAtMs = 0
            return false
        end
        if refresh.equipId ~= nil then
            if now() >= refresh.deadline then
                firearmWaitingForSample = false
                firearmRefreshBlock = nil
                return false
            end
            return not liveFreshSample(sample, ageMs) or firearmRefreshRequired(refresh.lease, shell:getPrimaryHandItem())
        end
        if sample ~= refresh.sample and liveFreshSample(sample, ageMs) then
            firearmWaitingForSample = false
            return false
        end
        return true
    end
    local function firearmPolicy(sample, ageMs)
        if hasDirectOrder() then
            firearmAimTarget = nil
            firearmWaitingForSample = false
            return false, false
        end
        if not finiteNumber(sample.x) or not finiteNumber(sample.y) then
            firearmAimTarget = nil
            return false, false
        end
        local target, distance = nearestFirearmTarget(sample)
        if firearmAimTarget ~= nil and (target == nil or target.identity ~= firearmAimTarget) then
            firearmAimTarget = nil
        end
        local blocked = firearmBlocked
        if blocked ~= nil and (target == nil or target.identity ~= blocked.targetIdentity
            or math.floor(sample.x) ~= blocked.actorTileX or math.floor(sample.y) ~= blocked.actorTileY
            or math.floor(target.x) ~= blocked.targetTileX or math.floor(target.y) ~= blocked.targetTileY) then
            firearmBlocked = nil
            blocked = nil
        end
        if firearmWaitForObservation(sample, ageMs) then return false, true end
        if type(callbacks.submitFirearm) ~= "function" or not liveFreshSample(sample, ageMs)
            or sample.complete ~= true
            or type(callbacks.status) ~= "function" or callbacks.status() == "running"
            or firearmPending ~= nil then
            return false, false
        end
        local primary = shell:getPrimaryHandItem()
        if primary == nil and target ~= nil and distance > 2 and not target.targetingActor
            and observation.health >= 0.65 and observation.endurance >= 0.25
            and sample.equipWeaponId ~= nil and now() >= firearmNextFireAtMs then
            return beginFirearm("equip", sample.equipWeaponId) ~= nil, false
        end
        if sample.firearmEquipmentConfirmed ~= true then return false, false end
        if primary == nil or type(primary.IsWeapon) ~= "function" or primary:IsWeapon() ~= true
            or type(primary.getID) ~= "function" or type(primary.getMagazineType) ~= "function"
            or type(primary.isContainsClip) ~= "function" or type(primary.isRoundChambered) ~= "function"
            or type(primary.getCurrentAmmoCount) ~= "function" or type(primary.haveChamber) ~= "function" then
            firearmAimTarget = nil
            return false, false
        end
        local lease = sample.generation
        if type(lease) ~= "string" or lease == "" then return false, false end
        if firearmRefreshRequired(lease, primary) then
            return false, firearmWaitingForSample
        end
        if target == nil then
            firearmAimTarget = nil
            return false, false
        end
        if blocked ~= nil then return false, false end
        if distance <= 2 then
            firearmAimTarget = nil
            return false, false
        end
        local weaponId = primary:getID()
        if not finiteNumber(weaponId) or weaponId <= 0 or weaponId ~= math.floor(weaponId) then
            firearmAimTarget = nil
            return false, false
        end
        local chambered = primary:isRoundChambered() == true
        if not chambered and primary:haveChamber() == true and primary:getCurrentAmmoCount() == 0 then
            local magazine = magazineForReload(primary)
            if magazine ~= nil then
                local id = beginFirearm("reload", weaponId)
                return id ~= nil, false
            end
            firearmAimTarget = nil
            return false, false
        end
        if not chambered then
            firearmAimTarget = nil
            return false, false
        end
        if firearmAimTarget == target.identity and not firearmAligned(sample, target, distance) then
            firearmAimTarget = nil
        end
        if firearmAimTarget == target.identity then
            if now() < firearmNextFireAtMs then return false, true end
            local id = beginFirearm("fire", weaponId, target.identity)
            return id ~= nil, false
        end
        local id = beginFirearm("aim", weaponId, target.identity)
        return id ~= nil, false
    end
    return {
        talk = function(sample, username)
            if social == nil then
                social = require("HeadlessNPC/Social")(uid, companionId, callbacks, shell, function()
                    return {daysSurvived=observation.nights, hour=observation.hour,
                        year=1993 + math.floor(observation.nights / 365), month=(observation.month or 6) + 1, day=1}
                end)
            end
            return social.propose(sample, username)
        end,
        dialogueResult = function(accepted) return social ~= nil and social.confirm(accepted) end,
        beginFirearm = beginFirearm,
        resolveFirearm = resolveFirearm,
        tick = function(ms, sample, ageMs, worldHours, month, nights, hour, needs, nearbyWorld, team)
            currentNearbyWorld = not bodyUnavailable(sample) and nearbyWorld or nil
            needWish = nil
            observation.now = ms
            observation.worldHours = worldHours or observation.worldHours
            observation.month = month or observation.month
            observation.nights = nights or observation.nights
            observation.hour = hour or observation.hour
            local previous = currentObservation
            currentObservation, observationAgeMs = sample, ageMs
            if sample ~= nil and finiteNumber(sample.z) and sample.z == math.floor(sample.z) then
                z = sample.z
            end
            local attempt = firearmPending
            if attempt ~= nil then
                if sample ~= nil and sample.generation ~= attempt.lease then
                    retirePendingFirearm("headless_lease_changed")
                elseif bodyUnavailable(sample) then
                    retirePendingFirearm(sample == nil and "headless_observation_missing"
                        or "headless_body_unavailable")
                end
            end
            Ledger.tick(1)
            if activeSneakAction ~= nil then
                if activeSneakAction.status ~= "running" then
                    activeSneakAction = nil
                elseif not Stealth.stanceActive(data) and callbacks.setPace ~= nil then
                    if activeSneakAction:setPace("walk") then activeSneakAction = nil end
                end
            end
            local pendingAction = firearmPending ~= nil and Ledger.get(firearmPending.id) or nil
            if firearmPending ~= nil and (pendingAction == nil or pendingAction.status ~= "running") then
                cancelFirearmAttempt(firearmPending)
            end
            data.ProjectALifeSneakActive = sample ~= nil and sample.gait == "sneak" or nil
            if sample == nil then
                melee.stop(ms)
                stopDescent()
                pauseRoutine()
                if scavenger then scavenger.cancel() end
                worldClues.stop()
                firearmAimTarget, firearmBlocked = nil, nil
                firearmWaitingForSample = false
                refreshFollow(nil, team)
                selfCareWasActive = tickSelfCare(nil, false) == true
                return nil
            end
            observation.x, observation.y, observation.z = sample.x, sample.y, sample.z
            observation.health, observation.endurance, observation.alive = sample.health, sample.endurance, sample.alive
            if bodyUnavailable(sample) then
                melee.stop(ms)
                stopDescent()
                pauseRoutine()
                if scavenger then scavenger.cancel() end
                worldClues.stop()
                firearmAimTarget, firearmBlocked = nil, nil
                firearmRefreshBlock = nil
                firearmWaitingForSample = false
                firearmNextFireAtMs = 0
                selfCareWasActive = tickSelfCare(nil, false) == true
                Ledger.cancelActor(uid, record.generation, "headless_body_unavailable")
                -- The watchdog rejects action handlers for dead shells, so the
                -- host must also stop any route that survived ledger cancellation.
                if callbacks.status() == "running" then callbacks.cancel() end
                return nil
            end
            needWish = Needs.needWish(needs)
            worldClues.observe(currentNearbyWorld)
            if sample ~= previous then applyContacts(sample) end
            if routine ~= nil then
                local event = Registry.peek(uid).memory.activityEvent
                if event ~= nil and event.seq == routine.seq then
                    if routine.automatic and routine.id == "return_base" and event.kind == "done" then
                        pauseRoutine()
                        setRoutine("haven_idle", configuredHaven, event.kind, true)
                    else
                        if routine.automatic then supplyTrip = nil end
                        setRoutine(nil, nil, event.kind)
                    end
                elseif not sample.complete or (threat ~= nil and routine.id ~= "vehicle_exit") or sample.z ~= routine.anchor.z then
                    pauseRoutine()
                end
            end
            if callbacks.vehicleSeated ~= nil and callbacks.vehicleSeated() then
                melee.stop(ms)
                if routine ~= nil and CarBrain.detachedOperation(routine.id) and sample.complete then
                    local result = CarBrain.detached(callbacks.outdoor, routine.id, routine.anchor, routine.seq, true)
                    if result ~= "running" then setRoutine(nil, nil, result) end
                end
                return {kind="idle", intent="vehicle_seated"}
            end
            local latestTarget, targetDistance = nearestFirearmTarget(sample)
            if firearmPending ~= nil and firearmPending.kind == "reload"
                and (not sample.complete or latestTarget == nil or targetDistance <= 2) then
                retirePendingFirearm("headless_reload_interrupted")
            end
            if firearmAimTarget ~= nil
                and (latestTarget == nil or latestTarget.identity ~= firearmAimTarget) then
                firearmAimTarget = nil
            end
            refreshFollow(sample, team)
            if hasDirectOrder() then
                firearmAimTarget = nil
                firearmWaitingForSample = false
            end
            local selfCareSafe = sample.complete and threat == nil
            local selfCareActive = false
            if firearmPending == nil then
                selfCareActive = tickSelfCare(needWish, selfCareSafe)
                selfCareWasActive = selfCareActive == true
            elseif selfCareWasActive then
                selfCareWasActive = tickSelfCare(nil, false) == true
            end
            local waitingForEquip = firearmRefreshBlock ~= nil and firearmRefreshBlock.equipId ~= nil
                and firearmWaitForObservation(sample, ageMs)
            if not waitingForEquip and firearmPending == nil and not selfCareActive and callbacks.melee ~= nil
                    and sample.complete and liveFreshSample(sample, ageMs) then
                local intent = melee.tick(ms, sample, Decisions.orders[uid] == nil)
                if intent ~= nil then
                    stopDescent()
                    worldClues.stop()
                    if scavenger then scavenger.cancel() end
                    return {kind="combat", intent=intent, module="melee"}
                end
            else
                melee.stop(ms)
            end
            local firearmPolicyWait = waitingForEquip
            if not waitingForEquip and firearmPending == nil and not selfCareActive and not melee.withdrawing(ms) then
                local _, waiting = firearmPolicy(sample, ageMs)
                firearmPolicyWait = waiting == true
            end
            local skipDecisionTick = firearmPending ~= nil or firearmPolicyWait
                or (selfCareActive and selfCareSafe)
            local need
            if not skipDecisionTick and selfCareSafe and Decisions.orders[uid] == nil and scavenger
                    and (routine == nil or routine.automatic) then
                need = callbacks.scavengeNeed(needWish)
            end
            selectSupplyRoutine(sample, needs, need, selfCareSafe and not skipDecisionTick)
            local canExplore = routine == nil and need == nil and not skipDecisionTick
                and selfCareSafe and Decisions.orders[uid] == nil
            if not canExplore then
                stopDescent()
                worldClues.stop()
            end
            if scavenger then
                local scavenging = scavenger.tick(ms, sample, currentNearbyWorld, need)
                if scavenging and supplyTrip and (need == "eat" or need == "drink") then
                    return {kind="movement", intent="scavenge_supplies"}
                end
                skipDecisionTick = scavenging or skipDecisionTick
            end
            if canExplore and not skipDecisionTick then
                if exploreDownstairs(ms, sample) then return {kind="movement", intent="explore_downstairs"} end
                skipDecisionTick = worldClues.tick(ms, sample, currentNearbyWorld)
            end
            if not skipDecisionTick then
                local order = Decisions.orders[uid]
                if not sample.complete and threat == nil and followName == nil
                    and (order == nil or order.source ~= "leader") then
                    return nil
                end
                Decisions.tick(1)
            end
            if ProjectALife.ModuleRegistry.lastError ~= nil then error(ProjectALife.ModuleRegistry.lastError) end
            return Decisions.states[uid]
        end,
        observed = function() return currentObservation, observationAgeMs end,
        worldObserved = function() return currentNearbyWorld end,
        requestContainer = callbacks.requestContainer,
        containerResult = callbacks.containerResult,
        close = function()
            melee.stop(now())
            worldClues.stop()
            if scavenger then scavenger.cancel() end
            currentNearbyWorld = nil
            retirePendingFirearm("headless_close")
            firearmAimTarget, firearmBlocked = nil, nil
            firearmRefreshBlock = nil
            firearmWaitingForSample = false
            firearmNextFireAtMs = 0
            Ledger.cancelActor(uid, record.generation, "headless_close")
            Decisions.forget(uid, record.generation, "headless_close")
            Watchdog.unbind(uid, record.generation, "headless_close")
        end,
        randomProfile = function()
            local supported = {"patrol", "scavenger"}
            return supported[ZombRandBetween(1, #supported + 1)]
        end,
        profile = function(id, anchor)
            if (id ~= "patrol" and id ~= "roam" and id ~= "scavenger") or Profiles.get(id) == nil then return false end
            local current = Registry.read(uid)
            return Registry.update(uid, current.revision, function(actor)
                actor.memory.behaviorProfile = id
                actor.memory.home = anchor or {x=x,y=y,z=z}
                actor.memory.travelLeg = nil
            end) ~= nil
        end,
        configureHaven = function(anchor)
            if anchor ~= nil and (type(anchor) ~= "table" or not finiteNumber(anchor.x)
                or not finiteNumber(anchor.y) or not finiteNumber(anchor.z) or anchor.z ~= math.floor(anchor.z)) then
                return false
            end
            if routine ~= nil and routine.automatic then
                pauseRoutine()
                setRoutine(nil, nil, "haven_changed")
            end
            configuredHaven, supplyTrip = anchor, nil
            return true
        end,
        routine = function(id, anchor)
            local outdoors = id == "fish" or id == "hunt" or id == "fortify" or CarBrain.detachedOperation(id)
            if (id ~= "return_base" and id ~= "haven_idle" and not outdoors)
                or (outdoors and callbacks.outdoor == nil) or type(anchor) ~= "table"
                or not finiteNumber(anchor.x) or not finiteNumber(anchor.y) or anchor.z ~= observation.z
                or bodyUnavailable(currentObservation) or not currentObservation.complete then return false end
            melee.stop(now())
            if not setRoutine(id, anchor, nil) then return false end
            supplyTrip = nil
            worldClues.stop()
            if scavenger then scavenger.cancel() end
            retirePendingFirearm("headless_routine_started")
            followName, leaderIdentity, leader.visible = nil, nil, false
            return Decisions.clearDirectOrder(uid, record.generation)
        end,
        order = function(kind, anchor, untilMs, playerKey)
            if kind == "follow" and (type(playerKey) ~= "string" or playerKey == "") then
                return false
            end
            melee.stop(now())
            if routine ~= nil then setRoutine(nil, nil, "cancelled") end
            supplyTrip = nil
            worldClues.stop()
            if scavenger then scavenger.cancel() end
            if kind ~= "resume" then retirePendingFirearm("headless_order_changed") end
            firearmAimTarget = nil
            firearmWaitingForSample = false
            followName, leaderIdentity, leader.visible = nil, nil, false
            if kind == "resume" then return Decisions.clearDirectOrder(uid, record.generation) end
            if kind == "follow" then
                followName = playerKey
                return setOrder("hold", {x=observation.x,y=observation.y,z=observation.z})
            end
            return setOrder(kind, anchor, untilMs)
        end,
        status = function()
            local state, order = Decisions.states[uid], Decisions.orders[uid]
            local searches, rooms, sounds = worldClues.status()
            return {active=order and order.kind or "auto", module=state and state.module or "none",
                kind=state and state.kind or "idle", intent=state and state.intent or "idle",
                action=state and state.action and state.action.status or "none", needWish=needWish,
                routine=routine and routine.id or "none", routineResult=routineResult or "none",
                autonomousRoutine=routine and routine.automatic and routine.id or (supplyTrip and "scavenge" or "none"),
                clueSearches=searches, clueRooms=rooms, soundLeads=sounds}
        end,
    }
end
