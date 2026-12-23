require "ProjectALife/Outposts/ALifeOutpostArchitect"

ProjectALife = ProjectALife or {}

local Architect = ProjectALife.OutpostArchitect

local Layouts = { defs = {}, order = {}, metrics = { planned = 0, conflicts = 0 } }
ProjectALife.OutpostLayouts = Layouts

local Ctx = {}
Ctx.__index = Ctx
Layouts.Ctx = Ctx

Architect.set.prisonBed = { { "location_community_police_01_26", 0, 0 }, { "location_community_police_01_27", 1, 0 } }
Architect.set.logs = { { "camping_01_37", 0, 0 }, { "camping_01_36", 0, 1 } }

Architect.armoured.vault = true

Architect.rooms.kitchen = {
    ground = { { "appliances_cooking_01_20", 1, 1 }, { "furniture_shelving_01_16", 2, 1 },
        { "furniture_tables_high_01_21", 3, 3 }, { "furniture_tables_high_01_21", 5, 3 },
        { "benchFacingN", 3, 4 }, { "benchFacingN", 5, 4 } },
    upper = { { "location_shop_greenes_01_35", 1, 1 }, { "location_military_generic_01_0", 1, 3 },
        { "location_military_generic_01_5", 2, 3 }, { "furniture_shelving_01_16", 3, 3 } },
    posts = { { 3, 2, 0, "cook" }, { 4, 2, 0, "cook" }, { 5, 2, 0, "eat" }, { 7, 3, 0, "eat" } },
}

Architect.rooms.farmhouse = {
    ground = { { "bed", 1, 1 }, { "couch", 4, 1 }, { "wardrobe", 1, 4 },
        { "furniture_tables_high_01_16", 4, 4 }, { "appliances_cooking_01_20", 7, 1 },
        { "furniture_shelving_01_16", 6, 1 } },
    upper = { { "bed", 1, 3 }, { "bed", 3, 3 }, { "bed", 5, 3 },
        { "furniture_storage_02_13", 1, 1 }, { "furniture_storage_02_13", 2, 1 } },
    posts = { { 7, 2, 0, "cook" }, { 3, 3, 0, "rest" }, { 6, 4, 0, "rest" } },
}

Architect.rooms.barn = {
    ground = { { "location_military_generic_01_6", 1, 1 }, { "industry_01_22", 2, 1 }, { "location_military_generic_01_6", 3, 1 },
        { "furniture_storage_02_16", 1, 4 }, { "furniture_storage_02_17", 3, 4 },
        { "location_business_machinery_01_33", 5, 1 } },
    upper = { { "industry_01_22", 1, 1 }, { "industry_01_22", 2, 1 }, { "industry_01_22", 3, 1 },
        { "location_military_generic_01_6", 1, 3 }, { "location_military_generic_01_6", 2, 3 } },
    posts = { { 4, 3, 0, "work" } },
}

Architect.rooms.cellblock = {
    ground = { { "prisonBed", 1, 1 }, { "prisonBed", 1, 3 }, { "prisonBed", 1, 5 },
        { "prisonBed", 4, 1 }, { "prisonBed", 4, 3 }, { "prisonBed", 4, 5 },
        { "prisonBed", 7, 1 }, { "prisonBed", 7, 3 }, { "prisonBed", 7, 5 } },
    upper = { { "prisonBed", 1, 1 }, { "prisonBed", 4, 1 }, { "prisonBed", 7, 1 },
        { "prisonBed", 1, 3 }, { "prisonBed", 4, 3 }, { "prisonBed", 7, 3 } },
    posts = { { 3, 2, 0, "rest" }, { 6, 2, 0, "rest" }, { 9, 4, 0, "rest" } },
}

