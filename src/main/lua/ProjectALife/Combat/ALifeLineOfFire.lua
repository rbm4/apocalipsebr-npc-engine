require "ProjectALife/Audio/ALifeSoundVolume"
require "ProjectALife/Senses/ALifePerfCombat"
ProjectALife = ProjectALife or {}

local LineOfFire = {
    settings = { maximumSquares = 64,

        maximumStoreys = 3 },

    impactSound = "BulletImpact",
}
ProjectALife.LineOfFire = LineOfFire

local function edgeHasWindow(square, nextSquare)

    return square:isWindowTo(nextSquare) == true
        or nextSquare:isWindowTo(square) == true
end

local function barricadeBlocksShot(window, square, nextSquare)
    if window == nil or window.isBarricaded == nil or window:isBarricaded() ~= true then return false end
    local same = window.getBarricadeOnSameSquare ~= nil and window:getBarricadeOnSameSquare() or nil
    local opposite = window.getBarricadeOnOppositeSquare ~= nil and window:getBarricadeOnOppositeSquare() or nil
    if same == nil and opposite == nil then
        if square == nil or nextSquare == nil then return true end
        return LineOfFire.engineRayOpaque(square, nextSquare) ~= false
    end
    return (same ~= nil and same:isBlockVision() == true)
        or (opposite ~= nil and opposite:isBlockVision() == true)
end

local function edgeWindowBlocksShot(square, nextSquare)
    local window = square.getWindowTo ~= nil and square:getWindowTo(nextSquare) or nil
    if window == nil and nextSquare.getWindowTo ~= nil then window = nextSquare:getWindowTo(square) end
    if window == nil and square.getWindowThumpableTo ~= nil then window = square:getWindowThumpableTo(nextSquare) end
    if window == nil and nextSquare.getWindowThumpableTo ~= nil then window = nextSquare:getWindowThumpableTo(square) end
    return barricadeBlocksShot(window, square, nextSquare)
end

function LineOfFire.hoppableEdge(square, nextSquare)
    if square:getHoppableTo(nextSquare) ~= nil
            or nextSquare:getHoppableTo(square) ~= nil then return true end
    local over = LineOfFire.shootsOver
    if type(square.getWallHoppableTo) == "function"
            and over(square:getWallHoppableTo(nextSquare)) then return true end
    if type(nextSquare.getWallHoppableTo) == "function"
            and over(nextSquare:getWallHoppableTo(square)) then return true end
    if type(square.getHoppableThumpableTo) == "function"
            and over(square:getHoppableThumpableTo(nextSquare)) then return true end
    if type(nextSquare.getHoppableThumpableTo) == "function"
            and over(nextSquare:getHoppableThumpableTo(square)) then return true end
    return false
end

function LineOfFire.shootsOver(object)
    if object == nil then return false end
    return type(object.isTallHoppable) ~= "function" or object:isTallHoppable() ~= true
end

function LineOfFire.transparentEdge(square, north)
    if IsoFlagType == nil or type(square.getObjects) ~= "function" then return nil end
    local objects = square:getObjects()
    if objects == nil then return nil end
    local blocks = north and IsoFlagType.collideN or IsoFlagType.collideW
    local seeOver = north and IsoFlagType.transparentN or IsoFlagType.transparentW
    if blocks == nil or seeOver == nil then return nil end
    local found
    for index = 0, objects:size() - 1 do
        local object = objects:get(index)
        local properties
        if object ~= nil and type(object.getProperties) == "function" then
            properties = object:getProperties()
        end
        if properties ~= nil and type(properties.has) == "function"
                and properties:has(blocks) == true then

            if properties:has(seeOver) ~= true then return false end
            found = true
        end
    end
    return found
end

function LineOfFire.seeOverEdge(square, nextSquare)
    if type(square.getX) ~= "function" or type(nextSquare.getX) ~= "function" then
        return false
    end
    local dx = nextSquare:getX() - square:getX()
    local dy = nextSquare:getY() - square:getY()
    local over = false
    if dx ~= 0 then
        local side = LineOfFire.transparentEdge(dx > 0 and nextSquare or square, false)
        if side == false then return false end
        over = over or side == true
    end
    if dy ~= 0 then
        local side = LineOfFire.transparentEdge(dy > 0 and nextSquare or square, true)
        if side == false then return false end
        over = over or side == true
    end
    return over
end

function LineOfFire.wallHopOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("npc_shot_wall_over_hoppable") == true
end

