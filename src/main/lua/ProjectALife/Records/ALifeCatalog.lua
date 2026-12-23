require "ProjectALife/Records/ALifeCatalogParser"
require "ProjectALife/Records/ALifeRosterBalance"
require "ProjectALife/Records/ALifeCustomFactions"
require "ProjectALife/Records/ALifeCustomProfiles"
require "ProjectALife/Records/ALifeMeleeFaction"
require "ProjectALife/Core/ALifeFileIO"

ProjectALife = ProjectALife or {}

local Parser = ProjectALife.CatalogParser
local Catalog = {
    MOD_ID = "ProjectALifeNPCs",
    BUILD_STAMP = "20261214T1633Z.9d40d1c5",
    current = nil,
    shipped = nil,
}
ProjectALife.Catalog = Catalog

local function readModText(paths, modId)
    if type(getModFileReader) ~= "function" then return nil, "mod_file_reader_unavailable" end
    local failures = {}
    for _, relative in ipairs(paths) do
        local opened, reader = pcall(ProjectALife.FileIO.modReader, modId or Catalog.MOD_ID, relative)
        if opened and reader ~= nil then
            local lines = {}
            local readOk, readError = pcall(function()
                while true do
                    local line = reader:readLine()
                    if line == nil then break end
                    lines[#lines + 1] = tostring(line)
                end
            end)
            pcall(function() reader:close() end)
            if readOk then
                local lab = ProjectALife.Experiments
                if lab == nil or not lab.enabled("bugpack29_ui_fixes") then
                    return table.concat(lines, "\n"), relative
                end
                local joined, text = pcall(table.concat, lines, "\n")
                if joined then return text, relative end
                readError = text
            end
            failures[#failures + 1] = relative .. ":" .. tostring(readError)
        else
            failures[#failures + 1] = relative .. ":not_found"
        end
    end
    return nil, table.concat(failures, ";")
end

Catalog.FALLBACK_IDS = { "ProjectALifeNPCs", "ProjectALifeDevBuild2", "ProjectALifeDevBuild",
    "ProjectALifeReconstructed", "ProjectALifeDevBuildUI2" }

function Catalog.idFallbackOn()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return true end
    return lab.enabled("catalog_id_fallback") == true
end

function Catalog.modActive(id)
    if type(getActivatedMods) ~= "function" then return nil end
    local ok, active = pcall(function() return getActivatedMods():contains(id) end)
    if not ok then return nil end
    return active == true
end

function Catalog.fallbackIds()
    local seen, ordered = { [Catalog.MOD_ID] = true }, {}
    for _, id in ipairs(Catalog.FALLBACK_IDS) do
        if not seen[id] then seen[id] = true ordered[#ordered + 1] = id end
    end
    local compat = ProjectALife.ModCompat
    if compat ~= nil and type(compat.ownIds) == "table" then
        local extra = {}
        for id in pairs(compat.ownIds) do
            if type(id) == "string" and not seen[id] then seen[id] = true extra[#extra + 1] = id end
        end
        table.sort(extra)
        for _, id in ipairs(extra) do ordered[#ordered + 1] = id end
    end
    local active, rest = {}, {}
    for _, id in ipairs(ordered) do
        if Catalog.modActive(id) == true then active[#active + 1] = id else rest[#rest + 1] = id end
    end
    for _, id in ipairs(rest) do active[#active + 1] = id end
    return active
end

function Catalog.readOwn(paths)
    local text, source = Catalog.readOwnRaw(paths)
    if text == nil then ProjectALife.FileIO.modReadFailed("Catalog", Catalog.MOD_ID, paths[1], source) end
    return text, source
end

function Catalog.readOwnRaw(paths)
    local text, source = readModText(paths)
    if text ~= nil or not Catalog.idFallbackOn() then return text, source end
    if type(source) ~= "string" or string.find(source, ":not_found$") == nil then return text, source end
    for _, id in ipairs(Catalog.fallbackIds()) do
        local found, where = readModText(paths, id)
        if found ~= nil then
            local before = Catalog.MOD_ID
            Catalog.MOD_ID = id
            Catalog.idFallbackFrom = before
            if type(print) == "function" then
                print("[ALife] catalog files not found under " .. tostring(before) .. ", using mod id " .. id)
            end
            return found, where
        end
    end
    return text, source
end

local function build(factionText, npcText)
    local factions, factionError = Parser.parseText(factionText, "faction_registry.alife", "faction")
    if factions == nil then return nil, factionError end
    local npcs, npcError = Parser.parseText(npcText, "npc_profiles.alife", "member")
    if npcs == nil then return nil, npcError end

    for _, faction in ipairs(factions.records) do
        if type(faction.general) ~= "table" or type(faction.general.name) ~= "string"
                or faction.general.name == "" then
            return nil, "faction_name_required:" .. faction.id
        end
    end

    local orphanedProfiles = {}
    local keptNpcRecords = {}
    for _, npc in ipairs(npcs.records) do
        local general = npc.general
        if type(general) ~= "table" or type(general.name) ~= "string" or general.name == "" then
            return nil, "npc_name_required:" .. npc.id
        end
        if type(general.faction) ~= "string" or factions.byId[general.faction] == nil then
            orphanedProfiles[npc.id] = tostring(general.faction)
            npcs.byId[npc.id] = nil
        else
            keptNpcRecords[#keptNpcRecords + 1] = npc
        end
    end
    npcs.records = keptNpcRecords

    local function uniqueOrder(records, byId)
        local order, seen = {}, {}
        for _, record in ipairs(records) do
            if not seen[record.id] then
                seen[record.id] = true
                order[#order + 1] = byId[record.id]
            end
        end
        return order
    end

    return {
        factions = factions.byId,
        factionOrder = uniqueOrder(factions.records, factions.byId),
        npcs = npcs.byId,
        npcOrder = uniqueOrder(npcs.records, npcs.byId),

        orphanedProfiles = orphanedProfiles,
    }
end

function Catalog.normalize(loaded)
    if type(loaded) ~= "table" then return 0 end
    local changed, seen = 0, {}
    local function force(faction)
        if type(faction) ~= "table" or seen[faction] then return end
        seen[faction] = true
        local spawn = faction.spawn
        if type(spawn) ~= "table" or spawn.visitorOnly ~= true then return end
        if spawn.natural ~= false or spawn.odds ~= 0 or spawn.hiddenFromSpawn ~= true then
            spawn.natural, spawn.odds, spawn.hiddenFromSpawn = false, 0, true
            changed = changed + 1
        end
    end
    if type(loaded.factions) == "table" then
        for _, faction in pairs(loaded.factions) do force(faction) end
    end
    if type(loaded.factionOrder) == "table" then
        for _, faction in ipairs(loaded.factionOrder) do force(faction) end
    end
    return changed
end

function Catalog.loadFromText(factionText, npcText)
    local loaded, reason = build(factionText, npcText)
    if loaded == nil then return nil, reason end
    Catalog.normalize(loaded)
    Catalog.current = loaded
    return loaded
end

local function copyRecords(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, item in pairs(value) do result[key] = copyRecords(item, seen) end
    return result
end

function Catalog.load(useShippedCache)
    local loaded, reason

    if useShippedCache ~= false and Catalog.shipped
            and (Catalog.shippedLegacy == nil or Catalog.shippedLegacy == ProjectALife.RosterBalance.legacy()) then
        loaded = copyRecords(Catalog.shipped)
    else
        local factionText, factionSource = Catalog.readOwn({
            "alife_runtime/catalog/faction_registry.alife",
        })
        if factionText == nil then return nil, "factions_read_failed:" .. tostring(factionSource) end
        local npcText, npcSource = Catalog.readOwn({
            "alife_runtime/catalog/npc_profiles.alife",
        })
        if npcText == nil then return nil, "npcs_read_failed:" .. tostring(npcSource) end
        loaded, reason = build(factionText, npcText)
        if loaded == nil then return nil, reason end

        ProjectALife.RosterBalance.apply(loaded)
        for _, profile in ipairs(loaded.npcOrder) do profile.shippedProgression = true end
        local factions3 = ProjectALife.Factions3
        if factions3 ~= nil then
            if type(factions3.applyCatalog) == "function" then pcall(factions3.applyCatalog, loaded) end
            if type(factions3.applyLooks) == "function" then pcall(factions3.applyLooks, loaded) end
        end
        local audit = ProjectALife.FactionAudit
        if audit ~= nil and type(audit.applyCatalog) == "function" then pcall(audit.applyCatalog, loaded) end
        local balance = ProjectALife.BalancePass
        if balance ~= nil and type(balance.applyCatalog) == "function" then pcall(balance.applyCatalog, loaded) end

        Catalog.shipped = copyRecords(loaded)
        Catalog.shippedLegacy = ProjectALife.RosterBalance.legacy()
    end

    local function overlay(order, byId, records)
        local positions = {}
        for index, record in ipairs(order) do positions[record.id] = index end
        for _, record in ipairs(records or {}) do
            local index = positions[record.id]
            if byId == loaded.factions and type(byId[record.id]) == "table" then
                local wardrobe = byId[record.id]
                if wardrobe ~= nil then
                    record = copyRecords(record)
                    for _, section in ipairs(ProjectALife.CustomFactions.wardrobeSections) do
                        if record[section] == nil then record[section] = copyRecords(wardrobe[section]) end
                    end
                end
            end
            byId[record.id] = record
            if index then
                order[index] = record
            else
                order[#order + 1] = record
                positions[record.id] = #order
            end
        end
    end

    local overlayLab = ProjectALife.Experiments
    local overlayLog = overlayLab ~= nil and overlayLab.enabled("audfix_a06_overlaylog") == true
    local okFactions, errFactions = pcall(function()
        overlay(loaded.factionOrder, loaded.factions,
            ProjectALife.CustomFactions.load())
    end)
    if overlayLog and not okFactions then print("[A-Life] catalog overlay failed (factions): " .. tostring(errFactions)) end
    local okNpcs, errNpcs = pcall(function()
        overlay(loaded.npcOrder, loaded.npcs,
            ProjectALife.CustomProfiles.load())
    end)
    if overlayLog and not okNpcs then print("[A-Life] catalog overlay failed (npcs): " .. tostring(errNpcs)) end
    pcall(ProjectALife.MeleeFaction.apply, loaded)
    local visibleFactions, deletedFactions = {}, {}
    for _, faction in ipairs(loaded.factionOrder) do
        if faction.general and faction.general.deleted == true then
            deletedFactions[faction.id] = true
            loaded.factions[faction.id] = nil
        else
            visibleFactions[#visibleFactions + 1] = faction
        end
    end
    loaded.factionOrder = visibleFactions
    local visible, deletedProfiles = {}, {}
    for id, deleted in pairs(ProjectALife.CustomProfiles.deleted or {}) do
        if deleted == true then deletedProfiles[id] = true end
    end
    for _, npc in ipairs(loaded.npcOrder) do
        if not ProjectALife.CustomProfiles.isDeleted(npc.id)
                and not deletedFactions[npc.general and npc.general.faction] then
            visible[#visible + 1] = npc
        else
            loaded.npcs[npc.id] = nil
            deletedProfiles[npc.id] = true
        end
    end
    local reachable = {}
    for _, npc in ipairs(visible) do
        local general = npc.general or {}
        if loaded.factions[general.faction] == nil then
            loaded.npcs[npc.id] = nil
            loaded.orphanedProfiles[npc.id] = tostring(general.faction)
        else
            reachable[#reachable + 1] = npc
        end
    end
    loaded.npcOrder = reachable
    loaded.deletedFactions, loaded.deletedProfiles = deletedFactions, deletedProfiles
    loaded.hasDeletions = false
    for _ in pairs(deletedFactions) do loaded.hasDeletions = true break end
    for _ in pairs(deletedProfiles) do loaded.hasDeletions = true break end
    Catalog.normalize(loaded)
    Catalog.current = loaded
    return loaded
end

function Catalog.placeRecord(order, byId, record)
    byId[record.id] = record
    local at, index = nil, 1
    while index <= #order do
        if type(order[index]) == "table" and order[index].id == record.id then
            if at == nil then
                order[index] = record
                at = index
                index = index + 1
            else table.remove(order, index) end
        else
            index = index + 1
        end
    end
    if at == nil then order[#order + 1] = record end
end

function Catalog.dropRecord(order, byId, id)
    byId[id] = nil
    for index = #order, 1, -1 do
        if type(order[index]) == "table" and order[index].id == id then table.remove(order, index) end
    end
end

function Catalog.keepCustom(loaded, owned)
    if type(loaded) ~= "table" or type(owned) ~= "function" or type(loaded.factions) ~= "table" or type(loaded.npcs) ~= "table"
            or type(loaded.factionOrder) ~= "table" or type(loaded.npcOrder) ~= "table" then return 0 end
    local experiments = ProjectALife.Experiments
    if experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled("creatorsave_fix") ~= true then return 0 end
    local customFactions, customProfiles = ProjectALife.CustomFactions, ProjectALife.CustomProfiles
    local function mine(id) return type(id) == "string" and owned(id) == true end
    local kept, gone = 0, {}
    local factionRecords = type(customFactions) == "table" and customFactions.factions or {}
    for _, record in ipairs(factionRecords) do
        if type(record) == "table" and mine(record.id) then
            if type(record.general) == "table" and record.general.deleted == true then
                gone[record.id] = true
            elseif type(loaded.factions[record.id]) == "table" then
                local built = loaded.factions[record.id]
                record = copyRecords(record)
                for _, section in ipairs(customFactions.wardrobeSections or {}) do
                    if record[section] == nil then record[section] = copyRecords(built[section]) end
                end
                Catalog.placeRecord(loaded.factionOrder, loaded.factions, record)
                kept = kept + 1
            end
        end
    end
    for id in pairs(gone) do
        Catalog.dropRecord(loaded.factionOrder, loaded.factions, id)
        if type(loaded.deletedFactions) == "table" then loaded.deletedFactions[id] = true end
    end
    local dropped = {}
    if type(customProfiles) == "table" then
        for id, flag in pairs(customProfiles.deleted or {}) do
            if flag == true and mine(id) then dropped[id] = true end
        end
        for _, record in ipairs(customProfiles.profiles or {}) do
            if type(record) == "table" and type(record.id) == "string" and type(record.general) == "table" then
                local faction = record.general.faction
                local keep = (mine(record.id) or mine(faction)) and loaded.factions[faction] ~= nil
                if record.general.deleted == true or customProfiles.isDeleted(record.id) then
                    keep = false
                    if mine(record.id) then dropped[record.id] = true end
                end
                if keep then Catalog.placeRecord(loaded.npcOrder, loaded.npcs, record); kept = kept + 1 end
                if keep and type(loaded.orphanedProfiles) == "table" then loaded.orphanedProfiles[record.id] = nil end
            end
        end
    end
    for index = #loaded.npcOrder, 1, -1 do
        local npc = loaded.npcOrder[index]
        if type(npc) == "table" and type(npc.general) == "table" and gone[npc.general.faction] then dropped[npc.id] = true end
    end
    for id in pairs(dropped) do
        Catalog.dropRecord(loaded.npcOrder, loaded.npcs, id)
        if type(loaded.deletedProfiles) == "table" then loaded.deletedProfiles[id] = true end
        loaded.hasDeletions = true
    end
    return kept
end

function Catalog.packTombstones(records, shipped)
    local wanted, own = {}, {}
    for _, record in ipairs(records or {}) do
        if type(record) == "table" and type(record.id) == "string" then
            if type(record.general) == "table" and record.general.deleted == true then
                if shipped[record.id] == nil then wanted[record.id] = true end
            else
                own[record.id] = true
            end
        end
    end
    return wanted, own
end

function Catalog.withoutIds(records, ids)
    local kept = {}
    for _, record in ipairs(records or {}) do
        if type(record) ~= "table" or not ids[record.id] then kept[#kept + 1] = record end
    end
    return kept
end

-- deleted ids that a loaded add-on pack still supplies: one catalog build with those deletion records hidden.
-- Only for the explicit faction reset; the stores and Catalog.current are put back before returning.
function Catalog.packDeletions(shippedFactions, shippedNpcs)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("faction_pack_restore") ~= true then return nil end
    local factions, profiles = ProjectALife.CustomFactions, ProjectALife.CustomProfiles
    if type(shippedFactions) ~= "table" or type(shippedNpcs) ~= "table" or factions == nil or profiles == nil then
        return nil
    end
    local factionIds, ownFactions = Catalog.packTombstones(factions.factions, shippedFactions)
    local npcIds, ownNpcs = Catalog.packTombstones(profiles.profiles, shippedNpcs)
    for id, flag in pairs(profiles.deleted or {}) do
        if flag == true and shippedNpcs[id] == nil then npcIds[id] = true end
    end
    -- a record you saved yourself is never a pack deletion
    for id in pairs(ownFactions) do factionIds[id] = nil end
    for id in pairs(ownNpcs) do npcIds[id] = nil end
    local any = false
    for _ in pairs(factionIds) do any = true break end
    for _ in pairs(npcIds) do any = true break end
    if not any then return nil end

    local current = Catalog.current
    local factionList, factionLoad = factions.factions, factions.load
    local profileList, profileLoad, profileDeleted = profiles.profiles, profiles.load, profiles.deleted
    local deleted = {}
    for id, flag in pairs(profileDeleted or {}) do
        if not npcIds[id] then deleted[id] = flag end
    end
    factions.factions = Catalog.withoutIds(factionList, factionIds)
    profiles.profiles = Catalog.withoutIds(profileList, npcIds)
    profiles.deleted = deleted
    factions.load = function() return factions.factions end
    profiles.load = function() return profiles.profiles end
    local ran, loaded = pcall(Catalog.load)
    factions.factions, factions.load = factionList, factionLoad
    profiles.profiles, profiles.load, profiles.deleted = profileList, profileLoad, profileDeleted
    Catalog.current = current
    if not ran or type(loaded) ~= "table" then
        print("[A-Life] faction reset: add-on pack deletions not checked (" .. tostring(loaded) .. ")")
        return nil
    end
    local found = { factions = {}, npcs = {} }
    for id in pairs(factionIds) do
        if loaded.factions[id] ~= nil then found.factions[id] = true end
    end
    for id in pairs(npcIds) do
        if loaded.npcs[id] ~= nil then found.npcs[id] = true end
    end
    return found
end

-- shipped plus the pack ids, as one id table
function Catalog.withIds(shipped, ids)
    local all = {}
    for id, value in pairs(shipped) do all[id] = value end
    for id in pairs(ids) do all[id] = true end
    return all
end

function Catalog.deletedReason(factionId, profileId)
    local current = Catalog.current
    if current == nil then return nil end
    if current.deletedFactions and current.deletedFactions[factionId] then return "faction_deleted" end
    if current.deletedProfiles and current.deletedProfiles[profileId] then return "profile_deleted" end
    return nil
end

function Catalog.faction(id)
    if Catalog.network ~= nil and Catalog.network.factions[id] ~= nil then return Catalog.network.factions[id] end
    return Catalog.current and Catalog.current.factions[id] or nil
end

function Catalog.npc(id)
    if Catalog.network ~= nil and Catalog.network.npcs[id] ~= nil then return Catalog.network.npcs[id] end
    return Catalog.current and Catalog.current.npcs[id] or nil
end

function Catalog.randomFraction()
    if type(ZombRandFloat) == "function" then return ZombRandFloat(0, 1) end
    if type(ZombRand) == "function" then return ZombRand(1000000) / 1000000 end
    return 0.5
end

function Catalog.profileWeight(profile)
    local companions = ProjectALife.CompanionRules
    if companions ~= nil and type(companions.devHidden) == "function" and companions.devHidden(profile, nil) then return 0 end
    return math.max(0, tonumber(type(profile) == "table" and profile.general and profile.general.spawnWeight) or 1)
end

function Catalog.weightedProfile(roster, fraction)
    local total, last = 0, nil
    for _, profile in ipairs(roster or {}) do
        total = total + Catalog.profileWeight(profile)
    end
    if total <= 0 then return nil end
    local needle = math.max(0, math.min(0.999999999, tonumber(fraction) or Catalog.randomFraction())) * total
    for _, profile in ipairs(roster or {}) do
        local weight = Catalog.profileWeight(profile)
        if weight > 0 then
            last = profile; needle = needle - weight
            if needle < 0 then return profile end
        end
    end
    return last
end

function Catalog.reset(clearShipped)
    Catalog.current = nil
    if clearShipped == true then Catalog.shipped = nil end
end

return Catalog