Architect.rooms.tavern = {
    ground = { { "fixtures_counters_01_9", 1, 1 }, { "fixtures_counters_01_9", 2, 1 },
        { "fixtures_counters_01_9", 3, 1 }, { "fixtures_counters_01_9", 4, 1 },
        { "furniture_shelving_01_16", 6, 1 }, { "furniture_tables_high_01_16", 2, 4 },
        { "furniture_tables_high_01_16", 6, 4 }, { "furniture_seating_indoor_01_8", 1, 4 },
        { "furniture_seating_indoor_01_10", 3, 4 }, { "furniture_seating_indoor_01_8", 5, 4 },
        { "furniture_seating_indoor_01_10", 7, 4 } },
    upper = { { "bed", 1, 3 }, { "bed", 3, 3 }, { "bed", 5, 3 },
        { "furniture_storage_02_13", 1, 1 }, { "furniture_storage_02_13", 2, 1 } },
    posts = { { 3, 2, 0, "trade" }, { 4, 6, 0, "eat" }, { 6, 6, 0, "drink" } },
}

Architect.rooms.lodge = {
    ground = { { "furniture_tables_high_01_16", 1, 1 }, { "furniture_seating_outdoor_01_17", 1, 2 },
        { "couch", 5, 1 }, { "bed", 1, 4 }, { "wardrobe", 3, 4 }, { "appliances_cooking_01_20", 7, 1 },
        { "furniture_tables_high_01_16", 5, 5 } },
    upper = { { "bed", 1, 3 }, { "bed", 3, 3 }, { "furniture_storage_02_13", 1, 1 } },
    radio = { 1, 1 },
    posts = { { 1, 3, 0, "radio" }, { 7, 2, 0, "cook" }, { 6, 3, 0, "rest" } },
}

Architect.rooms.shed = {
    ground = { { "furniture_tables_high_01_16", 3, 1 }, { "furniture_tables_high_01_16", 4, 1 },
        { "furniture_shelving_01_16", 6, 1 }, { "location_military_generic_01_10", 3, 4 },
        { "location_military_generic_01_11", 5, 4 } },
    upper = { { "location_business_machinery_01_33", 1, 1 }, { "location_military_generic_01_8", 1, 3 } },
    posts = { { 4, 3, 0, "work" }, { 6, 3, 0, "work" } },
}

Architect.rooms.depot = {
    ground = { { "location_military_generic_01_0", 1, 1 }, { "location_military_generic_01_5", 2, 1 },
        { "location_military_generic_01_8", 3, 1 }, { "location_military_generic_01_10", 4, 1 },
        { "furniture_shelving_01_16", 6, 1 }, { "furniture_storage_02_18", 1, 4 } },
    upper = { { "location_military_generic_01_2", 1, 1 }, { "location_military_generic_01_3", 1, 3 } },
    posts = {},
}

Architect.rooms.clinic = {
    ground = { { "sickbed", 1, 1 }, { "sickbed", 4, 1 }, { "furniture_shelving_01_16", 1, 4 },
        { "furniture_tables_high_01_16", 4, 4 }, { "furniture_storage_02_18", 2, 4 } },
    upper = { { "sickbed", 1, 3 }, { "sickbed", 4, 3 }, { "location_community_medical_01_37", 1, 1 } },
    posts = { { 3, 3, 0, "work" } },
}

Architect.rooms.vault = {
    ground = { { "location_military_generic_01_0", 1, 1 }, { "location_military_generic_01_5", 2, 1 },
        { "location_military_generic_01_2", 3, 1 }, { "location_military_generic_01_3", 4, 1 },
        { "furniture_tables_high_01_16", 4, 4 }, { "furniture_shelving_01_16", 1, 4 } },
    upper = { { "location_military_generic_01_8", 1, 1 }, { "location_military_generic_01_9", 1, 3 },
        { "bed", 2, 3 } },
    posts = { { 4, 2, 0, "work" } },
}

Architect.stores.kitchen = Architect.stores.mess
Architect.stores.farmhouse = { { "location_shop_greenes_01_35", "rations", 4 } }
Architect.stores.barn = { { "furniture_storage_02_18", "hardware", 3 } }
Architect.stores.cellblock = {}
Architect.stores.tavern = { { "location_shop_greenes_01_35", "rations", 5 } }
Architect.stores.lodge = { { "location_shop_greenes_01_35", "rations", 3 }, { "location_community_medical_01_37", "medicine", 2 } }
Architect.stores.shed = { { "location_business_machinery_01_33", "hardware", 4 } }
Architect.stores.vault = Architect.stores.armoury
Architect.stores.depot = Architect.stores.storage
Architect.stores.clinic = Architect.stores.medical

