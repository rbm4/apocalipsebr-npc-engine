require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Bravery = {
    rows = { allies = "bravery_allies", early = "bravery_early", shatter = "bravery_shatter", fire = "bravery_fire" },
    data = {
        earlyDays = 14,
        lastDay = 30,
        radius = 14,
        viewRadius = 10,
        levelTolerance = 3,
        perAlly = 0.16,
        cap = 0.48,
        sameGroupWeight = 1,
        friendlyWeight = 0.6,
        riseRate = 0.25,
        decayRate = 0.08,
        cacheMs = 1000,
        levelPerBonus = 1,
        scorePerBonus = 1,
        earlyShift = 0.12,
        earlyScoreScale = 0.8,
        minScale = 0.3,
        maxScale = 2,
        outnumberRatio = 6,
        pointBlank = 2,
        standMinAllies = 1,
        shatterRadius = 22,
        shatterSame = 0.45,
        shatterFriendly = 0.25,
        shatterDistanceShare = 0.4,
        shatterCap = 1,
        breakAt = 0.4,
        recoverAt = 0.15,
        recoveryPerSec = 0.012,
        leaderResist = 0.5,
        rallyScale = 3,
        cascade = 0.15,
        levelPerShatter = 1,
        scorePerShatter = 1.5,
        shatterEarlyOnly = true,
        exemptClasses = { police = true, military = true },
        exemptCacheMs = 30000,
        freezeToFire = 70,
        coverToFire = 40,
        earlyFire = 20,
        freezeMs = 600,
    },
    states = {},
    counted = {},
    posRows = {},
    posCount = 0,
    metrics = { fought = 0, shattered = 0, shatterDeaths = 0, allyBonus = 0, earlyPop = 0, earlyAsked = 0, rallied = 0,
        panicThrough = 0 },
}
ProjectALife.Bravery = Bravery

function Bravery.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Bravery.anyOn()
    local rows = Bravery.rows
    return Bravery.on(rows.allies) or Bravery.on(rows.early) or Bravery.on(rows.shatter) or Bravery.on(rows.fire)
end

function Bravery.count(name, amount)
    local fear = ProjectALife.ModuleFear
    local metrics = fear ~= nil and type(fear.metrics) == "table" and fear.metrics or Bravery.metrics
    metrics[name] = (tonumber(metrics[name]) or 0) + (tonumber(amount) or 1)
end

function Bravery.reset()
    Bravery.states = {}
    Bravery.counted = {}
    Bravery.posRows, Bravery.posCount = {}, 0
    Bravery.metrics = { fought = 0, shattered = 0, shatterDeaths = 0, allyBonus = 0, earlyPop = 0, earlyAsked = 0,
        rallied = 0, panicThrough = 0 }
end

function Bravery.forget(uid)
    if uid == nil then return end
    if Bravery.posRows[uid] ~= nil then
        Bravery.posRows[uid] = nil
        Bravery.posCount = Bravery.posCount - 1
    end
    Bravery.states[uid] = nil
    Bravery.counted[uid] = nil
end

function Bravery.configure(options)
    options = type(options) == "table" and options or {}
    local data = Bravery.data
    for key, value in pairs(options) do
        if type(data[key]) == "number" and tonumber(value) ~= nil then data[key] = tonumber(value) end
        if type(data[key]) == "boolean" and type(value) == "boolean" then data[key] = value end
    end
    return data
end

function Bravery.hash(text)
    text = tostring(text or "")
    local value = 0
    for index = 1, #text do value = (value * 31 + string.byte(text, index)) % 2147483647 end
    return value
end

function Bravery.memoryOf(actor)
    if type(actor) == "table" and type(actor.memory) == "table" then return actor.memory end
    return {}
end

function Bravery.worldDay()
    if type(getGameTime) ~= "function" then return nil end
    local clock = getGameTime()
    if clock == nil or type(clock.getWorldAgeHours) ~= "function" then return nil end
    local hours = tonumber(clock:getWorldAgeHours())
    if hours == nil then return nil end
    return hours / 24
end

