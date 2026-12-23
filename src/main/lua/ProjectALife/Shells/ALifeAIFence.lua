require "ProjectALife/Audio/ALifeSoundVolume"
require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Core/ALifeLeakSweep"
require "ProjectALife/Senses/ALifeFoliage"
require "ProjectALife/Shells/ALifeZombieLod"
require "ProjectALife/Shells/ALifeShellSimulation"
require "ProjectALife/Audio/ALifeAudioPolicy"
require "ProjectALife/Shells/ALifeTraversalHands"
require "ProjectALife/Compat/ALifeEquipEventShield"
require "ProjectALife/Shells/ALifeAnimations"
require "ProjectALife/Compat/ALifeInterop"
require "ProjectALife/Shells/ALifeArmor"
require "ProjectALife/Core/ALifeProfiler"
require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Shells/ALifeShoveResist"
require "ProjectALife/Driving/ALifeCarCombatHealth"
require "ProjectALife/Shells/ALifeRetreatGait"
require "ProjectALife/Shells/ALifeRubber"
ProjectALife = ProjectALife or {}

if ProjectALife.AIFence ~= nil then
    return ProjectALife.AIFence
end

local Interop = ProjectALife.Interop
local Fence = {
    owned = setmetatable({}, { __mode = "k" }),
    rejected = setmetatable({}, { __mode = "k" }),
    voicedShells = setmetatable({}, { __mode = "k" }),
    nextVoiceSweepAtMs = setmetatable({}, { __mode = "k" }),
    nextTraversalAudioSweepAtMs = setmetatable({}, { __mode = "k" }),
    nextPaceRefreshAtMs = setmetatable({}, { __mode = "k" }),
    nextTerrainSweepAtMs = setmetatable({}, { __mode = "k" }),
    terrainSlow = setmetatable({}, { __mode = "k" }),

    aimFacing = setmetatable({}, { __mode = "k" }),

    reloadBumpSinceMs = setmetatable({}, { __mode = "k" }),
    hitAudioPending = setmetatable({}, { __mode = "k" }),
    nextHitReactAtMs = setmetatable({}, { __mode = "k" }),

    roomSweptAt = setmetatable({}, { __mode = "k" }),
    roomFrame = 0,

    observersLive = true,

    lowerMemo = {},
    lowerMemoSize = 0,
    groundMemo = {},
    groundMemoSize = 0,
    memoLimit = 256,
    registered = false,
    voiceSweepIntervalMs = 3000,
    traversalAudioSweepIntervalMs = 200,
    paceRefreshIntervalMs = 100,
    stageCount = 17,
    stageAt = 0,
    terrainSweepIntervalMs = 500,

    aimTurnRadiansPerSecond = 2.8,
    aimFacingStaleMs = 300,

    reloadBumpOverdueMs = 12000,

    hitReactCooldownMs = 3000,
    meleeHitReactCooldownMs = 1100,
    hitReactionPercent = 100,
    rangedHitReactionPercent = 100,
    hitReactionMs = 200,
    hitCleanupWindowMs = 550,
    stunWindowMs = 6000,
    stunImmuneMs = 2500,
    stunScales = { fresh = { 1, 0.6 }, seasoned = { 1, 0.5 }, veteran = { 0.8, 0.35 }, predator = { 0.6, 0.25 } },
    stunArmoredScale = 0.7,
    hitCoverMs = 2200,

    groundRestMs = 1800,
    groundGetUpMs = 1100,
    metrics = {
        tracked = 0,
        updates = 0,
        failures = 0,
        lastError = nil,

        reactionsCut = 0,

        shovesShrugged = 0,

        freezesCleared = 0,

        finishers = 0,

        shovesAbsorbed = 0,
        stompsWeighed = 0,
        roomsRebound = 0,

        fenced = 0,
        restored = 0,

        delegatedKills = 0,

        physicsReactionsLeft = 0,

        ragdollLandings = 0,

        orphanPathsReleased = 0,

        crowdArrivals = 0,

        crowdNudges = 0,
        laneYields = 0,
        laneBlocked = 0,
        laneReturns = 0,
        laneShoves = 0,
        crowdBudgetSkips = 0,
        playerArrivals = 0,
        playerStopsRetried = 0,

        playerBumps = 0,
        playerBumpLinesHeld = 0,
    },
}
ProjectALife.AIFence = Fence
Fence.rubber = ProjectALife.Rubber

Fence.perf = { apply = true }
Fence.groundShell, Fence.groundCached = nil, nil

function Fence.refreshSwitches()
    local lab = ProjectALife.Experiments
    Fence.perf.apply = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf_fence_apply")
    local known = lab ~= nil and type(lab.enabled) == "function"
    Fence.perf.writes = known and lab.enabled("perfi_fence_writes") == true
    Fence.perf.rooms = known and lab.enabled("perfi_fence_rooms") == true
    Fence.perf.calm = known and lab.enabled("perf4_fence_calm") == true
    Fence.perf.p13 = known and lab.enabled("perf13_aifence2") == true
    Fence.perf.p16 = known and lab.enabled("perf16_aifence_growth") == true
    Fence.perf.why = known and lab.enabled("perf21_calm_reasons") == true and Fence.diagOn()
    Fence.perf.lod = known and lab.enabled("perf20_body_lod") == true
    Fence.perf.spans = known and lab.enabled("perf20_fence_spans") == true
    Fence.perf.stateMemo = known and lab.enabled("perf24_fence_statememo") == true
    Fence.perf.warm = known and lab.enabled("perf22_fence_warm") == true
    Fence.perf.budget = known and lab.enabled("perf23_budget_fence") == true
    Fence.perf.budgetCap = known and lab.enabled("perf23_budget_cap") == true
    Fence.perf.p17 = known and lab.enabled("perf17_zombie_hooks") == true
    local fast = known and lab.enabled("perf5_aifence") == true
    Fence.perf.aifence = fast
    Fence.perf.perfb = fast and lab.enabled("perfb_zombie_handlers") == true
    Fence.perf.perfd = fast and lab.enabled("perfd_fence_quick_sampled") == true
    Fence.perf.sway = fast and lab.enabled("aimsway_fix") == true
    Fence.perf.jitter = fast and lab.enabled("aimjitter_fix") == true
    Fence.perf.travLock = fast and lab.enabled("combat4_traverse_lock") == true
    Fence.perf.j2 = { owner = fast and lab.enabled("jitter2_owner") == true,
        back = fast and lab.enabled("jitter2_backwards") == true,
        aiming = fast and lab.enabled("jitter2_aiming") == true }
    Fence.perf.fastpath = known and lab.enabled("perf28_fence_fastpath") == true
    Fence.perf.frame = known and lab.enabled("perf28_fence_frame") == true
    Fence.perf.unseen = known and lab.enabled("perf28_fence_unseen") == true
    Fence.perf.thin = known and lab.enabled("perf28_fence_thin") == true
    Fence.perf.light = known and lab.enabled("perf28_fence_light") == true
    Fence.perf.heal2 = known and lab.enabled("perf28_fence_heal2") == true
    Fence.perf.tier = known and lab.enabled("perf28_fence_tier") == true
    Fence.perf.pq = known and lab.enabled("perfqw_fence_prechecks") == true
    Fence.quietReady = Fence.perf.fastpath == true and fast and Fence.perf.perfb == true and Fence.perf.perfd == true
end

function Fence.closeFrame()
    Fence.groundShell, Fence.groundCached = nil, nil
end

Fence.roomMemo = { sound = {}, seen = {}, count = 0 }

function Fence.roomIsSound(room, memo)
    if memo.sound[room] == room then return true end
    if room:getBuilding() == nil or room:getRoomDef() == nil then return false end
    local count = memo.count + 1
    memo.count = count
    memo.seen[count] = room
    memo.sound[room] = room
    return true
end

function Fence.closeRoomMemo(memo)
    for index = 1, memo.count do
        local room = memo.seen[index]
        if room ~= nil then memo.sound[room] = nil end
        memo.seen[index] = nil
    end
    memo.count = 0
end

function Fence.repairRoom(square, memo)
    if square == nil or square.getRoom == nil or square.getChunk == nil then return false end
    local room = square:getRoom()
    if room == nil or room.getBuilding == nil or room.getRoomDef == nil then return false end
    if memo ~= nil and Fence.roomIsSound(room, memo) then return false end
    if room:getBuilding() ~= nil and room:getRoomDef() ~= nil then return false end
    if square:getChunk() == nil or type(getWorld) ~= "function" or type(getCell) ~= "function" then return false end
    local cell, world = getCell(), getWorld()
    if cell == nil or world == nil or world.getMetaGrid == nil then return false end
    if cell:getGridSquare(square:getX(), square:getY(), square:getZ()) ~= square then return false end
    local meta = world:getMetaGrid()
    if meta == nil then return false end
    local definition = meta:getRoomAt(square:getX(), square:getY(), square:getZ())
    if definition ~= nil then
        local fresh = definition:getIsoRoom()
        if fresh == nil or fresh:getBuilding() == nil or fresh:getRoomDef() == nil then return false end

        square:setRoom(fresh)
    else

        square:setRoomID(-1)
    end
    square:RecalcProperties()
    Fence.metrics.roomsRebound = Fence.metrics.roomsRebound + 1
    return true
end

function Fence.repairOccupiedRooms()
    if Fence.callShell ~= nil then Fence.callShell, Fence.callStamp, Fence.stateWindow, Fence.stateShell = nil, nil, nil, nil end

    Fence.roomFrame = (Fence.roomFrame or 0) + 1
    Fence.groundShell, Fence.groundCached = nil, nil
    if Fence.roomFrame % 120 == 1 then Fence.refreshSwitches() end
    local probe = ProjectALife.Profiler
    local mark = probe ~= nil and probe.sampling and probe.nowMs() or nil

    local box = ProjectALife.BlackBox

    local live = type(isClient) == "function" and isClient()
        and (type(isServer) ~= "function" or not isServer())
    local executor = ProjectALife.Executor
    if not live and executor ~= nil and executor.started then live = true end
    Fence.observersLive = live and true or false

    local handsLive = type(isClient) == "function" and isClient()
    local memo = nil
    if Fence.perf.rooms == true then
        memo = Fence.roomMemo
        if memo.count > 0 then Fence.closeRoomMemo(memo) end
    end
    local full = Fence.roomPassDue()
    for shell in pairs(Fence.owned) do
        if handsLive then pcall(ProjectALife.TraversalHands.prepare, shell) end
        if shell.getCurrentSquare ~= nil then
            local square = shell:getCurrentSquare()
            if full or Fence.roomSquare[shell] ~= square then
                local ok, failure = pcall(Fence.repairRoom, square, memo)
                if not ok then Fence.metrics.lastError = tostring(failure) end
                if Fence.perf.p16 == true then Fence.roomSquare[shell] = square end
            end
            Fence.roomSweptAt[shell] = Fence.roomFrame
        end
    end

    if type(getSpecificPlayer) == "function" then

        local probeAt = nil
        if box ~= nil and box.enabled == true and type(getTimestampMs) == "function" then probeAt = getTimestampMs() end
        for index = 0, 3 do
            local player = getSpecificPlayer(index)
            if player ~= nil and player.getCurrentSquare ~= nil then
                local square = player:getCurrentSquare()
                if full or Fence.roomPlayerSquare[index + 1] ~= square then
                    pcall(Fence.repairRoom, square, memo)
                    if Fence.perf.p16 == true then Fence.roomPlayerSquare[index + 1] = square end
                end
                if probeAt ~= nil then pcall(Fence.probeBump, player, index, probeAt) end
            end
        end
    end
    if memo ~= nil then Fence.closeRoomMemo(memo) end
    if Fence.roomFrame % Fence.goneSweepFrames == 0 then Fence.sweepGone() end
    if mark ~= nil then probe.span("rooms", mark) end
end

Fence.bumpProbe = { gapMs = 1000, sampleMs = 100, linesPerMinute = 12, linesAtMs = nil, lines = 0, slots = {} }
function Fence.probeBump(player, index, now)
    if type(player.getX) ~= "function" or type(player.getBumpType) ~= "function" then return false end
    local probe = Fence.bumpProbe
    local slot = probe.slots[index + 1]
    if slot == nil or slot.player ~= player then
        slot = { player = player, x = player:getX(), y = player:getY(), atMs = now, speed = 0, bumped = false }
        probe.slots[index + 1] = slot
    elseif now < slot.atMs or now - slot.atMs >= probe.sampleMs then
        local x, y = player:getX(), player:getY()
        local span = now - slot.atMs
        if span > 0 and span <= 1000 then
            local dx, dy = x - slot.x, y - slot.y
            slot.speed = math.sqrt(dx * dx + dy * dy) * 1000 / span
        else
            slot.speed = 0
        end
        slot.x, slot.y, slot.atMs = x, y, now
    end
    local bump = player:getBumpType()
    if bump == nil or bump == "" then
        slot.bumped = false
        return false
    end
    if slot.bumped == true then return false end
    slot.bumped = true
    if type(player.getBumpedChr) ~= "function" then return false end
    local body = player:getBumpedChr()
    if body == nil or not Fence.isActorBody(body) then return false end
    Fence.metrics.playerBumps = (Fence.metrics.playerBumps or 0) + 1
    if slot.lineAtMs ~= nil and now >= slot.lineAtMs and now - slot.lineAtMs < probe.gapMs then return false end
    local blackBox = ProjectALife.BlackBox
    if blackBox == nil or blackBox.enabled ~= true then return false end
    local line = Fence.bumpLine(player, body, slot.speed, bump)
    if blackBox.enabled == true and type(blackBox.note) == "function" then
        blackBox.note(body, "player-bump", line)
    end
    local detect = type(blackBox.metrics) == "table" and blackBox.metrics.detect or nil
    if type(detect) == "table" then detect["player-bump"] = (detect["player-bump"] or 0) + 1 end
    if not Fence.spendProbeLine(now) then return true end
    slot.lineAtMs = now
    print(tostring(blackBox.marker) .. " detect=player-bump " .. line)
    return true
end

function Fence.spendProbeLine(now)
    local probe = Fence.bumpProbe
    if probe.linesAtMs == nil or now < probe.linesAtMs or now - probe.linesAtMs >= 60000 then
        probe.linesAtMs, probe.lines = now, 0
    end
    if (probe.lines or 0) >= (probe.linesPerMinute or 12) then
        Fence.metrics.playerBumpLinesHeld = (Fence.metrics.playerBumpLinesHeld or 0) + 1
        return false
    end
    probe.lines = (probe.lines or 0) + 1
    return true
end

function Fence.flag(value)
    if value == true then return "1" end
    return "0"
end

function Fence.bumpLine(player, body, speed, bump)
    local data = body:getModData()
    local moving, remote, owner = "?", "?", "none"
    if type(body.isMoving) == "function" then moving = Fence.flag(body:isMoving()) end
    if type(body.isRemoteZombie) == "function" then remote = Fence.flag(body:isRemoteZombie()) end
    if type(body.getOwnerPlayer) == "function" then
        local who = body:getOwnerPlayer()
        if who ~= nil and type(who.getUsername) == "function" then owner = tostring(who:getUsername()) end
    end
    local name, run, sprint, fall = "?", "?", "?", "?"
    if type(player.getUsername) == "function" then name = tostring(player:getUsername()) end
    if type(player.isRunning) == "function" then run = Fence.flag(player:isRunning()) end
    if type(player.isSprinting) == "function" then sprint = Fence.flag(player:isSprinting()) end
    if type(player.isBumpFall) == "function" then fall = Fence.flag(player:isBumpFall()) end
    return string.format("uid=%s at=%.1f,%.1f phase=%s path=%s moving=%s remote=%s owner=%s driven=%s"
        .. " player=%s speed=%.2f run=%s sprint=%s fall=%s bump=%s down=%s",
        tostring(data.ProjectALifeUID), body:getX(), body:getY(), tostring(data.ProjectALifeCombatPhase or "idle"),
        Fence.flag(data.ProjectALifePathActive == true), moving, remote, owner, Fence.flag(Fence.drivesBody(body)),
        name, speed, run, sprint, fall, tostring(bump), tostring(data.ProjectALifeInjured or "-"))
end

-- row mp_reaction_cut_no_stagger: PZ 42.23 servers validate client zombie stagger packets; an MP client lets the clip
-- finish (no stagger packet). No changeState: the vanilla hit-reaction state's exit clears HitReaction inside hitreaction (C3)
function Fence.cutNoStagger(shell)
    if type(isClient) ~= "function" or isClient() ~= true then return false end
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("mp_reaction_cut_no_stagger") ~= true then return false end
    local fileIO = ProjectALife.FileIO
    if fileIO == nil or type(fileIO.pzAtLeast) ~= "function" or not fileIO.pzAtLeast(42, 23) then return false end
    Fence.metrics.staggerCutsMp = (Fence.metrics.staggerCutsMp or 0) + 1
    return true
end

Fence.reactionRecovery = setmetatable({}, { __mode = "k" })
function Fence.exitStandingReaction(shell)
    if shell == nil then return false end

    if Fence.physicsReaction(shell) then
        local stateOk, raw = pcall(shell.getActionStateName, shell)
        if stateOk and string.sub(string.lower(tostring(raw or "")), 1, 11) == "hitreaction" then
            if Fence.reactionRecovery[shell] ~= "physics" then
                Fence.reactionRecovery[shell] = "physics"
                Fence.metrics.physicsReactionsLeft = (Fence.metrics.physicsReactionsLeft or 0) + 1
            end
            return false
        end
    end
    return pcall(function()
        local state = string.lower(tostring(shell:getActionStateName() or ""))
        if string.sub(state, 1, 11) == "hitreaction" then
            Fence.reactionRecovery[shell] = true
            if Fence.cutNoStagger(shell) then return end
            shell:setStaggerBack(true)
        elseif state == "staggerback" then
            shell:setStateEventDelayTimer(0)
        elseif state == "bumped" then
            shell:setBumpDone(true)
            shell:setVariable("BumpAnimFinished", true)
        end
    end)
end

function Fence.physicsReaction(shell)
    return type(shell.usePhysicHitReaction) == "function" and shell:usePhysicHitReaction() == true
        and type(shell.canRagdoll) == "function" and shell:canRagdoll() == true
end

function Fence.isRagdollState(state)
    return type(state) == "string" and string.find(state, "ragdoll", 1, true) ~= nil
end

function Fence.ragdollFlag(shell)
    return shell ~= nil and type(shell.isRagdoll) == "function" and shell:isRagdoll() == true
end

function Fence.ragdolling(shell, state)
    return Fence.isRagdollState(state) or Fence.ragdollFlag(shell)
end

function Fence.cutsReaction(actionState, staggerUntilMs, now, foreignBump)
    if type(actionState) ~= "string" then return false end
    local reaction = string.sub(actionState, 1, 11) == "hitreaction"
    local bumped = foreignBump == true and string.sub(actionState, 1, 6) == "bumped"
    if not reaction and not bumped then return false end

    if string.find(actionState, "onfloor", 1, true) ~= nil
            or string.find(actionState, "gettingup", 1, true) ~= nil then return false end
    local mine = tonumber(staggerUntilMs)
    if mine ~= nil and (tonumber(now) or 0) < mine then return false end
    return true
end

function Fence.bumpOrphaned(actionState, bumpType, ownedPreset)
    if actionState ~= "bumped" then return false end
    if ownedPreset ~= nil then return false end
    return tostring(bumpType or "") == ""
end

function Fence.downedHolds(untilMs, now)
    local limit = tonumber(untilMs)
    return limit ~= nil and (tonumber(now) or 0) < limit
end

Fence.finisherSettleMs = 500

Fence.friendForgivesMs = 60000

function Fence.friendForgives(shell, player, now)
    if shell == nil or player == nil or type(instanceof) ~= "function"
            or not instanceof(player, "IsoPlayer") or type(shell.getModData) ~= "function" then
        return false
    end
    local data = shell:getModData()
    local uid = type(data) == "table" and data.ProjectALifeUID or nil
    local registry, relations = ProjectALife.ActorRegistry, ProjectALife.Relations
    if type(uid) ~= "string" or registry == nil or type(registry.read) ~= "function"
            or relations == nil or type(relations.playerStance) ~= "function" then
        return false
    end
    local actor = registry.read(uid)
    if actor == nil then return false end
    now = tonumber(now) or 0
    local previous = tonumber(data.ProjectALifePlayerBlowAtMs) or -math.huge
    data.ProjectALifePlayerBlowAtMs = now
    if relations.playerStance(actor, player) == "friendly" and now - previous > Fence.friendForgivesMs then
        Fence.metrics.blowsForgiven = (Fence.metrics.blowsForgiven or 0) + 1
        return true
    end
    return false
end
function Fence.finishesDowned(grounded, melee, downedUntilMs, now, groundedSinceMs, shove)
    if grounded ~= true then return false end

    if shove == true then return false end

    local since = tonumber(groundedSinceMs)
    if since == nil or (tonumber(now) or 0) - since < Fence.finisherSettleMs then return false end
    if melee == true then return true end
    return Fence.downedHolds(downedUntilMs, now)
end

function Fence.heldDown(shell, now)
    local untilMs
    if shell ~= nil then
        local dataOk, data = pcall(shell.getModData, shell)
        if dataOk and type(data) == "table" then untilMs = data.ProjectALifeDownedUntilMs end
    end
    return Fence.downedHolds(untilMs, now)
end

function Fence.reloadBumpOverdue(since, now, limit)
    if since == nil then return false end
    return (tonumber(now) or 0) - (tonumber(since) or 0) >= (tonumber(limit) or 0)
end

function Fence.turnDirection(fromX, fromY, toX, toY, maxRadians)
    local dot = math.max(-1, math.min(1, fromX * toX + fromY * toY))
    local angle = math.acos(dot)
    if angle <= maxRadians then return toX, toY end
    local cross = fromX * toY - fromY * toX
    local sign = cross < 0 and -1 or 1
    local turn = math.max(0, maxRadians) * sign
    local cosine, sine = math.cos(turn), math.sin(turn)
    return fromX * cosine - fromY * sine,
        fromX * sine + fromY * cosine
end

function Fence.positionOf(shell)
    return shell:getX(), shell:getY()
end

function Fence.snapDirection(shell, dx, dy)
    return shell:setTargetAndCurrentDirection(dx, dy) ~= false
end

function Fence.forwardXY(shell)
    local forward = shell:getForwardDirection()
    return forward:getX(), forward:getY()
end

function Fence.traverseLocked(shell, suppliedState)
    local cached = Fence.perf.aifence == true
    if cached and Fence.perf.travLock ~= true then return false end
    local lab = ProjectALife.Experiments
    if not cached and (lab == nil or type(lab.enabled) ~= "function" or not lab.enabled("combat4_traverse_lock")) then
        return false
    end
    local state = suppliedState
    if type(state) ~= "string" then
        state = type(shell.getActionStateName) == "function" and tostring(shell:getActionStateName() or "") or ""
    end
    local head = string.sub(state, 1, 5)
    if head == "climb" or head == "vault" then return true end
    local trav = ProjectALife.ObstacleTraversal
    return trav ~= nil and type(trav.inClip) == "function" and trav.inClip(shell) == true
end

function Fence.faceAimPoint(shell, aimX, aimY, suppliedNow, suppliedState, source, px, py, pfx, pfy)
    if shell == nil or Fence.traverseLocked(shell, suppliedState) then return false end
    if source == nil and Fence.faceDiverted ~= nil and Fence.faceDiverted(shell, aimX, aimY) then return true end
    local positionOk, x, y
    if px ~= nil and py ~= nil and Fence.perf.aifence == true then
        positionOk, x, y = true, px, py
    else
        positionOk, x, y = pcall(Fence.positionOf, shell)
    end
    aimX, aimY = tonumber(aimX), tonumber(aimY)
    if not positionOk or aimX == nil or aimY == nil then return false end
    local dx, dy = aimX - x, aimY - y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then return false end
    dx, dy = dx / length, dy / length
    local now = tonumber(suppliedNow)
        or (type(getTimestampMs) == "function" and getTimestampMs())
        or math.floor(os.time() * 1000)
    local facing = Fence.aimFacing[shell]
    if type(facing) ~= "table" or now - (tonumber(facing.atMs) or 0) > Fence.aimFacingStaleMs then
        local reuse = Fence.perf.aifence == true and type(facing) == "table"
        local facingOk, fx, fy
        if pfx ~= nil and pfy ~= nil and Fence.perf.aifence == true then
            facingOk, fx, fy = true, pfx, pfy
        else
            facingOk, fx, fy = pcall(Fence.forwardXY, shell)
        end
        if not facingOk then fx, fy = nil, nil end
        local facingLength = math.sqrt((tonumber(fx) or 0) ^ 2
            + (tonumber(fy) or 0) ^ 2)
        if facingLength < 0.001 then
            fx, fy, facingLength = dx, dy, 1
        end
        if reuse then
            facing.x, facing.y, facing.atMs = fx / facingLength, fy / facingLength, now - 33
        else
            facing = { x = fx / facingLength, y = fy / facingLength,
                atMs = now - 33 }
        end
    else
        Fence.faceRebase(shell, facing, now, pfx, pfy)
    end
    local elapsed = math.max(16, math.min(100, now - (tonumber(facing.atMs) or now)))
    dx, dy = Fence.turnDirection(facing.x, facing.y, dx, dy,
        Fence.aimTurnRadiansPerSecond * elapsed / 1000)
    facing.x, facing.y, facing.atMs = dx, dy, now
    Fence.aimFacing[shell] = facing
    Fence.faceNote(shell, source, dx, dy, aimX, aimY, now)
    if shell.setTargetAndCurrentDirection ~= nil then
        local ok, turned = pcall(Fence.snapDirection, shell, dx, dy)
        if ok and turned then return true end
    end
    if type(shell.faceLocationF) ~= "function" then return false end
    local turned, turnError = pcall(shell.faceLocationF, shell, aimX, aimY)
    if turned then return true end
    return false, turnError
end

function Fence.stableStrafe(sx, sy)
    sx, sy = tonumber(sx) or 0, tonumber(sy) or 0
    if math.abs(sx) < 0.1 then sx = 0 end
    if math.abs(sy) < 0.1 then sy = 0 end
    if sy < -0.55 and math.abs(sx) < 0.3 then sx = 0 end
    return sx, sy
end

Fence.nativeCueSources = {
    foley = {
        "ZombieScratch", "ZombieBite", "NeckBite", "ZombieCrawlLungeSwing",
        "ZombieCrawlLungeHit", "ZombieSurprisedPlayer", "ZombieTrip",
        "ZombieClawChainlinkFence", "ZombieClawGarageDoor", "ZombieClawMetal",
        "ZombieClawWood",
    },
    sexes = { "Female", "Male" },
    banks = { { "Voice", 3 }, { "SprinterVoice", 2 }, { "Bite", 3 }, { "SprinterBite", 2 } },
}

