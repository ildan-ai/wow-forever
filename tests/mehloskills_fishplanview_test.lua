local ns = ...

-- FishPlanView.Blocks renders a FishPlan model into an array of blocks and
-- FishPlan carries the display fields (joined name, class) the blocks use.
-- The block API does not exist yet, so every test here fails until the
-- source lands.

-- A fresh module and namespace per test so module state stays clean.
-- The loader loads FishPlanData, then FishPlanPrep, then FishPlanView,
-- then FishPlan so FishPlan can call into Prep and View can render.
local function loadView()
    local ns2 = {}
    for _, file in ipairs({
        "MehloSkills/FishPlanData.lua",
        "MehloSkills/FishPlanPrep.lua",
        "MehloSkills/FishPlanView.lua",
        "MehloSkills/FishPlan.lua",
    }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.FishPlanView) == "table", "FishPlanView.lua did not define ns.FishPlanView")
    return ns2.FishPlan, ns2.FishPlanView
end

-- One saved character record for a Horde Orc in Thunder Bluff at level
-- 20 with Fishing and Cooking set by the arguments. counts and price are
-- fixed stubs so any cost math has stable inputs. The extra table, when
-- given, copies its keys over the top level of the context so a test can
-- override record, live, catches and anything else it needs.
local function ctxFor(fishing, fishingMax, cooking, cookingMax, extra)
    local ctx = {
        guid = "Player-1",
        record = {
            name = "Mehl",
            surname = "Oc",
            class = "SHAMAN",
            level = 20,
            zone = "Thunder Bluff",
            faction = "Horde",
            professions = {
                Fishing = { skill = fishing, max = fishingMax },
                Cooking = {
                    skill = cooking,
                    max = cookingMax,
                    recipes = {
                        { name = "Longjaw", recipeID = 1, out = 4592, r = { { 6289, 1 } }, trivial = 130, learned = true },
                    },
                },
            },
        },
        counts = function(id) return ({ [6289] = 21, [6308] = 5, [6291] = 2 })[id] or 0 end,
        price = function(id) return ({ [6289] = 10 })[id] end,
    }
    if type(extra) == "table" then
        for k, v in pairs(extra) do
            ctx[k] = v
        end
    end
    return ctx
end

local tests = {}

