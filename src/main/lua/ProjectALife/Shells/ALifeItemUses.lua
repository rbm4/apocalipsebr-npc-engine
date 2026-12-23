require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Core/ALifeSquareLoad"
ProjectALife = ProjectALife or {}
local U = { version = 1, maximumItems = 256, maximumBodies = 16,
    metrics = { repaired = 0, corpses = 0, refused = 0 }, senders = {}, senderOrder = {},
    jobs = {}, jobOrder = {}, cursors = {}, cursorOrder = {} }
ProjectALife.ItemUses = U

function U.keep(cache, order, key, value, maximum)
    if cache[key] == nil then
        if #order >= maximum then cache[table.remove(order, 1)] = nil end
        order[#order + 1] = key
    end
    cache[key] = value
end

function U.authority()
    return not (type(isClient) == "function" and isClient() == true)
end

function U.owned(data)
    return type(data) == "table" and (data.ProjectALifeIssuedCondition == true or data.ProjectALifeCarried == true
        or data.ProjectALifeScavenged == true or data.ProjectALifePocketLoot == true
        or type(data.ProjectALifeRecoveredFrom) == "string" or data.ProjectALifeRestored == true)
end

function U.repair(item)
    if not U.authority() or item == nil or type(item.getModData) ~= "function"
            or type(item.getCurrentUses) ~= "function" or type(item.setCurrentUses) ~= "function"
            or type(item.getMaxUses) ~= "function" then return false end
    if type(instanceof) ~= "function" or instanceof(item, "DrainableComboItem") then return false end
    local data = item:getModData()
    if not U.owned(data) or data.ProjectALifeUsesRepair == U.version then return false end
    local maximum, count = tonumber(item:getMaxUses()), tonumber(item:getCurrentUses())
    if maximum == nil or maximum ~= maximum or maximum <= 0 or maximum > 2147483647
            or maximum ~= math.floor(maximum) or count == nil or count ~= count or count <= maximum
            or count > 2147483647 or count ~= math.floor(count) then return false end
    item:setCurrentUses(maximum)
    if item:getCurrentUses() ~= maximum then return false end
    data.ProjectALifeUsesRepair = U.version
    U.metrics.repaired = U.metrics.repaired + 1
    if type(isServer) == "function" and isServer() and type(sendItemStats) == "function" then sendItemStats(item) end
    return true
end

function U.container(container, remaining, depth)
    if not U.authority() or container == nil then return 0 end
    remaining = math.max(0, math.min(U.maximumItems, tonumber(remaining) or U.maximumItems))
    local job = U.jobs[container]
    if job == nil then
        job = { stack = { { container = container, index = 0, depth = tonumber(depth) or 0 } } }
        U.keep(U.jobs, U.jobOrder, container, job, 64)
    end
    local visited = 0
    while visited < remaining and #job.stack > 0 do
        local frame = job.stack[#job.stack]
        local items = frame.container:getItems()
        if frame.index >= items:size() then table.remove(job.stack)
        else
            local item = items:get(frame.index)
            frame.index, visited = frame.index + 1, visited + 1
            U.repair(item)
            if frame.depth < 2 and type(instanceof) == "function" and instanceof(item, "InventoryContainer") then
                job.stack[#job.stack + 1] = { container = item:getInventory(), index = 0, depth = frame.depth + 1 }
            end
        end
    end
    if #job.stack == 0 then
        U.jobs[container] = nil
        for index = #U.jobOrder, 1, -1 do if U.jobOrder[index] == container then table.remove(U.jobOrder, index) break end end
    end
    return visited
end

function U.bodyUid(body)
    if body == nil or type(body.getModData) ~= "function" then return nil end
    local data = body:getModData()
    if type(data) ~= "table" then return nil end
    return data.ProjectALifeCorpseOf or data.ProjectALifeUID
end

function U.bodyOwned(body)
    if body == nil or type(body.getModData) ~= "function" then return false end
    local data = body:getModData()
    return type(data) == "table" and (type(data.ProjectALifeCorpseOf) == "string" or type(data.ProjectALifeUID) == "string")
end

function U.square(square, expected)
    if not U.authority() or square == nil then return end
    local loader = ProjectALife.SquareLoad
    local bodies, size
    if loader ~= nil then
        bodies, size = loader.bodies(square)
    elseif type(square.getStaticMovingObjects) == "function" then
        bodies = square:getStaticMovingObjects()
        size = bodies:size()
    end
    if bodies == nil or size <= 0 then return end
    local key = square:getX() .. ":" .. square:getY() .. ":" .. square:getZ()
    local start, count = (U.cursors[key] or 0) % size, math.min(size, U.maximumBodies)
    U.keep(U.cursors, U.cursorOrder, key, (start + count) % size, 128)
    for i = 0, count - 1 do
        local body = bodies:get((start + i) % size)
        if type(instanceof) == "function" and instanceof(body, "IsoDeadBody") and U.bodyOwned(body)
                and (expected == nil or U.bodyUid(body) == expected) then
            U.container(body:getContainer())
            U.metrics.corpses = U.metrics.corpses + 1
        end
    end
end

function U.dead(shell)
    if U.authority() and U.bodyOwned(shell) and type(shell.getInventory) == "function" then U.container(shell:getInventory()) end
end

function U.command(module, command, player, args)
    if module ~= "ProjectALifeItemUses" or command ~= "repairCorpse" or not U.authority()
            or player == nil or type(args) ~= "table" then return end
    for _, key in ipairs({ "x", "y", "z" }) do
        local n = args[key]
        if type(n) ~= "number" or n ~= n or math.abs(n) > 1000000 or n ~= math.floor(n) then return end
    end
    if math.abs(player:getZ() - args.z) > .5 or (player:getX() - args.x)^2 + (player:getY() - args.y)^2 > 16 then
        U.metrics.refused = U.metrics.refused + 1 return
    end
    local now = type(getTimestampMs) == "function" and getTimestampMs() or os.time() * 1000
    if args.bodyUid ~= nil and (type(args.bodyUid) ~= "string" or #args.bodyUid > 128) then return end
    local key = type(player.getOnlineID) == "function" and tostring(player:getOnlineID()) or tostring(player)
    local last = U.senders[key]
    if last ~= nil and now >= last and now - last < 200 then return end
    U.keep(U.senders, U.senderOrder, key, now, 128)
    local cell = type(getCell) == "function" and getCell() or nil
    if cell ~= nil then U.square(cell:getGridSquare(args.x, args.y, args.z), args.bodyUid) end
end

function U.qaLine()
    return "[ALIFE-QA] ItemUses: repaired=" .. U.metrics.repaired .. " corpses=" .. U.metrics.corpses .. " refused=" .. U.metrics.refused
end

function U.noBodies(square)
    local loader = ProjectALife.SquareLoad
    if loader == nil or loader.current ~= square then return false end
    local seen = (U.earlySeen or 0) + 1
    if U.earlyRound ~= loader.round or seen >= 256 then
        U.earlyRound, U.early, seen = loader.round, loader.rowOn("perf26_square_itemuses_early"), 0
    end
    U.earlySeen = seen
    if U.early ~= true then return false end
    local bodies, size = loader.bodies(square)
    return bodies == nil or size <= 0
end

function U.loaded(square)
    if square ~= nil and U.noBodies(square) then return end
    U.square(square)
end

if ProjectALife.SquareLoad ~= nil then
    ProjectALife.SquareLoad.add("ALifeItemUses", U.loaded, { need = "body" })
elseif Events ~= nil and Events.LoadGridsquare ~= nil then
    Events.LoadGridsquare.Add(U.loaded)
end

if Events ~= nil then
    if Events.OnZombieDead ~= nil then Events.OnZombieDead.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnZombieDead:U.dead", U.dead) or U.dead) end
    if Events.OnClientCommand ~= nil then Events.OnClientCommand.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnClientCommand:U.command", U.command) or U.command) end
end
return U
