require "ProjectALife/Outposts/ALifeOutpostTemplateV2Folk"
require "ProjectALife/Outposts/ALifeOutpostTemplateV2State"

ProjectALife = ProjectALife or {}

local Templates = ProjectALife.OutpostTemplates
local H = Templates.layout
local R = Templates.raidKit
local G = {}
Templates.grandKit = G

function G.room(c, x1, y1, x2, y2, family, gaps, floor)
    c:box(x1, y1, x2, y2, family, { gaps = gaps })
    if floor ~= false then c:floorBox(x1, y1, x2, y2, floor or "floor_tile") end
end

function G.bunks(c, xs, y)
    for _, x in ipairs(xs) do
        c:put(x, y, "bunk")
        c:spot("bunk", x, y)
    end
end

function G.base(c, f)
    c:box(-21, -16, 21, 16, "block", { gaps = { S = R.openAll(-1, 1) }, room = false })
    c:gateAt(-1, 17, 3)
    c:laneAt(-21, 21, 17)
    G.room(c, -20, -15, -9, -9, "block", { S = { [-14] = "door", [-18] = "window", [-11] = "window" } }, "floor_oak")
    G.bunks(c, { -19, -17, -15, -13, -11 }, -15)
    G.bunks(c, { -19, -17, -15 }, -12)
    c:stockAt(-10, -15, "locker_blue", "hardware", 2)
    c:stockAt(-10, -14, "locker_blue", "rations", 2)
    c:put(-13, -10, "lamp_b")
    G.room(c, -6, -15, 2, -9, "block", { S = { [-2] = "door", [-5] = "window" } })
    c:put(-5, -15, "map_board")
    c:put(-1, -15, "desk_s")
    c:put(-1, -14, "chair_n")
    c:put(0, -15, "radio_ham")
    c:spot("radio", 0, -14)
    c:put(-4, -12, "table_oak")
    c:put(-4, -11, "chair_n")
    c:stockAt(2, -15, "cabinet", "munitions", 3)
    c:stockAt(2, -14, "cabinet", "hardware", 2)
    G.room(c, 5, -15, 14, -9, "block", { S = { [9] = "door", [6] = "window", [12] = "window" } })
    for _, x in ipairs({ 6, 8, 10 }) do c:put(x, -15, "sickbed") end
    c:spot("bunk", 6, -15)
    c:spot("bunk", 8, -15)
    c:stockAt(13, -15, "drawers_med", "medicine", 4)
    c:stockAt(14, -13, "chest_s", "medicine", 3)
    c:put(12, -9, "sink")
    G.room(c, -20, -5, -9, -1, "block", { S = { [-14] = "door", [-18] = "window" } })
    c:stockAt(-20, -5, "stove", "rations", 2)
    c:stockAt(-19, -5, "fridge_w", "rations", 3)
    c:put(-17, -5, "sink")
    c:put(-16, -3, "table_dark")
    c:put(-16, -2, "bench_s")
    c:put(-12, -3, "table_dark")
    c:put(-12, -2, "bench_s")
    G.room(c, -6, -5, 5, 1, "garage", { S = R.openAll(-2, 1) }, "floor_yard")
    c:put(0, -2, "truck_camo")
    c:put(-5, -5, "workbench")
    c:stockAt(5, -5, "locker_mil", "hardware", 3)
    c:stockAt(5, -4, "shelf_corner", "hardware", 3)
    G.room(c, 9, -5, 18, 1, "block", { S = { [13] = "door" } }, "floor_yard")
    for col = 0, 3 do
        c:stockAt(10 + col * 2, -5, col % 2 == 0 and "crate_mil" or "crate_mil_b", "munitions", 4)
        c:stockAt(10 + col * 2, -3, col % 2 == 0 and "crate_mil_b" or "crate_mil", "munitions", 3)
    end
    c:stockAt(18, -5, "locker_mil", "munitions", 4)
    c:box(6, 11, 9, 14, "block", { gaps = { S = { [7] = "door", [9] = "window" } } })
    c:floorBox(6, 11, 9, 14, "floor_tile")
    c:put(6, 11, "desk_s")
    c:put(6, 12, "chair_n")
    H.gateLine(c, 8, -6, 6, -4, -3, "jersey_s", "jersey_s")
    c:put(-6, 14, "flagpole")
    c:put(-6, 15, "flag")
    c:put(-9, 18, "sign_restricted")
    c:put(9, 18, "sign_warning")
    c:put(-3, 19, "sign_stop")
    c:put(-3, 18, "flood_s")
    c:put(4, 18, "flood_s")
    c:put(17, 11, "generator")
    c:put(19, 11, "fuel_tank")
    c:put(19, 13, "barrel_g")
    c:put(17, 14, "barrel_gb")
    c:put(-19, 14, f == 1 and "truck_camo_e" or "truck_camo")
    H.fire(c, -10, 8)
    c:put(-6, 7, "bbq")
    H.deck(c, -12, 7, -8, 9)
    H.fireSpots(c, -10, 8)
    for _, at in ipairs({ { -15, 5 }, { 15, 5 }, { 15, 13 }, { -15, 13 }, { -18, -7 }, { 18, -7 }, { 18, 3 }, { -18, 3 } }) do
        c:take(at[1], at[2])
    end
    H.spots(c, "mess", { { -14, 0 }, { -13, 0 }, { -12, 0 }, { -15, 0 }, { -11, 0 } })
    H.spots(c, "work", { { -1, 4 }, { 0, 4 }, { 1, 4 }, { 2, 4 }, { -2, 4 } })
    H.scatter(c, -20, 3, 20, 15, 12, f, { "pallet", "barrel_g", "cone", "litter_a", "barrel_gb", "tire", "litter_b" })
    H.crew(c, 12, {
        H.guard(-3, 15, "watch_day", "gunner"), H.guard(3, 15, "watch_night"), H.guard(-8, 15, "watch_dawn"),
        H.sniper(-20, 15), H.sniper(20, 15),
        H.patrol(0, 6, "watch_dawn", { { x = -15, y = 5 }, { x = 15, y = 5 }, { x = 15, y = 13 }, { x = -15, y = 13 } }),
        H.patrol(-3, -7, "watch_dawn", { { x = -18, y = -7 }, { x = 18, y = -7 }, { x = 18, y = 3 }, { x = -18, y = 3 } }),
        H.radio(-1, -13, { x = 0, y = -14 }), H.cook(-15, -4, { x = -16, y = -3 }),
        H.guard(8, 14, "watch_day"), H.guard(-5, -7, "watch_night"), H.guard(12, 8, "watch_day"),
    })
