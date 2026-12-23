require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeProfiler"
require "ProjectALife/Core/ALifePerfLog"
require "ProjectALife/Core/ALifeFileIO"
ProjectALife = ProjectALife or {}

if ProjectALife.PerfLive ~= nil then return ProjectALife.PerfLive end

local PerfLog = ProjectALife.PerfLog

local Live = {
    fileName = "alife_perf_live.txt",
    rowName = "perf12_live_log",
    intervalMs = 60000,
    pauseMs = 5000,
    maxLines = 200,
    keepLines = 100,
    squadEvery = 5,
    topHandlers = 5,
    groups = { "perf3_", "perf4_", "perf5_" },
    named = { "perf5_aifence", "perf6_horde_enc", "perf7_horde_think", "perf8_idle", "perf9_diag_gate",
        "perf10_horde_throttle", "perf11_tier_actuators", "target_fair", "zfar_attract" },
    adapters = {},
    lines = {},
    groupIndex = nil,
    groupNames = nil,
    dueAtMs = nil,
    frameAtMs = nil,
    gapSum = 0,
    gapN = 0,
    gapMax = 0,
    tickMax = 0,
    active = false,
    sampling = false,
    attached = false,
    started = false,
    lastCostMs = 0,
    squads = nil,
    squadAge = 0,
    metrics = { ticks = 0, lines = 0, rewrites = 0, appends = 0, failed = 0, activations = 0 },
}
ProjectALife.PerfLive = Live

function Live.nowMs()
    if type(Live.adapters.nowMs) == "function" then return Live.adapters.nowMs() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Live.rowOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Live.rowName) == true
end

function Live.diagnosticsOn()
    if type(Live.adapters.diagnostics) == "function" then return Live.adapters.diagnostics() == true end
    local box = ProjectALife.BlackBox
    if box ~= nil and box.enabled == true then return true end
    local diag = ProjectALife.ServerDiag
    if diag ~= nil and type(diag.gated) == "function" and diag.gated() and diag.on() then return true end
    return false
end

function Live.gateOn()
    return Live.diagnosticsOn() and Live.rowOn()
end

function Live.resetWindow(now)
    Live.gapSum, Live.gapN, Live.gapMax, Live.tickMax = 0, 0, 0, 0
    Live.dumpSeen = false
    Live.frameAtMs = now
end

function Live.sample()
    local now = Live.nowMs()
    local last = Live.frameAtMs
    Live.frameAtMs = now
    if last == nil or now < last then return end
    local gap = now - last
    if gap <= Live.pauseMs then
        Live.gapSum = Live.gapSum + gap
        Live.gapN = Live.gapN + 1
        if gap > Live.gapMax then Live.gapMax = gap end
    end
    if Live.trace ~= nil then Live.trace.frame(now, gap) end
    local runtime = ProjectALife.Runtime
    local metrics = runtime ~= nil and runtime.metrics or nil
    if type(metrics) == "table" then
        local tick = tonumber(metrics.lastTickMs)
        if tick ~= nil and tick > Live.tickMax then Live.tickMax = tick end
    end
end

function Live.hook(flag)
    if flag == Live.sampling or type(Events) ~= "table" then return end
    local event = Events.OnTick
    if event == nil then return end
    local method = event.Remove
    if flag then method = event.Add end
    if type(method) ~= "function" then return end
    method(Live.sample)
    Live.sampling = flag
end

function Live.traceSwitch(flag)
    local trace = ProjectALife.SpikeTrace
    Live.trace = nil
    if trace == nil or type(trace.switch) ~= "function" or type(trace.frame) ~= "function" then return false end
    local ok, on = pcall(trace.switch, flag)
    if ok then Live.trace = trace end
    return ok and on == true
end

function Live.activate(now)
    Live.hook(true)
    Live.traceSwitch(true)
    Live.resetWindow(now)
    Live.lines = {}
    Live.started = false
    Live.active = true
    Live.metrics.activations = Live.metrics.activations + 1
end

function Live.deactivate()
    Live.hook(false)
    Live.traceSwitch(false)
    Live.trace = nil
    Live.active = false
end

