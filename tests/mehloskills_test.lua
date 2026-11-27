local ns = ...

-- MehloSkills loads into its own namespace, never the shared one.
-- Scan.lua wires its own event frame at load time, so CreateFrame is
-- stubbed the same way run.lua stubs it for MehloBags, and what the
-- frame registers is captured for the wiring test below.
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

-- Three spell book lines: one real line, plus a guild line and an
-- off-spec line that must never reach the saved spells.
local LINES = {
    { name = "Core Spells", itemIndexOffset = 0, numSpellBookItems = 3 },
    { name = "Guild Spells", itemIndexOffset = 3, numSpellBookItems = 1, isGuild = true },
    { name = "Off Spec", itemIndexOffset = 4, numSpellBookItems = 2, offSpecID = 7 },
}
local SPELL_ITEMS = {
    { spellID = 1001, name = "Fireball", itemType = "spell" },
    { spellID = 1002, name = "Frost Nova", itemType = "spell" },
    { spellID = 1003, name = "Arcane Intellect", itemType = "spell" },
    { spellID = 9001, name = "Guild Herald", itemType = "spell" },
    { spellID = 9002, name = "Offhand Swing", itemType = "spell" },
    { spellID = 9003, name = "Offhand Bash", itemType = "spell" },
}

local function identityApi(overrides)
    return applyOverrides({
        UnitGUID = function() return "guid-mage" end,
        UnitName = function() return "Mehl", "Oa" end,
        UnitClass = function() return "Mage", "MAGE" end,
        UnitLevel = function() return 12 end,
        time = function() return 500 end,
        SpellBookSpellBank = { Player = 0 },
    }, overrides)
end

local function spellApi(overrides)
    local api = identityApi()
    api.GetNumSpellBookSkillLines = function() return #LINES end
    api.GetSpellBookSkillLineInfo = function(index) return LINES[index] end
    api.GetSpellBookItemInfo = function(slot) return SPELL_ITEMS[slot] end
    return applyOverrides(api, overrides)
end

-- The trainer teaches three things: one ready, one still locked, one
-- already known.
local TRAINER_SERVICES = {
    { name = "Polymorph", subText = "Rank 2", category = "available", level = 20, cost = 4200 },
    { name = "Frostbolt", subText = "Rank 4", category = "unavailable", level = 26, cost = 9100 },
    { name = "Blink", subText = "Rank 1", category = "used", level = 20, cost = 0 },
}

local function trainerApi(overrides)
    local api = identityApi()
    api.time = function() return 1000 end
    api.GetNumTrainerServices = function() return #TRAINER_SERVICES end
    api.GetTrainerServiceInfo = function(index)
        local service = TRAINER_SERVICES[index]
        if service then
            return service.name, service.subText, service.category
        end
    end
    api.GetTrainerServiceLevelReq = function(index)
        local service = TRAINER_SERVICES[index]
        return service and service.level or nil
    end
    api.GetTrainerServiceCost = function(index)
        local service = TRAINER_SERVICES[index]
        return service and service.cost or nil
    end
    return applyOverrides(api, overrides)
end

-- The tailor's window: three recipes, two of them learned.
local RECIPE_IDS = { 3001, 3002, 3003 }
local RECIPE_INFO = {
    [3001] = { recipeID = 3001, name = "Linen Belt", learned = true },
    [3002] = { recipeID = 3002, name = "Bolt of Linen Cloth", learned = false },
    [3003] = { recipeID = 3003, name = "Simple Kilt", learned = true },
}

local function recipeApi(overrides)
    local api = identityApi()
    api.time = function() return 2000 end
    api.GetBaseProfessionInfo = function()
        return { professionID = 197, professionName = "Tailoring" }
    end
    api.GetAllRecipeIDs = function() return RECIPE_IDS end
    api.GetRecipeInfo = function(recipeID) return RECIPE_INFO[recipeID] end
    api.GetProfessions = function() return 1 end
    api.GetProfessionInfo = function(index)
        if index == 1 then
            return "Tailoring", "icon", 150, 225, 2, 0, 197
        end
        return nil
    end
    return applyOverrides(api, overrides)
