require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Kite = {
    settings = {
        faceHoldMs = 900,
        maxTiles = 30,
        backDot = 0,
        leaveDot = 0.3,
        backDwellMs = 600,
        minLegTiles = 0.5,
        zombies = false,
        dwellMs = 800,
        remoteHoldMs = 4000,
        dressTiles = 30,
        underFireMs = 5000,
        underFireLevel = 25,
    },
    dwellPhases = { approach = true, cover = true, reposition = true },
    idlePhases = { [""] = true, idle = true, aborted = true },
    metrics = { stamps = 0, walked = 0, held = 0, gaitVetoes = 0, strafes = 0, standUps = 0, dwellHeld = 0, dressBlocked = 0 },
}
ProjectALife.CombatKite = Kite

function Kite.on()
    local experiments = ProjectALife.Experiments
    if experiments ~= nil and type(experiments.memoEnabled) == "function" then return experiments.memoEnabled("combatkite_face") end
    return experiments ~= nil and experiments.enabled("combatkite_face") == true
end

function Kite.dwellOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("combatkite_dwell") == true
end

function Kite.dataOf(shell)
    if shell == nil or type(shell.getModData) ~= "function" then return nil end
    local data = shell:getModData()
    if type(data) ~= "table" then return nil end
    return data
end

function Kite.stamp(shell, target, weapon, now)
    if not Kite.on() or target == nil or weapon == nil then return false end
    now = tonumber(now) or 0
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.isRanged) ~= "function" or not combat.isRanged(weapon) then return false end
    local data = Kite.dataOf(shell)
    if data == nil or data.ProjectALifeLastLineClear ~= true then return false end
    if Kite.settings.zombies ~= true and type(combat.kindOf) == "function" and combat.kindOf(target) == "zombie" then
        return false
    end
    local reach = Kite.settings.maxTiles
    if type(combat.maximumRange) == "function" then
        reach = math.min(reach, tonumber(combat.maximumRange(weapon, shell)) or reach)
    end
    if type(combat.distanceSquared) ~= "function" or combat.distanceSquared(shell, target) > reach * reach then
        return false
    end
    data.ProjectALifeKiteFaceUntilMs = now + Kite.settings.faceHoldMs
    data.ProjectALifeKiteRemote = nil
    Kite.metrics.stamps = Kite.metrics.stamps + 1
    return true
end

function Kite.released(data, now)
    if Kite.idlePhases[tostring(data.ProjectALifeCombatPhase or "")] then return true end
    if now < (tonumber(data.ProjectALifeFlightUntilMs) or 0) then return true end
    if now < (tonumber(data.ProjectALifePanicUntilMs) or 0)
            and tostring(data.ProjectALifePanicRoll or "fire") ~= "fire" then
        return true
    end
    return false
end

function Kite.facing(data, now)
    if type(data) ~= "table" or not Kite.on() then return false end
    now = tonumber(now) or 0
    if now >= (tonumber(data.ProjectALifeKiteFaceUntilMs) or 0) then return false end
    if data.ProjectALifeWeaponHeld ~= true then return false end
    local carry = data.ProjectALifeWeaponClass
    if carry ~= "rifle" and carry ~= "handgun" then return false end
    if (tonumber(data.ProjectALifeAimAtX) == nil or tonumber(data.ProjectALifeAimAtY) == nil)
            and data.ProjectALifeKiteRemote ~= true then return false end
    return not Kite.released(data, now)
end

function Kite.dot(sx, sy, tx, ty, ax, ay)
    sx, sy, tx, ty, ax, ay = tonumber(sx), tonumber(sy), tonumber(tx), tonumber(ty), tonumber(ax), tonumber(ay)
    if sx == nil or sy == nil or tx == nil or ty == nil or ax == nil or ay == nil then return nil end
    local mx, my = tx - sx, ty - sy
    local fx, fy = ax - sx, ay - sy
    local ml, fl = math.sqrt(mx * mx + my * my), math.sqrt(fx * fx + fy * fy)
    if ml < Kite.settings.minLegTiles or fl < 0.5 then return nil end
    return (mx * fx + my * fy) / (ml * fl)
end

function Kite.pathDot(shell, data)
    if data.ProjectALifePathActive ~= true or type(shell.getPathFindBehavior2) ~= "function" then return nil end
    local behavior = shell:getPathFindBehavior2()
    if behavior == nil or type(behavior.getTargetX) ~= "function" then return nil end
    return Kite.dot(shell:getX(), shell:getY(), behavior:getTargetX(), behavior:getTargetY(),
        data.ProjectALifeAimAtX, data.ProjectALifeAimAtY)
end

function Kite.backing(shell, data, now)
    now = tonumber(now) or 0
    if shell == nil or not Kite.facing(data, now) then return false end
    local s = Kite.settings
    local held = now < (tonumber(data.ProjectALifeKiteBackUntilMs) or 0)
    local dot = Kite.pathDot(shell, data)
    if dot ~= nil and (dot < s.backDot or (held and dot < s.leaveDot)) then
        data.ProjectALifeKiteBackUntilMs = now + s.backDwellMs
        return true
    end
    return held
end

function Kite.limpClip()
    local health = ProjectALife.Health
    return health ~= nil and type(health.settings) == "table" and health.settings.limpWithWeapon == true
end

function Kite.canStrafe(data)
    local craft = ProjectALife.ModuleStrafe
    if craft == nil or type(craft.active) ~= "function" then return true end
    return craft.active(data) == true
