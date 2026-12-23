require "ProjectALife/Outposts/ALifeOutpostTemplates"

ProjectALife = ProjectALife or {}

local Templates = ProjectALife.OutpostTemplates
local Canvas = Templates.canvasMeta
local Kit = {}
Templates.kit = Kit

Templates.walls = {
    wood = { n = "walls_exterior_wooden_01_29", w = "walls_exterior_wooden_01_28", nw = "walls_exterior_wooden_01_30",
        se = "walls_exterior_wooden_01_31", dn = "walls_exterior_wooden_01_39", dw = "walls_exterior_wooden_01_38",
        wn = "walls_exterior_wooden_01_37", ww = "walls_exterior_wooden_01_36" },
    block = { n = "walls_commercial_01_49", w = "walls_commercial_01_48", nw = "walls_commercial_01_50",
        se = "walls_commercial_01_51", dn = "walls_commercial_01_59", dw = "walls_commercial_01_58",
        wn = "walls_commercial_01_57", ww = "walls_commercial_01_56" },
    log = { n = "walls_logs_1", w = "walls_logs_0", nw = "walls_logs_2", se = "walls_logs_3" },
    garage = { n = "walls_garage_01_37", w = "walls_garage_01_36", nw = "walls_garage_01_38", se = "walls_garage_01_39" },
    plate = { n = "fencing_01_41", w = "fencing_01_40", nw = "fencing_01_42", se = "fencing_01_43" },
    tallwood = { n = "fencing_01_73", w = "fencing_01_72", nw = "fencing_01_75", se = "fencing_01_74" },
    wire = { n = "fencing_01_56", w = "fencing_01_59", nw = "fencing_01_60", se = "fencing_01_13" },
    stone = { n = "fencing_01_104", w = "fencing_01_105", nw = "fencing_01_106", se = "walls_exterior_house_low_01_51" },
    lowwood = { n = "fencing_01_116", n2 = "fencing_01_117", w = "fencing_01_121", nw = "fencing_01_122", se = "fencing_01_13" },
    wirelow = { n = "fencing_01_88", n2 = "fencing_01_89", w = "fencing_01_90", w2 = "fencing_01_91",
        nw = "fencing_01_92", se = "fencing_01_13" },
}

local extra = {
    bed = { { "tile", "furniture_bedding_01_35" }, { "tile", "furniture_bedding_01_34", dy = 1 } },
    bench_s = { { "tile", "furniture_seating_indoor_02_18" }, { "tile", "furniture_seating_indoor_02_19", dx = 1 } },
    bench_e = { { "tile", "furniture_seating_indoor_02_17" }, { "tile", "furniture_seating_indoor_02_16", dy = 1 } },
    desk_s = { { "tile", "furniture_tables_high_01_26", solid = true },
        { "tile", "furniture_tables_high_01_27", dx = 1, solid = true } },
    table_dark = { { "tile", "furniture_tables_high_01_19", solid = true },
        { "tile", "furniture_tables_high_01_20", dx = 1, solid = true } },
    table_oak = { { "tile", "furniture_tables_high_01_34", solid = true },
        { "tile", "furniture_tables_high_01_35", dx = 1, solid = true } },
    table_white = { { "tile", "furniture_tables_high_01_36", solid = true },
        { "tile", "furniture_tables_high_01_37", dx = 1, solid = true } },
    table_e = { { "tile", "furniture_tables_high_01_49", solid = true },
        { "tile", "furniture_tables_high_01_48", dy = 1, solid = true } },
    couch = { { "tile", "furniture_seating_indoor_01_0", solid = true },
        { "tile", "furniture_seating_indoor_01_1", dx = 1, solid = true } },
    toilet = { { "tile", "fixtures_bathroom_01_0", solid = true } },
    sink = { { "tile", "fixtures_sinks_01_2", solid = true } },
    stove = { { "container", "appliances_cooking_01_20", solid = true } },
    fridge_w = { { "container", "appliances_refrigeration_01_0", solid = true } },
    shelf_corner = { { "container", "furniture_shelving_01_16", solid = true } },
    locker_blue = { { "container", "furniture_storage_02_5", solid = true } },
    bin = { { "container", "location_shop_fossoil_01_32", solid = true } },
    crate_mil_c = { { "container", "location_military_generic_01_5", solid = true } },
    bbq = { { "tile", "appliances_cooking_01_35", solid = true } },
    fuel_tank = { { "tile", "industry_03_105", solid = true } },
    map_board = { { "tile", "location_community_school_01_22" }, { "tile", "location_community_school_01_23", dx = 1 } },
    flowerbed = { { "tile", "vegetation_ornamental_01_16" } },
    crop_a = { { "tile", "vegetation_farming_01b_48" } },
    crop_b = { { "tile", "vegetation_farming_01b_72" } },
    crop_c = { { "tile", "vegetation_farming_01b_88" } },
    crop_d = { { "tile", "vegetation_farming_01b_128" } },
    floor_oak = { { "floor", "floors_interior_tilesandwood_01_41" } },
    floor_tile = { { "floor", "floors_interior_tilesandwood_01_10" } },
    floor_yard = { { "floor", "floors_exterior_street_01_17" } },
    stone_n = { { "tile", "fencing_01_104", edge = "N" } },
    stone_w = { { "tile", "fencing_01_105", edge = "W" } },
    stone_nw = { { "tile", "fencing_01_106", edge = "NW" } },
    plate_n = { { "tile", "fencing_01_41", edge = "N" } },
    plate_w = { { "tile", "fencing_01_40", edge = "W" } },
    scrap_n = { { "tile", "fencing_01_108", edge = "N" } },
    scrap_w = { { "tile", "fencing_01_109", edge = "W" } },
    lowwall_se = { { "tile", "walls_exterior_house_low_01_51", edge = "SE" } },
    garage_door = { { "tile", "walls_garage_01_3", edge = "N" }, { "tile", "walls_garage_01_4", edge = "N", dx = 1 },
        { "tile", "walls_garage_01_5", edge = "N", dx = 2 } },
}
for name, rows in pairs(extra) do Templates.pieces[name] = rows end

