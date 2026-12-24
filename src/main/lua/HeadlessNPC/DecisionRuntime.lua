-- The actual upstream scheduler runs on a single admitted actor. Physical operations
-- cross the companion actuator boundary; this facade represents observed player state.
require "ProjectALife/Companions/ALifeCompanionNeeds"
local Needs = ProjectALife.CompanionNeeds
local Decisions = require "ProjectALife/Decisions/ALifeDecisionLoop"
local Registry = ProjectALife.ActorRegistry
local Watchdog = ProjectALife.Watchdog
local Ledger = ProjectALife.ActionLedger
local Profiles = ProjectALife.BehaviorProfiles

-- The isolated host can roam, retreat and request nearby server-owned melee.
-- Other combat, scavenging and group doctrines require additional authority ports.
local roamOverlays = {}
for id, enabled in pairs(Profiles.get("patrol").overlays) do roamOverlays[id] = enabled end
roamOverlays.patrolAnchor = nil
assert(Profiles.register({id="roam", label="Roam", summary="Roams near its home and retreats from threats.",
    mode="roam", roamWhenIdle=true, overlays=roamOverlays}))

return function(uid, x, y, z, callbacks, worldHours, month, nights, hour)
    local observation = {x = x, y = y, z = z, health = 1, endurance = 1, now = 0,
        worldHours = worldHours or 0, month = month, nights = nights or 0, hour = hour or 0, alive = true}
    local threat, contacts = nil, {}
    local currentObservation, observationAgeMs
    local needWish
    local function tickSelfCare(wish, safe)
        return callbacks.selfCare ~= nil and callbacks.selfCare(wish, safe) == true
    end
    local followName, leaderIdentity
    local nextFollowRetarget = 0
    local leader = {
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        isDead = function(self) return not self.visible end,
    }
    local data, variables = {ProjectALifeUID = uid, ProjectALifeMaximumHealth = 1}, {}
    local shell = {
        getX = function() return observation.x end,
        getY = function() return observation.y end,
        getZ = function() return observation.z end,
        getPrimaryHandItem = function()
            if currentObservation == nil or currentObservation.firearmEquipmentConfirmed ~= true
                or callbacks.nativePrimaryHandWeapon == nil then return nil end
            local item = callbacks.nativePrimaryHandWeapon()
            if item == nil then return nil end
            return {
                getID = function() return item.id end,
                getFullType = function() return item.fullType end,
                getCurrentAmmoCount = function() return item.currentAmmo end,
                getMaxAmmo = function() return item.maxAmmo end,
                isRoundChambered = function() return item.roundChambered end,
                haveChamber = function() return item.hasChamber end,
            }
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
    local function begin(actor, _, target, options)
        if type(target) ~= "table" then return nil, "no_target" end
        options = options or {}
        local pace = options.pace or "walk"
        if pace == "walk" and data.ProjectALifeSneakWant == true then pace = "sneak" end
        local accepted = callbacks.start(target.x, target.y, target.z, pace)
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
            if callbacks.setPace ~= nil then
                action.setPace = function(self, nextPace)
                    return self.status == "running" and callbacks.setPace(nextPace)
                end
            end
        end
        return action, reason
    end
    Registry.configure({nowMs = now})
    local record = assert(Registry.create({uid = uid, operationId = "headless:" .. uid,
        fingerprint = uid, profileId = "headless", factionId = "headless", worldPosition = {x=x,y=y,z=z},
        memory = {behaviorProfile = "patrol", home = {x=x,y=y,z=z}, patrolRadius = 8}}))
    record = assert(Registry.beginSpawn(uid, record.revision))
    record = assert(Registry.activate(uid, record.revision, record.generation))
    data.ProjectALifeGeneration = record.generation
    assert(Watchdog.configure({nowMs = now, getActor = Registry.read,
        shellAlive = function() return observation.alive end,
        shellIdentity = function() return uid, record.generation end,
        recoverShell = function() return false end, detachShell = callbacks.cancel}))
    assert(Watchdog.bind(uid, record.generation, shell))
    Decisions.configure({nowMs = now, canAttack = false,
        retreatPace = function(subject, contact, canSprint)
            if not canSprint then return "walk" end
            local dx, dy = contact:getX() - subject:getX(), contact:getY() - subject:getY()
            return dx * dx + dy * dy <= 16 and "sprint" or "run"
        end,
        immediateThreat = function(_, candidate, kind)
            return kind == "zombie" and candidate ~= nil and candidate.visible == true
        end,
        movement = {nowMs = now, begin = begin, cancelPath = callbacks.cancel},
        programs = {roamLegTiles = 9, roamLegSpreadTiles = 4, roamTetherTiles = 16, loadedAt = callbacks.loadedAt},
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
            local goal = ProjectALife.Survival.directRetreatTarget(subject, contact, distance)
            if goal == nil or callbacks.retreatTarget == nil then return goal end
            return callbacks.retreatTarget(goal.x, goal.y, contact:getX(), contact:getY())
        end},
        endurance = {read = function() return observation.endurance end},
        players = function() return {} end,
    })
    -- These modules request capabilities whose authoritative ports are not connected yet.
    for _, id in ipairs({"healing", "medic", "scavenge", "activity", "search", "fortify", "gunner"}) do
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

    local function setOrder(kind, anchor, untilMs, player)
        return Decisions.setOrder(uid, record.generation,
            {kind=kind, anchor=anchor, untilMs=untilMs, player=player, quiet=true})
    end

    local function refreshFollow(sample)
        if followName == nil then return end
        local state = Decisions.states[uid]
        if state ~= nil and state.kind == "retreat" then return end
        local seen
        if sample ~= nil then
            for _, contact in ipairs(sample.contacts) do
                if not contact.zombie and contact.playerKey == followName and contact.z == observation.z then
                    seen = contact
                    break
                end
            end
        end
        if seen == nil then
            if leader.visible then
                leader.visible, leaderIdentity = false, nil
                setOrder("hold", {x=observation.x,y=observation.y,z=observation.z})
            end
            return
        end
        leader.x, leader.y, leader.z, leader.visible = seen.x, seen.y, seen.z, true
        local changed = leaderIdentity ~= seen.identity
        if not changed and state ~= nil and state.intent == "follow" and now() >= nextFollowRetarget then
            local goal = Decisions.followTarget(shell, seen)
            local previous = state.action and state.action.target
            changed = previous ~= nil and (goal.close == true
                or (goal.x - previous.x)^2 + (goal.y - previous.y)^2 >= 2.25)
        end
        if changed then
            leaderIdentity = seen.identity
            nextFollowRetarget = now() + 500
            setOrder("follow", nil, nil, leader)
        end
    end
    return {
        tick = function(ms, sample, ageMs, worldHours, month, nights, hour, needs)
            needWish = nil
            observation.now = ms
            observation.worldHours = worldHours or observation.worldHours
            observation.month = month or observation.month
            observation.nights = nights or observation.nights
            observation.hour = hour or observation.hour
            Ledger.tick(1)
            local previous = currentObservation
            currentObservation, observationAgeMs = sample, ageMs
            data.ProjectALifeSneakActive = sample ~= nil and sample.gait == "sneak" or nil
            if sample == nil then
                refreshFollow(nil)
                tickSelfCare(nil, false)
                return nil
            end
            observation.x, observation.y, observation.z = sample.x, sample.y, sample.z
            observation.health, observation.endurance, observation.alive = sample.health, sample.endurance, sample.alive
            if not sample.alive or sample.asleep or sample.onFloor or sample.z ~= z then
                tickSelfCare(nil, false)
                Ledger.cancelActor(uid, record.generation, "headless_body_unavailable")
                -- The watchdog rejects action handlers for dead shells, so the
                -- host must also stop any route that survived ledger cancellation.
                if callbacks.status() == "running" then callbacks.cancel() end
                return nil
            end
            needWish = Needs.needWish(needs)
            if sample ~= previous then applyContacts(sample) end
            refreshFollow(sample)
            local selfCareSafe = sample.complete and threat == nil
            local selfCareActive = tickSelfCare(needWish, selfCareSafe)
            local meleeActive = false
            if not selfCareActive and sample.meleeEquipped and callbacks.melee ~= nil then
                local target, nearest = nil, 1
                for _, seen in ipairs(sample.contacts) do
                    if seen.zombie and seen.kind == "SERVER_ZOMBIE" and seen.z == sample.z then
                        local dx, dy = seen.x - sample.x, seen.y - sample.y
                        local distance = dx * dx + dy * dy
                        if distance <= nearest then target, nearest = seen.identity, distance end
                    end
                end
                if target ~= nil then meleeActive = callbacks.melee(target) == true end
            end
            local skipDecisionTick = meleeActive or (selfCareActive and selfCareSafe)
            if not skipDecisionTick then
                if not sample.complete and threat == nil and followName == nil then return nil end
                Decisions.tick(1)
            end
            if ProjectALife.ModuleRegistry.lastError ~= nil then error(ProjectALife.ModuleRegistry.lastError) end
            return Decisions.states[uid]
        end,
        observed = function() return currentObservation, observationAgeMs end,
        close = function()
            Ledger.cancelActor(uid, record.generation, "headless_close")
            Decisions.forget(uid, record.generation, "headless_close")
            Watchdog.unbind(uid, record.generation, "headless_close")
        end,
        profile = function(id, anchor)
            if (id ~= "patrol" and id ~= "roam") or Profiles.get(id) == nil then return false end
            local current = Registry.read(uid)
            return Registry.update(uid, current.revision, function(actor)
                actor.memory.behaviorProfile = id
                actor.memory.home = anchor or {x=x,y=y,z=z}
                actor.memory.travelLeg = nil
            end) ~= nil
        end,
        order = function(kind, anchor, untilMs, playerKey)
            followName, leaderIdentity, leader.visible = nil, nil, false
            if kind == "resume" then return Decisions.clearDirectOrder(uid, record.generation) end
            if kind == "follow" then
                if type(playerKey) ~= "string" or playerKey == "" then return false end
                followName = playerKey
                return setOrder("hold", {x=observation.x,y=observation.y,z=observation.z})
            end
            return setOrder(kind, anchor, untilMs)
        end,
        status = function()
            local state, order = Decisions.states[uid], Decisions.orders[uid]
            return {active=order and order.kind or "auto", module=state and state.module or "none",
                kind=state and state.kind or "idle", intent=state and state.intent or "idle",
                action=state and state.action and state.action.status or "none", needWish=needWish}
        end,
    }
end
