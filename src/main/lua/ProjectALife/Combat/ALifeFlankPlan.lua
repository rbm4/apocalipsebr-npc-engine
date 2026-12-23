require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Compat/ALifeFeatureGate"

ProjectALife = ProjectALife or {}

local Flank = {
    settings = {
        minRange = 6,
        maxRange = 34,
        stalemateMs = 3500,
        contactIdleMs = 30000,
        planMs = 18000,
        cooldownMs = 20000,
        failCooldownMs = 8000,
        angles = { 90, 70, 110, 55 },
        radiusMin = 7,
        radiusMax = 22,
        rangeShare = 0.95,
        arrive = 1.3,
        minTeam = 2,
        sightChecks = 8,
        supportMs = 4500,
        supportMembers = 2,
        healthFloor = 0.5,
        memberRadius = 30,
        sweepMs = 250,
        keepMs = 120000,
    },
    plans = {},
    contacts = {},
    cooldowns = {},
    adapters = {},
    metrics = { plans = 0, arrived = 0, aborted = 0, timedOut = 0, support = 0, noPoint = 0, offers = 0 },
}
ProjectALife.FlankPlan = Flank

function Flank.nowMs()
    if type(Flank.adapters.nowMs) == "function" then return tonumber(Flank.adapters.nowMs()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Flank.enabled()
    local gate = ProjectALife.FeatureGate
    return gate == nil or type(gate.flag) ~= "function" or gate.flag("Combat_Flanking", true)
end

function Flank.reset()
    Flank.plans, Flank.contacts, Flank.cooldowns = {}, {}, {}
    Flank.adapters = {}
    for key in pairs(Flank.metrics) do Flank.metrics[key] = 0 end
end

function Flank.groupOf(actor)
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    if memory == nil then return nil end
    if type(memory.groupId) == "string" then return memory.groupId end
    return nil
end

function Flank.xyz(body)
    if body == nil or type(body.getX) ~= "function" or type(body.getY) ~= "function" or type(body.getZ) ~= "function" then
        return nil
    end
    return tonumber(body:getX()), tonumber(body:getY()), tonumber(body:getZ()) or 0
end

function Flank.alive(body)
    if body == nil then return false end
    if type(body.isDead) == "function" and body:isDead() == true then return false end
    return true
end

function Flank.members(groupId, x, y)
    if type(Flank.adapters.members) == "function" then return Flank.adapters.members(groupId, x, y) or {} end
    local tactics = ProjectALife.SquadTactics
    if tactics == nil or type(tactics.livingMembers) ~= "function" then return {} end
    local _, list = tactics.livingMembers(groupId, nil, x, y, Flank.settings.memberRadius)
    return list or {}
end

function Flank.engagedOn(uid, target)
    if type(Flank.adapters.engagedOn) == "function" then return Flank.adapters.engagedOn(uid, target) == true end
    local perception = ProjectALife.Perception
    local engaged = perception ~= nil and type(perception.engagements) == "table" and perception.engagements[uid] or nil
    return type(engaged) == "table" and engaged.target == target
end

function Flank.ranged(shell)
    if type(Flank.adapters.ranged) == "function" then return Flank.adapters.ranged(shell) == true end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.weaponFor) ~= "function" or type(combat.isRanged) ~= "function" then return false end
    local weapon = combat.weaponFor(shell)
    return weapon ~= nil and combat.isRanged(weapon) == true and (type(combat.currentAmmo) ~= "function"
        or (tonumber(combat.currentAmmo(weapon)) or 0) > 0)
end

function Flank.healthShare(shell)
    if type(Flank.adapters.health) == "function" then return tonumber(Flank.adapters.health(shell)) or 1 end
    local simulation = ProjectALife.ShellSimulation
    if simulation == nil or type(simulation.trueHealth) ~= "function" or type(simulation.maximumFor) ~= "function" then
        return 1
    end
    local ok, share = pcall(function() return simulation.trueHealth(shell) / math.max(0.01, simulation.maximumFor(shell)) end)
    return ok and tonumber(share) or 1
