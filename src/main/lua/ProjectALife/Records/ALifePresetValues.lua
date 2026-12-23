require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Records/ALifeDifficultyPreset"

ProjectALife = ProjectALife or {}

local Preset = {}
local Difficulty = ProjectALife.DifficultyPreset
ProjectALife.PresetValues = Preset

Preset.worldRows = {

    { key = "Population_HostileCeiling", default = 32, legacy = 16, field = "maximumHostileActors",
      tiers = { 6, 9, 12, 32, 96 }, oldTiers = { 8, 12, 16, 32, 96 } },
    { key = "Population_RatePercent", default = 200, legacy = 75, field = "spawnMultiplier",
      divide = 100, tiers = { 75, 110, 150, 200, 300 }, oldTiers = { 40, 60, 75, 125, 200 },
      was = 60, wasTiers = { 30, 45, 60, 125, 200 } },

    { key = "Offline_SquadCap", default = 45, legacy = 18, field = "offlineSquadCap",
      tiers = { 10, 30, 30, 45, 90 }, oldTiers = { 18, 18, 18, 30, 60 },
      was = 12, wasTiers = { 12, 12, 12, 30, 60 } },
    { key = "Population_PersistentSquadCap", default = 60, legacy = 3, field = "persistentSquadCap",
      tiers = { 15, 45, 45, 60, 200 }, oldTiers = { 3, 3, 3, 40, 160 }, was = 20, wasTiers = { 20, 20, 20, 40, 160 } },

    { key = "Population_PartyPercent", default = 125, field = "groupMultiplier",
      divide = 100, tiers = { 75, 90, 100, 125, 160 } },
    { key = "Party_LoneWeight", default = 2, field = "partyLoneWeight",
      tiers = { 5, 4, 3, 2, 2 } },
    { key = "Party_GroupWeight", default = 2, field = "partyGroupWeight",
      tiers = { 1, 1, 1, 2, 4 } },

    { key = "Encounters_RollPercent", default = 15, field = "encounterChance", previousHigh = 25,
      divide = 100, tiers = { 6, 8, 15, 15, 50 }, was = 40, also = 10, wasTiers = { 6, 8, 15, 15, 50 } },
    { key = "Encounters_GapHours", default = 3, field = "encounterIntervalHours",
      tiers = { 16, 12, 8, 3, 2 } },
    { key = "Encounters_IntervalMinutes", default = 45, field = "encounterIntervalMinutes",
      tiers = { 240, 180, 120, 45, 30 } },

    { key = "Outposts_MaxSites", default = 9, field = "outpostsMaxSites", explicitMinimum = 0, explicitMaximum = 24,
      tiers = { 2, 4, 6, 9, 24 } },
    { key = "Outposts_PerCity", default = 2, field = "outpostsPerCity", explicitMinimum = 1, explicitMaximum = 4,
      tiers = { 1, 1, 1, 2, 4 } },
    { key = "Outposts_OutsideCity", default = 4, field = "outpostsOutsideCity", explicitMinimum = 0, explicitMaximum = 12,
      tiers = { 0, 1, 2, 4, 12 } },
    { key = "Outposts_Chance", default = 35, field = "outpostsChance",
      tiers = { 8, 14, 20, 35, 60 } },
    { key = "Outposts_IntervalMinutes", default = 20, field = "outpostsIntervalMinutes",
      tiers = { 60, 45, 30, 20, 10 } },

    { key = "Outposts_TaskSquadCap", default = 3, legacy = 1, field = "outpostTaskSquadCap",
      tiers = { 2, 2, 2, 3, 4 } },

    { key = "Raid_MaxAttackers", default = 12, field = "raidMaxAttackers",
      tiers = { 6, 8, 8, 12, 16 } },
    { key = "Raid_ScoutSize", default = 4, field = "raidScoutSize", explicitMinimum = 1, explicitMaximum = 8,
      tiers = { 2, 2, 3, 4, 8 } },
    { key = "Support_GroupSize", default = 4, field = "supportGroupSize",
      tiers = { 2, 2, 3, 4, 6 } },
    { key = "Support_MaxCalls", default = 2, field = "supportMaxCalls",
      tiers = { 1, 1, 1, 2, 3 } },

    { key = "Population_PopulateMax", default = 75, legacy = 30, field = "populateMaximum",
      tiers = { 15, 45, 45, 75, 180 } },
    { key = "Offline_FoundGapHours", default = 3, field = "offlineFoundGapHours",
      tiers = { 12, 9, 6, 3, 1.5 } },
    { key = "Census_Size", default = 360, field = "censusSize", previousHigh = 300,
      tiers = { 60, 120, 200, 360, 1000 } },
    { key = "TownWelcome_GroupsPerTown", default = 8, field = "townWelcomePerTown",
      tiers = { 8, 8, 8, 8, 8 } },
    { key = "Population_NeighbourGroups", default = 4, field = "neighbourGroups",
      tiers = { 4, 4, 4, 4, 4 } },
    { key = "Outposts_TrioMaxActive", default = 2, field = "outpostsTrioMaxActive",
      tiers = { 2, 2, 2, 2, 2 } },
    { key = "Outposts_MegaMaxActive", default = 1, field = "outpostsMegaMaxActive",
      tiers = { 1, 1, 1, 1, 1 } },
}

