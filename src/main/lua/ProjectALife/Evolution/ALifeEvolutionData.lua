ProjectALife = ProjectALife or {}

if ProjectALife.EvolutionData ~= nil then return ProjectALife.EvolutionData end

local Data = {}
ProjectALife.EvolutionData = Data

Data.version = 1
Data.maxStage = 5
Data.stagePoints = { 3, 6, 10, 16, 24 }
Data.wearChance = { 0.35, 0.55, 0.70, 0.80, 0.90 }
Data.dirtMax = { 0.10, 0.18, 0.28, 0.38, 0.48 }
Data.findChance = 0.70
Data.boxChance = 0.08
Data.boxMultiplier = 3
Data.rollsPerDay = { 1, 1, 2, 2, 2, 2 }
Data.scavengeRolls = 1
Data.catchupDays = 8
Data.eventBonus = { win = 0.5, scavenge = 0.25 }
Data.bonusCap = 6
Data.restockHours = 12
Data.restockShare = 0.35
Data.lossKeep = 0.7
Data.fightRounds = { 3, 6 }
Data.powerFloor = 0.7
Data.lowStashPerMember = 4
Data.liveGapMs = 4000
Data.liveBudgetMs = 600
Data.maxEntries = 6

Data.caps = { cloth = 10, perGroup = 2, guns = 3, tools = 2, med = 6, food = 6 }

Data.categories = {
    { "cloth", 34 }, { "ammo", 18 }, { "med", 12 }, { "food", 12 }, { "gun", 8 }, { "tool", 6 },
}
Data.gunStageScale = { [0] = 0, 0.5, 0.8, 1, 1, 1 }
Data.eventBias = {
    scavenge = { cloth = 1.4, med = 1.6, food = 2.0, ammo = 0.6, gun = 0.4, tool = 1.2 },
    win = { cloth = 0.8, med = 0.6, food = 0.5, ammo = 2.4, gun = 2.0, tool = 0.6 },
}
Data.eventChance = { scavenge = 0.8, win = 0.75 }

Data.calibres = {
    ["9mm"] = { ammo = "base:bullets_9mm", loose = "Base.Bullets9mm", box = "Base.Bullets9mmBox", pickup = { 8, 24 }, cap = 180, want = 30 },
    ["38"] = { ammo = "base:bullets_38", loose = "Base.Bullets38", box = "Base.Bullets38Box", pickup = { 6, 18 }, cap = 120, want = 18 },
    ["357"] = { ammo = "base:bullets_357", loose = "Base.Bullets357", box = "Base.Bullets357Box", pickup = { 6, 14 }, cap = 100, want = 18 },
    ["44"] = { ammo = "base:bullets_44", loose = "Base.Bullets44", box = "Base.Bullets44Box", pickup = { 6, 12 }, cap = 80, want = 16 },
    ["45"] = { ammo = "base:bullets_45", loose = "Base.Bullets45", box = "Base.Bullets45Box", pickup = { 7, 21 }, cap = 100, want = 21 },
    ["shotgun"] = { ammo = "base:shotgun_shells", loose = "Base.ShotgunShells", box = "Base.ShotgunShellsBox", pickup = { 4, 12 }, cap = 60, want = 12 },
    ["308"] = { ammo = "base:bullets_308", loose = "Base.308Bullets", box = "Base.308Box", pickup = { 5, 15 }, cap = 80, want = 15 },
    ["556"] = { ammo = "base:bullets_556", loose = "Base.556Bullets", box = "Base.556Box", pickup = { 10, 30 }, cap = 150, want = 30 },
}

