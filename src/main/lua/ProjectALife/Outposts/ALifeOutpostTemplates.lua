require "ProjectALife/Core/ALifeLegacyIds"
require "ProjectALife/Outposts/ALifeBlueprints"
require "ProjectALife/Outposts/ALifeOutpostStamps"

ProjectALife = ProjectALife or {}

local Templates = {
    byId = {}, order = {}, problems = {}, flavours = {},
    metrics = { compiled = 0, rows = 0 },
}
ProjectALife.OutpostTemplates = Templates

Templates.formatVersion = 1
Templates.maxProblems = 40

Templates.pieces = {
    barrier = { { "tile", "fencing_01_100", solid = true } },
    barrier_b = { { "tile", "fencing_01_101", solid = true } },
    barrier_c = { { "tile", "fencing_01_102", solid = true } },
    barrier_d = { { "tile", "fencing_01_103", solid = true } },
    jersey_s = { { "tile", "street_decoration_01_28", solid = true } },
    jersey_e = { { "tile", "street_decoration_01_29", solid = true } },
    cone = { { "tile", "street_decoration_01_26" } },
    cone_b = { { "tile", "street_decoration_01_27" } },
    tires = { { "tile", "location_business_machinery_01_42", solid = true } },
    tires_b = { { "tile", "location_business_machinery_01_45", solid = true } },
    tire = { { "tile", "location_business_machinery_01_48", solid = true } },
    barrel_g = { { "tile", "location_military_generic_01_14", solid = true } },
    barrel_gb = { { "tile", "location_military_generic_01_15", solid = true } },
    barrel_l = { { "tile", "location_military_generic_01_6", solid = true } },
    burn_barrel = { { "tile", "industry_01_22", solid = true } },
    pallet = { { "tile", "construction_01_5" } },
    hay = { { "tile", "furniture_storage_02_16", solid = true } },
    hay_b = { { "tile", "furniture_storage_02_17", solid = true } },
    boulder = { { "tile", "boulders_53", solid = true } },
    boulder_b = { { "tile", "boulders_51", solid = true } },
    boulder_c = { { "tile", "boulders_46", solid = true } },
    sign_restricted = { { "tile", "location_military_generic_01_19" }, { "tile", "location_military_generic_01_20", dx = 1 } },
    sign_restricted_e = { { "tile", "location_military_generic_01_27" } },
    sign_army = { { "tile", "location_military_generic_01_16" } },
    sign_warning = { { "tile", "location_military_generic_01_21" } },
    sign_warning_e = { { "tile", "location_military_generic_01_29" } },
    sign_stop = { { "tile", "street_decoration_01_0" } },
    sign_stop_e = { { "tile", "street_decoration_01_1" } },
    skull_pole = { { "tile", "location_community_cemetary_01_22", solid = true } },
    skull_pole_b = { { "tile", "location_community_cemetary_01_23", solid = true } },
    skull_pole_c = { { "tile", "location_farm_accesories_01_36", solid = true } },
    flag = { { "tile", "location_military_knox_01_8" }, { "tile", "location_military_knox_01_9", dx = 1 },
        { "tile", "location_military_knox_01_10", dx = 2 } },
    flagpole = { { "tile", "street_decoration_01_16", solid = true } },
    target = { { "tile", "location_military_generic_01_68" } },
    target_b = { { "tile", "location_military_generic_01_70" } },

    wire_n = { { "tile", "fencing_01_88", edge = "N" } },
    wire_n2 = { { "tile", "fencing_01_89", edge = "N" } },
    wire_w = { { "tile", "fencing_01_90", edge = "W" } },
    wire_w2 = { { "tile", "fencing_01_91", edge = "W" } },
    wire_nw = { { "tile", "fencing_01_92", edge = "NW" } },
    plank_n = { { "tile", "fencing_01_114", edge = "N" } },
    plank_w = { { "tile", "fencing_01_112", edge = "W" } },
    lowwall_n = { { "tile", "walls_exterior_house_low_01_49", edge = "N" } },
    lowwall_w = { { "tile", "walls_exterior_house_low_01_48", edge = "W" } },
    lowwall_nw = { { "tile", "walls_exterior_house_low_01_50", edge = "NW" } },
    rail_n = { { "tile", "fixtures_railings_01_37", edge = "N" } },
    rail_w = { { "tile", "fixtures_railings_01_36", edge = "W" } },

    crate_mil = { { "container", "location_military_generic_01_0", solid = true } },
    crate_mil_b = { { "container", "location_military_generic_01_4", solid = true } },
    locker_mil = { { "container", "location_military_generic_01_22", solid = true } },
    locker_mil_e = { { "container", "location_military_generic_01_23", solid = true } },
    chest_s = { { "container", "furniture_storage_02_28", solid = true } },
    chest_e = { { "container", "furniture_storage_02_29", solid = true } },
    chest_n = { { "container", "furniture_storage_02_30", solid = true } },
    chest_w = { { "container", "furniture_storage_02_31", solid = true } },
    cabinet = { { "container", "location_business_office_generic_01_16", solid = true } },
    fridge = { { "container", "appliances_refrigeration_01_25", solid = true } },
    drawers_med = { { "container", "location_community_medical_01_37", solid = true } },
    crate_food = { { "container", "location_shop_greenes_01_35", solid = true } },
    cabinet_hw = { { "container", "location_business_machinery_01_33", solid = true } },

    table = { { "tile", "furniture_tables_low_01_16", solid = true } },
    table_w = { { "tile", "furniture_tables_high_01_50", solid = true },
        { "tile", "furniture_tables_high_01_51", dx = 1, solid = true } },
    chair_s = { { "tile", "furniture_seating_indoor_01_60" } },
    chair_e = { { "tile", "furniture_seating_indoor_01_61" } },
    chair_n = { { "tile", "furniture_seating_indoor_01_62" } },
    chair_w = { { "tile", "furniture_seating_indoor_01_63" } },
    stretcher = { { "tile", "furniture_bedding_01_56" } },
    stretcher_b = { { "tile", "furniture_bedding_01_57" } },
    bunk = { { "tile", "furniture_bedding_01_85" }, { "tile", "furniture_bedding_01_84", dy = 1 } },
    sickbed = { { "tile", "location_community_medical_01_73" }, { "tile", "location_community_medical_01_72", dy = 1 } },
    sleeping_bag = { { "tile", "camping_02_32" }, { "tile", "camping_02_33", dx = 1 } },
    sleeping_bag_b = { { "tile", "camping_02_16" }, { "tile", "camping_02_17", dx = 1 } },
    sleeping_bag_c = { { "tile", "camping_02_0" }, { "tile", "camping_02_1", dx = 1 } },
    tent_small = { { "tile", "camping_01_2", dx = -1 }, { "tile", "camping_01_3" } },
    logs = { { "tile", "camping_01_37" }, { "tile", "camping_01_36", dy = 1 } },
    campfire = { { "container", "camping_01_5", ctype = "campfire" } },
    bench_log = { { "tile", "crafted_02_56" } },
    stool = { { "tile", "location_restaurant_bar_01_26" } },
    workbench = { { "tile", "location_business_machinery_01_16", solid = true },
        { "tile", "location_business_machinery_01_17", dx = 1, solid = true } },
    drying_rack = { { "tile", "location_shop_generic_01_52", solid = true } },

    flood_e = { { "light", "lighting_outdoor_01_48" } },
    flood_s = { { "light", "lighting_outdoor_01_49" } },
    lamp_a = { { "light", "lighting_outdoor_01_9" } },
    lamp_b = { { "light", "lighting_outdoor_01_11" } },

    radio_ham = { { "radio", "appliances_com_01_8" } },
    radio_ham_b = { { "radio", "appliances_com_01_10" } },
    radio_makeshift = { { "radio", "appliances_com_01_56" } },
    generator = { { "generator", "" } },

    wreck_car = { { "vehicle", "", script = "Base.CarNormalBurnt", facing = "E" } },
    wreck_car_n = { { "vehicle", "", script = "Base.CarNormalBurnt", facing = "N" } },
    wreck_van = { { "vehicle", "", script = "Base.PickUpVanBurnt", facing = "E" } },
    wreck_van_n = { { "vehicle", "", script = "Base.PickUpVanBurnt", facing = "N" } },
    wreck_police = { { "vehicle", "", script = "Base.NormalCarBurntPolice", facing = "E" } },
    wreck_police_n = { { "vehicle", "", script = "Base.NormalCarBurntPolice", facing = "N" } },
    wreck_suv = { { "vehicle", "", script = "Base.SUVBurnt", facing = "N" } },
    truck_camo = { { "vehicle", "", script = "Base.PickUpTruck_Camo", facing = "N" } },
    truck_camo_e = { { "vehicle", "", script = "Base.PickUpTruck_Camo", facing = "E" } },
    cruiser = { { "vehicle", "", script = "Base.CarLightsPolice", facing = "E" } },
    cruiser_n = { { "vehicle", "", script = "Base.CarLightsPolice", facing = "N" } },
    pickup = { { "vehicle", "", script = "Base.PickUpTruck", facing = "N" } },
    stepvan = { { "vehicle", "", script = "Base.StepVan", facing = "N" } },
    wagon = { { "vehicle", "", script = "Base.CarStationWagon", facing = "E" } },
    ambulance_wreck = { { "vehicle", "", script = "Base.AmbulanceBurnt", facing = "N" } },

    deck = { { "floor", "floors_interior_tilesandwood_01_18" } },
    litter_a = { { "tile", "d_trash_1_0" } },
    litter_b = { { "tile", "d_trash_1_8" } },
    litter_c = { { "tile", "d_trash_1_9" } },
    litter_d = { { "tile", "d_trash_1_24" } },
    litter_e = { { "tile", "d_trash_1_14" } },
    litter_f = { { "tile", "d_trash_1_17" } },
}

