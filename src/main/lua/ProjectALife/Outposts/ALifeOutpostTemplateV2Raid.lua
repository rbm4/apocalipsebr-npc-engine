require "ProjectALife/Outposts/ALifeOutpostKit"
require "ProjectALife/Outposts/ALifeOutpostTemplateData"

ProjectALife = ProjectALife or {}

local Templates = ProjectALife.OutpostTemplates
local H = Templates.layout
local R = {}
Templates.raidKit = R

function R.openAll(x1, x2)
    local map = {}
    for x = x1, x2 do map[x] = "open" end
    return map
end

function R.shed(c, x1, y1, x2, y2, doorX, family)
    c:box(x1, y1, x2, y2, family or "plate", { gaps = { S = { [doorX] = "open" } } })
    c:floorBox(x1, y1, x2, y2, "floor_yard")
end

function R.chain(c, f, cfg)
    local half, front = cfg.half, cfg.front
    H.gateLine(c, front, -half, half, 0, 1, "barrier", "barrier_b")
    if cfg.second then H.gateLine(c, front - 3, -half, half, -4, -3, "barrier_b", "barrier") end
    c:gateAt(0, front, 2)
    c:laneAt(-half, half, front)
    c:put(-half - 4, front - 1, f == 1 and "wreck_van" or "wreck_car")
    c:put(half + 4, front, f == 1 and "wreck_car_n" or "wreck_van_n")
    c:put(-2, front + 2, "cone")
    c:put(3, front + 2, "cone_b")
    c:put(-half - 1, front, "flood_s")
    c:put(half + 1, front, "flood_s")
    c:put(-half - 1, front + 1, "skull_pole")
    c:put(half + 1, front + 1, f == 1 and "skull_pole_b" or "skull_pole_c")
    c:put(half, front - 2, "tires")
    c:put(-half, front - 2, "tires_b")
    c:put(half + 1, front - 5, "boulder")
    local bx1 = f == 1 and 3 or -7
    local by1, by2 = front - (cfg.second and 8 or 6), front - (cfg.second and 5 or 3)
    c:box(bx1, by1, bx1 + 4, by2, "plate", { gaps = { S = { [f == 1 and bx1 + 1 or bx1 + 3] = "open" } } })
    c:floorBox(bx1, by1, bx1 + 4, by2, "floor_yard")
    c:put(bx1 + 1, by1, "table_oak")
    c:put(bx1 + 1, by1 + 1, "chair_n")
    H.stock(c, bx1 + 4, by1, "chest_s", "contraband", 3)
    H.stock(c, bx1 + 4, by2, "crate_food", "rations", 2)
    if cfg.hut then
        c:put(bx1 + 2, by1, "radio_makeshift")
        c:spot("radio", bx1 + 2, by1 + 1)
    end
    H.put(c, -3, front - 2, "burn_barrel")
    H.put(c, -4, front - 2, "burn_barrel")
    local base = front - (cfg.second and 11 or 8)
    for index = 0, cfg.tents - 1 do H.tent(c, -8 + index * 4, base - 2) end
    H.fire(c, -1, base)
    c:runN(-half - 2, half + 2, base - 5, "plate")
    if cfg.fort then
        c:box(-12, base - 7, 12, base + 4, "plate", { gaps = { S = R.openAll(-12, 12) }, post = false, room = false })
        c:put(11, base - 6, "wreck_suv")
        H.stock(c, 10, base + 1, "crate_mil", "munitions", 4)
        H.stock(c, 9, base + 1, "crate_mil_b", "munitions", 3)
        H.put(c, -10, base + 2, "barrel_g")
    end
    H.stock(c, 6, base, "chest_n", "scrap", 2)
    H.deck(c, -3, base - 1, 1, base + 1)
    H.scatter(c, -half - 2, base - 3, half + 2, front + 4, 10 + cfg.crew * 2, f)
    H.bags(c, -8, base + 2, cfg.crew, f, 4)
    H.fireSpots(c, -1, base)
    H.spots(c, "mess", { { -1, front - 3 }, { 0, front - 3 }, { 1, front - 3 }, { 2, front - 3 }, { -2, front - 3 } })
    H.spots(c, "work", { { 4, front - 2 }, { 5, front - 2 }, { 6, front - 2 }, { 7, front - 2 }, { 3, front - 2 } })
    local gy = front - 1
    H.crew(c, cfg.crew, {
        H.guard(-2, gy, "watch_day"), H.guard(3, gy, "watch_night"),
        H.guard(-half + 1, gy, "watch_dawn"), H.sniper(half + 2, front - 5),
        H.patrol(0, base + 3, "watch_dawn"), H.cook(2, base + 2, { x = -1, y = base }),
        H.radio(bx1 + 3, by1 + 1, { x = bx1 + 2, y = by1 }),
        H.guard(half - 2, gy, "watch_night"), H.guard(-half + 3, front - 2, "watch_day"),
    })