end

Templates.define({
    id = "military_base_l", family = "military", size = "L", label = "Walled base", flavours = 2, gen = 2,
    lifetime = { minHours = 168, maxHours = 336 }, garrison = { min = 12, max = 12 }, minDay = 16,
    weight = 1, radio = true,
    seats = { "fortified_field_base", "supply_depot", "police_station" },
    build = function(c, f) G.base(c, f) end,
})

Templates.pieces.sign_clinic = { { "tile", "location_community_medical_01_80" }, { "tile", "location_community_medical_01_81", dx = 1 } }

function G.clinic(c, f)
    c:box(-9, -6, 9, 4, "block", {
        gaps = { S = { [0] = "door", [-6] = "window", [6] = "window" }, N = { [-6] = "window", [0] = "window", [6] = "window" } },
        cuts = { { axis = "N", at = -1, gaps = { [-6] = "door", [0] = "door", [6] = "door" } },
            { axis = "W", at = -3, gaps = { [-4] = "door", [2] = "door" } },
            { axis = "W", at = 3, gaps = { [-4] = "door", [2] = "door" } } },
    })
    c:floorBox(-9, -6, 9, 4, "floor_tile")
    c:put(-8, -6, "sickbed")
    c:spot("bunk", -8, -6)
    c:stockAt(-5, -6, "drawers_med", "medicine", 4)
    c:put(-5, -4, "sink")
    c:put(-7, -3, "chair_n")
    c:put(-2, -6, "sickbed")
    c:spot("bunk", -2, -6)
    c:put(0, -6, "sickbed")
    c:spot("bunk", 0, -6)
    c:put(5, -6, "sickbed")
    c:spot("bunk", 5, -6)
    c:put(7, -6, "sickbed")
    c:spot("bunk", 7, -6)
    c:stockAt(9, -4, "chest_s", "medicine", 3)
    c:stockAt(-9, 0, "shelf_corner", "medicine", 4)
    c:stockAt(-8, 3, "drawers_med", "medicine", 4)
    c:stockAt(-5, 3, "locker_blue", "medicine", 3)
    c:put(-9, 3, "lamp_b")
    c:put(-1, 0, "desk_s")
    c:put(-1, 1, "chair_n")
    c:put(0, 0, "radio_ham")
    c:spot("radio", 0, 1)
    c:put(-2, 3, "bench_s")
    c:put(1, 3, "bench_s")
    c:put(1, -1, "map_board")
    c:put(5, -1, "toilet")
    c:put(8, -1, "toilet")
    c:put(6, 2, "sink")
    c:box(-14, -11, 14, 9, "lowwood", { gaps = { S = R.openAll(-1, 1) }, room = false })
    c:gateAt(-1, 10, 3)
    c:laneAt(-14, 14, 10)
    c:put(-2, 5, "sign_clinic")
    c:put(f == 1 and -12 or 12, 6, "ambulance_wreck")
    c:put(-3, 12, "cone")
    c:put(3, 12, "cone_b")
    c:put(-14, 10, "lamp_a")
    c:put(15, 10, "lamp_a")
    c:put(12, -8, "generator")
    c:put(-12, -8, "bbq")
    H.fire(c, 9, 7)
    for index = 0, 2 do c:put(-12 + index * 2, -9, "flowerbed") end
    c:put(-11, 4, "bench_e")
    H.scatter(c, -13, -10, 13, 8, 8, f, { "pallet", "litter_a", "litter_b", "cone", "litter_c" })
    H.bags(c, 10, -3, 2, f, 2)
    H.fireSpots(c, 9, 7)
    H.spots(c, "mess", { { 4, 6 }, { 5, 6 }, { 6, 6 }, { 4, 7 }, { 5, 7 } })
    H.spots(c, "work", { { -6, 6 }, { -5, 6 }, { -4, 6 }, { -6, 7 }, { -5, 7 } })
    H.crew(c, 7, {
        H.guard(-3, 8, "static_guard"), H.guard(3, 8, "static_guard"), H.guard(12, 8, "watch_dawn"),
        H.radio(1, 1, { x = 0, y = 0 }), H.cook(7, 5, { x = 9, y = 7 }),
        H.patrol(0, 6, "watch_dawn"), H.guard(-12, 8, "watch_day"),
    })
