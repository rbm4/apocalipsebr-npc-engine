ProjectALife = ProjectALife or {}

local Data = {}
ProjectALife.GunLootData = Data

Data.tierDays = { 0, 15, 61, 181 }

Data.groupOfBloc = {
    law = "law", military = "military", elite = "military",
    family = "civil", civilian = "civil", worker = "civil", rescue = "civil",
    crime = "armed", raider = "armed", gang = "armed", club = "armed", prison = "armed", federation = "armed",
}

Data.skipFactions = {
    alife_fire = true, alife_county_ems = true, alife_hospital = true, alife_red_cross = true,
    alife_church_volunteers = true,
}
Data.skipRoles = { civic = true }

Data.target = { 40, 55, 80, 90 }
Data.topUp = { 5, 5, 35, 72 }
Data.mags = 2

Data.guns = {
    [1] = {
        civil = {
            ["Base.Revolver_Short"] = 30, ["Base.VarmintRifle"] = 24, ["Base.DoubleBarrelShotgun"] = 16,
            ["Base.Shotgun"] = 12, ["Base.Pistol"] = 10, ["Base.HuntingRifle"] = 8,
        },
        armed = {
            ["Base.Revolver_Short"] = 20, ["Base.Pistol2"] = 16, ["Base.ShotgunSawnoff"] = 16, ["Base.Shotgun"] = 14,
            ["Base.Pistol"] = 12, ["Base.Revolver"] = 10, ["Base.HuntingRifle"] = 8, ["Base.Pistol3"] = 4,
        },
        law = { ["Base.Pistol"] = 50, ["Base.Shotgun"] = 28, ["Base.Revolver"] = 16, ["Base.HuntingRifle"] = 6 },
        military = {
            ["Base.Pistol"] = 38, ["Base.Shotgun"] = 24, ["Base.AssaultRifle2"] = 20, ["Base.HuntingRifle"] = 10,
            ["Base.AssaultRifle"] = 8,
        },
    },
    [2] = {
        civil = {
            ["Base.Revolver_Short"] = 16, ["Base.Pistol"] = 14, ["Base.VarmintRifle"] = 14, ["Base.DoubleBarrelShotgun"] = 12,
            ["Base.Shotgun"] = 16, ["Base.HuntingRifle"] = 16, ["Base.Revolver"] = 10, ["Base.Pistol2"] = 6, ["Base.L94_Rifle"] = 4,
        },
        armed = {
            ["Base.Shotgun"] = 18, ["Base.Pistol"] = 12, ["Base.Pistol2"] = 12, ["Base.Revolver"] = 10, ["Base.HuntingRifle"] = 12,
            ["Base.VarmintRifle"] = 6, ["Base.DoubleBarrelShotgun"] = 6, ["Base.Pistol3"] = 5, ["Base.AssaultRifle2"] = 6,
            ["Base.JS5_SMG"] = 10, ["Base.AssaultRifle"] = 5, ["Base.ShotgunSawnoff"] = 6,
        },
        law = {
            ["Base.Pistol"] = 34, ["Base.Shotgun"] = 22, ["Base.Revolver"] = 12, ["Base.HuntingRifle"] = 10,
            ["Base.AssaultRifle2"] = 10, ["Base.JS5_SMG"] = 10, ["Base.AssaultRifle"] = 6,
        },
        military = {
            ["Base.AssaultRifle2"] = 28, ["Base.Pistol"] = 20, ["Base.Shotgun"] = 14, ["Base.AssaultRifle"] = 14,
            ["Base.JS5_SMG"] = 14, ["Base.HuntingRifle"] = 10,
        },
    },
    [3] = {
        civil = {
            ["Base.HuntingRifle"] = 22, ["Base.Shotgun"] = 20, ["Base.Pistol"] = 14, ["Base.Revolver"] = 12,
            ["Base.Pistol2"] = 10, ["Base.VarmintRifle"] = 10, ["Base.DoubleBarrelShotgun"] = 8, ["Base.AssaultRifle2"] = 4,
        },
        armed = {
            ["Base.AssaultRifle2"] = 16, ["Base.Shotgun"] = 14, ["Base.HuntingRifle"] = 12, ["Base.Pistol"] = 8,
            ["Base.Pistol2"] = 8, ["Base.JS5_SMG"] = 14, ["Base.AssaultRifle"] = 10, ["Base.Pistol3"] = 6,
            ["Base.Revolver_Long"] = 5, ["Base.DoubleBarrelShotgun"] = 4, ["Base.ShotgunSawnoff"] = 4, ["Base.Revolver"] = 3,
            ["Base.L94_Rifle"] = 5, ["Base.L92_Carbine"] = 4,
        },
        law = {
            ["Base.AssaultRifle2"] = 20, ["Base.Pistol"] = 20, ["Base.Shotgun"] = 16, ["Base.JS5_SMG"] = 14,
            ["Base.HuntingRifle"] = 12, ["Base.AssaultRifle"] = 12, ["Base.Pistol3"] = 8, ["Base.L92_Carbine"] = 8,
        },
        military = {
            ["Base.AssaultRifle2"] = 30, ["Base.AssaultRifle"] = 20, ["Base.JS5_SMG"] = 18, ["Base.Pistol"] = 10,
            ["Base.Shotgun"] = 10, ["Base.HuntingRifle"] = 8, ["Base.Pistol3"] = 4,
        },
    },
    [4] = {
        civil = {
            ["Base.HuntingRifle"] = 24, ["Base.Shotgun"] = 20, ["Base.AssaultRifle2"] = 12, ["Base.Pistol2"] = 12,
            ["Base.Pistol"] = 12, ["Base.Revolver"] = 10, ["Base.VarmintRifle"] = 6, ["Base.JS5_SMG"] = 4,
        },
        armed = {
            ["Base.AssaultRifle2"] = 20, ["Base.AssaultRifle"] = 14, ["Base.JS5_SMG"] = 16, ["Base.Shotgun"] = 12,
            ["Base.HuntingRifle"] = 12, ["Base.Pistol2"] = 8, ["Base.Pistol3"] = 8, ["Base.Pistol"] = 6,
            ["Base.Revolver_Long"] = 4, ["Base.DoubleBarrelShotgun"] = 4, ["Base.L94_Rifle"] = 5, ["Base.L92_Carbine"] = 6,
        },
        law = {
            ["Base.AssaultRifle2"] = 26, ["Base.JS5_SMG"] = 18, ["Base.AssaultRifle"] = 16, ["Base.Shotgun"] = 14,
            ["Base.Pistol3"] = 10, ["Base.HuntingRifle"] = 10, ["Base.Pistol"] = 8, ["Base.MSR7T_Rifle"] = 4,
        },
        military = {
            ["Base.AssaultRifle2"] = 32, ["Base.AssaultRifle"] = 22, ["Base.JS5_SMG"] = 20, ["Base.HuntingRifle"] = 10,
            ["Base.Shotgun"] = 8, ["Base.Pistol3"] = 8, ["Base.MSR7T_Rifle"] = 6, ["Base.L92_Carbine"] = 6,
        },
    },
}

