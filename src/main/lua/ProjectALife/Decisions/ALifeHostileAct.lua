require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Combat/ALifeSniperAwareness"
require "ProjectALife/Combat/ALifeUnseenFire"

ProjectALife = ProjectALife or {}

local Act = {
    settings = {
        enabled = true,
        carefulCrews = true,
        aimDebounceMs = 350,
        aimGapMs = 1000,
        aimRange = 16,
        aimSlackDegrees = 10,
        shotRange = 25,
        shotSlackDegrees = 8,
        shotPointBlank = 3,
        shotGapMs = 250,
        crewRadius = 40,
        zombieCover = true,
        coverScanCap = 1000,
        animalScanCap = 128,
        coverCacheMs = 350,
        windowMs = 60000,
        maxWindowMs = 65000,
        grudgeMs = 12000,
        refreshMs = 4000,
        pruneMs = 30000,
    },
    aimSince = {},
    aimSeen = {},
    coverAt = {},
    turnedAt = {},
    shotAt = {},
    nextPruneAtMs = 0,
    metrics = { aim = 0, shot = 0, hit = 0, kill = 0, crews = 0, members = 0, holdups = 0, standoffs = 0, skipped = 0, covered = 0 },
}
ProjectALife.HostileAct = Act

Act.moveIntents = {
    robbery_close = true, robbery_leave = true, standoff_close = true, standoff_post = true,
    standoff_flank = true, standoff_leave = true,
}

function Act.now()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Act.reset()
    Act.aimSince, Act.aimSeen, Act.coverAt, Act.turnedAt, Act.shotAt = {}, {}, {}, {}, {}
    Act.nextPruneAtMs = 0
    Act.metrics = { aim = 0, shot = 0, hit = 0, kill = 0, crews = 0, members = 0, holdups = 0, standoffs = 0, skipped = 0, covered = 0 }
end

function Act.keyOf(player)
    if player == nil then return nil end
    local reputation = ProjectALife.Reputation
    if reputation ~= nil and type(reputation.playerKey) == "function" then
        local key = reputation.playerKey(player)
        if key ~= nil then return tostring(key) end
    end
    local speech = ProjectALife.Speech
    if speech ~= nil and type(speech.playerKey) == "function" then return speech.playerKey(player) end
    return nil
end

function Act.live(memory, key, now)
    if type(memory) ~= "table" or key == nil then return false end
    local map = memory.hostileAct
    if type(map) ~= "table" then return false end
    local untilMs = tonumber(map[key])
    if untilMs == nil then return false end
    now = tonumber(now) or Act.now()
    return now < untilMs and untilMs - now <= Act.settings.maxWindowMs
end

function Act.groupKeyOf(record)
    local memory = type(record) == "table" and type(record.memory) == "table" and record.memory or nil
    if memory == nil then return nil end
    if memory.groupId ~= nil then return "g:" .. tostring(memory.groupId) end
    if memory.outpostId ~= nil then return "o:" .. tostring(memory.outpostId) end
    return nil
end

function Act.shellFor(uid)
    local talk = ProjectALife.Talk
    if talk ~= nil and type(talk.shellFor) == "function" then return talk.shellFor(uid) end
    local watchdog = ProjectALife.Watchdog
    local binding = watchdog ~= nil and type(watchdog.bindings) == "table" and watchdog.bindings[uid] or nil
    if binding ~= nil then return binding.shell end
    return nil
end

function Act.xy(body)
    if body == nil or type(body.getX) ~= "function" or type(body.getY) ~= "function" then return nil end
    local z = 0
    if type(body.getZ) == "function" then z = body:getZ() end
    return body:getX(), body:getY(), z
end

function Act.alive(body)
    if body == nil then return false end
    if type(body.isDead) ~= "function" then return true end
    return body:isDead() ~= true
end

