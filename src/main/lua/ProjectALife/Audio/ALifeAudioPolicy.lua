require "ProjectALife/Audio/ALifeInteractionCues"
require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Audio/ALifeMetaSoundPolicy"
require "ProjectALife/Audio/ALifeSoundVolume"

ProjectALife = ProjectALife or {}

local Policy = { npcAudioEnabled = false, presence = {} }
ProjectALife.AudioPolicy = Policy

-- Whether the game has a sound of this name. Asking the engine to play an unknown name makes it
-- create an empty sound and log a warning, so a registered recording whose audio did not arrive is
-- treated as text instead. A dedicated server has no sound bank to ask; it trusts the registration.
function Policy.soundPresent(sound)
    local cached = Policy.presence[sound]
    if cached ~= nil then return cached end
    local present = true
    local dedicated = type(isServer) == "function" and isServer() == true
    if not dedicated and GameSounds ~= nil and type(GameSounds.isKnownSound) == "function" then
        local ok, known = pcall(GameSounds.isKnownSound, sound)
        if ok then present = known == true end
    end
    Policy.presence[sound] = present
    return present
end

-- A recording a voice add-on registered with VoiceCatalog.recordedSounds, with its audio installed.
function Policy.recorded(sound)
    if type(sound) ~= "string" or sound == "" then return false end
    local catalog = ProjectALife.VoiceCatalog
    if catalog == nil or type(catalog.recordedSounds) ~= "table" or catalog.recordedSounds[sound] ~= true then return false end
    return Policy.soundPresent(sound)
end

-- NPC speech audio. The older voice lines name sounds that are not shipped, so speech audio as a
-- whole stays off; only a named recording that an add-on registered is allowed through.
function Policy.allowsNPC(sound)
    if Policy.npcAudioEnabled == true then return true end
    return Policy.recorded(sound)
end

function Policy.allowsAnnouncer(name)
    return name == "PALAnnouncerCheckpoint"
end

function Policy.allowsDeathVoice(id)
    local experiments = ProjectALife.Experiments
    if experiments == nil or type(experiments.enabled) ~= "function"
            or experiments.enabled("deathsfx_quarantine_bypass") ~= true then return false end
    local data = ProjectALife.DeathVoiceData
    return type(id) == "string" and data ~= nil and type(data.seconds) == "table" and data.seconds[id] ~= nil
end

function Policy.caption(text)
    if type(text) ~= "string" or text == "" then return nil end

    if string.match(text, "^%s*%[[^%]]+%]%s*$") then return nil end
    return text
end

function Policy.stillPlaying(emitter, name)
    if emitter == nil or type(name) ~= "string" or name == "" then return false end
    local playing = false
    pcall(function() playing = emitter:isPlaying(name) == true end)
    return playing
end

function Policy.stopOwned(emitter, handle, name, localOnly)
    if emitter == nil or handle == nil then return false end
    if not Policy.stillPlaying(emitter, name) then return false end
    local stopped = false
    pcall(function()
        if localOnly == true then emitter:stopSoundLocal(handle)
        else emitter:stopSound(handle) end
        stopped = true
    end)
    return stopped
end

function Policy.stopLeftover(emitter, handle, localOnly)
    if emitter == nil or handle == nil then return false end
    local stopped = false
    pcall(function()
        if localOnly == true then emitter:stopSoundLocal(handle)
        else emitter:stopSound(handle) end
        stopped = true
    end)
    return stopped
end

function Policy.playFrom(source, sound, category)
    if source == nil or type(sound) ~= "string" or sound == "" then return false end
    local volume = ProjectALife.SoundVolume
    local dedicated = type(isServer) == "function" and isServer() == true
    if not dedicated and type(source.playSound) ~= "function" then return false end
    return volume.playSource(volume.categoryOf(sound, category, "combat"), source, sound) ~= nil
end

Policy.heliCues = {
    Helicopter = true, PALHelicopterLoop = true,
    PALWorldHeliPass1 = true, PALWorldHeliPass2 = true, PALWorldHeliPass3 = true, PALWorldHeliPass4 = true,
}

