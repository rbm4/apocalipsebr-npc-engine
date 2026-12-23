ProjectALife = ProjectALife or {}

local UnseenFire = {
    active = {}, runs = {}, groupAt = {}, nextPruneAtMs = 0,
    limits = { leaseMs = 20000, refreshMs = 1000, minTiles = 14, advanceTiles = 50, fireTiles = 45,
        holdMs = 2500, holdJitterMs = 1500, legMs = 400, legTiles = 8, arriveTiles = 8, pruneMs = 10000,
        skewMs = 5000 },
    metrics = { hits = 0, marks = 0, members = 0, published = 0, near = 0, stance = 0, throttled = 0,
        reacted = 0, cover = 0, advance = 0, flee = 0, fired = 0, expired = 0, refused = 0, deferred = 0,
        held = 0, legs = 0, arrived = 0 },
}
ProjectALife.UnseenFire = UnseenFire

function UnseenFire.on()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("sniped_react") == true
end

function UnseenFire.authoritative()
    return not (type(isClient) == "function" and isClient() == true
        and not (type(isServer) == "function" and isServer() == true))
end

function UnseenFire.now()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function UnseenFire.finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end

function UnseenFire.timestamp(value)
    return type(value) == "number" and value == value and value >= 0 and value < 9007199254740992
end

function UnseenFire.xy(body)
    if body == nil or type(body.getX) ~= "function" or type(body.getY) ~= "function"
            or type(body.getZ) ~= "function" then return nil end
    local x, y, z = body:getX(), body:getY(), body:getZ()
    if not UnseenFire.finite(x) or not UnseenFire.finite(y) or not UnseenFire.finite(z) then return nil end
    return x, y, z
end

function UnseenFire.liveBody(body)
    return body ~= nil and type(body.getSquare) == "function" and body:getSquare() ~= nil
        and type(body.isDead) == "function" and body:isDead() ~= true
end

function UnseenFire.roll(bound)
    if type(ZombRand) == "function" then return ZombRand(bound) end
    return bound - 1
end

function UnseenFire.group(record)
    local memory = type(record.memory) == "table" and record.memory or {}
    return tostring(memory.groupId or memory.outpostId or record.uid)
end

function UnseenFire.stanceOf(record, player)
    local relations = ProjectALife.Relations
    if relations == nil or type(relations.playerStance) ~= "function" then return nil end
    local ok, stance = pcall(relations.playerStance, record, player)
    if ok then return stance end
    return nil
end

function UnseenFire.eligible(record)
    if type(record) ~= "table" or record.lifecycle ~= "active" then return false end
    local memory = type(record.memory) == "table" and record.memory or {}
    return type(memory.guest) ~= "table" and type(memory.visit) ~= "table" and memory.captive == nil
        and memory.companion == nil
end

function UnseenFire.publish(uid, mark)
    if not UnseenFire.authoritative() then return end
    local registry = ProjectALife.ActorRegistry
    local record = registry ~= nil and type(registry.peek) == "function" and registry.peek(uid) or nil
    if record ~= nil and type(registry.updateTransient) == "function" then
        local copy = nil
        if type(mark) == "table" then
            copy = { generation = mark.generation, atMs = mark.atMs, untilMs = mark.untilMs, stance = mark.stance,
                victim = mark.victim, errorDegrees = mark.errorDegrees,
                origin = { x = mark.origin.x, y = mark.origin.y, z = mark.origin.z } }
        end
        registry.updateTransient(uid, record.revision, function(current)
            current.memory = current.memory or {}
            current.memory.unseenFire = copy
        end, true)
        UnseenFire.metrics.published = UnseenFire.metrics.published + 1
    end
end

