require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.FloorGuard ~= nil then return ProjectALife.FloorGuard end

local Guard = {
    numbers = { perMinute = 3000, windowMs = 60000, keepNames = 64 },
    window = { at = 0, count = 0 },
    seen = {},
    seenCount = 0,
    metrics = { added = 0, direct = 0, risky = 0, capped = 0, noSquare = 0, last = "none" },
}
ProjectALife.FloorGuard = Guard

function Guard.reset()
    Guard.window = { at = 0, count = 0 }
    Guard.seen, Guard.seenCount = {}, 0
    Guard.metrics = { added = 0, direct = 0, risky = 0, capped = 0, noSquare = 0, last = "none" }
end

function Guard.on()
    return ProjectALife.Experiments.enabled("crashfix_floor_guard")
end

function Guard.now()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Guard.key(square)
    local x, y, z = 0, 0, 0
    if type(square.getX) == "function" then x, y, z = square:getX(), square:getY(), square:getZ() end
    return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z)
end

function Guard.flag(properties, name)
    local flag = IsoFlagType ~= nil and IsoFlagType[name] or nil
    if properties == nil or flag == nil or type(properties.has) ~= "function" then return nil end
    return properties:has(flag) == true
end

function Guard.multi(object)
    if object == nil then return false end
    if type(object.getSprite) == "function" then
        local sprite = object:getSprite()
        if sprite ~= nil and type(sprite.getSpriteGrid) == "function" and sprite:getSpriteGrid() ~= nil then return true end
    end
    if type(object.getSpriteConfig) == "function" then
        local config = object:getSpriteConfig()
        if config ~= nil and type(config.isValidMultiSquare) == "function" and config:isValidMultiSquare() == true then return true end
    end
    return false
end

function Guard.removable(object)
    if object == nil or type(object.getSprite) ~= "function" then return false end
    local sprite = object:getSprite()
    if sprite == nil then return false end
    local name = type(sprite.getName) == "function" and sprite:getName() or nil
    local properties = type(sprite.getProperties) == "function" and sprite:getProperties() or nil
    local solid, nostart = Guard.flag(properties, "solidfloor"), Guard.flag(properties, "noStart")
    local plant, tainted = Guard.flag(properties, "vegitation"), Guard.flag(properties, "taintedWater")
    if solid == nil or nostart == nil or plant == nil or tainted == nil then return true end
    local tree = false
    if plant and type(object.getType) == "function" and IsoObjectType ~= nil then tree = object:getType() == IsoObjectType.tree end
    local grass = type(name) == "string" and string.sub(name, 1, 20) == "blends_grassoverlays"
    if not (solid or nostart or (plant and not tree) or tainted or grass) then return false end
    if type(name) == "string" and string.sub(name, 1, 11) == "floors_rugs" then return false end
    return true
end

function Guard.risk(square)
    local objects = type(square.getObjects) == "function" and square:getObjects() or nil
    if objects == nil then return nil end
    for index = 0, objects:size() - 1 do
        local object = objects:get(index)
        if Guard.multi(object) and Guard.removable(object) then return object end
    end
    return nil
end

function Guard.budget()
    local now = Guard.now()
    local window = Guard.window
    if now - window.at >= Guard.numbers.windowMs or now < window.at then window.at, window.count = now, 0 end
    if window.count >= Guard.numbers.perMinute then return false end
    window.count = window.count + 1
    return true
end

function Guard.note(key, why)
    Guard.metrics.last = why .. "@" .. key
    if Guard.seen[key] == true or Guard.seenCount >= Guard.numbers.keepNames then return end
    Guard.seen[key] = true
    Guard.seenCount = Guard.seenCount + 1
    print("[ALIFE-FLOOR] skipped " .. why .. " at " .. key)
end

function Guard.add(square, sprite, unmetered)
    if square == nil or type(square.addFloor) ~= "function" then
        Guard.metrics.noSquare = Guard.metrics.noSquare + 1
        return nil, "no_square"
    end
    if not Guard.on() then
        Guard.metrics.direct = Guard.metrics.direct + 1
        return square:addFloor(sprite)
    end
    if unmetered ~= true and not Guard.budget() then
        Guard.metrics.capped = Guard.metrics.capped + 1
        Guard.metrics.last = "capped"
        return nil, "capped"
    end
    if Guard.risk(square) ~= nil then
        Guard.metrics.risky = Guard.metrics.risky + 1
        Guard.note(Guard.key(square), "multi_tile_floor_object")
        return nil, "multi_tile"
    end
    Guard.metrics.added = Guard.metrics.added + 1
    return square:addFloor(sprite)
end

function Guard.qaLine()
    local m = Guard.metrics
    return string.format("FloorGuard on=%s added=%d direct=%d risky=%d capped=%d noSquare=%d last=%s",
        tostring(Guard.on()), m.added, m.direct, m.risky, m.capped, m.noSquare, tostring(m.last))
end

return Guard