-- Turn one para into its plain string: text runs give their text, tag runs
-- give "[<kind>:<tag>]", joined with " ". This is how the exact rendered
-- wording of a hero, step or note is asserted.
local function paraString(para)
    local parts = {}
    for _, run in ipairs(para) do
        if run.tag ~= nil then
            parts[#parts + 1] = "[" .. tostring(run.kind) .. ":" .. tostring(run.tag) .. "]"
        else
            parts[#parts + 1] = run.text
        end
    end
    return table.concat(parts, " ")
end

-- Flatten every para of one cell into a single string for substring checks.
local function cellString(cell)
    local parts = {}
    for _, para in ipairs(cell) do
        parts[#parts + 1] = paraString(para)
    end
    return table.concat(parts, " ")
end

-- Find the single table block among the expanded blocks.
local function findTableBlock(blocks)
    for _, b in ipairs(blocks) do
        if b.type == "table" then
            return b
        end
    end
    return nil
end

-- The stonetalon needs string recorded by the data module.
local STONETALON_NEEDS =
    "7 Nightcrawlers from Kulwia: use 2 up to Fishing 150, keep the other 5 for later"

-- Model: the display name joins surname onto name and carries the class.
function tests.ModelName(_, assert_eq)
    local FishPlan, _ = loadView()
    local model = FishPlan.Build(ctxFor(139, 225, 124, 150))
    assert_eq(model.name, "Mehl Oc", "the name joins the surname with one space")
    assert_eq(model.class, "SHAMAN", "the class token rides on the model")
end

-- Model: no surname gives the bare name; an empty one adds nothing.
function tests.ModelNameNoSurname(_, assert_eq)
    local FishPlan, _ = loadView()
    local ctx = ctxFor(139, 225, 124, 150)
    ctx.record.surname = nil
    local a = FishPlan.Build(ctx)
    assert_eq(a.name, "Mehl", "no surname keeps the bare name")
    assert_eq(a.class, "SHAMAN", "the class still rides along")
    local ctx2 = ctxFor(139, 225, 124, 150)
    ctx2.record.surname = ""
    local b = FishPlan.Build(ctx2)
    assert_eq(b.name, "Mehl", "an empty surname adds nothing")
    assert_eq(b.class, "SHAMAN", "the class still rides along")
end

-- Model: class and the joined name also land on blocked models.
function tests.ModelClassOnStatuses(_, assert_eq)
    local FishPlan, _ = loadView()
    local ctx = ctxFor(139, 225, 124, 150)
    ctx.record.faction = "Alliance"
    local notHorde = FishPlan.Build(ctx)
    assert_eq(notHorde.status, "not-horde", "an Alliance record is not-horde")
    assert_eq(notHorde.name, "Mehl Oc", "not-horde still joins the surname")
    assert_eq(notHorde.class, "SHAMAN", "not-horde still carries the class")

    local ctx2 = ctxFor(139, 225, 124, 150)
    ctx2.record.professions.Fishing = nil
    local noFish = FishPlan.Build(ctx2)
    assert_eq(noFish.status, "no-fishing", "a record with no Fishing is no-fishing")
    assert_eq(noFish.name, "Mehl Oc", "no-fishing still joins the surname")
    assert_eq(noFish.class, "SHAMAN", "no-fishing still carries the class")
end

-- Model: prep.rich mirrors prep.steps and tags each fragment.
function tests.PrepRichMatchesSteps(_, assert_eq)
    local FishPlan, _ = loadView()
    local model = FishPlan.Build(ctxFor(139, 225, 53, 150))
    local prep = model.prep
    assert(type(prep) == "table", "prep exists with cooking data")
    assert_eq(#prep.rich, #prep.steps, "rich matches steps one for one")
    for i, rich in ipairs(prep.rich) do
        assert_eq(rich.text:sub(1, 5), prep.steps[i]:sub(1, 5), "rich text belongs to the same step")
    end
    -- The learn-rank step of this fixture.
    assert_eq(prep.rich[2].text, "Learn Expert Cooking before Cooking reaches 150.",
        "the rank step carries its own text")
    assert_eq(#prep.rich[2].tags, 2, "the rank step has two tags")
    assert_eq(prep.rich[2].tags[1].text, "cap 150", "first tag names the cap")
    assert_eq(prep.rich[2].tags[1].kind, "yours", "the cap tag is the yours kind")
    assert_eq(prep.rich[2].tags[2].text, "needs Cooking 125 and the Expert Cookbook", "second tag names the need")
    assert_eq(prep.rich[2].tags[2].kind, "guide", "the need tag is the guide kind")
end

-- Model: more.afterRich mirrors more.after.
function tests.MoreAfterRich(_, assert_eq)
    local FishPlan, _ = loadView()
    local model = FishPlan.Build(ctxFor(139, 225, 53, 150))
    local after = model.more.after
    assert_eq(#after, 1, "one after rank at fishing 139 cap 225")
    assert_eq(after[1], "After Fishing 225: learn Artisan Fishing (needs Fishing 225, character level 35 and the quest Nat Pagle, Angler Extreme).",
        "the after entry keeps its string")
    local rich = model.more.afterRich[1]
    assert_eq(rich.text, "After Fishing 225: learn Artisan Fishing.", "afterRich text matches the after entry")
    assert_eq(#rich.tags, 1, "afterRich has one tag")
    assert_eq(rich.tags[1].text, "needs Fishing 225, character level 35 and the quest Nat Pagle, Angler Extreme",
        "the tag carries the needs string")
    assert_eq(rich.tags[1].kind, "guide", "the tag is the guide kind")
end

-- View: collapsed blocks and the hero paras of the Sun Rock stop.
function tests.CollapsedBlocks(_, assert_eq)
    local FishPlan, View = loadView()
    local blocks = View.Blocks(FishPlan.Build(ctxFor(139, 225, 134, 150)), false)

    -- Block types in order: header, hero, heading, each step, note, divider, footer.
    local expected = { "header", "hero", "heading", "step", "step", "step", "note", "divider", "footer" }
    assert_eq(#blocks, #expected, "collapsed view has header, hero, heading, steps, note, divider, footer")
    for i, want in ipairs(expected) do
        assert_eq(blocks[i].type, want, "block " .. i .. " type")
    end

    -- Header block.
    local header = blocks[1]
    assert_eq(header.name, "Mehl Oc", "header name joins the surname")
    assert_eq(header.class, "SHAMAN", "header carries the class")
    assert_eq(header.level, 20, "header level")
    assert_eq(header.zone, "Thunder Bluff", "header zone")
    assert_eq(header.fishing.skill, 139, "header fishing skill")
    assert_eq(header.fishing.max, 225, "header fishing max")
    assert(header.cooking ~= nil, "header cooking is present")
    assert_eq(header.cooking.skill, 134, "header cooking skill")
    assert_eq(header.cooking.max, 150, "header cooking max")

    -- Hero block, gold because the Sun Rock stop covers 139.
    local hero = blocks[2]
    assert_eq(hero.gold, true, "a covered stop makes the hero gold")
    assert_eq(hero.icon, "Interface\\Icons\\Trade_Fishing", "hero icon")
    local paras = hero.paras
    assert_eq(#paras, 8, "the stop hero has eight paras")
    assert(paras[1][1].color == "gold", "the hero title run is gold")
    assert_eq(paraString(paras[1]), "Fishing stop for Fishing 139: Sun Rock Retreat pond", "hero title")
    assert_eq(paraString(paras[2]), "Stand at: the small pond in Sun Rock Retreat [unknown:spot unknown] [guide:guide: Stonetalon Mountains 130-205]", "stand at para")
    assert_eq(paraString(paras[3]), "Done when: Fishing 205 (66 more points, about 212 catches) [guide:estimate from guide counts]", "done when para")
    assert_eq(paraString(paras[4]), "If a cast is refused (skill too low or no fish): the stop is wrong. Try the next row in More and the catch log will note it.", "refusal para")
    assert_eq(paraString(paras[5]), "Stonetalon Mountains is level 15-25; Mehl Oc is level 20, inside that range. [ref:Classic ref]", "level fit para")
    assert_eq(paraString(paras[6]), "Bring: " .. STONETALON_NEEDS .. ". [guide:Forever guide]", "bring para")
    assert_eq(paraString(paras[7]), "Cooking points here: [unknown:unknown]", "cook fish para")
    assert_eq(paraString(paras[8]), "Not verified by a catch here yet.", "unverified para")

    -- Steps follow the prep.rich strings.
    assert_eq(paraString(blocks[4].runs), "Buy the Bristle Whisker Catfish recipe from Naal Mistrunner in Thunder Bluff. [yours:recipe not learned] [guide:seller]", "buy recipe step para")
    assert_eq(paraString(blocks[5].runs), "Cook 5 Raw Bristle Whisker Catfish from the bags: about 4 points, Cooking about 138 (estimate, not promised). [guide:55 crafts for 50 points]", "cook step para")
    assert_eq(paraString(blocks[6].runs), "Learn Expert Cooking before Cooking reaches 150. [yours:cap 150] [guide:needs Cooking 125 and the Expert Cookbook]", "learn step para")

    -- Note follows whereCooks with the trailing unknown moved into a chip.
    assert_eq(paraString(blocks[7].runs), "Where Mehl Oc cooks (a fire or an inn) is not stated by any source here: [unknown:unknown]", "whereCooks note")

    -- Footer link counts the after entries.
    assert_eq(blocks[9].link, "More: Barrens candidate, other stops, after 225 (1)", "collapsed footer link")
end

-- View: expanded adds the table block and swaps the footer link.
function tests.ExpandedBlocks(_, assert_eq)
    local FishPlan, View = loadView()
    local blocks = View.Blocks(FishPlan.Build(ctxFor(139, 225, 134, 150)), true)
    local table1 = findTableBlock(blocks)
    assert(table1 ~= nil, "expanded view has a table block")

    assert_eq(#table1.columns, 4, "the table has four columns")
    assert_eq(table1.columns[4], "Status for Mehl Oc (Fishing 139)", "column 4 names the character and skill")

    local rows = table1.rows
    assert_eq(#rows, 6, "the table has six rows, one per guide stop")

    -- Durotar row, cell 3: the share list tagged Classic ref.
    local durotarCell3 = rows[1].cells[3]
    assert_eq(paraString(durotarCell3[1]),
        "Slitherskin Mackerel 59.7%, Brilliant Smallfish 22.2%, Longjaw Mud Snapper 15.5% [ref:Classic ref]",
        "durotar drops para")
    local durotarTagRun = durotarCell3[1][#durotarCell3[1]]
    assert_eq(durotarTagRun.tag, "Classic ref", "durotar drops carry the share tag")
    assert_eq(durotarTagRun.kind, "ref", "the durotar share tag is the ref kind")

    -- Sun Rock row, cell 3: exactly one unknown chip.
    local sunRockCell3 = rows[3].cells[3]
    assert_eq(#sunRockCell3, 1, "the Sun Rock drops cell holds one para")
    assert_eq(#sunRockCell3[1], 1, "the Sun Rock drops cell holds one run")
    assert_eq(sunRockCell3[1][1].tag, "unknown", "the Sun Rock drops are unknown")
    assert_eq(sunRockCell3[1][1].kind, "unknown", "the Sun Rock chip is the unknown kind")
    assert_eq(paraString(sunRockCell3[1]), "[unknown:unknown]", "Sun Rock cell 3 is just the unknown chip")

    -- Barrens row, cells 1 and 3 carry the candidate caveats.
    assert(cellString(rows[6].cells[1]):match("skill to fish unknown") ~= nil,
        "the Barrens row names the unknown minimum skill")
    assert(cellString(rows[6].cells[3]):match("Albacore drop in Forever unknown") ~= nil,
        "the Barrens row names the unknown Forever albacore drop")

    -- Footer link flips to Hide more.
    local footer = nil
    for _, b in ipairs(blocks) do
        if b.type == "footer" then
            footer = b
        end
    end
    assert(footer ~= nil, "expanded view keeps a footer block")
    assert_eq(footer.link, "Hide more", "expanded footer link is Hide more")
end

-- View: learn mode clears the gold frame even though the hero stands.
function tests.LearnModeGoldFalse(_, assert_eq)
    local FishPlan, View = loadView()
    local blocks = View.Blocks(FishPlan.Build(ctxFor(75, 75, 53, 150)), false)
    local hero = nil
    for _, b in ipairs(blocks) do
        if b.type == "hero" then
            hero = b
        end
    end
    assert(hero ~= nil, "learn mode still renders a hero block")
    assert_eq(hero.gold, false, "learn mode hero is not gold")
end

-- View: no eligible stop clears the gold frame too.
function tests.NoStopGoldFalse(_, assert_eq)
    local FishPlan, View = loadView()
    -- No stop covers Fishing 0, so the hero is the no-stop shape.
    local blocks = View.Blocks(FishPlan.Build(ctxFor(0, 75, 124, 150)), false)
    local hero = nil
    for _, b in ipairs(blocks) do
        if b.type == "hero" then
            hero = b
        end
    end
    assert(hero ~= nil, "the no-stop case still renders a hero block")
    assert_eq(hero.gold, false, "a hero without a stop is not gold")
    assert_eq(paraString(hero.paras[1]), "No guide stop covers Fishing 0: [unknown:unknown]", "no-stop hero title")
end

-- Helper: find the hero block.
local function findHeroBlock(blocks)
    for _, b in ipairs(blocks) do
        if b.type == "hero" then
            return b
        end
    end
    return nil
end

-- View: a covered stop with a strong catch log turns the hero gold.
function tests.OwnShare(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150, {
        catches = {
            Durotar = { [6303] = { count = 45 }, [6289] = { count = 15 } },
        },
    })
    local blocks = View.Blocks(FishPlan.Build(ctx), true)
    local table1 = findTableBlock(blocks)
    assert(table1 ~= nil, "expanded view has a table block")
    
    local rows = table1.rows
    local durotarRow = rows[1]
    
    -- Row 1, cell 3 para 1 shows the share percentages tagged as yours.
    local cell3Para1 = durotarRow.cells[3][1]
    assert_eq(paraString(cell3Para1), "Slitherskin Mackerel 75.0%, Longjaw Mud Snapper 25.0% [yours:your data]",
        "Durotar drops para shows your shares")
    
    -- Row 1, cell 4 para 1 is verified by your catches.
    local cell4Para1 = durotarRow.cells[4][1]
    assert_eq(paraString(cell4Para1), "Verified by your catches. [yours:your data]",
        "Durotar status para is verified")
    
    -- The hero's last para is verified by your catch log.
    local hero = findHeroBlock(blocks)
    assert(hero ~= nil, "expanded view has a hero block")
    local heroParas = hero.paras
    local lastPara = heroParas[#heroParas]
    assert_eq(paraString(lastPara), "Verified by your catch log. [yours:your data]",
        "hero last para is verified by your log")
end

-- View: no price data means the step says no price known.
function tests.NoPrice(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.price = function() return nil end
    local blocks = View.Blocks(FishPlan.Build(ctx), true)
    
    -- The LAST block is a note about no price known.
    local lastBlock = blocks[#blocks]
    assert_eq(lastBlock.type, "note", "last block is a note")
    assert_eq(paraString(lastBlock.runs),
        "Cooking 53 to 100 is about 52 Raw Longjaw Mud Snapper, no price known (estimate at 1.1 crafts per point). Fishing is for Fishing skill; Cooking rides along. Other cooks are not planned in this version.",
        "no price note explains the estimate")
end

-- View: a sub-copper unit price still renders: the unit reads as "under
-- 1c" and the fractional total rounds into the shown copper.
function tests.UnderOneCopperPrice(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.price = function(id) return ({ [6289] = 0.4 })[id] end
    local blocks = View.Blocks(FishPlan.Build(ctx), true)

    local lastBlock = blocks[#blocks]
    assert_eq(lastBlock.type, "note", "last block is a note")
    local text = paraString(lastBlock.runs)
    assert_eq(string.find(text, "at under 1c = ", 1, true) ~= nil, true,
        "a sub-copper unit reads as under 1c")
    assert_eq(string.find(text, "20c", 1, true) ~= nil, true,
        "52 crafts at 0.4 is 20.8 copper, shown as 20c")
end

-- View: a stop with unknown catches per point shows it in the done when para.
function tests.UnknownStop(_, assert_eq)
    local FishPlan, View = loadView()
    local blocks = View.Blocks(FishPlan.Build(ctxFor(210, 225, 124, 150)), false)
    local hero = findHeroBlock(blocks)
    assert(hero ~= nil, "collapsed view has a hero block")
    
    local paras = hero.paras
    assert_eq(paraString(paras[2]), "Stand at: no source names the spot [unknown:unknown] [guide:guide: Dustwallow Marsh 205-225]",
        "unknown stop stand at para")
    assert_eq(paraString(paras[3]), "Done when: Fishing 225 (15 more points) [unknown:catches per point unknown]",
        "unknown stop done when para")
    assert_eq(paraString(paras[5]), "Dustwallow Marsh level: [unknown:unknown]",
        "unknown stop level fit para")
end

-- View: no Cooking profession means no prep heading or step blocks.
function tests.NoPrep(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.record.professions.Cooking = nil
    local blocks = View.Blocks(FishPlan.Build(ctx), false)
    
    -- No block of type "heading" or "step" should exist.
    for _, b in ipairs(blocks) do
        assert(b.type ~= "heading", "no heading block when Cooking is missing")
        assert(b.type ~= "step", "no step block when Cooking is missing")
    end
end

-- View: statuses other than ok render one message block each.
function tests.MessageBlocks(_, assert_eq)
    local _, View = loadView()

    local blocks1 = View.Blocks({ status = "no-character" }, false)
    assert_eq(#blocks1, 1, "no-character is one message block")
    assert_eq(blocks1[1].type, "message", "no-character block type")
    assert_eq(#blocks1[1].runs, 1, "the message has one white run")
    assert_eq(paraString(blocks1[1].runs), "Pick a character at the left to see a fish plan.", "no-character text")
    assert_eq(blocks1[1].runs[1].color, "white", "the message run is white")

    local blocks2 = View.Blocks({ status = "not-horde", name = "Oa" }, false)
    assert_eq(#blocks2, 1, "not-horde is one message block")
    assert_eq(paraString(blocks2[1].runs), "The fish plan covers Horde characters only. Oa is not Horde.", "not-horde text")

    local blocks3 = View.Blocks({ status = "no-fishing", name = "Oa" }, false)
    assert_eq(#blocks3, 1, "no-fishing is one message block")
    assert_eq(paraString(blocks3[1].runs), "Oa has no Fishing recorded. Learn Fishing, log in once, and the plan appears.", "no-fishing text")

    local blocks4 = View.Blocks({}, false)
    assert_eq(#blocks4, 1, "an empty model is one message block")
    assert_eq(paraString(blocks4[1].runs), "Pick a character at the left to see a fish plan.", "empty model text")
end

-- MoneyText is unchanged by the block rewrite.
function tests.MoneyText(_, assert_eq)
    local _, View = loadView()
    assert_eq(View.MoneyText(10), "10c", "MoneyText(10)")
    assert_eq(View.MoneyText(520), "5s 20c", "MoneyText(520)")
    assert_eq(View.MoneyText(12345), "1g 23s 45c", "MoneyText(12345)")
    assert_eq(View.MoneyText(10000), "1g", "MoneyText(10000)")
    assert_eq(View.MoneyText(nil), nil, "MoneyText(nil)")
end

return tests