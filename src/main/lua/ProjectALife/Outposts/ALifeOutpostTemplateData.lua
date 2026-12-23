require "ProjectALife/Outposts/ALifeOutpostKit"

ProjectALife = ProjectALife or {}

local Templates = ProjectALife.OutpostTemplates

local H = {}
Templates.layout = H

function H.look(x, y)
    return { x = x, y = y + 24 }
end

function H.gateLine(c, y, x1, x2, gate1, gate2, a, b)
    for x = x1, x2 do
        if x < gate1 or x > gate2 then c:put(x, y, ((x - x1) % 2 == 0) and a or b) end
    end
end

function H.put(c, x, y, piece)
    return c:nearPut(x, y, piece, 2)
end

function H.stock(c, x, y, piece, store, draws)
    local fx, fy = c:nearPut(x, y, piece, 2)
    if fx ~= nil then c:cell(fx, fy, store, draws) end
end

function H.tent(c, x, y)
    c:nearBlock(x, y, "tent_small", 2, 1, -1, 2)
end

function H.fire(c, x, y)
    c:put(x, y, "campfire")
    c:nearBlock(x + 3, y, "logs", 1, 2, 0, 3)
    c:nearPut(x - 1, y - 1, "stool", 1)
    c:nearPut(x + 1, y + 1, "stool", 1)
end

function H.fireSpots(c, x, y)
    c:ringSpots("fire", x, y, 6, 3)
end

function H.bags(c, x, y, count, flavour, perRow)
    local names = { "sleeping_bag", "sleeping_bag_b", "sleeping_bag_c" }
    perRow = perRow or count
    for index = 0, count - 1 do
        local fx, fy = c:nearPut(x + index % perRow, y + math.floor(index / perRow), names[(index + flavour) % 3 + 1], 3)
        if fx ~= nil then c:spot("bunk", fx, fy) end
    end
end

function H.sign(c, x, y, flavour)
    local names = { "skull_pole", "skull_pole_b", "skull_pole_c" }
    c:put(x, y, names[flavour % 3 + 1])
end

function H.deck(c, x1, y1, x2, y2)
    for y = y1, y2 do
        for x = x1, x2 do c:put(x, y, "deck") end
    end
end

H.junk = { "litter_a", "litter_b", "tires", "litter_c", "barrel_g", "litter_d", "pallet", "litter_e", "hay",
    "litter_f", "cone", "litter_a", "litter_b", "tire", "litter_c" }

