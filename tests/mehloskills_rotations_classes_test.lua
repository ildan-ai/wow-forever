-- Rotation data and reader tests for the eight non-Mage classes. Loads
-- Data.lua and Rotations.lua into a fresh namespace, matching the loader
-- pattern used by tests/mehloskills_rotation_test.lua.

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

-- Helper: find a build by key in a class's builds list.
local function findBuild(classToken, key)
    local classData = rotations.classes[classToken]
    if not classData or not classData.builds then
        return nil
    end
    for _, build in ipairs(classData.builds) do
        if build.key == key then
            return build
        end
    end
    return nil
end

-- Helper: find the band in a build whose from equals the argument.
local function findBand(build, from)
    if not build or not build.bands then
        return nil
    end
    for _, band in ipairs(build.bands) do
        if band.from == from then
            return band
        end
    end
    return nil
end

-- Helper: list of step names; a list name is joined with " / ".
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

-- Helper: compare a step-name list element by element. Takes assert_eq
-- as its first parameter.
local function expectNames(assert_eq, steps, expected, msg)
    local actual = names(steps)
    assert_eq(#actual, #expected, msg .. " (length)")
    for i = 1, #expected do
        assert_eq(actual[i], expected[i], msg .. " (index " .. i .. ")")
    end
end

-- Helper: spellbook entry as in the existing rotation tests.
local function spell(name)
    return { spellID = 1, name = name, icon = 1, level = 1 }
end

function tests.StartExistsForEveryClass(_, assert_eq)
    local classes = { "WARRIOR", "ROGUE", "HUNTER", "DRUID", "PRIEST",
        "WARLOCK", "PALADIN", "SHAMAN" }
    for _, token in ipairs(classes) do
        local classData = rotations.classes[token]
        assert_eq(type(classData), "table", token .. " has class data")
        assert_eq(type(classData.start), "table", token .. " has a start build")
        assert_eq(classData.start.key, "start", token .. " start key is 'start'")
        local hasNonEmptySingle = false
        for _, band in ipairs(classData.start.bands) do
            if type(band.single) == "table" and #band.single > 0 then
                hasNonEmptySingle = true
            end
        end
        assert_eq(hasNonEmptySingle, true, token .. " start has a non-empty single list")
    end
end

function tests.TreeGroupIndexes(_, assert_eq)
    local expected = {
        WARRIOR = { arms = 1, fury = 2, protection = 3 },
        ROGUE = { assassination = 1, combat = 2, subtlety = 3 },
        HUNTER = { beastmastery = 1, marksmanship = 2, survival = 3 },
        DRUID = { balance = 1, feral = 2 },
        PRIEST = { discipline = 1, holy = 2, shadow = 3 },
        WARLOCK = { affliction = 1, demonology = 2, destruction = 3 },
        PALADIN = { holy = 1, protection = 2, retribution = 3 },
        SHAMAN = { elemental = 1, enhancement = 2, restoration = 3 },
    }
    for token, trees in pairs(expected) do
        for key, group in pairs(trees) do
            local build = findBuild(token, key)
            assert_eq(type(build), "table", token .. "/" .. key .. " build exists")
            assert_eq(type(build.match), "table", token .. "/" .. key .. " has match")
            assert_eq(type(build.match[1]), "table", token .. "/" .. key .. " has match[1]")
            assert_eq(build.match[1].group, group, token .. "/" .. key .. " group index")
            assert_eq(build.match[1].min, 5, token .. "/" .. key .. " min is 5")
            assert_eq(build.match[1].most, true, token .. "/" .. key .. " most is true")
        end
    end
end

function tests.SampleStepLists(_, assert_eq)
    local cases = {
        { token = "WARRIOR", key = "arms", from = 40,
            expected = { "Rend", "Overpower", "Mortal Strike",
                "Spearing Strike", "Slam", "Heroic Strike", "Battle Shout" } },
        { token = "ROGUE", key = "assassination", from = 40,
            expected = { "Shank", "Cold Blood", "Eviscerate", "Mutilate",
                "Slice and Dice" } },
        { token = "HUNTER", key = "survival", from = 30,
            expected = { "Mongoose Bite", "Raptor Strike", "Strider Kick",
                "Immolation Trap", "Hunter's Mark" } },
        { token = "DRUID", key = "balance", from = 30,
            expected = { "Moonfire", "Insect Swarm", "Starfire", "Wrath" } },
        { token = "PRIEST", key = "shadow", from = 40,
            expected = { "Shadow Word: Pain", "Devouring Plague", "Mind Blast",
                "Shadow Word: Death", "Mind Flay", "Vampiric Embrace" } },
        { token = "WARLOCK", key = "affliction", from = 40,
            expected = { "Bane of Agony / Corruption", "Siphon Life", "Wrack",
                "Your assigned curse" } },
        { token = "PALADIN", key = "protection", from = 30,
            expected = { "Holy Shield", "Judgement", "Holy Strike",
                "Consecration", "Seal of Fury", "Righteous Fury" } },
        { token = "SHAMAN", key = "enhancement", from = 40,
            expected = { "Rage of the Farseer", "Flame Shock", "Stormstrike",
                "Lightning Bolt", "Earth Shock", "Windfury Weapon" } },
    }
    for _, case in ipairs(cases) do
        local build = findBuild(case.token, case.key)
        assert_eq(type(build), "table", case.token .. "/" .. case.key .. " build exists")
        local band = findBand(build, case.from)
        assert_eq(type(band), "table",
            case.token .. "/" .. case.key .. " has a band from " .. case.from)
        assert_eq(band.to, 60, case.token .. "/" .. case.key .. " band to is 60")
        expectNames(assert_eq, band.single, case.expected,
            case.token .. "/" .. case.key .. " step names")
    end

    -- Warrior arms extras.
    local arms = findBuild("WARRIOR", "arms")
    local armsBand = findBand(arms, 40)
    for _, step in ipairs(armsBand.single) do
        if step.name == "Battle Shout" then
            assert_eq(step.note, "keep up", "Battle Shout note")
            assert_eq(step.core, nil, "Battle Shout is not core")
        end
        if step.name == "Mortal Strike" then
            assert_eq(step.core, true, "Mortal Strike is core")
        end
    end

    -- Warlock affliction extras.
    local affliction = findBuild("WARLOCK", "affliction")
    local affBand = findBand(affliction, 40)
    assert_eq(type(affBand.single[1].name), "table",
        "first affliction step name is a list")
    local lastStep = affBand.single[#affBand.single]
    assert_eq(lastStep.name, "Your assigned curse", "last affliction step name")
    assert_eq(lastStep.spell, nil, "last affliction step has no spell")
    assert_eq(lastStep.core, nil, "last affliction step is not core")
    assert_eq(lastStep.always, true, "last affliction step has always=true")

    -- Paladin protection aoe list.
    local protection = findBuild("PALADIN", "protection")
    local protBand = findBand(protection, 30)
    expectNames(assert_eq, protBand.aoe, { "Consecration" },
        "PALADIN/protection aoe names")
end

function tests.NoConsensusTreesAreEmpty(_, assert_eq)
    -- PRIEST holy (group 2), level 25: no holy band at 25 (bands start at 40).
    local priest = Skills.RotationFor({
        class = "PRIEST", level = 25,
        spells = { spell("Smite"), spell("Shadow Word: Pain"), spell("Power Word: Shield") },
        talents = { status = "ok", groups = { [101] = 0, [102] = 30, [103] = 0 },
            order = { 101, 102, 103 }, at = 1 },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(priest, nil, "PRIEST holy at level 25 with no band returns nil")

    -- PALADIN holy (group 1), level 25: no holy band at 25 (bands start at 40).
    local paladin = Skills.RotationFor({
        class = "PALADIN", level = 25,
        spells = { spell("Judgement"), spell("Holy Strike"), spell("Seal of Righteousness") },
        talents = { status = "ok", groups = { [201] = 30, [202] = 0, [203] = 0 },
            order = { 201, 202, 203 }, at = 1 },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(paladin, nil, "PALADIN holy at level 25 with no band returns nil")

    -- SHAMAN restoration (group 3), level 25: no restoration band at 25 (bands start at 40).
    local shaman = Skills.RotationFor({
        class = "SHAMAN", level = 25,
        spells = { spell("Lightning Bolt"), spell("Earth Shock"), spell("Rockbiter Weapon"),
            spell("Healing Wave") },
        talents = { status = "ok", groups = { [301] = 0, [302] = 0, [303] = 30 },
            order = { 301, 302, 303 }, at = 1 },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(shaman, nil, "SHAMAN restoration at level 25 with no band returns nil")

    -- WARLOCK demonology (group 2), level 30: demonology bands are 10-24 and 40-60,
    -- so level 30 has no band.
    local warlock = Skills.RotationFor({
        class = "WARLOCK", level = 30,
        spells = { spell("Immolate"), spell("Corruption"), spell("Bane of Agony"),
            spell("Shadow Bolt") },
        talents = { status = "ok", groups = { [401] = 0, [402] = 30, [403] = 0 },
            order = { 401, 402, 403 }, at = 1 },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(warlock, nil, "WARLOCK demonology at level 30 with no band returns nil")

    -- HUNTER marksmanship (group 2), level 15: marksmanship bands start at 20 and the start list ends at 9, so nothing shows.
    local hunter = Skills.RotationFor({
        class = "HUNTER", level = 15,
        spells = { spell("Auto Shot"), spell("Serpent Sting"), spell("Arcane Shot"), spell("Hunter's Mark") },
        talents = { status = "ok", groups = { [601] = 0, [602] = 30, [603] = 0 },
            order = { 601, 602, 603 }, at = 1 },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(hunter, nil, "HUNTER marksmanship at level 15 with no band returns nil")

    -- DRUID has no restoration build at all.
    assert_eq(findBuild("DRUID", "restoration"), nil,
        "DRUID has no restoration build")
end

function tests.FormNameMapping(_, assert_eq)
    assert_eq(Skills.FormName(1), "cat", "form 1 is cat")
    assert_eq(Skills.FormName(5), "bear", "form 5 is bear")
    assert_eq(Skills.FormName(8), "bear", "form 8 is bear")
    assert_eq(Skills.FormName(0), nil, "form 0 is nil")
    assert_eq(Skills.FormName(31), nil, "form 31 is nil")
    assert_eq(Skills.FormName(nil), nil, "nil form is nil")
    assert_eq(Skills.FormName("x"), nil, "string form is nil")
end

function tests.CurrentFormFailsClosed(_, assert_eq)
    assert_eq(Skills.CurrentForm(nil), nil, "nil getter gives nil")
    assert_eq(Skills.CurrentForm(function() error("boom") end), nil,
        "erroring getter gives nil")
    assert_eq(Skills.CurrentForm(function() return 1 end), "cat", "form 1 is cat")
    assert_eq(Skills.CurrentForm(function() return 8 end), "bear", "form 8 is bear")
    assert_eq(Skills.CurrentForm(function() return 0 end), nil, "form 0 is nil")
end

function tests.FeralFormSwitch(_, assert_eq)
    local spellNames = { "Wrath", "Moonfire", "Shifting Power", "Rip", "Rake",
        "Ferocious Bite", "Shred", "Claw", "Primal Bite", "Lacerate", "Maul",
        "Swipe", "Demoralizing Roar" }
    local spells = {}
    for _, name in ipairs(spellNames) do
        spells[#spells + 1] = spell(name)
    end
    local function recordAt(level)
        return {
            class = "DRUID",
            level = level,
            spells = spells,
            talents = { status = "ok", groups = { [201] = 3, [202] = 30, [203] = 0 },
                order = { 201, 202, 203 }, at = 1 },
        }
    end
    local function texts(result)
        local out = {}
        for i, step in ipairs(result.single) do
            out[i] = step.text
        end
        return out
    end
    local function contains(list, value)
        for _, v in ipairs(list) do
            if v == value then
                return true
            end
        end
        return false
    end

    local cat = Skills.RotationFor(recordAt(45),
        { rotations = ns.Rotations, locale = "enUS", form = "cat" })
    assert_eq(type(cat), "table", "cat form gives a result")
    assert_eq(cat.single[1].text, "Shifting Power", "cat first step")
    local catTexts = texts(cat)
    assert_eq(contains(catTexts, "Rip"), true, "cat list contains Rip")
    assert_eq(contains(catTexts, "Rake"), true, "cat list contains Rake")
    assert_eq(contains(catTexts, "Primal Bite"), false, "cat list has no Primal Bite")

    local bear = Skills.RotationFor(recordAt(45),
        { rotations = ns.Rotations, locale = "enUS", form = "bear" })
    assert_eq(type(bear), "table", "bear form gives a result")
    assert_eq(bear.single[1].text, "Primal Bite", "bear first step")
    local bearTexts = texts(bear)
    assert_eq(contains(bearTexts, "Lacerate"), true, "bear list contains Lacerate")
    assert_eq(contains(bearTexts, "Rip"), false, "bear list has no Rip")

    local noForm = Skills.RotationFor(recordAt(45),
        { rotations = ns.Rotations, locale = "enUS", form = nil })
    assert_eq(noForm, nil, "no form gives no result")

    local moonkin = Skills.RotationFor(recordAt(45),
        { rotations = ns.Rotations, locale = "enUS", form = "moonkin" })
    assert_eq(moonkin, nil, "moonkin form gives no result")

    local lowBear = Skills.RotationFor(recordAt(25),
        { rotations = ns.Rotations, locale = "enUS", form = "bear" })
    assert_eq(lowBear, nil, "level 25 bear with no consensus gives nil")
end

function tests.AlwaysStepShows(_, assert_eq)
    local record = {
        class = "WARLOCK",
        level = 45,
        spells = { spell("Bane of Agony"), spell("Corruption"),
            spell("Siphon Life"), spell("Wrack") },
        talents = { status = "ok", groups = { [301] = 31, [302] = 0, [303] = 0 },
            order = { 301, 302, 303 }, at = 1 },
    }
    local result = Skills.RotationFor(record,
        { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(type(result), "table", "affliction result exists")
    local last = result.single[#result.single]
    assert_eq(last.text, "Your assigned curse",
        "always step is shown despite having no spell")

    -- A warlock that knows none of the Affliction spells does not see the
    -- always step in the start list.
    local starter = {
        class = "WARLOCK",
        level = 5,
        spells = { spell("Shadow Bolt") },
        talents = { status = "ok", groups = { [301] = 0, [302] = 0, [303] = 0 },
            order = { 301, 302, 303 }, at = 1 },
    }
    local startResult = Skills.RotationFor(starter,
        { rotations = ns.Rotations, locale = "enUS" })
    if startResult ~= nil then
        for _, step in ipairs(startResult.single) do
            assert_eq(step.text == "Your assigned curse", false,
                "start list does not show the assigned curse step")
        end
    end
end

function tests.StartListOnlyInsideItsRange(_, assert_eq)
    -- Start build with unsupported talents (selects the start build).
    -- PRIEST level 9 is inside the start band (1..9): returns a table.
    local priest9 = Skills.RotationFor({
        class = "PRIEST", level = 9,
        spells = { spell("Smite"), spell("Shadow Word: Pain"), spell("Power Word: Shield") },
        talents = { status = "unsupported" },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(type(priest9), "table", "PRIEST level 9 returns a table")
    assert_eq(priest9.basics, true, "PRIEST level 9 basics is true")
    assert_eq(priest9.single[1].text, "Power Word: Shield",
        "PRIEST level 9 first step is Power Word: Shield")

    -- PRIEST level 10 is outside the start band (1..9): returns nil.
    local priest10 = Skills.RotationFor({
        class = "PRIEST", level = 10,
        spells = { spell("Smite"), spell("Shadow Word: Pain"), spell("Power Word: Shield") },
        talents = { status = "unsupported" },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(priest10, nil, "PRIEST level 10 returns nil")

    -- WARRIOR level 11 is inside the start band (1..11): returns a table.
    local warrior11 = Skills.RotationFor({
        class = "WARRIOR", level = 11,
        spells = { spell("Heroic Strike"), spell("Rend"), spell("Charge"),
            spell("Battle Shout") },
        talents = { status = "unsupported" },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(type(warrior11), "table", "WARRIOR level 11 returns a table")
    assert_eq(warrior11.basics, true, "WARRIOR level 11 basics is true")

    -- WARRIOR level 12 is outside the start band (1..11): returns nil.
    local warrior12 = Skills.RotationFor({
        class = "WARRIOR", level = 12,
        spells = { spell("Heroic Strike"), spell("Rend"), spell("Charge"),
            spell("Battle Shout") },
        talents = { status = "unsupported" },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(warrior12, nil, "WARRIOR level 12 returns nil")

    -- Verify the start band from/to values for every class.
    local nonMage = { WARRIOR = 11, ROGUE = 9, HUNTER = 9, DRUID = 9,
        PRIEST = 9, WARLOCK = 9, PALADIN = 9, SHAMAN = 9 }
    for token, expectedTo in pairs(nonMage) do
        local classData = rotations.classes[token]
        assert_eq(type(classData), "table", token .. " has class data")
        local start = classData.start
        assert_eq(type(start), "table", token .. " has a start build")
        local band = start.bands[1]
        assert_eq(type(band), "table", token .. " start has a first band")
        assert_eq(band.from, 1, token .. " start band from is 1")
        assert_eq(band.to, expectedTo, token .. " start band to is " .. expectedTo)
    end
end

function tests.MageStartUnchanged(_, assert_eq)
    -- MAGE start band stays 1-60.
    local classData = rotations.classes["MAGE"]
    assert_eq(type(classData), "table", "MAGE has class data")
    local start = classData.start
    assert_eq(type(start), "table", "MAGE has a start build")
    local band = start.bands[1]
    assert_eq(type(band), "table", "MAGE start has a first band")
    assert_eq(band.from, 1, "MAGE start band from is 1")
    assert_eq(band.to, 60, "MAGE start band to is 60")

    -- MAGE level 55 with unsupported talents returns a table.
    local mage = Skills.RotationFor({
        class = "MAGE", level = 55,
        spells = { spell("Frostbolt") },
        talents = { status = "unsupported" },
    }, { rotations = ns.Rotations, locale = "enUS" })
    assert_eq(type(mage), "table", "MAGE level 55 returns a table")
    assert_eq(mage.basics, true, "MAGE level 55 basics is true")
    assert_eq(mage.single[1].text, "Frostbolt", "MAGE level 55 first step is Frostbolt")
end

return tests
