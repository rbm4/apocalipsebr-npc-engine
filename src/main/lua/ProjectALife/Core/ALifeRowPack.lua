ProjectALife = ProjectALife or {}

-- flat row lists <-> strings for ModData; every string stays under 8000 chars (D23)
-- packed = { v = 1, n = rows, keys = "k1,k2", d = { dictionary chunk, ... }, [1] = row chunk, ... }
-- row line: per field key code + tag, then "\n". Tags: s<len>:text, d<index>; (dictionary string),
-- n<number>; and r<delta>; (integer relative to the last value of the same key), t, f
local RowPack = {
    VERSION = 1,
    chunkMax = 7900,
    dictMin = 4,
    dictMax = 200,
    codes = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
    metrics = { packed = 0, unpacked = 0, refused = 0, broken = 0 },
}
ProjectALife.RowPack = RowPack

-- exact number text; nil when it would not read back equal
function RowPack.numberText(v)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
    local text = tostring(v)
    if tonumber(text) ~= v or string.find(text, ";", 1, true) ~= nil then return nil end
    return text
end

function RowPack.isInteger(v)
    return type(v) == "number" and v == math.floor(v) and v > -1000000000 and v < 1000000000
end

function RowPack.isPacked(packed)
    return type(packed) == "table" and tonumber(packed.v) == RowPack.VERSION and type(packed.keys) == "string"
end

function RowPack.refuse(why)
    RowPack.metrics.refused = RowPack.metrics.refused + 1
    return nil, why
end

