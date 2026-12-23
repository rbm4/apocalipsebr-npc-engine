require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Compat/ALifeModCompat"

ProjectALife = ProjectALife or {}
if ProjectALife.GunTiers ~= nil then return ProjectALife.GunTiers end

local Tiers = {
    adapters = {},
    metrics = { picks = 0, empty = 0, moddedBuilt = 0 },
    knownCache = {},
    modCache = nil,
}
ProjectALife.GunTiers = Tiers

Tiers.order = { "low", "mid", "high" }

Tiers.categoryOfBloc = {
    family = "civil", civilian = "civil", worker = "civil", rescue = "civil",
    crime = "armed", raider = "armed", gang = "armed", club = "armed", prison = "armed", federation = "armed",
    law = "law", military = "military", elite = "elite",
}

-- weight of each tier per faction category (percent); high folds into mid before the high-tier day
Tiers.weights = {
    civil = { low = 80, mid = 20, high = 0 },
    armed = { low = 25, mid = 60, high = 15 },
    law = { low = 10, mid = 80, high = 10 },
    military = { low = 0, mid = 20, high = 80 },
    elite = { low = 0, mid = 0, high = 100 },
}

Tiers.vanilla = {
    highFrom = { default = 30, military = 0, elite = 0 },
    low = { hand = { "Base.Revolver_Short" }, long = { "Base.VarmintRifle", "Base.DoubleBarrelShotgun" } },
    mid = { hand = { "Base.Pistol", "Base.Pistol2", "Base.Revolver" },
        long = { "Base.Shotgun", "Base.ShotgunSawnoff", "Base.HuntingRifle" } },
    high = { hand = { "Base.Pistol3" }, long = { "Base.AssaultRifle2", "Base.AssaultRifle" } },
}

Tiers.vanillaClass = {
    ["Base.Revolver_Short"] = "hand", ["Base.Revolver"] = "hand", ["Base.Revolver_Long"] = "hand",
    ["Base.Pistol"] = "hand", ["Base.Pistol2"] = "hand", ["Base.Pistol3"] = "hand",
    ["Base.VarmintRifle"] = "long", ["Base.HuntingRifle"] = "long", ["Base.Shotgun"] = "long",
    ["Base.ShotgunSawnoff"] = "long", ["Base.DoubleBarrelShotgun"] = "long",
    ["Base.DoubleBarrelShotgunSawnoff"] = "long", ["Base.AssaultRifle"] = "long", ["Base.AssaultRifle2"] = "long",
}

Tiers.gunsmith = {
    mod = "Gunsmith1993",
    probe = "ARGS.AR15A2",
    option = "Compat_Gunsmith93",
    dayOption = "Compat_Gunsmith93_HighTierDay",
    highDay = 90,
    -- percent of roster vanilla guns that become 1993 guns, per category
    share = { civil = 50, armed = 60, law = 60, military = 80, elite = 100 },
    low = {
        hand = { "GSJN.JenningsJ22", "GSRV.RavenMP25", "GSLR.LorcinL380", "GSBC.Bobcat21A", "GSJF.Jetfire950",
            "GS36.SWModel36", "GSHP.HiPointC" },
        long = { "GS311.Stevens311", "GS311.Stevens311Sawn", "GSCAR.CarcanoM9138", "GSMN.MosinM9130",
            "GS94.Winchester94", "GS92.Rossi92", "GSMC.MarlinCamp45" },
    },
    mid = {
        hand = { "GSB9.Beretta92FS", "GSCZ.CZ75", "GS45.M1911A1", "GSGL.Glock17", "GSGL.Glock17L", "GSGL.Glock19", "GSGL.Glock22",
            "GSGL.Glock23", "GSGL.Glock21", "GSTT.TokarevTT33", "GSPY.ColtPython", "GS29.SWModel29", "GSTC.TECDC9" },
        long = { "GS870.R870", "GS870.R870Sawn", "GS700.R700BDL", "GS700.R700VS", "GSSKS.SKSType56",
            "GSM14.Mini14Ranch", "GSAK.MAK90", "GSK98.MauserK98k", "GSGAR.M1Garand", "GS527.CZ527",
            "GS527.CZ527_223" },
    },
    high = {
        hand = { "GSDE.DesertEagle", "GSGL.Glock20" },
        long = { "ARGS.AR15A2", "GSAK.AKM", "GSAK.AK101", "GSFAL.FAL5063", "GSHK.HK91", "GSSR.SR25", "GSFN.FNC",
            "GSMP.MP5SD", "GSBEN.BenelliM1", "GS700.R700PSS", "GSSKS.SKSType56DM" },
    },
}

