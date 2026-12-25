local reader = getModFileReader("npc-fixture-mod", "alife-actions.txt")
if not reader then return end
local command = reader:readLine()
reader:close()
if not command or command == "" then return end

local fixture = NpcCompanionActionsFixture or {}
NpcCompanionActionsFixture = fixture
local action, arguments = string.match(command, "^(%S+)%s*(.*)$")

local function findActor(values)
    local id, x, y, z = string.match(values, "^(%d+) ([%d.]+) ([%d.]+) ([%d.]+)$")
    id, x, y, z = tonumber(id), math.floor(tonumber(x)), math.floor(tonumber(y)), tonumber(z)
    for dy = -6, 6 do
        for dx = -6, 6 do
            local square = getCell():getGridSquare(x + dx, y + dy, z)
            if square then
                local objects = square:getMovingObjects()
                for i = 0, objects:size() - 1 do
                    local body = objects:get(i)
                    if instanceof(body, "IsoPlayer") and body:getOnlineID() == id then return body end
                end
            end
        end
    end
end

local function removeZombie()
    if fixture.zombie then
        local zombie = fixture.zombie
        fixture.zombie = nil
        zombie:removeFromWorld()
        zombie:removeFromSquare()
    end
end

local function spawnZombie(melee)
    removeZombie()
    local actor, cell = assert(fixture.actor), getCell()
    local x, y, z = actor:getXi(), actor:getYi(), actor:getZi()
    local offsets = melee and {{0,0}} or {{4,0},{0,4},{0,-4},{3,0},{0,3},{0,-3}}
    for _, offset in ipairs(offsets) do
        local dx, dy = offset[1], offset[2]
        local square = cell:getGridSquare(x + dx, y + dy, z)
        if square and not square:HasStairs() and (melee or square:isFree(true))
                and tostring(LosUtil.lineClear(cell, x, y, z, x + dx, y + dy, z, false)) == "Clear" then
            local zombie = addZombiesInOutfit(x + dx, y + dy, z, 1, "Generic01", 50):get(0)
            local px, py = x + dx + 0.5, y + dy + 0.5
            if melee then px, py = math.min(x + 0.9, actor:getX() + 0.35), actor:getY() end
            zombie:setUseless(true)
            zombie:setLastX(zombie:setNextX(zombie:setX(px)))
            zombie:setLastY(zombie:setNextY(zombie:setY(py)))
            zombie:setHealth(10.0)
            fixture.zombie = zombie
            print("NPC_FIXTURE_ACTION_TARGET " .. zombie:getOnlineID() .. " " .. zombie:getHealth())
            return zombie
        end
    end
    error("No clear fixture zombie square")
end

local function advancedIdentity(body)
    return "z:" .. body:getOnlineID() .. ":" .. body:getID()
end

local function advanceZombie(body, x, y)
    local square = assert(getCell():getGridSquare(math.floor(x), math.floor(y), fixture.actor:getZi()))
    local previous = body:getCurrentSquare()
    if previous and previous ~= square then previous:getMovingObjects():remove(body) end
    body:setLastX(body:setNextX(body:setX(x)))
    body:setLastY(body:setNextY(body:setY(y)))
    body:setCurrentSquare(square)
    if not square:getMovingObjects():contains(body) then square:getMovingObjects():add(body) end
    body:setTarget(fixture.actor)
end

local function advancedZombie(dx, dy, distance)
    local actor = assert(fixture.actor)
    local x, y, z = actor:getX() + dx * distance, actor:getY() + dy * distance, actor:getZi()
    local body = assert(addZombiesInOutfit(math.floor(x), math.floor(y), z, 1, "Generic01", 50):get(0))
    body:setUseless(true)
    body:setHealth(10)
    advanceZombie(body, x, y)
    return body
end

if action == "bind" then
    fixture.actor = assert(findActor(arguments), "No companion on its admission square")
    print("NPC_FIXTURE_ACTION_ACTOR " .. fixture.actor:getOnlineID())
