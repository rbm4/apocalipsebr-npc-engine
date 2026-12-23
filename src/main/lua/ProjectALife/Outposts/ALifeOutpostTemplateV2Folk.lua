require "ProjectALife/Outposts/ALifeOutpostTemplateV2Raid"

ProjectALife = ProjectALife or {}

local Templates = ProjectALife.OutpostTemplates
local H = Templates.layout
local R = Templates.raidKit
local F = {}
Templates.folkKit = F

function F.garden(c, f, x1, y1, cols, rows)
    local kinds = { "crop_a", "crop_b", "crop_c", "crop_d" }
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            if (col + row) % 3 ~= 2 then c:put(x1 + col, y1 + row * 2, kinds[(col + row + f) % 4 + 1]) end
        end
    end
end

function F.farmhouse(c, x1, y1, x2, y2, big)
    local mid = x1 + 3
    c:box(x1, y1, x2, y2, "wood", {
        gaps = { S = { [x1 + 1] = "window", [mid + 1] = "door", [x2 - 1] = "window" }, N = { [mid + 1] = "window" } },
        cuts = { { axis = "W", at = mid, gaps = { [y2 - 1] = "door" } } },
    })
    c:floorBox(x1, y1, mid - 1, y2, "floor_oak")
    c:floorBox(mid, y1, x2, y2, "floor_tile")
    c:put(x1, y1, "bed")
    c:spot("bunk", x1, y1)
    c:put(x1 + 1, y1, "bed")
    c:spot("bunk", x1 + 1, y1)
    c:put(x1 + 2, y1, "lamp_b")
    c:stockAt(x1, y2, "shelf_corner", "hardware", 2)
    c:stockAt(x2, y1, "stove", "rations", 2)
    c:stockAt(x2 - 1, y1, "fridge_w", "rations", 3)
    c:put(x2 - 3, y1, "sink")
    c:put(mid + 1, y1 + 2, "table_oak")
    c:put(mid + 1, y1 + 3, "chair_n")
    c:put(mid + 3, y1 + 3, "chair_w")
    if big then
        c:put(x1, y1 + 3, "bed")
        c:spot("bunk", x1, y1 + 3)
        c:put(x1 + 1, y1 + 3, "bed")
        c:spot("bunk", x1 + 1, y1 + 3)
    end
end

