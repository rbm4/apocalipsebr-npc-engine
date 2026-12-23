ProjectALife = ProjectALife or {}

local W = { states = setmetatable({}, { __mode = "k" }),
    settings = { outMs = 1000, fireMs = 1000 * 16 / 30 / 2, inMs = 1000, fireSpeed = 2, fireGapMs = 30,
        aimDegrees = 60, targetMs = 2500, turnDegreesPerSecond = 150 },
    kinds = { longarm = true, sidearm = true } }
ProjectALife.CarWindowPose = W

local function call(object, name, ...)
    if not object or type(object[name]) ~= "function" then return nil end
    local ok, value = pcall(object[name], object, ...)
    if ok then return value end
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function W.point(target)
    if not target then return nil end
    local x, y, z
    if type(target) == "table" then x, y, z = target.x, target.y, target.z end
    x, y, z = x or call(target, "getX"), y or call(target, "getY"), z or call(target, "getZ") or 0
    if finite(x) and finite(y) and finite(z) then return x, y, z end
end

function W.bearingYaw(side, heading, sx, sy, tx, ty)
    if (side ~= "left" and side ~= "right") or not finite(heading) or not finite(sx) or not finite(sy)
            or not finite(tx) or not finite(ty) or (tx - sx)^2 + (ty - sy)^2 < 0.0001 then return nil end
    local delta = math.atan2(ty - sy, tx - sx) - heading - (side == "left" and math.pi / 2 or -math.pi / 2)
    while delta > math.pi do delta = delta - 2 * math.pi end
    while delta < -math.pi do delta = delta + 2 * math.pi end
    return delta * 180 / math.pi * (side == "left" and -1 or 1)
end

function W.yaw(shell, target)
    local car, seat = W.occupant(shell)
    local side = W.seat(car, seat)
    local tx, ty = W.point(target)
    if not side or not tx or not Vector3f then return nil end
    W.forward = W.forward or Vector3f.new()
    local forward = car:getForwardVector(W.forward)
    local fx, fy = forward:x(), forward:z()
    if not finite(fx) or not finite(fy) or fx * fx + fy * fy < 0.0001 then return nil end
    return W.bearingYaw(side, math.atan2(fy, fx), shell:getX(), shell:getY(), tx, ty)
end

function W.inArc(shell, target)
    local yaw = W.yaw(shell, target)
    return yaw ~= nil and math.abs(yaw) <= W.settings.aimDegrees + 0.001
end

function W.shotPoint(shell, target)
    local x, y, z = W.point(target)
    local yaw = x and W.yaw(shell, target)
    if not yaw then return nil end
    if math.abs(yaw) <= W.settings.aimDegrees then return { x = x, y = y, z = z } end
    local state = W.states[shell]
    if not state or not W.same(shell, state) then return nil end
    local sx, sy = shell:getX(), shell:getY()
    local bearing = math.atan2(y - sy, x - sx)
    local clamped = math.max(-W.settings.aimDegrees, math.min(W.settings.aimDegrees, yaw))
    bearing = bearing + (clamped - yaw) * math.pi / 180 * (state.side == "left" and -1 or 1)
    local distance = math.sqrt((x - sx)^2 + (y - sy)^2)
    return { x = sx + math.cos(bearing) * distance, y = sy + math.sin(bearing) * distance, z = z }
end

function W.updateYaw(shell, state, now)
    local yaw = 0
    if state.target and now <= state.targetUntil then yaw = W.yaw(shell, state.target) or 0
    else state.target, state.targetUntil = nil, nil end
    yaw = math.max(-W.settings.aimDegrees, math.min(W.settings.aimDegrees, yaw))
    -- Turn toward the wanted direction at a limited rate. A new, lost or switched target then sweeps
    -- the gun across instead of snapping it, which read as the aim flickering.
    local rate, last, at = W.settings.turnDegreesPerSecond, state.yaw, state.yawAt
    if finite(rate) and last ~= nil and at ~= nil and now >= at then
        local step = rate * (now - at) / 1000
        if yaw > last + step then yaw = last + step elseif yaw < last - step then yaw = last - step end
    end
    state.yawAt = now
    if state.yaw == nil or math.abs(state.yaw - yaw) >= 0.01 then
        state.yaw = yaw
        shell:setVariable("ALifeDrivingWindowAimYaw", yaw)
    end
    return yaw
