ProjectALife = ProjectALife or {}
local incoming = {
barks = {
["HELI_CREW_KOS"]="crew_barks_1",
},
counts = { barks = 22 },
}
ProjectALife.CrewDialogueIndex = {}
function ProjectALife.CrewDialogueIndex.install(target)
if target.crewInstalled then return end
for key, id in pairs(incoming.barks) do
    if type(target.barks[key]) == "string" then target.barks[key] = { target.barks[key] } end
    target.barks[key] = target.barks[key] or {}
    target.barks[key][#target.barks[key] + 1] = id
end
for key, value in pairs(incoming.counts) do target.counts[key] = (target.counts[key] or 0) + value end
target.crewInstalled = true
end
