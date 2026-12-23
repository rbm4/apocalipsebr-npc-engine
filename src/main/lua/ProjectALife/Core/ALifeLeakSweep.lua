require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.LeakSweep ~= nil then return ProjectALife.LeakSweep end

local Sweep = { rows = {}, metrics = { runs = 0, dropped = 0 } }
ProjectALife.LeakSweep = Sweep

function Sweep.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perfe_leak_sweep") == true
end

function Sweep.add(owner, field)
    if type(owner) ~= "table" or type(field) ~= "string" then return false end
    for index = 1, #Sweep.rows do
        local row = Sweep.rows[index]
        if row.owner == owner and row.field == field then return true end
    end
    Sweep.rows[#Sweep.rows + 1] = { owner = owner, field = field }
    return true
end

function Sweep.run(live)
    if type(live) ~= "table" or not Sweep.on() then return 0 end
    local dropped = 0
    for index = 1, #Sweep.rows do
        local row = Sweep.rows[index]
        local held = row.owner[row.field]
        if type(held) == "table" then
            for body in pairs(held) do
                if live[body] == nil then
                    held[body] = nil
                    dropped = dropped + 1
                end
            end
        end
    end
    Sweep.metrics.runs = Sweep.metrics.runs + 1
    Sweep.metrics.dropped = Sweep.metrics.dropped + dropped
    return dropped
end

return Sweep
