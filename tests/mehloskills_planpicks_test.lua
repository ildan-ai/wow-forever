local ns = ...

-- The saved choices for the Plan tab: which characters' professions the
-- plan covers and how many levels a plan spans. The module does not
-- exist yet, so every test fails until MehloSkills/PlanPicks.lua lands.

-- A fresh module per test, because each test builds its own saved data
-- and no module state should leak between tests.
local function loadPlanPicks()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/PlanPicks.lua")
    assert(chunk, "cannot load MehloSkills/PlanPicks.lua")
    chunk("MehloSkills", ns2)
    local PlanPicks = ns2.PlanPicks
    assert(type(PlanPicks) == "table", "PlanPicks.lua did not define ns.PlanPicks")
    return ns2, PlanPicks
end

-- Two saved characters: A knows three professions, B only Mining.
local function skillsFixture()
    return {
        characters = {
            A = { professions = { Mining = {}, Smithing = {}, Cooking = {} } },
            B = { professions = { Mining = {} } },
        },
    }
end

-- Mining and Smithing have steps, Cooking does not.
local function stepsFixture(p)
    if p == "Mining" or p == "Smithing" then
        return { { from = 1, to = 2 } }
    end
    return {}
end

-- Compare an array of picks field by field against plain guid and
-- profession pairs, so a shared reference or extra field cannot hide.
local function assertPicksEqual(assert_eq, picks, pairsWanted, message)
    assert_eq(type(picks), "table", message .. ": the answer is a table")
    assert_eq(#picks, #pairsWanted, message .. ": the pick count")
    for i, wanted in ipairs(pairsWanted) do
        local pick = picks[i]
        assert_eq(type(pick), "table", message .. ": pick " .. i .. " is a table")
        assert_eq(pick.guid, wanted[1], message .. ": pick " .. i .. " guid")
        assert_eq(pick.profession, wanted[2], message .. ": pick " .. i .. " profession")
    end
end

-- One character whose professions carry skill and max values, so a
-- goal can be computed against real numbers.
local function skilledFixture(miningSkill, smithingSkill)
    return {
        characters = {
            A = { professions = {
                Mining = { skill = miningSkill or 100, max = 150 },
                Smithing = { skill = smithingSkill or 50, max = 75 },
            } },
        },
    }
end

-- Compare picks field by field including the goal, where a nil goal
-- in the wanted list means the pick must carry no goal at all.
local function assertGoalPicksEqual(assert_eq, picks, wanted, message)
    assert_eq(type(picks), "table", message .. ": the answer is a table")
    assert_eq(#picks, #wanted, message .. ": the pick count")
    for i, wanted in ipairs(wanted) do
        local pick = picks[i]
        assert_eq(type(pick), "table", message .. ": pick " .. i .. " is a table")
        assert_eq(pick.guid, wanted.guid, message .. ": pick " .. i .. " guid")
        assert_eq(pick.profession, wanted.profession, message .. ": pick " .. i .. " profession")
        assert_eq(pick.goal, wanted.goal, message .. ": pick " .. i .. " goal")
    end
end

-- Build two checked picks with goals on an otherwise empty list,
-- checking order first, so goal tests start from a known state.
local function twoCheckedPicks(assert_eq, PlanPicks, skills)
    local settings = { planPicks = {} }
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", true),
        true, "the base state Mining pick is set")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Smithing", true),
        true, "the base state Smithing pick is set")
    return settings
end

local tests = {}

function tests.PlanPicksLevels(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    assert_eq(PlanPicks.Levels(nil), 20, "no settings gives the default")
    assert_eq(PlanPicks.Levels({}), 20, "empty settings gives the default")
    assert_eq(PlanPicks.Levels({ planLevels = 10 }), 10, "a saved choice comes back")
    assert_eq(PlanPicks.Levels({ planLevels = 7 }), 20, "a non choice gives the default")
    assert_eq(PlanPicks.Levels({ planLevels = "10" }), 20,
        "a numeric string is not a choice")
    assert_eq(PlanPicks.Levels({ planLevels = 50 }), 50, "the largest choice comes back")
end

function tests.PlanPicksSetLevels(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local settings = {}
    assert_eq(PlanPicks.SetLevels(settings, 5), true, "a choice is stored")
    assert_eq(settings.planLevels, 5, "the choice was saved")
    local refused = {}
    assert_eq(PlanPicks.SetLevels(refused, 6), false, "a non choice is refused")
    assert_eq(refused.planLevels, nil, "a refused call stores nothing")
    assert_eq(PlanPicks.SetLevels(nil, 5), false, "no settings is refused")
end

function tests.PlanPicksHasSteps(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    assert_eq(PlanPicks.HasSteps(stepsFixture, "Mining"), true,
        "a profession with steps has steps")
    assert_eq(PlanPicks.HasSteps(stepsFixture, "Cooking"), false,
        "an empty step list means no steps")
    assert_eq(PlanPicks.HasSteps(nil, "Mining"), false,
        "no steps source means no steps")
    assert_eq(PlanPicks.HasSteps(function()
        error("boom")
    end, "Mining"), false, "an erroring steps source means no steps")
    assert_eq(PlanPicks.HasSteps(function()
        return "x"
    end, "Mining"), false, "a steps source returning a string means no steps")
end

function tests.PlanPicksFirstUseDefault(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    local settings = {}
    -- Cooking has no steps, so only Mining and Smithing are picked, in
    -- ascending name order.
    assertPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture),
        { { "A", "Mining" }, { "A", "Smithing" } }, "the first use default for A")
    assert_eq(settings.planPicks, nil, "Active does not create planPicks")
    assertPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "Z", stepsFixture),
        {}, "an unknown guid gives no picks")
    assertPicksEqual(assert_eq, PlanPicks.Active(settings, skills, nil, stepsFixture),
        {}, "no logged guid gives no picks")