end

Templates.define({
    id = "settler_clinic_m", family = "settler", size = "M", label = "Walk-in clinic", flavours = 2, gen = 2,
    lifetime = { minHours = 120, maxHours = 288 }, garrison = { min = 7, max = 7 }, minDay = 4,
    weight = 2, radio = true, siting = { road = "near" },
    seats = { "field_hospital", "forest_camp", "sturdy_house", "supply_depot" },
    build = function(c, f) G.clinic(c, f) end,
})

function G.scrapyard(c, f)
    c:box(-18, -12, 18, 12, "plate", { gaps = { S = R.openAll(-1, 0) }, room = false })
    c:gateAt(-1, 13, 2)
    c:laneAt(-18, 18, 13)
    c:box(-17, -11, -6, -4, "garage", { gaps = { S = { [-12] = "open", [-11] = "open", [-10] = "open", [-8] = "open" } } })
    c:floorBox(-17, -11, -6, -4, "floor_yard")
    c:put(-12, -3, "garage_door")
    c:put(-11, -8, f == 1 and "wreck_van" or "wreck_police")
    c:put(-16, -11, "workbench")
    c:stockAt(-7, -11, "shelf_corner", "scrap", 3)
    c:stockAt(-7, -10, "cabinet_hw", "hardware", 3)
    c:box(-4, -11, 6, -5, "wood", { gaps = { S = { [-1] = "door", [4] = "window" }, N = { [1] = "window" } } })
    c:floorBox(-4, -11, 6, -5, "floor_oak")
    for _, x in ipairs({ -3, -1, 1, 3 }) do
        c:put(x, -11, "bed")
        c:spot("bunk", x, -11)
    end
    c:stockAt(5, -11, "chest_n", "contraband", 3)
    c:stockAt(6, -9, "chest_w", "scrap", 2)
    c:put(5, -6, "lamp_b")
    c:box(9, -11, 17, -5, "wood", { gaps = { S = { [11] = "door", [15] = "window" } } })
    c:floorBox(9, -11, 17, -5, "floor_tile")
    c:stockAt(9, -11, "stove", "rations", 2)
    c:stockAt(10, -11, "fridge_w", "rations", 3)
    c:put(12, -11, "sink")
    c:put(13, -8, "table_dark")
    c:put(13, -7, "bench_s")
    c:put(15, -11, "table")
    c:put(15, -11, "radio_ham_b")
    c:spot("radio", 15, -10)
    c:box(-17, 1, -11, 6, "block", { gaps = { S = { [-14] = "door" } } })
    c:floorBox(-17, 1, -11, 6, "floor_yard")
    for col = 0, 2 do
        c:stockAt(-16 + col * 2, 1, col % 2 == 0 and "crate_mil" or "crate_mil_b", "munitions", 4)
        c:stockAt(-16 + col * 2, 3, col % 2 == 0 and "crate_mil_b" or "crate_mil", "contraband", 3)
    end
    c:box(13, 1, 17, 4, "wood", { gaps = { S = { [14] = "door" } } })
    c:floorBox(13, 1, 17, 4, "floor_tile")
    c:put(13, 1, "toilet")
    c:put(15, 1, "sink")
    c:put(5, 4, f == 1 and "wreck_car" or "wreck_suv")
    c:put(-3, 5, f == 1 and "wreck_suv" or "wreck_car_n")
    c:put(0, 15, "sign_warning")
    c:put(-6, 14, "skull_pole")
    c:put(5, 14, "skull_pole_b")
    H.gateLine(c, 9, -5, 5, -1, 0, "barrier", "barrier_b")
    H.fire(c, 9, 6)
    c:put(16, 8, "bbq")
    H.fireSpots(c, 9, 6)
    for index = 0, 3 do c:nearPut(-15 + index * 3, 10, index % 2 == 0 and "tires" or "pallet", 1) end
    c:put(-18, 13, "flood_s")
    c:put(19, 13, "flood_s")
    H.scatter(c, -17, 7, 17, 11, 12, f, { "tires", "litter_a", "barrel_g", "litter_d", "pallet", "litter_b", "tire" })
    H.bags(c, -9, 7, 4, f, 4)
    H.spots(c, "mess", { { 12, -9 }, { 11, -9 }, { 12, -6 }, { 11, -6 }, { 14, -6 } })
    H.spots(c, "work", { { -14, -7 }, { -13, -7 }, { -15, -7 }, { -12, -7 }, { -16, -7 } })
    H.crew(c, 10, {
        H.guard(-3, 11, "watch_day", "gunner"), H.guard(3, 11, "watch_night"), H.guard(-10, 11, "watch_dawn"),
        H.sniper(-17, 11), H.sniper(17, 11),
        H.patrol(0, 3, "watch_dawn", { { x = -8, y = 3 }, { x = 8, y = 3 }, { x = 8, y = 9 }, { x = -8, y = 9 } }),
        H.radio(14, -9, { x = 15, y = -11 }), H.cook(12, -8, { x = 13, y = -8 }),
        H.guard(8, 11, "watch_day"), H.guard(-6, 3, "watch_night"),
    })