function Fence.nativeCueNames(sources)
    sources = sources or Fence.nativeCueSources
    local names = {}
    for _, name in ipairs(sources.foley) do names[#names + 1] = name end
    for _, sex in ipairs(sources.sexes) do
        for _, bank in ipairs(sources.banks) do
            for letter = 1, bank[2] do
                names[#names + 1] = sex .. "Zombie" .. bank[1] .. string.char(64 + letter)
            end
        end
    end
    return names
end
Fence.nativeCues = Fence.nativeCueNames()

local NATIVE_TRAVERSAL_SOUNDS = {
    "ZombieTrip", "ZombieCrawlLungeSwing", "ZombieCrawlLungeHit",
    "ZombieClawChainlinkFence", "ZombieClawGarageDoor",
    "ZombieClawMetal", "ZombieClawWood",
}

local function nowMs()
    local stamp = Fence.callStamp
    if stamp ~= nil then return stamp end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

Fence.silentVoiceBank = "ALifeSilentBank"
Fence.voiceClaimDue = setmetatable({}, { __mode = "k" })
Fence.voiceClaimMs = 1000
Fence.protectTick = setmetatable({}, { __mode = "k" })
Fence.protectEvery = 4

function Fence.claimHeld(shell, force, stamp)
    if Fence.perf.p13 ~= true or stamp == nil or force == true or Fence.hitAudioPending[shell] then return false end
    local due = Fence.voiceClaimDue[shell]
    if due ~= nil and stamp < due and stamp >= due - Fence.voiceClaimMs then return true end
    Fence.voiceClaimDue[shell] = stamp + Fence.voiceClaimMs
    return false
end

function Fence.protectDue(shell)
    if Fence.perf.p13 ~= true then return true end
    local camp = ProjectALife.Campfires
    if type(camp.protected) == "table" and camp.protected[shell] ~= nil then return true end
    local count = Fence.protectTick[shell]
    if count ~= nil and count + 1 < Fence.protectEvery then
        Fence.protectTick[shell] = count + 1
        return false
    end
    Fence.protectTick[shell] = 0
    return true
end

function Fence.claimVoiceBank(shell)
    if shell == nil or type(shell.getDescriptor) ~= "function" then return false end
    local ok, descriptor = pcall(shell.getDescriptor, shell)
    if not ok or descriptor == nil then return false end
    if type(descriptor.getVoicePrefix) == "function" then
        local readOk, current = pcall(descriptor.getVoicePrefix, descriptor)
        if readOk and current == Fence.silentVoiceBank then return false end
    end
    if type(descriptor.setVoicePrefix) ~= "function" then return false end
    return pcall(descriptor.setVoicePrefix, descriptor, Fence.silentVoiceBank) == true
end

local function silenceNativeVoice(shell, force, stamp)
    if shell == nil then return end
    local sweep
    if Fence.claimHeld(shell, force, stamp) then
        sweep = false
    else
        sweep = Fence.claimVoiceBank(shell) or force == true
    end
    if Fence.hitAudioPending[shell] then
        Fence.hitAudioPending[shell] = nil
        sweep = true
    end
    local now = stamp or nowMs()
    if not sweep and now < (Fence.nextVoiceSweepAtMs[shell] or 0) then return end
    Fence.nextVoiceSweepAtMs[shell] = now + Fence.voiceSweepIntervalMs
    Fence.voicedShells[shell] = true
    pcall(function() shell:setCanShout(false) end)
    pcall(function()
        local emitter = shell:getEmitter()
        if emitter == nil then return end
        local cues = Fence.nativeCues
        for index = 1, #cues do emitter:stopSoundByName(cues[index]) end
    end)
end

local function silenceTraversalAudio(shell, force, stamp)
    if shell == nil then return end
    local now = stamp or nowMs()
    if not force and now < (Fence.nextTraversalAudioSweepAtMs[shell] or 0) then return end
    Fence.nextTraversalAudioSweepAtMs[shell] = now
        + Fence.traversalAudioSweepIntervalMs
    pcall(function()
        local emitter = shell:getEmitter()
        if emitter == nil then return end
        for _, name in ipairs(NATIVE_TRAVERSAL_SOUNDS) do
            emitter:stopSoundByName(name)
        end
    end)
end

Fence.combatSpeed = {
    ["1hand"] = 1.18,
    ["2hand"] = 1.02,
    spear = 1.06,
    default = 1.12,
}

function Fence.combatSpeedFor(grip, carry)
    local speeds = Fence.combatSpeed
    local speed = speeds[grip] or speeds[carry] or speeds.default
    return math.max(0.6, math.min(2, tonumber(speed) or 1))
end

local function markOwned(shell)
    pcall(function()
        local data = shell:getModData()
        data.ProjectALifeOwned = true
        data.ProjectALifeActor = true
    end)
    if ProjectALife.BodyKind ~= nil then ProjectALife.BodyKind.forget(shell) end
    local ok = pcall(function()
        shell:SetVariable("ALifeActor", "true")
    end)
    if not ok then
        pcall(function()
            shell:setVariable("ALifeActor", "true")
        end)
    end
end

local function isMarkedOwned(shell)
    if type(shell.hasModData) == "function" and shell:hasModData() == false then return false end
    local ok, data = pcall(shell.getModData, shell)
    return ok and data ~= nil
        and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
end

function Fence.marksOwned(data)
    return data ~= nil and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
end

Fence.stuckLimits = { turnalerted = 300 }

Fence.stuckSinceMs = setmetatable({}, { __mode = "k" })

Fence.lastPosition = setmetatable({}, { __mode = "k" })
Fence.voiceBurstUntilMs = setmetatable({}, { __mode = "k" })
Fence.proneSinceMs = setmetatable({}, { __mode = "k" })

Fence.observeSkip = setmetatable({}, { __mode = "k" })
Fence.observeEvery = 30

Fence.proneFirstMs = setmetatable({}, { __mode = "k" })
Fence.proneMaxMs = 4000

Fence.downedHardCapMs = 16000

Fence.fallShield = setmetatable({}, { __mode = "k" })
Fence.fallShieldMaxMs = 4000
Fence.hitWindowUntilMs = setmetatable({}, { __mode = "k" })
Fence.nextStaggerAtMs = setmetatable({}, { __mode = "k" })

Fence.nativeStatePolicy = {
    lunge = "leave",
    turnalerted = "leave",
    ["face-target"] = "leave",
    attack = "leave",
    attackvehicle = "leave",
    eatbody = "leave",
    thump = "leave",
}

function Fence.untarget(shell)
    if shell == nil or type(shell.setTarget) ~= "function" then return false end
    if ZombieIdleState ~= nil and type(ZombieIdleState.instance) == "function"
            and type(shell.changeState) == "function" and type(shell.getActionStateName) == "function" then
        local read, state = pcall(shell.getActionStateName, shell)
        if read and string.sub(string.lower(tostring(state or "")), 1, 5) == "lunge" then
            pcall(shell.changeState, shell, ZombieIdleState.instance())
        end
    end
    return pcall(shell.setTarget, shell, nil)
end

function Fence.leaveNativeState(shell, state)
    if Fence.nativeStatePolicy[state] ~= "leave" or ZombieIdleState == nil then return false end
    local left = pcall(function()
        shell:changeState(ZombieIdleState.instance())
        shell:setTarget(nil)
        shell:clearAggroList()
    end)
    if not left then return false end
    Fence.metrics.nativeStateExits = (Fence.metrics.nativeStateExits or 0) + 1
    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and blackBox.enabled == true and type(blackBox.note) == "function" then
        pcall(blackBox.note, shell, "native_state_exit", state)
    end
    return true
end

local GROUND_STATE_PREFIXES = {
    "onground", "falldown", "getdown", "getup", "knockeddown",
    "staggerback-knockeddown", "hitreaction-onfloor", "hitreaction-gettingup",
    "vehiclecollision-falldown", "vehiclecollision-onground",
    "sitonground", "fakedead",
}

local function isGroundStateName(state)
    if state == nil or state == "" then return false end
    local known = Fence.groundMemo[state]
    if known ~= nil then return known end
    local grounded = false
    for index = 1, #GROUND_STATE_PREFIXES do
        local prefix = GROUND_STATE_PREFIXES[index]
        if string.sub(state, 1, #prefix) == prefix then grounded = true; break end
    end
    if Fence.groundMemoSize >= (Fence.memoLimit or 256) then
        Fence.groundMemo, Fence.groundMemoSize = {}, 0
    end
    Fence.groundMemo[state] = grounded
    Fence.groundMemoSize = Fence.groundMemoSize + 1
    return grounded
end

local function actionState(shell)

    if shell == nil or shell.getActionStateName == nil then return "" end
    if Fence.stateShell == shell then return Fence.stateName end
    local ok, state = pcall(shell.getActionStateName, shell)
    if not ok then return "" end
    if state ~= nil then
        local known = Fence.lowerMemo[state]
        if known ~= nil then
            if Fence.stateWindow == shell then Fence.stateShell, Fence.stateName = shell, known end
            return known
        end
    end
    local lowered = string.lower(tostring(state or ""))
    if state ~= nil then
        if Fence.lowerMemoSize >= (Fence.memoLimit or 256) then
            Fence.lowerMemo, Fence.lowerMemoSize = {}, 0
        end
        Fence.lowerMemo[state] = lowered
        Fence.lowerMemoSize = Fence.lowerMemoSize + 1
    end
    if Fence.stateWindow == shell then Fence.stateShell, Fence.stateName = shell, lowered end
    return lowered
end

function Fence.groundFlags(shell)
    return shell:isProne() == true or shell:isOnFloor() == true
        or shell:isKnockedDown() == true or shell:isCrawling() == true
        or shell:isBumpFall() == true
        or shell:getVariableBoolean("bOnFloor") == true
        or Fence.ragdollFlag(shell)
end

local function isGrounded(shell, suppliedState)
    local state = suppliedState or actionState(shell)
    if isGroundStateName(state) then return true end
    if Fence.isRagdollState(state) then return true end
    if Fence.groundShell == shell and Fence.groundCached ~= nil then return Fence.groundCached end
    local ok, grounded = pcall(Fence.groundFlags, shell)
    local flags = ok and grounded == true
    if ok and not flags then Fence.standingRead = true end
    if Fence.groundShell == shell then Fence.groundCached = flags end
    return flags
end

function Fence.grounded(shell)
    if shell == nil then return false end
    local state = actionState(shell)
    if string.sub(state, 1, 11) == "sitonground" then return false end
    if type(shell.getBumpType) == "function" and string.sub(tostring(shell:getBumpType() or ""), 1, 8) == "ALifeSit" then
        return false
    end
    return isGrounded(shell, state) == true
end

function Fence.airborneRagdoll(shell, state)
    return not isGroundStateName(state) and Fence.ragdolling(shell, state)
end

local function releaseGroundPath(shell)
    pcall(function()
        local behavior = shell:getPathFindBehavior2()
        if behavior ~= nil then
            behavior:cancel()
            pcall(function() behavior:reset() end)
        end
        pcall(function() shell:setPath2(nil) end)
        pcall(function() shell:setMoving(false) end)
        pcall(function() shell:setVariable("bMoving", false) end)
        pcall(function() shell:setVariable("bPathfind", false) end)
        shell:setTarget(nil)
        shell:clearAggroList()
        local data = shell:getModData()
        if type(data) == "table" then data.ProjectALifePathActive = nil end
    end)
end

Fence.releaseGroundPath = releaseGroundPath

local function beginGetUp(shell, suppliedNow)
    local state = actionState(shell)

    if string.sub(state, 1, 5) == "getup"
            or string.sub(state, 1, 11) == "hitreaction" then return end
    local now = tonumber(suppliedNow) or nowMs()
    ProjectALife.ShoveResist.noteGetUp(shell, now)
    releaseGroundPath(shell)
    pcall(function()
        shell:setUseless(true)
        shell:setHitReaction("")
        pcall(function() shell:setStaggerBack(false) end)
        shell:setBumpFall(false)
        pcall(function() shell:setBumpStaggered(false) end)
        shell:setBumpDone(true)
        shell:setBumpType("")
        shell:setBumpFallType("")

        pcall(function() shell:setCrawler(false) end)
        pcall(function() shell:setBecomeCrawler(false) end)
        pcall(function() shell:setCanWalk(true) end)
        pcall(function() shell:setFakeDead(false) end)
        pcall(function() shell:setForceFakeDead(false) end)

        shell:setReanimateTimer(0)
    end)
    pcall(function()
        local data = shell:getModData()
        if type(data) == "table" then
            data.ProjectALifeGroundRecoveryUntilMs = now + Fence.groundGetUpMs
            data.ProjectALifeStaggerUntilMs = now + Fence.groundGetUpMs
        end
    end)

end

function Fence.authoritative()
    if Fence.callShell ~= nil then return Fence.callSide().authoritative end
    if type(isServer) == "function" and isServer() then return true end
    if type(isClient) == "function" and isClient() then return false end

    return true
end

local function spectatorSide()
    if Fence.callShell ~= nil then return Fence.callSide().spectator end
    return type(isClient) == "function" and isClient()
        and (type(isServer) ~= "function" or not isServer())
end

function Fence.raise(shell)
    shell:setUseless(true)
    shell:setNoTeeth(true)
    if type(shell.isCanCrawlUnderVehicle) == "function" and shell:isCanCrawlUnderVehicle() then
        shell:setCanCrawlUnderVehicle(false)
    end
end

function Fence.writeAttackerFence(shell, suppliedNow, suppliedData)
        local data = suppliedData
        if data == nil then data = shell:getModData() end
        local openUntil = type(data) == "table" and tonumber(data.ProjectALifeBiteUntilMs) or nil
        if openUntil ~= nil and (suppliedNow or nowMs()) < openUntil then return end
        shell:setZombiesDontAttack(true)
end

function Fence.refuseNativeAttackers(shell, suppliedNow, suppliedData, beat)
    if Fence.perf.aifence == true and type(suppliedData) == "table" and suppliedNow ~= nil then
        local openUntil = tonumber(suppliedData.ProjectALifeBiteUntilMs)
        local open = openUntil ~= nil and suppliedNow < openUntil
        local was = Fence.biteOpen[shell] == true
        Fence.biteOpen[shell] = open or nil
        if open or (beat ~= true and not was) then return end
        pcall(shell.setZombiesDontAttack, shell, true)
        return
    end
    pcall(Fence.writeAttackerFence, shell, suppliedNow, suppliedData)
end

Fence.fenced = setmetatable({}, { __mode = "k" })
Fence.restoredBodies = {}

function Fence.clearReleasedPose(shell)
    local animations = ProjectALife.Animations
    if animations ~= nil then
        animations.combatHold[shell] = nil
        animations.readyCarry[shell] = nil
        animations.clear(shell)
    end
end

function Fence.lower(shell, reason)
    if shell == nil or Fence.fenced[shell] == nil then return false end
    if Fence.owned[shell] == true then return false end
    Fence.fenced[shell] = nil
    pcall(Fence.clearReleasedPose, shell)
    pcall(shell.setUseless, shell, false)
    pcall(shell.setNoTeeth, shell, false)
    pcall(shell.setZombiesDontAttack, shell, false)
    if type(shell.initCanCrawlUnderVehicle) == "function" then pcall(shell.initCanCrawlUnderVehicle, shell) end
    Fence.metrics.restored = (Fence.metrics.restored or 0) + 1
    local key = tostring(reason or "unspecified")
    Fence.restoredBodies[key] = (Fence.restoredBodies[key] or 0) + 1
    return true
end

function Fence.onFoliage(shell)
    local square = shell:getSquare()
    local foliage = ProjectALife.Foliage
    return square ~= nil and foliage ~= nil and foliage.on(square) == true
end

function Fence.pushingThroughFoliage(shell, stamp)
    local now = stamp or nowMs()
    if now < (Fence.nextTerrainSweepAtMs[shell] or 0) then
        return Fence.terrainSlow[shell] == true
    end
    Fence.nextTerrainSweepAtMs[shell] = now + Fence.terrainSweepIntervalMs
    local slowOk, slow = pcall(Fence.onFoliage, shell)
    if not slowOk then slow = false end
    Fence.terrainSlow[shell] = slow
    return slow
end

function Fence.strideRhythm(data)
    local rhythm = tonumber(data.ProjectALifeGaitJitter)
    if rhythm ~= nil then return rhythm end
    local id = tostring(data.ProjectALifeUID or "")
    local seed = 0
    for index = 1, #id do
        seed = (seed * 31 + string.byte(id, index)) % 997
    end
    rhythm = 0.94 + (seed % 13) / 100
    data.ProjectALifeGaitJitter = rhythm
    return rhythm
end

Fence.humanWalkType = "ALifeHuman"

Fence.juggernautPace = Fence.juggernautPace or 0.8
if Fence.juggernautWalkOnly == nil then Fence.juggernautWalkOnly = true end
Fence.juggernautToughness = Fence.juggernautToughness or 25

function Fence.gaitTuning()
    if Fence.callShell ~= nil then return Fence.callGait() end
    local behavior = ProjectALife.BehaviorSettings
    local gait = type(behavior) == "table" and type(behavior.gait) == "table" and behavior.gait or {}
    local health = ProjectALife.Health
    local dressed = health ~= nil and type(health.settings) == "table"
        and tonumber(health.settings.healToFraction) or nil
    return tonumber(gait.thicketSpeed) or 0.75, dressed or 0.65, tonumber(gait.limpTempo) or 0.66
end

function Fence.gaitTempo(shell, suppliedData)
    local _, woundedBelow, limp = Fence.gaitTuning()
    local okHurt, hurt = pcall(Fence.woundedUnder, shell, woundedBelow)
    hurt = okHurt and hurt == true
    local walkSpeed = hurt and 0.78 or 1.02
    local data = suppliedData
    if data == nil then data = shell ~= nil and shell.getModData ~= nil and shell:getModData() or nil end
    if type(data) == "table" then
        walkSpeed = walkSpeed * Fence.strideRhythm(data)
        if data.ProjectALifeSweepSlow == true then
            walkSpeed = walkSpeed * (tonumber(data.ProjectALifeSweepTempo) or 0.72)
        end
        local chill = tonumber(data.ProjectALifeColdPace)
        if chill ~= nil then walkSpeed = walkSpeed * chill end
        if data.ProjectALifeWoundLeg == true then
            walkSpeed = walkSpeed * limp
        elseif data.ProjectALifeSneakActive == true then
            walkSpeed = walkSpeed * 0.85
        end
    end
    local run, sprint = hurt and 0.60 or 0.78, hurt and 0.66 or 0.84
    local boost = type(data) == "table" and tonumber(data.ProjectALifeChaseTempo) or nil
    if boost ~= nil and boost > 1 then run, sprint = run * boost, sprint * boost end
    if type(data) == "table" and data.ProjectALifeJuggernaut == true and Fence.juggernautPace ~= nil then
        local pace = tonumber(Fence.juggernautPace) or 1
        walkSpeed, run, sprint = walkSpeed * pace, run * pace, sprint * pace
    end
    return walkSpeed, run, sprint
end

function Fence.heavyWalk(data)
    if Fence.juggernautWalkOnly ~= true or type(data) ~= "table" or data.ProjectALifeJuggernaut ~= true then return false end
    local lab = ProjectALife.Experiments
    if lab == nil or not lab.enabled("juggfix_walk") then return false end
    data.ProjectALifePace = "walk"
    data.ProjectALifeSprintUntilMs, data.ProjectALifeAwayRunUntilMs = nil, nil
    return true
end

function Fence.bodyToughness(data)
    if type(data) ~= "table" or data.ProjectALifeJuggernaut ~= true then return 1 end
    local lab = ProjectALife.Experiments
    if lab == nil or not lab.enabled("juggfix_toughness") then return 1 end
    return math.max(1, tonumber(Fence.juggernautToughness) or 1)
end

function Fence.woundedUnder(shell, woundedBelow)
    local ceiling = ProjectALife.ShellSimulation.maximumFor(shell)
    return shell:getHealth() < woundedBelow * ceiling
end

Fence.gaitWritten = setmetatable({}, { __mode = "k" })

function Fence.writeGaitTempo(shell, walk, run, sprint)
    shell:SetVariable("ALifeWalkSpeed", tostring(walk))
    shell:SetVariable("ALifeRunSpeed", tostring(run))
    shell:SetVariable("ALifeSprintSpeed", tostring(sprint))
end

function Fence.writeGaitFields(shell, speedMod)
    shell:setSpeedMod(speedMod)
    shell:setWalkType(Fence.humanWalkType)
end

Fence.rustleSound = "Bushes"
Fence.rustleGapMs = 5000
Fence.rustleAt = setmetatable({}, { __mode = "k" })

function Fence.holdHumanGait(shell, slow, stamp, suppliedData, beat)
    local thicket = Fence.gaitTuning()

    local skipTempo = false
    if Fence.perf.aifence == true and beat == false and stamp ~= nil then
        local held = Fence.gaitWritten[shell]
        skipTempo = held ~= nil and stamp >= held.atMs and stamp < held.untilMs
    end
    if not skipTempo and Fence.perf.thin == true and stamp ~= nil then
        local kept = Fence.gaitWritten[shell]
        skipTempo = kept ~= nil and stamp >= kept.atMs and stamp - kept.atMs < Fence.thinGaitMs
    end
    local okTempo, walk, run, sprint = false, nil, nil, nil
    if not skipTempo then okTempo, walk, run, sprint = pcall(Fence.gaitTempo, shell, suppliedData) end
    if okTempo then
        local now = stamp or nowMs()
        local last = Fence.gaitWritten[shell]
        if last == nil or last.walk ~= walk or last.run ~= run or last.sprint ~= sprint
                or now >= last.untilMs or now < last.atMs then
            if pcall(Fence.writeGaitTempo, shell, walk, run, sprint) then
                if last == nil then
                    last = {}
                    Fence.gaitWritten[shell] = last
                end
                last.walk, last.run, last.sprint = walk, run, sprint
                last.atMs, last.untilMs = now, now + Fence.paceRefreshIntervalMs
            end
        end
    end
    if Fence.perf.aifence == true and stamp ~= nil then
        Fence.holdGaitFields(shell, slow and thicket or 1, stamp, beat)
    else
        pcall(Fence.writeGaitFields, shell, slow and thicket or 1)
    end
    if slow and type(ZombRand) == "function" and ZombRand(90) == 0
            and shell ~= nil and shell.playSound ~= nil then
        local now = stamp or nowMs()
        local last = Fence.rustleAt[shell]
        if last == nil or now < last or now - last >= Fence.rustleGapMs then
            Fence.rustleAt[shell] = now
            ProjectALife.SoundVolume.playSource("ambient", shell, Fence.rustleSound, true)
        end
    end
end

function Fence.authorityFor(shell)
    if Fence.callShell == shell and shell ~= nil then return Fence.callAuthority(shell) end
    local executor = ProjectALife.Executor
    if executor ~= nil and type(executor.authorityFor) == "function" then
        local answer = executor.authorityFor(shell)
        if answer ~= nil then return answer == true end
    end
    return Fence.authoritative()
end

function Fence.clearCorpsePose(shell)
    local wrote = nil
    if shell:isFakeDead() == true then
        shell:setFakeDead(false)
        shell:setForceFakeDead(false)
        shell:setOnFloor(true)
        wrote = true
    end
    local reaction = tostring(shell:getHitReaction() or "")
    if reaction ~= "" and string.find(reaction, "Death", 1, true)
            and string.sub(actionState(shell), 1, 11) ~= "hitreaction" then
        shell:setHitReaction("")
    end
    return wrote
end

function Fence.clearFeedingTargets(shell, suppliedData, knownAlive)
    if shell == nil then return false end
    local readData = suppliedData == nil and shell.getModData or nil
    local readDead = knownAlive ~= true and shell.isDead or nil
    if suppliedData == nil and type(readData) ~= "function" then return false end
    if knownAlive ~= true and type(readDead) ~= "function" then return false end
    local dataOk, data = true, suppliedData
    if data == nil then dataOk, data = pcall(readData, shell) end
    if not dataOk or type(data) ~= "table" or data.ProjectALifeCorpseOf ~= nil or not Fence.marksOwned(data) then return false end
    if knownAlive ~= true then
        local deadOk, dead = pcall(readDead, shell)
        if not deadOk or dead == true then return false end
    end
    local readGrapple = shell.isReanimatedForGrappleOnly
    if type(readGrapple) == "function" then
        local grappleOk, grapple = pcall(readGrapple, shell)
        if not grappleOk or grapple == true then return false end
    end
    local readTarget, putTarget = shell.getTarget, shell.setTarget
    if type(readTarget) == "function" and type(putTarget) == "function" then
        local targetOk, target = pcall(readTarget, shell)
        if targetOk and target ~= nil then
            local corpse = false
            if type(instanceof) == "function" then
                local kindOk, isCorpse = pcall(instanceof, target, "IsoDeadBody")
                corpse = kindOk and isCorpse == true
            end
            if not corpse and type(target.isDead) == "function" then
                local targetDeadOk, targetDead = pcall(target.isDead, target)
                corpse = targetDeadOk and targetDead == true
            end
            if corpse then pcall(putTarget, shell, nil) end
        end
    end
    local eatTarget = shell.setEatBodyTarget
    if type(eatTarget) == "function" then pcall(eatTarget, shell, nil, false) end
    local eatBody = shell.setBodyToEat
    if type(eatBody) == "function" then pcall(eatBody, shell, nil) end
    local eatAnimation = shell.setForceEatingAnimation
    if type(eatAnimation) == "function" then pcall(eatAnimation, shell, false) end
    return true
end

function Fence.clearNativeTargets(shell, leftNative, liveActionState, suppliedData, knownAlive, beat)
    if Fence.perf.fastpath == true and type(liveActionState) == "string" then
        return Fence.clearTargetsLean(shell, leftNative, liveActionState, suppliedData, knownAlive, beat)
    end
    local lunging = string.sub(tostring(liveActionState or ""), 1, 5) == "lunge"
    if not leftNative and not lunging and type(shell.setTarget) == "function" then shell:setTarget(nil) end
    if beat == false and not leftNative and not lunging
            and string.sub(tostring(liveActionState or ""), 1, 3) ~= "eat" then return end
    Fence.clearFeedingTargets(shell, suppliedData, knownAlive)
end

function Fence.expireStagger(shell, stamp, suppliedData)
    local data = suppliedData
    if data == nil then data = shell:getModData() end
    if type(data) ~= "table" then return end
    local untilMs = tonumber(data.ProjectALifeStaggerUntilMs)
    if untilMs == nil then return end
    local animations = ProjectALife.Animations
    local reacting = animations ~= nil and animations.current ~= nil
        and (animations.current[shell] == "hit_react"
            or (type(animations.isReaction) == "function" and animations.isReaction(animations.current[shell])))
    if (stamp or nowMs()) >= untilMs then
        data.ProjectALifeStaggerUntilMs = nil
        if reacting and type(animations.clear) == "function" then
            animations.clear(shell)
            return true
        end
    elseif animations ~= nil and animations.current ~= nil and not reacting then
        data.ProjectALifeStaggerUntilMs = nil
    end
end

function Fence.restampStages(shell, current, paceNow, frameState, paceOk, from)
    local blackBox = ProjectALife.BlackBox
    Fence.stageAt = from - 1
    Fence.healSkip = Fence.perf.heal2 == true and math.floor((tonumber(paceNow) or 0) / 100) % 2 == 0
    if from <= 1 then
        Fence.stageAt = 1
        local healthSystem = ProjectALife.Health
        if Fence.authorityFor(shell) and healthSystem ~= nil then healthSystem.tick(shell, current, paceNow) end
    end
    if from <= 2 then
        Fence.stageAt = 2
        local injurySystem = ProjectALife.Injury
        if injurySystem ~= nil and Fence.authorityFor(shell) then injurySystem.beat(shell, current, paceNow) end
    end
    if from <= 3 and not Fence.healSkip then
        Fence.stageAt = 3
        Fence.staleCombatBeat(shell, current, paceNow)
    end
    if from <= 4 and not Fence.healSkip then
        Fence.stageAt = 4
        if current.ProjectALifePathActive == true
                and not (type(isServer) == "function" and isServer()) then
            Fence.clearArrivedPath(shell, current)
        end
    end
    if from <= 5 then
        Fence.stageAt = 5
        local gunner = ProjectALife.ModuleGunner
        if Fence.authorityFor(shell) and gunner ~= nil then gunner.tick(shell, current, paceNow) end
    end
    if from <= 6 then
        Fence.stageAt = 6
        local roomSweep = ProjectALife.RoomSweep
        if Fence.authorityFor(shell) and roomSweep ~= nil then roomSweep.tick(shell, current, paceNow) end
    end
    if from <= 7 and not Fence.healSkip then
        Fence.stageAt = 7
        if blackBox ~= nil and type(blackBox.recoverPath) == "function" then
            blackBox.recoverPath(shell, current, paceNow)
        end
    end
    if from <= 8 then
        Fence.stageAt = 8
        if blackBox ~= nil and blackBox.enabled then blackBox.tick(shell, current, paceNow) end
        local rubber = Fence.rubber
        if rubber ~= nil then rubber.beat(shell, current, paceNow, frameState) end
    end
    if from <= 9 then
        Fence.stageAt = 9
        Fence.enforceDeath(shell)
    end
    if from <= 10 and not Fence.healSkip then
        Fence.stageAt = 10
        Fence.staggerSelfHeal(shell, current, paceNow, frameState)
    end
    if from <= 11 then
        Fence.stageAt = 11
        Fence.fallShieldBeat(shell, paceNow, frameState)
    end
    if from <= 12 and not Fence.healSkip then
        Fence.stageAt = 12
        Fence.dropAimFlag(shell)
    end
    if from <= 13 and not Fence.healSkip then
        Fence.stageAt = 13
        Fence.playerArrival(shell, current, paceNow, frameState)
        Fence.seatRing(shell, current, paceNow, frameState)
    end
    if from <= 14 and not Fence.healSkip then
        Fence.stageAt = 14
        Fence.crowdArrival(shell, current, paceNow, frameState)
    end
    if from <= 15 then
        Fence.stageAt = 15
        local talkHold = ProjectALife.TalkHold
        if not (talkHold ~= nil and paceOk and talkHold.active(current, paceNow)) then
            Fence.crowdNudge(shell, current, paceNow, paceOk, frameState)
        end
    end
    if from <= 16 and not Fence.healSkip then
        Fence.stageAt = 16
        Fence.climbSelfHeal(shell, current, paceNow, blackBox, frameState)
    end
    if from <= 17 then
        Fence.stageAt = 17
        local leader = ProjectALife.ModuleLeader
        if Fence.authorityFor(shell) and leader ~= nil and current.ProjectALifeConduct == "leader" then
            leader.tick(shell, current, paceNow)
        end
    end
end

Fence.beatAtMs = setmetatable({}, { __mode = "k" })
Fence.biteOpen = setmetatable({}, { __mode = "k" })
Fence.gaitFieldMemo = setmetatable({}, { __mode = "k" })
Fence.strafeXY = setmetatable({}, { __mode = "k" })

function Fence.beatFor(shell, stamp, state)
    if Fence.perf.aifence ~= true or stamp == nil then return true end
    local due = Fence.beatAtMs[shell]
    if due == nil or stamp >= due or stamp < due - Fence.paceRefreshIntervalMs then
        Fence.beatAtMs[shell] = stamp + Fence.paceRefreshIntervalMs
        return true
    end
    if stamp < (Fence.hitWindowUntilMs[shell] or 0) or state == "eatbody" then return true end
    return false
end

function Fence.holdGaitFields(shell, value, stamp, beat)
    local memo = Fence.gaitFieldMemo[shell]
    if memo ~= nil and beat ~= true and memo.mod == value and stamp >= memo.atMs then return end
    if pcall(Fence.writeGaitFields, shell, value) then
        if memo == nil then
            memo = {}
            Fence.gaitFieldMemo[shell] = memo
        end
        memo.mod, memo.atMs = value, stamp
    end
end

function Fence.strafeAxes(shell, sx, sy, stamp)
    local now = stamp or nowMs()
    local last = Fence.strafeXY[shell]
    if last == nil then
        last = {}
        Fence.strafeXY[shell] = last
    elseif last.sx == sx and last.sy == sy and now >= last.atMs and now < last.untilMs then
        return
    end
    shell:SetVariable("ALifeStrafeX", tostring(sx))
    shell:SetVariable("ALifeStrafeY", tostring(sy))
    last.sx, last.sy = sx, sy
    last.atMs, last.untilMs = now, now + Fence.paceRefreshIntervalMs
end

function Fence.authorityMemo(shell, known)
    if type(known) == "boolean" then return known end
    return Fence.authorityFor(shell)
end

function Fence.relaxDue(combat, shell)
    local aim = combat.aimState
    return type(aim) ~= "table" or aim[shell] ~= nil
end

function Fence.poseDue(governor, marks)
    local nextAt = tonumber(marks.ProjectALifePoseCheckAtMs)
    if nextAt == nil or marks.ProjectALifePoseSinceMs ~= nil then return true end
    local settings = governor.settings
    if type(settings) ~= "table" or type(governor.now) ~= "function" then return true end
    local now = governor.now()
    return not (now < nextAt and now >= nextAt - (tonumber(settings.checkMs) or 0))
end

function Fence.faceAngle(row)
    if row.a ~= nil then return row.a end
    local dx, dy = tonumber(row.dx), tonumber(row.dy)
    if dx == nil or dy == nil then return 0 end
    local angle = math.deg(math.acos(math.max(-1, math.min(1, dx))))
    if dy < 0 then angle = -angle end
    return angle
end

function Fence.jitterOn()
    if Fence.perf.aifence == true then return Fence.perf.jitter == true end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("aimjitter_fix") == true
end

Fence.kindMemo, Fence.kindMemoSize = {}, 0

function Fence.prefixKind(text)
    local known = Fence.kindMemo[text]
    if known ~= nil then return known end
    local kind = false
    if string.sub(text, 1, 11) == "hitreaction" then
        kind = "hit"
    elseif string.sub(text, 1, 6) == "bumped" then
        kind = "bumped"
    elseif string.sub(text, 1, 5) == "ALife" then
        kind = "alife"
    end
    if Fence.kindMemoSize >= (Fence.memoLimit or 256) then
        Fence.kindMemo, Fence.kindMemoSize = {}, 0
    end
    Fence.kindMemo[text] = kind
    Fence.kindMemoSize = Fence.kindMemoSize + 1
    return kind
end

function Fence.apply(shell, suppliedData)
    if shell == nil then return false, "shell_required" end
    local deadOk, dead = pcall(shell.isDead, shell)
    if deadOk and dead == true then

        pcall(Fence.enforceDeath, shell)
        Fence.strafeForget(shell)
        return true
    end

    if Fence.roomSweptAt[shell] ~= Fence.roomFrame and shell.getCurrentSquare ~= nil then
        Fence.repairRoom(shell:getCurrentSquare())
    end
    if shell ~= nil and ProjectALife.Campfires ~= nil
            and type(ProjectALife.Campfires.protect) == "function" and Fence.protectDue(shell) then
        ProjectALife.Campfires.protect(shell)
    end

    if (ProjectALife.Executor and ProjectALife.Executor.serverDelegates())
            or (spectatorSide() and not (ProjectALife.ShellSimulation
                and ProjectALife.ShellSimulation.isOwner(shell))) then
        Fence.applyCosmetic(shell)
        return true
    end

    local stamp, early, fast = nil, nil, Fence.perf.apply == true
    if fast then
        stamp = nowMs()
        early = suppliedData
        if early == nil then
            local earlyOk, got = pcall(shell.getModData, shell)
            if earlyOk then early = got end
        end
        Fence.groundShell, Fence.groundCached = shell, nil
    end

    local recoveryState = actionState(shell)
    if Fence.stateWindow ~= nil then Fence.stateWindow, Fence.stateShell = nil, nil end
    if Fence.reactionRecovery[shell] then
        if recoveryState == "staggerback" and not isGrounded(shell, recoveryState) then
            Fence.exitStandingReaction(shell)
            Fence.groundCached = nil
        elseif (Fence.perf.stateMemo == true and Fence.prefixKind(recoveryState) ~= "hit")
                or (Fence.perf.stateMemo ~= true and string.sub(recoveryState, 1, 11) ~= "hitreaction") then
            Fence.reactionRecovery[shell] = nil
        end
    end

    local beat = Fence.beatFor(shell, stamp, recoveryState)
    if beat == false and Fence.perf.light == true and Fence.lightStep(shell, early, recoveryState, stamp) then return true end
    local flagsOk, flagsError = true, nil
    if beat then flagsOk, flagsError = pcall(Fence.raise, shell) end
    Fence.refuseNativeAttackers(shell, stamp, early, beat)
    Fence.holdHumanGait(shell, Fence.pushingThroughFoliage(shell, stamp), stamp, early, beat)

    Fence.standingRead = nil
    if not isGrounded(shell, recoveryState) then
        if Fence.standingRead ~= true or Fence.perf.writes ~= true then pcall(shell.setBumpFall, shell, false) end
    end

    local corpseOk, corpseWrote = true, nil
    if beat or Fence.perf.p13 ~= true then corpseOk, corpseWrote = pcall(Fence.clearCorpsePose, shell) end
    if corpseWrote ~= nil or not corpseOk then Fence.groundCached = nil end

    local liveActionState = recoveryState

    local leftNative = Fence.leaveNativeState(shell, liveActionState)
    if Fence.nativeStatePolicy[liveActionState] == "leave" then Fence.groundCached = nil end
    if leftNative then Fence.strafeForget(shell) end

    local frameState = liveActionState
    if leftNative then frameState = actionState(shell) end
    local cleanupOk, cleanupError = pcall(Fence.clearNativeTargets, shell, leftNative, liveActionState, early,
        fast and deadOk and dead ~= true or nil, beat)

    local staggerOk, staggerCleared = pcall(Fence.expireStagger, shell, stamp, early)
    if staggerCleared ~= nil or not staggerOk then Fence.groundCached = nil end

    local frameNow = stamp or nowMs()
    local paceOk, current
    if early ~= nil then paceOk, current = true, early else paceOk, current = pcall(shell.getModData, shell) end
    if frameNow < (Fence.hitWindowUntilMs[shell] or 0) then

        if Fence.hitAudioPending[shell] == true then
            silenceNativeVoice(shell, true, stamp)
            Fence.hitAudioPending[shell] = nil
        end
        pcall(Fence.clearHitResidue, shell, liveActionState, frameState)
        Fence.groundCached = nil
        Fence.strafeForget(shell)
    end

    local stateKind = nil
    if Fence.perf.stateMemo == true then stateKind = Fence.prefixKind(liveActionState) end
    local reactionish
    if stateKind ~= nil then
        reactionish = not fast or stateKind == "hit" or stateKind == "bumped"
    else
        reactionish = not fast or string.sub(liveActionState, 1, 11) == "hitreaction"
            or string.sub(liveActionState, 1, 6) == "bumped"
    end
    if reactionish and not isGrounded(shell, frameState) and ZombieIdleState ~= nil then
        local staggerUntilMs
        if paceOk and type(current) == "table" then staggerUntilMs = current.ProjectALifeStaggerUntilMs end

        local foreignBump = false
        local bumpOk, bump = pcall(shell.getBumpType, shell)
        if bumpOk then
            bump = tostring(bump or "")
            if Fence.perf.stateMemo == true then
                foreignBump = Fence.prefixKind(bump) ~= "alife"
            else
                foreignBump = string.sub(bump, 1, 5) ~= "ALife"
            end
        end
        if Fence.cutsReaction(liveActionState, staggerUntilMs, frameNow, foreignBump) then
            local cut = Fence.exitStandingReaction(shell)
            Fence.groundCached = nil
            if cut then Fence.metrics.reactionsCut = (Fence.metrics.reactionsCut or 0) + 1 end
        end
    end

    silenceNativeVoice(shell, nil, stamp)

    if liveActionState == "climbfence" or liveActionState == "climbwindow" then
        silenceTraversalAudio(shell, nil, stamp)
    end

    local pace = nil
    if paceOk then ProjectALife.Animations.migrateHeldBump(shell, current) end
    local paceNow = frameNow

    local restamp = false
    if paceOk and type(current) == "table"
            and paceNow >= (Fence.nextPaceRefreshAtMs[shell] or 0) then
        Fence.nextPaceRefreshAtMs[shell] = paceNow + Fence.paceRefreshIntervalMs
        if Fence.perf.light == true then Fence.beatAtMs[shell] = paceNow + Fence.paceRefreshIntervalMs end
        restamp = true
        Fence.groundCached = nil

        pcall(Fence.releaseOrphanBump, shell)

        pcall(Fence.releaseStaleReload, shell, paceNow)
        pcall(Fence.refreshMovementPace, shell)
    end

    if restamp and current.ProjectALifeActor == true then
        pcall(shell.SetVariable, shell, "ALifeActor", "true")
    end

    if restamp and current.ProjectALifeActor == true and Fence.authorityFor(shell) then
        pcall(Fence.repairForward, shell)
    end
    if paceOk and type(current) == "table" then pace = current.ProjectALifePace end
    if (pace == "run" or pace == "sprint") and Fence.heavyWalk(current) then pace = "walk" end

    if restamp then
        local healthSystem = ProjectALife.Health
        local from = 1
        while from <= Fence.stageCount do
            if pcall(Fence.restampStages, shell, current, paceNow, frameState, paceOk, from) then break end
            Fence.metrics.stageFaults = (Fence.metrics.stageFaults or 0) + 1
            if Fence.stageAt >= from then from = Fence.stageAt + 1 else from = from + 1 end
        end

        local stealthSystem = ProjectALife.Stealth
        if Fence.authorityFor(shell) and stealthSystem ~= nil then
            local sneaking = current.ProjectALifeWoundLeg ~= true
                and stealthSystem.stanceActive(current)
            local low = sneaking or (current.ProjectALifeWoundLeg ~= true and current.ProjectALifeStanceSneak == true)
            pcall(shell.SetVariable, shell, "ALifeSneak", low and "true" or "false")
            current.ProjectALifeSneakActive = sneaking or nil
        end

        pcall(Fence.faceHeardSound, shell, current, paceNow, frameState)
        if healthSystem ~= nil then
            local limping = current.ProjectALifeWoundLeg == true
            if limping and (pace == "run" or pace == "sprint") then
                pace = "walk"
                current.ProjectALifePace = "walk"
                current.ProjectALifeSprintUntilMs = nil
            end

            local healthSystem = ProjectALife.Health
            local armedLimp = healthSystem ~= nil and type(healthSystem.settings) == "table"
                and healthSystem.settings.limpWithWeapon == true
            local limpClip = limping and (armedLimp or current.ProjectALifeWeaponHeld ~= true)
            pcall(shell.SetVariable, shell, "ALifeLimp", limpClip and "true" or "false")
        end
    end
    if restamp and (pace == "run" or pace == "sprint" or pace == "walk") then
        pcall(shell.SetVariable, shell, "ALifePace", pace)
    end

    if paceOk and type(current) == "table" then
        pcall(Fence.aimedMovement, shell, current, liveActionState, stamp)
    end

    if restamp then
        pcall(Fence.restampWeaponPose, shell, current)
    end

    if paceOk and type(current) == "table" then
        local held = current.ProjectALifeHeldBump

        if held ~= nil and held ~= "" and current.ProjectALifePathActive ~= true
                and current.ProjectALifeHeldAct == nil then
            local liveOk, live = pcall(shell.getBumpType, shell)

            if liveOk and live ~= held and not isGrounded(shell, frameState) then
                pcall(shell.setBumpType, shell, held)
            end
        end
        if current.ProjectALifeInjuryAnchorX ~= nil then
            local pinning = ProjectALife.Injury
            if pinning ~= nil and type(pinning.pin) == "function" then
                pcall(pinning.pin, shell, current)
                Fence.groundCached = nil
            end
        end
    end

    pcall(Fence.nativeWatchdog, shell, frameState)
    Fence.groundShell, Fence.groundCached = nil, nil

    Fence.metrics.updates = Fence.metrics.updates + 1
    if flagsOk and cleanupOk then return true end

    Fence.metrics.failures = Fence.metrics.failures + 1
    Fence.metrics.lastError = tostring(flagsOk and cleanupError or flagsError)
    return false, Fence.metrics.lastError
end

function Fence.clearHitResidue(shell, liveActionState, frameState)

    if string.sub(liveActionState, 1, 11) ~= "hitreaction" then
        shell:setHitReaction("")
    end
    pcall(shell.setStaggerBack, shell, false)

    if not isGrounded(shell, frameState) then
        shell:setKnockedDown(false)
        shell:setOnFloor(false)
        shell:setBumpFall(false)
    else
        shell:setUseless(true)
    end
    local bump = tostring(shell:getBumpType() or "")

    if bump ~= "" and string.sub(bump, 1, 5) ~= "ALife" then
        shell:setBumpDone(true)
        shell:setBumpType("")
    end
end

function Fence.releaseOrphanBump(shell)
    local animations = ProjectALife.Animations
    if animations == nil or type(animations.current) ~= "table"
            or animations.current[shell] ~= nil then return end
    local bump = tostring(shell:getBumpType() or "")
    if bump ~= "" and string.sub(bump, 1, 5) == "ALife"
            and not shell:isBumpDone() then
        shell:setBumpDone(true)
        shell:setBumpType("")
    end
end

function Fence.releaseStaleReload(shell, paceNow)
    local bump = tostring(shell:getBumpType() or "")
    if bump == "" or (string.find(bump, "ALifeReload", 1, true) ~= 1
            and bump ~= "ALifeLongarmRefill") or shell:isBumpDone() then
        Fence.reloadBumpSinceMs[shell] = nil
        return
    end
    local since = Fence.reloadBumpSinceMs[shell]
    if since == nil then Fence.reloadBumpSinceMs[shell] = paceNow return end
    if not Fence.reloadBumpOverdue(since, paceNow, Fence.reloadBumpOverdueMs) then return end
    Fence.reloadBumpSinceMs[shell] = nil
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.clear) == "function" then
        animations.clear(shell)
    else
        shell:setBumpDone(true)
        shell:setBumpType("")
    end
end

function Fence.refreshMovementPace(shell)
    local movement = ProjectALife.Movement
    if Fence.authorityFor(shell) and movement ~= nil and type(movement.refreshPace) == "function" then
        movement.refreshPace(shell)
    end
end

function Fence.repairForward(shell)
    local forward = shell:getForwardDirection()
    local fx, fy = tonumber(forward:getX()) or 0, tonumber(forward:getY()) or 0
    if fx * fx + fy * fy >= 0.000001 then return end
    local facing = Fence.aimFacing[shell]
    local nx, ny = 0, 1
    if type(facing) == "table" and (facing.x * facing.x + facing.y * facing.y) > 0.5 then
        nx, ny = facing.x, facing.y
    end
    if shell.setTargetAndCurrentDirection ~= nil then
        shell:setTargetAndCurrentDirection(nx, ny)
    end
    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and blackBox.enabled == true then blackBox.note(shell, "facing-fix", "zero vector") end
end

function Fence.noteStalePhase(shell, stalePhase, released)
    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and blackBox.enabled == true then
        blackBox.note(shell, "self-heal", "stale phase " .. stalePhase .. (released and " +path" or ""))
    end
end

Fence.stalePhaseMs = 3000
function Fence.staleCombatBeat(shell, current, paceNow)
    local stalePhase = tostring(current.ProjectALifeCombatPhase or "idle")
    if stalePhase == "idle" or stalePhase == "" or stalePhase == "aborted" then return false end
    local pulse = tonumber(current.ProjectALifeCombatPulseMs)
    if pulse ~= nil and paceNow - pulse <= Fence.stalePhaseMs then return false end

    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.inClip) == "function" and traversal.inClip(shell) == true then
        return false
    end
    current.ProjectALifeCombatPhase = "idle"
    current.ProjectALifeAimWalk = false
    pcall(Fence.dropAimFlag, shell)

    local released = Fence.releaseOrphanCombatPath(shell, current)
    pcall(Fence.noteStalePhase, shell, stalePhase, released)
    return true
end

function Fence.releaseOrphanCombatPath(shell, current)
    if current.ProjectALifePathActive ~= true then return false end
    local combat = ProjectALife.Combat
    local requests = combat ~= nil and type(combat.pathRequests) == "table" and combat.pathRequests or nil
    local request = requests ~= nil and requests[shell] or nil
    if type(request) ~= "table" or shell.getPathFindBehavior2 == nil then return false end
    local behavior = shell:getPathFindBehavior2()
    if behavior == nil or behavior.getTargetX == nil or behavior.getTargetY == nil then return false end
    local rx, ry = tonumber(request.x), tonumber(request.y)
    if rx == nil or ry == nil then return false end
    local dx, dy = behavior:getTargetX() - rx, behavior:getTargetY() - ry
    if dx * dx + dy * dy > 1 then return false end
    requests[shell] = nil
    local movement = ProjectALife.Movement
    if movement ~= nil and type(movement.stop) == "function" then
        movement.stop(shell)
    else
        releaseGroundPath(shell)
    end
    current.ProjectALifePathActive = nil
    current.ProjectALifeNudgeX, current.ProjectALifeNudgeY, current.ProjectALifeNudgeSinceMs = nil, nil, nil
    Fence.metrics.orphanPathsReleased = (Fence.metrics.orphanPathsReleased or 0) + 1
    return true
end

Fence.crowdArrivalRadius = 1.5
Fence.crowdArrivalMs = 600
Fence.crowdTouch = 0.8
Fence.crowdArrivedLeaseMs = 2000
function Fence.arrivalFloorOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("stairs90_floor_arrival") == true
end

function Fence.pathFloorMatches(shell, behavior)
    if not Fence.arrivalFloorOn() then return true end
    if type(behavior.getTargetZ) ~= "function" or type(shell.getZ) ~= "function" then return false end
    local goal, here = tonumber(behavior:getTargetZ()), tonumber(shell:getZ())
    if goal == nil or here == nil or math.floor(goal) ~= math.floor(here) then return false end
    return true, math.floor(here)
end

function Fence.crowdArrival(shell, current, paceNow, frameState)
    if current.ProjectALifePathActive ~= true then
        current.ProjectALifeCrowdGoalDist, current.ProjectALifeCrowdSinceMs = nil, nil
        return false
    end
    local phase = tostring(current.ProjectALifeCombatPhase or "idle")
    if phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return false end
    if shell.getPathFindBehavior2 == nil then return false end
    local state = frameState or actionState(shell)
    if isGrounded(shell, state) or state == "falling" or string.sub(state, 1, 5) == "climb" then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.isBusy) == "function" and traversal.isBusy(shell) == true then
        return false
    end
    local behavior = shell:getPathFindBehavior2()
    if behavior == nil or behavior.getTargetX == nil or behavior.getTargetY == nil then return false end
    local gx, gy = tonumber(behavior:getTargetX()), tonumber(behavior:getTargetY())
    if gx == nil or gy == nil then return false end
    local sx, sy = shell:getX(), shell:getY()
    local distance = math.sqrt((gx - sx) * (gx - sx) + (gy - sy) * (gy - sy))
    if distance > Fence.crowdArrivalRadius then
        current.ProjectALifeCrowdGoalDist, current.ProjectALifeCrowdSinceMs = nil, nil
        return false
    end
    local mark = tonumber(current.ProjectALifeCrowdGoalDist)
    if mark == nil or distance < mark - 0.1 then
        current.ProjectALifeCrowdGoalDist, current.ProjectALifeCrowdSinceMs = distance, paceNow
        return false
    end
    if paceNow - (tonumber(current.ProjectALifeCrowdSinceMs) or paceNow) < Fence.crowdArrivalMs then return false end
    if not Fence.touchesBody(shell, sx, sy) then return false end
    current.ProjectALifeCrowdGoalDist, current.ProjectALifeCrowdSinceMs = nil, nil
    local matches, z = Fence.pathFloorMatches(shell, behavior)
    if not matches then return false end
    current.ProjectALifeCrowdArrivedAtMs = paceNow
    current.ProjectALifeCrowdArrivedZ = z
    current.ProjectALifeCrowdArrivedX, current.ProjectALifeCrowdArrivedY = gx, gy
    local movement = ProjectALife.Movement
    if movement ~= nil and type(movement.stop) == "function" then
        movement.stop(shell)
    else
        releaseGroundPath(shell)
    end
    current.ProjectALifePathActive = nil
    Fence.metrics.crowdArrivals = (Fence.metrics.crowdArrivals or 0) + 1
    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and blackBox.enabled == true and type(blackBox.note) == "function" then
        blackBox.note(shell, "crowd-arrival", string.format("goal=%.1f,%.1f dist=%.2f", gx, gy, distance))
    end
    return true
