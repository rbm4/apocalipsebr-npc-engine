require "ProjectALife/Core/ALifeText"
require "ProjectALife/Compat/ALifeFeatureGate"
require "ProjectALife/Talk/ALifeAskGovernor"

ProjectALife = ProjectALife or {}

local Channel = {
    enabled = true,
    graceMs = 1500,
    sweepGraceMs = 60000,
    defaultSeconds = 10,
    maxSeconds = 120,
    maxTiles = 25,
    maxLive = 64,
    maxText = 240,
    maxLabel = 60,
    minOptions = 2,
    maxOptions = 5,
    kinds = { standoff = true, robbery = true, callout = true },
    vias = { choice = true, emote = true },
    emotes = { surrender = true, insult = true },
    reasons = { answered = true, timeout = true, done = true },
    live = {},
    adapters = {},
    metrics = { offered = 0, answered = 0, closed = 0, replaced = 0, swept = 0, dropped = {}, closedBy = {} },
}
ProjectALife.AnswerChannel = Channel

function Channel.reach()
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.number) == "function" then return gate.number("Talk_AskRangeTiles", Channel.maxTiles, 5, 60) end
    return Channel.maxTiles
end

function Channel.needSight()
    local gate = ProjectALife.FeatureGate
    if gate ~= nil and type(gate.flag) == "function" then return gate.flag("Talk_AskNeedsSight", true) end
    return true
end

function Channel.sight(player, shell)
    local speech = ProjectALife.Speech
    if speech == nil or type(speech.sees) ~= "function" or player == nil or shell == nil then return nil end
    local ok, seen = pcall(speech.sees, player, shell)
    if not ok then return nil end
    return seen == true
end

function Channel.reset()
    Channel.live = {}
    local governor = ProjectALife.AskGovernor
    if governor ~= nil then governor.reset() end
    Channel.metrics = { offered = 0, answered = 0, closed = 0, replaced = 0, swept = 0, dropped = {}, closedBy = {} }
end

function Channel.drop(reason)
    local dropped = Channel.metrics.dropped
    dropped[reason] = (dropped[reason] or 0) + 1
    return false, reason
end

function Channel.fixOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("answer_fix") == true
end

function Channel.standoffEnded(player, ask)
    if ask.kind == "robbery" then return false end
    local standoff = ProjectALife.Standoff
    if standoff == nil or type(standoff.stateFor) ~= "function" then return false end
    local state = standoff.stateFor(player)
    return state == nil or state.phase == "turning" or state.phase == "done"
end

function Channel.refuse(player, args, reason, live, keepTimer, keepStrip)
    local first = (Channel.metrics.dropped[reason] or 0) == 0
    if Channel.fixOn() then
        if live ~= nil then Channel.close(player, live.id, "done") end
        local id = type(args) == "table" and args.id or nil
        if keepStrip ~= true and type(id) == "string" and #id <= 80 and (live == nil or live.id ~= id) then
            Channel.send(player, "standoffAskClose", { id = id, reason = "done" })
        end
        if keepTimer ~= true then Channel.send(player, "standoffTimer", { seconds = 0, text = "" }) end
        if first then print("[ALIFE-ANSWER] answer dropped: " .. tostring(reason)) end
    end
    return Channel.drop(reason)
end

function Channel.now()
    if type(Channel.adapters.nowMs) == "function" then return Channel.adapters.nowMs() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor(os.time() * 1000)
end

function Channel.keyOf(player)
    local kind = type(player)
    if kind ~= "table" and kind ~= "userdata" then return nil end
    local speech = ProjectALife.Speech
    if speech == nil or type(speech.playerKey) ~= "function" then return nil end
    local ok, key = pcall(speech.playerKey, player)
    if ok and key ~= nil then return tostring(key) end
    return nil
end

function Channel.alive(body)
    local kind = type(body)
    if kind ~= "table" and kind ~= "userdata" then return false end
    if type(body.isDead) ~= "function" then return false end
    local ok, dead = pcall(body.isDead, body)
    return ok and dead ~= true
end

