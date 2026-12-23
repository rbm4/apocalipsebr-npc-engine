require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeSafeCall"

ProjectALife = ProjectALife or {}

if ProjectALife.HelpZombies ~= nil then return ProjectALife.HelpZombies end

local Help = {
    data = {
        reach = 25, scanRadius = 8, hurtRadius = 3, fightRadius = 4, fightCount = 3, clearRadius = 6,
        clearMs = 10000, hurtMs = 3000, scanCacheMs = 1000, helpMaxMs = 120000,
        cooldownMinutes = 3, stopShort = 5, lineClear = 2.5, cap = 256,
        chance = { friendly = 0.35, neutral = 0.15 },
        squadShare = { friendly = 0.35, neutral = 0.10 },
        warmScale = 1.3, coldScale = 0.6,
        warmBlocs = { civilian = true, family = true, rescue = true, worker = true, survivor = true },
        coldBlocs = { outlaw = true, raider = true, gang = true, club = true, crime = true, prison = true },
        stockBlocs = { alife_riverside = "civilian", alife_fire = "rescue", alife_kettle = "worker" },
    },
    lines = {
        "I got you", "Hang on, I'm coming", "Behind you", "I'll help you out",
        "Stay close, I've got your back", "Hold them off, I'm here",
        "Keep going, I'm right here", "Easy, I'm in",
    },
    gruffLines = { "Fine, I'll help", "Move, I'll take these", "Don't get used to this", "Your lucky day, I'm in" },
    adapters = {},
    fights = {}, scans = {}, hurt = {}, killed = {}, rolled = {}, cooldown = {}, helping = {},
    nextFight = 1,
    metrics = { rolls = 0, helps = 0, barks = 0, engaged = 0, walked = 0, cooled = 0, fights = 0 },
}
ProjectALife.HelpZombies = Help

function Help.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("help_player_zombies") == true
end

function Help.hash(text)
    local value = 0
    for index = 1, #text do value = (value * 31 + string.byte(text, index)) % 2147483647 end
    return (value % 10000) / 10000
end

function Help.trim(tbl)
    local count = 0
    for _ in pairs(tbl) do count = count + 1 end
    return count > Help.data.cap
end

function Help.keyOf(player)
    return tostring(player)
end

function Help.reset()
    Help.fights, Help.scans, Help.hurt, Help.killed = {}, {}, {}, {}
    Help.rolled, Help.cooldown, Help.helping = {}, {}, {}
    Help.nextFight = 1
end

function Help.nearestPlayer(shell)
    if type(Help.adapters.player) == "function" then return Help.adapters.player(shell) end
    local presence = ProjectALife.ModuleTalkPresence
    local list = presence ~= nil and type(presence.players) == "function" and presence.players() or nil
    if type(list) ~= "table" then return nil end
    local sx, sy = shell:getX(), shell:getY()
    local best, bestSquared = nil, nil
    for index = 1, #list do
        local player = list[index]
        local dx, dy = player:getX() - sx, player:getY() - sy
        local squared = dx * dx + dy * dy
        if bestSquared == nil or squared < bestSquared then best, bestSquared = player, squared end
    end
    return best, bestSquared ~= nil and math.sqrt(bestSquared) or nil
end

function Help.stanceOf(actor, player)
    if type(Help.adapters.stance) == "function" then return Help.adapters.stance(actor, player) end
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" then return "neutral" end
    local ok, stance = pcall(relations.playerStance, actor, player)
    return ok and stance or "neutral"
end

function Help.blocOf(actor)
    if type(Help.adapters.bloc) == "function" then return Help.adapters.bloc(actor) end
    local id = tostring(actor.factionId or "")
    local catalog = ProjectALife.Catalog
    if catalog ~= nil and type(catalog.faction) == "function" then
        local ok, faction = pcall(catalog.faction, actor.factionId)
        if ok and type(faction) == "table" and type(faction.relations) == "table"
                and type(faction.relations.bloc) == "string" and faction.relations.bloc ~= "" then
            return faction.relations.bloc
        end
    end
    if string.find(id, "riverside", 1, true) ~= nil then return "civilian" end
    return Help.data.stockBlocs[id]
