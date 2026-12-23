require "ProjectALife/Core/ALifeSafeCall"
require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Behaviours/ALifeModuleRegistry"

ProjectALife = ProjectALife or {}

local Suppression = {
    settings = {
        nearMiss = 2.25,
        roundWeight = 24,
        automaticScale = 0.65,
        hitWeight = 30,
        trainedScale = 0.7,
        halfLifeMs = 2600,
        aware = 25,
        pinned = 55,
        broken = 90,
        cap = 100,
        aimFloor = 0.45,
        settlePerPoint = 6,
        holdCycleMs = 1500,
        holdWindowMs = 850,
        holdNear = 4,
        minimumTravel = 1.2,
        sightChecks = 6,
        shotGapMs = 80,
        tableCap = 256,
    },
    levels = {},
    levelCount = 0,
    lastShotAt = {},
    adapters = {},
    metrics = { rounds = 0, playerRounds = 0, npcRounds = 0, nearMisses = 0, shielded = 0, pins = 0,
        held = 0, coverAsked = 0, sightChecks = 0, peak = 0 },
}
ProjectALife.Suppression = Suppression

function Suppression.nowMs()
    if type(Suppression.adapters.nowMs) == "function" then return tonumber(Suppression.adapters.nowMs()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Suppression.enabled()
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.flag) == "function" and not gate.flag("Combat_Suppression", true) then return false end
    local registry = ProjectALife.ModuleRegistry
    return registry == nil or type(registry.isEnabled) ~= "function" or registry.isEnabled("suppression") == true
end

function Suppression.configure(options)
    options = type(options) == "table" and options or {}
    for key, value in pairs(options) do
        if Suppression.settings[key] ~= nil and tonumber(value) ~= nil then Suppression.settings[key] = tonumber(value) end
    end
    if type(options.adapters) == "table" then Suppression.adapters = options.adapters end
    return true
end

function Suppression.reset()
    Suppression.levels, Suppression.levelCount, Suppression.lastShotAt = {}, 0, {}
    Suppression.adapters = {}
    for key in pairs(Suppression.metrics) do Suppression.metrics[key] = 0 end
end

function Suppression.decayed(entry, now)
    if type(entry) ~= "table" then return 0 end
    local age = math.max(0, (tonumber(now) or 0) - (tonumber(entry.atMs) or 0))
    local value = (tonumber(entry.value) or 0) * (0.5 ^ (age / Suppression.settings.halfLifeMs))
    if value < 0.5 then return 0 end
    return value
end

function Suppression.value(uid, now)
    if uid == nil then return 0 end
    local entry = Suppression.levels[uid]
    if entry == nil then return 0 end
    now = tonumber(now) or Suppression.nowMs()
    local value = Suppression.decayed(entry, now)
    if value <= 0 then
        Suppression.levels[uid] = nil
        Suppression.levelCount = math.max(0, Suppression.levelCount - 1)
    end
    return value
end

function Suppression.trim(now)
    if Suppression.levelCount < Suppression.settings.tableCap then return end
    local live = 0
    for uid, entry in pairs(Suppression.levels) do
        if Suppression.decayed(entry, now) <= 0 then Suppression.levels[uid] = nil else live = live + 1 end
    end
    Suppression.levelCount = live
end

function Suppression.add(uid, amount, now, trained)
    amount = tonumber(amount) or 0
    if uid == nil or amount <= 0 then return 0 end
    now = tonumber(now) or Suppression.nowMs()
    if trained == true then amount = amount * Suppression.settings.trainedScale end
    local entry = Suppression.levels[uid]
    if entry == nil then
        Suppression.trim(now)
        entry = { value = 0, atMs = now }
        Suppression.levels[uid] = entry
        Suppression.levelCount = Suppression.levelCount + 1
    end
    local before = Suppression.decayed(entry, now)
    local value = math.min(Suppression.settings.cap, before + amount)
    entry.value, entry.atMs = value, now
    if before < Suppression.settings.pinned and value >= Suppression.settings.pinned then
        Suppression.metrics.pins = Suppression.metrics.pins + 1
    end
    if value > Suppression.metrics.peak then Suppression.metrics.peak = math.floor(value) end
    return value
end

function Suppression.uidOf(shell)
    if shell == nil then return nil end
    if type(shell.hasModData) == "function" and shell:hasModData() ~= true then return nil end
    if type(shell.getModData) ~= "function" then return nil end
    local data = shell:getModData()
    return type(data) == "table" and data.ProjectALifeUID or nil
end

function Suppression.level(shell, now)
    return Suppression.value(Suppression.uidOf(shell), now)
end

function Suppression.under(shell, now)
    return Suppression.level(shell, now) >= Suppression.settings.aware