function Policy.heliQuiet(name)
    if Policy.heliCues[name] ~= true then return false end
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("helifix4_quiet") == true
end

Policy.sirenFarTiles = 120

function Policy.sirenQuiet(name)
    local lower = string.lower(name)
    if string.find(lower, "siren", 1, true) == nil or string.find(lower, "airraid", 1, true) ~= nil then return false end
    local lab = ProjectALife.Experiments
    if lab == nil or lab.enabled("siren_town_gate") ~= true then return false end
    local regions = ProjectALife.TownRegions
    if regions == nil or type(regions.distanceToTown) ~= "function" or type(getPlayer) ~= "function" then return false end
    local okPlayer, player = pcall(getPlayer)
    if not okPlayer or player == nil then return false end
    local ok, distance = pcall(function() return regions.distanceToTown({ x = player:getX(), y = player:getY() }) end)
    return ok and distance ~= nil and distance > Policy.sirenFarTiles
end

function Policy.playLocal(emitter, name, volume, category, noTrack)
    if emitter == nil or type(name) ~= "string" or name == "" then return nil, nil end
    if Policy.heliQuiet(name) or Policy.sirenQuiet(name) then return nil, nil end
    local meta = ProjectALife.MetaSoundPolicy
    if meta ~= nil then
        local allowed, scaled = meta.gate(name, volume)
        if not allowed then return nil, nil end
        volume = scaled
    end
    local sliders = ProjectALife.SoundVolume
    category = sliders.categoryOf(name, category)
    if sliders.deny(category) then return nil, nil end
    local base = sliders.baseFor(name, category, volume)
    volume = sliders.scale(category, base)
    local streamer = ProjectALife.StreamerMode
    if streamer ~= nil then name = streamer.resolve(name) if name == nil then return nil, nil end end
    local handle
    pcall(function()
        handle = emitter:playSoundImpl(name, false, nil)
        if handle ~= nil and handle ~= 0 and volume ~= nil then emitter:setVolume(handle, volume) end
    end)
    if handle == nil or handle == 0 then return nil, nil end
    if noTrack ~= true then sliders.track(category, emitter, handle, base) end
    return handle, name
end

function Policy.playCharacterFootstep(source, volume, movement)
    if type(isServer) == "function" and isServer() == true then return nil end
    local fence = ProjectALife.AIFence
    if fence == nil or fence.owned[source] ~= true then return nil end
    if type(instanceof) == "function" and instanceof(source, "IsoPlayer") then return nil end
    if source == nil or type(source.getEmitter) ~= "function" or type(source.getCurrentSquare) ~= "function"
            or type(source.addFootstepParametersIfNeeded) ~= "function" or source:getCurrentSquare() == nil then return nil end
    volume, movement = tonumber(volume), tonumber(movement)
    if volume == nil or volume <= 0 or movement == nil or movement < 0 or movement > 5 then return nil end
    local emitter = source:getEmitter()
    if emitter == nil or type(emitter.playSoundImpl) ~= "function" or type(emitter.setVolume) ~= "function"
            or type(emitter.setParameterValueByName) ~= "function" or type(emitter.isPlaying) ~= "function"
            or type(emitter.stopSoundByName) ~= "function" then return nil end
    local prepared = pcall(source.addFootstepParametersIfNeeded, source)
    if not prepared then return nil end
    local ok, handle = pcall(emitter.playSoundImpl, emitter, "HumanFootstepsCombined", nil)
    if not ok or handle == nil or handle == 0 then return nil end
    local parameterOk = pcall(emitter.setParameterValueByName, emitter, handle, "CharacterMovementSpeed", movement)
    volume = ProjectALife.SoundVolume.scale("npc", volume)
    local volumeOk = pcall(emitter.setVolume, emitter, handle, math.max(0, math.min(2, volume)))
    if not parameterOk or not volumeOk then return nil end
    return handle, emitter
end

