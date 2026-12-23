require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Qa2 = {
    data = {
        farFloorTiles = 14,
        farFloorHoldMs = 4500,
        contactTiles = 1.5,
        contactKeepFraction = 0.5,
        biteLossFraction = 0.10,
        noBreakMs = 8000,
    },
    metrics = { floorShort = 0, floorFull = 0, coverAborted = 0, coverHurtGoes = 0, breakKept = 0 },
}
ProjectALife.CombatQa2 = Qa2

function Qa2.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function Qa2.floorTimedOut(elapsedMs, baseMs, distance)
    local base = tonumber(baseMs) or 0
    local held = base
    local data = Qa2.data
    if (tonumber(distance) or 0) >= data.farFloorTiles and base > data.farFloorHoldMs and Qa2.on("combatqa2_farfloor") then
        held = data.farFloorHoldMs
    end
    local elapsed = tonumber(elapsedMs) or 0
    if elapsed < held then return false end
    if held < base then
        Qa2.metrics.floorShort = Qa2.metrics.floorShort + 1
    else
        Qa2.metrics.floorFull = Qa2.metrics.floorFull + 1
    end
    return true
end

function Qa2.healthOf(shell)
    local simulation = ProjectALife.ShellSimulation
    if simulation == nil or type(simulation.maximumFor) ~= "function" or type(simulation.trueHealth) ~= "function" then
        return 100, 100
    end
    return tonumber(simulation.trueHealth(shell)) or 100, tonumber(simulation.maximumFor(shell)) or 100
end

function Qa2.coverBitten(shell, aim, target, weapon, distance, now)
    if not Qa2.on("combatqa2_contact") or type(aim) ~= "table" then return false end
    local combat = ProjectALife.Combat
    if combat == nil or combat.isRanged(weapon) or combat.peekKind(target) ~= "zombie" then return false end
    if aim.qa2Point ~= aim.coverPoint then
        aim.qa2Point, aim.qa2Hp = aim.coverPoint, Qa2.healthOf(shell)
        return false
    end
    local data = Qa2.data
    if (tonumber(distance) or 99) > data.contactTiles then return false end
    local health, maximum = Qa2.healthOf(shell)
    if maximum <= 0 then return false end
    if health <= maximum * data.contactKeepFraction then
        if aim.qa2Hurt ~= aim.coverPoint then
            aim.qa2Hurt = aim.coverPoint
            Qa2.metrics.coverHurtGoes = Qa2.metrics.coverHurtGoes + 1
        end
        return false
    end
    if (tonumber(aim.qa2Hp) or health) - health < maximum * data.biteLossFraction then return false end
    aim.qa2NoBreakUntilMs = (tonumber(now) or 0) + data.noBreakMs
    aim.qa2Point, aim.qa2Hp = nil, nil
    Qa2.metrics.coverAborted = Qa2.metrics.coverAborted + 1
    return true
end

function Qa2.breakKept(shell, target, now)
    if not Qa2.on("combatqa2_contact") then return false end
    local combat = ProjectALife.Combat
    local aim = combat ~= nil and type(combat.aimState) == "table" and combat.aimState[shell] or nil
    if type(aim) ~= "table" or (tonumber(now) or 0) >= (tonumber(aim.qa2NoBreakUntilMs) or 0) then return false end
    if combat.peekKind(target) ~= "zombie" then return false end
    local health, maximum = Qa2.healthOf(shell)
    if maximum <= 0 or health <= maximum * Qa2.data.contactKeepFraction then return false end
    Qa2.metrics.breakKept = Qa2.metrics.breakKept + 1
    return true
end

function Qa2.qaLine()
    local m = Qa2.metrics
    return "CombatQa2: farfloor=" .. tostring(Qa2.on("combatqa2_farfloor")) .. " contact=" .. tostring(Qa2.on("combatqa2_contact"))
        .. " floorShort=" .. m.floorShort .. " floorFull=" .. m.floorFull
        .. " coverAborted=" .. m.coverAborted .. " coverHurtGoes=" .. m.coverHurtGoes .. " breakKept=" .. m.breakKept
end

return Qa2
