require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/GunLoot/ALifeGunLootData"

ProjectALife = ProjectALife or {}
if ProjectALife.GunLoot ~= nil then return ProjectALife.GunLoot end

local GunLoot = {
    adapters = {},
    infoCache = {},
    keyCache = {},
    metrics = { guns = 0, jsGiven = 0, m16 = 0, m16Worn = 0, bags = 0, bagsCapped = 0, bagsSkipped = 0 },
}
ProjectALife.GunLoot = GunLoot

function GunLoot.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function GunLoot.hash(seed, purpose)
    local hash = 0
    local text = tostring(seed or "") .. ":" .. tostring(purpose)
    for index = 1, #text do hash = (hash * 31 + string.byte(text, index)) % 2147483647 end
    return hash
end

function GunLoot.roll(seed, purpose, percent)
    return GunLoot.hash(seed, purpose) % 100 < (tonumber(percent) or 0)
end

function GunLoot.known(fullType)
    local adapter = GunLoot.adapters.known
    if type(adapter) == "function" then return adapter(fullType) == true end
    local factions = ProjectALife.Factions3
    if factions ~= nil and type(factions.scriptKnown) == "function" then return factions.scriptKnown(fullType) == true end
    return true
end

function GunLoot.jsAvailable()
    local factions = ProjectALife.Factions3
    if factions ~= nil and type(factions.js5Available) == "function" then return factions.js5Available() == true end
    return true
end

function GunLoot.usable(fullType)
    if fullType == "Base.JS5_SMG" and not GunLoot.jsAvailable() then return false end
    return GunLoot.known(fullType)
end

function GunLoot.tierOfDay(day)
    local tier = 1
    for index, from in ipairs(ProjectALife.GunLootData.tierDays) do
        if (tonumber(day) or 0) >= from then tier = index end
    end
    return tier
end

function GunLoot.factionOf(factionId)
    local adapter = GunLoot.adapters.faction
    if type(adapter) == "function" then return adapter(factionId) end
    local catalog = ProjectALife.Catalog
    if catalog ~= nil and type(catalog.faction) == "function" then return catalog.faction(factionId) end
    return nil
end

function GunLoot.groupOf(profile)
    local data = ProjectALife.GunLootData
    local progression = ProjectALife.LoadoutProgression
    if progression == nil or type(progression.classify) ~= "function" then return "civil", "civilian", "" end
    local class, bloc, role = progression.classify(profile)
    return data.groupOfBloc[tostring(bloc)] or (class == "armed" and "armed") or "civil", tostring(bloc), tostring(role)
end

function GunLoot.infoOf(profile)
    if type(profile) ~= "table" or type(profile.general) ~= "table" then return nil end
    local key = tostring(profile.id or profile.general.faction or "")
    local cached = GunLoot.infoCache[key]
    if cached ~= nil then return cached end
    local data = ProjectALife.GunLootData
    local factionId = tostring(profile.general.faction or "")
    local faction = GunLoot.factionOf(factionId)
    local spawn = type(faction) == "table" and type(faction.spawn) == "table" and faction.spawn or {}
    local group, bloc, role = GunLoot.groupOf(profile)
    local progression = ProjectALife.LoadoutProgression
    local visitor = spawn.visitorOnly == true
    local combat = not visitor and data.skipFactions[factionId] ~= true and data.skipRoles[role] ~= true
    if combat and progression ~= nil and type(progression.noncombat) == "function" and progression.noncombat(profile) then
        combat = false
    end
    local info = {
        tier = GunLoot.tierOfDay(spawn.firstDay), group = group, bloc = bloc, role = role,
        armable = combat, bagable = not visitor and data.skipFactions[factionId] ~= true,
    }
    GunLoot.infoCache[key] = info
    return info
end

function GunLoot.sortedKeys(weights)
    local keys = {}
    for key in pairs(weights) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

