require "ProjectALife/Core/ALifeHandlers"
ProjectALife = ProjectALife or {}
local C = { settings = { warningSeconds = 3, idleMs = 300000, maximumPairs = 256 }, pairs = {}, count = 0,
    metrics = { warnings = 0, ready = 0, refused = 0 } }
ProjectALife.Checkpoints = C

function C.enabled()
    local settings = ProjectALife.Settings ~= nil and ProjectALife.Settings.current or nil
    if type(settings) == "table" and settings.outpostsBridgeHostile ~= nil then return settings.outpostsBridgeHostile == true end
    local vars = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    return type(vars) ~= "table" or vars.Outposts_BridgeHostile ~= false
end

function C.faction(actor)
    local catalog = ProjectALife.Catalog
    return type(actor) == "table" and catalog ~= nil and catalog.faction(actor.factionId) or nil
end

function C.applies(actor)
    local faction = C.faction(actor)
    return C.enabled() and faction ~= nil and type(faction.general) == "table" and faction.general.checkpoint == true
end

function C.warns(actor)
    if C.applies(actor) then return true end
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("outpost_guard_warns") ~= true then return false end
    return C.hostileGuard(actor)
end

function C.stance(faction)
    if type(faction) ~= "table" or type(faction.general) ~= "table" or faction.general.checkpoint ~= true then return nil end
    if not C.enabled() then return faction.general.checkpointPeace or "careful" end
    return type(faction.relations) == "table" and faction.relations.player or "hostile"
end

function C.hostileGuard(actor)
    if not C.enabled() or type(actor) ~= "table" then return false end
    local memory = type(actor.memory) == "table" and actor.memory or {}
    if memory.outpostId ~= nil or memory.garrisonPost ~= nil or memory.encounterKind == "outpost" then return true end
    local faction = C.faction(actor)
    return faction ~= nil and type(faction.general) == "table" and faction.general.checkpoint == true
        and type(faction.spawn) == "table" and faction.spawn.natural == false
end

function C.authority(shell)
    if not (type(isClient) == "function" and isClient()) then return true end
    local executor = ProjectALife.Executor
    return executor ~= nil and type(executor.authorityFor) == "function" and executor.authorityFor(shell) == true
end

function C.ready(actor, shell, player, now)
    if not C.authority(shell) then return false end
    if not C.warns(actor) then return true end
    local fair = ProjectALife.Fairness
    local key = fair ~= nil and fair.keyOf(player) or nil
    if key == nil then return false end
    local memory = actor.memory or {}
    local id = tostring(memory.outpostId or memory.groupId or actor.uid) .. "|" .. key
    local seconds = math.max(0, math.min(30, tonumber(C.settings.warningSeconds) or 3))
    if seconds == 0 then return true end
    local entry = C.pairs[id]
    if entry == nil or now < entry.started or now - entry.seen > C.settings.idleMs then
        if entry == nil and C.count >= C.settings.maximumPairs then
            for oldId, old in pairs(C.pairs) do
                if now < old.started or now - old.seen > C.settings.idleMs then C.pairs[oldId], C.count = nil, C.count - 1 end
            end
            if C.count >= C.settings.maximumPairs then C.metrics.refused = C.metrics.refused + 1 return false end
        end
        if entry == nil then C.count = C.count + 1 end
        entry = { started = now, seen = now, readyAt = now + seconds * 1000 }
        C.pairs[id] = entry
        fair.warn(actor, shell, player, now, seconds * 1000)
        C.metrics.warnings = C.metrics.warnings + 1
    end
    entry.seen = now
    if now >= entry.readyAt then C.metrics.ready = C.metrics.ready + 1 return true end
    return false
end

function C.qaLine()
    return "[ALIFE-QA] Checkpoints: hostile=" .. tostring(C.enabled()) .. " warnings=" .. C.metrics.warnings
        .. " ready=" .. C.metrics.ready .. " pairs=" .. C.count .. " delay=" .. C.settings.warningSeconds
end

function C.fireLane(actor, shell, target, now)
    if not C.applies(actor) or not C.authority(shell) then return nil end
    local line, combat, control = ProjectALife.LineOfFire, ProjectALife.Combat, ProjectALife.FireControl
    if line == nil or combat == nil or control == nil or type(line.firstBodyOnLine) ~= "function"
            or type(combat.friendlyBody) ~= "function" then return nil end
    local body = line.firstBodyOnLine(shell, target)
    if body == nil or not combat.friendlyBody(actor, shell, body) then return nil end
    C.metrics.blockedLanes = (C.metrics.blockedLanes or 0) + 1
    return control.lane(shell, target, now)