function UnseenFire.prune(now)
    local due, step = UnseenFire.nextPruneAtMs, UnseenFire.limits.pruneMs
    if now < due and due - now <= step then return end
    UnseenFire.nextPruneAtMs = now + step
    for group, at in pairs(UnseenFire.groupAt) do
        if now < at or now - at >= 60000 then UnseenFire.groupAt[group] = nil end
    end
    for uid, mark in pairs(UnseenFire.active) do
        if now >= mark.untilMs and UnseenFire.runs[uid] == nil then
            UnseenFire.active[uid] = nil
            UnseenFire.publish(uid, nil)
        end
    end
    for uid, run in pairs(UnseenFire.runs) do
        if now >= run.mark.untilMs + 5000 then UnseenFire.runs[uid] = nil end
    end
end

function UnseenFire.noteHit(player, record, shell, now, killed)
    if player == nil or type(record) ~= "table" or not UnseenFire.on() or not UnseenFire.authoritative() then
        return false
    end
    local m, limits = UnseenFire.metrics, UnseenFire.limits
    m.hits = m.hits + 1
    now = tonumber(now) or UnseenFire.now()
    local px, py, pz = UnseenFire.xy(player)
    local vx, vy = UnseenFire.xy(shell)
    if vx == nil and type(record.worldPosition) == "table" then
        vx, vy = tonumber(record.worldPosition.x), tonumber(record.worldPosition.y)
    end
    if px == nil or not UnseenFire.finite(vx) or not UnseenFire.finite(vy) then return false end
    local dx, dy = px - vx, py - vy
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance < limits.minTiles then
        m.near = m.near + 1
        return false
    end
    local group = UnseenFire.group(record)
    local last = UnseenFire.groupAt[group]
    if last ~= nil and now >= last and now - last < limits.refreshMs then
        m.throttled = m.throttled + 1
        return true
    end
    local stance = UnseenFire.stanceOf(record, player)
    if stance == nil or stance == "friendly" or stance == "allied" then
        m.stance = m.stance + 1
        return false
    end
    UnseenFire.groupAt[group] = now
    UnseenFire.prune(now)
    local degrees = math.min(30, 15 + distance / 40)
    local angle = math.rad(degrees * (UnseenFire.roll(2) == 0 and -1 or 1))
    local origin = { x = vx + (dx * math.cos(angle) - dy * math.sin(angle)) * 0.8,
        y = vy + (dx * math.sin(angle) + dy * math.cos(angle)) * 0.8, z = pz }
    local members
    local act = ProjectALife.HostileAct
    if act ~= nil and type(act.crewOf) == "function" then
        local anchor = { getX = function() return vx end, getY = function() return vy end }
        members = act.crewOf(record, anchor)
    end
    if type(members) ~= "table" or #members == 0 then members = { { record = record, shell = shell } } end
    local expiry = now + limits.leaseMs
    local count = 0
    for index = 1, #members do
        local member = members[index].record
        if UnseenFire.eligible(member) and not (killed == true and member.uid == record.uid) then
            local memberStance = member.uid == record.uid and stance or UnseenFire.stanceOf(member, player)
            if memberStance ~= nil and memberStance ~= "friendly" and memberStance ~= "allied" then
                local mark = { generation = member.generation, atMs = now, untilMs = expiry, origin = origin,
                    stance = memberStance, victim = member.uid == record.uid, errorDegrees = degrees }
                UnseenFire.active[member.uid] = mark
                UnseenFire.publish(member.uid, mark)
                count = count + 1
            end
        end
    end
    m.marks = m.marks + 1
    m.members = m.members + count
    return count > 0
end

function UnseenFire.valid(mark, actor, now)
    local limits = UnseenFire.limits
    return type(mark) == "table" and mark.generation == actor.generation
        and UnseenFire.timestamp(mark.atMs) and UnseenFire.timestamp(mark.untilMs)
        and now >= mark.atMs - limits.skewMs and now < mark.untilMs
        and mark.untilMs - mark.atMs > 0 and mark.untilMs - mark.atMs <= limits.leaseMs
        and type(mark.origin) == "table" and UnseenFire.finite(mark.origin.x)
        and UnseenFire.finite(mark.origin.y) and UnseenFire.finite(mark.origin.z)
end

