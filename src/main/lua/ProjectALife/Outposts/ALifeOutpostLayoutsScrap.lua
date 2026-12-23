require "ProjectALife/Outposts/ALifeOutpostArchitect"
require "ProjectALife/Outposts/ALifeOutpostLayouts"

ProjectALife = ProjectALife or {}

local Architect = ProjectALife.OutpostArchitect
local Layouts = ProjectALife.OutpostLayouts
local Ctx = Layouts.Ctx

Architect.family.plate = { w = "fencing_01_40", n = "fencing_01_41", nw = "fencing_01_42", se = "fencing_01_43" }
Architect.family.scrap = { w = "fencing_01_109", n = "fencing_01_108", nw = "fencing_01_42", se = "fencing_01_43" }
Architect.family.wirelow = { w = "fencing_01_90", n = "fencing_01_88", nw = "fencing_01_92", se = "fencing_01_13" }
Architect.family.tallwood = { w = "fencing_01_72", n = "fencing_01_73", nw = "fencing_01_75", se = "fencing_01_74" }
Architect.family.lowwood = { w = "fencing_01_121", n = "fencing_01_116", nw = "fencing_01_122", se = "fencing_01_13" }
Architect.family.lowwall = Architect.family.parapet

Architect.set.tableDark = { { "furniture_tables_high_01_19", 0, 0 }, { "furniture_tables_high_01_20", 1, 0 } }
Architect.set.desk = { { "furniture_tables_high_01_26", 0, 0 }, { "furniture_tables_high_01_27", 1, 0 } }
Architect.set.workbench = { { "location_business_machinery_01_16", 0, 0 }, { "location_business_machinery_01_17", 1, 0 } }
Architect.set.mapBoard = { { "location_community_school_01_22", 0, 0 }, { "location_community_school_01_23", 1, 0 } }
Architect.set.flag = { { "location_military_knox_01_8", 0, 0 }, { "location_military_knox_01_9", 1, 0 },
    { "location_military_knox_01_10", 2, 0 } }

Layouts.kit = {
    jersey = "street_decoration_01_28",
    barrier = "fencing_01_100",
    flagpole = "street_decoration_01_16",
    flag = "flag",
    skulls = { "location_community_cemetary_01_22", "location_community_cemetary_01_23" },
    tyres = { "location_business_machinery_01_40", "location_business_machinery_01_42",
        "location_business_machinery_01_45", "location_business_machinery_01_48" },
    barrels = { "location_military_generic_01_6", "location_military_generic_01_14", "location_military_generic_01_15" },
    crates = { "location_military_generic_01_0", "location_military_generic_01_2", "location_military_generic_01_3",
        "location_military_generic_01_5" },
    stores = { "construction_01_5", "location_military_generic_01_0", "location_military_generic_01_5",
        "location_shop_greenes_01_35" },
    wrecks = { "location_business_machinery_01_40", "location_business_machinery_01_48", "boulders_46", "boulders_51",
        "boulders_53", "location_military_generic_01_14" },
    trash = { "d_trash_1_9", "d_trash_1_10", "d_trash_1_11", "d_trash_1_24", "d_trash_1_0", "d_trash_1_17" },
    hay = { "furniture_storage_02_16", "furniture_storage_02_17" },
    gravel = { "blends_natural_01_69", "blends_natural_01_70", "blends_natural_01_71" },
    concrete = { "floors_exterior_street_01_17" },
}

