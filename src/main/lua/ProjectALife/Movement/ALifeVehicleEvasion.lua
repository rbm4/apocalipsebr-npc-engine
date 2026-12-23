require "ProjectALife/Driving/ALifeVehicleList"
ProjectALife = ProjectALife or {}

local Evade = {
    settings = {
        enabled = true,
        scanMs = 100,
        minSpeed = 1.8,
        horizonS = 3.2,
        imminentS = 2.4,
        halfWidth = 1.15,
        halfFront = 2.6,
        halfRear = 2.4,
        bodyRadius = 0.35,
        margin = 0.7,
        buffer = 0.9,
        spare = 2,
        reachPad = 10,
        maxEvals = 24,
        commitMs = 2200,
        reissueMs = 450,
        replanLimit = 3,
        cooldownMs = 900,
        tolerance = 0.7,
        stuckMs = 700,
        crossSide = 0.5,
        maxOmega = 1.3,
        smoothing = 0.55,
        maxSamples = 40,
        waitStepMs = 500,
        waitCapMs = 5000,
    },
    tracks = {},
    movers = {},
    active = {},
    cooldown = {},
    resumes = {},
    nextScanAtMs = 0,
    metrics = { scans = 0, moversSeen = 0, threats = 0, evasions = 0, imminent = 0, blocked = 0, replans = 0,
        resumed = 0, rejected = 0, skipped = 0 },
}
ProjectALife.VehicleEvasion = Evade

local function clock()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Evade.configure(options)
    options = type(options) == "table" and options or {}
    Evade.settings.enabled = options.enabled ~= false
    if not Evade.settings.enabled then
        Evade.active, Evade.cooldown, Evade.resumes, Evade.movers = {}, {}, {}, {}
    end
end

