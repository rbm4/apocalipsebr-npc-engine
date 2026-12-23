require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.MetaSoundPolicy ~= nil then return ProjectALife.MetaSoundPolicy end

local P = {
    adapters = {},
    options = {
        phones = "MetaSound_Phones",
        tv = "MetaSound_TvRadio",
        police = "MetaSound_PoliceRadio",
        gunfire = "MetaSound_Gunfire",
        bells = "MetaSound_BellsSirens",
        nature = "MetaSound_Nature",
        numbers = "MetaSound_Numbers",
    },
    names = {
        PALWorldSessionAlarm = "phones", PALWorldCarAlarm = "phones", PALWorldCarAlarm2 = "phones",
        PALWorldBroadcast = "tv", PALWorldRadioBackup = "tv", PALWorldRadioOff = "tv",
        PALWorldPoliceSiren = "bells", PALWorldSirensServices = "bells", PALWorldAirRaidSiren = "bells",
        PALWireSirenB = "bells", PALWireSirenC = "bells", PALWireChurchOne = "bells", PALWireChurchFour = "bells",
        PALWireShotgun5 = "gunfire", PALWireMachinegun = "gunfire", PALWorldShootout = "gunfire",
        PALWorldShootout2 = "gunfire", PALWorldHunterRifle = "gunfire", PALWorldScream = "gunfire",
        PALWorldDistress1 = "gunfire", PALWorldDistress2 = "gunfire", PALWorldTortured = "gunfire",
        PALWorldArtillery1 = "gunfire", PALWorldArtillery2 = "gunfire", PALWorldArtillery3 = "gunfire",
        PALWorldWarExplosions = "gunfire", PALWorldRoundWhizz = "gunfire",
        PALWireOceanCliff = "nature", PALWireOceanSmall = "nature", PALWireForest = "nature",
        PALWireNumbers = "numbers", PALWireGong = "numbers",
        PALWorldEerie1 = "other", PALWorldEerie2 = "other", PALWorldEerie3 = "other", PALWorldEerie4 = "other",
        PALWorldEerie5 = "other", PALWorldEerie6 = "other", PALWorldHeliPass1 = "other",
        PALWorldHeliPass2 = "other", PALWorldHeliPass3 = "other", PALWorldHeliPass4 = "other",
        PALWorldCarCrash1 = "other", PALWorldCarCrash2 = "other", PALWorldCarCrash3 = "other",
        PALWorldCarPullup2 = "other", PALWorldJetOverhead = "other", PALWorldTrainer = "other",
    },
    prefixes = { { "PALWirePhone", "phones" }, { "PALWirePolice", "police" }, { "PALWireScream", "gunfire" } },
    metrics = { refused = 0, scaled = 0 },
}
ProjectALife.MetaSoundPolicy = P

function P.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("meta_sound_options") == true
end

function P.option(name, fallback)
    local vars = P.adapters.vars
    if vars == nil and type(SandboxVars) == "table" then vars = SandboxVars.ALife end
    local value
    if type(vars) == "table" then value = vars[name] end
    if value == nil then return fallback end
    return value
end

function P.category(name)
    if type(name) ~= "string" then return nil end
    local hit = P.names[name]
    if hit ~= nil then return hit end
    for _, row in ipairs(P.prefixes) do
        if string.sub(name, 1, #row[1]) == row[1] then return row[2] end
    end
    return nil
end

function P.allowed(category)
    if category == nil or not P.on() then return true end
    if P.option("MetaSound_Enabled", true) == false then return false end
    local key = P.options[category]
    if key == nil then return true end
    return P.option(key, true) ~= false
end

function P.scale()
    if not P.on() then return 1 end
    local pct = tonumber(P.option("MetaSound_Volume", 100)) or 100
    if pct < 0 then pct = 0 end
    if pct > 100 then pct = 100 end
    return pct / 100
end

function P.gateBase(name, volume)
    local category = P.category(name)
    if category == nil then return true, volume end
    if not P.allowed(category) then
        P.metrics.refused = P.metrics.refused + 1
        return false, nil
    end
    local scale = P.scale()
    if scale <= 0 then
        P.metrics.refused = P.metrics.refused + 1
        return false, nil
    end
    if scale >= 1 then return true, volume end
    P.metrics.scaled = P.metrics.scaled + 1
    return true, (tonumber(volume) or 1) * scale
end

-- audio2: the numbers station, its gong and the TV broadcast cue (all played through radios and TVs)
-- run only inside a world day window and at a fraction of their script volume; values are the old volumes
P.audio2 = {
    row = "audio2_numbers_window",
    dayFrom = 3, dayTo = 5, scale = 0.5,
    cues = { PALWireNumbers = 0.40, PALWireGong = 0.40, PALWorldBroadcast = 0.70 },
}

function P.audio2Cue(name)
    if P.audio2.cues[name] == nil then return false end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(P.audio2.row) == true
end

function P.worldDay()
    local hours
    if type(P.adapters.hours) == "function" then
        hours = P.adapters.hours()
    else
        pcall(function() hours = getGameTime():getWorldAgeHours() end)
    end
    hours = tonumber(hours)
    if hours == nil or hours ~= hours or hours < 0 then hours = 0 end
    return math.floor(hours / 24) + 1
end

function P.audio2DayOk()
    local day = P.worldDay()
    return day >= P.audio2.dayFrom and day <= P.audio2.dayTo
end

function P.gate(name, volume)
    local cue = P.audio2Cue(name)
    if cue and not P.audio2DayOk() then
        P.metrics.refused = P.metrics.refused + 1
        return false, nil
    end
    local ok, out = P.gateBase(name, volume)
    if ok and cue and volume ~= nil then
        P.metrics.scaled = P.metrics.scaled + 1
        out = (tonumber(out) or P.audio2.cues[name]) * P.audio2.scale
    end
    return ok, out
end

function P.allowsName(name)
    local ok = P.gate(name, nil)
    return ok == true
end

return P
