require "ProjectALife/Records/ALifeBehaviorProfiles"
require "ProjectALife/Behaviours/ALifeModuleOrders"

-- A single actor, using the fork's real order evaluator and registry.
-- The host provides positions and feasible route destinations; Lua selects the intent.
local Registry = ProjectALife.ModuleRegistry

return function(uid)
    local actor = { uid = uid, generation = 1, memory = { behaviorProfile = "patrol" } }
    return function(now, x, y, z, targetX, targetY, targetZ)
        local shell = {
            getX = function() return x end,
            getY = function() return y end,
            getZ = function() return z end,
        }
        local order = { generation = actor.generation, kind = "hold", source = "headless" }
        if targetX ~= nil then
            order.kind = "move"
            order.target = { x = targetX, y = targetY, z = targetZ }
        end
        local context = {
            now = now,
            orders = { [actor.uid] = order },
            orderedTarget = function(request) return request.target end,
            setActivity = function(_, activity, intent)
                actor.activity, actor.intent = activity, intent
            end,
            startMovement = function(_, _, target, intent)
                return { kind = "moving", intent = intent, target = target }
            end,
        }
        local decision = Registry.evaluate("decision", actor, shell, context)
        if Registry.lastError ~= nil then error(Registry.lastError) end
        return decision
    end
end
