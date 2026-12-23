require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Anim/ALifeHoldFixData"

ProjectALife = ProjectALife or {}

local HoldFix = {
    data = ProjectALife.HoldFixData,
    index = {},
    variable = "ALifeHold",
    labVariable = "ALifeHoldLab",
    metrics = { written = 0, corrected = 0, defaulted = 0, cleared = 0, labHolds = 0, labActionsSkipped = 0, byFamily = {} },
}
ProjectALife.HoldFix = HoldFix

HoldFix.smgIndex = {}
for index = 1, #(HoldFix.data.smg or {}) do HoldFix.smgIndex[HoldFix.data.smg[index]] = true end

for family, list in pairs(HoldFix.data.types) do
    for index = 1, #list do HoldFix.index[list[index]] = family end
end

function HoldFix.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("crouchhold_fix") == true
end

function HoldFix.labOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("crouchhold_fix") == true
        and experiments.enabled("crouchhold_lab") == true
end

function HoldFix.smgOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("smg_low_ready") == true
end

function HoldFix.smg(itemType)
    return HoldFix.smgOn() and HoldFix.smgIndex[tostring(itemType or "")] == true
end

function HoldFix.familyFor(itemType, class, twoHand)
    local family = HoldFix.index[tostring(itemType or "")]
    if family ~= nil then return family, true end
    family = HoldFix.data.byClass[tostring(class or "")]
    if family == "onehand" and twoHand == true then family = HoldFix.data.twoHandMelee end
    return family or HoldFix.data.fallback, false
end

local function read(shell, name)
    local ok, value = pcall(shell.GetVariable, shell, name)
    if ok then return value end
    ok, value = pcall(shell.getVariableString, shell, name)
    if ok then return value end
    return nil
end

local function write(shell, name, value)
    local ok = pcall(shell.SetVariable, shell, name, value)
    if not ok then ok = pcall(shell.setVariable, shell, name, value) end
    return ok
end

local function twoHanded(item)
    if item == nil then return false end
    local ok, value = pcall(function()
        return item:isTwoHandWeapon() == true or item:isRequiresEquippedBothHands() == true
    end)
    return ok and value == true
end

function HoldFix.noteSmg(shell, itemType)
    local smg = HoldFix.smg(itemType)
    local want = smg and "true" or "false"
    if tostring(read(shell, "ALifeSmg") or "") ~= want then
        write(shell, "ALifeSmg", want)
        pcall(function() shell:getModData().ProjectALifeSmg = smg or nil end)
    end
    return smg
end

function HoldFix.note(shell, item, itemType, class)
    if shell == nil then return false end
    if not HoldFix.on() then
        local cleared = HoldFix.clear(shell)
        HoldFix.noteSmg(shell, itemType)
        return cleared
    end
    HoldFix.noteSmg(shell, itemType)
    local family, known = HoldFix.familyFor(itemType, class, twoHanded(item))
    local lab = ""
    if family == "handgun" and HoldFix.labOn() then lab = "handgun" end
    local changed = false
    if tostring(read(shell, HoldFix.variable) or "") ~= family then
        write(shell, HoldFix.variable, family)
        changed = true
        local m = HoldFix.metrics
        m.written = m.written + 1
        m.byFamily[family] = (m.byFamily[family] or 0) + 1
        if family ~= "firearm" then m.corrected = m.corrected + 1 end
        if not known then m.defaulted = m.defaulted + 1 end
    end
    if tostring(read(shell, HoldFix.labVariable) or "") ~= lab then
        write(shell, HoldFix.labVariable, lab)
        changed = true
        if lab ~= "" then HoldFix.metrics.labHolds = HoldFix.metrics.labHolds + 1 end
    end
    return changed
end

function HoldFix.clear(shell)
    if shell == nil then return false end
    local changed = false
    if tostring(read(shell, "ALifeSmg") or "") ~= "" then
        write(shell, "ALifeSmg", "")
        pcall(function() shell:getModData().ProjectALifeSmg = nil end)
        changed = true
    end
    if tostring(read(shell, HoldFix.variable) or "") ~= "" then
        write(shell, HoldFix.variable, "")
        changed = true
    end
    if tostring(read(shell, HoldFix.labVariable) or "") ~= "" then
        write(shell, HoldFix.labVariable, "")
        changed = true
    end
    if changed then HoldFix.metrics.cleared = HoldFix.metrics.cleared + 1 end
    return changed
end

function HoldFix.labHandgun(shell)
    if not HoldFix.labOn() or shell == nil then return false end
    local ok, data = pcall(shell.getModData, shell)
    return ok and type(data) == "table" and HoldFix.gripOf(data) == "handgun"
end

function HoldFix.gripOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("gripclass_fix") == true
end

function HoldFix.gripClassFor(item, class)
    if class ~= "rifle" or item == nil or not HoldFix.gripOn() then return class end
    local okReload, reload = pcall(function() return item:getWeaponReloadType() end)
    reload = okReload and (string.lower(tostring(reload or "")):gsub("[^a-z]", "")) or ""
    if string.find(reload, "handgun", 1, true) or string.find(reload, "revolver", 1, true) then return "handgun" end
    local okHand, oneHanded = pcall(function() return item:isRanged() == true and not twoHanded(item) end)
    if okHand and oneHanded == true then return "handgun" end
    return class
end

function HoldFix.gripOf(data)
    if type(data) ~= "table" then return nil end
    local class = data.ProjectALifeWeaponClass
    local grip = data.ProjectALifeGripClass
    if class == "rifle" and type(grip) == "string" and HoldFix.gripOn() then return grip end
    return class
end

function HoldFix.setGrip(data, item, class)
    local grip = HoldFix.gripClassFor(item, class)
    if type(data) == "table" then
        if grip ~= class then data.ProjectALifeGripClass = grip else data.ProjectALifeGripClass = nil end
    end
    return grip
end

function HoldFix.qaLine()
    local m = HoldFix.metrics
    local f = m.byFamily
    return " hold=" .. m.written .. "/fixed:" .. m.corrected .. "/dflt:" .. m.defaulted
        .. "/clr:" .. m.cleared .. " holdlab=" .. m.labHolds .. "/act:" .. m.labActionsSkipped
        .. " holdfam=" .. (f.handgun or 0) .. "/" .. (f.firearm or 0) .. "/" .. (f.twohand or 0)
        .. "/" .. (f.heavy or 0) .. "/" .. (f.onehand or 0)
end

return HoldFix
