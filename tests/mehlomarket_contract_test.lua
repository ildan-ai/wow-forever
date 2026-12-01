local ns = ...

-- MehloSkills loads into its own namespace. Scan.lua wires its own
-- event frame at load time, so CreateFrame is stubbed, then restored
-- so Market files can create their own frame stubs.
local savedCreateFrame = _G.CreateFrame
_G.CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function() end,
    }
end

local skillsNs = {}
do
    local dataChunk = loadfile("MehloSkills/Data.lua")
    assert(dataChunk, "cannot load MehloSkills/Data.lua")
    dataChunk("MehloSkills", skillsNs)
    local scanChunk = loadfile("MehloSkills/Scan.lua")
    assert(scanChunk, "cannot load MehloSkills/Scan.lua")
    scanChunk("MehloSkills", skillsNs)
end
local Skills = skillsNs.Skills
local Scan = skillsNs.Scan
assert(type(Skills) == "table", "Skills not loaded")
assert(type(Scan) == "table", "Scan not loaded")

-- Restore CreateFrame for Market loading (Market test pattern stubs it
-- its own way, but Market keep_test also uses our stubs).
_G.CreateFrame = savedCreateFrame

-- MehloMarket loads Data.lua and Keep.lua into separate namespace.
local marketNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua",
    "MehloMarket/Keep.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", marketNs)
end
local Market = marketNs.Market
local Keep = marketNs.Keep
assert(type(Market) == "table", "Market not loaded")
assert(type(Keep) == "table", "Keep not loaded")

-- Spell book lines for the test: one real line with three spells.
local LINES = {
    { name = "Core Spells", itemIndexOffset = 0, numSpellBookItems = 3, iconID = 777 },
}
local SPELL_ITEMS = {
    { spellID = 1001, name = "Fireball", itemType = "spell", subName = "Rank 1", iconID = 135812 },
    { spellID = 1002, name = "Frost Nova", itemType = "spell", subName = "Rank 1", iconID = 135848 },
    { spellID = 1003, name = "Arcane Intellect", itemType = "spell", subName = "", iconID = 135932 },
}

local RECIPE_IDS = { 3001 }
local RECIPE_INFO = {
    [3001] = { recipeID = 3001, name = "Bolt of Linen Cloth", learned = true, relativeDifficulty = 0 },
}
local SCHEMATIC_SLOTS = {
    [3001] = {
        outputItemID = 2996,
        reagentSlotSchematics = {
            { reagentType = 1, reagents = { { itemID = 2589, quantityRequired = 2 } } },
        },
    },
}

local tests = {}

function tests.ContractSkillsScanFeedsKeep(_, assert_eq)
    local guid = "Player-6925-0000AAAA"
    local otherGuid = "Player-6925-0000BBBB"

    -- Build a fake api for scanning the first character.
    local api = {
        UnitGUID = function() return guid end,
        UnitName = function() return "TailorOne", "" end,
        UnitClass = function() return "Mage", "MAGE" end,
        UnitLevel = function() return 12 end,
        UnitFactionGroup = function() return "Alliance" end,
        time = function() return 500 end,
        GetNumSpellBookSkillLines = function() return #LINES end,
        GetSpellBookSkillLineInfo = function(index) return LINES[index] end,
        GetSpellBookItemInfo = function(slot) return SPELL_ITEMS[slot] end,
        GetSpellLevelLearned = function() return 0 end,
        SpellBookSpellBank = { Player = 0 },
        GetBaseProfessionInfo = function()
            return { professionID = 197, professionName = "Tailoring" }
        end,
        GetAllRecipeIDs = function() return RECIPE_IDS end,
        GetRecipeInfo = function(recipeID) return RECIPE_INFO[recipeID] end,
        GetProfessions = function() return 1 end,
        GetProfessionInfo = function(index)
            if index == 1 then
                return "Tailoring", "icon", 20, 75, 2, 0, 197
            end
            return nil
        end,
        GetRecipeSchematic = function(recipeID)
            return SCHEMATIC_SLOTS[recipeID]
        end,
        CraftingReagentBasic = 1,
    }

    -- Build a db and run scans on it.
    local db = Skills.EnsureDB({})
    Scan.UpdateSpells(db, api)
    Scan.UpdateProfessionRecipes(db, api)

    -- Verify the scan stored what we expect.
    local tailoring = db.characters[guid].professions["Tailoring"]
    assert_eq(type(tailoring), "table", "Tailoring profession stored")
    assert_eq(tailoring.skill, 20, "tailoring skill stored")
    assert_eq(tailoring.max, 75, "tailoring max stored")
    assert_eq(type(tailoring.recipes), "table", "recipes stored")
    assert_eq(#tailoring.recipes, 1, "one recipe stored")
    local recipe = tailoring.recipes[1]
    assert_eq(recipe.recipeID, 3001, "recipe id")
    assert_eq(recipe.learned, true, "recipe learned")
    assert_eq(recipe.out, 2996, "schematic outputItemID stored")
    assert_eq(recipe.diff, 0, "relativeDifficulty stored")
    assert_eq(type(recipe.r), "table", "basic reagents stored")
    assert_eq(#recipe.r, 1, "one reagent pair")
    assert_eq(recipe.r[1].id, 2589, "reagent id")
    assert_eq(recipe.r[1].qty, 2, "reagent quantity")

    -- Add a second character record manually (no scan needed).
    db.characters[otherGuid] = {
        name = "Other",
        surname = "",
        class = "DRUID",
        level = 10,
        faction = "Alliance",
        lastSeen = 500,
        professions = {
            Leatherworking = {
                skill = 5,
                max = 75,
                recipes = {},
            },
        },
    }

    -- Take a snapshot and call Keep.Verdict.
    local snapshot = Keep.Snapshot(db)
    assert_eq(type(snapshot), "table", "snapshot is a table")
    assert_eq(snapshot.known, 2, "two characters in snapshot")

    local ctx = {
        paths = {
            entries = {
                { prof = "Tailoring", out = 2996, from = 1, to = 43,
                    r = { { id = 2589, n = 2 } } },
            },
        },
        playerGUID = otherGuid,
        bind = "unbound",
        itemName = function(id)
            if id == 2996 then return "Bolt of Linen Cloth" end
            return nil
        end,
    }

    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(type(verdict), "table", "verdict is a table")
    assert_eq(verdict.kind, "send", "kind is send")
    assert_eq(verdict.guid, guid, "guid of the tailoring character")
    assert_eq(verdict.make, "Bolt of Linen Cloth", "make is the crafted item name")
end

return tests