require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/World/ALifeHeliOrbit"

ProjectALife = ProjectALife or {}

local Orbit = ProjectALife.HeliOrbit

local Spot = {
    adapters = {},
    settings = {
        chance = { orbit = 100, passby = 55, drop = 35 },
        modelShare = { ["Base.ALifeHeli"] = 100, ["Base.ALifeBlackHawk"] = 70 },
        areaTiles = 160,
        tauS = 0.9,
        speedTiles = 9,
        daySoft = 0.85,
        dayFull = 0.35,
        litDark = 0.3,
        litTiles = 7,
        litLevel = 0.85,
        litEveryMs = 250,
        gunRange = 1.25,
        gunChance = 1.15,
        profiles = {
            ["Base.ALifeHeli"] = {
                color = { 1.0, 0.95, 0.82 }, coreRadius = 6, outerRadius = 11, coreLevel = 0.95, outerLevel = 0.4,
                glow = 1.0, belly = 2.2,
            },
            ["Base.ALifeBlackHawk"] = {
                color = { 0.86, 0.93, 1.0 }, coreRadius = 5, outerRadius = 9, coreLevel = 0.9, outerLevel = 0.35,
                glow = 0.8, belly = 3.0,
            },
        },
    },
    metrics = { decided = 0, lit = 0, refused = 0, steps = 0, litTicks = 0, rangeBoosts = 0, chanceBoosts = 0, lightLifts = 0 },
}
ProjectALife.HeliSpot = Spot

function Spot.reset()
    Spot.adapters = {}
    Spot.metrics = { decided = 0, lit = 0, refused = 0, steps = 0, litTicks = 0, rangeBoosts = 0, chanceBoosts = 0, lightLifts = 0 }
end