function F.homestead(c, f, cfg)
    local hx, top, bottom = cfg.hx, cfg.top, cfg.bottom
    c:box(-hx, top, hx, bottom, "lowwood", { gaps = { S = R.openAll(-1, 1) }, room = false })
    c:gateAt(-1, bottom + 1, 3)
    c:laneAt(-hx, hx, bottom + 1)
    c:put(-3, bottom + 3, "cone")
    c:put(-hx - 1, bottom + 1, "lamp_a")
    c:put(hx + 2, bottom + 1, "lamp_a")
    c:put(2, bottom + 3, "scarecrow_gate")
    local hx1 = -hx + 2
    F.farmhouse(c, hx1, top + 2, hx1 + 8, top + 7, cfg.big)
    F.garden(c, f, 2, top + 2, 7, 3)
    c:put(5, top + 9, "flowerbed")
    c:put(-hx + 1, bottom - 2, "burn_barrel")
    c:put(-hx + 2, bottom - 2, "burn_barrel")
    c:nearPut(-hx + 4, bottom - 3, "drying_rack", 2)
    c:put(hx - 2, top + 1, "skull_pole_c")
    H.fire(c, hx - 5, bottom - 4)
    c:put(hx - 3, bottom - 6, "bbq")
    for index = 0, cfg.tents - 1 do H.tent(c, 1 + index * 4, bottom - 8) end
    H.stock(c, hx - 1, bottom - 3, "crate_food", "rations", 3)
    H.stock(c, hx - 2, bottom - 3, "chest_w", "medicine", 2)
    H.stock(c, -hx + 2, top + 9, "cabinet_hw", "hardware", 2)
    if cfg.radio then
        c:put(hx - 4, top + 1, "table")
        c:put(hx - 4, top + 1, "radio_ham_b")
        c:spot("radio", hx - 5, top + 1)
    end
    if cfg.barn then
        c:box(-hx + 2, bottom - 7, -hx + 8, bottom - 4, "tallwood", { gaps = { S = { [-hx + 4] = "open", [-hx + 5] = "open" } } })
        c:floorBox(-hx + 2, bottom - 7, -hx + 8, bottom - 4, "floor_yard")
        c:stockAt(-hx + 2, bottom - 7, "crate_food", "tradegoods", 3)
        c:put(-hx + 7, bottom - 6, "workbench")
    end
    H.deck(c, hx - 8, bottom - 6, hx - 5, bottom - 3)
    H.scatter(c, -hx + 1, top + 10, hx - 1, bottom - 1, 6 + cfg.crew * 2, f,
        { "hay", "hay_b", "pallet", "litter_a", "barrel_g", "litter_d", "litter_b", "boulder_c" })
    H.bags(c, hx - 11, bottom - 9, cfg.crew - (cfg.big and 4 or 2), f, 4)
    H.fireSpots(c, hx - 5, bottom - 4)
    for index = 0, 5 do c:nearSpot("field", 2 + index, top + 8, 2) end
    H.spots(c, "mess", { { hx - 8, bottom - 2 }, { hx - 7, bottom - 2 }, { hx - 6, bottom - 2 }, { hx - 8, bottom - 1 }, { hx - 7, bottom - 1 } })
    H.spots(c, "work", { { -hx + 4, bottom - 1 }, { -hx + 5, bottom - 1 }, { -hx + 6, bottom - 1 }, { -hx + 7, bottom - 1 } })
    local gy = bottom
    local list = {
        { x = 4, y = top + 8, role = "farm", program = "farmer", face = { x = 4, y = top + 10 } },
        H.guard(-2, gy, "watch_day"), H.guard(2, gy, "watch_night"), H.guard(hx - 3, gy - 1, "watch_dawn"),
        { x = hx - 4, y = top + 2, role = "radio", program = "radio_op", face = { x = hx - 4, y = top + 1 } },
        H.patrol(0, bottom - 4, "watch_dawn"), H.guard(-hx + 3, gy - 1, "watch_day"), H.guard(hx - 2, gy - 3, "watch_night"),
    }
    if not cfg.radio then list[5] = H.patrol(-3, bottom - 3, "watch_dawn") end
    H.crew(c, cfg.crew, list)
end

Templates.pieces.scarecrow_gate = { { "tile", "location_farm_accesories_01_36", solid = true } }

Templates.define({
    id = "settler_homestead_s", family = "settler", size = "S", label = "Homestead", flavours = 2, gen = 2, succeeds = "settler_farm_s",
    lifetime = { minHours = 96, maxHours = 240 }, garrison = { min = 4, max = 4 }, minDay = 1,
    weight = 3, radio = false, seats = { "forest_camp", "sturdy_house", "holdout_house", "supply_depot" },
    build = function(c, f) F.homestead(c, f, { hx = 10, top = -9, bottom = 8, tents = 1, crew = 4 }) end,
})

Templates.define({
    id = "settler_homestead_m", family = "settler", size = "M", label = "Farm with barn", flavours = 2, gen = 2, succeeds = "settler_farm_m",
    lifetime = { minHours = 120, maxHours = 288 }, garrison = { min = 8, max = 8 }, minDay = 5,
    weight = 2, radio = true, seats = { "forest_camp", "sturdy_house", "holdout_house", "supply_depot", "alexandria" },
    build = function(c, f) F.homestead(c, f, { hx = 13, top = -11, bottom = 10, tents = 2, crew = 8, big = true, radio = true, barn = true }) end,
})

