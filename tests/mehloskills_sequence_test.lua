-- Sequence API tests: Skills.IndependentCount, Skills.SequenceFor, and the
-- _G.MehloSkills_RotationFor export, checked against the publisher ledger in
-- tests/rotation_ledger.lua. Loads Data.lua and Rotations.lua into a fresh
-- namespace, matching the loader pattern used by
-- tests/mehloskills_rotations_classes_test.lua.

local ns = {}

local dataChunk = loadfile("MehloSkills/Data.lua")
assert(dataChunk, "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns)
local Skills = ns.Skills
assert(type(Skills) == "table", "Data.lua did not define ns.Skills")

local rotChunk = loadfile("MehloSkills/Rotations.lua")
assert(rotChunk, "cannot load MehloSkills/Rotations.lua")
rotChunk("MehloSkills", ns)
local rotations = ns.Rotations
assert(type(rotations) == "table", "Rotations.lua did not define ns.Rotations")

local tests = {}

-- Helper: sorted copy of a list of publisher codes, for set comparison.
local function sortedCopy(list)
    local out = {}
    for i, v in ipairs(list) do
        out[i] = v
    end
    table.sort(out)
    return out
end

-- Helper: step names for a sequence list; a list name joins with " / ".
local function names(steps)
    local out = {}
    for i, step in ipairs(steps) do
        if type(step.name) == "table" then
            out[i] = table.concat(step.name, " / ")
        else
            out[i] = step.name
        end
    end
    return out
end

-- Helper: compare a step-name list element by element.
local function expectNames(assert_eq, steps, expected, msg)
    local actual = names(steps)
    assert_eq(#actual, #expected, msg .. " (length)")
    for i = 1, #expected do
        assert_eq(actual[i], expected[i], msg .. " (index " .. i .. ")")
    end
end

function tests.LedgerMatchesBandSources(_, assert_eq)
    local ledgerChunk = loadfile("tests/rotation_ledger.lua")
    assert(ledgerChunk, "cannot load tests/rotation_ledger.lua")
    local ledger = ledgerChunk()
    assert_eq(type(ledger), "table", "ledger loads as a table")

    local seen = {}
    local checked = 0
    for classToken, classData in pairs(rotations.classes) do
        local classBands = ledger[classToken] or {}
        local function checkBuild(build)
            for _, band in ipairs(build.bands or {}) do
                checked = checked + 1
                local key = build.key .. "/" .. band.from .. "-" .. band.to
                if band.form then
                    key = key .. ":" .. band.form
                end
                seen[classToken .. "/" .. key] = true
                if type(band.sources) == "table" then
                    assert_eq(type(classBands[key]), "table",
                        classToken .. "/" .. key .. " has a ledger row")
                    local want = sortedCopy(classBands[key])
                    local got = sortedCopy(band.sources)
                    assert_eq(#got, #want,
                        classToken .. "/" .. key .. " code count")
                    for i = 1, #want do
                        assert_eq(got[i], want[i],
                            classToken .. "/" .. key .. " code " .. i)
                    end
                else
                    assert_eq(classBands[key], nil,
                        classToken .. "/" .. key .. " has no ledger row")
                end
            end
        end
        if type(classData.start) == "table" then
            checkBuild(classData.start)
        end
        for _, build in ipairs(classData.builds or {}) do
            checkBuild(build)
        end
    end

    -- No ledger row without a band.
    for classToken, rows in pairs(ledger) do
        for key in pairs(rows) do
            assert_eq(seen[classToken .. "/" .. key], true,
                classToken .. "/" .. key .. " ledger row has a band")
        end
    end
    assert_eq(checked >= 60, true,
        "at least 60 bands were checked (got " .. checked .. ")")
end

function tests.EveryShippedBandHasThreeIndependentPublishers(_, assert_eq)
    for classToken, classData in pairs(rotations.classes) do
        local function checkBuild(build)
            for _, band in ipairs(build.bands or {}) do
                if type(band.sources) == "table" then
                    local count = Skills.IndependentCount(band.sources, classToken)
                    assert_eq(count >= 3, true,
                        classToken .. "/" .. build.key .. "/"
                        .. band.from .. "-" .. band.to
                        .. " has at least 3 independent publishers (got "
                        .. tostring(count) .. ")")
                end
            end
        end
        if type(classData.start) == "table" then
            checkBuild(classData.start)
        end
        for _, build in ipairs(classData.builds or {}) do
            checkBuild(build)
        end
    end

    -- Every MAGE band of every build carries no sources.
    local mage = rotations.classes["MAGE"]
    assert_eq(type(mage), "table", "MAGE has class data")
    for _, band in ipairs(mage.start.bands or {}) do
        assert_eq(band.sources, nil, "MAGE start band has no sources")
    end
    for _, build in ipairs(mage.builds or {}) do
        for _, band in ipairs(build.bands or {}) do
            assert_eq(band.sources, nil,
                "MAGE " .. build.key .. " band has no sources")
        end
    end
end

function tests.IndependentCountFoldsPublishers(_, assert_eq)
    assert_eq(Skills.IndependentCount({ "WT", "WGG", "IVG" }, "WARRIOR"), 2,
        "WGG and IVG fold into one publisher")
    assert_eq(Skills.IndependentCount({ "WT", "WGG", "MG" }, "WARRIOR"), 3,
        "three distinct publishers")
    assert_eq(Skills.IndependentCount({ "WT", "CC", "IVG" }, "WARLOCK"), 2,
        "WT and CC fold together for WARLOCK")
    assert_eq(Skills.IndependentCount({ "WT", "CC", "IVG" }, "PRIEST"), 3,
        "WT and CC stay separate for PRIEST")
    assert_eq(Skills.IndependentCount({ "WT", "CC", "TBC" }, "PRIEST"), 2,
        "TBC never counts")
    assert_eq(Skills.IndependentCount({ "WT", "WT", "WGG" }, "WARRIOR"), 2,
        "a repeated code counts once")
    assert_eq(Skills.IndependentCount({ "ME", "MG", "XX" }, "PRIEST"), 1,
        "ME and MG fold and unknown XX never counts")
    assert_eq(Skills.IndependentCount({ "WH", "HB" }, "PALADIN"), 1,
        "WH and HB fold into one publisher")
    assert_eq(Skills.IndependentCount("x", "PRIEST"), 0,
        "a non-table sources gives 0")
end

function tests.SourcedBandReturnsItsSequence(_, assert_eq)
    local result = Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 45 })
    assert_eq(type(result), "table", "arms at 45 returns a table")
    assert_eq(result.schema, 1, "schema is 1")
    assert_eq(result.class, "WARRIOR", "class token")
    assert_eq(result.build, "arms", "build key")
    assert_eq(result.buildLabel, "Arms", "build label")
    assert_eq(result.from, 40, "band from")
    assert_eq(result.to, 60, "band to")
    assert_eq(result.basics, false, "basics is false")
    assert_eq(result.checked, false, "checked is false")
    expectNames(assert_eq, result.single, {
        "Rend", "Overpower", "Mortal Strike", "Spearing Strike",
        "Slam", "Heroic Strike", "Battle Shout",
    }, "arms 40-60 single names")
    for _, step in ipairs(result.single) do
        if step.name == "Mortal Strike" then
            assert_eq(step.note, nil, "Mortal Strike note is nil")
            assert_eq(step.spell, 12294, "Mortal Strike spell id")
        end
        if step.name == "Rend" then
            assert_eq(step.note, "keep up", "Rend note")
        end
    end
