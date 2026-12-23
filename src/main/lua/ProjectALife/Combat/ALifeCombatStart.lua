require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Start = {
    data = {
        gunZombies = 5,
        meleeZombies = 3,
        perAlly = 2,
        allyCap = 6,
        healthFloor = 0.55,
    },
    metrics = { asked = 0, stood = 0, unarmed = 0, crowd = 0, hurt = 0, broken = 0 },
    row = "combat3_stand",
}
ProjectALife.CombatStart = Start

function Start.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(Start.row) == true
end

function Start.reset()
    for key in pairs(Start.metrics) do Start.metrics[key] = 0 end
end

function Start.armedKind(shell)
    local survival = ProjectALife.Survival
    if survival ~= nil and type(survival.hasFirearm) == "function" then
        local ok, armed = pcall(survival.hasFirearm, shell)
        if ok and armed == true then return "gun" end
    end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.weaponFor) ~= "function" then return nil end
    local ok, weapon = pcall(combat.weaponFor, shell)
    if not ok or weapon == nil or combat.isRanged(weapon) then return nil end
    local named, fullType = pcall(function() return tostring(weapon:getFullType()) end)
    if named and fullType == "Base.BareHands" then return nil end
    return "melee"
end

function Start.holds(actor, shell, now)
    if not Start.on() or type(actor) ~= "table" or actor.uid == nil or shell == nil then return false end
    local metrics, data = Start.metrics, Start.data
    metrics.asked = metrics.asked + 1
    local kind = Start.armedKind(shell)
    if kind == nil then
        metrics.unarmed = metrics.unarmed + 1
        return false
    end
    local survival = ProjectALife.Survival
    if survival ~= nil and type(survival.healthRatio) == "function" then
        local ok, ratio = pcall(survival.healthRatio, actor, shell)
        if ok and tonumber(ratio) ~= nil and ratio < data.healthFloor then
            metrics.hurt = metrics.hurt + 1
            return false
        end
    end
    local bravery = ProjectALife.Bravery
    if bravery ~= nil and type(bravery.broken) == "function" and bravery.broken(actor, shell, now) then
        metrics.broken = metrics.broken + 1
        return false
    end
    local fear = ProjectALife.ModuleFear
    if fear == nil or type(fear.scan) ~= "function" then return false end
    local scan = fear.scan(actor, shell, now)
    local allies = 0
    if bravery ~= nil and type(bravery.refresh) == "function" then
        local state = bravery.refresh(actor, shell, now)
        allies = math.min(data.allyCap, tonumber(state.allyNear) or 0)
    end
    local limit = (kind == "gun" and data.gunZombies or data.meleeZombies) + allies * data.perAlly
    if scan.count > limit then
        metrics.crowd = metrics.crowd + 1
        return false
    end
    metrics.stood = metrics.stood + 1
    return true
end

function Start.qaLine()
    local m = Start.metrics
    return "[ALIFE-QA] CombatStart: asked=" .. m.asked .. " stood=" .. m.stood .. " unarmed=" .. m.unarmed
        .. " crowd=" .. m.crowd .. " hurt=" .. m.hurt .. " broken=" .. m.broken
end

return Start
