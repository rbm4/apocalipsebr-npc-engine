-- A bounded headless scavenger for supplies the companion can use. The server owns inventory mutations.
local RETRY_MS = 2500
local RESULT_TIMEOUT_MS = 12000
local OFFSETS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
local RoomExploration = require "HeadlessNPC/RoomExploration"

local function distance(x, y, container)
    return math.abs(math.floor(x) - container.x) + math.abs(math.floor(y) - container.y)
end

local function matchingItem(container, need)
    if not container.contentsComplete then return nil end
    for _, item in ipairs(container.items) do
        if item.use == need then
            return item.id
        end
    end
end

return function(port)
    local route, pending, refresh, rejected
    local exploration = RoomExploration(port)
    local planner = {}

    function planner.cancel()
        exploration.reset()
        if route ~= nil then port.cancelRoute(route.action) end
        route = nil
        if pending ~= nil then port.cancelRequest(pending.operation) end
    end

    function planner.tick(now, body, world, need)
        if pending ~= nil then
            local result = port.result()
            if result ~= nil and result.operation == pending.operation then
                refresh = world and world.sample
                if result.status ~= "applied" and result.status ~= "stale" then
                    rejected = {id=pending.id, revision=pending.revision, untilMs=now + RETRY_MS}
                end
                pending = nil
            elseif now < pending.deadline then
                if pending.need ~= need then planner.cancel() end
                return need ~= nil
            else
                rejected = {id=pending.id, revision=pending.revision, untilMs=now + RETRY_MS}
                pending = nil
            end
        end
        if need == nil then
            planner.cancel()
            return false
        end
        if need == "waiting" then exploration.stop(); return true end
        if route ~= nil and route.need ~= need then planner.cancel() end
        if world == nil then
            exploration.stop()
            return route ~= nil and route.action.status == "running"
        end
        if refresh ~= nil and world.sample == refresh then return true end
        refresh = nil

        local known, unopened, target
        for _, container in ipairs(world.containers) do
            local item = matchingItem(container, need)
            if container.z == body.z and (item ~= nil or not container.explored) then
                if route ~= nil and route.id == container.id
                    and route.x == container.x and route.y == container.y then target = container end
                if rejected == nil or now >= rejected.untilMs
                    or rejected.id ~= container.id or rejected.revision ~= container.revision then
                    if item ~= nil and (known == nil or distance(body.x, body.y, container)
                            < distance(body.x, body.y, known)) then
                        known = container
                    elseif not container.explored and (unopened == nil or distance(body.x, body.y, container)
                            < distance(body.x, body.y, unopened)) then
                        unopened = container
                    end
                end
            end
        end
        if route ~= nil then
            if target ~= nil and route.action.status == "running" then return true end
            if target == nil then
                port.cancelRoute(route.action)
            elseif route.action.status ~= "complete" or distance(body.x, body.y, target) > 1 then
                rejected = {id=target.id, revision=target.revision, untilMs=now + RETRY_MS}
                route = nil
                return false
            end
            route = nil
        end
        target = target or known or unopened
        if target == nil then return exploration.tick(now, body, world, need) end
        -- A visible supply or unopened container takes precedence over exploration.
        if exploration.stop() then return true end
        if distance(body.x, body.y, target) <= 1 then
            local item = matchingItem(target, need)
            local kind = item and "take" or "open"
            local intent = kind .. " " .. target.id .. " " .. target.revision
            if item ~= nil then intent = intent .. " " .. item end
            local operation = port.request(intent)
            if operation ~= nil then
                pending = {operation=operation, id=target.id, revision=target.revision, need=need,
                    deadline=now + RESULT_TIMEOUT_MS}
            end
            return true
        end
        if port.routeBusy() then return false end
        for _, offset in ipairs(OFFSETS) do
            local goal = {x=target.x + offset[1] + 0.5, y=target.y + offset[2] + 0.5, z=target.z}
            local action = port.route(goal)
            if action ~= nil then
                route = {id=target.id, x=target.x, y=target.y, need=need, action=action}
                return true
            end
        end
        rejected = {id=target.id, revision=target.revision, untilMs=now + RETRY_MS}
        return false
    end

    return planner
end
