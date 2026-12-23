require "ProjectALife/Talk/ALifeTalkGestureRows"
require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Core/ALifeLeakSweep"

ProjectALife = ProjectALife or {}

local Gesture = {
    plans = setmetatable({}, { __mode = "k" }),
    lastAtMs = setmetatable({}, { __mode = "k" }),
    metrics = { planned = 0, fired = 0, refused = 0, skippedChance = 0, skippedArmed = 0, skippedFit = 0 },
}
ProjectALife.TalkGesture = Gesture
if ProjectALife.LeakSweep ~= nil and ProjectALife.Experiments ~= nil and type(ProjectALife.Experiments.enabled) == "function"
        and ProjectALife.Experiments.enabled("audfix_a17_sweep") then
    ProjectALife.LeakSweep.add(Gesture, "plans")
    ProjectALife.LeakSweep.add(Gesture, "lastAtMs")
end

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

local function roll(maximum)
    if type(ZombRand) == "function" then return ZombRand(maximum) end
    return 0
end

function Gesture.enabled()
    local gate = ProjectALife.FeatureGate
    if gate == nil or type(gate.flag) ~= "function" then return true end
    return gate.flag("Talk_Gestures", true)
end

function Gesture.rows()
    return ProjectALife.TalkGestureRows
end

function Gesture.lineMs(text)
    local timing = Gesture.rows().timing
    local length = #tostring(text or "")
    return math.max(timing.minLineMs, math.min(timing.maxLineMs, length * timing.msPerChar))
end

function Gesture.padded(text)
    local lowered = string.lower(tostring(text or ""))
    return lowered, " " .. string.gsub(lowered, "[^%a']+", " ") .. " "
end

function Gesture.moodOf(text, event, stance)
    local rows = Gesture.rows()
    local lowered, padded = Gesture.padded(text)
    local _, bangs = string.gsub(lowered, "!", "")
    local _, questions = string.gsub(lowered, "%?", "")
    local plain = tostring(text or "")
    local shouted = #plain >= 6 and string.find(plain, "%l") == nil and string.find(plain, "%u") ~= nil
    local eventMood = event ~= nil and rows.events[event] or nil
    for _, cue in ipairs(rows.cues) do
        for _, word in ipairs(cue.words) do
            if string.find(padded, " " .. word .. " ", 1, true) ~= nil then return cue.mood end
        end
    end
    if eventMood ~= nil then return eventMood end
    if shouted or bangs >= 2 then return stance == "hostile" and "angry" or "emphatic" end
    if questions > 0 then return "question" end
    if string.find(lowered, "%.%.%.") ~= nil then return "nervous" end
    local stanceMood = stance ~= nil and rows.stances[stance] or nil
    if stanceMood ~= nil then return stanceMood end
    if bangs >= 1 then return "emphatic" end
    return "neutral"
end

function Gesture.poolOf(mood)
    local extra = ProjectALife.TalkAnim
    if extra ~= nil then
        local merged = extra.pool(mood)
        if merged ~= nil then return merged end
    end
    return Gesture.rows().pools[mood]
end

function Gesture.pick(mood, armed, value)
    local pool = Gesture.poolOf(mood)
    if pool == nil then return nil end
    local total = 0
    for _, entry in ipairs(pool) do
        if armed ~= true or entry.armed == true then total = total + entry.weight end
    end
    if total <= 0 then return nil end
    local point = value % total
    for _, entry in ipairs(pool) do
        if armed ~= true or entry.armed == true then
            if point < entry.weight then return entry.id end
            point = point - entry.weight
        end
    end
    return nil
end

