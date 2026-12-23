require "ProjectALife/Driving/ALifeDrivingSeats"
require "ProjectALife/Driving/ALifeCarWindowPose"

ProjectALife = ProjectALife or {}
local C = { reactionHoldMs = 1000, reactions = setmetatable({}, { __mode = "k" }),
    cover = { seated = 0.7, leaning = 0.4, holdMs = 250 }, rolls = setmetatable({}, { __mode = "k" }) }
ProjectALife.CarCombatHealth = C

local function invoke(object, name, ...)
    if not object or type(object[name]) ~= "function" then return nil end
    return object[name](object, ...)
end

local function call(object, name, ...)
    local ok, value = pcall(invoke, object, name, ...)
    if ok then return value end
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function C.npc(shell, allowDead)
    if not shell or not allowDead and call(shell, "isDead") ~= false then return false end
    if type(instanceof) == "function" and instanceof(shell, "IsoPlayer") then return false end
    local data = call(shell, "getModData")
    if type(data) ~= "table" or type(data.ProjectALifeUID) ~= "string" or data.ProjectALifeUID == ""
            or not finite(data.ProjectALifeGeneration) then return false end
    local registry = ProjectALife.ActorRegistry
    local read = registry and (registry.peek or registry.read)
    local actor = read and read(data.ProjectALifeUID)
    if actor and (actor.generation ~= data.ProjectALifeGeneration or not allowDead and actor.lifecycle ~= "active") then return false end
    return true
end

function C.loaded(car)
    return car ~= nil and type(getVehicleById) == "function" and getVehicleById(car:getId()) == car
end

function C.npcDriven(car)
    if not C.loaded(car) then return false end
    local driver = call(car, "getCharacter", 0)
    if not C.npc(driver, true) then return false end
    local window = ProjectALife.CarWindowPose
    local vehicle, seat = window.occupant(driver)
    return vehicle == car and seat == 0
end

function C.context(shell)
    if not C.npc(shell, false) then return nil end
    local window, seats = ProjectALife.CarWindowPose, ProjectALife.DrivingSeats
    local car, seat = window.occupant(shell)
    if not C.npcDriven(car) or not finite(seat) or seat < 0 or seat ~= math.floor(seat) then return nil end
    local occupant = call(car, "getCharacter", seat)
    local record = seats and seats.record(shell)
    if occupant ~= shell and (occupant ~= nil or not record or record.vehicle ~= car or record.seat ~= seat) then return nil end
    if call(car, "isSeatInstalled", seat) == false then return nil end
    return { shell = shell, car = car, seat = seat }
end

function C.firearm(weapon)
    local ranged = call(weapon, "isAimedFirearm")
    if ranged == nil then ranged = call(weapon, "isRanged") end
    return ranged == true
end

-- A player's bullet aimed at a seated NPC. Returns the seat context, or nil for anything else.
function C.bullet(shell, attacker, weapon)
    if not attacker or type(instanceof) ~= "function" or not instanceof(attacker, "IsoPlayer") then return nil end
    if call(attacker, "isDoShove") == true or call(attacker, "isDoStomp") == true then return nil end
    weapon = weapon or call(attacker, "getPrimaryHandItem")
    if not C.firearm(weapon) then return nil end
    return C.context(shell)
end

function C.roll()
    if type(ZombRand) == "function" then return ZombRand(10000) / 10000 end
    return 0
end

-- Share of bullets the car body stops. The driver stays fully covered so the car keeps a driver;
-- a passenger leaning out of the window to shoot is easier to hit.
function C.coverChance(shell, seat)
    if seat == 0 then return 1 end
    local window = ProjectALife.CarWindowPose
    local state = window and type(window.states) == "table" and window.states[shell]
    local phase = state and state.phase
    if (phase == "out" or phase == "aim" or phase == "fire") and window.same(shell, state) then return C.cover.leaning end
    return C.cover.seated
end