function Tiers.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Tiers.hash(seed, purpose)
    local hash = 0
    local text = tostring(seed or "") .. ":" .. tostring(purpose)
    for index = 1, #text do hash = (hash * 31 + string.byte(text, index)) % 2147483647 end
    return hash
end

function Tiers.setting(field, key, fallback)
    local settings = ProjectALife.Settings
    local current = type(settings) == "table" and settings.current or nil
    if type(current) == "table" and current[field] ~= nil then return current[field] end
    if type(SandboxVars) == "table" and type(SandboxVars.ALife) == "table" and SandboxVars.ALife[key] ~= nil then
        return SandboxVars.ALife[key]
    end
    return fallback
end

function Tiers.known(fullType)
    local adapter = Tiers.adapters.known
    if type(adapter) == "function" then return adapter(fullType) == true end
    local cached = Tiers.knownCache[fullType]
    if cached ~= nil then return cached end
    local known = true
    if type(getScriptManager) == "function" then
        local manager = getScriptManager()
        if manager ~= nil and type(manager.FindItem) == "function" then
            local ok, script = pcall(manager.FindItem, manager, fullType)
            known = ok and script ~= nil
        end
    end
    Tiers.knownCache[fullType] = known
    return known
end

function Tiers.categoryOf(bloc)
    return Tiers.categoryOfBloc[tostring(bloc)] or "civil"
end

function Tiers.modActive()
    local adapter = Tiers.adapters.active
    if type(adapter) == "function" then return adapter(Tiers.gunsmith.mod) == true end
    local compat = ProjectALife.ModCompat
    return compat ~= nil and type(compat.isActive) == "function" and compat.isActive(Tiers.gunsmith.mod) == true
end

-- the Gunsmith source is live only when its row and sandbox switch are on, the mod is loaded and its items exist
function Tiers.gunsmithOn()
    if not Tiers.on("compat_gunsmith93") then return false end
    local value = Tiers.setting("compatGunsmith93", Tiers.gunsmith.option, true)
    if value == false or value == 0 then return false end
    if not Tiers.modActive() then return false end
    return Tiers.known(Tiers.gunsmith.probe)
end

function Tiers.source()
    if Tiers.gunsmithOn() then return "gunsmith" end
    return "vanilla"
end

function Tiers.highFrom(source, category)
    if source == "gunsmith" then
        local day = tonumber(Tiers.setting("gunsmithHighDay", Tiers.gunsmith.dayOption, Tiers.gunsmith.highDay))
        return math.max(0, day or Tiers.gunsmith.highDay)
    end
    local from = Tiers.vanilla.highFrom
    return from[category] or from.default
end

function Tiers.weightsFor(category, day, source)
    local base = Tiers.weights[category] or Tiers.weights.civil
    local low, mid, high = base.low, base.mid, base.high
    if (tonumber(day) or 0) < Tiers.highFrom(source, category) then
        mid, high = mid + high, 0
    end
    if low + mid + high <= 0 then low = 1 end
    return { low = low, mid = mid, high = high }
end

function Tiers.tierFor(category, day, seed, source, purpose)
    local w = Tiers.weightsFor(category, day, source)
    local total = w.low + w.mid + w.high
    local point = Tiers.hash(seed, purpose or "tier") % total
    if point < w.low then return "low" end
    if point < w.low + w.mid then return "mid" end
    return "high"
end

