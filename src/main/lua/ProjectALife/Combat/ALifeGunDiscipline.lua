require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Records/ALifePresetValues"
require "ProjectALife/Behaviours/ALifeModuleRegistry"

ProjectALife = ProjectALife or {}

local Gate = ProjectALife.FeatureGate

local D = {
    id = "gun_discipline",
    moduleId = "weaponSwitchMelee",
    contactTiles = 2, closeTiles = 8, hordeTiles = 12, noiseTiles = 25, allyTiles = 8,
    earlyDays = 14, earlyPercent = 70,
    lowHealth = 0.4, allyHealth = 60, stickyMs = 3000, memoMs = 500, rollMs = 30000,
    avoidMs = 45000, episodeGapMs = 8000, resumeAfterMs = 1000,
    cache = {}, avoids = {}, cacheCount = 0, cacheCap = 256, weak = { __mode = "v" },
    metrics = { held = 0, fired = 0, avoided = 0, avoidResumed = 0, swapped = 0, rolls = 0, rollsPassed = 0, reasons = {} },
}
ProjectALife.GunDiscipline = D

function D.early()
    return Gate.worldHours() < D.earlyDays * 24
end

function D.percent()
    local value = Gate.number("Combat_GunsVsZombiesPercent", 70, 0, 100)
    local source = type(SandboxVars) == "table" and SandboxVars.ALife or nil
    value = math.max(0, math.min(100, ProjectALife.PresetValues.outsideValue(source, "Combat_GunsVsZombiesPercent", value)))
    if value == 50 and D.early() then return D.earlyPercent end
    return value
end

D.noiseDefault = 24
D.noiseLegacy = 8

function D.noiseLimit()
    local value = Gate.number("Combat_GunNoiseZombies", D.noiseDefault, 0, 40)
    if value == D.noiseLegacy then return D.noiseDefault end
    return value
end

function D.hordeSize()
    return Gate.number("Combat_GunHordeSize", 5, 2, 30)
end

function D.active()
    return D.percent() < 100
end

function D.switchOn(actor)
    local registry = ProjectALife.ModuleRegistry
    if registry == nil or type(registry.allows) ~= "function" or type(actor) ~= "table"
            or type(registry.modules) ~= "table" or registry.modules[D.moduleId] == nil then return true end
    return registry.allows(actor, D.moduleId) == true
end

function D.nowMs()
    return Gate.nowMs()
end

function D.keyOf(actor, shell)
    if type(actor) == "table" and type(actor.uid) == "string" then return actor.uid end
    return tostring(shell)
end

function D.rows(now)
    local caution = ProjectALife.Caution
    if caution == nil or type(caution.bodies) ~= "function" then return {} end
    local ok, rows = pcall(caution.bodies, now)
    if not ok or type(rows) ~= "table" then return {} end
    return rows
end

function D.tally(shell, now)
    local result = { contact = 0, close = 0, horde = 0, noise = 0 }
    local sx, sy, sz
    if shell ~= nil and type(shell.getX) == "function" and type(shell.getY) == "function"
            and type(shell.getZ) == "function" then
        sx, sy, sz = shell:getX(), shell:getY(), shell:getZ()
    end
    if sx == nil then return result end
    local rows = D.rows(now)
    local contact2, close2 = D.contactTiles ^ 2, D.closeTiles ^ 2
    local horde2, noise2 = D.hordeTiles ^ 2, D.noiseTiles ^ 2
    for index = 1, #rows do
        local row = rows[index]
        if math.abs((row.z or sz) - sz) < 1.5 then
            local d2 = (row.x - sx) ^ 2 + (row.y - sy) ^ 2
            if d2 <= noise2 then result.noise = result.noise + 1 end
            if d2 <= horde2 then result.horde = result.horde + 1 end
            if d2 <= close2 then result.close = result.close + 1 end
            if d2 <= contact2 then result.contact = result.contact + 1 end
        end
    end
    return result
end

function D.meleeOf(shell)
    local weapons = ProjectALife.Weapons
    if weapons == nil or type(weapons.bestMelee) ~= "function" then return nil end
    return weapons.bestMelee(shell)
end

function D.healthOf(actor, shell)
    local survival = ProjectALife.Survival
    if survival == nil or type(survival.healthRatio) ~= "function" then return 1 end
    local ok, ratio = pcall(survival.healthRatio, actor, shell)
    if not ok then return 1 end
    return tonumber(ratio) or 1