end

function tests.PlanPicksDamagedSettings(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    -- A damaged saved list falls back to the first use default.
    assertPicksEqual(assert_eq,
        PlanPicks.Active({ planPicks = "junk" }, skills, "A", stepsFixture),
        { { "A", "Mining" }, { "A", "Smithing" } },
        "a string planPicks gives the default")
    assertPicksEqual(assert_eq, PlanPicks.Active(nil, skills, "A", stepsFixture),
        { { "A", "Mining" }, { "A", "Smithing" } },
        "no settings gives the default")
    -- Junk entries inside the saved list are skipped silently.
    assertPicksEqual(assert_eq,
        PlanPicks.Active({ planPicks = {
            5, "x", { guid = 1 }, { guid = "A" }, { guid = "A", profession = "Mining" },
        } }, skills, "A", stepsFixture),
        { { "A", "Mining" } }, "junk entries are skipped")
    -- Damaged saved data gives no picks at all.
    assertPicksEqual(assert_eq, PlanPicks.Active({}, nil, "A", stepsFixture),
        {}, "no skills gives no picks")
    assertPicksEqual(assert_eq, PlanPicks.Active({}, { characters = "x" }, "A", stepsFixture),
        {}, "a characters field that is not a table gives no picks")
end

function tests.PlanPicksSavedListFiltering(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    -- A pick for a character that is gone no longer shows.
    local gone = { planPicks = { { guid = "GONE", profession = "Mining" },
        { guid = "B", profession = "Mining" } } }
    assertPicksEqual(assert_eq, PlanPicks.Active(gone, skills, "A", stepsFixture),
        { { "B", "Mining" } }, "a pick for a deleted character is ignored again")
    local staleProfession = { planPicks = { { guid = "B", profession = "Smithing" } } }
    assertPicksEqual(assert_eq, PlanPicks.Active(staleProfession, skills, "A", stepsFixture),
        {}, "a pick for a gone profession is ignored")
    local doubled = { planPicks = { { guid = "A", profession = "Mining" },
        { guid = "A", profession = "Mining" } } }
    assertPicksEqual(assert_eq, PlanPicks.Active(doubled, skills, "A", stepsFixture),
        { { "A", "Mining" } }, "duplicates keep the first")
end

function tests.PlanPicksSetOnAtFirstUse(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    local settings = {}
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "B", "Mining", true),
        true, "setting a pick on at first use works")
    assertPicksEqual(assert_eq, settings.planPicks,
        { { "A", "Mining" }, { "A", "Smithing" }, { "B", "Mining" } },
        "the default was materialized and B appended at the end")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "B", "Mining", true),
        false, "setting the same pick on again is refused")
    assertPicksEqual(assert_eq, settings.planPicks,
        { { "A", "Mining" }, { "A", "Smithing" }, { "B", "Mining" } },
        "a refused call changes nothing")
end

function tests.PlanPicksSetOff(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    -- Build the state from test 7: the default plus B Mining.
    local settings = {}
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "B", "Mining", true),
        true, "the base state is built")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", false),
        true, "removing a present pick works")
    assertPicksEqual(assert_eq, settings.planPicks,
        { { "A", "Smithing" }, { "B", "Mining" } },
        "the removed pick is gone from the save")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Cooking", false),
        false, "removing an absent pick is refused")
    -- Removing every pick one by one leaves an empty saved list, and
    -- the first use default must not come back after that.
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Smithing", false),
        true, "removing the second pick works")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "B", "Mining", false),
        true, "removing the last pick works")
    assert_eq(type(settings.planPicks), "table", "the saved list is still a table")
    assert_eq(#settings.planPicks, 0, "the saved list is empty")
    assertPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture),
        {}, "an empty saved list keeps the default away")