function Kit.gapKind(map, at)
    if type(map) ~= "table" then return nil end
    return map[at]
end

function Canvas:wallEdge(set, side, x, y, kind)
    local sprite
    if kind == "door" then sprite = side == "N" and set.dn or set.dw
    elseif kind == "window" then sprite = side == "N" and set.wn or set.ww
    elseif kind == "open" then return
    else sprite = side == "N" and ((set.n2 ~= nil and (x + y) % 2 == 1) and set.n2 or set.n)
            or ((set.w2 ~= nil and (x + y) % 2 == 1) and set.w2 or set.w) end
    if sprite == nil then return end
    self:row("tile", x, y, 0, sprite, { edge = side })
end

function Canvas:box(x1, y1, x2, y2, family, spec)
    local set = Templates.walls[family]
    if set == nil then
        self:fail("unknown wall family " .. tostring(family))
        return self
    end
    spec = spec or {}
    local gaps = spec.gaps or {}
    local nCells, wCells = {}, {}
    local function setN(x, y, kind) nCells[y * 4096 + x] = { x = x, y = y, kind = kind } end
    local function setW(x, y, kind) wCells[y * 4096 + x] = { x = x, y = y, kind = kind } end
    for x = x1, x2 do
        setN(x, y1, Kit.gapKind(gaps.N, x))
        setN(x, y2 + 1, Kit.gapKind(gaps.S, x))
    end
    for y = y1, y2 do
        setW(x1, y, Kit.gapKind(gaps.W, y))
        setW(x2 + 1, y, Kit.gapKind(gaps.E, y))
    end
    for _, cut in ipairs(spec.cuts or {}) do
        if cut.axis == "W" then
            for y = y1, y2 do setW(cut.at, y, Kit.gapKind(cut.gaps, y)) end
        else
            for x = x1, x2 do setN(x, cut.at, Kit.gapKind(cut.gaps, x)) end
        end
    end
    self.rooms = self.rooms or {}
    for y = y1, y2 do
        for x = x1, x2 do
            if spec.room ~= false then self.rooms[x .. ":" .. y] = true end
        end
    end
    local function door(map, sideKey, fromX, fromY, dx, dy)
        for at, kind in pairs(map or {}) do
            if kind == "open" or kind == "door" then
                local cx, cy = fromX(at), fromY(at)
                self:take(cx, cy)
                self:take(cx + dx, cy + dy)
            end
        end
    end
    door(gaps.S, "S", function(at) return at end, function() return y2 + 1 end, 0, -1)
    door(gaps.N, "N", function(at) return at end, function() return y1 end, 0, -1)
    door(gaps.W, "W", function() return x1 end, function(at) return at end, 1, 0)
    door(gaps.E, "E", function() return x2 + 1 end, function(at) return at end, -1, 0)
    local keys = {}
    for index in pairs(nCells) do keys[index] = true end
    for index in pairs(wCells) do keys[index] = true end
    local order = {}
    for index in pairs(keys) do order[#order + 1] = index end
    table.sort(order)
    for _, index in ipairs(order) do
        local n, w = nCells[index], wCells[index]
        local at = n or w
        local nWall = n ~= nil and (n.kind == nil)
        local wWall = w ~= nil and (w.kind == nil)
        if nWall and wWall then
            self:row("tile", at.x, at.y, 0, set.nw, { edge = "NW" })
        else
            if n ~= nil then self:wallEdge(set, "N", n.x, n.y, n.kind) end
            if w ~= nil then self:wallEdge(set, "W", w.x, w.y, w.kind) end
        end
    end
    if spec.post ~= false and set.se ~= nil then
        self:row("tile", x2 + 1, y2 + 1, 0, set.se, { edge = "SE" })
    end
    self:grow(x1, y1)
    self:grow(x2 + 1, y2 + 1)
    return self
end

function Canvas:runN(x1, x2, y, family, gaps)
    local set = Templates.walls[family]
    if set == nil then
        self:fail("unknown wall family " .. tostring(family))
        return self
    end
    for x = x1, x2 do self:wallEdge(set, "N", x, y, Kit.gapKind(gaps, x)) end
    self:grow(x1, y)
    self:grow(x2, y)
    return self
end

function Canvas:runW(x, y1, y2, family, gaps)
    local set = Templates.walls[family]
    if set == nil then
        self:fail("unknown wall family " .. tostring(family))
        return self
    end
    for y = y1, y2 do self:wallEdge(set, "W", x, y, Kit.gapKind(gaps, y)) end
    self:grow(x, y1)
    self:grow(x, y2)
    return self
end

function Canvas:floorBox(x1, y1, x2, y2, piece)
    for y = y1, y2 do
        for x = x1, x2 do self:put(x, y, piece or "floor_oak") end
    end
    return self
end

function Canvas:stockAt(x, y, piece, store, draws)
    self:put(x, y, piece)
    return self:cell(x, y, store, draws)
end

function Canvas:row2(x, y, pieces, dx)
    for index, piece in ipairs(pieces) do
        if piece ~= false then self:put(x + (index - 1) * (dx or 1), y, piece) end
    end
    return self
end

return Kit