-- a solid piece on this square's north or west edge that is neither hoppable nor see-through
function LineOfFire.wallOnSide(square, north)
    if IsoFlagType == nil or type(square.getObjects) ~= "function" then return false end
    local objects = square:getObjects()
    if objects == nil then return false end
    local blocks = north and IsoFlagType.collideN or IsoFlagType.collideW
    local hop = north and IsoFlagType.HoppableN or IsoFlagType.HoppableW
    local seeOver = north and IsoFlagType.transparentN or IsoFlagType.transparentW
    if blocks == nil or hop == nil or seeOver == nil then return false end
    for index = 0, objects:size() - 1 do
        local object = objects:get(index)
        local properties
        if object ~= nil and type(object.getProperties) == "function" then
            properties = object:getProperties()
        end
        if properties ~= nil and type(properties.has) == "function"
                and properties:has(blocks) == true
                and properties:has(hop) ~= true and properties:has(seeOver) ~= true then
            return true
        end
    end
    return false
end

function LineOfFire.wallOnEdge(square, nextSquare)
    if type(square.getX) ~= "function" or type(nextSquare.getX) ~= "function" then return false end
    local dx = nextSquare:getX() - square:getX()
    local dy = nextSquare:getY() - square:getY()
    if dx ~= 0 and LineOfFire.wallOnSide(dx > 0 and nextSquare or square, false) then return true end
    if dy ~= 0 and LineOfFire.wallOnSide(dy > 0 and nextSquare or square, true) then return true end
    return false
end

function LineOfFire.wallBehindHoppable(square, nextSquare)
    return LineOfFire.wallHopOn() and LineOfFire.wallOnEdge(square, nextSquare)
end

function LineOfFire.rayBlocked(result)
    local results = LosUtil ~= nil and LosUtil.TestResults or nil
    if results ~= nil and results.Blocked ~= nil
            and (result == results.Blocked or result == results.ClearThroughClosedDoor) then return true end
    local name = tostring(result)
    return name == "Blocked" or name == "ClearThroughClosedDoor"
end

function LineOfFire.engineEdgeResult(cell, fromX, fromY, fromZ, toX, toY, toZ)
    if cell == nil or LosUtil == nil or type(LosUtil.lineClear) ~= "function" then return nil end
    local ok, result = pcall(LosUtil.lineClear, cell, fromX, fromY, fromZ, toX, toY, toZ, false)
    if not ok then return nil end
    return result
end

function LineOfFire.engineRayOpaque(square, nextSquare)
    if LosUtil == nil or type(LosUtil.lineClear) ~= "function"
            or type(getCell) ~= "function" then return nil end
    if type(square.getX) ~= "function" or type(nextSquare.getX) ~= "function" then
        return nil
    end
    local result = LineOfFire.engineEdgeResult(getCell(),
        square:getX(), square:getY(), square:getZ(),
        nextSquare:getX(), nextSquare:getY(), nextSquare:getZ())
    if result == nil then return nil end
    return LineOfFire.rayBlocked(result)
end

local function edgeBlocksShot(square, nextSquare, forSight)
    if square == nil or nextSquare == nil then return true end
    if edgeHasWindow(square, nextSquare) then

        if forSight then
            return LineOfFire.engineRayOpaque(square, nextSquare) ~= false
        end
        return edgeWindowBlocksShot(square, nextSquare)
    end

    if LineOfFire.hoppableEdge(square, nextSquare)
            and not LineOfFire.wallBehindHoppable(square, nextSquare) then
        LineOfFire.sawHop = true
        local act = ProjectALife.CoverAct
        return forSight ~= true and act ~= nil and act.stops(LineOfFire.shot) == true
    end
    local solid = square:isSomethingTo(nextSquare) == true
        or nextSquare:isSomethingTo(square) == true
        or square:isBlockedTo(nextSquare) == true
    if not solid then return false end

    if LineOfFire.seeOverEdge(square, nextSquare) then return false end

    return LineOfFire.engineRayOpaque(square, nextSquare) ~= false
end

function LineOfFire.storeyRule(z, targetZ, shooterOutside, targetOutside, maximumStoreys)
    if z == targetZ then return true end
    if shooterOutside ~= true or targetOutside ~= true then return false end
    return math.abs((tonumber(z) or 0) - (tonumber(targetZ) or 0)) <= (tonumber(maximumStoreys) or 3)
end