Data.guns = {
    ["Base.Revolver_Short"] = { cal = "38", tier = 1, slot = "secondary" },
    ["Base.Pistol"] = { cal = "9mm", tier = 2, slot = "secondary" },
    ["Base.Pistol2"] = { cal = "45", tier = 2, slot = "secondary" },
    ["Base.Revolver"] = { cal = "357", tier = 2, slot = "secondary" },
    ["Base.Pistol3"] = { cal = "44", tier = 3, slot = "secondary" },
    ["Base.ShotgunSawnoff"] = { cal = "shotgun", tier = 2, slot = "primary" },
    ["Base.DoubleBarrelShotgun"] = { cal = "shotgun", tier = 2, slot = "primary" },
    ["Base.VarmintRifle"] = { cal = "556", tier = 2, slot = "primary" },
    ["Base.Shotgun"] = { cal = "shotgun", tier = 3, slot = "primary" },
    ["Base.HuntingRifle"] = { cal = "308", tier = 3, slot = "primary" },
    ["Base.AssaultRifle2"] = { cal = "308", tier = 4, slot = "primary" },
    ["Base.AssaultRifle"] = { cal = "556", tier = 4, slot = "primary" },
}

Data.melee = {
    ["Base.BaseballBat"] = 2, ["Base.Hammer"] = 2, ["Base.Wrench"] = 2, ["Base.TireIron"] = 2, ["Base.Shovel"] = 2,
    ["Base.Crowbar"] = 3, ["Base.PipeWrench"] = 3, ["Base.Machete"] = 4, ["Base.Axe"] = 4, ["Base.GardenHoe"] = 2,
}
Data.bareMelee = { ["Base.BareHands"] = true, ["none"] = true, [""] = true }

Data.supplies = {
    med = { "Base.Bandage", "Base.Disinfectant", "Base.Pills" },
    food = { "Base.TinnedBeans", "Base.CannedCorn", "Base.Cereal", "Base.Chocolate", "Base.PeanutButter" },
}
Data.extraCap = { med = 3, food = 2 }

Data.signatureFallbackSlots = { "Top", "Tshirt", "FullSuit", "Jacket", "Hat", "Pants" }
Data.unkeptSlots = { Shoes = true, Eyes = true, Hands = true, Belt = true, Holster = true }

local function one(slot, item, weight, stage)
    return { group = slot, parts = { { slot, item } }, w = weight, s = stage }
end

local function pair(group, a, b, weight, stage)
    return { group = group, parts = { a, b }, w = weight, s = stage }
end

local ARMOUR_KNEES = pair("Knees", { "LeftKnee", "Base.Kneepad_Left_Workman" }, { "RightKnee", "Base.Kneepad_Right_Workman" }, 2, 3)
local ARMOUR_ARMS = pair("Forearms", { "LeftForearm", "Base.Vambrace_Leather_Left" }, { "RightForearm", "Base.Vambrace_Leather_Right" }, 2, 4)