function Evade.coreOn(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled(name) == true
end

function Evade.planarSpeed(vehicle)
    Evade.velocity = Evade.velocity or Vector3f.new()
    local v = vehicle:getLinearVelocity(Evade.velocity)
    local ax, ay = v:x(), v:z()
    return math.sqrt(ax * ax + ay * ay)
end

function Evade.track(vehicle, now)
    if Evade.tracks[vehicle] == nil and Vector3f ~= nil and type(vehicle.getLinearVelocity) == "function"
            and Evade.coreOn("core_evade_stationary_skip") then
        local read, speed = pcall(Evade.planarSpeed, vehicle)
        if read and type(speed) == "number" and speed < Evade.settings.minSpeed * 0.5 then return nil end
    end
    local ok, x, y, z = pcall(function() return vehicle:getX(), vehicle:getY(), vehicle:getZ() end)
    if not ok or type(x) ~= "number" or type(y) ~= "number" then return nil end
    local settings = Evade.settings
    local track = Evade.tracks[vehicle]
    local vx, vy
    if type(vehicle.getLinearVelocity) == "function" and Vector3f ~= nil then
        Evade.velocity = Evade.velocity or Vector3f.new()
        local read, ax, ay = pcall(function()
            local v = vehicle:getLinearVelocity(Evade.velocity)
            return v:x(), v:z()
        end)
        if read and type(ax) == "number" and type(ay) == "number" then vx, vy = ax, ay end
    end
    if track == nil then
        Evade.tracks[vehicle] = { x = x, y = y, z = z or 0, at = now, vx = 0, vy = 0, omega = 0, seen = now }
        track = Evade.tracks[vehicle]
        if vx == nil then return nil end
    end
    local route = ProjectALife.DrivingRoute
    if route and type(route.dimensions) == "function" then
        local read, width, length = pcall(route.dimensions, vehicle, 0)
        if read and type(width) == "number" and type(length) == "number" then track.halfWidth, track.halfLength = width, length end
    end
    track.seen = now
    local dt = (now - track.at) / 1000
    if dt < 0.08 and vx == nil then return Evade.model(track) end
    if dt > 2 and vx == nil then
        track.x, track.y, track.z, track.at, track.vx, track.vy, track.omega = x, y, z or 0, now, 0, 0, 0
        return nil
    end
    local rawX, rawY = vx or (x - track.x) / math.max(0.001, dt), vy or (y - track.y) / math.max(0.001, dt)
    local keep = vx ~= nil and 0 or 1 - settings.smoothing
    local blend = 1 - keep
    local nx = track.vx * keep + rawX * blend
    local ny = track.vy * keep + rawY * blend
    if track.vx == 0 and track.vy == 0 then nx, ny = rawX, rawY end
    local before = math.sqrt(track.vx * track.vx + track.vy * track.vy)
    local after = math.sqrt(nx * nx + ny * ny)
    local omega = track.omega * 0.5
    if dt > 0 and dt < 2 and before > settings.minSpeed and after > settings.minSpeed then
        local cross = (track.vx * ny - track.vy * nx) / (before * after)
        if cross > 1 then cross = 1 elseif cross < -1 then cross = -1 end
        omega = omega + (cross / dt) * 0.5
    end
    if omega > settings.maxOmega then omega = settings.maxOmega
    elseif omega < -settings.maxOmega then omega = -settings.maxOmega end
    track.x, track.y, track.z, track.at = x, y, z or 0, now
    track.vx, track.vy, track.omega = nx, ny, omega
    return Evade.model(track)
end

function Evade.model(track)
    local speed = math.sqrt(track.vx * track.vx + track.vy * track.vy)
    if speed < Evade.settings.minSpeed then return nil end
    return { x = track.x, y = track.y, z = track.z, vx = track.vx, vy = track.vy, speed = speed, omega = track.omega,
        halfWidth = track.halfWidth, halfLength = track.halfLength }
end

function Evade.sample(model, t)
    local angle = model.omega * t
    local c, s = math.cos(angle), math.sin(angle)
    local dx, dy = model.vx * c - model.vy * s, model.vx * s + model.vy * c
    local px, py
    if math.abs(model.omega) < 0.02 then
        px, py = model.x + model.vx * t, model.y + model.vy * t
    else
        local w = model.omega
        px = model.x + (model.vx * s - model.vy * (1 - c)) / w
        py = model.y + (model.vx * (1 - c) + model.vy * s) / w
    end
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then return px, py, 1, 0 end
    return px, py, dx / length, dy / length
end

function Evade.hitTime(model, x, y, z, clearance)
    local settings = Evade.settings
    if math.abs((z or 0) - (model.z or 0)) > 1.4 then return nil end
    local pad = settings.bodyRadius + (clearance or 0)
    local step = math.min(0.25, (settings.halfFront + settings.halfRear) * 0.8 / model.speed)
    local count = math.min(settings.maxSamples, math.floor(settings.horizonS / step))
    for index = 0, count do
        local t = index * step
        local cx, cy, fx, fy = Evade.sample(model, t)
        local rx, ry = x - cx, y - cy
        local along = rx * fx + ry * fy
        local across = -rx * fy + ry * fx
        if along >= -((model.halfLength or settings.halfRear) + pad) and along <= (model.halfLength or settings.halfFront) + pad
                and math.abs(across) <= (model.halfWidth or settings.halfWidth) + pad then
            return t, fx, fy, across
        end
    end
    return nil
end

function Evade.worst(models, x, y, z, clearance)
    local best, bestModel, fx, fy, across
    for index = 1, #models do
        local t, ax, ay, lateral = Evade.hitTime(models[index], x, y, z, clearance)
        if t ~= nil and (best == nil or t < best) then best, bestModel, fx, fy, across = t, models[index], ax, ay, lateral end
    end
    return best, bestModel, fx, fy, across
end

function Evade.squareOk(cell, x, y, z)
    local square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z + 0.05))
    if square == nil then return nil end
    if type(square.TreatAsSolidFloor) == "function" and square:TreatAsSolidFloor() ~= true then return nil end
    if type(square.isFree) == "function" and square:isFree(false) ~= true then return nil end
    if type(square.getVehicleContainer) == "function" and square:getVehicleContainer() ~= nil then return nil end
    return square
