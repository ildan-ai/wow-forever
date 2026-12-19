-- Tests for the recipe side of MehloSkills/UI.lua. The UI source for
-- these behaviors does not exist yet, so every test here fails until
-- it lands. The modules load into one shared namespace because the
-- recipe pane reads Stock, Knowers and RecipeMaterials through it;
-- UI.lua needs the permissive fake frame the other UI tests use.
local ns2 = {}

-- UI.lua only touches SlashCmdList at load time, for the slash command.
_G.SlashCmdList = _G.SlashCmdList or {}

-- Permissive fake frame: every field and method is the fake itself, so
-- the deferred frame build would run if it ever fired. The real list
-- build stays deferred until the first Toggle, so nothing calls this.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})
_G.CreateFrame = function() return fakeFrame end
_G.UISpecialFrames = _G.UISpecialFrames or {}

-- UI.lua reads the profession modules through ns at call time, so they
-- must all be loaded here before UI.lua, in dependency order.
local CHUNKS = { "Data", "Stock", "Knowers", "RecipeMaterials", "RecipePane",
    "ProfFormat", "ProfMaterials", "ProfPane", "ProfList", "UI" }
for _, name in ipairs(CHUNKS) do
    local chunk = loadfile("MehloSkills/" .. name .. ".lua")
    assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
    chunk("MehloSkills", ns2)
end
local UI = ns2.SkillsUI
assert(type(UI) == "table", "UI.lua did not define ns.SkillsUI")

local GUID = "g1"

-- A saved miner whose bags hold six Copper Bars, shaped the way the
-- bags addon saves stacks (itemID and count, not id and qty).
local function bagsDB()
    return { characters = {
        [GUID] = { lastSeen = 900, bagItems = { { itemID = 2840, count = 6 } } },
    } }
end

-- A skillsDB shaped the way Knowers expects it, holding the same
-- recipes the record holds, for the pane's "known by" lookups.
local function skillsDB(recipes)
    return { characters = {
        [GUID] = { name = "Rook", professions = { Mining = { recipes = recipes } } },
    } }
end

-- A mining record: one learned recipe that two bars can craft, one
-- learned recipe whose reagent is missing, one unlearned one.
local function miningRecord()
    return {
        name = "Rook", surname = "Ash", class = "PRIEST", level = 20,
        lastSeen = 900, spells = {}, trainer = {},
        professions = {
            Mining = {
                skill = 93, max = 150, skillAtScan = 93, recipesSeen = 3,
                recipes = {
                    { recipeID = 1, name = "Copper Bar", learned = true, diff = 2,
                      trivial = 115, out = 2840, r = { { id = 2840, qty = 2 } } },
                    { recipeID = 2, name = "Rough Boomstick", learned = true, diff = 2,
                      out = 999, r = { { id = 2841, qty = 2 } } },
                    { recipeID = 3, name = "Iron Buckle", learned = false, diff = 2,
                      trivial = 130, r = { { id = 2840, qty = 2 } } },
                },
            },
        },
    }
end

local function recipeEntry(recipe)
    return { key = "recipe:Mining:" .. tostring(recipe.recipeID),
        detail = { kind = "recipe", recipe = recipe, profession = "Mining" } }
end

-- True when the multiline text has the exact line, so the Materials
-- block can be checked one line at a time.
local function hasLine(text, wanted)
    for line in string.gmatch(text or "", "[^\n]+") do
        if line == wanted then
            return true
        end
    end
    return false
end

local function findRow(entries, key)
    for _, entry in ipairs(entries) do
        if entry.key == key then
            return entry
        end
    end
    return nil
end

local tests = {}

-- The pane's material lines join the recipe detail when api.Recipe is
-- injected; the skill and trivial lines come from the record.
function tests.DetailForRecipeBuildsMaterialsAndStats(ns, assert_eq)
    local record = miningRecord()
    local profession = record.professions.Mining
    local recipe = profession.recipes[3]
    local api = { Recipe = {
        guid = GUID, skillsDB = skillsDB(profession.recipes),
        bagsDB = bagsDB(), now = 2000000,
    } }
    local detail = UI.DetailFor(recipeEntry(recipe), record, api)
    assert_eq(detail.kind, "recipe", "still a recipe detail")
    assert_eq(hasLine(detail.description, "Materials:"), true, "the Materials heading")
    assert_eq(detail.stats[1], "Your Mining is 93 of 150", "the skill line")
    assert_eq(detail.stats[2], "grey at 130", "the trivial line")
    for _, line in ipairs(detail.stats) do
        assert_eq(string.find(line, "|cff", 1, true), nil, "no raw color code")
    end
