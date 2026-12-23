require "ProjectALife/Records/ALifeCatalog"
require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Anim/ALifeHoldFix"

local Catalog = ProjectALife.Catalog
local Lab = {
    factionId = "alife_animation_lab",
    profiles = { alife_lab_crouch = "crouch", alife_lab_prone = "prone", alife_lab_crawl = "prone", alife_lab_kneel = "kneel" },
    actions = { reload_rifle = "reload", reload_rifle_loop = "reload_loop", rack_rifle = "rack", jam_rifle = "rack", hit_react = "hurt",
        reload_handgun = "reload", reload_revolver = "reload", reload_revolver_loop = "reload_loop", rack_handgun = "rack",
        rack_revolver = "rack", jam_handgun = "rack",
        draw_back_reach = "draw_reach", draw_back = "draw", cycle_bolt_aim = "rack", cycle_lever_aim = "rack" },
    transitionMs = { crouch = 800, prone = 1300, kneel = 850 },
    readyIds = { ready_rifle = true, combat_rifle = true, ready_handgun = true, combat_handgun = true },
    states = setmetatable({}, { __mode = "k" }),
    byUID = setmetatable({}, { __mode = "v" }),
    remote = setmetatable({}, { __mode = "k" }),
    received = setmetatable({}, { __mode = "k" }),
    dynamic = setmetatable({}, { __mode = "k" }),
    dynamicProfile = { crouch = "alife_lab_crouch", prone = "alife_lab_prone", crawl = "alife_lab_prone", kneel = "alife_lab_kneel" },
    unsafeReleaseMs = 1500,
    softHoldMs = 1200,
    softMaxMs = 6000,
    serverRevision = 0,
    adapters = {},
}
ProjectALife.AnimationLab = Lab

function Lab.enabled()
    local experiments = ProjectALife.Experiments
    return experiments == nil or experiments.enabled("stance_lab") == true
end

Lab.devIds = { ProjectALifeDevBuildUI2 = true, ProjectALifeDevBuild2 = true, ProjectALifeDevBuild = true }

function Lab.devBuild()
    return Lab.devIds[Catalog.MOD_ID] == true
end

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

function Lab.ownsId(id)
    return id == Lab.factionId or Lab.profiles[id] ~= nil
end

