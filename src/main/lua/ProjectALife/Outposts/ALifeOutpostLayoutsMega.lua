require "ProjectALife/Outposts/ALifeOutpostLayouts"
require "ProjectALife/Outposts/ALifeOutpostLayoutsScrap"

ProjectALife = ProjectALife or {}

local Layouts = ProjectALife.OutpostLayouts

-- district fortress (mega_fortress): 121 x 107, main wall 112 x 97 at inset 4, districts per the FW-OUTPOSTS2 sketch
Layouts.mega = {}
local M = Layouts.mega

function M.walls(L)
    local kit = Layouts.kit
    L:corner("palisade", 4, 4)
    L:runN("palisade", 5, 115, 4)
    L:runW("palisade", 4, 5, 100)
    L:runW("palisade", 116, 4, 59)
    L:runW("plate", 116, 60, 70)
    L:runW("palisade", 116, 71, 100)
    L:runN("block", 4, 115, 101, { { at = 58, kind = "bigGate" } })
    L:cap("block", 116, 101)
    L:runN("wirelow", 1, 118, 1, { { at = 40, kind = "gap" }, { at = 41, kind = "gap" },
        { at = 90, kind = "gap" }, { at = 91, kind = "gap" } })
    L:runW("wirelow", 1, 2, 103, { { at = 30, kind = "gap" }, { at = 31, kind = "gap" } })
    L:runW("wirelow", 119, 2, 103)
    L:runN("wirelow", 1, 54, 104)
    L:runN("wirelow", 65, 118, 104)
    L:cap("wirelow", 119, 104)
    for _, at in ipairs({ { 20, 2 }, { 70, 2 }, { 101, 2 }, { 2, 40 }, { 2, 76 }, { 117, 30 }, { 117, 84 },
            { 30, 103 }, { 90, 103 } }) do
        L:cluster(at[1], at[2], kit.wrecks, 3, 1)
    end
    -- dog-leg: jersey row across the gate turns traffic west to the wire gap, barriers turn it back east
    for u = 57, 64 do L:prop(u, 103, kit.jersey) end
    for u = 52, 58 do L:prop(u, 105, kit.barrier) end
    L:prop(47, 105, kit.skulls[1])
    L:prop(73, 106, kit.skulls[2])
    L:zone("wire", 0, 0, 120, 3)
    L:zone("approach", 45, 102, 75, 106)
end

function M.towers(L)
    L:tower(6, 6, "S", "N")
    L:tower(76, 6, "S", "N")
    L:tower(109, 6, "S", "N")
    L:tower(6, 48, "S", "W")
    L:tower(110, 48, "S", "E")
    L:tower(6, 95, "N", "S")
    L:tower(110, 95, "N", "S")
    L:tower(46, 95, "N", "S")
    L:tower(69, 95, "N", "S")
    L:tower(68, 10, "S", "N")
end

function M.gatehouse(L)
    L:corner("block", 52, 92)
    L:runN("block", 53, 67, 92, { { at = 58, kind = "bigGate" } })
    L:runW("block", 52, 93, 100)
    L:runW("block", 68, 92, 100)
    L:lowCover(53, 55, 97)
    L:lowCover(64, 66, 97)
    L:spots("guard", { { 53, 96 }, { 55, 96 }, { 64, 96 }, { 66, 96 } }, { u = 59, v = 102 })
    L:ground(53, 93, 67, 100, Layouts.kit.concrete)
    L:zone("gatehouse", 46, 88, 74, 101)
    L:zone("guard", 52, 92, 68, 100)
end

