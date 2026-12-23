require "ProjectALife/Core/ALifeSettings"

ProjectALife = ProjectALife or {}

local Sniper = {
    queue = {}, active = {}, groups = {}, shots = {}, recent = {},
    limits = { queue = 8, scan = 32, react = 8, active = 128, groups = 4, range = 200,
        shotMs = 250, groupMs = 6000, actorMs = 12000, leaseMs = 20000, queueMs = 10000 },
    metrics = { shots = 0, rejected = 0, scanned = 0, reacted = 0, groups = 0, expired = 0,
        cover = 0, flee = 0, advance = 0, counter = 0, suppressed = 0, refused = 0,
        lastScanned = 0, lastReacted = 0, queuedPeak = 0 },
}
ProjectALife.SniperAwareness = Sniper

Sniper.calmSettings = { noiseTiles = 40, closerTiles = 10, nearHitTiles = 8, quietMs = 60000 }
Sniper.lastCue = {}

function Sniper.calmOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("react_sniper_calm") == true
end

function Sniper.snipedOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("sniped_react") == true
end

function Sniper.reject(reason)
    if not Sniper.snipedOn() then return nil end
    local counts = Sniper.metrics.cueRejected
    if counts == nil then
        counts = {}
        Sniper.metrics.cueRejected = counts
    end
    counts[reason] = (tonumber(counts[reason]) or 0) + 1
    return nil
end

function Sniper.playerKey(source)
    if not Sniper.snipedOn() then return nil end
    local reputation = ProjectALife.Reputation
    if reputation == nil or type(reputation.playerKey) ~= "function" then return nil end
    local ok, key = pcall(reputation.playerKey, source)
    if ok and key ~= nil then return key end
    return nil
end

function Sniper.qaExtra()
    local counts = Sniper.metrics.cueRejected
    if type(counts) ~= "table" then return "" end
    local parts = {}
    for reason, count in pairs(counts) do parts[#parts + 1] = tostring(reason) .. ":" .. tostring(count) end
    table.sort(parts)
    return " cueRejected=" .. table.concat(parts, ",")
end

function Sniper.authoritative()
    return not (type(isClient) == "function" and isClient() == true
        and not (type(isServer) == "function" and isServer() == true))
end

function Sniper.now()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Sniper.finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end

function Sniper.timestamp(value)
    return type(value) == "number" and value == value and value >= 0 and value < 9007199254740992
end

function Sniper.xy(body)
    if body == nil or type(body.getX) ~= "function" or type(body.getY) ~= "function"
            or type(body.getZ) ~= "function" then return nil end
    local x, y, z = body:getX(), body:getY(), body:getZ()
    if not Sniper.finite(x) or not Sniper.finite(y) or not Sniper.finite(z) then return nil end
    return x, y, z
end

function Sniper.liveBody(body)
    return body ~= nil and type(body.getSquare) == "function" and body:getSquare() ~= nil
        and type(body.isDead) == "function" and body:isDead() ~= true
end

function Sniper.shell(uid)
    local watchdog = ProjectALife.Watchdog
    local binding = watchdog ~= nil and watchdog.bindings ~= nil and watchdog.bindings[uid] or nil
    return binding ~= nil and binding.shell or nil
end

function Sniper.group(record)
    local memory = type(record.memory) == "table" and record.memory or {}
    return tostring(memory.groupId or memory.outpostId or record.uid)
end

function Sniper.roll(bound)
    if type(ZombRand) == "function" then return ZombRand(bound) end
    return bound - 1
end

function Sniper.isSuppressed(weapon, radius)
    if radius <= 15 then return true end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.isSuppressed) ~= "function"
            or type(weapon.getAllWeaponParts) ~= "function" or type(weapon.getScriptItem) ~= "function"
            or type(weapon.getSoundRadius) ~= "function" then return false end
    local script, parts = weapon:getScriptItem(), weapon:getAllWeaponParts()
    if script == nil or type(script.getSoundRadius) ~= "function" then return false end
    if parts ~= nil then
        if type(parts.size) ~= "function" or type(parts.get) ~= "function" then return false end
        local count = tonumber(parts:size())
        if count == nil or count < 0 or count > 32 or count ~= math.floor(count) then return false end
        for index = 0, count - 1 do
            local part = parts:get(index)
            if part == nil or type(part.getFullType) ~= "function" then return false end
        end
    end
    return combat.isSuppressed(weapon, "") == true
