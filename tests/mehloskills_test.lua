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
    { name = "Core Spells", itemIndexOffset = 0, numSpellBookItems = 3, iconID = 777 },
    { name = "Guild Spells", itemIndexOffset = 3, numSpellBookItems = 1, isGuild = true },
    { name = "Off Spec", itemIndexOffset = 4, numSpellBookItems = 2, offSpecID = 7 },
}
local SPELL_ITEMS = {
    { spellID = 1001, name = "Fireball", itemType = "spell", subName = "Rank 2", iconID = 135812 },
    { spellID = 1002, name = "Frost Nova", itemType = "spell", subName = "Rank 1", iconID = 135848 },
    { spellID = 1003, name = "Arcane Intellect", itemType = "spell", subName = "", iconID = 135932 },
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
    api.GetSpellLevelLearned = function(spellID)
        if spellID == 1001 then return 6 end
        if spellID == 1002 then return 10 end
        return 0
    end
    return applyOverrides(api, overrides)
end

-- The trainer teaches three things: one ready, one still locked, one
-- already known.
local TRAINER_SERVICES = {
    { name = "Polymorph", subText = "Rank 2", category = "available", level = 20, cost = 4200, icon = 136071 },
    { name = "Frostbolt", subText = "Rank 4", category = "unavailable", level = 26, cost = 9100, icon = 135846 },
    { name = "Blink", subText = "Rank 1", category = "used", level = 20, cost = 0, icon = 135736 },
}

local function trainerApi(overrides)
    local api = identityApi()
    api.time = function() return 1000 end
    api.GetTrainerType = function() return 0 end
    api.GetNumTrainerServices = function() return #TRAINER_SERVICES end
    -- The client's order: name, service type, icon, required level, rank
    -- line, then the trainer's own grouping.
    api.GetTrainerServiceInfo = function(index)
        local service = TRAINER_SERVICES[index]
        if service then
            return service.name, service.category, service.icon, service.level,
                service.subText, "Frost"
        end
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
    assert_eq(polymorph.icon, 136071, "icon read")
end

function tests.ProfessionTrainerKeepsTheClassList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateTrainer(db, trainerApi({ GetTrainerType = function() return 0 end }))
    local record = db.characters["guid-mage"]
    assert_eq(#record.trainer.services, 3, "a class trainer is stored")
    Scan.UpdateTrainer(db, trainerApi({
        time = function() return 3000 end,
        GetTrainerType = function() return 2 end,
        GetNumTrainerServices = function() return 1 end,
    }))
    assert_eq(record.trainer.seen, 1000, "a profession trainer does not move the stamp")
    assert_eq(#record.trainer.services, 3, "nor replace the class list")
    local untyped = trainerApi({ time = function() return 4000 end })
    untyped.GetTrainerType = nil
    Scan.UpdateTrainer(db, untyped)
    assert_eq(record.trainer.seen, 1000, "a trainer of unknown type saves nothing")
end

function tests.SpellReadKeepsRankIconAndLevel(_, assert_eq)
    local spells = Scan.ReadSpells(spellApi())
    assert_eq(spells[1].rank, "Rank 2", "rank line kept")
    assert_eq(spells[1].icon, 135812, "icon kept")
    assert_eq(spells[1].level, 6, "level learned kept")
    assert_eq(spells[3].rank, nil, "an empty rank line is saved as missing")
    assert_eq(spells[3].level, nil, "level 0 is saved as missing")
    assert_eq(spells[1].line, "Core Spells", "the spell book tab is kept")
    local _, _, tabs = Scan.ReadSpells(spellApi())
    assert_eq(#tabs, 1, "guild and off-spec tabs skipped")
    assert_eq(tabs[1].name, "Core Spells", "tab name")
    assert_eq(tabs[1].icon, 777, "tab icon")
end

function tests.SpellTabsAndSettingsSurviveTwoLoads(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    db = Skills.EnsureDB(Skills.EnsureDB(db))
    local record = db.characters["guid-mage"]
    assert_eq(record.spells[1].line, "Core Spells", "spell tab survives")
    assert_eq(record.spellLines[1].name, "Core Spells", "tab list survives")
    assert_eq(record.spellLines[1].icon, 777, "tab icon survives")
    assert_eq(db.settings.sort, "level", "sort defaults to level")
    assert_eq(db.settings.group, "school", "group defaults to school")
    db.settings.sort = "name"
    db.settings.group = "none"
    db = Skills.EnsureDB(Skills.EnsureDB(db))
    assert_eq(db.settings.sort, "name", "a chosen sort survives")
    assert_eq(db.settings.group, "none", "a chosen grouping survives")
end

function tests.LoadDropsJunkTabsAndSettings(_, assert_eq)
    local db = Skills.EnsureDB({
        settings = { sort = "price", group = 7 },
        characters = { ["guid-mage"] = {
            spells = { { spellID = 1, name = "Shoot", line = 5 } },
            spellLines = { { name = "Fire", icon = -1 }, { icon = 2 }, "junk", { name = "" } },
        } },
    })
    local record = db.characters["guid-mage"]
    assert_eq(record.spells[1].line, nil, "a non-string tab is dropped")
    assert_eq(#record.spellLines, 1, "only the named tab stays")
    assert_eq(record.spellLines[1].icon, nil, "a bad icon is dropped")
    assert_eq(db.settings.sort, "level", "an unknown sort falls back")
    assert_eq(db.settings.group, "school", "an unknown grouping falls back")
    assert_eq(Skills.EnsureDB({ settings = "x" }).settings.sort, "level", "a non-table settings is replaced")
end

-- A scan, a save and two loads: the new spell and service fields must
-- come through the load repair, or other characters lose them.
function tests.SpellAndServiceDetailsSurviveTwoLoads(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    Scan.UpdateTrainer(db, trainerApi())
    db = Skills.EnsureDB(Skills.EnsureDB(db))
    local record = db.characters["guid-mage"]
    assert_eq(record.spells[1].rank, "Rank 2", "rank survives")
    assert_eq(record.spells[1].icon, 135812, "icon survives")
    assert_eq(record.spells[1].level, 6, "level survives")
    assert_eq(record.trainer.services[1].icon, 136071, "service icon survives")
    assert_eq(record.trainer.services[1].subText, "Rank 2", "service rank survives")
    assert_eq(record.trainer.services[1].category, "available", "service type survives")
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
                return service.name, service.category, service.icon, service.level,
                    service.subText, "Frost"
            end
        end,
    })
    Scan.UpdateTrainer(db, partial)
    assert_eq(record.trainer.seen, 1000, "old visit stamp kept")
    assert_eq(#record.trainer.services, 3, "a half readable trainer keeps the old list")
    assert_eq(record.trainer.services[2].name, "Frostbolt",
        "the unreadable service is still saved")
end

-- The trainer tooltip's spell id per service index, as the client's
-- C_TooltipInfo.GetTrainerService returns it.
local SERVICE_SPELL_IDS = { 118, 101, 1953 }

local function trainerApiWithTooltips(overrides)
    return trainerApi(applyOverrides({
        GetTrainerServiceTooltip = function(index)
            local id = SERVICE_SPELL_IDS[index]
            if id then
                return { id = id, lines = { { leftText = "Instant" } } }
            end
        end,
    }, overrides))
end

function tests.ReadTrainerSavesTheTooltipSpellID(_, assert_eq)
    local services, complete = Scan.ReadTrainer(trainerApiWithTooltips())
    assert_eq(complete, true, "a well read list is complete")
    assert_eq(services[1].spellID, 118, "the tooltip's id is saved")
    assert_eq(services[3].spellID, 1953, "the last service's id too")

    -- A tooltip that throws, returns nothing or no numeric id leaves
    -- spellID out and the read complete.
    services, complete = Scan.ReadTrainer(trainerApiWithTooltips({
        GetTrainerServiceTooltip = function(index)
            if index == 1 then error("tooltip boom") end
            if index == 2 then return nil end
            return { id = "junk" }
        end,
    }))
    assert_eq(complete, true, "a bad tooltip does not break the read")
    assert_eq(services[1].spellID, nil, "a throwing tooltip leaves no spellID")
    assert_eq(services[2].spellID, nil, "a nil tooltip leaves no spellID")
    assert_eq(services[3].spellID, nil, "a non-numeric id leaves no spellID")

    -- Without the client call at all nothing is saved either.
    services, complete = Scan.ReadTrainer(trainerApi())
    assert_eq(complete, true, "a read without the tooltip call is complete")
    assert_eq(services[1].spellID, nil, "no tooltip call, no spellID")
end

function tests.EnsureDBKeepsServiceSpellID(_, assert_eq)
    local db = Skills.EnsureDB({ characters = { ["guid-mage"] = {
        name = "Mehl",
        trainer = { seen = 10, services = {
            { name = "Polymorph", spellID = 118 },
            { name = "Frostbolt", spellID = "junk" },
            { name = "Blink", spellID = 0 },
        } },
    } } })
    local services = db.characters["guid-mage"].trainer.services
    assert_eq(services[1].spellID, 118, "a numeric spellID survives")
    assert_eq(services[2].spellID, nil, "a non-number is dropped")
    assert_eq(services[3].spellID, nil, "zero is dropped")
    db = Skills.EnsureDB(Skills.EnsureDB(db))
    assert_eq(db.characters["guid-mage"].trainer.services[1].spellID, 118,
        "it survives a second load")
end

function tests.LoadDropsAnOldMisreadTrainerList(_, assert_eq)
    local db = Skills.EnsureDB({ characters = { ["guid-shaman"] = {
        name = "Mehl",
        trainer = { seen = 10, services = {
            -- What the old read saved: the service type in subText.
            { name = "Rockbiter Weapon", subText = "available", level = 16, cost = 1100 },
            { name = "Stoneskin Totem", subText = "Rank 2", category = "available" },
        } },
    } } })
    local trainer = db.characters["guid-shaman"].trainer
    assert_eq(trainer.seen, nil, "the visit stamp goes, so the window asks for a visit")
    assert_eq(#trainer.services, 0, "the misread list goes")
end

function tests.LoadDropsJunkServiceAndSpellFields(_, assert_eq)
    local db = Skills.EnsureDB({ characters = { ["guid-shaman"] = {
        name = "Mehl",
        spells = { { spellID = 1, name = "Rockbiter Weapon", rank = 3, icon = "x", level = {} } },
        trainer = { seen = 10, services = {
            { name = "Stoneskin Totem", subText = "Rank 2", category = "Earth", icon = "bad" },
            { name = "Purge", category = "available", level = -3, cost = 0 / 0, icon = 0 },
            { name = "Earthbind Totem", category = "available", level = math.huge, cost = math.huge },
        } },
    } } })
    local record = db.characters["guid-shaman"]
    assert_eq(record.trainer.seen, 10, "a well-read list keeps its visit")
    local grouped = record.trainer.services[1]
    assert_eq(grouped.category, nil, "a trainer grouping is not a service type")
    assert_eq(grouped.subText, "Rank 2", "a real rank line stays")
    assert_eq(grouped.icon, nil, "a non-numeric icon is dropped")
    local odd = record.trainer.services[2]
    assert_eq(odd.level, nil, "a negative level is dropped")
    assert_eq(odd.cost, nil, "a NaN cost is dropped")
    assert_eq(odd.icon, nil, "icon 0 is dropped")
    assert_eq(record.trainer.services[3].level, nil, "an infinite level is dropped")
    assert_eq(record.trainer.services[3].cost, nil, "an infinite cost is dropped")
    local spell = record.spells[1]
    assert_eq(spell.rank, nil, "a non-string rank is dropped")
    assert_eq(spell.icon, nil, "a non-numeric icon is dropped")
    assert_eq(spell.level, nil, "a non-numeric level is dropped")
end

local function trainedRecord()
    return {
        level = 20,
        spells = {
            { spellID = 11, name = "Frostbolt", rank = "Rank 2", icon = 1, level = 8 },
            { spellID = 12, name = "Frostbolt", rank = "Rank 3", icon = 2, level = 14 },
            { spellID = 13, name = "Blink", icon = 3, level = 20 },
            { spellID = 14, name = "Arcane Missiles", rank = "Rank 1", icon = 4, level = 8 },
        },
        trainer = {
            seen = 1000,
            services = {
                { name = "Polymorph", subText = "Rank 2", category = "available", level = 20, cost = 4200 },
                { name = "Zephyr", subText = "Rank 1", category = "unavailable", level = 30, cost = 100 },
                { name = "Frostbolt", subText = "Rank 5", category = "unavailable", level = 26, cost = 9100 },
                { name = "Frostbolt", subText = "Rank 4", category = "unavailable", level = 20, cost = 2000 },
                { name = "Conjure Water", subText = "Rank 3", category = "unavailable", level = 21, cost = 90 },
                { name = "Blink", category = "available", level = 20, cost = 90 },
                { name = "Arcane Missiles", subText = "Rank 1", category = "used", level = 8, cost = 0 },
                { name = 42, subText = "Rank 1", category = "available" },
            },
        },
    }
end

function tests.GroupRowsCarryServiceSpellID(_, assert_eq)
    local record = trainedRecord()
    record.trainer.services[1].spellID = 118
    record.trainer.services[3].spellID = 101
    local groups = Skills.TrainerGroups(record)
    -- Polymorph (available) lands in now, Frostbolt Rank 5 in later.
    local byName = {}
    for _, group in ipairs(groups) do
        for _, service in ipairs(group.services) do
            byName[service.name .. ":" .. (service.rank or 0)] = service.spellID
        end
    end
    assert_eq(byName["Polymorph:2"], 118, "TrainerGroups carries spellID")
    assert_eq(byName["Frostbolt:5"], 101, "the later group carries it too")

    -- PetTraining rows carry it as well.
    local petRecord = {
        class = "HUNTER", level = 28,
        petTrainer = { seen = 1, pet = "Boar|Tank", services = {
            { name = "Growl", subText = "Rank 4", category = "available",
                level = 24, cost = 10, spellID = 14918 },
        } },
    }
    local petGroups = Skills.PetTraining(petRecord)
    assert_eq(petGroups[1].services[1].spellID, 14918, "PetTraining carries spellID")
end



local function namesIn(services)
    local names = {}
    for index = 1, #services do
        names[index] = services[index].name .. (services[index].rank and (" " .. services[index].rank) or "")
    end
    return table.concat(names, ", ")
end

function tests.TrainerGroupsSortByStatusAndLevel(_, assert_eq)
    local groups = Skills.TrainerGroups(trainedRecord())
    assert_eq(groups[1].key, "now", "ready now first")
    -- Frostbolt 4 was unavailable at the visit; the character is level 20
    -- now, so it is ready.
    assert_eq(namesIn(groups[1].services), "Frostbolt 4, Polymorph 2", "level reached counts as ready")
    assert_eq(groups[1].cost, 6200, "ready now total")
    assert_eq(namesIn(groups[2].services), "Conjure Water 3", "one level over is next level")
    assert_eq(namesIn(groups[3].services), "Frostbolt 5, Zephyr 1", "the rest later, by level")
    assert_eq(groups[3].cost, 9200, "later total")
    assert_eq(namesIn(groups[4].services), "Arcane Missiles 1, Blink", "used and already in the book are known")
end

function tests.TrainerGroupsNextCoversTheNextFourLevels(_, assert_eq)
    local record = {
        level = 20,
        trainer = {
            seen = 1,
            services = {
                { name = "A", subText = "Rank 1", category = "unavailable", level = 21, cost = 100 },
                { name = "B", subText = "Rank 1", category = "unavailable", level = 24, cost = 100 },
                { name = "C", subText = "Rank 1", category = "unavailable", level = 25, cost = 100 },
                { name = "D", subText = "Rank 1", category = "unavailable", level = 40, cost = 100 },
                { name = "E", subText = "Rank 1", category = "unavailable", level = 20, cost = 100 },
            },
        },
    }
    local groups = Skills.TrainerGroups(record)
    assert_eq(namesIn(groups[1].services), "E 1", "level reached is ready now")
    assert_eq(namesIn(groups[2].services), "A 1, B 1", "the next group covers the four levels above")
    assert_eq(namesIn(groups[3].services), "C 1, D 1", "beyond four levels waits in later")
end

function tests.TrainerGroupsMarkAMissingCost(_, assert_eq)
    local record = trainedRecord()
    record.trainer.services[1].cost = nil
    local groups = Skills.TrainerGroups(record)
    assert_eq(groups[1].missingCost, true, "ready now lost a cost")
    assert_eq(groups[1].cost, 2000, "the rest still adds up")
    assert_eq(groups[3].missingCost, false, "later has every cost")
end

function tests.TrainerGroupsSortByName(_, assert_eq)
    local groups = Skills.TrainerGroups(trainedRecord(), nil, "name")
    assert_eq(namesIn(groups[3].services), "Frostbolt 5, Zephyr 1", "name order")
    groups = Skills.TrainerGroups(trainedRecord(), nil, "name")
    assert_eq(namesIn(groups[1].services), "Frostbolt 4, Polymorph 2", "name order in ready now")
end

function tests.NextUnlockNamesTheFirstLaterLevel(_, assert_eq)
    local unlock = Skills.NextUnlock(Skills.TrainerGroups(trainedRecord()))
    assert_eq(unlock.level, 26, "Frostbolt 5 is the first later level")
    assert_eq(unlock.count, 1, "one service there")
    assert_eq(unlock.cost, 9100, "its cost")
    assert_eq(unlock.missingCost, false, "every cost known")
    local record = trainedRecord()
    record.trainer.services[3].cost = nil
    assert_eq(Skills.NextUnlock(Skills.TrainerGroups(record)).missingCost, true, "a missing cost is flagged")
    assert_eq(Skills.NextUnlock(Skills.TrainerGroups({})), nil, "nothing waiting")
end

function tests.SpellLinesAddTabsMissingFromTheList(_, assert_eq)
    local lines = Skills.SpellLines({
        spellLines = { { name = "General", icon = 1 } },
        spells = { { name = "Fireball", line = "Fire" }, { name = "Shoot", line = "General" } },
    })
    assert_eq(#lines, 2, "the saved tab and one from a spell")
    assert_eq(lines[1].name, "General", "saved tabs first")
    assert_eq(lines[2].name, "Fire", "then tabs only spells name")
    assert_eq(#Skills.SpellLines(nil), 0, "a nil record is safe")
end

function tests.TrainerGroupsFilterBySearch(_, assert_eq)
    local groups = Skills.TrainerGroups(trainedRecord(), "FROST")
    assert_eq(namesIn(groups[1].services), "Frostbolt 4", "search is case blind")
    assert_eq(#groups[2].services, 0, "non-matching groups empty")
    assert_eq(namesIn(groups[3].services), "Frostbolt 5", "matches in later too")
end

function tests.TrainerGroupsWithoutTrainerAreEmpty(_, assert_eq)
    local groups = Skills.TrainerGroups({})
    assert_eq(#groups, 4, "four groups always")
    assert_eq(#groups[1].services + #groups[4].services, 0, "nothing in them")
    assert_eq(#Skills.TrainerGroups(nil)[2].services, 0, "a nil record is safe too")
end

function tests.SpellRowsCarryPassive(_, assert_eq)
    local record = {
        level = 20,
        spells = {
            { spellID = 11, name = "Frostbolt", rank = "Rank 1", icon = 1, level = 8 },
            { spellID = 12, name = "Frostbolt", rank = "Rank 2", icon = 2, level = 14,
                passive = true },
            { spellID = 13, name = "Blink", icon = 3, level = 20 },
        },
    }
    local rows = Skills.SpellRows(record)
    assert_eq(#rows, 2, "one row per spell name")
    assert_eq(rows[1].name, "Frostbolt", "level 14 first")
    assert_eq(rows[1].passive, true, "the highest rank's flag travels to the row")
    assert_eq(rows[2].name, "Blink", "level 20 next")
    assert_eq(rows[2].passive, nil, "a spell without the flag has none")
end

function tests.SpellRowsCollapseRanksAndShowTheNextOne(_, assert_eq)
    local rows = Skills.SpellRows(trainedRecord())
    assert_eq(#rows, 3, "one row per spell name")
    assert_eq(rows[1].name, "Arcane Missiles", "level 8 first")
    assert_eq(rows[2].name, "Frostbolt", "level 14 next")
    assert_eq(rows[3].name, "Blink", "level 20 last")
    local frostbolt = rows[2]
    assert_eq(frostbolt.rank, 3, "highest known rank")
    assert_eq(frostbolt.spellID, 12, "that rank's spell")
    assert_eq(frostbolt.icon, 2, "that rank's icon")
    assert_eq(frostbolt.maxRank, 5, "highest rank the trainer listed")
    assert_eq(frostbolt.nextRank.rank, 4, "the next rank is the lowest one above")
    assert_eq(frostbolt.nextRank.level, 20, "its level")
    assert_eq(frostbolt.nextRank.cost, 2000, "its cost")
    assert_eq(frostbolt.nextRank.ready, true, "ready at the character's level")
    assert_eq(rows[1].nextRank, nil, "a used rank is not a next rank")
    assert_eq(rows[1].maxRank, 1, "known rank counts toward the top")
    assert_eq(rows[3].rank, nil, "a spell without ranks")
end

function tests.SpellRowsFilterBySearch(_, assert_eq)
    local rows = Skills.SpellRows(trainedRecord(), "blink")
    assert_eq(#rows, 1, "one match")
    assert_eq(rows[1].name, "Blink", "the match")
    assert_eq(#Skills.SpellRows(nil), 0, "a nil record is safe")
end

function tests.RankNumberReadsTheDigits(_, assert_eq)
    assert_eq(Skills.RankNumber("Rank 12"), 12, "two digits")
    assert_eq(Skills.RankNumber("Racial"), nil, "no digits")
    assert_eq(Skills.RankNumber(nil), nil, "nothing")
end

-- isPassive on the book item decides: only a real true is saved.
function tests.ReadSpellsSavesPassive(_, assert_eq)
    local spells = Scan.ReadSpells(spellApi({
        GetSpellBookItemInfo = function(slot)
            if slot == 1 then
                return { spellID = 1001, name = "Fireball", itemType = "spell",
                    subName = "Rank 2", iconID = 135812, isPassive = true }
            elseif slot == 2 then
                return { spellID = 1002, name = "Frost Nova", itemType = "spell",
                    subName = "Rank 1", iconID = 135848, isPassive = false }
            end
            return SPELL_ITEMS[slot]
        end,
    }))
    assert_eq(spells[1].passive, true, "a true isPassive is saved")
    assert_eq(spells[2].passive, nil, "a false isPassive is saved as missing")
    assert_eq(spells[3].passive, nil, "no isPassive is saved as missing")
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
    local record = Scan.UpdateProfessionRecipes(db, applyOverrides(recipeApi(), {
        time = function() return 2500 end,
        GetAllRecipeIDs = function() return {} end,
    }))
    local after = record.professions["Tailoring"]
    assert_eq(after.recipesSeen, 2000, "old stamp kept")
    assert_eq(#after.recipes, 3, "old recipes kept")
end

function tests.UnreadableRecipeKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(#tailoring.recipes, 3, "recipes stored on a real read")
    local partial = recipeApi({
        time = function() return 2500 end,
        GetRecipeInfo = function(recipeID)
            if recipeID == 3002 then return nil end
            return RECIPE_INFO[recipeID]
        end,
    })
    local record = Scan.UpdateProfessionRecipes(db, partial)
    local after = record.professions["Tailoring"]
    assert_eq(after.recipesSeen, 2000, "old stamp kept")
    assert_eq(#after.recipes, 3, "a half readable window keeps the old recipes")
    assert_eq(after.recipes[2].name, "Bolt of Linen Cloth",
        "the unreadable recipe is still saved")
end

function tests.RecipeWithoutIDKeepsOldList(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApi())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(#tailoring.recipes, 3, "recipes stored on a real read")
    local partial = recipeApi({
        time = function() return 2500 end,
        GetRecipeInfo = function(recipeID)
            if recipeID == 3002 then
                return { name = "Bolt of Linen Cloth", learned = false }
            end
            return RECIPE_INFO[recipeID]
        end,
    })
    local record = Scan.UpdateProfessionRecipes(db, partial)
    local after = record.professions["Tailoring"]
    assert_eq(after.recipesSeen, 2000, "old stamp kept")
    assert_eq(#after.recipes, 3, "a recipe without an id keeps the old recipes")
    assert_eq(after.recipes[2].recipeID, 3002, "the idless recipe is still saved")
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
    local record = Scan.UpdateProfessionRecipes(db, partial)
    local after = record.professions["Tailoring"]
    assert_eq(after.recipesSeen, 2000, "a recipe with no learned flag keeps the old stamp")
    assert_eq(after.recipes[2].learned, false, "the flagless recipe is still saved")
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

-- A window that reports it is linked, guild-run, an NPC craft or still
-- changing is not a safe read: nothing may be stored at all.
function tests.UnsafeProfessionWindowStoresNothing(_, assert_eq)
    local names = { "IsTradeSkillLinked", "IsTradeSkillGuild",
        "IsTradeSkillGuildMember", "IsNPCCrafting", "IsDataSourceChanging" }
    for _, name in ipairs(names) do
        local db = { version = 1, characters = {} }
        Scan.UpdateProfessionRecipes(db, applyOverrides(recipeApi(), {
            [name] = function() return true end,
        }))
        assert_eq(next(db.characters) == nil, true,
            name .. " true leaves no record")
    end
end

-- Every window flag present and false reads as a normal window, so the
-- profession is stored as usual.
function tests.AllWindowFlagsFalseStoresProfession(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, applyOverrides(recipeApi(), {
        IsTradeSkillLinked = function() return false end,
        IsTradeSkillGuild = function() return false end,
        IsTradeSkillGuildMember = function() return false end,
        IsNPCCrafting = function() return false end,
        IsDataSourceChanging = function() return false end,
    }))
    local record = db.characters["guid-mage"]
    assert_eq(record ~= nil, true, "a clean window stores the record")
    assert_eq(type(record.professions["Tailoring"]), "table",
        "the profession is stored")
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

function tests.EnsureDBKeepsPassiveTwice(_, assert_eq)
    local db = Skills.EnsureDB({ characters = { ["guid-mage"] = {
        name = "Mehl",
        spells = {
            { spellID = 1001, name = "Fireball", passive = true },
            { spellID = 1002, name = "Frost Nova", passive = "yes" },
            { spellID = 1003, name = "Arcane Intellect", passive = false },
            { spellID = 1004, name = "Blink", passive = {} },
        },
    } } })
    local record = db.characters["guid-mage"]
    assert_eq(record.spells[1].passive, true, "a true passive survives one load")
    assert_eq(record.spells[2].passive, nil, "a string passive is dropped")
    assert_eq(record.spells[3].passive, nil, "a false passive is dropped")
    assert_eq(record.spells[4].passive, nil, "a table passive is dropped")
    db = Skills.EnsureDB(Skills.EnsureDB(db))
    record = db.characters["guid-mage"]
    assert_eq(record.spells[1].passive, true, "a true passive survives two loads")
    assert_eq(record.spells[2].passive, nil, "a string passive stays dropped")
    assert_eq(record.spells[3].passive, nil, "a false passive stays dropped")
    assert_eq(record.spells[4].passive, nil, "a table passive stays dropped")
end

-- Schematics for the three tailoring recipes. 3001 (Linen Belt, learned)
-- uses two basic reagents and one modifying type; 3002 (Bolt of Linen Cloth,
-- unlearned) is not scanned for schematic data; 3003 (Simple Kilt, learned)
-- has a single basic reagent.
-- The real client shape: quantityRequired lives on the slot, not the reagent.
local SCHEMATIC_SLOTS = {
    [3001] = {
        outputItemID = 10001,
        reagentSlotSchematics = {
            { reagentType = 1, quantityRequired = 2, reagents = { { itemID = 101 } } },
            { reagentType = 2, reagents = { { itemID = 999, quantityRequired = 1 } } },
            { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 102 } } },
        },
    },
    [3003] = {
        outputItemID = 10003,
        reagentSlotSchematics = {
            { reagentType = 1, quantityRequired = 3, reagents = { { itemID = 103 } } },
        },
    },
}

-- A sibling helper to recipeApi that adds GetRecipeSchematic and
-- UnitFactionGroup so existing tests are not touched.
local function recipeApiWithSchematic(overrides)
    local api = recipeApi()
    api.GetRecipeSchematic = function(recipeID)
        return SCHEMATIC_SLOTS[recipeID]
    end
    api.UnitFactionGroup = function() return "Alliance" end
    api.CraftingReagentBasic = 1
    return applyOverrides(api, overrides)
end

-- Stub just the client globals the wiring reads, run fn, then put the
-- globals back so other tests see a clean world.
local function withClient(fn)
    local names = { "C_SpellBook", "C_TradeSkillUI", "C_Timer", "Enum",
        "MehloSkillsDB", "UnitGUID", "UnitName", "UnitClass", "UnitLevel",
        "UnitFactionGroup", "GetProfessions", "GetProfessionInfo", "time" }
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
    _G.GetProfessions = function() return 1 end
    _G.GetProfessionInfo = function(index)
        if index == 1 then
            return "Tailoring", nil, 150, 225, 2, 0, 197
        end
        return nil
    end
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

-- The same rule through the event path: a linked profession window
-- fires TRADE_SKILL_SHOW and nothing is saved.
function tests.LinkedWindowEventSavesNoRecipes(_, assert_eq)
    withClient(function()
        _G.C_TradeSkillUI.IsTradeSkillLinked = function() return true end
        ns2.db = nil
        frameCalls.scripts.OnEvent(nil, "TRADE_SKILL_SHOW")
        local db = ns2.db
        assert_eq(type(db), "table", "the db still builds")
        assert_eq(next(db.characters) == nil, true,
            "a linked window event stores no record")
    end)
end

function tests.EnsureDBKeepsTalentsOkRoundTrip(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        talents = { status = "ok", configID = 5, groups = { [101] = 30, [102] = 5 },
            order = { 101, 102 }, at = 1000 },
    } } }
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "ok status survives")
    assert_eq(t.configID, 5, "configID survives")
    assert_eq(t.groups[101], 30, "group points survive")
    assert_eq(t.groups[102], 5, "second group points survive")
    assert_eq(t.order[1], 101, "first group in order survives")
    assert_eq(t.order[2], 102, "second group in order survives")
    assert_eq(t.at, 1000, "timestamp survives")

    -- Round trip (second EnsureDB).
    Skills.EnsureDB(db)
    t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "ok status survives second load")
    assert_eq(t.groups[101], 30, "group points survive second load")
end

function tests.EnsureDBKeepsTalentsUnavailableRoundTrip(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        talents = { status = "unavailable", configID = 5, groups = { [101] = 20 },
            order = { 101 }, at = 900 },
    } } }
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "unavailable", "unavailable status survives")
    assert_eq(t.groups[101], 20, "unavailable keeps groups")
    assert_eq(t.at, 900, "unavailable keeps timestamp")
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].talents.status, "unavailable",
        "unavailable survives second load")
end

function tests.EnsureDBKeepsTalentsUnsupportedRoundTrip(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        talents = { status = "unsupported", configID = 5, groups = { [101] = 30 },
            order = { 101 }, at = 900 },
    } } }
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "unsupported", "unsupported status survives")
    assert_eq(t.configID, nil, "unsupported drops configID")
    assert_eq(t.groups, nil, "unsupported drops groups")
    assert_eq(t.order, nil, "unsupported drops order")
    assert_eq(t.at, nil, "unsupported drops at")
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].talents.status, "unsupported",
        "unsupported status survives second load")
end

function tests.EnsureDBDropsJunkTalentStatus(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        talents = { status = "junk", groups = { [101] = 10 }, order = { 101 }, at = 1 },
    } } }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].talents, nil, "junk status drops talents entirely")
end

function tests.EnsureDBDropsJunkGroupEntries(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        talents = { status = "ok", groups = { [101] = 10, ["junk"] = 5, [102] = -1 },
            order = { 101, 102 }, at = 1 },
    } } }
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.groups[101], 10, "valid group kept")
    assert_eq(t.groups["junk"], nil, "string key dropped")
    assert_eq(t.groups[102], nil, "negative value dropped")
