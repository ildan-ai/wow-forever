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
    assert_eq(SkillsUI.MoneyText(0), nil, "a zero cost shows nothing")
    assert_eq(SkillsUI.MoneyText(90), "90c", "copper only")
    assert_eq(SkillsUI.MoneyText(4200), "42s", "plain silver drops a zero copper")
    assert_eq(SkillsUI.MoneyText(9100), "91s", "another silver cost")
    assert_eq(SkillsUI.MoneyText(20003), "2g 0s 3c", "gold keeps a zero silver")
    assert_eq(SkillsUI.MoneyText(20000), "2g", "whole gold")
    assert_eq(SkillsUI.MoneyText(10500), "1g 5s", "no zero copper")
end

function tests.MoneyTextUsesTheClientCoinString(ns, assert_eq)
    local saved = _G.GetMoneyString
    local savedCoin = _G.GetCoinTextureString
    _G.GetCoinTextureString = nil
    local calls, lastSeparate = 0, nil
    _G.GetMoneyString = function(copper, separate)
        calls = calls + 1
        lastSeparate = separate
        return "MONEY:" .. copper
    end
    assert_eq(SkillsUI.MoneyText(4200), "MONEY:4200", "the client money string wins")
    assert_eq(lastSeparate, true, "thousands separated")
    assert_eq(SkillsUI.MoneyText(0), nil, "zero shows nothing")
    assert_eq(calls, 1, "not called for zero")
    _G.GetMoneyString = nil
    _G.GetCoinTextureString = function() return "WRONG" end
    assert_eq(SkillsUI.MoneyText(4200), "42s", "only GetMoneyString counts, else the plain text")
    _G.GetMoneyString = saved
    _G.GetCoinTextureString = savedCoin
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
    assert_eq(SkillsUI.NextRankText({ rank = 4, level = 20, cost = 0 }), "Next: Rank 4 at 20", "a zero cost is left out")
    assert_eq(SkillsUI.NextRankText(nil), "", "no next rank")
end

-- A passive row has no level column of its own until level 2.
function tests.LevelTextSaysPassive(ns, assert_eq)
    assert_eq(SkillsUI.LevelText(nil, true), "Passive", "passive without a level")
    assert_eq(SkillsUI.LevelText(1, true), "Passive", "passive at level 1")
    assert_eq(SkillsUI.LevelText(20, true), "Level 20", "a learned passive keeps its level")
    assert_eq(SkillsUI.LevelText(1), "Level 1", "not passive, the level stays")
    assert_eq(SkillsUI.LevelText(nil, false), "", "no level, no text")
end

