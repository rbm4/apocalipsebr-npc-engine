require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Driving/ALifeCarGuard"
require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Senses/ALifeSight"
require "ProjectALife/Core/ALifeActorRegistry"

ProjectALife = ProjectALife or {}

local Investigation = {
    marks = {},
    maximumMarks = 12,
    enabled = true,
    shoutEnabled = true,
    contactEnabled = true,

    metrics = { shoutAnswers = 0 },
}
ProjectALife.Investigation = Investigation

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Investigation.configure(options)
    options = options or {}
    if options.enabled ~= nil then Investigation.enabled = options.enabled ~= false end
    if options.shout ~= nil then Investigation.shoutEnabled = options.shout ~= false end
    if options.contact ~= nil then Investigation.contactEnabled = options.contact ~= false end
    return true
end

function Investigation.reset()
    Investigation.marks = {}
    Investigation.metrics = { shoutAnswers = 0 }
end

function Investigation.number(name, default, minimum, maximum)
    return ProjectALife.FeatureGate.number(name, default, minimum, maximum)
end

function Investigation.hearingOn()
    return Investigation.enabled and ProjectALife.FeatureGate.flag("Hearing_Enabled", true)
end

function Investigation.region(x, y)
    return tostring(math.floor((tonumber(x) or 0) / 100)) .. ":" .. tostring(math.floor((tonumber(y) or 0) / 100))
end

function Investigation.regionKey(x, y)
    local lab = ProjectALife.Experiments
    if lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf14_sound_hooks") == true then
        return math.floor((tonumber(x) or 0) / 100) * 65536 + math.floor((tonumber(y) or 0) / 100)
    end
    return Investigation.region(x, y)
end

function Investigation.alert(actor, level, now)
    if not Investigation.hearingOn() or actor == nil then return end
    actor.memory = actor.memory or {}
    local old = actor.memory.hearingAlert
    if old ~= nil and old.untilMs > now and old.level == "red" then level = "red" end
    local value = { level = level, untilMs = now + Investigation.number("Hearing_AlertSeconds", 20, 1, 60) * 1000 }
    actor.memory.hearingAlert = value
    local registry = ProjectALife.ActorRegistry
    local current = registry ~= nil and type(registry.peek) == "function" and registry.peek(actor.uid) or nil
    if current ~= nil and current.generation == actor.generation and type(registry.updateTransient) == "function" then
        registry.updateTransient(current.uid, current.revision, function(record)
            record.memory = record.memory or {}
            record.memory.hearingAlert = value
        end, true)
    end
end

function Investigation.audible(shell, mark)
    local radius = math.sqrt(mark.radiusSquared or 0)
    if mark.kind == "contact" then return radius end
    local floors = 0
    if type(shell.getZ) == "function" then floors = math.abs(shell:getZ() - mark.z) end
    radius = radius * (Investigation.number("Hearing_FloorPercent", 50, 0, 100) / 100) ^ floors
    local sight = ProjectALife.Sight
    if mark.occluded ~= nil then
        if mark.occluded then radius = radius * Investigation.number("Hearing_WallPercent", 50, 0, 100) / 100 end
    elseif sight ~= nil and type(sight.between) == "function" then
        local answer = sight.between(shell:getX(), shell:getY(), type(shell.getZ) == "function" and shell:getZ() or mark.z, mark.x, mark.y, mark.z)
        if sight.hides(answer) then
            radius = radius * Investigation.number("Hearing_WallPercent", 50, 0, 100) / 100
        end
    end
    local fixed = ProjectALife.CombatFix
    if fixed ~= nil then radius = fixed.scaled(radius) end
    return radius
end