end

function W.target(shell, target)
    local state = W.states[shell]
    if not state or not W.same(shell, state) then return false end
    local x, y, z = W.point(target)
    if not x then return false end
    local now = W.now()
    state.target, state.targetUntil = { x = x, y = y, z = z }, now + W.settings.targetMs
    W.updateYaw(shell, state, now)
    return true
end

function W.clearTarget(shell)
    local state = W.states[shell]
    if not state or not W.same(shell, state) then return end
    state.target, state.targetUntil = nil, nil
    W.updateYaw(shell, state, W.now())
end

local function lateral(position)
    local offset = call(position, "getOffset")
    local x = call(offset, "x")
    if type(x) ~= "number" and type(offset) == "table" then x = tonumber(offset.x) end
    if type(x) ~= "number" or x ~= x or math.abs(x) < 0.02 or math.abs(x) == math.huge then return nil end
    return x > 0 and "left" or "right"
end

local function named(object)
    local id = call(object, "getId")
    if type(id) ~= "string" then return nil end
    id = string.lower(id)
    if string.find(id, "left", 1, true) then return "left" end
    if string.find(id, "right", 1, true) then return "right" end
end

function W.seat(car, seat)
    if type(seat) ~= "number" or seat < 1 or seat ~= math.floor(seat) then return nil end
    local passenger = call(call(car, "getScript"), "getPassenger", seat)
    local inside = call(car, "getPassengerPosition", seat, "inside") or call(passenger, "getPositionById", "inside")
        or call(passenger, "getPosition", "inside")
    local outside = call(car, "getPassengerPosition", seat, "outside") or call(passenger, "getPositionById", "outside")
        or call(passenger, "getPosition", "outside")
    return lateral(inside) or lateral(outside) or named(call(car, "getPassengerDoor", seat)) or named(passenger)
end

function W.occupant(shell)
    local seats = ProjectALife.DrivingSeats
    local car = seats and type(seats.vehicle) == "function" and seats.vehicle(shell) or call(shell, "getVehicle")
    if not car then return nil end
    local seat = call(car, "getSeat", shell)
    if type(seat) ~= "number" or seat < 0 then
        local record = seats and type(seats.record) == "function" and seats.record(shell)
        if record and record.vehicle == car then seat = record.seat end
    end
    return car, seat
end

function W.allowed(shell)
    local car, seat = W.occupant(shell)
    return not car or type(seat) == "number" and seat >= 1
end

function W.now()
    return type(getTimestampMs) == "function" and getTimestampMs() or 0
end

function W.identity(shell, state)
    if not shell then return false end
    local data = shell:getModData()
    return data.ProjectALifeUID == state.uid and data.ProjectALifeGeneration == state.generation
end

function W.same(shell, state)
    if not W.identity(shell, state) or shell:isDead() then return false end
    local car, seat = W.occupant(shell)
    if car ~= state.car or seat ~= state.seat then return false end
    if type(getVehicleById) == "function" and getVehicleById(car:getId()) ~= car then return false end
    local fleet = ProjectALife.DrivingFleet
    return not state.identity or not fleet or fleet.vehicleIdentity(car) == state.identity
end

function W.phase(shell, state, phase, now)
    state.phase = phase
    state.untilMs = phase == "out" and now + W.settings.outMs
        or phase == "fire" and now + W.settings.fireMs or phase == "in" and now + W.settings.inMs or nil
    shell:setVariable("ALifeDrivingWindowSide", state.side)
    shell:setVariable("ALifeDrivingWindowPhase", phase)
    shell:setVariable("ALifeDrivingShot", false)