function Layouts.add(def)
    Layouts.defs[def.id] = def
    Layouts.order[#Layouts.order + 1] = def.id
    return def
end

function Layouts.get(id) return Layouts.defs[tostring(id or "")] end

function Layouts.new(def, cx, cy, z, seed)
    return setmetatable({ def = def, plan = Architect.newPlan(seed), z = z or 0,
        x0 = cx - math.floor(def.w / 2), y0 = cy - math.floor(def.h / 2), w = def.w, h = def.h,
        lots = {}, zones = {}, slot = {}, props = 0 }, Ctx)
end

function Ctx:x(u) return self.x0 + u end
function Ctx:y(v) return self.y0 + v end

function Ctx:zone(name, u1, v1, u2, v2)
    self.zones[#self.zones + 1] = { name = name, x1 = self:x(u1), y1 = self:y(v1), x2 = self:x(u2), y2 = self:y(v2) }
end

function Ctx:wall(famName, gates, extra)
    local fam = Architect.family[famName]
    local openings = {}
    for _, list in ipairs({ gates or {}, extra or {} }) do
        for _, g in ipairs(list) do
            local at = (g.side == "N" or g.side == "S") and self:x(g.at) or self:y(g.at)
            openings[#openings + 1] = { side = g.side, at = at, kind = g.kind }
        end
    end
    Architect.box(self.plan, self.x0, self.y0, self.x0 + self.w - 2, self.y0 + self.h - 2, self.z, fam, openings)
    self.fam = fam
end

function Ctx:cross(famName, v, gates)
    local fam = Architect.family[famName]
    local openings = {}
    for _, g in ipairs(gates or {}) do
        openings[#openings + 1] = { side = "N", at = self:x(g.at), kind = g.kind }
    end
    Architect.runN(self.plan, self.x0 + 1, self.x0 + self.w - 2, self:y(v), self.z, fam, openings, "N")
    self:zone("fence", 1, v, self.w - 2, v)
end

function Ctx:tower(u, v, door, facing)
    local plan = self.plan
    local before = #plan.posts
    Architect.tower(plan, self:x(u), self:y(v), self.z, door, facing)
    for index = before + 1, #plan.posts do self.slot[plan.posts[index]] = index - before end
    self:zone("tower", u, v, u + 5, v + 3)
end

function Ctx:lot(room, u, v, w, h)
    local b = Architect.building(self.plan, self:x(u), self:y(v), w, h, self.z, room)
    self.lots[#self.lots + 1] = b
    b.room = room
    self:zone(room, u, v, u + w - 1, v + h - 1)
    return b
end

function Ctx:garage(u, v, w, h)
    local b = Architect.garage(self.plan, self:x(u), self:y(v), w, h, self.z)
    self.lots[#self.lots + 1] = b
    b.room = "garage"
    self:zone("garage", u, v, u + w - 1, v + h - 1)
    return b
end

function Ctx:pen(u, v, w, h, animals)
    local b = Architect.pen(self.plan, self:x(u), self:y(v), w, h, self.z, animals)
    self:zone("pen", u, v, u + w - 1, v + h + 1)
    return b
end

function Ctx:garden(u, v, w, h)
    Architect.farm(self.plan, self:x(u), self:y(v), w, h, self.z)
    self:zone("garden", u, v, u + w - 1, v + h - 1)
end

function Ctx:plaza(u, v)
    Architect.square(self.plan, self:x(u), self:y(v), self.z)
    self:zone("plaza", u - 3, v - 3, u + 3, v + 3)
end

function Ctx:parking(u, v, w, h, drive)
    Architect.parking(self.plan, self:x(u), self:y(v), w, h, self.z, drive.doorX, drive.doorY)
    self:zone("parking", u, v, u + w - 1, v + h - 1)
end

function Ctx:track(u1, v1, u2, v2, width)
    Architect.track(self.plan, self:x(u1), self:y(v1), self:x(u2), self:y(v2), self.z, width or 1)
end

function Ctx:spur(b, v)
    local street = self:y(v)
    if b.doorY < street then
        Architect.track(self.plan, b.doorX, b.doorY, b.doorX, street, self.z, 1)
    else
        Architect.track(self.plan, b.doorX, street, b.doorX, b.doorY, self.z, 1)
    end
end

function Ctx:flood(u, v, facing)
    Architect.flood(self.plan, self:x(u), self:y(v), self.z, facing)
end

function Ctx:prop(u, v, what)
    self.props = self.props + 1
    return Architect.furnish(self.plan, self:x(u), self:y(v), self.z, what)
end

function Ctx:post(u, v, role, conduct, face, dz)
    local f = nil
    if type(face) == "table" then f = { x = self:x(face.u) + 0.5, y = self:y(face.v) + 0.5 } end
    Architect.post(self.plan, self:x(u), self:y(v), self.z + (dz or 0), role, conduct, f)
end

function Ctx:generator(u, v)
    local x, y = self:x(u), self:y(v)
    if not Architect.standable(self.plan, x, y, self.z) then
        return Architect.refuse(self.plan, "generator", x, y, self.z)
    end
    self.plan.solid[Architect.key(x, y, self.z)] = true
    Architect.emit(self.plan, { op = "generator", x = x, y = y, z = self.z })
    return true
end

function Ctx:vehicle(u, v, script, facing)
    Architect.emit(self.plan, { op = "vehicle", x = self:x(u), y = self:y(v), z = self.z, script = script,
        facing = facing or "S", fuel = 0 })
end

function Ctx:stall(u, v, side, loot)
    local near = side == "N" and v + 2 or v
    local far = side == "N" and v or v + 2
    self:prop(u, far, "furniture_shelving_01_16")
    self:prop(u + 1, far, "furniture_shelving_01_16")
    self:prop(u, near, "fixtures_counters_01_9")
    self:prop(u + 1, near, "fixtures_counters_01_9")
    local x, y = self:x(u + 2), self:y(far)
    if Architect.standable(self.plan, x, y, self.z) then
        self.plan.solid[Architect.key(x, y, self.z)] = true
        Architect.emit(self.plan, { op = "container", x = x, y = y, z = self.z,
            sprite = "location_shop_greenes_01_35", loot = loot, draws = 2 })
    else
        Architect.refuse(self.plan, "stall crate", x, y, self.z)
    end
    self:zone("stall", u, v, u + 2, v + 2)
    self:post(u, v + 1, "trade", nil, { u = u, v = side == "N" and v + 5 or v - 3 })
end

function Ctx:finish(order, limits, entrance)
    local plan = self.plan
    local slot, index, rank = self.slot, {}, {}
    local pass = {}
    for position, post in ipairs(plan.posts) do
        index[post] = position
        pass[position] = post
    end
    table.sort(pass, function(a, b)
        local sa, sb = slot[a] or 1, slot[b] or 1
        if sa ~= sb then return sa < sb end
        return index[a] < index[b]
    end)
    local used = {}
    for _, post in ipairs(pass) do
        used[post.role] = (used[post.role] or 0) + 1
        rank[post] = (order[post.role] or 99)
            + ((limits[post.role] and used[post.role] > limits[post.role]) and 20 or 0)
    end
    table.sort(plan.posts, function(a, b)
        local ra, rb = rank[a], rank[b]
        if ra ~= rb then return ra < rb end
        local sa, sb = slot[a] or 1, slot[b] or 1
        if sa ~= sb then return sa < sb end
        return index[a] < index[b]
    end)
    plan.entrance = { x = self:x(entrance.u), y = self:y(entrance.v), z = self.z, side = entrance.side or "S" }
    plan.zones = self.zones
    plan.layout = self.def.id
    Layouts.metrics.planned = Layouts.metrics.planned + 1
    Layouts.metrics.conflicts = Layouts.metrics.conflicts + plan.conflicts
    return plan
end

-- layout id for a compound kit op; a relayout entry applies only to sites stamped with its planVersion or later,
-- so a site keeps the layout it was started with; the second result is the version the sheet keeps
function Layouts.layoutFor(item, site)
    local alt = type(item) == "table" and item.relayout or nil
    if type(alt) ~= "table" or type(alt.id) ~= "string" then return item and item.layout, nil end
    local version = type(site) == "table" and tonumber(site.planVersion) or nil
    version = version or tonumber(alt.base) or 1
    if version >= (tonumber(alt.from) or math.huge) then return alt.id, version end
    return item.layout, version
end

function Layouts.plan(id, cx, cy, z, seed)
    local def = Layouts.get(id)
    if def == nil then return nil, "layout_unknown" end
    local ctx = Layouts.new(def, cx, cy, z, seed)
    def.build(ctx)
    return ctx:finish(def.order, def.limits, def.entrance)
end

Layouts.add({
    id = "military_fort", w = 47, h = 39,
    entrance = { u = 22, v = 38, side = "S" },
    order = { guard = 1, sniper = 2, radio = 3, cook = 4, mechanic = 5, work = 6, squad = 7, patrol = 8,
        roof = 9, rest = 10, eat = 11, drink = 11, window = 12 },
    limits = { guard = 4, sniper = 4, cook = 2, mechanic = 1, work = 2, squad = 3, patrol = 2, roof = 2, rest = 3,
        window = 1 },
    build = function(L)
        L:wall("block", { { side = "S", at = 21, kind = "bigGate" }, { side = "N", at = 22, kind = "gate" } })
        L:tower(1, 1, "S", "N")
        L:tower(40, 1, "S", "N")
        L:tower(1, 34, "N", "S")
        L:tower(40, 34, "N", "S")
        local barracks = L:lot("barracks", 8, 2, 9, 7)
        local kitchen = L:lot("kitchen", 19, 2, 9, 7)
        local command = L:lot("command", 30, 2, 9, 7)
        local garage = L:garage(3, 21, 8, 7)
        local vault = L:lot("vault", 13, 21, 9, 7)
        local shed = L:lot("shed", 24, 21, 9, 7)
        local medical = L:lot("clinic", 35, 21, 9, 7)
        L:track(2, 11, 44, 11, 3)
        L:track(22, 37, 22, 30, 3)
        L:track(3, 30, 44, 30, 2)
        L:track(12, 29, 12, 12, 2)
        L:track(34, 29, 34, 12, 2)
        for _, b in ipairs({ barracks, kitchen, command }) do L:spur(b, 11) end
        for _, b in ipairs({ garage, vault, shed, medical }) do L:spur(b, 30) end
        L:parking(3, 31, 9, 3, garage)
        L:zone("muster", 8, 13, 38, 19)
        L:prop(17, 14, "street_decoration_01_28")
        L:prop(18, 14, "street_decoration_01_28")
        L:prop(28, 14, "street_decoration_01_28")
        L:prop(29, 14, "street_decoration_01_28")
        L:prop(14, 17, "location_military_generic_01_2")
        L:prop(14, 18, "location_military_generic_01_3")
        L:prop(32, 17, "location_military_generic_01_0")
        L:prop(32, 18, "location_military_generic_01_5")
        L:prop(9, 15, "trashcontainers_01_17")
        L:prop(37, 15, "trashcontainers_01_21")
        L:prop(20, 31, "fencing_01_100")
        L:prop(21, 31, "fencing_01_100")
        L:prop(24, 31, "fencing_01_100")
        L:prop(25, 31, "fencing_01_100")
        L:prop(42, 31, "location_business_machinery_01_48")
        L:prop(43, 31, "location_business_machinery_01_40")
        L:generator(44, 12)
        L:flood(19, 36, "S")
        L:flood(26, 36, "S")
        L:flood(11, 16, "S")
        L:flood(36, 18, "S")
        L:flood(22, 13, "N")
        L:post(18, 35, "guard", nil, { u = 22, v = 44 })
        L:post(27, 35, "guard", nil, { u = 22, v = 44 })
        L:post(18, 33, "guard", nil, { u = 22, v = 44 })
        L:post(27, 33, "guard", nil, { u = 22, v = 44 })
        for _, spot in ipairs({ 20, 22, 24, 26 }) do
            L:post(spot, 16, "squad", nil, { u = 22, v = 20 })
        end
        L:post(6, 12, "patrol")
        L:post(40, 12, "patrol")
    end,
})

Layouts.add({
    id = "survivor_farmstead", w = 41, h = 35,
    entrance = { u = 20, v = 34, side = "S" },
    order = { guard = 1, sniper = 2, cook = 3, farm = 4, sit = 5, guitar = 5, work = 6, rest = 7, patrol = 8,
        roof = 9, eat = 10, drink = 10, window = 12 },
    limits = { guard = 2, sniper = 1, cook = 1, farm = 4, sit = 3, work = 1, rest = 2, patrol = 1, roof = 1, window = 1 },
    build = function(L)
        L:wall("fence", { { side = "S", at = 19, kind = "farmgate" }, { side = "S", at = 20, kind = "farmgate" },
            { side = "N", at = 20, kind = "farmgate" } })
        L:tower(34, 1, "S", "N")
        local house = L:lot("farmhouse", 5, 3, 11, 7)
        local barn = L:lot("barn", 19, 3, 9, 7)
        local shed = L:lot("shed", 24, 23, 9, 7)
        L:pen(25, 13, 9, 6, { "hen", "hen", "cow" })
        L:garden(3, 25, 15, 7)
        L:plaza(14, 16)
        L:track(3, 11, 37, 11, 2)
        L:track(20, 33, 20, 12, 2)
        L:track(3, 32, 37, 32, 1)
        L:spur(house, 11)
        L:spur(barn, 11)
        L:spur(shed, 32)
        L:prop(35, 22, "trashcontainers_01_0")
        L:prop(36, 22, "industry_01_22")
        L:prop(37, 22, "location_military_generic_01_6")
        L:prop(35, 26, "logs")
        L:prop(36, 28, "location_military_generic_01_6")
        L:prop(21, 16, "appliances_cooking_01_44")
        L:prop(34, 20, "furniture_storage_02_16")
        L:prop(37, 13, "location_farm_accesories_01_8")
        L:prop(10, 23, "location_farm_accesories_01_36")
        L:prop(3, 22, "trashcontainers_01_17")
        L:generator(38, 30)
        L:flood(18, 31, "S")
        L:flood(23, 31, "S")
        L:post(18, 32, "guard", nil, { u = 20, v = 40 })
        L:post(22, 32, "guard", nil, { u = 20, v = 40 })
        L:post(21, 2, "guard", nil, { u = 20, v = -6 })
        L:post(36, 13, "patrol")
    end,
})

Layouts.add({
    id = "trader_market", w = 51, h = 33,
    entrance = { u = 24, v = 32, side = "S" },
    order = { guard = 1, sniper = 2, trade = 3, work = 4, sit = 5, guitar = 5, patrol = 6, eat = 7, drink = 7,
        roof = 9, rest = 10, window = 12 },
    limits = { guard = 3, sniper = 3, trade = 5, work = 1, sit = 2, patrol = 1, roof = 1, window = 1 },
    build = function(L)
        L:wall("palisade", { { side = "S", at = 23, kind = "bigGate" }, { side = "N", at = 24, kind = "gate" } })
        L:tower(14, 28, "N", "S")
        L:tower(31, 28, "N", "S")
        L:tower(1, 1, "S", "N")
        L:tower(44, 1, "S", "N")
        local tavern = L:lot("tavern", 7, 2, 11, 7)
        local store = L:lot("depot", 29, 2, 9, 7)
        local smithy = L:lot("shed", 3, 21, 9, 7)
        local depot = L:lot("depot", 40, 21, 9, 7)
        L:track(2, 15, 48, 15, 3)
        L:track(24, 31, 24, 10, 3)
        L:spur(tavern, 10)
        L:spur(store, 10)
        L:spur(smithy, 29)
        L:spur(depot, 29)
        L:plaza(25, 15)
        for _, u in ipairs({ 3, 9, 15 }) do
            L:stall(u, 11, "N", "hardware")
            L:stall(u, 17, "S", "rations")
        end
        L:stall(33, 11, "N", "medicine")
        L:stall(39, 11, "N", "rations")
        L:stall(45, 11, "N", "hardware")
        L:stall(33, 17, "S", "rations")
        L:stall(39, 17, "S", "hardware")
        L:stall(45, 17, "S", "munitions")
        L:prop(20, 30, "fencing_01_100")
        L:prop(29, 30, "fencing_01_100")
        L:prop(21, 24, "location_business_machinery_01_48")
        L:prop(28, 24, "trashcontainers_01_21")
        L:prop(13, 26, "industry_01_22")
        L:prop(36, 26, "location_military_generic_01_6")
        L:generator(49, 12)
        L:flood(21, 30, "S")
        L:flood(28, 30, "S")
        L:flood(10, 20, "S")
        L:flood(40, 20, "S")
        L:post(21, 29, "guard", nil, { u = 24, v = 40 })
        L:post(28, 29, "guard", nil, { u = 24, v = 40 })
        L:post(21, 26, "guard", nil, { u = 24, v = 40 })
        L:post(28, 26, "guard", nil, { u = 24, v = 40 })
        L:post(26, 2, "guard", nil, { u = 24, v = -6 })
        L:post(12, 22, "patrol")
        L:post(38, 22, "patrol")
    end,
})

Layouts.add({
    id = "prison_yard", w = 45, h = 41,
    entrance = { u = 21, v = 40, side = "S" },
    order = { guard = 1, sniper = 2, radio = 3, cook = 4, mechanic = 5, work = 6, sit = 7, rest = 8, patrol = 9,
        roof = 10, eat = 11, drink = 11, window = 12 },
    limits = { guard = 4, sniper = 4, cook = 1, mechanic = 1, work = 2, sit = 3, rest = 3, patrol = 2, roof = 2,
        window = 1 },
    build = function(L)
        L:wall("block", { { side = "S", at = 20, kind = "bigGate" } },
            { { side = "W", at = 24, kind = "junction" } })
        L:cross("block", 24, { { at = 21, kind = "gate" } })
        L:tower(1, 1, "S", "N")
        L:tower(38, 1, "S", "N")
        L:tower(1, 36, "N", "S")
        L:tower(38, 36, "N", "S")
        local cellsA = L:lot("cellblock", 8, 2, 13, 7)
        local mess = L:lot("kitchen", 24, 2, 9, 7)
        local cellsB = L:lot("cellblock", 4, 13, 13, 7)
        local works = L:lot("shed", 30, 13, 9, 7)
        local command = L:lot("command", 5, 27, 9, 7)
        local garage = L:garage(33, 27, 8, 7)
        L:track(2, 10, 43, 10, 2)
        L:track(2, 22, 43, 22, 2)
        L:track(21, 39, 21, 25, 3)
        L:spur(cellsA, 10)
        L:spur(mess, 10)
        L:spur(cellsB, 22)
        L:spur(works, 22)
        L:spur(command, 35)
        L:spur(garage, 35)
        L:track(2, 35, 43, 35, 2)
        L:zone("yard", 18, 11, 29, 21)
        L:prop(20, 15, "benchFacingS")
        L:prop(25, 18, "benchFacingN")
        L:prop(22, 12, "location_business_machinery_01_40")
        L:prop(26, 12, "location_business_machinery_01_48")
        L:prop(19, 19, "trashcontainers_01_17")
        L:prop(28, 15, "trashcontainers_01_21")
        L:prop(18, 33, "fencing_01_100")
        L:prop(19, 33, "fencing_01_100")
        L:prop(24, 33, "fencing_01_100")
        L:prop(25, 33, "fencing_01_100")
        L:prop(41, 22, "location_military_knox_01_0")
        L:generator(43, 11)
        L:flood(17, 11, "S")
        L:flood(30, 22, "S")
        L:flood(17, 38, "S")
        L:flood(26, 38, "S")
        L:flood(22, 30, "N")
        L:post(18, 37, "guard", nil, { u = 21, v = 46 })
        L:post(26, 37, "guard", nil, { u = 21, v = 46 })
        L:post(19, 26, "guard", nil, { u = 21, v = 20 })
        L:post(24, 26, "guard", nil, { u = 21, v = 20 })
        L:post(20, 16, "sit", nil, { u = 21, v = 14 })
        L:post(21, 16, "sit", nil, { u = 21, v = 14 })
        L:post(25, 17, "sit", nil, { u = 25, v = 19 })
        L:post(26, 17, "sit", nil, { u = 25, v = 19 })
        L:post(10, 24, "patrol")
        L:post(34, 24, "patrol")
    end,
})

Layouts.add({
    id = "ranger_camp", w = 33, h = 27,
    entrance = { u = 15, v = 26, side = "S" },
    order = { guard = 1, sniper = 2, radio = 3, cook = 4, sit = 5, guitar = 5, farm = 6, work = 7, rest = 8,
        eat = 9, drink = 9, roof = 10, window = 12 },
    limits = { guard = 1, sniper = 1, cook = 1, sit = 3, farm = 3, work = 1, rest = 2, roof = 1, window = 1 },
    build = function(L)
        L:wall("fence", { { side = "S", at = 15, kind = "wicket" }, { side = "N", at = 16, kind = "wicket" } })
        L:tower(26, 1, "S", "N")
        local lodge = L:lot("lodge", 4, 3, 11, 7)
        local shed = L:lot("shed", 21, 14, 9, 7)
        L:plaza(12, 16)
        L:garden(16, 21, 9, 5)
        L:track(15, 25, 15, 11, 1)
        L:track(3, 11, 30, 11, 1)
        L:spur(lodge, 11)
        L:spur(shed, 22)
        L:prop(2, 13, "tent")
        L:prop(2, 17, "tent")
        L:prop(2, 21, "tent")
        L:prop(6, 23, "tent")
        L:prop(18, 12, "logs")
        L:prop(19, 12, "logs")
        L:prop(18, 17, "appliances_cooking_01_44")
        L:prop(24, 12, "location_military_generic_01_6")
        L:prop(30, 13, "trashcontainers_01_0")
        L:prop(2, 8, "trashcontainers_01_17")
        L:flood(12, 24, "S")
        L:post(14, 24, "guard", nil, { u = 14, v = 32 })
        L:post(28, 11, "patrol")
        L:generator(31, 22)
    end,
})

Layouts.add({
    id = "raider_stronghold", w = 43, h = 37,
    entrance = { u = 9, v = 36, side = "S" },
    order = { guard = 1, sniper = 2, mechanic = 3, sit = 4, guitar = 4, work = 5, patrol = 6, rest = 7, farm = 8,
        eat = 9, drink = 9, roof = 10, window = 12 },
    limits = { guard = 3, sniper = 3, mechanic = 1, sit = 5, work = 1, patrol = 2, rest = 3, farm = 1, roof = 1,
        window = 1 },
    build = function(L)
        L:wall("palisade", { { side = "S", at = 8, kind = "bigGate" }, { side = "N", at = 33, kind = "wicket" } })
        L:tower(1, 1, "S", "N")
        L:tower(36, 1, "S", "N")
        L:tower(15, 28, "N", "S")
        local bunks = L:lot("barracks", 8, 3, 11, 7)
        local hall = L:lot("depot", 22, 3, 9, 7)
        local garage = L:garage(26, 22, 8, 7)
        L:pen(30, 12, 9, 5, { "cow", "hen" })
        L:plaza(16, 17)
        L:track(2, 11, 40, 11, 2)
        L:track(9, 35, 9, 12, 3)
        L:spur(bunks, 11)
        L:spur(hall, 11)
        L:spur(garage, 31)
        L:track(2, 31, 40, 31, 1)
        L:vehicle(4, 31, "Base.CarNormal", "E")
        L:prop(13, 29, "street_decoration_01_28")
        L:prop(13, 30, "street_decoration_01_29")
        L:prop(6, 27, "fencing_01_100")
        L:prop(7, 27, "fencing_01_100")
        L:prop(12, 27, "fencing_01_100")
        L:prop(13, 27, "fencing_01_100")
        L:prop(21, 23, "location_business_machinery_01_48")
        L:prop(22, 23, "location_business_machinery_01_40")
        L:prop(36, 26, "trashcontainers_01_17")
        L:prop(37, 26, "trashcontainers_01_21")
        L:prop(38, 26, "location_military_knox_01_0")
        L:prop(21, 15, "appliances_cooking_01_44")
        L:prop(3, 14, "location_military_generic_01_0")
        L:prop(3, 15, "location_military_generic_01_2")
        L:prop(4, 20, "industry_01_22")
        L:generator(40, 6)
        L:flood(6, 33, "S")
        L:flood(13, 33, "S")
        L:flood(24, 17, "S")
        L:post(7, 33, "guard", nil, { u = 9, v = 42 })
        L:post(12, 33, "guard", nil, { u = 9, v = 42 })
        L:post(9, 30, "guard", nil, { u = 9, v = 42 })
        L:post(4, 25, "patrol")
        L:post(38, 18, "patrol")
    end,
})

return Layouts