-- pass 1: keys, value checks and repeated strings; nil + reason when a row is not flat
function RowPack.survey(rows)
    local codes, keys, codeOf, seen = RowPack.codes, {}, {}, {}
    for index = 1, #rows do
        local row = rows[index]
        if type(row) ~= "table" then return RowPack.refuse("row_not_table") end
        for key, value in pairs(row) do
            if type(key) ~= "string" or string.find(key, "^[%a_][%w_]*$") == nil then return RowPack.refuse("bad_key") end
            if codeOf[key] == nil then
                if #keys >= string.len(codes) then return RowPack.refuse("too_many_keys") end
                keys[#keys + 1] = key
                codeOf[key] = string.sub(codes, #keys, #keys)
            end
            local kind = type(value)
            if kind == "number" then
                if RowPack.numberText(value) == nil then return RowPack.refuse("bad_value") end
            elseif kind == "string" then
                local length = string.len(value)
                if length >= RowPack.dictMin and length <= RowPack.dictMax and string.find(value, "\n", 1, true) == nil then
                    seen[value] = (seen[value] or 0) + 1
                end
            elseif kind ~= "boolean" then
                return RowPack.refuse("bad_value")
            end
        end
    end
    return { keys = keys, codeOf = codeOf, seen = seen }
end

-- strings in a list of "\n"-ended chunks
function RowPack.lines(list)
    local chunks, parts, size = {}, {}, 0
    for _, text in ipairs(list) do
        local length = string.len(text)
        if size + length > RowPack.chunkMax and #parts > 0 then
            chunks[#chunks + 1] = table.concat(parts)
            parts, size = {}, 0
        end
        parts[#parts + 1] = text
        size = size + length
    end
    if #parts > 0 then chunks[#chunks + 1] = table.concat(parts) end
    return chunks
end

function RowPack.pack(rows)
    if type(rows) ~= "table" then return nil, "not_table" end
    local survey, why = RowPack.survey(rows)
    if survey == nil then return nil, why end
    local codeOf, seen, dict, dictLines, last, lines = survey.codeOf, survey.seen, {}, {}, {}, {}
    for index = 1, #rows do
        local line = {}
        for key, value in pairs(rows[index]) do
            local code, kind, text = codeOf[key], type(value), nil
            if kind == "string" then
                if (seen[value] or 0) >= 2 then
                    local at = dict[value]
                    if at == nil then
                        dictLines[#dictLines + 1] = value .. "\n"
                        at = #dictLines
                        dict[value] = at
                    end
                    text = "d" .. tostring(at) .. ";"
                else
                    text = "s" .. tostring(string.len(value)) .. ":" .. value
                end
            elseif kind == "number" then
                text = "n" .. RowPack.numberText(value) .. ";"
                local before = last[key]
                if RowPack.isInteger(value) and RowPack.isInteger(before) then
                    local step = RowPack.numberText(value - before)
                    if step ~= nil and string.len(step) + 2 < string.len(text) then text = "r" .. step .. ";" end
                end
                last[key] = value
            elseif value then
                text = "t"
            else
                text = "f"
            end
            line[#line + 1] = code .. text
        end
        local text = table.concat(line) .. "\n"
        if string.len(text) > RowPack.chunkMax then return RowPack.refuse("row_too_long") end
        lines[index] = text
    end
    local packed = { v = RowPack.VERSION, n = #rows, keys = table.concat(survey.keys, ","), d = RowPack.lines(dictLines) }
    local chunks = RowPack.lines(lines)
    for index = 1, #chunks do packed[index] = chunks[index] end
    RowPack.metrics.packed = RowPack.metrics.packed + 1
    return packed
end

-- rows of one chunk appended to out; nil + reason on a damaged chunk
function RowPack.readChunk(text, ctx, out)
    local keyOf, dict, last = ctx.keyOf, ctx.dict, ctx.last
    local pos, stop, row = 1, string.len(text), {}
    if stop > 0 and string.sub(text, stop, stop) ~= "\n" then return nil, "row_unterminated" end
    while pos <= stop do
        local code = string.sub(text, pos, pos)
        if code == "\n" then
            out[#out + 1] = row
            row = {}
            pos = pos + 1
        else
            local key = keyOf[code]
            if key == nil then return nil, "bad_code" end
            local tag = string.sub(text, pos + 1, pos + 1)
            if tag == "t" or tag == "f" then
                row[key] = tag == "t"
                pos = pos + 2
            elseif tag == "s" then
                local colon = string.find(text, ":", pos + 2, true)
                local length = colon ~= nil and tonumber(string.sub(text, pos + 2, colon - 1)) or nil
                if length == nil or length < 0 or colon + length > stop then return nil, "bad_string" end
                row[key] = string.sub(text, colon + 1, colon + length)
                pos = colon + length + 1
            else
                local semi = string.find(text, ";", pos + 2, true)
                local value = semi ~= nil and tonumber(string.sub(text, pos + 2, semi - 1)) or nil
                if value == nil then return nil, "bad_number" end
                if tag == "d" then
                    value = dict[value]
                    if value == nil then return nil, "bad_dict" end
                elseif tag == "r" then
                    if last[key] == nil then return nil, "bad_relative" end
                    value = last[key] + value
                    last[key] = value
                elseif tag == "n" then
                    last[key] = value
                else
                    return nil, "bad_tag"
                end
                row[key] = value
                pos = semi + 1
            end
        end
    end
    return out
end

function RowPack.unpack(packed)
    if not RowPack.isPacked(packed) then return nil, "not_packed" end
    local codes, keyOf, count = RowPack.codes, {}, 0
    for key in string.gmatch(packed.keys, "[^,]+") do
        count = count + 1
        keyOf[string.sub(codes, count, count)] = key
    end
    local dict = {}
    if type(packed.d) == "table" then
        for _, chunk in ipairs(packed.d) do
            if type(chunk) ~= "string" then return nil, "bad_dict" end
            for value in string.gmatch(chunk, "([^\n]*)\n") do dict[#dict + 1] = value end
        end
    end
    local ctx, rows, index = { keyOf = keyOf, dict = dict, last = {} }, {}, 1
    while type(packed[index]) == "string" do
        local ok, why = RowPack.readChunk(packed[index], ctx, rows)
        if ok == nil then
            RowPack.metrics.broken = RowPack.metrics.broken + 1
            return nil, why
        end
        index = index + 1
    end
    if #rows ~= tonumber(packed.n) then
        RowPack.metrics.broken = RowPack.metrics.broken + 1
        return nil, "count_mismatch"
    end
    RowPack.metrics.unpacked = RowPack.metrics.unpacked + 1
    return rows
end

-- rows held by a list plus a packed set, without opening it
function RowPack.countOf(list, packed)
    local count = type(list) == "table" and #list or 0
    if type(packed) == "table" then count = count + (tonumber(packed.n) or 0) end
    return count
end

-- shell state: carried items may sit in carriedPacked; opened in place on read
function RowPack.openCarried(state)
    if type(state) ~= "table" then return nil end
    local packed = state.carriedPacked
    if packed ~= nil then
        local rows = RowPack.unpack(packed)
        if rows == nil then
            state.carriedBroken, state.carriedPacked = packed, nil
        else
            for _, row in ipairs(type(state.carried) == "table" and state.carried or {}) do rows[#rows + 1] = row end
            state.carried, state.carriedPacked = rows, nil
        end
    end
    return type(state.carried) == "table" and state.carried or nil
end

-- one chunk or nothing: a carried list that does not pack stays as tables
function RowPack.closeCarried(state)
    if type(state) ~= "table" or state.carriedPacked ~= nil or type(state.carried) ~= "table" or #state.carried == 0 then
        return false
    end
    local packed = RowPack.pack(state.carried)
    if packed == nil or type(packed[2]) == "string" then return false end
    state.carriedPacked, state.carried = packed, nil
    return true
end

return RowPack