end

Templates.define({
    id = "brigand_chain_s", family = "brigand", size = "S", label = "Chain gate", flavours = 2, gen = 2, succeeds = "brigand_toll_s",
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 3, max = 3 }, minDay = 2,
    siting = { road = "near" }, weight = 3, radio = false,
    seats = { "fortified_field_base", "forest_camp", "supply_depot" },
    build = function(c, f) R.chain(c, f, { half = 5, front = 3, tents = 1, crew = 3 }) end,
})

Templates.define({
    id = "brigand_chain_m", family = "brigand", size = "M", label = "Chain gate with booth", flavours = 2, gen = 2, succeeds = "brigand_toll_m",
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 7, max = 7 }, minDay = 5,
    siting = { road = "near" }, weight = 3, radio = true,
    seats = { "fortified_field_base", "forest_camp", "supply_depot", "alexandria" },
    build = function(c, f) R.chain(c, f, { half = 7, front = 5, second = true, tents = 2, crew = 7, hut = true }) end,
})

Templates.define({
    id = "brigand_chain_l", family = "brigand", size = "L", label = "Chain fort", flavours = 2, gen = 2, succeeds = "brigand_toll_l",
    lifetime = { minHours = 144, maxHours = 288 }, garrison = { min = 9, max = 9 }, minDay = 14,
    siting = { road = "near" }, weight = 1, radio = true,
    seats = { "fortified_field_base", "alexandria", "supply_depot" },
    build = function(c, f)
        c:put(-15, 3, "wreck_suv")
        c:put(15, 4, "wreck_police_n")
        R.chain(c, f, { half = 9, front = 7, second = true, tents = 3, crew = 9, hut = true, fort = true })
    end,
})