Templates.programs = {
    static_guard = { { from = 0, to = 24, act = "guard" } },
    static_sniper = { { from = 0, to = 24, act = "sniper" } },
    watch_night = {
        { from = 20, to = 24, act = "guard" }, { from = 0, to = 2, act = "patrol" }, { from = 2, to = 4, act = "guard" },
        { from = 4, to = 5, act = "rest", at = "fire" }, { from = 5, to = 6, act = "mess", at = "mess" },
        { from = 6, to = 8, act = "work", at = "work" }, { from = 8, to = 16, act = "sleep", at = "bunk" },
        { from = 16, to = 18, act = "work", at = "work" }, { from = 18, to = 19, act = "mess", at = "mess" },
        { from = 19, to = 20, act = "rest", at = "fire" },
    },
    watch_dawn = {
        { from = 4, to = 8, act = "guard" }, { from = 8, to = 11, act = "patrol" }, { from = 11, to = 12, act = "guard" },
        { from = 12, to = 13, act = "mess", at = "mess" }, { from = 13, to = 15, act = "work", at = "work" },
        { from = 15, to = 20, act = "rest", at = "fire" }, { from = 20, to = 24, act = "sleep", at = "bunk" },
        { from = 0, to = 4, act = "sleep", at = "bunk" },
    },
    watch_day = {
        { from = 12, to = 16, act = "guard" }, { from = 16, to = 18, act = "patrol" }, { from = 18, to = 20, act = "guard" },
        { from = 20, to = 21, act = "mess", at = "mess" }, { from = 21, to = 24, act = "rest", at = "fire" },
        { from = 0, to = 8, act = "sleep", at = "bunk" }, { from = 8, to = 11, act = "work", at = "work" },
        { from = 11, to = 12, act = "mess", at = "mess" },
    },
    cook = {
        { from = 6, to = 9, act = "cook", at = "fire" }, { from = 9, to = 12, act = "work", at = "work" },
        { from = 12, to = 14, act = "cook", at = "fire" }, { from = 14, to = 17, act = "guard" },
        { from = 17, to = 20, act = "cook", at = "fire" }, { from = 20, to = 23, act = "rest", at = "fire" },
        { from = 23, to = 6, act = "sleep", at = "bunk" },
    },
    radio_op = {
        { from = 6, to = 12, act = "radio", at = "radio" }, { from = 12, to = 13, act = "mess", at = "mess" },
        { from = 13, to = 22, act = "radio", at = "radio" }, { from = 22, to = 6, act = "sleep", at = "bunk" },
    },
    farmer = {
        { from = 6, to = 12, act = "farm", at = "field" }, { from = 12, to = 13, act = "mess", at = "mess" },
        { from = 13, to = 18, act = "farm", at = "field" }, { from = 18, to = 21, act = "rest", at = "fire" },
        { from = 21, to = 6, act = "sleep", at = "bunk" },
    },
    trader = {
        { from = 8, to = 12, act = "guard" }, { from = 12, to = 13, act = "mess", at = "mess" },
        { from = 13, to = 18, act = "guard" }, { from = 18, to = 21, act = "rest", at = "fire" },
        { from = 21, to = 8, act = "sleep", at = "bunk" },
    },
}

