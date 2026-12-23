require "ProjectALife/Outposts/ALifeOutpostTemplateV2Raid"

ProjectALife = ProjectALife or {}

local Templates = ProjectALife.OutpostTemplates
local H = Templates.layout
local R = Templates.raidKit
local S = {}
Templates.stateKit = S

function S.bunkSpots(c, sx, sy, cols, rows2)
    for index = 0, cols - 1 do c:spot("bunk", sx + 2 + index * 2, sy + 1) end
    for index = 0, rows2 - 1 do c:spot("bunk", sx + 2 + index * 2, sy + 4) end
end

function S.gate(c, f, cfg)
    local half, front = cfg.half, cfg.front
    H.gateLine(c, front, -half, half, 0, 1, "barrier", "barrier_b")
    if cfg.second then H.gateLine(c, front - 3, -half, half, -5, -4, "barrier_b", "barrier") end
    c:gateAt(0, front, 2)
    c:laneAt(-half, half, front)
    c:put(-2, front + 2, "cone")
    c:put(3, front + 2, "cone_b")
    c:put(-half - 2, front + 3, "sign_restricted")
    c:put(half + 1, front + 3, "sign_warning")
    c:put(-1, front + 4, "sign_stop")
    c:put(-half - 1, front, "flood_s")
    c:put(half + 1, front, "flood_s")
    c:put(-half - 3, front - 3, "flagpole")
    c:put(-half - 3, front - 2, "flag")
    c:put(half + 5, front - 1, f == 1 and "truck_camo" or "truck_camo_e")
    c:put(-half + 1, front - 1, "jersey_s")
    c:put(half - 1, front - 1, "jersey_s")
end

function S.shack(c, f, sx, front, withRadio)
    c:box(sx, front - 6, sx + 3, front - 3, "block", { gaps = { S = { [sx] = "window", [sx + 2] = "door" } } })
    c:floorBox(sx, front - 6, sx + 3, front - 3, "floor_tile")
    c:put(sx, front - 6, "desk_s")
    c:put(sx, front - 5, "chair_n")
    c:put(sx + 3, front - 6, "lamp_b")
    if withRadio then
        c:put(sx + 1, front - 6, "radio_ham")
        c:spot("radio", sx + 1, front - 5)
    end
    c:stockAt(sx + 3, front - 3, "cabinet", "munitions", 3)
end

Templates.define({
    id = "military_gate_s", family = "military", size = "S", label = "Guard-shack post", flavours = 2, gen = 2, succeeds = "military_post_s",
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 4, max = 4 }, minDay = 2,
    weight = 3, radio = true, siting = { road = "near" },
    seats = { "fortified_field_base", "supply_depot", "police_station" },
    build = function(c, f)
        S.gate(c, f, { half = 5, front = 4 })
        local sx = f == 1 and 3 or -7
        S.shack(c, f, sx, 4, true)
        R.nest(c, f == 1 and -9 or 6, 0, f == 1 and -5 or 10, 2)
        c:stamp("tent_radio", f == 1 and -13 or 8, -9)
        H.fire(c, 0, -3)
        c:put(f == 1 and 6 or -7, -6, "generator")
        H.stock(c, f == 1 and 8 or -9, -2, "crate_mil", "munitions", 3)
        H.stock(c, f == 1 and 8 or -9, -4, "crate_mil_b", "rations", 2)
        H.put(c, f == 1 and 9 or -10, 2, "barrel_g")
        H.deck(c, -2, -4, 2, -2)
        H.scatter(c, -8, -8, 9, 3, 12, f, { "barrel_g", "pallet", "cone", "litter_a", "barrel_gb", "litter_b", "jersey_s" })
        H.bags(c, -5, -7, 4, 3, 4)
        H.fireSpots(c, 0, -3)
        H.spots(c, "mess", { { 1, 0 }, { 2, 0 }, { 1, 1 }, { 2, 1 } })
        H.spots(c, "work", { { -3, 1 }, { -4, 1 }, { -2, 1 }, { -3, 0 } })
        c:spot("radio", f == 1 and -11 or 10, -6)
        H.crew(c, 4, { H.guard(-2, 3, "watch_day", "gunner"), H.guard(3, 3, "watch_night"),
            H.patrol(0, -1, "watch_dawn"), H.radio(f == 1 and -11 or 10, -5, { x = f == 1 and -11 or 10, y = -6 }) })
    end,
})

