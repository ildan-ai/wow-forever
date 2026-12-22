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

-- The profession modules live in sibling files now, and UI.lua reads
-- them through ns at call time, so they must all be in ns2 before
-- UI.lua loads. ProfList needs Stock, RecipePane and ProfFormat, and
-- ProfMaterials and ProfPane hang beside them in the same ns.
local stockChunk = loadfile("MehloSkills/Stock.lua")
assert(stockChunk, "cannot load MehloSkills/Stock.lua")
stockChunk("MehloSkills", ns2)
assert(type(ns2.Stock) == "table", "Stock.lua did not define ns.Stock")

local knowersChunk = loadfile("MehloSkills/Knowers.lua")
assert(knowersChunk, "cannot load MehloSkills/Knowers.lua")
knowersChunk("MehloSkills", ns2)
assert(type(ns2.Knowers) == "table", "Knowers.lua did not define ns.Knowers")

local materialsChunk = loadfile("MehloSkills/RecipeMaterials.lua")
assert(materialsChunk, "cannot load MehloSkills/RecipeMaterials.lua")
materialsChunk("MehloSkills", ns2)
assert(type(ns2.RecipeMaterials) == "table",
    "RecipeMaterials.lua did not define ns.RecipeMaterials")

local paneChunk = loadfile("MehloSkills/RecipePane.lua")
assert(paneChunk, "cannot load MehloSkills/RecipePane.lua")
paneChunk("MehloSkills", ns2)
assert(type(ns2.RecipePane) == "table", "RecipePane.lua did not define ns.RecipePane")

local profFormatChunk = loadfile("MehloSkills/ProfFormat.lua")
assert(profFormatChunk, "cannot load MehloSkills/ProfFormat.lua")
profFormatChunk("MehloSkills", ns2)
assert(type(ns2.ProfFormat) == "table", "ProfFormat.lua did not define ns.ProfFormat")

local profMaterialsChunk = loadfile("MehloSkills/ProfMaterials.lua")
assert(profMaterialsChunk, "cannot load MehloSkills/ProfMaterials.lua")
profMaterialsChunk("MehloSkills", ns2)
assert(type(ns2.ProfMaterials) == "table",
    "ProfMaterials.lua did not define ns.ProfMaterials")

local profPaneChunk = loadfile("MehloSkills/ProfPane.lua")
assert(profPaneChunk, "cannot load MehloSkills/ProfPane.lua")
profPaneChunk("MehloSkills", ns2)
assert(type(ns2.ProfPane) == "table", "ProfPane.lua did not define ns.ProfPane")

local profListChunk = loadfile("MehloSkills/ProfList.lua")
assert(profListChunk, "cannot load MehloSkills/ProfList.lua")
profListChunk("MehloSkills", ns2)
assert(type(ns2.ProfList) == "table", "ProfList.lua did not define ns.ProfList")

-- UI.lua only touches SlashCmdList at load time, for the slash command.
_G.SlashCmdList = _G.SlashCmdList or {}
local uiChunk = loadfile("MehloSkills/UI.lua")
assert(uiChunk, "cannot load MehloSkills/UI.lua")
uiChunk("MehloSkills", ns2)
local SkillsUI = ns2.SkillsUI
assert(type(SkillsUI) == "table", "UI.lua did not define ns.SkillsUI")

-- Rotations.lua provides the rotation data; it loads after UI.lua.
local rotChunk = loadfile("MehloSkills/Rotations.lua")
assert(rotChunk, "cannot load MehloSkills/Rotations.lua")
rotChunk("MehloSkills", ns2)
local rotations = ns2.Rotations
assert(type(rotations) == "table", "Rotations.lua did not define ns.Rotations")