function H.scatter(c, x1, y1, x2, y2, count, flavour, pool)
    local pieces = pool or H.junk
    local w, h = x2 - x1 + 1, y2 - y1 + 1
    for index = 1, count do
        local fx = x1 + (index * 7 + flavour * 3) % w
        local fy = y1 + (index * 5 + flavour * 11 + math.floor(index / 3)) % h
        c:scatterPut(fx, fy, pieces[(index + flavour) % #pieces + 1])
    end
end

function H.spots(c, name, list)
    for _, at in ipairs(list) do c:nearSpot(name, at[1], at[2], 3) end
end

function H.crew(c, count, list)
    for index = 1, count do
        local spec = list[index]
        if spec == nil then break end
        c:post(spec.x, spec.y, spec.role or "guard", spec)
    end
end

function H.guard(x, y, program, conduct)
    return { x = x, y = y, role = "guard", program = program, conduct = conduct, face = H.look(x, y) }
end

function H.patrol(x, y, program, route)
    return { x = x, y = y, role = "patrol", program = program, face = H.look(x, y), route = route }
end

function H.sniper(x, y)
    return { x = x, y = y, role = "sniper", conduct = "sniper", program = "static_sniper", face = H.look(x, y) }
end

function H.cook(x, y, face)
    return { x = x, y = y, role = "work", program = "cook", face = face }
end

function H.radio(x, y, face)
    return { x = x, y = y, role = "radio", program = "radio_op", face = face, exact = true }
end

function H.hut(c, x1, y1, x2, y2, door)
    for x = x1, x2 do
        c:put(x, y1, "lowwall_n")
        if x ~= door then c:put(x, y2 + 1, "lowwall_n") end
    end
    for y = y1, y2 do
        c:put(x1, y, "lowwall_w")
        c:put(x2 + 1, y, "lowwall_w")
    end
    c:put(x1, y1, "lowwall_nw")
    c:put(x2 + 1, y2 + 1, "lowwall_se")
    c:reserve(x1, y1, x2, y2)
end

function H.toll(c, flavour, cfg)
    local half, front = cfg.half, cfg.front
    H.gateLine(c, front, -half, half, 0, 1, "barrier", "barrier_b")
    if cfg.second then H.gateLine(c, front - 3, -half, half, -4, -3, "barrier_b", "barrier") end
    c:gateAt(0, front, 2)
    c:laneAt(-half, half, front)
    c:put(-half - 4, front - 1, flavour == 1 and "wreck_van" or "wreck_car")
    c:put(half + 4, front, flavour == 1 and "wreck_car_n" or "wreck_van_n")
    c:put(-2, front + 2, "cone")
    c:put(3, front + 2, "cone_b")
    H.sign(c, -4, front + 3, flavour)
    H.sign(c, 5, front + 3, flavour + 1)
    for index = 1, cfg.skulls or 0 do H.sign(c, -half + index * 3, front + 5, flavour + index) end
    c:put(-half - 1, front, "flood_s")
    c:put(half + 1, front, "flood_s")
    c:put(half, front - 2, "tires")
    c:put(-half, front - 2, "tires_b")
    c:put(half + 1, front - 5, "boulder")
    H.put(c, -3, front - 1, "burn_barrel")
    local tx, ty = H.put(c, 4, front - 1, "table")
    if tx ~= nil then H.put(c, tx + 1, ty, "chair_w") end
    local base = front - 4 - (cfg.second and 3 or 0)
    for index = 0, cfg.tents - 1 do H.tent(c, -4 + index * 4, base - 2) end
    H.fire(c, 2, base)
    H.stock(c, -half + 1, base - 1, "chest_s", "contraband", 3)
    H.stock(c, -half + 2, base - 1, "chest_s", "scrap", 2)
    H.stock(c, half - 1, base - 1, "crate_food", "rations", 2)
    if cfg.hut then
        H.hut(c, 7, base - 4, 11, base - 1, 9)
        c:put(10, base - 3, "table")
        c:put(10, base - 3, "radio_makeshift")
        c:spot("radio", 9, base - 3)
        c:stock(8, base - 3, "cabinet", "munitions", 3)
    end
    H.deck(c, 1, front - 3, 5, front - 1)
    H.deck(c, -6, base - 1, 6, base + 1)
    H.scatter(c, -half - 2, base - 5, half + 2, front + 4, 14 + cfg.crew * 3, flavour)
    H.bags(c, -5, base + 1, cfg.crew, flavour, 4)
    H.fireSpots(c, 2, base)
    H.spots(c, "mess", { { 3, front - 2 }, { 2, front - 1 }, { 3, front - 1 }, { 1, front - 2 }, { 4, front - 2 } })
    H.spots(c, "work", { { -2, front - 2 }, { 1, front - 2 }, { 0, front - 2 }, { -1, front - 2 }, { 2, front - 2 } })
    local gy = front - (cfg.second and 2 or 3)
    H.crew(c, cfg.crew, {
        H.guard(-2, front - 1, "watch_day"), H.guard(3, front - 2, "watch_night"),
        H.guard(-half + 1, gy, "watch_dawn"), H.sniper(half + 2, front - 5),
        H.patrol(0, base + 3, "watch_dawn"), H.cook(3, base + 2, { x = 2, y = base }),
        H.radio(9, base - 2, { x = 10, y = base - 3 }),
        H.guard(half - 2, gy, "watch_night"), H.guard(-half + 3, front - 1, "watch_day"),
    })
end

Templates.define({
    id = "brigand_toll_s", family = "brigand", size = "S", label = "Toll chain", flavours = 2,
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 3, max = 3 }, minDay = 2,
    siting = { road = "near" }, weight = 3, radio = false,
    seats = { "fortified_field_base", "forest_camp", "supply_depot" },
    build = function(c, f) H.toll(c, f, { half = 5, front = 3, tents = 1, crew = 3 }) end,
})

Templates.define({
    id = "brigand_toll_m", family = "brigand", size = "M", label = "Toll gate", flavours = 2,
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 7, max = 7 }, minDay = 5,
    siting = { road = "near" }, weight = 3, radio = true,
    seats = { "fortified_field_base", "forest_camp", "supply_depot", "alexandria" },
    build = function(c, f) H.toll(c, f, { half = 7, front = 5, second = true, tents = 2, crew = 7, hut = true, skulls = 3 }) end,
})

Templates.define({
    id = "brigand_toll_l", family = "brigand", size = "L", label = "Toll fort", flavours = 2,
    lifetime = { minHours = 144, maxHours = 288 }, garrison = { min = 9, max = 9 }, minDay = 14,
    siting = { road = "near" }, weight = 1, radio = true,
    seats = { "fortified_field_base", "alexandria", "supply_depot" },
    build = function(c, f)
        c:put(-15, 3, "wreck_suv")
        c:put(15, 4, "wreck_police_n")
        H.toll(c, f, { half = 9, front = 7, second = true, tents = 3, crew = 9, hut = true, skulls = 4 })
        H.stock(c, 13, -3, "crate_mil", "munitions", 4)
        H.stock(c, 14, -3, "crate_mil_b", "munitions", 3)
        H.put(c, 15, -3, "barrel_g")
    end,
})

function H.ring(c, half, tall)
    for x = -half, half do
        if x < -1 or x > 1 then
            c:put(x, tall, (x % 2 == 0) and "tires" or "hay")
            c:put(x, -tall, (x % 2 == 0) and "hay_b" or "tires_b")
        end
    end
    for y = -tall + 1, tall - 1 do
        c:put(-half, y, (y % 2 == 0) and "tires" or "barrel_g")
        c:put(half, y, (y % 2 == 0) and "tires_b" or "barrel_gb")
    end
    c:gateAt(-1, tall, 3)
    c:laneAt(-half, half, tall)
end