end

-- Old callers pass no api.Recipe at all: the pane must keep returning
-- the plain recipe detail instead of erroring on the missing table.
function tests.DetailForRecipeWithoutApiRecipeStillWorks(ns, assert_eq)
    local record = miningRecord()
    local detail = UI.DetailFor(recipeEntry(record.professions.Mining.recipes[3]), record, {})
    assert_eq(detail.kind, "recipe", "still a recipe detail")
    assert_eq(detail.status, "Not learned", "the unlearned status")
    assert_eq(detail.learned, false, "not learned")
end

-- An unlearned recipe also uses its items: the pane redraws when the
-- output or reagent name arrives even before the recipe is learned.
function tests.RecipeUsesItemCoversUnlearnedRecipes(ns, assert_eq)
    local learned = { detail = { kind = "recipe",
        recipe = { learned = true, out = 2840 } } }
    assert_eq(UI.RecipeUsesItem(learned, 2840), true, "learned output still true")
    local unlearnedOut = { detail = { kind = "recipe",
        recipe = { learned = false, out = 2840 } } }
    assert_eq(UI.RecipeUsesItem(unlearnedOut, 2840), true, "unlearned output")
    local unlearnedReagent = { detail = { kind = "recipe",
        recipe = { learned = false, r = { { id = 2840 } } } } }
    assert_eq(UI.RecipeUsesItem(unlearnedReagent, 2840), true, "unlearned reagent")
    local spell = { detail = { kind = "spell", row = {} } }
    assert_eq(UI.RecipeUsesItem(spell, 2840), false, "not a recipe entry")
    assert_eq(UI.RecipeUsesItem(learned, "2840"), false, "a string id is no id")
end

-- A learned recipe the character's bags can craft shows the white
-- "N from bags" text as its rank and the difficulty color on its name;
-- rows that cannot be crafted keep the color but a grey dash; unlearned
-- rows stay plain grey rows with no rank text at all.
function tests.ViewEntriesRanksCraftsFromBags(ns, assert_eq)
    local entries = UI.ViewEntries(miningRecord(), "Professions", {
        guid = GUID, bagsDB = bagsDB(),
        closed = { ["unlearned:Mining"] = false },
    })
    local craftable = findRow(entries, "recipe:Mining:1")
    assert_eq(craftable.rank,
        ns2.ProfFormat.Paint("ffffff", "3 from bags"),
        "six bars at two each make three crafts from bags")
    assert_eq(craftable.nameColor.r, 64 / 255, "green name color red")
    assert_eq(craftable.nameColor.g, 192 / 255, "green name color green")
    assert_eq(craftable.nameColor.b, 64 / 255, "green name color blue")
    local short = findRow(entries, "recipe:Mining:2")
    assert_eq(short.rank, ns2.ProfFormat.Grey("-"),
        "bags scanned but no bars read as a grey dash")
    assert_eq(type(short.nameColor), "table", "a craftable-nothing row keeps its color")
    assert_eq(short.nameColor.g, 192 / 255, "same green")
    local unlearned = findRow(entries, "recipe:Mining:3")
    assert_eq(unlearned.grey, true, "an unlearned row stays grey")
    assert_eq(unlearned.rank == nil or unlearned.rank == "", true,
        "an unlearned row carries no rank text")
    assert_eq(unlearned.nameColor, nil, "an unlearned row has no name color")
end

