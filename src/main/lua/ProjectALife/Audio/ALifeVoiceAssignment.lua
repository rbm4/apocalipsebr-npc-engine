ProjectALife = ProjectALife or {}

local Assignment = {

    pools = {},
    fallback = { male = {}, female = {} },
}

local OUTLAWS = { "pal_outlaw_1", "pal_outlaw_2", "pal_outlaw_3" }
local ANARCHISTS = { "pal_freedom_1", "pal_freedom_2", "pal_freedom_3" }
local MERCENARIES = { "pal_mercenary_1", "pal_mercenary_2", "pal_mercenary_3", "pal_mercenary_4",
    "pal_mercenary_5", "pal_mercenary_6", "pal_mercenary_7", "pal_mercenary_8" }
local EXPERIENCED = { "pal_csky_1", "pal_csky_2", "pal_csky_3" }
local PARAMILITARY = { "pal_dolg_1", "pal_dolg_2", "pal_dolg_3" }
local SCIENTISTS = { "pal_ecolog_1", "pal_ecolog_2", "pal_ecolog_3" }
local SOLDIERS = { "pal_military_1", "pal_military_2", "pal_military_3" }
local FOREIGN = { "pal_stalker_1", "pal_stalker_2", "pal_stalker_3" }
local LAW = { "pal_law_enforcement_team_lead", "pal_law_enforcement_operator_1", "pal_law_enforcement_operator_2",
    "pal_law_enforcement_operator_3", "pal_law_enforcement_operator_4" }
local AMERICANS = { "pal_american_survivor_1", "pal_american_survivor_2", "pal_american_survivor_3" }
local RUSSIANS = { "pal_russian_survivor_1", "pal_russian_survivor_2", "pal_russian_survivor_3" }
local WOMEN = { "pal_american_female_survivor", "pal_foreign_female_survivor" }
-- Four profiles are women's voices: Military Soldier 2, Outlaw Survivor 3, Law Enforcement -
-- Operator 2 and American Survivor 2. Each is the voice of the women of its own kind of faction.
-- They stay in the men's lists above so that the men's seeded picks do not shift; a man whose pick
-- lands on one steps on to the next voice of his own (see assign).
local SOLDIER_WOMEN = { "pal_military_2" }
local OUTLAW_WOMEN = { "pal_outlaw_3" }
local LAW_WOMEN = { "pal_law_enforcement_operator_2" }
local AMERICAN_WOMEN = { "pal_american_survivor_2" }
local MILITARY = { "alife_argent_isolation", "alife_armor_school", "alife_army_medical", "alife_blackglass",
    "alife_delta_detachment", "alife_deserters", "alife_engineer_holdouts", "alife_guard_engineers",
    "alife_guard_infantry", "alife_guard_remnants", "alife_mp_brigade", "alife_reservist_remnants",
    "alife_road_militia", "alife_sf_detachment", "alife_training_remnants", "alife_transport_detail" }

local function join(...)
    local result = {}
    for _, list in ipairs({ ... }) do
        for _, id in ipairs(list) do result[#result + 1] = id end
    end
    return result
end

Assignment.pools = {
    alife_drifters = { male = join(OUTLAWS, ANARCHISTS), female = OUTLAW_WOMEN },
    alife_blacktop = { male = join(OUTLAWS, { "pal_mercenary_1", "pal_mercenary_2", "pal_mercenary_3", "pal_mercenary_4" }), female = OUTLAW_WOMEN },
    alife_ashguard = { male = MERCENARIES, female = WOMEN },

    alife_stillwater = { male = join(EXPERIENCED, FOREIGN), female = WOMEN },
    alife_kettle = { male = join(RUSSIANS, ANARCHISTS), female = WOMEN },
    alife_guard = { male = join(SOLDIERS, PARAMILITARY), female = SOLDIER_WOMEN },
    alife_cordon = { male = SOLDIERS, female = SOLDIER_WOMEN },
    alife_police = { male = LAW, female = LAW_WOMEN },
    alife_fire = { male = join(AMERICANS, EXPERIENCED), female = AMERICAN_WOMEN },
    alife_riverside = { male = join(AMERICANS, EXPERIENCED, SCIENTISTS), female = AMERICAN_WOMEN },

}
-- The other military factions name only their women's voice; their men keep the general list.
for _, factionId in ipairs(MILITARY) do Assignment.pools[factionId] = { female = SOLDIER_WOMEN } end
Assignment.military = MILITARY
Assignment.fallback = {
    male = join(OUTLAWS, ANARCHISTS, MERCENARIES, EXPERIENCED, PARAMILITARY, SCIENTISTS, SOLDIERS, FOREIGN, LAW, AMERICANS, RUSSIANS),
    female = join(AMERICAN_WOMEN, WOMEN),
}

function Assignment.stableIndex(seed, maximum)
    if type(maximum) ~= "number" or maximum < 1 then return 1 end
    local value = 7
    seed = tostring(seed or "")
    for index = 1, #seed do value = (value * 131 + string.byte(seed, index)) % 2147483647 end
    return (value % maximum) + 1
end

function Assignment.pool(factionId, female)
    local key = female == true and "female" or "male"
    local pool = Assignment.pools[tostring(factionId or "")]
    if type(pool) == "table" and type(pool[key]) == "table" and #pool[key] > 0 then return pool[key] end
    return Assignment.fallback[key] or {}
end

function Assignment.shipped(id, catalog)
    catalog = catalog or ProjectALife.VoiceCatalog
    if type(catalog) ~= "table" or type(catalog.profiles) ~= "table" then return false end
    local profile = catalog.profiles[id]
    return profile ~= nil and profile.shipEnabled ~= false
end

-- Whether a profile is in the voice of the given sex. A list can hold a profile of the other voice:
-- four of the men's lists hold a woman's, and a voice add-on can record any profile in either voice.
function Assignment.voiced(id, female, catalog)
    catalog = catalog or ProjectALife.VoiceCatalog
    local profile = type(catalog) == "table" and type(catalog.profiles) == "table" and catalog.profiles[id] or nil
    if profile == nil or profile.gender == "mixed" then return true end
    return (profile.female == true) == (female == true)
end

function Assignment.assign(requested, factionId, female, seed, catalog)
    local id = type(requested) == "string" and string.lower(requested) or ""
    -- A voice that was chosen or saved is kept as it is, as long as it is in the speaker's own voice.
    -- One that is not (a voice add-on marks which voice each profile was recorded in, and can say a
    -- profile the roster gives to men is a woman's) would never be heard, so the speaker takes a
    -- faction voice that fits instead.
    local chosen = id ~= "" and id ~= "*" and id ~= "random" and Assignment.shipped(id, catalog)
    if chosen and Assignment.voiced(id, female, catalog) then return id, "requested" end
    local pool = Assignment.pool(factionId, female)
    if #pool == 0 then return id, chosen and "requested" or "no_pool" end
    local index = Assignment.stableIndex(tostring(seed or "") .. "|" .. tostring(factionId or ""), #pool)
    -- The seeded pick stands whenever it is in the right voice, so nobody's automatic voice moves.
    -- Only a pick in the wrong voice steps on to the next one that fits.
    for offset = 0, #pool - 1 do
        local candidate = pool[(index + offset - 1) % #pool + 1]
        if Assignment.voiced(candidate, female, catalog) then return candidate, chosen and "wrong_voice" or "faction" end
    end
    if chosen then return id, "requested" end
    return pool[index], "faction"
end

ProjectALife.VoiceAssignment = Assignment
return Assignment
