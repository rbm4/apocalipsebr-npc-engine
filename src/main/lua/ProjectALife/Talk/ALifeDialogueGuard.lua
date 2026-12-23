require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Guard = {
    hotMs = 8000,
    rows = { guard = "dialogue_guard", quiet = "dialogue_combat_quiet", states = "dialogue_state_lines" },
    metrics = { dropped = 0, stripped = 0, annotated = 0, quieted = 0 },
    verdicts = {},
    quietExact = {
        CONTAINER_SEARCH = true, INVENTORY_FULL = true, RETURN_WITH_LOOT = true, SCAVENGE_START = true,
        DOOR_KNOCK = true, ENTER_BUILDING = true, EXIT_BUILDING = true, ANNOUNCE_ENTRY = true,
        HEARD_FOOTSTEPS = true, HEARD_DOOR = true, HEARD_GLASS = true, HEARD_VOICE = true, CORPSE_FOUND = true,
        LOOT_EMPTY = true, SEARCH_COMPLETE = true, SEARCH_SPLIT = true, SEARCH_START = true,
        EXHAUSTED = true, HEARD_GUNSHOT = true,
    },
    quietPrefix = { "FOUND_", "BODY_LOOT_", "SUPPLY_", "GOSSIP", "WEATHER_", "SEASON_", "SNOW_", "DRINK_", "EAT_", "SMOKE_",
        "REST_", "SQUAD_REST", "BANTER_", "CAMP_", "PATROL_", "LOCAL_", "HOME_", "FOOD_", "DAILY_", "GATE_", "DOOR_" },
    banned = { "as an ai", "i'd be happy to", "great question", "feel free to", "i hope this helps", "rest assured" },
    worldRules = {},
}
ProjectALife.DialogueGuard = Guard

local DETERMINERS = { "the", "this", "that" }

