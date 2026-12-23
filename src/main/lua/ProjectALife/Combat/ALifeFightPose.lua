require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Pose = {
    data = {
        leadMs = 20000,
        classes = { rifle = true, handgun = true },
    },
    metrics = { asked = 0, raised = 0, heard = 0, lead = 0, refused = 0 },
    refusals = {},
}
ProjectALife.FightPose = Pose

function Pose.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled("fightpose_aware") == true
end

function Pose.refuse(reason)
    Pose.metrics.refused = Pose.metrics.refused + 1
    Pose.refusals[reason] = (Pose.refusals[reason] or 0) + 1
    return false
end

function Pose.carries(shell)
    if type(shell.getModData) ~= "function" then return false end
    local data = shell:getModData()
    if type(data) ~= "table" or data.ProjectALifeWeaponHeld ~= true then return false end
    return Pose.data.classes[string.lower(tostring(data.ProjectALifeWeaponClass or ""))] == true
end

function Pose.busy(shell, now)
    local mark = ProjectALife.ThreatMark
    if mark ~= nil and type(mark.posed) == "function" and mark.posed(shell) == true then return true end
    local combat = ProjectALife.Combat
    return combat ~= nil and type(combat.stackHeld) == "function" and combat.stackHeld(shell, now) == true
end

function Pose.lead(actor, now)
    local alertness = ProjectALife.Alertness
    local why = "no_lead"
    if alertness ~= nil and type(alertness.holdsHeard) == "function" and alertness.holdsHeard(actor.uid, now) == true then
        if type(alertness.holdsHostile) == "function" and alertness.holdsHostile(actor.uid, now, Pose.data.leadMs) == true then
            return "heard"
        end
        why = "not_hostile"
    end
    local perception = ProjectALife.Perception
    local entry = perception ~= nil and type(perception.lastKnown) == "table" and perception.lastKnown[actor.uid] or nil
    if type(entry) ~= "table" or (entry.kind ~= "player" and entry.kind ~= "actor") then return nil, why end
    local at = tonumber(entry.atMs)
    if at == nil or now < at or now - at > Pose.data.leadMs then return nil, why end
    if alertness == nil or type(alertness.hostileTarget) ~= "function" or alertness.hostileTarget(actor, entry.target, entry.kind) ~= true then
        return nil, "not_hostile"
    end
    return "lead"
end

function Pose.aware(actor, shell, now)
    if type(actor) ~= "table" or shell == nil or type(actor.uid) ~= "string" or not Pose.on() then return false end
    now = tonumber(now) or 0
    local metrics = Pose.metrics
    metrics.asked = metrics.asked + 1
    if not Pose.carries(shell) then return Pose.refuse("weapon") end
    if Pose.busy(shell, now) then return Pose.refuse("busy") end
    local source, why = Pose.lead(actor, now)
    if source == nil then return Pose.refuse(why or "no_lead") end
    if source == "heard" then metrics.heard = metrics.heard + 1 else metrics.lead = metrics.lead + 1 end
    metrics.raised = metrics.raised + 1
    return true
end

function Pose.qaLine()
    local m, parts = Pose.metrics, {}
    for reason, count in pairs(Pose.refusals) do parts[#parts + 1] = reason .. ":" .. count end
    table.sort(parts)
    return "[ALIFE-QA] FightPose: asked=" .. m.asked .. " raised=" .. m.raised .. " heard=" .. m.heard .. " lead=" .. m.lead
        .. " refused=" .. m.refused .. " by={" .. table.concat(parts, ";") .. "}"
end

return Pose
