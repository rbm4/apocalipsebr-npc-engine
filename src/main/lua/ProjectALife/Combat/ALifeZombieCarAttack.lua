require "ProjectALife/Compat/ALifeFeatureGate"

ProjectALife = ProjectALife or {}

local Attack = {
    settings = {
        speedKmh = 8,
        contactTiles = 3.2,
        attackerCap = 8,
        poseGapMs = 1700,
        landMs = 760,
        releaseMs = 1500,
        memoryMs = 2500,
        logGapMs = 10000,
        optionMs = 2000,
        carCacheMs = 600,
        doorFloor = 30,
        surround = 3,
        defaultTiles = 6,
        defaultDamage = 2,
        focusMs = 4000,
        banMs = 8000,
        reachCacheMs = 1000,
    },
    cars = {},
    strikes = setmetatable({}, { __mode = "k" }),
    carCache = setmetatable({}, { __mode = "k" }),
    focus = setmetatable({}, { __mode = "k" }),
    bans = setmetatable({}, { __mode = "k" }),
    banCount = 0,
    releaseMetrics = { released = 0, timedOut = 0, unreachable = 0, skipped = 0, progress = 0 },
    live = 0,
    optionAt = -1e12,
    optionOn = true,
    optionTiles = 6,
    optionDamage = 2,
    metrics = { engaged = 0, strikes = 0, landed = 0, capped = 0, fast = 0, damage = 0, windows = 0, doors = 0 },
}
ProjectALife.ZombieCarAttack = Attack

function Attack.reset()
    Attack.cars = {}
    Attack.strikes = setmetatable({}, { __mode = "k" })
    Attack.carCache = setmetatable({}, { __mode = "k" })
    Attack.live = 0
    Attack.focus = setmetatable({}, { __mode = "k" })
    Attack.bans = setmetatable({}, { __mode = "k" })
    Attack.banCount = 0
    Attack.releaseMetrics = { released = 0, timedOut = 0, unreachable = 0, skipped = 0, progress = 0 }
    Attack.optionAt = -1e12
    Attack.metrics ={ engaged = 0, strikes = 0, landed = 0, capped = 0, fast = 0, damage = 0, windows = 0, doors = 0 }
end

function Attack.nowMs()
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Attack.sandbox(key)
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    if type(vars) ~= "table" then return nil end
    return vars[key]
end

function Attack.refreshOptions(now)
    if now >= Attack.optionAt and now - Attack.optionAt < Attack.settings.optionMs then return end
    Attack.optionAt = now
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.flag) == "function" and type(gate.number) == "function" then
        Attack.optionOn = ProjectALife.FeatureGate.flag("Zombies_AttackCars", true)
        Attack.optionTiles = ProjectALife.FeatureGate.number("Zombies_CarAttackTiles", 6, 2, 12)
        Attack.optionDamage = ProjectALife.FeatureGate.number("Zombies_CarDamagePerSecond", 2, 0, 20)
        return
    end
    local on =Attack.sandbox("Zombies_AttackCars")
    if on == nil then Attack.optionOn = true else Attack.optionOn = on == true end
    local tiles = tonumber(Attack.sandbox("Zombies_CarAttackTiles"))
    if tiles == nil or tiles ~= tiles then tiles = Attack.settings.defaultTiles end
    Attack.optionTiles = math.max(2, math.min(12, tiles))
    local damage = tonumber(Attack.sandbox("Zombies_CarDamagePerSecond"))
    if damage == nil or damage ~= damage then damage = Attack.settings.defaultDamage end
    Attack.optionDamage = math.max(0, math.min(20, damage))
end

function Attack.enabled(now)
    Attack.refreshOptions(now)
    return Attack.optionOn == true
end