local function phrases(nouns)
    local out = {}
    for _, determiner in ipairs(DETERMINERS) do
        for _, noun in ipairs(nouns) do out[#out + 1] = " " .. determiner .. " " .. noun .. " " end
    end
    return out
end

local function rule(words, need, exact)
    Guard.worldRules[#Guard.worldRules + 1] = { words = words, need = need, exact = exact == true }
end

rule({ " hatch ", " trapdoor ", " trap door ", " manhole " }, {}, true)
rule(phrases({ "window", "windows" }), { "window" })
rule(phrases({ "fence", "fences" }), { "fence" })
rule(phrases({ "car", "cars", "truck", "van", "vehicle", "vehicles" }), { "vehicle", "cars" })
rule(phrases({ "roof", "rooftop" }), { "rooftop", "building" })
rule(phrases({ "stairs", "staircase", "stairwell" }), { "stairs" })
rule(phrases({ "generator" }), { "generator" })
rule(phrases({ "river", "creek", "lake", "pond" }), { "water" })
rule(phrases({ "highway", "road", "street" }), { "road" })
rule({ " upstairs ", " downstairs " }, { "stairs", "building", "inside" })
rule({ " attic ", " attics ", " cellar ", " cellars ", " basement ", " basements " }, { "building", "inside" })
rule({ " raining ", " drizzle " }, { "rain", "storm" })

function Guard.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Guard.flat(text)
    return " " .. string.gsub(tostring(text or ""), "[^%a']", " ") .. " "
end

function Guard.needMet(gate, need)
    if #need == 0 then return false end
    local world = type(gate) == "table" and gate.world or nil
    if type(world) ~= "table" then return false end
    for _, tag in ipairs(need) do
        if world[tag] == true then return true end
    end
    return false
end

function Guard.judge(text, gate)
    local raw = Guard.flat(text)
    local lowered = string.lower(raw)
    for _, phrase in ipairs(Guard.banned) do
        if string.find(lowered, phrase, 1, true) ~= nil then return false end
    end
    for _, entry in ipairs(Guard.worldRules) do
        for _, word in ipairs(entry.words) do
            if string.find(entry.exact and raw or lowered, word, 1, true) ~= nil then
                if not Guard.needMet(gate, entry.need) then return false end
                break
            end
        end
    end
    return true
end

function Guard.lineOk(record)
    if type(record) ~= "table" or type(record.g) ~= "table" or not Guard.on(Guard.rows.guard) then return true end
    local verdict = record.gv
    if verdict ~= nil then return verdict end
    verdict = Guard.judge(record.t, record.g)
    record.gv = verdict
    if not verdict then Guard.metrics.dropped = Guard.metrics.dropped + 1 end
    return verdict
end

Guard.armsWords = { "cover fire", "covering fire", "suppress", "return fire", "open fire", "keep firing", "keep shooting", "shoot back", "shooting back",
    "reload", "bullet", "magazine", "trigger", "jammed", "ammo", "sidearm", "pistol", "rifle", "lay down fire", "laying down fire", "fire at will" }

function Guard.needsArms(record)
    local flag = record.af
    if flag ~= nil then return flag end
    local lowered = string.lower(tostring(record.t or ""))
    flag = false
    for _, word in ipairs(Guard.armsWords) do
        if string.find(lowered, word, 1, true) ~= nil then flag = true; break end
    end
    record.af = flag
    return flag
end

Guard.homeLines = {
    ["Church on the hill still has cots, if you're stuck"] = "church",
    ["Nobody's forced to come, but there's food at the church hall"] = "church",
    ["Are you hungry? The church kitchen's got a pot"] = "church",
    ["Sister, you're welcome in the church, any time"] = "church",
    ["We've got room at the church, if you need it"] = "church",
    ["Hi, we're on our way to the church, the wounded are there"] = "church",
    ["We hold service in the church, all are welcome"] = "church",
    ["Pastor, from the church on the hill, you're welcome anytime"] = "church",
    ["Welcome, welcome, the church is open, bring whoever"] = "church",
    ["Church doors are open, and I mean always open"] = "church",
    ["The church, always the church, the doors are unlocked during the day"] = "church",
    ["We're at the Baptist church on the hill, you can't miss it, it's the one with candles in the windows"] = "church",
    ["{weekday}, {date}, if it's Sunday, come by the church, service is at ten and we keep it short"] = "church",
    ["Eleven of us at the church, eleven I can put a name to, there's more out there"] = "church",
    ["Come to ours, there's room, and I'll put in a word for you"] = "home",
    ["There's a cellar by the church, with a lock only I have the key to, take it, hide there"] = "church",
    ["The church has room, always has, always will, and you're welcome"] = "church",
    ["There's a cot in my place, you can have it for the night, no questions"] = "home",
    ["Our church has room for one more tonight, we don't ask questions, but we do check for bites, will you stay?"] = "church",
    ["There's a room at the back of the church with a bolt on it, you'd be welcome"] = "church",
}

function Guard.homeFit(record, context)
    local need = type(record) == "table" and type(record.t) == "string" and Guard.homeLines[record.t] or nil
    if need == nil or not Guard.on("talk_home_truth") then return true end
    local data = ProjectALife.DialogueData
    local fact = data ~= nil and type(data.homeFact) == "function" and data.homeFact(context) or nil
    if fact ~= nil and (need == "home" or fact == need) then return true end
    Guard.metrics.homeDropped = (Guard.metrics.homeDropped or 0) + 1
    return false
end

function Guard.armsFit(record, context)
    if not Guard.homeFit(record, context) then return false end
    if type(context) ~= "table" or type(record) ~= "table" then return true end
    local weapon = context.wp
    if weapon ~= "none" and weapon ~= "melee" then return true end
    if not Guard.on(Guard.rows.guard) then return true end
    if Guard.needsArms(record) then
        Guard.metrics.armsDropped = (Guard.metrics.armsDropped or 0) + 1
        return false
    end
    return true
end

function Guard.strip(text)
    if type(text) ~= "string" or not Guard.on(Guard.rows.guard) then return text end
    local out = string.gsub(text, "([^%.%s])%.%s*$", "%1")
    if out ~= text then Guard.metrics.stripped = Guard.metrics.stripped + 1 end
    return out
end

function Guard.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Guard.dataOf(shell)
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    if type(shell.hasModData) == "function" then
        local okHas, has = pcall(shell.hasModData, shell)
        if not okHas or has ~= true then return nil end
    end
    local ok, data = pcall(shell.getModData, shell)
    if ok and type(data) == "table" then return data end
    return nil
end

function Guard.hotData(data, now)
    if type(data) ~= "table" then return false end
    if data.ProjectALifeCombatActive == true then return true end
    local hit = tonumber(data.ProjectALifeLastHitAtMs)
    if hit ~= nil and now >= hit and now - hit < Guard.hotMs then return true end
    if now < (tonumber(data.ProjectALifeStaggerUntilMs) or 0) then return true end
    return false
end

function Guard.hotRemote(record, now)
    if not Guard.on("mpqa_dialogue_hot") then return false end
    local memory = type(record) == "table" and type(record.memory) == "table" and record.memory or nil
    return memory ~= nil and now < (tonumber(memory.hotUntilMs) or 0)
end

function Guard.reportHot(shell, record, now)
    if not Guard.on("mpqa_dialogue_hot") then return nil end
    local nowMs = Guard.nowMs()
    if Guard.hotData(Guard.dataOf(shell), nowMs) or Guard.hotGroup(record) then return Guard.hotMs end
    return nil
end

function Guard.noteRemoteHot(record, hotFor, now)
    if not Guard.on("mpqa_dialogue_hot") or type(record) ~= "table" then return end
    hotFor = tonumber(hotFor)
    if type(record.memory) ~= "table" then record.memory = {} end
    if hotFor == nil or hotFor <= 0 then
        record.memory.hotUntilMs = nil
    else
        record.memory.hotUntilMs = Guard.nowMs() + math.min(hotFor, 20000)
    end
end

function Guard.hotGroup(record)
    local memory = type(record) == "table" and type(record.memory) == "table" and record.memory or nil
    local leader = ProjectALife.ModuleLeader
    if memory == nil or memory.groupId == nil or leader == nil or type(leader.groups) ~= "table" then return false end
    local group = leader.groups[memory.groupId]
    return type(group) == "table" and group.inContact == true
end

function Guard.hot(shell, data, record, now)
    if not Guard.on(Guard.rows.quiet) then return false end
    data = data or Guard.dataOf(shell)
    now = tonumber(now) or Guard.nowMs()
    if Guard.hotData(data, now) or Guard.hotGroup(record) or Guard.hotRemote(record, now) then
        Guard.metrics.quieted = Guard.metrics.quieted + 1
        return true
    end
    return false
end

function Guard.hurt(data)
    if type(data) ~= "table" then return false end
    return data.ProjectALifeBleedOutAtMs ~= nil or data.ProjectALifeWoundLeg == true
        or (tonumber(data.ProjectALifeWounds) or 0) > 0
end

function Guard.weapon(shell)
    if shell == nil or type(shell.getPrimaryHandItem) ~= "function" then return "none" end
    local ok, item = pcall(shell.getPrimaryHandItem, shell)
    if not ok or item == nil then return "none" end
    if type(item.IsWeapon) == "function" and item:IsWeapon() ~= true then return "none" end
    if type(item.isRanged) == "function" and item:isRanged() == true then return "gun" end
    return "melee"
end

function Guard.annotate(context, shell, record)
    if type(context) ~= "table" or shell == nil or not Guard.on(Guard.rows.states) then return context end
    local data = Guard.dataOf(shell)
    local now = Guard.nowMs()
    local memory = type(record) == "table" and type(record.memory) == "table" and record.memory or nil
    context.cb = (Guard.hotData(data, now) or Guard.hotGroup(record) or Guard.hotRemote(record, now)) and "hot" or "calm"
    context.wd = Guard.hurt(data) and "hurt" or "ok"
    context.wp = Guard.weapon(shell)
    context.grp = (memory ~= nil and memory.groupId ~= nil) and "squad" or "solo"
    Guard.metrics.annotated = Guard.metrics.annotated + 1
    return context
end

function Guard.nonCombat(event)
    if type(event) ~= "string" or not Guard.on(Guard.rows.quiet) then return false end
    local verdict = Guard.verdicts[event]
    if verdict ~= nil then return verdict end
    verdict = Guard.quietExact[event] == true
    if not verdict then
        for _, prefix in ipairs(Guard.quietPrefix) do
            if string.sub(event, 1, #prefix) == prefix then verdict = true; break end
        end
    end
    Guard.verdicts[event] = verdict
    return verdict
end

return Guard