Preset.byKey = {}
for _, row in ipairs(Preset.worldRows) do
    Preset.byKey[row.key] = row
end

Preset.populationTiers = { 2, 3, 4, 5 }
Preset.lowTiers = { 1, 3, 4, 5 }
Preset.followTiers = { TownWelcome_GroupsPerTown = { row = "welcome_follow_tier", tiers = { 2, 2, 3, 5, 8 } } }
Preset.handOutside = { Population_PopulateOnStart = true, Spawn_PlayerKeepOutTiles = true }
Preset.startTag = "ProjectALifeStart"

function Preset.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Preset.tierValue(row, tier)
    local follow = Preset.followTiers[row.key]
    if follow ~= nil and Preset.on(follow.row) then return follow.tiers[tier] end
    return row.tiers[tier]
end

-- a typed number stays unless it is the shipped default or an older shipped default above it (those rows all count up)
function Preset.handKept(source, row)
    local raw = tonumber(source[row.key])
    if raw == nil or Preset.same(raw, row.default) then return false end
    if raw > row.default and (Preset.same(raw, row.legacy) or Preset.same(raw, row.was)
            or Preset.same(raw, row.also) or Preset.same(raw, row.previousHigh)) then return false end
    return true
end

function Preset.outsideKept(key)
    return Preset.handOutside[key] == true and Preset.on("preset_keep_hand_values")
end

-- Population 3 means High, not unset, once the values are explicit or the save carries a start-apply record
function Preset.populationLiteral(source)
    if not Preset.on("preset_population_literal") then return false end
    if source.Preset_ExplicitValues == true then return true end
    if type(ModData) ~= "table" or type(ModData.get) ~= "function" then return false end
    local store = ModData.get(Preset.startTag)
    return type(store) == "table" and store.applied == true
end

function Preset.worldTierFor(population)
    local index = math.max(1, math.min(4, math.floor(tonumber(population) or 3)))
    if Preset.on("pop_low_tier1") then return Preset.lowTiers[index] end
    return Preset.populationTiers[index]
end

function Preset.population(source)
    source = source or {}
    local chosen = tonumber(source.Preset_Population)
    if chosen ~= nil and chosen == chosen and math.floor(chosen) ~= 3 then
        return math.max(1, math.min(4, math.floor(chosen)))
    end
    local legacy = tonumber(source.Preset_World)
    if legacy == nil or legacy ~= legacy then return 3 end
    legacy = math.floor(legacy)
    if legacy <= 2 then return 1 end
    if legacy == 3 then
        local probe = {}
        for name, value in pairs(source) do probe[name] = value end
        probe.Preset_World = 3
        return Preset.signature(probe, 3, true).untouched and 3 or 2
    end
    if legacy == 4 then return 3 end
    if chosen ~= nil and chosen == chosen and Preset.populationLiteral(source) then return 3 end
    return 4
