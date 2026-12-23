require "ProjectALife/Core/ALifeDevMode"
require "ProjectALife/Core/ALifeExperiments"
ProjectALife = ProjectALife or {}

if ProjectALife.ServerDiag ~= nil then return ProjectALife.ServerDiag end

local SD = {
    windowMs = 1800000,
    minuteMs = 60000,
    capQuiet = 6,
    capOn = 60,
    maxRows = 128,
    adapters = {},
    holders = {},
    rows = {},
    applied = false,
    minuteAtMs = nil,
    minuteDropped = 0,
    metrics = { passed = 0, dropped = 0, summaries = 0, starts = 0, stops = 0, expiries = 0, dumpsHeld = 0 },
    chatty = {
        FEAR = true, INJURY = true, COMBAT4 = true, CARS = true, CARS6 = true, DISCRETION = true,
        PERF = true, PERF_decisions = true, DEBUG_refused = true,
        lifecycle_hydrate = true, lifecycle_dehydrate = true, lifecycle_settled = true, lifecycle_back = true,
        runtime_slice_summary = true, DRIVE = true, HELI = true, FOOTSTEPS = true,
    },
    important = {
        runtime_fault = true, runtime_start_failed = true, spawn_failed = true, admin_spawn_failed = true,
        shell_recovery = true, spawn_rollback = true, action_handler_failed = true, orphan_shell_removed = true,
        shell_unbound = true,
    },
}
ProjectALife.ServerDiag = SD

function SD.nowMs()
    if type(SD.adapters.nowMs) == "function" then return SD.adapters.nowMs() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function SD.server()
    if type(SD.adapters.server) == "function" then return SD.adapters.server() == true end
    return type(isServer) == "function" and isServer() == true
end

function SD.gateOn()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return true end
    return lab.enabled("bbserver_gate") == true
end

function SD.gated()
    return SD.server() and SD.gateOn()
end

function SD.option()
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = nil
    if type(vars) == "table" then value = vars.Server_Diagnostics end
    return value == true
end

function SD.on(now)
    if not SD.gated() then return true end
    if SD.option() then return true end
    now = tonumber(now) or SD.nowMs()
    for _, expiresAt in pairs(SD.holders) do
        if expiresAt > now then return true end
    end
    return false
end

function SD.quiet(now)
    return SD.gated() and not SD.on(now)
end

