require "ProjectALife/Core/ALifeFeatures"

ProjectALife = ProjectALife or {}

local Access = {
    settings = {
        stuckMs = 90000,
        gapMs = 30000,
    },
    blocks = {},
    metrics = { clamped = 0, reordered = 0, lastExit = 0, broke = 0 },
}
ProjectALife.OutpostAccess = Access

function Access.on()
    local features = ProjectALife.Features
    return features ~= nil and features.on("OutpostCrewAccess") == true
end

function Access.reset()
    Access.blocks = {}
    Access.metrics = { clamped = 0, reordered = 0, lastExit = 0, broke = 0 }
end

function Access.minStandoff(side)
    if side == "S" or side == "E" then return 3 end
    return 2
end

function Access.standoff(side, wanted)
    wanted = math.max(1, math.floor(tonumber(wanted) or 1))
    if not Access.on() then return wanted end
    local least = Access.minStandoff(side)
    if wanted >= least then return wanted end
    Access.metrics.clamped = Access.metrics.clamped + 1
    return least
end

function Access.isBarricadeOp(op)
    return type(op) == "table" and (op.op == "barricade_door" or op.op == "barricade_window")
end

function Access.reorder(ops)
    if not Access.on() or type(ops) ~= "table" then return ops end
    local rest, sealing = {}, {}
    for _, op in ipairs(ops) do
        if Access.isBarricadeOp(op) then sealing[#sealing + 1] = op else rest[#rest + 1] = op end
    end
    if #sealing == 0 then return ops end
    for _, op in ipairs(sealing) do rest[#rest + 1] = op end
    Access.metrics.reordered = Access.metrics.reordered + #sealing
    for index, op in ipairs(rest) do ops[index] = op end
    return ops
end

function Access.openDoors(openings)
    local count = 0
    for _, opening in ipairs(type(openings) == "table" and openings or {}) do
        if opening.kind == "door" and opening.barricaded ~= true then count = count + 1 end
    end
    return count
end

function Access.lastExit(openings, opening)
    if not Access.on() or type(opening) ~= "table" or opening.kind ~= "door" then return false end
    if opening.barricaded == true then return false end
    if Access.openDoors(openings) > 1 then return false end
    Access.metrics.lastExit = Access.metrics.lastExit + 1
    return true
end

function Access.noteBlock(uid, now)
    if not Access.on() or uid == nil then return false end
    local key = tostring(uid)
    local row = Access.blocks[key]
    if row == nil or now - row.last > Access.settings.gapMs then
        Access.blocks[key] = { first = now, last = now }
        return false
    end
    row.last = now
    if now - row.first < Access.settings.stuckMs then return false end
    Access.blocks[key] = nil
    return true
end

function Access.release(uid)
    if uid ~= nil then Access.blocks[tostring(uid)] = nil end
end

return Access
