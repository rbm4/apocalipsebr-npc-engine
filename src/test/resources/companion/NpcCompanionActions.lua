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
elseif action == "world-stage" or action == "world-stage-unopened" or action == "world-stage-scavenge" then
    local actor, cell = assert(fixture.actor), getCell()
    local x, y, z = actor:getXi(), actor:getYi(), actor:getZi()
    local square = actor:getCurrentSquare()
    if action == "world-stage-scavenge" then
        square = nil
        for _, step in ipairs({{1,0},{0,1},{-1,0},{0,-1}}) do
            local previous = actor:getCurrentSquare()
            for distance = 1, 3 do
                local nextSquare = cell:getGridSquare(x + distance * step[1], y + distance * step[2], z)
                if not nextSquare or not nextSquare:isFree(true) or nextSquare:HasStairs()
                        or previous:testCollideAdjacentAdvanced(step[1], step[2], 0, false) then break end
                previous = nextSquare
                if distance == 3 then square = nextSquare end
            end
            if square then break end
        end
        assert(square, "No clear three-tile scavenging approach")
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
    print("NPC_FIXTURE_WORLD_READY " .. square:getRoomIDString())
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
    print("NPC_FIXTURE_SCAVENGE_SUPPLY " .. occurrences(container)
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
else
    error("Unknown A-Life fixture command")
end
