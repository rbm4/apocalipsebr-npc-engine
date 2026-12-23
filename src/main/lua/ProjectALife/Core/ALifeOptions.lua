require "ProjectALife/Core/ALifeFeatures"
require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Admin/ALifeAdminSettingsData"
require "ProjectALife/Records/ALifePresetValues"

ProjectALife = ProjectALife or {}

if ProjectALife.Options ~= nil then return ProjectALife.Options end

local Options = {
    defaults = { Preset_ExplicitValues = false, Preset_World = 4, Cars_SpawnDistanceTiles = 70 },
    js5Item = "Base.JS5_SMG",
    js5Replacement = "Base.Pistol",
    m60Replacement = "Base.AssaultRifle",
    heliGapScales = { 2, 1, 0.5 },
    carTrafficScales = { 0.4, 1, 1.5, 0 },
    populationCarScales = { 0.4, 0.7, 1, 1 },
    carTrafficScalesNotch = { 0.15, 0.4, 1, 0 },
    filledFor = nil,
    metrics = { fills = 0, filled = 0 },
}
ProjectALife.Options = Options

for index, row in ipairs(ProjectALife.AdminSettingsData.rows) do
    Options.defaults[row.key] = row.default
end

function Options.vars()
    if type(SandboxVars) ~= "table" then return nil end
    local vars = SandboxVars.ALife
    if type(vars) ~= "table" then return nil end
    return vars
end

function Options.get(name, source)
    local value = nil
    if type(source) == "table" then
        value = source[name]
    else
        local vars = Options.vars()
        if vars ~= nil then value = vars[name] end
    end
    if value == nil then value = Options.defaults[name] end
    local knobs = Options.perfKnobs
    if knobs ~= nil and knobs[name] ~= nil and (type(source) ~= "table" or source == Options.vars()) then
        value = Options.perfValue(name, value)
    end
    return value
end

function Options.flag(name, source)
    local value = Options.get(name, source)
    if type(value) == "boolean" then return value end
    return Options.defaults[name] == true
end

function Options.number(name, source, low, high)
    local value = tonumber(Options.get(name, source))
    if value == nil or value ~= value then value = tonumber(Options.defaults[name]) or 0 end
    if low ~= nil and value < low then value = low end
    if high ~= nil and value > high then value = high end
    return value
end

function Options.choice(name, source, count)
    local value = math.floor(Options.number(name, source, 1, count))
    return value
end

function Options.fill(vars)
    if type(vars) ~= "table" then vars = Options.vars() end
    if vars == nil or Options.filledFor == vars then return 0 end
    if not ProjectALife.Experiments.enabled("sandbox2_slim") then return 0 end
    Options.filledFor = vars
    local added = 0
    for name, value in pairs(Options.defaults) do
        if vars[name] == nil then
            vars[name] = value
            added = added + 1
        end
    end
    Options.metrics.fills = Options.metrics.fills + 1
    Options.metrics.filled = Options.metrics.filled + added
    return added
end

function Options.drivingEnabled()
    if (ProjectALife.Features ~= nil and not ProjectALife.Features.on("NpcCars")) then return false end
    if type(SandboxVars) ~= "table" then return true end
    local driving = SandboxVars.ALifeDriving
    if type(driving) ~= "table" then return true end
    return driving.Enabled ~= false
end

function Options.heliEnabled(source)
    if not ProjectALife.Experiments.enabled("sandbox2_heli_gates") then return true end
    if ProjectALife.Experiments.enabled("heli_off_total") and Options.heliOff(source) then return false end
    return Options.flag("Raid_Helicopter", source)
end

function Options.heliAllowed(purpose)
    if purpose == "ending" and Options.endingHeliExempt() then return true end
    return Options.heliEnabled()
end

function Options.carsEnabled()
    if (ProjectALife.Features ~= nil and not ProjectALife.Features.on("NpcCars")) then return false end
    if not ProjectALife.Experiments.enabled("sandbox2_car_gates") then return true end
    return Options.drivingEnabled()
end

function Options.heliGapScale(source)
    if not ProjectALife.Experiments.enabled("sandbox2_heli_gates") then return 1 end
    return Options.heliGapScales[Options.choice("Heli_Frequency", source, 4)] or 1