end

function Flank.standable(x, y, z)
    if type(Flank.adapters.standable) == "function" then return Flank.adapters.standable(x, y, z) == true end
    if type(getCell) ~= "function" then return false end
    local cell = getCell()
    if cell == nil or type(cell.getGridSquare) ~= "function" then return false end
    local square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z or 0))
    if square == nil then return false end
    if type(square.TreatAsSolidFloor) == "function" and square:TreatAsSolidFloor() ~= true then return false end
    if type(square.isSolid) == "function" and square:isSolid() == true then return false end
    if type(square.isSolidTrans) == "function" and square:isSolidTrans() == true then return false end
    if type(square.isFree) == "function" and square:isFree(false) ~= true then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.landingWater) == "function" and traversal.landingWater(square) then return false end
    return true
end

function Flank.sees(x1, y1, z1, x2, y2, z2)
    if type(Flank.adapters.sees) == "function" then return Flank.adapters.sees(x1, y1, z1, x2, y2, z2) == true end
    local sight = ProjectALife.Sight
    if sight == nil or type(sight.between) ~= "function" or type(sight.hides) ~= "function" then return false end
    local answer = sight.between(x1, y1, z1, x2, y2, z2)
    return answer ~= nil and sight.hides(answer) ~= true
end

function Flank.desiredRange(shell)
    if type(Flank.adapters.desiredRange) == "function" then return tonumber(Flank.adapters.desiredRange(shell)) or 10 end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.desiredRange) ~= "function" or type(combat.weaponFor) ~= "function" then return 10 end
    local ok, range = pcall(combat.desiredRange, combat.weaponFor(shell), shell)
    return ok and tonumber(range) or 10
end

function Flank.isPerson(target)
    if type(Flank.adapters.isPerson) == "function" then return Flank.adapters.isPerson(target) == true end
    local combat = ProjectALife.Combat
    return combat ~= nil and type(combat.kindOf) == "function" and combat.kindOf(target) ~= "zombie"
end

function Flank.support(member, target, now, durationMs)
    if type(Flank.adapters.support) == "function" then return Flank.adapters.support(member, target, now, durationMs) == true end
    local gunner = ProjectALife.ModuleGunner
    if gunner == nil or type(gunner.order) ~= "function" then return false end
    local ok, ordered = pcall(gunner.order, member.actor, member.shell, target, now,
        { support = true, durationMs = durationMs })
    return ok and ordered == true
end

function Flank.allows(actor)
    if type(Flank.adapters.allows) == "function" then return Flank.adapters.allows(actor) == true end
    local registry = ProjectALife.ModuleRegistry
    return registry == nil or type(registry.allows) ~= "function" or registry.allows(actor, "flanking") == true
end

function Flank.conductOf(actor)
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    return memory ~= nil and memory.conduct or nil
end

function Flank.rotate(dx, dy, degrees)
    local angle = math.rad(degrees)
    local c, s = math.cos(angle), math.sin(angle)
    return dx * c - dy * s, dx * s + dy * c
end

function Flank.free(member, now)
    if type(Flank.adapters.free) == "function" then return Flank.adapters.free(member, now) == true end
    local combat = ProjectALife.Combat
    return combat == nil or type(combat.squadFree) ~= "function" or combat.squadFree(member.actor, now) == true
end

function Flank.sameLevel(z1, z2)
    return math.abs((tonumber(z1) or 0) - (tonumber(z2) or 0)) < 0.4
end