Templates.define({
    id = "military_gate_m", family = "military", size = "M", label = "Walled forward post", flavours = 2, gen = 2, succeeds = "military_post_m",
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 8, max = 8 }, minDay = 6,
    weight = 3, radio = true, siting = { road = "near" },
    seats = { "fortified_field_base", "supply_depot", "police_station", "field_hospital" },
    build = function(c, f)
        c:box(-14, -13, 14, 3, "block", { gaps = { S = R.openAll(-1, 1) }, room = false })
        H.gateLine(c, 6, -7, 7, 0, 1, "barrier", "barrier_b")
        c:put(-2, 8, "cone")
        c:put(3, 8, "cone_b")
        c:put(-9, 9, "sign_restricted")
        c:put(10, 9, "sign_warning")
        c:put(-1, 10, "sign_stop")
        c:put(-8, 6, "flood_s")
        c:put(9, 6, "flood_s")
        c:put(-11, 4, "flagpole")
        c:put(-11, 5, "flag")
        c:put(13, 5, f == 1 and "truck_camo" or "truck_camo_e")
        c:put(-13, 6, "jersey_s")
        c:put(10, 6, "jersey_s")
        c:gateAt(-1, 4, 3)
        c:laneAt(-14, 14, 4)
        c:stamp("tent_barracks", -12, -12)
        c:stamp("tent_ops", 3, -12)
        c:stamp("tent_radio", 10, -10)
        c:box(2, -2, 8, 2, "garage", { gaps = { S = R.openAll(2, 8) }, room = false })
        c:put(5, 0, "truck_camo")
        c:put(-6, -2, "generator")
        c:put(-8, -2, "fuel_tank")
        H.fire(c, -4, -2)
        c:put(11, 0, "workbench")
        H.stock(c, 12, -3, "crate_mil", "munitions", 4)
        H.stock(c, 13, -3, "crate_mil_b", "munitions", 3)
        H.stock(c, 13, -1, "crate_mil", "rations", 3)
        H.put(c, 10, 2, "barrel_g")
        H.deck(c, -6, -1, -2, 1)
        H.scatter(c, -13, -4, 13, 2, 18, f, { "barrel_g", "pallet", "cone", "litter_a", "barrel_gb", "litter_b", "jersey_s", "tire" })
        S.bunkSpots(c, -12, -12, 5, 3)
        c:spot("radio", 12, -7)
        H.fireSpots(c, -4, -2)
        H.spots(c, "mess", { { -1, 1 }, { 0, 1 }, { 1, 1 }, { -2, 1 }, { 0, 2 } })
        H.spots(c, "work", { { 10, 1 }, { 11, 1 }, { 12, 1 }, { 10, 2 }, { 9, 1 } })
        H.crew(c, 8, {
            H.guard(-2, 5, "watch_day", "gunner"), H.guard(3, 5, "watch_night"), H.guard(-6, 3, "watch_dawn"),
            H.guard(7, 3, "watch_day"), H.sniper(-13, 2), H.patrol(0, -2, "watch_dawn", { { x = -9, y = 1 }, { x = 9, y = 1 }, { x = 9, y = -4 }, { x = -9, y = -4 } }),
            H.radio(12, -6, { x = 12, y = -7 }), H.cook(-3, -1, { x = -4, y = -2 }),
        })
    end,
})

Templates.define({
    id = "military_stores_m", family = "military", size = "M", label = "Fenced supply yard", flavours = 2, gen = 2, succeeds = "military_depot_m",
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 5, max = 5 }, minDay = 4,
    weight = 2, radio = false,
    seats = { "supply_depot", "fortified_field_base", "police_station" },
    build = function(c, f)
        c:box(-13, -9, 13, 6, "wire", { gaps = { S = R.openAll(-1, 1) }, room = false })
        c:put(-1, 7, "barrier")
        c:put(2, 7, "barrier_b")
        c:gateAt(0, 7, 2)
        c:laneAt(-13, 13, 7)
        c:box(-11, -8, -1, -2, "block", { gaps = { S = { [-6] = "door" }, E = { [-5] = "window" } } })
        c:floorBox(-11, -8, -1, -2, "floor_yard")
        c:box(2, -8, 10, -3, "garage", { gaps = { S = { [3] = "open" } } })
        c:put(f == 1 and 12 or -12, 2, "truck_camo")
        c:put(f == 1 and 12 or -12, 7, "truck_camo_e")
        for row = 0, 2 do
            for col = 0, 3 do
                local piece = (row + col + f) % 2 == 0 and "crate_mil" or "crate_mil_b"
                c:stockAt(-10 + col * 2, -7 + row * 2, piece, (col + row) % 2 == 0 and "munitions" or "rations", 3)
            end
        end
        for index = 0, 3 do c:stockAt(3 + index * 2, -7, index % 2 == 0 and "locker_mil" or "crate_mil", "hardware", 2) end
        c:put(5, -4, "workbench")
        c:put(-6, 4, "generator")
        c:put(-9, 4, "fuel_tank")
        c:put(-12, 5, "flood_e")
        c:put(12, 5, "flood_e")
        c:put(-3, 10, "sign_restricted")
        c:put(3, 10, "sign_warning")
        H.fire(c, 6, 1)
        H.deck(c, 4, 3, 8, 5)
        H.scatter(c, -12, -8, 12, 5, 16, f, { "pallet", "barrel_g", "cone", "litter_a", "barrel_gb", "tire", "litter_b" })
        H.bags(c, 3, 3, 5, 3, 5)
        H.fireSpots(c, 6, 1)
        H.spots(c, "mess", { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 1, 2 } })
        H.spots(c, "work", { { 1, -1 }, { 2, -1 }, { 3, -1 }, { 0, -1 } })
        H.crew(c, 5, { H.guard(-2, 5, "watch_day", "gunner"), H.guard(3, 5, "watch_night"),
            H.patrol(0, 0, "watch_dawn"), H.sniper(12, 4), H.cook(4, 2, { x = 6, y = 1 }) })
    end,
})