end

function tests.UnsourcedBandReturnsNil(_, assert_eq)
    assert_eq(Skills.SequenceFor({ class = "MAGE", tree = "Fire", level = 30 }),
        nil, "Mage bands carry no sources")
    assert_eq(Skills.SequenceFor({ class = "NOPE", level = 30 }), nil,
        "unknown class returns nil")
    assert_eq(Skills.SequenceFor("x"), nil,
        "a non-table query returns nil")
    assert_eq(Skills.SequenceFor({ class = "WARRIOR" }), nil,
        "a missing level returns nil")
    assert_eq(Skills.SequenceFor({ class = "WARRIOR", level = "45" }), nil,
        "a non-numeric level returns nil")
end

function tests.BuildOverrideWinsOverTree(_, assert_eq)
    local fury = Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 45, build = "fury" })
    assert_eq(type(fury), "table", "build override returns a table")
    assert_eq(fury.build, "fury", "build key is fury")
    assert_eq(fury.buildLabel, "Fury", "build label is Fury")

    assert_eq(Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 45, build = "nonsense" }),
        nil, "an unknown build key returns nil")

    local starter = Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 5, build = "start" })
    assert_eq(type(starter), "table", "build start returns a table")
    assert_eq(starter.basics, true, "start build has basics true")
    assert_eq(starter.build, "start", "build key is start")
    assert_eq(starter.buildLabel, nil, "start build has no label")
