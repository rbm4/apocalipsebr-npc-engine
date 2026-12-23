require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Behaviours/ALifeModuleRegistry"
require "ProjectALife/Combat/ALifeSquadTactics"

ProjectALife = ProjectALife or {}

local Line = {
    settings = { corridor = 0.75, fromShooter = 1.6, fromTarget = 1.0, scanTiles = 40, floorGap = 0.9 },
    adapters = {},
    metrics = { checks = 0, blocked = 0, noGroup = 0, off = 0 },
}
ProjectALife.FriendlyLine = Line

function Line.enabled(actor)
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.flag) == "function" and not gate.flag("Combat_FriendlyLine", true) then return false end
    local registry = ProjectALife.ModuleRegistry
    if registry == nil or type(registry.allows) ~= "function" or actor == nil then return true end
    return registry.allows(actor, "friendlyLine") == true
end

function Line.configure(options)
    options = type(options) == "table" and options or {}
    for key, value in pairs(options) do
        if Line.settings[key] ~= nil and tonumber(value) ~= nil then Line.settings[key] = tonumber(value) end
    end
    if type(options.adapters) == "table" then Line.adapters = options.adapters end
    return true
end

function Line.reset()
    Line.metrics = { checks = 0, blocked = 0, noGroup = 0, off = 0 }
end

function Line.actorOf(shell)
    if type(Line.adapters.actorOf) == "function" then return Line.adapters.actorOf(shell) end
    local registry = ProjectALife.ActorRegistry
    if registry == nil or shell == nil or type(shell.getModData) ~= "function" then return nil end
    local data = shell:getModData()
    local uid = type(data) == "table" and data.ProjectALifeUID or nil
    if type(uid) ~= "string" then return nil end
    return (registry.peek or registry.read)(uid)
end

function Line.mates(actor, x, y)
    if type(Line.adapters.mates) == "function" then return Line.adapters.mates(actor, x, y) end
    local memory = type(actor) == "table" and actor.memory or nil
    local tactics = ProjectALife.SquadTactics
    if type(memory) ~= "table" or memory.groupId == nil or tactics == nil then return nil end
    local _, list = tactics.livingMembers(memory.groupId, actor.uid, x, y, Line.settings.scanTiles)
    return list
end

function Line.crosses(sx, sy, tx, ty, mx, my)
    local dx, dy = tx - sx, ty - sy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then return false end
    local rx, ry = mx - sx, my - sy
    local along = (rx * dx + ry * dy) / length
    local off = math.abs(rx * dy - ry * dx) / length
    local s = Line.settings
    return along >= s.fromShooter and along <= length - s.fromTarget and off <= s.corridor
end

function Line.blocks(shell, sx, sy, tx, ty, sz)
    if shell == nil or sx == nil or tx == nil then return false end
    local actor = Line.actorOf(shell)
    if actor == nil then
        Line.metrics.noGroup = Line.metrics.noGroup + 1
        return false
    end
    if not Line.enabled(actor) then
        Line.metrics.off = Line.metrics.off + 1
        return false
    end
    Line.metrics.checks = Line.metrics.checks + 1
    local list = Line.mates(actor, sx, sy)
    if type(list) ~= "table" then
        Line.metrics.noGroup = Line.metrics.noGroup + 1
        return false
    end
    for index = 1, #list do
        local mate = list[index].shell
        if mate ~= nil and mate ~= shell and type(mate.getX) == "function" then
            local mz = type(mate.getZ) == "function" and mate:getZ() or sz
            if sz == nil or mz == nil or math.abs(mz - sz) < Line.settings.floorGap then
                if Line.crosses(sx, sy, tx, ty, mate:getX(), mate:getY()) then
                    Line.metrics.blocked = Line.metrics.blocked + 1
                    return true, mate
                end
            end
        end
    end
    return false
end

function Line.qaLine()
    local m = Line.metrics
    return "[ALIFE-QA] FriendlyLine: checks=" .. tostring(m.checks) .. " blocked=" .. tostring(m.blocked)
        .. " noGroup=" .. tostring(m.noGroup) .. " off=" .. tostring(m.off)
end

ProjectALife.ModuleRegistry.register({
    id = "friendlyLine",
    kind = "craft",
    label = "Friendly line",
    summary = "A shooter holds fire and sidesteps when a squadmate stands in the line of fire.",
    defaultEnabled = true,
    evaluate = function() return nil end,
})

return Line
