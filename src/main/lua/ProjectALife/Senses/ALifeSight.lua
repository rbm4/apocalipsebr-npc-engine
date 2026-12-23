require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Senses/ALifePerfCombat"
ProjectALife = ProjectALife or {}

local Sight = { metrics = { rays = 0, failed = 0 } }
ProjectALife.Sight = Sight

function Sight.outcomePair()
    local outcomes = LosUtil ~= nil and LosUtil.TestResults or nil
    if outcomes ~= nil then return outcomes.Blocked, outcomes.ClearThroughClosedDoor end
    return nil, nil
end

function Sight.classify(result)
    if result == nil then return nil end
    local blocked, door
    local ok, first, second = pcall(Sight.outcomePair)
    if ok then blocked, door = first, second end
    if blocked ~= nil and type(result) ~= "string" then
        if result == blocked then return "blocked" end
        if door ~= nil and result == door then return "door" end
        return "clear"
    end
    local name = tostring(result)
    if name == "Blocked" then return "blocked" end
    if name == "ClearThroughClosedDoor" then return "door" end
    return "clear"
end

Sight.curtainSteps = 40

function Sight.curtainOn(previous, current)
    if previous == nil or current == nil or previous == current then return false end
    local find = previous.getWindowTo
    if type(find) ~= "function" then return false end
    local window = find(previous, current)
    if window == nil then
        local thump = previous.getWindowThumpableTo
        if type(thump) == "function" then window = thump(previous, current) end
    end
    if window == nil then return false end
    local covers = window.HasCurtains
    if type(covers) ~= "function" then return false end
    local curtain = covers(window)
    if curtain == nil then return false end
    local isOpen = curtain.IsOpen
    if type(isOpen) ~= "function" then return false end
    return isOpen(curtain) ~= true
end

function Sight.walkSquare(cell, x, y, z)
    local state = Sight.walkState
    if state.has and state.x == x and state.y == y then return state.sq end
    local square = cell:getGridSquare(x, y, z)
    state.x, state.y, state.sq, state.has = x, y, square, true
    return square
end

function Sight.curtainEdge(cell, z, ax, ay, bx, by)
    local rowKey, slot = nil, nil
    if ax >= 0 and ay >= 0 and ax < 30000 and ay < 65536 and z >= -8 and z <= 7 then
        rowKey = ax * 65536 + ay
        slot = ((bx - ax + 1) * 3 + (by - ay + 1)) + 9 * (z + 8)
        local row = Sight.edgeRows[rowKey]
        if row ~= nil then
            local known = row[slot]
            if known ~= nil then return known end
        end
    end
    local answer = Sight.curtainOn(Sight.walkSquare(cell, ax, ay, z), Sight.walkSquare(cell, bx, by, z))
    if rowKey ~= nil and Sight.edgeCount < Sight.edgeLimit then
        local row = Sight.edgeRows[rowKey]
        if row == nil then
            row = {}
            Sight.edgeRows[rowKey] = row
        end
        row[slot] = answer == true
        Sight.edgeCount = Sight.edgeCount + 1
    end
    return answer
end

function Sight.curtainWalkEdges(fromX, fromY, fromZ, toX, toY, toZ)
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
    local z = math.floor(tonumber(fromZ) or 0)
    if z ~= math.floor(tonumber(toZ) or 0) then return false end
    local x0, y0 = math.floor(tonumber(fromX) or 0), math.floor(tonumber(fromY) or 0)
    local dx, dy = math.floor(tonumber(toX) or 0) - x0, math.floor(tonumber(toY) or 0) - y0
    local steps = math.max(math.abs(dx), math.abs(dy))
    if steps == 0 or steps > Sight.curtainSteps then return false end
    local state = Sight.walkState
    state.has, state.sq = false, nil
    local px, py = x0, y0
    local curtained = false
    for step = 1, steps do
        local x = x0 + math.floor(dx * step / steps + 0.5)
        local y = y0 + math.floor(dy * step / steps + 0.5)
        local fromX2, fromY2 = px, py
        if x ~= px and y ~= py then
            if Sight.curtainEdge(cell, z, px, py, x, py) then curtained = true break end
            fromX2, fromY2 = x, py
        end
        if Sight.curtainEdge(cell, z, fromX2, fromY2, x, y) then curtained = true break end
        px, py = x, y
    end
    state.has, state.sq = false, nil
    return curtained
end

function Sight.curtainWalk(fromX, fromY, fromZ, toX, toY, toZ)
    if Sight.edgesOn == true then return Sight.curtainWalkEdges(fromX, fromY, fromZ, toX, toY, toZ) end
    return Sight.curtainWalkPlain(fromX, fromY, fromZ, toX, toY, toZ)
end

function Sight.curtainWalkPlain(fromX, fromY, fromZ, toX, toY, toZ)
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
    local z = math.floor(tonumber(fromZ) or 0)
    if z ~= math.floor(tonumber(toZ) or 0) then return false end
    local x0, y0 = math.floor(tonumber(fromX) or 0), math.floor(tonumber(fromY) or 0)
    local dx, dy = math.floor(tonumber(toX) or 0) - x0, math.floor(tonumber(toY) or 0) - y0
    local steps = math.max(math.abs(dx), math.abs(dy))
    if steps == 0 or steps > Sight.curtainSteps then return false end
    local px, py, previous = x0, y0, cell:getGridSquare(x0, y0, z)
    for step = 1, steps do
        local x = x0 + math.floor(dx * step / steps + 0.5)
        local y = y0 + math.floor(dy * step / steps + 0.5)
        if x ~= px and y ~= py then
            local corner = cell:getGridSquare(x, py, z)
            if Sight.curtainOn(previous, corner) then return true end
            previous = corner
        end
        local current = cell:getGridSquare(x, y, z)
        if Sight.curtainOn(previous, current) then return true end
        previous, px, py = current, x, y
    end
    return false