function Investigation.onWorldSound(x, y, z, radius, volume, source)
    if (tonumber(volume) or 0) <= 0 or (tonumber(radius) or 0) < 4 then return false end
    if tonumber(x) == nil or tonumber(y) == nil or tonumber(z) == nil then return false end
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
    if not Investigation.hearingOn() then return false end
    if type(source) == "userdata" and not (type(instanceof) == "function" and instanceof(source, "IsoGameCharacter")) then source = nil end
    if type(source) ~= "table" and type(source) ~= "userdata" then source = nil end
    local quiet = ProjectALife.CorpseAnimal
    if source ~= nil and quiet ~= nil and quiet.deadSource(source) then return false end
    local group
    if source ~= nil and type(source.isOutside) == "function" and source:isOutside() == false then radius = radius * 0.5 end
    if source ~= nil and type(source.getModData) == "function" then group = source:getModData().ProjectALifeGroupId end
    if source == nil then
        local now = nowMs()
        for _, mark in ipairs(Investigation.marks) do
            if mark.kind == "noise" and mark.group ~= nil and mark.x == x and mark.y == y and mark.z == z
                    and now >= mark.atMs and now - mark.atMs < 500 then return false end
        end
    end
    return Investigation.note(x, y, z, radius, 20000, group, "noise", nil, source)
end

function Investigation.noteShot(shell, x, y, z, radius, volume)
    if not Investigation.hearingOn() or (tonumber(volume) or 0) <= 0 or (tonumber(radius) or 0) < 4 then return false end
    if shell == nil or tonumber(x) == nil or tonumber(y) == nil or tonumber(z) == nil then return false end
    local data = shell:getModData()
    local registry = ProjectALife.ActorRegistry
    local read = registry and (registry.peek or registry.read)
    local actor = data and read and read(data.ProjectALifeUID)
    local memory = type(actor) == "table" and actor.memory or nil
    if type(memory) ~= "table" or memory.groupId == nil then return false end
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
    return Investigation.note(x, y, z, radius, 20000, memory.groupId, "noise", nil, shell)
end

function Investigation.peripheral(actor, shell, player, distance, now)
    if not Investigation.hearingOn() or shell == nil or player == nil then return false end
    if type(shell.getZ) == "function" and type(player.getZ) == "function" and math.abs(shell:getZ() - player:getZ()) > 0.5 then return false end
    local noisy = (type(player.isRunning) == "function" and player:isRunning())
        or (type(player.isSprinting) == "function" and player:isSprinting())
    local data = type(player.getModData) == "function" and player:getModData() or nil
    local shot = data and tonumber(data.ProjectALifeLastShotAtMs) or nil
    if shot ~= nil and now >= shot and now - shot <= 1500 then noisy = true end
    if not noisy then
        for index = #Investigation.marks, 1, -1 do
            local mark = Investigation.marks[index]
            if mark.source == player and now - mark.atMs <= 1500 and now < mark.untilMs and distance * distance <= mark.radiusSquared then noisy = true break end
        end
    end
    if not noisy then return false end
    return distance <= Investigation.number("Hearing_PeripheralTiles", 8, 0, 12)
end

Investigation.passiveIntents = { patrol = true, travel = true, roam = true }
function Investigation.canInterrupt(state)
    return Investigation.hearingOn() and state.kind == "movement" and Investigation.passiveIntents[tostring(state.intent)] == true
end

