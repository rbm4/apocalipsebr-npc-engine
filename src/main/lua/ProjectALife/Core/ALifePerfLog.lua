require "ProjectALife/Core/ALifeProfiler"
require "ProjectALife/Core/ALifeDiagGate"
require "ProjectALife/Core/ALifeFileIO"
ProjectALife = ProjectALife or {}

if ProjectALife.PerfLog ~= nil then return ProjectALife.PerfLog end

local PerfLog = {
    devBuildId = "ProjectALifeDevBuild",
    devBuildId2 = "ProjectALifeDevBuild2",
    fileName = "alife_perf_log.txt",
    serverFileName = "alife_perf_log_server.txt",
    keep = 3,
    settings = { enabled = true, windowMs = 10000, minuteWindows = 6, loudEvery = 6, maxBytes = 4194304,
        spikeMs = 50, spikesPerWindow = 12, topCount = 8, pendingCap = 400, sliceLines = 400, sliceBytes = 65536,
        gcDropKb = 8192, uiTries = 40, failLimit = 5 },
    edges = { 8, 12, 17, 25, 34, 50, 100, 250 },
    hist = { 0, 0, 0, 0, 0, 0, 0, 0, 0 },
    adapters = {},
    pending = {},
    wrapped = {},
    squadSeen = {},
    started = false,
    stopped = false,
    sid = nil,
    file = nil,
    bytes = nil,
    job = nil,
    uiTries = 0,
    spikes = 0,
    windowSpikes = 0,
    lastMemKb = nil,
    failures = 0,
    minute = { n = 0, fpsSum = 0, fpsMin = 0, gapMax = 0, over50 = 0, frames = 0, spikes = 0, slot = {}, tick = {}, hnd = {}, ui = {} },
    session = { windows = 0, frames = 0, fpsSum = 0, gapMax = 0, spikes = 0, gcSpikes = 0, lines = 0, over50 = 0 },
    metrics = { writes = 0, writeFails = 0, rotations = 0, dropped = 0, lines = 0, uiWrapped = 0 },
}
ProjectALife.PerfLog = PerfLog

function PerfLog.devBuild()
    if type(PerfLog.adapters.devBuild) == "function" then return PerfLog.adapters.devBuild() == true end
    local catalog = ProjectALife.Catalog
    return type(catalog) == "table" and catalog.MOD_ID == PerfLog.devBuildId or type(catalog) == "table" and catalog.MOD_ID == PerfLog.devBuildId2
end

function PerfLog.serverQuiet()
    local sd = ProjectALife.ServerDiag
    return sd ~= nil and sd.quiet() == true
end

function PerfLog.enabled()
    return PerfLog.settings.enabled == true and PerfLog.devBuild() and not PerfLog.serverQuiet() and (ProjectALife.DiagGate == nil or ProjectALife.DiagGate.on() == true)
end

function PerfLog.keepsDiagnostics()
    return PerfLog.enabled()
end

function PerfLog.writerFor(name, append)
    if type(PerfLog.adapters.writer) == "function" then return PerfLog.adapters.writer(name, append) end
    if not ProjectALife.FileIO.canWrite() then return nil end
    return ProjectALife.FileIO.writer(name, true, append == true)
end

function PerfLog.readerFor(name)
    if type(PerfLog.adapters.reader) == "function" then return PerfLog.adapters.reader(name) end
    if not ProjectALife.FileIO.canRead() then return nil end
    return ProjectALife.FileIO.reader(name, false)
end

function PerfLog.putText(name, text, append)
    local writer = PerfLog.writerFor(name, append)
    if writer == nil then return false end
    local ok = pcall(writer.write, writer, text)
    pcall(writer.close, writer)
    return ok
end

function PerfLog.copyName(index)
    local base = PerfLog.file
    if index == 0 then return base end
    return string.gsub(base, "%.txt$", "") .. "." .. tostring(index) .. ".txt"
end

