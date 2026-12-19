local ns = ...

-- Who has learned which recipes: the knower index over the saved
-- professions data, keyed both by recipe id and by crafted item. The
-- module does not exist yet, so every test fails until
-- MehloSkills/Knowers.lua lands.

-- A fresh module per test, because Knowers.builds is module state and
-- the memoization test needs a clean counter.
local function loadKnowers()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/Knowers.lua")
    assert(chunk, "cannot load MehloSkills/Knowers.lua")
    chunk("MehloSkills", ns2)
    local Knowers = ns2.Knowers
    assert(type(Knowers) == "table", "Knowers.lua did not define ns.Knowers")
    return ns2, Knowers
end

-- One profession record as the save would hold it. Recipes start as an
-- empty list so each test can fill in the shapes it needs.
local function profession()
    return { recipes = {} }
end

-- A learned recipe entry: the recipe id plus the item it crafts.
local function learned(recipeID, out)
    return { recipeID = recipeID, learned = true, out = out }
end

local function testsDB()
    return { characters = {} }
end

-- Give one character one profession with the given recipe entries.
local function withProfession(db, guid, name, recipes)
    local record = { professions = { [name] = profession() } }
    record.professions[name].recipes = recipes
    db.characters[guid] = record
    return record.professions[name]
end

-- Flatten a guid list into "a,b" so sorted order and duplicates are
-- visible in one assertion each.
local function joined(guids)
    return table.concat(guids, ",")
end

local tests = {}

function tests.KnowersLearnedOnly(_, assert_eq)
    local _, Knowers = loadKnowers()
    local db = testsDB()
    -- Two characters know recipes for two items; one entry is not
    -- learned but still carries an out, so it must not count anywhere.
    withProfession(db, "b", "Cooking", {
        learned(100, 5001),
        { recipeID = 101, learned = false, out = 5002 },
    })
    withProfession(db, "a", "Cooking", {
        learned(100, 5001),
        learned(102, 5002),
    })
    withProfession(db, "c", "Alchemy", {
        learned(101, 5002),
    })
    local index = Knowers.Build(db)
    assert_eq(type(index), "table", "Build returns an index table")
    assert_eq(joined(index.byRecipe[100]), "a,b",
        "knowers of one recipe are sorted by guid")
    assert_eq(joined(index.byRecipe[101]), "c",
        "an unlearned entry never counts even with an out")
    assert_eq(joined(index.byRecipe[102]), "a", "a single knower is listed")
    assert_eq(index.byRecipe[999], nil, "an unknown recipe has no list")
    assert_eq(joined(index.byOut[5001]), "a,b",
        "the out index gathers the same knower set")
    assert_eq(joined(index.byOut[5002]), "a,c",
        "the out index crosses professions")
    assert_eq(index.byOut[777], nil, "an unknown item has no list")
end

function tests.KnowersMemoized(_, assert_eq)
    local _, Knowers = loadKnowers()
    local db = testsDB()
    local cooking = withProfession(db, "a", "Cooking", { learned(100, 5001) })
    assert_eq(Knowers.builds, 0, "the build counter starts at zero")
    local first = Knowers.Get(db)
    assert_eq(Knowers.builds, 1, "the first Get builds once")
    for _ = 1, 600 do
        Knowers.Get(db)
    end
    assert_eq(Knowers.builds, 1, "unchanged data reuses the index")
    assert_eq(Knowers.Get(db), first, "the same index table comes back")
    -- Replacing the recipes table with a fresh one is a change even
    -- when the content looks the same shape.
    cooking.recipes = { learned(100, 5001) }
    local second = Knowers.Get(db)
    assert_eq(Knowers.builds, 2, "a new recipes table builds again")
    assert_eq(second ~= first, true, "the rebuilt index is a new table")
    -- Appending in place changes the list length without a new table,
    -- so the length check must catch it too.
    table.insert(cooking.recipes, learned(101, 5002))
    local third = Knowers.Get(db)
    assert_eq(Knowers.builds, 3, "a longer recipes list builds again")
    assert_eq(joined(third.byRecipe[101]), "a",
        "the appended recipe shows in the rebuilt index")
    -- Anything that is not saved data builds nothing at all.
    assert_eq(Knowers.Get(nil), nil, "no db gives no index")
    assert_eq(Knowers.Get("x"), nil, "a string db gives no index")
    assert_eq(Knowers.Get({}), nil, "a db without characters gives no index")
    assert_eq(Knowers.builds, 3, "invalid db values never build")
