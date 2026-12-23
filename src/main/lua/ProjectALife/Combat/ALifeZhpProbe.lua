require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeLeakSweep"
require "ProjectALife/Core/ALifeDiagGate"

ProjectALife = ProjectALife or {}

if ProjectALife.ZhpProbe ~= nil then return ProjectALife.ZhpProbe end

local M = { queue = {}, zombies = setmetatable({}, { __mode = "k" }), lines = 0, maxLines = 300, firstMs = 300, secondMs = 1000,
    adapters = {}, metrics = { hits = 0, samples = 0, kills = 0, dropped = 0 } }
ProjectALife.ZhpProbe = M
if ProjectALife.LeakSweep ~= nil then ProjectALife.LeakSweep.add(M, "zombies") end

function M.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("zhp2_probe") == true and (ProjectALife.DiagGate == nil or ProjectALife.DiagGate.on() == true)
end

function M.ctxOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("zhp4_probe") == true and (ProjectALife.DiagGate == nil or ProjectALife.DiagGate.on() == true)
end

function M.call(object, method, ...)
    if object == nil or type(object[method]) ~= "function" then return nil end
    local ok, value = pcall(object[method], object, ...)
    if not ok then return nil end
    return value
end

function M.num(value)
    local n = tonumber(value)
    if n == nil then return "?" end
    return string.format("%.2f", n)
end

function M.moodle(attacker, key)
    if MoodleType == nil or MoodleType[key] == nil then return "?" end
    local level = M.call(M.call(attacker, "getMoodles"), "getMoodleLevel", MoodleType[key])
    if level == nil then return "?" end
    return tostring(level)
end

function M.light(zombie, attacker)
    local square = M.call(zombie, "getCurrentSquare")
    if square == nil then square = M.call(zombie, "getSquare") end
    local index = tonumber(M.call(attacker, "getPlayerNum")) or 0
    return "light=" .. M.num(M.call(square, "getLightLevel", index)) .. " outside=" .. tostring(M.call(square, "isOutside"))
end

-- Reflection reads need debug mode (LuaManager.validateReflectionAccess throws otherwise).
function M.fieldOf(object, name)
    if object == nil then return nil end
    local tail = "." .. name
    local ok, value = pcall(function()
        local count = tonumber(getNumClassFields(object)) or 0
        for index = 0, count - 1 do
            local field = getClassField(object, index)
            local text = tostring(field)
            if string.sub(text, -string.len(tail)) == tail then return getClassFieldVal(object, field) end
        end
        return nil
    end)
    if ok then return value end
    return nil
end