end

function D.stateDuty(actor)
    local catalog, rules = ProjectALife.Catalog, ProjectALife.FactionSpawnRules
    if type(actor) ~= "table" or catalog == nil or rules == nil or type(catalog.faction) ~= "function"
            or type(rules.blocOf) ~= "function" then return false end
    local ok, bloc = pcall(function() return rules.blocOf(catalog.faction(actor.factionId)) end)
    return ok and (bloc == "military" or bloc == "law")
end

function D.playerHurt(player)
    if player == nil or type(player.getBodyDamage) ~= "function" then return false end
    local ok, hurt = pcall(function()
        if type(player.isDead) == "function" and player:isDead() == true then return false end
        local body = player:getBodyDamage()
        if body == nil or type(body.getHealth) ~= "function" then return false end
        return (tonumber(body:getHealth()) or 100) < D.allyHealth
    end)
    return ok and hurt == true
end

function D.allyDown(actor, shell)
    local locator = ProjectALife.PlayerLocator
    if locator == nil or type(locator.list) ~= "function" or shell == nil or type(shell.getX) ~= "function" then
        return false
    end
    local relations = ProjectALife.Relations
    local sx, sy = shell:getX(), shell:getY()
    local reach = D.allyTiles ^ 2
    for _, player in ipairs(locator.list()) do
        if type(player.getX) == "function" and type(player.getY) == "function"
                and (player:getX() - sx) ^ 2 + (player:getY() - sy) ^ 2 <= reach and D.playerHurt(player) then
            local stance = "neutral"
            if relations ~= nil and type(relations.playerStance) == "function" then
                local ok, value = pcall(relations.playerStance, actor, player)
                if ok and value ~= nil then stance = value end
            end
            if stance ~= "hostile" then return true end
        end
    end
    return false
end

function D.entryFor(uid, target)
    if D.cache[uid] == nil then
        D.cacheCount = D.cacheCount + 1
        if D.cacheCount > D.cacheCap then D.cache, D.cacheCount = {}, 1 end
    end
    local entry = setmetatable({ target = target }, D.weak)
    D.cache[uid] = entry
    return entry
end

function D.roll(uid, target, now)
    local entry = D.cache[uid]
    if entry ~= nil and entry.target == target and entry.rollValue ~= nil and now < (entry.rollUntil or 0) then
        return entry.rollValue
    end
    local percent = D.percent()
    local passed = false
    if type(ZombRand) == "function" and percent > 0 then passed = ZombRand(100) < percent end
    D.metrics.rolls = D.metrics.rolls + 1
    if passed then D.metrics.rollsPassed = D.metrics.rollsPassed + 1 end
    if entry == nil or entry.target ~= target then entry = D.entryFor(uid, target) end
    entry.rollValue, entry.rollUntil = passed, now + D.rollMs
    return passed
end

function D.judge(actor, shell, target, facts, now)
    facts = type(facts) == "table" and facts or {}
    if D.stateDuty(actor) and (facts.mission == "combat"
            or (facts.mission == "guard" and facts.inTerritory == true)) then return true, "post_duty" end
    local tally = D.tally(shell, now)
    local armed = D.meleeOf(shell) ~= nil
    if tally.contact >= 2 then return true, "cornered" end
    if facts.immediateDanger == true and not armed then return true, "no_melee" end
    if tally.close > 0 and D.healthOf(actor, shell) <= D.lowHealth then return true, "low_health" end
    if tally.close > 0 and D.allyDown(actor, shell) then return true, "ally_down" end
    if D.percent() <= 0 then return false, "never" end
    if facts.horde == true then return true, "horde_defence" end
    local limit = D.noiseLimit()
    if limit > 0 and tally.noise > limit then return false, "noise" end
    if facts.routeBlocked == true and tally.horde >= D.hordeSize() then return true, "horde_block" end
    if facts.mission == "rescue" then return true, "rescue_order" end
    if D.stateDuty(actor) and (facts.mission == "combat"
            or (facts.mission == "guard" and facts.inTerritory == true)) then
        return true, "post_duty"
    end
    if D.roll(D.keyOf(actor, shell), target, now) then return true, "roll" end
    return false, "discipline"
end

