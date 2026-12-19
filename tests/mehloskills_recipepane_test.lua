local ns = ...

-- The recipe pane's pure helpers: the difficulty word for a learned
-- recipe, the row color and craft count, and the detail table the pane
-- shows. Knowers.lua and RecipePane.lua do not exist yet, so every test
-- fails until they land.

-- All three modules load into one shared namespace per test, because
-- RecipePane reads Stock and Knowers through it. None of them touch
-- frame API, so no UI stubs are needed.
local function loadModules()
    local ns2 = {}
    local names = { "Stock", "Knowers", "RecipeMaterials", "RecipePane" }
    for _, name in ipairs(names) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.RecipePane) == "table", "RecipePane.lua did not define ns.RecipePane")
    return ns2, ns2.RecipePane
end

-- The difficulty stub the spec fixes: diff 0 to 3 map to the four words
-- and hex colors, anything else gives nothing.
local function difficulty(diff)
    local words = {
        { "Orange", "ff8040" },
        { "Yellow", "ffff00" },
        { "Green", "40c040" },
        { "Grey", "808080" },
    }
    local word = words[diff + 1]
    if word then
        return word[1], word[2]
    end
    return nil
end

-- A minimal skillsDB: one named character with one profession holding
-- the recipe records given. Knowers.Get runs on this in every Detail.
local function skillsDB(guid, charName, profName, recipes)
    return {
        characters = {
            [guid] = {
                name = charName,
                professions = {
                    [profName] = { recipes = recipes },
                },
            },
        },
    }
end

-- A learned recipe shaped the way the pane saves it.
local function learnedRecipe()
    return {
        recipeID = 7,
        name = "Copper Bar",
        out = 2840,
        learned = true,
        diff = 2,
        trivial = 115,
        makes = 1,
    }
end

-- A learned profession whose scan is current, so saved diffs are fresh.
local function profession(skill, skillAtScan)
    return { skill = skill, max = 300, skillAtScan = skillAtScan or skill }
end

local tests = {}

function tests.PaneEffectiveDifficulty(_, assert_eq)
    local _, Pane = loadModules()
    -- Skill at or above trivial wins over any saved diff: the recipe is
    -- grey no matter what diff was recorded when it was learned.
    local recipe = learnedRecipe()
    recipe.diff = 2
    recipe.trivial = 115
    local word, hex, stale = Pane.Effective(recipe, profession(120), difficulty)
    assert_eq(word, "Grey", "skill at trivial gives the grey word")
    assert_eq(hex, "808080", "grey comes with the grey hex")
    assert_eq(stale, false, "the trivial rule is never stale")
    -- Below trivial the saved diff decides, and a current scan makes it
    -- fresh.
    local fresh = learnedRecipe()
    fresh.trivial = 300
    word, hex, stale = Pane.Effective(fresh, profession(93), difficulty)
    assert_eq(word, "Green", "a saved diff of 2 gives Green")
    assert_eq(hex, "40c040", "Green comes with the green hex")
    assert_eq(stale, false, "a current scan is not stale")
    -- A scan from before the skill grew makes the saved diff stale, and
    -- a missing skillAtScan counts as different too.
    word, _, stale = Pane.Effective(fresh, profession(93, 90), difficulty)
    assert_eq(stale, true, "an older scan makes the saved diff stale")
    word, _, stale = Pane.Effective(fresh, { skill = 93, max = 300 }, difficulty)
    assert_eq(stale, true, "a missing skillAtScan counts as stale")
    -- An unlearned recipe never gets a word, even with a saved diff.
    local unlearned = learnedRecipe()
    unlearned.learned = false
    assert_eq(Pane.Effective(unlearned, profession(93), difficulty), nil,
        "an unlearned recipe gives no word")
    -- No trivial comparison possible and no saved diff: nothing to say.
    local bare = { recipeID = 7, name = "Copper Bar", learned = true }
    assert_eq(Pane.Effective(bare, profession(93), difficulty), nil,
        "no diff and no trivial gives nil")
end