function Spot.on(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled(name) == true
end

function Spot.profile(model)
    local profiles = Spot.settings.profiles
    return profiles[tostring(model or "Base.ALifeHeli")]
end

function Spot.clamp(value, low, high)
    value = tonumber(value) or low
    if value < low then return low end
    if value > high then return high end
    return value
end

function Spot.darkness()
    if type(Spot.adapters.darkness) == "function" then return Spot.adapters.darkness() end
    local day = 1
    if type(getClimateManager) == "function" then
        local climate = getClimateManager()
        if climate ~= nil and type(climate.getDayLightStrength) == "function" then
            day = tonumber(climate:getDayLightStrength()) or 1
        end
    end
    local s = Spot.settings
    return Spot.clamp((s.daySoft - day) / (s.daySoft - s.dayFull), 0, 1)
end

function Spot.kindOf(flight)
    if flight.kind == "passby" then return "passby" end
    if flight.kind == "drop" then return "drop" end
    if flight.kind == nil then return "orbit" end
    return nil
end

function Spot.allowedId(id)
    local text = tostring(id or "")
    if string.sub(text, 1, 7) == "fiesta:" or string.sub(text, 1, 6) == "ending" then return false end
    return true
end

function Spot.near(flights, flight, tiles)
    local limit = tiles * tiles
    for id, other in pairs(flights or {}) do
        if other ~= flight and other.spot == true and other.phase ~= "done" then
            local dx, dy = (other.x or 0) - (flight.x or 0), (other.y or 0) - (flight.y or 0)
            if dx * dx + dy * dy <= limit then return true end
        end
    end
    local search = ProjectALife.HeliSearch
    if search ~= nil and type(search.flights) == "table" then
        for _, other in pairs(search.flights) do
            if not other.done then
                local dx, dy = (other.x or 0) - (flight.x or 0), (other.y or 0) - (flight.y or 0)
                if dx * dx + dy * dy <= limit then return true end
            end
        end
    end
    return false
end

function Spot.decide(flight, options, flights)
    if type(flight) ~= "table" then return nil end
    options = type(options) == "table" and options or {}
    if not Spot.on("helispot_light") then return nil end
    if options.spot == false then return nil end
    local s = Spot.settings
    if Spot.profile(flight.model) == nil then return nil end
    if not Spot.allowedId(flight.id) then return nil end
    local kind = Spot.kindOf(flight)
    if kind == nil then return nil end
    if options.spot ~= true then
        local share = s.chance[kind] * (s.modelShare[tostring(flight.model or "Base.ALifeHeli")] or 100) / 100
        if Orbit.seedOf(tostring(flight.id) .. ":spot") * 100 >= share then return nil end
    end
    if Spot.near(flights, flight, s.areaTiles) then
        Spot.metrics.refused = Spot.metrics.refused + 1
        return nil
    end
    Spot.metrics.decided = Spot.metrics.decided + 1
    return true
end

function Spot.follow(ax, ay, tx, ty, dt, tau, speed)
    dt = Spot.clamp(dt, 0, 1)
    local dx, dy = tx - ax, ty - ay
    local share = 1 - math.exp(-dt / math.max(0.05, tau))
    local mx, my = dx * share, dy * share
    local step = math.sqrt(mx * mx + my * my)
    local most = speed * dt
    if step > most and step > 0 then
        mx, my = mx * most / step, my * most / step
    end
    return ax + mx, ay + my
end

function Spot.live(flight)
    if type(flight) ~= "table" or flight.spot ~= true then return false end
    local phase = flight.phase
    if phase == "crashing" or phase == "crashed" or phase == "done" or phase == nil then return false end
    return flight.damage ~= 3
end

function Spot.aimTarget(flight)
    local seen = flight.targetSeen
    if Spot.on("helispot_tracking") and seen ~= nil and seen.dead ~= true then return seen.x, seen.y end
    return flight.centreX, flight.centreY
end

function Spot.outside(flight)
    local player = flight.playerRef
    if player == nil or type(player.getSquare) ~= "function" then return true end
    local square = player:getSquare()
    if square == nil or type(square.isOutside) ~= "function" then return true end
    return square:isOutside() == true
end

function Spot.step(flight, dt, now)
    if not Spot.live(flight) then return false end
    local tx, ty = Spot.aimTarget(flight)
    if tonumber(tx) == nil or tonumber(ty) == nil then return false end
    local s = Spot.settings
    if flight.sx == nil or flight.sy == nil then
        flight.sx, flight.sy = tx, ty
    else
        flight.sx, flight.sy = Spot.follow(flight.sx, flight.sy, tx, ty, dt, s.tauS, s.speedTiles)
    end
    Spot.metrics.steps = Spot.metrics.steps + 1
    if now >= (flight.spotLitAt or 0) then
        flight.spotLitAt = now + s.litEveryMs
        local seen = flight.targetSeen
        local lit = false
        if seen ~= nil and seen.dead ~= true and Spot.darkness() >= s.litDark then
            local dx, dy = seen.x - flight.sx, seen.y - flight.sy
            lit = dx * dx + dy * dy <= s.litTiles * s.litTiles and Spot.outside(flight)
        end
        if lit and flight.lit ~= true then Spot.metrics.lit = Spot.metrics.lit + 1 end
        if lit then Spot.metrics.litTicks = Spot.metrics.litTicks + 1 end
        flight.lit = lit
    end
    return true
end

function Spot.litAt(x, y, flights)
    local s = Spot.settings
    local limit = s.litTiles * s.litTiles
    local dark
    for _, flight in pairs(flights or Orbit.flights) do
        if Spot.live(flight) and flight.sx ~= nil then
            local dx, dy = x - flight.sx, y - flight.sy
            if dx * dx + dy * dy <= limit then
                if dark == nil then dark = Spot.darkness() end
                if dark >= s.litDark then return flight end
            end
        end
    end
    return nil
end

function Spot.gunBoost(flight)
    if type(flight) ~= "table" or flight.spot ~= true or flight.lit ~= true or not Spot.on("helispot_ai") then return 1, 1 end
    local s = Spot.settings
    return s.gunRange, s.gunChance
end

function Spot.armed(flights)
    for _, flight in pairs(flights or Orbit.flights) do
        if flight.spot == true and flight.sx ~= nil and Spot.live(flight) then return true end
    end
    return false
end

function Spot.lightFor(candidate, light)
    if not Spot.armed() or not Spot.on("helispot_ai") then return light end
    if candidate == nil or type(candidate.getX) ~= "function" then return light end
    local flight = Spot.litAt(candidate:getX(), candidate:getY())
    if flight == nil then return light end
    local level = Spot.settings.litLevel
    if light >= level then return light end
    Spot.metrics.lightLifts = Spot.metrics.lightLifts + 1
    return level
end

return Spot
