require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Talk/ALifeTalkHold"

ProjectALife = ProjectALife or {}

local Drift = {
    settings = { maxHoldMs = 300000, staleMs = 10000, maxRadius = 24, pruneAt = 48 },
    rows = {},
    count = 0,
    metrics = { started = 0, holds = 0, capped = 0, byWhy = {}, byMiss = {} },
}
ProjectALife.TalkDrift = Drift

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Drift.enabled()
    local experiments = ProjectALife.Experiments
    if experiments == nil or type(experiments.enabled) ~= "function" or not experiments.enabled("talkdrift_hold") then
        return false
    end
    local hold = ProjectALife.TalkHold
    return hold ~= nil and hold.enabled()
end

function Drift.miss(reason)
    local by = Drift.metrics.byMiss
    by[reason] = (by[reason] or 0) + 1
end

function Drift.live(uid)
    local registry = ProjectALife.ActorRegistry
    if registry == nil then return nil end
    local read = type(registry.peek) == "function" and registry.peek or registry.read
    if type(read) ~= "function" then return nil end
    local record = read(uid)
    if type(record) ~= "table" or record.lifecycle ~= "active" then return nil end
    return record, type(record.memory) == "table" and record.memory or {}
end

function Drift.playerFor(shell, key, now)
    local speech, presence = ProjectALife.Speech, ProjectALife.ModuleTalkPresence
    if speech == nil or presence == nil or key == nil then return nil end
    local list = type(presence.playersAt) == "function" and presence.playersAt(now) or presence.players()
    local limit = Drift.settings.maxRadius
    for _, player in ipairs(list) do
        if speech.playerKey(player) == key and speech.alive(player)
                and type(player.getX) == "function" and type(player.getZ) == "function"
                and math.floor(player:getZ()) == math.floor(shell:getZ())
                and (player:getX() - shell:getX()) ^ 2 + (player:getY() - shell:getY()) ^ 2 <= limit * limit then
            return player
        end
    end
    return nil
end

function Drift.blocked(record, memory, shell, player, now)
    local talk = ProjectALife.Talk
    if talk == nil or type(talk.stance) ~= "function" then return "no_talk" end
    if type(talk.busy) == "function" and talk.busy(record, now) then return "busy" end
    local stance = talk.stance(record, player)
    if stance == "hostile" then return "hostile" end
    local hold = ProjectALife.TalkHold
    if hold ~= nil and hold.mounted(shell) then return "mounted" end
    local standoff = ProjectALife.Standoff
    if standoff ~= nil and ((type(standoff.talking) == "function" and standoff.talking(record, player))
            or (type(standoff.truced) == "function" and standoff.truced(record, player))) then
        return "standoff"
    end
    local aim = ProjectALife.AimWatch
    if aim ~= nil and type(aim.keys) == "function" and type(aim.latched) == "function" then
        local rkey = aim.keys(player)
        if rkey ~= nil and aim.latched(record.uid, rkey, now) then return "aimed" end
    end
    if (tonumber(memory.gossipHoldUntilMs) or 0) > now then return "gossip" end
    return nil, stance
end

function Drift.why(record, memory)
    local modules = ProjectALife.ModuleRegistry
    if modules ~= nil and type(modules.allows) == "function" and not modules.allows(record, "talk") then return "module_off" end
    local relations = ProjectALife.Relations
    if relations ~= nil and type(relations.playerStance) == "function" and memory.talkHoldPlayerKey ~= nil
            and relations.playerStance(record, memory.talkHoldPlayerKey) == "careful" then
        return "careful"
    end
    return "other"
end

function Drift.row(record, memory, now)
    local uid, key = record.uid, memory.talkHoldPlayerKey
    local row = Drift.rows[uid]
    if row ~= nil and (row.key ~= key or now < row.lastMs or now - row.lastMs > Drift.settings.staleMs) then
        row = nil
    end
    if row == nil then
        if Drift.rows[uid] == nil then Drift.count = Drift.count + 1 end
        row = { key = key, sinceMs = now, lastMs = now, ticks = 0, why = Drift.why(record, memory) }
        Drift.rows[uid] = row
        Drift.metrics.started = Drift.metrics.started + 1
        Drift.metrics.byWhy[row.why] = (Drift.metrics.byWhy[row.why] or 0) + 1
        if Drift.count > Drift.settings.pruneAt then Drift.prune(now) end
        print("[ALIFE-TALKDRIFT] hold forced uid=" .. tostring(uid) .. " why=" .. row.why)
    end
    row.lastMs = now
    row.ticks = row.ticks + 1
    return row
end

function Drift.prune(now)
    for uid, row in pairs(Drift.rows) do
        if now < row.lastMs or now - row.lastMs > Drift.settings.staleMs then
            Drift.rows[uid] = nil
            Drift.count = Drift.count - 1
        end
    end
end

function Drift.forget(uid)
    if Drift.rows[uid] ~= nil then
        Drift.rows[uid] = nil
        Drift.count = Drift.count - 1
    end
end

function Drift.holds(actor, shell, now)
    if type(actor) ~= "table" or shell == nil or not Drift.enabled() then return nil end
    now = tonumber(now) or nowMs()
    local record, memory = Drift.live(actor.uid)
    if record == nil then return nil end
    local key = memory.talkHoldPlayerKey
    if key == nil or (tonumber(memory.talkHoldUntilMs) or 0) <= now then
        Drift.forget(actor.uid)
        return nil
    end
    local player = Drift.playerFor(shell, key, now)
    if player == nil then
        Drift.miss("no_player")
        return nil
    end
    local why, stance = Drift.blocked(record, memory, shell, player, now)
    if why ~= nil then
        Drift.miss(why)
        return nil
    end
    local row = Drift.row(record, memory, now)
    if now - row.sinceMs > Drift.settings.maxHoldMs then
        local talk = ProjectALife.Talk
        if talk ~= nil and type(talk.releaseHold) == "function" then talk.releaseHold(record.uid, key) end
        Drift.metrics.capped = Drift.metrics.capped + 1
        return nil
    end
    Drift.metrics.holds = Drift.metrics.holds + 1
    return player, memory, stance
end

function Drift.apply(shell, player, memory, stance)
    local speech = ProjectALife.Speech
    if speech ~= nil and type(speech.face) == "function" then speech.face(shell, player) end
    local hold = ProjectALife.TalkHold
    if hold ~= nil then hold.stamp(shell, memory.talkHoldUntilMs, stance) end
end
