local tests = {}

local function listLua(dir)
    local handle = io.popen("ls " .. dir)
    local out = {}
    for line in handle:lines() do
        if line:match("%.lua$") then
            out[#out + 1] = line
        end
    end
    handle:close()
    return out
end

local function tocLines(path)
    local f = assert(io.open(path, "r"), "cannot open " .. path)
    local set = {}
    for line in f:lines() do
        local trimmed = line:match("^%s*(.-)%s*$")
        set[trimmed] = true
    end
    f:close()
    return set
end

local addons = { "MehloBags", "MehloGear", "MehloMarket", "MehloQuests", "MehloSkills", "MehloThanks" }
for _, name in ipairs(addons) do
    tests["toc_lists_every_file_" .. name] = function(ns, assert_eq)
        local listed = tocLines(name .. "/" .. name .. ".toc")
        for _, file in ipairs(listLua(name)) do
            assert_eq(listed[file] == true, true, name .. ".toc must list " .. file)
        end
    end
end

return tests