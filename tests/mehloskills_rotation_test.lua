-- Rotation data layer tests. Loads Data.lua and Rotations.lua into a
-- fresh namespace. CreateFrame is not needed; no event wiring runs here.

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

-- Helper: quick talent record for tests.
local function talents(status, groups, order, at)
    local t = { status = status or "ok" }
    if groups then
        t.groups = {}
        for gid, spent in pairs(groups) do
            t.groups[gid] = spent
        end
    end
    if order then
        t.order = {}
        for _, gid in ipairs(order) do
            t.order[#t.order + 1] = gid
        end
    end
    t.at = at or 1000
    return t
end

-- Rotations.lua provides tree order Arcane=1, Fire=2, Frost=3.
local ORDER = { 101, 102, 103 } -- group ids for Arcane, Fire, Frost

function tests.BuildAutoSelectsArcaneWhenMost(_, assert_eq)
    -- Arcane 30, Fire 5, Frost 0 -> Arcane build.
    local t = talents("ok", { [101] = 30, [102] = 5, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "arcane", "Arcane most points selects Arcane build")
    assert_eq(how, "auto", "selection method is auto")
end

function tests.BuildAutoSelectsFireWhenMost(_, assert_eq)
    -- Fire 20, Arcane 10, Frost 3 -> Fire build.
    local t = talents("ok", { [101] = 10, [102] = 20, [103] = 3 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "fire", "Fire most points selects Fire build")
    assert_eq(how, "auto", "selection method is auto")
end

function tests.BuildAutoSelectsFrostWhenMost(_, assert_eq)
    -- Frost 15, Arcane 5, Fire 4 -> Frost build.
    local t = talents("ok", { [101] = 5, [102] = 4, [103] = 15 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "frost", "Frost most points selects Frost build")
    assert_eq(how, "auto", "selection method is auto")
end

function tests.BuildAutoTieFallsToStart(_, assert_eq)
    -- Arcane 10, Fire 10, Frost 5 -> tie between Arcane and Fire; Auto
    -- fails every most rule, so start build wins.
    local t = talents("ok", { [101] = 10, [102] = 10, [103] = 5 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "start", "a tie falls to start")
    assert_eq(how, "start", "selection method is start")
end

function tests.BuildAutoZeroPointsFallsToStart(_, assert_eq)
    -- Zero points everywhere with status ok.
    local t = talents("ok", { [101] = 0, [102] = 0, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "start", "zero points falls to start")
    assert_eq(how, "start", "selection method is start")
end

function tests.BuildAutoBelowMinFallsToStart(_, assert_eq)
    -- Arcane 4 points, min is 5 -> below min, use start.
    local t = talents("ok", { [101] = 4, [102] = 0, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "start", "below min points falls to start")
    assert_eq(how, "start", "selection method is start")
end

function tests.BuildManualOverride(_, assert_eq)
    -- Arcane has most points, but manual key "fire" overrides.
    local t = talents("ok", { [101] = 30, [102] = 5, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "fire")
    assert_eq(build.key, "fire", "manual key 'fire' selects Fire build")
    assert_eq(how, "manual", "selection method is manual")
end

function tests.BuildManualAutoFallback(_, assert_eq)
    -- manualKey "auto" means auto.
    local t = talents("ok", { [101] = 30, [102] = 5, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "arcane", "manualKey 'auto' selects auto build")
    assert_eq(how, "auto", "selection method is auto")
end

function tests.BuildManualUnknownKeyFallsToAuto(_, assert_eq)
    -- Unknown key "invalid" acts like auto.
    local t = talents("ok", { [101] = 30, [102] = 5, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "invalid")
    assert_eq(build.key, "arcane", "unknown manual key falls to auto")
    assert_eq(how, "auto", "selection method is auto")
end

function tests.BuildUnavailableKeepsPoints(_, assert_eq)
    -- Status unavailable keeps the points, so Arcane still wins.
    local t = talents("unavailable", { [101] = 30, [102] = 5, [103] = 0 }, ORDER)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "arcane", "unavailable uses kept points")
    assert_eq(how, "auto", "selection method is auto")
end

function tests.BuildUnsupportedFallsToStart(_, assert_eq)
    -- Status unsupported has no groups; always fall to start.
    local t = talents("unsupported", nil, nil)
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "start", "unsupported falls to start")
    assert_eq(how, "start", "selection method is start")
end

function tests.BuildNilTalentsFallsToStart(_, assert_eq)
    -- No talents at all (nil).
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, nil, "auto")
    assert_eq(build.key, "start", "nil talents falls to start")
    assert_eq(how, "start", "selection method is start")
end

function tests.BuildStartForNoClassData(_, assert_eq)
    -- Nil classData yields nil build.
    local build, how = Skills.SelectBuild(nil, nil, "auto")
    assert_eq(build, nil, "nil classData returns nil build")
    assert_eq(how, "start", "selection method is start")
end

function tests.RotationForClassWithNoData(_, assert_eq)
    -- A class with no rotation data returns nil.
    local result = Skills.RotationFor({
        class = "DEATHKNIGHT",
        spells = {},
        level = 20,
    }, { rotations = rotations })
    assert_eq(result, nil, "a class with no data returns nil")
end

function tests.RotationForNilRecord(_, assert_eq)
    -- A nil record returns nil.
    assert_eq(Skills.RotationFor(nil, { rotations = rotations }), nil, "nil record returns nil")
end

function tests.TalentStatusCases(_, assert_eq)
    -- TalentStatus returns the status string.
    local rec = { talents = { status = "ok" } }
    assert_eq(Skills.TalentStatus(rec), "ok", "status ok")
    rec.talents.status = "unavailable"
    assert_eq(Skills.TalentStatus(rec), "unavailable", "status unavailable")
    rec.talents.status = "unsupported"
    assert_eq(Skills.TalentStatus(rec), "unsupported", "status unsupported")
    assert_eq(Skills.TalentStatus({}), nil, "no talents returns nil")
    assert_eq(Skills.TalentStatus(nil), nil, "nil record returns nil")
end

function tests.RotationBuildChoicesCases(_, assert_eq)
    -- RotationBuildChoices returns choices with Auto first.
    local choices = Skills.RotationBuildChoices(rotations, "MAGE")
    assert_eq(#choices, 4, "Mage has Auto + 3 builds")
    assert_eq(choices[1].key, "auto", "first choice is Auto")
    assert_eq(choices[1].label, "Auto", "Auto label")
    assert_eq(choices[2].key, "arcane", "second is arcane")
    assert_eq(choices[3].key, "fire", "third is fire")
    assert_eq(choices[4].key, "frost", "fourth is frost")

    -- A class with no data returns empty list.
    local empty = Skills.RotationBuildChoices(rotations, "DEATHKNIGHT")
    assert_eq(#empty, 0, "class with no data returns empty list")
end

function tests.RotationStaleMarker(_, assert_eq)
    -- Unavailable talents mark the result as stale.
    local t = talents("unavailable", { [101] = 30, [102] = 5, [103] = 0 }, ORDER, 500)
    local result = Skills.RotationFor({
        class = "MAGE",
        spells = { { spellID = 133, name = "Fireball", icon = 1, level = 1 } },
        level = 15,
        talents = t,
    }, { rotations = rotations, locale = "enUS" })
    assert_eq(result.stale, true, "unavailable talents mark stale")
    assert_eq(result.unsupported, false, "not unsupported")
    assert_eq(result.talentsAt, 500, "talents at time preserved")
end

function tests.RotationUnsupportedMarker(_, assert_eq)
    -- Unsupported talents mark as unsupported but still use start.
    local result = Skills.RotationFor({
        class = "MAGE",
        spells = { { spellID = 133, name = "Fireball", icon = 1, level = 1 } },
        level = 15,
        talents = { status = "unsupported" },
    }, { rotations = rotations, locale = "enUS" })
    assert_eq(result.unsupported, true, "unsupported talents mark unsupported")
    assert_eq(result.basics, true, "unsupported uses start build")
end

function tests.DataShapeWalk(_, assert_eq)
    -- Walk every entry in Rotations.lua and check the overall shape.
    assert_eq(type(rotations.strings), "table", "strings is a table")
    assert_eq(type(rotations.classes), "table", "classes is a table")

    for classToken, classData in pairs(rotations.classes) do
        assert_eq(type(classToken), "string", "class token is a string: " .. tostring(classToken))
        assert_eq(type(classData), "table", "class data is a table")

        -- Check start build.
        local start = classData.start
        assert_eq(type(start), "table", "start build is a table")
        assert_eq(start.key, "start", "start build key is 'start'")
        assert_eq(type(start.bands), "table", "start build has bands")
        assert_eq(#start.bands, 1, "start build has exactly one band")
        local startBand = start.bands[1]
        assert_eq(type(startBand.from), "number", "start band has from")
        assert_eq(type(startBand.to), "number", "start band has to")
        assert_eq(startBand.from, 1, "start band from is 1")
        assert(startBand.to >= 9 and startBand.to <= 60, "start band to is within 9 to 60")
        assert_eq(type(startBand.single), "table", "start band has single steps")
        assert(#startBand.single > 0, "start band single is non-empty")

        -- Check builds.
        assert_eq(type(classData.builds), "table", "builds is a table")
        for _, build in ipairs(classData.builds) do
            assert_eq(type(build), "table", "each build is a table")
            assert_eq(type(build.key), "string", "build has a string key")
            assert_eq(type(build.label), "string", "build has a string label")

            -- Check match rules.
            assert_eq(type(build.match), "table", "build has a match table")
            assert(#build.match > 0, "build match is non-empty")
            for _, rule in ipairs(build.match) do
                assert_eq(type(rule.group), "number", "match rule has numeric group")
                assert_eq(type(rule.min), "number", "match rule has numeric min")
                assert_eq(rule.most, true, "match rule has most=true")
            end

            -- Check bands.
            assert_eq(type(build.bands), "table", "build has bands")
            assert(#build.bands > 0, "build bands non-empty")
            local prevToByForm = {}
            for _, band in ipairs(build.bands) do
                assert_eq(type(band.from), "number", "band has numeric from")
                assert_eq(type(band.to), "number", "band has numeric to")
                assert(band.from <= band.to, "band from <= to")
                local formKey = band.form or "any"
                assert(band.from > (prevToByForm[formKey] or 0), "bands are ascending and non-overlapping")
                prevToByForm[formKey] = band.to
                if build.byForm then
                    assert(band.form == "cat" or band.form == "bear", "form-aware band names a form")
                else
                    assert(band.form == nil, "plain band has no form")
                end

                -- Check single steps.
                assert_eq(type(band.single), "table", "band has single")
                assert(#band.single > 0, "band single is non-empty")
                for _, step in ipairs(band.single) do
                    -- spell may be nil, number, or list of numbers.
                    if step.spell ~= nil then
                        if type(step.spell) == "table" then
                            for _, id in ipairs(step.spell) do
                                assert_eq(type(id), "number", "spell list elements are numbers")
                            end
                        else
                            assert_eq(type(step.spell), "number", "spell id is a number")
                        end
                    end
                    -- name may be string or list of strings.
                    if type(step.name) == "table" then
                        for _, n in ipairs(step.name) do
                            assert_eq(type(n), "string", "name list elements are strings")
                        end
                    else
                        assert_eq(type(step.name), "string", "step name is a string")
                    end
                    -- note is nil or string.
                    if step.note ~= nil then
                        assert_eq(type(step.note), "string", "step note is a string")
                    end
                    -- core is nil or true.
                    if step.core ~= nil then
                        assert_eq(step.core, true, "core is true when present")
                    end

                    -- Either-or lists must have equal length.
                    if type(step.spell) == "table" and type(step.name) == "table" then
                        assert_eq(#step.spell, #step.name, "either-or spell and name lists have equal length")
                    end
                end

                -- Check aoe steps (may be empty).
                assert_eq(type(band.aoe), "table", "band has aoe")
                for _, step in ipairs(band.aoe) do
                    if step.spell ~= nil then
                        if type(step.spell) == "table" then
                            for _, id in ipairs(step.spell) do
                                assert_eq(type(id), "number", "aoe spell list elements are numbers")
                            end
                        else
                            assert_eq(type(step.spell), "number", "aoe spell id is a number")
                        end
                    end
                    if type(step.name) == "table" then
                        for _, n in ipairs(step.name) do
                            assert_eq(type(n), "string", "aoe name list elements are strings")
                        end
                    else
                        assert_eq(type(step.name), "string", "aoe step name is a string")
                    end
                    if step.note ~= nil then
                        assert_eq(type(step.note), "string", "aoe step note is a string")
                    end
                    if step.core ~= nil then
                        assert_eq(step.core, true, "aoe core is true when present")
                    end
                    if type(step.spell) == "table" and type(step.name) == "table" then
                        assert_eq(#step.spell, #step.name, "aoe either-or lists have equal length")
                    end
                end
            end
        end
    end
end

function tests.RotationSimplifiedFallback(_, assert_eq)
    -- Test band fallback: Arcane 25-29 needs Arcane Wrath (core, unknown).
    -- Arcane 20-24 needs Arcane Blast (core, known by name). Arcane Blast
    -- is name-only; on enUS it matches. The 20-24 band is one down, so
    -- the result is simplified, not basics.
    local record = {
        class = "MAGE",
        level = 25,
        spells = {
            { spellID = 999, name = "Arcane Blast", icon = 1, level = 20 },
            { spellID = 5143, name = "Arcane Missiles", icon = 2, level = 10 },
            { spellID = 2136, name = "Fire Blast", icon = 3, level = 10 },
        },
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "result exists after fallback")
    assert_eq(result.simplified, true, "fallback marks simplified")
    assert_eq(result.basics, false, "not basics")
    -- Should use the 20-24 band (one below 25-29 for Arcane).
    assert_eq(result.band.from, 20, "falls to the 20-24 band")
    assert_eq(result.band.to, 24, "falls to the 20-24 band")
    -- Title should contain "simplified".
    assert(string.find(result.title, "simplified") ~= nil, "title contains 'simplified'")
end

function tests.RotationFallbackToStart(_, assert_eq)
    -- Both the current band and one band down fail; fall back to start.
    -- At level 20, Arcane 20-24 needs Arcane Blast (core, unknown).
    -- Arcane 10-19 needs Fireball (core, unknown). Only Frostbolt (id 116)
    -- is known. The start band has either-or {Frostbolt, Fireball} core
    -- and Frostbolt matches.
    local record = {
        class = "MAGE",
        level = 20,
        spells = {
            { spellID = 116, name = "Frostbolt", icon = 1, level = 4 },
        },
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "result exists after fallback to start")
    assert_eq(result.basics, true, "basics after fallback to start")
    assert_eq(result.simplified, false, "not simplified")
    assert_eq(result.title, "Priority (basics)", "title is Priority (basics)")
    assert_eq(#result.single, 1, "only the core step survives with just Frostbolt")
    assert_eq(result.single[1].text, "Frostbolt", "single step text is Frostbolt")
end

function tests.RotationNeverTwoBandsDown(_, assert_eq)
    -- Construct a 3-band fixture where only the lowest band is usable.
    -- The code should go to start, not the lowest band.
    local testRots = {
        strings = {},
        classes = {
            MAGE = {
                start = {
                    key = "start",
                    bands = {
                        { from = 1, to = 60, single = {
                            { spell = 133, name = "Fireball", core = true },
                        } },
                    },
                },
                builds = {
                    {
                        key = "test",
                        label = "Test",
                        match = { { group = 1, min = 1, most = true } },
                        bands = {
                            { from = 40, to = 60, single = {
                                { spell = 99999, name = "UnknownCore", core = true },
                                { spell = 99998, name = "OtherCore", core = true },
                            } },
                            { from = 20, to = 39, single = {
                                { spell = 99999, name = "UnknownCore", core = true },
                            } },
                            { from = 1, to = 19, single = {
                                { spell = 99999, name = "UnknownCore", core = true },
                            } },
                        },
                    },
                },
            },
        },
    }
    local record = {
        class = "MAGE",
        level = 50,
        spells = { { spellID = 133, name = "Fireball", icon = 1, level = 6 } },
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, { rotations = testRots, locale = "enUS" })
    assert_eq(result ~= nil, true, "result exists")
    assert_eq(result.basics, true, "goes to start, not the lowest band")
    assert_eq(result.title, "Priority (basics)", "title is basics")
end

function tests.RotationLocaleNonEnglishDropsNameOnly(_, assert_eq)
    -- On deDE, a name-only step (spell = nil) is dropped. The Arcane
    -- build's 20-24 band has Arcane Blast as a core name-only step,
    -- so it should fail and fall to the 10-19 band where Fireball is
    -- known by its id.
    local record = {
        class = "MAGE",
        level = 24,
        spells = {
            { spellID = 133, name = "Fireball", icon = 1, level = 6 },
            { spellID = 5143, name = "Arcane Missiles", icon = 2, level = 10 },
            { spellID = 2136, name = "Fire Blast", icon = 3, level = 10 },
        },
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    -- "deDE" locale: name-only steps like Arcane Blast (unknown id)
    -- cannot match, so the 20-24 band core step is unknown -> fallback.
    -- But the 10-19 band has Fireball (id 133) which is known via id.
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = "deDE",
        nameOf = function(id)
            if id == 133 then return "Fireball" end
            if id == 5143 then return "Arcane Missiles" end
            if id == 2136 then return "Fire Blast" end
            return nil
        end,
    })
    assert_eq(result ~= nil, true, "deDE result exists after fallback")
    assert_eq(result.simplified, true, "deDE falls to simplified")
end

function tests.RotationLocaleEnglishMatchesByName(_, assert_eq)
    -- On enUS, a name-only step matches even without an id.
    local record = {
        class = "MAGE",
        level = 20,
        spells = {
            { spellID = 999, name = "Arcane Blast", icon = 1, level = 20 },
            { spellID = 5143, name = "Arcane Missiles", icon = 2, level = 10 },
            { spellID = 2136, name = "Fire Blast", icon = 3, level = 10 },
        },
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    -- enUS locale: "Arcane Blast" matches by name even though the id
    -- (999 vs nil) differs.
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "enUS result exists")
    assert_eq(result.simplified, false, "no fallback needed on enUS")
    assert_eq(result.band.from, 20, "uses the 20-24 band")
end

function tests.EitherOrOnlyFireballKnown(_, assert_eq)
    -- The start build has an either-or step {Frostbolt, Fireball} (core),
    -- plus Fire Blast (non-core) and Shoot (non-core). Only Fireball is
    -- known. The core step survives as "Fireball"; Fire Blast and Shoot
    -- are unknown so they drop.
    local record = {
        class = "MAGE",
        level = 10,
        spells = {
            { spellID = 133, name = "Fireball", icon = 135828, level = 6 },
        },
        talents = { status = "ok", groups = { [101] = 0, [102] = 0, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "either-or result exists")
    -- Only the core step survives (Fire Blast and Shoot are unknown).
    assert_eq(#result.single, 1, "only the core step survives with just Fireball known")
    assert_eq(result.single[1].text, "Fireball", "only Fireball shown")
    assert_eq(result.single[1].spellID, 133, "Fireball id shown")
    assert_eq(result.single[1].icon, 135828, "Fireball icon shown")
end

function tests.EitherOrBothKnown(_, assert_eq)
    -- The start build has an either-or step {Frostbolt, Fireball}.
    -- Both are known, so text is "Frostbolt / Fireball".
    local record = {
        class = "MAGE",
        level = 10,
        spells = {
            { spellID = 116, name = "Frostbolt", icon = 135846, level = 4 },
            { spellID = 133, name = "Fireball", icon = 135828, level = 6 },
        },
        talents = { status = "ok", groups = { [101] = 0, [102] = 0, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "either-or both known result exists")
    assert_eq(result.single[1].text, "Frostbolt / Fireball", "both shown with separator")
end

function tests.ManualBuildOverrideInTitle(_, assert_eq)
    -- Arcane-heavy character with manual key "fire" yields a Fire build
    -- title. The Fire 10-19 band needs Fireball (known) so it works.
    local record = {
        class = "MAGE",
        level = 15,
        spells = {
            { spellID = 133, name = "Fireball", icon = 1, level = 6 },
        },
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
        rotationBuild = "fire",
    }
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "manual build override result exists")
    assert_eq(result.how, "manual", "selection method is manual")
    local expected = string.sub(result.title, 1, 14)
    assert_eq(expected, "Priority (Fire", "title starts with 'Priority (Fire'")
end

function tests.NonCoreUnknownStepDropsWithNote(_, assert_eq)
    -- A non-core Fire Blast (note "to finish") should show when known,
    -- and a non-core Shoot with note "when out of mana" should show
    -- when known. If not known, the step drops with its note.
    local record = {
        class = "MAGE",
        level = 10,
        spells = {
            { spellID = 116, name = "Frostbolt", icon = 1, level = 4 },
            { spellID = 133, name = "Fireball", icon = 2, level = 6 },
            { spellID = 2136, name = "Fire Blast", icon = 3, level = 10 },
            -- Shoot (5019) not known, so it should drop.
        },
        talents = { status = "ok", groups = { [101] = 0, [102] = 0, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "non-core drop result exists")
    -- Fire Blast (non-core, known) should be present with its note.
    local hasFireBlastWithNote = false
    for _, step in ipairs(result.single) do
        if step.text == "Fire Blast" and step.note == "to finish" then
            hasFireBlastWithNote = true
        end
        -- Shoot should not appear at all.
        if step.text == "Shoot" then
            assert_eq(true, false, "Shoot should not appear (not known)")
        end
    end
    assert_eq(hasFireBlastWithNote, true, "Fire Blast present with its note")
end

-- S5 fold: either-or display uses localized names from nameOf.
function tests.LocalizedEitherOrDisplay(_, assert_eq)
    -- Start build has either-or {Frostbolt, Fireball} (core).
    -- nameOf returns German names: "Frostblitz" for 116, "Feuerball" for 133.
    -- The spellbook has "Frostblitz" (German locale). The stepKnown check
    -- matches "Frostblitz" against the book, and stepDisplayText should
    -- show "Frostblitz" (not "Frostbolt") as the display text.
    local record = {
        class = "MAGE",
        level = 10,
        spells = {
            { spellID = 116, name = "Frostblitz", icon = 135846, level = 4 },
        },
        talents = { status = "ok", groups = { [101] = 0, [102] = 0, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local nameOf = function(id)
        if id == 116 then return "Frostblitz" end
        if id == 133 then return "Feuerball" end
        return nil
    end
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = "deDE",
        nameOf = nameOf,
    })
    assert_eq(result ~= nil, true, "localized either-or result exists")
    assert_eq(#result.single, 1, "one known step (Frostblitz)")
    assert_eq(result.single[1].text, "Frostblitz", "display text uses localized name from nameOf")
    assert_eq(result.single[1].spellID, 116, "spell id is Frostbolt's id")
end

function tests.LocalizedEitherOrBothKnown(_, assert_eq)
    -- Both Frostblitz and Feuerball are known; display should show
    -- "Frostblitz / Feuerball".
    local record = {
        class = "MAGE",
        level = 10,
        spells = {
            { spellID = 116, name = "Frostblitz", icon = 135846, level = 4 },
            { spellID = 133, name = "Feuerball", icon = 135828, level = 6 },
        },
        talents = { status = "ok", groups = { [101] = 0, [102] = 0, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local nameOf = function(id)
        if id == 116 then return "Frostblitz" end
        if id == 133 then return "Feuerball" end
        return nil
    end
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = "deDE",
        nameOf = nameOf,
    })
    assert_eq(result ~= nil, true, "localized both known result exists")
    assert_eq(result.single[1].text, "Frostblitz / Feuerball", "both shown with localized names")
end

function tests.LocalizedEnglishNameFallbackWhenNameOfNil(_, assert_eq)
    -- Without nameOf, the English name is used for display.
    local record = {
        class = "MAGE",
        level = 10,
        spells = {
            { spellID = 116, name = "Frostbolt", icon = 135846, level = 4 },
        },
        talents = { status = "ok", groups = { [101] = 0, [102] = 0, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = "enUS",
    })
    assert_eq(result ~= nil, true, "no nameOf result exists")
    assert_eq(result.single[1].text, "Frostbolt", "English name shown when nameOf is nil")
end

-- S6 fold: scalar step display uses localized name from nameOf.
-- Uses the Fire build's 10-19 band which has scalar steps (single id/name).
function tests.LocalizedScalarStepDisplayName(_, assert_eq)
    -- The Fire build has scalar step Fireball (133, name "Fireball") as core.
    -- nameOf returns a German name "Feuerball" for id 133.
    -- The step's display text should be "Feuerball", not "Fireball".
    local record = {
        class = "MAGE",
        level = 15,
        spells = {
            { spellID = 133, name = "Feuerball", icon = 135828, level = 6 },
        },
        talents = { status = "ok", groups = { [101] = 5, [102] = 30, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    local nameOf = function(id)
        if id == 133 then return "Feuerball" end
        if id == 2136 then return "Fire Blast" end
        return nil
    end
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = "deDE",
        nameOf = nameOf,
    })
    assert_eq(result ~= nil, true, "localized scalar step result exists")
    assert_eq(result.build.key, "fire", "fire build selected for scalar test")
    assert_eq(result.single[1].text, "Feuerball",
        "scalar step display uses localized name from nameOf")
    assert_eq(result.single[1].spellID, 133, "spell id preserved for scalar step")
end

function tests.LocalizedScalarStepDisplayUsesEnglishNameWithEnUS(_, assert_eq)
    -- On enUS locale, when nameOf is absent, the English name is used.
    -- Use Fire build with scalar step Fireball (133) as core.
    local record = {
        class = "MAGE",
        level = 15,
        spells = {
            { spellID = 133, name = "Fireball", icon = 135828, level = 6 },
            { spellID = 2136, name = "Fire Blast", icon = 3, level = 10 },
        },
        talents = { status = "ok", groups = { [101] = 5, [102] = 30, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
    }
    -- Without nameOf, the English name from data is used for both matching and display.
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = "enUS",
    })
    assert_eq(result ~= nil, true, "enUS scalar result exists")
    assert_eq(result.build.key, "fire", "fire build selected")
    assert_eq(result.single[1].text, "Fireball",
        "scalar step shows English name on enUS without nameOf")
end

-- A record with no numeric level answers nil instead of raising: the
-- level is missing entirely, or it is a string like the saved ones.
function tests.RotationForRecordWithoutNumericLevel(_, assert_eq)
    local options = { rotations = rotations, locale = "enUS" }
    assert_eq(Skills.RotationFor({ class = "MAGE", spells = {} }, options), nil,
        "a record with no level returns nil")
    assert_eq(
        Skills.RotationFor({ class = "MAGE", spells = {}, level = "7" }, options),
        nil, "a string level reads as no level")
end

return tests