end

function Fence.touchesBody(shell, sx, sy)
    local cell = type(getCell) == "function" and getCell() or nil
    if cell == nil then return false end
    local z, reach = shell:getZ(), Fence.crowdTouch * Fence.crowdTouch
    local fx, fy = math.floor(sx), math.floor(sy)
    for ox = -1, 1 do
        for oy = -1, 1 do
            local square = cell:getGridSquare(fx + ox, fy + oy, z)
            local moving = square ~= nil and square:getMovingObjects() or nil
            if moving ~= nil then
                for index = 0, moving:size() - 1 do
                    local body = moving:get(index)
                    if body ~= nil and body ~= shell and body.getX ~= nil and body.isDead ~= nil
                            and body:isDead() ~= true then
                        local dx, dy = body:getX() - sx, body:getY() - sy
                        if dx * dx + dy * dy <= reach and Fence.isActorBody(body) then return true end
                    end
                end
            end
        end
    end
    return false
end

Fence.playerGoalReach = 0.9
Fence.playerStandOff = 1.6
Fence.playerRetryMs = 20000
function Fence.playerArrival(shell, current, paceNow, frameState)
    if current.ProjectALifePathActive ~= true then return false end
    local phase = tostring(current.ProjectALifeCombatPhase or "idle")
    if phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return false end
    if shell.getPathFindBehavior2 == nil or not Fence.drivesBody(shell) then return false end
    local state = frameState or actionState(shell)
    if isGrounded(shell, state) or state == "falling" or string.sub(state, 1, 5) == "climb" then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.isBusy) == "function" and traversal.isBusy(shell) == true then
        return false
    end
    local behavior = shell:getPathFindBehavior2()
    if behavior == nil or behavior.getTargetX == nil or behavior.getTargetY == nil then return false end
    local gx, gy = tonumber(behavior:getTargetX()), tonumber(behavior:getTargetY())
    if gx == nil or gy == nil then return false end
    if Fence.playerStopRetried(current, gx, gy, paceNow) then return false end
    local people = Fence.samplePeople(paceNow)
    if people.count == 0 then return false end
    local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    local reach, standOff = Fence.playerGoalReach * Fence.playerGoalReach, Fence.playerStandOff * Fence.playerStandOff
    for index = 1, people.count do
        local person = people.list[index]
        if math.abs(person.z - sz) <= 0.3 then
            local gdx, gdy = gx - person.x, gy - person.y
            local dx, dy = sx - person.x, sy - person.y
            if gdx * gdx + gdy * gdy <= reach and dx * dx + dy * dy <= standOff then
                local matches, z = Fence.pathFloorMatches(shell, behavior)
                if not matches then return false end
                current.ProjectALifeCrowdGoalDist, current.ProjectALifeCrowdSinceMs = nil, nil
                current.ProjectALifeCrowdArrivedAtMs = paceNow
                current.ProjectALifeCrowdArrivedZ = z
                current.ProjectALifeCrowdArrivedX, current.ProjectALifeCrowdArrivedY = gx, gy
                current.ProjectALifePlayerStopX, current.ProjectALifePlayerStopY = gx, gy
                current.ProjectALifePlayerStopAtMs = paceNow
                local movement = ProjectALife.Movement
                if movement ~= nil and type(movement.stop) == "function" then
                    movement.stop(shell)
                else
                    releaseGroundPath(shell)
                end
                current.ProjectALifePathActive = nil
                Fence.metrics.playerArrivals = (Fence.metrics.playerArrivals or 0) + 1
                local blackBox = ProjectALife.BlackBox
                if blackBox ~= nil and blackBox.enabled == true and type(blackBox.note) == "function" then
                    blackBox.note(shell, "player-arrival", string.format("goal=%.1f,%.1f", gx, gy))
                end
                return true
            end
        end
    end
    return false
end

-- row seat_courtesy: vanilla PlayerSitOnFurnitureState stands a local player up when a visible IsoZombie is on one of
-- the 8 squares around him; friendly NPC bodies keep off that ring
Fence.seatReach = 4
Fence.seatLook = 0.5
Fence.seatHoldMs = 1500
Fence.seatWindowMs = 20000
Fence.seatTries = 2
Fence.seatArrivalMs = 90000
Fence.seatEvictStep = 0.04
Fence.seatQueueScan = 4
Fence.seatWaitMs = 3000

function Fence.seatOf(player, x, y)
    if not Fence.rowOn("seat_courtesy") then return nil end
    if type(player.isSittingOnFurniture) == "function" and player:isSittingOnFurniture() == true then
        return math.floor(x), math.floor(y)
    end
    if type(player.isLocalPlayer) ~= "function" or player:isLocalPlayer() ~= true then return nil end
    local queues = type(ISTimedActionQueue) == "table" and ISTimedActionQueue.queues or nil
    local queue = type(queues) == "table" and queues[player] or nil
    local list = type(queue) == "table" and queue.queue or nil
    if type(list) ~= "table" then return nil end
    for index = 1, math.min(#list, Fence.seatQueueScan) do
        local square = Fence.seatSquareOf(list[index])
        if square ~= nil then return square:getX(), square:getY() end
    end
    return nil
end

function Fence.seatSquareOf(action)
    if type(action) ~= "table" then return nil end
    local seat = nil
    if action.Type == "ISRestAction" then
        seat = action.bed
    elseif action.Type == "ISPathFindAction" and type(action.goal) == "table" and action.goal[1] == "SitOnFurniture" then
        seat = action.goal[2]
    end
    if seat == nil or type(seat.getSquare) ~= "function" then return nil end
    return seat:getSquare()
end

function Fence.seatIn(cx, cy, x, y)
    return math.max(math.abs(math.floor(x) - cx), math.abs(math.floor(y) - cy)) <= 1
end

function Fence.seatRing(shell, current, paceNow, frameState)
    if not Fence.rowOn("seat_courtesy") then return false end
    local people = Fence.samplePeople(paceNow)
    if (people.seated or 0) == 0 or shell.getX == nil or not Fence.drivesBody(shell) then return false end
    local phase = tostring(current.ProjectALifeCombatPhase or "idle")
    if phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return false end
    local state = frameState or actionState(shell)
    if isGrounded(shell, state) or state == "falling" or string.sub(state, 1, 5) == "climb" then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.isBusy) == "function" and traversal.isBusy(shell) == true then
        return false
    end
    local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    local reach = Fence.seatReach * Fence.seatReach
    for index = 1, people.count do
        local person = people.list[index]
        if person.cx ~= nil and math.abs(person.z - sz) <= 0.3 then
            local dx, dy = sx - person.cx - 0.5, sy - person.cy - 0.5
            if dx * dx + dy * dy <= reach then
                local acted = Fence.seatAct(shell, current, person, sx, sy, paceNow)
                if acted ~= nil then return acted end
            end
        end
    end
    return false
end

-- nil: nothing to do for this seat; true: acted; false: passing (budget spent) or no free step
function Fence.seatAct(shell, current, person, sx, sy, now)
    local cx, cy = person.cx, person.cy
    local kind, behavior, gx, gy = nil, nil, nil, nil
    if Fence.seatIn(cx, cy, sx, sy) then
        if current.ProjectALifePathActive == true or (type(shell.isMoving) == "function" and shell:isMoving() == true) then
            return nil
        end
        local animations = ProjectALife.Animations
        local pose = animations ~= nil and type(animations.current) == "table" and animations.current[shell] or nil
        if pose ~= nil and Fence.crowd.rootedPoses[pose] == true then return nil end
        local talkHold = ProjectALife.TalkHold
        if talkHold ~= nil and type(talkHold.active) == "function" and talkHold.active(current, now) == true then
            return nil
        end
        kind = "evict"
    elseif current.ProjectALifePathActive == true and type(shell.getForwardDirection) == "function" then
        local forward = shell:getForwardDirection()
        if forward == nil then return nil end
        local look = Fence.seatLook
        if not Fence.seatIn(cx, cy, sx + forward:getX() * look, sy + forward:getY() * look) then return nil end
        behavior = shell.getPathFindBehavior2 ~= nil and shell:getPathFindBehavior2() or nil
        if behavior == nil or behavior.getTargetX == nil or behavior.getTargetY == nil then return nil end
        gx, gy = tonumber(behavior:getTargetX()), tonumber(behavior:getTargetY())
        if gx == nil or gy == nil then return nil end
        kind = "yield"
        if Fence.seatIn(cx, cy, gx, gy) then
            if not Fence.pathFloorMatches(shell, behavior) then return nil end
            kind = "stop"
        end
    else
        return nil
    end
    local foe, follower = Fence.seatFoe(current, person.player)
    if foe then return nil end
    local allowed = Fence.seatAllowed(shell, current, kind, now, follower)
    if allowed == nil then return false end
    if kind == "evict" then return Fence.seatStepOut(shell, current, cx, cy, sx, sy, now, allowed) end
    return Fence.seatHalt(shell, current, kind, behavior, gx, gy, now, allowed)
end

-- unknown actor, missing relations or an error count as hostile (vanilla stand-up); so do NPCs whose job is to reach
-- the player (robbery, standoff, kidnap). Second result: a companion or an NPC ordered to follow this player
Fence.seatFoeWhy = { robbery = true, standoff = true, kidnap = true }
function Fence.seatFoe(current, player)
    if player == nil or type(current) ~= "table" then return true end
    local uid = current.ProjectALifeUID
    local registry, relations = ProjectALife.ActorRegistry, ProjectALife.Relations
    if type(uid) ~= "string" or registry == nil or relations == nil or type(relations.hostileToPlayer) ~= "function" then
        return true
    end
    local read = type(registry.peek) == "function" and registry.peek or registry.read
    if type(read) ~= "function" then return true end
    local actor = read(uid)
    if type(actor) ~= "table" then return true end
    local ok, hostile, why = pcall(relations.hostileToPlayer, actor, player)
    if ok ~= true or hostile == true then return true, false end
    if type(why) == "string" and Fence.seatFoeWhy[why] == true then return true, false end
    if why == "companion_owner" then return false, true end
    local memory = actor.memory
    local order = type(memory) == "table" and memory.orderedTo or nil
    local reputation = ProjectALife.Reputation
    if type(order) ~= "table" or order.kind ~= "follow" or order.playerKey == nil or reputation == nil
            or type(reputation.playerKey) ~= "function" then
        return false, false
    end
    return false, reputation.playerKey(player) == order.playerKey
end

-- "new": counted, "held": repeat inside the hold, nil: pass (2 waits in 20 s spent, or an arrival stop older than 90 s;
-- a follower of the seated player keeps its arrival stop while he sits)
function Fence.seatAllowed(shell, current, kind, now, follower)
    local pass = tonumber(current.ProjectALifeSeatPassMs)
    if pass ~= nil then
        if now < pass and pass - now <= Fence.seatWindowMs then return nil end
        current.ProjectALifeSeatPassMs = nil
    end
    if kind == "stop" then
        local since = tonumber(current.ProjectALifeSeatArriveMs)
        local last = tonumber(current.ProjectALifeSeatArriveLastMs)
        if since == nil or last == nil or now < last or now < since or now - last >= Fence.seatWindowMs then
            since = now
            current.ProjectALifeSeatArriveMs = now
        end
        if follower ~= true and now - since >= Fence.seatArrivalMs then
            return Fence.seatGiveUp(shell, current, now, kind)
        end
        current.ProjectALifeSeatArriveLastMs = now
        if since == now then return "new" end
        return "held"
    end
    local at = tonumber(current.ProjectALifeSeatAtMs)
    if at == nil or now < at or now - at >= Fence.seatWindowMs then
        current.ProjectALifeSeatAtMs, current.ProjectALifeSeatTries, current.ProjectALifeSeatHeldMs = now, 0, nil
    end
    local held = tonumber(current.ProjectALifeSeatHeldMs)
    if held ~= nil and now >= held and now - held < Fence.seatHoldMs then return "held" end
    local tries = tonumber(current.ProjectALifeSeatTries) or 0
    if tries >= Fence.seatTries then return Fence.seatGiveUp(shell, current, now, kind) end
    current.ProjectALifeSeatTries, current.ProjectALifeSeatHeldMs = tries + 1, now
    return "new"
end

function Fence.seatGiveUp(shell, current, now, kind)
    current.ProjectALifeSeatPassMs = now + Fence.seatWindowMs
    current.ProjectALifeSeatAtMs, current.ProjectALifeSeatTries, current.ProjectALifeSeatHeldMs = nil, nil, nil
    current.ProjectALifeSeatArriveMs, current.ProjectALifeSeatArriveLastMs = nil, nil
    Fence.metrics.seatRingGiveUps = (Fence.metrics.seatRingGiveUps or 0) + 1
    Fence.seatNote(shell, "giveup-" .. tostring(kind), nil, nil)
    return nil
end

function Fence.seatHalt(shell, current, kind, behavior, gx, gy, now, allowed)
    if kind == "stop" then
        local _, z = Fence.pathFloorMatches(shell, behavior)
        current.ProjectALifeCrowdGoalDist, current.ProjectALifeCrowdSinceMs = nil, nil
        current.ProjectALifeCrowdArrivedAtMs = now
        current.ProjectALifeCrowdArrivedZ = z
        current.ProjectALifeCrowdArrivedX, current.ProjectALifeCrowdArrivedY = gx, gy
    end
    local movement = ProjectALife.Movement
    if movement ~= nil and type(movement.stop) == "function" then
        movement.stop(shell)
    else
        releaseGroundPath(shell)
    end
    current.ProjectALifePathActive = nil
    if allowed == "new" then
        local key = kind == "stop" and "seatRingStops" or "seatRingYields"
        Fence.metrics[key] = (Fence.metrics[key] or 0) + 1
        Fence.seatNote(shell, kind, gx, gy)
    end
    return true
end

function Fence.seatStepOut(shell, current, cx, cy, sx, sy, now, allowed)
    local square = type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare() or nil
    if square == nil then return false end
    local dx, dy = sx - cx - 0.5, sy - cy - 0.5
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.01 then dx, dy, length = Fence.uidSide(current), 0, 1 end
    dx, dy = dx / length, dy / length
    local people, step, sz = Fence.samplePeople(now), Fence.seatEvictStep, shell:getZ()
    for turn = 0, 4 do
        local angle = math.floor((turn + 1) / 2) * 0.7854
        if turn % 2 == 1 then angle = -angle end
        local c, s = math.cos(angle), math.sin(angle)
        local nx, ny = sx + (dx * c - dy * s) * step, sy + (dx * s + dy * c) * step
        if not Fence.personNear(people, nx, ny, sz, nil) and Fence.bodyNear(shell, nx, ny, sx, sy) == nil
                and Fence.stepClear(shell, square, sx, sy, nx, ny) then
            if not Fence.spendWrite(now) then return true end
            Fence.moveBody(shell, nx, ny, "AIFence.seatRing")
            Fence.dropYield(current)
            if allowed == "new" then
                Fence.metrics.seatRingEvicts = (Fence.metrics.seatRingEvicts or 0) + 1
                Fence.seatNote(shell, "evict", cx, cy)
            end
            return true
        end
    end
    return false
end

function Fence.seatNote(shell, kind, x, y)
    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and blackBox.enabled == true and type(blackBox.note) == "function" then
        blackBox.note(shell, "seat-ring", string.format("%s at=%.1f,%.1f", tostring(kind), tonumber(x) or 0, tonumber(y) or 0))
    end
end

function Fence.seatQa()
    if not Fence.rowOn("seat_courtesy") and not Fence.rowOn("seat_courtesy_wait") then return "" end
    local m = Fence.metrics
    return " seat=" .. tostring(m.seatRingStops or 0) .. ":" .. tostring(m.seatRingYields or 0)
        .. ":" .. tostring(m.seatRingEvicts or 0) .. ":" .. tostring(m.seatRingGiveUps or 0)
        .. ":" .. tostring(m.seatWaits or 0) .. ":" .. tostring(m.seatWaitsGaveUp or 0)
end

-- row seat_courtesy_wait: ISRestAction.waitToStart (client) holds up to seatWaitMs while a friendly NPC is next to the seat
function Fence.seatWaitInstall()
    if Fence.seatWaitOld ~= nil then return true end
    if type(isServer) == "function" and isServer() == true then return false end
    if type(ISRestAction) ~= "table" or type(ISRestAction.waitToStart) ~= "function" then return false end
    Fence.seatWaitOld = ISRestAction.waitToStart
    ISRestAction.waitToStart = Fence.seatWaitToStart
    return true
end

function Fence.seatWaitToStart(action)
    local busy = Fence.seatWaitOld(action)
    if busy == true or not Fence.rowOn("seat_courtesy_wait") or type(action) ~= "table" then return busy end
    local character = action.character
    if character == nil or action.bed == nil or type(character.isLocalPlayer) ~= "function"
            or character:isLocalPlayer() ~= true then
        return busy
    end
    local now = nowMs()
    local since = tonumber(action.alifeSeatWaitMs)
    if since == nil or now < since then
        since = now
        action.alifeSeatWaitMs = now
    end
    if now - since >= Fence.seatWaitMs then
        if action.alifeSeatWaited == true and action.alifeSeatWaitEnded ~= true then
            action.alifeSeatWaitEnded = true
            Fence.metrics.seatWaitsGaveUp = (Fence.metrics.seatWaitsGaveUp or 0) + 1
        end
        return busy
    end
    if not Fence.seatNpcNear(character, action.bed) then return busy end
    if action.alifeSeatWaited ~= true then
        action.alifeSeatWaited = true
        Fence.metrics.seatWaits = (Fence.metrics.seatWaits or 0) + 1
    end
    return true
end

function Fence.seatNpcNear(character, bed)
    local cell = type(getCell) == "function" and getCell() or nil
    local here = type(character.getCurrentSquare) == "function" and character:getCurrentSquare() or nil
    if cell == nil or here == nil then return false end
    if Fence.seatNpcAround(cell, here, character) then return true end
    local seat = type(bed.getSquare) == "function" and bed:getSquare() or nil
    return seat ~= nil and seat ~= here and Fence.seatNpcAround(cell, seat, character)
end

function Fence.seatNpcAround(cell, centre, player)
    local x, y, z = centre:getX(), centre:getY(), centre:getZ()
    for dx = -1, 1 do
        for dy = -1, 1 do
            local square = (dx ~= 0 or dy ~= 0) and cell:getGridSquare(x + dx, y + dy, z) or nil
            local moving = square ~= nil and square:getMovingObjects() or nil
            if moving ~= nil then
                for index = 0, moving:size() - 1 do
                    local body = moving:get(index)
                    if body ~= nil and body ~= player and instanceof(body, "IsoZombie") and Fence.isActorBody(body)
                            and not (type(body.isDead) == "function" and body:isDead() == true)
                            and not Fence.seatFoe(body:getModData(), player) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

if type(Events) == "table" and Events.OnGameStart ~= nil and type(Events.OnGameStart.Add) == "function" then
    Events.OnGameStart.Add(ProjectALife.SafeCall ~= nil
        and ProjectALife.SafeCall.wrap("OnGameStart:Fence.seatWaitInstall", Fence.seatWaitInstall) or Fence.seatWaitInstall)
end

function Fence.playerStopRetried(current, gx, gy, now)
    local at = tonumber(current.ProjectALifePlayerStopAtMs)
    if at == nil then return false end
    local lx, ly = tonumber(current.ProjectALifePlayerStopX), tonumber(current.ProjectALifePlayerStopY)
    if lx == nil or ly == nil or now < at or now - at >= Fence.playerRetryMs then
        current.ProjectALifePlayerStopX, current.ProjectALifePlayerStopY = nil, nil
        current.ProjectALifePlayerStopAtMs = nil
        return false
    end
    local dx, dy = gx - lx, gy - ly
    if dx * dx + dy * dy > 1 then return false end
    Fence.metrics.playerStopsRetried = (Fence.metrics.playerStopsRetried or 0) + 1
    return true
end

function Fence.isActorBody(body)
    local kinds = ProjectALife.BodyKind
    if kinds ~= nil and kinds.on == true and kinds.stamp ~= nil and body ~= nil then return kinds.owned(body) end
    if type(body.hasModData) == "function" and body:hasModData() ~= true then return false end
    if type(body.getModData) ~= "function" then return false end
    local data = body:getModData()
    return type(data) == "table" and data.ProjectALifeOwned == true
end

function Fence.crowdArrived(shell, target)
    if shell == nil or type(target) ~= "table" or shell.getModData == nil then return false end
    if type(shell.hasModData) == "function" and shell:hasModData() ~= true then return false end
    local data = shell:getModData()
    if type(data) ~= "table" then return false end
    local at = tonumber(data.ProjectALifeCrowdArrivedAtMs)
    if at == nil or nowMs() - at > Fence.crowdArrivedLeaseMs then return false end
    local gx, gy = tonumber(data.ProjectALifeCrowdArrivedX), tonumber(data.ProjectALifeCrowdArrivedY)
    local tx, ty = tonumber(target.x), tonumber(target.y)
    if gx == nil or gy == nil or tx == nil or ty == nil then return false end
    local dx, dy = gx - tx, gy - ty
    if dx * dx + dy * dy > 1 then return false end
    if not Fence.arrivalFloorOn() then return true end
    local z = tonumber(data.ProjectALifeCrowdArrivedZ)
    return z ~= nil and type(target.z) == "number" and type(shell.getZ) == "function"
        and z == math.floor(target.z) and z == math.floor(shell:getZ())
end

function Fence.clearArrivedPath(shell, current)
    local behavior = shell:getPathFindBehavior2()
    if behavior ~= nil
            and shell:getVariableBoolean("bPathfind") ~= true
            and not shell:isMoving() then
        current.ProjectALifePathActive = nil
    end
end

function Fence.enforceDeath(shell)
    if shell:getHealth() > 0 then return end

    local killed
    if type(shell.isOnKillDone) == "function" then killed = shell:isOnKillDone() == true
    else killed = shell:isDead() == true end
    if killed or not Fence.authorityFor(shell) then return end

    local killer = shell
    local health = ProjectALife.Health
    if health ~= nil and type(health.lastAttacker) == "table" then
        killer = health.lastAttacker[shell] or shell
    end
    shell:Kill(killer)
end

function Fence.orphanBumpOf(shell, state)
    local animations = ProjectALife.Animations
    local preset = animations ~= nil
        and type(animations.current) == "table"
        and animations.current[shell] or nil

    if preset ~= nil and type(animations.actSet) == "table"
            and animations.actSet[shell] ~= nil then preset = nil end
    return Fence.bumpOrphaned(state, shell:getBumpType(), preset)
end

function Fence.staggerSelfHeal(shell, current, paceNow, frameState)

    local state = frameState or actionState(shell)

    if Fence.ragdolling(shell, state) then
        Fence.ragdollBeat(shell, current, paceNow, state)
        return
    end
    current.ProjectALifeRagdollStaleSinceMs = nil

    local head = type(state) == "string" and string.sub(state, 1, 11) or ""
    local stuck = head == "staggerback" or head == "hitreaction"

    local orphanBump = false
    if not stuck and state == "bumped" then
        local orphanOk, orphan = pcall(Fence.orphanBumpOf, shell, state)
        if orphanOk then orphanBump = orphan end
        stuck = orphanBump
    end
    if stuck then
        local since = tonumber(current.ProjectALifeStaggerStateSinceMs)
        local limit = state == "staggerback" and 2000 or 1200
        local completed = false
        pcall(function()
            completed = shell:isBumpDone() == true
                or string.lower(tostring(shell:GetVariable("BumpAnimFinished") or "")) == "true"
        end)
        if orphanBump then

            completed = false
            limit = 600
        end
        if since == nil then
            current.ProjectALifeStaggerStateSinceMs = paceNow
        elseif completed or paceNow - since > limit then
            if orphanBump then
                Fence.metrics.freezesCleared =
                    (Fence.metrics.freezesCleared or 0) + 1
            end
            current.ProjectALifeStaggerStateSinceMs = nil
            if not isGrounded(shell, state) then
                Fence.exitStandingReaction(shell)
                return
            end

            releaseGroundPath(shell)
        end
    else
        current.ProjectALifeStaggerStateSinceMs = nil
    end
end

Fence.ragdollStaleMs = 3000
function Fence.ragdollBeat(shell, current, paceNow, state)
    current.ProjectALifeStaggerStateSinceMs = nil
    if Fence.ragdollFlag(shell) or not Fence.isRagdollState(state) or isGroundStateName(state) then
        current.ProjectALifeRagdollStaleSinceMs = nil
        return false
    end
    local since = tonumber(current.ProjectALifeRagdollStaleSinceMs)
    if since == nil then
        current.ProjectALifeRagdollStaleSinceMs = paceNow
        return false
    end
    if paceNow - since < Fence.ragdollStaleMs then return false end
    current.ProjectALifeRagdollStaleSinceMs = nil
    if type(shell.setOnFloor) == "function" then
        shell:setOnFloor(true)
        Fence.metrics.ragdollLandings = (Fence.metrics.ragdollLandings or 0) + 1
    end
    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and blackBox.enabled == true and type(blackBox.note) == "function" then
        blackBox.note(shell, "self-heal", "ragdoll landed " .. state)
    end
    return true
end

function Fence.fallShieldBeat(shell, paceNow, frameState)
    if not Fence.authorityFor(shell) then return end
    local state = frameState or actionState(shell)
    local falling = state == "falling" or string.sub(state, 1, 8) == "falldown"
    local shield = Fence.fallShield[shell]
    if falling and shield == nil then
        local health = Fence.realHealth(shell)
        if health <= 0 then return end
        Fence.fallShield[shell] = { health = health, sinceMs = paceNow }
        if ProjectALife.TactPlay ~= nil then ProjectALife.TactPlay.landed(shell) end
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, health + Fence.playerFire.lift)
        else shell:setHealth(health + Fence.playerFire.lift) end
        Fence.metrics.fallsShielded = (Fence.metrics.fallsShielded or 0) + 1
    elseif shield ~= nil and (not falling or paceNow - shield.sinceMs > Fence.fallShieldMaxMs) then
        Fence.fallShield[shell] = nil
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, shield.health)
        else shell:setHealth(shield.health) end
    end
end

function Fence.crowdNudge(shell, current, paceNow, paceOk, frameState)
    if Fence.perf.thin == true and math.floor((tonumber(paceNow) or 0) / Fence.thinNudgeMs) % 2 == 1 then return end
    if not Fence.drivesBody(shell) then return end
    local state = frameState or actionState(shell)
    if isGrounded(shell, state) or state == "falling"
            or string.sub(state, 1, 5) == "climb" then return end
    local animations = ProjectALife.Animations
    if animations and animations.blocksLocomotion
            and animations.blocksLocomotion(shell) then return end
    local square = shell:getCurrentSquare()
    if square == nil then return end
    local moving = square:getMovingObjects()
    if moving == nil then return end
    local sx, sy = shell:getX(), shell:getY()
    if paceOk and type(current) == "table"
            and Fence.laneYield(shell, current, square, sx, sy, paceNow) then return end

    if type(isClient) == "function" and isClient() == true
            and type(shell.isMoving) == "function" and shell:isMoving() == true then return end

    if paceOk and type(current) == "table" then
        if current.ProjectALifePathActive == true then
            local markX = tonumber(current.ProjectALifeNudgeX)
            local markY = tonumber(current.ProjectALifeNudgeY)
            local gapX, gapY = sx - (markX or sx), sy - (markY or sy)
            if markX == nil or markY == nil
                    or gapX * gapX + gapY * gapY > 0.01 then
                current.ProjectALifeNudgeX = sx
                current.ProjectALifeNudgeY = sy
                current.ProjectALifeNudgeSinceMs = paceNow
                return
            end
            local wedgedSince = tonumber(current.ProjectALifeNudgeSinceMs)
            if wedgedSince == nil then
                current.ProjectALifeNudgeSinceMs = paceNow
                return
            end
            if paceNow - wedgedSince < 600 then return end
        else
            current.ProjectALifeNudgeX = nil
            current.ProjectALifeNudgeY = nil
            current.ProjectALifeNudgeSinceMs = nil
        end
    end
    local pushX, pushY, crowd = 0, 0, 0
    for index = 0, moving:size() - 1 do
        local body = moving:get(index)
        if body ~= nil and body ~= shell and Fence.isActorBody(body) then
            local dx, dy = sx - body:getX(), sy - body:getY()
            local flat = dx * dx + dy * dy
            if flat < 0.49 then
                if flat < 0.0004 then

                    local angle = Fence.uidSeed(shell) * 0.0648
                    dx, dy = math.cos(angle), math.sin(angle)
                    flat = 1
                end
                local length = math.sqrt(flat)
                pushX = pushX + dx / length
                pushY = pushY + dy / length
                crowd = crowd + 1
            end
        end
    end
    if crowd == 0 then return end
    local length = math.sqrt(pushX * pushX + pushY * pushY)
    if length < 0.001 then return end
    local nx = sx + pushX / length * Fence.crowd.step
    local ny = sy + pushY / length * Fence.crowd.step
    if not Fence.stepClear(shell, square, sx, sy, nx, ny) then return end
    if not Fence.spendWrite(paceNow, Fence.crowd.laneReserve) then return end
    Fence.moveBody(shell, nx, ny, "AIFence.crowdNudge")
    Fence.metrics.crowdNudges = (Fence.metrics.crowdNudges or 0) + 1
end

Fence.crowd = {
    step = 0.05,
    contact = 0.54,
    laneMargin = 0.30,
    lookaheadS = 1.3,
    runSpeed = 2.4,
    maxSpeed = 40,
    yieldStep = 0.12,
    yieldMax = 1.2,
    returnStep = 0.06,
    returnDelayMs = 1200,
    returnGiveUpMs = 15000,

    bodyGap = 0.60,

    budget = 12,
    laneReserve = 4,
    windowMs = 100,
    sampleMs = 100,
    pruneSamples = 50,

    rootedPoses = { sit_ground = true, sit_bench = true, fish_wait = true, fish_cast = true, fish_pull = true,
        fish_strike = true, fish_catch = true, refuel_pour = true, refuel_fill = true,
        ready_down_mid_handgun = true, ready_down_deep_handgun = true, ready_down_mid_rifle = true, ready_down_deep_rifle = true,
        play_guitar = true, sit_down = true, sit_up = true,
        search_low = true, search_mid = true, search_high = true, forage = true, farm_tend = true,
        board_up = true, surrender = true, stop = true,
        heal_bandage = true, heal_arm = true, heal_body = true, heal_head = true,
        open_window = true, pick_lock = true,
        ready_melee = true, ready_melee_2h = true, ready_spear = true, ready_handgun = true,
        ready_rifle = true, ready_kneel = true, ready_cover_rifle = true, ready_cover_handgun = true,
        drag_lie = true, drag_writhe = true, drag_body = true, drag_carry = true, warm_hands = true,
        drag_grab = true, bed_asleep = true, bed_awake = true, sit_wall = true, doze_sit = true, feed_knees = true },
}
Fence.crowdWindow = { atMs = nil, writes = 0 }
Fence.people = { atMs = nil, sample = 0, prunedAt = 0, count = 0, runners = 0,
    list = {}, byPlayer = {}, stale = {} }

function Fence.drivesBody(shell)
    if Fence.callShell ~= nil then return not Fence.callSide().server and Fence.authorityFor(shell) == true end
    if type(isServer) == "function" and isServer() == true then return false end
    return Fence.authorityFor(shell) == true
end