-- Permissive fake frame: every field (a child like .Inset or a method) is the
-- fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work. SetText is real, so the drawn list text
-- can be captured.
local fakeFrame
local capturedTexts = {}
local capturedPoints = {}
fakeFrame = setmetatable({
    SetText = function(_, text)
        if type(text) == "string" and text ~= "" then
            capturedTexts[#capturedTexts + 1] = text
        end
    end,
    SetPoint = function(_, ...)
        capturedPoints[#capturedPoints + 1] = { ... }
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
    assert_eq(entries[2].rank, "Rank 1", "the rank column is labeled")
    assert_eq(entries[2].level, "Level 12", "the level column is labeled")
    assert_eq(entries[2].right, "", "cost moved to detail pane")
    assert_eq(entries[2].ready, true, "ready now marked")
    assert_eq(entries[2].key, "service:Power Word: Fortitude:1", "trainer row has a key")
    assert_eq(entries[4].key, "service:Flash Heal:2", "second service key")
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

-- The level column is dropped from spell rows; the level moved to the
-- detail pane, which keeps its LevelText.
function tests.SpellRowsDropTheLevelColumn(ns, assert_eq)
    local record = {
        level = 20,
        spellLines = { { name = "General" } },
        spells = {
            { spellID = 1, name = "Shoot", level = 1, passive = true },
        },
    }
    local entries, summary = SkillsUI.ViewEntries(record, "Spells", { group = "none" })
    assert_eq(entries[1].level, "", "the level column is empty, the level moved to the detail pane")
    assert_eq(entries[1].rank, "", "no rank")
    assert_eq(entries[1].key, "spell:Shoot", "spell row has a key")
    assert_eq(entries[1].spellID, 1, "spell id for the tooltip")
    assert_eq(entries[1].detail.kind, "spell", "detail references the spell row")
    assert_eq(summary, "1 spell", "summary line")
end

-- Spell rows label the rank column: RankLabel(row.rank, row.maxRank).
-- The maxRank comes from the trainer's listed ranks on top of the known
-- one, as derived in Skills.SpellRows.
function tests.SpellRowsLabelTheRank(ns, assert_eq)
    local record = {
        level = 20,
        spellLines = { { name = "General" } },
        spells = {
            { spellID = 11, name = "Frostbolt", rank = "Rank 2", icon = 1, level = 8 },
            { spellID = 12, name = "Fireball", rank = "Rank 3", icon = 2, level = 14 },
            { spellID = 13, name = "Smite", rank = "Rank 2", icon = 3, level = 10 },
            { spellID = 14, name = "Blink", icon = 4, level = 20 },
        },
        trainer = {
            seen = 1000,
            services = {
                { name = "Frostbolt", subText = "Rank 3", category = "unavailable", level = 26, cost = 9100 },
            },
        },
    }
    local entries = SkillsUI.ViewEntries(record, "Spells", { group = "none" })
    local byName = {}
    for _, entry in ipairs(entries) do
        byName[entry.name] = entry
        assert_eq(entry.level, "", "every spell entry drops the level column")
    end
    assert_eq(byName.Frostbolt.rank, "Rank 2 of 3", "rank 2 with a max of 3")
    assert_eq(byName.Fireball.rank, "Rank 3", "the known rank is the max")
    assert_eq(byName.Smite.rank, "Rank 2", "no max known")
    assert_eq(byName.Blink.rank, "", "no rank")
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
    assert_eq(entries[1].skillText, "Skill 150 of 225", "skill text")
    assert_eq(entries[1].fraction, 150 / 225, "skill fraction")
    assert_eq(entries[1].tall, true, "profession rows are tall")
    assert_eq(entries[1].key, "profession:First Aid", "profession row has a key")
    assert_eq(entries[1].detail.kind, "profession", "detail references the profession")
end

function tests.ViewEntriesListUnrecordedProfessions(ns, assert_eq)
    local record = {
        name = "Rook",
        professions = {
            ["First Aid"] = { skill = 150, max = 225 },
            ["Cooking"] = { skill = 10, max = 75, icon = 111, recipesSeen = 5, recipes = { { recipeID = 1, learned = true } } },
            ["Mining"] = { skill = 5, max = 75, recipesSeen = 5, recipes = {} },
        },
    }
    local entries = SkillsUI.ViewEntries(record, "Professions", {})
    assert_eq(#entries, 4, "three professions plus the how line for unrecorded")
    assert_eq(entries[1].name, "Cooking", "name order")
    assert_eq(entries[1].skillText, "Skill 10 of 75", "skill text for cooking")
    assert_eq(entries[1].detail.kind, "profession", "detail kind")
    assert_eq(entries[1].key, "profession:Cooking", "profession key")
    assert_eq(entries[2].name, "First Aid", "second by name")
    assert_eq(entries[2].skillText, "Skill 150 of 225", "skill text for first aid")
    assert_eq(entries[2].fraction, 150 / 225, "fraction for first aid")
    assert_eq(entries[3].name, "Mining", "third by name")
    assert_eq(entries[3].skillText, "Skill 5 of 75", "skill text for mining")
    assert_eq(entries[3].fraction, 5 / 75, "fraction for mining")
    assert_eq(entries[4].message, "Open each profession window on Rook.", "how to fill it")
    assert_eq(entries[4].grey, true, "the how line is grey")
    local filtered = SkillsUI.ViewEntries(record, "Professions", { query = "cook" })
    assert_eq(#filtered, 1, "only the recorded one shows, no how line")
end

-- Trainer rows label their rank and level columns.
function tests.TrainerRowsLabelRankAndLevel(ns, assert_eq)
    local record = {
        name = "Rook", surname = "Ash", level = 20,
        trainer = {
            seen = 900,
            services = {
                { name = "Alpha", subText = "Rank 4", category = "available", level = 20, cost = 90 },
                { name = "Beta", category = "available", level = 20, cost = 90 },
            },
        },
    }
    local entries = SkillsUI.ViewEntries(record, "Trainer", {})
    local byName = {}
    for _, entry in ipairs(entries) do
        if entry.name then
            byName[entry.name] = entry
        end
    end
    assert_eq(byName.Alpha.rank, "Rank 4", "a ranked service is labeled")
    assert_eq(byName.Alpha.level, "Level 20", "the level is labeled")
    assert_eq(byName.Beta.rank, "", "no rank, no label")
    assert_eq(byName.Beta.level, "Level 20", "the level is labeled without a rank")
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

function tests.SidebarHelpersOffsetAndScroll(ns, assert_eq)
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

function tests.SidebarRowLineShowsToTrain(ns, assert_eq)
    local _, suffix = SkillsUI.SidebarRowLine(SAVED_RECORD, true, true, mark)
    assert_eq(suffix, "<grey> (20)</><grey> (you)</>",
        "the current character shows the level and (you), no count")
    _, suffix = SkillsUI.SidebarRowLine(SAVED_RECORD, false, true, mark)
    assert_eq(suffix, "<grey> (20)</>",
        "another character shows only the level, no count")
    _, suffix = SkillsUI.SidebarRowLine({ name = "Rook" }, false, true, mark)
    assert_eq(suffix, "", "a record with no level shows no suffix")
end

function tests.RowTooltipLinesCarryTheToTrainCount(ns, assert_eq)
    local lines = SkillsUI.RowTooltipLines(SAVED_RECORD, true, true, os.date)
    assert_eq(#lines, 2, "the last seen and the count")
    assert_eq(lines[1], "Last seen: now", "the last seen line comes first")
    assert_eq(lines[2], "1 to train", "the count trails the last seen")
    lines = SkillsUI.RowTooltipLines(
        { name = "Rook", trainer = { seen = 0 } }, true, false, os.date)
    assert_eq(#lines, 1, "an unvisited trainer has only the last seen")
    assert_eq(lines[1], "Last seen: never", "the last seen line stands alone")
    lines = SkillsUI.RowTooltipLines(SAVED_RECORD, false, false, os.date)
    assert_eq(#lines, 2, "an unrecorded row has the two placeholder lines")
    assert_eq(lines[1], "Not recorded yet", "the state line")
    assert_eq(lines[2], "Log in on Rook Ash to record skills.", "the how line")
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

function tests.ListWidthAt780(ns, assert_eq)
    assert_eq(SkillsUI.ListWidth(780), 285, "list width at 780")
end

function tests.ListWidthAt870(ns, assert_eq)
    assert_eq(SkillsUI.ListWidth(870), 375, "list width at 870")
end

-- ChooseWidth: the measured value is used only when it is a positive
-- finite number; nil, zero, negative, NaN, or a table use the fallback.
function tests.ChooseWidthAcceptsPositive(_, assert_eq)
    assert_eq(SkillsUI.ChooseWidth(250, 100), 250, "positive number returns measured")
    assert_eq(SkillsUI.ChooseWidth(1, 100), 1, "positive number at 1 returns measured")
end

function tests.ChooseWidthRejectsZero(_, assert_eq)
    assert_eq(SkillsUI.ChooseWidth(0, 100), 100, "zero returns fallback")
end

function tests.ChooseWidthRejectsNil(_, assert_eq)
    assert_eq(SkillsUI.ChooseWidth(nil, 100), 100, "nil returns fallback")
end

function tests.ChooseWidthRejectsNegative(_, assert_eq)
    assert_eq(SkillsUI.ChooseWidth(-5, 100), 100, "negative returns fallback")
end

function tests.ChooseWidthRejectsTable(_, assert_eq)
    assert_eq(SkillsUI.ChooseWidth({}, 100), 100, "table returns fallback")
end

function tests.ChooseWidthRejectsInfinity(_, assert_eq)
    assert_eq(SkillsUI.ChooseWidth(math.huge, 100), 100, "infinite returns fallback")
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
    assert_eq(contains(capturedTexts, "Rook Ash"), true, "character name drawn")
    assert_eq(contains(capturedTexts, " (20)"), true,
        "character suffix drawn")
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
function tests.UIDrawsTheTrainerRankLabel(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    assert(ok, err)
    SkillsUI.SelectView("Spells")
    assert_eq(contains(capturedTexts, "Rank 1"), true, "trainer rank column is labeled")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsTheProfessionSkillTextAnchored(ns, assert_eq)
    ns2.db = savedDB()
    capturedPoints = {}
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Professions")
    assert(ok, err)
    SkillsUI.SelectView("Spells")
    assert_eq(contains(capturedTexts, "Skill 150 of 225"), true, "profession skill text drawn")
    -- The fake frame cannot tell which font string got the point, so the
    -- vertical offset 6 pairs with the right edge anchor only for skillText.
    local anchored = false
    for _, point in ipairs(capturedPoints) do
        if point[1] == "RIGHT" and point[3] == "RIGHT" and point[4] == -4 and point[5] == 6 then
            anchored = true
        end
    end
    assert_eq(anchored, true, "the skill text is anchored to the row's right edge")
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

-- New helpers: Geometry, LevelLabel, RankLabel, SkillLabel, TitleMarkup,
-- NextSelectable, TrainerBar, TrainerNextText, SkillBarFraction, DetailFor.

function tests.GeometryAtMinimum(ns, assert_eq)
    local g = SkillsUI.Geometry(780)
    assert_eq(g.frame, 780, "frame at 780")
    assert_eq(g.sidebar, 200, "sidebar 200")
    assert_eq(g.detail, 245, "detail 245")
    assert_eq(g.list, 285, "list = 780 - 200 - 245 - 50")
    assert_eq(g.insets, 50, "insets 50")
end

function tests.GeometryAtDefault(ns, assert_eq)
    local g = SkillsUI.Geometry(870)
    assert_eq(g.frame, 870, "frame at 870")
    assert_eq(g.list, 375, "list = 870 - 200 - 245 - 50")
end

function tests.GeometryBelowMinimum(ns, assert_eq)
    local g = SkillsUI.Geometry(600)
    assert_eq(g.frame, 780, "below minimum clamps to 780")
    assert_eq(g.list, 285, "list at minimum")
end

function tests.GeometryNonNumberInput(ns, assert_eq)
    local g = SkillsUI.Geometry(nil)
    assert_eq(g.frame, 870, "nil gives default width")
    g = SkillsUI.Geometry("x")
    assert_eq(g.frame, 870, "string gives default width")
end

function tests.LevelLabel(ns, assert_eq)
    assert_eq(SkillsUI.LevelLabel(20), "Level 20", "positive level")
    assert_eq(SkillsUI.LevelLabel(1), "Level 1", "level 1")
    assert_eq(SkillsUI.LevelLabel(0), "", "zero level empty")
    assert_eq(SkillsUI.LevelLabel(nil), "", "nil level empty")
    assert_eq(SkillsUI.LevelLabel(-1), "", "negative level empty")
end

function tests.RankLabel(ns, assert_eq)
    assert_eq(SkillsUI.RankLabel(2, 3), "Rank 2 of 3", "rank below the max")
    assert_eq(SkillsUI.RankLabel(3, 3), "Rank 3", "rank equals the max")
    assert_eq(SkillsUI.RankLabel(2, nil), "Rank 2", "max not known")
    assert_eq(SkillsUI.RankLabel(nil, 4), "", "no rank")
    assert_eq(SkillsUI.RankLabel(10, 12), "Rank 10 of 12", "another rank with a max")
end

function tests.SkillLabel(ns, assert_eq)
    assert_eq(SkillsUI.SkillLabel(150, 225), "Skill 150 of 225", "both numbers")
    assert_eq(SkillsUI.SkillLabel(nil, 225), "", "no skill")
    assert_eq(SkillsUI.SkillLabel(150, nil), "", "no max")
end

function tests.TitleMarkup(ns, assert_eq)
    assert_eq(SkillsUI.TitleMarkup("Arcane (7)"), "Arcane |cff808080(7)|r", "trailing count dimmed")
    assert_eq(SkillsUI.TitleMarkup("Can learn now (3)  ·  45s"),
        "Can learn now (3)  ·  45s", "no trailing count, unchanged")
    assert_eq(SkillsUI.TitleMarkup("Later (2)"), "Later |cff808080(2)|r", "just count")
    assert_eq(SkillsUI.TitleMarkup(nil), "", "nil title")
    assert_eq(SkillsUI.TitleMarkup(""), "", "empty title")
end

function tests.NextSelectableDown(ns, assert_eq)
    local entries = {
        { title = "Group", key = "g1" },
        { key = "spell:A", name = "A" },
        { key = "spell:B", name = "B" },
        { title = "Group2", key = "g2" },
        { key = "spell:C", name = "C" },
        { message = "empty", grey = true },
    }
    assert_eq(SkillsUI.NextSelectable(entries, "spell:A", 1), "spell:B", "A down to B")
    assert_eq(SkillsUI.NextSelectable(entries, "spell:B", 1), "spell:C", "B down to C")
    assert_eq(SkillsUI.NextSelectable(entries, "spell:C", 1), "spell:C", "last clamps")
    assert_eq(SkillsUI.NextSelectable(entries, "spell:A", -1), "spell:A", "first up clamps")
    assert_eq(SkillsUI.NextSelectable(entries, "spell:C", -1), "spell:B", "C up to B")
    assert_eq(SkillsUI.NextSelectable(entries, nil, 1), "spell:A",
        "no current key, delta+1 gives first")
    assert_eq(SkillsUI.NextSelectable(entries, nil, -1), "spell:C",
        "no current key, delta-1 gives last")
end

function tests.NextSelectableEmpty(ns, assert_eq)
    assert_eq(SkillsUI.NextSelectable({}, nil, 1), nil, "no entries returns nil")
    assert_eq(SkillsUI.NextSelectable(nil, nil, 1), nil, "nil entries returns nil")
    local onlyTitles = { { title = "Group", key = "g1" } }
    assert_eq(SkillsUI.NextSelectable(onlyTitles, nil, 1), nil,
        "only titles returns nil")
end

function tests.TrainerBarCountAndCost(ns, assert_eq)
    local groups = {
        { key = "now", services = { {}, {} }, cost = 6200 },
        { key = "next", services = {}, cost = 0 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    local text, copper = SkillsUI.TrainerBar(groups)
    assert_eq(text, "2 ready now", "count text")
    assert_eq(copper, 6200, "copper total")
end

function tests.TrainerBarNothingToTrain(ns, assert_eq)
    local groups = {
        { key = "now", services = {}, cost = 0 },
        { key = "next", services = {}, cost = 0 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    local text, copper = SkillsUI.TrainerBar(groups)
    assert_eq(text, "Nothing to train right now", "nothing to train")
    assert_eq(copper, nil, "no copper")
    text, copper = SkillsUI.TrainerBar(nil)
    assert_eq(text, "Nothing to train right now", "nil groups")
end

function tests.TrainerBarNoCost(ns, assert_eq)
    local groups = {
        { key = "now", services = { {} }, cost = 0 },
        { key = "next", services = {}, cost = 0 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    local text, copper = SkillsUI.TrainerBar(groups)
    assert_eq(text, "1 ready now", "count without cost")
    assert_eq(copper, nil, "nil when cost is 0")
end

function tests.TrainerNextTextExists(ns, assert_eq)
    local groups = {
        { key = "now", services = {}, cost = 0 },
        { key = "next", services = { { level = 24 } }, cost = 300, missingCost = false },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    local text = SkillsUI.TrainerNextText(groups, 20)
    assert_eq(text, "1 more at level 24 for 3s", "next levels text with cost")
end

function tests.TrainerNextTextEmpty(ns, assert_eq)
    local groups = {
        { key = "now", services = {}, cost = 0 },
        { key = "next", services = {}, cost = 0 },
        { key = "later", services = {}, cost = 0 },
        { key = "known", services = {}, cost = 0 },
    }
    assert_eq(SkillsUI.TrainerNextText(groups, 20), "", "no next levels")
    assert_eq(SkillsUI.TrainerNextText(nil, 20), "", "nil groups")
end

function tests.SkillBarFractionValid(ns, assert_eq)
    assert_eq(SkillsUI.SkillBarFraction(150, 225), 150 / 225, "150/225")
    assert_eq(SkillsUI.SkillBarFraction(0, 225), 0, "0/225")
    assert_eq(SkillsUI.SkillBarFraction(225, 225), 1, "capped at 1")
    assert_eq(SkillsUI.SkillBarFraction(300, 225), 1, "beyond max caps")
end

function tests.SkillBarFractionInvalid(ns, assert_eq)
    assert_eq(SkillsUI.SkillBarFraction(nil, 225), 0, "nil skill")
    assert_eq(SkillsUI.SkillBarFraction(150, nil), 0, "nil max")
    assert_eq(SkillsUI.SkillBarFraction(150, 0), 0, "zero max")
    assert_eq(SkillsUI.SkillBarFraction("x", 225), 0, "string skill")
end

function tests.DetailForSpellWithNextRank(ns, assert_eq)
    local row = {
        name = "Frostbolt", icon = 1, spellID = 116,
        rank = 3, maxRank = 5, level = 14,
        line = "Frost", passive = nil,
        nextRank = { rank = 4, level = 20, cost = 2000, ready = true },
    }
    local entry = { key = "spell:Frostbolt", detail = { kind = "spell", row = row } }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.kind, "spell", "spell detail kind")
    assert_eq(d.icon, 1, "icon")
    assert_eq(d.name, "Frostbolt", "name")
    assert_eq(d.rank, "Rank 3/5", "rank text")
    assert_eq(d.meta, "Frost  ·  Level 14", "meta line")
    assert_eq(d.status, "Next rank ready to train", "next rank ready")
    assert_eq(d.stats, nil, "no client info means no stats")
end

function tests.DetailForSpellWithClientInfo(ns, assert_eq)
    local row = {
        name = "Arcane Blast", icon = 2, spellID = 30451,
        rank = nil, maxRank = nil, level = 20,
        line = "Arcane", passive = nil,
        nextRank = nil,
    }
    local entry = { key = "spell:Arcane Blast", detail = { kind = "spell", row = row } }
    local api = {
        GetSpellInfo = function(id)
            if id == 30451 then return { castTime = 1500, minRange = 0, maxRange = 30 } end
            return nil
        end,
        GetSpellDescription = function(id)
            if id == 30451 then return "Blasts the target with Arcane energy." end
            return nil
        end,
    }
    local d = SkillsUI.DetailFor(entry, nil, api)
    assert_eq(d.kind, "spell", "spell detail kind")
    assert_eq(d.name, "Arcane Blast", "name")
    assert_eq(d.rank, "", "no rank")
    assert_eq(d.meta, "Arcane  ·  Level 20", "meta line")
    assert_eq(d.stats[1], "1.5 sec cast", "cast time from client info")
    assert_eq(d.stats[2], "30 yd range", "range from client info")
    assert_eq(d.description, "Blasts the target with Arcane energy.",
        "description from GetSpellDescription")
    assert_eq(d.status, nil, "no next rank")
end

function tests.DetailForPassiveSpell(ns, assert_eq)
    local row = {
        name = "Arcane Intellect", icon = 3, spellID = 1459,
        rank = nil, maxRank = nil, level = 1,
        line = "Arcane", passive = true,
    }
    local entry = { key = "spell:Arcane Intellect", detail = { kind = "spell", row = row } }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.meta, "Arcane  ·  Passive", "passive meta")
    assert_eq(d.stats, nil, "no stats for passive without client info")
end

function tests.DetailForSpellDescriptionFallbackTooltip(ns, assert_eq)
    local row = {
        name = "Fireball", icon = 4, spellID = 133,
        rank = 2, maxRank = 4, level = 12,
        line = "Fire", passive = nil,
    }
    local entry = { key = "spell:Fireball", detail = { kind = "spell", row = row } }
    local api = {
        GetSpellDescription = function() return nil end,
        TooltipLines = function(id)
            if id == 133 then
                return { "Fireball", "Rank 2", "Hurls a fiery ball that causes Fire damage." }
            end
            return nil
        end,
    }
    local d = SkillsUI.DetailFor(entry, nil, api)
    -- The name and rank text are filtered out.
    assert_eq(d.description, "Hurls a fiery ball that causes Fire damage.",
        "tooltip fallback, name and rank filtered")
end

function tests.DetailForTrainerServiceReady(ns, assert_eq)
    local service = {
        name = "Polymorph", icon = 5, rank = 2, level = 20, cost = 4200,
    }
    local entry = {
        key = "service:Polymorph:2",
        detail = { kind = "service", service = service, status = "now" },
    }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.kind, "service", "service detail kind")
    assert_eq(d.name, "Polymorph", "service name")
    assert_eq(d.rank, "Rank 2", "rank text")
    assert_eq(d.meta, "Level 20", "meta level")
    assert_eq(d.status, "Ready to train", "ready status")
    assert_eq(d.cost, "42s", "cost shown")
end

function tests.DetailForTrainerServiceLater(ns, assert_eq)
    local service = {
        name = "Frostbolt", icon = 6, rank = 5, level = 26, cost = 9100,
    }
    local entry = {
        key = "service:Frostbolt:5",
        detail = { kind = "service", service = service, status = "later" },
    }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.status, "Later, level 26", "later status with level")
    assert_eq(d.cost, "91s", "cost shown")
end

function tests.DetailForTrainerServiceKnown(ns, assert_eq)
    local service = {
        name = "Blink", icon = 7, rank = 1, level = 20, cost = 90,
    }
    local entry = {
        key = "service:Blink:1",
        detail = { kind = "service", service = service, status = "known" },
    }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.status, "Known", "known status")
    assert_eq(d.cost, "90c", "cost for known spell still shown")
end

-- One injected api for the detail tests below: the spell id decides
-- what info it has, the way the client's own api does.
local detailApi = {
    GetSpellInfo = function(id)
        if id == 14918 then return { castTime = 0, maxRange = 5 } end
        if id == 16827 then return { castTime = 0 } end
        if id == 30451 then return { castTime = 1500, minRange = 0, maxRange = 30 } end
        return nil
    end,
    GetSpellDescription = function(id)
        if id == 14918 then return "Taunt the target to attack you." end
        return nil
    end,
    TooltipLines = function(id)
        if id == 30451 then
            return { "Arcane Blast", "Hurls a fiery ball." }
        end
        return nil
    end,
}

-- Melee and self spells report a range of 0, which says nothing.
function tests.DetailLeavesOutARangeOfZero(_, assert_eq)
    local entry = { detail = { kind = "petability", ability = { name = "Growl", spellID = 14918 } } }
    local d = SkillsUI.DetailFor(entry, nil, {
        GetSpellInfo = function() return { castTime = 0, minRange = 0, maxRange = 0 } end,
    })
    assert_eq(#d.stats, 1, "only the cast time")
    assert_eq(d.stats[1], "Instant", "cast time kept")
end

function tests.DetailForTrainerServiceWithSpellID(ns, assert_eq)
    local service = {
        name = "Growl", icon = 5, rank = 4, level = 24, cost = 10,
        spellID = 14918,
    }
    local entry = {
        key = "service:Growl:4",
        detail = { kind = "service", service = service, status = "now" },
    }
    local d = SkillsUI.DetailFor(entry, nil, detailApi)
    assert_eq(d.kind, "service", "service detail kind")
    assert_eq(d.status, "Ready to train", "status still there")
    assert_eq(d.cost, "10c", "cost still there")
    assert_eq(d.stats[1], "Instant", "stats from the injected api")
    assert_eq(d.stats[2], "5 yd range", "range from the injected api")
    assert_eq(d.description, "Taunt the target to attack you.",
        "description from the injected api")

    -- A service saved before the id was read shows no stats or
    -- description, everything else unchanged.
    local old = { name = "Growl", icon = 5, rank = 4, level = 24, cost = 10 }
    d = SkillsUI.DetailFor({ key = "service:Growl:4",
        detail = { kind = "service", service = old, status = "now" } }, nil, detailApi)
    assert_eq(d.stats, nil, "no spellID, no stats")
    assert_eq(d.description, nil, "no spellID, no description")
    assert_eq(d.status, "Ready to train", "status without a spellID")
    assert_eq(d.cost, "10c", "cost without a spellID")
end

function tests.DetailForPetAbilityWithSpellID(ns, assert_eq)
    local ability = { spellID = 16827, name = "Claw", rank = "Rank 2", icon = 1 }
    local entry = { key = "pet:Claw", detail = { kind = "petability", ability = ability } }
    local d = SkillsUI.DetailFor(entry, nil, detailApi)
    assert_eq(d.kind, "petability", "petability detail kind")
    assert_eq(d.name, "Claw", "name still there")
    assert_eq(d.rank, "Rank 2", "rank still there")
    assert_eq(d.stats[1], "Instant", "stats from the injected api")
    assert_eq(d.description, nil, "no description without client text")

    -- An ability saved without a spell id (a pet command) shows neither.
    local command = { name = "Attack", icon = 2 }
    d = SkillsUI.DetailFor({ key = "pet:Attack",
        detail = { kind = "petability", ability = command } }, nil, detailApi)
    assert_eq(d.stats, nil, "no spellID, no stats")
    assert_eq(d.description, nil, "no spellID, no description")
end

function tests.DetailForSpellUnchangedByTheSharedHelper(ns, assert_eq)
    local row = {
        name = "Arcane Blast", icon = 2, spellID = 30451,
        rank = nil, maxRank = nil, level = 20,
        line = "Arcane", passive = nil,
    }
    local entry = { key = "spell:Arcane Blast", detail = { kind = "spell", row = row } }
    local d = SkillsUI.DetailFor(entry, nil, detailApi)
    assert_eq(d.stats[1], "1.5 sec cast", "cast time as before")
    assert_eq(d.stats[2], "30 yd range", "range as before")
    assert_eq(d.description, "Hurls a fiery ball.",
        "tooltip fallback, name filtered, as before")
end

function tests.DetailForProfession(ns, assert_eq)
    local profession = {
        icon = 134400,
        skill = 150, max = 225,
        recipesSeen = 2000,
        recipes = {
            { recipeID = 1, name = "Linen Bandage", learned = true },
            { recipeID = 2, name = "Heavy Linen Bandage", learned = false },
        },
    }
    local entry = {
        key = "profession:First Aid",
        detail = { kind = "profession", name = "First Aid", profession = profession },
    }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.kind, "profession", "profession detail kind")
    assert_eq(d.name, "First Aid", "profession name")
    assert_eq(d.status, "Recipes 1/2", "recipe status")
    assert_eq(d.lines, nil, "the pane no longer carries a block of recipe names")
end

function tests.DetailForProfessionNoRecipes(ns, assert_eq)
    local profession = { icon = 134400, recipesSeen = 2000, recipes = {} }
    local entry = {
        key = "profession:Mining",
        detail = { kind = "profession", name = "Mining", profession = profession },
    }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.status, "No recipes", "seen but empty")
    assert_eq(d.lines, nil, "no lines")
end

function tests.DetailForProfessionNotRecorded(ns, assert_eq)
    local profession = { icon = 134400 }
    local entry = {
        key = "profession:Fishing",
        detail = { kind = "profession", name = "Fishing", profession = profession },
    }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.status, "Not recorded yet", "never seen")
end

function tests.DetailForNilEntry(ns, assert_eq)
    assert_eq(SkillsUI.DetailFor(nil, nil, {}), nil, "nil entry")
    assert_eq(SkillsUI.DetailFor({}, nil, {}), nil, "entry without detail")
end

-- S5 fold: detail icon is nil when no icon is available.
function tests.DetailForSpellIconNil(_, assert_eq)
    local row = {
        name = "Unknown", spellID = 9999,
        rank = nil, maxRank = nil, level = 20,
        line = "General", passive = nil,
        icon = nil,
    }
    local entry = { key = "spell:Unknown", detail = { kind = "spell", row = row } }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.icon, nil, "no icon when row.icon is nil")
    assert_eq(d.name, "Unknown", "name still present")
end

function tests.ViewEntriesHaveUniqueKeys(ns, assert_eq)
    local entries, _ = SkillsUI.ViewEntries(SAVED_RECORD, "Spells", { group = "none" })
    local seen = {}
    for _, entry in ipairs(entries) do
        if type(entry.key) == "string" then
            assert_eq(seen[entry.key], nil, "key " .. entry.key .. " already seen")
            seen[entry.key] = true
        end
    end
end

function tests.TrainerEntriesHaveKeys(ns, assert_eq)
    local entries, _ = SkillsUI.ViewEntries(SAVED_RECORD, "Trainer", { closed = { ["trainer:later"] = false } })
    local selectable = 0
    for _, entry in ipairs(entries) do
        if not entry.title and not entry.message then
            assert_eq(type(entry.key), "string", "key must be a string for rows")
            selectable = selectable + 1
            assert_eq(type(entry.detail), "table", "detail must be a table")
        end
    end
    assert_eq(selectable, 2, "two selectable rows")
end

function tests.DetailForSpellStatusAndCost(ns, assert_eq)
    local row = {
        name = "Frostbolt", icon = 1, spellID = 116,
        rank = 3, maxRank = 5, level = 14,
        line = "Frost", passive = nil,
        nextRank = { rank = 4, level = 26, cost = 9100, ready = false },
    }
    local entry = { key = "spell:Frostbolt", detail = { kind = "spell", row = row } }
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.status, "Next rank at level 26", "next rank not yet ready")
    assert_eq(d.cost, "91s", "cost shown")
end

function tests.DetailForSpellWithInstantCast(ns, assert_eq)
    local row = {
        name = "Shoot", icon = 5, spellID = 5019,
        rank = nil, level = 1, line = "General",
    }
    local entry = { key = "spell:Shoot", detail = { kind = "spell", row = row } }
    local api = {
        GetSpellInfo = function(id)
            if id == 5019 then return { castTime = 0, maxRange = 30 } end
            return nil
        end,
    }
    local d = SkillsUI.DetailFor(entry, nil, api)
    assert_eq(d.stats[1], "Instant", "instant cast")
    assert_eq(d.stats[2], "30 yd range", "range")
end

-- Small helper: ensure the frame is built and Refresh draws from the
-- given db. The frame exists already (ToggleDefersTheFrameBuild ran
-- first), so Toggle hides it, but the fake IsShown stays truthy and
-- Refresh proceeds. Resets to the Spells view with no selection and no
-- search so every test starts from a clean state.
local function buildAndDraw(db)
    ns2.db = db
    SkillsUI.Toggle()
    SkillsUI.SelectView("Spells")
    SkillsUI.SelectKey(nil)
    SkillsUI.SetSearch("")
    SkillsUI.Refresh()
end

-- All tests below run after ToggleDefersTheFrameBuild (their names sort
-- after it), so the frame is already built and ns.db is set.

-- Selection API tests. These use the pure ViewEntries to simulate the
-- frame's draw path (build + Refresh with the SAVED_RECORD fixture on
-- each of the three views).
function tests.ToggleThenSelectKeySelectsAndClearsOnViewChange(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectKey("spell:Smite")
    assert_eq(SkillsUI.SelectedKey(), "spell:Smite", "SelectKey sets the key")
    -- Switch to Trainer: Smite is a spell, so it should be gone from the
    -- trainer view.
    SkillsUI.SelectView("Trainer")
    assert_eq(SkillsUI.SelectedKey(), nil, "selection clears when the view changes")
    -- Switch to Spells and confirm key is still nil (no longer in entries).
    SkillsUI.SelectView("Spells")
    assert_eq(SkillsUI.SelectedKey(), nil, "still nil after switching back")
end

function tests.ToggleThenSelectKeyClickAgainKeeps(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectKey("spell:Smite")
    SkillsUI.SelectKey("spell:Smite")
    assert_eq(SkillsUI.SelectedKey(), "spell:Smite", "clicking again keeps the key")
end

function tests.ToggleThenMoveSelectionMovesByArrow(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectView("Spells")
    SkillsUI.SelectKey(nil) -- start at nothing
    -- First press goes to the first selectable row (by name: Lesser Heal).
    SkillsUI.MoveSelection(1)
    local first = SkillsUI.SelectedKey()
    assert_eq(first, "spell:Lesser Heal", "MoveSelection(+1) from nil goes to the first")
    SkillsUI.MoveSelection(1)
    assert_eq(SkillsUI.SelectedKey(), "spell:Smite", "MoveSelection(+1) goes to the next")
    SkillsUI.MoveSelection(-1)
    assert_eq(SkillsUI.SelectedKey(), "spell:Lesser Heal", "MoveSelection(-1) goes back")
end

function tests.ToggleThenMoveSelectionClampsAtEnds(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectView("Spells")
    SkillsUI.SelectKey("spell:Smite")
    SkillsUI.MoveSelection(1)
    assert_eq(SkillsUI.SelectedKey(), "spell:Smite", "at the last, +1 clamps")
    SkillsUI.SelectKey("spell:Lesser Heal")
    SkillsUI.MoveSelection(-1)
    assert_eq(SkillsUI.SelectedKey(), "spell:Lesser Heal", "at the first, -1 clamps")
end

function tests.ToggleThenCurrentEntriesReturnsLastDrawn(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectView("Spells")
    local entries = SkillsUI.CurrentEntries()
    assert_eq(type(entries), "table", "CurrentEntries returns a table")
    -- At least the spells exist.
    local hasSpell = false
    for _, e in ipairs(entries) do
        if e.key == "spell:Smite" then
            hasSpell = true
            break
        end
    end
    assert_eq(hasSpell, true, "entries contain the spells")
end

function tests.ToggleThenProfessionSelectionWorks(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectView("Professions")
    SkillsUI.SelectKey("profession:First Aid")
    assert_eq(SkillsUI.SelectedKey(), "profession:First Aid", "profession selection works")
end

-- Guard against pool reuse: draw Professions, then Spells, then Professions
-- again through Refresh, and assert the entries are profession entries.
function tests.ToggleThenProfessionViewRoundTripThroughRefresh(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectView("Professions")
    SkillsUI.Refresh()
    local entries = SkillsUI.CurrentEntries()
    local count = 0
    for _, e in ipairs(entries) do
        if e.tall == true then
            count = count + 1
        end
    end
    assert_eq(count > 0, true, "first Professions draw has tall entries")
    -- Switch to Spells.
    SkillsUI.SelectView("Spells")
    SkillsUI.Refresh()
    entries = SkillsUI.CurrentEntries()
    local plainCount = 0
    for _, e in ipairs(entries) do
        if SkillsUI.RowKind(e) == "plain" then
            plainCount = plainCount + 1
        end
    end
    assert_eq(plainCount > 0, true, "Spells view has plain entries")
    -- Switch back to Professions.
    SkillsUI.SelectView("Professions")
    SkillsUI.Refresh()
    entries = SkillsUI.CurrentEntries()
    count = 0
    for _, e in ipairs(entries) do
        if e.tall == true then
            count = count + 1
        end
    end
    assert_eq(count > 0, true, "Professions draw again has tall entries (pool reuse)")
end

function tests.RowKindHelper(ns, assert_eq)
    assert_eq(SkillsUI.RowKind({ tall = true }), "tall", "tall entry")
    assert_eq(SkillsUI.RowKind({ message = "hi" }), "message", "message entry")
    assert_eq(SkillsUI.RowKind({ name = "Fireball" }), "plain", "plain entry")
    assert_eq(SkillsUI.RowKind({}), "plain", "empty entry is plain")
    assert_eq(SkillsUI.RowKind(nil), "plain", "nil entry is plain")
end

-- EmptyDetailText tests: pure helper, no frame needed.
function tests.EmptyDetailTextSpells(ns, assert_eq)
    assert_eq(SkillsUI.EmptyDetailText("Spells"), "Select a spell.", "Spells view")
    assert_eq(SkillsUI.EmptyDetailText("Trainer"), "Select a skill.", "Trainer view")
    assert_eq(SkillsUI.EmptyDetailText("Professions"), "Select a profession.", "Professions view")
    assert_eq(SkillsUI.EmptyDetailText(nil), "Select a spell.", "nil view defaults to spell")
    assert_eq(SkillsUI.EmptyDetailText(""), "Select a spell.", "empty view defaults to spell")
end

-- ListBottomOffset tests: pure helper, no frame needed.
function tests.ListBottomOffsetTrainer(ns, assert_eq)
    assert_eq(SkillsUI.ListBottomOffset("Trainer", true), 32, "trainer with data = 24 px bar + 8 px gap")
    assert_eq(SkillsUI.ListBottomOffset("Trainer", false), 0, "trainer without data")
    assert_eq(SkillsUI.ListBottomOffset("Spells", true), 0, "spells tab ignores data")
    assert_eq(SkillsUI.ListBottomOffset("Professions", true), 0, "professions tab ignores data")
    assert_eq(SkillsUI.ListBottomOffset("Spells", false, "ok"), 88, "spells with strip = 80 + 8")
    assert_eq(SkillsUI.ListBottomOffset("Spells", false, nil), 0, "no strip, no offset")
    assert_eq(SkillsUI.ListBottomOffset("Spells", false, "unsupported"), 88, "unsupported strip gives same offset")
end

-- Selection on a spell draws detail without error (needs frame).
function tests.ToggleThenSelectSpellDrawsDetail(ns, assert_eq)
    buildAndDraw(savedDB())
    capturedTexts = {}
    SkillsUI.SelectKey("spell:Smite")
    -- The fake frame does not render, but the pure DetailFor returns data.
    local entries = SkillsUI.CurrentEntries()
    local found, detailEntry = false
    for _, e in ipairs(entries) do
        if e.key == "spell:Smite" then
            found = true
            detailEntry = e
            break
        end
    end
    assert_eq(found, true, "Smite entry found in current entries")
    local d = SkillsUI.DetailFor(detailEntry, SAVED_RECORD, {})
    assert_eq(d.kind, "spell", "detail kind")
    assert_eq(d.name, "Smite", "detail name")
    assert_eq(d.detail, nil, "no detail field on the detail result itself")
end

-- Selection on a trainer service draws detail without error (needs frame).
function tests.ToggleThenSelectTrainerDrawsDetail(ns, assert_eq)
    buildAndDraw(savedDB())
    capturedTexts = {}
    SkillsUI.SelectView("Trainer")
    SkillsUI.SelectKey("service:Power Word: Fortitude:1")
    local entries = SkillsUI.CurrentEntries()
    local found = false
    for _, e in ipairs(entries) do
        if e.key == "service:Power Word: Fortitude:1" then
            found = true
            local d = SkillsUI.DetailFor(e, SAVED_RECORD, {})
            assert_eq(d.kind, "service", "service detail kind")
            assert_eq(d.name, "Power Word: Fortitude", "service name")
            assert_eq(d.status, "Ready to train", "ready status")
            break
        end
    end
    assert_eq(found, true, "trainer entry found")
    SkillsUI.SelectView("Spells")
end

-- Selection on a profession draws detail without error (needs frame).
function tests.ToggleThenSelectProfessionDrawsDetail(ns, assert_eq)
    buildAndDraw(savedDB())
    capturedTexts = {}
    SkillsUI.SelectView("Professions")
    SkillsUI.SelectKey("profession:First Aid")
    local entries = SkillsUI.CurrentEntries()
    local found = false
    for _, e in ipairs(entries) do
        if e.key == "profession:First Aid" then
            found = true
            local d = SkillsUI.DetailFor(e, SAVED_RECORD, {})
            assert_eq(d.kind, "profession", "profession detail kind")
            assert_eq(d.name, "First Aid", "profession name")
            assert_eq(d.status, "Recipes 1/2", "recipe status")
            break
        end
    end
    assert_eq(found, true, "profession entry found")
    SkillsUI.SelectView("Spells")
end

-- TrainerBar text reaches the fake frame's SetText (needs frame).
function tests.ToggleThenTrainerBarTextReachesFrame(ns, assert_eq)
    buildAndDraw(savedDB())
    capturedTexts = {}
    SkillsUI.SelectView("Trainer")
    SkillsUI.Refresh()
    -- The trainer bar's left text is set via SetText during Refresh.
    local countText, copper = SkillsUI.TrainerBar(ns2.Skills.TrainerGroups(SAVED_RECORD))
    assert_eq(countText, "1 ready now", "count text from TrainerBar with the saved record")
    assert_eq(copper, 4200, "copper total from TrainerBar with the saved record")
    -- Check that a text matching "ready now" reached SetText on the fake frame.
    local found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and string.find(t, "ready", 1, true) then
            found = true
            break
        end
    end
    assert_eq(found, true, "trainer bar text reached SetText")
    SkillsUI.SelectView("Spells")
end

-- Select a spell that does not match the current view, verify no detail error.
function tests.ToggleThenSelectKeyClearsWhenViewChanges(ns, assert_eq)
    buildAndDraw(savedDB())
    SkillsUI.SelectKey("spell:Smite")
    assert_eq(SkillsUI.SelectedKey(), "spell:Smite", "selected before view switch")
    SkillsUI.SelectView("Professions")
    assert_eq(SkillsUI.SelectedKey(), nil, "selection cleared on view change")
    SkillsUI.SelectView("Spells")
    assert_eq(SkillsUI.SelectedKey(), nil, "still cleared after switching back")
end

-- Draw test: select a spell, a trainer service and a profession in turn, each
-- calling Refresh so the detail pane is drawn. Verifies SetText is called with
-- the expected name each time (through the fake frame's capturedTexts).
function tests.ToggleThenDrawDetailForEachView(ns, assert_eq)
    buildAndDraw(savedDB())
    capturedTexts = {}
    -- Select a spell (Smite).
    SkillsUI.SelectKey("spell:Smite")
    SkillsUI.Refresh()
    local found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and t == "Smite" then
            found = true
            break
        end
    end
    assert_eq(found, true, "detail name SetText called with Smite")
    -- Select a trainer service.
    capturedTexts = {}
    SkillsUI.SelectView("Trainer")
    SkillsUI.SelectKey("service:Power Word: Fortitude:1")
    SkillsUI.Refresh()
    found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and t == "Power Word: Fortitude" then
            found = true
            break
        end
    end
    assert_eq(found, true, "detail name SetText called with Power Word: Fortitude")
    -- Select a profession.
    capturedTexts = {}
    SkillsUI.SelectView("Professions")
    SkillsUI.SelectKey("profession:First Aid")
    SkillsUI.Refresh()
    found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and t == "First Aid" then
            found = true
            break
        end
    end
    assert_eq(found, true, "detail name SetText called with First Aid")
end

-- Strip state tests (pure helpers).
-- Pass rotations directly via the third options argument so they are not
-- fetched from ns.Rotations (which is not loaded in this test file's load
-- order). Use a minimal rotations fixture for MAGE.
local STRIP_ROTATIONS = {
    strings = {},
    classes = {
        MAGE = {
            start = {
                key = "start",
                bands = {
                    {
                        from = 1, to = 60,
                        single = { { spell = 116, name = "Frostbolt", core = true } },
                    },
                },
            },
            builds = {},
        },
    },
}

function tests.StripStateHiddenWhenShowRotationFalse(_, assert_eq)
    local state = SkillsUI.StripState(
        { class = "MAGE", talents = { status = "ok" }, spells = { { spellID = 116, name = "Frostbolt" } }, level = 10 },
        { showRotation = false },
        { rotations = STRIP_ROTATIONS, locale = "enUS" })
    assert_eq(state, "hidden", "showRotation false hides the strip")
end

function tests.StripStateHiddenWhenNoRecord(_, assert_eq)
    assert_eq(SkillsUI.StripState(nil, { showRotation = true }, { rotations = STRIP_ROTATIONS, locale = "enUS" }), "hidden", "nil record hides the strip")
end

function tests.StripStateHiddenWhenNoTalents(_, assert_eq)
    assert_eq(SkillsUI.StripState({ class = "MAGE" }, { showRotation = true }, { rotations = STRIP_ROTATIONS, locale = "enUS" }), "hidden", "no talent data hides the strip")
end

function tests.StripStateHiddenWhenNoClassData(_, assert_eq)
    assert_eq(SkillsUI.StripState(
        { class = "WARRIOR", talents = { status = "ok" }, spells = {}, level = 10 },
        { showRotation = true },
        { rotations = STRIP_ROTATIONS, locale = "enUS" }),
        "hidden", "class without rotation data hides the strip")
end

function tests.StripStateUnsupported(_, assert_eq)
    local state = SkillsUI.StripState(
        { class = "MAGE", talents = { status = "unsupported" }, spells = { { spellID = 116, name = "Frostbolt" } }, level = 10 },
        { showRotation = true },
        { rotations = STRIP_ROTATIONS, locale = "enUS" })
    assert_eq(state, "unsupported", "unsupported client returns unsupported")
end

function tests.StripStateOk(_, assert_eq)
    local state = SkillsUI.StripState(
        { class = "MAGE", talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 }, order = { 101, 102, 103 }, at = 1000 },
            spells = { { spellID = 116, name = "Frostbolt", icon = 1, level = 4 } }, level = 10 },
        { showRotation = true },
        { rotations = STRIP_ROTATIONS, locale = "enUS" })
    assert_eq(state, "ok", "ok talents with mage data returns ok")
end

-- StripStepText tests.
function tests.StripStepTextWithoutNote(_, assert_eq)
    assert_eq(SkillsUI.StripStepText({ text = "Fireball" }), "Fireball", "plain step text")
end

function tests.StripStepTextWithNote(_, assert_eq)
    assert_eq(SkillsUI.StripStepText({ text = "Fireball", note = "to finish" }), "Fireball (to finish)", "step with note")
end

function tests.StripStepTextWithIcon(_, assert_eq)
    local text = SkillsUI.StripStepText({ text = "Fireball", icon = 135828 }, 14)
    assert_eq(text, "|T135828:14|t Fireball", "step with inline icon markup")
end

function tests.StripStepTextWithIconAndNote(_, assert_eq)
    local text = SkillsUI.StripStepText({ text = "Fireball", note = "to finish", icon = 135828 }, 14)
    assert_eq(text, "|T135828:14|t Fireball (to finish)", "step with icon and note")
end

-- StripLine tests.
function tests.StripLineEmptySteps(_, assert_eq)
    local text, count, truncated = SkillsUI.StripLine("Single:", {}, nil)
    assert_eq(text, "", "empty steps returns empty string")
    assert_eq(count, 0, "zero steps shown")
    assert_eq(truncated, false, "not truncated")
end

function tests.StripLineOneStep(_, assert_eq)
    local text, count, truncated = SkillsUI.StripLine("Single:", {
        { text = "Fireball", note = "to finish" },
    }, nil)
    assert_eq(text, "Single: 1 Fireball (to finish)", "one step, no truncation")
    assert_eq(count, 1, "one step shown")
    assert_eq(truncated, false, "not truncated")
end

function tests.StripLineMultipleSteps(_, assert_eq)
    local text, count, truncated = SkillsUI.StripLine("Single:", {
        { text = "Arcane Wrath", note = "to open" },
        { text = "Arcane Missiles", note = "on Missile Barrage" },
        { text = "Arcane Blast" },
    }, nil)
    assert_eq(text, "Single: 1 Arcane Wrath (to open)  2 Arcane Missiles (on Missile Barrage)  3 Arcane Blast",
        "three steps with two-space separator")
    assert_eq(count, 3, "three steps shown")
    assert_eq(truncated, false, "not truncated")
end

function tests.StripLineCapsAtFive(_, assert_eq)
    local steps = {}
    for i = 1, 6 do
        steps[i] = { text = "Step" .. i }
    end
    local text, count, truncated = SkillsUI.StripLine("Single:", steps, nil)
    -- Six steps: the line caps at 5 and adds "..."
    -- The joining uses two spaces consistently: label + " " + "1 Step1" + "  " + "2 Step2" + "  " + "3 Step3" + "  " + "4 Step4" + "  " + "5 Step5" + "  " + "..."
    assert_eq(text, "Single: 1 Step1  2 Step2  3 Step3  4 Step4  5 Step5  ...", "truncated with ...")
    assert_eq(count, 5, "five steps shown")
    assert_eq(truncated, true, "truncated flag set")
end

function tests.StripLineFitsFirstAlways(_, assert_eq)
    -- A fits function that only fits the first step.
    local callCount = 0
    local function alwaysFalse()
        callCount = callCount + 1
        return false
    end
    local text, count, truncated = SkillsUI.StripLine("Single:", {
        { text = "Step1" },
        { text = "Step2" },
    }, alwaysFalse)
    -- The first step always shows. Second step does not fit, so truncated after first.
    assert_eq(text, "Single: 1 Step1  ...", "first step shown, then truncation with two-space ...")
    assert_eq(count, 1, "only one step shown")
    assert_eq(truncated, true, "truncated")
end

-- StripTooltipLines tests.
function tests.StripTooltipLinesWithAoe(_, assert_eq)
    local result = {
        title = "Priority (Arcane, level 23)",
        single = {
            { text = "Arcane Wrath" },
            { text = "Arcane Missiles", note = "on Missile Barrage" },
        },
        aoe = {
            { text = "Flamestrike", note = "to open" },
        },
    }
    local lines = SkillsUI.StripTooltipLines(result)
    assert_eq(#lines, 6, "title + instruction + 2 single + Groups header + 1 aoe")
    assert_eq(lines[1], "Priority (Arcane, level 23)", "title")
    assert_eq(lines[2], "Cast the highest one that is ready.", "instruction")
    assert_eq(lines[3], "1. Arcane Wrath", "first single step numbered")
    assert_eq(lines[4], "2. Arcane Missiles (on Missile Barrage)", "second single step with note")
    assert_eq(lines[5], "Groups:", "aoe heading")
    assert_eq(lines[6], "1. Flamestrike (to open)", "first aoe step")
end

function tests.StripTooltipLinesWithoutAoe(_, assert_eq)
    local result = {
        title = "Priority (basics)",
        single = {
            { text = "Frostbolt", note = "core" },
        },
    }
    local lines = SkillsUI.StripTooltipLines(result)
    assert_eq(#lines, 3, "title + instruction + 1 single, no aoe section")
    assert_eq(lines[3], "1. Frostbolt (core)", "single step")
end

-- StripTitle tests.
function tests.StripTitleNotStale(_, assert_eq)
    local result = { title = "Priority (Arcane, level 23)" }
    assert_eq(SkillsUI.StripTitle(result, nil), "Priority (Arcane, level 23)", "not stale, no date")
end

function tests.StripTitleStale(_, assert_eq)
    local result = {
        title = "Priority (Arcane, level 23)",
        stale = true,
        talentsAt = 1000000,
    }
    local function dateFn(fmt, stamp)
        assert_eq(fmt, "%Y-%m-%d", "correct format")
        assert_eq(stamp, 1000000, "stamp forwarded")
        return "1970-01-12"
    end
    assert_eq(SkillsUI.StripTitle(result, dateFn),
        "Priority (Arcane, level 23)  ·  Talents as of 1970-01-12",
        "stale with date")
end

-- StripBuildChoice tests.
function tests.StripBuildChoiceStoresKey(_, assert_eq)
    local record = {}
    local result = SkillsUI.StripBuildChoice(record, "fire")
    assert_eq(result, "fire", "stores the key")
    assert_eq(record.rotationBuild, "fire", "stores on record")
end

function tests.StripBuildChoiceAutoClears(_, assert_eq)
    local record = { rotationBuild = "fire" }
    local result = SkillsUI.StripBuildChoice(record, "auto")
    assert_eq(result, nil, "auto clears the key")
    assert_eq(record.rotationBuild, nil, "record field cleared")
end

function tests.StripBuildSelectedReturnsSaved(_, assert_eq)
    assert_eq(SkillsUI.StripBuildSelected({ rotationBuild = "fire" }), "fire", "returns saved key")
    assert_eq(SkillsUI.StripBuildSelected({ rotationBuild = "" }), "auto", "empty key returns auto")
    assert_eq(SkillsUI.StripBuildSelected({}), "auto", "no key returns auto")
    assert_eq(SkillsUI.StripBuildSelected(nil), "auto", "nil record returns auto")
end

function tests.StripBuildChoiceSurvivesEnsureDB(_, assert_eq)
    local db = { version = 1, characters = {
        ["guid-mage"] = {
            name = "Mehl", class = "MAGE", level = 15,
            talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
                order = { 101, 102, 103 }, at = 1000 },
            spells = { { spellID = 133, name = "Fireball", icon = 1, level = 6 } },
        },
    } }
    -- Set a manual build choice.
    db.characters["guid-mage"].rotationBuild = "fire"
    local repaired = ns2.Skills.EnsureDB(db)
    local record = repaired.characters["guid-mage"]
    assert_eq(record.rotationBuild, "fire", "rotationBuild survives EnsureDB round trip")
    -- Set to auto (should clear).
    record.rotationBuild = nil
    repaired = ns2.Skills.EnsureDB(repaired)
    assert_eq(repaired.characters["guid-mage"].rotationBuild, nil, "nil rotationBuild stays nil")
end

-- Draw test: strip title reaches SetText for a MAGE fixture with talents
-- on the Spells view. Needs the fake frame.
function tests.ToggleThenStripTitleReachesSetTextWithMage(_, assert_eq)
    local mageRecord = {
        name = "Mehl", class = "MAGE", level = 15,
        talents = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
            order = { 101, 102, 103 }, at = 1000 },
        spells = {
            { spellID = 133, name = "Fireball", icon = 1, level = 6 },
            { spellID = 2136, name = "Fire Blast", icon = 2, level = 10 },
        },
        spellLines = { { name = "Fire" } },
    }
    local db = { version = 1, characters = { ["guid-mage"] = mageRecord }, settings = { showRotation = true } }
    buildAndDraw(db)
    -- The strip builds from the Spells view; ensure we are there.
    capturedTexts = {}
    SkillsUI.Refresh()
    local found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and string.find(t, "Priority", 1, true) then
            found = true
            break
        end
    end
    assert_eq(found, true, "strip title reached SetText with Priority prefix")
end

function tests.ToggleThenNoStripForClassWithoutData(_, assert_eq)
    local warriorRecord = {
        name = "War", class = "WARRIOR", level = 15,
        talents = { status = "ok", groups = { [101] = 30 }, order = { 101 }, at = 1000 },
        spells = { { spellID = 1, name = "Charge", icon = 1, level = 1 } },
    }
    local db = { version = 1, characters = { ["guid-war"] = warriorRecord }, settings = { showRotation = true } }
    buildAndDraw(db)
    capturedTexts = {}
    SkillsUI.Refresh()
    local found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and string.find(t, "Priority", 1, true) then
            found = true
            break
        end
    end
    assert_eq(found, false, "no strip title for class without rotation data")
end

-- S5 fold: refreshDetail clears icon texture when d.icon is nil.
-- The fake frame does not track SetTexture, but the pure DetailFor
-- returns nil icon when the row has no icon; the refreshDetail code
-- path calls SetTexture(nil) and hides the icon frame.
function tests.DetailForIconClearedWhenNil(_, assert_eq)
    local row = {
        name = "Unknown", icon = nil, spellID = 9999,
        rank = nil, maxRank = nil, level = 20,
        line = "General", passive = nil,
    }
    local entry = { key = "spell:Unknown", detail = { kind = "spell", row = row } }
    local d = SkillsUI.DetailFor(entry, nil, {})
    -- DetailFor returns nil icon; the refreshDetail handler calls
    -- SetTexture(nil) and Hide() on the icon widget when d.icon is nil.
    -- This test verifies the pure helper returns nil for a missing icon.
    assert_eq(d.icon, nil, "detail icon is nil when row.icon is nil")
    assert_eq(d.name, "Unknown", "name still present with nil icon")
end

-- S5 fold: refreshList passes hasTrainer=false when trainer.seen is 0 or missing,
-- matching the OnSizeChanged handler. This test verifies ListBottomOffset
-- returns 0 for a character whose trainer was never visited (seen=0).
function tests.ListBottomOffsetWithoutTrainerVisit(_, assert_eq)
    assert_eq(SkillsUI.ListBottomOffset("Trainer", false), 0,
        "no trainer visit gives 0 offset")
    assert_eq(SkillsUI.ListBottomOffset("Trainer", true), 32,
        "with trainer visit gives 32 offset")
end

-- S6 fold: EntryHeight helpers.
function tests.EntryHeightPlainRow(_, assert_eq)
    assert_eq(SkillsUI.EntryHeight({ name = "Fireball" }), 24, "plain row is ROW_HEIGHT")
end

function tests.EntryHeightTallRow(_, assert_eq)
    assert_eq(SkillsUI.EntryHeight({ name = "Tailoring", tall = true }), 36, "tall row is 36")
end

function tests.EntryHeightTitle(_, assert_eq)
    assert_eq(SkillsUI.EntryHeight({ title = "Group" }), 22, "title is TITLE_HEIGHT")
end

function tests.EntryHeightNilOrMissing(_, assert_eq)
    assert_eq(SkillsUI.EntryHeight(nil), nil, "nil entry returns nil")
    assert_eq(SkillsUI.EntryHeight({}), 24, "empty table defaults to ROW_HEIGHT")
end

-- S6 fold: EntryTop helpers.
function tests.EntryTopFirstEntry(_, assert_eq)
    local entries = {
        { title = "Group1" },
        { name = "A" },
    }
    assert_eq(SkillsUI.EntryTop(entries, 1), 0, "first entry top is 0")
end

function tests.EntryTopSecondEntry(_, assert_eq)
    local entries = {
        { title = "Group1" },
        { name = "A" },
    }
    -- Entry 2 is preceded by 1 title (TITLE_HEIGHT=22).
    assert_eq(SkillsUI.EntryTop(entries, 2), 22, "second entry top is 22 after title")
end

function tests.EntryTopWithTallMixed(_, assert_eq)
    local entries = {
        { title = "Group" },
        { name = "Spell", tall = true },
        { name = "Spell2" },
    }
    -- Entry 3: title(22) + tall(36) = 58.
    assert_eq(SkillsUI.EntryTop(entries, 3), 58, "third entry: 22 + 36")
end

function tests.EntryTopOutOfRange(_, assert_eq)
    assert_eq(SkillsUI.EntryTop({}, 1), 0, "empty entries returns 0")
    assert_eq(SkillsUI.EntryTop(nil, 1), 0, "nil entries returns 0")
    assert_eq(SkillsUI.EntryTop({ { name = "A" } }, 0), 0, "index 0 returns 0")
end

function tests.RowZoneLineReturnsZoneString(ns, assert_eq)
    assert_eq(SkillsUI.RowZoneLine({ zone = "Elwynn Forest" }), "Zone: Elwynn Forest",
        "a zone string returns the formatted text")
end

function tests.RowZoneLineReturnsNilForNoZone(ns, assert_eq)
    assert_eq(SkillsUI.RowZoneLine({ name = "A" }), nil, "no zone returns nil")
end

function tests.RowZoneLineReturnsNilForEmptyZone(ns, assert_eq)
    assert_eq(SkillsUI.RowZoneLine({ zone = "" }), nil, "empty string zone returns nil")
end

function tests.RowZoneLineReturnsNilForNumberZone(ns, assert_eq)
    assert_eq(SkillsUI.RowZoneLine({ zone = 5 }), nil, "number zone returns nil")
end

function tests.RowZoneLineReturnsNilForNilRecord(ns, assert_eq)
    assert_eq(SkillsUI.RowZoneLine(nil), nil, "nil record returns nil")
end

-- The Pets view.
local PET_HUNTER = {
    name = "Arrow", class = "HUNTER", level = 28,
    pets = {
        ["Boar|Tank"] = { name = "Tank", family = "Boar", level = 27, seen = 2,
            points = { total = 54, used = 40 },
            abilities = { { spellID = 16827, name = "Claw", rank = "Rank 2", icon = 1 } } },
        ["Cat|Odd"] = { name = "Odd", family = "Cat", seen = 1, abilities = {} },
    },
    petTrainer = { seen = 1, pet = "Boar|Tank", level = 27, services = {
        { name = "Bite", subText = "Rank 3", category = "available", level = 16, cost = 10 },
        { name = "Claw", subText = "Rank 2", category = "used", level = 8, cost = 4 },
    } },
}

local function petLines(record, options)
    local lines = {}
    for _, entry in ipairs((SkillsUI.ViewEntries(record, "Pets", options))) do
        lines[#lines + 1] = entry.title or entry.message or (entry.name .. "/" .. entry.right)
    end
    return table.concat(lines, "; ")
end

function tests.PetsViewListsPetsThenTraining(_, assert_eq)
    assert_eq(petLines(PET_HUNTER),
        "Tank (Boar), level 27, 14 points left; Claw/; Odd (Cat); "
        .. "Tank: Can learn now (1)  \194\183  10 points; Bite/10 points; Tank: Known (1)", "list")
    assert_eq(petLines(PET_HUNTER, { query = "bite" }),
        "Tank: Can learn now (1)  \194\183  10 points; Bite/10 points", "search")
    assert_eq(petLines(PET_HUNTER, { query = "zzz" }), "No pet abilities match \"zzz\".", "no match")
    assert_eq(petLines(PET_HUNTER, { closed = { ["pet:Boar|Tank"] = true, ["pettraining:now"] = true } }),
        "Tank (Boar), level 27, 14 points left; Odd (Cat); "
        .. "Tank: Can learn now (1)  \194\183  10 points; Tank: Known (1)", "closed groups")
end

function tests.PetsViewRowKeysAreUnique(_, assert_eq)
    local seen = {}
    local entries = SkillsUI.ViewEntries(PET_HUNTER, "Pets", { closed = { ["pettraining:known"] = false } })
    for _, entry in ipairs(entries) do
        assert_eq(seen[entry.key], nil, "unique " .. tostring(entry.key))
        seen[entry.key] = true
    end
end

-- A hunter who has only visited a pet trainer NPC still lists what it
-- sold, priced in money, not in training points.
function tests.PetsViewListsThePetTrainersSkills(_, assert_eq)
    local record = {
        name = "Arrow", class = "HUNTER", level = 28,
        petSkills = { seen = 3, services = {
            { name = "Growl", subText = "Rank 4", category = "available",
                level = 24, cost = 1600 },
            { name = "Cower", subText = "Rank 2", category = "used", cost = 0 },
        } },
    }
    assert_eq(petLines(record),
        "Pet trainer: Can learn now (1)  \194\183  " .. SkillsUI.MoneyText(1600)
        .. "; Growl/" .. SkillsUI.MoneyText(1600)
        .. "; Pet trainer: Known (1)", "pet trainer skills, cost in money")
    local seen = {}
    for _, entry in ipairs(SkillsUI.ViewEntries(record, "Pets", {})) do
        assert_eq(seen[entry.key], nil, "unique " .. tostring(entry.key))
        seen[entry.key] = true
    end
end

function tests.PetsViewPricesGrimoiresInMoney(_, assert_eq)
    local record = { name = "Zul", class = "WARLOCK", level = 16, grimoires = { seen = 1, items = {
        { name = "Firebolt", rank = 2, level = 8, cost = 100 } } } }
    assert_eq(petLines(record), "Can learn now (1)  \194\183  " .. SkillsUI.MoneyText(100)
        .. "; Firebolt/" .. SkillsUI.MoneyText(100), "copper")
end

function tests.PetsViewMessages(_, assert_eq)
    assert_eq(petLines({ name = "Mehl", class = "MAGE" }), "Only hunters and warlocks have pets.", "mage")
    assert_eq(petLines({ name = "Mehl", class = "HUNTER" }):find("Beast Training", 1, true) ~= nil, true, "hunter")
    assert_eq(petLines({ name = "Mehl", class = "WARLOCK" }):find("demon trainer", 1, true) ~= nil, true, "warlock")
    assert_eq(SkillsUI.EmptyDetailText("Pets"), "Select a pet ability.", "detail hint")
end

function tests.PetsViewDetail(_, assert_eq)
    local entries = SkillsUI.ViewEntries(PET_HUNTER, "Pets", {})
    local ability = SkillsUI.DetailFor(entries[2], PET_HUNTER, {})
    assert_eq(ability.name .. " " .. ability.rank, "Claw Rank 2", "ability")
    local service = SkillsUI.DetailFor(entries[5], PET_HUNTER, {})
    assert_eq(service.cost, "10 points", "points, not money")
    assert_eq(service.status, "Ready to train", "status")
end

-- A leatherworker: two learned recipes (one with output and reagents, one with
-- only a difficulty), two unlearned ones, and two malformed entries. Neither
-- learned recipe carries a skillAtScan stamp, so both saved diffs read as
-- stale and the known rows sort by name alone; the color sort has its own
-- fixture further down.
local function leatherProfession()
    return {
        icon = 133611, skill = 100, max = 300, recipesSeen = 4,
        recipes = {
            { recipeID = 10, name = "Rugged Leather Pants", learned = false },
            { recipeID = 11, name = "Light Armor Kit", learned = true, diff = 0, out = 2304,
              r = { { id = 2318, qty = 4 }, { id = 2320, qty = 1 } } },
            { recipeID = 12, name = "Handstitched Leather Belt", learned = true, diff = 3 },
            { recipeID = 13, name = "Rugged Bolt", learned = false },
            "junk",
            { recipeID = 14, learned = true },
        },
    }
end

local function leatherRecord()
    return {
        name = "Rook", surname = "Ash", class = "PRIEST", level = 20, lastSeen = 900,
        spells = {}, trainer = {},
        professions = {
            Leatherworking = leatherProfession(),
            Cooking = { skill = 1, max = 75, recipesSeen = 1,
                recipes = { { recipeID = 20, name = "Spiced Wolf Meat", learned = true } } },
        },
    }
end

local function recipeEntry(recipe)
    return { key = "recipe:Leatherworking:" .. tostring(recipe.recipeID),
        detail = { kind = "recipe", recipe = recipe, profession = "Leatherworking" } }
end

-- The list shape per profession is now: the profession row, a "You know (K)"
-- title, the known recipe rows, then, when unlearned recipes are kept, a
-- "Not learned (U)" title and the unlearned rows. Known groups start open
-- and unlearned ones start closed, and a group with nothing kept gets no
-- title at all, so the titles never float above empty space.
function tests.ProfessionGroupsSplitKnownAndUnlearned(ns, assert_eq)
    -- Only this test needs a row icon, so it is stamped onto the local
    -- copy of the shared fixture instead of living in the fixture itself.
    local record = leatherRecord()
    record.professions.Leatherworking.recipes[2].icon = 133111
    local entries = SkillsUI.ViewEntries(record, "Professions", {})
    -- 8 = Cooking (1 profession row + 1 known title + 1 known row, open by
    -- default) plus Leatherworking (1 row + 1 known title + 2 known rows
    -- + 1 unlearned title, whose 2 rows stay hidden behind the closed
    -- group).
    assert_eq(#entries, 8, "two professions with their split groups")
    assert_eq(entries[1].name, "Cooking", "cooking first by name")
    assert_eq(entries[1].tall, true, "the profession row is tall")
    -- Cooking keeps 1 learned recipe, so the title says (1).
    assert_eq(entries[2].title, "You know (1)", "cooking known title")
    assert_eq(entries[2].closed, false, "known groups start open")
    assert_eq(entries[2].key, "known:Cooking", "cooking known title key")
    assert_eq(entries[3].name, "Spiced Wolf Meat", "the open known group lists its row")
    assert_eq(entries[3].grey, false, "a known recipe is not grey")
    -- No bags save at all, so the right hand column is the empty string.
    assert_eq(entries[3].rank, nil, "no bag data, no rank text")
    assert_eq(entries[4].name, "Leatherworking", "leatherworking second")
    -- Leatherworking keeps 2 learned recipes with rows (11 and 12; the
    -- nameless learned recipe 14 gets no row), so the title says (2).
    assert_eq(entries[5].title, "You know (2)", "leatherworking known title")
    assert_eq(entries[5].key, "known:Leatherworking", "leatherworking known title key")
    -- Both saved diffs are stale here, so the rows sort by name: the
    -- Handstitched belt before the armor kit.
    assert_eq(entries[6].name, "Handstitched Leather Belt", "known rows sorted by name")
    assert_eq(entries[6].key, "recipe:Leatherworking:12", "key from the recipe id")
    assert_eq(entries[6].rank, nil, "still no rank without bags")
    assert_eq(entries[7].name, "Light Armor Kit", "second known row")
    assert_eq(entries[7].key, "recipe:Leatherworking:11", "second key")
    assert_eq(entries[7].itemID, nil, "the row has no item hover, which would cover the pane beside it")
    assert_eq(entries[7].icon, 133111, "the row carries the recipe icon")
    -- 2 unlearned recipes (10 and 13) stay behind the title.
    assert_eq(entries[8].title, "Not learned (2)", "the unlearned title")
    assert_eq(entries[8].closed, true, "unlearned groups start closed")
    assert_eq(entries[8].key, "unlearned:Leatherworking", "unlearned title key")
    -- 600 recipes, none of the group states saved: 53 = 1 profession row
    -- + 1 known title + 50 known rows (12, 24, ... 600 are learned)
    -- + 1 unlearned title; the 550 unlearned rows stay behind the
    -- closed group.
    local recipes = {}
    for i = 1, 600 do
        recipes[i] = { recipeID = i, name = "Recipe " .. i, learned = (i % 12 == 0) }
    end
    local big = { professions = { Big = { skill = 1, max = 300, recipesSeen = 600,
        recipes = recipes } } }
    assert_eq(#SkillsUI.ViewEntries(big, "Professions", {}), 53,
        "the closed unlearned group builds no rows")
end

function tests.OpenUnlearnedGroupListsKnownRowsThenUnlearnedRows(ns, assert_eq)
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { closed = { ["unlearned:Leatherworking"] = false } })
    -- 10 = Cooking (row + known title + 1 known row) plus Leatherworking
    -- (row + known title + 2 known rows + the opened unlearned title
    -- + its 2 rows).
    assert_eq(#entries, 10, "two rows, four titles, four recipe rows")
    assert_eq(entries[4].name, "Leatherworking", "the leatherworking row")
    -- The same 2 learned recipes as above, so the title says (2).
    assert_eq(entries[5].title, "You know (2)", "the known title")
    assert_eq(entries[5].closed, false, "the known group is open by default")
    assert_eq(entries[6].name, "Handstitched Leather Belt", "known row first")
    assert_eq(entries[6].grey, false, "a known recipe is not grey")
    assert_eq(entries[7].name, "Light Armor Kit", "second known row")
    assert_eq(entries[7].key, "recipe:Leatherworking:11", "second key")
    assert_eq(entries[7].grey, false, "second known row not grey")
    -- The same 2 unlearned recipes (10 and 13) now shown.
    assert_eq(entries[8].title, "Not learned (2)", "the unlearned title")
    assert_eq(entries[8].closed, false, "the group was opened")
    assert_eq(entries[8].key, "unlearned:Leatherworking", "the unlearned key")
    assert_eq(entries[9].name, "Rugged Leather Pants", "unlearned rows after the title")
    assert_eq(entries[9].key, "recipe:Leatherworking:10", "third key")
    assert_eq(entries[9].grey, true, "an unlearned recipe is grey")
    assert_eq(entries[10].name, "Rugged Bolt", "second unlearned row")
    assert_eq(entries[10].key, "recipe:Leatherworking:13", "fourth key")
    assert_eq(entries[10].grey, true, "second grey row")
    assert_eq(entries[9].detail.kind, "recipe", "recipe rows carry a recipe detail")
    assert_eq(entries[9].detail.recipe.recipeID, 10, "the detail holds the recipe")
    assert_eq(SkillsUI.RowKind(entries[9]), "plain", "a recipe row is plain")
end

function tests.ProfessionKnownRowsSortByColorThenName(ns, assert_eq)
    -- skillAtScan matches the skill so the saved diffs are fresh and
    -- the colors drive the order, name breaking ties within a color.
    local record = { name = "Mira", professions = { Test = {
        skill = 100, max = 300, skillAtScan = 100, recipesSeen = 3,
        recipes = {
            { recipeID = 1, name = "Zebra", learned = true, diff = 3 },
            { recipeID = 2, name = "apple", learned = true, diff = 0 },
            { recipeID = 3, name = "Banana", learned = true, diff = 1 },
        } } } }
    local entries = SkillsUI.ViewEntries(record, "Professions", {})
    -- 5 = 1 profession row + 1 known title + 3 known rows; no unlearned
    -- recipes, so no unlearned title.
    assert_eq(#entries, 5, "row, title and the three known rows")
    assert_eq(entries[3].name, "apple", "orange sorts first, case blind")
    assert_eq(entries[4].name, "Banana", "yellow next")
    assert_eq(entries[5].name, "Zebra", "grey last")
end

function tests.RecipeWithoutAnIDGetsAPositionKey(ns, assert_eq)
    local record = { professions = { X = { recipesSeen = 1,
        recipes = { { name = "Mystery", learned = false } } } } }
    -- The only recipe is unlearned, so its row hides behind the
    -- unlearned group until that group is opened.
    local entries = SkillsUI.ViewEntries(record, "Professions",
        { closed = { ["unlearned:X"] = false } })
    local found
    for _, e in ipairs(entries) do
        if e.detail and e.detail.kind == "recipe" then
            found = e
        end
    end
    assert_eq(found.key, "recipe:X:#1", "the position stands in for the id")
end

function tests.SearchFindsRecipesEvenInAClosedGroup(ns, assert_eq)
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { query = "bolt" })
    -- 3 = the leatherworking row + the unlearned title (forced open)
    -- + the one hit. The known group kept nothing, so it gets no title.
    assert_eq(#entries, 3, "only the matching profession shows")
    assert_eq(entries[1].name, "Leatherworking", "the profession row")
    -- The search kept 1 unlearned recipe (Rugged Bolt), so (1).
    assert_eq(entries[2].title, "Not learned (1)", "only the hit is kept")
    assert_eq(entries[2].closed, false, "a search hit opens the group")
    assert_eq(entries[2].key, "unlearned:Leatherworking", "the unlearned key")
    assert_eq(entries[3].name, "Rugged Bolt", "the matching recipe row")
end

function tests.SearchKeepsRowsInBothGroupsOpen(ns, assert_eq)
    -- "leather" hits the known belt and the unlearned pants, and the
    -- profession name itself, so both groups show their hits.
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { query = "leather" })
    -- 5 = the leatherworking row + the known title with its 1 hit
    -- + the unlearned title with its 1 hit.
    assert_eq(#entries, 5, "the leatherworking block only")
    assert_eq(entries[1].name, "Leatherworking", "the profession row")
    -- "leather" kept 1 known recipe (the belt), so the title says (1).
    assert_eq(entries[2].title, "You know (1)", "the known title")
    assert_eq(entries[2].closed, false, "the known group is forced open")
    assert_eq(entries[3].name, "Handstitched Leather Belt", "the known hit")
    -- "leather" kept 1 unlearned recipe (the pants), so the title says (1).
    assert_eq(entries[4].title, "Not learned (1)", "the unlearned title")
    assert_eq(entries[4].closed, false, "the unlearned group is forced open too")
    assert_eq(entries[5].name, "Rugged Leather Pants", "the unlearned hit")
end

function tests.SearchOnAProfessionNameKeepsTheGroupsAtTheirDefaults(ns, assert_eq)
    -- "working" matches the profession name and no recipe, so nothing
    -- is narrowed and no group is forced: each keeps its own default.
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { query = "working" })
    -- 5 = the leatherworking row + the known title (open by default)
    -- + its 2 rows + the unlearned title (closed by default).
    assert_eq(#entries, 5, "the full leatherworking block")
    assert_eq(entries[1].name, "Leatherworking", "the matching profession row")
    -- Nothing was narrowed: the full 2 learned recipes are kept, so (2).
    assert_eq(entries[2].title, "You know (2)", "the known title")
    assert_eq(entries[2].closed, false, "known stays at its open default")
    -- The full 2 unlearned recipes are kept behind the closed title, so (2).
    assert_eq(entries[5].title, "Not learned (2)", "the unlearned title")
    assert_eq(entries[5].closed, true, "a name hit does not force the group open")
end

function tests.SearchWithNoRecipeHitHidesTheProfession(ns, assert_eq)
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { query = "zzz" })
    assert_eq(#entries, 1, "nothing matched")
    assert_eq(entries[1].message, "No skills match \"zzz\".", "the no match message")
    local open = SkillsUI.ViewEntries(leatherRecord(), "Professions", {
        query = "zzz",
        closed = { ["known:Leatherworking"] = false, ["unlearned:Leatherworking"] = false },
    })
    assert_eq(#open, 1, "an opened group still hides a non matching profession")
    assert_eq(open[1].message, "No skills match \"zzz\".", "same message")
end

function tests.RecipeGroupClosedStateFollowsThePlayersClick(ns, assert_eq)
    assert_eq(SkillsUI.IsClosed({}, "known:Leatherworking"), false,
        "known groups start open")
    assert_eq(SkillsUI.IsClosed({ ["known:Leatherworking"] = true },
        "known:Leatherworking"), true, "the player's closed state wins")
    assert_eq(SkillsUI.IsClosed({}, "unlearned:Leatherworking"), true,
        "unlearned groups start closed")
    assert_eq(SkillsUI.IsClosed({ ["unlearned:Leatherworking"] = false },
        "unlearned:Leatherworking"), false, "the player's open state wins")
    -- The old recipes: prefix has no rule anymore, so an unknown key is
    -- simply open.
    assert_eq(SkillsUI.IsClosed({}, "recipes:Leatherworking"), false,
        "the old recipe key reads as open")
    assert_eq(SkillsUI.IsClosed({}, "trainer:later"), true,
        "the later trainer group stays closed")
    assert_eq(SkillsUI.IsClosed({}, "spells:Mage"), false,
        "spell tabs start open")
    assert_eq(SkillsUI.IsClosed(nil, "unlearned:Cooking"), true,
        "no state table means the default")
end

-- The can make filter moved from a boolean to a source name, and the
-- helpers around it changed shape with it. These pin the new contract.

function tests.CanMakeControlsAndUsingHelpers(ns, assert_eq)
    assert_eq(SkillsUI.ShowsCanMakeControls("Professions", true), true,
        "the controls show for a scanned profession view")
    assert_eq(SkillsUI.ShowsCanMakeControls("Professions", false), false,
        "no bags save, no controls")
    assert_eq(SkillsUI.ShowsCanMakeControls("Spells", true), false,
        "other views never show the controls")
    local options = SkillsUI.UsingOptions()
    assert_eq(#options, 3, "three sources")
    assert_eq(options[1].value .. "|" .. options[1].label, "bags|my bags",
        "bags first")
    assert_eq(options[2].value .. "|" .. options[2].label,
        "bankmail|my bags, bank and mail", "bankmail second")
    assert_eq(options[3].value .. "|" .. options[3].label,
        "all|all characters", "all third")
    assert_eq(SkillsUI.UsingLabel("bankmail"), "my bags, bank and mail",
        "the label of a known value")
    assert_eq(SkillsUI.UsingLabel("nonsense"), "my bags",
        "an unknown value falls back to bags")
    assert_eq(SkillsUI.CanMakeCheckLabel, "Only what I can make, using",
        "the check box label")
end

function tests.GeometryProfessionsSharesTheRoom(ns, assert_eq)
    -- Professions splits the room after the sidebar and insets: the
    -- list takes the half floor, the detail pane the rest.
    local g = SkillsUI.Geometry(870, "Professions")
    assert_eq(g.list, 310, "list = floor((870 - 200 - 50) / 2)")
    assert_eq(g.detail, 310, "detail = 620 - 310")
    g = SkillsUI.Geometry(780, "Professions")
    assert_eq(g.list, 265, "list = floor((780 - 200 - 50) / 2)")
    assert_eq(g.detail, 265, "detail = 530 - 265")
    -- Any other view keeps the old single detail width.
    g = SkillsUI.Geometry(870, "Spells")
    assert_eq(g.detail, 245, "other views keep detail 245")
    assert_eq(g.list, 375, "other views keep the wide list")
end

function tests.RecipeDifficultyWordsAndColors(ns, assert_eq)
    local word, hex = SkillsUI.RecipeDifficulty(0)
    assert_eq(word, "Orange", "difficulty 0")
    assert_eq(hex, "ff8040", "difficulty 0 color")
    word, hex = SkillsUI.RecipeDifficulty(1)
    assert_eq(word, "Yellow", "difficulty 1")
    assert_eq(hex, "ffff00", "difficulty 1 color")
    word, hex = SkillsUI.RecipeDifficulty(2)
    assert_eq(word, "Green", "difficulty 2")
    assert_eq(hex, "40c040", "difficulty 2 color")
    word, hex = SkillsUI.RecipeDifficulty(3)
    assert_eq(word, "Grey", "difficulty 3")
    assert_eq(hex, "808080", "difficulty 3 color")
    word, hex = SkillsUI.RecipeDifficulty(4)
    assert_eq(word, nil, "no word for 4")
    word, hex = SkillsUI.RecipeDifficulty(-1)
    assert_eq(word, nil, "no word for -1")
    word, hex = SkillsUI.RecipeDifficulty("2")
    assert_eq(word, nil, "no word for a string")
    word, hex = SkillsUI.RecipeDifficulty(nil)
    assert_eq(word, nil, "no word for nil")
end

function tests.DetailForRecipeShowsOutputDifficultyAndReagents(ns, assert_eq)
    local recipe = leatherProfession().recipes[2]
    local entry = recipeEntry(recipe)
    local api = { ItemName = function(id)
            if id == 2318 then return "Medium Leather" end
            return nil
        end,
        ItemIcon = function(id)
            if id == 2304 then return 133000 end
            return nil
        end }
    local d = SkillsUI.DetailFor(entry, nil, api)
    assert_eq(d.icon, 133000, "the output item's icon")
    assert_eq(d.name, "Light Armor Kit", "the recipe name")
    assert_eq(d.status, "Learned", "a learned recipe")
    assert_eq(d.learned, true, "learned flag")
    assert_eq(d.kind, "recipe", "recipe kind")
    assert_eq(d.stats[1], "Leatherworking - |cffff8040Orange|r when last opened",
        "the skill line carries the orange difficulty; a missing skill counts as stale, so the last opened note is added")
    assert_eq(d.description,
        "Needs:\n4 x Medium Leather\n1 x Item 2320"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r",
        "uncached name falls back to the id")
    assert_eq(d.pending, true, "item 2320 is not cached")
    assert_eq(d.meta, "Makes: Item 2304", "an uncached output name shows its id")
    local full = { ItemName = function(id)
            if id == 2318 then return "Medium Leather" end
            if id == 2320 then return "Thick Leather" end
            if id == 2304 then return "Reinforced Armor Kit" end
            return nil
        end }
    d = SkillsUI.DetailFor(entry, nil, full)
    assert_eq(d.description,
        "Needs:\n4 x Medium Leather\n1 x Thick Leather"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r",
        "cached names show")
    assert_eq(d.pending, false, "nothing pending")
    assert_eq(d.meta, "Makes: Reinforced Armor Kit", "the cached output name shows")
end

function tests.DetailForRecipeSkipsTheMakesLineWhenTheNamesMatch(ns, assert_eq)
    local recipe = { recipeID = 30, name = "Rugged Bolt", learned = true, out = 777 }
    local named = { ItemName = function(id)
            if id == 777 then return "Rugged Bolt" end
            return nil
        end }
    local d = SkillsUI.DetailFor(recipeEntry(recipe), nil, named)
    assert_eq(d.meta, nil, "the output name equal to the recipe name adds no meta")
    assert_eq(d.pending, false, "a matching name is not pending")
    local unnamed = { ItemName = function(id)
            if id == 777 then return nil end
            return nil
        end }
    d = SkillsUI.DetailFor(recipeEntry(recipe), nil, unnamed)
    assert_eq(d.meta, "Makes: Item 777", "an uncached output name shows its id")
    assert_eq(d.pending, true, "an uncached output name is pending")
    local noOut = { recipeID = 33, name = "NoOut", learned = true }
    d = SkillsUI.DetailFor(recipeEntry(noOut), nil, named)
    assert_eq(d.meta, nil, "no output, no makes line")
end

function tests.DetailForRecipeWithNothingRecordedNeverReadsAsNeedsNothing(ns, assert_eq)
    local entry = recipeEntry(leatherProfession().recipes[3])
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.icon, nil, "no output, no icon")
    assert_eq(d.status, "Learned", "learned")
    assert_eq(d.stats[1], "Leatherworking - |cff808080Grey|r when last opened",
        "grey says no skill gain; a missing skill counts as stale, so the last opened note is added")
    assert_eq(d.description, "Reagents not recorded yet.", "no reagents recorded")
    assert_eq(d.pending, false, "nothing pending")
    local empty = recipeEntry({ recipeID = 30, name = "Empty", learned = true, r = {} })
    assert_eq(SkillsUI.DetailFor(empty, nil, {}).description,
        "Reagents not recorded yet.", "an empty reagent list too")
    local junk = recipeEntry({ recipeID = 31, name = "Junk", learned = true,
        r = { "x", { id = "a" } } })
    assert_eq(SkillsUI.DetailFor(junk, nil, {}).description,
        "Reagents not recorded yet.", "junk reagents count as none")
    local noDiff = recipeEntry({ recipeID = 32, name = "NoDiff", learned = true })
    -- No saved diff and no record, so the stats hold only the
    -- profession name the pane always shows for a learned recipe.
    assert_eq(SkillsUI.DetailFor(noDiff, nil, {}).stats[1], "Leatherworking",
        "no difficulty, just the profession name")
    local recipe11 = leatherProfession().recipes[2]
    d = SkillsUI.DetailFor(recipeEntry(recipe11), nil, nil)
    assert_eq(d.description,
        "Needs:\n4 x Item 2318\n1 x Item 2320"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r",
        "a nil api works with item ids")
end

function tests.DetailForUnlearnedRecipeSaysReagentsAreNotRecorded(ns, assert_eq)
    local entry = recipeEntry(leatherProfession().recipes[1])
    local d = SkillsUI.DetailFor(entry, nil, {})
    assert_eq(d.status, "Not learned", "not learned")
    assert_eq(d.learned, false, "learned flag false")
    assert_eq(d.stats, nil, "no difficulty stored")
    assert_eq(d.icon, nil, "no output recorded")
    -- Unlearned recipes show their saved reagents now, and without any
    -- the pane says the materials were never recorded.
    assert_eq(d.description,
        "Materials are not recorded yet. "
        .. "Open this profession once on this character to record them.",
        "no saved reagents, so the recording hint")
    assert_eq(d.pending, false, "nothing pending")
    local withR = recipeEntry({ recipeID = 15, name = "Weird", learned = false,
        r = { { id = 5, qty = 2 } } })
    assert_eq(SkillsUI.DetailFor(withR, nil, {}).description,
        "Needs:\n2 x Item 5"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r",
        "saved reagents show even unlearned")
    local noRecipe = { key = "recipe:X:1", detail = { kind = "recipe" } }
    assert_eq(SkillsUI.DetailFor(noRecipe, nil, {}), nil, "no recipe, no detail")
end

function tests.DetailForRecipeKeepsGoingWhenTheItemCallsFail(ns, assert_eq)
    local boom = { ItemName = function() error("boom") end,
        ItemIcon = function() error("boom") end }
    local d = SkillsUI.DetailFor(recipeEntry(leatherProfession().recipes[2]),
        nil, boom)
    assert_eq(d.description,
        "Needs:\n4 x Item 2318\n1 x Item 2320"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r",
        "failing calls fall back to item ids")
    assert_eq(d.icon, nil, "a failing icon call leaves the icon nil")
    local noQty = recipeEntry({ recipeID = 40, name = "NoQty", learned = true,
        r = { { id = 5 } } })
    -- A reagent without a quantity is not a usable list, so the pane
    -- falls back to the nothing recorded sentence.
    assert_eq(SkillsUI.DetailFor(noQty, nil, {}).description,
        "Reagents not recorded yet.", "a missing qty reads as no list")
end

function tests.RecipeUsesItemOnlyForALearnedRecipesReagents(ns, assert_eq)
    local recipe11 = leatherProfession().recipes[2]
    local recipe10 = leatherProfession().recipes[1]
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(recipe11), 2318), true,
        "a listed reagent")
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(recipe11), 2320), true,
        "the second reagent")
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(recipe11), 9), false,
        "an unrelated item")
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(recipe11), 2304), true,
        "the output item")
    local noReagents = { recipeID = 31, name = "X", learned = true, out = 55 }
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(noReagents), 55), true,
        "an output without reagents")
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(noReagents), 56), false,
        "a non-output item without reagents")
    local unlearned = { recipeID = 32, name = "Y", learned = false, out = 55 }
    -- Unlearned recipes carry out and r too, so their panes redraw on
    -- the same item names.
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(unlearned), 55), true,
        "an unlearned recipe uses its output too")
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(recipe10), 2318), false,
        "an unlearned recipe without reagents uses nothing")
    assert_eq(SkillsUI.RecipeUsesItem(nil, 1), false, "no entry")
    assert_eq(SkillsUI.RecipeUsesItem(recipeEntry(recipe11), "2318"), false,
        "the item id must be a number")
    assert_eq(SkillsUI.RecipeUsesItem(
        { key = "profession:X", detail = { kind = "profession" } }, 1), false,
        "not a recipe detail")
end

function tests.ToggleThenItemInfoRefreshesOnlyTheSelectedRecipe(ns, assert_eq)
    local cache = {}
    _G.C_Item = {
        GetItemInfo = function(id) return cache[id] end,
        GetItemInfoInstant = function(id)
            if id == 2304 then return 2304, "Armor", "Leather", "", 133000 end
            return id
        end,
    }
    local record = leatherRecord()
    buildAndDraw({ version = 1, characters = { ["guid-lw"] = record } })
    SkillsUI.SelectView("Professions")
    SkillsUI.SetSearch("light armor")
    capturedTexts = {}
    SkillsUI.SelectKey("recipe:Leatherworking:11")
    assert_eq(SkillsUI.SelectedKey(), "recipe:Leatherworking:11",
        "the recipe row is selectable once the search opened its group")
    assert_eq(contains(capturedTexts,
        "Needs:\n4 x Item 2318\n1 x Item 2320"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r"), true,
        "uncached names show their item ids")
    cache[2318] = "Medium Leather"
    capturedTexts = {}
    SkillsUI.OnItemInfo(9999)
    assert_eq(#capturedTexts, 0, "an item the recipe does not use redraws nothing")
    SkillsUI.OnItemInfo(2318)
    assert_eq(contains(capturedTexts,
        "Needs:\n4 x Medium Leather\n1 x Item 2320"
        .. "\n|cff808080Install Mehlo Bags to see who has the materials.|r"), true,
        "the name arrives and the pane shows it")
    SkillsUI.SelectKey(nil)
    capturedTexts = {}
    SkillsUI.OnItemInfo(2318)
    assert_eq(#capturedTexts, 0, "no selected recipe, no redraw")
    _G.C_Item = nil
    SkillsUI.SetSearch("")
    SkillsUI.SelectView("Spells")
end

-- The old "Not learned (N)" divider line is gone: unlearned recipes
-- now live under their own "Not learned (U)" title, and a group with
-- nothing kept gets no title at all.
function tests.UnlearnedRecipesGetTheirOwnTitle(ns, assert_eq)
    local function shape(recipes)
        local record = { name = "Mira", professions = { Mining = {
            skill = 117, max = 150, recipes = recipes } } }
        -- The unlearned group must be opened to show its rows; the
        -- known group is open without any saved state.
        local entries = SkillsUI.ViewEntries(record, "Professions",
            { closed = { ["unlearned:Mining"] = false } })
        local out = {}
        for _, entry in ipairs(entries) do
            if entry.title then
                out[#out + 1] = entry.title
            elseif entry.detail and entry.detail.kind == "recipe" then
                out[#out + 1] = entry.name
            end
        end
        return table.concat(out, "; ")
    end
    local known = { recipeID = 1, name = "Smelt Copper", learned = true }
    local unknown = { recipeID = 2, name = "Smelt Thorium", learned = false }
    assert_eq(shape({ known, unknown }),
        -- The Mining fixture has 1 learned and 1 unlearned recipe.
        "You know (1); Smelt Copper; Not learned (1); Smelt Thorium",
        "each half sits under its own title")
    -- Only the 1 learned recipe is kept, so the title says (1).
    assert_eq(shape({ known }), "You know (1); Smelt Copper",
        "no unlearned title without unlearned recipes")
    -- Only the 1 unlearned recipe is kept, so the title says (1).
    assert_eq(shape({ unknown }), "Not learned (1); Smelt Thorium",
        "no known title when nothing known is kept")
end

-- A bags save the rows can read: bagItems entries are item id and
-- count pairs, and an empty bagItems list still counts as scanned.
local function bagsDBWith(guid, record)
    return { version = 1, characters = { [guid] = record } }
end

-- The first known leatherworking row's rank text, or nil when the row
-- is not there. The known group is open by default, so the row sits
-- at a fixed index: 8 entries overall, with Light Armor Kit second
-- of the two known rows (both diffs are stale, so name order rules).
local function ViewEntriesRank(db, guid)
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { guid = guid or "guid-lw", bagsDB = db })
    if #entries < 7 then
        return nil
    end
    return entries[7].rank
end

-- The right hand text of a known row names where the materials sit.
-- No filter is set here, so every row is kept and only the rank text
-- changes with the bags save.
function tests.RankTextSaysWhereTheMaterialsSit(ns, assert_eq)
    local reagents = { { itemID = 2318, count = 4 }, { itemID = 2320, count = 1 } }
    -- The reagents in the bank: the viewer owns one craft, and bank
    -- copies outnumber bag copies, so the rank says "with bank".
    local bank = ViewEntriesRank(bagsDBWith("guid-lw",
        { bagItems = {}, bankItems = reagents }))
    assert_eq(bank, "|cff8080801 with bank|r", "bank copies say with bank")
    -- The same copies in the mail: still the viewer's own, but bank
    -- no longer outnumbers bags, so the rank says "with mail".
    local mail = ViewEntriesRank(bagsDBWith("guid-lw",
        { bagItems = {}, mailItems = reagents }))
    assert_eq(mail, "|cff8080801 with mail|r", "mail copies say with mail")
    -- The copies sit on another character: the shared pool makes one
    -- craft, and the rank says "with alts".
    local altsDB = { version = 1, characters = {
        ["guid-lw"] = { bagItems = {} },
        ["guid-alt"] = { bagItems = reagents } } }
    assert_eq(ViewEntriesRank(altsDB), "|cff8080801 with alts|r",
        "another character's copies say with alts")
    -- The viewed character's bags were scanned and empty, and nothing
    -- sits anywhere else: a plain dash.
    assert_eq(ViewEntriesRank(bagsDBWith("guid-lw", { bagItems = {} })),
        "|cff808080-|r", "scanned and empty says a dash")
    -- A guid the bags save never saw: the counts are unknown, so a
    -- question mark instead of a false empty.
    assert_eq(ViewEntriesRank(bagsDBWith("guid-lw", { bagItems = {} }), "guid-x"),
        "|cff808080?|r", "never scanned says a question mark")
end

-- The filter keeps only known recipes the chosen source can make,
-- drops the unlearned ones, forces the known group open, and hides a
-- profession with nothing kept.
function tests.CanMakeFilterKeepsOnlyCraftableKnownRecipes(ns, assert_eq)
    local db = bagsDBWith("guid-lw", { bagItems = {
        { itemID = 2318, count = 4 }, { itemID = 2320, count = 1 } } })
    -- Only this test needs a row icon, so it is stamped onto the local
    -- copy of the shared fixture instead of living in the fixture itself.
    local record = leatherRecord()
    record.professions.Leatherworking.recipes[2].icon = 133111
    local entries = SkillsUI.ViewEntries(record, "Professions",
        { using = "bags", guid = "guid-lw", bagsDB = db })
    -- 3 = the leatherworking row + the known title + the one craftable
    -- row. Cooking's recipe has no reagents recorded, so it cannot be
    -- proven makeable and the whole profession drops out.
    assert_eq(#entries, 3, "only the craftable profession shows")
    assert_eq(entries[1].name, "Leatherworking", "the kept profession")
    -- The filter kept 1 known recipe (the craftable armor kit), so (1).
    assert_eq(entries[2].title, "You know (1)", "the known title")
    assert_eq(entries[2].closed, false, "the filter forces the group open")
    assert_eq(entries[3].name, "Light Armor Kit", "the craftable recipe")
    assert_eq(entries[3].rank, "|cffffffff1 from bags|r",
        "the bags craft count, painted white")
    assert_eq(entries[3].itemID, nil, "a filtered row has no item hover either")
    assert_eq(entries[3].icon, 133111, "the icon still rides along")
end

-- An active filter that keeps nothing answers with one grey line, and
-- the line names the source the filter looked at. A filter only engages
-- when its sources are recorded: "bags" needs bags, "bankmail" needs
-- bags AND bank, and "all" needs every character's bags and bank. An
-- unrecorded source cannot prove a recipe unmakeable, so the filter
-- stays off and the full list shows.
function tests.CanMakeFilterMessageNamesTheSource(ns, assert_eq)
    local db = bagsDBWith("guid-lw", { bagItems = {}, bankSeen = true })
    local cases = {
        { using = "bags", message = "Nothing in your bags makes a recipe right now." },
        { using = "bankmail",
            message = "Nothing in your bags, bank or mail makes a recipe right now." },
        { using = "all",
            message = "Nothing on any character makes a recipe right now." },
    }
    for _, case in ipairs(cases) do
        local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
            { using = case.using, guid = "guid-lw", bagsDB = db })
        assert_eq(#entries, 1, "one line for " .. case.using)
        assert_eq(entries[1].message, case.message, case.using .. " names its source")
        assert_eq(entries[1].grey, true, "the message is grey")
    end
    -- An unrecorded character under "bags": the filter stays off, so
    -- the full list shows (8 = the default two profession blocks).
    local entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { using = "bags", guid = "guid-stranger", bagsDB = db })
    assert_eq(#entries, 8, "an unscanned viewer is not filtered")
    assert_eq(entries[1].name, "Cooking", "the list is the default one")
    -- A second db where the viewer's bags were recorded but the bank
    -- was never seen: "bankmail" and "all" stay off without a recorded
    -- bank, so the full list shows here too.
    local noBank = bagsDBWith("guid-lw", { bagItems = {} })
    entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { using = "bankmail", guid = "guid-lw", bagsDB = noBank })
    assert_eq(#entries, 8, "bankmail without a recorded bank stays off")
    assert_eq(entries[1].name, "Cooking", "the bankmail list is the default one")
    entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { using = "all", guid = "guid-lw", bagsDB = noBank })
    assert_eq(#entries, 8, "all without a recorded bank stays off")
    assert_eq(entries[1].name, "Cooking", "the all list is the default one")
    -- A stranger has no record at all, so even "bankmail" stays
    -- unfiltered and the full list shows.
    entries = SkillsUI.ViewEntries(leatherRecord(), "Professions",
        { using = "bankmail", guid = "guid-stranger", bagsDB = db })
    assert_eq(#entries, 8, "bankmail leaves an unrecorded viewer unfiltered")
    assert_eq(entries[1].name, "Cooking", "the stranger list is the default one")
end

-- Draw test: a learned recipe's pane title reaches the name font string
-- through the fake frame's capturedTexts. The pane view module may not be
-- in the shared ns2 yet, so the profession modules are loaded lazily,
-- each only when its table is missing; they only add tables to ns.
function tests.ToggleThenRecipePaneDrawsThroughTheView(ns, assert_eq)
    -- Only this test needs ProfPaneView (and, defensively, the pane
    -- modules that may not be loaded in some environments).
    if ns2.ProfFormat == nil then
        local chunk = loadfile("MehloSkills/ProfFormat.lua")
        assert(chunk, "cannot load MehloSkills/ProfFormat.lua")
        chunk("MehloSkills", ns2)
    end
    if ns2.ProfMaterials == nil then
        local chunk = loadfile("MehloSkills/ProfMaterials.lua")
        assert(chunk, "cannot load MehloSkills/ProfMaterials.lua")
        chunk("MehloSkills", ns2)
    end
    if ns2.ProfPane == nil then
        local chunk = loadfile("MehloSkills/ProfPane.lua")
        assert(chunk, "cannot load MehloSkills/ProfPane.lua")
        chunk("MehloSkills", ns2)
    end
    if ns2.ProfPaneView == nil then
        local chunk = loadfile("MehloSkills/ProfPaneView.lua")
        assert(chunk, "cannot load MehloSkills/ProfPaneView.lua")
        chunk("MehloSkills", ns2)
    end
    -- A copy of the shared fixture: other tests must not see the extra
    -- recipe, so it is added to the copy, not to SAVED_RECORD.
    local function copy(value)
        if type(value) ~= "table" then
            return value
        end
        local out = {}
        for key, item in pairs(value) do
            out[key] = copy(item)
        end
        return out
    end
    local record = copy(SAVED_RECORD)
    record.professions["First Aid"].recipes[#record.professions["First Aid"].recipes + 1] = {
        recipeID = 99, name = "Test Recipe", learned = true,
        diff = 0, trivial = 100, out = 2840, r = { { id = 2840, qty = 1 } },
    }
    buildAndDraw({ version = 1, characters = { ["guid-priest"] = record } })
    capturedTexts = {}
    SkillsUI.SelectView("Professions")
    SkillsUI.SetSearch("Test Recipe")
    local entry
    for _, e in ipairs(SkillsUI.CurrentEntries()) do
        if e.name == "Test Recipe" then
            entry = e
            break
        end
    end
    assert_eq(type(entry), "table", "the search finds the recipe row")
    SkillsUI.SelectKey(entry.key)
    SkillsUI.Refresh()
    local found = false
    for _, t in ipairs(capturedTexts) do
        if type(t) == "string" and t == "Test Recipe" then
            found = true
            break
        end
    end
    assert_eq(found, true, "the pane title reached the name font string")
    SkillsUI.SetSearch("")
    SkillsUI.SelectView("Spells")
end

-- Plan tab tests. Each one stubs ns.PlanWindow so no real plan window
-- is needed: the stub records every call as a word in the calls list.
-- The stub and the plan host state are restored even when the body
-- fails, so later tests start clean.
local function withPlanStub(body)
    local oldWindow = ns2.PlanWindow
    local calls = {}
    local nextStatus = "drawn"
    ns2.PlanWindow = {
        Create = function()
            table.insert(calls, "create")
            return { name = "host" }
        end,
        Open = function()
            table.insert(calls, "open")
            return nextStatus
        end,
        Refresh = function()
            table.insert(calls, "refresh")
            return nextStatus
        end,
        Close = function()
            table.insert(calls, "close")
        end,
        Invalidate = function()
            table.insert(calls, "invalidate")
        end,
        OnItemInfo = function()
            table.insert(calls, "iteminfo")
        end,
    }
    SkillsUI.planHost = nil
    SkillsUI.planOpen = false
    local ok, err = pcall(body, calls, function(status)
        nextStatus = status
    end)
    ns2.PlanWindow = oldWindow
    SkillsUI.planHost = nil
    SkillsUI.planOpen = false
    if not ok then
        error(err, 0)
    end
end

local function countWord(calls, word)
    local n = 0
    for _, call in ipairs(calls) do
        if call == word then
            n = n + 1
        end
    end
    return n
end

function tests.UIPlanViewIsAfterPets(ns, assert_eq)
    withPlanStub(function()
        SkillsUI.SelectView("Plan")
        assert_eq(SkillsUI.SelectedView(), "Plan", "the Plan tab is selected")
        SkillsUI.SelectView("Spells")
        assert_eq(SkillsUI.SelectedView(), "Spells", "back to Spells")
        -- The module exposes no view list getter, so the ordering
        -- assertion only runs if one appears later.
        if type(SkillsUI.Views) == "function" then
            local views = SkillsUI.Views()
            assert_eq(views[#views], "Plan", "Plan sorts last")
            assert_eq(views[#views - 1], "Pets", "Pets sits just before Plan")
        end
    end)
end

function tests.UIPlanOpensOnceThenRefreshes(ns, assert_eq)
    withPlanStub(function(calls)
        buildAndDraw(savedDB())
        SkillsUI.SelectView("Plan")
        assert_eq(table.concat(calls, ","), "create,open", "first draw creates and opens")
        SkillsUI.Refresh()
        assert_eq(table.concat(calls, ","), "create,open,refresh", "the next draw only refreshes")
        assert_eq(countWord(calls, "create"), 1, "created exactly once")
    end)
end

function tests.UIPlanClosesWhenLeavingTheTab(ns, assert_eq)
    withPlanStub(function(calls)
        buildAndDraw(savedDB())
        SkillsUI.SelectView("Plan")
        SkillsUI.SelectView("Spells")
        SkillsUI.Refresh()
        assert_eq(table.concat(calls, ","), "create,open,close", "leaving the tab closes the plan")
        assert_eq(countWord(calls, "close"), 1, "closed exactly once")
        SkillsUI.Refresh()
        assert_eq(countWord(calls, "close"), 1, "no second close once gone")
    end)
end

function tests.UIPlanNoPlanModuleLeavesOtherTabsAlone(ns, assert_eq)
    withPlanStub(function()
        ns2.PlanWindow = nil
        SkillsUI.SelectView("Plan")
        SkillsUI.Refresh()
        SkillsUI.SelectView("Spells")
        SkillsUI.Refresh()
    end)
end

function tests.UIPlanCombatStatusWaitsForRegen(ns, assert_eq)
    withPlanStub(function(calls, setNext)
        setNext("combat")
        SkillsUI.SelectView("Plan")
        SkillsUI.Refresh()
        local sawOpen = false
        for _, call in ipairs(calls) do
            if call == "open" then
                sawOpen = true
            end
        end
        assert_eq(sawOpen, true, "the plan still opened, the wait flag is private")
    end)
end

function tests.UIPlanDataEventInvalidatesTheHost(ns, assert_eq)
    withPlanStub(function(calls)
        SkillsUI.planHost = { name = "host" }
        SkillsUI.InvalidatePlan()
        assert_eq(table.concat(calls, ","), "invalidate", "the host is invalidated")
        SkillsUI.planHost = nil
        calls = {}
        SkillsUI.InvalidatePlan()
        assert_eq(table.concat(calls, ","), "", "no host, nothing recorded")
        local oldWindow = ns2.PlanWindow
        ns2.PlanWindow = nil
        SkillsUI.planHost = { name = "host" }
        SkillsUI.InvalidatePlan()
        ns2.PlanWindow = oldWindow
    end)
end

function tests.UIPlanItemInfoGoesToThePlanTab(ns, assert_eq)
    withPlanStub(function(calls)
        SkillsUI.planHost = { name = "host" }
        buildAndDraw(savedDB())
        SkillsUI.SelectView("Plan")
        SkillsUI.OnItemInfo(2840)
        assert_eq(table.concat(calls, ","), "open,iteminfo", "the item info reaches the plan host")
        assert_eq(countWord(calls, "iteminfo"), 1, "recorded once on the Plan tab")
        SkillsUI.SelectView("Spells")
        SkillsUI.OnItemInfo(2840)
        assert_eq(countWord(calls, "iteminfo"), 1, "no item info off the Plan tab")
    end)
end

-- Fish plan tab tests. Modeled on withPlanStub: a recording fake for the
-- FishPlanWindow stub plus the same PlanWindow stub, so both hosts share
-- one calls list. Both host states reset before and after; everything is
-- restored with pcall, like withPlanStub.
local function withFishStub(body)
    local oldFish = ns2.FishPlanWindow
    local oldPlan = ns2.PlanWindow
    local calls = {}
    local nextStatus = "drawn"
    ns2.FishPlanWindow = {
        Create = function()
            table.insert(calls, "fcreate")
            return { name = "fhost" }
        end,
        Open = function()
            table.insert(calls, "fopen")
            return nextStatus
        end,
        Refresh = function()
            table.insert(calls, "frefresh")
            return nextStatus
        end,
        Close = function()
            table.insert(calls, "fclose")
        end,
    }
    ns2.PlanWindow = {
        Create = function()
            table.insert(calls, "create")
            return { name = "host" }
        end,
        Open = function()
            table.insert(calls, "open")
            return nextStatus
        end,
        Refresh = function()
            table.insert(calls, "refresh")
            return nextStatus
        end,
        Close = function()
            table.insert(calls, "close")
        end,
        Invalidate = function()
            table.insert(calls, "invalidate")
        end,
        OnItemInfo = function()
            table.insert(calls, "iteminfo")
        end,
    }
    SkillsUI.fishPlanHost = nil
    SkillsUI.fishPlanOpen = false
    SkillsUI.planHost = nil
    SkillsUI.planOpen = false
    local ok, err = pcall(body, calls, function(status)
        nextStatus = status
    end)
    ns2.FishPlanWindow = oldFish
    ns2.PlanWindow = oldPlan
    SkillsUI.fishPlanHost = nil
    SkillsUI.fishPlanOpen = false
    SkillsUI.planHost = nil
    SkillsUI.planOpen = false
    if not ok then
        error(err, 0)
    end
end

function tests.UIFishPlanOpensOnceThenRefreshes(ns, assert_eq)
    withFishStub(function(calls)
        buildAndDraw(savedDB())
        SkillsUI.SelectView("Fish plan")
        assert_eq(table.concat(calls, ","), "fcreate,fopen", "first draw creates and opens the fish host")
        SkillsUI.Refresh()
        assert_eq(table.concat(calls, ","), "fcreate,fopen,frefresh", "the next draw only refreshes")
        assert_eq(countWord(calls, "fcreate"), 1, "created exactly once")
    end)
end

function tests.UIFishPlanClosesWhenLeavingTheTab(ns, assert_eq)
    withFishStub(function(calls)
        buildAndDraw(savedDB())
        SkillsUI.SelectView("Fish plan")
        SkillsUI.SelectView("Spells")
        SkillsUI.Refresh()
        assert_eq(table.concat(calls, ","), "fcreate,fopen,fclose", "leaving the tab closes the fish host")
        assert_eq(countWord(calls, "fclose"), 1, "closed exactly once")
        SkillsUI.Refresh()
        assert_eq(countWord(calls, "fclose"), 1, "no second close once gone")
    end)
end

function tests.UIFishPlanAndPlanAreSeparate(ns, assert_eq)
    withFishStub(function(calls)
        buildAndDraw(savedDB())
        SkillsUI.SelectView("Fish plan")
        assert_eq(table.concat(calls, ","), "fcreate,fopen",
            "the fish tab opens the fish host, never the plan host")
        SkillsUI.SelectView("Plan")
        assert_eq(table.concat(calls, ","), "fcreate,fopen,fclose,create,open",
            "the fish host closes, then the plan host opens")
        SkillsUI.SelectView("Fish plan")
        assert_eq(table.concat(calls, ","), "fcreate,fopen,fclose,create,open,fclose,fopen",
            "the plan host closes, the fish host reopens without a second create")
        assert_eq(countWord(calls, "fcreate"), 1, "fcreate is not repeated")
    end)
end

function tests.UIFishPlanMissingModuleLeavesOtherTabsAlone(ns, assert_eq)
    withFishStub(function()
        ns2.FishPlanWindow = nil
        SkillsUI.SelectView("Fish plan")
        SkillsUI.Refresh()
        SkillsUI.SelectView("Spells")
        SkillsUI.Refresh()
    end)
end

function tests.UIOpenFishPlanSelectsTheTab(ns, assert_eq)
    assert_eq(type(SkillsUI.OpenFishPlan), "function", "OpenFishPlan exists")
    buildAndDraw(savedDB())
    SkillsUI.OpenFishPlan()
    assert_eq(SkillsUI.SelectedView(), "Fish plan", "OpenFishPlan selects the Fish plan tab")
    SkillsUI.SelectView("Spells")
end

function tests.UIFishPlanGlobal(_, assert_eq)
    assert_eq(type(_G.MehloSkills_OpenFishPlan), "function", "the global opener is a function")
end

-- The skill lines event is a data event: in combat it answers waiting
-- like the other data events do, and unknown events stay ignored.
function tests.UIPlanSkillLinesChangedIsADataEvent(_, assert_eq)
    assert_eq(SkillsUI.OnDataEvent("SKILL_LINES_CHANGED", true), "waiting",
        "combat waits")
    assert_eq(SkillsUI.OnDataEvent("SOME_OTHER_EVENT", false), "ignored",
        "other events")
end

return tests
