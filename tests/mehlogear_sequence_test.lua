-- Tests for the rotation-build override and the Mehlo Skills sequence
-- view: the saved build key read from the Skills db, matching it against
-- a talent tree by normalized name, the priority line and build suffix
-- that follow the override, the sequence line built from a Skills query,
-- and the SheetModel fields that carry all of it.
local shared = ...

-- MehloGear loads into its own namespace, never the shared one.
local ns = {}

-- Permissive fake frame: every field (a child like .Inset or a method) is
-- the fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

_G.CreateFrame = function() return fakeFrame end
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
_G.UIParent = {}
_G.MehloGearDB = nil

for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", ns)
end

local Sheet, UI = ns.Sheet, ns.UI

local tests = {}

-- A talent block with the three warrior trees and the given point spread.
local function talents3(a, b, c)
    return {
        { name = "Arms", points = a },
        { name = "Fury", points = b },
        { name = "Protection", points = c },
    }
end

-- The shared saved Brann record: a level 60 warrior with the given spec
-- chosen (an optional specLevel marks when the talent read was taken).
local function warrior(spec, specLevel)
    return {
        name = "Brann", class = "WARRIOR", level = 60,
        spec = spec, specLevel = specLevel,
        talents = talents3(31, 5, 0),
    }
end

-- The date formatter the tests hand in: it echoes both arguments so the
-- format string and the stamp show up in the footer verbatim.
local function dateFn(fmt, ts)
    return fmt .. "@" .. ts
end

-- A fake Skills query function: it captures the query it was asked and
-- returns the given result (or calls error() when result is a function).
local function queryFn(result)
    local state = { query = nil }
    local fn
    if type(result) == "function" then
        fn = result
    else
        fn = function(query)
            state.query = query
            return result
        end
    end
    return fn, state
end

-- The shared Rend / Mortal Strike sequence result, unchecked by default.
local function rendResult()
    return {
        schema = 1, basics = false, checked = false,
        single = {
            { name = "Rend", note = "keep up" },
            { name = "Mortal Strike" },
        },
    }
end

-- 1. OverrideBuild reads the saved key and rejects everything that is not
-- a usable non-"auto" string, leaving the db untouched.
function tests.OverrideBuildReadsAndValidates(_, assert_eq)
    local db = { characters = { g1 = { rotationBuild = "fury" } } }
    assert_eq(Sheet.OverrideBuild(db, "g1"), "fury", "the saved key")
    db.characters.g1.rotationBuild = "auto"
    assert_eq(Sheet.OverrideBuild(db, "g1"), nil, "auto is not an override")
    db.characters.g1.rotationBuild = ""
    assert_eq(Sheet.OverrideBuild(db, "g1"), nil, "the empty key is not an override")
    db.characters.g1.rotationBuild = "012345678901234567890123456789012"
    assert_eq(Sheet.OverrideBuild(db, "g1"), nil, "a 33 character key is too long")
    db.characters.g1.rotationBuild = 7
    assert_eq(Sheet.OverrideBuild(db, "g1"), nil, "a non-string key is not an override")
    assert_eq(Sheet.OverrideBuild(nil, "g1"), nil, "no db at all")
    assert_eq(Sheet.OverrideBuild({}, "g1"), nil, "a db without characters")
    assert_eq(Sheet.OverrideBuild(db, "g2"), nil, "an unknown guid")
    assert_eq(db.characters.g1.rotationBuild, 7, "the db is unchanged afterwards")
end

-- 2. OverrideTree matches keys against tree names with punctuation and
-- case stripped, and the first match wins.
function tests.OverrideTreeMatchesNames(_, assert_eq)
    local r = warrior(1)
    local index, name = Sheet.OverrideTree(r, "fury")
    assert_eq(index, 2, "fury's index")
    assert_eq(name, "Fury", "fury's name")
    index, name = Sheet.OverrideTree(r, "protection")
    assert_eq(index, 3, "protection's index")
    assert_eq(name, "Protection", "protection's name")
    assert_eq(Sheet.OverrideTree(r, "xyz"), nil, "no such tree")
    assert_eq(Sheet.OverrideTree(r, ""), nil, "the empty key")
    assert_eq(Sheet.OverrideTree(r, nil), nil, "no key at all")
    local druid = {
        name = "Brann", class = "DRUID", level = 60, spec = 2,
        talents = {
            { name = "Balance", points = 0 },
            { name = "Feral Combat", points = 1 },
            { name = "Restoration", points = 0 },
        },
    }
    index, name = Sheet.OverrideTree(druid, "feral")
    assert_eq(index, 2, "feral's index in the druid")
    assert_eq(name, "Feral Combat", "feral's name in the druid")
    local hunter = {
        name = "Brann", class = "HUNTER", level = 60, spec = 1,
        talents = { { name = "Beast Mastery", points = 1 } },
    }
    index, name = Sheet.OverrideTree(hunter, "beastmastery")
    assert_eq(index, 1, "beastmastery's index")
    assert_eq(name, "Beast Mastery", "beastmastery's name")
end