Templates.pools = {
    brigand = { blocs = { raider = true, crime = true, gang = true, club = true, prison = true }, hostile = true },
    military = { blocs = { military = true, elite = true }, state = true },
    law = { blocs = { law = true }, state = true },
    settler = { blocs = { family = true, civilian = true, worker = true, rescue = true }, peaceful = true },
    trader = { blocs = { federation = true, civilian = true, worker = true }, peaceful = true },
    scavenger = { blocs = { raider = true, crime = true, worker = true, gang = true, civilian = true } },
}

Templates.postRoles = { guard = true, sniper = true, patrol = true, radio = true, sit = true, cook = true,
    work = true, farm = true, sleep = true, mess = true }

Templates.acts = { guard = true, sniper = true, patrol = true, rest = true, sleep = true, mess = true,
    cook = true, work = true, radio = true, farm = true }

Templates.stores = { munitions = true, rations = true, medicine = true, hardware = true,
    scrap = true, contraband = true, fuel = true, tradegoods = true }

Templates.canvasMeta = {}
Templates.canvasMeta.__index = Templates.canvasMeta
local Canvas = Templates.canvasMeta

function Templates.newCanvas(spec, flavour)
    local canvas = { spec = spec, flavour = flavour or 1, rows = {}, posts = {}, spots = {}, loot = {},
        gate = nil, lane = nil, minX = 0, maxX = 0, minY = 0, maxY = 0, problems = {}, occ = {}, sol = {} }
    return setmetatable(canvas, Canvas)
