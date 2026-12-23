require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Guard = {
    settings = {
        insideRadius = 1.8,
        shellReach = 3.5,
        resetMs = 20000,
        rungs = 2,
        giveUpMs = 40000,
        skipIgnoreMs = 90000,
        softLimit = 4,
        softWindowMs = 90000,
        goalRefuseMs = 120000,
        logEveryMs = 4000,
    },
    state = {},
    soft = {},
    logged = {},
    metrics = { blocked = 0, opened = 0, smashed = 0, cleared = 0, skipped = 0, goalsDropped = 0, insideSeen = 0 },
}
ProjectALife.WindowGuard = Guard

local DIRECTIONS = { "N", "S", "E", "W" }

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Guard.enabled()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("windowz_fix") == true
end

function Guard.ask(object, name)
    if object == nil then return nil end
    local query = object[name]
    if type(query) ~= "function" then return nil end
    local ok, value = pcall(query, object)
    if not ok then return nil end
    return value
end

function Guard.flag(object, name)
    return Guard.ask(object, name) == true
end

function Guard.foreignZombie(body, shell)
    if body == nil or body == shell then return false end
    if not instanceof(body, "IsoZombie") then return false end
    if Guard.flag(body, "isDead") then return false end
    if Guard.flag(body, "hasModData") then
        local data = Guard.ask(body, "getModData")
        if type(data) == "table" and data.ProjectALifeUID ~= nil then return false end
    end
    if type(body.GetVariable) == "function" then
        local ok, value = pcall(body.GetVariable, body, "ALifeActor")
        if ok and tostring(value) == "true" then return false end
    end
    if ProjectALife.ForeignAllies ~= nil and ProjectALife.ForeignAllies.is(body) then return false end
    return true
end

function Guard.zombieNear(shell, x, y, z, radius, farther)
    local cell = type(getCell) == "function" and getCell() or nil
    if cell == nil then return nil end
    local span = math.ceil(radius)
    local found
    for sx = math.floor(x) - span, math.floor(x) + span do
        for sy = math.floor(y) - span, math.floor(y) + span do
            local square = cell:getGridSquare(sx, sy, z)
            local moving = square ~= nil and Guard.ask(square, "getMovingObjects") or nil
            for index = 0, (moving ~= nil and moving:size() or 0) - 1 do
                local body = moving:get(index)
                if Guard.foreignZombie(body, shell) then
                    local dx, dy = body:getX() - x, body:getY() - y
                    if dx * dx + dy * dy <= radius * radius and (farther == nil or farther(body)) then
                        found = body
                        break
                    end
                end
            end
            if found ~= nil then return found end
        end
    end
    return nil
end

function Guard.sides(shell, window)
    local a, b = Guard.ask(window, "getSquare"), Guard.ask(window, "getOppositeSquare")
    if a == nil or b == nil then return nil end
    local sx, sy = shell:getX(), shell:getY()
    local da = (a:getX() + 0.5 - sx) ^ 2 + (a:getY() + 0.5 - sy) ^ 2
    local db = (b:getX() + 0.5 - sx) ^ 2 + (b:getY() + 0.5 - sy) ^ 2
    if da <= db then return a, b end
    return b, a
end

function Guard.zombieInside(shell, window)
    if shell == nil or window == nil then return nil end
    local near, far = Guard.sides(shell, window)
    if far == nil then return nil end
    local fx, fy = far:getX() + 0.5, far:getY() + 0.5
    local nx, ny = near:getX() + 0.5, near:getY() + 0.5
    local zombie = Guard.zombieNear(shell, fx, fy, far:getZ(), Guard.settings.insideRadius, function(body)
        local bx, by = body:getX(), body:getY()
        return (bx - fx) ^ 2 + (by - fy) ^ 2 < (bx - nx) ^ 2 + (by - ny) ^ 2
    end)
    if zombie ~= nil then
        local dx, dy = zombie:getX() - shell:getX(), zombie:getY() - shell:getY()
        if dx * dx + dy * dy > Guard.settings.shellReach * Guard.settings.shellReach then return nil end
    end
    return zombie
end