Data.m16 = {
    item = "Base.AssaultRifle",
    rating = { civil = 2, armed = 3, law = 4, military = 5 },
    scrapShare = 20,
    scrapRating = 1,
}

Data.bagShare = {
    [1] = { civil = 14, armed = 6, law = 4, military = 6 },
    [2] = { civil = 22, armed = 16, law = 14, military = 18 },
    [3] = { civil = 28, armed = 26, law = 22, military = 40 },
    [4] = { civil = 30, armed = 38, law = 30, military = 55 },
}

Data.bagRank = {
    ["Base.Bag_Schoolbag"] = 1, ["Base.Bag_Schoolbag_Patches"] = 1, ["Base.Bag_HydrationBackpack"] = 1,
    ["Base.Bag_DuffelBag"] = 2, ["Base.Bag_DuffelBagTINT"] = 2, ["Base.Bag_WorkerBag"] = 2, ["Base.Bag_NormalHikingBag"] = 2,
    ["Base.Bag_BigHikingBag"] = 3, ["Base.Bag_Military"] = 3, ["Base.Bag_Police"] = 3, ["Base.Bag_Sheriff"] = 3,
    ["Base.Bag_HydrationBackpack_Camo"] = 3,
    ["Base.Bag_ALICEpack"] = 4, ["Base.Bag_ALICEpack_Army"] = 4, ["Base.Bag_ALICEpack_DesertCamo"] = 4,
    ["Base.Bag_SurvivorBag"] = 4, ["Base.Bag_SWAT"] = 4,
}

Data.bagCap = {
    [1] = { civil = 1, armed = 1, law = 1, military = 1 },
    [2] = { civil = 2, armed = 2, law = 2, military = 2 },
    [3] = { civil = 3, armed = 3, law = 3, military = 4 },
    [4] = { civil = 4, armed = 4, law = 4, military = 4 },
}

