ProjectALife = ProjectALife or {}

if ProjectALife.ZombieLod ~= nil then return ProjectALife.ZombieLod end

local Lod = {
    farTiles = 70,
    refreshMs = 500,
    cap = 512,
    players = {},
    playerCount = 0,
    refreshAt = nil,
    turn = {},
    turnCount = 0,
    metrics = { skipped = 0, ran = 0, urgent = 0, near = 0 },
}
for index = 1, 4 do Lod.players[index] = { x = 0, y = 0 } end
ProjectALife.ZombieLod = Lod

function Lod.enabled()
    local lab = ProjectALife.Experiments
    if lab == nil then return false end
    local stamp = type(lab.memoStamp) == "function" and lab.memoStamp() or nil
    if stamp ~= nil and Lod.enabledAt == stamp then return Lod.enabledValue end
    local on = lab.enabled("perfheavy_zombie_lod") == true
    Lod.enabledAt, Lod.enabledValue = stamp, on
    return on
end

function Lod.clock()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return nil
end

function Lod.refresh(now)
    Lod.refreshAt = now + Lod.refreshMs
    local count = 0
    if type(getSpecificPlayer) == "function" then
        local active = type(getNumActivePlayers) == "function" and tonumber(getNumActivePlayers()) or 1
        for index = 0, math.min(4, math.max(1, active)) - 1 do
            local player = getSpecificPlayer(index)
            if player ~= nil and type(player.getX) == "function" and type(player.getY) == "function" then
                count = count + 1
                local row = Lod.players[count]
                row.x, row.y = player:getX(), player:getY()
            end
        end
    end
    Lod.playerCount = count
end

function Lod.farFromPlayers(x, y)
    local limit = Lod.farTiles * Lod.farTiles
    for index = 1, Lod.playerCount do
        local row = Lod.players[index]
        local dx, dy = x - row.x, y - row.y
        if dx * dx + dy * dy <= limit then return false end
    end
    return true
end

function Lod.urgent(shell, fence, now)
    if fence.pendingHit[shell] ~= nil or fence.reactionRecovery[shell] then return true end
    local until_ = fence.hitWindowUntilMs[shell]
    return until_ ~= nil and until_ > now
end

function Lod.skipApply(shell, fence)
    if not Lod.enabled() then return false end
    local now = Lod.clock()
    if now == nil then return false end
    if Lod.refreshAt == nil or now >= Lod.refreshAt then Lod.refresh(now) end
    if Lod.playerCount == 0 then return false end
    if type(shell.getX) ~= "function" or type(shell.getY) ~= "function" then return false end
    if not Lod.farFromPlayers(shell:getX(), shell:getY()) then
        Lod.metrics.near = Lod.metrics.near + 1
        return false
    end
    if Lod.urgent(shell, fence, now) then
        Lod.metrics.urgent = Lod.metrics.urgent + 1
        return false
    end
    local skip = Lod.turn[shell] ~= true
    if Lod.turn[shell] == nil then Lod.turnCount = Lod.turnCount + 1 end
    if Lod.turnCount > Lod.cap then
        Lod.turn, Lod.turnCount = {}, 0
    end
    Lod.turn[shell] = skip
    if skip then
        Lod.metrics.skipped = Lod.metrics.skipped + 1
        return true
    end
    Lod.metrics.ran = Lod.metrics.ran + 1
    return false
end

return Lod