end

function Help.chanceFor(actor, stance)
    local base = Help.data.chance[stance]
    if base == nil then return nil end
    local bloc = Help.blocOf(actor)
    if bloc ~= nil and Help.data.warmBlocs[bloc] == true then return math.min(1, base * Help.data.warmScale) end
    if bloc ~= nil and Help.data.coldBlocs[bloc] == true then return base * Help.data.coldScale end
    return base
end

function Help.squadOf(actor)
    if type(Help.adapters.squad) == "function" then return Help.adapters.squad(actor) end
    local memory = type(actor.memory) == "table" and actor.memory or nil
    return tostring(memory ~= nil and memory.groupId or actor.uid)
end

function Help.helperSquad(actor, stance)
    local share = Help.data.squadShare[stance]
    if share == nil then return false end
    return Help.hash("squad:" .. Help.squadOf(actor)) < share
end

function Help.minutes(now)
    if type(Help.adapters.minutes) == "function" then return Help.adapters.minutes(now) end
    local minutes = nil
    pcall(function() minutes = getGameTime():getWorldAgeHours() * 60 end)
    return minutes
end

function Help.noncombat(actor)
    if type(Help.adapters.noncombat) == "function" then return Help.adapters.noncombat(actor) end
    local loop = ProjectALife.DecisionLoop
    if loop == nil or type(loop.noncombat) ~= "function" then return false end
    local ok, result = pcall(loop.noncombat, actor)
    return ok and result == true
end

function Help.busy(actor)
    if type(Help.adapters.busy) == "function" then return Help.adapters.busy(actor) end
    local loop = ProjectALife.DecisionLoop
    local current = loop ~= nil and type(loop.states) == "table" and loop.states[actor.uid] or nil
    if type(current) == "table" and (current.kind == "combat" or current.kind == "retreat") then return true end
    local fear, gun = ProjectALife.ModuleFear, ProjectALife.ModuleGunFear
    if fear ~= nil and type(fear.flights) == "table" and fear.flights[actor.uid] ~= nil then return true end
    return gun ~= nil and type(gun.flights) == "table" and gun.flights[actor.uid] ~= nil
end

function Help.scan(player, now)
    local key = Help.keyOf(player)
    local cached = Help.scans[key]
    if cached ~= nil and now >= cached.atMs and now - cached.atMs < Help.data.scanCacheMs then return cached end
    local data = Help.data
    local result = { atMs = now, n3 = 0, n4 = 0, n6 = 0, nearest = nil }
    if type(Help.adapters.scan) == "function" then
        local made = Help.adapters.scan(player)
        if type(made) == "table" then
            result.n3, result.n4, result.n6 = made.n3 or 0, made.n4 or 0, made.n6 or 0
            result.nearest = made.nearest
        end
    else
        pcall(function()
            local px, py, pz = player:getX(), player:getY(), player:getZ()
            local reach = data.scanRadius * data.scanRadius
            local nearestSquared = nil
            local list = getCell():getZombieList()
            for index = 0, list:size() - 1 do
                local body = list:get(index)
                if body ~= nil and not body:isDead() and math.abs(body:getZ() - pz) < 1 then
                    local horde = ProjectALife.ModuleHordeRetreat
                    if not (horde ~= nil and type(horde.npcBody) == "function" and horde.npcBody(body)) then
                        local dx, dy = body:getX() - px, body:getY() - py
                        local squared = dx * dx + dy * dy
                        if squared <= reach then
                            if squared <= data.hurtRadius * data.hurtRadius then result.n3 = result.n3 + 1 end
                            if squared <= data.fightRadius * data.fightRadius then result.n4 = result.n4 + 1 end
                            if squared <= data.clearRadius * data.clearRadius then result.n6 = result.n6 + 1 end
                            if nearestSquared == nil or squared < nearestSquared then
                                result.nearest, nearestSquared = body, squared
                            end
                        end
                    end
                end
            end
        end)
    end
    if Help.trim(Help.scans) then Help.scans = {} end
    Help.scans[key] = result
    return result
