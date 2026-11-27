-- Tiny dependency-free test runner. Run from the repo root:
--   luajit tests/run.lua
local function assert_eq(actual, expected, message)
    if actual ~= expected then
        local detail = (message or "assert_eq failed")
            .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual)
        error(detail, 2)
    end
end

-- Load the addon files the way WoW does: each chunk receives
-- ("MehloBags", sharedNs) and hangs its API on the shared table.
local function loadAddon()
    local ns = {}
    local dataChunk = loadfile("MehloBags/Data.lua")
    assert(dataChunk, "cannot load MehloBags/Data.lua")
    dataChunk("MehloBags", ns)
    assert(type(ns.Data) == "table", "Data.lua did not define ns.Data")

    -- Stub the globals Scan.lua touches at load time so its event wiring
    -- runs under the test runner. Enum is nil so literal bag IDs are used.
    local calls = { events = {}, scripts = {} }
    _G.CreateFrame = function()
        return {
            RegisterEvent = function(_, event)
                calls.events[#calls.events + 1] = event
            end,
            SetScript = function(_, script, handler)
                calls.scripts[script] = handler
            end,
        }
    end
    _G.Enum = nil
    local scanChunk = loadfile("MehloBags/Scan.lua")
    assert(scanChunk, "cannot load MehloBags/Scan.lua")
    scanChunk("MehloBags", ns)
    assert(type(ns.Scan) == "table", "Scan.lua did not define ns.Scan")
    assert(#calls.events > 0, "Scan.lua registered no events")
    assert(calls.scripts.OnEvent, "Scan.lua did not set an OnEvent handler")
    -- Tests fire the scanner's own event handler through this.
    ns.scanWiring = calls
    return ns
end

local function listTestFiles(dir)
    local files = {}
    local handle = io.popen("ls " .. dir)
    assert(handle, "cannot list " .. dir)
    for name in handle:lines() do
        if string.find(name, "_test%.lua$", 1, false) then
            files[#files + 1] = dir .. "/" .. name
        end
    end
    handle:close()
    table.sort(files)
    return files
end

local ns = loadAddon()
local passed = 0
local failed = 0

local files = listTestFiles("tests")
assert(#files > 0, "no tests/*_test.lua files found")

for _, file in ipairs(files) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    local ok, suite = pcall(chunk, ns)
    if not ok or type(suite) ~= "table" then
        failed = failed + 1
        print("FAIL " .. file .. ": " .. tostring(suite))
    else
        local names = {}
        for name in pairs(suite) do
            names[#names + 1] = name
        end
        table.sort(names)
        for _, name in ipairs(names) do
            local ran, err = pcall(suite[name], ns, assert_eq)
            if ran then
                passed = passed + 1
            else
                failed = failed + 1
                print("FAIL " .. name .. ": " .. tostring(err))
            end
        end
    end
end

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then
    os.exit(1)
end