end

function Sniper.noteShot(cue, now)
    if not Sniper.authoritative() or type(cue) ~= "table" then return false end
    local source, weapon = cue.source, cue.weapon
    if not Sniper.liveBody(source) or weapon == nil or type(weapon.isAimedFirearm) ~= "function"
            or weapon:isAimedFirearm() ~= true then return false end
    local options = ProjectALife.Settings.current or ProjectALife.Settings.read()
    if options.combatSniperAwareness <= 0 then return false end
    now = tonumber(now) or Sniper.now()
    local data = type(source.getModData) == "function" and source:getModData() or {}
    local key = data.ProjectALifeUID
    if key == nil and type(source.getUsername) == "function" then key = source:getUsername() end
    if key == nil then key = Sniper.playerKey(source) end
    if key == nil then Sniper.reject("noKey") return false end
    key = tostring(key)
    local previous = Sniper.shots[key]
    if previous ~= nil and now >= previous and now - previous < (cue.kind == "hit" and 1500 or Sniper.limits.shotMs) then
        for index = #Sniper.recent, 1, -1 do
            local shot = Sniper.recent[index]
            if shot.key == key and shot.atMs == previous then return Sniper.upgrade(shot, cue, now) end
        end
        return false
    end
    local x, y, z = Sniper.xy(source)
    if x == nil then return false end
    if #Sniper.queue >= Sniper.limits.queue then Sniper.metrics.rejected = Sniper.metrics.rejected + 1 return false end
    local fx, fy
    if type(source.getForwardDirection) == "function" then
        local direction = source:getForwardDirection()
        if direction ~= nil and type(direction.getX) == "function" and type(direction.getY) == "function" then
            fx, fy = direction:getX(), direction:getY()
        end
    end
    local targetX, targetY, targetZ = Sniper.xy(cue.target)
    if targetX ~= nil then fx, fy = targetX - x, targetY - y end
    if not Sniper.finite(fx) or not Sniper.finite(fy) then return false end
    local length = math.sqrt(fx * fx + fy * fy)
    if length < 0.001 then return false end
    fx, fy = fx / length, fy / length
    local radius = type(weapon.getSoundRadius) == "function" and tonumber(weapon:getSoundRadius()) or 0
    radius = math.max(0, math.min(120, radius or 0))
    local suppressed = Sniper.isSuppressed(weapon, radius)
    local victim = cue.record
    local targetGroup = type(victim) == "table" and Sniper.group(victim) or nil
    local registry = ProjectALife.ActorRegistry
    local sourceRecord = data.ProjectALifeUID ~= nil and registry ~= nil and registry.peek(data.ProjectALifeUID) or nil
    local maxRange = type(weapon.getMaxRange) == "function" and tonumber(weapon:getMaxRange()) or 0
    local scoped = maxRange >= options.combatSniperAwarenessTiles
    if type(weapon.getWeaponPart) == "function" and weapon:getWeaponPart("Scope") ~= nil then scoped = true end
    local shot = { key = key, x = x, y = y, z = z, fx = fx, fy = fy,
        tx = targetX, ty = targetY, tz = targetZ, kind = cue.kind or "shot",
        victim = type(victim) == "table" and victim.uid or nil, victimGroup = targetGroup,
        victimFaction = type(victim) == "table" and victim.factionId or nil,
        sourceFaction = type(sourceRecord) == "table" and sourceRecord.factionId or nil,
        sourceGroup = data.ProjectALifeGroupId, sourceUid = data.ProjectALifeUID,
        playerKey = type(source.getUsername) == "function" and tostring(source:getUsername()) or nil,
        sourcePlayer = type(instanceof) == "function" and instanceof(source, "IsoPlayer") and source or nil,
        zombieTarget = cue.target ~= nil and type(instanceof) == "function" and instanceof(cue.target, "IsoZombie")
            and type(victim) ~= "table" and type(cue.target.getModData) == "function"
            and cue.target:getModData().ProjectALifeUID == nil,
        radius = radius, suppressed = suppressed, scoped = scoped, minimum = options.combatSniperAwarenessTiles,
        percent = options.combatSniperAwareness, atMs = now, untilMs = now + Sniper.limits.queueMs,
        cursor = 1, done = {}, count = 0, deaths = {} }
    Sniper.queue[#Sniper.queue + 1] = shot
    if #Sniper.recent >= 16 then table.remove(Sniper.recent, 1) end
    Sniper.recent[#Sniper.recent + 1] = shot
    Sniper.shots[key] = now
    Sniper.metrics.shots = Sniper.metrics.shots + 1
    Sniper.metrics.queuedPeak = math.max(Sniper.metrics.queuedPeak, #Sniper.queue)
    return true
end

function Sniper.upgrade(shot, cue, now)
    if cue.kind ~= "hit" and cue.kind ~= "kill" then return false end
    if now < shot.atMs or now - shot.atMs > 1500 then return false end
    local victim = cue.record
    if type(victim) ~= "table" then return false end
    local x, y, z = Sniper.xy(cue.target)
    if x == nil and type(victim.worldPosition) == "table" then
        x, y, z = victim.worldPosition.x, victim.worldPosition.y, victim.worldPosition.z
    end
    if not Sniper.finite(x) or not Sniper.finite(y) or not Sniper.finite(z) then return false end
    local stamp = tostring(victim.uid) .. ":" .. tostring(victim.generation)
    if cue.kind == "kill" then
        if shot.victim ~= victim.uid or shot.kind ~= "hit" or shot.deaths[stamp] then return false end
        shot.deaths[stamp] = true
    end
    shot.victim, shot.victimGroup, shot.kind = victim.uid, Sniper.group(victim), cue.kind
    shot.zombieTarget = false
    shot.victimFaction = victim.factionId
    shot.tx, shot.ty, shot.tz = x, y, z
    shot.cursor = 1
    for index = 1, #Sniper.queue do if Sniper.queue[index] == shot then return true end end
    if #Sniper.queue >= Sniper.limits.queue then return false end
    Sniper.queue[#Sniper.queue + 1] = shot
    return true
end

function Sniper.noteKill(source, victim, shell, now)
    if not Sniper.authoritative() or source == nil then return false end
    now = tonumber(now) or Sniper.now()
    local data = type(source.getModData) == "function" and source:getModData() or {}
    local key = data.ProjectALifeUID
    if key == nil and type(source.getUsername) == "function" then key = source:getUsername() end
    if key == nil then key = Sniper.playerKey(source) end
    for index = #Sniper.recent, 1, -1 do
        local shot = Sniper.recent[index]
        if shot.key == tostring(key) then
            return Sniper.upgrade(shot, { target = shell, record = victim, kind = "kill" }, now)
        end
    end
    return false
end

function Sniper.seen(shell, x, y, z)
    local sight = ProjectALife.Sight
    if sight == nil or type(sight.between) ~= "function" or type(sight.hides) ~= "function" then return false end
    local sx, sy, sz = Sniper.xy(shell)
    if sx == nil then return false end
    return sight.between(sx, sy, sz, x, y, z) == "clear"
end

function Sniper.friendlyShot(record, shot)
    local stance = Sniper.stanceOf(record, shot)
    return stance == "friendly" or stance == "allied"
end

function Sniper.stanceOf(record, shot)
    local relations = ProjectALife.Relations
    if relations == nil then return nil end
    local stance
    if shot.sourcePlayer ~= nil and type(relations.playerStance) == "function" then
        stance = relations.playerStance(record, shot.sourcePlayer)
    elseif shot.sourceUid ~= nil and type(relations.status) == "function" then
        local registry = ProjectALife.ActorRegistry
        local source = registry ~= nil and registry.peek(shot.sourceUid) or nil
        if source ~= nil then stance = relations.status(record, source) end
    end
    return stance
end

function Sniper.nearHit(shot, x, y)
    if shot.tx == nil or shot.ty == nil or (shot.kind ~= "hit" and shot.kind ~= "kill") then return false end
    local reach = Sniper.calmSettings.nearHitTiles
    return (x - shot.tx) ^ 2 + (y - shot.ty) ^ 2 <= reach * reach
end

function Sniper.strength(shot, facts)
    if facts.victim or facts.evidence == "hit" then return 4 end
    if facts.evidence == "kill" or Sniper.nearHit(shot, facts.x, facts.y) then return 3 end
    if facts.evidence == "crack" then return 2 end
    return 1
end

function Sniper.cueFor(record, shell, shot)
    if not Sniper.liveBody(shell) or record.uid == shot.sourceUid then return nil end
    local group = Sniper.group(record)
    if shot.sourceGroup ~= nil and group == tostring(shot.sourceGroup) then return Sniper.reject("sameGroup") end
    local direct = record.uid == shot.victim and shot.kind == "hit"
    if not direct and (shot.zombieTarget == true or Sniper.friendlyShot(record, shot)) then return Sniper.reject("friendly") end
    local x, y, z = Sniper.xy(shell)
    local sniped = direct and Sniper.snipedOn()
    if x == nil or math.abs(z - shot.z) > (sniped and 4.5 or 0.5) then return Sniper.reject("floor") end
    local dx, dy = x - shot.x, y - shot.y
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance > Sniper.limits.range then return Sniper.reject("range") end
    if distance < shot.minimum and not shot.scoped and not sniped then return Sniper.reject("short") end
    if distance < 4 then return Sniper.reject("near") end
    local along = dx * shot.fx + dy * shot.fy
    local across = math.abs(dx * -shot.fy + dy * shot.fx)
    local crack = along > 0 and along <= Sniper.limits.range and across <= 3
        and Sniper.seen(shell, shot.x, shot.y, shot.z)
    local kill = shot.kind == "kill" and shot.tx ~= nil
        and (x - shot.tx) ^ 2 + (y - shot.ty) ^ 2 <= 1600
        and Sniper.seen(shell, shot.tx, shot.ty, shot.tz)
    local noise = distance <= shot.radius
    if noise and not direct and not crack and not kill and Sniper.calmOn() and not Sniper.nearHit(shot, x, y)
            and (distance > Sniper.calmSettings.noiseTiles or Sniper.stanceOf(record, shot) == "careful") then
        noise = false
    end
    if not direct and not crack and not kill and not noise and not shot.done[group] then return Sniper.reject("noCue") end
    return { x = x, y = y, z = z, distance = distance, group = group,
        victim = shot.victimGroup == group, evidence = direct and "hit" or kill and "kill" or crack and "crack" or "noise" }
end

function Sniper.role(record, shell, shot, facts)
    local fear = ProjectALife.ModuleFear
    local class = fear ~= nil and type(fear.memberClass) == "function" and fear.memberClass(record) or nil
    local memory = type(record.memory) == "table" and record.memory or {}
    local data = type(shell.getModData) == "function" and shell:getModData() or {}
    local aiming = tonumber(data.ProjectALifeAiming) or 0
    local trained = class == "military" or class == "police"
        or memory.conduct == "sniper" or memory.conduct == "gunner"
    local faction = ProjectALife.Catalog.faction(record.factionId)
    local stance = type(faction) == "table" and type(faction.relations) == "table" and faction.relations.player or nil
    local layers = ProjectALife.RelationLayers
    if shot.sourceFaction ~= nil and layers ~= nil then
        stance = layers.towardFaction(faction, ProjectALife.Catalog.faction(shot.sourceFaction))
    end
    local allied = false
    if shot.victimFaction ~= nil and layers ~= nil then
        local relation = layers.towardFaction(faction, ProjectALife.Catalog.faction(shot.victimFaction))
        allied = relation == "friendly" or relation == "allied"
    end
    if facts.victim then return "cover", trained end
    if trained and (stance == "hostile" or allied) and aiming >= 8 and Sniper.roll(10) == 0 then return "counter", trained end
    if stance == "hostile" or (trained and allied) then return "advance", trained end
    return "flee", trained
end

function Sniper.accept(record, shell, shot, facts, now)
    local prior = Sniper.active[record.uid]
    local rank = facts.victim and 3 or facts.evidence == "kill" and 2 or 1
    local upgrading = prior ~= nil and prior.shotKey == shot.key and prior.shotAtMs == shot.atMs
        and rank > (tonumber(prior.cueRank) or 0) and now < prior.untilMs
    local calm, strength, stronger = Sniper.calmOn(), Sniper.strength(shot, facts), false
    if calm and not upgrading then
        local last = Sniper.lastCue[record.uid]
        if last ~= nil and now >= last.atMs and now < last.untilMs then
            local sameShot = prior ~= nil and prior.shotKey == shot.key and prior.shotAtMs == shot.atMs
            stronger = not sameShot and (strength > last.strength
                or (strength == last.strength and facts.distance <= last.distance - Sniper.calmSettings.closerTiles))
            if not stronger then
                Sniper.metrics.calmSkips = (tonumber(Sniper.metrics.calmSkips) or 0) + 1
                return false
            end
        end
    end
    if prior ~= nil and now - prior.atMs < Sniper.limits.actorMs and not upgrading and not stronger then return Sniper.reject("actorBusy") end
    local groupAt = Sniper.groups[facts.group]
    if not shot.done[facts.group] then
        if shot.count >= Sniper.limits.groups or (groupAt ~= nil and now - groupAt < Sniper.limits.groupMs) then return Sniper.reject("groupCap") end
        if Sniper.roll(100) >= shot.percent * (shot.suppressed and 0.5 or 1) then return Sniper.reject("roll") end
        shot.done[facts.group], shot.count = true, shot.count + 1
        Sniper.groups[facts.group] = now
        Sniper.metrics.groups = Sniper.metrics.groups + 1
    end
    local kind, trained = Sniper.role(record, shell, shot, facts)
    local degrees = math.min(30, 15 + facts.distance / 40)
    if shot.suppressed then degrees = degrees * 0.4 end
    local angle = math.rad(degrees * (Sniper.roll(2) == 0 and -1 or 1))
    local dx, dy = shot.x - facts.x, shot.y - facts.y
    local scale = 0.8
    local origin = { x = facts.x + (dx * math.cos(angle) - dy * math.sin(angle)) * scale,
        y = facts.y + (dx * math.sin(angle) + dy * math.cos(angle)) * scale, z = shot.z }
    local untilMs = now + (shot.suppressed and 10000 or Sniper.limits.leaseMs)
    if upgrading then origin, degrees, untilMs = prior.origin, prior.errorDegrees, prior.untilMs end
    local fear = ProjectALife.ModuleFear
    local score = fear ~= nil and type(fear.score) == "function"
        and fear.score({ crowd = 1, loss = shot.kind == "kill", armed = trained, courage = trained and 0.25 or 1 }) or 1
    Sniper.active[record.uid] = { generation = record.generation, atMs = now,
        untilMs = untilMs, origin = origin, shotKey = shot.key, shotAtMs = shot.atMs, cueRank = rank,
        kind = kind, trained = trained, errorDegrees = degrees, fear = score, nextLegMs = now,
        evidence = facts.evidence, warned = false }
    if upgrading then
        Sniper.active[record.uid].warned = prior.warned
        Sniper.metrics.upgrades = (tonumber(Sniper.metrics.upgrades) or 0) + 1
    end
    if calm then
        local last = Sniper.lastCue[record.uid]
        if upgrading and last ~= nil and last.strength > strength then strength = last.strength end
        Sniper.lastCue[record.uid] = { strength = strength, distance = facts.distance, atMs = now,
            untilMs = untilMs + Sniper.calmSettings.quietMs }
    end
    Sniper.publish(record.uid, Sniper.active[record.uid])
    Sniper.metrics.reacted = Sniper.metrics.reacted + 1
    Sniper.metrics[kind] = Sniper.metrics[kind] + 1
    if shot.suppressed then Sniper.metrics.suppressed = Sniper.metrics.suppressed + 1 end
    return true
end

function Sniper.publish(uid, reaction)
    if not Sniper.authoritative() then return end
    local registry = ProjectALife.ActorRegistry
    local record = registry ~= nil and type(registry.peek) == "function" and registry.peek(uid) or nil
    if record ~= nil and type(registry.updateTransient) == "function" then
        registry.updateTransient(uid, record.revision, function(current)
            current.memory = current.memory or {}
            current.memory.sniperReaction = reaction
        end, true)
    end
end

function Sniper.valid(reaction, actor, now)
    return type(reaction) == "table" and reaction.generation == actor.generation
        and Sniper.timestamp(reaction.atMs) and Sniper.timestamp(reaction.untilMs)
        and now >= reaction.atMs and now < reaction.untilMs
        and reaction.untilMs - reaction.atMs > 0 and reaction.untilMs - reaction.atMs <= Sniper.limits.leaseMs
        and type(reaction.origin) == "table" and Sniper.finite(reaction.origin.x)
        and Sniper.finite(reaction.origin.y) and Sniper.finite(reaction.origin.z)
        and ({ cover = true, flee = true, advance = true, counter = true })[reaction.kind] == true
end

function Sniper.expire(uid, reaction)
    local decisions, ledger = ProjectALife.DecisionLoop, ProjectALife.ActionLedger
    local state = decisions ~= nil and decisions.states[uid] or nil
    if state ~= nil and state.sniperLease == reaction then
        if ledger ~= nil then ledger.cancelActor(uid, reaction.generation, "sniper_expired") end
        decisions.states[uid] = { kind = "idle", intent = "sniper_expired", cooldownUntilMs = 0 }
    end
    Sniper.standUp(Sniper.shell(uid))
    Sniper.active[uid] = nil
    if Sniper.authoritative() then Sniper.publish(uid, nil) end
    Sniper.metrics.expired = Sniper.metrics.expired + 1
end

function Sniper.step(now)
    if not Sniper.authoritative() then return 0 end
    now = tonumber(now) or Sniper.now()
    local m, limit = Sniper.metrics, Sniper.limits
    m.lastScanned, m.lastReacted = 0, 0
    local count = 0
    for uid, reaction in pairs(Sniper.active) do
        count = count + 1
        if now < reaction.atMs or now >= reaction.untilMs then Sniper.expire(uid, reaction) end
    end
    for key, at in pairs(Sniper.groups) do if now < at or now - at >= limit.actorMs then Sniper.groups[key] = nil end end
    for key, at in pairs(Sniper.shots) do if now < at or now - at >= limit.queueMs then Sniper.shots[key] = nil end end
    for uid, last in pairs(Sniper.lastCue) do
        if now < last.atMs or now >= last.untilMs then Sniper.lastCue[uid] = nil end
    end
    local registry = ProjectALife.ActorRegistry
    if registry == nil or type(registry.order) ~= "table" then return 0 end
    while #Sniper.queue > 0 and m.lastScanned < limit.scan and m.lastReacted < limit.react do
        local shot = Sniper.queue[1]
        if now < shot.atMs or now >= shot.untilMs or shot.cursor > #registry.order then
            table.remove(Sniper.queue, 1)
        else
            local uid = registry.order[shot.cursor]
            shot.cursor = shot.cursor + 1
            m.lastScanned = m.lastScanned + 1
            local record = registry.peek(uid)
            if count < limit.active and record ~= nil and record.lifecycle == "active" then
                local shell = Sniper.shell(uid)
                local facts = Sniper.cueFor(record, shell, shot)
                if facts ~= nil and Sniper.accept(record, shell, shot, facts, now) then
                    m.lastReacted, count = m.lastReacted + 1, count + 1
                end
            end
        end
    end
    m.scanned = m.scanned + m.lastScanned
    return m.lastReacted
end

function Sniper.react(actor, shell, state, now)
    local reaction = Sniper.active[actor.uid]
    if not Sniper.authoritative() then
        local mirrored = type(actor.memory) == "table" and actor.memory.sniperReaction or nil
        if Sniper.valid(mirrored, actor, now) then
            if reaction == nil or reaction.atMs ~= mirrored.atMs then
                reaction = { generation = mirrored.generation, atMs = mirrored.atMs, untilMs = mirrored.untilMs,
                    origin = mirrored.origin, kind = mirrored.kind, trained = mirrored.trained == true,
                    fear = tonumber(mirrored.fear) or 1, nextLegMs = now, warned = false }
                Sniper.active[actor.uid] = reaction
            end
        else
            if type(actor.memory) == "table" then actor.memory.sniperReaction = nil end
            if reaction ~= nil then Sniper.expire(actor.uid, reaction) end
            if state.sniperLease ~= nil then return ProjectALife.DecisionLoop.states[actor.uid] end
            return nil
        end
    end
    if reaction == nil then return nil end
    if not Sniper.valid(reaction, actor, now)
            or (ProjectALife.Settings.current or ProjectALife.Settings.read()).combatSniperAwareness <= 0 then
        Sniper.expire(actor.uid, reaction)
        if state.sniperLease ~= nil then return ProjectALife.DecisionLoop.states[actor.uid] end
        return nil
    end
    if not Sniper.liveBody(shell) or state.kind == "combat" or state.kind == "retreat" or state.kind == "recovering"
            or state.kind == "healing" or state.intent == "talk_hold" then return nil end
    local data = type(shell.getModData) == "function" and shell:getModData() or {}
    if data.ProjectALifeInjured ~= nil or data.ProjectALifeHealDoneAtMs ~= nil then return nil end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.isBusy) == "function" and traversal.isBusy(shell, now) then return nil end
    local decisions = ProjectALife.DecisionLoop
    if decisions.orders[actor.uid] ~= nil then return nil end
    if state.sniperLease == reaction and state.action ~= nil and state.action.status == "running" then return nil end
    local away = reaction.kind == "flee" or reaction.kind == "cover"
    local calm = away and Sniper.calmOn()
    if calm and state.sniperLease == reaction and state.intent == "sniper_hold" then return state end
    if calm and (tonumber(reaction.legs) or 0) > 0 then return Sniper.hold(actor, shell, state, reaction) end
    if now < reaction.nextLegMs then return nil end
    reaction.nextLegMs = now + 2500
    local x, y, z = Sniper.xy(shell)
    if x == nil then return nil end
    local dx, dy = reaction.origin.x - x, reaction.origin.y - y
    local length = math.max(0.1, math.sqrt(dx * dx + dy * dy))
    dx, dy = dx / length, dy / length
    local leg = away and math.min(12, 7 + reaction.fear) or 8
    local side = Sniper.roll(2) == 0 and -1 or 1
    local direction = away and -1 or 1
    local lateral = away and 8 or 4
    local goal = { x = x + dx * leg * direction - dy * lateral * side,
        y = y + dy * leg * direction + dx * lateral * side, z = z }
    local cover = ProjectALife.ModuleCover
    if away and cover ~= nil and type(cover.find) == "function" then
        local point = { getX = function() return reaction.origin.x end,
            getY = function() return reaction.origin.y end, getZ = function() return reaction.origin.z end }
        local found = cover.find(shell, point, { away = true })
        if found ~= nil then goal = found end
    end
    if not reaction.warned then
        reaction.warned = true
        local speech = ProjectALife.Speech
        if speech ~= nil and type(speech.bark) == "function" then
            speech.bark(actor, shell, "SNIPER_WARNING", { records = { { t = "Distant rifle! Get off that line!" } },
                context = { activity = reaction.kind }, scope = "ambient" })
        end
    end
    local advanceFire = reaction.kind == "advance" and Sniper.snipedOn()
    if reaction.kind == "cover" or reaction.kind == "counter" or advanceFire then
        local gunner = ProjectALife.ModuleGunner
        if (reaction.trained or advanceFire) and gunner ~= nil and type(gunner.order) == "function" then
            gunner.order(actor, shell, reaction.origin, now)
        end
    end
    local ledger = ProjectALife.ActionLedger
    if state.action ~= nil and ledger ~= nil then ledger.cancelActor(actor.uid, actor.generation, "sniper_reaction") end
    if calm then
        reaction.legs = (tonumber(reaction.legs) or 0) + 1
        Sniper.standUp(shell)
    end
    local moved = decisions.startMovement(actor, shell, goal, "sniper_" .. reaction.kind,
        { pace = away and "run" or "walk", timeoutMs = math.min(6000, reaction.untilMs - now), tolerance = 1.2 })
    if moved ~= nil then moved.sniperLease = reaction return moved end
    Sniper.metrics.refused = Sniper.metrics.refused + 1
    if calm then return Sniper.hold(actor, shell, state, reaction) end
    return nil
end

function Sniper.hold(actor, shell, state, reaction)
    local ledger = ProjectALife.ActionLedger
    if state.action ~= nil and ledger ~= nil then ledger.cancelActor(actor.uid, actor.generation, "sniper_hold") end
    local data = type(shell.getModData) == "function" and shell:getModData() or nil
    if type(data) == "table" then
        data.ProjectALifeSneakWant, data.ProjectALifeSneakUntilMs = true, reaction.untilMs
        data.ProjectALifeSniperCrouch = true
    end
    Sniper.metrics.holds = (tonumber(Sniper.metrics.holds) or 0) + 1
    return { kind = "idle", intent = "sniper_hold", cooldownUntilMs = reaction.untilMs, sniperLease = reaction }
end

function Sniper.standUp(shell)
    local data = shell ~= nil and type(shell.getModData) == "function" and shell:getModData() or nil
    if type(data) ~= "table" or data.ProjectALifeSniperCrouch ~= true then return false end
    data.ProjectALifeSneakWant, data.ProjectALifeSneakUntilMs, data.ProjectALifeSniperCrouch = nil, nil, nil
    return true
end

function Sniper.reset()
    for uid, reaction in pairs(Sniper.active) do Sniper.expire(uid, reaction) end
    Sniper.queue, Sniper.active, Sniper.groups, Sniper.shots, Sniper.recent = {}, {}, {}, {}, {}
    Sniper.lastCue = {}
    Sniper.metrics = { shots = 0, rejected = 0, scanned = 0, reacted = 0, groups = 0, expired = 0,
        cover = 0, flee = 0, advance = 0, counter = 0, suppressed = 0, refused = 0,
        lastScanned = 0, lastReacted = 0, queuedPeak = 0 }
end

function Sniper.qa()
    local m = Sniper.metrics
    return "[ALIFE-QA] sniper shots=" .. tostring(m.shots) .. " groups=" .. tostring(m.groups)
        .. " reacted=" .. tostring(m.reacted) .. " scanned=" .. tostring(m.scanned)
        .. " expired=" .. tostring(m.expired) .. " refused=" .. tostring(m.refused)
        .. " queue=" .. tostring(#Sniper.queue) .. " peak=" .. tostring(m.queuedPeak) .. Sniper.qaExtra()
end

return Sniper
