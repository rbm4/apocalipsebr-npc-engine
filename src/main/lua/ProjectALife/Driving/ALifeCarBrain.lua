ProjectALife = ProjectALife or {}
if ProjectALife.CarBrain ~= nil then return ProjectALife.CarBrain end

local B = {
    settings = {
        evalMs = 1500, windowMs = 100, perWindow = 8, exitGraceMs = 15000, bindMax = 4, idsMs = 5000, rowMax = 160, rowIdleMs = 90000,
        stopKmh = 8, siegeCount = 3, threatHoldMs = 1500, stuckExitSec = 45, stuckSpeedKmh = 2, fuelEmptyPct = 1,
        arrivedHoldMs = 4000, arriveTiles = 40, clearMs = 8000, minFightMs = 6000, fleeCrowd = 6, boardTiles = 14,
        fleeHits = 4, hitWindowMs = 6000, boardMs = 20000, boardTries = 2, wantMs = 30000, idleBoardMs = 90000, exitCoolMs = 10000, fuelMinPct = 3,
        logMs = 30000,
    },
    metrics = { evals = 0, skipped = 0, exits = 0, boards = 0, refused = 0, abandoned = 0, requests = 0, rows = 0, worst = 0 },
    rows = {},
    rowCount = 0,
    adapters = {},
    crewCar = {},
    spent = 0,
    window = -1,
    ids = {},
    idsAt = -1e12,
    cursor = 0,
    logAt = {},
    last = nil,
}
ProjectALife.CarBrain = B