function Flank.team(groupId, target, tx, ty, now, tz)
    local team = {}
    for _, member in ipairs(Flank.members(groupId, tx, ty)) do
        if member ~= nil and member.shell ~= nil and Flank.alive(member.shell)
                and Flank.engagedOn(member.uid, target) and Flank.ranged(member.shell) and Flank.free(member, now) then
            local x, y, z = Flank.xyz(member.shell)
            if x ~= nil and (tz == nil or Flank.sameLevel(z, tz)) then
                team[#team + 1] = { uid = member.uid, actor = member.actor, shell = member.shell, x = x, y = y, z = z }
            end
        end
    end
    table.sort(team, function(a, b) return tostring(a.uid) < tostring(b.uid) end)
    return team
end

function Flank.pinned(member, now)
    if type(Flank.adapters.pinned) == "function" then return Flank.adapters.pinned(member, now) == true end
    local suppression = ProjectALife.Suppression
    return suppression ~= nil and type(suppression.pinned) == "function" and suppression.pinned(member.shell, now) == true
end

function Flank.accepts(member, point, target)
    if type(Flank.adapters.accepts) == "function" then return Flank.adapters.accepts(member, point) == true end
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.positionOfferAllowed) ~= "function" then return true end
    local weapon = type(combat.weaponFor) == "function" and combat.weaponFor(member.shell) or nil
    local ok, allowed = pcall(combat.positionOfferAllowed, member.actor, member.shell, point,
        { ranged = true, weapon = weapon, target = target })
    return ok and allowed == true
end

function Flank.flankable(member, now)
    local conduct = Flank.conductOf(member.actor)
    if conduct == "sniper" or conduct == "leader" or conduct == "gunner" or conduct == "medic" then return false end
    if member.actor ~= nil and not Flank.allows(member.actor) then return false end
    if Flank.pinned(member, now) then return false end
    return Flank.healthShare(member.shell) >= Flank.settings.healthFloor
end

-- squad flank: route choice, legs, kinder aborts, local team
Flank.t1 = {
    viewCone = 60,
    aimedScale = 1.5,
    coneCost = 3,
    exposedCost = 1.5,
    travelCost = 0.1,
    perSide = 2,
    routeSamples = 2,
    legOffset = 1.5,
    minRouteTiles = 6,
    legHoldMs = 1200,
    legTries = 3,
    abortPins = 2,
    pinGapMs = 3000,
}
Flank.arrivedAt = {}

