require "ProjectALife/Behaviours/ALifeModuleRegistry"
require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Records/ALifeRepLevels"

ProjectALife = ProjectALife or {}

local Registry = ProjectALife.ModuleRegistry
local Gate = ProjectALife.FeatureGate
local Levels = ProjectALife.RepLevels

local Warning = {
    id = "warning",
    options = {
        enabled = "Warning_Enabled",
        chance = "Warning_ChancePercent",
        raidChance = "Warning_RaidChancePercent",
        holdSeconds = "Warning_HoldSeconds",
        kosVillain = "Warning_KosAtVillain",
        kosNeutral = "Warning_KosAtNeutral",
        kosLegend = "Warning_KosAtLegend",
    },
    defaults = { chance = 15, raidChance = 10, holdSeconds = 8, kosVillain = 90, kosNeutral = 15, kosLegend = 4 },
    curve = {
        { -1000, 1, 1 }, { -550, 53, 75 }, { -350, 37, 75 }, { -175, 20, 75 },
        { 0, 0, 1 },
        { 350, 6, 11 }, { 1000, 1, 1 },
    },
    scoreKey = "ProjectALifeKosScore",
    publishMs = 3000,
    refreshMs = 60000,
    published = {},
    kosEncounters = { raid = true, fullscale_raid = true, assassination = true, highway_ambush = true, drive_by = true },
    kosModes = { hunt = true, manhunt = true, assault = true, full_raid = true },
    ceilingScale = 4,
    idleMs = 15000,
    limit = 512,
    seen = {},
    seenSize = 0,
    clocks = {},
    clockSize = 0,
    metrics = {
        warningGiven = 0, warningSkippedKos = 0, warningForcedByChance = 0, raidKosEngaged = 0,
        holdTimeouts = 0, givenBy = {}, skippedBy = {}, timedOutBy = {},
        kosByLevel = {}, kosByReason = {}, surrenderByLevel = {},
    },
}
ProjectALife.ModuleWarning = Warning

function Warning.reset()
    Warning.seen, Warning.seenSize = {}, 0
    Warning.clocks, Warning.clockSize = {}, 0
    Warning.published = {}
    Warning.metrics = {
        warningGiven = 0, warningSkippedKos = 0, warningForcedByChance = 0, raidKosEngaged = 0,
        holdTimeouts = 0, givenBy = {}, skippedBy = {}, timedOutBy = {},
        kosByLevel = {}, kosByReason = {}, surrenderByLevel = {},
    }
end

function Warning.master()
    return Gate.flag(Warning.options.enabled, true)
end

function Warning.percent(name)
    return Gate.number(Warning.options[name], Warning.defaults[name], 0, 100)
end

function Warning.holdMs()
    return Gate.number(Warning.options.holdSeconds, Warning.defaults.holdSeconds, 2, 60) * 1000
end

function Warning.groupKey(actor)
    local memory = type(actor.memory) == "table" and actor.memory or nil
    local key = memory ~= nil and (memory.groupId or memory.outpostId) or nil
    local ask = ProjectALife.GroupAsk
    if key == nil and ask ~= nil and actor.uid ~= nil and ask.enabled() then key = ask.clusterLow(actor, nil, nil) end
    return tostring(key or actor.uid)
end

function Warning.playerKey(player)
    if type(player) == "string" then return player end
    if player == nil then return nil end
    local fair = ProjectALife.Fairness
    if fair ~= nil and type(fair.keyOf) == "function" then return fair.keyOf(player) end
    return nil
end

function Warning.salt(kind, player)
    local key = Warning.playerKey(player)
    return kind .. "|" .. (key ~= nil and tostring(key) or "-")
end

function Warning.roll(actor, salt)
    if ProjectALife.Nerve ~= nil then salt = ProjectALife.Nerve.warnSalt(Warning.groupKey(actor), salt) end
    return Gate.hash01(Warning.groupKey(actor) .. "|" .. salt) * 100