function Gesture.plan(text, mood, armed, rolls)
    local rows = Gesture.rows()
    local timing = rows.timing
    local plain = tostring(text or "")
    if #plain <= rows.shortLineChars and mood == "neutral" then return {} end
    local chance = rows.chance[mood] or 0
    if (rolls.chance or 0) % 100 >= chance then return {} end
    local length = Gesture.lineMs(plain)
    local steps = {}
    local at = math.max(timing.leadMinMs, math.floor(length * timing.leadFraction))
    local beats = 1
    if length >= timing.beatGapMs * 1.6 then beats = math.min(timing.maxBeats, 1 + math.floor(length / (timing.beatGapMs * 1.6))) end
    local previous = nil
    for index = 1, beats do
        local id = Gesture.pick(mood, armed, (rolls.pick or 0) + index * 7)
        if id == previous then id = Gesture.pick(mood, armed, (rolls.pick or 0) + index * 7 + 1) end
        if id ~= nil and at <= length then steps[#steps + 1] = { atMs = at, id = id }; previous = id end
        at = at + timing.beatGapMs
    end
    return steps
end

function Gesture.armedOf(shell)
    if type(shell.getPrimaryHandItem) ~= "function" then return false end
    local ok, held = pcall(shell.getPrimaryHandItem, shell)
    return ok and held ~= nil
end

function Gesture.targetOk(target)
    return type(instanceof) == "function" and instanceof(target, "IsoPlayer")
end

function Gesture.stanceOf(shell, target)
    local relations, registry, speech = ProjectALife.Relations, ProjectALife.ActorRegistry, ProjectALife.Speech
    if relations == nil or registry == nil or type(relations.playerStance) ~= "function"
            or type(registry.read) ~= "function" or type(speech.variable) ~= "function" then return nil end
    local uid = speech.variable(shell, "ALifeUID")
    local record = uid ~= nil and registry.read(uid) or nil
    if record == nil then return nil end
    local ok, stance = pcall(relations.playerStance, record, target)
    if ok then return stance end
    return nil
end

function Gesture.onLine(shell, text, target, options)
    local speech = ProjectALife.Speech
    if shell == nil or speech == nil or not Gesture.targetOk(target) then return false end
    local clientOnly = type(isClient) == "function" and isClient() and not (type(isServer) == "function" and isServer())
    if clientOnly then return false end
    options = type(options) == "table" and options or {}
    local stance = options.stance or Gesture.stanceOf(shell, target)
    local mood = Gesture.moodOf(text, options.event, stance)
    local armed = Gesture.armedOf(shell)
    local steps = Gesture.plan(text, mood, armed, { chance = roll(100), pick = roll(1000) })
    if #steps == 0 then
        Gesture.metrics.skippedChance = Gesture.metrics.skippedChance + 1
        return false
    end
    local now = nowMs()
    for _, step in ipairs(steps) do step.atMs = now + step.atMs end
    Gesture.plans[shell] = { steps = steps, target = target, mood = mood }
    Gesture.metrics.planned = Gesture.metrics.planned + 1
    return true
end

function Gesture.fit(shell, target, now)
    local speech = ProjectALife.Speech
    local timing = Gesture.rows().timing
    if now - (Gesture.lastAtMs[shell] or -1e12) < timing.cooldownMs then return false end
    local ok, mounted = pcall(function() return shell.getVehicle ~= nil and shell:getVehicle() ~= nil end)
    if ok and mounted == true then return false end
    return speech.gestureFit(shell, target, now) == true
end

function Gesture.tick(shell, now)
    local plan = Gesture.plans[shell]
    if plan == nil then return false end
    local step = plan.steps[1]
    if step == nil then Gesture.plans[shell] = nil; return false end
    if now < step.atMs then return false end
    local speech = ProjectALife.Speech
    if now - step.atMs > Gesture.rows().timing.beatGapMs then
        table.remove(plan.steps, 1)
        Gesture.metrics.refused = Gesture.metrics.refused + 1
        return false
    end
    if not Gesture.fit(shell, plan.target, now) then return false end
    table.remove(plan.steps, 1)
    local armed = Gesture.armedOf(shell)
    local pool = Gesture.poolOf(plan.mood)
    local allowed = armed ~= true
    for _, entry in ipairs(pool or {}) do
        if entry.id == step.id and entry.armed == true then allowed = true end
    end
    if not allowed then
        Gesture.metrics.skippedArmed = Gesture.metrics.skippedArmed + 1
        return false
    end
    local animations = ProjectALife.Animations
    if animations == nil or type(animations.apply) ~= "function" then return false end
    local extra = ProjectALife.TalkAnim
    if extra ~= nil and not extra.beatFits(shell, step.id) then
        Gesture.metrics.skippedFit = Gesture.metrics.skippedFit + 1
        return false
    end
    Gesture.lastAtMs[shell] = now
    if speech.gestureAtMs ~= nil then speech.gestureAtMs[shell] = now end
    local applied = animations.apply(shell, step.id) == true
    if applied then
        Gesture.metrics.fired = Gesture.metrics.fired + 1
        if extra ~= nil then extra.started(shell, step.id) end
    end
    return applied
end

function Gesture.pending(shell)
    return Gesture.plans[shell] ~= nil
end

function Gesture.cancel(shell)
    Gesture.plans[shell] = nil
end
