require "ProjectALife/Combat/ALifeZhpProbe"
require "ProjectALife/Shells/ALifeAIFence"
require "ProjectALife/Senses/ALifeSneakProfile"
require "ProjectALife/Senses/ALifeZombieRetarget"
require "ProjectALife/Compat/ALifeInterop"
require "ProjectALife/Shells/ALifeArmor"
require "ProjectALife/Audio/ALifeAudioPolicy"
require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Core/ALifePerf"
require "ProjectALife/Combat/ALifeZombieCarAttack"
require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeBodyKind"
require "ProjectALife/Combat/ALifeZombieAttackAnim"

ProjectALife = ProjectALife or {}

local Interop = ProjectALife.Interop
local BITE_BUMP = "ALifeGnawUpright"
local BITE_BUMP_LOW = "ALifeGnawDowned"
local BITE_CLAW = "ALifeClawUpright"
local BITE_TEST_BUMP = "ALifeGnawUprightTest"
local BITE_TEST_BUMP_LOW = "ALifeGnawDownedTest"
local BITE_TEST_CLAW = "ALifeClawUprightTest"

local function playBite(zombie, low, claw, typed, escapeTest, variantBump)
    local ok = pcall(function()
        zombie:setBumpFall(false)
        zombie:setVariable("BumpFall", false)
        local bump = low and BITE_BUMP_LOW or (claw and BITE_CLAW or BITE_BUMP)
        if variantBump ~= nil and not low and not escapeTest then bump = variantBump end
        if escapeTest then bump = low and BITE_TEST_BUMP_LOW or (claw and BITE_TEST_CLAW or BITE_TEST_BUMP) end
        zombie:setBumpType(bump)
        if typed then
            zombie:setVariable("AttackType", claw and "scratch" or "bite")
            zombie:setVariable("AttackOutcome", "success")
            zombie:setVariable("AttackDidDamage", false)
        end
        zombie:setBumpDone(false)
        zombie:setVariable("BumpDone", false)
        zombie:setVariable("BumpAnimFinished", false)
        zombie:setVariable("ALifeBiteLanded", false)
        zombie:setVariable("ALifeBiteDone", false)
    end)
    return ok
end

local function writeBiteWindow(actor, durationMs)
    local data = actor:getModData()
    if type(data) == "table" then
        data.ProjectALifeBiteUntilMs = getTimestampMs() + durationMs
    end
end

local function markBiteWindow(actor, durationMs)
    pcall(writeBiteWindow, actor, durationMs)
end

local Horde = {

    metrics = {
        chases = 0,         
        contacts = 0,       
        bites = 0,          
        posed = 0,          
        damaged = 0,        
        reclaimed = 0,      
        switched = 0,       
        bumped = 0,         
        settled = 0,        
        farQuiet = 0,       
        blocked = 0,        
        bitesRefused = 0,   
        unstuck = 0,        
        remoteSkipped = 0,  
        drawn = 0,          
        sightRefused = 0,   
        sightRays = 0,      
        rayCapped = 0,
        rayPeak = 0,
        sightHeld = 0,
        meleeNoise = 0,
        biteWaits = {},     
        biteMisses = {},    
        wounds = {},
        infections = 0,
        lunges = 0,
        fed = 0,
        stunned = 0,
        bitesCut = 0,
        pathHeld = 0,
        pathBudget = 0,
        pathStalled = 0,
        pathLatencyCount = 0,
        pathLatencySumMs = 0,
        pathLatencyMaxMs = 0,
    },
    pathBucket = { tokens = 0 },
    pathPending = {},
    pathPendingCount = 0,
    pathSweepAtMs = 0,
    bites = setmetatable({}, { __mode = "k" }),

    biteCount = 0,

    thinkIntervalMs = 200,
    timing = { thinkIntervalMs = 200, senseRetryMs = 1000, farChaseMs = 600, contactGraceMs = 400, actorCacheMs = 500 },
    tuning = { reactPercent = 500, attackAnims = true, attackVariants = true, scratchPercent = 35, dragDown = true, dragCount = 4, dragMs = 3000 },
    attackKinds = {
        bite = { claw = false },
        claw = { claw = true },
        swipe = { claw = true, bump = "ALifeSwipeUpright", heavy = true },
        swipeAlt = { claw = true, bump = "ALifeSwipeAltUpright", heavy = true },
        lunge = { claw = false, bump = "ALifeLungeUpright", heavy = true },
        lungeHigh = { claw = false, bump = "ALifeLungeHighUpright", heavy = true },
        lungeLow = { claw = false, bump = "ALifeLungeLowUpright", heavy = true },
    },
    attackMix = {
        close = { { "bite", 40 }, { "swipe", 22 }, { "swipeAlt", 18 }, { "claw", 10 }, { "lunge", 10 } },
        mid = { { "lunge", 36 }, { "lungeHigh", 14 }, { "swipe", 18 }, { "swipeAlt", 12 }, { "bite", 12 }, { "claw", 8 } },
        scratchClose = { { "bite", 15 }, { "swipe", 25 }, { "swipeAlt", 20 }, { "claw", 30 }, { "lunge", 10 } },
        scratchMid = { { "lunge", 30 }, { "lungeHigh", 10 }, { "swipe", 22 }, { "swipeAlt", 16 }, { "bite", 6 }, { "claw", 16 } },
        closeSquared = 0.81,
    },
    attackBumpSet = {
        ALifeSwipeUpright = true, ALifeSwipeAltUpright = true, ALifeLungeUpright = true,
        ALifeLungeHighUpright = true, ALifeLungeLowUpright = true,
        ALifeSwipePerson = true, ALifeSwipeAltPerson = true,
    },
    tuneAtMs = 0,
    dragging = {},
    settings = {

        noticeTiles = 20,
        giveUpTiles = 26,
        npcTargetTiles = 12,
        npcClearTiles = 20,
        npcNoticeFloor = 20,
        npcClearFloor = 26,

        senseTiles = 4,
        senseRetryMs = 1000,
        senseRays = 3,
        rayFrameCap = 120,

        rememberMs = 3000,
        awareRemembered = 0.9,

        meleeNoticeTiles = 10,
        meleeHoldMs = 5000,

        gunfireNoticeTiles = 45,

        gunfireHoldMs = 15000,

        nearHalfTiles = 5,
        switchRatio = 1.15,
        preyHoldMs = 1200,

        awareSeen = 1.0,
        awareSensed = 0.5,
        awareNamed = 0.8,
        awareSpotted = 1.0,

        hitWeight = 3,
        hitWindowMs = 9000,
        preyWeight = 1.0,

        vehicleWeight = 0.5,

        floorBand = 0.5,

        contactRangeSquared = 2.25,

        biteReachSquared = 1.69,
        biteLandReachSquared = 1.96,
        biteLandConeCos = 0.5,
        unstackSquared = 0.1225,
        unstackStep = 0.1,
        unstackGapMs = 200,

        lungeTiles = 3.5,

        touchTiles = 0.05,

        overlapSquared = 0.01,

        biteConeCos = 0.82,

        biteStartWithinMs = 900,
        biteLandAfterMs = 760,
        biteReleaseAfterMs = 1500,
        biteFinishWithinMs = 5000,
        biteWindowMs = 1600,

        damageCooldownMs = 3000,

        bitePoseGapMs = 1700,
        bitePoseSpreadMs = 900,

    maximumBiters = 8,

        maximumBiteFraction = 0.085,

        contactGraceMs = 400,
        flinchEveryMs = 2600,
        flinchWindowMs = 500,
        biteReactMs = 200,
        flinchHeavyEveryMs = 1300,
        staggerHeavyMs = 800,
        biteReactHeavyMs = 320,

        retaliateMs = 6000,

        holdLeaseMs = 5000,

        steerRadiusTiles = 40,

        farIdleMs = 1000,
        farChaseMs = 600,
        farChaseTiles = 10,

        repathMs = 900,
        repathMaxMs = 6400,
        pathWaitMs = 4000,
        pathGoalTiles = 2.5,
        pathPerSecond = 16,
        pathBurst = 8,
        pathInflightMax = 24,
        pathNearTiles = 6,

        feedEveryMs = 3000,
        feedTiles = 10,
        feedEaters = 3,
        corpseLimit = 16,
    },

    corpses = {},
    feedAtMs = 0,
    cell = { rows = {}, count = 0, builtAtMs = nil, source = nil, positioned = false, builds = 0 },

    marks = {},
    markCache = { marks = {}, xs = {}, ys = {}, count = 0 },
    quietMemo = setmetatable({}, { __mode = "k" }),
    markLimit = 16,
    sightFactor = { [1] = 1.75, [2] = 1, [3] = 0.35, [4] = 1, [5] = 0.7 },
    sightApplied = 1,

    farBeats = {},
    farSkip = {},

    lowerMemo = {},
    lowerMemoSize = 0,
    verdictMemo = {},
    verdictMemoSize = 0,
    memoLimit = 256,

    sprinting = {},
    sprintCount = 0,
    lunging = setmetatable({}, { __mode = "k" }),
    sprintLimit = 1024,

    senseAnswer = {},
    senseUntil = {},
    senseCount = 0,
    sightMemo = setmetatable({}, { __mode = "k" }),
    rayStamp = nil,
    rayCount = 0,

    preyIds = {},
    preyIdCount = 0,

    dealNear = {},
    dealMine = {},
    dealMarked = {},

    picks = {},
    look = {},
    choice = { kind = "none" },
}
ProjectALife.HordeRelations = Horde

local DOWN_STATE_PREFIXES = {
    "onground", "falldown", "knockeddown", "getup", "getdown",
    "staggerback-knockeddown", "hitreaction-onfloor",
}