-- One decision per shot: every hook that asks about the same bullet gets the same answer.
-- A dedicated server never rolls; it blocks unless the shooting client reported a pierce.
function C.covered(context, attacker)
    local shell = context.shell
    local chance = C.coverChance(shell, context.seat)
    if chance >= 1 then return true end
    local now, known = getTimestampMs(), C.rolls[shell]
    if known and known.attacker == attacker and now >= known.at and now - known.at <= C.cover.holdMs then return known.blocked end
    if type(isServer) == "function" and isServer() then return true end
    local blocked = C.roll() < chance
    C.rolls[shell] = { attacker = attacker, at = now, blocked = blocked }
    return blocked
end

function C.pierce(shell, attacker, weapon)
    local context = C.bullet(shell, attacker, weapon)
    if not context or C.coverChance(shell, context.seat) >= 1 then return false end
    C.rolls[shell] = { attacker = attacker, at = getTimestampMs(), blocked = false }
    return true
end

function C.blocksBullet(shell, attacker, weapon)
    local context = C.bullet(shell, attacker, weapon)
    return context ~= nil and C.covered(context, attacker)
end

function C.cancel(shell)
    if shell then C.reactions[shell] = nil end
end

local function wounded(data, now)
    return data.ProjectALifeBleedOutAtMs ~= nil or now < (tonumber(data.ProjectALifeDownedUntilMs) or 0)
        or now < (tonumber(data.ProjectALifeInjuryHoldUntilMs) or 0)
end

local function clearReaction(shell)
    call(shell, "setHitReaction", "")
    call(shell, "setHitForce", 0)
    call(shell, "setStaggerBack", false)
    call(shell, "setUsePhysicHitReaction", false)
    call(shell, "setKnockedDown", false)
    call(shell, "setOnFloor", false)
    call(shell, "setFallOnFront", false)
    call(shell, "setHitFromBehind", false)
    call(shell, "setCloseKilled", false)
    call(shell, "setVariable", "PlayerHitReaction", "")
    call(shell, "setVariable", "ZombieHitReaction", "")
    call(call(shell, "getHitDir"), "set", 0, 0)
end

function C.blocked(shell)
    local context = C.context(shell)
    if not context then C.cancel(shell) return false end
    local data, now = call(shell, "getModData"), getTimestampMs()
    if type(data) ~= "table" then C.cancel(shell) return false end
    -- Passengers can now be wounded and keep riding, so a wound no longer ends the seat pose hold.
    C.reactions[shell] = { uid = data.ProjectALifeUID, generation = data.ProjectALifeGeneration,
        car = context.car, seat = context.seat, untilMs = now + C.reactionHoldMs, hurt = true }
    clearReaction(shell)
    return true
end

-- A hit that did land on a seated NPC: the damage stands, but the body stays in its seat pose
-- instead of playing the on-foot stagger or knockdown.
function C.hurt(shell)
    local context = C.context(shell)
    if not context then C.cancel(shell) return false end
    local data = call(shell, "getModData")
    if type(data) ~= "table" then C.cancel(shell) return false end
    C.reactions[shell] = { uid = data.ProjectALifeUID, generation = data.ProjectALifeGeneration,
        car = context.car, seat = context.seat, untilMs = getTimestampMs() + C.reactionHoldMs, hurt = true }
    clearReaction(shell)
    return true
end

function C.settle(shell)
    local lease = shell and C.reactions[shell]
    if not lease then return false end
    local now, data = getTimestampMs(), call(shell, "getModData")
    if now >= lease.untilMs or type(data) ~= "table" or data.ProjectALifeUID ~= lease.uid
            or data.ProjectALifeGeneration ~= lease.generation
            or not lease.hurt and (wounded(data, now) or (tonumber(data.ProjectALifeWounds) or 0) ~= lease.wounds) then
        C.cancel(shell) return false
    end
    local context = C.context(shell)
    if not context or context.car ~= lease.car or context.seat ~= lease.seat then C.cancel(shell) return false end
    clearReaction(shell)
    return true
end

return C
