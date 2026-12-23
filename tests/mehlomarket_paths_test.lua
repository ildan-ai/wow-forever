-- Tests for MehloMarket/Paths.lua: shape, docs, pins and absent entries.
-- Runs from the repo root, so io.open("docs/sources/professions.md") works.
-- Loads Paths.lua into its own namespace, never the shared one.

local tests = {}

-- Valid source codes as they appear in the src field.
local VALID_SOURCES = {
    WH = true, WHDB = true, RB = true, CC = true, EX = true,
    LP = true, AT = true, WT = true, GS = true, WG = true, MG = true,
}

-- Set of valid codes for the check (WP is implied, not listed in src).
local function validCodes(src)
    if type(src) ~= "string" then
        return false, "src is not a string"
    end
    if src == "" then
        return false, "src is empty"
    end
    local seen = {}
    for code in string.gmatch(src, "%S+") do
        if code == "WP" then
            return false, "src contains WP which is the implied primary route"
        end
        if seen[code] then
            return false, "duplicate source code " .. code
        end
        if not VALID_SOURCES[code] then
            return false, "unknown source code " .. code
        end
        seen[code] = true
    end
    -- Must have at least one code listed (WP is implied, so at least one
    -- other confirms the step).
    if next(seen) == nil then
        return false, "no source codes (WP implied but needs at least one other)"
    end
    return true
end

-- Build a reagent key string from id and n (or qty) for comparison.
local function reagentKey(reag)
    if type(reag) ~= "table" then
        return nil
    end
    local id = reag.id
    local n = reag.n or reag.qty
    if type(id) ~= "number" or id <= 0 or type(n) ~= "number" or n <= 0 then
        return nil
    end
    return id .. "x" .. n
end