function Policy.playBounded(x, y, z, name, maxMs, category)
    if type(name) ~= "string" or name == "" or type(getTimestampMs) ~= "function" then return nil, nil end
    x, y, z, maxMs = tonumber(x), tonumber(y), tonumber(z) or 0, tonumber(maxMs)
    if x == nil or y == nil or x ~= x or y ~= y or maxMs == nil or maxMs <= 0 then return nil, nil end
    local emitter
    pcall(function() emitter = getWorld():getFreeEmitter(x, y, z) end)
    local handle = Policy.playLocal(emitter, name, nil, category)
    if handle == nil then return nil, nil end
    local now = getTimestampMs()
    if not Policy.watchLoop(emitter, handle, name, now + maxMs, now) then
        Policy.stopNamed(emitter, handle, name)
        return nil, nil
    end
    return handle, emitter
end

Policy.nearRadius = 25
Policy.nearGapMs = 900
Policy.nearMinFactor = 0.1
Policy.nearGate = {}
Policy.nearGateCount = 0
Policy.nearGateMax = 96

function Policy.biteLoudness()
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    local value = type(vars) == "table" and tonumber(vars.Audio_BiteLoudness) or nil
    if value == nil then value = 40 end
    return math.max(0, math.min(100, value)) / 100
end

function Policy.nearestListener(x, y, z)
    local best
    local function take(player)
        if player == nil then return end
        local alive = true
        pcall(function() alive = player:isAlive() == true end)
        if not alive then return end
        local dx = player:getX() - x
        local dy = player:getY() - y
        local dz = (player:getZ() - z) * 3.0
        local d = math.sqrt(dx * dx + dy * dy + dz * dz)
        if best == nil or d < best then best = d end
    end
    local dedicated = type(isServer) == "function" and isServer() == true
    if dedicated and type(getOnlinePlayers) == "function" then
        pcall(function()
            local list = getOnlinePlayers()
            for index = 0, list:size() - 1 do take(list:get(index)) end
        end)
    elseif type(getSpecificPlayer) == "function" then
        pcall(function()
            local count = type(getNumActivePlayers) == "function" and getNumActivePlayers() or 1
            for index = 0, math.max(1, tonumber(count) or 1) - 1 do take(getSpecificPlayer(index)) end
        end)
    end
    return best
end

function Policy.nearGateOpen(key, now, gapMs)
    local gate = Policy.nearGate
    if gate[key] ~= nil and now < gate[key] then return false end
    if gate[key] == nil then
        if Policy.nearGateCount >= Policy.nearGateMax then
            Policy.nearGate = {}
            Policy.nearGateCount = 0
            gate = Policy.nearGate
        end
        Policy.nearGateCount = Policy.nearGateCount + 1
    end
    gate[key] = now + gapMs
    return true
end

function Policy.nearSound(source, name, opts)
    if source == nil or type(name) ~= "string" or name == "" then return nil end
    opts = opts or {}
    local loud = tonumber(opts.loudness) or Policy.biteLoudness()
    if loud <= 0 then return nil end
    local radius = tonumber(opts.radius) or Policy.nearRadius
    local x, y, z = 0, 0, 0
    local located = pcall(function() x, y, z = source:getX(), source:getY(), source:getZ() end)
    if not located then return nil end
    local distance = Policy.nearestListener(x, y, z)
    if distance == nil or distance > radius then return nil end
    local now = type(getTimestampMs) == "function" and getTimestampMs() or 0
    local key = opts.key or source
    if not Policy.nearGateOpen(key, now, tonumber(opts.gapMs) or Policy.nearGapMs) then return nil end
    local ratio = distance / radius
    local volume = loud * math.max(Policy.nearMinFactor, 1 - ratio * ratio)
    local dedicated = type(isServer) == "function" and isServer() == true
    if dedicated and type(sendPlaySound) == "function" then
        pcall(sendPlaySound, name, false, source)
        return nil
    end
    local emitter, handle
    pcall(function()
        if type(source.getEmitter) == "function" then
            emitter = source:getEmitter()
        elseif type(getWorld) == "function" then
            emitter = getWorld():getFreeEmitter(x, y, z)
        end
        if emitter ~= nil then
            handle = ProjectALife.SoundVolume.playEmitter(opts.category or "combat", emitter, name, volume)
        end
    end)
    if handle == nil or handle == 0 then return nil end
    local maxMs = tonumber(opts.maxMs)
    if maxMs ~= nil then Policy.watchLoop(emitter, handle, name, now + maxMs, now) end
    return handle, emitter