function Bravery.bornDay(actor)
    local memory = Bravery.memoryOf(actor)
    local day = tonumber(memory.bornDay)
    if day == nil then day = tonumber(memory.loadoutDay) end
    return day
end

function Bravery.early(actor)
    if type(actor) ~= "table" then return false end
    local born = Bravery.bornDay(actor)
    if born == nil or born >= Bravery.data.earlyDays then return false end
    local today = Bravery.worldDay()
    if today ~= nil and today >= Bravery.data.lastDay then return false end
    return true
end

function Bravery.stateOf(uid)
    local state = Bravery.states[uid]
    if state == nil then
        state = { bonus = 0, bonusAtMs = nil, alliesAtMs = -1e12, allyWeight = 0, allyCount = 0, allyNear = 0,
            leaderNear = false, shatter = 0, shatterAtMs = 0, broken = false, exempt = false, exemptAtMs = nil }
        Bravery.states[uid] = state
    end
    return state
end

function Bravery.xyz(body)
    return body:getX(), body:getY(), body:getZ()
end

function Bravery.position(body)
    if body == nil or type(body.getX) ~= "function" then return nil end
    local ok, x, y, z = pcall(Bravery.xyz, body)
    if ok and type(x) == "number" and type(y) == "number" then return x, y, tonumber(z) or 0 end
    return nil
end

function Bravery.positionAt(uid, body, stamp)
    if stamp == nil then return Bravery.position(body) end
    local row = Bravery.posRows[uid]
    if row ~= nil and row.stamp == stamp and row.body == body then
        if row.x == nil then return nil end
        return row.x, row.y, row.z
    end
    local x, y, z = Bravery.position(body)
    if row == nil then
        if Bravery.posCount >= 128 then Bravery.posRows, Bravery.posCount = {}, 0 end
        row = {}
        Bravery.posRows[uid] = row
        Bravery.posCount = Bravery.posCount + 1
    end
    row.stamp, row.body, row.x, row.y, row.z = stamp, body, x, y, z
    return x, y, z
end

function Bravery.frameStamp()
    if not Bravery.on("perf3_bravery_pos") then return nil end
    local handlers = ProjectALife.Handlers
    return handlers ~= nil and handlers.frameMs or nil
end

function Bravery.peek(uid)
    local registry = ProjectALife.ActorRegistry
    if registry == nil then return nil end
    if type(registry.peek) == "function" then return registry.peek(uid) end
    if type(registry.read) == "function" then return registry.read(uid) end
    return nil
end

function Bravery.exempt(actor, now)
    if type(actor) ~= "table" or actor.uid == nil then return false end
    local state = Bravery.stateOf(actor.uid)
    now = tonumber(now) or 0
    if state.exemptAtMs ~= nil and now >= state.exemptAtMs and now - state.exemptAtMs < Bravery.data.exemptCacheMs then
        return state.exempt
    end
    local exempt = false
    local fear = ProjectALife.ModuleFear
    if fear ~= nil and type(fear.memberClass) == "function" then
        local ok, class = pcall(fear.memberClass, actor)
        if ok and type(class) == "string" and Bravery.data.exemptClasses[class] == true then exempt = true end
    end
    if not exempt then
        local rules = ProjectALife.ModuleRules
        if rules ~= nil and type(rules.military) == "function" then
            local ok, military = pcall(rules.military, actor)
            if ok and military == true then exempt = true end
        end
    end
    state.exempt, state.exemptAtMs = exempt, now
    return exempt
end

function Bravery.mateWeight(actor, other)
    local data = Bravery.data
    local own, theirs = Bravery.memoryOf(actor), Bravery.memoryOf(other)
    if own.groupId ~= nil and own.groupId == theirs.groupId then return data.sameGroupWeight, true end
    local relations = ProjectALife.Relations
    if relations ~= nil then
        if type(relations.status) == "function" then
            local ok, status = pcall(relations.status, actor, other)
            if ok and status == "friendly" then return data.friendlyWeight, false end
        end
        if type(relations.sameSide) == "function" then
            local ok, same = pcall(relations.sameSide, actor, other)
            if ok and same == true then return data.friendlyWeight, false end
        end
    end
    return 0, false