end

function tests.PlanPicksSetRefusals(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    -- A profession without steps, a deleted character, a missing on
    -- flag, a junk on flag and missing settings are all refused.
    local fresh = {}
    assert_eq(PlanPicks.Set(fresh, skills, "A", stepsFixture, "A", "Cooking", true),
        false, "a profession without steps is refused")
    assert_eq(PlanPicks.Set(fresh, skills, "A", stepsFixture, "GONE", "Mining", true),
        false, "a deleted character is refused")
    assert_eq(PlanPicks.Set(fresh, skills, "A", stepsFixture, "B", "Mining", nil),
        false, "a missing on flag is refused")
    assert_eq(PlanPicks.Set(fresh, skills, "A", stepsFixture, "B", "Mining", "yes"),
        false, "a junk on flag is refused")
    assert_eq(PlanPicks.Set(nil, skills, "A", stepsFixture, "B", "Mining", true),
        false, "no settings is refused")
    assert_eq(fresh.planPicks, nil, "a refused call stores nothing")
end

function tests.PlanPicksSetOrderIsCheckOrder(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skillsFixture()
    -- The order picks are checked in is the order they are saved in.
    local settings = { planPicks = {} }
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "B", "Mining", true),
        true, "the first pick is set")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Smithing", true),
        true, "the second pick is set")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", true),
        true, "the third pick is set")
    assertPicksEqual(assert_eq, settings.planPicks,
        { { "B", "Mining" }, { "A", "Smithing" }, { "A", "Mining" } },
        "the saved order is the check order")
end

function tests.goal_is_skill_plus_levels_when_checked(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    -- An empty saved list means no first use default, so each check
    -- really adds a pick with the skill at that moment plus 20.
    local settings = { planPicks = {} }
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", true),
        true, "Mining is checked")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Smithing", true),
        true, "Smithing is checked")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = 120 },
        { guid = "A", profession = "Smithing", goal = 70 },
    }, "each goal is skill plus levels at check time")
    -- The saved copies carry the same goals.
    assert_eq(settings.planPicks[1].goal, 120, "the saved Mining goal")
    assert_eq(settings.planPicks[2].goal, 70, "the saved Smithing goal")
end

function tests.goal_unchanged_when_skill_rises(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    local settings = twoCheckedPicks(assert_eq, PlanPicks, skills)
    -- The character trains, but a saved goal stays where it was put.
    skills.characters.A.professions.Mining.skill = 130
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = 120 },
        { guid = "A", profession = "Smithing", goal = 70 },
    }, "a risen skill does not move a saved goal")
end

function tests.set_levels_resets_all_goals(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    local settings = twoCheckedPicks(assert_eq, PlanPicks, skills)
    assert_eq(PlanPicks.SetLevels(settings, 50, skills, "A", stepsFixture),
        true, "a new level count is accepted")
    assert_eq(settings.planLevels, 50, "the level count was saved")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = 150 },
        { guid = "A", profession = "Smithing", goal = 100 },
    }, "both goals are skill plus the new count")
    -- The skills rise, then the same count is chosen again: the goals
    -- still reset, because the goal is skill now plus the count.
    skills.characters.A.professions.Mining.skill = 110
    skills.characters.A.professions.Smithing.skill = 60
    assert_eq(PlanPicks.SetLevels(settings, 50, skills, "A", stepsFixture),
        true, "choosing the same count again is accepted")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = 160 },
        { guid = "A", profession = "Smithing", goal = 110 },
    }, "the same count resets the goals against the risen skills")
end

function tests.unchecking_and_checking_again_resets_one_goal(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    local settings = twoCheckedPicks(assert_eq, PlanPicks, skills)
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", false),
        true, "Mining is unchecked")
    skills.characters.A.professions.Mining.skill = 130
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", true),
        true, "Mining is checked again")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Smithing", goal = 70 },
        { guid = "A", profession = "Mining", goal = 150 },
    }, "only the rechecked pick got a fresh goal")
end