end

Sight.perf = { memo = true, edges = true }
Sight.edgeRows, Sight.edgeCount = {}, 0
Sight.edgeLimit = 8192
Sight.walkState = { x = 0, y = 0, sq = nil, has = false }
Sight.curtainTtlMs = 500
Sight.curtainKeepMs = 2000
Sight.memoLimit = 4096
Sight.memoRows, Sight.memoAt, Sight.memoCount = {}, nil, 0

function Sight.refreshSwitches()
    local lab = ProjectALife.Experiments
    Sight.perf.memo = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf_sight_memo")
    Sight.perf.edges = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf3_sight_edges")
    Sight.perf.keep = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("decide_curtain_keep") == true
end

function Sight.memoTtl()
    if Sight.perf.keep == true then return Sight.curtainKeepMs end
    return Sight.curtainTtlMs
end

function Sight.memoTick()
    if type(getTimestampMs) ~= "function" then return false end
    local now = getTimestampMs()
    local at = Sight.memoAt
    if at == nil or now < at or now - at >= Sight.memoTtl() or Sight.memoCount >= Sight.memoLimit then
        Sight.memoRows, Sight.memoAt, Sight.memoCount = {}, now, 0
        Sight.edgeRows, Sight.edgeCount = {}, 0
        Sight.refreshSwitches()
    end
    return Sight.perf.memo == true
end

function Sight.memoKey(fromX, fromY, fromZ, toX, toY, toZ)
    local floor = math.floor
    local z = floor(tonumber(fromZ) or 0)
    if z ~= floor(tonumber(toZ) or 0) or z < -8 or z > 7 then return nil end
    local x0, y0 = floor(tonumber(fromX) or 0), floor(tonumber(fromY) or 0)
    if x0 < 0 or y0 < 0 or x0 >= 30000 or y0 >= 65536 then return nil end
    local reach = Sight.curtainSteps
    local dx, dy = floor(tonumber(toX) or 0) - x0, floor(tonumber(toY) or 0) - y0
    local steps = math.max(math.abs(dx), math.abs(dy))
    if steps == 0 or steps > reach then return nil end
    return x0 * 65536 + y0, ((dx + reach) * (2 * reach + 1) + dy + reach) * 16 + z + 8
end

function Sight.curtained(fromX, fromY, fromZ, toX, toY, toZ)
    if type(getCell) ~= "function" then return false end
    local rowKey, slot = nil, nil
    local memoOn = Sight.memoTick()
    Sight.edgesOn = memoOn and Sight.perf.edges == true
    if memoOn then
        rowKey, slot = Sight.memoKey(fromX, fromY, fromZ, toX, toY, toZ)
        if rowKey ~= nil then
            local row = Sight.memoRows[rowKey]
            if row ~= nil then
                local known = row[slot]
                if known ~= nil then return known end
            end
        end
    end
    local ok, hit = pcall(Sight.curtainWalk, fromX, fromY, fromZ, toX, toY, toZ)
    if ok and rowKey ~= nil then
        local row = Sight.memoRows[rowKey]
        if row == nil then
            row = {}
            Sight.memoRows[rowKey] = row
        end
        row[slot] = hit == true
        Sight.memoCount = Sight.memoCount + 1
    end
    return ok and hit == true
end

function Sight.lineAsk(fromX, fromY, fromZ, toX, toY, toZ)
    return LosUtil.lineClear(getCell(),
        math.floor(tonumber(fromX) or 0), math.floor(tonumber(fromY) or 0), math.floor(tonumber(fromZ) or 0),
        math.floor(tonumber(toX) or 0), math.floor(tonumber(toY) or 0), math.floor(tonumber(toZ) or 0), false)
end

function Sight.between(fromX, fromY, fromZ, toX, toY, toZ, curtains)
    if LosUtil == nil or type(getCell) ~= "function" then return nil end
    local fast = ProjectALife.PerfCombat
    if fast == nil then return Sight.betweenPlain(fromX, fromY, fromZ, toX, toY, toZ, curtains) end
    local known, row, slot = fast.sightGet(fromX, fromY, fromZ, toX, toY, toZ, curtains)
    if known ~= nil then return known end
    local answer = Sight.betweenPlain(fromX, fromY, fromZ, toX, toY, toZ, curtains)
    if answer ~= nil then fast.sightPut(row, slot, answer) end
    return answer
end

function Sight.betweenPlain(fromX, fromY, fromZ, toX, toY, toZ, curtains)
    local ok, result = pcall(Sight.lineAsk, fromX, fromY, fromZ, toX, toY, toZ)
    if not ok then
        Sight.metrics.failed = Sight.metrics.failed + 1
        return nil
    end
    Sight.metrics.rays = Sight.metrics.rays + 1
    local classification = Sight.classify(result)
    if curtains == true and classification == "clear" and Sight.curtained(fromX, fromY, fromZ, toX, toY, toZ) then
        Sight.metrics.curtained = (Sight.metrics.curtained or 0) + 1
        return "door"
    end
    return classification
end

function Sight.hides(answer)
    return answer == "blocked" or answer == "door"
end

return Sight
