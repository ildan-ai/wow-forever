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
-- that resolves to a spell id is kept in book order. The second return
-- says whether the read was complete: true only when every item in
-- every counted skill line returned info, so a half filled book is
-- never mistaken for the whole one. The third return lists the spell
-- book's tabs (name and icon) in book order.
function Scan.ReadSpells(api)
    local spells, tabs = {}, {}
    if not (api.GetNumSpellBookSkillLines and api.GetSpellBookSkillLineInfo
        and api.GetSpellBookItemInfo) then
        return spells, false, tabs
    end
    local bank = (api.SpellBookSpellBank and api.SpellBookSpellBank.Player) or SPELL_BANK
    local lines = api.GetNumSpellBookSkillLines() or 0
    local complete = true
    for lineIndex = 1, lines do
        local lineInfo = api.GetSpellBookSkillLineInfo(lineIndex)
        if type(lineInfo) ~= "table" then
            complete = false
        elseif lineInfo.isGuild ~= true and lineInfo.offSpecID == nil then
            if type(lineInfo.name) == "string" and lineInfo.name ~= "" then
                tabs[#tabs + 1] = { name = lineInfo.name, icon = lineInfo.iconID }
            end
            local first = (lineInfo.itemIndexOffset or 0) + 1
            local last = first + (lineInfo.numSpellBookItems or 0) - 1
            for slot = first, last do
                local info = api.GetSpellBookItemInfo(slot, bank)
                if type(info) ~= "table" then
                    complete = false
                elseif type(info.spellID) == "number" then
                    -- The rank line can be empty while the spell's text
                    -- loads; it is saved as missing then, and the next
                    -- spell book change reads it again.
                    local rank = info.subName
                    if type(rank) ~= "string" or rank == "" then
                        rank = nil
                    end
                    local level = api.GetSpellLevelLearned
                        and api.GetSpellLevelLearned(info.spellID) or nil
                    if type(level) ~= "number" or level < 1 then
                        level = nil
                    end
                    -- Only a true isPassive flag is kept, so a missing
                    -- or damaged one is not saved as passive.
                    spells[#spells + 1] = {
                        spellID = info.spellID,
                        name = info.name,
                        rank = rank,
                        icon = info.iconID,
                        level = level,
                        line = lineInfo.name,
                        passive = info.isPassive == true or nil,
                    }
                end
            end
        end
    end
    return spells, complete, tabs
end

-- The trainer's list, one entry per service with its rank line, service
-- type, icon, required level and copper cost. GetTrainerServiceInfo
-- returns name, service type, icon, required level, rank line and the
-- trainer's own grouping, in that order. Only meaningful while the
-- trainer window is open; the event wiring decides when that is. The
-- second return says whether the read was complete: true only when
-- every service index returned a name.
function Scan.ReadTrainer(api)
    local services = {}
    if not (api.GetNumTrainerServices and api.GetTrainerServiceInfo) then
        return services, false
    end
    local count = api.GetNumTrainerServices() or 0
    local complete = true
    for index = 1, count do
        local name, serviceType, icon, level, subText = api.GetTrainerServiceInfo(index)
        if not name then
            complete = false
        else
            if type(subText) ~= "string" or subText == "" then
                subText = nil
            end
            -- The tooltip's id is that rank's spell id; the call is
            -- marked AllowedWhenUntainted and may return nothing, so a
            -- throw, nil or a table without a positive numeric id
            -- leaves spellID out without making the read incomplete.
            local spellID
            if type(api.GetTrainerServiceTooltip) == "function" then
                local ok, tooltip = pcall(api.GetTrainerServiceTooltip, index)
                if ok and type(tooltip) == "table"
                    and type(tooltip.id) == "number" and tooltip.id > 0 then
                    spellID = tooltip.id
                end
            end
            services[#services + 1] = {
                name = name,
                subText = subText,
                category = serviceType,
                icon = type(icon) == "number" and icon or nil,
                level = type(level) == "number" and level or nil,
                cost = api.GetTrainerServiceCost
                    and api.GetTrainerServiceCost(index) or nil,
                spellID = spellID,
            }
        end
    end
    return services, complete
end

-- The class trainer's type; profession and pet trainers have their own
-- and must not replace the class list.
local GENERAL_TRAINER = (_G.Enum and _G.Enum.TrainerType
    and _G.Enum.TrainerType.General) or 0
local PET_TRAINER = (_G.Enum and _G.Enum.TrainerType
    and _G.Enum.TrainerType.Pet) or 3

-- A pet trainer NPC reports the class trainer's type, but files every
-- skill it sells under Beast Training.
local BEAST_TRAINING = 5149

local function sellsPetSkills(api)
    if not (api.GetTrainerServiceSkillLine and api.GetSpellName) then
        return false
    end
    local line = api.GetTrainerServiceSkillLine(1)
    return line ~= nil and line == api.GetSpellName(BEAST_TRAINING)
end

-- Without the trainer type there is no telling a class trainer from a
-- profession one, so nothing is saved.
local function isClassTrainer(api)
    if not api.GetTrainerType then
        return false
    end
    return api.GetTrainerType() == GENERAL_TRAINER and not sellsPetSkills(api)
end

local function isPetTrainer(api)
    if not api.GetTrainerType then
        return false
    end
    return api.GetTrainerType() == PET_TRAINER
end

local SERVICE_KINDS = { "available", "unavailable", "used" }

-- Tells a service's ranks apart by the level they need, because the
-- rank text can load late. A save drops a level of 0.
local function rowKey(service)
    return service.name .. ":" .. (service.level or 0)
end

local function copyWithoutCategory(service)
    local copy = {}
    for key, value in pairs(service) do
        copy[key] = value
    end
    copy.category = nil
    return copy
end

-- The trainer lists only the kinds its filter shows, so the saved rows
-- of a hidden kind are kept after the ones just read. A row missing
-- from a kind that is shown has moved to a hidden one, unless it was
-- used: it is kept without a category, and the spell book and level
-- decide where it stands.
local function withHiddenServices(saved, services, api)
    if not (saved and api.GetTrainerServiceTypeFilter) then
        return services
    end
    local hidden = {}
    for _, kind in ipairs(SERVICE_KINDS) do
        hidden[kind] = not api.GetTrainerServiceTypeFilter(kind) or nil
    end
    if not next(hidden) then
        return services
    end
    local listed = {}
    for _, service in ipairs(services) do
        listed[rowKey(service)] = true
    end
    for _, service in ipairs(saved) do
        local category = service.category
        if not listed[rowKey(service)] then
            if category == nil or hidden[category] then
                services[#services + 1] = service
            elseif category ~= "used" then
                services[#services + 1] = copyWithoutCategory(service)
            end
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
        local name, icon, skillLevel, maxSkillLevel, _, _, skillLine
            = api.GetProfessionInfo(index)
        if name then
            skills[#skills + 1] = {
                name = name,
                icon = type(icon) == "number" and icon or nil,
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
-- its learned flag. The id list is walked by numeric index up to its
-- length, so a hole in the list is seen. The second return says whether
-- the read was complete: true only when every index returned an id and
-- every id returned info with a numeric recipeID and a boolean learned
-- flag, so a window that is still filling is never mistaken for the
-- whole list.
-- Every recipe also carries:
--   out     = schematic.outputItemID when a number, from
--             api.GetRecipeSchematic(recipeID, false) inside pcall.
--   r       = list of basic reagent slots from the schematic, each
--             { id = itemID, qty = quantityRequired }, built only when
--             every basic slot is well formed; a throw or any malformed
--             slot leaves no r.
--   icon    = info.icon when a positive number.
--   trivial = info.maxTrivialLevel when a positive number.
--   makes   = schematic.quantityMin when a number above 1 and either
--             no quantityMax or one equal to quantityMin.
--   needs   = list of requirements from api.GetRecipeRequirements
--             inside pcall, each { name = name, type = type }; a throw
--             or any malformed entry leaves no needs.
--   diff is learned only: info.relativeDifficulty when it is a number.
-- The real client schematic shape for a basic slot is:
--   { reagentType = 1, quantityRequired = <number>, reagents = { { itemID = <number> } } }
-- quantityRequired lives on the SLOT, not on the reagent.  A reagent-level
-- quantityRequired is not expected; if present it must match the slot value,
-- otherwise the slot is malformed (fails closed).
-- A schematic that throws does not make the read incomplete.
-- Requirements are read through pcall so a client throw leaves needs
-- nil without marking the read incomplete; only well formed entries
-- with a non empty name and a numeric type are kept, and the met flag
-- is never stored.
local function readRequirements(api, recipeID)
    if type(api.GetRecipeRequirements) ~= "function" then
        return nil
    end
    local ok, list = pcall(api.GetRecipeRequirements, recipeID)
    if not ok or type(list) ~= "table" then
        return nil
    end
    local needs = {}
    for index = 1, #list do
        local item = list[index]
        if type(item) == "table"
            and type(item.name) == "string" and item.name ~= ""
            and type(item.type) == "number" then
            needs[#needs + 1] = { name = item.name, type = item.type }
        end
    end
    if #needs == 0 then
        return nil
    end
    return needs
end

local function recipeBasicReagents(schematic, basicType)
    local r = {}
    local slots = schematic.reagentSlotSchematics
    if type(slots) ~= "table" then
        return nil
    end
    for index = 1, #slots do
        local slot = slots[index]
        if type(slot) == "table" then
            local reagentType = slot.reagentType
            if reagentType == basicType then
                -- Only slots with exactly one reagent entry are kept.
                local reagents = slot.reagents
                if type(reagents) ~= "table" then
                    return nil
                end
                -- A sparse table with a hole fools the # operator;
                -- count keys with pairs and require exactly one, and
                -- that it is at index 1.
                local count = 0
                for _ in pairs(reagents) do
                    count = count + 1
                end
                if count ~= 1 or reagents[1] == nil then
                    return nil
                end
                -- quantityRequired comes from the slot, must be a
                -- positive finite integer.
                local qty = slot.quantityRequired
                if type(qty) ~= "number" or qty < 1
                    or not (qty < math.huge)
                    or qty ~= math.floor(qty) then
                    return nil
                end
                local reagent = reagents[1]
                if type(reagent) ~= "table"
                    or type(reagent.itemID) ~= "number"
                    or reagent.itemID < 1
                    or not (reagent.itemID < math.huge)
                    or reagent.itemID ~= math.floor(reagent.itemID) then
                    return nil
                end
                -- If the reagent carries its own quantityRequired it
                -- must match the slot value; any mismatch is a conflict
                -- that fails closed. It must also be finite.
                if reagent.quantityRequired ~= nil then
                    if type(reagent.quantityRequired) ~= "number"
                        or not (reagent.quantityRequired < math.huge)
                        or reagent.quantityRequired ~= qty then
                        return nil
                    end
                end
                r[#r + 1] = { id = reagent.itemID, qty = qty }
            end
        end
    end
    if #r == 0 then
        return nil
    end
    return r
end

function Scan.ReadRecipes(api)
    local recipes = {}
    if not (api.GetAllRecipeIDs and api.GetRecipeInfo) then
        return recipes, false
    end
    local ids = api.GetAllRecipeIDs()
    if type(ids) ~= "table" then
        return recipes, false
    end
    local basicType = type(api.CraftingReagentBasic) == "number" and api.CraftingReagentBasic or 1
    local complete = true
    for index = 1, #ids do
        local recipeID = ids[index]
        local info
        if type(recipeID) == "number" then
            info = api.GetRecipeInfo(recipeID)
        end
        if type(info) ~= "table" or type(info.recipeID) ~= "number"
            or type(info.learned) ~= "boolean" then
            complete = false
        else
            local entry = {
                recipeID = info.recipeID,
                name = info.name,
                learned = info.learned,
            }
            if type(info.icon) == "number" and info.icon > 0 then
                entry.icon = info.icon
            end
            if type(info.maxTrivialLevel) == "number"
                and info.maxTrivialLevel > 0 then
                entry.trivial = info.maxTrivialLevel
            end
            if info.learned == true
                and type(info.relativeDifficulty) == "number" then
                entry.diff = info.relativeDifficulty
            end
            if type(api.GetRecipeSchematic) == "function" then
                local ok, schematic = pcall(api.GetRecipeSchematic, recipeID, false)
                if ok and type(schematic) == "table" then
                    if type(schematic.outputItemID) == "number" then
                        entry.out = schematic.outputItemID
                    end
                    local qty = schematic.quantityMin
                    local qtyMax = schematic.quantityMax
                    -- The pane claims an exact multiplier from makes,
                    -- so a variable output (min differs from max) saves
                    -- no makes at all rather than a wrong exact count.
                    if type(qty) == "number" and qty > 1
                        and (qtyMax == nil or qtyMax == qty) then
                        entry.makes = qty
                    end
                    local r = recipeBasicReagents(schematic, basicType)
                    if r then
                        entry.r = r
                    end
                end
            end
            local needs = readRequirements(api, recipeID)
            if needs then
                entry.needs = needs
            end
            recipes[#recipes + 1] = entry
        end
    end
    return recipes, complete
end

local function saveZone(record, api)
    if type(api.GetRealZoneText) == "function" then
        local zone = api.GetRealZoneText()
        if type(zone) == "string" and zone:match("%S") then
            record.zone = zone
        end
    end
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

function Scan.UpdateZone(db, api)
    local guid = api.UnitGUID and api.UnitGUID("player")
    local record = ensureRecord(db, guid)
    if not record then
        return nil
    end
    saveZone(record, api)
    return record
end

-- Read the character's current talent points from the trait system.
-- Returns { status, configID, groups, order, names } and never throws.
-- names = { [groupID] = displayName } is evidence only: it records the
-- client's localized tree names so the in-game check can verify the
-- group order. It is NEVER used to choose a build (names vary by locale).
-- Missing API functions return unsupported; a read error or missing
-- data returns unavailable.
function Scan.ReadTalents(api)
    if not (api.GetActiveSpecGroup and api.GetCombatConfigIDForSpecGroup
        and api.GetConfigInfo and api.GetGroupDisplayInfoByTreeID
        and api.GetGroupCurrencyInfo) then
        return { status = "unsupported" }
    end
    local ok, result = pcall(function()
        local groupIndex = api.GetActiveSpecGroup()
        if type(groupIndex) ~= "number" then
            return nil
        end
        local configID = api.GetCombatConfigIDForSpecGroup(groupIndex)
        if type(configID) ~= "number" then
            return nil
        end
        local configInfo = api.GetConfigInfo(configID)
        if type(configInfo) ~= "table" or type(configInfo.treeIDs) ~= "table" then
            return nil
        end
        local treeID = configInfo.treeIDs[1]
        if type(treeID) ~= "number" then
            return nil
        end
        local displays = api.GetGroupDisplayInfoByTreeID(treeID)
        if type(displays) ~= "table" or #displays == 0 then
            return nil
        end
        local groupIDs = {}
        local groupNames = {}
        for index = 1, #displays do
            local entry = displays[index]
            if type(entry) ~= "table" or type(entry.groupID) ~= "number" then
                return nil
            end
            groupIDs[index] = entry.groupID
            if type(entry.displayName) == "string" and entry.displayName ~= "" then
                groupNames[entry.groupID] = entry.displayName
            end
        end
        local currencies = api.GetGroupCurrencyInfo(configID, groupIDs)
        if type(currencies) ~= "table" then
            return nil
        end
        -- Build a set of valid group IDs so we can reject entries with
        -- unrecognized traitNodeGroupID values.
        local groupIDSet = {}
        for _, gid in ipairs(groupIDs) do
            groupIDSet[gid] = true
        end
        -- Map each currency entry by its traitNodeGroupID so the order of
        -- the returned array does not matter. Groups with no entry are 0.
        local currencyByGroup = {}
        for index = 1, #currencies do
            local entry = currencies[index]
            if type(entry) ~= "table" or type(entry.traitNodeGroupID) ~= "number" then
                return nil
            end
            -- An unrecognized or duplicate traitNodeGroupID fails closed.
            if not groupIDSet[entry.traitNodeGroupID] then
                return nil
            end
            if currencyByGroup[entry.traitNodeGroupID] ~= nil then
                return nil
            end
            if type(entry.currencyInfos) ~= "table"
                or type(entry.currencyInfos[1]) ~= "table"
                or type(entry.currencyInfos[1].spent) ~= "number" then
                return nil
            end
            -- Points spent are a whole count; NaN, negative or fractional
            -- values are not a talent read.
            local spent = entry.currencyInfos[1].spent
            if not (spent >= 0 and spent < math.huge and spent == math.floor(spent)) then
                return nil
            end
            currencyByGroup[entry.traitNodeGroupID] = spent
        end
        local groups = {}
        local order = {}
        for index, gid in ipairs(groupIDs) do
            order[index] = gid
            if currencyByGroup[gid] == nil then
                groups[gid] = 0
            else
                groups[gid] = currencyByGroup[gid]
            end
        end
        return {
            status = "ok",
            configID = configID,
            groups = groups,
            order = order,
            names = next(groupNames) and groupNames or nil,
        }
    end)
    if not ok or not result then
        return { status = "unavailable" }
    end
    return result
end

-- Save the character's talent data. ok replaces the saved talents with
-- the current read, the config id, groups, order, names and the read time.
-- unavailable keeps the last good data (configID, groups, order, names, at)
-- if any exists; unsupported drops everything but the status.
-- names is evidence only (see ReadTalents), never used for build selection.
function Scan.UpdateTalents(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local result = Scan.ReadTalents(api)
    if result.status == "ok" then
        record.talents = {
            status = "ok",
            configID = result.configID,
            groups = result.groups,
            order = result.order,
            names = result.names,
            at = type(api.time) == "function" and api.time() or 0,
        }
    elseif result.status == "unavailable" then
        local saved = record.talents
        if type(saved) == "table" and (saved.status == "ok" or saved.status == "unavailable") then
            record.talents = {
                status = "unavailable",
                configID = saved.configID,
                groups = saved.groups,
                order = saved.order,
                names = saved.names,
                at = saved.at,
            }
        else
            record.talents = { status = "unavailable", groups = {}, order = {} }
        end
    elseif result.status == "unsupported" then
        record.talents = { status = "unsupported" }
    end
    return record
end

-- Identity and the full spell list. A read that is not complete, or a
-- spell book that reports no spells, keeps the saved list: the same
-- rule MehloBags applies, a half filled book means the book was not
-- ready, not that spells were unlearned.
function Scan.UpdateSpells(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local spells, complete, tabs = Scan.ReadSpells(api)
    if not complete or #spells == 0 then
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
    if type(api.UnitFactionGroup) == "function" then
        local faction = api.UnitFactionGroup("player")
        if type(faction) == "string" then
            record.faction = faction
        end
    end
    -- The last name is the exception to "nil instead of stale": it is
    -- kept while the first name is unchanged.
    if type(surname) == "string" and surname ~= "" then
        record.surname = surname
    elseif record.name ~= name then
        record.surname = nil
    end
    record.name = name
    record.class = classToken
    if type(level) == "number" then
        record.level = level
    end
    saveZone(record, api)
    record.lastSeen = api.time and api.time() or 0
    record.spells = spells
    record.spellLines = tabs
    return record
end

-- A class trainer visit: the full service list stamped with the time it
-- was read. Profession and pet trainers are skipped. A read that is not complete, or an empty list, keeps the saved
-- one, since the trainer's count is not useful until the window has
-- finished filling.
function Scan.UpdateTrainer(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    if not isClassTrainer(api) then
        return record
    end
    local services, complete = Scan.ReadTrainer(api)
    if not complete or #services == 0 then
        return record
    end
    record.trainer = {
        seen = api.time and api.time() or 0,
        services = withHiddenServices(record.trainer.services, services, api),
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
        profession.icon = entry.icon
        profession.skill = entry.skill
        profession.max = entry.max
    end
    return record
end

-- The profession window is open: the base profession names the entry,
-- its recipes are stored with their learned flags, and the skill
-- level is matched from GetProfessions by skill line. A window whose
-- read is not complete, or that reports no recipes, keeps what was
-- saved.
function Scan.UpdateProfessionRecipes(db, api)
    -- The open trade skill window may be someone else's list, or the
    -- data source may be mid-change; in those cases scan nothing.
    local guarded = { "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting", "IsDataSourceChanging" }
    for _, name in ipairs(guarded) do
        if type(api[name]) == "function" and api[name]() == true then
            return nil
        end
    end
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    local base = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    if type(base) ~= "table" or type(base.professionName) ~= "string" then
        return record
    end
    local recipes, complete = Scan.ReadRecipes(api)
    if not complete or #recipes == 0 then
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
    if type(profession.skill) == "number" then
        profession.skillAtScan = profession.skill
    end
    -- Capture the profession icon from ReadProfessionSkills.
    for _, entry in ipairs(Scan.ReadProfessionSkills(api)) do
        if entry.name == base.professionName and entry.icon then
            profession.icon = entry.icon
            break
        end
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
    local spell = _G.C_Spell or {}
    local trainer = _G.C_Trainer or {}
    local specInfo = _G.C_SpecializationInfo or {}
    local traits = _G.C_Traits or {}
    local petInfo = _G.C_PetInfo or {}
    local merchant = _G.C_MerchantFrame or {}
    local item = _G.C_Item or {}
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
        GetTrainerServiceTooltip = (_G.C_TooltipInfo or {}).GetTrainerService,
        GetSpellLevelLearned = spell.GetSpellLevelLearned,
        GetTrainerType = trainer.GetTrainerType,
        GetTrainerServiceCost = _G.GetTrainerServiceCost,
        GetTrainerServiceSkillLine = _G.GetTrainerServiceSkillLine,
        GetSpellName = spell.GetSpellName,
        GetTrainerServiceTypeFilter = _G.GetTrainerServiceTypeFilter,
        GetProfessions = _G.GetProfessions,
        GetProfessionInfo = _G.GetProfessionInfo,
        GetBaseProfessionInfo = tradeSkill.GetBaseProfessionInfo,
        GetAllRecipeIDs = tradeSkill.GetAllRecipeIDs,
        GetRecipeInfo = tradeSkill.GetRecipeInfo,
        GetActiveSpecGroup = specInfo.GetActiveSpecGroup,
        GetCombatConfigIDForSpecGroup = specInfo.GetCombatConfigIDForSpecGroup,
        GetConfigInfo = traits.GetConfigInfo,
        GetGroupDisplayInfoByTreeID = traits.GetGroupDisplayInfoByTreeID,
        GetGroupCurrencyInfo = traits.GetGroupCurrencyInfo,
        UnitFactionGroup = _G.UnitFactionGroup,
        GetRealZoneText = _G.GetRealZoneText,
        GetRecipeSchematic = tradeSkill.GetRecipeSchematic,
        GetRecipeRequirements = tradeSkill.GetRecipeRequirements,
        CraftingReagentBasic = _G.Enum and _G.Enum.CraftingReagentType
            and _G.Enum.CraftingReagentType.Basic,
        UnitCreatureFamily = _G.UnitCreatureFamily,
        UnitExists = _G.UnitExists,
        GetPetTrainingPoints = petInfo.GetPetTrainingPoints,
        GetPetLoyalty = petInfo.GetPetLoyalty,
        HasPetSpells = spellBook.HasPetSpells,
        GetMerchantNumItems = _G.GetMerchantNumItems,
        GetMerchantItemInfo = _G.GetMerchantItemInfo,
        GetMerchantItemLink = _G.GetMerchantItemLink,
        GetMerchantFrameItemInfo = merchant.GetItemInfo,
        GetItemInfo = item.GetItemInfo,
        IsTradeSkillLinked = tradeSkill.IsTradeSkillLinked,
        IsTradeSkillGuild = tradeSkill.IsTradeSkillGuild,
        IsTradeSkillGuildMember = tradeSkill.IsTradeSkillGuildMember,
        IsNPCCrafting = tradeSkill.IsNPCCrafting,
        IsDataSourceChanging = tradeSkill.IsDataSourceChanging,
    }
end

-- Read the current pet's abilities from the pet spell book. Returns a
-- list in the same shape Scan.ReadSpells writes; nil means the book was
-- not ready. Slots that resolve to no numeric spellID (pet commands
-- such as Attack and Follow) are skipped.
local function readPetAbilities(api)
    if not (api.HasPetSpells and api.GetSpellBookItemInfo) then
        return nil
    end
    local count = api.HasPetSpells()
    if type(count) ~= "number" then
        return nil
    end
    local bank = (api.SpellBookSpellBank and api.SpellBookSpellBank.Pet) or 1
    local abilities = {}
    for slot = 1, count do
        local info = api.GetSpellBookItemInfo(slot, bank)
        if type(info) ~= "table" then
            return nil
        end
        if type(info.spellID) == "number" then
            local rank = info.subName
            if type(rank) ~= "string" or rank == "" then
                rank = nil
            end
            abilities[#abilities + 1] = {
                spellID = info.spellID,
                name = info.name,
                rank = rank,
                icon = info.iconID,
            }
        end
    end
    return abilities
end

-- The key, name and family of the pet that is out, or nil.
local function currentPet(api)
    if not (api.UnitExists and api.UnitExists("pet")
        and api.UnitName and api.UnitCreatureFamily) then
        return nil
    end
    local name = api.UnitName("pet")
    local family = api.UnitCreatureFamily("pet")
    -- A pet just called out carries the placeholder name until it loads.
    if type(name) ~= "string" or name == _G.UNKNOWNOBJECT or type(family) ~= "string" then
        return nil
    end
    return family .. "|" .. name, name, family
end

-- The hunter pet or warlock minion that is out. Anything the client
-- does not report keeps what was saved.
function Scan.UpdatePet(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    if record.class ~= "HUNTER" and record.class ~= "WARLOCK" then
        return record
    end
    local key, name, family = currentPet(api)
    if not key then
        return record
    end
    if type(record.pets) ~= "table" then
        record.pets = {}
    end
    -- A warlock has one minion of each family; a hunter may stable two.
    if record.class == "WARLOCK" then
        for otherKey, other in pairs(record.pets) do
            if otherKey ~= key and other.family == family then
                record.pets[otherKey] = nil
            end
        end
    end
    local pet = record.pets[key]
    if type(pet) ~= "table" then
        pet = { name = name, family = family, abilities = {} }
        record.pets[key] = pet
    end
    local level = api.UnitLevel and api.UnitLevel("pet")
    if type(level) == "number" and level > 0 then
        pet.level = level
    end
    if record.class == "HUNTER" then
        local loyalty = api.GetPetLoyalty and api.GetPetLoyalty()
        if type(loyalty) == "string" then
            pet.loyalty = loyalty
        end
        if api.GetPetTrainingPoints then
            local total, used = api.GetPetTrainingPoints()
            if type(total) == "number" and type(used) == "number" then
                pet.points = { total = total, used = used }
            end
        end
    end
    pet.abilities = readPetAbilities(api) or pet.abilities
    pet.seen = api.time and api.time() or 0
    return record
end

-- The hunter's Beast Training window, which is a trainer of its own
-- type: the list for the pet that is out. A read that is not complete,
-- or an empty list, keeps the saved one.
function Scan.UpdatePetTrainer(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    if not isPetTrainer(api) then
        return record
    end
    local key = currentPet(api)
    local services, complete = Scan.ReadTrainer(api)
    if not key or not complete or #services == 0 then
        return record
    end
    -- The Beast Training list belongs to one pet, so only its own saved
    -- rows merge back.
    local saved = record.petTrainer and record.petTrainer.pet == key
        and record.petTrainer.services or nil
    record.petTrainer = {
        seen = api.time and api.time() or 0,
        pet = key,
        level = api.UnitLevel and api.UnitLevel("pet") or nil,
        services = withHiddenServices(saved, services, api),
    }
    return record
end

-- A pet trainer NPC's list: the ranks a hunter can buy, then teach. A
-- read that is not complete, or an empty list, keeps the saved one.
function Scan.UpdatePetSkills(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    if not (api.GetTrainerType and api.GetTrainerType() == GENERAL_TRAINER
        and sellsPetSkills(api)) then
        return record
    end
    local services, complete = Scan.ReadTrainer(api)
    if not complete or #services == 0 then
        return record
    end
    local saved = record.petSkills and record.petSkills.services
    record.petSkills = {
        seen = api.time and api.time() or 0,
        services = withHiddenServices(saved, services, api),
    }
    return record
end

local GRIMOIRE_RANKED = "^Grimoire of (.+) %(Rank (%d+)%)$"
local GRIMOIRE = "^Grimoire of (.+)$"

-- The vendor's item at an index: its name, icon and copper price.
local function merchantItem(api, index)
    if api.GetMerchantFrameItemInfo then
        local info = api.GetMerchantFrameItemInfo(index)
        if type(info) == "table" then
            return info.name, info.texture, info.price
        end
        return nil
    end
    if api.GetMerchantItemInfo then
        return api.GetMerchantItemInfo(index)
    end
    return nil
end

-- A demon trainer sells grimoires as a vendor does. Other vendors have
-- none and change nothing.
function Scan.UpdateGrimoires(db, api)
    local record = ensureRecord(db, api.UnitGUID and api.UnitGUID("player"))
    if not record then
        return nil
    end
    if record.class ~= "WARLOCK" or not api.GetMerchantNumItems then
        return record
    end
    local items = {}
    for index = 1, api.GetMerchantNumItems() or 0 do
        local name, icon, cost = merchantItem(api, index)
        -- A missing name means the window is still filling.
        if type(name) ~= "string" then
            return record
        end
        local ability, rank = name:match(GRIMOIRE_RANKED)
        ability = ability or name:match(GRIMOIRE)
        if ability then
            local link = api.GetMerchantItemLink and api.GetMerchantItemLink(index)
            -- The fifth return is the level the item requires.
            local level = link and api.GetItemInfo and select(5, api.GetItemInfo(link)) or nil
            -- Item data may not be loaded yet, which leaves level nil;
            -- keep the level of a matching saved entry instead of
            -- overwriting a good one with nil.
            if type(level) ~= "number"
                and type(record.grimoires) == "table"
                and type(record.grimoires.items) == "table" then
                local rankNumber = tonumber(rank)
                for _, saved in ipairs(record.grimoires.items) do
                    if type(saved) == "table" and saved.name == ability
                        and saved.rank == rankNumber then
                        if type(saved.level) == "number" then
                            level = saved.level
                        end
                        break
                    end
                end
            end
            items[#items + 1] = {
                name = ability,
                rank = tonumber(rank),
                level = type(level) == "number" and level or nil,
                cost = type(cost) == "number" and cost or nil,
                icon = type(icon) == "number" and icon or nil,
            }
        end
    end
    if #items > 0 then
        record.grimoires = {
            seen = api.time and api.time() or 0,
            items = items,
        }
    end
    return record
end

local function currentDB()
    if not ns.db then
        ns.db = ns.Skills.EnsureDB(_G.MehloSkillsDB)
        _G.MehloSkillsDB = ns.db
    end
    return ns.db
end

-- Reads what the current character knows now: identity, spells,
-- talent points and the skill levels of their professions.
function Scan.RefreshCurrent()
    local db = currentDB()
    local api = buildApi()
    Scan.UpdateSpells(db, api)
    Scan.UpdateProfessionSkills(db, api)
    Scan.UpdateTalents(db, api)
    Scan.UpdatePet(db, api)
end

local trainerOpen = false

-- Names and rank text can load after a trainer window opens or a pet is
-- called out, so both are read again. A closed window reads as empty,
-- which keeps what was saved.
local function readTrainers()
    local db, api = currentDB(), buildApi()
    Scan.UpdateTrainer(db, api)
    Scan.UpdatePetTrainer(db, api)
    Scan.UpdatePetSkills(db, api)
end

local function readPet()
    Scan.UpdatePet(currentDB(), buildApi())
end

local function soon(read)
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(1, read)
    end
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
    "TRAINER_CLOSED",
    "SPELL_TEXT_UPDATE",
    "TRADE_SKILL_SHOW",
    "TRADE_SKILL_LIST_UPDATE",
    "TRAIT_CONFIG_UPDATED",
    "PLAYER_TALENT_UPDATE",
    "ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
    "SKILL_LINES_CHANGED",
    "ZONE_CHANGED_NEW_AREA",
    "UNIT_PET",
    "UNIT_PET_TRAINING_POINTS",
    "UNIT_LEVEL",
    "MERCHANT_SHOW",
    "MERCHANT_UPDATE",
}

-- Which records each event refreshes. Spell reads happen whenever the
-- book changes and on login; the trainer list only while the trainer
-- window is open; recipes only while a profession window is open.
local function handleEvent(_, event, arg1)
    -- First, because it fires often and must cost nothing with no
    -- trainer window open.
    if event == "SPELL_TEXT_UPDATE" then
        if trainerOpen then
            readTrainers()
        end
        return
    end
    if event == "TRAINER_CLOSED" then
        trainerOpen = false
        return
    end
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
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
        Scan.UpdatePet(db, api)
    elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        Scan.UpdateTrainer(db, api)
        Scan.UpdatePet(db, api)
        Scan.UpdatePetTrainer(db, api)
        Scan.UpdatePetSkills(db, api)
        if event == "TRAINER_SHOW" then
            trainerOpen = true
            soon(readTrainers)
        end
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        Scan.UpdateProfessionRecipes(db, api)
    elseif event == "SKILL_LINES_CHANGED" then
        Scan.UpdateProfessionSkills(db, api)
    elseif event == "PLAYER_LOGIN" then
        Scan.UpdateSpells(db, api)
        Scan.UpdateProfessionSkills(db, api)
        Scan.UpdateTalents(db, api)
        Scan.UpdatePet(db, api)
    elseif event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_TALENT_UPDATE"
        or event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" then
        Scan.UpdateTalents(db, api)
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        Scan.UpdateZone(db, api)
        if ns.SkillsUI and ns.SkillsUI.Refresh then
            ns.SkillsUI.Refresh()
        end
    elseif (event == "UNIT_PET" and arg1 == "player")
        or (event == "UNIT_LEVEL" and arg1 == "pet")
        or event == "UNIT_PET_TRAINING_POINTS" then
        Scan.UpdatePet(db, api)
        if event == "UNIT_PET" then
            soon(readPet)
        end
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        Scan.UpdateGrimoires(db, api)
    end
end

-- The talent and pet training events may not exist on older clients. The other events
-- register directly so a real error shows. An unknown event name raises
-- an error; wrap only those in pcall so older clients
-- without them still load.
local OPTIONAL_EVENTS = {
    SPELL_TEXT_UPDATE = true,
    TRAIT_CONFIG_UPDATED = true,
    PLAYER_TALENT_UPDATE = true,
    ACTIVE_PLAYER_SPECIALIZATION_CHANGED = true,
    UNIT_PET_TRAINING_POINTS = true,
}

-- The frame is the addon's own, so SetScript here never touches a
-- Blizzard frame. Guarded so the file also loads under the test
-- runner, which stubs CreateFrame to capture the wiring.
if _G.CreateFrame then
    local frame = _G.CreateFrame("Frame")
    for index = 1, #REGISTERED_EVENTS do
        local event = REGISTERED_EVENTS[index]
        if OPTIONAL_EVENTS[event] then
            pcall(frame.RegisterEvent, frame, event)
        else
            frame:RegisterEvent(event)
        end
    end
    frame:SetScript("OnEvent", handleEvent)
end