function tests.PaneRowInfo(_, assert_eq)
    local ns2, Pane = loadModules()
    -- An unlearned row has neither a color nor a craft count.
    local unlearned = learnedRecipe()
    unlearned.learned = false
    local info = Pane.RowInfo(unlearned, profession(93), nil, "viewer", difficulty)
    assert_eq(info.color, nil, "an unlearned row has no color")
    assert_eq(info.crafts, nil, "an unlearned row has no crafts")
    -- A learned row colors from the effective hex and counts crafts from
    -- the viewed character's bags alone, bank copies do not count.
    local db = { characters = { viewer = { bagItems = { { itemID = 1, count = 4 } },
        bankItems = { { itemID = 1, count = 10 } } } } }
    local index = ns2.Stock.Build(db)
    local recipe = learnedRecipe()
    recipe.trivial = 300
    recipe.r = { { id = 1, qty = 2 } }
    info = Pane.RowInfo(recipe, profession(93), index, "viewer", difficulty)
    assert_eq(info.color.r, 64 / 255, "the green hex gives 64/255 red")
    assert_eq(info.color.g, 192 / 255, "the green hex gives 192/255 green")
    assert_eq(info.color.b, 64 / 255, "the green hex gives 64/255 blue")
    assert_eq(info.crafts, 2, "crafts come from the bags only")
    -- A nil index or a missing reagent list leaves crafts unknown, but
    -- the color still shows.
    info = Pane.RowInfo(recipe, profession(93), nil, "viewer", difficulty)
    assert_eq(info.crafts, nil, "a nil index gives no crafts")
    assert_eq(info.color ~= nil, true, "the color still shows without an index")
    info = Pane.RowInfo(learnedRecipe(), profession(93), index, "viewer", difficulty)
    assert_eq(info.crafts, nil, "a recipe without reagents gives no crafts")
end

function tests.PaneRowInfoStaleDifficulty(_, assert_eq)
    local ns2, Pane = loadModules()
    local recipe = learnedRecipe()
    recipe.trivial = 300
    recipe.r = { { id = 1, qty = 2 } }
    -- A stale saved diff must not color the row: the color would claim
    -- a difficulty the character may have outgrown.
    local info = Pane.RowInfo(recipe, profession(93, 90), nil, "viewer", difficulty)
    assert_eq(info.color, nil, "a stale diff gives no row color")
    -- A missing skillAtScan and a missing skill both count as stale.
    info = Pane.RowInfo(recipe, { skill = 93, max = 300 }, nil, "viewer", difficulty)
    assert_eq(info.color, nil, "a missing skillAtScan gives no row color")
    info = Pane.RowInfo(recipe, {}, nil, "viewer", difficulty)
    assert_eq(info.color, nil, "a missing skill gives no row color")
    -- A fresh diff still colors the row.
    info = Pane.RowInfo(recipe, profession(93), nil, "viewer", difficulty)
    assert_eq(info.color ~= nil, true, "a fresh diff still colors")
    -- The trivial grey rule is exact, so it colors even when the scan
    -- is from before the skill moved.
    local grey = learnedRecipe()
    grey.trivial = 115
    info = Pane.RowInfo(grey, profession(120, 90), nil, "viewer", difficulty)
    assert_eq(info.color ~= nil, true, "the trivial grey still colors")
    assert_eq(info.color.r, 128 / 255, "the grey color reaches the row")
end

function tests.PaneRowInfoUnknownCharacter(_, assert_eq)
    local ns2, Pane = loadModules()
    -- The bags save has a record for another guid only, so the viewed
    -- character's bags are unknown, not empty: no craft count.
    local db = { characters = { other = { bagItems = { { itemID = 1, count = 4 } } } } }
    local index = ns2.Stock.Build(db)
    local recipe = learnedRecipe()
    recipe.trivial = 300
    recipe.r = { { id = 1, qty = 2 } }
    local info = Pane.RowInfo(recipe, profession(93), index, "viewer", difficulty)
    assert_eq(info.crafts, nil, "an unknown character gets no craft count")
    -- A character with a real record still gets its count.
    local own = { characters = { viewer = { bagItems = { { itemID = 1, count = 4 } } } } }
    info = Pane.RowInfo(recipe, profession(93), ns2.Stock.Build(own), "viewer", difficulty)
    assert_eq(info.crafts, 2, "a saved character still gets its craft count")
