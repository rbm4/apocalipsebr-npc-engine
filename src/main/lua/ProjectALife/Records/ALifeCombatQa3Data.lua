ProjectALife = ProjectALife or {}

ProjectALife.CombatQa3Data = {
    chase = {
        reachSlack = 0.3,
        runTiles = 2.5,
        sprintTiles = 6,
        movingSpeed = 0.35,
        closeFloor = 0.6,
        sampleMs = 300,
        tierHoldMs = 900,
        leaseMs = 900,
        staleMs = 2500,
        margin = 0.25,
        boostMax = 1.3,
        leadMs = 450,
        leadTiles = 1.6,
        repathMs = 450,
        repathTiles = 0.7,
        jogFloor = 15,
    },
    cornered = {
        tiles = 8,
        reachTiles = 2.5,
        closing = 0.25,
        holdMs = 10000,
        sampleMs = 400,
        staleMs = 3000,
        classCacheMs = 30000,
    },
    archetypes = {
        default = "fight",
    },
    gait = {
        awayDot = -0.3,
        leaveDot = 0.1,
        minTiles = 1,
        stampMs = 1000,
        checkMs = 200,
        jogFloor = 15,
    },
    alarm = {
        tiles = 60,
        grudgeMs = 45000,
        gapMs = 1500,
    },
    memory = {
        playerMs = 90000,
        actorMs = 90000,
        armedMs = 120000,
    },
    flip = {
        gapMs = 60000,
        armedMs = 120000,
        sweepAt = 256,
        reasons = { gun_fear = true, engagement_pressure = true, morale_broken = true, fear = true },
    },
    raid = {
        kinds = { raid = true, fullscale_raid = true, assassination = true, expedition = true, war_raid = true,
            highway_ambush = true },
        modes = { assault = true, full_raid = true },
        lastResortHealth = 0,
    },
}

return ProjectALife.CombatQa3Data