end

function tests.KnowersDamagedSkipped(_, assert_eq)
    local _, Knowers = loadKnowers()
    -- Every damaged shape a save can hold: a record that is not a
    -- table, a guid that is not a string, a professions field that is
    -- not a table, a recipes list that is not a table, junk entries
    -- inside the list, entries without a number recipe id, an out
    -- that is not a positive number, and an unlearned entry with an
    -- out. All collapse to nothing, not errors.
    local db = {
        characters = {
            g1 = {
                professions = {
                    Cooking = {
                        recipes = {
                            "junk",
                            {},
                            { recipeID = "x", learned = true, out = 1 },
                            { recipeID = 0, learned = true, out = 1 },
                            { recipeID = 100, learned = true, out = 0 },
                            { recipeID = 100, learned = true, out = "x" },
                            { recipeID = 100, learned = true, out = 5001 },
                            { recipeID = 101, learned = false, out = 5001 },
                            { recipeID = 102, learned = true },
                        },
                    },
                    Broken = "oops",
                },
            },
            g2 = "not a record",
            [5] = { professions = { Cooking = { recipes = { learned(100, 5001) } } } },
            g3 = { professions = "oops" },
            g4 = { professions = { Cooking = { recipes = "oops" } } },
        },
    }
    local index = Knowers.Build(db)
    -- Only the one well formed learned entry survives, on g1.
    assert_eq(joined(index.byRecipe[100]), "g1",
        "the one well formed learned entry is kept")
    assert_eq(index.byRecipe[101], nil,
        "an unlearned entry with an out is skipped")
    assert_eq(joined(index.byRecipe[102]), "g1",
        "a learned entry without an out misses the out index only")
    assert_eq(joined(index.byOut[5001]), "g1",
        "the kept entry lands in the out index too")
    assert_eq(index.byOut[1], nil, "a non positive out is skipped")
    -- The damaged records around g1 contribute nothing at all.
    for _, recipeID in ipairs({ 200, 300 }) do
        assert_eq(index.byRecipe[recipeID], nil,
            "damaged records add no recipe " .. recipeID)
    end
end

function tests.KnowersOfAndMakingEmptyForUnknown(_, assert_eq)
    local _, Knowers = loadKnowers()
    local db = testsDB()
    withProfession(db, "a", "Cooking", { learned(100, 5001) })
    local index = Knowers.Build(db)
    assert_eq(joined(Knowers.Of(index, 100)), "a",
        "Of returns the guid list for a known recipe")
    -- Unknown keys and damaged indexes all give an empty list, never
    -- nil and never an error, so callers can ipairs the result.
    local empty = Knowers.Of(index, 999)
    assert_eq(type(empty), "table", "an unknown recipe still gives a list")
    assert_eq(#empty, 0, "the unknown recipe list is empty")
    assert_eq(#Knowers.Of(index, nil), 0, "a nil recipe id gives a list")
    assert_eq(#Knowers.Making(index, 5001), 1, "Making finds the crafter")
    assert_eq(#Knowers.Making(index, 999), 0, "an unknown item gives no guids")
    assert_eq(#Knowers.Making(nil, 5001), 0, "a nil index gives no guids")
    assert_eq(#Knowers.Of("x", 100), 0, "a broken index gives no guids")
end

return tests