function UnseenFire.sync(actor, now)
    local mirrored = actor.memory.unseenFire
    local current = UnseenFire.active[actor.uid]
    if not UnseenFire.valid(mirrored, actor, now) then
        actor.memory.unseenFire = nil
        return nil
    end
    if current == nil or current.atMs ~= mirrored.atMs then
        current = { generation = mirrored.generation, atMs = mirrored.atMs, untilMs = mirrored.untilMs,
            origin = { x = mirrored.origin.x, y = mirrored.origin.y, z = mirrored.origin.z },
            stance = mirrored.stance, victim = mirrored.victim == true,
            errorDegrees = tonumber(mirrored.errorDegrees) or 15 }
        UnseenFire.active[actor.uid] = current
    end
    return current
end

function UnseenFire.role(actor, shell, mark)
    if mark.stance ~= "hostile" and mark.stance ~= "careful" then return "flee", false end
    local decisions = ProjectALife.DecisionLoop
    if decisions ~= nil and type(decisions.noncombat) == "function" and decisions.noncombat(actor) == true then
        return "flee", false
    end
    local weapon = type(shell.getPrimaryHandItem) == "function" and shell:getPrimaryHandItem() or nil
    if weapon ~= nil and type(weapon.isAimedFirearm) == "function" and weapon:isAimedFirearm() == true then
        return "advance", true
    end
    return "cover", true
end

function UnseenFire.begin(actor, shell, mark, now)
    local role, fight = UnseenFire.role(actor, shell, mark)
    local run = { mark = mark, role = role, fight = fight, phase = "new", nextAt = 0, holdUntilMs = 0 }
    UnseenFire.runs[actor.uid] = run
    local m = UnseenFire.metrics
    m.reacted = m.reacted + 1
    m[role] = m[role] + 1
    local perception = ProjectALife.Perception
    if role == "advance" and perception ~= nil and type(perception.lastKnown) == "table"
            and perception.lastKnown[actor.uid] == nil then
        perception.lastKnown[actor.uid] = { x = mark.origin.x, y = mark.origin.y, z = mark.origin.z,
            kind = "noise", atMs = now, shared = true, fromAlertness = true, radius = 0 }
    end
    return run
end

function UnseenFire.cancelAction(actor, state, why)
    local ledger = ProjectALife.ActionLedger
    if state.action ~= nil and ledger ~= nil then ledger.cancelActor(actor.uid, actor.generation, why) end
end

function UnseenFire.finish(actor, shell, state, why)
    local uid = actor.uid
    local run = UnseenFire.runs[uid]
    UnseenFire.runs[uid] = nil
    UnseenFire.active[uid] = nil
    if UnseenFire.authoritative() then
        UnseenFire.publish(uid, nil)
    elseif type(actor.memory) == "table" then
        actor.memory.unseenFire = nil
    end
    UnseenFire.metrics.expired = UnseenFire.metrics.expired + 1
    local decisions = ProjectALife.DecisionLoop
    if run ~= nil and state ~= nil and state.unseenLease == run and decisions ~= nil then
        UnseenFire.cancelAction(actor, state, why or "unseen_fire_expired")
        decisions.states[uid] = { kind = "idle", intent = "unseen_expired", cooldownUntilMs = 0 }
        return decisions.states[uid]
    end
    return nil
end

function UnseenFire.hold(actor, state, run, untilMs)
    UnseenFire.cancelAction(actor, state, "unseen_fire_hold")
    run.holdUntilMs = untilMs
    UnseenFire.metrics.held = UnseenFire.metrics.held + 1
    return { kind = "idle", intent = "unseen_hold", cooldownUntilMs = untilMs, unseenLease = run }
end

function UnseenFire.fire(actor, shell, run, now, distance)
    if not run.fight or distance > UnseenFire.limits.fireTiles then return false end
    local gunner = ProjectALife.ModuleGunner
    if gunner == nil or type(gunner.order) ~= "function" then return false end
    if gunner.order(actor, shell, run.mark.origin, now) == true then
        UnseenFire.metrics.fired = UnseenFire.metrics.fired + 1
        return true
    end
    return false