end

function Evade.legClear(cell, ax, ay, bx, by, z, shell)
    local dx, dy = bx - ax, by - ay
    local length = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1, math.ceil(length / 0.5))
    local previous = cell:getGridSquare(math.floor(ax), math.floor(ay), math.floor(z + 0.05))
    if previous == nil then return false end
    local px, py = ax, ay
    for index = 1, steps do
        local x, y = ax + dx * index / steps, ay + dy * index / steps
        local square = Evade.squareOk(cell, x, y, z)
        if square == nil then return false end
        if square ~= previous then
            local fence = ProjectALife.AIFence
            if shell and fence and type(fence.stepClear) == "function"
                    and not fence.stepClear(shell, previous, px, py, x, y) then return false end
            if type(previous.isBlockedTo) == "function" and previous:isBlockedTo(square) == true then return false end
            if type(previous.isHoppableTo) == "function" and previous:isHoppableTo(square) == true then return false end
            previous = square
        end
        px, py = x, y
    end
    return true
end

function Evade.escape(cell, models, x, y, z, hitModel, fx, fy, across, tHit, actor, shell, avoid)
    local settings = Evade.settings
    local nx, ny = -fy, fx
    local first = across >= 0 and 1 or -1
    if math.abs(across) < 0.15 then
        local left = Evade.openRoom(cell, x, y, z, nx, ny)
        local right = Evade.openRoom(cell, x, y, z, -nx, -ny)
        first = left >= right and 1 or -1
    end
    local need = (hitModel.halfWidth or settings.halfWidth) + settings.bodyRadius + settings.margin + settings.buffer - math.abs(across)
    if need < 2.2 then need = 2.2 end
    local travel = nil
    for round = 0, 2 do
        local reach = need + round * settings.spare
        for pass = 1, math.abs(across) < settings.crossSide and 2 or 1 do
            local side = pass == 1 and first or -first
            local ex, ey = x + nx * side * reach, y + ny * side * reach
            local movement = ProjectALife.Movement
            local point = { x = ex, y = ey, z = z }
            if actor and shell and movement and movement.adminDestination then point = movement.adminDestination(actor, shell, point) end
            if point ~= nil then
                ex, ey = point.x, point.y
                if (ex-x)^2+(ey-y)^2 >= 0.25 and (ex-x)*nx*side+(ey-y)*ny*side > 0
                        and (ex-x)*fx+(ey-y)*fy <= 0.1
                        and (avoid == nil or (ex-avoid.x)^2+(ey-avoid.y)^2 >= 1)
                        and Evade.legClear(cell, x, y, ex, ey, z, shell)
                        and Evade.worst(models, ex, ey, z, settings.margin) == nil then
                    travel = { x = ex, y = ey, z = z, side = side, distance = reach }
                    return travel
                end
            end
        end
    end
    return nil
end

function Evade.openRoom(cell, x, y, z, dx, dy)
    local room = 0
    for step = 1, 6 do
        if Evade.squareOk(cell, x + dx * step, y + dy * step, z) == nil then break end
        room = step
    end
    return room
end

function Evade.eligible(shell)
    if shell == nil then return false end
    local ok, dead, riding = pcall(function()
        local seats = ProjectALife.DrivingSeats
        return shell:isDead(), seats and seats.vehicle(shell) or shell:getVehicle()
    end)
    if not ok or dead == true or riding ~= nil then return false end
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.blocksLocomotion) == "function" then
        local blocked = animations.blocksLocomotion(shell)
        if blocked == true then return false end
    end
    local okState, state = pcall(function() return shell:getActionStateName() end)
    if okState and type(state) == "string" then
        local lowered = string.lower(state)
        if string.find(lowered, "climb", 1, true) ~= nil or string.find(lowered, "fall", 1, true) ~= nil
                or string.find(lowered, "getup", 1, true) ~= nil then return false end
    end
    return true
end

