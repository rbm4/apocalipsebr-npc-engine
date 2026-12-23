require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Decisions/ALifeHostileAct"

ProjectALife = ProjectALife or {}

local Ask = {
    option = "Combat_GroupSingleSpeaker",
    queueOption = "Combat_GroupVoiceQueueMs",
    timeoutOption = "Combat_GroupLockTimeoutS",
    queueDefaultMs = 2500,
    timeoutDefaultS = 45,
    clusterTiles = 14,
    crewTiles = 40,
    reachTiles = 45,
    lostSightMs = 4000,
    sightGapMs = 1000,
    cacheMs = 1000,
    cacheLimit = 256,
    pruneMs = 1000,
    locks = {},
    lines = {},
    cache = {},
    cacheSize = 0,
    nextPruneAtMs = 0,
    metrics = { taken = 0, blocked = 0, voiceBlocked = 0, passed = 0, released = 0, expired = 0, escalated = 0,
        escalatedMembers = 0, stoodDown = 0, strips = 0, lines = 0, queued = 0, blockedBy = {} },
}
ProjectALife.GroupAsk = Ask

function Ask.now()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Ask.reset()
    Ask.locks, Ask.lines, Ask.cache, Ask.cacheSize, Ask.nextPruneAtMs = {}, {}, {}, 0, 0
    Ask.indexed = nil
    Ask.metrics = { taken = 0, blocked = 0, voiceBlocked = 0, passed = 0, released = 0, expired = 0, escalated = 0,
        escalatedMembers = 0, stoodDown = 0, strips = 0, lines = 0, queued = 0, blockedBy = {} }
end

function Ask.enabled()
    local gate = ProjectALife.FeatureGate
    if gate == nil or type(gate.flag) ~= "function" then return true end
    return gate.flag(Ask.option, true)
end

function Ask.queueMs()
    local gate = ProjectALife.FeatureGate
    if gate == nil or type(gate.number) ~= "function" then return Ask.queueDefaultMs end
    return gate.number(Ask.queueOption, Ask.queueDefaultMs, 0, 10000)
end

function Ask.timeoutMs()
    local gate = ProjectALife.FeatureGate
    local seconds = Ask.timeoutDefaultS
    if gate ~= nil and type(gate.number) == "function" then
        seconds = gate.number(Ask.timeoutOption, Ask.timeoutDefaultS, 5, 300)
    end
    return seconds * 1000
end

function Ask.playerKey(player)
    if player == nil then return nil end
    local speech = ProjectALife.Speech
    if speech ~= nil and type(speech.playerKey) == "function" then return speech.playerKey(player) end
    return ProjectALife.HostileAct.keyOf(player)
end

function Ask.memoryOf(record)
    return type(record) == "table" and type(record.memory) == "table" and record.memory or {}
end

function Ask.idOf(record)
    local memory = Ask.memoryOf(record)
    if memory.groupId ~= nil then return "g:" .. tostring(memory.groupId) end
    if memory.outpostId ~= nil then return "o:" .. tostring(memory.outpostId) end
    return nil
end

function Ask.excluded(record)
    local memory = Ask.memoryOf(record)
    return type(memory.visit) == "table" or type(memory.guest) == "table"
end

function Ask.bodyOf(uid)
    return ProjectALife.HostileAct.shellFor(uid)
end

function Ask.alive(body)
    return ProjectALife.HostileAct.alive(body)
end

function Ask.recordOf(uid)
    local registry = ProjectALife.ActorRegistry
    if registry == nil or uid == nil then return nil end
    local read = registry.peek or registry.read
    if type(read) ~= "function" then return nil end
    return read(uid)
end

