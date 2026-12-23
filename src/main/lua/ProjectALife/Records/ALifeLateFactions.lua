require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Evolution/ALifeEvolutionData"

ProjectALife = ProjectALife or {}
local Late = {}
ProjectALife.LateFactions = Late
Late.kinds = { alife_iron_orchard = "raider", alife_argent_isolation = "hazmat", alife_blackglass = "special" }

function Late.kind(id)
    return Late.kinds[tostring(id or "")]
end

function Late.setting(key, fallback)
    local settings = ProjectALife.Settings
    local current = type(settings) == "table" and settings.current or nil
    if type(current) == "table" and current[key] ~= nil then return current[key] end
    return fallback
end

function Late.allows(faction, day)
    local kind = type(faction) == "table" and Late.kind(faction.id) or nil
    if kind == nil then return true end
    if Late.setting("lateFactionsEnabled", true) == false then return false end
    local key, fallback = "lateFactionStartDay", 14
    if kind == "special" then key, fallback = "lateSpecialForcesStartDay", 21 end
    local first = math.max(0, tonumber(Late.setting(key, fallback)) or fallback)
    return (tonumber(day) or 0) >= first
end

Late.fullRaidKinds = { hazmat = true, special = true }
Late.raidWeightPercent = 100

function Late.raidOnlyOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("late_raid_only") == true
end

-- hazmat and special forces kinds spawn only as full-scale raid attackers
function Late.raidOnly(faction)
    local id = faction
    if type(faction) == "table" then id = faction.id end
    local kind = Late.kinds[tostring(id or "")]
    if kind == nil or Late.fullRaidKinds[kind] ~= true then return false end
    return Late.raidOnlyOn()
end

function Late.encounterAllowed(faction, encounter)
    return encounter == "fullscale_raid" or not Late.raidOnly(faction)
end

function Late.raidScale()
    local percent = tonumber(Late.setting("lateRaidWeightPercent", Late.raidWeightPercent)) or 100
    return math.max(0, math.min(1000, percent)) / 100
end

-- full-scale raid attacker pick: other factions still need raid and fullscale_raid in their pool; row off: the old pick
function Late.raidPick(rules, catalog, point, unit)
    if not Late.raidOnlyOn() then
        return rules.pick(catalog, point, "raid", unit, true, nil, nil, "fullscale_raid")
    end
    local day, hour = rules.clock()
    local rows = rules.pickList(catalog, "fullscale_raid", true, day, hour, nil, function(faction)
        return Late.raidOnly(faction) or rules.encounters(faction.spawn, day).raid == true
    end)
    local scale = Late.raidScale()
    if scale ~= 1 then
        for _, row in ipairs(rows) do
            if Late.raidOnly(row.faction) then row.weight = row.weight * scale end
        end
    end
    return rules.pickAt(rows, point, unit)
end

function Late.shareFull(counts, factionId)
    if Late.kind(factionId) == nil or type(counts) ~= "table" then return false end
    local total = 0
    for _, count in pairs(counts) do total = total + math.max(0, tonumber(count) or 0) end
    local cap = math.max(2, math.ceil(total * 0.12))
    return (tonumber(counts[factionId]) or 0) >= cap
end

function Late.gunTier(itemType)
    local data = ProjectALife.EvolutionData
    local row = data ~= nil and type(data.guns) == "table" and data.guns[itemType] or nil
    return row ~= nil and tonumber(row.tier) or nil
end

-- Only a lower tier gun of a known type is replaced; shotguns, rifles and modded guns of equal or higher tier stay.
function Late.mayUpgrade(current, upgrade)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("fix5_late_upgrade") ~= true then return true end
    local have, want = Late.gunTier(current), Late.gunTier(upgrade)
    return have ~= nil and want ~= nil and have < want
end