end

function tests.EnsureDBKeepsRotationBuild(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        rotationBuild = "arcane",
    } } }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].rotationBuild, "arcane", "rotationBuild survives")
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].rotationBuild, "arcane",
        "rotationBuild survives second load")
end

function tests.EnsureDBDropsJunkRotationBuild(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        rotationBuild = "",
    } } }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].rotationBuild, nil, "empty rotationBuild dropped")

    db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        rotationBuild = 7,
    } } }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].rotationBuild, nil, "non-string rotationBuild dropped")

    db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        rotationBuild = string.rep("a", 33),
    } } }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].rotationBuild, nil, "too long rotationBuild dropped")
end

function tests.EnsureDBDefaultShowRotation(_, assert_eq)
    local db = Skills.EnsureDB({ characters = {} })
    assert_eq(db.settings.showRotation, true, "showRotation defaults to true")
    db.settings.showRotation = false
    Skills.EnsureDB(db)
    assert_eq(db.settings.showRotation, false, "false survives")
    db = Skills.EnsureDB({ characters = {}, settings = { showRotation = 7 } })
    assert_eq(db.settings.showRotation, true, "non-boolean becomes true")
end

function tests.EnsureDBKeepsProfessionIcon(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        professions = { ["Tailoring"] = { icon = 134400, skill = 150, max = 225 } },
    } } }
    Skills.EnsureDB(db)
    local prof = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(prof.icon, 134400, "profession icon survives")
    assert_eq(prof.skill, 150, "skill still intact")
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].professions["Tailoring"].icon, 134400,
        "profession icon survives second load")