-- 3. A build key steers the priority line and the stat highlights to the
-- named tree instead of the record's spec.
function tests.PriorityLineFollowsTheOverride(_, assert_eq)
    local base = warrior(1)
    local text, owner = Sheet.PriorityLine(base, "fury")
    local furyText, furyOwner = Sheet.PriorityLine(warrior(2))
    assert_eq(text, furyText, "the fury override's line")
    assert_eq(owner, furyOwner, "the fury override's owner flag")
    text, owner = Sheet.PriorityLine(base, "protection")
    local protText, protOwner = Sheet.PriorityLine(warrior(3))
    assert_eq(text, protText, "the protection override's line")
    assert_eq(owner, protOwner, "the protection override's owner flag")
    text, owner = Sheet.PriorityLine(base, "start")
    assert_eq(text, "No agreed priority for that build yet", "no tree matched")
    assert_eq(owner, nil, "no owner when no tree matched")
    assert_eq(Sheet.PriorityLine(base), Sheet.PriorityLine(base, nil),
        "no key behaves like no override")
    assert_eq(Sheet.PriorityLine(base), Sheet.PriorityLine(warrior(1)),
        "no key uses the record's spec")
    local baseKeys = Sheet.HighlightKeys(base, "protection")
    local protKeys = Sheet.HighlightKeys(warrior(3))
    assert_eq(#baseKeys, #protKeys, "the same number of highlighted keys")
    local seen = {}
    for _, key in ipairs(baseKeys) do seen[key] = true end
    local allFound = true
    for _, key in ipairs(protKeys) do
        if not seen[key] then allFound = false end
    end
    assert_eq(allFound, true, "every protection key is highlighted")
    local seen2 = {}
    for _, key in ipairs(protKeys) do seen2[key] = true end
    local allFound2 = true
    for _, key in ipairs(baseKeys) do
        if not seen2[key] then allFound2 = false end
    end
    assert_eq(allFound2, true, "and no extra keys")
end

-- 4. The build suffix names the tree the override found, or the raw key
-- when no tree matches; no key means no suffix.
function tests.BuildSuffixNamesTheBuild(_, assert_eq)
    local base = warrior(1)
    assert_eq(Sheet.BuildSuffix(base, "fury"), "Showing the Fury build",
        "the fury suffix")
    assert_eq(Sheet.BuildSuffix(base, nil), nil, "no key, no suffix")
    assert_eq(Sheet.BuildSuffix(base, ""), nil, "an empty key, no suffix")
    assert_eq(Sheet.BuildSuffix(base, "start"), "Showing the start build",
        "an unmatched key names itself")
end

-- 5. A working Skills query builds the sequence line from the first
-- steps, passes the record's tree and level, and flags unchecked results.
function tests.SequenceViewShowsTheLine(_, assert_eq)
    local fn, state = queryFn(rendResult())
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "ok", "the view's state")
    assert_eq(view.line, "Sequence: 1 Rend (keep up)  2 Mortal Strike",
        "the sequence line")
    assert_eq(view.note, "not yet checked in game", "the unchecked note")
    local query = state.query
    assert_eq(query.class, "WARRIOR", "the queried class")
    assert_eq(query.tree, "Arms", "the queried tree")
    assert_eq(query.level, 60, "the queried level")
    assert_eq(query.build, nil, "no build key passed")
    local checked = rendResult()
    checked.checked = true
    fn, state = queryFn(checked)
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.note, nil, "no note once checked")
    local basics = rendResult()
    basics.basics = true
    fn = queryFn(basics)
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    local prefix = "Sequence (basics): 1 Rend"
    assert_eq(string.sub(view.line, 1, #prefix), prefix, "the basics prefix")
end

-- 6. The build key travels to the query, but a stale talent read does not
-- name a tree at all.
function tests.SequenceViewPassesTheOverrideAndSkipsStaleTrees(_, assert_eq)
    local fn, state = queryFn(rendResult())
    Sheet.SequenceView(warrior(1), { fn = fn, buildKey = "fury" })
    assert_eq(state.query.build, "fury", "the override build reached the query")
    assert_eq(state.query.tree, "Arms", "the tree is still the record's spec")
    fn, state = queryFn(rendResult())
    Sheet.SequenceView(warrior(1, 10), { fn = fn })
    assert_eq(state.query.tree, nil, "a stale spec read names no tree")
end

-- 7. The line caps at five steps, with a trailing ellipsis entry, and a
-- list with no usable steps hides the view.
function tests.SequenceViewCapsAtFiveSteps(_, assert_eq)
    local steps = {}
    for _, name in ipairs({ "A", "B", "C", "D", "E", "F", "G" }) do
        steps[#steps + 1] = { name = name }
    end
    local result = rendResult()
    result.single = steps
    local fn = queryFn(result)
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.line, "Sequence: 1 A  2 B  3 C  4 D  5 E  ...",
        "the capped line")
    local empty = rendResult()
    empty.single = { {}, { name = "" } }
    fn = queryFn(empty)
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "no usable steps hide the view")
end

-- 8. Unknown schemas, failing queries and non-table results all hide the
-- view without a hint.
function tests.SequenceViewHidesUnknownSchemaAndFailures(_, assert_eq)
    local bad = rendResult()
    bad.schema = 2
    local fn = queryFn(bad)
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "an unknown schema hides the view")
    assert_eq(view.hint, nil, "no hint when hidden")
    fn = queryFn(nil)
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "a nil result hides the view")
    fn = queryFn(function() error("boom") end)
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "a failing query hides the view")
    fn = queryFn("x")
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "a non-table result hides the view")
end

