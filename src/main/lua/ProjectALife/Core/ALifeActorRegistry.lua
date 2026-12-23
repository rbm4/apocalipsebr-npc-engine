ProjectALife = ProjectALife or {}
require "ProjectALife/Records/ALifeNames"

local Registry = {
    records = {},
    order = {},
    operations = {},
    operationOrder = {},
    maximumOperations = 2048,
    maximumDeadRecords = 256,
    noSpawnZones = {},
    worldState = {},
    zoneSequence = 0,
    sequence = 0,
    adapters = {},

    persistMemo = {},
    operationEpoch = 0,
    operationMemo = nil,
    metrics = { persistCopies = 0, viewReads = 0, lazyCopies = 0 },
}
ProjectALife.ActorRegistry = Registry

local LIFECYCLES = {
    dormant = true,
    spawning = true,
    active = true,
    dead = true,
}

local copyShallow
copyShallow = function(value, depth, budget)
    if budget ~= nil then
        budget.n = budget.n + 1
        if budget.n > 250000 then error("actor_record_cycle") end
    end
    local result = {}
    for key, entry in pairs(value) do
        if type(key) == "table" then
            if depth >= 32 then error("actor_record_cycle") end
            key = copyShallow(key, depth + 1, budget)
        end
        if type(entry) == "table" then
            if depth >= 32 then error("actor_record_cycle") end
            entry = copyShallow(entry, depth + 1, budget)
        end
        result[key] = entry
    end
    return result
end

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    if seen == nil then
        local lab = ProjectALife.Experiments
        if lab ~= nil and lab.enabled("perferr_registry_copy") == true then
            return copyShallow(value, 0, lab.enabled("audfix_a10_copy_budget") == true and { n = 0 } or nil)
        end
    end
    seen = seen or {}
    if seen[value] then error("actor_record_cycle") end
    seen[value] = true
    local result = {}

    for key, entry in pairs(value) do
        if type(key) == "table" then key = copy(key, seen) end
        if type(entry) == "table" then entry = copy(entry, seen) end
        result[key] = entry
    end
    seen[value] = nil
    return result
end

local function adminPersistent(record)
    local memory = type(record) == "table" and record.memory or nil
    local admin = type(memory) == "table" and memory.admin or nil
    return type(admin) == "table" and admin.persistent == true
end

local function finite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

local function validPosition(position)
    return type(position) == "table" and finite(position.x)
        and finite(position.y) and finite(position.z)
end

local function validRecord(record)
    if type(record) == "table" and record.memory ~= nil then Registry.sealView(record.memory) end
    return type(record) == "table" and type(record.uid) == "string"
        and #record.uid > 0 and #record.uid <= 64
        and type(record.revision) == "number" and record.revision >= 1
        and record.revision == math.floor(record.revision)
        and type(record.generation) == "number" and record.generation >= 0
        and record.generation == math.floor(record.generation)
        and LIFECYCLES[record.lifecycle] == true
        and type(record.profileId) == "string" and #record.profileId > 0
        and type(record.factionId) == "string" and #record.factionId > 0
        and validPosition(record.worldPosition)
end

