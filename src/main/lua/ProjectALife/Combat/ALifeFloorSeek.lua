require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Combat/ALifeFloorFire"
require "ProjectALife/Movement/ALifeUpperPosts"
require "ProjectALife/Movement/ALifeLadders"

ProjectALife = ProjectALife or {}

local FloorSeek = {
    data = {
        startMs = 2500,
        scanMs = 1500,
        scansPerSecond = 4,
        decisionsPerMinute = 24,
        maxLevels = 3,
        scanRadius = 12,
        arriveTiles = 1.6,
        progressMs = 4000,
        progressTiles = 0.6,
        holdMs = 6000,
        reseekMs = 8000,
        moveTiles = 3.0,
        coverRadius = 1,
        coverMinWalls = 1,
        callCooldownMs = 20000,
        giveUpMs = 12000,
        qaLines = 3,
    },
    calls = setmetatable({}, { __mode = "k" }),
    budget = { atMs = 0, used = 0 },
    m = { steps = 0, scans = 0, approach = 0, holds = 0, calls = 0, giveUps = 0, budgetDenied = 0, blocked = 0, noPoint = 0, skipped = 0 },
    last = nil,
}
ProjectALife.FloorSeek = FloorSeek

function FloorSeek.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function FloorSeek.spend(st, now)
    local data = FloorSeek.data
    if st.winAt == nil or now < st.winAt or now - st.winAt >= 60000 then st.winAt, st.winCount = now, 0 end
    if st.winCount >= data.decisionsPerMinute then
        FloorSeek.m.budgetDenied = FloorSeek.m.budgetDenied + 1
        return false
    end
    st.winCount = st.winCount + 1
    return true
end

function FloorSeek.scanAllowed(now)
    local budget = FloorSeek.budget
    if now < budget.atMs or now - budget.atMs >= 1000 then budget.atMs, budget.used = now, 0 end
    if budget.used >= FloorSeek.data.scansPerSecond then
        FloorSeek.m.budgetDenied = FloorSeek.m.budgetDenied + 1
        return false
    end
    budget.used = budget.used + 1
    return true
end

function FloorSeek.free(square)
    return square ~= nil and type(square.isFree) == "function" and square:isFree(false) == true
end

function FloorSeek.closestPoint(points, x, y)
    local best, cost
    for _, point in ipairs(points) do
        local d = (point.x - x) ^ 2 + (point.y - y) ^ 2
        if cost == nil or d < cost then best, cost = point, d end
    end
    return best
end

