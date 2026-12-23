ProjectALife = ProjectALife or {}

local Switch = { tag = "ProjectALife.FactionSwitch.v1", cap = 400, data = nil, version = 0 }
ProjectALife.FactionSwitch = Switch

Switch.groups = {
    { key = "Factions_Law", blocs = { "law" } },
    { key = "Factions_Military", blocs = { "military", "elite" } },
    { key = "Factions_Rescue", blocs = { "rescue" } },
    { key = "Factions_Towns", blocs = { "civilian", "family", "worker", "federation" } },
    { key = "Factions_Outlaws", blocs = { "crime", "gang", "club", "raider", "prison" } },
}

Switch.keyOfBloc = {}
for _, group in ipairs(Switch.groups) do
    for _, bloc in ipairs(group.blocs) do Switch.keyOfBloc[bloc] = group.key end
end

function Switch.read(source)
    local out = {}
    for _, group in ipairs(Switch.groups) do
        out[group.key] = type(source) ~= "table" or source[group.key] ~= false
    end
    return out
end

function Switch.groupOn(key)
    local settings = ProjectALife.Settings
    local current = type(settings) == "table" and settings.current or nil
    if type(current) == "table" and type(current.factionGroups) == "table" then
        return current.factionGroups[key] ~= false
    end
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    return type(vars) ~= "table" or vars[key] ~= false
end

function Switch.store()
    if Switch.data ~= nil then return Switch.data end
    local data
    if type(ModData) == "table" and type(ModData.getOrCreate) == "function" then
        local ok, value = pcall(ModData.getOrCreate, Switch.tag)
        if ok and type(value) == "table" then data = value end
    end
    data = data or {}
    if type(data.off) ~= "table" then data.off = {} end
    Switch.data = data
    return data
end

function Switch.reset()
    Switch.data = nil
end

function Switch.adminOff(id)
    return id ~= nil and Switch.store().off[tostring(id)] == true
end

function Switch.count()
    local total = 0
    for _ in pairs(Switch.store().off) do total = total + 1 end
    return total
end

function Switch.list()
    local ids = {}
    for id in pairs(Switch.store().off) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

function Switch.set(id, on)
    if type(id) ~= "string" or id == "" or #id > 96 then return false, "faction_invalid" end
    local off = Switch.store().off
    Switch.version = Switch.version + 1
    if on == true then
        off[id] = nil
    else
        if off[id] ~= true and Switch.count() >= Switch.cap then return false, "switch_list_full" end
        off[id] = true
    end
    if type(ModData) == "table" and type(ModData.transmit) == "function" then pcall(ModData.transmit, Switch.tag) end
    return true
end

function Switch.reason(faction)
    if type(faction) ~= "table" then return nil end
    if Switch.adminOff(faction.id) then return "admin" end
    local rules = ProjectALife.FactionSpawnRules
    local bloc = type(rules) == "table" and type(rules.blocOf) == "function" and rules.blocOf(faction) or nil
    local key = bloc ~= nil and Switch.keyOfBloc[tostring(bloc)] or nil
    if key ~= nil and not Switch.groupOn(key) then return "bloc" end
    return nil
end

function Switch.off(faction)
    return Switch.reason(faction) ~= nil
end

return Switch