function Investigation.note(x, y, z, radius, holdMs, sourceGroup, kind, target, source, ageMs, occluded)
    local first = ProjectALife.FirstDays
    if first ~= nil and type(first.noteMark) == "function" then pcall(first.noteMark, x, y, z, radius, kind, source) end
    if not Investigation.enabled then return false end
    kind = kind or "noise"
    if kind ~= "contact" and not Investigation.hearingOn() then return false end
    if kind == "shout" and not Investigation.shoutEnabled then return false end
    if kind == "contact" and not Investigation.contactEnabled then return false end

    local marks = Investigation.marks
    local now, region = nowMs(), Investigation.regionKey(x, y)
    local count = 0
    local inherited
    for index = #marks, 1, -1 do
        local old = marks[index]
        if now >= old.untilMs then table.remove(marks, index)
        elseif kind ~= "contact" and kind ~= "shout" and old.kind ~= "contact" and old.kind ~= "shout"
                and old.x == x and old.y == y and old.z == z then
            inherited = inherited or old
            table.remove(marks, index)
        else
            if old.region == region then count = count + 1 end
        end
    end
    if count >= Investigation.maximumMarks then
        for index = 1, #marks do
            if marks[index].region == region then table.remove(marks, index) break end
        end
    end
    if #marks >= 768 then return false end
    if inherited ~= nil and kind ~= "contact" then
        if sourceGroup == nil then sourceGroup = inherited.group end
        if source == nil then source = inherited.source end
    end
    local observedAt = now - math.max(0, tonumber(ageMs) or 0)
    local firstAtMs = observedAt
    if inherited ~= nil and kind ~= "contact" and tonumber(inherited.firstAtMs) ~= nil then firstAtMs = inherited.firstAtMs end
    Investigation.sequence = (Investigation.sequence or 0) + 1
    marks[#marks + 1] = { region = region,
        seq = Investigation.sequence,
        kind = kind,
        atMs = observedAt,
        firstAtMs = firstAtMs,
        occluded = occluded,
        x = tonumber(x) or 0, y = tonumber(y) or 0, z = tonumber(z) or 0,
        radiusSquared = (math.max(0, tonumber(radius) or 12) * (kind == "contact" and 1 or Investigation.number("Hearing_RadiusPercent", 100, 25, 200) / 100)) ^ 2,
        untilMs = observedAt + (tonumber(holdMs) or 20000),
        group = sourceGroup,

        consumed = inherited ~= nil and kind ~= "contact" and inherited.consumed or {},
        consumedGroups = inherited ~= nil and kind ~= "contact" and inherited.consumedGroups or {},

        target = kind == "contact" and target or nil,

        source = kind ~= "contact" and source or nil,
    }
    return true
end

function Investigation.reportContact(actor, target, x, y, z, radius)
    local group = actor and actor.memory and actor.memory.groupId or nil
    if type(group) ~= "string" then return false end

    return Investigation.note(x, y, z, radius or 20, 25000, group, "contact",
        target)
end

local function markTargetDead(mark)
    local target = mark.target
    local kind = type(target)
    return (kind == "table" or kind == "userdata") and target.isDead ~= nil
        and target:isDead() == true
end

local function addressedTo(mark, actor, ownGroup)
    if mark.consumed ~= nil and mark.consumed[actor.uid] then return false end
    if ownGroup ~= nil and mark.consumedGroups ~= nil and mark.consumedGroups[ownGroup] then return false end
    if mark.kind == "shout" then return true end
    if mark.kind == "contact" then
        if ownGroup == nil or mark.group ~= ownGroup then return false end

        return mark.consumed[actor.uid] ~= true
    end

    return mark.group == nil or mark.group ~= ownGroup
end

function Investigation.glassLoopOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("glassloop_fix") == true
end

function Investigation.ignoresTarget(actor, target, now)
    local perception = ProjectALife.Perception
    if target == nil or perception == nil or type(perception.ignored) ~= "table" then return false end
    local set = perception.ignored[actor.uid]
    if type(set) ~= "table" then return false end
    local untilMs = tonumber(set[target])
    if untilMs == nil or now >= untilMs then return false end
    local picks = type(perception.pickOnly) == "table" and perception.pickOnly[actor.uid] or nil
    if type(picks) == "table" and picks[target] == true and type(perception.labOn) == "function"
            and perception.labOn("shootmore") then return false end
    return true
end

function Investigation.dropContacts(uid, target, untilMs)
    if type(uid) ~= "string" or target == nil or tonumber(untilMs) == nil then return false end
    if type(Investigation.dropped) ~= "table" then Investigation.dropped = {} end
    Investigation.dropped[uid] = { target = target, untilMs = tonumber(untilMs) }
    return true
end

function Investigation.contactDropped(actor, target, now)
    local dropped = Investigation.dropped
    local entry = type(dropped) == "table" and dropped[actor.uid] or nil
    if entry == nil or target == nil then return false end
    if now >= entry.untilMs then
        dropped[actor.uid] = nil
        return false
    end
    return entry.target == target
end

