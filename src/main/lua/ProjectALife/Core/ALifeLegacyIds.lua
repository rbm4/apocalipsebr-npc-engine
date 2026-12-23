ProjectALife = ProjectALife or {}

local Legacy = { metrics = { mapped = 0, migrated = 0 } }
ProjectALife.LegacyIds = Legacy

Legacy.old = "ban" .. "dit"
Legacy.new = "brigand"

local function wordChar(ch)
    return ch ~= "" and string.find(ch, "^[%w]") ~= nil
end

function Legacy.map(id)
    if type(id) ~= "string" then return id end
    local old = Legacy.old
    local from = 1
    local out = nil
    while true do
        local s, e = string.find(id, old, from, true)
        if s == nil then break end
        local before = s > 1 and string.sub(id, s - 1, s - 1) or ""
        local after = string.sub(id, e + 1, e + 1)
        if not wordChar(before) and not wordChar(after) then
            out = (out or "") .. string.sub(id, from, s - 1) .. Legacy.new
        else
            out = (out or "") .. string.sub(id, from, e)
        end
        from = e + 1
    end
    if out == nil then return id end
    Legacy.metrics.mapped = Legacy.metrics.mapped + 1
    return out .. string.sub(id, from)
end

function Legacy.migrateOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("brigand_rename") == true
end

function Legacy.mapField(record, key)
    if type(record) ~= "table" then return false end
    local value = record[key]
    if type(value) ~= "string" then return false end
    local mapped = Legacy.map(value)
    if mapped == value then return false end
    if Legacy.migrateOn() then
        record[key] = mapped
        Legacy.metrics.migrated = Legacy.metrics.migrated + 1
        return true
    end
    return false
end

function Legacy.mapKeys(map)
    if type(map) ~= "table" or not Legacy.migrateOn() then return 0 end
    local moves = {}
    for key, value in pairs(map) do
        if type(key) == "string" then
            local mapped = Legacy.map(key)
            if mapped ~= key then moves[#moves + 1] = { key, mapped, value } end
        end
    end
    for _, move in ipairs(moves) do
        map[move[1]] = nil
        if map[move[2]] == nil then map[move[2]] = move[3] end
    end
    Legacy.metrics.migrated = Legacy.metrics.migrated + #moves
    return #moves
end

return Legacy
