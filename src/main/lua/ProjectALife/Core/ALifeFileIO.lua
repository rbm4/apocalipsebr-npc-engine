require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.FileIO ~= nil then return ProjectALife.FileIO end

-- Loose file I/O for every A-Life file. PZ 42.23 adds getModStorage() (Zomboid/mod_storage/<modid>/, no append,
-- no subfolders) and redirects getFileWriter there. With getModStorage present and row pz4223_mod_storage on, files
-- go through it; otherwise every call is the plain getFileReader/getFileWriter call it replaced (42.22 path).
local FileIO = {
    row = "pz4223_mod_storage",
    fallbackModId = "ProjectALifeNPCs",
    appendCap = 262144,
    appendKeep = 196608,
    probeFile = "alife_storage_probe.txt",
    noticeFile = "alife_storage_notice.txt",
    importKeys = { "alife_custom_factions.ini", "alife_custom_profiles.ini", "alife_creator_folders.ini",
        "alife_deleted_profiles.ini", "alife_creator_help.ini", "alife_faction_code.txt", "alife_menu_prefs.ini",
        "alife_menu_quiet.ini", "alife_ui2_prefs.txt", "alife_ui_positions.ini", "alife_tracker_pos.txt",
        "alife_admin_spawn_presets.ini", "alife_admin_console.ini", "alife_marks.txt", "alife_marks_state.txt",
        "alife_gm_plan_state.txt", "alife_vehicle_excludes.txt", "alife_excluded_regions.txt",
        "alife_modloot_mods.txt", "alife_modloot_locations.txt", "alife_driving_routes_1.txt",
        "alife_driving_routes_2.txt", "alife_stamp_prefs.txt", "alife_builder_prefs.txt", "alife_bp_index.txt" },
    adapters = {},
    appendCache = {},
    tried = {},
    legacyKeys = {},
    missedNames = {},
    modFails = {},
    laterQueue = {},
    metrics = { reads = 0, writes = 0, appends = 0, trims = 0, imported = 0, missed = 0, failures = 0,
        modReads = 0, modFallbacks = 0, modFailed = 0, notices = 0, legacy = "unknown" },
}
ProjectALife.FileIO = FileIO

function FileIO.say(text)
    if type(FileIO.adapters.out) == "function" then return FileIO.adapters.out(text) end
    print(text)
end

-- ---------------------------------------------------------------- build version

function FileIO.versionText()
    if type(FileIO.adapters.version) == "function" then return tostring(FileIO.adapters.version() or "") end
    if FileIO.version ~= nil then return FileIO.version end
    local text = nil
    if type(getCore) == "function" then
        local okCore, core = pcall(getCore)
        if okCore and core ~= nil then
            if type(core.getVersion) == "function" then
                local ok, value = pcall(core.getVersion, core)
                if ok and value ~= nil then text = tostring(value) end
            end
            if (text == nil or string.match(text, "(%d+)%.(%d+)") == nil) and type(core.getGameVersion) == "function" then
                local ok, value = pcall(core.getGameVersion, core)
                if ok and value ~= nil then text = tostring(value) end
            end
        end
    end
    if text ~= nil and string.match(text, "(%d+)%.(%d+)") ~= nil then FileIO.version = text end
    return text or ""
end

-- first "major.minor" with a plausible major (40-99): "42.23.0-RC1 abc", "Build 42.24"; a date or hash never counts
function FileIO.pzVersion()
    for major, minor in string.gmatch(FileIO.versionText(), "(%d+)%.(%d+)") do
        local have = tonumber(major)
        if have ~= nil and have >= 40 and have <= 99 then return have, tonumber(minor) end
    end
    return nil, nil
end

-- unknown build reads as older
function FileIO.pzAtLeast(major, minor)
    local have, sub = FileIO.pzVersion()
    if have == nil or sub == nil then return false end
    if have ~= major then return have > major end
    return sub >= (minor or 0)
end

-- ---------------------------------------------------------------- mode

function FileIO.rowOn()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or type(lab.features) ~= "table" or lab.features[FileIO.row] == nil then return true end
    return lab.enabled(FileIO.row) == true