function Investigation.leadSkipped(actor, mark, now)
    if type(actor) ~= "table" or type(actor.uid) ~= "string" then return false end
    local metrics = Investigation.metrics
    if mark.kind == "contact" and Investigation.ignoresTarget(actor, mark.target, now) then
        metrics.ignoredLeads = (metrics.ignoredLeads or 0) + 1
        return true
    end
    if mark.kind == "contact" and Investigation.contactDropped(actor, mark.target, now) then
        metrics.droppedLeads = (metrics.droppedLeads or 0) + 1
        return true
    end
    local movement = ProjectALife.Movement
    if movement ~= nil and type(movement.goalRefused) == "function" and movement.goalRefused(actor.uid, mark, now) == true then
        metrics.refusedLeads = (metrics.refusedLeads or 0) + 1
        return true
    end
    return false
end

function Investigation.seated(shell)
    local guard = ProjectALife.CarGuard
    if guard == nil or not guard.stuckOn() then return false end
    return guard.read(shell, "getVehicle") ~= nil
end

function Investigation.destinationFor(actor, shell, now)
    if not Investigation.enabled then return nil end
    local marks = Investigation.marks
    if #marks == 0 then return nil end
    now = tonumber(now) or nowMs()
    if shell == nil or shell.getX == nil or shell.getY == nil then return nil end
    if Investigation.seated(shell) then return nil end
    local x, y = shell:getX(), shell:getY()
    local ownGroup = actor and actor.memory and actor.memory.groupId or nil
    local presence = ProjectALife.ModuleTalkPresence
    local refuses = presence ~= nil and type(presence.refusesLead) == "function" and presence.refusesLead or nil
    local best, bestFlat
    local first = ProjectALife.FirstDays
    local frightened = first ~= nil and type(first.refusesLead) == "function" and first.refusesLead or nil
    local quiet = ProjectALife.CorpseAnimal
    local coreLab = ProjectALife.Experiments
    local cheapFirst = coreLab ~= nil and coreLab.enabled("core_investigation_cheap_first") == true
    local glass = Investigation.glassLoopOn()
    local spread = ProjectALife.SquadSpread
    if spread ~= nil and not spread.on() then spread = nil end
    for index = #marks, 1, -1 do
        local mark = marks[index]
        if now >= mark.untilMs then
            table.remove(marks, index)
        elseif mark.kind == "contact" and mark.target ~= nil
                and markTargetDead(mark) then

            table.remove(marks, index)
        elseif quiet ~= nil and quiet.ambient(mark, now) then
            mark.ambient = true
        elseif (mark.kind == "contact" or Investigation.hearingOn()) and addressedTo(mark, actor, ownGroup) then
            local dx, dy = mark.x - x, mark.y - y
            local flat = dx * dx + dy * dy

            if flat <= mark.radiusSquared and (cheapFirst or flat <= Investigation.audible(shell, mark) ^ 2)
                    and flat >= 9
                    and (bestFlat == nil or flat < bestFlat)
                    and (not cheapFirst or flat <= Investigation.audible(shell, mark) ^ 2)
                    and not (glass and Investigation.leadSkipped(actor, mark, now))
                    and (refuses == nil or not refuses(actor, shell, mark, now)) then
                if (frightened == nil or not frightened(actor, shell, mark, now))
                        and (spread == nil or not spread.soundCapped(mark, ownGroup, marks, now, actor)) then
                    best, bestFlat = mark, flat
                end
            end
        end
    end
    if best == nil then return nil end
    local lead = { x = best.x, y = best.y, z = best.z, kind = best.kind, mark = best }
    local policy = ProjectALife.DoorPolicy
    if best.kind ~= "contact" and policy ~= nil and type(policy.clueLead) == "function" then
        local step = policy.clueLead(actor, shell, lead)
        if step == false then
            best.consumed[actor.uid] = true
            return nil
        elseif type(step) == "table" then
            lead.x, lead.y, lead.z = step.x, step.y, step.z
        end
    end
    Investigation.alert(actor, best.kind == "contact" and "red" or "yellow", now)
    return lead
end

function Investigation.leanOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf16_aifence_growth") == true
end

