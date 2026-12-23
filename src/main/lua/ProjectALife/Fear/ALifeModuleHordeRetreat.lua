require "ProjectALife/Behaviours/ALifeModuleRegistry"
require "ProjectALife/Fear/ALifeModuleFear"

ProjectALife = ProjectALife or {}

local Registry = ProjectALife.ModuleRegistry

local Horde = {
    settings = {
        enabled = false,
        count = 8,
        radius = 30,
        scope = 2,
        cacheMs = 1000,
        combatCheckMs = 1000,
    },
    counts = {},
    combatChecks = {},
}
ProjectALife.ModuleHordeRetreat = Horde

local function clamp(value, low, high, fallback)
    value = tonumber(value)
    if value == nil then return fallback end
    return math.max(low, math.min(high, math.floor(value)))
end

function Horde.configure(options)
    options = type(options) == "table" and options or {}
    local settings = Horde.settings
    settings.enabled = options.enabled == true
    settings.count = clamp(options.count, 2, 60, settings.count)
    settings.radius = clamp(options.radius, 5, 80, settings.radius)
    local scope = clamp(options.scope, 1, 2, settings.scope)
    if tonumber(options.scope) ~= nil and tonumber(options.scope) ~= scope then scope = 2 end
    settings.scope = scope
    Horde.counts = {}
    Horde.combatChecks = {}
end

function Horde.npcBody(body)
    if ProjectALife.ForeignAllies ~= nil and ProjectALife.ForeignAllies.is(body) then return true end
    local ok, uid = pcall(function() return body:getVariableString("ALifeUID") end)
    if ok and type(uid) == "string" and uid ~= "" then return true end
    local owned = false
    pcall(function()
        local data = body:getModData()
        owned = type(data) == "table" and data.ProjectALifeOwned ~= nil
    end)
    return owned
end

function Horde.inScope(actor)
    if Horde.settings.scope == 1 then return true end
    local fear = ProjectALife.ModuleFear
    if fear == nil or type(fear.memberClass) ~= "function" then return true end
    local ok, class = pcall(fear.memberClass, actor)
    return not (ok and class == "military")
end

function Horde.count(actor, shell, now)
    local cached = Horde.counts[actor.uid]
    if cached ~= nil and now >= cached.atMs and now - cached.atMs < Horde.settings.cacheMs then
        return cached.count, cached.nearest
    end
    local count, nearest, nearestSquared = 0, nil, nil
    pcall(function()
        local sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
        local reach = Horde.settings.radius * Horde.settings.radius
        local list = getCell():getZombieList()
        for index = 0, list:size() - 1 do
            local body = list:get(index)
            if body ~= nil and body ~= shell and not body:isDead() and math.abs(body:getZ() - sz) < 1
                    and not Horde.npcBody(body) then
                local dx, dy = body:getX() - sx, body:getY() - sy
                local squared = dx * dx + dy * dy
                if squared <= reach then
                    count = count + 1
                    if nearestSquared == nil or squared < nearestSquared then
                        nearest, nearestSquared = body, squared
                    end
                end
            end
        end
    end)
    Horde.counts[actor.uid] = { atMs = now, count = count, nearest = nearest }
    return count, nearest
end

function Horde.retreatDistance()
    return math.max(12, math.min(40, math.floor(Horde.settings.radius / 2)))
end

function Horde.combatCheckDue(uid, now)
    if uid == nil then return false end
    now = tonumber(now) or 0
    if now < (Horde.combatChecks[uid] or 0) then return false end
    Horde.combatChecks[uid] = now + Horde.settings.combatCheckMs
    return true
end

function Horde.alarmed(actor, shell, now)
    if not Horde.settings.enabled or type(actor) ~= "table" or actor.uid == nil or shell == nil then return false end
    if type(Registry.allows) == "function" and not Registry.allows(actor, "hordeRetreat") then return false end
    if not Horde.inScope(actor) then return false end
    local count, nearest = Horde.count(actor, shell, tonumber(now) or 0)
    if count < Horde.settings.count or nearest == nil then return false end
    return true, nearest
end

function Horde.canDefend(actor, shell, target, now)
    local weapons, survival = ProjectALife.Weapons, ProjectALife.Survival
    if weapons == nil or type(weapons.bestReloadableRanged) ~= "function"
            or weapons.bestReloadableRanged(shell) == nil then return false end
    if survival == nil or type(survival.evaluate) ~= "function"
            or survival.evaluate(actor, shell, target, now) ~= "fight" then return false end
    if type(Registry.allows) == "function" and not Registry.allows(actor, "withdraw") then return false end
    return true
end

function Horde.evaluate(actor, shell, context)
    if not Horde.settings.enabled or type(context.startRetreat) ~= "function" then return nil end
    if type(actor) ~= "table" or actor.uid == nil or shell == nil then return nil end
    if not Horde.inScope(actor) then return nil end
    local loop = ProjectALife.DecisionLoop
    local current = loop ~= nil and type(loop.states) == "table" and loop.states[actor.uid] or nil
    if type(current) == "table" and current.kind == "retreat" then return nil end
    local now = tonumber(context.now) or 0
    local count, nearest = Horde.count(actor, shell, now)
    if count < Horde.settings.count or nearest == nil then return nil end
    if Horde.canDefend(actor, shell, nearest, now) then
        if type(current) == "table" and current.kind == "combat" then return nil end
        if type(context.startCombat) == "function" then
            local combat = context.startCombat(actor, shell, nearest, "zombie", "horde_defence")
            if combat ~= nil then return combat end
        end
    end
    return context.startRetreat(actor, shell, nearest, "zombie", now, "horde")
end

Registry.register({
    id = "hordeRetreat",
    label = "Retreat from hordes",
    summary = "When the sandbox option is on, NPCs pull back once enough zombies are close by.",
    kind = "reaction",
    priority = 27,
    defaultEnabled = true,
    evaluate = Horde.evaluate,
})

return Horde