end

function Suppression.pinned(shell, now)
    return Suppression.level(shell, now) >= Suppression.settings.pinned
end

function Suppression.aimScale(shell, now)
    local value = Suppression.level(shell, now)
    if value <= 0 then return 1 end
    local share = math.min(1, value / Suppression.settings.cap)
    return 1 - (1 - Suppression.settings.aimFloor) * share
end

function Suppression.settleMs(shell, now)
    return math.floor(Suppression.level(shell, now) * Suppression.settings.settlePerPoint)
end

function Suppression.holdsFire(shell, distance, now)
    if not Suppression.enabled() then return false end
    if (tonumber(distance) or 0) <= Suppression.settings.holdNear then return false end
    now = tonumber(now) or Suppression.nowMs()
    if not Suppression.pinned(shell, now) then return false end
    local phase = now % Suppression.settings.holdCycleMs
    if phase < Suppression.settings.holdWindowMs then
        Suppression.metrics.held = Suppression.metrics.held + 1
        return true
    end
    return false
end

function Suppression.segment(px, py, sx, sy, ex, ey)
    local dx, dy = ex - sx, ey - sy
    local length = dx * dx + dy * dy
    if length < 0.0001 then return math.sqrt((px - sx) ^ 2 + (py - sy) ^ 2), 0 end
    local along = ((px - sx) * dx + (py - sy) * dy) / length
    local cx, cy = sx + dx * along, sy + dy * along
    return math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2), along
end

function Suppression.weightFor(gap, automatic)
    local s = Suppression.settings
    if gap > s.nearMiss then return 0 end
    local weight = s.roundWeight * (1 - 0.6 * gap / s.nearMiss)
    if automatic == true then weight = weight * s.automaticScale end
    return weight
end

