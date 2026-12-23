require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Combat/ALifeCombatCore"
require "ProjectALife/Combat/ALifeCombatApproach"
require "ProjectALife/Combat/ALifeCombatLife"
require "ProjectALife/Combat/ALifeFireControl"
require "ProjectALife/Combat/ALifeFlankPlan"

ProjectALife = ProjectALife or {}

local Man = {
    settings = {
        laneRings = { 1.5, 2.5, 3.5, 5, 6.5 },
        ignoreMs = 2500,
        laneBearings = 12,
        laneRays = 10,
        laneRetryMs = 500,
        laneMinMs = 1200,
        laneLegMs = 4500,
        laneSettleMs = 2000,
        boundFirstMs = 2500,
        boundGapMs = 3500,
        boundJitterMs = 1500,
        boundMinMs = 1400,
        boundLegMs = 2800,
        boundSettleMs = 2200,
        boundStep = 2.8,
        boundMinRange = 5,
        boundMaxRange = 24,
        boundPressMs = 2500,
        boundPressGapMs = 2500,
        allySpace = 1.6,
        advanceSlack = 3,
        rangeKeep = 1.5,
        fightIdleMs = 12000,
        checkMs = 600,
    },
    metrics = { lanes = 0, laneNone = 0, laneDelayMs = 0, bounds = 0, boundNone = 0, kept = 0, cancelled = 0, arrived = 0,
        anchors = 0, bounders = 0, solos = 0, waits = 0, rays = 0, searches = 0 },
    fights = {},
    rows = { lane = "combat3_lane", bound = "combat3_bound" },
}
ProjectALife.CombatManeuver = Man

function Man.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled(name) == true
end

function Man.reset()
    Man.fights = {}
    for key in pairs(Man.metrics) do Man.metrics[key] = 0 end
end

function Man.life()
    return ProjectALife.CombatLife
end

function Man.hash(text)
    local value = 7
    text = tostring(text)
    for index = 1, #text do value = (value * 31 + string.byte(text, index)) % 100003 end
    return value
end

function Man.fightFor(actor, target, now)
    local memory = type(actor.memory) == "table" and actor.memory or {}
    local key = type(memory.groupId) == "string" and memory.groupId or actor.uid
    local fight = Man.fights[key]
    if fight == nil or fight.target ~= target or now - fight.lastMs > Man.settings.fightIdleMs or now < fight.lastMs then
        fight = { target = target, startMs = now, lastMs = now, roles = {}, count = -1, rosterAt = -1e12 }
        Man.fights[key] = fight
    end
    fight.lastMs = now
    if type(memory.groupId) ~= "string" then
        fight.roles[actor.uid] = "solo"
        return fight
    end
    if now - fight.rosterAt >= 1500 then
        fight.rosterAt = now
        local life = Man.life()
        local flank = ProjectALife.FlankPlan
        local tx, ty = life.xy(target)
        local engaged, count = {}, 0
        if tx ~= nil then
            local list = flank.members(memory.groupId, tx, ty)
            for index = 1, #list do
                local member = list[index]
                if member ~= nil and member.shell ~= nil and flank.alive(member.shell) and flank.engagedOn(member.uid, target) then
                    count = count + 1
                    engaged[count] = member
                end
            end
        end
        if count ~= fight.count then
            fight.count = count
            fight.roles = {}
            local anchor, anchorRank
            for index = 1, count do
                local member = engaged[index]
                local conduct = flank.conductOf(member.actor)
                local rank = (conduct == "sniper" or conduct == "gunner" or conduct == "leader" or conduct == "medic") and 0 or 1
                local uid = tostring(member.uid)
                if anchor == nil or rank < anchorRank or (rank == anchorRank and uid < anchor) then anchor, anchorRank = uid, rank end
            end
            for index = 1, count do
                local uid = tostring(engaged[index].uid)
                local conduct = flank.conductOf(engaged[index].actor)
                if count >= 2 and (uid == anchor or conduct == "medic") then fight.roles[uid] = "anchor"
                elseif count >= 2 then fight.roles[uid] = "bounder"
                else fight.roles[uid] = "solo" end
            end
        end
    end
    return fight
end

function Man.roleOf(fight, actor)
    return fight.roles[tostring(actor.uid)] or "solo"
end

function Man.noteRole(role)
    local m = Man.metrics
    if role == "anchor" then m.anchors = m.anchors + 1 elseif role == "bounder" then m.bounders = m.bounders + 1 else m.solos = m.solos + 1 end
end

function Man.carBlocked(x, y, z, tx, ty, tz)
    local combat = ProjectALife.Combat
    return type(combat.vehicleBlocks) == "function" and combat.vehicleBlocks(x, y, z, tx, ty, tz) == true
