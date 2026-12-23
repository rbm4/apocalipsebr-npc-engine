require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Stuck = {
    settings = {
        moveSquared = 0.12,
        activeMs = 1500,
        rangedHeldMs = 2200,
        rangedCadenceMs = 750,
        rangedMinDistance = 1.15,
        fenceSightTiles = 12,
        meleeHeldMs = 4500,
        meleeVaultMs = 2500,
        meleeVaultGapMs = 3000,
        meleeVaultCrowd = 2,
        meleeMaxDistance = 7,
        ignoreMs = 9000,
        ignoreRadius = 5,
        ignoreLimit = 24,
        logHeldMs = 8000,
        logGapMs = 10000,
        scanRadius = 12,
        scanLimit = 40,
        pinnedHeldMs = 2000,
        pinnedOwnerTiles = 12,
        releaseMs = 1500,
        releaseTiles = 3,
        ghostIgnoreMs = 4000,
        ghostGraceMs = 6000,
        dryWaitMs = 1500,
        realPickIgnoreMs = 2000,
        dryGapMs = 2500,
    },
    rows = {},
    metrics = { held = 0, rangedShots = 0, rangedHolds = 0, rangedNoLine = 0, meleeVaults = 0, meleeGiveUps = 0,
        meleeIgnored = 0, logged = 0, pinnedAsks = 0, pinnedYes = 0, rangedReleased = 0, ghostDrops = 0,
        drySwitches = 0, dryMelee = 0, dryDisengage = 0, quietSkips = 0, realPickIgnores = 0, dryResets = 0, dryEquips = 0, fireFirst = 0 },
}
ProjectALife.EdgeStuck = Stuck

function Stuck.reset()
    Stuck.rows = {}
    for name in pairs(Stuck.metrics) do Stuck.metrics[name] = 0 end
end

function Stuck.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Stuck.nowMs()
    local combat = ProjectALife.Combat
    if combat ~= nil and type(combat.nowMs) == "function" then return combat.nowMs() end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Stuck.rowFor(shell, now)
    local rec = Stuck.rows[shell]
    if rec == nil then
        rec = { x = nil, y = nil, sinceMs = now, activeMs = now, nextShotMs = 0, nextVaultMs = 0, nextLogMs = 0 }
        Stuck.rows[shell] = rec
    end
    return rec
end

function Stuck.track(shell, phase, now)
    local rec = Stuck.rowFor(shell, now)
    local x, y = shell:getX(), shell:getY()
    if rec.x == nil or (x - rec.x) ^ 2 + (y - rec.y) ^ 2 > Stuck.settings.moveSquared then
        rec.x, rec.y, rec.sinceMs = x, y, now
    end
    if phase == "aim" or phase == "windup" or phase == "recovery" or phase == "reload" or phase == "reload_rack"
            or phase == "unjam" or phase == "jammed" or phase == "draw" or phase == "switch" or phase == "cycle_action" then
        rec.activeMs = now
    end
    if rec.dryWeapon ~= nil and Stuck.on("npcfire2_dry_reset") then Stuck.dryReset(rec) end
    return rec
end

function Stuck.dryReset(rec)
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.currentAmmo) ~= "function" or combat.currentAmmo(rec.dryWeapon) <= 0 then return false end
    rec.dryWeapon, rec.dryAtMs, rec.dryLastMs = nil, nil, nil
    Stuck.metrics.dryResets = Stuck.metrics.dryResets + 1
    return true
end

function Stuck.heldFor(rec, now)
    local still = now - rec.sinceMs
    local idle = now - rec.activeMs
    if still < idle then return still end
    return idle
end

function Stuck.heldMs(shell)
    local rec = shell ~= nil and Stuck.rows[shell] or nil
    if rec == nil then return 0 end
    return Stuck.heldFor(rec, Stuck.nowMs())
end