function Attack.carOf(actor, now)
    local cached = Attack.carCache[actor]
    if cached ~= nil and now >= cached.at and now - cached.at < Attack.settings.carCacheMs then
        return cached.car, cached.member
    end
    local car, member = nil, nil
    local demo, guard = ProjectALife.DrivingDemo, ProjectALife.DrivingProtection
    if demo ~= nil and type(demo.member) == "function" then
        local ok, found = pcall(demo.member, actor)
        if ok and type(found) == "table" and found.npc == actor then
            local seatedOk, seated = true, true
            if guard ~= nil and type(guard.seated) == "function" then seatedOk, seated = pcall(guard.seated, found) end
            if seatedOk and seated == true then car, member = found.vehicle, found end
        end
    end
    if car == nil and type(actor.getVehicle) == "function" then
        local ok, found = pcall(actor.getVehicle, actor)
        if ok then car = found end
    end
    local row = cached
    if row == nil then row = {}; Attack.carCache[actor] = row end
    row.car, row.member, row.at = car, member, now
    return car, member
end

function Attack.speed(car)
    if type(car.getCurrentSpeedKmHour) ~= "function" then return 0 end
    local ok, speed = pcall(car.getCurrentSpeedKmHour, car)
    speed = ok and tonumber(speed) or 0
    if speed ~= speed then return 0 end
    return math.abs(speed)
end

function Attack.carId(car)
    local ok, id = pcall(car.getId, car)
    if ok and id ~= nil then return id end
    return tostring(car)
end

function Attack.record(car, now)
    local id = Attack.carId(car)
    local rec = Attack.cars[id]
    if rec == nil then
        rec = { id = id, seen = {}, held = {}, near = 0, attackers = 0, pruneAt = now, logAt = -1e12, carry = 0 }
        Attack.cars[id] = rec
    end
    if now >= rec.pruneAt + 500 or now < rec.pruneAt then
        rec.pruneAt = now
        local memory = Attack.settings.memoryMs
        local near, held = 0, 0
        for body, stamp in pairs(rec.seen) do
            if now < stamp or now - stamp > memory then rec.seen[body] = nil else near = near + 1 end
        end
        for body, stamp in pairs(rec.held) do
            if now < stamp or now - stamp > memory then rec.held[body] = nil else held = held + 1 end
        end
        rec.near, rec.attackers = near, held
    end
    return rec
end

function Attack.logNear(rec, now)
    if rec.near <= 0 or (now >= rec.logAt and now - rec.logAt < Attack.settings.logGapMs) then return end
    rec.logAt = now
    print("[ALIFE-CARS] ANOMALY zombies_at_car car=" .. tostring(rec.id) .. " count=" .. tostring(rec.near))
end

function Attack.engage(zombie, actor, now)
    if not Attack.enabled(now) then return false end
    local car, member = Attack.carOf(actor, now)
    if car == nil then return false end
    local strike = Attack.strikes[zombie]
    if strike ~= nil then return "hold", car end
    local cx, cy = car:getX(), car:getY()
    local dx, dy = zombie:getX() - cx, zombie:getY() - cy
    local flat = dx * dx + dy * dy
    local tiles = Attack.optionTiles
    if flat > tiles * tiles then return false end
    if Attack.speed(car) >= Attack.settings.speedKmh then
        Attack.metrics.fast = Attack.metrics.fast + 1
        return false
    end
    local rec = Attack.record(car, now)
    if rec.seen[zombie] == nil then
        Attack.metrics.engaged = Attack.metrics.engaged + 1
        rec.near = rec.near + 1
    end
    rec.seen[zombie] = now
    Attack.logNear(rec, now)
    local contact = math.min(Attack.settings.contactTiles, tiles)
    if flat > contact * contact then return false end
    if rec.held[zombie] == nil and rec.attackers >= Attack.settings.attackerCap then
        Attack.metrics.capped = Attack.metrics.capped + 1
        return false
    end
    if rec.held[zombie] == nil then rec.attackers = rec.attackers + 1 end
    rec.held[zombie] = now
    local data = zombie:getModData()
    local nextAt = type(data) == "table" and tonumber(data.ALifeNextCarPoseAtMs) or nil
    if nextAt ~= nil and now < nextAt then return "hold", car end
    return "strike", car, cx, cy, member
end