function H.raider(c, flavour, cfg)
    local half, tall = cfg.half, cfg.tall
    H.ring(c, half, tall)
    c:put(-4, tall + 5, flavour == 1 and "wreck_van" or "wreck_car")
    c:put(5, tall + 5, flavour == 1 and "wreck_car_n" or "wreck_suv")
    H.sign(c, -3, tall + 2, flavour)
    H.sign(c, 3, tall + 2, flavour + 1)
    c:put(-half - 1, tall, "flood_s")
    c:put(half + 1, tall, "flood_s")
    c:put(half + 2, -tall + 1, "boulder")
    c:put(-half + 2, tall - 2, "burn_barrel")
    c:put(half - 2, tall - 2, "burn_barrel")
    for index = 0, cfg.tents - 1 do H.tent(c, -half + 3 + index * 4, -tall + 2) end
    H.fire(c, 0, 0)
    H.stock(c, half - 2, -tall + 1, "chest_s", "contraband", 4)
    H.stock(c, half - 3, -tall + 1, "chest_w", "munitions", 2)
    H.stock(c, half - 2, -tall + 3, "crate_food", "rations", 3)
    local tx, ty = H.put(c, half - 3, 1, "table")
    if tx ~= nil then H.put(c, tx, ty + 1, "chair_n") end
    H.put(c, -half + 2, 2, "workbench")
    H.put(c, -half + 4, 1, "litter_a")
    H.put(c, -half + 5, 0, "litter_d")
    H.put(c, 1, -tall + 3, "litter_b")
    H.deck(c, -2, -2, 2, 2)
    H.deck(c, half - 6, 0, half - 3, 3)
    H.scatter(c, -half + 1, -tall + 1, half - 1, tall - 1, 18 + cfg.crew * 3, flavour)
    H.bags(c, -half + 2, -2, cfg.crew, flavour, 5)
    H.fireSpots(c, 0, 0)
    H.spots(c, "mess", { { half - 4, 1 }, { half - 4, 2 }, { half - 5, 1 }, { half - 5, 2 }, { half - 4, 0 } })
    H.spots(c, "work", { { half - 4, -1 }, { -half + 3, 4 }, { -half + 4, 4 }, { -half + 5, 4 }, { -half + 6, 4 } })
    H.crew(c, cfg.crew, {
        H.guard(-2, tall - 1, "watch_day"), H.guard(2, tall - 1, "watch_night"), H.guard(-half + 2, tall - 3, "watch_dawn"),
        H.cook(0, 3, { x = 0, y = 0 }), H.guard(half - 2, tall - 3, "watch_day"), H.guard(0, -tall + 2, "watch_night"),
        H.sniper(half + 3, -tall + 2), H.patrol(-3, 4, "watch_dawn"), H.patrol(3, 4, "watch_night"),
    })
end

Templates.define({
    id = "brigand_camp_s", family = "brigand", size = "S", label = "Raider camp", flavours = 2,
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 4, max = 4 }, minDay = 3,
    weight = 3, radio = false, seats = { "fortified_field_base", "forest_camp", "supply_depot" },
    build = function(c, f) H.raider(c, f, { half = 6, tall = 5, tents = 2, crew = 4 }) end,
})

Templates.define({
    id = "brigand_camp_m", family = "brigand", size = "M", label = "Raider stronghold camp", flavours = 2,
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 7, max = 7 }, minDay = 9,
    weight = 2, radio = false, seats = { "fortified_field_base", "alexandria", "supply_depot", "forest_camp" },
    build = function(c, f) H.raider(c, f, { half = 9, tall = 7, tents = 4, crew = 7 }) end,
})

function H.nest(c, f, cfg)
    local half = cfg.half
    for x = -half, half do
        if x < -1 or x > 1 then c:put(x, 4, (x + f) % 3 == 0 and "boulder" or ((x % 2 == 0) and "hay" or "boulder_b")) end
    end
    c:gateAt(-1, 4, 3)
    c:laneAt(-half, half, 4)
    c:put(-half - 3, 4, "wreck_car")
    c:put(half + 3, 3, "wreck_van_n")
    c:put(-4, 0, "boulder_c")
    c:put(5, 0, "boulder")
    for index = 0, cfg.tents - 1 do H.tent(c, -2 + index * 5, -5) end
    H.fire(c, 3, -3)
    H.stock(c, -2, -2, "chest_n", "contraband", 3)
    H.stock(c, -3, -2, "chest_n", "munitions", 2)
    if cfg.extra then
        c:put(-half - 3, -2, "wreck_suv")
        H.stock(c, 6, -2, "crate_mil", "munitions", 3)
        H.stock(c, 7, -2, "chest_w", "scrap", 2)
        for x = -half, half, 4 do c:put(x, 7, (x + f) % 2 == 0 and "hay_b" or "boulder_c") end
    end
    H.sign(c, 0, 7, f)
    H.scatter(c, -half - 2, -6, half + 2, 6, 14 + cfg.crew * 2, f, { "boulder_c", "litter_a", "hay", "litter_d", "boulder", "litter_b", "hay_b" })
    H.deck(c, 1, -4, 5, -2)
    H.bags(c, -5, -4, cfg.crew, f, 4)
    H.fireSpots(c, 3, -3)
    H.spots(c, "mess", { { 1, -2 }, { 1, -1 }, { 2, -1 }, { 0, -1 }, { 3, -1 } })
    H.spots(c, "work", { { -1, -1 }, { 0, 0 }, { -2, -1 }, { 1, 0 }, { 2, 0 } })
    local list = { H.sniper(-4, 3), H.guard(5, 3, "watch_night", "gunner"), H.guard(0, 1, "watch_day"),
        H.guard(-half + 2, 3, "watch_dawn"), H.sniper(half - 1, 3), H.guard(half - 3, 2, "watch_day"),
        H.guard(-half + 3, 2, "watch_night"), H.patrol(0, -1, "watch_dawn") }
    H.crew(c, cfg.crew, list)