function Late.lateRifle(memory, actor)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("audloot_late_variety") ~= true then
        return "Base.HuntingRifle"
    end
    local pool = { "Base.HuntingRifle", "Base.Shotgun", "" }
    local text = tostring(memory.identitySeed or actor.uid or "") .. ":late_rifle"
    local hash = 0
    for index = 1, #text do hash = (hash * 31 + string.byte(text, index)) % 2147483647 end
    local pick = pool[hash % #pool + 1]
    if pick == "" then return nil end
    return pick
end

function Late.enhance(actor, profile, plan, known, day)
    if profile.shippedProgression ~= true or (tonumber(day) or 0) < 14 then return plan end
    local scale = math.max(0, math.min(200, tonumber(Late.setting("lateWeaponScalePercent", 100)) or 100)) / 100
    if scale <= 0 or (tonumber(Late.setting("armingShare", 100)) or 100) <= 0 then return plan end
    local memory = type(actor.memory) == "table" and actor.memory or {}
    if memory.loadoutFixed == true then return plan end
    local rarity, progression = ProjectALife.LootRarity, ProjectALife.LoadoutProgression
    if rarity == nil or progression == nil then return plan end
    local factionId = type(profile.general) == "table" and profile.general.faction or nil
    local kind, class = Late.kind(factionId), rarity.factionClass(factionId)
    day = 14 + (day - 14) * math.max(0.1, tonumber(Late.setting("armingPace", 100)) or 100) / 100
    local phase = math.max(0, math.min(1, (day - 14) / 46))
    local band = rarity.classBand[class] or rarity.classBand.civilian
    local rating = math.min(band[2] / 10, (band[1] + (band[2] - band[1]) * phase) * scale / 10)
    if kind == "raider" then rating = math.min(2, rating) end
    if memory.weaponCondition == nil then
        if kind == "raider" then plan.drop.weaponCondition = math.min(tonumber(plan.drop.weaponCondition) or rating, rating)
        else plan.drop.weaponCondition = math.max(tonumber(plan.drop.weaponCondition) or 0, rating) end
    end
    if memory.clothingCondition == nil then plan.drop.armorCondition = math.max(tonumber(plan.drop.armorCondition) or 0, rating) end
    local cap = math.min(5, 2 + math.floor(phase * 3 * scale))
    if kind == "raider" then cap = 1 end
    for _, slot in ipairs({ "primary", "secondary" }) do
        if progression.isGun(plan.weapons[slot]) and plan.ammoMode and plan.ammoMode[slot] == "magazines" then
            if kind == "raider" then plan.ammo[slot] = math.min(tonumber(plan.ammo[slot]) or 0, cap)
            else plan.ammo[slot] = math.max(tonumber(plan.ammo[slot]) or 0, cap) end
        end
    end
    if kind ~= "raider" and memory.weaponChance == nil and progression.isGun(plan.weapons.primary) then
        local upgrade
        if class == "military" or class == "elite" then
            if day >= 30 / math.max(0.1, scale) then
                upgrade = "Base.AssaultRifle2"
                if progression.roleOf(profile.general.tags) == "gunner" then upgrade = "Base.AssaultRifle" end
            end
        elseif day >= 60 / math.max(0.1, scale) then upgrade = Late.lateRifle(memory, actor) end
        if upgrade ~= nil and (known == nil or known(upgrade)) and Late.mayUpgrade(plan.weapons.primary, upgrade) then
            plan.weapons.primary = upgrade
        end
    end
    if memory.clothingCondition == nil and type(plan.clothing) == "table" then
        local armor
        if day >= 60 / math.max(0.1, scale) and rarity.rank(class) >= 4 then armor = "Base.Vest_BulletArmy"
        elseif day >= 30 / math.max(0.1, scale) and rarity.rank(class) >= 3 then armor = "Base.Vest_BulletPolice" end
        if armor ~= nil and rarity.mayWear(armor, class, factionId) and (known == nil or known(armor)) then
            local found = false
            for _, entry in ipairs(plan.clothing) do
                if type(entry) == "table" and entry.slot == "Vest" then entry.itemType = armor; found = true; break end
            end
            if not found then plan.clothing[#plan.clothing + 1] = { slot = "Vest", itemType = armor } end
        end
    end
    return plan
end

return Late