function LineOfFire.ownWindow(square, north)
    if square == nil or type(square.getObjects) ~= "function" then return nil end
    local objects = square:getObjects()
    if objects == nil then return nil end
    for index = 0, objects:size() - 1 do
        local object = objects:get(index)
        if (instanceof(object, "IsoWindow") or instanceof(object, "IsoWindowFrame"))
                and type(object.getNorth) == "function" and (object:getNorth() == true) == north then
            return object
        end
    end
    return nil
end

function LineOfFire.windowEdge(cell, x, y, z, nextX, nextY)
    if (x ~= nextX) == (y ~= nextY) then return nil end
    local square = cell:getGridSquare(x, y, z)
    if square == nil then return nil end
    local nextSquare = cell:getGridSquare(nextX, nextY, z)
    if nextSquare ~= nil then
        local window = square.getWindowTo ~= nil and square:getWindowTo(nextSquare) or nil
        if window == nil and nextSquare.getWindowTo ~= nil then window = nextSquare:getWindowTo(square) end
        if window == nil and square.getWindowFrameTo ~= nil then window = square:getWindowFrameTo(nextSquare) end
        if window == nil and nextSquare.getWindowFrameTo ~= nil then window = nextSquare:getWindowFrameTo(square) end
        return window
    end
    if nextX > x or nextY > y then return nil end
    return LineOfFire.ownWindow(square, nextY < y)
end

function LineOfFire.firstStep(fromX, fromY, toX, toY)
    local nextX, nextY
    LineOfFire.cells(fromX, fromY, toX, toY, 1, function(_, _, stepX, stepY)
        nextX, nextY = stepX, stepY
        return true
    end)
    return nextX, nextY
end

function LineOfFire.windowOut(cell, x, y, z, targetX, targetY, targetZ)
    if z <= targetZ then return nil end
    local nextX, nextY = LineOfFire.firstStep(x, y, targetX, targetY)
    if nextX == nil then return nil end
    local window = LineOfFire.windowEdge(cell, x, y, z, nextX, nextY)
    if window == nil then return nil end
    if barricadeBlocksShot(window, cell:getGridSquare(x, y, z), cell:getGridSquare(nextX, nextY, z)) then return nil end
    return window
end

function LineOfFire.storeyGate(cell, x, y, z, targetX, targetY, targetZ)
    if z == targetZ then return true, nil end
    local shooterOpen = LineOfFire.openAir(cell, x, y, z)
    local window
    if not shooterOpen then window = LineOfFire.windowOut(cell, x, y, z, targetX, targetY, targetZ) end
    local open = LineOfFire.storeyRule(z, targetZ, shooterOpen or window ~= nil,
        LineOfFire.openAir(cell, targetX, targetY, targetZ), LineOfFire.settings.maximumStoreys)
    return open, window
end

function LineOfFire.openAir(cell, x, y, z)
    local outside = false
    pcall(function()
        local square = cell:getGridSquare(x, y, z)
        if square ~= nil and square:isOutside() == true then outside = true end
    end)
    return outside
end

function LineOfFire.storeyAt(step, steps, fromZ, toZ)
    fromZ, toZ = math.floor(tonumber(fromZ) or 0), math.floor(tonumber(toZ) or 0)
    steps = tonumber(steps) or 0
    if fromZ == toZ or steps <= 0 then return toZ end
    local fraction = math.max(0, math.min(1, (tonumber(step) or 0) / steps))
    return math.floor(fromZ + (toZ - fromZ) * fraction + 0.5)
end

function LineOfFire.tileRayClear(a, b)
    if a == nil or b == nil or LosUtil == nil or type(getCell) ~= "function" then return nil end
    local ok, result = pcall(LineOfFire.characterRay, a, b)
    if not ok or result == nil then return nil end
    return not LineOfFire.rayBlocked(result)
end

function LineOfFire.characterRay(a, b)
    return LosUtil.lineClear(getCell(),
        math.floor(a:getX()), math.floor(a:getY()), math.floor(a:getZ()),
        math.floor(b:getX()), math.floor(b:getY()), math.floor(b:getZ()), false)
end

function LineOfFire.stepCount(spanX, spanY)
    spanX = math.abs(math.floor(tonumber(spanX) or 0))
    spanY = math.abs(math.floor(tonumber(spanY) or 0))
    if spanX == 0 or spanY == 0 then return spanX + spanY end
    local a, b = spanX, spanY
    while b ~= 0 do a, b = b, a % b end
    local corners = 0
    if math.floor(spanX / a) % 2 == 1 and math.floor(spanY / a) % 2 == 1 then corners = a end
    return spanX + spanY - corners
end