end

local tests = {}

function tests.SpellBookSkipsGuildAndOffSpec(_, assert_eq)
    local spells = Scan.ReadSpells(spellApi())
    assert_eq(#spells, 3, "guild and off-spec lines skipped")
    assert_eq(spells[1].spellID, 1001, "first core spell")
    assert_eq(spells[3].spellID, 1003, "last core spell, book order kept")
    assert_eq(spells[3].name, "Arcane Intellect", "names travel with the ids")
end

function tests.EmptySpellReadKeepsSaved(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    assert_eq(#record.spells, 3, "spells stored on a real read")
    local empty = spellApi({ GetNumSpellBookSkillLines = function() return 0 end })
    Scan.UpdateSpells(db, empty)
    assert_eq(#record.spells, 3, "an empty spell book keeps the saved list")
    assert_eq(record.class, "MAGE", "identity untouched by the empty read")
    assert_eq(record.level, 12, "level stored with the spells")
    assert_eq(record.surname, "Oa", "surname stored")
end

function tests.UnreadableSpellKeepsSavedSpells(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    assert_eq(#record.spells, 3, "spells stored on a real read")
    local partial = spellApi({
        GetSpellBookItemInfo = function(slot)
            if slot == 2 then return nil end
            return SPELL_ITEMS[slot]
        end,
    })
    Scan.UpdateSpells(db, partial)
    assert_eq(#record.spells, 3, "a half readable book keeps the saved list")
    assert_eq(record.spells[2].spellID, 1002, "the unreadable spell is still saved")
    assert_eq(record.lastSeen, 500, "a partial read does not move the seen stamp")
end

function tests.UnreadableSkillLineKeepsSavedSpells(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    assert_eq(#record.spells, 3, "spells stored on a real read")
    -- A second, readable line so the book is not empty when one line
    -- cannot be read: only a complete read may replace the saved list.
    local secondLine = { name = "Apprentice Spells", itemIndexOffset = 3, numSpellBookItems = 1 }
    local lineApi = {
        GetNumSpellBookSkillLines = function() return 2 end,
        GetSpellBookSkillLineInfo = function(index)
            if index == 1 then return nil end
            return secondLine
        end,
    }
    Scan.UpdateSpells(db, spellApi(lineApi))
    assert_eq(#record.spells, 3, "a missing line keeps the saved list")
    assert_eq(record.spells[1].spellID, 1001, "the unreadable line's spells are still saved")
    assert_eq(record.lastSeen, 500, "a partial read does not move the seen stamp")
    Scan.UpdateSpells(db, spellApi({
        GetNumSpellBookSkillLines = lineApi.GetNumSpellBookSkillLines,
        GetSpellBookSkillLineInfo = function(index)
            if index == 1 then return false end
            return secondLine
        end,
    }))
    assert_eq(#record.spells, 3, "a non-table line keeps the saved list too")
end

function tests.CompleteSpellReadReplacesAfterPartial(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    local partial = spellApi({
        GetSpellBookItemInfo = function(slot)
            if slot == 3 then return nil end
            return SPELL_ITEMS[slot]
        end,
    })
    Scan.UpdateSpells(db, partial)
    assert_eq(#record.spells, 3, "a partial read keeps the saved list")
    local changed = spellApi({
        GetSpellBookItemInfo = function(slot)
            if slot == 1 then
                return { spellID = 1004, name = "Fire Blast", itemType = "spell" }
            end
            return SPELL_ITEMS[slot]
        end,
    })
    Scan.UpdateSpells(db, changed)
    assert_eq(record.spells[1].spellID, 1004, "a complete read replaces the snapshot")
    assert_eq(#record.spells, 3, "the replacement is the whole book")
end

function tests.TrainerSnapshotStoresServices(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateTrainer(db, trainerApi())
    local record = db.characters["guid-mage"]
    assert_eq(record.trainer.seen, 1000, "visit stamped with the time")
    assert_eq(#record.trainer.services, 3, "every service stored")
    local polymorph = record.trainer.services[1]
    assert_eq(polymorph.name, "Polymorph", "service name")
    assert_eq(polymorph.subText, "Rank 2", "rank stored as subText")
    assert_eq(polymorph.category, "available", "category read")
    assert_eq(polymorph.level, 20, "required level read")
    assert_eq(polymorph.cost, 4200, "copper cost read")
end

function tests.EmptyTrainerReadKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateTrainer(db, trainerApi())
    local record = db.characters["guid-mage"]
    Scan.UpdateTrainer(db, trainerApi({
        GetNumTrainerServices = function() return 0 end,
    }))
    assert_eq(record.trainer.seen, 1000, "old visit stamp kept")
    assert_eq(#record.trainer.services, 3, "old list kept")
    assert_eq(record.trainer.services[1].cost, 4200, "old costs kept")
end

function tests.UnreadableTrainerServiceKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateTrainer(db, trainerApi())
    local record = db.characters["guid-mage"]
    assert_eq(#record.trainer.services, 3, "services stored on a real read")
    local partial = trainerApi({
        GetTrainerServiceInfo = function(index)
            if index == 2 then return nil end
            local service = TRAINER_SERVICES[index]
            if service then
                return service.name, service.subText, service.category
            end
        end,
    })
    Scan.UpdateTrainer(db, partial)
    assert_eq(record.trainer.seen, 1000, "old visit stamp kept")
    assert_eq(#record.trainer.services, 3, "a half readable trainer keeps the old list")
    assert_eq(record.trainer.services[2].name, "Frostbolt",
        "the unreadable service is still saved")
end

local function trainedRecord()
    return {
        trainer = {
            seen = 1000,
            services = {
                { name = "Polymorph", subText = "Rank 2", category = "available", level = 20, cost = 4200 },
                { name = "Zephyr", subText = "Rank 1", category = "available", level = 30, cost = 100 },
                { name = "Blink", subText = "Rank 1", category = "available", level = 20, cost = 90 },
                { name = "Frostbolt", subText = "Rank 4", category = "unavailable", level = 26, cost = 9100 },
                { name = "Portal", subText = nil, category = "unavailable", level = 40, cost = 5000 },
                { name = "Conjure Water", subText = "Rank 3", category = "unavailable", level = 20, cost = 90 },
                { name = "Blink", subText = "Rank 1", category = "used", level = 20, cost = 0 },
            },
        },
    }
end

function tests.LearnableOrdersByLevelThenName(_, assert_eq)
    local learnable = Skills.Learnable(trainedRecord())
    assert_eq(#learnable, 3, "only available services")
    assert_eq(learnable[1].name, "Blink", "level 20 first, B before P")
    assert_eq(learnable[2].name, "Polymorph", "level 20, B before P")
    assert_eq(learnable[3].name, "Zephyr", "level 30 after level 20")
end

function tests.UpcomingListsUnavailable(_, assert_eq)
    local upcoming = Skills.Upcoming(trainedRecord())
    assert_eq(#upcoming, 3, "only unavailable services")
    assert_eq(upcoming[1].name, "Conjure Water", "level 20 first")
    assert_eq(upcoming[2].name, "Frostbolt", "level 26 next")
    assert_eq(upcoming[3].name, "Portal", "level 40 last")
end

function tests.LearnableWithoutTrainerIsEmpty(_, assert_eq)
    assert_eq(#Skills.Learnable({}), 0, "no trainer means nothing learnable")
    assert_eq(#Skills.Upcoming(nil), 0, "a nil record is safe too")
end

function tests.RecipeSnapshotStoresLearnedFlags(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local record = db.characters["guid-mage"]
    local tailoring = record.professions["Tailoring"]
    assert_eq(type(tailoring), "table", "the open profession is stored by name")
    assert_eq(tailoring.skill, 150, "skill matched from GetProfessions")
    assert_eq(tailoring.max, 225, "max skill matched too")
    assert_eq(tailoring.recipesSeen, 2000, "recipes stamped with the time")
    assert_eq(#tailoring.recipes, 3, "every recipe stored")
    assert_eq(tailoring.recipes[1].name, "Linen Belt", "recipe name kept")
    assert_eq(tailoring.recipes[1].learned, true, "known recipe flagged")
    assert_eq(tailoring.recipes[2].learned, false, "unknown recipe unflagged")
end

function tests.EmptyRecipeReadKeepsOld(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    Scan.UpdateProfessionRecipes(db, applyOverrides(recipeApi(), {
        GetAllRecipeIDs = function() return {} end,
    }))
    assert_eq(tailoring.recipesSeen, 2000, "old stamp kept")
    assert_eq(#tailoring.recipes, 3, "old recipes kept")
end

function tests.UnreadableRecipeKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(#tailoring.recipes, 3, "recipes stored on a real read")
    local partial = recipeApi({
        GetRecipeInfo = function(recipeID)
            if recipeID == 3002 then return nil end
            return RECIPE_INFO[recipeID]
        end,
    })
    Scan.UpdateProfessionRecipes(db, partial)
    assert_eq(tailoring.recipesSeen, 2000, "old stamp kept")
    assert_eq(#tailoring.recipes, 3, "a half readable window keeps the old recipes")
    assert_eq(tailoring.recipes[2].name, "Bolt of Linen Cloth",
        "the unreadable recipe is still saved")
end

function tests.RecipeWithoutIDKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(#tailoring.recipes, 3, "recipes stored on a real read")
    local partial = recipeApi({
        GetRecipeInfo = function(recipeID)
            if recipeID == 3002 then
                return { name = "Bolt of Linen Cloth", learned = false }
            end
            return RECIPE_INFO[recipeID]
        end,
    })
    Scan.UpdateProfessionRecipes(db, partial)
    assert_eq(tailoring.recipesSeen, 2000, "old stamp kept")
    assert_eq(#tailoring.recipes, 3, "a recipe without an id keeps the old recipes")
    assert_eq(tailoring.recipes[2].recipeID, 3002, "the idless recipe is still saved")
end

function tests.RecipeWithoutLearnedFlagKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(tailoring.recipes[2].learned, false, "unknown recipe unflagged on a real read")
    -- The stamp moves on a fresh read, so keeping it proves the window
    -- was not stored again.
    local partial = recipeApi({
        time = function() return 2500 end,
        GetRecipeInfo = function(recipeID)
            if recipeID == 3002 then
                return { recipeID = 3002, name = "Bolt of Linen Cloth" }
            end
            return RECIPE_INFO[recipeID]
        end,
    })
    Scan.UpdateProfessionRecipes(db, partial)
    assert_eq(tailoring.recipesSeen, 2000, "a recipe with no learned flag keeps the old stamp")
    assert_eq(tailoring.recipes[2].learned, false, "the flagless recipe is still saved")
end

function tests.RecipeCountsKnownAndTotal(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    local known, total = Skills.RecipeCounts(tailoring)
    assert_eq(known, 2, "two learned recipes")
    assert_eq(total, 3, "three recipes listed")
    local noKnown, noTotal = Skills.RecipeCounts({})
    assert_eq(noKnown, 0, "no recipes means none known")
    assert_eq(noTotal, 0, "and none total")
end

function tests.ProfessionSkillsStoredOnLogin(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionSkills(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(tailoring.skill, 150, "skill level stored")
    assert_eq(tailoring.max, 225, "max stored")
    assert_eq(tailoring.recipesSeen, nil, "login read adds no recipes")
end

function tests.EnsureDBKeepsCharacters(_, assert_eq)
    local db = {
        characters = {
            ["guid-mage"] = {
                name = "Mehl",
                level = "junk",
                spells = { { spellID = 1001, name = "Fireball" }, "junk" },
                trainer = { seen = "no", services = { { name = "Blink" }, 5 } },
                professions = { ["Tailoring"] = {
                    skill = "oops",
                    recipes = { { recipeID = 3001, learned = 1 } },
                } },
            },
            ["guid-broken"] = "not a record at all",
        },
    }
    Skills.EnsureDB(db)
    local mage = db.characters["guid-mage"]
    local broken = db.characters["guid-broken"]
    assert_eq(mage ~= nil, true, "repaired, not discarded")
    assert_eq(broken ~= nil, true, "even a wrecked record keeps its character")
    assert_eq(mage.spells[1].spellID, 1001, "good spell kept")
    assert_eq(#mage.spells, 1, "junk spell dropped")
    assert_eq(mage.trainer.services[1].name, "Blink", "good service kept")
    assert_eq(#mage.trainer.services, 1, "junk service dropped")
    assert_eq(mage.professions["Tailoring"].recipes[1].recipeID, 3001, "good recipe kept")
    assert_eq(mage.professions["Tailoring"].recipes[1].learned, false,
        "learned repaired to a real boolean")
    assert_eq(broken.name, "Unknown", "wrecked record repaired")
    local fresh = Skills.EnsureDB(nil)
    assert_eq(type(fresh.characters), "table", "a nil db becomes usable")
    assert_eq(fresh.version, 1, "version stamped")
end

-- Stub just the client globals the wiring reads, run fn, then put the
-- globals back so other tests see a clean world.
local function withClient(fn)
    local names = { "C_SpellBook", "C_TradeSkillUI", "C_Timer", "Enum",
        "MehloSkillsDB", "UnitGUID", "UnitName", "UnitClass", "UnitLevel", "time" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    _G.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return #LINES end,
        GetSpellBookSkillLineInfo = function(index) return LINES[index] end,
        GetSpellBookItemInfo = function(slot) return SPELL_ITEMS[slot] end,
    }
    _G.C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            return { professionID = 197, professionName = "Tailoring" }
        end,
        GetAllRecipeIDs = function() return RECIPE_IDS end,
        GetRecipeInfo = function(recipeID) return RECIPE_INFO[recipeID] end,
    }
    _G.C_Timer = { After = function(_, callback) callback() end }
    _G.Enum = { SpellBookSpellBank = { Player = 0 } }
    _G.UnitGUID = function() return "guid-mage" end
    _G.UnitName = function() return "Mehl", "Oa" end
    _G.UnitClass = function() return "Mage", "MAGE" end
    _G.UnitLevel = function() return 12 end
    _G.time = function() return 500 end
    local ok, err = pcall(fn)
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

function tests.WiringStoresSpellsOnSpellEvent(_, assert_eq)
    withClient(function()
        local registered = {}
        for _, event in ipairs(frameCalls.events) do
            registered[event] = true
        end
        assert_eq(registered.SPELLS_CHANGED, true, "spell book changes registered")
        assert_eq(registered.LEARNED_SPELL_IN_SKILL_LINE, true, "learning a spell registered")
        assert_eq(registered.PLAYER_ENTERING_WORLD, true, "entering world registered")
        assert_eq(registered.PLAYER_LOGIN, true, "login registered")
        assert_eq(registered.TRAINER_SHOW, true, "trainer shows registered")
        assert_eq(registered.TRADE_SKILL_SHOW, true, "profession windows registered")
        assert_eq(type(frameCalls.scripts.OnEvent), "function",
            "the addon frame handles its own events")
        ns2.db = nil
        frameCalls.scripts.OnEvent(nil, "SPELLS_CHANGED")
        local record = ns2.db.characters["guid-mage"]
        assert_eq(#record.spells, 3, "spells stored through the event")
        assert_eq(record.class, "MAGE", "identity stored through the event")
    end)
end

return tests
