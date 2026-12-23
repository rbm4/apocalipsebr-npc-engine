require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Driving/ALifeCarBrain"

ProjectALife = ProjectALife or {}
if ProjectALife.CarGuard ~= nil then return ProjectALife.CarGuard end

local Guard = {
    settings = {
        stuckMs = 20000, healGapMs = 8000, ringTiles = 4,
        idleGameMinutes = 30, idleNearTiles = 5, idleFlees = 2, arriveTiles = 40,
        maxSeats = 16,
    },
    metrics = { watched = 0, healed = 0, healFailed = 0, idleLeaves = 0, seatsCleared = 0, droppedSessions = 0, recordsDropped = 0 },
    adapters = {},
    last = nil,
}
ProjectALife.CarGuard = Guard

function Guard.row(name)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return true end
    return lab.enabled(name) == true
end

function Guard.stuckOn() return Guard.row("car_stuck_guard") end
function Guard.idleOn() return Guard.row("car_idle_leave") end
function Guard.seatOn() return Guard.row("mp_callback_guard") end

function Guard.now()
    if type(Guard.adapters.now) == "function" then return Guard.adapters.now() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Guard.gameMinutes()
    if type(Guard.adapters.gameMinutes) == "function" then return Guard.adapters.gameMinutes() end
    if type(getGameTime) ~= "function" then return nil end
    local ok, hours = pcall(function() return getGameTime():getWorldAgeHours() end)
    if ok and tonumber(hours) ~= nil then return tonumber(hours) * 60 end
    return nil
end

function Guard.paused()
    return type(isGamePaused) == "function" and isGamePaused() == true
end

function Guard.say(key, text)
    local safe = ProjectALife.SafeCall
    if safe ~= nil and not safe.allow("carguard:" .. tostring(key)) then return end
    local log = ProjectALife.DrivingLog
    if log ~= nil and type(log.add) == "function" then pcall(log.add, text) end
    if type(print) == "function" then print("[ALIFE-CARGUARD] " .. text) end
end