function M.keep(L)
    L:corner("block", 46, 8)
    L:runN("block", 47, 74, 8)
    L:runW("block", 46, 9, 36)
    L:runW("block", 75, 8, 36)
    L:runN("block", 46, 74, 37, { { at = 59, kind = "gate" } })
    L:cap("block", 75, 37)
    L:room("hq", 49, 11, 12, 7, "block", { { side = "S", at = 54 }, { side = "N", at = 52, kind = "window" } })
    L:room("armoury", 49, 22, 9, 6, "block", { { side = "S", at = 53, kind = "metaldoor" } })
    L:room("officers", 61, 22, 10, 6, "wood", { { side = "S", at = 65 }, { side = "E", at = 24, kind = "window" } })
    L:propList({ { 50, 11, "mapBoard" }, { 53, 13, "desk" }, { 53, 14, "furniture_seating_indoor_01_8" },
        { 60, 11, "location_business_office_generic_01_16" }, { 49, 17, "furniture_shelving_01_16" },
        { 53, 22, "location_military_generic_01_0" }, { 54, 22, "location_military_generic_01_2" },
        { 55, 22, "location_military_generic_01_3" }, { 56, 22, "location_military_generic_01_5" },
        { 50, 26, "location_military_generic_01_22" }, { 51, 26, "location_military_generic_01_23" },
        { 57, 26, "furniture_tables_high_01_16" },
        { 62, 22, "bed" }, { 64, 22, "bed" }, { 66, 22, "bed" }, { 68, 22, "bed" }, { 70, 22, "wardrobe" },
        { 66, 31, Layouts.kit.flagpole }, { 67, 31, Layouts.kit.flag } })
    L:radio(58, 11)
    L:store(49, 22, "location_military_generic_01_4", "munitions", 6)
    L:store(50, 22, "location_military_generic_01_13", "munitions", 5)
    L:flood(56, 36, "S")
    L:lamp(56, 18, "N")
    L:spot(57, 12, "radio", nil, { u = 58, v = 11 })
    L:spots("guard", { { 57, 35 }, { 62, 35 } }, { u = 59, v = 40 })
    L:spot(55, 25, "work")
    L:spots("rest", { { 63, 25 }, { 67, 25 }, { 69, 26 } })
    L:ground(47, 29, 74, 36)
    L:zone("keep", 46, 8, 74, 36)
    L:zone("radio", 49, 11, 60, 17)
    L:zone("bunk", 61, 22, 70, 27)
end

function M.farm(L)
    L:garden(13, 6, 12, 8)
    L:garden(6, 16, 16, 8)
    L:room("barn", 27, 15, 9, 6, "wood", { { side = "S", at = 31 } })
    L:propList({ { 28, 15, "furniture_storage_02_16" }, { 29, 15, "furniture_storage_02_17" },
        { 30, 15, "furniture_storage_02_16" }, { 28, 19, "location_military_generic_01_6" },
        { 29, 19, "location_military_generic_01_6" }, { 34, 19, "industry_01_22" } })
    L:store(35, 15, "location_business_machinery_01_33", "hardware", 3)
    L:pen(25, 27, 9, 5, { "hen", "hen", "cow" })
    L:corner("railing", 30, 9)
    L:runN("railing", 31, 31, 9)
    L:runW("railing", 30, 10, 10)
    L:runW("railing", 32, 9, 10)
    L:runN("railing", 30, 31, 11)
    L:cap("railing", 32, 11)
    L:cluster(37, 18, Layouts.kit.hay, 3, 1)
    L:spot(32, 18, "work")
    L:lane(31, 22, 31, 25, 1)
    L:lane(31, 25, 35, 25, 1)
    L:lane(35, 25, 35, 38, 1)
    L:zone("farm", 5, 5, 40, 38)
    L:zone("work", 27, 15, 35, 20)
end

function M.clinic(L)
    L:room("clinic", 82, 10, 14, 7, "wood", { { side = "S", at = 88 }, { side = "N", at = 85, kind = "window" },
        { side = "N", at = 91, kind = "window" } })
    for _, u in ipairs({ 83, 85, 90, 92 }) do L:prop(u, 10, "sickbed") end
    L:propList({ { 93, 14, "furniture_tables_high_01_16" }, { 82, 16, "furniture_shelving_01_16" } })
    L:store(95, 10, "location_community_medical_01_37", "medicine", 5)
    L:tents({ { 83, 20 }, { 90, 20 }, { 84, 24 }, { 92, 23 } })
    L:corner("wirelow", 95, 30)
    L:runN("wirelow", 96, 98, 30)
    L:runW("wirelow", 95, 31, 32)
    L:runW("wirelow", 99, 30, 32)
    L:runN("wirelow", 95, 98, 33, { { at = 96, kind = "gap" } })
    L:cap("wirelow", 99, 33)
    L:prop(96, 31, "tent")
    L:spot(89, 13, "work")
    L:spots("rest", { { 86, 13 }, { 87, 22 } })
    L:ground(81, 18, 99, 28)
    L:lane(88, 18, 88, 38, 1)
    L:zone("clinic", 80, 9, 100, 38)
