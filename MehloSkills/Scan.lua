local _, ns = ...

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "MehloSkills"

-- The player's spell book bank; Enum carries the value on this client,
-- with 0 as the literal it names.
local SPELL_BANK = (_G.Enum and _G.Enum.SpellBookSpellBank
    and _G.Enum.SpellBookSpellBank.Player) or 0

-- Every spell the character knows, read straight through the spell
-- book: guild and off-spec skill lines are skipped, everything else
-- that resolves to a spell id is kept in book order.
function Scan.ReadSpells(api)
    local spells = {}
    if not (api.GetNumSpellBookSkillLines and api.GetSpellBookSkillLineInfo
        and api.GetSpellBookItemInfo) then
        return spells
    end
    local bank = (api.SpellBookSpellBank and api.SpellBookSpellBank.Player) or SPELL_BANK
    local lines = api.GetNumSpellBookSkillLines() or 0
    for lineIndex = 1, lines do
        local lineInfo = api.GetSpellBookSkillLineInfo(lineIndex)
        if type(lineInfo) == "table" and lineInfo.isGuild ~= true
            and lineInfo.offSpecID == nil then
            local first = (lineInfo.itemIndexOffset or 0) + 1
            local last = first + (lineInfo.numSpellBookItems or 0) - 1
            for slot = first, last do
                local info = api.GetSpellBookItemInfo(slot, bank)
                if type(info) == "table" and type(info.spellID) == "number" then
                    spells[#spells + 1] = {
                        spellID = info.spellID,
                        name = info.name,
                    }
                end
            end
        end
    end
    return spells
end

-- The trainer's list, one entry per service with its rank, category,
-- required level and copper cost. Only meaningful while the trainer
-- window is open; the event wiring decides when that is.
function Scan.ReadTrainer(api)
    local services = {}
    if not api.GetNumTrainerServices then
        return services
    end
    local count = api.GetNumTrainerServices() or 0
    for index = 1, count do
        local name, subText, category
        if api.GetTrainerServiceInfo then
            name, subText, category = api.GetTrainerServiceInfo(index)
        end
        if name then
            services[#services + 1] = {
                name = name,
                subText = subText,
                category = category,
                level = api.GetTrainerServiceLevelReq
                    and api.GetTrainerServiceLevelReq(index) or nil,
                cost = api.GetTrainerServiceCost
                    and api.GetTrainerServiceCost(index) or nil,
            }
        end
    end
    return services
end