end

function Warning.rolled(actor, salt, percent)
    if percent <= 0 then return false end
    if percent >= 100 then return true end
    return Warning.roll(actor, salt) < percent
end

function Warning.anchors()
    local neutral = Warning.percent("kosNeutral")
    local villain = math.max(neutral, Warning.percent("kosVillain"))
    local legend = math.min(neutral, Warning.percent("kosLegend"))
    return villain, neutral, legend
end

function Warning.knotPercent(knot, villain, neutral, legend)
    local anchor = legend
    if knot[1] < 0 then anchor = villain end
    return neutral + (anchor - neutral) * knot[2] / knot[3]
end

function Warning.kosPercent(score)
    local value = tonumber(score) or 0
    if value ~= value then value = 0 end
    value = Levels.clamp(value)
    local villain, neutral, legend = Warning.anchors()
    local curve = Warning.curve
    local count = #curve
    for index = 2, count do
        local high = curve[index]
        if value <= high[1] then
            local low = curve[index - 1]
            local from = Warning.knotPercent(low, villain, neutral, legend)
            local to = Warning.knotPercent(high, villain, neutral, legend)
            return from + (to - from) * (value - low[1]) / (high[1] - low[1])
        end
    end
    return Warning.knotPercent(curve[count], villain, neutral, legend)
end

function Warning.authority()
    local personal = ProjectALife.PersonalRep
    if personal == nil then return false end
    if type(personal.authoritative) == "function" then return personal.authoritative() == true end
    return true
end

function Warning.mirrored(player)
    if type(player) == "string" then
        local personal = ProjectALife.PersonalRep
        if personal == nil or type(personal.playerFor) ~= "function" then return nil end
        player = personal.playerFor(player)
    end
    if player == nil or type(player) == "string" then return nil end
    if type(player.hasModData) ~= "function" or type(player.getModData) ~= "function" then return nil end
    if player:hasModData() ~= true then return nil end
    local data = player:getModData()
    if type(data) ~= "table" then return nil end
    return tonumber(data[Warning.scoreKey])
end

function Warning.publish(player, score, now)
    if type(isServer) ~= "function" or isServer() ~= true then return false end
    if type(player) ~= "table" and type(player) ~= "userdata" then return false end
    if type(player.getModData) ~= "function" or type(player.transmitModData) ~= "function" then return false end
    local key = Warning.playerKey(player)
    if key == nil then return false end
    local value = math.floor((tonumber(score) or 0) + 0.5)
    now = tonumber(now) or Gate.nowMs()
    local last = Warning.published[key]
    local fresh = last ~= nil and now >= last.atMs
    if fresh and last.score == value and now - last.atMs < Warning.refreshMs then return false end
    if fresh and last.score ~= value and now - last.atMs < Warning.publishMs then return false end
    local has = type(player.hasModData) ~= "function" or player:hasModData() == true
    if not has and value == 0 then
        Warning.published[key] = { score = 0, atMs = now }
        return false
    end
    local data = player:getModData()
    if type(data) ~= "table" then return false end
    data[Warning.scoreKey] = value
    Warning.published[key] = { score = value, atMs = now }
    player:transmitModData()
    return true
end

function Warning.sync(players, now)
    if type(isServer) ~= "function" or isServer() ~= true or type(players) ~= "table" then return 0 end
    if not Warning.authority() then return 0 end
    local personal = ProjectALife.PersonalRep
    if personal == nil or personal.enabled == false or type(personal.score) ~= "function" then return 0 end
    local sent = 0
    for _, player in ipairs(players) do
        if Warning.publish(player, personal.score(player) or 0, now) then sent = sent + 1 end
    end
    return sent
end

