require "ProjectALife/Core/ALifeExperiments"

ProjectALife = ProjectALife or {}

if ProjectALife.BodyKind ~= nil then return ProjectALife.BodyKind end

local BodyKind = {
    stamp = nil,
    rows = {},
    uses = 0,
    limit = 1024,
    on = true,
    reuse = true,
    hits = 0,
    reads = 0,
}
ProjectALife.BodyKind = BodyKind

function BodyKind.refreshSwitch()
    local lab = ProjectALife.Experiments
    BodyKind.on = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perf5_body_memo")
    BodyKind.reuse = lab == nil or type(lab.enabled) ~= "function" or lab.enabled("perff_bodykind_reuse")
end

function BodyKind.begin(stamp)
    if BodyKind.stamp ~= stamp then
        if BodyKind.reuse == true and BodyKind.on == true then
            local rows = BodyKind.rows
            if BodyKind.uses > 0 then
                for key in pairs(rows) do rows[key] = nil end
            end
            BodyKind.stamp, BodyKind.uses = stamp, 0
            return
        end
        BodyKind.stamp, BodyKind.rows, BodyKind.uses = stamp, {}, 0
    end
end

function BodyKind.read(body)
    if body == nil or type(body.getModData) ~= "function" then return nil end
    local has = body.hasModData
    if has ~= nil and has(body) ~= true then return nil end
    local data = body:getModData()
    if type(data) ~= "table" then return nil end
    return data
end

function BodyKind.fetch(body, trustAbsent)
    if body == nil then return nil end
    if BodyKind.on ~= true or BodyKind.stamp == nil then return BodyKind.read(body) end
    local rows = BodyKind.rows
    BodyKind.uses = BodyKind.uses + 1
    if BodyKind.uses > BodyKind.limit then
        rows = {}
        BodyKind.rows, BodyKind.uses = rows, 1
    end
    local known = rows[body]
    if known ~= nil then
        BodyKind.hits = BodyKind.hits + 1
        if known ~= false then return known end
        if trustAbsent then return nil end
        local fresh = BodyKind.read(body)
        if fresh ~= nil then rows[body] = fresh end
        return fresh
    end
    BodyKind.reads = BodyKind.reads + 1
    local data = BodyKind.read(body)
    rows[body] = data or false
    return data
end

function BodyKind.data(body)
    return BodyKind.fetch(body, false)
end

function BodyKind.forget(body)
    if body == nil then return end
    BodyKind.rows[body] = nil
    local horde = ProjectALife.HordeRelations
    if horde ~= nil and type(horde.rk) == "table" and type(horde.rk.prev) == "table" then horde.rk.prev[body] = nil end
end

function BodyKind.marked(body)
    local data = BodyKind.fetch(body, true)
    return data ~= nil and (data.ProjectALifeOwned == true or data.ProjectALifeActor == true)
end

function BodyKind.owned(body)
    local data = BodyKind.fetch(body, true)
    return data ~= nil and data.ProjectALifeOwned == true
end

return BodyKind