end

function W.clear(shell)
    local state = W.states[shell]
    W.states[shell] = nil
    if state and W.identity(shell, state) and type(shell.setVariable) == "function" then
        shell:setVariable("ALifeDrivingWindowPhase", "")
        shell:setVariable("ALifeDrivingWindowSide", "")
        shell:setVariable("ALifeDrivingWindowAimYaw", 0)
        shell:setVariable("ALifeDrivingShot", false)
    end
    return state
end

function W.aim(shell, item, kind)
    local car, seat = W.occupant(shell)
    local side = W.kinds[kind] and W.seat(car, seat)
    if not side then
        if W.states[shell] then W.clear(shell) end
        return false
    end
    local now, state = W.now(), W.states[shell]
    if not state or not W.same(shell, state) or state.kind ~= kind or state.side ~= side then
        W.clear(shell)
        local data, fleet = shell:getModData(), ProjectALife.DrivingFleet
        state = { uid = data.ProjectALifeUID, generation = data.ProjectALifeGeneration,
            car = car, seat = seat, side = side, kind = kind,
            identity = fleet and fleet.vehicleIdentity(car) }
        W.states[shell] = state
        W.phase(shell, state, "out", now)
    elseif state.phase == "in" then state.wantAim = true end
    state.wantRelax = nil
    W.updateYaw(shell, state, now)
    return true
end

function W.shot(shell)
    local state = W.states[shell]
    if not state or not W.same(shell, state) or state.phase == "in" and not state.wantAim then return false end
    if state.phase == "aim" then
        state.pendingShot, state.pendingAt = nil, nil
        W.phase(shell, state, "fire", W.now())
    else state.pendingShot = true end
    return true
end

function W.ready(shell)
    local state = W.states[shell]
    return not state or W.same(shell, state) and (state.phase == "aim" or state.phase == "fire")
end

function W.relax(shell)
    local state = W.states[shell]
    if not state or not W.same(shell, state) then return false end
    state.pendingShot, state.pendingAt, state.wantAim = nil, nil, nil
    if state.phase == "aim" then W.phase(shell, state, "in", W.now())
    elseif state.phase ~= "in" then state.wantRelax = true end
    return true
end

function W.finish(shell, state)
    W.clear(shell)
    local hands = ProjectALife.DrivingHands
    if hands and type(hands.finishWindow) == "function" then hands.finishWindow(shell, state) end
end

function W.tick()
    local now = W.now()
    local shells = {}
    for shell in pairs(W.states) do shells[#shells + 1] = shell end
    for _, shell in ipairs(shells) do
        local state = W.states[shell]
        if not W.same(shell, state) then W.finish(shell, state)
        else
            W.updateYaw(shell, state, now)
            if state.untilMs and now >= state.untilMs then
                if state.phase == "in" then
                    if state.wantAim then state.wantAim = nil W.phase(shell, state, "out", now)
                    else W.finish(shell, state) end
                elseif state.wantRelax then
                    state.wantRelax = nil
                    W.phase(shell, state, "in", now)
                elseif state.phase == "out" and state.pendingShot then
                    state.pendingShot = nil
                    W.phase(shell, state, "fire", now)
                else
                    W.phase(shell, state, "aim", now)
                    if state.pendingShot then state.pendingShot, state.pendingAt = nil, now + W.settings.fireGapMs end
                end
            elseif state.phase == "aim" and state.pendingAt and now >= state.pendingAt then
                state.pendingAt = nil
                W.phase(shell, state, "fire", now)
            end
        end
    end
end

function W.reset()
    for shell, state in pairs(W.states) do W.finish(shell, state) end
end

if type(Events) == "table" then
    if Events.OnTick then Events.OnTick.Add(W.tick) end
    if Events.OnDisconnect then Events.OnDisconnect.Add(W.reset) end
end
return W
