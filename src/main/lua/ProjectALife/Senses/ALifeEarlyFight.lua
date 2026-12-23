require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Early = {
    data = {
        days = 3,
        healthFloor = 0.5,
        suppressMs = 2500,
        softRetreat = { engagement_pressure = true, contact_ended = true, recovery_pressure = true,
            endurance_or_recent_damage = true, elder_safety = true },
    },
    row = "earlyfix_nocareful",
    metrics = { asked = 0, forced = 0, stood = 0, capped = 0 },
}
ProjectALife.EarlyFight = Early

function Early.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(Early.row) == true
end

function Early.day()
    if type(getGameTime) ~= "function" then return nil end
    local clock = getGameTime()
    if clock == nil or type(clock.getNightsSurvived) ~= "function" then return nil end
    return tonumber(clock:getNightsSurvived())
end

function Early.active()
    if not Early.on() then return false end
    local days = tonumber(Early.data.days) or 0
    if days <= 0 then return false end
    local day = Early.day()
    return day ~= nil and day < days
end

function Early.mode()
    Early.metrics.asked = Early.metrics.asked + 1
    if not Early.active() then return nil end
    Early.metrics.forced = Early.metrics.forced + 1
    return "fight"
end

function Early.healthy(shell)
    local sim = ProjectALife.ShellSimulation
    if sim == nil or shell == nil or type(sim.maximumFor) ~= "function" or type(sim.trueHealth) ~= "function" then return true end
    local maximum = tonumber(sim.maximumFor(shell)) or 0
    if maximum <= 0 then return true end
    return (tonumber(sim.trueHealth(shell)) or maximum) / maximum >= Early.data.healthFloor
end

function Early.stands(shell, threatKind, reason)
    if threatKind ~= "zombie" or Early.data.softRetreat[tostring(reason)] ~= true or not Early.active() then return false end
    if not Early.healthy(shell) then return false end
    Early.metrics.stood = Early.metrics.stood + 1
    return true
end

function Early.capSuppress(target, cooldown)
    if type(instanceof) ~= "function" or target == nil or not Early.active() or not instanceof(target, "IsoZombie") then return cooldown end
    local cap = tonumber(Early.data.suppressMs) or cooldown
    if cooldown <= cap then return cooldown end
    Early.metrics.capped = Early.metrics.capped + 1
    return cap
end

return Early