function PerfLog.memKb()
    if type(PerfLog.adapters.memKb) == "function" then return PerfLog.adapters.memKb() end
    if type(collectgarbage) ~= "function" or PerfLog.memBroken == true then return nil end
    local ok, kb = pcall(collectgarbage, "count")
    if not ok then
        PerfLog.memBroken = true
        return nil
    end
    return tonumber(kb)
end

function PerfLog.count(list)
    if list == nil or type(list.size) ~= "function" then return 0 end
    return list:size()
end

function PerfLog.worldCounts()
    if type(PerfLog.adapters.world) == "function" then return PerfLog.adapters.world() end
    local cell = type(getCell) == "function" and getCell() or nil
    if cell == nil then return 0, 0 end
    local zombies = type(cell.getZombieList) == "function" and cell:getZombieList() or nil
    local vehicles = type(cell.getVehicles) == "function" and cell:getVehicles() or nil
    return PerfLog.count(zombies), PerfLog.count(vehicles)
end

function PerfLog.worldHours()
    if type(PerfLog.adapters.hours) == "function" then return PerfLog.adapters.hours() end
    local time = type(getGameTime) == "function" and getGameTime() or nil
    if time == nil or type(time.getWorldAgeHours) ~= "function" then return 0 end
    return tonumber(time:getWorldAgeHours()) or 0
end

function PerfLog.wallText()
    if type(PerfLog.adapters.wall) == "function" then return PerfLog.adapters.wall() end
    if type(os) == "table" and type(os.date) == "function" then
        local ok, text = pcall(os.date, "%Y%m%d-%H%M%S")
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    return tostring(ProjectALife.Profiler.nowMs())
end

function PerfLog.buildText()
    local catalog = ProjectALife.Catalog
    local version = ProjectALife.Version
    local number = type(version) == "table" and type(version.number) == "function" and version.number() or "unknown"
    local stamp = type(catalog) == "table" and type(catalog.BUILD_STAMP) == "string" and catalog.BUILD_STAMP or ""
    local id = type(catalog) == "table" and catalog.MOD_ID or "?"
    return tostring(id) .. "/" .. tostring(number) .. (stamp ~= "" and ("+" .. stamp) or "")
end

function PerfLog.num(value, digits)
    return string.format("%." .. tostring(digits or 1) .. "f", tonumber(value) or 0)
end

function PerfLog.clean(name)
    return (string.gsub(tostring(name), "[%s;:=|]", "/"))
end