end

function Preset.normalize(source)
    source = source or {}
    local copy = {}
    for name, value in pairs(source) do copy[name] = value end
    copy.Preset_World = Preset.worldTierFor(Preset.population(source))
    return copy
end

function Preset.hostChose(source, key, declared)
    local raw = tonumber(source[key])
    if raw == nil then return false end
    return math.abs(raw - declared) > 1e-6
end

function Preset.rowUntouched(source, row)
    local raw = tonumber(source[row.key])
    if raw == nil then return true end
    return math.abs(raw - row.default) < 1e-6 or math.abs(raw - row.tiers[3]) < 1e-6
end

function Preset.legacyUntouched(source, row, value)
    if row.legacy == nil or value <= row.tiers[3] then return false end
    local raw = tonumber(source[row.key])
    return raw ~= nil and math.abs(raw - row.legacy) < 1e-6
end

function Preset.same(a, b)
    return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6
end

function Preset.knownWorldValue(source, row, tier)
    if source[row.key] == nil then return true end
    local raw = tonumber(source[row.key])
    if raw == nil or raw ~= raw or raw == math.huge or raw == -math.huge then return false end
    if Preset.same(raw, row.default) or Preset.same(raw, row.tiers[3])
            or Preset.same(raw, row.legacy) or Preset.same(raw, row.was) or Preset.same(raw, row.also) then return true end
    if tier == 4 and row.previousHigh ~= nil and Preset.same(raw, row.previousHigh) then return true end
    if tier == 4 and row.oldTiers ~= nil and Preset.same(raw, row.oldTiers[4]) then return true end
    if tier == 4 and row.wasTiers ~= nil and Preset.same(raw, row.wasTiers[4]) then return true end
    return false
end

function Preset.signature(source, world, raw)
    if raw ~= true then source = Preset.normalize(source) end
    source = source or {}
    local requested = math.floor(tonumber(world) or tonumber(source.Preset_World) or 4)
    local result = { requested = requested, tier = requested, untouched = false }
    if source.Preset_ExplicitValues == true then return result end
    if requested < 1 or requested > 5 then return result end
    result.untouched = requested == 3 or requested == 4
    for _, row in ipairs(Preset.worldRows) do
        if not Preset.knownWorldValue(source, row, requested) then result.untouched = false end
    end
    return result
end

Preset.outsideRows = {
    { key = "Population_PopulateOnStart", legacy = 1, default = 3 },
    { key = "Spawn_PlayerKeepOutTiles", legacy = 70, default = 45 },
    { key = "Outposts_BuildBudget", legacy = 250, default = 100 },
    { key = "Combat_GunsVsZombiesPercent", legacy = 15, default = 70 },
}

function Preset.outsideValue(source, key, fallback, signature)
    source = source or {}
    local value = tonumber(source[key]) or fallback
    for _, row in ipairs(Preset.outsideRows) do
        if row.key == key and Preset.same(value, row.legacy) and not Preset.outsideKept(key) then
            signature = signature or Preset.signature(source)
            if signature.untouched then return row.default end
        end
    end
    return value
end

function Preset.signatureText(source, signature)
    signature = signature or Preset.signature(source)
    return "old world signature requested=" .. tostring(signature.requested)
        .. " effective=" .. tostring(signature.tier) .. " untouched=" .. tostring(signature.untouched)
        .. " explicit=" .. tostring((source or {}).Preset_ExplicitValues == true)
end

function Preset.worldRowValue(source, row, tier)
    if Preset.knownWorldValue(source, row, tier) then
        if Preset.on("preset_keep_hand_values") and Preset.handKept(source, row) then return nil end
        return Preset.tierValue(row, tier)
    end
    return nil
end

function Preset.worldOption(source, key, fallback)
    return fallback
