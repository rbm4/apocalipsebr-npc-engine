require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Orbit = {
    settings = {
        altitude = {
            legacyCapM = 18,
            orbitM = 29,
            closeM = 25,
            passM = 27,
            dropApproachM = 26,
            dropHoverM = 16,
            endingCruiseM = 24,
            endingApproachM = 38,
            endingApproachAbove = 38,
        },
        altitudePolish = { orbitM = 36, closeM = 31, passM = 34, dropApproachM = 33 },
        radius = 26,
        radiusMin = 10,
        radiusMax = 90,
        heightM = 36,
        heightMin = 4,
        heightMax = 120,
        heightWatchM = 36,
        heightWatchMaxM = 60,
        heightCloseBaseM = 26,
        heightCloseM = 14,
        heightRateMs = 1.4,
        climbAccelMs2 = 0.35,
        dropAccelMs2 = 1.5,
        heightHopM = 10,
        heightScreenM = 18,
        heightScreenLowShare = 0.75,
        heightScreenDropMs = 3,
        heightScreenDropAccelMs2 = 1.2,
        heightWanderMinS = 15,
        heightWanderMaxS = 40,
        speedMs = 11,
        arriveFrom = 120,
        arriveSpeedMs = 16,
        leaveTo = 190,
        exitFade = { start = 22, endTiles = 62, seconds = 2.5, speedMul = 1.15, climbM = 24, climbRateMs = 8, climbAccelMs2 = 5, hardExtra = 40, minStart = 6 },
        durationS = 180,
        extraS = 240,
        centreLagS = 2.5,
        centreLagEscortS = 0.4,
        centreMaxMs = 60,
        jumpTiles = 60,
        teleportTiles = 80,
        leashTiles = 70,
        trackS = 0.8,
        headingRate = 0.8,
        headMinMs = 1.2,
        escortLateral = 22,
        escortBack = 6,
        escortChaseKmh = 75,
        escortAccelMs2 = 7,
        escortGain = 1,
        escortCarMs = 0.1,
        escortFootMs = 1.6666666666667,
        escortStopMs = 1,
        escortEnterS = 3,
        escortExitS = 3,
        escortFarTiles = 15,
        speedCapMs = 60,
        sideHoldS = 8,
        sideMargin = 2,
        carryRadial = 1,
        carryRadialMax = 4,
        lockTiles = 0.06,
        lockSpeedMs = 0.15,
        lockRadialMs = 0.1,
        carryMaxS = 14,
        radialGain = 3,
        accelMs2 = 3,
        brakeMs2 = 4,
        radialRateMs = 2,
        turnRate = 1.1,
        bankRate = 0.5,
        bankGain = 1.0,
        tiltMax = 0.35,
        passSpeedMs = 7,
        passOffset = 22,
        passBeyond = 160,
        dropHeightM = 14,
        dropStandoff = 16,
        dropApproachM = 70,
        dropHoverMaxS = 45,
        dropBrakeMs2 = 3,
        dropRateMs = 5,
        limpSinkMs = 2,
        limpSinkAccelMs2 = 2.5,
        limpSinkMaxMs = 12,
        limpMaxS = 10,
        limpSlowMs2 = 0.5,
        limpFloorM = 6,
        crashFallMs2 = 9.8,
        crashFallStartMs = 2,
        crashFallMax = 45,
        crashSpinStart = 0.65,
        crashSpinMs2 = 1.2,
        crashSpinMax = 4.8,
        crashControlS = 1.25,
        crashSinkM = 1.5,
        crashDrag = 0.9,
        crashSlow = 1.2,
        crashTilt = 1.1,
        crashTiltRate = 0.35,
        crashPitch = 0.8,
        crashPitchRate = 0.45,
        limpPitch = 0.25,
        limpTilt = 0.4,
        limpAttitudeRate = 0.5,
        fall = { minS = 4, maxS = 6, baseS = 3.4, perM = 0.045, cubic = 0.2, spinFrom = 0.7, spinTo = 3.6, spinRamp = 0.6,
            pitchTo = 0.7, pitchS = 2.2, tiltTo = 0.55, tiltS = 2.5, wobble = 0.05, driftMinMs = 2, driftMaxMs = 16, drag = 0.7, keepAheadS = 1 },
    },
    phases = { "arriving", "orbiting", "leaving", "done" },
    passPhases = { "arriving", "passing", "leaving", "done" },
    dropPhases = { "arriving", "hovering", "leaving", "done" },
    flights = {},
    metrics = {},
}
ProjectALife.HeliOrbit = Orbit

function Orbit.reset()
    Orbit.flights = {}
    Orbit.metrics = { started = 0, finished = 0, laps = 0, recentres = 0 }
end

Orbit.reset()