end

function M.cemetery(L)
    -- unmarked gravel plots: no checked grave-marker tile yet, skull poles stay on the approach
    for _, v in ipairs({ 13, 17, 21 }) do
        for _, u in ipairs({ 102, 105, 108, 111 }) do L:ground(u, v, u, v + 2) end
    end
    L:propList({ { 104, 30, "trashcontainers_01_0" }, { 105, 30, "trashcontainers_01_17" },
        { 112, 34, "industry_01_22" } })
    L:litter(108, 32, 8, 2)
    L:ground(110, 32, 114, 36)
    L:zone("cemetery", 101, 10, 115, 25)
    L:zone("dump", 101, 28, 115, 38)
end

function M.barracks(L)
    L:room("bunk", 6, 41, 14, 5, "wood", { { side = "S", at = 12 }, { side = "N", at = 9, kind = "window" },
        { side = "N", at = 15, kind = "window" } })
    L:room("bunk", 23, 41, 14, 5, "wood", { { side = "S", at = 29 }, { side = "N", at = 26, kind = "window" },
        { side = "N", at = 32, kind = "window" } })
    L:room("bunk", 12, 52, 14, 5, "wood", { { side = "N", at = 18 }, { side = "S", at = 21, kind = "window" } })
    L:room("wash", 29, 52, 7, 5, "wood", { { side = "N", at = 32 } })
    L:room("latrine", 37, 52, 2, 2, "lowwall", { { side = "S", at = 37, kind = "gap" } }, { roof = false })
    for _, u in ipairs({ 7, 9, 11, 14, 16, 18 }) do L:prop(u, 41, "bed") end
    for _, u in ipairs({ 24, 26, 28, 31, 33, 35 }) do L:prop(u, 41, "bed") end
    for _, u in ipairs({ 13, 15, 17, 20, 22, 24 }) do L:prop(u, 55, "bed") end
    L:propList({ { 30, 56, "fixtures_sinks_01_2" }, { 31, 56, "fixtures_sinks_01_2" },
        { 34, 52, "fixtures_bathroom_01_0" }, { 35, 52, "fixtures_bathroom_01_0" },
        { 38, 52, "fixtures_bathroom_01_0" }, { 17, 64, "logs" },
        { 22, 64, "location_restaurant_bar_01_26" }, { 22, 66, "location_restaurant_bar_01_26" } })
    L:tents({ { 7, 60 }, { 11, 61 }, { 16, 60 }, { 26, 60 }, { 31, 61 }, { 35, 63 } })
    L:fire(20, 65)
    L:spots("rest", { { 8, 44 }, { 15, 44 }, { 25, 44 }, { 32, 44 }, { 14, 53 }, { 23, 53 }, { 10, 62 }, { 29, 62 } })
    L:spots("sit", { { 19, 64 }, { 21, 64 }, { 19, 66 }, { 21, 66 } }, { u = 20, v = 65 })
    L:ground(6, 58, 38, 67)
    L:lane(12, 47, 40, 47, 1)
    L:zone("bunk", 5, 40, 40, 68)
    L:zone("fire", 17, 63, 23, 67)
end

