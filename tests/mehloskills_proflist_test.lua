local ns = ...

-- ProfList.Rows over a whole profession: which recipes are learned,
-- how they sort, what the right hand column claims and what the
-- using filter keeps. ProfList.lua does not exist yet, so every test
-- fails until it lands.

-- A fresh module set per test, matching tests/mehloskills_stock_test.lua:
-- real Stock, RecipePane, ProfFormat and ProfList loaded into one clean
-- ns2 per call so no module state leaks between tests.
local function loadAll()
    local ns2 = {}
    local names = { "Stock", "RecipePane", "ProfFormat", "ProfList" }
    for _, name in ipairs(names) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.ProfList) == "table" and type(ns2.ProfList.Rows) == "function",
        "ProfList.lua did not define ns.ProfList.Rows")
    return ns2
end

-- Two characters in one stock index, the shape the alt tests need.
local function stockWith(viewer, other)
    local ns2 = loadAll()
    local index = ns2.Stock.Build({ characters = { viewer = viewer, other = other } })
    return ns2, index
end

-- The difficulty stub the contract fixes: the saved recipe.diff maps to
-- one word and hex, anything unmapped reads as no word at all.
local function difficulty(diff)
    if diff == 0 or diff == 1 then
        return "Orange", "ff8040"
    elseif diff == 2 then
        return "Green", "40c040"
    elseif diff == 3 then
        return "Grey", "808080"
    elseif diff == 4 then
        return "Yellow", "ffff00"
    end
    return nil
end

-- A learned recipe with a saved diff, the shape Effective reads.
local function learned(name, diff, reagents)
    return { name = name, learned = true, diff = diff, r = reagents }
end

-- A profession whose skillAtScan matches the skill unless a test says
-- otherwise, so saved diffs are fresh by default.
local function profession(recipes, skill, skillAtScan)
    return {
        skill = skill,
        max = 300,
        skillAtScan = skillAtScan or skill,
        recipes = recipes,
    }
end

-- The ctx Rows expects, with every optional field spelled out.
local function ctxFor(prof, guid, index, using)
    return {
        profession = prof,
        guid = guid,
        index = index,
        difficulty = difficulty,
        using = using,
    }
end

-- The known names in row order, joined so one assert pins the sort.
local function knownNames(out)
    local names = {}
    for _, item in ipairs(out.known) do
        names[#names + 1] = item.recipe.name
    end
    return table.concat(names, ",")
end

local tests = {}

function tests.sort_by_color_then_name(_, assert_eq)
    local ns2 = loadAll()
    local recipes = {
        learned("banana", 0),
        learned("Apple", 0),
        learned("Zebra", 4),
        learned("mango", 2),
        learned("kiwi", 3),
        -- No diff at all: Effective gives no word, so rank 5. Saved
        -- before the others so saved order differs from rank order.
        learned("zzz ghost", nil),
    }
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "v", nil, nil))
    assert_eq(knownNames(out), "Apple,banana,Zebra,mango,kiwi,zzz ghost",
        "known sorts by rank then case-insensitive name")
    local ranks = { out.known[1].rank, out.known[3].rank, out.known[4].rank,
        out.known[5].rank, out.known[6].rank }
    assert_eq(table.concat(ranks, ","), "1,2,3,4,5",
        "orange yellow green grey unknown give ranks 1 to 5")
    local color = out.known[1].color
    -- A number compared with `or -1` cannot hide a false, so no trap.
    assert_eq(type(color) == "table" and color.r or -1, 1,
        "the orange hex ff8040 gives a red part of 1")
    assert_eq(type(color) == "table" and color.g or -1, 128 / 255,
        "the orange hex gives 128/255 green")
    assert_eq(out.known[6].color == nil, true,
        "a recipe with no word has no color")
end