function Ask.index(now)
    local index = Ask.indexed
    if index ~= nil and now >= index.atMs and now - index.atMs < Ask.cacheMs then return index end
    index = { atMs = now, byId = {}, byFaction = {} }
    local registry = ProjectALife.ActorRegistry
    if registry ~= nil and type(registry.each) == "function" then
        registry.each(function(other)
            if type(other) ~= "table" or other.lifecycle ~= "active" or other.uid == nil then return end
            local id = Ask.idOf(other)
            local bucket
            if id ~= nil then
                bucket = index.byId[id]
                if bucket == nil then bucket = {} index.byId[id] = bucket end
            elseif other.factionId ~= nil and not Ask.excluded(other) then
                bucket = index.byFaction[other.factionId]
                if bucket == nil then bucket = {} index.byFaction[other.factionId] = bucket end
            end
            if bucket ~= nil then bucket[#bucket + 1] = other end
        end)
    end
    Ask.indexed = index
    return index
end

function Ask.matesOf(record, shell, now)
    local list = {}
    if type(record) ~= "table" then return list end
    local act = ProjectALife.HostileAct
    local id = Ask.idOf(record)
    local index = Ask.index(tonumber(now) or Ask.now())
    local pool = id ~= nil and index.byId[id] or (record.factionId ~= nil and index.byFaction[record.factionId]) or nil
    if shell == nil then shell = Ask.bodyOf(record.uid) end
    local ax, ay, az = act.xy(shell)
    local radius = (id ~= nil and Ask.crewTiles or Ask.clusterTiles)
    local reach = radius * radius
    local seen = false
    for index = 1, pool ~= nil and #pool or 0 do
        local other = pool[index]
        if other.uid == record.uid then seen = true end
        local body = other.uid == record.uid and shell or Ask.bodyOf(other.uid)
        local x, y, z = act.xy(body)
        local near = true
        if x ~= nil and ax ~= nil then
            near = math.abs(math.floor(z) - math.floor(az)) <= 1 and (x - ax) ^ 2 + (y - ay) ^ 2 <= reach
        end
        if near and (body == nil or Ask.alive(body)) then
            list[#list + 1] = { record = other, shell = body, uid = other.uid }
        end
    end
    if not seen then table.insert(list, 1, { record = record, shell = shell, uid = record.uid }) end
    return list
end

function Ask.membersOf(record, shell, now)
    now = tonumber(now) or Ask.now()
    local hit = Ask.cache[record.uid]
    if hit ~= nil and now >= hit.atMs and now - hit.atMs < Ask.cacheMs then return hit end
    local list = Ask.matesOf(record, shell, now)
    local key = Ask.idOf(record)
    local low = record.uid
    for index = 1, #list do
        if tostring(list[index].uid) < tostring(low) then low = list[index].uid end
    end
    if key == nil then key = "c:" .. tostring(record.factionId) .. ":" .. tostring(low) end
    if hit == nil then
        if Ask.cacheSize >= Ask.cacheLimit then Ask.cache, Ask.cacheSize = {}, 0 end
        Ask.cacheSize = Ask.cacheSize + 1
    end
    hit = { atMs = now, key = key, low = low, list = list }
    Ask.cache[record.uid] = hit
    return hit
end

function Ask.keyOf(record, shell, now)
    if type(record) ~= "table" then return nil end
    return Ask.membersOf(record, shell, now).key
end

function Ask.clusterLow(record, shell, now)
    if type(record) ~= "table" then return nil end
    return Ask.membersOf(record, shell, now).low
end

function Ask.leaderUid(record)
    local memory = Ask.memoryOf(record)
    local leader = ProjectALife.ModuleLeader
    if memory.groupId == nil or leader == nil or type(leader.groups) ~= "table" then return nil end
    local group = leader.groups[memory.groupId]
    return type(group) == "table" and group.leaderUid or nil
end

function Ask.rank(members, player)
    local act = ProjectALife.HostileAct
    local px, py = act.xy(player)
    local best, bestScore = nil, nil
    for index = 1, #members do
        local member = members[index]
        local record = member.record
        local score = 0
        if Ask.leaderUid(record) == record.uid then score = score - 1000 end
        local x, y = act.xy(member.shell)
        if x ~= nil and px ~= nil then score = score + math.sqrt((x - px) ^ 2 + (y - py) ^ 2) end
        if bestScore == nil or score < bestScore then best, bestScore = member, score end
    end
    return best
end

function Ask.valid(lock, player, now)
    if lock.untilMs ~= nil and now >= lock.untilMs then return false end
    if now < lock.sinceMs or now - lock.sinceMs >= Ask.timeoutMs() then
        Ask.metrics.expired = Ask.metrics.expired + 1
        return false
    end
    local record = Ask.recordOf(lock.uid)
    if record == nil or record.lifecycle ~= "active" then return false end
    local shell = Ask.bodyOf(lock.uid)
    if shell == nil or not Ask.alive(shell) then return false end
    local act = ProjectALife.HostileAct
    local x, y = act.xy(shell)
    local px, py = act.xy(lock.player or player)
    if x ~= nil and px ~= nil and (x - px) ^ 2 + (y - py) ^ 2 > Ask.reachTiles ^ 2 then return false end
    local down = false
    pcall(function()
        if type(shell.isOnFloor) == "function" and shell:isOnFloor() == true then down = true end
        if type(shell.isCrawling) == "function" and shell:isCrawling() == true then down = true end
    end)
    if down then return false end
    if now - lock.checkedMs >= Ask.sightGapMs then
        lock.checkedMs = now
        local careful = ProjectALife.ModuleCareful
        local sees = true
        if careful ~= nil and type(careful.lineOfSight) == "function" and (lock.player or player) ~= nil then
            local ok, seen = pcall(careful.lineOfSight, shell, lock.player or player)
            if ok then sees = seen == true end
        end
        if sees then lock.seenAtMs = now end
    end
    return now - lock.seenAtMs < Ask.lostSightMs
end

function Ask.lockOf(key, pkey, player, now)
    local id = key .. "|" .. tostring(pkey)
    local lock = Ask.locks[id]
    if lock == nil then return nil, id end
    if Ask.valid(lock, player, now) then return lock, id end
    Ask.locks[id] = nil
    Ask.metrics.passed = Ask.metrics.passed + 1
    return nil, id
end

function Ask.blocked(record, shell, player, now)
    if not Ask.enabled() or type(record) ~= "table" or player == nil then return false, nil end
    now = tonumber(now) or Ask.now()
    local pkey = Ask.playerKey(player)
    if pkey == nil then return false, nil end
    local key = Ask.keyOf(record, shell, now)
    local lock = Ask.lockOf(key, pkey, player, now)
    local metrics = Ask.metrics
    if lock ~= nil and lock.uid ~= record.uid then
        metrics.blocked = metrics.blocked + 1
        metrics.blockedBy.group = (metrics.blockedBy.group or 0) + 1
        return true, "group", lock.kind
    end
    local line = Ask.lines[pkey]
    if line ~= nil and line.group ~= key and now >= line.atMs and now - line.atMs < Ask.queueMs() then
        metrics.voiceBlocked = metrics.voiceBlocked + 1
        metrics.blockedBy.voice = (metrics.blockedBy.voice or 0) + 1
        return true, "voice"
    end
    return false, nil
end

function Ask.take(record, shell, player, kind, now, ttlMs)
    if not Ask.enabled() or type(record) ~= "table" or player == nil then return true, nil end
    now = tonumber(now) or Ask.now()
    local blocked, why, heldKind = Ask.blocked(record, shell, player, now)
    if blocked then return false, why, heldKind end
    local untilMs = tonumber(ttlMs) ~= nil and now + tonumber(ttlMs) or nil
    local pkey = Ask.playerKey(player)
    if pkey == nil then return true, nil end
    local key = Ask.keyOf(record, shell, now)
    local id = key .. "|" .. tostring(pkey)
    local lock = Ask.locks[id]
    if lock ~= nil and lock.uid == record.uid then
        lock.kind, lock.touchedMs, lock.untilMs = kind, now, untilMs
        return true, nil
    end
    Ask.locks[id] = { uid = record.uid, key = key, playerKey = pkey, player = player, kind = kind, sinceMs = now,
        touchedMs = now, seenAtMs = now, checkedMs = now, untilMs = untilMs }
    Ask.metrics.taken = Ask.metrics.taken + 1
    return true, nil
end

function Ask.noteLine(record, shell, player, now)
    if not Ask.enabled() or type(record) ~= "table" or player == nil then return end
    now = tonumber(now) or Ask.now()
    local pkey = Ask.playerKey(player)
    if pkey == nil then return end
    Ask.lines[pkey] = { group = Ask.keyOf(record, shell, now), atMs = now, uid = record.uid }
    Ask.metrics.lines = Ask.metrics.lines + 1
end

function Ask.voiceWait(record, shell, player, holder, now)
    if not Ask.enabled() or type(record) ~= "table" or player == nil or type(holder) ~= "table" then return false end
    now = tonumber(now) or Ask.now()
    local pkey = Ask.playerKey(player)
    local line = pkey ~= nil and Ask.lines[pkey] or nil
    local queue = Ask.queueMs()
    if line == nil or line.group == Ask.keyOf(record, shell, now) or now < line.atMs or now - line.atMs >= queue then
        holder.voiceSinceMs = nil
        return false
    end
    holder.voiceSinceMs = holder.voiceSinceMs or now
    if now - holder.voiceSinceMs >= 2 * queue + 1000 then return false end
    Ask.metrics.queued = (Ask.metrics.queued or 0) + 1
    return true
end

function Ask.holder(record, shell, player, now)
    if type(record) ~= "table" or player == nil then return nil end
    now = tonumber(now) or Ask.now()
    local pkey = Ask.playerKey(player)
    if pkey == nil then return nil end
    local lock = Ask.lockOf(Ask.keyOf(record, shell, now), pkey, player, now)
    return lock ~= nil and lock.uid or nil
end

function Ask.release(uids, reason)
    local set = {}
    if type(uids) == "string" then set[uids] = true
    elseif type(uids) == "table" then
        for index = 1, #uids do set[uids[index]] = true end
    end
    local dropped = 0
    for id, lock in pairs(Ask.locks) do
        if set[lock.uid] == true then
            Ask.locks[id] = nil
            dropped = dropped + 1
        end
    end
    Ask.metrics.released = Ask.metrics.released + dropped
    return dropped
end

function Ask.releaseGroup(record, shell, player, now)
    if type(record) ~= "table" or player == nil then return 0 end
    now = tonumber(now) or Ask.now()
    local pkey = Ask.playerKey(player)
    if pkey == nil then return 0 end
    local id = Ask.keyOf(record, shell, now) .. "|" .. tostring(pkey)
    if Ask.locks[id] == nil then return 0 end
    Ask.locks[id] = nil
    Ask.metrics.released = Ask.metrics.released + 1
    return 1
end

function Ask.tick(now)
    now = tonumber(now) or Ask.now()
    if now < Ask.nextPruneAtMs and now >= Ask.nextPruneAtMs - Ask.pruneMs then return end
    Ask.nextPruneAtMs = now + Ask.pruneMs
    for id, lock in pairs(Ask.locks) do
        if not Ask.valid(lock, nil, now) then
            Ask.locks[id] = nil
            Ask.metrics.passed = Ask.metrics.passed + 1
        end
    end
    for pkey, line in pairs(Ask.lines) do
        if now < line.atMs or now - line.atMs > 60000 then Ask.lines[pkey] = nil end
    end
end

function Ask.escalate(record, shell, player, playerKey, now, why)
    if not Ask.enabled() or type(record) ~= "table" or player == nil then return 0 end
    now = tonumber(now) or Ask.now()
    local act, careful, registry = ProjectALife.HostileAct, ProjectALife.ModuleCareful, ProjectALife.ActorRegistry
    Ask.indexed = nil
    local list = Ask.matesOf(record, shell, now)
    local members, uids = {}, {}
    for index = 1, #list do
        local member = list[index]
        members[#members + 1] = { record = member.record, shell = member.shell }
        uids[#uids + 1] = member.uid
    end
    if #members == 0 then return 0 end
    local key = playerKey or Ask.playerKey(player)
    if careful ~= nil and registry ~= nil and type(careful.writeTurned) == "function" then
        pcall(careful.writeTurned, registry, uids, key)
    end
    act.engage(members, player, now)
    Ask.release(uids, why or "escalated")
    local metrics = Ask.metrics
    metrics.escalated = metrics.escalated + 1
    metrics.escalatedMembers = metrics.escalatedMembers + #members
    return #members
end

function Ask.standDown(record, shell, player, now)
    if not Ask.enabled() or type(record) ~= "table" or player == nil then return {} end
    now = tonumber(now) or Ask.now()
    local hit = Ask.membersOf(record, shell, now)
    Ask.releaseGroup(record, shell, player, now)
    local mates = {}
    for index = 1, #hit.list do
        local member = hit.list[index]
        if member.uid ~= record.uid then mates[#mates + 1] = member end
    end
    Ask.metrics.stoodDown = Ask.metrics.stoodDown + 1
    return mates
end

function Ask.qaLine()
    local m = Ask.metrics
    local count = 0
    for _ in pairs(Ask.locks) do count = count + 1 end
    return "[ALIFE-QA] GroupAsk: on=" .. tostring(Ask.enabled()) .. " locks=" .. count .. " taken=" .. m.taken
        .. " blocked=" .. m.blocked .. " voiceBlocked=" .. m.voiceBlocked .. " passed=" .. m.passed
        .. " expired=" .. m.expired .. " released=" .. m.released .. " escalated=" .. m.escalated
        .. " escalatedMembers=" .. m.escalatedMembers .. " stoodDown=" .. m.stoodDown
        .. " strips=" .. m.strips .. " lines=" .. m.lines .. " queued=" .. m.queued
end

return Ask
