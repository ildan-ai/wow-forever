local _, ns = ...

local Skills = {}
ns.Skills = Skills

-- A finite number of at least min; NaN, infinity and anything else are
-- dropped.
local function numberAtLeast(value, min)
    if type(value) == "number" and value >= min and value < math.huge then
        return value
    end
    return nil
end

-- Spell entries: only well formed ones survive a repair. The passive
-- flag is kept only when it is true, so anything else drops out.
local function sanitizeSpells(source)
    local spells = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.spellID) == "number" then
                spells[#spells + 1] = {
                    spellID = entry.spellID,
                    name = type(entry.name) == "string" and entry.name or nil,
                    rank = type(entry.rank) == "string" and entry.rank or nil,
                    icon = numberAtLeast(entry.icon, 1),
                    level = numberAtLeast(entry.level, 1),
                    line = type(entry.line) == "string" and entry.line or nil,
                    passive = entry.passive == true or nil,
                }
            end
        end
    end
    return spells
end

-- The trainer's service types: what category holds.
local SERVICE_TYPES = { available = true, unavailable = true, used = true }

-- Trainer services: name, rank line, service type (category), icon,
-- required level and copper cost, kept as plain values. The second
-- return is true when the list came from the old scan, which read the
-- client's values out of order: the service type sits in subText and the
-- rank is lost, so the list cannot be compared with the spell book.
local function sanitizeServices(source)
    local services = {}
    local misread = false
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.name) == "string" then
                local subText = type(entry.subText) == "string" and entry.subText or nil
                if entry.category == nil and SERVICE_TYPES[subText] then
                    misread = true
                end
                services[#services + 1] = {
                    name = entry.name,
                    subText = subText,
                    category = SERVICE_TYPES[entry.category] and entry.category or nil,
                    icon = numberAtLeast(entry.icon, 1),
                    level = numberAtLeast(entry.level, 1),
                    cost = numberAtLeast(entry.cost, 0),
                }
            end
        end
    end
    return services, misread
end

local function sanitizeTrainer(source)
    local trainer = { services = {} }
    if type(source) == "table" then
        if type(source.seen) == "number" then
            trainer.seen = source.seen
        end
        local services, misread = sanitizeServices(source.services)
        -- An old misread list is dropped with its visit stamp, so the
        -- window asks for a new trainer visit instead of guessing.
        if misread then
            trainer.seen = nil
            services = {}
        end
        trainer.services = services
    end
    return trainer
end

-- Recipe entries: the learned flag is stored as a real boolean so an
-- old or damaged flag cannot leak in as something truthy.
local function sanitizeRecipes(source)
    local recipes = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.recipeID) == "number" then
                recipes[#recipes + 1] = {
                    recipeID = entry.recipeID,
                    name = type(entry.name) == "string" and entry.name or nil,
                    learned = entry.learned == true,
                }
            end
        end
    end
    return recipes
end

-- Professions are keyed by name, each entry holding the last seen
-- skill level and, once the window was opened, the recipe list.
local function sanitizeProfessions(source)
    local professions = {}
    if type(source) == "table" then
        for name, profession in pairs(source) do
            if type(name) == "string" and type(profession) == "table" then
                professions[name] = {
                    skill = type(profession.skill) == "number" and profession.skill or nil,
                    max = type(profession.max) == "number" and profession.max or nil,
                    recipesSeen = type(profession.recipesSeen) == "number" and profession.recipesSeen or nil,
                    recipes = sanitizeRecipes(profession.recipes),
                }
            end
        end
    end
    return professions
end