function tests.ensure_gives_default_picks_a_goal_once(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    local settings = {}
    -- The first use default is virtual, so its picks carry no goal.
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = nil },
        { guid = "A", profession = "Smithing", goal = nil },
    }, "the default picks have no goal yet")
    assert_eq(PlanPicks.Ensure(settings, skills, "A", stepsFixture),
        true, "the first Ensure saves")
    assertGoalPicksEqual(assert_eq, settings.planPicks, {
        { guid = "A", profession = "Mining", goal = 120 },
        { guid = "A", profession = "Smithing", goal = 70 },
    }, "the default was materialized with goals")
    assert_eq(PlanPicks.Ensure(settings, skills, "A", stepsFixture),
        false, "the second Ensure has nothing to add")
    -- A risen skill must not move an existing goal, even on Ensure.
    skills.characters.A.professions.Mining.skill = 130
    assert_eq(PlanPicks.Ensure(settings, skills, "A", stepsFixture),
        false, "a third Ensure still has nothing to add")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = 120 },
        { guid = "A", profession = "Smithing", goal = 70 },
    }, "the goals are identical after the skill rose")
end

function tests.ensure_fills_a_damaged_goal(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    -- Five professions for A with steps for all of them, and B Mining
    -- carrying the one valid goal that must be kept.
    local skills = {
        characters = {
            A = { professions = {
                Mining = { skill = 100, max = 150 },
                Smithing = { skill = 50, max = 75 },
                Cooking = { skill = 10, max = 20 },
                Herbalism = { skill = 30, max = 40 },
                Alchemy = { skill = 20, max = 30 },
            } },
            B = { professions = { Mining = { skill = 7, max = 10 } } },
        },
    }
    local function stepsAll()
        return { {} }
    end
    local settings = { planPicks = {
        { guid = "A", profession = "Mining", goal = "x" },
        { guid = "A", profession = "Smithing", goal = -3 },
        { guid = "A", profession = "Cooking", goal = 1.5 },
        { guid = "A", profession = "Herbalism", goal = math.huge },
        { guid = "A", profession = "Alchemy", goal = 0 / 0 },
        { guid = "B", profession = "Mining", goal = 55 },
    } }
    assert_eq(PlanPicks.Ensure(settings, skills, "A", stepsAll),
        true, "Ensure fills the damaged goals")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsAll), {
        { guid = "A", profession = "Mining", goal = 120 },
        { guid = "A", profession = "Smithing", goal = 70 },
        { guid = "A", profession = "Cooking", goal = 30 },
        { guid = "A", profession = "Herbalism", goal = 50 },
        { guid = "A", profession = "Alchemy", goal = 40 },
        { guid = "B", profession = "Mining", goal = 55 },
    }, "every damaged goal was replaced and the valid goal kept")
end

function tests.hole_in_saved_picks_keeps_later_picks(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    -- Slot 2 is a hole, so an ipairs walk would stop after Mining and
    -- Smithing must still show.
    local settings = { planPicks = {
        [1] = { guid = "A", profession = "Mining" },
        [3] = { guid = "A", profession = "Smithing" },
    } }
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = nil },
        { guid = "A", profession = "Smithing", goal = nil },
    }, "a hole never hides later picks")
end

function tests.unknown_skill_gives_no_goal(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    skills.characters.A.professions.Mining.skill = nil
    local settings = { planPicks = {} }
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", true),
        true, "a pick with an unknown skill is still checked")
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Smithing", true),
        true, "a pick with a known skill is checked")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = nil },
        { guid = "A", profession = "Smithing", goal = 70 },
    }, "an unknown skill gives no goal")
    -- A new level count re-aims the known skill and leaves the unknown
    -- one without a goal.
    assert_eq(PlanPicks.SetLevels(settings, 5, skills, "A", stepsFixture),
        true, "the level count is accepted")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = nil },
        { guid = "A", profession = "Smithing", goal = 55 },
    }, "an unknown skill keeps no goal after SetLevels")
end

function tests.set_levels_clears_the_goal_when_the_skill_is_unknown(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture()
    local settings = twoCheckedPicks(assert_eq, PlanPicks, skills)
    -- Mining's skill becomes unknown, so its old goal must be gone.
    skills.characters.A.professions.Mining.skill = nil
    assert_eq(PlanPicks.SetLevels(settings, 5, skills, "A", stepsFixture),
        true, "the level count is accepted")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = nil },
        { guid = "A", profession = "Smithing", goal = 55 },
    }, "the unknown skill lost its old goal and the known one was re-aimed")
end

function tests.goal_is_not_capped_by_max(_, assert_eq)
    local _, PlanPicks = loadPlanPicks()
    local skills = skilledFixture(140)
    local settings = { planPicks = {} }
    assert_eq(PlanPicks.Set(settings, skills, "A", stepsFixture, "A", "Mining", true),
        true, "Mining is checked")
    assert_eq(PlanPicks.SetLevels(settings, 50, skills, "A", stepsFixture),
        true, "the level count is set")
    assertGoalPicksEqual(assert_eq, PlanPicks.Active(settings, skills, "A", stepsFixture), {
        { guid = "A", profession = "Mining", goal = 190 },
    }, "the goal goes past the maximum and stays uncapped")
end

return tests