function Fence.spendWrite(now, reserve)
    now = tonumber(now) or nowMs()
    local window, crowd = Fence.crowdWindow, Fence.crowd
    if window.atMs == nil or now < window.atMs or now - window.atMs >= crowd.windowMs then
        window.atMs, window.writes = now, 0
    end
    if window.writes >= crowd.budget - (tonumber(reserve) or 0) then
        Fence.metrics.crowdBudgetSkips = (Fence.metrics.crowdBudgetSkips or 0) + 1
        return false
    end
    window.writes = window.writes + 1
    return true
end

function Fence.inTransit(shell, square)
    local z = type(shell.getZ) == "function" and tonumber(shell:getZ()) or nil
    if z ~= nil and math.abs(z - math.floor(z + 0.5)) > 0.08 then return true end
    return square ~= nil and type(square.HasStairs) == "function" and square:HasStairs() == true
end

function Fence.stepClear(shell, square, sx, sy, nx, ny)
    if Fence.inTransit(shell, square) then return false end
    local fx, fy, tx, ty = math.floor(sx), math.floor(sy), math.floor(nx), math.floor(ny)
    if fx == tx and fy == ty then return true end
    local cell = type(getCell) == "function" and getCell() or nil
    if cell == nil then return false end
    local z = shell:getZ()
    local landing = cell:getGridSquare(tx, ty, z)
    if landing == nil then return false end
    if landing:isFree(false) ~= true then return false end
    if type(landing.HasStairs) == "function" and landing:HasStairs() == true then return false end
    local blocked = square:isBlockedTo(landing) == true or square:isHoppableTo(landing) == true
    if not blocked and fx ~= tx and fy ~= ty then
        local sideX = cell:getGridSquare(tx, fy, z)
        local sideY = cell:getGridSquare(fx, ty, z)
        blocked = sideX == nil or sideY == nil
            or square:isBlockedTo(sideX) == true or square:isBlockedTo(sideY) == true
            or sideX:isBlockedTo(landing) == true or sideY:isBlockedTo(landing) == true
            or square:isHoppableTo(sideX) == true or square:isHoppableTo(sideY) == true
            or sideX:isHoppableTo(landing) == true or sideY:isHoppableTo(landing) == true
    end
    return not blocked
end

function Fence.moveBody(shell, nx, ny, by)
    local rubber = Fence.rubber
    if rubber ~= nil then
        nx, ny = rubber.admit(shell, by, nx, ny)
        if nx == nil then return false end
    end
    local box = ProjectALife.BlackBox
    if box ~= nil and box.enabled == true and type(box.noteWrite) == "function" then
        pcall(box.noteWrite, shell, by or "AIFence.moveBody", nx, ny, shell:getZ())
    end
    shell:setX(nx)
    shell:setY(ny)
    if type(shell.setNextX) == "function" then shell:setNextX(nx) end
    if type(shell.setNextY) == "function" then shell:setNextY(ny) end
    return true
end

function Fence.uidSeed(shell)
    local seed = 0
    local data = shell:getModData()
    local uid = type(data) == "table" and tostring(data.ProjectALifeUID or "") or ""
    for position = 1, #uid do
        seed = (seed * 31 + string.byte(uid, position)) % 97
    end
    return seed
end

function Fence.uidSide(current)
    local uid = tostring(current.ProjectALifeUID or "")
    if #uid > 0 and string.byte(uid, #uid) % 2 == 1 then return -1 end
    return 1
end

function Fence.samplePeople(now)
    local people, crowd = Fence.people, Fence.crowd
    now = tonumber(now) or nowMs()
    if people.atMs ~= nil and now >= people.atMs and now - people.atMs < crowd.sampleMs then return people end
    local dt = nil
    if people.atMs ~= nil and now > people.atMs and now - people.atMs <= 1000 then
        dt = (now - people.atMs) / 1000
    end
    people.atMs, people.count, people.runners = now, 0, 0
    people.seated = 0
    people.sample = people.sample + 1
    if type(getSpecificPlayer) == "function" then
        for index = 0, 3 do Fence.notePerson(getSpecificPlayer(index), dt) end
    end

    if type(isClient) == "function" and isClient() == true and type(getOnlinePlayers) == "function" then
        local online = getOnlinePlayers()
        if online ~= nil and type(online.size) == "function" and type(online.get) == "function" then
            for index = 0, online:size() - 1 do Fence.notePerson(online:get(index), dt) end
        end
    end
    if people.sample - people.prunedAt >= crowd.pruneSamples then Fence.prunePeople() end
    return people
end

function Fence.notePerson(player, dt)
    if player == nil or type(player.getX) ~= "function" or type(player.getCurrentSquare) ~= "function" then return end
    local people = Fence.people
    local mark = people.byPlayer[player]
    if mark ~= nil and mark.sample == people.sample then return end
    if type(player.isDead) == "function" and player:isDead() == true then return end
    if type(player.isGhostMode) == "function" and player:isGhostMode() == true then return end
    if type(player.isInvisible) == "function" and player:isInvisible() == true then return end
    if type(player.getVehicle) == "function" and player:getVehicle() ~= nil then return end
    if player:getCurrentSquare() == nil then return end
    local x, y, z = player:getX(), player:getY(), player:getZ()
    local speed, ux, uy = 0, 0, 0
    if mark == nil then
        mark = {}
        people.byPlayer[player] = mark
    elseif dt ~= nil and mark.sample == people.sample - 1 then
        local dx, dy = x - mark.x, y - mark.y
        local length = math.sqrt(dx * dx + dy * dy)
        if length > 0.0001 then speed, ux, uy = length / dt, dx / length, dy / length end
    end
    mark.x, mark.y, mark.sample = x, y, people.sample
    if speed > Fence.crowd.maxSpeed then speed = 0 end
    people.count = people.count + 1
    local entry = people.list[people.count]
    if entry == nil then
        entry = {}
        people.list[people.count] = entry
    end
    entry.x, entry.y, entry.z, entry.speed, entry.ux, entry.uy = x, y, z, speed, ux, uy
    entry.running = speed >= Fence.crowd.runSpeed
    if entry.running then people.runners = people.runners + 1 end
    entry.player = player
    entry.cx, entry.cy = Fence.seatOf(player, x, y)
    if entry.cx ~= nil then people.seated = (people.seated or 0) + 1 end
end

function Fence.prunePeople()
    local people = Fence.people
    local stale, count = people.stale, 0
    for player, mark in pairs(people.byPlayer) do
        if mark.sample < people.sample - Fence.crowd.pruneSamples then
            count = count + 1
            stale[count] = player
        end
    end
    for index = 1, count do
        people.byPlayer[stale[index]] = nil
        stale[index] = nil
    end
    people.prunedAt = people.sample
end

function Fence.personNear(people, x, y, z, skip)
    local reach = Fence.crowd.contact * Fence.crowd.contact
    for index = 1, people.count do
        local person = people.list[index]
        if person ~= skip and math.abs(person.z - z) <= 0.3 then
            local dx, dy = person.x - x, person.y - y
            if dx * dx + dy * dy < reach then return true end
        end
    end
    return false
end

function Fence.bodyNear(shell, nx, ny, sx, sy)
    local cell = type(getCell) == "function" and getCell() or nil
    if cell == nil then return nil end
    local gap, z = Fence.crowd.bodyGap, shell:getZ()
    local reach = gap * gap
    for x = math.floor(nx - gap), math.floor(nx + gap) do
        for y = math.floor(ny - gap), math.floor(ny + gap) do
            local square = cell:getGridSquare(x, y, z)
            local moving = square ~= nil and square:getMovingObjects() or nil
            if moving ~= nil then
                for index = 0, moving:size() - 1 do
                    local body = moving:get(index)
                    if body ~= nil and body ~= shell and type(body.isZombie) == "function" and body:isZombie() == true
                            and not (type(body.isDead) == "function" and body:isDead() == true) then
                        local bx, by = body:getX(), body:getY()
                        local dx, dy = bx - nx, by - ny
                        local flat = dx * dx + dy * dy
                        if flat < reach then
                            local ox, oy = bx - sx, by - sy
                            if flat < ox * ox + oy * oy - 1e-6 then return body end
                        end
                    end
                end
            end
        end
    end
    return nil
end

function Fence.shoveMate(mate, vx, vy, now, people, runner)
    if not Fence.isActorBody(mate) or not Fence.drivesBody(mate) then return false end
    local data = mate:getModData()
    local phase = tostring(data.ProjectALifeCombatPhase or "idle")
    if (phase ~= "idle" and phase ~= "" and phase ~= "aborted") or data.ProjectALifePathActive == true
            or (type(mate.isMoving) == "function" and mate:isMoving() == true) then return false end
    local state = actionState(mate)
    if isGrounded(mate, state) or state == "falling" or string.sub(state, 1, 5) == "climb" then return false end
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.current) == "table" then
        local pose = animations.current[mate]
        if pose ~= nil and Fence.crowd.rootedPoses[pose] == true then return false end
    end
    local square = mate:getCurrentSquare()
    if square == nil then return false end
    local crowd = Fence.crowd
    local mx, my = mate:getX(), mate:getY()
    local tx, ty = mx + vx, my + vy
    local ax, ay = tonumber(data.ProjectALifeYieldX), tonumber(data.ProjectALifeYieldY)
    if ax == nil or ay == nil then ax, ay = mx, my end
    local ox, oy = tx - ax, ty - ay
    if ox * ox + oy * oy > crowd.yieldMax * crowd.yieldMax
            or Fence.personNear(people, tx, ty, mate:getZ(), runner)
            or Fence.bodyNear(mate, tx, ty, mx, my) ~= nil
            or not Fence.stepClear(mate, square, mx, my, tx, ty) then return false end
    if not Fence.spendWrite(now) then return false end
    data.ProjectALifeYieldX, data.ProjectALifeYieldY, data.ProjectALifeYieldAtMs = ax, ay, now
    Fence.moveBody(mate, tx, ty, "AIFence.shoveMate")
    Fence.metrics.laneShoves = (Fence.metrics.laneShoves or 0) + 1
    return true
end

function Fence.dropYield(current)
    if current.ProjectALifeYieldX == nil and current.ProjectALifeYieldAtMs == nil then return end
    current.ProjectALifeYieldX, current.ProjectALifeYieldY, current.ProjectALifeYieldAtMs = nil, nil, nil
end

function Fence.laneYield(shell, current, square, sx, sy, now)
    local phase = tostring(current.ProjectALifeCombatPhase or "idle")
    if (phase ~= "idle" and phase ~= "" and phase ~= "aborted")
            or current.ProjectALifePathActive == true
            or (type(shell.isMoving) == "function" and shell:isMoving() == true) then
        Fence.dropYield(current)
        return false
    end
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.current) == "table" then
        local pose = animations.current[shell]
        if pose ~= nil and Fence.crowd.rootedPoses[pose] == true then return false end
    end
    now = tonumber(now) or nowMs()
    local people = Fence.samplePeople(now)
    if people.runners > 0 then
        local stepped = Fence.laneStep(shell, current, square, sx, sy, now, people)
        if stepped ~= nil then return stepped end
    end
    return Fence.yieldReturn(shell, current, square, sx, sy, now, people)
end

function Fence.laneStep(shell, current, square, sx, sy, now, people)
    local crowd = Fence.crowd
    local clear = crowd.contact + crowd.laneMargin
    local sz = shell:getZ()
    local ax, ay = tonumber(current.ProjectALifeYieldX), tonumber(current.ProjectALifeYieldY)
    local held = false
    for index = 1, people.count do
        local runner = people.list[index]
        if runner.running == true and math.abs(runner.z - sz) <= 0.3 then
            local reach = runner.speed * crowd.lookaheadS
            local rx, ry = sx - runner.x, sy - runner.y
            local along = rx * runner.ux + ry * runner.uy
            local lateral = ry * runner.ux - rx * runner.uy
            if along > -crowd.contact and along < reach and math.abs(lateral) < clear then
                return Fence.stepAside(shell, current, square, sx, sy, now, people, runner, lateral)
            end
            if ax ~= nil and ay ~= nil then
                rx, ry = ax - runner.x, ay - runner.y
                along = rx * runner.ux + ry * runner.uy
                lateral = ry * runner.ux - rx * runner.uy
                if along > -crowd.contact and along < reach and math.abs(lateral) < clear then held = true end
            end
        end
    end
    if held then
        current.ProjectALifeYieldAtMs = now
        return false
    end
    return nil
end

function Fence.stepAside(shell, current, square, sx, sy, now, people, runner, lateral)
    local crowd = Fence.crowd
    current.ProjectALifeYieldAtMs = now
    local ax, ay = tonumber(current.ProjectALifeYieldX), tonumber(current.ProjectALifeYieldY)
    if ax == nil or ay == nil then
        ax, ay = sx, sy
        current.ProjectALifeYieldX, current.ProjectALifeYieldY = sx, sy
    end
    local side = 1
    if lateral < 0 then side = -1 end
    if math.abs(lateral) < 0.02 then side = Fence.uidSide(current) end
    local step = math.min(crowd.yieldStep, crowd.contact + crowd.laneMargin - math.abs(lateral))
    local sz = shell:getZ()
    for attempt = 1, 2 do
        local nx = sx - runner.uy * side * step
        local ny = sy + runner.ux * side * step
        local ox, oy = nx - ax, ny - ay
        if ox * ox + oy * oy <= crowd.yieldMax * crowd.yieldMax
                and not Fence.personNear(people, nx, ny, sz, runner)
                and Fence.stepClear(shell, square, sx, sy, nx, ny) then
            local mate = Fence.bodyNear(shell, nx, ny, sx, sy)
            if mate ~= nil and Fence.shoveMate(mate, nx - sx, ny - sy, now, people, runner) then
                mate = Fence.bodyNear(shell, nx, ny, sx, sy)
            end
            if mate == nil then
                if not Fence.spendWrite(now) then return true end
                Fence.moveBody(shell, nx, ny, "AIFence.stepAside")
                Fence.metrics.laneYields = (Fence.metrics.laneYields or 0) + 1
                return true
            end
        end
        if attempt == 1 and math.abs(lateral) >= 0.1 then break end
        side = -side
    end
    Fence.metrics.laneBlocked = (Fence.metrics.laneBlocked or 0) + 1
    return false
end

function Fence.yieldReturn(shell, current, square, sx, sy, now, people)
    local ax, ay = tonumber(current.ProjectALifeYieldX), tonumber(current.ProjectALifeYieldY)
    if ax == nil or ay == nil then return false end
    local crowd = Fence.crowd
    local since = tonumber(current.ProjectALifeYieldAtMs)
    if since == nil or now < since then
        current.ProjectALifeYieldAtMs = now
        return false
    end
    if now - since < crowd.returnDelayMs then return false end
    if now - since > crowd.returnGiveUpMs then
        Fence.dropYield(current)
        return false
    end
    local dx, dy = ax - sx, ay - sy
    local gap = math.sqrt(dx * dx + dy * dy)
    if gap < 0.001 then
        Fence.dropYield(current)
        return false
    end
    local nx, ny = ax, ay
    if gap > crowd.returnStep then
        nx, ny = sx + dx / gap * crowd.returnStep, sy + dy / gap * crowd.returnStep
    end
    if Fence.personNear(people, nx, ny, shell:getZ(), nil)
            or Fence.bodyNear(shell, nx, ny, sx, sy) ~= nil
            or not Fence.stepClear(shell, square, sx, sy, nx, ny) then return false end
    if not Fence.spendWrite(now) then return true end
    Fence.moveBody(shell, nx, ny, "AIFence.yieldReturn")
    Fence.metrics.laneReturns = (Fence.metrics.laneReturns or 0) + 1
    if gap <= crowd.returnStep then Fence.dropYield(current) end
    return true
end

function Fence.climbSelfHeal(shell, current, paceNow, blackBox, frameState)
    local state = frameState or actionState(shell)
    if state == "climbfence" or state == "climbwindow" then
        local since = tonumber(current.ProjectALifeClimbSinceMs)
        if state == "climbfence" and Fence.dropGuard(shell, current, paceNow, blackBox, state, since) then return end
        if since == nil then
            current.ProjectALifeClimbSinceMs = paceNow
        elseif paceNow - since > 5000 then

            pcall(function()
                shell:setVariable("ClimbFenceStarted", true)
                shell:setVariable("ClimbFenceFinished", true)
                shell:setVariable("ClimbWindowStarted", true)
                shell:setVariable("ClimbWindowFinished", true)
                shell:setVariable("ClimbingFence", false)
            end)
            current.ProjectALifeClimbSinceMs = nil

            current.ProjectALifeClimbCutAtMs = paceNow
            Fence.endWedgedClimb(shell, state)
            if blackBox ~= nil and blackBox.enabled == true then
                pcall(blackBox.note, shell, "self-heal", "wedged " .. state)
            end
        end
    else
        current.ProjectALifeClimbSinceMs = nil
    end
end

Fence.dropWindowMs = 1500

function Fence.dropAhead(shell)
    local z = type(shell.getZ) == "function" and tonumber(shell:getZ()) or nil
    if z == nil or math.floor(z) < 1 then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal == nil or type(traversal.nativeLanding) ~= "function" or type(traversal.dropLanding) ~= "function" then
        return false
    end
    local ok, landing, _, known = pcall(traversal.nativeLanding, shell)
    if not ok or known ~= true then return false end
    if landing == nil then return true end
    return traversal.dropLanding(landing) == true
end

function Fence.dropAllowed(shell)
    local traversal = ProjectALife.ObstacleTraversal
    return traversal ~= nil and type(traversal.dropExempt) == "function" and traversal.dropExempt(shell) == true
end

function Fence.dropGuard(shell, current, paceNow, blackBox, state, since)
    if since ~= nil and paceNow - since > Fence.dropWindowMs then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal == nil or type(traversal.dropRow) ~= "function" or not traversal.dropRow("drop_guard_owner") then
        return false
    end
    if not Fence.authorityFor(shell) or not Fence.dropAhead(shell) or Fence.dropAllowed(shell) then return false end
    local cutAt = tonumber(current.ProjectALifeClimbCutAtMs)
    if cutAt ~= nil and math.abs(paceNow - cutAt) < 1000 then return true end
    local edgeKey =type(traversal.dropEdgeKey) == "function" and traversal.dropEdgeKey(shell) or nil
    pcall(function()
        shell:setVariable("ClimbFenceStarted", true)
        shell:setVariable("ClimbFenceFinished", true)
        shell:setVariable("ClimbWindowStarted", true)
        shell:setVariable("ClimbWindowFinished", true)
        shell:setVariable("ClimbingFence", false)
    end)
    current.ProjectALifeClimbSinceMs = nil
    current.ProjectALifeClimbCutAtMs = paceNow
    current.ProjectALifeDropRefusedAtMs = paceNow
    Fence.endWedgedClimb(shell, state)
    if type(traversal.dropFinish) == "function" then traversal.dropFinish(shell, edgeKey, paceNow) end
    if edgeKey ~= nil and type(traversal.askReplan) == "function" then traversal.askReplan(shell, edgeKey, paceNow) end
    Fence.metrics.dropCuts = (Fence.metrics.dropCuts or 0) + 1
    return true
end

function Fence.endWedgedClimb(shell, state)
    local traversal = ProjectALife.ObstacleTraversal
    local via = "cancel"
    if traversal ~= nil and type(traversal.abortClip) == "function" then
        local ok, ended = pcall(traversal.abortClip, shell, "climb_self_heal")
        if ok and ended ~= false then via = "abort" end
    end
    if via == "cancel" then Fence.cancelWedgedClimb(shell, traversal) end

    if not Fence.ragdolling(shell, state) and type(shell.setOnFloor) == "function" then
        pcall(shell.setOnFloor, shell, false)
    end
    if type(shell.setCrawler) == "function" then pcall(shell.setCrawler, shell, false) end
    return via
end

function Fence.cancelWedgedClimb(shell, traversal)
    if traversal ~= nil and type(traversal.cancel) == "function" then pcall(traversal.cancel, shell, "climb_heal_cancel") end
    if ZombieIdleState ~= nil and type(shell.changeState) == "function" then
        pcall(shell.changeState, shell, ZombieIdleState.instance())
    end
    if traversal ~= nil and type(traversal.releaseClimbAction) == "function" then
        pcall(traversal.releaseClimbAction, shell, true, true)
    end
    if type(shell.resetModelNextFrame) == "function" then pcall(shell.resetModelNextFrame, shell) end
end

function Fence.faceHeardSound(shell, current, paceNow, frameState)
    local investigation = ProjectALife.Investigation
    if not Fence.authorityFor(shell) or investigation == nil
            or type(investigation.facingFor) ~= "function" then
        return
    end
    local phase = tostring(current.ProjectALifeCombatPhase or "idle")
    if phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return end
    if current.ProjectALifePathActive == true or Fence.traverseLocked(shell, frameState) then return end
    if paceNow < (tonumber(current.ProjectALifeNextFaceAtMs) or 0) then return end
    if Fence.faceHeardRefused(shell, current) then return end
    local mark = investigation.facingFor(shell:getX(), shell:getY(), paceNow)
    if mark == nil then
        if Fence.perf.p16 == true then current.ProjectALifeNextFaceAtMs = paceNow + Fence.faceRetryMs end
        return
    end
    current.ProjectALifeNextFaceAtMs = paceNow + 1200

    if math.abs(mark.x - shell:getX()) < 0.5 and math.abs(mark.y - shell:getY()) < 0.5 then return end
    shell:faceLocationF(mark.x, mark.y)
end

Fence.strafeMotions = setmetatable({}, { __mode = "k" })
Fence.strafeMotionMin = 0.004
Fence.strafeMotionKeep = 0.6
Fence.strafeMotionStaleMs = 400

function Fence.strafeMotion(shell, last, x, y)
    if last == nil then
        Fence.strafeMotions[shell] = nil
        return nil, nil
    end
    local dx, dy = x - last.x, y - last.y
    local now = nowMs()
    local seen = Fence.strafeMotions[shell]
    if seen ~= nil and (now < seen.atMs or now - seen.atMs > Fence.strafeMotionStaleMs) then seen = nil end
    if seen ~= nil then
        local keep = Fence.strafeMotionKeep
        dx, dy = seen.x * keep + dx * (1 - keep), seen.y * keep + dy * (1 - keep)
    end
    if seen == nil then
        seen = { x = dx, y = dy, atMs = now }
        Fence.strafeMotions[shell] = seen
    else
        seen.x, seen.y, seen.atMs = dx, dy, now
    end
    if math.sqrt(dx * dx + dy * dy) < Fence.strafeMotionMin then return nil, nil end
    return dx, dy
end

Fence.footworkKeepCosine = 0.82

function Fence.footworkLive(shell, current, stamp)
    local untilMs = tonumber(current.ProjectALifeFootworkUntilMs)
    if untilMs == nil then return false end
    if (stamp or nowMs()) >= untilMs then
        current.ProjectALifeFootworkUntilMs = nil
        return false
    end
    local carry = current.ProjectALifeWeaponClass
    if carry == "rifle" or carry == "handgun" then return false end
    if tostring(current.ProjectALifeCombatPhase or "") ~= "kite" then return false end
    return Fence.drivesBody(shell) == true
end

function Fence.footworkNote(shell, current, aimX, aimY)
    local x, y = shell:getX(), shell:getY()
    local forward = shell:getForwardDirection()
    local fx, fy = forward:getX(), forward:getY()
    local dx, dy = aimX - x, aimY - y
    local length, facing = math.sqrt(dx * dx + dy * dy), math.sqrt(fx * fx + fy * fy)
    current.ProjectALifeFootworkTicks = (tonumber(current.ProjectALifeFootworkTicks) or 0) + 1
    if length > 0.001 and facing > 0.001 and (fx * dx + fy * dy) / (length * facing) >= Fence.footworkKeepCosine then
        current.ProjectALifeFootworkKept = (tonumber(current.ProjectALifeFootworkKept) or 0) + 1
    end
end

Fence.strafeWritten = {}
if ProjectALife.LeakSweep ~= nil then ProjectALife.LeakSweep.add(Fence, "strafeWritten") end

function Fence.strafeDue(shell, value, state, stamp)
    local last = Fence.strafeWritten[shell]
    if last == nil then return true end
    if Fence.perf.writes == true and last.value == value and last.state == state then
        local now = stamp or nowMs()
        if now >= last.atMs and now < last.untilMs then return false end
    end
    last.value = nil
    return true
end

function Fence.strafeNote(shell, value, state, stamp)
    if Fence.perf.writes ~= true then return end
    local last = Fence.strafeWritten[shell]
    if last == nil then
        last = {}
        Fence.strafeWritten[shell] = last
    end
    local now = stamp or nowMs()
    last.value, last.state = value, state
    last.atMs, last.untilMs = now, now + Fence.paceRefreshIntervalMs
end

function Fence.strafeForget(shell)
    local last = Fence.strafeWritten[shell]
    if last ~= nil then last.value = nil end
    if Fence.strafeXY ~= nil then Fence.strafeXY[shell] = nil end
end

Fence.strafeHoldMs = 350
Fence.strafeLatch = setmetatable({}, { __mode = "k" })

function Fence.strafeHold(shell, strafe, current, stamp)
    if not Fence.jitterOn() then return strafe end
    local now = stamp or nowMs()
    local latch = Fence.strafeLatch[shell]
    if latch == nil then
        Fence.strafeLatch[shell] = { v = strafe, at = now }
        return strafe
    end
    if latch.v ~= strafe then
        local soft = current.ProjectALifeWeaponHeld == true and current.ProjectALifeWoundLeg ~= true
            and current.ProjectALifePace ~= "run" and current.ProjectALifePace ~= "sprint"
        if soft and now >= latch.at and now - latch.at < Fence.strafeHoldMs then return latch.v end
        latch.v, latch.at = strafe, now
    end
    return strafe
end

Fence.faceTraceMax = 48
Fence.faceTraces = setmetatable({}, { __mode = "k" })
Fence.aimTurnHold = setmetatable({}, { __mode = "k" })
Fence.strafeSides = setmetatable({}, { __mode = "k" })
Fence.aimDeadbandCos = 0.9945
Fence.aimReleaseCos = 0.99966
Fence.externalTurnCos = 0.9986
Fence.strafeSideHoldMs = 350

function Fence.swayOn()
    if Fence.perf.aifence == true then return Fence.perf.sway == true end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("aimsway_fix") == true
end

function Fence.faceNote(shell, source, dx, dy, aimX, aimY, now, err)
    local trace = Fence.faceTraces[shell]
    if trace == nil then
        trace = { n = 0, rows = {} }
        Fence.faceTraces[shell] = trace
    end
    local angle = nil
    if Fence.perf.aifence ~= true then
        angle = math.deg(math.acos(math.max(-1, math.min(1, dx))))
        if dy < 0 then angle = -angle end
    end
    trace.n = trace.n + 1
    local slot = (trace.n - 1) % Fence.faceTraceMax + 1
    local row = trace.rows[slot]
    if row == nil then
        row = {}
        trace.rows[slot] = row
    end
    row.a, row.src, row.x, row.y, row.at = angle, source or "other", aimX, aimY, now
    row.dx, row.dy, row.err = dx, dy, err
end

function Fence.faceTraceLine(shell)
    local trace = Fence.faceTraces[shell]
    if trace == nil or trace.n < 1 then return nil end
    local count = math.min(trace.n, Fence.faceTraceMax)
    local newest = trace.rows[(trace.n - 1) % Fence.faceTraceMax + 1]
    local parts = {}
    for back = math.min(count, Fence.faceTraceShow or 14) - 1, 0, -1 do
        local row = trace.rows[(trace.n - 1 - back) % Fence.faceTraceMax + 1]
        local errText = row.err ~= nil and ("/" .. math.floor(row.err + 0.5)) or ""
        parts[#parts + 1] = string.format("%d:%s:%.0f@%.1f,%.1f%s", math.floor((row.at or 0) - (newest.at or 0)),
            tostring(row.src), Fence.faceAngle(row), tonumber(row.x) or 0, tonumber(row.y) or 0, errText)
    end
    local tail = Fence.faceTraceTail ~= nil and Fence.faceTraceTail(shell) or ""
    return "n=" .. trace.n .. " age=" .. math.floor(nowMs() - (newest.at or 0)) .. " [" .. table.concat(parts, " ") .. "]" .. tail
end

function Fence.faceRebase(shell, facing, now, pfx, pfy)
    if not Fence.swayOn() then return end
    local ok, fx, fy
    if pfx ~= nil and pfy ~= nil and Fence.perf.aifence == true then
        ok, fx, fy = true, pfx, pfy
    else
        ok, fx, fy = pcall(Fence.forwardXY, shell)
    end
    if not ok then return end
    fx, fy = tonumber(fx) or 0, tonumber(fy) or 0
    local length = math.sqrt(fx * fx + fy * fy)
    if length < 0.001 then return end
    fx, fy = fx / length, fy / length
    if fx * facing.x + fy * facing.y < Fence.externalTurnCos then
        Fence.faceNote(shell, "ext", fx, fy, 0, 0, now)
        facing.x, facing.y = fx, fy
    end
end

Fence.faceOwners = setmetatable({}, { __mode = "k" })
Fence.backFlags = setmetatable({}, { __mode = "k" })
Fence.j2Rows = { owner = "jitter2_owner", back = "jitter2_backwards", aiming = "jitter2_aiming" }
Fence.facePriority = { snap = 3, glance = 2, aim = 1 }
Fence.faceOwnMs = 250
Fence.faceTailMs = 700
Fence.faceHandMs = 1200
Fence.faceSnapGapMs = 800
Fence.faceSnapCos = 0.9397
Fence.faceHeardRefuseMs = 3000
Fence.faceFlipWindowMs = 1000
Fence.faceFlipShowMs = 5000
Fence.faceTraceShow = 14
Fence.faceMetrics = { requests = 0, snaps = 0, swallowed = 0, engine = 0, flips = 0, heard = 0 }

function Fence.j2On(name)
    if Fence.perf.aifence == true then
        local rows = Fence.perf.j2
        return rows ~= nil and rows[name] == true
    end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Fence.j2Rows[name]) == true
end

function Fence.ownerOn()
    return Fence.j2On("owner")
end

function Fence.faceDegrees(cosine)
    return math.deg(math.acos(math.max(-1, math.min(1, cosine))))
end

function Fence.faceEngine(shell)
    local ok, fx, fy = pcall(Fence.forwardXY, shell)
    if not ok then return 0, 0, 0 end
    fx, fy = tonumber(fx) or 0, tonumber(fy) or 0
    local length = math.sqrt(fx * fx + fy * fy)
    if length < 0.01 then return 0, 0, 0 end
    return fx / length, fy / length, length
end

function Fence.faceOwnerBegin(shell, now)
    local own = Fence.faceOwners[shell]
    if own == nil then
        own = {}
        Fence.faceOwners[shell] = own
    end
    if own.phase ~= "own" or now - (own.at or 0) > Fence.faceOwnMs then
        own.fresh = true
        own.turning = false
        own.pend = nil
        own.sgn = nil
    end
    own.phase, own.at = "own", now
    return own
end

function Fence.faceRequest(shell, x, y, kind, now)
    if shell == nil or not Fence.ownerOn() then return false end
    local own = Fence.faceOwners[shell]
    now = nowMs()
    if own == nil then return false end
    if own.phase ~= "own" then
        if own.phase ~= nil then Fence.faceOwners[shell] = nil end
        return false
    end
    if now - (own.at or 0) > Fence.faceOwnMs then return false end
    x, y = tonumber(x), tonumber(y)
    if x == nil or y == nil then return false end
    local m = Fence.faceMetrics
    m.requests = m.requests + 1
    local rank = Fence.facePriority[kind] or 1
    local pend = own.pend
    if pend ~= nil and now - pend.at <= Fence.faceOwnMs and pend.rank > rank then
        m.swallowed = m.swallowed + 1
        return true
    end
    if pend == nil then
        pend = {}
        own.pend = pend
    end
    pend.x, pend.y, pend.kind, pend.rank, pend.at = x, y, kind, rank, now
    return true
end

function Fence.faceDiverted(shell, x, y)
    if shell == nil or Fence.faceOwners[shell] == nil then return false end
    return Fence.faceRequest(shell, x, y, "aim")
end

function Fence.faceSnap(shell, own, pend, now)
    if own.snapAt ~= nil and now >= own.snapAt and now - own.snapAt < Fence.faceSnapGapMs then return false end
    local posOk, x, y = pcall(Fence.positionOf, shell)
    if not posOk then return false end
    local dx, dy = pend.x - x, pend.y - y
    local reach = math.sqrt(dx * dx + dy * dy)
    if reach < 0.05 then return false end
    dx, dy = dx / reach, dy / reach
    local facing = Fence.aimFacing[shell]
    if type(facing) ~= "table" then return false end
    local cosine = dx * facing.x + dy * facing.y
    if cosine >= Fence.faceSnapCos then return false end
    facing.x, facing.y, facing.atMs = dx, dy, now
    own.turning = false
    own.snapAt = now
    own.snaps = (own.snaps or 0) + 1
    Fence.faceMetrics.snaps = Fence.faceMetrics.snaps + 1
    Fence.faceNote(shell, "snap", dx, dy, pend.x, pend.y, now, Fence.faceDegrees(cosine))
    return pcall(Fence.snapDirection, shell, dx, dy) == true
end

function Fence.faceFlip(own, cross, now)
    local sign = 0
    if cross > 0.05 then sign = 1 elseif cross < -0.05 then sign = -1 end
    if sign == 0 then return end
    local last = own.sgn
    own.sgn = sign
    if last == nil or last == sign then return end
    if own.flipAt == nil or now - own.flipAt > Fence.faceFlipWindowMs then
        own.flipAt, own.flipN = now, 0
    end
    own.flipN = own.flipN + 1
    if own.flipN > 2 then
        own.verdictAt = now
        own.flipAt, own.flipN = now, 0
        own.flips = (own.flips or 0) + 1
        Fence.faceMetrics.flips = Fence.faceMetrics.flips + 1
    end
end

function Fence.faceOwn(shell, own, aimX, aimY, state, now, source)
    if Fence.traverseLocked(shell, state) then return false end
    local posOk, x, y = pcall(Fence.positionOf, shell)
    aimX, aimY = tonumber(aimX), tonumber(aimY)
    if not posOk or aimX == nil or aimY == nil then return false end
    local dx, dy = aimX - x, aimY - y
    local reach = math.sqrt(dx * dx + dy * dy)
    if reach < 0.05 then return false end
    dx, dy = dx / reach, dy / reach
    local ex, ey, elen = Fence.faceEngine(shell)
    local facing = Fence.aimFacing[shell]
    if own.fresh == true or type(facing) ~= "table" then
        own.fresh = nil
        if elen > 0 then
            facing = { x = ex, y = ey, atMs = now - 33 }
        else
            facing = { x = dx, y = dy, atMs = now - 33 }
        end
        Fence.aimFacing[shell] = facing
    end
    local cosAim = dx * facing.x + dy * facing.y
    if own.turning == true then
        if cosAim >= Fence.aimReleaseCos then own.turning = false end
    elseif cosAim < Fence.aimDeadbandCos then
        own.turning = true
    end
    if own.turning == true then
        local elapsed = math.max(16, math.min(100, now - (tonumber(facing.atMs) or now)))
        facing.x, facing.y = Fence.turnDirection(facing.x, facing.y, dx, dy,
            Fence.aimTurnRadiansPerSecond * elapsed / 1000)
    end
    facing.atMs = now
    local err = Fence.faceDegrees(dx * facing.x + dy * facing.y)
    local pulled = false
    if elen > 0 then
        Fence.faceFlip(own, ex * dy - ey * dx, now)
        pulled = ex * facing.x + ey * facing.y < Fence.externalTurnCos
    end
    if own.turning ~= true and not pulled then return false end
    if pulled then
        Fence.faceMetrics.engine = Fence.faceMetrics.engine + 1
        if own.turning ~= true or now - (own.engAt or 0) >= 200 then
            own.engAt = now
            own.eng = (own.eng or 0) + 1
            Fence.faceNote(shell, "eng", ex, ey, aimX, aimY, now, err)
        end
    end
    if own.turning == true then Fence.faceNote(shell, source or "aimed", facing.x, facing.y, aimX, aimY, now, err) end
    if shell.setTargetAndCurrentDirection ~= nil and pcall(Fence.snapDirection, shell, facing.x, facing.y) then
        return true
    end
    return pcall(shell.faceLocationF, shell, aimX, aimY) == true
end

