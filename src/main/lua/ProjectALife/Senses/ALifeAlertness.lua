require "ProjectALife/Compat/ALifeFeatureGate"

ProjectALife = ProjectALife or {}

local Alertness = {
    states = {},
    heardSeq = {},
    answered = {},
    groups = {},
    count = 0,
    groupCount = 0,
    maximumStates = 192,
    maximumGroups = 64,
    loudTiles = 15,
    escalateMs = 6000,
    exactHoldMs = 3000,
    calloutRefreshMs = 2000,
    calloutKeepMs = 20000,
    calloutPerTileMs = 40,
    uncertaintyBase = 1,
    uncertaintyPerTile = 0.15,
    uncertaintyGrowth = 0.4,
    uncertaintyCap = 15,
    heardPerCall = 8,
    names = { [0] = "unaware", [1] = "suspicious", [2] = "alert", [3] = "combat" },
    metrics = { raised = 0, seen = 0, heard = 0, ignoredOwn = 0, ignoredFriendly = 0,
        called = 0, answered = 0, leads = 0 },
}
ProjectALife.Alertness = Alertness

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Alertness.number(name, default, minimum, maximum)
    return ProjectALife.FeatureGate.number(name, default, minimum, maximum)
end

function Alertness.on()
    return ProjectALife.FeatureGate.flag("Perception_Alertness", true)
end

function Alertness.reset()
    Alertness.states, Alertness.heardSeq, Alertness.answered, Alertness.groups = {}, {}, {}, {}
    Alertness.count, Alertness.groupCount = 0, 0
    Alertness.metrics = { raised = 0, seen = 0, heard = 0, ignoredOwn = 0, ignoredFriendly = 0,
        called = 0, answered = 0, leads = 0 }
end

function Alertness.forget(uid)
    if Alertness.states[uid] ~= nil then
        Alertness.states[uid] = nil
        Alertness.count = math.max(0, Alertness.count - 1)
    end
    Alertness.heardSeq[uid] = nil
    Alertness.answered[uid] = nil
end

function Alertness.holdMs(rank)
    if rank >= 3 then return Alertness.number("Perception_CombatHoldSeconds", 12, 1, 120) * 1000 end
    if rank == 2 then return Alertness.number("Perception_AlertHoldSeconds", 20, 1, 180) * 1000 end
    return Alertness.number("Perception_SuspicionSeconds", 15, 1, 120) * 1000
end

function Alertness.rankAt(state, now)
    if type(state) ~= "table" then return 0 end
    local rank = tonumber(state.rank) or 0
    local age = now - (tonumber(state.atMs) or now)
    if age < 0 then age = 0 end
    while rank > 0 do
        local hold = Alertness.holdMs(rank)
        if age < hold then break end
        age = age - hold
        rank = rank - 1
    end
    return rank
end

function Alertness.rankOf(uid, now)
    local state = Alertness.states[uid]
    if state == nil then return 0 end
    return Alertness.rankAt(state, tonumber(now) or nowMs())
end

function Alertness.levelOf(uid, now)
    return Alertness.names[Alertness.rankOf(uid, now)]
end

function Alertness.sweep(now)
    for uid, state in pairs(Alertness.states) do
        if Alertness.rankAt(state, now) == 0 then
            Alertness.states[uid] = nil
            Alertness.heardSeq[uid] = nil
            Alertness.answered[uid] = nil
            Alertness.count = Alertness.count - 1
        end
    end
    if Alertness.count < 0 then Alertness.count = 0 end
end

function Alertness.raise(uid, rank, x, y, z, now, kind, distance)
    if type(uid) ~= "string" then return nil end
    now = tonumber(now) or nowMs()
    local state = Alertness.states[uid]
    if state == nil then
        if Alertness.count >= Alertness.maximumStates then Alertness.sweep(now) end
        if Alertness.count >= Alertness.maximumStates then return nil end
        state = { rank = 0, atMs = now }
        Alertness.states[uid] = state
        Alertness.count = Alertness.count + 1
    end
    local current = Alertness.rankAt(state, now)
    if rank > current then
        Alertness.metrics.raised = Alertness.metrics.raised + 1
    else
        rank = current
    end
    state.rank = rank
    state.atMs = now
    if tonumber(x) ~= nil and tonumber(y) ~= nil then
        local keep = state.exact == true and kind ~= "sight" and state.posAtMs ~= nil
            and now - state.posAtMs < Alertness.exactHoldMs
        if not keep then
            state.x, state.y, state.z = x, y, tonumber(z) or 0
            state.posAtMs = now
            state.exact = kind == "sight"
            state.kind = kind
            if kind == "sight" then
                state.radius0 = 0.5
            else
                state.radius0 = math.min(8, Alertness.uncertaintyBase
                    + Alertness.uncertaintyPerTile * (tonumber(distance) or 0))
            end
        end
    end
    return state
end