end

function FileIO.store()
    if FileIO.storeObj ~= nil then return FileIO.storeObj end
    if FileIO.storeFailed == true or type(getModStorage) ~= "function" then return nil end
    local ok, store = pcall(getModStorage)
    if not ok or store == nil or type(store.reader) ~= "function" or type(store.writer) ~= "function" then
        FileIO.storeFailed = true
        FileIO.say("[ALIFE-QA] FileIO getModStorage unusable (" .. tostring(store) .. "), using getFileReader/getFileWriter")
        return nil
    end
    FileIO.storeObj = store
    return store
end

function FileIO.storageMode()
    if type(getModStorage) ~= "function" then return false end
    if not FileIO.rowOn() then return false end
    return FileIO.store() ~= nil
end

function FileIO.reset()
    FileIO.storeObj, FileIO.storeFailed, FileIO.version, FileIO.legacy = nil, nil, nil, nil
    FileIO.appendCache, FileIO.tried, FileIO.missedNames, FileIO.modFails = {}, {}, {}, {}
    FileIO.checked, FileIO.noticeShown = nil, nil
end

function FileIO.canRead()
    return FileIO.storageMode() or type(getFileReader) == "function"
end

function FileIO.canWrite()
    return FileIO.storageMode() or type(getFileWriter) == "function"
end

-- ModStorage has no subfolders
function FileIO.storageName(name)
    return (string.gsub(tostring(name), "[/\\]", "_"))
end

function FileIO.flatNames()
    return FileIO.storageMode()
end

-- ---------------------------------------------------------------- wrappers (storage mode)

function FileIO.rReadLine(self)
    if self.raw == nil then return nil end
    return self.raw:readLine()
end

function FileIO.rClose(self)
    local raw = self.raw
    self.raw = nil
    if raw ~= nil and type(raw.close) == "function" then raw:close() end
end

function FileIO.emptyLine() return nil end
function FileIO.noop() end

function FileIO.wrapReader(raw)
    return { raw = raw, readLine = FileIO.rReadLine, close = FileIO.rClose }
end

function FileIO.wWrite(self, text)
    if self.raw == nil then return end
    self.raw:write(tostring(text))
end

function FileIO.wWriteln(self, text)
    FileIO.wWrite(self, tostring(text) .. "\n")
end

function FileIO.wClose(self)
    local raw = self.raw
    self.raw = nil
    if raw ~= nil and type(raw.close) == "function" then raw:close() end
end

function FileIO.has(store, key)
    if type(store.exists) == "function" then
        local ok, found = pcall(store.exists, store, key)
        if ok then return found == true end
    end
    local ok, raw = pcall(store.reader, store, key)
    if not ok or raw == nil then return false end
    if type(raw.close) == "function" then pcall(raw.close, raw) end
    return true
end

function FileIO.fail(kind, key, why)
    FileIO.metrics.failures = FileIO.metrics.failures + 1
    FileIO.lastFailure = kind .. ":" .. tostring(key) .. ":" .. tostring(why)
    if FileIO.metrics.failures <= 8 then
        FileIO.say("[ALIFE-QA] FileIO " .. kind .. " failed file=" .. tostring(key) .. " why=" .. tostring(why))
    end
end

function FileIO.openStorageReader(store, key)
    local ok, raw = pcall(store.reader, store, key)
    if not ok then
        FileIO.fail("read", key, raw)
        return nil
    end
    if raw == nil then return nil end
    if type(raw.readLine) ~= "function" then
        FileIO.fail("read", key, "reader_without_readLine")
        if type(raw.close) == "function" then pcall(raw.close, raw) end
        return nil
    end
    FileIO.metrics.reads = FileIO.metrics.reads + 1
    return FileIO.wrapReader(raw)
end

function FileIO.openStorageWriter(store, key)
    local ok, raw = pcall(store.writer, store, key)
    if not ok or raw == nil or type(raw.write) ~= "function" then
        FileIO.fail("write", key, raw)
        return nil
    end
    FileIO.metrics.writes = FileIO.metrics.writes + 1
    return { raw = raw, write = FileIO.wWrite, writeln = FileIO.wWriteln, close = FileIO.wClose }
