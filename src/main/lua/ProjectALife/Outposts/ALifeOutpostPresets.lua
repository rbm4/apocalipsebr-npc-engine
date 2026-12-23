require "ProjectALife/Core/ALifeLegacyIds"
require "ProjectALife/Outposts/ALifeOutpostTemplateData"
require "ProjectALife/Outposts/ALifeOutpostTemplateV2Raid"
require "ProjectALife/Outposts/ALifeOutpostTemplateV2State"
require "ProjectALife/Outposts/ALifeOutpostTemplateV2Folk"
require "ProjectALife/Outposts/ALifeOutpostTemplateV2Grand"

ProjectALife = ProjectALife or {}

local Presets = { list = {}, byId = {} }
ProjectALife.OutpostPresets = Presets

Presets.Stores = {
    munitions = {
        { "Base.Bullets9mm", 6, 15 }, { "Base.556Bullets", 4, 20 },
        { "Base.ShotgunShells", 4, 8 }, { "Base.Bullets45", 3, 12 },
        { "Base.308Bullets", 2, 10 }, { "Base.Bullets38", 3, 12 },
    },

    rations = {
        { "Base.WaterRationCan", 5, 2 }, { "Base.Crackers", 4, 2 },
        { "Base.DehydratedMeatStick", 3, 2 }, { "Base.PeanutButter", 3, 1 },
        { "Base.DriedBlackBeans", 2, 1 }, { "Base.CannedMilk", 1, 1 },
    },

    medicine = {
        { "Base.RippedSheets", 6, 3 }, { "Base.PlantainCataplasm", 3, 2 },
        { "Base.ComfreyCataplasm", 2, 1 }, { "Base.WildGarlicCataplasm", 2, 1 },
        { "Base.Coldpack", 2, 1 }, { "Base.Antibiotics", 1, 1 },
    },
    hardware = {
        { "Base.Nails", 4, 25 }, { "Base.Screws", 4, 20 }, { "Base.Plank", 4, 4 },
        { "Base.Screwdriver", 2, 1 }, { "Base.Rope", 2, 1 }, { "Base.Wire", 1, 1 },
    },

    scrap = {
        { "Base.ScrapMetal", 5, 3 }, { "Base.SmallSheetMetal", 3, 2 }, { "Base.MetalBar", 3, 2 },
        { "Base.ElectronicsScrap", 3, 3 }, { "Base.Wire", 2, 2 }, { "Base.Nails", 3, 12 },
        { "Base.Hammer", 1, 1 }, { "Base.Crowbar", 1, 1 }, { "Base.Battery", 1, 1 }, { "Base.PetrolCan", 1, 1 },
    },

    contraband = {
        { "Base.Whiskey", 4, 2 }, { "Base.BeerBottle", 4, 3 }, { "Base.CigarettePack", 4, 2 },
        { "Base.Pills", 3, 2 }, { "Base.Bullets9mm", 3, 10 }, { "Base.ShotgunShells", 2, 6 },
        { "Base.Matches", 2, 2 }, { "Base.Chocolate", 2, 2 },
    },

    tradegoods = {
        { "Base.Coffee2", 3, 2 }, { "Base.Teabag2", 3, 2 }, { "Base.Chocolate", 3, 2 }, { "Base.Honey", 2, 1 },
        { "Base.TinnedBeans", 3, 3 }, { "Base.CannedCorn", 3, 3 }, { "Base.Bandage", 3, 3 },
        { "Base.AlcoholBandage", 2, 2 }, { "Base.Candle", 2, 2 }, { "Base.Matches", 2, 2 },
    },
}

Presets.Dressing = {
    munitionsCrate = "location_military_generic_01_4",
    rationsCrate = "location_shop_greenes_01_35",
    campBox = "furniture_storage_02_18",
    medicineDrawers = "location_community_medical_01_37",
    hardwareCabinet = "location_business_machinery_01_33",

    roadBlock = { alongX = "street_decoration_01_28", alongY = "street_decoration_01_29" },
    barrier = "fencing_01_100",
    floodlamp = "lighting_outdoor_01_49",
    table = "furniture_tables_low_01_16",
    logPile = { { "camping_01_37", 0, 0 }, { "camping_01_36", 0, 1 } },
    bunk = { { "furniture_bedding_01_85", 0, 0 }, { "furniture_bedding_01_84", 0, 1 } },
    sickbed = { { "location_community_medical_01_73", 0, 0 }, { "location_community_medical_01_72", 0, 1 } },
    litter = {
        paper = { "d_trash_1_0", "d_trash_1_3", "d_trash_1_6", "d_trash_1_14", "d_trash_1_22" },
        plastic = { "d_trash_1_8", "d_trash_1_12", "d_trash_1_17", "d_trash_1_21" },
        bags = { "d_trash_1_9", "d_trash_1_10", "d_trash_1_11" },
        wood = { "d_trash_1_24" },
    },
}
local D = Presets.Dressing

