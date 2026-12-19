local ns = ...

-- Other addons must keep reading only LEARNED recipes now that
-- unlearned recipes also carry out and r. MehloGear/StashData.Recipes
-- and MehloMarket/Keep.Snapshot both filter on learned == true, and
-- MehloSkills' new canMakeOnly setting defaults to false.

-- A skillsDB with one character holding one profession: an unlearned
-- recipe and a learned one, both with out and r filled in.
local function makeSkillsDB()
    return {
        version = 1,
        characters = {
            ["Player-6925-0123ABCD"] = {
                name = "Tailor",
                surname = "One",
                faction = "Alliance",
                level = 80,
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 40,
                        recipes = {
                            { recipeID = 1, name = "A", learned = false,
                                out = 2841, r = { { id = 2840, qty = 1 } } },
                            { recipeID = 2, name = "B", learned = true,
                                out = 2842, r = { { id = 2840, qty = 1 } } },
                        },
                    },
                },
            },
        },
    }
end

local tests = {}

function tests.RecipesReaderSkipsUnlearnedRecipes(_, assert_eq)
    local ns3 = {}
    local chunk = loadfile("MehloGear/StashData.lua")
    assert(chunk, "cannot load MehloGear/StashData.lua")
    chunk("MehloGear", ns3)
    local StashData = ns3.StashData
    assert(type(StashData) == "table", "StashData.lua did not define ns.StashData")

    local listed = StashData.Recipes(makeSkillsDB())
    local list = listed["Player-6925-0123ABCD"]
    assert(type(list) == "table", "the guid has a recipe list")
    assert_eq(#list, 1, "only one recipe is listed")
    assert_eq(list[1].out, 2842, "only the learned out survives")
end

function tests.KeepSnapshotSkipsUnlearnedRecipes(_, assert_eq)
    -- Keep.Snapshot(skillsDB, bagsDB, wanted); bagsDB and wanted are
    -- optional (counts are only copied when wanted is a table), so the
    -- skillsDB alone is enough to check the recipe copy.
    local keepNs = {}
    for _, file in ipairs({
        "MehloMarket/Data.lua",
        "MehloMarket/Keep.lua",
    }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloMarket", keepNs)
    end
    local Keep = keepNs.Keep
    assert(type(Keep) == "table", "Keep.lua did not define ns.Keep")

    local snapshot = Keep.Snapshot(makeSkillsDB())
    assert(type(snapshot) == "table", "snapshot exists")
    assert_eq(snapshot.known, 1, "one character known")
    local char = snapshot.characters["Player-6925-0123ABCD"]
    assert(type(char) == "table", "the guid is copied")
    local profs = char.professions
    local copied = {}
    for name, p in pairs(profs) do
        copied[#copied + 1] = { prof = name, recipes = p.recipes }
    end
    assert_eq(#copied, 1, "one profession copied")
    local recipes = copied[1].recipes
    assert(type(recipes) == "table", "recipes copied")
    assert_eq(#recipes, 1, "only one recipe copied")
    assert_eq(recipes[1].out, 2842, "only the learned recipe is copied")
    assert_eq(recipes[1].recipeID, 2, "it is recipe B")
end

function tests.SettingsDefaultsCanMakeOff(_, assert_eq)
    local ns2 = {}
    local chunk = loadfile("MehloSkills/Data.lua")
    assert(chunk, "cannot load MehloSkills/Data.lua")
    chunk("MehloSkills", ns2)
    local Skills = ns2.Skills
    assert(type(Skills) == "table", "Data.lua did not define ns.Skills")

    -- canMakeNow is gone, split into a canMakeOnly checkbox and a
    -- canMakeUsing dropdown; old saved values must carry over safely.

    local db = Skills.EnsureDB({})
    assert_eq(db.settings.canMakeOnly, false, "canMakeOnly defaults to false")
    assert_eq(db.settings.canMakeUsing, "bankmail", "canMakeUsing defaults to bags, bank and mail")
    assert_eq(db.settings.canMakeNow, nil, "canMakeNow is removed")

    -- A saved canMakeNow true carries over into canMakeOnly.
    local carried = Skills.EnsureDB({ settings = { canMakeNow = true } })
    assert_eq(carried.settings.canMakeOnly, true, "a saved canMakeNow true becomes canMakeOnly true")
    assert_eq(carried.settings.canMakeUsing, "bags", "an old Can make now filter that was on keeps counting bags only")
    assert_eq(carried.settings.canMakeNow, nil, "canMakeNow is removed on carry over")

    -- A non-boolean canMakeNow is not a saved true, so it becomes false.
    local nonBool = Skills.EnsureDB({ settings = { canMakeNow = "yes" } })
    assert_eq(nonBool.settings.canMakeOnly, false, "a saved non-boolean canMakeNow becomes canMakeOnly false")

    -- An existing canMakeOnly wins over the old canMakeNow carry over.
    local kept = Skills.EnsureDB({ settings = { canMakeOnly = true, canMakeNow = false } })
    assert_eq(kept.settings.canMakeOnly, true, "an existing canMakeOnly true is kept")

    local nonBoolOnly = Skills.EnsureDB({ settings = { canMakeOnly = "yes" } })
    assert_eq(nonBoolOnly.settings.canMakeOnly, false, "a saved non-boolean canMakeOnly becomes false")

    -- Valid dropdown values are kept as is.
    local allUsing = Skills.EnsureDB({ settings = { canMakeUsing = "all" } })
    assert_eq(allUsing.settings.canMakeUsing, "all", "canMakeUsing all is kept")
    local bankmailUsing = Skills.EnsureDB({ settings = { canMakeUsing = "bankmail" } })
    assert_eq(bankmailUsing.settings.canMakeUsing, "bankmail", "canMakeUsing bankmail is kept")

    -- Anything else falls back to the default.
    local badStringUsing = Skills.EnsureDB({ settings = { canMakeUsing = "x" } })
    assert_eq(badStringUsing.settings.canMakeUsing, "bankmail", "an unknown canMakeUsing string becomes the default")
    local badNumberUsing = Skills.EnsureDB({ settings = { canMakeUsing = 5 } })
    assert_eq(badNumberUsing.settings.canMakeUsing, "bankmail", "a non-string canMakeUsing becomes the default")

    -- A second pass over a repaired db changes nothing: the settings are
    -- stable, so no carry over or repair fires again.
    local again = Skills.EnsureDB({
        settings = {
            canMakeOnly = true,
            canMakeUsing = "all",
            canMakeNow = true,
        },
    })
    local second = Skills.EnsureDB(again)
    assert_eq(second.settings.canMakeOnly, true, "a second pass keeps canMakeOnly")
    assert_eq(second.settings.canMakeUsing, "all", "a second pass keeps canMakeUsing")
    assert_eq(second.settings.canMakeNow, nil, "a second pass keeps canMakeNow removed")
end

return tests