end

function Bravery.gather(actor, shell, radius)
    local result = { weight = 0, count = 0, near = 0, leader = false }
    local watchdog = ProjectALife.Watchdog
    if watchdog == nil or type(watchdog.bindings) ~= "table" then return result end
    local stamp = Bravery.frameStamp()
    local sx, sy, sz = Bravery.positionAt(actor.uid, shell, stamp)
    if sx == nil then return result end
    local data = Bravery.data
    local reach2, view2 = radius * radius, data.viewRadius * data.viewRadius
    for uid, binding in pairs(watchdog.bindings) do
        if uid ~= actor.uid and type(binding) == "table" and binding.shell ~= nil then
            local ox, oy, oz = Bravery.positionAt(uid, binding.shell, stamp)
            if ox ~= nil and math.abs(oz - sz) < data.levelTolerance then
                local d2 = (ox - sx) ^ 2 + (oy - sy) ^ 2
                if d2 <= reach2 then
                    local other = Bravery.peek(uid)
                    if type(other) == "table" and other.lifecycle ~= "dead" then
                        local weight, same = Bravery.mateWeight(actor, other)
                        local mate = Bravery.states[uid]
                        if mate ~= nil and mate.broken == true then weight = 0 end
                        if weight > 0 then
                            result.weight = result.weight + weight
                            result.count = result.count + 1
                            if d2 <= view2 then result.near = result.near + 1 end
                            if same and Bravery.memoryOf(other).groupRole == "leader" then result.leader = true end
                        end
                    end
                end
            end
        end
    end
    return result
end

function Bravery.refresh(actor, shell, now)
    local state = Bravery.stateOf(actor.uid)
    if shell == nil then return state end
    now = tonumber(now) or 0
    local data = Bravery.data
    if now >= state.alliesAtMs and now - state.alliesAtMs < data.cacheMs then return state end
    local found = Bravery.gather(actor, shell, data.radius)
    local target = math.min(data.cap, data.perAlly * found.weight)
    local span = 0
    if state.bonusAtMs ~= nil and now > state.bonusAtMs then span = math.min(10, (now - state.bonusAtMs) / 1000) end
    if target > state.bonus then
        state.bonus = math.min(target, state.bonus + data.riseRate * span)
    else
        state.bonus = math.max(target, state.bonus - data.decayRate * span)
    end
    state.bonusAtMs, state.alliesAtMs = now, now
    state.allyWeight, state.allyCount, state.allyNear, state.leaderNear = found.weight, found.count, found.near, found.leader
    return state
end

function Bravery.decay(state, now)
    if state.shatter <= 0 then return 0 end
    local data = Bravery.data
    local span = math.max(0, (tonumber(now) or 0) - state.shatterAtMs) / 1000
    local rate = data.recoveryPerSec
    if state.leaderNear == true then rate = rate * data.rallyScale end
    local value = state.shatter - rate * span
    if value < 0 then value = 0 end
    state.shatter, state.shatterAtMs = value, tonumber(now) or state.shatterAtMs
    return value
end

function Bravery.shatterOf(actor, now)
    if not Bravery.on(Bravery.rows.shatter) then return 0 end
    local state = Bravery.states[actor.uid]
    if state == nil or state.shatter <= 0 then return 0 end
    if Bravery.exempt(actor, now) then return 0 end
    return Bravery.decay(state, now)
end

function Bravery.broken(actor, shell, now)
    if type(actor) ~= "table" or actor.uid == nil then return false end
    local state = Bravery.states[actor.uid]
    if state == nil or (state.shatter <= 0 and state.broken ~= true) then return false end
    if not Bravery.on(Bravery.rows.shatter) then return false end
    if Bravery.exempt(actor, now) then
        state.shatter, state.broken = 0, false
        return false
    end
    Bravery.refresh(actor, shell, now)
    local value = Bravery.decay(state, now)
    if state.broken == true then
        if value < Bravery.data.recoverAt then
            state.broken = false
            if state.leaderNear == true then Bravery.count("rallied") end
        end
    elseif value >= Bravery.data.breakAt then
        state.broken = true
        Bravery.count("shattered")
    end
    return state.broken == true