Presets.factionRuled = { sturdy_house = true, holdout_house = true, bridge_checkpoint = true,
    military_fort = true, survivor_farmstead = true, trader_market = true, ranger_camp = true,
    mega_fortress = true }

-- planVersion read live: `on` while the lab row is on, else `off`; new sites copy it, older sites keep theirs
function Presets.labVersion(preset, row, on, off)
    return setmetatable(preset, { __index = function(_, key)
        if key ~= "planVersion" then return nil end
        local lab = ProjectALife.Experiments
        if lab ~= nil and type(lab.enabled) == "function" and lab.enabled(row) == true then return on end
        return off
    end })
end

local function add(preset)

    if not Presets.factionRuled[preset.id] and preset.template ~= true then
        preset.hostileToPlayers = true
    end
    Presets.list[#Presets.list + 1] = preset
    Presets.byId[preset.id] = preset
end

add({
    id = "police_station", label = "Fortified station", class = "building",

    roomNames = { "police", "armystorage", "gunstore" },
    minArea = 120, maxArea = 2600,
    minDay = 3, lifetime = { minHours = 96, maxHours = 240 },
    garrison = { min = 4, max = 6 },
    squad = { size = { min = 2, max = 4 }, maxLive = 2, maxOffline = 0,
        intervalHours = { min = 4, max = 10 },
        taskWeights = { patrol = 40, scavenge = 35, hunt = 25 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 2,
    kit = {
        { op = "mark_entrances" },
        { op = "barricade_doors", planks = 3 },

        { op = "barricade_windows", chance = 100, material = "metal" },

        { op = "entry_barrier", run = 5, standoff = 3, pieces = D.roadBlock },
        { op = "yard_barrier", span = 4, standoff = 6, sprite = D.barrier },
        { op = "campfire", at = "interior" },
        { op = "object", at = "interior", pieces = D.logPile },
        { op = "container", sprite = D.munitionsCrate, loot = "munitions", draws = 4 },
        { op = "container", sprite = D.rationsCrate, loot = "rations", draws = 3 },
        { op = "container", sprite = D.medicineDrawers, loot = "medicine", draws = 2 },
        { op = "generator", at = "yard" },
        { op = "light", sprite = D.floodlamp, at = "interior" },
        { op = "blood", count = 6, at = "interior" },
        { op = "items", item = "Base.Bullets38", count = 2, stack = 6, at = "interior" },
        { op = "dress_litter", kinds = { "paper", "bags", "plastic" }, heaps = 4 },
        { op = "radio", sprite = "appliances_com_01_0", at = "interior" },
    },
})

add({
    id = "sturdy_house", label = "Held house", class = "building",
    roomNames = nil, minArea = 60, maxArea = 400,
    minDay = 1, lifetime = { minHours = 72, maxHours = 192 },
    garrison = { min = 3, max = 5 },
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0,
        intervalHours = { min = 6, max = 12 },
        taskWeights = { patrol = 30, scavenge = 60, hunt = 10 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 2,
    kit = {
        { op = "mark_entrances" },
        { op = "barricade_doors", planks = 3 },
        { op = "barricade_windows", chance = 100 },

        { op = "entry_barrier", run = 3, standoff = 1,
            pieces = { alongX = D.barrier, alongY = D.barrier } },
        { op = "campfire", at = "yard" },
        { op = "container", sprite = D.rationsCrate, loot = "rations", draws = 3 },
        { op = "container", sprite = D.hardwareCabinet, loot = "hardware", draws = 2 },
        { op = "dress_litter", kinds = { "paper", "plastic" }, heaps = 2 },
        { op = "radio", sprite = "appliances_com_01_0", at = "interior" },
    },
})

add({
    id = "fortified_field_base", label = "Fortified field base", class = "clearing",
    manualOnly = true,
    footprint = { w = 15, h = 15 },
    minDay = 3, lifetime = { minHours = 120, maxHours = 288 },
    garrison = { min = 5, max = 7 },

    stance = "garrison", awareness = 1,

    posts = { { x = -5, y = -1 }, { x = 5, y = 4 }, { x = -4, y = -2 },
        { x = -2, y = 5 }, { x = 2, y = 5 }, { x = -1, y = 1 }, { x = 1, y = 1 } },
    squad = { size = { min = 2, max = 4 }, maxLive = 2, maxOffline = 1,
        intervalHours = { min = 4, max = 9 },
        taskWeights = { patrol = 55, scavenge = 30, hunt = 15 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,

    planVersion = 3,
    kit = {
        { op = "site_survey" },
        { op = "site_clearance" },

        { op = "fortified_perimeter", family = "palisade", gate = "double" },

        { op = "guard_tower", offset = { x = 1, y = -6 }, door = "S", facing = "N" },

        { op = "object", sprite = D.barrier, offset = { x = -3, y = 6 } },
        { op = "object", sprite = D.barrier, offset = { x = -2, y = 6 } },
        { op = "object", sprite = D.barrier, offset = { x = 2, y = 6 } },
        { op = "object", sprite = D.barrier, offset = { x = 3, y = 6 } },

        { op = "object", sprite = D.roadBlock.alongX, offset = { x = -2, y = -6 } },
        { op = "object", sprite = D.roadBlock.alongY, offset = { x = -6, y = 6 } },
        { op = "object", sprite = D.roadBlock.alongY, offset = { x = 6, y = 6 } },

        { op = "tent", offset = { x = -2, y = -4 } },
        { op = "tent", offset = { x = -3, y = -1 } },
        { op = "tent", offset = { x = -3, y = 3 } },
        { op = "tent", offset = { x = 3, y = 3 } },
        { op = "campfire", at = "center" },
        { op = "object", sprite = D.table, offset = { x = -5, y = 3 } },
        { op = "object", pieces = D.bunk, offset = { x = 5, y = 1 } },
        { op = "container", sprite = D.hardwareCabinet, loot = "hardware",
            draws = 3, offset = { x = -6, y = 1 } },
        { op = "items", item = "Base.Plank", count = 1, stack = 3, offset = { x = -6, y = 2 } },
        { op = "generator", offset = { x = 5, y = -1 } },

        { op = "light", sprite = D.floodlamp, offset = { x = 0, y = -2 } },
        { op = "light", sprite = D.floodlamp, offset = { x = 0, y = 5 } },
        { op = "container", sprite = D.munitionsCrate, loot = "munitions",
            draws = 5, offset = { x = -3, y = 5 } },
        { op = "container", sprite = D.medicineDrawers, loot = "medicine",
            draws = 3, offset = { x = 0, y = 3 } },
        { op = "container", sprite = D.rationsCrate, loot = "rations",
            draws = 4, offset = { x = 3, y = 5 } },
        { op = "radio", sprite = "appliances_com_01_0",
            offset = { x = -1, y = -5 } },
    },
})

add({
    id = "forest_camp", label = "Forest camp", class = "clearing",
    manualOnly = true, legacy = true,
    footprint = { w = 10, h = 10 },
    minDay = 0, lifetime = { minHours = 48, maxHours = 120 },
    garrison = { min = 2, max = 4 },

    stance = "camp",
    awareness = 1,
    schedule = { style = "camp" },
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0,
        intervalHours = { min = 6, max = 12 },
        taskWeights = { patrol = 20, scavenge = 70, hunt = 10 } },
    hostileToPlayers = "faction",
    radio = false, theftTurnsHostile = true,
    planVersion = 2,
    kit = {
        { op = "site_survey" },
        { op = "site_clearance" },
        { op = "tent", offset = { x = -2, y = -3 } },
        { op = "tent", offset = { x = 3, y = -3 } },
        { op = "tent", offset = { x = -2, y = 2 } },
        { op = "campfire", at = "center" },
        { op = "object", sprite = D.table, offset = { x = 3, y = 2 } },
        { op = "container", sprite = D.rationsCrate, loot = "rations",
            draws = 3, offset = { x = 3, y = 3 } },
        { op = "container", sprite = D.campBox, loot = "hardware",
            draws = 2, offset = { x = -3, y = 3 } },
        { op = "items", item = "Base.BeerCanEmpty", count = 5, stack = 3, at = "center" },
        { op = "dress_litter", kinds = { "bags", "wood", "paper" }, heaps = 3 },
    },
})

add({
    id = "field_hospital", label = "Field aid station", class = "clearing",
    manualOnly = true, legacy = true,
    footprint = { w = 13, h = 13 },
    minDay = 2, lifetime = { minHours = 96, maxHours = 216 },
    garrison = { min = 3, max = 5 },
    stance = "guard", awareness = 1,
    roles = { "medic" },
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 1,
        intervalHours = { min = 5, max = 11 },
        taskWeights = { patrol = 35, scavenge = 55, hunt = 10 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,

    planVersion = 3,
    kit = {
        { op = "site_survey" },
        { op = "site_clearance" },

        { op = "fortified_perimeter", family = "wood", gate = "single" },

        { op = "object", pieces = D.sickbed, offset = { x = -5, y = -4 } },
        { op = "object", pieces = D.sickbed, offset = { x = -5, y = -1 } },
        { op = "object", pieces = D.sickbed, offset = { x = 5, y = -4 } },
        { op = "object", pieces = D.sickbed, offset = { x = 5, y = -1 } },
        { op = "container", sprite = D.medicineDrawers, loot = "medicine",
            draws = 5, offset = { x = 0, y = -5 } },
        { op = "container", sprite = D.medicineDrawers, loot = "medicine",
            draws = 4, offset = { x = 1, y = -5 } },
        { op = "container", sprite = D.rationsCrate, loot = "rations",
            draws = 3, offset = { x = 4, y = 3 } },
        { op = "generator", offset = { x = -4, y = 4 } },
        { op = "light", sprite = D.floodlamp, at = "center" },
        { op = "radio", sprite = "appliances_com_01_0", offset = { x = -2, y = 4 } },
    },
})

add({
    id = "supply_depot", label = "Supply depot", class = "clearing",
    manualOnly = true, legacy = true,
    footprint = { w = 12, h = 12 },
    minDay = 5, lifetime = { minHours = 120, maxHours = 264 },
    garrison = { min = 4, max = 6 },
    stance = "guard", awareness = 1,
    squad = { size = { min = 2, max = 4 }, maxLive = 2, maxOffline = 1,
        intervalHours = { min = 4, max = 10 },
        taskWeights = { patrol = 45, scavenge = 40, hunt = 15 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 2,
    kit = {
        { op = "site_survey" },
        { op = "site_clearance" },
        { op = "fortified_perimeter", family = "palisade", gate = "double" },

        { op = "guard_tower", offset = { x = 0, y = -5 }, door = "S", facing = "N" },
        { op = "generator", offset = { x = -4, y = -5 } },
        { op = "light", sprite = D.floodlamp, offset = { x = -2, y = -3 } },
        { op = "light", sprite = D.floodlamp, offset = { x = 0, y = 4 } },
        { op = "object", sprite = D.barrier, offset = { x = -2, y = 5 } },
        { op = "object", sprite = D.barrier, offset = { x = 2, y = 5 } },

        { op = "container", sprite = D.munitionsCrate, loot = "munitions",
            draws = 6, offset = { x = -3, y = 0 } },
        { op = "container", sprite = D.hardwareCabinet, loot = "hardware",
            draws = 4, offset = { x = -3, y = 1 } },
        { op = "container", sprite = D.rationsCrate, loot = "rations",
            draws = 5, offset = { x = 3, y = 0 } },
        { op = "container", sprite = D.medicineDrawers, loot = "medicine",
            draws = 2, offset = { x = 3, y = 1 } },
        { op = "campfire", at = "center" },
        { op = "items", item = "Base.Plank", count = 4, stack = 3, at = "center" },
        { op = "dress_litter", kinds = { "bags", "paper" }, heaps = 3 },
        { op = "radio", sprite = "appliances_com_01_0", offset = { x = 0, y = 3 } },
    },
})

add({
    id = "holdout_house", label = "Holdout", class = "building",
    roomNames = nil, minArea = 40, maxArea = 300,
    minDay = 0, lastDay = 10, lifetime = { minHours = 24, maxHours = 96 },
    perCity = 2,
    garrison = { min = 1, max = 3 },
    squad = { size = { min = 0, max = 0 }, maxLive = 0, maxOffline = 0,
        intervalHours = { min = 999, max = 999 }, taskWeights = {} },
    hostileToPlayers = false,
    radio = false, theftTurnsHostile = true,
    stance = "holdout",
    planVersion = 2,
    kit = {
        { op = "mark_entrances" },
        { op = "barricade_doors", planks = 3 },

        { op = "barricade_windows", chance = 100, planks = 4 },
        { op = "container", sprite = D.rationsCrate, loot = "rations", draws = 2 },
    },
})

add({
    id = "alexandria", label = "Walled compound", class = "clearing",
    manualOnly = true, legacy = true,

    footprint = { w = 61, h = 61, roadAllowance = 0.14 },
    minDay = 14, lifetime = { minHours = 240, maxHours = 720 },

    garrison = { min = 24, max = 28, crew = true },
    stance = "garrison", awareness = 1,

    ring = { min = 85, max = 150 },
    minBuildDistance = 80,

    posts = { { x = -2, y = 3 }, { x = 2, y = 3 }, { x = 3, y = -2 }, { x = -3, y = 2 } },
    squad = { size = { min = 3, max = 5 }, maxLive = 1, maxOffline = 4,
        intervalHours = { min = 3, max = 8 },
        taskWeights = { patrol = 30, scavenge = 30, hunt = 40 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,

    planVersion = 2,

    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound" },

        { op = "generator", offset = { x = 28, y = -3 } },
    },
})

add({
    id = "military_fort", label = "Military fort", class = "clearing",
    manualOnly = true,
    footprint = { w = 47, h = 39, roadAllowance = 0.14 },
    minDay = 21, lifetime = { minHours = 240, maxHours = 600 },
    garrison = { min = 14, max = 16, crew = true },
    stance = "garrison", awareness = 1,
    ring = { min = 85, max = 150 },
    minBuildDistance = 80,
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 2,
        intervalHours = { min = 4, max = 9 },
        taskWeights = { patrol = 45, scavenge = 25, hunt = 30 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 1,
    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound", layout = "military_fort" },
        { op = "dress_litter", kinds = { "paper", "bags" }, heaps = 3 },
    },
})

add({
    id = "survivor_farmstead", label = "Survivor farmstead", class = "clearing",
    manualOnly = true,
    footprint = { w = 41, h = 35, roadAllowance = 0.14 },
    minDay = 7, lifetime = { minHours = 168, maxHours = 480 },
    garrison = { min = 8, max = 10, crew = true },
    stance = "garrison", awareness = 1,
    ring = { min = 85, max = 150 },
    minBuildDistance = 80,
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 1,
        intervalHours = { min = 6, max = 12 },
        taskWeights = { patrol = 20, scavenge = 70, hunt = 10 } },
    hostileToPlayers = "faction",
    radio = false, theftTurnsHostile = true,
    planVersion = 1,
    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound", layout = "survivor_farmstead" },
        { op = "dress_litter", kinds = { "paper", "wood" }, heaps = 3 },
        { op = "items", item = "Base.Plank", count = 2, stack = 3, at = "center" },
    },
})

add({
    id = "trader_market", label = "Trader market yard", class = "clearing",
    manualOnly = true,
    footprint = { w = 51, h = 33, roadAllowance = 0.14 },
    minDay = 10, lifetime = { minHours = 240, maxHours = 600 },
    garrison = { min = 12, max = 14, crew = true },
    stance = "garrison", awareness = 1,
    ring = { min = 85, max = 150 },
    minBuildDistance = 80,
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 1,
        intervalHours = { min = 5, max = 10 },
        taskWeights = { patrol = 40, scavenge = 60, hunt = 0 } },
    hostileToPlayers = "faction",
    radio = false, theftTurnsHostile = true,
    planVersion = 1,
    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound", layout = "trader_market" },
        { op = "dress_litter", kinds = { "bags", "paper", "plastic" }, heaps = 5 },
    },
})

add({
    id = "prison_yard", label = "Prison yard", class = "clearing",
    manualOnly = true,
    footprint = { w = 45, h = 41, roadAllowance = 0.14 },
    minDay = 21, lifetime = { minHours = 240, maxHours = 600 },
    garrison = { min = 14, max = 16, crew = true },
    stance = "garrison", awareness = 1,
    ring = { min = 85, max = 150 },
    minBuildDistance = 80,
    squad = { size = { min = 2, max = 4 }, maxLive = 1, maxOffline = 2,
        intervalHours = { min = 4, max = 9 },
        taskWeights = { patrol = 40, scavenge = 20, hunt = 40 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 1,
    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound", layout = "prison_yard" },
        { op = "dress_litter", kinds = { "paper", "bags", "plastic" }, heaps = 4 },
        { op = "blood", count = 4 },
    },
})

add({
    id = "ranger_camp", label = "Ranger camp", class = "clearing",
    manualOnly = true,
    footprint = { w = 33, h = 27, roadAllowance = 0.14 },
    minDay = 3, lifetime = { minHours = 120, maxHours = 360 },
    garrison = { min = 6, max = 8, crew = true },
    stance = "garrison", awareness = 1,
    ring = { min = 85, max = 150 },
    minBuildDistance = 80,
    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0,
        intervalHours = { min = 6, max = 12 },
        taskWeights = { patrol = 30, scavenge = 60, hunt = 10 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 1,
    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound", layout = "ranger_camp" },
        { op = "dress_litter", kinds = { "wood", "paper" }, heaps = 2 },
        { op = "items", item = "Base.BeerCanEmpty", count = 3, stack = 2, at = "center" },
    },
})

-- planVersion 2 = the scrap fort (lab outpost_scrapfort); started and built sites keep the layout they began with
add(Presets.labVersion({
    id = "raider_stronghold", label = "Raider stronghold", class = "clearing",
    manualOnly = true,
    footprint = { w = 43, h = 37, roadAllowance = 0.14 },
    minDay = 14, lifetime = { minHours = 240, maxHours = 600 },
    garrison = { min = 12, max = 14, crew = true },
    stance = "garrison", awareness = 1,
    ring = { min = 85, max = 150 },
    minBuildDistance = 80,
    squad = { size = { min = 3, max = 4 }, maxLive = 1, maxOffline = 2,
        intervalHours = { min = 3, max = 8 },
        taskWeights = { patrol = 25, scavenge = 30, hunt = 45 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    relayoutUnbuiltOnly = true,
    kit = {
        { op = "site_survey", roadAllowance = 0.14 },
        { op = "site_clearance", margin = 4 },
        { op = "compound", layout = "raider_stronghold", relayout = { id = "raider_scrapfort", from = 2, base = 1 } },
        { op = "dress_litter", kinds = { "bags", "paper", "plastic", "wood" }, heaps = 7 },
        { op = "blood", count = 8 },
        { op = "items", item = "Base.BeerCanEmpty", count = 6, stack = 3, at = "center" },
    },
}, "outpost_scrapfort", 2, 1))

-- one per world, founded only at the spot in MegaFortress.settings or placed by a GM (lab outpost_mega)
add({
    id = "mega_fortress", label = "District fortress", class = "clearing",
    manualOnly = true, fixedSite = true, megaSite = true,
    footprint = { w = 121, h = 107 },
    minDay = 0, lifetime = { minHours = 8760, maxHours = 8761 },
    garrison = { min = 24, max = 32, crew = true },
    stance = "garrison", awareness = 1,
    squad = { size = { min = 4, max = 6 }, maxLive = 2, maxOffline = 2,
        intervalHours = { min = 2, max = 6 },
        taskWeights = { patrol = 40, scavenge = 25, hunt = 35 } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    planVersion = 1,
    buildSliceOps = 600,
    kit = {
        { op = "site_clearance", margin = 2 },
        { op = "compound", layout = "mega_fortress" },
        { op = "dress_litter", kinds = { "bags", "paper", "plastic", "wood" }, heaps = 12 },
        { op = "blood", count = 6 },
        { op = "items", item = "Base.BeerCanEmpty", count = 4, stack = 3, at = "center" },
    },
})

local function checkpointPost(x, y, role, conduct, face)
    return { x = x, y = y, role = role, conduct = conduct, face = face }
end

local function bridgeFace(x)
    return { x = x + 0.5, y = 45.5 }
end

local function checkpointPosts()
    local list = {
        checkpointPost(3, 10, "guard", "gunner", bridgeFace(3)),
        checkpointPost(6, 10, "guard", nil, bridgeFace(6)),
        checkpointPost(9, 10, "guard", nil, bridgeFace(9)),
        checkpointPost(12, 10, "guard", nil, bridgeFace(12)),
        checkpointPost(-12, 7, "guard", nil, { x = -12, y = 45 }),
        checkpointPost(-8, 3, "guard", nil, { x = -8, y = 45 }),
        checkpointPost(17, 6, "guard", nil, { x = 17, y = 45 }),
        checkpointPost(19, -2, "guard", nil, { x = 19, y = 45 }),
        checkpointPost(-4, -8, "patrol", nil, { x = -4, y = 9 }),
        checkpointPost(14, -8, "patrol", nil, { x = 14, y = 9 }),
        checkpointPost(-16, -4, "sniper", "sniper", bridgeFace(3)),
        checkpointPost(20, -10, "sniper", "sniper", bridgeFace(12)),
        checkpointPost(-19, -24, "radio", nil, { x = -17.5, y = -24.5 }),
    }
    list[9].route = { {x=-4,y=-8}, {x=0,y=-8}, {x=0,y=-2}, {x=-4,y=-3} }
    list[10].route = { {x=14,y=-8}, {x=18,y=-8}, {x=18,y=-2}, {x=14,y=-2} }
    for _, spot in ipairs({ { -5, 1 }, { -3, 3 }, { -5, 5 }, { -7, 4 }, { -7, 3 } }) do
        list[#list + 1] = checkpointPost(spot[1], spot[2], "sit", nil, { x = -4.5, y = 3.5 })
    end
    return list
end

add({
    id = "bridge_checkpoint", label = "Cordon bridge checkpoint", class = "clearing",
    postsVersion = 1,
    manualOnly = true,

    fixedSite = true,

    planVersion = 93,
    footprint = { w = 63, h = 65 },

    blueprint = {
        id = "westpoint_checkpoint_new",
        entrance = { x = 8, y = 11, side = "S" },
        loot = {
            { x = -17, y = 4, store = "munitions", draws = 5 },
            { x = -16, y = 4, store = "munitions", draws = 4 },
            { x = -20, y = 5, store = "medicine", draws = 3 },
            { x = -5, y = -13, store = "rations", draws = 4 },
        },
    },

    tripLine = { x1 = -17, x2 = -8, y1 = 13, y2 = 69 },

    minDay = 0, lifetime = { minHours = 72, maxHours = 73 },

    holdPosts = false,

    zombieFreeRadius = 60,

    garrison = { min = 18, max = 18, crew = true },

    factionId = "alife_cordon",
    crewProfiles = {
        gunner = { "cordon_gunner" },
        sniper = { "cordon_marksman" },
        radio = { "cordon_sergeant" },
        -- Taken in turn. Two of every eight are the detachment's women.
        default = { "cordon_rifleman", "cordon_rifleman_pack", "cordon_rifleman", "cordon_medic",
            "cordon_rifleman", "cordon_rifleman_pack", "cordon_rifleman", "cordon_driver" },
    },

    stance = "garrison", awareness = 1,

    posts = checkpointPosts(),

    careful = { warnRadius = 60, closeRadius = 38, contactRadius = 24, contactHoldMs = 4000 },

    scripted = {
        id = "bridge_cordon",
        postsVersion = 1,

        warnRadius = 60, closeRadius = 38, contactRadius = 24, contactHoldMs = 4000,

        holdPost = false, noClimb = true,

        fireHoldMs = 4000, volley = true,
    },

    intro = { kind = "gunfire", radius = 160, offset = { x = 9, y = 81 } },

    announcer = { sounds = { "PALAnnouncerCheckpoint" }, everySeconds = 300, jitterSeconds = 20,
        radius = 90, near = 20 },

    squad = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0,
        intervalHours = { min = 1, max = 2 },
        taskWeights = { patrol = 100 },
        route = { { x = -3, y = -9 }, { x = 17, y = -9 }, { x = 17, y = 7 }, { x = 1, y = 7 } } },
    hostileToPlayers = "faction",
    radio = true, theftTurnsHostile = true,
    kit = {

        { op = "blueprint", id = "westpoint_checkpoint_new" },

        { op = "blood", count = 6 },
    },
})
Presets.squads = {
    brigand = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 1, intervalHours = { min = 4, max = 9 },
        taskWeights = { patrol = 30, scavenge = 40, hunt = 30 } },
    military = { size = { min = 2, max = 4 }, maxLive = 1, maxOffline = 0, intervalHours = { min = 3, max = 8 },
        taskWeights = { patrol = 60, scavenge = 20, hunt = 20 } },
    law = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0, intervalHours = { min = 3, max = 8 },
        taskWeights = { patrol = 65, scavenge = 25, hunt = 10 } },
    settler = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0, intervalHours = { min = 6, max = 12 },
        taskWeights = { patrol = 20, scavenge = 70, hunt = 10 } },
    trader = { size = { min = 2, max = 2 }, maxLive = 1, maxOffline = 0, intervalHours = { min = 6, max = 12 },
        taskWeights = { patrol = 30, scavenge = 60, hunt = 10 } },
    scavenger = { size = { min = 2, max = 3 }, maxLive = 1, maxOffline = 0, intervalHours = { min = 5, max = 10 },
        taskWeights = { patrol = 15, scavenge = 75, hunt = 10 } },
}

function Presets.footprintFor(templates, baseId, road)
    return setmetatable({ roadAllowance = road }, { __index = function(_, key)
        if key == "w" or key == "h" then
            local w, h = templates.footprintOf(baseId)
            return key == "w" and w or h
        end
        return nil
    end })
end

function Presets.addTemplates()
    local templates = ProjectALife.OutpostTemplates
    if templates == nil then return end
    for _, baseId in ipairs(templates.order) do
        if Presets.byId[baseId] == nil then
            local def = templates.def(baseId)
            local near = type(def.siting) == "table" and def.siting.road == "near"
            add({
                id = baseId, label = def.label, class = "clearing", template = true, family = def.family,
                size = def.size, weight = def.weight, seatsAs = def.seats, siting = def.siting,
                gen = def.gen or 1, succeeds = def.succeeds,
                footprint = Presets.footprintFor(templates, baseId, near and 0.35 or 0.2),
                minDay = def.minDay, lifetime = def.lifetime,
                garrison = { min = def.garrison.min, max = def.garrison.max, crew = true },
                stance = "garrison", awareness = 1,
                squad = Presets.squads[def.family],
                hostileToPlayers = "faction", radio = def.radio == true, theftTurnsHostile = true,
                planVersion = 1,
                kit = {
                    { op = "site_survey", roadAllowance = near and 0.35 or 0.2 },
                    { op = "site_clearance" },
                    { op = "template", id = baseId },
                    { op = "blood", count = 3 },
                },
            })
        end
    end
end

-- kits kept out of natural rolls, and weight factors for the ones kept
Presets.kitCull = {
    refused = { trader_market_m = true, brigand_ambush_m = true },
    weight = { trader_market_s = 0.3, brigand_ambush_s = 0.3 },
}

function Presets.kitCullOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("outpost_kit_cull") == true
end

function Presets.kitWeight(preset)
    if not Presets.kitCullOn() then return 1 end
    return tonumber(Presets.kitCull.weight[preset.id]) or 1
end

-- small types that no longer found naturally; definitions stay for saves and admin builds
Presets.retired = {
    holdout_house = true, brigand_ambush_s = true, trader_market_s = true, brigand_chain_s = true,
    brigand_tarp_s = true, scavenger_yard_s = true, police_roadblock_s = true, settler_homestead_s = true,
}
Presets.retiredPrefix = { "trader_stop_" }

function Presets.retiredOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("outpost_retire_small") == true
end

function Presets.retiredId(id)
    if type(id) ~= "string" then return false end
    if Presets.retired[id] == true then return true end
    for _, prefix in ipairs(Presets.retiredPrefix) do
        if string.sub(id, 1, #prefix) == prefix then return true end
    end
    return false
end

function Presets.retiredNow(preset)
    return type(preset) == "table" and Presets.retiredOn() and Presets.retiredId(preset.id)
end

function Presets.rotationOk(preset)
    if Presets.retiredNow(preset) then return false end
    if type(preset) ~= "table" or preset.template ~= true then return true end
    if Presets.kitCullOn() and Presets.kitCull.refused[preset.id] == true then return false end
    local templates = ProjectALife.OutpostTemplates
    local def = templates ~= nil and templates.def(preset.id) or nil
    if def == nil then return true end
    return templates.inRotation(def)
end

function Presets.alias(id)
    local legacy = ProjectALife.LegacyIds
    if legacy == nil then return id end
    return legacy.map(id)
end

function Presets.get(id)
    return Presets.byId[Presets.alias(tostring(id or ""))]
end

local KNOWN_OPS = {
    mark_entrances = true, barricade_windows = true, barricade_doors = true,
    entry_barrier = true, yard_barrier = true, fortified_perimeter = true,
    campfire = true, tent = true, object = true, container = true,
    dress_litter = true, radio = true, site_survey = true, site_clearance = true,

    blood = true, items = true, light = true, generator = true,

    guard_tower = true,

    path = true, pen = true,

    compound = true,

    checkpoint = true,

    blueprint = true,

    template = true,
}

Presets.addTemplates()

function Presets.validate()
    local problems = {}
    for _, preset in ipairs(Presets.list) do
        local function fail(what) problems[#problems + 1] = preset.id .. ": " .. what end
        if type(preset.kit) ~= "table" or #preset.kit == 0 then fail("no kit") end
        if preset.class ~= "building" and preset.class ~= "clearing" then fail("bad class") end
        if type(preset.lifetime) ~= "table" or preset.lifetime.minHours >= preset.lifetime.maxHours then fail("bad lifetime") end
        if type(preset.garrison) ~= "table" or preset.garrison.min > preset.garrison.max then fail("bad garrison") end
        if preset.class == "building" and (preset.minArea == nil or preset.maxArea == nil or preset.minArea >= preset.maxArea) then fail("bad area") end
        local entrances = 0
        for _, op in ipairs(preset.kit or {}) do
            if not KNOWN_OPS[op.op] then fail("unknown op " .. tostring(op.op)) end
            if op.op == "mark_entrances" then entrances = entrances + 1 end
            if op.op == "container" and Presets.Stores[op.loot] == nil then fail("unknown store " .. tostring(op.loot)) end
            if op.op == "container" and type(op.draws) ~= "number" then fail("container without draws") end
            if (op.op == "object" or op.op == "container" or op.op == "radio"
                    or op.op == "light") and type(op.sprite) ~= "string"
                    and not (op.op == "object" and type(op.pieces) == "table" and #op.pieces > 0) then
                fail("op without sprite " .. tostring(op.op))
            end
            if op.op == "items" and type(op.item) ~= "string" then fail("items op without an item") end
            if op.op == "blueprint" and type(op.id) ~= "string" then fail("blueprint op without an id") end
            if op.op == "entry_barrier" and (type(op.pieces) ~= "table"
                    or type(op.pieces.alongX) ~= "string" or type(op.run) ~= "number") then
                fail("entry barrier without pieces or run")
            end
            if op.op == "yard_barrier" and (type(op.sprite) ~= "string" or type(op.span) ~= "number"
                    or type(op.standoff) ~= "number") then
                fail("yard barrier without sprite, span or standoff")
            end
            if op.op == "dress_litter" then
                if type(op.heaps) ~= "number" or op.heaps < 1 or type(op.kinds) ~= "table" or #op.kinds == 0 then
                    fail("litter without heaps or kinds")
                end
                for _, kind in ipairs(op.kinds or {}) do
                    if type(Presets.Dressing.litter[kind]) ~= "table" then fail("unknown litter " .. tostring(kind)) end
                end
            end

            if op.op == "fortified_perimeter" and op.family ~= "palisade" and op.family ~= "wood" then
                fail("perimeter without a map wall family")
            end

            if op.op == "path" and (type(op.points) ~= "table" or #op.points < 2) then
                fail("path op needs at least two points")
            end
            if op.op == "path" then
                for _, point in ipairs(op.points or {}) do
                    if type(point) ~= "table" or type(point.x) ~= "number"
                            or type(point.y) ~= "number" then
                        fail("path point without coordinates")
                    end
                end
            end

            if op.op == "line" then
                local from, to = op.from, op.to
                if type(from) ~= "table" or type(to) ~= "table"
                        or type(from.x) ~= "number" or type(from.y) ~= "number"
                        or type(to.x) ~= "number" or type(to.y) ~= "number" then
                    fail("line op without from/to")
                elseif from.x ~= to.x and from.y ~= to.y then
                    fail("line op is diagonal")
                end
            end
            if op.op == "pen" then
                if type(op.animals) ~= "table" or #op.animals == 0 then
                    fail("pen op without animals")
                else
                    for _, animal in ipairs(op.animals) do
                        if type(animal) ~= "string" or animal == "" then
                            fail("pen animal without a type")
                        end
                    end
                end
            end
        end
        if preset.class == "building" and entrances ~= 1 then fail("a building preset needs exactly one mark_entrances") end
        if preset.radio == true then

            local hasRadio = false
            for _, op in ipairs(preset.kit) do
                if op.op == "radio" then hasRadio = true end

                if op.op == "compound" or op.op == "blueprint" or op.op == "template" then hasRadio = true end
            end
            if not hasRadio then fail("radio preset with nothing to broadcast from") end
        end
    end
    for name, rows in pairs(Presets.Stores) do
        for _, row in ipairs(rows) do
            if type(row[1]) ~= "string" or type(row[2]) ~= "number" or row[2] <= 0 or type(row[3]) ~= "number" then
                problems[#problems + 1] = "store " .. name .. ": bad row"
            end
        end
    end
    return #problems == 0, problems
end

return Presets