function M.mess(L)
    L:room("mess", 45, 41, 13, 8, "wood", { { side = "S", at = 51 }, { side = "N", at = 52, kind = "window" } })
    L:room("stores", 64, 41, 10, 8, "wood", { { side = "S", at = 68 } })
    L:propList({ { 45, 41, "appliances_cooking_01_20" }, { 46, 41, "appliances_refrigeration_01_0" },
        { 47, 41, "fixtures_sinks_01_2" }, { 48, 41, "fixtures_counters_01_9" }, { 49, 41, "fixtures_counters_01_9" },
        { 50, 44, "tableDark" }, { 54, 44, "tableDark" }, { 50, 46, "tableDark" }, { 54, 46, "tableDark" },
        { 67, 41, "furniture_shelving_01_16" }, { 68, 41, "furniture_shelving_01_16" },
        { 70, 41, "location_military_generic_01_0" }, { 71, 41, "location_military_generic_01_5" },
        { 73, 44, "location_military_generic_01_8" },
        { 48, 53, "appliances_cooking_01_35" }, { 55, 52, "logs" },
        { 46, 56, "location_military_generic_01_6" }, { 47, 56, "location_military_generic_01_6" },
        { 56, 57, "location_shop_generic_01_52" },
        { 50, 55, "location_restaurant_bar_01_26" }, { 54, 55, "location_restaurant_bar_01_26" } })
    L:store(57, 41, "location_shop_greenes_01_35", "rations", 6)
    L:store(64, 41, "location_shop_greenes_01_35", "rations", 5)
    L:store(65, 41, "location_business_machinery_01_33", "hardware", 4)
    L:fire(52, 54)
    L:lamp(53, 49, "N")
    L:spots("cook", { { 46, 42 }, { 48, 42 } }, { u = 45, v = 41 })
    L:spots("eat", { { 50, 45 }, { 54, 45 }, { 50, 47 }, { 54, 47 } })
    L:spots("sit", { { 51, 53 }, { 53, 53 }, { 51, 56 }, { 53, 56 } }, { u = 52, v = 54 })
    L:cluster(70, 51, Layouts.kit.stores, 3, 1)
    L:ground(45, 50, 57, 58)
    L:zone("mess", 45, 41, 57, 58)
    L:zone("stores", 64, 41, 73, 52)
    L:zone("fire", 48, 51, 56, 57)
end

function M.workshop(L)
    local kit = Layouts.kit
    L:room("workshop", 81, 41, 12, 7, "garage", { { side = "S", at = 85, kind = "garage" } },
        { floor = kit.concrete[1] })
    L:room("genshed", 96, 56, 6, 5, "wood", { { side = "S", at = 98 } })
    L:propList({ { 82, 41, "workbench" }, { 88, 41, "furniture_shelving_01_16" }, { 89, 41, "furniture_shelving_01_16" },
        { 91, 41, "location_military_generic_01_10" }, { 92, 41, "location_military_generic_01_11" },
        { 101, 56, "furniture_shelving_01_16" },
        { 103, 57, "industry_03_105" }, { 103, 58, "location_military_generic_01_14" },
        { 104, 58, "location_military_generic_01_15" }, { 103, 59, "location_military_generic_01_6" } })
    L:store(84, 41, "location_business_machinery_01_33", "hardware", 4)
    L:store(104, 42, "furniture_storage_02_18", "scrap", 4)
    L:generator(97, 57)
    L:lamp(100, 61, "N")
    L:spots("work", { { 83, 43 }, { 90, 44 } })
    L:cluster(98, 44, kit.wrecks, 5, 2)
    L:cluster(107, 46, kit.tyres, 5, 2)
    L:cluster(101, 51, kit.barrels, 3, 1)
    L:ground(95, 41, 112, 53)
    L:lane(61, 63, 95, 63, 1)
    L:zone("work", 80, 40, 115, 68)
end

function M.motorpool(L)
    local kit = Layouts.kit
    for _, u in ipairs({ 7, 19 }) do
        L:room("garage", u, 71, 9, 7, "garage", { { side = "S", at = u + 3, kind = "garage" } },
            { floor = kit.concrete[1] })
        L:propList({ { u, 71, "furniture_shelving_01_16" }, { u + 8, 71, "location_military_generic_01_0" },
            { u + 8, 73, "furniture_tables_high_01_16" } })
        L:spot(u + 7, 72, "mechanic")
    end
    L:propList({ { 36, 87, "industry_03_105" }, { 37, 87, "location_military_generic_01_14" },
        { 38, 87, "location_military_generic_01_15" }, { 37, 88, "location_military_generic_01_6" },
        { 20, 88, "workbench" } })
    L:cluster(9, 82, kit.tyres, 4, 1)
    L:cluster(30, 84, kit.tyres, 3, 1)
    L:cluster(35, 80, { "construction_01_5" }, 3, 1)
    L:flood(31, 79, "S")
    L:spot(22, 87, "work", nil, { u = 20, v = 88 })
    L:ground(6, 79, 38, 90, kit.concrete)
    L:zone("motorpool", 5, 70, 40, 91)
    L:zone("work", 5, 70, 40, 91)