-- modded firearms from the loot scan, sorted into the same tiers; Gunsmith is handled by its own tables
function Tiers.moddedGuns()
    local adapter = Tiers.adapters.modGuns
    if type(adapter) == "function" then return adapter() end
    local loot = ProjectALife.ModLoot
    if loot == nil or loot.state ~= "done" or type(loot.weapons) ~= "table" then return nil end
    local count = 0
    for _ in pairs(loot.weapons) do count = count + 1 end
    local cache = Tiers.modCache
    if cache ~= nil and cache.count == count then return cache.list end
    local list = { low = { hand = {}, long = {} }, mid = { hand = {}, long = {} }, high = { hand = {}, long = {} } }
    local vanillaCheck = type(loot.isVanilla) == "function" and loot.isVanilla or function() return false end
    local keys = {}
    for full in pairs(loot.weapons) do keys[#keys + 1] = full end
    table.sort(keys)
    for _, full in ipairs(keys) do
        local info = loot.weapons[full]
        if type(info) == "table" and info.ranged and not vanillaCheck(info.mod) and info.mod ~= Tiers.gunsmith.mod then
            local score = tonumber(info.tier) or 2
            local tier = score <= 1 and "low" or (score >= 4 and "high" or "mid")
            local class = (info.class == "handgun" or info.class == "revolver") and "hand" or "long"
            local row = list[tier][class]
            row[#row + 1] = full
        end
    end
    Tiers.modCache = { count = count, list = list }
    Tiers.metrics.moddedBuilt = Tiers.metrics.moddedBuilt + 1
    return list
end

function Tiers.append(out, seen, ids)
    if type(ids) ~= "table" then return end
    for _, id in ipairs(ids) do
        if type(id) == "string" and id ~= "" and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
end

function Tiers.pool(source, tier, class)
    local out, seen = {}, {}
    local classes = class ~= nil and { class } or { "hand", "long" }
    local own = source == "gunsmith" and Tiers.gunsmith[tier] or Tiers.vanilla[tier]
    for _, name in ipairs(classes) do
        if own ~= nil then Tiers.append(out, seen, own[name]) end
    end
    if source ~= "gunsmith" then
        local modded = Tiers.moddedGuns()
        local row = type(modded) == "table" and modded[tier] or nil
        if row ~= nil then
            for _, name in ipairs(classes) do Tiers.append(out, seen, row[name]) end
        end
    end
    local usable = {}
    for _, id in ipairs(out) do
        if Tiers.known(id) then usable[#usable + 1] = id end
    end
    return usable
end

function Tiers.fallbackOrder(tier)
    if tier == "high" then return { "high", "mid", "low" } end
    if tier == "mid" then return { "mid", "low", "high" } end
    return { "low", "mid", "high" }
end

-- one gun of the wanted tier for a category and day, deterministic per seed; nil when nothing exists
function Tiers.choose(category, day, seed, class, source, purpose)
    source = source or Tiers.source()
    local tier = Tiers.tierFor(category, day, seed, source, (purpose or "gun") .. ":tier")
    local gate = Tiers.weightsFor(category, day, source)
    for _, name in ipairs(Tiers.fallbackOrder(tier)) do
        if name ~= "high" or gate.high > 0 then
            local list = Tiers.pool(source, name, class)
            if #list > 0 then
                Tiers.metrics.picks = Tiers.metrics.picks + 1
                return list[Tiers.hash(seed, (purpose or "gun") .. ":pick:" .. name) % #list + 1], name
            end
        end
    end
    Tiers.metrics.empty = Tiers.metrics.empty + 1
    return nil
end

-- finish a Gunsmith gun the way the mod expects: parts fitted, trigger off safe
function Tiers.ready(item)
    local api = Gunsmith
    if type(api) ~= "table" or item == nil or not Tiers.gunsmithOn() then return false end
    if type(api.IsGun) == "function" then
        local ok, gun = pcall(api.IsGun, item)
        if not ok or gun ~= true then return false end
    end
    if type(api.EnsureInit) == "function" then pcall(api.EnsureInit, item, nil) end
    if type(api.IsOnSafe) == "function" and type(api.SetFireMode) == "function" then
        local ok, safe = pcall(api.IsOnSafe, item)
        if ok and safe == true then
            local okModes, modes = pcall(function() return item:getFireModePossibilities() end)
            if okModes and modes ~= nil then
                for index = 0, (tonumber(modes:size()) or 0) - 1 do
                    local mode = modes:get(index)
                    if mode ~= "Safe" then
                        pcall(api.SetFireMode, item, mode, nil)
                        break
                    end
                end
            end
        end
    end
    return true
end

function Tiers.isGunsmithGun(fullType)
    if type(fullType) ~= "string" then return false end
    local data = Tiers.gunsmith
    for _, name in ipairs(Tiers.order) do
        for _, class in ipairs({ "hand", "long" }) do
            for _, id in ipairs(data[name][class]) do
                if id == fullType then return true end
            end
        end
    end
    return false
end

return Tiers