end

Templates.define({
    id = "brigand_nest_s", family = "brigand", size = "S", label = "Ambush nest", flavours = 2,
    lifetime = { minHours = 48, maxHours = 120 }, garrison = { min = 3, max = 3 }, minDay = 4,
    weight = 2, radio = false, siting = { road = "near" }, seats = { "forest_camp", "fortified_field_base" },
    build = function(c, f) H.nest(c, f, { half = 6, tents = 1, crew = 3 }) end,
})

Templates.define({
    id = "brigand_nest_m", family = "brigand", size = "M", label = "Ambush line", flavours = 2,
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 6, max = 6 }, minDay = 10,
    weight = 1, radio = false, siting = { road = "near" }, seats = { "forest_camp", "fortified_field_base", "supply_depot" },
    build = function(c, f) H.nest(c, f, { half = 10, tents = 2, crew = 6, extra = true }) end,
})

function H.milGate(c, flavour, cfg)
    local half = cfg.half
    H.gateLine(c, cfg.front, -half, half, 0, 1, "barrier", "barrier_b")
    c:gateAt(0, cfg.front, 2)
    c:laneAt(-half, half, cfg.front)
    c:put(-2, cfg.front + 2, "cone")
    c:put(3, cfg.front + 2, "cone_b")
    c:put(-half - 1, cfg.front + 3, "sign_restricted")
    c:put(half + 1, cfg.front + 3, "sign_warning")
    c:put(-1, cfg.front + 4, "sign_stop")
    c:put(-half - 1, cfg.front, "flood_s")
    c:put(half + 1, cfg.front, "flood_s")
    c:put(-half - 3, cfg.front - 2, "flagpole")
    c:put(-half - 3, cfg.front - 1, "flag")
    c:put(half + 5, cfg.front - 1, flavour == 1 and "truck_camo" or "truck_camo_e")
    c:put(-half + 1, cfg.front - 1, "jersey_s")
    c:put(half - 1, cfg.front - 1, "jersey_s")
end

Templates.define({
    id = "military_post_s", family = "military", size = "S", label = "Patrol post", flavours = 2,
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 4, max = 4 }, minDay = 2,
    weight = 3, radio = true, siting = { road = "near" },
    seats = { "fortified_field_base", "supply_depot", "police_station" },
    build = function(c, f)
        H.milGate(c, f, { half = 5, front = 4 })
        c:stamp("tent_radio", -10, -6)
        H.fire(c, 0, 0)
        c:put(5, -3, "generator")
        H.stock(c, 7, 1, "crate_mil", "munitions", 3)
        H.stock(c, 7, -1, "crate_mil_b", "rations", 2)
        H.put(c, 8, 3, "barrel_g")
        H.deck(c, 3, 1, 6, 3)
        H.scatter(c, -8, -4, 9, 5, 14, f, { "barrel_g", "pallet", "cone", "litter_a", "barrel_gb", "litter_b", "jersey_s" })
        H.bags(c, -5, -2, 4, 3)
        c:spot("radio", -8, -4)
        H.fireSpots(c, 0, 0)
        H.spots(c, "mess", { { 5, 1 }, { 5, 2 }, { 4, 2 }, { 4, 1 } })
        H.spots(c, "work", { { -3, 1 }, { -4, 1 }, { -5, 1 }, { -2, 1 } })
        H.crew(c, 4, { H.guard(-2, 3, "watch_day", "gunner"), H.guard(3, 3, "watch_night"),
            H.patrol(0, -3, "watch_dawn"), H.radio(-8, -2, { x = -8, y = -4 }) })
    end,
})

