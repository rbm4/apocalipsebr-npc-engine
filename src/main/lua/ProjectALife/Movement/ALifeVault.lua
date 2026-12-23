require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Vault = {
    settings = {
        commitHoldMs = 3500,
        logRepeatMs = 10000,
        logGapMs = 500,
        logKeys = 256,
        unfreezeScanMs = 1000,
        climbStuckMs = 6000,
        moveStuckMs = 9000,
        stepGapMs = 2000,
        climbLastMs = 14000,
        moveLastMs = 18000,
        episodeResetMs = 30000,
        stillSquared = 0.09,
        banMs = 60000,
        placeRadius = 2,
        edgeReachSquared = 4,
    },
    seen = setmetatable({}, { __mode = "k" }),
    lastEdge = setmetatable({}, { __mode = "k" }),
    watch = setmetatable({}, { __mode = "k" }),
    leased = {},
    nextScanMs = 0,
    logged = {},
    loggedCount = 0,
    lastLogMs = -1000000,
    metrics = { held = 0, crossed = 0, failed = 0, travelLegs = 0, freshEdges = 0, logged = 0,
        scans = 0, unfreeze1 = 0, unfreeze2 = 0, unfreeze3 = 0, unfreeze4 = 0 },
}
ProjectALife.Vault = Vault

Vault.rowFor = { fence = "vault_fence", window = "vault_window" }
Vault.startedVar = { fence = "ClimbFenceStarted", window = "ClimbWindowStarted" }

function Vault.on(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function Vault.nowMs()
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Vault.reset()
    Vault.seen = setmetatable({}, { __mode = "k" })
    Vault.lastEdge = setmetatable({}, { __mode = "k" })
    Vault.watch = setmetatable({}, { __mode = "k" })
    Vault.leased = {}
    Vault.nextScanMs = 0
    Vault.logged, Vault.loggedCount, Vault.lastLogMs = {}, 0, -1000000
    for name in pairs(Vault.metrics) do Vault.metrics[name] = 0 end
end

function Vault.flag(shell, name)
    if shell == nil or name == nil then return false end
    if type(shell.getVariableBoolean) == "function" then
        local ok, value = pcall(shell.getVariableBoolean, shell, name)
        if ok then return value == true end
    end
    if type(shell.GetVariable) == "function" then
        local ok, value = pcall(shell.GetVariable, shell, name)
        return ok and string.lower(tostring(value)) == "true"
    end
    return false
end

function Vault.climbKind(shell)
    local traversal = ProjectALife.ObstacleTraversal
    if shell == nil or traversal == nil or type(traversal.nativeClimbActive) ~= "function" then return nil end
    local ok, active, kind = pcall(traversal.nativeClimbActive, shell)
    if ok and active == true then return kind end
    return nil
end

function Vault.committed(shell, now)
    local kind = Vault.climbKind(shell)
    if kind == nil then
        if shell ~= nil then Vault.seen[shell] = nil end
        return false
    end
    if not Vault.on(Vault.rowFor[kind] or "") then return false end
    if not Vault.flag(shell, Vault.startedVar[kind]) then
        Vault.seen[shell] = nil
        return false
    end
    now = tonumber(now) or Vault.nowMs()
    local hold = Vault.settings.commitHoldMs
    local seen = Vault.seen[shell]
    if seen == nil or seen.kind ~= kind or now - seen.atMs > hold + 5000 then
        seen = { kind = kind, atMs = now }
        Vault.seen[shell] = seen
    end
    if now - seen.atMs > hold then return false end
    if Vault.healing(shell, now) then return false end
    return not (type(shell.isDead) == "function" and shell:isDead() == true)
end

function Vault.healing(shell, now)
    if type(shell.getModData) ~= "function" then return false end
    local ok, data = pcall(shell.getModData, shell)
    local cut = ok and type(data) == "table" and tonumber(data.ProjectALifeClimbCutAtMs) or nil
    return cut ~= nil and math.abs(now - cut) < 1000
end

function Vault.holdCut(shell, why)
    if not Vault.committed(shell) then return false end
    Vault.metrics.held = Vault.metrics.held + 1
    Vault.log(shell, Vault.climbKind(shell), "held", why)
    return true
end

function Vault.travelDoorsOnly()
    if Vault.on("vault_fence") then
        Vault.metrics.travelLegs = Vault.metrics.travelLegs + 1
        return false
    end
    return true
end

function Vault.freshEdge(shell, edgeKey)
    if shell == nil or edgeKey == nil then return false end
    local kind = Vault.climbKind(shell)
    if kind == nil or not Vault.on(Vault.rowFor[kind] or "") then return false end
    local last = Vault.lastEdge[shell]
    if last == nil or last == edgeKey then return false end
    Vault.metrics.freshEdges = Vault.metrics.freshEdges + 1
    return true
end

function Vault.noteFinish(shell, entry, success, reason)
    if shell == nil or type(entry) ~= "table" then return end
    local mode = entry.mode
    if mode ~= "native" and mode ~= "native_pending" and mode ~= "native_arming" then return end
    local kind = entry.nativeKind
    if kind == "frame" then kind = "window" end
    if kind ~= "fence" and kind ~= "window" then return end
    if entry.edgeKey ~= nil then Vault.lastEdge[shell] = entry.edgeKey end
    if success == true then
        Vault.metrics.crossed = Vault.metrics.crossed + 1
        Vault.log(shell, kind, "crossed", reason)
    else
        Vault.metrics.failed = Vault.metrics.failed + 1
        Vault.log(shell, kind, "failed", reason)
    end
end

function Vault.uidOf(shell)
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.uidOf) == "function" then
        local ok, uid = pcall(traversal.uidOf, shell)
        if ok and uid ~= nil then return tostring(uid) end
    end
    return "?"
