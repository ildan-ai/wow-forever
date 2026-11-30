-- Test-only helper that fakes the client globals Secure.lua talks to: the
-- secure host lives on real frames, so tests run the module against fake
-- frames and a call log instead of the client. Loaded with
-- `local fakes = loadfile("tests/secure_fakes.lua")()`; the chunk returns
-- the run table, not a test suite.

-- One fake frame: a plain table with the identity fields and only the
-- methods the real code is allowed to call. Anything else stays nil, so a
-- forbidden call shows up as "attempt to call a nil value".
local function fakeFrame(env, kind, parent, template)
    local frame = { kind = kind, parent = parent, template = template,
        id = nil, level = 5 }
    local names = {
        "SetID", "GetID", "SetAllPoints", "Show", "Hide",
        "ClearAllPoints", "SetPoint", "SetShown", "SetFrameLevel",
    }
    for _, name in ipairs(names) do
        frame[name] = function(self, ...)
            if name == "SetID" then
                self.id = (...)
            elseif name == "SetFrameLevel" then
                self.level = (...)
            end
            env.log[#env.log + 1] = { name = name, frame = self, args = { ... } }
        end
    end
    -- Unlogged accessor: reads back the stored frame level without
    -- touching the call log.
    frame.GetFrameLevel = function(self)
        return self.level
    end
    return setmetatable(frame, { __index = function() return nil end })
end

-- run(body): install the fakes, call body(env), and always put every
-- touched global back, even when body errors (the error is rethrown after
-- the restore).
local function run(body)
    local env = { log = {}, combat = false }
    local touched, original, seen = {}, {}, {}

    function env.clear()
        for index = #env.log, 1, -1 do
            env.log[index] = nil
        end
    end

    function env.calls(name)
        local found = {}
        for _, record in ipairs(env.log) do
            if record.name == name then
                found[#found + 1] = record
            end
        end
        return found
    end

    -- Set a global and remember its previous value once, however often
    -- the same key is set.
    function env.set(name, value)
        if not seen[name] then
            seen[name] = true
            touched[#touched + 1] = name
            original[name] = _G[name]
        end
        _G[name] = value
    end

    env.set("CreateFrame", function(kind, name, parent, template)
        env.log[#env.log + 1] = { name = "CreateFrame", frame = nil,
            args = { kind, name, parent, template } }
        return fakeFrame(env, kind, parent, template)
    end)
    env.set("InCombatLockdown", function()
        return env.combat
    end)

    -- A fresh module per run, so no state leaks between tests.
    local fresh = {}
    loadfile("MehloBags/Secure.lua")("MehloBags", fresh)
    env.secure = fresh.Secure

    local ok, err = pcall(body, env)

    -- Restore in reverse install order. nil must be written back too:
    -- pairs skips nil values, so a global that was nil before the test
    -- has to end up nil again, not merely absent from the saved table.
    for index = #touched, 1, -1 do
        _G[touched[index]] = original[touched[index]]
    end

    if not ok then
        error(err, 0)
    end
end

return { run = run }
