local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Load the modules under test into a fresh namespace, in dependency
-- order, the way the game loads them into one shared table. PlanLeft
-- goes last because it reads the others at call time.
local FILES = {
    "MehloSkills/Stock.lua",
    "MehloSkills/Plan.lua",
    "MehloSkills/ProfFormat.lua",
    "MehloSkills/PlanPicks.lua",
    "MehloSkills/PlanModel.lua",
    "MehloSkills/PlanTips.lua",
    "MehloSkills/PlanLeft.lua",
}

local function loadAll()
    local ns2 = {}
    for _, file in ipairs(FILES) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    return ns2
end

-- Four characters, same first name, different surnames and classes, so
-- the painted rows and the not-in-plan sort can both be checked by hand.
local function buildDB()
    local db = {}
    local g1 = F.char(db, "G1", "Mehl", "Oc")
    g1.class = "WARRIOR"
    g1.level = 20
    F.prof(db, "G1", "Blacksmithing", 103, 150)
    F.prof(db, "G1", "Mining", 117, 150)
    F.prof(db, "G1", "Cooking", 53, 75)
    local g2 = F.char(db, "G2", "Mehl", "Oa")
    g2.class = "ROGUE"
    g2.level = 20
    F.prof(db, "G2", "Engineering", 97, 150)
    local g3 = F.char(db, "G3", "Mehl", "Om")
    g3.class = "SHAMAN"
    g3.level = 20
    F.prof(db, "G3", "Herbalism", 99, 150)
    local g4 = F.char(db, "G4", "Mehl", "Od")
    g4.class = "PALADIN"
    g4.level = 19
    return db
end

-- Hand made planner result, no real planner: three picks, one contested
-- item the third pick wants and the first one wins, and no craft rows.
local function buildResult()
    return {
        picks = {
            {
                ok = true,
                guid = "G1",
                profession = "Blacksmithing",
                from = 103,
                target = 123,
                capped = false,
                noSteps = false,
                steps = {
                    { from = 103, to = 115, recipe = "Heavy Grinding Stone",
                        startsAt = 100, minCrafts = 12, known = "yes", needs = {} },
                    { from = 115, to = 123, recipe = "Patterned Bronze Bracers",
                        startsAt = 100, minCrafts = 8, known = "no",
                        needs = { { item = 2841, need = 40 } } },
                },
                gaps = {},
            },
            {
                ok = true,
                guid = "G1",
                profession = "Mining",
                from = 117,
                target = 137,
                capped = false,
                noSteps = false,
                steps = {
                    { from = 117, to = 120, recipe = "Silver Bar",
                        startsAt = 100, minCrafts = 3, known = "yes", needs = {} },
                    { from = 125, to = 137, recipe = "Iron Bar",
                        startsAt = 125, minCrafts = 12, known = "no", needs = {} },
                },
                gaps = { { from = 120, to = 125, reason = "no-step" } },
            },
            {
                ok = true,
                guid = "G2",
                profession = "Engineering",
                from = 97,
                target = 150,
                capped = true,
                noSteps = false,
                steps = {
                    { from = 97, to = 100, recipe = "Coarse Dynamite",
                        startsAt = 90, minCrafts = 3, known = "yes", needs = {} },
                    { from = 105, to = 117, recipe = "Bronze Tube",
                        startsAt = 105, minCrafts = 12, known = "unknown",
                        needs = { { item = 2841, need = 24 } } },
                },
                gaps = {},
            },
        },
        contested = {
            {
                item = 2841,
                first = { pick = 1, guid = "G1", got = 15 },
                later = { pick = 3, guid = "G2", wanted = 24, got = 0 },
            },
        },
        craft = {},
    }
end

local function buildCtx(db)
    return {
        skills = db,
        steps = function(p)
            if p == "Blacksmithing" or p == "Mining" or p == "Engineering" then
                return { { from = 1, to = 2 } }
            end
            return {}
        end,
        levels = 20,
        loggedGuid = "G1",
        selectedGuid = "G1",
        itemName = function() return "Bronze Bar" end,
    }
end