end

function Bravery.allyBonus(actor, shell, now)
    if not Bravery.on(Bravery.rows.allies) or not Bravery.early(actor) then return 0 end
    local state = Bravery.refresh(actor, shell, now)
    return state.bonus
end

function Bravery.applies(actor)
    if Bravery.early(actor) then return true end
    return Bravery.data.shatterEarlyOnly ~= true and Bravery.bornDay(actor) ~= nil
end

function Bravery.levelShift(actor, shell, now)
    if type(actor) ~= "table" or actor.uid == nil then return 0 end
    local data = Bravery.data
    local shift = 0
    if Bravery.early(actor) then
        if Bravery.on(Bravery.rows.allies) then
            shift = shift - Bravery.allyBonus(actor, shell, now) * data.levelPerBonus
        end
        if Bravery.on(Bravery.rows.early) then shift = shift - data.earlyShift end
    end
    if Bravery.on(Bravery.rows.shatter) then
        shift = shift + Bravery.shatterOf(actor, now) * data.levelPerShatter
    end
    return shift
end

function Bravery.courageScale(actor, shell, now, crowd)
    if type(actor) ~= "table" or actor.uid == nil then return 1 end
    local data = Bravery.data
    local scale = 1
    if Bravery.early(actor) then
        if Bravery.on(Bravery.rows.allies) then
            local bonus = Bravery.allyBonus(actor, shell, now)
            local state = Bravery.stateOf(actor.uid)
            if tonumber(crowd) ~= nil and crowd >= data.outnumberRatio * (1 + state.allyCount) then bonus = 0 end
            if bonus > 0.01 then Bravery.count("allyBonus") end
            scale = scale - bonus * data.scorePerBonus
        end
        if Bravery.on(Bravery.rows.early) then scale = scale * data.earlyScoreScale end
    end
    if Bravery.on(Bravery.rows.shatter) then
        scale = scale + Bravery.shatterOf(actor, now) * data.scorePerShatter
    end
    if scale < data.minScale then scale = data.minScale elseif scale > data.maxScale then scale = data.maxScale end
    return scale
end

function Bravery.armed(shell)
    local survival = ProjectALife.Survival
    if survival == nil or type(survival.hasFirearm) ~= "function" then return false end
    local ok, armed = pcall(survival.hasFirearm, shell)
    return ok and armed == true
end

function Bravery.stands(actor, shell, now)
    if not Bravery.on(Bravery.rows.early) or type(actor) ~= "table" or actor.uid == nil then return false end
    if not Bravery.early(actor) then return false end
    local data = Bravery.data
    local state = Bravery.refresh(actor, shell, now)
    if state.allyNear < data.standMinAllies then return false end
    if Bravery.broken(actor, shell, now) then return false end
    if not Bravery.armed(shell) then return false end
    local fear = ProjectALife.ModuleFear
    if fear == nil or type(fear.scan) ~= "function" then return false end
    local scan = fear.scan(actor, shell, now)
    if scan.count >= data.outnumberRatio * (1 + state.allyCount) then return false end
    if scan.nearest ~= nil and scan.nearest <= data.pointBlank then return false end
    return true
end

function Bravery.noteAsk(actor)
    if type(actor) ~= "table" or actor.uid == nil or not Bravery.anyOn() or not Bravery.early(actor) then return false end
    Bravery.count("earlyAsked")
    if Bravery.counted[actor.uid] ~= true then
        Bravery.counted[actor.uid] = true
        Bravery.count("earlyPop")
    end
    return true
end

function Bravery.hit(actor, amount, now)
    local state = Bravery.stateOf(actor.uid)
    local data = Bravery.data
    if Bravery.memoryOf(actor).groupRole == "leader" then amount = amount * data.leaderResist end
    local value = Bravery.decay(state, now) + amount
    if value > data.shatterCap then value = data.shatterCap end
    state.shatter, state.shatterAtMs = value, now
    state.bonus, state.bonusAtMs = 0, now
    if state.broken ~= true and value >= data.breakAt then
        state.broken = true
        Bravery.count("shattered")
        return true
    end
    return false
