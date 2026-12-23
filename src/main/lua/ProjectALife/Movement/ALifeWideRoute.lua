ProjectALife = ProjectALife or {}

local Wide = {
    settings = {
        enabled = true,
        radius = 36,
        nodes = 1800,
        perTick = 40,
        jobs = 6,
        cacheMs = 8000,
        cacheLimit = 48,
        maxPoints = 24,
        jobMs = 6000,
    },
    metrics = { requests = 0, started = 0, found = 0, missed = 0, cached = 0, pending = 0, expanded = 0, timeouts = 0 },
    jobs = {},
    jobCount = 0,
    cache = {},
    cacheCount = 0,
}
ProjectALife.WideRoute = Wide

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local COST = { [0] = 1, [1] = 2, [2] = 4 }

function Wide.reset()
    Wide.jobs, Wide.jobCount = {}, 0
    Wide.cache, Wide.cacheCount = {}, 0
    Wide.metrics = { requests = 0, started = 0, found = 0, missed = 0, cached = 0, pending = 0, expanded = 0, timeouts = 0 }
end

local function heapPush(job, slot, priority)
    local heap, keys = job.heap, job.keys
    local n = #heap + 1
    heap[n], keys[n] = slot, priority
    while n > 1 do
        local parent = math.floor(n / 2)
        if keys[parent] <= keys[n] then break end
        heap[parent], heap[n] = heap[n], heap[parent]
        keys[parent], keys[n] = keys[n], keys[parent]
        n = parent
    end
end

local function heapPop(job)
    local heap, keys = job.heap, job.keys
    local n = #heap
    if n == 0 then return nil end
    local top = heap[1]
    heap[1], keys[1] = heap[n], keys[n]
    heap[n], keys[n] = nil, nil
    n = n - 1
    local at = 1
    while true do
        local left, right, smallest = at * 2, at * 2 + 1, at
        if left <= n and keys[left] < keys[smallest] then smallest = left end
        if right <= n and keys[right] < keys[smallest] then smallest = right end
        if smallest == at then break end
        heap[at], heap[smallest] = heap[smallest], heap[at]
        keys[at], keys[smallest] = keys[smallest], keys[at]
        at = smallest
    end
    return top
end

local function newJob(shell, key, refusedKey, nx, ny, fx, fy, z, climbs, now, gx, gy)
    local radius = Wide.settings.radius
    local width = radius * 2 + 1
    local ox, oy = nx - radius, ny - radius
    local job = { shell = shell, key = key, refusedKey = refusedKey, nx = nx, ny = ny, fx = fx, fy = fy, z = z,
        tx = gx or fx, ty = gy or fy, toGoal = gx ~= nil, climbs = climbs, startedAtMs = now, ox = ox, oy = oy, width = width, expanded = 0,
        heap = {}, keys = {}, cost = {}, parent = {}, kind = {}, closed = {}, squares = {} }
    local cell = getCell()
    local start = cell ~= nil and cell:getGridSquare(nx, ny, z) or nil
    if start == nil then return nil end
    local slot = (nx - ox) * width + (ny - oy)
    job.cost[slot], job.squares[slot], job.kind[slot] = 0, start, 0
    heapPush(job, slot, math.abs(job.tx - nx) + math.abs(job.ty - ny))
    return job
end

local function slotOf(job, x, y)
    return (x - job.ox) * job.width + (y - job.oy)
end

