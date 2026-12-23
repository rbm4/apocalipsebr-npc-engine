require "ProjectALife/Core/ALifeDevMode"
require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Core/ALifeServerDiag"

ProjectALife = ProjectALife or {}

if ProjectALife.DiagGate ~= nil then return ProjectALife.DiagGate end

local Gate = {
    row = "perf9_diag_gate",
    every = 10,
    state = nil,
    why = "unset",
    listeners = {},
    metrics = { refreshes = 0, flips = 0, errors = 0 },
}
ProjectALife.DiagGate = Gate

function Gate.sessionOn()
    local service = ProjectALife.DebugService
    local by = type(service) == "table" and service.diagnosticsBy or nil
    if type(by) ~= "table" then return false end
    for _, value in pairs(by) do
        if value == true then return true end
    end
    return false
end

Gate.masterRow = "diag_master"
Gate.offListeners = {}

function Gate.masterOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Gate.masterRow) == true
end

function Gate.dark()
    return Gate.masterOn() and Gate.on() ~= true
end

function Gate.prefOnly(prefs)
    if not Gate.masterOn() or type(prefs) ~= "table" or type(prefs.diagnostics) ~= "function" then return false end
    return not (type(isServer) == "function" and isServer() == true)
end

function Gate.prefVerdict(prefs)
    local on = prefs.diagnostics() == true
    if on then return true, "pref" end
    return false, "off"
end

function Gate.verdict()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled(Gate.row) ~= true then return true, "row_off" end
    local prefs = ProjectALife.MenuPrefs
    local sd = ProjectALife.ServerDiag
    local dev = Gate.dev()
    if dev ~= nil and not Gate.bare(prefs) and not dev.on() then return false, "player" end
    if Gate.prefOnly(prefs) then return Gate.prefVerdict(prefs) end
    if type(prefs) == "table" then
        if type(prefs.diagnostics) == "function" and prefs.diagnostics() == true then return true, "pref" end
        if type(prefs.optionValue) == "function" and Gate.hudShown(dev) and prefs.optionValue("perfHud") == true then return true, "hud" end
    end
    local box = ProjectALife.BlackBox
    if type(box) == "table" and box.enabled == true then return true, "blackbox" end
    if type(sd) == "table" then
        if type(sd.option) == "function" and Gate.optionCounts(dev, sd) and sd.option() == true then return true, "server_option" end
        if type(sd.gated) == "function" and sd.gated() == true and type(sd.on) == "function" and sd.on() == true then
            return true, "server_session"
        end
    end
    if Gate.sessionOn() then return true, "admin_session" end
    if Gate.bare(prefs) then return true, "no_context" end
    return false, "off"
end

function Gate.bare(prefs)
    local server = type(isServer) == "function" and isServer() == true
    return type(prefs) ~= "table" and not server and type(getCore) ~= "function"
end

function Gate.dev()
    local dev = ProjectALife.DevMode
    if type(dev) ~= "table" or type(dev.gateOn) ~= "function" or not dev.gateOn() then return nil end
    return dev
end

function Gate.hudShown(dev)
    if dev == nil then return true end
    local hud = ProjectALife.UI2PerfHud
    return type(hud) == "table" and type(hud.visible) == "function" and hud.visible() == true
end

function Gate.optionCounts(dev, sd)
    return dev == nil or (type(sd.server) == "function" and sd.server() == true)
end

function Gate.listen(fn)
    if type(fn) ~= "function" then return false end
    for index = 1, #Gate.listeners do
        if Gate.listeners[index] == fn then return false end
    end
    Gate.listeners[#Gate.listeners + 1] = fn
    return true
end

function Gate.fire()
    for index = 1, #Gate.listeners do
        local ok = pcall(Gate.listeners[index], true)
        if not ok then Gate.metrics.errors = Gate.metrics.errors + 1 end
    end
end

function Gate.listenOff(fn)
    if type(fn) ~= "function" then return false end
    for index = 1, #Gate.offListeners do
        if Gate.offListeners[index] == fn then return false end
    end
    Gate.offListeners[#Gate.offListeners + 1] = fn
    return true
end

function Gate.cleanup()
    local box = ProjectALife.BlackBox
    if type(box) == "table" and box.enabled == true and type(box.setEnabled) == "function" then box.setEnabled(false) end
    local probe = ProjectALife.Profiler
    if type(probe) == "table" then probe.handlerSampling = false end
    local handlers = ProjectALife.Handlers
    if type(handlers) == "table" and handlers.allocRows ~= nil then handlers.allocRows, handlers.allocSinceMs = {}, nil end
end

function Gate.fireOff()
    Gate.cleanup()
    for index = 1, #Gate.offListeners do
        local ok = pcall(Gate.offListeners[index], false)
        if not ok then Gate.metrics.errors = Gate.metrics.errors + 1 end
    end
end

function Gate.refresh()
    local dev = ProjectALife.DevMode
    if type(dev) == "table" and type(dev.refresh) == "function" then dev.refresh() end
    local was = Gate.state
    local on, why = Gate.verdict()
    Gate.state, Gate.why = on, why
    Gate.metrics.refreshes = Gate.metrics.refreshes + 1
    if was ~= nil and was ~= on then
        Gate.metrics.flips = Gate.metrics.flips + 1
        if on == true then Gate.fire() elseif Gate.masterOn() then Gate.fireOff() end
    end
    return on
end

function Gate.on()
    local state = Gate.state
    if state == nil then return Gate.refresh() end
    return state
end

function Gate.line()
    return "[ALIFE-QA] DiagGate on=" .. tostring(Gate.state) .. " why=" .. tostring(Gate.why)
        .. " refreshes=" .. Gate.metrics.refreshes .. " flips=" .. Gate.metrics.flips .. " errors=" .. Gate.metrics.errors
end

ProjectALife.Handlers.add("OnTick", "ALifeDiagGate", Gate.refresh, { every = Gate.every })

if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(Gate.refresh) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(Gate.refresh) end
end

return Gate