function S.road(c, f, cfg)
    local half, front = cfg.half, cfg.front
    c:put(-half, front, f == 1 and "cruiser" or "cruiser_n")
    c:put(half, front - 1, f == 1 and "cruiser_n" or "cruiser")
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
    local bx = f == 1 and 3 or -7
    c:box(bx, front - 7, bx + 4, front - 3, "block", { gaps = { S = { [bx] = "window", [bx + 2] = "window", [bx + 3] = "door" } } })
    c:floorBox(bx, front - 7, bx + 4, front - 3, "floor_tile")
    c:put(bx, front - 7, "desk_s")
    c:put(bx, front - 6, "chair_n")
    c:put(bx + 4, front - 7, "lamp_b")
    c:stockAt(bx + 4, front - 5, "cabinet", "munitions", 3)
    c:stockAt(bx + 4, front - 4, "chest_s", "medicine", 2)
    c:box(-bx - 2 + (f == 1 and -4 or 4), front - 7, -bx - 2 + (f == 1 and 0 or 8), front - 4, "wire",
        { gaps = { S = { [-bx - 2 + (f == 1 and -2 or 6)] = "open" } } })
    c:stockAt(-bx - 2 + (f == 1 and -3 or 5), front - 7, "locker_blue", "munitions", 2)
    H.fire(c, -1, front - 9)
    c:put(f == 1 and -9 or 9, front - 7, "bbq")
    H.scatter(c, -half, front - 11, half, front + 3, 8 + cfg.crew * 2, f, { "cone", "litter_a", "litter_b", "tire", "cone_b", "litter_c", "barrel_g" })
    H.bags(c, cfg.bagX or -6, front - 12, cfg.crew, 1, 5)
    H.fireSpots(c, -1, front - 9)
    H.spots(c, "mess", { { 0, front - 2 }, { 1, front - 2 }, { -1, front - 2 }, { 2, front - 2 }, { 3, front - 2 } })
    H.spots(c, "work", { { -4, front - 3 }, { -5, front - 3 }, { -3, front - 3 }, { -4, front - 4 }, { -2, front - 3 } })
end

Templates.define({
    id = "police_roadblock_s", family = "law", size = "S", label = "Cruiser roadblock", flavours = 2, gen = 2, succeeds = "police_control_s",
    lifetime = { minHours = 72, maxHours = 168 }, garrison = { min = 3, max = 3 }, minDay = 1,
    weight = 3, radio = false, siting = { road = "near" },
    seats = { "police_station", "sturdy_house", "supply_depot" },
    build = function(c, f)
        S.road(c, f, { half = 7, front = 3, crew = 3 })
        H.crew(c, 3, { H.guard(-2, 2, "watch_day", "gunner"), H.guard(3, 2, "watch_night"), H.patrol(0, -2, "watch_dawn") })
    end,
})