function Fence.faceTail(shell, hasAim)
    local own = Fence.faceOwners[shell]
    if own == nil or hasAim then return end
    local now = nowMs()
    local facing = Fence.aimFacing[shell]
    if own.phase == "own" then
        if now - (own.at or 0) > 4 * Fence.faceOwnMs or type(facing) ~= "table" then
            Fence.faceOwners[shell] = nil
            return
        end
        own.phase, own.tailAt = "tail", now
        own.pend = nil
    end
    if type(facing) ~= "table" or own.phase == nil then
        Fence.faceOwners[shell] = nil
        return
    end
    local ex, ey, elen = Fence.faceEngine(shell)
    if own.phase == "tail" then
        if now - own.tailAt < Fence.faceTailMs then
            if elen > 0 and ex * facing.x + ey * facing.y < Fence.externalTurnCos then
                Fence.faceNote(shell, "tail", ex, ey, 0, 0, now)
                pcall(Fence.snapDirection, shell, facing.x, facing.y)
            end
            return
        end
        own.phase, own.handAt = "hand", now
        facing.atMs = now
    end
    if elen == 0 or ex * facing.x + ey * facing.y >= Fence.externalTurnCos or now - (own.handAt or now) > Fence.faceHandMs then
        Fence.faceOwners[shell] = nil
        return
    end
    local elapsed = math.max(16, math.min(100, now - (tonumber(facing.atMs) or now)))
    facing.x, facing.y = Fence.turnDirection(facing.x, facing.y, ex, ey, Fence.aimTurnRadiansPerSecond * elapsed / 1000)
    facing.atMs = now
    Fence.faceNote(shell, "hand", facing.x, facing.y, 0, 0, now)
    pcall(Fence.snapDirection, shell, facing.x, facing.y)
end

function Fence.faceHeardRefused(shell, current)
    if not Fence.ownerOn() then return false end
    local now = nowMs()
    local own = Fence.faceOwners[shell]
    if own ~= nil and own.phase ~= nil and now - (own.at or 0) <= Fence.faceTailMs + Fence.faceHandMs then
        Fence.faceMetrics.heard = Fence.faceMetrics.heard + 1
        return true
    end
    local shot = tonumber(current.ProjectALifeLastShotAtMs)
    if shot ~= nil and now >= shot and now - shot < Fence.faceHeardRefuseMs then
        Fence.faceMetrics.heard = Fence.faceMetrics.heard + 1
        return true
    end
    return false
end

function Fence.backFace(shell, sx, sy)
    local want = false
    if sx ~= nil and sy ~= nil and Fence.j2On("back") then
        want = sy <= -0.55 and math.abs(sy) >= math.abs(sx)
    end
    local had = Fence.backFlags[shell] == true
    if want == had then return end
    if type(shell.setAnimatingBackwards) == "function" then pcall(shell.setAnimatingBackwards, shell, want) end
    Fence.backFlags[shell] = want or nil
end

function Fence.faceTraceTail(shell)
    local own = Fence.faceOwners[shell]
    if own == nil then return "" end
    local text = " own=" .. tostring(own.phase) .. " snaps=" .. (own.snaps or 0) .. " eng=" .. (own.eng or 0)
        .. " flips=" .. (own.flips or 0)
    if own.verdictAt ~= nil and nowMs() - own.verdictAt <= Fence.faceFlipShowMs then text = text .. " FACE_FLIP" end
    return text
end

function Fence.aimFace(shell, aimX, aimY, state, stamp)
    if Fence.ownerOn() then
        local now = nowMs()
        local own = Fence.faceOwnerBegin(shell, now)
        local source = "aimed"
        local pend = own.pend
        if pend ~= nil then
            own.pend = nil
            if now - pend.at <= Fence.faceOwnMs then
                if pend.kind == "snap" and Fence.faceSnap(shell, own, pend, now) then return true end
                aimX, aimY, source = pend.x, pend.y, "req:" .. pend.kind
            end
        end
        return Fence.faceOwn(shell, own, aimX, aimY, state, now, source)
    end
    local px, py, pfx, pfy
    if Fence.swayOn() then
        local posOk, x, y = pcall(Fence.positionOf, shell)
        local fwdOk, fx, fy = pcall(Fence.forwardXY, shell)
        if posOk and fwdOk then px, py, pfx, pfy = x, y, fx, fy end
        aimX, aimY = tonumber(aimX), tonumber(aimY)
        if posOk and fwdOk and aimX ~= nil and aimY ~= nil then
            local dx, dy = aimX - x, aimY - y
            local reach = math.sqrt(dx * dx + dy * dy)
            local length = math.sqrt((tonumber(fx) or 0) ^ 2 + (tonumber(fy) or 0) ^ 2)
            if reach > 0.05 and length > 0.01 then
                local cosine = (dx * fx + dy * fy) / (reach * length)
                if Fence.aimTurnHold[shell] == true then
                    if cosine >= Fence.aimReleaseCos then
                        Fence.aimTurnHold[shell] = nil
                        return false
                    end
                elseif cosine >= Fence.aimDeadbandCos then
                    return false
                else
                    Fence.aimTurnHold[shell] = true
                end
            end
        end
    end
    if Fence.perf.aifence == true then
        return Fence.faceAimPoint(shell, aimX, aimY, stamp, state, "aimed", px, py, pfx, pfy)
    end
    return Fence.faceAimPoint(shell, aimX, aimY, nil, state, "aimed")
end

function Fence.strafeSide(shell, sx, sy, stamp)
    if not Fence.swayOn() then return sx, sy end
    local now = stamp or nowMs()
    local side = 0
    if sx > 0 then side = 1 elseif sx < 0 then side = -1 end
    local held = Fence.strafeSides[shell]
    if held == nil then
        Fence.strafeSides[shell] = { side = side, at = now, sx = sx }
        return sx, sy
    end
    if side ~= held.side then
        if now >= held.at and now - held.at < Fence.strafeSideHoldMs then return held.sx, sy end
        held.side, held.at = side, now
    end
    held.sx = sx
    return sx, sy
end

function Fence.aimedMovement(shell, current, liveActionState, stamp)
    local aimX, aimY = tonumber(current.ProjectALifeAimAtX),
        tonumber(current.ProjectALifeAimAtY)
    local carry = current.ProjectALifeWeaponClass
    local ranged = carry == "rifle" or carry == "handgun"
    local footwork = Fence.footworkLive(shell, current, stamp)
    local traversing = liveActionState == "climbfence"
        or liveActionState == "climbwindow"
    local traversal = ProjectALife.ObstacleTraversal
    if not traversing and traversal ~= nil
            and type(traversal.isBusy) == "function" then
        traversing = traversal.isBusy(shell) == true
    end
    local x, y = shell:getX(), shell:getY()
    local last = Fence.lastPosition[shell]
    local craft = ProjectALife.ModuleStrafe
    local away = ranged and ProjectALife.RetreatGait ~= nil
        and ProjectALife.RetreatGait.away(shell, current, stamp or nowMs())
    local kiteBack = ranged and ProjectALife.CombatKite ~= nil
        and ProjectALife.CombatKite.backStrafe(shell, current, stamp or nowMs())

    local strafe = aimX ~= nil and aimY ~= nil and (ranged or footwork)
        and not away
        and not traversing
        and current.ProjectALifePace ~= "run"
        and current.ProjectALifePace ~= "sprint"
        and (current.ProjectALifeAimWalk == true or footwork)
        and current.ProjectALifeWeaponHeld == true
        and current.ProjectALifeWoundLeg ~= true
        and (footwork or craft == nil or craft.active(current))
    if not strafe and kiteBack and aimX ~= nil and aimY ~= nil and not away and not traversing
            and current.ProjectALifePace ~= "run" and current.ProjectALifePace ~= "sprint"
            and current.ProjectALifeWeaponHeld == true then
        strafe = true
    end
    if aimX ~= nil and aimY ~= nil and not traversing and not away then
        strafe = Fence.strafeHold(shell, strafe, current, stamp)
    end
    if strafe then

        if Fence.j2On("aiming") then
            if not shell:isAiming() then shell:setIsAiming(true) end
        elseif shell:isAiming() then shell:setIsAiming(false) end

        Fence.aimFace(shell, aimX, aimY, liveActionState, stamp)
        if footwork then Fence.footworkNote(shell, current, aimX, aimY) end

        local mx, my = Fence.strafeMotion(shell, last, x, y)
        if mx == nil and current.ProjectALifePathActive == true
                and shell.getPathFindBehavior2 ~= nil then
            local behavior = shell:getPathFindBehavior2()
            if behavior ~= nil and behavior.getTargetX ~= nil then
                mx, my = behavior:getTargetX() - x, behavior:getTargetY() - y
            end
        end
        if mx == nil and last ~= nil then mx, my = x - last.x, y - last.y end
        local sx, sy = 0, 0
        if mx ~= nil then
            local length = math.sqrt(mx * mx + my * my)
            if length > 0.004 then
                mx, my = mx / length, my / length

                local fx, fy = aimX - x, aimY - y
                local facing = math.sqrt(fx * fx + fy * fy)
                if facing > 0.004 then
                    fx, fy = fx / facing, fy / facing
                else
                    local forward = shell:getForwardDirection()
                    fx, fy = forward:getX(), forward:getY()
                end

                sy = mx * fx + my * fy
                sx = mx * -fy + my * fx
                sx, sy = Fence.stableStrafe(sx, sy)
                sx, sy = Fence.strafeSide(shell, sx, sy, stamp)
            end
        end
        Fence.backFace(shell, sx, sy)
        if Fence.strafeDue(shell, "true", liveActionState, stamp) then
            shell:SetVariable("ALifeStrafe", "true")
            Fence.strafeNote(shell, "true", liveActionState, stamp)
        end
        if Fence.perf.aifence == true then
            Fence.strafeAxes(shell, sx, sy, stamp)
        else
            shell:SetVariable("ALifeStrafeX", tostring(sx))
            shell:SetVariable("ALifeStrafeY", tostring(sy))
        end
        if ProjectALife.TactAnim ~= nil then ProjectALife.TactAnim.backstep(shell, sx, sy, stamp) end
    else
        if Fence.faceOwners[shell] ~= nil then Fence.faceTail(shell, aimX ~= nil and aimY ~= nil) end
        if Fence.backFlags[shell] == true then Fence.backFace(shell, nil, nil) end
        if shell:isAiming() then shell:setIsAiming(false) end

        if aimX ~= nil and aimY ~= nil and ranged and not traversing
                and current.ProjectALifeWoundLeg == true
                and current.ProjectALifeAimWalk == true
                and current.ProjectALifeWeaponHeld == true
                and current.ProjectALifePathActive ~= true then
            Fence.faceAimPoint(shell, aimX, aimY, nil, liveActionState, "aimed")
        end
        if Fence.strafeDue(shell, "false", liveActionState, stamp) then
            shell:SetVariable("ALifeStrafe", "false")
            Fence.strafeNote(shell, "false", liveActionState, stamp)
        end
        local tact = ProjectALife.TactAnim
        if tact ~= nil and (Fence.perf.p17 ~= true or Fence.tactHeld(tact, shell)) then tact.backstep(shell, nil, nil, stamp) end
    end
    if last == nil then
        Fence.lastPosition[shell] = { x = x, y = y }
    else
        last.x, last.y = x, y
    end
end

function Fence.tactHeld(tact, shell)
    local states = tact.states
    if type(states) ~= "table" then return true end
    local st = states[shell]
    return st ~= nil and st.dir ~= nil
end

function Fence.walkingFromAim(shell, current)
    if current.ProjectALifePathActive ~= true or shell.getPathFindBehavior2 == nil then return false end
    local aimX, aimY = tonumber(current.ProjectALifeAimAtX), tonumber(current.ProjectALifeAimAtY)
    if aimX == nil or aimY == nil then return false end
    local ok, away = pcall(function()
        local behavior = shell:getPathFindBehavior2()
        if behavior == nil or behavior.getTargetX == nil then return false end
        local x, y = shell:getX(), shell:getY()
        local mx, my = behavior:getTargetX() - x, behavior:getTargetY() - y
        local fx, fy = aimX - x, aimY - y
        local ml, fl = math.sqrt(mx * mx + my * my), math.sqrt(fx * fx + fy * fy)
        if ml < 1 or fl < 0.5 then return false end
        return (mx * fx + my * fy) / (ml * fl) < -0.3
    end)
    return ok and away == true
end

function Fence.restampWeaponPose(shell, current)

    local held = current.ProjectALifeWeaponHeld == true
    shell:SetVariable("ALifeWeaponHeld", held and "true" or "false")
    local carry = current.ProjectALifeWeaponClass

    local settings = ProjectALife.BehaviorSettings
    local guardWalk = type(settings) == "table" and type(settings.combat) == "table"
        and settings.combat.meleeGuardWalk ~= false
    local aimWalk = (current.ProjectALifeAimWalk == true
            or (ProjectALife.CombatKite ~= nil and ProjectALife.CombatKite.backStrafe(shell, current, nowMs())))
        and current.ProjectALifePace ~= "run" and current.ProjectALifePace ~= "sprint"
        and (carry == "rifle" or carry == "handgun" or (guardWalk and (carry == "melee" or carry == "spear")))
    if aimWalk and (carry == "melee" or carry == "spear") and Fence.walkingFromAim(shell, current) then
        aimWalk = false
    end
    if aimWalk and ProjectALife.RetreatGait ~= nil and ProjectALife.RetreatGait.held(current, nowMs()) then
        aimWalk = false
    end
    shell:SetVariable("ALifeAimWalk", aimWalk and "true" or "false")
    local animations = ProjectALife.Animations
    local arms = Fence.armsToken(animations ~= nil and type(animations.weaponClassOf) == "function"
        and animations.weaponClassOf(current) or carry)
    if arms ~= nil then shell:SetVariable("ALifeArms", arms) end
    shell:SetVariable("ALifeSmg", current.ProjectALifeSmg == true and "true" or "false")
    local grip = current.ProjectALifeGrip
    if type(grip) == "string" and grip ~= "" then
        shell:SetVariable("ALifeGrip", grip)
    end

    shell:SetVariable("ALifeCombatSpeed",
        tostring(Fence.combatSpeedFor(grip, carry)))
end

function Fence.nativeWatchdog(shell, frameState)
    local state = frameState or actionState(shell)
    local limits = Fence.stuckLimits

    local prone = isGrounded(shell, state)
    if prone then

        pcall(shell.setHideWeaponModel, shell, false)

        local unauthored = Fence.proneSinceMs[shell] == nil
            and not Fence.heldDown(shell, nowMs())
        if Fence.airborneRagdoll(shell, state) then

        elseif unauthored and not Fence.shoveLands(shell) then
            beginGetUp(shell, nowMs())
            local blackBox = ProjectALife.BlackBox
            if blackBox ~= nil and blackBox.enabled == true then blackBox.note(shell, "shove", "shrugged") end
        elseif Fence.proneSinceMs[shell] == nil then
            Fence.proneSinceMs[shell] = nowMs()
            Fence.proneFirstMs[shell] = Fence.proneFirstMs[shell] or nowMs()
            releaseGroundPath(shell)
            pcall(function() shell:setUseless(true) end)
        elseif nowMs() - (Fence.proneFirstMs[shell] or nowMs()) >= Fence.downedHardCapMs then
            Fence.proneSinceMs[shell] = nil
            Fence.proneFirstMs[shell] = nil
            pcall(function()
                local data = shell:getModData()
                if type(data) == "table" then
                    data.ProjectALifeDownedUntilMs = nil
                    data.ProjectALifeBleedOutAtMs = nil
                end

                local health = Fence.realHealth(shell)

                local simulation = ProjectALife.ShellSimulation
                local maximum = 1
                if simulation ~= nil and type(simulation.maximumFor) == "function" then
                    maximum = tonumber(simulation.maximumFor(shell)) or 1
                end
                if maximum <= 0 then maximum = 1 end
                local blackBox = ProjectALife.BlackBox
                if Fence.authorityFor(shell) and not shell:isDead() and health <= maximum * 0.10 then
                    local killer = shell
                    local wounds = ProjectALife.Health
                    if wounds ~= nil and type(wounds.lastAttacker) == "table" then
                        killer = wounds.lastAttacker[shell] or shell
                    end
                    if ProjectALife.ShellSimulation ~= nil then ProjectALife.ShellSimulation.setHealth(shell, 0) end
                    shell:Kill(killer)
                    if blackBox ~= nil and blackBox.enabled == true then blackBox.note(shell, "prone-cap", "killed") end
                else
                    beginGetUp(shell, nowMs())
                    if blackBox ~= nil and blackBox.enabled == true then blackBox.note(shell, "prone-cap", "getup") end
                end
            end)
        elseif nowMs() - Fence.proneSinceMs[shell] >= Fence.groundRestMs
                and not Fence.heldDown(shell, nowMs()) then
            Fence.proneSinceMs[shell] = nil
            Fence.proneFirstMs[shell] = nil
            beginGetUp(shell, nowMs())
        end
    else
        Fence.proneSinceMs[shell] = nil
        Fence.proneFirstMs[shell] = nil

        Fence.shoveVerdict[shell] = nil
    end
    local limit = limits[state]
    if limit == nil then
        Fence.stuckSinceMs[shell] = nil
    else
        local since = Fence.stuckSinceMs[shell]
        if since == nil then
            Fence.stuckSinceMs[shell] = nowMs()
        elseif nowMs() - since >= limit then
            Fence.stuckSinceMs[shell] = nil
            if state == "climbfence" or state == "climbwindow" then

                local traversal = ProjectALife.ObstacleTraversal
                if traversal ~= nil and type(traversal.cancel) == "function" then
                    pcall(traversal.cancel, shell, "stuck_climb_state")
                end
                pcall(function()
                    if ZombieIdleState ~= nil then
                        shell:changeState(ZombieIdleState.instance())
                    end
                    shell:setIgnoreMovement(false)
                    shell:setHideWeaponModel(false)
                end)
                if traversal ~= nil and type(traversal.releaseClimbAction) == "function" then
                    pcall(traversal.releaseClimbAction, shell, state == "climbfence", state == "climbwindow")
                end
                return
            end

            if string.sub(state, 1, 11) ~= "hitreaction" then
                shell:setHitReaction("")
            end
            pcall(function() shell:setStaggerBack(false) end)

            if not isGrounded(shell, state) then
                shell:setKnockedDown(false)
                shell:setOnFloor(false)
                shell:setFallOnFront(false)
            end
            shell:setBumpFall(false)
            pcall(function() shell:setBumpStaggered(false) end)
            shell:setBumpDone(true)
            shell:setBumpType("")
            shell:setBumpFallType("")
            pcall(function() shell:setBumpedChr(nil) end)
            if state == "onground" or state == "knockeddown" then

                pcall(function() shell:setCrawler(false) end)
                pcall(function() shell:setBecomeCrawler(false) end)
                pcall(function() shell:setCanWalk(true) end)
                pcall(function()
                    if ZombieIdleState ~= nil then
                        shell:changeState(ZombieIdleState.instance())
                    end
                end)
                pcall(function() shell:resetModelNextFrame() end)
            end
        end
    end
end

function Fence.dropAimFlag(shell)
    if shell:isAiming() then shell:setIsAiming(false) end
end

function Fence.clearSkeleton(shell)
    if shell == nil or shell.isSkeleton == nil or shell.setSkeleton == nil then return false end
    if shell.isDead ~= nil and shell:isDead() then return false end
    local sim = ProjectALife.ShellSimulation
    if sim ~= nil and sim.grappledCorpse ~= nil and sim.grappledCorpse(shell) then return false end
    if not shell:isSkeleton() then return false end
    shell:setSkeleton(false)
    if shell.resetModelNextFrame ~= nil then shell:resetModelNextFrame() end
    return true
end

function Fence.track(shell)
    if shell == nil then return false, "shell_required" end
    local sim = ProjectALife.ShellSimulation
    if sim ~= nil and sim.grappledCorpse ~= nil and sim.grappledCorpse(shell) then return false, "grappled_corpse" end
    if Fence.owned[shell] ~= true then
        Fence.metrics.tracked = Fence.metrics.tracked + 1
        local lab = ProjectALife.AnimationLab
        if lab ~= nil and lab.zombieHooked ~= true and type(lab.watch) == "function" then pcall(lab.watch, shell) end
    end
    Fence.owned[shell] = true

    if Fence.fenced[shell] == nil then
        Fence.fenced[shell] = true
        Fence.metrics.fenced = (Fence.metrics.fenced or 0) + 1
    end
    Fence.rejected[shell] = nil
    Fence.strafeForget(shell)
    markOwned(shell)
    pcall(Fence.clearSkeleton, shell)
    Fence.handsRecheck(shell)
    return Fence.apply(shell)
end

function Fence.armsToken(carry)
    if type(carry) ~= "string" or carry == "" then return nil end
    local animations = ProjectALife.Animations
    if animations == nil or type(animations.armsOf) ~= "function" then return nil end
    return animations.armsOf(carry)
end

function Fence.untrack(shell)
    Fence.reactionRecovery[shell] = nil
    if shell == nil then return false end
    Fence.noteUntrack(shell)
    if Fence.pendingHit[shell] ~= nil then pcall(Fence.settlePlayerHit, shell) end
    if ProjectALife.Campfires ~= nil and type(ProjectALife.Campfires.releaseProtection) == "function" then
        ProjectALife.Campfires.releaseProtection(shell)
    end
    if ProjectALife.ShellSimulation then ProjectALife.ShellSimulation.applied[shell] = nil end
    Fence.owned[shell] = nil
    Fence.rejected[shell] = nil
    Fence.aimFacing[shell] = nil
    Fence.nextTerrainSweepAtMs[shell] = nil
    Fence.terrainSlow[shell] = nil
    for _, name in ipairs({ "voicedShells", "nextVoiceSweepAtMs", "nextTraversalAudioSweepAtMs",
            "nextPaceRefreshAtMs", "reloadBumpSinceMs", "hitAudioPending", "nextHitReactAtMs",

            "pendingHit", "fallShield", "shoving", "proneFirstMs", "shoveVerdict",
            "rustleAt", "silentAtMs", "stunHistory", "roomSweptAt",
            "hitWindowUntilMs", "nextStaggerAtMs", "lastPosition", "strafeMotions", "strafeWritten", "proneSinceMs", "stuckSinceMs",
            "gaitWritten", "beatAtMs", "biteOpen", "gaitFieldMemo", "strafeXY", "voiceClaimDue", "protectTick" }) do
        if Fence[name] then Fence[name][shell] = nil end
    end
    Fence.silentSeq[shell] = nil
    Fence.remoteDownSinceMs[shell] = nil
    if Fence.perf.p16 == true then Fence.dropExtras(shell) end
    Fence.lodForget(shell)

    local blackBox = ProjectALife.BlackBox
    if blackBox ~= nil and type(blackBox.forget) == "function" then
        blackBox.forget(shell)
    elseif blackBox ~= nil then
        blackBox.tracked[shell] = nil
    end

    local presentation = ProjectALife.AnimationClient
    if presentation ~= nil and type(presentation.forget) == "function" then presentation.forget(shell) end

    Fence.lower(shell, "untrack")
    return true
end

Fence.releasedBodies = {}
function Fence.releaseBody(shell, reason)
    if shell == nil then return false end
    return ProjectALife.EquipEventShield.withCleanup(shell, function()
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.forget) == "function" then
        pcall(animations.forget, shell)
    end
    pcall(shell.clearAttachedItems, shell)
    pcall(shell.setSecondaryHandItem, shell, nil)
    pcall(shell.setPrimaryHandItem, shell, nil)
    pcall(Fence.untrack, shell)
    local key = tostring(reason or "unspecified")
    Fence.releasedBodies[key] = (Fence.releasedBodies[key] or 0) + 1
    return true
    end)
end

function Fence.isTracked(shell)
    return shell ~= nil and Fence.owned[shell] == true
end

function Fence.cosmeticStamp(shell)
    local data = shell:getModData()
    if type(data) ~= "table" then return end
    ProjectALife.Animations.migrateHeldBump(shell, data)
    shell:SetVariable("ALifeActor", "true")
    local pace = data.ProjectALifePace
    if pace == "run" or pace == "sprint" or pace == "walk" then
        shell:SetVariable("ALifePace", pace)
    end
    if data.ProjectALifeWeaponHeld ~= nil then
        shell:SetVariable("ALifeWeaponHeld",
            data.ProjectALifeWeaponHeld == true and "true" or "false")
    end
    local animations = ProjectALife.Animations
    local arms = Fence.armsToken(animations ~= nil and animations.weaponClassOf(data) or data.ProjectALifeWeaponClass)
    if arms ~= nil then shell:SetVariable("ALifeArms", arms) end
    shell:SetVariable("ALifeSmg", data.ProjectALifeSmg == true and "true" or "false")
    shell:SetVariable("ALifeAimWalk",
        data.ProjectALifeAimWalk == true and "true" or "false")
    if data.ProjectALifeSneakActive ~= nil then
        shell:SetVariable("ALifeSneak",
            data.ProjectALifeSneakActive == true and "true" or "false")
    end
    if data.ProjectALifeWoundLeg ~= nil then
        local healthSystem = ProjectALife.Health
        local armedLimp = healthSystem ~= nil and type(healthSystem.settings) == "table"
            and healthSystem.settings.limpWithWeapon == true
        shell:SetVariable("ALifeLimp",
            data.ProjectALifeWoundLeg == true
            and (armedLimp or data.ProjectALifeWeaponHeld ~= true) and "true" or "false")
    end
    local animStyle = ProjectALife.AnimStyle
    if animStyle ~= nil then animStyle.stamp(shell, data) end
end

function Fence.applyCosmetic(shell)
    if shell == nil or type(shell.isDead) ~= "function" then return end
    local deadOk, dead = pcall(shell.isDead, shell)
    if not deadOk or dead == true then return end
    Fence.clearFeedingTargets(shell)
    pcall(Fence.cosmeticStamp, shell)
    silenceNativeVoice(shell)
    local outfit = ProjectALife.OutfitSync
    if outfit ~= nil and outfit.keepFlag ~= nil then pcall(outfit.keepFlag, shell) end
end

local function onZombieUpdate(shell)
    if shell == nil then return end

    local simulation = ProjectALife.ShellSimulation
    if simulation and simulation.retireUntilMs ~= nil and simulation.removeRetired(shell) then return end
    if Fence.perf.p13 == true then
        local lab = ProjectALife.AnimationLab
        if lab ~= nil and lab.zombieHooked ~= true and type(lab.active) == "function" and lab.active(shell) then
            pcall(lab.onUpdate, shell)
        end
    end

    if Fence.observersLive ~= true and Fence.owned[shell] ~= true and Fence.rejected[shell] == true then
        if Fence.fenced[shell] ~= nil then Fence.lower(shell, "sweep") end
        return
    end
    local executor = ProjectALife.Executor

    local skip = Fence.observeSkip[shell]
    if skip ~= nil and skip > 0 then
        Fence.observeSkip[shell] = skip - 1
    else
        Fence.observeSkip[shell] = Fence.observeEvery - 1

        if spectatorSide() and ProjectALife.AnimationClient ~= nil
                and type(ProjectALife.AnimationClient.observe) == "function" then
            ProjectALife.AnimationClient.observe(shell)
        end

        if executor ~= nil and executor.started then executor.observe(shell) end
    end

    if Fence.owned[shell] ~= true and Fence.rejected[shell] == true then
        if Fence.fenced[shell] ~= nil then Fence.lower(shell, "sweep") end
        return
    end

    local marks, marked = nil, false
    if Fence.owned[shell] == true then
        local marksOk
        marksOk, marks = pcall(shell.getModData, shell)
        if not marksOk then marks = nil end
        marked = Fence.marksOwned(marks)
    end
    if marked and ProjectALife.ShellSimulation
            and not (executor ~= nil and executor.executes(shell)) then
        ProjectALife.ShellSimulation.drive(shell, Fence.perf.pq == true and marks or nil)
        marked = Fence.marksOwned(marks)
    end
    if Fence.owned[shell] == true and not marked then

        local corpseData = marks
        if corpseData == nil and shell.getModData ~= nil then corpseData = shell:getModData() end
        if type(corpseData) == "table" and corpseData.ProjectALifeCorpseOf ~= nil then
            pcall(Fence.untrack, shell)
            Fence.rejected[shell] = true
            return
        end
        Fence.releaseBody(shell, "recycled")
        Fence.rejected[shell] = true
        return
    end
    if Fence.owned[shell] == true then
        local probe = ProjectALife.Profiler
        local mark = probe ~= nil and Fence.spanOn(probe) and probe.nowMs() or nil
        local footsteps = ProjectALife.NpcFootsteps
        if footsteps ~= nil and type(footsteps.observe) == "function" then footsteps.observe(shell, marks) end
        if Fence.perf.lod == true and Fence.lodHold(shell, marks) then return end
        if Fence.pendingHit[shell] ~= nil then Fence.settlePlayerHit(shell) end
        local lod = ProjectALife.ZombieLod
        if (Fence.perf.budget == true or Fence.perf.budgetCap == true) and Fence.budgetHold(shell, marks) then return end
        if lod ~= nil and lod.skipApply(shell, Fence) then
            if Fence.perf.why == true then Fence.calmNote("lod") end
        elseif not Fence.calmSkip(shell, marks) then
            Fence.apply(shell, marks)
        end
        if mark ~= nil then probe.span("fence_apply", mark); mark = probe.nowMs() end

        local combat = ProjectALife.Combat
        local authority = nil
        if Fence.perf.aifence == true then authority = Fence.authorityFor(shell) == true end
        if combat ~= nil and type(combat.relax) == "function"
                and (Fence.perf.pq ~= true or Fence.relaxDue(combat, shell)) and Fence.authorityMemo(shell, authority) then
            pcall(combat.relax, shell)
        end
        if mark ~= nil then probe.span("fence_relax", mark); mark = probe.nowMs() end
        local governor = ProjectALife.PoseGovernor
        if governor ~= nil and type(governor.tick) == "function" and Fence.authorityMemo(shell, authority)
                and (Fence.perf.pq ~= true or not marked or Fence.poseDue(governor, marks)) then
            if marked and Fence.perf.aifence == true then
                pcall(governor.tick, shell, nil, marks)
            else
                pcall(governor.tick, shell)
            end
        end
        if mark ~= nil then probe.span("fence_pose", mark) end
        return
    end
    if isMarkedOwned(shell) then

        local runtime = ProjectALife.Runtime
        local serverish = type(isServer) ~= "function" or isServer()
            or type(isClient) ~= "function" or not isClient()
        if serverish and (runtime == nil or runtime.started ~= true) then
            return 
        end
        if not serverish then

            Fence.track(shell)
            return
        end

        local sim = ProjectALife.ShellSimulation
        if sim ~= nil and sim.grappledCorpse ~= nil and sim.grappledCorpse(shell) then return end
        if shell.isDead ~= nil then
            local deadOk, alreadyDead = pcall(shell.isDead, shell)
            if deadOk and alreadyDead == true then return end
        end
        local verdict = "track"
        pcall(function()
            local registry = ProjectALife.ActorRegistry
            if registry == nil then return end 
            local data = shell:getModData()
            local uid = data.ProjectALifeUID
            if type(uid) ~= "string" then verdict = "cull" return end

            local bornAt = tonumber(data.ProjectALifeSpawnedAtMs)
            if bornAt ~= nil and nowMs() - bornAt < 6000 then return end
            local actor = (registry.peek or registry.read)(uid)
            if actor == nil then verdict = "cull" return end
            if actor.lifecycle == "dead" then

                if executor ~= nil and executor.recentRemoteDeath ~= nil
                        and actor.generation == tonumber(data.ProjectALifeGeneration)
                        and executor.recentRemoteDeath(shell) == true then
                    return
                end
                if shell:isDead() ~= true then verdict = "cull" end
                return 
            end
            if actor.lifecycle ~= "active" and actor.lifecycle ~= "spawning" then
                verdict = "cull" return
            end
            if actor.generation ~= tonumber(data.ProjectALifeGeneration) then
                verdict = "cull"
            end
        end)
        if verdict == "cull" then

            if type(Fence.untrack) == "function" then
                pcall(Fence.untrack, shell)
            end
            Fence.rejected[shell] = true
            pcall(function()
                if ProjectALife.ShellAdapter ~= nil then
                    ProjectALife.ShellAdapter.cleanupShell(shell)
                else
                    if ProjectALife.Animations ~= nil then ProjectALife.Animations.forget(shell) end
                    shell:removeFromWorld()
                    shell:removeFromSquare()
                end
            end)
            local blackBox = ProjectALife.BlackBox
            if blackBox ~= nil and type(blackBox.metrics) == "table" then
                blackBox.metrics.ghostCulls = (blackBox.metrics.ghostCulls or 0) + 1
            end
            return
        end
        Fence.track(shell)
    else

        Fence.rejected[shell] = true
        if ProjectALife.Animations ~= nil and type(ProjectALife.Animations.forget) == "function" then
            pcall(ProjectALife.Animations.forget, shell)
        end

        local blackBox = ProjectALife.BlackBox
        if blackBox ~= nil and type(blackBox.metrics) == "table" then
            blackBox.metrics.unownedShells = (blackBox.metrics.unownedShells or 0) + 1
        end
    end
end

Fence.playerFire = {

    shots = { rifle = 3.5, pistol = 4.5, shotgun = 2, light = 5, melee = 3, heavy = 2.5,
        shove = 40, stomp = 10.8 },

    lightBelow = 0.8, heavyFrom = 2,

    toughnessMin = 0.5, toughnessMax = 3,

    meleeHead = 1.8, meleeHelmetedHead = 1.4,

    meleeArmourFloor = 0.7,

    shoveFloor = 0.20,

    stompBoot = 2.1, stompBare = 0.8, stompStrengthStep = 0.2,
    stompBaseStrength = 5, stompScaleMin = 0.35, stompScaleMax = 1.5,

    head = 2.2, helmetedHead = 1.6, vest = 0.8,

    blastMs = 80,

    shotgunNear = 5, shotgunFar = 14, shotgunFarFactor = 0.4,

    lift = 1000,
}
Fence.pendingHit = setmetatable({}, { __mode = "k" })

Fence.shoving = setmetatable({}, { __mode = "k" })

Fence.shoveLandsPercent = 20

Fence.shoveVerdict = setmetatable({}, { __mode = "k" })
Fence.shoveShrugWindowMs = 1500

function Fence.shoveKnockdownPercent()
    local behavior = ProjectALife.BehaviorSettings
    local percent
    if type(behavior) == "table" and type(behavior.combat) == "table" then
        percent = tonumber(behavior.combat.shoveKnockdownPercent)
    end
    if percent == nil then percent = tonumber(Fence.shoveLandsPercent) or 20 end
    if percent < 0 then return 0 end
    if percent > 100 then return 100 end
    return percent
end

function Fence.shrugHolds(shell, now)
    local lease = Fence.shoveVerdict[shell]
    return lease ~= nil and lease.landed == false
        and (tonumber(now) or 0) < lease.untilMs
end

function Fence.shoveLands(shell)
    local lease = Fence.shoveVerdict[shell]
    if lease ~= nil then
        if lease.landed == true then return true end
        if nowMs() < lease.untilMs then return false end

        Fence.shoveVerdict[shell] = { landed = true, untilMs = nowMs() }
        return true
    end
    local chance = ProjectALife.ShoveResist.percent(shell, Fence.shoveKnockdownPercent(), nowMs())

    local rolled = 100
    if type(ZombRand) == "function" then rolled = ZombRand(100)
    else rolled = math.random(0, 99) end
    if rolled < chance then
        Fence.shoveVerdict[shell] = { landed = true, untilMs = nowMs() }
        return true
    end
    Fence.shoveVerdict[shell] = { landed = false,
        untilMs = nowMs() + (tonumber(Fence.shoveShrugWindowMs) or 1500) }

    pcall(function()
        local data = shell:getModData()
        if type(data) == "table" then data.ProjectALifeDownedUntilMs = nil end
    end)
    Fence.proneSinceMs[shell] = nil
    Fence.metrics.shovesShrugged = (Fence.metrics.shovesShrugged or 0) + 1
    return false
end

function Fence.fireClass(ammo, fullType)
    ammo, fullType = string.lower(tostring(ammo or "")), string.lower(tostring(fullType or ""))
    if string.find(ammo, "shotgun", 1, true) or string.find(fullType, "shotgun", 1, true) then return "shotgun" end
    for _, mark in ipairs({ "9mm", "45", "38", "44", "pistol", "revolver" }) do
        if string.find(ammo, mark, 1, true) or string.find(fullType, mark, 1, true) then return "pistol" end
    end
    return "rifle"
end

function Fence.meleeClass(weapon)
    local fire, damage = Fence.playerFire, 0
    if weapon ~= nil and weapon.getMaxDamage ~= nil then
        local ok, value = pcall(weapon.getMaxDamage, weapon)
        if ok then damage = tonumber(value) or 0 end
    end
    if damage >= fire.heavyFrom then return "heavy" end
    if damage > 0 and damage < fire.lightBelow then return "light" end
    return "melee"
end

function Fence.soakOf(shell, data)
    local value = type(data) == "table" and tonumber(data.ProjectALifeDamageReduction) or nil
    if value == nil and shell ~= nil and shell.GetVariable ~= nil then
        local ok, raw = pcall(shell.GetVariable, shell, "ALifeDamageReduction")
        if ok then value = tonumber(raw) end
    end
    return math.max(0, math.min(90, value or 0))
end

