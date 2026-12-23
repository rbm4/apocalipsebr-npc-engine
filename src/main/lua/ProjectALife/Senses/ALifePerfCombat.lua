require "ProjectALife/Core/ALifeExperiments"
ProjectALife = ProjectALife or {}

if ProjectALife.PerfCombat ~= nil then return ProjectALife.PerfCombat end

local PC = {}
ProjectALife.PerfCombat = PC

PC.data = {
    windowMs = 100,
    cellSize = 16,
    margin = 3,
    losTtlMs = 250,
    losLimit = 4096,
    losSpan = 120,
    retargetPerWindow = 12,
    retargetMaxWaitMs = 500,
    lodTiles = 45,
    lodFactor = 3,
}

PC.rows = {
    board = "perfcombat_board",
    side = "perfcombat_sidefirst",
    target = "perfcombat_targetmemo",
    los = "perfcombat_los",
    squad = "perfcombat_squad",
    sched = "perfcombat_sched",
    lod = "perfcombat_lod",
    chatter = "perfcombat_chatter",
}

PC.on = { board = false, side = false, target = false, los = false, squad = false, sched = false, lod = false, chatter = false }
PC.weak = { __mode = "k" }

function PC.reset()
    PC.metrics = { windows = 0, boards = 0, boardBodies = 0, queries = 0, queryBodies = 0, fullScans = 0,
        targetHits = 0, targetMisses = 0, losHits = 0, losMisses = 0, losFlushes = 0,
        squadBuilds = 0, squadQueries = 0, admitted = 0, deferred = 0, forced = 0, lodSlowed = 0, chatterSkipped = 0 }
    PC.windowAt, PC.stamp = nil, 0
    PC.boardTable = nil
    PC.targetAt = setmetatable({}, PC.weak)
    PC.targetVal = setmetatable({}, PC.weak)
    PC.targetWhy = setmetatable({}, PC.weak)
    PC.losRows, PC.losAt, PC.losCount = {}, nil, 0
    PC.squadTable = nil
    PC.queue = {}
    PC.players = {}
    PC.playerCount = 0
    PC.playerAt = nil
    PC.scratch = {}
end

function PC.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function PC.clocked()
    return type(getTimestampMs) == "function"
end

function PC.refresh(now, force)
    now = tonumber(now) or PC.nowMs()
    local at = PC.windowAt
    if not force and at ~= nil and now >= at and now - at < PC.data.windowMs and PC.clocked() then return PC.stamp end
    PC.windowAt = now
    PC.stamp = PC.stamp + 1
    PC.metrics.windows = PC.metrics.windows + 1
    local lab = ProjectALife.Experiments
    local enabled = lab ~= nil and type(lab.enabled) == "function"
    for key, row in pairs(PC.rows) do
        PC.on[key] = enabled and lab.enabled(row) == true
    end
    return PC.stamp
end

function PC.cellKey(x, y)
    local size = PC.data.cellSize
    return math.floor(x / size) * 2097152 + math.floor(y / size)
end