end

function UnseenFire.startCover(actor, shell, state, run, now)
    local mark = run.mark
    local x, y, z = UnseenFire.xy(shell)
    if x == nil then return nil end
    local dx, dy = mark.origin.x - x, mark.origin.y - y
    local length = math.max(0.1, math.sqrt(dx * dx + dy * dy))
    dx, dy = dx / length, dy / length
    local side = UnseenFire.roll(2) == 0 and -1 or 1
    local goal = { x = x - dx * 7 - dy * 6 * side, y = y - dy * 7 + dx * 6 * side, z = z }
    local cover = ProjectALife.ModuleCover
    if cover ~= nil and type(cover.find) == "function" then
        local origin = mark.origin
        local point = { getX = function() return origin.x end, getY = function() return origin.y end,
            getZ = function() return origin.z end }
        local found = cover.find(shell, point, { away = true })
        if found ~= nil then goal = found end
    end
    UnseenFire.cancelAction(actor, state, "unseen_fire_cover")
    local decisions = ProjectALife.DecisionLoop
    local intent = run.role == "flee" and "unseen_flee" or "unseen_cover"
    local moved = decisions.startMovement(actor, shell, goal, intent,
        { pace = "run", timeoutMs = math.min(5000, run.mark.untilMs - now), tolerance = 1.2 })
    if moved ~= nil then
        moved.unseenLease = run
        run.phase = "cover"
        run.nextAt = now + UnseenFire.limits.legMs
        return moved
    end
    UnseenFire.metrics.refused = UnseenFire.metrics.refused + 1
    run.phase = "hold"
    return UnseenFire.startHold(actor, shell, state, run, now)
end

function UnseenFire.startHold(actor, shell, state, run, now)
    local limits = UnseenFire.limits
    local x, y = UnseenFire.xy(shell)
    local distance = math.huge
    if x ~= nil then
        distance = math.sqrt((run.mark.origin.x - x) ^ 2 + (run.mark.origin.y - y) ^ 2)
    end
    UnseenFire.fire(actor, shell, run, now, distance)
    run.phase = "hold"
    local untilMs = now + limits.holdMs + UnseenFire.roll(limits.holdJitterMs)
    return UnseenFire.hold(actor, state, run, math.min(untilMs, run.mark.untilMs))
end

function UnseenFire.advance(actor, shell, state, run, now)
    local limits, mark = UnseenFire.limits, run.mark
    local x, y, z = UnseenFire.xy(shell)
    if x == nil then return nil end
    local dx, dy = mark.origin.x - x, mark.origin.y - y
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance <= limits.arriveTiles then
        UnseenFire.metrics.arrived = UnseenFire.metrics.arrived + 1
        return UnseenFire.finish(actor, shell, state, "unseen_fire_arrived")
    end
    if distance > limits.advanceTiles then
        run.phase = "wait"
        return UnseenFire.hold(actor, state, run, mark.untilMs)
    end
    run.phase = "advance"
    dx, dy = dx / distance, dy / distance
    local leg = math.min(limits.legTiles, distance - 1)
    local side = UnseenFire.roll(2) == 0 and -1 or 1
    local goal = { x = x + dx * leg - dy * 4 * side, y = y + dy * leg + dx * 4 * side, z = z }
    UnseenFire.fire(actor, shell, run, now, distance)
    UnseenFire.cancelAction(actor, state, "unseen_fire_advance")
    local decisions = ProjectALife.DecisionLoop
    local moved = decisions.startMovement(actor, shell, goal, "unseen_advance",
        { pace = "walk", timeoutMs = math.min(6000, mark.untilMs - now), tolerance = 1.2 })
    run.nextAt = now + limits.legMs
    if moved ~= nil then
        moved.unseenLease = run
        run.refusals = 0
        UnseenFire.metrics.legs = UnseenFire.metrics.legs + 1
        return moved
    end
    UnseenFire.metrics.refused = UnseenFire.metrics.refused + 1
    run.refusals = (run.refusals or 0) + 1
    if run.refusals >= 3 then
        run.phase = "wait"
        return UnseenFire.hold(actor, state, run, mark.untilMs)
    end
    return UnseenFire.hold(actor, state, run, math.min(now + 800 * run.refusals, mark.untilMs))