function Investigation.facingLean(x, y, now)
    local marks = Investigation.marks
    local count = #marks
    if count == 0 then return nil end
    local best, bestAt, hearing
    local quiet = ProjectALife.CorpseAnimal
    local kept = 0
    for index = 1, count do
        local mark = marks[index]
        if now < mark.untilMs then
            kept = kept + 1
            if kept < index then marks[kept] = mark end
            local heard = mark.kind == "contact"
            if not heard then
                if hearing == nil then hearing = Investigation.hearingOn() == true end
                heard = hearing
            end
            if heard and not (quiet ~= nil and quiet.ambient(mark, now)) then
                local dx, dy = mark.x - x, mark.y - y
                if dx * dx + dy * dy <= mark.radiusSquared and (bestAt == nil or mark.untilMs > bestAt) then
                    best, bestAt = mark, mark.untilMs
                end
            end
        end
    end
    for index = kept + 1, count do marks[index] = nil end
    if kept < count then
        Investigation.metrics.marksDropped = (Investigation.metrics.marksDropped or 0) + count - kept
    end
    return best
end

function Investigation.facingFor(x, y, now)
    if not Investigation.enabled then return nil end
    if Investigation.leanOn() then return Investigation.facingLean(x, y, now) end
    local marks = Investigation.marks
    local best, bestAt
    local quiet = ProjectALife.CorpseAnimal
    for index = 1, #marks do
        local mark = marks[index]
        if now < mark.untilMs and (mark.kind == "contact" or Investigation.hearingOn())
                and not (quiet ~= nil and quiet.ambient(mark, now)) then
            local dx, dy = mark.x - x, mark.y - y
            if dx * dx + dy * dy <= mark.radiusSquared
                    and (bestAt == nil or mark.untilMs > bestAt) then
                best, bestAt = mark, mark.untilMs
            end
        end
    end
    return best
end

function Investigation.consume(actor, destination)
    if type(destination) ~= "table" then return false end
    local mark = destination.mark
    if type(mark) ~= "table" or mark.consumed == nil then return false end
    mark.consumed[actor.uid] = true
    local group = type(actor.memory) == "table" and actor.memory.groupId or nil
    if group ~= nil and mark.kind == "noise" and mark.consumedGroups ~= nil then
        mark.consumedGroups[group] = true
        local spread = ProjectALife.SquadSpread
        if spread ~= nil and type(spread.answered) == "function" then spread.answered(actor, group) end
    end
    return true
end

local function onWeaponSwing(character, weapon)
    pcall(function()
        if not instanceof(character, "IsoPlayer") then return end
        local radius = 10
        pcall(function()
            if weapon ~= nil and weapon:isAimedFirearm() then
                radius = tonumber(weapon:getSoundRadius()) or 60
            end
        end)
        if not Investigation.hearingOn() then return end
        if type(character.getModData) == "function" and weapon ~= nil and type(weapon.isAimedFirearm) == "function" and weapon:isAimedFirearm() then
            character:getModData().ProjectALifeLastShotAtMs = nowMs()
        end
        Investigation.onWorldSound(character:getX(), character:getY(), character:getZ(), radius, 20, character)
    end)
end

if type(Events) == "table" and Events.OnWeaponSwing ~= nil
        and type(Events.OnWeaponSwing.Add) == "function" then
    Events.OnWeaponSwing.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnWeaponSwing:onWeaponSwing", onWeaponSwing) or onWeaponSwing)
end

Investigation.shoutReactRadius = 30