function M.engineChance(attacker)
    if type(isDebugEnabled) ~= "function" or isDebugEnabled() ~= true then return "nodebug" end
    if type(getNumClassFields) ~= "function" or type(getClassField) ~= "function" or type(getClassFieldVal) ~= "function" then return "?" end
    local list = M.call(attacker, "getHitInfoList")
    local size = tonumber(M.call(list, "size")) or 0
    if size < 1 then return "none" end
    local parts = {}
    for index = 0, math.min(size, 4) - 1 do
        local info = M.call(list, "get", index)
        local chance = M.fieldOf(info, "chance")
        local distSq = tonumber(M.fieldOf(info, "distSq"))
        parts[#parts + 1] = tostring(chance) .. "@" .. (distSq ~= nil and distSq >= 0 and string.format("%.1f", math.sqrt(distSq)) or "?")
    end
    return table.concat(parts, "/") .. " of=" .. tostring(size)
end

function M.context(zombie, attacker, weapon)
    local mode = SandboxVars ~= nil and SandboxVars.FirearmUseDamageChance or nil
    local aim = nil
    if Perks ~= nil and Perks.Aiming ~= nil then aim = M.call(attacker, "getPerkLevel", Perks.Aiming) end
    return "dmgChanceMode=" .. tostring(mode) .. " aim=" .. tostring(aim) .. " aimDelay=" .. M.num(M.call(attacker, "getAimingDelay"))
        .. " hitChance=" .. tostring(M.call(weapon, "getHitChance")) .. " sight=" .. M.num(M.call(weapon, "getMinSightRange", attacker))
        .. "-" .. M.num(M.call(weapon, "getMaxSightRange", attacker)) .. " " .. M.light(zombie, attacker)
        .. " panic=" .. M.moodle(attacker, "PANIC") .. " stress=" .. M.moodle(attacker, "STRESS")
        .. " moving=" .. tostring(M.call(attacker, "isPlayerMoving")) .. " running=" .. tostring(M.call(attacker, "isRunning"))
        .. " sprinting=" .. tostring(M.call(attacker, "isSprinting")) .. " engineChance=" .. M.engineChance(attacker)
end

function M.nowMs()
    if type(M.adapters.now) == "function" then return M.adapters.now() end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function M.out(text)
    if type(M.adapters.out) == "function" then return M.adapters.out(text) end
    print(text)
end

function M.ask(object, method)
    if object == nil or type(object[method]) ~= "function" then return "?" end
    local ok, value = pcall(object[method], object)
    if not ok then return "err" end
    return tostring(value)
end

function M.health(zombie)
    if zombie == nil or type(zombie.getHealth) ~= "function" then return nil end
    local ok, value = pcall(zombie.getHealth, zombie)
    if not ok then return nil end
    return tonumber(value)
end

function M.fmt(value)
    if value == nil then return "nil" end
    return string.format("%.3f", value)
end

function M.posture(zombie)
    return "floor=" .. M.ask(zombie, "isOnFloor") .. " crawl=" .. M.ask(zombie, "isCrawling") .. " fake=" .. M.ask(zombie, "isFakeDead")
        .. " knocked=" .. M.ask(zombie, "isKnockedDown") .. " useless=" .. M.ask(zombie, "isUseless") .. " dead=" .. M.ask(zombie, "isDead")
end

function M.owned(zombie)
    local fence = ProjectALife.AIFence
    local fenced = fence ~= nil and type(fence.owned) == "table" and fence.owned[zombie] == true
    local keys = 0
    if type(zombie.getModData) == "function" then
        local ok, data = pcall(zombie.getModData, zombie)
        if ok and type(data) == "table" then
            pcall(function()
                for key in pairs(data) do
                    if type(key) == "string" and string.sub(key, 1, 12) == "ProjectALife" then keys = keys + 1 end
                end
            end)
        end
    end
    return "fence=" .. tostring(fenced) .. " modkeys=" .. tostring(keys)
end

function M.idOf(zombie)
    local ok, id = pcall(function() return zombie:getID() end)
    if ok and id ~= nil then return tostring(id) end
    return tostring(zombie)
end

function M.distance(attacker, zombie)
    local ok, value = pcall(function()
        local dx, dy = attacker:getX() - zombie:getX(), attacker:getY() - zombie:getY()
        return math.sqrt(dx * dx + dy * dy)
    end)
    if ok and value ~= nil then return string.format("%.1f", value) end
    return "?"
end

function M.weaponText(weapon)
    if weapon == nil then return "none dmg=?" end
    local name, low, high = "?", "?", "?"
    pcall(function() name = tostring(weapon:getFullType()) end)
    pcall(function() low, high = string.format("%.2f", weapon:getMinDamage()), string.format("%.2f", weapon:getMaxDamage()) end)
    return name .. " dmg=" .. low .. "-" .. high
end

function M.hit(zombie, attacker, bodyPart, weapon)
    if not M.on() or zombie == nil then return false end
    if M.lines >= M.maxLines then
        M.metrics.dropped = M.metrics.dropped + 1
        return false
    end
    local now = M.nowMs()
    local before = M.health(zombie)
    local life = M.zombies[zombie]
    if life == nil then
        life = { shots = 0, first = before, firstAt = now }
        M.zombies[zombie] = life
    end
    life.shots = life.shots + 1
    M.metrics.hits = M.metrics.hits + 1
    M.lines = M.lines + 1
    local id = M.idOf(zombie)
    M.out("[ALIFE-ZHP2] hit id=" .. id .. " n=" .. life.shots .. " health=" .. M.fmt(before) .. " part=" .. tostring(bodyPart)
        .. " weapon=" .. M.weaponText(weapon) .. " dist=" .. M.distance(attacker, zombie) .. " " .. M.posture(zombie) .. " " .. M.owned(zombie))
    if M.ctxOn() then
        local ok, text = pcall(M.context, zombie, attacker, weapon)
        M.out("[ALIFE-ZHP4] ctx id=" .. id .. " n=" .. life.shots .. " " .. (ok and tostring(text) or "err"))
    end
    M.queue[#M.queue + 1] = { zombie = zombie, id = id, at = now, before = before, n = life.shots }
    return true
end

function M.finish(entry, now, last)
    local zombie = entry.zombie
    local life = M.zombies[zombie]
    local dead = M.ask(zombie, "isDead") == "true"
    M.out("[ALIFE-ZHP2] after id=" .. entry.id .. " n=" .. entry.n .. " before=" .. M.fmt(entry.before) .. " h300=" .. M.fmt(entry.h1)
        .. " h1000=" .. M.fmt(last) .. " delta=" .. M.fmt(entry.before ~= nil and last ~= nil and (last - entry.before) or nil)
        .. " dead=" .. tostring(dead))
    if dead and life ~= nil and not life.reported then
        life.reported = true
        M.metrics.kills = M.metrics.kills + 1
        M.out("[ALIFE-ZHP2] dead id=" .. entry.id .. " shots=" .. tostring(life.shots) .. " first=" .. M.fmt(life.first)
            .. " ms=" .. tostring(math.floor(now - (life.firstAt or now))))
    end
end

function M.tick()
    if #M.queue == 0 then return 0 end
    local now = M.nowMs()
    local keep = {}
    for index = 1, #M.queue do
        local entry = M.queue[index]
        local age = now - entry.at
        if age >= M.firstMs and entry.h1 == nil then
            entry.h1 = M.health(entry.zombie)
            M.metrics.samples = M.metrics.samples + 1
        end
        if age >= M.secondMs then
            M.finish(entry, now, M.health(entry.zombie))
            M.metrics.samples = M.metrics.samples + 1
        else
            keep[#keep + 1] = entry
        end
    end
    M.queue = keep
    return #keep
end

if type(Events) == "table" then
    if ProjectALife.Handlers ~= nil and type(ProjectALife.Handlers.add) == "function" then
        ProjectALife.Handlers.add("OnTick", "ALifeZhpProbe", M.tick, { every = 3 })
    elseif Events.OnTick ~= nil then
        Events.OnTick.Add(M.tick)
    end
end

return M