function Alertness.lastKnown(uid, now)
    local state = Alertness.states[uid]
    if state == nil or state.x == nil then return nil end
    now = tonumber(now) or nowMs()
    local rank = Alertness.rankAt(state, now)
    if rank == 0 then return nil end
    local age = math.max(0, now - (state.posAtMs or now))
    return {
        x = state.x, y = state.y, z = state.z, rank = rank, kind = state.kind, exact = state.exact,
        posAtMs = state.posAtMs, ageMs = age,
        radius = math.min(Alertness.uncertaintyCap,
            (state.radius0 or 0) + Alertness.uncertaintyGrowth * age / 1000),
    }
end

function Alertness.recordOf(body)
    if body == nil or type(body.getModData) ~= "function" then return nil end
    local data = body:getModData()
    local uid = type(data) == "table" and data.ProjectALifeUID or nil
    local registry = ProjectALife.ActorRegistry
    if uid == nil or registry == nil then return nil end
    local read = registry.peek or registry.read
    if type(read) ~= "function" then return nil end
    return read(uid)
end

function Alertness.classify(actor, mark)
    if type(actor) ~= "table" or type(mark) ~= "table" then return nil end
    local memory = type(actor.memory) == "table" and actor.memory or {}
    local group = mark.group
    if group ~= nil and (group == memory.groupId or group == actor.uid
            or group == memory.supportForGroupId) then return "own" end
    local source = mark.source
    if source == nil then return "stranger" end
    local relations = ProjectALife.Relations
    if type(instanceof) == "function" and instanceof(source, "IsoPlayer") then
        if relations == nil or type(relations.playerStance) ~= "function" then return "stranger" end
        local ok, stance = pcall(relations.playerStance, actor, source)
        if not ok then return "stranger" end
        if stance == "friendly" or stance == "allied" then return "friendly" end
        if stance == "hostile" then return "hostile" end
        return "stranger"
    end
    local record = Alertness.recordOf(source)
    if record == nil then return nil end
    local quiet = ProjectALife.CorpseAnimal
    if quiet ~= nil and quiet.deadRecord(record) then return nil end
    if record.uid == actor.uid then return "own" end
    if relations ~= nil and type(relations.status) == "function" then
        local ok, status = pcall(relations.status, actor, record)
        if ok and status == "friendly" then return "friendly" end
        if ok and status == "hostile" then return "hostile" end
    end
    return "stranger"
end

function Alertness.silenced(actor, mark)
    local class = Alertness.classify(actor, mark)
    return class == "own" or class == "friendly"
end

function Alertness.hearMark(actor, shell, mark, now)
    if mark.kind ~= "noise" or mark.source == shell then return 0 end
    local quiet = ProjectALife.CorpseAnimal
    if quiet ~= nil and quiet.ambient(mark, now) then return 0 end
    if (tonumber(mark.radiusSquared) or 0) < Alertness.loudTiles * Alertness.loudTiles then return 0 end
    local atMs = tonumber(mark.atMs) or now
    if now - atMs > 8000 then return 0 end
    local class = Alertness.classify(actor, mark)
    if class == nil then return 0 end
    if class == "own" then
        Alertness.metrics.ignoredOwn = Alertness.metrics.ignoredOwn + 1
        return 0
    end
    if class == "friendly" then
        Alertness.metrics.ignoredFriendly = Alertness.metrics.ignoredFriendly + 1
        return 0
    end
    local investigation = ProjectALife.Investigation
    local ok, reach = pcall(investigation.audible, shell, mark)
    reach = ok and tonumber(reach) or nil
    if reach == nil then return 0 end
    local dx, dy = mark.x - shell:getX(), mark.y - shell:getY()
    local flat = dx * dx + dy * dy
    if flat > reach * reach then return 0 end
    local rank = class == "hostile" and 2 or 1
    local state = Alertness.states[actor.uid]
    if state ~= nil and state.heardAtMs ~= nil and atMs - state.heardAtMs <= Alertness.escalateMs
            and Alertness.rankAt(state, now) >= 1 then
        rank = rank + 1
    end
    rank = math.min(rank, class == "hostile" and 3 or 2)
    state = Alertness.raise(actor.uid, rank, mark.x, mark.y, mark.z, now, "sound", math.sqrt(flat))
    if state == nil then return 0 end
    state.heardAtMs = atMs
    if class == "hostile" then state.hostileAtMs = atMs end
    Alertness.metrics.heard = Alertness.metrics.heard + 1
    return 1
end

