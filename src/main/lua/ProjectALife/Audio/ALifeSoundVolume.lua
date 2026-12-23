require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Audio/ALifeMetaSoundPolicy"

ProjectALife = ProjectALife or {}

if ProjectALife.SoundVolume ~= nil then return ProjectALife.SoundVolume end

local SV = {
    ids = { "master", "ambient", "meta", "heli", "combat", "radio", "phones", "npc", "music", "interface" },
    fallback = "meta",
    vanillaScale = 10,
    curveDb = 24,
    followRow = "sound_follow_vanilla",
    fileCache = {},
    vanillaOption = { music = "getOptionMusicVolume", ambient = "getOptionAmbientVolume" },
    vanillaDefault = "getOptionSoundVolume",
    metaGroups = { phones = "phones", tv = "radio", police = "radio", nature = "ambient",
        gunfire = "meta", bells = "meta", numbers = "meta", other = "meta" },
    metrics = { played = 0, silenced = 0, scaled = 0, unscaled = 0, retuned = 0 },
    live = {},
    liveMax = 48,
    liveSet = { heli = true, music = true, ambient = true, radio = true, phones = true, meta = true },
}
ProjectALife.SoundVolume = SV

function SV.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("sound_sliders") == true
end

function SV.known(category)
    for _, id in ipairs(SV.ids) do
        if id == category then return true end
    end
    return false
end

function SV.percent(category)
    local prefs = ProjectALife.MenuPrefs
    if prefs == nil or type(prefs.soundPercent) ~= "function" then return 100 end
    local value = tonumber(prefs.soundPercent(category))
    if value == nil or value ~= value then return 100 end
    if value < 0 then return 0 end
    if value > 100 then return 100 end
    return value
end

function SV.vanilla(category)
    if type(getCore) ~= "function" then return 1 end
    local core = getCore()
    if core == nil then return 1 end
    local name = SV.vanillaOption[category] or SV.vanillaDefault
    if type(core[name]) ~= "function" then return 1 end
    local ok, value = pcall(core[name], core)
    value = ok and tonumber(value) or nil
    if value == nil or value ~= value then return 1 end
    value = value / SV.vanillaScale
    if value < 0 then return 0 end
    if value > 1 then return 1 end
    return value
end

function SV.curve(p)
    p = tonumber(p) or 100
    if p >= 100 then return 1 end
    if p <= 0 then return 0 end
    return 10 ^ (-SV.curveDb * (1 - p / 100) / 20)
end

function SV.factor(category)
    if not SV.on() then return 1 end
    if not SV.known(category) then category = SV.fallback end
    local f = SV.curve(SV.percent("master"))
    if category ~= "master" then f = f * SV.curve(SV.percent(category)) end
    if f > 1 then return 1 end
    if f < 0 then return 0 end
    return f
end

function SV.followOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(SV.followRow) == true
end

function SV.isFileSound(name)
    local cached = SV.fileCache[name]
    if cached ~= nil then return cached end
    local result = false
    if GameSounds ~= nil and type(GameSounds.getSound) == "function" then
        local ok, file = pcall(function()
            local sound = GameSounds.getSound(name)
            local clip = sound ~= nil and sound:getRandomClip() or nil
            return clip ~= nil and clip:getFile() or nil
        end)
        result = ok and file ~= nil and file ~= ""
    end
    SV.fileCache[name] = result
    return result
end

function SV.baseFor(name, category, base)
    if type(name) ~= "string" or not SV.on() or not SV.followOn() or not SV.isFileSound(name) then return base end
    return (tonumber(base) or 1) * SV.vanilla(category)
end

function SV.silent(category)
    return SV.on() and SV.factor(category) <= 0
end

function SV.scale(category, volume)
    local f = SV.factor(category)
    if f == 1 then return volume end
    return (tonumber(volume) or 1) * f
end

function SV.musicCategory(name)
    local lab = ProjectALife.Experiments
    if lab ~= nil and type(lab.enabled) == "function" and lab.enabled("heli_music_all_passes") == true
        and type(name) == "string" and string.find(name, "ALifeHeli_FlybyMusic", 1, true) == 1 then
        return "heli"
    end
    return "music"
end