end

function tests.PaneSkillLineLearned(_, assert_eq)
    local _, Pane = loadModules()
    local function statsFor(prof, recipe)
        local db = skillsDB("viewer", "Viewer", "Mining", { recipe })
        local detail = Pane.Detail({
            recipe = recipe, professionName = "Mining", profession = prof,
            guid = "viewer", skillsDB = db, bagsDB = nil, difficulty = difficulty,
            api = {},
        })
        return detail.stats
    end
    -- A fresh saved diff reads as a plain colored word, and a trivial
    -- above the skill appends the grey note.
    local recipe = learnedRecipe()
    recipe.diff = 2
    local stats = statsFor(profession(93), recipe)
    assert_eq(stats[1], "Mining 93 - |cff40c040Green|r, grey at 115",
        "a fresh diff gives the plain green line")
    -- A stale scan adds the when last opened note before the grey note.
    stats = statsFor(profession(93, 90), recipe)
    assert_eq(stats[1], "Mining 93 - |cff40c040Green|r when last opened, grey at 115",
        "a stale diff adds when last opened")
    -- Grey comes from the trivial rule and never claims a gain.
    stats = statsFor(profession(120), learnedRecipe())
    assert_eq(stats[1], "Mining 120 - |cff808080Grey|r, no skill gain",
        "a grey recipe says there is no skill gain")
    -- No trivial recorded: the line ends after the word.
    local noTrivial = learnedRecipe()
    noTrivial.trivial = nil
    stats = statsFor(profession(93), noTrivial)
    assert_eq(stats[1], "Mining 93 - |cff40c040Green|r",
        "a missing trivial ends the line at the word")
    -- No skill recorded: the profession name stands alone before the
    -- dash, and a missing skill counts as stale, so the note appears.
    stats = statsFor({}, noTrivial)
    assert_eq(stats[1], "Mining - |cff40c040Green|r when last opened",
        "a missing skill leaves just the profession name, stale")
end