Data.archetypes = {
    medical = {
        label = "medical",
        signature = { "scrubs", "nurse", "doctor", "hospital", "surgeon", "labcoat" },
        signatureSlots = { "Top", "Tshirt", "FullSuit", "Pants" },
        bias = { med = 2.0, cloth = 1.0, food = 1.0, gun = 0.4, ammo = 0.5, tool = 0.6 },
        cloth = {
            one("Sweater", "Base.HoodieDOWN_WhiteTINT", 3, 1),
            one("Sweater", "Base.Jumper_RoundNeck", 3, 1),
            one("Sweater", "Base.Jumper_VNeck", 2, 1),
            one("Shoes", "Base.Shoes_WorkBoots", 3, 1),
            one("Shoes", "Base.Shoes_HikingBoots", 2, 2),
            one("Shoes", "Base.Shoes_BlackBoots", 2, 2),
            one("Jacket", "Base.Jacket_Black", 2, 2),
            one("Jacket", "Base.Jacket_NavyBlue", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Hat", "Base.Hat_BaseballCap", 2, 1),
            one("Hat", "Base.Hat_Beany", 2, 2),
            one("Hands", "Base.Gloves_LeatherGloves", 1, 3),
            one("Scarf", "Base.Scarf_White", 1, 2),
            one("Vest", "Base.Vest_HighViz", 1, 3),
            one("Pants", "Base.Trousers_Denim", 1, 4),
        },
        guns = { { "Base.Revolver_Short", 3, 2 }, { "Base.Pistol", 2, 3 } },
        tools = { "Base.Crowbar", "Base.Wrench" },
    },
    police = {
        label = "police",
        signature = { "police", "sheriff", "deputy", "ranger" },
        signatureSlots = { "Hat", "Jacket", "Top", "Tshirt" },
        bias = { med = 0.8, cloth = 1.0, food = 0.8, gun = 1.3, ammo = 1.5, tool = 0.5 },
        cloth = {
            one("Top", "Base.Shirt_Denim", 3, 1),
            one("Top", "Base.Shirt_Lumberjack", 3, 1),
            one("Sweater", "Base.Jumper_RoundNeck", 2, 1),
            one("Sweater", "Base.HoodieDOWN_WhiteTINT", 2, 2),
            one("Jacket", "Base.Jacket_LeatherBrown", 2, 2),
            one("Jacket", "Base.Jacket_Black", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Vest", "Base.Vest_BulletCivilian", 2, 3),
            one("Vest", "Base.Vest_Hunting_Grey", 1, 2),
            one("Pants", "Base.Trousers_Denim", 2, 3),
            one("Pants", "Base.Trousers_Black", 2, 3),
            one("Shoes", "Base.Shoes_WorkBoots", 2, 1),
            one("Shoes", "Base.Shoes_HikingBoots", 2, 2),
            one("Hands", "Base.Gloves_LeatherGlovesBlack", 1, 2),
            one("Scarf", "Base.Scarf_StripeBlackWhite", 1, 3),
        },
        guns = { { "Base.DoubleBarrelShotgun", 3, 2 }, { "Base.Shotgun", 3, 3 }, { "Base.Revolver", 2, 2 }, { "Base.Pistol2", 1, 3 } },
        tools = { "Base.Crowbar", "Base.TireIron" },
    },
    army = {
        label = "army",
        signature = { "army", "camo", "olivedrab", "military", "swat", "milius" },
        signatureSlots = { "Hat", "Jacket", "Top", "Tshirt" },
        bias = { med = 1.0, cloth = 0.8, food = 1.0, gun = 1.0, ammo = 1.8, tool = 0.6 },
        cloth = {
            one("Sweater", "Base.Jumper_RoundNeck", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Jacket", "Base.Jacket_Black", 1, 3),
            one("Hat", "Base.Hat_Beany", 2, 2),
            one("Hat", "Base.Hat_BaseballCap", 1, 2),
            one("Scarf", "Base.Scarf_StripeBlackWhite", 1, 3),
            one("Hands", "Base.Gloves_LeatherGlovesBlack", 2, 2),
            one("Pants", "Base.Trousers_Denim", 1, 5),
        },
        guns = { { "Base.Pistol", 2, 1 }, { "Base.Shotgun", 2, 2 }, { "Base.HuntingRifle", 2, 3 }, { "Base.AssaultRifle2", 1, 5 } },
        tools = { "Base.Crowbar", "Base.Axe" },
    },
    raiders = {
        label = "raiders",
        signature = { "bandana", "balaclava", "punk", "biker", "mask", "tarp", "hide", "leather" },
        signatureSlots = { "Mask", "Hat", "Jacket", "Vest", "Top" },
        bias = { med = 0.7, cloth = 1.0, food = 1.0, gun = 1.8, ammo = 1.6, tool = 1.0 },
        cloth = {
            one("Vest", "Base.Vest_BulletCivilian", 2, 3),
            one("Vest", "Base.Vest_Leather_Biker", 2, 2),
            one("Vest", "Base.Vest_HighViz", 1, 2),
            one("Jacket", "Base.Jacket_LeatherBrown", 2, 2),
            one("Jacket", "Base.Jacket_Black", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Hat", "Base.Hat_Beany", 2, 1),
            one("Hat", "Base.Hat_BaseballCap", 2, 1),
            one("Hat", "Base.Hat_HardHat", 1, 3),
            one("Hands", "Base.Gloves_LeatherGlovesBlack", 2, 2),
            one("Shoes", "Base.Shoes_ArmyBoots", 2, 2),
            one("Shoes", "Base.Shoes_BlackBoots", 2, 1),
            one("Pants", "Base.Trousers_Denim", 1, 2),
            ARMOUR_KNEES,
            ARMOUR_ARMS,
            pair("Plating", { "Cuirass", "Base.Cuirass_Tire" }, { "Gorget", "Base.Gorget_Denim" }, 1, 4),
        },
        guns = { { "Base.ShotgunSawnoff", 3, 1 }, { "Base.Pistol2", 3, 2 }, { "Base.Shotgun", 2, 3 }, { "Base.HuntingRifle", 2, 4 }, { "Base.AssaultRifle2", 1, 5 } },
        tools = { "Base.Machete", "Base.Axe", "Base.Crowbar" },
    },
    settlers = {
        label = "settlers",
        signature = {},
        signatureSlots = { "Top", "Tshirt", "Jacket", "Pants" },
        bias = { med = 1.0, cloth = 1.2, food = 1.4, gun = 0.8, ammo = 0.9, tool = 1.2 },
        cloth = {
            one("Top", "Base.Shirt_Lumberjack", 3, 1),
            one("Top", "Base.Shirt_Denim", 3, 1),
            one("Pants", "Base.Dungarees", 2, 1),
            one("Pants", "Base.Trousers_Denim", 3, 1),
            one("Shoes", "Base.Shoes_WorkBoots", 3, 1),
            one("Shoes", "Base.Shoes_Wellies", 2, 1),
            one("Hat", "Base.Hat_StrawHat", 2, 1),
            one("Hat", "Base.Hat_BaseballCap", 1, 1),
            one("Hands", "Base.Gloves_LeatherGlovesBrown", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Jacket", "Base.Jacket_SheepSkin", 1, 4),
            one("Sweater", "Base.Jumper_RoundNeck", 1, 2),
        },
        guns = { { "Base.VarmintRifle", 2, 2 }, { "Base.DoubleBarrelShotgun", 2, 2 }, { "Base.Revolver_Short", 2, 1 }, { "Base.HuntingRifle", 1, 4 } },
        tools = { "Base.Axe", "Base.Shovel", "Base.GardenHoe", "Base.Hammer" },
    },
    scavengers = {
        label = "scavengers",
        signature = { "hardhat", "highviz", "dungarees", "boilersuit" },
        signatureSlots = { "Hat", "Vest", "Pants", "Top" },
        bias = { med = 0.9, cloth = 1.1, food = 1.2, gun = 1.0, ammo = 1.0, tool = 1.6 },
        cloth = {
            one("Hat", "Base.Hat_HardHat", 2, 1),
            one("Hat", "Base.Hat_Bandana", 2, 1),
            one("Vest", "Base.Vest_HighViz", 2, 1),
            one("Vest", "Base.Vest_Trucker", 1, 2),
            one("Top", "Base.Shirt_Lumberjack", 2, 1),
            one("Pants", "Base.Dungarees", 2, 1),
            one("Pants", "Base.Trousers_Denim", 2, 1),
            one("Shoes", "Base.Shoes_WorkBoots", 3, 1),
            one("Shoes", "Base.Shoes_ArmyBoots", 1, 3),
            one("Hands", "Base.Gloves_LeatherGlovesBrown", 2, 1),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            ARMOUR_KNEES,
        },
        guns = { { "Base.Revolver_Short", 2, 1 }, { "Base.Pistol", 2, 2 }, { "Base.Shotgun", 1, 3 } },
        tools = { "Base.Crowbar", "Base.PipeWrench", "Base.Hammer", "Base.TireIron" },
    },
    traders = {
        label = "traders",
        signature = { "trucker", "caravan", "freight" },
        signatureSlots = { "Vest", "Hat", "Jacket", "Top" },
        bias = { med = 1.0, cloth = 1.1, food = 1.3, gun = 0.9, ammo = 1.2, tool = 0.8 },
        cloth = {
            one("Jacket", "Base.Jacket_LeatherBrown", 2, 1),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Vest", "Base.Vest_Trucker", 2, 2),
            one("Shoes", "Base.Shoes_HikingBoots", 3, 1),
            one("Shoes", "Base.Shoes_WorkBoots", 2, 1),
            one("Hat", "Base.Hat_BaseballCap", 2, 1),
            one("Hat", "Base.Hat_WoolyHat", 1, 3),
            one("Scarf", "Base.Scarf_StripeBlackWhite", 1, 2),
            one("Hands", "Base.Gloves_LeatherGloves", 2, 2),
            one("Pants", "Base.Trousers_Denim", 2, 1),
        },
        guns = { { "Base.Revolver_Short", 2, 1 }, { "Base.Pistol", 2, 2 }, { "Base.Shotgun", 1, 3 } },
        tools = { "Base.Crowbar", "Base.Hammer" },
    },
    firefighters = {
        label = "firefighters",
        signature = { "fireman", "firedept", "fire" },
        signatureSlots = { "Hat", "Jacket", "Pants", "Top" },
        bias = { med = 1.4, cloth = 1.0, food = 1.0, gun = 0.4, ammo = 0.5, tool = 1.4 },
        cloth = {
            one("Top", "Base.Shirt_Denim", 2, 1),
            one("Sweater", "Base.Jumper_RoundNeck", 2, 1),
            one("Shoes", "Base.Shoes_WorkBoots", 3, 1),
            one("Hands", "Base.Gloves_LeatherGlovesBlack", 2, 1),
            one("Vest", "Base.Vest_HighViz", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Hat", "Base.Hat_HardHat", 1, 2),
            one("Pants", "Base.Trousers_Denim", 1, 4),
        },
        guns = { { "Base.Revolver_Short", 2, 2 }, { "Base.Pistol", 1, 4 } },
        tools = { "Base.Crowbar", "Base.PipeWrench", "Base.Axe" },
    },
    generic = {
        label = "generic",
        signature = {},
        signatureSlots = { "Top", "Tshirt", "Jacket", "Hat", "Pants" },
        bias = { med = 1.0, cloth = 1.0, food = 1.0, gun = 1.0, ammo = 1.0, tool = 1.0 },
        cloth = {
            one("Sweater", "Base.Jumper_RoundNeck", 2, 1),
            one("Sweater", "Base.HoodieDOWN_WhiteTINT", 2, 1),
            one("Jacket", "Base.Jacket_Black", 2, 2),
            one("Jacket", "Base.Jacket_PaddedDOWN", 2, 3),
            one("Shoes", "Base.Shoes_WorkBoots", 3, 1),
            one("Shoes", "Base.Shoes_HikingBoots", 2, 2),
            one("Pants", "Base.Trousers_Denim", 2, 2),
            one("Hat", "Base.Hat_Beany", 2, 1),
            one("Hat", "Base.Hat_BaseballCap", 2, 1),
            one("Hands", "Base.Gloves_LeatherGloves", 1, 2),
            one("Scarf", "Base.Scarf_White", 1, 3),
        },
        guns = { { "Base.Revolver_Short", 3, 2 }, { "Base.Pistol", 2, 3 }, { "Base.Shotgun", 1, 4 }, { "Base.VarmintRifle", 1, 4 } },
        tools = { "Base.Crowbar", "Base.Hammer", "Base.Axe" },
    },
}

Data.factionArchetype = {
    alife_police = "police", alife_sheriff = "police", alife_fire = "firefighters", alife_vfd = "firefighters",
    alife_guard = "army", alife_cordon = "army", alife_kettle = "scavengers", alife_riverside = "settlers",
    alife_lone_nurse = "medical", alife_county_ems = "medical", alife_hospital = "medical",
}

Data.factionWords = {
    { "nurse", "medical" }, { "hospital", "medical" }, { "clinic", "medical" }, { "ems", "medical" },
    { "medic", "medical" }, { "medical", "medical" }, { "pharmacy", "medical" }, { "paramedics", "medical" },
    { "infirmary", "medical" }, { "ward", "medical" }, { "cross", "medical" },
    { "vfd", "firefighters" }, { "fire", "firefighters" }, { "responders", "firefighters" },
    { "police", "police" }, { "sheriff", "police" }, { "pd", "police" }, { "ksp", "police" }, { "trooper", "police" },
    { "deputies", "police" }, { "law", "police" }, { "corrections", "police" }, { "courthouse", "police" },
    { "guard", "army" }, { "army", "army" }, { "detachment", "army" }, { "cordon", "army" }, { "brigade", "army" },
    { "caravan", "traders" }, { "freight", "traders" }, { "trucker", "traders" }, { "ferry", "traders" },
    { "ferrymen", "traders" }, { "transport", "traders" },
    { "collectors", "scavengers" }, { "pickers", "scavengers" }, { "scrapyard", "scavengers" }, { "salvage", "scavengers" },
    { "workers", "scavengers" }, { "crew", "scavengers" },
    { "raiders", "raiders" }, { "reavers", "raiders" }, { "outlaws", "raiders" }, { "predators", "raiders" },
    { "gang", "raiders" }, { "mc", "raiders" }, { "bloods", "raiders" }, { "crips", "raiders" }, { "militia", "raiders" },
}

Data.blocArchetype = {
    law = "police", military = "army", elite = "army", crime = "raiders", raider = "raiders", gang = "raiders",
    club = "raiders", prison = "raiders", family = "settlers", civilian = "settlers", worker = "scavengers",
    rescue = "medical", federation = "settlers",
}

Data.rowIndex = {}
Data.rowsByArch = {}
Data.archetypeOrder = {}

local function rowId(row)
    return row.group .. ":" .. row.parts[1][2]
end

function Data.build()
    Data.rowIndex, Data.rowsByArch, Data.archetypeOrder = {}, {}, {}
    for key, arch in pairs(Data.archetypes) do
        Data.archetypeOrder[#Data.archetypeOrder + 1] = key
        local rows = {}
        for index = 1, #arch.cloth do
            local row = arch.cloth[index]
            row.id = rowId(row)
            Data.rowIndex[row.id] = row
            rows[#rows + 1] = row
        end
        Data.rowsByArch[key] = rows
    end
    table.sort(Data.archetypeOrder)
    return Data
end

function Data.at(list, stage)
    local index = math.max(1, math.min(#list, math.floor(tonumber(stage) or 0) + 1))
    return list[index]
end

function Data.itemIds()
    local seen, list = {}, {}
    local function add(id)
        if type(id) == "string" and id ~= "" and seen[id] == nil then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    for _, arch in pairs(Data.archetypes) do
        for _, row in ipairs(arch.cloth) do
            for _, part in ipairs(row.parts) do add(part[2]) end
        end
        for _, gun in ipairs(arch.guns) do add(gun[1]) end
        for _, tool in ipairs(arch.tools) do add(tool) end
    end
    for id in pairs(Data.guns) do add(id) end
    for id in pairs(Data.melee) do add(id) end
    for _, kind in ipairs({ "med", "food" }) do
        for _, id in ipairs(Data.supplies[kind]) do add(id) end
    end
    for _, cal in pairs(Data.calibres) do
        add(cal.loose)
        add(cal.box)
    end
    table.sort(list)
    return list
end

Data.build()

return Data