elseif action == "care" then
    local inventory = fixture.actor:getInventory()
    fixture.water = assert(inventory:AddItem("Base.WaterBottle"))
    local fluid = fixture.water:getFluidContainer()
    fluid:Empty()
    fluid:addFluid(Fluid.Water, 0.75)
    fixture.bandage = assert(inventory:AddItem("Base.Bandage"))
    local part = fixture.actor:getBodyDamage():getBodyParts():get(0)
    part:setScratched(true, true)
    part:setBleedingTime(30.0)
    print("NPC_FIXTURE_CARE_READY " .. fluid:getAmount() .. " " .. part:getBleedingTime())
elseif action == "food" then
    fixture.food = assert(fixture.actor:getInventory():AddItem("Base.CannedCornOpen"))
    print("NPC_FIXTURE_FOOD_READY ok")
elseif action == "advance" then
    local clock = getGameTime()
    local nextAge = clock:getWorldAgeHours() + tonumber(arguments)
    clock:setNightsSurvived(math.floor(nextAge / 24))
    clock:setTimeOfDay((nextAge % 24 + 7) % 24)
    print("NPC_FIXTURE_CLOCK_ADVANCED " .. clock:getWorldAgeHours())
elseif action == "inspect-care" then
    local actor = fixture.actor
    local inventory = actor:getInventory()
    local part = actor:getBodyDamage():getBodyParts():get(0)
    print("NPC_FIXTURE_CARE_STATE " .. fixture.water:getFluidContainer():getAmount()
        .. " " .. tostring(part:bandaged()) .. " " .. tostring(inventory:getItemWithID(fixture.bandage:getID()) == nil)
        .. " " .. tostring(fixture.food ~= nil and inventory:getItemWithID(fixture.food:getID()) == nil))
elseif action == "inspect-needs" then
    local row = assert(ModData.get("ApocBR.CompanionNeeds.v1")["companion.fixture-one"])
    print("NPC_FIXTURE_NEEDS " .. row.hunger .. " " .. row.thirst .. " " .. row.fatigue .. " " .. row.stress)
elseif action == "advanced-melee-stage" then
    local actor = assert(fixture.actor)
    local pistol = assert(actor:getPrimaryHandItem())
    assert(pistol:getFullType() == "Base.Pistol")
    local crowbar = assert(actor:getInventory():getFirstTypeRecurse("Base.Crowbar"))
    actor:getInventory():Remove(crowbar)
    assert(actor:getCurrentSquare():SpawnWorldInventoryItem(crowbar, .5, .5, 0, true))
    local cell, x, y, z = getCell(), actor:getXi(), actor:getYi(), actor:getZi()
    local dx, dy
    for _, step in ipairs({{1,0},{0,1},{-1,0},{0,-1}}) do
        local open, previous = true, cell:getGridSquare(x - 2 * step[1], y - 2 * step[2], z)
        for i = -1, 3 do
            local square = cell:getGridSquare(x + i * step[1], y + i * step[2], z)
            if not previous or not square or not square:isFree(false) or square:HasStairs()
                    or previous:testCollideAdjacentAdvanced(step[1],step[2],0,false) then
                open = false
                break
            end
            previous = square
        end
        if open then dx, dy = step[1], step[2]; break end
    end
    assert(dx, "No open lane for advanced melee and retreat")
    local first = advancedZombie(dx, dy, 1.4)
    local state = {dx=dx,dy=dy,first=first,phase="switch"}
    fixture.advanced = state
    local function advanceDuel()
        if state.phase == "switch" then
            first:setTarget(actor)
            local equipped = actor:getPrimaryHandItem()
            if equipped and equipped:getFullType() == "Base.Crowbar" then
                state.x, state.y = actor:getX(), actor:getY()
                advanceZombie(first, state.x + dx * .45, state.y + dy * .45)
                state.phase = "shove"
                print("NPC_FIXTURE_ADVANCED_SWITCH " .. equipped:getFullType())
            end
        elseif state.phase == "shove" then
            if first:isStaggerBack() then
                state.phase = "footwork"
                print("NPC_FIXTURE_ADVANCED_STAGGER " .. advancedIdentity(first) .. " " .. first:getHealth())
            else
                first:setTarget(actor)
            end
        elseif state.phase == "footwork" then
            local backstep = (state.x - actor:getX()) * dx + (state.y - actor:getY()) * dy
            if backstep >= .65 then
                state.second = advancedZombie(dx, dy, .8)
                first:removeFromWorld()
                first:removeFromSquare()
                state.phase = "retarget"
                Events.OnTick.Remove(advanceDuel)
                print("NPC_FIXTURE_ADVANCED_REPLACEMENT " .. advancedIdentity(state.second) .. " " .. backstep)
            end
        end
    end
    Events.OnTick.Add(advanceDuel)
    print("NPC_FIXTURE_ADVANCED_READY " .. advancedIdentity(first))