function Lab.enrich(loaded)
    if not Lab.enabled() or not Lab.devBuild() or type(loaded) ~= "table" then return false end
    if loaded.factions[Lab.factionId] ~= nil then return true end
    local sourceFaction = loaded.factions.alife_guard
    local sourceProfile = loaded.npcs.guard_rifleman
    if sourceFaction == nil or sourceProfile == nil then return false end
    local faction = copy(sourceFaction)
    faction.id = Lab.factionId
    faction.general = { name = "Animation Lab - crouch / prone / crawl / kneel", category = "DevBuild 2 tests",
        description = "Manual animation test faction. Neutral to the player; armed against zombies." }
    faction.relations = { player = "neutral" }
    faction.spawn = { enabled = true, natural = false, odds = 0, firstDay = 0, lastDay = 3650,
        min = 4, max = 4, program = "patrol", encounterPool = "roamer", allTowns = true }
    faction.spawn.natural = false
    faction.spawn.odds = 0
    faction.support = { policy = "none", maxCalls = 0 }
    faction.memberModules = faction.memberModules or {}
    faction.memberModules.flee = false
    loaded.factions[faction.id] = faction
    loaded.factionOrder[#loaded.factionOrder + 1] = faction
    for _, row in ipairs({
        { "alife_lab_crouch", "Lab 1 - crouched rifle fire" },
        { "alife_lab_prone", "Lab 2 - prone rifle fire" },
        { "alife_lab_crawl", "Lab 3 - armed crawl" },
        { "alife_lab_kneel", "Lab 4 - one-knee rifle fire" },
    }) do
        local profile = copy(sourceProfile)
        profile.id = row[1]
        profile.shippedProgression = false
        profile.general.faction = faction.id
        profile.general.name = row[2]
        profile.general.spawnWeight = 1
        profile.weapons.primary = "Base.AssaultRifle"
        profile.weapons.secondary = "none"
        loaded.npcs[profile.id] = profile
        loaded.npcOrder[#loaded.npcOrder + 1] = profile
    end
    return true
end

local function variable(shell, name, value, force)
    value = tostring(value)
    local state = Lab.states[shell]
    if not force and state ~= nil and state.written ~= nil and state.written[name] == value then return true end
    local setter = shell.SetVariable or shell.setVariable
    if type(setter) ~= "function" then return false end
    local ok = pcall(setter, shell, name, value)
    if ok and state ~= nil then
        state.written = state.written or {}
        state.written[name] = value
    end
    return ok
end

function Lab.clear(shell)
    if ProjectALife.ProneAnim ~= nil then ProjectALife.ProneAnim.forget(shell) end
    local state = Lab.states[shell]
    if state ~= nil then
        if Lab.byUID[state.uid] == shell then Lab.byUID[state.uid] = nil end
        variable(shell, "ALifeLabSafe", false, true)
        variable(shell, "ALifeLabPose", "", true)
        variable(shell, "ALifeLabFire", "", true)
        variable(shell, "ALifeLabAction", "", true)
        variable(shell, "ALifeLabHurt", "", true)
        variable(shell, "ALifeLabSpeed", 1, true)
        variable(shell, "ALifeCustomCrouchWalk", true, true)
        Lab.states[shell] = nil
    end
    Lab.remote[shell] = nil
end

function Lab.acceptPresentation(shell, profile)
    if not Lab.enabled() or shell == nil then return false end
    if Lab.profiles[profile or ""] == nil then Lab.clear(shell); return false end
    local data = shell:getModData()
    if type(data.ProjectALifeUID) ~= "string" or data.ProjectALifeActor ~= true then return false end
    Lab.remote[shell] = { profile = profile, uid = data.ProjectALifeUID, generation = data.ProjectALifeGeneration }
    Lab.registerOwned()
    return true
end

local function identity(shell)
    if not Lab.enabled() or shell == nil or not shell:hasModData() then return nil end
    if type(instanceof) == "function" and instanceof(shell, "IsoPlayer") then return nil end
    local data = shell:getModData()
    if data.ProjectALifeActor ~= true or type(data.ProjectALifeUID) ~= "string" then return nil end
    local profile = data.ProjectALifeFactionId == Lab.factionId and data.ProjectALifeProfileId or nil
    local dyn = profile == nil and Lab.dynamic[shell] or nil
    if dyn ~= nil and dyn.uid == data.ProjectALifeUID and dyn.generation == data.ProjectALifeGeneration then
        profile = Lab.dynamicProfile[dyn.pose]
    end
    local remote = Lab.remote[shell]
    if profile == nil and remote ~= nil and remote.uid == data.ProjectALifeUID
            and remote.generation == data.ProjectALifeGeneration then profile = remote.profile end
    if Lab.profiles[profile or ""] == nil then return nil end
    return data, profile
end

Lab.handgunActions = { reload_handgun = true, reload_revolver = true, reload_revolver_loop = true,
    rack_handgun = true, rack_revolver = true, jam_handgun = true }

function Lab.actionOf(shell, id)
    local action = Lab.actions[id or ""]
    if action ~= nil and Lab.handgunActions[id] == true then
        local fix = ProjectALife.HoldFix
        local ex = ProjectALife.Experiments
        local byId = ex ~= nil and ex.enabled("rackfix2") == true
        if byId or (fix ~= nil and fix.labHandgun(shell)) then
            if fix ~= nil then fix.metrics.labActionsSkipped = fix.metrics.labActionsSkipped + 1 end
            return nil
        end
    end
    return action
end

function Lab.classOk(shell, data)
    local fix = ProjectALife.HoldFix
    local class = fix ~= nil and fix.gripOf(data) or data.ProjectALifeWeaponClass
    if class == "rifle" then return true end
    if class ~= "handgun" or data.ProjectALifeFactionId == Lab.factionId then return false end
    if Lab.dynamic[shell] == nil and Lab.remote[shell] == nil then return false end
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("stance2_handgun") == true
end

function Lab.hardSafe(shell, data)
    if shell:isDead() or shell:isOnFloor() or shell:isCrawling() or shell:getVehicle() ~= nil then return false end
    if type(shell.isKnockedDown) == "function" and shell:isKnockedDown() then return false end
    if not Lab.classOk(shell, data) then return false end
    if (tonumber(data.ProjectALifeHandsBusyUntilMs) or 0) > nowMs() then return false end
    if (tonumber(data.ProjectALifeDownedUntilMs) or 0) > nowMs() then return false end
    local hands = ProjectALife.TraversalHands
    if hands ~= nil and type(hands.held) == "function" and hands.held(shell) then return false end
    return true
end

function Lab.dwellOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("stance_dwell") == true
end

function Lab.collectIds(ids, node)
    if type(node) == "string" then
        ids[node] = true
    elseif type(node) == "table" then
        for _, value in pairs(node) do Lab.collectIds(ids, value) end
    end
end

function Lab.holdVariant(id)
    if type(id) ~= "string" or not Lab.dwellOn() then return false end
    local ids = Lab.holdIds
    if ids == nil then
        local data = ProjectALife.HoldStyleData
        if data == nil then return false end
        ids = {}
        Lab.collectIds(ids, data.aim)
        Lab.collectIds(ids, data.shot)
        Lab.holdIds = ids
    end
    return ids[id] == true
end

local function safe(shell, data)
    if not Lab.hardSafe(shell, data) then return false end
    local animations = ProjectALife.Animations
    local current = animations ~= nil and animations.current[shell] or nil
    if current ~= nil and current ~= "normal" and Lab.readyIds[current] == nil and Lab.actionOf(shell, current) == nil
            and current ~= "lab_stand" and current ~= "lab_drop" and not Lab.holdVariant(current) then return false end
    local state = string.lower(tostring(shell:getActionStateName() or ""))
    return state == "idle" or state == "pathfind" or state == "walktoward"
        or state == "walktoward-network" or state == "lunge" or state == "lunge-network"
        or state == "hitreaction" or state == "hitreaction-hit"
        or (state == "bumped" and (Lab.readyIds[current or ""] == true or Lab.holdVariant(current)
            or Lab.actionOf(shell, current) ~= nil or current == "lab_stand" or current == "lab_drop"
            or ((current == nil or current == "normal") and type(shell.getBumpType) == "function" and shell:getBumpType() == "")))
end

function Lab.softUnsafe(shell, data)
    if not Lab.hardSafe(shell, data) then return false end
    local engine = string.lower(tostring(shell:getActionStateName() or ""))
    return engine == "idle" or engine == "pathfind" or engine == "walktoward" or engine == "walktoward-network"
        or engine == "lunge" or engine == "lunge-network" or engine == "hitreaction" or engine == "hitreaction-hit"
        or engine == "bumped"
end

function Lab.softHold(shell, data, state, wasSafe, now)
    state.soft = nil
    local experiments = ProjectALife.Experiments
    if experiments == nil or experiments.enabled("stutter_hold") ~= true then state.softAt = nil; return end
    if not state.safe then
        if state.softAt == nil then
            if not wasSafe or not Lab.softUnsafe(shell, data) then return end
            state.softAt = now
        elseif now - state.softAt > Lab.softMaxMs or not Lab.softUnsafe(shell, data) then
            state.softAt, state.upright = nil, false
            return
        end
        state.upright, state.transition, state.soft = true, nil, true
        return
    end
    if state.softAt == nil then return end
    if now - state.softAt < Lab.softHoldMs then
        state.safe, state.soft = false, true
        return
    end
    state.softAt, state.upright = nil, false
    state.transition = { action = "drop", untilMs = now + Lab.transitionMs[Lab.profiles[state.profile]] }
end

function Lab.actionFor(shell, state, now)
    local engine = string.lower(tostring(shell:getActionStateName() or ""))
    local animations = ProjectALife.Animations
    local current = animations ~= nil and animations.current[shell] or nil
    local action = Lab.actionOf(shell, current)
    if engine == "hitreaction" or engine == "hitreaction-hit" or (state.hurtUntil or 0) > now then
        state.transition, state.upright = nil, false
        return "hurt"
    end
    if action ~= nil then state.transition, state.upright = nil, false; return action end
    if state.transition ~= nil then
        if now < state.transition.untilMs then return state.transition.action end
        state.transition = nil
    end
    if state.upright then return "stand" end
    if shell:getModData().ProjectALifeWeaponHeld ~= true then return "rest" end
    return ""
end

function Lab.observe(shell)
    local ok, data, profile = pcall(identity, shell)
    if not ok or data == nil then Lab.clear(shell); return false end
    local state = Lab.states[shell]
    local fromPose, upright
    if state ~= nil and (state.uid ~= data.ProjectALifeUID or state.profile ~= profile
            or state.generation ~= data.ProjectALifeGeneration) then
        if state.uid == data.ProjectALifeUID and state.generation == data.ProjectALifeGeneration and state.safe then
            upright = state.upright == true
            if not upright then fromPose = Lab.profiles[state.profile] end
        end
        local remote = Lab.remote[shell]
        Lab.clear(shell)
        if remote ~= nil and remote.uid == data.ProjectALifeUID
                and remote.generation == data.ProjectALifeGeneration then Lab.remote[shell] = remote end
        state = nil
    end
    if state == nil then
        state = { uid = data.ProjectALifeUID, generation = data.ProjectALifeGeneration, profile = profile, beat = "B", hurtBeat = "A",
            transition = { action = "drop", untilMs = nowMs() + Lab.transitionMs[Lab.profiles[profile]] } }
        Lab.states[shell] = state
        Lab.byUID[state.uid] = shell
        if upright then state.upright, state.transition = true, nil
        elseif fromPose ~= nil and fromPose ~= Lab.profiles[profile] then
            state.transition = { action = "from_" .. fromPose, untilMs = nowMs() + math.max(Lab.transitionMs[fromPose], Lab.transitionMs[Lab.profiles[profile]]) }
        end
    end
    local wasSafe = state.safe == true or state.softAt ~= nil
    local safeOk, allowed = pcall(safe, shell, data)
    state.safe = safeOk and allowed == true
    if safeOk then Lab.softHold(shell, data, state, wasSafe, nowMs()) end
    local dyn = Lab.dynamic[shell]
    if dyn ~= nil and Lab.dynamicExpired(shell, dyn, state) then return false end
    if not state.safe then state.fireUntil = nil end
    state.action = state.safe and Lab.actionFor(shell, state, nowMs()) or ""
    variable(shell, "ALifeLabSafe", state.safe)
    variable(shell, "ALifeLabPose", Lab.profiles[profile])
    variable(shell, "ALifeLabAction", state.action)
    variable(shell, "ALifeLabHurt", state.action == "hurt" and state.hurtBeat or "")
    variable(shell, "ALifeLabFire", state.safe and state.action == "" and (state.fireUntil or 0) > nowMs() and state.beat or "")
    variable(shell, "ALifeLabSpeed", Lab.profiles[profile] == "prone" and 1 or 0.8)
    variable(shell, "ALifeCustomCrouchWalk", not (ProjectALife.Experiments ~= nil and ProjectALife.Experiments.enabled("crouchwalk_vanilla") == true))
    if ProjectALife.ProneAnim ~= nil then ProjectALife.ProneAnim.note(shell, state, Lab.profiles[profile]) end
    Lab.notifyPose(shell, state)
    return state.safe
end

function Lab.dropDynamic(shell)
    Lab.dynamic[shell] = nil
    Lab.clear(shell)
end

function Lab.dynamicExpired(shell, dyn, state)
    if state.safe then
        dyn.unsafeAt = nil
        if dyn.releasing and state.upright and state.transition == nil then
            Lab.dropDynamic(shell)
            return true
        end
        return false
    end
    if state.soft == true then
        dyn.unsafeAt = nil
        if dyn.releasing and state.upright and state.transition == nil then
            Lab.dropDynamic(shell)
            return true
        end
        return false
    end
    local now = nowMs()
    dyn.unsafeAt = dyn.unsafeAt or now
    if now - dyn.unsafeAt > Lab.unsafeReleaseMs then
        Lab.dropDynamic(shell)
        return true
    end
    return false
end

function Lab.setPose(shell, pose)
    if not Lab.enabled() or shell == nil or Lab.dynamicProfile[pose or ""] == nil then return false, "off" end
    if not shell:hasModData() then return false, "no_data" end
    local data = shell:getModData()
    if data.ProjectALifeActor ~= true or type(data.ProjectALifeUID) ~= "string" then return false, "not_actor" end
    if data.ProjectALifeFactionId == Lab.factionId then return false, "lab_actor" end
    local dyn = Lab.dynamic[shell]
    if dyn == nil then dyn = {}; Lab.dynamic[shell] = dyn end
    Lab.registerOwned()
    dyn.pose, dyn.uid, dyn.generation = pose, data.ProjectALifeUID, data.ProjectALifeGeneration
    dyn.releasing, dyn.unsafeAt = nil, nil
    local state = Lab.states[shell]
    if state ~= nil and state.upright then Lab.transition(shell, "lab_drop") end
    if not Lab.observe(shell) then
        Lab.dropDynamic(shell)
        return false, "unsafe"
    end
    return true
end

function Lab.release(shell)
    local dyn = shell ~= nil and Lab.dynamic[shell] or nil
    if dyn == nil then return false end
    dyn.releasing = true
    local state = Lab.states[shell]
    if state == nil then Lab.dropDynamic(shell); return true end
    if not state.upright then Lab.transition(shell, "lab_stand") end
    return true
end

function Lab.poseOf(shell)
    local dyn = shell ~= nil and Lab.dynamic[shell] or nil
    return dyn ~= nil and dyn.pose or nil
end

function Lab.rising(shell)
    local dyn = shell ~= nil and Lab.dynamic[shell] or nil
    return dyn ~= nil and dyn.releasing == true
end

function Lab.notifyPose(shell, state)
    local key = state.profile .. ":" .. tostring(state.upright == true)
    if state.wireKey == key then return end
    state.wireKey = key
    local executor = ProjectALife.Executor
    local uid = executor ~= nil and executor.byShell ~= nil and executor.byShell[shell] or nil
    local entry = uid ~= nil and executor.executed[uid] or nil
    if entry ~= nil and entry.shell == shell and entry.generation == state.generation
            and type(executor.authorityFor) == "function" and executor.authorityFor(shell) then entry.poseDirty = true end
end

function Lab.issueRevision()
    Lab.serverRevision = Lab.serverRevision + 1
    return Lab.serverRevision
end

local function validRevision(revision)
    return type(revision) == "number" and revision == revision and revision >= 1 and revision <= 2147483647
        and revision == math.floor(revision)
end

function Lab.pendingAllowed(message, waiting)
    if not Lab.enabled() then return true end
    if message.labProfile ~= nil then
        if Lab.profiles[message.labProfile] == nil or (message.labStance ~= "low" and message.labStance ~= "stand") then return false end
        if message.labRevision ~= nil and not validRevision(message.labRevision) then return false end
    end
    if waiting ~= nil and waiting.uid == message.uid and tonumber(waiting.generation) == tonumber(message.generation)
            and Lab.profiles[waiting.labProfile or ""] ~= nil and validRevision(waiting.labRevision) then
        return Lab.profiles[message.labProfile or ""] ~= nil and validRevision(message.labRevision)
            and message.labRevision > waiting.labRevision
    end
    return true
end

function Lab.messageAllowed(shell, message)
    if not Lab.enabled() or message.labProfile == nil then return true end
    if Lab.profiles[message.labProfile] == nil then return false end
    local data = shell:getModData()
    if data.ProjectALifeUID ~= nil and (data.ProjectALifeUID ~= message.uid
            or data.ProjectALifeGeneration ~= tonumber(message.generation)) then return false end
    local seen = Lab.received[shell]
    local same = seen ~= nil and seen.uid == message.uid and seen.generation == tonumber(message.generation)
    local revision = message.labRevision
    if revision == nil then return not same end
    if not validRevision(revision) then return false end
    return not same or revision > seen.revision
end

function Lab.noteShot(shell)
    if not Lab.observe(shell) then return false end
    local state, now = Lab.states[shell], nowMs()
    if shell:getModData().ProjectALifeWeaponHeld ~= true or state.action == "draw" or state.action == "draw_reach" or state.action == "rest" then return false end
    if state.action == "reload" or state.action == "reload_loop" or state.action == "rack" or state.action == "hurt" then return false end
    if state.shotAt ~= nil and now - state.shotAt < 35 then return false end
    state.shotAt, state.fireUntil = now, now + 240
    if state.transition == nil or not Lab.dwellOn() then state.transition, state.upright = nil, false end
    state.action = ""
    state.beat = state.beat == "A" and "B" or "A"
    variable(shell, "ALifeLabAction", "")
    variable(shell, "ALifeLabFire", state.beat)
    return true
end

function Lab.onHit(shell)
    if not Lab.observe(shell) then return false end
    local state, now = Lab.states[shell], nowMs()
    if state.hitAt ~= nil and now - state.hitAt < 35 then return false end
    state.hitAt, state.hurtUntil = now, now + 240
    state.hurtBeat = state.hurtBeat == "A" and "B" or "A"
    state.transition, state.upright, state.fireUntil = nil, false, nil
    return Lab.observe(shell)
end

function Lab.transition(shell, id)
    if not Lab.observe(shell) then return false end
    local state = Lab.states[shell]
    state.upright = id == "lab_stand"
    state.hurtUntil, state.fireUntil = nil, nil
    state.transition = { action = state.upright and "rise" or "drop", untilMs = nowMs() + Lab.transitionMs[Lab.profiles[state.profile]] }
    return Lab.observe(shell)
end

function Lab.capture(shell)
    local ok, data, profile = pcall(identity, shell)
    if not ok or data == nil then return nil, nil end
    Lab.observe(shell)
    local state = Lab.states[shell]
    return profile, state ~= nil and state.upright == true and "stand" or "low"
end

function Lab.validPose(shell, profile, stance)
    if not Lab.enabled() or Lab.profiles[profile or ""] == nil or (stance ~= "low" and stance ~= "stand") then return false end
    local data = shell:getModData()
    if data.ProjectALifeFactionId == Lab.factionId and data.ProjectALifeProfileId == profile then return true end
    local dyn = Lab.dynamic[shell]
    return dyn ~= nil and Lab.dynamicProfile[dyn.pose] == profile
end

function Lab.acceptPose(shell, profile, stance, uid, generation, revision)
    if Lab.profiles[profile or ""] == nil or (stance ~= "low" and stance ~= "stand") then return false end
    local data = shell:getModData()
    if data.ProjectALifeUID ~= uid or data.ProjectALifeGeneration ~= tonumber(generation) then return false end
    if not Lab.acceptPresentation(shell, profile) then return false end
    Lab.observe(shell)
    local state = Lab.states[shell]
    if state == nil then return false end
    local upright = stance == "stand"
    if (state.upright == true) ~= upright then state.transition = nil end
    state.upright = upright
    if revision ~= nil then Lab.received[shell] = { uid = uid, generation = tonumber(generation), revision = revision } end
    Lab.observe(shell)
    return true
end

function Lab.onDead(shell)
    Lab.dynamic[shell] = nil
    Lab.clear(shell)
    Lab.received[shell] = nil
end

function Lab.onShot(event)
    if type(event) ~= "table" then return end
    local shell = Lab.byUID[event.owner or ""]
    if shell ~= nil then Lab.noteShot(shell) end
end

function Lab.install()
    if not Lab.enabled() then return false end
    if Lab.devBuild() and not Lab.catalogInstalled then
        for _, name in ipairs({ "load", "loadFromText" }) do
            local original = Catalog[name]
            Catalog[name] = function(a, b)
                local loaded, reason = original(a, b)
                if loaded ~= nil then Lab.enrich(loaded); Catalog.keepCustom(loaded, Lab.ownsId) end
                return loaded, reason
            end
        end
        if Catalog.current ~= nil then Lab.enrich(Catalog.current); Catalog.keepCustom(Catalog.current, Lab.ownsId) end
        Lab.catalogInstalled = true
    end
    local tracer = ProjectALife.Tracer
    if tracer ~= nil and Lab.tracer ~= tracer and type(tracer.subscribe) == "function" then
        tracer.subscribe(Lab.onShot)
        Lab.tracer = tracer
    end
    local animations = ProjectALife.Animations
    if animations ~= nil and Lab.animations ~= animations then
        if type(animations.registerPreset) == "function" then
            animations.registerPreset({ id = "lab_stand", label = "Animation Lab: stand up", bumpType = "ALifeLabStand", combat = true, timeoutMs = 1400, preserveWeaponLocation = true })
            animations.registerPreset({ id = "lab_drop", label = "Animation Lab: lower to stance", bumpType = "ALifeLabDrop", combat = true, timeoutMs = 1400, preserveWeaponLocation = true })
        end
        local original = animations.forget
        animations.forget = function(shell)
            Lab.clear(shell)
            return original(shell)
        end
        if type(animations.apply) == "function" then
            local apply = animations.apply
            animations.apply = function(shell, id, force, timeoutMs)
                if (id == "lab_stand" or id == "lab_drop") and identity(shell) == nil then return false, "lab_actor_required" end
                local accepted, reason = apply(shell, id, force, timeoutMs)
                if accepted and (id == "lab_stand" or id == "lab_drop") then Lab.transition(shell, id)
                elseif accepted then Lab.observe(shell) end
                return accepted, reason
            end
        end
        Lab.animations = animations
    end
    return true
end

Lab.install()
Lab.quiet = setmetatable({}, { __mode = "k" })
Lab.quietCalls = 24
Lab.gateOn = true
Lab.gateSkips = 0

function Lab.refreshGate()
    local experiments = ProjectALife.Experiments
    Lab.gateOn = experiments == nil or experiments.enabled("perf4_lab_gate") == true
end

function Lab.onUpdate(shell)
    if Lab.states[shell] == nil and Lab.remote[shell] == nil and Lab.dynamic[shell] == nil then
        local quiet, left = Lab.quiet, Lab.quiet[shell]
        if left ~= nil then
            if left > 1 then
                quiet[shell] = left - 1
                Lab.gateSkips = Lab.gateSkips + 1
                return
            end
            quiet[shell] = nil
        end
        if not Lab.enabled() then return end
        local plain = type(shell.hasModData) ~= "function" or not shell:hasModData()
        if not plain and shell:getModData().ProjectALifeFactionId == Lab.factionId then return Lab.observe(shell) end
        Lab.refreshGate()
        if Lab.gateOn == true then quiet[shell] = Lab.quietCalls end
        return
    end
    return Lab.observe(shell)
end

Lab.zombieHooked = false

function Lab.registerZombie()
    if Lab.zombieHooked == true then return true end
    if type(Events) ~= "table" or Events.OnZombieUpdate == nil then return false end
    local handlers, lab = ProjectALife.Handlers, ProjectALife.Experiments
    if handlers ~= nil and lab ~= nil and lab.enabled("perfbisect_lab_dispatch") then
        handlers.add("OnZombieUpdate", "ALifeAnimationLab", Lab.onUpdate)
    else
        Events.OnZombieUpdate.Add(Lab.onUpdate)
    end
    Lab.zombieHooked = true
    return true
end

function Lab.registerOwned()
    if Lab.zombieHooked == true then return true end
    local lab = ProjectALife.Experiments
    if lab ~= nil and lab.enabled("perf13_aifence2") == true and not Lab.devBuild() then return false end
    return Lab.registerZombie()
end

function Lab.active(shell)
    return Lab.states[shell] ~= nil or Lab.remote[shell] ~= nil or Lab.dynamic[shell] ~= nil
end

function Lab.needsZombieHook()
    local lab = ProjectALife.Experiments
    if lab == nil or not lab.enabled("perfb_zombie_handlers") then return true end
    if lab.enabled("perfe_lab_lazy") then return false end
    return Lab.devBuild()
end

function Lab.watch(shell)
    if Lab.zombieHooked == true or shell == nil or type(shell.getModData) ~= "function" then return false end
    local lab = ProjectALife.Experiments
    if lab == nil or not lab.enabled("perfe_lab_lazy") or not Lab.devBuild() or not Lab.enabled() then return false end
    local data = shell:getModData()
    if type(data) ~= "table" or data.ProjectALifeFactionId ~= Lab.factionId then return false end
    return Lab.registerZombie()
end

function Lab.hookCheck()
    if Lab.needsZombieHook() then return Lab.registerZombie() end
    return false
end

if type(Events) == "table" then
    Lab.hookCheck()
    if Events.OnZombieDead ~= nil then Events.OnZombieDead.Add(Lab.onDead) end
    if Events.OnHitZombie ~= nil then Events.OnHitZombie.Add(Lab.onHit) end
    if Events.OnGameBoot ~= nil then Events.OnGameBoot.Add(Lab.install) end
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(Lab.install) end
    if Events.OnGameBoot ~= nil then Events.OnGameBoot.Add(Lab.hookCheck) end
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(Lab.hookCheck) end
end

return Lab