end

function Man.allyBlocked(shell, x, y, z, tx, ty)
    local control = ProjectALife.FireControl
    return control ~= nil and control.allyBlocks(shell, x, y, tx, ty, z) == true
end

function Man.nearAlly(actor, list, x, y)
    local space = Man.settings.allySpace
    for index = 1, #list do
        local member = list[index]
        if member ~= nil and member.uid ~= actor.uid and member.shell ~= nil then
            local mx, my = Man.life().xy(member.shell)
            if mx ~= nil and (mx - x) ^ 2 + (my - y) ^ 2 < space * space then return true end
        end
    end
    return false
end

function Man.firingTile(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, x, y, allies, budget)
    local life = Man.life()
    if not life.walkable(shell, sx, sy, x, y, sz) then return false end
    if Man.carBlocked(x, y, sz, tx, ty, tz) then return false end
    if allies ~= nil and (life.crossesAlly(actor, allies, x, y, tx, ty) or Man.nearAlly(actor, allies, x, y)) then return false end
    if Man.allyBlocked(shell, x, y, sz, tx, ty) then return false end
    if not life.allowed(actor, shell, { x = x, y = y, z = sz }, target, weapon) then return false end
    if budget.left <= 0 then return false end
    budget.left = budget.left - 1
    Man.metrics.rays = Man.metrics.rays + 1
    return life.sees(x, y, sz, tx, ty, tz)
end

function Man.begin(aim, kind, point, now, minMs, legMs, target)
    aim.man3 = { kind = kind, goal = point, startMs = now, minMs = minMs, untilMs = now + legMs, target = target, checkAt = now + minMs }
    point.legMs = legMs
    return point
end

function Man.done(shell, aim, reason, now, settleMs)
    local m = aim.man3
    aim.man3 = nil
    local metrics = Man.metrics
    if reason == "arrived" then metrics.arrived = metrics.arrived + 1 else metrics.cancelled = metrics.cancelled + 1 end
    local key = "end_" .. tostring(reason)
    metrics[key] = (metrics[key] or 0) + 1
    aim.man3CoolUntil = math.max(aim.man3CoolUntil or 0, now + (settleMs or 0))
    aim.vehicleSinceMs = nil
    if reason ~= "arrived" and m ~= nil then
        local combat = ProjectALife.Combat
        combat.cancelPath(shell)
        combat.pathRequests[shell] = nil
    end
end

function Man.keep(shell, aim, target, now)
    local m = aim.man3
    if m == nil then return true end
    if m.target ~= target then
        Man.done(shell, aim, "retarget", now, 0)
        return false
    end
    if now < m.startMs + m.minMs or now < m.checkAt then return true end
    m.checkAt = now + Man.settings.checkMs
    local combat = ProjectALife.Combat
    local life = Man.life()
    local weapon = combat.weaponFor(shell)
    if weapon == nil or combat.currentAmmo(weapon) <= 0 then
        Man.done(shell, aim, "empty", now, 0)
        return false
    end
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return true end
    if m.kind == "lane" then
        if combat.clearAttackLine(shell, target, weapon) == true then
            Man.done(shell, aim, "clear", now, Man.settings.laneSettleMs)
            return false
        end
    end
    local goal = m.goal
    if Man.carBlocked(goal.x, goal.y, sz, tx, ty, tz) or not life.sees(goal.x, goal.y, sz, tx, ty, tz) then
        Man.done(shell, aim, "goal_lost", now, 0)
        return false
    end
    Man.metrics.kept = Man.metrics.kept + 1
    return true
end

function Man.refresh(shell, aim, now)
    local m = aim.man3
    if m == nil then return end
    local settle = m.kind == "lane" and Man.settings.laneSettleMs or Man.settings.boundSettleMs
    local x, y = Man.life().xy(shell)
    if now >= m.untilMs + 300 then
        Man.done(shell, aim, "timeout", now, settle)
    elseif x ~= nil and now >= m.startMs + 300 and (x - m.goal.x) ^ 2 + (y - m.goal.y) ^ 2 < 1 then
        Man.done(shell, aim, "arrived", now, settle)
    end
end

function Man.ignoreMs(default, target)
    if ProjectALife.CombatAlive ~= nil then default = ProjectALife.CombatAlive.ignoreMs(default, target) end
    if not Man.on(Man.rows.lane) then return default end
    local combat = ProjectALife.Combat
    if target == nil or combat.kindOf(target) == "zombie" then return default end
    return math.min(default, Man.settings.ignoreMs)
end