function tests.stale_never_colors(_, assert_eq)
    local ns2 = loadAll()
    local recipes = { learned("stale one", 2) }
    -- The skill moved since the scan, so the saved green diff is stale.
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100, 90), "v", nil, nil))
    local item = out.known[1]
    assert_eq(item.rank, 5, "a stale difficulty still ranks last")
    assert_eq(item.color == nil, true, "a stale difficulty never colors a row")
    -- The same diff with a fresh scan colors and ranks normally.
    local fresh = ns2.ProfList.Rows(ctxFor(profession(recipes, 100, 100), "v", nil, nil))
    assert_eq(fresh.known[1].rank, 3, "a fresh green diff ranks third")
    assert_eq(type(fresh.known[1].color) == "table", true,
        "a fresh difficulty colors the row")
end

function tests.right_white_bags(_, assert_eq)
    -- Ten of the reagent in bags with qty 5 means two crafts, and the
    -- bag list being present marks bags as recorded, so the right
    -- column paints the count white.
    local recipes = { learned("bag craft", 0, { { id = 2841, qty = 5 } }) }
    local viewer = { lastSeen = 1000, bagItems = { { itemID = 2841, count = 10 } } }
    local ns2 = loadAll()
    local index = ns2.Stock.Build({ characters = { viewer = viewer } })
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", index, nil))
    local item = out.known[1]
    assert_eq(item.right, ns2.ProfFormat.Paint("ffffff", "2 from bags"),
        "enough bags paints the craft count white")
    -- A number compared with `or -1` cannot hide a false, so no trap.
    assert_eq(type(item.crafts) == "table" and item.crafts.bags or -1, 2,
        "the crafts table reports two from bags")
end

function tests.right_with_bank(_, assert_eq)
    local ns2 = loadAll()
    local recipe = learned("bank craft", 0, { { id = 2841, qty = 5 } })
    local prof = profession({ recipe }, 100)
    -- Five in the bank and no bag list: the bank copy covers one craft
    -- and, with zero bags, the text says with bank.
    local bankViewer = { lastSeen = 1000, bankItems = { { itemID = 2841, count = 5 } } }
    local bankIndex = ns2.Stock.Build({ characters = { viewer = bankViewer } })
    local bankOut = ns2.ProfList.Rows(ctxFor(prof, "viewer", bankIndex, nil))
    assert_eq(bankOut.known[1].right, ns2.ProfFormat.Grey("1 with bank"),
        "bank copies read as with bank")
    -- Five in the mail and nothing in bags or bank: the same own count
    -- falls through to the with mail text.
    local mailViewer = { lastSeen = 1000, mailItems = { { itemID = 2841, count = 5 } } }
    local mailIndex = ns2.Stock.Build({ characters = { viewer = mailViewer } })
    local mailOut = ns2.ProfList.Rows(ctxFor(prof, "viewer", mailIndex, nil))
    assert_eq(mailOut.known[1].right, ns2.ProfFormat.Grey("1 with mail"),
        "mail copies read as with mail")
end

function tests.right_with_alts(_, assert_eq)
    -- Only another character holds the reagents, so own is zero and the
    -- shared pool covers three crafts.
    local recipes = { learned("alt craft", 0, { { id = 2841, qty = 5 } }) }
    local viewer = { lastSeen = 1000 }
    local other = { lastSeen = 1000, bagItems = { { itemID = 2841, count = 15 } } }
    local ns2, index = stockWith(viewer, other)
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", index, nil))
    assert_eq(out.known[1].right, ns2.ProfFormat.Grey("3 with alts"),
        "another character's stock reads as with alts")
end

function tests.right_none_and_unknown(_, assert_eq)
    local ns2 = loadAll()
    local recipe = learned("no stock", 0, { { id = 2841, qty = 5 } })
    local prof = profession({ recipe }, 100)
    -- An empty but present bag list says bags were recorded, so nobody
    -- holding anything is a known no: a dash.
    local empty = { lastSeen = 1000, bagItems = {} }
    local emptyIndex = ns2.Stock.Build({ characters = { viewer = empty } })
    local emptyOut = ns2.ProfList.Rows(ctxFor(prof, "viewer", emptyIndex, nil))
    assert_eq(emptyOut.known[1].right, ns2.ProfFormat.Grey("-"),
        "recorded but empty stock reads as a dash")
    -- A record with no bag list at all says bags were never scanned, so
    -- the stock is unknown: a question mark.
    local blind = { lastSeen = 1000 }
    local blindIndex = ns2.Stock.Build({ characters = { viewer = blind } })
    local blindOut = ns2.ProfList.Rows(ctxFor(prof, "viewer", blindIndex, nil))
    assert_eq(blindOut.known[1].right, ns2.ProfFormat.Grey("?"),
        "an unscanned bag list reads as unknown")
