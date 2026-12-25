-- Adapt detached, server-observed contacts to the upstream social policy.
local Names = require "ProjectALife/Records/ALifeNames"
local Relations = require "ProjectALife/Decisions/ALifeRelations"
require "ProjectALife/Talk/ALifeSpeech"
local Speech = ProjectALife.Speech
local Knowledge = ProjectALife.Knowledge

local introductions = {{t="I'm {name}. Good to meet you."}}
local greetings = {{t="Good to see you again."}}
local warnings = {{t="Keep your distance."}}

return function(uid, companionId, callbacks, shell, clock)
    local pending
    local social = {}
    ProjectALife.Reputation.configure({multiplayer = true})
    local catalog = ProjectALife.Catalog
    catalog.current = catalog.current or {factions={}, npcs={}}
    if catalog.faction("companions") == nil then
        catalog.current.factions.companions = {id="companions", relations={player="neutral"}}
    end
    Speech.adapters.clock = clock
    Speech.adapters.random = function(maximum) return ZombRandBetween(0, maximum) end
    local data = ProjectALife.DialogueData
    data.index = ProjectALife.DialogueDataIndex

    local function greetingRows()
        local shards = data.shardList("barks", "GREET_PLAYER")
        if callbacks.hasModule == nil or shards == nil then return greetings end
        for _, id in ipairs(shards) do
            if not callbacks.hasModule("ProjectALife/Talk/Data/ALifeDialogue_" .. id) then return greetings end
        end
        return data.barks.GREET_PLAYER or greetings
    end

    function social.propose(sample, username)
        if pending ~= nil or sample == nil or not sample.alive or sample.onFloor or sample.asleep then return nil end
        local contact
        for _, seen in ipairs(sample.contacts) do
            if not seen.zombie and seen.playerKey == username and seen.z == sample.z
                and (seen.x - sample.x)^2 + (seen.y - sample.y)^2 <= 36 then
                contact = seen
                break
            end
        end
        if contact == nil then return nil end
        local record = ProjectALife.ActorRegistry.read(uid)
        local player = {getUsername=function() return username end, getModData=function() return {} end}
        local context = Speech.contextFor(record, player)
        local known = callbacks.knows(username) == true or Names.knows(record, username)
        local stance = Relations.playerStance(record, player)
        local guarded = stance == "hostile" or stance == "careful"
        local rows = guarded and warnings or (known and greetingRows() or introductions)
        local vars = {name=Names.of(record)}
        local chosen = Speech.pick(rows, context, companionId or uid, username, vars)
        if chosen == nil then return nil end
        local text = Speech.render(chosen.t, vars, shell, context.psex)
        pending = {key=username, pattern=chosen.t, introduce=not guarded and not known}
        return {target=contact.identity, text=text, stance=stance}
    end

    function social.confirm(accepted)
        local line = pending
        pending = nil
        if not accepted or line == nil then return false end
        Speech.remember(companionId or uid, line.key, line.pattern)
        if line.introduce then
            local durable = callbacks.remember(line.key) == true
            local record = ProjectALife.ActorRegistry.read(uid)
            local memory = {introducedTo={}}
            for key, value in pairs(record.memory.introducedTo or {}) do memory.introducedTo[key] = value end
            if durable and Names.markIntroduced(memory, line.key) then
                Knowledge.persist(record, "introducedTo", memory.introducedTo)
            end
        end
        return true
    end

    return social
end
