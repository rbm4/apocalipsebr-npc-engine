require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.DevMode ~= nil then return ProjectALife.DevMode end

-- one developer gate: debug mode on this side, or an admin on a server; single player without debug never counts
local DevMode = {
    row = "devmode_gate",
    roadRow = "devmode_roadproof",
    adapters = {},
    debugState = nil,
    metrics = { refreshes = 0 },
}
ProjectALife.DevMode = DevMode

function DevMode.rowOn(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function DevMode.gateOn()
    return DevMode.rowOn(DevMode.row)
end

function DevMode.readDebug()
    if type(DevMode.adapters.debug) == "function" then return DevMode.adapters.debug() == true end
    return type(isDebugEnabled) == "function" and isDebugEnabled() == true
end

-- the -debug flag of this JVM (a dedicated server reads its own); cached, DiagGate refreshes it every 10 ticks
function DevMode.debug()
    local state = DevMode.debugState
    if state == nil then
        state = DevMode.readDebug()
        DevMode.debugState = state
    end
    return state
end

function DevMode.refresh()
    DevMode.debugState = nil
    DevMode.metrics.refreshes = DevMode.metrics.refreshes + 1
    return DevMode.debug()
end

function DevMode.server()
    if type(DevMode.adapters.server) == "function" then return DevMode.adapters.server() == true end
    return type(isServer) == "function" and isServer() == true
end

function DevMode.client()
    if type(DevMode.adapters.client) == "function" then return DevMode.adapters.client() == true end
    return type(isClient) == "function" and isClient() == true
end

-- the main menu has no player and no cell: MP admin status is unknown there, so the saved choice is kept
function DevMode.inGame()
    if type(DevMode.adapters.inGame) == "function" then return DevMode.adapters.inGame() == true end
    if type(getSpecificPlayer) == "function" and getSpecificPlayer(0) ~= nil then return true end
    return type(getCell) == "function" and getCell() ~= nil
end

function DevMode.accessAdmin(player)
    if player == nil or type(player.getAccessLevel) ~= "function" then return false end
    local ok, level = pcall(player.getAccessLevel, player)
    return ok and string.lower(tostring(level or "")) == "admin"
end

function DevMode.nativeAdmin(player)
    if type(isAdmin) ~= "function" then return false end
    if not DevMode.rowOn("admincheck_conn_guard") then return isAdmin() == true end
    if player == nil or not DevMode.client() then return false end
    local ok, value = pcall(isAdmin)
    return ok and value == true
end

function DevMode.admin(player)
    if type(DevMode.adapters.admin) == "function" then return DevMode.adapters.admin(player) == true end
    if DevMode.server() then return DevMode.accessAdmin(player) end
    local prefs = ProjectALife.MenuPrefs
    if type(prefs) == "table" and type(prefs.serverAdmin) == "function" then
        if player == nil and type(getSpecificPlayer) == "function" then player = getSpecificPlayer(0) end
        return prefs.serverAdmin(player) == true
    end
    if DevMode.nativeAdmin(player or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)) then return true end
    return DevMode.accessAdmin(player)
end

-- may this player switch diagnostics, the recorder, the perf HUD or developer rows on
function DevMode.allowed(player)
    if not DevMode.gateOn() then return true end
    if DevMode.debug() then return true end
    if DevMode.server() or DevMode.client() then return DevMode.admin(player) end
    return not DevMode.inGame()
end

-- a server counts as dev while the admin window, the Server_Diagnostics option or an admin session is open
function DevMode.serverWindow()
    local sd = ProjectALife.ServerDiag
    if type(sd) == "table" then
        if type(sd.option) == "function" and sd.option() == true then return true end
        if type(sd.gated) == "function" and sd.gated() == true and type(sd.on) == "function" and sd.on() == true then return true end
    end
    local service = ProjectALife.DebugService
    local by = type(service) == "table" and service.diagnosticsBy or nil
    if type(by) ~= "table" then return false end
    for _, value in pairs(by) do
        if value == true then return true end
    end
    return false
end

-- a developer context on this side: players always get false
function DevMode.on()
    if not DevMode.gateOn() then return true end
    if DevMode.debug() then return true end
    if DevMode.server() then return DevMode.serverWindow() end
    if DevMode.client() then return DevMode.admin(nil) end
    return false
end

-- a debug switch on the sandbox page: a server keeps it (its admin set it), single player needs debug mode
function DevMode.sandboxOn()
    if not DevMode.gateOn() then return true end
    if DevMode.debug() then return true end
    return DevMode.server()
end

-- the road proof car spawns only in debug mode; the row off keeps it for every new save
function DevMode.roadProofOn()
    if not DevMode.rowOn(DevMode.roadRow) then return true end
    return DevMode.debug()
end

function DevMode.line()
    return "[ALIFE-QA] DevMode gate=" .. tostring(DevMode.gateOn()) .. " debug=" .. tostring(DevMode.debug())
        .. " on=" .. tostring(DevMode.on()) .. " roadProof=" .. tostring(DevMode.roadProofOn())
end

return DevMode