end

function Vault.log(shell, kind, result, why)
    local row = Vault.rowFor[kind or ""]
    if row == nil or not Vault.on(row) then return false end
    local now = Vault.nowMs()
    local uid = Vault.uidOf(shell)
    local key = uid .. "|" .. tostring(kind) .. "|" .. tostring(result)
    if now - (Vault.logged[key] or -1000000) < Vault.settings.logRepeatMs then return false end
    if now - Vault.lastLogMs < Vault.settings.logGapMs then return false end
    if Vault.loggedCount >= Vault.settings.logKeys then Vault.logged, Vault.loggedCount = {}, 0 end
    if Vault.logged[key] == nil then Vault.loggedCount = Vault.loggedCount + 1 end
    Vault.logged[key], Vault.lastLogMs = now, now
    Vault.metrics.logged = Vault.metrics.logged + 1
    print("[ALIFE-VAULT] who=" .. uid .. " kind=" .. tostring(kind) .. " result=" .. tostring(result)
        .. " why=" .. tostring(why or "-"))
    return true
end

function Vault.unfreezeOn()
    return Vault.on("vault_unfreeze")
end

function Vault.skipBody(shell, data, now)
    if type(shell.isDead) == "function" and shell:isDead() == true then return true end
    if type(shell.getVehicle) == "function" and shell:getVehicle() ~= nil then return true end
    if type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare() == nil then return true end
    local animations = ProjectALife.Animations
    if animations ~= nil then
        if type(animations.blocksLocomotion) == "function" and animations.blocksLocomotion(shell) == true then return true end
        local pose = type(animations.current) == "table" and animations.current[shell] or nil
        local fence = ProjectALife.AIFence
        if pose ~= nil and fence ~= nil and type(fence.rootedPoses) == "table" and fence.rootedPoses[pose] == true then
            return true
        end
    end
    local hold = ProjectALife.TalkHold
    if hold ~= nil and type(hold.active) == "function" and type(data) == "table" and hold.active(data, now) == true then
        return true
    end
    return false
end

function Vault.facts(shell, data, now)
    local traversal = ProjectALife.ObstacleTraversal
    if traversal == nil or type(traversal.nativeClimbActive) ~= "function" or type(traversal.active) ~= "table" then
        return nil
    end
    local entry = traversal.active[shell]
    local mode = entry ~= nil and entry.mode or nil
    local edgeKey = entry ~= nil and entry.edgeKey or nil
    local ok, climbing = pcall(traversal.nativeClimbActive, shell)
    if ok and climbing == true then
        if edgeKey == nil and type(traversal.nativeEdgeKey) == "function" then edgeKey = traversal.nativeEdgeKey(shell) end
        return "climb", edgeKey
    end
    if mode == "native" or mode == "native_pending" or mode == "native_arming" then return "climb", edgeKey end
    if Vault.flag(shell, "ClimbingFence") then return "climb", traversal.lastEdgeKey[shell] end
    if mode ~= nil then return nil end
    local leased = Vault.leased[shell]
    if leased ~= nil then return "reserved", leased end
    if type(data) == "table" and data.ProjectALifePathActive == true then
        local movement = ProjectALife.Movement
        if movement ~= nil and type(movement.frozenHeld) == "function" and movement.frozenHeld(shell, now) == true then
            return nil
        end
        return "move", traversal.lastEdgeKey[shell]
    end
    return nil
end

