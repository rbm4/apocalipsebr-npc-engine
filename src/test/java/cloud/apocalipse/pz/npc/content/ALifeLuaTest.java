package cloud.apocalipse.pz.npc.content;

import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class ALifeLuaTest {
    @Test void loadsUpstreamDecisionLoop() throws Exception {
        var lua = runtime();
        assertNotNull(lua.require("ProjectALife/Decisions/ALifeDecisionLoop"));
    }

    @Test void retreatCoverSelectionUsesOnlyVerifiedHeadlessGeometry() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local routeUsable, sightResult = true, "blocked"
                local routeCalls, sightCalls, fallbackCalls, starts = 0, 0, 0, 0
                local callbacks = {
                    start = function() starts=starts+1; return true end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    tacticalRoute = function(x,y,z,tx,ty,tz)
                        routeCalls=routeCalls+1
                        assert(type(x)=="number" and type(y)=="number" and type(z)=="number")
                        assert(type(tx)=="number" and type(ty)=="number" and type(tz)=="number")
                        return routeUsable
                    end,
                    tacticalSight = function(x,y,z,tx,ty,tz)
                        sightCalls=sightCalls+1
                        assert(type(x)=="number" and type(y)=="number" and type(z)=="number")
                        assert(type(tx)=="number" and type(ty)=="number" and type(tz)=="number")
                        return sightResult
                    end,
                    retreatTarget = function(x,y) fallbackCalls=fallbackCalls+1; return {x=x,y=y,z=0} end,
                }
                local brain = create("cover-selection-bot",100,100,0,callbacks)
                local shell = ProjectALife.Watchdog.bindings["cover-selection-bot"].shell
                local target = {
                    getX = function() return 108 end,
                    getY = function() return 100 end,
                    getZ = function() return 0 end,
                }
                assert(ProjectALife.Sight.hides("blocked") == true)
                assert(ProjectALife.Sight.hides("clear") == false)
                local cover = ProjectALife.Survival.retreatTarget(shell,target,8)
                assert(cover ~= nil and cover.z == 0 and fallbackCalls == 0)
                local coverDistance = math.sqrt((cover.x-100)^2+(cover.y-100)^2)
                local threatDistance = math.sqrt((cover.x-108)^2+(cover.y-100)^2)
                assert(coverDistance <= 8.01 and threatDistance >= 8)
                assert(routeCalls > 0 and sightCalls > 0 and sightCalls <= 16)

                sightResult = "clear"
                local beforeClearSight = sightCalls
                assert(ProjectALife.Survival.retreatTarget(shell,target,8) ~= nil)
                assert(fallbackCalls == 1 and sightCalls > beforeClearSight)

                routeUsable, sightResult = false, "blocked"
                local beforeUnviableSight = sightCalls
                assert(ProjectALife.Survival.retreatTarget(shell,target,8) ~= nil)
                assert(fallbackCalls == 2 and sightCalls == beforeUnviableSight)
                assert(starts == 0)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "retreat-cover-geometry-adapter-test"));
    }

    @Test void fullLoopSchedulesPatrolAndSettlesLedger() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local goal, status, starts = nil, "idle", 0
                local brain = create("bot", 100, 100, 0, {
                    start = function(x, y, z) goal = {x=x,y=y,z=z}; status="running"; starts=starts+1; return true end,
                    status = function() return status end,
                    cancel = function() status="failed"; return true end,
                })
                local state = brain.tick(1000, observed(100,100,0,0.6), 5)
                assert(state.kind == "movement" and state.intent == "patrol", tostring(state.kind)..":"..tostring(state.intent))
                assert(goal ~= nil and starts == 1)
                assert(ProjectALife.DecisionLoop.states.bot == state)
                assert(ProjectALife.ActorRegistry.read("bot").activity == "moving")
                local endurance = ProjectALife.Endurance.snapshot("bot")
                assert(endurance.value == endurance.maximum * 0.6)
                status = "complete"
                state = brain.tick(1200, observed(goal.x,goal.y,goal.z,0.6), 5)
                assert(state.kind == "idle" and starts == 1)
                brain.close()
                assert(ProjectALife.DecisionLoop.states.bot == nil)
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "full-decision-loop-test"));
    }

    @Test void readOnlyNeedsWishClearsOnMissingSampleWithoutStoppingDecisions() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local status, starts = "idle", 0
                local brain = create("needs-bot", 100, 100, 0, {
                    start = function() status="running"; starts=starts+1; return true end,
                    status = function() return status end,
                    cancel = function() status="failed"; return true end,
                })
                local incomplete = observed(100,100,0,0.8)
                incomplete.complete = false
                assert(brain.tick(1000,incomplete,5,2.2,6,0,9,
                    {hunger=10,thirst=60,fatigue=10,stress=0}) == nil)
                assert(brain.status().needWish == "drink")
                local state = brain.tick(1100,observed(100,100,0,0.8),5,2.2,6,0,9,nil)
                assert(state ~= nil and state.kind == "movement" and starts == 1)
                assert(brain.status().needWish == nil)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "read-only-needs-wish-test"));
    }

    @Test void safeSelfCarePreemptsDecisionsButThreatStillRunsThem() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local starts, careCalls = 0, 0
                local brain = create("care-bot", 100, 100, 0, {
                    start = function() starts=starts+1; return true end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    selfCare = function(wish, safe)
                        careCalls=careCalls+1
                        if wish == nil then assert(not safe); return false end
                        assert(wish == "drink")
                        if careCalls == 2 then assert(safe) else assert(not safe) end
                        return true
                    end,
                })
                local needs = {hunger=10,thirst=60,fatigue=10,stress=0}
                assert(brain.tick(500,nil,nil) == nil and careCalls == 1)
                assert(brain.tick(1000,observed(100,100,0,0.8),5,2.2,6,0,9,needs) == nil)
                assert(starts == 0)
                local zombie = {identity="z:42:10",id=42,zombie=true,x=101,y=100,z=0}
                local state = brain.tick(1100,observed(100,100,0,0.8,{zombie}),5,2.2,6,0,9,needs)
                assert(state ~= nil and state.kind == "retreat" and starts == 1)
                assert(careCalls == 3)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "self-care-decision-preemption-test"));
    }

    @Test void meleeSelectsOnlyNearbySameFloorServerZombieAndFallsBackToRetreat() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local selected, calls, starts, accept = nil, 0, 0, true
                local brain = create("melee-bot", 100, 100, 0, {
                    melee = function(identity) selected = identity; calls = calls + 1; return accept end,
                    start = function() starts = starts + 1; return true end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                })
                local function contact(id, kind, x, z)
                    return {id=id, identity="z:"..id, zombie=true, kind=kind, x=x, y=100, z=z}
                end
                local sample = observed(100,100,0,0.8,{
                    contact(1,"CLIENT_ZOMBIE",110,0),
                    contact(2,"SERVER_ZOMBIE",100.1,1),
                    contact(3,"SERVER_ZOMBIE",109,0),
                    contact(4,"SERVER_ZOMBIE",100.8,0)
                })
                sample.meleeEquipped, sample.asleep, sample.onFloor = true, false, false
                brain.tick(1000, nil, nil)
                assert(calls == 0)
                brain.tick(1100, sample, 5)
                assert(calls == 1 and selected == "z:4" and starts == 0)
                accept = false
                brain.tick(1200, sample, 5)
                local state = brain.tick(1950, sample, 5)
                assert(calls == 3 and state ~= nil and state.kind == "retreat" and starts == 1)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "headless-melee-selection-test"));
    }

    @Test void exposesReadOnlyPrimaryAndMagazineInventoryOnlyForConfirmedSamples() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local primaryCalls, magazineCalls = 0, 0
                local callbacks = {
                    start = function() return false end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    nativePrimaryHandWeapon = function()
                        primaryCalls = primaryCalls + 1
                        return {id=11, fullType="Base.Gun", currentAmmo=5, maxAmmo=30,
                            magazineType="Base.Magazine", containsClip=false,
                            roundChambered=true, hasChamber=true}
                    end,
                    nativeReloadMagazine = function()
                        magazineCalls = magazineCalls + 1
                        return {id=12, fullType="Base.Magazine", currentAmmo=7, maxAmmo=10}
                    end,
                }
                local brain = create("equipment-bot", 100, 100, 0, callbacks)
                local shell = ProjectALife.Watchdog.bindings["equipment-bot"].shell
                assert(shell:getPrimaryHandItem() == nil and shell:getInventory() == nil)
                assert(primaryCalls == 0 and magazineCalls == 0)

                local sample = observed(100,100,0,0.8)
                sample.complete = false
                sample.firearmEquipmentConfirmed = true
                assert(brain.tick(1000, sample, 5) == nil)
                local weapon = shell:getPrimaryHandItem()
                assert(weapon ~= nil and weapon:IsWeapon() == true)
                assert(weapon:getID() == 11 and weapon:getFullType() == "Base.Gun")
                assert(weapon:getCurrentAmmoCount() == 5 and weapon:getMaxAmmo() == 30)
                assert(weapon:getMagazineType() == "Base.Magazine" and weapon:isContainsClip() == false)
                assert(weapon:isRoundChambered() == true and weapon:haveChamber() == true)

                local inventory = shell:getInventory()
                local items = inventory:getItems()
                assert(items:size() == 2)
                assert(items:get(0):getID() == 11 and items:get(0):IsWeapon() == true)
                local magazine = items:get(1)
                assert(magazine:IsWeapon() == false and magazine:getID() == 12)
                assert(magazine:getFullType() == "Base.Magazine")
                assert(magazine:getCurrentAmmoCount() == 7 and magazine:getMaxAmmo() == 10)
                assert(magazine.getMagazineType == nil and magazine.isRoundChambered == nil
                    and magazine.haveChamber == nil)
                assert(items:get(-1) == nil and items:get(2) == nil)
                assert(inventory.AddItem == nil and items.add == nil and items.remove == nil)

                callbacks.nativeReloadMagazine = function() magazineCalls = magazineCalls + 1; return nil end
                local noMagazineItems = shell:getInventory():getItems()
                assert(noMagazineItems:size() == 1 and noMagazineItems:get(0):getID() == 11)
                assert(noMagazineItems:get(1) == nil)

                local unconfirmed = observed(100,100,0,0.8)
                unconfirmed.complete = false
                unconfirmed.firearmEquipmentConfirmed = false
                assert(brain.tick(1100, unconfirmed, 5) == nil)
                assert(shell:getPrimaryHandItem() == nil and shell:getInventory() == nil)
                assert(primaryCalls == 3 and magazineCalls == 2)
                brain.tick(1200, nil, nil)
                assert(shell:getPrimaryHandItem() == nil and shell:getInventory() == nil)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "headless-firearm-inventory-read-test"));
    }

    @Test void firearmOperationsUseLedgerAndRequireFreshSamplesAfterAmbiguousCompletion() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local routeStatus, queueAccepted = "idle", true
                local submissions, cancellations, careCalls, meleeCalls, starts = 0, 0, 0, 0, 0
                local lastSubmission, lastCancellation
                local callbacks = {
                    start = function() starts = starts + 1; return true end,
                    status = function() return routeStatus end,
                    cancel = function() return true end,
                    selfCare = function() careCalls = careCalls + 1; return false end,
                    melee = function() meleeCalls = meleeCalls + 1; return false end,
                    nativePrimaryHandWeapon = function()
                        return {id=42, fullType="Base.Gun", currentAmmo=5, maxAmmo=30,
                            magazineType="Base.Magazine", containsClip=false,
                            roundChambered=true, hasChamber=true}
                    end,
                    submitFirearm = function(id, lease, kind, weaponId, targetId)
                        submissions = submissions + 1
                        lastSubmission = {id=id, lease=lease, kind=kind, weaponId=weaponId, targetId=targetId}
                        return queueAccepted
                    end,
                    cancelFirearm = function(id, lease)
                        cancellations = cancellations + 1
                        lastCancellation = {id=id, lease=lease}
                    end,
                }
                local brain = create("firearm-bot", 100, 100, 0, callbacks)
                local function sampleFor(lease)
                    local sample = observed(100,100,0,0.8)
                    sample.generation = lease
                    sample.asleep, sample.onFloor = false, false
                    sample.complete, sample.firearmEquipmentConfirmed = false, true
                    return sample
                end
                local sample = sampleFor("lease-a")
                assert(brain.tick(1000, sample, 5) == nil)
                assert(careCalls == 1)

                local invalidKind, invalidKindReason = brain.beginFirearm("burst", 42)
                assert(invalidKind == nil and invalidKindReason == "kind_invalid")
                local invalidWeapon, invalidWeaponReason = brain.beginFirearm("fire", 42.5)
                assert(invalidWeapon == nil and invalidWeaponReason == "weapon_id_invalid")
                local mismatchedWeapon, mismatchReason = brain.beginFirearm("fire", 43)
                assert(mismatchedWeapon == nil and mismatchReason == "primary_weapon_mismatch")
                sample.generation = ""
                local missingLease, leaseReason = brain.beginFirearm("fire", 42)
                assert(missingLease == nil and leaseReason == "lease_unavailable")
                sample.generation = "lease-a"

                local firstId, queued = brain.beginFirearm("fire", 42, "target-1")
                assert(firstId == "headless_firearm:1" and queued == "queued")
                assert(lastSubmission.lease == "lease-a" and lastSubmission.weaponId == 42)
                assert(ProjectALife.ActionLedger.get(firstId).status == "running")
                local pendingId, pendingReason = brain.beginFirearm("aim", 42)
                assert(pendingId == nil and pendingReason == "firearm_pending")

                sample.complete, sample.meleeEquipped = true, true
                sample.contacts = {{zombie=true, kind="SERVER_ZOMBIE", identity="z:9", id=9,
                    x=100.1, y=100, z=0}}
                assert(brain.tick(1100, sample, 5) == nil)
                assert(careCalls == 1 and meleeCalls == 0 and starts == 0)
                assert(brain.resolveFirearm(firstId, "wrong-lease", "rejected", "late") == false)
                assert(brain.resolveFirearm(firstId, "lease-a", "rejected", "server_rejected") == true)
                assert(ProjectALife.ActionLedger.get(firstId).status == "failed")
                assert(brain.resolveFirearm(firstId, "lease-a", "rejected", "duplicate") == false)
                local afterFirst = sampleFor("lease-a")
                assert(brain.tick(1150, afterFirst, 5) == nil)
                sample = afterFirst

                routeStatus = "running"
                local routeId, routeReason = brain.beginFirearm("aim", 42)
                assert(routeId == nil and routeReason == "movement_running")
                routeStatus = "idle"

                local actor = ProjectALife.ActorRegistry.read("firearm-bot")
                local lockId = "firearm-ledger-lock"
                local clock = getTimestampMs()
                assert(ProjectALife.ActionLedger.begin({
                    operationId=lockId, uid="firearm-bot", generation=actor.generation,
                    fingerprint=lockId, kind="movement", startedAtMs=clock, deadlineAtMs=clock+1000,
                    isComplete=function() return false end,
                    cancel=function() return true end,
                    recover=function() return false end,
                }) ~= nil)
                local lockedId, lockedReason = brain.beginFirearm("aim", 42)
                assert(lockedId == nil and lockedReason == "action_active")
                assert(ProjectALife.ActionLedger.fail(lockId, "test_unlock") == true)

                queueAccepted = false
                local rejectedId, rejectedReason = brain.beginFirearm("reload", 42)
                assert(rejectedId == nil and rejectedReason == "local_queue_rejected")
                assert(ProjectALife.ActionLedger.get(lastSubmission.id).result == "local_queue_rejected")
                queueAccepted = true

                local missId, missStatus = brain.beginFirearm("aim", 42, "target-2")
                assert(missId ~= nil and missStatus == "queued")
                assert(brain.resolveFirearm(missId, "lease-b", "resolved", "miss") == false)
                assert(brain.resolveFirearm(missId, "lease-a", "resolved", "miss") == true)
                assert(ProjectALife.ActionLedger.get(missId).status == "complete")
                assert(ProjectALife.ActionLedger.get(missId).result == "miss")
                assert(brain.resolveFirearm(missId, "lease-a", "resolved", "miss") == false)

                local afterMiss = sampleFor("lease-a")
                assert(brain.tick(1200, afterMiss, 5) == nil)
                sample = afterMiss
                ProjectALife.ActionLedger.reset()
                local timeoutId, timeoutStatus = brain.beginFirearm("fire", 42)
                assert(timeoutId ~= nil and timeoutStatus == "queued")
                local timeoutSample = sampleFor("lease-a")
                for _ = 1, 12 do
                    brain.tick(4300, timeoutSample, 5)
                    if cancellations > 0 then break end
                end
                assert(cancellations == 1 and lastCancellation.id == timeoutId)
                assert(lastCancellation.lease == "lease-a")
                assert(ProjectALife.ActionLedger.get(timeoutId).status == "expired")
                local retryId, retryReason = brain.beginFirearm("fire", 42)
                assert(retryId == nil and retryReason == "refresh_required")
                local noSampleId, noSampleReason
                assert(brain.tick(4400, nil, nil) == nil)
                noSampleId, noSampleReason = brain.beginFirearm("fire", 42)
                assert(noSampleId == nil and noSampleReason == "body_unavailable")

                local replacement = sampleFor("lease-a")
                assert(brain.tick(4500, replacement, 5) == nil)
                local replacementId, replacementStatus = brain.beginFirearm("fire", 42)
                assert(replacementId ~= nil and replacementStatus == "queued" and replacementId ~= timeoutId)
                assert(brain.resolveFirearm(replacementId, "lease-a", "resolved", "") == true)
                assert(ProjectALife.ActionLedger.get(replacementId).status == "complete")
                assert(ProjectALife.ActionLedger.get(replacementId).result == "")

                local afterReplacement = sampleFor("lease-a")
                assert(brain.tick(4550, afterReplacement, 5) == nil)
                local leaseId, leaseStatus = brain.beginFirearm("reload", 42)
                assert(leaseId ~= nil and leaseStatus == "queued")
                local nextLease = sampleFor("lease-b")
                assert(brain.tick(4600, nextLease, 5) == nil)
                assert(cancellations == 2 and lastCancellation.id == leaseId)
                assert(ProjectALife.ActionLedger.get(leaseId).status == "cancelled")
                assert(brain.resolveFirearm(leaseId, "lease-a", "resolved", "late") == false)
                local nextLeaseFresh = sampleFor("lease-b")
                assert(brain.tick(4620, nextLeaseFresh, 5) == nil)
                local nextLeaseId, nextLeaseStatus = brain.beginFirearm("aim", 42)
                assert(nextLeaseId ~= nil and nextLeaseStatus == "queued")
                assert(brain.resolveFirearm(nextLeaseId, "lease-b", "resolved", "hit") == true)

                local beforeBodyLoss = sampleFor("lease-b")
                assert(brain.tick(4650, beforeBodyLoss, 5) == nil)
                local bodyLossId = brain.beginFirearm("fire", 42)
                assert(bodyLossId ~= nil)
                local fallen = sampleFor("lease-b")
                fallen.onFloor = true
                assert(brain.tick(4700, fallen, 5) == nil)
                assert(cancellations == 3 and lastCancellation.id == bodyLossId)
                assert(ProjectALife.ActionLedger.get(bodyLossId).status == "cancelled")
                assert(brain.resolveFirearm(bodyLossId, "lease-b", "resolved", "late") == false)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "headless-firearm-ledger-test"));
    }

    @Test void scavengingReplansAfterAStaleTakeAndCancelsAnInterruptedRoute() throws Exception {
        var lua = runtime();
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/Scavenging"
                local sends, action, reply, cancelled = {}, nil, nil, false
                local actor = {x=100.5,y=100.5,z=0}
                local planner = create({
                    request=function(intent)
                        sends[#sends+1] = intent
                        return tostring(#sends)
                    end,
                    result=function() return reply end,
                    cancelRequest=function() end,
                    routeBusy=function() return false end,
                    route=function(goal)
                        action = {status="running",goal=goal}
                        return action
                    end,
                    cancelRoute=function() cancelled = true end,
                })
                local function box(id, revision, x, item)
                    return {id=id,revision=revision,x=x,y=100,z=0,explored=true,contentsComplete=true,
                        items=item and {{id=item,use="bandage"}} or {}}
                end
                local world = {sample="1", containers={box("1","7",103,"11")}}
                assert(planner.tick(0,actor,world,"bandage") and #sends == 0)
                assert(math.abs(math.floor(action.goal.x)-103) + math.abs(math.floor(action.goal.y)-100) == 1)
                actor.x, actor.y = action.goal.x, action.goal.y
                action.status = "complete"
                assert(planner.tick(1000,actor,world,"bandage"))
                assert(sends[1] == "take 1 7 11")
                reply = {operation="1",status="stale",revision="8"}
                assert(planner.tick(1100,actor,world,"bandage") and #sends == 1)
                local changed = {sample="2", containers={box("1","8",103,nil),
                    box("2","9",math.floor(actor.x),"21")}}
                actor.y = 100.5
                assert(planner.tick(1200,actor,changed,"bandage"))
                assert(sends[2] == "take 2 9 21")
                reply = {operation="2",status="rejected"}
                assert(planner.tick(1300,actor,changed,"bandage"))
                local distant = {sample="3",containers={box("3","10",108,"31")}}
                assert(planner.tick(1400,actor,distant,"bandage") and action.status == "running")
                assert(not planner.tick(1500,actor,distant,nil) and cancelled)
                return true
                """, "headless-scavenge-replan"));
    }

    @Test void scavengingMatchesTheNeedAndIgnoresAnEmptyBottle() throws Exception {
        var lua = runtime();
        assertEquals(true, lua.evaluate("""
                local sent = {}
                local planner = require("HeadlessNPC/Scavenging")({
                    request=function(intent) sent[#sent + 1]=intent; return tostring(#sent) end,
                    result=function() end,
                    cancelRequest=function() end,
                })
                local actor = {x=100.5,y=100.5,z=0}
                local view = {sample="1",containers={{id="1",revision="2",x=100,y=100,z=0,
                    explored=true,contentsComplete=true,items={
                        {id="3",type="Base.WaterBottle",use="none"},
                        {id="4",type="Base.WaterBottle",use="drink"},
                        {id="5",type="Base.CannedCornOpen",use="eat"},
                    }}}}
                assert(not planner.tick(0,actor,view,nil))
                assert(planner.tick(1,actor,view,"drink") and sent[1] == "take 1 2 4")
                local food = require("HeadlessNPC/Scavenging")({
                    request=function(intent) sent[#sent + 1]=intent; return tostring(#sent) end,
                    result=function() end,
                    cancelRequest=function() end,
                })
                assert(food.tick(2,actor,view,"eat") and sent[2] == "take 1 2 5")
                return true
                """, "headless-scavenge-consumables"));
    }

    @Test void scavengingExploresFrontiersAndStopsWhenAnotherRoomRevealsSupplies() throws Exception {
        var lua = runtime();
        assertEquals(true, lua.evaluate("""
                local goals, sends, cancelled = {}, {}, 0
                local planner = require("HeadlessNPC/Scavenging")({
                    request=function(intent) sends[#sends+1]=intent; return "1" end,
                    result=function() end, cancelRequest=function() end,
                    routeBusy=function() return false end,
                    route=function(goal)
                        local action = {status="running",goal=goal}
                        goals[#goals+1]=action
                        return action
                    end,
                    cancelRoute=function(action) cancelled=cancelled+1; action.status="failed" end
                })
                local actor = {x=100.5,y=100.5,z=0}
                local empty = {sample="1",rooms={},containers={{id="1",revision="1",
                    x=100,y=100,z=0,explored=true,contentsComplete=true,items={}}}}
                assert(planner.tick(0,actor,empty,"bandage") and #goals == 1 and #sends == 0)
                actor.x, actor.y = goals[1].goal.x, goals[1].goal.y
                goals[1].status="complete"
                local nextRoom = {sample="2",rooms={{id="2",z=0,minX=106,minY=98,maxX=110,maxY=103}},
                    containers=empty.containers}
                assert(planner.tick(1000,actor,nextRoom,"bandage") and #goals == 2)
                local revealed = {sample="3",rooms=nextRoom.rooms,containers={{id="2",revision="7",
                    x=106,y=100,z=0,explored=true,contentsComplete=true,items={{id="9",use="bandage"}}}}}
                assert(planner.tick(1100,actor,revealed,"bandage") and cancelled == 1 and #sends == 0)
                assert(planner.tick(1200,actor,revealed,"bandage") and #goals == 3)
                actor.x, actor.y = goals[3].goal.x, goals[3].goal.y
                goals[3].status="complete"
                assert(planner.tick(2000,actor,revealed,"bandage") and sends[1] == "take 2 7 9")
                return true
                """, "headless-room-exploration"));
    }

    @Test void explorationBoundsFailedGoalsAndCancelsOnInterruption() throws Exception {
        var lua = runtime();
        assertEquals(true, lua.evaluate("""
                local attempts, cancelled, blocked = 0, 0, true
                local explore = require("HeadlessNPC/RoomExploration")({
                    routeBusy=function() return false end,
                    route=function(goal)
                        attempts=attempts+1
                        if not blocked then return {status="running"} end
                    end,
                    cancelRoute=function() cancelled=cancelled+1 end
                })
                local actor, world = {x=100.5,y=100.5,z=0}, {rooms={},containers={}}
                for i=1,10 do explore.tick(i,actor,world,"drink") end
                assert(attempts == 8)
                blocked=false
                assert(not explore.tick(100,actor,world,"drink"))
                assert(explore.tick(30100,actor,world,"drink"))
                assert(not explore.tick(30200,actor,world,nil) and cancelled == 1)
                return true
                """, "headless-exploration-bounds"));
    }

    @Test void worldKnowledgeUsesOriginalSoundAndBuildingSearchPolicies() throws Exception {
        ALifeLua lua = runtime();
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/WorldClues"
                getTimestampMs = function() return 1000 end
                getCell = function() return nil end
                local actor = {uid="knowledge-test",generation=1,memory={}}
                local body = {x=100.5,y=100.5,z=0}
                local shell = {getX=function() return body.x end,getY=function() return body.y end,
                    getZ=function() return body.z end,getModData=function() return {} end}
                local actions = {}
                local planner = create({
                    routeBusy=function() return false end,
                    route=function(goal)
                        local action={status="running",goal=goal}
                        actions[#actions+1]=action
                        return action
                    end,
                    cancelRoute=function(action) action.status="failed" end,
                }, actor, shell)
                local sound = {sample="1",knowledge={buildings={},squares={},clues={
                    {kind="sound",id="17",x=104,y=100,z=0,radius=12,ageMs=500}}}}
                planner.observe(sound)
                planner.observe(sound)
                assert(#ProjectALife.Investigation.marks == 1)
                assert(ProjectALife.Investigation.marks[1].atMs == 500)
                local clearRadius = ProjectALife.Investigation.audible(shell, ProjectALife.Investigation.marks[1])
                ProjectALife.Investigation.marks[1].occluded = true
                assert(ProjectALife.Investigation.audible(shell, ProjectALife.Investigation.marks[1]) < clearRadius)
                ProjectALife.Investigation.marks[1].occluded = false
                assert(planner.tick(1000,body,sound))
                local _, _, leads = planner.status()
                assert(leads == 1 and actions[1].goal.x == 104)
                actions[1].status="complete"
                body.x=104.5
                local building = {id="42",goals={{roomId="7",x=104,y=100,z=0},
                    {roomId="8",x=107,y=100,z=0}}}
                local view = {sample="2",knowledge={buildings={building},
                    squares={{x=104,y=100,z=0,walkable=true}},
                    clues={{kind="generator",buildingId="42",x=104,y=100,z=0}}}}
                planner.observe(view)
                assert(ProjectALife.Clues.zones["b:42"] ~= nil)
                assert(planner.tick(1100,body,view))
                assert(actions[2].goal.roomId == "8")
                body.x=107.5
                actions[2].status="complete"
                assert(not planner.tick(1200,body,view))
                local searches, rooms = planner.status()
                assert(searches == 1 and rooms == 2)
                planner.observe({sample="3",knowledge={buildings={},squares={},clues=sound.knowledge.clues}})
                assert(#ProjectALife.Investigation.marks == 1)
                return true
                """, "headless-world-knowledge"));
    }

    @Test void nearbyWorldObservationsReplaceContentsAndClearWithTheBodyView() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local brain = create("world-view", 100, 100, 0, {
                    start=function() return false end,
                    status=function() return "idle" end,
                    cancel=function() return true end,
                })
                local sample = observed(100, 100, 0, 0.8)
                local room = {id="9007199254740993", revision="8"}
                local before = {rooms={room}, containers={{id="3",revision="9",items={}}}}
                brain.tick(1000,sample,5,nil,nil,nil,nil,nil,before)
                assert(brain.worldObserved().rooms[1].id == "9007199254740993")
                assert(#brain.worldObserved().containers[1].items == 0)
                local after = {rooms={room}, containers={{id="3",revision="10",items={{id="7",type="Base.Bandage"}}}}}
                brain.tick(2000,sample,5,nil,nil,nil,nil,nil,after)
                local container = brain.worldObserved().containers[1]
                assert(container.id == "3" and container.revision == "10" and container.items[1].type == "Base.Bandage")
                brain.tick(5000,nil,nil,nil,nil,nil,nil,nil,after)
                assert(brain.worldObserved() == nil)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "nearby-world-observation-test"));
    }

    @Test void ownedWeaponEquipWaitsForTheExactEquipmentObservation() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local sent, primary = {}, nil
                local brain = create("equip-policy", 100, 100, 0, {
                    start=function() return false end,
                    status=function() return "idle" end,
                    cancel=function() return true end,
                    nativePrimaryHandWeapon=function() return primary end,
                    submitFirearm=function(id, lease, kind, weapon)
                        sent[#sent+1] = {id=id,lease=lease,kind=kind,weapon=weapon}
                        return true
                    end,
                })
                local function sample(candidate, confirmed)
                    local s = observed(100, 100, 0, 0.8, {
                        {id=9,identity="z:9:1",zombie=true,kind="SERVER_ZOMBIE",x=104,y=100,z=0}
                    })
                    s.generation, s.complete, s.direction = "equip-lease", true, 0
                    s.asleep, s.onFloor = false, false
                    s.equipWeaponId, s.firearmEquipmentConfirmed = candidate, confirmed
                    return s
                end
                brain.tick(1000,sample(42,false),5)
                assert(#sent == 1 and sent[1].kind == "equip" and sent[1].weapon == 42)
                assert(brain.resolveFirearm(sent[1].id,sent[1].lease,"resolved","server_resolved"))
                brain.tick(1200,sample(nil,false),5)
                primary = {id=77, fullType="Base.Pistol", magazineType="Base.9mmClip",
                    currentAmmo=0,maxAmmo=15,containsClip=true,roundChambered=true,hasChamber=true}
                brain.tick(1400,sample(nil,true),5)
                assert(#sent == 1, "An old or unrelated primary is not the equip confirmation")
                primary.id = 42
                brain.tick(1600,sample(nil,true),5)
                assert(#sent == 2 and sent[2].kind == "aim" and sent[2].weapon == 42)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "owned-equip-confirmation-test"));
    }

    @Test void confirmedFirearmPolicyAimsThenFiresAfterFreshSamples() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local weapon = {id=42, fullType="Base.Pistol", currentAmmo=8, maxAmmo=9,
                    magazineType="Base.Magazine", containsClip=true, roundChambered=true, hasChamber=true}
                local submissions, starts, routeStatus = {}, 0, "idle"
                local callbacks = {
                    start = function() starts=starts+1; routeStatus="running"; return true end,
                    status = function() return routeStatus end,
                    cancel = function() routeStatus="idle"; return true end,
                    submitFirearm = function(id, lease, kind, weaponId, targetId)
                        submissions[#submissions+1] = {id=id,lease=lease,kind=kind,weaponId=weaponId,targetId=targetId}
                        return true
                    end,
                    nativePrimaryHandWeapon = function() return weapon end,
                }
                local function sampleAt(actorX)
                    local sample = observed(actorX,100,0,0.8,{
                        {id=9,identity="z:9:1",zombie=true,kind="SERVER_ZOMBIE",
                            x=actorX+5,y=100,z=0}
                    })
                    sample.generation = "lease-policy"
                    sample.alive, sample.asleep, sample.onFloor = true, false, false
                    sample.complete, sample.firearmEquipmentConfirmed = true, true
                    sample.direction = 0
                    return sample
                end
                local brain = create("firearm-policy",100,100,0,callbacks)
                local first = sampleAt(100)
                brain.tick(1000,first,5)
                assert(#submissions == 1 and submissions[1].kind == "aim")
                assert(submissions[1].targetId == "z:9:1")
                assert(brain.resolveFirearm(submissions[1].id,"lease-policy","resolved","server_resolved") == true)
                brain.tick(1100,first,5)
                assert(#submissions == 1 and starts == 0)

                local second = sampleAt(100)
                brain.tick(1200,second,5)
                assert(#submissions == 2 and submissions[2].kind == "fire")
                assert(submissions[2].targetId == "z:9:1")
                assert(brain.resolveFirearm(submissions[2].id,"lease-policy","resolved","hit") == true)
                brain.tick(1300,second,5)
                assert(#submissions == 2 and starts == 0)

                local cooling = sampleAt(100)
                brain.tick(1400,cooling,5)
                assert(#submissions == 2 and starts == 0)
                local ready = sampleAt(100)
                brain.tick(2000,ready,5)
                assert(#submissions == 3 and submissions[3].kind == "fire")
                assert(brain.resolveFirearm(submissions[3].id,"lease-policy","resolved","miss") == true)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "confirmed-firearm-policy-test"));
    }

    @Test void firearmPolicyReloadsOnlyFromTheBoundedNativeMagazineView() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local weapon = {id=52, fullType="Base.Pistol", currentAmmo=0, maxAmmo=9,
                    magazineType="Base.Magazine", containsClip=false, roundChambered=false, hasChamber=true}
                local magazine = {id=53, fullType="Base.Magazine", currentAmmo=7, maxAmmo=10}
                local submissions, retreatTargets = {}, 0
                local callbacks = {
                    start = function() return false end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    retreatTarget = function(x,y) retreatTargets=retreatTargets+1; return {x=x,y=y,z=0} end,
                    submitFirearm = function(id, lease, kind, weaponId, targetId)
                        submissions[#submissions+1] = {id=id,lease=lease,kind=kind,weaponId=weaponId,targetId=targetId}
                        return true
                    end,
                    nativePrimaryHandWeapon = function() return weapon end,
                    nativeReloadMagazine = function() return magazine end,
                }
                local function sampleAt()
                    local sample = observed(100,100,0,0.8,{
                        {id=9,identity="z:9:1",zombie=true,kind="SERVER_ZOMBIE",x=105,y=100,z=0}
                    })
                    sample.generation = "lease-reload"
                    sample.alive, sample.asleep, sample.onFloor = true, false, false
                    sample.complete, sample.firearmEquipmentConfirmed = true, true
                    sample.direction = 0
                    return sample
                end
                local brain = create("firearm-reload-policy",100,100,0,callbacks)
                local first = sampleAt()
                brain.tick(1000,first,5)
                assert(#submissions == 1 and submissions[1].kind == "reload")
                assert(submissions[1].targetId == nil and submissions[1].weaponId == 52)
                brain.tick(2300,sampleAt(),5)
                brain.tick(3300,sampleAt(),5)
                assert(#submissions == 1)
                assert(ProjectALife.ActionLedger.get(submissions[1].id).status == "running")
                assert(brain.resolveFirearm(submissions[1].id,"lease-reload","resolved","server_resolved") == true)

                weapon.containsClip = true
                local reserve = magazine
                magazine = nil
                local second = sampleAt()
                brain.tick(3400,second,5)
                assert(#submissions == 1 and retreatTargets == 1)
                magazine = reserve
                brain.tick(3500,sampleAt(),5)
                assert(#submissions == 2 and submissions[2].kind == "reload")
                local withoutTarget = sampleAt()
                withoutTarget.contacts = {}
                brain.tick(3600,withoutTarget,5)
                assert(ProjectALife.ActionLedger.get(submissions[2].id).status == "cancelled")
                assert(brain.resolveFirearm(submissions[2].id,"lease-reload","resolved","late") == false)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "bounded-magazine-reload-policy-test"));
    }

    @Test void rejectedFirearmPolicyRetreatsAndWaitsForGeometryChange() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local weapon = {id=62, fullType="Base.Pistol", currentAmmo=8, maxAmmo=9,
                    magazineType="Base.Magazine", containsClip=true, roundChambered=true, hasChamber=true}
                local submissions, starts, retreatTargets = {}, 0, 0
                local callbacks = {
                    start = function() starts=starts+1; return false end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    retreatTarget = function(x,y) retreatTargets=retreatTargets+1; return {x=x,y=y,z=0} end,
                    submitFirearm = function(id, lease, kind, weaponId, targetId)
                        submissions[#submissions+1] = {id=id,lease=lease,kind=kind,weaponId=weaponId,targetId=targetId}
                        return true
                    end,
                    nativePrimaryHandWeapon = function() return weapon end,
                }
                local function sampleAt(actorX)
                    local sample = observed(actorX,100,0,0.8,{
                        {id=9,identity="z:9:1",zombie=true,kind="SERVER_ZOMBIE",
                            x=actorX+5,y=100,z=0}
                    })
                    sample.generation = "lease-reject"
                    sample.alive, sample.asleep, sample.onFloor = true, false, false
                    sample.complete, sample.firearmEquipmentConfirmed = true, true
                    sample.direction = 0
                    return sample
                end
                local brain = create("firearm-reject-policy",100,100,0,callbacks)
                local first = sampleAt(100)
                brain.tick(1000,first,5)
                assert(#submissions == 1 and submissions[1].kind == "aim")
                assert(brain.resolveFirearm(submissions[1].id,"lease-reject","rejected","server_rejected") == true)

                local sameGeometry = sampleAt(100)
                brain.tick(1100,sameGeometry,5)
                assert(#submissions == 1 and retreatTargets == 1 and starts == 1)
                local changedGeometry = sampleAt(101)
                brain.tick(1200,changedGeometry,5)
                assert(#submissions == 2 and submissions[2].kind == "aim")
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "rejected-firearm-retreat-policy-test"));
    }

    @Test void firearmPolicyReloadsAnInsertedEmptyMagazineOnce() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local weapon = {id=56, fullType="Base.Pistol", currentAmmo=0, maxAmmo=9,
                    magazineType="Base.Magazine", containsClip=true, roundChambered=false, hasChamber=true}
                local magazine = {id=57, fullType="Base.Magazine", currentAmmo=6, maxAmmo=10}
                local submissions = {}
                local callbacks = {
                    start = function() return false end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    submitFirearm = function(id, lease, kind, weaponId, targetId)
                        submissions[#submissions+1] = {id=id,lease=lease,kind=kind,weaponId=weaponId,targetId=targetId}
                        return true
                    end,
                    nativePrimaryHandWeapon = function() return weapon end,
                    nativeReloadMagazine = function() return magazine end,
                }
                local sample = observed(100,100,0,0.8,{
                    {id=9,identity="z:9:1",zombie=true,kind="SERVER_ZOMBIE",x=105,y=100,z=0}
                })
                sample.generation = "lease-inserted-empty"
                sample.alive, sample.asleep, sample.onFloor = true, false, false
                sample.complete, sample.firearmEquipmentConfirmed = true, true
                sample.direction = 0
                local brain = create("firearm-inserted-empty",100,100,0,callbacks)
                brain.tick(1000,sample,5)
                assert(#submissions == 1 and submissions[1].kind == "reload")
                assert(submissions[1].targetId == nil and submissions[1].weaponId == 56)
                brain.tick(1100,sample,5)
                assert(#submissions == 1)
                assert(brain.resolveFirearm(submissions[1].id,"lease-inserted-empty","resolved","server_resolved") == true)
                brain.tick(1200,sample,5)
                assert(#submissions == 1)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "inserted-empty-magazine-reload-policy-test"));
    }

    @Test void localFirearmQueueRejectionDoesNotSuppressExistingDecisions() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local weapon = {id=72, fullType="Base.Pistol", currentAmmo=8, maxAmmo=9,
                    magazineType="Base.Magazine", containsClip=true, roundChambered=true, hasChamber=true}
                local starts, retreatTargets = 0, 0
                local callbacks = {
                    start = function() starts=starts+1; return false end,
                    status = function() return "idle" end,
                    cancel = function() return true end,
                    retreatTarget = function(x,y) retreatTargets=retreatTargets+1; return {x=x,y=y,z=0} end,
                    submitFirearm = function() return false end,
                    nativePrimaryHandWeapon = function() return weapon end,
                }
                local sample = observed(100,100,0,0.8,{
                    {id=9,identity="z:9:1",zombie=true,kind="SERVER_ZOMBIE",x=105,y=100,z=0}
                })
                sample.generation = "lease-local-reject"
                sample.alive, sample.asleep, sample.onFloor = true, false, false
                sample.complete, sample.firearmEquipmentConfirmed = true, true
                sample.direction = 0
                local brain = create("firearm-local-reject-policy",100,100,0,callbacks)
                brain.tick(1000,sample,5)
                assert(starts == 1 and retreatTargets == 1)
                brain.close()
                assert(#caught == 0, table.concat(caught," | "))
                return true
                """, "local-firearm-queue-rejection-policy-test"));
    }

    @Test void observedThreatInterruptsPatrolAndUsesUpstreamRetreat() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local goal, status, cancellations, pace = nil, "idle", 0, nil
                local brain = create("bot", 100, 100, 0, {
                    start = function(x, y, z, speed) goal = {x=x,y=y,z=z}; status="running"; pace=speed; return true end,
                    status = function() return status end,
                    cancel = function() cancellations=cancellations+1; status="failed"; return true end,
                    setPace = function(speed) pace=speed; return true end,
                })
                assert(brain.tick(500, nil, nil) == nil and goal == nil)
                local state = brain.tick(1000, observed(100,100,0,0.6), 5)
                assert(state.kind == "movement")
                local contact = {identity="z:42:10", id=42, zombie=true, x=101,y=100,z=0}
                local sample = observed(100,100,0,0.6,{contact})
                sample.health, sample.bleedingParts = 0.75, 1
                state = brain.tick(2100, sample, 12)
                assert(state.kind == "retreat", tostring(state.kind)..":"..tostring(state.intent))
                assert(pace == "sprint")
                assert(cancellations == 1 and goal.x < 100)
                assert(ProjectALife.Survival.disengagements.bot ~= nil)
                local snapshot, age = brain.observed()
                assert(snapshot.health == 0.75 and snapshot.bleedingParts == 1 and age == 12)
                assert(brain.tick(2200, nil, nil) == nil and brain.observed() == nil and cancellations == 1)
                state = brain.tick(5000, sample, 5)
                assert(state.kind == "retreat" and pace == "run")
                state = brain.tick(5100, observed(100,100,0,0.6), 5)
                assert(state.kind ~= "retreat" and cancellations == 2)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "full-loop-threat-test"));
    }

    @Test void patrolSneakIntentAndModerateThreatChooseSupportedGaits() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                ProjectALife.SneakProfile.frequency = function() return 100 end
                local pace
                local brain = create("bot", 100, 100, 0, {
                    start = function(_, _, _, chosen) pace = chosen; return true end,
                    status = function() return "running" end,
                    cancel = function() return true end,
                })
                assert(brain.tick(1000, observed(100,100,0,0.7), 5).intent == "patrol")
                assert(pace == "sneak")
                local contact = {identity="z:42:10", id=42, zombie=true, x=104.5,y=100,z=0}
                assert(brain.tick(2100, observed(100,100,0,0.7,{contact}), 5).kind == "retreat")
                assert(pace == "run")
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "policy-gaits-test"));
    }

    @Test void injuredActorWithBlockedRetreatKeepsProcessingZombieContact() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local blocked, status, attempts, faced = true, "idle", 0, 0
                local direction = math.pi
                local brain = create("bot", 100, 100, 0, {
                    start = function()
                        attempts = attempts + 1
                        if blocked then return false end
                        status = "running"
                        return true
                    end,
                    status = function() return status end,
                    cancel = function() status = "failed"; return true end,
                    face = function(dx,dy)
                        assert(dx*dx + dy*dy > 0.99)
                        faced = faced + 1
                        direction = math.acos(math.max(-1, math.min(1, dx))) * (dy < 0 and -1 or 1)
                        return true
                    end,
                })
                local contact = {identity="z:42:10", id=42, zombie=true, x=100.5,y=100,z=0,
                    direction=math.pi, targetingActor=true}
                local function injured()
                    local sample = observed(100,100,0,0.1,{contact})
                    sample.health, sample.bleedingParts = 0.2, 2
                    sample.direction = direction
                    return sample
                end
                for ms=1000,10000,100 do
                    assert(brain.tick(ms, injured(), 5).kind == "recovering")
                end
                assert(attempts > 1 and attempts < 30 and faced > 0, "attempts="..attempts.." facing="..faced)
                assert(math.cos(direction) > 0.95, "recovering companion must face its pursuer")
                blocked = false
                assert(brain.tick(10600, injured(), 5).kind == "retreat")
                status = "failed"
                assert(brain.tick(10700, injured(), 5).kind == "recovering")
                assert(brain.tick(11300, injured(), 5).kind == "retreat")
                local down = injured()
                down.onFloor = true
                assert(brain.tick(11400, down, 5) == nil and status == "failed")
                local cleared = observed(100,100,0,0.1)
                cleared.health, cleared.woundedParts, cleared.bleedingParts, cleared.direction = 0.99, 1, 1, direction
                assert(brain.tick(12000, cleared, 5).kind ~= "retreat")
                local dead = injured()
                dead.alive = false
                local deadState = brain.tick(12100, dead, 5)
                assert(deadState == nil and status == "failed", tostring(deadState) .. ":" .. status)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "blocked-retreat-contact"));
    }

    @Test void woundedRecoveryResumesPatrolAfterZombieDisappears() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local status, direction = "idle", math.pi/2
                local brain = create("NPC-fixture-one", 11423.5,6874.5,0,{
                    start = function() status="running"; return true end,
                    status = function() return status end,
                    cancel = function() status="failed"; return true end,
                    face = function(dx,dy) direction=math.acos(dx)*(dy<0 and -1 or 1); return true end,
                    loadedAt = function() return true end,
                    retreatTarget = function(x,y) return {x=x,y=y,z=0} end,
                    setPace = function() return true end,
                },2.2259,6,0,9)
                local contact = {identity="z:42:0", id=42, zombie=true, x=11423.5,y=6871.5,z=0,direction=math.pi/2,targetingActor=true}
                brain.tick(500,observed(11423.5,6874.5,0,1),5,2.2259,6,0,9)
                status="failed"
                local beforeClear, clearAt
                for ms=1000,5000,50 do
                    local sample=observed(11423.5,6874.5,0,1,{contact})
                    sample.direction=direction
                    if ms>=2500 then contact.y=6874.2; sample.health=0.99; sample.woundedParts=1; sample.bleedingParts=1 end
                    local state=brain.tick(ms,sample,5,2.2259,6,0,9)
                    if state.kind=="retreat" then status="failed" end
                    if ms>=3500 and state.kind=="recovering" then beforeClear,clearAt=state,ms+50; break end
                end
                assert(beforeClear~=nil)
                local shell=ProjectALife.Watchdog.bindings["NPC-fixture-one"].shell
                ProjectALife.Combat.postureUntilMs[shell]=clearAt-1
                local resumed=false
                for ms=clearAt,clearAt+500,50 do
                    local sample=observed(11423.5,6874.5,0,1)
                    sample.direction=direction; sample.health=0.99; sample.woundedParts=1; sample.bleedingParts=1
                    local state=brain.tick(ms,sample,5,2.2259,6,0,9)
                    resumed=resumed or state.kind=="movement" and state.intent=="patrol"
                end
                assert(resumed,"patrol should resume after the contact disappears")
                brain.close()
                assert(#caught==0,table.concat(caught," | "))
                return true
                """, "wounded-resume-patrol"));
    }

    @Test void directFollowRetargetsAndHoldsWhenLeaderIsLost() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local goal, cancellations = nil, 0
                local brain = create("bot", 100, 100, 0, {
                    start = function(x,y,z) goal={x=x,y=y,z=z}; return true end,
                    status = function() return "running" end,
                    cancel = function() cancellations=cancellations+1; return true end,
                })
                local anchor = {x=110,y=110,z=0}
                assert(brain.profile("roam", anchor))
                assert(ProjectALife.ActorRegistry.read("bot").memory.home.x == 110)
                assert(not brain.profile("manhunt", anchor))
                assert(brain.order("patrol", anchor))
                assert(brain.tick(1000, observed(100,100,0,0.8), 5).intent == "patrol")
                assert(goal.x >= 104 and goal.x <= 116 and goal.y >= 104 and goal.y <= 116)
                assert(brain.order("follow", nil, nil, "leader"))
                assert(brain.tick(2000, observed(100,100,0,0.8), 5).intent == "hold_position")
                local leader = {identity="p:4:101", id=4, playerKey="leader", x=104,y=100,z=0}
                local sample = observed(100,100,0,0.8,{leader})
                assert(brain.tick(2100, sample, 5).intent == "follow")
                assert(goal.x > 100 and goal.x < 104 and brain.status().module == "orders")
                leader.x = 106
                sample = observed(102,100,0,0.8,{leader})
                local state = brain.tick(2800, sample, 5)
                assert(state.intent == "follow" and goal.x > 104)
                assert(brain.tick(3000, observed(103,100,0,0.8), 5).intent == "hold_position")
                assert(cancellations == 3 and brain.status().active == "hold")
                assert(brain.order("resume"))
                assert(brain.status().active == "auto")
                assert(brain.tick(4000, observed(103,100,0,0.8), 5).kind == "movement")
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "follow-and-profile-test"));
    }

    @Test void scavengerProfileStartsMovementWithinTheHeadlessRouteLimit() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local brain = create("scavenger-fixture", 100,100,0,{
                    start = function(x,y,z)
                        assert((x-100)^2+(y-100)^2 <= 24^2 and z == 0)
                        return true
                    end,
                    status = function() return "running" end,
                    cancel = function() return true end,
                })
                assert(brain.profile("scavenger"))
                assert(brain.tick(1000, observed(100,100,0,1), 5).intent == "collect_supplies")
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "scavenger-formation-roster-profile"));
    }

    @Test void formationFollowersRegroupUsingTheirOwnRoutes() throws Exception {
        var left = formationFollower(1);
        var right = formationFollower(2);
        assertEquals(-1.5, left.evaluate("return acquire(2100) - 100", "left-slot"));
        assertEquals(1.5, right.evaluate("return acquire(2100) - 100", "right-slot"));
        assertEquals(true, left.evaluate("""
                assert(separated(3000).intent == "hold_position")
                assert(cancellations == 1)
                assert(acquire(3100) == 98.5 and starts == 2)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "formation-regroup"));
        assertEquals(true, right.evaluate("""
                assert(starts == 1 and cancellations == 0 and brain.status().intent == "follow")
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "formation-independent-route"));
    }

    private ALifeLua formationFollower(int slot) throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local goal
                starts, cancellations = 0, 0
                brain = create("follower-%d", 100,100,0,{
                    start = function(x,y,z) starts=starts+1; goal={x=x,y=y,z=z}; return true end,
                    status = function() return "running" end,
                    cancel = function() cancellations=cancellations+1; return true end,
                })
                local profile = brain.randomProfile()
                assert(profile == "patrol" or profile == "scavenger")
                assert(brain.profile(profile))
                local team = {slot=%d, size=3, members={}}
                local outside = {identity="p:4:101", id=4, playerKey="leader", x=120,y=100,z=0,direction=0}
                function separated(now)
                    team.members[1] = nil
                    return brain.tick(now, observed(100,100,0,0.8,{outside}), 5,nil,nil,nil,nil,nil,nil,team)
                end
                assert(separated(1000).intent == "hold_position" and starts == 0)
                function acquire(now)
                    team.members[1] = {identity="slot:0", alive=true, x=110,y=100,z=0,direction=0}
                    assert(brain.tick(now, observed(100,100,0,0.8,{outside}), 5,nil,nil,nil,nil,nil,nil,team).intent == "follow")
                    assert(goal.x == 107.5 and goal.z == 0)
                    return goal.y
                end
                """.formatted(slot, slot), "formation-fixture");
        return lua;
    }

    @Test void automaticLeaderWaitsUntilTheConnectionFollowerRegroups() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local cancellations = 0
                local brain = create("team-leader", 100,100,0,{
                    start = function() return true end,
                    status = function() return "running" end,
                    cancel = function() cancellations=cancellations+1; return true end,
                })
                local member = {alive=true, x=103,y=100,z=0}
                local team = {slot=0, size=2, members={[2]=member}}
                local function tick(ms)
                    return brain.tick(ms, observed(100,100,0,1), 5,nil,nil,nil,nil,nil,nil,team)
                end
                assert(tick(1000).intent == "patrol")
                member.x = 112
                assert(tick(1200).intent == "hold_position" and cancellations == 1)
                member.x = 108
                assert(tick(2400).intent == "hold_position")
                member.x = 105
                assert(tick(3600).intent == "patrol")
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "connection-leader-regroup"));
    }

    @Test void dialogueRemembersOnlyDeliveredIntroductionsAcrossReconnect() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local known = {}
                local callbacks = {
                    knows=function(key) return known[key] end,
                    remember=function(key) known[key]=true; return true end,
                    start=function() return false end,
                    status=function() return "idle" end,
                    cancel=function() return true end,
                }
                local brain = create("Morgan Reed",100,100,0,callbacks,0,6,0,12,"durable-id")
                local contact = {identity="p:4:17", playerKey="casey", x=103,y=100,z=0}
                local sample = observed(100,100,0,1,{contact})
                assert(brain.talk(sample,"outside") == nil)
                local first = brain.talk(sample,"casey")
                assert(first.target == "p:4:17" and first.stance == "neutral")
                assert(string.find(first.text, "Morgan Reed", 1, true))
                brain.dialogueResult(false)
                assert(not known.casey)
                assert(brain.talk(sample,"casey") ~= nil)
                assert(brain.dialogueResult(true) and known.casey)
                local faction = ProjectALife.Catalog.faction("companions")
                faction.relations.player = "hostile"
                local warning = brain.talk(sample,"casey")
                assert(warning.stance == "hostile" or warning.stance == "careful", warning.stance)
                assert(string.find(warning.text, "Keep your distance", 1, true), warning.text)
                brain.dialogueResult(false)
                faction.relations.player = "neutral"
                brain.close()
                ProjectALife.ActorRegistry.reset()
                local next = create("Morgan Ortega",100,100,0,callbacks,2,6,0,14,"durable-id")
                local reply = next.talk(sample,"casey").text
                assert(string.find(reply, "Good to see you again", 1, true), reply)
                next.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "durable-companion-dialogue"));
    }

    @Test void meleeShoveUsesObservedStaggerForFootworkAndCanRetarget() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local motion, goal, shoved, struck = "idle", nil, nil, nil
                local first = {kind="SERVER_ZOMBIE", zombie=true, identity="z:7:1", id=7,
                    x=101, y=100.5, z=0, targetingActor=true}
                local second = {kind="SERVER_ZOMBIE", zombie=true, identity="z:8:1", id=8,
                    x=100, y=100.5, z=0, targetingActor=true}
                local brain = create("advanced-melee",100.5,100.5,0,{
                    start=function() return false end,
                    startExact=function(x,y,z) goal=x; motion="running"; return true end,
                    cancel=function() motion="idle"; return true end,
                    status=function() return motion end,
                    tacticalRoute=function() return true end,
                    tacticalSight=function() return "clear" end,
                    shove=function(identity) shoved=identity; return true end,
                    melee=function(identity) struck=identity; return true end,
                })
                local function tick(ms,x,contacts,staggered)
                    local sample=observed(x,100.5,0,1,contacts)
                    sample.asleep,sample.onFloor,sample.meleeEquipped=false,false,true
                    sample.staggered=staggered
                    return brain.tick(ms,sample,5)
                end
                assert(tick(1000,100.5,{first}).intent=="melee_shove")
                assert(shoved==first.identity and struck==nil and goal==nil)
                first.staggered=true
                assert(tick(1100,100.5,{first}).intent=="melee_footwork")
                assert(goal==99.5)
                motion="complete"
                assert(tick(1200,100.8,{first,second}).intent=="melee_strike")
                assert(struck==second.identity)
                assert(tick(1300,100.8,{second},true).intent=="melee_staggered")
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-advanced-melee"));
    }

    @Test void meleeEngagementEquipsApproachesStrikesAndYieldsToRetreat() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local motion, pendingReply, equipped = "idle", "running", false
                local strikes, requests, goal = 0, 0, nil
                local zombie = {kind="SERVER_ZOMBIE", zombie=true, identity="z:7:1", id=7,
                    x=103.5, y=100.5, z=0, targetingActor=true}
                local second = {kind="SERVER_ZOMBIE", zombie=true, identity="z:8:1", id=8,
                    x=103.5, y=102.5, z=0}
                local brain = create("melee-lifecycle",100.5,100.5,0,{
                    start=function() motion="running"; return true end,
                    startExact=function(x,y,z)
                        goal={x=x,y=y,z=z}
                        motion="running"
                        return true
                    end,
                    cancel=function() motion="idle"; return true end,
                    status=function() return motion end,
                    tacticalRoute=function() return true end,
                    tacticalSight=function() return "clear" end,
                    outdoor=function(command)
                        assert(command=="melee_equip")
                        requests=requests+1
                        return pendingReply
                    end,
                    melee=function(identity)
                        assert(identity==zombie.identity)
                        strikes=strikes+1
                        return true
                    end,
                })
                local function tick(ms,x,contacts)
                    local sample=observed(x,100.5,0,1,contacts)
                    sample.asleep,sample.onFloor,sample.meleeEquipped=false,false,equipped
                    return brain.tick(ms,sample,5)
                end
                assert(tick(1000,100.5,{zombie}).intent=="melee_equip")
                pendingReply="equipped"
                assert(tick(1100,100.5,{zombie}).intent=="melee_equip" and goal==nil and strikes==0)
                equipped=true
                assert(tick(1200,100.5,{zombie}).intent=="melee_approach")
                assert(goal.x==102.5 and goal.y==100.5 and requests==2)
                assert(tick(1300,102.5,{zombie}).intent=="melee_ready" and strikes==0 and motion=="idle")
                assert(tick(1400,102.5,{zombie}).intent=="melee_strike" and strikes==1)
                local state=tick(1500,102.5,{zombie,second})
                assert(state.intent=="retreat" and strikes==1, state.intent)
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-melee-lifecycle"));
    }

    @Test void autonomousSupplyTripReturnsOnlyAfterObservedRelief() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local motion, goal, request, result = "idle"
                local hasFood = false
                local hungry = {hunger=60,thirst=10,fatigue=10}
                local relieved = {hunger=25,thirst=10,fatigue=10}
                local brain = create("auto-haven-fixture",100,100,0,{
                    start=function(x,y,z) goal={x=x,y=y,z=z}; motion="running"; return true end,
                    startExact=function() return false end,
                    status=function() return motion end,
                    cancel=function() motion="idle"; return true end,
                    scavengeNeed=function(wish) if wish=="food" and not hasFood then return "eat" end end,
                    selfCare=function(wish,safe) return safe and wish=="food" and hasFood end,
                    requestContainer=function(intent) request=intent; return "1" end,
                    containerResult=function() return result end,
                    cancelContainer=function() end,
                })
                assert(brain.configureHaven({x=110,y=100,z=0}))
                local view={sample="1",containers={{id="7",revision="2",x=100,y=100,z=0,
                    explored=true,contentsComplete=true,items={{id="8",type="Base.CannedCornOpen",use="eat"}}}}}
                local function tick(now,x,needs,world)
                    return brain.tick(now, observed(x,100,0,1), 5, 10, 1, 0, 12, needs, world)
                end
                assert(tick(1000,100,hungry,view).intent=="scavenge_supplies")
                assert(request=="take 7 2 8" and brain.status().autonomousRoutine=="scavenge")
                result={operation="1",status="applied"}
                hasFood=true
                tick(1100,100,hungry)
                assert(brain.status().routine=="none", "loot alone must not trigger the return")
                tick(1200,100,nil)
                assert(brain.status().routine=="none", "missing needs must not imply relief")
                local state
                for now=1300,1900,100 do state=tick(now,100,relieved) end
                assert(state.intent=="activity_haven" and goal.x==110)
                assert(brain.status().autonomousRoutine=="return_base")
                motion="complete"
                for now=2000,3900,100 do state=tick(now,109,relieved) end
                assert(state.intent=="haven_idle" and brain.status().autonomousRoutine=="haven_idle",
                    state.intent .. " / " .. brain.status().autonomousRoutine .. " / " .. brain.status().routineResult)
                assert(brain.order("hold",{x=109,y=100,z=0}))
                assert(tick(4000,109,relieved).intent=="hold_position")
                assert(brain.status().autonomousRoutine=="none")
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-autonomous-supply-trip"));
    }

    @Test void havenRoutinesUseObservedMovementAndRespectInterruption() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local goal, motion, cancellations = nil, "idle", 0
                local brain = create("haven-fixture",100,100,0,{
                    start = function(x,y,z) goal={x=x,y=y,z=z}; motion="running"; return true end,
                    status = function() return motion end,
                    cancel = function() motion="idle"; cancellations=cancellations+1; return true end,
                })
                local anchor = {x=110,y=100,z=0}
                assert(not brain.routine("return_base",anchor))
                brain.tick(1000, observed(100,100,0,1), 5)
                assert(not brain.routine("fish",anchor))
                assert(brain.routine("return_base",anchor))
                local state = brain.tick(1100, observed(100,100,0,1), 5)
                assert(state.intent == "activity_haven" and state.module == "activity")
                assert(goal.x == 110 and goal.y == 100 and goal.z == 0)
                local before = cancellations
                local partial = observed(102,100,0,1)
                partial.complete = false
                brain.tick(1200, partial, 5)
                assert(cancellations == before + 1 and motion == "idle")
                assert(brain.tick(1300, observed(102,100,0,1), 5).intent == "activity_haven")
                motion = "complete"
                local arrived = false
                for now=1400,3400,100 do
                    local state = brain.tick(now, observed(109,100,0,1), 5)
                    arrived = arrived or state.intent == "haven_arrived"
                end
                assert(arrived and brain.status().routineResult == "done")
                assert(brain.routine("haven_idle",anchor))
                assert(brain.tick(3500, observed(109,100,0,1), 5).intent == "haven_idle")
                assert(brain.order("hold", {x=109,y=100,z=0}))
                assert(brain.tick(3600, observed(109,100,0,1), 5).intent == "hold_position")
                assert(brain.status().routineResult == "cancelled")
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "headless-haven-routines"));
    }

    @Test void outdoorRoutinesUseTheActivityModuleAndWaitForServerResults() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local result, requested, motion = nil, nil, "idle"
                local brain = create("outdoor-fixture",100,100,0,{
                    start=function() motion="running"; return true end,
                    startExact=function(x,y,z) assert(x==104 and y==100 and z==0); motion="running"; return true end,
                    status=function() return motion end,
                    cancel=function() motion="idle"; return true end,
                    outdoor=function(kind, x, y, z, seq)
                        assert(x==104 and y==100 and z==0 and seq > 0)
                        requested=kind
                        return result or "running"
                    end,
                    cancelOutdoor=function() requested=nil end,
                })
                local post={x=104,y=100,z=0}
                brain.tick(1000, observed(100,100,0,1),5)
                assert(brain.routine("fish",post))
                local state=brain.tick(1100, observed(100,100,0,1),5)
                assert(state.intent=="activity_fish" and state.module=="activity" and requested==nil)
                motion="complete"
                for now=1200,2600,50 do brain.tick(now, observed(104,100,0,1),5) end
                assert(requested=="fish" and brain.status().routineResult=="none")
                result="caught"
                for now=2650,3300,50 do brain.tick(now, observed(104,100,0,1),5) end
                assert(brain.status().routineResult=="caught" and requested==nil)
                result=nil
                assert(brain.routine("hunt",post))
                assert(brain.tick(3400, observed(104,100,0,1),5).intent=="hunting" and requested=="hunt")
                local uncertain=observed(104,100,0,1)
                uncertain.complete=false
                brain.tick(3500,uncertain,5)
                assert(brain.status().routineResult=="interrupted" and requested==nil)
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-outdoor-routines"));
    }

    @Test void fortificationUsesTheSurveyedPostAndWaitsForConstructionResult() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local operation, work, motion, survey = nil, nil, "idle", "running"
                local reply = "running"
                local brain = create("fortification-fixture",100,100,0,{
                    start=function() motion="running"; return true end,
                    startExact=function(x,y,z)
                        assert(x==103.5 and y==100.5 and z==0)
                        motion="running"
                        return true
                    end,
                    status=function() return motion end,
                    cancel=function() motion="idle"; return true end,
                    outdoor=function(kind, x, y, z, seq)
                        assert(x==104.5 and y==100.5 and z==0 and seq > 0)
                        operation = operation or seq
                        assert(seq==operation)
                        if kind=="survey" then return survey end
                        assert(kind=="fortify")
                        work=kind
                        return reply
                    end,
                    cancelOutdoor=function() work=nil end,
                })
                brain.tick(1000, observed(100,100,0,1),5)
                assert(brain.routine("fortify",{x=104.5,y=100.5,z=0}))
                assert(brain.tick(1100, observed(100,100,0,1),5).intent=="fortify_survey" and work==nil)
                survey="window 103 100"
                assert(brain.tick(1500, observed(100,100,0,1),5).intent=="fortify" and work==nil)
                motion="complete"
                for now=1600,2700,50 do brain.tick(now, observed(103.5,100.5,0,1),5) end
                assert(work=="fortify" and brain.status().routineResult=="none")
                reply="built"
                for now=2750,3300,50 do brain.tick(now, observed(103.5,100.5,0,1),5) end
                assert(brain.status().routineResult=="built" and work==nil)
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-fortification"));
    }

    @Test void autonomousExplorationChoosesALowerLandingAndYieldsToHold() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local scans, attempts, cancellations = 0, {}, 0
                local motion = "idle"
                local brain = create("downstairs-fixture",100,100,1,{
                    start=function() return false end,
                    startExact=function(x,y,z)
                        if z ~= 0 then return false end
                        attempts[#attempts+1] = x
                        if x == 102.5 then return false end
                        motion = "running"
                        return true
                    end,
                    downstairsLandings=function()
                        scans=scans+1
                        return {{x=104.5,y=100.5,z=0},{x=102.5,y=100.5,z=0}}
                    end,
                    status=function() return motion end,
                    cancel=function() motion="idle"; cancellations=cancellations+1; return true end,
                })
                brain.tick(1000, observed(100,100,1,1),5)
                brain.tick(8999, observed(100,100,1,1),5)
                assert(scans==0)
                local state=brain.tick(9000, observed(100,100,1,1),5)
                assert(state.intent=="explore_downstairs")
                assert(scans==1 and attempts[1]==102.5 and attempts[2]==104.5)
                assert(brain.tick(9100, observed(100,100,1,1),5).intent=="explore_downstairs")
                assert(brain.order("hold", {x=100,y=100,z=1}))
                brain.tick(9200, observed(100,100,1,1),5)
                assert(cancellations==1 and scans==1)
                assert(brain.order("resume"))
                brain.tick(10000, observed(100,100,1,1),5)
                assert(scans==1, "interrupted landings must respect the retry interval")
                assert(brain.tick(41000, observed(100,100,1,1),5).intent=="explore_downstairs")
                assert(scans==2)
                motion = "complete"
                brain.tick(41200, observed(104.5,100.5,0,1),5)
                brain.tick(72000, observed(104.5,100.5,0,1),5)
                assert(scans==2, "ground floor exploration must not scan for basement stairs")
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-downstairs-exploration"));
    }

    @Test void detachedVehicleRoutineWaitsForAuthorityAndSuppressesWalkingWhileSeated() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local seated, operation, reply, walks = false, nil, "running", 0
                local brain = create("vehicle-fixture",100,100,0,{
                    start=function() walks=walks+1; return false end,
                    status=function() return "idle" end,
                    cancel=function() return true end,
                    vehicleSeated=function() return seated end,
                    outdoor=function(kind, x, y, z, seq)
                        assert(z==0 and seq>0)
                        operation=kind
                        return reply
                    end,
                })
                local function advance(first, last)
                    for now=first,last,50 do brain.tick(now, observed(100,100,0,1),5) end
                end
                advance(1000,1000)
                assert(brain.routine("vehicle_enter",{x=101.5,y=100.5,z=0}))
                advance(1050,1400)
                assert(operation=="vehicle_enter" and brain.status().routineResult=="none")
                seated, reply, walks = true, "boarded", 0
                advance(1450,1850)
                assert(brain.status().routineResult=="boarded")
                reply="running"
                assert(brain.routine("vehicle_drive",{x=106.5,y=100.5,z=0}))
                advance(1900,2250)
                assert(operation=="vehicle_drive" and walks==0)
                reply="failed"
                advance(2300,2550)
                assert(brain.status().routineResult=="failed")
                reply="exited"
                assert(brain.routine("vehicle_exit",{x=100.5,y=100.5,z=0}))
                advance(2600,2950)
                assert(operation=="vehicle_exit" and brain.status().routineResult=="exited")
                brain.close()
                assert(#caught==0, table.concat(caught, " | "))
                return true
                """, "headless-vehicle"));
    }

    @Test void fullLoopCancelsOrdersAndSettlesFailedRoutes() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local status, cancellations, starts = "idle", 0, 0
                local brain = create("bot",100,100,0,{
                    start = function() starts=starts+1; status="running"; return true end,
                    status = function() return status end,
                    cancel = function() cancellations=cancellations+1; status="failed"; return true end,
                })
                local state = brain.tick(1000, observed(100,100,0,0.4), 5)
                local first = state.action
                assert(first.status == "running")
                status = "failed"
                state = brain.tick(1200, observed(100,100,0,0.4), 5)
                assert(first.status == "failed" and state.kind == "idle")
                assert(starts == 1)
                state = brain.tick(20000, observed(100,100,0,0.4), 5)
                assert(state.kind == "movement" and starts == 2)
                local second = state.action
                assert(brain.order("hold",{x=100,y=100,z=0},nil))
                assert(second.status == "cancelled" and cancellations == 1)
                state = brain.tick(20200, observed(100,100,0,0.4), 5)
                assert(state.kind == "idle" and state.intent == "hold_position")
                assert(starts == 2)
                local endurance = ProjectALife.Endurance.snapshot("bot")
                assert(endurance.value == endurance.maximum * 0.4)
                brain.close()
                assert(ProjectALife.Watchdog.bindings.bot == nil)
                assert(ProjectALife.DecisionLoop.states.bot == nil)
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "full-loop-order-and-failure-test"));
    }

    @Test void rejectedPatrolGoalAdvancesUpstreamPatrolPoint() throws Exception {
        var lua = runtime();
        captureProtectedErrors(lua);
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/DecisionRuntime"
                local first, second
                local brain = create("bot",100,100,0,{
                    start = function(x,y,z)
                        if first == nil then first={x=x,y=y}; return false end
                        second={x=x,y=y}; return true
                    end,
                    status = function() return "running" end,
                    cancel = function() return true end,
                })
                local state = brain.tick(1000, observed(100,100,0,1), 5)
                assert(state.kind == "idle" and first ~= nil)
                state = brain.tick(3100, observed(100,100,0,1), 5)
                assert(state.kind == "movement" and second ~= nil)
                assert(first.x ~= second.x or first.y ~= second.y)
                brain.close()
                assert(#caught == 0, table.concat(caught, " | "))
                return true
                """, "full-loop-rejected-patrol-test"));
    }

    private ALifeLua runtime() throws Exception {
        return new ALifeLua(Path.of(System.getProperty("pz.it.home"), "stdlib.lua"));
    }

    // Upstream modules use pcall when probing shell APIs. A successful decision must
    // also avoid recurring protected-call failures, which native Kahlua logs.
    private void captureProtectedErrors(ALifeLua lua) throws Exception {
        lua.evaluate("""
                local original = pcall
                caught = {}
                local function report(...)
                    if not select(1, ...) then
                        caught[#caught+1] = tostring(select(2,...)) .. " :: " .. tostring(select(3,...))
                    end
                    return ...
                end
                pcall = function(...) return report(original(...)) end
                function observed(x,y,z,endurance,contacts)
                    return {x=x,y=y,z=z,health=1,endurance=endurance,alive=true,
                        complete=true,contacts=contacts or {},generation="7"}
                end
                """, "capture-protected-errors");
    }

    @Test void bundledOrderModuleControlsHeadlessDecision() throws Exception {
        var lua = runtime();
        lua.require("HeadlessNPC/Bootstrap");
        assertEquals(true, lua.evaluate("""
                local create = require "HeadlessNPC/Bootstrap"
                local decide = create("bot")
                local move = decide(1000, 10, 11, 0, 14, 15, 0)
                assert(move.kind == "moving" and move.intent == "move")
                assert(move.target.x == 14 and move.target.y == 15 and move.target.z == 0)
                local hold = decide(2000, 14, 15, 0, nil, nil, 0)
                assert(hold.kind == "idle" and hold.intent == "hold_position")
                assert(hold.cooldownUntilMs == 3000)
                ProjectALife.ModuleRegistry.setEnabled("orders", false)
                assert(decide(3000, 10, 11, 0, 14, 15, 0) == nil)
                return true
                """, "headless-orders-test"));
    }

    @Test void nativeForkRejectsStaleOrdersAndUsesFollowDistance() throws Exception {
        var lua = runtime();
        lua.require("ProjectALife/Behaviours/ALifeModuleOrders");
        assertEquals(true, lua.evaluate("""
                local registry = ProjectALife.ModuleRegistry
                local actor = {uid = "bot", generation = 3, memory = {}}
                local shell = {getX = function() return 0 end, getY = function() return 0 end}
                local order = {generation = 2, kind = "follow"}
                local context = { now = 100, orders = {bot = order},
                    orderedTarget = function() return {x = 10, y = 0, z = 0} end,
                    startMovement = function(_, _, _, _, options) return options end }
                assert(registry.evaluate("decision", actor, shell, context) == nil)
                order.generation = 3
                order.untilMs = 100
                assert(registry.evaluate("decision", actor, shell, context) == nil)
                assert(context.orders.bot == nil)
                order.untilMs = nil
                context.orders.bot = order
                local result = registry.evaluate("decision", actor, shell, context)
                assert(result.pace == "run" and result.followCatchup == true)
                context.orderedTarget = function() return {x = 2, y = 0, z = 0} end
                assert(registry.evaluate("decision", actor, shell, context).pace == "walk")
                return true
                """, "upstream-orders-test"));
    }

    @Test void patrolRestAndNeedsAlgorithmsExecuteFromFork() throws Exception {
        var lua = runtime();
        lua.require("ProjectALife/Behaviours/ALifeModulePatrolRest");
        lua.require("ProjectALife/Companions/ALifeCompanionRules");
        assertEquals(true, lua.evaluate("""
                local rest = ProjectALife.ModulePatrolRest
                local due, reason = rest.due(1, 100, false, 0)
                assert(not due and reason == "fight_fresh")
                due, reason = rest.due(4, nil, false, 0)
                assert(due and reason == "scheduled")
                assert(math.abs(rest.lengthHours(0) - 20/60) < 0.0001)
                local needs = ProjectALife.CompanionRules
                local state = { needs = { hunger = 50, thirst = 45, fatigue = 60, stress = 25, atHours = 1 } }
                local next = needs.needsAt(state, 3, false)
                assert(next.hunger == 58 and next.thirst == 58 and next.fatigue == 69 and next.stress == 7)
                assert(needs.needWish(next) == "drink")
                local sleeping = needs.needsAt(state, 3, true)
                assert(sleeping.fatigue == 32)
                return true
                """, "upstream-algorithms-test"));
    }

    @Test void isolatedAndMissingModulesAreExplicit() throws Exception {
        var first = runtime();
        var second = runtime();
        first.require("HeadlessNPC/Bootstrap");
        assertEquals(true, second.evaluate("return ProjectALife == nil", "isolation-test"));
        assertThrows(java.io.IOException.class, () -> first.require("../ProjectALife"));
        assertThrows(java.io.IOException.class, () -> first.require("ProjectALife/Missing"));
    }
}