-- The rows sit under two titles now: "You know (K)" counts the kept
-- learned recipes and "Not learned (U)" counts the kept unlearned ones,
-- and the old single "Recipes (N)" title is gone.
function tests.ViewEntriesSplitsKnownAndUnlearnedGroups(ns, assert_eq)
    local entries = UI.ViewEntries(miningRecord(), "Professions", {
        guid = GUID, bagsDB = bagsDB(),
        closed = { ["unlearned:Mining"] = false },
    })
    local known = findRow(entries, "known:Mining")
    assert_eq(known.title, "You know (2)", "the known title counts the learned rows")
    assert_eq(known.closed, false, "the known group starts open")
    local unlearned = findRow(entries, "unlearned:Mining")
    assert_eq(unlearned.title, "Not learned (1)", "the unlearned title counts its rows")
    assert_eq(unlearned.closed, false, "the explicit closed entry opens the group")
    assert_eq(findRow(entries, "recipes:Mining"), nil,
        "the old single group title is gone")
    -- The known rows come between their title and the unlearned title.
    local knownIndex, unlearnedIndex, firstRow
    for index, entry in ipairs(entries) do
        if entry.key == "known:Mining" then
            knownIndex = index
        elseif entry.key == "unlearned:Mining" then
            unlearnedIndex = index
        elseif entry.key == "recipe:Mining:1" then
            firstRow = index
        end
    end
    assert_eq(knownIndex < firstRow and firstRow < unlearnedIndex, true,
        "known rows sit between the two titles")
end

-- The Professions summary says how old the viewed character's saved
-- bags are, since the craft counts come from that save; a save below a
-- day old and a missing now stay silent.
function tests.ViewEntriesSaysHowOldTheBagCountsAre(ns, assert_eq)
    local record = miningRecord()
    local bags = bagsDB()
    local _, old = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bags, now = 900 + 3 * 86400 + 5,
    })
    assert_eq(old, "Bag counts from 3 days ago", "a three day old save says so")
    local _, oneDay = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bags, now = 900 + 86400,
    })
    assert_eq(oneDay, "Bag counts from 1 day ago", "exactly one day reads as singular")
    local _, fresh = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bags, now = 900 + 100,
    })
    assert_eq(fresh, "", "a save below one day old gets no caveat")
    local _, noNow = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bags,
    })
    assert_eq(noNow, "", "no now gives no caveat")
end

-- A bag record with a bag list but no numeric lastSeen is undated: the
-- craft counts are real but their age is unknowable, so the summary
-- says so, with or without a now.
function tests.ViewEntriesSaysUndatedBagCounts(ns, assert_eq)
    local record = miningRecord()
    local function undatedDB(lastSeen)
        local bagRecord = { bagItems = { { itemID = 2840, count = 6 } } }
        if lastSeen ~= nil then
            bagRecord.lastSeen = lastSeen
        end
        return { characters = { [GUID] = bagRecord } }
    end
    local _, noDate = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = undatedDB(nil), now = 900 + 86400,
    })
    assert_eq(noDate, "Bag counts have no date", "a bag list with no lastSeen says so")
    local _, noDateNoNow = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = undatedDB(nil),
    })
    assert_eq(noDateNoNow, "Bag counts have no date", "an undated record says so without now too")
    local _, stringDate = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = undatedDB("x"), now = 900 + 86400,
    })
    assert_eq(stringDate, "Bag counts have no date", "a non numeric lastSeen is undated too")
    local _, dated = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = undatedDB(900), now = 900 + 100,
    })
    assert_eq(dated, "", "a recent dated record stays silent")
    local _, missing = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = { characters = {} }, now = 900 + 86400,
    })
    assert_eq(missing, "", "no bag record for the guid stays silent")
end

-- The using filter keeps only learned recipes the chosen source can
-- craft, forces the known title open, counts the kept recipes, drops
-- the unlearned group entirely and drops professions with nothing kept.
function tests.CanMakeFiltersToCraftableRecipes(ns, assert_eq)
    local record = miningRecord()
    record.professions.Cooking = { skill = 1, max = 75, recipesSeen = 1,
        recipes = { { recipeID = 20, name = "Spiced Wolf Meat", learned = true } } }
    local entries = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bagsDB(), using = "bags",
    })
    assert_eq(findRow(entries, "recipe:Mining:1") ~= nil, true, "the craftable recipe stays")
    assert_eq(findRow(entries, "recipe:Mining:2"), nil, "the uncraftable recipe goes")
    assert_eq(findRow(entries, "recipe:Mining:3"), nil, "the unlearned recipe goes")
    assert_eq(findRow(entries, "unlearned:Mining"), nil,
        "an empty unlearned group gets no title")
    local title = findRow(entries, "known:Mining")
    assert_eq(title.title, "You know (1)", "the known title counts the kept recipes")
    assert_eq(title.closed, false, "the group is forced open")
    assert_eq(findRow(entries, "profession:Cooking"), nil, "an empty profession is not listed")
