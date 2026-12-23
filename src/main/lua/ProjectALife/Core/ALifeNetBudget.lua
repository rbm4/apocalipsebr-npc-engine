require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeFileIO"

ProjectALife = ProjectALife or {}

if ProjectALife.NetBudget ~= nil then return ProjectALife.NetBudget end

-- PZ 42.23 enforces the per-connection packet rate (MaxPacketsPerSecond, default 300) on the one ClientCommand packet
-- type every Lua sendClientCommand shares. Client: one 1 s window over A-Life sends; fx sends are shed first, the
-- report gap stretches, critical sends are only counted. Server: per-player counts of ProjectALife commands.
-- Shedding and pacing run on a 42.23+ MP client only; counting runs everywhere.
local Net = {
    perSecond = 150,
    fxShare = 0.6,
    stateShare = 0.8,
    stateGapMs = 500,
    windowMs = 1000,
    creatorPerTick = 20,
    creatorPerSecond = 100,
    qaAlways = false,
    window = { startMs = nil, count = 0 },
    pace = { startMs = nil, count = 0 },
    outbox = {},
    peak = 0,
    metrics = { sent = 0, dropped = 0, stretched = 0, merged = 0, queued = 0, paced = 0, queueFailed = 0,
        byClass = {}, droppedBy = {} },
    server = { players = {}, peak = 0, peakWho = "", total = 0 },
}
ProjectALife.NetBudget = Net

