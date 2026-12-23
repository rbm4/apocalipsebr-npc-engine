require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeOptions"

ProjectALife = ProjectALife or {}

if ProjectALife.Ladders ~= nil then return ProjectALife.Ladders end

local Ladders = {
    data = {
        radius = 10,
        maxLevels = 3,
        arriveTiles = 0.9,
        walkMs = 9000,
        repathMs = 1500,
        climbMs = 6000,
        fallbackMs = 2500,
        scanMs = 1500,
        scansPerSecond = 4,
        cooldownMs = 20000,
        maxTries = 3,
        banMs = 120000,
        followStuckMs = 6000,
        maxStates = 64,
        fallback = true,
    },
    states = {},
    count = 0,
    budget = { atMs = 0, used = 0 },
    m = { scans = 0, found = 0, none = 0, walks = 0, climbs = 0, engine = 0, fallbacks = 0, done = 0,
        failed = 0, banned = 0, cooldown = 0, inert = 0, budgetDenied = 0 },
    last = nil,
}
ProjectALife.Ladders = Ladders

Ladders.dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function Ladders.on()
    local experiments = ProjectALife.Experiments
    if experiments == nil or experiments.enabled("npc_ladders") ~= true then return false end
    local options = ProjectALife.Options
    if options ~= nil and type(options.flag) == "function" then return options.flag("NPC_Ladders") == true end
    return true
end

function Ladders.try(obj, name, arg)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, obj, arg)
    if ok then return result end
    return nil
end

function Ladders.can(obj, name)
    return obj ~= nil and type(obj[name]) == "function"
end

function Ladders.supported(shell)
    return Ladders.can(shell, "getClimbLadder") and Ladders.can(shell, "getClimbLadderDown")
        and Ladders.can(shell, "climb") and Ladders.can(shell, "climbDown")
end

function Ladders.level(z)
    return math.floor((tonumber(z) or 0) + 0.5)
end

function Ladders.squareAt(x, y, z)
    if type(getCell) ~= "function" then return nil end
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return nil end
    return cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
end

function Ladders.authority(shell)
    local fence = ProjectALife.Fence
    if fence ~= nil and type(fence.drivesBody) == "function" then return fence.drivesBody(shell) == true end
    return true
end

function Ladders.currentSquare(shell)
    local square = Ladders.try(shell, "getCurrentSquare")
    if square ~= nil then return square end
    return Ladders.squareAt(shell:getX(), shell:getY(), Ladders.level(shell:getZ()))
end

function Ladders.hasLadder(shell, square, dir)
    if dir > 0 then
        if Ladders.can(square, "getLadder") then return Ladders.try(square, "getLadder") ~= nil end
        return Ladders.try(shell, "getClimbLadder", square) ~= nil
    end
    if Ladders.can(square, "getLadderUnder") then return Ladders.try(square, "getLadderUnder") ~= nil end
    return Ladders.try(shell, "getClimbLadderDown", square) ~= nil
end

function Ladders.engineLadder(shell, dir)
    local square = Ladders.currentSquare(shell)
    if square == nil then return nil end
    if dir > 0 then return Ladders.try(shell, "getClimbLadder", square) end
    return Ladders.try(shell, "getClimbLadderDown", square)
end

function Ladders.scanAllowed(now)
    local budget = Ladders.budget
    if now < budget.atMs or now - budget.atMs >= 1000 then budget.atMs, budget.used = now, 0 end
    if budget.used >= Ladders.data.scansPerSecond then
        Ladders.m.budgetDenied = Ladders.m.budgetDenied + 1
        return false
    end
    budget.used = budget.used + 1
    return true
end

function Ladders.find(shell, dir, goal, bad, now)
    local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    local z = Ladders.level(sz)
    local radius = Ladders.data.radius
    local best, bestScore
    for x = math.floor(sx) - radius, math.floor(sx) + radius do
        for y = math.floor(sy) - radius, math.floor(sy) + radius do
            local key = x .. "," .. y
            if bad == nil or bad[key] == nil or now >= bad[key] then
                local square = Ladders.squareAt(x, y, z)
                if square ~= nil and Ladders.hasLadder(shell, square, dir) then
                    local cx, cy = x + 0.5, y + 0.5
                    local score = math.sqrt((cx - sx) ^ 2 + (cy - sy) ^ 2)
                    if goal ~= nil then score = score + 0.25 * math.sqrt((cx - goal.x) ^ 2 + (cy - goal.y) ^ 2) end
                    if bestScore == nil or score < bestScore then
                        best, bestScore = { x = cx, y = cy, z = z, key = key }, score
                    end
                end
            end
        end
    end
    return best
end

function Ladders.prune(now)
    if Ladders.count <= Ladders.data.maxStates then return end
    for shell, st in pairs(Ladders.states) do
        if st.phase == nil and (st.banUntil == nil or now >= st.banUntil) and (st.coolUntil == nil or now >= st.coolUntil) then
            Ladders.states[shell] = nil
            Ladders.count = Ladders.count - 1
        end
    end
