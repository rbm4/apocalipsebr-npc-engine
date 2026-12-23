ProjectALife = ProjectALife or {}

ProjectALife.CoverActData = {
    muzzle = { stand = 0.60, crouch = 0.34, kneel = 0.30, prone = 0.12 },
    aim = { stand = 0.45, crouch = 0.26, kneel = 0.24, prone = 0.09 },
    lowCover = 0.40,
    maxCells = 64,
    terrain = {
        cacheMs = 2500,
        forest = { proneFar = 18, crouchMid = 7, chanceBonus = 0.35, holdMs = 6000 },
        open = { proneFar = 26, crouchMid = 11, chanceBonus = 0.25, holdMs = 6000 },
        town = { proneFar = nil, crouchMid = 14, chanceBonus = 0.1, holdMs = 4000 },
        groups = { military = 1.0, police = 0.9, raider = 0.8, default = 0.7, survivor = 0.4 },
        proneGroups = { military = true, police = true, raider = true, default = true, survivor = false },
        kinds = { forest = "forest", farm = "open", rural = "open", town = "town" },
    },
    coverFirst = {
        reasons = { low_health = true, endurance_or_recent_damage = true, morale_broken = true },
        minHealth = 0.22,
        minDistance = 6,
        maxDistance = 45,
        chance = 0.7,
        holdMs = 12000,
        radius = 7,
    },
    reposition = {
        minTiles = 9,
        hitMs = 3500,
        chance = 0.8,
    },
    cqb = {
        sliceMs = 800,
        sliceMaxMs = 1600,
        spacing = 1.8,
        spacingHoldMs = 700,
        spacingTries = 4,
        overwatchMs = 3500,
        overwatchRange = 14,
    },
    search = {
        leadMs = 90000,
        groups = { military = true, police = true, raider = true, default = true, survivor = false },
        stairLevels = 3,
        legMs = 9000,
        biasSelf = 0.35,
    },
}