end

function M.muster(L)
    local muster = { u = 59, v = 95 }
    L:propList({ { 66, 74, Layouts.kit.flagpole }, { 67, 74, Layouts.kit.flag } })
    L:cluster(70, 77, Layouts.kit.crates, 3, 1)
    L:spots("squad", { { 54, 83 }, { 56, 83 }, { 57, 85 }, { 62, 83 }, { 64, 83 }, { 62, 85 } }, muster)
    L:spots("patrol", { { 43, 30 }, { 78, 30 }, { 43, 60 }, { 78, 60 } })
    L:ground(45, 71, 75, 86)
    L:zone("muster", 44, 70, 76, 87)
end

function M.trade(L)
    L:corner("tallwood", 81, 72)
    L:runN("tallwood", 82, 113, 72)
    L:runW("tallwood", 81, 73, 89, { { at = 79, kind = "gap" }, { at = 80, kind = "gap" } })
    L:runW("tallwood", 114, 72, 89)
    L:runN("tallwood", 81, 113, 90)
    L:cap("tallwood", 114, 90)
    local loot = { "tradegoods", "rations", "hardware", "medicine", "tradegoods", "rations" }
    for index, u in ipairs({ 84, 89, 94 }) do
        L:stall(u, 74, "N", loot[index])
        L:stall(u, 82, "S", loot[index + 3])
    end
    L:pen(103, 74, 7, 5, { "hen", "hen" })
    L:fire(104, 85)
    L:prop(101, 84, "logs")
    L:spots("sit", { { 103, 84 }, { 105, 84 }, { 104, 86 } }, { u = 104, v = 85 })
    L:flood(80, 77, "W")
    L:spot(80, 81, "guard", nil, { u = 70, v = 81 })
    L:ground(82, 73, 113, 89)
    L:zone("trade", 81, 72, 114, 90)
end

function M.lanes(L)
    L:runN("lowwood", 5, 115, 39, { { at = 35, kind = "gap" }, { at = 59, kind = "gap" }, { at = 60, kind = "gap" },
        { at = 88, kind = "gap" }, { at = 104, kind = "gap" } })
    L:runN("lowwood", 5, 115, 69, { { at = 41, kind = "gap" }, { at = 42, kind = "gap" }, { at = 59, kind = "gap" },
        { at = 60, kind = "gap" }, { at = 86, kind = "gap" }, { at = 98, kind = "gap" } })
    L:lane(59, 100, 59, 38, 2)
    L:lane(41, 47, 41, 81, 2)
    L:lane(43, 80, 58, 80, 2)
    L:lane(61, 79, 80, 79, 2)
end

Layouts.add({
    id = "mega_fortress", w = 121, h = 107,
    entrance = { u = 59, v = 101, side = "S" },
    muster = { u = 63, v = 80 },
    interior = { { 4, 4, 115, 100 } },
    lights = 16,
    order = { guard = 1, sniper = 2, radio = 3, squad = 4, mechanic = 5, cook = 6, work = 7, trade = 8, farm = 9,
        patrol = 10, sit = 11, guitar = 11, rest = 12, eat = 13, drink = 13 },
    limits = { guard = 7, sniper = 8, radio = 1, squad = 6, mechanic = 2, cook = 2, work = 3, trade = 3, farm = 3,
        patrol = 4, sit = 6, rest = 8 },
    build = function(L)
        M.walls(L)
        M.towers(L)
        M.gatehouse(L)
        M.keep(L)
        M.farm(L)
        M.clinic(L)
        M.cemetery(L)
        M.barracks(L)
        M.mess(L)
        M.workshop(L)
        M.motorpool(L)
        M.trade(L)
        M.muster(L)
        M.lanes(L)
    end,
})

return Layouts