function Vault.nearEdge(shell, edgeKey)
    local traversal = ProjectALife.ObstacleTraversal
    if edgeKey == nil or traversal == nil or type(traversal.edgeEnds) ~= "function" then return false end
    local x1, y1, x2, y2, z = traversal.edgeEnds(edgeKey)
    if x1 == nil or math.abs((tonumber(shell:getZ()) or 0) - z) >= 0.5 then return false end
    local dx, dy = shell:getX() - (x1 + x2 + 1) / 2, shell:getY() - (y1 + y2 + 1) / 2
    return dx * dx + dy * dy <= Vault.settings.edgeReachSquared
end

function Vault.newRec(x, y, kind, now)
    return { x = x, y = y, fromX = x, fromY = y, movedAtMs = now, stateAtMs = now, stepAtMs = now, step = 0, kind = kind }
end

function Vault.cut(shell, data, now)
    if type(data) == "table" then data.ProjectALifeClimbCutAtMs = now end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.unstick) == "function" then traversal.unstick(shell) end
end

function Vault.rewalk(shell, rec, now)
    local movement = ProjectALife.Movement
    if movement == nil or type(movement.kicks) ~= "table" or rec.walking ~= true then
        return false
    end
    movement.kicks[shell] = now
    return true
end

function Vault.walkableNear(cell, x, y, z, traversal)
    local radius = Vault.settings.placeRadius
    local best, bestDist
    for dx = -radius, radius do
        for dy = -radius, radius do
            local square = cell:getGridSquare(x + dx, y + dy, z)
            if square ~= nil and traversal.detourWalkable(square) and traversal.landingRefusal(square) == nil then
                local dist = dx * dx + dy * dy
                if bestDist == nil or dist < bestDist then best, bestDist = square, dist end
            end
        end
    end
    return best
end

function Vault.placeGoals(shell, rec)
    local traversal = ProjectALife.ObstacleTraversal
    if rec.edgeKey ~= nil and Vault.nearEdge(shell, rec.edgeKey) then
        local x1, y1, x2, y2 = traversal.edgeEnds(rec.edgeKey)
        local a = (rec.fromX - x1 - 0.5) ^ 2 + (rec.fromY - y1 - 0.5) ^ 2
        local b = (rec.fromX - x2 - 0.5) ^ 2 + (rec.fromY - y2 - 0.5) ^ 2
        if a <= b then return { { x2, y2, "far" }, { x1, y1, "near" } } end
        return { { x1, y1, "far" }, { x2, y2, "near" } }
    end
    if rec.kind == "climb" then return { { math.floor(rec.fromX), math.floor(rec.fromY), "near" } } end
    return {}
end

function Vault.place(shell, rec, data, now)
    local fence, traversal = ProjectALife.AIFence, ProjectALife.ObstacleTraversal
    if fence == nil or type(fence.moveBody) ~= "function" or traversal == nil or type(getCell) ~= "function" then
        return "refused"
    end
    local cell = getCell()
    if cell == nil then return "refused" end
    local z = math.floor((tonumber(shell:getZ()) or 0) + 0.5)
    for _, goal in ipairs(Vault.placeGoals(shell, rec)) do
        local square = Vault.walkableNear(cell, goal[1], goal[2], z, traversal)
        if square ~= nil then
            Vault.cut(shell, data, now)
            local moved = fence.moveBody(shell, square:getX() + 0.5, square:getY() + 0.5, "Vault.unfreeze")
            if moved == true then
                if rec.edgeKey ~= nil then traversal.banShell(shell, rec.edgeKey, Vault.settings.banMs, "vault_unfreeze") end
                Vault.rewalk(shell, rec, now)
                return "placed " .. goal[3] .. " " .. square:getX() .. ":" .. square:getY()
            end
        end
    end
    return "refused"
end

function Vault.unfreezeStep(shell, rec, data, step, now)
    local traversal, movement = ProjectALife.ObstacleTraversal, ProjectALife.Movement
    rec.walking = type(data) == "table" and data.ProjectALifePathActive == true
    if step == 1 then
        Vault.cut(shell, data, now)
        return "cleared"
    end
    if step == 2 then
        if rec.kind == "climb" then Vault.cut(shell, data, now) end
        if Vault.rewalk(shell, rec, now) then return "rewalk" end
        return "no_walk"
    end
    if step == 3 then
        local edge = rec.edgeKey
        if edge ~= nil and traversal ~= nil and Vault.nearEdge(shell, edge) then
            traversal.banShell(shell, edge, Vault.settings.banMs, "vault_unfreeze")
            if type(traversal.markOpening) == "function" then traversal.markOpening(shell, edge, "vault_unfreeze", now) end
            Vault.rewalk(shell, rec, now)
            return "ban " .. edge
        end
        if movement ~= nil and type(movement.cancelPathOnly) == "function" then
            pcall(movement.cancelPathOnly, shell)
            return "path_cancelled"
        end
        return "none"
    end
    return Vault.place(shell, rec, data, now)