end

function Policy.playZombieAggro(source)
    if source == nil or type(source.getVoiceSoundName) ~= "function"
            or (type(isServer) == "function" and isServer() == true) then return nil end
    local name = source:getVoiceSoundName()
    if type(name) ~= "string" or not (string.match(name, "^MaleZombieVoice[ABC]$")
            or string.match(name, "^FemaleZombieVoice[ABC]$")
            or string.match(name, "^MaleZombieSprinterVoice[AB]$")
            or string.match(name, "^FemaleZombieSprinterVoice[AB]$")) then return nil end
    local x, y, z = source:getX(), source:getY(), source:getZ()
    local distance = Policy.nearestListener(x, y, z)
    if distance == nil or distance > Policy.nearRadius then return nil end
    local handle, emitter = Policy.playBounded(x, y, z, name, 1400, "npc")
    if handle == nil then return nil end
    if type(emitter.setParameterValueByName) ~= "function"
            or not pcall(emitter.setParameterValueByName, emitter, handle, "ZombieState", 3) then
        Policy.stopNamed(emitter, handle, name, true)
        Policy.forgetLoop(emitter, name)
        return nil
    end
    return handle, emitter, name
end

function Policy.stopNamed(emitter, handle, name, localOnly)
    if emitter == nil or type(name) ~= "string" or name == "" then return true end
    Policy.stopOwned(emitter, handle, name, localOnly)
    if not Policy.stillPlaying(emitter, name) then return true end
    pcall(function() emitter:stopSoundByName(name) end)
    return not Policy.stillPlaying(emitter, name)
end

Policy.loops = {}
Policy.loopCeilingMs = 240000
Policy.loopRetryMs = 1000
Policy.loopsMax = 64

function Policy.watchLoop(emitter, handle, name, deadlineMs, now)
    if emitter == nil or type(name) ~= "string" or name == "" then return false end
    now = tonumber(now) or 0
    local ceiling = now + Policy.loopCeilingMs
    deadlineMs = tonumber(deadlineMs) or ceiling
    if deadlineMs > ceiling then deadlineMs = ceiling end
    while #Policy.loops >= Policy.loopsMax do
        local oldest = Policy.loops[1]
        pcall(function() Policy.stopNamed(oldest.emitter, oldest.handle, oldest.name) end)
        table.remove(Policy.loops, 1)
    end
    Policy.loops[#Policy.loops + 1] = { emitter = emitter, handle = handle,
        name = name, deadlineMs = deadlineMs, ceilingMs = ceiling }
    return true
end

function Policy.forgetLoop(emitter, name)
    for index = #Policy.loops, 1, -1 do
        local entry = Policy.loops[index]
        if entry.emitter == emitter and entry.name == name then table.remove(Policy.loops, index) end
    end
end

function Policy.sweepLoops(now)
    now = tonumber(now)
    if now == nil then return 0 end
    local swept, index = 0, 1
    while index <= #Policy.loops do
        local entry = Policy.loops[index]
        if now >= entry.deadlineMs then
            local cleared = false
            pcall(function()
                cleared = Policy.stopNamed(entry.emitter, entry.handle, entry.name) == true
            end)
            if cleared or now >= entry.ceilingMs then
                table.remove(Policy.loops, index)
                swept = swept + 1
            else

                entry.deadlineMs = now + Policy.loopRetryMs
                index = index + 1
            end
        else
            index = index + 1
        end
    end
    return swept
end

function Policy.stopAllLoops()
    local stopped = 0
    for index = #Policy.loops, 1, -1 do
        local entry = Policy.loops[index]
        pcall(function() Policy.stopNamed(entry.emitter, entry.handle, entry.name) end)
        table.remove(Policy.loops, index)
        stopped = stopped + 1
    end
    return stopped
end

return Policy