Templates.define({
    id = "military_post_m", family = "military", size = "M", label = "Forward post", flavours = 2,
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 8, max = 8 }, minDay = 6,
    weight = 3, radio = true, siting = { road = "near" },
    seats = { "fortified_field_base", "supply_depot", "police_station", "field_hospital" },
    build = function(c, f)
        H.milGate(c, f, { half = 7, front = 7 })
        H.gateLine(c, 4, -7, 7, -5, -4, "barrier_b", "barrier")
        c:put(-9, 3, "flood_e")
        c:stamp("tent_barracks", -16, -14)
        c:stamp("tent_ops", 4, -12)
        c:stamp("tent_radio", -22, -6)
        H.fire(c, 0, -3)
        c:put(9, -4, "generator")
        H.stock(c, 11, 1, "crate_mil", "munitions", 4)
        H.stock(c, 12, 1, "crate_mil_b", "munitions", 3)
        H.stock(c, 13, 1, "crate_mil", "rations", 3)
        H.put(c, 11, 3, "barrel_g")
        H.put(c, 12, 3, "barrel_gb")
        H.deck(c, -2, -5, 2, -1)
        H.deck(c, 0, 0, 5, 1)
        H.scatter(c, -9, -8, 14, 8, 36, f, { "barrel_g", "pallet", "cone", "litter_a", "barrel_gb", "litter_b", "jersey_s", "tire" })
        c:spot("radio", -20, -3)
        for index = 0, 4 do c:spot("bunk", -14 + index * 2, -13) end
        for index = 0, 2 do c:spot("bunk", -14 + index * 2, -10) end
        H.fireSpots(c, 0, -3)
        H.spots(c, "mess", { { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 }, { 5, 0 } })
        H.spots(c, "work", { { 8, -1 }, { 9, -1 }, { 10, -1 }, { 8, 0 }, { 9, 0 } })
        H.crew(c, 8, {
            H.guard(-2, 6, "watch_day", "gunner"), H.guard(3, 6, "watch_night"), H.guard(-6, 2, "watch_dawn"),
            H.guard(6, 2, "watch_day"), H.sniper(10, 5),
            H.patrol(-5, 0, "watch_dawn", { { x = -5, y = 0 }, { x = 5, y = 0 }, { x = 5, y = 3 }, { x = -5, y = 3 } }),
            H.radio(-20, -2, { x = -20, y = -3 }), H.cook(6, -3, { x = 0, y = -3 }),
        })
    end,
})

Templates.define({
    id = "military_depot_m", family = "military", size = "M", label = "Military depot", flavours = 2,
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 5, max = 5 }, minDay = 4,
    weight = 2, radio = false,
    seats = { "supply_depot", "fortified_field_base", "police_station" },
    build = function(c, f)
        c:box(-10, -7, 10, 6, "wirelow", { gaps = { S = { [-1] = "open", [0] = "open", [1] = "open" } }, room = false })
        c:put(-1, 7, "barrier")
        c:put(2, 7, "barrier_b")
        c:gateAt(0, 7, 2)
        c:laneAt(-10, 10, 7)
        c:put(7, -1, "truck_camo")
        c:put(10, 1, f == 1 and "truck_camo_e" or "wagon")
        c:stamp("tent_ops", -4, 1)
        for row = 0, 2 do
            for col = 0, 3 do
                local piece = (row + col + f) % 2 == 0 and "crate_mil" or "crate_mil_b"
                c:stock(-8 + col * 2, -5 + row * 2, piece, (col + row) % 2 == 0 and "munitions" or "rations", 3)
            end
        end
        for index = 0, 3 do c:put(3 + index, -5, index % 2 == 0 and "pallet" or "barrel_g") end
        c:put(-9, 3, "generator")
        c:put(-9, 5, "flood_e")
        c:put(10, 5, "flood_e")
        c:put(-3, 9, "sign_restricted")
        c:put(3, 9, "sign_warning")
        H.fire(c, -3, -2)
        H.deck(c, 4, 2, 8, 4)
        H.scatter(c, -9, -6, 10, 6, 30, f, { "pallet", "barrel_g", "cone", "litter_a", "barrel_gb", "tire", "litter_b" })
        H.bags(c, 3, 5, 5, 3)
        H.fireSpots(c, -3, -2)
        H.spots(c, "mess", { { 5, 3 }, { 6, 3 }, { 7, 3 }, { 4, 3 } })
        H.spots(c, "work", { { 3, -3 }, { 4, -3 }, { 5, -3 }, { 2, -3 } })
        H.crew(c, 5, { H.guard(-2, 5, "watch_day", "gunner"), H.guard(3, 5, "watch_night"),
            H.patrol(0, -1, "watch_dawn"), H.sniper(9, 5), H.cook(1, 4, { x = -3, y = -2 }) })
    end,
})

function H.control(c, flavour, cfg)
    local half, front = cfg.half, cfg.front
    c:put(-half, front, flavour == 1 and "cruiser" or "cruiser_n")
    c:put(half, front - 1, flavour == 1 and "cruiser_n" or "cruiser")
    H.gateLine(c, front, -half + 3, half - 3, 0, 1, "jersey_s", "jersey_s")
    c:gateAt(0, front, 2)
    c:laneAt(-half + 3, half - 3, front)
    for x = -half + 3, half - 3, 2 do
        if x < -1 or x > 2 then c:put(x, front + 2, "cone") end
    end
    c:put(-2, front + 5, "sign_stop")
    c:put(3, front + 4, "sign_stop_e")
    c:put(-half + 1, front + 2, "flood_s")
    c:put(half - 1, front + 2, "flood_s")
    c:put(-1, front - 3, "table_w")
    c:put(0, front - 4, "chair_s")
    c:put(1, front - 4, "chair_s")
    H.stock(c, -4, front - 3, "cabinet", "munitions", 3)
    H.stock(c, -5, front - 3, "chest_s", "medicine", 2)
    H.fire(c, 6, front - 7)
    H.deck(c, 3, front - 4, 6, front - 2)
    H.scatter(c, -half, front - 9, half, front + 3, 8 + cfg.crew * 2, flavour, { "cone", "litter_a", "litter_b", "tire", "cone_b", "litter_c", "barrel_g" })
end