local function finishJob(job, found, now)
    local Traversal = ProjectALife.ObstacleTraversal
    Wide.jobs[job.shell] = nil
    Wide.jobCount = Wide.jobCount - 1
    local route = nil
    if found ~= nil then
        local chain, at = {}, found
        while at ~= nil do
            chain[#chain + 1] = at
            at = job.parent[at]
        end
        local points = {}
        for index = #chain - 1, 1, -1 do
            local slot = chain[index]
            local x = math.floor(slot / job.width) + job.ox
            local y = slot - (x - job.ox) * job.width + job.oy
            points[#points + 1] = { x = x, y = y, kind = job.kind[slot] }
        end
        local last = #points
        local far = points[last]
        local cell = getCell()
        local square = cell ~= nil and far ~= nil and cell:getGridSquare(far.x, far.y, job.z) or nil
        if not job.toGoal and square ~= nil and square.isFree ~= nil and square:isFree(false) ~= true then last = last - 1 end
        route = {}
        for index = 1, last do
            local point, before, after = points[index], points[index - 1], points[index + 1]
            local keep = index == last or before == nil or point.kind ~= 0 or (after ~= nil and after.kind ~= 0)
            if not keep then
                local dx1, dy1 = point.x - before.x, point.y - before.y
                local dx2, dy2 = after.x - point.x, after.y - point.y
                keep = dx1 ~= dx2 or dy1 ~= dy2
            end
            if keep then route[#route + 1] = { x = point.x + 0.5, y = point.y + 0.5, z = job.z } end
        end
        if #route == 0 or #route > Wide.settings.maxPoints then route = nil end
    end
    if route ~= nil then Wide.metrics.found = Wide.metrics.found + 1 else Wide.metrics.missed = Wide.metrics.missed + 1 end
    if Wide.cacheCount >= Wide.settings.cacheLimit then Wide.cache, Wide.cacheCount = {}, 0 end
    Wide.cacheCount = Wide.cacheCount + 1
    Wide.cache[job.key] = { route = route, atMs = now, revision = Traversal ~= nil and Traversal.revision or 0 }
end

local function advance(job, budget, now)
    local Traversal = ProjectALife.ObstacleTraversal
    local cell = getCell()
    if cell == nil or Traversal == nil then return budget, true end
    local radius, limit = Wide.settings.radius, Wide.settings.nodes
    while budget > 0 do
        local slot = heapPop(job)
        if slot == nil then
            finishJob(job, nil, now)
            return budget, true
        end
        if not job.closed[slot] then
            job.closed[slot] = true
            budget = budget - 1
            job.expanded = job.expanded + 1
            Wide.metrics.expanded = Wide.metrics.expanded + 1
            local hx = math.floor(slot / job.width) + job.ox
            local hy = slot - (hx - job.ox) * job.width + job.oy
            if hx == job.tx and hy == job.ty then
                finishJob(job, slot, now)
                return budget, true
            end
            if job.expanded >= limit then
                finishJob(job, nil, now)
                return budget, true
            end
            local here = job.squares[slot]
            for index = 1, 4 do
                local tx, ty = hx + STEPS[index][1], hy + STEPS[index][2]
                local refused = hx == job.nx and hy == job.ny and tx == job.fx and ty == job.fy
                if not refused and math.abs(tx - job.nx) <= radius and math.abs(ty - job.ny) <= radius then
                    local there = cell:getGridSquare(tx, ty, job.z)
                    if there ~= nil then
                        local other = slotOf(job, tx, ty)
                        if not job.closed[other] then
                            local step = Traversal.detourStep(here, there, job.refusedKey, job.climbs, job.shell, now)
                            if step ~= nil and step ~= 2 and not (tx == job.fx and ty == job.fy)
                                    and not Traversal.detourWalkable(there) then
                                step = nil
                            end
                            if step ~= nil then
                                local g = job.cost[slot] + COST[step]
                                if job.cost[other] == nil or g < job.cost[other] then
                                    job.cost[other], job.parent[other], job.squares[other], job.kind[other] = g, slot, there, step
                                    heapPush(job, other, g + math.abs(job.tx - tx) + math.abs(job.ty - ty))
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return budget, false
end

function Wide.tick(budget)
    if Wide.jobCount == 0 then return 0 end
    local now = nowMs()
    local left = tonumber(budget) or Wide.settings.perTick
    if left > Wide.settings.perTick then left = Wide.settings.perTick end
    local start = left
    for shell, job in pairs(Wide.jobs) do
        if left <= 0 then break end
        if now - job.startedAtMs > Wide.settings.jobMs then
            Wide.metrics.timeouts = Wide.metrics.timeouts + 1
            finishJob(job, nil, now)
        else
            left = advance(job, left, now)
        end
    end
    return start - left
end

function Wide.copy(route)
    local out = {}
    for index = 1, #route do
        local point = route[index]
        out[index] = { x = point.x, y = point.y, z = point.z }
    end
    return out
end

function Wide.keyOf(nx, ny, fx, fy, z, climbs, gx, gy)
    return tostring(nx) .. ":" .. tostring(ny) .. ">" .. tostring(fx) .. ":" .. tostring(fy) .. ":" .. tostring(z)
        .. (climbs and "+" or "-") .. (gx ~= nil and ("@" .. tostring(gx) .. ":" .. tostring(gy)) or "")
end

function Wide.peek(shell, key, now)
    if not Wide.settings.enabled then return nil end
    now = tonumber(now) or nowMs()
    local job = Wide.jobs[shell]
    if job ~= nil and job.key == key then return "pending" end
    local cached = Wide.cache[key]
    local Traversal = ProjectALife.ObstacleTraversal
    if cached ~= nil and now >= cached.atMs and now - cached.atMs < Wide.settings.cacheMs then
        Wide.metrics.cached = Wide.metrics.cached + 1
        if cached.route == nil then return "ready", nil end
        return "ready", Wide.copy(cached.route)
    end
    return nil
end

function Wide.request(shell, edgeKey, refusedKey, nx, ny, fx, fy, z, climbs, now, gx, gy)
    if not Wide.settings.enabled or shell == nil or type(getCell) ~= "function" then return nil, "none" end
    now = tonumber(now) or nowMs()
    local Traversal = ProjectALife.ObstacleTraversal
    local key = Wide.keyOf(nx, ny, fx, fy, z, climbs, gx, gy)
    Wide.metrics.requests = Wide.metrics.requests + 1
    local cached = Wide.cache[key]
    if cached ~= nil then
        if now >= cached.atMs and now - cached.atMs < Wide.settings.cacheMs then
            Wide.metrics.cached = Wide.metrics.cached + 1
            if cached.route == nil then return nil, "none" end
            return Wide.copy(cached.route), "ready"
        end
        Wide.cache[key] = nil
    end
    local job = Wide.jobs[shell]
    if job ~= nil then
        if job.key == key then
            Wide.metrics.pending = Wide.metrics.pending + 1
            return nil, "pending"
        end
        Wide.jobs[shell] = nil
        Wide.jobCount = Wide.jobCount - 1
    end
    if Wide.jobCount >= Wide.settings.jobs then
        Wide.metrics.pending = Wide.metrics.pending + 1
        return nil, "pending"
    end
    job = newJob(shell, key, refusedKey, nx, ny, fx, fy, z, climbs, now, gx, gy)
    if job == nil then return nil, "none" end
    Wide.jobs[shell] = job
    Wide.jobCount = Wide.jobCount + 1
    Wide.metrics.started = Wide.metrics.started + 1
    return nil, "pending"
end

function Wide.forget(shell)
    if shell ~= nil and Wide.jobs[shell] ~= nil then
        Wide.jobs[shell] = nil
        Wide.jobCount = Wide.jobCount - 1
    end
end

return Wide