function R.tarp(c, f, cfg)
    local hx, top, bottom = cfg.hx, cfg.top, cfg.bottom
    c:box(-hx, top, hx, bottom, "plate", { gaps = { S = R.openAll(-hx, hx) }, post = false, room = false })
    c:put(-hx - 4, bottom + 2, f == 1 and "wreck_van" or "wreck_car")
    c:put(hx + 4, bottom + 1, f == 1 and "wreck_car_n" or "wreck_suv")
    c:put(-3, bottom + 3, "cone")
    c:put(3, bottom + 3, "cone_b")
    c:put(-hx - 1, bottom, "flood_s")
    c:put(hx + 2, bottom, "flood_s")
    c:put(-2, bottom + 2, "skull_pole")
    c:put(2, bottom + 2, f == 1 and "skull_pole_c" or "skull_pole_b")
    local fy = cfg.fireY
    H.fire(c, 0, fy)
    if cfg.shed then
        local s = cfg.shed
        c:box(s[1], s[2], s[3], s[4], "wood", { gaps = { S = { [s[1] + 1] = "door" }, E = { [s[2] + 1] = "window" } } })
        c:floorBox(s[1], s[2], s[3], s[4], "floor_oak")
        c:put(s[1], s[2], "bed")
        c:spot("bunk", s[1], s[2])
        c:put(s[1] + 1, s[2], "bed")
        c:spot("bunk", s[1] + 1, s[2])
        c:stockAt(s[3], s[2], "chest_s", "contraband", 3)
        c:stockAt(s[3] - 1, s[2], "chest_w", "munitions", 2)
        c:stockAt(s[3], s[4], "crate_food", "rations", 2)
    else
        H.stock(c, hx - 1, top + 1, "chest_s", "contraband", 3)
        H.stock(c, hx - 2, top + 1, "chest_w", "munitions", 2)
        H.stock(c, hx - 1, top + 3, "crate_food", "rations", 2)
    end
    for index = 0, cfg.tents - 1 do H.tent(c, -hx + 3 + index * 4, top + 2) end
    c:nearPut(hx - 4, top + 5, "workbench", 2)
    c:put(-hx + 2, bottom - 1, "burn_barrel")
    c:put(hx - 2, bottom - 1, "burn_barrel")
    H.deck(c, -2, fy - 1, 2, fy + 1)
    H.scatter(c, -hx - 2, top - 1, hx + 2, bottom + 4, 8 + cfg.crew * 2, f)
    H.bags(c, -hx + 2, top + 5, cfg.crew - (cfg.shed and 2 or 0), f, 4)
    H.fireSpots(c, 0, fy)
    H.spots(c, "mess", { { 3, fy }, { 3, fy + 1 }, { 4, fy }, { 4, fy + 1 }, { 3, fy - 1 } })
    H.spots(c, "work", { { hx - 4, top + 3 }, { hx - 5, top + 3 }, { hx - 6, top + 3 }, { hx - 3, top + 3 }, { hx - 7, top + 3 } })
    local gy = bottom + 1
    H.crew(c, cfg.crew, {
        H.guard(-hx + 2, gy, "watch_day"), H.guard(hx - 2, gy, "watch_night"), H.guard(0, top + 5, "watch_dawn"),
        H.cook(2, fy + 1, { x = 0, y = fy }), H.sniper(hx + 3, bottom - 2), H.patrol(-2, fy + 3, "watch_dawn"),
        H.guard(-3, gy, "watch_day", "gunner"), H.guard(3, gy, "watch_night"),
    })
end

Templates.define({
    id = "brigand_tarp_s", family = "brigand", size = "S", label = "Plate-wall camp", flavours = 2, gen = 2, succeeds = "brigand_camp_s",
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 4, max = 4 }, minDay = 3,
    weight = 3, radio = false, seats = { "fortified_field_base", "forest_camp", "supply_depot" },
    build = function(c, f) R.tarp(c, f, { hx = 6, top = -6, bottom = 2, fireY = -1, tents = 2, crew = 4 }) end,
})

Templates.define({
    id = "brigand_tarp_m", family = "brigand", size = "M", label = "Plate-wall stronghold", flavours = 2, gen = 2, succeeds = "brigand_camp_m",
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 7, max = 7 }, minDay = 9,
    weight = 2, radio = false, seats = { "fortified_field_base", "alexandria", "supply_depot", "forest_camp" },
    build = function(c, f) R.tarp(c, f, { hx = 10, top = -9, bottom = 3, fireY = -2, tents = 3, crew = 7, shed = { 5, -8, 9, -4 } }) end,
})

function R.nest(c, x1, y1, x2, y2)
    c:box(x1, y1, x2, y2, "stone", { gaps = { S = R.openAll(x1, x2) }, post = false, room = false })
end

