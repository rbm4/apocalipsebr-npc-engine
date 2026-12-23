require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Senses/ALifeSight"
require "ProjectALife/Combat/ALifeCombatCore"
require "ProjectALife/Combat/ALifeCombatApproach"
require "ProjectALife/Combat/ALifeFlankPlan"
require "ProjectALife/Behaviours/ALifeModuleCover"

ProjectALife = ProjectALife or {}

local Life = {
    settings = {
        strafeMinRange = 5,
        strafeStep = 1.4,
        strafeGapMs = 2200,
        strafeJitterMs = 1800,
        strafeShots = 1,
        strafeLegMs = 1400,
        reactMs = 1800,
        reactStep = 3.0,
        reactGapMs = 900,
        laneAfterMs = 700,
        laneGapMs = 1000,
        laneRadius = 7,
        laneRays = 18,
        laneLegMs = 4000,
        coverGapMs = 6000,
        coverExposedMs = 2200,
        coverHoldMs = 3000,
        coverEngagedMs = 8000,
        flankStalemateMs = 1800,
        anchorGapScale = 2.2,
        anchorStepScale = 0.6,
        rearGapScale = 1.6,
        roleRefreshMs = 1500,
        lowAmmoShare = 0.25,
        lowAmmoBurst = 2,
        runBeyond = 3.5,
        dodgeRange = 6,
        farRange = 22,
        pressMs = 6000,
        commitSteps = 3,
        flipHoldMs = 9000,
        coverCommitMs = 5000,
        allyClear = 1.3,
    },
    metrics = { offers = 0, steps = 0, reacts = 0, lanes = 0, laneNone = 0, covers = 0, noPoint = 0, anchors = 0, mobiles = 0,
        solos = 0, rears = 0, lowAmmoBursts = 0 },
    adapters = {},
    roleBook = {},
    saved = {},
}
ProjectALife.CombatLife = Life

Life.rows = { "combat_life_move", "combat_life_cover", "combat_life_flank", "combat_life_roles", "combat_life_lane", "combat_life_fire", "combat_life_standoff" }

function Life.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function Life.nowMs()
    if type(Life.adapters.nowMs) == "function" then return tonumber(Life.adapters.nowMs()) or 0 end
    return ProjectALife.Combat.nowMs()
end

function Life.reset()
    Life.roleBook = {}
    for key in pairs(Life.metrics) do Life.metrics[key] = 0 end
    Life.restore()
end

function Life.roll(limit)
    if type(Life.adapters.roll) == "function" then return Life.adapters.roll(limit) end
    if type(ZombRand) == "function" then return ZombRand(limit) end
    return 0
end

function Life.xy(body)
    if body == nil or type(body.getX) ~= "function" or type(body.getY) ~= "function" then return nil end
    return tonumber(body:getX()), tonumber(body:getY()), type(body.getZ) == "function" and tonumber(body:getZ()) or 0
end

function Life.sees(x, y, z, tx, ty, tz)
    if type(Life.adapters.sees) == "function" then return Life.adapters.sees(x, y, z, tx, ty, tz) == true end
    local sight = ProjectALife.Sight
    if sight == nil or type(sight.between) ~= "function" or type(sight.hides) ~= "function" then return true end
    local answer = sight.between(x, y, z, tx, ty, tz)
    return answer ~= nil and sight.hides(answer) ~= true
end

function Life.walkable(shell, sx, sy, x, y, z)
    if type(Life.adapters.walkable) == "function" then return Life.adapters.walkable(shell, sx, sy, x, y, z) == true end
    local combat = ProjectALife.Combat
    return combat.walkableSquare(shell, x, y, z) == true and combat.walkLegClear(sx, sy, x, y, z) == true
end

function Life.allowed(actor, shell, point, target, weapon)
    if type(Life.adapters.allowed) == "function" then return Life.adapters.allowed(actor, shell, point, target, weapon) == true end
    local combat = ProjectALife.Combat
    return combat.positionOfferAllowed(actor, shell, point, { ranged = true, weapon = weapon, target = target }) == true
end

function Life.sync()
    local cover = ProjectALife.ModuleCover
    local flank = ProjectALife.FlankPlan
    local saved = Life.saved
    local s = Life.settings
    if cover ~= nil and type(cover.settings) == "table" then
        if Life.on("combat_life_cover") then
            if saved.coverEngaged == nil then saved.coverEngaged = cover.settings.engagedIntervalMs end
            cover.settings.engagedIntervalMs = s.coverEngagedMs
        elseif saved.coverEngaged ~= nil then
            cover.settings.engagedIntervalMs, saved.coverEngaged = saved.coverEngaged, nil
        end
    end
    if flank ~= nil and type(flank.settings) == "table" then
        if Life.on("combat_life_flank") then
            if saved.stalemate == nil then saved.stalemate = flank.settings.stalemateMs end
            flank.settings.stalemateMs = s.flankStalemateMs
        elseif saved.stalemate ~= nil then
            flank.settings.stalemateMs, saved.stalemate = saved.stalemate, nil
        end
    end