end

-- ---------------------------------------------------------------- open (same signatures as the engine calls)

function FileIO.reader(name, create)
    if not FileIO.storageMode() then return getFileReader(name, create) end
    local store, key = FileIO.store(), FileIO.storageName(name)
    if FileIO.legacyKeys[key] == true then return FileIO.legacyReader(name, create) end
    if not FileIO.has(store, key) then
        FileIO.importLegacy(name)
        if not FileIO.has(store, key) then
            if create == true then return { readLine = FileIO.emptyLine, close = FileIO.noop } end
            return nil
        end
    end
    return FileIO.openStorageReader(store, key)
end

function FileIO.writer(name, create, append)
    if not FileIO.storageMode() then return getFileWriter(name, create, append) end
    local store, key = FileIO.store(), FileIO.storageName(name)
    if append == true then return FileIO.appendWriter(store, key, name) end
    FileIO.appendCache[key] = nil
    if FileIO.legacyKeys[key] == true then return FileIO.legacyWriter(name, key, create, false) end
    local writer = FileIO.openStorageWriter(store, key)
    if writer ~= nil then return writer end
    return FileIO.legacyWriter(name, key, create, false)
end

-- ModStorage refused this file (name rule, error): keep it on getFileReader/getFileWriter for the session
function FileIO.legacyWriter(name, key, create, append)
    if type(getFileWriter) ~= "function" then return nil end
    if FileIO.legacyKeys[key] ~= true then
        FileIO.legacyKeys[key] = true
        FileIO.say("[ALIFE-QA] FileIO ModStorage refused " .. tostring(key) .. ", using getFileWriter")
    end
    local ok, writer = pcall(getFileWriter, name, create ~= false, append == true)
    if ok then return writer end
    return nil
end

function FileIO.legacyReader(name, create)
    if type(getFileReader) ~= "function" then return nil end
    local ok, reader = pcall(getFileReader, name, create)
    if ok then return reader end
    return nil
end

-- ---------------------------------------------------------------- append (storage mode: buffer + rewrite, bounded)