function PerfLog.push(line)
    local pending = PerfLog.pending
    if #pending >= PerfLog.settings.pendingCap then
        table.remove(pending, 1)
        PerfLog.metrics.dropped = PerfLog.metrics.dropped + 1
    end
    pending[#pending + 1] = line
    PerfLog.metrics.lines = PerfLog.metrics.lines + 1
end

function PerfLog.rowsText(rows, limit)
    local parts = {}
    for index = 1, math.min(limit, #rows) do
        local row = rows[index]
        parts[#parts + 1] = PerfLog.clean(row.name) .. ":" .. PerfLog.num(row.perSec, 1) .. ":" .. PerfLog.num(row.per, 3)
            .. ":" .. PerfLog.num(row.callsPerSec or 0, 0)
    end
    if #parts == 0 then return "-" end
    return table.concat(parts, ";")
end

function PerfLog.splitRows(summary)
    local slots, ticks = {}, {}
    local rows = summary.rows
    for index = 1, #rows do
        local row = rows[index]
        row.callsPerSec = (tonumber(row.calls) or 0) / summary.windowS
        if row.unit == "f" then slots[#slots + 1] = row else ticks[#ticks + 1] = row end
    end
    return slots, ticks
end

function PerfLog.squadCount()
    local registry = ProjectALife.ActorRegistry
    local records = registry ~= nil and type(registry.records) == "table" and registry.records or nil
    local seen = PerfLog.squadSeen
    for key in pairs(seen) do seen[key] = nil end
    if records == nil then return 0, 0, 0 end
    local squads, active, total = 0, 0, 0
    for _, actor in pairs(records) do
        if type(actor) == "table" and actor.lifecycle ~= "dead" then
            total = total + 1
            if actor.lifecycle == "active" then active = active + 1 end
            local memory = actor.memory
            local key = type(memory) == "table" and (memory.groupId or memory.squadId) or nil
            if key ~= nil and seen[key] == nil then
                seen[key] = true
                squads = squads + 1
            end
        end
    end
    return total, active, squads
end

function PerfLog.p95(frames)
    local hist, edges = PerfLog.hist, PerfLog.edges
    local total = 0
    for index = 1, #hist do total = total + hist[index] end
    if total <= 0 then return 0 end
    local want, seen = total * 0.95, 0
    for index = 1, #hist do
        seen = seen + hist[index]
        if seen >= want then return edges[index] or edges[#edges] end
    end
    return 0
end

function PerfLog.clearHist()
    local hist = PerfLog.hist
    for index = 1, #hist do hist[index] = 0 end
end

function PerfLog.memText()
    local kb = PerfLog.memKb()
    if kb == nil then return "mem=na" end
    PerfLog.lastMemKb = kb
    return "mem=" .. PerfLog.num(kb / 1024, 1)
end

function PerfLog.addMinute(group, rows, windowS)
    local into = PerfLog.minute[group]
    for index = 1, #rows do
        local row = rows[index]
        into[row.name] = (into[row.name] or 0) + row.perSec
    end
end

function PerfLog.minuteText(group, count)
    local rows = {}
    for name, sum in pairs(PerfLog.minute[group]) do rows[#rows + 1] = { name = name, perSec = sum / count } end
    table.sort(rows, function(left, right)
        if left.perSec ~= right.perSec then return left.perSec > right.perSec end
        return left.name < right.name
    end)
    local parts = {}
    for index = 1, math.min(PerfLog.settings.topCount, #rows) do
        parts[#parts + 1] = PerfLog.clean(rows[index].name) .. ":" .. PerfLog.num(rows[index].perSec, 1)
    end
    if #parts == 0 then return "-" end
    return table.concat(parts, ";")
end

function PerfLog.clearMinute()
    local minute = PerfLog.minute
    minute.n, minute.fpsSum, minute.fpsMin, minute.gapMax, minute.over50, minute.frames, minute.spikes = 0, 0, 0, 0, 0, 0, 0
    for _, group in ipairs({ "slot", "tick", "hnd", "ui" }) do
        local into = minute[group]
        for name in pairs(into) do into[name] = nil end
    end
end

function PerfLog.minuteLine(kind, reason)
    local minute = PerfLog.minute
    local count = minute.n
    if count < 1 then return nil end
    local text = kind .. " sid=" .. PerfLog.sid .. " t=" .. PerfLog.num(PerfLog.elapsedS(), 0)
    if reason ~= nil then text = text .. " why=" .. reason end
    return text .. " n=" .. tostring(count) .. " fps=" .. PerfLog.num(minute.fpsSum / count, 1) .. "/" .. PerfLog.num(minute.fpsMin, 1)
        .. " gapmax=" .. PerfLog.num(minute.gapMax, 0) .. " o50=" .. tostring(minute.over50) .. " spikes=" .. tostring(minute.spikes)
        .. " " .. PerfLog.memText()
        .. " slot=" .. PerfLog.minuteText("slot", count) .. " tick=" .. PerfLog.minuteText("tick", count)
        .. " hnd=" .. PerfLog.minuteText("hnd", count) .. " ui=" .. PerfLog.minuteText("ui", count)
end

function PerfLog.elapsedS()
    local started = PerfLog.startedAtMs
    if started == nil then return 0 end
    return (ProjectALife.Profiler.nowMs() - started) / 1000
end

function PerfLog.noteMinute(summary, slots, ticks)
    local minute = PerfLog.minute
    minute.n = minute.n + 1
    minute.fpsSum = minute.fpsSum + summary.fps
    if minute.n == 1 or summary.fps < minute.fpsMin then minute.fpsMin = summary.fps end
    if summary.gapMax > minute.gapMax then minute.gapMax = summary.gapMax end
    minute.over50 = minute.over50 + summary.gapOver50
    minute.frames = minute.frames + summary.frames
    minute.spikes = minute.spikes + PerfLog.windowSpikes
    PerfLog.addMinute("slot", slots)
    PerfLog.addMinute("tick", ticks)
    PerfLog.addMinute("hnd", summary.handlers)
    PerfLog.addMinute("ui", summary.ui)
    local session = PerfLog.session
    session.windows = session.windows + 1
    session.frames = session.frames + summary.frames
    session.fpsSum = session.fpsSum + summary.fps
    session.over50 = session.over50 + summary.gapOver50
    if summary.gapMax > session.gapMax then session.gapMax = summary.gapMax end
end

function PerfLog.intervalLine(summary, slots, ticks, spent)
    local census = summary.census
    local zombies, vehicles = PerfLog.worldCounts()
    local total, active, squads = PerfLog.squadCount()
    local line = "I sid=" .. PerfLog.sid .. " t=" .. PerfLog.num(PerfLog.elapsedS(), 0) .. " wh=" .. PerfLog.num(PerfLog.worldHours(), 2)
        .. " fps=" .. PerfLog.num(summary.fps, 1)
        .. " gap=" .. PerfLog.num(summary.gapAvg, 1) .. "/" .. PerfLog.num(PerfLog.p95(), 0) .. "/" .. PerfLog.num(summary.gapMax, 0)
        .. " o33=" .. tostring(summary.gapOver33) .. " o50=" .. tostring(summary.gapOver50)
        .. " frames=" .. tostring(summary.frames) .. " smp=" .. tostring(summary.sampled)
        .. " modms=" .. PerfLog.num(summary.frameMs, 2) .. " " .. PerfLog.memText()
        .. " zed=" .. tostring(zombies) .. " veh=" .. tostring(vehicles)
        .. " npc=" .. tostring(census.bodies) .. "/" .. tostring(active) .. "/" .. tostring(squads)
        .. " reg=" .. tostring(total) .. " exec=" .. tostring(census.executed)
        .. " spikes=" .. tostring(PerfLog.windowSpikes) .. " logms=" .. tostring(spent)
    local top = PerfLog.settings.topCount
    return line .. " slot=" .. PerfLog.rowsText(slots, top) .. " tick=" .. PerfLog.rowsText(ticks, top)
        .. " hnd=" .. PerfLog.rowsText(summary.handlers, top) .. " ui=" .. PerfLog.rowsText(summary.ui, top)
end

function PerfLog.dashOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf3_dash") == true
end

function PerfLog.dashByMs(a, b)
    return a.ms > b.ms
end

function PerfLog.dashNote(summary, ticks)
    local dash = PerfLog.dash
    if dash == nil then
        dash = { windows = 0, sums = {}, latest = {}, memMaxMb = 0 }
        PerfLog.dash = dash
    end
    dash.windows = dash.windows + 1
    local list = {}
    local groups = { { "tick:", ticks }, { "hnd:", summary.handlers }, { "ui:", summary.ui } }
    for index = 1, #groups do
        local prefix, rows = groups[index][1], groups[index][2]
        for at = 1, #(rows or {}) do
            local row = rows[at]
            local name = prefix .. PerfLog.clean(row.name)
            local ms = tonumber(row.perSec) or 0
            dash.sums[name] = (dash.sums[name] or 0) + ms
            list[#list + 1] = { name = name, ms = ms }
        end
    end
    table.sort(list, PerfLog.dashByMs)
    local latest = {}
    for index = 1, math.min(5, #list) do latest[index] = list[index] end
    dash.latest = latest
    local kb = PerfLog.lastMemKb or PerfLog.memKb()
    if kb ~= nil and kb / 1024 > dash.memMaxMb then dash.memMaxMb = kb / 1024 end
end

function PerfLog.dashTopText(rows)
    local parts = {}
    for index = 1, #rows do parts[#parts + 1] = rows[index].name .. ":" .. PerfLog.num(rows[index].ms, 1) end
    if #parts == 0 then return "-" end
    return table.concat(parts, ";")
end

function PerfLog.dashLine()
    local dash = PerfLog.dash
    if dash == nil or dash.windows == 0 then return "perf none yet" end
    local average = {}
    for name, total in pairs(dash.sums) do average[#average + 1] = { name = name, ms = total / dash.windows } end
    table.sort(average, PerfLog.dashByMs)
    local top = {}
    for index = 1, math.min(5, #average) do top[index] = average[index] end
    local session = PerfLog.session
    return "perf sid=" .. tostring(PerfLog.sid) .. " t=" .. PerfLog.num(PerfLog.elapsedS(), 0) .. " windows=" .. tostring(dash.windows)
        .. " now=" .. PerfLog.dashTopText(dash.latest) .. " avg=" .. PerfLog.dashTopText(top)
        .. " gc=" .. tostring(session.gcSpikes) .. " spikes=" .. tostring(session.spikes) .. " o50=" .. tostring(session.over50)
        .. " gapMax=" .. PerfLog.num(session.gapMax, 0) .. " memMaxMb=" .. PerfLog.num(dash.memMaxMb, 0)
end

function PerfLog.onSummary(summary, now)
    if PerfLog.stopped then return end
    local began = ProjectALife.Profiler.nowMs()
    local slots, ticks = PerfLog.splitRows(summary)
    if PerfLog.dashOn() then PerfLog.dashNote(summary, ticks) end
    PerfLog.noteMinute(summary, slots, ticks)
    PerfLog.push(PerfLog.intervalLine(summary, slots, ticks, PerfLog.lastLogMs or 0))
    PerfLog.clearHist()
    PerfLog.windowSpikes = 0
    local minute = PerfLog.minute
    if minute.n >= PerfLog.settings.minuteWindows then
        PerfLog.push(PerfLog.minuteLine("M"))
        PerfLog.clearMinute()
    end
    PerfLog.installUi()
    PerfLog.flush()
    PerfLog.lastLogMs = ProjectALife.Profiler.nowMs() - began
end

function PerfLog.attribute(gap, now)
    local runtime = ProjectALife.Runtime
    local metrics = runtime ~= nil and type(runtime.metrics) == "table" and runtime.metrics or nil
    local subsystems = metrics ~= nil and type(metrics.subsystems) == "table" and metrics.subsystems or nil
    if subsystems ~= nil then
        local best, cost, total, since = "?", 0, 0, now - gap
        for name, timing in pairs(subsystems) do
            local last = tonumber(timing.lastMs) or 0
            if (tonumber(timing.lastAtMs) or -1) >= since then
                total = total + last
                if last > cost then best, cost = name, last end
            end
        end
        if total >= 15 and total >= gap * 0.4 then
            return "tick:" .. PerfLog.clean(best) .. ":" .. tostring(cost) .. "/" .. tostring(total)
        end
    end
    local probe = ProjectALife.Profiler
    if probe.sampled > 0 and probe.closedFrame == probe.frames - 1 then
        local best, cost = nil, 0
        for index = 1, #probe.order do
            local slot = probe.order[index]
            if slot.top and slot.ringFill > 0 then
                local spent = slot.ring[slot.ringAt] or 0
                if spent > cost then best, cost = slot.name, spent end
            end
        end
        if best ~= nil and cost >= gap * 0.3 then return "slot:" .. best .. ":" .. tostring(cost) end
    end
    return nil
end

function PerfLog.spike(gap)
    local settings = PerfLog.settings
    PerfLog.spikes = PerfLog.spikes + 1
    PerfLog.session.spikes = PerfLog.session.spikes + 1
    PerfLog.windowSpikes = PerfLog.windowSpikes + 1
    if PerfLog.windowSpikes > settings.spikesPerWindow then return end
    local now = ProjectALife.Profiler.nowMs()
    local kb = PerfLog.memKb()
    local before = PerfLog.lastMemKb
    local why = PerfLog.attribute(gap, now)
    local gc = kb ~= nil and before ~= nil and before - kb >= settings.gcDropKb
    if gc then
        PerfLog.session.gcSpikes = PerfLog.session.gcSpikes + 1
        if why == nil then why = "gc" else why = why .. "+gc" end
    end
    if kb ~= nil then PerfLog.lastMemKb = kb end
    PerfLog.push("S sid=" .. PerfLog.sid .. " t=" .. PerfLog.num(PerfLog.elapsedS(), 1) .. " wh=" .. PerfLog.num(PerfLog.worldHours(), 2)
        .. " gap=" .. PerfLog.num(gap, 0) .. " attr=" .. (why or "none")
        .. " mem=" .. (kb ~= nil and PerfLog.num(kb / 1024, 1) or "na")
        .. " dmem=" .. ((kb ~= nil and before ~= nil) and PerfLog.num((kb - before) / 1024, 1) or "na"))
end

function PerfLog.onGap(gap)
    local edges, hist = PerfLog.edges, PerfLog.hist
    local index = 1
    while index < 9 and gap > edges[index] do index = index + 1 end
    hist[index] = hist[index] + 1
    if gap > PerfLog.settings.spikeMs then PerfLog.spike(gap) end
    if PerfLog.job ~= nil then PerfLog.stepJob() end
end

function PerfLog.flush(force)
    if PerfLog.job ~= nil and force ~= true then return false end
    if PerfLog.bytes == nil or #PerfLog.pending == 0 then return false end
    local text = table.concat(PerfLog.pending, "\n") .. "\n"
    local ok = PerfLog.putText(PerfLog.file, text, true)
    if not ok then
        PerfLog.metrics.writeFails = PerfLog.metrics.writeFails + 1
        PerfLog.failures = PerfLog.failures + 1
        if PerfLog.failures >= PerfLog.settings.failLimit then PerfLog.stop("write_failed") end
        return false
    end
    PerfLog.failures = 0
    PerfLog.metrics.writes = PerfLog.metrics.writes + 1
    PerfLog.bytes = PerfLog.bytes + #text
    local pending = PerfLog.pending
    for index = #pending, 1, -1 do pending[index] = nil end
    if PerfLog.bytes >= PerfLog.settings.maxBytes then PerfLog.beginRotate() end
    return true
end

function PerfLog.beginRotate()
    if PerfLog.job ~= nil then return end
    local steps = {}
    for index = PerfLog.keep, 1, -1 do
        steps[#steps + 1] = { from = PerfLog.copyName(index - 1), to = PerfLog.copyName(index) }
    end
    PerfLog.job = { kind = "rotate", steps = steps, at = 1, reader = nil, fresh = true }
end

function PerfLog.beginProbe()
    PerfLog.job = { kind = "probe", reader = nil, size = 0 }
end

function PerfLog.stepJob()
    local job = PerfLog.job
    local settings = PerfLog.settings
    if job.kind == "probe" then
        if job.reader == nil then
            job.reader = PerfLog.readerFor(PerfLog.file)
            if job.reader == nil then
                PerfLog.bytes, PerfLog.job = 0, nil
                return
            end
        end
        for _ = 1, settings.sliceLines do
            local ok, line = pcall(job.reader.readLine, job.reader)
            if not ok or line == nil then
                pcall(job.reader.close, job.reader)
                PerfLog.bytes, PerfLog.job = job.size, nil
                if job.size >= settings.maxBytes then PerfLog.beginRotate() end
                return
            end
            job.size = job.size + #line + 1
        end
        return
    end
    local step = job.steps[job.at]
    if step == nil then
        PerfLog.putText(PerfLog.file, "", false)
        PerfLog.bytes, PerfLog.job = 0, nil
        PerfLog.metrics.rotations = PerfLog.metrics.rotations + 1
        PerfLog.push("R sid=" .. PerfLog.sid .. " t=" .. PerfLog.num(PerfLog.elapsedS(), 0) .. " rotated=" .. tostring(PerfLog.metrics.rotations))
        PerfLog.flush(true)
        return
    end
    if job.reader == nil then
        job.reader = PerfLog.readerFor(step.from)
        job.fresh = true
        if job.reader == nil then
            job.at = job.at + 1
            return
        end
    end
    local chunk, bytes = {}, 0
    local done = false
    for _ = 1, settings.sliceLines do
        local ok, line = pcall(job.reader.readLine, job.reader)
        if not ok or line == nil then
            done = true
            break
        end
        chunk[#chunk + 1] = line
        bytes = bytes + #line + 1
        if bytes >= settings.sliceBytes then break end
    end
    if #chunk > 0 then
        PerfLog.putText(step.to, table.concat(chunk, "\n") .. "\n", not job.fresh)
        job.fresh = false
    elseif done and job.fresh then
        PerfLog.putText(step.to, "", false)
    end
    if done then
        pcall(job.reader.close, job.reader)
        job.reader, job.at = nil, job.at + 1
    end
end

function PerfLog.wrap(owner, key, name)
    if type(owner) ~= "table" then return false end
    local original = owner[key]
    if type(original) ~= "function" or PerfLog.wrapped[original] == true then return false end
    local probe = ProjectALife.Profiler
    local function timed(...)
        local started = probe.nowMs()
        local a, b, c = original(...)
        probe.uiSpan(name, started)
        return a, b, c
    end
    PerfLog.wrapped[original] = true
    PerfLog.wrapped[timed] = true
    owner[key] = timed
    PerfLog.metrics.uiWrapped = PerfLog.metrics.uiWrapped + 1
    return true
end

function PerfLog.field(path)
    local at = ProjectALife
    for part in string.gmatch(path, "[^.]+") do
        if type(at) ~= "table" then return nil end
        at = at[part]
    end
    return at
end

PerfLog.uiTargets = {
    { "SquadMapOverlay", "render", "ui.squadmap" },
    { "SpeechBubbles", "paint", "ui.bubbles" },
    { "NpcChat", "paint", "ui.chatlog" },
    { "UI2Talk.Window", "render", "ui.talk" },
    { "RepNotify", "drawBanner", "ui.repnotify" },
    { "UI2Hud.Layer", "render", "ui.hud" },
}

function PerfLog.installUi()
    if PerfLog.uiTries >= PerfLog.settings.uiTries then return end
    PerfLog.uiTries = PerfLog.uiTries + 1
    local targets = PerfLog.uiTargets
    for index = 1, #targets do
        local target = targets[index]
        PerfLog.wrap(PerfLog.field(target[1]), target[2], target[3])
    end
    local hud = ProjectALife.UI2Hud
    if type(hud) == "table" and type(hud.painters) == "table" then
        for id, painter in pairs(hud.painters) do PerfLog.wrap(painter, "fn", "ui.hud." .. tostring(id)) end
        if type(hud.order) == "table" then
            for index = 1, #hud.order do
                local entry = hud.order[index]
                local painter = hud.painters[entry.id]
                if painter ~= nil then entry.fn = painter.fn end
            end
        end
    end
end

function PerfLog.sessionLine(reason)
    local session = PerfLog.session
    local windows = session.windows
    return "E sid=" .. PerfLog.sid .. " t=" .. PerfLog.num(PerfLog.elapsedS(), 0) .. " why=" .. tostring(reason)
        .. " windows=" .. tostring(windows) .. " frames=" .. tostring(session.frames)
        .. " fps=" .. PerfLog.num(windows > 0 and session.fpsSum / windows or 0, 1)
        .. " gapmax=" .. PerfLog.num(session.gapMax, 0) .. " o50=" .. tostring(session.over50)
        .. " spikes=" .. tostring(session.spikes) .. " gc=" .. tostring(session.gcSpikes)
        .. " lines=" .. tostring(PerfLog.metrics.lines) .. " writes=" .. tostring(PerfLog.metrics.writes)
        .. " rot=" .. tostring(PerfLog.metrics.rotations) .. " dropped=" .. tostring(PerfLog.metrics.dropped) .. " " .. PerfLog.memText()
end

function PerfLog.finish(reason)
    if not PerfLog.started or PerfLog.stopped then return false end
    local partial = PerfLog.minuteLine("M", reason)
    if partial ~= nil then PerfLog.push(partial) end
    PerfLog.clearMinute()
    PerfLog.push(PerfLog.sessionLine(reason))
    return PerfLog.flush(false)
end

function PerfLog.stop(reason)
    if PerfLog.stopped then return end
    PerfLog.stopped = true
    local probe = ProjectALife.Profiler
    if probe.gapHook == PerfLog.onGap then probe.gapHook = nil end
    if probe.summaryHook == PerfLog.onSummary then probe.summaryHook = nil end
    probe.setForced("perflog", false)
    probe.windowMs, probe.loudEvery = PerfLog.savedWindowMs or probe.windowMs, 1
    PerfLog.stopReason = reason
end

function PerfLog.start()
    if PerfLog.started or PerfLog.stopped or not PerfLog.enabled() then return false end
    local probe = ProjectALife.Profiler
    PerfLog.started = true
    PerfLog.side = probe.side()
    PerfLog.file = PerfLog.side == "server" and PerfLog.serverFileName or PerfLog.fileName
    PerfLog.sid = PerfLog.wallText() .. "-" .. PerfLog.side
    PerfLog.startedAtMs = probe.nowMs()
    PerfLog.savedWindowMs = probe.windowMs
    probe.windowMs, probe.loudEvery = PerfLog.settings.windowMs, PerfLog.settings.loudEvery
    probe.gapHook, probe.summaryHook = PerfLog.onGap, PerfLog.onSummary
    PerfLog.clearMinute()
    PerfLog.dash = nil
    PerfLog.lastMemKb = PerfLog.memKb()
    PerfLog.push("H sid=" .. PerfLog.sid .. " fmt=1 side=" .. PerfLog.side .. " build=" .. PerfLog.buildText()
        .. " window=" .. tostring(PerfLog.settings.windowMs) .. "ms sampleEvery=" .. tostring(probe.sampleEvery)
        .. " " .. probe.gameText())
    probe.setForced("perflog", true)
    PerfLog.beginProbe()
    probe.emit("[ALIFE-PERF] perflog on sid=" .. PerfLog.sid .. " file=" .. PerfLog.file .. " build=" .. PerfLog.buildText())
    return true
end

function PerfLog.snapshot()
    return { started = PerfLog.started, stopped = PerfLog.stopped, sid = PerfLog.sid, file = PerfLog.file, bytes = PerfLog.bytes,
        pending = #PerfLog.pending, spikes = PerfLog.spikes, metrics = PerfLog.metrics }
end

function PerfLog.attach()
    if PerfLog.attached or type(Events) ~= "table" then return false end
    PerfLog.attached = true
    local function add(name, fn)
        local event = Events[name]
        if event ~= nil and type(event.Add) == "function" then event.Add(fn) end
    end
    add("OnGameStart", PerfLog.start)
    add("OnServerStarted", PerfLog.start)
    add("OnSave", PerfLog.onSave)
    add("OnPlayerDeath", PerfLog.onDeath)
    add("OnMainMenuEnter", PerfLog.onMenu)
    return true
end

function PerfLog.onSave() PerfLog.finish("save") end
function PerfLog.onDeath() PerfLog.finish("death") end
function PerfLog.onMenu() PerfLog.finish("menu") end

function PerfLog.onDiagOn()
    if PerfLog.started or PerfLog.stopped then return false end
    if type(getCell) ~= "function" or getCell() == nil then return false end
    return PerfLog.start()
end

function PerfLog.onDiagOff()
    if not PerfLog.started or PerfLog.stopped then return false end
    PerfLog.stop("diag_off")
    PerfLog.started, PerfLog.stopped, PerfLog.pending = false, false, {}
    PerfLog.clearMinute()
    return true
end

if ProjectALife.DiagGate ~= nil then ProjectALife.DiagGate.listen(PerfLog.onDiagOn) end
if ProjectALife.DiagGate ~= nil and ProjectALife.DiagGate.listenOff ~= nil then ProjectALife.DiagGate.listenOff(PerfLog.onDiagOff) end

PerfLog.attach()

return PerfLog