end

function Canvas:fail(what)
    if #self.problems < Templates.maxProblems then self.problems[#self.problems + 1] = what end
end

function Canvas:grow(x, y)
    if x < self.minX then self.minX = x end
    if x > self.maxX then self.maxX = x end
    if y < self.minY then self.minY = y end
    if y > self.maxY then self.maxY = y end
end

function Canvas:row(op, x, y, z, sprite, extra)
    local row = { op = op, dx = x, dy = y, dz = z, sprite = sprite }
    if type(extra) == "table" then
        for key, value in pairs(extra) do
            if type(key) == "string" and key ~= "dx" and key ~= "dy" then row[key] = value end
        end
    end
    self.rows[#self.rows + 1] = row
    self:grow(x, y)
    self:occupy(row)
    return row
end

function Canvas:take(x, y, solid)
    self.occ[x .. ":" .. y] = true
    if solid then self.sol[x .. ":" .. y] = true end
end

function Canvas:solidAround(x, y)
    local sol = self.sol
    return sol[x .. ":" .. y] or sol[(x - 1) .. ":" .. y] or sol[(x + 1) .. ":" .. y]
        or sol[x .. ":" .. (y - 1)] or sol[x .. ":" .. (y + 1)]
end

function Canvas:isFree(x, y)
    return not self.occ[x .. ":" .. y]
end

function Canvas:occupy(row)
    if row.dz ~= 0 or row.op == "floor" or row.op == "items" or row.edge ~= nil then return end
    local sprite = row.sprite or ""
    if string.sub(sprite, 1, 2) == "d_" or string.sub(sprite, 1, 6) == "floors" or string.sub(sprite, 1, 6) == "blends" then return end
    if row.op == "vehicle" then
        for ox = -1, 1 do
            for oy = -2, 2 do self:take(row.dx + ox, row.dy + oy, true) end
        end
        return
    end
    self:take(row.dx, row.dy, row.solid == true or row.op == "container" or row.op == "generator")
end

function Canvas:reserve(x1, y1, x2, y2)
    for y = y1, y2 do
        for x = x1, x2 do self:take(x, y) end
    end
    return self
end

function Canvas:findFree(x, y, radius)
    for ring = 0, radius or 3 do
        for dy = -ring, ring do
            for dx = -ring, ring do
                if (dx == -ring or dx == ring or dy == -ring or dy == ring) and self:isFree(x + dx, y + dy) then
                    return x + dx, y + dy
                end
            end
        end
    end
    return nil
end

function Canvas:findBlock(x, y, w, h, ox, radius)
    for ring = 0, radius or 3 do
        for dy = -ring, ring do
            for dx = -ring, ring do
                if dx == -ring or dx == ring or dy == -ring or dy == ring then
                    local free = true
                    for bx = 0, w - 1 do
                        for by = 0, h - 1 do
                            if not self:isFree(x + dx + ox + bx, y + dy + by) then free = false end
                        end
                    end
                    if free then return x + dx, y + dy end
                end
            end
        end
    end
    return nil
end

function Canvas:nearBlock(x, y, piece, w, h, ox, radius)
    local fx, fy = self:findBlock(x, y, w, h, ox, radius)
    if fx == nil then
        self:fail("no free " .. w .. "x" .. h .. " block near " .. x .. "," .. y .. " for " .. tostring(piece))
        return nil
    end
    self:put(fx, fy, piece)
    return fx, fy
end

function Canvas:corners(x, y)
    local sol = self.sol
    for _, step in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local nx, ny = x + step[1], y + step[2]
        if not sol[nx .. ":" .. ny] then
            local open = 0
            for _, hop in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local mx, my = nx + hop[1], ny + hop[2]
                if not (mx == x and my == y) and not sol[mx .. ":" .. my] then open = open + 1 end
            end
            if open < 2 then return true end
        end
    end
    return false
end

function Canvas:scatterPut(x, y, piece)
    local rows = Templates.pieces[piece]
    local solid = type(rows) == "table" and rows[1] ~= nil and rows[1].solid == true
    for ring = 0, 1 do
        for dy = -ring, ring do
            for dx = -ring, ring do
                local cx, cy = x + dx, y + dy
                if (dx == -ring or dx == ring or dy == -ring or dy == ring) and self:isFree(cx, cy)
                        and not (self.rooms ~= nil and self.rooms[cx .. ":" .. cy])
                        and not (solid and (self:solidAround(cx, cy) or self:corners(cx, cy))) then
                    self:put(cx, cy, piece)
                    return true
                end
            end
        end
    end
    return false
end

function Templates.extent(piece)
    local rows = type(piece) == "string" and Templates.pieces[piece] or piece
    local x1, x2, y1, y2 = 0, 0, 0, 0
    if type(rows) ~= "table" then return 1, 1, 0, 0 end
    for _, part in ipairs(rows) do
        local dx, dy = part.dx or 0, part.dy or 0
        if dx < x1 then x1 = dx end
        if dx > x2 then x2 = dx end
        if dy < y1 then y1 = dy end
        if dy > y2 then y2 = dy end
    end
    return x2 - x1 + 1, y2 - y1 + 1, x1, y1
end

function Canvas:nearPut(x, y, piece, radius)
    local w, h, ox, oy = Templates.extent(piece)
    if w > 1 or h > 1 then
        for ring = 0, radius or 3 do
            for dy = -ring, ring do
                for dx = -ring, ring do
                    if dx == -ring or dx == ring or dy == -ring or dy == ring then
                        local free = true
                        for bx = 0, w - 1 do
                            for by = 0, h - 1 do
                                if not self:isFree(x + dx + ox + bx, y + dy + oy + by) then free = false end
                            end
                        end
                        if free then
                            self:put(x + dx, y + dy, piece)
                            return x + dx, y + dy
                        end
                    end
                end
            end
        end
        self:fail("no free " .. w .. "x" .. h .. " block near " .. x .. "," .. y .. " for " .. tostring(piece))
        return nil
    end
    local fx, fy = self:findFree(x, y, radius)
    if fx == nil then
        self:fail("no free tile near " .. x .. "," .. y .. " for " .. tostring(piece))
        return nil
    end
    self:put(fx, fy, piece)
    return fx, fy
end

function Canvas:nearSpot(name, x, y, radius)
    local fx, fy = self:findFree(x, y, radius)
    if fx == nil then
        self:fail("no free tile near " .. x .. "," .. y .. " for spot " .. name)
        return nil
    end
    self:spot(name, fx, fy)
    return fx, fy
end

function Canvas:ringSpots(name, x, y, count, radius)
    local placed = 0
    for ring = 1, radius or 3 do
        for dy = -ring, ring do
            for dx = -ring, ring do
                if placed < count and (dx == -ring or dx == ring or dy == -ring or dy == ring)
                        and self:isFree(x + dx, y + dy) then
                    self:spot(name, x + dx, y + dy)
                    placed = placed + 1
                end
            end
        end
    end
    if placed < count then self:fail("only " .. placed .. " of " .. count .. " free tiles for spot " .. name) end
    return self
end

function Canvas:put(x, y, piece, z)
    local rows = type(piece) == "string" and Templates.pieces[piece] or piece
    if type(rows) ~= "table" then
        self:fail("unknown piece " .. tostring(piece))
        return self
    end
    for _, part in ipairs(rows) do
        local op = part[1]
        local sprite = part[2]
        local row = self:row(op, x + (part.dx or 0), y + (part.dy or 0), z or part.dz or 0, sprite, part)
        row.piece = type(piece) == "string" and piece or nil
    end
    return self
end

function Canvas:rect(x1, y1, x2, y2, piece, z)
    for y = y1, y2 do
        for x = x1, x2 do self:put(x, y, piece, z) end
    end
    return self
end

function Canvas:frame(x1, y1, x2, y2, piece, z)
    for x = x1, x2 do
        self:put(x, y1, piece, z)
        if y2 ~= y1 then self:put(x, y2, piece, z) end
    end
    for y = y1 + 1, y2 - 1 do
        self:put(x1, y, piece, z)
        if x2 ~= x1 then self:put(x2, y, piece, z) end
    end
    return self
end

function Canvas:hline(x1, x2, y, piece, skip, step)
    for x = x1, x2, step or 1 do
        if skip == nil or not skip[x] then self:put(x, y, piece) end
    end
    return self
end

function Canvas:vline(x, y1, y2, piece, skip, step)
    for y = y1, y2, step or 1 do
        if skip == nil or not skip[y] then self:put(x, y, piece) end
    end
    return self
end

function Canvas:stamp(name, x, y)
    local stamp = ProjectALife.OutpostStamps[name]
    if stamp == nil then
        self:fail("unknown stamp " .. tostring(name))
        return self
    end
    for _, part in ipairs(stamp.rows) do
        local row = self:row(part[1], x + part[2], y + part[3], part[4], part[5], part)
        row.stamp = name
    end
    self:grow(x + stamp.w - 1, y + stamp.h - 1)
    self:reserve(x, y, x + stamp.w - 1, y + stamp.h - 1)
    return self
end

function Canvas:cell(x, y, store, draws)
    self.loot[#self.loot + 1] = { x = x, y = y, store = store, draws = draws }
    return self
end

function Canvas:stock(x, y, piece, store, draws)
    self:put(x, y, piece)
    return self:cell(x, y, store, draws)
end

function Canvas:spot(name, x, y)
    local pool = self.spots[name]
    if pool == nil then
        pool = {}
        self.spots[name] = pool
    end
    pool[#pool + 1] = { x = x, y = y }
    self:grow(x, y)
    self:take(x, y)
    return self
end

function Canvas:post(x, y, role, spec)
    spec = spec or {}
    if spec.exact ~= true and not self:isFree(x, y) then
        local fx, fy = self:findFree(x, y, 2)
        if fx ~= nil then x, y = fx, fy end
    end
    self:take(x, y)
    local post = { x = x, y = y, role = role, conduct = spec.conduct, face = spec.face, route = spec.route,
        program = spec.program, name = spec.name, z = spec.z }
    self.posts[#self.posts + 1] = post
    self:grow(x, y)
    return self
end

function Canvas:gateAt(x, y, width)
    self.gate = { x = x, y = y, w = width or 1 }
    self:reserve(x, y - 1, x + (width or 1) - 1, y + 1)
    return self
end

function Canvas:laneAt(x1, x2, y)
    self.lane = { x1 = x1, x2 = x2, y = y }
    return self
end

function Templates.windowSlots(entry)
    local slots = {}
    local from = math.floor((tonumber(entry.from) or 0) * 4)
    local length = math.floor(((tonumber(entry.to) or 0) - (tonumber(entry.from) or 0)) % 24 * 4)
    if length == 0 then length = 96 end
    for step = 0, length - 1 do slots[(from + step) % 96] = true end
    return slots
end

function Templates.pickSpot(canvas, taken, name, slots, start)
    local pool = canvas.spots[name]
    if pool == nil or #pool == 0 then return nil end
    taken[name] = taken[name] or {}
    for offset = 0, #pool - 1 do
        local index = (start - 1 + offset) % #pool + 1
        local used = taken[name][index]
        local free = true
        if used ~= nil then
            for slot in pairs(slots) do
                if used[slot] then free = false break end
            end
        end
        if free then
            taken[name][index] = used or {}
            for slot in pairs(slots) do taken[name][index][slot] = true end
            return pool[index]
        end
    end
    return pool[(start - 1) % #pool + 1]
end

function Templates.resolveShifts(canvas, post, ordinal, taken)
    local program = post.program
    if type(program) == "string" then program = Templates.programs[program] end
    if type(program) ~= "table" then return nil end
    local shifts = {}
    for _, row in ipairs(program) do
        local entry = { from = row.from, to = row.to, act = row.act }
        if row.at ~= nil then
            entry.at = Templates.pickSpot(canvas, taken, row.at, Templates.windowSlots(row), ordinal)
            if entry.at == nil then
                canvas:fail("program " .. tostring(post.program) .. " needs spot " .. tostring(row.at))
            end
        end
        shifts[#shifts + 1] = entry
    end
    return shifts
end

function Templates.validateDef(def)
    local problems = {}
    local function fail(what)
        if #problems < Templates.maxProblems then problems[#problems + 1] = what end
    end
    if type(def) ~= "table" then return { "template is not a table" } end
    if type(def.id) ~= "string" or def.id == "" then fail("no id") end
    if Templates.pools[def.family] == nil then fail("unknown family " .. tostring(def.family)) end
    if type(def.label) ~= "string" then fail("no label") end
    if type(def.size) ~= "string" then fail("no size") end
    if type(def.flavours) ~= "number" or def.flavours < 1 then fail("no flavour count") end
    if type(def.lifetime) ~= "table" or type(def.garrison) ~= "table" then fail("no lifetime or garrison") end
    if type(def.build) ~= "function" then fail("no build function") end
    return problems
end

function Templates.define(def)
    local problems = Templates.validateDef(def)
    if #problems > 0 then
        Templates.problems[#Templates.problems + 1] = { id = tostring(def and def.id), problems = problems }
        return nil
    end
    if Templates.defs == nil then Templates.defs = {} end
    if Templates.baseOf == nil then Templates.baseOf = {} end
    if Templates.compiled == nil then Templates.compiled = {} end
    local ids = {}
    for flavour = 1, def.flavours do
        local id = def.id .. "_f" .. flavour
        ids[#ids + 1] = id
        Templates.baseOf[id] = def.id
    end
    Templates.flavours[def.id] = ids
    Templates.defs[def.id] = def
    Templates.order[#Templates.order + 1] = def.id
    return def
end

function Templates.compileFlavour(def, flavour)
    local canvas = Templates.newCanvas(def, flavour)
    def.build(canvas, flavour)
    local id = def.id .. "_f" .. flavour
    local posts = {}
    local taken = {}
    for _, post in ipairs(canvas.posts) do
        posts[#posts + 1] = {
            x = post.x, y = post.y, z = post.z, role = post.role, conduct = post.conduct, face = post.face,
            route = post.route, name = post.name, shifts = Templates.resolveShifts(canvas, post, #posts + 1, taken),
        }
    end
    local rows = canvas.rows
    local ok, why = ProjectALife.Blueprints.validate({ format = 1, id = id,
        anchor = { x = 0, y = 0, z = 0 }, rows = rows })
    if not ok then
        for _, item in ipairs(why) do canvas:fail(item) end
    end
    if #canvas.problems > 0 then
        Templates.problems[#Templates.problems + 1] = { id = id, problems = canvas.problems }
        return nil
    end
    local halfX = math.max(math.abs(canvas.minX), math.abs(canvas.maxX))
    local halfY = math.max(math.abs(canvas.minY), math.abs(canvas.maxY))
    local margin = tonumber(def.margin) or 3
    local record = {
        id = id, base = def.id, flavour = flavour, family = def.family, size = def.size,
        label = def.label, rows = rows, posts = posts, spots = canvas.spots, loot = canvas.loot,
        gate = canvas.gate, lane = canvas.lane,
        bounds = { x1 = canvas.minX, x2 = canvas.maxX, y1 = canvas.minY, y2 = canvas.maxY },
        footprint = { w = (halfX + margin) * 2 + 1, h = (halfY + margin) * 2 + 1 },
    }
    ProjectALife.Blueprints.add({ format = 1, id = id, revision = 1, label = def.label,
        anchor = { x = 0, y = 0, z = 0 }, rows = rows, footprint = record.footprint })
    Templates.byId[id] = record
    Templates.metrics.compiled = Templates.metrics.compiled + 1
    Templates.metrics.rows = Templates.metrics.rows + #rows
    return record
end

function Templates.compile(baseId)
    local def = Templates.def(baseId)
    if def == nil then return false end
    if Templates.compiled[baseId] ~= nil then return Templates.compiled[baseId] end
    local good = true
    for flavour = 1, def.flavours do
        if Templates.compileFlavour(def, flavour) == nil then good = false end
    end
    Templates.compiled[baseId] = good
    return good
end

function Templates.compileAll()
    for _, baseId in ipairs(Templates.order) do Templates.compile(baseId) end
    return #Templates.problems == 0
end

function Templates.alias(id)
    local legacy = ProjectALife.LegacyIds
    if legacy == nil then return id end
    return legacy.map(id)
end

function Templates.get(id)
    id = Templates.alias(tostring(id or ""))
    local record = Templates.byId[id]
    if record == nil and Templates.baseOf ~= nil and Templates.baseOf[id] ~= nil then
        Templates.compile(Templates.baseOf[id])
        record = Templates.byId[id]
    end
    return record
end

function Templates.generation()
    local experiments = ProjectALife.Experiments
    if experiments == nil or type(experiments.enabled) ~= "function" then return 2 end
    return experiments.enabled("outposts2_redesign") == true and 2 or 1
end

function Templates.inRotation(def)
    if type(def) ~= "table" then return false end
    return (tonumber(def.gen) or 1) == Templates.generation()
end

function Templates.def(id)
    return Templates.defs ~= nil and Templates.defs[Templates.alias(tostring(id or ""))] or nil
end

function Templates.pickFlavour(baseId, unit)
    local list = Templates.flavours[Templates.alias(tostring(baseId or ""))]
    if type(list) ~= "table" or #list == 0 then return nil end
    local index = 1 + math.floor((tonumber(unit) or 0) * #list) % #list
    return list[index]
end

function Templates.footprintOf(baseId)
    local list = Templates.flavours[Templates.alias(tostring(baseId or ""))]
    local w, h = 0, 0
    for _, id in ipairs(list or {}) do
        local record = Templates.get(id)
        if record ~= nil then
            if record.footprint.w > w then w = record.footprint.w end
            if record.footprint.h > h then h = record.footprint.h end
        end
    end
    return w, h
end

function Templates.planOptions(id, origin)
    local record = Templates.get(id)
    if record == nil then return nil end
    return { origin = origin, posts = record.posts, loot = record.loot }
end

function Templates.poolAllows(family, bloc, hostile, survivorsOn)
    local pool = Templates.pools[family]
    if pool == nil then return false end
    if bloc == nil or pool.blocs[tostring(bloc)] ~= true then return false end
    if pool.hostile == true and hostile ~= true then return false end
    if pool.peaceful == true and hostile == true then return false end
    if hostile ~= true and pool.state ~= true and survivorsOn ~= true then return false end
    return true
end

function Templates.holds(faction, preset, rules)
    if type(faction) ~= "table" or type(preset) ~= "table" or type(rules) ~= "table" then return false end
    if type(faction.general) == "table" and faction.general.checkpoint == true then return false end
    local own = type(rules.fallbackBloc) == "function" and rules.fallbackBloc(faction) or nil
    return Templates.poolAllows(preset.family, own or rules.blocOf(faction), rules.hostile(faction) == true,
        rules.survivorOutposts() == true)
end

function Templates.crewCount(baseId)
    local def = Templates.def(baseId)
    if def == nil then return 0 end
    return tonumber(def.garrison.max) or 0
end

return Templates
