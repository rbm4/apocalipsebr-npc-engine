ProjectALife = ProjectALife or {}
if ProjectALife.SafeCall ~= nil then return ProjectALife.SafeCall end

local Safe = {
    settings = { logEveryMs = 30000, maxKeys = 300, overflowKey = "other" },
    rows = {},
    last = {},
    keys = 0,
    metrics = { caught = 0, logged = 0, suppressed = 0 },
    adapters = {},
}
ProjectALife.SafeCall = Safe

function Safe.now()
    if type(Safe.adapters.now) == "function" then return Safe.adapters.now() end
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

function Safe.print(line)
    if type(Safe.adapters.print) == "function" then return Safe.adapters.print(line) end
    if type(print) == "function" then print(line) end
end

function Safe.on(row)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" then return true end
    if type(lab.memoEnabled) == "function" then return lab.memoEnabled(row or "mp_callback_guard") end
    return lab.enabled(row or "mp_callback_guard") == true
end

function Safe.slot(key)
    key = tostring(key)
    local row = Safe.last[key]
    if row ~= nil then return row end
    if Safe.keys >= Safe.settings.maxKeys then
        key = Safe.settings.overflowKey
        row = Safe.last[key]
        if row ~= nil then return row end
    end
    row = { at = nil, hidden = 0, key = key }
    Safe.last[key] = row
    Safe.keys = Safe.keys + 1
    return row
end

-- true when a line for this key may be printed now (one per logEveryMs per key)
function Safe.allow(key, now)
    local row = Safe.slot(key)
    now = now or Safe.now()
    if row.at ~= nil and now - row.at < Safe.settings.logEveryMs and now >= row.at then
        row.hidden = row.hidden + 1
        Safe.metrics.suppressed = Safe.metrics.suppressed + 1
        return false
    end
    row.at = now
    return true
end

function Safe.report(key, err)
    Safe.metrics.caught = Safe.metrics.caught + 1
    if not Safe.allow(key) then return false end
    local row = Safe.slot(key)
    local more = row.hidden > 0 and (" (+" .. row.hidden .. " more since the last line)") or ""
    row.hidden = 0
    Safe.metrics.logged = Safe.metrics.logged + 1
    Safe.print("[ALIFE-SAFE] " .. tostring(key) .. " failed: " .. tostring(err) .. more)
    return true
end

function Safe.call(key, fn, ...)
    if type(fn) ~= "function" then return false, "not_a_function" end
    if not Safe.on() then return true, fn(...) end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return true, a, b, c end
    Safe.report(key, a)
    return false, a
end

function Safe.wrap(key, fn)
    if type(fn) ~= "function" then return fn end
    return function(...)
        if not Safe.on() then return fn(...) end
        local ok, a, b = pcall(fn, ...)
        if ok then return a, b end
        Safe.report(key, a)
    end
end

function Safe.qaLine()
    local m = Safe.metrics
    return "[ALIFE-QA] SafeCall: row=" .. tostring(Safe.on()) .. " caught=" .. m.caught .. " logged=" .. m.logged
        .. " suppressed=" .. m.suppressed .. " keys=" .. Safe.keys
end

return Safe