function LineOfFire.cells(fromX, fromY, toX, toY, limit, visit)
    local x, y = math.floor(fromX), math.floor(fromY)
    local endX, endY = math.floor(toX), math.floor(toY)
    local spanX, spanY = math.abs(endX - x), math.abs(endY - y)
    local stepX = endX >= x and 1 or -1
    local stepY = endY >= y and 1 or -1
    local total = LineOfFire.stepCount(spanX, spanY)
    local reach = math.floor(tonumber(limit) or LineOfFire.settings.maximumSquares)
    local longX = spanX >= spanY
    local crossedX, crossedY = 0, 0
    for index = 1, total do
        if (longX and crossedX or crossedY) >= reach then return "exhausted" end

        local lineX = (2 * crossedX + 1) * spanY
        local lineY = (2 * crossedY + 1) * spanX
        local moveX = crossedX < spanX and (crossedY >= spanY or lineX <= lineY)
        local moveY = crossedY < spanY and (crossedX >= spanX or lineY <= lineX)
        local nextX, nextY = x, y
        if moveX then nextX = x + stepX; crossedX = crossedX + 1 end
        if moveY then nextY = y + stepY; crossedY = crossedY + 1 end
        local stop = visit(x, y, nextX, nextY, index, total)
        if stop ~= nil then return "stopped", stop end
        x, y = nextX, nextY
    end
    if x == endX and y == endY then return "arrived" end
    return "exhausted"
end

function LineOfFire.airBoundaryClear(cell, fromX, fromY, toX, toY, storey)
    if storey <= 0 or type(cell.getGridSquare) ~= "function"
            or type(cell.getChunkForGridSquare) ~= "function"
            or LosUtil == nil or type(LosUtil.lineClear) ~= "function"
            or IsoFlagType == nil or IsoFlagType.collideW == nil or IsoFlagType.collideN == nil
            or IsoFlagType.transparentW == nil or IsoFlagType.transparentN == nil then return false end
    local fromGround = cell:getGridSquare(fromX, fromY, 0)
    local toGround = cell:getGridSquare(toX, toY, 0)
    if fromGround == nil or toGround == nil
            or type(fromGround.isOutside) ~= "function" or type(toGround.isOutside) ~= "function"
            or type(fromGround.getChunk) ~= "function" or type(toGround.getChunk) ~= "function"
            or fromGround:isOutside() ~= true or toGround:isOutside() ~= true then return false end
    local fromChunk = cell:getChunkForGridSquare(fromX, fromY, storey)
    local toChunk = cell:getChunkForGridSquare(toX, toY, storey)
    if fromChunk == nil or toChunk == nil or fromGround:getChunk() ~= fromChunk
            or toGround:getChunk() ~= toChunk then return false end
    if fromX ~= toX then
        local west = cell:getGridSquare(fromX > toX and fromX or toX,
            fromX > toX and fromY or toY, storey)
        if west ~= nil and LineOfFire.transparentEdge(west, false) == false then return false end
    end
    if fromY ~= toY then
        local north = cell:getGridSquare(fromY > toY and fromX or toX,
            fromY > toY and fromY or toY, storey)
        if north ~= nil and LineOfFire.transparentEdge(north, true) == false then return false end
    end
    local result = LineOfFire.engineEdgeResult(cell, fromX, fromY, storey,
        toX, toY, storey)
    if result == nil then return false end
    return not LineOfFire.rayBlocked(result)
end

function LineOfFire.meleeEdgeClosed(square, nextSquare)
    if square == nil or nextSquare == nil
            or type(square.isBlockedTo) ~= "function" or type(nextSquare.isBlockedTo) ~= "function"
            or type(square.isHoppableTo) ~= "function" or type(nextSquare.isHoppableTo) ~= "function" then return true end
    return square:isBlockedTo(nextSquare) ~= false or nextSquare:isBlockedTo(square) ~= false
        or square:isHoppableTo(nextSquare) ~= false or nextSquare:isHoppableTo(square) ~= false
end

