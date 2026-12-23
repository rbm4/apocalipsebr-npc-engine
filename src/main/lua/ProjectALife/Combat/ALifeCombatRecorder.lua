require "ProjectALife/Core/ALifeExperiments"
require "ProjectALife/Core/ALifeHandlers"
require "ProjectALife/Core/ALifeDiagGate"
require "ProjectALife/Core/ALifeFileIO"

ProjectALife = ProjectALife or {}

local Rec = {
    fileName = "ALife_CombatTrace.txt", backupName = "ALife_CombatTrace_0.txt",
    maxBytes = 786432, ringCap = 4000, sampleMs = 500, gapMs = 6000, pruneMs = 20000, flushMs = 2000, flushSoonMs = 500,
    consoleMs = 5000, chunkLines = 500, retryMs = 30000, movingTilesPerSec = 0.35, blockedRange = 25, delayCap = 200,
    phaseNames = { "approach", "aim", "cover", "kite", "reload", "recovery", "draw", "reposition", "switch", "idle", "other" },
    phaseIndex = {}, blockedReasons = { blocked = true, boundary = true, not_visible = true, vehicle = true, ally = true },
    parts = {}, outParts = {}, expired = {},
}
ProjectALife.CombatRecorder = Rec

for index, name in ipairs(Rec.phaseNames) do Rec.phaseIndex[name] = index end

function Rec.reset()
    Rec.records, Rec.active = {}, 0
    Rec.ring, Rec.seq, Rec.flushed, Rec.dropped = {}, 0, 0, 0
    Rec.startAt, Rec.skew = nil, 0
    Rec.started, Rec.bytes, Rec.lastFlush, Rec.failStreak, Rec.retryAt = false, 0, -1000000000, 0, 0
    Rec.lastConsole = -1000000000
    Rec.delays, Rec.delayN = {}, 0
    Rec.primed = false
    Rec.metrics = { rows = 0, fights = 0, errors = 0, failures = 0, lost = 0, written = 0, rotations = 0, shots = 0, shotsVis = 0,
        visMs = 0, stillVisMs = 0, movingVisMs = 0, blockedEp = 0, blockedSumMs = 0, blockedMaxMs = 0, notes = 0 }
end

function Rec.clock()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Rec.buildText()
    local catalog = ProjectALife.Catalog
    local stamp = type(catalog) == "table" and catalog.BUILD_STAMP or nil
    if type(stamp) == "string" and stamp ~= "" then return stamp end
    return "-"
end

function Rec.writeFile(name, text, append, tail)
    if not ProjectALife.FileIO.canWrite() then return false, "no getFileWriter" end
    local opened, writer = pcall(ProjectALife.FileIO.writer, name, true, append == true)
    if not opened or writer == nil then return false, "no file writer" end
    local ok, err = pcall(writer.write, writer, text)
    if ok and tail ~= nil and tail ~= "" then ok, err = pcall(writer.write, writer, tail) end
    pcall(writer.close, writer)
    if not ok then return false, tostring(err) end
    return true
end

