require "ProjectALife/Shells/ALifeAppearanceData"
require "ProjectALife/Shells/ALifeAppearance"
require "ProjectALife/Records/ALifeLoadoutProgression"
require "ProjectALife/MilOutfit/ALifeMilOutfitData"

ProjectALife = ProjectALife or {}

local Looks = {
    counters = { hatsSwapped = 0, hatsDropped = 0, groomed = 0, skinMixed = 0, tinted = 0 },
    blocCache = {},
}
ProjectALife.FactionLooks = Looks

Looks.settings = {
    bannedHats = { ["Base.Hat_PeakedCapArmy"] = true },
    bannedWords = { "PeakedCapArmy", "PeakedCapMilitary" },
    hatSwap = { military = "Base.Hat_BeretArmy", special = "Base.Hat_BeretArmy", remnant = "",
        police = "Base.Hat_BaseballCap_Police" },
    skinWeights = { 26, 24, 20, 16, 14 },
    keepAuthored = 0.25,
    remnantWords = { "remnant", "deserter", "holdout", "militia" },
    groupBloc = { special = "special", swat = "police" },
    blocAlias = { elite = "special", military = "military", law = "police" },
    groomByFaction = {},
    groom = {
        military = { chance = 0.10, allowed = { Moustache = true }, styles = { { "Moustache", 1 } } },
        police = { chance = 0.30, allowed = { Moustache = true }, styles = { { "Moustache", 1 } } },
        special = { chance = 0.55, styles = { { "Full", 3 }, { "BeardOnly", 3 }, { "Goatee", 2 }, { "Chops", 1 },
            { "Moustache", 1 } } },
        remnant = { chance = 0.60, styles = { { "BeardOnly", 4 }, { "LongScruffy", 3 }, { "Full", 2 }, { "Chops", 2 },
            { "Goatee", 1 }, { "Moustache", 1 } } },
    },
    trimToMoustache = 0.35,
    blocTints = {
        military = { "0.34,0.37,0.22", "0.42,0.40,0.28", "0.24,0.27,0.18", "0.14,0.14,0.15" },
        special = { "0.14,0.14,0.15", "0.22,0.24,0.20", "0.30,0.30,0.31" },
        police = { "0.16,0.20,0.34", "0.12,0.14,0.22", "0.14,0.14,0.15", "0.36,0.38,0.42" },
        remnant = { "0.34,0.37,0.22", "0.40,0.32,0.22", "0.30,0.30,0.28", "0.46,0.42,0.30" },
        raider = { "0.46,0.12,0.12", "0.14,0.14,0.15", "0.36,0.25,0.16", "0.30,0.30,0.31" },
        gang = { "0.62,0.20,0.20", "0.20,0.30,0.58", "0.14,0.14,0.15" },
        club = { "0.14,0.14,0.15", "0.36,0.25,0.16", "0.52,0.52,0.53" },
        crime = { "0.14,0.14,0.15", "0.30,0.30,0.31", "0.40,0.14,0.18" },
        rescue = { "0.70,0.16,0.12", "0.80,0.66,0.16", "0.16,0.20,0.34" },
        prison = { "0.82,0.42,0.12", "0.62,0.62,0.60" },
    },
}

function Looks.on(row)
    local experiments = ProjectALife.Experiments
    if type(experiments) ~= "table" or type(experiments.enabled) ~= "function" then return true end
    return experiments.enabled(row) == true
end

function Looks.unit(plan, purpose)
    return ProjectALife.Appearance.unit(tostring(plan.appearanceSeed or plan.actorUid or ""), purpose)
end

function Looks.modeOf(profile, actor)
    local appearance = ProjectALife.Appearance
    if type(appearance) ~= "table" or type(appearance.modeFor) ~= "function" or type(actor) ~= "table" then return nil end
    return appearance.modeFor(profile, actor)
end

function Looks.stock(profile)
    if profile.shippedProgression == true then return true end
    local id = tostring(profile.id or "")
    return string.sub(id, 1, 9) == "alife_tw_"
end

