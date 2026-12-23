ProjectALife = ProjectALife or {}

local Rules = {
    maxPerPlayer = 5,
    version = 1,
    metrics = { orders = 0, refused = 0, deeds = 0, blockedHits = 0, softenedWounds = 0 },
}
ProjectALife.CompanionRules = Rules

Rules.buffs = {
    hpScale = 2.5,
    bite = 0.2,
    laceration = 0.35,
    scratch = 0.5,
}

Rules.ORDERS = {
    follow = { group = "move", move = "follow", spacing = 3 },
    follow_close = { group = "move", move = "follow", spacing = 1.6 },
    follow_loose = { group = "move", move = "follow", spacing = 5 },
    hold = { group = "move", move = "hold", guard = true },
    hold_there = { group = "move", move = "hold", guard = true, point = true, stand = true },
    wait = { group = "move", move = "wait" },
    come = { group = "move", move = "come", once = true },
    go_to = { group = "move", move = "wait", point = true, stand = true },
    regroup = { group = "move", move = "come", once = true, all = true },
    cover_me = { group = "move", move = "follow", spacing = 2, watchBack = true },
    watch_there = { group = "move", move = "hold", guard = true, point = true, facePoint = true },
    take_cover = { group = "move", move = "cover", once = true },
    retreat = { group = "move", move = "come", once = true, disengage = true },

    melee_only = { group = "weapons", weapons = "melee" },
    guns_needed = { group = "weapons", weapons = "needed" },
    guns_free = { group = "weapons", weapons = "free" },
    guns_people = { group = "weapons", weapons = "people" },
    guns_infected = { group = "weapons", weapons = "infected" },
    hold_fire = { group = "fire", fire = "hold" },
    fire_free = { group = "fire", fire = "free" },
    attack_target = { group = "target", target = true, point = true },

    stealth_on = { group = "stealth", stealth = true },
    stealth_off = { group = "stealth", stealth = false },
    pickup_on = { group = "pickup", pickup = "on" },
    pickup_use = { group = "pickup", pickup = "use" },
    pickup_off = { group = "pickup", pickup = "off" },
    light_on = { group = "light", light = true },
    light_off = { group = "light", light = false },

    eat_now = { group = "self", self = "eat", once = true },
    heal_self = { group = "self", self = "heal", once = true, skill = "firstAid", min = 1 },
    heal_me = { group = "self", self = "healPlayer", once = true, skill = "firstAid", min = 2 },

    stack_door = { group = "cqb", cqb = "stack", point = true, door = true },
    stack_clear = { group = "cqb", cqb = "clear", point = true, door = true },
    clear_building = { group = "cqb", cqb = "building", point = true },
    breach = { group = "cqb", cqb = "breach", point = true, door = true },

    dismiss = { group = "social", social = "dismiss", once = true },

    ride_in = { group = "ride", ride = "in", once = true },
    ride_out = { group = "ride", ride = "out", once = true },
}

Rules.ORDER_ORDER = {
    "follow", "follow_close", "follow_loose", "hold", "hold_there", "wait", "come", "go_to", "regroup",
    "cover_me", "watch_there", "take_cover", "retreat",
    "melee_only", "guns_needed", "guns_free", "guns_people", "guns_infected", "hold_fire", "fire_free", "attack_target",
    "stealth_on", "stealth_off", "pickup_on", "pickup_use", "pickup_off", "light_on", "light_off",
    "eat_now", "heal_self", "heal_me",
    "stack_door", "stack_clear", "clear_building", "breach",
    "dismiss", "ride_in", "ride_out",
}

Rules.PRESETS = {
    balanced = { move = "follow", spacing = 3, weapons = "needed", fire = "free", stealth = false, pickup = "off",
        zombieReach = 2.5, guardReach = 3.2, crowd = 4, lowHp = 0.35 },
    careful = { move = "follow", spacing = 1.8, weapons = "needed", fire = "free", stealth = false, pickup = "off",
        zombieReach = 2.0, guardReach = 2.6, crowd = 3, lowHp = 0.5 },
    aggressive = { move = "follow", spacing = 4, weapons = "free", fire = "free", stealth = false, pickup = "on",
        zombieReach = 4.0, guardReach = 5.0, crowd = 6, lowHp = 0.25 },
    quiet = { move = "follow", spacing = 2, weapons = "melee", fire = "hold", stealth = true, pickup = "off",
        zombieReach = 1.8, guardReach = 2.4, crowd = 3, lowHp = 0.5 },
}
Rules.defaultPreset = "balanced"

