ProjectALife = ProjectALife or {}

local Outfit = {}
ProjectALife.OutfitSync = Outfit

function Outfit.capture(actor)
    local watchdog = ProjectALife.Watchdog
    local binding = watchdog and watchdog.bindings and watchdog.bindings[actor.uid]
    local shell = binding and binding.generation == actor.generation and binding.shell
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    local data = shell:getModData()
    if data.ProjectALifeUID ~= actor.uid or data.ProjectALifeGeneration ~= actor.generation
            or type(data.ProjectALifeClothingTypes) ~= "table" then return nil end
    local result = { uid = actor.uid, generation = actor.generation,
        seed = data.ProjectALifeAppearanceSeed or actor.uid, clothing = {} }
    for index, itemType in ipairs(data.ProjectALifeClothingTypes) do
        if index > 32 or type(itemType) ~= "string" then return nil end
        result.clothing[index] = { itemType = itemType,
            tint = data.ProjectALifeClothingTints and data.ProjectALifeClothingTints[index] or "" }
    end
    return result
end

function Outfit.apply(plan, actor)
    if type(isClient) ~= "function" or not isClient() then return false end
    local outfit = actor.serverOutfit
    if type(outfit) ~= "table" or outfit.uid ~= actor.uid or outfit.generation ~= actor.generation
            or type(outfit.clothing) ~= "table" or #outfit.clothing > 32 then return false end
    local entries = {}
    for index, entry in ipairs(outfit.clothing) do
        if type(entry) ~= "table" or type(entry.itemType) ~= "string" or entry.itemType == "" then return false end
        entries[index] = { itemType = entry.itemType, tint = entry.tint }
    end
    plan.clothing, plan.appearanceSeed = entries, outfit.seed or actor.uid
    return true
end

Outfit.row = "react_corpse_outfit"
Outfit.metrics = { flagged = 0, kept = 0, repaired = 0, failed = 0, spectator = 0, fell = 0 }
Outfit.corpseLines, Outfit.corpseLineCap = 0, 100

function Outfit.corpseOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function"
        and experiments.enabled(Outfit.row) == true
end

function Outfit.ownedData(shell)
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    if type(shell.hasModData) == "function" and shell:hasModData() ~= true then return nil end
    local data = shell:getModData()
    if type(data) ~= "table" or type(data.ProjectALifeUID) ~= "string" then return nil end
    return data
end

function Outfit.keepFlag(shell)
    if shell == nil or type(shell.isPersistentOutfitInit) ~= "function"
            or type(shell.setPersistentOutfitID) ~= "function" then return false end
    if shell:isPersistentOutfitInit() == true or not Outfit.corpseOn() then return false end
    if Outfit.ownedData(shell) == nil then return false end
    shell:setPersistentOutfitID(0, true)
    Outfit.metrics.flagged = Outfit.metrics.flagged + 1
    return true
end

function Outfit.spectatorPlan(plan, record)
    if type(plan) ~= "table" or type(record) ~= "table" or not Outfit.corpseOn() then return false end
    local applied = Outfit.apply(plan, record)
    if applied then Outfit.metrics.spectator = Outfit.metrics.spectator + 1 end
    return applied
end

function Outfit.authoredRows(data)
    local types = data.ProjectALifeClothingTypes
    if type(types) ~= "table" or #types == 0 or #types > 32 then return nil end
    local tints = type(data.ProjectALifeClothingTints) == "table" and data.ProjectALifeClothingTints or {}
    local rows = {}
    for index, itemType in ipairs(types) do
        if type(itemType) ~= "string" or itemType == "" then return nil end
        rows[index] = { itemType = itemType, tint = tints[index] or "" }
    end
    return rows
end