end

function Preset.resolve(source, world, difficulty)
    source = Preset.normalize(source)
    world = math.floor(tonumber(world) or tonumber(source.Preset_World) or 4)
    difficulty = math.floor(tonumber(difficulty) or Difficulty.tier(source))
    local signature = Preset.signature(source, world)
    world = signature.tier
    local result = { values = {}, world = {}, difficulty = {}, signature = signature }
    for _, row in ipairs(Preset.worldRows) do
        result.values[row.key] = tonumber(source[row.key]) or row.default
        if source.Preset_ExplicitValues ~= true and world >= 1 and world <= 5 then
            local value = Preset.worldRowValue(source, row, world)
            if value ~= nil then result.world[row.key], result.values[row.key] = value, value end
        end
    end
    for _, row in ipairs(Difficulty.rows) do
        if result.values[row.key] == nil then result.values[row.key] = tonumber(source[row.key]) or row.default end
        if source.Preset_ExplicitValues ~= true and difficulty ~= 2 then
            if Difficulty.untouched(row, tonumber(source[row.key])) then
                result.difficulty[row.key] = Difficulty.option(row.key, row.default, source)
            end
        elseif source.Preset_ExplicitValues ~= true and Difficulty.stale(row, tonumber(source[row.key])) then
            result.difficulty[row.key] = row.default
        end
    end
    for key, value in pairs(result.difficulty) do result.values[key] = value end
    for _, row in ipairs(Preset.outsideRows) do
        local value = Preset.outsideValue(source, row.key, row.default, signature)
        result.values[row.key] = value
        if source[row.key] ~= nil and not Preset.same(tonumber(source[row.key]), value) then result.world[row.key] = value end
    end
    return result
end

Preset.aimValues = { 40, 65, 100, 125, 150, 180 }

function Preset.aimDifficultyPercent(choice)
    return Preset.aimValues[math.floor(tonumber(choice) or 3)] or 100
end

function Preset.applyWorld(current, source)
    source = Preset.normalize(source)
    local resolved = Preset.resolve(source, current.presetWorld, current.presetDifficulty)
    local values = resolved.world
    current.presetWorld = resolved.signature.tier
    current.presetSignature = resolved.signature
    for _, row in ipairs(Preset.worldRows) do
        local value = values[row.key]
        if source.Preset_ExplicitValues == true then
            local raw = tonumber(source[row.key])
            if raw ~= nil and row.explicitMaximum ~= nil then
                value = math.floor(math.max(row.explicitMinimum, math.min(row.explicitMaximum, raw)))
            end
        end
        if value ~= nil then current[row.field] = value / (row.divide or 1) end
    end
    return current
end

function Preset.applyDifficulty(current, source)
    source = Preset.normalize(source)
    local values = Preset.resolve(source, current.presetWorld, current.presetDifficulty).difficulty
    for _, row in ipairs(Difficulty.rows) do
        local value = values[row.key]
        if value ~= nil then
            if row.aim == true then value = Preset.aimDifficultyPercent(value) end
            current[row.field] = value
        end
    end
    return current
end

function Preset.reapply(source, key, tier)
    local chosen = {}
    for name, value in pairs(source or {}) do chosen[name] = value end
    local population = key == "Preset_Population"
    local values = Preset.resolve(chosen).values
    chosen[key] = tier
    chosen.Preset_ExplicitValues = false
    local rows = population and Preset.worldRows or Difficulty.rows
    for _, row in ipairs(rows) do chosen[row.key] = row.default end
    local world
    if population then
        chosen.Preset_World = 4
        world = Preset.worldTierFor(tier)
    end
    local applied = Preset.resolve(chosen, world).values
    for _, row in ipairs(rows) do
        values[row.key] = applied[row.key]
        if not population and tier == 2 and row.tiers[2] ~= nil then values[row.key] = row.tiers[2] end
    end
    values.Preset_ExplicitValues = true
    if population then values.Preset_World = 4 end
    return values
end

return Preset