function GunLoot.pick(weights, seed, purpose, usable)
    if type(weights) ~= "table" then return nil end
    local keys, total = {}, 0
    for _, key in ipairs(GunLoot.sortedKeys(weights)) do
        local weight = tonumber(weights[key]) or 0
        if weight > 0 and (usable == nil or usable(key)) then
            keys[#keys + 1] = key
            total = total + weight
        end
    end
    if total <= 0 then return nil end
    local point = GunLoot.hash(seed, purpose) % total
    for _, key in ipairs(keys) do
        point = point - weights[key]
        if point < 0 then return key end
    end
    return keys[#keys]
end

function GunLoot.hasGun(value)
    return type(value) == "string" and value ~= "" and string.lower(value) ~= "none"
end

function GunLoot.seedOf(plan, actor)
    return tostring(plan.appearanceSeed or (type(actor) == "table" and actor.uid) or "")
end

function GunLoot.armPlan(plan, profile, actor)
    if not GunLoot.on("gunloot_guns") then return plan end
    if type(plan) ~= "table" or type(plan.weapons) ~= "table" or type(profile) ~= "table" then return plan end
    if profile.shippedProgression ~= true or GunLoot.hasGun(plan.weapons.primary) then return plan end
    local info = GunLoot.infoOf(profile)
    if info == nil or not info.armable then return plan end
    local data = ProjectALife.GunLootData
    local seed = GunLoot.seedOf(plan, actor)
    if not GunLoot.roll(seed, "gl_has", data.topUp[info.tier]) then return plan end
    local pool = data.guns[info.tier] and data.guns[info.tier][info.group] or nil
    local noJs5 = info.group == "civil" and GunLoot.on("js5_faction_loadouts")
    local gun = GunLoot.pick(pool, seed, "gl_gun", function(key)
        if noJs5 and key == "Base.JS5_SMG" then return false end
        return GunLoot.usable(key)
    end)
    if gun == nil then return plan end
    plan.weapons.primary = gun
    if type(plan.ammo) ~= "table" then plan.ammo = { primary = 0, secondary = 0 } end
    plan.ammo.primary = data.mags
    plan.ammoMode = plan.ammoMode or {}
    plan.ammoMode.primary = "magazines"
    plan.firearmsAuthored = true
    GunLoot.metrics.guns = GunLoot.metrics.guns + 1
    if gun == "Base.JS5_SMG" then GunLoot.metrics.jsGiven = GunLoot.metrics.jsGiven + 1 end
    if gun == data.m16.item then GunLoot.metrics.m16 = GunLoot.metrics.m16 + 1 end
    return plan
end

function GunLoot.wearM16(plan, profile, actor)
    if not GunLoot.on("gunloot_m16worn") then return false end
    local data = ProjectALife.GunLootData
    local item = data.m16.item
    if plan.weapons.primary ~= item and plan.weapons.secondary ~= item then return false end
    if type(plan.drop) ~= "table" then return false end
    local info = GunLoot.infoOf(profile)
    local group = info ~= nil and info.group or "civil"
    local rating = data.m16.rating[group] or data.m16.rating.civil
    if GunLoot.roll(GunLoot.seedOf(plan, actor), "gl_m16", data.m16.scrapShare) then rating = data.m16.scrapRating end
    local current = tonumber(plan.drop.weaponCondition)
    if current ~= nil and current < rating then rating = current end
    plan.drop.weaponConditionBy = plan.drop.weaponConditionBy or {}
    plan.drop.weaponConditionBy[item] = math.max(1, rating)
    GunLoot.metrics.m16Worn = GunLoot.metrics.m16Worn + 1
    return true
end

function GunLoot.conditionFor(plan, itemType)
    local drop = type(plan) == "table" and plan.drop or nil
    if type(drop) ~= "table" then return nil end
    local by = drop.weaponConditionBy
    if type(by) == "table" and by[itemType] ~= nil then return by[itemType] end
    return drop.weaponCondition
end

function GunLoot.backBlocked(entries)
    local data = ProjectALife.GunLootData
    for _, entry in ipairs(entries) do
        if type(entry) == "table" and data.backBlockers[tostring(entry.slot)] == true then return true end
    end
    return false
end

function GunLoot.backIndex(entries)
    local data = ProjectALife.GunLootData
    for index, entry in ipairs(entries) do
        if type(entry) == "table" and (entry.slot == "Back" or data.bagRank[tostring(entry.itemType)] ~= nil) then
            return index
        end
    end
    return nil
end

function GunLoot.bagPick(info, seed)
    local data = ProjectALife.GunLootData
    local pool = data.bags[info.tier] and data.bags[info.tier][info.group] or nil
    return GunLoot.pick(pool, seed, "gl_bag", GunLoot.known)
end

function GunLoot.dressBag(plan, profile, actor)
    if not GunLoot.on("gunloot_bags") then return false end
    if type(plan) ~= "table" or type(plan.clothing) ~= "table" or type(profile) ~= "table" then return false end
    if profile.shippedProgression ~= true then return false end
    local memory = type(actor) == "table" and actor.memory or nil
    if type(memory) == "table" and (memory.visit ~= nil or memory.person ~= nil) then return false end
    local info = GunLoot.infoOf(profile)
    if info == nil or not info.bagable then return false end
    local data = ProjectALife.GunLootData
    local seed = GunLoot.seedOf(plan, actor)
    local entries = plan.clothing
    local index = GunLoot.backIndex(entries)
    if index ~= nil then
        local rank = data.bagRank[tostring(entries[index].itemType)]
        if rank == nil or rank <= data.bagCap[info.tier][info.group] then return false end
        local swap = GunLoot.bagPick(info, seed)
        if swap == nil then
            table.remove(entries, index)
        else
            entries[index].itemType = swap
            entries[index].tint = nil
        end
        GunLoot.metrics.bagsCapped = GunLoot.metrics.bagsCapped + 1
        return true
    end
    if not GunLoot.roll(seed, "gl_bagroll", data.bagShare[info.tier][info.group]) then return false end
    if GunLoot.backBlocked(entries) then
        GunLoot.metrics.bagsSkipped = GunLoot.metrics.bagsSkipped + 1
        return false
    end
    local item = GunLoot.bagPick(info, seed)
    if item == nil then return false end
    entries[#entries + 1] = { slot = "Back", itemType = item }
    local hydrator = ProjectALife.ProfileHydrator
    if hydrator ~= nil and type(hydrator.renderOrder) == "function" then hydrator.renderOrder(entries) end
    GunLoot.metrics.bags = GunLoot.metrics.bags + 1
    return true
end

function GunLoot.finish(plan, profile, actor)
    if type(plan) ~= "table" or type(plan.weapons) ~= "table" then return plan end
    GunLoot.wearM16(plan, profile, actor)
    GunLoot.dressBag(plan, profile, actor)
    return plan
end

function GunLoot.qaLine()
    local m = GunLoot.metrics
    return "guns=" .. m.guns .. " js5=" .. m.jsGiven .. " m16=" .. m.m16 .. " m16Worn=" .. m.m16Worn
        .. " bags=" .. m.bags .. " bagsCapped=" .. m.bagsCapped .. " bagsSkipped=" .. m.bagsSkipped
end

return GunLoot