elseif action == "advanced-melee-crowd" then
    local state = assert(fixture.advanced)
    assert(state.phase == "retarget" and state.second:getHealth() < 10, "Replacement zombie was not struck")
    state.crowd = {advancedZombie(state.dx, state.dy, 1.8), advancedZombie(state.dx, state.dy, 2.8)}
    print("NPC_FIXTURE_ADVANCED_CROWD " .. advancedIdentity(state.crowd[1]) .. " " .. advancedIdentity(state.crowd[2]))
elseif action == "melee" then
    local zombie = spawnZombie(true)
    local before = zombie:getHealth()
    local function recordFirstHit()
        if fixture.zombie ~= zombie or zombie:getHealth() < before then
            Events.OnTick.Remove(recordFirstHit)
            if fixture.zombie == zombie then
                print("NPC_FIXTURE_MELEE_DAMAGE " .. before .. " " .. zombie:getHealth())
                removeZombie()
            end
        end
    end
    Events.OnTick.Add(recordFirstHit)
elseif action == "target" then
    spawnZombie(false)
elseif action == "remove-target" then
    removeZombie()
    print("NPC_FIXTURE_ACTION_TARGET_REMOVED ok")
elseif action == "equip" or action == "stash-firearm" then
    local inventory = fixture.actor:getInventory()
    local weapon = assert(inventory:getFirstTypeRecurse("Base.Pistol"))
    local magazine = assert(inventory:getFirstTypeRecurse("Base.9mmClip"))
    weapon:setContainsClip(false)
    weapon:setCurrentAmmoCount(0)
    weapon:setRoundChambered(arguments == "loaded")
    weapon:setSpentRoundChambered(false)
    magazine:setCurrentAmmoCount(arguments == "loaded" and 0 or 3)
    if action == "equip" then
        fixture.actor:setPrimaryHandItem(weapon)
        fixture.actor:setUseHandWeapon(weapon)
    end
    fixture.weapon, fixture.magazine = weapon, magazine
    print("NPC_FIXTURE_FIREARM_READY " .. weapon:getID() .. " " .. magazine:getID())
elseif action == "inspect-equip" then
    local primary, weapon = fixture.actor:getPrimaryHandItem(), assert(fixture.weapon)
    local owned = fixture.actor:getInventory():getItemWithID(weapon:getID()) == weapon
    print("NPC_FIXTURE_EQUIP_STATE " .. (primary and primary:getID() or 0)
        .. " " .. tostring(owned) .. " " .. tostring(weapon:isRoundChambered()))