function Suppression.bodies()
    if type(Suppression.adapters.bodies) == "function" then return Suppression.adapters.bodies() or {} end
    local watchdog = ProjectALife.Watchdog
    local list = {}
    if watchdog == nil or type(watchdog.bindings) ~= "table" then return list end
    for uid, binding in pairs(watchdog.bindings) do
        local shell = type(binding) == "table" and binding.shell or nil
        if shell ~= nil then list[#list + 1] = { uid = uid, shell = shell } end
    end
    return list
end

function Suppression.recordOf(uid)
    if type(Suppression.adapters.record) == "function" then return Suppression.adapters.record(uid) end
    local registry = ProjectALife.ActorRegistry
    if registry == nil then return nil end
    local look = registry.peek or registry.read
    return type(look) == "function" and look(uid) or nil
end

function Suppression.groupOf(record)
    local memory = type(record) == "table" and type(record.memory) == "table" and record.memory or nil
    if memory == nil then return nil end
    return memory.groupId or (memory.outpostId ~= nil and ("outpost:" .. tostring(memory.outpostId)) or nil)
end

function Suppression.trained(record)
    if type(Suppression.adapters.trained) == "function" then return Suppression.adapters.trained(record) == true end
    local fear = ProjectALife.ModuleFear
    if fear == nil or type(fear.memberClass) ~= "function" then return false end
    local ok, class = pcall(fear.memberClass, record)
    return ok and (class == "military" or class == "police")
end

function Suppression.forget(uid)
    if Suppression.levels[uid] ~= nil then
        Suppression.levels[uid] = nil
        Suppression.levelCount = math.max(0, Suppression.levelCount - 1)
    end
end

function Suppression.mayPin(round, record)
    if type(Suppression.adapters.mayPin) == "function" then return Suppression.adapters.mayPin(round, record) == true end
    local relations = ProjectALife.Relations
    if relations == nil then return true end
    if round.ownerUid ~= nil then
        local owner = Suppression.recordOf(round.ownerUid)
        if owner ~= nil and type(relations.hostile) == "function" then return relations.hostile(owner, record) == true end
        return true
    end
    if round.shooter ~= nil and type(relations.hostileToPlayer) == "function" then
        return relations.hostileToPlayer(record, round.shooter) == true
    end
    return true
end

function Suppression.exposed(sx, sy, sz, x, y, z)
    if type(Suppression.adapters.exposed) == "function" then return Suppression.adapters.exposed(sx, sy, sz, x, y, z) ~= false end
    local sight = ProjectALife.Sight
    if sight == nil or type(sight.between) ~= "function" or type(sight.hides) ~= "function" then return true end
    local answer = sight.between(sx, sy, sz, x, y, z)
    return answer ~= nil and sight.hides(answer) ~= true
end

function Suppression.position(shell)
    if shell == nil or type(shell.getX) ~= "function" or type(shell.getY) ~= "function"
            or type(shell.getZ) ~= "function" then return nil end
    return tonumber(shell:getX()), tonumber(shell:getY()), tonumber(shell:getZ())
end

function Suppression.noteRound(round, now)
    if type(round) ~= "table" or not Suppression.enabled() then return 0 end
    local s = Suppression.settings
    local sx, sy, sz = tonumber(round.sx), tonumber(round.sy), tonumber(round.sz) or 0
    local ex, ey = tonumber(round.ex), tonumber(round.ey)
    if sx == nil or sy == nil or ex == nil or ey == nil then return 0 end
    now = tonumber(now) or Suppression.nowMs()
    Suppression.metrics.rounds = Suppression.metrics.rounds + 1
    local minX, maxX = math.min(sx, ex) - s.nearMiss, math.max(sx, ex) + s.nearMiss
    local minY, maxY = math.min(sy, ey) - s.nearMiss, math.max(sy, ey) + s.nearMiss
    local candidates = {}
    for _, body in ipairs(Suppression.bodies()) do
        if body.uid ~= round.ownerUid and body.shell ~= round.shooter then
            local x, y, z = Suppression.position(body.shell)
            if x ~= nil and x >= minX and x <= maxX and y >= minY and y <= maxY
                    and math.abs((z or 0) - sz) < 0.5 then
                local gap, along = Suppression.segment(x, y, sx, sy, ex, ey)
                local travel = math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2)
                if along > 0 and along <= 1.05 and gap <= s.nearMiss and travel >= s.minimumTravel then
                    candidates[#candidates + 1] = { uid = body.uid, x = x, y = y, z = z, gap = gap,
                        hit = body.uid == round.hitUid, shell = body.shell }
                end
            end
        end
    end
    table.sort(candidates, function(a, b) return a.gap < b.gap end)
    local touched, checks = 0, 0
    for _, candidate in ipairs(candidates) do
        local record = Suppression.recordOf(candidate.uid)
        local group = Suppression.groupOf(record)
        if record ~= nil and record.lifecycle ~= "dead" and (group == nil or group ~= round.ownerGroup)
                and Suppression.mayPin(round, record) then
            local registry = ProjectALife.ModuleRegistry
            local allowed = registry == nil or type(registry.allows) ~= "function"
                or registry.allows(record, "suppression") == true
            if allowed and checks < s.sightChecks then
                checks = checks + 1
                Suppression.metrics.sightChecks = Suppression.metrics.sightChecks + 1
                if Suppression.exposed(sx, sy, sz, candidate.x, candidate.y, candidate.z) then
                    local weight = candidate.hit and s.hitWeight or Suppression.weightFor(candidate.gap, round.automatic)
                    Suppression.add(candidate.uid, weight, now, Suppression.trained(record))
                    Suppression.metrics.nearMisses = Suppression.metrics.nearMisses + 1
                    local hurt = ProjectALife.HurtAnim
                    if hurt ~= nil and not candidate.hit then pcall(hurt.nearMiss, candidate.shell, round, candidate, now) end
                    local coverAnim = ProjectALife.CoverAnim
                    if coverAnim ~= nil and not candidate.hit then pcall(coverAnim.onRound, candidate.shell, round, candidate, now) end
                    touched = touched + 1
                else
                    Suppression.metrics.shielded = Suppression.metrics.shielded + 1
                end
            end
        end
    end
    local whiz = ProjectALife.Whiz
    if whiz ~= nil and type(whiz.onRound) == "function" then pcall(whiz.onRound, round, now, candidates) end
    return touched
end

function Suppression.weaponRange(weapon, fallback)
    local range = fallback or 20
    if weapon ~= nil and type(weapon.getMaxRange) == "function" then
        local value = tonumber(weapon:getMaxRange())
        if value ~= nil and value > 0 then range = value end
    end
    return math.max(4, math.min(60, range))
end

function Suppression.automatic(weapon)
    local weapons = ProjectALife.Weapons
    if weapons == nil or type(weapons.isAutomatic) ~= "function" or weapon == nil then return false end
    local ok, auto = pcall(weapons.isAutomatic, weapon)
    return ok and auto == true
end