-- The base world every main test renders: the four character db, the
-- hand made result and the ctx wired to plain test name sources.
local function world()
    local db = buildDB()
    local model = { result = buildResult() }
    return loadAll(), buildCtx(db), model, db
end

-- First index of a row with this exact left text, or nil.
local function index(rows, left)
    for i, row in ipairs(rows) do
        if row.left == left then
            return i
        end
    end
    return nil
end

-- How many rows carry this exact left text.
local function count(rows, left)
    local n = 0
    for _, row in ipairs(rows) do
        if row.left == left then
            n = n + 1
        end
    end
    return n
end

-- a. The row order: G1 character row first, then the two G1 picks with
-- their checks, then the G2 block, then the not-in-plan section.
tests.order_and_checks = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    assert_eq(rows[1].left,
        "|cffc79c6eMehl Oc|r|cff808080 (20)|r|cff808080 (you)|r",
        "first row is the logged character, painted and marked")

    local bs = index(rows, "Blacksmithing")
    assert_eq(bs ~= nil, true, "Blacksmithing pick row exists")
    assert_eq(rows[bs].right, "103 to 123", "Blacksmithing range")
    assert_eq(rows[bs].indent, 8, "pick rows indent under the character")
    assert_eq(F.same(rows[bs].check,
        { guid = "G1", profession = "Blacksmithing", checked = true, enabled = true }),
        true, "Blacksmithing check is on and enabled")
    assert_eq(1 < bs, true, "the pick comes after the character row")

    local mn = index(rows, "Mining")
    assert_eq(mn ~= nil, true, "Mining pick row exists")
    assert_eq(rows[mn].right, "117 to 137", "Mining range")
    assert_eq(bs < mn, true, "Blacksmithing block before Mining block")

    local g2 = index(rows, "|cfffff569Mehl Oa|r|cff808080 (20)|r")
    assert_eq(g2 ~= nil, true, "G2 character row exists")
    assert_eq(rows[g2].gap, 6, "non first character rows get gap 6")
    assert_eq(mn < g2, true, "the G2 block comes after the G1 rows")

    local nip = index(rows, "Not in this plan")
    assert_eq(nip ~= nil, true, "the not in plan section exists")
    assert_eq(g2 < nip, true, "the G2 block comes before Not in this plan")
end

-- b. Step rows carry the grey Skill label, the route span, the recipe
-- name and the craft floor, with a singular floor when minCrafts is 1.
tests.step_rows = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local hgs = index(rows, "|cff808080Skill|r 103 to 115  Heavy Grinding Stone")
    assert_eq(hgs ~= nil, true, "the Heavy Grinding Stone row exists")
    assert_eq(rows[hgs].right, "at least 12 crafts", "plural craft floor")
    assert_eq(rows[hgs].indent, 26, "step rows indent under the pick")
    assert_eq(rows[hgs].tip.title, "At least 12 crafts", "floor tip title")

    local sb = index(rows, "|cff808080Skill|r 117 to 120  Silver Bar")
    assert_eq(sb ~= nil, true, "the Silver Bar row exists")
    assert_eq(rows[sb].right, "at least 3 crafts", "Silver Bar craft floor")

    -- A second small model with a single craft step covers the singular.
    local small = {
        result = {
            picks = { {
                ok = true,
                guid = "G1",
                profession = "Blacksmithing",
                from = 103,
                target = 110,
                capped = false,
                noSteps = false,
                steps = { { from = 103, to = 105, recipe = "Rough Stone",
                    startsAt = 100, minCrafts = 1, known = "yes", needs = {} } },
                gaps = {},
            } },
            contested = {},
            craft = {},
        },
    }
    local smallRows = ns2.PlanLeft.Rows(small, ctx)
    local rough = index(smallRows, "|cff808080Skill|r 103 to 105  Rough Stone")
    assert_eq(rough ~= nil, true, "the single craft step row exists")
    assert_eq(smallRows[rough].right, "at least 1 craft", "singular craft floor")
    assert_eq(smallRows[rough].tip.title, "At least 1 craft", "singular tip title")
end