local function snapshot()
    local records = {}
    for _, uid in ipairs(Registry.order) do records[#records + 1] = copy(Registry.records[uid]) end
    return {
        records = records,
        operations = copy(Registry.operations),
        operationOrder = copy(Registry.operationOrder),
        noSpawnZones = copy(Registry.noSpawnZones),
        worldState = copy(Registry.worldState),
        zoneSequence = Registry.zoneSequence,
        sequence = Registry.sequence,
    }
end

function Registry.worldSnapshot()
    local world = Registry.worldState
    local memo = Registry.worldMemo
    if memo == nil or memo.source ~= world then
        memo = { source = world, live = {}, saved = {} }
        Registry.worldMemo = memo
    end
    local live, saved = memo.live, memo.saved
    local result = {}
    for key, value in pairs(world) do
        if type(value) == "table" then
            local kept = saved[key]
            if kept == nil or live[key] ~= value then
                kept = copy(value)
                live[key], saved[key] = value, kept
            end
            result[key] = kept
        else
            result[key] = value
        end
    end
    local gone
    for key in pairs(live) do
        if world[key] == nil then
            gone = gone or {}
            gone[#gone + 1] = key
        end
    end
    if gone ~= nil then
        for _, key in ipairs(gone) do live[key], saved[key] = nil, nil end
    end
    return result
end

function Registry.persistSnapshot()
    local previous = Registry.persistMemo or {}
    local memo, records, copies = {}, {}, 0
    for _, uid in ipairs(Registry.order) do
        local live = Registry.records[uid]
        local saved = live
        if type(live) == "table" then
            saved = previous[live]
            if saved == nil then
                saved = copy(live)
                copies = copies + 1
            end
            memo[live] = saved
        end
        records[#records + 1] = saved
    end
    local history = Registry.operationMemo
    if history == nil or history.epoch ~= Registry.operationEpoch
            or history.source ~= Registry.operations or history.sourceOrder ~= Registry.operationOrder then
        local oldMemo = history and history.memo or {}
        history = { epoch = Registry.operationEpoch, source = Registry.operations,
            sourceOrder = Registry.operationOrder, operations = {}, order = copy(Registry.operationOrder), memo = {} }
        for operationId, operation in pairs(Registry.operations) do
            local saved = operation
            if type(operation) == "table" then
                saved = oldMemo[operation]
                if saved == nil then
                    saved = copy(operation)
                    copies = copies + 1
                end
                history.memo[operation] = saved
            end
            if type(operationId) == "table" then operationId = copy(operationId) end
            history.operations[operationId] = saved
        end
        Registry.operationMemo = history
    end
    local result = {
        records = records,
        operations = history.operations,
        operationOrder = history.order,
        noSpawnZones = copy(Registry.noSpawnZones),
        worldState = Registry.worldSnapshot(),
        zoneSequence = Registry.zoneSequence,
        sequence = Registry.sequence,
    }
    Registry.persistMemo = memo
    if type(Registry.metrics) ~= "table" then Registry.metrics = {} end
    Registry.metrics.persistCopies = copies
    return result
end

local function persist()
    if type(Registry.adapters.persist) ~= "function" then return true end
    if Registry.held == true then
        if (Registry.freeWrites or 0) > 0 then
            Registry.freeWrites = Registry.freeWrites - 1
        else
            Registry.owed = true
            Registry.deferredWrites = (Registry.deferredWrites or 0) + 1
            return true
        end
    end
    local ok, result = pcall(Registry.adapters.persist, Registry.persistSnapshot(), true)
    local saved = ok and result == true
    if saved then Registry.owed = false end
    return saved
end

-- after `free` writes, further writes wait for release(); the caller releases in the same call
function Registry.hold(free)
    Registry.held, Registry.freeWrites = true, math.max(0, math.floor(tonumber(free) or 0))
end

function Registry.release()
    Registry.held, Registry.freeWrites = false, 0
    if Registry.owed ~= true then return true end
    return persist()
end

local function emit(category, fields)
    if type(Registry.adapters.emit) == "function" then Registry.adapters.emit(category, fields) end
end

local function newUid()
    Registry.sequence = Registry.sequence + 1
    if type(Registry.adapters.newUid) == "function" then
        return Registry.adapters.newUid(Registry.sequence)
    end
    local now = type(Registry.adapters.nowMs) == "function" and Registry.adapters.nowMs()
        or (type(getTimestampMs) == "function" and getTimestampMs())
        or math.floor(os.time() * 1000)
    return "palife:" .. tostring(now) .. ":" .. tostring(Registry.sequence)
end

function Registry.configure(adapters)
    Registry.adapters = adapters or {}
end

function Registry.reset()
    Registry.records = {}
    Registry.order = {}
    Registry.operations = {}
    Registry.operationOrder = {}
    Registry.noSpawnZones = {}
    Registry.worldState = {}
    Registry.worldMemo = nil
    Registry.zoneSequence = 0
    Registry.sequence = 0
    Registry.persistMemo = {}
    Registry.operationEpoch = 0
    Registry.operationMemo = nil
    Registry.held, Registry.owed, Registry.freeWrites, Registry.deferredWrites = false, false, 0, 0
    Registry.metrics = { persistCopies = 0 }
end

function Registry.snapshot()
    return snapshot()
end

Registry.retiredModeIds = { roadblock = "blockade" }
Registry.retiredModeFields = { "stance", "adminMode", "behavior", "program", "encounter" }

function Registry.renameRetiredModes(record)
    local memory = type(record) == "table" and record.memory or nil
    if type(memory) ~= "table" then return false end
    local renamed = false
    for _, field in ipairs(Registry.retiredModeFields) do
        local value = memory[field]
        local current = type(value) == "string" and Registry.retiredModeIds[value] or nil
        if current ~= nil then
            memory[field] = current
            renamed = true
        end
    end
    local camp = type(memory.nightCampRestore) == "table" and memory.nightCampRestore or nil
    local kept = camp ~= nil and type(camp.stance) == "string" and Registry.retiredModeIds[camp.stance] or nil
    if kept ~= nil then
        camp.stance = kept
        renamed = true
    end
    return renamed
end

function Registry.nameRecord(record)
    local names = ProjectALife.Names
    if names == nil or type(names.assign) ~= "function" then return nil end
    local ok, name = pcall(names.assign, record, Registry.records)
    return ok and name or nil
end

function Registry.lookRecord(record)
    local look = ProjectALife.Appearance
    if look == nil or type(look.stamp) ~= "function" then return false end
    local ok, stamped = pcall(look.stamp, record)
    return ok and stamped == true
end

function Registry.nameUnnamed()
    local names = ProjectALife.Names
    if names == nil or type(names.backfill) ~= "function" then return 0 end
    local ok, count = pcall(names.backfill, Registry.order, Registry.records)
    return ok and count or 0
end

function Registry.skipOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("restore_skip_bad") == true
end

function Registry.skipNote(skips, index, reason)
    skips.count = skips.count + 1
    if skips.first == nil then skips.first = tostring(index) .. " " .. tostring(reason) end
end

function Registry.restore(saved, validateActor)
    Registry.residentLog = { count = 0, keys = 0, kinds = {}, last = {} }
    if saved == nil then
        Registry.reset()
        return true, 0
    end
    if type(saved) ~= "table" or type(saved.records) ~= "table"
            or type(saved.operations) ~= "table" then
        return false, "actor_snapshot_invalid"
    end

    local records, order = {}, {}
    local normalized, unknownActors = 0, 0
    local skipping, skips = Registry.skipOn(), { count = 0 }
    for index, stored in ipairs(saved.records) do
        local bad, record = nil, nil
        if not validRecord(stored) then
            if not skipping then return false, "actor_snapshot_record_invalid:" .. tostring(index) end
            bad = "record_invalid"
        else
            record = copy(stored)
            Registry.renameRetiredModes(record)
            if record.lifecycle == "active" or record.lifecycle == "spawning" then
                record.lifecycle = "dormant"
                record.activity = "idle"
                record.intent = "hold"
                record.revision = record.revision + 1
                normalized = normalized + 1
            end
            if not validRecord(record) or records[record.uid] ~= nil then
                if not skipping then return false, "actor_snapshot_record_invalid:" .. tostring(index) end
                bad = records[record.uid] ~= nil and "duplicate_uid" or "record_invalid"
            end
        end
        if bad ~= nil then
            normalized = normalized + 1
            Registry.skipNote(skips, index, bad)
            pcall(Registry.noteResident, "load_dropped", record or stored, bad)
        else
            local accepted = true
            local wasProfile, wasFaction = record.profileId, record.factionId
            if type(validateActor) == "function" then
                local ok, result = pcall(validateActor, record)
                accepted = ok and result == true
            end
            if accepted then
                records[record.uid] = record
                order[#order + 1] = record.uid
                if record.profileId ~= wasProfile or record.factionId ~= wasFaction then
                    pcall(Registry.noteResident, "load_rehomed", record, tostring(wasFaction) .. "/" .. tostring(wasProfile))
                end
            else
                normalized = normalized + 1
                unknownActors = unknownActors + 1
                pcall(Registry.noteResident, "load_dropped", record, tostring(wasFaction) .. "/" .. tostring(wasProfile))
            end
        end
    end

    local deadCount = 0
    for _, uid in ipairs(order) do
        if records[uid].lifecycle == "dead" then deadCount = deadCount + 1 end
    end
    local deadExcess = math.max(0, deadCount - Registry.maximumDeadRecords)
    if deadExcess > 0 then
        local retained = {}
        for _, uid in ipairs(order) do
            if deadExcess > 0 and records[uid].lifecycle == "dead"
                    and not adminPersistent(records[uid]) then
                records[uid] = nil
                deadExcess = deadExcess - 1
                normalized = normalized + 1
            else
                retained[#retained + 1] = uid
            end
        end
        order = retained
    end

    local operations, operationOrder = {}, {}
    for operationId, operation in pairs(saved.operations) do
        local badOperation = type(operationId) ~= "string" or #operationId < 1
                or type(operation) ~= "table" or type(operation.fingerprint) ~= "string"
                or type(operation.uid) ~= "string"
        if badOperation and not skipping then
            return false, "actor_snapshot_operation_invalid:" .. tostring(operationId)
        end
        if badOperation then
            normalized = normalized + 1
            Registry.skipNote(skips, tostring(operationId), "operation_invalid")
        elseif records[operation.uid] ~= nil then
            operations[operationId] = copy(operation)
        else
            normalized = normalized + 1
        end
    end

    if type(saved.operationOrder) == "table" then
        for _, operationId in ipairs(saved.operationOrder) do
            if operations[operationId] ~= nil then operationOrder[#operationOrder + 1] = operationId end
        end
    end
    if #operationOrder == 0 then
        for operationId in pairs(operations) do operationOrder[#operationOrder + 1] = operationId end
        table.sort(operationOrder)
    end
    while #operationOrder > Registry.maximumOperations do
        operations[table.remove(operationOrder, 1)] = nil
        normalized = normalized + 1
    end

    local noSpawnZones = {}
    for index, stored in ipairs(type(saved.noSpawnZones) == "table" and saved.noSpawnZones or {}) do
        local zone = copy(stored)
        local badZone = type(zone) ~= "table" or type(zone.id) ~= "string" or not finite(tonumber(zone.x))
                or not finite(tonumber(zone.y)) or not finite(tonumber(zone.z))
                or not finite(tonumber(zone.radius)) or tonumber(zone.radius) < 1
        if badZone and not skipping then
            return false, "actor_snapshot_zone_invalid:" .. tostring(index)
        end
        if badZone then
            normalized = normalized + 1
            Registry.skipNote(skips, index, "zone_invalid")
        else
            zone.x, zone.y, zone.z = tonumber(zone.x), tonumber(zone.y), tonumber(zone.z)
            zone.radius = math.min(200, tonumber(zone.radius))
            noSpawnZones[#noSpawnZones + 1] = zone
        end
    end

    local sequence = tonumber(saved.sequence) or 0
    if sequence < 0 or sequence ~= math.floor(sequence) then
        return false, "actor_snapshot_sequence_invalid"
    end
    Registry.records = records
    Registry.order = order
    Registry.operations = operations
    Registry.operationOrder = operationOrder
    Registry.noSpawnZones = noSpawnZones
    Registry.worldState = type(saved.worldState) == "table" and copy(saved.worldState) or {}
    Registry.zoneSequence = math.max(0, math.floor(tonumber(saved.zoneSequence) or 0))
    Registry.sequence = sequence
    Registry.nameUnnamed()
    local migration = { unknownActors = unknownActors }
    if skips.count > 0 then
        migration.skippedBad = skips.count
        if type(print) == "function" then
            print("[ALIFE-REHYDRATE] restore skipped " .. tostring(skips.count) .. " (first: " .. tostring(skips.first) .. ")")
        end
    end
    return true, normalized, migration
end

local function removeOperation(operationId)
    Registry.operationEpoch = Registry.operationEpoch + 1
    Registry.operations[operationId] = nil
    for index, candidate in ipairs(Registry.operationOrder) do
        if candidate == operationId then table.remove(Registry.operationOrder, index); break end
    end
end

local function recordOperation(operationId, operation)
    Registry.operationEpoch = Registry.operationEpoch + 1
    Registry.operations[operationId] = operation
    Registry.operationOrder[#Registry.operationOrder + 1] = operationId
    while #Registry.operationOrder > Registry.maximumOperations do
        Registry.operations[table.remove(Registry.operationOrder, 1)] = nil
    end
end

function Registry.pruneDead(maximumToKeep)
    local maximum = math.max(0, math.floor(
        tonumber(maximumToKeep) or Registry.maximumDeadRecords))
    local deadCount = 0
    for _, uid in ipairs(Registry.order) do
        if Registry.records[uid].lifecycle == "dead" then deadCount = deadCount + 1 end
    end
    local excess = deadCount - maximum
    if excess <= 0 then return true, 0 end

    local removed, newOrder, removedCount = {}, {}, 0
    for _, uid in ipairs(Registry.order) do
        if excess > 0 and Registry.records[uid].lifecycle == "dead"
                and not adminPersistent(Registry.records[uid]) then
            removed[uid] = true
            excess = excess - 1
            removedCount = removedCount + 1
        else
            newOrder[#newOrder + 1] = uid
        end
    end
    local newRecords = {}
    for uid, record in pairs(Registry.records) do
        if not removed[uid] then newRecords[uid] = record end
    end
    local newOperations, newOperationOrder = {}, {}
    for _, operationId in ipairs(Registry.operationOrder) do
        local operation = Registry.operations[operationId]
        if operation and not removed[operation.uid] then
            newOperations[operationId] = operation
            newOperationOrder[#newOperationOrder + 1] = operationId
        end
    end
    local oldRecords, oldOrder = Registry.records, Registry.order
    local oldOperations, oldOperationOrder = Registry.operations, Registry.operationOrder
    Registry.records, Registry.order = newRecords, newOrder
    Registry.operations, Registry.operationOrder = newOperations, newOperationOrder
    if not persist() then
        Registry.records, Registry.order = oldRecords, oldOrder
        Registry.operations, Registry.operationOrder = oldOperations, oldOperationOrder
        return false, "dead_prune_persistence_failed"
    end
    emit("dead_actors_pruned", { count = removedCount })
    return true, removedCount
end

function Registry.create(specification)
    local gate = ProjectALife.CleanupLock
    if gate ~= nil and gate.refuse("actor_record") then return nil, "cleanup_locked" end
    if type(specification) ~= "table" or type(specification.operationId) ~= "string"
        or #specification.operationId < 1 or #specification.operationId > 128
        or type(specification.fingerprint) ~= "string" or #specification.fingerprint < 1
        or type(specification.profileId) ~= "string" or #specification.profileId < 1
        or type(specification.factionId) ~= "string" or #specification.factionId < 1
        or not validPosition(specification.worldPosition) then
        return nil, "actor_specification_invalid"
    end
    local prior = Registry.operations[specification.operationId]
    if prior then
        if prior.fingerprint ~= specification.fingerprint then
            return nil, "operation_conflict"
        end
        return copy(Registry.records[prior.uid]), true
    end
    local uid = specification.uid or newUid()
    if type(uid) ~= "string" or #uid < 1 or #uid > 64 or Registry.records[uid] then
        return nil, "uid_invalid"
    end
    local record = {
        uid = uid,
        revision = 1,
        generation = 0,
        lifecycle = "dormant",
        profileId = specification.profileId,
        factionId = specification.factionId,
        worldPosition = copy(specification.worldPosition),
        activity = specification.activity or "idle",
        intent = specification.intent or "hold",
        memory = copy(specification.memory or {}),
    }
    if record.memory.loadoutDay == nil and type(getGameTime) == "function" then
        local ok, hours = pcall(function() return getGameTime():getWorldAgeHours() end)
        if ok and finite(hours) then record.memory.loadoutDay = math.max(0, math.floor(hours / 24)) end
    end

    if record.memory.loadoutMonth == nil and type(getGameTime) == "function" then
        local ok, month = pcall(function() return getGameTime():getMonth() end)
        if ok and finite(month) then record.memory.loadoutMonth = math.floor(month) end
    end
    Registry.nameRecord(record)
    Registry.lookRecord(record)
    if not validRecord(record) then return nil, "actor_record_invalid" end
    Registry.records[uid] = record
    Registry.order[#Registry.order + 1] = uid
    recordOperation(specification.operationId, {
        fingerprint = specification.fingerprint,
        uid = uid,
    })
    if not persist() then
        Registry.records[uid] = nil
        removeOperation(specification.operationId)
        table.remove(Registry.order)
        return nil, "actor_persistence_failed"
    end
    emit("actor_created", { uid = uid, revision = 1, generation = 0 })
    return copy(record), false
end

Registry.meter = { reads = 0, outTick = 0, copies = 0, samples = 0, sampleMs = 0, finds = 0,
    sinceMs = nil, line = nil, addons = nil, every = 64, windowMs = 10000 }

function Registry.meterOn()
    local lab = ProjectALife.Experiments
    local row = lab and lab.features and lab.features.addon_load_meter
    return row ~= nil and row.enabled == true
end

function Registry.read(uid)
    local record = Registry.records[uid]
    local lab = ProjectALife.Experiments
    local row = lab and lab.features and lab.features.addon_load_meter
    if row and row.enabled == true then return Registry.meterRead(record) end
    return record and copy(record) or nil
end

-- counts every read; times one copy in 'every' with the millisecond clock, extrapolated in meterLine
function Registry.meterRead(record)
    local meter = Registry.meter
    meter.reads = meter.reads + 1
    local runtime = ProjectALife.Runtime
    if runtime == nil or runtime.tickBusy ~= true then meter.outTick = meter.outTick + 1 end
    if meter.sinceMs == nil and type(getTimestampMs) == "function" then meter.sinceMs = getTimestampMs() end
    if record == nil then return nil end
    local copies = meter.copies + 1
    meter.copies = copies
    if copies % meter.every ~= 0 or type(getTimestampMs) ~= "function" then return copy(record) end
    local began = getTimestampMs()
    local result = copy(record)
    meter.sampleMs = meter.sampleMs + (getTimestampMs() - began)
    meter.samples = meter.samples + 1
    return result
end

-- active mods that are the known extension or require A-Life; mod ids only
function Registry.meterAddons()
    local meter = Registry.meter
    if meter.addons ~= nil then return meter.addons end
    if type(getActivatedMods) ~= "function" then return "?" end
    local mods = getActivatedMods()
    if mods == nil or type(mods.size) ~= "function" then return "?" end
    local catalog = ProjectALife.Catalog
    local own = catalog ~= nil and catalog.MOD_ID or "ProjectALifeNPCs"
    local found = {}
    for index = 0, mods:size() - 1 do
        local raw = tostring(mods:get(index))
        local id = string.gsub(raw, "^\\+", "")
        if id ~= own and (id == "ProjectALifeJimmy" or Registry.meterRequires(raw, own)) then found[#found + 1] = id end
    end
    meter.addons = #found > 0 and table.concat(found, ",") or "-"
    return meter.addons
end

function Registry.meterRequires(modId, own)
    if type(getModInfoByID) ~= "function" then return false end
    local info = getModInfoByID(modId)
    if info == nil or type(info.getRequire) ~= "function" then return false end
    local list = info:getRequire()
    if list == nil then return false end
    for index = 0, list:size() - 1 do
        local id = string.gsub(tostring(list:get(index)), "^[\\%s]+", "")
        id = string.gsub(id, "%s+$", "")
        if id == own or id == "ProjectALifeNPCs" then return true end
    end
    return false
end

-- rates since the window began; a window of 10 s or more closes here, a second call right after repeats the line
function Registry.meterLine(marker)
    local meter = Registry.meter
    if not Registry.meterOn() then
        meter.reads, meter.outTick, meter.copies, meter.samples, meter.sampleMs, meter.finds = 0, 0, 0, 0, 0, 0
        meter.sinceMs, meter.line = nil, nil
        return nil
    end
    local now = type(getTimestampMs) == "function" and getTimestampMs() or nil
    local span = now ~= nil and meter.sinceMs ~= nil and now - meter.sinceMs or 0
    if span < meter.windowMs and meter.line ~= nil then return meter.line end
    local seconds = span / 1000
    local function rate(value)
        if seconds <= 0 then return "na" end
        return string.format("%.1f", value / seconds)
    end
    local copyMs = "na"
    if meter.samples > 0 then copyMs = rate(meter.sampleMs / meter.samples * meter.copies) end
    local okMods, addons = pcall(Registry.meterAddons)
    local text = tostring(marker) .. " perf2 addons window=" .. string.format("%.0f", seconds) .. "s regReadsS=" .. rate(meter.reads)
        .. " outsideTickReadsS=" .. rate(meter.outTick) .. " copyMsS=" .. copyMs
        .. " timed=" .. tostring(meter.samples) .. "/" .. tostring(meter.copies)
        .. " findThreatS=" .. rate(meter.finds) .. " addons=" .. (okMods and addons or "?")
    if span >= meter.windowMs then
        meter.line = text
        meter.reads, meter.outTick, meter.copies, meter.samples, meter.sampleMs, meter.finds = 0, 0, 0, 0, 0, 0
        meter.sinceMs = now
    end
    return text
end

Registry.copyingRead = Registry.read
function Registry.peek(uid)

    if Registry.read ~= Registry.copyingRead then return Registry.read(uid) end
    return Registry.records[uid]
end

function Registry.bump(name)
    local counters = Registry.metrics
    if type(counters) == "table" then counters[name] = (counters[name] or 0) + 1 end
end

function Registry.thinkOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("perfb_registry_read") == true
end

function Registry.lazyMemory(source)
    local view, pending = {}, {}
    for key, entry in pairs(source) do
        if type(key) == "table" then return copy(source) end
        if type(entry) == "table" then pending[key] = true else view[key] = entry end
    end
    local meta = {}
    meta.__index = function(held, key)
        if pending[key] ~= true then return nil end
        pending[key] = nil
        local value = copy(source[key])
        rawset(held, key, value)
        Registry.bump("lazyCopies")
        return value
    end
    meta.__newindex = function(held, key, value)
        pending[key] = nil
        rawset(held, key, value)
    end
    meta.alifeFill = function(held)
        local keys = {}
        for key in pairs(pending) do keys[#keys + 1] = key end
        for index = 1, #keys do
            local key = keys[index]
            pending[key] = nil
            rawset(held, key, copy(source[key]))
            Registry.bump("lazyCopies")
        end
        setmetatable(held, nil)
    end
    return setmetatable(view, meta)
end

function Registry.sealView(memory)
    local meta = type(memory) == "table" and getmetatable(memory) or nil
    if meta ~= nil and meta.alifeFill ~= nil then meta.alifeFill(memory) end
end

function Registry.thinkRead(uid)
    local record = Registry.records[uid]
    if record == nil or Registry.read ~= Registry.copyingRead or not Registry.thinkOn()
            or type(record.memory) ~= "table" then return Registry.read(uid) end
    local view = {}
    for key, entry in pairs(record) do
        if key ~= "memory" then
            if type(key) == "table" then key = copy(key) end
            if type(entry) == "table" then entry = copy(entry) end
            view[key] = entry
        end
    end
    view.memory = Registry.lazyMemory(record.memory)
    Registry.bump("viewReads")
    return view
end

function Registry.list()
    local result = {}
    for _, uid in ipairs(Registry.order) do result[#result + 1] = copy(Registry.records[uid]) end
    return result
end

function Registry.each(callback)
    if type(callback) ~= "function" then return 0 end
    local visited = 0
    for _, uid in ipairs(Registry.order) do
        local record = Registry.records[uid]
        if record ~= nil then
            visited = visited + 1
            if callback(record) == true then break end
        end
    end
    return visited
end

function Registry.update(uid, expectedRevision, mutation)
    local current = Registry.records[uid]
    if not current then return nil, "actor_not_found" end
    if current.revision ~= expectedRevision then return nil, "actor_revision_conflict" end
    if type(mutation) ~= "function" then return nil, "actor_mutation_invalid" end
    local candidate = copy(current)
    local ok, mutationError = pcall(mutation, candidate)
    if not ok then return nil, "actor_mutation_failed:" .. tostring(mutationError) end
    candidate.revision = current.revision + 1
    if not validRecord(candidate) then return nil, "actor_record_invalid" end
    Registry.records[uid] = candidate
    if not persist() then
        Registry.records[uid] = current
        return nil, "actor_persistence_failed"
    end
    if current.lifecycle ~= "dead" and candidate.lifecycle == "dead" then Registry.noteDeath(candidate) end
    emit("actor_updated", {
        uid = uid,
        revision = candidate.revision,
        generation = candidate.generation,
        lifecycle = candidate.lifecycle,
    })
    return copy(candidate)
end

function Registry.updateTransient(uid, expectedRevision, mutation, noResult)
    local current = Registry.records[uid]
    if not current then return nil, "actor_not_found" end
    if current.revision ~= expectedRevision then return nil, "actor_revision_conflict" end
    if type(mutation) ~= "function" then return nil, "actor_mutation_invalid" end
    local candidate = copy(current)
    local ok, mutationError = pcall(mutation, candidate)
    if not ok then return nil, "actor_mutation_failed:" .. tostring(mutationError) end
    candidate.revision = current.revision + 1
    if not validRecord(candidate) then return nil, "actor_record_invalid" end
    Registry.records[uid] = candidate
    if current.lifecycle ~= "dead" and candidate.lifecycle == "dead" then Registry.noteDeath(candidate) end
    if noResult == true then return true end
    return copy(candidate)
end

function Registry.noteDeath(record)
    local companions = ProjectALife.Companions
    if companions ~= nil and type(companions.onDeath) == "function" then pcall(companions.onDeath, record) end
    local census = ProjectALife.WorldPressure
    if type(census) ~= "table" or type(census.censusDeath) ~= "function" then return false end
    local ok, counted = pcall(census.censusDeath, record)
    return ok and counted == true
end

function Registry.updateMany(uids, mutation)
    if type(uids) ~= "table" or type(mutation) ~= "function" then
        return nil, "actor_mutation_invalid"
    end
    local previous, written = {}, {}
    for _, uid in ipairs(uids) do
        local current = Registry.records[uid]
        if current ~= nil and previous[uid] == nil then
            local candidate = copy(current)
            local ok, result = pcall(mutation, candidate)
            if ok and result ~= false then
                candidate.revision = current.revision + 1
                if validRecord(candidate) then
                    previous[uid] = current
                    written[#written + 1] = { uid = uid, record = candidate }
                end
            end
        end
    end
    if #written == 0 then return 0 end
    for _, entry in ipairs(written) do Registry.records[entry.uid] = entry.record end
    if not persist() then
        for uid, record in pairs(previous) do Registry.records[uid] = record end
        return nil, "actor_persistence_failed"
    end
    for _, entry in ipairs(written) do
        if previous[entry.uid].lifecycle ~= "dead" and entry.record.lifecycle == "dead" then
            Registry.noteDeath(entry.record)
        end
        emit("actor_updated", {
            uid = entry.uid,
            revision = entry.record.revision,
            generation = entry.record.generation,
            lifecycle = entry.record.lifecycle,
        })
    end
    return #written
end

function Registry.setActivity(uid, expectedRevision, activity, intent, noResult)
    return Registry.updateTransient(uid, expectedRevision, function(record)
        record.activity = type(activity) == "string" and activity or "idle"
        record.intent = type(intent) == "string" and intent or "hold"
    end, noResult)
end

function Registry.persistNow()
    return persist()
end

function Registry.checkpointActive(updates)
    if type(updates) ~= "table" then return false, "checkpoint_invalid" end
    if #updates == 0 then return true, 0 end
    local previous, replacements, seen = {}, {}, {}
    for index, update in ipairs(updates) do
        if type(update) ~= "table" or type(update.uid) ~= "string"
                or seen[update.uid] or not validPosition(update.worldPosition)
                or type(update.shellState) ~= "table" then
            return false, "checkpoint_invalid:" .. tostring(index)
        end
        seen[update.uid] = true
        local current = Registry.records[update.uid]
        if current == nil or current.lifecycle ~= "active"
                or current.generation ~= update.generation then
            return false, "checkpoint_actor_stale:" .. update.uid
        end
        local candidate = copy(current)
        candidate.revision = current.revision + 1
        candidate.worldPosition = copy(update.worldPosition)
        candidate.memory = type(candidate.memory) == "table" and candidate.memory or {}
        candidate.memory.shellState = copy(update.shellState)
        if not validRecord(candidate) then return false, "checkpoint_record_invalid" end
        previous[update.uid] = current
        replacements[update.uid] = candidate
    end
    for uid, record in pairs(replacements) do Registry.records[uid] = record end
    if not persist() then
        for uid, record in pairs(previous) do Registry.records[uid] = record end
        return false, "checkpoint_persistence_failed"
    end
    emit("actors_checkpointed", { count = #updates })
    return true, #updates
end

function Registry.listNoSpawnZones()
    return copy(Registry.noSpawnZones)
end

function Registry.getWorldValue(key)
    return type(key) == "string" and copy(Registry.worldState[key]) or nil
end

function Registry.setWorldValue(key, value)
    if type(key) ~= "string" or #key < 1 or #key > 64 then
        return false, "world_state_key_invalid"
    end
    local previous = Registry.worldState[key]
    Registry.worldState[key] = copy(value)
    if not persist() then
        Registry.worldState[key] = previous
        return false, "world_state_persistence_failed"
    end
    return true
end

function Registry.addNoSpawnZone(specification)
    if type(specification) ~= "table" or not finite(tonumber(specification.x))
            or not finite(tonumber(specification.y)) or not finite(tonumber(specification.z))
            or not finite(tonumber(specification.radius)) then
        return nil, "no_spawn_zone_invalid"
    end
    local radius = math.max(1, math.min(200, tonumber(specification.radius)))
    Registry.zoneSequence = Registry.zoneSequence + 1
    local zone = {
        id = "alife-zone:" .. tostring(Registry.zoneSequence),
        name = string.sub(tostring(specification.name or "Protected area"), 1, 64),
        x = tonumber(specification.x), y = tonumber(specification.y),
        z = tonumber(specification.z), radius = radius,
        createdBy = string.sub(tostring(specification.createdBy or "admin"), 1, 64),
    }
    Registry.noSpawnZones[#Registry.noSpawnZones + 1] = zone
    if not persist() then
        table.remove(Registry.noSpawnZones)
        Registry.zoneSequence = Registry.zoneSequence - 1
        return nil, "no_spawn_zone_persistence_failed"
    end
    emit("no_spawn_zone_added", { id = zone.id, radius = zone.radius })
    return copy(zone)
end

function Registry.clearNoSpawnZones()
    local previous = Registry.noSpawnZones
    Registry.noSpawnZones = {}
    if not persist() then
        Registry.noSpawnZones = previous
        return false, "no_spawn_zone_persistence_failed"
    end
    emit("no_spawn_zones_cleared", { count = #previous })
    return true, #previous
end

function Registry.remove(uid, expectedRevision, reason)
    local current = Registry.records[uid]
    if current == nil then return false, "actor_not_found" end
    if current.revision ~= expectedRevision then return false, "actor_revision_conflict" end
    if current.lifecycle ~= "dormant" and current.lifecycle ~= "dead" then
        return false, "actor_remove_requires_inactive"
    end
    local index
    for candidateIndex, candidate in ipairs(Registry.order) do
        if candidate == uid then index = candidateIndex; break end
    end
    Registry.records[uid] = nil
    if index then table.remove(Registry.order, index) end
    local removedOperations = {}
    for operationId, operation in pairs(Registry.operations) do
        if operation.uid == uid then
            removedOperations[#removedOperations + 1] = {
                id = operationId, value = operation,
            }
            removeOperation(operationId)
        end
    end
    if not persist() then
        Registry.records[uid] = current
        if index then table.insert(Registry.order, index, uid) end
        for _, operation in ipairs(removedOperations) do
            recordOperation(operation.id, operation.value)
        end
        return false, "actor_persistence_failed"
    end
    pcall(Registry.noteResident, "removed", current, reason or "removed")
    pcall(Registry.noteRemoval, reason or "removed", current)
    emit("actor_removed", { uid = uid, reason = reason or "removed" })
    return true
end

function Registry.residentLike(record)
    local memory = type(record) == "table" and record.memory or nil
    if type(memory) ~= "table" then return nil end
    if type(memory.jimmyResident) == "table" then return "jeem_resident" end
    if memory.companion ~= nil and memory.companion ~= false then return "companion" end
    local group = memory.groupId
    if type(group) == "string" and string.sub(group, 1, 9) == "jimmybase" then return "jeem_base_group" end
    group = memory.squadId
    if type(group) == "string" and string.sub(group, 1, 9) == "jimmybase" then return "jeem_base_group" end
    return nil
end

function Registry.noteResident(kind, record, why)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("resident_loss_diag") ~= true then return false end
    local tag = Registry.residentLike(record)
    if tag == nil then return false end
    local log = Registry.residentLog
    if type(log) ~= "table" then
        log = { count = 0, keys = 0, kinds = {}, last = {} }
        Registry.residentLog = log
    end
    local key = tostring(kind) .. ":" .. string.sub(tostring(why or "?"), 1, 40)
    if log.kinds[key] == nil then
        if log.keys >= 30 then key = tostring(kind) else log.keys = log.keys + 1 end
    end
    log.kinds[key] = (log.kinds[key] or 0) + 1
    log.count = log.count + 1
    local memory = record.memory
    local line = tostring(kind) .. " uid=" .. tostring(record.uid) .. " " .. tag
        .. " reason=" .. tostring(why or "?") .. " life=" .. tostring(record.lifecycle)
        .. " faction=" .. tostring(record.factionId) .. " profile=" .. tostring(record.profileId)
        .. " site=" .. tostring(memory.outpostId or "-")
    log.last[#log.last + 1] = string.sub(line, 1, 180)
    while #log.last > 8 do table.remove(log.last, 1) end
    if log.count <= 60 and type(print) == "function" then print("[ALIFE-RESIDENT] " .. line) end
    return true
end

function Registry.noteRemoval(reason, record)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("removal_reason_log") ~= true then return false end
    local log = Registry.removalLog
    if type(log) ~= "table" then
        log = { total = 0, keys = 0, by = {}, recruits = {} }
        Registry.removalLog = log
    end
    local key = string.sub(tostring(reason or "removed"), 1, 32)
    if log.by[key] == nil then
        if log.keys >= 24 then key = "other" else log.keys = log.keys + 1 end
    end
    log.by[key] = (log.by[key] or 0) + 1
    log.total = log.total + 1
    if Registry.residentLike(record) ~= nil then log.recruits[key] = (log.recruits[key] or 0) + 1 end
    return true
end

function Registry.removalLine()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("removal_reason_log") ~= true then return nil end
    local log = Registry.removalLog
    local parts = {}
    local total = 0
    if type(log) == "table" then
        total = log.total
        for key, count in pairs(log.by) do
            parts[#parts + 1] = key .. "=" .. tostring(count) .. "/recruit:" .. tostring(log.recruits[key] or 0)
        end
    end
    table.sort(parts)
    local population = ProjectALife.Population
    local m = population ~= nil and type(population.metrics) == "table" and population.metrics or {}
    local cleaner = ProjectALife.FarCleaner
    local kept = cleaner ~= nil and type(cleaner.protectedBy) == "table" and cleaner.protectedBy or {}
    local listed = "-"
    if #parts > 0 then listed = table.concat(parts, ",") end
    return "total=" .. tostring(total) .. " " .. listed
        .. " kept: dormant_ttl=" .. tostring(m.recruitTtlSpared or 0)
        .. " far_clean_scans=" .. tostring((kept.companion or 0) + (kept.recruit or 0))
        .. " home_hydrated=" .. tostring(m.recruitHydrated or 0)
end

function Registry.beginSpawn(uid, expectedRevision)
    return Registry.update(uid, expectedRevision, function(record)
        if record.lifecycle ~= "dormant" then error("actor_not_dormant") end
        record.generation = record.generation + 1
        record.lifecycle = "spawning"
    end)
end

function Registry.activate(uid, expectedRevision, generation, position)
    return Registry.update(uid, expectedRevision, function(record)
        if record.lifecycle ~= "spawning" or record.generation ~= generation then
            error("spawn_generation_changed")
        end
        if position ~= nil then
            if not validPosition(position) then error("spawn_position_invalid") end
            record.worldPosition = copy(position)
        end
        record.lifecycle = "active"
        if type(record.memory) == "table" then record.memory.restoreAfterSave = nil end
    end)
end

function Registry.makeDormant(uid, expectedRevision, generation, position, shellState, restoreAfterSave)
    return Registry.update(uid, expectedRevision, function(record)
        if record.generation ~= generation or record.lifecycle == "dead" then
            error("actor_generation_changed")
        end
        if position ~= nil then
            if not validPosition(position) then error("dormant_position_invalid") end
            record.worldPosition = copy(position)
        end
        if shellState ~= nil then
            record.memory = type(record.memory) == "table" and record.memory or {}
            record.memory.shellState = copy(shellState)
        end
        if restoreAfterSave ~= nil then
            record.memory = type(record.memory) == "table" and record.memory or {}
            record.memory.restoreAfterSave = restoreAfterSave == true or nil
        end
        record.lifecycle = "dormant"
        record.activity = "idle"
        record.intent = "hold"
    end)
end

function Registry.markDead(uid, expectedRevision, generation, position)
    local dead, reason = Registry.update(uid, expectedRevision, function(record)
        if record.generation ~= generation then error("actor_generation_changed") end
        if position ~= nil then
            if not validPosition(position) then error("death_position_invalid") end
            record.worldPosition = copy(position)
        end
        record.lifecycle = "dead"
        record.activity = "dead"
        record.intent = "none"
    end)
    if dead ~= nil then Registry.pruneDead(Registry.maximumDeadRecords) end
    return dead, reason
end

return Registry
