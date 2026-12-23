require "ProjectALife/Talk/Data/ALifeDialogueSceneIds"
local incoming = {
barks = {
["HURT"]="war_late_barks_misc_1",
["RETREAT"]="war_late_barks_misc_1",
["SPOT_STRANGER"]="war_late_barks_misc_1",
["SUPPORT_CALL"]="war_late_barks_misc_1",
},
replies = {},
yes = {},
no = {},
scenes = {
["camp"]="war_late_scenes_misc_1",
},
intents = { "intents_1" },
sceneOrder = { "war_late_scenes_misc_1" },
radio = {  },
counts = { barks = 72, scenes = 9, turns = 36, replies = 0, segments = 0, radioLines = 0 },
}
local directory = {
["war_late_scenes_misc_1"]=" war_orchard_shells war_orchard_apples war_orchard_coat war_argent_mask war_argent_name war_argent_tape war_blackglass_names war_blackglass_clean war_blackglass_home ",
}
ProjectALife.WarLateDialogueIndex = {}
function ProjectALife.WarLateDialogueIndex.install(target)
if target.warLateInstalled then return end
for _, kind in ipairs({ "barks", "scenes" }) do
    for key, values in pairs(incoming[kind]) do
        if type(values) == "string" then values = { values } end
        if type(target[kind][key]) == "string" then target[kind][key] = { target[kind][key] } end
        target[kind][key] = target[kind][key] or {}
        for _, id in ipairs(values) do target[kind][key][#target[kind][key] + 1] = id end
    end
end
for _, id in ipairs(incoming.sceneOrder) do target.sceneOrder[#target.sceneOrder + 1] = id end
for key, value in pairs(incoming.counts) do target.counts[key] = (target.counts[key] or 0) + value end
for id, names in pairs(directory) do ProjectALife.DialogueSceneIds[id] = names end
target.warLateInstalled = true
end