function PC.place(board, body)
    if body == nil or board.seen[body] then return end
    board.seen[body] = true
    local count = board.count + 1
    board.count = count
    board.bodies[count] = body
    local x, y = nil, nil
    if (type(body) == "table" or type(body) == "userdata") and body.getX ~= nil and body.getY ~= nil then
        x, y = body:getX(), body:getY()
    end
    if type(x) ~= "number" or type(y) ~= "number" or not (x > -1e7 and x < 1e7 and y > -1e7 and y < 1e7) then
        board.loose[#board.loose + 1] = body
        return
    end
    local key = PC.cellKey(x, y)
    local list = board.cells[key]
    if list == nil then
        list = {}
        board.cells[key] = list
        board.keys[#board.keys + 1] = key
    end
    list[#list + 1] = body
end

function PC.fill(board)
    local watchdog = ProjectALife.Watchdog
    local bindings = watchdog ~= nil and watchdog.bindings or nil
    if type(bindings) == "table" then
        for _, binding in pairs(bindings) do
            if binding ~= nil then PC.place(board, binding.shell) end
        end
    end
    local snapshot = board.snap
    local actors = snapshot ~= nil and snapshot.actors or nil
    if type(actors) == "table" then
        for index = 1, #actors do
            local sampled = actors[index]
            if sampled ~= nil then PC.place(board, sampled.body) end
        end
    end
end

function PC.board(now)
    now = tonumber(now) or PC.nowMs()
    local watchdog = ProjectALife.Watchdog
    local order = watchdog ~= nil and watchdog.order or nil
    local orderCount = type(order) == "table" and #order or 0
    local perception = ProjectALife.Perception
    local snapshot = perception ~= nil and perception.zombieSnapshot or nil
    local snapAt = snapshot ~= nil and snapshot.atMs or nil
    local board = PC.boardTable
    if board ~= nil and PC.clocked() and now >= board.atMs and now - board.atMs < PC.data.windowMs
            and board.orderCount == orderCount and board.snap == snapshot and board.snapAt == snapAt then
        return board
    end
    board = { atMs = now, orderCount = orderCount, snap = snapshot, snapAt = snapAt, count = 0,
        bodies = {}, cells = {}, keys = {}, loose = {}, seen = setmetatable({}, PC.weak) }
    local ok = pcall(PC.fill, board)
    if not ok then board.broken = true end
    PC.boardTable = board
    PC.metrics.boards = PC.metrics.boards + 1
    PC.metrics.boardBodies = PC.metrics.boardBodies + board.count
    return board
end

function PC.query(board, ox, oy, range, out)
    local count = 0
    if board.broken then return nil end
    local reach = range + PC.data.margin
    local size = PC.data.cellSize
    local x1, x2 = math.floor((ox - reach) / size), math.floor((ox + reach) / size)
    local y1, y2 = math.floor((oy - reach) / size), math.floor((oy + reach) / size)
    if (x2 - x1 + 1) * (y2 - y1 + 1) >= board.count then
        PC.metrics.fullScans = PC.metrics.fullScans + 1
        for index = 1, board.count do out[index] = board.bodies[index] end
        count = board.count
    else
        local cells = board.cells
        for cx = x1, x2 do
            local base = cx * 2097152
            for cy = y1, y2 do
                local list = cells[base + cy]
                if list ~= nil then
                    for slot = 1, #list do
                        count = count + 1
                        out[count] = list[slot]
                    end
                end
            end
        end
        local loose = board.loose
        for index = 1, #loose do
            count = count + 1
            out[count] = loose[index]
        end
    end
    for index = #out, count + 1, -1 do out[index] = nil end
    PC.metrics.queries = PC.metrics.queries + 1
    PC.metrics.queryBodies = PC.metrics.queryBodies + count
    return count
end

function PC.offerNearby(found, seen, actor, shell, sx, sy, sz, range, stance)
    PC.refresh()
    if not PC.on.board or type(sx) ~= "number" or type(sy) ~= "number" or type(range) ~= "number" then return false end
    local perception = ProjectALife.Perception
    if perception == nil or type(perception.offerNearby) ~= "function" then return false end
    local board = PC.board()
    local list = PC.scratch
    local count = PC.query(board, sx, sy, range, list)
    if count == nil then return false end
    local offer = perception.offerNearby
    if PC.on.side and type(perception.activeActorForShell) == "function" and ProjectALife.Relations ~= nil then
        offer = PC.offerSide
    end
    for index = 1, count do
        offer(found, seen, actor, shell, sx, sy, sz, range, stance, list[index])
        list[index] = nil
    end
    return true
end

function PC.offerSide(found, seen, actor, shell, sx, sy, sz, range, stance, candidate)
    if candidate == nil or candidate == shell or seen[candidate] then return end
    seen[candidate] = true
    local perception = ProjectALife.Perception
    local record = perception.activeActorForShell(candidate)
    if record == nil then return end
    local relations = ProjectALife.Relations
    if stance == nil then
        if not relations.hostile(actor, record) then return end
    elseif relations.status(actor, record) ~= stance then
        return
    end
    local flat = math.huge
    local cx, cy, cz = perception.xyzOf(candidate)
    if sx ~= nil and cx ~= nil then
        local dx, dy, dz = sx - cx, sy - cy, sz - cz
        flat = dx * dx + dy * dy + dz * dz
    end
    if flat > range * range then return end
    local usable
    if PC.on.target then
        usable = PC.targetUsable(candidate, actor)
    else
        usable = perception.alive(candidate) and ProjectALife.TargetPolicy.canAttack(candidate, nil, actor)
    end
    if usable then found[#found + 1] = { body = candidate, actor = record, flat = flat } end
end

function PC.targetCheck(candidate, actor)
    local perception = ProjectALife.Perception
    local policy = ProjectALife.TargetPolicy
    if not perception.alive(candidate) then return false, "dead" end
    local allowed, why = policy.canAttack(candidate, nil, nil)
    if allowed ~= true and why == "target_non_pvp_zone" and actor ~= nil then
        return policy.canAttack(candidate, nil, actor) == true, why
    end
    return allowed == true, why
end

function PC.targetUsable(candidate, actor)
    local kind = type(candidate)
    if kind ~= "table" and kind ~= "userdata" then return false end
    if candidate.isDead == nil or candidate:isDead() == true then return false end
    if candidate.getHealth ~= nil then
        local health = tonumber(candidate:getHealth())
        if health ~= nil and health <= 0 then return false end
    end
    local stamp = PC.refresh()
    if not PC.on.target then return PC.targetCheck(candidate, actor) == true end
    if PC.targetAt[candidate] == stamp then
        PC.metrics.targetHits = PC.metrics.targetHits + 1
        if PC.targetWhy[candidate] == "target_non_pvp_zone" then
            return PC.targetCheck(candidate, actor) == true
        end
        return PC.targetVal[candidate] == true
    end
    PC.metrics.targetMisses = PC.metrics.targetMisses + 1
    local ok, why = PC.targetCheck(candidate, nil)
    PC.targetAt[candidate] = stamp
    PC.targetVal[candidate] = ok == true
    PC.targetWhy[candidate] = why
    if why == "target_non_pvp_zone" and actor ~= nil then return PC.targetCheck(candidate, actor) == true end
    return ok == true
end

function PC.losOpen(now)
    local at = PC.losAt
    if at == nil or now < at or now - at >= PC.data.losTtlMs or PC.losCount >= PC.data.losLimit then
        if at ~= nil then PC.metrics.losFlushes = PC.metrics.losFlushes + 1 end
        PC.losRows, PC.losAt, PC.losCount = {}, now, 0
    end
    return PC.losRows
end

function PC.losKey(x0, y0, z0, x1, y1, z1, mode)
    local floor = math.floor
    x0, y0, z0 = floor(tonumber(x0) or 0), floor(tonumber(y0) or 0), floor(tonumber(z0) or 0)
    x1, y1, z1 = floor(tonumber(x1) or 0), floor(tonumber(y1) or 0), floor(tonumber(z1) or 0)
    if x0 < 0 or y0 < 0 or x0 >= 100000 or y0 >= 100000 or z0 < -16 or z0 > 15 or z1 < -16 or z1 > 15 then return nil end
    local span = PC.data.losSpan
    local dx, dy = x1 - x0, y1 - y0
    if dx < -span or dx > span or dy < -span or dy > span then return nil end
    local row = (x0 * 100000 + y0) * 32 + z0 + 16
    local slot = (((dx + span) * (2 * span + 1) + dy + span) * 32 + z1 + 16) * 8 + (tonumber(mode) or 0)
    return row, slot
end

function PC.losGet(row, slot)
    local rows = PC.losOpen(PC.nowMs())
    local known = rows[row]
    if known == nil then return nil end
    return known[slot]
end

function PC.losPut(row, slot, value)
    local rows = PC.losOpen(PC.nowMs())
    local known = rows[row]
    if known == nil then
        known = {}
        rows[row] = known
    end
    if known[slot] == nil then PC.losCount = PC.losCount + 1 end
    known[slot] = value
end

PC.sightCodes = { blocked = 1, door = 2, clear = 3 }
PC.sightNames = { "blocked", "door", "clear" }

function PC.sightGet(fromX, fromY, fromZ, toX, toY, toZ, curtains)
    PC.refresh()
    if not PC.on.los or not PC.clocked() then return nil, nil, nil end
    local row, slot = PC.losKey(fromX, fromY, fromZ, toX, toY, toZ, curtains == true and 1 or 0)
    if row == nil then return nil, nil, nil end
    local code = PC.losGet(row, slot)
    if code == nil then
        PC.metrics.losMisses = PC.metrics.losMisses + 1
        return nil, row, slot
    end
    PC.metrics.losHits = PC.metrics.losHits + 1
    return PC.sightNames[code], row, slot
end

function PC.sightPut(row, slot, classification)
    if row == nil or classification == nil then return end
    local code = PC.sightCodes[classification]
    if code ~= nil then PC.losPut(row, slot, code) end
end

function PC.boundaryKey(shell, target, forSight)
    if forSight == "melee" and (type(shell.getX) ~= "function" or type(shell.getY) ~= "function"
            or type(shell.getZ) ~= "function" or type(target.getX) ~= "function"
            or type(target.getY) ~= "function" or type(target.getZ) ~= "function") then return nil end
    return PC.losKey(shell:getX(), shell:getY(), shell:getZ(), target:getX(), target:getY(), target:getZ(),
        forSight == "melee" and 3 or 2)
end

function PC.boundary(shell, target, forSight, walk)
    PC.refresh()
    if not PC.on.los or not PC.clocked() or (forSight ~= true and forSight ~= "melee") then return nil end
    local ok, row, slot = pcall(PC.boundaryKey, shell, target, forSight)
    if not ok or row == nil then return nil end
    local known = PC.losGet(row, slot)
    if known ~= nil then
        PC.metrics.losHits = PC.metrics.losHits + 1
        return known == 1
    end
    PC.metrics.losMisses = PC.metrics.losMisses + 1
    local answer = walk(shell, target, forSight) == true
    PC.losPut(row, slot, answer and 1 or 0)
    return answer
end

function PC.squadIndex(now)
    local index = PC.squadTable
    local watchdog = ProjectALife.Watchdog
    local order = watchdog ~= nil and watchdog.order or nil
    local orderCount = type(order) == "table" and #order or 0
    if index ~= nil and PC.clocked() and now >= index.atMs and now - index.atMs < PC.data.windowMs and index.orderCount == orderCount then
        return index
    end
    index = { atMs = now, orderCount = orderCount, groups = {} }
    local registry = ProjectALife.ActorRegistry
    local bindings = watchdog ~= nil and watchdog.bindings or nil
    if registry ~= nil and type(bindings) == "table" then
        local look = registry.peek or registry.read
        for uid, binding in pairs(bindings) do
            local mate = binding ~= nil and look(uid) or nil
            local group = mate ~= nil and type(mate.memory) == "table" and mate.memory.groupId or nil
            if group ~= nil then
                local list = index.groups[group]
                if list == nil then
                    list = {}
                    index.groups[group] = list
                end
                list[#list + 1] = uid
            end
        end
    end
    PC.squadTable = index
    PC.metrics.squadBuilds = PC.metrics.squadBuilds + 1
    return index
end

function PC.groupMembers(groupId)
    local now = PC.nowMs()
    PC.refresh(now)
    if not PC.on.squad or groupId == nil then return nil end
    PC.metrics.squadQueries = PC.metrics.squadQueries + 1
    return PC.squadIndex(now).groups[groupId] or PC.empty
end
PC.empty = {}

function PC.admit(kind, key, now, priority)
    now = tonumber(now) or PC.nowMs()
    PC.refresh(now)
    if not PC.on.sched or key == nil or not PC.clocked() then return true end
    local queue = PC.queue[kind]
    if queue == nil then
        queue = { at = nil, used = 0, waiting = setmetatable({}, PC.weak) }
        PC.queue[kind] = queue
    end
    if queue.at == nil or now < queue.at or now - queue.at >= PC.data.windowMs then
        queue.at, queue.used = now, 0
    end
    local since = queue.waiting[key]
    local budget = PC.data.retargetPerWindow
    if priority == true or queue.used < budget then
        queue.used = queue.used + 1
        queue.waiting[key] = nil
        PC.metrics.admitted = PC.metrics.admitted + 1
        return true
    end
    if since ~= nil and now - since >= PC.data.retargetMaxWaitMs then
        queue.used = queue.used + 1
        queue.waiting[key] = nil
        PC.metrics.forced = PC.metrics.forced + 1
        return true
    end
    if since == nil then queue.waiting[key] = now end
    PC.metrics.deferred = PC.metrics.deferred + 1
    return false
end

function PC.playerSpots(now)
    if PC.playerAt ~= nil and now >= PC.playerAt and now - PC.playerAt < PC.data.windowMs then return PC.playerCount end
    PC.playerAt = now
    local count = 0
    local locator = ProjectALife.PlayerLocator
    local perception = ProjectALife.Perception
    if locator ~= nil and type(locator.list) == "function" then
        local adapter = perception ~= nil and type(perception.adapters) == "table" and perception.adapters.players or nil
        local ok, list = pcall(locator.list, adapter)
        if ok and type(list) == "table" then
            for index = 1, #list do
                local player = list[index]
                if player ~= nil and player.getX ~= nil and player.getY ~= nil then
                    local spot = PC.players[count + 1]
                    if spot == nil then
                        spot = {}
                        PC.players[count + 1] = spot
                    end
                    spot.x, spot.y = player:getX(), player:getY()
                    count = count + 1
                end
            end
        end
    end
    PC.playerCount = count
    return count
end

function PC.retargetDelay(shell, baseMs, now)
    now = tonumber(now) or PC.nowMs()
    PC.refresh(now)
    if not PC.on.lod or not PC.clocked() or shell == nil or shell.getX == nil or shell.getY == nil then return baseMs end
    local count = PC.playerSpots(now)
    if count == 0 then return baseMs end
    local x, y = shell:getX(), shell:getY()
    local limit = PC.data.lodTiles * PC.data.lodTiles
    for index = 1, count do
        local spot = PC.players[index]
        local dx, dy = spot.x - x, spot.y - y
        if dx * dx + dy * dy <= limit then return baseMs end
    end
    PC.metrics.lodSlowed = PC.metrics.lodSlowed + 1
    return baseMs * PC.data.lodFactor
end

function PC.skipChatter()
    PC.refresh()
    if not PC.on.chatter then return false end
    local governor = ProjectALife.LoadGovernor
    if governor == nil or type(governor.shouldSkipOptional) ~= "function" then return false end
    if type(governor.optional) == "table" and governor.optional.combat_chatter == nil then
        governor.optional.combat_chatter = true
    end
    if governor.shouldSkipOptional("combat_chatter") == true then
        PC.metrics.chatterSkipped = PC.metrics.chatterSkipped + 1
        return true
    end
    return false
end

function PC.describe()
    local m = PC.metrics
    return "perfcombat boards=" .. tostring(m.boards) .. " queries=" .. tostring(m.queries)
        .. " perQuery=" .. string.format("%.1f", m.queryBodies / math.max(1, m.queries))
        .. " target=" .. tostring(m.targetHits) .. "/" .. tostring(m.targetMisses)
        .. " los=" .. tostring(m.losHits) .. "/" .. tostring(m.losMisses)
        .. " squad=" .. tostring(m.squadQueries) .. " admit=" .. tostring(m.admitted) .. "/" .. tostring(m.deferred)
        .. "/" .. tostring(m.forced) .. " lod=" .. tostring(m.lodSlowed) .. " chatter=" .. tostring(m.chatterSkipped)
end

PC.reset()

return PC
