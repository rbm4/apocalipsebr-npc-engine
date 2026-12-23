ProjectALife = ProjectALife or {}

local C = {}
ProjectALife.CarSpawnCondition = C

-- opts (arrival cars): fuel = tank fraction to keep, engineNative = engine condition to keep.
-- No opts: engine, battery and tank are repaired and the tank is filled.
function C.prepare(car, opts)
    if car == nil then return false, "Spawned car is missing." end
    local keep = type(opts) == "table" and opts or nil
    local keepEngine = keep ~= nil and tonumber(keep.engineNative) ~= nil
    local parts = {}
    for _, id in ipairs({ "Engine", "Battery", "GasTank" }) do
        local part = car:getPartById(id)
        if part == nil then return false, "Spawned car has no " .. id .. "." end
        parts[#parts + 1] = part
    end
    for index, part in ipairs(parts) do
        if not (keepEngine and index == 1) then part:repair() end
    end
    for index, part in ipairs(parts) do
        if keepEngine and index == 1 then
            if part:getCondition() <= 0 then return false, "Spawned car engine is dead." end
        elseif part:getCondition() < 100 then
            return false, "Spawned car could not repair " .. part:getId() .. "."
        end
    end
    local tank = parts[3]
    if tank:getContainerCapacity() <= 0 then return false, "Spawned car has no usable fuel tank." end
    local fuel = keep ~= nil and tonumber(keep.fuel) or nil
    if fuel ~= nil then
        tank:setContainerContentAmount(tank:getContainerCapacity() * math.max(0, math.min(1, fuel)))
    else
        tank:setContainerContentAmount(tank:getContainerCapacity())
    end
    car:transmitPartModData(tank)
    if keepEngine then
        local guard = ProjectALife.CarHullGuard
        if guard ~= nil and type(guard.remember) == "function" then pcall(guard.remember, car, tonumber(keep.engineNative)) end
    end
    local quality = keepEngine and 1 or 100
    if car:getEngineQuality() < quality or not car:isEngineWorking() or car:getBatteryCharge() < 0.99 then
        return false, "Spawned car failed its engine or battery check."
    end
    return true
end

return C