function tests.GroupTitleCountsAndTotals(ns, assert_eq)
    local two = { { name = "A" }, { name = "B" } }
    assert_eq(SkillsUI.GroupTitle({ key = "now", services = two, cost = 6200 }),
        "Can learn now (2)  ·  62s", "ready now with its total")
    assert_eq(SkillsUI.GroupTitle({ key = "next", services = two, cost = 90 }),
        "Next few levels (2)  ·  90c", "the next group's title")
    assert_eq(SkillsUI.GroupTitle({ key = "next", services = two, cost = 90 }),
        "Next few levels (2)  ·  90c", "same title without a level")
    assert_eq(SkillsUI.GroupTitle({ key = "known", services = two, cost = 0 }),
        "Known (2)", "known has no cost")
    assert_eq(SkillsUI.GroupTitle({ key = "later", services = two, cost = 90, missingCost = true }),
        "Later (2)  ·  90c+", "a missing cost marks the total")
    assert_eq(SkillsUI.GroupTitle({ key = "later", services = two, cost = 0 }),
        "Later (2)", "a zero total cost adds nothing")
    assert_eq(SkillsUI.GroupTitle({ key = "later", services = two, cost = 0, missingCost = true }),
        "Later (2)", "a zero total cost marks nothing")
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
    local quiet = {
        { key = "now", services = { {} }, cost = 0 },
        { key = "next", services = {}, cost = 0 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    assert_eq(SkillsUI.TrainerSummary(quiet, 20), "1 ready now", "a zero cost is left out")
    local spread = {
        { key = "now", services = {}, cost = 0 },
        { key = "next", services = { { level = 23, cost = 100 }, { level = 24, cost = 100 } }, cost = 200 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    assert_eq(SkillsUI.TrainerSummary(spread, 20),
        "Nothing to train right now  ·  2 more from level 23 for 2s", "mixed levels name a range")
    spread[2].services = { { level = 23, cost = 100 }, { level = 23, cost = 100 } }
    assert_eq(SkillsUI.TrainerSummary(spread, 20),
        "Nothing to train right now  ·  2 more at level 23 for 2s", "equal levels name one level")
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
        "Can learn now (1)  ·  42s | Power Word: Fortitude | Later (1)  ·  91s | Flash Heal",
        "groups with rows, empty groups left out")
    assert_eq(entries[2].rank, "Rank 1", "rank column")
    assert_eq(entries[2].rankInline, true, "rank draws after the name")
    assert_eq(entries[2].level, "Level 12", "level column")
    assert_eq(entries[2].right, "42s", "cost column")
    assert_eq(summary, "1 ready now for 42s  ·  Next at level 26: 1 for 91s", "summary line")
    local closedEntries = SkillsUI.ViewEntries(SAVED_RECORD, "Trainer", {})
    assert_eq(rowNames(closedEntries), "Can learn now (1)  ·  42s | Power Word: Fortitude | Later (1)  ·  91s",
        "Later starts closed")
    assert_eq(closedEntries[3].closed, true, "its title says so")
end

function tests.ViewEntriesListSpellsByLevel(ns, assert_eq)
    local entries, summary = SkillsUI.ViewEntries(SAVED_RECORD, "Spells", {})
    assert_eq(rowNames(entries), "Lesser Heal | Smite", "named spells, no level falls back to name")
    assert_eq(entries[1].spellID, 1, "spell id for the tooltip")
    assert_eq(summary, "2 spells", "summary line")
end

function tests.SpellRowsShowPassiveInTheLevelColumn(ns, assert_eq)
    local record = {
        level = 20,
        spellLines = { { name = "General" } },
        spells = {
            { spellID = 1, name = "Shoot", level = 1, passive = true },
        },
    }
    local entries, summary = SkillsUI.ViewEntries(record, "Spells", { group = "none" })
    assert_eq(entries[1].level, "Passive", "the passive spell's level column")
    assert_eq(entries[1].spellID, 1, "spell id for the tooltip")
    assert_eq(summary, "1 spell", "summary line")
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

function tests.SortOptionsListBothChoices(ns, assert_eq)
    local options = SkillsUI.SortOptions()
    assert_eq(#options, 2, "both choices")
    assert_eq(options[1].value, "level", "level first")
    assert_eq(options[1].label, "Level", "level's label")
    assert_eq(options[2].value, "name", "name second")
    assert_eq(options[2].label, "Name", "name's label")
end

function tests.ViewEntriesListProfessions(ns, assert_eq)
    local entries = SkillsUI.ViewEntries(SAVED_RECORD, "Professions", {})
    assert_eq(entries[1].name, "First Aid", "profession name")
    assert_eq(entries[1].rank, "150/225", "skill column")
    assert_eq(entries[1].right, "Recipes 1/2", "recipe counts")
end

function tests.ViewEntriesListUnrecordedProfessions(ns, assert_eq)
    local record = {
        name = "Rook",
        professions = {
            ["First Aid"] = { skill = 150, max = 225 },
            ["Cooking"] = { skill = 10, max = 75, recipesSeen = 5, recipes = { { recipeID = 1, learned = true } } },
            ["Mining"] = { skill = 5, max = 75, recipesSeen = 5, recipes = {} },
        },
    }
    local entries = SkillsUI.ViewEntries(record, "Professions", {})
    assert_eq(#entries, 4, "three professions plus the how line")
    assert_eq(entries[1].name, "Cooking", "name order")
    assert_eq(entries[1].right, "Recipes 1/1", "a recorded profession keeps its counts")
    assert_eq(entries[2].name, "First Aid", "second by name")
    assert_eq(entries[2].right, "Not recorded yet.", "no recipes, no seen count")
    assert_eq(entries[2].color[1], 0.6, "grey color")
    assert_eq(entries[3].name, "Mining", "third by name")
    assert_eq(entries[3].right, "Empty", "seen recipes, none learned")
    assert_eq(entries[4].message, "Open each profession window on Rook.", "how to fill it")
    assert_eq(entries[4].grey, true, "the how line is grey")
    local filtered = SkillsUI.ViewEntries(record, "Professions", { query = "cook" })
    assert_eq(#filtered, 1, "only the recorded one shows, no how line")
end

function tests.ViewEntriesSayEmptyNotBlank(ns, assert_eq)
    local record = {
        level = 10,
        spellLines = { { name = "Fire" } },
        spells = { { spellID = 1, name = "Shoot", line = "General" } },
    }
    local entries = SkillsUI.ViewEntries(record, "Spells", { tab = "Fire" })
    assert_eq(entries[1].message, "Empty", "an empty tab says so")
    assert_eq(#entries, 1, "only the message row")
    local rook = { level = 5, name = "Rook", trainer = { seen = 900, services = {} } }
    local entries, summary = SkillsUI.ViewEntries(rook, "Trainer", {})
    assert_eq(entries[1].message, "Empty", "a visited trainer with nothing says so")
    assert_eq(summary, "Nothing to train right now", "the summary stays")
    entries, summary = SkillsUI.ViewEntries(rook, "Trainer", { query = "zzz" })
    assert_eq(entries[1].message, "No skills match \"zzz\".", "a search still says no match")
    assert_eq(summary, "", "no summary for a search")
end

function tests.ViewEntriesSaySoWhenNothingMatches(ns, assert_eq)
    local entries, summary = SkillsUI.ViewEntries(SAVED_RECORD, "Spells", { query = "zzz" })
    assert_eq(entries[1].message, "No spells match \"zzz\".", "no match line")
    assert_eq(summary, "", "no summary for an empty search")
    entries = SkillsUI.ViewEntries(SAVED_RECORD, "Trainer", { query = "flash", closed = { ["trainer:later"] = false } })
    assert_eq(rowNames(entries), "Later (1)  ·  91s | Flash Heal", "trainer search")
    entries = SkillsUI.ViewEntries(SAVED_RECORD, "Professions", { query = "zzz" })
    assert_eq(entries[1].message, "No skills match \"zzz\".", "professions search")
end

function tests.ViewEntriesSayNotRecordedForEachView(ns, assert_eq)
    local record = { name = "Rook", surname = "Ash", level = 5 }
    local entries, summary = SkillsUI.ViewEntries(record, "Spells", {})
    assert_eq(entries[1].message, "Not recorded yet.", "spells not recorded")
    assert_eq(entries[2].message, "Log in on Rook Ash.", "spells how line")
    assert_eq(summary, "", "no summary for spells")
    entries, summary = SkillsUI.ViewEntries(record, "Trainer", {})
    assert_eq(entries[1].message, "Not recorded yet.", "trainer not recorded")
    assert_eq(entries[2].message, "Talk to your class trainer on Rook Ash.", "trainer how line")
    assert_eq(summary, "", "no summary for trainer")
    entries, summary = SkillsUI.ViewEntries(record, "Professions", {})
    assert_eq(entries[1].message, "Not recorded yet.", "professions not recorded")
    assert_eq(entries[2].message, "Open each profession window on Rook Ash.", "professions how line")
    assert_eq(summary, "", "no summary for professions")
end

-- Marks up painted text so each paint call shows its tone and class.
local function mark(text, tone, class)
    return "<" .. tone .. (class and (":" .. class) or "") .. ">" .. text .. "</>"
end

function tests.SidebarHelpersSplitNamesAndScroll(ns, assert_eq)
    assert_eq(SkillsUI.SidebarRowLabel({ name = "Mehlowyn", surname = "Plainstrider", class = "MAGE" },
        false, true, mark), "<class:MAGE>Mehlowyn Plainstrider</>", "recorded row, class tone")
    assert_eq(SkillsUI.SidebarRowLabel({ name = "Mehlowyn", surname = "Plainstrider", class = "MAGE" },
        true, true, mark), "<class:MAGE>Mehlowyn Plainstrider</><grey> (you)</>", "current character marked")
    assert_eq(SkillsUI.SidebarRowLabel({ name = "Solo", class = "MAGE" }, false, false, mark),
        "<grey>Solo</>", "unrecorded row is grey")
    assert_eq(SkillsUI.SidebarRowLabel({ name = "Solo" }, true, true), "Solo (you)", "no painter, plain text")
    assert_eq(SkillsUI.SidebarRowOffset(3, 30), -60, "third row offset")
    assert_eq(SkillsUI.SidebarScrollFor(10, 30, 120, 0), 180, "scrolls down to row 10")
    assert_eq(SkillsUI.SidebarScrollFor(1, 30, 120, 90), 0, "scrolls up to row 1")
    assert_eq(SkillsUI.SidebarScrollFor(2, 30, 120, 0), 0, "row in view stays")
end

function tests.ToTrainTextCountsWhatCanBeTrainedNow(ns, assert_eq)
    assert_eq(SkillsUI.ToTrainText(SAVED_RECORD), "1 to train", "the ready service counts")
    assert_eq(SkillsUI.ToTrainText({ name = "Rook" }), "", "no trainer, nothing to train")
    assert_eq(SkillsUI.ToTrainText({ trainer = { seen = 0, services = {
        { name = "Blink", category = "available", level = 20 } } } }),
        "", "an unvisited trainer shows no count")
    assert_eq(SkillsUI.ToTrainText(nil), "", "no record at all")
end

function tests.SidebarRowLabelShowsToTrain(ns, assert_eq)
    assert_eq(SkillsUI.SidebarRowLabel(SAVED_RECORD, true, true, mark),
        "<class:PRIEST>Rook Ash</><grey> 1 to train</><grey> (you)</>",
        "the count trails the name and leads the (you)")
    assert_eq(SkillsUI.SidebarRowLabel(SAVED_RECORD, false, true, mark),
        "<class:PRIEST>Rook Ash</><grey> 1 to train</>",
        "another character keeps the count")
    assert_eq(SkillsUI.SidebarRowLabel(
        { name = "Rook", class = "MAGE", trainer = { seen = 0 } }, false, true, mark),
        "<class:MAGE>Rook</>", "no count when the trainer was never visited")
    assert_eq(SkillsUI.SidebarRowLabel(
        { name = "Sib", trainer = { seen = 900, services = {
            { name = "Blink", category = "available", level = 12 } } } },
        false, false, mark), "<grey>Sib</>", "an unrecorded row never shows the count")
end

-- Whether the list overflows its view: only measured finite sizes count.
function tests.NeedsScrollbarOnlyWhenTaller(ns, assert_eq)
    assert_eq(SkillsUI.NeedsScrollbar(400, 300), true, "taller content needs one")
    assert_eq(SkillsUI.NeedsScrollbar(300, 300), false, "equal sizes fit")
    assert_eq(SkillsUI.NeedsScrollbar(200, 300), false, "shorter content fits")
    assert_eq(SkillsUI.NeedsScrollbar(nil, 300), false, "no measured content")
    assert_eq(SkillsUI.NeedsScrollbar(400, nil), false, "no measured view")
    assert_eq(SkillsUI.NeedsScrollbar(0 / 0, 300), false, "NaN measures nothing")
    assert_eq(SkillsUI.NeedsScrollbar(math.huge, 300), false, "infinite content is no measure")
    assert_eq(SkillsUI.NeedsScrollbar(400, math.huge), false, "an infinite view fits anything")
end

function tests.TrainerEmptyMessageNeedsAVisit(ns, assert_eq)
    assert_eq(SkillsUI.TrainerEmptyMessage({}),
        "Talk to your class trainer on Unknown.", "no trainer entry")
    assert_eq(SkillsUI.TrainerEmptyMessage({ trainer = { services = {} } }),
        "Talk to your class trainer on Unknown.", "trainer never stamped")
    assert_eq(SkillsUI.TrainerEmptyMessage(SAVED_RECORD), nil, "a visit was recorded")
    assert_eq(SkillsUI.TrainerEmptyMessage(nil),
        "Talk to your class trainer on Unknown.", "no record at all")
    assert_eq(SkillsUI.TrainerEmptyMessage({ name = "Rook", surname = "Ash" }),
        "Talk to your class trainer on Rook Ash.", "the line names the character")
end

function tests.ProfessionsEmptyMessageNeedsAProfession(ns, assert_eq)
    assert_eq(SkillsUI.ProfessionsEmptyMessage({}),
        "Open each profession window on Unknown.", "no professions")
    assert_eq(SkillsUI.ProfessionsEmptyMessage(SAVED_RECORD), nil, "a profession was recorded")
    assert_eq(SkillsUI.ProfessionsEmptyMessage(nil),
        "Open each profession window on Unknown.", "no record at all")
    assert_eq(SkillsUI.ProfessionsEmptyMessage({ professions = { [1] = {} } }),
        "Open each profession window on Unknown.", "only malformed entries")
end

-- Message for the Spells view when nothing was recorded yet.
function tests.SpellsEmptyMessageNeedsASpell(ns, assert_eq)
    assert_eq(SkillsUI.SpellsEmptyMessage(SAVED_RECORD), nil, "a spell was recorded")
    assert_eq(SkillsUI.SpellsEmptyMessage({}),
        "Log in on Unknown.", "no spells")
    assert_eq(SkillsUI.SpellsEmptyMessage({ spells = { { spellID = 1 } } }),
        "Log in on Unknown.", "a nameless entry is no name")
    assert_eq(SkillsUI.SpellsEmptyMessage(nil),
        "Log in on Unknown.", "no record at all")
end

function tests.NotRecordedEntriesCarryTheHowLine(ns, assert_eq)
    local entries = SkillsUI.NotRecordedEntries("Log in on Rook.")
    assert_eq(#entries, 2, "two entries")
    assert_eq(entries[1].message, "Not recorded yet.", "the first says not recorded")
    assert_eq(entries[2].message, "Log in on Rook.", "the second says how to fill it")
    assert_eq(entries[1].grey, true, "the first is grey")
    assert_eq(entries[2].grey, true, "the second is grey")
end

-- Hover text for a sidebar row with no save: pure, needs no frame.
function tests.NotRecordedTooltipNamesTheCharacter(ns, assert_eq)
    local title, how = SkillsUI.NotRecordedTooltip({ name = "Sib", surname = "Ling" })
    assert_eq(title, "Not recorded yet", "the first line")
    assert_eq(how, "Log in on Sib Ling to record skills.", "the how line names the character")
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

-- Age bands for the seen stamp: pure, needs no frame.
function tests.AgeTextCoversEveryBand(ns, assert_eq)
    local now = 1000000
    assert_eq(SkillsUI.AgeText(SAVED_RECORD, true, now), "this character", "current character")
    assert_eq(SkillsUI.AgeText(nil, false, now), "not recorded yet", "no record")
    assert_eq(SkillsUI.AgeText({}, false, now), "not recorded yet", "no lastSeen")
    assert_eq(SkillsUI.AgeText({ lastSeen = 0 }, false, now), "not recorded yet", "lastSeen 0")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 59 }, false, now), "recorded just now", "under a minute")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 60 }, false, now), "recorded 1 min ago", "a minute")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 3599 }, false, now), "recorded 59 min ago", "the top minute")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 3600 }, false, now), "recorded 1 h ago", "an hour")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 86399 }, false, now), "recorded 23 h ago", "the top hour")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 86400 }, false, now), "recorded 1 day ago", "a day")
    assert_eq(SkillsUI.AgeText({ lastSeen = now - 3 * 86400 }, false, now), "recorded 3 days ago", "several days")
    assert_eq(SkillsUI.AgeText({ lastSeen = now + 500 }, false, now), "recorded just now", "the future is now")
    assert_eq(SkillsUI.AgeText({ lastSeen = "x" }, false, now), "not recorded yet", "a non-number lastSeen")
