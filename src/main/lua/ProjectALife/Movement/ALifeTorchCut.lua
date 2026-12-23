require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Compat/ALifeFeatureGate"

ProjectALife = ProjectALife or {}

local Torch = {
    id = "breach_torch_cut",
    store = "ProjectALife.TorchCuts",
    data = {
        chancePercent = 20,
        windowsPerBuilding = 2,
        cutMs = 6000,
        cutsPerNpc = 4,
        cooldownMs = 120000,
        startRadius = 20,
        startVolume = 20,
        endRadius = 10,
        endVolume = 1,
        motives = { raid = true, order = true },
        allowServer = false,
    },
    metrics = { started = 0, cut = 0, failed = 0, refused = 0 },
    refusals = {},
    pending = {},
    cooldown = {},
    notedAt = setmetatable({}, { __mode = "k" }),
    notedWhy = setmetatable({}, { __mode = "k" }),
}
ProjectALife.TorchCut = Torch

function Torch.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(Torch.id) == true
end

function Torch.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Torch.ledger()
    if ModData == nil or type(ModData.getOrCreate) ~= "function" then return nil end
    local ledger = ModData.getOrCreate(Torch.store)
    if type(ledger.windows) ~= "table" then ledger.windows = {} end
    if type(ledger.uses) ~= "table" then ledger.uses = {} end
    return ledger
end

function Torch.kit(actor)
    local gate = ProjectALife.FeatureGate
    local chance = tonumber(Torch.data.chancePercent) or 0
    if gate == nil or type(gate.hash01) ~= "function" or chance <= 0 then return false end
    local progression, catalog = ProjectALife.LoadoutProgression, ProjectALife.Catalog
    if progression ~= nil and catalog ~= nil and type(progression.noncombat) == "function"
            and type(catalog.npc) == "function" and progression.noncombat(catalog.npc(actor.profileId)) == true then
        return false
    end
    return gate.hash01(tostring(actor.uid) .. ":torchkit") * 100 < chance
end

function Torch.keyOf(shell, barricade)
    local breaching, policy = ProjectALife.Breaching, ProjectALife.DoorPolicy
    if breaching == nil or policy == nil or type(breaching.sides) ~= "function" or type(policy.buildingKey) ~= "function" then
        return nil
    end
    local near, far = breaching.sides(shell, barricade)
    local building = far ~= nil and type(far.getBuilding) == "function" and far:getBuilding() or nil
    if building == nil and near ~= nil and type(near.getBuilding) == "function" then building = near:getBuilding() end
    return policy.buildingKey(building)
end

function Torch.refusal(shell, barricade)
    if not Torch.on() then return "off" end
    local gate, data = ProjectALife.FeatureGate, Torch.data
    if gate == nil or type(gate.authority) ~= "function" or not gate.authority() then return "mp" end
    if type(gate.dedicated) == "function" and gate.dedicated() and data.allowServer ~= true then return "mp" end
    if type(barricade) ~= "table" and type(barricade) ~= "userdata" then return "no_barricade" end
    if type(barricade.isMetal) ~= "function" or barricade:isMetal() ~= true then return "not_sheet" end
    if (tonumber(data.windowsPerBuilding) or 0) <= 0 or (tonumber(data.chancePercent) or 0) <= 0 then return "off" end
    local policy, breaching = ProjectALife.DoorPolicy, ProjectALife.Breaching
    if policy == nil or breaching == nil or type(policy.actorOf) ~= "function" or type(breaching.motive) ~= "function" then
        return "no_policy"
    end
    local actor = policy.actorOf(shell)
    if actor == nil then return "no_actor" end
    local now = Torch.nowMs()
    local motive = breaching.motive(actor, now)
    if data.motives[tostring(motive)] ~= true then return "motive" end
    if motive == "raid" then
        local relations = ProjectALife.Relations
        if relations == nil or type(relations.hostileToPlayer) ~= "function" or relations.hostileToPlayer(actor, nil) ~= true then
            return "not_hostile"
        end
    end
    if not Torch.kit(actor) then return "no_kit" end
    local ledger = Torch.ledger()
    if ledger == nil then return "no_ledger" end
    if (tonumber(ledger.uses[actor.uid]) or 0) >= data.cutsPerNpc then return "spent" end
    local readyAt = tonumber(Torch.cooldown[actor.uid])
    if readyAt ~= nil and now < readyAt then return "cooldown" end
    local key = Torch.keyOf(shell, barricade)
    if key == nil then return "no_building" end
    if (tonumber(ledger.windows[key]) or 0) + (Torch.pending[key] or 0) >= data.windowsPerBuilding then return "cap", key end
    return nil, key
end

function Torch.may(shell, barricade)
    return Torch.refusal(shell, barricade) == nil
end

function Torch.noteRefusal(shell, why)
    if why == "off" or why == "not_sheet" or why == "no_barricade" then return end
    local now = Torch.nowMs()
    local at = Torch.notedAt[shell]
    if at ~= nil and now >= at and now - at < 5000 and Torch.notedWhy[shell] == why then return end
    Torch.notedAt[shell], Torch.notedWhy[shell] = now, why
    Torch.metrics.refused = Torch.metrics.refused + 1
    Torch.refusals[why] = (Torch.refusals[why] or 0) + 1
end

function Torch.reserve(shell, barricade)
    local why, key = Torch.refusal(shell, barricade)
    if why ~= nil then
        Torch.noteRefusal(shell, why)
        return nil, why
    end
    Torch.pending[key] = (Torch.pending[key] or 0) + 1
    Torch.metrics.started = Torch.metrics.started + 1
    return key
end

function Torch.release(entry)
    local key = entry.torchKey
    if key == nil then return false end
    entry.torchKey = nil
    local left = (Torch.pending[key] or 1) - 1
    if left > 0 then Torch.pending[key] = left else Torch.pending[key] = nil end
    return true
end

function Torch.fail(shell, entry)
    Torch.release(entry)
    local policy = ProjectALife.DoorPolicy
    local actor = policy ~= nil and type(policy.actorOf) == "function" and policy.actorOf(shell) or nil
    if actor ~= nil then Torch.cooldown[actor.uid] = Torch.nowMs() + Torch.data.cooldownMs end
    Torch.metrics.failed = Torch.metrics.failed + 1
end

function Torch.commit(shell, entry)
    local ledger = Torch.ledger()
    local policy = ProjectALife.DoorPolicy
    local actor = policy ~= nil and type(policy.actorOf) == "function" and policy.actorOf(shell) or nil
    local now = Torch.nowMs()
    if ledger ~= nil and entry.torchKey ~= nil then
        ledger.windows[entry.torchKey] = (tonumber(ledger.windows[entry.torchKey]) or 0) + 1
        if actor ~= nil then ledger.uses[actor.uid] = (tonumber(ledger.uses[actor.uid]) or 0) + 1 end
    end
    if actor ~= nil then Torch.cooldown[actor.uid] = now + Torch.data.cooldownMs end
    Torch.metrics.cut = Torch.metrics.cut + 1
end

function Torch.qaLine()
    local m, parts = Torch.metrics, {}
    for reason, count in pairs(Torch.refusals) do parts[#parts + 1] = reason .. ":" .. count end
    table.sort(parts)
    return "[ALIFE-QA] TorchCut: started=" .. m.started .. " cut=" .. m.cut .. " failed=" .. m.failed .. " refused=" .. m.refused .. " by={" .. table.concat(parts, ";") .. "}"
end

return Torch