Rules.SKILLS = { "melee", "aiming", "firstAid", "cooking", "carpentry", "mechanics", "music", "stealth", "foraging" }
Rules.skillMax = 10

Rules.ACTIONS = {
    treat_self = { skill = "firstAid", min = 1, items = { "Base.Bandage", "Base.RippedSheets", "Base.AlcoholBandage", "Base.AlcoholRippedSheets" } },
    treat_player = { skill = "firstAid", min = 2, items = { "Base.Bandage", "Base.AlcoholBandage" } },
    suture = { skill = "firstAid", min = 5, items = { "Base.SutureNeedle" } },
    cook = { skill = "cooking", min = 1, items = { "Base.Pot", "Base.Saucepan", "Base.Pan" } },
    board_window = { skill = "carpentry", min = 1, items = { "Base.Hammer" }, also = { "Base.Nails", "Base.Plank" } },
    repair_car = { skill = "mechanics", min = 2, items = { "Base.Wrench", "Base.Screwdriver" } },
    play_piano = { skill = "music", min = 1, object = "piano" },
    play_guitar = { skill = "music", min = 1, items = { "Base.GuitarAcoustic", "Base.GuitarElectric" } },
    forage = { skill = "foraging", min = 1 },
    sneak_kill = { skill = "stealth", min = 4 },
    shoot = { skill = "aiming", min = 0 },
}

Rules.ARIANNE = {
    id = "alife_companion_arianne",
    name = "Arianne",
    female = true,
    hairColor = { r = 0.92, g = 0.92, b = 0.94 },
    skills = { melee = 3, aiming = 1, firstAid = 4, cooking = 2, carpentry = 0, mechanics = 0, music = 5, stealth = 3, foraging = 2 },
    likes = { helped_stranger = 3, gave_food = 4, gave_water = 3, bandaged = 4, shared_ammo = 2, careful = 1, played_music = 3 },
    dislikes = { killed_surrendered = -10, killed_neutral = -4, robbed_friendly = -6, left_behind = -5, shot_near = -1,
        hit_her = -8, ignored_talk = -2 },
}

Rules.WITNESS = {
    gave_food = "gave_food", treated_wounded = "helped_stranger", helped_fight = "helped_stranger", let_in = "helped_stranger",
    let_sleep = "helped_stranger", sheltered_chased = "helped_stranger", neighbour_watch = "helped_stranger",
    finished_job = "helped_stranger", answered_call = "helped_stranger", robbery = "robbed_friendly",
    betrayal = "robbed_friendly", kill_surrendered = "killed_surrendered", kill_friendly = "killed_surrendered",
    kill_neutral = "killed_neutral", kill_careful = "killed_neutral",
}

Rules.PROFILES = { [Rules.ARIANNE.id] = Rules.ARIANNE }

Rules.DEV_PROFILES = { [Rules.ARIANNE.id] = true }
Rules.DEV_FACTIONS = { alife_test_companions = true }
Rules.DEV_PREFIX = "alife_test_comp_"