-- The spell book's tabs in book order, each a name and an icon; entries
-- without a string name are dropped.
local function sanitizeSpellLines(source)
    local lines = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
                lines[#lines + 1] = { name = entry.name, icon = numberAtLeast(entry.icon, 1) }
            end
        end
    end
    return lines
end

-- How the lists sort and whether the Spells view groups by spell book
-- tab. Unknown values fall back to level order, grouped.
local SORTS = { level = true, name = true }
local GROUPINGS = { school = true, none = true }

local function sanitizeSettings(source)
    local settings = type(source) == "table" and source or {}
    if not SORTS[settings.sort] then
        settings.sort = "level"
    end
    if not GROUPINGS[settings.group] then
        settings.group = "school"
    end
    return settings
end

local function sanitizeRecord(record)
    if type(record) ~= "table" then
        record = {}
    end
    if type(record.name) ~= "string" then
        record.name = "Unknown"
    end
    if type(record.surname) ~= "string" then
        record.surname = nil
    end
    if type(record.class) ~= "string" then
        record.class = nil
    end
    if type(record.level) ~= "number" then
        record.level = nil
    end
    if type(record.lastSeen) ~= "number" then
        record.lastSeen = 0
    end
    record.spells = sanitizeSpells(record.spells)
    record.spellLines = sanitizeSpellLines(record.spellLines)
    record.trainer = sanitizeTrainer(record.trainer)
    record.professions = sanitizeProfessions(record.professions)
    return record
end

-- Repairs every character record in place and never throws one away,
-- however broken it is: saved data is the player's, not ours.
function Skills.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    for guid, record in pairs(db.characters) do
        db.characters[guid] = sanitizeRecord(record)
    end
    db.settings = sanitizeSettings(db.settings)
    if type(db.version) ~= "number" then
        db.version = 1
    end
    return db
end

-- The rank number in a rank line such as "Rank 3"; nil for a spell
-- without ranks or a line not loaded yet.
function Skills.RankNumber(text)
    if type(text) ~= "string" then
        return nil
    end
    local digits = string.match(text, "(%d+)")
    return digits and tonumber(digits) or nil
end

-- Case-blind plain match of a search query inside a name; an empty or
-- missing query matches everything.
function Skills.MatchesSearch(name, query)
    if type(query) ~= "string" or query == "" then
        return true
    end
    if type(name) ~= "string" then
        return false
    end
    return string.find(string.lower(name), string.lower(query), 1, true) ~= nil
end

local function byNameThenRank(a, b)
    if (a.name or "") ~= (b.name or "") then
        return (a.name or "") < (b.name or "")
    end
    return (a.rank or 0) < (b.rank or 0)
end

local function byLevelThenName(a, b)
    local aLevel = a.level or math.huge
    local bLevel = b.level or math.huge
    if aLevel ~= bLevel then
        return aLevel < bLevel
    end
    if (a.name or "") ~= (b.name or "") then
        return (a.name or "") < (b.name or "")
    end
    return (a.rank or 0) < (b.rank or 0)
end

local function comparator(sort)
    if sort == "name" then
        return byNameThenRank
    end
    return byLevelThenName
end

local function trainerServices(record)
    local trainer = type(record) == "table" and record.trainer or nil
    local services = type(trainer) == "table" and trainer.services or nil
    return type(services) == "table" and services or {}
end

-- The highest known rank of each spell name in the spell book, with that
-- rank's spell id, icon and level. The book lists every rank as its own
-- spell; one entry per name is what the Spells view shows.
local function knownSpells(record)
    local byName = {}
    local spells = type(record) == "table" and record.spells or nil
    if type(spells) ~= "table" then
        return byName
    end
    for index = 1, #spells do
        local entry = spells[index]
        local name = type(entry) == "table" and entry.name or nil
        if type(name) == "string" and name ~= "" then
            local rank = Skills.RankNumber(entry.rank)
            local known = byName[name]
            if not known or (rank or 0) > (known.rank or 0) then
                byName[name] = {
                    name = name,
                    spellID = entry.spellID,
                    rank = rank,
                    icon = entry.icon,
                    level = entry.level,
                    line = entry.line,
                    passive = entry.passive,
                }
            end
        end
    end
    return byName
end

-- Whether the spell book already holds this trainer service: the same
-- name at the same rank or higher, or the same name when neither side
-- has ranks.
local function isKnown(known, service, rank)
    local spell = known[service.name]
    if not spell then
        return false
    end
    if rank and spell.rank then
        return spell.rank >= rank
    end
    return rank == nil and spell.rank == nil
end

-- How many levels above the character's a service may require and
-- still count as coming up soon.
local NEXT_LEVELS = 4

-- Where a trainer service stands for a character at a level. The saved
-- service type is from the visit and the character may have levelled
-- since, so the level decides: at or under it is ready now, up to four
-- levels over is the next few levels, the rest later. Without a level
-- the saved type stands.
local function serviceStatus(service, rank, known, level)
    if service.category == "used" or isKnown(known, service, rank) then
        return "known"
    end
    if service.category == "available" then
        return "now"
    end
    if type(level) == "number" and type(service.level) == "number" then
        if service.level <= level then
            return "now"
        elseif service.level <= level + NEXT_LEVELS then
            return "next"
        end
    end
    return "later"
end

-- The trainer's list in four groups, in display order: ready now, the
-- next few levels, later and already known. Each group lists its services by
-- level, then name, then rank (or by name with sort "name"), and totals
-- the copper it costs, with
-- missingCost set when a service had no cost to add; query
-- keeps only matching names. A service without a string name is skipped.
function Skills.TrainerGroups(record, query, sort)
    local level = type(record) == "table" and record.level or nil
    local groups = {
        { key = "now", services = {}, cost = 0, missingCost = false },
        { key = "next", services = {}, cost = 0, missingCost = false },
        { key = "later", services = {}, cost = 0, missingCost = false },
        { key = "known", services = {}, cost = 0, missingCost = false },
    }
    local byKey = {}
    for index = 1, #groups do
        byKey[groups[index].key] = groups[index]
    end
    local known = knownSpells(record)
    local source = trainerServices(record)
    for index = 1, #source do
        local service = source[index]
        if type(service) == "table" and type(service.name) == "string" and service.name ~= ""
            and Skills.MatchesSearch(service.name, query) then
            local rank = Skills.RankNumber(service.subText)
            local group = byKey[serviceStatus(service, rank, known, level)]
            group.services[#group.services + 1] = {
                name = service.name,
                subText = service.subText,
                rank = rank,
                icon = service.icon,
                level = service.level,
                cost = service.cost,
            }
            if type(service.cost) == "number" then
                group.cost = group.cost + service.cost
            else
                group.missingCost = true
            end
        end
    end
    for index = 1, #groups do
        table.sort(groups[index].services, comparator(sort))
    end
    return groups
end

-- One row per spell name the character knows: the highest known rank,
-- the highest rank the trainer listed (so "Rank 3/5" when it is known),
-- and the next rank the trainer sells with its level and cost, ready
-- when the character's level reaches it. Rows sort by the known rank's
-- level, then name (or by name with sort "name"), and carry their spell
-- book tab; query keeps only matching names.
function Skills.SpellRows(record, query, sort)
    local level = type(record) == "table" and record.level or nil
    local known = knownSpells(record)
    local topRank, nextRank = {}, {}
    local source = trainerServices(record)
    for index = 1, #source do
        local service = source[index]
        local name = type(service) == "table" and service.name or nil
        local rank = type(service) == "table" and Skills.RankNumber(service.subText) or nil
        local spell = name and known[name] or nil
        if spell and rank then
            if rank > (topRank[name] or 0) then
                topRank[name] = rank
            end
            if rank > (spell.rank or 0) and service.category ~= "used"
                and (not nextRank[name] or rank < nextRank[name].rank) then
                nextRank[name] = { rank = rank, level = service.level, cost = service.cost }
            end
        end
    end
    local rows = {}
    for name, spell in pairs(known) do
        if Skills.MatchesSearch(name, query) then
            local upcoming = nextRank[name]
            if upcoming then
                upcoming.ready = type(level) == "number" and type(upcoming.level) == "number"
                    and upcoming.level <= level
            end
            local maxRank = topRank[name]
            if spell.rank and (not maxRank or maxRank < spell.rank) then
                maxRank = spell.rank
            end
            rows[#rows + 1] = {
                name = name,
                spellID = spell.spellID,
                icon = spell.icon,
                rank = spell.rank,
                maxRank = maxRank,
                level = spell.level,
                line = spell.line,
                passive = spell.passive,
                nextRank = upcoming,
            }
        end
    end
    table.sort(rows, comparator(sort))
    return rows
end

-- The spell book tabs to show for a character, in book order: the saved
-- tab list, then any tab a spell names that the list lacks, so an older
-- save still shows its spells somewhere.
function Skills.SpellLines(record)
    local lines, seen = {}, {}
    local saved = type(record) == "table" and record.spellLines or nil
    if type(saved) == "table" then
        for index = 1, #saved do
            local entry = saved[index]
            if type(entry) == "table" and type(entry.name) == "string" and not seen[entry.name] then
                seen[entry.name] = true
                lines[#lines + 1] = { name = entry.name, icon = entry.icon }
            end
        end
    end
    local spells = type(record) == "table" and record.spells or nil
    if type(spells) == "table" then
        for index = 1, #spells do
            local line = type(spells[index]) == "table" and spells[index].line or nil
            if type(line) == "string" and not seen[line] then
                seen[line] = true
                lines[#lines + 1] = { name = line }
            end
        end
    end
    return lines
end

-- What a trainer visit unlocks first after the groups shown: the lowest
-- required level among the later services, how many unlock there and
-- what they cost together, with missingCost set when one had no cost.
-- nil when nothing is waiting.
function Skills.NextUnlock(groups)
    local later = groups[3]
    local first
    for index = 1, #later.services do
        local level = later.services[index].level
        if type(level) == "number" and (not first or level < first) then
            first = level
        end
    end
    if not first then
        return nil
    end
    local count, cost, missingCost = 0, 0, false
    for index = 1, #later.services do
        local service = later.services[index]
        if service.level == first then
            count = count + 1
            if type(service.cost) == "number" then
                cost = cost + service.cost
            else
                missingCost = true
            end
        end
    end
    return { level = first, count = count, cost = cost, missingCost = missingCost }
end

-- How many of the profession's recipes are known, and how many the
-- window listed. A profession without recipes counts as 0, 0.
function Skills.RecipeCounts(profession)
    local known, total = 0, 0
    if type(profession) == "table" and type(profession.recipes) == "table" then
        for index = 1, #profession.recipes do
            local entry = profession.recipes[index]
            if type(entry) == "table" and type(entry.recipeID) == "number" then
                total = total + 1
                if entry.learned == true then
                    known = known + 1
                end
            end
        end
    end
    return known, total
end