function Attack.reportDefence(zombie, car, actor, now)
    local defence = ProjectALife.CarDefenceServer
    if not isClient() then
        if defence then defence.observe(car, zombie, now) end
        return
    end
    local fleet = ProjectALife.DrivingFleet
    local data = actor and actor:getModData()
    local id = zombie:getOnlineID()
    if not fleet or not data or not data.ProjectALifeUID or id == nil or id < 0 then return end
    local player = getSpecificPlayer(0)
    if not player then return end
    sendClientCommand(player, "ProjectALife", "carDefenceThreat", {
        vehicleId = car:getId(), vehicleIdentity = fleet.vehicleIdentity(car), zombieId = id,
        uid = data.ProjectALifeUID, generation = data.ProjectALifeGeneration,
        x = zombie:getX(), y = zombie:getY(), z = zombie:getZ(),
    })
end

function Attack.began(zombie, car, actor, member, now)
    Attack.reportDefence(zombie, car, actor, now)
    local strikes = Attack.strikes
    if strikes[zombie] == nil then Attack.live = Attack.live + 1 end
    strikes[zombie] = { startMs = now, car = car, actor = actor, member = member, landed = false }
    Attack.metrics.strikes = Attack.metrics.strikes + 1
    local data = zombie:getModData()
    if type(data) == "table" then data.ALifeNextCarPoseAtMs = now + Attack.settings.poseGapMs end
end

function Attack.partKind(part)
    local ok, id = pcall(part.getId, part)
    if not ok or type(id) ~= "string" then return nil end
    if string.find(id, "Window", 1, true) ~= nil or string.find(id, "Windshield", 1, true) ~= nil then return "window" end
    if string.find(id, "Door", 1, true) ~= nil then return "door" end
    return nil
end

function Attack.pickPart(car)
    if type(car.getPartCount) ~= "function" or type(car.getPartByIndex) ~= "function" then return nil end
    local floor = Attack.settings.doorFloor
    local chosen, kind, seen = nil, nil, 0
    for index = 0, car:getPartCount() - 1 do
        local part = car:getPartByIndex(index)
        local what = part ~= nil and Attack.partKind(part) or nil
        if what ~= nil and part:getInventoryItem() ~= nil then
            local condition = tonumber(part:getCondition()) or 0
            if condition > (what == "door" and floor or 0) then
                seen = seen + 1
                if type(ZombRand) ~= "function" or ZombRand(seen) == 0 then chosen, kind = part, what end
            end
        end
    end
    return chosen, kind
end

function Attack.hurt(car, points)
    local hull = ProjectALife.CarHullHealth
    if hull ~= nil and hull.protected(car) then return 0 end
    local part, kind = Attack.pickPart(car)
    if part == nil then return 0 end
    local before = tonumber(part:getCondition()) or 0
    local floor = kind == "door" and Attack.settings.doorFloor or 0
    local after = math.max(floor, before - points)
    if after >= before then return 0 end
    part:setCondition(after)
    if kind == "window" then
        local window = part:getWindow()
        if window ~= nil and type(window.damage) == "function" and not window:isDestroyed() then
            window:damage(math.max(1, math.floor(points)))
            if type(car.transmitPartWindow) == "function" then car:transmitPartWindow(part) end
        end
        Attack.metrics.windows = Attack.metrics.windows + 1
    else
        Attack.metrics.doors = Attack.metrics.doors + 1
    end
    if type(car.transmitPartCondition) == "function" then car:transmitPartCondition(part) end
    if type(car.updatePartStats) == "function" then car:updatePartStats() end
    Attack.metrics.damage = Attack.metrics.damage + (before - after)
    return before - after
end

function Attack.notify(zombie, strike, now)
    local member = strike.member
    if type(member) == "table" then
        member.vehicleThreatAt, member.vehicleThreatZombie = now, zombie
    end
    local actor = strike.actor
    local perception = ProjectALife.Perception
    if actor == nil or perception == nil or type(perception.noteAttacker) ~= "function" then return end
    local ok, data = pcall(actor.getModData, actor)
    if not ok or type(data) ~= "table" or type(data.ProjectALifeUID) ~= "string" then return end
    local horde = ProjectALife.HordeRelations
    local hold = horde ~= nil and type(horde.settings) == "table" and tonumber(horde.settings.retaliateMs) or 4000
    pcall(perception.noteAttacker, data.ProjectALifeUID, zombie, hold, "zombie")