function Fence.hitShare(class, zone, distance, helmet, vest, rating, soak)
    local fire = Fence.playerFire
    local tuned = ProjectALife.NpcHealth
    if tuned ~= nil and type(tuned.fireFor) == "function" then
        local ok, tuning = pcall(tuned.fireFor, fire)
        if ok and type(tuning) == "table" then fire = tuning end
    end
    local toughness = math.max(fire.toughnessMin, math.min(fire.toughnessMax, (tonumber(rating) or 6) / 6))
    local share = 1 / ((fire.shots[class] or fire.shots.rifle) * toughness)
    local melee = class == "light" or class == "melee" or class == "heavy"
    local armour = 1
    if zone == "head" then
        share = share * (melee and (helmet and fire.meleeHelmetedHead or fire.meleeHead)
            or (helmet and fire.helmetedHead or fire.head))
    elseif vest then armour = fire.vest end
    if melee or class == "stomp" then
        local reduction = math.max(0, math.min(90, tonumber(soak) or 0))
        armour = math.max(math.min(armour, fire.meleeArmourFloor), armour * (1 - reduction / 100))
    end
    share = share * armour
    if class == "shotgun" then
        local d = tonumber(distance) or 0
        if d > fire.shotgunNear then
            local t = math.min(1, (d - fire.shotgunNear) / math.max(1, fire.shotgunFar - fire.shotgunNear))
            share = share * (1 - t * (1 - fire.shotgunFarFactor))
        end
    end
    return share
end

function Fence.armourKind(fullType)
    local name = string.lower(tostring(fullType or ""))
    if string.find(name, "vest_bullet", 1, true) then return "vest" end
    if string.find(name, "hat_army", 1, true) or string.find(name, "helmet", 1, true)
            or string.find(name, "hat_swat", 1, true) or string.find(name, "hat_riot", 1, true) then
        return "helmet"
    end
    return nil
end

function Fence.shield(shell, bodyPart, weapon)
    local armor = ProjectALife.Armor
    if armor == nil or type(armor.blocksWeapon) ~= "function" or type(armor.informed) ~= "function" then
        return false, false
    end
    local known, informed = pcall(armor.informed, shell)
    if not known or informed ~= true then return false, false end
    local ok, blocked = pcall(armor.blocksWeapon, shell, bodyPart, weapon)
    return true, ok and blocked == true
end

function Fence.armourOn(shell)
    local helmet, vest = false, false
    local function note(fullType)
        local kind = Fence.armourKind(fullType)
        if kind == "vest" then vest = true elseif kind == "helmet" then helmet = true end
    end
    pcall(function()

        if shell:isDead() then return end
        local visuals = shell:getItemVisuals()
        for index = 0, visuals:size() - 1 do note(visuals:get(index):getItemType()) end
    end)
    pcall(function()
        local worn = shell:getWornItems()
        for index = 0, worn:size() - 1 do note(worn:get(index):getItem():getFullType()) end
    end)
    return helmet, vest
end

function Fence.weaponFacts(weapon)
    local firearm, ammo, fullType, degraded = false, "", "", false
    local function read(name)
        local method = weapon ~= nil and weapon[name] or nil
        if type(method) ~= "function" then return nil end
        local ok, value = pcall(method, weapon)
        if ok then return value end
        return nil
    end
    local aimed = read("isAimedFirearm")
    if aimed == nil then aimed = read("isRanged") end
    if aimed == nil then degraded = true end
    firearm = aimed == true
    local kind = read("getFullType")
    if kind ~= nil then fullType = tostring(kind) end
    local round = read("getAmmoType")
    if round ~= nil then ammo = tostring(round) end
    return firearm, ammo, fullType, degraded
end

function Fence.heldWeapon(wielder)
    if wielder == nil or type(wielder.getPrimaryHandItem) ~= "function" then return nil end
    local ok, item = pcall(wielder.getPrimaryHandItem, wielder)
    if not ok or item == nil or type(item.IsWeapon) ~= "function" then return nil end
    local armed = false
    pcall(function() armed = item:IsWeapon() == true end)
    if armed then return item end
    return nil
end

function Fence.ownedBody(body)
    if body == nil or type(body.getModData) ~= "function" then return false end
    if type(body.hasModData) == "function" and body:hasModData() == false then return false end
    local ok, data = pcall(body.getModData, body)
    return ok and Fence.marksOwned(data)
end

function Fence.companionSpared(shell, wielder)
    local companions = ProjectALife.Companions
    if companions == nil or type(companions.spares) ~= "function" then return false end
    local ok, spared = pcall(companions.spares, shell, wielder)
    if not ok or spared ~= true then return false end
    Fence.metrics.companionSpared = (Fence.metrics.companionSpared or 0) + 1
    return true
end

function Fence.blocksVehicleBullet(shell, attacker, weapon)
    local protection = ProjectALife.CarCombatHealth
    return protection ~= nil and type(protection.blocksBullet) == "function"
        and protection.blocksBullet(shell, attacker, weapon) == true
end

function Fence.weighPlayerHit(shell, wielder, bodyPart, weapon)
    local after
    local had = Fence.pendingHit[shell]
    local ok = pcall(function() after = Fence.weighBlow(shell, wielder, bodyPart, weapon, false) end)
    if ok then return after end
    Fence.metrics.weighFaults = (Fence.metrics.weighFaults or 0) + 1
    local pending = Fence.pendingHit[shell]
    if pending ~= nil and pending ~= had then return pending.target end
    pcall(function() after = Fence.weighBlow(shell, wielder, bodyPart, nil, true) end)
    return after
end

function Fence.weighBlow(shell, wielder, bodyPart, weapon, plain)
    if wielder == nil or wielder == shell or Fence.ownedBody(wielder) then return nil end
    if plain == true then
        weapon = nil
    elseif weapon == nil then
        weapon = Fence.heldWeapon(wielder)
    end
    if Fence.blocksVehicleBullet(shell, wielder, weapon) then return nil end
    local firearm, ammo, fullType, degraded = Fence.weaponFacts(weapon)
    if weapon == nil then degraded = false end
    if degraded then
        Fence.metrics.damageZeroFloored = (Fence.metrics.damageZeroFloored or 0) + 1
    end
    local healthSystem = ProjectALife.Health
    if healthSystem ~= nil and Fence.spared(healthSystem, shell, wielder) then return nil end
    local now = nowMs()
    local pending = Fence.pendingHit[shell]
    local class = firearm and Fence.fireClass(ammo, fullType) or Fence.meleeClass(weapon)

    if pending ~= nil and class == "shotgun" and pending.class == "shotgun"
            and now - pending.atMs <= Fence.playerFire.blastMs then
        return pending.target
    end
    local data = shell:getModData()
    local maximum = tonumber(data.ProjectALifeMaximumHealth) or tonumber(shell:getHealth()) or 1

    local before = pending ~= nil and pending.target or Fence.realHealth(shell)
    local zone = string.find(string.lower(tostring(bodyPart)), "head", 1, true) and "head" or "torso"
    local distance = 0
    pcall(function()
        local dx, dy = shell:getX() - wielder:getX(), shell:getY() - wielder:getY()
        distance = math.sqrt(dx * dx + dy * dy)
    end)
    local helmet, vest = Fence.armourOn(shell)
    local soak = 0
    if not firearm then soak = Fence.soakOf(shell, data) end
    local rolled, blocked = Fence.shield(shell, bodyPart, weapon)
    if rolled then helmet, vest = false, false end
    local target = before - maximum * Fence.hitShare(class, zone, distance, helmet, vest,
        tonumber(data.ProjectALifeHealthRating), soak) / Fence.bodyToughness(data)
    if blocked then
        target = before
        Fence.metrics.armourBlocked = (Fence.metrics.armourBlocked or 0) + 1
    elseif zone == "head" and type(Fence.headGuard) == "function" then
        local guarded, kept = pcall(Fence.headGuard, shell, data, before, target, maximum)
        if guarded and tonumber(kept) ~= nil then target = kept end
    end
    Fence.pendingHit[shell] = { target = target, wielder = wielder, class = class, atMs = now, blocked = blocked, part = zone,
        before = pending ~= nil and (pending.before or before) or before }

    local simulation = ProjectALife.ShellSimulation
    if simulation ~= nil then simulation.setHealth(shell, before + Fence.playerFire.lift)
    else shell:setHealth(before + Fence.playerFire.lift) end
    Fence.metrics.weighed = (Fence.metrics.weighed or 0) + 1
    return target
end

function Fence.stompScale(wielder)
    if wielder == nil then return 1 end
    local fire = Fence.playerFire
    local boot, strength = 0, fire.stompBaseStrength
    pcall(function()
        if wielder.getWornItems == nil then return end
        local worn = wielder:getWornItems()
        if worn == nil or worn.size == nil or worn.get == nil then return end
        for index = 0, worn:size() - 1 do
            local entry = worn:get(index)
            local item
            if entry ~= nil and entry.getItem ~= nil then item = entry:getItem() end
            if item ~= nil and item.getStompPower ~= nil then
                local power = tonumber(item:getStompPower()) or 0
                if power > boot then boot = power end
            end
        end
    end)
    pcall(function()
        if wielder.getPerkLevel == nil or Perks == nil then return end
        local level = tonumber(wielder:getPerkLevel(Perks.Strength))
        if level ~= nil and level > 0 then strength = level end
    end)
    if boot <= 0 then boot = fire.stompBare end
    local scale = (boot / fire.stompBoot)
        * (1 + (strength - fire.stompBaseStrength) * fire.stompStrengthStep)
    return math.max(fire.stompScaleMin, math.min(fire.stompScaleMax, scale))
end

function Fence.shoveTarget(shell, before, stomp, wielder)
    local fire = Fence.playerFire
    local maximum, rating, stored = 0, nil, nil
    pcall(function()
        local data = shell:getModData()
        if type(data) ~= "table" then return end
        stored = data
        maximum = tonumber(data.ProjectALifeMaximumHealth) or 0
        rating = tonumber(data.ProjectALifeHealthRating)
    end)
    if maximum <= 0 then
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil and simulation.maximumFor ~= nil then
            maximum = tonumber(simulation.maximumFor(shell)) or 0
        end
    end
    if maximum <= 0 then maximum = before end
    if stomp == true then
        local _, vest = Fence.armourOn(shell)
        local target = before - maximum
            * Fence.hitShare("stomp", "torso", 0, false, vest, rating, Fence.soakOf(shell, stored))
            * Fence.stompScale(wielder)
        if target < 0 then target = 0 end
        return target
    end
    local floor = maximum * fire.shoveFloor
    local target = before - maximum * Fence.hitShare("shove", "torso", 0, false, false, rating)
    if target < floor then target = floor end
    if target > before then target = before end
    return target
end

function Fence.spared(healthSystem, shell, attacker)
    if type(healthSystem.sparedFrom) == "function" then return healthSystem.sparedFrom(shell, attacker) == true end
    return healthSystem.invulnerable(shell) == true
end

function Fence.absorbShove(shell, stomp, wielder)
    local after
    pcall(function()
        local healthSystem = ProjectALife.Health
        if healthSystem ~= nil and Fence.spared(healthSystem, shell, wielder) then return end
        local pending = Fence.pendingHit[shell]
        local before = pending ~= nil and pending.target or Fence.realHealth(shell)

        if before <= 0 then return end

        local target = before
        if wielder ~= nil then target = Fence.shoveTarget(shell, before, stomp == true, wielder) end
        Fence.pendingHit[shell] = { target = target, wielder = wielder,
            class = stomp == true and "stomp" or "shove", atMs = nowMs(),
            before = pending ~= nil and (pending.before or before) or before }
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, before + Fence.playerFire.lift)
        else shell:setHealth(before + Fence.playerFire.lift) end
        if stomp == true then
            Fence.metrics.stompsWeighed = (Fence.metrics.stompsWeighed or 0) + 1
        else
            Fence.metrics.shovesAbsorbed = (Fence.metrics.shovesAbsorbed or 0) + 1
        end
        after = target
    end)
    return after
end

function Fence.realHealth(shell)
    local simulation = ProjectALife.ShellSimulation
    if simulation ~= nil and type(simulation.trueHealth) == "function" then
        return tonumber(simulation.trueHealth(shell)) or 0
    end
    return tonumber(shell:getHealth()) or 0
end

function Fence.settlePlayerHit(shell)
    local pending = Fence.pendingHit[shell]
    Fence.pendingHit[shell] = nil
    if pending == nil then return end
    pcall(function()
        if shell:isDead() then return end
        local simulation = ProjectALife.ShellSimulation

        local target = pending.target <= 0.001 and pending.class ~= "shove" and 0 or pending.target
        if simulation ~= nil then simulation.setHealth(shell, target) else shell:setHealth(target) end
        Interop.hit(shell, pending.wielder, (tonumber(pending.before) or target) - target)
        if target <= 0 then
            local dying = ProjectALife.DeathAnim
            if dying ~= nil and dying.take(shell, pending.wielder or shell, pending.class, { part = pending.part }) then
                return
            end
            local uid, generation = Fence.delegatedIdentity(shell)
            shell:Kill(pending.wielder or shell)
            Fence.metrics.weighedKills = (Fence.metrics.weighedKills or 0) + 1
            if uid ~= nil then Fence.killDelegated(shell, uid, generation, pending.wielder, "settle") end
        end
    end)
end

Fence.silentReachSquared = 2500
Fence.silentGapMs = 250
Fence.silentAtMs = setmetatable({}, { __mode = "k" })
Fence.silentSeq = setmetatable({}, { __mode = "k" })
Fence.foreignShotWindowMs = 1500
Fence.remoteDownSinceMs = setmetatable({}, { __mode = "k" })
Fence.remoteDownGapMs = Fence.finisherSettleMs * 4
Fence.foreignAimDot = 0.8

function Fence.rowOn(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function Fence.foreignOn()
    return Fence.rowOn("foreign_gun_adopt")
end

function Fence.remoteKillOn()
    return Fence.rowOn("downed_remote_kill")
end

-- the server only judges for the owning client's body on a delegating server
function Fence.remoteDelegating()
    local executor = ProjectALife.Executor
    return executor ~= nil and type(executor.serverDelegates) == "function" and executor.serverDelegates() == true
end

-- a refused adoption says why: reconcileHealth records the reason as drift
function Fence.silentRefuse(reason)
    if Fence.foreignOn() then
        local by = Fence.metrics.foreignRefusedBy
        if by == nil then
            by = {}
            Fence.metrics.foreignRefusedBy = by
        end
        by[reason] = (by[reason] or 0) + 1
    end
    return false, reason
end

-- the attacker the engine named, or for a shot it never attributed the nearest local player who fired a gun a moment ago
function Fence.silentShooter(shell, attacker, now)
    local floor = ProjectALife.HitFloor
    local shooter, stamp
    if floor ~= nil and type(floor.recentShooter) == "function" then
        local ok, who, mark = pcall(floor.recentShooter, shell, now, Fence.foreignShotWindowMs, Fence.silentReachSquared)
        if ok then shooter, stamp = who, mark end
    end
    if attacker ~= nil and attacker ~= shell then
        local player, zombie = false, false
        pcall(function()
            player = instanceof(attacker, "IsoPlayer") == true
            zombie = instanceof(attacker, "IsoZombie") == true
        end)
        if player then
            if shooter ~= attacker then stamp = nil end
            return attacker, stamp, false
        end
        if zombie then return attacker, nil, false end
    end
    return shooter, stamp, shooter ~= nil
end

-- a death the server weighed itself: the owning client's body must die too
function Fence.remoteKill(shell, player, via)
    local uid, generation
    if Fence.remoteKillOn() then uid, generation = Fence.delegatedIdentity(shell) end
    shell:Kill(player)
    if uid ~= nil then pcall(Fence.killDelegated, shell, uid, generation, player, via) end
end

-- what says "this is the same fall": the record's injury state and clock plus the fall stamp. The held-down lease
-- (ProjectALifeDownedUntilMs) is refreshed every tick while lying, so its value is not part of it.
function Fence.remoteEvidence(shell)
    local ok, data = pcall(shell.getModData, shell)
    if not ok or type(data) ~= "table" then return "" end
    local state, since, fraction = data.ProjectALifeInjured, nil, nil
    local registry = ProjectALife.ActorRegistry
    if registry ~= nil and type(registry.peek) == "function" and type(data.ProjectALifeUID) == "string" then
        local peeked, record = pcall(registry.peek, data.ProjectALifeUID)
        local memory = peeked and type(record) == "table" and type(record.memory) == "table" and record.memory.injury or nil
        if type(memory) == "table" then
            if memory.s ~= nil then state = memory.s end
            since, fraction = memory.h, memory.f
        end
    end
    return tostring(state) .. "|" .. tostring(since) .. "|" .. tostring(fraction) .. "|"
        .. tostring(data.ProjectALifeInjuryFallUntilMs)
end

-- the server never sees the owner's prone clock: it stamps the first hit on a body its own record says is down,
-- and restarts that stamp when the down evidence changed (the body got up and fell again) or no hit came for a while
function Fence.remoteDown(shell, grounded, since)
    local now = nowMs()
    local held = Fence.heldDown(shell, now) == true
    local down = grounded == true or held or Fence.downStomp(shell) == true
    if not down then
        Fence.remoteDownSinceMs[shell] = nil
        return false, since
    end
    local evidence = Fence.remoteEvidence(shell)
    local mark = Fence.remoteDownSinceMs[shell]
    if mark == nil or mark.evidence ~= evidence or now < mark.seenMs or now - mark.seenMs > Fence.remoteDownGapMs then
        mark = { sinceMs = now, seenMs = now, evidence = evidence }
        Fence.remoteDownSinceMs[shell] = mark
    end
    mark.seenMs = now
    return true, since or mark.sinceMs
end

-- a shot the engine never attributed is blamed on a shooter only when he faces the body, and never when another
-- player on a client stands nearer to it
function Fence.foreignRefusal(shell, shooter, distance2)
    local ok, dot = pcall(function()
        local forward = shooter:getForwardDirection()
        local fx, fy = forward:getX(), forward:getY()
        local dx, dy = shell:getX() - shooter:getX(), shell:getY() - shooter:getY()
        local length, aim = math.sqrt(dx * dx + dy * dy), math.sqrt(fx * fx + fy * fy)
        if length < 0.001 then return 1 end
        if aim < 0.001 then return -1 end
        return (fx * dx + fy * dy) / (length * aim)
    end)
    if not ok or type(dot) ~= "number" or dot < Fence.foreignAimDot then return "aim" end
    if type(isClient) == "function" and isClient() == true and type(getOnlinePlayers) == "function" then
        local listed, list = pcall(getOnlinePlayers)
        if listed and list ~= nil and type(list.size) == "function" and type(list.get) == "function" then
            for index = 0, list:size() - 1 do
                local other = list:get(index)
                local near = false
                pcall(function()
                    if other == nil or other == shooter or instanceof(other, "IsoPlayer") ~= true then return end
                    if other:isLocalPlayer() == true or other:isDead() == true then return end
                    local dx, dy = shell:getX() - other:getX(), shell:getY() - other:getY()
                    local other2 = dx * dx + dy * dy
                    near = other2 <= Fence.silentReachSquared and other2 < distance2
                end)
                if near then return "ambiguous" end
            end
        end
    end
    return nil
end

function Fence.remoteFinishes(shell, melee, downedUntilMs, shove)
    local grounded, since = Fence.remoteDown(shell, isGrounded(shell), Fence.proneSinceMs[shell])
    return Fence.finishesDowned(grounded, melee, downedUntilMs, nowMs(), since, shove)
end


function Fence.adoptSilentHit(shell, health, ceiling)
    if shell == nil or Fence.owned[shell] ~= true then return Fence.silentRefuse("unowned") end
    if Fence.pendingHit[shell] ~= nil then return Fence.silentRefuse("pending") end
    if not Fence.authorityFor(shell) then return Fence.silentRefuse("authority") end
    local now = nowMs()
    if (Fence.hitWindowUntilMs[shell] or 0) > now then return Fence.silentRefuse("window") end
    local attacker
    pcall(function() attacker = shell:getAttackedBy() end)
    local stamp, foreign
    if Fence.foreignOn() then attacker, stamp, foreign = Fence.silentShooter(shell, attacker, now) end
    if attacker == nil or attacker == shell then return Fence.silentRefuse("no_attacker") end
    if Fence.ownedBody(attacker) then return Fence.silentRefuse("other_attacker") end
    local player = false
    pcall(function() player = instanceof(attacker, "IsoPlayer") == true end)
    if not player then return Fence.silentRefuse("other_attacker") end
    local distance2 = math.huge
    pcall(function()
        local dx, dy = shell:getX() - attacker:getX(), shell:getY() - attacker:getY()
        distance2 = dx * dx + dy * dy
    end)
    if distance2 > Fence.silentReachSquared then return Fence.silentRefuse("reach") end
    local burning = false
    pcall(function() burning = type(shell.isOnFire) == "function" and shell:isOnFire() == true end)
    if burning then return Fence.silentRefuse("burning") end
    if foreign then
        local refused = Fence.foreignRefusal(shell, attacker, distance2)
        if refused ~= nil then return Fence.silentRefuse(refused) end
    end
    local weapon = (stamp ~= nil and stamp.weapon ~= nil) and stamp.weapon or Fence.heldWeapon(attacker)
    if Fence.blocksVehicleBullet(shell, attacker, weapon) then
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, ceiling) else shell:setHealth(ceiling) end
        return true
    end
    local shot = stamp ~= nil and Fence.silentSeq[shell] or nil
    if shot ~= nil and shot.seq == stamp.seq then
        local keep = math.min(shot.target, ceiling)
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, keep) else shell:setHealth(keep) end
        Fence.metrics.foreignSameShot = (Fence.metrics.foreignSameShot or 0) + 1
        return true
    end
    if stamp == nil and now - (Fence.silentAtMs[shell] or -1e12) < Fence.silentGapMs then
        return Fence.silentRefuse("gap")
    end
    Fence.silentAtMs[shell] = now
    local healthSystem = ProjectALife.Health
    if healthSystem ~= nil and Fence.spared(healthSystem, shell, attacker) then return Fence.silentRefuse("spared") end
    local data = shell:getModData()
    local firearm, ammo, fullType = false, "", ""
    if weapon ~= nil then firearm, ammo, fullType = Fence.weaponFacts(weapon) end
    local class = firearm and Fence.fireClass(ammo, fullType) or Fence.meleeClass(weapon)
    local maximum = tonumber(data.ProjectALifeMaximumHealth) or ceiling
    local helmet, vest = Fence.armourOn(shell)
    local soak = 0
    if not firearm then soak = Fence.soakOf(shell, data) end
    local rolled, blocked = Fence.shield(shell, "torso", weapon)
    if rolled then helmet, vest = false, false end
    local target = ceiling - maximum * Fence.hitShare(class, "torso", math.sqrt(distance2), helmet, vest,
        tonumber(data.ProjectALifeHealthRating), soak)
    if blocked then
        target = ceiling
        Fence.metrics.armourBlocked = (Fence.metrics.armourBlocked or 0) + 1
    end
    if target <= 0.001 then target = 0 end
    local simulation = ProjectALife.ShellSimulation
    if simulation ~= nil then simulation.setHealth(shell, target) else shell:setHealth(target) end
    Interop.hit(shell, attacker, math.max(0, ceiling - math.max(0, target)))
    Fence.metrics.silentBlows = (Fence.metrics.silentBlows or 0) + 1
    if stamp ~= nil then Fence.silentSeq[shell] = { seq = stamp.seq, target = math.max(0, target) } end
    if foreign then Fence.metrics.foreignAdopted = (Fence.metrics.foreignAdopted or 0) + 1 end
    data.ProjectALifeLastHitAtMs = now
    pcall(function()
        if healthSystem ~= nil then
            healthSystem.onEngineHit(shell, attacker, "torso", nil, target, false, weapon, blocked)
        end
    end)
    if target <= 0 then
        local dying = ProjectALife.DeathAnim
        if dying ~= nil and dying.take(shell, attacker, class, { part = "torso" }) then return true end
        local uid, generation = Fence.delegatedIdentity(shell)
        shell:Kill(attacker)
        Fence.metrics.weighedKills = (Fence.metrics.weighedKills or 0) + 1
        if uid ~= nil then Fence.killDelegated(shell, uid, generation, attacker, "silent") end
    end
    return true
end

function Fence.delegatedIdentity(shell)
    local executor = ProjectALife.Executor
    if executor == nil or type(executor.serverDelegates) ~= "function"
            or executor.serverDelegates() ~= true then return nil end
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    if type(shell.hasModData) == "function" and shell:hasModData() ~= true then return nil end
    local data = shell:getModData()
    if type(data) ~= "table" or type(data.ProjectALifeUID) ~= "string" then return nil end
    return data.ProjectALifeUID, tonumber(data.ProjectALifeGeneration)
end

function Fence.killDelegated(shell, uid, generation, killer, via)
    local executor = ProjectALife.Executor
    if executor == nil then return false end
    if type(executor.killDelegated) == "function" then
        local _, outcome = executor.killDelegated(shell, uid, via)
        if outcome ~= "handed" then return false end
    elseif type(executor.pushHealth) == "function" then
        executor.pushHealth(shell, uid, generation, killer, "player")
    else
        return false
    end
    Fence.metrics.delegatedKills = (Fence.metrics.delegatedKills or 0) + 1
    return true
end

Fence.engineEstimate = { rifle = 2.1, pistol = 1.3, shotgun = 40 }
function Fence.remoteShield(shell, weapon, bodyPart, attacker)
    if Fence.blocksVehicleBullet(shell, attacker, weapon) then return true end
    if shell == nil or weapon == nil or type(weapon) == "string" or type(weapon.isAimedFirearm) ~= "function" then
        return false
    end
    local ok, aimed = pcall(weapon.isAimedFirearm, weapon)
    if not ok or aimed ~= true then return false end
    local _, blocked = Fence.shield(shell, bodyPart, weapon)
    if blocked then Fence.metrics.armourBlocked = (Fence.metrics.armourBlocked or 0) + 1 end
    return blocked == true
end

function Fence.applyRemoteHit(shell, player, weapon, bodyPart, shielded)
    if Fence.blocksVehicleBullet(shell, player, weapon) then return 0 end
    local dealt = 0

    pcall(function()
        if shell == nil or weapon == nil or shell:isDead() then return end
        if weapon:isAimedFirearm() == true then return end
        local data = shell:getModData()
        if type(data) ~= "table" then return end
        if data.ProjectALifeRemoteMeleeAtMs ~= nil then
            Fence.metrics.remoteMeleeOverlapped = (Fence.metrics.remoteMeleeOverlapped or 0) + 1
        end
        Fence.metrics.remoteMeleeUnweighed = (Fence.metrics.remoteMeleeUnweighed or 0) + 1
        data.ProjectALifeRemoteMeleeAtMs = type(getTimestampMs) == "function" and getTimestampMs() or 0
        data.ProjectALifeRemoteMeleeHealth = Fence.realHealth(shell)
    end)
    pcall(function()
        if shell == nil or shell:isDead() or weapon == nil or weapon:isAimedFirearm() ~= true then return end
        local healthSystem = ProjectALife.Health
        if healthSystem ~= nil and Fence.spared(healthSystem, shell, player) then return end
        local data = shell:getModData()
        local maximum = tonumber(data.ProjectALifeMaximumHealth) or tonumber(shell:getHealth()) or 1
        local class = Fence.fireClass(tostring(weapon:getAmmoType()), weapon:getFullType())
        local distance = 0
        pcall(function()
            local dx, dy = shell:getX() - player:getX(), shell:getY() - player:getY()
            distance = math.sqrt(dx * dx + dy * dy)
        end)
        local helmet, vest = Fence.armourOn(shell)
        if shielded == true then return end
        local armor = ProjectALife.Armor
        if armor ~= nil and type(armor.informed) == "function" and armor.informed(shell) then helmet, vest = false, false end

        local zone = string.find(string.lower(tostring(bodyPart or "")), "head", 1, true) and "head" or "torso"
        local extra = maximum * Fence.hitShare(class, zone, distance, zone == "head" or helmet, vest,
            tonumber(data.ProjectALifeHealthRating))
        if extra <= 0 then return end

        local health = math.max(0, Fence.realHealth(shell) - extra)
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, health) else shell:setHealth(health) end
        if health <= 0 then
            local dying = ProjectALife.DeathAnim
            if dying == nil or not dying.take(shell, player, class, { part = zone }) then Fence.remoteKill(shell, player, "remote_hit") end
        end
        dealt = extra
    end)
    return dealt
end

-- an injured body lying still reads as standing to the engine, so a player shove on it is the stomp
function Fence.downStomp(shell)
    local injury = ProjectALife.Injury
    if injury == nil or type(injury.stompable) ~= "function" or type(shell.getModData) ~= "function" then return false end
    return injury.stompable(shell, shell:getModData(), nowMs()) == true
end

function Fence.remoteShove(shell, player, stomp)
    local dealt = 0
    pcall(function()
        if shell == nil or shell:isDead() then return end
        local healthSystem = ProjectALife.Health
        if healthSystem ~= nil and Fence.spared(healthSystem, shell, player) then return end
        local before = Fence.realHealth(shell)
        if before <= 0 then return end
        local boot = stomp == true and (isGrounded(shell) or Fence.downStomp(shell))
        if not boot and Fence.remoteKillOn() and Fence.remoteDelegating() and Fence.downStomp(shell) then boot = true end
        local target = Fence.shoveTarget(shell, before, boot, player)
        if target >= before then return end
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, target) else shell:setHealth(target) end
        if target <= 0 then
            local dying = ProjectALife.DeathAnim
            if boot or dying == nil or not dying.take(shell, player, "shove") then Fence.remoteKill(shell, player, "remote_shove") end
        end
        if boot then
            Fence.metrics.stompsWeighed = (Fence.metrics.stompsWeighed or 0) + 1
        else
            Fence.metrics.shovesAbsorbed = (Fence.metrics.shovesAbsorbed or 0) + 1
        end
        dealt = before - target
    end)
    return dealt
end

function Fence.remoteFinisher(shell, player, weapon, shove)
    local finished = false
    pcall(function()
        if shell == nil or shell:isDead() then return end
        local healthSystem = ProjectALife.Health
        if healthSystem ~= nil and Fence.spared(healthSystem, shell, player) then return end
        local melee = weapon == nil or weapon:isAimedFirearm() ~= true
        local downedUntilMs
        pcall(function() downedUntilMs = shell:getModData().ProjectALifeDownedUntilMs end)
        local serverDown = Fence.remoteKillOn() and Fence.remoteDelegating()
                and Fence.remoteFinishes(shell, melee, downedUntilMs, shove == true)
        if not serverDown and not Fence.finishesDowned(isGrounded(shell), melee, downedUntilMs, nowMs(),
                Fence.proneSinceMs[shell], shove == true) then
            return
        end
        Fence.pendingHit[shell] = nil
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, 0) else shell:setHealth(0) end
        Fence.remoteKill(shell, player, "remote_finisher")
        Fence.metrics.finishers = (Fence.metrics.finishers or 0) + 1
        finished = true
    end)
    return finished
end

Fence.outplay = { shoveMs = 900, meleeMs = 450, meleeEveryMs = 1200, cacheMs = 5000 }

function Fence.outplayEnabled(now)
    local cached = Fence.outplayCache
    if cached ~= nil and now >= cached.atMs and now - cached.atMs < Fence.outplay.cacheMs then return cached.on end
    local on = true
    local settings = ProjectALife.Settings
    if type(settings) == "table" and type(settings.read) == "function" then
        local ok, current = pcall(settings.read, nil, true)
        if ok and type(current) == "table" and current.outplayStagger == false then on = false end
    end
    Fence.outplayCache = { atMs = now, on = on }
    return on
end

Fence.stunHistory = setmetatable({}, { __mode = "k" })

function Fence.stunDiminishOn()
    local gate = ProjectALife.FeatureGate
    if gate == nil or type(gate.flag) ~= "function" then return true end
    return gate.flag("Combat_StunDiminish", true)
end

function Fence.stunTemper(shell, now)
    local data = shell:getModData()
    local registry, risk = ProjectALife.ActorRegistry, ProjectALife.Risk
    if type(data) ~= "table" or data.ProjectALifeUID == nil or registry == nil or risk == nil then return nil end
    local record = registry.read(data.ProjectALifeUID)
    if record == nil then return nil end
    return risk.temperament(record, now)
end

function Fence.stunScale(shell, now, weapon)
    if shell == nil or not Fence.stunDiminishOn() then return 1 end
    now = tonumber(now) or nowMs()
    local row = Fence.stunHistory[shell]
    if row == nil or now < row.firstMs or now - row.firstMs > Fence.stunWindowMs then
        if row ~= nil and row.immuneUntilMs ~= nil and now < row.immuneUntilMs then return 0 end
        row = { firstMs = now, count = 0 }
        Fence.stunHistory[shell] = row
    end
    if row.immuneUntilMs ~= nil and now < row.immuneUntilMs then
        Fence.metrics.stunsResisted = (Fence.metrics.stunsResisted or 0) + 1
        return 0
    end
    local temper = "seasoned"
    local okTemper, found = pcall(Fence.stunTemper, shell, now)
    if okTemper and found ~= nil then temper = found end
    local scales = Fence.stunScales[temper] or Fence.stunScales.seasoned
    row.count = row.count + 1
    local scale = scales[row.count]
    if scale == nil then
        row.immuneUntilMs = now + Fence.stunImmuneMs
        Fence.metrics.stunsResisted = (Fence.metrics.stunsResisted or 0) + 1
        return 0
    end
    local armor = ProjectALife.Armor
    if armor ~= nil and type(armor.protection) == "function" and type(armor.kindOfWeapon) == "function" then
        local ok, value = pcall(armor.protection, shell, "Torso_Upper", armor.kindOfWeapon(weapon))
        if ok and tonumber(value) ~= nil and tonumber(value) > 0 then scale = scale * Fence.stunArmoredScale end
    end
    if scale < 1 then Fence.metrics.stunsShortened = (Fence.metrics.stunsShortened or 0) + 1 end
    return scale
end

function Fence.hitCover(shell, weapon, now)
    if not Fence.stunDiminishOn() or weapon == nil or type(weapon.isAimedFirearm) ~= "function" then return false end
    local ok, aimed = pcall(weapon.isAimedFirearm, weapon)
    if not ok or aimed ~= true then return false end
    local okData, data = pcall(shell.getModData, shell)
    if not okData or type(data) ~= "table" then return false end
    local okX, x = pcall(shell.getX, shell)
    local okY, y = pcall(shell.getY, shell)
    if not okX or not okY or x == nil or y == nil then return false end
    data.ProjectALifeCoverUntilMs = now + Fence.hitCoverMs
    data.ProjectALifeCoverX, data.ProjectALifeCoverY = x, y
    Fence.metrics.hitCovers = (Fence.metrics.hitCovers or 0) + 1
    return true
end

function Fence.playerStagger(shell, shove, weapon, now)
    now = tonumber(now) or nowMs()
    if shell == nil or type(shell.getModData) ~= "function" or not Fence.outplayEnabled(now) then return false end
    local firearm = false
    if weapon ~= nil and type(weapon.isAimedFirearm) == "function" then
        local ok, value = pcall(weapon.isAimedFirearm, weapon)
        firearm = ok and value == true
    end
    if firearm and shove ~= true then return false end
    local data = shell:getModData()
    if type(data) ~= "table" then return false end
    if shove ~= true then
        if now < (tonumber(data.ProjectALifeOutplayNextAtMs) or -1e12) then return false end
        data.ProjectALifeOutplayNextAtMs = now + Fence.outplay.meleeEveryMs
    end
    local scale = Fence.stunScale(shell, now, weapon)
    if scale <= 0 then return false end
    local untilMs = now + math.floor((shove == true and Fence.outplay.shoveMs or Fence.outplay.meleeMs) * scale)
    if (tonumber(data.ProjectALifeStaggerUntilMs) or -1e12) < untilMs then data.ProjectALifeStaggerUntilMs = untilMs end
    Fence.metrics.outplayStaggers = (Fence.metrics.outplayStaggers or 0) + 1
    return true
end

function Fence.animalBlow(body)
    local lab = ProjectALife.Experiments
    if body == nil or type(instanceof) ~= "function" then return false end
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("animal_not_player") ~= true then return false end
    return instanceof(body, "IsoAnimal") == true
end