function Outfit.wornRows(worn)
    if worn == nil or type(worn.size) ~= "function" or type(worn.getItemByIndex) ~= "function" then return nil end
    local rows = {}
    for index = 0, math.min(tonumber(worn:size()) or 0, 64) - 1 do
        local item = worn:getItemByIndex(index)
        if item ~= nil and type(item.getFullType) == "function" then
            rows[#rows + 1] = { item = item, itemType = item:getFullType() }
        end
    end
    return rows
end

function Outfit.corpseLine(shell, data, worn, authored, action)
    if Outfit.corpseLines >= Outfit.corpseLineCap then return end
    Outfit.corpseLines = Outfit.corpseLines + 1
    local id = type(shell.getPersistentOutfitID) == "function" and shell:getPersistentOutfitID() or nil
    local wornTypes, authoredTypes = {}, {}
    for index, row in ipairs(worn) do wornTypes[index] = tostring(row.itemType) end
    for index, row in ipairs(authored) do authoredTypes[index] = row.itemType end
    print("[ALIFE-CORPSE] outfit uid=" .. tostring(data.ProjectALifeUID) .. " id=" .. tostring(id)
        .. " action=" .. tostring(action) .. " worn=" .. table.concat(wornTypes, ",")
        .. " authored=" .. table.concat(authoredTypes, ","))
end

function Outfit.fallOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function"
        and experiments.enabled("audloot_hat_fall") == true
end

function Outfit.mayFall(itemType)
    local manager = type(getScriptManager) == "function" and getScriptManager() or nil
    if manager == nil or type(manager.FindItem) ~= "function" then return false end
    local ok, script = pcall(manager.FindItem, manager, itemType)
    if not ok or script == nil or type(script.getChanceToFall) ~= "function" then return false end
    local got, chance = pcall(script.getChanceToFall, script)
    return got and (tonumber(chance) or 0) > 0
end

function Outfit.withoutFallen(missing, used)
    local any = false
    for _ in pairs(used) do any = true break end
    if not any or not Outfit.fallOn() then return missing, 0 end
    local kept, fell = {}, 0
    for _, entry in ipairs(missing) do
        if Outfit.mayFall(entry.itemType) then fell = fell + 1 else kept[#kept + 1] = entry end
    end
    return kept, fell
end

Outfit.safeRow = "corpse_outfit_repair_safe"

function Outfit.safeOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function"
        and experiments.enabled(Outfit.safeRow) == true
end

function Outfit.stillWorn(worn, item)
    for index = 0, math.min(tonumber(worn:size()) or 0, 64) - 1 do
        if worn:getItemByIndex(index) == item then return true end
    end
    return false
end

-- builds every missing authored piece without touching the body; failed = "type:why" per piece
function Outfit.buildPieces(hydrator, inventory, rows, missing, seed)
    local taken = {}
    for _, row in ipairs(rows) do taken[row.item] = true end
    local spare = type(hydrator.itemList) == "function" and hydrator.itemList(inventory) or {}
    local built, failed = {}, {}
    for _, entry in ipairs(missing) do
        local item = nil
        if type(hydrator.reuseClothing) == "function" then item = hydrator.reuseClothing(spare, taken, entry.itemType) end
        if item == nil then item = instanceItem(entry.itemType) end
        local why, location = nil, nil
        if item == nil then
            why = "no_item"
        else
            taken[item] = true
            if hydrator.prepareClothing(item, entry, seed) == nil then why = "no_visual" end
        end
        if why == nil then
            location = hydrator.wornLocation(item)
            if location == nil then why = "no_location" end
        end
        if why == nil then
            built[#built + 1] = { item = item, location = location }
        else
            failed[#failed + 1] = tostring(entry.itemType) .. ":" .. why
        end
    end
    return built, failed
end

-- row corpse_outfit_repair_safe: build first; a partial build only replaces the pieces its slots displace
function Outfit.repairSafe(shell, data, worn, inventory, rows, authored, used, missing)
    local hydrator = ProjectALife.ProfileHydrator
    if hydrator == nil or type(hydrator.prepareClothing) ~= "function" or type(hydrator.wornLocation) ~= "function"
            or type(instanceItem) ~= "function" then
        Outfit.corpseLine(shell, data, rows, authored, "repair")
        Outfit.metrics.failed = Outfit.metrics.failed + 1
        return false, "no_factory"
    end
    local built, failed = Outfit.buildPieces(hydrator, inventory, rows, missing,
        data.ProjectALifeAppearanceSeed or data.ProjectALifeUID)
    if #built == 0 then
        Outfit.corpseLine(shell, data, rows, authored, "repair_skipped why=cannot_build ids=" .. table.concat(failed, ","))
        Outfit.metrics.failed = Outfit.metrics.failed + 1
        Outfit.metrics.skipped = (Outfit.metrics.skipped or 0) + 1
        return false, "cannot_build"
    end
    local whole = #failed == 0
    if whole then
        for index, row in ipairs(rows) do
            if not used[index] then
                worn:remove(row.item)
                if inventory:contains(row.item) then inventory:Remove(row.item) end
            end
        end
    end
    for _, piece in ipairs(built) do
        worn:setItem(piece.location, piece.item)
        if not inventory:contains(piece.item) then inventory:AddItem(piece.item) end
    end
    if not whole then
        for index, row in ipairs(rows) do
            if not used[index] and not Outfit.stillWorn(worn, row.item) and inventory:contains(row.item) then
                inventory:Remove(row.item)
            end
        end
    end
    if type(shell.onWornItemsChanged) == "function" then shell:onWornItemsChanged() end
    if type(shell.resetModelNextFrame) == "function" then shell:resetModelNextFrame() end
    if not whole then
        Outfit.corpseLine(shell, data, rows, authored, "repair_partial why=cannot_build ids=" .. table.concat(failed, ","))
        Outfit.metrics.failed = Outfit.metrics.failed + 1
        return true, "partial"
    end
    Outfit.corpseLine(shell, data, rows, authored, "repair")
    Outfit.metrics.repaired = Outfit.metrics.repaired + 1
    return true, "repaired"
end

function Outfit.dressCorpse(shell)
    if type(isClient) == "function" and isClient() then return false, "client" end
    if not Outfit.corpseOn() then return false, "off" end
    local data = Outfit.ownedData(shell)
    if data == nil then return false, "not_owned" end
    local authored = Outfit.authoredRows(data)
    if authored == nil then return false, "no_authored" end
    if type(shell.getWornItems) ~= "function" or type(shell.getInventory) ~= "function" then return false, "no_body" end
    local worn, inventory = shell:getWornItems(), shell:getInventory()
    local rows = Outfit.wornRows(worn)
    if rows == nil or inventory == nil or type(worn.setItem) ~= "function" or type(worn.remove) ~= "function" then
        Outfit.metrics.failed = Outfit.metrics.failed + 1
        return false, "no_worn_list"
    end
    local used, missing = {}, {}
    for _, entry in ipairs(authored) do
        local match = nil
        for index, row in ipairs(rows) do
            if not used[index] and row.itemType == entry.itemType then match = index break end
        end
        if match ~= nil then used[match] = true else missing[#missing + 1] = entry end
    end
    local fell = 0
    missing, fell = Outfit.withoutFallen(missing, used)
    if #missing == 0 and fell > 0 then
        Outfit.metrics.fell = Outfit.metrics.fell + fell
        Outfit.corpseLine(shell, data, rows, authored, "fell")
        return false, "fell"
    end
    if #missing == 0 then
        Outfit.metrics.kept = Outfit.metrics.kept + 1
        return false, "kept"
    end
    if Outfit.safeOn() then return Outfit.repairSafe(shell, data, worn, inventory, rows, authored, used, missing) end
    Outfit.corpseLine(shell, data, rows, authored, "repair")
    local hydrator = ProjectALife.ProfileHydrator
    if hydrator == nil or type(hydrator.prepareClothing) ~= "function" or type(hydrator.wornLocation) ~= "function"
            or type(instanceItem) ~= "function" then
        Outfit.metrics.failed = Outfit.metrics.failed + 1
        return false, "no_factory"
    end
    local taken = {}
    for index, row in ipairs(rows) do
        taken[row.item] = true
        if not used[index] then
            worn:remove(row.item)
            if inventory:contains(row.item) then inventory:Remove(row.item) end
        end
    end
    local spare = type(hydrator.itemList) == "function" and hydrator.itemList(inventory) or {}
    local seed = data.ProjectALifeAppearanceSeed or data.ProjectALifeUID
    local dressed = 0
    for _, entry in ipairs(missing) do
        local item = type(hydrator.reuseClothing) == "function"
            and hydrator.reuseClothing(spare, taken, entry.itemType) or nil
        if item == nil then item = instanceItem(entry.itemType) end
        if item ~= nil then taken[item] = true end
        local visual = item ~= nil and hydrator.prepareClothing(item, entry, seed) or nil
        local location = visual ~= nil and hydrator.wornLocation(item) or nil
        if location ~= nil then
            worn:setItem(location, item)
            if not inventory:contains(item) then inventory:AddItem(item) end
            dressed = dressed + 1
        end
    end
    if type(shell.onWornItemsChanged) == "function" then shell:onWornItemsChanged() end
    if type(shell.resetModelNextFrame) == "function" then shell:resetModelNextFrame() end
    if dressed < #missing then
        Outfit.metrics.failed = Outfit.metrics.failed + 1
        return dressed > 0, "partial"
    end
    Outfit.metrics.repaired = Outfit.metrics.repaired + 1
    return true, "repaired"
end

return Outfit
