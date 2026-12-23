require "ProjectALife/Core/ALifeSquareLoad"
ProjectALife = ProjectALife or {}
local F = { settings = { minBuildingDistance = 4, fuelMinutes = 600, maxTracked = 256, sweepCount = 16,
    maxObjectsPerSquare = 64, sweepBudgetMs = 6 },
    metrics = { refused = 0, repaired = 0, expired = 0, removed = 0, playerSkipped = 0 }, cursor = 1 }
ProjectALife.FireSafety = F

function F.authority()
    return not (type(isClient) == "function" and isClient() == true)
end

function F.hours()
    local time = type(getGameTime) == "function" and getGameTime() or nil
    return time ~= nil and tonumber(time:getWorldAgeHours()) or 0
end

function F.store()
    if F.saved == nil then
        F.saved = ModData ~= nil and type(ModData.getOrCreate) == "function"
            and ModData.getOrCreate("ProjectALife.FireSafety.v1") or {}
        F.saved.order = F.saved.order or {}
        F.saved.entries = F.saved.entries or {}
    end
    return F.saved
end

function F.square(x, y, z)
    local cell = type(getCell) == "function" and getCell() or nil
    return cell ~= nil and cell:getGridSquare(x, y, z) or nil
end

function F.owner(fire)
    local iso = fire ~= nil and fire:getIsoObject() or nil
    local data = iso ~= nil and iso:getModData() or nil
    if type(data) ~= "table" then return nil end
    return data.ProjectALifeFireOwner or data.ProjectALifeSiteId
end

function F.ground(square)
    local floor = square ~= nil and square:getFloor() or nil
    local sprite = floor ~= nil and floor:getSprite() or nil
    local name = sprite ~= nil and sprite:getName() or ""
    if string.sub(name, 1, 13) == "blends_street" then return true end
    local props = sprite ~= nil and type(sprite.getProperties) == "function" and sprite:getProperties() or nil
    local material = props ~= nil and tostring(props:get("FloorMaterial") or ""):lower() or ""
    return material == "concrete" or material == "stone" or material == "sand" or material == "gravel" or material == "dirt"
end

function F.allowed(square)
    if square == nil then return false, "unloaded" end
    if square:isOutside() ~= true or square:getBuilding() ~= nil then return false, "indoor" end
    if not F.ground(square) then return false, "flammable_or_unknown_floor" end
    local x, y, z, distance = square:getX(), square:getY(), square:getZ(), F.settings.minBuildingDistance
    for dx = -distance, distance do
        for dy = -distance, distance do
            local near = F.square(x + dx, y + dy, z)
            if near == nil then return false, "safety_area_unloaded" end
            if near:getBuilding() ~= nil or near:isOutside() ~= true then return false, "near_building" end
            local objects, floor = near:getObjects(), near:getFloor()
            if objects:size() > F.settings.maxObjectsPerSquare then return false, "cluttered" end
            for i = 0, objects:size() - 1 do
                local object = objects:get(i)
                if object ~= floor and not (type(object.getName) == "function" and object:getName() == "Campfire") then
                    return false, "near_object"
                end
            end
        end
    end
    return true
end

function F.key(owner, square)
    return tostring(owner) .. "@" .. square:getX() .. ":" .. square:getY() .. ":" .. square:getZ()
end