Investigation.shoutHeardCap = 1
function Investigation.shoutReactions(x, y, z, player)
    if type(isClient) == "function" and isClient() then return 0 end
    local Watchdog, Registry, Relations = ProjectALife.Watchdog, ProjectALife.ActorRegistry, ProjectALife.Relations
    if Watchdog == nil or Registry == nil or Relations == nil or player == nil then return 0 end

    local robbery = ProjectALife.ModuleRobbery
    if robbery ~= nil and type(robbery.onShout) == "function" then
        local ok, handled = pcall(robbery.onShout, player)
        if ok and handled == true then return 0 end
    end
    local radiusSquared = Investigation.shoutReactRadius ^ 2
    local spoken, count = {}, 0
    local heard = 0
    local talk, speech = ProjectALife.Talk, ProjectALife.Speech
    for uid, binding in pairs(Watchdog.bindings) do
        local shell = binding and binding.shell or nil
        local record = shell ~= nil and Registry.read(uid) or nil
        if record ~= nil and record.lifecycle == "active" then
            local ok, d2 = pcall(function()
                local dx, dy = shell:getX() - x, shell:getY() - y
                return dx * dx + dy * dy
            end)
            if ok and d2 <= radiusSquared then
                local memory = type(record.memory) == "table" and record.memory or {}

                local group = memory.groupId
                    or (memory.outpostId ~= nil and ("outpost:" .. tostring(memory.outpostId)))
                    or ("solo:" .. uid)
                if not spoken[group] then
                    spoken[group] = true
                    local stance = type(Relations.playerStance) == "function"
                        and Relations.playerStance(record, player) or "neutral"
                    local handled = false
                    if stance == "careful" or stance == "neutral" then
                        local careful = ProjectALife.ModuleCareful
                        if careful ~= nil and type(careful.noteShout) == "function" then
                            local ok, result = pcall(careful.noteShout, record, shell, player)
                            handled = ok and result == true
                        end
                    end
                    local voice = ProjectALife.Voice
                    if not handled and voice ~= nil and type(voice.play) == "function" then
                        pcall(voice.play, shell, "SHOUT_" .. string.upper(tostring(stance)), { force = true })
                    end
                    count = count + 1
                    Investigation.metrics.shoutAnswers =
                        (tonumber(Investigation.metrics.shoutAnswers) or 0) + 1
                elseif talk ~= nil and speech ~= nil and heard < Investigation.shoutHeardCap
                        and not talk.inCombat(record) then
                    heard = heard + 1
                    local stance = type(Relations.playerStance) == "function"
                        and Relations.playerStance(record, player) or "neutral"
                    if stance == "allied" then stance = "friendly" end
                    pcall(talk.later, 200 + heard * 160 + (ZombRand and ZombRand(500) or 0), function()
                        local context = speech.contextFor(record, player)
                        context.stance = stance
                        talk.bark(record, shell, player, "SHOUT_HEARD_" .. string.upper(tostring(stance)), context)
                    end)
                end
                if speech ~= nil and not Investigation.seated(shell) then pcall(speech.face, shell, { x = x, y = y }) end
            end
        end
    end
    return count
end

function Investigation.noteShout(x, y, z, player)
    if not Investigation.hearingOn() then return false end
    local noted = Investigation.note(x, y, z, 45, 25000, nil, "shout", nil, player)
    if player ~= nil then pcall(Investigation.shoutReactions, x, y, z, player) end
    return noted
end

Investigation.shoutIntervalMs = 1500
Investigation.lastShoutAtMs = {}

function Investigation.handleClientCommand(module, command, player)
    if module ~= "ProjectALife" or command ~= "shout" or player == nil then
        return false
    end
    local key = "0"
    pcall(function()
        key = tostring(player:getUsername() or player:getOnlineID() or "0")
    end)
    local now = nowMs()
    if now - (Investigation.lastShoutAtMs[key] or -math.huge)
            < Investigation.shoutIntervalMs then
        return false
    end
    Investigation.lastShoutAtMs[key] = now
    local handled = false
    pcall(function()
        handled = Investigation.noteShout(player:getX(), player:getY(), player:getZ(), player)
    end)
    return handled
end

if type(Events) == "table" and Events.OnClientCommand ~= nil
        and type(Events.OnClientCommand.Add) == "function" then
    Events.OnClientCommand.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnClientCommand:Investigation.handleClientCommand", Investigation.handleClientCommand) or Investigation.handleClientCommand)
end

if type(Events) == "table" and Events.OnWorldSound ~= nil and type(Events.OnWorldSound.Add) == "function" then
    Events.OnWorldSound.Add(Investigation.onWorldSound)
end

return Investigation
