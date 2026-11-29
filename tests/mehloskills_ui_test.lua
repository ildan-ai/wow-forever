-- Tests for MehloSkills/UI.lua. The pure helpers run directly; the frame
-- build is exercised once with a permissive fake frame, because the real
-- build must be deferred until the first Toggle. MehloSkills loads into
-- its own namespace, so Data.lua is loaded first and UI.lua hangs its
-- helpers on ns.SkillsUI.
local ns2 = {}

local dataChunk = loadfile("MehloSkills/Data.lua")
assert(dataChunk, "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns2)
assert(type(ns2.Skills) == "table", "Data.lua did not define ns.Skills")

-- UI.lua only touches SlashCmdList at load time, for the slash command.
_G.SlashCmdList = _G.SlashCmdList or {}
local uiChunk = loadfile("MehloSkills/UI.lua")
assert(uiChunk, "cannot load MehloSkills/UI.lua")
uiChunk("MehloSkills", ns2)
local SkillsUI = ns2.SkillsUI
assert(type(SkillsUI) == "table", "UI.lua did not define ns.SkillsUI")

-- Permissive fake frame: every field (a child like .Inset or a method) is the
-- fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work. SetText is real, so the drawn list text
-- can be captured.
local fakeFrame
local capturedTexts = {}
fakeFrame = setmetatable({
    SetText = function(_, text)
        if type(text) == "string" and text ~= "" then
            capturedTexts[#capturedTexts + 1] = text
        end
    end,
}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})
_G.CreateFrame = function() return fakeFrame end
_G.UISpecialFrames = _G.UISpecialFrames or {}

local function contains(list, value)
    for index = 1, #list do
        if list[index] == value then
            return true
        end
    end
    return false
end

-- A saved priest with spells, a trainer visit and one profession.
local SAVED_RECORD = {
    name = "Rook", surname = "Ash", class = "PRIEST", level = 20, lastSeen = 900,
    spells = {
        { spellID = 2, name = "Smite" },
        { spellID = 1, name = "Lesser Heal" },
        { spellID = 3, name = nil },
    },
    trainer = {
        seen = 900,
        services = {
            { name = "Power Word: Fortitude", subText = "Rank 1", category = "available", level = 12, cost = 4200 },
            { name = "Flash Heal", subText = "Rank 2", category = "unavailable", level = 26, cost = 9100 },
        },
    },
    professions = {
        ["First Aid"] = {
            skill = 150, max = 225,
            recipes = {
                { recipeID = 1, name = "Linen Bandage", learned = true },
                { recipeID = 2, name = "Heavy Linen Bandage", learned = false },
            },
        },
    },
}

local function savedDB()
    return { version = 1, characters = { ["guid-priest"] = SAVED_RECORD } }
end

local tests = {}

-- Money text: pure, needs no frame.
function tests.MoneyTextSpansTheCoins(ns, assert_eq)
    assert_eq(SkillsUI.MoneyText(nil), nil, "no cost, no text")
    assert_eq(SkillsUI.MoneyText(0), "0c", "nothing is still an amount")
    assert_eq(SkillsUI.MoneyText(90), "90c", "copper only")
    assert_eq(SkillsUI.MoneyText(4200), "42s", "plain silver drops a zero copper")
    assert_eq(SkillsUI.MoneyText(9100), "91s", "another silver cost")
    assert_eq(SkillsUI.MoneyText(20003), "2g 0s 3c", "gold keeps a zero silver")
end

function tests.RankTextShowsTheTopRankWhenHigher(ns, assert_eq)
    assert_eq(SkillsUI.RankText(3, 5), "Rank 3/5", "known and top rank")
    assert_eq(SkillsUI.RankText(5, 5), "Rank 5", "already at the top")
    assert_eq(SkillsUI.RankText(3, nil), "Rank 3", "top rank not known")
    assert_eq(SkillsUI.RankText(nil, 4), "", "a spell without ranks")
end

function tests.NextRankTextNamesLevelAndCost(ns, assert_eq)
    assert_eq(SkillsUI.NextRankText({ rank = 4, level = 20, cost = 2000 }),
        "Next: Rank 4 at 20, 20s", "rank, level and cost")
    assert_eq(SkillsUI.NextRankText({ rank = 4, level = 20 }), "Next: Rank 4 at 20", "no cost")
    assert_eq(SkillsUI.NextRankText(nil), "", "no next rank")
end

function tests.GroupTitleCountsAndTotals(ns, assert_eq)
    local two = { { name = "A" }, { name = "B" } }
    assert_eq(SkillsUI.GroupTitle({ key = "now", services = two, cost = 6200 }, 20),
        "Ready now (2)  ·  62s", "ready now with its total")
    assert_eq(SkillsUI.GroupTitle({ key = "next", services = two, cost = 90 }, 20),
        "At level 21 (2)  ·  90c", "next level names the level")
    assert_eq(SkillsUI.GroupTitle({ key = "next", services = two, cost = 90 }, nil),
        "Next level (2)  ·  90c", "without a level")
    assert_eq(SkillsUI.GroupTitle({ key = "known", services = two, cost = 0 }, 20),
        "Known (2)", "known has no cost")
    assert_eq(SkillsUI.GroupTitle({ key = "later", services = two, cost = 90, missingCost = true }, 20),
        "Later (2)  ·  90c+", "a missing cost marks the total")
end

function tests.TrainerSummaryTotalsNowAndNext(ns, assert_eq)
    local groups = {
        { key = "now", services = { {}, {} }, cost = 6200 },
        { key = "next", services = { {} }, cost = 90 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    assert_eq(SkillsUI.TrainerSummary(groups, 20),
        "2 ready now for 62s  ·  1 more at level 21 for 90c", "both parts")
    groups[1].services = {}
    groups[2].services = {}
    assert_eq(SkillsUI.TrainerSummary(groups, 20), "Nothing to train right now", "nothing")
    groups[3].services = { { level = 26, cost = 2000 }, { level = 24, cost = 300 }, { level = 24, cost = 4500 } }
    assert_eq(SkillsUI.TrainerSummary(groups, 20),
        "Nothing to train right now  ·  Next at level 24: 2 for 48s", "the first later level is named")
    groups[3].services[2].cost = nil
    assert_eq(SkillsUI.TrainerSummary(groups, 20),
        "Nothing to train right now  ·  Next at level 24: 2 for 45s+", "a missing cost marks the total")
end

function tests.SpellsSummaryCountsReadyRanks(ns, assert_eq)
    assert_eq(SkillsUI.SpellsSummary({ {}, { nextRank = { ready = true } } }),
        "2 spells  ·  1 with a new rank ready to train", "a ready rank")
    assert_eq(SkillsUI.SpellsSummary({ { nextRank = { ready = false } } }), "1 spell", "none ready")
end

local function rowNames(entries)
    local names = {}
    for index = 1, #entries do
        local entry = entries[index]
        names[index] = entry.title or entry.message or entry.name
    end
    return table.concat(names, " | ")
end

function tests.ViewEntriesGroupTheTrainer(ns, assert_eq)
    local entries, summary = SkillsUI.ViewEntries(SAVED_RECORD, "Trainer", { closed = { ["trainer:later"] = false } })
    assert_eq(rowNames(entries),
        "Ready now (1)  ·  42s | Power Word: Fortitude | Later (1)  ·  91s | Flash Heal",
        "groups with rows, empty groups left out")
    assert_eq(entries[2].rank, "Rank 1", "rank column")
    assert_eq(entries[2].level, "Level 12", "level column")
    assert_eq(entries[2].right, "42s", "cost column")
    assert_eq(summary, "1 ready now for 42s  ·  Next at level 26: 1 for 91s", "summary line")
    local closedEntries = SkillsUI.ViewEntries(SAVED_RECORD, "Trainer", {})
    assert_eq(rowNames(closedEntries), "Ready now (1)  ·  42s | Power Word: Fortitude | Later (1)  ·  91s",
        "Later starts closed")
    assert_eq(closedEntries[3].closed, true, "its title says so")
end

function tests.ViewEntriesListSpellsByLevel(ns, assert_eq)
    local entries, summary = SkillsUI.ViewEntries(SAVED_RECORD, "Spells", {})
    assert_eq(rowNames(entries), "Lesser Heal | Smite", "named spells, no level falls back to name")
    assert_eq(entries[1].spellID, 1, "spell id for the tooltip")
    assert_eq(summary, "2 spells", "summary line")
end

-- A mage whose spell book has two tabs, saved after tabs were recorded.
local MAGE = {
    name = "Mehl", surname = "Os", class = "MAGE", level = 14,
    spellLines = { { name = "General", icon = 1 }, { name = "Fire", icon = 2 } },
    spells = {
        { spellID = 1, name = "Shoot", level = 1, line = "General" },
        { spellID = 2, name = "Fireball", rank = "Rank 3", level = 12, line = "Fire" },
        { spellID = 3, name = "Fire Blast", rank = "Rank 2", level = 14, line = "Fire" },
        { spellID = 4, name = "Attack", level = 1, line = "General" },
    },
}

function tests.SpellsGroupByTabSortAndFilter(ns, assert_eq)
    assert_eq(rowNames(SkillsUI.ViewEntries(MAGE, "Spells", {})),
        "General (2) | Attack | Shoot | Fire (2) | Fireball | Fire Blast", "grouped by tab, by level")
    assert_eq(rowNames(SkillsUI.ViewEntries(MAGE, "Spells", { sort = "name" })),
        "General (2) | Attack | Shoot | Fire (2) | Fire Blast | Fireball", "sorted by name")
    assert_eq(rowNames(SkillsUI.ViewEntries(MAGE, "Spells", { group = "none" })),
        "Attack | Shoot | Fireball | Fire Blast", "flat")
    local entries, summary = SkillsUI.ViewEntries(MAGE, "Spells", { tab = "Fire" })
    assert_eq(rowNames(entries), "Fireball | Fire Blast", "one tab, flat")
    assert_eq(summary, "2 spells", "the summary counts the tab")
    assert_eq(rowNames(SkillsUI.ViewEntries(MAGE, "Spells", { closed = { ["spells:General"] = true } })),
        "General (2) | Fire (2) | Fireball | Fire Blast", "a closed tab keeps its title")
end

function tests.SpellsKeepARealOtherTabApartFromUntabbedSpells(ns, assert_eq)
    local record = {
        level = 10,
        spellLines = { { name = "Other" } },
        spells = {
            { spellID = 1, name = "Shoot", level = 1, line = "Other" },
            { spellID = 2, name = "Attack", level = 1 },
        },
    }
    assert_eq(rowNames(SkillsUI.ViewEntries(record, "Spells", {})),
        "Other (1) | Shoot | No tab (1) | Attack", "the tab and the untabbed group each list once, apart")
    assert_eq(rowNames(SkillsUI.ViewEntries(record, "Spells", { tab = "Other" })), "Shoot", "the tab holds only its spell")
end

function tests.ControlLabelsAndClosedDefaults(ns, assert_eq)
    assert_eq(SkillsUI.SortLabel("name"), "Sort: Name", "name")
    assert_eq(SkillsUI.SortLabel(nil), "Sort: Level", "level by default")
    assert_eq(SkillsUI.GroupLabel("none"), "Group: None", "none")
    assert_eq(SkillsUI.GroupLabel(nil), "Group: School", "school by default")
    assert_eq(SkillsUI.IsClosed({}, "trainer:later"), true, "Later starts closed")
    assert_eq(SkillsUI.IsClosed({}, "trainer:known"), true, "Known starts closed")
    assert_eq(SkillsUI.IsClosed({}, "trainer:now"), false, "Ready now starts open")
    assert_eq(SkillsUI.IsClosed({ ["trainer:later"] = false }, "trainer:later"), false, "a click opens it")
    assert_eq(SkillsUI.IsClosed(nil, "spells:Fire"), false, "tabs start open")
    assert_eq(SkillsUI.ShowsGroupButton("Spells", nil, 4), true, "All tab with tabs")
    assert_eq(SkillsUI.ShowsGroupButton("Spells", "Fire", 4), false, "one tab is already a group")
    assert_eq(SkillsUI.ShowsGroupButton("Spells", nil, 0), false, "an old save has no tabs")
    assert_eq(SkillsUI.ShowsGroupButton("Trainer", nil, 4), false, "Trainer groups by status")
end

function tests.ViewEntriesListProfessions(ns, assert_eq)
    local entries = SkillsUI.ViewEntries(SAVED_RECORD, "Professions", {})
    assert_eq(entries[1].name, "First Aid", "profession name")
    assert_eq(entries[1].rank, "150/225", "skill column")
    assert_eq(entries[1].right, "Recipes 1/2", "recipe counts")
end

function tests.ViewEntriesSaySoWhenNothingMatches(ns, assert_eq)
    local entries, summary = SkillsUI.ViewEntries(SAVED_RECORD, "Spells", { query = "zzz" })
    assert_eq(entries[1].message, "Nothing matches \"zzz\".", "no match line")
    assert_eq(summary, "", "no summary for an empty search")
    entries = SkillsUI.ViewEntries(SAVED_RECORD, "Trainer", { query = "flash", closed = { ["trainer:later"] = false } })
    assert_eq(rowNames(entries), "Later (1)  ·  91s | Flash Heal", "trainer search")
    entries = SkillsUI.ViewEntries(SAVED_RECORD, "Professions", { query = "zzz" })
    assert_eq(entries[1].message, "Nothing matches \"zzz\".", "professions search")
end

function tests.SidebarHelpersSplitNamesAndScroll(ns, assert_eq)
    local name, surname = SkillsUI.SidebarRowText({ name = "Mehlowyn", surname = "Plainstrider" })
    assert_eq(name, "Mehlowyn", "first name line")
    assert_eq(surname, "Plainstrider", "surname line")
    assert_eq(select(2, SkillsUI.SidebarRowText({ name = "Solo", surname = "" })), nil, "no surname")
    assert_eq(SkillsUI.SidebarRowOffset(3, 30), -60, "third row offset")
    assert_eq(SkillsUI.SidebarScrollFor(10, 30, 120, 0), 180, "scrolls down to row 10")
    assert_eq(SkillsUI.SidebarScrollFor(1, 30, 120, 90), 0, "scrolls up to row 1")
    assert_eq(SkillsUI.SidebarScrollFor(2, 30, 120, 0), 0, "row in view stays")
end

function tests.TrainerEmptyMessageNeedsAVisit(ns, assert_eq)
    assert_eq(SkillsUI.TrainerEmptyMessage({}),
        "Visit your class trainer on this character to record it.", "no trainer entry")
    assert_eq(SkillsUI.TrainerEmptyMessage({ trainer = { services = {} } }),
        "Visit your class trainer on this character to record it.", "trainer never stamped")
    assert_eq(SkillsUI.TrainerEmptyMessage(SAVED_RECORD), nil, "a visit was recorded")
    assert_eq(SkillsUI.TrainerEmptyMessage(nil),
        "Visit your class trainer on this character to record it.", "no record at all")
end

function tests.ProfessionsEmptyMessageNeedsAProfession(ns, assert_eq)
    assert_eq(SkillsUI.ProfessionsEmptyMessage({}),
        "Open a profession window on this character to record it.", "no professions")
    assert_eq(SkillsUI.ProfessionsEmptyMessage(SAVED_RECORD), nil, "a profession was recorded")
    assert_eq(SkillsUI.ProfessionsEmptyMessage(nil),
        "Open a profession window on this character to record it.", "no record at all")
    assert_eq(SkillsUI.ProfessionsEmptyMessage({ professions = { [1] = {} } }),
        "Open a profession window on this character to record it.", "only malformed entries")
end

-- Message for the Spells view when nothing was recorded yet.
function tests.SpellsEmptyMessageNeedsASpell(ns, assert_eq)
    assert_eq(SkillsUI.SpellsEmptyMessage(SAVED_RECORD), nil, "a spell was recorded")
    assert_eq(SkillsUI.SpellsEmptyMessage({}),
        "Open your spellbook on this character to record it.", "no spells")
    assert_eq(SkillsUI.SpellsEmptyMessage({ spells = { { spellID = 1 } } }),
        "Open your spellbook on this character to record it.", "a nameless entry is no name")
    assert_eq(SkillsUI.SpellsEmptyMessage(nil),
        "Open your spellbook on this character to record it.", "no record at all")
end

-- Profession names for the list: only string keys with table values.
function tests.SortedProfessionNamesSkipsMalformedEntries(ns, assert_eq)
    local record = {
        professions = {
            [1] = { skill = 10 },
            ["First Aid"] = { skill = 150 },
            ["Broken"] = "not a table",
        },
    }
    assert_eq(SkillsUI.SortedProfessionNames(record)[1], "First Aid", "only the good one")
    assert_eq(#SkillsUI.SortedProfessionNames(record), 1, "malformed entries dropped")
    assert_eq(#SkillsUI.SortedProfessionNames({}), 0, "no professions, empty list")
    assert_eq(#SkillsUI.SortedProfessionNames(nil), 0, "no record, empty list")
end

-- The header line under the window title: pure, needs no frame.
function tests.HeaderTextNamesTheCharacterAndLevel(ns, assert_eq)
    assert_eq(SkillsUI.HeaderText({ name = "Mehl", surname = "Om", level = 17 }),
        "Mehl Om  ·  Level 17", "name, then level")
    assert_eq(SkillsUI.HeaderText({ name = "Mehl", level = 0 }), "Mehl", "level 0 is not read yet")
    assert_eq(SkillsUI.HeaderText(nil), "", "no record, empty line")
end

-- Tab hover text: pure, needs no frame.
function tests.LastSeenTextCoversNowNeverAndStamps(ns, assert_eq)
    assert_eq(SkillsUI.LastSeenText(nil, true, nil), "now", "current character")
    assert_eq(SkillsUI.LastSeenText({ lastSeen = 0 }, false, nil), "never", "never seen")
    local seenFormat, seenStamp
    local function dateFn(format, stamp)
        seenFormat = format
        seenStamp = stamp
        return "2026-11-27 09:30"
    end
    assert_eq(SkillsUI.LastSeenText({ lastSeen = 900 }, false, dateFn),
        "2026-11-27 09:30", "stamped")
    assert_eq(seenFormat, "%Y-%m-%d %H:%M", "date format")
    assert_eq(seenStamp, 900, "stamp forwarded")
end

function tests.DisplayNameJoinsTheSurname(ns, assert_eq)
    assert_eq(SkillsUI.DisplayName(SAVED_RECORD), "Rook Ash", "full name")
    assert_eq(SkillsUI.DisplayName({ name = "Solo" }), "Solo", "no surname")
    assert_eq(SkillsUI.DisplayName(nil), "Unknown", "no record")
end

function tests.DefaultViewIsSpells(ns, assert_eq)
    assert_eq(SkillsUI.SelectedView(), "Spells", "Spells is the default view key")
end

function tests.ToggleDefersTheFrameBuild(ns, assert_eq)
    assert_eq(_G.MehloSkillsFrame, nil, "no frame at load time")
    SkillsUI.Toggle()
    assert_eq(_G.MehloSkillsFrame, fakeFrame, "first Toggle builds the frame")
    assert_eq(contains(_G.UISpecialFrames, "MehloSkillsFrame"), true, "frame is escapable")
    assert_eq(_G.SLASH_MEHLOSKILLS1, "/mskills", "slash command")
    assert_eq(_G.SlashCmdList.MEHLOSKILLS, SkillsUI.Toggle, "slash handler")
    assert_eq(_G.MehloSkills_Toggle, SkillsUI.Toggle, "binding global")
    assert_eq(_G.MehloSkills_OnCompartmentClick, _G.MehloSkills_Toggle, "compartment global")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsTrainerGroups(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    local showing = SkillsUI.SelectedView()
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(showing, "Trainer", "Trainer view is showing")
    assert_eq(contains(capturedTexts, "Ready now (1)  ·  42s"), true, "group title drawn")
    assert_eq(contains(capturedTexts, "Power Word: Fortitude"), true, "service name drawn")
    assert_eq(contains(capturedTexts, "Later (1)  ·  91s"), true, "a closed group keeps its title")
    assert_eq(contains(capturedTexts, "Level 26"), false, "Later starts closed")
    assert_eq(contains(capturedTexts, "Sort: Level"), true, "sort button drawn")
    assert_eq(contains(capturedTexts, "1 ready now for 42s  ·  Next at level 26: 1 for 91s"), true, "summary drawn")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsSpellRows(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.Refresh)
    assert(ok, err)
    assert_eq(contains(capturedTexts, "Lesser Heal"), true, "spell name drawn")
    assert_eq(contains(capturedTexts, "Smite"), true, "second spell drawn")
    assert_eq(contains(capturedTexts, "Power Word: Fortitude"), false,
        "trainer rows stay in their own view")
    assert_eq(contains(capturedTexts, "Rook"), true, "character column drawn")
    assert_eq(contains(capturedTexts, "Ash"), true, "surname line drawn")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsTheEmptyMessages(ns, assert_eq)
    ns2.db = { version = 1, characters = { ["guid-priest"] = {
        name = "Rook", class = "PRIEST", lastSeen = 0,
        spells = {}, trainer = {}, professions = {},
    } } }
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.Refresh)
    assert(ok, err)
    assert_eq(contains(capturedTexts,
        "Open your spellbook on this character to record it."), true, "spellbook message")
    capturedTexts = {}
    ok, err = pcall(SkillsUI.SelectView, "Trainer")
    assert(ok, err)
    assert_eq(contains(capturedTexts,
        "Visit your class trainer on this character to record it."), true, "trainer message")
    capturedTexts = {}
    ok, err = pcall(SkillsUI.SelectView, "Professions")
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(contains(capturedTexts,
        "Open a profession window on this character to record it."), true, "professions message")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsAVisitedTrainerWithNothingToTrain(ns, assert_eq)
    ns2.db = { version = 1, characters = { ["guid-priest"] = {
        name = "Rook", class = "PRIEST", lastSeen = 900,
        spells = {}, trainer = { seen = 900, services = {} }, professions = {},
    } } }
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(contains(capturedTexts, "Nothing to train right now"), true, "summary says so")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsOnlyWellFormedEntries(ns, assert_eq)
    ns2.db = { version = 1, characters = { ["guid-priest"] = {
        name = "Rook", class = "PRIEST", lastSeen = 900,
        spells = {},
        trainer = { seen = 900, services = {
            { name = 42, category = "available" },
            { name = "Blink", category = "available", level = 20 },
        } },
        professions = {
            [1] = { skill = 10 },
            ["First Aid"] = { skill = 150, max = 225 },
            ["Broken"] = "not a table",
        },
    } } }
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    assert(ok, err)
    assert_eq(contains(capturedTexts, "Blink"), true, "named service drawn")
    assert_eq(contains(capturedTexts, "42"), false, "numeric name gives no row")
    capturedTexts = {}
    ok, err = pcall(SkillsUI.SelectView, "Professions")
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(contains(capturedTexts, "First Aid"), true, "good profession drawn")
    assert_eq(contains(capturedTexts, "Recipes 0/0"), true, "its recipe counts")
    assert_eq(contains(capturedTexts, "not a table"), false, "malformed value gives no row")
end

return tests