function Stuck.zombiesNear(shell, radius, limit)
    local out, count = {}, 0
    if type(getCell) ~= "function" then return out, count end
    local cell = getCell()
    local list = cell ~= nil and cell:getZombieList() or nil
    if list == nil then return out, count end
    local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    local r2 = radius * radius
    for index = 0, list:size() - 1 do
        local zombie = list:get(index)
        if zombie ~= nil and math.abs(zombie:getZ() - sz) < 0.5 and zombie:isDead() ~= true then
            local dx, dy = zombie:getX() - sx, zombie:getY() - sy
            if dx * dx + dy * dy <= r2 then
                local data = zombie:getModData()
                if not (type(data) == "table" and data.ProjectALifeUID ~= nil)
                        and not (ProjectALife.ForeignAllies ~= nil and ProjectALife.ForeignAllies.is(zombie)) then
                    count = count + 1
                    if count <= limit then out[count] = zombie end
                end
            end
        end
    end
    return out, count
end

function Stuck.fenceLine(shell, target, distance)
    if distance == nil or distance > Stuck.settings.fenceSightTiles then return false end
    local lof = ProjectALife.LineOfFire
    if lof == nil or type(lof.hasClearBoundary) ~= "function" then return false end
    if math.abs(shell:getZ() - target:getZ()) >= 0.4 then return false end
    local ok, clear = pcall(lof.hasClearBoundary, shell, target)
    return ok and clear == true
end

function Stuck.shotLine(shell, target, weapon, distance)
    local combat = ProjectALife.Combat
    local clear = combat.clearAttackLine(shell, target, weapon)
    if clear == true then return true end
    if Stuck.fenceLine(shell, target, distance) then
        local control = ProjectALife.FireControl
        if control ~= nil and type(control.allyBlocks) == "function" then
            local sx, sy, sz = combat.xyzOf(shell)
            local tx, ty = combat.xyOf(target)
            if sx ~= nil and tx ~= nil and control.allyBlocks(shell, sx, sy, tx, ty, sz) then return false end
        end
        return true
    end
    return false
end

function Stuck.fireRanged(actor, shell, target, weapon, aim, rec, now, distance)
    local combat = ProjectALife.Combat
    if rec.released == true and Stuck.on("npcfire2_release_quiet") then
        Stuck.metrics.quietSkips = Stuck.metrics.quietSkips + 1
        return nil
    end
    local metrics = Stuck.metrics
    if combat.currentAmmo(weapon) <= 0 then return nil end
    local data = combat.dataOf(shell)
    if data ~= nil and now < (tonumber(data.ProjectALifeHoldFireUntilMs) or 0) then return nil end
    local jamming = ProjectALife.WeaponJamming
    if jamming ~= nil and type(jamming.isJammed) == "function" and jamming.isJammed(weapon) == true then return nil end
    if distance == nil or distance < Stuck.settings.rangedMinDistance then return nil end
    if distance > combat.engagementReach(weapon, shell, target, distance) then return nil end
    if not Stuck.shotLine(shell, target, weapon, distance) then
        metrics.rangedNoLine = metrics.rangedNoLine + 1
        return nil
    end
    if combat.pathRequests[shell] ~= nil or combat.pathLive(shell) then
        combat.cancelPath(shell)
        combat.pathRequests[shell] = nil
    end
    combat.faceTarget(shell, target)
    if rec.readyShown ~= true then
        rec.readyShown = true
        local animations = ProjectALife.Animations
        if animations ~= nil and type(combat.readyPresetFor) == "function" then
            pcall(animations.apply, shell, combat.readyPresetFor(shell, weapon, target))
        end
    end
    if now < rec.nextShotMs or combat.strikeHeld(actor, shell, target, now) or not combat.muzzleOnTarget(shell, target) then
        metrics.rangedHolds = metrics.rangedHolds + 1
        return Stuck.release(rec, now, distance)
    end
    local weapons = ProjectALife.Weapons
    local interval = weapons ~= nil and type(weapons.fireIntervalMs) == "function"
        and tonumber(weapons.fireIntervalMs(weapon)) or 0
    rec.nextShotMs = now + math.max(Stuck.settings.rangedCadenceMs, interval or 0)
    local before = combat.metrics.shots or 0
    pcall(combat.resolveAttack, actor, shell, target, false, "Shot")
    if (combat.metrics.shots or 0) > before then
        aim.hasFired = true
        rec.holdSinceMs = nil
        metrics.rangedShots = metrics.rangedShots + 1
        return "fired"
    end
    return Stuck.release(rec, now, distance)
end