function D.decide(actor, shell, target, facts, now)
    local doctrine = ProjectALife.JuggernautDoctrine
    if doctrine ~= nil and doctrine.gunFirst(shell) then return true, "juggernaut" end
    local companions = ProjectALife.Companions
    if companions ~= nil and type(companions.gunVerdict) == "function" and companions.owns(actor) then
        local allow, reason = companions.gunVerdict(actor, shell, target)
        if allow ~= nil then return allow, reason end
    end
    local catalog = ProjectALife.Catalog
    local faction = type(actor) == "table" and catalog ~= nil and catalog.faction(actor.factionId) or nil
    if faction ~= nil and type(faction.general) == "table" and faction.general.noGunDiscipline == true then
        return true, "duty_data"
    end
    local clear = ProjectALife.ClearMod
    if clear ~= nil and type(clear.gunVerdict) == "function" then
        local verdict, why = clear.gunVerdict(actor, shell, target, facts, now)
        if verdict ~= nil then return verdict, why end
    end
    if not D.active() then return true, "off" end
    if not D.switchOn(actor) then return true, "module_off" end
    local caution = ProjectALife.Caution
    if caution ~= nil and type(caution.zombieMode) == "function" and caution.zombieMode(actor) == "fight" then
        return true, "fight_mode"
    end
    now = tonumber(now) or D.nowMs()
    local uid = D.keyOf(actor, shell)
    local entry = D.cache[uid]
    if entry ~= nil and entry.target == target then
        if entry.allowUntil ~= nil and now < entry.allowUntil then return true, entry.allowReason end
        if entry.memoUntil ~= nil and now < entry.memoUntil then return entry.memoAllow, entry.memoReason end
    end
    local allow, reason = D.judge(actor, shell, target, facts, now)
    entry = D.cache[uid]
    if entry == nil or entry.target ~= target then entry = D.entryFor(uid, target) end
    entry.memoAllow, entry.memoReason, entry.memoUntil = allow, reason, now + D.memoMs
    if allow and reason ~= "roll" and reason ~= "off" then
        entry.allowUntil, entry.allowReason = now + D.stickyMs, reason
    else
        entry.allowUntil, entry.allowReason = nil, nil
    end
    return allow, reason
end

function D.zombieFacts(actor, shell, target, now)
    local combat = ProjectALife.Combat
    if combat == nil or type(combat.currentEngagementFacts) ~= "function" or type(actor) ~= "table" then return nil end
    local ok, facts = pcall(combat.currentEngagementFacts, actor, shell, target, now)
    if ok then return facts end
    return nil
end

function D.isZombie(target)
    local combat = ProjectALife.Combat
    return target ~= nil and combat ~= nil and type(combat.kindOf) == "function" and combat.kindOf(target) == "zombie"
end

function D.holds(actor, shell, target, facts, now)
    if not D.active() or not D.isZombie(target) then return false end
    now = tonumber(now) or D.nowMs()
    local allow = D.decide(actor, shell, target, facts or D.zombieFacts(actor, shell, target, now), now)
    return allow ~= true
end

function D.count(reason)
    local reasons = D.metrics.reasons
    reasons[reason] = (reasons[reason] or 0) + 1
end

function D.refuses(actor, shell, target)
    if not D.active() or not D.isZombie(target) then return false end
    local now = D.nowMs()
    local facts = D.zombieFacts(actor, shell, target, now)
    local allow, reason = D.decide(actor, shell, target, facts, now)
    if allow then
        D.metrics.fired = D.metrics.fired + 1
        D.count(reason)
        return false
    end
    if D.meleeOf(shell) == nil then
        D.metrics.fired = D.metrics.fired + 1
        D.count("no_melee_engaged")
        return false
    end
    D.metrics.held = D.metrics.held + 1
    D.count("held_" .. tostring(reason))
    return true
end

function D.disarm(actor, shell, target, aim, now)
    if not D.holds(actor, shell, target, nil, now) then return false end
    local melee = D.meleeOf(shell)
    local weapons, animations = ProjectALife.Weapons, ProjectALife.Animations
    if melee == nil or weapons == nil or type(weapons.select) ~= "function" then return false end
    local slot = type(weapons.slot) == "function" and weapons.slot(melee) or nil
    if not weapons.select(shell, melee, slot or "melee") then return false end
    if type(aim) == "table" then
        aim.racked = true
        aim.readyAtMs = nil
        aim.weaponSwitchAtMs = now + 10000
    end
    if animations ~= nil then
        if type(animations.clear) == "function" then pcall(animations.clear, shell) end
        if type(animations.setCombatHold) == "function" then pcall(animations.setCombatHold, shell, false) end
    end
    D.metrics.swapped = D.metrics.swapped + 1
    return true