function LineOfFire.boundaryClosed(cell, fromX, fromY, toX, toY, storey, forSight, through)
    local square = cell:getGridSquare(fromX, fromY, storey)
    local nextSquare = cell:getGridSquare(toX, toY, storey)
    if forSight == "melee" then
        if fromX ~= toX and fromY ~= toY then
            local sideX = cell:getGridSquare(toX, fromY, storey)
            local sideY = cell:getGridSquare(fromX, toY, storey)
            return LineOfFire.meleeEdgeClosed(square, sideX)
                or LineOfFire.meleeEdgeClosed(sideX, nextSquare)
                or LineOfFire.meleeEdgeClosed(square, sideY)
                or LineOfFire.meleeEdgeClosed(sideY, nextSquare)
        end
        return LineOfFire.meleeEdgeClosed(square, nextSquare)
    end
    if fromX ~= toX and fromY ~= toY then
        return LineOfFire.boundaryClosed(cell, fromX, fromY, toX, fromY, storey, forSight)
            or LineOfFire.boundaryClosed(cell, toX, fromY, toX, toY, storey, forSight)
            or LineOfFire.boundaryClosed(cell, fromX, fromY, fromX, toY, storey, forSight)
            or LineOfFire.boundaryClosed(cell, fromX, toY, toX, toY, storey, forSight)
    end
    if square == nil or nextSquare == nil then
        if forSight then return true end
        if through ~= nil and square ~= nil and LineOfFire.openAir(cell, toX, toY, 0) then return false end
        return not LineOfFire.airBoundaryClear(cell, fromX, fromY, toX, toY, storey)
    end
    return edgeBlocksShot(square, nextSquare, forSight)
end

function LineOfFire.originOf(shell, forSight)
    local lean = ProjectALife.CombatLean
    if lean ~= nil then
        local x, y = lean.origin(shell, forSight)
        if x ~= nil and LineOfFire.leanReach(shell, x, y) then return x, y end
    end
    return shell:getX(), shell:getY()
end

LineOfFire.metrics = LineOfFire.metrics or {}

function LineOfFire.count(key)
    LineOfFire.metrics[key] = (LineOfFire.metrics[key] or 0) + 1
end

function LineOfFire.strictOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("npc_shot_strict_los") == true
end

function LineOfFire.leanReach(shell, x, y)
    if not LineOfFire.strictOn() then return true end
    local bx, by = math.floor(shell:getX()), math.floor(shell:getY())
    local dx, dy = math.floor(x) - bx, math.floor(y) - by
    if dx == 0 and dy == 0 then return true end
    local open = false
    local lean = ProjectALife.CombatLean
    if math.abs(dx) <= 1 and math.abs(dy) <= 1 and type(getCell) == "function"
            and lean ~= nil and type(lean.pathOpen) == "function" then
        local cell = getCell()
        if cell ~= nil then
            local ok, answer = pcall(lean.pathOpen, cell, bx, by, dx, dy, math.floor(shell:getZ()))
            open = ok and answer == true
        end
    end
    if not open then LineOfFire.count("leanOriginReset") end
    return open
end

function LineOfFire.strictClear(shell, target)
    if not LineOfFire.strictOn() then return true end
    if type(getCell) ~= "function" or type(target.getX) ~= "function" then return true end
    local cell = getCell()
    if cell == nil then return true end
    local ox, oy = LineOfFire.originOf(shell, nil)
    local result = LineOfFire.engineEdgeResult(cell, math.floor(ox), math.floor(oy), math.floor(shell:getZ()),
        math.floor(target:getX()), math.floor(target:getY()), math.floor(target:getZ()))
    if result == nil then
        LineOfFire.count("strictUnavailable")
        return true
    end
    if not LineOfFire.rayBlocked(result) then return true end
    LineOfFire.count("strictRefused")
    return false
end

function LineOfFire.animalPasses(body)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("animal_not_player") ~= true then return false end
    return instanceof(body, "IsoAnimal") == true
end

function LineOfFire.hasClearBoundary(shell, target, forSight)
    if shell == nil or target == nil then return false end
    local fast = ProjectALife.PerfCombat
    if fast ~= nil and (forSight == true or forSight == "melee") then
        local known = fast.boundary(shell, target, forSight, LineOfFire.plainBoundary)
        if known ~= nil then return known end
    end
    return LineOfFire.plainBoundary(shell, target, forSight)
end

function LineOfFire.plainBoundary(shell, target, forSight)
    LineOfFire.sawHop = nil
    local ok, clear = pcall(LineOfFire.boundaryWalk, shell, target, forSight)
    LineOfFire.shot = nil
    LineOfFire.lastRefusal = nil
    if ok and clear == true and forSight ~= true and forSight ~= "melee"
            and not (LineOfFire.sawHop == true and LineOfFire.wallHopOn())
            and not LineOfFire.strictClear(shell, target) then
        LineOfFire.lastRefusal = "engine_wall"
        return false
    end

    return ok and clear == true
end