function Suppression.notePlayerShot(player, weapon, now)
    if player == nil or weapon == nil or not Suppression.enabled() then return 0 end
    if type(weapon.isAimedFirearm) ~= "function" or weapon:isAimedFirearm() ~= true then return 0 end
    if type(player.getForwardDirectionX) ~= "function" or type(player.getForwardDirectionY) ~= "function" then return 0 end
    now = tonumber(now) or Suppression.nowMs()
    local key = type(player.getUsername) == "function" and tostring(player:getUsername()) or tostring(player)
    local last = Suppression.lastShotAt[key]
    if last ~= nil and now >= last and now - last < Suppression.settings.shotGapMs then return 0 end
    Suppression.lastShotAt[key] = now
    local x, y, z = Suppression.position(player)
    if x == nil then return 0 end
    local fx, fy = tonumber(player:getForwardDirectionX()), tonumber(player:getForwardDirectionY())
    if fx == nil or fy == nil then return 0 end
    local length = math.sqrt(fx * fx + fy * fy)
    if length < 0.001 then return 0 end
    local range = Suppression.weaponRange(weapon, 20)
    Suppression.metrics.playerRounds = Suppression.metrics.playerRounds + 1
    return Suppression.noteRound({ sx = x, sy = y, sz = z, ex = x + fx / length * range, ey = y + fy / length * range,
        shooter = player, automatic = Suppression.automatic(weapon) }, now)
end

function Suppression.noteNpcShot(actor, shell, target, weapon, hit, now)
    if shell == nil or target == nil or not Suppression.enabled() then return 0 end
    local sx, sy, sz = Suppression.position(shell)
    local tx, ty = Suppression.position(target)
    if sx == nil or tx == nil then return 0 end
    local dx, dy = tx - sx, ty - sy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.5 then return 0 end
    local over = hit == true and 0 or 4
    Suppression.metrics.npcRounds = Suppression.metrics.npcRounds + 1
    return Suppression.noteRound({ sx = sx, sy = sy, sz = sz,
        ex = tx + dx / length * over, ey = ty + dy / length * over,
        ownerUid = type(actor) == "table" and actor.uid or Suppression.uidOf(shell), shooter = shell,
        ownerGroup = Suppression.groupOf(actor),
        hitUid = hit == true and Suppression.uidOf(target) or nil,
        automatic = Suppression.automatic(weapon) }, now)
end

function Suppression.noteGhostRound(shell, x, y, z, weapon, ownerUid, now)
    local sx, sy, sz = Suppression.position(shell)
    if sx == nil or tonumber(x) == nil or tonumber(y) == nil then return 0 end
    local actor = Suppression.recordOf(ownerUid)
    return Suppression.noteRound({ sx = sx, sy = sy, sz = sz, ex = tonumber(x), ey = tonumber(y),
        ownerUid = ownerUid, shooter = shell, ownerGroup = Suppression.groupOf(actor),
        automatic = Suppression.automatic(weapon) }, now)
end

function Suppression.onWeaponSwing(character, weapon)
    if type(instanceof) ~= "function" or character == nil or instanceof(character, "IsoPlayer") ~= true then return end
    Suppression.notePlayerShot(character, weapon, Suppression.nowMs())
end

function Suppression.onClientCommand(module, command, player)
    if module ~= "ProjectALife" or command ~= "weaponNoise" or player == nil then return end
    if not (type(isServer) == "function" and isServer() == true) then return end
    if type(player.getPrimaryHandItem) ~= "function" then return end
    Suppression.notePlayerShot(player, player:getPrimaryHandItem(), Suppression.nowMs())
end

-- a suppressed shooter asked the cover module for a spot
function Suppression.noteCoverAsk()
    Suppression.metrics.coverAsked = (tonumber(Suppression.metrics.coverAsked) or 0) + 1
end

function Suppression.qaLine()
    local m = Suppression.metrics
    return "[ALIFE-QA] Suppression: rounds=" .. m.rounds .. " player=" .. m.playerRounds .. " npc=" .. m.npcRounds
        .. " nearMisses=" .. m.nearMisses .. " shielded=" .. m.shielded .. " pins=" .. m.pins .. " held=" .. m.held
        .. " peak=" .. m.peak .. " live=" .. Suppression.levelCount .. " coverAsked=" .. tostring(m.coverAsked)
end

ProjectALife.ModuleRegistry.register({
    id = "suppression",
    kind = "craft",
    label = "Suppression",
    summary = "Rounds that crack past an NPC pin it down: worse aim, slower to shoot back, bursts held while pinned, and a push into cover.",
    defaultEnabled = true,
    evaluate = function() return nil end,
})

if type(Events) == "table" then
    if Events.OnWeaponSwing ~= nil and type(Events.OnWeaponSwing.Add) == "function" then
        Events.OnWeaponSwing.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnWeaponSwing:Suppression.onWeaponSwing", Suppression.onWeaponSwing) or Suppression.onWeaponSwing)
    end
    if Events.OnClientCommand ~= nil and type(Events.OnClientCommand.Add) == "function" then
        Events.OnClientCommand.Add(ProjectALife.SafeCall ~= nil and ProjectALife.SafeCall.wrap("OnClientCommand:Suppression.onClientCommand", Suppression.onClientCommand) or Suppression.onClientCommand)
    end
end

return Suppression
