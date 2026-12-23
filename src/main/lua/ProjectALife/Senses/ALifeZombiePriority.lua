require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Z = {
    row = "zombie_priority",
    data = {
        closeTiles = 4,
        groupTiles = 7,
        groupCount = 3,
        meleeTiles = 2,
        meleeSlack = 1,
        nearerMargin = 0.75,
        releaseSlack = 1.5,
        shotMs = 2500,
        shotCloseTiles = 2.5,
        swapRatio = 0.6,
        lostSightMs = 1500,
        staleMs = 3000,
        memoryMs = 12000,
        sightChecks = 6,
        sweepAt = 96,
    },
    claims = {},
    count = 0,
    melee = {},
    metrics = { claimed = 0, kept = 0, released = 0, committed = 0, releasedBy = {} },
}
ProjectALife.ZombiePriority = Z

function Z.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Z.row) == true
end

function Z.forget(uid)
    if uid == nil then return end
    if Z.claims[uid] ~= nil then
        Z.claims[uid] = nil
        Z.count = Z.count - 1
    end
    Z.melee[uid] = nil
end

function Z.reset()
    Z.claims, Z.count, Z.melee = {}, 0, {}
end

function Z.sweep(now)
    local stale = {}
    for uid, claim in pairs(Z.claims) do
        if now - claim.atMs > Z.data.staleMs then stale[#stale + 1] = uid end
    end
    for index = 1, #stale do Z.forget(stale[index]) end
end

local function flatTo(sx, sy, body)
    local dx, dy = body:getX() - sx, body:getY() - sy
    return dx * dx + dy * dy
end

function Z.attacking(perception, uid, shell, zombie, distance, now)
    if perception.zombieEngaged(shell, zombie) == "bite" then return true end
    return distance <= Z.data.closeTiles + Z.data.releaseSlack and perception.grudgeHolds(uid, zombie, now)
end

function Z.sameFloor(shell, zombie)
    return math.abs(zombie:getZ() - shell:getZ()) < 0.5
end

function Z.usable(perception, actor, shell, zombie, flat, now)
    if zombie == shell or not perception.alive(zombie) or perception.actorShell(zombie) then return false end
    if not Z.sameFloor(shell, zombie) then return false end
    if type(isClient) == "function" and isClient() == true and perception.knownReplica(zombie, now) then return false end
    if perception.zombieIgnored(actor.uid, shell, zombie, flat, now) then return false end
    -- a zombie the NPC just broke off from stays with the retreat unless it is right on it again
    local survival = ProjectALife.Survival
    if survival ~= nil and type(survival.avoidsTarget) == "function"
            and survival.avoidsTarget(actor, zombie, now, flat <= Z.data.shotCloseTiles * Z.data.shotCloseTiles) then
        return false
    end
    return not perception.quietRefuses(actor, shell, zombie)
end

function Z.sees(perception, shell, body)
    return perception.visible(shell, body, perception.zombieSightReserve) == true
end

function Z.hostile(perception, actor, human)
    local held = perception.attackers[actor.uid]
    if type(held) == "table" and held.attacker == human then return true end
    local relations = ProjectALife.Relations
    return relations ~= nil and type(relations.hostileToPlayer) == "function"
        and relations.hostileToPlayer(actor, human) == true
end

-- the grudge is refreshed by every hit or heard shot, so a fresh one means the person is firing right now
function Z.underFire(perception, uid, human, now)
    local held = perception.attackers[uid]
    if human == nil or type(held) ~= "table" or held.attacker ~= human then return false end
    local at = tonumber(held.atMs)
    return at ~= nil and now - at <= Z.data.shotMs and now < (tonumber(held.untilMs) or 0)
end

function Z.groupGun(actor, shell, target, now)
    local combat, weapons, mags = ProjectALife.Combat, ProjectALife.Weapons, ProjectALife.MagazineState
    if not combat or not weapons or not mags then return false end
    local caution = ProjectALife.Caution
    if caution and caution.zombieMode(actor) == "avoid" then return false end
    local gun = weapons.current(shell)
    if not gun or not combat.isRanged(gun) then return false end
    if not mags.isInfinite(shell) and combat.currentAmmo(gun) <= 0 then return false end
    local discipline = ProjectALife.GunDiscipline
    return not discipline or not discipline.holds(actor, shell, target, { targetKind = "zombie" }, now)
end

-- zombies in sight within group range, nearest first
function Z.around(perception, actor, shell, now)
    local data = Z.data
    local snapshot = perception.snapshotFor(now)
    local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    local reach = data.groupTiles
    local order = perception.cellOrder(snapshot, sx, sy, sz, reach)
    local bodies = snapshot.bodies
    local near = {}
    for step = 1, order ~= nil and #order or #bodies do
        local sampled = bodies[order ~= nil and order[step] or step]
        local body = sampled.body
        if body ~= nil and body ~= shell then
            local dx, dy = sampled.x - sx, sampled.y - sy
            if dx * dx + dy * dy <= reach * reach then
                local flat = flatTo(sx, sy, body)
                if Z.usable(perception, actor, shell, body, flat, now) then
                    near[#near + 1] = { body = body, flat = flat }
                end
            end
        end
    end
    table.sort(near, perception.nearerFirst)
    local seen = {}
    for index = 1, math.min(#near, data.sightChecks) do
        if Z.sees(perception, shell, near[index].body) then seen[#seen + 1] = near[index] end
    end
    return seen
end

function Z.find(perception, actor, shell, human, humanTiles, now)
    local data = Z.data
    local seen = Z.around(perception, actor, shell, now)
    if #seen == 0 then return nil end
    local pressed = Z.underFire(perception, actor.uid, human, now)
    local group = #seen >= data.groupCount
    for index = 1, #seen do
        local row = seen[index]
        local distance = math.sqrt(row.flat)
        local attacking = Z.attacking(perception, actor.uid, shell, row.body, distance, now)
        local wanted = attacking or distance <= data.closeTiles or group
        if pressed and not attacking and distance > data.shotCloseTiles then wanted = false end
        local nearer = humanTiles == nil or humanTiles > distance + data.nearerMargin
        if wanted and (nearer or attacking) and (attacking or distance <= data.closeTiles
                or Z.groupGun(actor, shell, row.body, now)) then
            return row.body, row.flat, not attacking and distance > data.closeTiles
        end
    end
    return nil
end

-- nil while the claimed zombie still deserves the fight, otherwise why it is let go
function Z.letGo(perception, actor, shell, claim, humanTiles, now)
    local data = Z.data
    local zombie = claim.zombie
    if not perception.alive(zombie) then return "dead" end
    local flat = flatTo(shell:getX(), shell:getY(), zombie)
    if not Z.usable(perception, actor, shell, zombie, flat, now) then return "unusable" end
    local distance = math.sqrt(flat)
    local attacking = Z.attacking(perception, actor.uid, shell, zombie, distance, now)
    if not attacking and distance > data.shotCloseTiles and Z.underFire(perception, actor.uid, claim.human, now) then
        return "under_fire"
    end
    if claim.group and not attacking and distance > data.closeTiles and not Z.groupGun(actor, shell, zombie, now) then
        return "group_gun"
    end
    local limit = (claim.group and data.groupTiles or data.closeTiles) + data.releaseSlack
    if not attacking and distance > limit then return "far" end
    if not attacking and humanTiles ~= nil and humanTiles + data.nearerMargin < distance then return "person_nearer" end
    if Z.sees(perception, shell, zombie) then
        claim.seenMs = now
    elseif not attacking and now - claim.seenMs > data.lostSightMs then
        return "lost"
    end
    return nil, flat
end

function Z.release(uid, why)
    local metrics = Z.metrics
    metrics.released = metrics.released + 1
    metrics.releasedBy[why] = (metrics.releasedBy[why] or 0) + 1
    Z.claims[uid] = nil
    Z.count = Z.count - 1
end

-- the person the NPC goes back to after the zombie
function Z.remember(perception, claim, shell, human, humanKind, now)
    if human == nil or humanKind ~= "player" or not perception.alive(human) then return end
    claim.human = human
    if perception.visible(shell, human) == true then
        claim.hx, claim.hy, claim.hz = human:getX(), human:getY(), human:getZ()
        claim.hAtMs = now
    end
end

function Z.recall(perception, uid, claim, now)
    local human = claim.human
    if human == nil or claim.hx == nil or now - claim.hAtMs > Z.data.memoryMs or not perception.alive(human) then return end
    perception.lastKnown[uid] = { x = claim.hx, y = claim.hy, z = claim.hz, kind = "player", target = human, atMs = now }
end

function Z.claim(uid, zombie, group, now)
    if Z.claims[uid] == nil then
        Z.count = Z.count + 1
        if Z.count > Z.data.sweepAt then Z.sweep(now) end
    end
    local claim = { zombie = zombie, group = group == true, atMs = now, seenMs = now }
    Z.claims[uid] = claim
    Z.metrics.claimed = Z.metrics.claimed + 1
    return claim
end

function Z.excused(shell, actor)
    local companions = ProjectALife.Companions
    if companions ~= nil and type(companions.owns) == "function" and companions.owns(actor) == true then return true end
    local combat = ProjectALife.Combat
    return combat ~= nil and type(combat.seatedInVehicle) == "function" and combat.seatedInVehicle(shell) == true
end

-- the last word of the threat pick: a pressing zombie stands in for a player at distance
function Z.apply(perception, actor, shell, best, bestKind, bestFlat, now)
    local uid = type(actor) == "table" and actor.uid or nil
    if uid == nil or shell == nil then return best, bestFlat, bestKind end
    local claim = Z.claims[uid]
    if claim == nil and bestKind ~= "player" then
        Z.melee[uid] = nil
        return best, bestFlat, bestKind
    end
    if not Z.on() or bestKind == "actor" or Z.excused(shell, actor) then
        Z.forget(uid)
        return best, bestFlat, bestKind
    end
    local data = Z.data
    local human = nil
    if bestKind == "player" then human = best
    elseif claim ~= nil then human = claim.human end
    local humanTiles = nil
    if human ~= nil and perception.alive(human) and Z.sameFloor(shell, human)
            and (human == best or perception.visible(shell, human) == true) then
        humanTiles = math.sqrt(flatTo(shell:getX(), shell:getY(), human))
    end
    local meleeLimit = data.meleeTiles
    if Z.melee[uid] == true then meleeLimit = meleeLimit + data.meleeSlack end
    if humanTiles ~= nil and humanTiles <= meleeLimit then
        Z.melee[uid] = true
        if claim ~= nil then Z.release(uid, "person_in_melee") end
        return best, bestFlat, bestKind
    end
    Z.melee[uid] = nil
    local kept = nil
    if claim ~= nil then
        local why, flat = Z.letGo(perception, actor, shell, claim, humanTiles, now)
        if why == nil then
            kept = flat
        else
            Z.release(uid, why)
            if best == nil then Z.recall(perception, uid, claim, now) end
        end
    end
    if kept ~= nil then
        -- hold the same zombie unless another one is much nearer
        local limit = data.swapRatio * data.swapRatio
        if best ~= claim.zombie and bestKind == "zombie" and best ~= nil and kept > 2.25 and bestFlat < kept * limit then
            claim.zombie, claim.group, claim.seenMs = best, false, now
            kept = bestFlat
        end
        claim.atMs = now
        Z.remember(perception, claim, shell, human, "player", now)
        Z.metrics.kept = Z.metrics.kept + 1
        return claim.zombie, kept, "zombie"
    end
    if human == nil or not Z.hostile(perception, actor, human) then return best, bestFlat, bestKind end
    local zombie, flat, group = Z.find(perception, actor, shell, human, humanTiles, now)
    if zombie == nil then return best, bestFlat, bestKind end
    claim = Z.claim(uid, zombie, group, now)
    Z.remember(perception, claim, shell, human, "player", now)
    return zombie, flat, "zombie"
end

function Z.yieldsToShot(shell, target, shooter)
    if not shell or not target or not shooter or not Z.on() then return false end
    local data = shell:getModData()
    local uid = data and data.ProjectALifeUID
    local claim = uid and Z.claims[uid]
    if not claim or claim.zombie ~= target then return false end
    local p, now = ProjectALife.Perception, getTimestampMs()
    if not p or not Z.underFire(p, uid, shooter, now) then return false end
    local distance = math.sqrt(flatTo(shell:getX(), shell:getY(), target))
    return distance > Z.data.shotCloseTiles and not Z.attacking(p, uid, shell, target, distance, now)
end

function Z.holds(shell, target, suppliedNow)
    if target == nil or shell == nil or type(shell.getModData) ~= "function" or not Z.on() then return false end
    local data = shell:getModData()
    local uid = type(data) == "table" and data.ProjectALifeUID or nil
    local claim = uid ~= nil and Z.claims[uid] or nil
    if claim == nil or claim.zombie ~= target then return false end
    local now = tonumber(suppliedNow) or (type(getTimestampMs) == "function" and getTimestampMs() or claim.atMs)
    local perception = ProjectALife.Perception
    return now - claim.atMs <= Z.data.staleMs and perception ~= nil and type(perception.alive) == "function"
        and perception.alive(target)
end

-- a claimed zombie is fought, not walked past and not dropped once it steps out of arm's length
function Z.stance(shell, threat, kind, choice, reason, now)
    if kind ~= "zombie" or (choice ~= "watch" and choice ~= "bypass" and choice ~= "defend")
            or not Z.holds(shell, threat, now) then return choice, reason end
    if choice == "bypass" and reason ~= "continue_mission" then
        local distance = math.sqrt(flatTo(shell:getX(), shell:getY(), threat))
        if distance > Z.data.closeTiles and not Z.attacking(ProjectALife.Perception,
                shell:getModData().ProjectALifeUID, shell, threat, distance, now) then return choice, reason end
    end
    Z.metrics.committed = Z.metrics.committed + 1
    return "commit", "zombie_priority"
end

return Z