function Net.now()
    if type(Net.clock) == "function" then return tonumber(Net.clock()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Net.client()
    return type(isClient) == "function" and isClient() == true
end

function Net.rowOn(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function Net.newer()
    local fileIO = ProjectALife.FileIO
    return fileIO ~= nil and type(fileIO.pzAtLeast) == "function" and fileIO.pzAtLeast(42, 23) == true
end

-- row on, MP client, PZ 42.23+
function Net.active(name)
    return Net.client() and Net.rowOn(name) and Net.newer()
end

function Net.roll(window, now)
    if window.startMs == nil or now < window.startMs or now - window.startMs >= Net.windowMs then
        if window == Net.window and window.count > Net.peak then Net.peak = window.count end
        window.startMs, window.count = now, 0
    end
    return window
end

function Net.bump(name, map)
    map[name] = (map[name] or 0) + 1
end

-- counts one send; false = an fx send shed by the budget (caller skips it)
function Net.allow(class)
    local window = Net.roll(Net.window, Net.now())
    if class == "fx" and window.count >= Net.perSecond * Net.fxShare and Net.active("net_send_budget") then
        Net.metrics.dropped = Net.metrics.dropped + 1
        Net.bump(class, Net.metrics.droppedBy)
        return false
    end
    window.count = window.count + 1
    if window.count > Net.peak then Net.peak = window.count end
    Net.metrics.sent = Net.metrics.sent + 1
    Net.bump(class, Net.metrics.byClass)
    return true
end

-- critical / state sends: counted, never shed
function Net.count(class)
    return Net.allow(class)
end

-- report gap: base on 42.22; a pose-dirty report waits stateGapMs once the window passed stateShare of the budget
function Net.reportGapMs(base, dirty)
    if dirty ~= true then return base end
    local window = Net.roll(Net.window, Net.now())
    if window.count < Net.perSecond * Net.stateShare or not Net.active("net_send_budget") then return base end
    Net.metrics.stretched = Net.metrics.stretched + 1
    if base > Net.stateGapMs then return base end
    return Net.stateGapMs
end

-- executorPose: true = do not send it; the next report (at most reportRateLimitMs later) carries the pose
function Net.holdPose(entry)
    if type(entry) ~= "table" then return false end
    if Net.active("net_pose_merge") then
        entry.poseDirty = true
        Net.metrics.merged = Net.metrics.merged + 1
        return true
    end
    if not Net.allow("fx") then
        entry.poseDirty = true
        return true
    end
    return false
end

-- ---------------------------------------------------------------- paced queue (Creator upload)

function Net.paceOn()
    return Net.active("net_creator_pace")
end

function Net.enqueue(player, module, command, list, group)
    if type(list) ~= "table" or #list == 0 then return false end
    for index = 1, #list do
        Net.outbox[#Net.outbox + 1] = { player = player, module = module, command = command, args = list[index], group = group }
    end
    Net.metrics.queued = Net.metrics.queued + #list
    Net.arm()
    return true
end

function Net.arm()
    if Net.armed == true or type(Events) ~= "table" or Events.OnTick == nil or type(Events.OnTick.Add) ~= "function" then
        return false
    end
    Net.armed = true
    Events.OnTick.Add(Net.pump)
    return true
end

function Net.disarm()
    if Net.armed ~= true then return false end
    Net.armed = false
    if type(Events) == "table" and Events.OnTick ~= nil and type(Events.OnTick.Remove) == "function" then
        Events.OnTick.Remove(Net.pump)
    end
    return true
end

function Net.dropGroup(group)
    local kept = {}
    for index = 1, #Net.outbox do
        if Net.outbox[index].group ~= group then kept[#kept + 1] = Net.outbox[index] end
    end
    Net.outbox = kept
end

function Net.pump()
    local pace = Net.roll(Net.pace, Net.now())
    local sent = 0
    while #Net.outbox > 0 and sent < Net.creatorPerTick and pace.count < Net.creatorPerSecond do
        local item = table.remove(Net.outbox, 1)
        local ok, result = false, nil
        if type(sendClientCommand) == "function" then
            ok, result = pcall(sendClientCommand, item.player, item.module, item.command, item.args)
        end
        sent, pace.count = sent + 1, pace.count + 1
        Net.count("critical")
        if not ok or result == false then
            Net.metrics.queueFailed = Net.metrics.queueFailed + 1
            if item.group ~= nil then Net.dropGroup(item.group) end
        else
            Net.metrics.paced = Net.metrics.paced + 1
        end
    end
    if #Net.outbox == 0 then Net.disarm() end
    return sent
end

-- ---------------------------------------------------------------- server counters

function Net.who(player)
    if player == nil or type(player.getUsername) ~= "function" then return "?" end
    local ok, name = pcall(player.getUsername, player)
    if ok and name ~= nil then return tostring(name) end
    return "?"
end

function Net.seen(player, command)
    local server = Net.server
    local who = Net.who(player)
    local row = server.players[who]
    if row == nil then
        row = { startMs = nil, count = 0, peak = 0, peakCommand = "" }
        server.players[who] = row
    end
    Net.roll(row, Net.now())
    row.count = row.count + 1
    server.total = server.total + 1
    if row.count > row.peak then row.peak, row.peakCommand = row.count, tostring(command) end
    if row.count > server.peak then server.peak, server.peakWho = row.count, who end
    return row.count
end

function Net.qaLine()
    if not Net.rowOn("net_count_qa") or not (Net.qaAlways == true or Net.newer()) then return "" end
    local m = Net.metrics
    local fx = m.droppedBy.fx or 0
    local fence = ProjectALife.AIFence
    local cuts = fence ~= nil and type(fence.metrics) == "table" and fence.metrics.staggerCutsMp or 0
    return " net=" .. tostring(m.sent) .. "/drop:" .. tostring(fx) .. "/stretch:" .. tostring(m.stretched)
        .. "/merge:" .. tostring(m.merged) .. " netPeak=" .. tostring(Net.peak) .. "/" .. tostring(Net.perSecond)
        .. " paced=" .. tostring(m.paced) .. "/" .. tostring(m.queueFailed) .. "/left:" .. tostring(#Net.outbox)
        .. " srvPeak=" .. tostring(Net.server.peak) .. ":" .. tostring(Net.server.peakWho)
        .. " srvTotal=" .. tostring(Net.server.total) .. " staggerCutsMp=" .. tostring(cuts or 0)
end

return Net
