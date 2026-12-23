require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.AimAlign ~= nil then return ProjectALife.AimAlign end

local Align = {
    row = "aimfix_align",
    data = {
        toleranceDeg = 8,
        maxDelayMs = 400,
        fireAnywayDeg = 20,
        hardCapMs = 1200,
        retryMs = 60,
        staleMs = 1000,
        forceWindowMs = 1500,
        snapRetryMs = 3000,
        minReach = 0.35,
        splitTiles = 0.75,
    },
    metrics = {
        shots = 0, unmeasured = 0, errSumDeg = 0, errAvgDeg = 0, errMaxDeg = 0,
        overTolerance = 0, overFireLimit = 0,
        delayed = 0, holdTicks = 0, forced = 0, snaps = 0, giveUps = 0, stampSplits = 0,
    },
    state = setmetatable({}, { __mode = "k" }),
}
ProjectALife.AimAlign = Align

function Align.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function"
        and experiments.enabled(Align.row) == true
end

function Align.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Align.reset()
    Align.state = setmetatable({}, { __mode = "k" })
    for key in pairs(Align.metrics) do Align.metrics[key] = 0 end
end

function Align.xyOf(body)
    local kind = type(body)
    if kind ~= "table" and kind ~= "userdata" then return nil end
    local gx, gy = body.getX, body.getY
    if gx == nil or gy == nil then return nil end
    return gx(body), gy(body)
end

function Align.errorTo(shell, tx, ty)
    if shell == nil or type(shell.getForwardDirection) ~= "function" then return nil end
    tx, ty = tonumber(tx), tonumber(ty)
    local sx, sy = Align.xyOf(shell)
    if sx == nil or tx == nil or ty == nil then return nil end
    local forward = shell:getForwardDirection()
    if forward == nil then return nil end
    local fx, fy = forward:getX(), forward:getY()
    local dx, dy = tx - sx, ty - sy
    local reach, facing = math.sqrt(dx * dx + dy * dy), math.sqrt(fx * fx + fy * fy)
    if reach < Align.data.minReach or facing < 0.01 then return nil end
    local cosine = (fx * dx + fy * dy) / (reach * facing)
    if cosine > 1 then cosine = 1 elseif cosine < -1 then cosine = -1 end
    return math.deg(math.acos(cosine))
end

function Align.round(value)
    return math.floor(value * 10 + 0.5) / 10
end

function Align.turn(shell, tx, ty, now)
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.faceAimPoint) ~= "function" then return false end
    return fence.faceAimPoint(shell, tx, ty, now) == true
end

function Align.snap(shell, tx, ty, now)
    local fence = ProjectALife.AIFence
    if fence == nil or type(fence.snapDirection) ~= "function" then return false end
    if type(fence.faceRequest) == "function" and fence.faceRequest(shell, tx, ty, "snap", now) == true then return true end
    local sx, sy = Align.xyOf(shell)
    if sx == nil then return false end
    local dx, dy = tx - sx, ty - sy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then return false end
    dx, dy = dx / length, dy / length
    if type(fence.aimFacing) == "table" then fence.aimFacing[shell] = { x = dx, y = dy, atMs = now } end
    if type(fence.faceNote) == "function" then pcall(fence.faceNote, shell, "snap", dx, dy, tx, ty, now) end
    return pcall(fence.snapDirection, shell, dx, dy) == true
end