function F.market(c, f, cfg)
    local stalls = cfg.stalls
    c:put(-cfg.hx - 2, 0, f == 1 and "stepvan" or "wagon")
    c:put(cfg.hx + 2, 0, "pickup")
    c:put(-1, 8, "flag")
    c:put(1, 7, "cone")
    c:put(-cfg.hx - 2, 8, "lamp_a")
    c:put(cfg.hx + 2, 8, "lamp_a")
    c:put(-9, 10, "sign_stop")
    if not cfg.store then c:runN(-cfg.hx + 3, cfg.hx - 3, -8, "stone") end
    for index = 0, stalls - 1 do
        local sx = -6 + index * (cfg.hx > 9 and 6 or 7)
        c:put(sx - 1, -1, index % 2 == 0 and "table_oak" or "table_dark")
        c:put(sx, 0, "chair_n")
        c:stockAt(sx - 2, -3, "crate_food", "tradegoods", 3)
        c:stockAt(sx + 2, -3, index == 1 and "chest_s" or "crate_mil", index == 1 and "medicine" or "hardware", 2)
        c:put(sx - 1, -5, "bench_s")
    end
    c:put(-1, -6, "map_board")
    if cfg.store then
        c:box(-4, -14, 4, -9, "block", { gaps = { S = { [0] = "door", [-3] = "window", [3] = "window" } } })
        c:floorBox(-4, -14, 4, -9, "floor_tile")
        c:stockAt(-4, -14, "shelf_corner", "tradegoods", 3)
        c:stockAt(4, -14, "locker_mil", "hardware", 3)
        c:stockAt(-3, -14, "cabinet", "munitions", 2)
        c:put(2, -12, "table_dark")
        c:put(2, -12, "radio_ham")
        c:spot("radio", 1, -12)
    end
    local fy = cfg.store and -18 or -9
    H.fire(c, -2, fy)
    c:put(3, fy, "bbq")
    for index = 0, cfg.tents - 1 do H.tent(c, -cfg.hx + 2 + index * 5, fy - 3) end
    H.deck(c, -9, -3, 9, 1)
    H.scatter(c, -cfg.hx - 1, fy - 5, cfg.hx + 1, 8, 12 + cfg.crew * 2, f,
        { "pallet", "barrel_g", "litter_a", "hay", "litter_c", "cone", "litter_b" })
    H.bags(c, -6, fy - 7, cfg.crew, f, 4)
    H.fireSpots(c, -2, fy)
    H.spots(c, "mess", { { 5, fy + 1 }, { 6, fy + 1 }, { 5, fy + 2 }, { 6, fy + 2 }, { 7, fy + 1 } })
    H.spots(c, "work", { { 0, 3 }, { 1, 3 }, { 2, 3 }, { 3, 3 }, { -1, 3 } })
    local list = { H.guard(-2, 6, "watch_day"), H.guard(3, 6, "watch_night", "gunner"), H.guard(cfg.hx - 2, 3, "watch_dawn"),
        { x = 0, y = 1, role = "sit", program = "trader", face = H.look(0, 1) },
        H.guard(-cfg.hx + 2, 3, "watch_day"), H.guard(-4, 6, "watch_night"), H.guard(-cfg.hx, 5, "watch_dawn"),
        { x = 0, y = -4, role = "radio", program = "radio_op", face = { x = 1, y = -12 } } }
    if cfg.store then list[8] = { x = 0, y = -11, role = "radio", program = "radio_op", face = { x = 1, y = -12 }, exact = true } end
    H.crew(c, cfg.crew, list)
end

Templates.define({
    id = "trader_market_s", family = "trader", size = "S", label = "Market stalls", flavours = 2, gen = 2, succeeds = "trader_stop_s",
    lifetime = { minHours = 96, maxHours = 216 }, garrison = { min = 4, max = 4 }, minDay = 2,
    weight = 3, radio = false, siting = { road = "near" },
    seats = { "supply_depot", "forest_camp", "sturdy_house" },
    build = function(c, f) F.market(c, f, { hx = 8, stalls = 2, tents = 1, crew = 4 }) end,
})

Templates.define({
    id = "trader_market_m", family = "trader", size = "M", label = "Market with back store", flavours = 2, gen = 2, succeeds = "trader_stop_m",
    lifetime = { minHours = 120, maxHours = 264 }, garrison = { min = 8, max = 8 }, minDay = 6,
    weight = 2, radio = true, siting = { road = "near" },
    seats = { "supply_depot", "forest_camp", "sturdy_house", "alexandria" },
    build = function(c, f) F.market(c, f, { hx = 13, stalls = 3, tents = 2, crew = 8, store = true }) end,
})
