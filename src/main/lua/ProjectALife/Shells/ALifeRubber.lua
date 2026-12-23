require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.Rubber ~= nil then
    return ProjectALife.Rubber
end

local Rubber = {
    settings = {
        jumpTiles = 1.5,
        logGapMs = 60000,
        sameFrameMs = 40,
        softStepTiles = 0.15,
        sampleMs = 200,
        sampleGapMaxMs = 1500,
        writerWindowMs = 1500,
        strayTiles = 0.5,
        strayWriterQuietMs = 1200,
        strayCancelGapMs = 2000,
    },
    priority = {
        ["Injury.drag"] = 3, ["Injury.crawl"] = 3, ["IdleLife.snapTo"] = 3, ["VisitorLife.unstick"] = 3,
        ["Horde.shove"] = 2,
        ["Injury.anchor"] = 1, ["AIFence.crowdNudge"] = 1, ["AIFence.yieldReturn"] = 1,
        ["AIFence.shoveMate"] = 1, ["AIFence.stepAside"] = 1, ["Horde.unstack"] = 1,
    },
    soft = {
        ["Injury.anchor"] = true, ["AIFence.crowdNudge"] = true, ["AIFence.yieldReturn"] = true,
        ["AIFence.shoveMate"] = true, ["AIFence.stepAside"] = true, ["Horde.unstack"] = true,
    },
    skipStates = { "climb", "fall", "ragdoll", "getup", "hitreaction", "staggerback", "bump", "lunge" },
    writes = setmetatable({}, { __mode = "k" }),
    samples = setmetatable({}, { __mode = "k" }),
    loggedAt = setmetatable({}, { __mode = "k" }),
    strayAt = setmetatable({}, { __mode = "k" }),
    metrics = { jumps = 0, logged = 0, refused = 0, clamped = 0, strayCancels = 0, byWriter = {}, byRefused = {} },
}
ProjectALife.Rubber = Rubber

Rubber.experiments = ProjectALife.Experiments

function Rubber.on()
    local experiments = Rubber.experiments
    return experiments ~= nil and experiments.enabled("rubberband_fix") == true
end

function Rubber.clock()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Rubber.bump(map, key)
    map[key] = (map[key] or 0) + 1
end

function Rubber.admit(shell, by, nx, ny)
    if not Rubber.on() or shell == nil then return nx, ny end
    local label = tostring(by or "?")
    local now = Rubber.clock()
    local settings = Rubber.settings
    local prior = Rubber.writes[shell]
    local rank = Rubber.priority[label] or 2
    if prior ~= nil and prior.by ~= label and now >= prior.atMs and now - prior.atMs < settings.sameFrameMs
            and rank <= (Rubber.priority[prior.by] or 2) then
        Rubber.metrics.refused = Rubber.metrics.refused + 1
        Rubber.bump(Rubber.metrics.byRefused, label)
        return nil
    end
    if Rubber.soft[label] == true and type(shell.getX) == "function" then
        local sx, sy = shell:getX(), shell:getY()
        local dx, dy = nx - sx, ny - sy
        local length = math.sqrt(dx * dx + dy * dy)
        if length > settings.softStepTiles then
            local scale = settings.softStepTiles / length
            nx, ny = sx + dx * scale, sy + dy * scale
            Rubber.metrics.clamped = Rubber.metrics.clamped + 1
        end
    end
    if prior == nil then
        prior = {}
        Rubber.writes[shell] = prior
    end
    prior.by, prior.atMs = label, now
    return nx, ny
end

function Rubber.stateSkipped(state)
    state = tostring(state or "")
    for index = 1, #Rubber.skipStates do
        if string.find(state, Rubber.skipStates[index], 1, true) ~= nil then return true end
    end
    return false
end

function Rubber.standing(shell, data, state)
    if data.ProjectALifePathActive == true then return false end
    local kind = data.ProjectALifeBehaviorState
    if kind ~= nil and kind ~= "idle" then return false end
    if Rubber.stateSkipped(state) then return false end
    if type(shell.getVehicle) == "function" and shell:getVehicle() ~= nil then return false end
    local traversal = ProjectALife.ObstacleTraversal
    if traversal ~= nil and type(traversal.active) == "table" and traversal.active[shell] ~= nil then return false end
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.current) == "table" and animations.current[shell] ~= nil then return false end
    return true
end

function Rubber.report(shell, data, jump, row, x, y, z, state, writer, gap)
    Rubber.metrics.jumps = Rubber.metrics.jumps + 1
    Rubber.bump(Rubber.metrics.byWriter, writer)
    local uid = tostring(data.ProjectALifeUID or "?")
    local now = row.atMs
    local last = Rubber.loggedAt[shell]
    if last ~= nil and now >= last and now - last < Rubber.settings.logGapMs then return end
    Rubber.loggedAt[shell] = now
    Rubber.metrics.logged = Rubber.metrics.logged + 1
    local text = string.format("npc=%s jump=%.2f writer=%s from=%.1f,%.1f to=%.1f,%.1f z=%s state=%s beh=%s intent=%s gapMs=%d",
        uid, jump, writer, row.x, row.y, x, y, tostring(z), tostring(state), tostring(data.ProjectALifeBehaviorState),
        tostring(data.ProjectALifeBehaviorIntent), gap)
    print("[ALIFE-RUBBER] " .. text)
    local box = ProjectALife.BlackBox
    if box ~= nil and box.enabled == true and type(box.note) == "function" then
        pcall(box.note, shell, "rubber", text)
    end
end

function Rubber.cancelStray(shell, data, now)
    local at = Rubber.strayAt[shell]
    if at ~= nil and now >= at and now - at < Rubber.settings.strayCancelGapMs then return end
    Rubber.strayAt[shell] = now
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.releaseGroundPath) ~= "function" then return end
    fence.releaseGroundPath(shell)
    Rubber.metrics.strayCancels = Rubber.metrics.strayCancels + 1
end

function Rubber.beat(shell, data, now, state)
    if not Rubber.on() or type(data) ~= "table" then return end
    local settings = Rubber.settings
    now = tonumber(now) or Rubber.clock()
    local row = Rubber.samples[shell]
    if row ~= nil and now >= row.atMs and now - row.atMs < settings.sampleMs then return end
    local fence = ProjectALife.AIFence
    if fence ~= nil and fence.authorityFor(shell) ~= true then return end
    local x, y, z = shell:getX(), shell:getY(), shell:getZ()
    local standing = Rubber.standing(shell, data, state)
    if row == nil then
        row = {}
        Rubber.samples[shell] = row
    elseif row.standing == true and standing == true and row.z == z then
        local gap = now - row.atMs
        if gap >= 0 and gap <= settings.sampleGapMaxMs then
            local dx, dy = x - row.x, y - row.y
            local distance = math.sqrt(dx * dx + dy * dy)
            local write = Rubber.writes[shell]
            local writer = "engine"
            if write ~= nil and now >= write.atMs and now - write.atMs <= settings.writerWindowMs then writer = write.by end
            if distance > settings.jumpTiles then
                Rubber.report(shell, data, distance, { x = row.x, y = row.y, atMs = now }, x, y, z, state, writer, gap)
            elseif distance > settings.strayTiles and writer == "engine"
                    and (write == nil or now - write.atMs > settings.strayWriterQuietMs) then
                Rubber.cancelStray(shell, data, now)
            end
        end
    end
    row.x, row.y, row.z, row.atMs, row.standing = x, y, z, now, standing
end

return Rubber