function Evade.refreshMovers(now)
    local movers = {}
    if type(getCell) ~= "function" then Evade.movers = movers; return movers end
    local cell = getCell()
    local list = cell ~= nil and cell:getVehicles() or nil
    if list == nil then Evade.movers = movers; return movers end
    ProjectALife.VehicleList.eachIn(list, function(vehicle)
        if vehicle ~= nil then
            local model = Evade.track(vehicle, now)
            if model ~= nil then
                model.vehicle = vehicle
                movers[#movers + 1] = model
            end
        end
    end)
    for vehicle, track in pairs(Evade.tracks) do
        if now - track.seen > 5000 then Evade.tracks[vehicle] = nil end
    end
    Evade.movers = movers
    Evade.metrics.moversSeen = Evade.metrics.moversSeen + #movers
    return movers
end

function Evade.near(models, x, y)
    local near = {}
    for index = 1, #models do
        local model = models[index]
        local reach = model.speed * Evade.settings.horizonS + Evade.settings.reachPad
        local dx, dy = x - model.x, y - model.y
        if dx * dx + dy * dy <= reach * reach then near[#near + 1] = model end
    end
    return near
end

function Evade.anyNear(models, x, y)
    for index = 1, #models do
        local model = models[index]
        local reach = model.speed * Evade.settings.horizonS + Evade.settings.reachPad
        local dx, dy = x - model.x, y - model.y
        if dx * dx + dy * dy <= reach * reach then return true end
    end
    return false
end

function Evade.holds(uid, now)
    local entry = Evade.active[uid]
    if entry == nil then return false end
    local loop = ProjectALife.DecisionLoop
    local state = loop ~= nil and loop.states[uid] or nil
    if type(state) ~= "table" then return false end
    if state.intent == "evade_wait" then return entry.waiting == true and now < entry.waitUntilMs end
    if state.intent ~= "evade_vehicle" or type(state.action) ~= "table"
            or state.action.status ~= "running" then return false end
    return now < entry.untilMs
end

function Evade.cancelCurrent(actor, state)
    if type(state) ~= "table" then return end
    if state.kind == "scavenging" and state.plan ~= nil and ProjectALife.Scavenging ~= nil
            and type(ProjectALife.Scavenging.cancel) == "function" then
        pcall(ProjectALife.Scavenging.cancel, state.plan, "evade_vehicle")
    end
    local ledger = ProjectALife.ActionLedger
    if ledger ~= nil and type(ledger.cancelActor) == "function" then
        pcall(ledger.cancelActor, actor.uid, actor.generation, "evade_vehicle")
    end
end

function Evade.rememberResume(uid, state)
    if type(state) ~= "table" or state.kind ~= "movement" or state.intent == "evade_vehicle"
            or type(state.action) ~= "table" or state.action.status ~= "running" then return end
    local target = state.action.target
    if type(target) ~= "table" or type(target.x) ~= "number" or type(target.y) ~= "number" then return end
    Evade.resumes[uid] = { intent = state.intent, target = { x = target.x, y = target.y, z = target.z or 0 },
        pace = state.action.pace, kind = state.kind }
end

function Evade.begin(actor, shell, loop, escape, tHit, now, previous)
    local settings = Evade.settings
    local pace = tHit <= settings.imminentS and "run" or "walk"
    Evade.cancelCurrent(actor, previous)
    if ProjectALife.FireManeuver then ProjectALife.FireManeuver.clear(shell, "evade_vehicle") end
    local started = loop.startMovement(actor, shell, { x = escape.x, y = escape.y, z = escape.z }, "evade_vehicle",
        { pace = pace, tolerance = 0.25, timeoutMs = settings.commitMs + 1500, cautionSkip = true,
            homeOk = true, stallMs = 800, maximumRecoveries = 0, maximumConsecutiveStalls = 1,
            maximumTraversalFailures = 1, pathStartupGraceMs = 1200, maximumRepathMs = 1200 })
    if started == nil then
        Evade.metrics.rejected = Evade.metrics.rejected + 1
        return false
    end
    loop.adoptState(actor.uid, shell, started)
    local entry = Evade.active[actor.uid]
    if entry == nil then
        entry = { replans = 0, startedAtMs = now, ox = shell:getX(), oy = shell:getY() }
        Evade.active[actor.uid] = entry
        Evade.metrics.evasions = Evade.metrics.evasions + 1
        if tHit <= settings.imminentS then Evade.metrics.imminent = Evade.metrics.imminent + 1 end
    else
        entry.replans = entry.replans + 1
        Evade.metrics.replans = Evade.metrics.replans + 1
    end
    entry.x, entry.y, entry.z, entry.side = escape.x, escape.y, escape.z, escape.side
    entry.waiting, entry.waitUntilMs, entry.waitCapMs = false, nil, nil
    entry.untilMs = now + settings.commitMs
    entry.issuedAtMs = now
    entry.startX, entry.startY = shell:getX(), shell:getY()
    return true
end

function Evade.finish(uid, actor, shell, loop, now)
    local entry = Evade.active[uid]
    Evade.active[uid] = nil
    Evade.cooldown[uid] = now + Evade.settings.cooldownMs
    local resume = Evade.resumes[uid]
    Evade.resumes[uid] = nil
    if resume == nil or entry == nil then return false end
    local state = loop.states[uid]
    local free = type(state) == "table" and (state.intent == "evade_vehicle" or state.intent == "evade_wait" or (state.kind == "idle"
        and (state.intent == "hold" or state.intent == "scan")))
    if not free then return false end
    local started = loop.startMovement(actor, shell, resume.target, resume.intent, { pace = resume.pace })
    if started == nil then return false end
    loop.adoptState(uid, shell, started)
    Evade.metrics.resumed = Evade.metrics.resumed + 1
    return true
end

function Evade.arrived(shell, entry)
    local dx, dy = shell:getX() - entry.x, shell:getY() - entry.y
    return dx * dx + dy * dy <= 1.0
end

function Evade.laneBusy(entry, near)
    if #near == 0 then return false end
    return Evade.worst(near, entry.ox, entry.oy, entry.z, Evade.settings.margin) ~= nil
end

function Evade.wait(uid, shell, loop, entry, now)
    local settings = Evade.settings
    if entry.waitCapMs == nil then entry.waitCapMs = now + settings.waitCapMs end
    local state = loop.states[uid]
    if type(state) == "table" and state.intent == "evade_wait" and entry.waitUntilMs ~= nil
            and now < entry.waitUntilMs - settings.scanMs then return end
    entry.waiting = true
    entry.waitUntilMs = now + settings.waitStepMs
    loop.adoptState(uid, shell, { kind = "idle", intent = "evade_wait", cooldownUntilMs = entry.waitUntilMs })
end

function Evade.review(uid, actor, shell, loop, models, now, budget)
    local settings = Evade.settings
    local x, y, z = shell:getX(), shell:getY(), shell:getZ()
    local near = Evade.near(models, x, y)
    local entry = Evade.active[uid]
    local state = loop.states[uid]
    local tHit, hitModel, fx, fy, across
    local avoid
    if #near > 0 then
        tHit, hitModel, fx, fy, across = Evade.worst(near, x, y, z, settings.margin)
        budget.evals = budget.evals + 1
    end
    if entry ~= nil then
        local stillRunning = type(state) == "table" and state.intent == "evade_vehicle"
            and type(state.action) == "table" and state.action.status == "running"
        if tHit == nil then
            if stillRunning and not Evade.arrived(shell, entry) and now < entry.untilMs then return end
            if Evade.laneBusy(entry, near) and (entry.waitCapMs == nil or now < entry.waitCapMs) then
                Evade.wait(uid, shell, loop, entry, now)
                return
            end
            Evade.finish(uid, actor, shell, loop, now)
            return
        end
        local pointThreat = Evade.worst(near, entry.x, entry.y, entry.z, settings.margin)
        local stuck = now - entry.issuedAtMs >= settings.stuckMs and (x-entry.startX)^2+(y-entry.startY)^2 < 0.0625
        if stillRunning and pointThreat == nil and now < entry.untilMs and not stuck then return end
        if stuck then avoid = entry end
        if now - entry.issuedAtMs < settings.reissueMs then return end
        if entry.replans >= settings.replanLimit then
            Evade.metrics.blocked = Evade.metrics.blocked + 1
            Evade.finish(uid, actor, shell, loop, now)
            Evade.cooldown[uid] = now + settings.cooldownMs * 2
            return
        end
    elseif tHit == nil then
        return
    else
        local resting = Evade.cooldown[uid]
        if resting ~= nil and now < resting and tHit > settings.imminentS * 0.5 then return end
    end
    Evade.metrics.threats = Evade.metrics.threats + 1
    if tHit > settings.imminentS and type(state) == "table" and state.kind == "combat" then return end
    local cell = getCell()
    local escape = Evade.escape(cell, near, x, y, z, hitModel, fx, fy, across, tHit, actor, shell, avoid)
    if escape == nil then
        Evade.metrics.blocked = Evade.metrics.blocked + 1
        Evade.cooldown[uid] = now + settings.cooldownMs
        return
    end
    if entry == nil then Evade.rememberResume(uid, state) end
    Evade.begin(actor, shell, loop, escape, tHit, now, state)
end

function Evade.tick(now)
    local settings = Evade.settings
    if not settings.enabled then return 0 end
    now = tonumber(now) or clock()
    if now < Evade.nextScanAtMs then return 0 end
    Evade.nextScanAtMs = now + settings.scanMs
    local loop = ProjectALife.DecisionLoop
    if loop == nil or type(loop.order) ~= "table" or type(loop.startMovement) ~= "function"
            or type(loop.adoptState) ~= "function" then return 0 end
    Evade.metrics.scans = Evade.metrics.scans + 1
    local models = Evade.refreshMovers(now)
    local registry = ProjectALife.ActorRegistry
    local handled = 0
    if #models == 0 then
        local pending = false
        for _ in pairs(Evade.active) do pending = true; break end
        if not pending then return 0 end
    end
    local budget = { evals = 0 }
    for _ = 1, #loop.order do
        if budget.evals >= settings.maxEvals then break end
        local index = ((Evade.cursor or 0) % #loop.order) + 1
        Evade.cursor = index
        local uid = loop.order[index]
        local actor = (registry.peek or registry.read)(uid)
        local shell = actor ~= nil and actor.lifecycle == "active" and loop.shellFor(actor) or nil
        if shell ~= nil then
            if Evade.active[uid] == nil and Evade.coreOn("core_evade_stationary_skip")
                    and not Evade.anyNear(models, shell:getX(), shell:getY()) then
                Evade.metrics.skipped = Evade.metrics.skipped + 1
            elseif Evade.eligible(shell) then
                if budget.evals < settings.maxEvals then
                    Evade.review(uid, actor, shell, loop, models, now, budget)
                    handled = handled + 1
                end
            elseif Evade.active[uid] ~= nil then
                Evade.active[uid] = nil
                Evade.resumes[uid] = nil
            end
        elseif Evade.active[uid] ~= nil then Evade.forget(uid) end
    end
    for uid in pairs(Evade.active) do
        local still = false
        for index = 1, #loop.order do
            if loop.order[index] == uid then still = true; break end
        end
        if not still then
            Evade.active[uid] = nil
            Evade.resumes[uid] = nil
        end
    end
    return handled
end

function Evade.forget(uid)
    Evade.active[uid] = nil
    Evade.cooldown[uid] = nil
    Evade.resumes[uid] = nil
end

function Evade.reset()
    Evade.tracks, Evade.movers, Evade.active, Evade.cooldown, Evade.resumes = {}, {}, {}, {}, {}
    Evade.nextScanAtMs, Evade.cursor = 0, 0
end

return Evade