function Live.names()
    if Live.groupNames ~= nil then return Live.groupNames end
    local out, index = {}, {}
    local lab = ProjectALife.Experiments
    local features = lab ~= nil and type(lab.features) == "table" and lab.features or nil
    if features ~= nil then
        for name in pairs(features) do
            for at = 1, #Live.groups do
                local prefix = Live.groups[at]
                if string.sub(name, 1, #prefix) == prefix then
                    out[#out + 1] = name
                    index[name] = at
                    break
                end
            end
        end
    end
    table.sort(out)
    Live.groupNames, Live.groupIndex = out, index
    return out
end

function Live.rowsText()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return "rows=na" end
    local names = Live.names()
    local total, on, off = {}, {}, {}
    for at = 1, #Live.groups do total[at], on[at] = 0, 0 end
    for at = 1, #names do
        local name = names[at]
        local group = Live.groupIndex[name]
        total[group] = total[group] + 1
        if lab.enabled(name) then on[group] = on[group] + 1 else off[#off + 1] = name end
    end
    local parts = {}
    for at = 1, #Live.groups do
        parts[#parts + 1] = Live.groups[at] .. ":" .. tostring(on[at]) .. "/" .. tostring(total[at])
    end
    local flags = {}
    local features = type(lab.features) == "table" and lab.features or {}
    for at = 1, #Live.named do
        local name = Live.named[at]
        local state = "-"
        if features[name] ~= nil then state = lab.enabled(name) and "1" or "0" end
        flags[#flags + 1] = name .. "=" .. state
    end
    local offText = "-"
    if #off > 0 then offText = table.concat(off, ",") end
    return "rows=" .. table.concat(parts, ",") .. " off=" .. offText .. " flags=" .. table.concat(flags, ",")
end

function Live.handlersText(summary)
    local rows = summary ~= nil and summary.handlers or nil
    if type(rows) ~= "table" or #rows == 0 then return "hnd=-", 0 end
    local total, parts = 0, {}
    for at = 1, #rows do total = total + (tonumber(rows[at].perSec) or 0) end
    for at = 1, math.min(Live.topHandlers, #rows) do
        parts[#parts + 1] = PerfLog.clean(rows[at].name) .. ":" .. PerfLog.num(rows[at].perSec, 1)
    end
    return "hnd=" .. table.concat(parts, ";"), total
end

function Live.cpuMs(summary)
    local rows = summary.rows
    local sum = 0
    if type(rows) ~= "table" then return sum end
    for at = 1, #rows do
        local row = rows[at]
        if row.unit == "f" and row.nested ~= true then sum = sum + (tonumber(row.perSec) or 0) end
    end
    return sum
end

function Live.clockText()
    local time = type(getGameTime) == "function" and getGameTime() or nil
    local day, hour = "na", "na"
    if time ~= nil then
        if type(time.getDay) == "function" then day = tostring((tonumber(time:getDay()) or 0) + 1) end
        if type(time.getTimeOfDay) == "function" then hour = PerfLog.num(time:getTimeOfDay(), 2) end
    end
    return "day=" .. day .. " hour=" .. hour .. " wh=" .. PerfLog.num(PerfLog.worldHours(), 2)
end

function Live.fpsText()
    local text = "fps=na"
    if Live.gapN > 0 and Live.gapSum > 0 then
        local low = Live.gapMax > 0 and 1000 / Live.gapMax or 0
        text = "fps=" .. PerfLog.num(1000 * Live.gapN / Live.gapSum, 1) .. "/" .. PerfLog.num(low, 1)
            .. " gapmax=" .. PerfLog.num(Live.gapMax, 0)
    end
    if type(getAverageFPS) == "function" then text = text .. " eng=" .. PerfLog.num(getAverageFPS(), 1) end
    return text
end

function Live.squadText()
    Live.squadAge = Live.squadAge + 1
    if (Live.squads == nil or Live.squadAge >= Live.squadEvery) and type(PerfLog.squadCount) == "function" then
        local _, _, squads = PerfLog.squadCount()
        Live.squads, Live.squadAge = squads, 0
    end
    if Live.squads == nil then return "sq=na" end
    if Live.squadAge > 0 then return "sq=" .. tostring(Live.squads) .. "~" .. tostring(Live.squadAge) end
    return "sq=" .. tostring(Live.squads)
end

function Live.tierText(now)
    local perf = ProjectALife.Perf
    if perf == nil or type(perf.tier) ~= "function" then return "tier=na" end
    local at = math.max(perf.lastDownAtMs or -1, perf.lastUpAtMs or -1)
    local change = "none"
    if at >= 0 then change = "-" .. PerfLog.num((now - at) / 1000, 0) .. "s:" .. tostring(perf.reason) end
    return "tier=" .. tostring(perf.tier()) .. "/" .. tostring(perf.modeName()) .. " chg=" .. change
end

function Live.allocText()
    local probe = ProjectALife.AllocProbe
    if probe == nil or type(probe.liveText) ~= "function" then return "alloc=na" end
    local ok, text = pcall(probe.liveText)
    if ok and type(text) == "string" then return text end
    return "alloc=na"
end

function Live.build(now)
    local probe = ProjectALife.Profiler
    local summary = probe ~= nil and probe.last or nil
    local parts = { "t=" .. PerfLog.wallText(), Live.clockText(), Live.fpsText() }
    if summary ~= nil then
        local cpu = Live.cpuMs(summary)
        local handlers, total = Live.handlersText(summary)
        local census = type(summary.census) == "table" and summary.census or {}
        parts[#parts + 1] = "mod=" .. PerfLog.num(cpu, 1) .. "ms/s(" .. PerfLog.num(cpu / 10, 1) .. "%) fr="
            .. PerfLog.num(summary.frameMs, 2) .. "ms/f hndtot=" .. PerfLog.num(total, 1)
        parts[#parts + 1] = handlers
        parts[#parts + 1] = "npc=" .. tostring(census.bodies or "na")
        parts[#parts + 1] = "win=" .. PerfLog.num((now - (tonumber(summary.atMs) or now)) / 1000, 0) .. "s"
    else
        parts[#parts + 1] = "mod=na hnd=- npc=na win=na"
    end
    parts[#parts + 1] = Live.allocText()
    local zombies = PerfLog.worldCounts()
    parts[#parts + 1] = "zed=" .. tostring(zombies)
    parts[#parts + 1] = Live.squadText()
    local kb = PerfLog.memKb()
    parts[#parts + 1] = "jvm=" .. (kb ~= nil and (PerfLog.num(kb / 1024, 1) .. "MB") or "na")
    parts[#parts + 1] = Live.tierText(now)
    parts[#parts + 1] = Live.rowsText()
    parts[#parts + 1] = "tickmax=" .. PerfLog.num(Live.tickMax, 0) .. "ms wcost=" .. tostring(Live.lastCostMs) .. "ms"
    if Live.dumpSeen == true then parts[#parts + 1] = "dump=1" end
    return table.concat(parts, " ")
end

Live.dumpRow = "perf22_dump_mark"

function Live.markDump()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled(Live.dumpRow) ~= true then return false end
    Live.dumpSeen = true
    return true
end

function Live.header()
    return "# alife_perf_live v1 build=" .. PerfLog.buildText() .. " cap=" .. tostring(Live.maxLines)
        .. " every=60s fields: t day hour wh fps(avg/min) eng mod(ms/s,share) fr hndtot hnd(top5 ms/s) npc win alloc(vm,bg,top5 KB/s) zed sq jvm tier chg rows off flags tickmax wcost"
end

function Live.open(append)
    if type(Live.adapters.writer) == "function" then return Live.adapters.writer(Live.fileName, append) end
    if not ProjectALife.FileIO.canWrite() then return nil end
    return ProjectALife.FileIO.writer(Live.fileName, true, append == true)
end

function Live.write(text, append)
    local opened, writer = pcall(Live.open, append)
    if not opened or writer == nil then return false end
    local wrote = pcall(writer.write, writer, text)
    pcall(writer.close, writer)
    return wrote
end

function Live.put(text)
    local lines = Live.lines
    lines[#lines + 1] = text
    local rewrite = not Live.started
    if #lines > Live.maxLines then
        local kept = {}
        for at = #lines - Live.keepLines + 1, #lines do kept[#kept + 1] = lines[at] end
        Live.lines = kept
        lines = kept
        rewrite = true
    end
    local ok
    if rewrite then
        ok = Live.write(Live.header() .. "\n" .. table.concat(lines, "\n") .. "\n", false)
        Live.metrics.rewrites = Live.metrics.rewrites + 1
    else
        ok = Live.write(text .. "\n", true)
        Live.metrics.appends = Live.metrics.appends + 1
    end
    Live.started = ok == true
    if not ok then Live.metrics.failed = Live.metrics.failed + 1 end
    return ok
end

function Live.step(now)
    local text = Live.build(now)
    Live.put(text)
    Live.lastCostMs = Live.nowMs() - now
    Live.resetWindow(now)
    Live.metrics.lines = Live.metrics.lines + 1
end

function Live.tick()
    local now = Live.nowMs()
    local due = Live.dueAtMs
    if due ~= nil and now < due and due - now <= Live.intervalMs then return end
    Live.metrics.ticks = Live.metrics.ticks + 1
    Live.dueAtMs = now + Live.intervalMs
    if not Live.gateOn() then
        if Live.active then Live.deactivate() end
        return
    end
    if not Live.active then
        Live.activate(now)
        return
    end
    Live.step(now)
end

function Live.attach()
    if Live.attached or type(Events) ~= "table" then return false end
    local event = Events.EveryOneMinute
    if event == nil or type(event.Add) ~= "function" then return false end
    event.Add(Live.tick)
    Live.attached = true
    return true
end

function Live.reset()
    Live.deactivate()
    Live.lines, Live.started, Live.dueAtMs, Live.squads, Live.squadAge = {}, false, nil, nil, 0
    Live.lastCostMs = 0
end

Live.attach()

return Live