end

function Help.fightFor(player, now)
    local data = Help.data
    local scan = Help.scan(player, now)
    local key = Help.keyOf(player)
    local fight = Help.fights[key]
    local hurtAt, killAt = Help.hurt[key], Help.killed[key]
    local triggered = scan.n4 >= data.fightCount
        or (hurtAt ~= nil and now >= hurtAt and now - hurtAt <= data.hurtMs and scan.n3 > 0)
        or (killAt ~= nil and now >= killAt and now - killAt <= data.hurtMs and scan.n6 > 0)
    if triggered then
        if fight == nil or now - fight.lastMs > data.clearMs then
            if Help.trim(Help.fights) then Help.fights = {} end
            fight = { id = Help.nextFight, startMs = now, lastMs = now }
            Help.nextFight = Help.nextFight + 1
            Help.fights[key] = fight
            Help.metrics.fights = Help.metrics.fights + 1
        else
            fight.lastMs = now
        end
    elseif fight ~= nil and scan.n6 > 0 then
        fight.lastMs = now
    end
    if fight == nil or now - fight.lastMs > data.clearMs then return nil, scan end
    return fight, scan
end

function Help.inLine(shell, target, player)
    if type(player.getX) ~= "function" or type(target.getX) ~= "function" then return false end
    local sx, sy = shell:getX(), shell:getY()
    local dx, dy = target:getX() - sx, target:getY() - sy
    local length2 = dx * dx + dy * dy
    if length2 < 0.25 then return false end
    local t = math.max(0, math.min(1, ((player:getX() - sx) * dx + (player:getY() - sy) * dy) / length2))
    local ex, ey = sx + dx * t - player:getX(), sy + dy * t - player:getY()
    return ex * ex + ey * ey < Help.data.lineClear * Help.data.lineClear
end