function Guard.read(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, value = pcall(obj[method], obj, ...)
    if ok then return value end
    return nil
end

-- transition state of a driving session, nil when it is in a stable state
function Guard.transitional(s)
    if type(s) ~= "table" then return nil end
    local phase = s.phase
    if s.exitAt ~= nil or s.exitRequested == true or phase == "exitwait" or phase == "crewexit" or phase == "walkaway"
            or phase == "parking" or phase == "awaywait" then return "exiting" end
    if (phase == "approach" or phase == "boarding" or phase == "entrywait") and s.entryComplete ~= true then return "boarding" end
    return nil
end

function Guard.signature(s, kind)
    local npc = s.npc
    local x, y = Guard.read(npc, "getX"), Guard.read(npc, "getY")
    local vehicle = Guard.read(npc, "getVehicle")
    return tostring(kind) .. "|" .. tostring(s.phase) .. "|" .. tostring(s.exitAt) .. "|" .. tostring(s.exitRequested) .. "|"
        .. tostring(x ~= nil and math.floor(x * 2) or "?") .. "," .. tostring(y ~= nil and math.floor(y * 2) or "?") .. "|"
        .. tostring(vehicle ~= nil)
end

-- free square on a ring around the car, nil when none is found
function Guard.freeSquare(v)
    if type(Guard.adapters.freeSquare) == "function" then return Guard.adapters.freeSquare(v) end
    if type(getCell) ~= "function" or v == nil then return nil end
    local cell = getCell()
    local vx, vy, vz = Guard.read(v, "getX"), Guard.read(v, "getY"), Guard.read(v, "getZ") or 0
    if cell == nil or vx == nil or vy == nil then return nil end
    vx, vy, vz = math.floor(vx), math.floor(vy), math.floor(vz)
    for ring = 2, Guard.settings.ringTiles do
        for dx = -ring, ring do
            for dy = -ring, ring do
                if math.max(math.abs(dx), math.abs(dy)) == ring then
                    local square = cell:getGridSquare(vx + dx, vy + dy, vz)
                    if square ~= nil and Guard.read(square, "isFree", false) == true
                            and Guard.read(square, "isSolid") ~= true then return square end
                end
            end
        end
    end
    return nil
end

-- takes the body out of the car and sets it down next to it
function Guard.release(npc, v)
    if npc == nil then return false end
    local inside = Guard.read(npc, "getVehicle") ~= nil
    local seats = ProjectALife.DrivingSeats
    if v ~= nil and seats ~= nil then pcall(seats.exit, v, npc) end
    local native = Guard.read(npc, "getVehicle")
    if native ~= nil and type(npc.setVehicle) == "function" then pcall(npc.setVehicle, npc, nil) end
    if seats ~= nil and type(seats.forget) == "function" then pcall(seats.forget, npc, v) end
    local entry = ProjectALife.DrivingEntry
    if entry ~= nil and type(entry.clear) == "function" then pcall(entry.clear, npc) end
    if type(npc.setCollidable) == "function" then pcall(npc.setCollidable, npc, true) end
    if inside and v ~= nil then
        local square = Guard.freeSquare(v)
        if square ~= nil then
            pcall(function()
                npc:setX(square:getX() + 0.5)
                npc:setY(square:getY() + 0.5)
                npc:setZ(square:getZ())
                if type(npc.setLastX) == "function" then npc:setLastX(square:getX() + 0.5) end
                if type(npc.setLastY) == "function" then npc:setLastY(square:getY() + 0.5) end
            end)
        end
    end
    return true
end

-- ends the session and releases the body; never throws
function Guard.heal(owner, s, kind)
    local v, npc = s.vehicle, s.npc
    local id = Guard.read(v, "getId")
    Guard.metrics.healed = Guard.metrics.healed + 1
    Guard.last = tostring(id) .. ":" .. tostring(kind) .. ":" .. tostring(s.phase)
    Guard.say("heal:" .. tostring(id), "Car " .. tostring(id) .. " crew stuck in the " .. tostring(kind) .. " state (phase "
        .. tostring(s.phase) .. "); resetting the NPC and ending the drive session.")
    local fleet = ProjectALife.DrivingFleet
    local finished = false
    if fleet ~= nil and type(fleet.focus) == "function" and type(owner) == "table" and type(owner.finish) == "function" then
        local ok = pcall(fleet.focus, owner, s, owner.finish, "Crew stuck in the car; reset.", true)
        finished = ok == true
    end
    if not finished then Guard.dropSession(owner, s) end
    local ok = pcall(Guard.release, npc, v)
    if not ok then Guard.metrics.healFailed = Guard.metrics.healFailed + 1 end
    return true
end

-- last resort when the finish path itself throws: forget the session so the error stops repeating
function Guard.dropSession(owner, s)
    if type(owner) ~= "table" or s == nil then return false end
    Guard.metrics.droppedSessions = Guard.metrics.droppedSessions + 1
    local id = Guard.read(s.vehicle, "getId")
    if type(owner.sessions) == "table" and id ~= nil and owner.sessions[id] == s then owner.sessions[id] = nil end
    if owner.active == s then owner.active = nil end
    if type(owner.departures) == "table" and id ~= nil then owner.departures[id] = nil end
    if type(owner.pending) == "table" and id ~= nil then owner.pending[id] = nil end
    return true
end

-- called once per session tick; heals a session whose transition made no progress for stuckMs
function Guard.watch(owner, s, now)
    local brain = ProjectALife.CarBrain
    if brain ~= nil and type(s) == "table" and brain.on() then pcall(brain.watch, owner, s, now) end
    if not Guard.stuckOn() or type(s) ~= "table" then
        if type(s) == "table" then s.carStuck = nil end
        return false
    end
    now = now or Guard.now()
    local kind = Guard.transitional(s)
    if kind == nil then
        s.carStuck = nil
        return false
    end
    Guard.metrics.watched = Guard.metrics.watched + 1
    local sig = Guard.signature(s, kind)
    local row = s.carStuck
    if row == nil or row.sig ~= sig or Guard.paused() then
        s.carStuck = { sig = sig, since = now }
        return false
    end
    if now - row.since < Guard.settings.stuckMs then return false end
    if row.healedAt ~= nil and now - row.healedAt < Guard.settings.healGapMs then return false end
    row.healedAt = now
    return Guard.heal(owner, s, kind)
end

-- parked NPC car with a driver and no job: the next job, or leave
function Guard.idleAction(row, f, gameMinutes)
    local c = Guard.settings
    if type(row) ~= "table" or type(f) ~= "table" or gameMinutes == nil then return nil end
    local eligible = Guard.idleOn() and f.npcCar == true and f.parked == true and f.busy ~= true
        and f.deliberate == nil and f.disabled ~= true and f.driveOn ~= true
        and (f.arrival == true or f.driveBy == true or f.traveler == true)
        and not (f.playerTiles ~= nil and f.playerTiles < c.idleNearTiles)
    if not eligible then
        row.idleFrom, row.idleLeaves = nil, nil
        return nil
    end
    row.idleFrom = row.idleFrom or gameMinutes
    if gameMinutes - row.idleFrom < c.idleGameMinutes then return nil end
    row.idleFrom = gameMinutes
    row.idleLeaves = (row.idleLeaves or 0) + 1
    Guard.metrics.idleLeaves = Guard.metrics.idleLeaves + 1
    if (tonumber(f.routeLeft) or 0) > 0 then return "resume", "route_left" end
    if f.traveler == true and f.destTiles ~= nil and f.destTiles > c.arriveTiles then return "continue", "next_job" end
    if row.idleLeaves <= c.idleFlees then return "flee", "idle_timeout" end
    return "end", "idle_timeout"
end

-- a seat whose recorded occupant is gone: clear the reference, never throw
function Guard.clearSeat(car, seat)
    if car == nil or seat == nil then return false end
    local ok = pcall(function() car:clearPassenger(seat) end)
    if ok then Guard.metrics.seatsCleared = Guard.metrics.seatsCleared + 1 end
    return ok
end

-- a seat record that throws: log once per 30 s, free the seat if it still names this body or a dead one, drop the record
function Guard.vanished(npc, err)
    Guard.metrics.recordsDropped = Guard.metrics.recordsDropped + 1
    local safe = ProjectALife.SafeCall
    if safe ~= nil then safe.report("seat_record", err) end
    local seats = ProjectALife.DrivingSeats
    local r = seats ~= nil and type(seats.records) == "table" and seats.records[npc] or nil
    if r == nil then return false end
    if r.vehicle ~= nil and r.seat ~= nil then
        pcall(function()
            local holder = r.vehicle:getCharacter(r.seat)
            if holder == npc or (holder ~= nil and Guard.occupantGone(holder)) then Guard.clearSeat(r.vehicle, r.seat) end
        end)
    end
    seats.records[npc] = nil
    return true
end

function Guard.occupantGone(who)
    if who == nil then return true end
    if type(who.isDead) == "function" then
        local ok, dead = pcall(who.isDead, who)
        if not ok or dead == true then return true end
    end
    if type(who.getCurrentSquare) == "function" then
        local ok, square = pcall(who.getCurrentSquare, who)
        if not ok or square == nil then return true end
    end
    return false
end

-- releases the seat a body holds before the body leaves the world
function Guard.releaseSeat(body)
    if body == nil or not Guard.seatOn() then return false end
    local seats = ProjectALife.DrivingSeats
    local car = Guard.read(body, "getVehicle")
    if car == nil and seats ~= nil and type(seats.vehicle) == "function" then
        local ok, found = pcall(seats.vehicle, body)
        if ok then car = found end
    end
    if car == nil then return false end
    local seat = Guard.read(car, "getSeat", body)
    if type(seat) == "number" and seat >= 0 then Guard.clearSeat(car, seat) end
    if Guard.read(body, "getVehicle") ~= nil and type(body.setVehicle) == "function" then pcall(body.setVehicle, body, nil) end
    if seats ~= nil and type(seats.forget) == "function" then pcall(seats.forget, body, car) end
    return true
end

function Guard.qaLine()
    local m = Guard.metrics
    return "[ALIFE-QA] CarGuard: stuck=" .. tostring(Guard.stuckOn()) .. " idle=" .. tostring(Guard.idleOn()) .. " watched=" .. m.watched
        .. " healed=" .. m.healed .. " healFailed=" .. m.healFailed .. " idleLeaves=" .. m.idleLeaves .. " seatsCleared=" .. m.seatsCleared
        .. " dropped=" .. m.droppedSessions .. " recordsDropped=" .. m.recordsDropped .. " last=" .. tostring(Guard.last)
end

return Guard
