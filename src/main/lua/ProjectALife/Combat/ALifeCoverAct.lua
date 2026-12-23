require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Records/ALifeCoverActData"
require "ProjectALife/Combat/ALifeLineOfFire"

ProjectALife = ProjectALife or {}

local CoverAct = {
    data = ProjectALife.CoverActData,
    geo = { hs = 0, ht = 0, index = 1, total = 1 },
    held = {},
    found = {},
    nextSweepMs = 0,
    metrics = { shotsStopped = 0, shotsOver = 0, lineBlocked = 0, peeks = 0, terrainLow = 0, crawls = 0,
        coverFirst = 0, coverFirstNoCover = 0, repositions = 0 },
}
ProjectALife.CoverAct = CoverAct

function CoverAct.on(name)
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled(name) == true
end

function CoverAct.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function CoverAct.stanceOf(body)
    if body == nil or type(body.hasModData) ~= "function" then return "stand" end
    local lab = ProjectALife.AnimationLab
    if lab ~= nil and type(lab.poseOf) == "function" then
        local pose = lab.poseOf(body)
        if pose ~= nil and not (type(lab.rising) == "function" and lab.rising(body) == true) then
            if pose == "crawl" then return "prone" end
            return pose
        end
    end
    if body:hasModData() == true and body:getModData().ProjectALifeStanceSneak == true then return "crouch" end
    if type(body.isSneaking) == "function" and body:isSneaking() == true then return "crouch" end
    if type(body.isProne) == "function" and body:isProne() == true then return "prone" end
    return "stand"
end

function CoverAct.muzzleOf(stance)
    return CoverAct.data.muzzle[stance] or CoverAct.data.muzzle.stand
end

function CoverAct.aimOf(stance)
    return CoverAct.data.aim[stance] or CoverAct.data.aim.stand
end

function CoverAct.begin(shell, target, forSight)
    if forSight == true or forSight == "melee" or not CoverAct.on("coveract_shot_height") then return nil end
    if shell == nil or target == nil or type(shell.getZ) ~= "function" or type(target.getZ) ~= "function"
            or math.floor(shell:getZ()) ~= math.floor(target:getZ()) then return nil end
    local geo = CoverAct.geo
    geo.hs = CoverAct.muzzleOf(CoverAct.stanceOf(shell))
    geo.ht = CoverAct.aimOf(CoverAct.stanceOf(target))
    geo.index, geo.total = 1, 1
    return geo
end

function CoverAct.height(hs, ht, index, total)
    local fraction = (index - 0.5) / math.max(1, total)
    return hs + (ht - hs) * fraction
end

function CoverAct.stops(geo)
    if geo == nil then return false end
    local stopped = CoverAct.height(geo.hs, geo.ht, geo.index, geo.total) < CoverAct.data.lowCover
    if stopped then
        CoverAct.metrics.shotsStopped = CoverAct.metrics.shotsStopped + 1
    else
        CoverAct.metrics.shotsOver = CoverAct.metrics.shotsOver + 1
    end
    return stopped
end

function CoverAct.lineClear(shell, target, pose)
    local lof = ProjectALife.LineOfFire
    if shell == nil or target == nil or lof == nil or type(lof.cells) ~= "function" or type(getCell) ~= "function" then return true end
    if type(target.getX) ~= "function" then return true end
    local cell = getCell()
    if cell == nil then return true end
    local hs = CoverAct.muzzleOf(pose)
    local ht = CoverAct.aimOf(CoverAct.stanceOf(target))
    local z = math.floor(shell:getZ())
    local clear = true
    lof.cells(shell:getX(), shell:getY(), target:getX(), target:getY(), CoverAct.data.maxCells,
        function(x1, y1, x2, y2, index, total)
            local a, b = cell:getGridSquare(x1, y1, z), cell:getGridSquare(x2, y2, z)
            if a ~= nil and b ~= nil and lof.hoppableEdge(a, b)
                    and CoverAct.height(hs, ht, index, total) < CoverAct.data.lowCover then
                clear = false
                return true
            end
            return nil
        end)
    if not clear then CoverAct.metrics.lineBlocked = CoverAct.metrics.lineBlocked + 1 end
    return clear
end

function CoverAct.terrainOf(shell, st, now)
    if not CoverAct.on("coveract_terrain_stance") then return nil end
    if st.terrainAt ~= nil and now >= st.terrainAt and now < st.terrainAt + CoverAct.data.terrain.cacheMs then
        return st.terrain
    end
    st.terrainAt, st.terrain = now, nil
    if type(shell.getCurrentSquare) ~= "function" then return nil end
    local square = shell:getCurrentSquare()
    if square == nil or type(square.isOutside) ~= "function" or square:isOutside() ~= true then return nil end
    if type(square.getBuilding) == "function" and square:getBuilding() ~= nil then return nil end
    local fair = ProjectALife.SpawnFairness
    if fair == nil or type(fair.kindAt) ~= "function" then return nil end
    st.terrain = CoverAct.data.terrain.kinds[fair.kindAt(shell:getX(), shell:getY())]
    return st.terrain
end

function CoverAct.ranges(ctx, profile, far, mid)
    local terrain = ctx.terrain
    if terrain == nil then return far, mid end
    local t = CoverAct.data.terrain
    local row = t[terrain]
    if row == nil then return far, mid end
    local nearFar = row.proneFar
    if nearFar ~= nil and t.proneGroups[ctx.group] == false then nearFar = nil end
    if nearFar ~= nil and (far == nil or nearFar < far) then far = nearFar end
    if row.crouchMid ~= nil and (mid == nil or row.crouchMid < mid) then mid = row.crouchMid end
    return far, mid
end