end

function tests.KnownGroupServiceSupersededWhenHigherRankKnown(_, assert_eq)
    local record = {
        level = 20,
        spells = {
            { spellID = 11, name = "Frostbolt", rank = "Rank 3", icon = 1, level = 14 },
        },
        trainer = {
            seen = 1000,
            services = {
                { name = "Frostbolt", subText = "Rank 2", category = "used", level = 8, cost = 100 },
                { name = "Frostbolt", subText = "Rank 3", category = "used", level = 14, cost = 200 },
                { name = "Frostbolt", subText = "Rank 4", category = "unavailable", level = 26, cost = 500 },
                { name = "Blink", subText = "Rank 1", category = "used", level = 20, cost = 90 },
            },
        },
    }
    local groups = Skills.TrainerGroups(record)
    -- Known group: Frostbolt Rank 2, Frostbolt Rank 3, Blink
    local known = groups[4]
    assert_eq(known.key, "known", "fourth group is known")
    -- Frostbolt Rank 2 is superseded (known rank 3 > 2)
    assert_eq(known.services[1].name, "Frostbolt", "first known service")
    assert_eq(known.services[1].rank, 2, "rank 2")
    assert_eq(known.services[1].superseded, true, "rank 2 is superseded when rank 3 is known")
    -- Frostbolt Rank 3 is not superseded (known rank 3 == 3)
    assert_eq(known.services[2].name, "Frostbolt", "second known service")
    assert_eq(known.services[2].rank, 3, "rank 3")
    assert_eq(known.services[2].superseded, nil, "same rank is not superseded")
    -- Blink has no rank
    assert_eq(known.services[3].name, "Blink", "third known service")
    assert_eq(known.services[3].superseded, nil, "no rank spell is not superseded")

    -- Rank 4 is level 26, character is level 20, so it lands in "later", not "now".
    local later = groups[3]
    assert_eq(later.key, "later", "third group is later")
    assert_eq(later.services[1].name, "Frostbolt", "later service")
    assert_eq(later.services[1].rank, 4, "rank 4")
    assert_eq(later.services[1].superseded, nil, "later services never have superseded")
