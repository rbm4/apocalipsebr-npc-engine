ProjectALife = ProjectALife or {}

local Regions = {}
ProjectALife.TownRegions = Regions

Regions.definitions = {
    { id = "brandenburg", label = "Brandenburg", minX = 1064, maxX = 3564, minY = 5003, maxY = 7503 },
    { id = "echo_creek", label = "Echo Creek", minX = 3185, maxX = 5285, minY = 10019, maxY = 12119 },
    { id = "ekron", label = "Ekron", minX = -30, maxX = 2070, minY = 8788, maxY = 10888 },
    { id = "fallas_lake", label = "Fallas Lake", minX = 6298, maxX = 8398, minY = 7321, maxY = 9421 },
    { id = "irvington", label = "Irvington", minX = 1479, maxX = 3979, minY = 12547, maxY = 15047 },

    { id = "louisville", label = "Louisville", minX = 11700, maxX = 14699, minY = 900, maxY = 3899 },
    { id = "march_ridge", label = "March Ridge", minX = 8721, maxX = 11121, minY = 11403, maxY = 13803 },
    { id = "muldraugh", label = "Muldraugh", minX = 9631, maxX = 12731, minY = 8175, maxY = 11275 },
    { id = "riverside", label = "Riverside", minX = 4950, maxX = 7650, minY = 4318, maxY = 7018 },
    { id = "rosewood", label = "Rosewood", minX = 7246, maxX = 9646, minY = 10356, maxY = 12756 },
    { id = "valley_station", label = "Valley Station", minX = 11656, maxX = 14456, minY = 4631, maxY = 7431 },
    { id = "west_point", label = "West Point", minX = 10181, maxX = 12981, minY = 5516, maxY = 8316 },
}

Regions.static = {}
for index, definition in ipairs(Regions.definitions) do Regions.static[index] = definition end
Regions.epoch = 0
Regions.dynamicCount = 0
Regions.cellSize = 512
Regions.gridAbove = 64
Regions.ringLimit = 16

local byId = {}
local grid = nil

local function reindex()
    byId = {}
    grid = nil
    local list = Regions.definitions
    for _, definition in ipairs(list) do byId[definition.id] = definition end
    if #list <= Regions.gridAbove then return end
    local size = Regions.cellSize
    grid = {}
    for _, d in ipairs(list) do
        for cx = math.floor(d.minX / size), math.floor(d.maxX / size) do
            for cy = math.floor(d.minY / size), math.floor(d.maxY / size) do
                local key = cx * 65536 + cy
                local bucket = grid[key]
                if bucket == nil then
                    bucket = {}
                    grid[key] = bucket
                end
                bucket[#bucket + 1] = d
            end
        end
    end
end
reindex()

function Regions.setDynamic(list, keepStatic)
    local defs = Regions.definitions
    for index = #defs, 1, -1 do defs[index] = nil end
    if keepStatic == true then
        for _, definition in ipairs(Regions.static) do defs[#defs + 1] = definition end
    end
    local added = 0
    for _, definition in ipairs(list or {}) do
        defs[#defs + 1] = definition
        added = added + 1
    end
    Regions.dynamicCount = added
    Regions.epoch = Regions.epoch + 1
    reindex()
    return #defs
end

function Regions.restoreStatic()
    local defs = Regions.definitions
    for index = #defs, 1, -1 do defs[index] = nil end
    for index, definition in ipairs(Regions.static) do defs[index] = definition end
    Regions.dynamicCount = 0
    Regions.epoch = Regions.epoch + 1
    reindex()
    return #defs
end

function Regions.get(id)
    return byId[tostring(id or "")]
end

function Regions.contains(position, id)
    local definition = Regions.get(id)
    if type(position) ~= "table" or definition == nil then return false end
    local x, y = tonumber(position.x), tonumber(position.y)
    return x ~= nil and y ~= nil
        and x >= definition.minX and x <= definition.maxX
        and y >= definition.minY and y <= definition.maxY
end

local function boxDistance(d, x, y)
    local dx = math.max(d.minX - x, 0, x - d.maxX)
    local dy = math.max(d.minY - y, 0, y - d.maxY)
    return math.sqrt(dx * dx + dy * dy)
end

local function nearestInGrid(x, y)
    local size = Regions.cellSize
    local cx, cy = math.floor(x / size), math.floor(y / size)
    local best, town
    for ring = 0, Regions.ringLimit do
        for gx = cx - ring, cx + ring do
            for gy = cy - ring, cy + ring do
                if ring == 0 or gx == cx - ring or gx == cx + ring or gy == cy - ring or gy == cy + ring then
                    local bucket = grid[gx * 65536 + gy]
                    if bucket ~= nil then
                        for _, d in ipairs(bucket) do
                            local distance = boxDistance(d, x, y)
                            if best == nil or distance < best then best, town = distance, d end
                        end
                    end
                end
            end
        end
        if best ~= nil and best <= ring * size then return best, town end
    end
    return best, town
end

function Regions.distanceToTown(position)
    if type(position) ~= "table" then return nil, nil end
    local x, y = tonumber(position.x), tonumber(position.y)
    if x == nil or y == nil then return nil, nil end
    if grid ~= nil then
        local best, town = nearestInGrid(x, y)
        if best ~= nil then return best, town end
    end
    local best, town
    for _, d in ipairs(Regions.definitions) do
        local distance = boxDistance(d, x, y)
        if best == nil or distance < best then best, town = distance, d end
    end
    return best, town
end

function Regions.at(position)
    if type(position) ~= "table" then return nil end
    local x, y = tonumber(position.x), tonumber(position.y)
    if x == nil or y == nil then return nil end
    if grid ~= nil then
        local bucket = grid[math.floor(x / Regions.cellSize) * 65536 + math.floor(y / Regions.cellSize)]
        if bucket == nil then return nil end
        for _, definition in ipairs(bucket) do
            if x >= definition.minX and x <= definition.maxX
                    and y >= definition.minY and y <= definition.maxY then
                return definition
            end
        end
        return nil
    end
    for _, definition in ipairs(Regions.definitions) do
        local bounds = byId[tostring(definition.id or "")]
        if bounds ~= nil and x >= bounds.minX and x <= bounds.maxX
                and y >= bounds.minY and y <= bounds.maxY then
            return definition
        end
    end
    return nil
end

return Regions