function Act.crewOf(record, anchor)
    local list = {}
    local registry = ProjectALife.ActorRegistry
    if type(record) ~= "table" or registry == nil or type(registry.each) ~= "function" then return list end
    local memory = type(record.memory) == "table" and record.memory or {}
    local groupId, outpostId = memory.groupId, memory.outpostId
    local ask = ProjectALife.GroupAsk
    if groupId == nil and outpostId == nil and ask ~= nil and ask.enabled() then
        for _, mate in ipairs(ask.membersOf(record, Act.shellFor(record.uid), Act.now()).list) do
            list[#list + 1] = { record = mate.record, shell = mate.shell }
        end
        if #list > 0 then return list end
    end
    local ax, ay = Act.xy(anchor)
    local reach = Act.settings.crewRadius ^ 2
    registry.each(function(other)
        if type(other) ~= "table" or other.lifecycle ~= "active" then return end
        local m = type(other.memory) == "table" and other.memory or {}
        local same = other.uid == record.uid or (groupId ~= nil and m.groupId == groupId)
            or (outpostId ~= nil and m.outpostId == outpostId)
        if not same then return end
        local shell = Act.shellFor(other.uid)
        local sx, sy = Act.xy(shell)
        if sx == nil and type(other.worldPosition) == "table" then
            sx, sy = tonumber(other.worldPosition.x), tonumber(other.worldPosition.y)
        end
        if ax ~= nil and sx ~= nil and (sx - ax) ^ 2 + (sy - ay) ^ 2 > reach then return end
        list[#list + 1] = { record = other, shell = shell }
    end)
    return list
end

function Act.shares(uids, set)
    if type(uids) ~= "table" then return false end
    for index = 1, #uids do
        if set[uids[index]] == true then return true end
    end
    return false
end

function Act.restraint(record, key, now)
    local memory = type(record) == "table" and type(record.memory) == "table" and record.memory or nil
    if memory == nil or key == nil then return nil end
    local robbery = memory.robbery
    if type(robbery) == "table" and robbery.playerKey == key and robbery.phase ~= "execute" then return "holdup" end
    local truce = memory.robberyTruce
    if type(truce) == "table" and (tonumber(truce[key]) or 0) > now then return "truce" end
    local standoff = ProjectALife.Standoff
    if standoff ~= nil and type(standoff.holdsFor) == "function" and standoff.holdsFor(memory, key, now) == true then
        return "standoff"
    end
    local tolerated = memory.tolerateUntil
    if type(tolerated) == "table" and (tonumber(tolerated[key]) or 0) > now then return "tolerated" end
    return nil
end

function Act.leaseArmed(record, player, key, now)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("hostileact_tolerated_scope") ~= true then return true end
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" or type(relations.baselineStance) ~= "function" then
        return true
    end
    local okStance, stance = pcall(relations.playerStance, record, player)
    if okStance and stance == "friendly" then return false end
    local memory = type(record.memory) == "table" and record.memory or {}
    if type(memory.carefulPlayerKeys) == "table" then
        local wary = tonumber(memory.carefulPlayerKeys[key])
        if wary ~= nil and now < wary then return true end
    end
    local okBase, base = pcall(relations.baselineStance, record, player)
    return okBase and (base == "careful" or base == "hostile")
end

function Act.sees(shell, player)
    local careful = ProjectALife.ModuleCareful
    if careful ~= nil and type(careful.lineOfSight) == "function" then
        return careful.lineOfSight(shell, player) == true
    end
    return true
end

function Act.scope(record, player, key, now)
    if type(record) ~= "table" or record.lifecycle ~= "active" or key == nil then return nil end
    local memory = type(record.memory) == "table" and record.memory or {}
    if type(memory.guest) == "table" or type(memory.visit) == "table" then return nil end
    local ordered = memory.orderedTo
    if type(ordered) == "table" and ordered.playerKey == key then return nil end
    local label = Act.restraint(record, key, now)
    if label == "tolerated" and not Act.leaseArmed(record, player, key, now) then label = nil end
    if label ~= nil then return label end
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" then return nil end
    local ok, stance = pcall(relations.playerStance, record, player)
    if not ok then return nil end
    if stance == "careful" then
        if Act.settings.carefulCrews ~= true then return nil end
        return "careful"
    end
    if stance == "hostile" then
        local fair = ProjectALife.Fairness
        if fair ~= nil and type(fair.underAttack) == "function" and fair.underAttack(record, player, now) == true then
            return nil
        end
        return "warning"
    end
    return nil
end

function Act.writeWindow(uids, key, now)
    local registry = ProjectALife.ActorRegistry
    if registry == nil or #uids == 0 then return false end
    local expiry = now + Act.settings.windowMs
    local limit = Act.settings.maxWindowMs
    local function mutation(record)
        record.memory = type(record.memory) == "table" and record.memory or {}
        local memory = record.memory
        local map = {}
        if type(memory.hostileAct) == "table" then
            for other, untilMs in pairs(memory.hostileAct) do
                if type(untilMs) == "number" and untilMs > now and untilMs - now <= limit then map[other] = untilMs end
            end
        end
        map[key] = expiry
        memory.hostileAct = map
        if type(memory.robberyTruce) == "table" then memory.robberyTruce[key] = nil end
        if type(memory.standoffTruce) == "table" then memory.standoffTruce[key] = nil end
        if type(memory.tolerateUntil) == "table" then memory.tolerateUntil[key] = nil end
        if type(memory.carefulPlayerKeys) == "table" then memory.carefulPlayerKeys[key] = nil end
        if type(memory.robbery) == "table" and memory.robbery.playerKey == key then memory.robbery = nil end
    end
    if type(registry.updateMany) ~= "function" then
        for _, uid in ipairs(uids) do
            local current = registry.read(uid)
            if current ~= nil then registry.update(current.uid, current.revision, mutation) end
        end
        return true
    end
    local look = type(registry.peek) == "function" and registry.peek or registry.read
    local pending = {}
    for _, uid in ipairs(uids) do
        if look(uid) ~= nil then pending[#pending + 1] = uid end
    end
    if #pending > 0 then registry.updateMany(pending, mutation) end
    return true
end

function Act.endHoldup(set, key, kind)
    local robbery = ProjectALife.ModuleRobbery
    if robbery == nil then return 0 end
    local ended = 0
    local id = type(robbery.byPlayer) == "table" and robbery.byPlayer[key] or nil
    local state = id ~= nil and type(robbery.active) == "table" and robbery.active[id] or nil
    if type(state) == "table" and state.phase ~= "execute" and Act.shares(state.members, set)
            and type(robbery.execute) == "function" then
        pcall(robbery.execute, state, "hostile_act:" .. kind)
        ended = 1
    end
    if type(robbery.watches) == "table" then
        for _, watch in pairs(robbery.watches) do
            if type(watch) == "table" and watch.playerKey == key and Act.shares(watch.members, set) then
                watch.untilMs = 0
            end
        end
    end
    return ended
end

function Act.endStandoff(record, player, set, key, now)
    local standoff = ProjectALife.Standoff
    if standoff == nil then return 0 end
    local ended = 0
    if type(standoff.stateFor) == "function" and type(standoff.fight) == "function" then
        local held = standoff.stateFor(player)
        if type(held) == "table" and held.phase ~= "done" and Act.shares(held.members, set) then
            pcall(standoff.fight, held, now, "attacked")
            ended = 1
        end
    end
    if type(standoff.breakTruce) == "function" then pcall(standoff.breakTruce, record, key, now) end
    return ended
end

function Act.freeState(decisions, uid, generation)
    local states = decisions.states
    local state = type(states) == "table" and states[uid] or nil
    if type(state) ~= "table" then return end
    if state.kind == "idle" then
        states[uid] = nil
        return
    end
    if state.kind == "movement" and type(state.intent) == "string" and Act.moveIntents[state.intent] == true then
        local ledger = ProjectALife.ActionLedger
        if ledger ~= nil and type(ledger.cancelActor) == "function" then
            ledger.cancelActor(uid, generation, "hostile_act")
        end
        states[uid] = nil
    end
end

function Act.engage(members, player, now)
    local perception, tactics = ProjectALife.Perception, ProjectALife.SquadTactics
    local decisions, combat, executor = ProjectALife.DecisionLoop, ProjectALife.Combat, ProjectALife.Executor
    local health = ProjectALife.Health
    if health ~= nil and type(health.fleeing) == "function" then
        local kept = {}
        for index = 1, #members do
            if health.fleeing(members[index].record.uid, now) then
                Act.metrics.fleeingSkipped = (Act.metrics.fleeingSkipped or 0) + 1
            else
                kept[#kept + 1] = members[index]
            end
        end
        members = kept
    end
    for index = 1, #members do
        local record, shell = members[index].record, members[index].shell
        local uid = record.uid
        if perception ~= nil then
            if type(perception.noteAttacker) == "function" then
                perception.noteAttacker(uid, player, Act.settings.grudgeMs, "player")
            end
            if type(perception.forgetIgnored) == "function" then perception.forgetIgnored(uid) end
        end
        if decisions ~= nil then
            if type(decisions.passiveQuietAtMs) == "table" then decisions.passiveQuietAtMs[uid] = nil end
            Act.freeState(decisions, uid, record.generation)
        end
        if combat ~= nil then
            if type(combat.suppressions) == "table" then combat.suppressions[uid] = nil end
            if type(combat.leashRefusals) == "table" then combat.leashRefusals[uid] = nil end
        end
        if shell ~= nil and executor ~= nil and type(executor.handGrudge) == "function"
                and type(shell.getOwnerPlayer) == "function" then
            local owner = shell:getOwnerPlayer()
            if owner ~= nil then executor.handGrudge(shell, uid, record.generation, owner, now) end
        end
    end
    local first = members[1]
    if tactics ~= nil and type(tactics.reportThreat) == "function" and first ~= nil then
        tactics.reportThreat(first.record, player, "player", now)
    end
end

function Act.turn(record, shell, player, kind, now)
    local settings = Act.settings
    if settings.enabled ~= true or type(record) ~= "table" or player == nil then return false end
    now = tonumber(now) or Act.now()
    local key = Act.keyOf(player)
    if key == nil then return false end
    local id = (Act.groupKeyOf(record) or ("u:" .. tostring(record.uid))) .. "|" .. key
    local last = Act.turnedAt[id]
    if last ~= nil and now >= last and now - last < settings.refreshMs then return true end
    Act.turnedAt[id] = now
    if Act.turnLogOn() then pcall(Act.turnLog, record, shell, player, kind, key, now) end
    local members = Act.crewOf(record, shell or player)
    if #members == 0 then members[1] = { record = record, shell = shell } end
    local uids, set = {}, {}
    for index = 1, #members do
        uids[index] = members[index].record.uid
        set[uids[index]] = true
    end
    local metrics = Act.metrics
    metrics.holdups = metrics.holdups + Act.endHoldup(set, key, kind)
    metrics.standoffs = metrics.standoffs + Act.endStandoff(record, player, set, key, now)
    Act.writeWindow(uids, key, now)
    local fix = ProjectALife.WarnFix
    if fix ~= nil and type(fix.noteProvoked) == "function" then fix.noteProvoked(uids, key, kind, now) end
    Act.engage(members, player, now)
    metrics[kind] = (metrics[kind] or 0) + 1
    metrics.crews = metrics.crews + 1
    metrics.members = metrics.members + #members
    return true
end

function Act.prune(now)
    if now < Act.nextPruneAtMs then return end
    Act.nextPruneAtMs = now + Act.settings.pruneMs
    for id, seen in pairs(Act.aimSeen) do
        if now < seen or now - seen >= Act.settings.pruneMs then
            Act.aimSeen[id], Act.aimSince[id] = nil, nil
        end
    end
    for id, at in pairs(Act.turnedAt) do
        if now < at or now - at >= Act.settings.windowMs then Act.turnedAt[id] = nil end
    end
    for id, hit in pairs(Act.coverAt) do
        if now < hit.atMs or now - hit.atMs >= Act.settings.pruneMs then Act.coverAt[id] = nil end
    end
    for id, at in pairs(Act.shotAt) do
        if now < at or now - at >= Act.settings.pruneMs then Act.shotAt[id] = nil end
    end
end

function Act.debounced(record, key, now)
    local settings = Act.settings
    local id = tostring(record.uid) .. "|" .. key
    local seen = Act.aimSeen[id]
    if Act.aimSince[id] == nil or seen == nil or now < seen or now - seen > settings.aimGapMs then
        Act.aimSince[id] = now
    end
    Act.aimSeen[id] = now
    return now - Act.aimSince[id] >= settings.aimDebounceMs
end

function Act.zombieBodies(now)
    local perception = ProjectALife.Perception
    if perception == nil or type(perception.snapshotFor) ~= "function" then return nil end
    local ok, snapshot = pcall(perception.snapshotFor, now)
    if not ok or type(snapshot) ~= "table" or type(snapshot.bodies) ~= "table" then return nil end
    return snapshot.bodies
end

function Act.facing(player)
    local ok, fx, fy = pcall(function()
        local facing = player:getForwardDirection()
        return facing:getX(), facing:getY()
    end)
    if not ok or type(fx) ~= "number" or type(fy) ~= "number" then return nil end
    local length = math.sqrt(fx * fx + fy * fy)
    if length < 0.001 then return nil end
    return fx / length, fy / length
end

function Act.animalBodies()
    local cell = type(getCell) == "function" and getCell() or nil
    if cell == nil or type(cell.getAnimals) ~= "function" then return nil end
    local ok, list = pcall(cell.getAnimals, cell)
    if not ok or list == nil or type(list.size) ~= "function" or type(list.get) ~= "function" then return nil end
    local rows = {}
    for index = 0, math.min(list:size(), Act.settings.animalScanCap) - 1 do
        local body = list:get(index)
        local x, y, z = Act.xy(body)
        if x ~= nil then rows[#rows + 1] = { x = x, y = y, z = z, body = body } end
    end
    return rows
end

function Act.rowsCover(rows, px, py, pz, fx, fy, reach, slackDegrees, half)
    local count = math.min(#rows, Act.settings.coverScanCap)
    for index = 1, count do
        local row = rows[index]
        local dx, dy = row.x - px, row.y - py
        local flat = dx * dx + dy * dy
        if flat < reach and flat > 0.01 and math.abs((tonumber(row.z) or pz) - pz) < 1.5 then
            local distance = math.sqrt(flat)
            local allowed = math.min(180, slackDegrees + math.deg(math.atan(half / distance)))
            if (dx * fx + dy * fy) / distance >= math.cos(math.rad(allowed)) and Act.alive(row.body) then
                return true
            end
        end
    end
    return false
end

function Act.zombieNearer(player, shell, slackDegrees, now)
    local settings = Act.settings
    if settings.zombieCover ~= true then return false end
    local rows = Act.zombieBodies(now)
    local animals = Act.animalBodies()
    if (rows == nil or #rows == 0) and (animals == nil or #animals == 0) then return false end
    local px, py, pz = Act.xy(player)
    local sx, sy = Act.xy(shell)
    local fx, fy = Act.facing(player)
    if px == nil or sx == nil or fx == nil then return false end
    local watch = ProjectALife.ThreatWatch
    local half = watch ~= nil and type(watch.settings) == "table" and tonumber(watch.settings.bodyHalfWidth) or 0.4
    local reach = (sx - px) ^ 2 + (sy - py) ^ 2
    if rows ~= nil and Act.rowsCover(rows, px, py, pz, fx, fy, reach, slackDegrees, half) then return true end
    return animals ~= nil and Act.rowsCover(animals, px, py, pz, fx, fy, reach, slackDegrees, half)
end

Act.crossCoverTiles = 2
Act.pointBlankSlackDegrees = 35

function Act.on(row)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(row) == true
end

function Act.crossfireOn() return Act.on("hostileact_crossfire_cover") end

function Act.recentCover(player, shell, slackDegrees, now)
    if Act.settings.zombieCover ~= true or not Act.on("hostileact_recent_zombie_cover") then return false end
    local cross = ProjectALife.Crossfire
    local deaths = cross ~= nil and cross.deaths or nil
    local age = cross ~= nil and cross.settings ~= nil and tonumber(cross.settings.recentDeadMs) or nil
    if type(deaths) ~= "table" or #deaths == 0 or age == nil then return false end
    local px, py, pz = Act.xy(player)
    local sx, sy, sz = Act.xy(shell)
    local fx, fy = Act.facing(player)
    if px == nil or sx == nil or fx == nil or math.abs(sz - pz) > 0.5 then return false end
    local reach = (sx - px) ^ 2 + (sy - py) ^ 2
    for _, row in ipairs(deaths) do
        if now >= row.ms and now - row.ms <= age and math.abs(row.z - pz) < 1.5 then
            if (row.x - sx) ^ 2 + (row.y - sy) ^ 2 <= Act.crossCoverTiles ^ 2 then return true end
            local dx, dy = row.x - px, row.y - py
            local flat = dx * dx + dy * dy
            if flat > 0.01 and flat < reach then
                local distance = math.sqrt(flat)
                local allowed = math.min(180, slackDegrees + math.deg(math.atan(0.35 / distance)))
                if (dx * fx + dy * fy) / distance >= math.cos(math.rad(allowed)) then return true end
            end
        end
    end
    return false
end

function Act.zombieAt(shell, tiles, now)
    local rows = Act.zombieBodies(now)
    local sx, sy, sz = Act.xy(shell)
    if rows == nil or sx == nil then return false end
    local reach = tiles * tiles
    for index = 1, math.min(#rows, Act.settings.coverScanCap) do
        local row = rows[index]
        local dx, dy = row.x - sx, row.y - sy
        if dx * dx + dy * dy <= reach and math.abs((tonumber(row.z) or sz) - sz) < 1.5 and Act.alive(row.body) then
            return true
        end
    end
    return false
end

function Act.coveredWithin(record, shell, player, key, now, slackDegrees, tag)
    if Act.recentCover(player, shell, slackDegrees, now) then return true end
    local id = tostring(record.uid) .. "|" .. key .. "|" .. tostring(tag)
    local hit = Act.coverAt[id]
    if hit ~= nil and now >= hit.atMs and now - hit.atMs < Act.settings.coverCacheMs then return hit.covered end
    local covered = Act.zombieNearer(player, shell, slackDegrees, now)
    if not covered and Act.settings.zombieCover == true then covered = Act.zombieAt(shell, Act.crossCoverTiles, now) end
    if hit == nil then
        Act.coverAt[id] = { atMs = now, covered = covered }
    else
        hit.atMs, hit.covered = now, covered
    end
    return covered
end

function Act.shotCounts(record, shell, player, key, flat, now)
    local settings, watch = Act.settings, ProjectALife.ThreatWatch
    if not Act.live(record.memory, key, now) and Act.scope(record, player, key, now) == nil then return false end
    local slack = settings.shotSlackDegrees
    if flat <= settings.shotPointBlank ^ 2 then slack = Act.pointBlankSlackDegrees end
    if watch.aimedAt(player, shell, settings.shotRange, slack, 0) ~= true then return false end
    if Act.coveredWithin(record, shell, player, key, now, slack, "s") then
        Act.metrics.covered = Act.metrics.covered + 1
        return false
    end
    return true
end

function Act.turnLogOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("hostile_turn_log") == true
end

function Act.writeTurnLine(shell, player, text)
    local line = text
    local px, py = Act.xy(player)
    local sx, sy = Act.xy(shell)
    if px ~= nil and sx ~= nil then
        line = line .. " dist=" .. tostring(math.floor(math.sqrt((sx - px) ^ 2 + (sy - py) ^ 2) * 10 + 0.5) / 10)
    end
    local weapon, melee = "none", true
    if player ~= nil and type(player.getPrimaryHandItem) == "function" then
        local item = player:getPrimaryHandItem()
        if item ~= nil then
            weapon = tostring(item:getFullType())
            melee = not Act.firearm(item)
        end
    end
    line = line .. " weapon=" .. weapon .. " melee=" .. tostring(melee)
    print("[ALIFE] hostile_turn " .. line)
    local box = ProjectALife.BlackBox
    if box ~= nil and box.enabled and type(box.note) == "function" and shell ~= nil then
        pcall(box.note, shell, "hostile_turn", line)
    end
end

function Act.turnLog(record, shell, player, kind, key, now)
    local label = "live"
    if not Act.live(record.memory, key, now) then label = tostring(Act.scope(record, player, key, now) or "none") end
    local crew = Act.groupKeyOf(record) or ("u:" .. tostring(record.uid))
    Act.writeTurnLine(shell, player, "uid=" .. tostring(record.uid) .. " crew=" .. crew .. " cause=" .. tostring(kind)
        .. " label=" .. label .. " stance=" .. tostring(Act.stanceOf(record, player)))
end

function Act.covered(record, shell, player, key, now)
    if Act.recentCover(player, shell, Act.settings.aimSlackDegrees, now) then return true end
    local id = tostring(record.uid) .. "|" .. key
    local hit = Act.coverAt[id]
    if hit ~= nil and now >= hit.atMs and now - hit.atMs < Act.settings.coverCacheMs then return hit.covered end
    local covered = Act.zombieNearer(player, shell, Act.settings.aimSlackDegrees, now)
    if hit == nil then
        Act.coverAt[id] = { atMs = now, covered = covered }
    else
        hit.atMs, hit.covered = now, covered
    end
    return covered
end

function Act.noteAim(record, shell, player, now)
    local settings = Act.settings
    if settings.enabled ~= true or type(record) ~= "table" or record.uid == nil or shell == nil or player == nil then
        return false
    end
    now = tonumber(now) or Act.now()
    Act.prune(now)
    local key = Act.keyOf(player)
    if key == nil then return false end
    local label = Act.live(record.memory, key, now) and "live" or Act.scope(record, player, key, now)
    if label == nil then return false end
    local watch = ProjectALife.ThreatWatch
    if watch == nil or type(watch.aimedAt) ~= "function" then return false end
    local unseen = (label == "careful" or label == "warning") and not Act.sees(shell, player)
    if unseen or watch.aimedAt(player, shell, settings.aimRange, settings.aimSlackDegrees, 0) ~= true then
        Act.aimSince[tostring(record.uid) .. "|" .. key] = nil
        return false
    end
    if Act.covered(record, shell, player, key, now) then
        Act.aimSince[tostring(record.uid) .. "|" .. key] = nil
        Act.metrics.covered = Act.metrics.covered + 1
        return false
    end
    local fix = ProjectALife.WarnFix
    local gated = label ~= "live" and fix ~= nil and type(fix.aimGate) == "function" and fix.aimGate(record, shell, player, now) ~= true
    if not Act.debounced(record, key, now) or gated then return false end
    return Act.turn(record, shell, player, "aim", now)
end

function Act.holdoutAim(record, shell, player, now)
    local settings = Act.settings
    if settings.enabled ~= true or type(record) ~= "table" or record.uid == nil or shell == nil or player == nil then
        return false
    end
    now = tonumber(now) or Act.now()
    Act.prune(now)
    local key = Act.keyOf(player)
    if key == nil then return false end
    local armed = false
    if type(player.getPrimaryHandItem) == "function" then
        local item = player:getPrimaryHandItem()
        armed = item ~= nil and type(item.isRanged) == "function" and item:isRanged() == true
    end
    if not armed then return false end
    if Act.on("hostileact_holdout_cover") then
        if not Act.sees(shell, player) or Act.covered(record, shell, player, key, now) then
            Act.aimSince[tostring(record.uid) .. "|" .. key] = nil
            return false
        end
    end
    if not Act.debounced(record, key, now) then return false end
    return Act.turn(record, shell, player, "aim", now)
end

function Act.firearm(weapon)
    return weapon ~= nil and type(weapon.isAimedFirearm) == "function" and weapon:isAimedFirearm() == true
end

function Act.warnShot(record, shell, player, key, now)
    if Act.live(record.memory, key, now) or Act.scope(record, player, key, now) ~= "careful" then return false end
    local fix = ProjectALife.WarnFix
    if fix == nil or type(fix.warnFor) ~= "function" or type(fix.aimGate) ~= "function" then return false end
    if fix.warnFor(record, key, now) ~= nil then return false end
    return fix.aimGate(record, shell, player, now) ~= true
end

function Act.noteShot(player, weapon, now)
    local settings = Act.settings
    if settings.enabled ~= true or player == nil or not Act.firearm(weapon) then return 0 end
    now = tonumber(now) or Act.now()
    local key = Act.keyOf(player)
    if key == nil then return 0 end
    local last = Act.shotAt[key]
    if last ~= nil and now >= last and now - last < settings.shotGapMs then return 0 end
    Act.shotAt[key] = now
    Act.prune(now)
    local registry, watch, speech = ProjectALife.ActorRegistry, ProjectALife.ThreatWatch, ProjectALife.Speech
    if registry == nil or type(registry.each) ~= "function" or watch == nil or type(watch.aimedAt) ~= "function" then
        return 0
    end
    local px, py = Act.xy(player)
    if px == nil then return 0 end
    local speechKey = speech ~= nil and type(speech.playerKey) == "function" and speech.playerKey(player) or nil
    local reach = settings.shotRange ^ 2
    local done, count = {}, 0
    local pending = Act.on("hostileact_warn_first_shot") and {} or nil
    local function countShot(crew, record, shell)
        if pending == nil then
            done[crew] = true
            if Act.turn(record, shell, player, "shot", now) then count = count + 1 end
            return
        end
        local direct = watch.aimedAt(player, shell, settings.shotRange, 0, 0) == true
        if direct or pending[crew] == nil then
            pending[crew] = { record = record, shell = shell, direct = direct }
        end
        if direct then done[crew] = true end
    end
    registry.each(function(record)
        if type(record) ~= "table" or record.lifecycle ~= "active" then return end
        local crew = Act.groupKeyOf(record) or tostring(record.uid)
        if done[crew] then return end
        local shell = Act.shellFor(record.uid)
        local sx, sy = Act.xy(shell)
        if sx == nil or not Act.alive(shell) or (sx - px) ^ 2 + (sy - py) ^ 2 > reach then return end
        if speechKey ~= nil and type(watch.fightingOther) == "function"
                and watch.fightingOther(record, speechKey, now) == true then return end
        if Act.crossfireOn() then
            if Act.shotCounts(record, shell, player, key, (sx - px) ^ 2 + (sy - py) ^ 2, now) then
                countShot(crew, record, shell)
            end
            return
        end
        if watch.aimedAt(player, shell, settings.shotRange, settings.shotSlackDegrees, settings.shotPointBlank) ~= true then
            return
        end
        if (sx - px) ^ 2 + (sy - py) ^ 2 > settings.shotPointBlank ^ 2
                and Act.recentCover(player, shell, settings.shotSlackDegrees, now) then
            Act.metrics.covered = Act.metrics.covered + 1
            return
        end
        if (sx - px) ^ 2 + (sy - py) ^ 2 > settings.shotPointBlank ^ 2
                and Act.zombieNearer(player, shell, settings.shotSlackDegrees, now) then
            Act.metrics.covered = Act.metrics.covered + 1
            return
        end
        if not Act.live(record.memory, key, now) and Act.scope(record, player, key, now) == nil then return end
        countShot(crew, record, shell)
    end)
    if pending ~= nil then
        for _, shot in pairs(pending) do
            if shot.direct or not Act.warnShot(shot.record, shot.shell, player, key, now) then
                if Act.turn(shot.record, shot.shell, player, "shot", now) then count = count + 1 end
            end
        end
    end
    return count
end

Act.witnessTiles = 30
Act.witnessFightPercent = 25
Act.witnessFightLines = {
    "He's a monster, kill him!", "He's shooting people, drop him!", "Take him down, NOW!",
    "That psycho's killing folks, light him up!", "Don't let him walk away from this!",
}
Act.witnessRunLines = {
    "Run, RUN, he's shooting!", "Oh God, go, GO!", "Get out of here, he's crazy!",
    "Move, move, don't look back!", "He just killed him, run!",
}

function Act.witnessOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("react_witness") == true
end

function Act.stanceOf(record, player)
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" or type(record) ~= "table" then return nil end
    local ok, stance = pcall(relations.playerStance, record, player)
    if ok then return stance end
    return nil
end

function Act.witness(player, victim, now, kind)
    if not Act.witnessOn() or Act.settings.enabled ~= true or player == nil or type(victim) ~= "table" then return 0 end
    local registry = ProjectALife.ActorRegistry
    if registry == nil or type(registry.each) ~= "function" then return 0 end
    local key = Act.keyOf(player)
    local px, py = Act.xy(player)
    if key == nil or px == nil then return 0 end
    now = tonumber(now) or Act.now()
    local victimShell = Act.shellFor(victim.uid)
    local vx, vy = Act.xy(victimShell)
    if vx == nil then vx, vy = px, py end
    local defended = Act.stanceOf(victim, player) == "hostile"
    local fix = ProjectALife.WarnFix
    if fix ~= nil and type(fix.witnessDefence) == "function" and fix.witnessDefence(victim, key, now, kind) then defended = true end
    local victimCrew = Act.groupKeyOf(victim) or ("u:" .. tostring(victim.uid))
    local reach = Act.witnessTiles * Act.witnessTiles
    local done, count = {}, 0
    done[victimCrew] = true
    registry.each(function(record)
        if type(record) ~= "table" or record.lifecycle ~= "active" or record.uid == victim.uid then return end
        local crew = Act.groupKeyOf(record) or ("u:" .. tostring(record.uid))
        if done[crew] then return end
        local shell = Act.shellFor(record.uid)
        local sx, sy = Act.xy(shell)
        if sx == nil then return end
        if (sx - vx) ^ 2 + (sy - vy) ^ 2 > reach and (sx - px) ^ 2 + (sy - py) ^ 2 > reach then return end
        local memory = type(record.memory) == "table" and record.memory or {}
        if type(memory.guest) == "table" or type(memory.visit) == "table" then return end
        if type(memory.orderedTo) == "table" and memory.orderedTo.playerKey == key then return end
        local stance = Act.stanceOf(record, player)
        if stance ~= "hostile" and stance ~= "neutral" and stance ~= "careful" then return end
        if not (Act.sees(shell, player) or (victimShell ~= nil and Act.sees(shell, victimShell))) then return end
        done[crew] = true
        if Act.witnessReact(record, shell, player, stance, defended, now) then count = count + 1 end
    end)
    Act.metrics.witnessCrews = (Act.metrics.witnessCrews or 0) + count
    return count
end

function Act.witnessRoll(record)
    local text = tostring(record.uid) .. ":w"
    local h = 7
    for index = 1, #text do h = (h * 31 + string.byte(text, index)) % 1000003 end
    return h % 100
end

function Act.witnessLine(shell, lines)
    local speech = ProjectALife.Speech
    if shell == nil or speech == nil or type(speech.sayLine) ~= "function" or #lines == 0 then return end
    local pick = type(ZombRand) == "function" and ZombRand(#lines) + 1 or 1
    pcall(speech.sayLine, shell, lines[pick], "shout")
end

function Act.witnessReact(record, shell, player, stance, defended, now)
    if stance == "hostile" then
        Act.metrics.witnessFight = (Act.metrics.witnessFight or 0) + 1
        return Act.turn(record, shell, player, "witness", now)
    end
    if not defended and Act.witnessRoll(record) < Act.witnessFightPercent then
        Act.metrics.witnessFight = (Act.metrics.witnessFight or 0) + 1
        Act.witnessLine(shell, Act.witnessFightLines)
        return Act.turn(record, shell, player, "witness", now)
    end
    local orders = ProjectALife.TalkOrders
    if orders == nil or type(orders.runAway) ~= "function" then return false end
    local members = Act.crewOf(record, shell or player)
    if #members == 0 then members[1] = { record = record, shell = shell } end
    for index = 1, #members do
        pcall(orders.runAway, members[index].record, members[index].shell, player, now, false)
    end
    Act.witnessLine(members[1].shell, Act.witnessRunLines)
    Act.metrics.witnessRun = (Act.metrics.witnessRun or 0) + 1
    return true
end

function Act.noteHit(player, record, shell, now)
    local unseen = ProjectALife.UnseenFire
    if unseen ~= nil and type(unseen.noteHit) == "function" then pcall(unseen.noteHit, player, record, shell, now) end
    ProjectALife.SniperAwareness.noteShot({ source = player,
        weapon = player ~= nil and type(player.getPrimaryHandItem) == "function" and player:getPrimaryHandItem() or nil,
        target = shell, record = record, kind = "hit" }, now)
    if ProjectALife.CombatQa3 ~= nil then ProjectALife.CombatQa3.alarm(player, record, shell, now, "hit") end
    if Act.witnessOn() then pcall(Act.witness, player, record, now, "hit") end
    if Act.settings.enabled ~= true or player == nil or type(record) ~= "table" then return false end
    now = tonumber(now) or Act.now()
    local key = Act.keyOf(player)
    if key == nil then return false end
    if not Act.live(record.memory, key, now) and Act.scope(record, player, key, now) == nil then
        Act.metrics.skipped = Act.metrics.skipped + 1
        return false
    end
    return Act.turn(record, shell, player, "hit", now)
end

function Act.noteKill(player, record, now)
    ProjectALife.SniperAwareness.noteKill(player, record,
        type(record) == "table" and Act.shellFor(record.uid) or nil, now)
    local unseen = ProjectALife.UnseenFire
    if unseen ~= nil and type(unseen.noteHit) == "function" and type(record) == "table" then
        pcall(unseen.noteHit, player, record, Act.shellFor(record.uid), now, true)
    end
    if ProjectALife.CombatQa3 ~= nil and type(record) == "table" then
        ProjectALife.CombatQa3.alarm(player, record, Act.shellFor(record.uid), now, "kill")
    end
    if Act.witnessOn() then pcall(Act.witness, player, record, now, "kill") end
    if Act.settings.enabled ~= true or player == nil or type(record) ~= "table" then return false end
    now = tonumber(now) or Act.now()
    local key = Act.keyOf(player)
    if key == nil then return false end
    local peers = Act.crewOf(record, player)
    for index = 1, #peers do
        local peer = peers[index]
        if peer.record.uid ~= record.uid and (Act.live(peer.record.memory, key, now)
                or Act.scope(peer.record, player, key, now) ~= nil) then
            return Act.turn(peer.record, peer.shell, player, "kill", now)
        end
    end
    return false
end

function Act.onWeaponSwing(character, weapon)
    if type(isClient) == "function" and isClient() == true and not (type(isServer) == "function" and isServer() == true) then
        return
    end
    if character == nil or type(instanceof) ~= "function" or instanceof(character, "IsoPlayer") ~= true then return end
    local speech = ProjectALife.Speech
    if speech ~= nil and type(speech.authoritative) == "function" and speech.authoritative() ~= true then return end
    ProjectALife.SniperAwareness.noteShot({ source = character, weapon = weapon, kind = "shot" }, Act.now())
    pcall(Act.noteShot, character, weapon, Act.now())
end

function Act.onClientCommand(module, command, player)
    if module ~= "ProjectALife" or command ~= "weaponNoise" or player == nil then return end
    local speech = ProjectALife.Speech
    if speech ~= nil and type(speech.authoritative) == "function" and speech.authoritative() ~= true then return end
    if type(player.getPrimaryHandItem) ~= "function" then return end
    pcall(Act.noteShot, player, player:getPrimaryHandItem(), Act.now())
end

if type(Events) == "table" then
    if Events.OnWeaponSwing ~= nil and type(Events.OnWeaponSwing.Add) == "function" then
        Events.OnWeaponSwing.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnWeaponSwing:Act.onWeaponSwing", Act.onWeaponSwing) or Act.onWeaponSwing)
    end
    if Events.OnClientCommand ~= nil and type(Events.OnClientCommand.Add) == "function" then
        Events.OnClientCommand.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnClientCommand:Act.onClientCommand", Act.onClientCommand) or Act.onClientCommand)
    end
end

return Act
