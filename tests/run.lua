-- Tiny dependency-free test runner. Run from the repo root:
--   luajit tests/run.lua
local function assert_eq(actual, expected, message)
    if actual ~= expected then
        local detail = (message or "assert_eq failed")
            .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual)
        error(detail, 2)
    end
end

-- Load the addon data layer the way WoW does: the chunk receives
-- ("AltInventory", sharedNs) and hangs its API on sharedNs.Data.
local function loadDataLayer()
    local chunk = loadfile("AltInventory/Data.lua")
    assert(chunk, "cannot load AltInventory/Data.lua")
    local ns = {}
    chunk("AltInventory", ns)
    assert(type(ns.Data) == "table", "Data.lua did not define ns.Data")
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

local ns = loadDataLayer()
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