function Guard.protected(shell, window)
    local traversal, policy = ProjectALife.ObstacleTraversal, ProjectALife.DoorPolicy
    if traversal ~= nil and type(traversal.ownSiteObject) == "function"
            and traversal.ownSiteObject(shell, window) == true then
        return true
    end
    if traversal ~= nil and type(traversal.windowInvincible) == "function"
            and traversal.windowInvincible(window) then
        return true
    end
    if policy ~= nil and type(policy.inPlayerBase) == "function" then
        local square = Guard.ask(window, "getSquare")
        if square ~= nil then
            local ok, inBase = pcall(policy.inPlayerBase, square:getX(), square:getY())
            if ok and inBase then return true end
        end
    end
    return false
end

function Guard.clearsZombie(shell, window)
    if not Guard.enabled() or shell == nil or window == nil then return false end
    if not instanceof(window, "IsoWindow") then return false end
    if Guard.protected(shell, window) then return false end
    local zombie = Guard.zombieInside(shell, window)
    if zombie == nil then return false end
    Guard.metrics.insideSeen = Guard.metrics.insideSeen + 1
    return true
end

function Guard.windowBetween(shell, target)
    local square = Guard.ask(shell, "getCurrentSquare") or Guard.ask(shell, "getSquare")
    if square == nil or target == nil then return nil end
    local tx, ty = Guard.ask(target, "getX"), Guard.ask(target, "getY")
    if tx == nil or ty == nil or type(IsoDirections) ~= "table" then return nil end
    local best, bestSquare, bestNext, bestDistance
    for index = 1, #DIRECTIONS do
        local direction = IsoDirections[DIRECTIONS[index]]
        local nextSquare = direction ~= nil and square:getAdjacentSquare(direction) or nil
        if nextSquare ~= nil then
            local window
            local ok, found = pcall(square.getWindowTo, square, nextSquare)
            if ok then window = found end
            if window ~= nil then
                local d = (nextSquare:getX() + 0.5 - tx) ^ 2 + (nextSquare:getY() + 0.5 - ty) ^ 2
                if bestDistance == nil or d < bestDistance then
                    best, bestSquare, bestNext, bestDistance = window, square, nextSquare, d
                end
            end
        end
    end
    if best == nil or bestDistance > 9 then return nil end
    return best, bestSquare, bestNext
end

function Guard.log(shell, edge, action, count, elapsed, now)
    local last = Guard.logged[shell]
    if last ~= nil and last.action == action and now - last.atMs < Guard.settings.logEveryMs then return end
    Guard.logged[shell] = { action = action, atMs = now }
    local data = Guard.ask(shell, "getModData")
    local uid = type(data) == "table" and data.ProjectALifeUID or "?"
    print("[ALIFE-WINDOW] blocked_by_zombie uid=" .. tostring(uid) .. " edge=" .. tostring(edge)
        .. " count=" .. tostring(count) .. " elapsedMs=" .. tostring(elapsed) .. " action=" .. tostring(action))
end

function Guard.openWindow(shell, window)
    pcall(function() shell:faceThisObject(window) end)
    pcall(function() shell:openWindow(window) end)
    if not Guard.flag(window, "IsOpen") then pcall(function() window:ToggleWindow(shell) end) end
    return Guard.flag(window, "IsOpen")
end

function Guard.smash(shell, window)
    local line = ProjectALife.LineOfFire
    pcall(function() shell:faceThisObject(window) end)
    if line ~= nil and type(line.breakPane) == "function" then
        local ok, broken = pcall(line.breakPane, window)
        return ok and broken == true
    end
    return false
end

function Guard.clear(shell, window)
    if Guard.flag(window, "isSmashed") or Guard.flag(window, "IsOpen") then
        local traversal = ProjectALife.ObstacleTraversal
        if traversal ~= nil and type(traversal.knockOutGlass) == "function" then
            pcall(traversal.knockOutGlass, window, shell)
        end
        Guard.metrics.cleared = Guard.metrics.cleared + 1
        return "clear_glass"
    end
    if Guard.flag(window, "isBarricaded") then return nil end
    local locked = Guard.flag(window, "isLocked") or Guard.flag(window, "isPermaLocked")
    if not locked and Guard.openWindow(shell, window) then
        Guard.metrics.opened = Guard.metrics.opened + 1
        return "open_window"
    end
    if Guard.protected(shell, window) then return nil end
    if Guard.smash(shell, window) then
        Guard.metrics.smashed = Guard.metrics.smashed + 1
        return "smash_window"
    end
    return nil