function Rules.isDevProfile(profileId)
    local id = tostring(profileId or "")
    if id == "" then return false end
    return Rules.DEV_PROFILES[id] == true or string.sub(id, 1, #Rules.DEV_PREFIX) == Rules.DEV_PREFIX
end

function Rules.isDevCompanion(record)
    if type(record) ~= "table" then return Rules.isDevProfile(record) end
    if Rules.isDevProfile(record.profileId) then return true end
    local general = type(record.general) == "table" and record.general or nil
    if record.id ~= nil and general ~= nil and Rules.isDevProfile(record.id) then return true end
    local faction = record.factionId or (general ~= nil and general.faction or nil)
    return faction ~= nil and Rules.DEV_FACTIONS[tostring(faction)] == true
end

function Rules.diagnosticsFor(player)
    local service = ProjectALife.DebugService
    if type(service) == "table" and type(service.diagnosticsBy) == "table" then
        if player ~= nil and type(service.diagnosticsAllowed) == "function" then return service.diagnosticsAllowed(player) == true end
        for _, on in pairs(service.diagnosticsBy) do if on == true then return true end end
        return false
    end
    local prefs = ProjectALife.MenuPrefs
    return type(prefs) == "table" and type(prefs.diagnostics) == "function" and prefs.diagnostics() == true
end

function Rules.devHidden(record, player)
    local experiments = ProjectALife.Experiments
    if type(experiments) == "table" and type(experiments.enabled) == "function"
            and not experiments.enabled("tasks_no_test_companions") then return false end
    if not Rules.isDevCompanion(record) then return false end
    return not Rules.diagnosticsFor(player)
end

function Rules.defaultsFor(profileId)
    return Rules.PROFILES[tostring(profileId or "")]
end

function Rules.softerWound(kind, roll)
    if kind == "bite" then
        if Rules.woundKeeps("bite", roll) then return "bite" end
        return Rules.softerWound("laceration", roll)
    end
    if kind == "laceration" then
        if Rules.woundKeeps("laceration", roll) then return "laceration" end
        return Rules.softerWound("scratch", roll)
    end
    if kind == "scratch" then
        if Rules.woundKeeps("scratch", roll) then return "scratch" end
        return "graze"
    end
    return kind
end

Rules.RELATION = {
    start = 15, min = -100, max = 100, leaveBelow = -60, warnBelow = -40, dayCap = 12,
    levels = {
        { at = -100, id = "hostile" }, { at = -40, id = "wary" }, { at = 0, id = "stranger" },
        { at = 15, id = "companion" }, { at = 40, id = "friend" }, { at = 65, id = "close" }, { at = 90, id = "devoted" },
    },
}

Rules.NEEDS = {
    hungerPerHour = 4.0, thirstPerHour = 6.5, fatiguePerHour = 4.5, restPerHour = 14,
    stressDecayPerHour = 9, eatAt = 55, drinkAt = 50, askAt = 75, tiredAt = 70,
    foodRelief = 35, drinkRelief = 45,
}

Rules.CHATTER = { minGapMs = 180000, objectGapMs = 240000, talkGapHours = 20, jokeChance = 25 }

Rules.MOVE = { teleportTiles = 45, runTiles = 6, walkTiles = 2.5, stuckMs = 10000, yieldTiles = 1.2, orderGapMs = 250 }

Rules.RIDE = { speedKmh = 8, walkTiles = 30, seatReach = 6, retryMs = 6000, apiRetryMs = 30000 }
Rules.LIGHT = { nightFrom = 20, nightTo = 6 }
Rules.COVER = { threatTiles = 18, scanMs = 700, atTiles = 0.9, runTiles = 3, repathMs = 1500, holdMs = 4000 }

function Rules.isNight(hour)
    local h = tonumber(hour)
    if h == nil then return false end
    return h >= Rules.LIGHT.nightFrom or h < Rules.LIGHT.nightTo
end

function Rules.rideBusy(state, nowMs, targetMs)
    if type(state) ~= "table" then return false end
    if state.cqb ~= nil then return true end
    local mark = state.target
    return type(mark) == "table" and (tonumber(nowMs) or 0) - (tonumber(mark.ms) or 0) <= (tonumber(targetMs) or 0)
end

function Rules.rideWanted(state, carSpeedKmh, gapTiles, busy)
    if busy == true then return false end
    if type(state) ~= "table" or state.move ~= "follow" or state.cqb ~= nil then return false end
    if math.abs(tonumber(carSpeedKmh) or 0) > Rules.RIDE.speedKmh then return false end
    return (tonumber(gapTiles) or 1e9) <= Rules.RIDE.walkTiles
end

Rules.TORCH = { cacheMs = 5000, minCharge = 0.01, defaultHours = 12, maxHours = 240 }

function Rules.torchHours(value)
    local hours = tonumber(value)
    if hours == nil then return Rules.TORCH.defaultHours end
    return Rules.clamp(hours, 0, Rules.TORCH.maxHours)
end

function Rules.torchLeft(charge, hoursLit, fullHours)
    local was = tonumber(charge) or 0
    if (tonumber(fullHours) or 0) <= 0 or (tonumber(hoursLit) or 0) <= 0 then return was end
    local left = was - hoursLit / fullHours
    if left < 0 then return 0 end
    return left
end

function Rules.lightWanted(state, hour, indoors, powered, owns)
    if owns == false then return false end
    local want = nil
    if type(state) == "table" then want = state.light end
    if want == true then return true end
    if want == false then return false end
    if type(state) == "table" and state.stealth == true then return false end
    if Rules.isNight(hour) then return true end
    return indoors == true and powered == false
end

function Rules.sneakWanted(state, ownerSneaking)
    return type(state) == "table" and (state.stealth == true or ownerSneaking == true)
end

function Rules.coverWanted(state)
    return type(state) == "table" and state.move == "cover"
end

function Rules.clamp(value, low, high)
    value = tonumber(value) or low
    if value < low then return low end
    if value > high then return high end
    return value
end

function Rules.fresh(defaults, presetId)
    local preset = Rules.PRESETS[presetId or ""] or Rules.PRESETS[Rules.defaultPreset]
    local state = {
        v = Rules.version, preset = presetId or Rules.defaultPreset, move = preset.move, spacing = preset.spacing,
        weapons = preset.weapons, fire = preset.fire, stealth = preset.stealth, pickup = preset.pickup,
        light = "auto", relation = Rules.RELATION.start, relationDay = {}, needs = nil, skills = {}, taught = {},
        point = nil, order = "follow", orderMs = 0, level = nil,
    }
    local skills = type(defaults) == "table" and defaults.skills or nil
    for _, id in ipairs(Rules.SKILLS) do
        state.skills[id] = Rules.clamp(type(skills) == "table" and skills[id] or 0, 0, Rules.skillMax)
    end
    state.level = Rules.relationLevel(state.relation)
    return state
end

function Rules.presetOf(state)
    return Rules.PRESETS[type(state) == "table" and state.preset or ""] or Rules.PRESETS[Rules.defaultPreset]
end

function Rules.applyPreset(state, presetId)
    local preset = Rules.PRESETS[presetId or ""]
    if preset == nil or type(state) ~= "table" then return false end
    state.preset = presetId
    state.weapons, state.fire, state.stealth, state.pickup = preset.weapons, preset.fire, preset.stealth, preset.pickup
    if state.move == "follow" then state.spacing = preset.spacing end
    return true
end

function Rules.applyOrder(state, orderId, point, nowMs)
    local order = Rules.ORDERS[orderId or ""]
    if order == nil or type(state) ~= "table" then return false, "unknown_order" end
    local now = tonumber(nowMs) or 0
    if now - (tonumber(state.orderMs) or -1000000) < Rules.MOVE.orderGapMs and state.order == orderId then
        return false, "repeat"
    end
    if order.point == true and type(point) ~= "table" then return false, "needs_point" end
    if order.skill ~= nil and (tonumber(state.skills and state.skills[order.skill]) or 0) < (order.min or 1) then
        return false, "no_skill"
    end
    if order.move ~= nil then
        state.move = order.move
        if order.spacing ~= nil then state.spacing = order.spacing end
        state.watchBack = order.watchBack == true or nil
        state.disengage = order.disengage == true or nil
        state.anchor, state.look, state.point = nil, nil, nil
        if order.point == true then
            local spot = { x = tonumber(point.x), y = tonumber(point.y), z = tonumber(point.z) or 0 }
            if order.facePoint == true then state.look = spot else state.anchor = spot end
            state.point = spot
        end
    end
    if order.move ~= nil then state.cqb = nil end
    if order.weapons ~= nil then state.weapons = order.weapons end
    if order.fire ~= nil then state.fire = order.fire end
    if order.stealth ~= nil then state.stealth = order.stealth end
    if order.pickup ~= nil then state.pickup = order.pickup end
    if order.light ~= nil then state.light = order.light end
    if order.target == true then state.target = { x = tonumber(point.x), y = tonumber(point.y), z = tonumber(point.z) or 0, ms = now } end
    if order.cqb ~= nil then
        state.cqb = { kind = order.cqb, x = tonumber(point.x), y = tonumber(point.y), z = tonumber(point.z) or 0, ms = now, phase = "new" }
    end
    if order.self ~= nil then state.pending = order.self end
    state.order, state.orderMs = orderId, now
    if order.move ~= nil then state.moveOrder, state.moveOrderMs = orderId, now end
    Rules.metrics.orders = Rules.metrics.orders + 1
    return true
end

Rules.ROOM_WORDS = {
    kitchen = "Kitchen", bathroom = "Bathroom", bedroom = "Bedroom", livingroom = "Living room", diningroom = "Dining room",
    garage = "Garage", hall = "Hall", closet = "Closet", laundry = "Laundry", basement = "Basement", attic = "Attic",
    shed = "Shed", stairs = "Stairs", storage = "Storage", office = "Office", restaurantkitchen = "Kitchen",
    restaurantdining = "Dining area", bar = "Bar", classroom = "Classroom", hallway = "Hallway", pharmacy = "Pharmacy",
}

Rules.CALLOUTS = {
    stack = "Stacking up", in_position = "In position", go = "Going in", clear = "All clear",
    room_clear = "Room clear", cant_stack = "Can't get a stack on that", no_door = "No way in there",
    no_building = "Nothing to clear there", locked = "It's locked", door_stuck = "Door won't give",
}

function Rules.roomWord(name)
    local key = string.lower(tostring(name or ""))
    if key == "" then return nil end
    local word = Rules.ROOM_WORDS[key]
    if word ~= nil then return word end
    local spaced = string.gsub(key, "_", " ")
    return string.upper(string.sub(spaced, 1, 1)) .. string.sub(spaced, 2)
end

function Rules.callText(kind, room)
    if kind == "room_clear" then
        local word = Rules.roomWord(room)
        if word == nil then return Rules.CALLOUTS.room_clear end
        return word .. "'s clear"
    end
    return Rules.CALLOUTS[kind or ""] or tostring(kind)
end

function Rules.fanLook(door, slot)
    local inX, inY = (tonumber(door.ix) or 0) - (tonumber(door.ox) or 0), (tonumber(door.iy) or 0) - (tonumber(door.oy) or 0)
    local len = math.sqrt(inX * inX + inY * inY)
    if len < 0.01 then inX, inY, len = 0, 1, 1 end
    inX, inY = inX / len, inY / len
    local latX, latY = -inY, inX
    local ix, iy = tonumber(door.ix) or 0, tonumber(door.iy) or 0
    slot = math.max(0, math.floor(tonumber(slot) or 0))
    if slot == 0 then return ix + inX * 6, iy + inY * 6 end
    local side = (slot % 2 == 1) and -1 or 1
    local depth = 1.5 + math.floor((slot - 1) / 2) * 1.5
    return ix + inX * depth + latX * side * 5, iy + inY * depth + latY * side * 5
end

function Rules.relationLevel(value)
    local level = Rules.RELATION.levels[1].id
    for _, row in ipairs(Rules.RELATION.levels) do
        if (tonumber(value) or 0) >= row.at then level = row.id end
    end
    return level
end

function Rules.applyDeed(state, delta, kind, day)
    if type(state) ~= "table" then return 0, nil end
    delta = tonumber(delta) or 0
    if delta == 0 then return 0, nil end
    local key = tostring(math.floor(tonumber(day) or 0))
    state.relationDay = type(state.relationDay) == "table" and state.relationDay or {}
    if state.relationDay.day ~= key then state.relationDay = { day = key, up = 0, kinds = {} } end
    local bucket = state.relationDay
    if delta > 0 then
        local room = Rules.RELATION.dayCap - bucket.up
        local kindCount = tonumber(bucket.kinds[kind or "?"]) or 0
        if kindCount >= 3 then return 0, nil end
        delta = math.min(delta, room)
        if delta <= 0 then return 0, nil end
        bucket.up = bucket.up + delta
        bucket.kinds[kind or "?"] = kindCount + 1
    end
    local before = state.level or Rules.relationLevel(state.relation)
    state.relation = Rules.clamp((tonumber(state.relation) or 0) + delta, Rules.RELATION.min, Rules.RELATION.max)
    state.level = Rules.relationLevel(state.relation)
    Rules.metrics.deeds = Rules.metrics.deeds + 1
    if state.level ~= before then
        state.levelChanged = state.level
        return delta, state.level
    end
    return delta, nil
end

function Rules.deedValue(defaults, kind)
    if type(defaults) ~= "table" then return 0 end
    if type(defaults.likes) == "table" and defaults.likes[kind] ~= nil then return defaults.likes[kind] end
    if type(defaults.dislikes) == "table" and defaults.dislikes[kind] ~= nil then return defaults.dislikes[kind] end
    return 0
end

function Rules.wantsToLeave(state)
    return type(state) == "table" and (tonumber(state.relation) or 0) < Rules.RELATION.leaveBelow
end

function Rules.needsAt(state, hours, sleeping)
    local n = type(state) == "table" and state.needs or nil
    hours = tonumber(hours) or 0
    if type(n) ~= "table" then
        return { hunger = 10, thirst = 10, fatigue = 10, stress = 0, atHours = hours }
    end
    local dt = math.max(0, hours - (tonumber(n.atHours) or hours))
    local s = Rules.NEEDS
    local fatigue = (tonumber(n.fatigue) or 0) + (sleeping and -s.restPerHour or s.fatiguePerHour) * dt
    return {
        hunger = Rules.clamp((tonumber(n.hunger) or 0) + s.hungerPerHour * dt, 0, 100),
        thirst = Rules.clamp((tonumber(n.thirst) or 0) + s.thirstPerHour * dt, 0, 100),
        fatigue = Rules.clamp(fatigue, 0, 100),
        stress = Rules.clamp((tonumber(n.stress) or 0) - s.stressDecayPerHour * dt, 0, 100),
        atHours = hours,
    }
end

function Rules.settleNeeds(state, hours, sleeping)
    if type(state) ~= "table" then return nil end
    state.needs = Rules.needsAt(state, hours, sleeping)
    return state.needs
end

function Rules.relieve(state, hours, kind, amount)
    local n = Rules.settleNeeds(state, hours)
    if n == nil then return false end
    if kind == "food" then n.hunger = Rules.clamp(n.hunger - (amount or Rules.NEEDS.foodRelief), 0, 100)
    elseif kind == "drink" then n.thirst = Rules.clamp(n.thirst - (amount or Rules.NEEDS.drinkRelief), 0, 100)
    elseif kind == "stress" then n.stress = Rules.clamp(n.stress - (amount or 10), 0, 100)
    elseif kind == "rest" then n.fatigue = Rules.clamp(n.fatigue - (amount or 30), 0, 100)
    else return false end
    return true
end

function Rules.addStress(state, hours, amount)
    local n = Rules.settleNeeds(state, hours)
    if n == nil then return 0 end
    n.stress = Rules.clamp(n.stress + (tonumber(amount) or 0), 0, 100)
    return n.stress
end

function Rules.needWish(needs)
    if type(needs) ~= "table" then return nil end
    local s = Rules.NEEDS
    if needs.thirst >= s.drinkAt and needs.thirst >= needs.hunger then return "drink" end
    if needs.hunger >= s.eatAt then return "food" end
    if needs.thirst >= s.drinkAt then return "drink" end
    if needs.fatigue >= s.tiredAt then return "rest" end
    return nil
end

function Rules.skill(state, id)
    return Rules.clamp(type(state) == "table" and type(state.skills) == "table" and state.skills[id] or 0, 0, Rules.skillMax)
end

function Rules.hasAny(types, list)
    if type(list) ~= "table" or #list == 0 then return true end
    if type(types) ~= "table" then return false end
    for _, item in ipairs(list) do
        if types[item] then return true end
    end
    return false
end

function Rules.hasAll(types, list)
    if type(list) ~= "table" then return true end
    for _, item in ipairs(list) do
        if type(types) ~= "table" or not types[item] then return false end
    end
    return true
end

function Rules.canDo(state, actionId, types, objectKind)
    local action = Rules.ACTIONS[actionId or ""]
    if action == nil then return false, "unknown_action" end
    if Rules.skill(state, action.skill) < (action.min or 1) then return false, "no_skill" end
    if action.object ~= nil and action.object ~= objectKind then return false, "no_object" end
    if not Rules.hasAny(types, action.items) then return false, "no_item" end
    if not Rules.hasAll(types, action.also) then return false, "no_item" end
    return true, nil
end

function Rules.availableActions(state, types, objectKind)
    local out = {}
    for id in pairs(Rules.ACTIONS) do
        if Rules.canDo(state, id, types, objectKind) then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

function Rules.teach(state, skillId, playerLevel, hours)
    if type(state) ~= "table" then return false, "no_state" end
    local known = false
    for _, id in ipairs(Rules.SKILLS) do if id == skillId then known = true end end
    if not known then return false, "unknown_skill" end
    local current = Rules.skill(state, skillId)
    local cap = math.min(Rules.skillMax, (tonumber(playerLevel) or 0) - 1)
    if current >= cap then return false, "player_too_low" end
    state.taught = type(state.taught) == "table" and state.taught or {}
    local last = tonumber(state.taught[skillId])
    if last ~= nil and (tonumber(hours) or 0) - last < 24 then return false, "too_soon" end
    state.skills[skillId] = current + 1
    state.taught[skillId] = tonumber(hours) or 0
    return true, nil
end

Rules.GUARD = { tiles = 8 }

function Rules.guardOn()
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled("audcomp_hold_guard") == true
end

Rules.ORDER_OF_MOVE = { follow = "follow", hold = "hold", wait = "wait", come = "come", cover = "take_cover" }

function Rules.orderForMove(state)
    if type(state) ~= "table" then return "follow" end
    local held = state.moveOrder ~= nil and Rules.ORDERS[state.moveOrder] or nil
    if held ~= nil and held.move == state.move then return state.moveOrder end
    if not Rules.guardOn() then return "follow" end
    return Rules.ORDER_OF_MOVE[state.move or "follow"] or "follow"
end

function Rules.engageZombie(state, distSelf, distPlayer, crowd, hpFraction, pinned)
    local preset = Rules.presetOf(state)
    if hpFraction ~= nil and tonumber(hpFraction) <= preset.lowHp then return (tonumber(distSelf) or 99) <= 1.2 end
    if type(state) == "table" and state.disengage == true then
        return (tonumber(distSelf) or 99) <= 1.2
    end
    local dSelf, dPlayer = tonumber(distSelf) or 99, tonumber(distPlayer) or 99
    if pinned == true and (tonumber(crowd) or 0) >= preset.crowd then return true end
    if type(state) == "table" and state.move == "hold" and Rules.guardOn() then
        return dSelf <= Rules.GUARD.tiles or dPlayer <= preset.guardReach
    end
    if type(state) == "table" and (state.move == "hold" or state.move == "wait") then
        return dSelf <= preset.zombieReach
    end
    if (tonumber(crowd) or 0) >= preset.crowd * 2 then
        return dSelf <= math.min(preset.zombieReach, 1.6) or dPlayer <= 1.4
    end
    return dSelf <= preset.zombieReach or dPlayer <= preset.guardReach
end

function Rules.engageHuman(state, hostileToPlayer, attackingAlly, warned)
    if type(state) == "table" and state.fire == "hold" then return attackingAlly == true end
    if hostileToPlayer ~= true then return attackingAlly == true end
    if warned == true and attackingAlly ~= true then return false end
    return true
end

function Rules.gunAllowed(state, targetIsHuman, crowd, hpFraction)
    if type(state) ~= "table" then return false end
    if state.fire == "hold" or state.stealth == true then return false end
    local preset = Rules.presetOf(state)
    local mode = state.weapons or "needed"
    if mode == "melee" then return false end
    if mode == "free" then return true end
    if mode == "people" then return targetIsHuman == true end
    if mode == "infected" then return targetIsHuman ~= true end
    if targetIsHuman == true then return true end
    return (tonumber(crowd) or 0) >= preset.crowd or (tonumber(hpFraction) or 1) <= preset.lowHp
end

function Rules.segmentDistance(px, py, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local len2 = dx * dx + dy * dy
    if len2 <= 0 then return math.sqrt((px - ax) ^ 2 + (py - ay) ^ 2), 0 end
    local t = ((px - ax) * dx + (py - ay) * dy) / len2
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local cx, cy = ax + dx * t, ay + dy * t
    return math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2), t
end

function Rules.lineBlocked(shooter, target, friends, width)
    if type(shooter) ~= "table" or type(target) ~= "table" then return true end
    width = tonumber(width) or 0.75
    for _, friend in ipairs(type(friends) == "table" and friends or {}) do
        if (tonumber(friend.z) or 0) == (tonumber(shooter.z) or 0) then
            local d, t = Rules.segmentDistance(friend.x, friend.y, shooter.x, shooter.y, target.x, target.y)
            if t > 0.02 and d <= width then return true end
        end
    end
    return false
end

function Rules.blocksHit(ownerKey, attackerKey, attackerOwns)
    if ownerKey == nil or ownerKey == "" then return false end
    if attackerKey ~= nil and tostring(attackerKey) == tostring(ownerKey) then
        Rules.metrics.blockedHits = Rules.metrics.blockedHits + 1
        return true
    end
    if attackerOwns ~= nil and tostring(attackerOwns) == tostring(ownerKey) then
        Rules.metrics.blockedHits = Rules.metrics.blockedHits + 1
        return true
    end
    return false
end

function Rules.woundKeeps(kind, roll)
    local factor = Rules.buffs[kind or ""]
    if factor == nil then return true end
    local keep = (tonumber(roll) or 0) < factor
    if not keep then Rules.metrics.softenedWounds = Rules.metrics.softenedWounds + 1 end
    return keep
end

function Rules.followSlot(px, py, facing, index, count, spacing)
    index, count = math.max(1, tonumber(index) or 1), math.max(1, tonumber(count) or 1)
    spacing = tonumber(spacing) or 3
    local back = (tonumber(facing) or 0) + math.pi
    local spread = 0
    if count > 1 then spread = ((index - 1) / (count - 1) - 0.5) * 1.6 end
    local angle = back + spread
    local ring = spacing + math.floor((index - 1) / 3) * 0.9
    return px + math.cos(angle) * ring, py + math.sin(angle) * ring
end

Rules.SLOT_TURNS = { 0.5, -0.5, 1.0, -1.0, 1.5, -1.5 }

function Rules.slotCandidates(px, py, facing, index, count, spacing)
    local bx, by = Rules.followSlot(px, py, facing, index, count, spacing)
    local out = { { bx, by } }
    local dx, dy = bx - px, by - py
    local flip = (math.floor(tonumber(index) or 1) % 2 == 0) and -1 or 1
    for _, turn in ipairs(Rules.SLOT_TURNS) do
        local a = turn * flip
        local c, s = math.cos(a), math.sin(a)
        out[#out + 1] = { px + dx * c - dy * s, py + dx * s + dy * c }
    end
    out[#out + 1] = { px + dx * 0.6, py + dy * 0.6 }
    return out
end

Rules.ONCE = { arriveTiles = 2.5, coverReleaseMs = 12000 }

function Rules.onceDone(state, distance, calm, nowMs)
    if type(state) ~= "table" then return false end
    local order = state.order
    local since = tonumber(state.orderMs) or 0
    local held = state.moveOrder ~= nil and Rules.ORDERS[state.moveOrder] or nil
    if held ~= nil and held.move == state.move then
        order, since = state.moveOrder, tonumber(state.moveOrderMs) or since
    end
    if order == "come" or order == "regroup" or order == "retreat" then
        return tonumber(distance) ~= nil and tonumber(distance) <= Rules.ONCE.arriveTiles
    end
    if order == "take_cover" then
        return state.move == "cover" and calm == true and (tonumber(nowMs) or 0) - since >= Rules.ONCE.coverReleaseMs
    end
    return false
end

function Rules.catchUp(dist, seenByPlayer, onScreen, teleportTiles)
    dist = tonumber(dist) or 0
    if dist >= (tonumber(teleportTiles) or Rules.MOVE.teleportTiles) and seenByPlayer ~= true and onScreen ~= true then return "place" end
    if dist >= Rules.MOVE.runTiles then return "run" end
    if dist >= Rules.MOVE.walkTiles then return "walk" end
    return "stay"
end

function Rules.talkDue(state, hours, calm)
    if type(state) ~= "table" or calm ~= true then return nil end
    local last = tonumber(state.lastTalkHours)
    if last ~= nil and (tonumber(hours) or 0) - last < Rules.CHATTER.talkGapHours then return nil end
    if state.levelChanged ~= nil then return "level:" .. state.levelChanged end
    local needs = type(state.needs) == "table" and state.needs or nil
    if needs ~= nil and needs.hunger >= Rules.NEEDS.askAt then return "need:food" end
    if needs ~= nil and needs.thirst >= Rules.NEEDS.askAt then return "need:drink" end
    return nil
end

function Rules.markTalked(state, hours)
    if type(state) ~= "table" then return end
    state.lastTalkHours = tonumber(hours) or 0
    state.levelChanged = nil
end

function Rules.copy(value, depth)
    if type(value) ~= "table" then return value end
    depth = (depth or 0) + 1
    if depth > 6 then return nil end
    local out = {}
    for key, inner in pairs(value) do out[key] = Rules.copy(inner, depth) end
    return out
end

function Rules.sanitize(state)
    if type(state) ~= "table" then return nil end
    local fresh = Rules.fresh(nil, state.preset)
    for key, value in pairs(fresh) do
        if state[key] == nil then state[key] = value end
    end
    if Rules.ORDERS[state.order or ""] == nil then state.order = "follow" end
    if state.moveOrder ~= nil and Rules.ORDERS[state.moveOrder] == nil then state.moveOrder, state.moveOrderMs = nil, nil end
    if state.move ~= "follow" and state.move ~= "hold" and state.move ~= "wait" and state.move ~= "come" and state.move ~= "cover" then
        state.move = "follow"
    end
    state.relation = Rules.clamp(state.relation, Rules.RELATION.min, Rules.RELATION.max)
    state.level = Rules.relationLevel(state.relation)
    for _, id in ipairs(Rules.SKILLS) do
        state.skills[id] = Rules.clamp(state.skills[id], 0, Rules.skillMax)
    end
    state.v = Rules.version
    return state
end

return Rules