end

function tests.no_index_no_right(_, assert_eq)
    local ns2 = loadAll()
    local recipes = {
        learned("green one", 2),
        learned("orange one", 0),
    }
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "v", nil, nil))
    assert_eq(knownNames(out), "orange one,green one",
        "rows still sort by rank without an index")
    assert_eq(out.known[1].right, "", "no index means no right column text")
    assert_eq(out.known[1].crafts == nil, true, "no index means no crafts table")
end

function tests.unlearned_plain(_, assert_eq)
    local ns2 = loadAll()
    -- Two unlearned recipes in saved order that name order would flip.
    local recipes = {
        { name = "b second" },
        { name = "a first", learned = false },
    }
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "v", nil, nil))
    assert_eq(#out.known, 0, "nothing learned means an empty known list")
    assert_eq(#out.unlearned, 2, "both unlearned recipes are listed")
    assert_eq(out.unlearned[1].recipe.name, "b second",
        "unlearned keeps the saved order")
    assert_eq(out.unlearned[2].recipe.name, "a first",
        "unlearned keeps the saved order")
    assert_eq(out.unlearned[1].right, "", "an unlearned row has no right text")
    assert_eq(out.unlearned[1].color == nil, true,
        "an unlearned row has no color")
    assert_eq(out.unlearned[1].rank, 5, "an unlearned row has no word, so rank 5")
end

function tests.filter_three_sources(_, assert_eq)
    local ns2 = loadAll()
    -- Each source adds one more recipe: bags cover the first, the bank
    -- the second and another character the third.
    local recipes = {
        learned("bag craft", 0, { { id = 2841, qty = 5 } }),
        learned("bank craft", 0, { { id = 2842, qty = 5 } }),
        learned("alt craft", 0, { { id = 2843, qty = 5 } }),
        { name = "not learned yet" },
    }
    local viewer = {
        lastSeen = 1000,
        bagItems = { { itemID = 2841, count = 5 } },
        bankItems = { { itemID = 2842, count = 5 } },
    }
    -- The other character carries a bank proof too: the all filter now
    -- engages only when every character's bags and bank were scanned,
    -- so a blind bank anywhere would hold it back.
    local other = {
        lastSeen = 1000,
        bagItems = { { itemID = 2843, count = 5 } },
        bankItems = {},
        bankSeen = true,
    }
    local db = { characters = { viewer = viewer, other = other } }
    local index = ns2.Stock.Build(db)
    local function summary(using)
        local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", index, using))
        return knownNames(out) .. "|" .. tostring(out.active) .. "|" .. #out.unlearned
    end
    assert_eq(summary("bags"), "bag craft|true|0",
        "using bags keeps only the bag covered recipe")
    assert_eq(summary("bankmail"), "bag craft,bank craft|true|0",
        "using bankmail adds the bank covered recipe")
    assert_eq(summary("all"), "alt craft,bag craft,bank craft|true|0",
        "using all adds the alt covered recipe")
end

function tests.filter_inactive_cases(_, assert_eq)
    local ns2 = loadAll()
    local recipes = {
        learned("bag craft", 0, { { id = 2841, qty = 5 } }),
        { name = "not learned yet" },
    }
    local prof = profession(recipes, 100)
    local function shape(professionArg, index, using)
        local out = ns2.ProfList.Rows(ctxFor(professionArg, "viewer", index, using))
        return tostring(out.active) .. "|" .. #out.known .. "|" .. #out.unlearned
    end
    -- A viewer with no bag list: bags are unrecorded, so the bags
    -- filter never engages and nothing is removed.
    local blindIndex = ns2.Stock.Build({ characters = { viewer = { lastSeen = 1000 } } })
    assert_eq(shape(prof, blindIndex, "bags"), "false|1|1",
        "an unrecorded bag list leaves the filter inactive")
    local index = ns2.Stock.Build({
        characters = { viewer = { lastSeen = 1000, bagItems = {} } },
    })
    assert_eq(shape(prof, index, nil), "false|1|1",
        "a nil using leaves the filter inactive")
    assert_eq(shape(prof, index, "x"), "false|1|1",
        "an unknown using word leaves the filter inactive")
    -- A nil index can never count anything, so it stays inactive too.
    assert_eq(shape(prof, nil, "bags"), "false|1|1",
        "a nil index leaves the filter inactive")
end

-- The bankmail filter reads the viewer's bags and bank, so a bank that
-- was never scanned must keep it inactive even when bags were scanned.
function tests.bankmail_filter_waits_for_bank_record(_, assert_eq)
    local ns2 = loadAll()
    -- The bag list holds enough for the craft, but the record has no
    -- bank proof, so bankmail cannot prove the recipe unmakeable.
    local recipes = {
        learned("bag craft", 0, { { id = 2841, qty = 5 } }),
        learned("grey craft", 3),
        { name = "not learned yet" },
    }
    local viewer = { lastSeen = 1000, bagItems = { { itemID = 2841, count = 5 } } }
    local index = ns2.Stock.Build({ characters = { viewer = viewer } })
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", index, "bankmail"))
    assert_eq(out.active, false,
        "bankmail stays inactive while the own bank was never scanned")
    assert_eq(knownNames(out), "bag craft,grey craft",
        "an inactive filter keeps every known row")
    assert_eq(#out.unlearned, 1,
        "an inactive filter keeps the unlearned rows too")
    -- Scanning the bank, even empty, lets the filter engage and keep
    -- only the recipe the bags and bank can cover.
    local scanned = {
        lastSeen = 1000,
        bagItems = { { itemID = 2841, count = 5 } },
        bankItems = {},
        bankSeen = true,
    }
    local bankIndex = ns2.Stock.Build({ characters = { viewer = scanned } })
    local bankOut = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", bankIndex, "bankmail"))
    assert_eq(bankOut.active, true,
        "a recorded own bank lets bankmail engage")
    assert_eq(knownNames(bankOut), "bag craft",
        "an engaged bankmail filter keeps only the covered recipe")
end

-- The all filter reads every character's bags and bank, so one blind
-- bank anywhere keeps it inactive and the list unfiltered.
function tests.all_filter_waits_for_every_bank(_, assert_eq)
    local recipes = {
        learned("alt craft", 0, { { id = 2843, qty = 5 } }),
        learned("grey craft", 3),
        { name = "not learned yet" },
    }
    -- The viewer scanned bags and bank; the other character scanned
    -- bags but never opened the bank.
    local viewer = {
        lastSeen = 1000,
        bagItems = {},
        bankItems = {},
        bankSeen = true,
    }
    local other = { lastSeen = 1000, bagItems = { { itemID = 2843, count = 5 } } }
    local ns3, index = stockWith(viewer, other)
    local out = ns3.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", index, "all"))
    assert_eq(out.active, false,
        "all stays inactive while another character's bank is unrecorded")
    assert_eq(knownNames(out), "alt craft,grey craft",
        "an inactive all filter keeps every known row")
    assert_eq(#out.unlearned, 1,
        "an inactive all filter keeps the unlearned rows too")
    -- Once that bank is scanned too, the filter engages and trims.
    other.bankItems = {}
    other.bankSeen = true
    local fullIndex = ns3.Stock.Build({ characters = { viewer = viewer, other = other } })
    local fullOut = ns3.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", fullIndex, "all"))
    assert_eq(fullOut.active, true,
        "all engages when every character's bags and bank are recorded")
    assert_eq(knownNames(fullOut), "alt craft",
        "an engaged all filter keeps only the covered recipe")
end

-- The positive side of the two rules above: with bags and bank recorded
-- everywhere each filter needs, it engages exactly as before.
function tests.filters_engage_when_recorded(_, assert_eq)
    local recipes = {
        learned("bag craft", 0, { { id = 2841, qty = 5 } }),
        learned("bank craft", 0, { { id = 2842, qty = 5 } }),
        learned("alt craft", 0, { { id = 2843, qty = 5 } }),
        { name = "not learned yet" },
    }
    local viewer = {
        lastSeen = 1000,
        bagItems = { { itemID = 2841, count = 5 } },
        bankItems = { { itemID = 2842, count = 5 } },
        bankSeen = true,
    }
    local other = {
        lastSeen = 1000,
        bagItems = { { itemID = 2843, count = 5 } },
        bankItems = {},
        bankSeen = true,
    }
    local ns3, index = stockWith(viewer, other)
    local prof = profession(recipes, 100)
    local function summary(using)
        local out = ns3.ProfList.Rows(ctxFor(prof, "viewer", index, using))
        return knownNames(out) .. "|" .. tostring(out.active) .. "|" .. #out.unlearned
    end
    assert_eq(summary("bags"), "bag craft|true|0",
        "a recorded bag list lets the bags filter engage")
    assert_eq(summary("bankmail"), "bag craft,bank craft|true|0",
        "recorded bags and bank let the bankmail filter engage")
    assert_eq(summary("all"), "alt craft,bag craft,bank craft|true|0",
        "every character recorded lets the all filter engage")
end

function tests.damaged_entries(_, assert_eq)
    local ns2 = loadAll()
    -- Junk of every shape sits next to one valid recipe and one valid
    -- recipe whose reagent list is damaged; nothing may throw.
    local recipes = {
        42,
        "not a recipe",
        { learned = true, diff = 0 },
        { name = "bad reagents", learned = true, diff = 0, r = { { id = "x" } } },
        learned("good", 3),
    }
    local out = ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "v", nil, nil))
    assert_eq(knownNames(out), "bad reagents,good",
        "only recipes with a string name are returned")
    assert_eq(out.known[1].crafts == nil, true,
        "a reagent list with a bad id gives no crafts")
    -- A nil profession and a nil recipe list both answer empty lists
    -- instead of throwing.
    local noProf = ns2.ProfList.Rows(ctxFor(nil, "v", nil, nil))
    assert_eq(#noProf.known, 0, "a nil profession gives an empty known list")
    assert_eq(#noProf.unlearned, 0, "a nil profession gives an empty unlearned list")
    local noRecipes = ns2.ProfList.Rows(ctxFor(profession(nil, 100), "v", nil, nil))
    assert_eq(#noRecipes.known, 0, "a nil recipe list gives an empty known list")
    assert_eq(#noRecipes.unlearned, 0,
        "a nil recipe list gives an empty unlearned list")
end

function tests.one_memo_per_call(_, assert_eq)
    local ns2 = loadAll()
    local recipes = {}
    for i = 1, 50 do
        -- A distinct reagent per recipe so every row asks the memo for
        -- its own item, and one shared memo can serve them all.
        recipes[i] = learned("recipe " .. i, 0, { { id = 5000 + i, qty = 1 } })
    end
    local viewer = { lastSeen = 1000, bagItems = {} }
    local index = ns2.Stock.Build({ characters = { viewer = viewer } })
    -- Wrap Memo before Rows runs and count how often ProfList asks.
    local memoCalls = 0
    local original = ns2.Stock.Memo
    ns2.Stock.Memo = function(...)
        memoCalls = memoCalls + 1
        return original(...)
    end
    ns2.ProfList.Rows(ctxFor(profession(recipes, 100), "viewer", index, nil))
    assert_eq(memoCalls, 1, "one Rows call asks Stock.Memo exactly once")
end

return tests
