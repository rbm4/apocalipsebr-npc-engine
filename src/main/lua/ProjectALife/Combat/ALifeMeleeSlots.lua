ProjectALife = ProjectALife or {}

local Slots = {
    settings = {
        enabled = true,
        reach = 1.4,
        spacing = 0.95,
        minSlots = 3,
        maxSlots = 12,
        reachScale = 0.9,
        minRadius = 1.25,
        leaseMs = 2500,
        waitGap = 1.6,
        strafeMs = 3000,
        sweepMs = 10000,
    },
    byTarget = {},
    slotOf = {},
    sweptAtMs = 0,
    metrics = { claims = 0, kept = 0, waits = 0, releases = 0, expired = 0, refusedSquares = 0 },
}
ProjectALife.MeleeSlots = Slots

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

local function hashOf(value)
    local result = 17
    value = tostring(value or "")
    for index = 1, #value do result = (result * 31 + string.byte(value, index)) % 2147483647 end
    return result
end

function Slots.reset()
    Slots.byTarget = {}
    Slots.slotOf = {}
    Slots.sweptAtMs = 0
    Slots.metrics = { claims = 0, kept = 0, waits = 0, releases = 0, expired = 0, refusedSquares = 0 }
end

function Slots.release(uid)
    local mine = Slots.slotOf[uid]
    if mine == nil then return false end
    Slots.slotOf[uid] = nil
    local claims = Slots.byTarget[mine.target]
    if claims ~= nil then
        local held = claims.holder[mine.index]
        if held ~= nil and held.uid == uid then claims.holder[mine.index] = nil end
        claims.waiters[uid] = nil
    end
    Slots.metrics.releases = Slots.metrics.releases + 1
    return true
end

function Slots.slotCount(radius)
    local settings = Slots.settings
    local count = math.floor((2 * math.pi * radius) / settings.spacing)
    if count < settings.minSlots then count = settings.minSlots end
    if count > settings.maxSlots then count = settings.maxSlots end
    return count
end

function Slots.sweep(now)
    Slots.sweptAtMs = now
    local stale = {}
    for target, claims in pairs(Slots.byTarget) do
        if now - claims.touchedAtMs > Slots.settings.sweepMs
                or (type(target.isDead) == "function" and target:isDead() == true) then
            stale[#stale + 1] = target
        end
    end
    for index = 1, #stale do
        for uid, mine in pairs(Slots.slotOf) do
            if mine.target == stale[index] then Slots.slotOf[uid] = nil end
        end
        Slots.byTarget[stale[index]] = nil
    end
end

local function squareOf(x, y, z)
    if type(getCell) ~= "function" then return nil end
    local cell = getCell()
    if cell == nil then return nil end
    return cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z + 0.05))
end

local function seatable(targetSquare, x, y, z)
    local square = squareOf(x, y, z)
    if square == nil then return false end
    if type(square.TreatAsSolidFloor) == "function" and square:TreatAsSolidFloor() ~= true then return false end
    if type(square.isFree) == "function" and square:isFree(false) ~= true then return false end
    if targetSquare ~= nil and targetSquare ~= square and type(targetSquare.isBlockedTo) == "function" then
        local dx, dy = square:getX() - targetSquare:getX(), square:getY() - targetSquare:getY()
        if math.abs(dx) <= 1 and math.abs(dy) <= 1 then
            if targetSquare:isBlockedTo(square) == true then return false end
            if dx ~= 0 and dy ~= 0 then
                local cell = getCell()
                local a = cell:getGridSquare(targetSquare:getX() + dx, targetSquare:getY(), targetSquare:getZ())
                local b = cell:getGridSquare(targetSquare:getX(), targetSquare:getY() + dy, targetSquare:getZ())
                if a == nil or b == nil or targetSquare:isBlockedTo(a) == true or targetSquare:isBlockedTo(b) == true then
                    return false
                end
            end
        end
    end
    return true, square
end

function Slots.stepOpen(from, to)
    if type(from.isBlockedTo) ~= "function" then return true end
    local dx, dy = to:getX() - from:getX(), to:getY() - from:getY()
    if dx ~= 0 and dy ~= 0 then
        local cell = getCell()
        local a = cell:getGridSquare(from:getX() + dx, from:getY(), from:getZ())
        local b = cell:getGridSquare(from:getX(), from:getY() + dy, from:getZ())
        if a == nil or b == nil then return false end
        return from:isBlockedTo(a) ~= true and a:isBlockedTo(to) ~= true
            and from:isBlockedTo(b) ~= true and b:isBlockedTo(to) ~= true
    end
    return from:isBlockedTo(to) ~= true
end

function Slots.clearLine(tx, ty, px, py, z)
    local dx, dy = px - tx, py - ty
    local length = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1, math.ceil(length / 0.5))
    local previous = squareOf(tx, ty, z)
    for index = 1, steps do
        local square = squareOf(tx + dx * index / steps, ty + dy * index / steps, z)
        if square == nil then return false end
        if square ~= previous then
            if not Slots.stepOpen(previous, square) then return false end
            if type(square.TreatAsSolidFloor) == "function" and square:TreatAsSolidFloor() ~= true then return false end
        end
        previous = square
    end
    return true
end

function Slots.bearing(y, x)
    if x > 0 then return math.atan(y / x) end
    if x < 0 then
        if y >= 0 then return math.atan(y / x) + math.pi end
        return math.atan(y / x) - math.pi
    end
    if y > 0 then return math.pi / 2 end
    if y < 0 then return -math.pi / 2 end
    return 0