function FloorSeek.stairDown(shell, target)
    local combat = ProjectALife.Combat
    local sx, sy, sz = combat.xyzOf(shell)
    local tx, ty, tz = combat.xyzOf(target)
    if sx == nil or tx == nil then return nil, "seek_invalid" end
    local fz, radius = math.floor(sz + 0.5), FloorSeek.data.scanRadius
    local best, cost
    for x = math.floor(sx) - radius, math.floor(sx) + radius do
        for y = math.floor(sy) - radius, math.floor(sy) + radius do
            local square = combat.squareAt(x + 0.5, y + 0.5, fz)
            if square ~= nil and type(square.HasStairs) == "function" and square:HasStairs() == true then
                local d = (x + 0.5 - sx) ^ 2 + (y + 0.5 - sy) ^ 2
                if cost == nil or d < cost then best, cost = { x = x + 0.5, y = y + 0.5, z = fz }, d end
            end
        end
    end
    if best == nil then return nil, "seek_no_stairs" end
    if cost > 2.25 then return best, "seek_stair_approach" end
    local landings = {}
    local gz = math.floor(tz + 0.5)
    for x = math.floor(tx) - 2, math.floor(tx) + 2 do
        for y = math.floor(ty) - 2, math.floor(ty) + 2 do
            local square = combat.squareAt(x + 0.5, y + 0.5, gz)
            if FloorSeek.free(square) then
                landings[#landings + 1] = {x=x + 0.5, y=y + 0.5, z=gz}
            end
        end
    end
    local lower = FloorSeek.closestPoint(landings, tx, ty)
    if lower == nil then return nil, "seek_goal_unloaded" end
    return lower, "seek_stair_descend"
end

function FloorSeek.ladder(shell, target, now)
    local ladders = ProjectALife.Ladders
    if ladders == nil or not FloorSeek.on("npc_ladders") then return nil end
    local combat = ProjectALife.Combat
    local tx, ty, tz = combat.xyzOf(target)
    if tx == nil then return nil end
    local io = {
        walk = function(point) return combat.pathToward(shell, point, "walk", true) end,
        stop = function()
            if combat.pathRequests[shell] ~= nil or combat.pathLive(shell) then
                combat.cancelPath(shell)
                combat.pathRequests[shell] = nil
            end
        end,
    }
    return ladders.step(shell, { x = tx, y = ty, z = tz }, now, io)
end

function FloorSeek.pointFor(shell, target, levels, aim)
    if aim.noClimb == true then return nil, "seek_no_climb" end
    if levels > 0 then
        local posts = ProjectALife.UpperPosts
        if posts == nil or type(posts.pursuitPoint) ~= "function" then return nil, "seek_no_posts" end
        return posts.pursuitPoint(shell, target)
    end
    return FloorSeek.stairDown(shell, target)
end

function FloorSeek.coverNear(shell, anchor)
    local combat = ProjectALife.Combat
    local data = FloorSeek.data
    local z = math.floor((anchor.z or 0) + 0.5)
    local bestScore, best = -1, nil
    local r = data.coverRadius
    for dx = -r, r do
        for dy = -r, r do
            local x, y = math.floor(anchor.x) + dx, math.floor(anchor.y) + dy
            local square = combat.squareAt(x + 0.5, y + 0.5, z)
            if FloorSeek.free(square) and not (type(square.HasStairs) == "function" and square:HasStairs() == true) then
                local walls = 0
                for _, step in ipairs(FloorSeek.dirs) do
                    local other = combat.squareAt(x + 0.5 + step[1], y + 0.5 + step[2], z)
                    if other == nil or (type(square.isBlockedTo) == "function" and square:isBlockedTo(other) == true) then
                        walls = walls + 1
                    end
                end
                local score = walls * 10 - (math.abs(dx) + math.abs(dy))
                if walls >= data.coverMinWalls and score > bestScore then
                    bestScore, best = score, { x = x + 0.5, y = y + 0.5, z = z }
                end
            end
        end
    end
    return best
end

FloorSeek.holdReasons = { seek_leash_holds = true, seek_no_climb = true }

FloorSeek.dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function FloorSeek.foot(st, sx, sy, sz)
    local stair = st.stair
    local reach = FloorSeek.data.arriveTiles * 3
    if stair ~= nil and (stair.x - sx) ^ 2 + (stair.y - sy) ^ 2 <= reach * reach then return stair end
    return { x = sx, y = sy, z = sz }
end

function FloorSeek.dist2(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx * dx + dy * dy
end

function FloorSeek.newState(since, target)
    return { since = since, target = target, mode = nil, nextScanMs = 0, winAt = nil, winCount = 0, done = false, called = false }
end

function FloorSeek.finish(shell, st, now, reason)
    local combat = ProjectALife.Combat
    st.done, st.mode, FloorSeek.last = true, "gave_up", reason
    FloorSeek.m.giveUps = FloorSeek.m.giveUps + 1
    if combat.pathRequests[shell] ~= nil or combat.pathLive(shell) then
        combat.cancelPath(shell)
        combat.pathRequests[shell] = nil
    end
    return false
end

function FloorSeek.callAllies(actor, shell, target, st, now)
    if st.called == true or not FloorSeek.on("combat7_call") then return end
    st.called = true
    local last = FloorSeek.calls[target]
    if last ~= nil and now >= last and now - last < FloorSeek.data.callCooldownMs then return end
    if not FloorSeek.spend(st, now) then return end
    local alertness = ProjectALife.Alertness
    if alertness == nil or type(alertness.callout) ~= "function" then return end
    local combat = ProjectALife.Combat
    local tx, ty, tz = combat.xyzOf(target)
    if tx == nil then return end
    FloorSeek.calls[target] = now
    if alertness.callout(actor, shell, tx, ty, tz, now) == true then
        FloorSeek.m.calls = FloorSeek.m.calls + 1
    end
end

function FloorSeek.hold(shell, target, st, now, anchor)
    local combat = ProjectALife.Combat
    local data = FloorSeek.data
    if not FloorSeek.on("combat7_hold") then return false end
    if st.mode ~= "hold" then
        if not FloorSeek.spend(st, now) then
            combat.faceTarget(shell, target)
            return true
        end
        st.mode, st.holdSince, st.holdUntil = "hold", now, now + data.holdMs
        st.holdTx, st.holdTy = combat.xyOf(target)
        local hx, hy, hz = combat.xyzOf(shell)
        local here = { x = hx, y = hy, z = hz }
        st.coverPoint = anchor ~= nil and FloorSeek.coverNear(shell, anchor) or nil
        if st.coverPoint == nil then st.coverPoint = FloorSeek.coverNear(shell, here) end
        FloorSeek.m.holds = FloorSeek.m.holds + 1
        combat.setPhase(shell, "cover", "floor_hold", nil)
    end
    local sx, sy = combat.xyOf(shell)
    local cover = st.coverPoint
    if cover ~= nil and sx ~= nil and (sx - cover.x) ^ 2 + (sy - cover.y) ^ 2 > data.arriveTiles * data.arriveTiles then
        if st.coverOrdered ~= true then
            st.coverOrdered = true
            combat.pathToward(shell, cover, "walk", true)
        end
        return true
    end
    if combat.pathRequests[shell] ~= nil or combat.pathLive(shell) then
        combat.cancelPath(shell)
        combat.pathRequests[shell] = nil
    end
    combat.faceTarget(shell, target)
    combat.holdStill(shell)
    return true
end

function FloorSeek.step(actor, shell, target, aim, now, distance)
    if not FloorSeek.on("combat7_seek") or not FloorSeek.on("combat6_floor") then return false end
    local combat = ProjectALife.Combat
    if shell == nil or target == nil or aim == nil or aim.crossFloorSinceMs == nil then return false end
    if aim.vehicleSinceMs ~= nil or combat.stackLive(shell) then
        FloorSeek.m.skipped = FloorSeek.m.skipped + 1
        return false
    end
    local angle = ProjectALife.HoldAngle
    if angle ~= nil and (tonumber(angle.live) or 0) ~= 0 then
        FloorSeek.m.skipped = FloorSeek.m.skipped + 1
        return false
    end
    if type(shell.getVehicle) == "function" and shell:getVehicle() ~= nil then
        FloorSeek.m.skipped = FloorSeek.m.skipped + 1
        return false
    end
    local data = FloorSeek.data
    local since = aim.crossFloorSinceMs
    local st = aim.floorSeek
    if st == nil or st.since ~= since or st.target ~= target then
        st = FloorSeek.newState(since, target)
        aim.floorSeek = st
    end
    if st.done == true then return false end
    local elapsed = now - since
    if elapsed < 0 then aim.floorSeek = nil; return false end
    if elapsed < data.startMs then return false end
    local sx, sy, sz = combat.xyzOf(shell)
    local tx, ty, tz = combat.xyzOf(target)
    if sx == nil or tx == nil or sz == nil or tz == nil then return false end
    local levels = math.floor(tz + 0.5) - math.floor(sz + 0.5)
    if levels == 0 then return false end
    if math.abs(levels) > data.maxLevels then
        FloorSeek.last = "too_many_floors"
        return FloorSeek.finish(shell, st, now, "too_many_floors")
    end
    if elapsed >= data.giveUpMs and st.mode ~= "ladder" then return FloorSeek.finish(shell, st, now, "give_up_time") end
    if st.mode == "ladder" then
        local status = FloorSeek.ladder(shell, target, now)
        if status == "walk" or status == "climb" then return true end
        st.mode, st.nextScanMs = nil, 0
    end

    FloorSeek.m.steps = FloorSeek.m.steps + 1
    FloorSeek.callAllies(actor, shell, target, st, now)

    if st.mode == "hold" then
        local moved = st.holdTx ~= nil and ((tx - st.holdTx) ^ 2 + (ty - st.holdTy) ^ 2) >= data.moveTiles * data.moveTiles
        local waited = now >= st.holdUntil
        if not (waited and (moved or now - st.holdSince >= data.reseekMs)) then
            return FloorSeek.hold(shell, target, st, now, st.anchor)
        end
        st.mode, st.coverOrdered, st.nextScanMs = nil, nil, 0
    end

    if now >= st.nextScanMs then
        if not FloorSeek.scanAllowed(now) then
            if st.mode == "approach" then return true end
            if st.mode == "legacy" then return false end
            return FloorSeek.hold(shell, target, st, now, { x = sx, y = sy, z = sz })
        end
        st.nextScanMs = now + data.scanMs
        FloorSeek.m.scans = FloorSeek.m.scans + 1
        local point, reason = FloorSeek.pointFor(shell, target, levels, aim)
        if point ~= nil and not combat.detourLeashed(shell, point) then point, reason = nil, "seek_leash_holds" end
        st.reason = reason
        FloorSeek.last = reason
        if point == nil then
            local status = FloorSeek.ladder(shell, target, now)
            if status == "walk" or status == "climb" then
                st.mode, FloorSeek.last = "ladder", "seek_ladder"
                combat.setPhase(shell, "approach", "floor_ladder", distance)
                return true
            end
            FloorSeek.m.noPoint = FloorSeek.m.noPoint + 1
            if FloorSeek.holdReasons[reason] ~= true then
                st.mode = "legacy"
                return false
            end
            st.anchor = FloorSeek.foot(st, sx, sy, sz)
            return FloorSeek.hold(shell, target, st, now, st.anchor)
        end
        if point.z == sz or math.floor(point.z + 0.5) == math.floor(sz + 0.5) then st.stair = { x = point.x, y = point.y, z = point.z } end
        local fresh = st.point == nil or FloorSeek.dist2(st.point, point) > 1
        if st.mode ~= "approach" or fresh or not (combat.pathLive(shell) or combat.pathRequests[shell] ~= nil) then
            if not FloorSeek.spend(st, now) then
                if st.mode == "approach" then return true end
                return FloorSeek.hold(shell, target, st, now, { x = sx, y = sy, z = sz })
            end
            if st.mode ~= "approach" then
                st.mode, st.progressAt, st.bestD = "approach", now, nil
                FloorSeek.m.approach = FloorSeek.m.approach + 1
                combat.setPhase(shell, "approach", "floor_seek", distance)
            end
            st.point = { x = point.x, y = point.y, z = point.z }
            combat.pathToward(shell, st.point, "walk", true)
        end
    end

    if st.mode == "approach" and st.point ~= nil then
        local d = math.sqrt(FloorSeek.dist2({ x = sx, y = sy }, st.point))
        if st.bestD == nil or d <= st.bestD - data.progressTiles then
            st.bestD, st.progressAt = d, now
        elseif now - st.progressAt >= data.progressMs and d > data.arriveTiles then
            FloorSeek.m.blocked = FloorSeek.m.blocked + 1
            FloorSeek.last = "seek_blocked"
            st.anchor = FloorSeek.foot(st, sx, sy, sz)
            st.mode = nil
            return FloorSeek.hold(shell, target, st, now, st.anchor)
        end
        return true
    end
    if st.mode == "legacy" then return false end
    if st.mode == nil then
        return FloorSeek.hold(shell, target, st, now, st.anchor or { x = sx, y = sy, z = sz })
    end
    return true
end

function FloorSeek.qaLine()
    local m = FloorSeek.m
    return "FloorSeek: on=" .. tostring(FloorSeek.on("combat7_seek")) .. " steps=" .. m.steps .. " scans=" .. m.scans
        .. " approach=" .. m.approach .. " holds=" .. m.holds .. " blocked=" .. m.blocked .. " noPoint=" .. m.noPoint
        .. " calls=" .. m.calls .. " giveUps=" .. m.giveUps .. " budgetDenied=" .. m.budgetDenied
        .. " skipped=" .. m.skipped .. " last=" .. tostring(FloorSeek.last)
end

return FloorSeek