end

function D.beginCombat(actor, shell, target)
    if not D.active() or not D.isZombie(target) then return false end
    local animations = ProjectALife.Animations
    if animations == nil or type(animations.weaponIsHeld) ~= "function" or animations.weaponIsHeld(shell) then
        return false
    end
    local now = D.nowMs()
    if not D.holds(actor, shell, target, nil, now) then return false end
    local melee = D.meleeOf(shell)
    local weapons = ProjectALife.Weapons
    if melee == nil or weapons == nil or type(weapons.current) ~= "function" or weapons.current(shell) == melee then
        return false
    end
    local slot = type(weapons.slot) == "function" and weapons.slot(melee) or nil
    if not weapons.select(shell, melee, slot or "melee") then return false end
    D.metrics.swapped = D.metrics.swapped + 1
    return true
end

function D.engagement(actor, shell, threat, facts, choice, reason, now)
    if choice ~= "commit" or not D.active() or not D.isZombie(threat) then return choice, reason end
    now = tonumber(now) or D.nowMs()
    local allow = D.decide(actor, shell, threat, facts, now)
    if allow or D.meleeOf(shell) ~= nil then return choice, reason end
    D.noteAvoid(actor, now)
    D.metrics.avoided = D.metrics.avoided + 1
    return "bypass", "gun_discipline"
end

function D.noteAvoid(actor, now)
    if type(actor) ~= "table" or type(actor.uid) ~= "string" then return false end
    now = tonumber(now) or D.nowMs()
    local mark = D.avoids[actor.uid]
    if mark ~= nil and now >= mark.lastMs and now - mark.lastMs <= D.episodeGapMs then
        mark.lastMs = now
        return false
    end
    D.avoids[actor.uid] = { atMs = now, lastMs = now, counted = false }
    return true
end

function D.noteMoving(actor, now)
    if type(actor) ~= "table" or type(actor.uid) ~= "string" then return false end
    local mark = D.avoids[actor.uid]
    if mark == nil or mark.counted == true then return false end
    now = tonumber(now) or D.nowMs()
    if now - mark.lastMs > D.avoidMs then
        D.avoids[actor.uid] = nil
        return false
    end
    if now - mark.atMs < D.resumeAfterMs then return false end
    mark.counted = true
    D.metrics.avoidResumed = D.metrics.avoidResumed + 1
    return true
end

D.contactRow = "gunhold_contact_react"
D.contactReach = 1.5
D.contactHoldMs = 400
D.contactScanMs = 250
D.contactGapMs = 1000
D.contactStepTiles = 2.0
D.contactLegMs = 1000
D.contactSettleGain = 1.4
D.contactPhases = { aim = true, approach = true, recovery = true }
D.contactMetrics = { held = 0, shove = 0, swap = 0, step = 0, none = 0 }

function D.contactOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(D.contactRow) == true
end

-- distance to a live zombie body on the same floor within contactReach, else nil
function D.contactGap(combat, shell, body)
    if body == nil or (type(body.isDead) == "function" and body:isDead() == true) then return nil end
    local sx, sy, sz = combat.xyzOf(shell)
    local bx, by, bz = combat.xyzOf(body)
    if sx == nil or bx == nil or math.abs((tonumber(bz) or 0) - (tonumber(sz) or 0)) >= 0.5 then return nil end
    local gap = math.sqrt((sx - bx) ^ 2 + (sy - by) ^ 2)
    if gap > D.contactReach then return nil end
    return gap
end