function CoverAct.lowered(ctx, st, profile)
    local terrain = ctx.terrain
    if terrain == nil or ctx.human ~= true or ctx.distance == nil then return nil end
    local t = CoverAct.data.terrain
    local row = t[terrain]
    local policy = ProjectALife.StancePolicy
    if row == nil or policy == nil or ctx.distance < policy.limits.closeStand or ctx.distance > policy.stance2.humanMax then return nil end
    local weight = t.groups[ctx.group] or t.groups.default
    local chance = math.min(1, (policy.stance2.chance[ctx.group] or policy.stance2.chance.default) * weight + row.chanceBonus)
    if policy.unit(ctx.uid, "t" .. st.episode) >= chance then return nil end
    CoverAct.metrics.terrainLow = CoverAct.metrics.terrainLow + 1
    return "crouch", "terrain_" .. terrain, row.holdMs
end

function CoverAct.crawlOk(ctx)
    local terrain = ctx.terrain
    if terrain == nil or terrain == "town" or ctx.human ~= true then return false end
    local t = CoverAct.data.terrain
    if t.proneGroups[ctx.group] == false then return false end
    CoverAct.metrics.crawls = CoverAct.metrics.crawls + 1
    return true
end

function CoverAct.peek(st, ctx, shell)
    if not CoverAct.on("coveract_shot_height") or st.pose == nil or st.pose == "sneak" or ctx.firing ~= true then return false end
    if ctx.target == nil then return false end
    if CoverAct.lineClear(shell, ctx.target, st.pose) then return false end
    CoverAct.metrics.peeks = CoverAct.metrics.peeks + 1
    return true
end

function CoverAct.rangedCarrier(shell)
    local data = type(shell.getModData) == "function" and shell:getModData() or nil
    if type(data) ~= "table" or data.ProjectALifeWeaponHeld ~= true then return false end
    return data.ProjectALifeWeaponClass == "rifle" or data.ProjectALifeWeaponClass == "handgun"
end

function CoverAct.distanceTo(shell, target)
    if type(target.getX) ~= "function" then return nil end
    local dx, dy = shell:getX() - target:getX(), shell:getY() - target:getY()
    return math.sqrt(dx * dx + dy * dy)
end

function CoverAct.coverFirst(actor, shell, threat, reason, ratio, now)
    if not CoverAct.on("coveract_cover_first") or type(actor) ~= "table" or actor.uid == nil or threat == nil then return false end
    local d = CoverAct.data.coverFirst
    if d.reasons[reason] ~= true or (tonumber(ratio) or 1) < d.minHealth then return false end
    now = tonumber(now) or CoverAct.nowMs()
    local held = CoverAct.held[actor.uid]
    if held ~= nil and now >= held.at and now < held.untilMs then return held.keep end
    local combat = ProjectALife.Combat
    local keep = false
    if combat ~= nil and CoverAct.rangedCarrier(shell) and combat.peekKind(threat) ~= "zombie"
            and (type(combat.targetIsGunman) ~= "function" or combat.targetIsGunman(threat) == true) then
        local distance = CoverAct.distanceTo(shell, threat)
        local policy = ProjectALife.StancePolicy
        if distance ~= nil and distance >= d.minDistance and distance <= d.maxDistance
                and policy ~= nil and policy.unit(actor.uid, "cf" .. math.floor(now / 20000)) < d.chance then
            keep = CoverAct.coverNear(shell, threat)
            if not keep then CoverAct.metrics.coverFirstNoCover = CoverAct.metrics.coverFirstNoCover + 1 end
        end
    end
    CoverAct.held[actor.uid] = { at = now, untilMs = now + (keep and d.holdMs or 3000), keep = keep }
    if keep then CoverAct.metrics.coverFirst = CoverAct.metrics.coverFirst + 1 end
    return keep
end

function CoverAct.coverNear(shell, threat)
    local module = ProjectALife.ModuleCover
    if module == nil or type(module.find) ~= "function" then return false end
    local ok, point = pcall(module.find, shell, threat, { away = true, range = 0 })
    if not ok or type(point) ~= "table" then return false end
    return (tonumber(point.toSelf) or 99) <= CoverAct.data.coverFirst.radius
end

function CoverAct.repositionNeeded(shell, distance, now)
    if not CoverAct.on("coveract_reposition") or distance == nil then return false end
    local d = CoverAct.data.reposition
    if distance < d.minTiles then return false end
    local data = type(shell.getModData) == "function" and shell:getModData() or nil
    local hitAt = type(data) == "table" and tonumber(data.ProjectALifeLastHitAtMs) or nil
    if hitAt == nil or now < hitAt or now - hitAt > d.hitMs then return false end
    local policy = ProjectALife.StancePolicy
    local uid = data.ProjectALifeUID
    if policy == nil or uid == nil or policy.unit(uid, "rp" .. hitAt) >= d.chance then return false end
    CoverAct.metrics.repositions = CoverAct.metrics.repositions + 1
    return true
end

function CoverAct.forget(uid)
    CoverAct.held[uid] = nil
end

function CoverAct.sweep(now)
    if now < CoverAct.nextSweepMs then return end
    CoverAct.nextSweepMs = now + 30000
    for uid, row in pairs(CoverAct.held) do
        if now > row.untilMs + 30000 then CoverAct.held[uid] = nil end
    end
end

function CoverAct.qaLine()
    local m = CoverAct.metrics
    return "[ALIFE-QA] CoverAct: stopped=" .. m.shotsStopped .. " over=" .. m.shotsOver .. " lineBlocked=" .. m.lineBlocked
        .. " peeks=" .. m.peeks .. " terrainLow=" .. m.terrainLow .. " crawls=" .. m.crawls
        .. " coverFirst=" .. m.coverFirst .. " noCover=" .. m.coverFirstNoCover .. " repositions=" .. m.repositions
end

return CoverAct