function Stuck.release(rec, now, distance)
    if not Stuck.on("npcfire_edge_release") then return "hold" end
    if rec.released ~= true then
        local settings = Stuck.settings
        rec.holdSinceMs = rec.holdSinceMs or now
        if (tonumber(distance) or 0) > settings.releaseTiles and now - rec.holdSinceMs < settings.releaseMs then
            return "hold"
        end
        rec.released = true
        Stuck.metrics.rangedReleased = Stuck.metrics.rangedReleased + 1
    end
    return nil
end

function Stuck.ghostTarget(actor, shell, target, picked, now)
    if target == nil or not Stuck.on("npcfire_ghost_target") then return false end
    local combat = ProjectALife.Combat
    if combat.kindOf(target) ~= "actor" then return false end
    local data = combat.dataOf(target)
    local uid = data ~= nil and data.ProjectALifeUID or nil
    local ghost = type(uid) ~= "string"
    if ghost and data ~= nil and now - (tonumber(data.ProjectALifeSpawnedAtMs) or -1e12) < Stuck.settings.ghostGraceMs then
        ghost = false
    end
    if not ghost and picked ~= "zombie" then return false end
    Stuck.metrics.ghostDrops = Stuck.metrics.ghostDrops + 1
    local perception = ProjectALife.Perception
    if ghost and perception ~= nil and type(perception.ignore) == "function" and type(actor) == "table" then
        perception.ignore(actor.uid, target, Stuck.settings.ghostIgnoreMs)
    elseif not ghost and perception ~= nil and type(perception.ignore) == "function" and type(actor) == "table"
            and Stuck.on("npcfire2_real_pick") then
        Stuck.metrics.realPickIgnores = Stuck.metrics.realPickIgnores + 1
        perception.ignore(actor.uid, target, Stuck.settings.realPickIgnoreMs)
        if type(perception.markPickOnly) == "function" then perception.markPickOnly(actor.uid, target) end
    end
    return true
end

function Stuck.dryGun(shell, weapon, now)
    if shell == nil or weapon == nil or not Stuck.on("npcfire_empty_switch") then return nil end
    local combat = ProjectALife.Combat
    if not combat.isRanged(weapon) or combat.currentAmmo(weapon) > 0 then return nil end
    local rec = Stuck.rowFor(shell, now)
    if rec.dryWeapon == weapon and Stuck.on("npcfire2_dry_reset") and now - (rec.dryLastMs or now) > Stuck.settings.dryGapMs then
        rec.dryWeapon, rec.dryAtMs = nil, nil
        Stuck.metrics.dryResets = Stuck.metrics.dryResets + 1
    end
    rec.dryLastMs = now
    if rec.dryWeapon ~= weapon then rec.dryWeapon, rec.dryAtMs = weapon, now end
    if now - rec.dryAtMs < Stuck.settings.dryWaitMs then return nil end
    rec.dryWeapon, rec.dryAtMs = nil, nil
    local weapons, metrics = ProjectALife.Weapons, Stuck.metrics
    if weapons == nil or type(weapons.select) ~= "function" then return nil end
    local other = type(weapons.bestReloadableRanged) == "function"
        and weapons.bestReloadableRanged(shell, Stuck.on("npcfire2_dry_pick") and weapon or nil) or nil
    if other ~= nil and other ~= weapon and weapons.select(shell, other, weapons.slot(other) or "primary") then
        metrics.drySwitches = metrics.drySwitches + 1
        Stuck.equip(shell)
        return "switched"
    end
    local melee = type(weapons.bestMelee) == "function" and weapons.bestMelee(shell) or nil
    if melee ~= nil and weapons.select(shell, melee, weapons.slot(melee) or "melee") then
        metrics.dryMelee = metrics.dryMelee + 1
        Stuck.equip(shell)
        return "melee"
    end
    metrics.dryDisengage = metrics.dryDisengage + 1
    return "dry"
end

function Stuck.equip(shell)
    if not Stuck.on("npcfire2_dry_pick") then return false end
    local animations = ProjectALife.Animations
    if animations == nil or type(animations.setCombatHold) ~= "function" then return false end
    local ok = pcall(animations.setCombatHold, shell, true)
    if ok then Stuck.metrics.dryEquips = Stuck.metrics.dryEquips + 1 end
    return ok