end

-- The header line under the window title: pure, needs no frame.
function tests.HeaderTextNamesTheCharacterAndLevel(ns, assert_eq)
    assert_eq(SkillsUI.HeaderText({ name = "Mehl", surname = "Om", level = 17 }, true, 5000),
        "Mehl Om · Level 17 · this character", "name, level, current")
    assert_eq(SkillsUI.HeaderText({ name = "Mehl", level = 0 }, false, 5000),
        "Mehl · not recorded yet", "level 0 is not read yet")
    assert_eq(SkillsUI.HeaderText(nil, false, 5000), "", "no record, empty line")
    assert_eq(SkillsUI.HeaderText({ name = "Mehl", level = 3, lastSeen = 4000 }, false, 5000),
        "Mehl · Level 3 · recorded 16 min ago", "a seen stamp names the age")
    assert_eq(SkillsUI.HeaderText({ name = "Mehl", class = "MAGE", level = 3, lastSeen = 4990 }, false, 5000, mark),
        "<class:MAGE>Mehl</><grey> · Level 3 · recorded just now</>", "painted in two tones")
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

-- The character list for the sidebar: own ones first, sibling-only ones after.
function tests.CharactersListSiblingOnlyOnesLast(ns, assert_eq)
    local db = { characters = {
        g1 = { name = "Zed", class = "MAGE" },
        g2 = { name = "Amy", class = "PRIEST" },
        g3 = "junk",
    } }
    local bags = { characters = {
        g2 = { name = "Dup", class = "ROGUE" },
        g4 = { name = "Sib", surname = "Ling", class = "ROGUE", level = 9, lastSeen = 500, extra = {} },
        g5 = "junk",
        g6 = { name = 5 },
        [7] = { name = "NumKey" },
    } }
    local siblings = { bags, "junk", { characters = "x" }, { characters = { g8 = { name = "Ben" } } } }
    local list = SkillsUI.Characters(db, siblings)
    assert_eq(#list, 4, "two own, two sibling-only")
    assert_eq(list[1].guid, "g2", "own first")
    assert_eq(list[1].recorded, true, "own recorded")
    assert_eq(list[1].record.name, "Amy", "own wins a guid clash")
    assert_eq(list[2].guid, "g1", "own sorted by name")
    assert_eq(list[2].recorded, true, "own recorded")
    assert_eq(list[3].guid, "g8", "unrecorded after own")
    assert_eq(list[3].recorded, false, "sibling only")
    assert_eq(list[3].record.name, "Ben", "sibling name copied")
    assert_eq(list[4].guid, "g4", "sibling names sort")
    assert_eq(list[4].record.name, "Sib", "name copied")
    assert_eq(list[4].record.surname, "Ling", "surname copied")
    assert_eq(list[4].record.class, "ROGUE", "class copied")
    assert_eq(list[4].record.level, 9, "level copied")
    assert_eq(list[4].record.lastSeen, nil, "lastSeen not copied")
    assert_eq(list[4].record.extra, nil, "extra not copied")
    list[4].record.name = "Changed"
    assert_eq(bags.characters.g4.name, "Sib", "the sibling save is untouched")
    assert_eq(type(bags.characters.g4.extra), "table", "the extra stays a table, never copied")
    assert_eq(#SkillsUI.Characters(nil, nil), 0, "nil db and siblings")
end

-- Whether a list entry belongs to the currently logged-in character.
function tests.HeaderIsCurrentNeedsARecordedEntry(ns, assert_eq)
    assert_eq(SkillsUI.HeaderIsCurrent({ guid = "g1", recorded = true }, "g1"), true,
        "own record of the logged-in character")
    assert_eq(SkillsUI.HeaderIsCurrent({ guid = "g1", recorded = false }, "g1"), false,
        "a sibling-only copy is not this character's record")
    assert_eq(SkillsUI.HeaderIsCurrent({ guid = "g2", recorded = true }, "g1"), false,
        "another character")
    assert_eq(SkillsUI.HeaderIsCurrent({ guid = "g1", recorded = true }, nil), false,
        "no logged-in guid")
    assert_eq(SkillsUI.HeaderIsCurrent(nil, "g1"), false, "no entry")
end

function tests.DefaultViewIsSpells(ns, assert_eq)
    assert_eq(SkillsUI.SelectedView(), "Spells", "Spells is the default view key")
end

function tests.InlineRankLeftFollowsTheNameAndStopsAtTheColumn(ns, assert_eq)
    assert_eq(SkillsUI.InlineRankLeft(40), 70, "a short name leaves a gap")
    assert_eq(SkillsUI.InlineRankLeft(500), 232, "a wide name stops at the column")
    assert_eq(SkillsUI.InlineRankLeft(0), 30, "no name, just the offset")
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
    assert_eq(contains(capturedTexts, "Spells"), true, "view tab label set")
    assert_eq(contains(capturedTexts, "Trainer"), true, "view tab label set")
    assert_eq(contains(capturedTexts, "Professions"), true, "view tab label set")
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
    assert_eq(contains(capturedTexts, "Can learn now (1)  ·  42s"), true, "group title drawn")
    assert_eq(contains(capturedTexts, "Power Word: Fortitude"), true, "service name drawn")
    assert_eq(contains(capturedTexts, "Later (1)  ·  91s"), true, "a closed group keeps its title")
    assert_eq(contains(capturedTexts, "Level 26"), false, "Later starts closed")
    assert_eq(SkillsUI.SortLabel("level"), "Sort: Level", "the sort dropdown's closed text")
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
    assert_eq(contains(capturedTexts, "Rook Ash 1 to train"), true, "character column drawn")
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
        "Not recorded yet."), true, "the spells view says not recorded")
    assert_eq(contains(capturedTexts,
        "Log in on Rook."), true, "spells message")
    capturedTexts = {}
    ok, err = pcall(SkillsUI.SelectView, "Trainer")
    assert(ok, err)
    assert_eq(contains(capturedTexts,
        "Not recorded yet."), true, "the trainer view says not recorded")
    assert_eq(contains(capturedTexts,
        "Talk to your class trainer on Rook."), true, "trainer message")
    capturedTexts = {}
    ok, err = pcall(SkillsUI.SelectView, "Professions")
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(contains(capturedTexts,
        "Not recorded yet."), true, "the professions view says not recorded")
    assert_eq(contains(capturedTexts,
        "Open each profession window on Rook."), true, "professions message")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsTheTrainerRank(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    assert(ok, err)
    SkillsUI.SelectView("Spells")
    assert_eq(contains(capturedTexts, "Rank 1"), true, "trainer rank drawn")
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
    assert_eq(contains(capturedTexts, "Not recorded yet."), true, "an unrecorded profession says so")
    assert_eq(contains(capturedTexts, "Open each profession window on Rook."), true, "with how to fill it")
    assert_eq(contains(capturedTexts, "not a table"), false, "malformed value gives no row")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UISearchKeepsTheSelectedView(ns, assert_eq)
    ns2.db = savedDB()
    SkillsUI.SelectView("Trainer")
    SkillsUI.SetSearch("flash")
    assert_eq(SkillsUI.SelectedView(), "Trainer", "typing keeps the tab")
    SkillsUI.SetSearch("")
    assert_eq(SkillsUI.SelectedView(), "Trainer", "clearing returns to the same tab")
    local ok, err = pcall(SkillsUI.SetSearch, nil)
    assert(ok, err)
    assert_eq(SkillsUI.SelectedView(), "Trainer", "a nil search keeps the tab")
    SkillsUI.SelectView("Spells")
end

return tests