function LineOfFire.boundaryWalk(shell, target, forSight)
    if type(getCell) ~= "function" then return false end
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
    if forSight == "melee" and (type(shell.getX) ~= "function" or type(shell.getY) ~= "function"
            or type(shell.getZ) ~= "function" or type(target.getX) ~= "function"
            or type(target.getY) ~= "function" or type(target.getZ) ~= "function") then return false end
    local ox, oy = LineOfFire.originOf(shell, forSight)
    local x0, y0 = math.floor(ox), math.floor(oy)
    local x1, y1 = math.floor(target:getX()), math.floor(target:getY())

    local z = math.floor(shell:getZ())
    local targetZ = math.floor(target:getZ())
    if forSight == "melee" and (z ~= targetZ or cell:getGridSquare(x0, y0, z) == nil
            or cell:getGridSquare(x1, y1, targetZ) == nil) then return false end
    local floorSay
    if z ~= targetZ and forSight ~= true and ProjectALife.FloorFire ~= nil then
        floorSay = ProjectALife.FloorFire.say(shell, target, cell)
        if floorSay == false then return false end
    end
    local open, window = true, nil
    if floorSay ~= true then open, window = LineOfFire.storeyGate(cell, x0, y0, z, x1, y1, targetZ) end
    if not open then return false end
    local act = ProjectALife.CoverAct
    LineOfFire.shot = act ~= nil and act.begin(shell, target, forSight) or nil
    local outcome = LineOfFire.cells(x0, y0, x1, y1, LineOfFire.settings.maximumSquares,
        function(fromX, fromY, toX, toY, index, total)
            local geo = LineOfFire.shot
            if geo ~= nil then geo.index, geo.total = index, total end
            local here = LineOfFire.storeyAt(index - 1, total, z, targetZ)
            local there = LineOfFire.storeyAt(index, total, z, targetZ)
            local through = index == 1 and window or nil
            if LineOfFire.boundaryClosed(cell, fromX, fromY, toX, toY, here, forSight, through) then return false end

            if there ~= here
                    and LineOfFire.boundaryClosed(cell, fromX, fromY, toX, toY, there, forSight) then
                return false
            end
            return nil
        end)
    return outcome == "arrived"
end

function LineOfFire.liveBystander(body, shell, target)
    if body == nil or body == shell or body == target then return false end
    if not instanceof(body, "IsoZombie") then return false end
    if LineOfFire.zombieAlly(body) then return false end
    return body.isDead ~= nil and body:isDead() ~= true
end

function LineOfFire.playerBystander(body, shell, target)
    if body == nil or body == shell or body == target then return false end
    if type(instanceof) ~= "function" or not instanceof(body, "IsoPlayer") then return false end
    if LineOfFire.animalPasses(body) then return false end
    return type(body.isDead) ~= "function" or body:isDead() ~= true
end

function LineOfFire.bystanderOn(square, shell, target)
    local moving = square:getMovingObjects()
    if moving == nil then return nil end
    for index = 0, moving:size() - 1 do
        local body = moving:get(index)
        if LineOfFire.liveBystander(body, shell, target) then return body end
    end
    return nil
end

function LineOfFire.zombieAlly(body)
    local ally = ProjectALife.ZombieAlly
    return ally ~= nil and type(ally.is) == "function" and ally.is(body) == true
end

function LineOfFire.firstBodyOnLine(shell, target)
    if shell == nil or target == nil then return nil end
    local found
    pcall(function()
        local cell = getCell()
        if cell == nil then return end
        local fromZ, targetZ = math.floor(shell:getZ()), math.floor(target:getZ())
        LineOfFire.cells(shell:getX(), shell:getY(), target:getX(), target:getY(),
            LineOfFire.settings.maximumSquares, function(fromX, fromY, cx, cy, index, total)
                if index >= total then return true end

                local rayZ = LineOfFire.storeyAt(index, total, fromZ, targetZ)
                local square = cell:getGridSquare(cx, cy, rayZ)
                if square == nil then return nil end
                found = LineOfFire.bystanderOn(square, shell, target)
                if found ~= nil then return true end
                return nil
            end)
    end)
    return found
end