elseif action == "knowledge-sound" then
    local actor, cell = assert(fixture.actor), getCell()
    local x, y, z = actor:getXi(), actor:getYi(), actor:getZi()
    local target
    for _, step in ipairs({{1,0},{0,1},{-1,0},{0,-1}}) do
        local previous = actor:getCurrentSquare()
        for distance = 1, 4 do
            local square = cell:getGridSquare(x + step[1]*distance, y + step[2]*distance, z)
            if not square or not square:TreatAsSolidFloor() or square:isSolid() or square:isSolidTrans()
                    or square:HasStairs() or previous:testCollideAdjacentAdvanced(step[1],step[2],0,false) then break end
            previous = square
            if distance == 4 then target = square end
        end
        if target then break end
    end
    assert(target, "No clear sound investigation approach")
    local untilMs, nextMs = getTimestampMs() + 8000, 0
    local function emit()
        local now = getTimestampMs()
        if now >= untilMs then Events.OnTick.Remove(emit); return end
        if now >= nextMs then
            addSound(nil, target:getX(), target:getY(), z, 12, 20)
            nextMs = now + 500
        end
    end
    Events.OnTick.Add(emit)
    emit()
    print("NPC_FIXTURE_KNOWLEDGE_SOUND " .. target:getX() .. " " .. target:getY())
elseif action == "knowledge-building" then
    local actor, cell = assert(fixture.actor), getCell()
    local x, y, z = actor:getXi(), actor:getYi(), actor:getZi()
    local target
    for radius = 0, 4 do
        for dy = -radius, radius do
            for dx = -radius, radius do
                local square = cell:getGridSquare(x+dx,y+dy,z)
                local room = square and square:getRoomDef()
                local building = room and room:getBuilding()
                if building and building:getRooms():size() >= 2
                        and tostring(LosUtil.lineClear(cell,x,y,z,x+dx,y+dy,z,false)) == "Clear" then
                    target = square
                    break
                end
            end
            if target then break end
        end
        if target then break end
    end
    assert(target, "No visible multi-room building near companion spawn")
    local object = IsoThumpable.new(cell, target, "camping_01_6", false)
    target:AddTileObject(object)
    fixture.knowledgeObject = object
    print("NPC_FIXTURE_KNOWLEDGE_BUILDING " .. target:getRoomDef():getBuilding():getIDString())
