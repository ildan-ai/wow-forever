local _, ns = ...

local Skills = {}
ns.Skills = Skills

-- Spell entries: only well formed ones survive a repair.
local function sanitizeSpells(source)
    local spells = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.spellID) == "number" then
                spells[#spells + 1] = {
                    spellID = entry.spellID,
                    name = type(entry.name) == "string" and entry.name or nil,
                }
            end
        end
    end
    return spells
end

-- Trainer services: name, rank line, category, required level and
-- copper cost, kept as plain values.
local function sanitizeServices(source)
    local services = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.name) == "string" then
                services[#services + 1] = {
                    name = entry.name,
                    subText = type(entry.subText) == "string" and entry.subText or nil,
                    category = type(entry.category) == "string" and entry.category or nil,
                    level = type(entry.level) == "number" and entry.level or nil,
                    cost = type(entry.cost) == "number" and entry.cost or nil,
                }
            end
        end
    end
    return services
end

local function sanitizeTrainer(source)
    local trainer = { services = {} }
    if type(source) == "table" then
        if type(source.seen) == "number" then
            trainer.seen = source.seen
        end
        trainer.services = sanitizeServices(source.services)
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
    if type(db.version) ~= "number" then
        db.version = 1
    end
    return db
end

-- Trainer services in one category, sorted by required level and then
-- by name, so the same list always reads the same way.
local function servicesInCategory(record, category)
    local services = {}
    local trainer = type(record) == "table" and record.trainer or nil
    local source = type(trainer) == "table" and trainer.services or nil
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and entry.category == category then
                services[#services + 1] = {
                    name = entry.name,
                    subText = entry.subText,
                    category = entry.category,
                    level = entry.level,
                    cost = entry.cost,
                }
            end
        end
    end
    table.sort(services, function(a, b)
        local aLevel = a.level or math.huge
        local bLevel = b.level or math.huge
        if aLevel ~= bLevel then
            return aLevel < bLevel
        end
        return (a.name or "") < (b.name or "")
    end)
    return services
end

-- What the trainer can teach now.
function Skills.Learnable(record)
    return servicesInCategory(record, "available")
end

-- What a few more levels will unlock.
function Skills.Upcoming(record)
    return servicesInCategory(record, "unavailable")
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