end

function Ladders.stateFor(shell, key, now)
    local st = Ladders.states[shell]
    if st == nil then
        Ladders.prune(now)
        st = { key = key, tries = 0, bad = {} }
        Ladders.states[shell] = st
        Ladders.count = Ladders.count + 1
    elseif st.key ~= key and st.phase == nil then
        st.key, st.tries, st.bad, st.banUntil, st.coolUntil = key, 0, {}, nil, nil
    end
    return st
end

function Ladders.forget(shell)
    if Ladders.states[shell] ~= nil then
        Ladders.states[shell] = nil
        Ladders.count = Ladders.count - 1
    end
end

function Ladders.active(shell)
    local st = Ladders.states[shell]
    return st ~= nil and st.phase ~= nil
end

function Ladders.fail(shell, st, now, why, io)
    Ladders.m.failed = Ladders.m.failed + 1
    Ladders.last = why
    if st.ladder ~= nil then st.bad[st.ladder.key] = now + Ladders.data.banMs end
    st.phase, st.ladder, st.walkState = nil, nil, nil
    st.tries = st.tries + 1
    st.coolUntil = now + Ladders.data.cooldownMs
    if st.tries >= Ladders.data.maxTries then
        st.banUntil = now + Ladders.data.banMs
        st.tries = 0
        st.bad = {}
        Ladders.m.banned = Ladders.m.banned + 1
    end
    if io ~= nil and type(io.stop) == "function" then io.stop() end
    return "failed"
end

function Ladders.landing(shell, dir, levels, goal)
    local x, y = math.floor(shell:getX()), math.floor(shell:getY())
    local z = Ladders.level(shell:getZ())
    local reach = math.min(math.abs(levels), Ladders.data.maxLevels)
    for k = reach, 1, -1 do
        local ok = true
        for j = 1, k - 1 do
            local mid = Ladders.squareAt(x, y, z + dir * j)
            if mid == nil or not Ladders.hasLadder(shell, mid, dir) then ok = false end
        end
        if ok then
            local base = Ladders.squareAt(x, y, z + dir * k)
            if base ~= nil then
                local bestPoint, bestScore
                local options = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
                for _, o in ipairs(options) do
                    local square = o[1] == 0 and o[2] == 0 and base or Ladders.squareAt(x + o[1], y + o[2], z + dir * k)
                    local free = square ~= nil and Ladders.try(square, "isFree", false) == true
                    local floored = square ~= nil and (not Ladders.can(square, "TreatAsSolidFloor") or Ladders.try(square, "TreatAsSolidFloor") == true)
                    local open = free and floored
                    if open and (o[1] ~= 0 or o[2] ~= 0) then
                        open = Ladders.can(base, "isBlockedTo") and Ladders.try(base, "isBlockedTo", square) == false
                    end
                    if open then
                        local score = goal ~= nil and ((x + o[1] + 0.5 - goal.x) ^ 2 + (y + o[2] + 0.5 - goal.y) ^ 2) or 0
                        if bestScore == nil or score < bestScore then
                            bestPoint, bestScore = { x = x + o[1] + 0.5, y = y + o[2] + 0.5, z = z + dir * k, square = square }, score
                        end
                    end
                end
                if bestPoint ~= nil then return bestPoint end
            end
        end
    end
    return nil
end

function Ladders.place(shell, point)
    local box = ProjectALife.BlackBox
    if box ~= nil and box.enabled == true and type(box.noteWrite) == "function" then
        pcall(box.noteWrite, shell, "Ladders.place", point.x, point.y, point.z)
    end
    local ok = pcall(function()
        shell:setX(point.x)
        shell:setY(point.y)
        shell:setZ(point.z)
        if type(shell.setNextX) == "function" then shell:setNextX(point.x) shell:setNextY(point.y) end
        if type(shell.setLastX) == "function" then shell:setLastX(point.x) shell:setLastY(point.y) end
        if type(shell.setLastZ) == "function" then shell:setLastZ(point.z) end
        if point.square ~= nil and type(shell.setCurrent) == "function" then shell:setCurrent(point.square) end
    end)
    return ok
end

function Ladders.climbing(shell)
    return Ladders.try(shell, "isClimbingLadder") == true or Ladders.try(shell, "isClimbingDownLadder") == true
end

