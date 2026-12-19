local ns = ...

-- The recipe detail pane's notes: how old each holder's records are,
-- how many crafts the reagents allow, who else knows the recipe, and
-- what the pane says without Mehlo Bags. The modules do not exist yet,
-- so every test fails until Knowers.lua and RecipePane.lua land.

-- A fresh module set per test, because Stock and Knowers keep their
-- cache in module state and one test must not see another's data.
local function loadModules()
    local ns2 = {}
    for _, name in ipairs({ "Stock", "Knowers", "RecipeMaterials", "RecipePane" }) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.RecipePane) == "table", "RecipePane.lua did not define ns.RecipePane")
    return ns2
end

local function bagsChar(bagsDB, guid, lastSeen, bankSeen)
    local rec = {
        lastSeen = lastSeen, bankScannedAt = bankSeen,
        bagItems = {}, bankItems = {}, bankTabs = {}, mailItems = {}, equipped = {},
    }
    bagsDB.characters[guid] = rec
    return rec
end

-- One skill record per guid with a Mining profession, so the test only
-- appends recipes into the list it gets back.
local function skillChar(skillsDB, guid, name)
    local rec = { name = name, professions = { Mining = { recipes = {} } } }
    skillsDB.characters[guid] = rec
    return rec.professions.Mining.recipes
end

local function ctxFor(ns2, bagsDB, skillsDB, recipe, guid, now)
    return {
        recipe = recipe, professionName = "Mining",
        profession = { skill = 93, skillAtScan = 93 },
        guid = guid, skillsDB = skillsDB, bagsDB = bagsDB, now = now,
        difficulty = function() return nil end,
        api = { ItemName = function() return nil end, ItemIcon = function() return nil end },
    }
end

-- Description lines are joined with a newline, so match whole lines
-- instead of substrings: a substring match would pass on a prefix.
-- Color tags are stripped first, because the note text itself is what
-- each test cares about; the grey wraps are asserted separately.
local function hasLine(text, line)
    local plain = string.gsub(string.gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", "")
    for entry in string.gmatch(plain .. "\n", "(.-)\n") do
        if entry == line then
            return true
        end
    end
    return false
end

local tests = {}

function tests.PaneOlderRecordNotes(_, assert_eq)
    local ns2 = loadModules()
    local now = 8640000
    local day = 86400
    local bagsDB = { characters = {} }
    local skillsDB = { characters = {} }
    -- The viewed character scanned long ago: like anyone else, its old
    -- bags save gets the last seen note, so the counts do not read as
    -- current.
    local va = bagsChar(bagsDB, "va", now - 10 * day, nil)
    va.bagItems = { { itemID = 2840, count = 3 } }
    skillChar(skillsDB, "va", "Val")
    local oc = bagsChar(bagsDB, "oc", now, now - 3 * day)
    oc.bankItems = { { itemID = 2840, count = 5 } }
    skillChar(skillsDB, "oc", "Oc")
    local od = bagsChar(bagsDB, "od", now - day, nil)
    od.bagItems = { { itemID = 2840, count = 2 } }
    skillChar(skillsDB, "od", "Od")
    -- Half a day old is below the one day cutoff, so Ou stays silent.
    local ou = bagsChar(bagsDB, "ou", now - day / 2, nil)
    ou.bagItems = { { itemID = 2840, count = 1 } }
    skillChar(skillsDB, "ou", "Ou")
    -- A nil stamp is its own note, distinct from an old one.
    local on = bagsChar(bagsDB, "on", nil, nil)
    on.bagItems = { { itemID = 2840, count = 1 } }
    skillChar(skillsDB, "on", "On")
    local recipe = { name = "Bar", learned = true, out = 900, r = { { id = 2840, qty = 1 } } }
    local detail = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, recipe, "va", now))
    assert_eq(hasLine(detail.description, "Oc's bank seen 3 days ago"), true,
        "a bank holder three days old gets the bank note")
    assert_eq(string.find(detail.description, "|cff808080Oc's bank seen 3 days ago|r", 1, true) ~= nil,
        true, "the note text is wrapped in the grey color")
    assert_eq(hasLine(detail.description, "Od last seen 1 day ago"), true,
        "a one day old bags holder gets the last seen note")
    assert_eq(hasLine(detail.description, "On's records are undated"), true,
        "a holder without a stamp gets the undated note")
    assert_eq(hasLine(detail.description, "Ou last seen 0 days ago"), false,
        "an age below one day gives no note")
    assert_eq(hasLine(detail.description, "Val last seen 10 days ago"), true,
        "the viewed character's own old bags now give the note: an offline character's bags save is old too, so its counts must not read as current")
    assert_eq(hasLine(detail.description, "Val's bank seen 10 days ago"), false,
        "the viewed character never appears in the notes")