local function onHitOwnedShell(shell, _wielder, _bodyPart, weapon)
    if shell == nil then return end
    local vehicleHealth = ProjectALife.CarCombatHealth
    if Fence.blocksVehicleBullet(shell, _wielder, weapon) then
        if type(shell.setAvoidDamage) == "function" then shell:setAvoidDamage(true) end
        if vehicleHealth and type(vehicleHealth.blocked) == "function" then vehicleHealth.blocked(shell) end
        if not spectatorSide() then
            pcall(function()
                local hullShots = ProjectALife.CarHullShots
                if hullShots and type(hullShots.blocked) == "function" and hullShots.blocked(shell, _wielder, weapon) then return end
                if Fence.companionSpared(shell, _wielder) then return end
                local health = ProjectALife.Health
                if health and type(health.onEngineHit) == "function" then
                    local forgiven = Fence.friendForgives(shell, _wielder, nowMs())
                    health.onEngineHit(shell, _wielder, _bodyPart, nil, nil, forgiven, weapon, true)
                end
            end)
        end
        return
    end
    local seated = false
    pcall(function()
        seated = vehicleHealth ~= nil and type(vehicleHealth.hurt) == "function"
            and instanceof(_wielder, "IsoPlayer") == true and vehicleHealth.hurt(shell) == true
    end)
    if not seated and vehicleHealth and type(vehicleHealth.cancel) == "function" then vehicleHealth.cancel(shell) end
    -- A bullet that got past the door still must not play the game's standing hit reaction on a
    -- seated NPC. The native hit is switched off; the mod's own damage below still applies.
    if seated and Fence.owned[shell] == true then
        pcall(function()
            if vehicleHealth.bullet(shell, _wielder, weapon) ~= nil and type(shell.setAvoidDamage) == "function" then
                shell:setAvoidDamage(true)
            end
        end)
    end
    if Fence.owned[shell] ~= true then return end
    if Fence.companionSpared(shell, _wielder) then return end

    local shoving = false
    pcall(function()
        if _wielder == nil or _wielder.isDoShove == nil then return end
        shoving = _wielder:isDoShove() == true
    end)
    if not shoving then
        pcall(function()
            if weapon == nil then
                shoving = _wielder == nil or _wielder.isDoShove == nil
            else
                shoving = tostring(weapon:getFullType()) == "Base.BareHands"
            end
        end)
    end

    local playerBlow = false
    pcall(function() playerBlow = instanceof(_wielder, "IsoPlayer") == true end)
    if playerBlow and Fence.animalBlow(_wielder) then
        playerBlow = false
        Fence.metrics.animalBlows = (Fence.metrics.animalBlows or 0) + 1
    end
    local stomping = false
    if playerBlow then
        pcall(function()
            if _wielder.isDoStomp == nil then return end
            stomping = _wielder:isDoStomp() == true
        end)
        if not stomping and shoving and isGrounded(shell) then stomping = true end
        if stomping and not isGrounded(shell) then stomping = false end
    end
    if playerBlow and shoving and not stomping and Fence.downStomp(shell) then stomping = true end

    local pushed = playerBlow and shoving and not stomping
    local blowFrom
    if playerBlow then blowFrom = _wielder end
    Fence.shoving[shell] = shoving or nil

    Fence.hitAudioPending[shell] = true

    if spectatorSide() and not Fence.authorityFor(shell) then
        pcall(function()
            local player = _wielder
            if player == nil or type(sendClientCommand) ~= "function" then return end
            if not instanceof(player, "IsoPlayer") or not player:isLocalPlayer() then return end

            local simulation = ProjectALife.ShellSimulation
            local owning = simulation ~= nil and type(simulation.isOwner) == "function"
                and simulation.isOwner(shell) == true
            local healthSystem = ProjectALife.Health
            if not pushed and not owning and healthSystem ~= nil
                    and type(healthSystem.stain) == "function" then
                local zone = "torso"
                if string.find(string.lower(tostring(_bodyPart)), "head", 1, true) then zone = "head" end
                healthSystem.stain(shell, zone)
            end
            local data = shell:getModData()
            Fence.hitReportSequence = (Fence.hitReportSequence or 0) + 1

            local uid, generation = data.ProjectALifeUID, data.ProjectALifeGeneration
            if uid == nil then
                pcall(function()
                    uid = shell:GetVariable("ALifeUID")
                    generation = tonumber(shell:GetVariable("ALifeGeneration"))
                end)
            end
            if uid == nil or uid == "" then return end
            sendClientCommand(player, "ProjectALife", "shellHit", {
                uid = uid,
                generation = generation,
                sequence = Fence.hitReportSequence,
                bodyPart = tostring(_bodyPart),
                weapon = tostring(weapon and weapon:getFullType() or ""),

                ranged = weapon ~= nil and weapon.isAimedFirearm ~= nil
                    and weapon:isAimedFirearm() == true,

                shove = shoving == true,

                stomp = stomping == true,

                pierced = seated and vehicleHealth.bullet(shell, player, weapon) ~= nil or nil,
            })
        end)
        return
    end

    if (Fence.hitWindowUntilMs[shell] or 0) < nowMs() then
        Fence.hitWindowUntilMs[shell] = nowMs() + Fence.hitCleanupWindowMs
    end
    Fence.hitAudioPending[shell] = true

    if ProjectALife.BlackBox ~= nil and ProjectALife.BlackBox.enabled then
        pcall(function()
            local who = instanceof(_wielder, "IsoPlayer") and "player" or "npc/zombie"
            ProjectALife.BlackBox.note(shell, "hit", "by=" .. who
                .. " part=" .. tostring(_bodyPart)
                .. " weapon=" .. tostring(weapon and weapon:getFullType()))
        end)
    end

    local forgiven = false
    if playerBlow then
        local asked, answer = pcall(Fence.friendForgives, shell, _wielder, nowMs())
        forgiven = asked and answer == true
        if not stomping and not seated then pcall(Fence.playerStagger, shell, shoving, weapon, nowMs()) end
    end

    local after
    local shielded = false
    if shoving then
        after = Fence.absorbShove(shell, stomping, blowFrom)
    else
        after = Fence.weighPlayerHit(shell, _wielder, _bodyPart, weapon)
        local weighed = Fence.pendingHit[shell]
        shielded = weighed ~= nil and weighed.blocked == true
    end
    pcall(function()
        local healthSystem = ProjectALife.Health

        if healthSystem ~= nil and not pushed then
            healthSystem.onEngineHit(shell, _wielder, _bodyPart, nil, after, forgiven, weapon, shielded)
        end
    end)

    pcall(function()
        if not instanceof(_wielder, "IsoPlayer") or Fence.animalBlow(_wielder) or shell:isDead() then return end
        local healthSystem = ProjectALife.Health
        if healthSystem ~= nil and Fence.spared(healthSystem, shell, _wielder) then return end
        local melee = weapon == nil or weapon:isAimedFirearm() ~= true
        local downedUntilMs
        pcall(function() downedUntilMs = shell:getModData().ProjectALifeDownedUntilMs end)

        if shoving == true then return end
        if not Fence.finishesDowned(isGrounded(shell), melee, downedUntilMs, nowMs(),
                Fence.proneSinceMs[shell], false) then
            return
        end

        Fence.pendingHit[shell] = nil
        local simulation = ProjectALife.ShellSimulation
        if simulation ~= nil then simulation.setHealth(shell, 0) else shell:setHealth(0) end
        local uid, generation = Fence.delegatedIdentity(shell)
        shell:Kill(_wielder)
        Fence.metrics.finishers = (Fence.metrics.finishers or 0) + 1
        if uid ~= nil then Fence.killDelegated(shell, uid, generation, _wielder, "finisher") end
    end)

    pcall(function()
        if not instanceof(_wielder, "IsoPlayer") or Fence.animalBlow(_wielder) then return end
        local data = shell:getModData()
        data.ProjectALifeLastHitAtMs = nowMs()

        pcall(function()
            local panic = ProjectALife.ModulePanic
            if panic == nil or type(panic.onShot) ~= "function" then return end
            local bullet = weapon ~= nil and weapon.isAimedFirearm ~= nil
                and weapon:isAimedFirearm() == true
            if not bullet or type(data.ProjectALifeUID) ~= "string" then return end
            local store = ProjectALife.ActorRegistry
            local record = store ~= nil and type(store.read) == "function"
                and store.read(data.ProjectALifeUID) or nil
            if record == nil then return end
            panic.onShot(record, shell, _wielder, true, nowMs())
        end)
        local perception = ProjectALife.Perception
        if perception ~= nil and type(perception.noteAttacker) == "function"
                and type(data.ProjectALifeUID) == "string" then
            local registry, tactics = ProjectALife.ActorRegistry,
                ProjectALife.SquadTactics
            local actor = registry and registry.read
                and registry.read(data.ProjectALifeUID) or nil
            local relations = ProjectALife.Relations
            if actor ~= nil and relations ~= nil
                    and type(relations.hostileToPlayer) == "function" then

                if pushed then
                    local talk = ProjectALife.Talk
                    if talk ~= nil and type(talk.onHitByPlayer) == "function" then
                        talk.onHitByPlayer(_wielder, shell, "fists")
                    end
                end
                if forgiven then return end
                local careful = ProjectALife.ModuleCareful
                local reputation = ProjectALife.Reputation
                local playerKey = reputation and reputation.playerKey and reputation.playerKey(_wielder)
                local grudges = actor.memory and actor.memory.hostileToPlayerKeys or {}
                if careful ~= nil and type(careful.turnGroup) == "function" and not grudges[playerKey or ""] then
                    pcall(careful.turnGroup, actor, shell, _wielder, true)
                    Fence.metrics.blowsTurned = (Fence.metrics.blowsTurned or 0) + 1
                end
            end

            perception.noteAttacker(data.ProjectALifeUID, _wielder,
                math.huge, "player")

            if actor ~= nil and tactics ~= nil
                    and type(tactics.reportThreat) == "function" then
                tactics.reportThreat(actor, _wielder, "player", nowMs())
            end
        end
    end)

    if isGrounded(shell) and not Fence.shrugHolds(shell, nowMs()) then
        local now = nowMs()
        local first = Fence.proneFirstMs[shell] or now
        Fence.proneFirstMs[shell] = first
        Fence.proneSinceMs[shell] = math.min(now, first + Fence.proneMaxMs - Fence.groundRestMs)
    end

    local staggerNow = nowMs()
    if not seated and type(shell.isDead) == "function"
            and shell:isDead() ~= true and not isGrounded(shell)
            and staggerNow >= (Fence.nextStaggerAtMs[shell] or 0) then
        local ranged = false
        pcall(function()
            ranged = weapon ~= nil and type(weapon.isAimedFirearm) == "function"
                and weapon:isAimedFirearm() == true
        end)

        local vaulting = false
        pcall(function()
            local state = actionState(shell)
            vaulting = state == "climbfence" or state == "climbwindow"
        end)

        if not vaulting then
            Fence.nextStaggerAtMs[shell] = staggerNow
                + (ranged and Fence.hitReactCooldownMs or Fence.meleeHitReactCooldownMs)
        end
        if not vaulting and (type(ZombRand) ~= "function"
                or ZombRand(100) < (ranged and Fence.rangedHitReactionPercent or Fence.hitReactionPercent)) then
            local scale = Fence.stunScale(shell, staggerNow, weapon)
            if scale > 0 then
                pcall(function()
                    local data = shell:getModData()
                    if type(data) == "table" then
                        data.ProjectALifeStaggerUntilMs = staggerNow + math.floor(Fence.hitReactionMs * scale)
                    end
                end)
                local animations = ProjectALife.Animations
                if animations ~= nil and type(animations.apply) == "function" then
                    local hurt = ProjectALife.HurtAnim
                    local okHurt, handled = false, false
                    if hurt ~= nil then okHurt, handled = pcall(hurt.react, shell, { attacker = _wielder, ranged = ranged }) end
                    if not (okHurt and handled == true) then pcall(animations.apply, shell, "hit_react") end
                end
            end
        end
        if playerBlow then pcall(Fence.hitCover, shell, weapon, staggerNow) end
    end

    local now = nowMs()
    if not shielded and ProjectALife.AudioPolicy.allowsNPC() and now >= (Fence.nextHitReactAtMs[shell] or 0) then
        Fence.nextHitReactAtMs[shell] = now + 700
        pcall(function()
            local female = shell:isFemale() == true
            ProjectALife.AudioPolicy.nearSound(shell, female and "VoiceFemalePainFromHitBlunt"
                or "VoiceMalePainFromHitBlunt", { key = shell })
        end)
    end
end

Fence.goneSweepFrames = 1800
Fence.goneSwept = 0

function Fence.forgetBody(shell)
    if shell == nil or Fence.owned[shell] == true then return false end
    if Fence.fenced[shell] ~= nil then Fence.lower(shell, "gone") end
    Fence.observeSkip[shell] = nil
    Fence.rejected[shell] = nil
    local horde = ProjectALife.HordeRelations
    if horde ~= nil and type(horde.forgetBody) == "function" then horde.forgetBody(shell) end
    local presentation = ProjectALife.AnimationClient
    if presentation ~= nil and type(presentation.forgetBody) == "function" then presentation.forgetBody(shell) end
    return true
end

function Fence.onZombieDead(shell)
    if shell == nil or Fence.owned[shell] == true then return false end
    Fence.metrics.deadForgotten = (Fence.metrics.deadForgotten or 0) + 1
    return Fence.forgetBody(shell)
end

function Fence.liveBodies()
    if type(getCell) ~= "function" then return nil end
    local cellOk, cell = pcall(getCell)
    if not cellOk or cell == nil or cell.getZombieList == nil then return nil end
    local listOk, zombies = pcall(cell.getZombieList, cell)
    if not listOk or zombies == nil or zombies.size == nil or zombies.get == nil then return nil end
    local sizeOk, count = pcall(zombies.size, zombies)
    if not sizeOk or type(count) ~= "number" then return nil end
    local live = {}
    for index = 0, count - 1 do
        local body = zombies:get(index)
        if body ~= nil then live[body] = true end
    end
    return live
end

