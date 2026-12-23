require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Behaviours/ALifeModuleRegistry"

ProjectALife = ProjectALife or {}

local Push = {
    settings = {
        minTeam = 2,
        minRange = 5,
        maxRange = 30,
        standoff = 5,
        spacing = 2.0,
        advancePerSec = 1.3,
        setMs = 500,
        planMs = 12000,
        holdAtLineMs = 3000,
        cooldownMs = 25000,
        stalemateMs = 20000,
        contactIdleMs = 30000,
        hurtFloor = 0.4,
        askGapMs = 300,
        memberRadius = 30,
        coverFireMs = 2500,
        retryMs = 2000,
        sweepMs = 1000,
        keepMs = 120000,
    },
    reloadActions = { ISReloadWeaponAction = true, ISInsertMagazine = true, ISEjectMagazine = true,
        ISLoadBulletsInMagazine = true, ISRackFirearm = true, ISUnloadBulletsFromFirearm = true },
    plans = {},
    cooldowns = {},
    contacts = {},
    asked = {},
    adapters = {},
    metrics = { plans = 0, reload = 0, empty = 0, down = 0, stalemate = 0, reached = 0, ended = 0, released = 0,
        coverFire = 0 },
}
ProjectALife.PushPlan = Push

function Push.nowMs()
    if type(Push.adapters.nowMs) == "function" then return tonumber(Push.adapters.nowMs()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Push.enabled()
    local gate = ProjectALife.FeatureGate
    return gate == nil or type(gate.flag) ~= "function" or gate.flag("Combat_SquadPush", true)
end

function Push.reset()
    Push.plans, Push.cooldowns, Push.contacts, Push.asked = {}, {}, {}, {}
    Push.adapters = {}
    for key in pairs(Push.metrics) do Push.metrics[key] = 0 end
end

function Push.groupOf(actor)
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    if memory == nil then return nil end
    if type(memory.groupId) == "string" then return memory.groupId end
    return nil
end

function Push.xyz(body)
    if body == nil or type(body.getX) ~= "function" or type(body.getY) ~= "function" or type(body.getZ) ~= "function" then
        return nil
    end
    return tonumber(body:getX()), tonumber(body:getY()), tonumber(body:getZ()) or 0
end

function Push.alive(body)
    return body ~= nil and not (type(body.isDead) == "function" and body:isDead() == true)
end

function Push.currentAction(target)
    if type(Push.adapters.action) == "function" then return Push.adapters.action(target) end
    if target == nil or type(target.getCharacterActions) ~= "function" then return nil end
    local actions = target:getCharacterActions()
    if actions == nil or type(actions.isEmpty) ~= "function" or actions:isEmpty() == true or type(actions.get) ~= "function" then
        return nil
    end
    local action = actions:get(0)
    if action == nil or type(action.getMetaType) ~= "function" then return nil end
    return action:getMetaType()
end

function Push.cue(target)
    if type(Push.adapters.cue) == "function" then return Push.adapters.cue(target) end
    if target == nil then return nil end
    if Push.on("tactics1_reload_push") and Push.reloading(target) then return "reload" end
    local action = Push.currentAction(target)
    if action ~= nil and Push.reloadActions[tostring(action)] == true then return "reload" end
    if (type(target.isOnFloor) == "function" and target:isOnFloor() == true)
            or (type(target.isKnockedDown) == "function" and target:isKnockedDown() == true) then
        return "down"
    end
    local weapon = type(target.getPrimaryHandItem) == "function" and target:getPrimaryHandItem() or nil
    if weapon ~= nil and type(weapon.isAimedFirearm) == "function" and weapon:isAimedFirearm() == true
            and type(weapon.getCurrentAmmoCount) == "function" and (tonumber(weapon:getCurrentAmmoCount()) or 1) <= 0
            and not (type(weapon.isRoundChambered) == "function" and weapon:isRoundChambered() == true) then
        return "empty"
    end
    return nil
end

-- squad push: reload cue, split push, MP reload relay, flank courtesy
Push.t1 = { pushers = 2, windowMs = 2500, relayPollMs = 200, relayGapMs = 1500, flankGraceMs = 8000 }
Push.reloadAt = {}
Push.relayWas = {}
Push.relaySentAt = {}
Push.relayHeard = {}

function Push.on(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function Push.bump(key)
    Push.metrics[key] = (tonumber(Push.metrics[key]) or 0) + 1
end

function Push.countEnd(reason)
    local by = Push.metrics.endedBy
    if type(by) ~= "table" then
        by = {}
        Push.metrics.endedBy = by
    end
    local key = tostring(reason or "unknown")
    by[key] = (by[key] or 0) + 1
end

function Push.endText()
    local by = Push.metrics.endedBy
    if type(by) ~= "table" then return "" end
    local parts = {}
    for reason, count in pairs(by) do parts[#parts + 1] = tostring(reason) .. ":" .. tostring(count) end
    table.sort(parts)
    return " endedBy=" .. table.concat(parts, ",")
end

function Push.isPlayer(target)
    return type(instanceof) == "function" and instanceof(target, "IsoPlayer") == true
end

function Push.onlineId(player)
    if player == nil or type(player.getOnlineID) ~= "function" then return nil end
    return tonumber(player:getOnlineID())
end

-- a player reloading as this machine sees it: the queued vanilla action or its anim flags
function Push.reloadingLocal(player)
    local action = Push.currentAction(player)
    if action ~= nil and Push.reloadActions[tostring(action)] == true then return true end
    if type(player.getVariableBoolean) ~= "function" then return false end
    return player:getVariableBoolean("isLoading") == true or player:getVariableBoolean("isRacking") == true
end

function Push.reloading(target)
    if Push.reloadNoted(target) then return true end
    if Push.isPlayer(target) then
        if Push.reloadingLocal(target) then return true end
        local id = Push.onlineId(target)
        return id ~= nil and id >= 0 and (Push.reloadAt[id] or 0) > Push.nowMs()
    end
    if type(target.getModData) ~= "function" then return false end
    local data = target:getModData()
    local phase = type(data) == "table" and data.ProjectALifeCombatPhase or nil
    return phase == "reload" or phase == "reload_rack"
end

-- row tactics1_reload_push: the nearest 1-2 push, the others stay and cover
function Push.splitPushers(team, target)
    local tx, ty = Push.xyz(target)
    if tx == nil or #team < 2 then return team, {} end
    local order = {}
    for _, member in ipairs(team) do order[#order + 1] = member end
    table.sort(order, function(a, b)
        local da, db = (a.x - tx) ^ 2 + (a.y - ty) ^ 2, (b.x - tx) ^ 2 + (b.y - ty) ^ 2
        if da ~= db then return da < db end
        return tostring(a.uid) < tostring(b.uid)
    end)
    local count = math.min(Push.t1.pushers, #order - 1)
    local pushers, cover = {}, {}
    for index, member in ipairs(order) do
        if index <= count then pushers[#pushers + 1] = member else cover[#cover + 1] = member end
    end
    return pushers, cover
end

function Push.coverFor(cover, target, now)
    local ordered = 0
    for _, member in ipairs(cover or {}) do
        if Push.coverFire(member, target, now) then ordered = ordered + 1 end
    end
    if ordered > 0 then Push.metrics.reloadCover = (tonumber(Push.metrics.reloadCover) or 0) + ordered end
    return ordered
end

function Push.localTeam(team)
    local flank = ProjectALife.FlankPlan
    if flank == nil or type(flank.localTeam) ~= "function" then return team end
    return flank.localTeam(team)
end

-- row tactics1_flank_keep: a stalemate push waits for a running flank and its arrival
function Push.flankHolds(groupId, now)
    if not Push.on("tactics1_flank_keep") then return false end
    local flank = ProjectALife.FlankPlan
    if flank == nil or type(flank.plans) ~= "table" then return false end
    local arrived = type(flank.arrivedAt) == "table" and tonumber(flank.arrivedAt[groupId]) or nil
    if arrived ~= nil and now - arrived >= Push.t1.flankGraceMs then
        flank.arrivedAt[groupId] = nil
        arrived = nil
    end
    if flank.plans[groupId] == nil and arrived == nil then return false end
    Push.bump("stalemateWaits")
    return true
end

-- row tactics2_reload_all_paths: a started reload is a cue for windowMs, whatever path began it
Push.reloadSeen = setmetatable({}, { __mode = "k" })
function Push.noteReload(body, now)
    if body == nil or not Push.on("tactics2_reload_all_paths") then return false end
    now = tonumber(now) or Push.nowMs()
    for seen, untilMs in pairs(Push.reloadSeen) do
        if now >= untilMs then Push.reloadSeen[seen] = nil end
    end
    Push.reloadSeen[body] = now + Push.t1.windowMs
    Push.bump("reloadNoted")
    for groupId, entry in pairs(Push.contacts) do
        if entry.target == body then Push.asked[groupId] = nil end
    end
    return true
end

function Push.reloadNoted(body)
    return (tonumber(Push.reloadSeen[body]) or 0) > Push.nowMs()
end

function Push.stampReload(id, now)
    id = tonumber(id)
    if id == nil or id < 0 then return false end
    Push.reloadAt[id] = now + Push.t1.windowMs
    Push.bump("reloadRelayed")
    return true
end

-- client: one message per reload start of a local player
function Push.relayTick(now)
    if not (type(isClient) == "function" and isClient() == true) or not Push.on("tactics1_reload_relay") then return 0 end
    if now < (Push.relayAtMs or 0) then return 0 end
    Push.relayAtMs = now + Push.t1.relayPollMs
    if type(getNumActivePlayers) ~= "function" or type(getSpecificPlayer) ~= "function"
            or type(sendClientCommand) ~= "function" then return 0 end
    local sent = 0
    for index = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(index)
        if player ~= nil and not (type(player.isDead) == "function" and player:isDead() == true) then
            local busy = Push.reloadingLocal(player)
            if busy and Push.relayWas[index] ~= true and now >= (Push.relaySentAt[index] or 0) then
                Push.relaySentAt[index] = now + Push.t1.relayGapMs
                sendClientCommand(player, "ProjectALifeTactics", "reload", {})
                sent = sent + 1
            end
            Push.relayWas[index] = busy
        end
    end
    return sent
end

-- server: only the sender's own reload, rate-limited, then every client hears it
function Push.onClientCommand(module, command, player)
    if module ~= "ProjectALifeTactics" or command ~= "reload" or player == nil then return end
    if not (type(isServer) == "function" and isServer() == true) or not Push.on("tactics1_reload_relay") then return end
    local id = Push.onlineId(player)
    local now = Push.nowMs()
    if id == nil or id < 0 or now < (Push.relayHeard[id] or 0) then
        Push.bump("reloadRelayRefused")
        return
    end
    Push.relayHeard[id] = now + Push.t1.relayGapMs / 2
    Push.stampReload(id, now)
    if type(sendServerCommand) == "function" then sendServerCommand("ProjectALifeTactics", "reload", { id = id }) end
end

function Push.onServerCommand(module, command, args)
    if module ~= "ProjectALifeTactics" or command ~= "reload" or type(args) ~= "table" then return end
    if not Push.on("tactics1_reload_relay") then return end
    Push.stampReload(args.id, Push.nowMs())
end

function Push.members(groupId, x, y)
    if type(Push.adapters.members) == "function" then return Push.adapters.members(groupId, x, y) or {} end
    local tactics = ProjectALife.SquadTactics
    if tactics == nil or type(tactics.livingMembers) ~= "function" then return {} end
    local _, list = tactics.livingMembers(groupId, nil, x, y, Push.settings.memberRadius)
    return list or {}
end

function Push.engagedOn(uid, target)
    if type(Push.adapters.engagedOn) == "function" then return Push.adapters.engagedOn(uid, target) == true end
    local perception = ProjectALife.Perception
    local engaged = perception ~= nil and type(perception.engagements) == "table" and perception.engagements[uid] or nil
    return type(engaged) == "table" and engaged.target == target
end

function Push.ranged(shell)
    if type(Push.adapters.ranged) == "function" then return Push.adapters.ranged(shell) == true end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.weaponFor) ~= "function" or type(combat.isRanged) ~= "function" then return false end
    local weapon = combat.weaponFor(shell)
    return weapon ~= nil and combat.isRanged(weapon) == true
end

function Push.healthShare(shell)
    if type(Push.adapters.health) == "function" then return tonumber(Push.adapters.health(shell)) or 1 end
    local simulation = ProjectALife.ShellSimulation
    if simulation == nil or type(simulation.trueHealth) ~= "function" or type(simulation.maximumFor) ~= "function" then
        return 1
    end
    local ok, share = pcall(function() return simulation.trueHealth(shell) / math.max(0.01, simulation.maximumFor(shell)) end)
    return ok and tonumber(share) or 1
end

function Push.standable(x, y, z)
    if type(Push.adapters.standable) == "function" then return Push.adapters.standable(x, y, z) == true end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and type(flank.standable) == "function" then return flank.standable(x, y, z) end
    return true
end

function Push.isPerson(target)
    if type(Push.adapters.isPerson) == "function" then return Push.adapters.isPerson(target) == true end
    local combat = ProjectALife.Combat
    return combat ~= nil and type(combat.kindOf) == "function" and combat.kindOf(target) ~= "zombie"
end

function Push.coverFire(member, target, now)
    if type(Push.adapters.coverFire) == "function" then return Push.adapters.coverFire(member, target, now) == true end
    local gunner = ProjectALife.ModuleGunner
    local x, y, z = Push.xyz(target)
    if gunner == nil or type(gunner.order) ~= "function" or x == nil then return false end
    local ok, ordered = pcall(gunner.order, member.actor, member.shell, { x = x, y = y, z = z }, now,
        { support = true, durationMs = Push.settings.coverFireMs })
    return ok and ordered == true
end

function Push.callout(member, cue)
    if type(Push.adapters.callout) == "function" then return Push.adapters.callout(member, cue) end
    local voice = ProjectALife.CombatVoice
    if cue == "reload" and Push.on("tactics1_reload_push") and voice ~= nil and type(voice.say) == "function"
            and voice.say(member.shell, "ADVANCE", { urgent = true }) == true then
        return true
    end
    local speech = ProjectALife.Speech
    if speech == nil or type(speech.sayLine) ~= "function" then return false end
    local line = cue == "reload" and "He's reloading, push now"
        or cue == "empty" and "He's dry, move up"
        or cue == "down" and "He's down, go go"
        or "On me, move up together"
    pcall(speech.sayLine, member.shell, line, "directed")
    return true
end

-- row tactics1_flank_keep: a running flanker stays out of a push when enough others are left
function Push.withoutFlanker(groupId, team)
    if not Push.on("tactics1_flank_keep") then return team end
    local flank = ProjectALife.FlankPlan
    local plan = flank ~= nil and type(flank.plans) == "table" and flank.plans[groupId] or nil
    if plan == nil then return team end
    local kept = {}
    for _, member in ipairs(team) do
        if member.uid ~= plan.flankerUid then kept[#kept + 1] = member end
    end
    if #kept == #team or #kept < Push.settings.minTeam then return team end
    Push.bump("flankKept")
    return kept
end

-- true when the push leaves the flank running (its flanker is not a pusher)
function Push.keepsFlank(groupId, members)
    if not Push.on("tactics1_flank_keep") then return false end
    local flank = ProjectALife.FlankPlan
    local plan = flank ~= nil and type(flank.plans) == "table" and flank.plans[groupId] or nil
    if plan == nil then return false end
    for _, member in ipairs(members or {}) do
        if member.uid == plan.flankerUid then return false end
    end
    return true
end

function Push.leaveOthers(groupId, members)
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and type(flank.finish) == "function" and type(flank.plans) == "table" and flank.plans[groupId] ~= nil
            and not Push.keepsFlank(groupId, members) then
        flank.finish(groupId, "push", Push.nowMs())
    end
    if flank ~= nil and type(flank.cooldowns) == "table" then
        flank.cooldowns[groupId] = math.max(tonumber(flank.cooldowns[groupId]) or 0, Push.nowMs() + Push.settings.planMs)
    end
    local maneuver = ProjectALife.FireManeuver
    if maneuver ~= nil and type(maneuver.clear) == "function" and type(maneuver.states) == "table" then
        for _, member in ipairs(members) do
            if maneuver.states[member.shell] ~= nil then pcall(maneuver.clear, member.shell, "push") end
        end
    end
end

function Push.leashed(member)
    if type(Push.adapters.leashed) == "function" then return Push.adapters.leashed(member) == true end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.leashFor) ~= "function" then return false end
    local anchor = combat.leashFor(member.actor)
    return anchor ~= nil
end

function Push.stacked(member, now)
    if type(Push.adapters.stacked) == "function" then return Push.adapters.stacked(member, now) == true end
    local combat = ProjectALife.Combat
    return combat ~= nil and type(combat.stackHeld) == "function" and combat.stackHeld(member.shell, now) == true
end

function Push.free(member, now)
    if type(Push.adapters.free) == "function" then return Push.adapters.free(member, now) == true end
    local combat = ProjectALife.Combat
    return combat == nil or type(combat.squadFree) ~= "function" or combat.squadFree(member.actor, now) == true
end

function Push.team(groupId, target, tx, ty, now)
    local team = {}
    for _, member in ipairs(Push.members(groupId, tx, ty)) do
        if member ~= nil and member.shell ~= nil and Push.alive(member.shell) and Push.engagedOn(member.uid, target)
                and Push.ranged(member.shell) and Push.healthShare(member.shell) >= Push.settings.hurtFloor
                and not Push.leashed(member) and not Push.stacked(member, now)
                and Push.free(member, now) then
            local x, y, z = Push.xyz(member.shell)
            if x ~= nil then
                team[#team + 1] = { uid = member.uid, actor = member.actor, shell = member.shell, x = x, y = y, z = z }
            end
        end
    end
    table.sort(team, function(a, b) return tostring(a.uid) < tostring(b.uid) end)
    return team
end

function Push.contactAge(groupId, target, now)
    local entry = Push.contacts[groupId]
    if entry == nil or entry.target ~= target or now - entry.lastMs > Push.settings.contactIdleMs then
        entry = { target = target, sinceMs = now, lastMs = now }
        Push.contacts[groupId] = entry
    end
    entry.lastMs = now
    return now - entry.sinceMs
end

function Push.start(groupId, target, team, cue, now)
    local s = Push.settings
    local cover = {}
    if cue == "reload" and Push.on("tactics1_reload_push") then team, cover = Push.splitPushers(team, target) end
    local tx, ty, tz = Push.xyz(target)
    local cx, cy = 0, 0
    for _, member in ipairs(team) do cx, cy = cx + member.x, cy + member.y end
    cx, cy = cx / #team, cy / #team
    local ax, ay = tx - cx, ty - cy
    local length = math.sqrt(ax * ax + ay * ay)
    if length < s.minRange or length > s.maxRange then return nil end
    ax, ay = ax / length, ay / length
    local lx, ly = -ay, ax
    table.sort(team, function(a, b)
        local sa = (a.x - cx) * lx + (a.y - cy) * ly
        local sb = (b.x - cx) * lx + (b.y - cy) * ly
        if sa ~= sb then return sa < sb end
        return tostring(a.uid) < tostring(b.uid)
    end)
    local plan = { group = groupId, target = target, cue = cue, startedAtMs = now, goAtMs = now + s.setMs,
        untilMs = now + s.planMs, cx = cx, cy = cy, z = tz, ax = ax, ay = ay, lx = lx, ly = ly,
        travel = math.max(0, length - s.standoff), members = {}, count = #team }
    for index, member in ipairs(team) do
        plan.members[member.uid] = { slot = index, shell = member.shell }
    end
    Push.plans[groupId] = plan
    Push.metrics.plans = Push.metrics.plans + 1
    Push.metrics[cue] = (Push.metrics[cue] or 0) + 1
    Push.leaveOthers(groupId, team)
    Push.callout(team[1], cue)
    Push.coverFor(cover, target, now)
    return plan
end

function Push.slotPoint(plan, slot, now)
    local s = Push.settings
    local moving = math.max(0, now - plan.goAtMs) / 1000 * s.advancePerSec
    local along = math.min(plan.travel, moving)
    local offset = (slot - (plan.count + 1) / 2) * s.spacing
    local bx, by = plan.cx + plan.ax * along, plan.cy + plan.ay * along
    for _, share in ipairs({ 1, 0.5, 0 }) do
        local x, y = bx + plan.lx * offset * share, by + plan.ly * offset * share
        if Push.standable(x, y, plan.z) then return { x = x, y = y, z = plan.z }, along >= plan.travel end
    end
    return { x = bx, y = by, z = plan.z }, along >= plan.travel
end

function Push.finish(groupId, reason, now)
    local plan = Push.plans[groupId]
    if plan == nil then return false end
    Push.plans[groupId] = nil
    Push.cooldowns[groupId] = now + Push.settings.cooldownMs
    Push.metrics.ended = Push.metrics.ended + 1
    Push.countEnd(reason)
    if reason == "reached" then Push.metrics.reached = Push.metrics.reached + 1 end
    return true
end

function Push.maybeStart(actor, groupId, target, now)
    local s = Push.settings
    if now < (Push.cooldowns[groupId] or 0) or now < (Push.asked[groupId] or 0) then return nil end
    Push.asked[groupId] = now + s.askGapMs
    local age = Push.contactAge(groupId, target, now)
    local cue = Push.cue(target)
    if cue == nil and age >= s.stalemateMs then cue = "stalemate" end
    if cue == "stalemate" and Push.flankHolds(groupId, now) then cue = nil end
    if cue == nil then return nil end
    local tx, ty = Push.xyz(target)
    if tx == nil then return nil end
    local team = Push.team(groupId, target, tx, ty, now)
    team = Push.localTeam(team)
    team = Push.withoutFlanker(groupId, team)
    if cue == "reload" and #team < s.minTeam then Push.bump("reloadNoTeam") end
    local plan
    if #team >= s.minTeam then plan = Push.start(groupId, target, team, cue, now) end
    if plan == nil then Push.asked[groupId] = now + s.retryMs end
    return plan
end

function Push.allowed(actor)
    local registry = ProjectALife.ModuleRegistry
    return registry == nil or type(registry.allows) ~= "function" or registry.allows(actor, "squadPush") == true
end

function Push.slotFor(actor, shell, target, now)
    if type(actor) ~= "table" or target == nil or not Push.enabled() then return nil end
    local groupId = Push.groupOf(actor)
    if groupId == nil then return nil end
    now = tonumber(now) or Push.nowMs()
    local plan = Push.plans[groupId]
    if plan ~= nil then
        local member = plan.members[actor.uid] ~= nil
        if now >= plan.untilMs or not Push.alive(plan.target) then
            Push.finish(groupId, "over", now)
            plan = nil
        elseif member and plan.target ~= target then
            Push.finish(groupId, "target_changed", now)
            plan = nil
        elseif not member and plan.target ~= target then
            return nil
        end
    end
    if not Push.isPerson(target) or not Push.allowed(actor) then return nil end
    if plan == nil then plan = Push.maybeStart(actor, groupId, target, now) end
    if plan == nil then return nil end
    local member = plan.members[actor.uid]
    if member == nil then return nil end
    if Push.healthShare(shell) < Push.settings.hurtFloor then
        plan.members[actor.uid] = nil
        Push.metrics.released = Push.metrics.released + 1
        return nil
    end
    if now < plan.goAtMs then return { hold = true, cue = plan.cue } end
    local point, reached = Push.slotPoint(plan, member.slot, now)
    if reached then
        plan.reachedAtMs = plan.reachedAtMs or now
        if now - plan.reachedAtMs >= Push.settings.holdAtLineMs then
            Push.finish(groupId, "reached", now)
            return nil
        end
    end
    return { point = point, pace = "walk", cue = plan.cue, reached = reached }
end

function Push.release(actor, reason)
    local groupId = Push.groupOf(actor)
    local plan = groupId ~= nil and Push.plans[groupId] or nil
    if plan == nil or plan.members[actor.uid] == nil then return false end
    plan.members[actor.uid] = nil
    Push.metrics.released = Push.metrics.released + 1
    return true
end

function Push.active(actor)
    local groupId = Push.groupOf(actor)
    local plan = groupId ~= nil and Push.plans[groupId] or nil
    if plan == nil or plan.members[actor.uid] == nil then return false end
    local now = Push.nowMs()
    if now >= plan.untilMs or not Push.alive(plan.target) then
        Push.finish(groupId, "over", now)
        return false
    end
    return true
end

function Push.anyMemberAlive(plan)
    for _, member in pairs(plan.members) do
        if member.shell ~= nil and Push.alive(member.shell) then return true end
    end
    return false
end

function Push.sweep(now)
    now = tonumber(now) or Push.nowMs()
    if now < (Push.sweepAtMs or 0) then return 0 end
    Push.sweepAtMs = now + Push.settings.sweepMs
    local keep = Push.settings.keepMs
    local work = 0
    for groupId, plan in pairs(Push.plans) do
        work = work + 1
        if now >= plan.untilMs or not Push.alive(plan.target) or not Push.anyMemberAlive(plan) then
            Push.finish(groupId, "over", now)
        end
    end
    for groupId, untilMs in pairs(Push.cooldowns) do
        if now >= untilMs + keep then Push.cooldowns[groupId] = nil end
    end
    for groupId, untilMs in pairs(Push.asked) do
        if now >= untilMs + keep then Push.asked[groupId] = nil end
    end
    for groupId, entry in pairs(Push.contacts) do
        if now - entry.lastMs > keep then Push.contacts[groupId] = nil end
    end
    return work
end

function Push.onTick()
    Push.sweep(Push.nowMs())
    Push.relayTick(Push.nowMs())
end

function Push.coverFireFor(actor, shell, target, now)
    local groupId = Push.groupOf(actor)
    local plan = groupId ~= nil and Push.plans[groupId] or nil
    local member = plan ~= nil and plan.members[actor.uid] or nil
    if member == nil or now < (member.coverFireAtMs or 0) then return false end
    member.coverFireAtMs = now + Push.settings.coverFireMs
    if Push.coverFire({ actor = actor, shell = shell }, target, now) then
        Push.metrics.coverFire = Push.metrics.coverFire + 1
        return true
    end
    return false
end

function Push.qaLine()
    local m = Push.metrics
    local live = 0
    for _ in pairs(Push.plans) do live = live + 1 end
    return "[ALIFE-QA] PushPlan: plans=" .. m.plans .. " live=" .. live .. " reload=" .. m.reload .. " empty=" .. m.empty
        .. " down=" .. m.down .. " stalemate=" .. m.stalemate .. " reached=" .. m.reached .. " released=" .. m.released
        .. " coverFire=" .. m.coverFire .. Push.endText()
end

ProjectALife.ModuleRegistry.register({
    id = "squadPush",
    kind = "craft",
    label = "Squad push",
    summary = "When the enemy reloads or goes down, the squad re-aims and advances together in a line, shooting.",
    defaultEnabled = true,
    evaluate = function() return nil end,
})

if type(Events) == "table" and Events.OnTick ~= nil and type(Events.OnTick.Add) == "function" then
    if ProjectALife.Handlers ~= nil then ProjectALife.Handlers.add("OnTick", "ALifePushPlan", Push.onTick) else Events.OnTick.Add(Push.onTick) end
end

if type(Events) == "table" then
    local safe = ProjectALife.SafeCall
    if Events.OnClientCommand ~= nil and type(Events.OnClientCommand.Add) == "function" then
        Events.OnClientCommand.Add(safe ~= nil and safe.wrap("OnClientCommand:Push.onClientCommand", Push.onClientCommand) or Push.onClientCommand)
    end
    if Events.OnServerCommand ~= nil and type(Events.OnServerCommand.Add) == "function" then
        Events.OnServerCommand.Add(safe ~= nil and safe.wrap("OnServerCommand:Push.onServerCommand", Push.onServerCommand) or Push.onServerCommand)
    end
end

return Push