function Horde.isDownState(state)
    if type(state) ~= "string" then return false end
    for index = 1, #DOWN_STATE_PREFIXES do
        local prefix = DOWN_STATE_PREFIXES[index]
        if string.sub(state, 1, #prefix) == prefix then return true end
    end
    return false
end

local function actionState(character)

    local tk = Horde.tk
    local scoped = tk.zombie == character
    if scoped and tk.state ~= nil then return tk.state end
    if character == nil then return "" end
    local read = character.getActionStateName
    if read == nil then return "" end
    local ok, state
    if Horde.zh.near == true then ok, state = pcall(read, character)
    else ok, state = pcall(character.getActionStateName, character) end
    if not ok then return "" end
    if state ~= nil then
        local known = Horde.lowerMemo[state]
        if known ~= nil then
            if scoped then tk.state = known end
            return known
        end
    end

    local lowered = string.lower(tostring(state or ""))
    if state ~= nil then Horde.rememberLower(state, lowered) end
    if scoped then tk.state = lowered end
    return lowered
end

Horde.actionStateOf = actionState

function Horde.rememberLower(state, lowered)
    if Horde.lowerMemoSize >= (Horde.memoLimit or 256) then
        Horde.lowerMemo, Horde.lowerMemoSize = {}, 0
    end
    Horde.lowerMemo[state] = lowered
    Horde.lowerMemoSize = Horde.lowerMemoSize + 1
end

function Horde.protectsNativeState(state)
    return string.sub(state, 1, 11) == "hitreaction"
        or string.sub(state, 1, 11) == "staggerback"
        or string.sub(state, 1, 5) == "climb"
        or string.find(state, "ragdoll", 1, true) ~= nil
end

function Horde.stateVerdict(state)
    if state ~= nil then
        local known = Horde.verdictMemo[state]
        if known ~= nil then return known or nil end
    end
    local verdict = Horde.stateVerdictOf(state)
    if state ~= nil then
        if Horde.verdictMemoSize >= (Horde.memoLimit or 256) then
            Horde.verdictMemo, Horde.verdictMemoSize = {}, 0
        end
        Horde.verdictMemo[state] = verdict or false
        Horde.verdictMemoSize = Horde.verdictMemoSize + 1
    end
    return verdict
end

function Horde.stateVerdictOf(state)
    if Horde.protectsNativeState(state) then return "wait" end
    if Horde.isDownState(state) then return "down" end
    if state == "bumped" or state == "turnalerted" then return "posing" end
    return nil
end

function Horde.markedOurs(body)
    if body == nil then return false end
    local kinds = ProjectALife.BodyKind
    if kinds ~= nil and kinds.on == true and kinds.stamp ~= nil then return kinds.marked(body) end
    local read = body.getModData
    if read == nil then return false end

    local has = body.hasModData
    if has ~= nil and has(body) == false then return false end
    local data = read(body)
    return type(data) == "table"
        and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
end

function Horde.dataOf(body)
    if body == nil then return nil end
    local tk = Horde.tk
    local scoped = tk.zombie == body
    if scoped and tk.data ~= nil then return tk.data end
    local read = body.getModData
    if read == nil then return nil end
    local has = body.hasModData
    if has ~= nil and has(body) == false then return nil end
    local ok, data = pcall(read, body)
    if not ok or type(data) ~= "table" then return nil end
    if scoped then tk.data = data end
    return data
end

local function isOwnedActor(character)
    if not Horde.markedOurs(character) then return false end

    if type(character.isReanimatedForGrappleOnly) ~= "function" then return true end
    local grappleOk, grappled = pcall(character.isReanimatedForGrappleOnly, character)
    return not (grappleOk and grappled == true)
end

local function isAlive(character)
    if character == nil then return false end
    local dead = character.isDead
    if dead ~= nil then return dead(character) ~= true end
    local alive = character.isAlive
    if alive ~= nil then return alive(character) == true end
    return false
end

function Horde.pairPosition(a, b)
    return a:getX(), a:getY(), a:getZ(), b:getX(), b:getY(), b:getZ()
end

local function distanceSquared(a, b)
    local ok, ax, ay, az, bx, by, bz = pcall(Horde.pairPosition, a, b)
    if not ok then return math.huge, math.huge end
    local dx, dy = ax - bx, ay - by
    return dx * dx + dy * dy, math.abs(az - bz)
end

Horde.frameNowMs = nil
Horde.roster = nil
Horde.rosterListed = nil
Horde.rosterAtMs = nil

Horde.beatPhase = 0

Horde.perf = { front = true, idle = true, head = true, memo = true, markReach = true, beats = true, perf6 = true, perf7 = true,
    fastPath = true, thinkCap = true }
Horde.zh = { beat = true, close = true, eat = true, lite = true, sprintTilesPerSecond = 8, farMaxMs = 4000,
    noticeMarginTiles = 1, closeTiles = 8, closeRefreshMs = 300, directBanMs = 900, clearKeepMs = 2000, nearReserve = 2, eatBreakTiles = 4 }
Horde.zhRow, Horde.zhFast = {}, false
Horde.fx = { on = false, live = false, out = {}, now = 0, rosterAt = 0 }

function Horde.zhRefresh()
    local lab = ProjectALife.Experiments
    local known = lab ~= nil and type(lab.enabled) == "function"
    local zh = Horde.zh
    zh.beat = not known or lab.enabled("zhunt_engaged_beat") == true
    zh.close = not known or lab.enabled("zhunt_close_chase") == true
    zh.eat = not known or lab.enabled("zhunt_eat_break") == true
    zh.lite = not known or lab.enabled("zhunt_think_lite") == true
    zh.near = not known or lab.enabled("horde_near_lite") == true
    zh.near2 = zh.near and (not known or lab.enabled("horde_near_lite2") == true)
    zh.turn = not known or lab.enabled("zhunt_sound_turn") == true
end

Horde.zhRefresh()
Horde.tk = { zombie = nil }
Horde.weakShared = { __mode = "k" }
Horde.targetScope, Horde.scopeTarget = nil, nil
Horde.headScope, Horde.headData, Horde.headUses = nil, nil, 0
Horde.ownedMemo, Horde.ownedStamp, Horde.ownedUses = {}, nil, 0

Horde.fx.empty = setmetatable({}, Horde.weakShared)

-- empty-roster far-out marks: fx.empty[z] == fx.out[z] tags them
function Horde.emptyRefresh()
    local lab = ProjectALife.Experiments
    local on = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf32_horde_empty") == true
    if not on and Horde.fx.emptyOn == true then
        if Horde.fx.live == true then Horde.fxClear() end
        Horde.fx.empty = setmetatable({}, Horde.weakShared)
    end
    Horde.fx.emptyOn = on
end

function Horde.emptyStill(zombie)
    local read = zombie.getTarget
    return type(read) ~= "function" or read(zombie) == nil
end

function Horde.emptyMark(zombie)
    local fx, now = Horde.fx, Horde.frameNowMs
    if fx.on ~= true or now == nil then return false end
    if Horde.bites[zombie] ~= nil or Horde.shoves[zombie] ~= nil or Horde.playerClaims[zombie] ~= nil then return false end
    for _ in pairs(Horde.dragging) do return false end
    local car = ProjectALife.ZombieCarAttack
    if car ~= nil and (car.live or 0) > 0 then return false end
    if not Horde.emptyStill(zombie) or Horde.markedOurs(zombie) then return false end
    local untilMs = now + (Horde.actorCacheMs or 500)
    fx.out[zombie], fx.empty[zombie], fx.live = untilMs, untilMs, true
    Horde.metrics.emptyExits = (Horde.metrics.emptyExits or 0) + 1
    return true
end

function Horde.emptyDrop(zombie)
    local fx = Horde.fx
    if fx.out[zombie] == fx.empty[zombie] then fx.out[zombie] = nil end
    fx.empty[zombie] = nil
end

function Horde.refreshSwitches()
    local lab = ProjectALife.Experiments
    Horde.perf.front = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf_horde_front")
    Horde.perf.idle = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf_horde_idle")
    Horde.perf.head = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf_horde_head")
    Horde.perf.memo = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf4_horde_memo")
    Horde.perf.markReach = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perfbisect_mark_reach")
    Horde.perf.beats = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf5_horde_beats")
    Horde.perf.perf6 = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf6_horde_enc")
    Horde.perf.perf7 = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf7_horde_think")
    Horde.perf10 = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf10_horde_throttle")
    Horde.perf.fastPath = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("zombie_update_fast_path")
    Horde.perf.thinkCap = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("horde_think_cap")
    if Horde.perf10 ~= true then Horde.throttleReset(false) end
    Horde.perf22 = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf22_horde_near") == true
    if Horde.perf22 ~= true and Horde.nearReset ~= nil then Horde.nearReset() end
    Horde.perf23 = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf23_budget_horde") == true
    Horde.perf24memo = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf24_horde_statememo") == true
    Horde.perf24cone = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf24_horde_conehoist") == true
    Horde.perf29 = Horde.perf.thinkCap ~= true and lab ~= nil and type(lab.enabled) == "function"
        and lab.enabled("perf29_think_cap") == true
    if Horde.perf29 ~= true and Horde.capReset ~= nil then Horde.capReset() end
    Horde.emptyRefresh()
    if ProjectALife.BodyKind ~= nil then ProjectALife.BodyKind.refreshSwitch() end
    Horde.zhRefresh()
    Horde.fx.on = Horde.coreOn("horde_far_exit")
    if Horde.fx.on ~= true and Horde.fx.live == true then Horde.fxClear() end
end

function Horde.tkReset()
    local tk = Horde.tk
    tk.zombie, tk.x, tk.y, tk.z, tk.state, tk.data = nil, nil, nil, nil, nil, nil
    tk.steers, tk.held, tk.row, tk.fmatch, tk.fgx, tk.fgy = nil, nil, nil, nil, nil, nil
    tk.mouthBody, tk.needActor, tk.needMs, tk.aBody, tk.ax, tk.ay = nil, nil, nil, nil, nil, nil
end

function Horde.tkBegin(zombie)
    if Horde.perf.perf7 ~= true then return end
    if Horde.zh.near ~= true or Horde.tk.zombie ~= nil then Horde.tkReset() end
    Horde.tk.zombie = zombie
end

function Horde.tkTouch(zombie)
    local tk = Horde.tk
    if tk.zombie == zombie then tk.x, tk.y, tk.z, tk.state, tk.held, tk.fmatch = nil, nil, nil, nil, nil, nil end
    if tk.zombie == zombie then tk.mouthBody = nil end
end

function Horde.tkState(zombie)
    local tk = Horde.tk
    if tk.zombie == zombie then tk.state = nil end
end

function Horde.zdata(zombie)
    local tk = Horde.tk
    if tk.zombie ~= zombie then return zombie:getModData() end
    local data = tk.data
    if data == nil then
        data = zombie:getModData()
        tk.data = data
    end
    return data
end

function Horde.steerOk(zombie)
    local tk = Horde.tk
    if tk.zombie == zombie and tk.steers == true then return true end
    return not isOwnedActor(zombie) and Horde.steersHere(zombie)
end

function Horde.weakKeys()
    if Horde.perf.memo == true then return Horde.weakShared end
    return { __mode = "k" }
end

function Horde.shareHead(zombie, data)
    if Horde.perf.head ~= true then return end
    Horde.headScope, Horde.headData, Horde.headUses = zombie, data, 2
end

function Horde.headRead(zombie)
    if Horde.headScope == zombie and Horde.headUses > 0 then
        local data = Horde.headData
        Horde.headUses = Horde.headUses - 1
        if Horde.headUses == 0 then Horde.headScope, Horde.headData = nil, nil end
        return data
    end
    return Horde.dataOf(zombie)
end

function Horde.sandboxNumber(key, default, low, high)
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = type(vars) == "table" and tonumber(vars[key]) or nil
    if value == nil then return default end
    return math.max(low, math.min(high, value))
end

function Horde.sandboxFlag(key, default)
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = nil
    if type(vars) == "table" then value = vars[key] end
    if value == nil then return default end
    return value == true
end

function Horde.sightScale()
    local lore = type(SandboxVars) == "table" and SandboxVars.ZombieLore or nil
    local value = type(lore) == "table" and tonumber(lore.Sight) or nil
    return Horde.sightFactor[value or 2] or 1
end

Horde.vanilla = { cycleMs = 1280, stockIntervalMs = 3000, poseSpreadMs = 400, startTiles = 0.72, landTiles = 1.0,
    woundFraction = 0.02, dragStock = 4, dragByStrength = { [1] = 2, [2] = 3, [3] = 6 }, shotCoverMs = 300,
    stepRoomSquared = 0.2304, landAfterMs = 510 }

function Horde.vanillaCadence(settings)
    local rules = Horde.vanilla
    if settings.damageCooldownMs ~= rules.stockIntervalMs or not Horde.hitOn("combat4_vanilla_cadence") then return false end
    settings.damageCooldownMs = rules.cycleMs
    return true
end

function Horde.poseGap()
    local settings = Horde.settings
    if Horde.cadenceVanilla == true then return Horde.vanilla.cycleMs, Horde.vanilla.poseSpreadMs end
    return settings.bitePoseGapMs, settings.bitePoseSpreadMs
end

function Horde.vanillaReach()
    return Horde.hitOn("combat4_vanilla_reach")
end

function Horde.landAfterMs()
    if Horde.vanillaReach() then return Horde.vanilla.landAfterMs end
    return Horde.settings.biteLandAfterMs
end

function Horde.woundFraction()
    if Horde.hitOn("combat4_vanilla_wound") then return Horde.vanilla.woundFraction end
    return Horde.settings.maximumBiteFraction
end

function Horde.vanillaDragCount(count)
    if count ~= Horde.vanilla.dragStock or not Horde.hitOn("combat4_vanilla_drag") then return count end
    local lore = type(SandboxVars) == "table" and SandboxVars.ZombieLore or nil
    local strength = type(lore) == "table" and tonumber(lore.Strength) or 2
    return Horde.vanilla.dragByStrength[strength] or 3
end

function Horde.ownAttackCovers(actor, zombie)
    if not Horde.hitOn("combat4_vanilla_cover") then return false end
    local data = Horde.dataOf(actor)
    if data == nil then return false end
    local phase = tostring(data.ProjectALifeCombatPhase or "")
    local shot = tonumber(data.ProjectALifeLastShotAtMs)
    local swinging = phase == "windup" or (shot ~= nil and getTimestampMs() - shot <= Horde.vanilla.shotCoverMs)
    if not swinging or Horde.sideOf(actor, zombie) ~= "front" then return false end
    Horde.metrics.ownAttackCover = (Horde.metrics.ownAttackCover or 0) + 1
    return true
end

function Horde.applyTuning(now)
    Horde.tuneAtMs = now + 3000
    Horde.refreshSwitches()
    local tuning, timing, settings = Horde.tuning, Horde.timing, Horde.settings
    tuning.reactPercent = Horde.sandboxNumber("Zombies_ReactSpeed", 500, 100, 1000)
    tuning.attackAnims = Horde.sandboxFlag("Zombies_AttackAnims", true)
    tuning.attackVariants = Horde.sandboxFlag("Zombies_AttackVariants", true)
    settings.damageCooldownMs = math.floor(Horde.sandboxNumber("Zombies_BiteIntervalMs", 3000, 1200, 8000))
    Horde.cadenceVanilla = Horde.vanillaCadence(settings)
    tuning.biteEscapeTest = Horde.sandboxFlag("Zombies_BiteEscapeTest", false)
    settings.contactRangeSquared = tuning.biteEscapeTest and 1.0 or 2.25
    tuning.scratchPercent = Horde.sandboxNumber("Zombies_ScratchPercent", 35, 0, 100)
    tuning.dragDown = Horde.sandboxFlag("Zombies_DragDown", true)
    tuning.dragCount = Horde.vanillaDragCount(math.floor(Horde.sandboxNumber("Zombies_DragDownCount", 4, 2, 8)))
    tuning.dragMs = math.floor(Horde.sandboxNumber("Zombies_DragDownTenths", 30, 5, 60) * 100)
    local scale = tuning.reactPercent / 100
    Horde.thinkIntervalMs = math.max(40, math.floor(timing.thinkIntervalMs / scale))
    settings.senseRetryMs = math.max(150, math.floor(timing.senseRetryMs / scale))
    settings.farChaseMs = math.max(120, math.floor(timing.farChaseMs / scale))
    settings.contactGraceMs = timing.contactGraceMs
    Horde.stepCap.perFrame = math.floor(Horde.sandboxNumber("Zombies_ThinkCapPerFrame", 16, 0, 64))
    Horde.stepCap.maxLateMs = math.floor(Horde.sandboxNumber("Zombies_ThinkCapLateMs", 200, 100, 2000))
    settings.pathPerSecond = Horde.sandboxNumber("Zombies_PathPerSecond", settings.pathPerSecond or 16, 4, 60)
    settings.pathInflightMax = math.floor(Horde.sandboxNumber("Zombies_PathInflightMax", settings.pathInflightMax or 24, 4, 120))
    settings.pathNearTiles = Horde.sandboxNumber("Zombies_PathNearTiles", settings.pathNearTiles or 6, 2, 20)
    settings.npcTargetTiles = Horde.sandboxNumber("Zombies_NpcTargetTiles", 12, 4, 30)
    settings.npcClearTiles = Horde.sandboxNumber("Zombies_NpcClearTiles", 20, 8, 40)
    Horde.zfarTune(settings)
    local lab = ProjectALife.Experiments
    if lab ~= nil and type(lab.enabled) == "function" and lab.enabled("combat3_notice") then
        settings.npcTargetTiles = math.max(settings.npcTargetTiles, settings.npcNoticeFloor)
        settings.npcClearTiles = math.max(settings.npcClearTiles, settings.npcClearFloor)
    end
    local sight = Horde.sightScale()
    if sight ~= Horde.sightApplied then
        settings.noticeTiles = settings.noticeTiles / Horde.sightApplied * sight
        settings.giveUpTiles = settings.giveUpTiles / Horde.sightApplied * sight
        Horde.sightApplied = sight
    end
    Horde.actorCacheMs = math.max(250, math.floor(timing.actorCacheMs / math.min(scale, 2)))
end

Horde.dragVoiceMs = 1800

function Horde.dragVoice(actor, drag)
    local policy = ProjectALife.AudioPolicy
    if policy == nil or type(policy.nearSound) ~= "function" then return end
    local female = false
    pcall(function() female = actor:isFemale() == true end)
    pcall(policy.nearSound, actor, female and "FemaleBeingEatenDeath" or "MaleBeingEatenDeath",
        { key = drag, gapMs = 5000, maxMs = Horde.dragVoiceMs })
end

function Horde.dragMouths(actor, landed)
    local parity = ProjectALife.ZombieParity
    if parity ~= nil and type(parity.dragCount) == "function" and Horde.hitOn("zvn_drag_landed") then
        return parity.dragCount(actor, landed)
    end
    return Horde.mouthsOn(actor)
end

function Horde.checkDrag(actor, zombie, now, landed)
    local tuning = Horde.tuning
    if tuning.dragDown ~= true or Horde.dragging[actor] ~= nil or not isAlive(actor) then return false end
    if Horde.dragMouths(actor, landed) < tuning.dragCount then return false end
    local health = ProjectALife.Health
    if health ~= nil and type(health.invulnerable) == "function" then
        local ok, immune = pcall(health.invulnerable, actor)
        if ok and immune == true then return false end
    end
    local fallAt = now + math.min(900, math.floor(tuning.dragMs * 0.3))
    local drag = { killAtMs = now + tuning.dragMs, startedAtMs = now, zombie = zombie, fallAtMs = fallAt,
        lieAtMs = fallAt + math.min(950, math.floor(tuning.dragMs * 0.3)) }
    Horde.dragging[actor] = drag
    markBiteWindow(actor, tuning.dragMs + 600)
    pcall(function() actor:setZombiesDontAttack(true) end)
    pcall(function() actor:getModData().ProjectALifeDragUntilMs = now + tuning.dragMs + 800 end)
    Horde.dragStep(actor, drag, now)
    Horde.dragVoice(actor, drag)
    Horde.metrics.dragged = (Horde.metrics.dragged or 0) + 1
    return true
end

function Horde.dragStep(actor, drag, now)
    if drag.onFloor == true then return false end
    local want = "drag_grab"
    drag.lying = now >= drag.lieAtMs
    if drag.shown == want then return true end
    local data = Horde.dataOf(actor)
    if data ~= nil then
        data.ProjectALifeDragDurationMs = drag.killAtMs - (drag.startedAtMs or now)
    end
    local animations = ProjectALife.Animations
    local applied = false
    if animations ~= nil and type(animations.apply) == "function" then
        local ok, result = pcall(animations.apply, actor, want)
        applied = ok and result == true
    end
    if applied then
        drag.shown = want
        return true
    end
    if drag.shown == nil then
        drag.onFloor = true
        pcall(function() actor:setOnFloor(true) end)
    end
    return false
end

function Horde.clearDrag(actor)
    local data = Horde.dataOf(actor)
    if data ~= nil then
        data.ProjectALifeDragUntilMs, data.ProjectALifeDragDurationMs = nil, nil
        if data.ProjectALifeHeldBump == "ALifeDragGrab" then data.ProjectALifeHeldBump = nil end
    end
    local animations = ProjectALife.Animations
    if animations ~= nil and animations.current[actor] == "drag_grab" then
        if isAlive(actor) then animations.clear(actor)
        else animations.current[actor], animations.active[actor] = nil, nil end
    end
end

function Horde.offWorld(actor)
    return type(actor.getCurrentSquare) == "function" and actor:getCurrentSquare() == nil
end

-- A switch row read once per frame (nil when there is no switch table): a row changed during a frame is seen
-- from the next frame on. Inside an animation test scope, and with the fast path off, every call reads the row.
Horde.labMemo, Horde.labStamp = {}, nil

function Horde.labOn(name)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return nil end
    local stamp = Horde.frameNowMs
    local test = ProjectALife.AnimTest
    if Horde.perf.fastPath ~= true or stamp == nil or (test ~= nil and test.scope ~= nil) then
        return lab.enabled(name) == true
    end
    if Horde.labStamp ~= stamp then Horde.labStamp, Horde.labMemo = stamp, {} end
    local value = Horde.labMemo[name]
    if value == nil then
        value = lab.enabled(name) == true
        Horde.labMemo[name] = value
    end
    return value
end

function Horde.coreOn(name)
    return Horde.labOn(name) == true
end

function Horde.zfightOf()
    local zfight = ProjectALife.ZFight
    local box = ProjectALife.BlackBox
    if zfight ~= nil and not (box ~= nil and box.enabled == true) and Horde.coreOn("core_zfight_gate") then return nil end
    return zfight
end

function Horde.finishDrag(now)
    Horde.relayDrags(now)
    for actor, drag in pairs(Horde.dragging) do
        if not isAlive(actor) then
            Horde.dragging[actor] = nil
            Horde.clearDrag(actor)
        elseif Horde.coreOn("core_drag_offworld") and Horde.offWorld(actor) then
            Horde.dragging[actor] = nil
        elseif now < drag.killAtMs then
            Horde.dragStep(actor, drag, now)
        else
            Horde.dragging[actor] = nil
            pcall(function()
                local simulation = ProjectALife.ShellSimulation
                if simulation ~= nil and type(simulation.setHealth) == "function" then simulation.setHealth(actor, 0)
                else actor:setHealth(0) end
            end)
            pcall(function() actor:Kill(drag.zombie) end)
            Horde.clearDrag(actor)
            Horde.reportDeath(actor)
            Horde.metrics.dragKills = (Horde.metrics.dragKills or 0) + 1
        end
    end
end

Horde.guardLimit = 20
Horde.guardFailures = {}
function Horde.qaOn(name)
    local lab = ProjectALife.Experiments
    return lab == nil or type(lab.enabled) ~= "function" or lab.enabled(name) == true
end

Horde.guardDisabled = {}
Horde.guardDisabledAt = {}
Horde.guardRetryMs = {}

function Horde.guard(name, callback)
    if type(callback) ~= "function" then return function() end end
    return function(first, second, third)
        if Horde.guardDisabled[name] == true then
            if not Horde.qaOn("qadeep_horde_guard_backoff") then return end
            local stamp = type(getTimestampMs) == "function" and getTimestampMs() or nil
            if stamp == nil or Horde.guardDisabledAt[name] == nil
                    or stamp - Horde.guardDisabledAt[name] < (Horde.guardRetryMs[name] or 30000) then return end
            Horde.guardDisabled[name], Horde.guardFailures[name] = nil, nil
            Horde.metrics.guardReenabled = (Horde.metrics.guardReenabled or 0) + 1
        end
        local ok, err = pcall(callback, first, second, third)
        if ok then
            if Horde.guardFailures[name] ~= nil then Horde.guardFailures[name] = nil end
            if Horde.guardRetryMs[name] ~= nil then Horde.guardRetryMs[name] = nil end
            return
        end
        Horde.targetScope, Horde.scopeTarget = nil, nil
        Horde.headScope, Horde.headData, Horde.headUses = nil, nil, 0
        local plus = ProjectALife.BlackBoxPlus
        if plus ~= nil then pcall(plus.luaError, "horde", err, true, name) end
        local count = (Horde.guardFailures[name] or 0) + 1
        Horde.guardFailures[name] = count
        Horde.metrics.guardErrors = (Horde.metrics.guardErrors or 0) + 1
        if count >= Horde.guardLimit then
            Horde.guardDisabled[name] = true
            Horde.guardDisabledAt[name] = type(getTimestampMs) == "function" and getTimestampMs() or nil
            local waited = Horde.guardRetryMs[name]
            Horde.guardRetryMs[name] = waited ~= nil and math.min(waited * 2, 300000) or 30000
            Horde.metrics.guardDisabled = (Horde.metrics.guardDisabled or 0) + 1
            print("[ALIFE-HORDE] handler " .. tostring(name) .. " disabled after " .. count
                .. " consecutive errors: " .. tostring(err))
        end
    end
end

function Horde.stampFrame()
    if type(getTimestampMs) ~= "function" then return end
    local now = getTimestampMs()
    Horde.frameNowMs = now
    if ProjectALife.BodyKind ~= nil then ProjectALife.BodyKind.begin(now) end
    if now >= Horde.tuneAtMs and type(Horde.applyTuning) == "function" then Horde.applyTuning(now) end
    if type(Horde.finishDrag) == "function" then
        for _ in pairs(Horde.dragging) do
            Horde.finishDrag(now)
            break
        end
    end
    if #Horde.corpses > 0 and type(Horde.feedBeat) == "function" then Horde.feedBeat() end
    if Horde.recallPending == true then Horde.recallFlush(now) end
    local fx = Horde.fx
    fx.now = now
    if fx.live == true and now >= fx.rosterAt then Horde.fxRoster(now) end
end

function Horde.rosterRow(player)
    if Horde.zh.near == true then return Horde.rosterRowLite(player) end
    if player == nil or player.getX == nil or player.getY == nil then return nil end
    local row = { x = player:getX(), y = player:getY(), body = player }
    if player.getOnlineID ~= nil then row.id = tonumber(player:getOnlineID()) end
    if player.isLocalPlayer ~= nil then row.mine = player:isLocalPlayer() == true end
    row.seated = Horde.seated(player)
    if player.getZ ~= nil and player.isInvisible ~= nil and player.isGhostMode ~= nil then
        row.z = player:getZ()
        row.visible = isAlive(player) and player:isInvisible() ~= true
            and player:isGhostMode() ~= true
    end
    return row
end

function Horde.gatherPlayers(players, roster)
    local listed = tonumber(players:size()) or 0
    for index = 0, listed - 1 do
        local row = Horde.rosterRow(players:get(index))
        if row ~= nil then roster[#roster + 1] = row end
    end
    return listed
end

function Horde.sweepPlayers()
    local roster, listed = {}, 0
    local okList, players = pcall(getOnlinePlayers)
    if okList and players ~= nil and players.size ~= nil and players.get ~= nil then
        local okScan, count = pcall(Horde.gatherPlayers, players, roster)
        listed = okScan and (tonumber(count) or 0) or #roster
    end
    if listed == 0 then
        local okLocal, player = pcall(getPlayer)
        if okLocal then
            local okRow, row = pcall(Horde.rosterRow, player)
            if okRow and row ~= nil then roster[#roster + 1] = row end
        end
    end
    return roster, listed
end

function Horde.frameRoster()
    local stamp = Horde.frameNowMs
    if stamp == nil then return nil end
    if Horde.roster ~= nil and Horde.rosterAtMs == stamp then
        return Horde.roster, Horde.rosterListed
    end
    local roster, listed = Horde.sweepPlayers()
    Horde.roster, Horde.rosterListed, Horde.rosterAtMs = roster, listed, stamp
    return roster, listed
end

function Horde.offerLivePlayer(look, player)
    if player == nil then return end
    Horde.visit(look, player)
    if not isAlive(player) then return end
    if player.isInvisible == nil or player.isGhostMode == nil then return end
    if player:isInvisible() == true or player:isGhostMode() == true then return end
    local x, y, z = Horde.positionOf(player)
    Horde.offer(look, player, "player", x, y, z, Horde.seated(player))
end

function Horde.seated(player)
    if player == nil or player.getVehicle == nil then return false end
    return player:getVehicle() ~= nil
end

function Horde.offerListed(look, players)
    local listed = tonumber(players:size()) or 0
    for index = 0, listed - 1 do
        Horde.offerLivePlayer(look, players:get(index))
    end
    return listed
end

function Horde.offerPlayers(look)
    local roster = Horde.frameRoster()
    if roster ~= nil then
        for index = 1, #roster do
            local man = roster[index]
            if man.body ~= nil then
                Horde.visit(look, man.body)
                if man.visible == true then
                    Horde.offer(look, man.body, "player", man.x, man.y, man.z, man.seated)
                end
            end
        end
        return
    end
    local listed = 0
    if type(getOnlinePlayers) == "function" then
        local okList, players = pcall(getOnlinePlayers)
        if okList and players ~= nil and players.size ~= nil and players.get ~= nil then
            local okScan, count = pcall(Horde.offerListed, look, players)
            if okScan then listed = tonumber(count) or 0 end
        end
    end
    if listed == 0 and type(getPlayer) == "function" then
        local okLocal, player = pcall(getPlayer)
        if okLocal and player ~= nil then pcall(Horde.offerLivePlayer, look, player) end
    end
end

local actorCache, actorCacheAtMs = {}, 0

local chaseMemory = setmetatable({}, { __mode = "k" })

local nextThinkAt = setmetatable({}, { __mode = "k" })

local function refreshActorCache()

    local now = Horde.frameNowMs or getTimestampMs()
    if now < actorCacheAtMs then return end
    actorCacheAtMs = now + (Horde.actorCacheMs or 500)
    local previous = actorCache
    actorCache = {}

    Horde.preyAtMs = nil
    if Horde.zh.near2 == true then
        if not Horde.rkPass(now, actorCache) then return end
        if Horde.rosterChanged(previous, actorCache) then Horde.recallAllFar(now) end
        return
    end
    local snap = Horde.cellRows(now, Horde.actorCacheMs or 500, false)
    if snap == nil then return end
    local rows = snap.rows
    if Horde.zh.near == true then
        Horde.ownedRows(rows, snap.count, actorCache)
    else
        for index = 1, snap.count do
            local row = rows[index]
            local candidate = row.body
            if isOwnedActor(candidate) and isAlive(candidate)
                    and candidate:getCurrentSquare() ~= nil then
                actorCache[#actorCache + 1] = candidate
            end
        end
    end
    if Horde.rosterChanged(previous, actorCache) then Horde.recallAllFar(now) end
end

function Horde.fxRoster(now)
    Horde.fx.rosterAt = now + (Horde.actorCacheMs or 500)
    refreshActorCache()
    if Horde.fx.emptyOn == true then Horde.fx.rosterAt = actorCacheAtMs end
end

function Horde.fxClear()
    local fx = Horde.fx
    fx.out, fx.live = {}, false
end

function Horde.rosterChanged(previous, current)
    if #previous ~= #current then return true end
    for index = 1, #current do
        if previous[index] ~= current[index] then return true end
    end
    return false
end

function Horde.resetCell()
    Horde.cell = { rows = {}, count = 0, builtAtMs = nil, source = nil, positioned = false, builds = 0 }
end

function Horde.rebuildCell(snap, cell, now)
    local listOk, zombies = pcall(cell.getZombieList, cell)
    if not listOk or zombies == nil or zombies.size == nil or zombies.get == nil then return false end
    local sizeOk, count = pcall(zombies.size, zombies)
    if not sizeOk or type(count) ~= "number" then return false end
    local rows, kept = snap.rows, 0
    local loopEnd = count - 1
    if Horde.zh.near == true then kept, loopEnd = Horde.cellFill(rows, zombies, count), -1 end
    for index = 0, loopEnd do
        local body = zombies:get(index)
        if body ~= nil and not (ProjectALife.ForeignNpc ~= nil and ProjectALife.ForeignNpc.is(body))
                and not (ProjectALife.ForeignAllies ~= nil and ProjectALife.ForeignAllies.is(body)) then
            kept = kept + 1
            local row = rows[kept]
            if row == nil then
                row = {}
                rows[kept] = row
            end
            row.body, row.x, row.y = body, nil, nil
        end
    end
    for index = kept + 1, snap.count do rows[index] = nil end
    snap.count, snap.builtAtMs, snap.source, snap.positioned = kept, now, cell, false
    snap.listSize = count
    snap.builds = snap.builds + 1
    return true
end

function Horde.positionCell(snap)
    local rows = snap.rows
    for index = 1, snap.count do
        local row = rows[index]
        local body = row.body
        if body.getX ~= nil and body.getY ~= nil then row.x, row.y = body:getX(), body:getY() end
    end
    snap.positioned = true
end

function Horde.cellRows(now, maxAgeMs, positions)
    if type(getCell) ~= "function" or type(now) ~= "number" then return nil end
    local cellOk, cell = pcall(getCell)
    if not cellOk or cell == nil or cell.getZombieList == nil then return nil end
    local snap = Horde.cell
    local stale = snap.builtAtMs == nil or snap.source ~= cell
    if not stale then
        local age = now - snap.builtAtMs
        stale = age < -1000 or age >= (tonumber(maxAgeMs) or 0)
    end
    if stale and not Horde.rebuildCell(snap, cell, now) then return nil end
    if positions == true and snap.positioned ~= true then Horde.positionCell(snap) end
    return snap
end

function Horde.forgetBody(zombie)
    if zombie == nil or Horde.bites[zombie] ~= nil then return false end
    Horde.stopAggro(zombie)
    chaseMemory[zombie] = nil
    nextThinkAt[zombie] = nil
    Horde.sightMemo[zombie] = nil
    Horde.quietMemo[zombie] = nil
    Horde.farBeats[zombie] = nil
    Horde.farSkip[zombie] = nil
    Horde.fx.out[zombie] = nil
    Horde.lunging[zombie] = nil
    if Horde.cap ~= nil then Horde.cap.waiting[zombie], Horde.cap.invite[zombie], Horde.cap.since[zombie] = nil, nil, nil end
    if Horde.qaOn("qadeep_gone_sweep") then
        Horde.playerClaims[zombie] = nil
        if Horde.shoves[zombie] ~= nil then
            Horde.shoves[zombie] = nil
            Horde.shoveCount = math.max(0, (Horde.shoveCount or 0) - 1)
        end
    end
    if Horde.sprinting[zombie] ~= nil then Horde.dropSprint(zombie) end
    return true
end

function Horde.sweepGone(live)
    if type(live) ~= "table" then return 0 end
    local gone
    for zombie in pairs(nextThinkAt) do
        if live[zombie] == nil then
            gone = gone or {}
            gone[#gone + 1] = zombie
        end
    end
    for zombie in pairs(Horde.sightMemo) do
        if live[zombie] == nil and nextThinkAt[zombie] == nil then
            gone = gone or {}
            gone[#gone + 1] = zombie
        end
    end
    for zombie in pairs(Horde.cap.since) do
        if live[zombie] == nil and nextThinkAt[zombie] == nil then
            gone = gone or {}
            gone[#gone + 1] = zombie
        end
    end
    for zombie in pairs(Horde.farSkip) do
        if live[zombie] == nil then Horde.farSkip[zombie] = nil end
    end
    for zombie in pairs(Horde.fx.out) do
        if live[zombie] == nil then Horde.fx.out[zombie] = nil end
    end
    if Horde.qaOn("qadeep_gone_sweep") then
        for zombie in pairs(Horde.playerClaims) do
            if live[zombie] == nil and nextThinkAt[zombie] == nil then
                gone = gone or {}
                gone[#gone + 1] = zombie
            end
        end
        for zombie in pairs(Horde.shoves) do
            if live[zombie] == nil and nextThinkAt[zombie] == nil then
                gone = gone or {}
                gone[#gone + 1] = zombie
            end
        end
    end
    local more = Horde.coreOn("core_horde_sweep_more")
    if more then
        for zombie in pairs(chaseMemory) do
            if live[zombie] == nil and nextThinkAt[zombie] == nil then
                gone = gone or {}
                gone[#gone + 1] = zombie
            end
        end
        for zombie in pairs(Horde.bites) do
            if live[zombie] == nil then
                gone = gone or {}
                gone[#gone + 1] = zombie
            end
        end
        for body in pairs(Horde.quietMemo) do
            if live[body] == nil then Horde.quietMemo[body] = nil end
        end
        local stamp = Horde.frameNowMs
        if stamp == nil and type(getTimestampMs) == "function" then stamp = getTimestampMs() end
        if stamp ~= nil then
            for _, memo in pairs(Horde.sightMemo) do
                local seen = memo.seen
                if seen ~= nil then
                    for body, at in pairs(seen) do
                        if stamp - at >= Horde.seenKeepMs then seen[body] = nil end
                    end
                end
            end
        end
    end
    local dropped, done = 0, {}
    for index = 1, (gone and #gone or 0) do
        local zombie = gone[index]
        if not more or done[zombie] == nil then
            done[zombie] = true
            if more and Horde.bites[zombie] ~= nil then
                Horde.bites[zombie] = nil
                Horde.biteCount = math.max(0, (Horde.biteCount or 0) - 1)
            end
            if Horde.forgetBody(zombie) then dropped = dropped + 1 end
        end
    end
    local attack = ProjectALife.ZombieCarAttack
    if attack ~= nil and type(attack.sweepGone) == "function" and Horde.coreOn("core_car_attack_sweep") then
        dropped = dropped + attack.sweepGone(live)
    end
    return dropped
end

Horde.seenKeepMs = 30000

function Horde.idleRest(zombie)
    if Horde.perf.idle == true and Horde.fx.emptyOn == true then Horde.emptyMark(zombie) end
    if Horde.perf.idle == true and Horde.frameNowMs ~= nil then
        Horde.slowBeat(zombie, Horde.frameNowMs, Horde.farIdleMs())
    end
    return true
end

function Horde.idleBeat(zombie)
    if #actorCache > 0 or chaseMemory[zombie] ~= nil then return false end

    if Horde.sprinting[zombie] ~= nil then return false end
    if zombie == nil or zombie.getModData == nil then return true end
    local kinds = ProjectALife.BodyKind
    if kinds ~= nil and kinds.on == true and kinds.stamp ~= nil then
        local shared = kinds.fetch(zombie, true)
        if shared == nil or (shared.ALifeHold == nil and shared.ALifeChasePathX == nil) then return Horde.idleRest(zombie) end
        return false
    end
    if zombie.hasModData ~= nil and zombie:hasModData() == false then return Horde.idleRest(zombie) end
    local data = zombie:getModData()
    if type(data) ~= "table" or (data.ALifeHold == nil and data.ALifeChasePathX == nil) then return Horde.idleRest(zombie) end
    return false
end

function Horde.positionOf(body)
    if body == nil then return nil end
    local tk = Horde.tk
    local scoped = tk.zombie == body
    if scoped and tk.x ~= nil then return tk.x, tk.y, tk.z end
    local gx, gy, gz = body.getX, body.getY, body.getZ
    if gx == nil or gy == nil or gz == nil then return nil end
    local x, y, z = gx(body), gy(body), gz(body)
    if scoped then tk.x, tk.y, tk.z = x, y, z end
    return x, y, z
end

Horde.preyList = nil
Horde.preyAtMs = nil
Horde.dataMemo, Horde.dataStamp = {}, nil

function Horde.preyPos(body)
    local rows, stamp = Horde.preyList, Horde.frameNowMs
    if rows ~= nil and stamp ~= nil and Horde.preyAtMs == stamp then
        for index = 1, #rows do
            local row = rows[index]
            if row.body == body and row.x ~= nil then return row.x, row.y, row.z end
        end
    end
    return Horde.positionOf(body)
end

function Horde.actorData(actor)
    local stamp = Horde.frameNowMs
    if stamp == nil then return actor:getModData() end
    if Horde.dataStamp ~= stamp then Horde.dataMemo, Horde.dataStamp = {}, stamp end
    local known = Horde.dataMemo[actor]
    if known == nil then
        known = actor:getModData()
        Horde.dataMemo[actor] = known
    end
    return known
end

function Horde.preyRows(cache)
    local stamp = Horde.frameNowMs
    local rows = Horde.preyList
    if rows ~= nil and stamp ~= nil and Horde.preyAtMs == stamp then return rows end
    if rows == nil then rows = {}; Horde.preyList = rows end

    local kept = 0
    for index = 1, #cache do
        local candidate = cache[index]
        local cx, cy, cz = Horde.positionOf(candidate)
        if cx ~= nil then
            kept = kept + 1
            local row = rows[kept]
            if row == nil then row = {}; rows[kept] = row end
            row.body, row.x, row.y, row.z = candidate, cx, cy, cz
            row.live = isAlive(candidate) and candidate:getCurrentSquare() ~= nil
        end
    end
    for index = #rows, kept + 1, -1 do rows[index] = nil end
    Horde.rowSerial = Horde.rowSerial + 1
    Horde.preyAtMs = stamp
    return rows
end

Horde.rowGridOn = true
Horde.gridSize = 16
Horde.gridMinRows = 12
Horde.gridRings = 6
Horde.gridLimit = 10000000
Horde.rowSerial = 0
Horde.rowIndex = nil
Horde.gridOrder = {}
Horde.gridMark = {}
Horde.gridCall = 0
Horde.gridFallbacks = 0

function Horde.buildRowIndex(rows)
    local size, limit, floor = Horde.gridSize, Horde.gridLimit, math.floor
    local cells, byBody = {}, {}
    local loX, hiX, loY, hiY
    for index = 1, #rows do
        local row = rows[index]
        local x, y, body = row.x, row.y, row.body
        if type(x) ~= "number" or type(y) ~= "number" or body == nil or byBody[body] ~= nil
                or not (x > -limit and x < limit and y > -limit and y < limit) then
            return nil
        end
        byBody[body] = index
        local cx, cy = floor(x / size), floor(y / size)
        local key = cx * 2097152 + cy
        local list = cells[key]
        if list == nil then cells[key] = { index } else list[#list + 1] = index end
        if loX == nil or cx < loX then loX = cx end
        if hiX == nil or cx > hiX then hiX = cx end
        if loY == nil or cy < loY then loY = cy end
        if hiY == nil or cy > hiY then hiY = cy end
    end
    if loX == nil then return nil end
    return { serial = Horde.rowSerial, cells = cells, byBody = byBody, loX = loX, hiX = hiX, loY = loY, hiY = hiY }
end

function Horde.rowGrid(rows)
    if Horde.rowGridOn ~= true or Horde.frameNowMs == nil or rows ~= Horde.preyList then return nil end
    if #rows < Horde.gridMinRows then return nil end
    local index = Horde.rowIndex
    if index == nil or index.serial ~= Horde.rowSerial then
        index = Horde.buildRowIndex(rows) or { serial = Horde.rowSerial, off = true }
        Horde.rowIndex = index
    end
    if index.off == true then return nil end
    return index
end

function Horde.gridPoint(x, y)
    local limit = Horde.gridLimit
    return type(x) == "number" and type(y) == "number" and x > -limit and x < limit and y > -limit and y < limit
end

function Horde.cellNearest(list, rows, zombie, zx, zy, best)
    for slot = 1, #list do
        local row = rows[list[slot]]
        if row.body ~= zombie then
            local dx, dy = zx - row.x, zy - row.y
            local flat = dx * dx + dy * dy
            if flat < best then best = flat end
        end
    end
    return best
end

function Horde.gridNearest(grid, rows, zombie, zx, zy)
    local size, cells, floor = Horde.gridSize, grid.cells, math.floor
    local best = math.huge
    local cx0, cy0 = floor(zx / size), floor(zy / size)
    local far = math.max(cx0 - grid.loX, grid.hiX - cx0, cy0 - grid.loY, grid.hiY - cy0)
    local last = far
    if last > Horde.gridRings then last = Horde.gridRings end
    for ring = 0, last do
        if ring == 0 then
            local list = cells[cx0 * 2097152 + cy0]
            if list ~= nil then best = Horde.cellNearest(list, rows, zombie, zx, zy, best) end
        else
            for cx = cx0 - ring, cx0 + ring do
                local base = cx * 2097152
                local top, bottom = cells[base + cy0 - ring], cells[base + cy0 + ring]
                if top ~= nil then best = Horde.cellNearest(top, rows, zombie, zx, zy, best) end
                if bottom ~= nil then best = Horde.cellNearest(bottom, rows, zombie, zx, zy, best) end
            end
            local left, right = (cx0 - ring) * 2097152, (cx0 + ring) * 2097152
            for cy = cy0 - ring + 1, cy0 + ring - 1 do
                local west, east = cells[left + cy], cells[right + cy]
                if west ~= nil then best = Horde.cellNearest(west, rows, zombie, zx, zy, best) end
                if east ~= nil then best = Horde.cellNearest(east, rows, zombie, zx, zy, best) end
            end
        end
        local bound = ring * size
        if best <= bound * bound then return best end
    end
    if far <= last then return best end
    Horde.gridFallbacks = Horde.gridFallbacks + 1
    best = math.huge
    for index = 1, #rows do
        local row = rows[index]
        if row.body ~= zombie then
            local dx, dy = zx - row.x, zy - row.y
            local flat = dx * dx + dy * dy
            if flat < best then best = flat end
        end
    end
    return best
end

function Horde.gridWithin(grid, rows, zombie, zx, zy, reachSquared)
    local size, cells, floor = Horde.gridSize, grid.cells, math.floor
    local reach = math.sqrt(reachSquared) + 1
    local x1, x2 = floor((zx - reach) / size), floor((zx + reach) / size)
    local y1, y2 = floor((zy - reach) / size), floor((zy + reach) / size)
    if (x2 - x1 + 1) * (y2 - y1 + 1) > #rows then return nil end
    for cx = x1, x2 do
        local base = cx * 2097152
        for cy = y1, y2 do
            local list = cells[base + cy]
            if list ~= nil then
                for slot = 1, #list do
                    local row = rows[list[slot]]
                    if row.body ~= zombie then
                        local dx, dy = zx - row.x, zy - row.y
                        if dx * dx + dy * dy < reachSquared then return true end
                    end
                end
            end
        end
    end
    return false
end

function Horde.offerNear(look, rows, grid)
    local zombie, zx, zy = look.zombie, look.zx, look.zy
    local size, cells, floor = Horde.gridSize, grid.cells, math.floor
    local reach = Horde.settings.noticeTiles + 1
    local x1, x2 = floor((zx - reach) / size), floor((zx + reach) / size)
    local y1, y2 = floor((zy - reach) / size), floor((zy + reach) / size)
    if (x2 - x1 + 1) * (y2 - y1 + 1) > #rows then return false end
    local order, mark, call, count = Horde.gridOrder, Horde.gridMark, Horde.gridCall + 1, 0
    Horde.gridCall = call
    for cx = x1, x2 do
        local base = cx * 2097152
        for cy = y1, y2 do
            local list = cells[base + cy]
            if list ~= nil then
                for slot = 1, #list do
                    local at = list[slot]
                    mark[at] = call
                    count = count + 1
                    order[count] = at
                end
            end
        end
    end
    local byBody = grid.byBody
    local special = look.prey
    for kind = 1, 5 do
        if kind == 2 then special = look.hitActor
        elseif kind == 3 then special = look.claimPlayer
        elseif kind == 4 then special = look.target
        elseif kind == 5 then special = look.shooter end
        local at = special ~= nil and special ~= zombie and byBody[special] or nil
        if at ~= nil then
            Horde.visit(look, special)
            if mark[at] ~= call then
                mark[at] = call
                count = count + 1
                order[count] = at
            end
        end
    end
    for slot = #order, count + 1, -1 do order[slot] = nil end
    if count > 1 then table.sort(order) end
    local skip = Horde.perf.fastPath == true
    for slot = 1, count do
        local row = rows[order[slot]]
        local body = row.body
        if body ~= zombie and row.live then
            local dx, dy = zx - row.x, zy - row.y
            local flat = dx * dx + dy * dy
            if not (skip and row.x ~= nil and Horde.emptyOffer(look, body, flat)) then
                Horde.offer(look, body, "actor", row.x, row.y, row.z, nil, flat)
            end
        end
    end
    look.nearestFlat = Horde.gridNearest(grid, rows, zombie, zx, zy)
    return true
end

function Horde.inSight(x0, y0, z0, x1, y1, z1)
    if LosUtil == nil or type(LosUtil.lineClear) ~= "function" or type(getCell) ~= "function" then
        return nil
    end
    local okCell, cell = pcall(getCell)
    if not okCell or cell == nil then return nil end
    local ok, result = pcall(LosUtil.lineClear, cell, math.floor(x0), math.floor(y0), math.floor(z0),
        math.floor(x1), math.floor(y1), math.floor(z1), false)
    if not ok or result == nil then return nil end
    Horde.metrics.sightRays = (Horde.metrics.sightRays or 0) + 1
    local outcomes = LosUtil.TestResults
    if outcomes ~= nil and outcomes.Blocked ~= nil and type(result) ~= "string" then
        Horde.lastSightName = result == outcomes.ClearThroughClosedDoor and "ClearThroughClosedDoor" or nil
        return result ~= outcomes.Blocked and result ~= outcomes.ClearThroughClosedDoor
    end
    local name = tostring(result)
    Horde.lastSightName = name
    return name ~= "Blocked" and name ~= "ClearThroughClosedDoor"
end

function Horde.noteSense(zombie, answer, untilMs)
    if Horde.senseUntil[zombie] == nil then
        if Horde.senseCount >= Horde.sprintLimit then
            Horde.senseAnswer, Horde.senseUntil, Horde.senseCount = {}, {}, 0
        end
        Horde.senseCount = Horde.senseCount + 1
    end
    Horde.senseAnswer[zombie] = answer
    Horde.senseUntil[zombie] = untilMs
end

function Horde.present(body)
    if body == nil or not isAlive(body) then return false end
    return body.getCurrentSquare ~= nil and body:getCurrentSquare() ~= nil
end

function Horde.visit(look, body)
    if body == look.prey then look.preyVisited = true end
    if body == look.hitActor then look.hitVisited = true end
    if body == look.claimPlayer then look.claimVisited = true end
    if body == look.target then look.targetVisited = true end
    if body == look.shooter then look.shooterVisited = true end
end

function Horde.npcOutOfRange(kind, flat, fresh)
    if kind ~= "actor" or fresh ~= true then return false end
    local tiles = tonumber(Horde.settings.npcTargetTiles) or 12
    return flat >= tiles * tiles
end

function Horde.npcClearReach(reach, preyKind)
    if preyKind ~= "actor" then return reach end
    return math.min(reach, tonumber(Horde.settings.npcClearTiles) or 20)
end

function Horde.openLook(look, zombie, zx, zy, zz, now, memory, target)
    local settings = Horde.settings
    look.zombie, look.zx, look.zy, look.zz, look.now = zombie, zx, zy, zz, now
    look.count, look.actors, look.rays, look.lastSeen = 0, 0, 0, nil
    look.nearestFlat = math.huge
    look.rayBudget = tonumber(settings.senseRays) or 3
    look.halfSquared = settings.nearHalfTiles * settings.nearHalfTiles
    look.preyRow, look.freshHit, look.target = nil, false, target
    look.preyVisited, look.hitVisited, look.claimVisited = false, false, false
    look.targetVisited, look.shooterVisited = false, false

    local claim = Horde.playerClaims[zombie]
    if claim ~= nil and (now >= claim.untilMs or not Horde.present(claim.player)) then
        Horde.playerClaims[zombie] = nil
        claim = nil
    end
    look.claimPlayer = nil
    if claim ~= nil then look.claimPlayer = claim.player end
    local prey, kind, drawn, sinceMs, hitActor = nil, nil, false, now, nil
    if memory ~= nil then
        prey, kind = memory.prey, memory.kind
        sinceMs = tonumber(memory.sinceMs) or now
        drawn = memory.drawnUntilMs ~= nil and memory.drawnUntilMs > now
        if memory.provoked ~= nil and memory.provokedUntilMs ~= nil and memory.provokedUntilMs > now then
            hitActor = memory.provoked
        end
    end

    if kind == "player" and prey ~= target and prey ~= look.claimPlayer then prey = nil end
    look.prey, look.preyKind, look.drawn, look.sinceMs, look.hitActor = prey, kind, drawn, sinceMs, hitActor
    look.preyBumped = memory ~= nil and memory.bumped == true
    local reach = Horde.npcClearReach(settings.giveUpTiles, look.preyKind)
    if drawn and settings.gunfireNoticeTiles > reach then reach = settings.gunfireNoticeTiles end
    look.preyReachSquared = reach * reach

    local mark = Horde.markFor(now, zx, zy)
    look.shooter, look.markSquared, look.markUntilMs, look.markHoldMs = nil, 0, nil, nil
    look.markRow, look.memory, look.drawVerdict = mark, memory, "draw"
    if mark ~= nil then
        look.shooter, look.markSquared, look.markUntilMs = mark.shooter, mark.radiusSquared, mark.untilMs
        look.markHoldMs = mark.holdMs
    end

    look.fx, look.fy = nil, nil
    if Horde.hitOn("zvn_sight_front") then
        local fx, fy = Horde.lookVector(zombie)
        if fx ~= nil and fy ~= nil then look.fx, look.fy = fx, fy end
    end
    look.canLook = LosUtil ~= nil and type(LosUtil.lineClear) == "function" and type(getCell) == "function"
    local seen = nil
    if now < (Horde.senseUntil[zombie] or 0) then
        seen = Horde.senseAnswer[zombie]
        if seen ~= false and not Horde.present(seen) then seen = nil end
    end
    look.seen = seen
    look.memo = Horde.sightMemoFor(zombie, now)
    if mark ~= nil then look.drawVerdict = Horde.drawVerdictFor(look, memory, now) end
end

function Horde.holdsPrey(look, memory, now)
    if look.target ~= nil or look.claimPlayer ~= nil then return true end
    local prey = look.prey
    if prey == nil or look.preyKind ~= "actor" then return false end
    local rows, found = Horde.preyList, nil
    if rows == nil then return false end
    local grid = Horde.rowGrid(rows)
    if grid ~= nil then
        local at = grid.byBody[prey]
        if at ~= nil then found = rows[at] end
    else
        for index = 1, #rows do
            if rows[index].body == prey then found = rows[index] break end
        end
    end
    if found == nil or not found.live then return false end
    local dx, dy = look.zx - found.x, look.zy - found.y
    if dx * dx + dy * dy >= look.preyReachSquared then return false end
    if not look.drawn then return true end
    local memo = look.memo
    local seen = memo ~= nil and memo.seen ~= nil and memo.seen[prey] or nil
    local policy = ProjectALife.ZombieRetarget
    local keep = policy ~= nil and policy.settings.keepSeenMs or 4000
    return seen ~= nil and now - seen < keep
end

function Horde.drawVerdictFor(look, memory, now)
    local policy = ProjectALife.ZombieRetarget
    if policy == nil then return "draw" end
    local prey = memory ~= nil and memory.prey or nil
    if prey == nil then
        if look.target == nil and look.claimPlayer == nil then return "draw" end
        return "kept"
    end
    return policy.drawVerdict(memory, Horde.holdsPrey(look, memory, now), now)
end

function Horde.mayDraw(look)
    local policy = ProjectALife.ZombieRetarget
    if policy == nil then return true end
    local verdict = look.drawVerdict
    if verdict ~= nil and verdict ~= "draw" then
        policy.noteSkip(look.memory, verdict, look.markUntilMs)
        return false
    end
    if not policy.capOpen(look.markRow) then
        policy.noteCapped(look.memory, look.markRow)
        return false
    end
    return true
end

function Horde.markUsable(mark, now)
    return mark ~= nil and now < (tonumber(mark.untilMs) or 0) and isAlive(mark.shooter)
        and isOwnedActor(mark.shooter) and mark.shooter:getCurrentSquare() ~= nil
end

function Horde.markRows(now)
    local stamp = Horde.frameNowMs
    local cache = Horde.markCache
    if stamp ~= nil and cache.stamp == stamp and cache.now == now
            and cache.list == Horde.marks and cache.latest == Horde.gunfire then
        return cache
    end
    local marks, kept = Horde.marks, 0
    local rows, xs, ys = cache.marks, cache.xs, cache.ys
    for index = 1, #marks do
        local mark = marks[index]
        if Horde.markUsable(mark, now) then
            local sx, sy = Horde.positionOf(mark.shooter)
            if sx ~= nil then
                kept = kept + 1
                rows[kept], xs[kept], ys[kept] = mark, sx, sy
            end
        end
    end
    for index = #rows, kept + 1, -1 do rows[index], xs[index], ys[index] = nil, nil, nil end
    cache.count = kept
    cache.latestUsable = Horde.markUsable(Horde.gunfire, now)
    cache.stamp, cache.now, cache.list, cache.latest = stamp, now, Horde.marks, Horde.gunfire
    return cache
end

function Horde.markFor(now, zx, zy)
    local cache = Horde.markRows(now)
    local rows, xs, ys = cache.marks, cache.xs, cache.ys
    local best, bestFlat = nil, nil
    for index = 1, cache.count do
        local mark = rows[index]
        local flat = (zx - xs[index]) * (zx - xs[index]) + (zy - ys[index]) * (zy - ys[index])
        if flat < mark.radiusSquared and (bestFlat == nil or flat < bestFlat) then
            best, bestFlat = mark, flat
        end
    end
    if best ~= nil then return best end
    if cache.latestUsable then return Horde.gunfire end
    return nil
end

function Horde.quietScales(quiet, body)
    local stamp = Horde.frameNowMs
    if stamp == nil then return quiet.noticeScale(body), quiet.senseScale(body) end
    local row = Horde.quietMemo[body]
    if row == nil then
        row = {}
        Horde.quietMemo[body] = row
    end
    if row.stamp ~= stamp then
        row.stamp = stamp
        row.hush, row.hear = quiet.noticeScale(body), quiet.senseScale(body)
    end
    return row.hush, row.hear
end

function Horde.markReaches(now, zx, zy)
    local cache = Horde.markRows(now)
    local rows, xs, ys = cache.marks, cache.xs, cache.ys
    for index = 1, cache.count do
        local dx, dy = zx - xs[index], zy - ys[index]
        if dx * dx + dy * dy < rows[index].radiusSquared then return true end
    end
    return false
end

function Horde.markLive(now)
    local marks = Horde.marks
    for index = 1, #marks do
        if now < (tonumber(marks[index].untilMs) or 0) then return true end
    end
    local latest = Horde.gunfire
    return latest ~= nil and now < (tonumber(latest.untilMs) or 0)
end

function Horde.sightMemoFor(zombie, now)
    local memo = Horde.sightMemo[zombie]
    if memo == nil then
        memo = { untilMs = 0, answers = setmetatable({}, Horde.weakKeys()), seen = setmetatable({}, Horde.weakKeys()) }
        Horde.sightMemo[zombie] = memo
    end
    if now >= memo.untilMs or now < memo.untilMs - 5000 then
        memo.answers = setmetatable({}, Horde.weakKeys())
        memo.untilMs = now + (tonumber(Horde.settings.senseRetryMs) or 1000)
    end
    return memo
end

function Horde.carBanned(zombie, body, now)
    local attack = ProjectALife.ZombieCarAttack
    if attack == nil or (attack.banCount or 0) <= 0 or type(attack.banned) ~= "function" then return false end
    return attack.banned(zombie, body, now) == true
end

function Horde.offer(look, body, kind, x, y, z, seated, flat)
    if body == nil or x == nil or body == look.zombie then return nil end
    if kind == "actor" and Horde.carBanned(look.zombie, body, look.now) then return nil end
    local settings = Horde.settings
    if math.abs(look.zz - z) >= settings.floorBand then return nil end
    if flat == nil then
        local dx, dy = look.zx - x, look.zy - y
        flat = dx * dx + dy * dy
    end
    local isPrey = body == look.prey
    local hit = body == look.hitActor or body == look.claimPlayer
    local spotted = body == look.target
    local named = body == look.shooter and flat < look.markSquared
    if named and body ~= look.prey and not Horde.mayDraw(look) then named = false end
    if Horde.npcOutOfRange(kind, flat, not (isPrey or hit or spotted or named))
            and not Horde.frontSees(look, x, y, flat) then return nil end
    local giveUp = settings.giveUpTiles * settings.giveUpTiles
    local notice = settings.noticeTiles * settings.noticeTiles
    if flat >= notice and not isPrey and not hit and not spotted and not named then return nil end
    local quiet = kind == "actor" and ProjectALife.SneakProfile or nil
    local hush, hear = 1, 1
    if quiet ~= nil then
        hush, hear = Horde.quietScales(quiet, body)
        notice = notice * hush * hush
    end
    if not ((isPrey and flat < look.preyReachSquared) or ((hit or spotted) and flat < giveUp)
            or named or flat < notice) then
        return nil
    end

    if kind == "actor" then look.actors = look.actors + 1 end

    local aware, source = nil, "sight"
    if spotted then aware, source = settings.awareSpotted, "spotted"
    elseif hit then aware, source = settings.awareSeen, "hit"
    elseif isPrey and not look.drawn then aware, source = settings.awareSeen, "prey"
    elseif named then
        source = "named"
        if flat >= notice then aware = settings.awareNamed end
    elseif isPrey then aware, source = settings.awareNamed, "drawn" end
    local lo = Horde.senseLo(kind, flat, hear, body, look.now)
    if source == "named" and lo < settings.awareNamed then lo = settings.awareNamed end
    local rem = 0
    local memo = look.memo
    if memo ~= nil and memo.seen ~= nil then
        local stamp = memo.seen[body]
        if stamp ~= nil and look.now - stamp < settings.rememberMs then rem = settings.awareRemembered end
    end
    if rem < lo then rem = lo end
    if aware == nil and kind == "actor" and Horde.touchSense(look, body, flat) then aware, source = settings.awareSeen, "touch" end
    if aware == nil then
        local known = nil
        if look.memo ~= nil then known = look.memo.answers[body] end
        if not look.canLook or body == look.seen or known == true then
            aware, source = settings.awareSeen, "sight"
        elseif known == false then
            aware = rem
        end
    end
    if aware ~= nil and aware <= 0 then return nil end
    local weight = 1
    if hit then weight = weight * settings.hitWeight end
    if isPrey then weight = weight * settings.preyWeight end
    if seated == true then weight = weight * settings.vehicleWeight end
    local count = look.count + 1
    local row = Horde.picks[count]
    if row == nil then
        row = {}
        Horde.picks[count] = row
    end
    look.count = count
    row.body, row.kind, row.x, row.y, row.z, row.flat = body, kind, x, y, z, flat
    row.prey, row.hit, row.source, row.lo, row.out = isPrey, hit, source, lo, false
    row.rem = rem
    row.seated = seated == true
    row.near = 1 / (1 + flat / look.halfSquared)
    row.weight = weight
    if aware ~= nil then
        row.resolved, row.aware, row.score = true, aware, row.near * aware * weight
    else
        row.resolved, row.aware, row.score = false, nil, nil
    end
    if isPrey then look.preyRow = row end
    if hit and not isPrey then look.freshHit = true end
    return row
end

function Horde.offerTied(look, body, kind)
    Horde.visit(look, body)
    if not Horde.present(body) then return end
    if kind == "actor" and not isOwnedActor(body) then return end
    local seated = false
    if kind == "player" then seated = Horde.seated(body) end
    local x, y, z = Horde.positionOf(body)
    Horde.offer(look, body, kind, x, y, z, seated)
end

-- True when Horde.offer would come back empty for this NPC row: beyond notice range and none of the bodies the
-- offer lets past that range. The car ban check the offer starts with still runs while a ban is live.
function Horde.emptyOffer(look, body, flat)
    local notice = Horde.settings.noticeTiles
    if flat < notice * notice or body == look.prey or body == look.hitActor or body == look.claimPlayer
            or body == look.target or body == look.shooter then return false end
    local attack = ProjectALife.ZombieCarAttack
    if attack ~= nil and (attack.banCount or 0) > 0 then Horde.carBanned(look.zombie, body, look.now) end
    return true
end

function Horde.offerActors(look, rows)
    local grid = Horde.rowGrid(rows)
    if grid ~= nil and Horde.gridPoint(look.zx, look.zy) and Horde.offerNear(look, rows, grid) then return end
    local skip = Horde.perf.fastPath == true
    for index = 1, #rows do
        local row = rows[index]
        local body = row.body
        if body ~= look.zombie then
            local dx, dy = look.zx - row.x, look.zy - row.y
            local flat = dx * dx + dy * dy
            if flat < look.nearestFlat then look.nearestFlat = flat end
            Horde.visit(look, body)
            if row.live and not (skip and row.x ~= nil and Horde.emptyOffer(look, body, flat)) then
                Horde.offer(look, body, "actor", row.x, row.y, row.z, nil, flat)
            end
        end
    end
end

function Horde.rowValue(row)
    if row.resolved then return row.score end
    return row.near * Horde.settings.awareSeen * row.weight
end

function Horde.fairOn()
    local lab = ProjectALife.Experiments
    if Horde.zh.near == true then return Horde.hitOn("target_fair") end
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("target_fair") == true
end

function Horde.npcAudible(body, now)
    if body == nil then return false end
    if now ~= nil then
        if Horde.audNow ~= now then Horde.audNow, Horde.audMemo = now, {} end
        local hit = Horde.audMemo[body]
        if hit ~= nil then return hit end
        hit = Horde.npcAudibleRaw(body, now)
        Horde.audMemo[body] = hit
        return hit
    end
    return Horde.npcAudibleRaw(body, now)
end

function Horde.npcAudibleRaw(body, now)
    if type(body.isMoving) == "function" and body:isMoving() == true then return true end
    if now == nil then return false end
    local data = Horde.dataOf(body)
    local shot = data ~= nil and tonumber(data.ProjectALifeLastShotAtMs) or nil
    if shot ~= nil and now - shot <= (Horde.settings.npcHeardShotMs or 3000) then return true end
    return Horde.heardMark(body, now) ~= nil
end

function Horde.senseLo(kind, flat, hear, body, now)
    local settings = Horde.settings
    local tiles = settings.senseTiles
    if kind == "actor" and flat > (tiles * hear) ^ 2 and not Horde.npcAudible(body, now) then kind = "quiet" end
    if kind == "actor" and Horde.fairOn() then tiles = math.max(tiles, settings.npcHearTiles or 10) end
    local sense = tiles * hear
    if flat <= sense * sense then return settings.awareSensed end
    return 0
end

function Horde.ranksAbove(a, av, b, bv)
    if av ~= bv then return av > bv end
    if a.kind ~= b.kind and Horde.fairOn() then return a.kind == "actor" end
    if (a.source == "spotted") ~= (b.source == "spotted") then return a.source == "spotted" end
    if a.kind ~= b.kind then return a.kind == "actor" end
    return a.prey == true and b.prey ~= true
end

function Horde.beatsRest(look, row, value, skip)
    local picks = Horde.picks
    for index = 1, look.count do
        local other = picks[index]
        if other ~= row and other ~= skip and not other.out
                and not Horde.ranksAbove(row, value, other, Horde.rowValue(other)) then
            return false
        end
    end
    return true
end

function Horde.settleSight(row, aware)
    row.resolved, row.aware = true, aware
    row.score = row.near * aware * row.weight
    row.out = aware <= 0
end

function Horde.lookAt(look, row, floor, skip)
    local sensed = row.near * row.lo * row.weight
    if sensed > 0 and sensed >= floor and row.source ~= "named"
            and Horde.beatsRest(look, row, sensed, skip) then
        return Horde.settleSight(row, row.lo)
    end
    if look.rays >= look.rayBudget then return Horde.settleSight(row, row.rem) end
    if Horde.rayStamp ~= Horde.frameNowMs then Horde.rayStamp, Horde.rayCount = Horde.frameNowMs, 0 end
    if Horde.rayCount >= Horde.settings.rayFrameCap then
        Horde.metrics.rayCapped = (Horde.metrics.rayCapped or 0) + 1
        return Horde.settleSight(row, row.rem)
    end
    Horde.rayCount = Horde.rayCount + 1
    if Horde.rayCount > (Horde.metrics.rayPeak or 0) then Horde.metrics.rayPeak = Horde.rayCount end
    look.rays = look.rays + 1
    if Horde.inSight(look.zx, look.zy, look.zz, row.x, row.y, row.z) == false then
        Horde.metrics.sightRefused = (Horde.metrics.sightRefused or 0) + 1
        if look.fx ~= nil then
            local okKind, refusal = pcall(Horde.refusalKind, look, row)
            Horde.noteReason("sightRefusedBy", okKind and refusal or "error")
        end
        if look.memo ~= nil then look.memo.answers[row.body] = false end
        if row.rem > row.lo then Horde.metrics.sightHeld = (Horde.metrics.sightHeld or 0) + 1 end
        return Horde.settleSight(row, row.rem)
    end
    if look.memo ~= nil then
        look.memo.answers[row.body] = true
        if look.memo.seen ~= nil then look.memo.seen[row.body] = look.now end
    end
    look.lastSeen = row.body
    row.source = "sight"
    return Horde.settleSight(row, Horde.settings.awareSeen)
end

function Horde.bestPick(look, floor, skip, onlyHits)
    local picks = Horde.picks
    while true do
        local top, topValue = nil, nil
        for index = 1, look.count do
            local row = picks[index]
            if row ~= skip and not row.out and (not onlyHits or row.hit) then
                local value = Horde.rowValue(row)
                if value >= floor and (top == nil or Horde.ranksAbove(row, value, top, topValue)) then
                    top, topValue = row, value
                end
            end
        end
        if top == nil or top.resolved then return top end
        Horde.lookAt(look, top, floor, skip)
    end
end

Horde.targetFields = { "npc", "player", "none", "acquireNpc", "acquirePlayer",
    "playerCloser", "playerNpcsBlind", "playerSpotted" }

function Horde.tallyField(field)
    local now = Horde.frameNowMs or getTimestampMs()
    local stats = Horde.targetStats
    if stats == nil then
        stats = { startMs = now, cur = {}, last = {}, total = {} }
        Horde.targetStats = stats
    end
    if now - stats.startMs >= 60000 then
        stats.last, stats.cur, stats.startMs = stats.cur, {}, now
    end
    stats.cur[field] = (stats.cur[field] or 0) + 1
    stats.total[field] = (stats.total[field] or 0) + 1
end

function Horde.tally(choice, memory)
    local look = Horde.look
    if (look.actors or 0) <= 0 then return end
    local kind = choice.kind
    if kind == "actor" then
        Horde.tallyField("npc")
        if memory == nil or memory.prey ~= choice.body then Horde.tallyField("acquireNpc") end
    elseif kind == "player" then
        Horde.tallyField("player")
        if memory == nil or memory.prey ~= choice.body then Horde.tallyField("acquirePlayer") end
        if look.target ~= nil and look.target == choice.body then Horde.tallyField("playerSpotted") end
        local live, picks = 0, Horde.picks
        for index = 1, look.count do
            local row = picks[index]
            if row.kind == "actor" and not row.out then live = live + 1 end
        end
        if live == 0 then Horde.tallyField("playerNpcsBlind") else Horde.tallyField("playerCloser") end
    else
        Horde.tallyField("none")
    end
end

function Horde.targetText(window)
    local parts, fields = {}, Horde.targetFields
    for index = 1, #fields do
        parts[#parts + 1] = fields[index] .. "=" .. tostring(window[fields[index]] or 0)
    end
    return table.concat(parts, " ")
end

function Horde.targetLine()
    local stats = Horde.targetStats
    if stats == nil then return "[ALIFE-QA] HordeTargets: no contested zombie thinks yet" end
    local now = Horde.frameNowMs or getTimestampMs()
    if now - stats.startMs >= 60000 then
        stats.last, stats.cur, stats.startMs = stats.cur, {}, now
    end
    return "[ALIFE-QA] HordeTargets: lastMinute{" .. Horde.targetText(stats.last)
        .. "} thisMinute{" .. Horde.targetText(stats.cur)
        .. "} total{" .. Horde.targetText(stats.total)
        .. "} rays=" .. tostring(Horde.metrics.sightRays or 0)
        .. " blocked=" .. tostring(Horde.metrics.sightRefused or 0)
        .. " rayCapped=" .. tostring(Horde.metrics.rayCapped or 0)
        .. " rayPeak=" .. tostring(Horde.metrics.rayPeak or 0)
        .. " held=" .. tostring(Horde.metrics.sightHeld or 0)
        .. " marks=" .. tostring(#Horde.marks)
        .. " meleeNoise=" .. tostring(Horde.metrics.meleeNoise or 0)
end

function Horde.preyScore(look, prey)
    if not prey.resolved then Horde.lookAt(look, prey, math.huge, nil) end
    return prey.score
end

Horde.commit = { tiles = 12, stealTiles = 1.5, stealFromTiles = 3, vanillaCycleMs = 1280, stockIntervalMs = 3000,
    poseSpreadMs = 400 }

function Horde.commitKeeps(look, prey)
    if prey.kind ~= "actor" or not Horde.hitOn("combat4_prey_commit") then return false end
    local rules = Horde.commit
    if prey.flat > rules.tiles * rules.tiles or prey.flat <= Horde.settings.contactRangeSquared then return false end
    Horde.preyScore(look, prey)
    if prey.out == true or (tonumber(prey.score) or 0) <= 0 then return false end
    do
        local picks, steal = Horde.picks, rules.stealTiles * rules.stealTiles
        local far = prey.flat > rules.stealFromTiles * rules.stealFromTiles
        for index = 1, look.count do
            local row = picks[index]
            if row ~= prey and row.flat <= steal and row.out ~= true and (far or row.kind == "player") then return false end
        end
    end
    Horde.metrics.committed = (Horde.metrics.committed or 0) + 1
    return true
end

function Horde.decide(look, choice, now)
    local settings = Horde.settings
    local prey = look.preyRow
    local pick, reason = nil, nil
    if prey ~= nil and not look.freshHit and Horde.commitKeeps(look, prey) then
        pick, reason = prey, "commit"
    elseif prey == nil then
        pick = Horde.bestPick(look, 0, nil, false)
    elseif prey.flat <= settings.contactRangeSquared then
        local held = Horde.preyScore(look, prey)
        pick = Horde.bestPick(look, held, prey, true)
        if pick == nil or not Horde.ranksAbove(pick, pick.score, prey, held) then
            pick, reason = prey, "contact"
        end
    elseif look.freshHit then
        pick = Horde.bestPick(look, 0, nil, false)
    elseif now - look.sinceMs < settings.preyHoldMs then
        pick, reason = prey, "hold"
    else
        pick = Horde.bestPick(look, Horde.preyScore(look, prey) * settings.switchRatio, prey, false)
        if pick == nil then pick, reason = prey, "keep" end
    end
    if pick ~= nil and reason == nil and pick ~= prey then
        local dir = ProjectALife.ZombieDir
        if dir ~= nil and dir.flipHeld(look, prey, pick) then pick, reason = prey, "keep" end
    end
    if pick == nil then return end
    if reason == nil then
        if pick == prey then reason = "keep"
        elseif pick.hit then reason = "hit"
        elseif prey == nil then reason = "new"
        else reason = "switch" end
    end
    if not (pick == prey and look.preyBumped and now - look.sinceMs < settings.preyHoldMs)
            and Horde.outOfReach(look, pick) then
        local bumped = Horde.bumpPick(look, pick)
        if bumped ~= nil then
            pick, reason = bumped, "bump"
            Horde.metrics.bumped = (Horde.metrics.bumped or 0) + 1
        end
    end
    choice.kind, choice.body, choice.reason, choice.row = pick.kind, pick.body, reason, pick
end

function Horde.outOfReach(look, pick)
    local settings = Horde.settings
    if pick.seated then return true end
    if pick.flat > settings.contactRangeSquared then return true end
    return pick.kind == "actor" and not Horde.mouthReaches(look.zombie, pick.body)
end

function Horde.bumpPick(look, pick)
    local settings = Horde.settings
    local picks, reach = Horde.picks, settings.contactRangeSquared
    local best, bestValue = nil, nil
    for index = 1, look.count do
        local row = picks[index]
        if row ~= pick and not row.out and row.flat <= reach and row.kind == "actor" then
            local value = row.near * settings.awareSeen * row.weight
            if (best == nil or Horde.ranksAbove(row, value, best, bestValue))
                    and Horde.mouthReaches(look.zombie, row.body) then
                best, bestValue = row, value
            end
        end
    end
    if best ~= nil and not (best.resolved and best.aware >= settings.awareSeen) then
        Horde.settleSight(best, settings.awareSeen)
    end
    return best
end

function Horde.choosePrey(zombie, now, rows, memory, target)
    local quick
    if target ~= nil and Horde.zh.near2 == true then quick = Horde.zhPlayer(zombie, now, rows, memory, target)
    else quick = Horde.zhRecall(zombie, now, rows, memory, target ~= nil) end
    if quick ~= nil then return quick end
    local choice, look = Horde.choice, Horde.look
    choice.kind, choice.body, choice.reason, choice.row = "none", nil, "none", nil
    local zx, zy, zz = Horde.positionOf(zombie)
    if zx == nil then return choice end
    Horde.openLook(look, zombie, zx, zy, zz, now, memory, target)
    if rows ~= nil then Horde.offerActors(look, rows) end

    if look.drawn and look.prey ~= nil and look.preyKind == "actor" and not look.preyVisited then
        Horde.offerTied(look, look.prey, "actor")
    end
    if look.hitActor ~= nil and not look.hitVisited then Horde.offerTied(look, look.hitActor, "actor") end
    if look.shooter ~= nil and not look.shooterVisited then Horde.offerTied(look, look.shooter, "actor") end
    if look.actors == 0 and look.claimPlayer == nil then return choice end
    Horde.offerPlayers(look)
    if look.claimPlayer ~= nil and not look.claimVisited then Horde.offerTied(look, look.claimPlayer, "player") end
    if look.target ~= nil and not look.targetVisited then Horde.offerTied(look, look.target, "player") end
    Horde.decide(look, choice, now)
    if look.rays > 0 then
        Horde.noteSense(zombie, look.lastSeen or false, now + (tonumber(Horde.settings.senseRetryMs) or 1000))
    end
    return choice
end

function Horde.remember(zombie, memory, body, kind, drawnUntil, now, bumped)
    if memory == nil then
        memory = { sinceMs = now }
        chaseMemory[zombie] = memory
    elseif memory.prey ~= body then
        if memory.prey ~= nil then
            Horde.metrics.switched = (Horde.metrics.switched or 0) + 1
            local dir = ProjectALife.ZombieDir
            if dir ~= nil then pcall(dir.noteSwitch, zombie, memory.prey, body, now - (tonumber(memory.sinceMs) or now)) end
        end
        local alert = memory.kind == "actor" and kind == "actor" and Horde.hitOn("combat4_prey_commit")
        Horde.bandOut(memory, now)
        memory.sinceMs = now
        memory.noticeSkip, memory.firstBiteAt = alert or nil, nil
    end
    if memory.prey ~= body then memory.bumped = bumped == true end
    memory.prey, memory.kind, memory.drawnUntilMs = body, kind, drawnUntil
    if kind == "actor" then Horde.updateAggro(zombie, memory, now)
    else Horde.stopAggro(zombie) end
    return memory
end

function Horde.stopAggro(zombie)
    local memory = chaseMemory[zombie]
    if memory == nil or memory.aggroHandle == nil then return false end
    local policy = ProjectALife.AudioPolicy
    if policy ~= nil then
        policy.stopNamed(memory.aggroEmitter, memory.aggroHandle, memory.aggroName, true)
        policy.forgetLoop(memory.aggroEmitter, memory.aggroName)
    end
    memory.aggroHandle, memory.aggroEmitter, memory.aggroName, memory.aggroUntilMs = nil, nil, nil, nil
    return true
end

function Horde.updateAggro(zombie, memory, now)
    if not Horde.steerOk(zombie) then return end
    local policy = ProjectALife.AudioPolicy
    if policy == nil or type(policy.playZombieAggro) ~= "function" then return end
    if memory.aggroHandle ~= nil then
        if now < memory.aggroUntilMs then
            local emitter = memory.aggroEmitter
            if type(emitter.setPos) == "function" then
                local movedAt = memory.aggroPosAtMs
                if Horde.perf.perf6 ~= true or movedAt == nil or now < movedAt or now - movedAt >= 250 then
                    memory.aggroPosAtMs = now
                    emitter:setPos(zombie:getX(), zombie:getY(), zombie:getZ())
                end
            end
            return
        end
        Horde.stopAggro(zombie)
    end
    if now >= (memory.aggroAtMs or -1e12) and now - (memory.aggroAtMs or -1e12) < 6000 then return end
    memory.aggroAtMs = now
    local handle, emitter, name = policy.playZombieAggro(zombie)
    if handle == nil then return end
    memory.aggroHandle, memory.aggroEmitter, memory.aggroName = handle, emitter, name
    memory.aggroUntilMs = now + 1400
    memory.aggroPosAtMs = now
end

function Horde.applyBiteDamage(actor, zombie, timestamp)
    if not isAlive(actor) then return false, "actor_dead" end
    local dataOk, data = pcall(function() return actor:getModData() end)
    if not dataOk or type(data) ~= "table" then return false, "actor_data_missing" end
    if Horde.loadGraced(actor, data) then return false, "load_grace" end

    local now = tonumber(timestamp) or getTimestampMs()

    local biterOk, biterData = pcall(function() return zombie:getModData() end)
    biterOk = biterOk and type(biterData) == "table"
    if biterOk then
        if now < (tonumber(biterData.ProjectALifeNextBiteAtMs) or 0) then
            return false, "bite_cooldown"
        end
    elseif now < (tonumber(data.ProjectALifeNextZombieDamageAtMs) or 0) then

        return false, "bite_cooldown"
    end

    local slots = data.ProjectALifeBiterSlots
    if type(slots) ~= "table" then slots = {} end
    local live = 0
    for key, untilMs in pairs(slots) do
        if type(untilMs) == "number" and now < untilMs then
            live = live + 1
        else
            slots[key] = nil
        end
    end
    if live >= (tonumber(Horde.settings.maximumBiters) or 3) then
        return false, "bite_crowded"
    end

    local healthOk, health = pcall(function()
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil and type(simulation.trueHealth) == "function" then
            return simulation.trueHealth(actor)
        end
        return actor:getHealth()
    end)
    health = healthOk and tonumber(health) or nil
    if health == nil or health <= 0 then return false, "actor_dead" end

    local maximum = tonumber(data.ProjectALifeMaximumHealth)
    if maximum == nil or maximum <= 0 then

        local settings = ProjectALife.BehaviorSettings
        local standard = tonumber(settings and settings.combat
            and settings.combat.standardHealth) or 50
        local simulation = ProjectALife.ShellSimulation
        local scale = simulation and simulation.healthScale() or 1
        maximum = math.max(math.max(0.1, health), standard * scale)
        data.ProjectALifeMaximumHealth = maximum
    end
    local damage = maximum * Horde.woundFraction()
    local tuned = ProjectALife.NpcHealth
    if tuned ~= nil and type(tuned.biteScale) == "function" then
        local ok, scale = pcall(tuned.biteScale, data)
        if ok and tonumber(scale) ~= nil then damage = damage * tonumber(scale) end
    end
    local companions = ProjectALife.Companions
    if companions ~= nil and type(companions.biteDamageScale) == "function" then
        local ok, scale = pcall(companions.biteDamageScale, actor)
        if ok and tonumber(scale) ~= nil then damage = damage * tonumber(scale) end
    end
    local rolled = Horde.parityWound(actor, zombie)
    local strike = nil
    if rolled ~= "none" then strike = Horde.armorStrike(actor, zombie, damage, rolled) end
    local blocked = strike ~= nil and strike.outcome == "blocked"
    if strike ~= nil then damage = strike.damage end
    if rolled ~= "none" and not blocked then damage = Horde.woundFloor(damage, maximum) end
    local remaining = math.max(0, health - math.max(0.01, damage))
    if rolled == "none" then remaining = health end

    if biterOk then
        biterData.ProjectALifeNextBiteAtMs = now + Horde.settings.damageCooldownMs
    end

    local slotKey
    pcall(function()
        local mine = zombie:getModData()
        if type(mine) ~= "table" then return end
        slotKey = mine.ProjectALifeBiterKey
        if slotKey == nil then
            slotKey = tostring(now) .. ":" .. tostring(math.floor(zombie:getX() * 8))
                .. ":" .. tostring(math.floor(zombie:getY() * 8))
            mine.ProjectALifeBiterKey = slotKey
        end
    end)
    slots[slotKey or tostring(zombie)] = now + Horde.settings.damageCooldownMs
    data.ProjectALifeBiterSlots = slots
    data.ProjectALifeNextZombieDamageAtMs = now + Horde.settings.damageCooldownMs
    if blocked then
        Horde.metrics.armorBlocked = (Horde.metrics.armorBlocked or 0) + 1
        return true, health, "blocked"
    end
    if rolled == "none" then
        Horde.metrics.grazed = (Horde.metrics.grazed or 0) + 1
        Horde.noteReason("wounds", "none")
        return true, health, "grazed"
    end
    data.ProjectALifeLastHealth = remaining
    local hint = nil
    if Horde.hitOn("zt_scratch_first") then
        local open = Horde.bites[zombie]
        if open ~= nil and open.low ~= true and type(ZombRand) == "function" then
            hint = Horde.woundForAttack(open.kind, open.claw, ZombRand(100))
        end
    end
    if rolled ~= nil then hint = rolled end
    local wound = Horde.woundAndInfect(actor, data, remaining, strike ~= nil and strike.kind or nil, hint, zombie)
    if wound == "graze" and Horde.hitOn("companion_armor_wounds") then
        Horde.markWound(actor, zombie, remaining, maximum, now, true)
    else
        Horde.markWound(actor, zombie, remaining, maximum, now)
    end

    local relayed = Horde.relayDamage(actor, zombie, math.max(0.01, damage), maximum, data.ProjectALifeLastWound, health)
    if relayed ~= nil then return true, relayed, "relayed" end
    local applied = pcall(function()
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(actor, remaining)
        else actor:setHealth(remaining) end
    end)
    if not applied then return false, "health_write_failed" end
    Interop.hit(actor, zombie, health - remaining)
    Horde.metrics.damaged = Horde.metrics.damaged + 1
    if remaining <= 0 then
        local dying = ProjectALife.DeathAnim
        local pair = { zombie = "eaten" }
        pcall(function()
            if actor:isCrawling() == true or ProjectALife.Animations.bodyDown(actor) then pair.zombie = "crawl" end
        end)
        local took = dying ~= nil and type(dying.take) == "function" and dying.take(actor, zombie, "zombie", pair)
        if not took then pcall(function() actor:Kill(zombie) end) end
        Horde.reportDeath(actor)
    end
    return true, remaining
end

-- row zbite_owner_relay: an NPC run by another client takes zombie damage on the server
function Horde.foreignVictim(actor)
    if not Horde.hitOn("zbite_owner_relay") then return false end
    local executor = ProjectALife.Executor
    if executor == nil or type(executor.foreignShell) ~= "function" or type(executor.relayZombieDamage) ~= "function" then
        return false
    end
    local ok, foreign = pcall(executor.foreignShell, actor)
    return ok and foreign == true
end

function Horde.relayDamage(actor, zombie, damage, maximum, kind, health)
    if not Horde.foreignVictim(actor) then return nil end
    local pool = tonumber(maximum) or 0
    if pool <= 0 then pool = math.max(0.01, tonumber(health) or 1) end
    local ok, sent, why = pcall(ProjectALife.Executor.relayZombieDamage, actor, zombie, (tonumber(damage) or 0) / pool, kind, false)
    if ok and sent == true then
        Horde.metrics.relayed = (Horde.metrics.relayed or 0) + 1
    else
        Horde.noteReason("relayMisses", ok and why or "error")
    end
    return math.max(0.01, (tonumber(health) or 0) - (tonumber(damage) or 0))
end

function Horde.relayDrag(actor, drag)
    if not Horde.foreignVictim(actor) then return false end
    local ok, sent, why = pcall(ProjectALife.Executor.relayZombieDamage, actor, drag.zombie or actor, 1, "killed", true)
    if ok and sent == true then
        Horde.metrics.dragRelayed = (Horde.metrics.dragRelayed or 0) + 1
    else
        Horde.noteReason("relayMisses", ok and why or "error")
    end
    return true
end

function Horde.relayDrags(now)
    for actor, drag in pairs(Horde.dragging) do
        if now >= drag.killAtMs and isAlive(actor)
                and not (Horde.coreOn("core_drag_offworld") and Horde.offWorld(actor))
                and Horde.relayDrag(actor, drag) then
            Horde.dragging[actor] = nil
            Horde.clearDrag(actor)
        end
    end
end

-- rows zbite_start_band / zdmg_moving_reach: start past the 0.72 tile start on an NPC that keeps moving
Horde.band = setmetatable({}, { __mode = "k" })
Horde.bandMoveSquared = 0.0025
Horde.bandMovedMs = 600
Horde.zdmg = { movingReachTiles = 1.3, movingLandSlack = 0.1, woundFloor = 0.085 }

function Horde.bandTop()
    local land = Horde.vanilla.landTiles
    if not Horde.hitOn("zdmg_moving_reach") then return land, false end
    return math.max(land, tonumber(Horde.zdmg.movingReachTiles) or land), true
end

function Horde.bandStart(zombie, actor, distance)
    local rules = Horde.vanilla
    local top, moving = Horde.bandTop()
    if distance <= rules.startTiles * rules.startTiles or distance > top * top then
        Horde.band[zombie] = nil
        return false
    end
    if not moving and not Horde.hitOn("zbite_start_band") then return false end
    local now = Horde.frameNowMs or getTimestampMs()
    local okPos, ax, ay = pcall(Horde.bodyXy, actor)
    if not okPos or ax == nil then return false end
    local state = Horde.band[zombie]
    if state == nil or state.actor ~= actor then
        state = { actor = actor, since = now, x = ax, y = ay }
        Horde.band[zombie] = state
        if not moving then return false end
    end
    local dx, dy = ax - state.x, ay - state.y
    if dx * dx + dy * dy >= Horde.bandMoveSquared then state.movedAt = now end
    state.x, state.y = ax, ay
    if moving then return Horde.movingStart(state, actor, now) end
    if now - state.since < (tonumber(Horde.settings.contactGraceMs) or 400) then return false end
    if state.movedAt == nil or now - state.movedAt > Horde.bandMovedMs then return false end
    Horde.metrics.bandStarts = (Horde.metrics.bandStarts or 0) + 1
    return true
end

-- row zdmg_moving_reach: walking now or moved in the last 0.6 s; a standing NPC keeps the 0.72 tile start
function Horde.movingStart(state, actor, now)
    state.moving = nil
    local walking = Horde.passingVictim(actor)
    if not walking and (state.movedAt == nil or now - state.movedAt > Horde.bandMovedMs) then return false end
    state.moving, state.movingAt = true, now
    Horde.metrics.movingStarts = (Horde.metrics.movingStarts or 0) + 1
    return true
end

-- a bite started from the moving reach lands within that reach plus a small slack
function Horde.markMovingBite(zombie, actor, now)
    local bite = Horde.bites[zombie]
    if bite == nil then return false end
    bite.movingLandSquared = nil
    local state = Horde.band[zombie]
    if state == nil or state.actor ~= actor or state.moving ~= true then return false end
    state.moving = nil
    if (tonumber(now) or 0) - (tonumber(state.movingAt) or 0) > Horde.bandMovedMs then return false end
    local tiles = (tonumber(Horde.zdmg.movingReachTiles) or 1.3) + Horde.zdmg.movingLandSlack
    bite.movingLandSquared = tiles * tiles
    return true
end

function Horde.movingLand(bite, reach)
    local wide = bite ~= nil and tonumber(bite.movingLandSquared) or nil
    if wide == nil or wide <= reach or not Horde.hitOn("zdmg_moving_reach") then return reach end
    return wide
end

function Horde.bodyXy(body)
    return body:getX(), body:getY()
end

-- row zdmg_grace_stamped_only: the load grace needs the hydrate stamp (as Health.invulnerable on the server)
function Horde.loadGraced(actor, data)
    local safe = ProjectALife.LoadSafe
    if safe == nil then return false end
    if data.ProjectALifeLoadSafeAtMs == nil and Horde.hitOn("zdmg_grace_stamped_only") then
        Horde.metrics.graceSkipped = (Horde.metrics.graceSkipped or 0) + 1
        return false
    end
    return safe.graced(actor, data)
end

-- row zdmg_wound_floor: a landed wound costs at least woundFloor of the pool; a zero woundFraction is kept
function Horde.woundFloor(damage, maximum)
    if not Horde.hitOn("zdmg_wound_floor") or (tonumber(Horde.woundFraction()) or 0) <= 0 then return damage end
    local floor = (tonumber(maximum) or 0) * (tonumber(Horde.zdmg.woundFloor) or 0)
    if damage >= floor then return damage end
    Horde.metrics.floored = (Horde.metrics.floored or 0) + 1
    return floor
end

-- row zdmg_stale_bump: a bite bump left set with no open bite and no bump state blocks every later bite
function Horde.staleBump(zombie)
    if Horde.bites[zombie] ~= nil or not Horde.hitOn("zdmg_stale_bump") then return false end
    if actionState(zombie) == "bumped" then return false end
    Horde.dropUnstartedPose(zombie)
    Horde.metrics.staleBumps = (Horde.metrics.staleBumps or 0) + 1
    return true
end

-- row zbite_horde_qa: one client line for the zombie-on-NPC bite path
Horde.biteQaFields = { "bites", "hitLanded", "damaged", "grazed", "armorBlocked", "relayed", "dragRelayed", "dragKills",
    "bandStarts", "movingStarts", "graceSkipped", "floored", "staleBumps", "remoteSkipped", "infections" }
Horde.biteQaLedgers = { "biteWaits", "biteMisses", "hitRefused", "relayMisses" }

function Horde.biteQaLine()
    if Horde.labOn("zbite_horde_qa") ~= true then return nil end
    local metrics = Horde.metrics
    local parts = {}
    for _, key in ipairs(Horde.biteQaFields) do parts[#parts + 1] = key .. "=" .. tostring(metrics[key] or 0) end
    for _, key in ipairs(Horde.biteQaLedgers) do
        local ledger = metrics[key]
        local inner = {}
        if type(ledger) == "table" then
            for reason, count in pairs(ledger) do inner[#inner + 1] = tostring(reason) .. ":" .. tostring(count) end
        end
        table.sort(inner)
        parts[#parts + 1] = key .. "={" .. table.concat(inner, ";") .. "}"
    end
    return "[ALIFE-QA] client HordeRelations: " .. table.concat(parts, " ")
end

function Horde.parityWound(actor, zombie)
    local parity = ProjectALife.ZombieParity
    if parity == nil or type(parity.wound) ~= "function" or not Horde.hitOn("zvn_wound_roll") then return nil end
    local open = Horde.bites[zombie]
    if open ~= nil and open.low == true then return nil end
    return parity.wound(actor, zombie)
end

function Horde.parityDefends(actor, zombie)
    local parity = ProjectALife.ZombieParity
    if parity == nil or type(parity.defends) ~= "function" or not Horde.hitOn("zvn_front_defend") then return false end
    return parity.defends(actor, zombie) == true
end

function Horde.armorStrike(actor, zombie, damage, kind)
    local armor = ProjectALife.Armor
    if armor == nil or type(armor.strike) ~= "function" then return nil end
    local ok, strike = pcall(armor.strike, actor, zombie, damage, kind)
    if ok and type(strike) == "table" then return strike end
    if not ok and type(armor.metrics) == "table" then armor.metrics.errors = (armor.metrics.errors or 0) + 1 end
    return nil
end

Horde.woundRules = { clawLacerationPercent = 35, biteAnimBitePercent = 45 }

function Horde.woundForAttack(attack, claw, roll)
    if attack == nil and claw == nil then return nil end
    local rules = Horde.woundRules
    roll = tonumber(roll) or 0
    local clawed = claw == true
    if attack ~= nil and Horde.attackKinds[attack] ~= nil then clawed = Horde.attackKinds[attack].claw == true end
    if clawed then
        if roll < rules.clawLacerationPercent then return "laceration" end
        return "scratch"
    end
    if roll < rules.biteAnimBitePercent then return "bite" end
    return "laceration"
end

function Horde.woundAndInfect(actor, data, remaining, forced, hint, zombie)
    local sim = ProjectALife.ShellSimulation
    if sim == nil or type(sim.woundKind) ~= "function" or type(sim.infect) ~= "function"
            or type(sim.woundInfects) ~= "function" or type(ZombRand) ~= "function" then return nil end
    local kind = forced
    if kind == nil then kind = hint end
    if kind == nil then kind = sim.woundKind(ZombRand(100), ZombRand(100)) end
    if (tonumber(remaining) or 1) <= 0 then kind = "killed" end
    local spared = false
    local companions = ProjectALife.Companions
    if (forced == nil or Horde.hitOn("companion_armor_wounds")) and companions ~= nil and type(companions.softenWound) == "function" then
        local ok, softer, graze = pcall(companions.softenWound, actor, kind)
        if ok and softer ~= nil then kind, spared = softer, graze == true end
    end
    data.ProjectALifeLastWound = kind
    Horde.noteReason("wounds", kind)
    if not spared and sim.woundInfects(kind, ZombRand(100)) and sim.infect(actor, kind, ZombRand(1001) / 1000) then
        Horde.metrics.infections = (Horde.metrics.infections or 0) + 1
    end
    Horde.relayBite(actor, kind, zombie)
    return kind
end

function Horde.relayBite(actor, kind, zombie)
    local executor = ProjectALife.Executor
    if executor == nil or type(executor.relayBite) ~= "function" then return false end
    local ok, sent = pcall(executor.relayBite, actor, kind, zombie)
    return ok and sent == true
end

function Horde.reportDeath(actor)
    local executor = ProjectALife.Executor
    if executor == nil or type(executor.reportDeath) ~= "function" or type(executor.byShell) ~= "table"
            or executor.byShell[actor] == nil then return false end
    if type(actor.isDead) ~= "function" or actor:isDead() ~= true then return false end
    local ok = pcall(executor.reportDeath, actor)
    return ok
end

function Horde.markWound(actor, zombie, remaining, maximum, now, skipInjury)
    local health = ProjectALife.Health
    if health == nil or health.enabled ~= true or type(health.recordWound) ~= "function"
            or (tonumber(remaining) or 0) <= 0 then return false end
    if type(health.invulnerable) == "function" and health.invulnerable(actor) then return false end
    health.recordWound(zombie, actor, "torso", remaining, maximum, now, nil, skipInjury)
    return true
end

function Horde.teethFree(actor, zombie, now)
    local mine, data = Horde.nearData(zombie), Horde.preyMod(actor)
    local clock
    if type(mine) == "table" then
        clock = mine.ProjectALifeNextBiteAtMs
    elseif type(data) == "table" then
        clock = data.ProjectALifeNextZombieDamageAtMs
    end
    if now < (tonumber(clock) or 0) then
        return false
    end
    local live = 0
    local slots = type(data) == "table" and data.ProjectALifeBiterSlots or nil
    if type(slots) == "table" then
        for _, untilMs in pairs(slots) do
            if type(untilMs) == "number" and now < untilMs then live = live + 1 end
        end
    end

    for other, bite in pairs(Horde.bites) do
        if other ~= zombie and bite.actor == actor and bite.landed ~= true then
            live = live + 1
        end
    end
    return live < (tonumber(Horde.settings.maximumBiters) or 3)
end

function Horde.teethReady(actor, zombie, now)
    local ok, ready = pcall(Horde.teethFree, actor, zombie, now)
    if not ok then return true end
    if ready ~= true then Horde.biteWait("teeth") end
    return ready
end

function Horde.noteReason(field, reason)
    local metrics = Horde.metrics
    local ledger = metrics[field]
    if type(ledger) ~= "table" then
        ledger = {}
        metrics[field] = ledger
    end
    local key = tostring(reason)
    ledger[key] = (ledger[key] or 0) + 1
end

function Horde.biteWait(reason)
    Horde.noteReason("biteWaits", reason)
    return false
end

Horde.rowAt, Horde.rowVal = {}, {}

function Horde.hitOn(name)
    local stamp = Horde.frameNowMs
    if stamp ~= nil and Horde.zh.near == true then
        if Horde.rowAt[name] == stamp then return Horde.rowVal[name] end
        local lab = ProjectALife.Experiments
        local on = lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
        Horde.rowAt[name], Horde.rowVal[name] = stamp, on
        return on
    end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function Horde.hitRefuse(reason)
    Horde.noteReason("hitRefused", reason)
    return false
end

function Horde.startRefusal(zombie, actor, distance)
    local settings = Horde.settings
    local vertical = Horde.nearVertical(zombie, actor)
    if vertical == nil then
        local _, far = distanceSquared(zombie, actor)
        vertical = far
    end
    if vertical >= settings.floorBand then return "floor" end
    if distance > settings.biteReachSquared then return "reach" end
    if Horde.vanillaReach() then
        if Horde.bandStart(zombie, actor, distance) then return nil end
        if distance > Horde.vanilla.startTiles * Horde.vanilla.startTiles then return "reach" end
        return nil
    end
    if Horde.hitOn("zvn_edge_reach") and Horde.bodyGap(zombie, actor, distance) > Horde.zvn.startEdge then return "reach" end
    return nil
end

function Horde.unstack(zombie, actor, now)
    if type(isServer) == "function" and isServer() == true then return false end
    if not Horde.pushSource(zombie) then return false end
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.stepClear) ~= "function" or type(fence.moveBody) ~= "function"
            or type(zombie.getCurrentSquare) ~= "function" then return false end
    local data = zombie:getModData()
    if type(data) ~= "table" or now < (tonumber(data.ALifeUnstackAtMs) or 0) then return false end
    local square = zombie:getCurrentSquare()
    if square == nil then return false end
    local settings = Horde.settings
    local zx, zy = zombie:getX(), zombie:getY()
    local dx, dy = zx - actor:getX(), zy - actor:getY()
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.02 then
        local angle = ((math.floor(zx * 997) + math.floor(zy * 991)) % 360) * 0.0174533
        dx, dy, length = math.cos(angle), math.sin(angle), 1
    end
    local nx, ny = zx + dx / length * settings.unstackStep, zy + dy / length * settings.unstackStep
    if not fence.stepClear(zombie, square, zx, zy, nx, ny) then return false end
    if type(fence.spendWrite) == "function" and not fence.spendWrite(now, 0) then return false end
    data.ALifeUnstackAtMs = now + settings.unstackGapMs
    fence.moveBody(zombie, nx, ny, "Horde.unstack")
    Horde.tkTouch(zombie)
    Horde.metrics.unstacked = (Horde.metrics.unstacked or 0) + 1
    return true
end

Horde.shoveNumbers = {
    noticeMs = 1000,
    sneakScale = 1.5,
    runScale = 0.7,
    sprintScale = 0.5,
    bumpReachSquared = 0.81,
    pushTiles = 0.4,
    pushStepTiles = 0.1,
    pushGapMs = 50,
    pushLifeMs = 700,
    crowdTiles = 0.6,
    cooldownMs = 2000,
    victimGapMs = 700,
    staggerMs = 400,
    reactMs = 300,
    sound = "BodyHitGround",
}
Horde.shoves = setmetatable({}, { __mode = "k" })
Horde.shoveCount = 0

function Horde.pushSource(zombie)
    if not Horde.hitOn("zombieshove_nonpcpush") then return true end
    if isOwnedActor(zombie) or Horde.isPlayer(zombie) then
        Horde.metrics.noPushRefused = (Horde.metrics.noPushRefused or 0) + 1
        return false
    end
    return true
end

function Horde.noticeNeededMs(actor)
    local numbers = Horde.shoveNumbers
    local needed = numbers.noticeMs
    local quiet = ProjectALife.SneakProfile
    if quiet ~= nil and type(quiet.sneaking) == "function" then
        local ok, sneaking = pcall(quiet.sneaking, actor)
        if ok and sneaking == true then return math.floor(needed * numbers.sneakScale) end
    end
    local okData, data = pcall(Horde.preyMod, actor)
    if okData and type(data) == "table" then
        if data.ProjectALifePace == "sprint" then return math.floor(needed * numbers.sprintScale) end
        if data.ProjectALifePace == "run" then return math.floor(needed * numbers.runScale) end
    end
    return needed
end

function Horde.noticeLeftMs(zombie, actor, now)
    local memory = chaseMemory[zombie]
    if memory == nil or memory.noticeSkip == true then return nil end
    local needed = Horde.noticeNeed(zombie, actor)
    if memory.prey ~= actor then return needed end
    local left = needed - (now - (tonumber(memory.sinceMs) or now))
    if left <= 0 then return nil end
    return left
end

function Horde.noticeBypass(memory, row, reason)
    if memory == nil or row == nil then return false end
    if row.hit == true or row.source == "named" or row.source == "drawn" or reason == "hit" then
        memory.noticeSkip = true
        return true
    end
    return false
end

function Horde.lungeHeld(zombie, actor)
    if not Horde.hitOn("zombieshove_notice") then return false end
    if Horde.noticeLeftMs(zombie, actor, Horde.frameNowMs or getTimestampMs()) == nil then return false end
    Horde.metrics.lungesHeld = (Horde.metrics.lungesHeld or 0) + 1
    return true
end

function Horde.noticeWait(zombie, actor, distance, now)
    if not Horde.hitOn("zombieshove_notice") then return false end
    local left = Horde.noticeLeftMs(zombie, actor, now)
    if left == nil then return false end
    Horde.metrics.noticeHeld = (Horde.metrics.noticeHeld or 0) + 1
    if distance <= Horde.shoveNumbers.bumpReachSquared and Horde.hitOn("zombieshove_bump") then
        pcall(Horde.shove, zombie, actor, now)
    end
    Horde.endChase(zombie)
    Horde.facesVictim(zombie, actor)
    return true
end

function Horde.bumpRefuse(reason)
    local metrics = Horde.metrics
    metrics.bumpsRefused = (metrics.bumpsRefused or 0) + 1
    Horde.noteReason("bumpRefusedBy", reason)
    return false
end

function Horde.shove(zombie, actor, now)
    local numbers = Horde.shoveNumbers
    if type(isServer) == "function" and isServer() == true then return Horde.bumpRefuse("server") end
    if not Horde.pushSource(zombie) then return Horde.bumpRefuse("guard") end
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.drivesBody) ~= "function" or fence.drivesBody(actor) ~= true then
        return Horde.bumpRefuse("remote")
    end
    local zombieData, victimData = zombie:getModData(), actor:getModData()
    if type(zombieData) ~= "table" or type(victimData) ~= "table" then return Horde.bumpRefuse("data") end
    local uid = victimData.ProjectALifeUID or tostring(actor)
    if zombieData.ALifeShoveUid == uid and now - (tonumber(zombieData.ALifeShoveAtMs) or -1e12) < numbers.cooldownMs then
        return Horde.bumpRefuse("cooldown")
    end
    if now - (tonumber(victimData.ALifeShovedAtMs) or -1e12) < numbers.victimGapMs then
        return Horde.bumpRefuse("victim_gap")
    end
    if Horde.victimDown(actor) then return Horde.bumpRefuse("down") end
    if string.sub(actionState(actor), 1, 5) == "climb" or Horde.dragging[actor] ~= nil
            or Horde.mouthsOn(actor) > 0 then
        return Horde.bumpRefuse("busy")
    end
    zombieData.ALifeShoveUid, zombieData.ALifeShoveAtMs = uid, now
    victimData.ALifeShovedAtMs = now
    local window = numbers.staggerMs
    if (tonumber(victimData.ProjectALifeStaggerUntilMs) or 0) < now + window then
        victimData.ProjectALifeStaggerUntilMs = now + window
    end
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.apply) == "function" then
        local reaction = "hit_react"
        if type(animations.biteReactPreset) == "function" then
            local ok, picked = pcall(animations.biteReactPreset, actor)
            if ok and type(picked) == "string" then reaction = picked end
        end
        local handled = false
        local hurt = ProjectALife.HurtAnim
        if reaction == "hit_react" and hurt ~= nil then
            local okHurt, did = pcall(hurt.react, actor, { attacker = zombie, stagger = true })
            handled = okHurt and did == true
        end
        if not handled then pcall(animations.apply, actor, reaction, nil, math.min(numbers.reactMs, window)) end
    end
    Horde.shovePush(zombie, actor, now)
    pcall(Horde.turnToward, zombie, actor)
    local policy = ProjectALife.AudioPolicy
    if numbers.sound ~= "" and policy ~= nil and type(policy.nearSound) == "function" then
        pcall(policy.nearSound, zombie, numbers.sound, { key = actor })
    end
    Horde.metrics.bumps = (Horde.metrics.bumps or 0) + 1
    return true
end

function Horde.crowdAt(actor, x, y)
    local rows = Horde.preyRows(actorCache)
    local limit = Horde.shoveNumbers.crowdTiles
    for index = 1, #rows do
        local row = rows[index]
        if row.body ~= actor and row.live then
            local dx, dy = row.x - x, row.y - y
            if dx * dx + dy * dy < limit * limit then return true end
        end
    end
    return false
end

function Horde.shovePush(zombie, actor, now)
    local numbers, fence = Horde.shoveNumbers, ProjectALife.AIFence
    if numbers.pushTiles <= 0 or fence == nil or type(fence.stepClear) ~= "function"
            or type(fence.moveBody) ~= "function" then return false end
    local ax, ay = actor:getX(), actor:getY()
    local dx, dy = ax - zombie:getX(), ay - zombie:getY()
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.02 then
        local angle = ((math.floor(ax * 997) + math.floor(ay * 991)) % 360) * 0.0174533
        dx, dy, length = math.cos(angle), math.sin(angle), 1
    end
    dx, dy = dx / length, dy / length
    if Horde.hitOn("zombieshove_nonpcpush")
            and Horde.crowdAt(actor, ax + dx * numbers.pushTiles, ay + dy * numbers.pushTiles) then
        Horde.metrics.pushCrowded = (Horde.metrics.pushCrowded or 0) + 1
        return false
    end
    if Horde.shoves[zombie] == nil then Horde.shoveCount = (Horde.shoveCount or 0) + 1 end
    Horde.shoves[zombie] = { actor = actor, dx = dx, dy = dy, left = numbers.pushTiles, atMs = now,
        untilMs = now + numbers.pushLifeMs }
    return true
end

function Horde.shoveStep(zombie)
    local record = Horde.shoves[zombie]
    if record == nil then return end
    local now = Horde.frameNowMs or getTimestampMs()
    if now < record.atMs then return end
    local numbers, fence, actor = Horde.shoveNumbers, ProjectALife.AIFence, record.actor
    local finished = record.left <= 0.001 or now > record.untilMs or not isAlive(actor)
        or fence == nil or type(fence.stepClear) ~= "function"
    if not finished then
        local square = actor:getCurrentSquare()
        local step = math.min(record.left, numbers.pushStepTiles)
        local ax, ay = actor:getX(), actor:getY()
        local nx, ny = ax + record.dx * step, ay + record.dy * step
        if square == nil or not fence.stepClear(actor, square, ax, ay, nx, ny) then
            Horde.metrics.pushBlocked = (Horde.metrics.pushBlocked or 0) + 1
            finished = true
        elseif type(fence.spendWrite) ~= "function" or fence.spendWrite(now, 0) then
            fence.moveBody(actor, nx, ny, "Horde.shove")
            record.left = record.left - step
            record.atMs = now + numbers.pushGapMs
        else
            record.atMs = now + numbers.pushGapMs
        end
    end
    if finished then
        Horde.shoves[zombie] = nil
        Horde.shoveCount = math.max(0, (Horde.shoveCount or 0) - 1)
    end
end

function Horde.noteFirstBite(zombie, now)
    local memory = chaseMemory[zombie]
    if memory == nil or memory.firstBiteAt ~= nil then return end
    memory.firstBiteAt = now
    local metrics = Horde.metrics
    metrics.firstBites = (metrics.firstBites or 0) + 1
    metrics.firstBiteSumMs = (metrics.firstBiteSumMs or 0) + math.max(0, now - (tonumber(memory.sinceMs) or now))
    metrics.firstBiteDelayMs = math.floor(metrics.firstBiteSumMs / metrics.firstBites)
    Horde.bandBite(memory, now)
end

local function clearBite(key)
    if Horde.bites[key] == nil then return false end
    if Horde.bites[key].typed then
        pcall(function()
            key:setVariable("AttackType", "")
            key:setVariable("AttackOutcome", "")
        end)
    end
    Horde.bites[key] = nil
    Horde.biteCount = math.max(0, (Horde.biteCount or 0) - 1)
    return true
end

local function openBite(key, actor, low, claw, typed, escapeTest, kind)
    local existing = Horde.bites[key]
    if existing == nil then
        Horde.bites[key] = { actor = actor, low = low, claw = claw, typed = typed,
            escapeTest = escapeTest, reachSquared = Horde.settings.contactRangeSquared, kind = kind }
        Horde.biteCount = (Horde.biteCount or 0) + 1
        return
    end
    existing.kind = kind
    existing.actor, existing.low, existing.claw, existing.typed = actor, low, claw, typed
    existing.escapeTest, existing.reachSquared = escapeTest, Horde.settings.contactRangeSquared
    existing.posedAtMs, existing.landed, existing.forced = nil, nil, nil
end

function Horde.biteSignal(zombie, name)
    local ok, value = pcall(zombie.getVariableBoolean, zombie, name)
    return ok and value == true
end

function Horde.isBiteName(bump)
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.bumpName) == "function" then
        bump = animations.bumpName(bump)
    end
    return bump == BITE_BUMP or bump == BITE_BUMP_LOW or bump == BITE_CLAW
        or bump == BITE_TEST_BUMP or bump == BITE_TEST_BUMP_LOW or bump == BITE_TEST_CLAW
        or Horde.attackBumpSet[bump] == true
end

function Horde.renameBite(zombie, bump)
    if bump == BITE_BUMP or bump == BITE_BUMP_LOW or bump == BITE_CLAW
            or bump == BITE_TEST_BUMP or bump == BITE_TEST_BUMP_LOW or bump == BITE_TEST_CLAW
            or Horde.attackBumpSet[bump] == true then return end
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.renameLiveBump) == "function" then
        animations.renameLiveBump(zombie, bump)
    end
end

function Horde.bitePlaying(zombie)
    if zombie == nil then return false end
    local ok, bump = pcall(zombie.getBumpType, zombie)
    if not (ok and Horde.isBiteName(bump) and actionState(zombie) == "bumped") then return false end
    Horde.renameBite(zombie, bump)
    return true
end

function Horde.dropUnstartedPose(zombie)
    pcall(function()
        if actionState(zombie) == "bumped" then return end
        local bump = zombie:getBumpType()
        if Horde.isBiteName(bump) then
            zombie:setBumpType("")
            zombie:setBumpDone(true)
            zombie:setVariable("BumpDone", true)
        end
    end)
end

function Horde.mouthsOn(actor)
    local count = 0
    for _, bite in pairs(Horde.bites) do
        if bite.actor == actor then count = count + 1 end
    end
    return count
end

Horde.biteSounds = { prone = "NeckBite", wounded = "ZombieBite", fresh = "ZombieScratch" }

function Horde.biteSound(low, remaining, maximum, claw)
    if low then return Horde.biteSounds.prone end
    if claw == true then return Horde.biteSounds.fresh end
    if Horde.tuning.attackAnims == true then return Horde.biteSounds.wounded end
    if maximum ~= nil and maximum > 0 and (tonumber(remaining) or 0) < maximum * 0.5 then
        return Horde.biteSounds.wounded
    end
    return Horde.biteSounds.fresh
end

function Horde.biteAftermath(actor, zombie, low, remaining, now, claw, outcome, kind)
    local data
    pcall(function() data = actor:getModData() end)
    if type(data) ~= "table" then return end
    local settings = Horde.settings
    data.ProjectALifeLastBiteAtMs = now
    local guard = ProjectALife.AIFence
    if guard ~= nil and type(guard.hitWindowUntilMs) == "table" then
        guard.hitWindowUntilMs[actor] = now
            + (tonumber(guard.hitCleanupWindowMs) or settings.flinchWindowMs)
    end
    local uid = data.ProjectALifeUID
    if type(uid) == "string" then
        pcall(function()
            local perception = ProjectALife.Perception
            if perception ~= nil and type(perception.noteAttacker) == "function" then
                perception.noteAttacker(uid, zombie, settings.retaliateMs, "zombie")
            end
        end)
        pcall(function()
            local registry, tactics = ProjectALife.ActorRegistry, ProjectALife.SquadTactics
            if registry == nil or tactics == nil or type(registry.read) ~= "function"
                    or type(tactics.reportThreat) ~= "function" then return end
            local victim = registry.read(uid)
            if victim ~= nil then tactics.reportThreat(victim, zombie, "zombie", now) end
        end)
    end
    if outcome == "blocked" then return end
    local maximum = tonumber(data.ProjectALifeMaximumHealth)
    local policy = ProjectALife.AudioPolicy
    if policy ~= nil and type(policy.nearSound) == "function" then
        pcall(policy.nearSound, zombie, Horde.biteSound(low, remaining, maximum, claw), { key = actor })
    end
    pcall(function()
        if actor.addBlood ~= nil then actor:addBlood(nil, false, true, false) end
    end)
    local heavy = kind ~= nil and Horde.attackKinds[kind] ~= nil and Horde.attackKinds[kind].heavy == true
    local flinchGap = heavy and settings.flinchHeavyEveryMs or settings.flinchEveryMs
    if now < (tonumber(data.ProjectALifeNextFlinchAtMs) or 0) then return end

    if Horde.mouthsOn(actor) > 1 then return end

    if string.sub(actionState(actor), 1, 5) == "climb" then return end
    local window = heavy and settings.staggerHeavyMs or settings.flinchWindowMs
    if heavy then
        local fence = ProjectALife.AIFence
        if fence ~= nil and type(fence.stunScale) == "function" then
            local scaleOk, scale = pcall(fence.stunScale, actor, now, nil)
            if scaleOk and tonumber(scale) ~= nil then
                if tonumber(scale) <= 0 then
                    data.ProjectALifeNextFlinchAtMs = now + flinchGap
                    return
                end
                window = math.max(settings.flinchWindowMs, math.floor(window * tonumber(scale)))
            end
        end
    end
    data.ProjectALifeNextFlinchAtMs = now + flinchGap
    data.ProjectALifeStaggerUntilMs = now + window
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.apply) == "function" then
        local reaction, holdMs = "hit_react", nil
        local reactMs = tonumber(heavy and settings.biteReactHeavyMs or settings.biteReactMs) or 0
        if reactMs > 0 and type(animations.biteReactPreset) == "function" then
            local pickOk, picked = pcall(animations.biteReactPreset, actor)
            if pickOk and type(picked) == "string" then
                reaction, holdMs = picked, math.min(reactMs, window)
            end
        end
        if Horde.hitOn("zvn_flinch") then
            reaction, holdMs = Horde.flinchFor(actor, zombie, heavy, reaction, holdMs, window)
        end
        local handled = false
        local hurt = ProjectALife.HurtAnim
        if reaction == "hit_react" and hurt ~= nil then
            local okHurt, did = pcall(hurt.react, actor, { attacker = zombie, heavy = heavy })
            handled = okHurt and did == true
        end
        if not handled then pcall(animations.apply, actor, reaction, nil, holdMs) end
    end
end

function Horde.landBite(zombie, bite, now)
    local actor = bite.actor
    if actor == nil then return false end
    local settings = Horde.settings
    local flat, vertical = distanceSquared(zombie, actor)
    local reach = tonumber(bite.reachSquared) or settings.contactRangeSquared
    local strict = Horde.hitOn("zombiehit_reach")
    if strict and reach > settings.biteLandReachSquared then reach = settings.biteLandReachSquared end
    if Horde.hitOn("zvn_edge_reach") and Horde.bodyGap(zombie, actor, flat) > Horde.zvn.landEdge then reach = -1 end
    if Horde.vanillaReach() then reach = Horde.vanilla.landTiles * Horde.vanilla.landTiles end
    reach = Horde.movingLand(bite, reach)
    if flat > reach or (bite.escapeTest == true and flat >= reach) or vertical >= settings.floorBand then
        Horde.noteReason("biteMisses", "reach")
        Horde.hitRefuse(vertical >= settings.floorBand and "floor" or "reach")
        return false
    end
    if not Horde.mouthReaches(zombie, actor) then
        Horde.noteReason("biteMisses", "edge")
        Horde.hitRefuse("edge")
        return false
    end
    if bite.escapeTest ~= true and flat > settings.overlapSquared and Horde.hitOn("zvn_face_look")
            and not Horde.landFacing(zombie, actor) then
        Horde.noteReason("biteMisses", "look")
        Horde.hitRefuse("facing")
        return false
    end
    if (bite.escapeTest == true or strict) and flat > settings.overlapSquared then
        local minimum = nil
        if bite.escapeTest ~= true then minimum = settings.biteLandConeCos end
        local ok, facing = pcall(Horde.inBiteCone, zombie, actor, minimum)
        if not (ok and facing == true) then
            Horde.noteReason("biteMisses", "facing")
            Horde.hitRefuse("facing")
            return false
        end
    end
    if bite.low ~= true and Horde.ownAttackCovers(actor, zombie) then
        Horde.noteReason("biteMisses", "own_attack")
        Horde.hitRefuse("own_attack")
        return false
    end
    if bite.low ~= true and Horde.parityDefends(actor, zombie) then
        Horde.noteReason("biteMisses", "defended")
        Horde.hitRefuse("defended")
        return false
    end
    local okCall, applied, remaining, outcome = pcall(Horde.applyBiteDamage, actor, zombie, now)
    if not (okCall and applied == true) then
        Horde.noteReason("biteMisses", okCall and remaining or "error")
        Horde.hitRefuse(okCall and remaining or "error")
        return false
    end
    Horde.metrics.hitLanded = (Horde.metrics.hitLanded or 0) + 1
    Horde.biteAftermath(actor, zombie, bite.low, remaining, now, bite.claw, outcome, bite.kind)
    local zfight = Horde.zfightOf()
    if zfight ~= nil then pcall(zfight.noteBiteLanded, actor, zombie, remaining, outcome, now) end
    Horde.checkDrag(actor, zombie, now, true)
    return true
end

function Horde.chaseOf(zombie)
    return chaseMemory[zombie]
end

function Horde.engagement(zombie, actor)
    local bite = Horde.bites[zombie]
    if bite ~= nil and bite.actor == actor then return "bite" end
    local memory = chaseMemory[zombie]
    if memory ~= nil and memory.prey == actor then return "chase" end
    return nil
end

function Horde.foreignPose(zombie, bite, now)
    local mutants = ProjectALife.MutantsAdapter
    if mutants ~= nil and type(mutants.forcePose) == "function" then
        local ok, forced = pcall(mutants.forcePose, zombie, bite, now, Horde.settings.biteStartWithinMs)
        if ok and forced == true then return true end
    end
    local adapter = ProjectALife.CryOfFearAdapter
    if adapter == nil or type(adapter.forcePose) ~= "function" then return false end
    local ok, forced = pcall(adapter.forcePose, zombie, bite, now, Horde.settings.biteStartWithinMs)
    return ok and forced == true
end

local function advanceBite(zombie)

    if (Horde.biteCount or 0) <= 0 then return false end
    local key = zombie
    local bite = Horde.bites[key]
    if bite == nil then return false end
    local escapeTest = bite.escapeTest == true
    if not isAlive(zombie) then clearBite(key); Horde.deadBiter(zombie); return true end
    if bite.landed ~= true and Horde.stunned(zombie) then Horde.cancelBite(zombie); return true end

    if Horde.protectsNativeState(actionState(zombie)) then
        if escapeTest then clearBite(key) end
        return false
    end
    local settings = Horde.settings
    local now = getTimestampMs()
    local playing = Horde.bitePlaying(zombie)
    local completed = escapeTest and Horde.biteSignal(zombie, "ALifeBiteLanded")
        and Horde.biteSignal(zombie, "ALifeBiteDone")
    if not playing and not completed and bite.posedAtMs == nil then playing = Horde.foreignPose(zombie, bite, now) end
    if not playing and bite.forced == true then playing = true end
    if bite.posedAtMs == nil then
        if not playing and not completed then
            if now - (tonumber(bite.openedAtMs) or now) >= settings.biteStartWithinMs then
                Horde.dropUnstartedPose(zombie)
                clearBite(key)
            end
            return false
        end
        bite.posedAtMs = now
        Horde.metrics.posed = Horde.metrics.posed + 1
        if ProjectALife.ZombieAttackAnim ~= nil then ProjectALife.ZombieAttackAnim.audit(zombie, bite) end
    end
    markBiteWindow(bite.actor, settings.biteWindowMs)
    if bite.landed ~= true and not escapeTest and type(zombie.faceLocationF) == "function" and Horde.hitOn("zvn_face_look") then
        pcall(Horde.turnToward, zombie, bite.actor)
    end
    local elapsed = now - bite.posedAtMs
    local ready
    if escapeTest then
        ready = completed or (playing and bite.forced == true and elapsed >= settings.biteLandAfterMs)
    else
        local signalled = Horde.biteSignal(zombie, "ALifeBiteLanded")
        ready = signalled or elapsed >= Horde.landAfterMs()
        if ready and not signalled and not playing and Horde.hitOn("zombiehit_anim") then ready = false end
    end
    if bite.landed ~= true and ready then
        bite.landed = true
        Horde.landBite(zombie, bite, now)
    end
    local timeout = escapeTest and bite.forced ~= true and settings.biteFinishWithinMs or settings.biteReleaseAfterMs
    local finished = not playing or elapsed >= timeout
        or ((escapeTest or bite.landed == true) and Horde.biteSignal(zombie, "ALifeBiteDone"))
    if finished then
        if bite.landed ~= true and not playing and not escapeTest and Horde.hitOn("zombiehit_anim") then
            Horde.hitRefuse("anim")
        end
        pcall(function() bite.actor:setZombiesDontAttack(true) end)
        clearBite(key)
    end
    return true
end

function Horde.pursueProgress(zombie, data, zx, zy, now)
    local progressed = data.ALifeChaseLastX == nil
        or (zx - data.ALifeChaseLastX) ^ 2 + (zy - data.ALifeChaseLastY) ^ 2 >= 0.04
    if progressed then
        data.ALifeChaseLastX, data.ALifeChaseLastY = zx, zy
        data.ALifeChaseProgressAt = now
        data.ALifeChaseBackoffMs = nil
        local issued = data.ALifeChaseIssuedAtMs
        if issued ~= nil and data.ALifeChaseTimedAtMs ~= issued then
            data.ALifeChaseTimedAtMs = issued
            Horde.noteLatency(now - issued)
        end
        Horde.pathSettle(zombie)
    end
end

function Horde.pursueIdle(zombie, actor, data)
    local tk = Horde.tk
    local row = tk.row
    if row == nil or row.body ~= actor or row.x == nil or row.y == nil then return false end
    if data.ALifeChaseGoalX == nil or data.ALifeChaseGoalY == nil or data.ALifeContactSinceMs ~= nil then return false end
    local goalAt, repathAt = tonumber(data.ALifeChaseGoalAtMs), tonumber(data.ALifeChaseRepathAtMs)
    if goalAt == nil or repathAt == nil then return false end
    local now = getTimestampMs()
    if now >= goalAt or now >= repathAt then return false end
    local memory = chaseMemory[zombie]
    if memory ~= nil and memory.drawnUntilMs ~= nil then return false end
    local known = Horde.preyIds[actor]
    if known == nil or known.id ~= data.ALifeChaseTargetId then return false end
    local x, y = row.x, row.y
    if Horde.goalMoved(data, x, y) then return false end
    local zx, zy = Horde.positionOf(zombie)
    if zx == nil then return false end
    if (data.ALifeChaseGoalX + 0.5 - zx) * (x - zx) + (data.ALifeChaseGoalY + 0.5 - zy) * (y - zy) < 0 then return false end
    Horde.pursueProgress(zombie, data, zx, zy, now)
    Horde.metrics.pathIdle = (Horde.metrics.pathIdle or 0) + 1
    return true
end

function Horde.pursueStep(zombie, actor)
    local data = Horde.zdata(zombie)
    if Horde.tk.zombie == zombie and Horde.pursueIdle(zombie, actor, data) then return end
    local kept = Horde.keptContact(zombie, actor, data)

    data.ALifeContactSinceMs = nil
    if kept ~= nil then data.ALifeContactSinceMs = kept end
    local x, y, z
    local scoped = Horde.tk.zombie == zombie
    if scoped then x, y, z = Horde.preyPos(actor) end
    if x == nil then x, y, z = actor:getX(), actor:getY(), actor:getZ() end
    local now = getTimestampMs()
    if Horde.hitOn("zvn_sound_source") then x, y = Horde.heardAim(zombie, actor, x, y, now) end

    local identity
    if scoped then identity = Horde.actorData(actor) else identity = actor:getModData() end
    local known, targetId = Horde.preyIds[actor], nil
    if known ~= nil and identity.ProjectALifeUID ~= nil and known.uid == identity.ProjectALifeUID
            and known.generation == identity.ProjectALifeGeneration then
        targetId = known.id
    end
    if targetId == nil then
        targetId = tostring(identity.ProjectALifeUID or actor:getID())
            .. ":" .. tostring(identity.ProjectALifeGeneration or 0)
        Horde.rememberPreyId(actor, identity, targetId)
    end
    local targetChanged = data.ALifeChaseTargetId ~= targetId
    local repathDue = now >= (tonumber(data.ALifeChaseRepathAtMs) or 0)
    local zx, zy
    if Horde.tk.zombie == zombie then zx, zy = Horde.positionOf(zombie) else zx, zy = zombie:getX(), zombie:getY() end
    Horde.pursueProgress(zombie, data, zx, zy, now)

    local stalled = now - (data.ALifeChaseProgressAt or now) >= 2500
    local state = actionState(zombie)
    local walking = state == "walktoward"
    local moved = Horde.goalMoved(data, x, y)
    local crossed = data.ALifeChaseGoalX ~= nil and data.ALifeChaseGoalY ~= nil
        and (data.ALifeChaseGoalX + 0.5 - zx) * (x - zx) + (data.ALifeChaseGoalY + 0.5 - zy) * (y - zy) < 0
    local redirected = data.ALifeChaseGoalX ~= nil and not Horde.pathHeld(zombie, data, now, false)
    moved = moved or crossed
    local reacquire = targetChanged or stalled or not walking or redirected or crossed
    if Horde.zh.close == true and Horde.closeChase(zombie, actor, data, targetId, x, y, z, zx, zy, now, state, stalled, moved) then return end
    if stalled and state == "pathfind" then Horde.metrics.pathStalled = (Horde.metrics.pathStalled or 0) + 1 end
    if state == "pathfind" and not targetChanged and not moved
            and Horde.pathHeld(zombie, data, now, stalled) then
        Horde.metrics.pathHeld = (Horde.metrics.pathHeld or 0) + 1
        return
    end
    if reacquire then
        if not (targetChanged or moved or repathDue or redirected) then return end
        if targetChanged and (state == "pathfind" or walking) and not stalled
                and not Horde.pathNear(zx, zy, x, y) and Horde.finderNear(zombie, x, y) then
            data.ALifeChaseTargetId = targetId
            Horde.metrics.pathDeduped = (Horde.metrics.pathDeduped or 0) + 1
            return
        end
        if not Horde.pathAdmit(zombie, now, targetChanged, zx, zy, x, y) then
            Horde.metrics.pathBudget = (Horde.metrics.pathBudget or 0) + 1
            return
        end
    elseif now < (tonumber(data.ALifeChaseGoalAtMs) or 0) then
        return
    end
    local goalX, goalY = x, y
    local sampledAt = tonumber(data.ALifeChaseSampleAtMs)
    local lastX, lastY = data.ALifeChasePathX, data.ALifeChasePathY
    if not reacquire and sampledAt ~= nil and lastX ~= nil then
        local span = now - sampledAt
        if span >= 100 and span <= 1500 then
            local driftX, driftY = x - lastX, y - lastY
            local awayX, awayY = x - zx, y - zy
            if driftX * awayX + driftY * awayY > 0
                    and awayX * awayX + awayY * awayY > 4 then
                local ahead = 600 / span
                local leadX, leadY = driftX * ahead, driftY * ahead
                local reach = math.sqrt(leadX * leadX + leadY * leadY)
                if reach > 2 then
                    leadX, leadY = leadX * 2 / reach, leadY * 2 / reach
                end
                goalX, goalY = x + leadX, y + leadY
            end
        end
    end
    if reacquire then
        Horde.releasePath(zombie)

        if not Horde.hitOn("zt_chase_walkstate") and WalkTowardState ~= nil and ZombieIdleState ~= nil
                and zombie:getCurrentState() == WalkTowardState.instance() then
            zombie:changeState(ZombieIdleState.instance())
        end

        data.ALifeChaseRepathAtMs = now + Horde.repathWait(data, stalled and not targetChanged)
    end

    zombie:pathToSound(math.floor(goalX), math.floor(goalY), math.floor(z))
    Horde.tkTouch(zombie)
    if Horde.hitOn("zt_chase_walkstate") then Horde.keepSteered(zombie) end
    data.ALifeChaseTargetId = targetId
    data.ALifeChasePathX, data.ALifeChasePathY = x, y
    data.ALifeChaseGoalX, data.ALifeChaseGoalY = math.floor(goalX), math.floor(goalY)
    data.ALifeChaseIssuedAtMs = now
    data.ALifeChaseSampleAtMs = now
    Horde.pathNote(zombie, now)

    data.ALifeChaseGoalAtMs = now + 150
end

function Horde.pathNear(zx, zy, x, y)
    local reach = Horde.settings.pathNearTiles
    return (x - zx) ^ 2 + (y - zy) ^ 2 <= reach * reach
end

function Horde.finderNear(zombie, x, y)
    local finder = zombie:getPathFindBehavior2()
    if finder == nil or type(finder.getTargetX) ~= "function" or type(finder.getTargetY) ~= "function" then
        return false
    end
    local reach = Horde.settings.pathGoalTiles
    return math.abs(finder:getTargetX() - x) <= reach and math.abs(finder:getTargetY() - y) <= reach
end

function Horde.pathNote(zombie, now)
    if Horde.pathPending[zombie] == nil then Horde.pathPendingCount = Horde.pathPendingCount + 1 end
    Horde.pathPending[zombie] = now
end

function Horde.pathSettle(zombie)
    if Horde.pathPending[zombie] ~= nil then
        Horde.pathPending[zombie] = nil
        Horde.pathPendingCount = math.max(0, Horde.pathPendingCount - 1)
    end
end

function Horde.bodyDead(zombie)
    return zombie:isDead()
end

function Horde.pathSweep(now)
    if now < Horde.pathSweepAtMs then return end
    Horde.pathSweepAtMs = now + 1000
    local expire = Horde.settings.pathWaitMs * 2
    local pending, count = Horde.pathPending, 0
    for zombie, at in pairs(pending) do
        local gone = now - at >= expire
        if not gone then
            local ok, dead = pcall(Horde.bodyDead, zombie)
            gone = ok and dead == true
        end
        if gone then pending[zombie] = nil else count = count + 1 end
    end
    Horde.pathPendingCount = count
end

function Horde.pathCap(zombie)
    local cap = Horde.settings.pathInflightMax
    local memory = chaseMemory[zombie]
    if memory ~= nil and memory.drawnUntilMs ~= nil and Horde.zfarOn()
            and memory.drawnUntilMs > (Horde.frameNowMs or getTimestampMs()) then
        return cap + math.floor(cap / 2)
    end
    return cap
end

function Horde.pathAdmit(zombie, now, targetChanged, zx, zy, x, y)
    if Horde.zh.turn == true and Horde.soundTurnPass(zombie, now) then return true end
    if Horde.pathNear(zx, zy, x, y) then
        return targetChanged or Horde.pathToken(now)
    end
    Horde.pathSweep(now)
    if Horde.pathPending[zombie] == nil and Horde.pathPendingCount >= Horde.pathCap(zombie) then
        Horde.metrics.pathInflightHeld = (Horde.metrics.pathInflightHeld or 0) + 1
        return false
    end
    if Horde.zh.close == true then return Horde.pathToken(now, Horde.zh.nearReserve) end
    return Horde.pathToken(now)
end

function Horde.soundTurnNote(zombie, now, state)
    local memory = chaseMemory[zombie]
    if memory == nil or memory.kind ~= "actor" or memory.prey == nil then return false end
    if state == "turnalerted" then
        if memory.soundTurnAt == nil then
            memory.soundTurnAt = now
            Horde.metrics.soundTurns = (Horde.metrics.soundTurns or 0) + 1
        end
        return false
    end
    if memory.soundTurnAt == nil then return false end
    memory.soundTurnAt = nil
    memory.soundTurnPassAt = now
    Horde.metrics.soundTurnRecover = (Horde.metrics.soundTurnRecover or 0) + 1
    return true
end

function Horde.soundTurnPass(zombie, now)
    local memory = chaseMemory[zombie]
    if memory == nil or memory.soundTurnPassAt == nil then return false end
    local at = memory.soundTurnPassAt
    memory.soundTurnPassAt = nil
    if now < at or now - at > Horde.zh.turnPassMs then return false end
    Horde.pathSweep(now)
    if Horde.pathPendingCount >= 2 * Horde.pathCap(zombie) or not Horde.turnToken(now) then
        Horde.metrics.soundTurnHeld = (Horde.metrics.soundTurnHeld or 0) + 1
        return false
    end
    Horde.pathToken(now)
    Horde.metrics.soundTurnPass = (Horde.metrics.soundTurnPass or 0) + 1
    return true
end

function Horde.turnToken(now)
    local zh = Horde.zh
    local bucket = zh.turnBucket
    if bucket.atMs == nil or now < bucket.atMs then
        bucket.atMs = now
        bucket.tokens = zh.turnPassBurst
    elseif now > bucket.atMs then
        bucket.tokens = math.min(zh.turnPassBurst, bucket.tokens + (now - bucket.atMs) * zh.turnPassPerSecond / 1000)
        bucket.atMs = now
    end
    if bucket.tokens < 1 then return false end
    bucket.tokens = bucket.tokens - 1
    return true
end

function Horde.chaseNear(x, y, z, reach)
    x, y, z, reach = tonumber(x), tonumber(y), tonumber(z), tonumber(reach)
    if x == nil or y == nil or z == nil or reach == nil or reach <= 0 then return false end
    local squared, floor = reach * reach, math.floor(z)
    for zombie, memory in pairs(chaseMemory) do
        if memory.kind == "actor" and memory.prey ~= nil then
            local zx, zy, zz = Horde.positionOf(zombie)
            if zx ~= nil and zz ~= nil and math.floor(zz) == floor and (zx - x) * (zx - x) + (zy - y) * (zy - y) < squared then
                return true
            end
        end
    end
    return false
end

Horde.zh.turnPassMs = 1500
Horde.zh.turnPassPerSecond = 8
Horde.zh.turnPassBurst = 16
Horde.zh.turnBucket = { tokens = 0 }

function Horde.noteLatency(ms)
    local metrics = Horde.metrics
    metrics.pathLatencyCount = (metrics.pathLatencyCount or 0) + 1
    metrics.pathLatencySumMs = (metrics.pathLatencySumMs or 0) + ms
    if ms > (metrics.pathLatencyMaxMs or 0) then metrics.pathLatencyMaxMs = ms end
end

function Horde.goalMoved(data, x, y)
    local fromX, fromY = data.ALifeChasePathX, data.ALifeChasePathY
    if fromX == nil or fromY == nil then return false end
    local reach = Horde.settings.pathGoalTiles
    return (x - fromX) ^ 2 + (y - fromY) ^ 2 >= reach * reach
end

function Horde.pathHeld(zombie, data, now, stalled)
    local goalX, goalY = data.ALifeChaseGoalX, data.ALifeChaseGoalY
    if goalX == nil or goalY == nil then return false end
    local settings = Horde.settings
    if stalled and now - (tonumber(data.ALifeChaseIssuedAtMs) or 0) >= settings.pathWaitMs then return false end
    local tk = Horde.tk
    if tk.zombie == zombie and tk.fmatch ~= nil and tk.fgx == goalX and tk.fgy == goalY then return tk.fmatch end
    local finder = zombie:getPathFindBehavior2()
    if finder == nil then return false end
    local tx, ty = finder.getTargetX, finder.getTargetY
    if type(tx) ~= "function" or type(ty) ~= "function" then return false end
    local reach = settings.pathGoalTiles
    local held
    if Horde.zh.near == true then
        held = math.abs(tx(finder) - goalX) <= reach and math.abs(ty(finder) - goalY) <= reach
    else
        held = math.abs(finder:getTargetX() - goalX) <= reach and math.abs(finder:getTargetY() - goalY) <= reach
    end
    if tk.zombie == zombie then tk.fmatch, tk.fgx, tk.fgy = held, goalX, goalY end
    return held
end

function Horde.pathToken(now, reserve)
    local bucket, settings = Horde.pathBucket, Horde.settings
    if bucket.atMs == nil or now < bucket.atMs then
        bucket.atMs = now
        bucket.tokens = settings.pathBurst
    elseif now > bucket.atMs then
        bucket.tokens = math.min(settings.pathBurst, bucket.tokens + (now - bucket.atMs) * settings.pathPerSecond / 1000)
        bucket.atMs = now
    end
    if bucket.tokens < 1 + (tonumber(reserve) or 0) then return false end
    bucket.tokens = bucket.tokens - 1
    return true
end

function Horde.repathWait(data, stalled)
    local settings = Horde.settings
    if not stalled then
        data.ALifeChaseBackoffMs = nil
        return settings.repathMs
    end
    local wait = math.min(settings.repathMaxMs, (tonumber(data.ALifeChaseBackoffMs) or settings.repathMs) * 2)
    data.ALifeChaseBackoffMs = wait
    return wait
end

function Horde.rememberPreyId(actor, identity, id)
    if identity.ProjectALifeUID == nil then return end
    local known = Horde.preyIds[actor]
    if known == nil then
        if Horde.preyIdCount >= (Horde.memoLimit or 256) then Horde.preyIds, Horde.preyIdCount = {}, 0 end
        known = {}
        Horde.preyIds[actor] = known
        Horde.preyIdCount = Horde.preyIdCount + 1
    end
    known.uid, known.generation, known.id = identity.ProjectALifeUID, identity.ProjectALifeGeneration, id
end

local function pursueByLocation(zombie, actor)
    pcall(Horde.pursueStep, zombie, actor)
end

function Horde.steeringPlayerIsLocal(zombie)
    if type(getOnlinePlayers) ~= "function" then return true end
    local roster, listed = Horde.frameRoster()
    if roster == nil then roster, listed = Horde.sweepPlayers() end
    return Horde.dealt(zombie, roster, listed)
end

function Horde.steerKey(zombie)
    return zombie:getOnlineID(), zombie:getX(), zombie:getY()
end

function Horde.dealt(zombie, roster, listed)
    if roster == nil or (tonumber(listed) or 0) <= 1 then return true end
    local okZombie, zombieId, zx, zy = pcall(Horde.steerKey, zombie)
    zombieId = okZombie and tonumber(zombieId) or nil
    if zombieId == nil or zombieId < 0 then return true end
    local radiusSquared = Horde.settings.steerRadiusTiles ^ 2

    local near, localIds, marked = Horde.dealNear, Horde.dealMine, Horde.dealMarked
    for index = #near, 1, -1 do near[index] = nil end
    for index = #marked, 1, -1 do
        localIds[marked[index]] = nil
        marked[index] = nil
    end
    local nearestId, nearestSquared = nil, nil
    for index = 1, #roster do
        local man = roster[index]
        local id = man.id
        if id ~= nil then
            local squared = (man.x - zx) ^ 2 + (man.y - zy) ^ 2
            if squared <= radiusSquared then near[#near + 1] = id end
            if nearestSquared == nil or squared < nearestSquared
                    or (squared == nearestSquared and id < nearestId) then
                nearestId, nearestSquared = id, squared
            end
            if man.mine then
                localIds[id] = true
                marked[#marked + 1] = id
            end
        end
    end

    if nearestId == nil then return true end
    if #near == 0 then near[1] = nearestId end
    local pool = near
    table.sort(pool)
    return localIds[pool[(math.floor(zombieId) % #pool) + 1]] == true
end

function Horde.dropPath(zombie)
    Horde.tkTouch(zombie)
    local finder = zombie:getPathFindBehavior2()
    if finder ~= nil then finder:cancel() end
    zombie:setPath2(nil)
    if finder ~= nil then finder:reset() end
end

function Horde.releasePath(zombie)
    pcall(Horde.dropPath, zombie)
end

function Horde.clearChase(zombie, data)
    Horde.releasePath(zombie)
    data.ALifeChasePathX, data.ALifeChasePathY = nil, nil
    data.ALifeChaseTargetId = nil
    data.ALifeChaseLastX, data.ALifeChaseLastY = nil, nil
    data.ALifeChaseProgressAt = nil
    data.ALifeChaseRepathAtMs = nil
    data.ALifeChaseGoalX, data.ALifeChaseGoalY = nil, nil
    data.ALifeChaseIssuedAtMs = nil
    data.ALifeChaseTimedAtMs = nil
    data.ALifeChaseBackoffMs = nil
end

function Horde.endChase(zombie)
    if zombie == nil then return false end
    local data = Horde.dataOf(zombie)
    if data == nil or data.ALifeChasePathX == nil then return false end
    pcall(Horde.clearChase, zombie, data)
    return true
end

function Horde.isSprinter(zombie)
    local read = zombie.getSpeedType
    if type(read) ~= "function" then return false end
    if Horde.zh.near == true then return read(zombie) == 1 end
    return zombie:getSpeedType() == 1
end

function Horde.setSprint(zombie, value)
    if type(zombie.setVariable) ~= "function" then return false end
    zombie:setVariable("ALifeHordeChase", value)
    Horde.tkState(zombie)
    return true
end

function Horde.markSprint(zombie)
    local previous = Horde.sprinting[zombie]
    local okType, sprinter = pcall(Horde.isSprinter, zombie)
    local wantsSprint = okType and sprinter == true
    if previous ~= nil and (not okType or previous == wantsSprint) then return end
    if previous == nil and Horde.sprintCount >= Horde.sprintLimit then Horde.dropAllSprints() end
    local raised = false
    if wantsSprint or previous == true then
        local okSet, set = pcall(Horde.setSprint, zombie, wantsSprint)
        if okSet and set == true then
            raised = wantsSprint
        elseif previous ~= nil then
            return
        end
    end
    Horde.sprinting[zombie] = raised
    if previous == nil then Horde.sprintCount = Horde.sprintCount + 1 end
end

function Horde.dropSprint(zombie)
    local raised = Horde.sprinting[zombie]
    if raised == nil then return end
    Horde.sprinting[zombie] = nil
    Horde.sprintCount = math.max(0, Horde.sprintCount - 1)
    if raised == true then pcall(Horde.setSprint, zombie, false) end
end

function Horde.dropAllSprints()
    for zombie, raised in pairs(Horde.sprinting) do
        if raised == true then pcall(Horde.setSprint, zombie, false) end
    end
    Horde.sprinting, Horde.sprintCount = {}, 0
end

function Horde.setLunge(zombie, value)
    if type(zombie.setVariable) ~= "function" then return false end
    zombie:setVariable("ALifeHordeLunge", value)
    Horde.tkState(zombie)
    return true
end

function Horde.lungeLine(zombie, actor)
    if LosUtil == nil or type(LosUtil.lineClear) ~= "function" or type(getCell) ~= "function" then return true end
    local zx, zy, zz = Horde.positionOf(zombie)
    local ax, ay, az = Horde.positionOf(actor)
    if zx == nil or ax == nil then return false end
    local okCell, cell = pcall(getCell)
    if not okCell or cell == nil then return false end
    local ok, result = pcall(LosUtil.lineClear, cell, math.floor(zx), math.floor(zy), math.floor(zz),
        math.floor(ax), math.floor(ay), math.floor(az), false)
    if not ok or result == nil then return false end
    local outcomes = LosUtil.TestResults
    if outcomes ~= nil and outcomes.Blocked ~= nil and type(result) ~= "string" then
        return result ~= outcomes.Blocked and result ~= outcomes.ClearThroughClosedDoor
    end
    local name = tostring(result)
    return name ~= "Blocked" and name ~= "ClearThroughClosedDoor"
end

function Horde.isLungeState(state)
    if type(state) == "string" and Horde.perf24memo == true then return Horde.lungeKnown(state) end
    if type(state) ~= "string" then state = tostring(state or "") end
    return string.sub(state, 1, 5) == "lunge"
end

Horde.lungeMemo, Horde.lungeMemoSize = {}, 0

function Horde.lungeKnown(state)
    local known = Horde.lungeMemo[state]
    if known ~= nil then return known end
    local head = string.sub(state, 1, 5)
    local lunge = head == "lunge"
    if Horde.lungeMemoSize >= (Horde.memoLimit or 256) then
        Horde.lungeMemo, Horde.lungeMemoSize = {}, 0
    end
    Horde.lungeMemo[state] = lunge
    Horde.lungeMemoSize = Horde.lungeMemoSize + 1
    return lunge
end

function Horde.coneFacing(zombie, actor, degrees)
    local ahead = zombie:getForwardDirection()
    local zx, zy
    if Horde.tk.zombie == zombie then zx, zy = Horde.positionOf(zombie) else zx, zy = zombie:getX(), zombie:getY() end
    local ax, ay = Horde.nearActorXY(zombie, actor)
    local dx, dy = ax - zx, ay - zy
    local fx, fy = ahead:getX(), ahead:getY()
    local scale = math.sqrt((dx * dx + dy * dy) * (fx * fx + fy * fy))
    if scale <= 0.0001 then return false end
    return (fx * dx + fy * dy) / scale >= math.cos(math.rad(degrees))
end

function Horde.lungeCone(zombie, actor, lunging)
    local degrees = Horde.coneDegrees()
    if lunging then degrees = degrees + 25 end
    if degrees >= 180 then return true end
    if Horde.perf24cone == true then
        local okCone, faced = pcall(Horde.coneFacing, zombie, actor, degrees)
        return okCone and faced == true
    end
    local ok, facing = pcall(function()
        local forward = zombie:getForwardDirection()
        local zx, zy
        if Horde.tk.zombie == zombie then zx, zy = Horde.positionOf(zombie) else zx, zy = zombie:getX(), zombie:getY() end
        local dx, dy = actor:getX() - zx, actor:getY() - zy
        local fx, fy = forward:getX(), forward:getY()
        local scale = math.sqrt((dx * dx + dy * dy) * (fx * fx + fy * fy))
        if scale <= 0.0001 then return false end
        return (fx * dx + fy * dy) / scale >= math.cos(math.rad(degrees))
    end)
    return ok and facing == true
end

function Horde.lungeReady(zombie, actor, row)
    local reach = tonumber(Horde.settings.lungeTiles) or 3.5
    if row == nil or row.flat > reach * reach or row.out == true then return false end
    if not Horde.lungeCone(zombie, actor, Horde.lunging[zombie] == true) then return false end
    local okType, sprinter = pcall(Horde.isSprinter, zombie)
    if okType and sprinter == true then return false end
    if Horde.zh.near == true then
        local crawl = zombie.isCrawling
        if type(crawl) == "function" and crawl(zombie) == true then return false end
    elseif type(zombie.isCrawling) == "function" and zombie:isCrawling() == true then return false end
    if Horde.lunging[zombie] == true then return true end
    return Horde.lungeLine(zombie, actor)
end

function Horde.markLunge(zombie, wanted)
    wanted = wanted == true
    if wanted == (Horde.lunging[zombie] == true) then return end
    local ok, set = pcall(Horde.setLunge, zombie, wanted)
    if not ok or set ~= true then return end
    if wanted then Horde.lunging[zombie] = true else Horde.lunging[zombie] = nil end
    if wanted then Horde.metrics.lunges = (Horde.metrics.lunges or 0) + 1 end
end

function Horde.lungeStep(zombie, actor, row)
    local ready = Horde.lungeReady(zombie, actor, row)
    if ready and Horde.lungeHeld ~= nil and Horde.lungeHeld(zombie, actor) then ready = false end
    local started = ready and Horde.lunging[zombie] ~= true
    Horde.markLunge(zombie, ready)
    if started and Horde.lunging[zombie] == true then
        local zfight = Horde.zfightOf()
        if zfight ~= nil then
            local ax, ay = Horde.positionOf(actor)
            pcall(zfight.noteLunge, zombie, actor, row ~= nil and row.flat or 0, zfight.faceDegrees(zombie, ax, ay), getTimestampMs())
        end
    end
end

function Horde.dropLunge(zombie)
    if Horde.lunging[zombie] ~= nil then Horde.markLunge(zombie, false) end
end

function Horde.keepSteered(zombie)
    if WalkTowardState == nil or type(zombie.getCurrentState) ~= "function" or type(zombie.isMoving) ~= "function" then return false end
    local state = zombie:getCurrentState()
    if state == WalkTowardState.instance() then return false end
    if PathFindState ~= nil and state == PathFindState.instance() then return false end
    if zombie:isMoving() ~= true then return false end
    zombie:changeState(WalkTowardState.instance())
    Horde.tkState(zombie)
    Horde.metrics.resteered = (Horde.metrics.resteered or 0) + 1
    return true
end

function Horde.settleStep(zombie)
    if WalkTowardState == nil or ZombieIdleState == nil or zombie.getCurrentState == nil then return false end
    if zombie:getCurrentState() ~= WalkTowardState.instance() then return false end
    zombie:changeState(ZombieIdleState.instance())
    Horde.tkState(zombie)
    if Horde.hitOn("zt_chase_walkstate") and type(zombie.setMoving) == "function" then zombie:setMoving(false) end
    Horde.metrics.settled = (Horde.metrics.settled or 0) + 1
    return true
end

function Horde.settle(zombie)
    local ok, settled = pcall(Horde.settleStep, zombie)
    return ok and settled == true
end

function Horde.settleFree(zombie, memory)
    if memory ~= nil and memory.drawnUntilMs ~= nil then return false end
    local ok, target = pcall(zombie.getTarget, zombie)
    if not ok or target ~= nil then return false end
    return Horde.settle(zombie)
end

function Horde.wake(zombie)
    local ok, parked = pcall(zombie.isUseless, zombie)
    if ok and parked == true then pcall(zombie.setUseless, zombie, false) end
end

function Horde.applyHold(zombie, now)
    local data = Horde.zdata(zombie)
    local record = data.ALifeHold
    if type(record) ~= "table" then
        record = { sinceMs = now }
        data.ALifeHold = record
    end
    record.renewedAtMs = now
    local tk = Horde.tk
    if tk.zombie == zombie and tk.held == true then return end

    if Horde.isLungeState(actionState(zombie)) then
        if ZombieIdleState == nil or type(ZombieIdleState.instance) ~= "function"
                or type(zombie.changeState) ~= "function" then return false end
        zombie:changeState(ZombieIdleState.instance())
        Horde.tkState(zombie)
    end
    zombie:setTarget(nil)
    zombie:clearAggroList()
    if tk.zombie == zombie then tk.held = true end
end

function Horde.hold(zombie, now)
    pcall(Horde.applyHold, zombie, now)
end

function Horde.release(zombie)
    if zombie == nil then return false end

    if zombie.hasModData ~= nil and zombie:hasModData() == false then return false end
    local ok, data = pcall(zombie.getModData, zombie)
    if not ok or type(data) ~= "table" or data.ALifeHold == nil then return false end
    data.ALifeHold = nil
    return true
end

function Horde.unstick(zombie, now)
    if Horde.bites[zombie] ~= nil then return end
    if zombie == nil then return end
    local data = Horde.dataOf(zombie)
    Horde.shareHead(zombie, data)
    local record = data ~= nil and data.ALifeHold or nil
    local stale = type(record) == "table"
        and (tonumber(now) or 0) - (tonumber(record.renewedAtMs) or 0) > Horde.settings.holdLeaseMs
    if stale and Horde.sprinting[zombie] ~= nil then Horde.dropSprint(zombie) end
    if stale and Horde.release(zombie) then
        Horde.metrics.unstuck = (Horde.metrics.unstuck or 0) + 1
    end
end

local function stopPursuit(zombie)
    Horde.stopAggro(zombie)
    local released = Horde.release(zombie)
    local ended = Horde.endChase(zombie)
    Horde.dropLunge(zombie)
    if Horde.sprinting[zombie] ~= nil then Horde.dropSprint(zombie) end
    return released or ended
end

Horde.playerClaims = setmetatable({}, { __mode = "k" })

function Horde.isPlayer(body)
    if body == nil or type(instanceof) ~= "function" then return false end
    if instanceof(body, "IsoPlayer") ~= true then return false end
    if type(body.isAnimal) ~= "function" then return true end
    local ok, animal = pcall(body.isAnimal, body)
    return not (ok and animal == true)
end

Horde.zhpLogged = 0

function Horde.zhpProbe(zombie, attacker, bodyPart, weapon)
    local probe = ProjectALife.ZhpProbe
    if probe ~= nil and probe.on() then return probe.hit(zombie, attacker, bodyPart, weapon) end
    if Horde.zhpLogged >= 8 then return end
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or not lab.enabled("zombie_hp_guard") then return end
    Horde.zhpLogged = Horde.zhpLogged + 1
    pcall(function()
        local lore = type(SandboxVars) == "table" and SandboxVars.ZombieLore or nil
        local version, mods = "?", ""
        if type(getCore) == "function" then version = tostring(getCore():getVersion()) end
        if type(getActivatedMods) == "function" then
            local list = getActivatedMods()
            for index = 0, list:size() - 1 do mods = mods .. tostring(list:get(index)) .. "," end
        end
        local low, high = "?", "?"
        if weapon ~= nil and type(weapon.getMinDamage) == "function" then
            low, high = string.format("%.2f", weapon:getMinDamage()), string.format("%.2f", weapon:getMaxDamage())
        end
        print("[ALIFE-ZHP] hit zombie=" .. tostring(zombie:getID()) .. " health=" .. string.format("%.2f", zombie:getHealth())
            .. " part=" .. tostring(bodyPart) .. " weapon=" .. tostring(weapon ~= nil and weapon:getFullType() or "none")
            .. " dmg=" .. low .. "-" .. high .. " toughness=" .. tostring(type(lore) == "table" and lore.Toughness or "?")
            .. " mp=" .. tostring(type(isClient) == "function" and isClient() == true)
            .. " version=" .. version .. " mods=" .. string.sub(mods, 1, 600))
    end)
end

function Horde.onPlayerHitZombie(zombie, attacker, bodyPart, weapon)
    if zombie == nil or attacker == nil or not Horde.enabled then return end
    if type(instanceof) ~= "function" or not instanceof(attacker, "IsoPlayer") then return end
    if isOwnedActor(zombie) then return end
    Horde.zhpProbe(zombie, attacker, bodyPart, weapon)
    Horde.playerClaims[zombie] = { player = attacker, untilMs = getTimestampMs() + Horde.settings.hitWindowMs }
    Horde.recallFar(zombie)
end

function Horde.yieldToPlayer(zombie, now)
    if Horde.bites[zombie] ~= nil then return false end
    local claim = Horde.playerClaims[zombie]
    if claim == nil then return false end
    if now >= claim.untilMs or not isAlive(claim.player)
            or claim.player:getCurrentSquare() == nil then
        Horde.playerClaims[zombie] = nil
        return false
    end
    if not claim.released then
        stopPursuit(zombie)
        Horde.wake(zombie)
        local px, py = Horde.positionOf(claim.player)
        local zx, zy = Horde.positionOf(zombie)
        if px == nil or zx == nil or Horde.touching(px - zx, py - zy) then return true end
        local ok = pcall(zombie.setTarget, zombie, claim.player)
        if not ok then return false end
        claim.released = true
    end
    return true
end

function Horde.handBack(zombie, now, memory, choice, spotted)
    if stopPursuit(zombie) then
        Horde.metrics.reclaimed = Horde.metrics.reclaimed + 1
        if not spotted then Horde.settle(zombie) end
    end
    local look = Horde.look
    if look.claimPlayer ~= nil and choice.body == look.claimPlayer then Horde.yieldToPlayer(zombie, now) end
    if look.actors == 0 then
        chaseMemory[zombie] = nil
        return
    end
    Horde.remember(zombie, memory, choice.body, "player", nil, now, choice.reason == "bump")
end

Horde.enabled = true

Horde.perf10 = true
Horde.foreignHoldMs, Horde.edgeHoldMs, Horde.widthHoldMs = 250, 100, 5000
Horde.recallGapMs, Horde.crowdScanCap = 1000, 32
Horde.foreignOkAt = setmetatable({}, Horde.weakShared)
Horde.edgeMemo = setmetatable({}, Horde.weakShared)
Horde.widthMemo, Horde.widthEpochAt = setmetatable({}, Horde.weakShared), nil
Horde.recallAtMs, Horde.recallPending = nil, nil

function Horde.throttleReset(full)
    Horde.foreignOkAt = setmetatable({}, Horde.weakShared)
    Horde.edgeMemo = setmetatable({}, Horde.weakShared)
    Horde.widthMemo, Horde.widthEpochAt = setmetatable({}, Horde.weakShared), nil
    if full == true then Horde.recallAtMs, Horde.recallPending = nil, nil end
end

function Horde.foreignBody(zombie)
    local allies = ProjectALife.ForeignAllies
    if allies == nil then return false end
    local stamp = Horde.perf10 == true and Horde.frameNowMs or nil
    if stamp == nil then return allies.is(zombie) end
    local at = Horde.foreignOkAt[zombie]
    if at ~= nil and stamp >= at and stamp - at < Horde.foreignHoldMs then return false end
    if allies.is(zombie) then return true end
    Horde.foreignOkAt[zombie] = stamp
    return false
end

function Horde.recallHeld(now)
    now = now or Horde.frameNowMs or getTimestampMs()
    local last = Horde.recallAtMs
    if last ~= nil and now >= last and now - last < Horde.recallGapMs then
        Horde.recallPending = true
        Horde.metrics.recallDeferred = (Horde.metrics.recallDeferred or 0) + 1
        return true
    end
    Horde.recallAtMs, Horde.recallPending = now, nil
    return false
end

function Horde.recallFlush(now)
    local last = Horde.recallAtMs
    if Horde.perf10 == true and last ~= nil and now >= last and now - last < Horde.recallGapMs then return end
    Horde.recallPending = nil
    Horde.recallAllFar(now)
end

function Horde.edgeStore(from, to, now, open, fence)
    local row = Horde.edgeMemo[from]
    if row == nil then
        row = {}
        Horde.edgeMemo[from] = row
    end
    local hit = row[to]
    if hit == nil then
        hit = {}
        row[to] = hit
    end
    hit.at, hit.open, hit.fence = now, open, fence
end

function Horde.steersHere(zombie)
    if Horde.zh.near == true then
        if Horde.steerMarked(zombie) then return false end
    elseif isOwnedActor(zombie) then return false end
    if Horde.foreignBody(zombie) then return false end
    local okRemote, remote = pcall(zombie.isRemoteZombie, zombie)
    if not okRemote or remote ~= true then return true end
    if Horde.steeringPlayerIsLocal(zombie) then return true end
    Horde.stopAggro(zombie)
    Horde.metrics.remoteSkipped = (Horde.metrics.remoteSkipped or 0) + 1

    if Horde.sprinting[zombie] ~= nil then Horde.dropSprint(zombie) end
    return false
end

function Horde.ownedTarget(target)
    local stamp = Horde.frameNowMs
    if stamp == nil or Horde.perf.front ~= true then return isOwnedActor(target) end
    if Horde.ownedStamp ~= stamp or Horde.ownedUses >= 2048 then
        Horde.ownedStamp, Horde.ownedUses, Horde.ownedMemo = stamp, 0, {}
    end
    local known = Horde.ownedMemo[target]
    if known ~= nil then
        Horde.ownedUses = Horde.ownedUses + 1
        return known
    end
    known = isOwnedActor(target)
    Horde.ownedMemo[target] = known
    return known
end

function Horde.clearNativeActorTarget(zombie)
    if zombie == nil then return false end
    local target
    if Horde.targetScope == zombie then
        target = Horde.scopeTarget
    else
        local look = zombie.getTarget
        if type(look) ~= "function" then return false end
        target = look(zombie)
    end
    if target == nil or not Horde.ownedTarget(target) then return false end
    if type(zombie.setTarget) ~= "function" or type(zombie.clearAggroList) ~= "function" then return false end
    if not Horde.steersHere(zombie) then return false end
    if Horde.isLungeState(actionState(zombie)) then
        if ZombieIdleState == nil or type(ZombieIdleState.instance) ~= "function"
                or type(zombie.changeState) ~= "function" then return false end
        zombie:changeState(ZombieIdleState.instance())
        Horde.tkState(zombie)
    end
    zombie:setTarget(nil)
    zombie:clearAggroList()
    Horde.tkTouch(zombie)
    return true
end

function Horde.mutantBusy(zombie)
    local adapter = ProjectALife.MutantsAdapter
    if adapter == nil or type(adapter.protects) ~= "function" or not adapter.protects(zombie) then return false end
    if Horde.bites[zombie] ~= nil then
        Horde.bites[zombie] = nil
        Horde.biteCount = math.max(0, (Horde.biteCount or 0) - 1)
    end
    return true
end

function Horde.touching(dx, dy)
    local reach = tonumber(Horde.settings.touchTiles) or 0.05
    return dx * dx + dy * dy < reach * reach
end

function Horde.lungeGuard(zombie)
    local read = zombie.getTarget
    if type(read) ~= "function" then return false end
    local target = read(zombie)
    local scoped = Horde.targetScope == zombie
    if scoped then Horde.scopeTarget = target end
    if target == nil then return false end
    if scoped then
        local state = actionState(zombie)
        if not Horde.isLungeState(state) then return false end
    end
    local zx, zy = Horde.positionOf(zombie)
    local tx, ty = Horde.positionOf(target)
    if zx == nil or tx == nil or not Horde.touching(tx - zx, ty - zy) then return false end
    if not scoped and not Horde.isLungeState(actionState(zombie)) then return false end
    if scoped then Horde.targetScope = nil end
    if ZombieIdleState ~= nil and type(ZombieIdleState.instance) == "function"
            and type(zombie.changeState) == "function" then
        zombie:changeState(ZombieIdleState.instance())
    end
    if type(zombie.setTarget) == "function" then zombie:setTarget(nil) end
    if type(zombie.clearAggroList) == "function" then zombie:clearAggroList() end
    Horde.metrics.lungeGuarded = (Horde.metrics.lungeGuarded or 0) + 1
    return true
end

-- full thinks per frame; a deferred zombie stays due and is served oldest first
Horde.cap = { limit = 32, nearTiles = 6, maxWaitMs = 250,
    stampMs = nil, fresh = 0, invited = 0, queue = {},
    waiting = setmetatable({}, { __mode = "k" }), invite = setmetatable({}, { __mode = "k" }),
    since = setmetatable({}, { __mode = "k" }) }

function Horde.capReset()
    local cap = Horde.cap
    cap.stampMs, cap.fresh, cap.invited, cap.queue = nil, 0, 0, {}
    cap.waiting = setmetatable({}, { __mode = "k" })
    cap.invite = setmetatable({}, { __mode = "k" })
    cap.since = setmetatable({}, { __mode = "k" })
end

-- new frame: an invited zombie that never came loses its place, the oldest waiting ones are invited
function Horde.capRoll(stamp)
    local cap = Horde.cap
    local queue, count, invited = {}, 0, 0
    for index = 1, #cap.queue do
        local zombie = cap.queue[index]
        if zombie ~= nil and cap.waiting[zombie] ~= nil then
            if cap.invite[zombie] ~= nil then
                cap.invite[zombie], cap.waiting[zombie] = nil, nil
            else
                count = count + 1
                queue[count] = zombie
            end
        end
    end
    while invited < cap.limit and invited < count do
        invited = invited + 1
        cap.invite[queue[invited]] = true
    end
    cap.queue, cap.invited, cap.fresh, cap.stampMs = queue, invited, 0, stamp
end

function Horde.capServe(zombie)
    local cap = Horde.cap
    cap.waiting[zombie], cap.invite[zombie], cap.since[zombie] = nil, nil, nil
    return false
end

-- contact, a bite, a shove, a lunge or an attack never waits
function Horde.capHot(zombie)
    if Horde.bites[zombie] ~= nil or Horde.shoves[zombie] ~= nil then return true end
    local zx, zy = Horde.positionOf(zombie)
    if zx == nil or zy == nil then return true end
    refreshActorCache()
    local reach = Horde.cap.nearTiles
    if Horde.nearContact(zombie, zx, zy, reach * reach) then return true end
    local state = Horde.actionStateOf(zombie)
    return Horde.isLungeState(state) or string.sub(state, 1, 6) == "attack"
end

-- true = this due think waits for a later frame
function Horde.capHold(zombie, now)
    local cap = Horde.cap
    local stamp = Horde.frameNowMs
    if stamp == nil then return false end
    if cap.stampMs ~= stamp then Horde.capRoll(stamp) end
    if cap.invite[zombie] ~= nil then return Horde.capServe(zombie) end
    if cap.waiting[zombie] == nil and cap.fresh < cap.limit - cap.invited then
        cap.fresh = cap.fresh + 1
        return Horde.capServe(zombie)
    end
    local since = cap.since[zombie]
    if since ~= nil and (now - since >= cap.maxWaitMs or now < since) then
        Horde.metrics.capOverdue = (Horde.metrics.capOverdue or 0) + 1
        return Horde.capServe(zombie)
    end
    if Horde.capHot(zombie) then
        Horde.metrics.capNear = (Horde.metrics.capNear or 0) + 1
        return Horde.capServe(zombie)
    end
    if cap.waiting[zombie] == nil then
        cap.waiting[zombie] = true
        cap.queue[#cap.queue + 1] = zombie
        if since == nil then cap.since[zombie] = now end
    end
    Horde.metrics.capDeferred = (Horde.metrics.capDeferred or 0) + 1
    return true
end

-- True when this update would only have run steps that do nothing for this zombie: its beat is not due yet (and it
-- has had one, so the beat phase is set), it has no bite, shove or car strike of its own, and no engine target (the
-- lunge guard and the native-target clear only act on a target). Foreign and mutant bodies never get a beat, so
-- they still reach their own early returns.
function Horde.betweenBeats(zombie)
    local due = nextThinkAt[zombie]
    if due == nil or (Horde.frameNowMs or getTimestampMs()) >= due then return false end
    if Horde.bites[zombie] ~= nil or Horde.shoves[zombie] ~= nil then return false end
    local car = ProjectALife.ZombieCarAttack
    if car ~= nil and car.live > 0 and (type(car.strikes) ~= "table" or car.strikes[zombie] ~= nil) then return false end
    local read = zombie.getTarget
    if type(read) ~= "function" then return false end
    return read(zombie) == nil
end

function Horde.onZombieUpdate(zombie)
    if not Horde.enabled or zombie == nil then return end
    if Horde.tk.zombie ~= nil then Horde.tkReset() end
    local skipUntil = Horde.farSkip[zombie]
    if skipUntil ~= nil then
        if (Horde.frameNowMs or getTimestampMs()) < skipUntil and Horde.bites[zombie] == nil
                and Horde.shoves[zombie] == nil then
            Horde.metrics.farSkipped = (Horde.metrics.farSkipped or 0) + 1
            return
        end
        Horde.farSkip[zombie] = nil
    end
    if Horde.perf.fastPath == true and Horde.betweenBeats(zombie) then
        Horde.headScope, Horde.headData, Horde.headUses = nil, nil, 0
        Horde.targetScope, Horde.scopeTarget = nil, nil
        return
    end
    if Horde.foreignBody(zombie) then return end
    if ProjectALife.MutantsAdapter ~= nil and Horde.mutantBusy(zombie) then return end
    Horde.headScope, Horde.headData, Horde.headUses = nil, nil, 0
    Horde.targetScope = Horde.perf.front and zombie or nil
    Horde.lungeGuard(zombie)
    if Horde.zh.near ~= true or Horde.targetScope ~= zombie or Horde.scopeTarget ~= nil then
        Horde.clearNativeActorTarget(zombie)
    end
    Horde.targetScope, Horde.scopeTarget = nil, nil
    if (Horde.shoveCount or 0) > 0 and Horde.shoves[zombie] ~= nil then Horde.shoveStep(zombie) end
    local cleared = true
    local carAttack = ProjectALife.ZombieCarAttack
    if carAttack ~= nil and carAttack.live > 0 then
        carAttack.advance(zombie, Horde.frameNowMs or getTimestampMs())
    end

    if (Horde.biteCount or 0) > 0 and Horde.bites[zombie] ~= nil then
        cleared = false
        if not Horde.steersHere(zombie) then return end
        if advanceBite(zombie) then return end
    end

    local now = Horde.frameNowMs or getTimestampMs()
    if Horde.perf22 == true and not (Horde.zh.near == true and Horde.zh.beat == true)
            and not (Horde.perf29 == true and Horde.cap.waiting[zombie] ~= nil)
            and Horde.nearGate(zombie, now, nextThinkAt[zombie]) then return end
    local due = nextThinkAt[zombie]
    if due ~= nil and now < due then return end
    if Horde.perf.thinkCap == true and Horde.stepCapHold(zombie, now, due) then return end
    nextThinkAt[zombie] = now + Horde.thinkIntervalMs

    if due == nil then
        Horde.beatPhase = (Horde.beatPhase + 37) % Horde.thinkIntervalMs
        nextThinkAt[zombie] = nextThinkAt[zombie] - Horde.beatPhase
    end
    if Horde.farBeats[zombie] ~= nil then Horde.farBeats[zombie] = nil end
    if not Horde.steersHere(zombie) then return end

    if not isAlive(zombie) then Horde.stopAggro(zombie); Horde.dropSprint(zombie); chaseMemory[zombie] = nil; return end
    if Horde.perf29 == true and Horde.capHold(zombie, now) then
        nextThinkAt[zombie] = due
        return
    end
    Horde.tkBegin(zombie)
    if Horde.tk.zombie == zombie then Horde.tk.steers = true end
    if Horde.steerBody ~= nil then Horde.steerSeed(zombie) end
    Horde.think(zombie, now, cleared)
    if Horde.tk.zombie ~= nil then Horde.tkReset() end
    Horde.headScope, Horde.headData, Horde.headUses = nil, nil, 0
end

-- #424: a limit on horde think steps per frame. Past the limit, a zombie whose beat is due keeps it due and tries
-- again next frame, unless it is in contact (bite, shove, within reach of prey, lunging or attacking) or its beat is
-- already maxLateMs overdue; those think anyway and count toward the limit. A zombie that has never had a beat is
-- not held, so its beat phase is set as before. So a crowd costs at most about perFrame think steps a frame plus the
-- ones that waited too long, and no zombie's beat slips by more than maxLateMs. perFrame follows the sandbox option
-- Zombies_ThinkCapPerFrame (0 = no limit), maxLateMs the option Zombies_ThinkCapLateMs.
Horde.stepCap = { perFrame = 16, maxLateMs = 200, stampMs = nil, used = 0 }

function Horde.stepCapHold(zombie, now, due)
    local cap = Horde.stepCap
    local stamp = Horde.frameNowMs
    if stamp == nil or due == nil or cap.perFrame <= 0 then return false end
    if cap.stampMs ~= stamp then cap.stampMs, cap.used = stamp, 0 end
    local metrics = Horde.metrics
    if cap.used < cap.perFrame then
        cap.used = cap.used + 1
        return false
    end
    if now - due >= cap.maxLateMs then
        cap.used = cap.used + 1
        metrics.capLate = (metrics.capLate or 0) + 1
        return false
    end
    if Horde.nearHot(zombie) then
        cap.used = cap.used + 1
        metrics.capHot = (metrics.capHot or 0) + 1
        return false
    end
    metrics.capHeld = (metrics.capHeld or 0) + 1
    return true
end

Horde.near = { ms = 100, stride = 2, contactTiles = 2.5, tier = 4, rowCap = 1024,
    at = {}, frame = {}, rows = 0, seq = 0, frameNo = 0, stampMs = nil }

function Horde.nearReset()
    local near = Horde.near
    if near.rows > 0 then near.at, near.frame, near.rows = {}, {}, 0 end
    near.stampMs = nil
end

function Horde.nearTier()
    local perf = ProjectALife.Perf
    return perf ~= nil and (tonumber(perf.index) or 1) >= Horde.near.tier
end

function Horde.nearContact(zombie, zx, zy, reach)
    local rows = Horde.preyRows(actorCache)
    for index = 1, #rows do
        local row = rows[index]
        if row.body ~= zombie then
            local dx, dy = zx - row.x, zy - row.y
            if dx * dx + dy * dy <= reach then return true end
        end
    end
    local roster = Horde.frameRoster()
    if roster == nil then return true end
    for index = 1, #roster do
        local man = roster[index]
        if man.x ~= nil and man.y ~= nil then
            local dx, dy = zx - man.x, zy - man.y
            if dx * dx + dy * dy <= reach then return true end
        end
    end
    return false
end

function Horde.nearHot(zombie)
    if Horde.bites[zombie] ~= nil or Horde.shoves[zombie] ~= nil then return true end
    local zx, zy = Horde.positionOf(zombie)
    if zx == nil or zy == nil then return true end
    local reach = Horde.near.contactTiles
    if Horde.nearContact(zombie, zx, zy, reach * reach) then return true end
    local state = Horde.actionStateOf(zombie)
    return Horde.isLungeState(state) or string.sub(state, 1, 6) == "attack"
end

function Horde.nearHold(zombie, now)
    local near = Horde.near
    local stamp = Horde.frameNowMs
    if stamp == nil or not Horde.nearTier() then
        if near.rows > 0 then Horde.nearReset() end
        return false
    end
    if near.stampMs ~= stamp then near.stampMs, near.frameNo = stamp, near.frameNo + 1 end
    local metrics = Horde.metrics
    if Horde.nearHot(zombie) then
        metrics.nearHot = (metrics.nearHot or 0) + 1
        return false
    end
    local at, ms = near.at[zombie], near.ms
    local stride = near.stride
    if Horde.perf23 == true then ms, stride = Horde.budgetNear(ms, stride) end
    if at ~= nil and now >= at - 2 * ms and (now < at or near.frameNo < (near.frame[zombie] or 0)) then
        metrics.nearHeld = (metrics.nearHeld or 0) + 1
        if ms ~= near.ms or stride ~= near.stride then metrics.budgetHeld = (metrics.budgetHeld or 0) + 1 end
        return true
    end
    if at == nil then
        if near.rows >= near.rowCap then near.at, near.frame, near.rows = {}, {}, 0 end
        near.rows = near.rows + 1
        near.seq = (near.seq + 1) % 9973
        near.at[zombie] = now + (near.seq * 37) % ms
        near.frame[zombie] = near.frameNo + 1 + near.seq % near.stride
    else
        near.at[zombie] = now + ms
        near.frame[zombie] = near.frameNo + stride
    end
    metrics.nearThinks = (metrics.nearThinks or 0) + 1
    return false
end

function Horde.nearGate(zombie, now, due)
    if Horde.zh.beat == true then return false end
    if due == nil or now < due then return false end
    return Horde.nearHold(zombie, now)
end

function Horde.budgetNear(ms, stride)
    local perf = ProjectALife.Perf
    local b = nil
    if perf ~= nil then b = perf.budget end
    if type(b) ~= "table" then return ms, stride end
    local f = tonumber(b.horde) or 1
    if f <= 1 or (tonumber(perf.index) or 1) < (tonumber(b.tier) or 4) then return ms, stride end
    local wide = stride * f
    local frames = tonumber(b.hordeFrames) or 1
    if wide > frames then wide = frames end
    if wide < stride then wide = stride end
    local long = ms * f
    local cap = tonumber(b.hordeMaxGapMs) or ms
    if long > cap then long = cap end
    if long < ms then long = ms end
    return long, wide
end

function Horde.zombieEntry(zombie)
    local probe = ProjectALife.Profiler
    local mark = probe ~= nil and probe.sampling and probe.nowMs() or nil
    Horde.onZombieUpdate(zombie)
    if mark ~= nil then probe.span("horde_zombie", mark) end
end

Horde.lyingUp = setmetatable({}, Horde.weakShared)
Horde.lyingHoldMs = 150

function Horde.lyingFlags(zombie, now)
    local memo = Horde.perf.perf6 == true and now ~= nil
    if memo then
        local at = Horde.lyingUp[zombie]
        if at ~= nil and now >= at and now - at < Horde.lyingHoldMs then return false end
    end
    local lying = zombie:isProne() == true or zombie:isOnFloor() == true
        or zombie:isKnockedDown() == true or zombie:isCrawling() == true
        or zombie:getVariableBoolean("bOnFloor") == true
    if memo then
        if lying then Horde.lyingUp[zombie] = nil else Horde.lyingUp[zombie] = now end
    end
    return lying
end

function Horde.slowBeat(zombie, now, ms)
    local interval = Horde.thinkIntervalMs
    local extra = (tonumber(ms) or interval) - interval
    if extra <= 0 then return end
    nextThinkAt[zombie] = (nextThinkAt[zombie] or now + interval) + extra
    Horde.farBeats[zombie] = true
end

function Horde.plainBeat(zombie, now)
    local due, interval = nextThinkAt[zombie], Horde.thinkIntervalMs
    if due ~= nil and due > now + interval then
        nextThinkAt[zombie] = due - math.floor((due - now) / interval) * interval
    end
end

function Horde.zfarOn()
    return Horde.labOn("zfar_attract") ~= false
end

function Horde.spreadOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("horde_recall_stagger") == true
end

function Horde.recallSpread(now)
    local seq = Horde.recallSeq or 0
    local beats, skips = Horde.farBeats, Horde.farSkip
    local any = false
    for zombie in pairs(beats) do
        now = now or Horde.frameNowMs or getTimestampMs()
        Horde.plainBeat(zombie, now)
        seq = (seq + 1) % 9973
        local due = nextThinkAt[zombie]
        if due ~= nil then
            if due < now then due = now end
            nextThinkAt[zombie] = due + (seq * 37) % 200
        end
        any = true
    end
    if any then Horde.farBeats = {} end
    if Horde.zfarOn() or Horde.hitOn("combat4_horde_cull") then
        for zombie in pairs(skips) do
            now = now or Horde.frameNowMs or getTimestampMs()
            seq = (seq + 1) % 9973
            skips[zombie] = now + (seq * 37) % 200
        end
    end
    Horde.recallSeq = seq
end

function Horde.recallAllFar(now)
    if Horde.perf10 == true and Horde.recallHeld(now) then return end
    if Horde.spreadOn() then
        Horde.recallSpread(now)
        if Horde.fx.live == true then Horde.fxClear() end
        return
    end
    if Horde.hitOn("combat4_horde_cull") then Horde.farSkip = {} end
    local any = false
    for zombie in pairs(Horde.farBeats) do
        now = now or Horde.frameNowMs or getTimestampMs()
        Horde.plainBeat(zombie, now)
        any = true
    end
    if any then Horde.farBeats = {} end
    if Horde.zfarOn() then
        for zombie in pairs(Horde.farSkip) do Horde.farSkip[zombie] = nil end
    end
    if Horde.fx.live == true then Horde.fxClear() end
end

function Horde.recallFar(zombie)
    if Horde.fx.empty[zombie] ~= nil then Horde.emptyDrop(zombie) end
    if Horde.farBeats[zombie] == nil then return end
    Horde.farBeats[zombie] = nil
    Horde.plainBeat(zombie, Horde.frameNowMs or getTimestampMs())
end

Horde.zcap = { on = false, limit = 8, edgeTiles = 10, untilMs = nil, used = 0, due = {}, set = {}, rows = 0, rowCap = 1024 }

function Horde.zfarTune(settings)
    local lab = ProjectALife.Experiments
    local known = lab ~= nil and type(lab.enabled) == "function"
    local cap = Horde.zcap
    cap.limit = math.floor(Horde.sandboxNumber("Zombies_FarPullPerBeat", 8, 0, 64))
    cap.on = known and lab.enabled("perf20_zfar_cap") == true and cap.limit > 0
    if cap.on ~= true and cap.rows > 0 then cap.due, cap.set, cap.rows = {}, {}, 0 end
    if known and lab.enabled("perf20_npc_hear") == true then
        settings.npcHearTiles = Horde.sandboxNumber("Combat_NpcHearTiles", 10, 4, 30)
    else
        settings.npcHearTiles = 10
    end
end

function Horde.zfarEdge(now, zx, zy, edge)
    local cache = Horde.markRows(now)
    local rows, xs, ys = cache.marks, cache.xs, cache.ys
    for index = 1, cache.count do
        local reach = math.sqrt(tonumber(rows[index].radiusSquared) or 0) + edge
        local dx, dy = zx - xs[index], zy - ys[index]
        if dx * dx + dy * dy < reach * reach then return true end
    end
    return false
end

function Horde.zfarRelease(zombie)
    local cap = Horde.zcap
    if cap.due[zombie] == nil then return end
    cap.due[zombie], cap.set[zombie] = nil, nil
    if cap.rows > 0 then cap.rows = cap.rows - 1 end
end

function Horde.zfarCapBeat(zombie, now, zx, zy, markedMs)
    local cap = Horde.zcap
    local idle = Horde.farIdleMs()
    if idle <= markedMs then return markedMs end
    local beat = tonumber(Horde.settings.farMarkedMs) or 400
    local at = cap.untilMs
    if at == nil or now >= at or now < at - beat then cap.untilMs, cap.used = now + beat, 0 end
    local metrics = Horde.metrics
    if Horde.zfarEdge(now, zx, zy, cap.edgeTiles) then
        metrics.zfarCapExempt = (metrics.zfarCapExempt or 0) + 1
        Horde.zfarRelease(zombie)
        return markedMs
    end
    if cap.used < cap.limit then
        cap.used = cap.used + 1
        Horde.zfarRelease(zombie)
        return markedMs
    end
    metrics.zfarCapped = (metrics.zfarCapped or 0) + 1
    if cap.due[zombie] == nil then
        if cap.rows >= cap.rowCap then cap.due, cap.set, cap.rows = {}, {}, 0 end
        cap.rows = cap.rows + 1
    end
    local interval = Horde.thinkIntervalMs
    local base = nextThinkAt[zombie] or now + interval
    cap.due[zombie], cap.set[zombie] = base + (markedMs - interval), base + (idle - interval)
    return idle
end

function Horde.zfarRebeat(now)
    local cap = Horde.zcap
    if cap.rows <= 0 then return end
    local set = cap.set
    for zombie, due in pairs(cap.due) do
        local at = nextThinkAt[zombie]
        if at ~= nil and at == set[zombie] and Horde.farBeats[zombie] ~= nil and due < at then nextThinkAt[zombie] = due end
    end
    cap.due, cap.set, cap.rows = {}, {}, 0
    Horde.metrics.zfarRebeats = (Horde.metrics.zfarRebeats or 0) + 1
end

function Horde.farFromPrey(zombie, now, memory, nearestFlat)
    if memory ~= nil or nearestFlat == nil then return false end
    if Horde.playerClaims[zombie] ~= nil or Horde.bites[zombie] ~= nil then return false end
    if Horde.markLive(now) then
        if Horde.perf.markReach ~= true or Horde.frameNowMs == nil then return false end
        local mx, my = Horde.positionOf(zombie)
        if mx == nil or Horde.markReaches(now, mx, my) then return false end
    end
    local settings = Horde.settings
    local reach = math.max(settings.noticeTiles, settings.giveUpTiles) + 2
    return nearestFlat >= reach * reach
end

function Horde.farQuiet(zombie, now, memory, cache)
    if Horde.frameNowMs == nil then return false end
    if memory ~= nil or Horde.sprinting[zombie] ~= nil then return false end
    if Horde.playerClaims[zombie] ~= nil or Horde.bites[zombie] ~= nil then return false end
    local marked = Horde.markLive(now)
    if marked and Horde.perf.markReach ~= true then return false end
    local data = Horde.headRead(zombie)
    if data ~= nil and (data.ALifeHold ~= nil or data.ALifeChasePathX ~= nil) then return false end
    local zx, zy = Horde.positionOf(zombie)
    if zx == nil then return false end
    if marked and Horde.markReaches(now, zx, zy) then return false end
    local settings = Horde.settings
    local reach = math.max(settings.noticeTiles, settings.giveUpTiles) + 2
    reach = reach * reach
    local rows = Horde.preyRows(cache)
    local grid = Horde.rowGrid(rows)
    local near = nil
    if grid ~= nil and Horde.gridPoint(zx, zy) then near = Horde.gridWithin(grid, rows, zombie, zx, zy, reach) end
    if near == true then return false end
    if near == nil then
        for index = 1, #rows do
            local row = rows[index]
            if row.body ~= zombie then
                local dx, dy = zx - row.x, zy - row.y
                if dx * dx + dy * dy < reach then return false end
            end
        end
    end
    local okTarget, target = pcall(zombie.getTarget, zombie)
    if not okTarget or (target ~= nil and Horde.markedOurs(target)) then return false end
    Horde.metrics.farQuiet = (Horde.metrics.farQuiet or 0) + 1
    local liveMark = marked and Horde.zfarOn()
    local idleMs = Horde.farIdleMs()
    if liveMark then idleMs = math.min(idleMs, tonumber(Horde.settings.farMarkedMs) or 400) end
    if liveMark and Horde.zcap.on == true then idleMs = Horde.zfarCapBeat(zombie, now, zx, zy, idleMs) end
    local perf = ProjectALife.Perf
    if Horde.zh.beat == true then return Horde.zhFarBeat(zombie, now, idleMs, rows, zx, zy, liveMark, perf) end
    if not liveMark and perf ~= nil and (perf.level or 0) > 0 then idleMs = idleMs * perf.shed("hordeFar") end
    Horde.slowBeat(zombie, now, idleMs)
    if not liveMark and Horde.labOn("perfd_horde_far_skip") == true then
        Horde.farSkip[zombie] = now + Horde.farSkipFor(grid, rows, zombie, zx, zy, reach)
    end
    return true
end

Horde.cull = { closingTilesPerSecond = 8, maxSkipMs = 4000 }

function Horde.farSkipFor(grid, rows, zombie, zx, zy, reachSquared)
    local base = tonumber(Horde.settings.farSkipMs) or 800
    local perf = ProjectALife.Perf
    if perf ~= nil and (perf.level or 0) > 0 then base = base * perf.shed("hordeFar") end
    if not Horde.hitOn("combat4_horde_cull") then return base end
    local nearest = nil
    if grid ~= nil and Horde.gridPoint(zx, zy) then nearest = Horde.gridNearest(grid, rows, zombie, zx, zy) end
    if nearest == nil then
        for index = 1, #rows do
            local row = rows[index]
            if row.body ~= zombie then
                local flat = (zx - row.x) ^ 2 + (zy - row.y) ^ 2
                if nearest == nil or flat < nearest then nearest = flat end
            end
        end
    end
    local rules = Horde.cull
    if nearest == nil or nearest == math.huge then return rules.maxSkipMs end
    local spare = math.sqrt(nearest) - math.sqrt(reachSquared)
    if spare <= 0 then return base end
    Horde.metrics.cullLong = (Horde.metrics.cullLong or 0) + 1
    return math.min(rules.maxSkipMs, base + math.floor(spare / rules.closingTilesPerSecond * 1000))
end

Horde.beats = { midMs = 100, midMarginTiles = 1.5, blindMs = 150 }

function Horde.midBeatMs()
    local perf = ProjectALife.Perf
    if perf ~= nil and (perf.level or 0) > 0 then return Horde.beats.midMs * perf.shed("hordeMid") end
    return Horde.beats.midMs
end

function Horde.chaseBeat(zombie, now, drawn, actorTiles)
    if Horde.zh.beat == true then return nil end
    local settings = Horde.settings
    if not drawn and actorTiles > (tonumber(settings.farChaseTiles) or 10) then
        Horde.slowBeat(zombie, now, settings.farChaseMs)
        return settings.farChaseMs
    end
    if Horde.perf.beats ~= true then return nil end
    local ms = Horde.midBeatMs()
    if ms <= Horde.thinkIntervalMs then return nil end
    if actorTiles <= (tonumber(settings.lungeTiles) or 3.5) + Horde.beats.midMarginTiles then return nil end
    if actorTiles > (tonumber(settings.farChaseTiles) or 10) then return nil end
    Horde.slowBeat(zombie, now, ms)
    Horde.metrics.midBeats = (Horde.metrics.midBeats or 0) + 1
    return ms
end

function Horde.blindBeat(zombie, now, memory)
    if Horde.zh.beat == true or Horde.perf.beats ~= true or memory ~= nil then return nil end
    if Horde.playerClaims[zombie] ~= nil or Horde.bites[zombie] ~= nil then return nil end
    local ms = math.min(Horde.beats.blindMs, tonumber(Horde.settings.senseRetryMs) or Horde.beats.blindMs)
    if ms <= Horde.thinkIntervalMs then return nil end
    Horde.slowBeat(zombie, now, ms)
    Horde.metrics.blindBeats = (Horde.metrics.blindBeats or 0) + 1
    return ms
end

function Horde.farIdleMs()
    local perf = ProjectALife.Perf
    local idle = Horde.settings.farIdleMs
    if perf == nil then return idle end
    return idle * perf.scale("hordeFarIdleScale")
end

function Horde.zhNearestFlat(rows, zombie, zx, zy)
    local grid = Horde.rowGrid(rows)
    if grid ~= nil and Horde.gridPoint(zx, zy) then return Horde.gridNearest(grid, rows, zombie, zx, zy) end
    local low = math.huge
    for index = 1, #rows do
        local row = rows[index]
        if row.body ~= zombie then
            local dx, dy = zx - row.x, zy - row.y
            local flat = dx * dx + dy * dy
            if flat < low then low = flat end
        end
    end
    return low
end

function Horde.zhSafeMs(nearestFlat)
    local zh, interval = Horde.zh, Horde.thinkIntervalMs
    local safe = zh.farMaxMs
    if nearestFlat ~= nil and nearestFlat < math.huge then
        local spare = math.sqrt(nearestFlat) - Horde.settings.noticeTiles - zh.noticeMarginTiles
        local ms = math.floor(spare * 1000 / zh.sprintTilesPerSecond)
        if ms < safe then safe = ms end
    end
    if safe < interval then safe = interval end
    return safe
end

function Horde.zhFarIdle(nearestFlat)
    local ms = Horde.farIdleMs()
    if Horde.zh.beat ~= true then return ms end
    local safe = Horde.zhSafeMs(nearestFlat)
    if ms > safe then ms = safe end
    return ms
end

function Horde.zhFarBeat(zombie, now, idleMs, rows, zx, zy, liveMark, perf)
    if not liveMark and perf ~= nil and (perf.level or 0) > 0 then idleMs = idleMs * perf.shed("hordeFar") end
    local nearest = Horde.zhNearestFlat(rows, zombie, zx, zy)
    local safe = Horde.zhSafeMs(nearest)
    if idleMs > safe then idleMs = safe end
    Horde.slowBeat(zombie, now, idleMs)
    Horde.metrics.zhFarBeats = (Horde.metrics.zhFarBeats or 0) + 1
    if not liveMark and Horde.coreOn("perfd_horde_far_skip") then Horde.farSkip[zombie] = now + idleMs end
    if not liveMark and Horde.fx.on == true then Horde.fxMark(zombie, now, nearest, safe) end
    return true
end

function Horde.fxMark(zombie, now, nearest, safe)
    local zh = Horde.zh
    local reach = Horde.settings.noticeTiles + zh.noticeMarginTiles + zh.sprintTilesPerSecond * zh.farMaxMs / 1000
    if nearest == nil or nearest < reach * reach then return false end
    if Horde.playerClaims[zombie] ~= nil or Horde.bites[zombie] ~= nil or Horde.shoves[zombie] ~= nil then return false end
    local fx = Horde.fx
    fx.out[zombie], fx.live = now + safe, true
    Horde.metrics.farExits = (Horde.metrics.farExits or 0) + 1
    return true
end

function Horde.zhLiveNear(zombie, tiles)
    refreshActorCache()
    local zx, zy, zz = Horde.positionOf(zombie)
    if zx == nil then return false end
    local reach, band = tiles * tiles, Horde.settings.floorBand
    local rows = Horde.preyRows(actorCache)
    for index = 1, #rows do
        local row = rows[index]
        if row.live and row.body ~= zombie and math.abs((row.z or 0) - (zz or 0)) < band then
            local dx, dy = zx - row.x, zy - row.y
            if dx * dx + dy * dy <= reach then return true end
        end
    end
    return false
end

function Horde.zhEatBreak(zombie, now, memory)
    if memory ~= nil then
        if memory.provokedUntilMs ~= nil and now < memory.provokedUntilMs then return "hit" end
        if memory.kind == "actor" and memory.prey ~= nil and Horde.present(memory.prey) then return "prey" end
    end
    if Horde.zhLiveNear(zombie, Horde.zh.eatBreakTiles) then return "near" end
    if Horde.markLive(now) then
        local zx, zy = Horde.positionOf(zombie)
        if zx ~= nil and Horde.markReaches(now, zx, zy) then return "noise" end
    end
    return nil
end

function Horde.zhEatHold(zombie, now, memory)
    if type(zombie.getEatBodyTarget) ~= "function" or zombie:getEatBodyTarget() == nil then return false end
    local why = Horde.zhEatBreak(zombie, now, memory)
    if why == nil then
        Horde.metrics.zhEatKept = (Horde.metrics.zhEatKept or 0) + 1
        return true
    end
    if type(zombie.setEatBodyTarget) ~= "function" then return false end
    zombie:setEatBodyTarget(nil, false)
    Horde.tkState(zombie)
    Horde.noteReason("zhEatBroke", why)
    return false
end

function Horde.zhPreyRow(rows, prey)
    local grid = Horde.rowGrid(rows)
    if grid ~= nil then
        local at = grid.byBody[prey]
        if at == nil then return nil end
        return rows[at]
    end
    for index = 1, #rows do
        if rows[index].body == prey then return rows[index] end
    end
    return nil
end

function Horde.zhQuietPick(zombie, rows, zx, zy)
    local notice = Horde.settings.noticeTiles
    local nearest = Horde.zhNearestFlat(rows, zombie, zx, zy)
    if nearest < notice * notice then return nil end
    local look = Horde.look
    look.actors, look.count, look.rays, look.nearestFlat = 0, 0, 0, nearest
    local none = Horde.choice
    none.kind, none.body, none.reason, none.row = "none", nil, "none", nil
    Horde.metrics.zhQuiet = (Horde.metrics.zhQuiet or 0) + 1
    return none
end

function Horde.zhOtherWithin(rows, zombie, zx, zy, reachSquared)
    local roster = Horde.frameRoster()
    if roster ~= nil then
        for index = 1, #roster do
            local man = roster[index]
            if man.visible == true and man.x ~= nil then
                local dx, dy = zx - man.x, zy - man.y
                if dx * dx + dy * dy <= reachSquared then return true end
            end
        end
    end
    local grid = Horde.rowGrid(rows)
    if grid ~= nil and Horde.gridPoint(zx, zy) then return Horde.gridWithin(grid, rows, zombie, zx, zy, reachSquared) ~= false end
    for index = 1, #rows do
        local row = rows[index]
        if row.body ~= zombie and row.live then
            local dx, dy = zx - row.x, zy - row.y
            if dx * dx + dy * dy <= reachSquared then return true end
        end
    end
    return false
end

function Horde.zhRecall(zombie, now, rows, memory, spotted)
    Horde.zhFast = false
    if Horde.zh.lite ~= true or rows == nil then return nil end
    if spotted or Horde.playerClaims[zombie] ~= nil then return nil end
    local zx, zy, zz = Horde.positionOf(zombie)
    if zx == nil then return nil end
    if Horde.markLive(now) and (Horde.perf.markReach ~= true or Horde.markReaches(now, zx, zy)) then return nil end
    if memory == nil then return Horde.zhQuietPick(zombie, rows, zx, zy) end
    if memory.kind ~= "actor" or memory.prey == nil or memory.drawnUntilMs ~= nil then return nil end
    if memory.provokedUntilMs ~= nil and now < memory.provokedUntilMs and memory.provoked ~= memory.prey then return nil end
    local prey = memory.prey
    local found = Horde.zhPreyRow(rows, prey)
    if found == nil or not found.live then return nil end
    local settings = Horde.settings
    if math.abs((found.z or 0) - (zz or 0)) >= settings.floorBand then return nil end
    local dx, dy = zx - found.x, zy - found.y
    local flat = dx * dx + dy * dy
    local reach = Horde.npcClearReach(settings.giveUpTiles, "actor")
    if flat >= reach * reach or Horde.carBanned(zombie, prey, now) then return nil end
    if flat <= settings.contactRangeSquared and Horde.zh.near == true then
        return Horde.zhContact(zombie, now, memory, prey, found, flat)
    end
    if flat <= settings.contactRangeSquared or Horde.zhOtherWithin(rows, zombie, zx, zy, settings.contactRangeSquared) then return nil end
    local reason = Horde.zhReason(memory, flat, now)
    if reason == nil then return nil end
    local row, half = Horde.zhRow, settings.nearHalfTiles
    row.body, row.kind, row.x, row.y, row.z, row.flat = prey, "actor", found.x, found.y, found.z, flat
    row.prey, row.hit, row.source, row.lo, row.out, row.rem = true, false, "prey", 0, false, 0
    row.seated, row.weight, row.resolved, row.aware = false, 1, true, settings.awareSeen
    row.near = 1 / (1 + flat / (half * half))
    row.score = row.near * row.aware
    local choice = Horde.choice
    choice.kind, choice.body, choice.reason, choice.row = "actor", prey, reason, row
    Horde.zhFast = true
    Horde.metrics.zhLite = (Horde.metrics.zhLite or 0) + 1
    return choice
end

function Horde.zhContact(zombie, now, memory, prey, found, flat)
    local settings = Horde.settings
    if memory.bumped ~= true or now - (tonumber(memory.sinceMs) or now) >= settings.preyHoldMs then
        if not Horde.mouthReaches(zombie, prey) then return nil end
        if Horde.tk.zombie == zombie then Horde.tk.mouthBody = prey end
    end
    Horde.sightMemoFor(zombie, now)
    local hit = memory.provoked == prey and memory.provokedUntilMs ~= nil and memory.provokedUntilMs > now
    local weight, source = 1, "prey"
    if hit then weight, source = settings.hitWeight, "hit" end
    weight = weight * settings.preyWeight
    local row, half = Horde.zhRow, settings.nearHalfTiles
    row.body, row.kind, row.x, row.y, row.z, row.flat = prey, "actor", found.x, found.y, found.z, flat
    row.prey, row.hit, row.source, row.lo, row.out, row.rem = true, hit, source, 0, false, 0
    row.seated, row.weight, row.resolved, row.aware = false, weight, true, settings.awareSeen
    row.near = 1 / (1 + flat / (half * half))
    row.score = row.near * row.aware * weight
    local choice = Horde.choice
    choice.kind, choice.body, choice.reason, choice.row = "actor", prey, "contact", row
    Horde.zhFast = true
    Horde.metrics.nearLite = (Horde.metrics.nearLite or 0) + 1
    return choice
end

function Horde.zhPlayer(zombie, now, rows, memory, target)
    Horde.zhFast = false
    if Horde.zh.lite ~= true or rows == nil or memory == nil then return nil end
    if memory.kind ~= "player" or memory.prey ~= target or memory.drawnUntilMs ~= nil then return nil end
    if Horde.playerClaims[zombie] ~= nil then return nil end
    if memory.provoked ~= nil and memory.provokedUntilMs ~= nil and memory.provokedUntilMs > now then return nil end
    local zx, zy, zz = Horde.positionOf(zombie)
    if zx == nil or zz == nil then return nil end
    if Horde.markLive(now) and (Horde.perf.markReach ~= true or Horde.markReaches(now, zx, zy)) then return nil end
    local roster = Horde.frameRoster()
    if roster == nil then return nil end
    local man = nil
    for index = 1, #roster do
        if roster[index].body == target then
            man = roster[index]
            break
        end
    end
    if man == nil or man.visible ~= true or man.seated == true or man.x == nil or man.z == nil then return nil end
    local settings = Horde.settings
    if math.abs(zz - man.z) >= settings.floorBand then return nil end
    local dx, dy = zx - man.x, zy - man.y
    local flat = dx * dx + dy * dy
    if flat >= settings.giveUpTiles * settings.giveUpTiles then return nil end
    local reason = "contact"
    if flat > settings.contactRangeSquared then
        if now - (tonumber(memory.sinceMs) or now) >= settings.preyHoldMs then return nil end
        if memory.bumped ~= true and Horde.zhOtherWithin(rows, zombie, zx, zy, settings.contactRangeSquared * 1.0001) then return nil end
        reason = "hold"
    end
    if not Horde.zhAnyActor(zombie, rows, zx, zy, zz, now) then return nil end
    Horde.sightMemoFor(zombie, now)
    local row, half = Horde.zhRow, settings.nearHalfTiles
    row.body, row.kind, row.x, row.y, row.z, row.flat = target, "player", man.x, man.y, man.z, flat
    row.prey, row.hit, row.source, row.lo, row.out, row.rem = true, false, "spotted", 0, false, 0
    row.seated, row.weight, row.resolved, row.aware = false, settings.preyWeight, true, settings.awareSpotted
    row.near = 1 / (1 + flat / (half * half))
    row.score = row.near * row.aware * row.weight
    local look = Horde.look
    look.actors, look.claimPlayer = 1, nil
    local choice = Horde.choice
    choice.kind, choice.body, choice.reason, choice.row = "player", target, reason, row
    Horde.zhFast = true
    Horde.metrics.nearPlayer = (Horde.metrics.nearPlayer or 0) + 1
    return choice
end

function Horde.zhAnyActor(zombie, rows, zx, zy, zz, now)
    local settings = Horde.settings
    local band, notice = settings.floorBand, settings.noticeTiles * settings.noticeTiles
    local tiles = tonumber(settings.npcTargetTiles) or 12
    local range = tiles * tiles
    if notice < range then range = notice end
    local quiet = ProjectALife.SneakProfile
    for index = 1, #rows do
        local row = rows[index]
        local body = row.body
        if body ~= zombie and row.live and row.x ~= nil and row.z ~= nil and math.abs(zz - row.z) < band then
            local dx, dy = zx - row.x, zy - row.y
            local flat = dx * dx + dy * dy
            if flat < range and not Horde.carBanned(zombie, body, now) then
                local hush = 1
                if quiet ~= nil then hush = Horde.quietScales(quiet, body) end
                if flat < notice * hush * hush then return true end
            end
        end
    end
    return false
end

Horde.rk = { prev = {}, cur = {}, slowMs = 1000, spread = 4 }

function Horde.rkPass(now, out)
    if type(getCell) ~= "function" or type(now) ~= "number" then return false end
    local cellOk, cell = pcall(getCell)
    if not cellOk or cell == nil or cell.getZombieList == nil then return false end
    local listOk, zombies = pcall(cell.getZombieList, cell)
    if not listOk or zombies == nil or zombies.size == nil or zombies.get == nil then return false end
    local sizeOk, count = pcall(zombies.size, zombies)
    if not sizeOk or type(count) ~= "number" then return false end
    local get = zombies.get
    local fnpc, fally = ProjectALife.ForeignNpc, ProjectALife.ForeignAllies
    local kinds = ProjectALife.BodyKind
    local memo = kinds ~= nil and kinds.on == true and kinds.stamp ~= nil
    local rk = Horde.rk
    local prev, cur, outs, skips = rk.prev, rk.cur, Horde.fx.out, Horde.farSkip
    local empties = Horde.fx.empty
    local slow, spread = rk.slowMs, rk.spread
    local step = slow / spread
    local kept = #out
    for index = 0, count - 1 do
        local body = get(zombies, index)
        if body ~= nil and not (fnpc ~= nil and fnpc.is(body)) and not (fally ~= nil and fally.is(body)) then
            local at = prev[body]
            if at ~= nil and now >= at and now - at < slow
                    and ((outs[body] or 0) > now and outs[body] ~= empties[body] or (skips[body] or 0) > now) then
                cur[body] = at
            else
                local marked = false
                if memo then
                    marked = kinds.marked(body)
                else
                    local read = body.getModData
                    if read ~= nil then
                        local has = body.hasModData
                        if has == nil or has(body) ~= false then
                            local data = read(body)
                            marked = type(data) == "table" and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
                        end
                    end
                end
                if not marked then
                    if at == nil then cur[body] = now - (index % spread) * step else cur[body] = now end
                elseif Horde.ownedLive(body) then
                    kept = kept + 1
                    out[kept] = body
                end
            end
        end
    end
    for key in pairs(prev) do prev[key] = nil end
    rk.prev, rk.cur = cur, prev
    return true
end

function Horde.nearData(zombie)
    if Horde.zh.near == true and Horde.tk.zombie == zombie then return Horde.zdata(zombie) end
    return zombie:getModData()
end

function Horde.noticeNeed(zombie, actor)
    local tk = Horde.tk
    if Horde.zh.near ~= true or tk.zombie ~= zombie then return Horde.noticeNeededMs(actor) end
    if tk.needActor ~= actor then tk.needActor, tk.needMs = actor, Horde.noticeNeededMs(actor) end
    return tk.needMs
end

function Horde.preyData(actor)
    if Horde.zh.near == true and Horde.frameNowMs ~= nil then return Horde.actorData(actor) end
    return Horde.dataOf(actor)
end

function Horde.preyMod(actor)
    if Horde.zh.near == true and Horde.frameNowMs ~= nil then return Horde.actorData(actor) end
    return actor:getModData()
end

function Horde.steerMarked(zombie)
    local kinds = ProjectALife.BodyKind
    local data
    if kinds ~= nil and kinds.on == true and kinds.stamp ~= nil then
        data = kinds.fetch(zombie, true)
    else
        local read = zombie.getModData
        if read == nil then return false end
        local has = zombie.hasModData
        if has ~= nil and has(zombie) == false then return false end
        data = read(zombie)
    end
    if type(data) ~= "table" then return false end
    Horde.steerBody, Horde.steerData = zombie, data
    if data.ProjectALifeOwned ~= true and data.ProjectALifeActor ~= true then return false end
    if type(zombie.isReanimatedForGrappleOnly) ~= "function" then return true end
    local grappleOk, grappled = pcall(zombie.isReanimatedForGrappleOnly, zombie)
    return not (grappleOk and grappled == true)
end

function Horde.steerSeed(zombie)
    local tk = Horde.tk
    if Horde.steerBody == zombie and tk.zombie == zombie and tk.data == nil then tk.data = Horde.steerData end
    Horde.steerBody, Horde.steerData = nil, nil
end

function Horde.cellFill(rows, zombies, count)
    local get = zombies.get
    local fnpc, fally = ProjectALife.ForeignNpc, ProjectALife.ForeignAllies
    local kept = 0
    for index = 0, count - 1 do
        local body = get(zombies, index)
        if body ~= nil and not (fnpc ~= nil and fnpc.is(body)) and not (fally ~= nil and fally.is(body)) then
            kept = kept + 1
            local row = rows[kept]
            if row == nil then
                row = {}
                rows[kept] = row
            end
            row.body, row.x, row.y = body, nil, nil
        end
    end
    return kept
end

function Horde.ownedRows(rows, count, out)
    local kinds = ProjectALife.BodyKind
    local memo = kinds ~= nil and kinds.on == true and kinds.stamp ~= nil
    local kept = #out
    for index = 1, count do
        local body = rows[index].body
        local marked = false
        if body ~= nil then
            if memo then
                marked = kinds.marked(body)
            else
                local read = body.getModData
                if read ~= nil then
                    local has = body.hasModData
                    if has == nil or has(body) ~= false then
                        local data = read(body)
                        marked = type(data) == "table" and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
                    end
                end
            end
        end
        if marked and Horde.ownedLive(body) then
            kept = kept + 1
            out[kept] = body
        end
    end
end

function Horde.ownedLive(body)
    if type(body.isReanimatedForGrappleOnly) == "function" then
        local grappleOk, grappled = pcall(body.isReanimatedForGrappleOnly, body)
        if grappleOk and grappled == true then return false end
    end
    return isAlive(body) and body:getCurrentSquare() ~= nil
end

function Horde.nearActorXY(zombie, actor)
    local tk = Horde.tk
    if Horde.zh.near ~= true or tk.zombie ~= zombie then return actor:getX(), actor:getY() end
    if tk.aBody ~= actor then tk.aBody, tk.ax, tk.ay = actor, actor:getX(), actor:getY() end
    return tk.ax, tk.ay
end

Horde.coneAt, Horde.coneDeg = nil, 75

function Horde.coneDegrees()
    local stamp = Horde.frameNowMs
    if Horde.zh.near ~= true or stamp == nil then return Horde.sandboxNumber("Zombies_LungeConeDegrees", 75, 20, 180) end
    if Horde.coneAt ~= stamp then
        Horde.coneAt, Horde.coneDeg = stamp, Horde.sandboxNumber("Zombies_LungeConeDegrees", 75, 20, 180)
    end
    return Horde.coneDeg
end

function Horde.rosterRowLite(player)
    if player == nil then return nil end
    local gx, gy = player.getX, player.getY
    if gx == nil or gy == nil then return nil end
    local row = { x = gx(player), y = gy(player), body = player }
    local readId = player.getOnlineID
    if readId ~= nil then row.id = tonumber(readId(player)) end
    local readLocal = player.isLocalPlayer
    if readLocal ~= nil then row.mine = readLocal(player) == true end
    row.seated = Horde.seated(player)
    local gz, invisible, ghost = player.getZ, player.isInvisible, player.isGhostMode
    if gz ~= nil and invisible ~= nil and ghost ~= nil then
        row.z = gz(player)
        row.visible = isAlive(player) and invisible(player) ~= true and ghost(player) ~= true
    end
    return row
end

function Horde.nearVertical(zombie, actor)
    if Horde.zh.near ~= true or Horde.tk.zombie ~= zombie then return nil end
    local _, _, zz = Horde.positionOf(zombie)
    local readZ = actor.getZ
    if zz == nil or type(readZ) ~= "function" then return nil end
    return math.abs(zz - readZ(actor))
end

function Horde.zhReason(memory, flat, now)
    local settings, rules = Horde.settings, Horde.commit
    if Horde.hitOn("combat4_prey_commit") and flat <= rules.tiles * rules.tiles and flat > settings.contactRangeSquared then
        Horde.metrics.committed = (Horde.metrics.committed or 0) + 1
        return "commit"
    end
    if now - (tonumber(memory.sinceMs) or now) < settings.preyHoldMs then return "hold" end
    return nil
end

function Horde.zhClearKnown(zombie, actor, data, now)
    if now - (tonumber(data.ALifeChaseClearAtMs) or -1e12) < Horde.zh.clearKeepMs then return true end
    local memo = Horde.sightMemo[zombie]
    if memo == nil or now >= memo.untilMs or now < memo.untilMs - 5000 then return false end
    return memo.answers[actor] == true
end

function Horde.closeChase(zombie, actor, data, targetId, x, y, z, zx, zy, now, state, stalled, moved)
    local zh = Horde.zh
    if state == "pathfind" and not moved then return false end
    local dx, dy = x - zx, y - zy
    if dx * dx + dy * dy > zh.closeTiles * zh.closeTiles then return false end
    local memory = chaseMemory[zombie]
    if memory ~= nil and memory.drawnUntilMs ~= nil and now < memory.drawnUntilMs then return false end
    local _, _, zz = Horde.positionOf(zombie)
    if zz == nil or math.floor(zz) ~= math.floor(z) then return false end
    local metrics = Horde.metrics
    if stalled then data.ALifeChaseDirectBanAtMs = now + zh.directBanMs end
    if now < (tonumber(data.ALifeChaseDirectBanAtMs) or 0) then
        metrics.zhCloseBanned = (metrics.zhCloseBanned or 0) + 1
        return false
    end
    local gx, gy = math.floor(x), math.floor(y)
    if state == "walktoward" then
        data.ALifeChaseClearAtMs = now
        if data.ALifeChaseTargetId == targetId and data.ALifeChaseGoalX == gx and data.ALifeChaseGoalY == gy
                and now - (tonumber(data.ALifeChaseDirectAtMs) or -1e12) < zh.closeRefreshMs then
            metrics.zhCloseKept = (metrics.zhCloseKept or 0) + 1
            return true
        end
    end
    local budgeted = false
    if state ~= "walktoward" and not Horde.zhClearKnown(zombie, actor, data, now) then
        if not Horde.pathAdmit(zombie, now, data.ALifeChaseTargetId ~= targetId, zx, zy, x, y) then
            metrics.pathBudget = (metrics.pathBudget or 0) + 1
            return true
        end
        budgeted = true
    end
    zombie:pathToSound(gx, gy, math.floor(z))
    Horde.tkTouch(zombie)
    if state ~= "walktoward" or data.ALifeChaseTargetId ~= targetId then data.ALifeChaseIssuedAtMs = now end
    data.ALifeChaseTargetId = targetId
    data.ALifeChasePathX, data.ALifeChasePathY = x, y
    data.ALifeChaseGoalX, data.ALifeChaseGoalY = gx, gy
    data.ALifeChaseSampleAtMs, data.ALifeChaseGoalAtMs = now, now + 150
    data.ALifeChaseRepathAtMs, data.ALifeChaseDirectAtMs = now + Horde.settings.repathMs, now
    if type(zombie.getVariableBoolean) == "function" and zombie:getVariableBoolean("bPathfind") == true then
        data.ALifeChaseDirectBanAtMs = now + zh.directBanMs
        Horde.pathNote(zombie, now)
        if not budgeted then Horde.pathToken(now) end
        metrics.zhCloseFell = (metrics.zhCloseFell or 0) + 1
        return true
    end
    if Horde.hitOn("zt_chase_walkstate") then Horde.keepSteered(zombie) end
    Horde.pathSettle(zombie)
    metrics.zhClose = (metrics.zhClose or 0) + 1
    return true
end

function Horde.think(zombie, now, cleared)
    if Horde.mutantBusy(zombie) then return end
    if cleared ~= true then Horde.clearNativeActorTarget(zombie) end
    refreshActorCache()

    if Horde.idleBeat(zombie) then return end
    Horde.unstick(zombie, now)
    if Horde.stunned(zombie, now) then
        if Horde.bites[zombie] ~= nil then Horde.cancelBite(zombie) end
        stopPursuit(zombie)
        return
    end
    if Horde.farQuiet(zombie, now, chaseMemory[zombie], actorCache) then return end
    local state = actionState(zombie)
    local verdict = Horde.stateVerdict(state)
    local zfight = Horde.zfightOf()
    if zfight ~= nil then pcall(zfight.noteZombieState, zombie, state, now) end
    if Horde.zh.turn == true then Horde.soundTurnNote(zombie, now, state) end
    local dir = ProjectALife.ZombieDir
    if dir ~= nil and chaseMemory[zombie] ~= nil then pcall(dir.sample, zombie, now, state) end

    if verdict == "wait" then return end
    if #actorCache == 0 then
        if stopPursuit(zombie) then Horde.settleFree(zombie, chaseMemory[zombie]) end
        Horde.bandOut(chaseMemory[zombie], now)
        chaseMemory[zombie] = nil
        return
    end

    local targetOk, target = pcall(zombie.getTarget, zombie)
    if targetOk and target ~= nil and isOwnedActor(target) then Horde.hold(zombie, now) end

    if (Horde.biteCount or 0) > 0 and Horde.bites[zombie] ~= nil then return end
    if Horde.zh.eat == true and state == "eatbody" and Horde.zhEatHold(zombie, now, chaseMemory[zombie]) then return end
    local down = verdict == "down"
    if not down then
        local lyingOk, lying = pcall(Horde.lyingFlags, zombie, now)
        down = lyingOk and lying == true
    end
    if down then
        Horde.noteCrawl(zombie)
        stopPursuit(zombie)
        return
    end
    if verdict == "posing" then return end

    local rows = Horde.preyRows(actorCache)
    local memory = chaseMemory[zombie]

    local spotted = targetOk and (target ~= nil or Horde.zh.near ~= true) and Horde.isPlayer(target)
    local choice = Horde.choosePrey(zombie, now, rows, memory, spotted and target or nil)
    local nearestFlat = Horde.look.nearestFlat
    if Horde.zhFast ~= true then Horde.tally(choice, memory) end
    if choice.kind == "none" then
        Horde.bandOut(memory, now)
        stopPursuit(zombie); chaseMemory[zombie] = nil
        if Horde.farFromPrey(zombie, now, memory, nearestFlat) then
            Horde.slowBeat(zombie, now, Horde.zhFarIdle(nearestFlat))
        else
            Horde.blindBeat(zombie, now, memory)
        end

        if memory ~= nil then Horde.settleFree(zombie, memory) end
        return
    end
    if choice.kind == "player" then
        Horde.handBack(zombie, now, memory, choice, spotted)
        return
    end

    local settings = Horde.settings
    local actor, distance = choice.body, choice.row.flat
    local actorTiles = math.sqrt(distance)
    if Horde.tk.zombie == zombie then Horde.tk.row = choice.row end

    local drawn, drawnUntil = false, nil
    if choice.row.source == "named" then
        drawn, drawnUntil = true, Horde.look.markUntilMs + (Horde.look.markHoldMs or settings.gunfireHoldMs)
    elseif choice.row.source == "drawn" then
        drawn, drawnUntil = true, memory.drawnUntilMs
    end
    local freshDraw = drawn and (memory == nil or memory.prey ~= actor or memory.drawnUntilMs == nil)
    if freshDraw then
        Horde.metrics.drawn = (Horde.metrics.drawn or 0) + 1
    end
    Horde.wake(zombie)
    if memory ~= nil and memory.prey ~= nil and memory.prey ~= actor then Horde.noteReason("switchBy", choice.reason) end
    memory = Horde.remember(zombie, memory, actor, "actor", drawnUntil, now, choice.reason == "bump")
    Horde.noticeBypass(memory, choice.row, choice.reason)
    if memory.sinceMs == now then
        local zfight = Horde.zfightOf()
        if zfight ~= nil then pcall(zfight.noteAssign, zombie, actor, choice.reason or choice.row.source, choice.row.flat, now) end
    end
    if freshDraw and choice.row.source == "named" then
        local policy = ProjectALife.ZombieRetarget
        if policy ~= nil then policy.claim(Horde.look.markRow, memory, now) end
    end

    local claim = Horde.playerClaims[zombie]
    if claim ~= nil then claim.released = nil end
    Horde.hold(zombie, now)
    Horde.metrics.chases = Horde.metrics.chases + 1
    Horde.lungeStep(zombie, actor, choice.row)
    Horde.chaseBeat(zombie, now, drawn, actorTiles)
    if Horde.carEngage(zombie, actor, now) then return end
    if distance >= settings.contactRangeSquared then
        Horde.bandOut(memory, now)
        Horde.markSprint(zombie)
        pursueByLocation(zombie, actor)
        return
    end
    Horde.bandIn(memory, now)
    Horde.closeIn(zombie, actor, distance, now)
end

function Horde.carEngage(zombie, actor, now)
    local attack = ProjectALife.ZombieCarAttack
    if attack == nil then return false end
    local engage = type(attack.engageFocused) == "function" and attack.engageFocused or attack.engage
    local ok, verdict, car, cx, cy, member = pcall(engage, zombie, actor, now)
    if not ok or verdict == false or verdict == nil then return false end
    Horde.dropLunge(zombie)
    Horde.endChase(zombie)
    if verdict == "released" then
        Horde.metrics.carReleased = (Horde.metrics.carReleased or 0) + 1
        return true
    end
    if verdict == "strike" then
        Horde.wake(zombie)
        pcall(zombie.faceLocationF, zombie, cx, cy)
        if not playBite(zombie, false, false, true, false, nil) then return false end
        attack.began(zombie, car, actor, member, now)
    end
    return true
end

function Horde.sealedEdge(a, b)
    if a == nil or b == nil or type(a.isBlockedTo) ~= "function"
            or type(b.isBlockedTo) ~= "function" or type(a.isHoppableTo) ~= "function" then return true end
    return a:isBlockedTo(b) == true or b:isBlockedTo(a) == true or a:isHoppableTo(b) == true
end

function Horde.mouthSealed(a, b)
    if a == nil or b == nil or type(a.isSomethingTo) ~= "function" or type(b.isSomethingTo) ~= "function" then
        return Horde.sealedEdge(a, b)
    end
    return a:isSomethingTo(b) == true or b:isSomethingTo(a) == true
end

function Horde.mouthOpen(zombie, actor)
    local sealed = Horde.sealedEdge
    if Horde.hitOn("zvn_fence_reach") then sealed = Horde.mouthSealed end
    if zombie == nil or actor == nil then return false end
    local from, to
    if Horde.zh.near == true then
        local zs, as = zombie.getSquare, actor.getSquare
        if type(zs) ~= "function" or type(as) ~= "function" then return false end
        from, to = zs(zombie), as(actor)
    else
        if type(zombie.getSquare) ~= "function" or type(actor.getSquare) ~= "function" then return false end
        from, to = zombie:getSquare(), actor:getSquare()
    end
    if from == nil or to == nil then return false end
    if from == to then return true end
    local stamp = Horde.perf10 == true and Horde.frameNowMs or nil
    if stamp == nil then return Horde.mouthEdge(from, to, sealed) end
    local fence = sealed == Horde.mouthSealed
    local row = Horde.edgeMemo[from]
    local hit = row ~= nil and row[to] or nil
    if hit ~= nil and hit.fence == fence and stamp >= hit.at and stamp - hit.at < Horde.edgeHoldMs then return hit.open end
    local open = Horde.mouthEdge(from, to, sealed)
    Horde.edgeStore(from, to, stamp, open, fence)
    return open
end

function Horde.mouthEdge(from, to, sealed)
    if sealed(from, to) then return false end
    if type(from.getX) ~= "function" or type(from.getY) ~= "function" or type(from.getZ) ~= "function"
            or type(to.getX) ~= "function" or type(to.getY) ~= "function" then return false end
    if from:getX() == to:getX() or from:getY() == to:getY() then return true end
    if type(getCell) ~= "function" then return false end
    local cell, z = getCell(), from:getZ()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
    local sideX = cell:getGridSquare(to:getX(), from:getY(), z)
    local sideY = cell:getGridSquare(from:getX(), to:getY(), z)
    return not (sealed(from, sideX) or sealed(sideX, to))
        or not (sealed(from, sideY) or sealed(sideY, to))
end

function Horde.mouthReaches(zombie, actor)
    local ok, reaches = pcall(Horde.mouthOpen, zombie, actor)
    return ok and reaches == true
end

function Horde.hopEdge(a, b)
    if a == nil or b == nil or type(a.isHoppableTo) ~= "function" or type(b.isHoppableTo) ~= "function"
            or type(a.isWindowBlockedTo) ~= "function" or type(b.isWindowBlockedTo) ~= "function"
            or type(a.isDoorBlockedTo) ~= "function" or type(b.isDoorBlockedTo) ~= "function" then
        return false
    end
    if a:isHoppableTo(b) ~= true and b:isHoppableTo(a) ~= true then return false end
    return a:isWindowBlockedTo(b) ~= true and b:isWindowBlockedTo(a) ~= true
        and a:isDoorBlockedTo(b) ~= true and b:isDoorBlockedTo(a) ~= true
end

function Horde.passable(a, b)
    return not Horde.sealedEdge(a, b) or Horde.hopEdge(a, b)
end

function Horde.climbable(zombie, actor)
    if zombie == nil or actor == nil or type(zombie.getSquare) ~= "function"
            or type(actor.getSquare) ~= "function" then return false end
    local from, to = zombie:getSquare(), actor:getSquare()
    if from == nil or to == nil or from == to or type(from.getX) ~= "function" or type(from.getY) ~= "function"
            or type(from.getZ) ~= "function" or type(to.getX) ~= "function" or type(to.getY) ~= "function"
            or type(to.getZ) ~= "function" then return false end
    local fx, fy, tx, ty, z = from:getX(), from:getY(), to:getX(), to:getY(), from:getZ()
    if z ~= to:getZ() or math.abs(fx - tx) > 1 or math.abs(fy - ty) > 1 then return false end
    if fx == tx or fy == ty then return Horde.hopEdge(from, to) end
    if type(getCell) ~= "function" then return false end
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
    local sideX, sideY = cell:getGridSquare(tx, fy, z), cell:getGridSquare(fx, ty, z)
    return (sideX ~= nil and Horde.passable(from, sideX) and Horde.passable(sideX, to))
        or (sideY ~= nil and Horde.passable(from, sideY) and Horde.passable(sideY, to))
end

function Horde.climbs(zombie, actor)
    local ok, climbs = pcall(Horde.climbable, zombie, actor)
    return ok and climbs == true
end

function Horde.inBiteCone(zombie, actor, minimum)
    local forward = zombie:getForwardDirection()
    local dx, dy = actor:getX() - zombie:getX(), actor:getY() - zombie:getY()
    local fx, fy = forward:getX(), forward:getY()
    local scale = math.sqrt((dx * dx + dy * dy) * (fx * fx + fy * fy))
    return scale > 0 and (fx * dx + fy * dy) / scale >= (minimum or Horde.settings.biteConeCos)
end

function Horde.turnToward(zombie, actor)
    zombie:faceLocationF(actor:getX(), actor:getY())
end

function Horde.facesVictim(zombie, actor)
    local coneOk, facing = pcall(Horde.inBiteCone, zombie, actor)
    if coneOk and facing then return true end
    pcall(Horde.turnToward, zombie, actor)
    return false
end

Horde.zvn = {
    startCos = 0.8,
    landCos = 0.5,
    turnCapMs = 900,
    bodyWidth = 0.24,
    startEdge = 0.75,
    landEdge = 0.75,
    stepTiles = 0.12,
    stepGapMs = 150,
    sideFront = 0.7,
    sideBehind = -0.5,
    passFacingCos = 0.7,
    heardSeenMs = 3000,
    heardArriveTiles = 2,
    heardFuzzPerTile = 0.06,
    heardFuzzMax = 2,
    frontCos = 0.25,
    touchSquared = 2.25,
}

function Horde.lookVector(body)
    local readLook = body.getLookAngleRadians
    if type(readLook) == "function" then
        local ok, angle
        if Horde.zh.near == true then ok, angle = pcall(readLook, body)
        else ok, angle = pcall(body.getLookAngleRadians, body) end
        angle = ok and tonumber(angle) or nil
        if angle ~= nil and angle == angle then return math.cos(angle), math.sin(angle) end
    end
    if type(body.getForwardDirection) ~= "function" then return nil end
    local forward = body:getForwardDirection()
    if forward == nil then return nil end
    return forward:getX(), forward:getY()
end

function Horde.lookDot(body, x, y)
    local fx, fy = Horde.lookVector(body)
    if fx == nil or fy == nil then return nil end
    local bx, by
    if Horde.zh.near == true and Horde.tk.zombie == body then bx, by = Horde.positionOf(body) end
    if bx == nil then bx, by = body:getX(), body:getY() end
    local dx, dy = x - bx, y - by
    local scale = math.sqrt((dx * dx + dy * dy) * (fx * fx + fy * fy))
    if scale <= 0 then return nil end
    return (fx * dx + fy * dy) / scale
end

function Horde.lookCone(zombie, actor, minimum)
    local lookX, lookY = Horde.nearActorXY(zombie, actor)
    local dot = Horde.lookDot(zombie, lookX, lookY)
    return dot ~= nil and dot >= minimum
end

function Horde.facesLook(zombie, actor, now)
    local rules = Horde.zvn
    local data = Horde.dataOf(zombie)
    local ok, facing = pcall(Horde.lookCone, zombie, actor, rules.startCos)
    if ok and facing == true then
        if data ~= nil then data.ALifeTurnSinceMs = nil end
        return true
    end
    pcall(Horde.turnToward, zombie, actor)
    Horde.metrics.turnWaits = (Horde.metrics.turnWaits or 0) + 1
    if data == nil then return false end
    local since = tonumber(data.ALifeTurnSinceMs)
    if since == nil or now < since or now - since > rules.turnCapMs * 3 then
        data.ALifeTurnSinceMs = now
        return false
    end
    if now - since < rules.turnCapMs then return false end
    local coneOk, forward = pcall(Horde.inBiteCone, zombie, actor, rules.startCos)
    if coneOk and forward == true then
        data.ALifeTurnSinceMs = nil
        Horde.metrics.turnCapped = (Horde.metrics.turnCapped or 0) + 1
        return true
    end
    return false
end

function Horde.facingFor(zombie, actor, now)
    if Horde.hitOn("zvn_face_look") then return Horde.facesLook(zombie, actor, now) end
    return Horde.facesVictim(zombie, actor)
end

function Horde.widthOf(body)
    local stamp = Horde.perf10 == true and Horde.frameNowMs or nil
    if stamp == nil then return Horde.widthRead(body) end
    if Horde.widthEpochAt == nil or stamp < Horde.widthEpochAt or stamp - Horde.widthEpochAt >= Horde.widthHoldMs then
        Horde.widthMemo, Horde.widthEpochAt = setmetatable({}, Horde.weakShared), stamp
    end
    local known = Horde.widthMemo[body]
    if known ~= nil then return known end
    known = Horde.widthRead(body)
    Horde.widthMemo[body] = known
    return known
end

function Horde.widthRead(body)
    if type(body.getWidth) == "function" then
        local ok, width = pcall(body.getWidth, body)
        width = ok and tonumber(width) or nil
        if width ~= nil and width > 0 and width < 1 then return width end
    end
    return Horde.zvn.bodyWidth
end

function Horde.bodyGap(zombie, actor, flat)
    return math.sqrt(math.max(0, tonumber(flat) or 0)) - Horde.widthOf(zombie) - Horde.widthOf(actor)
end

function Horde.landFacing(zombie, actor)
    local ok, facing = pcall(Horde.lookCone, zombie, actor, Horde.zvn.landCos)
    return ok and facing == true
end

function Horde.contactStep(zombie, actor, now)
    if type(isServer) == "function" and isServer() == true then return false end
    local state = actionState(zombie)
    if state == "walktoward" or state == "pathfind" then return false end
    if not Horde.pushSource(zombie) then return false end
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.stepClear) ~= "function" or type(fence.moveBody) ~= "function"
            or type(zombie.getCurrentSquare) ~= "function" then return false end
    local data = Horde.dataOf(zombie)
    if data == nil then return false end
    local rules = Horde.zvn
    if now < (tonumber(data.ALifeContactStepAtMs) or 0) then return true end
    local flat = distanceSquared(zombie, actor)
    if flat >= Horde.settings.contactRangeSquared then return false end
    local gap = Horde.bodyGap(zombie, actor, flat) - rules.startEdge
    if Horde.vanillaReach() then gap = math.sqrt(flat) - Horde.vanilla.startTiles end
    if gap <= 0 then return false end
    local square = zombie:getCurrentSquare()
    if square == nil then return false end
    local zx, zy = zombie:getX(), zombie:getY()
    local dx, dy = actor:getX() - zx, actor:getY() - zy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.02 then return false end
    local step = math.min(rules.stepTiles, gap + 0.02)
    local nx, ny = zx + dx / length * step, zy + dy / length * step
    if Horde.vanillaReach() and Horde.stepCrowded(zombie, actor, nx, ny, zx, zy) then
        Horde.metrics.contactStepCrowded = (Horde.metrics.contactStepCrowded or 0) + 1
        Horde.crowdedZombie = zombie
        return false
    end
    if not fence.stepClear(zombie, square, zx, zy, nx, ny) then
        Horde.metrics.contactStepBlocked = (Horde.metrics.contactStepBlocked or 0) + 1
        return false
    end
    if type(fence.spendWrite) == "function" and not fence.spendWrite(now, 0) then return true end
    data.ALifeContactStepAtMs = now + rules.stepGapMs
    fence.moveBody(zombie, nx, ny, "Horde.contactStep")
    Horde.tkTouch(zombie)
    pcall(Horde.turnToward, zombie, actor)
    Horde.metrics.contactSteps = (Horde.metrics.contactSteps or 0) + 1
    return true
end

function Horde.stepCrowded(zombie, actor, nx, ny, zx, zy)
    local room = Horde.vanilla.stepRoomSquared
    local cap = Horde.perf10 == true and Horde.crowdScanCap or nil
    local seen = 0
    local on, zz, ux, uy, step = Horde.stepRay(zombie, nx, ny, zx, zy)
    for other, bite in pairs(Horde.bites) do
        if other ~= zombie and bite.actor == actor then
            if cap ~= nil then
                seen = seen + 1
                if seen > cap then
                    Horde.metrics.crowdCapped = (Horde.metrics.crowdCapped or 0) + 1
                    return false
                end
            end
            if Horde.crowdsStep(other, nx, ny, room) and (not on or Horde.crowdBlocks(other, zx, zy, zz, ux, uy, step)) then
                return Horde.crowdHit(other)
            end
        end
    end
    for other, memory in pairs(chaseMemory) do
        if other ~= zombie and memory.prey == actor then
            if cap ~= nil then
                seen = seen + 1
                if seen > cap then
                    Horde.metrics.crowdCapped = (Horde.metrics.crowdCapped or 0) + 1
                    return false
                end
            end
            local room = room
            if on and Horde.crowdJudged(other, actor) then room = 0 end
            if Horde.crowdsStep(other, nx, ny, room) and (not on or Horde.crowdBlocks(other, zx, zy, zz, ux, uy, step)) then
                return Horde.crowdHit(other)
            end
        end
    end
    return false
end

function Horde.stepRay(zombie, nx, ny, zx, zy)
    if zx == nil or zy == nil or not Horde.hitOn("zhunt_step_solid") then return false end
    local dx, dy = nx - zx, ny - zy
    local step = math.sqrt(dx * dx + dy * dy)
    if step <= 0 then return false end
    local _, _, zz = Horde.positionOf(zombie)
    return true, tonumber(zz) or 0, dx / step, dy / step, step
end

function Horde.crowdBlocks(other, zx, zy, zz, ux, uy, step)
    if type(other.isDead) == "function" and other:isDead() == true then return Horde.crowdSkip("dead") end
    if type(other.isSolidForSeparate) == "function" and other:isSolidForSeparate() ~= true then return Horde.crowdSkip("soft") end
    local ox, oy, oz = Horde.positionOf(other)
    if ox == nil then return Horde.crowdSkip("gone") end
    if math.abs((tonumber(oz) or zz) - zz) > 0.3 then return Horde.crowdSkip("z") end
    if (ox - zx) * ux + (oy - zy) * uy <= step * 0.5 then return Horde.crowdSkip("behind") end
    Horde.noteReason("crowdBlockedBy", "solid_ahead")
    return true
end

function Horde.crowdSkip(reason)
    Horde.noteReason("crowdSkippedBy", reason)
    return false
end

function Horde.crowdHit(other)
    if type(other.isProne) == "function" and type(other.isCrawling) == "function" then
        local ok, lying = pcall(Horde.lyingFlags, other, nil)
        if ok and lying == true then Horde.metrics.crowdByDown = (Horde.metrics.crowdByDown or 0) + 1 end
    end
    return true
end

function Horde.crowdJudged(other, actor)
    local bite = Horde.bites[other]
    return bite ~= nil and bite.actor == actor
end

function Horde.crowdsStep(other, nx, ny, room)
    local ox, oy = Horde.positionOf(other)
    return ox ~= nil and (ox - nx) ^ 2 + (oy - ny) ^ 2 < room
end

function Horde.contactStepped(zombie, actor, now)
    local ok, stepped = pcall(Horde.contactStep, zombie, actor, now)
    if ok and stepped == true then Horde.steppedZombie = zombie end
    return ok and stepped == true
end

function Horde.noteReach(zombie, now)
    local state = actionState(zombie)
    local why = "idle_other"
    if state == "walktoward" or state == "pathfind" then
        why = "walk_moving"
        local data = Horde.dataOf(zombie)
        local at = nil
        if data ~= nil then at = tonumber(data.ALifeChaseProgressAt) end
        if at ~= nil and now - at >= 400 then why = "walk_stalled" end
    elseif Horde.crowdedZombie == zombie then
        why = "idle_crowded"
    elseif Horde.steppedZombie == zombie then
        why = "idle_step"
    end
    Horde.noteReason("reachBy", why)
end

Horde.crawlReachSquared = 1.69

function Horde.noteCrawl(zombie)
    if type(zombie.isCrawling) ~= "function" or zombie:isCrawling() ~= true then return end
    local memory = chaseMemory[zombie]
    if memory == nil or memory.kind ~= "actor" or memory.prey == nil then return end
    if distanceSquared(zombie, memory.prey) > Horde.crawlReachSquared then return end
    local metrics = Horde.metrics
    metrics.crawlNearBeats = (metrics.crawlNearBeats or 0) + 1
    if memory.crawlNoted == true then return end
    memory.crawlNoted = true
    metrics.crawlNear = (metrics.crawlNear or 0) + 1
end

function Horde.bandIn(memory, now)
    if memory == nil then return end
    local metrics = Horde.metrics
    metrics.thinkIntervalMs = Horde.thinkIntervalMs
    local last = memory.bandThinkAt
    if last ~= nil and memory.firstBiteAt == nil and now > last and now - last < 2000 then
        metrics.bandThinkGapSumMs = (metrics.bandThinkGapSumMs or 0) + (now - last)
        metrics.bandThinkGaps = (metrics.bandThinkGaps or 0) + 1
        metrics.bandThinkMs = math.floor(metrics.bandThinkGapSumMs / metrics.bandThinkGaps)
    end
    memory.bandThinkAt = now
    if memory.bandAtMs == nil and memory.firstBiteAt == nil then memory.bandAtMs = now end
end

function Horde.bandOut(memory, now)
    if memory == nil then return end
    memory.bandThinkAt = nil
    local at = memory.bandAtMs
    if at == nil then return end
    memory.bandAtMs = nil
    local metrics = Horde.metrics
    metrics.bandLefts = (metrics.bandLefts or 0) + 1
    metrics.bandLeftSumMs = (metrics.bandLeftSumMs or 0) + math.max(0, now - at)
end

function Horde.bandBite(memory, now)
    local at = memory.bandAtMs
    if at == nil then return end
    memory.bandAtMs = nil
    local metrics = Horde.metrics
    metrics.bandBites = (metrics.bandBites or 0) + 1
    metrics.bandBiteSumMs = (metrics.bandBiteSumMs or 0) + math.max(0, now - at)
    metrics.bandBiteMs = math.floor(metrics.bandBiteSumMs / metrics.bandBites)
end

function Horde.deadBiter(zombie)
    if Horde.hitOn("zhunt_step_solid") then Horde.forgetBody(zombie) end
end

function Horde.keptContact(zombie, actor, data)
    if not Horde.hitOn("zvn_contact_aim") then return nil end
    local since = data.ALifeContactSinceMs
    if since == nil then return nil end
    local flat = distanceSquared(zombie, actor)
    if flat >= Horde.settings.contactRangeSquared then return nil end
    return since
end

function Horde.sideOf(actor, zombie)
    local ok, dot = pcall(Horde.lookDot, actor, zombie:getX(), zombie:getY())
    if not ok or dot == nil then return "front" end
    if dot > Horde.zvn.sideFront then return "front" end
    if dot < Horde.zvn.sideBehind then return "behind" end
    return "side"
end

function Horde.flinchFor(actor, zombie, heavy, pushed, pushedHold, window)
    local settings = Horde.settings
    local hold = math.min(tonumber(heavy and settings.biteReactHeavyMs or settings.biteReactMs) or 200, window)
    if hold <= 0 then hold = nil end
    local side = Horde.sideOf(actor, zombie)
    Horde.noteReason("flinches", heavy and (side .. "_heavy") or side)
    if side == "behind" then return "hit_react_behind", hold end
    if heavy and side == "front" and pushed ~= nil and pushed ~= "hit_react" then return pushed, pushedHold end
    return "hit_react", hold
end

function Horde.passingVictim(actor)
    if type(actor.isMoving) ~= "function" then return false end
    local okMoving, moving = pcall(actor.isMoving, actor)
    return okMoving and moving == true
end

function Horde.passing(zombie, actor)
    if not Horde.hitOn("zvn_pass_swipe") or not Horde.passingVictim(actor) then return false end
    local ok, dot = pcall(Horde.lookDot, actor, zombie:getX(), zombie:getY())
    if ok and dot ~= nil and dot >= Horde.zvn.passFacingCos then return false end
    Horde.metrics.passSwipes = (Horde.metrics.passSwipes or 0) + 1
    return true
end

function Horde.heardMark(actor, now)
    local marks = Horde.marks
    for index = #marks, 1, -1 do
        local mark = marks[index]
        if mark.shooter == actor and now < (tonumber(mark.untilMs) or 0) and mark.x ~= nil then return mark end
    end
    return nil
end

function Horde.heardAim(zombie, actor, x, y, now)
    local memory = chaseMemory[zombie]
    if memory == nil or memory.prey ~= actor or memory.drawnUntilMs == nil or now >= memory.drawnUntilMs then
        return x, y
    end
    local rules = Horde.zvn
    local memo = Horde.sightMemo[zombie]
    local seen = memo ~= nil and memo.seen ~= nil and memo.seen[actor] or nil
    if seen ~= nil and now - seen < rules.heardSeenMs then return x, y end
    local zx, zy = zombie:getX(), zombie:getY()
    local sense = Horde.settings.senseTiles
    if (x - zx) ^ 2 + (y - zy) ^ 2 <= sense * sense then return x, y end
    local mark = Horde.heardMark(actor, now)
    if mark == nil or memory.heardDoneAt == mark.atMs then return x, y end
    if memory.heardAtMs ~= mark.atMs then
        memory.heardAtMs = mark.atMs
        local spread = math.min(rules.heardFuzzMax,
            math.sqrt((mark.x - zx) ^ 2 + (mark.y - zy) ^ 2) * rules.heardFuzzPerTile)
        local dx, dy = 0, 0
        if spread > 0 and type(ZombRand) == "function" then
            dx = (ZombRand(201) - 100) / 100 * spread
            dy = (ZombRand(201) - 100) / 100 * spread
        end
        memory.heardDx, memory.heardDy = dx, dy
    end
    local hx, hy = mark.x + (memory.heardDx or 0), mark.y + (memory.heardDy or 0)
    local arrive = rules.heardArriveTiles
    if (hx - zx) ^ 2 + (hy - zy) ^ 2 <= arrive * arrive then
        memory.heardDoneAt = mark.atMs
        Horde.metrics.heardArrived = (Horde.metrics.heardArrived or 0) + 1
        return x, y
    end
    Horde.metrics.heardAims = (Horde.metrics.heardAims or 0) + 1
    return hx, hy
end

function Horde.frontSees(look, x, y, flat)
    if look.fx == nil then return false end
    local reach = Horde.settings.noticeTiles
    if flat >= reach * reach or flat <= 0 then return false end
    local dx, dy = x - look.zx, y - look.zy
    local scale = math.sqrt(flat * (look.fx * look.fx + look.fy * look.fy))
    if scale <= 0 or (look.fx * dx + look.fy * dy) / scale < Horde.zvn.frontCos then return false end
    Horde.metrics.frontSeen = (Horde.metrics.frontSeen or 0) + 1
    return true
end

function Horde.touchSense(look, body, flat)
    if look.fx == nil or flat > Horde.zvn.touchSquared then return false end
    if not Horde.mouthReaches(look.zombie, body) then return false end
    Horde.metrics.touches = (Horde.metrics.touches or 0) + 1
    return true
end

function Horde.refusalKind(look, row)
    local kind = Horde.lastSightName == "ClearThroughClosedDoor" and "door" or "wall"
    if type(getCell) ~= "function" then return kind end
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return kind end
    local from = cell:getGridSquare(math.floor(look.zx), math.floor(look.zy), math.floor(look.zz))
    local to = cell:getGridSquare(math.floor(row.x), math.floor(row.y), math.floor(row.z))
    if from == nil or to == nil or type(from.isOutside) ~= "function" or type(to.isOutside) ~= "function" then
        return kind .. "_unloaded"
    end
    local a, b = from:isOutside() == true, to:isOutside() == true
    if a and b then return kind .. "_out" end
    if not a and not b then return kind .. "_in" end
    return kind .. "_cross"
end

function Horde.victimDown(actor)
    local drag = Horde.dragging[actor]
    if drag ~= nil and drag.lying == true then return true end
    if Horde.isDownState(actionState(actor)) then return true end
    local grounded = false
    pcall(function() grounded = actor:isOnFloor() == true end)
    return grounded
end

function Horde.contactGrace(zombie, now, settings, actor)
    local data = Horde.nearData(zombie)
    local since = tonumber(data.ALifeContactSinceMs)
    local victim = Horde.preyData(actor)
    local uid = victim ~= nil and victim.ProjectALifeUID or tostring(actor)
    if since == nil or data.ALifeContactUID ~= uid then
        data.ALifeContactSinceMs = now
        data.ALifeContactUID = uid
        Horde.metrics.contacts = (Horde.metrics.contacts or 0) + 1
    elseif now - since >= settings.contactGraceMs then
        return true
    end
    return false
end

function Horde.victimPresent(actor)
    local present = actor:isDead() ~= true and actor:getCurrentSquare() ~= nil
    return present
end

function Horde.closeIn(zombie, actor, distance, now)
    local settings = Horde.settings
    local reaches = Horde.zh.near == true and Horde.tk.zombie == zombie and Horde.tk.mouthBody == actor
    if not reaches then reaches = Horde.mouthReaches(zombie, actor) end
    if not reaches and Horde.climbs(zombie, actor) then
        Horde.markSprint(zombie)
        pursueByLocation(zombie, actor)
        return Horde.biteWait("climb")
    end
    if not reaches then
        Horde.metrics.blocked = (Horde.metrics.blocked or 0) + 1
        Horde.markSprint(zombie)
        pursueByLocation(zombie, actor)
        return Horde.biteWait("edge")
    end

    if Horde.hitOn("zombiehit_unstack") and distance < Horde.settings.unstackSquared then
        local shoved, shovedOk = pcall(Horde.unstack, zombie, actor, now)
        if shoved and shovedOk == true then return Horde.biteWait("unstack") end
    end
    if Horde.hitOn("zombiehit_reach") or Horde.hitOn("zvn_edge_reach") then
        local refused = Horde.startRefusal(zombie, actor, distance)
        if refused ~= nil then
            Horde.hitRefuse("start_" .. refused)
            Horde.crowdedZombie = nil
            Horde.steppedZombie = nil
            if refused == "reach" and not (Horde.hitOn("zvn_contact_aim") and Horde.contactStepped(zombie, actor, now))
                    and Horde.crowdedZombie ~= zombie then
                pursueByLocation(zombie, actor)
            end
            if refused == "reach" then Horde.noteReach(zombie, now) end
            return Horde.biteWait(refused)
        end
    end
    if Horde.noticeWait(zombie, actor, distance, now) then return Horde.biteWait("notice") end

    Horde.endChase(zombie)
    local graceCall, graceOk = pcall(Horde.contactGrace, zombie, now, settings, actor)
    if not (graceCall and graceOk == true) then return Horde.biteWait("grace") end
    if distance > settings.overlapSquared and not Horde.facingFor(zombie, actor, now) then
        Horde.metrics.blocked = (Horde.metrics.blocked or 0) + 1
        return Horde.biteWait("facing")
    end
    local bumpOk, bump = pcall(zombie.getBumpType, zombie)
    if bumpOk and Horde.isBiteName(bump) then
        if Horde.staleBump(zombie) then return Horde.biteWait("stale_bump") end
        Horde.renameBite(zombie, bump)
        return
    end

    local presentCall, present = pcall(Horde.victimPresent, actor)
    present = presentCall and present == true
    if not present then
        Horde.metrics.bitesRefused = (Horde.metrics.bitesRefused or 0) + 1
        stopPursuit(zombie)
        return
    end

    if not Horde.teethReady(actor, zombie, now) then return end
    local nextPose = Horde.poseGapUntil(zombie, now)
    if nextPose ~= nil and now < nextPose then return end
    Horde.startBite(zombie, actor, now)
end

function Horde.poseGapUntil(zombie, now)
    local poseOk, poseData = pcall(Horde.nearData, zombie)
    local nextPose
    if poseOk and type(poseData) == "table" then nextPose = tonumber(poseData.ALifeNextBitePoseAtMs) end
    if nextPose ~= nil and now < nextPose then Horde.biteWait("pose_gap") end
    return nextPose
end

function Horde.noteAttackKind(kind)
    Horde.noteReason("attackKinds", kind)
end

function Horde.attackKind(actor, flat, passing)
    local tuning = Horde.tuning
    if tuning.attackVariants ~= true or tuning.biteEscapeTest == true or type(ZombRand) ~= "function" then return nil end
    local mix = Horde.attackMix
    local rows = (tonumber(flat) or 1) <= mix.closeSquared and mix.close or mix.mid
    if Horde.hitOn("zt_scratch_first") then
        rows = (tonumber(flat) or 1) <= mix.closeSquared and mix.scratchClose or mix.scratchMid
    end
    local okData, coverData = pcall(actor.getModData, actor)
    local covered = okData and type(coverData) == "table" and (tonumber(coverData.ProjectALifeCoverUntilMs) or 0) > getTimestampMs()
    local scratch = (tonumber(tuning.scratchPercent) or 35) / 35
    local kinds = Horde.attackKinds
    local total = 0
    for index = 1, #rows do
        local weight = rows[index][2]
        if rows[index][1] == "claw" then weight = weight * scratch end
        if passing == true and kinds[rows[index][1]].claw ~= true then weight = 0 end
        total = total + weight
    end
    if total <= 0 then return passing == true and "claw" or nil end
    local roll = ZombRand(math.max(1, math.floor(total * 100))) / 100
    for index = 1, #rows do
        local name, weight = rows[index][1], rows[index][2]
        if name == "claw" then weight = weight * scratch end
        if passing == true and kinds[name].claw ~= true then weight = 0 end
        roll = roll - weight
        if roll < 0 then
            if covered and (name == "lunge" or name == "lungeHigh") then return "lungeLow" end
            return name
        end
    end
    if passing == true then return "claw" end
    return rows[#rows][1]
end

function Horde.startBite(zombie, actor, now)

    Horde.wake(zombie)
    local low = Horde.victimDown(actor)

    Horde.metrics.bites = Horde.metrics.bites + 1
    markBiteWindow(actor, Horde.settings.biteWindowMs)
    pcall(function() actor:setZombiesDontAttack(true) end)
    local claw = false
    local kind, variantBump
    if not low and Horde.tuning.attackAnims == true and type(ZombRand) == "function" then
        local flatOk, flat = pcall(distanceSquared, zombie, actor)
        local passOk, passing = pcall(Horde.passing, zombie, actor)
        passing = passOk and passing == true
        kind = Horde.attackKind(actor, flatOk and flat or 1, passing)
        if kind ~= nil then
            claw = Horde.attackKinds[kind].claw == true
            variantBump = Horde.attackKinds[kind].bump
            if ProjectALife.ZombieAttackAnim ~= nil then variantBump = ProjectALife.ZombieAttackAnim.bump(variantBump) end
        else
            claw = passing or ZombRand(100) < Horde.tuning.scratchPercent
        end
    end
    local typed = Horde.tuning.attackAnims == true
    local escapeTest = Horde.tuning.biteEscapeTest == true
    playBite(zombie, low, claw, typed, escapeTest, variantBump)
    pcall(function()
        local gap, spreadMs = Horde.poseGap()
        local spread = type(ZombRand) == "function" and ZombRand(spreadMs + 1) or 0
        zombie:getModData().ALifeNextBitePoseAtMs = now + gap + spread
    end)

    pcall(function()
        local data = actor:getModData()
        local perception = ProjectALife.Perception
        if type(data) == "table" and perception ~= nil
                and type(perception.noteAttacker) == "function"
                and type(data.ProjectALifeUID) == "string" then
            perception.noteAttacker(data.ProjectALifeUID, zombie, Horde.settings.retaliateMs, "zombie")
        end
    end)
    openBite(zombie, actor, low, claw, typed, escapeTest, kind)
    Horde.bites[zombie].openedAtMs = now
    Horde.markMovingBite(zombie, actor, now)
    Horde.noteFirstBite(zombie, now)
    Horde.noteAttackKind(kind or (claw and "claw" or "bite"))
    local zfight = Horde.zfightOf()
    if zfight ~= nil then pcall(zfight.noteBite, actor, zombie, kind or (claw and "claw" or "bite"), low, now) end
    Horde.checkDrag(actor, zombie, now)
end

function Horde.noteCorpse(body)
    if body == nil or type(body.getModData) ~= "function" then return end
    if type(body.hasModData) == "function" and body:hasModData() ~= true then return end
    local data = body:getModData()
    if type(data) ~= "table" or (data.ProjectALifeCorpseOf == nil and data.ProjectALifeUID == nil) then return end
    local x, y, z = Horde.positionOf(body)
    if x == nil then return end
    local corpses = Horde.corpses
    if #corpses >= (tonumber(Horde.settings.corpseLimit) or 16) then table.remove(corpses, 1) end
    corpses[#corpses + 1] = { body = body, x = x, y = y, z = z }
end

function Horde.corpseLive(row)
    local body = nil
    if row ~= nil then body = row.body end
    if body == nil or type(body.getStaticMovingObjectIndex) ~= "function" then return false end
    return body:getStaticMovingObjectIndex() ~= -1
end

function Horde.hungry(zombie)
    if zombie == nil or isOwnedActor(zombie) or not isAlive(zombie) then return false end
    if type(zombie.setBodyToEat) ~= "function" or type(zombie.getEatBodyTarget) ~= "function"
            or type(zombie.getTarget) ~= "function" then return false end
    if zombie:getEatBodyTarget() ~= nil or zombie:getTarget() ~= nil then return false end
    if type(zombie.isCrawling) == "function" and zombie:isCrawling() == true then return false end
    if chaseMemory[zombie] ~= nil or Horde.bites[zombie] ~= nil then return false end
    if Horde.zh.eat == true and Horde.zhLiveNear(zombie, Horde.zh.eatBreakTiles) then return false end
    return actionState(zombie) == "idle"
end

function Horde.eatersOf(body)
    if type(body.getEatingZombies) ~= "function" then return 0 end
    local eaters = body:getEatingZombies()
    if eaters == nil or type(eaters.size) ~= "function" then return 0 end
    return tonumber(eaters:size()) or 0
end

function Horde.corpseFor(zombie)
    local zx, zy, zz = Horde.positionOf(zombie)
    if zx == nil then return nil end
    local settings = Horde.settings
    local reach = tonumber(settings.feedTiles) or 10
    local best, bestFlat = nil, reach * reach
    for index = 1, #Horde.corpses do
        local row = Horde.corpses[index]
        local dx, dy = row.x - zx, row.y - zy
        local flat = dx * dx + dy * dy
        if flat < bestFlat and math.abs(row.z - zz) < settings.floorBand
                and Horde.eatersOf(row.body) < (tonumber(settings.feedEaters) or 3)
                and Horde.lungeLine(zombie, row.body) then
            best, bestFlat = row, flat
        end
    end
    return best
end

function Horde.nearCorpse(zombie)
    local zx, zy = Horde.positionOf(zombie)
    if zx == nil then return false end
    local reach = tonumber(Horde.settings.feedTiles) or 10
    reach = reach * reach
    local corpses = Horde.corpses
    for index = 1, #corpses do
        local row = corpses[index]
        local dx, dy = row.x - zx, row.y - zy
        if dx * dx + dy * dy < reach then return true end
    end
    return false
end

function Horde.feed(now)
    local corpses = Horde.corpses
    for index = #corpses, 1, -1 do
        if not Horde.corpseLive(corpses[index]) then table.remove(corpses, index) end
    end
    if #corpses == 0 or type(getCell) ~= "function" then return 0 end
    local cell = getCell()
    if cell == nil or type(cell.getZombieList) ~= "function" then return 0 end
    local list = cell:getZombieList()
    if list == nil or type(list.size) ~= "function" or type(list.get) ~= "function" then return 0 end
    local fed = 0
    local nearOn = Horde.qaOn("qadeep_feed_near")
    for index = 0, list:size() - 1 do
        local zombie = list:get(index)
        if (not nearOn or (zombie ~= nil and Horde.nearCorpse(zombie))) and Horde.hungry(zombie) and Horde.steersHere(zombie) then
            local row = Horde.corpseFor(zombie)
            if row ~= nil then
                zombie:setBodyToEat(row.body)
                fed = fed + 1
            end
        end
    end
    Horde.metrics.fed = (Horde.metrics.fed or 0) + fed
    return fed
end

function Horde.feedBeat()
    if #Horde.corpses == 0 or not Horde.enabled then return end
    local now = Horde.frameNowMs or getTimestampMs()
    if now < (Horde.feedAtMs or 0) then return end
    Horde.feedAtMs = now + (tonumber(Horde.settings.feedEveryMs) or 3000)
    pcall(Horde.feed, now)
end

Horde.gunfire = nil

function Horde.provoke(zombie, actor)
    if zombie == nil or actor == nil then return end
    if isOwnedActor(zombie) then return end
    local untilMs = getTimestampMs() + Horde.settings.hitWindowMs
    local memory = chaseMemory[zombie]
    if memory == nil then
        chaseMemory[zombie] = { provoked = actor, provokedUntilMs = untilMs }
    else
        memory.provoked, memory.provokedUntilMs = actor, untilMs
    end
    Horde.recallFar(zombie)
end

function Horde.stunMs()
    return math.floor(Horde.sandboxNumber("Combat_ZombieStunMs", 1100, 0, 3000))
end

Horde.stunGuardMs = 2500

function Horde.stunGuarded(data, now)
    if not Horde.hitOn("zombiestun_chain_cap") then return false end
    local guard = tonumber(data.ALifeStunGuardUntilMs)
    return guard ~= nil and now < guard
end

function Horde.stunned(zombie, now)
    local data = Horde.headRead(zombie)
    local untilMs = data ~= nil and tonumber(data.ALifeStunUntilMs) or nil
    if untilMs == nil then return false end
    if (tonumber(now) or getTimestampMs()) >= untilMs then
        data.ALifeStunUntilMs = nil
        return false
    end
    return true
end

function Horde.cancelBite(zombie)
    if Horde.bites[zombie] == nil then return false end
    pcall(function()
        zombie:setBumpType("")
        zombie:setBumpDone(true)
        zombie:setVariable("BumpDone", true)
        zombie:setVariable("BumpAnimFinished", true)
    end)
    clearBite(zombie)
    Horde.metrics.bitesCut = (Horde.metrics.bitesCut or 0) + 1
    return true
end

function Horde.stun(zombie, attacker, durationMs)
    if zombie == nil or not Horde.enabled or isOwnedActor(zombie) or not isAlive(zombie) then return false end
    local span = tonumber(durationMs) or Horde.stunMs()
    if span <= 0 then return false end
    local data = Horde.dataOf(zombie)
    if data == nil then return false end
    local now = Horde.frameNowMs or getTimestampMs()
    if Horde.stunGuarded(data, now) then return false end
    if now + span > (tonumber(data.ALifeStunUntilMs) or 0) then data.ALifeStunUntilMs = now + span end
    if Horde.hitOn("zombiestun_chain_cap") then data.ALifeStunGuardUntilMs = (tonumber(data.ALifeStunUntilMs) or (now + span)) + Horde.stunGuardMs end
    local bite = Horde.bites[zombie]
    if bite ~= nil and bite.landed ~= true then Horde.cancelBite(zombie) end
    stopPursuit(zombie)
    Horde.metrics.stunned = (Horde.metrics.stunned or 0) + 1
    return true
end

function Horde.noteGunfire(shooter, radius, untilMs, holdMs)
    local reach = math.min(tonumber(radius) or 20, Horde.settings.gunfireNoticeTiles)
    local now = Horde.frameNowMs
    if now == nil and type(getTimestampMs) == "function" then now = getTimestampMs() end
    now = now or 0
    local policy = ProjectALife.ZombieRetarget
    local newEvent = policy == nil or policy.markVerdict(shooter, now)
    local marks, fresh, mark = Horde.marks, {}, nil
    for index = 1, #marks do
        local entry = marks[index]
        if entry.shooter == shooter then mark = entry
        elseif now < (tonumber(entry.untilMs) or 0) and #fresh < Horde.markLimit - 1 then
            fresh[#fresh + 1] = entry
        end
    end
    local squared = reach * reach
    local renewed, grew = mark == nil, false
    if mark == nil then
        mark = { shooter = shooter }
    elseif now < (tonumber(mark.untilMs) or 0) then
        grew = squared > (mark.radiusSquared or 0)
        if (mark.radiusSquared or 0) > squared then squared = mark.radiusSquared end
        if (mark.holdMs or 0) > (tonumber(holdMs) or 0) then holdMs = mark.holdMs end
    else
        renewed = true
    end
    mark.radiusSquared, mark.untilMs, mark.holdMs = squared, tonumber(untilMs) or 0, holdMs
    local sx, sy, sz = Horde.positionOf(shooter)
    if sx ~= nil then mark.x, mark.y, mark.z, mark.atMs = sx, sy, sz, now end
    if newEvent then mark.drawCount = 0 end
    fresh[#fresh + 1] = mark
    Horde.marks = fresh
    Horde.gunfire = mark

    if newEvent then Horde.recallAllFar() end
    if Horde.zcap.on == true and (newEvent or renewed or grew) then Horde.zfarRebeat(now) end
end

function Horde.noteMelee(shooter, untilMs)
    local settings = Horde.settings
    local now = Horde.frameNowMs
    if now == nil and type(getTimestampMs) == "function" then now = getTimestampMs() end
    now = now or 0
    local marks = Horde.marks
    for index = 1, #marks do
        local mark = marks[index]
        if mark.shooter == shooter and now < (tonumber(mark.untilMs) or 0) - 2000 then return end
    end
    Horde.metrics.meleeNoise = (Horde.metrics.meleeNoise or 0) + 1
    Horde.noteGunfire(shooter, settings.meleeNoticeTiles, untilMs, settings.meleeHoldMs)
end

function Horde.reset()
    for zombie in pairs(chaseMemory) do Horde.stopAggro(zombie) end
    for actor in pairs(Horde.dragging) do Horde.clearDrag(actor) end
    Horde.dragging = {}
    Horde.tuneAtMs = 0
    Horde.bites = setmetatable({}, { __mode = "k" })
    Horde.biteCount = 0
    Horde.shoves, Horde.shoveCount = setmetatable({}, { __mode = "k" }), 0
    Horde.playerClaims = setmetatable({}, { __mode = "k" })
    nextThinkAt = setmetatable({}, { __mode = "k" })
    Horde.capReset()
    actorCache, actorCacheAtMs = {}, 0
    if Horde.rk ~= nil then Horde.rk.prev, Horde.rk.cur = {}, {} end
    Horde.resetCell()
    Horde.gunfire = nil
    Horde.marks = {}
    if ProjectALife.ZombieRetarget ~= nil then ProjectALife.ZombieRetarget.reset() end
    if ProjectALife.ZombieDir ~= nil then ProjectALife.ZombieDir.reset() end
    Horde.markCache = { marks = {}, xs = {}, ys = {}, count = 0 }
    Horde.quietMemo = setmetatable({}, { __mode = "k" })

    Horde.guardDisabledAt, Horde.guardRetryMs = {}, {}
    Horde.frameNowMs, Horde.roster = nil, nil
    Horde.rosterListed, Horde.rosterAtMs = nil, nil
    Horde.preyList, Horde.preyAtMs = nil, nil
    Horde.rowIndex, Horde.rowSerial = nil, 0
    Horde.gridOrder, Horde.gridMark, Horde.gridCall = {}, {}, 0
    Horde.beatPhase = 0
    Horde.farBeats = {}
    Horde.farSkip = {}
    Horde.fxClear()
    Horde.fx.rosterAt = 0
    Horde.throttleReset(true)
    Horde.lowerMemo, Horde.lowerMemoSize = {}, 0
    Horde.verdictMemo, Horde.verdictMemoSize = {}, 0
    Horde.memoLimit = 256
    Horde.dropAllSprints()
    Horde.lunging = setmetatable({}, { __mode = "k" })
    Horde.senseAnswer, Horde.senseUntil, Horde.senseCount = {}, {}, 0
    Horde.sightMemo = setmetatable({}, { __mode = "k" })
    Horde.rayStamp, Horde.rayCount = nil, 0
    Horde.targetStats = nil
    Horde.preyIds, Horde.preyIdCount = {}, 0
    Horde.dealNear, Horde.dealMine, Horde.dealMarked = {}, {}, {}
    Horde.picks, Horde.look, Horde.choice = {}, {}, { kind = "none" }
    local metrics = Horde.metrics
    metrics.biteWaits = type(metrics.biteWaits) == "table" and metrics.biteWaits or {}
    metrics.biteMisses = type(metrics.biteMisses) == "table" and metrics.biteMisses or {}
    metrics.hitRefused = type(metrics.hitRefused) == "table" and metrics.hitRefused or {}
    metrics.bumpRefusedBy = type(metrics.bumpRefusedBy) == "table" and metrics.bumpRefusedBy or {}
    metrics.wounds = type(metrics.wounds) == "table" and metrics.wounds or {}
    metrics.attackKinds = type(metrics.attackKinds) == "table" and metrics.attackKinds or {}
    metrics.infections, metrics.lunges, metrics.fed = metrics.infections or 0, metrics.lunges or 0, metrics.fed or 0
    metrics.stunned, metrics.bitesCut = metrics.stunned or 0, metrics.bitesCut or 0
    metrics.pathHeld, metrics.pathBudget = metrics.pathHeld or 0, metrics.pathBudget or 0
    metrics.pathStalled = metrics.pathStalled or 0
    metrics.pathLatencyCount, metrics.pathLatencySumMs = metrics.pathLatencyCount or 0, metrics.pathLatencySumMs or 0
    metrics.pathLatencyMaxMs = metrics.pathLatencyMaxMs or 0
    Horde.pathBucket = { tokens = 0 }
    Horde.pathPending, Horde.pathPendingCount, Horde.pathSweepAtMs = {}, 0, 0
    Horde.corpses, Horde.feedAtMs = {}, 0
    metrics.sightRefused = metrics.sightRefused or 0
    metrics.sightRays = metrics.sightRays or 0
    metrics.switched = metrics.switched or 0
    metrics.bumped = metrics.bumped or 0
    local settings = Horde.settings
    settings.farIdleMs = settings.farIdleMs or 1000
    settings.farSkipMs = settings.farSkipMs or 800
    settings.farChaseMs = settings.farChaseMs or 600
    settings.farChaseTiles = settings.farChaseTiles or 10
    settings.nearHalfTiles = settings.nearHalfTiles or 5
    settings.switchRatio = settings.switchRatio or 1.15
    settings.preyHoldMs = settings.preyHoldMs or 1200
    settings.awareSeen = settings.awareSeen or 1.0
    settings.awareSensed = settings.awareSensed or 0.5
    settings.awareNamed = settings.awareNamed or 0.8
    settings.awareSpotted = settings.awareSpotted or 1.0
    settings.hitWeight = settings.hitWeight or 3
    settings.hitWindowMs = settings.hitWindowMs or 9000
    settings.preyWeight = settings.preyWeight or 1.0
    settings.vehicleWeight = settings.vehicleWeight or 0.5
    settings.rayFrameCap = settings.rayFrameCap or 120
    settings.rememberMs = settings.rememberMs or 3000
    settings.awareRemembered = settings.awareRemembered or 0.9
    settings.meleeNoticeTiles = settings.meleeNoticeTiles or 10
    settings.meleeHoldMs = settings.meleeHoldMs or 5000
    settings.senseTiles = settings.senseTiles or 4
    settings.npcHearTiles = settings.npcHearTiles or 10
    settings.repathMs = settings.repathMs or 900
    settings.repathMaxMs = settings.repathMaxMs or 6400
    settings.pathWaitMs = settings.pathWaitMs or 4000
    settings.pathGoalTiles = settings.pathGoalTiles or 2.5
    settings.pathPerSecond = settings.pathPerSecond or 16
    settings.pathBurst = settings.pathBurst or 8
    settings.pathInflightMax = settings.pathInflightMax or 24
    settings.pathNearTiles = settings.pathNearTiles or 6
end

function Horde.auditLines(actor, lines)
    if actor == nil or type(lines) ~= "table" or type(getCell) ~= "function"
            or type(actor.getX) ~= "function" or type(actor.getY) ~= "function"
            or type(actor.getZ) ~= "function" or type(actor.getModData) ~= "function" then return end
    local cell = getCell()
    if cell == nil or type(cell.getZombieList) ~= "function" then return end
    local list = cell:getZombieList()
    if list == nil or type(list.size) ~= "function" or type(list.get) ~= "function" then return end
    local ax, ay, az, data = actor:getX(), actor:getY(), actor:getZ(), actor:getModData()
    local now = type(getTimestampMs) == "function" and getTimestampMs() or 0
    local count = 0
    for index = 0, list:size() - 1 do
        local zombie = list:get(index)
        if zombie ~= nil and zombie ~= actor and type(zombie.getX) == "function"
                and type(zombie.getY) == "function" and type(zombie.getZ) == "function"
                and type(zombie.getModData) == "function" and not Horde.markedOurs(zombie) then
            local dx, dy, dz = zombie:getX() - ax, zombie:getY() - ay, zombie:getZ() - az
            local flat = dx * dx + dy * dy
            if flat <= 900 then
                local memory, bite = chaseMemory[zombie], Horde.bites[zombie]
                local chasing = memory ~= nil and memory.prey == actor
                local contact = flat < Horde.settings.contactRangeSquared and math.abs(dz) < Horde.settings.floorBand
                local seen = "unknown"
                if now < (Horde.senseUntil[zombie] or 0) then
                    seen = tostring(Horde.senseAnswer[zombie] == actor)
                end
                local preyText = ""
                if memory ~= nil and memory.prey ~= nil and memory.prey ~= actor then
                    local px, py = Horde.positionOf(memory.prey)
                    preyText = " preyKind=" .. tostring(memory.kind)
                    if px ~= nil then
                        preyText = preyText .. " preyDist=" .. string.format("%.1f",
                            math.sqrt((px - zombie:getX()) ^ 2 + (py - zombie:getY()) ^ 2))
                    end
                end
                local refused = "no_chase_record"
                if not Horde.enabled then refused = "disabled"
                elseif math.abs(dz) >= Horde.settings.floorBand then refused = "floor"
                elseif bite ~= nil and bite.actor == actor then refused = "none"
                elseif memory ~= nil and memory.prey ~= actor then refused = "other_prey"
                elseif chasing then refused = "none"
                elseif flat >= Horde.settings.noticeTiles * Horde.settings.noticeTiles then refused = "range"
                elseif seen == "false" then refused = "sight"
                elseif seen == "unknown" then refused = "not_looked" end
                local id = type(zombie.getID) == "function" and zombie:getID() or "unknown"
                lines[#lines + 1] = "[ALIFE-HORDE] zombie=" .. tostring(id)
                    .. " npc=" .. tostring(type(data) == "table" and data.ProjectALifeUID or "unknown")
                    .. " dist=" .. string.format("%.2f", math.sqrt(flat)) .. " seen=" .. seen
                    .. " chasing=" .. tostring(chasing) .. " contact=" .. tostring(contact)
                    .. " bite=" .. tostring(bite ~= nil and bite.actor == actor) .. " refusedBy=" .. refused .. preyText
                count = count + 1
                if count >= 128 then return end
            end
        end
    end
end

function Horde.fastOn()
    local now = Horde.frameNowMs or getTimestampMs()
    local at = Horde.fastFlagAt or 0
    if now >= at or now < at - 6000 then
        Horde.fastFlagAt = now + 3000
        local lab = ProjectALife.Experiments
        Horde.fastFlag = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf3_horde_fastskip") == true
    end
    return Horde.fastFlag == true
end

function Horde.fastEntry(guarded)
    local fx = Horde.fx
    return function(zombie)
        if zombie ~= nil then
            local outUntil = fx.out[zombie]
            if outUntil ~= nil then
                if fx.now < outUntil and Horde.bites[zombie] == nil and Horde.shoves[zombie] == nil
                        and (fx.empty[zombie] ~= outUntil or Horde.emptyStill(zombie)) then return end
                fx.out[zombie] = nil
            end
        end
        if zombie ~= nil and Horde.enabled and Horde.guardDisabled.onZombieUpdate ~= true then
            local skipUntil = Horde.farSkip[zombie]
            if skipUntil ~= nil and Horde.bites[zombie] == nil and Horde.shoves[zombie] == nil and Horde.fastOn()
                    and (Horde.frameNowMs or getTimestampMs()) < skipUntil then
                Horde.metrics.farSkipped = (Horde.metrics.farSkipped or 0) + 1
                Horde.metrics.fastSkipped = (Horde.metrics.fastSkipped or 0) + 1
                return
            end
        end
        return guarded(zombie)
    end
end

function Horde.register()
    if Horde.registered then return true end
    if type(Events) ~= "table" or Events.OnZombieUpdate == nil
            or type(Events.OnZombieUpdate.Add) ~= "function" then
        return false, "on_zombie_update_unavailable"
    end
    local handlers = ProjectALife.Handlers
    local guardedZombie = Horde.fastEntry(Horde.guard("onZombieUpdate", Horde.zombieEntry))
    if handlers ~= nil then
        handlers.add("OnZombieUpdate", "ALifeHordeRelations", guardedZombie, { safe = true })
    else
        Events.OnZombieUpdate.Add(guardedZombie)
    end
    if Events.OnHitZombie ~= nil and type(Events.OnHitZombie.Add) == "function" then
        Events.OnHitZombie.Add(Horde.onPlayerHitZombie)
    end

    local frame = Events.OnTickEvenPaused or Events.OnTick
    if frame ~= nil and type(frame.Add) == "function" then
        local guardedStamp = Horde.guard("stampFrame", Horde.stampFrame)
        if handlers ~= nil then
            handlers.add(handlers.pausedEvent(), "ALifeHordeRelations", guardedStamp, { safe = true, live = true })
        else
            frame.Add(guardedStamp)
        end
    end
    if Events.OnDeadBodySpawn ~= nil and type(Events.OnDeadBodySpawn.Add) == "function" then
        Events.OnDeadBodySpawn.Add(Horde.noteCorpse)
    end
    Horde.registered = true
    return true
end

Horde.register()

return Horde