function Looks.lookBloc(profile)
    local general = type(profile.general) == "table" and profile.general or {}
    local factionId = tostring(general.faction or "")
    local known = Looks.blocCache[factionId]
    if known ~= nil then return known or nil, Looks.blocCache[factionId .. "|raw"] end
    local settings = Looks.settings
    local raw = "civilian"
    local progression = ProjectALife.LoadoutProgression
    if progression ~= nil and type(progression.classify) == "function" then
        local ok, _, found = pcall(progression.classify, profile)
        if ok and type(found) == "string" then raw = found end
    end
    local bloc = settings.groomByFaction[factionId]
    if bloc == nil then
        local lower = string.lower(factionId)
        for _, word in ipairs(settings.remnantWords) do
            if string.find(lower, word, 1, true) then bloc = "remnant" break end
        end
    end
    if bloc == nil then
        local data = ProjectALife.MilOutfitData
        local group = type(data) == "table" and type(data.factionGroup) == "table" and data.factionGroup[factionId] or nil
        if group ~= nil then bloc = settings.groupBloc[group] end
    end
    if bloc == nil then bloc = settings.blocAlias[raw] end
    if factionId ~= "" then
        Looks.blocCache[factionId] = bloc or false
        Looks.blocCache[factionId .. "|raw"] = raw
    end
    return bloc, raw
end

function Looks.skinPass(plan, profile, actor)
    if type(plan) ~= "table" or type(profile) ~= "table" or not Looks.on("looks_skin_mix") then return plan end
    local general = type(profile.general) == "table" and profile.general or {}
    if general.toneFixed == true or general.lookFixed == true then return plan end
    local mode = Looks.modeOf(profile, actor)
    if mode ~= "varied" and mode ~= "fixed" then return plan end
    local authored = math.floor(tonumber(general.skin) or 0)
    local stock = Looks.stock(profile)
    if not stock and authored ~= 0 then return plan end
    if stock and mode ~= "varied" then return plan end
    if stock and Looks.unit(plan, "skinkeep") < Looks.settings.keepAuthored then return plan end
    local weights, total = Looks.settings.skinWeights, 0
    for _, weight in ipairs(weights) do total = total + weight end
    if total <= 0 then return plan end
    local needle, tone = Looks.unit(plan, "skinmix") * total, #weights - 1
    for index, weight in ipairs(weights) do
        needle = needle - weight
        if needle < 0 then tone = index - 1 break end
    end
    tone = math.max(0, math.min(4, tone))
    plan.skin, plan.skinMixed = tone, true
    local hydrator = ProjectALife.ProfileHydrator
    if hydrator ~= nil and type(hydrator.humanSkinTexture) == "function" then
        plan.skinTexture = hydrator.humanSkinTexture(plan.female == true, tone)
    end
    Looks.counters.skinMixed = Looks.counters.skinMixed + 1
    return plan
end

function Looks.banned(itemType)
    local key = tostring(itemType or "")
    if Looks.settings.bannedHats[key] == true then return true end
    for _, word in ipairs(Looks.settings.bannedWords) do
        if string.find(key, word, 1, true) then return true end
    end
    return false
end

