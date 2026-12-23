require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Combat/ALifeLineOfFire"

ProjectALife = ProjectALife or {}

local FloorFire = {
    data = {
        sameDz = 0.5,
        stairDz = 1.3,
        stairFlat = 3.0,
        airMaxDz = 3.4,
        airMinFlatPerLevel = 1.5,
        windowDz = 1.3,
        windowMinFlat = 1.0,
        windowMaxFlat = 12,
        holdMs = 3500,
        cacheMs = 600,
        qaLines = 3,
    },
    cache = setmetatable({}, { __mode = "k" }),
    m = { checks = 0, cached = 0, same = 0, stairs = 0, air = 0, window = 0, denied = 0, holds = 0 },
    last = nil,
}
ProjectALife.FloorFire = FloorFire

local function enabled()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("combat6_floor") == true
end

function FloorFire.enabled()
    return enabled()
end

function FloorFire.now()
    local combat = ProjectALife.Combat
    if combat ~= nil and type(combat.nowMs) == "function" then return combat.nowMs() end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function FloorFire.stairsAt(square)
    if square == nil or type(square.HasStairs) ~= "function" then return false end
    local ok, has = pcall(square.HasStairs, square)
    return ok and has == true
end

function FloorFire.squareOf(body)
    if body == nil or type(body.getCurrentSquare) ~= "function" then return nil end
    return body:getCurrentSquare()
end

function FloorFire.openEdge(square, other)
    if square == nil or other == nil or type(square.getWindowTo) ~= "function" then return false end
    local window = square:getWindowTo(other)
    if window == nil and type(other.getWindowTo) == "function" then window = other:getWindowTo(square) end
    if window == nil then return false end
    if type(window.isSmashed) == "function" and window:isSmashed() == true then return true end
    if type(window.IsOpen) == "function" and window:IsOpen() == true then
        return type(window.isBarricaded) ~= "function" or window:isBarricaded() ~= true
    end
    return false
end

function FloorFire.windowAt(cell, x, y, z, toX, toY)
    local here = cell:getGridSquare(x, y, z)
    if here == nil then return false end
    local dx, dy = toX - x, toY - y
    local stepX, stepY = 0, 0
    if math.abs(dx) >= math.abs(dy) then stepX = dx > 0 and 1 or -1 else stepY = dy > 0 and 1 or -1 end
    local near = cell:getGridSquare(x + stepX, y + stepY, z)
    if FloorFire.openEdge(here, near) then return true end
    if stepX ~= 0 and dy ~= 0 then
        near = cell:getGridSquare(x, y + (dy > 0 and 1 or -1), z)
        if FloorFire.openEdge(here, near) then return true end
    elseif stepY ~= 0 and dx ~= 0 then
        near = cell:getGridSquare(x + (dx > 0 and 1 or -1), y, z)
        if FloorFire.openEdge(here, near) then return true end
    end
    return false
end

function FloorFire.openTrace(cell, x0, y0, z0, x1, y1, z1, endsOpen)
    local LineOfFire = ProjectALife.LineOfFire
    local clear = true
    LineOfFire.cells(x0, y0, x1, y1, LineOfFire.settings.maximumSquares,
        function(fromX, fromY, toX, toY, index, total)
            if index >= total then return true end
            local level = LineOfFire.storeyAt(index, total, z0, z1)
            local square = cell:getGridSquare(toX, toY, level)
            if square ~= nil and square:isOutside() ~= true then
                clear = false
                return true
            end
            return nil
        end)
    return clear
end