function Align.hold(shell, target, now, px, py)
    if not Align.on() then return false end
    local tx, ty = px, py
    if tx == nil then tx, ty = Align.xyOf(target) end
    local err = Align.errorTo(shell, tx, ty)
    local state = Align.state
    if err == nil then
        state[shell] = nil
        return false
    end
    local d, m = Align.data, Align.metrics
    now = tonumber(now) or Align.nowMs()
    local entry = state[shell]
    if err <= d.toleranceDeg then
        if entry ~= nil then entry.sinceMs = nil end
        return false
    end
    if entry ~= nil and err < d.fireAnywayDeg and now < (entry.forceUntilMs or 0) then return false end
    if entry == nil then
        entry = {}
        state[shell] = entry
    end
    if entry.snapAtMs ~= nil and now - entry.snapAtMs < d.snapRetryMs and err > d.fireAnywayDeg then
        m.giveUps = m.giveUps + 1
        return false
    end
    if entry.sinceMs == nil or entry.target ~= target or now - (entry.lastMs or 0) > d.staleMs then
        entry.sinceMs, entry.target = now, target
        m.delayed = m.delayed + 1
    end
    entry.lastMs = now
    local waited = now - entry.sinceMs
    if waited >= d.maxDelayMs and err < d.fireAnywayDeg then
        m.forced = m.forced + 1
        entry.sinceMs = nil
        entry.forceUntilMs = now + d.forceWindowMs
        return false
    end
    if waited >= d.hardCapMs then
        m.snaps = m.snaps + 1
        entry.sinceMs = nil
        entry.snapAtMs = now
        Align.snap(shell, tx, ty, now)
        return false
    end
    m.holdTicks = m.holdTicks + 1
    Align.turn(shell, tx, ty, now)
    return true
end

function Align.holds(shell, target, now, px, py)
    local ok, held = pcall(Align.hold, shell, target, now, px, py)
    return ok and held == true
end

function Align.limit()
    return Align.data.fireAnywayDeg
end

function Align.noteError(shell, tx, ty)
    local m, d = Align.metrics, Align.data
    local err = Align.errorTo(shell, tx, ty)
    if err == nil then
        m.unmeasured = m.unmeasured + 1
        return nil
    end
    m.shots = m.shots + 1
    m.errSumDeg = m.errSumDeg + err
    m.errAvgDeg = Align.round(m.errSumDeg / m.shots)
    if err > m.errMaxDeg then m.errMaxDeg = Align.round(err) end
    if err > d.toleranceDeg then m.overTolerance = m.overTolerance + 1 end
    if err > d.fireAnywayDeg then m.overFireLimit = m.overFireLimit + 1 end
    return err
end

function Align.noteShot(shell, target, weapon)
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.shotDescriptor) ~= "function" then return nil end
    local shot = combat.shotDescriptor(shell, target, weapon)
    if shot == nil or shot.toX == nil then return nil end
    local tx, ty = Align.xyOf(target)
    local data = type(combat.dataOf) == "function" and combat.dataOf(shell) or nil
    local ax = type(data) == "table" and tonumber(data.ProjectALifeAimAtX) or nil
    local ay = type(data) == "table" and tonumber(data.ProjectALifeAimAtY) or nil
    if tx ~= nil and ax ~= nil and ay ~= nil then
        local dx, dy = ax - tx, ay - ty
        local split = Align.data.splitTiles
        if dx * dx + dy * dy > split * split then Align.metrics.stampSplits = Align.metrics.stampSplits + 1 end
    end
    return Align.noteError(shell, shot.toX, shot.toY)
end

function Align.noteShotSafe(shell, target, weapon)
    pcall(Align.noteShot, shell, target, weapon)
end

function Align.line()
    local m = Align.metrics
    return "aimErr avg=" .. m.errAvgDeg .. " max=" .. m.errMaxDeg .. " shots=" .. m.shots
        .. " delayed=" .. m.delayed .. " forced=" .. m.forced .. " snaps=" .. m.snaps .. " giveUps=" .. m.giveUps
        .. " over" .. Align.data.toleranceDeg .. "=" .. m.overTolerance
        .. " over" .. Align.data.fireAnywayDeg .. "=" .. m.overFireLimit
        .. " stampSplits=" .. m.stampSplits .. " row=" .. (Align.on() and "on" or "off")
end

function Align.qaLine()
    return "[ALIFE-QA] AimAlign: " .. Align.line()
end

return Align