function tests.PaneSkillLineUnlearned(_, assert_eq)
    local _, Pane = loadModules()
    local function statsFor(prof, recipe)
        local db = skillsDB("viewer", "Viewer", "Mining", { recipe })
        local detail = Pane.Detail({
            recipe = recipe, professionName = "Mining", profession = prof,
            guid = "viewer", skillsDB = db, bagsDB = nil, difficulty = difficulty,
            api = {},
        })
        return detail.stats
    end
    local unlearned = learnedRecipe()
    unlearned.learned = false
    -- The unlearned line reports the skill and never colors or words it.
    local stats = statsFor(profession(93), unlearned)
    assert_eq(stats[1], "Your Mining is 93 of 300",
        "the unlearned line states skill and max")
    assert_eq(stats[2], "grey at 115", "a trivial above zero gets its own line")
    for _, line in ipairs(stats) do
        assert_eq(string.find(line, "|cff", 1, true), nil,
            "no color escape appears in an unlearned line")
    end
    -- No max recorded: the line stops at the skill.
    local noMax = learnedRecipe()
    noMax.learned = false
    stats = statsFor({ skill = 93 }, noMax)
    assert_eq(stats[1], "Your Mining is 93", "a missing max shortens the line")
    -- No trivial recorded: only the skill line remains.
    noMax.trivial = nil
    stats = statsFor(profession(93), noMax)
    assert_eq(#stats, 1, "a missing trivial drops the grey note")
    -- No skill either: the unlearned recipe has no stats at all.
    stats = statsFor({}, noMax)
    assert_eq(stats, nil, "an unlearned recipe with no numbers has no stats")
end

function tests.PaneMetaAndIcon(_, assert_eq)
    local _, Pane = loadModules()
    local function detailFor(recipe, api)
        local db = skillsDB("viewer", "Viewer", "Mining", { recipe })
        return Pane.Detail({
            recipe = recipe, professionName = "Mining", profession = profession(93),
            guid = "viewer", skillsDB = db, bagsDB = nil, difficulty = difficulty,
            api = api or {},
        })
    end
    -- A known output name with makes above 1 keeps the multiplier.
    local recipe = learnedRecipe()
    recipe.makes = 2
    local api = { ItemName = function() return "Copper Bar" end,
        ItemIcon = function() return 1337 end }
    local detail = detailFor(recipe, api)
    assert_eq(detail.meta, "Makes: Copper Bar x2",
        "a makes above one adds the x2 note")
    assert_eq(detail.icon, 1337, "a numeric icon from the api wins")
    assert_eq(detail.pending, false, "a known name sets no pending")
    -- An uncached name falls back to the item id and marks it pending.
    detail = detailFor(recipe, { ItemName = function() return nil end })
    assert_eq(detail.meta, "Makes: Item 2840 x2", "an unknown name falls back to the id")
    assert_eq(detail.pending, true, "an unknown name marks the detail pending")
    -- The same name as the title says nothing new when makes is one.
    recipe.makes = 1
    detail = detailFor(recipe, { ItemName = function() return "Copper Bar" end })
    assert_eq(detail.meta, nil, "the title already says the output name")
    -- Icon fallbacks: no api icon uses the saved icon, and neither gives
    -- a nil icon.
    detail = detailFor(learnedRecipe(), {})
    assert_eq(detail.icon, nil, "no icons anywhere gives a nil icon")
    local saved = learnedRecipe()
    saved.icon = 42
    detail = detailFor(saved, { ItemName = function() return "Copper Bar" end })
    assert_eq(detail.icon, 42, "the saved icon is the fallback")
end

function tests.PaneNearbyAndTool(_, assert_eq)
    local _, Pane = loadModules()
    -- Type 0 is a nearby object, type 1 a tool, type 5 is unknown and is
    -- skipped entirely so the pane never claims whether it is met.
    local recipe = learnedRecipe()
    recipe.learned = false
    recipe.needs = {
        { type = 0, name = "Forge" },
        { type = 1, name = "Blacksmith Hammer" },
        { type = 5, name = "Mystery" },
    }
    local db = skillsDB("viewer", "Viewer", "Mining", { recipe })
    local detail = Pane.Detail({
        recipe = recipe, professionName = "Mining", profession = profession(93),
        guid = "viewer", skillsDB = db, bagsDB = nil, difficulty = difficulty,
        api = {},
    })
    local lines = {}
    for line in (detail.description .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end
    assert_eq(lines[1], "Nearby: Forge", "a type 0 need is a nearby line")
    assert_eq(lines[2], "Tool: Blacksmith Hammer", "a type 1 need is a tool line")
    assert_eq(lines[3], "", "a blank line follows the needs")
    assert_eq(lines[4], "Materials are not recorded yet. "
        .. "Open this profession once on this character to record them.",
        "the no reagents note comes last")
    assert_eq(#lines, 4, "the unknown need type is skipped")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line, "met", 1, true), nil,
            "no line claims whether a need is met")
    end
end

function tests.PaneOldSavedRecord(_, assert_eq)
    local _, Pane = loadModules()
    -- An old record keeps only the recipe fields and carries no
    -- profession table at all: the pane must cope without error.
    local recipe = { recipeID = 9, name = "Rough Stone", learned = true, diff = 2 }
    local db = { characters = {} }
    local detail = Pane.Detail({
        recipe = recipe, professionName = "Mining", profession = nil,
        guid = "viewer", skillsDB = db, bagsDB = nil, difficulty = difficulty,
        api = {},
    })
    assert_eq(detail.status, "Learned", "the old record still counts as learned")
    assert_eq(detail.learned, true, "the learned flag is passed through")
    assert_eq(detail.description, "Reagents not recorded yet.",
        "a record without reagents says so in one line")
    assert_eq(detail.kind, "recipe", "the detail keeps its recipe kind")
end

return tests
