require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

local Resist = {
    data = {
        hardScale = 0.35,
        softScale = 0.75,
        getUpImmuneMs = 7000,
        hardKeys = { "guard", "police", "_pd", "sheriff", "ksp", "army", "trooper", "srt", "corrections", "cordon",
            "brigade", "vault", "armor_school", "infantry", "engineers", "training", "transport_detail", "_law_" },
    },
    metrics = { asked = 0, scaled = 0, immune = 0, getUps = 0 },
}
ProjectALife.ShoveResist = Resist

function Resist.on()
    local experiments = ProjectALife.Experiments
    return experiments ~= nil and type(experiments.enabled) == "function" and experiments.enabled("combat5_shove") == true
end

function Resist.hard(shell)
    local ok, data = pcall(shell.getModData, shell)
    if not ok or type(data) ~= "table" then return false end
    local cached = data.ProjectALifeShoveHard
    if cached ~= nil then return cached == true end
    local faction = string.lower(tostring(data.ProjectALifeFactionId or ""))
    local hard = false
    for _, key in ipairs(Resist.data.hardKeys) do
        if string.find(faction, key, 1, true) ~= nil then hard = true break end
    end
    if faction ~= "" then data.ProjectALifeShoveHard = hard end
    return hard
end

function Resist.noteGetUp(shell, now)
    if not Resist.on() then return end
    local ok, data = pcall(shell.getModData, shell)
    if ok and type(data) == "table" then
        data.ProjectALifeGetUpAtMs = now
        Resist.metrics.getUps = Resist.metrics.getUps + 1
    end
end

function Resist.immune(shell, now)
    if not Resist.on() then return false end
    local ok, data = pcall(shell.getModData, shell)
    local at = ok and type(data) == "table" and tonumber(data.ProjectALifeGetUpAtMs) or nil
    if at ~= nil and now >= at and now - at < Resist.data.getUpImmuneMs then
        Resist.metrics.immune = Resist.metrics.immune + 1
        return true
    end
    return false
end

function Resist.percent(shell, percent, now)
    if not Resist.on() then return percent end
    Resist.metrics.asked = Resist.metrics.asked + 1
    if Resist.immune(shell, now) then return 0 end
    local scale = Resist.hard(shell) and Resist.data.hardScale or Resist.data.softScale
    Resist.metrics.scaled = Resist.metrics.scaled + 1
    return percent * scale
end

function Resist.qaLine()
    local m = Resist.metrics
    return "[ALIFE-QA] ShoveResist: asked=" .. m.asked .. " scaled=" .. m.scaled .. " immune=" .. m.immune .. " getUps=" .. m.getUps
end

return Resist
