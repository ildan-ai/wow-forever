-- Pull step tests: the per band `pull` list, its ledger in
-- tests/pull_ledger.lua, and the additive `pull` field on the
-- Skills.SequenceFor and _G.MehloSkills_RotationFor results. A pull step
-- shows only when its own sources reach three independent publishers.
-- Loads Data.lua and Rotations.lua into a fresh namespace, matching the
-- loader pattern used by tests/mehloskills_sequence_test.lua.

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

-- Helper: every band of a class, walking the start build then the builds.
local function eachBand(classData, visit)
    local function checkBuild(build)
        for _, band in ipairs(build.bands or {}) do
            local key = build.key .. "/" .. band.from .. "-" .. band.to
            if band.form then
                key = key .. ":" .. band.form
            end
            visit(key, band)
        end
    end
    if type(classData.start) == "table" then
        checkBuild(classData.start)
    end
    for _, build in ipairs(classData.builds or {}) do
        if type(build.bands) == "table" then
            checkBuild(build)
        end
    end
end

function tests.PullLedgerMatchesBandPullData(_, assert_eq)
    local ledgerChunk = loadfile("tests/pull_ledger.lua")
    assert(ledgerChunk, "cannot load tests/pull_ledger.lua")
    local ledger = ledgerChunk()
    assert_eq(type(ledger), "table", "pull ledger loads as a table")

    local seen = {}
    local withPull = 0
    for classToken, classData in pairs(rotations.classes) do
        local classRows = ledger[classToken] or {}
        eachBand(classData, function(key, band)
            if type(band.pull) == "table" then
                withPull = withPull + 1
                seen[classToken .. "/" .. key] = true
                local row = classRows[key]
                assert_eq(type(row), "table",
                    classToken .. "/" .. key .. " has a pull ledger row")
                assert_eq(#band.pull, #row,
                    classToken .. "/" .. key .. " pull step count")
                for i = 1, #row do
                    assert_eq(band.pull[i].name, row[i].name,
                        classToken .. "/" .. key .. " pull step " .. i .. " name")
                    local got = sortedCopy(band.pull[i].sources or {})
                    local want = sortedCopy(row[i].sources or {})
                    assert_eq(#got, #want,
                        classToken .. "/" .. key .. " pull step " .. i
                        .. " code count")
                    for j = 1, #want do
                        assert_eq(got[j], want[j],
                            classToken .. "/" .. key .. " pull step " .. i
                            .. " code " .. j)
                    end
                end
            else
                assert_eq(classRows[key], nil,
                    classToken .. "/" .. key .. " has no pull ledger row")
            end
        end)
    end

    -- No ledger row without a pull carrying band.
    for classToken, rows in pairs(ledger) do
        for key in pairs(rows) do
            assert_eq(seen[classToken .. "/" .. key], true,
                classToken .. "/" .. key .. " pull ledger row has a band")
        end
    end
    assert_eq(withPull, 7, "seven bands carry a pull")
end

function tests.EveryPullStepHasThreeIndependentPublishers(_, assert_eq)
    for classToken, classData in pairs(rotations.classes) do
        eachBand(classData, function(key, band)
            if type(band.pull) == "table" then
                for _, step in ipairs(band.pull) do
                    assert_eq(type(step.sources), "table",
                        classToken .. "/" .. key .. " pull " .. step.name
                        .. " carries sources")
                    local count = Skills.IndependentCount(step.sources, classToken)
                    assert_eq(count >= 3, true,
                        classToken .. "/" .. key .. " pull " .. step.name
                        .. " has at least 3 independent publishers (got "
                        .. tostring(count) .. ")")
                end
            end
        end)
    end
end

function tests.SourcedPullIsReturned(_, assert_eq)
    local r = Skills.SequenceFor({ class = "SHAMAN", level = 5 })
    assert_eq(type(r), "table", "shaman start returns a table")
    assert_eq(r.schema, 1, "schema is still 1")
    assert_eq(type(r.pull), "table", "the result carries a pull list")
    assert_eq(#r.pull, 2, "shaman start has two pull steps")
    assert_eq(r.pull[1].name, "Rockbiter Weapon", "first pull name")
    assert_eq(r.pull[2].name, "Lightning Bolt", "second pull name")
    assert_eq(r.pull[2].spell, 403, "Lightning Bolt spell id")

    local p = Skills.SequenceFor({ class = "PRIEST", level = 5 })
    assert_eq(type(p), "table", "priest start returns a table")
    assert_eq(#p.pull, 1, "priest start has one pull step")
    assert_eq(p.pull[1].name, "Power Word: Shield", "priest pull name")
    assert_eq(p.pull[1].spell, 17, "Power Word: Shield spell id")
end

function tests.BandWithoutPullReturnsEmptyList(_, assert_eq)
    local r = Skills.SequenceFor({ class = "WARRIOR", tree = "Arms", level = 45 })
    assert_eq(type(r), "table", "arms at 45 returns a table")
    assert_eq(type(r.pull), "table", "the pull list is still a table")
    assert_eq(#r.pull, 0, "a band without pull returns an empty list")
end

function tests.UnsourcedPullStepsAreHidden(_, assert_eq)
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
                                single = { { name = "Strike" } },
                                aoe = {},
                                pull = {
                                    { name = "Own", sources = { "WT", "WGG", "MG" } },
                                    { name = "Thin", sources = { "WT", "WGG" } },
                                    { name = "Bare" },
                                    { name = "Tbc", sources = { "WT", "WGG", "TBC" } },
                                },
                            },
                        },
                    },
                },
            },
        },
    }
    local options = { rotations = custom }

    local r = Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 10 }, options)
    assert_eq(type(r), "table", "three publishers give a sequence")
    assert_eq(type(r.pull), "table", "the result carries a pull list")
    assert_eq(#r.pull, 1, "only the fully sourced pull step shows")
    assert_eq(r.pull[1].name, "Own", "the shown pull step is Own")

    local band = custom.classes.WARRIOR.builds[1].bands[1]
    band.single = {}
    assert_eq(Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 10 }, options), nil,
        "an empty single list still returns nil")

    band.single = { { name = "Strike" } }
    band.pull = nil
    local bare = Skills.SequenceFor(
        { class = "WARRIOR", tree = "Arms", level = 10 }, options)
    assert_eq(type(bare), "table", "a band without pull returns a table")
    assert_eq(type(bare.pull), "table", "the pull list is still a table")
    assert_eq(#bare.pull, 0, "a band without pull returns an empty list")
end

function tests.ExportCarriesThePullAndKeepsSchemaOne(_, assert_eq)
    local result = _G.MehloSkills_RotationFor(
        { class = "PALADIN", tree = "Protection", level = 45 })
    assert_eq(type(result), "table", "the export returns a sequence table")
    assert_eq(result.schema, 1, "the export result has schema 1")
    assert_eq(type(result.pull), "table", "the export result carries a pull list")
    assert_eq(#result.pull, 1, "protection 30-60 has one pull step")
    assert_eq(result.pull[1].name, "Righteous Fury", "the pull step name")
end

return tests