-- 9. Without a Skills query function the view is absent, with the hint
-- that says how to enable it.
function tests.SequenceViewAbsentShowsTheHint(_, assert_eq)
    local view = Sheet.SequenceView(warrior(1), {})
    assert_eq(view.state, "absent", "the empty env is absent")
    assert_eq(view.hint, "Enable Mehlo Skills for pull and sequence",
        "the empty env's hint")
    view = Sheet.SequenceView(warrior(1), nil)
    assert_eq(view.state, "absent", "no env is absent")
    assert_eq(view.hint, "Enable Mehlo Skills for pull and sequence",
        "no env's hint")
end

-- 10. The sheet model carries the sequence view's line and note, and
-- falls back to the hint when there is nothing to show.
function tests.SheetModelCarriesTheSequence(_, assert_eq)
    local entry = { guid = "g1", record = warrior(1) }
    local fn = queryFn(rendResult())
    local m = UI.SheetModel(entry, false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(m.sequenceLine, "Sequence: 1 Rend (keep up)  2 Mortal Strike",
        "the model's sequence line")
    assert_eq(m.sequenceNote, "not yet checked in game", "the model's note")
    assert_eq(m.sequenceHint, "", "no hint while the sequence shows")
    m = UI.SheetModel(entry, false, nil, {}, dateFn)
    assert_eq(m.sequenceLine, "", "no sequence line without env")
    assert_eq(m.sequenceHint, "Enable Mehlo Skills for pull and sequence",
        "the hint without env")
    fn = queryFn(nil)
    m = UI.SheetModel(entry, false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(m.sequenceLine, "", "no line when the query fails")
    assert_eq(m.sequenceHint, "", "no hint when hidden")
end

-- 11. A saved override build keeps the priority line and the build suffix
-- on the same tree, and the query sees the override build.
function tests.SheetModelOverrideKeepsBothLinesOnOneBuild(_, assert_eq)
    local entry = { guid = "g1", record = warrior(1) }
    local db = { characters = { g1 = { rotationBuild = "fury" } } }
    local fn, state = queryFn(rendResult())
    local m = UI.SheetModel(entry, false, nil, {}, dateFn, { fn = fn, db = db })
    local furyLine = Sheet.PriorityLine(warrior(2))
    assert_eq(m.priorityLine, furyLine, "the priority line follows the override")
    local suffix = "  ·  Showing the Fury build"
    assert_eq(string.sub(m.buildLine, #m.buildLine - #suffix + 1), suffix,
        "the build line ends with the override suffix")
    assert_eq(state.query.build, "fury", "the query saw the override build")
    fn = queryFn(rendResult())
    m = UI.SheetModel(entry, false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(string.find(m.buildLine, "Showing", 1, true), nil,
        "no suffix without a saved override")
end

-- 12. The sequence text shows the grey note and the muted hint.
function tests.SequenceTextShowsTheGreyNoteAndTheMutedHint(_, assert_eq)
    local grey = "|cff8c8c8c"
    assert_eq(UI.SequenceText({
        sequenceLine = "Sequence: 1 A",
        sequenceNote = "not yet checked in game",
        sequenceHint = "",
    }), "Sequence: 1 A  " .. grey .. "(not yet checked in game)|r",
        "the line with the grey note")
    assert_eq(UI.SequenceText({
        sequenceLine = "Sequence: 1 A",
        sequenceNote = "",
        sequenceHint = "",
    }), "Sequence: 1 A", "the line alone")
    assert_eq(UI.SequenceText({
        sequenceLine = "",
        sequenceNote = "",
        sequenceHint = "Enable Mehlo Skills for pull and sequence",
    }), grey .. "Enable Mehlo Skills for pull and sequence|r",
        "the muted hint alone")
    assert_eq(UI.SequenceText({
        sequenceLine = "",
        sequenceNote = "",
        sequenceHint = "",
    }), "", "nothing at all")
    assert_eq(UI.SequenceText(nil), "", "no model at all")
end

-- 13. The toc does not hard-depend on Mehlo Skills.
function tests.GearTocHasNoHardDependencyOnSkills(_, assert_eq)
    local handle = io.open("MehloGear/MehloGear.toc")
    assert(handle)
    local text = handle:read("*a")
    handle:close()
    for line in string.gmatch(text, "[^\r\n]+") do
        if string.sub(line, 1, #"## Dependencies") == "## Dependencies"
            or string.sub(line, 1, #"## RequiredDeps") == "## RequiredDeps" then
            assert_eq(string.find(line, "MehloSkills", 1, true), nil,
                "the toc line " .. line .. " names Mehlo Skills")
        end
    end
end

return tests