end

function Stuck.ignoreCluster(actor, shell, target, now)
    local perception = ProjectALife.Perception
    if perception == nil or type(perception.ignore) ~= "function" or type(actor) ~= "table" then return 0 end
    local list = Stuck.zombiesNear(shell, Stuck.settings.ignoreRadius, Stuck.settings.ignoreLimit)
    local count = 0
    for _, zombie in ipairs(list) do
        perception.ignore(actor.uid, zombie, Stuck.settings.ignoreMs)
        count = count + 1
    end
    if target ~= nil then perception.ignore(actor.uid, target, Stuck.settings.ignoreMs) end
    Stuck.metrics.meleeIgnored = Stuck.metrics.meleeIgnored + count
    return count
end

function Stuck.newFight(shell, target, now, ranged)
    local rec = Stuck.rowFor(shell, now)
    local fresh = rec.gaveUpAtMs ~= nil or (rec.fightTarget ~= nil and rec.fightTarget ~= target)
    rec.fightTarget, rec.gaveUpAtMs = target, nil
    if not fresh or ranged then return false end
    rec.x, rec.y, rec.sinceMs, rec.activeMs = shell:getX(), shell:getY(), now, now
    Stuck.metrics.fightResets = (Stuck.metrics.fightResets or 0) + 1
    return true
end

function Stuck.gaveUp(actor, target, rec, now)
    if not Stuck.on("glassloop_fix") then return false end
    rec.gaveUpAtMs = now
    if Stuck.on("glassloop_skip_contacts") then Stuck.skipContacts(actor, target, now) end
    return true
end

function Stuck.skipContacts(actor, target, now)
    local combat, investigation, movement = ProjectALife.Combat, ProjectALife.Investigation, ProjectALife.Movement
    if type(actor) ~= "table" or combat == nil or type(combat.kindOf) ~= "function" then return false end
    if combat.kindOf(target) ~= "zombie" then return false end
    if investigation == nil or type(investigation.dropContacts) ~= "function" or movement == nil then return false end
    local holdMs = tonumber(movement.goalRefusalMs)
    if holdMs == nil then return false end
    investigation.dropContacts(actor.uid, target, now + holdMs)
    Stuck.metrics.contactsDropped = (Stuck.metrics.contactsDropped or 0) + 1
    return true
end

function Stuck.meleeStep(actor, shell, target, aim, rec, reason, now, distance, held)
    local settings, metrics = Stuck.settings, Stuck.metrics
    if reason == "ready" then return nil end
    if distance == nil or distance > settings.meleeMaxDistance then return nil end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.isBusy) == "function" and traversal.isBusy(shell) then return nil end
    local gate = Stuck.on("core_edgestuck_scan_gate")
    local list, crowd = nil, 0
    if not gate then list, crowd = Stuck.zombiesNear(shell, settings.ignoreRadius, settings.ignoreLimit) end
    if held >= settings.meleeVaultMs and now >= rec.nextVaultMs
            and traversal ~= nil and type(traversal.try) == "function" then
        if gate then list, crowd = Stuck.zombiesNear(shell, settings.ignoreRadius, settings.ignoreLimit) end
        if crowd <= settings.meleeVaultCrowd then
            rec.nextVaultMs = now + settings.meleeVaultGapMs
            local combat = ProjectALife.Combat
            local goal = combat.position(target)
            if goal ~= nil then
                metrics.meleeVaults = metrics.meleeVaults + 1
                pcall(traversal.try, shell, goal, aim.noClimb == true)
                if traversal.isBusy(shell) then return "vault" end
            end
        end
    end
    if held >= settings.meleeHeldMs then
        metrics.meleeGiveUps = metrics.meleeGiveUps + 1
        Stuck.ignoreCluster(actor, shell, target, now)
        Stuck.gaveUp(actor, target, rec, now)
        return "abort"
    end
    return nil
end