end

function Attack.land(zombie, strike, now)
    local car = strike.car
    if car == nil or Attack.speed(car) >= Attack.settings.speedKmh then return false end
    local actor = strike.actor
    if actor == nil or actor:isDead() then return false end
    local rec = Attack.record(car, now)
    local owed = rec.carry + Attack.optionDamage * Attack.settings.poseGapMs / 1000
    local points = math.floor(owed)
    rec.carry = owed - points
    Attack.metrics.landed = Attack.metrics.landed + 1
    if points > 0 and Attack.hurt(car, points) > 0 then Attack.progress(zombie, now) end
    Attack.notify(zombie, strike, now)
    return true
end

function Attack.release(zombie)
    pcall(function()
        zombie:setBumpType("")
        zombie:setBumpDone(true)
        zombie:setVariable("BumpDone", true)
    end)
end

function Attack.drop(zombie)
    if Attack.strikes[zombie] == nil then return end
    Attack.strikes[zombie] = nil
    Attack.live = math.max(0, Attack.live - 1)
end

function Attack.sweepGone(live)
    if type(live) ~= "table" then return 0 end
    local dropped = 0
    for zombie in pairs(Attack.strikes) do
        if live[zombie] == nil then
            Attack.drop(zombie)
            dropped = dropped + 1
        end
    end
    for zombie in pairs(Attack.focus) do
        if live[zombie] == nil then
            Attack.focus[zombie] = nil
            dropped = dropped + 1
        end
    end
    for zombie in pairs(Attack.bans) do
        if live[zombie] == nil then
            Attack.bans[zombie] = nil
            Attack.banCount = math.max(0, Attack.banCount - 1)
            dropped = dropped + 1
        end
    end
    local now = Attack.nowMs()
    for actor, row in pairs(Attack.carCache) do
        if now < row.at or now - row.at >= Attack.settings.carCacheMs then
            Attack.carCache[actor] = nil
            dropped = dropped + 1
        end
    end
    local idleMs = Attack.settings.logGapMs + Attack.settings.memoryMs
    local memory = Attack.settings.memoryMs
    for id, rec in pairs(Attack.cars) do
        if now - rec.pruneAt >= idleMs and (tonumber(rec.carry) or 0) == 0 then
            Attack.cars[id] = nil
            dropped = dropped + 1
        else
            local near, held = 0, 0
            for body, stamp in pairs(rec.seen) do
                if now < stamp or now - stamp > memory then
                    rec.seen[body] = nil
                    dropped = dropped + 1
                else
                    near = near + 1
                end
            end
            for body, stamp in pairs(rec.held) do
                if now < stamp or now - stamp > memory then
                    rec.held[body] = nil
                    dropped = dropped + 1
                else
                    held = held + 1
                end
            end
            rec.near, rec.attackers = near, held
        end
    end
    return dropped
end

function Attack.advance(zombie, now)
    local strike = Attack.strikes[zombie]
    if strike == nil then return end
    if now < strike.startMs then
        Attack.drop(zombie)
        return
    end
    if zombie:isDead() then
        Attack.drop(zombie)
        return
    end
    local age = now - strike.startMs
    if not strike.landed and age >= Attack.settings.landMs then
        strike.landed = true
        local ok = pcall(Attack.land, zombie, strike, now)
        if not ok then Attack.metrics.errors = (Attack.metrics.errors or 0) + 1 end
    end
    if age >= Attack.settings.releaseMs then
        Attack.release(zombie)
        Attack.drop(zombie)
    end
end

function Attack.releaseOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("zombie_car_release") == true
end

function Attack.progress(zombie, now)
    local f = Attack.focus[zombie]
    if f ~= nil then f.progressAt = now end
    Attack.releaseMetrics.progress = Attack.releaseMetrics.progress + 1
end

function Attack.windowOpen(part)
    if type(part.getWindow) ~= "function" then return false end
    local window = part:getWindow()
    if window == nil then return false end
    if type(window.isDestroyed) == "function" and window:isDestroyed() then return true end
    return type(window.isOpen) == "function" and window:isOpen() == true