-- The profession indexes the character has, from GetProfessions' five
-- return values, blanks skipped.
local function professionIndexes(api)
    local indexes = {}
    if not (api.GetProfessions and api.GetProfessionInfo) then
        return indexes
    end
    local first, second, archaeology, fishing, cooking = api.GetProfessions()
    local candidates = { first, second, archaeology, fishing, cooking }
    for slot = 1, 5 do
        if candidates[slot] then
            indexes[#indexes + 1] = candidates[slot]
        end
    end
    return indexes
end

-- One entry per profession the character has, with the skill line id
-- so a trade skill window can be matched to its profession.
function Scan.ReadProfessionSkills(api)
    local skills = {}
    for _, index in ipairs(professionIndexes(api)) do
        local name, _, skillLevel, maxSkillLevel, _, _, skillLine
            = api.GetProfessionInfo(index)
        if name then
            skills[#skills + 1] = {
                name = name,
                skill = skillLevel,
                max = maxSkillLevel,
                skillLine = skillLine,
            }
        end
    end
    return skills
end

-- The skill level for the profession a trade skill window belongs to,
-- matched by skill line so the saved entry carries current numbers.
local function skillForLine(api, skillLine)
    if type(skillLine) ~= "number" then
        return nil, nil
    end
    for _, entry in ipairs(Scan.ReadProfessionSkills(api)) do
        if entry.skillLine == skillLine then
            return entry.skill, entry.max
        end
    end
    return nil, nil
end

-- The open profession window's recipes, one entry per recipe id with
-- its learned flag. An empty or malformed read returns an empty list
-- so the caller can keep what it saved.
function Scan.ReadRecipes(api)
    local recipes = {}
    if not (api.GetAllRecipeIDs and api.GetRecipeInfo) then
        return recipes
    end
    local ids = api.GetAllRecipeIDs()
    if type(ids) ~= "table" then
        return recipes
    end
    for _, recipeID in ipairs(ids) do
        local info = api.GetRecipeInfo(recipeID)
        if type(info) == "table" and type(info.recipeID) == "number" then
            recipes[#recipes + 1] = {
                recipeID = info.recipeID,
                name = info.name,
                learned = info.learned == true,
            }
        end
    end
    return recipes
end

local function ensureRecord(db, guid)
    if type(db) ~= "table" or type(guid) ~= "string" then
        return nil
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    local record = db.characters[guid]
    if type(record) ~= "table" then
        record = {
            lastSeen = 0,
            spells = {},
            trainer = {},
            professions = {},
        }
        db.characters[guid] = record
    end
    if type(record.spells) ~= "table" then
        record.spells = {}
    end
    if type(record.trainer) ~= "table" then
        record.trainer = {}
    end
    if type(record.professions) ~= "table" then
        record.professions = {}
    end
    return record
end

-- Identity and the full spell list. A spell book that reports no
-- spells keeps the saved list, the same rule MehloBags applies: an
-- empty read means the book was not ready, not that it was emptied.
function Scan.UpdateSpells(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local spells = Scan.ReadSpells(api)
    if #spells == 0 then
        return record
    end
    local name, surname, classToken, level
    if api.UnitName then
        name, surname = api.UnitName("player")
    end
    if api.UnitClass then
        local _, token = api.UnitClass("player")
        classToken = token
    end
    if api.UnitLevel then
        level = api.UnitLevel("player")
    end
    record.name = name
    record.surname = surname
    record.class = classToken
    if type(level) == "number" then
        record.level = level
    end
    record.lastSeen = api.time and api.time() or 0
    record.spells = spells
    return record
end

-- A trainer visit: the full service list stamped with the time it was
-- read. An empty list keeps the saved one, since the trainer's count
-- is not useful until the window has finished filling.
function Scan.UpdateTrainer(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local services = Scan.ReadTrainer(api)
    if #services == 0 then
        return record
    end
    record.trainer = {
        seen = api.time and api.time() or 0,
        services = services,
    }
    return record
end

-- Skill levels from GetProfessions, on login. Professions that report
-- nothing are left as saved; a read with no professions at all means
-- the client was not ready and changes nothing.
function Scan.UpdateProfessionSkills(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local skills = Scan.ReadProfessionSkills(api)
    for _, entry in ipairs(skills) do
        local profession = record.professions[entry.name]
        if type(profession) ~= "table" then
            profession = {}
            record.professions[entry.name] = profession
        end
        profession.skill = entry.skill
        profession.max = entry.max
    end
    return record
end

-- The profession window is open: the base profession names the entry,
-- its recipes are stored with their learned flags, and the skill
-- level is matched from GetProfessions by skill line. A window that
-- reports no recipes keeps what was saved.
function Scan.UpdateProfessionRecipes(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local base = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    if type(base) ~= "table" or type(base.professionName) ~= "string" then
        return record
    end
    local recipes = Scan.ReadRecipes(api)
    if #recipes == 0 then
        return record
    end
    local profession = record.professions[base.professionName]
    if type(profession) ~= "table" then
        profession = {}
        record.professions[base.professionName] = profession
    end
    local skill, max = skillForLine(api, base.professionID)
    if skill then
        profession.skill = skill
    end
    if max then
        profession.max = max
    end
    profession.recipesSeen = api.time and api.time() or 0
    profession.recipes = recipes
    return record
end

-- Globals are read lazily so loading this file never calls the client
-- API, and so tests can run before any of these exist.
local function buildApi()
    local spellBook = _G.C_SpellBook or {}
    local tradeSkill = _G.C_TradeSkillUI or {}
    return {
        UnitGUID = _G.UnitGUID,
        UnitName = _G.UnitName,
        UnitClass = _G.UnitClass,
        UnitLevel = _G.UnitLevel,
        time = _G.time,
        GetNumSpellBookSkillLines = spellBook.GetNumSpellBookSkillLines,
        GetSpellBookSkillLineInfo = spellBook.GetSpellBookSkillLineInfo,
        GetSpellBookItemInfo = spellBook.GetSpellBookItemInfo,
        SpellBookSpellBank = _G.Enum and _G.Enum.SpellBookSpellBank,
        GetNumTrainerServices = _G.GetNumTrainerServices,
        GetTrainerServiceInfo = _G.GetTrainerServiceInfo,
        GetTrainerServiceLevelReq = _G.GetTrainerServiceLevelReq,
        GetTrainerServiceCost = _G.GetTrainerServiceCost,
        GetProfessions = _G.GetProfessions,
        GetProfessionInfo = _G.GetProfessionInfo,
        GetBaseProfessionInfo = tradeSkill.GetBaseProfessionInfo,
        GetAllRecipeIDs = tradeSkill.GetAllRecipeIDs,
        GetRecipeInfo = tradeSkill.GetRecipeInfo,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = ns.Skills.EnsureDB(_G.MehloSkillsDB)
        _G.MehloSkillsDB = ns.db
    end
    return ns.db
end

-- Reads what the current character knows now: identity and spells,
-- plus the skill levels of their professions.
function Scan.RefreshCurrent()
    local db = currentDB()
    local api = buildApi()
    Scan.UpdateSpells(db, api)
    Scan.UpdateProfessionSkills(db, api)
end

local SPELL_EVENTS = {
    SPELLS_CHANGED = true,
    LEARNED_SPELL_IN_SKILL_LINE = true,
}

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "PLAYER_ENTERING_WORLD",
    "SPELLS_CHANGED",
    "LEARNED_SPELL_IN_SKILL_LINE",
    "TRAINER_SHOW",
    "TRAINER_UPDATE",
    "TRADE_SKILL_SHOW",
    "TRADE_SKILL_LIST_UPDATE",
}

-- Which records each event refreshes. Spell reads happen whenever the
-- book changes and on login; the trainer list only while the trainer
-- window is open; recipes only while a profession window is open.
local function handleEvent(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName == ADDON_NAME then
            currentDB()
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        -- A fresh login does not always have the spell book filled at
        -- once, so the first read waits a second, like MehloBags.
        local timer = _G.C_Timer
        if timer and timer.After then
            timer.After(1, Scan.RefreshCurrent)
        else
            Scan.RefreshCurrent()
        end
        return
    end
    local db = currentDB()
    local api = buildApi()
    if SPELL_EVENTS[event] then
        Scan.UpdateSpells(db, api)
    elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        Scan.UpdateTrainer(db, api)
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        Scan.UpdateProfessionRecipes(db, api)
    elseif event == "PLAYER_LOGIN" then
        Scan.UpdateSpells(db, api)
        Scan.UpdateProfessionSkills(db, api)
    end
end

-- The frame is the addon's own, so SetScript here never touches a
-- Blizzard frame. Guarded so the file also loads under the test
-- runner, which stubs CreateFrame to capture the wiring.
if _G.CreateFrame then
    local frame = _G.CreateFrame("Frame")
    for index = 1, #REGISTERED_EVENTS do
        frame:RegisterEvent(REGISTERED_EVENTS[index])
    end
    frame:SetScript("OnEvent", handleEvent)
end