function R.ambush(c, f, cfg)
    local hx = cfg.hx
    R.nest(c, -hx, -2, -hx + 4, 0)
    R.nest(c, hx - 4, -2, hx, 0)
    if cfg.third then R.nest(c, -2, -8, 2, -6) end
    c:put(-1, 3, f == 1 and "wreck_car" or "wreck_van")
    c:put(5, 4, f == 1 and "wreck_van_n" or "wreck_car_n")
    c:put(-6, 5, "tires")
    c:put(7, 6, "tires_b")
    c:put(-9, 4, "boulder_c")
    c:put(9, 3, "boulder")
    c:put(0, 7, "skull_pole")
    local fy = -5 - (cfg.third and 8 or 0)
    H.fire(c, 0, fy)
    for index = 0, cfg.tents - 1 do H.tent(c, -hx + 2 + index * 5, fy - 4) end
    H.stock(c, hx - 2, fy, "chest_n", "contraband", 3)
    H.stock(c, hx - 3, fy, "chest_n", "munitions", 2)
    if cfg.extra then
        H.stock(c, hx - 5, fy, "crate_mil", "munitions", 3)
        H.stock(c, -hx + 2, fy, "chest_w", "scrap", 2)
        c:put(-hx - 3, -1, "wreck_suv")
    end
    H.scatter(c, -hx - 2, fy - 4, hx + 2, 6, 8 + cfg.crew * 2, f,
        { "boulder_c", "litter_a", "tire", "litter_d", "boulder", "litter_b", "pallet" })
    H.bags(c, -hx + 1, fy - 2, cfg.crew, f, 4)
    H.fireSpots(c, 0, fy)
    H.spots(c, "mess", { { 2, fy + 1 }, { 3, fy + 1 }, { 2, fy + 2 }, { 3, fy + 2 }, { 4, fy + 1 } })
    H.spots(c, "work", { { -3, fy + 1 }, { -4, fy + 1 }, { -3, fy + 2 }, { -4, fy + 2 }, { -5, fy + 1 } })
    local list = { H.sniper(-hx + 2, -1), H.sniper(hx - 2, -1), H.guard(0, 2, "watch_dawn", "gunner"),
        H.guard(-hx + 1, 1, "watch_day"), H.guard(hx - 1, 1, "watch_night"), H.patrol(0, fy + 3, "watch_dawn"),
        H.sniper(0, -7), H.guard(3, 2, "watch_day") }
    H.crew(c, cfg.crew, list)
end

Templates.define({
    id = "brigand_ambush_s", family = "brigand", size = "S", label = "Crossfire hide", flavours = 2, gen = 2, succeeds = "brigand_nest_s",
    lifetime = { minHours = 48, maxHours = 120 }, garrison = { min = 3, max = 3 }, minDay = 4,
    weight = 2, radio = false, siting = { road = "near" }, seats = { "forest_camp", "fortified_field_base" },
    build = function(c, f) R.ambush(c, f, { hx = 8, tents = 1, crew = 3 }) end,
})

Templates.define({
    id = "brigand_ambush_m", family = "brigand", size = "M", label = "Crossfire line", flavours = 2, gen = 2, succeeds = "brigand_nest_m",
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 6, max = 6 }, minDay = 10,
    weight = 1, radio = false, siting = { road = "near" }, seats = { "forest_camp", "fortified_field_base", "supply_depot" },
    build = function(c, f) R.ambush(c, f, { hx = 11, tents = 2, crew = 6, extra = true, third = true }) end,
})