function Channel.label(id)
    if id == "ENC_ANS_PASSING" then return ProjectALife.Text.forPlayer("Just passing through") end
    if id == "ENC_ANS_ALONE" then return ProjectALife.Text.forPlayer("It's just me") end
    if id == "ENC_ANS_GROUP" then return ProjectALife.Text.forPlayer("There are more of us") end
    if id == "ENC_ANS_LITTLE" then return ProjectALife.Text.forPlayer("Not much on me") end
    if id == "ENC_ANS_COMPLY" then return ProjectALife.Text.forPlayer("Weapon's down") end
    if id == "ENC_ANS_PAY" then return ProjectALife.Text.forPlayer("Take what you need") end
    if id == "ENC_ANS_LEAVING" then return ProjectALife.Text.forPlayer("I'm leaving") end
    if id == "ENC_ANS_REFUSE" then return ProjectALife.Text.forPlayer("Not happening") end
    if id == "ENC_ANS_FLANKER" then return ProjectALife.Text.forPlayer("Watch your friend") end
    if id == "ENC_ANS_JOIN" then return ProjectALife.Text.forPlayer("Need another pair of hands") end
    if id == "YES" then return ProjectALife.Text.forPlayer("Yes") end
    if id == "NO" then return ProjectALife.Text.forPlayer("No") end
    if id == "surrender" then return ProjectALife.Text.forPlayer("Hands up") end
    if id == "insult" then return ProjectALife.Text.forPlayer("Insult them") end
    return nil
end