function LineOfFire.bodyBeyond(shell, target, squares)
    if shell == nil or target == nil then return nil end
    local found
    pcall(function()
        local cell = getCell()
        if cell == nil then return end
        local x0, y0 = shell:getX(), shell:getY()
        local x1, y1 = target:getX(), target:getY()
        local z = math.floor(target:getZ())
        local dx, dy = x1 - x0, y1 - y0
        local length = math.sqrt(dx * dx + dy * dy)
        if length < 0.001 then return end
        dx, dy = dx / length, dy / length
        local limit = math.max(1, math.floor(tonumber(squares) or 3))
        local visited = {}
        for step = 1, limit * 2 do
            local px, py = x1 + dx * step * 0.5, y1 + dy * step * 0.5
            local sx, sy = math.floor(px), math.floor(py)
            local key = sx .. ":" .. sy
            if visited[key] == nil then
                visited[key] = true
                local square = cell:getGridSquare(sx, sy, z)
                local moving = square ~= nil and square:getMovingObjects() or nil
                for index = 0, (moving ~= nil and moving:size() or 0) - 1 do
                    local body = moving:get(index)
                    if body ~= nil and body ~= shell and body ~= target and instanceof(body, "IsoZombie")
                            and not LineOfFire.zombieAlly(body)
                            and body:isDead() ~= true then
                        local data = body:getModData()
                        local person = type(data) == "table"
                            and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
                        if not person then

                            local bx, by = body:getX() - x1, body:getY() - y1
                            local along = bx * dx + by * dy
                            local off = math.abs(bx * dy - by * dx)
                            if along > 0 and along <= limit and off <= 0.75
                                    and LineOfFire.hasClearBoundary(target, body) then found = body; return end
                        end
                    end
                end
            end
        end
    end)
    return found
end

function LineOfFire.pelletsOf(weapon)
    local count = 1
    if weapon ~= nil and weapon.getProjectileCount ~= nil then
        local projectiles = weapon:getProjectileCount()
        count = tonumber(projectiles) or 1
    end
    return math.max(1, math.floor(count))
end

function LineOfFire.pierces(weapon)
    return weapon ~= nil and weapon.isPiercingBullets ~= nil
        and weapon:isPiercingBullets() == true
end

function LineOfFire.impact(square)
    if square == nil then return end
    ProjectALife.SoundVolume.playSquareSound("combat", square, LineOfFire.impactSound)
end

function LineOfFire.breakPane(window)
    if window == nil or not instanceof(window, "IsoWindow") then return false end
    if window:isSmashed() == true or window:IsOpen() == true then return false end

    if window.isInvincible ~= nil and window:isInvincible() == true then return false end
    window:smashWindow()
    return true
end