function Rec.readAll(name)
    if not ProjectALife.FileIO.canRead() then return nil end
    local ok, reader = pcall(ProjectALife.FileIO.reader, name, false)
    if not ok or reader == nil then return nil end
    local lines = {}
    while true do
        local good, line = pcall(reader.readLine, reader)
        if not good or line == nil then break end
        lines[#lines + 1] = line
    end
    pcall(reader.close, reader)
    return lines
end

function Rec.backupLive()
    local lines = Rec.readAll(Rec.fileName)
    if lines ~= nil and #lines > 0 then
        local called, wrote = pcall(Rec.writeFile, Rec.backupName, table.concat(lines, "\n") .. "\n", false)
        return called and wrote == true
    end
    return false
end

Rec.prevName, Rec.prevMinBytes = "ALife_CombatTrace_prev.txt", 1500

function Rec.keepPrevious()
    local lines = Rec.readAll(Rec.fileName)
    if lines == nil or #lines == 0 then return false end
    local text = table.concat(lines, "\n") .. "\n"
    if #text < Rec.prevMinBytes then return false end
    local called, wrote = pcall(Rec.writeFile, Rec.prevName, text, false)
    return called and wrote == true
end

function Rec.lightOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perfqw_rec_light") == true
end

function Rec.dark()
    local gate = ProjectALife.DiagGate
    return gate ~= nil and type(gate.dark) == "function" and gate.dark() == true
end

function Rec.drop()
    Rec.records, Rec.active = {}, 0
    Rec.ring, Rec.seq = {}, Rec.flushed
    Rec.liveParts, Rec.liveKnown = nil, false
end

function Rec.primeStart()
    if Rec.started or Rec.primed == true or not Rec.lightOn() or Rec.dark() then return end
    Rec.primed = true
    if ProjectALife.Experiments.enabled("blackbox2_traceslots") then Rec.keepPrevious() else Rec.backupLive() end
end

function Rec.push(line)
    local seq = Rec.seq + 1
    Rec.seq = seq
    Rec.ring[seq % Rec.ringCap + 1] = line
    if seq - Rec.flushed > Rec.ringCap then
        Rec.flushed = seq - Rec.ringCap
        Rec.dropped = Rec.dropped + 1
    end
end

function Rec.commit(text, now, tail)
    tail = tail or ""
    local more = #tail
    local called, wrote
    if not Rec.started then
        if Rec.primed ~= true then
            if ProjectALife.Experiments.enabled("blackbox2_traceslots") then Rec.keepPrevious() else Rec.backupLive() end
        end
        called, wrote = pcall(Rec.writeFile, Rec.fileName, text, false, tail)
        if called and wrote == true then
            Rec.started, Rec.bytes = true, #text + more
            Rec.liveReset(text, tail)
        end
    elseif Rec.bytes + #text + more > Rec.maxBytes then
        if not Rec.backupKept() then Rec.backupLive() end
        text = "ROTATE T" .. tostring(now - (Rec.startAt or now)) .. "\n" .. text
        Rec.metrics.rotations = Rec.metrics.rotations + 1
        called, wrote = pcall(Rec.writeFile, Rec.fileName, text, false, tail)
        if called and wrote == true then
            Rec.bytes = #text + more
            Rec.liveReset(text, tail)
        else
            Rec.liveParts, Rec.liveKnown = nil, false
        end
    else
        called, wrote = pcall(Rec.writeFile, Rec.fileName, text, true, tail)
        if called and wrote == true then
            Rec.bytes = Rec.bytes + #text + more
            Rec.liveAdd(text, tail)
        else
            Rec.liveParts, Rec.liveKnown = nil, false
        end
    end
    if called and wrote == true then
        Rec.metrics.written = Rec.metrics.written + #text + more
        return true
    end
    return false
end

function Rec.liveOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf4_rec_append") == true
end

function Rec.liveReset(text, tail)
    if not Rec.liveOn() then
        Rec.liveParts, Rec.liveKnown = nil, false
        return
    end
    Rec.liveParts, Rec.liveKnown = { text }, true
    if tail ~= nil and tail ~= "" then Rec.liveParts[2] = tail end
end

function Rec.liveAdd(text, tail)
    local parts = Rec.liveParts
    if Rec.liveKnown ~= true or parts == nil or not Rec.liveOn() then
        Rec.liveParts, Rec.liveKnown = nil, false
        return
    end
    parts[#parts + 1] = text
    if tail ~= nil and tail ~= "" then parts[#parts + 1] = tail end
end

function Rec.backupKept()
    local parts = Rec.liveParts
    if Rec.liveKnown ~= true or parts == nil or parts[1] == nil or not Rec.liveOn() then return false end
    local called, wrote = pcall(Rec.writeFile, Rec.backupName, table.concat(parts), false)
    return called and wrote == true
end

function Rec.flush(clock, force)
    if Rec.seq <= Rec.flushed then return true end
    if clock < Rec.retryAt then return false end
    if not force and clock - Rec.lastFlush < Rec.flushMs then return false end
    Rec.lastFlush = clock
    local loops = 0
    local light = Rec.lightOn()
    local cap = (light and not force) and 2 or 8
    while Rec.seq > Rec.flushed and loops < cap do
        loops = loops + 1
        local from = Rec.flushed + 1
        local to = Rec.seq
        if to - from + 1 > Rec.chunkLines then to = from + Rec.chunkLines - 1 end
        local out, n = Rec.outParts, 0
        if not Rec.started then
            n = 1
            out[1] = "HEADER combat4 v1 start=" .. tostring(Rec.startAt or 0) .. " build=" .. Rec.buildText()
            local box = ProjectALife.BlackBoxCombat
            if box ~= nil then out[1] = out[1] .. box.headerTail() end
        end
        for seq = from, to do
            n = n + 1
            out[n] = Rec.ring[seq % Rec.ringCap + 1]
        end
        local tail = nil
        local text = table.concat(out, "\n", 1, n)
        if light then tail = "\n" else text = text .. "\n" end
        Rec.flushed = to
        if Rec.commit(text, clock - Rec.skew, tail) then
            Rec.failStreak = 0
        else
            Rec.metrics.failures = Rec.metrics.failures + 1
            Rec.metrics.lost = Rec.metrics.lost + (to - from + 1)
            Rec.failStreak = Rec.failStreak + 1
            if Rec.failStreak >= 3 then
                Rec.retryAt = clock + Rec.retryMs
                Rec.failStreak = 0
                return false
            end
        end
    end
    return true
end

function Rec.weaponClass(weapon)
    if weapon == nil then return "unarmed" end
    local full = ""
    if weapon.getFullType ~= nil then full = string.lower(tostring(weapon:getFullType())) end
    if full == "base.barehands" then return "unarmed" end
    if string.find(full, "shotgun", 1, true) then return "shotgun" end
    if string.find(full, "pistol", 1, true) or string.find(full, "revolver", 1, true) then return "pistol" end
    if string.find(full, "rifle", 1, true) then return "rifle" end
    local combat = ProjectALife.Combat
    if combat ~= nil and combat.isRanged ~= nil and combat.isRanged(weapon) == true then return "rifle" end
    return "melee"
end

function Rec.healthOf(shell)
    local sim = ProjectALife.ShellSimulation
    if sim == nil or sim.trueHealth == nil then return -1 end
    local health = tonumber(sim.trueHealth(shell))
    if health == nil then return -1 end
    local data = shell.getModData ~= nil and shell:getModData() or nil
    local pool = type(data) == "table" and tonumber(data.ProjectALifeMaximumHealth) or nil
    if pool ~= nil and pool > 0 then health = health / pool * 100
    elseif health <= 1 then health = health * 100 end
    if health < 0 then health = 0 elseif health > 100 then health = 100 end
    return math.floor(health + 0.5)
end

function Rec.newRecord(uid)
    local rec = { uid = uid, short = string.sub(tostring(uid), -6), lastAt = -1000000000, inFight = false, phaseMs = {} }
    for index = 1, #Rec.phaseNames do rec.phaseMs[index] = 0 end
    Rec.records[uid] = rec
    Rec.active = Rec.active + 1
    return rec
end

function Rec.startFight(rec, target, now)
    rec.inFight, rec.target, rec.fStart = true, target, now
    rec.visMs, rec.stillMs, rec.shots, rec.shotsVis = 0, 0, 0, 0
    rec.firstVisAt, rec.firstShot = nil, nil
    rec.blockedEp, rec.blockedSumMs, rec.blockedMaxMs, rec.epStart, rec.blockedMs = 0, 0, 0, nil, 0
    rec.px, rec.py, rec.ammo, rec.weapon = nil, nil, nil, false
    for index = 1, #Rec.phaseNames do rec.phaseMs[index] = 0 end
    rec.samples = 0
end

function Rec.closeEpisode(rec, endAt)
    local start = rec.epStart
    rec.epStart = nil
    if start == nil then return end
    local length = endAt - start
    if length < 0 then length = 0 end
    local m = Rec.metrics
    rec.blockedEp, rec.blockedSumMs = rec.blockedEp + 1, rec.blockedSumMs + length
    if length > rec.blockedMaxMs then rec.blockedMaxMs = length end
    m.blockedEp, m.blockedSumMs = m.blockedEp + 1, m.blockedSumMs + length
    if length > m.blockedMaxMs then m.blockedMaxMs = length end
end

function Rec.addDelay(ms)
    local n = Rec.delayN + 1
    Rec.delayN = n
    Rec.delays[(n - 1) % Rec.delayCap + 1] = ms
end

function Rec.fightRow(rec, endAt)
    local dur = endAt - rec.fStart
    local still = rec.visMs > 0 and rec.stillMs / rec.visMs or 0
    local shotsMin = rec.visMs > 0 and rec.shotsVis / (rec.visMs / 60000) or 0
    local phases = {}
    for index = 1, #Rec.phaseNames do
        if rec.phaseMs[index] > 0 then phases[#phases + 1] = Rec.phaseNames[index] .. ":" .. string.format("%.1f", rec.phaseMs[index] / 1000) end
    end
    return "T" .. tostring(endAt - (Rec.startAt or endAt)) .. " FIGHT u=" .. rec.short .. " tk=" .. tostring(rec.tkind) .. " wc=" .. tostring(rec.wclass)
        .. " dur=" .. string.format("%.1f", dur / 1000) .. " vis=" .. string.format("%.1f", rec.visMs / 1000)
        .. " still=" .. string.format("%.2f", still) .. " shots=" .. tostring(rec.shotsVis) .. " shotsMin=" .. string.format("%.1f", shotsMin)
        .. " firstShot=" .. (rec.firstShot ~= nil and string.format("%.1f", rec.firstShot / 1000) or "-")
        .. " blockedEp=" .. tostring(rec.blockedEp) .. " blockedMax=" .. string.format("%.1f", rec.blockedMaxMs / 1000)
        .. " blocked=" .. string.format("%.1f", rec.blockedMs / 1000)
        .. " phases=" .. (#phases > 0 and table.concat(phases, ",") or "-")
end

function Rec.endFight(rec)
    if not rec.inFight then return end
    rec.inFight = false
    local endAt = rec.lastAt
    Rec.closeEpisode(rec, endAt)
    Rec.metrics.fights = Rec.metrics.fights + 1
    local row = Rec.fightRow(rec, endAt)
    Rec.push(row)
    Rec.metrics.rows = Rec.metrics.rows + 1
    rec.target = nil
    if endAt - Rec.lastConsole >= Rec.consoleMs then
        Rec.lastConsole = endAt
        if not Rec.serverQuiet() then print("[ALIFE-COMBAT4] " .. row) end
    end
    local clock = Rec.clock()
    if clock - Rec.lastFlush >= Rec.flushSoonMs then Rec.flush(clock, true) end
end

function Rec.sample(rec, actor, shell, target, weapon, aim, phase, tactic, inPosition, distance, reason, now)
    local m = Rec.metrics
    local combat = ProjectALife.Combat
    if Rec.startAt == nil then Rec.startAt = now end
    local gap = now - rec.lastAt
    if rec.inFight and (gap > Rec.gapMs or gap < 0 or target ~= rec.target) then Rec.endFight(rec) end
    local dt = 0
    if rec.inFight then
        dt = gap
        if dt > 2000 then dt = 2000 end
    else
        Rec.startFight(rec, target, now)
    end
    Rec.skew = Rec.clock() - now

    if weapon ~= rec.weapon then
        rec.weapon, rec.ammo = weapon, nil
        rec.wclass = Rec.weaponClass(weapon)
    end
    local wclass = rec.wclass
    local melee = wclass == "melee" or wclass == "unarmed"
    local ammo = -1
    if not melee and combat ~= nil and combat.currentAmmo ~= nil then ammo = tonumber(combat.currentAmmo(weapon)) or -1 end
    local shots = 0
    if rec.ammo ~= nil and rec.ammo >= 0 and ammo >= 0 and ammo < rec.ammo then shots = rec.ammo - ammo end
    rec.ammo = ammo

    local kind = combat ~= nil and combat.kindOf ~= nil and combat.kindOf(target) or "zombie"
    if kind == "actor" then kind = "npc" end
    rec.tkind = kind
    local gunman = combat ~= nil and combat.targetIsGunman ~= nil and combat.targetIsGunman(target) == true and 1 or 0

    local moving = 0
    local sx, sy = 0, 0
    if shell.getX ~= nil then sx, sy = shell:getX(), shell:getY() end
    if rec.px ~= nil and dt > 0 then
        local dx, dy = sx - rec.px, sy - rec.py
        if math.sqrt(dx * dx + dy * dy) / (dt / 1000) > Rec.movingTilesPerSec then moving = 1 end
    end
    rec.px, rec.py = sx, sy

    local why = reason ~= nil and tostring(reason) or "-"
    local line = Rec.blockedReasons[why] == true and 0 or 1
    local vis = why == "not_visible" and 0 or line
    local dist = tonumber(distance) or 0

    if vis == 1 and rec.firstVisAt == nil then rec.firstVisAt = now end
    if shots > 0 then
        m.shots = m.shots + shots
        rec.shots = rec.shots + shots
        if vis == 1 then
            rec.shotsVis, m.shotsVis = rec.shotsVis + shots, m.shotsVis + shots
        end
        if rec.firstShot == nil then
            rec.firstShot = rec.firstVisAt ~= nil and now - rec.firstVisAt or 0
            Rec.addDelay(rec.firstShot)
        end
    end

    if vis == 1 then
        rec.visMs, m.visMs = rec.visMs + dt, m.visMs + dt
        if moving == 0 then
            rec.stillMs, m.stillVisMs = rec.stillMs + dt, m.stillVisMs + dt
        else
            m.movingVisMs = m.movingVisMs + dt
        end
    end

    if line == 0 and dist <= Rec.blockedRange then
        if rec.epStart == nil then rec.epStart = rec.inFight and (now - dt) or now end
        rec.blockedMs = rec.blockedMs + dt
        rec.epEnd = now
    elseif rec.epStart ~= nil then
        Rec.closeEpisode(rec, rec.epEnd or now)
    end

    local pindex = Rec.phaseIndex[phase] or #Rec.phaseNames
    rec.phaseMs[pindex] = rec.phaseMs[pindex] + dt
    rec.samples = rec.samples + 1
    rec.lastAt = now

    local parts = Rec.parts
    local n = 1
    parts[1] = "T" .. tostring(now - Rec.startAt)
    parts[2] = "u=" .. rec.short
    parts[3] = "tk=" .. kind
    parts[4] = "gun=" .. gunman
    parts[5] = "ph=" .. tostring(phase)
    parts[6] = "tac=" .. tostring(tactic)
    parts[7] = "why=" .. why
    parts[8] = "d=" .. string.format("%.1f", dist)
    parts[9] = "mv=" .. moving
    parts[10] = "ln=" .. line
    parts[11] = "vis=" .. vis
    parts[12] = "ip=" .. (inPosition == true and 1 or 0)
    parts[13] = "wc=" .. wclass
    parts[14] = "am=" .. ammo
    parts[15] = "hp=" .. Rec.healthOf(shell)
    parts[16] = "cv=" .. (phase == "cover" and 1 or 0)
    local memory = type(actor.memory) == "table" and actor.memory or nil
    local squad = memory ~= nil and (memory.squadId or memory.groupId) or nil
    parts[17] = "role=" .. (memory ~= nil and memory.conduct ~= nil and tostring(memory.conduct) or "-")
    parts[18] = "sq=" .. (squad ~= nil and string.sub(tostring(squad), -4) or "-")
    parts[19] = "grp=" .. (memory ~= nil and memory.groupId ~= nil and 1 or 0)
    n = 19
    local suppression = ProjectALife.Suppression
    if suppression ~= nil and suppression.level ~= nil then
        n = n + 1
        parts[n] = "sup=" .. string.format("%.1f", tonumber(suppression.level(shell, now)) or 0)
    end
    local loop = ProjectALife.DecisionLoop
    local state = loop ~= nil and type(loop.states) == "table" and loop.states[actor.uid] or nil
    if type(state) == "table" and state.intent ~= nil then
        n = n + 1
        parts[n] = "int=" .. tostring(state.intent)
    end
    local stance = ProjectALife.StanceDriver
    if stance ~= nil and type(stance.traceTag) == "function" and ProjectALife.Experiments.enabled("stance2_trace") then
        local tag = stance.traceTag(shell)
        if tag ~= nil then
            n = n + 1
            parts[n] = "stn=" .. tag
        end
    end
    local near = ProjectALife.CombatNear
    if near ~= nil and ProjectALife.Experiments.enabled("combat9_trace") then
        local tag = near.traceTag(actor.uid, now)
        if tag ~= nil then
            n = n + 1
            parts[n] = "c9=" .. tag
        end
        if type(state) == "table" and state.kind == "retreat" and state.reason ~= nil then
            n = n + 1
            parts[n] = "rs=" .. tostring(state.reason)
        end
    end
    if shots > 0 then
        n = n + 1
        parts[n] = "shots=" .. shots
    end
    local box = ProjectALife.BlackBoxCombat
    if box ~= nil then
        local tags = box.rowTags(shell, target, now)
        if tags ~= nil then
            n = n + 1
            parts[n] = tags
        end
    end
    Rec.push(table.concat(parts, " ", 1, n))
    m.rows = m.rows + 1
end

function Rec.serverQuiet()
    local sd = ProjectALife.ServerDiag
    return sd ~= nil and sd.quiet() == true
end

function Rec.note(actor, shell, target, weapon, aim, phase, tactic, inPosition, distance, positionReason, now)
    if not (ProjectALife.DiagGate == nil or ProjectALife.DiagGate.on() == true) then return end
    if not ProjectALife.Experiments.enabled("combat4_recorder") then return end
    if Rec.serverQuiet() then return end
    if actor == nil or shell == nil or now == nil then return end
    local uid = actor.uid
    if uid == nil then return end
    local rec = Rec.records[uid]
    if rec == nil then
        rec = Rec.newRecord(uid)
    elseif now - rec.lastAt < Rec.sampleMs and now >= rec.lastAt then
        return
    end
    local ok = pcall(Rec.sample, rec, actor, shell, target, weapon, aim, phase, tactic, inPosition, distance, positionReason, now)
    if not ok then Rec.metrics.errors = Rec.metrics.errors + 1 end
end

function Rec.sweep(now)
    local expired, count = Rec.expired, 0
    for uid, rec in pairs(Rec.records) do
        if rec.inFight and now - rec.lastAt > Rec.gapMs then Rec.endFight(rec) end
        if now - rec.lastAt > Rec.pruneMs then
            count = count + 1
            expired[count] = uid
        end
    end
    for index = 1, count do
        Rec.records[expired[index]] = nil
        expired[index] = nil
        Rec.active = Rec.active - 1
    end
end

function Rec.tick()
    if Rec.dark() then return end
    if Rec.active <= 0 and Rec.seq <= Rec.flushed then return end
    local clock = Rec.clock()
    if Rec.active > 0 then
        Rec.sweep(clock - Rec.skew)
        local box = ProjectALife.BlackBoxCombat
        if box ~= nil then box.rowsNote(Rec, clock) end
    end
    Rec.flush(clock, false)
end

function Rec.median()
    local n = math.min(Rec.delayN, Rec.delayCap)
    if n == 0 then return nil end
    local sorted = {}
    for index = 1, n do sorted[index] = Rec.delays[index] end
    table.sort(sorted)
    if n % 2 == 1 then return sorted[(n + 1) / 2] end
    return (sorted[n / 2] + sorted[n / 2 + 1]) / 2
end

function Rec.qaLine()
    local m = Rec.metrics
    local still = m.visMs > 0 and m.stillVisMs / m.visMs * 100 or 0
    local perMin = m.visMs > 0 and m.shotsVis / (m.visMs / 60000) or 0
    local mean = m.blockedEp > 0 and m.blockedSumMs / m.blockedEp / 1000 or 0
    local median = Rec.median()
    return "[ALIFE-QA] CombatRecorder: rows=" .. m.rows .. " fights=" .. m.fights
        .. " stillVisPct=" .. string.format("%.0f", still) .. " shotsPerMinVis=" .. string.format("%.1f", perMin)
        .. " blockedEp=" .. m.blockedEp .. " blockedMeanS=" .. string.format("%.1f", mean)
        .. " blockedMaxS=" .. string.format("%.1f", m.blockedMaxMs / 1000)
        .. " firstShotMedianS=" .. (median ~= nil and string.format("%.1f", median / 1000) or "-")
        .. " dropped=" .. Rec.dropped .. " bytes=" .. m.written .. " failures=" .. m.failures .. " errors=" .. m.errors
end

Rec.reset()
ProjectALife.Handlers.add("OnTick", "ALifeCombatRecorderFlush", Rec.tick, { every = 120 })
ProjectALife.Handlers.add("OnGameStart", "ALifeCombatRecorderPrime", Rec.primeStart)
if ProjectALife.DiagGate ~= nil and ProjectALife.DiagGate.listenOff ~= nil then ProjectALife.DiagGate.listenOff(Rec.drop) end

return Rec