function Man.shooterOk(actor, shell, target, weapon, now)
    local combat = ProjectALife.Combat
    if weapon == nil or target == nil or not combat.isRanged(weapon) then return false end
    if combat.kindOf(target) == "zombie" or combat.targetIsDown(target) then return false end
    if combat.stackHeld(shell, now) or combat.pushActive(actor) or combat.limping(shell) == true then return false end
    if combat.currentAmmo(weapon) <= 0 then return false end
    local flank = ProjectALife.FlankPlan
    if flank ~= nil and flank.isFlanker(actor) then return false end
    return true
end

function Man.laneSearch(actor, shell, target, weapon, aim, now, distance)
    local s = Man.settings
    local life = Man.life()
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return nil end
    Man.metrics.searches = Man.metrics.searches + 1
    local allies = life.allies(actor, tx, ty)
    local cands = {}
    local side = aim.man3Side or 0
    local fx, fy = tx - sx, ty - sy
    local flen = math.sqrt(fx * fx + fy * fy)
    if flen < 0.5 then return nil end
    fx, fy = fx / flen, fy / flen
    for _, ring in ipairs(s.laneRings) do
        for k = 0, s.laneBearings - 1 do
            local angle = k * 6.2831853 / s.laneBearings
            local x = math.floor(sx + math.cos(angle) * ring) + 0.5
            local y = math.floor(sy + math.sin(angle) * ring) + 0.5
            local dx, dy = x - sx, y - sy
            if dx * dx + dy * dy >= 1 then
                local lateral = fx * dy - fy * dx
                local forward = fx * dx + fy * dy
                local remain = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
                local cost = math.sqrt(dx * dx + dy * dy) + 0.3 * math.abs(remain - distance) + (forward > 0 and 0 or 0.8)
                if side ~= 0 and lateral * side < 0 then cost = cost + 1.2 end
                cands[#cands + 1] = { x = x, y = y, cost = cost, lateral = lateral }
            end
        end
    end
    table.sort(cands, function(a, b) return a.cost < b.cost end)
    local budget = { left = s.laneRays }
    for index = 1, #cands do
        local c = cands[index]
        if Man.firingTile(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, c.x, c.y, allies, budget) then
            if c.lateral ~= 0 then aim.man3Side = c.lateral > 0 and 1 or -1 end
            return { x = c.x, y = c.y, z = sz }
        end
        if budget.left <= 0 then break end
    end
    return nil
end

function Man.blockedOffer(actor, shell, target, weapon, aim, now, distance, reason)
    if not Man.on(Man.rows.lane) or type(aim) ~= "table" then return nil end
    if not Man.shooterOk(actor, shell, target, weapon, now) then return nil end
    Man.refresh(shell, aim, now)
    if aim.man3 ~= nil then return nil end
    if now - (aim.man3SeenMs or -1e12) > 1500 then aim.man3BlockedAt = now end
    aim.man3SeenMs = now
    if now < (aim.man3LaneAt or 0) then return nil end
    aim.man3LaneAt = now + Man.settings.laneRetryMs
    local point = Man.laneSearch(actor, shell, target, weapon, aim, now, distance)
    if point == nil then
        Man.metrics.laneNone = Man.metrics.laneNone + 1
        return nil
    end
    point.reason = "man3_lane"
    point.pace = "walk"
    Man.metrics.lanes = Man.metrics.lanes + 1
    Man.metrics.laneDelayMs = Man.metrics.laneDelayMs + (now - (aim.man3BlockedAt or now))
    return Man.begin(aim, "lane", point, now, Man.settings.laneMinMs, Man.settings.laneLegMs, target)
end

function Man.boundTile(actor, shell, target, weapon, aim, now, distance)
    local s = Man.settings
    local life = Man.life()
    local combat = ProjectALife.Combat
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return nil end
    Man.metrics.searches = Man.metrics.searches + 1
    local allies = life.allies(actor, tx, ty)
    local want = combat.desiredRange(weapon, shell)
    local advance = distance > want + s.advanceSlack
    if aim.man3Side == nil then aim.man3Side = life.roll(2) == 0 and 1 or -1 end
    local budget = { left = 6 }
    for _, flip in ipairs({ 1, -1 }) do
        local side = aim.man3Side * flip
        for _, step in ipairs({ s.boundStep, s.boundStep + 0.8 }) do
            local x, y
            if advance then
                local dx, dy = tx - sx, ty - sy
                local len = math.sqrt(dx * dx + dy * dy)
                local nx, ny = -dy / len * side, dx / len * side
                x, y = sx + dx / len * step + nx * 1.2, sy + dy / len * step + ny * 1.2
            else
                x, y = life.tangent(sx, sy, tx, ty, side, step)
            end
            if x ~= nil then
                x, y = math.floor(x) + 0.5, math.floor(y) + 0.5
                local moved = (x - sx) ^ 2 + (y - sy) ^ 2
                local remain = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
                if moved >= 1 and (advance or math.abs(remain - distance) <= s.rangeKeep)
                        and Man.firingTile(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, x, y, allies, budget) then
                    if flip < 0 then aim.man3Side = side end
                    return { x = x, y = y, z = sz }
                end
            end
        end
    end
    return nil
end

function Man.boundOffer(actor, shell, target, weapon, aim, now, distance)
    if not Man.on(Man.rows.bound) or type(aim) ~= "table" then return nil end
    Man.refresh(shell, aim, now)
    if aim.man3 ~= nil then return nil end
    local s = Man.settings
    local combat = ProjectALife.Combat
    if not Man.shooterOk(actor, shell, target, weapon, now) or combat.targetIsGunman(target) ~= true then return nil end
    if distance == nil or distance < s.boundMinRange or distance > s.boundMaxRange then return nil end
    if aim.man3CoolUntil == nil then
        aim.man3CoolUntil = now + s.boundFirstMs + (Man.hash(actor.uid) % 1500)
        aim.man3Gap = s.boundGapMs + (Man.hash(actor.uid .. "g") % (s.boundJitterMs + 1))
        return nil
    end
    local data = combat.dataOf(shell)
    local hitAt = data ~= nil and tonumber(data.ProjectALifeLastHitAtMs) or nil
    local pressed = hitAt ~= nil and now - hitAt <= s.boundPressMs and now - (aim.man3LastAt or -1e12) >= s.boundPressGapMs
    if now < aim.man3CoolUntil and not pressed then return nil end
    local fight = Man.fightFor(actor, target, now)
    local role = Man.roleOf(fight, actor)
    if role == "anchor" and not pressed then
        Man.metrics.waits = Man.metrics.waits + 1
        return nil
    end
    if fight.movingUid ~= nil and fight.movingUid ~= actor.uid and now < (fight.movingUntilMs or 0) then
        Man.metrics.waits = Man.metrics.waits + 1
        return nil
    end
    local point = Man.boundTile(actor, shell, target, weapon, aim, now, distance)
    aim.man3CoolUntil = now + (aim.man3Gap or s.boundGapMs)
    if point == nil then
        Man.metrics.boundNone = Man.metrics.boundNone + 1
        return nil
    end
    aim.man3LastAt = now
    fight.movingUid, fight.movingUntilMs = actor.uid, now + s.boundLegMs + s.boundSettleMs
    Man.noteRole(role)
    Man.metrics.bounds = Man.metrics.bounds + 1
    point.reason = "man3_bound"
    point.pace = "walk"
    return Man.begin(aim, "bound", point, now, s.boundMinMs, s.boundLegMs, target)
end

function Man.shiftTile(actor, shell, target, weapon, aim, now, distance)
    local life = Man.life()
    local sx, sy, sz = life.xy(shell)
    local tx, ty, tz = life.xy(target)
    if sx == nil or tx == nil then return nil end
    local tiles = ProjectALife.Nerve.data.shiftTiles
    local side = ProjectALife.Nerve.hash01(tostring(actor.uid) .. "|side|" .. tostring(aim.shiftTries or 0)) < 0.5 and 1 or -1
    local allies = life.allies(actor, tx, ty)
    local budget = { left = 6 }
    for _, flip in ipairs({ 1, -1 }) do
        for _, step in ipairs({ tiles, tiles - 1, tiles + 1 }) do
            local x, y = life.tangent(sx, sy, tx, ty, side * flip, step)
            if x ~= nil and step >= 1 then
                x, y = math.floor(x) + 0.5, math.floor(y) + 0.5
                local moved = (x - sx) ^ 2 + (y - sy) ^ 2
                local remain = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
                if moved >= 2 and math.abs(remain - distance) <= Man.settings.rangeKeep + 0.5
                        and Man.firingTile(actor, shell, target, weapon, sx, sy, sz, tx, ty, tz, x, y, allies, budget) then
                    return { x = x, y = y, z = sz }
                end
            end
            if budget.left <= 0 then return nil end
        end
    end
    return nil
end

function Man.pruneFights(now)
    local last = Man.fightPruneAt
    if last ~= nil and now >= last and now - last < Man.settings.fightIdleMs then return end
    Man.fightPruneAt = now
    local stale, count = {}, 0
    for key, fight in pairs(Man.fights) do
        count = count + 1
        if type(fight) ~= "table" or now < (fight.lastMs or 0) or now - (fight.lastMs or 0) > Man.settings.fightIdleMs then
            stale[#stale + 1] = key
        end
    end
    if count <= ProjectALife.Nerve.data.tableLimit then return end
    for _, key in ipairs(stale) do Man.fights[key] = nil end
end

function Man.shiftOffer(actor, shell, target, weapon, aim, now, distance)
    local nerve = ProjectALife.Nerve
    if nerve == nil or type(aim) ~= "table" or type(actor) ~= "table" or not nerve.on("solo_shift") then return nil end
    Man.refresh(shell, aim, now)
    if aim.man3 ~= nil or aim.leashHoldSinceMs ~= nil then return nil end
    if aim.man3CoolUntil ~= nil and now < aim.man3CoolUntil then return nil end
    if nerve.companion(actor) then return nil end
    local combat = ProjectALife.Combat
    if now < (aim.coverUntilMs or 0) then return nil end
    if combat ~= nil and type(combat.atCover) == "function" and combat.atCover(shell) then return nil end
    local sx, sy = Man.life().xy(shell)
    if sx == nil then return nil end
    sx, sy = math.floor(sx), math.floor(sy)
    if aim.shiftTileX ~= sx or aim.shiftTileY ~= sy or aim.shiftTileMs == nil or now < aim.shiftTileMs then
        aim.shiftTileX, aim.shiftTileY, aim.shiftTileMs = sx, sy, now
    end
    if aim.shiftCoolUntil ~= nil and now >= aim.shiftCoolSetAt and now < aim.shiftCoolUntil then return nil end
    if not Man.shooterOk(actor, shell, target, weapon, now) then return nil end
    if distance == nil or distance < Man.settings.boundMinRange or distance > Man.settings.boundMaxRange then return nil end
    local doctrine = ProjectALife.JuggernautDoctrine
    if doctrine ~= nil and type(doctrine.holdsGround) == "function" and doctrine.holdsGround(shell) then return nil end
    local bound = ProjectALife.StanceBound
    local row = bound ~= nil and type(bound.byUid) == "table" and bound.byUid[actor.uid] or nil
    if type(row) == "table" and type(row.fight) == "table" and row.fight.active then return nil end
    if nerve.shiftWhy(actor, shell, target, aim, now) == nil then return nil end
    Man.pruneFights(now)
    local fight = Man.fightFor(actor, target, now)
    local role = Man.roleOf(fight, actor)
    local data = nerve.data
    if role ~= "solo" and role ~= "anchor" then
        aim.shiftCoolSetAt, aim.shiftCoolUntil = now, now + data.shiftGapMs
        return nil
    end
    if fight.movingUid ~= nil and fight.movingUid ~= actor.uid and now < (fight.movingUntilMs or 0) then return nil end
    aim.shiftTries = (aim.shiftTries or 0) + 1
    aim.shiftCoolSetAt = now
    aim.shiftCoolUntil = now + nerve.jitterMs(tostring(actor.uid) .. "|gap|" .. aim.shiftTries, data.shiftGapMs, data.shiftGapJitterPct)
    aim.shiftTileMs = now
    if not nerve.shiftRoll(actor, aim.shiftTries) then
        nerve.metrics.shiftRolledOut = nerve.metrics.shiftRolledOut + 1
        return nil
    end
    local point = Man.shiftTile(actor, shell, target, weapon, aim, now, distance)
    if point == nil then
        nerve.metrics.shiftNoTile = nerve.metrics.shiftNoTile + 1
        return nil
    end
    fight.movingUid, fight.movingUntilMs = actor.uid, now + Man.settings.boundLegMs + Man.settings.boundSettleMs
    nerve.metrics.shifts = nerve.metrics.shifts + 1
    point.reason = "man3_shift"
    point.pace = "walk"
    return Man.begin(aim, "shift", point, now, Man.settings.boundMinMs, Man.settings.boundLegMs, target)
end

function Man.qaLine()
    local m = Man.metrics
    return "[ALIFE-QA] CombatManeuver: lanes=" .. m.lanes .. " laneNone=" .. m.laneNone .. " laneDelayMs=" .. m.laneDelayMs
        .. " bounds=" .. m.bounds .. " boundNone=" .. m.boundNone .. " kept=" .. m.kept .. " cancelled=" .. m.cancelled
        .. " arrived=" .. m.arrived .. " anchors=" .. m.anchors .. " bounders=" .. m.bounders .. " solos=" .. m.solos
        .. " waits=" .. m.waits .. " searches=" .. m.searches .. " rays=" .. m.rays
end

return Man