end

function Slots.angleOf(index, count)
    return index * ((2 * math.pi) / count)
end

function Slots.squareKey(x, y, z)
    return math.floor(x) .. ":" .. math.floor(y) .. ":" .. math.floor(z + 0.05)
end

function Slots.seat(actor, shell, target, reach, suppliedNow)
    if not Slots.settings.enabled then return nil end
    if type(actor) ~= "table" or type(actor.uid) ~= "string" or shell == nil or target == nil then return nil end
    if type(target.getX) ~= "function" or type(shell.getX) ~= "function" then return nil end
    local now = tonumber(suppliedNow) or nowMs()
    if now - Slots.sweptAtMs > Slots.settings.sweepMs then Slots.sweep(now) end
    local uid = actor.uid
    local settings = Slots.settings
    local tx, ty, tz = target:getX(), target:getY(), target:getZ()
    local sx, sy = shell:getX(), shell:getY()
    local radius = math.max(settings.minRadius, (tonumber(reach) or 1.2) * settings.reachScale)
    local count = Slots.slotCount(radius)

    local mine = Slots.slotOf[uid]
    if mine ~= nil and mine.target ~= target then
        Slots.release(uid)
        mine = nil
    end
    local claims = Slots.byTarget[target]
    if claims == nil then
        claims = { holder = {}, waiters = {}, touchedAtMs = now }
        Slots.byTarget[target] = claims
    end
    claims.touchedAtMs = now

    local targetSquare = squareOf(tx, ty, tz)
    local approach = Slots.bearing(sy - ty, sx - tx)
    local taken = {}
    for index, held in pairs(claims.holder) do
        if held.uid ~= uid then
            if now - held.atMs > settings.leaseMs then
                claims.holder[index] = nil
                if Slots.slotOf[held.uid] ~= nil and Slots.slotOf[held.uid].index == index then
                    Slots.slotOf[held.uid] = nil
                end
                Slots.metrics.expired = Slots.metrics.expired + 1
            else
                local angle = Slots.angleOf(index, held.count)
                taken[Slots.squareKey(tx + math.cos(angle) * held.radius, ty + math.sin(angle) * held.radius, tz)] = true
            end
        end
    end

    local function pointOf(index)
        local angle = Slots.angleOf(index, count)
        return tx + math.cos(angle) * radius, ty + math.sin(angle) * radius
    end

    if mine ~= nil and mine.count == count then
        local held = claims.holder[mine.index]
        if held ~= nil and held.uid == uid then
            local px, py = pointOf(mine.index)
            if seatable(targetSquare, px, py, tz) and not taken[Slots.squareKey(px, py, tz)] then
                held.atMs, held.radius = now, radius
                claims.waiters[uid] = nil
                Slots.metrics.kept = Slots.metrics.kept + 1
                return { x = px, y = py, z = tz }, "slot"
            end
        end
        Slots.release(uid)
        mine = nil
    elseif mine ~= nil then
        Slots.release(uid)
        mine = nil
    end

    local best, bestScore
    for index = 0, count - 1 do
        local held = claims.holder[index]
        if held == nil or held.uid == uid then
            local px, py = pointOf(index)
            local key = Slots.squareKey(px, py, tz)
            if not taken[key] then
                if seatable(targetSquare, px, py, tz) then
                    local angle = Slots.angleOf(index, count)
                    local delta = math.abs(Slots.bearing(math.sin(angle - approach), math.cos(angle - approach)))
                    local walk = (px - sx) * (px - sx) + (py - sy) * (py - sy)
                    local score = delta * 4 + walk * 0.01
                    if bestScore == nil or score < bestScore then best, bestScore = index, score end
                else
                    Slots.metrics.refusedSquares = Slots.metrics.refusedSquares + 1
                end
            end
        end
    end
    if best ~= nil then
        claims.holder[best] = { uid = uid, atMs = now, count = count, radius = radius }
        Slots.slotOf[uid] = { target = target, index = best, count = count }
        claims.waiters[uid] = nil
        Slots.metrics.claims = Slots.metrics.claims + 1
        local px, py = pointOf(best)
        return { x = px, y = py, z = tz }, "slot"
    end

    claims.waiters[uid] = now
    if claims.waitRef == nil then claims.waitRef = approach end
    local rank = 0
    for other, at in pairs(claims.waiters) do
        if other ~= uid then
            if now - at > settings.leaseMs then
                claims.waiters[other] = nil
            elseif hashOf(other) < hashOf(uid) then
                rank = rank + 1
            end
        end
    end
    local ring = radius + settings.waitGap
    local pieces = math.max(count, 6)
    local drift = math.floor(now / settings.strafeMs)
    local step = (2 * math.pi) / pieces
    local offset = rank == 0 and 0 or ((rank % 2 == 1) and 1 or -1) * math.ceil(rank / 2)
    Slots.metrics.waits = Slots.metrics.waits + 1
    for try = 0, pieces - 1 do
        local shift = try == 0 and 0 or ((try % 2 == 1) and 1 or -1) * math.ceil(try / 2)
        local angle = claims.waitRef + (offset + drift + shift) * step
        local px, py = tx + math.cos(angle) * ring, ty + math.sin(angle) * ring
        if Slots.clearLine(tx, ty, px, py, tz) then return { x = px, y = py, z = tz }, "wait" end
    end
    return nil, "wait"
end

return Slots