end

function Life.restore()
    local cover = ProjectALife.ModuleCover
    local flank = ProjectALife.FlankPlan
    local saved = Life.saved
    if saved.coverEngaged ~= nil and cover ~= nil then cover.settings.engagedIntervalMs = saved.coverEngaged end
    if saved.stalemate ~= nil and flank ~= nil then flank.settings.stalemateMs = saved.stalemate end
    saved.coverEngaged, saved.stalemate = nil, nil
end

function Life.role(actor, target, now)
    if not Life.on("combat_life_roles") then return "solo" end
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    local group = memory ~= nil and memory.groupId or nil
    if type(group) ~= "string" then return "solo" end
    local flank = ProjectALife.FlankPlan
    local book = Life.roleBook[group]
    if book == nil or now - book.atMs >= Life.settings.roleRefreshMs or book.target ~= target then
        book = book or {}
        book.atMs, book.target = now, target
        book.order, book.count = {}, 0
        local tx, ty = Life.xy(target)
        local first
        if tx ~= nil then
            local list = flank.members(group, tx, ty)
            for index = 1, #list do
                local member = list[index]
                if member ~= nil and member.shell ~= nil and flank.alive(member.shell) and flank.engagedOn(member.uid, target) then
                    local conduct = flank.conductOf(member.actor)
                    local kind = "mobile"
                    if conduct == "sniper" or conduct == "gunner" or conduct == "leader" then
                        kind = "anchor"
                    elseif conduct == "medic" then
                        kind = "rear"
                    end
                    book.order[member.uid] = kind
                    book.count = book.count + 1
                    if kind == "mobile" and (first == nil or tostring(member.uid) < first) then first = tostring(member.uid) end
                end
            end
            if first ~= nil and book.count >= 3 then book.order[first] = "anchor" end
        end
        Life.roleBook[group] = book
    end
    if book.count < 2 then return "solo" end
    return book.order[actor.uid] or "solo"
end

function Life.noteRole(role)
    local m = Life.metrics
    if role == "anchor" then m.anchors = m.anchors + 1
    elseif role == "rear" then m.rears = m.rears + 1
    elseif role == "mobile" then m.mobiles = m.mobiles + 1
    else m.solos = m.solos + 1 end
end

function Life.tangent(sx, sy, tx, ty, side, step)
    local dx, dy = sx - tx, sy - ty
    local radius = math.sqrt(dx * dx + dy * dy)
    if radius < 0.5 then return nil end
    local angle = side * step / radius
    local c, s = math.cos(angle), math.sin(angle)
    return tx + dx * c - dy * s, ty + dx * s + dy * c
end

function Life.allies(actor, tx, ty)
    if type(Life.adapters.allies) == "function" then return Life.adapters.allies(actor, tx, ty) or {} end
    local memory = type(actor) == "table" and type(actor.memory) == "table" and actor.memory or nil
    local group = memory ~= nil and memory.groupId or nil
    if type(group) ~= "string" then return {} end
    return ProjectALife.FlankPlan.members(group, tx, ty) or {}
end

function Life.crossesAlly(actor, list, x, y, tx, ty)
    local dx, dy = tx - x, ty - y
    local length = dx * dx + dy * dy
    if length < 1 then return false end
    local clear = Life.settings.allyClear
    for index = 1, #list do
        local member = list[index]
        if member ~= nil and member.uid ~= actor.uid then
            local mx, my = member.x, member.y
            if mx == nil and member.shell ~= nil then mx, my = Life.xy(member.shell) end
            if mx ~= nil then
                local t = ((mx - x) * dx + (my - y) * dy) / length
                if t > 0 and t < 1 then
                    local ox, oy = x + dx * t - mx, y + dy * t - my
                    if ox * ox + oy * oy < clear * clear then return true end
                end
            end
        end
    end
    return false
end

function Life.candidate(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, side, step, keepSight, allies)
    local x, y = Life.tangent(sx, sy, tx, ty, side, step)
    if x == nil then return nil end
    x, y = math.floor(x) + 0.5, math.floor(y) + 0.5
    if (x - sx) ^ 2 + (y - sy) ^ 2 < 1 then return nil end
    if allies ~= nil and Life.crossesAlly(actor, allies, x, y, tx, ty) then return nil end
    if not Life.walkable(shell, sx, sy, x, y, sz) then return nil end
    if keepSight and not Life.sees(x, y, sz, tx, ty, tz) then return nil end
    local point = { x = x, y = y, z = sz }
    if not Life.allowed(actor, shell, point, target, weapon) then return nil end
    return point