function Ladders.step(shell, goal, now, io)
    if not Ladders.on() then return nil end
    if shell == nil or goal == nil or not Ladders.supported(shell) then
        Ladders.m.inert = Ladders.m.inert + 1
        return nil
    end
    if not Ladders.authority(shell) then return nil end
    local data = Ladders.data
    local z = Ladders.level(shell:getZ())
    local gz = Ladders.level(goal.z)
    local levels = gz - z
    local st = Ladders.states[shell]
    if st ~= nil and st.phase ~= nil and levels == 0 and st.phase == "climb" then
        Ladders.m.done = Ladders.m.done + 1
        if st.engineSeen then Ladders.m.engine = Ladders.m.engine + 1 end
        st.phase, st.ladder, st.tries = nil, nil, 0
        return "done"
    end
    if levels == 0 or math.abs(levels) > data.maxLevels then
        if st ~= nil and st.phase ~= nil then Ladders.fail(shell, st, now, "goal_level", io) end
        return nil
    end
    local dir = levels > 0 and 1 or -1
    st = Ladders.stateFor(shell, gz .. ":" .. dir, now)
    if st.banUntil ~= nil and now < st.banUntil then
        Ladders.m.cooldown = Ladders.m.cooldown + 1
        return "cooldown"
    end
    if st.phase == nil then
        if st.coolUntil ~= nil and now < st.coolUntil then
            Ladders.m.cooldown = Ladders.m.cooldown + 1
            return "cooldown"
        end
        if st.nextScan ~= nil and now < st.nextScan then return nil end
        if not Ladders.scanAllowed(now) then return nil end
        st.nextScan = now + data.scanMs
        Ladders.m.scans = Ladders.m.scans + 1
        local ladder = Ladders.find(shell, dir, goal, st.bad, now)
        if ladder == nil then
            Ladders.m.none = Ladders.m.none + 1
            Ladders.last = "no_ladder"
            return nil
        end
        Ladders.m.found = Ladders.m.found + 1
        st.phase, st.ladder, st.dir, st.z0 = "walk", ladder, dir, z
        st.startMs, st.nextWalk = now, 0
        st.goal = { x = goal.x, y = goal.y, z = goal.z }
        Ladders.last = "ladder_found"
    end

    if st.phase == "walk" then
        if z ~= st.z0 then return Ladders.fail(shell, st, now, "floor_changed", io) end
        if now - st.startMs > data.walkMs then return Ladders.fail(shell, st, now, "walk_timeout", io) end
        local ladder = st.ladder
        local d = math.sqrt((shell:getX() - ladder.x) ^ 2 + (shell:getY() - ladder.y) ^ 2)
        if d > data.arriveTiles then
            if now >= st.nextWalk and io ~= nil and type(io.walk) == "function" then
                st.nextWalk = now + data.repathMs
                Ladders.m.walks = Ladders.m.walks + 1
                st.walkState = io.walk({ x = ladder.x, y = ladder.y, z = ladder.z })
            end
            return "walk", st.walkState
        end
        if Ladders.engineLadder(shell, dir) == nil then return Ladders.fail(shell, st, now, "no_engine_ladder", io) end
        if io ~= nil and type(io.stop) == "function" then io.stop() end
        st.phase, st.climbMs, st.engineSeen = "climb", now, false
        Ladders.m.climbs = Ladders.m.climbs + 1
        local name = dir > 0 and "climb" or "climbDown"
        local ok = pcall(shell[name], shell)
        if not ok then return Ladders.fail(shell, st, now, "climb_call", io) end
        return "climb"
    end

    if st.phase == "climb" then
        if z ~= st.z0 and not Ladders.climbing(shell) then
            Ladders.m.done = Ladders.m.done + 1
            if st.engineSeen then Ladders.m.engine = Ladders.m.engine + 1 end
            st.phase, st.ladder, st.tries = nil, nil, 0
            return "done"
        end
        if Ladders.climbing(shell) then st.engineSeen = true end
        local waited = now - st.climbMs
        if waited > data.climbMs then return Ladders.fail(shell, st, now, "climb_timeout", io) end
        if waited >= data.fallbackMs and not st.engineSeen and z == st.z0 then
            if not data.fallback then return Ladders.fail(shell, st, now, "engine_no_climb", io) end
            local point = Ladders.landing(shell, dir, levels, goal)
            if point == nil or not Ladders.place(shell, point) then return Ladders.fail(shell, st, now, "no_landing", io) end
            Ladders.m.fallbacks = Ladders.m.fallbacks + 1
            Ladders.m.done = Ladders.m.done + 1
            st.phase, st.ladder, st.tries = nil, nil, 0
            Ladders.last = "fallback_step"
            return "done"
        end
        return "climb"
    end
    return nil
end

function Ladders.qaLine()
    local m = Ladders.m
    return "Ladders: on=" .. tostring(Ladders.on()) .. " scans=" .. m.scans .. " found=" .. m.found .. " none=" .. m.none
        .. " walks=" .. m.walks .. " climbs=" .. m.climbs .. " engine=" .. m.engine .. " fallbacks=" .. m.fallbacks
        .. " done=" .. m.done .. " failed=" .. m.failed .. " banned=" .. m.banned .. " cooldown=" .. m.cooldown
        .. " inert=" .. m.inert .. " budgetDenied=" .. m.budgetDenied .. " last=" .. tostring(Ladders.last)
end

return Ladders