function Warning.scoreOf(player)
    if player == nil then return 0 end
    local personal = ProjectALife.PersonalRep
    if personal == nil or personal.enabled == false then return 0 end
    local score
    if Warning.authority() then
        if type(personal.score) == "function" then score = personal.score(player) end
        if type(player) ~= "string" then Warning.publish(player, score or 0) end
    else
        score = Warning.mirrored(player)
    end
    score = tonumber(score)
    if score == nil or score ~= score then return 0 end
    return Levels.clamp(score)
end

function Warning.levelOf(player)
    return Levels.at(Warning.scoreOf(player)).id
end

function Warning.raidWarnPercent(player)
    local base = Warning.percent("raidChance")
    local _, neutral = Warning.anchors()
    local reference = 100 - neutral
    if reference < 0.000001 then return base end
    local share = (100 - Warning.kosPercent(Warning.scoreOf(player))) / reference
    return math.min(100, base * share)
end

function Warning.raid(actor)
    local memory = type(actor.memory) == "table" and actor.memory or nil
    if memory == nil or memory.revengeKey ~= nil then return false end
    local kinds = Warning.kosEncounters
    if kinds[string.lower(tostring(memory.encounterKind or ""))] == true then return true end
    if kinds[string.lower(tostring(memory.encounter or ""))] == true then return true end
    return Warning.kosModes[string.lower(tostring(memory.adminMode or ""))] == true
end

function Warning.guest(actor)
    local memory = type(actor.memory) == "table" and actor.memory or nil
    return memory ~= nil and (type(memory.visit) == "table" or type(memory.guest) == "table")
end

function Warning.heliCrewKos(actor, player)
    local memory = type(actor) == "table" and actor.memory or nil
    if type(memory) ~= "table" or memory.heliCrew ~= true or Warning.crewBusy == true then return false end
    local lab = ProjectALife.Experiments
    if lab == nil or lab.enabled("heli_crew_kos") ~= true then return false end
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.hostileToPlayer) ~= "function" then return false end
    Warning.crewBusy = true
    local ok, hostile = pcall(relations.hostileToPlayer, actor, player)
    Warning.crewBusy = false
    return ok and hostile == true
end

function Warning.decide(actor, player)
    if type(actor) ~= "table" then return true, "unknown", false end
    if Warning.heliCrewKos(actor, player) then return false, "heli_crew_kos", false end
    if ProjectALife.TowerWarEdge ~= nil and ProjectALife.TowerWarEdge.actor(actor) then return false, "towerwar_kos", false end
    local raid = Warning.raid(actor)
    if not Warning.master() then return false, "master_off", raid end
    if Warning.guest(actor) then return true, "guest", false end
    if raid then
        if Warning.rolled(actor, Warning.salt("raid", player), Warning.raidWarnPercent(player)) then
            return true, "raid_chance", true
        end
        return false, "raid", true
    end
    local forced = Registry.override(actor, Warning.id)
    if forced == "on" then return true, "forced_on", false end
    if forced ~= "off" and (Registry.get(Warning.id) == nil or Registry.allows(actor, Warning.id) == true) then
        if Warning.rolled(actor, Warning.salt("rep", player), Warning.kosPercent(Warning.scoreOf(player))) then
            return false, "rep_kos", false
        end
        return true, "module", false
    end
    if Warning.rolled(actor, "kos", Warning.percent("chance")) then return true, "chance", false end
    return false, "kos", false
end

function Warning.kosFor(actor, player)
    local warns, reason, raid = Warning.decide(actor, player)
    return warns == false, reason, raid
end

function Warning.once(key)
    if Warning.seen[key] == true then return false end
    if Warning.seenSize >= Warning.limit then Warning.seen, Warning.seenSize = {}, 0 end
    Warning.seen[key] = true
    Warning.seenSize = Warning.seenSize + 1
    return true
end

function Warning.warns(actor, now, player)
    local warns, reason, raid = Warning.decide(actor, player)
    if (reason == "chance" or reason == "raid_chance") and Warning.once("chance|" .. Warning.groupKey(actor)) then
        Warning.metrics.warningForcedByChance = Warning.metrics.warningForcedByChance + 1
    end
    return warns, reason, raid