-- c. Learn notes hang under the step they describe: not learned names
-- the startsAt skill, unknown says it is not recorded, known is quiet.
tests.learn_notes = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local bracers = index(rows, "|cff808080Skill|r 115 to 123  Patterned Bronze Bracers")
    assert_eq(bracers ~= nil, true, "the bracers row exists")
    assert_eq(rows[bracers + 1].left, "Not learned. Learn it at skill 100.",
        "not learned note right under the bracers step")

    local iron = index(rows, "|cff808080Skill|r 125 to 137  Iron Bar")
    assert_eq(iron ~= nil, true, "the Iron Bar row exists")
    assert_eq(rows[iron + 1].left, "Not learned. Learn it at skill 125.",
        "not learned note right under the Iron Bar step")

    local tube = index(rows, "|cff808080Skill|r 105 to 117  Bronze Tube")
    assert_eq(tube ~= nil, true, "the Bronze Tube row exists")
    assert_eq(rows[tube + 2].left,
        "Not recorded yet whether it is learned. It is learned at skill 105.",
        "unknown note under the Bronze Tube step, after the contested note")

    local grind = index(rows, "|cff808080Skill|r 103 to 115  Heavy Grinding Stone")
    assert_eq(rows[grind + 1].left, "|cff808080Skill|r 115 to 123  Patterned Bronze Bracers",
        "a known yes step gets no note, the next step follows directly")
end