function FileIO.loadTail(store, key, name)
    local cache = { chunks = {}, bytes = 0 }
    if not FileIO.has(store, key) then FileIO.importLegacy(name) end
    if FileIO.has(store, key) then
        local reader = FileIO.openStorageReader(store, key)
        if reader ~= nil then
            while true do
                local ok, line = pcall(reader.readLine, reader)
                if not ok or line == nil then break end
                local chunk = tostring(line) .. "\n"
                cache.chunks[#cache.chunks + 1] = chunk
                cache.bytes = cache.bytes + #chunk
            end
            pcall(reader.close, reader)
        end
    end
    FileIO.trim(cache)
    return cache
end

function FileIO.trim(cache)
    if cache.bytes <= FileIO.appendCap then return false end
    local drop, bytes = 0, cache.bytes
    while bytes > FileIO.appendKeep and drop < #cache.chunks - 1 do
        drop = drop + 1
        bytes = bytes - #cache.chunks[drop]
    end
    if drop == 0 then return false end
    local kept = {}
    for index = drop + 1, #cache.chunks do kept[#kept + 1] = cache.chunks[index] end
    cache.chunks, cache.bytes = kept, bytes
    FileIO.metrics.trims = FileIO.metrics.trims + 1
    return true
end

function FileIO.aWrite(self, text)
    local chunk = tostring(text)
    self.pending[#self.pending + 1] = chunk
end

function FileIO.aWriteln(self, text)
    FileIO.aWrite(self, tostring(text) .. "\n")
end

function FileIO.aClose(self)
    if self.closed == true then return end
    self.closed = true
    local cache = FileIO.appendCache[self.key]
    if cache == nil then
        cache = FileIO.loadTail(self.store, self.key, self.name)
        FileIO.appendCache[self.key] = cache
    end
    for index = 1, #self.pending do
        cache.chunks[#cache.chunks + 1] = self.pending[index]
        cache.bytes = cache.bytes + #self.pending[index]
    end
    FileIO.trim(cache)
    local writer = nil
    if FileIO.legacyKeys[self.key] ~= true then writer = FileIO.openStorageWriter(self.store, self.key) end
    if writer == nil then writer = FileIO.legacyWriter(self.name, self.key, true, false) end
    if writer == nil then
        FileIO.appendCache[self.key] = nil
        return
    end
    FileIO.metrics.appends = FileIO.metrics.appends + 1
    writer:write(table.concat(cache.chunks))
    writer:close()
end

function FileIO.appendWriter(store, key, name)
    return { store = store, key = key, name = name, pending = {}, write = FileIO.aWrite, writeln = FileIO.aWriteln, close = FileIO.aClose }
end

-- ---------------------------------------------------------------- whole-file helpers

function FileIO.exists(name)
    if FileIO.storageMode() then
        local store, key = FileIO.store(), FileIO.storageName(name)
        if FileIO.has(store, key) then return true end
        FileIO.importLegacy(name)
        return FileIO.has(store, key)
    end
    if type(getFileReader) ~= "function" then return false end
    local ok, reader = pcall(getFileReader, name, false)
    if not ok or reader == nil then return false end
    if type(reader.close) == "function" then pcall(reader.close, reader) end
    return true
end

function FileIO.readLines(name)
    if not FileIO.canRead() then return nil end
    local ok, reader = pcall(FileIO.reader, name, false)
    if not ok or reader == nil then return nil end
    local lines = {}
    while true do
        local okLine, line = pcall(reader.readLine, reader)
        if not okLine or line == nil then break end
        lines[#lines + 1] = tostring(line)
    end
    pcall(reader.close, reader)
    return lines
end

function FileIO.read(name)
    local lines = FileIO.readLines(name)
    if lines == nil then return nil end
    return table.concat(lines, "\n")
end

function FileIO.write(name, text)
    if not FileIO.canWrite() then return false end
    local ok, writer = pcall(FileIO.writer, name, true, false)
    if not ok or writer == nil then return false end
    local wrote = pcall(writer.write, writer, tostring(text))
    local closed = pcall(writer.close, writer)
    return wrote and closed
end

-- legacy: the engine append; storage: buffered rewrite capped at appendCap bytes
function FileIO.appendLines(name, lines)
    if not FileIO.canWrite() or type(lines) ~= "table" then return false end
    local ok, writer = pcall(FileIO.writer, name, true, true)
    if not ok or writer == nil then return false end
    local wrote = true
    for index = 1, #lines do
        if not pcall(writer.write, writer, tostring(lines[index]) .. "\n") then
            wrote = false
            break
        end
    end
    local closed = pcall(writer.close, writer)
    return wrote and closed
end

-- ---------------------------------------------------------------- legacy import (storage mode)

-- ok = getFileReader still reads Zomboid/Lua; redirected = it reads mod_storage too; blocked/missing = no way in
function FileIO.legacyState()
    if FileIO.legacy ~= nil then return FileIO.legacy end
    local state = "ok"
    if type(getFileReader) ~= "function" then
        state = "missing"
    else
        local store = FileIO.store()
        local token = "alife-probe " .. tostring(type(getTimestampMs) == "function" and getTimestampMs() or 0)
        local writer = store ~= nil and FileIO.openStorageWriter(store, FileIO.probeFile) or nil
        if writer ~= nil then
            pcall(writer.write, writer, token .. "\n")
            pcall(writer.close, writer)
        end
        local ok, reader = pcall(getFileReader, FileIO.probeFile, false)
        if not ok then
            state = "blocked"
        elseif reader ~= nil then
            local okLine, line = false, nil
            if type(reader.readLine) == "function" then okLine, line = pcall(reader.readLine, reader) end
            if type(reader.close) == "function" then pcall(reader.close, reader) end
            if okLine and tostring(line) == token then state = "redirected" end
        end
    end
    FileIO.legacy = state
    FileIO.metrics.legacy = state
    return state
end

-- row b4223_storage_import: dedicated server Creator stores and the ending volume stash are boot-imported too
FileIO.moreKeys = { "alife_server_factions.ini", "alife_server_profiles.ini", "alife_server_deleted_profiles.ini",
    "alife_ending_volumes.txt" }

function FileIO.importMore()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("b4223_storage_import") == true
end

-- a redirected getFileReader returned a file mod_storage does not hold: it still reads Zomboid/Lua behind mod_storage
function FileIO.fallbackFound()
    FileIO.legacy = "ok"
    FileIO.metrics.legacy = "fallback"
    FileIO.metrics.missed = 0
    FileIO.missedNames = {}
    FileIO.say("[ALIFE-QA] FileIO getFileReader reads mod_storage first and Zomboid/Lua behind it: importing the old files")
end

function FileIO.isKey(name)
    for _, key in ipairs(FileIO.importKeys) do
        if key == name then return true end
    end
    if not FileIO.importMore() then return false end
    for _, key in ipairs(FileIO.moreKeys) do
        if key == name then return true end
    end
    return false
end

function FileIO.importLegacy(name)
    if not FileIO.storageMode() then return false end
    local key = FileIO.storageName(name)
    if FileIO.tried[key] == true then return false end
    FileIO.tried[key] = true
    local state = FileIO.legacyState()
    local probing = state == "redirected" and string.find(tostring(name), "[/\\]") == nil and FileIO.importMore()
    if state ~= "ok" and not probing then
        FileIO.missed(name, state)
        return false
    end
    local ok, reader = pcall(getFileReader, name, false)
    if not ok then
        FileIO.missed(name, "blocked")
        return false
    end
    if reader == nil or type(reader.readLine) ~= "function" then
        if probing then FileIO.missed(name, state) end
        return false
    end
    if probing then FileIO.fallbackFound() end
    local lines, readFailed = {}, false
    while true do
        local okLine, line = pcall(reader.readLine, reader)
        if not okLine then readFailed = true end
        if not okLine or line == nil then break end
        lines[#lines + 1] = tostring(line)
    end
    if type(reader.close) == "function" then pcall(reader.close, reader) end
    if readFailed then
        FileIO.fail("import", key, "read")
        return false
    end
    local store = FileIO.store()
    local writer = FileIO.openStorageWriter(store, key)
    if writer == nil then return false end
    local text = table.concat(lines, "\n")
    if #lines > 0 then text = text .. "\n" end
    local wrote = pcall(writer.write, writer, text)
    pcall(writer.close, writer)
    if not wrote or not FileIO.has(store, key) then
        FileIO.fail("import", key, "write")
        return false
    end
    FileIO.metrics.imported = FileIO.metrics.imported + 1
    FileIO.say("[ALIFE-QA] FileIO imported " .. FileIO.legacyPath(name) .. " -> " .. FileIO.displayPath(name)
        .. " lines=" .. tostring(#lines))
    return true
end

function FileIO.missed(name, why)
    if not FileIO.isKey(name) then return end
    FileIO.metrics.missed = FileIO.metrics.missed + 1
    FileIO.missedNames[#FileIO.missedNames + 1] = name
    if FileIO.metrics.missed == 1 then
        FileIO.say("[ALIFE-QA] FileIO cannot read the old A-Life files (" .. tostring(why) .. "): copy them by hand from "
            .. FileIO.legacyDir() .. " to " .. FileIO.storageDir() .. ", first missing " .. tostring(name))
    end
    FileIO.hook()
end

-- ---------------------------------------------------------------- shown paths

function FileIO.modId()
    local catalog = ProjectALife.Catalog
    if type(catalog) == "table" and type(catalog.MOD_ID) == "string" and catalog.MOD_ID ~= "" then return catalog.MOD_ID end
    return FileIO.fallbackModId
end

function FileIO.legacyDir() return "Zomboid/Lua" end
function FileIO.storageDir() return "Zomboid/mod_storage/" .. FileIO.modId() end

function FileIO.displayDir()
    if FileIO.storageMode() then return FileIO.storageDir() end
    return FileIO.legacyDir()
end

function FileIO.displayPath(name)
    if FileIO.storageMode() then return FileIO.storageDir() .. "/" .. FileIO.storageName(name) end
    return FileIO.legacyDir() .. "/" .. tostring(name)
end

function FileIO.legacyPath(name) return FileIO.legacyDir() .. "/" .. tostring(name) end

-- storage mode only: one guarded getMyDocumentFolder call per session (42.23 may refuse it to mods)
function FileIO.docFolder()
    if FileIO.docTried == true then return FileIO.doc end
    FileIO.docTried = true
    local read = nil
    if type(getMyDocumentFolder) == "function" then
        read = getMyDocumentFolder
    elseif type(Core) == "table" and type(Core.getMyDocumentFolder) == "function" then
        read = Core.getMyDocumentFolder
    end
    if read == nil then return nil end
    local ok, folder = pcall(read)
    if ok and type(folder) == "string" and folder ~= "" then FileIO.doc = folder end
    return FileIO.doc
end

-- absolute data folder under the Zomboid folder
function FileIO.dataDirIn(zomboid, separator)
    if FileIO.storageMode() then return zomboid .. separator .. "mod_storage" .. separator .. FileIO.modId() end
    return zomboid .. separator .. "Lua"
end

-- ---------------------------------------------------------------- shipped files (getModFileReader)

function FileIO.tryModReader(modId, path, three)
    local ok, reader
    if three then ok, reader = pcall(getModFileReader, modId, path, false)
    else ok, reader = pcall(getModFileReader, modId, path) end
    if ok and reader ~= nil then return reader end
    return nil
end

-- 42.22: the 3-argument call only. Newer builds: 3-arg, 2-arg, then the path with/without the common/ prefix.
function FileIO.modReader(modId, path)
    if type(getModFileReader) ~= "function" then return nil end
    FileIO.metrics.modReads = FileIO.metrics.modReads + 1
    if not (FileIO.storageMode() or FileIO.pzAtLeast(42, 23)) then return getModFileReader(modId, path, false) end
    local reader = FileIO.tryModReader(modId, path, true) or FileIO.tryModReader(modId, path, false)
    if reader ~= nil then return reader end
    local text = tostring(path)
    local other = string.sub(text, 1, 7) == "common/" and string.sub(text, 8) or "common/" .. text
    reader = FileIO.tryModReader(modId, other, true) or FileIO.tryModReader(modId, other, false)
    if reader ~= nil then FileIO.metrics.modFallbacks = FileIO.metrics.modFallbacks + 1 end
    return reader
end

-- a shipped data file the mod cannot run without was not read: say it loudly, once per kind
function FileIO.modReadFailed(kind, modId, path, why)
    kind = tostring(kind)
    FileIO.metrics.modFailed = FileIO.metrics.modFailed + 1
    if FileIO.modFails[kind] ~= nil then return false end
    local line = "[ALIFE-QA] CatalogReadFailed kind=" .. kind .. " mod=" .. tostring(modId) .. " path=" .. tostring(path)
        .. " why=" .. tostring(why) .. " build=" .. FileIO.versionText()
    FileIO.modFails[kind] = line
    FileIO.lastFailure = line
    FileIO.say(line)
    local box = ProjectALife.BlackBox
    if type(box) == "table" and type(box.echo) == "function" then pcall(box.echo, "CatalogReadFailed", line) end
    FileIO.hook()
    return true
end

-- ---------------------------------------------------------------- next tick

function FileIO.later(fn)
    if type(fn) ~= "function" then return false end
    FileIO.laterQueue[#FileIO.laterQueue + 1] = fn
    if FileIO.laterEvent ~= nil then return true end
    local event = nil
    if type(Events) == "table" then event = Events.OnTickEvenPaused or Events.OnTick end
    if event == nil or type(event.Add) ~= "function" then
        FileIO.runLater()
        return false
    end
    FileIO.laterEvent = event
    event.Add(FileIO.runLater)
    return true
end

function FileIO.runLater()
    local event = FileIO.laterEvent
    FileIO.laterEvent = nil
    if event ~= nil and type(event.Remove) == "function" then event.Remove(FileIO.runLater) end
    local queue = FileIO.laterQueue
    FileIO.laterQueue = {}
    for index = 1, #queue do
        local ok, failure = pcall(queue[index])
        if not ok then FileIO.say("[A-Life] FileIO.later: " .. tostring(failure)) end
    end
end

-- ---------------------------------------------------------------- notice + QA line (storage mode or a failed read)

function FileIO.noticeText()
    local doc = FileIO.docFolder()
    local from, to = FileIO.legacyDir(), FileIO.storageDir()
    if doc ~= nil then
        local separator = string.find(doc, "\\", 1, true) ~= nil and "\\" or "/"
        from = doc .. separator .. "Lua"
        to = doc .. separator .. "mod_storage" .. separator .. FileIO.modId()
    end
    return "Project A-Life: this game build keeps mod files in a new folder.\n"
        .. "A-Life could not read its older files (factions, NPCs, settings).\n"
        .. "If you used A-Life before, quit the game and copy every alife_* file\n"
        .. "from: " .. from .. "\nto: " .. to .. "\nthen start the game again. This notice shows once."
end

function FileIO.adminHere()
    if type(isServer) == "function" and isServer() == true then return false end
    if type(isClient) ~= "function" or isClient() ~= true then return true end
    local player = type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil
    if player == nil or type(player.getAccessLevel) ~= "function" then return false end
    local level = tostring(player:getAccessLevel() or "")
    return level ~= "" and string.lower(level) ~= "none"
end

function FileIO.showNotice()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("pz4223_storage_notice") ~= true then return false end
    if FileIO.noticeShown == true or FileIO.metrics.missed == 0 or not FileIO.storageMode() then return false end
    if not FileIO.adminHere() then return false end
    local store = FileIO.store()
    if FileIO.has(store, FileIO.noticeFile) then
        FileIO.noticeShown = true
        return false
    end
    local compat = ProjectALife.ModCompat
    local dialog = ISModalDialog
    if type(compat) ~= "table" or type(compat.openNotice) ~= "function" or type(dialog) ~= "table"
            or type(dialog.new) ~= "function" or type(getCore) ~= "function" then return false end
    FileIO.noticeShown = true
    local ok, failure = pcall(compat.openNotice, dialog, FileIO.noticeText())
    if not ok then
        FileIO.say("[A-Life] FileIO notice failed: " .. tostring(failure))
        return false
    end
    FileIO.metrics.notices = FileIO.metrics.notices + 1
    local writer = FileIO.openStorageWriter(store, FileIO.noticeFile)
    if writer ~= nil then
        pcall(writer.write, writer, "shown " .. FileIO.versionText() .. "\n")
        pcall(writer.close, writer)
    end
    return true
end

function FileIO.checkLegacy()
    if FileIO.checked == true or not FileIO.storageMode() then return false end
    FileIO.checked = true
    local store = FileIO.store()
    for _, name in ipairs(FileIO.importKeys) do
        if not FileIO.has(store, name) then FileIO.importLegacy(name) end
    end
    if FileIO.importMore() then
        for _, name in ipairs(FileIO.moreKeys) do
            if not FileIO.has(store, name) then FileIO.importLegacy(name) end
        end
    end
    return true
end

function FileIO.qaName()
    local window = ALifeDebugSpawnerWindow
    if type(window) ~= "table" or type(window.clientQANames) ~= "table" then return false end
    for _, name in ipairs(window.clientQANames) do
        if name == "FileIO" then return false end
    end
    window.clientQANames[#window.clientQANames + 1] = "FileIO"
    return true
end

function FileIO.onStart()
    FileIO.checkLegacy()
    FileIO.qaName()
    FileIO.showNotice()
end

function FileIO.hook()
    if FileIO.hooked == true or type(Events) ~= "table" then return false end
    FileIO.hooked = true
    for _, name in ipairs({ "OnGameStart", "OnMainMenuEnter", "OnServerStarted" }) do
        local event = Events[name]
        if event ~= nil and type(event.Add) == "function" then event.Add(FileIO.onStart) end
    end
    return true
end

if type(getModStorage) == "function" then FileIO.hook() end

return FileIO