function SV.categoryOf(name, hint, default)
    if SV.known(hint) then return hint end
    local policy = ProjectALife.AudioPolicy
    if policy ~= nil and type(policy.heliCues) == "table" and policy.heliCues[name] == true then return "heli" end
    local meta = ProjectALife.MetaSoundPolicy
    local group = meta ~= nil and type(meta.category) == "function" and meta.category(name) or nil
    if group == "other" and type(name) == "string" and string.find(name, "Heli", 1, true) then return "heli" end
    if SV.metaGroups[group] ~= nil then return SV.metaGroups[group] end
    if SV.known(default) then return default end
    return SV.fallback
end

function SV.tune(category, emitter, handle, base)
    if emitter == nil or handle == nil or handle == 0 then return false end
    local f = SV.factor(category)
    if f == 1 and (base == nil or base == 1) then return false end
    if type(emitter.setVolume) ~= "function" then return false end
    local ok = pcall(emitter.setVolume, emitter, handle, (tonumber(base) or 1) * f)
    if ok and f ~= 1 then SV.metrics.scaled = SV.metrics.scaled + 1 end
    return ok
end

function SV.track(category, emitter, handle, base)
    if SV.liveSet[category] ~= true or emitter == nil or handle == nil or handle == 0 or handle == true then return false end
    local list = SV.live
    if #list >= SV.liveMax then
        for i = #list, 1, -1 do
            local item = list[i]
            local ok, playing = pcall(item.e.isPlaying, item.e, item.h)
            if ok and playing == false then table.remove(list, i) end
        end
        if #list >= SV.liveMax then table.remove(list, 1) end
    end
    list[#list + 1] = { c = category, e = emitter, h = handle, b = tonumber(base) or 1 }
    return true
end

function SV.retune()
    local list = SV.live
    local n = 0
    for i = #list, 1, -1 do
        local item = list[i]
        local ok, playing = pcall(item.e.isPlaying, item.e, item.h)
        if ok and playing == false then
            table.remove(list, i)
        elseif pcall(item.e.setVolume, item.e, item.h, item.b * SV.factor(item.c)) then
            n = n + 1
        end
    end
    SV.metrics.retuned = SV.metrics.retuned + n
    return n
end

function SV.deny(category)
    if not SV.silent(category) then return false end
    SV.metrics.silenced = SV.metrics.silenced + 1
    return true
end

function SV.playEmitter(category, emitter, name, base)
    if emitter == nil or type(name) ~= "string" or name == "" or SV.deny(category) then return nil end
    base = SV.baseFor(name, category, base)
    local ok, handle = pcall(function() return emitter:playSound(name) end)
    if not ok or handle == nil or handle == 0 then return nil end
    SV.metrics.played = SV.metrics.played + 1
    SV.tune(category, emitter, handle, base)
    SV.track(category, emitter, handle, base)
    return handle
end

function SV.playImpl(category, emitter, name, base, noTrack)
    if emitter == nil or type(name) ~= "string" or name == "" or SV.deny(category) then return nil end
    base = SV.baseFor(name, category, base)
    local ok, handle = pcall(function() return emitter:playSoundImpl(name, false, nil) end)
    if not ok or handle == nil or handle == 0 then return nil end
    SV.metrics.played = SV.metrics.played + 1
    SV.tune(category, emitter, handle, base)
    if noTrack ~= true then SV.track(category, emitter, handle, base) end
    return handle
end

function SV.freeEmitter(x, y, z)
    if type(getWorld) ~= "function" then return nil end
    local world = getWorld()
    if world == nil or type(world.getFreeEmitter) ~= "function" then return nil end
    local ok, emitter = pcall(world.getFreeEmitter, world, x, y, tonumber(z) or 0)
    if ok then return emitter end
    return nil
end

function SV.playAt(category, name, x, y, z, base)
    if SV.deny(category) then return nil end
    return SV.playEmitter(category, SV.freeEmitter(x, y, z), name, base)
end

function SV.playSource(category, source, name, direct)
    if source == nil or type(name) ~= "string" or name == "" or SV.deny(category) then return nil end
    if direct ~= true and type(isServer) == "function" and isServer() == true and type(sendPlaySound) == "function" then
        SV.metrics.unscaled = SV.metrics.unscaled + 1
        if pcall(sendPlaySound, name, false, source) then return true end
        return nil
    end
    local ok, handle = pcall(function() return source:playSound(name) end)
    if not ok then return nil end
    SV.metrics.played = SV.metrics.played + 1
    if handle ~= nil and handle ~= 0 and handle ~= true and SV.factor(category) ~= 1
            and type(source.getEmitter) == "function" then
        local okEmitter, emitter = pcall(source.getEmitter, source)
        if okEmitter then SV.tune(category, emitter, handle, nil) end
    end
    if handle == nil then return true end
    return handle
end

function SV.playSquareSound(category, square, name)
    if square == nil or type(name) ~= "string" or name == "" or SV.deny(category) then return nil end
    local dedicated = type(isServer) == "function" and isServer() == true
    local emitter
    if not dedicated and type(square.getX) == "function" then
        local ok, x, y, z = pcall(function() return square:getX(), square:getY(), square:getZ() end)
        if ok then emitter = SV.freeEmitter(x, y, z) end
    end
    if emitter ~= nil then return SV.playEmitter(category, emitter, name) end
    if dedicated then SV.metrics.unscaled = SV.metrics.unscaled + 1 end
    local ok, handle = pcall(function() return square:playSound(name) end)
    if not ok then return nil end
    SV.metrics.played = SV.metrics.played + 1
    if handle == nil then return true end
    return handle
end

function SV.dedicated()
    return type(isServer) == "function" and isServer() == true
end

function SV.playWorld(category, name, x, y, z, radius, base)
    if type(name) ~= "string" or name == "" or SV.deny(category) then return false end
    if not SV.dedicated() and type(x) == "number" and type(y) == "number" then
        local emitter = SV.freeEmitter(math.floor(x) + 0.5, math.floor(y) + 0.5, math.floor(tonumber(z) or 0))
        if emitter ~= nil then return SV.playImpl(category, emitter, name, base or 1) ~= nil end
    end
    if type(getSoundManager) ~= "function" then return false end
    local manager = getSoundManager()
    if manager == nil or type(manager.PlayWorldSoundImpl) ~= "function" then return false end
    local volume = SV.scale(category, base or 1)
    SV.metrics.played = SV.metrics.played + 1
    return pcall(manager.PlayWorldSoundImpl, manager, name, false, math.floor(x), math.floor(y), math.floor(z or 0), 0,
        radius or 20, volume, false) == true
end

function SV.playSquare(category, name, square, radius, base)
    if type(name) ~= "string" or name == "" or square == nil or SV.deny(category) then return false end
    if not SV.dedicated() and type(square.getX) == "function" then
        local ok, x, y, z = pcall(function() return square:getX(), square:getY(), square:getZ() end)
        if ok and type(x) == "number" and type(y) == "number" then
            local emitter = SV.freeEmitter(x + 0.5, y + 0.5, tonumber(z) or 0)
            if emitter ~= nil then return SV.playImpl(category, emitter, name, base or 1) ~= nil end
        end
    end
    if type(getSoundManager) ~= "function" then return false end
    local manager = getSoundManager()
    if manager == nil or type(manager.PlayWorldSound) ~= "function" then return false end
    SV.metrics.played = SV.metrics.played + 1
    return pcall(manager.PlayWorldSound, manager, name, square, 0, radius or 20, SV.scale(category, base or 1), false) == true
end

function SV.playUI(category, name)
    if type(getSoundManager) ~= "function" or type(name) ~= "string" or name == "" or SV.deny(category) then return nil end
    local manager = getSoundManager()
    if manager == nil or type(manager.playUISound) ~= "function" then return nil end
    local ok, handle = pcall(manager.playUISound, manager, name)
    if not ok then return nil end
    SV.metrics.played = SV.metrics.played + 1
    if handle ~= nil and handle ~= 0 and SV.factor(category) ~= 1 and type(manager.getUIEmitter) == "function" then
        local okEmitter, emitter = pcall(manager.getUIEmitter, manager)
        if okEmitter then SV.tune(category, emitter, handle, nil) end
    end
    return handle
end

return SV