end

function Attack.reachable(car, now)
    local rec = Attack.record(car, now)
    if rec.reachAt ~= nil and now >= rec.reachAt and now - rec.reachAt < Attack.settings.reachCacheMs then return rec.reach end
    local reach = false
    if type(car.getPartCount) == "function" and type(car.getPartByIndex) == "function" then
        local floor = Attack.settings.doorFloor
        for index = 0, car:getPartCount() - 1 do
            local part = car:getPartByIndex(index)
            local what = part ~= nil and Attack.partKind(part) or nil
            if what ~= nil then
                if part:getInventoryItem() == nil then
                    reach = true
                else
                    local condition = tonumber(part:getCondition()) or 0
                    if condition > (what == "door" and floor or 0) then reach = true
                    elseif what == "window" and Attack.windowOpen(part) then reach = true end
                end
            end
            if reach then break end
        end
    else
        reach = true
    end
    rec.reach, rec.reachAt = reach, now
    return reach
end

function Attack.ban(zombie, actor, id, now)
    if Attack.bans[zombie] == nil then Attack.banCount = Attack.banCount + 1 end
    Attack.bans[zombie] = { actor = actor, car = id, untilMs = now + Attack.settings.banMs }
end

function Attack.banned(zombie, body, now)
    local row = Attack.bans[zombie]
    if row == nil then return false end
    if now >= row.untilMs or now < row.untilMs - Attack.settings.banMs then
        Attack.bans[zombie] = nil
        Attack.banCount = math.max(0, Attack.banCount - 1)
        return false
    end
    local car = Attack.carOf(body, now)
    if car ~= nil and Attack.carId(car) == row.car then
        Attack.releaseMetrics.skipped = Attack.releaseMetrics.skipped + 1
        return true
    end
    return false
end

function Attack.engageFocused(zombie, actor, now)
    local verdict, car, cx, cy, member = Attack.engage(zombie, actor, now)
    if not Attack.releaseOn() then return verdict, car, cx, cy, member end
    if verdict == false or verdict == nil or car == nil then
        Attack.focus[zombie] = nil
        return verdict, car, cx, cy, member
    end
    local id = Attack.carId(car)
    local f = Attack.focus[zombie]
    if f == nil or f.car ~= id or now < f.since then
        f = { car = id, since = now, progressAt = now }
        Attack.focus[zombie] = f
    end
    local timedOut = now - f.progressAt >= Attack.settings.focusMs
    local unreachable = not timedOut and not Attack.reachable(car, now)
    if not timedOut and not unreachable then return verdict, car, cx, cy, member end
    local m = Attack.releaseMetrics
    m.released = m.released + 1
    if timedOut then m.timedOut = m.timedOut + 1 else m.unreachable = m.unreachable + 1 end
    if Attack.strikes[zombie] ~= nil then Attack.drop(zombie) end
    Attack.release(zombie)
    local rec = Attack.cars[id]
    if rec ~= nil then rec.held[zombie], rec.seen[zombie] = nil, nil end
    Attack.focus[zombie] = nil
    Attack.ban(zombie, actor, id, now)
    return "released", car
end

function Attack.qaLine()
    local m = Attack.metrics
    return "[ALIFE-QA] ZombieCarAttack: engaged=" .. tostring(m.engaged) .. " strikes=" .. tostring(m.strikes)
        .. " landed=" .. tostring(m.landed) .. " capped=" .. tostring(m.capped) .. " fast=" .. tostring(m.fast)
        .. " damage=" .. tostring(m.damage) .. " windows=" .. tostring(m.windows) .. " doors=" .. tostring(m.doors)
        .. Attack.releaseText()
end

function Attack.releaseText()
    local r = Attack.releaseMetrics
    return " release=" .. tostring(Attack.releaseOn()) .. " released=" .. tostring(r.released) .. " timedOut=" .. tostring(r.timedOut)
        .. " unreachable=" .. tostring(r.unreachable) .. " skipped=" .. tostring(r.skipped) .. " bans=" .. tostring(Attack.banCount)
end

return Attack