end

function tests.RecipeRecordsOutAndRForLearnedOnly(_, assert_eq)
    local api = recipeApiWithSchematic()
    local recipes, complete = Scan.ReadRecipes(api)
    assert_eq(complete, true, "read is complete")
    -- Recipe 3001: learned, has out, two basic reagents and diff.
    local r3001 = recipes[1]
    assert_eq(r3001.recipeID, 3001, "first recipe is 3001")
    assert_eq(r3001.learned, true, "3001 is learned")
    assert_eq(r3001.out, 10001, "schematic outputItemID stored")
    assert_eq(r3001.diff, nil, "no relativeDifficulty in basic info, so nil")
    assert_eq(type(r3001.r), "table", "basic reagents stored")
    assert_eq(#r3001.r, 2, "two basic reagent slots")
    assert_eq(r3001.r[1].id, 101, "first reagent id")
    assert_eq(r3001.r[1].qty, 2, "first reagent quantity")
    assert_eq(r3001.r[2].id, 102, "second reagent id")
    assert_eq(r3001.r[2].qty, 1, "second reagent quantity")
    -- Recipe 3002: unlearned, no out, no r, no diff.
    local r3002 = recipes[2]
    assert_eq(r3002.recipeID, 3002, "second recipe is 3002")
    assert_eq(r3002.learned, false, "3002 is unlearned")
    assert_eq(r3002.out, nil, "no out for unlearned")
    assert_eq(r3002.r, nil, "no r for unlearned")
    assert_eq(r3002.diff, nil, "no diff for unlearned")
    -- Recipe 3003: learned, single basic reagent.
    local r3003 = recipes[3]
    assert_eq(r3003.recipeID, 3003, "third recipe is 3003")
    assert_eq(r3003.learned, true, "3003 is learned")
    assert_eq(r3003.out, 10003, "schematic outputItemID stored")
    assert_eq(type(r3003.r), "table", "basic reagents stored for 3003")
    assert_eq(#r3003.r, 1, "one basic reagent slot")
    assert_eq(r3003.r[1].id, 103, "reagent id")
    assert_eq(r3003.r[1].qty, 3, "reagent quantity")
end

function tests.UnlearnedRecipeGetsNoOutOrR(_, assert_eq)
    -- Only unlearned recipes; the schematic API is present but should
    -- never be called.
    local info = {
        [4001] = { recipeID = 4001, name = "Hidden Recipe", learned = false },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 4001 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(#recipes, 1, "one recipe returned")
    assert_eq(recipes[1].out, nil, "no out for unlearned")
    assert_eq(recipes[1].r, nil, "no r for unlearned")
    assert_eq(recipes[1].diff, nil, "no diff for unlearned")
end

function tests.SchematicThatThrowsLeavesNoOutOrRAndReadComplete(_, assert_eq)
    local info = {
        [5001] = { recipeID = 5001, name = "Boom Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 5001 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function() error("schematic error") end,
    })
    local recipes, complete = Scan.ReadRecipes(api)
    assert_eq(complete, true, "a throwing schematic does not break the read")
    assert_eq(#recipes, 1, "recipe still stored")
    assert_eq(recipes[1].out, nil, "no out when schematic throws")
    assert_eq(recipes[1].r, nil, "no r when schematic throws")
    assert_eq(recipes[1].diff, nil, "no diff from info with none")
end

function tests.BasicSlotWithTwoReagentsDropsRForThatRecipeOnly(_, assert_eq)
    local schematics = {
        [6001] = {
            outputItemID = 60001,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1, reagents = {
                    { itemID = 201 },
                    { itemID = 202 },
                } },
            },
        },
        [6002] = {
            outputItemID = 60002,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 2, reagents = { { itemID = 203 } } },
            },
        },
    }
    local info = {
        [6001] = { recipeID = 6001, name = "Dodgy Belt", learned = true },
        [6002] = { recipeID = 6002, name = "Clean Kilt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 6001, 6002 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(#recipes, 2, "both recipes stored")
    assert_eq(recipes[1].r, nil, "6001 drops r because slot has two reagents")
    assert_eq(recipes[1].out, 60001, "6001 still has output")
    assert_eq(type(recipes[2].r), "table", "6002 keeps its single-reagent r")
    assert_eq(#recipes[2].r, 1, "6002 has one reagent")
    assert_eq(recipes[2].r[1].id, 203, "6002 reagent id")
end

function tests.ModifyingTypeSlotsAreSkipped(_, assert_eq)
    local schematics = {
        [7001] = {
            outputItemID = 70001,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 5, reagents = { { itemID = 301 } } },
                { reagentType = 2, reagents = { { itemID = 302, quantityRequired = 1 } } },
            },
        },
    }
    local info = {
        [7001] = { recipeID = 7001, name = "Pure Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 7001 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
        CraftingReagentBasic = 1,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(#recipes, 1, "one recipe stored")
    assert_eq(type(recipes[1].r), "table", "basic reagents stored")
    assert_eq(#recipes[1].r, 1, "only the basic type (1) slot is included")
    assert_eq(recipes[1].r[1].id, 301, "reagent from basic slot")
    assert_eq(recipes[1].r[1].qty, 5, "reagent quantity")
end

function tests.SkillAtScanStoredWithRecipes(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, recipeApiWithSchematic())
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(tailoring.skill, 150, "skill stored")
    assert_eq(tailoring.skillAtScan, 150, "skillAtScan equals skill at scan time")
end

function tests.FactionStoredByUpdateSpells(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi({ UnitFactionGroup = function() return "Alliance" end }))
    local record = db.characters["guid-mage"]
    assert_eq(record.faction, "Alliance", "faction stored by UpdateSpells")
end

function tests.FactionKeptWhenApiReturnsNil(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi({ UnitFactionGroup = function() return "Alliance" end }))
    local record = db.characters["guid-mage"]
    assert_eq(record.faction, "Alliance", "faction stored first time")
    -- Second UpdateSpells without UnitFactionGroup leaves old value.
    local apiNoFaction = spellApi()
    apiNoFaction.UnitFactionGroup = nil
    Scan.UpdateSpells(db, apiNoFaction)
    assert_eq(record.faction, "Alliance", "faction kept when API returns nil")
end

function tests.FactionNotStoredWhenSpellReadIncomplete(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, identityApi({ UnitFactionGroup = function() return "Alliance" end }))
    local record = db.characters["guid-mage"]
    assert_eq(record.faction, nil, "faction not stored when spell read is incomplete")
end

function tests.SKILL_LINES_CHANGEDIsRegisteredAndUpdatesSkill(_, assert_eq)
    withClient(function()
        -- UnitFactionGroup is needed by the event handler in the
        -- wiring path; make it available globally.
        _G.UnitFactionGroup = function() return "Alliance" end
        local registered = {}
        for _, event in ipairs(frameCalls.events) do
            registered[event] = true
        end
        assert_eq(registered.SKILL_LINES_CHANGED, true,
            "SKILL_LINES_CHANGED is registered")
        -- Ensure the db is set up.
        ns2.db = nil
        _G.MehloSkillsDB = {}
        -- Fire PLAYER_LOGIN so professions are stored first.
        frameCalls.scripts.OnEvent(nil, "PLAYER_LOGIN")
        local tailoring = ns2.db.characters["guid-mage"].professions["Tailoring"]
        assert_eq(tailoring.skill, 150, "skill stored on login")
        -- Change the skill and fire SKILL_LINES_CHANGED.
        local origGetProfessionInfo = _G.GetProfessionInfo
        _G.GetProfessionInfo = function()
            return "Tailoring", nil, 175, 225, 2, 0, 197
        end
        frameCalls.scripts.OnEvent(nil, "SKILL_LINES_CHANGED")
        local after = ns2.db.characters["guid-mage"].professions["Tailoring"]
        assert_eq(after.skill, 175, "skill updated by SKILL_LINES_CHANGED")
        _G.GetProfessionInfo = origGetProfessionInfo
    end)
end

function tests.RecipeFieldsSurviveRoundTrip(_, assert_eq)
    local db = { version = 1, characters = {} }
    -- Give one recipe a relativeDifficulty.
    local info = {
        [3001] = { recipeID = 3001, name = "Linen Belt", learned = true, relativeDifficulty = 2 },
        [3002] = { recipeID = 3002, name = "Bolt of Linen Cloth", learned = false },
        [3003] = { recipeID = 3003, name = "Simple Kilt", learned = true },
    }
    -- Store faction via UpdateSpells first.
    Scan.UpdateSpells(db, spellApi({ UnitFactionGroup = function() return "Alliance" end }))
    local api = recipeApiWithSchematic({ GetRecipeInfo = function(recipeID) return info[recipeID] end })
    Scan.UpdateProfessionRecipes(db, api)
    db = Skills.EnsureDB(Skills.EnsureDB(db))
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    local r1 = tailoring.recipes[1]
    assert_eq(r1.recipeID, 3001, "3001 survives round trip")
    assert_eq(r1.out, 10001, "out survives round trip")
    assert_eq(r1.diff, 2, "diff survives round trip")
    assert_eq(type(r1.r), "table", "r survives round trip")
    assert_eq(r1.r[1].id, 101, "first reagent id survives")
    assert_eq(r1.r[1].qty, 2, "first reagent qty survives")
    assert_eq(r1.r[2].id, 102, "second reagent id survives")
    assert_eq(r1.r[2].qty, 1, "second reagent qty survives")
    local r2 = tailoring.recipes[2]
    assert_eq(r2.learned, false, "3002 unlearned survives")
    assert_eq(r2.out, nil, "unlearned has no out")
    assert_eq(r2.diff, nil, "unlearned has no diff")
    local r3 = tailoring.recipes[3]
    assert_eq(r3.r[1].id, 103, "third reagent id survives")
    assert_eq(r3.r[1].qty, 3, "third reagent qty survives")
    assert_eq(tailoring.skillAtScan, 150, "skillAtScan survives round trip")
    assert_eq(db.characters["guid-mage"].faction, "Alliance", "faction survives round trip")
end

function tests.GarbageInRecipeFieldsDroppedByEnsureDB(_, assert_eq)
    local db = { characters = { ["guid-mage"] = {
        name = "Mehl",
        faction = 7,
        professions = { ["Tailoring"] = {
            skill = 150,
            skillAtScan = "yes",
            recipes = {
                { recipeID = 3001, name = "Linen Belt", learned = true,
                  out = "x", diff = 7, r = { { id = "str", qty = -1 } } },
                { recipeID = 3002, name = "Bolt of Linen Cloth", learned = true,
                  out = 0, diff = -1, r = { { id = 1, qty = 1.5 } } },
                { recipeID = 3003, name = "Simple Kilt", learned = true,
                  out = 10003, diff = 2, r = {} },
            },
        } },
    } } }
    Skills.EnsureDB(db)
    Skills.EnsureDB(db)
    local tailoring = db.characters["guid-mage"].professions["Tailoring"]
    local r1 = tailoring.recipes[1]
    assert_eq(r1.out, nil, "string out dropped")
    assert_eq(r1.diff, nil, "diff 7 dropped (out of 0..3 range)")
    assert_eq(r1.r, nil, "r with string id dropped entirely")
    local r2 = tailoring.recipes[2]
    assert_eq(r2.out, nil, "out 0 dropped (not > 0)")
    assert_eq(r2.diff, nil, "diff -1 dropped")
    assert_eq(r2.r, nil, "r with non-integer qty dropped entirely")
    local r3 = tailoring.recipes[3]
    assert_eq(r3.out, 10003, "valid out kept")
    assert_eq(r3.diff, 2, "valid diff kept")
    assert_eq(r3.r, nil, "empty r becomes nil")
    assert_eq(tailoring.skillAtScan, nil, "string skillAtScan dropped")
    assert_eq(db.characters["guid-mage"].faction, nil, "non-string faction dropped")
end

function tests.RealSchematicShapeParsesCorrectly(_, assert_eq)
    -- Proven real client shape: slot.quantityRequired, reagent has only itemID.
    local schematics = {
        [2963] = {
            outputItemID = 2996,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 2, reagents = { { itemID = 2589 } } },
            },
        },
    }
    local info = {
        [2963] = { recipeID = 2963, name = "Bolt of Linen Cloth", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 2963 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(#recipes, 1, "one recipe stored")
    assert_eq(recipes[1].out, 2996, "outputItemID stored")
    assert_eq(type(recipes[1].r), "table", "r is a table")
    assert_eq(#recipes[1].r, 1, "one reagent pair")
    assert_eq(recipes[1].r[1].id, 2589, "reagent id")
    assert_eq(recipes[1].r[1].qty, 2, "reagent quantity from slot")
end

function tests.ReagentLevelQuantityMatchingSlotIsAccepted(_, assert_eq)
    -- When the reagent carries quantityRequired equal to the slot value,
    -- the slot is still accepted.
    local schematics = {
        [8001] = {
            outputItemID = 80001,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 3,
                  reagents = { { itemID = 401, quantityRequired = 3 } } },
            },
        },
    }
    local info = {
        [8001] = { recipeID = 8001, name = "Matching Qty", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 8001 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(type(recipes[1].r), "table", "matching reagent qty is accepted")
    assert_eq(recipes[1].r[1].qty, 3, "quantity from slot")
end

function tests.ReagentLevelQuantityMismatchDropsR(_, assert_eq)
    -- A reagent-level quantityRequired that differs from the slot value
    -- is a conflict: no r for the whole recipe.
    local schematics = {
        [8002] = {
            outputItemID = 80002,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 2,
                  reagents = { { itemID = 402, quantityRequired = 3 } } },
            },
        },
    }
    local info = {
        [8002] = { recipeID = 8002, name = "Mismatch Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 8002 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(recipes[1].r, nil, "conflicting reagent qty drops r")
end

function tests.SlotWithoutQuantityRequiredDropsR(_, assert_eq)
    -- A basic slot with no quantityRequired gives no r, even if the
    -- reagent carries one.
    local schematics = {
        [8003] = {
            outputItemID = 80003,
            reagentSlotSchematics = {
                { reagentType = 1, reagents = { { itemID = 403, quantityRequired = 1 } } },
            },
        },
    }
    local info = {
        [8003] = { recipeID = 8003, name = "Missing Slot Qty", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 8003 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(recipes[1].r, nil, "no slot qty drops r")
end

function tests.NonIntegerSlotQuantityDropsR(_, assert_eq)
    -- A non-integer or zero slot quantity gives no r.
    local schematics = {
        [8004] = {
            outputItemID = 80004,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1.5,
                  reagents = { { itemID = 404 } } },
            },
        },
        [8005] = {
            outputItemID = 80005,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 0,
                  reagents = { { itemID = 405 } } },
            },
        },
    }
    local info = {
        [8004] = { recipeID = 8004, name = "Fraction Belt", learned = true },
        [8005] = { recipeID = 8005, name = "Zero Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 8004, 8005 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(recipes[1].r, nil, "fractional slot qty drops r")
    assert_eq(recipes[2].r, nil, "zero slot qty drops r")
end

function tests.InfiniteSlotQuantityGivesNoR(_, assert_eq)
    -- math.huge as slot quantityRequired must fail (not finite).
    local schematics = {
        [9001] = {
            outputItemID = 90001,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = math.huge, reagents = { { itemID = 501 } } },
            },
        },
    }
    local info = {
        [9001] = { recipeID = 9001, name = "Infinite Qty Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 9001 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(recipes[1].r, nil, "slot qty of math.huge gives no r")
end

function tests.InfiniteItemIDGivesNoR(_, assert_eq)
    -- math.huge as reagent itemID must fail (not finite).
    local schematics = {
        [9002] = {
            outputItemID = 90002,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1, reagents = { { itemID = math.huge } } },
            },
        },
    }
    local info = {
        [9002] = { recipeID = 9002, name = "Infinite Item Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 9002 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(recipes[1].r, nil, "itemID of math.huge gives no r")
end

function tests.SparseReagentTableGivesNoR(_, assert_eq)
    -- A reagents table with keys [1] and [3] fools the # operator into
    -- thinking there is only one entry; pairs must catch the extra key.
    local schematics = {
        [9003] = {
            outputItemID = 90003,
            reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1, reagents = {
                    [1] = { itemID = 601 },
                    [3] = { itemID = 602 },
                } },
            },
        },
    }
    local info = {
        [9003] = { recipeID = 9003, name = "Sparse Belt", learned = true },
    }
    local api = recipeApiWithSchematic({
        GetAllRecipeIDs = function() return { 9003 } end,
        GetRecipeInfo = function(recipeID) return info[recipeID] end,
        GetRecipeSchematic = function(recipeID) return schematics[recipeID] end,
    })
    local recipes = Scan.ReadRecipes(api)
    assert_eq(recipes[1].r, nil, "sparse reagent table gives no r")
end

function tests.ScanUpdateZoneSavesAZone(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({ GetRealZoneText = function() return "Ironforge" end })
    local record = Scan.UpdateZone(db, api)
    assert_eq(type(record), "table", "UpdateZone returns the record")
    assert_eq(record.zone, "Ironforge", "zone saved")
end

function tests.ScanUpdateZoneKeepsTheSavedZoneWithEmptyString(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({ GetRealZoneText = function() return "Ironforge" end })
    Scan.UpdateZone(db, api)
    local record = db.characters["guid-mage"]
    assert_eq(record.zone, "Ironforge", "zone saved in setup")
    local api2 = identityApi({ GetRealZoneText = function() return "" end })
    Scan.UpdateZone(db, api2)
    assert_eq(record.zone, "Ironforge", "empty string leaves the saved zone unchanged")
end

function tests.ScanUpdateZoneKeepsTheSavedZoneWithNilApiAnswer(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({ GetRealZoneText = function() return "Ironforge" end })
    Scan.UpdateZone(db, api)
    local api2 = identityApi({ GetRealZoneText = function() return nil end })
    Scan.UpdateZone(db, api2)
    assert_eq(db.characters["guid-mage"].zone, "Ironforge", "nil answer leaves the saved zone unchanged")
end

function tests.ScanUpdateZoneKeepsTheSavedZoneWithNumberAnswer(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({ GetRealZoneText = function() return "Ironforge" end })
    Scan.UpdateZone(db, api)
    local api2 = identityApi({ GetRealZoneText = function() return 5 end })
    Scan.UpdateZone(db, api2)
    assert_eq(db.characters["guid-mage"].zone, "Ironforge", "a number answer leaves the saved zone unchanged")
end

function tests.ScanUpdateZoneWithoutGetRealZoneTextDoesNotError(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({ GetRealZoneText = function() return "Ironforge" end })
    Scan.UpdateZone(db, api)
    local record = db.characters["guid-mage"]
    assert_eq(record.zone, "Ironforge", "zone saved in setup")
    local api2 = identityApi({})
    api2.GetRealZoneText = nil
    local result = Scan.UpdateZone(db, api2)
    assert_eq(result.zone, "Ironforge", "missing GetRealZoneText keeps the saved zone")
end

function tests.ScanUpdateZoneWithNoGetRealZoneTextReturnsRecord(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({})
    api.GetRealZoneText = nil
    local result = Scan.UpdateZone(db, api)
    assert_eq(type(result), "table", "returns the record even without GetRealZoneText")
end

function tests.ScanUpdateSpellsSavesZone(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = spellApi({ GetRealZoneText = function() return "Ironforge" end })
    Scan.UpdateSpells(db, api)
    local record = db.characters["guid-mage"]
    assert_eq(record.zone, "Ironforge", "UpdateSpells saves the zone")
    assert_eq(#record.spells, 3, "spells saved too")
end

function tests.ScanUpdateSpellsKeepsZoneOnEmptyString(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = spellApi({ GetRealZoneText = function() return "Ironforge" end })
    Scan.UpdateSpells(db, api)
    local record = db.characters["guid-mage"]
    assert_eq(record.zone, "Ironforge", "zone saved in setup")
    local api2 = spellApi({ GetRealZoneText = function() return "" end })
    Scan.UpdateSpells(db, api2)
    assert_eq(record.zone, "Ironforge", "empty string leaves the saved zone unchanged")
end

function tests.ScanRegistrationIncludesZoneChangedNewArea(ns, assert_eq)
    local registered = {}
    for _, event in ipairs(frameCalls.events) do
        registered[event] = true
    end
    assert_eq(registered.ZONE_CHANGED_NEW_AREA, true, "ZONE_CHANGED_NEW_AREA registered")
end

function tests.EnsureDBKeepsStringZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-mage"] = {
                name = "Mehl",
                zone = "Ironforge",
            },
        },
    }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].zone, "Ironforge", "string zone kept")
end

function tests.EnsureDBDropsNumberZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-mage"] = {
                name = "Mehl",
                zone = 5,
            },
        },
    }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].zone, nil, "number zone dropped")
end

function tests.EnsureDBDropsEmptyStringZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-mage"] = {
                name = "Mehl",
                zone = "",
            },
        },
    }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].zone, nil, "empty string zone dropped")
