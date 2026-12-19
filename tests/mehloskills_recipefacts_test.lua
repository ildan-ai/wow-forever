local ns = ...

-- Recipe facts beyond the learned flag: the window scan stores what the
-- client hands out for every recipe, learned or not, and the saved data
-- repair keeps those fields when they are well formed.
local frameCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameCalls.events[#frameCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameCalls.scripts[script] = handler
        end,
    }
end

local ns2 = {}
local dataChunk = loadfile("MehloSkills/Data.lua")
assert(dataChunk, "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns2)
local Skills = ns2.Skills
assert(type(Skills) == "table", "Data.lua did not define ns.Skills")

local scanChunk = loadfile("MehloSkills/Scan.lua")
assert(scanChunk, "cannot load MehloSkills/Scan.lua")
scanChunk("MehloSkills", ns2)
local Scan = ns2.Scan
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

local function applyOverrides(api, overrides)
    if overrides then
        for name, value in pairs(overrides) do
            api[name] = value
        end
    end
    return api
end

-- One recipe seen through a fully stocked client: an unlearned smelt
-- with an output item, two basic reagent slots, an icon, the skill
-- where it turns grey, a multi quantity and one forge requirement.
local INFO = {
    recipeID = 9001,
    name = "Smelt Bronze",
    learned = false,
    icon = 135,
    maxTrivialLevel = 115,
    relativeDifficulty = 0,
}
local SCHEMATIC = {
    outputItemID = 2841,
    quantityMin = 2,
    quantityMax = 2,
    reagentSlotSchematics = {
        { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 2840 } } },
        { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 3576 } } },
    },
}
local REQUIREMENTS = { { name = "Forge", type = 0, met = false } }

local function factsApi(overrides)
    local api = {
        GetAllRecipeIDs = function() return { 9001 } end,
        GetRecipeInfo = function() return INFO end,
        GetRecipeSchematic = function(_, _)
            return SCHEMATIC
        end,
        GetRecipeRequirements = function()
            return REQUIREMENTS
        end,
        CraftingReagentBasic = 1,
    }
    return applyOverrides(api, overrides)
end

local tests = {}