end

function Vault.logUnfreeze(shell, rec, step, detail, elapsed)
    print("[ALIFE-VAULT] unfreeze step=" .. step .. " who=" .. Vault.uidOf(shell) .. " kind=" .. tostring(rec.kind)
        .. " still=" .. math.floor(elapsed) .. " edge=" .. tostring(rec.edgeKey or "-") .. " act=" .. tostring(detail))
end

function Vault.stepDue(rec, elapsed, now)
    local s = Vault.settings
    local climb = rec.kind == "climb"
    local nextStep = rec.step + 1
    local need = (climb and s.climbStuckMs or s.moveStuckMs) + (nextStep - 1) * s.stepGapMs
    if nextStep == 4 then need = climb and s.climbLastMs or s.moveLastMs end
    if elapsed < need or now - rec.stepAtMs < s.stepGapMs then return nil end
    return nextStep
end

function Vault.watchShell(shell, now)
    local data = type(shell.getModData) == "function" and shell:getModData() or nil
    local kind, edgeKey
    if not Vault.skipBody(shell, data, now) then kind, edgeKey = Vault.facts(shell, data, now) end
    local x, y = shell:getX(), shell:getY()
    local rec = Vault.watch[shell]
    if rec == nil then
        if kind == nil then return false end
        Vault.watch[shell] = Vault.newRec(x, y, kind, now)
        return false
    end
    local dx, dy = x - rec.x, y - rec.y
    if dx * dx + dy * dy > Vault.settings.stillSquared then
        Vault.watch[shell] = kind ~= nil and Vault.newRec(x, y, kind, now) or nil
        return false
    end
    if kind == nil then
        if rec.step == 0 or now - rec.stepAtMs > Vault.settings.episodeResetMs then Vault.watch[shell] = nil end
        return false
    end
    if edgeKey ~= nil then rec.edgeKey = edgeKey end
    if rec.step == 0 and rec.kind ~= kind then
        Vault.watch[shell] = Vault.newRec(x, y, kind, now)
        return false
    end
    local still, held = now - rec.movedAtMs, now - rec.stateAtMs
    local elapsed = still < held and still or held
    local step = Vault.stepDue(rec, elapsed, now)
    if step == nil then return false end
    if step > 4 then
        Vault.watch[shell] = nil
        return false
    end
    rec.step, rec.stepAtMs = step, now
    Vault.metrics["unfreeze" .. step] = Vault.metrics["unfreeze" .. step] + 1
    local detail = Vault.unfreezeStep(shell, rec, data, step, now)
    Vault.logUnfreeze(shell, rec, step, detail, elapsed)
    return true
end

function Vault.watchdog(now)
    if not Vault.unfreezeOn() then return 0 end
    now = tonumber(now) or Vault.nowMs()
    local gap = Vault.settings.unfreezeScanMs
    if now < Vault.nextScanMs and Vault.nextScanMs - now < gap * 4 then return 0 end
    Vault.nextScanMs = now + gap
    Vault.metrics.scans = Vault.metrics.scans + 1
    local dog, fence = ProjectALife.Watchdog, ProjectALife.AIFence
    if dog == nil or type(dog.bindings) ~= "table" or fence == nil or type(fence.drivesBody) ~= "function" then return 0 end
    local leased, traversal = {}, ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.reservations) == "table" then
        for key, lease in pairs(traversal.reservations) do
            if type(lease) == "table" and lease.owner ~= nil and now < (tonumber(lease.untilMs) or 0) then
                leased[lease.owner] = key
            end
        end
    end
    Vault.leased = leased
    local acted = 0
    for _, binding in pairs(dog.bindings) do
        local shell = type(binding) == "table" and binding.shell or nil
        if shell ~= nil then
            local ok, drives = pcall(fence.drivesBody, shell)
            if ok and drives == true then
                local done, did = pcall(Vault.watchShell, shell, now)
                if done and did == true then acted = acted + 1 end
            end
        end
    end
    return acted
end

function Vault.summary()
    local m = Vault.metrics
    return "Vault held=" .. m.held .. " crossed=" .. m.crossed .. " failed=" .. m.failed
        .. " travelLegs=" .. m.travelLegs .. " freshEdges=" .. m.freshEdges .. " logged=" .. m.logged
        .. " unfreeze=" .. m.unfreeze1 .. "/" .. m.unfreeze2 .. "/" .. m.unfreeze3 .. "/" .. m.unfreeze4
end

return Vault