end

function tests.EnsureDBDropsBooleanZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-mage"] = {
                name = "Mehl",
                zone = true,
            },
        },
    }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].zone, nil, "boolean zone dropped")
end

function tests.EnsureDBDropsTableZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-mage"] = {
                name = "Mehl",
                zone = {},
            },
        },
    }
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].zone, nil, "table zone dropped")
end

-- Pets: the pet that is out, its spell book and what it can be taught.
local PET_BOOK = {
    { spellID = 16827, name = "Claw", subName = "Rank 2", iconID = 1 },
    { name = "Attack" },
    { spellID = 2649, name = "Growl", subName = "", iconID = 2 },
}

local function petApi(overrides)
    return applyOverrides(identityApi({
        UnitExists = function(unit) return unit == "pet" end,
        UnitName = function() return "Tank" end,
        UnitCreatureFamily = function() return "Boar", 5 end,
        UnitLevel = function(unit) return unit == "pet" and 27 or 28 end,
        GetPetTrainingPoints = function() return 54, 40 end,
        GetPetLoyalty = function() return "Submissive" end,
        HasPetSpells = function() return #PET_BOOK, "PET" end,
        SpellBookSpellBank = { Player = 0, Pet = 1 },
        GetSpellBookItemInfo = function(slot, bank) return bank == 1 and PET_BOOK[slot] or nil end,
    }), overrides)
