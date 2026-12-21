local function readAll(path)
    local handle = io.open(path, "r")
    assert(handle, "cannot open " .. path)
    local text = handle:read("a")
    handle:close()
    return text
end

local function listLuaFiles(dir)
    local names = {}
    local handle = io.popen("ls " .. dir)
    assert(handle, "cannot list " .. dir)
    for name in handle:lines() do
        if string.sub(name, -4) == ".lua" then
            names[#names + 1] = name
        end
    end
    handle:close()
    table.sort(names)
    return names
end

local function tocListedFiles(tocText)
    local listed = {}
    for line in tocText:gmatch("[^\r\n]+") do
        local entry = line:match("^%s*(.-)%s*$")
        if entry ~= ""
            and not string.find(entry, "^#")
            and string.sub(entry, -4) == ".lua" then
            listed[#listed + 1] = entry
        end
    end
    return listed
end

return {
    toc_lists_every_lua_file_exactly_once = function(_, assert_eq)
        local toc = readAll("MehloFishing/MehloFishing.toc")
        local listed = tocListedFiles(toc)
        local files = listLuaFiles("MehloFishing")
        local counts = {}
        for _, name in ipairs(listed) do
            counts[name] = (counts[name] or 0) + 1
        end
        -- Every .lua file on disk is listed exactly once, nothing extra.
        assert_eq(#files, #listed)
        for _, name in ipairs(files) do
            assert_eq(counts[name], 1)
        end
        for _, name in ipairs(listed) do
            local found = false
            for _, file in ipairs(files) do
                if file == name then
                    found = true
                    break
                end
            end
            assert_eq(found, true)
        end
    end,

    toc_has_saved_variables_line = function(_, assert_eq)
        local toc = readAll("MehloFishing/MehloFishing.toc")
        assert_eq(string.find(toc, "## SavedVariables: MehloFishingDB", 1, true) ~= nil, true)
    end,

    toc_has_optional_deps_line = function(_, assert_eq)
        local toc = readAll("MehloFishing/MehloFishing.toc")
        assert_eq(string.find(toc, "## OptionalDeps: MehloMarket", 1, true) ~= nil, true)
    end,

    toc_declares_interface_16001 = function(_, assert_eq)
        local toc = readAll("MehloFishing/MehloFishing.toc")
        assert_eq(string.find(toc, "## Interface: 16001", 1, true) ~= nil, true)
    end,

    toc_lists_only_files_that_exist = function(_, assert_eq)
        local toc = readAll("MehloFishing/MehloFishing.toc")
        local listed = tocListedFiles(toc)
        for _, name in ipairs(listed) do
            -- A listed file that is not on disk would make io.open return nil.
            local handle = io.open("MehloFishing/" .. name, "r")
            if handle then
                handle:close()
            else
                assert_eq("missing from disk", "present")
            end
        end
    end,

    bindings_defines_click_keybinding = function(_, assert_eq)
        local xml = readAll("MehloFishing/Bindings.xml")
        assert_eq(string.find(xml, 'name="CLICK MehloFishingKey:LeftButton"', 1, true) ~= nil, true)
    end,

    bindings_binding_header_is_mehlofishing = function(_, assert_eq)
        local xml = readAll("MehloFishing/Bindings.xml")
        assert_eq(string.find(xml, 'header="MEHLOFISHING"', 1, true) ~= nil, true)
    end,
}