function R.salvage(c, f, cfg)
    local hx, top, bottom = cfg.hx, cfg.top, cfg.bottom
    c:box(-hx, top, hx, bottom, "plate", { gaps = { S = R.openAll(-3, 3) }, room = false })
    c:put(-5, bottom + 2, f == 1 and "wreck_van" or "wreck_car")
    c:put(6, bottom + 2, f == 1 and "wreck_car_n" or "wreck_van_n")
    c:put(0, bottom + 4, "sign_warning")
    c:put(-hx - 1, bottom, "lamp_a")
    c:put(hx + 2, bottom, "lamp_a")
    c:nearPut(-hx + 2, top + 1, "workbench", 2)
    c:nearPut(-hx + 5, top + 1, "workbench", 2)
    if not cfg.shed then
        c:put(hx - 3, top + 1, "table_dark")
        c:put(hx - 3, top + 2, "chair_n")
    end
    H.stock(c, hx - 1, top + 1, "cabinet_hw", "hardware", 3)
    H.stock(c, hx - 1, top + 3, "chest_s", "scrap", 3)
    H.stock(c, -hx + 2, top + 4, "crate_mil_b", "scrap", 2)
    for index = 0, 3 do c:nearPut(-hx + 3 + index * 3, bottom - 1, index % 2 == 0 and "tires" or "pallet", 1) end
    c:put(0, top + 2, "bbq")
    c:nearPut(2, top + 3, "bench_s", 2)
    for index = 0, cfg.tents - 1 do H.tent(c, -hx + 3 + index * 4, top + 6) end
    if cfg.shed then
        local s = cfg.shed
        c:box(s[1], s[2], s[3], s[4], "garage", { gaps = { S = { [s[1] + 1] = "open" } } })
        c:floorBox(s[1], s[2], s[3], s[4], "floor_yard")
        c:put(s[3] - 1, s[2] + 2, "wreck_police")
        c:nearPut(s[1], s[2], "workbench", 1)
        H.stock(c, s[1], s[4], "locker_mil", "munitions", 3)
    end
    H.scatter(c, -hx - 2, top - 1, hx + 2, bottom + 5, 10 + cfg.crew * 3, f,
        { "tires", "litter_a", "barrel_g", "litter_d", "pallet", "litter_b", "hay", "tire", "litter_c" })
    H.bags(c, -hx + 2, bottom - 4, cfg.crew, f, 4)
    c:ringSpots("fire", 0, top + 2, 6, 3)
    H.spots(c, "mess", { { 3, top + 3 }, { 4, top + 3 }, { 3, top + 4 }, { 4, top + 4 }, { 5, top + 3 } })
    H.spots(c, "work", { { -hx + 3, top + 2 }, { -hx + 4, top + 2 }, { -hx + 6, top + 2 }, { -hx + 7, top + 2 }, { -hx + 5, top + 3 } })
    c:gateAt(-3, bottom + 1, 7)
    c:laneAt(-hx, hx, bottom + 1)
    local gy = bottom
    H.crew(c, cfg.crew, {
        H.guard(-4, gy, "watch_day"), H.guard(4, gy, "watch_night"), H.guard(0, top + 5, "watch_dawn"),
        H.sniper(hx - 1, bottom - 1), H.cook(1, top + 3, { x = 0, y = top + 2 }), H.patrol(-hx + 3, bottom - 3, "watch_dawn"),
    })
end

Templates.define({
    id = "scavenger_yard_s", family = "scavenger", size = "S", label = "Salvage yard", flavours = 2, gen = 2, succeeds = "scavenger_camp_s",
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 3, max = 3 }, minDay = 1,
    weight = 3, radio = false, seats = { "forest_camp", "supply_depot", "fortified_field_base", "holdout_house" },
    build = function(c, f)
        R.salvage(c, f, { hx = 8, top = -7, bottom = 3, tents = 1, crew = 3 })
    end,
})

Templates.define({
    id = "scavenger_yard_m", family = "scavenger", size = "M", label = "Workshop salvage yard", flavours = 2, gen = 2, succeeds = "scavenger_camp_m",
    lifetime = { minHours = 96, maxHours = 240 }, garrison = { min = 6, max = 6 }, minDay = 4,
    weight = 2, radio = false, seats = { "forest_camp", "supply_depot", "fortified_field_base", "holdout_house" },
    build = function(c, f)
        R.salvage(c, f, { hx = 12, top = -9, bottom = 4, tents = 2, crew = 6, shed = { 4, -8, 10, -3 } })
    end,
})