end

-- The using filter and query combine: only recipes matching both stay.
function tests.CanMakeWorksTogetherWithQuery(ns, assert_eq)
    local record = miningRecord()
    record.professions.Mining.recipes = {
        { recipeID = 1, name = "Copper Bar", learned = true, diff = 2,
          r = { { id = 2840, qty = 2 } } },
        { recipeID = 4, name = "Copper Rod", learned = true, diff = 2,
          r = { { id = 2840, qty = 2 } } },
        { recipeID = 5, name = "Rough Stone", learned = true, diff = 2,
          r = { { id = 2840, qty = 2 } } },
    }
    local entries = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bagsDB(), using = "bags", query = "Bar",
    })
    assert_eq(findRow(entries, "recipe:Mining:1") ~= nil, true, "the matching craft stays")
    assert_eq(findRow(entries, "recipe:Mining:4"), nil, "a craft not matching the query goes")
    assert_eq(findRow(entries, "recipe:Mining:5"), nil, "a match that cannot be crafted goes")
end

-- With nothing craftable anywhere the view falls back to one grey
-- message line instead of an empty list.
function tests.CanMakeWithNothingKeptShowsAMessage(ns, assert_eq)
    local record = miningRecord()
    local empty = { characters = { [GUID] = { lastSeen = 900, bagItems = {} } } }
    local entries = UI.ViewEntries(record, "Professions",
        { guid = GUID, bagsDB = empty, using = "bags" })
    assert_eq(#entries, 1, "only the message line")
    assert_eq(entries[1].message, "Nothing in your bags makes a recipe right now.", "the message")
    assert_eq(entries[1].grey, true, "the message is grey")
end

-- Without a bagsDB the using filter is inactive, so old callers see the
-- plain list, rows included, exactly as if the filter had not been set.
function tests.CanMakeWithoutBagsIsIgnored(ns, assert_eq)
    local options = { closed = { ["unlearned:Mining"] = false } }
    local plain = UI.ViewEntries(miningRecord(), "Professions", options)
    local ignored = UI.ViewEntries(miningRecord(), "Professions",
        { using = "bags", closed = { ["unlearned:Mining"] = false } })
    assert_eq(#ignored, #plain, "same length")
    for index = 1, #plain do
        assert_eq(ignored[index].name, plain[index].name, "same row name")
        assert_eq(ignored[index].rank, plain[index].rank, "same rank")
        assert_eq(ignored[index].grey, plain[index].grey, "same grey")
        assert_eq(ignored[index].title, plain[index].title, "same title")
        assert_eq(ignored[index].closed, plain[index].closed, "same open state")
    end
end

-- One scan of the bags, however many recipes read it: the whole view
-- pass plus three detail panes build the stock index exactly once.
function tests.OnePassBuildsTheStockIndexOnce(ns, assert_eq)
    local recipes = {}
    for i = 1, 594 do
        recipes[i] = { recipeID = i, name = "Recipe " .. i,
            learned = (i % 3 == 0), r = { { id = 2840, qty = 2 } } }
    end
    local record = { name = "Rook", surname = "Ash", class = "PRIEST",
        level = 20, lastSeen = 900, spells = {}, trainer = {},
        professions = { Mining = { skill = 93, max = 150, skillAtScan = 93,
            recipesSeen = 594, recipes = recipes } } }
    local db = bagsDB()
    local before = ns2.Stock.builds
    local entries = UI.ViewEntries(record, "Professions",
        { guid = GUID, bagsDB = db, closed = { ["unlearned:Mining"] = false } })
    local api = { Recipe = {
        guid = GUID, skillsDB = skillsDB(recipes), bagsDB = db, now = 2000000 } }
    UI.DetailFor(findRow(entries, "recipe:Mining:1"), record, api)
    UI.DetailFor(findRow(entries, "recipe:Mining:2"), record, api)
    UI.DetailFor(findRow(entries, "recipe:Mining:3"), record, api)
    assert_eq(ns2.Stock.builds - before, 1, "one build for the whole pass")
end

-- The can make controls only make sense on the Professions view of a
-- character whose bags this addon has scanned; the check keeps its
-- label and the using dropdown offers the three filter sources.
function tests.CanMakeControlsAndLabels(ns, assert_eq)
    assert_eq(UI.ShowsCanMakeControls("Professions", true), true, "professions with bags")
    assert_eq(UI.ShowsCanMakeControls("Spells", true), false, "no controls on spells")
    assert_eq(UI.ShowsCanMakeControls("Pets", true), false, "no controls on pets")
    assert_eq(UI.ShowsCanMakeControls("Trainer", true), false, "no controls on trainer")
    assert_eq(UI.ShowsCanMakeControls("Professions", false), false, "no bags, no controls")
    assert_eq(UI.ShowsCanMakeControls("Professions", nil), false, "nil bags, no controls")
    assert_eq(UI.CanMakeCheckLabel, "Only what I can make, using", "the check label")
    local options = UI.UsingOptions()
    assert_eq(#options, 3, "three using choices")
    assert_eq(options[1].value, "bags", "the first choice is bags")
    assert_eq(options[1].label, "my bags", "the bags label")
    assert_eq(options[2].value, "bankmail", "the second choice is bankmail")
    assert_eq(options[2].label, "my bags, bank and mail", "the bankmail label")
    assert_eq(options[3].value, "all", "the third choice is all")
    assert_eq(options[3].label, "all characters", "the all label")
    assert_eq(UI.UsingLabel("bags"), "my bags", "the bags label by value")
    assert_eq(UI.UsingLabel("bankmail"), "my bags, bank and mail",
        "the bankmail label by value")
    assert_eq(UI.UsingLabel("all"), "all characters", "the all label by value")
    assert_eq(UI.UsingLabel("junk"), "my bags", "an unknown value falls back to bags")
    assert_eq(UI.UsingLabel(nil), "my bags", "a nil value falls back to bags")
end

-- The detail title sits beside the recipe's icon when one is drawn,
-- and against the pane edge when none is.
function tests.DetailTitleLayout(ns, assert_eq)
    local withIcon = UI.DetailTitleLayout(true)
    assert_eq(withIcon.nameAnchor, "icon", "the name anchors to the icon")
    assert_eq(withIcon.textLeft, 46, "text clears the icon")
    local noIcon = UI.DetailTitleLayout(false)
    assert_eq(noIcon.nameAnchor, "child", "the name anchors to the child")
    assert_eq(noIcon.textLeft, 4, "text hugs the edge")
end

-- Data events schedule one debounced refresh: one timer no matter how
-- many events arrive before it fires, and combat defers to the regen
-- event instead.
function tests.OnDataEventDebouncesARefresh(ns, assert_eq)
    local savedTimer = _G.C_Timer
    local pending = {}
    _G.C_Timer = { After = function(_, fn) pending[#pending + 1] = fn end }
    local events = { "BAG_UPDATE_DELAYED", "BANKFRAME_CLOSED",
        "MAIL_INBOX_UPDATE", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" }
    for index, event in ipairs(events) do
        assert_eq(UI.OnDataEvent(event, false), "scheduled", event .. " schedules")
        assert_eq(#pending, 1, "still the one timer after " .. event)
    end
    -- Five calls before the timer fires stay one timer (the loop above);
    -- once it runs the next call schedules again.
    local timer = table.remove(pending)
    timer()
    assert_eq(UI.OnDataEvent("BAG_UPDATE_DELAYED", false), "scheduled", "schedules again")
    assert_eq(#pending, 1, "a fresh timer")
    -- Combat waits, and the regen event releases the wait exactly once.
    assert_eq(UI.OnDataEvent("BAG_UPDATE_DELAYED", true), "waiting", "combat waits")
    assert_eq(#pending, 1, "combat queues nothing new")
    assert_eq(UI.OnDataEvent("PLAYER_REGEN_ENABLED", false), "scheduled", "regen releases")
    -- The regen call finds the timer from the schedules-again step still
    -- queued, so it returns scheduled without queuing a second one.
    assert_eq(#pending, 1, "the still queued timer covers the released wait")
    assert_eq(UI.OnDataEvent("PLAYER_REGEN_ENABLED", false), "ignored",
        "regen with nothing waiting")
    assert_eq(UI.OnDataEvent("PLAYER_ENTERING_WORLD", false), "ignored", "other events")
    assert_eq(#pending, 1, "ignored events queue nothing")
    -- The queued function refreshes; with no frame that is a no-op.
    table.remove(pending)()
    assert_eq(#pending, 0, "the queue drained")
    _G.C_Timer = savedTimer
end

-- The using filter says nothing about a character whose bags were never
-- scanned: a bags save holding only another guid's record must leave
-- the list exactly as if the filter were off, and rows must not grow a
-- rank from someone else's bags.
function tests.CanMakeIgnoredForUnknownCharacter(ns, assert_eq)
    local record = miningRecord()
    local other = { characters = {
        ["other-guid"] = { lastSeen = 900, bagItems = { { itemID = 2840, count = 6 } } },
    } }
    -- Known is filled in by Stock at call time; stub it so this test does
    -- not depend on the real bags-save lookup landing first.
    local savedStock = ns2.Stock
    local knownCalls = {}
    ns2.Stock = setmetatable({ Known = function(stock, guid)
        knownCalls[#knownCalls + 1] = guid
        return false
    end }, { __index = savedStock })
    local options = { guid = GUID, bagsDB = other, using = "bags",
        closed = { ["unlearned:Mining"] = false } }
    local plain = UI.ViewEntries(record, "Professions",
        { guid = GUID, closed = { ["unlearned:Mining"] = false } })
    local ignored = UI.ViewEntries(record, "Professions", options)
    assert_eq(#knownCalls > 0, true, "the known check was consulted")
    assert_eq(#ignored, #plain, "same length as the plain list")
    for index = 1, #plain do
        assert_eq(ignored[index].name, plain[index].name, "same row name")
        assert_eq(ignored[index].rank, plain[index].rank, "same rank")
        assert_eq(ignored[index].title, plain[index].title, "same title")
    end
    local craftable = findRow(ignored, "recipe:Mining:1")
    assert_eq(craftable.rank, nil, "an unknown character's rows get no rank")
    ns2.Stock = savedStock
end

-- A search that keeps nothing reads as a search miss, never as a bags
-- answer: the using message only shows for an empty query.
function tests.CanMakeNoMatchSearchUsesTheSearchMessage(ns, assert_eq)
    local record = miningRecord()
    -- Known is filled in by Stock at call time; stub it so the bags save
    -- counts as known for this character without the real lookup.
    local savedStock = ns2.Stock
    ns2.Stock = setmetatable({
        Known = function() return true end,
    }, { __index = savedStock })
    local entries = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bagsDB(), using = "bags", query = "zzz",
    })
    for _, entry in ipairs(entries) do
        assert_eq(entry.message ~= "Nothing in your bags makes a recipe right now.",
            true, "no entry carries the bags message")
    end
    -- The expected text is whatever noMatch produces for this query today.
    local expected = UI.ViewEntries(record, "Professions", { query = "zzz" })
    assert_eq(#entries, #expected, "same shape as the plain search miss")
    for index = 1, #expected do
        assert_eq(entries[index].message, expected[index].message,
            "the search message, not the bags one")
    end
    ns2.Stock = savedStock
end

-- A queued refresh that fires mid combat must not refresh: it waits for
-- the regen event, which then schedules the refresh instead.
function tests.CombatDuringQueuedRefreshWaits(ns, assert_eq)
    local savedTimer = _G.C_Timer
    local savedCombat = _G.InCombatLockdown
    local savedRefresh = UI.Refresh
    local pending = {}
    _G.C_Timer = { After = function(_, fn) pending[#pending + 1] = fn end }
    _G.InCombatLockdown = function() return true end
    local refreshCalls = 0
    UI.Refresh = function() refreshCalls = refreshCalls + 1 end
    assert_eq(UI.OnDataEvent("BAG_UPDATE_DELAYED", false), "scheduled", "queues")
    assert_eq(#pending, 1, "one timer")
    -- The timer fires while combat is on: no refresh, just a wait mark.
    table.remove(pending)()
    assert_eq(refreshCalls, 0, "no refresh in combat")
    assert_eq(#pending, 0, "the queue drained without refreshing")
    -- Combat ends: the wait releases and the refresh is scheduled.
    _G.InCombatLockdown = function() return false end
    assert_eq(UI.OnDataEvent("PLAYER_REGEN_ENABLED", false), "scheduled",
        "regen schedules the waiting refresh")
    assert_eq(refreshCalls, 0, "still nothing ran, it is only scheduled")
    -- Run the leftover queued timer so refreshQueued does not stay true
    -- for later tests: combat is off now, so the refresh runs.
    table.remove(pending)()
    assert_eq(refreshCalls, 1, "the queued refresh ran once out of combat")
    UI.Refresh = savedRefresh
    _G.InCombatLockdown = savedCombat
    _G.C_Timer = savedTimer
end

-- Known rows sort by difficulty color first, orange before green before
-- grey, then by name: rows saved in the opposite order still list easy
-- recipes first.
function tests.KnownRowsSortByColor(ns, assert_eq)
    local record = {
        name = "Rook", surname = "Ash", class = "PRIEST", level = 20,
        lastSeen = 900, spells = {}, trainer = {},
        professions = {
            Mining = {
                skill = 100, max = 150, skillAtScan = 100, recipesSeen = 3,
                recipes = {
                    -- Saved grey first, then green, then orange, the
                    -- opposite of the order the list must show.
                    { recipeID = 1, name = "Zed Stone", learned = true, diff = 3,
                      r = { { id = 2840, qty = 1 } } },
                    { recipeID = 2, name = "Mid Stone", learned = true, diff = 2,
                      r = { { id = 2840, qty = 1 } } },
                    { recipeID = 3, name = "Alpha Stone", learned = true, diff = 0,
                      r = { { id = 2840, qty = 1 } } },
                },
            },
        },
    }
    local entries = UI.ViewEntries(record, "Professions", {
        guid = GUID, bagsDB = bagsDB(),
    })
    local order = {}
    for _, entry in ipairs(entries) do
        if entry.key and string.sub(entry.key, 1, 14) == "recipe:Mining:" then
            order[#order + 1] = entry.key
        end
    end
    assert_eq(table.concat(order, ","),
        "recipe:Mining:3,recipe:Mining:2,recipe:Mining:1",
        "orange, then green, then grey")
end

-- The two group titles start in fixed states: unlearned starts closed
-- while known starts open, and the old recipes key is open too now
-- that its default-closed rule is gone.
function tests.UnlearnedGroupStartsClosed(ns, assert_eq)
    local closed = {}
    assert_eq(UI.IsClosed(closed, "unlearned:Mining"), true,
        "an unlearned group starts closed")
    assert_eq(UI.IsClosed(closed, "known:Mining"), false,
        "a known group starts open")
    assert_eq(UI.IsClosed(closed, "recipes:Mining"), false,
        "the old recipes key is open, its closed default is gone")
end

-- On the Professions view the list and detail split the room beside
-- the sidebar evenly: list takes floor(avail / 2), detail the rest,
-- and every width satisfies the layout equation.
function tests.ProfessionsGeometryShares(ns, assert_eq)
    for _, width in ipairs({ 780, 870, 1400 }) do
        local geom = UI.Geometry(width, "Professions")
        assert_eq(geom.list + geom.detail + 200 + 50, width,
            "list plus detail plus sidebar plus insets fills the frame at " .. width)
        assert_eq(math.abs(geom.list - geom.detail) <= 1, true,
            "the split is even at " .. width)
        assert_eq(geom.list, math.floor((width - 250) / 2),
            "list is floor of half the room at " .. width)
    end
    -- Other views keep the fixed detail pane.
    assert_eq(UI.Geometry(870).detail, 245, "no view keeps the fixed detail")
    assert_eq(UI.Geometry(870, "Spells").detail, 245, "spells keep the fixed detail")
    assert_eq(UI.Geometry(870).list, 375, "no view keeps the fixed list")
end

return tests