function SD.summary(now)
    if SD.minuteDropped > 0 and SD.summaryShown() then
        local top = {}
        for tag, row in pairs(SD.rows) do
            if row.dropped > 0 then top[#top + 1] = { tag = tag, count = row.dropped } end
        end
        table.sort(top, function(a, b) return a.count > b.count end)
        local parts = {}
        for index = 1, math.min(3, #top) do parts[index] = top[index].tag .. " x" .. tostring(top[index].count) end
        SD.metrics.summaries = SD.metrics.summaries + 1
        print(SD.summaryHead("[ALIFE-LOG] server log limiter held back ") .. tostring(SD.minuteDropped)
            .. " lines in the last minute: " .. table.concat(parts, " | "))
    end
    for _, row in pairs(SD.rows) do row.n, row.dropped = 0, 0 end
    SD.minuteDropped = 0
    SD.minuteAtMs = now
end

function SD.roll(now)
    if SD.minuteAtMs == nil or now < SD.minuteAtMs then SD.minuteAtMs = now
    elseif now - SD.minuteAtMs >= SD.minuteMs then SD.summary(now) end
end

function SD.row(tag)
    local row = SD.rows[tag]
    if row == nil then
        local count = 0
        for _ in pairs(SD.rows) do count = count + 1 end
        if count >= SD.maxRows then SD.rows = {} end
        row = { n = 0, dropped = 0 }
        SD.rows[tag] = row
    end
    return row
end

function SD.hold(row)
    row.dropped = row.dropped + 1
    SD.minuteDropped = SD.minuteDropped + 1
    SD.metrics.dropped = SD.metrics.dropped + 1
    return false
end

SD.timed = { runtime_hitch_summary = true, runtime_slow_tick = true }

function SD.silenced(tag, important)
    if important == true or SD.important[tag] == true then return false end
    if SD.timed[tag] ~= true and (SD.chatty[tag] ~= true or SD.gated()) then return false end
    local gate = ProjectALife.DiagGate
    return gate ~= nil and type(gate.dark) == "function" and gate.dark() == true
end

function SD.admit(tag, important)
    if SD.silenced(tostring(tag), important) then return false end
    local lite = SD.lite()
    if not lite and not SD.gated() then return true end
    local now = SD.nowMs()
    SD.roll(now)
    tag = tostring(tag)
    local row = SD.row(tag)
    local critical = important == true or SD.important[tag] == true
    local on
    if lite then on = SD.liteOn() else on = SD.on(now) end
    if not on and not critical and SD.chatty[tag] == true then return SD.hold(row) end
    local cap = SD.capQuiet
    if on or critical then cap = SD.capOn end
    if row.n >= cap then return SD.hold(row) end
    row.n = row.n + 1
    SD.metrics.passed = SD.metrics.passed + 1
    return true
end

function SD.say(tag, line, important)
    if not SD.admit(tag, important) then return false end
    print(line)
    return true
end

function SD.dump(label, text)
    if not SD.gated() then
        if SD.lite() then return SD.saved(label, text) end
        print(text)
        return true
    end
    local count = 1
    for _ in string.gmatch(tostring(text), "\n") do count = count + 1 end
    SD.metrics.dumpsHeld = SD.metrics.dumpsHeld + 1
    print("[ALIFE-DIAG] " .. tostring(label) .. " report saved to the Lua folder, " .. tostring(count)
        .. " lines, not echoed to the console")
    return false
end

function SD.dev()
    local dev = ProjectALife.DevMode
    if type(dev) ~= "table" or type(dev.gateOn) ~= "function" or not dev.gateOn() then return nil end
    return dev
end

function SD.lite()
    return not SD.server() and SD.dev() ~= nil
end

function SD.liteOn()
    local dev = SD.dev()
    if dev == nil or not dev.on() then return false end
    local box = ProjectALife.BlackBox
    return type(box) == "table" and box.enabled == true
end

function SD.summaryShown()
    local gate = ProjectALife.DiagGate
    if not SD.gated() and gate ~= nil and type(gate.dark) == "function" and gate.dark() == true then return false end
    if not SD.lite() then return true end
    local dev = SD.dev()
    return dev ~= nil and dev.on() == true
end

function SD.summaryHead(head)
    if SD.lite() then return "[ALIFE-LOG] log limiter held back " end
    return head
end

SD.files = { blackbox = "alife_blackbox_latest.txt", qa = "alife_qa_latest.txt", towns = "alife_towns_latest.txt" }

function SD.saved(label, text)
    local count = 1
    for _ in string.gmatch(tostring(text), "\n") do count = count + 1 end
    local metrics = SD.metrics
    metrics.dumpsHeld = metrics.dumpsHeld + 1
    local file = SD.files[tostring(label)]
    local where = "the Lua folder"
    if file ~= nil then where = "Lua/" .. file end
    print("[ALIFE-DIAG] " .. tostring(label) .. " report saved to " .. where .. ", " .. tostring(count)
        .. " lines, not echoed to the console")
    return false
end

function SD.route(tag, line, asked)
    if SD.dev() == nil then
        print(line)
        return true
    end
    return SD.say(tag, line, asked == true)
end

function SD.sayReport(tag, text)
    if SD.dev() == nil then return SD.say(tag, text) end
    return SD.say(tag, text, true)
end

function SD.sync(now)
    local want = SD.on(now)
    if want == SD.applied then return want end
    SD.applied = want
    local box = ProjectALife.BlackBox
    if box ~= nil and type(box.setEnabled) == "function" then box.setEnabled(want) end
    if want then SD.metrics.starts = SD.metrics.starts + 1 else SD.metrics.stops = SD.metrics.stops + 1 end
    print("[ALIFE-DIAG] server diagnostics " .. (want and "on" or "off"))
    return want
end

function SD.request(key, recorder, now)
    if not SD.gated() then return nil end
    now = tonumber(now) or SD.nowMs()
    key = tostring(key)
    if recorder == true then SD.holders[key] = now + SD.windowMs else SD.holders[key] = nil end
    SD.sync(now)
    return true
end

function SD.tick(now)
    if not SD.gated() then return nil end
    now = tonumber(now) or SD.nowMs()
    local gone = {}
    for key, expiresAt in pairs(SD.holders) do
        if expiresAt <= now then gone[#gone + 1] = key end
    end
    for index = 1, #gone do SD.holders[gone[index]] = nil end
    if #gone > 0 then SD.metrics.expiries = SD.metrics.expiries + 1 end
    local was = SD.applied
    SD.sync(now)
    if was and not SD.applied then return "off" end
    return nil
end

return SD
