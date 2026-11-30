-- Test-only helper that round-trips a table through a SavedVariables-style
-- file: the addon's saved data only truly survives a login if it comes back
-- intact after the client writes it to disk and loads it again. Loaded by
-- tests with `local reload = loadfile("tests/bags_roundtrip.lua")()`, so the
-- chunk must return the reload function.

-- Every key is written the way the client writes them: ["string"] or
-- [number]. A key of any other type cannot be saved and is an error.
local function sortedKeys(tbl)
    local keys = {}
    for key in pairs(tbl) do
        local kind = type(key)
        if kind ~= "string" and kind ~= "number" then
            error("bags_roundtrip: cannot write a " .. kind .. " key", 0)
        end
        keys[#keys + 1] = key
    end
    -- Numbers before strings, each group in key order, so the same table
    -- always serializes to the same file.
    table.sort(keys, function(a, b)
        if type(a) ~= type(b) then
            return type(a) == "number"
        end
        return a < b
    end)
    return keys
end

-- One value as Lua source: %q for strings, %.17g for numbers (round trips
-- any double), true/false for booleans, nested tables recursively. Functions
-- and userdata cannot be saved and are skipped; nil never appears since
-- pairs does not yield it.
local function serializeValue(value)
    local kind = type(value)
    if kind == "string" then
        return string.format("%q", value)
    end
    if kind == "number" then
        return string.format("%.17g", value)
    end
    if kind == "boolean" then
        return tostring(value)
    end
    if kind == "table" then
        local parts = {}
        for _, key in ipairs(sortedKeys(value)) do
            parts[#parts + 1] = "[" .. serializeValue(key) .. "] = " .. serializeValue(value[key])
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return nil
end

local function reload(tbl)
    local source = "MehloBagsDB = " .. serializeValue(tbl) .. "\n"

    local path = os.tmpname()
    local file = assert(io.open(path, "w"))
    file:write(source)
    file:close()

    local chunk = assert(loadfile(path), "bags_roundtrip: generated file did not compile")
    -- A fresh environment like a fresh session: the loaded chunk must not
    -- reach this test's globals.
    local env = {}
    setfenv(chunk, env)
    chunk()
    os.remove(path)

    return env.MehloBagsDB
end

return reload