end

function Life.stepOffer(actor, shell, target, weapon, aim, now, distance, role, mode)
    local s = Life.settings
    local data = ProjectALife.Combat.dataOf(shell)
    local hitAt = data ~= nil and tonumber(data.ProjectALifeLastHitAtMs) or nil
    local reacting = Life.on("combat_life_move") and hitAt ~= nil and now - hitAt <= s.reactMs and aim.lifeReactHit ~= hitAt
    local gap = s.strafeGapMs
    if role == "anchor" then gap = gap * s.anchorGapScale elseif role == "rear" then gap = gap * s.rearGapScale end
    if not reacting then
        if mode == "react" then return nil end
        if not Life.on("combat_life_move") or aim.hasFired ~= true then return nil end
        if distance < s.strafeMinRange or distance > s.farRange then return nil end
        if ProjectALife.Combat.targetIsGunman(target) ~= true then return nil end
        if distance > s.dodgeRange then
            local pressed = hitAt ~= nil and now - hitAt <= s.pressMs
            if not pressed and not ProjectALife.Combat.underFire(shell, now) then return nil end
        end
        if now < (aim.lifeNextAtMs or 0) then return nil end
        if (aim.lifeShots or 0) < s.strafeShots then return nil end
    else
        aim.lifeReactHit = hitAt
    end
    local sx, sy, sz = Life.xy(shell)
    local tx, ty, tz = Life.xy(target)
    if sx == nil or tx == nil then return nil end
    local step = reacting and s.reactStep or s.strafeStep
    if role == "anchor" and not reacting then step = step * s.anchorStepScale end
    if aim.lifeSide == nil then
        aim.lifeSide = Life.roll(2) == 0 and 1 or -1
        aim.lifeSteps, aim.lifeFlipAtMs = 0, now + s.flipHoldMs
    end
    local first = aim.lifeSide
    if not reacting and (aim.lifeSteps or 0) >= s.commitSteps and now >= (aim.lifeFlipAtMs or 0) then first = -first end
    local allies = Life.allies(actor, tx, ty)
    local point = Life.candidate(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, first, step, true, allies)
    local side = first
    if point == nil then
        side = -first
        point = Life.candidate(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, side, step, true, allies)
    end
    aim.lifeNextAtMs = now + gap + Life.roll(s.strafeJitterMs + 1)
    aim.lifeShots = 0
    if point == nil then
        Life.metrics.noPoint = Life.metrics.noPoint + 1
        return nil
    end
    if side ~= aim.lifeSide then aim.lifeSteps, aim.lifeFlipAtMs = 0, now + s.flipHoldMs end
    aim.lifeSide = side
    aim.lifeSteps = (aim.lifeSteps or 0) + 1
    point.reason = reacting and "life_react" or "life_step"
    point.pace = "walk"
    point.legMs = s.strafeLegMs
    if reacting then Life.metrics.reacts = Life.metrics.reacts + 1 else Life.metrics.steps = Life.metrics.steps + 1 end
    return point
end

function Life.offer(actor, shell, target, weapon, aim, now, distance, mode)
    if type(aim) ~= "table" or target == nil or weapon == nil then return nil end
    if not (Life.on("combat_life_move")) then return nil end
    local combat = ProjectALife.Combat
    if combat.kindOf(target) == "zombie" or combat.targetIsDown(target) then return nil end
    if combat.stackHeld(shell, now) or combat.pushActive(actor) or combat.limping(shell) == true then return nil end
    if combat.currentAmmo(weapon) <= 0 then return nil end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and flank.isFlanker(actor) then return nil end
    Life.sync()
    Life.metrics.offers = Life.metrics.offers + 1
    local role = Life.role(actor, target, now)
    local point = Life.stepOffer(actor, shell, target, weapon, aim, now, distance, role, mode)
    if point ~= nil then Life.noteRole(role) end
    return point
end

function Life.shot(aim)
    if type(aim) == "table" then aim.lifeShots = (aim.lifeShots or 0) + 1 end
end

