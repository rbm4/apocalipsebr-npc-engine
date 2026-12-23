require "ProjectALife/Behaviours/ALifeVehicleRules"

ProjectALife = ProjectALife or {}

local KeepOut = { tiles = 3, band = 0.4, metrics = { holds = 0, legs = 0 } }
ProjectALife.VehicleKeepOut = KeepOut

function KeepOut.radius()
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.number) == "function" then return gate.number("Combat_VehicleKeepOutTiles", KeepOut.tiles, 0, 8) end
    return KeepOut.tiles
end

function KeepOut.sealed(target)
    local rules = ProjectALife.VehicleRules
    if target == nil or rules == nil or type(rules.meleeBlocked) ~= "function" then return false end
    local ok, blocked = pcall(rules.meleeBlocked, target)
    return ok and blocked == true
end

function KeepOut.decide(facts)
    local radius = tonumber(facts.radius) or 0
    if facts.sealed ~= true or radius <= 0 then return nil end
    local dx, dy = facts.sx - facts.tx, facts.sy - facts.ty
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance < 0.05 then dx, dy, distance = 1, 0, 1 end
    local point = { x = facts.tx + dx / distance * radius, y = facts.ty + dy / distance * radius, z = tonumber(facts.z) or 0 }
    if math.abs(distance - radius) <= KeepOut.band then point.hold = true end
    return point
end

function KeepOut.standoff(shell, target)
    local radius = KeepOut.radius()
    if radius <= 0 or shell == nil or target == nil or not KeepOut.sealed(target) then return nil end
    local ok, facts = pcall(function()
        return { sealed = true, radius = radius, sx = shell:getX(), sy = shell:getY(), z = shell:getZ(), tx = target:getX(), ty = target:getY() }
    end)
    if not ok then return nil end
    local point = KeepOut.decide(facts)
    if point == nil then return nil end
    if point.hold then KeepOut.metrics.holds = KeepOut.metrics.holds + 1 else KeepOut.metrics.legs = KeepOut.metrics.legs + 1 end
    return point
end

return KeepOut