function B.row(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function B.on() return B.row("car_brain") end
function B.exitOn() return B.on() and B.row("car_brain_exit") end
function B.boardOn() return B.on() and B.row("car_brain_board") end
function B.threatsOn() return B.on() and B.row("car_brain_threats") end

function B.now()
    if type(B.adapters.now) == "function" then return B.adapters.now() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function B.read(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, value = pcall(obj[method], obj, ...)
    if ok then return value end
    return nil
end

function B.num(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value then return fallback end
    return value
end

function B.hash(key)
    local text, h = tostring(key), 7
    for i = 1, #text do h = (h * 31 + string.byte(text, i)) % 1000003 end
    return h
end

function B.say(key, text, now)
    local last = B.logAt[key]
    if last ~= nil and now - last < B.settings.logMs then return end
    B.logAt[key] = now
    if type(print) == "function" then print("[ALIFE-CARBRAIN] " .. text) end
end

function B.rowFor(id, now)
    local row = B.rows[id]
    if row == nil then
        if B.rowCount >= B.settings.rowMax then B.prune(now, true) end
        row = { state = "inside", nextAt = now + B.hash(id) % B.settings.evalMs, seen = now, tries = 0 }
        B.rows[id] = row
        B.rowCount = B.rowCount + 1
        B.metrics.rows = B.rowCount
    end
    row.seen = now
    return row
end

function B.prune(now, force)
    for id, row in pairs(B.rows) do
        if force or now - (row.seen or 0) > B.settings.rowIdleMs then
            B.rows[id] = nil
            B.rowCount = B.rowCount - 1
        end
    end
    if B.rowCount < 0 then B.rowCount = 0 end
end

function B.budget(now)
    local w = math.floor(now / B.settings.windowMs)
    if w ~= B.window then B.window, B.spent = w, 0 end
    if B.spent >= B.settings.perWindow then
        B.metrics.skipped = B.metrics.skipped + 1
        return false
    end
    B.spent = B.spent + 1
    return true
end

function B.sirenCount(id, now)
    local attack = ProjectALife.ZombieCarAttack
    local rec = attack ~= nil and type(attack.cars) == "table" and attack.cars[id] or nil
    if type(rec) ~= "table" or type(rec.seen) ~= "table" then return 0 end
    local memory = type(attack.settings) == "table" and attack.settings.memoryMs or 2500
    local near = 0
    for _, stamp in pairs(rec.seen) do
        if type(stamp) == "number" and now >= stamp and now - stamp <= memory then near = near + 1 end
    end
    return near
end

local detachedSeats = {vehicle_enter=0, vehicle_passenger=1}

function B.detachedOperation(id)
    return detachedSeats[id] ~= nil or id == "vehicle_exit" or id == "vehicle_drive"
end

function B.detached(request, id, anchor, sequence, seated)
    if detachedSeats[id] ~= nil and not seated then
        local action = B.requestedBoard({want="routine"}, {inCar=seated})
        if action ~= "board" then return "failed" end
    end
    return request(id, anchor.x, anchor.y, anchor.z, sequence)
end

function B.usable(f)
    if f.burnt == true or f.disabled == true then return false end
    local fuel = f.fuelPct
    if fuel ~= nil and fuel < B.settings.fuelMinPct then return false end
    return true
end

-- driver first, then by seat
function B.order(crew)
    local list = {}
    for _, m in ipairs(crew or {}) do list[#list + 1] = m end
    table.sort(list, function(a, b)
        local sa, sb = B.num(a.seat, 99), B.num(b.seat, 99)
        if sa ~= sb then return sa < sb end
        return tostring(a.uid) < tostring(b.uid)
    end)
    return list
end

-- states: inside -> (exit) -> out; out -> (board) -> boarding -> inside; out -> abandoned | done
function B.decideInside(row, f, now)
    local c = B.settings
    if f.player == true or f.exiting == true then return nil end
    if f.attack == true then
        row.threatSince, row.stillSince, row.arrivedSince = nil, nil, nil
        return nil
    end
    if f.burnt == true then return "exit", "burning" end
    if f.disabled == true then return "exit", "disabled" end
    local crowd = math.max(B.num(f.siege, 0), B.num(f.crowd, 0))
    local threat = crowd >= c.siegeCount or B.num(f.hostiles, 0) > 0 or f.noted == true
    if not f.hold and threat and B.num(f.speed, 0) < c.stopKmh then
        row.threatSince = row.threatSince or now
        if now - row.threatSince >= c.threatHoldMs then
            return "exit", (crowd >= c.siegeCount) and "siege" or "threat"
        end
    else
        row.threatSince = nil
    end
    if not f.hold and not f.terrainWaiting and f.phase == "driving" and B.num(f.speed, 0) < c.stuckSpeedKmh and f.hasRoute == true then
        row.stillSince = row.stillSince or now
        if (now - row.stillSince) / 1000 >= c.stuckExitSec then return "exit", "stuck" end
    else
        row.stillSince = nil
    end
    local fuel = f.fuelPct
    if fuel ~= nil and fuel <= c.fuelEmptyPct and B.num(f.speed, 0) < c.stuckSpeedKmh then
        return "exit", "fuel_out"
    end
    if not f.hold and not f.retainCrew and f.driveOn ~= true and f.systemCar == true and f.parked == true and f.routeLeft == 0 and f.destTiles ~= nil and f.destTiles <= c.arriveTiles then
        row.arrivedSince = row.arrivedSince or now
        if now - row.arrivedSince >= c.arrivedHoldMs then return "exit", "arrived" end
    else
        row.arrivedSince = nil
    end
    return nil
end

function B.decideOutside(row, f, now)
    local action, why = B.decideOutsideRaw(row, f, now)
    if action == "board" and f.noDriver == true then
        B.metrics.noDriver = (B.metrics.noDriver or 0) + 1
        return "abandon", "no_driver"
    end
    return action, why
end

function B.requestedBoard(row, f)
    if f.inCar == true then return "seated", "already_in" end
    if row.want ~= nil then return "board", row.want end
end

function B.decideOutsideRaw(row, f, now)
    local c = B.settings
    if f.inCar == true then return "seated", "already_in" end
    if row.state == "abandoned" then return nil end
    if row.want ~= nil and now - (row.wantAt or now) > c.wantMs then row.want, row.wantAt = nil, nil end
    if row.state == "boarding" then
        if now >= (row.boardUntil or 0) then
            row.tries = (row.tries or 0) + 1
            if row.tries >= c.boardTries then return "abandon", "board_timeout" end
            row.state, row.want, row.wantAt = "out", row.lastWant, now
        else
            return nil
        end
    end
    if row.exitWhy == "burning" or row.exitWhy == "fuel_out" or row.exitWhy == "stuck" or row.exitWhy == "disabled" then return "abandon", row.exitWhy end
    if not B.usable(f) then
        if row.exitWhy ~= nil then return "abandon", "unusable" end
        return nil
    end
    if B.num(f.crewNear, 0) <= 0 then return nil end
    if row.exitedAt ~= nil and now - row.exitedAt < c.exitCoolMs and row.want == nil then return nil end
    local crowd = math.max(B.num(f.siege, 0), B.num(f.crowd, 0))
    local threat = crowd > 0 or B.num(f.hostiles, 0) > 0 or f.noted == true
    if crowd >= c.fleeCrowd or B.num(f.hits, 0) >= c.fleeHits then return "board", "flee" end
    local requested, reason = B.requestedBoard(row, f)
    if requested ~= nil then return requested, reason end
    if threat then
        row.clearSince = nil
        return nil
    end
    row.clearSince = row.clearSince or now
    if (row.exitWhy == "threat" or row.exitWhy == "siege") and now - row.clearSince >= c.clearMs
            and now - (row.exitedAt or 0) >= c.minFightMs then
        return "board", "after_fight"
    end
    if f.wantTravel == true then
        row.idleSince = row.idleSince or now
        if now - row.idleSince >= c.idleBoardMs then return "board", "travel" end
    else
        row.idleSince = nil
    end
    return nil
end

function B.apply(owner, id, action, why, row, now)
    local m = B.metrics
    if action == "exit" then
        local order = B.adapters.exit or function(o, i) if type(o.getOut) == "function" then o.getOut(i) return true end return false end
        local ok, done = pcall(order, owner, id, why)
        if ok and done ~= false then
            row.state, row.exitWhy, row.exitedAt, row.threatSince, row.clearSince = "out", why, now, nil, nil
            m.exits = m.exits + 1
            B.say("exit:" .. tostring(id), "car " .. tostring(id) .. " crew gets out (" .. tostring(why) .. ")", now)
            return true
        end
        m.refused = m.refused + 1
        return false
    elseif action == "board" then
        local order = B.adapters.board or function(o, i) if type(o.getIn) == "function" then o.getIn(i) return true end return false end
        local ok, done = pcall(order, owner, id, why)
        if ok and done ~= false then
            row.state, row.boardUntil, row.want, row.wantAt, row.lastWant = "boarding", now + B.settings.boardMs, nil, nil, why
            m.boards = m.boards + 1
            B.say("board:" .. tostring(id), "car " .. tostring(id) .. " crew boards (" .. tostring(why) .. ")", now)
            return true
        end
        m.refused = m.refused + 1
        return false
    elseif action == "seated" then
        row.state, row.tries, row.exitWhy, row.idleSince = "inside", 0, nil, nil
        return true
    elseif action == "abandon" then
        row.state = "abandoned"
        m.abandoned = m.abandoned + 1
        B.say("abandon:" .. tostring(id), "car " .. tostring(id) .. " left behind (" .. tostring(why) .. ")", now)
        return true
    end
    return false
end

-- a squad module asks its crew to board (flee, retreat, trip, drive-by); consumed by the slow evaluation
function B.request(id, why, now)
    if not B.boardOn() or id == nil then return false end
    now = now or B.now()
    local row = B.rowFor(id, now)
    row.want, row.wantAt = why or "trip", now
    if row.state == "abandoned" then row.state = "out" row.tries = 0 end
    B.metrics.requests = B.metrics.requests + 1
    return true
end

-- a hit, shot or hostile sighting at the car
function B.noteThreat(id, now)
    if not B.on() or id == nil then return false end
    now = now or B.now()
    local row = B.rowFor(id, now)
    if row.hitAt == nil or now - row.hitAt > B.settings.hitWindowMs then row.hits = 0 end
    row.hits, row.hitAt, row.notedAt = (row.hits or 0) + 1, now, now
    return true
end

function B.uidOf(body)
    local data = B.read(body, "getModData")
    if type(data) == "table" and type(data.ProjectALifeUID) == "string" then return data.ProjectALifeUID end
    return nil
end

-- event: a crew body was hit or shot at (called from the health hit path)
function B.noteBodyHit(target, attacker, now)
    if target == nil or not B.threatsOn() then return false end
    now = now or B.now()
    local uid = B.uidOf(target)
    local id = uid ~= nil and B.crewCar[uid] or nil
    if id == nil then
        local car = B.read(target, "getVehicle")
        id = car ~= nil and B.read(car, "getId") or nil
    end
    if id == nil then return false end
    B.metrics.hitsNoted = (B.metrics.hitsNoted or 0) + 1
    return B.noteThreat(id, now)
end

-- an active threat mark on a crew body (a hit or sighting already raised by the combat code)
function B.markHostile(body)
    local mark = ProjectALife.ThreatMark
    return mark ~= nil and type(mark.marks) == "table" and body ~= nil and mark.marks[body] ~= nil
end

function B.squadCar(id, s)
    if not B.row("car_brain_squad_arrive") or id == nil then return false end
    if s.stopRequested == true or s.resumeIntent == false or s.exitRequested == true or s.bail ~= nil then return false end
    local offline = ProjectALife.CarOffline
    if offline == nil or type(offline.byVehicle) ~= "function" then return false end
    local ok, squad = pcall(offline.byVehicle, id)
    if not ok or squad == nil then return false end
    local trip = type(squad) == "table" and squad.carTrip or nil
    if type(trip) == "table" and (trip.paused == true or trip.command == "stop") then return false end
    return true
end

function B.sessionFacts(owner, s, row, now)
    local v = s.vehicle
    local id = B.read(v, "getId")
    local f = { id = id, inCar = true, phase = s.phase, speed = math.abs(B.num(B.read(v, "getCurrentSpeedKmHour"), 0)),
        parked = s.phase == "seated", burnt = B.read(v, "isBurnt") == true,
        routeLeft = type(s.route) == "table" and #s.route or 0 }
    f.hasRoute = f.routeLeft > 0
    local fuel = B.read(v, "getRemainingFuelPercentage")
    if type(fuel) == "number" then f.fuelPct = fuel end
    f.exiting = s.exitRequested == true or s.exitAt ~= nil or s.detaching == true or s.joining ~= nil
    f.systemCar = s.systemArrival == true or s.carAction == true or B.squadCar(id, s)
    if ProjectALife.DrivebyOn ~= nil and ProjectALife.DrivebyOn.keeps(v) then f.driveOn = true end
    local mode = ProjectALife.DrivingCarMode
    f.player = mode ~= nil and type(mode.player) == "function" and mode.player(id) == true
    local attack, health = ProjectALife.CarAttack, ProjectALife.CarHullHealth
    f.attack = attack and attack.active(s) or s.attackDrive == true or mode and type(mode.get) == "function" and mode.get(id) == "attack"
    f.retainCrew = attack and attack.retained(s) or s.retainCrew == true
    f.hold = s.stopRequested == true or s.resumeIntent == false
    f.terrainWaiting = s.terrainWaiting == true
    f.disabled = health and health.disabled and health.disabled(v) or false
    f.siege = B.sirenCount(id, now)
    f.noted = B.threatsOn() and row.notedAt ~= nil and now - row.notedAt <= 6000
    f.hits = f.noted and row.hits or 0
    if type(B.adapters.hostiles) == "function" then f.hostiles = B.adapters.hostiles(v, s)
    elseif B.threatsOn() and B.markHostile(s.npc) then f.hostiles = 1 end
    local dest = type(s.dest) == "table" and s.dest or (type(s.route) == "table" and s.route[#s.route]) or nil
    if type(dest) == "table" and tonumber(dest.x) ~= nil then
        f.destTiles = math.sqrt((B.num(B.read(v, "getX"), 0) - dest.x) ^ 2 + (B.num(B.read(v, "getY"), 0) - dest.y) ^ 2)
    elseif f.systemCar then
        f.destTiles = 0
    end
    return f
end

function B.watch(owner, s, now)
    if type(s) ~= "table" or s.vehicle == nil or not B.exitOn() then return false end
    now = now or B.now()
    local id = B.read(s.vehicle, "getId")
    if id == nil then return false end
    local row = B.rowFor(id, now)
    if now < row.nextAt then return false end
    if not B.budget(now) then return false end
    row.nextAt = now + B.settings.evalMs
    B.metrics.evals = B.metrics.evals + 1
    local f = (B.adapters.sessionFacts or B.sessionFacts)(owner, s, row, now)
    if row.state ~= "inside" then
        if f.exiting == true then return false end
        if row.state == "out" and row.exitedAt ~= nil and now - row.exitedAt < B.settings.exitGraceMs then return false end
        local action, why = B.decideOutside(row, { inCar = true }, now)
        if action ~= nil then B.apply(owner, id, action, why, row, now) end
        return false
    end
    local action, why = B.decideInside(row, f, now)
    if action ~= nil then return B.apply(owner, id, action, why, row, now) end
    return false
end

function B.refreshIds(owner, now)
    if now - B.idsAt < B.settings.idsMs then return end
    B.idsAt = now
    local ids = {}
    local map = {}
    for id, binding in pairs(owner.bindings or {}) do
        ids[#ids + 1] = id
        for _, spec in ipairs(type(binding) == "table" and binding.crew or {}) do
            if type(spec) == "table" and spec.uid ~= nil then map[spec.uid] = id end
        end
    end
    B.crewCar = map
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    B.ids = ids
    B.prune(now, false)
end

function B.noDriver(owner, id, binding)
    if not B.row("car_brain_nodriver") then return false end
    local modes = type(owner) == "table" and owner.carModes or nil
    if type(modes) == "table" and modes[id] == "player" then return true end
    if type(binding) ~= "table" or type(binding.crew) ~= "table" then return false end
    for _, spec in ipairs(binding.crew) do
        if (spec.seat or 0) == 0 then return false end
    end
    return true
end

function B.bindingFacts(owner, id, binding, row, now)
    local v = type(getVehicleById) == "function" and getVehicleById(id) or nil
    if v == nil then return nil end
    local f = { id = id, inCar = false, burnt = B.read(v, "isBurnt") == true }
    local health = ProjectALife.CarHullHealth
    f.disabled = health and health.disabled and health.disabled(v) or false
    local fuel = B.read(v, "getRemainingFuelPercentage")
    if type(fuel) == "number" then f.fuelPct = fuel end
    f.siege = B.sirenCount(id, now)
    f.noted = B.threatsOn() and row.notedAt ~= nil and now - row.notedAt <= 6000
    f.hits = f.noted and row.hits or 0
    local vx, vy = B.num(B.read(v, "getX"), 0), B.num(B.read(v, "getY"), 0)
    local fleet = ProjectALife.DrivingFleet
    local near = 0
    for _, spec in ipairs(binding.crew or {}) do
        local body = fleet ~= nil and type(fleet.find) == "function" and fleet.find(spec) or nil
        if body ~= nil then
            if B.read(body, "getVehicle") ~= nil then f.inCar = true
            elseif math.sqrt((B.num(B.read(body, "getX"), 0) - vx) ^ 2 + (B.num(B.read(body, "getY"), 0) - vy) ^ 2) <= B.settings.boardTiles then
                near = near + 1
                if f.shell == nil then f.shell = body end
                if B.threatsOn() and B.markHostile(body) then f.hostiles = (f.hostiles or 0) + 1 end
            end
        end
    end
    f.crewNear = near
    f.noDriver = B.noDriver(owner, id, binding)
    if f.shell ~= nil then
        local withdraw = ProjectALife.ModuleWithdraw
        if withdraw ~= nil and type(withdraw.countCrowd) == "function" then
            local ok, n = pcall(withdraw.countCrowd, f.shell, 8, 40)
            if ok then f.crowd = B.num(n, 0) end
        end
    end
    if type(B.adapters.hostiles) == "function" then f.hostiles = B.adapters.hostiles(v, binding) end
    f.wantTravel = type(binding.dest) == "table" or type(binding.route) == "table"
    f.shell = nil
    return f
end

-- standing crews: a few bindings per window, each at its own staggered cadence
function B.tickOwner(owner, now)
    if type(owner) ~= "table" or not B.boardOn() or (type(owner.getIn) ~= "function" and B.adapters.board == nil) then return 0 end
    now = now or B.now()
    B.refreshIds(owner, now)
    local ids, n, done = B.ids, #B.ids, 0
    if n == 0 then return 0 end
    for _ = 1, math.min(n, B.settings.bindMax) do
        B.cursor = B.cursor % n + 1
        local id = ids[B.cursor]
        local binding = owner.bindings[id]
        local session = owner.sessions ~= nil and owner.sessions[id] or nil
        if binding ~= nil and session == nil then
            local row = B.rowFor(id, now)
            if row.state == "inside" then row.state = "out" end
            if now >= row.nextAt and B.budget(now) then
                row.nextAt = now + B.settings.evalMs
                done = done + 1
                B.metrics.evals = B.metrics.evals + 1
                local f = (B.adapters.bindingFacts or B.bindingFacts)(owner, id, binding, row, now)
                if f ~= nil then
                    local action, why = B.decideOutside(row, f, now)
                    if action ~= nil then B.apply(owner, id, action, why, row, now) end
                end
            end
        end
    end
    if done > B.metrics.worst then B.metrics.worst = done end
    return done
end

function B.qaLine()
    local m = B.metrics
    return "[ALIFE-QA] CarBrain: row=" .. tostring(B.on()) .. " evals=" .. m.evals .. " skipped=" .. m.skipped .. " exits=" .. m.exits
        .. " boards=" .. m.boards .. " abandoned=" .. m.abandoned .. " refused=" .. m.refused .. " requests=" .. m.requests .. " rows=" .. m.rows
end

return B
