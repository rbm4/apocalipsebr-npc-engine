require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Combat/ALifeCombatStrike"
require "ProjectALife/Senses/ALifePerception"
require "ProjectALife/Senses/ALifeInvestigation"
require "ProjectALife/Movement/ALifeObstacleTraversal"

ProjectALife = ProjectALife or {}

local C4 = ProjectALife.Combat4 or {}
ProjectALife.Combat4 = C4

C4.metrics = C4.metrics or { traversalRefused = 0, peripheralNoticed = 0, peripheralHeard = 0 }
C4.notice = { tiles = 10, sideMs = 500, behindMs = 1200, sneakScale = 2, forgetMs = 3000, behindCos = -0.707,
    bookLimit = 16, uidLimit = 256 }
C4.books, C4.bookCount = C4.books or {}, C4.bookCount or 0

function C4.on(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function C4.nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function C4.stateName(shell)
    if type(shell.getActionStateName) ~= "function" then return "" end
    return tostring(shell:getActionStateName() or "")
end

function C4.traversing(shell)
    if shell == nil then return false end
    local name = C4.stateName(shell)
    local head = string.sub(name, 1, 5)
    if head == "climb" or head == "vault" then return true end
    local trav = ProjectALife.ObstacleTraversal
    return trav ~= nil and type(trav.inClip) == "function" and trav.inClip(shell) == true
end

function C4.refuseAttack(shell)
    if not C4.on("combat4_traverse_lock") or not C4.traversing(shell) then return false end
    C4.metrics.traversalRefused = C4.metrics.traversalRefused + 1
    return true
end

function C4.wrapAttack()
    local Combat = ProjectALife.Combat
    if Combat == nil or type(Combat.resolveAttack) ~= "function" or Combat.c4AttackWrapped == true then return false end
    local base = Combat.resolveAttack
    C4.baseAttack = base
    Combat.resolveAttack = function(actor, shell, target, shove, reaction, shoveFloor)
        if C4.refuseAttack(shell) then
            if type(Combat.attackRefused) == "function" then return Combat.attackRefused("traversal") end
            return false
        end
        return base(actor, shell, target, shove, reaction, shoveFloor)
    end
    Combat.c4AttackWrapped = true
    return true
end

function C4.behind(shell, candidate)
    if type(shell.getForwardDirection) ~= "function" then return true end
    local forward = shell:getForwardDirection()
    if forward == nil then return true end
    local fx, fy = forward:getX(), forward:getY()
    local dx, dy = candidate:getX() - shell:getX(), candidate:getY() - shell:getY()
    local scale = math.sqrt((fx * fx + fy * fy) * (dx * dx + dy * dy))
    if scale <= 0.0001 then return false end
    return (fx * dx + fy * dy) / scale < C4.notice.behindCos
end

function C4.book(uid, now)
    local book = C4.books[uid]
    if book == nil then
        if C4.bookCount >= C4.notice.uidLimit then C4.books, C4.bookCount = {}, 0 end
        book = { rows = {}, count = 0 }
        C4.books[uid] = book
        C4.bookCount = C4.bookCount + 1
    end
    if book.count >= C4.notice.bookLimit then
        local keep, kept = {}, 0
        for body, row in pairs(book.rows) do
            if now - row.lastMs <= C4.notice.forgetMs then keep[body] = row kept = kept + 1 end
        end
        book.rows, book.count = keep, kept
    end
    return book
end

function C4.sneaking(candidate)
    local quiet = ProjectALife.SneakProfile
    if quiet == nil or type(quiet.sneaking) ~= "function" then return false end
    return quiet.sneaking(candidate) == true
end

function C4.peripheral(actor, shell, candidate, flat)
    local rules = C4.notice
    flat = tonumber(flat)
    if type(actor) ~= "table" or actor.uid == nil or shell == nil or candidate == nil or flat == nil then return false end
    if flat > rules.tiles * rules.tiles then return false end
    if type(candidate.getZ) == "function" and type(shell.getZ) == "function"
            and math.abs(candidate:getZ() - shell:getZ()) > 0.5 then return false end
    local P = ProjectALife.Perception
    if type(P.inView) == "function" and type(P.fieldOfViewFor) == "function"
            and P.inView(shell, candidate, P.fieldOfViewFor(shell)) then return false end
    local now = C4.nowMs()
    local hearing = ProjectALife.Investigation
    if hearing ~= nil and type(hearing.peripheral) == "function"
            and hearing.peripheral(actor, shell, candidate, math.sqrt(flat), now) == true then
        C4.metrics.peripheralHeard = C4.metrics.peripheralHeard + 1
        return true
    end
    local book = C4.book(actor.uid, now)
    local row = book.rows[candidate]
    if row == nil or now - row.lastMs > rules.forgetMs then
        if row == nil then book.count = book.count + 1 end
        row = { firstMs = now, lastMs = now }
        book.rows[candidate] = row
    end
    row.lastMs = now
    local need = C4.behind(shell, candidate) and rules.behindMs or rules.sideMs
    if C4.sneaking(candidate) then need = need * rules.sneakScale end
    if now - row.firstMs < need then return false end
    C4.metrics.peripheralNoticed = C4.metrics.peripheralNoticed + 1
    return true
end

function C4.wrapAwareness()
    local P = ProjectALife.Perception
    if P == nil or type(P.actorAwarenessOk) ~= "function" or P.c4AwarenessWrapped == true then return false end
    local base = P.actorAwarenessOk
    C4.baseAwareness = base
    P.actorAwarenessOk = function(actor, shell, candidate, flat)
        if base(actor, shell, candidate, flat) then return true end
        if not C4.on("combat4_near_notice") then return false end
        return C4.peripheral(actor, shell, candidate, flat)
    end
    P.c4AwarenessWrapped = true
    return true
end

function C4.line()
    local m = C4.metrics
    return "[ALIFE-QA] Combat4: traversalRefused=" .. tostring(m.traversalRefused)
        .. " peripheralNoticed=" .. tostring(m.peripheralNoticed) .. " peripheralHeard=" .. tostring(m.peripheralHeard)
end

C4.wrapAttack()
C4.wrapAwareness()

return C4
