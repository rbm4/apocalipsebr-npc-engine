require "ProjectALife/Records/ALifeCatalog"
require "ProjectALife/Core/ALifePlayerLocator"
require "ProjectALife/Records/ALifeRelationLayers"
require "ProjectALife/Core/ALifeLegacyIds"

ProjectALife = ProjectALife or {}

local Catalog = ProjectALife.Catalog
local PlayerLocator = ProjectALife.PlayerLocator
local Layers = ProjectALife.RelationLayers
local Reputation = {
    TAG = "ProjectALife.Reputation.v1",
    SCHEMA = 1,
    adapters = {},
    storage = nil,
    dirty = false,
}
ProjectALife.Reputation = Reputation

local function nowHours()
    if type(Reputation.adapters.nowHours) == "function" then
        return Reputation.adapters.nowHours()
    end
    local hours
    pcall(function() hours = getGameTime():getWorldAgeHours() end)
    if tonumber(hours) ~= nil then return tonumber(hours) end
    if type(Reputation.adapters.nowMs) == "function" then
        return (tonumber(Reputation.adapters.nowMs()) or 0) / 3600000
    end
    if type(getTimestampMs) == "function" then return getTimestampMs() / 3600000 end
    return os.time() / 3600
end

local function authoritative()
    local value = Reputation.adapters.authoritative
    if type(value) == "function" then
        local ok, answer = pcall(value)
        return ok and answer == true
    end
    if value ~= nil then return value == true end
    return not (type(isClient) == "function" and isClient()
        and (type(isServer) ~= "function" or not isServer()))
end

function Reputation.featureOff()
    return ProjectALife.Features ~= nil and not ProjectALife.Features.on("Reputation")
end

function Reputation.keepGuard()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return true end
    return lab.enabled("rep_keep_guard") == true
end

Reputation.keptStores = 0

function Reputation.keepStored(state, field)
    if type(state) ~= "table" or type(state[field]) ~= "table" or not Reputation.keepGuard() then return false end
    Reputation.keptStores = Reputation.keptStores + 1
    print("[ALIFE-REP] kept stored " .. tostring(field) .. " schema=" .. tostring(state.schema))
    return true
end

Reputation.migratedKeys = 0