-- the zombie in contact: the target when it is one, else the nearest scanned body (scan throttled)
function D.contactBody(combat, actor, shell, target, aim, now)
    if combat.kindOf(target) == "zombie" then
        local gap = D.contactGap(combat, shell, target)
        if gap ~= nil then return target, gap end
    end
    local kept = aim.contactBody
    if kept ~= nil then
        local gap = D.contactGap(combat, shell, kept)
        if gap ~= nil then return kept, gap end
        aim.contactBody = nil
    end
    if now < (tonumber(aim.contactScanAtMs) or 0) or type(combat.footZombies) ~= "function" then return nil end
    if not D.holds(actor, shell, target, nil, now) then
        aim.contactScanAtMs = now + D.contactScanMs
        return nil
    end
    aim.contactScanAtMs = now + D.contactScanMs
    local list = combat.footZombies(shell, D.contactReach)
    local best, bestGap
    for index = 1, #list do
        local row = list[index]
        if bestGap == nil or row.distance < bestGap then best, bestGap = row.body, row.distance end
    end
    aim.contactBody = best
    return best, bestGap
end

function D.contactShove(combat, actor, shell, weapon, aim, body, gap, now)
    local settings = combat.settings or {}
    if gap >= (tonumber(settings.shoveDistance) or 1.15) or combat.targetIsDown(body) then return nil end
    if not D.switchOn(actor) or not combat.canShove(body) or not combat.shoveReady(shell, now) then return nil end
    combat.faceTarget(shell, body)
    local animations = ProjectALife.Animations
    if animations ~= nil and type(animations.apply) == "function" then
        pcall(animations.apply, shell, combat.shovePreset(shell, weapon))
    end
    combat.zfightSwing(actor, shell, body, true, combat.resolveAttack(actor, shell, body, true))
    local untilMs = now + math.floor(800 * combat.tiredTempo(shell))
    local near = ProjectALife.CombatNear
    if near ~= nil and type(near.noteShove) == "function" then untilMs = near.noteShove(aim, now, untilMs) end
    D.contactMetrics.shove = D.contactMetrics.shove + 1
    return { kind = "shove", phase = "recovery", untilMs = untilMs, pace = "walk" }
end

function D.contactSwap(combat, actor, shell, target, weapon, aim, now)
    if combat.kindOf(target) ~= "zombie" or not D.switchOn(actor) then return nil end
    if not D.holds(actor, shell, target, nil, now) then return nil end
    local melee = D.meleeOf(shell)
    local weapons = ProjectALife.Weapons
    if melee == nil or melee == weapon or weapons == nil or type(weapons.select) ~= "function" then return nil end
    local slot = type(weapons.slot) == "function" and weapons.slot(melee) or nil
    if not weapons.select(shell, melee, slot or "melee") then return nil end
    aim.racked, aim.readyAtMs, aim.weaponSwitchAtMs = true, nil, now + 10000
    if type(combat.noteSwap) == "function" then combat.noteSwap(shell, now) end
    local animations, switcher = ProjectALife.Animations, ProjectALife.AnimSwitch
    if animations ~= nil then
        if type(animations.clear) == "function" then pcall(animations.clear, shell) end
        if type(animations.setCombatHold) == "function" then pcall(animations.setCombatHold, shell, false) end
    end
    if switcher ~= nil and type(switcher.stow) == "function" then pcall(switcher.stow, shell, weapon, melee) end
    D.metrics.swapped = D.metrics.swapped + 1
    D.contactMetrics.swap = D.contactMetrics.swap + 1
    local switchMs = tonumber((combat.settings or {}).weaponSwitchMs) or 650
    return { kind = "swap", phase = "switch", untilMs = now + switchMs, pace = "walk" }
end

function D.contactStep(combat, actor, shell, target, aim, body, gap, now)
    local doctrine = ProjectALife.JuggernautDoctrine
    if doctrine ~= nil and type(doctrine.holdsGround) == "function" and doctrine.holdsGround(shell) then return nil end
    if combat.stackHeld(shell, now) or combat.pushActive(actor) or combat.holdsPost(combat.dataOf(shell)) then return nil end
    local step = D.contactStepTiles
    if combat.limping(shell) == true then step = step * 0.5 end
    local point = combat.backStepPoint(shell, body, step) or combat.kitePoint(shell, body, step)
    if point ~= nil then point = combat.leashOffer(actor, point) end
    if point == nil then return nil end
    aim.kitePoint = point
    aim.kiteSettleDistance = 999
    if body == target then aim.kiteSettleDistance = gap + D.contactSettleGain end
    combat.setAimWalk(shell, false, "break_contact")
    local endurance = ProjectALife.Endurance
    local pace = "walk"
    if endurance ~= nil and type(endurance.canSprint) == "function" and endurance.canSprint(actor, shell, now) == true then
        pace = "run"
    end
    combat.pathToward(shell, point, pace, true)
    D.contactMetrics.step = D.contactMetrics.step + 1
    return { kind = "step", phase = "kite", untilMs = now + D.contactLegMs, pace = pace }