function Stuck.note(actor, shell, target, weapon, phase, reason, distance, held, now, rec, ranged, did)
    local settings = Stuck.settings
    if held < settings.logHeldMs or now < rec.nextLogMs then return end
    local _, crowd = Stuck.zombiesNear(shell, settings.scanRadius, settings.scanLimit)
    if crowd <= 0 and not Stuck.on("core_edgestuck_scan_gate") then return end
    rec.nextLogMs = now + settings.logGapMs
    if crowd <= 0 then return end
    Stuck.metrics.logged = Stuck.metrics.logged + 1
    print("[ALIFE-EDGE] held uid=" .. tostring(type(actor) == "table" and actor.uid or "?")
        .. " ms=" .. math.floor(held) .. " phase=" .. tostring(phase) .. " reason=" .. tostring(reason)
        .. " dist=" .. string.format("%.1f", tonumber(distance) or -1)
        .. " zombies=" .. crowd .. " kind=" .. (ranged and "ranged" or "melee") .. " did=" .. tostring(did or "-"))
end

Stuck.fireFirstData = { row = "zfire_first", idleMs = 3000 }

function Stuck.fireFirst(shell, target, weapon, rec, now)
    if not Stuck.on(Stuck.fireFirstData.row) then return false end
    local combat = ProjectALife.Combat
    if weapon == nil or not combat.isRanged(weapon) or combat.currentAmmo(weapon) <= 0 then return false end
    if type(combat.fightsZombie) ~= "function" or combat.fightsZombie(target) ~= true then return false end
    return now - (tonumber(rec.activeMs) or now) >= Stuck.fireFirstData.idleMs
end

function Stuck.step(actor, shell, target, weapon, aim, phase, inPosition, reason, distance, now)
    if shell == nil or target == nil or type(aim) ~= "table" then return nil end
    local combat = ProjectALife.Combat
    if Stuck.on("glassloop_fix") then Stuck.newFight(shell, target, now, weapon ~= nil and combat.isRanged(weapon)) end
    local rec = Stuck.track(shell, phase, now)
    if phase ~= "approach" and phase ~= "cover" and phase ~= "reposition" and phase ~= "kite" then
        rec.readyShown = nil
        rec.released, rec.holdSinceMs = nil, nil
        return nil
    end
    local held = Stuck.heldFor(rec, now)
    if held < Stuck.settings.rangedHeldMs and Stuck.fireFirst(shell, target, weapon, rec, now) then
        held = Stuck.settings.rangedHeldMs
        Stuck.metrics.fireFirst = Stuck.metrics.fireFirst + 1
    end
    if held < Stuck.settings.rangedHeldMs then
        rec.released, rec.holdSinceMs = nil, nil
        return nil
    end
    Stuck.metrics.held = Stuck.metrics.held + 1
    local ranged = weapon ~= nil and combat.isRanged(weapon)
    local verdict
    if ranged and Stuck.on("edgestuck_ranged") then
        verdict = Stuck.fireRanged(actor, shell, target, weapon, aim, rec, now, distance)
    elseif not ranged and Stuck.on("edgestuck_melee") and held >= Stuck.settings.meleeVaultMs then
        verdict = Stuck.meleeStep(actor, shell, target, aim, rec, reason, now, distance, held)
    end
    Stuck.note(actor, shell, target, weapon, phase, reason, distance, held, now, rec, ranged, verdict)
    return verdict
end

function Stuck.pinnedFire(shell, owner, zombieDistance, ownerDistance)
    local metrics = Stuck.metrics
    metrics.pinnedAsks = metrics.pinnedAsks + 1
    if shell == nil or not Stuck.on("edgestuck_companion") then return false end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.weaponFor) ~= "function" then return false end
    local ok, weapon = pcall(combat.weaponFor, shell)
    if not ok or weapon == nil or not combat.isRanged(weapon) or combat.currentAmmo(weapon) <= 0 then return false end
    local settings = Stuck.settings
    local near = ownerDistance ~= nil and ownerDistance <= settings.pinnedOwnerTiles
    local held = Stuck.heldMs(shell) >= settings.pinnedHeldMs
    if not near and not held then return false end
    local reached, reach = pcall(combat.engagementReach, weapon, shell, nil, zombieDistance)
    if reached and zombieDistance ~= nil and tonumber(reach) ~= nil and zombieDistance > reach then return false end
    metrics.pinnedYes = metrics.pinnedYes + 1
    return true
end

return Stuck