function LineOfFire.breakPanesOn(square)
    local objects = square:getObjects()
    if objects == nil then return end
    local panes
    for index = 0, objects:size() - 1 do
        local object = objects:get(index)
        if object ~= nil and instanceof(object, "IsoWindow") then
            panes = panes or {}
            panes[#panes + 1] = object
        end
    end
    if panes == nil then return end
    for _, pane in ipairs(panes) do LineOfFire.breakPane(pane) end
end

function LineOfFire.breakEdgeGlass(square, nextSquare)
    pcall(function()
        if square.getWindowTo ~= nil then
            local window = square:getWindowTo(nextSquare) or nextSquare:getWindowTo(square)
            if window ~= nil then
                LineOfFire.breakPane(window)
                return
            end
        end
        LineOfFire.breakPanesOn(square)
        LineOfFire.breakPanesOn(nextSquare)
    end)
end

function LineOfFire.roundCrosses(square, nextSquare)
    if square == nil or nextSquare == nil then return false end
    if edgeBlocksShot(square, nextSquare, false) then
        LineOfFire.impact(square)
        return false
    end
    if edgeHasWindow(square, nextSquare) then
        LineOfFire.breakEdgeGlass(square, nextSquare)
    end
    return true
end

function LineOfFire.roundEdge(cell, fromX, fromY, toX, toY, storey, through)
    local square = cell:getGridSquare(fromX, fromY, storey)
    local nextSquare = cell:getGridSquare(toX, toY, storey)
    if fromX ~= toX and fromY ~= toY
            and LineOfFire.boundaryClosed(cell, fromX, fromY, toX, toY, storey, false) then
        LineOfFire.impact(square or nextSquare)
        return false
    end
    if square == nil or nextSquare == nil then
        if through ~= nil and square ~= nil and LineOfFire.openAir(cell, toX, toY, 0) then
            LineOfFire.breakPane(through)
            return true
        end
        return LineOfFire.airBoundaryClear(cell, fromX, fromY, toX, toY, storey)
    end
    return LineOfFire.roundCrosses(square, nextSquare)
end

function LineOfFire.mayTake(policy, body)
    if type(policy) ~= "function" then return true end
    local ok, answer = pcall(policy, body)
    return ok and answer ~= false
end

function LineOfFire.roundMeetsBodies(square, round)
    local moving = square:getMovingObjects()
    if moving == nil then return true end
    for index = 0, moving:size() - 1 do
        local body = moving:get(index)
        local player = LineOfFire.playerBystander(body, round.shell, round.target)
        if player or LineOfFire.liveBystander(body, round.shell, round.target) then
            if LineOfFire.mayTake(round.mayHitCharacter, body) then
                round.applyCharacterHit(body)
                round.pellets = round.pellets - 1
                if round.pellets <= 0 and not round.piercing then
                    LineOfFire.impact(square)
                    return false
                end
            elseif player then
                return false
            end
        end
    end
    return true
end

function LineOfFire.blockSoundOn()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return false end
    return lab.enabled("postfixb_lof_block_sound") == true
end

-- postfixb_lof_block_sound: the square before the first closed edge of the tile walk, else one tile out toward the target
function LineOfFire.blockSquare(cell, x0, y0, z, x1, y1, targetZ)
    local hitX, hitY, hitZ
    LineOfFire.cells(x0, y0, x1, y1, LineOfFire.settings.maximumSquares, function(fromX, fromY, toX, toY, index, total)
        local here = LineOfFire.storeyAt(index - 1, total, z, targetZ)
        if LineOfFire.boundaryClosed(cell, fromX, fromY, toX, toY, here, false) then
            hitX, hitY, hitZ = fromX, fromY, here
            return true
        end
        return nil
    end)
    if hitX == nil then
        local nextX, nextY = LineOfFire.firstStep(x0, y0, x1, y1)
        if nextX == nil then return cell:getGridSquare(x0, y0, z) end
        hitX, hitY, hitZ = nextX, nextY, z
    end
    return cell:getGridSquare(hitX, hitY, hitZ) or cell:getGridSquare(x0, y0, z)
end

function LineOfFire.resolve(shell, target, weapon, applyCharacterHit, mayHitCharacter)
    if shell == nil or target == nil or type(getCell) ~= "function" then return false end
    local ok, primaryClear = pcall(function()
        local cell = getCell()
        if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
        local ox, oy = LineOfFire.originOf(shell, nil)
        local x0, y0 = math.floor(ox), math.floor(oy)
        local x1, y1 = math.floor(target:getX()), math.floor(target:getY())

        local z = math.floor(shell:getZ())
        local targetZ = math.floor(target:getZ())
        local floorSay
        if z ~= targetZ and ProjectALife.FloorFire ~= nil then
            floorSay = ProjectALife.FloorFire.say(shell, target, cell)
            if floorSay == false then return false end
        end
        local open, window = true, nil
        if floorSay ~= true then open, window = LineOfFire.storeyGate(cell, x0, y0, z, x1, y1, targetZ) end
        if not open then return false end
        if not LineOfFire.strictClear(shell, target) then
            LineOfFire.count("strictRoundStops")
            if LineOfFire.blockSoundOn() then
                LineOfFire.impact(LineOfFire.blockSquare(cell, x0, y0, z, x1, y1, targetZ))
            else
                LineOfFire.impact(cell:getGridSquare(x0, y0, z))
            end
            return false
        end
        local round = {
            shell = shell, target = target,
            pellets = LineOfFire.pelletsOf(weapon), piercing = LineOfFire.pierces(weapon),
            applyCharacterHit = applyCharacterHit, mayHitCharacter = mayHitCharacter,
        }
        local act = ProjectALife.CoverAct
        LineOfFire.shot = act ~= nil and act.begin(shell, target, false) or nil
        local outcome = LineOfFire.cells(x0, y0, x1, y1, LineOfFire.settings.maximumSquares,
            function(fromX, fromY, toX, toY, index, total)
                local geo = LineOfFire.shot
                if geo ~= nil then geo.index, geo.total = index, total end
                local here = LineOfFire.storeyAt(index - 1, total, z, targetZ)
                local there = LineOfFire.storeyAt(index, total, z, targetZ)
                if not LineOfFire.roundEdge(cell, fromX, fromY, toX, toY, here, index == 1 and window or nil) then return false end
                if there ~= here and not LineOfFire.roundEdge(cell, fromX, fromY, toX, toY, there) then return false end

                if index < total then
                    local square = cell:getGridSquare(toX, toY, there)
                    if square ~= nil and not LineOfFire.roundMeetsBodies(square, round) then
                        return false
                    end
                end
                return nil
            end)

        return outcome == "arrived"
    end)

    LineOfFire.shot = nil
    if not ok then return false end
    return primaryClear ~= false
end

return LineOfFire