end

-- a gun carrier whose shot at a zombie target is held by discipline (melee carried), with a zombie within
-- contactReach and no shot or shove for contactHoldMs: shove, else swap to melee, else step back; nil = no change
function D.contactReact(actor, shell, target, weapon, aim, action, phase, distance, now)
    if type(aim) ~= "table" or not D.contactOn() then return nil end
    local combat = ProjectALife.Combat
    if combat == nil or weapon == nil or D.contactPhases[phase] ~= true or not combat.isRanged(weapon)
            or not D.active() or combat.kindOf(target) ~= "zombie" then
        aim.contactSinceMs = nil
        return nil
    end
    now = tonumber(now) or D.nowMs()
    if now < (tonumber(aim.contactNextMs) or 0) then return nil end
    local body, gap = D.contactBody(combat, actor, shell, target, aim, now)
    if body == nil or not D.holds(actor, shell, target, nil, now) or D.meleeOf(shell) == nil then
        aim.contactSinceMs = nil
        return nil
    end
    local since = tonumber(aim.contactSinceMs)
    local data = combat.dataOf(shell)
    local shotAt = data ~= nil and tonumber(data.ProjectALifeLastShotAtMs) or nil
    if since == nil or now < since or (shotAt ~= nil and shotAt >= since)
            or (type(action) == "table" and action.rangedShove == true) then
        aim.contactSinceMs = now
        return nil
    end
    local held = now - since
    if held < D.contactHoldMs then return nil end
    if aim.contactCounted ~= since then
        aim.contactCounted = since
        D.contactMetrics.held = D.contactMetrics.held + 1
    end
    local plan = D.contactShove(combat, actor, shell, weapon, aim, body, gap, now)
        or D.contactSwap(combat, actor, shell, target, weapon, aim, now)
        or D.contactStep(combat, actor, shell, target, aim, body, gap, now)
    if plan == nil then D.contactMetrics.none = D.contactMetrics.none + 1 end
    aim.contactSinceMs, aim.contactNextMs = nil, now + D.contactGapMs
    return plan
end

function D.contactText()
    local m = D.contactMetrics
    local state = "off"
    if D.contactOn() then state = "on" end
    return " contactReact=" .. state .. " contactHeld=" .. tostring(m.held) .. " contactShove=" .. tostring(m.shove)
        .. " contactSwap=" .. tostring(m.swap) .. " contactStep=" .. tostring(m.step) .. " contactNone=" .. tostring(m.none)
end

function D.forget(uid)
    D.cache[uid] = nil
    D.avoids[uid] = nil
end

function D.reset()
    D.cache, D.avoids, D.cacheCount = {}, {}, 0
    D.contactMetrics = { held = 0, shove = 0, swap = 0, step = 0, none = 0 }
    D.metrics = { held = 0, fired = 0, avoided = 0, avoidResumed = 0, swapped = 0, rolls = 0, rollsPassed = 0, reasons = {} }
end

function D.qaLine()
    local m = D.metrics
    local parts = {}
    for reason, count in pairs(m.reasons) do parts[#parts + 1] = reason .. "=" .. tostring(count) end
    table.sort(parts)
    return "[ALIFE-QA] gunDiscipline percent=" .. tostring(D.percent()) .. " gunsVsZombiesHeld=" .. tostring(m.held)
        .. " gunsVsZombiesFired=" .. tostring(m.fired) .. " avoided=" .. tostring(m.avoided)
        .. " avoidResumed=" .. tostring(m.avoidResumed) .. " swapped=" .. tostring(m.swapped)
        .. " rolls=" .. tostring(m.rollsPassed) .. "/" .. tostring(m.rolls)
        .. " why=" .. (#parts > 0 and table.concat(parts, ",") or "none") .. D.contactText()
end

ProjectALife.ModuleRegistry.register({
    id = "weaponSwitchMelee",
    kind = "craft",
    label = "Switch to melee against zombies",
    summary = "On: a gun user may keep the gun stowed and use a melee weapon, shove or walk past zombies (the Combat Expert gun discipline). Off: the NPC uses the weapon it holds.",
    defaultEnabled = true,
    evaluate = function() return nil end,
})

return D
