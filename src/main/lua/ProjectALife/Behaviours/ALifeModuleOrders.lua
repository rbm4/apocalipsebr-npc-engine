require "ProjectALife/Behaviours/ALifeModuleRegistry"

local Registry = ProjectALife.ModuleRegistry

Registry.register({
    id = "orders",
    label = "Follow orders",
    summary = "Obeys hold/move orders issued by an admin or the director.",
    kind = "orders",
    evaluate = function(actor, shell, context)
        local order = context.orders and context.orders[actor.uid] or nil
        local explicit = order ~= nil and order.generation == actor.generation and order.source ~= "leader"
            and (order.untilMs == nil or context.now < order.untilMs)
        local stance = actor.memory and actor.memory.stance
        local stances = ProjectALife.ModuleStances
        if not explicit and stances ~= nil and type(stances.visitHold) == "function" then
            local held = stances.visitHold(actor, shell, context)
            if held ~= nil then return held end
        end
        if not explicit and stance == "visit" then
            local visitStance = Registry.get("stance")
            local held = visitStance ~= nil and visitStance.evaluate(actor, shell, context) or nil
            if held ~= nil then return held end
        end
        if order == nil or order.generation ~= actor.generation then return nil end
        if order.source == "leader" and (stance == "blockade" or stance == "garrison" or stance == "holdout" or stance == "occupy_high" or stance == "shelter") then

            context.orders[actor.uid] = nil
            return nil
        end

        if order.untilMs ~= nil and context.now >= order.untilMs then
            context.orders[actor.uid] = nil
            return nil
        end
        if order.kind == "hold" then
            if order.source == "leader" and type(order.anchor) == "table"
                    and type(order.anchor.x) == "number" and type(order.anchor.y) == "number"
                    and type(order.anchor.z) == "number"
                    and type(shell.getX) == "function" and type(shell.getY) == "function"
                    and type(shell.getZ) == "function" then
                local dx, dy = shell:getX() - order.anchor.x, shell:getY() - order.anchor.y
                if dx * dx + dy * dy > 1 or math.floor(shell:getZ()) ~= math.floor(order.anchor.z) then
                    local state = context.startMovement(actor, shell, order.anchor, "hold")
                    if state ~= nil then return state end
                end
            end
            local life = ProjectALife.ModuleIdleLife
            if life ~= nil and type(life.postBeat) == "function" then
                local rest = life.postBeat(actor, shell, context)
                if rest ~= nil then return rest end
            end
            context.setActivity(actor, "idle", "hold_position")
            return { kind = "idle", intent = "hold_position",
                cooldownUntilMs = context.now + 1000 }
        end
        local target = context.orderedTarget(order, shell)
        if target == nil then return nil end

        if target.close == true then
            context.setActivity(actor, "idle", "follow_close")
            return { kind = "idle", intent = "follow_close",
                cooldownUntilMs = context.now + 500 }
        end
        local options
        if order.kind == "follow" then
            local dx, dy = shell:getX() - target.x, shell:getY() - target.y
            options = { pace = dx * dx + dy * dy > 64 and "run" or "walk", followCatchup = true }
        end
        return context.startMovement(actor, shell, target, order.kind, options)
    end,
})

return true