end

function Bravery.mates(deadActor, x, y, z, radius)
    local list = {}
    local watchdog = ProjectALife.Watchdog
    if watchdog == nil or type(watchdog.bindings) ~= "table" then return list end
    local data = Bravery.data
    local reach2 = radius * radius
    for uid, binding in pairs(watchdog.bindings) do
        if uid ~= deadActor.uid and type(binding) == "table" and binding.shell ~= nil then
            local ox, oy, oz = Bravery.position(binding.shell)
            if ox ~= nil and math.abs(oz - z) < data.levelTolerance then
                local d2 = (ox - x) ^ 2 + (oy - y) ^ 2
                if d2 <= reach2 then
                    local other = Bravery.peek(uid)
                    if type(other) == "table" and other.lifecycle ~= "dead" then
                        local weight, same = Bravery.mateWeight(other, deadActor)
                        if weight > 0 then
                            list[#list + 1] = { record = other, same = same, distance = math.sqrt(d2) }
                        end
                    end
                end
            end
        end
    end
    return list
end

function Bravery.noteDeath(deadActor, position, now)
    if not Bravery.on(Bravery.rows.shatter) then return 0 end
    if type(deadActor) ~= "table" or type(position) ~= "table" then return 0 end
    local x, y = tonumber(position.x), tonumber(position.y)
    if x == nil or y == nil then return 0 end
    local data = Bravery.data
    now = tonumber(now) or 0
    local mates = Bravery.mates(deadActor, x, y, tonumber(position.z) or 0, data.shatterRadius)
    local hit, broke = 0, {}
    Bravery.count("shatterDeaths")
    for index = 1, #mates do
        local row = mates[index]
        local witness = row.record
        if Bravery.applies(witness) and not Bravery.exempt(witness, now) then
            local base = row.same and data.shatterSame or data.shatterFriendly
            local drop = base * (1 - data.shatterDistanceShare * math.min(1, row.distance / data.shatterRadius))
            hit = hit + 1
            if Bravery.hit(witness, drop, now) then broke[#broke + 1] = witness end
        end
    end
    for index = 1, #broke do
        local fallen = broke[index]
        local px, py, pz = x, y, tonumber(position.z) or 0
        local fx, fy, fz = Bravery.position(Bravery.shellOf(fallen.uid))
        if fx ~= nil then px, py, pz = fx, fy, fz end
        local others = Bravery.mates(fallen, px, py, pz, data.shatterRadius)
        for other = 1, #others do
            local witness = others[other].record
            if Bravery.applies(witness) and not Bravery.exempt(witness, now) then
                Bravery.hit(witness, data.cascade, now)
            end
        end
    end
    return hit
end

function Bravery.shellOf(uid)
    local watchdog = ProjectALife.Watchdog
    local binding = watchdog ~= nil and type(watchdog.bindings) == "table" and watchdog.bindings[uid] or nil
    return type(binding) == "table" and binding.shell or nil
end

function Bravery.panicRoll(actor, shell, roll, now)
    if roll == "fire" or not Bravery.on(Bravery.rows.fire) or type(actor) ~= "table" then return roll end
    if not Bravery.armed(shell) or Bravery.broken(actor, shell, now) then return roll end
    local data = Bravery.data
    local percent = roll == "freeze" and data.freezeToFire or data.coverToFire
    if Bravery.early(actor) then percent = percent + data.earlyFire end
    if Bravery.hash(tostring(actor.uid) .. "|panic") % 100 < percent then
        Bravery.count("panicThrough")
        return "fire"
    end
    return roll
end

function Bravery.freezeMs(actor, shell, base)
    if not Bravery.on(Bravery.rows.fire) or not Bravery.armed(shell) then return base end
    return math.min(base, Bravery.data.freezeMs)
end

return Bravery