elseif action == "explore-stage" then
    local actor, cell = assert(fixture.actor), getCell()
    local start = assert(actor:getCurrentSquare())
    local x, y, z = actor:getXi(), actor:getYi(), actor:getZi()
    local startRoom = start:getRoomDef()
    local startId = startRoom and startRoom:getIDString() or "-1"
    local queue, seen, head = {start}, {[x .. ":" .. y]=true}, 1
    local destination
    local function walkable(square)
        return square and square:TreatAsSolidFloor() and not square:isSolid()
            and not square:isSolidTrans() and not square:HasStairs()
    end
    while head <= #queue do
        local square = queue[head]
        head = head + 1
        local sx, sy = square:getX(), square:getY()
        local room = square:getRoomDef()
        local sight = tostring(LosUtil.lineClear(cell, x, y, z, sx, sy, z, false))
        if room and room:getIDString() ~= startId and (sight == "Blocked" or sight == "ClearThroughClosedDoor")
                and math.abs(sx-x) + math.abs(sy-y) >= 3 then
            destination = square
            break
        end
        for _, step in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do
            local nx, ny = sx + step[1], sy + step[2]
            local key = nx .. ":" .. ny
            if not seen[key] and math.abs(nx-x) <= 14 and math.abs(ny-y) <= 14 then
                local nextSquare = cell:getGridSquare(nx, ny, z)
                if walkable(nextSquare) then
                    local blocked = square:testCollideAdjacentAdvanced(step[1], step[2], 0, false)
                    local door = square:getDoorTo(nextSquare)
                    if not blocked or (door and instanceof(door, "IsoDoor") and not door:isBarricaded()) then
                        seen[key] = true
                        queue[#queue + 1] = nextSquare
                    end
                end
            end
        end
    end
    assert(destination, "No reachable hidden room near the companion spawn")
    local function placeContainer(square)
        local object = IsoObject.new(square, "camping_01_6", "NPC Exploration Fixture")
        local container = ItemContainer.new("npc_exploration_fixture", square, object)
        container:setExplored(true)
        object:setContainer(container)
        square:AddTileObject(object)
        return container
    end
    fixture.exploreLocal = placeContainer(start)
    assert(fixture.exploreLocal:AddItem("Base.Pencil"))
    fixture.worldContainer = placeContainer(destination)
    fixture.exploreStartRoom = startId
    fixture.exploreRoom = destination:getRoomDef():getIDString()
    print("NPC_FIXTURE_EXPLORE_READY " .. startId .. " " .. fixture.exploreRoom .. " " .. x .. " " .. y)
elseif action == "explore-state" then
    local actor, container = fixture.actor, fixture.worldContainer
    local item = assert(fixture.exploreSupply)
    local square = container:getSourceGrid()
    print("NPC_FIXTURE_EXPLORE_STATE " .. fixture.exploreStartRoom .. " " .. fixture.exploreRoom
        .. " " .. tostring(container:getItemWithID(item:getID()) == nil)
        .. " " .. (square:getRoomDef() and square:getRoomDef():getIDString() or "-1")
        .. " " .. actor:getXi() .. " " .. actor:getYi())
elseif action == "explore-stock" then
    fixture.exploreSupply = assert(fixture.worldContainer:AddItem("Base.Bandage"))
    print("NPC_FIXTURE_EXPLORE_STOCKED " .. fixture.exploreSupply:getID())
elseif action == "world-stage" or action == "world-stage-unopened" or action == "world-stage-scavenge"
        or action == "world-stage-autonomous-food" then
    local actor, cell = assert(fixture.actor), getCell()
    local x, y, z = actor:getXi(), actor:getYi(), actor:getZi()
    local square = actor:getCurrentSquare()
    local haven
    if action == "world-stage-scavenge" or action == "world-stage-autonomous-food" then
        local function walkableEnd(dx, dy, length)
            local previous = actor:getCurrentSquare()
            for distance = 1, length do
                local nextSquare = cell:getGridSquare(x + distance * dx, y + distance * dy, z)
                if not nextSquare or not nextSquare:isFree(true) or nextSquare:HasStairs()
                        or previous:testCollideAdjacentAdvanced(dx, dy, 0, false) then return nil end
                previous = nextSquare
            end
            return previous
        end

        square = nil
        for _, step in ipairs({{1,0},{0,1},{-1,0},{0,-1}}) do
            local dx, dy = step[1], step[2]
            local target = walkableEnd(dx, dy, 3)
            if target and action == "world-stage-scavenge" then
                square = target
                break
            end
            if target then
                haven = walkableEnd(-dx, -dy, 2) or walkableEnd(-dy, dx, 3) or walkableEnd(dy, -dx, 3)
                if haven then
                    square = target
                    break
                end
            end
        end
        assert(square, "No clear scavenging approach and required haven tile")
    end
    if action == "world-stage" and not square:getRoomDef() then
        for _, offset in ipairs({{1,0},{0,1},{-1,0},{0,-1}}) do
            local target = cell:getGridSquare(x + offset[1], y + offset[2], z)
            if target and target:getRoomDef()
                    and tostring(LosUtil.lineClear(cell, x, y, z, target:getX(), target:getY(), z, false)) == "Clear" then
                square = target
                break
            end
        end
    end
    local object = IsoObject.new(square, "camping_01_6", "NPC Observation Fixture")
    local container = ItemContainer.new("npc_observation_fixture", square, object)
    container:setExplored(action ~= "world-stage-unopened")
    object:setContainer(container)
    square:AddTileObject(object)
    assert(object:getContainer() == container)
    fixture.worldContainer = container
    if action == "world-stage-unopened" then
        Events.OnFillContainer.Add(function(roomName, containerType, filled)
            if filled == container then
                local loot = assert(container:AddItem("Base.Pencil"))
                print("NPC_FIXTURE_WORLD_LOOT_FILLED " .. loot:getID())
            end
        end)
    end
    if haven then
        print("NPC_FIXTURE_AUTONOMOUS_HAVEN " .. haven:getX() .. "," .. haven:getY() .. "," .. haven:getZ())
    else
        print("NPC_FIXTURE_WORLD_READY " .. square:getRoomIDString())
    end
elseif action == "scavenge-wound" then
    local part = fixture.actor:getBodyDamage():getBodyParts():get(0)
    part:setScratched(true, true)
    part:setBleedingTime(30.0)
    print("NPC_FIXTURE_SCAVENGE_WOUNDED " .. part:getBleedingTime())
elseif action == "scavenge-stock" or action == "scavenge-owned-water" then
    local owned = action == "scavenge-owned-water"
    local inventory = owned and fixture.actor:getInventory() or assert(fixture.worldContainer)
    local water = owned or arguments == "water"
    if water and not owned then
        local decoy = assert(inventory:AddItem("Base.WaterBottle"))
        decoy:getFluidContainer():Empty()
    end
    local item = assert(inventory:AddItem(water and "Base.WaterBottle" or "Base.CannedCornOpen"))
    if water then
        local fluid = item:getFluidContainer()
        fluid:Empty()
        fluid:addFluid(Fluid.Water, 0.75)
    end
    if not owned then fixture.scavengedSupply = item end
    print("NPC_FIXTURE_SCAVENGE_STOCKED " .. item:getID())
elseif action == "scavenge-supply-state" then
    local item = assert(fixture.scavengedSupply)
    local inventory, container = fixture.actor:getInventory(), fixture.worldContainer
    local fluid = item:getFluidContainer()
    local function occurrences(source)
        local items, count = source:getItems(), 0
        for index = 0, items:size() - 1 do
            if items:get(index):getID() == item:getID() then count = count + 1 end
        end
        return count
    end
    local marker = arguments == "consumed" and "SCAVENGE_SUPPLY_CONSUMED" or "SCAVENGE_SUPPLY"
    print("NPC_FIXTURE_" .. marker .. " " .. occurrences(container)
        .. " " .. occurrences(inventory) .. " " .. (fluid and fluid:getAmount() or -1))
elseif action == "scavenge-state" then
    local actor, container = fixture.actor, fixture.worldContainer
    local square = container:getSourceGrid()
    local distance = math.abs(actor:getXi() - square:getX()) + math.abs(actor:getYi() - square:getY())
    local part = actor:getBodyDamage():getBodyParts():get(0)
    print("NPC_FIXTURE_SCAVENGE_STATE " .. distance .. " " .. tostring(part:bandaged())
        .. " " .. tostring(container:getItemWithID(fixture.worldItem:getID()) == nil))
elseif action == "world-add" then
    local container = assert(fixture.worldContainer)
    fixture.worldItem = assert(container:AddItem("Base.Bandage"))
    print("NPC_FIXTURE_WORLD_ITEM_ADDED " .. fixture.worldItem:getID())
elseif action == "world-add-other" then
    local container = assert(fixture.worldContainer)
    local item = assert(container:AddItem("Base.RippedSheets"))
    print("NPC_FIXTURE_WORLD_OTHER_ADDED " .. item:getID())
elseif action == "world-transfer-state" then
    local item = assert(fixture.worldItem)
    local function count(container)
        local matches, items = 0, container:getItems()
        for i = 0, items:size() - 1 do
            if items:get(i):getID() == item:getID() then matches = matches + 1 end
        end
        return matches
    end
    print("NPC_FIXTURE_WORLD_TRANSFER_STATE " .. count(fixture.worldContainer)
        .. " " .. count(fixture.actor:getInventory()))
elseif action == "world-remove" then
    local container, item = assert(fixture.worldContainer), assert(fixture.worldItem)
    container:Remove(item)
    assert(container:getItems():isEmpty())
    print("NPC_FIXTURE_WORLD_ITEM_REMOVED " .. item:getID())
elseif action == "restock" then
    local weapon = assert(fixture.weapon)
    weapon:setCurrentAmmoCount(0)
    weapon:setRoundChambered(false)
    local magazine = assert(fixture.actor:getInventory():AddItem("Base.9mmClip"))
    magazine:setCurrentAmmoCount(3)
    fixture.magazine = magazine
    print("NPC_FIXTURE_FIREARM_RESTOCK " .. magazine:getID())
elseif action == "inspect-firearm" then
    local weapon, magazine = fixture.weapon, fixture.magazine
    local inventory = fixture.actor:getInventory()
    print("NPC_FIXTURE_FIREARM_STATE " .. weapon:getCurrentAmmoCount()
        .. " " .. tostring(weapon:isRoundChambered()) .. " " .. tostring(inventory:getItemWithID(magazine:getID()) ~= nil)
        .. " " .. tostring(fixture.actor:isAiming())
        .. " " .. (fixture.zombie and fixture.zombie:getHealth() or -1))
elseif action == "vehicle-setup" then
    local driverId, dx, dy, dz, passengerId, px, py, pz =
        string.match(arguments, "^(%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+)$")
    local driver = assert(findActor(table.concat({driverId, dx, dy, dz}, " ")), "Driver fixture actor missing")
    local passenger = assert(findActor(table.concat({passengerId, px, py, pz}, " ")), "Passenger fixture actor missing")
    assert(driver ~= passenger and driver:getZi() == 0 and passenger:getZi() == 0)
    local cell = getCell()
    local function clear(x, y)
        local square = cell:getGridSquare(x, y, 0)
        return square and square:isOutside() and square:TreatAsSolidFloor()
            and not square:isSolid() and square:isFree(false) and not square:getVehicleContainer()
    end
    local car
    for radius = 0, 11 do
        for ox = -radius, radius do
            for oy = -radius, radius do
                if not car and math.max(math.abs(ox), math.abs(oy)) == radius then
                    local x, y = driver:getXi() + ox, driver:getYi() + oy
                    for _, axes in ipairs({{IsoDirections.N, 2, 8}, {IsoDirections.W, 8, 2}}) do
                        local open = true
                        for tx = x - axes[2], x + axes[2] do
                            for ty = y - axes[3], y + axes[3] do
                                if not clear(tx, ty) then open = false end
                            end
                        end
                        if open then
                            local candidate = addVehicleDebug("Base.CarNormal", axes[1], 0, cell:getGridSquare(x,y,0))
                            if candidate and getVehicleById(candidate:getId()) == candidate then
                                car = candidate
                                break
                            end
                        end
                    end
                end
            end
        end
        if car then break end
    end
    assert(car, "No open vehicle fixture lane within reach of the companions")
    assert(car:isOperational() and car:isSeatInstalled(0) and car:isSeatInstalled(1), "Fixture car is unusable")
    local tank = assert(car:getPartById("GasTank"))
    tank:setContainerContentAmount(tank:getContainerCapacity())
    car:setLocked(false)
    car:engineDoRunning()
    assert(car:isEngineRunning(), "Fixture engine did not start")

    local function stageAtDoor(actor, seat)
        -- Native outside position includes the script's interaction area when one is present.
        car:setCharacterPosition(actor, seat, "outside")
        local previous = actor:getCurrentSquare()
        local square = assert(cell:getGridSquare(actor:getXi(), actor:getYi(), actor:getZi()))
        if previous and previous ~= square then previous:getMovingObjects():remove(actor) end
        actor:setCurrentSquare(square)
        if not square:getMovingObjects():contains(actor) then square:getMovingObjects():add(actor) end
        actor:setNextX(actor:getX())
        actor:setNextY(actor:getY())
    end

    stageAtDoor(driver, 0)
    stageAtDoor(passenger, 1)
    local x, y = car:getX(), car:getY()
    local forward = car:getForwardVector(Vector3f.new())
    fixture.vehicle = {car=car, driver=driver, passenger=passenger, x=x, y=y}
    print("NPC_FIXTURE_VEHICLE_READY " .. math.floor(x) .. "," .. math.floor(y) .. ",0 "
        .. math.floor(x + forward:x() * 6) .. "," .. math.floor(y + forward:z() * 6) .. ",0")
elseif action == "vehicle-state" then
    local v = assert(fixture.vehicle)
    local car, driver, passenger = v.car, v.driver, v.passenger
    local dx, dy = car:getX() - v.x, car:getY() - v.y
    local function near(body)
        local ox, oy = body:getX() - car:getX(), body:getY() - car:getY()
        return ox * ox + oy * oy < 9
    end
    print("NPC_FIXTURE_VEHICLE_" .. arguments .. " "
        .. tostring(car:getCharacter(0) == driver and driver:getVehicle() == car) .. " "
        .. tostring(car:getCharacter(1) == passenger and passenger:getVehicle() == car) .. " "
        .. tostring(car:getCharacter(0) == nil and driver:getVehicle() == nil) .. " "
        .. tostring(car:getCharacter(1) == nil and passenger:getVehicle() == nil) .. " "
        .. math.sqrt(dx * dx + dy * dy) .. " " .. math.abs(car:getCurrentSpeedKmHour()) .. " "
        .. tostring(near(driver) and near(passenger)) .. " "
        .. math.floor(car:getX()) .. "," .. math.floor(car:getY()) .. ",0")
elseif action == "fortify-setup" then
    local actor, best, bestDistance = assert(fixture.actor), nil, math.huge
    for dy = -12, 12 do
        for dx = -12, 12 do
            local square = getCell():getGridSquare(actor:getXi() + dx, actor:getYi() + dy, actor:getZi())
            if square ~= nil then
                local objects = square:getObjects()
                for i = 0, objects:size() - 1 do
                    local window = objects:get(i)
                    if instanceof(window, "IsoWindow") and not window:IsOpen()
                        and not window:isBarricaded() and not window:isSmashed() and not window:isInvincible()
                        and (not window:hasModData() or window:getModData().ProjectALifeOwnWay ~= true) then
                        local other = window:getOppositeSquare()
                        local interior
                        if other ~= nil then
                            if square:getRoom() ~= nil and other:getRoom() == nil then interior = square end
                            if other:getRoom() ~= nil and square:getRoom() == nil then interior = other end
                        end
                        if interior ~= nil and (interior == actor:getCurrentSquare() or interior:isFree(true)) then
                            local distance = (interior:getX() - actor:getX())^2 + (interior:getY() - actor:getY())^2
                            if distance < bestDistance then best, bestDistance = window, distance end
                        end
                    end
                end
            end
        end
    end
    fixture.fortifyWindow = assert(best, "No exterior fixture window")
    local inventory = actor:getInventory()
    fixture.fortifyPlank = assert(inventory:AddItem("Base.Plank"))
    fixture.fortifyNail = assert(inventory:AddItem("Base.Nails"))
    fixture.fortifyHammer = assert(inventory:AddItem("Base.Hammer"))
    local square = best:getSquare()
    print("NPC_FIXTURE_FORTIFY_READY " .. square:getX() .. "," .. square:getY() .. "," .. square:getZ())
elseif action == "fortify-stock" then
    fixture.fortifySecondNail = assert(fixture.actor:getInventory():AddItem("Base.Nails"))
    print("NPC_FIXTURE_FORTIFY_STOCKED ok")
elseif action == "fortify-state" then
    local actor = assert(fixture.actor)
    local window = assert(fixture.fortifyWindow)
    local barricade = window:getBarricadeOnSameSquare() or window:getBarricadeOnOppositeSquare()
    local function owned(item)
        return item ~= nil and actor:getInventory():getItemWithID(item:getID()) ~= nil
    end
    print("NPC_FIXTURE_FORTIFY_STATE " .. (barricade and barricade:getNumPlanks() or 0)
        .. " " .. tostring(owned(fixture.fortifyPlank)) .. " " .. tostring(owned(fixture.fortifyNail))
        .. " " .. tostring(owned(fixture.fortifySecondNail)) .. " " .. tostring(owned(fixture.fortifyHammer)))
else
    error("Unknown A-Life fixture command")
end