end

function C.repostTick()
    if type(isClient) == "function" and isClient() then return end
    local registry, sites, presets = ProjectALife.ActorRegistry, ProjectALife.OutpostRegistry, ProjectALife.OutpostPresets
    if registry == nil or sites == nil or presets == nil or type(registry.order) ~= "table"
            or type(registry.records) ~= "table" or type(registry.updateTransient) ~= "function" then return end
    local now = type(getTimestampMs) == "function" and getTimestampMs() or 0
    if C.scanAt ~= nil and now >= C.scanAt - 30000 and now < C.scanAt then return end
    C.cursor = tonumber(C.cursor) or 1
    for _ = 1, 32 do
        if C.cursor > #registry.order then C.cursor, C.scanAt = 1, now + 30000 return end
        local actor = registry.records[registry.order[C.cursor]]
        C.cursor = C.cursor + 1
        local memory = actor ~= nil and actor.memory or nil
        if type(memory) == "table" and memory.outpostId ~= nil and memory.checkpointPostsVersion ~= 1
                and type(memory.garrisonPost) == "table" and actor.lifecycle ~= "dead" then
            local site = sites.read(memory.outpostId)
            local preset = site ~= nil and presets.get(site.presetId) or nil
            if preset ~= nil and preset.postsVersion == 1 and site.factionId == actor.factionId and site.state ~= "expired" then
                local index, nearest = nil, nil
                for slot, post in ipairs(site.posts or {}) do
                    local d = (post.x - memory.garrisonPost.x)^2 + (post.y - memory.garrisonPost.y)^2
                    if nearest == nil or d < nearest then index, nearest = slot, d end
                end
                local post = index ~= nil and C.presetPost(site, preset, site.posts[index]) or nil
                if post ~= nil then
                    local done = registry.updateTransient(actor.uid, actor.revision, function(current)
                        local m = current.memory
                        m.garrisonPost = { x = site.x + post.x + .5, y = site.y + post.y + .5, z = site.bounds.z or 0 }
                        m.stancePost, m.stancePostUntilMs, m.holdPost, m.garrisonRest = nil, nil, nil, nil
                        m.stanceRole, m.checkpointPostsVersion = post.role, 1
                        m.stanceRoute, m.stanceRouteIndex = C.route(site, post), 1
                        m.stanceFace = post.face ~= nil and { x = site.x + post.face.x, y = site.y + post.face.y } or nil
                        if type(m.scripted) == "table" then m.scripted.holdPost = false end
                    end, true)
                    if done then C.metrics.reposted = (C.metrics.reposted or 0) + 1 end
                    return
                end
            end
        end
    end
end

function C.presetPost(site, preset, built)
    if type(built) ~= "table" or type(preset.posts) ~= "table" then return nil end
    local bx, by = math.floor(tonumber(built.x) or 0), math.floor(tonumber(built.y) or 0)
    for _, post in ipairs(preset.posts) do
        if math.floor(site.x + post.x) == bx and math.floor(site.y + post.y) == by then return post end
    end
    return nil
end

function C.route(site, post)
    if type(post.route) ~= "table" then return nil end
    local route = {}
    for index = 1, math.min(#post.route, 8) do
        local point = post.route[index]
        route[index] = { x = site.x + point.x + .5, y = site.y + point.y + .5, z = site.bounds.z or 0 }
    end
    return route
end

function C.asleep()
    local at = C.scanAt
    if at == nil or type(getTimestampMs) ~= "function" then return false end
    local now = getTimestampMs()
    if not (now >= at - 30000 and now < at) then return false end
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf8_idle") == true
end

function C.onTick()
    if C.asleep() then return end
    local runtime = ProjectALife.Runtime
    if runtime ~= nil and type(runtime.measureEvent) == "function" then return runtime.measureEvent("checkpoint_posts", C.repostTick) end
    return C.repostTick()
end

if Events ~= nil and Events.OnTick ~= nil then if ProjectALife.Handlers ~= nil then ProjectALife.Handlers.add("OnTick", "ALifeCheckpoints", C.onTick) else Events.OnTick.Add(C.onTick) end end
return C