function Help.lineFor(actor, fightId)
    local bloc = Help.blocOf(actor)
    local pool = bloc ~= nil and Help.data.coldBlocs[bloc] == true and Help.gruffLines or Help.lines
    local at = math.floor(Help.hash(tostring(actor.uid) .. ":bark:" .. tostring(fightId)) * #pool) + 1
    return pool[math.min(at, #pool)]
end

function Help.bark(actor, shell, fightId)
    local text = Help.lineFor(actor, fightId)
    local said = false
    if type(Help.adapters.say) == "function" then
        said = Help.adapters.say(shell, text) == true
    else
        local speech = ProjectALife.Speech
        said = speech ~= nil and type(speech.say) == "function"
            and speech.say(shell, text, { earshot = Help.data.reach }) == true
    end
    if said then Help.metrics.barks = Help.metrics.barks + 1 end
    return said
end

function Help.engage(actor, shell, player, scan, context)
    local target = scan.nearest
    if target ~= nil and type(target.isDead) == "function" and target:isDead() == true then target = nil end
    if target == nil then return nil end
    if target ~= nil and not Help.inLine(shell, target, player) then
        local loop = ProjectALife.DecisionLoop
        local start = type(context.startCombat) == "function" and context.startCombat
            or (loop ~= nil and type(loop.startCombat) == "function" and loop.startCombat or nil)
        local state = start ~= nil and start(actor, shell, target, "zombie", "help_player") or nil
        if state ~= nil then
            Help.metrics.engaged = Help.metrics.engaged + 1
            return state
        end
    end
    if type(context.startMovement) ~= "function" then return nil end
    local dx, dy = player:getX() - shell:getX(), player:getY() - shell:getY()
    if dx * dx + dy * dy <= (Help.data.stopShort + 1) ^ 2 then return nil end
    local state = context.startMovement(actor, shell, { x = player:getX(), y = player:getY(), z = player:getZ() },
        "help_player_walk", { pace = "run", timeoutMs = 6000, tolerance = Help.data.stopShort })
    if state ~= nil then Help.metrics.walked = Help.metrics.walked + 1 end
    return state
end

function Help.evaluate(actor, shell, context)
    if not Help.on() or type(context) ~= "table" then return nil end
    if type(actor) ~= "table" or actor.uid == nil or shell == nil then return nil end
    local data = Help.data
    local uid = actor.uid
    local now = tonumber(context.now) or 0
    local order = type(context.orders) == "table" and context.orders[uid] or nil
    if type(order) == "table" and order.generation == actor.generation and order.source ~= "leader"
            and (order.untilMs == nil or now < order.untilMs) then return nil end
    local player, distance = Help.nearestPlayer(shell)
    if player == nil or distance == nil or distance > data.reach then
        Help.helping[uid] = nil
        return nil
    end
    local fight, scan = Help.fightFor(player, now)
    if fight == nil then
        Help.helping[uid] = nil
        return nil
    end
    if Help.busy(actor) then return nil end
    local mine = Help.helping[uid]
    if mine ~= nil and (mine.fight ~= fight.id or now - mine.sinceMs > data.helpMaxMs) then
        Help.helping[uid] = nil
        mine = nil
    end
    if mine == nil then
        if Help.rolled[uid] == fight.id then return nil end
        local stance = Help.stanceOf(actor, player)
        local chance = Help.chanceFor(actor, stance)
        if chance == nil or not Help.helperSquad(actor, stance) then return nil end
        if Help.noncombat(actor) then return nil end
        local minutes = Help.minutes(now)
        local until_ = Help.cooldown[uid]
        if until_ ~= nil and minutes ~= nil and minutes < until_ then
            Help.metrics.cooled = Help.metrics.cooled + 1
            return nil
        end
        if Help.trim(Help.rolled) then Help.rolled, Help.cooldown = {}, {} end
        Help.rolled[uid] = fight.id
        if minutes ~= nil then Help.cooldown[uid] = minutes + data.cooldownMinutes end
        Help.metrics.rolls = Help.metrics.rolls + 1
        if Help.hash(tostring(uid) .. ":" .. tostring(fight.id)) >= chance then return nil end
        if Help.trim(Help.helping) then Help.helping = {} end
        mine = { fight = fight.id, sinceMs = now }
        Help.helping[uid] = mine
        Help.metrics.helps = Help.metrics.helps + 1
        Help.bark(actor, shell, fight.id)
    end
    return Help.engage(actor, shell, player, scan, context)
end

function Help.onHurt(player)
    if player == nil or not Help.on() then return end
    Help.hurt[Help.keyOf(player)] = type(getTimestampMs) == "function" and getTimestampMs() or 0
end

function Help.onZombieDead(zombie)
    if zombie == nil or not Help.on() or type(zombie.getAttackedBy) ~= "function" then return end
    local ok, attacker = pcall(zombie.getAttackedBy, zombie)
    if not ok or attacker == nil or type(instanceof) ~= "function" or not instanceof(attacker, "IsoPlayer") then return end
    Help.killed[Help.keyOf(attacker)] = type(getTimestampMs) == "function" and getTimestampMs() or 0
end

if type(Events) == "table" then
    local safe = ProjectALife.SafeCall
    local function hook(name, label, fn)
        local event = Events[name]
        if event ~= nil and type(event.Add) == "function" then
            event.Add(safe ~= nil and type(safe.wrap) == "function" and safe.wrap(label, fn) or fn)
        end
    end
    hook("OnPlayerGetDamage", "OnPlayerGetDamage:HelpZombies.onHurt", Help.onHurt)
    hook("OnZombieDead", "OnZombieDead:HelpZombies.onZombieDead", Help.onZombieDead)
end

return Help