end

local function petDB(class)
    return { characters = { ["guid-mage"] = { class = class, level = 28 } } }
end

local function beastTraining(overrides)
    local services = {
        { "Bite", "available", 3, 16, "Rank 3" },
        { "Claw", "used", 1, 8, "Rank 2" },
        { "Cower", "available", 4, 15, "Rank 2" },
        { "Dash", "unavailable", 5, 30, "Rank 1" },
    }
    local costs = { 10, 4, 15, 15 }
    return petApi(applyOverrides({
        GetTrainerType = function() return 3 end,
        GetNumTrainerServices = function() return #services end,
        GetTrainerServiceInfo = function(index) return unpack(services[index]) end,
        GetTrainerServiceCost = function(index) return costs[index] end,
    }, overrides))
end

local function groupNames(groups)
    local text = {}
    for index = 1, #groups do
        local names = {}
        for _, service in ipairs(groups[index].services) do
            names[#names + 1] = service.name
        end
        text[index] = groups[index].key .. "=" .. table.concat(names, ",")
    end
    return table.concat(text, " ")
end

function tests.UpdatePetRecordsAHunterPet(_, assert_eq)
    local db = petDB("HUNTER")
    local pet = Scan.UpdatePet(db, petApi()).pets["Boar|Tank"]
    assert_eq(pet.level, 27, "the pet's own level")
    assert_eq(pet.loyalty, "Submissive", "loyalty")
    assert_eq(pet.points.total - pet.points.used, 14, "points left")
    assert_eq(#pet.abilities, 2, "commands are skipped")
    assert_eq(pet.abilities[1].rank, "Rank 2", "rank")
    assert_eq(pet.abilities[2].rank, nil, "an empty rank is missing")
    assert_eq(pet.seen, 500, "seen")
end

function tests.UpdatePetRecordsAMinionWithoutPoints(_, assert_eq)
    local pet = Scan.UpdatePet(petDB("WARLOCK"), petApi()).pets["Boar|Tank"]
    assert_eq(pet.points, nil, "no training points")
    assert_eq(pet.loyalty, nil, "no loyalty")
end

function tests.UpdatePetIgnoresOtherClassesAndNoPet(_, assert_eq)
    assert_eq(Scan.UpdatePet(petDB("MAGE"), petApi()).pets, nil, "mage")
    local none = petApi({ UnitExists = function() return false end })
    assert_eq(Scan.UpdatePet(petDB("HUNTER"), none).pets, nil, "no pet out")
end

function tests.AWarlockKeepsOneMinionOfEachFamily(_, assert_eq)
    local function saved(class)
        local db = petDB(class)
        Scan.UpdatePet(db, petApi({ UnitName = function() return "Old" end }))
        Scan.UpdatePet(db, petApi({ UnitCreatureFamily = function() return "Imp" end }))
        return Scan.UpdatePet(db, petApi()).pets
    end
    local minions = saved("WARLOCK")
    assert_eq(minions["Boar|Old"], nil, "the older minion of the same family is dropped")
    assert_eq(minions["Boar|Tank"].name, "Tank", "the one that is out is kept")
    assert_eq(minions["Imp|Tank"].family, "Imp", "another family is kept")
    assert_eq(saved("HUNTER")["Boar|Old"].name, "Old", "a hunter may keep two of a family")
end

function tests.UpdatePetWaitsForThePetsName(_, assert_eq)
    local saved = _G.UNKNOWNOBJECT
    _G.UNKNOWNOBJECT = "Unknown"
    local record = Scan.UpdatePet(petDB("WARLOCK"), petApi({
        UnitName = function() return "Unknown" end,
    }))
    _G.UNKNOWNOBJECT = saved
    assert_eq(record.pets, nil, "a pet whose name has not loaded is not saved")
end

function tests.UpdatePetKeepsAbilitiesWhenTheBookIsNotReady(_, assert_eq)
    local db = petDB("HUNTER")
    Scan.UpdatePet(db, petApi())
    local record = Scan.UpdatePet(db, petApi({ HasPetSpells = function() end }))
    assert_eq(#record.pets["Boar|Tank"].abilities, 2, "no pet spells reported")
    record = Scan.UpdatePet(db, petApi({ GetSpellBookItemInfo = function() end }))
    assert_eq(#record.pets["Boar|Tank"].abilities, 2, "half filled book")
end

function tests.UpdatePetTrainerKeepsTheClassTrainer(_, assert_eq)
    local db = petDB("HUNTER")
    Scan.UpdateTrainer(db, trainerApi())
    local api = beastTraining()
    local record = Scan.UpdateTrainer(db, api)
    Scan.UpdatePetTrainer(db, api)
    assert_eq(#record.trainer.services, #TRAINER_SERVICES, "class list kept")
    assert_eq(#record.petTrainer.services, 4, "pet list saved")
    assert_eq(record.petTrainer.pet, "Boar|Tank", "for the pet that is out")
    Scan.UpdatePetTrainer(db, beastTraining({ GetNumTrainerServices = function() return 0 end }))
    assert_eq(#record.petTrainer.services, 4, "an empty read keeps it")
end

function tests.APetTrainerNpcKeepsTheClassTrainer(_, assert_eq)
    local db = petDB("HUNTER")
    Scan.UpdateTrainer(db, trainerApi({
        GetSpellName = function(id) return id == 5149 and "Beast Training" or nil end,
        GetTrainerServiceSkillLine = function() return "Marksmanship" end,
    }))
    local record = Scan.UpdateTrainer(db, trainerApi({
        time = function() return 3000 end,
        GetNumTrainerServices = function() return 1 end,
        GetSpellName = function(id) return id == 5149 and "Beast Training" or nil end,
        GetTrainerServiceSkillLine = function() return "Beast Training" end,
    }))
    assert_eq(record.trainer.seen, 1000, "the pet trainer does not move the stamp")
    assert_eq(#record.trainer.services, #TRAINER_SERVICES, "nor replace the class list")
end

-- A pet trainer NPC answers like a class trainer but its skill line is
-- Beast Training; its list is the hunter's pet skills, priced in copper.
local function petTrainerApi(overrides)
    return trainerApi(applyOverrides({
        GetSpellName = function(id) return id == 5149 and "Beast Training" or nil end,
        GetTrainerServiceSkillLine = function() return "Beast Training" end,
    }, overrides))
end

-- The trainer window's check boxes: which kinds the fake window lists.
local function filteredTrainerApi(shown, overrides)
    local indexes = {}
    for index, service in ipairs(TRAINER_SERVICES) do
        if shown[service.category] then
            indexes[#indexes + 1] = index
        end
    end
    return trainerApi(applyOverrides({
        GetTrainerServiceTypeFilter = function(kind) return shown[kind] end,
        GetNumTrainerServices = function() return #indexes end,
        GetTrainerServiceInfo = function(position)
            local service = TRAINER_SERVICES[indexes[position]]
            if service then
                return service.name, service.category, service.icon, service.level,
                    service.subText, "Frost"
            end
        end,
        GetTrainerServiceCost = function(position)
            local service = TRAINER_SERVICES[indexes[position]]
            return service and service.cost or nil
        end,
    }, overrides))
end

function tests.APetTrainerNpcSavesPetSkills(_, assert_eq)
    local db = petDB("HUNTER")
    local api = petTrainerApi({ time = function() return 3000 end })
    Scan.UpdateTrainer(db, api)
    Scan.UpdatePetSkills(db, api)
    local record = db.characters["guid-mage"]
    assert_eq(record.petSkills.seen, 3000, "the pet trainer's visit is stamped")
    assert_eq(record.petSkills.services[1].name, "Polymorph", "the list is saved")
    assert_eq(record.petSkills.services[1].cost, 4200, "with its copper cost")
    assert_eq(record.trainer.seen, nil, "the class list is untouched")
    -- A plain class trainer saves no pet skills.
    local classTrainer = Scan.UpdatePetSkills(petDB("HUNTER"), trainerApi())
    assert_eq(classTrainer.petSkills, nil, "a class trainer saves no pet skills")
end

function tests.PetSkillGroupsJudgeByTheHuntersLevel(_, assert_eq)
    local record = { class = "HUNTER", level = 28,
        petSkills = { seen = 5, services = {
            -- The Beast Training list has Claw Rank 4: the exact rank,
            -- so it is known.
            { name = "Claw", subText = "Rank 4", level = 24, cost = 100 },
            -- Rank 3 there does not make rank 4 known, nor rank 3 rank 2.
            { name = "Growl", subText = "Rank 4", level = 24, cost = 1600 },
            { name = "Bite", subText = "Rank 2", level = 20, cost = 800 },
            -- A higher rank learned does not make this rank known.
            { name = "Screech", subText = "Rank 2", level = 30, cost = 600 },
            { name = "Cower", subText = "Rank 1", level = 40, cost = 100 },
        } },
        petTrainer = { seen = 4, pet = "Boar|Tank", services = {
            { name = "Claw", subText = "Rank 4", category = "used" },
            { name = "Growl", subText = "Rank 3", category = "used" },
            { name = "Bite", subText = "Rank 3", category = "used" },
            { name = "Screech", subText = "Rank 4", category = "used" },
        } } }
    local groups = Skills.PetSkillGroups(record)
    assert_eq(groupNames(groups),
        "now=Bite,Growl next=Screech later=Cower known=Claw", "groups")
    assert_eq(groups[1].points, nil, "costs are copper, not points")
    assert_eq(groups[1].cost, 2400, "the copper total")
    -- A non-hunter and a hunter without a visit have nothing.
    assert_eq(groupNames(Skills.PetSkillGroups({ class = "MAGE", level = 28,
        petSkills = record.petSkills })), "now= next= later= known=", "not a hunter")
    assert_eq(groupNames(Skills.PetSkillGroups({ class = "HUNTER", level = 28 })),
        "now= next= later= known=", "no visit yet")
end

function tests.EnsureDBKeepsGoodPetSkillsAndDropsBroken(_, assert_eq)
    local db = { characters = {
        good = { class = "HUNTER", petSkills = { seen = 5, services = {
            { name = "Growl", subText = "Rank 4", category = "available",
                level = 30, cost = 1600 } } } },
        noSeen = { petSkills = { services = { { name = "Growl" } } } },
        empty = { petSkills = { seen = 5, services = {} } },
        junk = { petSkills = { seen = 5, services = {
            { name = 7 }, { name = "Growl", cost = "x", level = {} } } } },
    } }
    db = Skills.EnsureDB(db)
    local good = db.characters.good.petSkills
    assert_eq(good.seen, 5, "a good list survives the load")
    assert_eq(good.services[1].cost, 1600, "with its cost")
    assert_eq(db.characters.noSeen.petSkills, nil, "no visit stamp, no list")
    assert_eq(db.characters.empty.petSkills, nil, "an empty list is no list")
    assert_eq(#db.characters.junk.petSkills.services, 1, "junk services drop")
    assert_eq(db.characters.junk.petSkills.services[1].cost, nil, "a bad cost drops")
end

function tests.TheTrainerFilterKeepsTheRowsItHides(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateTrainer(db, trainerApi())
    local record = db.characters["guid-mage"]
    assert_eq(#record.trainer.services, 3, "everything saved with no filter")
    -- "Used" unticked: the window lists the other two, and the hidden
    -- saved row stays.
    Scan.UpdateTrainer(db, filteredTrainerApi(
        { available = true, unavailable = true }))
    assert_eq(#record.trainer.services, 3, "the hidden used row stays")
    assert_eq(record.trainer.services[3].name, "Blink", "at the saved place")
    -- Nothing hidden: an absent saved row is dropped.
    Scan.UpdateTrainer(db, trainerApi({
        GetTrainerServiceTypeFilter = function() return true end,
        GetNumTrainerServices = function() return 2 end,
    }))
    assert_eq(#record.trainer.services, 2, "nothing hidden, nothing kept")
    -- An available row absent while "used" is hidden has moved on to the
    -- hidden kind: a copy without a category is kept.
    local saved = record.trainer.services
    Scan.UpdateTrainer(db, trainerApi({
        GetTrainerServiceTypeFilter = function(kind) return kind ~= "used" end,
        GetNumTrainerServices = function() return 1 end,
        GetTrainerServiceInfo = function()
            -- Frostbolt only: Polymorph has moved on, Blink is hidden.
            local service = TRAINER_SERVICES[2]
            return service.name, service.category, service.icon, service.level,
                service.subText, "Frost"
        end,
        GetTrainerServiceCost = function() return 9100 end,
    }))
    assert_eq(#record.trainer.services, 2, "the moved-on row is kept")
    assert_eq(record.trainer.services[2].name, "Polymorph", "after the fresh list")
    assert_eq(record.trainer.services[2].category, nil, "its kind is no longer known")
    assert_eq(saved[1].category, "available", "the saved row was not mutated")
    -- A row whose rank had not loaded is not duplicated once it has.
    local db2 = { version = 1, characters = {} }
    Scan.UpdateTrainer(db2, trainerApi({
        GetTrainerServiceInfo = function(index)
            local service = TRAINER_SERVICES[index]
            if service then
                return service.name, service.category, service.icon, service.level,
                    nil, "Frost"
            end
        end,
    }))
    local record2 = db2.characters["guid-mage"]
    assert_eq(record2.trainer.services[1].subText, nil, "the rank was not loaded")
    Scan.UpdateTrainer(db2, filteredTrainerApi(
        { available = true, unavailable = true }))
    assert_eq(#record2.trainer.services, 3, "no duplicate row once the rank loads")
    assert_eq(record2.trainer.services[1].subText, "Rank 2", "the fresh row wins")
end

-- Rank text loads late, so rows are told apart by the level they need.
function tests.TheTrainerFilterTellsRanksApartWithoutRankText(_, assert_eq)
    local rows
    local api = trainerApi({
        GetTrainerServiceTypeFilter = function(kind) return kind ~= "used" end,
        GetNumTrainerServices = function() return #rows end,
        GetTrainerServiceInfo = function(index) return unpack(rows[index]) end,
        GetTrainerServiceCost = function() return 5 end,
    })
    local db = { version = 1, characters = { ["guid-mage"] = { trainer = { services = {
        { name = "Claw", category = "used", level = 8 },
        { name = "Bite", subText = "Rank 1", category = "available", level = 1 },
    } } } } }
    rows = { { "Claw", "available", 3, 16, "Rank 3" }, { "Bite", "available", 4, 1, "" } }
    local services = Scan.UpdateTrainer(db, api).trainer.services
    assert_eq(#services, 3, "the hidden rank stays and no row is doubled")
    assert_eq(services[3].name .. services[3].level, "Claw8", "the hidden rank, whose text never loaded")
    rows[2][5] = "Rank 1"
    services = Scan.UpdateTrainer(db, api).trainer.services
    assert_eq(#services, 3, "still one row a rank once the text loads")
    assert_eq(services[2].subText, "Rank 1", "with its rank")
end

function tests.TheTrainerFilterKeepsARowThatTurnedUnavailable(_, assert_eq)
    local db = { version = 1, characters = { ["guid-mage"] = { trainer = { services = {
        { name = "Claw", subText = "Rank 3", category = "available", level = 16 },
        { name = "Blink", subText = "Rank 1", category = "used", level = 20 },
    } } } } }
    local services = Scan.UpdateTrainer(db, trainerApi({
        GetTrainerServiceTypeFilter = function(kind) return kind ~= "unavailable" end,
        GetNumTrainerServices = function() return 1 end,
    })).trainer.services
    assert_eq(#services, 2, "a used row that is gone is dropped")
    assert_eq(services[2].name, "Claw", "the other may be hidden now")
    assert_eq(services[2].category, nil, "its kind is no longer known")
end

function tests.PetSkillsMergeUnderTheFilterToo(_, assert_eq)
    local db = petDB("HUNTER")
    Scan.UpdatePetSkills(db, petTrainerApi())
    local record = db.characters["guid-mage"]
    assert_eq(#record.petSkills.services, 3, "the whole list saved")
    Scan.UpdatePetSkills(db, petTrainerApi({
        time = function() return 2000 end,
        GetTrainerServiceTypeFilter = function(kind) return kind ~= "used" end,
        GetNumTrainerServices = function() return 2 end,
    }))
    assert_eq(#record.petSkills.services, 3, "the hidden used row stays")
    assert_eq(record.petSkills.seen, 2000, "the new visit is stamped")
end

function tests.AnotherPetsBeastTrainingRowsAreNotMerged(_, assert_eq)
    local db = petDB("HUNTER")
    Scan.UpdatePet(db, beastTraining())
    Scan.UpdatePetTrainer(db, beastTraining())
    local record = db.characters["guid-mage"]
    assert_eq(#record.petTrainer.services, 4, "the first pet's list saved")
    -- Another pet is out, and the window's filter hides "used".
    local otherPet = beastTraining({ UnitName = function() return "Other" end })
    Scan.UpdatePet(db, otherPet)
    Scan.UpdatePetTrainer(db, beastTraining({
        UnitName = function() return "Other" end,
        GetTrainerServiceTypeFilter = function(kind) return kind ~= "used" end,
        GetNumTrainerServices = function() return 3 end,
    }))
    assert_eq(record.petTrainer.pet, "Boar|Other", "the other pet's visit")
    assert_eq(#record.petTrainer.services, 3, "the first pet's rows are not merged")
    assert_eq(record.petTrainer.services[1].name, "Bite", "only the fresh list")
end

function tests.UpdatePetTrainerIgnoresAClassTrainer(_, assert_eq)
    local record = Scan.UpdatePetTrainer(petDB("HUNTER"), trainerApi())
    assert_eq(record.petTrainer, nil, "not a pet trainer")
end

function tests.PetTrainingGroupsByThePetNotTheHunter(_, assert_eq)
    local db = petDB("HUNTER")
    db.characters["guid-mage"].pets = { ["Cat|Other"] = {
        name = "Other", family = "Cat", level = 60, seen = 9,
        abilities = { { spellID = 1, name = "Bite", rank = "Rank 8" } },
    } }
    Scan.UpdatePet(db, beastTraining())
    local record = Scan.UpdatePetTrainer(db, beastTraining())
    local groups = Skills.PetTraining(record)
    assert_eq(groupNames(groups), "now=Bite next=Cower,Dash later= known=Claw" , "groups")
    assert_eq(groups[1].points, true, "costs are points")
    assert_eq(groups[1].cost, 10, "point total")
    assert_eq(groupNames(Skills.PetTraining(record, "dash")), "now= next=Dash later= known=", "search")
end

local function grimoireApi(overrides)
    local items = {
        { name = "Grimoire of Firebolt (Rank 2)", texture = 1, price = 100 },
        { name = "Grimoire of Sacrifice (Rank 1)", texture = 2, price = 900 },
        { name = "Grimoire of Blood Pact", texture = 3, price = 50 },
        { name = "Soul Shard Bag", texture = 4, price = 5 },
    }
    local levels = { 8, 60, 4, 1 }
    return identityApi(applyOverrides({
        GetMerchantNumItems = function() return #items end,
        GetMerchantFrameItemInfo = function(index) return items[index] end,
        GetMerchantItemLink = function(index) return index end,
        GetItemInfo = function(index) return "name", "link", 1, 99, levels[index] end,
    }, overrides))
end

function tests.UpdateGrimoiresReadsADemonTrainer(_, assert_eq)
    local db = petDB("WARLOCK")
    local items = Scan.UpdateGrimoires(db, grimoireApi()).grimoires.items
    assert_eq(#items, 3, "only grimoires")
    assert_eq(items[1].name, "Firebolt", "ability")
    assert_eq(items[1].rank, 2, "rank")
    assert_eq(items[1].level, 8, "required level, not item level")
    assert_eq(items[3].rank, nil, "no rank")
    local record = Scan.UpdateGrimoires(db, grimoireApi({ GetMerchantNumItems = function() return 0 end }))
    assert_eq(#record.grimoires.items, 3, "another vendor changes nothing")
    Scan.UpdateGrimoires(db, grimoireApi({ GetMerchantFrameItemInfo = function(index)
        return index == 1 and { name = "Grimoire of Firebolt (Rank 2)" } or nil
    end }))
    assert_eq(#record.grimoires.items, 3, "a half filled vendor list changes nothing")
    assert_eq(Scan.UpdateGrimoires(petDB("MAGE"), grimoireApi()).grimoires, nil, "warlocks only")
end

-- An unreadable GetItemInfo must not erase the levels a good read
-- stored, and a never-seen rank read with no item info stores level nil.
function tests.UnreadableItemInfoKeepsGrimoireLevels(_, assert_eq)
    local db = petDB("WARLOCK")
    Scan.UpdateGrimoires(db, grimoireApi())
    local record = Scan.UpdateGrimoires(db, grimoireApi({
        GetItemInfo = function() return nil end,
    }))
    local items = record.grimoires.items
    assert_eq(items[1].name, "Firebolt", "the rank 2 grimoire stays")
    assert_eq(items[1].rank, 2, "its rank stays too")
    assert_eq(items[1].level, 8, "Firebolt keeps level 8")
    assert_eq(items[2].name, "Sacrifice", "the rank 1 grimoire stays")
    assert_eq(items[2].level, 60, "Sacrifice keeps level 60")

    local third = Scan.UpdateGrimoires(db, grimoireApi({
        GetMerchantNumItems = function() return 1 end,
        GetMerchantFrameItemInfo = function()
            return { name = "Grimoire of Firebolt (Rank 3)", texture = 1,
                price = 100 }
        end,
        GetItemInfo = function() return nil end,
    }))
    local refreshed = third.grimoires.items
    assert_eq(refreshed[1].name, "Firebolt", "the never-seen rank is stored")
    assert_eq(refreshed[1].rank, 3, "the rank 3 grimoire is stored")
    assert_eq(refreshed[1].level, nil, "an unreadable level stores nil")
end

function tests.UpdateGrimoiresReadsTheOlderVendorCall(_, assert_eq)
    local record = Scan.UpdateGrimoires(petDB("WARLOCK"), identityApi({
        GetMerchantNumItems = function() return 1 end,
        GetMerchantItemInfo = function() return "Grimoire of Firebolt (Rank 2)", 7, 100 end,
    }))
    assert_eq(record.grimoires.items[1].cost, 100, "price")
    assert_eq(record.grimoires.items[1].icon, 7, "icon")
end

function tests.PetTrainingGroupsGrimoires(_, assert_eq)
    local db = petDB("WARLOCK")
    local record = Scan.UpdateGrimoires(db, grimoireApi())
    record.pets = { ["Imp|Zik"] = { name = "Zik", family = "Imp", seen = 1,
        abilities = { { spellID = 1, name = "Firebolt", rank = "Rank 2" } } } }
    local groups = Skills.PetTraining(record)
    assert_eq(groupNames(groups), "now=Blood Pact next= later=Sacrifice known=Firebolt", "groups")
    assert_eq(groups[1].points, false, "costs are copper")
end

function tests.EnsureDBKeepsPetsAndDropsDamage(_, assert_eq)
    local db = petDB("HUNTER")
    Scan.UpdatePet(db, beastTraining())
    local record = Scan.UpdatePetTrainer(db, beastTraining())
    record.pets["bad"] = { name = "x" }
    record.pets["Cat|Odd"] = { name = "Odd", family = "Cat", level = "x", points = { total = 1 }, seen = "x" }
    Skills.EnsureDB(db)
    assert_eq(record.pets["Boar|Tank"].points.used, 40, "pet kept")
    assert_eq(record.petTrainer.services[1].name, "Bite", "training kept")
    assert_eq(record.pets["bad"], nil, "no family")
    assert_eq(record.pets["Cat|Odd"].level, nil, "bad level")
    assert_eq(record.pets["Cat|Odd"].points, nil, "bad points")
    assert_eq(Skills.Pets(record)[1].name, "Tank", "latest first")
    local old = { characters = { old = { class = "MAGE" } } }
    Skills.EnsureDB(old)
    assert_eq(old.characters.old.pets, nil, "an old save gains nothing")
end

-- A complete spell read that gets no last name must not erase the saved
-- one while the first name is unchanged; only a rename drops it. The
-- first read of every case returns ("Mehl", "Oa").
function tests.RescanWithoutSurnameKeepsSavedSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    assert_eq(record.surname, "Oa", "surname stored on the first read")
    Scan.UpdateSpells(db, spellApi({ UnitName = function() return "Mehl", nil end }))
    assert_eq(record.surname, "Oa", "a nil surname keeps the saved one")
end

function tests.RescanWithEmptySurnameKeepsSavedSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    assert_eq(record.surname, "Oa", "surname stored on the first read")
    Scan.UpdateSpells(db, spellApi({ UnitName = function() return "Mehl", "" end }))
    assert_eq(record.surname, "Oa", "an empty surname keeps the saved one")
end

function tests.RescanWithNewSurnameStoresIt(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    Scan.UpdateSpells(db, spellApi({ UnitName = function() return "Mehl", "Om" end }))
    assert_eq(record.surname, "Om", "a non-empty surname replaces the old one")
end

function tests.RescanWithAnotherFirstNameDropsSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    Scan.UpdateSpells(db, spellApi({ UnitName = function() return "Ash", nil end }))
    assert_eq(record.name, "Ash", "the renamed first name is stored")
    assert_eq(record.surname, nil, "a renamed character loses the saved surname")
end

function tests.RescanWithAnotherFirstNameAndEmptySurnameDropsSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateSpells(db, spellApi())
    local record = db.characters["guid-mage"]
    Scan.UpdateSpells(db, spellApi({ UnitName = function() return "Ash", "" end }))
    assert_eq(record.name, "Ash", "the renamed first name is stored")
    assert_eq(record.surname, nil, "a renamed character loses the saved surname")
end

return tests