Data.bags = {
    [1] = {
        civil = { ["Base.Bag_Schoolbag"] = 70, ["Base.Bag_Schoolbag_Patches"] = 15, ["Base.Bag_HydrationBackpack"] = 15 },
        armed = { ["Base.Bag_Schoolbag"] = 80, ["Base.Bag_Schoolbag_Patches"] = 20 },
        law = { ["Base.Bag_Schoolbag"] = 100 },
        military = { ["Base.Bag_Schoolbag"] = 100 },
    },
    [2] = {
        civil = {
            ["Base.Bag_Schoolbag"] = 38, ["Base.Bag_Schoolbag_Patches"] = 8, ["Base.Bag_HydrationBackpack"] = 8,
            ["Base.Bag_DuffelBag"] = 18, ["Base.Bag_WorkerBag"] = 14, ["Base.Bag_NormalHikingBag"] = 14,
        },
        armed = {
            ["Base.Bag_Schoolbag"] = 28, ["Base.Bag_DuffelBag"] = 28, ["Base.Bag_DuffelBagTINT"] = 14,
            ["Base.Bag_NormalHikingBag"] = 20, ["Base.Bag_WorkerBag"] = 10,
        },
        law = { ["Base.Bag_Schoolbag"] = 40, ["Base.Bag_DuffelBag"] = 30, ["Base.Bag_NormalHikingBag"] = 30 },
        military = { ["Base.Bag_Schoolbag"] = 30, ["Base.Bag_DuffelBag"] = 40, ["Base.Bag_NormalHikingBag"] = 30 },
    },
    [3] = {
        civil = {
            ["Base.Bag_Schoolbag"] = 22, ["Base.Bag_DuffelBag"] = 20, ["Base.Bag_WorkerBag"] = 14,
            ["Base.Bag_NormalHikingBag"] = 28, ["Base.Bag_BigHikingBag"] = 16,
        },
        armed = {
            ["Base.Bag_DuffelBag"] = 24, ["Base.Bag_DuffelBagTINT"] = 12, ["Base.Bag_NormalHikingBag"] = 28,
            ["Base.Bag_BigHikingBag"] = 20, ["Base.Bag_Military"] = 12, ["Base.Bag_HydrationBackpack_Camo"] = 4,
        },
        law = {
            ["Base.Bag_DuffelBag"] = 20, ["Base.Bag_NormalHikingBag"] = 24, ["Base.Bag_Police"] = 24,
            ["Base.Bag_Sheriff"] = 12, ["Base.Bag_BigHikingBag"] = 20,
        },
        military = {
            ["Base.Bag_Military"] = 30, ["Base.Bag_BigHikingBag"] = 22, ["Base.Bag_NormalHikingBag"] = 18,
            ["Base.Bag_ALICEpack"] = 14, ["Base.Bag_ALICEpack_Army"] = 10, ["Base.Bag_HydrationBackpack_Camo"] = 6,
        },
    },
    [4] = {
        civil = {
            ["Base.Bag_NormalHikingBag"] = 34, ["Base.Bag_BigHikingBag"] = 26, ["Base.Bag_DuffelBag"] = 18,
            ["Base.Bag_WorkerBag"] = 12, ["Base.Bag_Schoolbag"] = 10,
        },
        armed = {
            ["Base.Bag_Military"] = 22, ["Base.Bag_BigHikingBag"] = 26, ["Base.Bag_NormalHikingBag"] = 20,
            ["Base.Bag_DuffelBag"] = 14, ["Base.Bag_ALICEpack"] = 10, ["Base.Bag_ALICEpack_DesertCamo"] = 4,
            ["Base.Bag_SurvivorBag"] = 4,
        },
        law = {
            ["Base.Bag_Police"] = 26, ["Base.Bag_Sheriff"] = 12, ["Base.Bag_BigHikingBag"] = 24,
            ["Base.Bag_Military"] = 14, ["Base.Bag_ALICEpack"] = 14, ["Base.Bag_SWAT"] = 10,
        },
        military = {
            ["Base.Bag_ALICEpack_Army"] = 24, ["Base.Bag_ALICEpack"] = 20, ["Base.Bag_ALICEpack_DesertCamo"] = 14,
            ["Base.Bag_Military"] = 20, ["Base.Bag_SurvivorBag"] = 8, ["Base.Bag_BigHikingBag"] = 14,
        },
    },
}

Data.backBlockers = {
    FullSuit = true, LeftShoulder = true, RightShoulder = true, ShoulderPads = true,
}

return Data