function tests.RecipeFactsSavedForUnlearned(_, assert_eq)
    local recipes, complete = Scan.ReadRecipes(factsApi())
    assert_eq(complete, true, "the read is complete")
    assert_eq(#recipes, 1, "one recipe read")
    local entry = recipes[1]
    assert_eq(entry.recipeID, 9001, "recipe id kept")
    assert_eq(entry.name, "Smelt Bronze", "recipe name kept")
    assert_eq(entry.learned, false, "learned flag kept as false")
    assert_eq(entry.out, 2841, "output item saved for an unlearned recipe")
    assert_eq(#entry.r, 2, "both basic reagents saved")
    assert_eq(entry.r[1].id, 2840, "first reagent id")
    assert_eq(entry.r[1].qty, 1, "first reagent qty")
    assert_eq(entry.r[2].id, 3576, "second reagent id")
    assert_eq(entry.r[2].qty, 1, "second reagent qty")
    assert_eq(entry.icon, 135, "icon saved for an unlearned recipe")
    assert_eq(entry.trivial, 115, "trivial skill saved for an unlearned recipe")
    assert_eq(entry.makes, 2, "craft quantity saved for an unlearned recipe")
    assert_eq(#entry.needs, 1, "requirements saved")
    assert_eq(entry.needs[1].name, "Forge", "requirement name kept")
    assert_eq(entry.needs[1].type, 0, "requirement type kept")
    assert_eq(entry.needs[1].met, nil, "the met flag is never saved")
    assert_eq(entry.diff, nil, "an unlearned recipe never has diff")
end

function tests.RecipeFactsSavedForLearned(_, assert_eq)
    local recipes = Scan.ReadRecipes(factsApi({
        GetRecipeInfo = function()
            return {
                recipeID = 9001,
                name = "Smelt Bronze",
                learned = true,
                icon = 135,
                maxTrivialLevel = 115,
                relativeDifficulty = 3,
            }
        end,
    }))
    local entry = recipes[1]
    assert_eq(entry.learned, true, "learned flag kept")
    assert_eq(entry.diff, 3, "difficulty saved for a learned recipe")
    assert_eq(entry.out, 2841, "output item saved")
    assert_eq(entry.r[1].id, 2840, "first reagent id saved")
    assert_eq(entry.icon, 135, "icon saved")
    assert_eq(entry.trivial, 115, "trivial skill saved")
    assert_eq(entry.makes, 2, "craft quantity saved")
    assert_eq(entry.needs[1].name, "Forge", "requirement name saved")
end

function tests.RecipeFactsUnknownValuesStayNil(_, assert_eq)
    local recipes = Scan.ReadRecipes(factsApi({
        GetRecipeInfo = function()
            return {
                recipeID = 9001,
                name = "Smelt Bronze",
                learned = false,
                icon = "x",
                maxTrivialLevel = 0,
                relativeDifficulty = 0,
            }
        end,
        GetRecipeSchematic = function(_, _)
            return { outputItemID = 2841, quantityMin = 1,
                reagentSlotSchematics = SCHEMATIC.reagentSlotSchematics }
        end,
    }))
    local entry = recipes[1]
    assert_eq(entry.trivial, nil, "a zero trivial skill means unknown")
    assert_eq(entry.makes, nil, "a quantity of one is not worth saving")
    assert_eq(entry.icon, nil, "a non numeric icon is dropped")
end

function tests.RecipeMakesVariableOutput(_, assert_eq)
    -- The pane claims an exact multiplier from makes, so a variable
    -- output range saves no makes at all; an exact range does.
    local function schematicSays(quantityMin, quantityMax)
        local recipes = Scan.ReadRecipes(factsApi({
            GetRecipeSchematic = function(_, _)
                return { outputItemID = 2841, quantityMin = quantityMin,
                    quantityMax = quantityMax,
                    reagentSlotSchematics = SCHEMATIC.reagentSlotSchematics }
            end,
        }))
        return recipes[1].makes
    end
    assert_eq(schematicSays(2, 4), nil, "a variable output saves no makes")
    assert_eq(schematicSays(2, 2), 2, "an exact output saves its quantity")
    assert_eq(schematicSays(3, nil), 3, "a quantity without a max saves its quantity")
end

function tests.RecipeRequirementsFiltering(_, assert_eq)
    local empty = Scan.ReadRecipes(factsApi({
        GetRecipeRequirements = function() return {} end,
    }))
    assert_eq(empty[1].needs, nil, "no requirements means no needs list")

    local mixed = Scan.ReadRecipes(factsApi({
        GetRecipeRequirements = function()
            return { { name = "", type = 0 }, { name = "Forge" },
                { name = "Anvil", type = 0 } }
        end,
    }))
    assert_eq(#mixed[1].needs, 1, "only well formed requirements kept")
    assert_eq(mixed[1].needs[1].name, "Anvil", "the named requirement kept")
    assert_eq(mixed[1].needs[1].type, 0, "the kept requirement type")

    local thrown, thrownComplete = Scan.ReadRecipes(factsApi({
        GetRecipeRequirements = function() error("boom") end,
    }))
    assert_eq(thrown[1].needs, nil, "a throwing call leaves no needs list")
    assert_eq(thrownComplete, true, "a throwing requirements call is not incomplete")

    local api = factsApi({})
    api.GetRecipeRequirements = nil
    local noFn = Scan.ReadRecipes(api)
    assert_eq(noFn[1].needs, nil, "a missing client call leaves no needs list")
end

function tests.RecipeSchematicThrowKeepsFacts(_, assert_eq)
    local recipes, complete = Scan.ReadRecipes(factsApi({
        GetRecipeSchematic = function() error("boom") end,
    }))
    assert_eq(complete, true, "a throwing schematic is not incomplete")
    local entry = recipes[1]
    assert_eq(entry.out, nil, "no output item without a schematic")
    assert_eq(entry.r, nil, "no reagents without a schematic")
    assert_eq(entry.icon, 135, "icon saved from info alone")
    assert_eq(entry.trivial, 115, "trivial skill saved from info alone")
end

function tests.RecipeFactsAbsentWithoutClientData(_, assert_eq)
    local api = factsApi({
        GetRecipeInfo = function()
            return { recipeID = 9001, name = "Smelt Bronze", learned = false }
        end,
        GetRecipeSchematic = function()
            return { outputItemID = 2841, reagentSlotSchematics = {} }
        end,
    })
    api.GetRecipeRequirements = nil
    local recipes, complete = Scan.ReadRecipes(api)
    assert_eq(complete, true, "a sparse read is still complete")
    local entry = recipes[1]
    assert_eq(entry.icon, nil, "no icon when the client gives none")
    assert_eq(entry.trivial, nil, "no trivial skill when the client gives none")
    assert_eq(entry.makes, nil, "no quantity when the schematic gives none")
    assert_eq(entry.needs, nil, "no needs when the requirements function is absent")
end

function tests.EnsureDBKeepsRecipeFacts(_, assert_eq)
    local db = { characters = { ["g1"] = { name = "A", professions = {
        Mining = {
            skill = 93,
            max = 150,
            recipes = { {
                recipeID = 9001,
                name = "Smelt Bronze",
                learned = false,
                out = 2841,
                r = { { id = 2840, qty = 1 } },
                icon = 135,
                trivial = 115,
                makes = 2,
                needs = { { name = "Forge", type = 0 } },
            } },
        },
    } } } }
    Skills.EnsureDB(db)
    local recipe = db.characters.g1.professions.Mining.recipes[1]
    assert_eq(recipe.icon, 135, "icon survives the load repair")
    assert_eq(recipe.trivial, 115, "trivial skill survives the load repair")
    assert_eq(recipe.makes, 2, "craft quantity survives the load repair")
    assert_eq(recipe.out, 2841, "output item survives the load repair")
    assert_eq(recipe.r[1].id, 2840, "reagent id survives the load repair")
    assert_eq(recipe.needs[1].name, "Forge", "requirement name survives")
    assert_eq(recipe.needs[1].type, 0, "requirement type survives")
end

function tests.EnsureDBDropsDamagedRecipeFacts(_, assert_eq)
    local db = { characters = { ["g1"] = { name = "A", professions = {
        Mining = {
            skill = 93,
            max = 150,
            recipes = { {
                recipeID = 9001,
                name = "Smelt Bronze",
                learned = false,
                icon = "x",
                trivial = -5,
                makes = 0,
                needs = { { name = 5, type = 0 }, "junk" },
            } },
        },
    } } } }
    Skills.EnsureDB(db)
    local recipe = db.characters.g1.professions.Mining.recipes[1]
    assert_eq(recipe.icon, nil, "a non numeric icon is dropped")
    assert_eq(recipe.trivial, nil, "a negative trivial skill is dropped")
    assert_eq(recipe.makes, nil, "a quantity of one or less is dropped")
    assert_eq(recipe.needs, nil, "requirements without valid entries drop")
    assert_eq(recipe.recipeID, 9001, "the recipe id survives")
    assert_eq(recipe.name, "Smelt Bronze", "the recipe name survives")
end

function tests.EnsureDBKeepsOldRecipeShape(_, assert_eq)
    local db = { characters = { ["g1"] = { name = "A", professions = {
        Mining = {
            skill = 93,
            max = 150,
            recipes = { {
                recipeID = 9001,
                name = "Smelt Bronze",
                learned = true,
                diff = 2,
            } },
        },
    } } } }
    Skills.EnsureDB(db)
    local recipe = db.characters.g1.professions.Mining.recipes[1]
    assert_eq(recipe.diff, 2, "the old difficulty survives")
    assert_eq(recipe.icon, nil, "no icon appears for old data")
    assert_eq(recipe.trivial, nil, "no trivial skill appears for old data")
    assert_eq(recipe.makes, nil, "no quantity appears for old data")
    assert_eq(recipe.needs, nil, "no requirements appear for old data")
end

function tests.UpdateProfessionRecipesSavesFacts(_, assert_eq)
    local api = {
        UnitGUID = function() return "guid-mage" end,
        UnitName = function() return "Mehl", "Oa" end,
        UnitClass = function() return "Mage", "MAGE" end,
        UnitLevel = function() return 12 end,
        time = function() return 2000 end,
        SpellBookSpellBank = { Player = 0 },
        GetBaseProfessionInfo = function()
            return { professionID = 186, professionName = "Mining" }
        end,
        GetAllRecipeIDs = function() return { 9001 } end,
        GetRecipeInfo = function() return INFO end,
        GetRecipeSchematic = function(_, _)
            return SCHEMATIC
        end,
        GetRecipeRequirements = function()
            return REQUIREMENTS
        end,
        CraftingReagentBasic = 1,
        GetProfessions = function() return 1 end,
        GetProfessionInfo = function(index)
            if index == 1 then
                return "Mining", "icon", 93, 150, 2, 0, 186
            end
            return nil
        end,
    }
    local db = {}
    Scan.UpdateProfessionRecipes(db, api)
    local mining = db.characters["guid-mage"].professions.Mining
    assert_eq(type(mining), "table", "the open profession is stored by name")
    assert_eq(mining.skill, 93, "skill level stored")
    assert_eq(mining.max, 150, "max skill stored")
    assert_eq(#mining.recipes, 1, "the recipe is stored")
    local recipe = mining.recipes[1]
    assert_eq(recipe.recipeID, 9001, "recipe id stored")
    assert_eq(recipe.learned, false, "learned flag stored")
    assert_eq(recipe.out, 2841, "output item stored")
    assert_eq(recipe.r[1].id, 2840, "reagent id stored")
    assert_eq(recipe.icon, 135, "icon stored")
    assert_eq(recipe.trivial, 115, "trivial skill stored")
    assert_eq(recipe.makes, 2, "craft quantity stored")
    assert_eq(recipe.needs[1].name, "Forge", "requirement name stored")
    assert_eq(recipe.needs[1].type, 0, "requirement type stored")
    assert_eq(recipe.diff, nil, "no difficulty for an unlearned recipe")
end

return tests