end

function Warning.skipped(actor, hook, player, reason)
    local group, key = Warning.groupKey(actor), tostring(Warning.playerKey(player))
    local metrics = Warning.metrics
    if Warning.once("skip|" .. group .. "|" .. key) then
        metrics.warningSkippedKos = metrics.warningSkippedKos + 1
        local level = Warning.levelOf(player)
        metrics.kosByLevel[level] = (metrics.kosByLevel[level] or 0) + 1
        local why = tostring(reason or "kos")
        metrics.kosByReason[why] = (metrics.kosByReason[why] or 0) + 1
    end
    if Warning.once("skip|" .. group .. "|" .. key .. "|" .. tostring(hook)) then
        metrics.skippedBy[hook] = (metrics.skippedBy[hook] or 0) + 1
    end
end

function Warning.kos(actor, hook, player, now)
    if type(actor) ~= "table" then return false end
    local warns, reason = Warning.warns(actor, now, player)
    if warns ~= false then return false end
    Warning.skipped(actor, hook, player, reason)
    return true
end

function Warning.noteSurrender(player)
    local metrics = Warning.metrics
    local level = Warning.levelOf(player)
    metrics.surrenderByLevel[level] = (metrics.surrenderByLevel[level] or 0) + 1
end

function Warning.given(kind)
    local metrics = Warning.metrics
    metrics.warningGiven = metrics.warningGiven + 1
    metrics.givenBy[kind] = (metrics.givenBy[kind] or 0) + 1
end

function Warning.timedOut(kind)
    local metrics = Warning.metrics
    metrics.holdTimeouts = metrics.holdTimeouts + 1
    metrics.timedOutBy[kind] = (metrics.timedOutBy[kind] or 0) + 1
end

function Warning.engaged(actor, player)
    if type(actor) ~= "table" then return false end
    local warns, _, raid = Warning.decide(actor, player)
    if warns ~= false or raid ~= true then return false end
    if not Warning.once("engaged|" .. tostring(actor.uid) .. "|" .. tostring(Warning.playerKey(player))) then
        return false
    end
    Warning.metrics.raidKosEngaged = Warning.metrics.raidKosEngaged + 1
    return true
end

function Warning.since(id, now)
    now = tonumber(now) or Gate.nowMs()
    local entry = Warning.clocks[id]
    if entry == nil or now < entry.lastMs or now - entry.lastMs > Warning.idleMs then
        if Warning.clockSize >= Warning.limit then Warning.clocks, Warning.clockSize = {}, 0 end
        entry = { sinceMs = now }
        if ProjectALife.Nerve ~= nil then entry.sinceMs = ProjectALife.Nerve.holdStart(id, now, Warning.holdMs()) end
        Warning.clocks[id] = entry
        Warning.clockSize = Warning.clockSize + 1
    end
    entry.lastMs = now
    return entry.sinceMs
end

function Warning.expired(startedMs, progressMs, now)
    startedMs = tonumber(startedMs)
    if startedMs == nil then return false end
    now = tonumber(now) or Gate.nowMs()
    local limit = Warning.holdMs()
    if now - startedMs >= limit * Warning.ceilingScale then return true end
    return now - math.max(startedMs, tonumber(progressMs) or startedMs) >= limit
end

local function passive() return nil end

Registry.register({
    id = "warning",
    kind = "reaction",
    label = "Warn first",
    summary = "A hostile crew may shout a warning and hold fire before it strikes, or open a standoff with questions. The player's reputation decides how many crews skip that and attack on sight: the worse the name, the more of them. Off means attack on sight, and a sandbox chance lets an Off crew warn anyway. Raid crews, assassins and ambushers ship Off.",
    defaultEnabled = true,
    evaluate = passive,
})

return Warning
