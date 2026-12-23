require "ProjectALife/Core/ALifeExperiments"
ProjectALife = ProjectALife or {}
local incoming = {
barks = {
["AFTER_FIGHT"]="followb_barks_1",
["ENC_PAID"]="followb_barks_1",
["FALL_BACK"]="followb_barks_1",
["FOUND_FOOD"]="followb_barks_1",
["GREET_PLAYER"]="followb_barks_1",
["HEARD_GUNSHOT"]="followb_barks_1",
["HORDE_SPOTTED"]="followb_barks_1",
["KILL_CONFIRMED"]="followb_barks_1",
},
counts = { barks = 448 },
}
ProjectALife.FollowBDialogueIndex = {}
function ProjectALife.FollowBDialogueIndex.install(target)
if target.followBInstalled then return end
local experiments = ProjectALife.Experiments
if experiments ~= nil and type(experiments.enabled) == "function" and not experiments.enabled("followb_lines") then return end
for key, id in pairs(incoming.barks) do
    if type(target.barks[key]) == "string" then target.barks[key] = { target.barks[key] } end
    target.barks[key] = target.barks[key] or {}
    target.barks[key][#target.barks[key] + 1] = id
end
for key, value in pairs(incoming.counts) do target.counts[key] = (target.counts[key] or 0) + value end
target.followBInstalled = true
end