function H.controlSpots(c, front, cfg)
    H.bags(c, cfg.bagX or -6, cfg.bagY or (front - 9), cfg.crew, 1, 5)
    H.fireSpots(c, 6, front - 7)
    H.spots(c, "mess", { { 4, front - 3 }, { 5, front - 3 }, { 4, front - 2 }, { 5, front - 2 }, { 3, front - 3 } })
    H.spots(c, "work", { { -3, front - 5 }, { 3, front - 5 }, { 4, front - 5 }, { -2, front - 5 }, { 2, front - 5 } })
end

Templates.define({
    id = "police_control_s", family = "law", size = "S", label = "Road control", flavours = 2,
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 3, max = 3 }, minDay = 1,
    weight = 3, radio = false, siting = { road = "near" },
    seats = { "police_station", "sturdy_house", "supply_depot" },
    build = function(c, f)
        local cfg = { half = 7, front = 3, crew = 3 }
        H.control(c, f, cfg)
        H.controlSpots(c, 3, cfg)
        H.crew(c, 3, { H.guard(-2, 2, "watch_day", "gunner"), H.guard(3, 2, "watch_night"), H.patrol(0, -3, "watch_dawn") })
    end,
})

Templates.define({
    id = "police_control_m", family = "law", size = "M", label = "Checkpoint control", flavours = 2,
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 7, max = 7 }, minDay = 3,
    weight = 3, radio = true, siting = { road = "near" },
    seats = { "police_station", "sturdy_house", "supply_depot" },
    build = function(c, f)
        local cfg = { half = 9, front = 6, crew = 7 }
        c:stamp("tent_radio", 10, -14)
        H.control(c, f, cfg)
        c:put(-11, 2, "pickup")
        c:spot("radio", 12, -11)
        H.controlSpots(c, 6, cfg)
        H.crew(c, 7, { H.guard(-2, 5, "watch_day", "gunner"), H.guard(3, 5, "watch_night"), H.guard(-6, 2, "watch_dawn"),
            H.patrol(0, -3, "watch_dawn"), H.guard(6, 2, "watch_day"), H.guard(-6, 3, "watch_night"),
            H.radio(12, -10, { x = 12, y = -11 }) })
    end,
})

Templates.define({
    id = "police_station_m", family = "law", size = "M", label = "Field station", flavours = 2,
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 8, max = 8 }, minDay = 5,
    weight = 2, radio = true,
    seats = { "police_station", "sturdy_house", "supply_depot" },
    build = function(c, f)
        local cfg = { half = 10, front = 9, crew = 8, bagX = -14, bagY = -2 }
        c:stamp("tent_ops", -4, -4)
        c:stamp("tent_medical", 8, -6)
        c:stamp("tent_radio", -19, -10)
        H.control(c, f, cfg)
        c:put(-9, 3, "wreck_police")
        c:put(12, 6, "cruiser_n")
        c:put(-6, 6, "generator")
        c:spot("radio", -17, -7)
        H.controlSpots(c, 9, cfg)
        H.crew(c, 8, { H.guard(-2, 8, "watch_day", "gunner"), H.guard(3, 8, "watch_night"), H.guard(-6, 5, "watch_dawn"),
            H.patrol(0, 3, "watch_dawn"), H.guard(6, 5, "watch_day"), H.guard(-5, 8, "watch_night"),
            H.radio(-17, -6, { x = -17, y = -7 }), H.cook(4, 1, { x = 6, y = -4 }) })
    end,
})

function H.farm(c, flavour, cfg)
    local half, tall = cfg.half, cfg.tall
    c:box(-half, -tall, half, tall - 1, "lowwood", { gaps = { S = { [-1] = "open", [0] = "open", [1] = "open" } }, room = false })
    c:gateAt(-1, tall, 3)
    c:laneAt(-half, half, tall)
    c:put(-3, tall + 2, "cone")
    c:put(-half - 1, tall, "lamp_a")
    c:put(half + 2, tall, "lamp_a")
    for index = 0, cfg.tents - 1 do H.tent(c, -half + 3 + index * 4, -tall + 2) end
    H.fire(c, 0, 0)
    c:put(half - 3, -tall + 2, "hay")
    c:put(half - 4, -tall + 2, "hay_b")
    c:put(half - 3, -tall + 3, "hay_b")
    H.stock(c, half - 2, 0, "crate_food", "rations", 3)
    H.stock(c, half - 2, 1, "chest_w", "medicine", 2)
    H.stock(c, -half + 2, 1, "cabinet_hw", "hardware", 2)
    H.put(c, -half + 3, 3, "workbench")
    H.put(c, half - 3, 3, "drying_rack")
    H.deck(c, -half + 2, 2, -half + 6, 4)
    H.scatter(c, -half + 1, -tall + 1, half - 1, tall - 1, 14 + cfg.crew * 2, flavour,
        { "hay", "hay_b", "pallet", "litter_a", "barrel_g", "litter_d", "litter_b", "boulder_c" })
end

function H.farmSpots(c, flavour, cfg)
    local half, tall = cfg.half, cfg.tall
    H.bags(c, -half + 3, -tall + 4, cfg.crew, flavour, 4)
    H.fireSpots(c, 0, 0)
    for index = 0, 5 do c:nearSpot("field", -half + 4 + index, tall - 3, 2) end
    H.spots(c, "mess", { { 5, 0 }, { 5, 1 }, { 6, 0 }, { 6, 1 }, { 5, 2 } })
    H.spots(c, "work", { { -half + 4, 2 }, { -half + 5, 2 }, { -half + 6, 2 }, { -half + 7, 2 } })
