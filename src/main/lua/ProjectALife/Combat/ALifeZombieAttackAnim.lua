require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Attack = {
    data = {
        person = {
            ALifeSwipeUpright = "ALifeSwipePerson",
            ALifeSwipeAltUpright = "ALifeSwipeAltPerson",
        },
        doorClips = { ALifeSwipeUpright = true, ALifeSwipeAltUpright = true },
        thumpState = "thump",
    },
    metrics = { mapped = 0, audited = 0, thumpOnHuman = 0, doorClipOnHuman = 0 },
}
ProjectALife.ZombieAttackAnim = Attack

function Attack.reset()
    Attack.metrics = { mapped = 0, audited = 0, thumpOnHuman = 0, doorClipOnHuman = 0 }
end

function Attack.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("zattack_person_clips") == true
end

function Attack.bump(bump)
    if bump == nil or not Attack.on() then return bump end
    local mapped = Attack.data.person[bump]
    if mapped == nil then return bump end
    Attack.metrics.mapped = Attack.metrics.mapped + 1
    return mapped
end

function Attack.audit(zombie, bite)
    if zombie == nil or bite == nil or bite.zattackAudited == true then return false end
    local lab = ProjectALife.Experiments
    if lab == nil or lab.enabled("zattack_audit") ~= true then return false end
    bite.zattackAudited = true
    local metrics = Attack.metrics
    metrics.audited = metrics.audited + 1
    local found = false
    if type(zombie.getActionStateName) == "function" then
        local ok, state = pcall(zombie.getActionStateName, zombie)
        if ok and string.lower(tostring(state or "")) == Attack.data.thumpState then
            metrics.thumpOnHuman = metrics.thumpOnHuman + 1
            found = true
        end
    end
    if type(zombie.getBumpType) == "function" then
        local ok, bump = pcall(zombie.getBumpType, zombie)
        if ok and Attack.data.doorClips[bump] == true then
            metrics.doorClipOnHuman = metrics.doorClipOnHuman + 1
            found = true
        end
    end
    return found
end

function Attack.qa()
    local m = Attack.metrics
    return "zattack qa: mapped=" .. m.mapped .. " audited=" .. m.audited
        .. " thumpOnHuman=" .. m.thumpOnHuman .. " doorClipOnHuman=" .. m.doorClipOnHuman
end

return Attack
