require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Behaviours/ALifeModuleRegistry"
require "ProjectALife/Combat/ALifeSquadTactics"

ProjectALife = ProjectALife or {}

local Focus = {
    settings = { windowMs = 4000, boost = 1.35 },
    adapters = {},
    metrics = { asked = 0, boosted = 0, off = 0, noSquad = 0 },
}
ProjectALife.FocusFire = Focus

function Focus.nowMs()
    if type(Focus.adapters.nowMs) == "function" then return tonumber(Focus.adapters.nowMs()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Focus.enabled(actor)
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.flag) == "function" and not gate.flag("Combat_FocusFire", false) then return false end
    local registry = ProjectALife.ModuleRegistry
    if registry == nil or type(registry.allows) ~= "function" then return true end
    return registry.allows(actor, "focusFire") == true
end

function Focus.configure(options)
    options = type(options) == "table" and options or {}
    for key, value in pairs(options) do
        if Focus.settings[key] ~= nil and tonumber(value) ~= nil then Focus.settings[key] = tonumber(value) end
    end
    if type(options.adapters) == "table" then Focus.adapters = options.adapters end
    return true
end

function Focus.reset()
    Focus.metrics = { asked = 0, boosted = 0, off = 0, noSquad = 0 }
end

function Focus.groupOf(actor)
    local memory = type(actor) == "table" and actor.memory or nil
    if type(memory) ~= "table" then return nil end
    return memory.groupId
end

function Focus.factor(actor, candidate, now)
    if candidate == nil or type(actor) ~= "table" then return 1 end
    if not Focus.enabled(actor) then
        Focus.metrics.off = Focus.metrics.off + 1
        return 1
    end
    Focus.metrics.asked = Focus.metrics.asked + 1
    local id = Focus.groupOf(actor)
    local tactics = ProjectALife.SquadTactics
    if id == nil or tactics == nil or type(tactics.contacts) ~= "table" then
        Focus.metrics.noSquad = Focus.metrics.noSquad + 1
        return 1
    end
    local call = tactics.contacts[id]
    if type(call) ~= "table" or call.target ~= candidate or call.reportedBy == actor.uid then return 1 end
    now = tonumber(now) or Focus.nowMs()
    local age = now - (tonumber(call.atMs) or -1e12)
    if age < 0 or age > Focus.settings.windowMs then return 1 end
    Focus.metrics.boosted = Focus.metrics.boosted + 1
    return Focus.settings.boost
end

function Focus.qaLine()
    local m = Focus.metrics
    return "[ALIFE-QA] FocusFire: asked=" .. tostring(m.asked) .. " boosted=" .. tostring(m.boosted)
        .. " off=" .. tostring(m.off) .. " noSquad=" .. tostring(m.noSquad)
end

ProjectALife.ModuleRegistry.register({
    id = "focusFire",
    kind = "craft",
    label = "Focus fire",
    summary = "A squad prefers the target a squadmate just called, so fire lands on one enemy instead of spreading.",
    defaultEnabled = true,
    evaluate = function() return nil end,
})

return Focus