function Fence.sweepGone()
    local live = Fence.liveBodies()
    if live == nil then return 0 end
    local gone
    for shell in pairs(Fence.observeSkip) do
        if live[shell] == nil and Fence.owned[shell] ~= true then
            gone = gone or {}
            gone[#gone + 1] = shell
        end
    end
    for shell in pairs(Fence.rejected) do
        if live[shell] == nil and Fence.owned[shell] ~= true and Fence.observeSkip[shell] == nil then
            gone = gone or {}
            gone[#gone + 1] = shell
        end
    end
    local dropped = 0
    for index = 1, (gone and #gone or 0) do
        if Fence.forgetBody(gone[index]) then dropped = dropped + 1 end
    end
    local horde = ProjectALife.HordeRelations
    if horde ~= nil and type(horde.sweepGone) == "function" then dropped = dropped + horde.sweepGone(live) end
    local presentation = ProjectALife.AnimationClient
    if presentation ~= nil and type(presentation.sweepGone) == "function" then
        dropped = dropped + presentation.sweepGone(live)
    end
    local sweeper = ProjectALife.LeakSweep
    if sweeper ~= nil then dropped = dropped + sweeper.run(live) end
    Fence.goneSwept = Fence.goneSwept + dropped
    return dropped
end

Fence.calmStates = { idle = true, pathfind = true, walktoward = true, ["walktoward-network"] = true }
Fence.calmEveryNear, Fence.calmEveryFar, Fence.calmFarTiles = 2, 4, 35
Fence.calmTurn = setmetatable({}, { __mode = "k" })
Fence.calmDueMs = setmetatable({}, { __mode = "k" })
Fence.calmGapNearMs, Fence.calmGapFarMs = 30, 60
Fence.roomSquare = setmetatable({}, { __mode = "k" })
Fence.roomPlayerSquare = {}
Fence.roomPassMs = 100
Fence.faceRetryMs = 300
Fence.untrackExtra = { "calmTurn", "calmDueMs", "roomSquare", "faceTraces", "aimTurnHold", "strafeSides",
    "faceOwners", "backFlags", "strafeLatch", "voiceBurstUntilMs", "observeSkip" }

function Fence.roomPassDue()
    if Fence.perf.p16 ~= true then return true end
    local now = nowMs()
    local due = Fence.roomPassAtMs
    if due ~= nil and now < due and now >= due - Fence.roomPassMs then return false end
    Fence.roomPassAtMs = now + Fence.roomPassMs
    return true
end

function Fence.calmHold(shell, now)
    if Fence.perf.p16 ~= true then return false end
    local due = Fence.calmDueMs[shell]
    if due == nil or now >= due or now < due - 8 * Fence.calmGapFarMs then return false end
    Fence.metrics.calmHzSkips = (Fence.metrics.calmHzSkips or 0) + 1
    return true
end

function Fence.calmStamp(shell, now, far, perf)
    if Fence.perf.p16 ~= true then return end
    local gap = far and Fence.calmGapFarMs or Fence.calmGapNearMs
    if perf ~= nil and (perf.level or 0) > 0 then gap = gap * perf.shed("fenceCalm") end
    Fence.calmDueMs[shell] = now + gap
end

function Fence.noteUntrack(shell)
    if Fence.owned[shell] ~= true then return end
    local m = Fence.metrics
    m.untracked = (m.untracked or 0) + 1
    if type(shell.isDead) ~= "function" then return end
    local ok, dead = pcall(shell.isDead, shell)
    if ok and dead == true then m.untrackedDead = (m.untrackedDead or 0) + 1 end
end

function Fence.dropExtras(shell)
    local list = Fence.untrackExtra
    for index = 1, #list do
        local tbl = Fence[list[index]]
        if type(tbl) == "table" then tbl[shell] = nil end
    end
end

function Fence.countKeys(tbl)
    local n = 0
    if type(tbl) ~= "table" then return 0 end
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

function Fence.trackedLine()
    local tables, entries, widest, widestName = 0, 0, 0, "-"
    for name, value in pairs(Fence) do
        if type(value) == "table" then
            local meta = getmetatable(value)
            if type(meta) == "table" and meta.__mode ~= nil then
                local n = Fence.countKeys(value)
                tables, entries = tables + 1, entries + n
                if n > widest then widest, widestName = n, tostring(name) end
            end
        end
    end
    local m = Fence.metrics
    local investigation = ProjectALife.Investigation
    local marks = -1
    if investigation ~= nil and type(investigation.marks) == "table" then marks = #investigation.marks end
    return "owned=" .. tostring(Fence.countKeys(Fence.owned)) .. " rejected=" .. tostring(Fence.countKeys(Fence.rejected))
        .. " observeSkip=" .. tostring(Fence.countKeys(Fence.observeSkip)) .. " fenced=" .. tostring(Fence.countKeys(Fence.fenced))
        .. " tables=" .. tostring(tables) .. " entries=" .. tostring(entries) .. " widest=" .. widestName .. ":" .. tostring(widest)
        .. " untracked=" .. tostring(m.untracked or 0) .. " untrackedDead=" .. tostring(m.untrackedDead or 0)
        .. " deadForgotten=" .. tostring(m.deadForgotten or 0) .. " goneSwept=" .. tostring(Fence.goneSwept or 0)
        .. " calmSkips=" .. tostring(m.calmSkips or 0) .. " calmHzSkips=" .. tostring(m.calmHzSkips or 0)
        .. " applies=" .. tostring(m.updates or 0) .. " marks=" .. tostring(marks) .. (Fence.srvProbe ~= nil and Fence.srvProbe() or "") .. " p16=" .. tostring(Fence.perf.p16 == true) .. Fence.lodProbe()
end

Fence.meleeCarriers = { melee = true, spear = true, unarmed = true }

function Fence.meleeOpen(data)
    if Fence.perf.p13 ~= true then return false end
    local phase = data.ProjectALifeCombatPhase
    if phase == nil or phase == "idle" or phase == "" or phase == "aborted" then return false end
    local carry = data.ProjectALifeWeaponClass
    return carry == nil or Fence.meleeCarriers[carry] == true
end

function Fence.calmPhase(data)
    if Fence.meleeOpen(data) then return "idle" end
    return data.ProjectALifeCombatPhase
end

function Fence.calmData(data, now)
    local phase = Fence.calmPhase(data)
    if phase ~= nil and phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return false end
    if data.ProjectALifeAimAtX ~= nil or data.ProjectALifeAimAtY ~= nil or data.ProjectALifeAimWalk == true
            or data.ProjectALifeStaggerUntilMs ~= nil or data.ProjectALifeInjuryAnchorX ~= nil
            or data.ProjectALifeFootworkUntilMs ~= nil or data.ProjectALifeHeldAct ~= nil or data.ProjectALifeCorpseOf ~= nil then
        return false
    end
    if (tonumber(data.ProjectALifeBiteUntilMs) or 0) > now or (tonumber(data.ProjectALifeDownedUntilMs) or 0) > now then return false end
    local held = data.ProjectALifeHeldBump
    return held == nil or held == ""
end

function Fence.calmFar(shell, now)
    local lod = ProjectALife.ZombieLod
    if lod == nil or type(lod.refresh) ~= "function" or type(lod.players) ~= "table" then return false end
    local at = lod.refreshAt
    if at == nil or now >= at or now < at - 2 * (lod.refreshMs or 500) then lod.refresh(now) end
    local count = lod.playerCount or 0
    if count <= 0 then return false end
    local x, y = shell:getX(), shell:getY()
    local limit = Fence.calmFarTiles * Fence.calmFarTiles
    for index = 1, count do
        local row = lod.players[index]
        local dx, dy = x - row.x, y - row.y
        if dx * dx + dy * dy <= limit then return false end
    end
    return true
end

Fence.calmReasons = {}
Fence.calmReasonCount, Fence.calmReasonCap = 0, 40

function Fence.diagOn()
    local gate = ProjectALife.DiagGate
    return type(gate) == "table" and type(gate.on) == "function" and gate.on() == true
end

function Fence.calmNote(reason)
    local reasons = Fence.calmReasons
    local count = reasons[reason]
    if count == nil then
        if Fence.calmReasonCount >= Fence.calmReasonCap then
            reason = "other"
            count = reasons.other or 0
        else
            Fence.calmReasonCount = Fence.calmReasonCount + 1
            count = 0
        end
    end
    reasons[reason] = count + 1
end

function Fence.calmWhyHit(shell)
    if Fence.pendingHit[shell] ~= nil then return "hit_pending" end
    if Fence.reactionRecovery[shell] then return "recovery" end
    if Fence.hitAudioPending[shell] ~= nil then return "hit_audio" end
    if Fence.proneSinceMs[shell] ~= nil then return "prone" end
    return "stuck"
end

function Fence.calmWhyData(data, now)
    local phase = Fence.calmPhase(data)
    if phase ~= nil and phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return "phase:" .. tostring(phase) end
    if data.ProjectALifeAimAtX ~= nil or data.ProjectALifeAimAtY ~= nil then return "aim_point" end
    if data.ProjectALifeAimWalk == true then return "aim_walk" end
    if data.ProjectALifeStaggerUntilMs ~= nil then return "stagger" end
    if data.ProjectALifeInjuryAnchorX ~= nil then return "injury" end
    if data.ProjectALifeFootworkUntilMs ~= nil then return "footwork" end
    if data.ProjectALifeHeldAct ~= nil then return "held_act" end
    if data.ProjectALifeCorpseOf ~= nil then return "corpse" end
    if (tonumber(data.ProjectALifeBiteUntilMs) or 0) > now then return "bite" end
    if (tonumber(data.ProjectALifeDownedUntilMs) or 0) > now then return "downed" end
    local held = data.ProjectALifeHeldBump
    if held ~= nil and held ~= "" then return "held_bump" end
    return nil
end

function Fence.calmWhyState(shell, data, now)
    if now >= (Fence.nextPaceRefreshAtMs[shell] or 0) then return "pace" end
    if now < (Fence.hitWindowUntilMs[shell] or 0) then return "hit_window" end
    local why = Fence.calmWhyData(data, now)
    if why ~= nil then return why end
    return "state:" .. tostring(actionState(shell))
end

function Fence.calmWhyLine()
    local reasons, rows, total = Fence.calmReasons, {}, 0
    for reason, count in pairs(reasons) do
        rows[#rows + 1] = reason
        total = total + count
    end
    table.sort(rows, function(a, b)
        if reasons[a] ~= reasons[b] then return reasons[a] > reasons[b] end
        return a < b
    end)
    local parts = { "total=" .. tostring(total) }
    for index = 1, math.min(#rows, 24) do parts[#parts + 1] = rows[index] .. "=" .. tostring(reasons[rows[index]]) end
    parts[#parts + 1] = "on=" .. tostring(Fence.perf.why == true)
    return table.concat(parts, " ")
end

function Fence.calmSkip(shell, data)
    if Fence.perf.calm ~= true or type(data) ~= "table" then
        if Fence.perf.why == true then Fence.calmNote("off") end
        return false
    end
    local gate = ProjectALife.AnimAimGate
    if gate ~= nil and Fence.jitterOn() and gate.aiming(shell, data) then
        Fence.calmTurn[shell] = nil
        if Fence.perf.why == true then Fence.calmNote("aiming") end
        return false
    end
    if Fence.pendingHit[shell] ~= nil or Fence.reactionRecovery[shell] or Fence.hitAudioPending[shell] ~= nil
            or Fence.proneSinceMs[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil then
        Fence.calmTurn[shell] = nil
        if Fence.perf.why == true then Fence.calmNote(Fence.calmWhyHit(shell)) end
        return false
    end
    local now = nowMs()
    if now >= (Fence.nextPaceRefreshAtMs[shell] or 0) or now < (Fence.hitWindowUntilMs[shell] or 0)
            or not Fence.calmData(data, now) or Fence.calmStates[actionState(shell)] ~= true then
        Fence.calmTurn[shell] = nil
        if Fence.perf.why == true then Fence.calmNote(Fence.calmWhyState(shell, data, now)) end
        return false
    end
    local turn = Fence.calmTurn[shell]
    if turn == nil or turn <= 1 then
        if turn ~= nil and Fence.calmHold(shell, now) then
            Fence.metrics.calmSkips = (Fence.metrics.calmSkips or 0) + 1
            if Fence.perf.why == true then Fence.calmNote("skip_held") end
            if Fence.perf.p13 == true and Fence.meleeOpen(data) then
                Fence.metrics.meleeSkips = (Fence.metrics.meleeSkips or 0) + 1
            end
            return true
        end
        local farOk, far = pcall(Fence.calmFar, shell, now)
        Fence.calmTurn[shell] = farOk and far == true and Fence.calmEveryFar or Fence.calmEveryNear
        local perf = ProjectALife.Perf
        if perf ~= nil and (perf.level or 0) > 0 then Fence.calmTurn[shell] = math.ceil(Fence.calmTurn[shell] * perf.shed("fenceCalm")) end
        Fence.calmStamp(shell, now, farOk and far == true, perf)
        if Fence.perf.why == true then Fence.calmNote(turn == nil and "calm_first" or "calm_turn") end
        return false
    end
    Fence.calmTurn[shell] = turn - 1
    Fence.metrics.calmSkips = (Fence.metrics.calmSkips or 0) + 1
    if Fence.perf.why == true then Fence.calmNote("skip") end
    if Fence.perf.p13 == true and Fence.meleeOpen(data) then
        Fence.metrics.meleeSkips = (Fence.metrics.meleeSkips or 0) + 1
    end
    return true
end

Fence.bodyLod = { nearTiles = 12, farTiles = 25, midMs = 50, farMs = 100, moveMs = 50, hostileTiles = 20,
    bandMs = 250, zombieMs = 500, zombieSlice = 256, hitMs = 3000, shotMs = 3000, cell = 20, cap = 512, playerCap = 32 }
Fence.lodArmMs, Fence.lodGap, Fence.lodRev, Fence.lodRows = {}, {}, {}, 0
Fence.lodScene = { atMs = nil, count = 0, locals = 0, rows = {}, zombieAtMs = nil, grid = {}, gridOk = false, zombies = 0 }
Fence.lodHotKinds = { combat = true, retreat = true, recovering = true }

function Fence.spanOn(probe)
    if Fence.perf.spans == true then return probe.handlerSampling == true end
    return probe.sampling == true
end

function Fence.lodForget(shell)
    if shell == nil then return end
    if Fence.lodGap[shell] ~= nil and Fence.lodRows > 0 then Fence.lodRows = Fence.lodRows - 1 end
    Fence.lodGap[shell], Fence.lodArmMs[shell], Fence.lodRev[shell] = nil, nil, nil
    Fence.warmSince[shell], Fence.warmSkips[shell] = nil, nil
    Fence.unseenRows[shell] = nil
    Fence.tierRows[shell] = nil
    Fence.budgetForget(shell)
end

function Fence.lodWake(shell)
    if Fence.lodArmMs[shell] ~= nil then Fence.lodArmMs[shell] = nil end
    if Fence.warmSince[shell] ~= nil then Fence.warmSince[shell] = nil end
    Fence.metrics.lodAwake = (Fence.metrics.lodAwake or 0) + 1
    return false
end

function Fence.lodCalm(shell, data, now)
    local phase = data.ProjectALifeCombatPhase
    if phase ~= nil and phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return false end
    if not Fence.calmData(data, now) then return false end
    local gate = ProjectALife.AnimAimGate
    if gate ~= nil and type(gate.aiming) == "function" and gate.aiming(shell, data) then return false end
    local posture = data.ProjectALifeDangerPosture
    if posture ~= nil and posture ~= "relaxed" then return false end
    if now < (tonumber(data.ProjectALifeThreatKnownUntilMs) or 0) or now < (tonumber(data.ProjectALifeSuppressUntilMs) or 0)
            or now < (tonumber(data.ProjectALifeCqbPoseUntilMs) or 0) or data.ProjectALifeManeuverPin ~= nil then
        return false
    end
    local rules = Fence.bodyLod
    if now - (tonumber(data.ProjectALifeLastHitAtMs) or -1e12) < rules.hitMs
            or now - (tonumber(data.ProjectALifeLastShotAtMs) or -1e12) < rules.shotMs then
        return false
    end
    local order = data.ProjectALifeSimulation
    local revision = nil
    if type(order) == "table" then revision = order.revision end
    if revision ~= Fence.lodRev[shell] then
        Fence.lodRev[shell] = revision
        return false
    end
    local uid = data.ProjectALifeUID
    if type(uid) == "string" then
        local decisions = ProjectALife.DecisionLoop
        local state = nil
        if decisions ~= nil and type(decisions.states) == "table" then state = decisions.states[uid] end
        if type(state) == "table" and Fence.lodHotKinds[state.kind] == true then return false end
        local perception = ProjectALife.Perception
        local held = nil
        if perception ~= nil and type(perception.attackers) == "table" then held = perception.attackers[uid] end
        if type(held) == "table" and now < (tonumber(held.untilMs) or 0) then return false end
    end
    local combat = ProjectALife.Combat
    if combat ~= nil and type(combat.postureUntilMs) == "table" and now < (tonumber(combat.postureUntilMs[shell]) or 0) then
        return false
    end
    return true
end

function Fence.lodOnline(list, rows, count)
    local size = list:size()
    local cap = Fence.bodyLod.playerCap
    local locals = count
    for index = 0, size - 1 do
        if count >= cap then break end
        local player = list:get(index)
        if player ~= nil and type(player.getX) == "function" and type(player.getY) == "function" then
            local known = false
            for scan = 1, locals do
                if rows[scan].body == player then
                    known = true
                    break
                end
            end
            if not known then
                count = count + 1
                local row = rows[count]
                if row == nil then
                    row = {}
                    rows[count] = row
                end
                row.x, row.y, row.index, row.body = player:getX(), player:getY(), nil, player
            end
        end
    end
    return count
end

function Fence.lodPlayers(now)
    local scene = Fence.lodScene
    local rules = Fence.bodyLod
    local at = scene.atMs
    if at ~= nil and now < at and now >= at - rules.bandMs then return scene end
    scene.atMs = now + rules.bandMs
    local rows, count = scene.rows, 0
    if type(getSpecificPlayer) == "function" then
        local active = 1
        if type(getNumActivePlayers) == "function" then active = tonumber(getNumActivePlayers()) or 1 end
        for index = 0, math.min(4, math.max(1, active)) - 1 do
            local player = getSpecificPlayer(index)
            if player ~= nil and type(player.getX) == "function" and type(player.getY) == "function" then
                count = count + 1
                local row = rows[count]
                if row == nil then
                    row = {}
                    rows[count] = row
                end
                row.x, row.y, row.index, row.body = player:getX(), player:getY(), index, player
            end
        end
    end
    scene.locals = count
    if type(getOnlinePlayers) == "function" then
        local ok, list = pcall(getOnlinePlayers)
        if ok and list ~= nil and list.size ~= nil and list.get ~= nil then
            local listed, more = pcall(Fence.lodOnline, list, rows, count)
            if listed and type(more) == "number" then count = more end
        end
    end
    for index = count + 1, #rows do rows[index].body = nil end
    scene.count = count
    return scene
end

function Fence.lodZombieGrid(scene, now)
    local rules = Fence.bodyLod
    if scene.building == nil then
        if type(getCell) ~= "function" then return false end
        local world = getCell()
        if world == nil or world.getZombieList == nil then return false end
        local list = world:getZombieList()
        if list == nil then return false end
        scene.building, scene.buildList, scene.buildAt, scene.buildCount = {}, list, 0, 0
    end
    local grid, list = scene.building, scene.buildList
    local size = list:size()
    local cell = math.max(rules.cell, rules.hostileTiles)
    local stop = math.min(size, scene.buildAt + rules.zombieSlice)
    local count = scene.buildCount
    for index = scene.buildAt, stop - 1 do
        local zombie = list:get(index)
        if zombie ~= nil and Fence.owned[zombie] ~= true then
            local zx, zy = zombie:getX(), zombie:getY()
            local key = math.floor(zx / cell) * 100000 + math.floor(zy / cell)
            local bucket = grid[key]
            if bucket == nil then
                bucket = { n = 0 }
                grid[key] = bucket
            end
            local n = bucket.n + 1
            bucket.n = n
            bucket[2 * n - 1], bucket[2 * n] = zx, zy
            count = count + 1
        end
    end
    scene.buildAt, scene.buildCount = stop, count
    if stop >= size then
        scene.grid, scene.gridOk, scene.zombies = grid, true, count
        scene.building, scene.buildList = nil, nil
        scene.zombieAtMs = now + rules.zombieMs
    end
    return true
end

function Fence.lodHostile(x, y, now)
    local rules = Fence.bodyLod
    if rules.hostileTiles <= 0 then return false end
    local scene = Fence.lodScene
    local at = scene.zombieAtMs
    if scene.building ~= nil or at == nil or now >= at or now < at - rules.zombieMs then
        local ok, done = pcall(Fence.lodZombieGrid, scene, now)
        if not ok or done ~= true then
            scene.building, scene.buildList, scene.grid, scene.gridOk = nil, nil, {}, false
            scene.zombieAtMs = now + rules.zombieMs
        end
    end
    if scene.gridOk ~= true then return true end
    local cell = math.max(rules.cell, rules.hostileTiles)
    local bx, by = math.floor(x / cell), math.floor(y / cell)
    local reach = rules.hostileTiles * rules.hostileTiles
    local grid = scene.grid
    for gx = bx - 1, bx + 1 do
        for gy = by - 1, by + 1 do
            local bucket = grid[gx * 100000 + gy]
            if bucket ~= nil then
                for index = 1, bucket.n do
                    local dx, dy = x - bucket[2 * index - 1], y - bucket[2 * index]
                    if dx * dx + dy * dy <= reach then return true end
                end
            end
        end
    end
    return false
end

function Fence.lodSeen(shell, scene, x, y, far2)
    if type(shell.getCurrentSquare) ~= "function" then return true end
    local square = shell:getCurrentSquare()
    if square == nil or type(square.isCanSee) ~= "function" then return true end
    for index = 1, scene.locals do
        local row = scene.rows[index]
        local dx, dy = x - row.x, y - row.y
        if dx * dx + dy * dy <= far2 and square:isCanSee(row.index) == true then return true end
    end
    return false
end

function Fence.lodBandGap(shell, now)
    local scene = Fence.lodPlayers(now)
    if scene.count <= 0 then return 0 end
    local rules = Fence.bodyLod
    local x, y = shell:getX(), shell:getY()
    local near2, far2 = rules.nearTiles * rules.nearTiles, rules.farTiles * rules.farTiles
    local localMid, remoteMid = false, false
    for index = 1, scene.count do
        local row = scene.rows[index]
        local dx, dy = x - row.x, y - row.y
        local flat = dx * dx + dy * dy
        if flat <= near2 then return 0 end
        if flat <= far2 then
            if index <= scene.locals then localMid = true else remoteMid = true end
        end
    end
    if Fence.lodHostile(x, y, now) then return 0 end
    if remoteMid then return rules.midMs end
    if localMid and Fence.lodSeen(shell, scene, x, y, far2) then return rules.midMs end
    return rules.farMs
end

function Fence.lodGapFor(shell, now, state)
    local rules = Fence.bodyLod
    local row = Fence.lodGap[shell]
    if row == nil then
        if Fence.lodRows >= rules.cap then
            Fence.lodGap, Fence.lodArmMs, Fence.lodRev, Fence.lodRows = {}, {}, {}, 0
            Fence.warmSince, Fence.warmSkips = {}, {}
        end
        row = { untilMs = nil, gap = 0 }
        Fence.lodGap[shell] = row
        Fence.lodRows = Fence.lodRows + 1
    end
    local at = row.untilMs
    if at == nil or now >= at or now < at - rules.bandMs then
        row.untilMs = now + rules.bandMs
        local ok, gap = pcall(Fence.lodBandGap, shell, now)
        row.gap = 0
        if ok and type(gap) == "number" then row.gap = gap end
        row.warm = nil
        if row.gap == 0 and Fence.warmOn() then
            local okWarm, warm = pcall(Fence.warmBand, shell, now)
            if okWarm and type(warm) == "number" and warm > 0 then row.warm = warm end
        end
    end
    local gap = row.gap
    if gap > rules.moveMs and state ~= "idle" then gap = rules.moveMs end
    return gap
end

function Fence.lodHold(shell, data)
    if type(data) ~= "table" then return false end
    if Fence.pendingHit[shell] ~= nil or Fence.reactionRecovery[shell] or Fence.hitAudioPending[shell] ~= nil
            or Fence.proneSinceMs[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil then
        return Fence.lodWake(shell)
    end
    local now = nowMs()
    local cached = Fence.lodGap[shell]
    if cached ~= nil and cached.warm ~= nil and Fence.perf.warm == true then cached = nil end
    if cached ~= nil and cached.gap <= 0 then
        local at = cached.untilMs
        if at ~= nil and now < at and now >= at - Fence.bodyLod.bandMs then return Fence.lodWake(shell) end
    end
    if now < (Fence.hitWindowUntilMs[shell] or 0) or not Fence.lodCalm(shell, data, now) then return Fence.lodWake(shell) end
    local state = actionState(shell)
    if Fence.calmStates[state] ~= true then return Fence.lodWake(shell) end
    local gap = Fence.lodGapFor(shell, now, state)
    local warmRow = Fence.lodGap[shell]
    if gap <= 0 and warmRow ~= nil and warmRow.warm ~= nil then return Fence.warmHold(shell, now, warmRow.warm) end
    if gap <= 0 then return Fence.lodWake(shell) end
    local m = Fence.metrics
    local armed = Fence.lodArmMs[shell]
    if armed ~= nil and now >= armed and now - armed < gap then
        m.lodHeld = (m.lodHeld or 0) + 1
        return true
    end
    Fence.lodArmMs[shell] = now
    m.lodFull = (m.lodFull or 0) + 1
    return false
end

Fence.warmLod = { calmMs = 3000, ms = 50, stride = 2, zombieTiles = 8, tier = 4 }
Fence.warmSince, Fence.warmSkips = {}, {}

function Fence.warmOn()
    if Fence.perf.warm ~= true then return false end
    local perf = ProjectALife.Perf
    return perf ~= nil and (tonumber(perf.index) or 1) >= Fence.warmLod.tier
end

function Fence.warmBand(shell, now)
    local scene = Fence.lodPlayers(now)
    local rules, lod = Fence.warmLod, Fence.bodyLod
    if (scene.count or 0) < 1 then return nil end
    local x, y = shell:getX(), shell:getY()
    local near = lod.nearTiles * lod.nearTiles
    local inside = false
    for index = 1, scene.count do
        local row = scene.rows[index]
        local dx, dy = x - row.x, y - row.y
        if dx * dx + dy * dy <= near then
            inside = true
            break
        end
    end
    if not inside then return nil end
    if not Fence.lodHostile(x, y, now) then return rules.ms end
    if scene.gridOk ~= true then return nil end
    local size = math.max(lod.cell, lod.hostileTiles)
    local cx0, cy0 = math.floor(x / size), math.floor(y / size)
    local reach = rules.zombieTiles * rules.zombieTiles
    for cx = cx0 - 1, cx0 + 1 do
        for cy = cy0 - 1, cy0 + 1 do
            local bucket = scene.grid[cx * 100000 + cy]
            if bucket ~= nil then
                for slot = 1, bucket.n do
                    local ex, ey = x - bucket[2 * slot - 1], y - bucket[2 * slot]
                    if ex * ex + ey * ey <= reach then return nil end
                end
            end
        end
    end
    return rules.ms
end

function Fence.warmHold(shell, now, ms)
    if not Fence.warmOn() then return Fence.lodWake(shell) end
    local since = Fence.warmSince[shell]
    if since == nil or now < since then
        Fence.warmSince[shell] = now
        return false
    end
    if now - since <= Fence.warmLod.calmMs then return false end
    local m = Fence.metrics
    local armed = Fence.lodArmMs[shell]
    local skips = Fence.warmSkips[shell] or 0
    if armed ~= nil and now >= armed and (now - armed < ms or skips > 0) then
        if skips > 0 then Fence.warmSkips[shell] = skips - 1 end
        m.warmHeld = (m.warmHeld or 0) + 1
        return true
    end
    Fence.lodArmMs[shell] = now
    Fence.warmSkips[shell] = Fence.warmLod.stride - 1
    m.warmFull = (m.warmFull or 0) + 1
    return false
end

function Fence.warmProbe()
    if Fence.perf.warm ~= true then return "" end
    local m = Fence.metrics
    return " warmHeld=" .. tostring(m.warmHeld or 0) .. " warmFull=" .. tostring(m.warmFull or 0)
end

function Fence.lodProbe()
    if Fence.perf.lod ~= true then return "" end
    local m = Fence.metrics
    return " lodHeld=" .. tostring(m.lodHeld or 0) .. " lodFull=" .. tostring(m.lodFull or 0)
        .. " lodAwake=" .. tostring(m.lodAwake or 0) .. " lodBodies=" .. tostring(Fence.lodRows)
        .. " lodZombies=" .. tostring(Fence.lodScene.zombies or 0) .. Fence.warmProbe()
end

Fence.budgetRules = { cap = 512, rankMs = 500 }
Fence.budgetArm, Fence.budgetSkip, Fence.budgetRows, Fence.budgetSeq = {}, {}, 0, 0
Fence.budgetNear, Fence.budgetNearOk, Fence.budgetList, Fence.budgetRankAtMs, Fence.budgetWhy = {}, false, {}, nil, nil
Fence.budgetHotPhases = { aim = true, windup = true, recovery = true, cycle_action = true, land = true }

function Fence.budgetLevel()
    local perf = ProjectALife.Perf
    local b = nil
    if perf ~= nil then b = perf.budget end
    if type(b) ~= "table" or (tonumber(b.step) or 0) <= 0 then return nil end
    if (tonumber(perf.index) or 1) < (tonumber(b.tier) or 4) then return nil end
    return b
end

function Fence.budgetClear()
    Fence.budgetArm, Fence.budgetSkip, Fence.budgetRows = {}, {}, 0
    Fence.budgetNear, Fence.budgetNearOk, Fence.budgetRankAtMs = {}, false, nil
    for index = #Fence.budgetList, 1, -1 do Fence.budgetList[index] = nil end
end

function Fence.budgetForget(shell)
    if Fence.budgetArm[shell] == nil then return end
    Fence.budgetArm[shell], Fence.budgetSkip[shell] = nil, nil
    if Fence.budgetRows > 0 then Fence.budgetRows = Fence.budgetRows - 1 end
end

function Fence.budgetVsPlayer(data, now)
    local uid = data.ProjectALifeUID
    local decisions = ProjectALife.DecisionLoop
    if type(uid) ~= "string" or decisions == nil or type(decisions.states) ~= "table" then
        local phase = data.ProjectALifeCombatPhase
        return phase ~= nil and phase ~= "" and phase ~= "idle" and phase ~= "aborted"
    end
    local state = decisions.states[uid]
    if type(state) == "table" then
        if state.threatKind == "player" then return true end
        local threat = state.threat
        if threat ~= nil and type(instanceof) == "function" and instanceof(threat, "IsoPlayer") then return true end
    else
        local phase = data.ProjectALifeCombatPhase
        if phase ~= nil and phase ~= "" and phase ~= "idle" and phase ~= "aborted" then return true end
    end
    local perception = ProjectALife.Perception
    local held = nil
    if perception ~= nil and type(perception.attackers) == "table" then held = perception.attackers[uid] end
    return type(held) == "table" and held.kind == "player" and now < (tonumber(held.untilMs) or 0)
end

function Fence.budgetNearest(shell, now, tiles)
    local x, y = shell:getX(), shell:getY()
    if not Fence.lodHostile(x, y, now) then return math.huge end
    local scene = Fence.lodScene
    if scene.gridOk ~= true then return 0 end
    local lod = Fence.bodyLod
    local size = math.max(lod.cell, lod.hostileTiles)
    local cx0, cy0 = math.floor(x / size), math.floor(y / size)
    local best = tiles * tiles
    local found = math.huge
    for cx = cx0 - 1, cx0 + 1 do
        for cy = cy0 - 1, cy0 + 1 do
            local bucket = scene.grid[cx * 100000 + cy]
            if bucket ~= nil then
                for slot = 1, bucket.n do
                    local ex, ey = x - bucket[2 * slot - 1], y - bucket[2 * slot]
                    local d = ex * ex + ey * ey
                    if d <= best then
                        best, found = d, d
                    end
                end
            end
        end
    end
    return found
end

function Fence.budgetHot(shell, data, now, b)
    if Fence.reactionRecovery[shell] or Fence.pendingHit[shell] ~= nil or Fence.hitAudioPending[shell] ~= nil
            or Fence.proneSinceMs[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil then
        return true
    end
    if now < (Fence.hitWindowUntilMs[shell] or 0) then return true end
    if data.ProjectALifeCompanion == true then return true end
    local phase = data.ProjectALifeCombatPhase
    if phase ~= nil and Fence.budgetHotPhases[phase] == true then return true end
    if Fence.calmStates[actionState(shell)] ~= true then return true end
    local hotMs = tonumber(b.hotMs) or 1000
    local hitAt, shotAt = tonumber(data.ProjectALifeLastHitAtMs), tonumber(data.ProjectALifeLastShotAtMs)
    if (hitAt ~= nil and now - hitAt < hotMs) or (shotAt ~= nil and now - shotAt < hotMs) then return true end
    local gate = ProjectALife.AnimAimGate
    if gate ~= nil and type(gate.aiming) == "function" and gate.aiming(shell, data) then return true end
    return Fence.budgetVsPlayer(data, now)
end

function Fence.budgetFar(shell, now, tiles)
    local scene = Fence.lodPlayers(now)
    if (scene.count or 0) < 1 then return false end
    local x, y = shell:getX(), shell:getY()
    local reach = tiles * tiles
    for index = 1, scene.count do
        local row = scene.rows[index]
        local dx, dy = x - row.x, y - row.y
        if dx * dx + dy * dy <= reach then return false end
    end
    return true
end

function Fence.budgetIdle(data)
    local phase = data.ProjectALifeCombatPhase
    if phase ~= nil and phase ~= "" and phase ~= "idle" and phase ~= "aborted" then return false end
    local uid = data.ProjectALifeUID
    local decisions = ProjectALife.DecisionLoop
    if type(uid) == "string" and decisions ~= nil and type(decisions.states) == "table" then
        local state = decisions.states[uid]
        if type(state) == "table" and Fence.lodHotKinds[tostring(state.kind)] == true then return false end
    end
    return true
end

function Fence.budgetCloser(left, right)
    return left.d < right.d
end

function Fence.budgetRank(now, n)
    local at = Fence.budgetRankAtMs
    if at ~= nil and now >= at and now - at < Fence.budgetRules.rankMs then return Fence.budgetNear end
    Fence.budgetRankAtMs = now
    local scene = Fence.lodPlayers(now)
    local near = {}
    Fence.budgetNear, Fence.budgetNearOk = near, false
    local locals = scene.locals or 0
    if locals < 1 then return near end
    local list, count, cap = Fence.budgetList, 0, Fence.budgetRules.cap
    for shell, flag in pairs(Fence.owned) do
        if count >= cap then break end
        if flag == true and type(shell) ~= "boolean" and shell.getX ~= nil then
            local x, y = shell:getX(), shell:getY()
            local best = math.huge
            for index = 1, locals do
                local row = scene.rows[index]
                local dx, dy = x - row.x, y - row.y
                local d = dx * dx + dy * dy
                if d < best then best = d end
            end
            count = count + 1
            local row = list[count]
            if row == nil then
                row = {}
                list[count] = row
            end
            row.shell, row.d = shell, best
        end
    end
    for index = #list, count + 1, -1 do list[index] = nil end
    table.sort(list, Fence.budgetCloser)
    for index = 1, math.min(n, count) do near[list[index].shell] = true end
    for index = 1, count do list[index].shell = nil end
    Fence.budgetNearOk = true
    return near
end

function Fence.budgetCapped(shell, now, b)
    local near = Fence.budgetRank(now, tonumber(b.cap) or 0)
    return Fence.budgetNearOk == true and near[shell] ~= true
end

function Fence.budgetStride(shell, data, now, b)
    local stride, why = 1, nil
    local close = tonumber(b.contactTiles) or 3
    local touch = tonumber(b.touchTiles) or 1.5
    local nearest = Fence.budgetNearest(shell, now, close)
    if nearest <= touch * touch then
        Fence.budgetWhy = "touch"
        return 1
    end
    if Fence.perf.budget == true and nearest > close * close then
        local far = tonumber(b.far) or 1
        if far > stride and Fence.budgetFar(shell, now, tonumber(b.farTiles) or 10) then stride, why = far, "far" end
        local idle = tonumber(b.idle) or 1
        if idle > stride and Fence.budgetIdle(data) then stride, why = idle, "idle" end
    end
    local capStride = tonumber(b.capStride) or 1
    if Fence.perf.budgetCap == true and (tonumber(b.cap) or 0) > 0 and capStride > stride and Fence.budgetCapped(shell, now, b) then
        stride, why = capStride, "cap"
    end
    local frames = tonumber(b.fenceFrames) or 1
    if stride > frames then stride = frames end
    Fence.budgetWhy = why
    return stride
end

function Fence.budgetHold(shell, data)
    local b = Fence.budgetLevel()
    if b == nil then
        if Fence.budgetRows > 0 or Fence.budgetNearOk == true then Fence.budgetClear() end
        return false
    end
    if type(data) ~= "table" then return false end
    local widen = Fence.perf.budget == true and ((tonumber(b.far) or 1) > 1 or (tonumber(b.idle) or 1) > 1)
    local capped = Fence.perf.budgetCap == true and (tonumber(b.cap) or 0) > 0 and (tonumber(b.capStride) or 1) > 1
    if not widen and not capped then
        if Fence.budgetRows > 0 then Fence.budgetClear() end
        return false
    end
    local now = nowMs()
    local m = Fence.metrics
    local stride = 1
    Fence.budgetWhy = nil
    if Fence.budgetHot(shell, data, now, b) then
        m.budgetHot = (m.budgetHot or 0) + 1
    else
        stride = Fence.budgetStride(shell, data, now, b)
    end
    local armed, skips = Fence.budgetArm[shell], Fence.budgetSkip[shell] or 0
    if skips > stride - 1 then skips = stride - 1 end
    if stride > 1 and armed ~= nil and skips > 0 and now >= armed and now - armed < (tonumber(b.fenceMaxGapMs) or 0) then
        Fence.budgetSkip[shell] = skips - 1
        m.budgetHeld = (m.budgetHeld or 0) + 1
        if Fence.budgetWhy == "cap" then m.budgetCapHeld = (m.budgetCapHeld or 0) + 1 end
        return true
    end
    if armed == nil then
        if Fence.budgetRows >= Fence.budgetRules.cap then Fence.budgetArm, Fence.budgetSkip, Fence.budgetRows = {}, {}, 0 end
        Fence.budgetRows = Fence.budgetRows + 1
        Fence.budgetSeq = (Fence.budgetSeq + 1) % 9973
        Fence.budgetSkip[shell] = Fence.budgetSeq % stride
    else
        Fence.budgetSkip[shell] = stride - 1
    end
    Fence.budgetArm[shell] = now
    m.budgetFull = (m.budgetFull or 0) + 1
    return false
end

function Fence.handsRecheck(shell)
    if Fence.callShell == shell and shell ~= nil and not Fence.callSide().client then return end
    if Fence.owned[shell] ~= true or type(isClient) ~= "function" or not isClient() then return end
    local hands = ProjectALife.TraversalHands
    if hands ~= nil then pcall(hands.prepare, shell) end
end

function Fence.perfdOn()
    if Fence.perf.aifence == true then return Fence.perf.perfd == true end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perfd_fence_quick_sampled")
end

function Fence.perfbOn()
    if Fence.perf.aifence == true then return Fence.perf.perfb == true end
    local lab = ProjectALife.Experiments
    local row = lab ~= nil and lab.features ~= nil and lab.features.perfb_zombie_handlers or nil
    return row ~= nil and row.enabled == true
end

function Fence.zombieEntry(shell)
    local probe = ProjectALife.Profiler
    if Fence.quietReady == true and Fence.observersLive ~= true and Fence.rejected[shell] == true
            and Fence.owned[shell] ~= true and Fence.fenced[shell] == nil then
        local simulation = ProjectALife.ShellSimulation
        if simulation == nil or simulation.retireUntilMs == nil then return end
    end
    if Fence.perf.frame == true then
        if shell ~= nil and Fence.owned[shell] == true then return Fence.ownedEntry(shell) end
        if Fence.callShell ~= nil then Fence.callShell, Fence.callStamp, Fence.stateWindow, Fence.stateShell = nil, nil, nil, nil end
    end
    if probe ~= nil and probe.sampling == true and shell ~= nil and Fence.rejected[shell] == true
            and Fence.owned[shell] ~= true and Fence.fenced[shell] == nil and Fence.perfdOn() then
        local simulation = ProjectALife.ShellSimulation
        if (simulation == nil or simulation.retireUntilMs == nil) and Fence.perfbOn() then
            if Fence.observersLive ~= true then return end
            local skip = Fence.observeSkip[shell]
            if skip ~= nil and skip > 0 then
                Fence.observeSkip[shell] = skip - 1
                return
            end
        end
    end
    if probe == nil or probe.sampling ~= true then
        if shell ~= nil and Fence.rejected[shell] == true and Fence.owned[shell] ~= true and Fence.fenced[shell] == nil then
            local simulation = ProjectALife.ShellSimulation
            if (simulation == nil or simulation.retireUntilMs == nil) and Fence.perfbOn() then
                if Fence.observersLive ~= true then return end
                local skip = Fence.observeSkip[shell]
                if skip ~= nil and skip > 0 then
                    Fence.observeSkip[shell] = skip - 1
                    return
                end
            end
        end
        onZombieUpdate(shell)
        return Fence.handsRecheck(shell)
    end
    local own = Fence.owned[shell] == true
    local started = probe.nowMs()
    onZombieUpdate(shell)
    Fence.handsRecheck(shell)
    probe.span(own and "zu_npc" or "zu_other", started)
end

function Fence.register()
    if Fence.registered then return true end
    if type(Events) ~= "table" or Events.OnZombieUpdate == nil
            or type(Events.OnZombieUpdate.Add) ~= "function" then
        return false, "on_zombie_update_unavailable"
    end
    local handlers = ProjectALife.Handlers
    if handlers ~= nil then
        handlers.add("OnZombieUpdate", "ALifeAIFence", Fence.zombieEntry)
    else
        Events.OnZombieUpdate.Add(Fence.zombieEntry)
    end
    if Events.OnZombieDead ~= nil and type(Events.OnZombieDead.Add) == "function" then
        Events.OnZombieDead.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnZombieDead:Fence.onZombieDead", Fence.onZombieDead) or Fence.onZombieDead)
    end

    local rooms = Events.OnTickEvenPaused or Events.OnTick
    if rooms ~= nil and type(rooms.Add) == "function" then
        if handlers ~= nil then
            handlers.add(handlers.pausedEvent(), "ALifeAIFence", Fence.repairOccupiedRooms, { live = true })
        else
            rooms.Add(Fence.repairOccupiedRooms)
        end
    end
    if Events.OnHitZombie ~= nil and type(Events.OnHitZombie.Add) == "function" then
        Events.OnHitZombie.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnHitZombie:onHitOwnedShell", onHitOwnedShell) or onHitOwnedShell)
    end
    Fence.registered = true
    return true
end

function Fence.snapshot()
    return {
        registered = Fence.registered,
        tracked = Fence.metrics.tracked,
        updates = Fence.metrics.updates,
        failures = Fence.metrics.failures,
        roomsRebound = Fence.metrics.roomsRebound,
        lastError = Fence.metrics.lastError,
    }
end

Fence.callMemo = { sideKnown = false, client = false, server = false, spectator = false, authoritative = true,
    authShell = nil, authEntry = nil, auth = nil, gaitKnown = false, thicket = 0.75, woundedBelow = 0.65, limp = 0.66 }

function Fence.callSide()
    local memo = Fence.callMemo
    if memo.sideKnown ~= true then
        local client = type(isClient) == "function" and isClient() == true
        local server = type(isServer) == "function" and isServer() == true
        memo.client, memo.server = client, server
        memo.spectator = client and not server
        memo.authoritative = server or not client
        memo.sideKnown = true
    end
    return memo
end

function Fence.callAuthority(shell)
    local memo = Fence.callMemo
    local executor = ProjectALife.Executor
    local entry = nil
    if executor ~= nil and type(executor.byShell) == "table" then entry = executor.byShell[shell] end
    if memo.authShell == shell and memo.authEntry == entry then return memo.auth end
    local answer = nil
    if executor ~= nil and type(executor.authorityFor) == "function" then answer = executor.authorityFor(shell) end
    if answer ~= nil then
        answer = answer == true
    else
        answer = Fence.callSide().authoritative
    end
    memo.authShell, memo.authEntry, memo.auth = shell, entry, answer
    return answer
end

function Fence.callGait()
    local memo = Fence.callMemo
    if memo.gaitKnown ~= true then
        local behavior = ProjectALife.BehaviorSettings
        local gait = nil
        if type(behavior) == "table" and type(behavior.gait) == "table" then gait = behavior.gait end
        local health = ProjectALife.Health
        local dressed = nil
        if health ~= nil and type(health.settings) == "table" then dressed = tonumber(health.settings.healToFraction) end
        local thicket, limp = nil, nil
        if gait ~= nil then thicket, limp = tonumber(gait.thicketSpeed), tonumber(gait.limpTempo) end
        memo.thicket, memo.woundedBelow, memo.limp = thicket or 0.75, dressed or 0.65, limp or 0.66
        memo.gaitKnown = true
    end
    return memo.thicket, memo.woundedBelow, memo.limp
end

function Fence.ownedEntry(shell)
    if Fence.perf.tier == true and Fence.tierSkip(shell) then return end
    local memo = Fence.callMemo
    memo.sideKnown, memo.authShell, memo.gaitKnown = false, nil, false
    Fence.stateShell = nil
    Fence.stateWindow = nil
    Fence.callShell, Fence.callStamp = shell, nil
    if type(getTimestampMs) == "function" then Fence.callStamp = getTimestampMs() end
    if Fence.perf.tier == true and Fence.callStamp ~= nil then pcall(Fence.tierNote, shell, Fence.callStamp) end
    if Fence.perf.unseen == true and Fence.unseenHold(shell) then
        Fence.callShell, Fence.callStamp = nil, nil
        return
    end
    if Fence.perf.fastpath == true then Fence.stateWindow = shell end
    local probe = ProjectALife.Profiler
    if probe == nil or probe.sampling ~= true then
        onZombieUpdate(shell)
        Fence.handsRecheck(shell)
        Fence.callShell, Fence.callStamp, Fence.stateWindow, Fence.stateShell = nil, nil, nil, nil
        return
    end
    local started = probe.nowMs()
    onZombieUpdate(shell)
    Fence.handsRecheck(shell)
    Fence.callShell, Fence.callStamp, Fence.stateWindow, Fence.stateShell = nil, nil, nil, nil
    probe.span("zu_npc", started)
end

Fence.headMemo, Fence.headMemoSize = {}, 0

function Fence.headOf(state)
    local known = Fence.headMemo[state]
    if known ~= nil then return known end
    known = { lunge = string.sub(state, 1, 5) == "lunge", eat = string.sub(state, 1, 3) == "eat" }
    if Fence.headMemoSize >= (Fence.memoLimit or 256) then
        Fence.headMemo, Fence.headMemoSize = {}, 0
    end
    Fence.headMemo[state] = known
    Fence.headMemoSize = Fence.headMemoSize + 1
    return known
end

function Fence.clearTargetsLean(shell, leftNative, liveActionState, suppliedData, knownAlive, beat)
    local head = Fence.headOf(liveActionState)
    local lunging = head.lunge
    if not leftNative and not lunging and type(shell.setTarget) == "function" then shell:setTarget(nil) end
    if beat == false and not leftNative and not lunging and not head.eat then return end
    Fence.clearFeedingTargets(shell, suppliedData, knownAlive)
end

Fence.unseenLod = { tiles = 25, ms = 100, bandMs = 250, cap = 512 }
Fence.unseenRows, Fence.unseenCount = {}, 0

function Fence.unseenUrgent(shell, data, now)
    if Fence.fallShield[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil or Fence.proneSinceMs[shell] ~= nil then return true end
    if Fence.hitAudioPending[shell] ~= nil or Fence.reactionRecovery[shell] or Fence.pendingHit[shell] ~= nil then return true end
    if now < (Fence.hitWindowUntilMs[shell] or 0) then return true end
    if data.ProjectALifeStaggerUntilMs ~= nil or data.ProjectALifeInjuryAnchorX ~= nil or data.ProjectALifeHeldAct ~= nil
            or data.ProjectALifeCorpseOf ~= nil or data.ProjectALifeFootworkUntilMs ~= nil then
        return true
    end
    local bite, downed = tonumber(data.ProjectALifeBiteUntilMs), tonumber(data.ProjectALifeDownedUntilMs)
    if (bite ~= nil and bite > now) or (downed ~= nil and downed > now) then return true end
    local held = data.ProjectALifeHeldBump
    return held ~= nil and held ~= ""
end

function Fence.unseenFar(shell, now)
    local scene = Fence.lodPlayers(now)
    if scene.count <= 0 then return false end
    local x, y = shell:getX(), shell:getY()
    local reach = Fence.unseenLod.tiles * Fence.unseenLod.tiles
    for index = 1, scene.count do
        local row = scene.rows[index]
        local dx, dy = x - row.x, y - row.y
        if dx * dx + dy * dy <= reach then return false end
    end
    return not Fence.lodSeen(shell, scene, x, y, math.huge)
end

function Fence.unseenHold(shell)
    local unseen = Fence.unseenLod
    local now = nowMs()
    local row = Fence.unseenRows[shell]
    if row == nil then
        if Fence.unseenCount >= unseen.cap then Fence.unseenRows, Fence.unseenCount = {}, 0 end
        row = { recheckAt = nil, far = false, armMs = nil }
        Fence.unseenRows[shell] = row
        Fence.unseenCount = Fence.unseenCount + 1
    end
    local recheck, band = row.recheckAt, unseen.bandMs
    if recheck == nil or now >= recheck or recheck - now > band then
        row.recheckAt = now + band
        local ok, far = pcall(Fence.unseenFar, shell, now)
        row.far = ok and far == true
    end
    if not row.far then
        row.armMs = nil
        return false
    end
    local ok, data = pcall(shell.getModData, shell)
    if not ok or type(data) ~= "table" then return false end
    local phase = data.ProjectALifeCombatPhase
    if (phase == nil or phase == "idle" or phase == "" or phase == "aborted") and data.ProjectALifeAimAtX == nil
            and data.ProjectALifeAimWalk ~= true then
        row.armMs = nil
        return false
    end
    if Fence.unseenUrgent(shell, data, now) or Fence.calmStates[actionState(shell)] ~= true then
        row.armMs = nil
        return false
    end
    local m = Fence.metrics
    local armed = row.armMs
    if armed ~= nil and now >= armed and now - armed < unseen.ms then
        m.unseenHeld = (m.unseenHeld or 0) + 1
        return true
    end
    row.armMs = now
    m.unseenFull = (m.unseenFull or 0) + 1
    return false
end

Fence.thinGaitMs, Fence.thinNudgeMs = 400, 100

function Fence.lightStep(shell, current, state, stamp)
    if type(current) ~= "table" or stamp == nil or Fence.calmStates[state] ~= true then return false end
    if Fence.hitAudioPending[shell] ~= nil or Fence.pendingHit[shell] ~= nil or Fence.reactionRecovery[shell] then return false end
    if Fence.proneSinceMs[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil or Fence.fallShield[shell] ~= nil then return false end
    if Fence.biteOpen[shell] == true then return false end
    if stamp >= (Fence.nextPaceRefreshAtMs[shell] or 0) or stamp < (Fence.hitWindowUntilMs[shell] or 0) then return false end
    if current.ProjectALifeStaggerUntilMs ~= nil or current.ProjectALifeInjuryAnchorX ~= nil or current.ProjectALifeHeldAct ~= nil
            or current.ProjectALifeCorpseOf ~= nil or current.ProjectALifeJuggernaut == true then
        return false
    end
    local bite, downed = tonumber(current.ProjectALifeBiteUntilMs), tonumber(current.ProjectALifeDownedUntilMs)
    if (bite ~= nil and stamp < bite) or (downed ~= nil and stamp < downed) then return false end
    local held = current.ProjectALifeHeldBump
    if held ~= nil and held ~= "" then return false end
    Fence.holdHumanGait(shell, Fence.pushingThroughFoliage(shell, stamp), stamp, current, false)
    pcall(Fence.clearNativeTargets, shell, false, state, current, true, false)
    pcall(Fence.aimedMovement, shell, current, state, stamp)
    Fence.groundShell, Fence.groundCached = nil, nil
    local m = Fence.metrics
    m.lightSteps = (m.lightSteps or 0) + 1
    return true
end

Fence.tierLod = { nearTiles = 12, midTiles = 25, midEvery = 2, farEvery = 4, bandMs = 250, maxGapMs = 250, cap = 512 }
Fence.tierRows, Fence.tierCount = {}, 0

function Fence.tierSkip(shell)
    local row = Fence.tierRows[shell]
    if row == nil or row.every <= 1 then return false end
    if (Fence.roomFrame + row.phase) % row.every == 0 then return false end
    local handlers = ProjectALife.Handlers
    local now = handlers ~= nil and handlers.frameMs or nil
    local fullAt = row.fullAt
    if now == nil or fullAt == nil or now < fullAt or now - fullAt >= Fence.tierLod.maxGapMs then return false end
    if Fence.pendingHit[shell] ~= nil or Fence.hitAudioPending[shell] ~= nil or Fence.reactionRecovery[shell] then return false end
    if now < (Fence.hitWindowUntilMs[shell] or 0) then return false end
    local data = row.data
    if data.ProjectALifeCombatPhase ~= row.combat or (data.ProjectALifeAimAtX ~= nil) ~= row.aiming or data.ProjectALifeStaggerUntilMs ~= nil
            or data.ProjectALifeHeldAct ~= nil or data.ProjectALifeInjuryAnchorX ~= nil or data.ProjectALifeHeldBump ~= row.held then
        return false
    end
    local ok, name = pcall(shell.getActionStateName, shell)
    if not ok or name ~= row.state then return false end
    local m = Fence.metrics
    m.tierSkips = (m.tierSkips or 0) + 1
    return true
end

function Fence.tierActive(shell, data, now, state, scene)
    if Fence.fallShield[shell] ~= nil or Fence.proneSinceMs[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil then return true end
    if Fence.hitAudioPending[shell] ~= nil or Fence.pendingHit[shell] ~= nil or Fence.reactionRecovery[shell] then return true end
    if now < (Fence.hitWindowUntilMs[shell] or 0) or Fence.calmStates[state] ~= true then return true end
    if data.ProjectALifeStaggerUntilMs ~= nil or data.ProjectALifeInjuryAnchorX ~= nil or data.ProjectALifeHeldAct ~= nil
            or data.ProjectALifeJuggernaut == true or data.ProjectALifeCorpseOf ~= nil or data.ProjectALifeVehicleArrival ~= nil then
        return true
    end
    local bite, downed = tonumber(data.ProjectALifeBiteUntilMs), tonumber(data.ProjectALifeDownedUntilMs)
    if (bite ~= nil and now < bite) or (downed ~= nil and now < downed) then return true end
    local held = data.ProjectALifeHeldBump
    if held ~= nil and held ~= "" then return true end
    if type(shell.getVehicle) == "function" and shell:getVehicle() ~= nil then return true end
    local ax, ay = tonumber(data.ProjectALifeAimAtX), tonumber(data.ProjectALifeAimAtY)
    if ax ~= nil and ay ~= nil then
        local reach = Fence.tierLod.nearTiles * Fence.tierLod.nearTiles
        for index = 1, scene.count do
            local row = scene.rows[index]
            local dx, dy = ax - row.x, ay - row.y
            if dx * dx + dy * dy <= reach then return true end
        end
    end
    return false
end

function Fence.tierBase(shell, scene)
    if scene.count <= 0 then return 1 end
    local rules = Fence.tierLod
    local x, y = shell:getX(), shell:getY()
    local best = nil
    for index = 1, scene.count do
        local row = scene.rows[index]
        local dx, dy = x - row.x, y - row.y
        local flat = dx * dx + dy * dy
        if best == nil or flat < best then best = flat end
    end
    if best <= rules.nearTiles * rules.nearTiles then return 1 end
    if best <= rules.midTiles * rules.midTiles and Fence.lodSeen(shell, scene, x, y, math.huge) then return rules.midEvery end
    return rules.farEvery
end

function Fence.tierNote(shell, now)
    local rules = Fence.tierLod
    local row = Fence.tierRows[shell]
    if row == nil then
        if Fence.tierCount >= rules.cap then Fence.tierRows, Fence.tierCount = {}, 0 end
        local okData, data = pcall(shell.getModData, shell)
        if not okData or type(data) ~= "table" then return end
        local uid, seed = tostring(data.ProjectALifeUID or ""), 0
        for position = 1, #uid do seed = (seed * 31 + string.byte(uid, position)) % 9973 end
        row = { every = 1, base = 1, bandAt = nil, phase = seed, fullAt = nil, data = data }
        Fence.tierRows[shell] = row
        Fence.tierCount = Fence.tierCount + 1
    end
    local hold = ProjectALife.Handlers
    row.fullAt = hold ~= nil and hold.frameMs or now
    local scene = Fence.lodPlayers(now)
    local band = row.bandAt
    if band == nil or now >= band or band - now > rules.bandMs then
        row.bandAt = now + rules.bandMs
        local ok, base = pcall(Fence.tierBase, shell, scene)
        row.base = 1
        if ok and type(base) == "number" then row.base = base end
    end
    if row.base <= 1 then
        row.every = 1
        return
    end
    local data = row.data
    local okState, name = pcall(shell.getActionStateName, shell)
    if not okState then
        row.every = 1
        return
    end
    row.state = name
    row.combat, row.aiming, row.held = data.ProjectALifeCombatPhase, data.ProjectALifeAimAtX ~= nil, data.ProjectALifeHeldBump
    local lowered = nil
    if name ~= nil then lowered = Fence.lowerMemo[name] end
    if lowered == nil then lowered = string.lower(tostring(name or "")) end
    local okActive, active = pcall(Fence.tierActive, shell, data, now, lowered, scene)
    if not okActive or active == true then
        row.every = 1
        return
    end
    row.every = row.base
end

Fence.serverGap = { holdUnderMs = 125, maxMs = 250 }
Fence.serverAt = setmetatable({}, { __mode = "k" })

function Fence.serverOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf32_server_shells") == true
end

function Fence.serverCalm(shell, now)
    if Fence.pendingHit[shell] ~= nil or Fence.hitAudioPending[shell] ~= nil or Fence.reactionRecovery[shell]
            or Fence.proneSinceMs[shell] ~= nil or Fence.stuckSinceMs[shell] ~= nil or Fence.fallShield[shell] ~= nil then
        return false
    end
    if now < (Fence.hitWindowUntilMs[shell] or 0) then return false end
    local data = shell:getModData()
    if type(data) ~= "table" then return false end
    local phase = data.ProjectALifeCombatPhase
    if phase ~= nil and phase ~= "idle" and phase ~= "" and phase ~= "aborted" then return false end
    if not Fence.calmData(data, now) then return false end
    return Fence.calmStates[actionState(shell)] == true
end

-- half rate for calm bodies, phased by index; holding only under half the gap keeps it within maxMs
function Fence.serverStep(shell, index, tick)
    if Fence.serverOn() then
        local now = nowMs()
        local last = Fence.serverAt[shell]
        local metrics = Fence.metrics
        if last ~= nil and (tick + index) % 2 ~= 0 and now >= last and now - last < Fence.serverGap.holdUnderMs
                and Fence.serverCalm(shell, now) then
            metrics.srvHeld = (metrics.srvHeld or 0) + 1
            return false
        end
        Fence.serverAt[shell] = now
        metrics.srvFull = (metrics.srvFull or 0) + 1
    end
    Fence.onZombieUpdate(shell)
    return true
end

function Fence.srvProbe()
    if not Fence.serverOn() then return "" end
    local m = Fence.metrics
    return " srvFull=" .. tostring(m.srvFull or 0) .. " srvHeld=" .. tostring(m.srvHeld or 0)
end

Fence.onZombieUpdate = onZombieUpdate
Fence.onHitOwnedShell = onHitOwnedShell
Fence.silenceNativeVoice = silenceNativeVoice
Fence.silenceTraversalAudio = silenceTraversalAudio

return Fence