function Flank.on(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function Flank.countReason(reason)
    local by = Flank.metrics.abortedBy
    if type(by) ~= "table" then
        by = {}
        Flank.metrics.abortedBy = by
    end
    local key = tostring(reason or "unknown")
    by[key] = (by[key] or 0) + 1
end

function Flank.bump(key)
    Flank.metrics[key] = (tonumber(Flank.metrics[key]) or 0) + 1
end

function Flank.reasonText()
    local by = Flank.metrics.abortedBy
    if type(by) ~= "table" then return "" end
    local parts = {}
    for reason, count in pairs(by) do parts[#parts + 1] = tostring(reason) .. ":" .. tostring(count) end
    table.sort(parts)
    return " abortedBy=" .. table.concat(parts, ",")
end

-- MP: a plan only gives roles to bodies this machine moves
function Flank.localTeam(team)
    if not Flank.on("tactics1_team_local") then return team end
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.drivesBody) ~= "function" then return team end
    local kept = {}
    for _, member in ipairs(team) do
        if member.shell ~= nil and fence.drivesBody(member.shell) == true then
            kept[#kept + 1] = member
        else
            Flank.bump("remoteSkipped")
        end
    end
    return kept
end

-- unit facing of the target and whether it aims; nil when unknown
function Flank.facing(target)
    if type(Flank.adapters.facing) == "function" then return Flank.adapters.facing(target) end
    if target == nil or type(target.getForwardDirectionX) ~= "function" or type(target.getForwardDirectionY) ~= "function" then
        return nil
    end
    local fx, fy = tonumber(target:getForwardDirectionX()), tonumber(target:getForwardDirectionY())
    if fx == nil or fy == nil then return nil end
    local length = math.sqrt(fx * fx + fy * fy)
    if length < 0.001 then return nil end
    local aimed = type(target.isAiming) == "function" and target:isAiming() == true
    return fx / length, fy / length, aimed
end

function Flank.inView(fx, fy, tx, ty, x, y)
    if fx == nil then return false end
    local dx, dy = x - tx, y - ty
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.5 then return true end
    return (dx * fx + dy * fy) / length >= math.cos(math.rad(Flank.t1.viewCone))
end

-- route samples between the flanker and the point that the target can see
function Flank.exposure(flanker, point, tx, ty, tz)
    local hits, count = 0, Flank.t1.routeSamples
    for index = 1, count do
        local share = index / (count + 1)
        local x, y = flanker.x + (point.x - flanker.x) * share, flanker.y + (point.y - flanker.y) * share
        if Flank.sees(tx, ty, tz, x, y, tz) then hits = hits + 1 end
    end
    return hits
end

function Flank.routeScore(flanker, point, target, tx, ty, tz)
    local t = Flank.t1
    local fx, fy, aimed = Flank.facing(target)
    local cone = t.coneCost
    if aimed then cone = cone * t.aimedScale end
    local exposed = Flank.exposure(flanker, point, tx, ty, tz)
    local score = exposed * t.exposedCost
    point.inView, point.exposed = Flank.inView(fx, fy, tx, ty, point.x, point.y), exposed
    if point.inView then score = score + cone end
    local mx, my = (flanker.x + point.x) / 2, (flanker.y + point.y) / 2
    if Flank.inView(fx, fy, tx, ty, mx, my) then score = score + cone * 0.5 end
    return score + math.sqrt((point.x - flanker.x) ^ 2 + (point.y - flanker.y) ^ 2) * t.travelCost
end

-- row tactics1_flank_route: up to perSide visible points per side, lowest score wins
function Flank.pointRouted(team, flanker, target, tx, ty, tz)
    local s, t = Flank.settings, Flank.t1
    local bx, by, count = 0, 0, 0
    for _, member in ipairs(team) do
        if member.uid ~= flanker.uid then bx, by, count = bx + member.x, by + member.y, count + 1 end
    end
    if count == 0 then return nil end
    bx, by = bx / count, by / count
    local ax, ay = bx - tx, by - ty
    local length = math.sqrt(ax * ax + ay * ay)
    if length < 0.5 then return nil end
    ax, ay = ax / length, ay / length
    local cross = ax * (flanker.y - ty) - ay * (flanker.x - tx)
    local first = cross >= 0 and 1 or -1
    local radius = math.max(s.radiusMin, math.min(s.radiusMax, Flank.desiredRange(flanker.shell) * s.rangeShare))
    local best, bestScore
    for _, side in ipairs({ first, -first }) do
        local checks, found = 0, 0
        for _, degrees in ipairs(s.angles) do
            if found >= t.perSide or checks >= s.sightChecks / 2 then break end
            local dx, dy = Flank.rotate(ax, ay, side * degrees)
            local x, y = tx + dx * radius, ty + dy * radius
            if Flank.standable(x, y, tz) then
                checks = checks + 1
                if Flank.sees(x, y, tz, tx, ty, tz) then
                    found = found + 1
                    local point = { x = math.floor(x) + 0.5, y = math.floor(y) + 0.5, z = math.floor(tz or 0),
                        side = side, degrees = degrees, radius = radius }
                    local score = Flank.routeScore(flanker, point, target, tx, ty, tz)
                    if bestScore == nil or score < bestScore then best, bestScore = point, score end
                end
            end
        end
    end
    if best ~= nil then best.score = bestScore end
    return best
end

-- row tactics1_flank_bound: hidden waypoints on the arc between the flanker and the flank point
function Flank.routeFor(plan, flanker)
    local t, route = Flank.t1, {}
    local tx, ty, tz = Flank.xyz(plan.target)
    if tx == nil then return route end
    local r0x, r0y = flanker.x - tx, flanker.y - ty
    local r1x, r1y = plan.point.x - tx, plan.point.y - ty
    local d0, d1 = math.sqrt(r0x * r0x + r0y * r0y), math.sqrt(r1x * r1x + r1y * r1y)
    if d0 < 1 or d1 < 1 then return route end
    if math.sqrt((plan.point.x - flanker.x) ^ 2 + (plan.point.y - flanker.y) ^ 2) < t.minRouteTiles then return route end
    local low = Flank.desiredRange(flanker.shell) * 0.85
    local floor = low + 0.25
    local top = math.max(d0, d1) + t.legOffset
    local count = t.routeSamples
    for index = 1, count do
        local share = index / (count + 1)
        local ux, uy = r0x / d0 * (1 - share) + r1x / d1 * share, r0y / d0 * (1 - share) + r1y / d1 * share
        local length = math.sqrt(ux * ux + uy * uy)
        if length > 0.2 then
            ux, uy = ux / length, uy / length
            local radius = d0 + (d1 - d0) * share
            for _, offset in ipairs({ 0, t.legOffset }) do
                local reach = math.max(floor, radius + offset)
                local x, y = tx + ux * reach, ty + uy * reach
                if reach <= top and Flank.standable(x, y, tz) and not Flank.sees(tx, ty, tz, x, y, tz) then
                    local point = { x = math.floor(x) + 0.5, y = math.floor(y) + 0.5, z = plan.point.z }
                    local near = (point.x - tx) ^ 2 + (point.y - ty) ^ 2
                    if near >= low * low and near <= top * top and Flank.accepts(flanker, point, plan.target) then
                        route[#route + 1] = point
                        break
                    end
                end
            end
        end
    end
    return route
end

-- row tactics2_flank_leg_time: a new leg gets its own travel budget, capped from the plan start
Flank.t2 = { legSlackMs = 2000, planCapMs = 45000 }
function Flank.legTime(plan, x, y, now)
    if not Flank.on("tactics2_flank_leg_time") then return false end
    local goal = type(plan.route) == "table" and plan.route[tonumber(plan.leg) or 1] or plan.point
    if type(goal) ~= "table" or x == nil or y == nil then return false end
    local gap = math.sqrt((x - goal.x) ^ 2 + (y - goal.y) ^ 2)
    local need = now + math.floor(math.min(15000, math.max(3000, gap * 450 + 1500))) + Flank.t2.legSlackMs
    local cap = (tonumber(plan.startedAtMs) or now) + Flank.t2.planCapMs
    if need > cap then need = cap end
    if need <= (tonumber(plan.untilMs) or 0) then return false end
    plan.untilMs = need
    Flank.bump("legExtended")
    return true
end

function Flank.started(plan, flanker, now)
    if not Flank.on("tactics1_flank_bound") then return end
    plan.route, plan.leg, plan.legTries = Flank.routeFor(plan, flanker), 1, 0
    Flank.metrics.routeLegs = (tonumber(Flank.metrics.routeLegs) or 0) + #plan.route
    local voice = ProjectALife.CombatVoice
    if voice ~= nil and type(voice.say) == "function" then voice.say(flanker.shell, "FLANK_START") end
end

-- next leg offer; nil once only the flank point is left (the old offer takes over)
function Flank.legOffer(plan, shell)
    if type(plan.route) ~= "table" or not Flank.on("tactics1_flank_bound") then return nil end
    local x, y = Flank.xyz(shell)
    if x == nil then return nil end
    local t, arrive = Flank.t1, Flank.settings.arrive
    local leg = tonumber(plan.leg) or 1
    while plan.route[leg] ~= nil and (x - plan.route[leg].x) ^ 2 + (y - plan.route[leg].y) ^ 2 <= arrive * arrive do
        leg = leg + 1
    end
    if leg == plan.leg then
        plan.legTries = (tonumber(plan.legTries) or 0) + 1
        if plan.legTries > t.legTries and plan.route[leg] ~= nil then
            leg = leg + 1
            Flank.bump("legSkipped")
        end
    end
    local now = Flank.nowMs()
    if leg ~= plan.leg or plan.legAtMs == nil then
        plan.leg, plan.legAtMs, plan.legTries = leg, now, 1
        Flank.legTime(plan, x, y, now)
        plan.supportAtMs = now
        if Flank.supportBase(plan, now) > 0 then Flank.bump("legSupport") end
    end
    local goal = plan.route[leg]
    if goal == nil then return nil end
    Flank.metrics.offers = Flank.metrics.offers + 1
    local gap = math.sqrt((x - goal.x) ^ 2 + (y - goal.y) ^ 2)
    return { x = goal.x, y = goal.y, z = goal.z, reason = "flank_move", pace = "run", holdMs = t.legHoldMs,
        legMs = math.floor(math.min(15000, math.max(3000, gap * 450 + 1500))), flank = true, leg = leg }
end

-- abort reason for a flanker under fire or low on ammo; nil keeps the plan (row tactics1_flank_keep)
function Flank.pressure(plan, shell, context, now)
    local why = "low_ammo"
    if context.suppressed == true then
        why = "hit"
        if Flank.pinned({ shell = shell }, now) then why = "pinned" end
    end
    if not Flank.on("tactics1_flank_keep") then return why end
    if context.suppressed ~= true then
        Flank.bump("keptLowAmmo")
        return nil
    end
    local t = Flank.t1
    local last = tonumber(plan.pinAtMs)
    if last == nil or now - last >= t.pinGapMs then
        plan.pins, plan.pinAtMs = (tonumber(plan.pins) or 0) + 1, now
        plan.supportAtMs = now
        plan.pinCovered = Flank.supportBase(plan, now) > 0
    end
    if plan.pins >= t.abortPins then return why end
    if plan.pinCovered ~= true then return why .. "_alone" end
    Flank.bump("keptPinned")
    return nil
end

function Flank.pointFor(team, flanker, target, tx, ty, tz)
    if Flank.on("tactics1_flank_route") then return Flank.pointRouted(team, flanker, target, tx, ty, tz) end
    local s = Flank.settings
    local bx, by, count = 0, 0, 0
    for _, member in ipairs(team) do
        if member.uid ~= flanker.uid then bx, by, count = bx + member.x, by + member.y, count + 1 end
    end
    if count == 0 then return nil end
    bx, by = bx / count, by / count
    local ax, ay = bx - tx, by - ty
    local length = math.sqrt(ax * ax + ay * ay)
    if length < 0.5 then return nil end
    ax, ay = ax / length, ay / length
    local cross = ax * (flanker.y - ty) - ay * (flanker.x - tx)
    local first = cross >= 0 and 1 or -1
    local desired = Flank.desiredRange(flanker.shell)
    local radius = math.max(s.radiusMin, math.min(s.radiusMax, desired * s.rangeShare))
    local checks = 0
    for _, side in ipairs({ first, -first }) do
        for _, degrees in ipairs(s.angles) do
            local dx, dy = Flank.rotate(ax, ay, side * degrees)
            local x, y = tx + dx * radius, ty + dy * radius
            if Flank.standable(x, y, tz) and checks < s.sightChecks then
                checks = checks + 1
                if Flank.sees(x, y, tz, tx, ty, tz) then
                    return { x = math.floor(x) + 0.5, y = math.floor(y) + 0.5, z = math.floor(tz or 0),
                        side = side, degrees = degrees, radius = radius }
                end
            end
        end
    end
    return nil
end

function Flank.chooseFlanker(team, target, tx, ty, tz, now)
    local best, bestPoint, bestScore
    for _, member in ipairs(team) do
        if Flank.flankable(member, now) then
            local point = Flank.pointFor(team, member, target, tx, ty, tz)
            if point ~= nil and Flank.accepts(member, point, target) then
                local score = math.sqrt((member.x - point.x) ^ 2 + (member.y - point.y) ^ 2)
                if ProjectALife.Nerve ~= nil then score = ProjectALife.Nerve.flankScore(member, score) end
                if bestScore == nil or score < bestScore then best, bestPoint, bestScore = member, point, score end
            end
        end
    end
    return best, bestPoint
end

function Flank.contactAge(groupId, target, now)
    local row = Flank.contacts[groupId]
    if row == nil then
        row = {}
        Flank.contacts[groupId] = row
    end
    local entry = row[target]
    if entry == nil or now - entry.lastMs > Flank.settings.contactIdleMs then
        entry = { sinceMs = now, lastMs = now }
        row[target] = entry
    end
    entry.lastMs = now
    return now - entry.sinceMs
end

function Flank.busy(groupId)
    return groupId ~= nil and Flank.plans[groupId] ~= nil
end

function Flank.isFlanker(actor)
    local group = Flank.groupOf(actor)
    local plan = group ~= nil and Flank.plans[group] or nil
    return plan ~= nil and plan.flankerUid == actor.uid
end

function Flank.finish(groupId, reason, now)
    local plan = Flank.plans[groupId]
    if plan == nil then return false end
    Flank.plans[groupId] = nil
    local s = Flank.settings
    Flank.cooldowns[groupId] = now + (reason == "arrived" and s.cooldownMs or s.failCooldownMs)
    if reason == "arrived" then
        Flank.metrics.arrived = Flank.metrics.arrived + 1
        Flank.arrivedAt[groupId] = now
    elseif reason == "timeout" then
        Flank.metrics.timedOut = Flank.metrics.timedOut + 1
    else
        Flank.metrics.aborted = Flank.metrics.aborted + 1
        Flank.countReason(reason)
    end
    return true
end

function Flank.arrived(plan, shell)
    local x, y, z = Flank.xyz(shell)
    if x == nil then return false end
    local gap = math.sqrt((x - plan.point.x) ^ 2 + (y - plan.point.y) ^ 2)
    return gap <= Flank.settings.arrive and Flank.sameLevel(z, plan.point.z)
end

function Flank.offerFor(plan, shell)
    local leg = Flank.legOffer(plan, shell)
    if leg ~= nil then return leg end
    local x, y = Flank.xyz(shell)
    if x == nil then return nil end
    local gap = math.sqrt((x - plan.point.x) ^ 2 + (y - plan.point.y) ^ 2)
    if Flank.arrived(plan, shell) then return nil end
    Flank.metrics.offers = Flank.metrics.offers + 1
    return { x = plan.point.x, y = plan.point.y, z = plan.point.z, reason = "flank_move",
        pace = gap > 5 and "run" or "walk", holdMs = 6000,
        legMs = math.floor(math.min(15000, math.max(3000, gap * 450 + 1500))), flank = true }
end

function Flank.supportBase(plan, now)
    local s = Flank.settings
    if now < (plan.supportAtMs or 0) then return 0 end
    plan.supportAtMs = now + s.supportMs
    local ordered = 0
    for _, member in ipairs(plan.base or {}) do
        if ordered >= s.supportMembers then break end
        if member.shell ~= nil and Flank.alive(member.shell) and not Flank.pinned(member, now)
                and Flank.support(member, plan.target, now, s.supportMs) then
            ordered = ordered + 1
        end
    end
    Flank.metrics.support = Flank.metrics.support + ordered
    return ordered
end

function Flank.offer(actor, shell, context)
    if type(actor) ~= "table" or type(context) ~= "table" or context.ranged ~= true then return nil end
    local target = context.target
    if target == nil or not Flank.enabled() or not Flank.isPerson(target) then return nil end
    if context.hurt == true or context.reloading == true then return nil end
    local groupId = Flank.groupOf(actor)
    if groupId == nil then return nil end
    local now = tonumber(context.now) or Flank.nowMs()
    local plan = Flank.plans[groupId]
    if plan ~= nil then
        if now >= plan.untilMs then
            Flank.finish(groupId, "timeout", now)
            return nil
        end
        if plan.flankerUid ~= actor.uid then return nil end
        if plan.target ~= target then
            Flank.finish(groupId, "target_changed", now)
            return nil
        end
        if context.suppressed == true or context.lowAmmo == true then
            local why = Flank.pressure(plan, shell, context, now)
            if why ~= nil then
                Flank.finish(groupId, why, now)
                return nil
            end
        end
        local offer = Flank.offerFor(plan, shell)
        if offer == nil then Flank.finish(groupId, "arrived", now) end
        return offer
    end
    if now < (Flank.cooldowns[groupId] or 0) then return nil end
    local distance = tonumber(context.distance) or 0
    local s = Flank.settings
    if distance < s.minRange or distance > s.maxRange then return nil end
    local gate = s.stalemateMs
    if ProjectALife.CombatAlive ~= nil then gate = ProjectALife.CombatAlive.flankStalemate(gate, groupId, target) end
    if ProjectALife.Nerve ~= nil then gate = ProjectALife.Nerve.flankGate(gate, actor, groupId, target, now) end
    if Flank.contactAge(groupId, target, now) < gate then return nil end
    local tx, ty, tz = Flank.xyz(target)
    if tx == nil then return nil end
    local team = Flank.team(groupId, target, tx, ty, now, tz)
    team = Flank.localTeam(team)
    if #team < s.minTeam then return nil end
    local flanker, point = Flank.chooseFlanker(team, target, tx, ty, tz, now)
    if flanker == nil then
        Flank.metrics.noPoint = Flank.metrics.noPoint + 1
        Flank.cooldowns[groupId] = now + s.failCooldownMs
        return nil
    end
    local base = {}
    for _, member in ipairs(team) do
        if member.uid ~= flanker.uid then base[#base + 1] = member end
    end
    plan = { group = groupId, target = target, flankerUid = flanker.uid, flankerShell = flanker.shell,
        point = point, base = base, startedAtMs = now, untilMs = now + s.planMs, supportAtMs = now }
    Flank.plans[groupId] = plan
    Flank.metrics.plans = Flank.metrics.plans + 1
    Flank.started(plan, flanker, now)
    Flank.supportBase(plan, now)
    if flanker.uid ~= actor.uid then return nil end
    return Flank.offerFor(plan, shell)
end

function Flank.sweep(now)
    now = tonumber(now) or Flank.nowMs()
    if now < (Flank.sweepAtMs or 0) then return 0 end
    Flank.sweepAtMs = now + Flank.settings.sweepMs
    local work = 0
    for groupId, plan in pairs(Flank.plans) do
        work = work + 1
        if now >= plan.untilMs then
            Flank.finish(groupId, "timeout", now)
        elseif not Flank.alive(plan.target) or not Flank.alive(plan.flankerShell) then
            Flank.finish(groupId, "lost", now)
        else
            if Flank.arrived(plan, plan.flankerShell) then
                Flank.finish(groupId, "arrived", now)
            else
                Flank.supportBase(plan, now)
            end
        end
    end
    local keep = Flank.settings.keepMs
    for groupId, untilMs in pairs(Flank.cooldowns) do
        if now >= untilMs + keep then Flank.cooldowns[groupId] = nil end
    end
    for groupId, row in pairs(Flank.contacts) do
        local live = false
        for target, entry in pairs(row) do
            if now - entry.lastMs > keep then row[target] = nil else live = true end
        end
        if not live then Flank.contacts[groupId] = nil end
    end
    return work
end

function Flank.forget(actor)
    local groupId = Flank.groupOf(actor)
    local plan = groupId ~= nil and Flank.plans[groupId] or nil
    if plan ~= nil and plan.flankerUid == actor.uid then Flank.finish(groupId, "forget", Flank.nowMs()) end
end

function Flank.qaLine()
    local m = Flank.metrics
    local live = 0
    for _ in pairs(Flank.plans) do live = live + 1 end
    return "[ALIFE-QA] FlankPlan: plans=" .. m.plans .. " live=" .. live .. " arrived=" .. m.arrived
        .. " timedOut=" .. m.timedOut .. " aborted=" .. m.aborted .. " noPoint=" .. m.noPoint
        .. " support=" .. m.support .. " offers=" .. m.offers .. Flank.reasonText()
end

function Flank.onTick()
    Flank.sweep(Flank.nowMs())
end

if type(Events) == "table" and Events.OnTick ~= nil and type(Events.OnTick.Add) == "function" then
    if ProjectALife.Handlers ~= nil then ProjectALife.Handlers.add("OnTick", "ALifeFlankPlan", Flank.onTick) else Events.OnTick.Add(Flank.onTick) end
end

return Flank