end

function UnseenFire.react(actor, shell, state, now)
    local uid = actor.uid
    if UnseenFire.active[uid] == nil and UnseenFire.runs[uid] == nil and type(now) == "number" then UnseenFire.prune(now) end
    local mark = UnseenFire.active[uid]
    if mark == nil then
        local memory = actor.memory
        if type(memory) ~= "table" or memory.unseenFire == nil or UnseenFire.authoritative() then
            if UnseenFire.runs[uid] ~= nil then return UnseenFire.finish(actor, shell, state) end
            return nil
        end
        mark = UnseenFire.sync(actor, now)
        if mark == nil then
            if UnseenFire.runs[uid] ~= nil then return UnseenFire.finish(actor, shell, state) end
            return nil
        end
    elseif not UnseenFire.authoritative() and type(actor.memory) == "table" and actor.memory.unseenFire == nil then
        UnseenFire.active[uid] = nil
        if UnseenFire.runs[uid] ~= nil then return UnseenFire.finish(actor, shell, state) end
        return nil
    end
    if not UnseenFire.valid(mark, actor, now) or not UnseenFire.on() then
        return UnseenFire.finish(actor, shell, state)
    end
    if not UnseenFire.liveBody(shell) or state.kind == "combat" or state.kind == "retreat"
            or state.kind == "recovering" or state.kind == "healing" or state.intent == "talk_hold" then
        return nil
    end
    local sniper = ProjectALife.SniperAwareness
    if sniper ~= nil and sniper.active[uid] ~= nil then
        UnseenFire.metrics.deferred = UnseenFire.metrics.deferred + 1
        return nil
    end
    local data = type(shell.getModData) == "function" and shell:getModData() or {}
    if data.ProjectALifeInjured ~= nil or data.ProjectALifeHealDoneAtMs ~= nil then return nil end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.isBusy) == "function" and traversal.isBusy(shell, now) then return nil end
    if type(shell.getVehicle) == "function" and shell:getVehicle() ~= nil then return nil end
    local decisions = ProjectALife.DecisionLoop
    if decisions.orders[uid] ~= nil then return nil end
    local run = UnseenFire.runs[uid]
    if run == nil then
        run = UnseenFire.begin(actor, shell, mark, now)
    else
        run.mark = mark
    end
    local mine = state.unseenLease == run
    if mine and state.action ~= nil and state.action.status == "running" then return nil end
    if mine and state.intent == "unseen_hold" and now < run.holdUntilMs then return state end
    if now < run.nextAt then return nil end
    local phase = run.phase
    if phase == "new" then return UnseenFire.startCover(actor, shell, state, run, now) end
    if phase == "cover" then return UnseenFire.startHold(actor, shell, state, run, now) end
    if phase == "hold" then
        if run.role == "advance" then return UnseenFire.advance(actor, shell, state, run, now) end
        run.phase = "wait"
        return UnseenFire.hold(actor, state, run, mark.untilMs)
    end
    if phase == "advance" then return UnseenFire.advance(actor, shell, state, run, now) end
    return UnseenFire.hold(actor, state, run, mark.untilMs)
end

function UnseenFire.reset()
    UnseenFire.active, UnseenFire.runs, UnseenFire.groupAt = {}, {}, {}
    UnseenFire.nextPruneAtMs = 0
    UnseenFire.metrics = { hits = 0, marks = 0, members = 0, published = 0, near = 0, stance = 0, throttled = 0,
        reacted = 0, cover = 0, advance = 0, flee = 0, fired = 0, expired = 0, refused = 0, deferred = 0,
        held = 0, legs = 0, arrived = 0 }
end

return UnseenFire