end

function Options.heliOff(source)
    if not ProjectALife.Experiments.enabled("sandbox2_heli_gates") then return false end
    return Options.choice("Heli_Frequency", source, 4) == 4
end

function Options.heliOrbitCapS(source)
    if not ProjectALife.Experiments.enabled("heli_orbit_cap") then return 0 end
    return Options.number("Heli_OrbitMaxMinutes", source, 0, 60) * 60
end

function Options.heliAttractZombies(source)
    if not ProjectALife.Experiments.enabled("heli_noise_gate") then return true end
    return Options.flag("Heli_AttractZombies", source)
end

function Options.heliMusic(source)
    if not ProjectALife.Experiments.enabled("heli_music_gate") then return true end
    return Options.flag("Heli_Music", source)
end

function Options.heliHostile(source)
    if not ProjectALife.Experiments.enabled("sandbox2_heli_gates") then return true end
    return Options.flag("Heli_HostileRaid", source)
end

function Options.carTrafficScale(source)
    local scale = 1
    if ProjectALife.Experiments.enabled("sandbox2_car_gates") then
        local scales = ProjectALife.Experiments.enabled("cars_traffic_notch") and Options.carTrafficScalesNotch or Options.carTrafficScales
        scale = scales[Options.choice("Cars_TrafficFrequency", source, 4)] or 1
    end
    local percent = Options.carSpawnPercent(source)
    if percent ~= 100 then scale = scale * percent / 100 end
    -- cars_traffic_notch (#415) sets the frequency on its own; the population scale is not stacked on top of it
    if ProjectALife.Experiments.enabled("cars_follow_population") and not ProjectALife.Experiments.enabled("cars_traffic_notch") then
        scale = scale * (Options.populationCarScales[Options.populationTier(source)] or 1)
    end
    return scale
end

Options.tierMemo = { at = -1, tier = 3, ms = 1000, vars = nil }

-- postfixb_pop_tier_preset: the PresetValues reader (legacy Preset_World, literal High); live vars are memoised for 1 s
function Options.presetTier(source)
    local preset = ProjectALife.PresetValues
    if preset == nil or type(preset.population) ~= "function" then return nil end
    local memo, now = Options.tierMemo, nil
    if type(source) ~= "table" then
        source = Options.vars()
        if source == nil then return nil end
        if type(getTimestampMs) == "function" then now = getTimestampMs() end
        if now ~= nil and memo.vars == source and memo.at >= 0 and now >= memo.at and now - memo.at < memo.ms then return memo.tier end
    end
    local tier = tonumber(preset.population(source))
    if tier == nil or tier ~= tier then return nil end
    tier = math.max(1, math.min(4, math.floor(tier)))
    if now ~= nil then memo.at, memo.tier, memo.vars = now, tier, source end
    return tier
end

function Options.populationTier(source)
    if ProjectALife.Experiments.enabled("postfixb_pop_tier_preset") then
        local tier = Options.presetTier(source)
        if tier ~= nil then return tier end
    end
    local value = tonumber(Options.get("Preset_Population", source))
    if value == nil or value ~= value then return 3 end
    return math.max(1, math.min(4, math.floor(value)))
end

function Options.cordonEnabled(source)
    return Options.get("Outbreak_Cordon", source) ~= false
end

function Options.carTrafficOff(source)
    if not ProjectALife.Experiments.enabled("cars_traffic_setting") then return false end
    return Options.carTrafficScale(source) <= 0
end

function Options.carTrafficCount(value, source)
    value = tonumber(value) or 0
    if not ProjectALife.Experiments.enabled("cars_traffic_setting") then return value end
    local scale = Options.carTrafficScale(source)
    if scale <= 0 then return 0 end
    if scale == 1 then return value end
    return math.max(1, math.floor(value * scale + 0.5))
end

function Options.carSpawnPercent(source)
    if not ProjectALife.Experiments.enabled("carfreq_percent") then return 100 end
    return math.floor(Options.number("Cars_SpawnFrequency", source, 0, 300))
end

function Options.carTrafficInterval(value, source)
    value = tonumber(value) or 0
    if not ProjectALife.Experiments.enabled("carfreq_cadence") then return value end
    local scale = Options.carTrafficScale(source)
    if scale <= 0 or scale == 1 then return value end
    return value / scale
end

function Options.carCap(kind, value, source)
    value = tonumber(value) or 0
    if not ProjectALife.Experiments.enabled("carfreq_caps") then return value end
    local name, high = "Cars_MaxReal", 24
    if kind == "virtual" then name, high = "Cars_MaxVirtual", 60 end
    return math.min(value, math.floor(Options.number(name, source, 0, high)))
end

function Options.carSpawnDistance(source)
    if not ProjectALife.Experiments.enabled("cars_spawn_distance") then return 0 end
    return Options.number("Cars_SpawnDistanceTiles", source, 30, 200)
end

Options.quickGroupMax = 12

function Options.quickGroupOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and lab.enabled("quickspawn_group") == true
end

function Options.quickGroupSize(source)
    if not Options.quickGroupOn() then return 3 end
    return math.floor(Options.number("QuickSpawn_GroupSize", source, 1, Options.quickGroupMax))
end

function Options.groupCap()
    return Options.quickGroupOn() and Options.quickGroupMax or 8
end

function Options.js5Enabled(source)
    if (ProjectALife.Features ~= nil and not ProjectALife.Features.on("SpecialWeapons")) then return false end
    if not ProjectALife.Experiments.enabled("sandbox2_js5") then return true end
    return Options.flag("Weapons_Js5Enabled", source)
end

function Options.m60Enabled(source)
    if not ProjectALife.Experiments.enabled("sandbox2_m60") then return true end
    return Options.flag("Weapons_M60Enabled", source)
end

function Options.realMissesEnabled(source)
    if not ProjectALife.Experiments.enabled("zhp5_real_misses") then return false end
    return Options.flag("Weapons_RealMisses", source)
end

-- row hitfloor_4223_scale: PZ 42.23 fixed the vanilla shots-miss-zombies bug the hit floor and the minimum bullet
-- damage make up for; there both are multiplied by hitFloor4223Scale (0 = plain 42.23, 1 = full 42.22 compensation)
Options.hitFloor4223Scale = 1

function Options.scaled4223(value)
    local lab = ProjectALife.Experiments
    if type(lab.enabled) ~= "function" or lab.enabled("hitfloor_4223_scale") ~= true then return value end
    local fileIO = ProjectALife.FileIO
    if fileIO == nil or type(fileIO.pzAtLeast) ~= "function" or fileIO.pzAtLeast(42, 23) ~= true then return value end
    local scale = tonumber(Options.hitFloor4223Scale) or 1
    if scale < 0 then scale = 0 elseif scale > 1 then scale = 1 end
    return value * scale
end

function Options.zombieHitFloor(source)
    if not ProjectALife.Experiments.enabled("zhp5_hit_floor") then return 0 end
    return math.floor(Options.scaled4223(math.floor(Options.number("Weapons_ZombieHitFloor", source, 0, 100))))
end

function Options.zombieMinBulletDamage(source)
    if not ProjectALife.Experiments.enabled("js5hit_min_damage") then return 0 end
    return Options.scaled4223(Options.number("Weapons_ZombieMinBulletDamage", source, 0, 2))
end

function Options.weaponFor(fullType, source)
    if fullType == Options.js5Item and not Options.js5Enabled(source) then return Options.js5Replacement end
    return fullType
end

function Options.endingHeliExempt()
    return ProjectALife.Experiments.enabled("sandbox2_ending_heli_exempt")
end

local CAR_SWITCHES = { "carDriveBy", "carBlockade", "carPursuit", "carPullUp", "carReinforcements", "carDriveOff", "carDriveHere" }

function Options.applyMasters(current, source)
    if type(current) ~= "table" then return current end
    if (ProjectALife.Features ~= nil and not ProjectALife.Features.on("DriveBys")) then current.carDriveBy = false end
    if ProjectALife.Experiments.enabled("sandbox2_car_gates") then
        if Options.drivingEnabled() then
            local percent = math.floor((tonumber(current.carEncounterPercent) or 100) * Options.carTrafficScale(source) + 0.5)
            current.carEncounterPercent = math.max(0, math.min(500, percent))
        else
            for index = 1, #CAR_SWITCHES do current[CAR_SWITCHES[index]] = false end
            current.carScriptedDrive = 0
            current.carEncounterPercent = 0
        end
    end
    if ProjectALife.Experiments.enabled("sandbox2_heli_gates") then
        local scale = Options.heliGapScale(source)
        if scale ~= 1 and type(current.supportHeliPercent) == "number" then
            current.supportHeliPercent = math.max(0, math.min(100, math.floor(current.supportHeliPercent / scale + 0.5)))
        end
    end
    return current
end

Options.perfRow = "perf22_perf_mode"
Options.perfNames = { "Off", "Lighter", "Performance" }
Options.perfTierFloors = { 0, 3, 4 }
Options.perfKnobs = {
    Cars_SpawnFrequency = { op = "cap", lighter = 50, performance = 25 },
    Cars_MaxVirtual = { op = "cap", lighter = 10, performance = 4 },
    Cars_MaxReal = { op = "cap", lighter = 4, performance = 2 },
    Chatter_Frequency = { op = "cap", lighter = 70, performance = 40 },
    Chatter_MaxConcurrent = { op = "cap", lighter = 2, performance = 1 },
    Phones_Frequency = { op = "cap", lighter = 1, performance = 1 },
    Car_DumpLog = { op = "off", lighter = false, performance = false },
}
Options.perfKnobOrder = { "Cars_SpawnFrequency", "Cars_MaxVirtual", "Cars_MaxReal", "Chatter_Frequency", "Chatter_MaxConcurrent",
    "Phones_Frequency", "Car_DumpLog" }
Options.perfFields = {
    { path = "director.maximumLivingActors", module = "Director", key = "maximumLivingActors", op = "cap", lighter = 24, performance = 16 },
    { path = "outposts.maxSites", module = "OutpostDirector", settings = true, key = "maxSites", op = "cap", lighter = 6, performance = 4 },
    { path = "outposts.intervalMinutes", module = "OutpostDirector", settings = true, key = "intervalMinutes", op = "floor",
        lighter = 40, performance = 60, yield = "outposts.intervalMinutes" },
}
Options.perfApplied = {}
Options.perfHeld = false
Options.perfLast = nil
Options.perfMetrics = { ticks = 0, changes = 0, writes = 0, restores = 0 }

function Options.perfLevel()
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled(Options.perfRow) ~= true then return 1 end
    local vars = Options.vars()
    if vars == nil then return 1 end
    local value = tonumber(vars.Perf_Mode)
    if value == nil then return 1 end
    value = math.floor(value)
    if value < 1 or value > #Options.perfNames then return 1 end
    return value
end

function Options.perfTarget(rule, level)
    if level == 2 then return rule.lighter end
    if level == 3 then return rule.performance end
    return nil
end

function Options.perfApply(rule, level, value)
    local target = Options.perfTarget(rule, level)
    if target == nil then return value end
    if rule.op == "off" then
        if value ~= false then return false end
        return value
    end
    local number = tonumber(value)
    if number == nil then return value end
    if rule.op == "cap" and number > target then return target end
    if rule.op == "floor" and number < target then return target end
    return value
end

function Options.perfValue(name, value)
    local rule = Options.perfKnobs[name]
    if rule == nil then return value end
    local level = Options.perfLevel()
    if level <= 1 then return value end
    return Options.perfApply(rule, level, value)
end

function Options.perfFloor()
    return Options.perfTierFloors[Options.perfLevel()] or 0
end

function Options.perfOwner(field)
    local owner = ProjectALife[field.module]
    if type(owner) ~= "table" then return nil end
    if field.settings == true then owner = owner.settings end
    if type(owner) ~= "table" then return nil end
    return owner
end

function Options.perfYield(field)
    if field.yield == nil then return false end
    local speed = ProjectALife.FiestaSpeed
    return type(speed) == "table" and type(speed.applied) == "table" and speed.applied[field.yield] ~= nil
end

function Options.perfRefresh(level)
    local held = false
    for index = 1, #Options.perfFields do
        local field = Options.perfFields[index]
        local owner = Options.perfOwner(field)
        local current = nil
        if owner ~= nil then current = tonumber(owner[field.key]) end
        local record = Options.perfApplied[field.path]
        if current == nil or Options.perfYield(field) then
            if record ~= nil then held = true end
        else
            if record ~= nil and current ~= record.scaled then record = nil end
            local base = current
            if record ~= nil then base = record.base end
            local target = Options.perfApply(field, level, base)
            if target ~= current then
                owner[field.key] = target
                if target == base then
                    Options.perfMetrics.restores = Options.perfMetrics.restores + 1
                else
                    Options.perfMetrics.writes = Options.perfMetrics.writes + 1
                end
            end
            if target ~= base then
                Options.perfApplied[field.path] = { base = base, scaled = target }
                held = true
            else
                Options.perfApplied[field.path] = nil
            end
        end
    end
    Options.perfHeld = held
    return held
end

function Options.perfOverrides()
    local level = Options.perfLevel()
    if level <= 1 then return "overrides=none" end
    local vars = Options.vars()
    local parts = {}
    for index = 1, #Options.perfKnobOrder do
        local name = Options.perfKnobOrder[index]
        local raw = nil
        if vars ~= nil then raw = vars[name] end
        if raw == nil then raw = Options.defaults[name] end
        local value = Options.perfApply(Options.perfKnobs[name], level, raw)
        if value ~= raw then parts[#parts + 1] = name .. ":" .. tostring(raw) .. "->" .. tostring(value) end
    end
    if #parts == 0 then return "overrides=none" end
    return "overrides=" .. table.concat(parts, ",")
end

function Options.perfFieldText()
    local parts = {}
    for index = 1, #Options.perfFields do
        local field = Options.perfFields[index]
        local record = Options.perfApplied[field.path]
        if record ~= nil then parts[#parts + 1] = field.path .. ":" .. tostring(record.base) .. "->" .. tostring(record.scaled) end
    end
    if #parts == 0 then return "fields=none" end
    return "fields=" .. table.concat(parts, ",")
end

function Options.perfTick()
    local level = Options.perfLevel()
    local metrics = Options.perfMetrics
    metrics.ticks = metrics.ticks + 1
    local before = Options.perfLast
    if level ~= before then
        Options.perfLast = level
        if before ~= nil or level > 1 then
            metrics.changes = metrics.changes + 1
            local from = "start"
            if before ~= nil then from = Options.perfNames[before] end
            pcall(print, "[ALIFE-PERF] mode " .. Options.perfNames[level] .. " <- " .. tostring(from) .. " " .. Options.perfOverrides())
        end
    end
    if level > 1 or Options.perfHeld == true then Options.perfRefresh(level) end
    return level
end

function Options.perfLine()
    local level = Options.perfLevel()
    local lab = ProjectALife.Experiments
    local row = "off"
    if lab ~= nil and type(lab.enabled) == "function" and lab.enabled(Options.perfRow) == true then row = "on" end
    local vars = Options.vars()
    local saved = nil
    if vars ~= nil then saved = vars.Perf_Mode end
    local floor = Options.perfFloor()
    local floorName = "none"
    local perf = ProjectALife.Perf
    if floor > 0 then
        floorName = tostring(floor)
        if type(perf) == "table" and type(perf.names) == "table" and perf.names[floor] ~= nil then floorName = perf.names[floor] end
    end
    local m = Options.perfMetrics
    return "mode=" .. Options.perfNames[level] .. " saved=" .. tostring(saved) .. " row=" .. row .. " tier_floor=" .. floorName
        .. " " .. Options.perfOverrides() .. " " .. Options.perfFieldText()
        .. " changes=" .. tostring(m.changes) .. " writes=" .. tostring(m.writes) .. " restores=" .. tostring(m.restores)
end

local function fillNow()
    Options.fill(nil)
end

if Events ~= nil then
    if Events.OnInitGlobalModData ~= nil then Events.OnInitGlobalModData.Add(fillNow) end
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(fillNow) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(fillNow) end
end

return Options