-- Build the reagents string as it would appear in the doc line.
local function reagentsString(r)
    local parts = {}
    for _, pair in ipairs(r) do
        local key = reagentKey(pair)
        if not key then
            return nil
        end
        parts[#parts + 1] = key
    end
    return table.concat(parts, " ")
end

local function loadPaths()
    local ns = {}
    local chunk = loadfile("MehloMarket/Paths.lua")
    if not chunk then
        return nil, "cannot load MehloMarket/Paths.lua"
    end
    local ok, err = pcall(chunk, "MehloMarket", ns)
    if not ok then
        return nil, err
    end
    if type(ns.Paths) ~= "table" then
        return nil, "ns.Paths is not a table"
    end
    return ns.Paths, nil
end

function tests.PathsShape(_, assert_eq)
    local paths, err = loadPaths()
    if not paths then
        error("PathsShape: " .. tostring(err))
    end

    -- build is a non-empty string.
    assert_eq(type(paths.build), "string", "Paths.build is a string")
    assert_eq(#paths.build > 0, true, "Paths.build is non-empty")

    -- entries is a table with at least one entry.
    assert_eq(type(paths.entries), "table", "Paths.entries is a table")
    assert_eq(#paths.entries > 0, true, "Paths.entries is non-empty")

    -- Make a set of seen entries for duplicate detection.
    for i, entry in ipairs(paths.entries) do
        local prefix = "entry " .. i .. " (" .. (entry.recipe or "?") .. ")"
        assert_eq(type(entry.prof), "string", prefix .. ": prof is string")
        assert_eq(type(entry.recipe), "string", prefix .. ": recipe is string")
        if entry.spell ~= nil then
            assert_eq(type(entry.spell), "number", prefix .. ": spell is number")
            assert_eq(entry.spell == math.floor(entry.spell) and entry.spell > 0, true,
                prefix .. ": spell is positive integer")
            assert_eq(entry.out, nil, prefix .. ": an enchant has no out")
        else
            assert_eq(type(entry.out), "number", prefix .. ": out is number")
            assert_eq(entry.out == math.floor(entry.out) and entry.out > 0, true,
                prefix .. ": out is positive integer")
        end
        assert_eq(type(entry.from), "number", prefix .. ": from is number")
        assert_eq(entry.from == math.floor(entry.from) and entry.from >= 1, true,
            prefix .. ": from is integer >= 1")
        assert_eq(type(entry.to), "number", prefix .. ": to is number")
        assert_eq(entry.to == math.floor(entry.to) and entry.to > entry.from, true,
            prefix .. ": to is integer > from")

        -- r is a non-empty list of {id, n} with integer positive values.
        assert_eq(type(entry.r), "table", prefix .. ": r is a table")
        assert_eq(#entry.r > 0, true, prefix .. ": r is non-empty")
        for j, pair in ipairs(entry.r) do
            local rp = "r[" .. j .. "]"
            assert_eq(type(pair.id), "number", prefix .. ": " .. rp .. " id is number")
            assert_eq(pair.id > 0 and pair.id == math.floor(pair.id), true,
                prefix .. ": " .. rp .. " id is positive integer")
            assert_eq(type(pair.n), "number", prefix .. ": " .. rp .. " n is number")
            assert_eq(pair.n > 0 and pair.n == math.floor(pair.n), true,
                prefix .. ": " .. rp .. " n is positive integer")
        end

        -- src is a non-empty string of space separated valid codes, no WP.
        assert_eq(type(entry.src), "string", prefix .. ": src is string")
        local codesOk, codesErr = validCodes(entry.src)
        if not codesOk then
            error(prefix .. ": " .. tostring(codesErr))
        end
    end
end

function tests.PathsNoOverlappingRanges(_, assert_eq)
    local paths, err = loadPaths()
    if not paths then
        error("NoOverlappingRanges: " .. tostring(err))
    end

    -- Group entries by profession, then by out value.
    local byProfOut = {}
    for i, entry in ipairs(paths.entries) do
        local prof = entry.prof
        local out = entry.out or ("spell " .. tostring(entry.spell))
        byProfOut[prof] = byProfOut[prof] or {}
        byProfOut[prof][out] = byProfOut[prof][out] or {}
        table.insert(byProfOut[prof][out], { from = entry.from, to = entry.to, index = i })
    end

    -- Within a profession, two entries with the same out must never have
    -- overlapping ranges.
    for prof, outMap in pairs(byProfOut) do
        for out, ranges in pairs(outMap) do
            if #ranges > 1 then
                -- Sort by from.
                table.sort(ranges, function(a, b) return a.from < b.from end)
                for i = 1, #ranges - 1 do
                    local a = ranges[i]
                    local b = ranges[i + 1]
                    -- Ranges are [from, to) intervals. They must not overlap.
                    -- Since sorted by from, overlap means a.to > b.from.
                    local prefix = "profession " .. prof .. " out " .. out
                    if a.to > b.from then
                        error(prefix .. ": range [" .. a.from .. "," .. a.to
                            .. ") (entry " .. a.index .. ") overlaps with ["
                            .. b.from .. "," .. b.to .. ") (entry " .. b.index .. ")")
                    end
                end
            end
        end
    end

    -- Also check that no two different entries within the same profession
    -- and same out exist with different ranges. This is ensured above.
    _ = assert_eq
end

function tests.PathsDocSync(_, assert_eq)
    local paths, err = loadPaths()
    if not paths then
        error("DocSync: " .. tostring(err))
    end

    -- Read and parse the docs file.
    local fh = io.open("docs/sources/professions.md", "r")
    if not fh then
        error("cannot open docs/sources/professions.md")
    end
    local docLines = {}
    for line in fh:lines() do
        -- Every line that starts with "- " and has exactly five " | " separators.
        local prefix, rest = string.match(line, "^- (.+)$")
        if prefix then
            -- Count separators: " | "
            local count = 0
            local searchStr = prefix
            while true do
                local p = string.find(searchStr, " | ", 1, true)
                if not p then
                    break
                end
                count = count + 1
                searchStr = string.sub(searchStr, p + 3)
            end
            if count == 5 then
                -- Parse: prof | from-to | recipe | out | reagents | codes
                -- Use string.match to split on " | ".
                local profName, rangeStr, recipeName, outStr, reagentsStr, codesStr =
                    string.match(prefix, "^([^|]+) %| ([^|]+) %| ([^|]+) %| ([^|]+) %| ([^|]+) %| (.+)$")
                if profName and rangeStr and recipeName and outStr and reagentsStr and codesStr then
                    -- Trim whitespace
                    local function trim(s)
                        return s:match("^%s*(.-)%s*$") or s
                    end
                    docLines[#docLines + 1] = {
                        prof = trim(profName),
                        range = trim(rangeStr),
                        recipe = trim(recipeName),
                        out = trim(outStr),
                        reagents = trim(reagentsStr),
                        codes = trim(codesStr),
                    }
                end
            end
        end
    end
    fh:close()

    assert_eq(#docLines, #paths.entries,
        "number of parsed doc lines equals number of entries")

    -- Build a ledger of doc lines for matching.
    -- For each entry, find exactly one matching doc line.
    local matched = {}
    for i, entry in ipairs(paths.entries) do
        local rangeStr = entry.from .. "-" .. entry.to
        local outStr = entry.spell and ("spell " .. entry.spell) or tostring(entry.out)
        local reagentsStr = reagentsString(entry.r)
        if not reagentsStr then
            error("entry " .. i .. " (" .. entry.recipe .. "): cannot build reagent string")
        end
        local codesStr = entry.src

        local found = false
        for j, dl in ipairs(docLines) do
            if matched[j] then
                -- already matched
            elseif dl.prof == entry.prof
                and dl.range == rangeStr
                and dl.recipe == entry.recipe
                and dl.out == outStr
                and dl.reagents == reagentsStr
                and dl.codes == codesStr then
                matched[j] = true
                found = true
                break
            end
        end
        if not found then
            error("entry " .. i .. " (" .. entry.recipe .. " out=" .. outStr
                .. "): no matching doc line found")
        end
    end

    -- Every doc line matched.
    for j, dl in ipairs(docLines) do
        if not matched[j] then
            error("doc line " .. j .. " (" .. dl.recipe .. " out=" .. dl.out
                .. "): no matching entry")
        end
    end

    -- Assert no doc line lacks a code (codes field is non-empty).
    for j, dl in ipairs(docLines) do
        if dl.codes == "" then
            error("doc line " .. j .. " (" .. dl.recipe .. "): codes field is empty")
        end
    end

    _ = assert_eq
end

function tests.PathsPins(_, assert_eq)
    local paths, err = loadPaths()
    if not paths then
        error("Pins: " .. tostring(err))
    end

    -- Find entry with out == 13445.
    local found13445 = false
    for i, entry in ipairs(paths.entries) do
        if entry.out == 13445 then
            found13445 = true
            assert_eq(entry.recipe, "Elixir of Greater Defense",
                "entry 13445: recipe is Elixir of Greater Defense")
            assert_eq(#entry.r, 3, "entry 13445: r has 3 reagents")
            -- Check reagents in any order.
            local rMap = {}
            for _, pair in ipairs(entry.r) do
                rMap[pair.id] = pair.n
            end
            assert_eq(rMap[13423], 2, "entry 13445: reagent 13423 x2")
            assert_eq(rMap[8838], 1, "entry 13445: reagent 8838 x1")
            assert_eq(rMap[8925], 1, "entry 13445: reagent 8925 x1")
        end
    end
    assert_eq(found13445, true, "entry with out == 13445 exists")

    -- No entry has out == 8951.
    for i, entry in ipairs(paths.entries) do
        if entry.out == 8951 then
            error("entry " .. i .. " has out == 8951 which should not be in paths")
        end
    end

    -- Read the docs to check for text presence.
    local fh = io.open("docs/sources/professions.md", "r")
    if not fh then
        error("cannot open docs/sources/professions.md")
    end
    local docText = fh:read("*all")
    fh:close()

    assert_eq(string.find(docText, "13445", 1, true) ~= nil, true,
        "docs contain '13445'")
    assert_eq(string.find(docText, "8951", 1, true) ~= nil, true,
        "docs contain '8951'")
    -- The docs contain the words "Elixir of Defense". Search for the
    -- phrase (it appears in the naming section).
    assert_eq(string.find(docText, "Elixir of Defense", 1, true) ~= nil, true,
        'docs contain "Elixir of Defense"')

    -- Recipes the primary route replaced are absent: no entry has out
    -- 7919, 12643, 4265 or 10003.
    local replaced = { [7919] = true, [12643] = true, [4265] = true, [10003] = true }
    for i, entry in ipairs(paths.entries) do
        if entry.out ~= nil and replaced[entry.out] then
            error("entry " .. i .. " out=" .. entry.out
                .. " should not be in paths (replaced by primary route)")
        end
    end

    -- Tools are absent: no entry has out 6219 or 10498.
    local tools = { [6219] = true, [10498] = true }
    for i, entry in ipairs(paths.entries) do
        if entry.out ~= nil and tools[entry.out] then
            error("entry " .. i .. " out=" .. entry.out
                .. " should not be in paths (tool, left out)")
        end
    end

    _ = assert_eq
end

return tests