end

function tests.PaneCanMakeLine(_, assert_eq)
    local ns2 = loadModules()
    local bagsDB = { characters = {} }
    local skillsDB = { characters = {} }
    -- Two reagents with different scarcity: the viewer's bags allow
    -- 14 crafts, everyone together allows exactly 121.
    local va = bagsChar(bagsDB, "va", 100, nil)
    va.bagItems = { { itemID = 2840, count = 28 }, { itemID = 3000, count = 70 } }
    skillChar(skillsDB, "va", "Val")
    local ob = bagsChar(bagsDB, "ob", 100, nil)
    ob.bagItems = { { itemID = 2840, count = 214 }, { itemID = 3000, count = 535 } }
    skillChar(skillsDB, "ob", "Ob")
    local recipe = {
        name = "Bar", learned = true, out = 900,
        r = { { id = 2840, qty = 2 }, { id = 3000, qty = 5 } },
    }
    local detail = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, recipe, "va", nil))
    assert_eq(hasLine(detail.description, "Can make: 14 from your bags, 121 with everyone's"), true,
        "the can make line counts crafts, not items")
    -- A reagent nobody holds still prints the line with zeroes.
    local empty = { name = "Zap", learned = true, out = 901, r = { { id = 9999, qty = 1 } } }
    local detail0 = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, empty, "va", nil))
    assert_eq(hasLine(detail0.description, "Can make: 0 from your bags, 0 with everyone's"), true,
        "zero crafts print as zero, not as unknown")
    -- Unlearned recipes word the line around materials, not crafting.
    local unlearned = {
        name = "Zed", learned = false,
        r = { { id = 2840, qty = 2 }, { id = 3000, qty = 5 } },
    }
    local detailU = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, unlearned, "va", nil))
    assert_eq(hasLine(detailU.description, "Materials for 121 crafts with everyone's"), true,
        "an unlearned recipe shows the materials wording")
    assert_eq(hasLine(detailU.description, "Can make: 14 from your bags, 121 with everyone's"), false,
        "an unlearned recipe has no can make line")
end

function tests.PaneFreshBankKeepsOldBagsNote(_, assert_eq)
    local ns2 = loadModules()
    local now = 8640000
    local day = 86400
    local bagsDB = { characters = {} }
    local skillsDB = { characters = {} }
    -- A fresh bank scan must not hide an old bags stamp: the bank note
    -- stays silent, but the last seen note still appears.
    local fb = bagsChar(bagsDB, "fb", now - 3 * day, now - 100)
    fb.bagItems = { { itemID = 2840, count = 1 } }
    fb.bankItems = { { itemID = 2840, count = 2 } }
    skillChar(skillsDB, "fb", "Fb")
    local recipe = { name = "Bar", learned = true, out = 900, r = { { id = 2840, qty = 1 } } }
    local detail = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, recipe, "va", now))
    assert_eq(hasLine(detail.description, "Fb last seen 3 days ago"), true,
        "an old bags stamp survives a fresh bank scan")
    assert_eq(hasLine(detail.description, "Fb's bank seen 0 days ago"), false,
        "a fresh bank gives no bank note")
end