end

function Guard.skip(shell, target, window, edgeKey, now)
    Guard.metrics.skipped = Guard.metrics.skipped + 1
    local data = Guard.ask(shell, "getModData")
    local uid = type(data) == "table" and data.ProjectALifeUID or nil
    local perception = ProjectALife.Perception
    if uid ~= nil and perception ~= nil and type(perception.ignore) == "function" then
        pcall(perception.ignore, uid, target, Guard.settings.skipIgnoreMs)
    end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and edgeKey ~= nil then
        if type(traversal.staticBan) == "function" then pcall(traversal.staticBan, edgeKey, shell, "window_zombie_skip", now) end
        if type(traversal.askReplan) == "function" then pcall(traversal.askReplan, shell, edgeKey, now) end
    end
    return "skip_house"
end

function Guard.onBlocked(actor, shell, target, reason, now)
    if not Guard.enabled() or shell == nil or target == nil then return nil end
    if not Guard.foreignZombie(target, shell) then return nil end
    local window, square, nextSquare = Guard.windowBetween(shell, target)
    if window == nil then return nil end
    now = tonumber(now) or nowMs()
    local traversal = ProjectALife.ObstacleTraversal
    local edgeKey = traversal ~= nil and type(traversal.edgeKey) == "function"
        and traversal.edgeKey(square, nextSquare) or tostring(window)
    local record = Guard.state[shell]
    if record == nil or record.key ~= edgeKey or now - record.lastMs > Guard.settings.resetMs then
        record = { key = edgeKey, firstMs = now, rung = 0 }
        Guard.state[shell] = record
    end
    record.lastMs = now
    Guard.metrics.blocked = Guard.metrics.blocked + 1
    local action
    if record.rung >= Guard.settings.rungs or now - record.firstMs >= Guard.settings.giveUpMs then
        action = Guard.skip(shell, target, window, edgeKey, now)
    else
        record.rung = record.rung + 1
        action = Guard.clear(shell, window)
        if action == nil then action = Guard.skip(shell, target, window, edgeKey, now) end
    end
    Guard.log(shell, edgeKey, action, record.rung, now - record.firstMs, now)
    return action
end

function Guard.noteSoft(actor, shell, goal, reason, now)
    if not Guard.enabled() or shell == nil or type(goal) ~= "table" then return false end
    if reason ~= "window_locked" and reason ~= "courteous_reroute" and reason ~= "window_barricaded_reroute" then
        return false
    end
    now = tonumber(now) or nowMs()
    local record = Guard.soft[shell]
    if record == nil or now - record.firstMs > Guard.settings.softWindowMs then
        record = { firstMs = now, count = 0 }
        Guard.soft[shell] = record
    end
    record.count = record.count + 1
    if record.count < Guard.settings.softLimit then return false end
    Guard.soft[shell] = nil
    local movement = ProjectALife.Movement
    if movement == nil or type(movement.refuseGoal) ~= "function" or type(actor) ~= "table" then return false end
    movement.refuseGoal(actor.uid, goal, now, Guard.settings.goalRefuseMs)
    Guard.metrics.goalsDropped = Guard.metrics.goalsDropped + 1
    print("[ALIFE-WINDOW] blocked_by_window uid=" .. tostring(actor.uid) .. " reason=" .. tostring(reason)
        .. " count=" .. tostring(record.count) .. " action=goal_dropped refuseMs=" .. tostring(Guard.settings.goalRefuseMs))
    return true
end

function Guard.forget(shell)
    Guard.state[shell], Guard.soft[shell], Guard.logged[shell] = nil, nil, nil
end

function Guard.summary()
    local m = Guard.metrics
    return "[ALIFE-QA] WindowGuard: blocked=" .. m.blocked .. " opened=" .. m.opened .. " smashed=" .. m.smashed
        .. " cleared=" .. m.cleared .. " skipped=" .. m.skipped .. " goalsDropped=" .. m.goalsDropped
        .. " insideSeen=" .. m.insideSeen
end

return Guard