function FloorFire.decide(shell, target, cell)
    local data = FloorFire.data
    local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    local tx, ty, tz = target:getX(), target:getY(), target:getZ()
    local dz = math.abs(sz - tz)
    if dz < data.sameDz then return true, "same" end
    local dx, dy = sx - tx, sy - ty
    local flat = math.sqrt(dx * dx + dy * dy)
    local shellSquare, targetSquare = FloorFire.squareOf(shell), FloorFire.squareOf(target)
    if flat <= data.stairFlat and dz <= data.stairDz
            and (FloorFire.stairsAt(shellSquare) or FloorFire.stairsAt(targetSquare)) then
        return true, "stairs"
    end
    local x0, y0, z0 = math.floor(sx), math.floor(sy), math.floor(sz)
    local x1, y1, z1 = math.floor(tx), math.floor(ty), math.floor(tz)
    local LineOfFire = ProjectALife.LineOfFire
    local openA = LineOfFire.openAir(cell, x0, y0, z0)
    local openB = LineOfFire.openAir(cell, x1, y1, z1)
    if openA and openB then
        if dz > data.airMaxDz or flat < dz * data.airMinFlatPerLevel then return false, "steep" end
        if FloorFire.openTrace(cell, x0, y0, z0, x1, y1, z1) then return true, "air" end
        return false, "roof"
    end
    local experiments = ProjectALife.Experiments
    if experiments.enabled("combat6_window") == true and dz <= data.windowDz
            and flat >= data.windowMinFlat and flat <= data.windowMaxFlat then
        local viaA = openA and not openB and FloorFire.windowAt(cell, x1, y1, z1, x0, y0)
        local viaB = openB and not openA and FloorFire.windowAt(cell, x0, y0, z0, x1, y1)
        if (viaA or viaB) and FloorFire.openTrace(cell, x0, y0, z0, x1, y1, z1) then return true, "window" end
    end
    return false, "floor"
end

function FloorFire.say(shell, target, cell)
    if not enabled() or shell == nil or target == nil or cell == nil then return nil end
    local data = FloorFire.data
    local now = FloorFire.now()
    local qsx, qsy = math.floor(shell:getX() * 2), math.floor(shell:getY() * 2)
    local qtx, qty = math.floor(target:getX() * 2), math.floor(target:getY() * 2)
    local level = math.floor(shell:getZ() * 4) * 64 + math.floor(target:getZ() * 4)
    local row = FloorFire.cache[shell]
    if row ~= nil and row.target == target and row.sx == qsx and row.sy == qsy and row.tx == qtx
            and row.ty == qty and row.level == level and now >= row.atMs and now - row.atMs < data.cacheMs then
        FloorFire.m.cached = FloorFire.m.cached + 1
        return row.verdict
    end
    local ok, verdict, reason = pcall(FloorFire.decide, shell, target, cell)
    if not ok then return nil end
    if row == nil then
        row = {}
        FloorFire.cache[shell] = row
    end
    row.target, row.sx, row.sy, row.tx, row.ty, row.level, row.atMs = target, qsx, qsy, qtx, qty, level, now
    row.verdict, row.reason = verdict, reason
    local m = FloorFire.m
    m.checks = m.checks + 1
    m[reason] = (m[reason] or 0) + 1
    if verdict ~= true then
        m.denied = m.denied + 1
        FloorFire.last = reason
    end
    return verdict
end

function FloorFire.holdMs(base)
    if not enabled() then return base end
    local experiments = ProjectALife.Experiments
    if experiments.enabled("combat6_hold") ~= true then return base end
    FloorFire.m.holds = FloorFire.m.holds + 1
    return math.min(tonumber(base) or FloorFire.data.holdMs, FloorFire.data.holdMs)
end

function FloorFire.answerable(clear, distance, stairShot)
    if clear then return true end
    if enabled() and ProjectALife.Experiments.enabled("combat6_hold") == true then return false end
    return distance ~= nil and distance <= stairShot
end

function FloorFire.qaLine()
    local m = FloorFire.m
    return "FloorFire: on=" .. tostring(enabled()) .. " checks=" .. m.checks .. " cached=" .. m.cached
        .. " air=" .. m.air .. " window=" .. m.window .. " stairs=" .. m.stairs .. " denied=" .. m.denied
        .. " holds=" .. m.holds .. " last=" .. tostring(FloorFire.last)
end

return FloorFire