function Orbit.finite(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function Orbit.number(value, fallback, low, high)
    value = tonumber(value)
    if not Orbit.finite(value) then return fallback end
    if low ~= nil and value < low then return low end
    if high ~= nil and value > high then return high end
    return value
end

function Orbit.wrap(angle)
    while angle > math.pi do angle = angle - math.pi * 2 end
    while angle < -math.pi do angle = angle + math.pi * 2 end
    return angle
end

function Orbit.dist(ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    return math.sqrt(dx * dx + dy * dy)
end

function Orbit.approach(value, target, step)
    if value < target then
        value = value + step
        if value > target then value = target end
    elseif value > target then
        value = value - step
        if value < target then value = target end
    end
    return value
end

function Orbit.seedOf(text)
    local hash = 17
    local key = tostring(text)
    for index = 1, #key do
        hash = (hash * 131 + string.byte(key, index) + 1) % 1000003
        hash = (hash * hash + 7) % 1000003
    end
    return hash / 1000003
end

function Orbit.sandboxNumber(name, fallback, low, high)
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = type(vars) == "table" and tonumber(vars[name]) or nil
    return Orbit.number(value, fallback, low, high)
end

function Orbit.sandboxFlag(name, fallback)
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = fallback
    if type(vars) == "table" and vars[name] ~= nil then value = vars[name] end
    return value ~= false
end

Orbit.geoOld = { arriveFrom = 70, leaveTo = 140, passBeyond = 110, vanishTiles = 80 }

function Orbit.geo(name)
    local lab = ProjectALife.Experiments
    if lab ~= nil and lab.enabled("heli151_geometry") == true and Orbit.geoOld[name] ~= nil then return Orbit.geoOld[name] end
    return Orbit.settings[name]
end

function Orbit.altitudeOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("helifix3_altitude") == true
end

function Orbit.altitudeFor(name)
    if not Orbit.altitudeOn() then return nil end
    local polish = Orbit.settings.altitudePolish
    local lab = ProjectALife.Experiments
    if polish ~= nil and polish[name] ~= nil and lab ~= nil and lab.enabled("helipolish_altitude") == true then return polish[name] end
    return Orbit.settings.altitude[name]
end

function Orbit.altitudeKey(mode, kind)
    if kind == "passby" then return "passM" end
    if kind == "drop" then return "dropApproachM" end
    if mode == "close" then return "closeM" end
    return "orbitM"
end

function Orbit.screenCap(mode, kind)
    local s = Orbit.settings
    local cap = Orbit.sandboxNumber("Helicopter_ScreenHeightM", s.heightScreenM, 0, 60)
    if cap <= 0 then return nil end
    if cap == s.altitude.legacyCapM then
        local lifted = Orbit.altitudeFor(Orbit.altitudeKey(mode, kind))
        if lifted ~= nil then cap = lifted end
    end
    return math.max(s.heightMin, cap)
end

function Orbit.heightBand(mode, kind)
    local s = Orbit.settings
    local low = Orbit.sandboxNumber("Helicopter_HeightMinM", s.heightWatchM, s.heightMin, s.heightMax)
    local high = Orbit.sandboxNumber("Helicopter_HeightMaxM", math.max(low, s.heightWatchMaxM), s.heightMin, s.heightMax)
    if high < low then high = low end
    if mode == "close" then
        local share = s.heightCloseM / s.heightCloseBaseM
        low, high = math.max(s.heightMin, low * share), math.max(s.heightMin, high * share)
    end
    local cap = Orbit.screenCap(mode, kind)
    if cap ~= nil and high > cap then
        high = cap
        low = math.min(low, math.max(s.heightMin, cap * s.heightScreenLowShare))
    end
    return low, high
end

function Orbit.pickHeight(flight)
    local picks = (flight.heightPicks or 0) + 1
    flight.heightPicks = picks
    local low, high = Orbit.heightBand(flight.mode, flight.kind)
    return low + (high - low) * Orbit.seedOf(flight.id .. ":height:" .. picks)
end

function Orbit.holdFor(flight)
    local s = Orbit.settings
    return s.heightWanderMinS + (s.heightWanderMaxS - s.heightWanderMinS)
        * Orbit.seedOf(flight.id .. ":hold:" .. tostring(flight.heightPicks or 0))
end

function Orbit.hop(flight, wanted)
    local s = Orbit.settings
    local have = Orbit.number(flight.heightM, wanted, s.heightMin, s.heightMax)
    if wanted > have + s.heightHopM then return have + s.heightHopM end
    if wanted < have - s.heightHopM then return have - s.heightHopM end
    return wanted
end

function Orbit.wander(flight, dt)
    if flight.heightFixed or flight.kind == "passby" or flight.kind == "drop" or flight.phase == "leaving" then return end
    flight.heightHoldS = (flight.heightHoldS or 0) - dt
    if flight.heightHoldS > 0 then return end
    flight.heightWanted = Orbit.hop(flight, Orbit.pickHeight(flight))
    flight.heightHoldS = Orbit.holdFor(flight)
end

function Orbit.start(spec)
    if type(spec) ~= "table" or spec.id == nil then return nil, "bad_spec" end
    local cx, cy = tonumber(spec.centreX), tonumber(spec.centreY)
    if not Orbit.finite(cx) or not Orbit.finite(cy) then return nil, "bad_centre" end
    local s = Orbit.settings
    local id = tostring(spec.id)
    local flight = {
        id = id,
        phase = "arriving",
        centreX = cx,
        centreY = cy,
        radius = Orbit.number(spec.radius, s.radius, s.radiusMin, s.radiusMax),
        heightM = Orbit.number(spec.heightM, s.heightM, s.heightMin, s.heightMax),
        speedMs = Orbit.number(spec.speedMs, s.speedMs, 1, 60),
        durationS = Orbit.number(spec.durationS, s.durationS, 5, 3600),
        targetKey = spec.targetKey,
        mode = spec.mode == "close" and "close" or "watch",
        armed = false,
        clockwise = spec.clockwise,
        elapsedS = 0,
        orbitS = 0,
        laps = 0,
        angle = Orbit.number(spec.angle, 0),
        model = spec.model,
        vehicleId = spec.vehicleId,
        hold = spec.hold == true or nil,
        speed = Orbit.number(spec.startSpeed, 0, 0, 60),
        yawRate = 0,
        tilt = 0,
    }
    if spec.kind == "drop" or spec.kind == "passby" then flight.kind = spec.kind end
    flight.heightFixed = spec.heightM ~= nil and Orbit.finite(tonumber(spec.heightM)) or nil
    if flight.heightFixed then flight.heightSpec = flight.heightM end
    if not flight.heightFixed then
        flight.heightM = Orbit.pickHeight(flight)
        flight.heightWanted = flight.heightM
        flight.heightHoldS = Orbit.holdFor(flight)
    end
    if flight.clockwise == nil then flight.clockwise = Orbit.seedOf(id .. ":turn") < 0.5 end
    flight.clockwise = flight.clockwise ~= false
    local bearing = Orbit.number(spec.fromBearing, Orbit.seedOf(id .. ":from") * math.pi * 2 - math.pi)
    local from = Orbit.number(spec.arriveFrom, Orbit.geo("arriveFrom"), 10, 200)
    flight.x = cx + math.cos(bearing) * from
    flight.y = cy + math.sin(bearing) * from
    flight.heading = Orbit.wrap(bearing + math.pi)
    flight.angle = Orbit.wrap(bearing)
    if spec.kind == "drop" then
        flight.kind = "drop"
        flight.dropHeightM = Orbit.number(spec.dropHeightM, Orbit.altitudeFor("dropHoverM") or s.dropHeightM, s.heightMin, s.heightMax)
        flight.standoff = Orbit.number(spec.dropStandoff, s.dropStandoff, 0, 80)
        flight.hoverX = cx + math.cos(bearing) * flight.standoff
        flight.hoverY = cy + math.sin(bearing) * flight.standoff
        if ProjectALife.HeliSafe ~= nil then ProjectALife.HeliSafe.pickHover(flight, cx, cy, bearing, spec.dropHeightM == nil) end
        flight.speedMs = Orbit.number(spec.speedMs, s.arriveSpeedMs, 1, 60)
        flight.hoverS = 0
        flight.heading = Orbit.wrap(math.atan2(flight.hoverY - flight.y, flight.hoverX - flight.x))
    end
    if spec.kind == "passby" then
        flight.kind = "passby"
        flight.speedMs = Orbit.number(spec.speedMs, s.passSpeedMs, 1, 60)
        local offset = Orbit.number(spec.offset, s.passOffset, 0, 200)
        local course = Orbit.wrap(bearing + math.pi)
        local side = math.pi * 0.5
        flight.entryX = cx + math.cos(bearing) * from + math.cos(bearing + side) * offset
        flight.entryY = cy + math.sin(bearing) * from + math.sin(bearing + side) * offset
        flight.exitX = flight.entryX + math.cos(course) * (from + Orbit.geo("passBeyond"))
        flight.exitY = flight.entryY + math.sin(course) * (from + Orbit.geo("passBeyond"))
        flight.x, flight.y = flight.entryX, flight.entryY
        flight.heading = course
    end
    Orbit.flights[flight.id] = flight
    Orbit.metrics.started = Orbit.metrics.started + 1
    return flight
end

function Orbit.exitOn()
    local lab = ProjectALife.Experiments
    if lab ~= nil and lab.enabled("heli151_timing") == true then return false end
    return lab ~= nil and lab.enabled("heli_exit_fade") == true
end

function Orbit.exitStep(flight, dt, receding)
    if not Orbit.exitOn() or receding ~= true or flight.away == nil then return nil end
    local cfg = Orbit.settings.exitFade
    if flight.exiting ~= true then
        local speed = Orbit.number(flight.speed, 0, 0, 80)
        local start = cfg.endTiles - speed * cfg.speedMul * cfg.seconds
        if start < cfg.minStart then start = cfg.minStart end
        if start > cfg.start then start = cfg.start end
        if flight.away < start then return nil end
        flight.exiting, flight.exitS, flight.exitFrom = true, 0, flight.away
        flight.exitHeightM = math.min(Orbit.settings.heightMax, Orbit.number(flight.heightM, 0, 0, Orbit.settings.heightMax) + cfg.climbM)
        flight.fadeRate = 1 / cfg.seconds
    end
    flight.exitS = flight.exitS + Orbit.number(dt, 0, 0, 1)
    local share = 1 - flight.exitS / cfg.seconds
    local span = cfg.endTiles - flight.exitFrom
    if span > 0 then
        local byDist = 1 - (flight.away - flight.exitFrom) / span
        if byDist < share then share = byDist end
    end
    if share < 0 then share = 0 end
    if share > 1 then share = 1 end
    if flight.exitFade ~= nil and share > flight.exitFade then share = flight.exitFade end
    flight.exitFade = share
    return share
end

function Orbit.heightTarget(flight)
    local s = Orbit.settings
    if flight.exiting == true and flight.exitHeightM ~= nil then return flight.exitHeightM end
    local wanted = s.heightWatchM
    if flight.heightFixed then wanted = flight.heightSpec end
    if flight.kind == "drop" and flight.dropLow then return Orbit.number(flight.dropHeightM, s.dropHeightM, s.heightMin, s.heightMax) end
    if flight.mode == "close" then wanted = s.heightCloseM end
    local target = Orbit.number(flight.heightWanted, wanted, s.heightMin, s.heightMax)
    if not flight.heightFixed and flight.kind ~= "drop" and (flight.damage or 0) < 2 then
        local low, high = Orbit.heightBand(flight.mode, flight.kind)
        if target < low then target = low end
        if target > high and Orbit.screenCap(flight.mode, flight.kind) ~= nil then target = high end
    end
    return target
end

function Orbit.setMode(flight, mode)
    if type(flight) ~= "table" then return nil end
    local wanted = mode == "close" and "close" or "watch"
    if wanted ~= flight.mode and not flight.heightFixed and flight.id ~= nil then
        flight.mode = wanted
        flight.heightWanted = Orbit.pickHeight(flight)
        flight.heightHoldS = Orbit.holdFor(flight)
    end
    flight.mode = wanted
    return flight.mode
end

function Orbit.easeHeight(flight, dt)
    local s = Orbit.settings
    local wanted = Orbit.heightTarget(flight)
    local have = Orbit.number(flight.heightM, wanted, s.heightMin, s.heightMax)
    dt = Orbit.number(dt, 0, 0, 1)
    if dt <= 0 then return have end
    local drop = flight.kind == "drop"
    local top = drop and s.dropRateMs or s.heightRateMs
    local accel = drop and s.dropAccelMs2 or s.climbAccelMs2
    if flight.exiting == true then top, accel = s.exitFade.climbRateMs, s.exitFade.climbAccelMs2 end
    local delta = wanted - have
    if delta < 0 and not drop and flight.exiting ~= true and not flight.heightFixed and Orbit.screenCap(flight.mode, flight.kind) ~= nil then
        top, accel = math.max(top, s.heightScreenDropMs), math.max(accel, s.heightScreenDropAccelMs2)
    end
    local dir = delta >= 0 and 1 or -1
    local dist = math.abs(delta)
    local v = Orbit.number(flight.climb, 0, -top, top) * dir
    local faster = math.min(top, v + accel * dt)
    local stop = faster > 0 and faster * faster / (2 * accel) or 0
    if stop <= dist - faster * dt then
        v = faster
    else
        v = math.max(0, v - accel * dt)
        if v <= 0 then v = math.min(faster, math.sqrt(2 * accel * dist)) end
    end
    if (dist <= 0.02 and v <= accel * dt * 1.5) or v * dt >= dist then
        flight.heightM, flight.climb = wanted, 0
        return wanted
    end
    flight.heightM, flight.climb = have + v * dt * dir, v * dir
    return flight.heightM
end

function Orbit.mayFire(flight)
    return false, "not_armed_yet"
end

function Orbit.ringPoint(flight, angle, radius)
    local r = radius or flight.radius
    return flight.centreX + math.cos(angle) * r, flight.centreY + math.sin(angle) * r
end

function Orbit.damp(current, target, velocity, smoothS, maxMs, dt)
    local omega = 2 / math.max(0.0001, smoothS)
    local x = omega * dt
    local keep = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
    local reach = maxMs * smoothS
    local change = current - target
    if change > reach then change = reach elseif change < -reach then change = -reach end
    local goal = current - change
    local temp = (velocity + omega * change) * dt
    local nextVelocity = (velocity - omega * temp) * keep
    local out = goal + (change + temp) * keep
    if (target - current > 0) == (out > target) then
        out, nextVelocity = target, 0
    end
    return out, nextVelocity
end

function Orbit.recentre(flight, x, y, dt)
    if not Orbit.finite(x) or not Orbit.finite(y) then return false end
    dt = Orbit.number(dt, 0, 0, 1)
    if dt <= 0 then return false end
    local s = Orbit.settings
    local lag = flight.escort == true and s.centreLagEscortS or s.centreLagS
    flight.centreX, flight.cvx = Orbit.damp(flight.centreX, x, flight.cvx or 0, lag, s.centreMaxMs, dt)
    flight.centreY, flight.cvy = Orbit.damp(flight.centreY, y, flight.cvy or 0, lag, s.centreMaxMs, dt)
    Orbit.metrics.recentres = Orbit.metrics.recentres + 1
    return true
end

function Orbit.capSpeed(vx, vy, cap)
    local speed = math.sqrt(vx * vx + vy * vy)
    if speed > cap and speed > 0.0001 then
        local share = cap / speed
        return vx * share, vy * share
    end
    return vx, vy
end

function Orbit.noteVelocity(flight, vx, vy, dt)
    if dt > 0 and flight.vx ~= nil and flight.vy ~= nil then
        flight.ax, flight.ay = (vx - flight.vx) / dt, (vy - flight.vy) / dt
    else
        flight.ax, flight.ay = 0, 0
    end
    flight.vx, flight.vy = vx, vy
end

function Orbit.steer(flight, wantedX, wantedY, dt, accel, speedRate)
    local vx, vy = flight.vx or 0, flight.vy or 0
    local before = math.sqrt(vx * vx + vy * vy)
    local dx, dy = wantedX - vx, wantedY - vy
    local len = math.sqrt(dx * dx + dy * dy)
    local most = accel * dt
    if len > most and len > 0.0001 then dx, dy = dx / len * most, dy / len * most end
    vx, vy = Orbit.capSpeed(vx + dx, vy + dy, Orbit.settings.speedCapMs)
    if speedRate ~= nil then
        local after = math.sqrt(vx * vx + vy * vy)
        local limit = before + speedRate * dt
        if after > limit and after > 0.0001 then
            vx, vy = vx / after * limit, vy / after * limit
        elseif after < before - speedRate * dt and after > 0.0001 then
            local floor = before - speedRate * dt
            vx, vy = vx / after * floor, vy / after * floor
        end
    end
    Orbit.noteVelocity(flight, vx, vy, dt)
    flight.x = flight.x + vx * dt
    flight.y = flight.y + vy * dt
    flight.speed = math.sqrt(vx * vx + vy * vy)
    flight.steered = true
end

function Orbit.turn(flight, wanted, dt)
    local s = Orbit.settings
    if dt <= 0 then return end
    local delta = Orbit.wrap(wanted - flight.heading)
    local most = s.turnRate * dt
    if delta > most then delta = most end
    if delta < -most then delta = -most end
    flight.heading = Orbit.wrap(flight.heading + delta)
    flight.yawRate = delta / dt
    local bank = flight.yawRate * s.bankGain
    if bank > s.tiltMax then bank = s.tiltMax end
    if bank < -s.tiltMax then bank = -s.tiltMax end
    flight.tilt = Orbit.approach(Orbit.number(flight.tilt, 0), bank, s.bankRate * dt)
end

function Orbit.pickSide(flight, force)
    local s = Orbit.settings
    local mode = math.floor(Orbit.sandboxNumber("Helicopter_EscortSide", 1, 1, 3))
    local want = 1
    if mode == 2 then
        want = -1
    elseif mode == 3 then
        want = flight.escSide or 1
        local right, left = flight.openR, flight.openL
        if right ~= nil and left ~= nil then
            if force == true then
                if right ~= left then want = right > left and 1 or -1 end
            elseif (flight.sideHoldS or 0) >= s.sideHoldS then
                if want == 1 and left >= right + s.sideMargin then want = -1 end
                if want == -1 and right >= left + s.sideMargin then want = 1 end
            end
        end
    end
    if want ~= flight.escSide then
        flight.escSide = want
        flight.sideHoldS = 0
    end
    return want
end

function Orbit.endEscort(flight)
    flight.escort = nil
    flight.slotErr = nil
    flight.fastS, flight.slowS = 0, 0
    flight.carry = true
    local vx, vy = flight.vx or 0, flight.vy or 0
    if vx * vx + vy * vy > 0.25 then
        local rx, ry = flight.x - flight.centreX, flight.y - flight.centreY
        flight.clockwise = (-ry * vx + rx * vy) < 0
    end
end

function Orbit.beginEscort(flight)
    flight.escort = true
    flight.carry = nil
    flight.slowS = 0
    flight.sideHoldS = 0
    Orbit.pickSide(flight, true)
end

function Orbit.track(flight, tx, ty, world)
    local s = Orbit.settings
    local dt = Orbit.number(world.dt, 0, 0, 1)
    local seen = flight.tgt
    if seen == nil then
        seen = { x = tx, y = ty, vx = 0, vy = 0, speed = 0, motionSpeed = 0 }
        flight.tgt = seen
        flight.fastS, flight.slowS = 0, 0
    elseif dt > 0 then
        local rawX, rawY = Orbit.capSpeed((tx - seen.x) / dt, (ty - seen.y) / dt, s.speedCapMs * 2)
        seen.motionSpeed = math.sqrt(rawX * rawX + rawY * rawY)
        local share = 1 - math.exp(-dt / s.trackS)
        seen.vx = seen.vx + (rawX - seen.vx) * share
        seen.vy = seen.vy + (rawY - seen.vy) * share
    end
    seen.x, seen.y = tx, ty
    seen.speed = math.sqrt(seen.vx * seen.vx + seen.vy * seen.vy)
    seen.driving = world.targetDriving == true
    if seen.speed > s.headMinMs then
        local wanted = math.atan2(seen.vy, seen.vx)
        if flight.escHead == nil then
            flight.escHead = wanted
        else
            local delta = Orbit.wrap(wanted - flight.escHead)
            local most = s.headingRate * dt
            if delta > most then delta = most end
            if delta < -most then delta = -most end
            flight.escHead = Orbit.wrap(flight.escHead + delta)
        end
    end
    flight.sideHoldS = (flight.sideHoldS or 0) + dt
    flight.escLat = Orbit.sandboxNumber("Helicopter_EscortSideTiles", s.escortLateral, 6, 60)
    flight.escMargin = Orbit.sandboxNumber("Helicopter_EscortChaseKmh", s.escortChaseKmh, 60, 90) / 3.6
    local allowed = Orbit.sandboxFlag("Helicopter_Escort", true) and (flight.damage or 0) < 2
    if flight.escort ~= true then
        local fast = (seen.motionSpeed or 0) > (seen.driving and s.escortCarMs or s.escortFootMs)
        if allowed and fast then
            flight.fastS = (flight.fastS or 0) + dt
        else
            flight.fastS = math.max(0, (flight.fastS or 0) - dt)
        end
        if allowed and fast and flight.fastS >= (seen.driving and 0 or s.escortEnterS) then Orbit.beginEscort(flight) end
        return
    end
    Orbit.pickSide(flight, false)
    if seen.speed < s.escortStopMs then flight.slowS = (flight.slowS or 0) + dt else flight.slowS = 0 end
    if not allowed or flight.slowS >= s.escortExitS then Orbit.endEscort(flight) end
end

function Orbit.slotOf(flight)
    local s = Orbit.settings
    local seen = flight.tgt
    local head = flight.escHead or 0
    local fx, fy = math.cos(head), math.sin(head)
    local lateral = (flight.escSide or 1) * Orbit.number(flight.escLat, s.escortLateral, 4, 80)
    return seen.x - fx * s.escortBack - fy * lateral, seen.y - fy * s.escortBack + fx * lateral
end

function Orbit.escortStep(flight, dt)
    local s = Orbit.settings
    local seen = flight.tgt
    local sx, sy = Orbit.slotOf(flight)
    local ex, ey = sx - flight.x, sy - flight.y
    local gap = math.sqrt(ex * ex + ey * ey)
    local margin = Orbit.number(flight.escMargin, s.escortChaseKmh / 3.6, 1, 80)
    local closing = math.min(margin, s.escortGain * gap, math.sqrt(2 * s.escortAccelMs2 * 0.8 * gap))
    local ux, uy = 0, 0
    if gap > 0.0001 then ux, uy = ex / gap, ey / gap end
    local wantedX, wantedY = Orbit.capSpeed(seen.vx + ux * closing, seen.vy + uy * closing, math.min(s.speedCapMs, seen.speed + margin))
    Orbit.steer(flight, wantedX, wantedY, dt, s.escortAccelMs2)
    flight.slotX, flight.slotY, flight.slotErr = sx, sy, gap
    local wanted = flight.escHead or flight.heading
    if gap > s.escortFarTiles and flight.speed > 2 then wanted = math.atan2(flight.vy, flight.vx) end
    Orbit.turn(flight, wanted, dt)
end

function Orbit.carryStep(flight, dt)
    local s = Orbit.settings
    local rx, ry = flight.x - flight.centreX, flight.y - flight.centreY
    local d = math.sqrt(rx * rx + ry * ry)
    if d < 0.01 then rx, ry, d = 1, 0, 1 end
    local ux, uy = rx / d, ry / d
    local sign = flight.clockwise and -1 or 1
    local radial = (flight.radius - d) * s.carryRadial
    if radial > s.carryRadialMax then radial = s.carryRadialMax end
    if radial < -s.carryRadialMax then radial = -s.carryRadialMax end
    local wantedX = -uy * sign * flight.speedMs + ux * radial + (flight.cvx or 0)
    local wantedY = ux * sign * flight.speedMs + uy * radial + (flight.cvy or 0)
    Orbit.steer(flight, wantedX, wantedY, dt, s.escortAccelMs2, math.max(s.accelMs2, s.brakeMs2))
    flight.carryS = (flight.carryS or 0) + dt
    if flight.speed > 1 then
        Orbit.turn(flight, math.atan2(flight.vy, flight.vx), dt)
    else
        flight.yawRate = 0
    end
    local nx, ny = flight.x - flight.centreX, flight.y - flight.centreY
    local nd = math.sqrt(nx * nx + ny * ny)
    local radialSpeed = nd > 0.01 and (flight.vx * nx + flight.vy * ny) / nd - (flight.cvx or 0) * nx / nd - (flight.cvy or 0) * ny / nd or 0
    local settled = math.abs(nd - flight.radius) <= s.lockTiles and math.abs(flight.speed - flight.speedMs) <= s.lockSpeedMs
        and math.abs(radialSpeed) <= s.lockRadialMs
    if settled or flight.carryS >= s.carryMaxS then
        flight.carry = nil
        flight.carryS = nil
        flight.angle = math.atan2(ny, nx)
        flight.r = nd
    end
end

function Orbit.takeOver(flight)
    flight.phase = "orbiting"
    flight.carry = nil
    local speed = Orbit.number(flight.speed, 0, 0, 80)
    flight.vx, flight.vy = math.cos(flight.heading) * speed, math.sin(flight.heading) * speed
    flight.angle = math.atan2(flight.y - flight.centreY, flight.x - flight.centreX)
    flight.r = Orbit.dist(flight.x, flight.y, flight.centreX, flight.centreY)
end

function Orbit.easeSpeed(flight, wanted, dt)
    local s = Orbit.settings
    local have = Orbit.number(flight.speed, 0, 0, 80)
    local rate = wanted > have and s.accelMs2 or s.brakeMs2
    flight.speed = Orbit.approach(have, wanted, rate * dt)
    return flight.speed
end

function Orbit.fly(flight, x, y, wanted, dt)
    if flight.exiting == true then wanted = wanted * Orbit.settings.exitFade.speedMul end
    Orbit.easeSpeed(flight, wanted, dt)
    local span = Orbit.dist(flight.x, flight.y, x, y)
    local step = flight.speed * dt
    if span <= step or span <= 0.0001 then
        flight.x, flight.y = x, y
        return true
    end
    flight.x = flight.x + (x - flight.x) / span * step
    flight.y = flight.y + (y - flight.y) / span * step
    return false
end

function Orbit.settle(flight, fromX, fromY, dt)
    local s = Orbit.settings
    if dt <= 0 then return end
    local dx, dy = flight.x - fromX, flight.y - fromY
    if dx * dx + dy * dy > 0.00000001 then
        local delta = Orbit.wrap(math.atan2(dy, dx) - flight.heading)
        local most = s.turnRate * dt
        if delta > most then delta = most end
        if delta < -most then delta = -most end
        flight.heading = Orbit.wrap(flight.heading + delta)
        flight.yawRate = delta / dt
    else
        flight.yawRate = 0
    end
    local wanted = flight.yawRate * s.bankGain
    if wanted > s.tiltMax then wanted = s.tiltMax end
    if wanted < -s.tiltMax then wanted = -s.tiltMax end
    flight.tilt = Orbit.approach(Orbit.number(flight.tilt, 0), wanted, s.bankRate * dt)
end

function Orbit.leave(flight, why)
    if flight.phase == "done" or flight.phase == "leaving" then return flight.phase end
    flight.phase = "leaving"
    flight.leaveReason = why or "told"
    flight.exitX = flight.x + math.cos(flight.heading) * Orbit.geo("leaveTo")
    flight.exitY = flight.y + math.sin(flight.heading) * Orbit.geo("leaveTo")
    return flight.phase
end

function Orbit.stop(flight)
    flight.phase = "done"
    Orbit.flights[flight.id] = nil
    Orbit.metrics.finished = Orbit.metrics.finished + 1
    return "done"
end

function Orbit.watch(flight, world)
    if flight.kind == "passby" or flight.kind == "drop" or flight.phase == "leaving" then return end
    if world.targetDead == true then
        Orbit.leave(flight, "target_gone")
        return
    end
    if world.targetX == nil then
        if flight.escort == true then Orbit.endEscort(flight) end
        return
    end
    local tx, ty = tonumber(world.targetX), tonumber(world.targetY)
    if not Orbit.finite(tx) or not Orbit.finite(ty) then return end
    local s = Orbit.settings
    local seen = flight.tgt
    local jumped = false
    if seen ~= nil then
        jumped = Orbit.dist(seen.x, seen.y, tx, ty) > s.teleportTiles
    else
        jumped = Orbit.dist(flight.centreX, flight.centreY, tx, ty) > s.jumpTiles
    end
    if jumped then
        Orbit.leave(flight, "target_jumped")
        return
    end
    Orbit.track(flight, tx, ty, world)
    Orbit.recentre(flight, tx, ty, world.dt)
end

function Orbit.crash(flight, why)
    if type(flight) ~= "table" or flight.phase == "done" or flight.phase == "crashing" or flight.phase == "crashed" then return flight and flight.phase end
    if ProjectALife.HeliSafe ~= nil then ProjectALife.HeliSafe.noteCrash(flight, why) end
    flight.phase = "crashing"
    flight.crashWhy = why or "crash"
    flight.fallSpeed, flight.spin = Orbit.settings.crashFallStartMs, Orbit.settings.crashSpinStart
    flight.crashAgeS = 0
    flight.crashHeight = Orbit.number(flight.heightM, 0, 0, Orbit.settings.heightMax)
    flight.crashX, flight.crashY = flight.x, flight.y
    flight.crashHeading = flight.heading
    flight.crashSpeed = Orbit.number(flight.speed, 0, 0, 80)
    flight.crashFallS, flight.crashPitch0, flight.crashTilt0, flight.crashYaw0 = nil, nil, nil, nil
    if Orbit.smoothFall() then Orbit.fallStart(flight) end
    flight.hold, flight.rope, flight.dropLow = nil, nil, nil
    flight.damage = 3
    return flight.phase
end

function Orbit.smoothFall()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("heli_fall_smooth") == true
end

function Orbit.fallTime(height)
    local f = Orbit.settings.fall
    return Orbit.number(f.baseS + f.perM * (tonumber(height) or 0), f.minS, f.minS, f.maxS)
end

function Orbit.fallStart(flight)
    local f = Orbit.settings.fall
    if flight.crashHeight == nil then flight.crashHeight = Orbit.number(flight.heightM, 0, 0, Orbit.settings.heightMax) end
    if flight.crashFallS == nil then flight.crashFallS = Orbit.fallTime(flight.crashHeight) end
    if flight.crashPitch0 == nil then flight.crashPitch0 = Orbit.number(flight.pitch, 0, -1, 1) end
    if flight.crashTilt0 == nil then flight.crashTilt0 = Orbit.number(flight.tilt, 0, -1, 1) end
    if flight.crashYaw0 == nil then flight.crashYaw0 = Orbit.number(math.abs(Orbit.number(flight.yawRate, 0)), f.spinFrom, f.spinFrom, f.spinTo) end
end

function Orbit.ease(u)
    if u <= 0 then return 0 end
    if u >= 1 then return 1 end
    return u * u * (3 - 2 * u)
end

function Orbit.fallShare(u)
    local c = Orbit.settings.fall.cubic
    if u <= 0 then return 0 end
    if u >= 1 then return 1 end
    return (1 - c) * u * u + c * u * u * u
end

function Orbit.crashPose(flight)
    local f = Orbit.settings.fall
    Orbit.fallStart(flight)
    local total = flight.crashFallS
    local age = math.min(Orbit.number(flight.crashAgeS, 0, 0), total)
    local height = flight.crashHeight
    local u = age / total
    flight.heightM = math.max(0, height * (1 - Orbit.fallShare(u)))
    flight.fallSpeed = height * ((2 - 2 * f.cubic) * u + 3 * f.cubic * u * u) / total
    local v0 = Orbit.number(flight.crashSpeed, 0, f.driftMinMs, f.driftMaxMs)
    local heading = flight.crashHeading or flight.heading or 0
    local travel = v0 * (1 - math.exp(-f.drag * age)) / f.drag
    flight.speed = v0 * math.exp(-f.drag * age)
    flight.x = (flight.crashX or flight.x) + math.cos(heading) * travel
    flight.y = (flight.crashY or flight.y) + math.sin(heading) * travel
    local ramp = math.max(0.01, f.spinRamp * total)
    local w0 = flight.crashYaw0
    local r = math.min(age, ramp)
    local turn = w0 * age + (f.spinTo - w0) * (r * r * r / (3 * ramp * ramp) + math.max(0, age - ramp))
    flight.spin = w0 + (f.spinTo - w0) * (r / ramp) * (r / ramp)
    flight.yawRate = flight.clockwise and -flight.spin or flight.spin
    flight.heading = Orbit.wrap(heading + (flight.clockwise and -turn or turn))
    local tiltIn = Orbit.ease(age / f.tiltS)
    flight.pitch = flight.crashPitch0 + (f.pitchTo - flight.crashPitch0) * Orbit.ease(age / f.pitchS)
    flight.tilt = flight.crashTilt0 + (f.tiltTo - flight.crashTilt0) * tiltIn + f.wobble * math.sin(age * 5) * tiltIn
    return age >= total or flight.heightM <= 0
end

function Orbit.advanceCrash(flight, dt)
    if flight.phase ~= "crashing" then return flight.phase, flight.crashWhy end
    if Orbit.smoothFall() then
        dt = Orbit.number(dt, 0, 0, 0.25)
        flight.elapsedS = (flight.elapsedS or 0) + dt
        flight.crashAgeS = (flight.crashAgeS or 0) + dt
        if Orbit.crashPose(flight) then
            flight.heightM = 0
            flight.phase = "crashed"
            Orbit.flights[flight.id] = nil
            return "crashed", flight.crashWhy
        end
        return flight.phase, "falling"
    end
    local s = Orbit.settings
    dt = Orbit.number(dt, 0, 0, 0.25)
    flight.elapsedS = (flight.elapsedS or 0) + dt
    flight.crashAgeS = (flight.crashAgeS or 0) + dt
    local age = flight.crashAgeS
    local height = flight.crashHeight or Orbit.number(flight.heightM, 0, 0, s.heightMax)
    local hold = math.min(s.crashControlS, height / 2)
    local falling = math.max(0, age - hold)
    local sink = math.min(s.crashSinkM, height * 0.15)
    local accelerated = math.min(falling, (s.crashFallMax - s.crashFallStartMs) / s.crashFallMs2)
    local descent = s.crashFallStartMs * accelerated + 0.5 * s.crashFallMs2 * accelerated * accelerated
        + s.crashFallMax * (falling - accelerated)
    flight.heightM = math.max(0, height - sink * math.min(1, age / math.max(0.01, hold)) - descent)
    flight.fallSpeed = math.min(s.crashFallMax, s.crashFallStartMs + s.crashFallMs2 * falling)
    local initialSpeed = flight.crashSpeed or 0
    local heading = flight.crashHeading or flight.heading
    local travel = initialSpeed * (1 - math.exp(-s.crashDrag * age)) / s.crashDrag
    flight.speed = initialSpeed * math.exp(-s.crashDrag * age)
    flight.x = (flight.crashX or flight.x) + math.cos(heading) * travel
    flight.y = (flight.crashY or flight.y) + math.sin(heading) * travel
    flight.spin = math.min(s.crashSpinMax, s.crashSpinStart + s.crashSpinMs2 * age)
    flight.yawRate = flight.clockwise and -flight.spin or flight.spin
    local capped = math.min(age, (s.crashSpinMax - s.crashSpinStart) / s.crashSpinMs2)
    local turn = s.crashSpinStart * capped + 0.5 * s.crashSpinMs2 * capped * capped + s.crashSpinMax * (age - capped)
    flight.heading = Orbit.wrap(heading + (flight.clockwise and -turn or turn))
    flight.tilt = math.min(s.crashTilt, age * s.crashTiltRate + math.sin(age * 7) * 0.06 * math.min(age, 1))
    flight.pitch = math.min(s.crashPitch, falling * s.crashPitchRate)
    if flight.heightM <= 0 then
        flight.phase = "crashed"
        Orbit.flights[flight.id] = nil
        return "crashed", flight.crashWhy
    end
    return flight.phase, "falling"
end

function Orbit.limp(flight, dt)
    local s = Orbit.settings
    if flight.damage ~= 2 or flight.phase == "crashing" or flight.phase == "crashed" or flight.phase == "done" then return false end
    flight.speedMs = math.max(3, Orbit.number(flight.speedMs, 3, 1, 60) - s.limpSlowMs2 * dt)
    flight.limpS = Orbit.number(flight.limpS, 0) + dt
    flight.sinkMs = math.min(s.limpSinkMaxMs, Orbit.number(flight.sinkMs, s.limpSinkMs) + s.limpSinkAccelMs2 * dt)
    flight.heightM = Orbit.number(flight.heightM, s.limpFloorM, 0, s.heightMax) - flight.sinkMs * dt
    flight.heightWanted = flight.heightM
    flight.pitch = Orbit.approach(Orbit.number(flight.pitch, 0), s.limpPitch, s.limpAttitudeRate * dt)
    flight.tilt = Orbit.approach(Orbit.number(flight.tilt, 0), s.limpTilt, s.limpAttitudeRate * dt)
    flight.yawRate = Orbit.number(flight.yawRate, 0) + (flight.clockwise and -0.2 or 0.2) * dt
    if flight.heightM <= s.limpFloorM or flight.limpS >= s.limpMaxS then Orbit.crash(flight, "failed") end
    return true
end

function Orbit.advance(flight, dt, world)
    if type(flight) ~= "table" then return nil, "no_flight" end
    dt = Orbit.number(dt, 0, 0, 1)
    world = type(world) == "table" and world or {}
    if flight.phase == "done" then return "done", "finished" end
    if flight.phase == "crashed" then return "crashed", flight.crashWhy end
    if flight.phase == "crashing" then return Orbit.advanceCrash(flight, dt) end
    if flight.kind == "ending" and ProjectALife.EndingFlight ~= nil then return ProjectALife.EndingFlight.advance(flight, dt) end
    Orbit.limp(flight, dt)
    if flight.phase == "crashing" then return flight.phase, "failed" end
    if flight.hold == true then return flight.phase, "holding" end
    flight.elapsedS = flight.elapsedS + dt
    if world.mode ~= nil then Orbit.setMode(flight, world.mode) end
    Orbit.wander(flight, dt)
    Orbit.easeHeight(flight, dt)
    world.dt = dt
    Orbit.watch(flight, world)
    local fromX, fromY = flight.x, flight.y
    local phase, reason
    flight.steered = nil
    if flight.kind == "passby" then
        phase, reason = Orbit.advancePass(flight, dt, world)
    elseif flight.kind == "drop" then
        phase, reason = Orbit.advanceDrop(flight, dt, world)
    else
        phase, reason = Orbit.advanceOrbit(flight, dt, world)
    end
    if phase ~= "done" and flight.steered ~= true then Orbit.settle(flight, fromX, fromY, dt) end
    return phase, reason
end

function Orbit.advanceOrbit(flight, dt, world)
    local s = Orbit.settings
    if flight.phase == "arriving" and flight.escort == true then Orbit.takeOver(flight) end
    if flight.phase == "arriving" then
        local ax, ay = Orbit.ringPoint(flight, flight.angle)
        local span = Orbit.dist(flight.x, flight.y, ax, ay)
        local speed = flight.speed or 0
        local brake = (speed * speed - flight.speedMs * flight.speedMs) / (2 * s.brakeMs2)
        local wanted = s.arriveSpeedMs
        if brake > 0 and span <= brake then wanted = flight.speedMs end
        local reached = Orbit.fly(flight, ax, ay, wanted, dt)
        local away = Orbit.dist(flight.x, flight.y, flight.centreX, flight.centreY)
        if reached or away <= flight.radius + 1 then
            flight.phase = "orbiting"
            flight.angle = math.atan2(flight.y - flight.centreY, flight.x - flight.centreX)
            flight.r = away
            flight.vx, flight.vy = math.cos(flight.heading) * flight.speed, math.sin(flight.heading) * flight.speed
            flight.carry = true
        end
        return flight.phase, "inbound"
    end

    if flight.phase == "orbiting" then
        flight.orbitS = flight.orbitS + dt
        if world.abort == true then return Orbit.leave(flight, "aborted"), "leaving" end
        if flight.orbitS >= flight.durationS or flight.elapsedS >= flight.durationS + s.extraS then
            return Orbit.leave(flight, "time"), "leaving"
        end
        if flight.escort == true then
            Orbit.escortStep(flight, dt)
            return flight.phase, "escorting"
        end
        if flight.carry == true then
            Orbit.carryStep(flight, dt)
            return flight.phase, flight.carry == true and "rejoining" or "circling"
        end
        Orbit.easeSpeed(flight, flight.speedMs, dt)
        local ringR = flight.r or flight.radius
        local pull = (flight.radius - ringR) * s.radialGain * dt
        if pull > s.radialRateMs * dt then pull = s.radialRateMs * dt end
        if pull < -s.radialRateMs * dt then pull = -s.radialRateMs * dt end
        flight.r = ringR + pull
        local step = flight.speed * dt / math.max(1, flight.r)
        if flight.clockwise then step = -step end
        local before = flight.angle
        flight.angle = Orbit.wrap(flight.angle + step)
        if before <= 0 and flight.angle > 0 or before >= 0 and flight.angle < 0 then
            if math.abs(Orbit.wrap(flight.angle - before)) < math.pi * 0.5 then
                flight.laps = flight.laps + 1
                Orbit.metrics.laps = Orbit.metrics.laps + 1
            end
        end
        local fromX, fromY = flight.x, flight.y
        flight.x, flight.y = Orbit.ringPoint(flight, flight.angle, flight.r)
        if dt > 0 then Orbit.noteVelocity(flight, (flight.x - fromX) / dt, (flight.y - fromY) / dt, dt) end
        return flight.phase, "circling"
    end

    if flight.phase == "leaving" then
        local ex, ey = flight.exitX or flight.x, flight.exitY or flight.y
        if Orbit.fly(flight, ex, ey, s.arriveSpeedMs, dt) then
            return Orbit.stop(flight), flight.leaveReason or "left"
        end
        return flight.phase, "outbound"
    end

    return Orbit.stop(flight), "unknown_phase"
end

function Orbit.advancePass(flight, dt, world)
    local s = Orbit.settings
    if flight.phase == "arriving" then
        flight.phase = "passing"
        return flight.phase, "inbound"
    end
    if flight.phase == "passing" then
        if world.abort == true then return Orbit.leave(flight, "aborted"), "leaving" end
        local ex, ey = flight.exitX or flight.x, flight.exitY or flight.y
        local pace = flight.speedMs
        if flight.paceOut ~= nil and flight.away ~= nil and flight.nearest ~= nil and flight.away > flight.nearest + 2 then pace = flight.paceOut end
        if Orbit.fly(flight, ex, ey, pace, dt) then
            return Orbit.stop(flight), "passed"
        end
        if flight.elapsedS >= flight.durationS then return Orbit.stop(flight), "time" end
        return flight.phase, "crossing"
    end
    if flight.phase == "leaving" then
        local ex, ey = flight.exitX or flight.x, flight.exitY or flight.y
        if Orbit.fly(flight, ex, ey, s.arriveSpeedMs, dt) then
            return Orbit.stop(flight), flight.leaveReason or "left"
        end
        return flight.phase, "outbound"
    end
    return Orbit.stop(flight), "unknown_phase"
end

function Orbit.advanceDrop(flight, dt, world)
    local s = Orbit.settings
    if flight.phase == "arriving" then
        local span = Orbit.dist(flight.x, flight.y, flight.hoverX, flight.hoverY)
        flight.dropLow = span <= s.dropApproachM
        local stop = math.sqrt(2 * s.dropBrakeMs2 * math.max(0, span - 1))
        local wanted = math.min(flight.speedMs, math.max(1.5, stop))
        Orbit.easeSpeed(flight, wanted, dt)
        local step = flight.speed * dt
        if span <= step or span <= 1.2 then
            flight.x, flight.y = flight.hoverX, flight.hoverY
            flight.phase, flight.speed = "hovering", 0
            return flight.phase, "arrived"
        end
        flight.x = flight.x + (flight.hoverX - flight.x) / span * step
        flight.y = flight.y + (flight.hoverY - flight.y) / span * step
        return flight.phase, "inbound"
    end
    if flight.phase == "hovering" then
        flight.hoverS = flight.hoverS + dt
        flight.dropLow = true
        Orbit.easeSpeed(flight, 0, dt)
        local low = math.abs(flight.heightM - flight.dropHeightM) <= 0.6
        flight.rope = low or nil
        if world.abort == true then flight.rope = nil return Orbit.leave(flight, "aborted"), "leaving" end
        if flight.dropDone == true then flight.rope = nil return Orbit.leave(flight, "dropped"), "leaving" end
        if flight.hoverS >= s.dropHoverMaxS then flight.rope = nil return Orbit.leave(flight, "time"), "leaving" end
        return flight.phase, low and "lowering" or "settling"
    end
    if flight.phase == "leaving" then
        flight.dropLow = false
        flight.rope = nil
        local ex, ey = flight.exitX or flight.x, flight.exitY or flight.y
        if Orbit.fly(flight, ex, ey, s.arriveSpeedMs, dt) then
            return Orbit.stop(flight), flight.leaveReason or "left"
        end
        return flight.phase, "outbound"
    end
    return Orbit.stop(flight), "unknown_phase"
end

function Orbit.snapshot(flight)
    if type(flight) ~= "table" then return nil end
    return {
        id = flight.id, phase = flight.phase, kind = flight.kind,
        x = flight.x, y = flight.y, heading = flight.heading,
        heightM = flight.heightM, tilt = flight.tilt, pitch = flight.pitch, mode = flight.mode, armed = flight.armed,
        centreX = flight.centreX, centreY = flight.centreY,
        radius = flight.radius, laps = flight.laps,
        speed = flight.speed, yawRate = flight.yawRate, fade = flight.fade, exiting = flight.exiting, fadeRate = flight.fadeRate, climb = flight.climb, rope = flight.rope, damage = flight.damage,
        fallSpeed = flight.fallSpeed, spin = flight.spin, clockwise = flight.clockwise,
        crashAgeS = flight.crashAgeS, crashHeight = flight.crashHeight, crashX = flight.crashX, crashY = flight.crashY,
        crashHeading = flight.crashHeading, crashSpeed = flight.crashSpeed,
        crashFallS = flight.crashFallS, crashPitch0 = flight.crashPitch0, crashTilt0 = flight.crashTilt0, crashYaw0 = flight.crashYaw0,
        targetKey = flight.targetKey, model = flight.model, vehicleId = flight.vehicleId,
        vx = flight.vx, vy = flight.vy, ax = flight.ax, ay = flight.ay, escort = flight.escort == true,
        soundMix = flight.soundMix, soundLead = flight.soundLead,
        spot = flight.spot, sx = flight.sx, sy = flight.sy,
    }
end

Orbit.applyKeys = { "phase", "kind", "x", "y", "heading", "heightM", "tilt", "pitch", "mode", "armed",
    "centreX", "centreY", "radius", "laps", "speed", "yawRate", "fade", "exiting", "fadeRate", "climb", "rope", "damage", "fallSpeed", "spin", "clockwise", "targetKey", "model", "vehicleId", "vx", "vy", "ax", "ay", "escort",
    "crashAgeS", "crashHeight", "crashX", "crashY", "crashHeading", "crashSpeed", "crashFallS", "crashPitch0", "crashTilt0", "crashYaw0", "soundMix", "soundLead", "spot", "sx", "sy" }

function Orbit.apply(snapshot)
    if type(snapshot) ~= "table" or snapshot.id == nil then return nil end
    local flight = Orbit.flights[tostring(snapshot.id)]
    if flight == nil then
        flight = { id = tostring(snapshot.id), elapsedS = 0, laps = 0 }
        Orbit.flights[flight.id] = flight
    end
    local localAge = flight.phase == "crashing" and snapshot.phase == "crashing" and tonumber(flight.crashAgeS) or nil
    local localFade = flight.exiting == true and tonumber(flight.fade) or nil
    for _, key in ipairs(Orbit.applyKeys) do
        if snapshot[key] ~= nil then flight[key] = snapshot[key] end
    end
    if localFade ~= nil and flight.exiting == true and tonumber(flight.fade) ~= nil and flight.fade > localFade then flight.fade = localFade end
    if flight.phase == "crashing" and Orbit.smoothFall() then
        local serverAge = tonumber(snapshot.crashAgeS)
        if localAge ~= nil and serverAge ~= nil and localAge > serverAge and localAge - serverAge <= Orbit.settings.fall.keepAheadS then
            flight.crashAgeS = localAge
        end
        Orbit.crashPose(flight)
    end
    if flight.phase == "done" then Orbit.flights[flight.id] = nil end
    return flight
end

return Orbit
