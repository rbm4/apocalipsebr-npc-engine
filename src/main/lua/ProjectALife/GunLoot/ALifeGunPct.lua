require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Records/ALifeLoadoutProgression"
require "ProjectALife/GunLoot/ALifeGunLoot"
require "ProjectALife/Compat/ALifeGunTiers"

ProjectALife = ProjectALife or {}
if ProjectALife.GunPct ~= nil then return ProjectALife.GunPct end

local GunPct = {
    metrics = { given = 0, stripped = 0, swapped = 0, kept = 0, empty = 0 },
}
ProjectALife.GunPct = GunPct

function GunPct.on()
    return ProjectALife.GunTiers.on("gunpct")
end

-- 1 = faction roster (old behaviour), 2 = fixed percent
function GunPct.mode()
    local value = tonumber(ProjectALife.GunTiers.setting("gunMode", "Loadouts_GunMode", 1)) or 1
    if value == 2 then return 2 end
    return 1
end

function GunPct.percent()
    local value = tonumber(ProjectALife.GunTiers.setting("gunPercent", "Loadouts_GunPercent", 100)) or 100
    return math.max(0, math.min(100, math.floor(value)))
end

function GunPct.hasGun(value)
    return type(value) == "string" and value ~= "" and string.lower(value) ~= "none"
end

function GunPct.context(plan, profile, actor)
    if type(plan) ~= "table" or type(plan.weapons) ~= "table" or type(profile) ~= "table" then return nil end
    if profile.shippedProgression ~= true then return nil end
    local progression = ProjectALife.LoadoutProgression
    if type(progression.classify) ~= "function" then return nil end
    local ok, class, bloc, role = pcall(progression.classify, profile)
    if not ok then return nil end
    if type(progression.noncombat) == "function" and progression.noncombat(profile) then return nil end
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    local info = ProjectALife.GunLoot.infoOf(profile)
    return {
        seed = tostring(plan.appearanceSeed or (type(actor) == "table" and actor.uid) or ""),
        day = tonumber(memory and memory.loadoutDay) or 0,
        class = class, bloc = tostring(bloc), role = tostring(role),
        category = ProjectALife.GunTiers.categoryOf(bloc),
        armable = info == nil or info.armable == true,
    }
end

function GunPct.hasAnyGun(plan)
    return GunPct.hasGun(plan.weapons.primary) or GunPct.hasGun(plan.weapons.secondary)
end

-- percent mode: the roll is per NPC and monotonic, so an NPC armed at 10 percent stays armed at 50
function GunPct.wants(ctx, percent)
    return ProjectALife.GunTiers.hash(ctx.seed, "gunpct") % 100 < percent
end

function GunPct.give(plan, ctx)
    local tiers = ProjectALife.GunTiers
    local gun = tiers.choose(ctx.category, ctx.day, ctx.seed, nil, nil, "gunpct")
    if gun == nil then
        GunPct.metrics.empty = GunPct.metrics.empty + 1
        return false
    end
    plan.weapons.primary = gun
    if type(plan.ammo) ~= "table" then plan.ammo = { primary = 0, secondary = 0 } end
    plan.ammo.primary = (ctx.class == "issued" or ctx.day >= 45) and 2 or 1
    plan.ammoMode = type(plan.ammoMode) == "table" and plan.ammoMode or {}
    plan.ammoMode.primary = "magazines"
    plan.firearmsAuthored = true
    GunPct.metrics.given = GunPct.metrics.given + 1
    return true
end

function GunPct.strip(plan, ctx)
    for _, slot in ipairs({ "primary", "secondary" }) do
        if GunPct.hasGun(plan.weapons[slot]) then
            plan.weapons[slot] = nil
            if type(plan.ammo) == "table" then plan.ammo[slot] = 0 end
        end
    end
    GunPct.metrics.stripped = GunPct.metrics.stripped + 1
end

-- a gunless NPC always carries a melee tool
function GunPct.floor(plan, ctx)
    local progression = ProjectALife.LoadoutProgression
    if not GunPct.hasAnyGun(plan) and type(progression.melee) == "function" then
        progression.melee(plan, ctx.class, ctx.bloc, ctx.day, ctx.seed)
    end
end

function GunPct.percentStep(plan, ctx)
    if GunPct.mode() ~= 2 then return end
    local has = GunPct.hasAnyGun(plan)
    if GunPct.wants(ctx, GunPct.percent()) then
        if has then
            GunPct.metrics.kept = GunPct.metrics.kept + 1
        elseif ctx.armable then
            GunPct.give(plan, ctx)
        end
    elseif has then
        GunPct.strip(plan, ctx)
    end
    GunPct.floor(plan, ctx)
end

-- Gunsmith: a share of the roster's vanilla guns becomes a 1993 gun of a tier picked for the faction category
function GunPct.gunsmithStep(plan, ctx)
    local tiers = ProjectALife.GunTiers
    if tiers.source() ~= "gunsmith" then return end
    local share = tiers.gunsmith.share[ctx.category] or 0
    for _, slot in ipairs({ "primary", "secondary" }) do
        local class = tiers.vanillaClass[plan.weapons[slot]]
        if class ~= nil and tiers.hash(ctx.seed, "gs93:" .. slot) % 100 < share then
            local gun = tiers.choose(ctx.category, ctx.day, ctx.seed, class, "gunsmith", "gs93:" .. slot)
            if gun ~= nil then
                plan.weapons[slot] = gun
                GunPct.metrics.swapped = GunPct.metrics.swapped + 1
            end
        end
    end
end

function GunPct.applyPlan(plan, profile, actor)
    local ctx = GunPct.context(plan, profile, actor)
    if ctx == nil then return plan end
    if GunPct.on() then GunPct.percentStep(plan, ctx) end
    GunPct.gunsmithStep(plan, ctx)
    return plan
end

function GunPct.qaLine()
    local m = GunPct.metrics
    return "[ALIFE-QA] GunPct: given=" .. m.given .. " stripped=" .. m.stripped .. " kept=" .. m.kept
        .. " swapped=" .. m.swapped .. " empty=" .. m.empty
end

return GunPct