function F.claim(fire, owner, square)
    if not F.authority() or owner == nil then return false end
    local data, store = fire:getIsoObject():getModData(), F.store()
    local key = F.key(owner, square)
    local entry = store.entries[key]
    if entry == nil then
        if #store.order >= F.settings.maxTracked then return false end
        entry = { x = square:getX(), y = square:getY(), z = square:getZ(), owner = tostring(owner),
            untilHours = tonumber(data.ProjectALifeFireUntilHours) or F.hours() + F.settings.fuelMinutes / 60 }
        store.entries[key], store.order[#store.order + 1] = entry, key
    end
    if F.known ~= nil then
        F.known[F.knownKey(entry.x, entry.y, entry.z)] = true
        if F.knownPtsFor == F.known then F.addPoint(F.knownPts, entry.x, entry.y) end
    end
    data.ProjectALifeFireOwner, data.ProjectALifeFireUntilHours = tostring(owner), entry.untilHours
    return F.hours() < entry.untilHours
end

function F.available(owner, square)
    local store = F.store()
    local entry = store.entries[F.key(owner, square)]
    if entry ~= nil then return F.hours() < entry.untilHours end
    return #store.order < F.settings.maxTracked
end

function F.release(owner)
    if not F.authority() or type(owner) ~= "string" or string.sub(owner, 1, 5) ~= "camp:" then return end
    local store = F.store()
    for i = #store.order, 1, -1 do
        local key = store.order[i]
        if store.entries[key] ~= nil and store.entries[key].owner == owner then
            store.entries[key] = nil
            table.remove(store.order, i)
        end
    end
end

function F.remove(fire, system, reason)
    if not F.authority() or F.owner(fire) == nil then F.metrics.playerSkipped = F.metrics.playerSkipped + 1 return false end
    local owner, square = F.owner(fire), fire:getIsoObject():getSquare()
    fire:putOut()
    system:removeCampfire(fire)
    local camps = ProjectALife.Campfires
    local held = camps ~= nil and camps.active[owner] or nil
    if held ~= nil and held.x == square:getX() and held.y == square:getY() and held.z == square:getZ() then camps.active[owner] = nil end
    local entry = F.store().entries[F.key(owner, square)]
    if entry ~= nil then entry.untilHours = math.min(entry.untilHours, F.hours()) end
    F.metrics.removed = F.metrics.removed + 1
    if reason == "expired" then F.metrics.expired = F.metrics.expired + 1
    else F.metrics.repaired = F.metrics.repaired + 1 end
    return true
end

F.knownRefreshMs = 60000
F.walked = 0
F.nearTiles = 12
F.maxWatched = 48
F.noPoints = {}
F.fastSkipped = 0

function F.addPoint(points, x, y)
    local at = #points
    points[at + 1] = tonumber(x) or 0
    points[at + 2] = tonumber(y) or 0
end

function F.knownKey(x, y, z)
    local fx, fy, fz = math.floor(x), math.floor(y), math.floor(z)
    if F.numericKeys == true and fx >= 0 and fx < 1048576 and fy >= 0 and fy < 1048576 and fz >= -32 and fz < 32 then
        return (fx * 1048576.0 + fy) * 64.0 + fz + 32
    end
    return fx .. ":" .. fy .. ":" .. fz
end

function F.refreshKnown(now)
    local lab = ProjectALife.Experiments
    F.numericKeys = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perff_firesafety_key") == true
    local known = {}
    local points = {}
    local store = F.store()
    for _, entry in pairs(store.entries) do
        if type(entry) == "table" and entry.x ~= nil then
            known[F.knownKey(entry.x, entry.y, entry.z)] = true
            F.addPoint(points, entry.x, entry.y)
        end
    end
    local camps = ProjectALife.Campfires
    if camps ~= nil and type(camps.active) == "table" then
        for _, entry in pairs(camps.active) do
            if type(entry) == "table" and entry.x ~= nil then
                known[F.knownKey(entry.x, entry.y, entry.z)] = true
                F.addPoint(points, entry.x, entry.y)
            end
        end
    end
    F.known, F.knownAt = known, now
    F.knownPts, F.knownPtsFor = points, known
    return known
end

function F.perfaOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perfa_firesafety") == true
end

function F.mayHoldFire(square)
    local now = type(getTimestampMs) == "function" and getTimestampMs() or 0
    local known = F.known
    if known == nil or F.knownAt == nil or now - F.knownAt >= F.knownRefreshMs or now < F.knownAt then
        known = F.refreshKnown(now)
    end
    return known[F.knownKey(square:getX(), square:getY(), square:getZ())] == true
end

function F.inspect(square)
    if not F.authority() or square == nil then return end
    local system = type(SCampfireSystem) == "table" and SCampfireSystem.instance or nil
    local fire = system ~= nil and system:getLuaObjectOnSquare(square) or nil
    local quick = fire == nil and F.perfaOn() and not F.mayHoldFire(square)
    if quick then return end
    if fire == nil and system ~= nil and type(system.loadIsoObject) == "function" then
        local objects = square:getObjects()
        for i = 0, math.min(objects:size(), 64) - 1 do
            local iso = objects:get(i)
            F.walked = F.walked + 1
            local nameOf = iso.getName
            if type(nameOf) == "function" and nameOf(iso) == "Campfire" and type(iso.getModData) == "function" then
                local data = iso:getModData()
                if type(data) == "table" and (data.ProjectALifeFireOwner ~= nil or data.ProjectALifeSiteId ~= nil) then
                    system:loadIsoObject(iso)
                    fire = system:getLuaObjectOnSquare(square)
                    break
                end
            end
        end
    end
    local camps = ProjectALife.Campfires
    if fire == nil or F.owner(fire) == nil then
        if camps ~= nil and type(camps.forgetUnproven) == "function" then camps.forgetUnproven(square) end
        return
    end
    local owner = F.owner(fire)
    if owner == nil then return end
    if not F.allowed(square) then F.remove(fire, system, "unsafe") return end
    if fire.isLit ~= true and (tonumber(fire.fuelAmt) or 0) <= 0 then F.remove(fire, system, "expired") return end
    if not F.claim(fire, owner, square) then F.remove(fire, system, "expired") end
end

function F.minute()
    if not F.authority() then return end
    local store = F.store()
    local began = type(getTimestampMs) == "function" and getTimestampMs() or 0
    for index = 1, math.min(F.settings.sweepCount, #store.order) do
        if index > 1 and type(getTimestampMs) == "function" and getTimestampMs() - began >= F.settings.sweepBudgetMs then return end
        if #store.order == 0 then break end
        if F.cursor > #store.order then F.cursor = 1 end
        local index, key = F.cursor, store.order[F.cursor]
        local entry = store.entries[key]
        F.cursor = F.cursor + 1
        if entry ~= nil then
            local square = F.square(entry.x, entry.y, entry.z)
            if square ~= nil then F.inspect(square) end
            if F.hours() - entry.untilHours >= 24 then
                store.entries[key] = nil
                table.remove(store.order, index)
                F.cursor = index
            end
        end
    end
end

function F.qaLine()
    return "[ALIFE-QA] FireSafety: repaired=" .. F.metrics.repaired .. " expired=" .. F.metrics.expired
        .. " removed=" .. F.metrics.removed .. " refused=" .. F.metrics.refused
        .. " legacyUnproven=" .. tostring(ProjectALife.Campfires ~= nil and ProjectALife.Campfires.metrics.legacyUnproven or 0)
end

F.sampleEvery = 8
F.quietCalls = 0

function F.countedInspect(runtime, square)
    local name = "fire_safety_load"
    local features, lock, governor = ProjectALife.Features, ProjectALife.CleanupLock, ProjectALife.LoadGovernor
    if features ~= nil and type(features.subsystemOff) == "function" and features.subsystemOff(name) then return 0 end
    if lock ~= nil and type(lock.skips) == "function" and lock.skips(name) then return 0 end
    if governor ~= nil and type(governor.shouldSkipOptional) == "function" and governor.shouldSkipOptional(name) then return 0 end
    local ok, err = pcall(F.inspect, square)
    if not ok then return runtime.measureEvent(name, function() error(err, 0) end) end
    local metrics = runtime.metrics
    if type(metrics) == "table" then
        local rows = metrics.subsystems or {}
        metrics.subsystems = rows
        local timing = rows[name] or { calls = 0, totalMs = 0, maximumMs = 0 }
        rows[name] = timing
        timing.calls = timing.calls + 1
    end
    return 0
end

function F.within(list, x, y, reach)
    if x == nil or y == nil then return true end
    for index = 1, #list, 2 do
        local dx, dy = list[index] - x, list[index + 1] - y
        if dx <= reach and dx >= -reach and dy <= reach and dy >= -reach then return true end
    end
    return false
end

function F.watchPoints(loader)
    if loader.rowOn("perf26_square_round_reuse") then
        local obj = F.fastObj or {}
        for index = #obj, 1, -1 do obj[index] = nil end
        F.fastBase, F.fastObj = F.noPoints, obj
    else
        F.fastBase, F.fastObj = {}, {}
    end
    if not F.authority() then return true end
    if not F.perfaOn() then return false end
    local now = loader.stamp
    local known = F.known
    if known == nil or F.knownAt == nil or now - F.knownAt >= F.knownRefreshMs or now < F.knownAt then
        known = F.refreshKnown(now)
    end
    if F.knownPtsFor ~= known then return false end
    F.fastBase = F.knownPts
    local system = type(SCampfireSystem) == "table" and SCampfireSystem.instance or nil
    if system == nil then return true end
    if type(system.getLuaObjectCount) ~= "function" or type(system.getLuaObjectByIndex) ~= "function" then return false end
    local total = system:getLuaObjectCount()
    if type(total) ~= "number" or total > F.maxWatched then return false end
    for index = 1, total do
        local object = system:getLuaObjectByIndex(index)
        if type(object) ~= "table" or type(object.x) ~= "number" or type(object.y) ~= "number" then return false end
        F.addPoint(F.fastObj, object.x, object.y)
    end
    return true
end

function F.fastSkip(square)
    local loader = ProjectALife.SquareLoad
    if loader == nil or loader.fast ~= true or loader.chunk == nil then return false end
    if F.fastRound ~= loader.round then
        F.fastRound, F.fastChunk = loader.round, nil
        F.fastOn = loader.rowOn("perfh_firesafety_chunk") and F.watchPoints(loader) == true
    end
    if F.fastOn ~= true then return false end
    local chunk = loader.chunk
    if F.fastChunk ~= chunk then
        local x, y = loader.chunkPos(square)
        F.fastChunk = chunk
        F.fastNear = x == nil or F.within(F.fastBase, x, y, F.nearTiles) or F.within(F.fastObj, x, y, F.nearTiles)
    end
    if F.fastNear == true then return false end
    F.fastSkipped = F.fastSkipped + 1
    return true
end

function F.onSquare(square)
    if F.fastSkip(square) then
        local loader = ProjectALife.SquareLoad
        if loader.gated == true then return loader.SKIP_CHUNK end
        return 0
    end
    local runtime = ProjectALife.Runtime
    if runtime ~= nil and type(runtime.measureEvent) == "function" then
        if F.quietOn == true and F.quietCalls + 1 < F.sampleEvery then
            F.quietCalls = F.quietCalls + 1
            return F.countedInspect(runtime, square)
        end
        F.quietCalls = 0
        local lab = ProjectALife.Experiments
        F.quietOn = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf2_square_measure") == true
        return runtime.measureEvent("fire_safety_load", F.inspect, square)
    end
    return F.inspect(square)
end

function F.onMinute()
    local runtime = ProjectALife.Runtime
    if runtime ~= nil and type(runtime.measureEvent) == "function" then return runtime.measureEvent("fire_safety", F.minute) end
    return F.minute()
end

if ProjectALife.SquareLoad ~= nil then
    ProjectALife.SquareLoad.add("ALifeFireSafety", F.onSquare)
elseif Events ~= nil and Events.LoadGridsquare ~= nil then
    Events.LoadGridsquare.Add(F.onSquare)
end

if Events ~= nil then
    if Events.EveryOneMinute ~= nil then Events.EveryOneMinute.Add(F.onMinute) end
end
return F