function Looks.swapHats(plan, bloc)
    if type(plan.clothing) ~= "table" then return plan end
    local swap = Looks.settings.hatSwap[bloc or ""] or ""
    local hydrator = ProjectALife.ProfileHydrator
    if swap ~= "" and hydrator ~= nil and type(hydrator.itemKnown) == "function" and hydrator.itemKnown(swap) ~= true then
        swap = ""
    end
    for _, entry in ipairs(plan.clothing) do
        if type(entry) == "table" and entry.itemType == swap then swap = "" end
    end
    local kept = {}
    for _, entry in ipairs(plan.clothing) do
        local itemType = type(entry) == "table" and entry.itemType or entry
        if Looks.banned(itemType) then
            if swap ~= "" then
                if type(entry) == "table" then
                    entry.itemType, entry.tint = swap, nil
                else
                    entry = swap
                end
                kept[#kept + 1] = entry
                swap = ""
                Looks.counters.hatsSwapped = Looks.counters.hatsSwapped + 1
            else
                Looks.counters.hatsDropped = Looks.counters.hatsDropped + 1
            end
        else
            kept[#kept + 1] = entry
        end
    end
    plan.clothing = kept
    return plan
end

function Looks.pick(styles, unit)
    local total = 0
    for _, row in ipairs(styles) do total = total + row[2] end
    local needle, last = unit * total, ""
    for _, row in ipairs(styles) do
        last = row[1]
        needle = needle - row[2]
        if needle < 0 then return row[1] end
    end
    return last
end

function Looks.groom(plan, profile, bloc)
    if plan.female == true then return plan end
    local general = type(profile.general) == "table" and profile.general or {}
    if general.lookFixed == true then return plan end
    local rule = Looks.settings.groom[bloc or ""]
    if rule == nil then return plan end
    local before = tostring(plan.beardStyle or "")
    local after = before
    if Looks.stock(profile) and plan.lookMode == "varied" then
        after = ""
        if Looks.unit(plan, "groom") < rule.chance then after = Looks.pick(rule.styles, Looks.unit(plan, "groomstyle")) end
    elseif before ~= "" and rule.allowed ~= nil and rule.allowed[before] ~= true then
        after = ""
        if rule.allowed.Moustache == true and Looks.unit(plan, "groomtrim") < Looks.settings.trimToMoustache then
            after = "Moustache"
        end
    end
    if after ~= before then
        plan.beardStyle = after
        if after ~= "" and tostring(plan.beardColor or "") == "" then plan.beardColor = plan.hairColor or "" end
        Looks.counters.groomed = Looks.counters.groomed + 1
    end
    plan.groomBloc = bloc
    return plan
end

function Looks.tint(plan, profile, bloc, raw)
    if type(plan.clothing) ~= "table" or not Looks.stock(profile) then return plan end
    local palette = Looks.settings.blocTints[bloc or ""] or Looks.settings.blocTints[raw or ""]
    local data = ProjectALife.AppearanceData
    if palette == nil or #palette == 0 or type(data) ~= "table" or type(data.tintable) ~= "table" then return plan end
    for _, entry in ipairs(plan.clothing) do
        if type(entry) == "table" and (entry.tint == nil or entry.tint == "") and data.tintable[tostring(entry.itemType)] == true then
            local index = math.floor(Looks.unit(plan, tostring(entry.slot) .. ":" .. tostring(entry.itemType) .. "|bloc") * #palette) + 1
            entry.tint = palette[math.min(#palette, index)]
            Looks.counters.tinted = Looks.counters.tinted + 1
        end
    end
    return plan
end

-- row creator_clothes_kept2: hides a Creator authored outfit from the peaked cap rule (restored right after)
function Looks.holdAuthored(plan)
    if plan.creatorKept ~= true or type(plan.clothing) ~= "table" then return nil end
    local hydrator = ProjectALife.ProfileHydrator
    for _, entry in ipairs(plan.clothing) do
        local itemType = type(entry) == "table" and entry.itemType or entry
        if Looks.banned(itemType) then
            Looks.counters.hatsKept = (Looks.counters.hatsKept or 0) + 1
            if hydrator ~= nil and type(hydrator.keptNote) == "function" then
                hydrator.keptNote(plan, "slot=" .. tostring(type(entry) == "table" and entry.slot or "?") .. " "
                    .. tostring(itemType) .. " kept, peaked cap rule skipped")
            end
        end
    end
    local held = plan.clothing
    plan.clothing = nil
    return held
end

function Looks.finalPass(plan, profile, actor)
    if type(plan) ~= "table" or type(profile) ~= "table" then return plan end
    local bloc, raw = Looks.lookBloc(profile)
    local held = Looks.holdAuthored(plan)
    if Looks.on("looks_no_peaked_cap") then Looks.swapHats(plan, bloc) end
    if held ~= nil then plan.clothing = held end
    if Looks.on("looks_grooming") then
        Looks.groom(plan, profile, bloc)
        Looks.tint(plan, profile, bloc, raw)
    end
    return plan
end

function Looks.qaLine()
    local c = Looks.counters
    return "[ALIFE-QA] FactionLooks: hatsSwapped=" .. c.hatsSwapped .. " hatsDropped=" .. c.hatsDropped
        .. " groomed=" .. c.groomed .. " skinMixed=" .. c.skinMixed .. " tinted=" .. c.tinted
end

return Looks
