require "ProjectALife/Core/ALifeExperiments"
ProjectALife = ProjectALife or {}
local incoming = {
barks = {
["HURT"]="barks_combat_1",
["COMBAT_ATTACK"]="barks_combat_1",
["RELOAD"]="barks_combat_1",
["OUT_OF_AMMO"]="barks_combat_1",
["LOW_AMMO"]="barks_combat_1",
["WEAPON_JAM"]="barks_combat_1",
["MELEE_ENGAGE"]="barks_combat_1",
["TAKING_COVER"]="barks_combat_1",
["UNDER_FIRE"]="barks_combat_1",
["SUPPRESSED"]="barks_combat_1",
["ALLY_HIT"]="barks_combat_1",
["ALLY_DOWN"]="barks_combat_1",
["LEADER_DOWN"]="barks_combat_1",
["CONTACT_HOSTILE"]="barks_combat_1",
["CONTACT_INFECTED"]="barks_combat_1",
["FALL_BACK"]="barks_combat_1",
["RETREAT"]="barks_combat_1",
["PLEAD"]="barks_combat_1",
["SURRENDER"]="barks_combat_1",
["KILL_CONFIRMED"]="barks_combat_1",
["HIT_CONFIRMED"]="barks_combat_1",
["AFTER_FIGHT"]="barks_combat_1",
["MEDIC_HELP"]="barks_combat_1",
["AIMED_AT"]="barks_combat_1",
},
more = {
["LEAVING_COVER"]="barks_combat_2",
["ADVANCE"]="barks_combat_2",
["STACK_UP"]="barks_combat_2",
["BREACH"]="barks_combat_2",
["BREACH_FAILED"]="barks_combat_2",
["AMBUSH_READY"]="barks_combat_2",
["AREA_OVERRUN"]="barks_combat_2",
["RAID_RETREAT"]="barks_combat_2",
["RAID_START"]="barks_combat_2",
["WEAPON_SWITCH"]="barks_combat_2",
["GRABBED"]="barks_combat_2",
["KNOCKED_DOWN"]="barks_combat_2",
["INFECTED_DOWN"]="barks_combat_2",
["STEADY"]="barks_combat_2",
["SUPPRESS_FIRE"]="barks_combat_2",
["MEDIC_HELP"]="barks_combat_2",
["HIT_CONFIRMED"]="barks_combat_2",
["FLANK_COMPLETE"]="barks_combat_2",
["LOST_TARGET"]="barks_combat_2",
["WARN_BEFORE_ATTACK"]="barks_combat_2",
["WEAPON_JAM"]="barks_combat_2",
["PLEAD"]="barks_combat_2",
["SURRENDER"]="barks_combat_2",
["RETREAT"]="barks_combat_2",
["AIMED_AT"]="barks_combat_2",
["ALLY_DOWN"]="barks_combat_2",
},
third = {
["ADVANCE"]="barks_combat_3",
["AMBUSH_READY"]="barks_combat_3",
["AREA_OVERRUN"]="barks_combat_3",
["BREACH"]="barks_combat_3",
["BREACH_FAILED"]="barks_combat_3",
["FALL_BACK"]="barks_combat_3",
["GRABBED"]="barks_combat_3",
["INFECTED_DOWN"]="barks_combat_3",
["KILL_CONFIRMED"]="barks_combat_3",
["KNOCKED_DOWN"]="barks_combat_3",
["LEAVING_COVER"]="barks_combat_3",
["MELEE_ENGAGE"]="barks_combat_3",
["STACK_UP"]="barks_combat_3",
["STEADY"]="barks_combat_3",
["WEAPON_SWITCH"]="barks_combat_3",
["HIT_CONFIRMED"]="barks_combat_3",
["MEDIC_HELP"]="barks_combat_3",
["MULTIPLE_CONTACTS"]="barks_combat_3",
["SUPPRESSED"]="barks_combat_3",
["TAKING_COVER"]="barks_combat_3",
["CLOSE_CONTACT"]="barks_combat_3",
["UNDER_FIRE"]="barks_combat_3",
["WARN_BEFORE_ATTACK"]="barks_combat_3",
["SUPPRESS_FIRE"]="barks_combat_3",
["ALLY_DOWN"]="barks_combat_3",
["ALLY_HIT"]="barks_combat_3",
["LEADER_DOWN"]="barks_combat_3",
},
counts = { barks = 1614 },
}
ProjectALife.CombatDialogueIndex = {}
function ProjectALife.CombatDialogueIndex.install(target)
if target.combatLinesInstalled then return end
local experiments = ProjectALife.Experiments
if experiments ~= nil and type(experiments.enabled) == "function" and not experiments.enabled("dialogue_state_lines") then return end
for key, id in pairs(incoming.barks) do
    if type(target.barks[key]) == "string" then target.barks[key] = { target.barks[key] } end
    target.barks[key] = target.barks[key] or {}
    target.barks[key][#target.barks[key] + 1] = id
end
for key, id in pairs(incoming.more) do
    if type(target.barks[key]) == "string" then target.barks[key] = { target.barks[key] } end
    target.barks[key] = target.barks[key] or {}
    target.barks[key][#target.barks[key] + 1] = id
end
for key, id in pairs(incoming.third) do
    if type(target.barks[key]) == "string" then target.barks[key] = { target.barks[key] } end
    target.barks[key] = target.barks[key] or {}
    target.barks[key][#target.barks[key] + 1] = id
end
for key, value in pairs(incoming.counts) do target.counts[key] = (target.counts[key] or 0) + value end
target.combatLinesInstalled = true
end