function Life.laneOffer(actor, shell, target, weapon, aim, now, distance)
    if not Life.on("combat_life_lane") or type(aim) ~= "table" then return nil end
    local s = Life.settings
    if now < (aim.lifeLaneAtMs or 0) then return nil end
    local combat = ProjectALife.Combat
    if combat.kindOf(target) == "zombie" or combat.targetIsDown(target) then return nil end
    aim.lifeLaneAtMs = now + s.laneGapMs
    local sx, sy, sz = Life.xy(shell)
    local tx, ty, tz = Life.xy(target)
    if sx == nil or tx == nil then return nil end
    Life.sync()
    local best, bestCost
    local rays = 0
    local ring = 1.5
    while ring <= s.laneRadius and rays < s.laneRays do
        for bearing = 0, 7 do
            local angle = bearing * 0.7853981634
            local x = math.floor(sx + 0.5 + math.cos(angle) * ring) + 0.5
            local y = math.floor(sy + 0.5 + math.sin(angle) * ring) + 0.5
            if rays < s.laneRays and ((x - sx) ^ 2 + (y - sy) ^ 2) >= 1 then
                rays = rays + 1
                if Life.sees(x, y, sz, tx, ty, tz) and Life.walkable(shell, sx, sy, x, y, sz) then
                    local cost = ring + 0.25 * math.sqrt((x - tx) ^ 2 + (y - ty) ^ 2) / math.max(1, distance)
                    if bestCost == nil or cost < bestCost then
                        local point = { x = x, y = y, z = sz }
                        if Life.allowed(actor, shell, point, target, weapon) then best, bestCost = point, cost end
                    end
                end
            end
        end
        if best ~= nil then break end
        ring = ring + 1.5
    end
    if best == nil then
        Life.metrics.laneNone = Life.metrics.laneNone + 1
        return nil
    end
    best.reason = "life_lane"
    best.pace = "walk"
    best.legMs = s.laneLegMs
    Life.metrics.lanes = Life.metrics.lanes + 1
    return best
end

function Life.coverOffer(actor, shell, target, weapon, aim, now, distance, hurt)
    if not Life.on("combat_life_cover") or type(aim) ~= "table" then return nil end
    local s = Life.settings
    local combat = ProjectALife.Combat
    if now < (aim.lifeCoverAtMs or 0) then return nil end
    if combat.kindOf(target) == "zombie" or combat.targetIsGunman(target) ~= true then return nil end
    if distance == nil or distance < 6 then return nil end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and flank.isFlanker(actor) then return nil end
    local data = combat.dataOf(shell)
    local hitAt = data ~= nil and tonumber(data.ProjectALifeLastHitAtMs) or nil
    local struck = hitAt ~= nil and now - hitAt <= s.reactMs
    if not struck and not combat.underFire(shell, now) then return nil end
    aim.lifeCoverAtMs = now + s.coverGapMs
    Life.sync()
    local cover = ProjectALife.ModuleCover
    local acceptPeek = function(point)
        return combat.positionOfferAllowed(actor, shell, point, { ranged = true, weapon = weapon, target = target })
    end
    local point = cover.find(shell, target, { range = combat.holdReach(weapon, shell, target) or 0, peek = true, corner = true,
        acceptPeek = acceptPeek })
    if point == nil then return nil end
    point.reason = "life_cover"
    point.holdMs = s.coverHoldMs
    point.pace = point.toSelf > s.runBeyond and "run" or "walk"
    if point.peek ~= nil then
        point.maneuver = true
        point.holdMs = cover.settings.peekHoldMs
        point.legMs = cover.settings.peekLegMs
    end
    aim.lifeNextAtMs = math.max(aim.lifeNextAtMs or 0, now + s.coverCommitMs)
    Life.metrics.covers = Life.metrics.covers + 1
    return point
end

function Life.burstRounds(shell, weapon, rounds)
    if not Life.on("combat_life_fire") or weapon == nil or type(weapon.getMaxAmmo) ~= "function" then return rounds end
    local combat = ProjectALife.Combat
    local capacity = tonumber(weapon:getMaxAmmo()) or 0
    local current = combat.currentAmmo(weapon)
    if capacity <= 1 or current <= 0 or current > capacity * Life.settings.lowAmmoShare then return rounds end
    if rounds >= 999 and type(combat.burstRowOn) == "function" and combat.burstRowOn("combat_burst_doctrine") then return rounds end
    if rounds > Life.settings.lowAmmoBurst then
        Life.metrics.lowAmmoBursts = Life.metrics.lowAmmoBursts + 1
        return Life.settings.lowAmmoBurst
    end
    return rounds
end

function Life.qaLine()
    local m = Life.metrics
    return "[ALIFE-QA] CombatLife: offers=" .. m.offers .. " steps=" .. m.steps .. " reacts=" .. m.reacts .. " lanes=" .. m.lanes
        .. " laneNone=" .. m.laneNone .. " covers=" .. m.covers .. " noPoint=" .. m.noPoint .. " anchors=" .. m.anchors
        .. " mobiles=" .. m.mobiles .. " solos=" .. m.solos .. " rears=" .. m.rears .. " lowAmmoBursts=" .. m.lowAmmoBursts
end

return Life
