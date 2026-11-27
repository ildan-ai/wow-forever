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

-- Trainer rows: pure, needs no frame.
function tests.TrainerRowTextJoinsEveryStoredPart(ns, assert_eq)
    local service = SAVED_RECORD.trainer.services[1]
    assert_eq(SkillsUI.TrainerRowText(service),
        "Power Word: Fortitude Rank 1  level 12  42s", "name, rank, level and cost")
    assert_eq(SkillsUI.TrainerRowText({ name = "Blink", level = 20, cost = 90 }),
        "Blink  level 20  90c", "no rank line, no gap left behind")
    assert_eq(SkillsUI.TrainerRowText({ name = "Blink" }), "Blink", "level and cost left out")
    assert_eq(SkillsUI.TrainerRowText(nil), "", "no service, empty row")
end

-- Profession rows: pure, needs no frame.
function tests.ProfessionRowTextReadsRankAndRecipes(ns, assert_eq)
    local firstAid = SAVED_RECORD.professions["First Aid"]
    assert_eq(SkillsUI.ProfessionRowText("First Aid", firstAid),
        "First Aid  150/225  recipes 1/2", "rank and recipe counts")
    assert_eq(SkillsUI.ProfessionRowText("Cooking", {}),
        "Cooking  recipes 0/0", "no skill yet, the rank slot drops out")
    assert_eq(SkillsUI.ProfessionRowText(nil, nil), "recipes 0/0", "nothing stored")
end

function tests.SortedSpellNamesAlphabetizes(ns, assert_eq)
    assert_eq(SkillsUI.SortedSpellNames(SAVED_RECORD)[1], "Lesser Heal", "a before S")
    assert_eq(SkillsUI.SortedSpellNames(SAVED_RECORD)[2], "Smite", "nameless entries skipped")
    assert_eq(#SkillsUI.SortedSpellNames(SAVED_RECORD), 2, "two named spells")
    assert_eq(#SkillsUI.SortedSpellNames({}), 0, "no spells, empty list")
    assert_eq(#SkillsUI.SortedSpellNames(nil), 0, "no record, empty list")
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
end

-- The header line under the window title: pure, needs no frame.
function tests.HeaderTextJoinsEveryStoredField(ns, assert_eq)
    local record = { level = 24, race = "Human", className = "Priest", zone = "Stormwind City" }
    assert_eq(SkillsUI.HeaderText(record),
        "Level 24 Human Priest  ·  Stormwind City", "all fields, zone after the middle dot")
end

function tests.HeaderTextLeavesMissingPartsOut(ns, assert_eq)
    local record = { level = 24, className = "Priest" }
    assert_eq(SkillsUI.HeaderText(record), "Level 24 Priest", "no race, no zone, no separator")
    assert_eq(SkillsUI.HeaderText({}), "", "nothing stored, empty line")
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

-- Row wrapping for the character tabs: pure, needs no frame.
function tests.TabRowsWrapsPastTheRowLimit(ns, assert_eq)
    local widths = { 80, 80, 80, 80, 80, 80, 80, 80 }
    local rows = SkillsUI.TabRows(widths, 538, 1)
    assert_eq(#rows, 8, "one placement per tab")
    assert_eq(rows[6].row, 1, "sixth tab still fits on row 1")
    assert_eq(rows[7].row, 2, "seventh tab wraps to row 2")
    assert_eq(rows[8].x, 81, "eighth tab chained past the gap")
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
function tests.UIDrawsTrainerRows(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    local showing = SkillsUI.SelectedView()
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(showing, "Trainer", "Trainer view is showing")
    assert_eq(contains(capturedTexts, "Can learn now"), true, "first section title")
    assert_eq(contains(capturedTexts, "Coming up"), true, "second section title")
    assert_eq(contains(capturedTexts, "Power Word: Fortitude Rank 1  level 12  42s"),
        true, "learnable row drawn")
    assert_eq(contains(capturedTexts, "Flash Heal Rank 2  level 26  91s"),
        true, "upcoming row drawn")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsProfessionRows(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Professions")
    SkillsUI.SelectView("Spells")
    assert(ok, err)
    assert_eq(contains(capturedTexts, "First Aid  150/225  recipes 1/2"),
        true, "profession row drawn")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsSpellNames(ns, assert_eq)
    ns2.db = savedDB()
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.Refresh)
    assert(ok, err)
    assert_eq(contains(capturedTexts, "Lesser Heal"), true, "spell name drawn")
    assert_eq(contains(capturedTexts, "Smite"), true, "second spell drawn")
    assert_eq(contains(capturedTexts, "Power Word: Fortitude Rank 1  level 12  42s"),
        false, "trainer rows stay in their own view")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsTheEmptyMessages(ns, assert_eq)
    ns2.db = { version = 1, characters = { ["guid-priest"] = {
        name = "Rook", class = "PRIEST", lastSeen = 0,
        spells = {}, trainer = {}, professions = {},
    } } }
    capturedTexts = {}
    local ok, err = pcall(SkillsUI.SelectView, "Trainer")
    assert(ok, err)
    assert_eq(contains(capturedTexts,
        "Visit your class trainer on this character to record it."), true, "trainer message")
    capturedTexts = {}
    local okProfessions, errProfessions = pcall(SkillsUI.SelectView, "Professions")
    SkillsUI.SelectView("Spells")
    assert(okProfessions, errProfessions)
    assert_eq(contains(capturedTexts,
        "Open a profession window on this character to record it."), true, "professions message")
end

-- PanelTemplates_TabResize(tab, padding, absoluteSize, minWidth, maxWidth):
-- the row limit is the maximum width, so no tab is stretched up to it.
function tests.UIResizesTabsWithTheRowLimitAsMaximum(ns, assert_eq)
    local calls = {}
    local saved = { PanelTemplates_TabResize = _G.PanelTemplates_TabResize }
    _G.PanelTemplates_TabResize = function(...) calls[#calls + 1] = { ... } end
    ns2.db = savedDB()
    local ok, err = pcall(SkillsUI.Refresh)
    _G.PanelTemplates_TabResize = saved.PanelTemplates_TabResize
    assert(ok, err)
    assert_eq(#calls > 0, true, "tabs were resized")
    assert_eq(calls[1][2], 16, "the label insets plus slack")
    assert_eq(calls[1][4], nil, "no minimum width")
    assert_eq(calls[1][5], 538, "the row limit is the maximum width")
end

return tests