function Channel.cleanOptions(source)
    if type(source) ~= "table" then return nil, "bad_options" end
    local list, seen = {}, {}
    for index = 1, #source do
        local row = source[index]
        if type(row) == "table" and type(row.id) == "string" and row.id ~= "" and #row.id <= 40 and seen[row.id] == nil then
            local via = row.via
            if via == nil then via = "choice" end
            if Channel.vias[via] == true and (via ~= "emote" or Channel.emotes[row.id] == true) then
                local label = row.label
                if type(label) ~= "string" or label == "" then label = Channel.label(row.id) end
                if type(label) == "string" and label ~= "" then
                    if #label > Channel.maxLabel then label = string.sub(label, 1, Channel.maxLabel) end
                    seen[row.id] = true
                    list[#list + 1] = { id = row.id, label = label, via = via }
                end
            end
        end
        if #list >= Channel.maxOptions then break end
    end
    if #list < Channel.minOptions then return nil, "bad_options" end
    return list, nil
end

function Channel.number(value, fallback, low, high)
    value = tonumber(value)
    if value == nil or value ~= value then value = fallback end
    if value < low then value = low end
    if value > high then value = high end
    return math.floor(value * 10 + 0.5) / 10
end

function Channel.send(player, command, payload)
    if type(Channel.adapters.send) == "function" then return Channel.adapters.send(player, command, payload) == true end
    if type(isServer) == "function" and isServer() then
        if type(sendServerCommand) ~= "function" then return false end
        return pcall(sendServerCommand, player, "ProjectALife", command, payload) == true
    end
    if type(isClient) == "function" and isClient() then return false end
    local delivered = false
    local receive = ProjectALife.TalkClientReceive
    if type(receive) == "function" and pcall(receive, "ProjectALife", command, payload) == true then delivered = true end
    if type(triggerEvent) == "function" and pcall(triggerEvent, "OnServerCommand", "ProjectALife", command, payload) == true then
        delivered = true
    end
    return delivered
end

function Channel.sweep(now)
    for key, entry in pairs(Channel.live) do
        if now > entry.expiresAtMs + Channel.sweepGraceMs then
            Channel.live[key] = nil
            Channel.metrics.swept = Channel.metrics.swept + 1
        end
    end
end

function Channel.count()
    local total = 0
    for _ in pairs(Channel.live) do total = total + 1 end
    return total
end

function Channel.liveFor(player)
    local key = Channel.keyOf(player)
    if key == nil then return nil end
    return Channel.live[key]
end

function Channel.offer(player, payload)
    if Channel.enabled ~= true then return Channel.drop("disabled") end
    if type(payload) ~= "table" then return Channel.drop("bad_payload") end
    local key = Channel.keyOf(player)
    if key == nil then return Channel.drop("no_player") end
    if not Channel.alive(player) then return Channel.drop("player_dead") end
    local id, uid = payload.id, payload.uid
    if type(id) ~= "string" or id == "" or #id > 80 then return Channel.drop("bad_id") end
    if type(uid) ~= "string" or uid == "" or #uid > 160 then return Channel.drop("bad_uid") end
    local aimWatch = ProjectALife.AimWatch
    if aimWatch ~= nil and aimWatch.blocksFor(uid, player, nil) then return Channel.drop("aimed") end
    local kind = payload.kind
    if kind == nil then kind = "standoff" end
    if Channel.kinds[kind] ~= true then return Channel.drop("bad_kind") end
    local options, why = Channel.cleanOptions(payload.options)
    if options == nil then return Channel.drop(why) end
    local seconds = Channel.number(payload.seconds, Channel.defaultSeconds, 1, Channel.maxSeconds)
    local distance = Channel.number(payload.distance, 0, 0, 9999)
    if distance > Channel.reach() then return Channel.drop("too_far") end
    if payload.sight == false and Channel.needSight() then return Channel.drop("no_sight") end
    local text = payload.text
    if type(text) ~= "string" then text = "" end
    if #text > Channel.maxText then text = string.sub(text, 1, Channel.maxText) end
    local name = payload.name
    if type(name) ~= "string" or name == "" or #name > 80 then name = nil end
    local now = Channel.now()
    Channel.sweep(now)
    local previous = Channel.live[key]
    local ask = ProjectALife.GroupAsk
    if previous ~= nil and previous.uid ~= uid and now < previous.expiresAtMs and ask ~= nil and ask.enabled() then
        local held, asker = ask.recordOf(previous.uid), ask.recordOf(uid)
        if held ~= nil and asker ~= nil and ask.keyOf(held, nil, now) ~= ask.keyOf(asker, nil, now) then
            ask.metrics.strips = ask.metrics.strips + 1
            return Channel.drop("other_group")
        end
    end
    if previous == nil and Channel.count() >= Channel.maxLive then return Channel.drop("full") end
    local governor = ProjectALife.AskGovernor
    local request = { id = id, uid = uid, kind = kind, class = payload.class }
    if governor ~= nil then
        local allowedAsk, held = governor.admit(player, key, request, now, previous, Channel.owner)
        if not allowedAsk then return Channel.drop("gov_" .. tostring(held)) end
    end
    local allowed = {}
    for _, row in ipairs(options) do allowed[row.id] = row.via end
    Channel.live[key] = { id = id, uid = uid, kind = kind, key = key, player = player, offeredAtMs = now,
        expiresAtMs = now + seconds * 1000, options = allowed, class = governor ~= nil and governor.classOf(request) or nil }
    local message = { id = id, uid = uid, name = name, kind = kind, text = text, options = options,
        seconds = seconds, distance = distance }
    if not Channel.send(player, "standoffAsk", message) then
        Channel.live[key] = previous
        return Channel.drop("no_transport")
    end
    Channel.metrics.offered = Channel.metrics.offered + 1
    if governor ~= nil then governor.record(key, request, now) end
    if previous ~= nil then Channel.metrics.replaced = Channel.metrics.replaced + 1 end
    return true, nil
end

function Channel.close(player, id, reason)
    local key = Channel.keyOf(player)
    if key == nil then return false end
    local entry = Channel.live[key]
    if entry == nil then return false end
    if id ~= nil and entry.id ~= id then return false end
    if Channel.reasons[reason] ~= true then reason = "done" end
    Channel.live[key] = nil
    local metrics = Channel.metrics
    metrics.closed = metrics.closed + 1
    metrics.closedBy[reason] = (metrics.closedBy[reason] or 0) + 1
    Channel.send(player, "standoffAskClose", { id = entry.id, reason = reason })
    return true
end

function Channel.owner(id)
    local at = string.find(id, "#", 1, true)
    if at == nil then return id end
    return string.sub(id, 1, at - 1)
end

function Channel.member(list, uid)
    if type(list) ~= "table" then return false end
    for index = 1, #list do
        if list[index] == uid then return true end
    end
    return false
end

function Channel.source(ask, player, key)
    local owner = Channel.owner(ask.id)
    if ask.kind == "robbery" then
        local robbery = ProjectALife.ModuleRobbery
        if robbery == nil or type(robbery.byPlayer) ~= "table" or type(robbery.active) ~= "table" then return nil end
        local stateId = robbery.byPlayer[key]
        if stateId == nil then return nil end
        local state = robbery.active[stateId]
        if type(state) ~= "table" or state.id ~= owner then return nil end
        return state
    end
    local standoff = ProjectALife.Standoff
    if standoff == nil or type(standoff.stateFor) ~= "function" then return nil end
    local state = standoff.stateFor(player)
    if type(state) ~= "table" or state.phase == "done" or state.id ~= owner then return nil end
    return state
end

function Channel.shellOf(uid)
    local watchdog = ProjectALife.Watchdog
    local binding = watchdog ~= nil and type(watchdog.bindings) == "table" and watchdog.bindings[uid] or nil
    if type(binding) ~= "table" then return nil end
    return binding.shell
end

function Channel.distance(a, b)
    if type(a.getX) ~= "function" or type(b.getX) ~= "function" then return math.huge end
    local ax, ay, bx, by = a:getX(), a:getY(), b:getX(), b:getY()
    if ax == nil or bx == nil then return math.huge end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

function Channel.choose(player, ask, option)
    local standoff = ProjectALife.Standoff
    if standoff == nil or type(standoff.onChoice) ~= "function" then return false end
    local talk = ProjectALife.Talk
    local state, open, session, activity
    if talk ~= nil and type(talk.state) == "function" then
        state = talk.state(ask.key, ask.uid, Channel.now())
        open, session, activity = state.menuOpen, state.sessionId, state.sessionActivityAtMs
    end
    local ok, handled = pcall(standoff.onChoice, player, ask.uid, { id = option }, "ask:" .. ask.id)
    if state ~= nil then state.menuOpen, state.sessionId, state.sessionActivityAtMs = open, session, activity end
    return ok and handled == true
end

function Channel.emote(player, ask, option)
    local standoff = ProjectALife.Standoff
    if ask.kind ~= "robbery" and standoff ~= nil and type(standoff.noteFar) == "function" then
        standoff.noteFar(player, ask.uid)
    end
    local talk = ProjectALife.Talk
    if talk ~= nil and type(talk.onPlayerEmote) == "function" then
        local ok, handled = pcall(talk.onPlayerEmote, player, option)
        return ok and handled == true
    end
    if standoff ~= nil and type(standoff.onPlayerEmote) == "function" then
        local ok, handled = pcall(standoff.onPlayerEmote, player, option)
        return ok and handled == true
    end
    return false
end

function Channel.onAnswer(player, args)
    local radio = ProjectALife.RadioReplies
    if radio ~= nil and radio.owns(args) then return radio.onAnswer(player, args) end
    if type(args) ~= "table" then return Channel.drop("bad_args") end
    local key = Channel.keyOf(player)
    if key == nil then return Channel.drop("no_player") end
    local id, uid, option = args.id, args.uid, args.option
    if type(id) ~= "string" or type(uid) ~= "string" or type(option) ~= "string"
            or #id > 80 or #uid > 160 or #option > 40 then
        return Channel.drop("bad_args")
    end
    local ask = Channel.live[key]
    if ask == nil then return Channel.refuse(player, args, "no_ask") end
    if ask.id ~= id then return Channel.refuse(player, args, "stale_id", nil, true) end
    if ask.uid ~= uid then return Channel.drop("wrong_npc") end
    local via = ask.options[option]
    if via == nil then return Channel.drop("bad_option") end
    if Channel.now() > ask.expiresAtMs + Channel.graceMs then
        Channel.close(player, id, "timeout")
        return Channel.refuse(player, args, "expired", nil, false, true)
    end
    if not Channel.alive(player) then return Channel.drop("player_dead") end
    local state = Channel.source(ask, player, key)
    if state == nil then return Channel.refuse(player, args, "no_source", ask) end
    if not Channel.member(state.members, uid) then return Channel.drop("not_member") end
    local shell = Channel.shellOf(uid)
    if shell == nil or not Channel.alive(shell) then return Channel.refuse(player, args, "npc_gone", nil, true, true) end
    if Channel.distance(player, shell) > Channel.reach() then return Channel.drop("too_far") end
    local standoff = ProjectALife.Standoff
    if ask.kind ~= "robbery" and (standoff == nil or type(standoff.heard) ~= "function"
            or standoff.heard(state, player, uid, standoff.answerReach) ~= true) then
        return Channel.drop("unheard")
    end
    local handled
    if via == "emote" then
        handled = Channel.emote(player, ask, option)
    else
        handled = Channel.choose(player, ask, option)
    end
    if handled ~= true then
        if Channel.standoffEnded(player, ask) then return Channel.refuse(player, args, "refused", ask) end
        return Channel.refuse(player, args, "refused", nil, true, true)
    end
    Channel.metrics.answered = Channel.metrics.answered + 1
    Channel.close(player, id, "answered")
    return true, nil
end

return Channel