end

Templates.define({
    id = "settler_farm_s", family = "settler", size = "S", label = "Farmstead camp", flavours = 2,
    lifetime = { minHours = 96, maxHours = 240 }, garrison = { min = 4, max = 4 }, minDay = 1,
    weight = 3, radio = false, seats = { "forest_camp", "sturdy_house", "holdout_house", "supply_depot" },
    build = function(c, f)
        local cfg = { half = 7, tall = 6, tents = 2, crew = 4 }
        H.farm(c, f, cfg)
        H.farmSpots(c, f, cfg)
        H.crew(c, 4, {
            { x = -2, y = 3, role = "farm", program = "farmer", face = { x = -2, y = 5 } },
            H.guard(-2, 5, "watch_day"), H.guard(2, 5, "watch_night"), H.guard(5, 3, "watch_dawn") })
    end,
})

Templates.define({
    id = "settler_farm_m", family = "settler", size = "M", label = "Farm compound", flavours = 2,
    lifetime = { minHours = 120, maxHours = 288 }, garrison = { min = 8, max = 8 }, minDay = 5,
    weight = 2, radio = true, seats = { "forest_camp", "sturdy_house", "holdout_house", "supply_depot", "alexandria" },
    build = function(c, f)
        local cfg = { half = 10, tall = 8, tents = 4, crew = 8 }
        H.farm(c, f, cfg)
        c:put(0, 5, "table_w")
        c:put(8, -2, "table")
        c:put(8, -2, "radio_ham_b")
        c:spot("radio", 7, -2)
        H.farmSpots(c, f, cfg)
        H.crew(c, 8, {
            { x = -3, y = 4, role = "farm", program = "farmer", face = { x = -3, y = 6 } },
            H.guard(-2, 7, "watch_day"), H.guard(2, 7, "watch_night"),
            { x = 7, y = -1, role = "radio", program = "radio_op", face = { x = 8, y = -2 } },
            H.patrol(0, -4, "watch_dawn"), H.guard(8, 5, "watch_dawn"), H.guard(-8, 5, "watch_day"),
            H.guard(7, -3, "watch_night") })
    end,
})

Templates.define({
    id = "trader_stop_s", family = "trader", size = "S", label = "Trader stop", flavours = 2,
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 4, max = 4 }, minDay = 2,
    weight = 3, radio = false, siting = { road = "near" },
    seats = { "supply_depot", "forest_camp", "sturdy_house" },
    build = function(c, f)
        c:put(-6, 0, f == 1 and "stepvan" or "wagon")
        c:put(6, 0, "pickup")
        c:put(-1, 4, "flag")
        c:put(1, 4, "cone")
        c:put(-8, 4, "lamp_a")
        c:put(8, 4, "lamp_a")
        c:put(-7, 6, "sign_stop")
        H.put(c, -2, -1, "table_w")
        H.put(c, -2, 0, "chair_n")
        H.stock(c, 3, -1, "crate_food", "tradegoods", 3)
        H.stock(c, 4, -1, "crate_mil", "hardware", 2)
        H.stock(c, 3, -3, "chest_s", "medicine", 2)
        H.fire(c, 0, -6)
        H.tent(c, -5, -6)
        H.deck(c, -4, -2, 0, 1)
        H.scatter(c, -8, -9, 8, 4, 14, f, { "pallet", "barrel_g", "litter_a", "hay", "litter_c", "cone", "litter_b" })
        H.bags(c, -4, -9, 4, f, 4)
        H.fireSpots(c, 0, -6)
        H.spots(c, "mess", { { 1, -2 }, { 2, -2 }, { 1, -3 }, { 2, -3 } })
        H.spots(c, "work", { { 0, 1 }, { 1, 1 }, { 2, 1 }, { 3, 1 } })
        H.crew(c, 4, { H.guard(-1, 3, "watch_day"), H.guard(2, 3, "watch_night", "gunner"),
            { x = 0, y = -2, role = "sit", program = "trader", face = H.look(0, -2) }, H.guard(4, 1, "watch_dawn") })
    end,
})

