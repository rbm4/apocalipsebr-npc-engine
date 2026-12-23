require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Preset = { rows = {
    { key = "Combat_DamagePercent", default = 72, field = "npcDamagePercent", tiers = { 75, 100, 150, 200 } },
    { key = "NpcHealth_Percent", default = 98, field = "npcHealthPercent", tiers = { 75, 100, 150, 200 } },
    { key = "Combat_AimDifficulty", default = 3, field = "aimPlayerPercent", aim = true, tiers = { 2, 3, 4, 5 } },
    { key = "Warning_ChancePercent", default = 15, field = "warningChancePercent", tiers = { 40, 15, 10, 5 } },
    { key = "Warning_KosAtVillain", default = 90, field = "warningKosAtVillain", tiers = { 70, 90, 95, 100 } },
    { key = "Warning_KosAtNeutral", default = 15, field = "warningKosAtNeutral", tiers = { 5, 15, 30, 50 } },
    { key = "Warning_KosAtLegend", default = 4, field = "warningKosAtLegend", tiers = { 1, 4, 10, 20 } },
    { key = "Robbery_Chance", default = 100, field = "robberyChance", tiers = { 50, 100, 150, 200 } },
    { key = "Encounter_BetrayalPercent", default = 100, field = "encounterBetrayalPercent", tiers = { 50, 100, 150, 200 } },
    { key = "GunFear_Percent", default = 60, field = "gunFearPercent", tiers = { 80, 60, 40, 20 } },
    { key = "Panic_Strength", default = 100, field = "panicStrength", tiers = { 150, 100, 70, 40 } },
    { key = "Raid_Chance", default = 0.025, field = "raidChance", previous = 0.01, tiers = { 0.01, 0.025, 0.05, 0.1 } },
    { key = "Raid_MinDay", default = 21, field = "raidMinDay", previous = 30, tiers = { 30, 21, 14, 7 } },
    { key = "Raid_CooldownDays", default = 14, field = "raidCooldownDays", previous = 21, tiers = { 42, 14, 10, 7 } },
    { key = "Raid_Waves", default = 4, field = "raidWaves", previous = 3, tiers = { 2, 4, 5, 6 } },
    { key = "Raid_GroupSize", default = 8, field = "raidGroupSize", previous = 6, tiers = { 4, 8, 10, 12 } },
    { key = "Support_Chance", default = 35, field = "supportChance", previous = 20, tiers = { 8, 35, 50, 60 } },
    { key = "Support_CooldownHours", default = 1.5, field = "supportCooldownHours", previous = 3, tiers = { 6, 1.5, 1, 0.75 } },
    { key = "Support_SpotlightChance", default = 20, field = "supportSpotlightChance", previous = 12, tiers = { 4, 20, 30, 40 } },
}, byKey = {} }
ProjectALife.DifficultyPreset = Preset

for _, row in ipairs(Preset.rows) do Preset.byKey[row.key] = row end

if ProjectALife.Experiments ~= nil and ProjectALife.Experiments.enabled("uicards_raid_days") ~= true then
    Preset.byKey.Raid_MinDay.tiers = { 60, 21, 14, 10 }
end

Preset.defaultTier = 1
if ProjectALife.Experiments ~= nil and ProjectALife.Experiments.enabled("uicards_easy_default") ~= true then Preset.defaultTier = 2 end

function Preset.source(source)
    if type(source) == "table" then return source end
    return type(SandboxVars) == "table" and type(SandboxVars.ALife) == "table" and SandboxVars.ALife or {}
end

function Preset.tier(source)
    source = Preset.source(source)
    local value = tonumber(source.Preset_Difficulty)
    if value == nil or value ~= value then return 2 end
    return math.max(1, math.min(4, math.floor(value)))
end

function Preset.stale(row, raw)
    return raw ~= nil and row.previous ~= nil and math.abs(raw - row.previous) < 1e-6
end

function Preset.untouched(row, raw)
    if raw == nil then return true end
    if math.abs(raw - row.default) < 1e-6 then return true end
    if Preset.stale(row, raw) then return true end
    return row.tiers[2] ~= nil and math.abs(raw - row.tiers[2]) < 1e-6
end

function Preset.option(key, value, source)
    source = Preset.source(source)
    if source.Preset_ExplicitValues == true then return value end
    local row, tier = Preset.byKey[key], Preset.tier(source)
    if row == nil then return value end
    if tier == 2 then
        if Preset.stale(row, tonumber(source[key])) then return row.default end
        return value
    end
    if not Preset.untouched(row, tonumber(source[key])) then return value end
    return row.tiers[tier]
end

function Preset.hostileLimit()
    return nil
end

return Preset