Templates.define({
    id = "police_roadblock_m", family = "law", size = "M", label = "Checkpoint with cells", flavours = 2, gen = 2, succeeds = "police_control_m",
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 7, max = 7 }, minDay = 3,
    weight = 3, radio = true, siting = { road = "near" },
    seats = { "police_station", "sturdy_house", "supply_depot" },
    build = function(c, f)
        S.road(c, f, { half = 9, front = 6, crew = 7, bagX = -8 })
        c:stamp("tent_radio", f == 1 and 11 or -16, -10)
        c:put(f == 1 and -12 or 12, 3, "pickup")
        c:spot("radio", f == 1 and 13 or -14, -7)
        H.crew(c, 7, { H.guard(-2, 5, "watch_day", "gunner"), H.guard(3, 5, "watch_night"), H.guard(-6, 2, "watch_dawn"),
            H.patrol(0, -2, "watch_dawn"), H.guard(6, 2, "watch_day"), H.guard(-6, 3, "watch_night"),
            H.radio(f == 1 and 13 or -14, -6, { x = f == 1 and 13 or -14, y = -7 }) })
    end,
})

Templates.define({
    id = "police_precinct_m", family = "law", size = "M", label = "Field precinct", flavours = 2, gen = 2, succeeds = "police_station_m",
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 8, max = 8 }, minDay = 5,
    weight = 2, radio = true,
    seats = { "police_station", "sturdy_house", "supply_depot" },
    build = function(c, f)
        c:box(-13, -10, 13, 4, "wire", { gaps = { S = R.openAll(-1, 1) }, room = false })
        c:gateAt(-1, 5, 3)
        c:laneAt(-13, 13, 5)
        c:put(-9, 8, f == 1 and "cruiser" or "cruiser_n")
        c:put(10, 8, f == 1 and "cruiser_n" or "cruiser")
        c:put(-4, 7, "jersey_s")
        c:put(5, 7, "jersey_e")
        c:put(-3, 9, "sign_stop")
        c:put(3, 9, "sign_stop_e")
        c:put(-13, 7, "flood_s")
        c:put(13, 7, "flood_s")
        c:box(-11, -9, 0, -2, "block", { gaps = { S = { [-6] = "door", [-9] = "window", [-3] = "window" }, N = { [-5] = "window" } },
            cuts = { { axis = "W", at = -5, gaps = { [-4] = "door" } }, { axis = "N", at = -5, gaps = { [-9] = "door" } } } })
        c:floorBox(-11, -9, 0, -2, "floor_tile")
        c:put(-9, -4, "desk_s")
        c:put(-9, -3, "chair_n")
        c:put(-8, -4, "radio_ham")
        c:spot("radio", -8, -3)
        c:put(-4, -9, "map_board")
        c:stockAt(-3, -7, "cabinet", "munitions", 3)
        c:stockAt(-2, -7, "locker_blue", "munitions", 2)
        c:stockAt(-10, -8, "locker_blue", "hardware", 2)
        c:put(-8, -8, "bench_s")
        c:stockAt(-2, -4, "chest_s", "medicine", 2)
        c:box(3, -9, 10, -2, "block", { gaps = { S = { [6] = "door" } }, cuts = { { axis = "W", at = 6, gaps = { [-5] = "door" } } } })
        c:floorBox(3, -9, 10, -2, "floor_tile")
        for index = 0, 2 do c:put(4 + index, -8, "bunk") end
        for index = 0, 2 do c:spot("bunk", 4 + index, -8) end
        c:put(8, -8, "bunk")
        c:spot("bunk", 8, -8)
        c:put(9, -8, "bunk")
        c:spot("bunk", 9, -8)
        c:put(10, -4, "sink")
        c:stockAt(8, -3, "locker_blue", "rations", 2)
        c:put(11, 2, "pickup")
        c:put(-6, 3, "generator")
        H.fire(c, 4, 1)
        c:put(8, 0, "bbq")
        H.deck(c, 2, 0, 6, 2)
        H.scatter(c, -12, -1, 12, 4, 14, f, { "cone", "litter_a", "litter_b", "tire", "cone_b", "litter_c", "barrel_g" })
        H.bags(c, -10, 0, 3, 1, 3)
        H.fireSpots(c, 4, 1)
        H.spots(c, "mess", { { -2, 1 }, { -1, 1 }, { 0, 1 }, { -2, 2 }, { -1, 2 } })
        H.spots(c, "work", { { -8, 2 }, { -7, 2 }, { -6, 2 }, { -9, 2 }, { -5, 2 } })
        H.crew(c, 8, { H.guard(-2, 3, "watch_day", "gunner"), H.guard(2, 3, "watch_night"), H.guard(-6, 3, "watch_dawn"),
            H.patrol(0, 1, "watch_dawn", { { x = -9, y = 1 }, { x = 9, y = 1 }, { x = 9, y = 3 }, { x = -9, y = 3 } }),
            H.guard(6, 3, "watch_day"), H.guard(-6, 1, "watch_night"),
            H.radio(-7, -3, { x = -8, y = -4 }), H.cook(5, 1, { x = 4, y = 1 }) })
    end,
})
