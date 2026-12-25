-- Explore same-floor frontiers without assuming that unseen containers exist.
local STEP = 4
local MAX_DISTANCE = 20
local MEMORY = 64
local RETRY_MS = 30000
local DIRECTIONS = {{1,0},{0,1},{-1,0},{0,-1},{1,1},{-1,1},{-1,-1},{1,-1}}

return function(port)
    local route, origin, memory, needKey, exhaustedAt
    local exploration = {}

    local function remember(x, y, now)
        if #memory >= MEMORY then table.remove(memory, 1) end
        memory[#memory + 1] = {x=x, y=y, at=now}
    end

    local function covered(x, y, now)
        for _, point in ipairs(memory) do
            if now - point.at < RETRY_MS and math.abs(x-point.x) + math.abs(y-point.y) <= 2 then
                return true
            end
        end
        return false
    end

    function exploration.stop()
        local running = route ~= nil and route.action.status == "running"
        if running then port.cancelRoute(route.action) end
        route = nil
        return running
    end

    function exploration.reset()
        exploration.stop()
        origin, memory, needKey, exhaustedAt = nil, {}, nil, nil
    end

    function exploration.tick(now, body, world, need)
        if need == nil then exploration.reset(); return false end
        if needKey ~= need or origin == nil or origin.z ~= body.z then
            exploration.reset()
            needKey = need
            origin = {x=math.floor(body.x), y=math.floor(body.y), z=body.z}
            remember(origin.x, origin.y, now)
        end
        if route ~= nil then
            if route.action.status == "running" then return true end
            remember(route.x, route.y, now)
            route = nil
        end
        if world == nil or port.routeBusy() then return false end
        if exhaustedAt ~= nil then
            if now - exhaustedAt < RETRY_MS then return false end
            memory, exhaustedAt = {}, nil
            origin = {x=math.floor(body.x), y=math.floor(body.y), z=body.z}
            remember(origin.x, origin.y, now)
        end

        local x, y = math.floor(body.x), math.floor(body.y)
        local candidates = {}
        local function add(tx, ty, roomPriority)
            local distance = math.abs(tx-x) + math.abs(ty-y)
            if distance < 2 or math.abs(tx-origin.x) + math.abs(ty-origin.y) > MAX_DISTANCE
                or covered(tx, ty, now) then return end
            candidates[#candidates + 1] = {x=tx, y=ty, score=roomPriority + distance}
        end
        -- Room bounds are observed geometry. Prefer a different visible room.
        for _, room in ipairs(world.rooms or {}) do
            if room.z == body.z and not (x >= room.minX and x < room.maxX
                    and y >= room.minY and y < room.maxY) then
                local tx = math.max(room.minX, math.min(x, room.maxX - 1))
                local ty = math.max(room.minY, math.min(y, room.maxY - 1))
                if math.abs(tx-x) + math.abs(ty-y) <= STEP * 2 then add(tx, ty, -20) end
            end
        end
        -- Frontiers can reveal the next room through a doorway. The movement
        -- owner checks reachability and handles supported doors.
        for _, direction in ipairs(DIRECTIONS) do
            add(x + direction[1] * STEP, y + direction[2] * STEP, 0)
        end
        table.sort(candidates, function(a, b)
            if a.score ~= b.score then return a.score < b.score end
            if a.x ~= b.x then return a.x < b.x end
            return a.y < b.y
        end)
        for index = 1, math.min(4, #candidates) do
            local goal = candidates[index]
            local action = port.route({x=goal.x+0.5, y=goal.y+0.5, z=body.z})
            if action ~= nil then
                route = {action=action, x=goal.x, y=goal.y}
                return true
            end
            remember(goal.x, goal.y, now)
        end
        if #candidates == 0 then exhaustedAt = now end
        return false
    end
    return exploration
end