end

function Kite.mustHold(data)
    if data.ProjectALifeWoundLeg == true and Kite.limpClip() then return true end
    return not Kite.canStrafe(data)
end

function Kite.backStrafe(shell, data, now)
    if not Kite.backing(shell, data, now) or Kite.mustHold(data) then return false end
    Kite.metrics.strafes = Kite.metrics.strafes + 1
    return true
end

function Kite.leg(shell, destination, pace, now)
    if type(destination) ~= "table" then return nil end
    now = tonumber(now) or 0
    local data = Kite.dataOf(shell)
    if not Kite.facing(data, now) then return nil end
    local dot = Kite.dot(shell:getX(), shell:getY(), destination.x, destination.y,
        data.ProjectALifeAimAtX, data.ProjectALifeAimAtY)
    if dot == nil or dot >= Kite.settings.backDot then return nil end
    data.ProjectALifeKiteBackUntilMs = now + Kite.settings.backDwellMs
    if Kite.mustHold(data) then
        Kite.metrics.held = Kite.metrics.held + 1
        return "hold"
    end
    if pace ~= "walk" then Kite.metrics.walked = Kite.metrics.walked + 1 end
    return "walk"
end

function Kite.gaitVeto(data, now)
    if not Kite.facing(data, now) then return false end
    data.ProjectALifeAwayRunUntilMs = nil
    Kite.metrics.gaitVetoes = Kite.metrics.gaitVetoes + 1
    return true
end

function Kite.standUp(shell, data, now)
    if not Kite.backing(shell, data, now) then return false end
    Kite.metrics.standUps = Kite.metrics.standUps + 1
    return true
end

function Kite.phaseFor(data, phase, now)
    if type(data) ~= "table" or not Kite.dwellOn() then return phase end
    local shown = data.ProjectALifeCombatPhase
    if shown == phase then return phase end
    local since = tonumber(data.ProjectALifeKitePhaseAtMs)
    now = tonumber(now) or 0
    if since ~= nil and now >= since and now - since < Kite.settings.dwellMs
            and Kite.dwellPhases[tostring(phase)] == true and Kite.dwellPhases[tostring(shown)] == true then
        Kite.metrics.dwellHeld = Kite.metrics.dwellHeld + 1
        return shown
    end
    data.ProjectALifeKitePhaseAtMs = now
    return phase
end

function Kite.dressOn()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and experiments.enabled("combatkite_no_dress_under_fire") == true
end

function Kite.lineThreat(shell, data, threat, now)
    if Kite.facing(data, now) then return true end
    if threat == nil or shell == nil then return false end
    local combat = ProjectALife.Combat
    if combat == nil then return false end
    if type(combat.kindOf) == "function" and combat.kindOf(threat) == "zombie" then return false end
    local tiles = Kite.settings.dressTiles
    if type(combat.distanceSquared) ~= "function" or combat.distanceSquared(shell, threat) > tiles * tiles then
        return false
    end
    local sight = ProjectALife.Perception
    if sight == nil or type(sight.visible) ~= "function" then return false end
    return sight.visible(shell, threat) == true
end

function Kite.tookFire(shell, data, now)
    local hitAt = tonumber(data.ProjectALifeLastHitAtMs)
    if hitAt ~= nil and now >= hitAt and now - hitAt <= Kite.settings.underFireMs then return true end
    local suppression = ProjectALife.Suppression
    if suppression == nil or type(suppression.level) ~= "function" then return false end
    return (tonumber(suppression.level(shell, now)) or 0) >= Kite.settings.underFireLevel
end

function Kite.dressBlocked(shell, data, threat, now)
    if type(data) ~= "table" or not Kite.dressOn() then return false end
    now = tonumber(now) or 0
    local blocked = Kite.lineThreat(shell, data, threat, now)
    if not blocked and data.ProjectALifeBleedOutAtMs == nil then blocked = Kite.tookFire(shell, data, now) end
    if blocked then Kite.metrics.dressBlocked = Kite.metrics.dressBlocked + 1 end
    return blocked
end

function Kite.wireFlag(data, now)
    if not Kite.facing(data, now) then return nil end
    if (tonumber(now) or 0) < (tonumber(data.ProjectALifeKiteBackUntilMs) or 0) then return "back" end
    return true
end

function Kite.applyRemote(data, flag, now)
    if type(data) ~= "table" then return end
    now = tonumber(now) or 0
    if flag == true or flag == "back" then
        data.ProjectALifeKiteFaceUntilMs = now + Kite.settings.remoteHoldMs
        data.ProjectALifeKiteRemote = true
        if flag == "back" then
            data.ProjectALifeKiteBackUntilMs = now + Kite.settings.remoteHoldMs
        else
            data.ProjectALifeKiteBackUntilMs = nil
        end
    else
        data.ProjectALifeKiteFaceUntilMs, data.ProjectALifeKiteBackUntilMs, data.ProjectALifeKiteRemote = nil, nil, nil
    end
end

function Kite.qaLine()
    local m = Kite.metrics
    return "combatkite: stamps=" .. m.stamps .. " walked=" .. m.walked .. " held=" .. m.held
        .. " gaitVetoes=" .. m.gaitVetoes .. " strafes=" .. m.strafes .. " standUps=" .. m.standUps
        .. " dwellHeld=" .. m.dwellHeld .. " dressBlocked=" .. m.dressBlocked
end

return Kite