-- d. The Mining gap renders as one red row between the steps it splits,
-- with a tip that names the range and the far end the plan resumes from.
tests.gap_row = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local gap = index(rows, "|cffff4040Skill 120 to 125|r")
    assert_eq(gap ~= nil, true, "the gap row exists")
    assert_eq(rows[gap].right, "|cffff4040no step in the route|r", "red right text")
    assert_eq(rows[gap].indent, 26, "gap rows indent like steps")
    assert_eq(rows[gap].tip.title, "No step in the route, 120 to 125", "gap tip title")
    assert_eq(string.sub(rows[gap].tip.lines[1], -#("It plans from 125.")),
        "It plans from 125.", "the tip plans from the far end")

    local silver = index(rows, "|cff808080Skill|r 117 to 120  Silver Bar")
    local iron = index(rows, "|cff808080Skill|r 125 to 137  Iron Bar")
    assert_eq(silver < gap, true, "the gap sits after the Silver Bar row")
    assert_eq(gap < iron, true, "the gap sits before the Iron Bar row")
end

-- e. The contested note lands under the first step that needs the item,
-- on the later pick, between the step row and its learn note.
tests.contested_note = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local note = index(rows,
        "|cffc79c6eMehl Oc|r is picked first and gets the Bronze Bar you hold (15).")
    assert_eq(note ~= nil, true, "the contested note exists")
    assert_eq(rows[note].style, "note", "it is a note row")
    assert_eq(rows[note].tip.title, "Bronze Bar", "the tip is titled by the item")

    local tube = index(rows, "|cff808080Skill|r 105 to 117  Bronze Tube")
    assert_eq(note == tube + 1, true, "the note sits directly after the Bronze Tube step")
    assert_eq(rows[note + 1].left,
        "Not recorded yet whether it is learned. It is learned at skill 105.",
        "the learn note follows the contested note")

    local g2 = index(rows, "|cfffff569Mehl Oa|r|cff808080 (20)|r")
    for i = 1, g2 - 1 do
        local text = rows[i].left or ""
        assert_eq(string.find(text, "is picked first and gets the", 1, true), nil,
            "no contested note hangs on any G1 row")
    end
end

-- f. The Engineering cap note exists exactly once, after the block.
tests.cap_line = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local cap = "Stops at 150, the most this character can reach now."
    assert_eq(count(rows, cap), 1, "the cap note appears once")
    local eng = index(rows, "Engineering")
    assert_eq(index(rows, cap) > eng, true, "the cap note comes after the Engineering row")
end

-- g. The selected character's unchecked professions are listed grey, and
-- only for the selected character.
tests.unchecked_professions = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local cooking = index(rows, "|cff808080Cooking|r")
    assert_eq(cooking ~= nil, true, "the grey Cooking row exists")
    assert_eq(F.same(rows[cooking].check,
        { guid = "G1", profession = "Cooking", checked = false, enabled = false }),
        true, "Cooking is unchecked and disabled")
    assert_eq(rows[cooking].right, "|cff80808053 to 73|r",
        "the range comes from RangeFor through Plan.Build and is greyed")
    assert_eq(rows[cooking + 1].left, "No leveling steps for this profession yet.",
        "the exclusion note follows")
    assert_eq(rows[cooking + 1].tip.title, "Cooking", "the note tip names the profession")

    assert_eq(count(rows, "Blacksmithing"), 1,
        "picked professions are not repeated as unchecked rows")

    -- With G2 selected, Cooking belongs to an unlisted character and the
    -- G2 block only repeats what is already picked.
    ctx.selectedGuid = "G2"
    local rows2 = ns2.PlanLeft.Rows(model, ctx)
    assert_eq(index(rows2, "|cff808080Cooking|r"), nil,
        "no Cooking row when another character is selected")
    assert_eq(index(rows2, "Cooking"), nil, "no plain Cooking row either")
    assert_eq(count(rows2, "Engineering"), 1,
        "the G2 block lists Engineering only, already picked")
end

-- h. A selected character with nothing picked is appended with its
-- unchecked professions, and only the truly unlisted stay behind.
tests.selected_without_picks = function(_, assert_eq)
    local ns2, ctx, model = world()
    ctx.selectedGuid = "G3"
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local g3 = index(rows, "|cff0070deMehl Om|r|cff808080 (20)|r")
    assert_eq(g3 ~= nil, true, "the G3 character row exists")

    local herb = index(rows, "|cff808080Herbalism|r")
    assert_eq(herb ~= nil, true, "the grey Herbalism row exists")
    assert_eq(g3 < herb, true, "Herbalism sits under the G3 character row")
    assert_eq(F.same(rows[herb].check,
        { guid = "G3", profession = "Herbalism", checked = false, enabled = false }),
        true, "Herbalism is unchecked and disabled")
    assert_eq(rows[herb + 1].left, "No leveling steps for this profession yet.",
        "the exclusion note follows")

    local nip = index(rows, "Not in this plan")
    assert_eq(nip ~= nil, true, "the not in plan section still exists")
    assert_eq(rows[nip + 1].left, "|cfff58cbaMehl Od|r",
        "only G4 stays unlisted")
end

-- i. The not-in-plan section lists the characters no pick covers, sorted
-- by name, and disappears once every character is listed.
tests.not_in_plan = function(_, assert_eq)
    local ns2, ctx, model = world()
    ctx.selectedGuid = "G1"
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local nip = index(rows, "Not in this plan")
    assert_eq(nip ~= nil, true, "the section header exists")
    assert_eq(rows[nip].right, "|cff808080(unchecked)|r", "grey right text")
    assert_eq(rows[nip].gap, 8, "the section starts with a wider gap")
    assert_eq(rows[nip + 1].left, "|cfff58cbaMehl Od|r, |cff0070deMehl Om|r",
        "the note lists Od before Om, sorted by display name")

    -- Every character covered: the whole section drops out.
    local full = {
        result = {
            picks = {
                { ok = true, guid = "G1", profession = "Blacksmithing",
                    from = 103, target = 123, capped = false, noSteps = true,
                    steps = {}, gaps = {} },
                { ok = true, guid = "G2", profession = "Engineering",
                    from = 97, target = 150, capped = false, noSteps = true,
                    steps = {}, gaps = {} },
                { ok = true, guid = "G3", profession = "Herbalism",
                    from = 99, target = 119, capped = false, noSteps = true,
                    steps = {}, gaps = {} },
                { ok = true, guid = "G4", profession = "Cooking",
                    from = 53, target = 73, capped = false, noSteps = true,
                    steps = {}, gaps = {} },
            },
            contested = {},
            craft = {},
        },
    }
    local rows2 = ns2.PlanLeft.Rows(full, ctx)
    assert_eq(index(rows2, "Not in this plan"), nil,
        "no section when every character is listed")
end

-- j. Damaged inputs degrade to single note rows instead of throwing.
tests.failure_and_empty_states = function(_, assert_eq)
    local ns2, ctx, model = world()

    local failed = ns2.PlanLeft.Rows({ result = nil }, ctx)
    assert_eq(#failed, 1, "a nil result gives exactly one row")
    assert_eq(failed[1].left, "The plan could not be worked out.", "the failure note")

    local empty = ns2.PlanLeft.Rows(model, { skills = {}, steps = ctx.steps,
        loggedGuid = "G1", selectedGuid = "G1", levels = 20 })
    assert_eq(#empty, 1, "an empty save gives exactly one row")
    assert_eq(empty[1].left, "No characters are recorded yet.", "the empty note")

    local noSteps = ns2.PlanLeft.Rows(model, (function()
        local copy = F.copy(ctx)
        copy.steps = nil
        return copy
    end)())
    assert_eq(noSteps[1].style, "warn", "the missing market row is a warn")
    assert_eq(noSteps[1].left,
        "Mehlo Market is not installed. It supplies the leveling steps, "
        .. "so nothing can be planned without it.",
        "the warn row comes first")

    local junk = ns2.PlanLeft.Rows(nil, nil)
    assert_eq(type(junk) == "table", true, "junk input still returns a table")
    assert_eq(junk[1].left, "The plan could not be worked out.",
        "junk input degrades to the failure note")
end

-- k. A pick with no steps shows the exclusion note and neither a gap row
-- nor a cap row, even though its gaps array carries the uncovered span.
tests.nosteps_pick = function(_, assert_eq)
    local ns2, ctx, model, db = world()
    F.prof(db, "G1", "Herbalism", 99, 150)
    model.result.picks[1] = {
        ok = true,
        guid = "G1",
        profession = "Herbalism",
        from = 99,
        target = 119,
        capped = false,
        noSteps = true,
        steps = {},
        gaps = { { from = 99, to = 119, reason = "no-step" } },
    }
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local herb = index(rows, "Herbalism")
    assert_eq(herb ~= nil, true, "the Herbalism pick row exists")
    assert_eq(rows[herb].right, "99 to 119", "the pick range")
    assert_eq(rows[herb].check.checked, true, "the pick is checked")
    assert_eq(rows[herb + 1].left, "No leveling steps for this profession yet.",
        "the exclusion note follows the pick row")
    assert_eq(index(rows, "|cffff4040Skill 99 to 119|r"), nil, "no gap row")
    assert_eq(index(rows, "Stops at 119, the most this character can reach now."), nil,
        "no cap row")
end

-- l. Same first names: the two character rows must differ, so the
-- surnames really are part of the painted left text.
tests.same_first_names = function(_, assert_eq)
    local ns2, ctx, model = world()
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local g1 = index(rows, "|cffc79c6eMehl Oc|r|cff808080 (20)|r|cff808080 (you)|r")
    local g2 = index(rows, "|cfffff569Mehl Oa|r|cff808080 (20)|r")
    assert_eq(g1 ~= nil and g2 ~= nil, true, "both character rows exist")
    assert_eq(rows[g1].left ~= rows[g2].left, true,
        "the two rows differ despite the shared first name")
    assert_eq(string.find(rows[g1].left, "Mehl Oc", 1, true) ~= nil, true,
        "the first row carries the Oc surname")
    assert_eq(string.find(rows[g2].left, "Mehl Oa", 1, true) ~= nil, true,
        "the second row carries the Oa surname")
end

-- The stub PlanModel.Build gives a reached pick: ok, flagged reached,
-- no steps, no gaps, index nil.
local function reachedStub(guid, profession, from, target)
    return {
        ok = true,
        reached = true,
        guid = guid,
        profession = profession,
        from = from,
        target = target,
        steps = {},
        gaps = {},
    }
end

-- A small result with one open pick, so a hand built entries list can
-- mix a reached stub and a real planner pick.
local function openResult()
    return {
        picks = {
            {
                ok = true,
                guid = "G1",
                profession = "Smithing",
                from = 103,
                target = 123,
                capped = false,
                noSteps = false,
                steps = {
                    { from = 103, to = 123, recipe = "Rough Stone",
                        startsAt = 100, minCrafts = 2, known = "yes", needs = {} },
                },
                gaps = {},
            },
        },
        contested = {},
        craft = {},
    }
end

-- m. A reached pick draws its heading with the reached goal text and
-- one note, and no step or gap rows at all.
tests.reached_pick_draws_goal_text = function(_, assert_eq)
    local ns2, ctx = world()
    local model = { result = openResult(), entries = {
        { pick = reachedStub("G1", "Mining", 117, 123), index = nil },
    } }
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local mining = index(rows, "Mining")
    assert_eq(mining ~= nil, true, "the Mining heading exists")
    assert_eq(rows[mining].right, "reached 123", "the heading shows the reached goal")
    assert_eq(F.same(rows[mining].check,
        { guid = "G1", profession = "Mining", checked = true, enabled = true }),
        true, "the reached pick is still checked and enabled")
    assert_eq(rows[mining + 1].left,
        "Goal reached. For a new goal, pick a number or uncheck and check it.",
        "the reached note follows the heading")
    assert_eq(rows[mining + 1].style, "note", "the reached note is a note row")
    assert_eq(rows[mining + 1].indent, 26, "the reached note indents under the pick")
    assert_eq(count(rows, "Goal reached. For a new goal, pick a number or uncheck and check it."), 1,
        "the reached note appears once, right after the heading")
    assert_eq(index(rows, "|cff808080Skill|r 103 to 123  Rough Stone"), nil,
        "a reached pick draws no step rows")
end

-- n. A reached pick and an open pick of the same character draw in
-- entries order, the reached one first, the open one with its steps.
tests.one_reached_one_open_together = function(_, assert_eq)
    local ns2, ctx = world()
    local result = openResult()
    local model = { result = result, entries = {
        { pick = reachedStub("G1", "Mining", 117, 123), index = nil },
        { pick = result.picks[1], index = 1 },
    } }
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local mining = index(rows, "Mining")
    local smithing = index(rows, "Smithing")
    assert_eq(mining ~= nil and smithing ~= nil, true, "both headings exist")
    assert_eq(mining < smithing, true, "the reached pick comes first")
    assert_eq(rows[mining].right, "reached 123", "the reached heading text")
    assert_eq(rows[smithing].right, "103 to 123", "the open heading shows its range")
    local step = index(rows, "|cff808080Skill|r 103 to 123  Rough Stone")
    assert_eq(step ~= nil, true, "the open pick still shows its step rows")
    assert_eq(smithing < step, true, "the step sits under the open heading")
end

-- o. An entries element whose pick is nil is skipped, not drawn and
-- never thrown on.
tests.entries_with_a_nil_pick_are_skipped = function(_, assert_eq)
    local ns2, ctx = world()
    local model = { result = openResult(), entries = {
        { pick = reachedStub("G1", "Mining", 117, 123), index = nil },
        { pick = nil, index = nil },
    } }
    local rows = ns2.PlanLeft.Rows(model, ctx)

    assert_eq(index(rows, "Mining") ~= nil, true,
        "the reached pick before the damaged entry still draws")
    assert_eq(index(rows, "Smithing"), nil,
        "the nil pick draws nothing")
end

-- p. A model without the entries field still draws from result.picks
-- the old way, positions and all.
tests.rows_without_entries_still_work = function(_, assert_eq)
    local ns2, ctx = world()
    local model = { result = buildResult() }
    local rows = ns2.PlanLeft.Rows(model, ctx)

    local mn = index(rows, "Mining")
    assert_eq(mn ~= nil, true, "the Mining pick row exists")
    assert_eq(rows[mn].right, "117 to 137", "the Mining range from result.picks")
    assert_eq(index(rows, "|cff808080Skill|r 125 to 137  Iron Bar") ~= nil, true,
        "the step rows draw as before")
end

return tests