Templates.define({
    id = "trader_stop_m", family = "trader", size = "M", label = "Trading post", flavours = 2,
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 8, max = 8 }, minDay = 6,
    weight = 2, radio = true, siting = { road = "near" },
    seats = { "supply_depot", "forest_camp", "sturdy_house", "alexandria" },
    build = function(c, f)
        c:put(-12, 0, f == 1 and "stepvan" or "wagon")
        c:put(12, 0, "pickup")
        c:put(-1, 8, "flag")
        c:put(1, 8, "cone")
        c:put(-14, 8, "lamp_a")
        c:put(14, 8, "lamp_a")
        c:put(-9, 10, "sign_stop")
        for index = 0, 2 do
            local sx = -6 + index * 6
            H.put(c, sx - 1, -1, "table_w")
            H.put(c, sx, 0, "chair_n")
            H.stock(c, sx - 2, -3, "crate_food", "tradegoods", 3)
            H.stock(c, sx + 2, -3, index == 1 and "chest_s" or "crate_mil", index == 1 and "medicine" or "hardware", 2)
        end
        c:put(2, -6, "table")
        c:put(2, -6, "radio_ham_b")
        c:spot("radio", 1, -6)
        H.fire(c, -2, -10)
        H.tent(c, -8, -10)
        H.tent(c, 6, -10)
        H.deck(c, -9, -3, 9, 1)
        H.scatter(c, -13, -13, 13, 8, 26, f, { "pallet", "barrel_g", "litter_a", "hay", "litter_c", "cone", "litter_b" })
        H.bags(c, -6, -13, 8, f, 4)
        H.fireSpots(c, -2, -10)
        H.spots(c, "mess", { { 3, -7 }, { 4, -7 }, { 3, -8 }, { 4, -8 }, { 5, -7 } })
        H.spots(c, "work", { { 0, 3 }, { 1, 3 }, { 2, 3 }, { 3, 3 }, { -1, 3 } })
        H.crew(c, 8, { H.guard(-2, 6, "watch_day"), H.guard(3, 6, "watch_night", "gunner"),
            H.guard(8, 3, "watch_dawn"), H.guard(-8, 3, "watch_day"), H.guard(-4, 6, "watch_night"),
            H.guard(-10, 5, "watch_dawn"),
            { x = 0, y = -5, role = "radio", program = "radio_op", face = { x = 2, y = -6 } },
            { x = 0, y = 1, role = "sit", program = "trader", face = H.look(0, 1) } })
    end,
})

function H.scav(c, flavour, cfg)
    local half, tall = cfg.half, cfg.tall
    for x = -half, half do
        if x < -1 or x > 1 then
            c:put(x, tall, (x % 3 == 0) and "hay" or ((x % 3 == 1) and "tires" or "barrel_l"))
        end
    end
    c:gateAt(-1, tall, 3)
    c:laneAt(-half, half, tall)
    c:put(-half - 4, 1, flavour == 1 and "wreck_van" or "wreck_car")
    c:put(half + 4, -1, flavour == 1 and "wreck_car_n" or "wreck_suv")
    c:put(-half - 1, tall, "lamp_a")
    c:put(half + 1, tall, "lamp_a")
    for index = 0, cfg.tents - 1 do H.tent(c, -half + 3 + index * 4, -tall + 2) end
    H.fire(c, 0, -1)
    c:put(half - 2, -tall + 2, "hay")
    H.put(c, -half + 2, -2, "workbench")
    H.put(c, -half + 4, -2, "workbench")
    H.put(c, -half + 2, 0, "tires")
    H.stock(c, half - 3, -2, "chest_w", "scrap", 3)
    H.stock(c, half - 3, -1, "chest_w", "scrap", 3)
    H.stock(c, half - 2, 1, "crate_food", "rations", 2)
    H.put(c, half - 4, 2, "barrel_gb")
    for index = 0, 6 do
        H.put(c, -half + 2 + (index * 5 + flavour) % (half * 2 - 3), tall - 3 + index % 2, index % 2 == 0 and "litter_a" or "litter_b")
    end
    H.put(c, -half + 3, 3, "litter_d")
    H.put(c, 3, tall - 1, "litter_c")
    H.deck(c, -half + 1, -3, -half + 6, 0)
    H.scatter(c, -half + 1, -tall + 1, half - 1, tall - 1, 26 + cfg.crew * 4, flavour)
    H.bags(c, -half + 1, -tall + 4, cfg.crew, flavour, 4)
    H.fireSpots(c, 0, -1)
    H.spots(c, "mess", { { 3, 1 }, { 3, 2 }, { 4, 2 }, { 4, 1 } })
    H.spots(c, "work", { { -half + 3, -1 }, { -half + 5, -1 }, { -half + 3, 1 }, { -half + 5, 1 } })
end

Templates.define({
    id = "scavenger_camp_s", family = "scavenger", size = "S", label = "Scrapper camp", flavours = 2,
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 3, max = 3 }, minDay = 1,
    weight = 3, radio = false, seats = { "forest_camp", "supply_depot", "fortified_field_base" },
    build = function(c, f)
        H.scav(c, f, { half = 6, tall = 5, tents = 1, crew = 3 })
        H.crew(c, 3, { H.guard(-2, 4, "watch_day"), H.guard(2, 4, "watch_night"), H.guard(-4, 1, "watch_dawn") })
    end,
})

Templates.define({
    id = "scavenger_camp_m", family = "scavenger", size = "M", label = "Salvage yard camp", flavours = 2,
    lifetime = { minHours = 96, maxHours = 240 }, garrison = { min = 6, max = 6 }, minDay = 4,
    weight = 2, radio = false, seats = { "forest_camp", "supply_depot", "fortified_field_base", "alexandria" },
    build = function(c, f)
        H.scav(c, f, { half = 9, tall = 7, tents = 3, crew = 6 })
        H.crew(c, 6, { H.guard(-2, 6, "watch_day"), H.guard(2, 6, "watch_night"), H.guard(-7, 3, "watch_dawn"),
            H.cook(-6, 0, { x = -7, y = -2 }), H.patrol(4, 3, "watch_dawn"), H.sniper(7, 5) })
    end,
})

return Templates