function Ctx:openings(side, list)
    local out = {}
    for _, g in ipairs(list or {}) do
        local at = (side == "N" or side == "S") and self:x(g.at) or self:y(g.at)
        out[#out + 1] = { side = side, at = at, kind = g.kind }
    end
    return out
end

-- north-edge run (v = tile row), gates as { at = u, kind = ... }
function Ctx:runN(fam, u1, u2, v, gates)
    Architect.runN(self.plan, self:x(u1), self:x(u2), self:y(v), self.z, Architect.family[fam],
        self:openings("N", gates), "N")
end

function Ctx:runW(fam, u, v1, v2, gates)
    Architect.runW(self.plan, self:x(u), self:y(v1), self:y(v2), self.z, Architect.family[fam],
        self:openings("W", gates), "W")
end

function Ctx:corner(fam, u, v)
    local plan, x, y = self.plan, self:x(u), self:y(v)
    local k = Architect.key(x, y, self.z)
    Architect.tile(plan, x, y, self.z, Architect.family[fam].nw)
    plan.wallN[k], plan.wallW[k], plan.edgeN[k], plan.edgeW[k] = true, true, true, true
end

function Ctx:cap(fam, u, v)
    Architect.tile(self.plan, self:x(u), self:y(v), self.z, Architect.family[fam].se)
end

-- one-storey room: floor, walls, a roof row on z + 1 (opts.roof = false leaves it open)
function Ctx:room(name, u, v, w, h, fam, doors, opts)
    opts = opts or {}
    local plan, z = self.plan, self.z
    local x1, y1 = self:x(u), self:y(v)
    for px = x1, x1 + w - 1 do
        for py = y1, y1 + h - 1 do
            Architect.floorAt(plan, px, py, z, opts.floor or Architect.piece.floor)
            if opts.roof ~= false then Architect.floorAt(plan, px, py, z + 1, Architect.piece.roof) end
        end
    end
    local openings = {}
    for _, d in ipairs(doors or {}) do
        local along = (d.side == "N" or d.side == "S") and self:x(d.at) or self:y(d.at)
        openings[#openings + 1] = { side = d.side, at = along, kind = d.kind or "door" }
    end
    Architect.box(plan, x1, y1, x1 + w - 1, y1 + h - 1, z, Architect.family[fam], openings)
    if opts.roof ~= false then self.roofed = (self.roofed or 0) + 1 end
    self:zone(name, u, v, u + w - 1, v + h - 1)
    return { u = u, v = v, w = w, h = h }
end

-- a piece or set only where every tile is free; nothing is refused
function Ctx:try(u, v, what)
    for _, piece in ipairs(Architect.set[what] or { { what, 0, 0 } }) do
        if not Architect.standable(self.plan, self:x(u + piece[2]), self:y(v + piece[3]), self.z) then return false end
    end
    return self:prop(u, v, what)
end

function Ctx:propList(list)
    for _, row in ipairs(list) do self:prop(row[1], row[2], row[3]) end
end

-- seeded clutter: count pieces within radius of (u, v), never a lattice
function Ctx:cluster(u, v, pool, count, radius)
    local roll, placed = self.plan.roll, 0
    radius = radius or 2
    for _ = 1, count * 6 do
        if placed >= count then break end
        local cu = u + math.floor(roll() * (2 * radius + 1)) - radius
        local cv = v + math.floor(roll() * (2 * radius + 1)) - radius
        if self:try(cu, cv, pool[1 + math.floor(roll() * #pool) % #pool]) then placed = placed + 1 end
    end
    return placed
end

function Ctx:litter(u, v, count, radius)
    local roll, pool = self.plan.roll, Layouts.kit.trash
    for _ = 1, count do
        local x = self:x(u + math.floor(roll() * (2 * radius + 1)) - radius)
        local y = self:y(v + math.floor(roll() * (2 * radius + 1)) - radius)
        if Architect.standable(self.plan, x, y, self.z) then
            Architect.emit(self.plan, { op = "litter", x = x, y = y, z = self.z,
                sprite = pool[1 + math.floor(roll() * #pool) % #pool] })
        end
    end
end

-- worn ground, never over a floor already laid
function Ctx:gravel(u, v, sprites)
    local x, y = self:x(u), self:y(v)
    local k = Architect.key(x, y, self.z)
    if self.plan.floor[k] or self.plan.hole[k] then return false end
    local bag = sprites or Layouts.kit.gravel
    return Architect.floorAt(self.plan, x, y, self.z, bag[(math.abs(x * 7 + y * 13) % #bag) + 1])
end

function Ctx:ground(u1, v1, u2, v2, sprites)
    for v = v1, v2 do
        for u = u1, u2 do self:gravel(u, v, sprites) end
    end
end

-- straight worn lane (no fringe over rooms)
function Ctx:lane(u1, v1, u2, v2, width)
    local du = (u2 > u1 and 1) or (u2 < u1 and -1) or 0
    local dv = (v2 > v1 and 1) or (v2 < v1 and -1) or 0
    width = math.max(1, math.floor(width or 1))
    local u, v = u1, v1
    for _ = 0, 512 do
        for off = 0, width - 1 do
            if dv ~= 0 then self:gravel(u + off, v) else self:gravel(u, v + off) end
        end
        if u == u2 and v == v2 then break end
        u, v = u + du, v + dv
    end
end

-- low map wall on the north edge of row v (guard cover; no player-built sandbags)
function Ctx:lowCover(u1, u2, v)
    self:runN("lowwall", u1, u2, v)
end

function Ctx:fire(u, v)
    local x, y = self:x(u), self:y(v)
    if not Architect.standable(self.plan, x, y, self.z) then return Architect.refuse(self.plan, "campfire", x, y, self.z) end
    self.plan.solid[Architect.key(x, y, self.z)] = true
    Architect.emit(self.plan, { op = "campfire", x = x, y = y, z = self.z, sprite = Architect.piece.campfire })
    return true
end

function Ctx:store(u, v, sprite, loot, draws)
    local x, y = self:x(u), self:y(v)
    if not Architect.standable(self.plan, x, y, self.z) then return Architect.refuse(self.plan, "store", x, y, self.z) end
    self.plan.solid[Architect.key(x, y, self.z)] = true
    Architect.emit(self.plan, { op = "container", x = x, y = y, z = self.z, sprite = sprite, loot = loot, draws = draws })
    return true
end

function Ctx:radio(u, v)
    if not self:prop(u, v, "furniture_tables_low_01_16") then return false end
    return Architect.onTop(self.plan, self:x(u), self:y(v), self.z, Architect.piece.hamRadio, "radio")
end

function Ctx:lamp(u, v, side)
    return Architect.wallLamp(self.plan, self:x(u), self:y(v), self.z, side)
end

-- a post only on a free tile; a taken tile counts as a refusal
function Ctx:spot(u, v, role, conduct, face, dz)
    local x, y, z = self:x(u), self:y(v), self.z + (dz or 0)
    if not Architect.standable(self.plan, x, y, z) then
        return Architect.refuse(self.plan, "post " .. tostring(role), x, y, z)
    end
    self:post(u, v, role, conduct, face, dz)
    return true
end

function Ctx:spots(role, list, face)
    for _, at in ipairs(list) do self:spot(at[1], at[2], role, nil, face) end
end

function Ctx:tents(list)
    for _, at in ipairs(list) do self:prop(at[1], at[2], "tent") end
end

-- scrap fort (raider_stronghold planVersion 2): 43 x 37, wall 38 x 28 with a stepped west side
function Layouts.scrapWalls(L)
    L:corner("plate", 2, 3)
    L:runN("plate", 3, 19, 3)
    L:runN("scrap", 20, 25, 3)
    L:runN("plate", 26, 39, 3)
    L:runW("plate", 2, 4, 13)
    L:runN("plate", 2, 4, 14)
    L:runW("plate", 5, 14, 29)
    L:runW("plate", 40, 3, 29)
    L:runN("plate", 5, 39, 30, { { at = 14, kind = "bigGate" } })
    L:cap("plate", 40, 30)
    L:runN("wirelow", 0, 41, 0, { { at = 9, kind = "gap" }, { at = 10, kind = "gap" },
        { at = 30, kind = "gap" }, { at = 31, kind = "gap" } })
    L:runW("wirelow", 0, 1, 33)
    L:runW("wirelow", 42, 1, 33)
    L:runN("wirelow", 0, 10, 34)
    L:runN("wirelow", 24, 41, 34)
    L:cap("wirelow", 42, 34)
    for u = 11, 17 do L:prop(u, 33, Layouts.kit.jersey) end
    for u = 18, 23 do L:prop(u, 35, Layouts.kit.barrier) end
    L:prop(9, 35, Layouts.kit.skulls[1])
    L:prop(27, 36, Layouts.kit.skulls[2])
    L:zone("approach", 9, 31, 27, 36)
end

function Layouts.scrapRooms(L)
    L:room("bunk", 3, 4, 12, 5, "wood", { { side = "S", at = 9 }, { side = "W", at = 6, kind = "window" } })
    L:room("mess", 17, 4, 9, 5, "wood", { { side = "S", at = 21 }, { side = "N", at = 19, kind = "window" } })
    L:room("armoury", 30, 10, 8, 5, "block", { { side = "W", at = 12, kind = "metaldoor" } })
    L:room("genshed", 21, 15, 5, 4, "wood", { { side = "S", at = 23 } })
    L:room("latrine", 31, 4, 2, 2, "lowwall", { { side = "S", at = 31, kind = "gap" } }, { roof = false })
    L:tower(34, 4, "S", "N")
    L:tower(6, 26, "N", "S")
    L:zone("guard", 6, 26, 22, 29)
end

function Layouts.scrapInside(L)
    for _, u in ipairs({ 4, 5, 7, 8, 10, 11, 13 }) do L:prop(u, 4, "bed") end
    L:propList({ { 14, 4, "wardrobe" }, { 4, 8, "furniture_storage_02_13" }, { 13, 8, "furniture_storage_02_13" },
        { 17, 4, "appliances_cooking_01_20" }, { 18, 4, "fixtures_counters_01_9" },
        { 20, 4, "appliances_refrigeration_01_0" }, { 19, 6, "tableDark" }, { 23, 6, "tableDark" },
        { 21, 6, "furniture_seating_indoor_01_8" }, { 25, 6, "furniture_seating_indoor_01_10" },
        { 31, 10, "location_military_generic_01_0" }, { 32, 10, "location_military_generic_01_2" },
        { 33, 10, "location_military_generic_01_3" }, { 34, 10, "location_military_generic_01_5" },
        { 36, 10, "location_military_generic_01_22" }, { 37, 10, "location_military_generic_01_23" },
        { 31, 14, "workbench" }, { 37, 14, "furniture_shelving_01_16" },
        { 25, 15, "furniture_shelving_01_16" }, { 25, 18, "location_military_generic_01_6" },
        { 27, 16, "industry_03_105" }, { 27, 17, "location_military_generic_01_14" },
        { 28, 17, "location_military_generic_01_15" },
        { 32, 4, "fixtures_bathroom_01_0" }, { 28, 4, "trashcontainers_01_0" }, { 29, 7, "industry_01_22" },
        { 7, 10, "logs" }, { 10, 13, "logs" },
        { 13, 11, "location_restaurant_bar_01_26" }, { 13, 13, "location_restaurant_bar_01_26" },
        { 6, 22, "location_military_generic_01_68" }, { 6, 24, "location_military_generic_01_70" },
        { 13, 23, "location_military_generic_01_4" },
        { 34, 27, "workbench" } })
    L:fire(10, 12)
    L:tents({ { 6, 16 }, { 10, 17 }, { 7, 19 }, { 11, 20 } })
    L:generator(22, 16)
    L:store(25, 4, "location_shop_greenes_01_35", "rations", 5)
    L:store(36, 27, "location_business_machinery_01_33", "hardware", 3)
    L:radio(36, 13)
    L:lowCover(12, 14, 27)
    L:lowCover(19, 21, 27)
    L:flood(18, 28, "S")
    L:lamp(30, 11, "W")
    L:lamp(23, 9, "N")
end

function Layouts.scrapPosts(L)
    local gate = { u = 15, v = 31 }
    L:spots("guard", { { 12, 26 }, { 13, 26 }, { 19, 26 }, { 21, 26 } }, gate)
    L:spot(29, 13, "guard", nil, { u = 20, v = 12 })
    L:spot(35, 13, "radio", nil, { u = 36, v = 13 })
    L:spot(35, 26, "mechanic", nil, { u = 34, v = 27 })
    L:spot(17, 5, "cook", nil, { u = 17, v = 4 })
    L:spot(33, 12, "work")
    L:spot(12, 22, "work", nil, { u = 6, v = 22 })
    L:spot(12, 24, "work", nil, { u = 6, v = 24 })
    L:spots("sit", { { 8, 12 }, { 9, 10 }, { 11, 10 }, { 12, 12 }, { 9, 13 } }, { u = 10, v = 12 })
    L:spot(11, 13, "guitar", nil, { u = 10, v = 12 })
    L:spots("rest", { { 6, 7 }, { 9, 7 }, { 12, 7 }, { 8, 16 }, { 12, 18 } })
    L:spots("eat", { { 19, 7 }, { 23, 7 } })
    L:spot(20, 12, "patrol")
    L:spot(36, 19, "patrol")
    L:zone("bunk", 3, 4, 14, 8)
    L:zone("bunk", 6, 16, 13, 21)
    L:zone("mess", 17, 4, 25, 8)
    L:zone("work", 22, 21, 39, 28)
    L:zone("work", 6, 21, 13, 25)
    L:zone("fire", 6, 10, 14, 15)
    L:zone("guard", 34, 4, 39, 7)
end

function Layouts.scrapYard(L)
    L:cluster(25, 10, Layouts.kit.stores, 3, 1)
    L:cluster(25, 23, Layouts.kit.tyres, 4, 1)
    L:cluster(33, 22, { "construction_01_5" }, 3, 1)
    L:cluster(38, 23, Layouts.kit.barrels, 3, 1)
    L:litter(29, 6, 6, 2)
    L:ground(26, 10, 29, 14)
    L:ground(16, 10, 27, 11)
    L:ground(6, 10, 14, 15)
    L:ground(6, 16, 13, 21)
    L:ground(27, 5, 33, 8)
    L:ground(22, 21, 39, 28)
    L:ground(6, 21, 13, 25)
    L:ground(11, 26, 22, 29)
    L:lane(15, 29, 15, 10, 2)
    L:lane(17, 23, 21, 23, 2)
    L:zone("motorpool", 22, 21, 39, 28)
    L:zone("range", 6, 21, 13, 25)
    L:zone("dump", 27, 4, 33, 8)
    L:zone("tents", 6, 16, 13, 21)
end

Layouts.add({
    id = "raider_scrapfort", w = 43, h = 37,
    entrance = { u = 15, v = 30, side = "S" },
    interior = { { 2, 3, 39, 13 }, { 5, 14, 39, 29 } },
    lights = 5,
    order = { guard = 1, sniper = 2, radio = 3, mechanic = 4, cook = 5, sit = 6, guitar = 6, work = 7, patrol = 8,
        rest = 9, eat = 10, drink = 10 },
    limits = { guard = 5, sniper = 4, radio = 1, mechanic = 1, cook = 1, sit = 4, work = 3, patrol = 2, rest = 4 },
    build = function(L)
        Layouts.scrapWalls(L)
        Layouts.scrapRooms(L)
        Layouts.scrapInside(L)
        Layouts.scrapPosts(L)
        Layouts.scrapYard(L)
    end,
})

return Layouts