function tests.PaneCanMakeLineUnknownViewer(_, assert_eq)
    local ns2 = loadModules()
    local bagsDB = { characters = {} }
    local skillsDB = { characters = {} }
    -- Another character holds everything, but the viewer has no record
    -- in the bags save at all, so their own bags are unknown, not empty.
    local ob = bagsChar(bagsDB, "ob", 100, nil)
    ob.bagItems = { { itemID = 2840, count = 20 }, { itemID = 3000, count = 50 } }
    skillChar(skillsDB, "ob", "Ob")
    skillChar(skillsDB, "va", "Val")
    local recipe = {
        name = "Bar", learned = true, out = 900,
        r = { { id = 2840, qty = 2 }, { id = 3000, qty = 5 } },
    }
    local detail = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, recipe, "va", nil))
    assert_eq(hasLine(detail.description,
        "Can make: bags not saved for this character, 10 with everyone's"), true,
        "an unsaved viewer gets the not saved wording")
    assert_eq(hasLine(detail.description, "Can make: 10 from your bags"), false,
        "no own bag count is claimed for an unsaved viewer")
    -- The viewer's own bag count is unknown, so the reagent line is
    -- never green even though the raw bag math would pass.
    assert_eq(string.find(detail.description, "|cff40c040Item 2840", 1, true), nil,
        "an unsaved viewer's reagent line is not green")
    -- The unlearned wording stays the same for an unsaved viewer.
    local unlearned = {
        name = "Zed", learned = false,
        r = { { id = 2840, qty = 2 }, { id = 3000, qty = 5 } },
    }
    local detailU = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, unlearned, "va", nil))
    assert_eq(hasLine(detailU.description, "Materials for 10 crafts with everyone's"), true,
        "the unlearned wording is unchanged for an unsaved viewer")
end

function tests.PaneKnownBy(_, assert_eq)
    local ns2 = loadModules()
    local bagsDB = { characters = {} }
    bagsChar(bagsDB, "va", 100, nil)
    local skillsDB = { characters = {} }
    local rVa = skillChar(skillsDB, "va", "Val")
    local rKc = skillChar(skillsDB, "kc", "Kc")
    local rKd = skillChar(skillsDB, "kd", "Kd")
    local rKe = skillChar(skillsDB, "ke", "Ke")
    rVa[1] = { recipeID = 77, learned = true }
    rKc[1] = { recipeID = 77, learned = true }
    rKd[1] = { recipeID = 77, learned = true }
    -- Ke knows a different recipe, so Ke never counts for this one.
    rKe[1] = { recipeID = 55, learned = true }
    local recipe = { name = "Bar", recipeID = 77, learned = true, out = 900, r = { { id = 2840, qty = 1 } } }
    local detail = ns2.RecipePane.Detail(ctxFor(ns2, bagsDB, skillsDB, recipe, "va", nil))
    assert_eq(hasLine(detail.description, "Known by: Kc, Kd"), true,
        "the known by line lists the other knowers by name")
    assert_eq(hasLine(detail.description, "Known by: Kc, Kd, Val"), false,
        "the viewed character is excluded from the list")
end

function tests.PaneWithoutBags(_, assert_eq)
    local ns2 = loadModules()
    local skillsDB = { characters = {} }
    local rKc = skillChar(skillsDB, "kc", "Kc")
    rKc[1] = { recipeID = 77, learned = true }
    local recipe = { name = "Bar", recipeID = 77, learned = true, out = 900, r = { { id = 2840, qty = 2 } } }
    local ctx = ctxFor(ns2, nil, skillsDB, recipe, "va", nil)
    local detail = ns2.RecipePane.Detail(ctx)
    assert_eq(hasLine(detail.description, "Needs:"), true,
        "without bags the needs heading appears")
    assert_eq(hasLine(detail.description, "2 x Item 2840"), true,
        "an unknown reagent name falls back to the item id")
    assert_eq(hasLine(detail.description, "Install Mehlo Bags to see who has the materials."), true,
        "the install hint appears")
    assert_eq(string.find(detail.description,
        "|cff808080Install Mehlo Bags to see who has the materials.|r", 1, true) ~= nil, true,
        "the install hint is wrapped in the grey color")
    assert_eq(hasLine(detail.description, "Known by: Kc"), true,
        "known by still shows without bags")
    assert_eq(hasLine(detail.description, "Can make: 0 from your bags, 0 with everyone's"), false,
        "no can make line without bags")
    assert_eq(hasLine(detail.description, "Materials:"), false,
        "no materials section without bags")
    assert_eq(detail.pending, true, "the unknown reagent name marks the pane pending")
    -- A known name replaces the item id fallback.
    ctx.api = { ItemName = function() return "Copper Bar" end }
    local named = ns2.RecipePane.Detail(ctx)
    assert_eq(hasLine(named.description, "2 x Copper Bar"), true,
        "a known reagent name is used as is")
end

return tests