end

function tests.UnmatchedTreeAndMissingBandFallToStart(_, assert_eq)
    local low = Skills.SequenceFor({ class = "PRIEST", tree = "Holy", level = 5 })
    assert_eq(type(low), "table", "PRIEST holy at 5 falls back to start")
    assert_eq(low.basics, true, "fallback sets basics true")
    assert_eq(low.from, 1, "start band from")
    assert_eq(low.to, 9, "start band to")

    assert_eq(Skills.SequenceFor(
        { class = "PRIEST", tree = "Holy", level = 20 }), nil,
        "no start band covers level 20 and holy starts at 40")

    local warrior = Skills.SequenceFor({ class = "WARRIOR", level = 5 })
    assert_eq(type(warrior), "table", "no tree uses the start build")
    assert_eq(warrior.basics, true, "start build sets basics true")
end

function tests.FeralByFormReturnsNil(_, assert_eq)
    assert_eq(Skills.SequenceFor(
        { class = "DRUID", tree = "Feral Combat", level = 45 }), nil,
        "a byForm build returns nil")
end

function tests.StepSourcesNarrowTheBand(_, assert_eq)
    local custom = {
        classes = {
            WARRIOR = {
                start = { key = "start", bands = {} },
                builds = {
                    {
                        key = "arms",
                        label = "Arms",
                        bands = {
                            {
                                from = 1,
                                to = 60,
                                sources = { "WT", "WGG", "MG" },
                                single = {
                                    { name = "Strike" },
                                    { name = "Thin", sources = { "WT", "WGG" } },
                                    { name = "Thick",
                                        sources = { "WT", "WGG", "MG", "CC" } },
                                },
                                aoe = {},
                            },
                        },
                    },
                },
            },
        },
    }
    local options = { rotations = custom }

    local full = Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 10 }, options)
    assert_eq(type(full), "table", "three publishers give a sequence")
    expectNames(assert_eq, full.single, { "Strike", "Thick" },
        "step sources narrow the list")

    custom.classes.WARRIOR.builds[1].bands[1].sources = { "WT", "WGG" }
    assert_eq(Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 10 }, options), nil,
        "a band with only two publishers returns nil")

    custom.classes.WARRIOR.builds[1].bands[1].sources = { "WT", "WGG", "TBC" }
    assert_eq(Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 10 }, options), nil,
        "TBC does not count as an independent publisher")
end

function tests.GlobalExportDelegates(_, assert_eq)
    assert_eq(type(_G.MehloSkills_RotationFor), "function",
        "the global export is a function")

    local result = _G.MehloSkills_RotationFor(
        { class = "WARRIOR", tree = "Arms", level = 45 })
    assert_eq(type(result), "table", "the export returns a sequence table")
    assert_eq(result.schema, 1, "the export result has schema 1")
    assert_eq(result.build, "arms", "the export result has build arms")

    assert_eq(_G.MehloSkills_RotationFor(nil), nil,
        "a nil query returns nil")
end

return tests