function Reputation.migrateKeys(state)
    local legacy = ProjectALife.LegacyIds
    if legacy == nil or type(state.players) ~= "table" or not Reputation.keepGuard() or Reputation.featureOff() then return 0 end
    local moved = 0
    for _, playerState in pairs(state.players) do
        if type(playerState) == "table" then
            local moves
            for factionId, entry in pairs(playerState) do
                local mapped = type(factionId) == "string" and legacy.map(factionId) or factionId
                if mapped ~= factionId then
                    moves = moves or {}
                    moves[#moves + 1] = { factionId, mapped, entry }
                end
            end
            for _, move in ipairs(moves or {}) do
                playerState[move[1]] = nil
                if playerState[move[2]] == nil then playerState[move[2]] = move[3] end
                moved = moved + 1
            end
        end
    end
    if moved > 0 then
        Reputation.migratedKeys = Reputation.migratedKeys + moved
        Reputation.dirty = true
        print("[ALIFE-REP] migrated " .. moved .. " stored faction ids to the current names")
    end
    return moved
end

local function storage()
    if Reputation.storage ~= nil then return Reputation.storage end
    local result
    if type(Reputation.adapters.getOrCreate) == "function" then
        result = Reputation.adapters.getOrCreate(Reputation.TAG)
    elseif ModData ~= nil and type(ModData.getOrCreate) == "function" then
        result = ModData.getOrCreate(Reputation.TAG)
    end
    if type(result) ~= "table" then return nil, "mod_data_unavailable" end
    if result.schema == nil then
        result.schema = Reputation.SCHEMA
        if not Reputation.keepStored(result, "players") then result.players = {} end
        Reputation.dirty = true
    elseif result.schema ~= Reputation.SCHEMA then
        if not Reputation.keepStored(result, "players") then
            return nil, "reputation_schema_unsupported:" .. tostring(result.schema)
        end
    end
    result.players = type(result.players) == "table" and result.players or {}
    Reputation.migrateKeys(result)
    Reputation.storage = result
    return result
end

local function owned(character)
    local data
    pcall(function() data = character:getModData() end)
    return type(data) == "table" and (data.ProjectALifeOwned == true
        or data.ProjectALifeActor == true)
end

local function multiplayer()
    local value = Reputation.adapters.multiplayer
    if type(value) == "function" then
        local ok, answer = pcall(value)
        return ok and answer == true
    end
    if value ~= nil then return value == true end
    local server = type(isServer) == "function" and isServer()
    local client = type(isClient) == "function" and isClient()
    return server or client
end

Reputation.humanMemo = {}
Reputation.humanCount = 0

function Reputation.human(player)
    if player == nil or type(player) == "string" then return false end
    if type(instanceof) == "function" then
        local typeOk, isPlayer = pcall(instanceof, player, "IsoPlayer")
        if not typeOk or isPlayer ~= true then return false end
    elseif owned(player) then
        return false
    end
    local known = Reputation.humanMemo[player]
    if known ~= nil then return known end
    local human = true
    if type(player.isAnimal) == "function" and player:isAnimal() == true then human = false end
    if human and type(player.isNpc) == "function" and player:isNpc() == true then human = false end
    if Reputation.humanCount >= 32 then Reputation.humanMemo, Reputation.humanCount = {}, 0 end
    Reputation.humanMemo[player] = human
    Reputation.humanCount = Reputation.humanCount + 1
    return human
end

function Reputation.animalBody(body)
    if body == nil or type(body) == "string" then return false end
    if type(body.isAnimal) == "function" and body:isAnimal() == true then return true end
    return type(instanceof) == "function" and instanceof(body, "IsoAnimal") == true
end

function Reputation.playerKey(player)
    if type(player) == "string" and player ~= "" then return player end
    if player == nil then return nil end
    if not Reputation.human(player) then return nil end
    if type(Reputation.adapters.playerKey) == "function" then
        local ok, value = pcall(Reputation.adapters.playerKey, player)
        if ok and type(value) == "string" and value ~= "" then return value end
    end
    local indexable = type(player) == "table" or type(player) == "userdata"
    local ok = indexable and player.getUsername ~= nil
    local username = ok and player:getUsername() or nil
    local playerNum = indexable and player.getPlayerNum ~= nil and player:getPlayerNum() or nil
    if tonumber(playerNum) == nil and (not ok or username == nil) then return nil end
    if multiplayer() and ok and username ~= nil and tostring(username) ~= "" then
        return tostring(username)
    end
    return "sp:" .. tostring(math.max(0, math.floor(tonumber(playerNum) or 0)))
end

local function factionIdOf(actorOrFaction)
    if type(actorOrFaction) == "string" then return actorOrFaction end
    if type(actorOrFaction) == "table" and type(actorOrFaction.factionId) == "string" then
        return actorOrFaction.factionId
    end
    local data
    pcall(function() data = actorOrFaction:getModData() end)
    if type(data) ~= "table" then return nil end
    if type(data.ProjectALifeFactionId) == "string" then
        return data.ProjectALifeFactionId
    end
    local registry = ProjectALife.ActorRegistry
    local actor = type(data.ProjectALifeUID) == "string" and registry
        and registry.read(data.ProjectALifeUID) or nil
    return actor and actor.factionId or nil
end

local function normalized(value)
    value = string.lower(tostring(value or ""))

    if value == "suspicious" then return "careful" end
    if value == "allied" then return "friendly" end
    if value == "friendly" or value == "neutral" or value == "hostile"
            or value == "careful" then
        return value
    end
    return nil
end

function Reputation.defaultStatus(actorOrFaction, player)
    return normalized(Reputation.baselineFor(player, actorOrFaction))
end

Reputation.provokedForgetHours = 24

local function overrideFor(player, actorOrFaction)
    if Reputation.featureOff() then return nil end
    local factionId, key = factionIdOf(actorOrFaction), Reputation.playerKey(player)
    if factionId == nil or key == nil then return nil end
    local state = storage()
    local playerState = state and state.players[key] or nil
    local entry = type(playerState) == "table" and playerState[factionId] or nil
    if type(entry) ~= "table" then return nil end
    if entry.cause == "provoked"
            and nowHours() - (tonumber(entry.atHours) or 0) > Reputation.provokedForgetHours then
        return nil
    end
    return normalized(entry.status)
end

function Reputation.recordedStatus(player, actorOrFaction)
    return overrideFor(player, actorOrFaction)
end

function Reputation.statusFor(player, actorOrFaction)
    return overrideFor(player, actorOrFaction)
        or Reputation.defaultStatus(actorOrFaction, player)
end

local function playerObject(key, hint)
    if hint ~= nil and type(hint) ~= "string"
            and Reputation.playerKey(hint) == key then return hint end
    for _, player in ipairs(PlayerLocator.list(Reputation.adapters.players)) do
        if Reputation.playerKey(player) == key then return player end
    end
    return nil
end

function Reputation.baselineFor(player, actorOrFaction)
    local factionId = factionIdOf(actorOrFaction)
    local faction = factionId and Catalog.faction(factionId) or nil
    if faction == nil then return nil end
    if type(player) == "string" then player = playerObject(player) end
    return (Layers.towardPlayer(faction, Layers.professionOf(player)))
end

local function send(player, payload)
    if type(Reputation.adapters.send) == "function" then
        return Reputation.adapters.send(
            player, "ProjectALife", "reputationSync", payload) ~= false
    end
    local dedicated = type(isServer) == "function" and isServer()
    if not dedicated and ProjectALife.StatusStore
            and type(ProjectALife.StatusStore.receive) == "function" then
        ProjectALife.StatusStore.receive("ProjectALife", "reputationSync", payload)
        return true
    end
    if type(sendServerCommand) ~= "function" then return false end
    sendServerCommand(player, "ProjectALife", "reputationSync", payload)
    return true
end

function Reputation.snapshotFor(player)
    if Reputation.featureOff() then return nil, "feature_off" end
    local key = Reputation.playerKey(player)
    if key == nil then return nil, "player_required" end
    local state, reason = storage()
    if state == nil then return nil, reason end
    local result = {
        schema = Reputation.SCHEMA,
        playerKey = key,
        generatedAtHours = nowHours(),
        lastKnown = true,
        profession = Layers.professionOf(player) or "",
        relations = {},
    }
    local playerState = state.players[key]
    if type(playerState) == "table" then
        for factionId, entry in pairs(playerState) do
            if type(entry) == "table" and normalized(entry.status) ~= nil then
                local faction = Catalog.faction(factionId)
                result.relations[#result.relations + 1] = {
                    factionId = factionId,
                    factionName = faction and faction.general
                        and faction.general.name or factionId,
                    status = normalized(entry.status),
                    cause = entry.cause,
                    atHours = tonumber(entry.atHours) or 0,
                }
            end
        end
    end
    table.sort(result.relations, function(left, right)
        return tostring(left.factionName) < tostring(right.factionName)
    end)
    local personal = ProjectALife.PersonalRep
    if personal ~= nil and type(personal.snapshotFor) == "function" then
        local ok, view = pcall(personal.snapshotFor, player)
        if ok and type(view) == "table" then result.personal = view end
    end
    local track = ProjectALife.RepTrack
    if track ~= nil and type(track.humans) == "function" then result.humans = track.humans(player) end
    return result
end

function Reputation.sync(player)
    if not authoritative() then return false, "server_authority_required" end
    local payload, reason = Reputation.snapshotFor(player)
    if payload == nil then return false, reason end
    return send(player, payload)
end

local function setHostile(player, actorOrFaction, cause)
    if Reputation.featureOff() then return false, "feature_off" end
    if not authoritative() then return false, "server_authority_required" end
    local factionId, key = factionIdOf(actorOrFaction), Reputation.playerKey(player)
    if factionId == nil then return false, "faction_required" end
    if key == nil then return false, "player_required" end
    local baseline = Reputation.defaultStatus(factionId, player)
    if baseline == nil or baseline == "hostile" then return false, "unchanged" end
    local state, reason = storage()
    if state == nil then return false, reason end
    local playerState = state.players[key]
    if type(playerState) ~= "table" then
        playerState = {}
        state.players[key] = playerState
    end
    local previous = playerState[factionId]

    if type(previous) == "table" and previous.status == "hostile"
            and previous.cause == "attack" then
        return false, "unchanged"
    end
    if type(previous) == "table" and previous.status == "hostile"
            and previous.cause == cause then
        return false, "unchanged"
    end
    playerState[factionId] = {
        status = "hostile",
        cause = cause,
        atHours = nowHours(),
    }
    Reputation.dirty = true
    local live = playerObject(key, player)
    if live ~= nil then Reputation.sync(live) end
    return true
end

function Reputation.escalationBaseline(actorOrFaction, player)
    return Reputation.baselineFor(player, actorOrFaction)
end

Reputation.escalation = {

    allied = {},

    friendly = { attack = "wound", kill = "kill" },

    neutral = { attack = "attack", kill = "attack" },

    careful = { attack = "attack", kill = "attack", provoked = "provoked" },

    hostile = {},
}

function Reputation.escalate(player, actorOrFaction, deed)
    if Reputation.featureOff() then return false, "feature_off" end
    if not authoritative() then return false, "server_authority_required" end
    local relations = ProjectALife.Relations
    if relations ~= nil and type(relations.actorRecord) == "function"
            and type(relations.isSelfDefence) == "function" then
        local victim = relations.actorRecord(actorOrFaction)
        if victim ~= nil and relations.isSelfDefence(player, victim) then return false, "self_defence" end
    end
    local baseline = Reputation.escalationBaseline(actorOrFaction, player)
    if baseline == nil then return false, "unknown_faction" end
    local world = ProjectALife.WorldDirector
    if world ~= nil then world.noteDeed(player, actorOrFaction, deed) end
    local row = Reputation.escalation[baseline]
    local cause = type(row) == "table" and row[tostring(deed or "")] or nil
    if cause == nil then return false, "unchanged" end
    return setHostile(player, actorOrFaction, cause)
end

function Reputation.recordOf(actorOrFaction)
    if type(actorOrFaction) == "table" then return actorOrFaction, nil end
    local shell = actorOrFaction
    if shell == nil or type(shell.getModData) ~= "function" then return nil, nil end
    local ok, data = pcall(shell.getModData, shell)
    local uid = ok and type(data) == "table" and data.ProjectALifeUID or nil
    local registry = ProjectALife.ActorRegistry
    if uid == nil or registry == nil then return nil, shell end
    local record = (registry.peek or registry.read)(tostring(uid))
    return record, shell
end

function Reputation.selfDefence(player, actorOrFaction)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("react_rep_selfdefence") ~= true then return false end
    local personal = ProjectALife.PersonalRep
    if personal == nil then return false end
    local record, shell = Reputation.recordOf(actorOrFaction)
    if type(record) ~= "table" then return false end
    if type(personal.robberKill) == "function" and personal.robberKill(record, player, shell) == true then return true end
    if type(personal.aggressorKill) == "function" and personal.aggressorKill(record, player, shell) == true then return true end
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" then return false end
    if type(personal.handsUp) == "function" and personal.handsUp(shell) == true then return false end
    local ok, stance = pcall(relations.playerStance, record, player)
    return ok and stance == "hostile"
end

function Reputation.onPlayerDamagedActor(player, actorOrFaction)
    if Reputation.selfDefence(player, actorOrFaction) then
        Reputation.selfDefenceSkips = (Reputation.selfDefenceSkips or 0) + 1
        return false, "self_defence"
    end
    return Reputation.escalate(player, actorOrFaction, "attack")
end

function Reputation.hostileVictim(player, actorOrFaction, shell)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("rep_kill_hostile_scope") ~= true then return false end
    if type(actorOrFaction) ~= "table" then return false end
    if Reputation.escalationBaseline(actorOrFaction, player) == "hostile" then return false end
    local personal, relations = ProjectALife.PersonalRep, ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" then return false end
    if personal ~= nil and type(personal.handsUp) == "function" and personal.handsUp(shell) == true then return false end
    local memory = type(actorOrFaction.memory) == "table" and actorOrFaction.memory or {}
    if memory.hostileOverride ~= true then
        if Reputation.recordedStatus(player, actorOrFaction) == "hostile" then return false end
        local key = Reputation.playerKey(player)
        local hitAt = key ~= nil and type(memory.hitByAt) == "table" and tonumber(memory.hitByAt[key]) or nil
        local grudge = key ~= nil and type(memory.hostileToPlayerKeys) == "table" and memory.hostileToPlayerKeys[key] == true
        if (hitAt ~= nil or grudge) and not (personal ~= nil and type(personal.engagedFirst) == "function" and personal.engagedFirst(actorOrFaction, key) == true) then return false end
    end
    local ok, stance = pcall(relations.playerStance, actorOrFaction, player)
    return ok and stance == "hostile"
end

function Reputation.onPlayerKilledActor(player, actorOrFaction, shell)
    local personal = ProjectALife.PersonalRep
    if type(actorOrFaction) == "table" and personal ~= nil and type(personal.robberKill) == "function"
            and personal.robberKill(actorOrFaction, player, shell) == true then
        return false, "robber"
    end
    if type(actorOrFaction) == "table" and personal ~= nil and type(personal.aggressorKill) == "function"
            and personal.aggressorKill(actorOrFaction, player, shell) == true then
        return false, "aggressor"
    end
    if Reputation.hostileVictim(player, actorOrFaction, shell) then
        Reputation.hostileVictimSkips = (Reputation.hostileVictimSkips or 0) + 1
        return false, "hostile_victim"
    end
    return Reputation.escalate(player, actorOrFaction, "kill")
end

function Reputation.onPlayerProvoked(player, actorOrFaction)
    return Reputation.escalate(player, actorOrFaction, "provoked")
end

function Reputation.onPlayerDied(player)
    if Reputation.featureOff() then return false, "feature_off" end
    if not authoritative() then return false, "server_authority_required" end
    local key = Reputation.playerKey(player)
    if key == nil then return false, "player_required" end
    if type(player) ~= "string" and type(player.isDead) == "function" and player:isDead() ~= true then
        return false, "alive"
    end
    local state, reason = storage()
    if state == nil then return false, reason end
    local playerState = state.players[key]
    if type(playerState) ~= "table" then return false, "unchanged" end
    local changed = false
    for factionId, entry in pairs(playerState) do
        if type(entry) == "table" and (entry.cause == "kill" or entry.cause == "wound")
                and Reputation.defaultStatus(factionId, player) == "friendly" then
            playerState[factionId] = nil
            changed = true
        end
    end
    local populated = false
    for _ in pairs(playerState) do populated = true end
    if not populated then state.players[key] = nil end
    if not changed then return false, "unchanged" end
    Reputation.dirty = true
    local live = playerObject(key, player)
    if live ~= nil then Reputation.sync(live) end
    return true
end

function Reputation.onCharacterDied(character)
    if not Reputation.human(character) then return false, "not_a_player" end
    Reputation.onPlayerDied(character)
    -- rep_rejoin_keep: only a dead chars row starts a new life, so mark it on every death path
    local reset = ProjectALife.CharacterReset
    if reset ~= nil and type(reset.rowOn) == "function" and reset.rowOn("rep_rejoin_keep")
            and not (type(character.isDead) == "function" and character:isDead() ~= true) then
        pcall(reset.onPlayerDied, character)
    end
    local personal = ProjectALife.PersonalRep
    if personal ~= nil then pcall(personal.onPlayerDied, character) end
    local track = ProjectALife.RepTrack
    if track ~= nil then pcall(track.onPlayerDied, character) end
    return true
end

function Reputation.forgetPlayer(player)
    if Reputation.featureOff() then return false, "feature_off" end
    if not authoritative() then return false, "server_authority_required" end
    local key = Reputation.playerKey(player)
    if key == nil then return false, "player_required" end
    local state, reason = storage()
    if state == nil then return false, reason end
    if state.players[key] == nil then return false, "unchanged" end
    state.players[key] = nil
    Reputation.dirty = true
    local live = playerObject(key, player)
    if live ~= nil then Reputation.sync(live) end
    return true
end

-- true when the store holds a row for this player key
function Reputation.hasPlayerData(key)
    if type(key) ~= "string" then return false end
    local state = storage()
    return type(state) == "table" and type(state.players) == "table" and state.players[key] ~= nil
end

function Reputation.configure(adapters)
    Reputation.adapters = adapters or {}
    Reputation.storage = nil
    Reputation.dirty = false
    Layers.forget()
    return true
end

function Reputation.onInitModData()
    Reputation.storage = nil
end

function Reputation.reset()
    local state = storage()
    if state == nil then return false end
    state.schema, state.players = Reputation.SCHEMA, {}
    Reputation.dirty = true
    return true
end

function Reputation.flush()
    if not Reputation.dirty then return true, false end
    if type(Reputation.adapters.transmit) == "function" then
        local ok, result = pcall(Reputation.adapters.transmit, Reputation.TAG)
        if not ok or result == false then return false, "reputation_transmit_failed" end
    end
    Reputation.dirty = false
    return true, true
end

if type(Events) == "table" and Events.OnInitGlobalModData ~= nil and type(Events.OnInitGlobalModData.Add) == "function" then
    Events.OnInitGlobalModData.Add(Reputation.onInitModData)
end

return Reputation
