require "ProjectALife/Records/ALifeBehaviorSettings"
require "ProjectALife/Movement/ALifeEndurance"
require "ProjectALife/Shells/ALifeGait"

ProjectALife = ProjectALife or {}

local Charge = {
    settings = {
        reachFloor = 1.5,
        sprintFrom = 6,
        leaseMs = 900,
        jogFloor = 15,
    },
    metrics = { runs = 0, sprints = 0, leases = 0 },
}
ProjectALife.MeleeCharge = Charge

local function dataOf(shell)
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    local ok, data = pcall(shell.getModData, shell)
    if ok and type(data) == "table" then return data end
    return nil
end

function Charge.enabled()
    local settings = ProjectALife.BehaviorSettings
    local combat = type(settings) == "table" and settings.combat or nil
    return type(combat) ~= "table" or combat.meleeChargeRun ~= false
end

function Charge.active(shell, now)
    local data = dataOf(shell)
    if data == nil then return false end
    return (tonumber(now) or 0) < (tonumber(data.ProjectALifeChargeRunUntilMs) or 0)
end

function Charge.release(shell)
    local data = dataOf(shell)
    if data ~= nil then data.ProjectALifeChargeRunUntilMs = nil end
end

function Charge.reachOf(weapon, target)
    local Combat = ProjectALife.Combat
    local reach = tonumber(Combat.meleeReachFor(weapon, target)) or 0
    return math.max(Charge.settings.reachFloor, reach)
end

function Charge.applies(weapon, target, distance, tactic)
    if not Charge.enabled() then return false end
    local Combat = ProjectALife.Combat
    if weapon == nil or target == nil or distance == nil then return false end
    if Combat.isRanged(weapon) then return false end
    if tactic == "intimidate" then return false end
    if not Combat.targetIsHuman(target) then return false end
    if Combat.targetIsDown(target) then return false end
    return distance > Charge.reachOf(weapon, target)
end

function Charge.apply(actor, shell, weapon, target, distance, pace, tactic, now)
    if not Charge.applies(weapon, target, distance, tactic) then return pace end
    if pace == "sprint" then return pace end
    local data = dataOf(shell)
    if data == nil or data.ProjectALifeWoundLeg == true then return pace end
    if data.ProjectALifeDownedUntilMs ~= nil or data.ProjectALifeBleedOutAtMs ~= nil then return pace end
    local lungs = ProjectALife.Endurance.value(actor, shell, now)
    if lungs ~= nil and lungs <= Charge.settings.jogFloor then return pace end
    local lease = now + Charge.settings.leaseMs
    if not Charge.active(shell, now) then Charge.metrics.leases = Charge.metrics.leases + 1 end
    data.ProjectALifeChargeRunUntilMs = lease
    if distance > Charge.settings.sprintFrom
            and ProjectALife.Gait.grantBurst(actor, shell, target, now, distance, Charge.settings.sprintFrom) then
        Charge.metrics.sprints = Charge.metrics.sprints + 1
    end
    Charge.metrics.runs = Charge.metrics.runs + 1
    return "run"
end

return Charge