function Alertness.answerCallout(actor, shell, now)
    local memory = type(actor.memory) == "table" and actor.memory or nil
    local group = memory ~= nil and memory.groupId or nil
    local entry = group ~= nil and Alertness.groups[group] or nil
    if entry == nil then return 0 end
    if now - entry.atMs > Alertness.calloutKeepMs then
        Alertness.groups[group] = nil
        Alertness.groupCount = math.max(0, Alertness.groupCount - 1)
        return 0
    end
    if entry.by == actor.uid or (Alertness.answered[actor.uid] or -1) >= entry.atMs then return 0 end
    local dx, dy = shell:getX() - entry.rx, shell:getY() - entry.ry
    local flat = dx * dx + dy * dy
    if flat > entry.radius * entry.radius then return 0 end
    local distance = math.sqrt(flat)
    if now < entry.atMs + entry.delayMs + Alertness.calloutPerTileMs * distance then return 0 end
    Alertness.answered[actor.uid] = entry.atMs
    local state = Alertness.raise(actor.uid, 2, entry.tx, entry.ty, entry.tz, now, "callout", distance + 8)
    if state == nil then return 0 end
    if Alertness.hostileTarget(actor, entry.subject, entry.subjectKind) == true then state.hostileAtMs = entry.atMs end
    Alertness.metrics.answered = Alertness.metrics.answered + 1
    return 1
end

function Alertness.hear(actor, shell, now)
    if type(actor) ~= "table" or shell == nil or type(actor.uid) ~= "string" or not Alertness.on() then return 0 end
    now = tonumber(now) or nowMs()
    local raised = Alertness.answerCallout(actor, shell, now)
    local investigation = ProjectALife.Investigation
    if investigation == nil or type(investigation.marks) ~= "table" or #investigation.marks == 0
            or not investigation.hearingOn() then return raised end
    local marks = investigation.marks
    local last = Alertness.heardSeq[actor.uid] or 0
    local newest, handled = last, 0
    for index = #marks, 1, -1 do
        local mark = marks[index]
        local seq = tonumber(mark.seq) or 0
        if seq <= last then break end
        if seq > newest then newest = seq end
        handled = handled + 1
        if handled > Alertness.heardPerCall then break end
        raised = raised + Alertness.hearMark(actor, shell, mark, now)
    end
    if newest > last then Alertness.heardSeq[actor.uid] = newest end
    return raised
end

function Alertness.callout(actor, shell, tx, ty, tz, now, target, kind)
    local memory = type(actor) == "table" and actor.memory or nil
    local group = type(memory) == "table" and memory.groupId or nil
    if group == nil or shell == nil then return false end
    local radius = Alertness.number("Perception_CalloutTiles", 25, 0, 80)
    if radius <= 0 then return false end
    local entry = Alertness.groups[group]
    if entry ~= nil and now - entry.atMs < Alertness.calloutRefreshMs then return false end
    if entry == nil then
        if Alertness.groupCount >= Alertness.maximumGroups then
            for key, held in pairs(Alertness.groups) do
                if now - held.atMs > Alertness.calloutKeepMs then
                    Alertness.groups[key] = nil
                    Alertness.groupCount = Alertness.groupCount - 1
                end
            end
        end
        if Alertness.groupCount >= Alertness.maximumGroups then return false end
        Alertness.groupCount = Alertness.groupCount + 1
    end
    Alertness.groups[group] = {
        by = actor.uid, atMs = now, rx = shell:getX(), ry = shell:getY(),
        tx = tx, ty = ty, tz = tz, radius = radius, subject = target, subjectKind = kind,
        delayMs = Alertness.number("Perception_CalloutDelayMs", 900, 0, 5000),
    }
    Alertness.metrics.called = Alertness.metrics.called + 1
    return true
end

function Alertness.saw(actor, shell, target, kind, now)
    if type(actor) ~= "table" or target == nil or not Alertness.on() then return false end
    if kind ~= "player" and kind ~= "actor" then return false end
    local x, y, z = target:getX(), target:getY(), target:getZ()
    now = tonumber(now) or nowMs()
    if Alertness.raise(actor.uid, 3, x, y, z, now, "sight", 0) == nil then return false end
    Alertness.metrics.seen = Alertness.metrics.seen + 1
    Alertness.callout(actor, shell, x, y, z, now, target, kind)
    return true
end

function Alertness.hostileTarget(actor, target, kind)
    local relations = ProjectALife.Relations
    if relations == nil or target == nil then return false end
    if kind == "player" then
        if type(relations.hostileToPlayer) ~= "function" then return false end
        local ok, hostile = pcall(relations.hostileToPlayer, actor, target)
        return ok and hostile == true
    end
    if kind ~= "actor" or type(relations.status) ~= "function" then return false end
    local record = Alertness.recordOf(target)
    if record == nil then return false end
    local ok, status = pcall(relations.status, actor, record)
    return ok and status == "hostile"
end

function Alertness.holdsPose(uid, now)
    return Alertness.on() and Alertness.rankOf(uid, now) >= 2
end

function Alertness.holdsHeard(uid, now)
    local state = Alertness.states[uid]
    return state ~= nil and state.kind ~= "sight" and Alertness.holdsPose(uid, now)
end

function Alertness.holdsHostile(uid, now, maxAgeMs)
    if not Alertness.holdsHeard(uid, now) then return false end
    local at = tonumber(Alertness.states[uid].hostileAtMs)
    now = tonumber(now) or nowMs()
    return at ~= nil and now - at <= (tonumber(maxAgeMs) or 20000)
end

return Alertness
