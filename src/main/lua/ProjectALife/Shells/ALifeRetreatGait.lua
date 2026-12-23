require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Records/ALifeCombatQa3Data"
require "ProjectALife/Shells/ALifeCombatKite"

ProjectALife = ProjectALife or {}

local Gait = {
    metrics = { away = 0, stamps = 0, runs = 0 },
}
ProjectALife.RetreatGait = Gait

function Gait.on()
    local experiments = ProjectALife.Experiments
    if experiments ~= nil and type(experiments.memoEnabled) == "function" then return experiments.memoEnabled("combatqa3_retreat") end
    return experiments ~= nil and experiments.enabled("combatqa3_retreat") == true
end

function Gait.dot(shell, current)
    if current.ProjectALifePathActive ~= true or shell.getPathFindBehavior2 == nil then return nil end
    local aimX, aimY = tonumber(current.ProjectALifeAimAtX), tonumber(current.ProjectALifeAimAtY)
    if aimX == nil or aimY == nil then return nil end
    local behavior = shell:getPathFindBehavior2()
    if behavior == nil or behavior.getTargetX == nil then return nil end
    local x, y = shell:getX(), shell:getY()
    local mx, my = behavior:getTargetX() - x, behavior:getTargetY() - y
    local fx, fy = aimX - x, aimY - y
    local ml, fl = math.sqrt(mx * mx + my * my), math.sqrt(fx * fx + fy * fy)
    if ml < ProjectALife.CombatQa3Data.gait.minTiles or fl < 0.5 then return nil end
    return (mx * fx + my * fy) / (ml * fl)
end

function Gait.held(current, now)
    return now < (tonumber(current.ProjectALifeAwayRunUntilMs) or 0)
end

function Gait.away(shell, current, now)
    if not Gait.on() then return false end
    if ProjectALife.CombatKite ~= nil and ProjectALife.CombatKite.gaitVeto(current, now) then return false end
    local fence = ProjectALife.AIFence
    if fence ~= nil and type(fence.heavyWalk) == "function" and fence.heavyWalk(current) then return false end
    local data = ProjectALife.CombatQa3Data.gait
    local last = tonumber(current.ProjectALifeAwayCheckMs)
    if last ~= nil and now >= last and now - last < data.checkMs then return Gait.held(current, now) end
    current.ProjectALifeAwayCheckMs = now
    local dot = Gait.dot(shell, current)
    if dot ~= nil and dot < data.awayDot then
        if not Gait.held(current, now) then Gait.metrics.away = Gait.metrics.away + 1 end
        current.ProjectALifeAwayRunUntilMs = now + data.stampMs
        Gait.metrics.stamps = Gait.metrics.stamps + 1
        local endurance = tonumber(current.ProjectALifeEndurance) or 100
        if current.ProjectALifePace == "walk" and current.ProjectALifeWoundLeg ~= true and endurance > data.jogFloor then
            current.ProjectALifePace = "run"
            shell:SetVariable("ALifePace", "run")
            Gait.metrics.runs = Gait.metrics.runs + 1
        end
        return true
    end
    if dot == nil or dot > data.leaveDot then current.ProjectALifeAwayRunUntilMs = nil end
    return Gait.held(current, now)
end

return Gait