end

Templates.define({
    id = "brigand_scrapyard_l", family = "brigand", size = "L", label = "Occupied scrapyard", flavours = 2, gen = 2,
    lifetime = { minHours = 168, maxHours = 336 }, garrison = { min = 10, max = 10 }, minDay = 14,
    weight = 1, radio = true,
    seats = { "fortified_field_base", "supply_depot", "alexandria" },
    build = function(c, f) G.scrapyard(c, f) end,
})

function G.settlement(c, f)
    local F = Templates.folkKit
    c:box(-18, -14, 18, 14, "lowwood", { gaps = { S = R.openAll(-1, 1) }, room = false })
    c:gateAt(-1, 15, 3)
    c:laneAt(-18, 18, 15)
    F.farmhouse(c, -16, -13, -8, -8, true)
    F.farmhouse(c, 8, -13, 16, -8, true)
    c:box(-5, -13, 5, -7, "wood", { gaps = { S = { [0] = "door", [-3] = "window", [3] = "window" } } })
    c:floorBox(-5, -13, 5, -7, "floor_tile")
    c:stockAt(-5, -13, "stove", "rations", 3)
    c:stockAt(-4, -13, "fridge_w", "rations", 3)
    c:put(-2, -13, "sink")
    c:put(-2, -10, "table_oak")
    c:put(2, -10, "table_oak")
    c:put(-2, -9, "bench_s")
    c:put(2, -9, "bench_s")
    c:stockAt(5, -13, "shelf_corner", "rations", 3)
    c:box(-16, -4, -11, 0, "wood", { gaps = { S = { [-14] = "door" } } })
    c:floorBox(-16, -4, -11, 0, "floor_yard")
    c:put(-16, -4, "workbench")
    c:stockAt(-11, -4, "cabinet_hw", "hardware", 3)
    c:stockAt(-11, -3, "chest_s", "hardware", 2)
    c:box(11, -4, 17, 0, "block", { gaps = { S = { [13] = "door" } } })
    c:floorBox(11, -4, 17, 0, "floor_yard")
    c:stockAt(11, -4, "shelf_corner", "rations", 4)
    c:stockAt(12, -4, "crate_food", "rations", 3)
    c:stockAt(17, -4, "crate_food", "tradegoods", 3)
    c:box(-4, -3, 1, 0, "wood", { gaps = { S = { [-2] = "door" } } })
    c:floorBox(-4, -3, 1, 0, "floor_tile")
    c:put(-4, -3, "toilet")
    c:put(-2, -3, "toilet")
    c:put(0, -3, "sink")
    F.garden(c, f, -14, 4, 8, 3)
    c:put(-10, 9, "scarecrow_gate")
    c:put(-15, 9, "flowerbed")
    c:put(6, 3, "burn_barrel")
    c:put(7, 3, "burn_barrel")
    c:put(16, 6, "generator")
    c:put(17, 8, "fuel_tank")
    c:put(-3, 16, "cone")
    c:put(-18, 15, "lamp_a")
    c:put(19, 15, "lamp_a")
    H.fire(c, 8, 7)
    c:put(12, 10, "bbq")
    c:ringSpots("fire", 8, 7, 10, 4)
    for index = 0, 5 do c:nearSpot("field", -13 + index, 11, 2) end
    H.spots(c, "mess", { { -3, -5 }, { -2, -5 }, { -1, -5 }, { 0, -5 }, { 1, -5 } })
    H.spots(c, "work", { { -15, 2 }, { -14, 2 }, { -13, 2 }, { -12, 2 }, { -16, 2 } })
    H.scatter(c, -17, 1, 17, 13, 10, f, { "hay", "hay_b", "pallet", "litter_a", "barrel_g", "litter_d" })
    H.bags(c, 9, 10, 2, f, 2)
    H.crew(c, 12, {
        { x = -10, y = 7, role = "farm", program = "farmer", face = { x = -10, y = 9 } },
        { x = -6, y = 7, role = "farm", program = "farmer", face = { x = -6, y = 9 } },
        H.guard(-3, 13, "watch_day"), H.guard(3, 13, "watch_night"), H.guard(-12, 13, "watch_dawn"),
        H.sniper(-17, 13), H.sniper(17, 13), H.patrol(0, 4, "watch_dawn"),
        H.cook(-1, -5, { x = 0, y = -8 }), H.guard(12, 13, "watch_day"), H.guard(-9, 4, "watch_night"),
        H.patrol(5, 8, "watch_dawn"),
    })
end

Templates.define({
    id = "settler_settlement_l", family = "settler", size = "L", label = "Farm settlement", flavours = 2, gen = 2,
    lifetime = { minHours = 168, maxHours = 336 }, garrison = { min = 12, max = 12 }, minDay = 12,
    weight = 1, radio = false,
    seats = { "forest_camp", "sturdy_house", "holdout_house", "supply_depot", "alexandria" },
    build = function(c, f) G.settlement(c, f) end,
})
