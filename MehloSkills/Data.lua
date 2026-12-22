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
                    spellID = numberAtLeast(entry.spellID, 1),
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
-- old or damaged flag cannot leak in as something truthy. Every
-- recipe, learned or not, may carry the output item (out), basic
-- reagents (r), the icon, the grey skill (trivial), the craft
-- quantity (makes) and the requirements (needs). Only learned recipes
-- are expected to carry relative difficulty (diff). Each r entry must
-- have a positive numeric id and a positive integer qty; any malformed
-- entry drops the whole r. Each needs entry must have a non empty
-- string name and a numeric type.
local function sanitizeRecipes(source)
    local recipes = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.recipeID) == "number" then
                local clean = {
                    recipeID = entry.recipeID,
                    name = type(entry.name) == "string" and entry.name or nil,
                    learned = entry.learned == true,
                }
                if type(entry.out) == "number" and entry.out > 0 then
                    clean.out = entry.out
                end
                local diff = entry.diff
                if type(diff) == "number" and diff >= 0 and diff <= 3 and diff == math.floor(diff) then
                    clean.diff = diff
                end
                if type(entry.icon) == "number" and entry.icon > 0 then
                    clean.icon = entry.icon
                end
                if type(entry.trivial) == "number" and entry.trivial > 0 then
                    clean.trivial = entry.trivial
                end
                if type(entry.makes) == "number" and entry.makes > 1 then
                    clean.makes = entry.makes
                end
                if type(entry.needs) == "table" then
                    local cleanNeeds = {}
                    for ni = 1, #entry.needs do
                        local item = entry.needs[ni]
                        if type(item) == "table"
                            and type(item.name) == "string" and item.name ~= ""
                            and type(item.type) == "number" then
                            cleanNeeds[#cleanNeeds + 1] = { name = item.name, type = item.type }
                        end
                    end
                    if #cleanNeeds > 0 then
                        clean.needs = cleanNeeds
                    end
                end
                local r = entry.r
                if type(r) == "table" and #r > 0 then
                    local cleanR = {}
                    local valid = true
                    for ri = 1, #r do
                        local reagent = r[ri]
                        if type(reagent) == "table"
                            and type(reagent.id) == "number" and reagent.id > 0
                            and type(reagent.qty) == "number" and reagent.qty > 0
                            and reagent.qty == math.floor(reagent.qty) then
                            cleanR[#cleanR + 1] = { id = reagent.id, qty = reagent.qty }
                        else
                            valid = false
                            break
                        end
                    end
                    if valid then
                        clean.r = cleanR
                    end
                end
                recipes[#recipes + 1] = clean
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
                    skillAtScan = type(profession.skillAtScan) == "number" and profession.skillAtScan or nil,
                    max = type(profession.max) == "number" and profession.max or nil,
                    recipesSeen = type(profession.recipesSeen) == "number" and profession.recipesSeen or nil,
                    recipes = sanitizeRecipes(profession.recipes),
                    icon = numberAtLeast(profession.icon, 1),
                }
            end
        end
    end
    return professions
end

-- Talent data: an ok read keeps the config id, group spent points (only
-- numeric keys with non-negative values), group order, tree names (evidence
-- only, see Scan.ReadTalents) and the read time. An unavailable read
-- keeps the same fields with the old values. An unsupported client keeps
-- only the status (no groups or order).
local VALID_TALENT_STATUS = { ok = true, unavailable = true, unsupported = true }

local function sanitizeTalents(source)
    if type(source) ~= "table" then
        return nil
    end
    if type(source.status) ~= "string" or not VALID_TALENT_STATUS[source.status] then
        return nil
    end
    local talents = { status = source.status }
    if source.status == "unsupported" then
        return talents
    end
    talents.configID = type(source.configID) == "number" and source.configID or nil
    talents.at = type(source.at) == "number" and source.at or nil
    talents.order = {}
    if type(source.order) == "table" then
        for index = 1, #source.order do
            local gid = source.order[index]
            if type(gid) == "number" then
                talents.order[#talents.order + 1] = gid
            end
        end
    end
    talents.groups = {}
    if type(source.groups) == "table" then
        for gid, spent in pairs(source.groups) do
            if type(gid) == "number" and type(spent) == "number" and spent >= 0 and spent < math.huge then
                talents.groups[gid] = spent
            end
        end
    end
    -- Tree display names: evidence only, never used for build selection.
    -- Only numeric keys with string values up to 64 chars survive.
    talents.names = {}
    if type(source.names) == "table" then
        for gid, name in pairs(source.names) do
            if type(gid) == "number" and type(name) == "string"
                and name ~= "" and #name <= 64 then
                talents.names[gid] = name
            end
        end
    end
    if next(talents.names) == nil then
        talents.names = nil
    end
    return talents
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

-- Which stock the can-make list may draw from. The choice is read by the
-- canMakeUsing dropdown in the options panel.
local CAN_MAKE_USING = { bags = true, bankmail = true, all = true }

-- Valid window anchor points: the nine standard WoW frames anchors.
local ANCHOR_POINTS = {
    TOPLEFT = true,
    TOP = true,
    TOPRIGHT = true,
    LEFT = true,
    CENTER = true,
    RIGHT = true,
    BOTTOMLEFT = true,
    BOTTOM = true,
    BOTTOMRIGHT = true,
}

-- Accepts a valid anchor point name. Guarded with a type check because a
-- NaN or nil index must not raise an error when indexing the lookup.
function Skills.IsAnchorPoint(value)
    return type(value) == "string" and ANCHOR_POINTS[value] == true
end

-- A finite number greater than zero: sizes must be usable, not zero,
-- negative, NaN or infinite.
local function finitePositive(value)
    if type(value) == "number" and value > 0 and value < math.huge and value == value then
        return value
    end
    return nil
end

-- Any finite number: positions may be negative but must be real numbers,
-- not NaN or +/- infinity.
local function finiteNumber(value)
    if type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
        return value
    end
    return nil
end

local function sanitizeSettings(source)
    local settings = type(source) == "table" and source or {}
    if not SORTS[settings.sort] then
        settings.sort = "level"
    end
    if not GROUPINGS[settings.group] then
        settings.group = "school"
    end
    -- showRotation defaults to true; any non-boolean value becomes true.
    if type(settings.showRotation) ~= "boolean" then
        settings.showRotation = true
    end
    -- An old saved Can make now carries over into the new canMakeOnly;
    -- only a saved true counts.
    local carried = false
    if type(settings.canMakeOnly) ~= "boolean" then
        carried = settings.canMakeNow == true
        settings.canMakeOnly = carried
    end
    -- The old canMakeNow key is dropped so it never carries a stale meaning.
    settings.canMakeNow = nil
    -- canMakeUsing defaults to bags, bank and mail. An old filter that was
    -- on counted bags only, so it keeps doing that.
    if type(settings.canMakeUsing) ~= "string" or not CAN_MAKE_USING[settings.canMakeUsing] then
        settings.canMakeUsing = carried and "bags" or "bankmail"
    end
    -- The window size and position survive sanitization so the frame
    -- reopens where the player left it. A corrupted save must never reach
    -- the window code, which clamps to the screen at apply time, so only
    -- clean values pass through here.
    settings.windowWidth = finitePositive(settings.windowWidth)
    settings.windowHeight = finitePositive(settings.windowHeight)
    local point = settings.windowPoint
    if type(point) == "table"
        and Skills.IsAnchorPoint(point.point)
        and Skills.IsAnchorPoint(point.relPoint)
        and finiteNumber(point.x)
        and finiteNumber(point.y) then
        -- Rebuilt as a fresh table so unknown keys from a tampered save
        -- are dropped.
        settings.windowPoint = {
            point = point.point,
            relPoint = point.relPoint,
            x = point.x,
            y = point.y,
        }
    else
        settings.windowPoint = nil
    end
    return settings
end

-- Pets by "Family|Name". A pet without both is dropped, and a character
-- with none has no pets table.
local function sanitizePets(source)
    if type(source) ~= "table" then
        return nil
    end
    local pets = {}
    for key, pet in pairs(source) do
        if type(key) == "string" and type(pet) == "table"
            and type(pet.name) == "string" and type(pet.family) == "string" then
            local points
            if type(pet.points) == "table" and type(pet.points.total) == "number"
                and type(pet.points.used) == "number" then
                points = { total = pet.points.total, used = pet.points.used }
            end
            pets[key] = {
                name = pet.name,
                family = pet.family,
                level = numberAtLeast(pet.level, 1),
                loyalty = type(pet.loyalty) == "string" and pet.loyalty or nil,
                points = points,
                abilities = sanitizeSpells(pet.abilities),
                seen = type(pet.seen) == "number" and pet.seen or 0,
            }
        end
    end
    return next(pets) and pets or nil
end

-- The last Beast Training list: { seen, pet, level, services }.
local function sanitizePetTrainer(source)
    if type(source) ~= "table" or type(source.seen) ~= "number" then
        return nil
    end
    local services = sanitizeServices(source.services)
    if #services == 0 then
        return nil
    end
    return {
        seen = source.seen,
        pet = type(source.pet) == "string" and source.pet or nil,
        level = numberAtLeast(source.level, 1),
        services = services,
    }
end

-- The last pet trainer NPC's list: { seen, services }, priced in copper.
local function sanitizePetSkills(source)
    if type(source) ~= "table" or type(source.seen) ~= "number" then
        return nil
    end
    local services = sanitizeServices(source.services)
    if #services == 0 then
        return nil
    end
    return { seen = source.seen, services = services }
end

-- Grimoires: { seen, items = { { name, rank, level, cost, icon } } }.
local function sanitizeGrimoires(source)
    if type(source) ~= "table" then
        return nil
    end
    local grimoires = { items = {} }
    if type(source.seen) == "number" then
        grimoires.seen = source.seen
    end
    if type(source.items) == "table" then
        for index = 1, #source.items do
            local entry = source.items[index]
            if type(entry) == "table" and type(entry.name) == "string" then
                grimoires.items[#grimoires.items + 1] = {
                    name = entry.name,
                    rank = type(entry.rank) == "number" and entry.rank or nil,
                    level = numberAtLeast(entry.level, 1),
                    cost = numberAtLeast(entry.cost, 0),
                    icon = numberAtLeast(entry.icon, 1),
                }
            end
        end
    end
    if #grimoires.items == 0 then
        return nil
    end
    return grimoires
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
    if type(record.faction) ~= "string" then
        record.faction = nil
    end
    if type(record.zone) ~= "string" or record.zone == "" then
        record.zone = nil
    end
    if type(record.lastSeen) ~= "number" then
        record.lastSeen = 0
    end
    record.spells = sanitizeSpells(record.spells)
    record.spellLines = sanitizeSpellLines(record.spellLines)
    record.trainer = sanitizeTrainer(record.trainer)
    record.professions = sanitizeProfessions(record.professions)
    record.talents = sanitizeTalents(record.talents)
    record.pets = sanitizePets(record.pets)
    record.petTrainer = sanitizePetTrainer(record.petTrainer)
    record.petSkills = sanitizePetSkills(record.petSkills)
    record.grimoires = sanitizeGrimoires(record.grimoires)
    local rb = record.rotationBuild
    if type(rb) ~= "string" or #rb < 1 or #rb > 32 then
        record.rotationBuild = nil
    end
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

    -- Collect superseded info: a known group service is superseded when
    -- the character knows a strictly higher rank of the same spell name.
    local function isSuperseded(service, rank, spellsByName)
        if not rank then
            return false
        end
        local spell = spellsByName[service.name]
        if not spell or not spell.rank then
            return false
        end
        return spell.rank > rank
    end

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
                spellID = service.spellID,
                superseded = (group.key == "known" and isSuperseded(service, rank, known)) or nil,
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

-- The character's pets, the most recently seen first, then by name.
function Skills.Pets(record)
    local pets = {}
    local source = type(record) == "table" and record.pets or nil
    for _, pet in pairs(type(source) == "table" and source or {}) do
        pets[#pets + 1] = pet
    end
    table.sort(pets, function(a, b)
        if a.seen ~= b.seen then
            return a.seen > b.seen
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.family < b.family
    end)
    return pets
end

-- The highest known rank of each ability, across these pets.
local function abilitiesByName(pets)
    local known = {}
    for index = 1, #pets do
        for _, ability in ipairs(pets[index].abilities) do
            local rank = Skills.RankNumber(ability.rank)
            local best = ability.name and known[ability.name]
            if ability.name and (not best or (rank or 0) > (best.rank or 0)) then
                known[ability.name] = { rank = rank }
            end
        end
    end
    return known
end

-- The services in four groups, in display order; classify names a
-- service's group, and points says its cost is in training points.
local function serviceGroups(services, query, sort, points, classify)
    local groups = {}
    local byKey = {}
    for _, key in ipairs({ "now", "next", "later", "known" }) do
        local group = { key = key, services = {}, cost = 0, missingCost = false }
        groups[#groups + 1] = group
        byKey[key] = group
    end
    for index = 1, #services do
        local service = services[index]
        if Skills.MatchesSearch(service.name, query) then
            local rank = service.rank or Skills.RankNumber(service.subText)
            local group = byKey[classify(service, rank)]
            group.points = points
            group.services[#group.services + 1] = {
                name = service.name,
                rank = rank,
                icon = service.icon,
                level = service.level,
                cost = service.cost,
                spellID = service.spellID,
                points = points,
            }
            if service.cost then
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

-- What pets can be taught, in the same four groups as TrainerGroups. A
-- hunter's list is the last Beast Training window, judged by that one
-- pet: its abilities, level and points, with costs in training points.
-- A warlock's is the last grimoires seen on sale, judged by the
-- character's level and every minion, with costs in copper.
function Skills.PetTraining(record, query, sort)
    if type(record) ~= "table" then
        return serviceGroups({})
    end
    local services, level, known, pointsLeft = {}, record.level, {}, nil
    local hunter = record.class == "HUNTER"
    if hunter and record.petTrainer then
        local pet = record.pets and record.pets[record.petTrainer.pet] or nil
        services = record.petTrainer.services
        level = pet and pet.level or record.petTrainer.level
        known = abilitiesByName({ pet })
        pointsLeft = pet and pet.points and pet.points.total - pet.points.used or nil
    elseif record.class == "WARLOCK" and record.grimoires then
        services = record.grimoires.items
        known = abilitiesByName(Skills.Pets(record))
    end
    return serviceGroups(services, query, sort, hunter, function(service, rank)
        local key = serviceStatus(service, rank, known, level)
        -- "Available" at the window does not mean affordable: points
        -- are spent and earned between visits.
        if key == "now" and pointsLeft and service.cost and service.cost > pointsLeft then
            key = "next"
        end
        return key
    end)
end

-- What a pet trainer sells the hunter, in the same four groups, judged
-- by the hunter's level, with costs in copper. Beast Training lists
-- every rank the hunter has learned, so a rank it names is known; a
-- higher rank there does not mean this one was bought.
function Skills.PetSkillGroups(record, query, sort)
    if type(record) ~= "table" or record.class ~= "HUNTER" or not record.petSkills then
        return serviceGroups({})
    end
    local learned = {}
    for _, service in ipairs(record.petTrainer and record.petTrainer.services or {}) do
        local rank = Skills.RankNumber(service.subText)
        if rank then
            learned[service.name .. ":" .. rank] = true
        end
    end
    return serviceGroups(record.petSkills.services, query, sort, nil, function(service, rank)
        if rank and learned[service.name .. ":" .. rank] then
            return "known"
        end
        return serviceStatus(service, rank, {}, record.level)
    end)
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

-- The current talent data status for a record: ok, unavailable, unsupported
-- or nil when the record has no talent data saved.
function Skills.TalentStatus(record)
    local talents = type(record) == "table" and record.talents or nil
    if type(talents) ~= "table" then
        return nil
    end
    return talents.status
end

-- Available build choices for a class, with "Auto" first. Returns a list
-- of { key, label } pairs; empty when the class has no rotation data.
function Skills.RotationBuildChoices(rotations, classToken)
    local choices = {}
    local classData = rotations and rotations.classes and rotations.classes[classToken]
    if not classData or not classData.builds then
        return choices
    end
    choices[#choices + 1] = { key = "auto", label = "Auto" }
    for _, build in ipairs(classData.builds) do
        choices[#choices + 1] = { key = build.key, label = build.label }
    end
    return choices
end

-- Map a shapeshift form id to a form name: "cat" for 1, "bear" for 5
-- and 8. The ids come from the game's shapeshift form id
-- (GetShapeshiftFormID), the call the game's own UI uses with
-- DRUID_CAT_FORM and DRUID_BEAR_FORM; the ids are unverified in game.
-- nil for anything else, including non-numbers.
function Skills.FormName(id)
    if type(id) ~= "number" then
        return nil
    end
    if id == 1 then
        return "cat"
    end
    if id == 5 or id == 8 then
        return "bear"
    end
    return nil
end

-- The current form name from a getter. Fail closed: returns nil when
-- getter is not a function, when calling it fails, or when the id maps
-- to no known form. Never returns a form it cannot prove.
function Skills.CurrentForm(getter)
    if type(getter) ~= "function" then
        return nil
    end
    local ok, id = pcall(getter)
    if not ok then
        return nil
    end
    return Skills.FormName(id)
end

-- Select a build given a class's rotation data, the saved talents and
-- a manual key. Returns the build and the selection method: "manual",
-- "auto" or "start". A build with an empty or missing match table never
-- auto-matches. Talents with status "unsupported" or nil always fall
-- back to start. "unavailable" uses the kept points.
function Skills.SelectBuild(classData, talents, manualKey)
    if type(classData) ~= "table" then
        return nil, "start"
    end
    local talentsOk = type(talents) == "table" and talents.status ~= "unsupported"
    local groups = talentsOk and talents.groups or nil
    local order = talentsOk and talents.order or nil

    -- Manual override: if manualKey is a string other than "auto" and
    -- matches a build key, use it.
    if type(manualKey) == "string" and manualKey ~= "auto" and #manualKey > 0 then
        if classData.builds then
            for _, build in ipairs(classData.builds) do
                if build.key == manualKey then
                    return build, "manual"
                end
            end
        end
    end

    -- Auto: first build whose match rules all hold.
    if talentsOk and groups and order and classData.builds then
        for _, build in ipairs(classData.builds) do
            local match = build.match
            if type(match) == "table" and #match > 0 then
                local allHold = true
                for _, rule in ipairs(match) do
                    local gid = order[rule.group]
                    if type(gid) ~= "number" then
                        allHold = false
                    else
                        local spent = groups[gid] or 0
                        if type(rule.min) == "number" and spent < rule.min then
                            allHold = false
                        end
                        if rule.most then
                            for otherIndex, otherGid in ipairs(order) do
                                if otherIndex ~= rule.group then
                                    local otherSpent = groups[otherGid] or 0
                                    if spent <= otherSpent then
                                        allHold = false
                                        break
                                    end
                                end
                            end
                        end
                    end
                    if not allHold then
                        break
                    end
                end
                if allHold then
                    return build, "auto"
                end
            end
        end
    end

    -- Fall back to the start build.
    local start = classData.start
    if type(start) ~= "table" then
        return nil, "start"
    end
    return start, "start"
end

-- The rotation priority list for a character record. Returns nil when
-- the class has no rotation data. options accepts:
--   rotations - the rotations table (defaults to ns.Rotations)
--   nameOf - function(spellID) -> localized name or nil
--   locale - locale string (default "enUS")
--   level - override the record's level
--   form - the current shapeshift form ("cat" or "bear" or nil)
--
-- Form-aware builds: a build may carry byForm = true, in which case
-- each of its bands carries form = "cat" or form = "bear". For such a
-- build, a form of "cat" or "bear" narrows the result to the bands of
-- that form (any other form shows nothing); the previous-band fallback
-- stays within the filtered bands and never falls back to the start
-- build. Builds without byForm behave exactly as before; the start
-- build is never byForm.
--
-- Advice steps: a step may carry always = true (an advice step with no
-- spell, shown at its position regardless of the spellbook, text from
-- its name). An always step never counts toward the core check.
function Skills.RotationFor(record, options)
    if type(record) ~= "table" then
        return nil
    end
    local opts = type(options) == "table" and options or {}
    local rotations = opts.rotations or ns.Rotations
    local nameOf = opts.nameOf
    local locale = type(opts.locale) == "string" and opts.locale or "enUS"
    local level = type(opts.level) == "number" and opts.level or record.level
    -- A record with no numeric level cannot be compared against the
    -- band limits below, so answer nil instead of raising.
    if type(level) ~= "number" then
        return nil
    end

    if not rotations or not rotations.classes then
        return nil
    end
    local classToken = record.class
    local classData = rotations.classes[classToken]
    if not classData then
        return nil
    end

    -- Select a build.
    local talents = record.talents
    local manualKey = record.rotationBuild
    local build, how = Skills.SelectBuild(classData, talents, manualKey)
    if not build then
        return nil
    end

    -- Form-aware builds: narrow to the bands of the requested form. Any
    -- other form (or none) shows nothing for such a build.
    if build.byForm then
        if opts.form ~= "cat" and opts.form ~= "bear" then
            return nil
        end
        local filtered = {}
        for _, band in ipairs(build.bands or {}) do
            if band.form == opts.form then
                filtered[#filtered + 1] = band
            end
        end
        local narrowed = {}
        for key, value in pairs(build) do
            narrowed[key] = value
        end
        narrowed.bands = filtered
        narrowed.byForm = true
        build = narrowed
    end

    -- Build the set of known spell names from the record's spells.
    local known = {}
    if type(record.spells) == "table" then
        for _, entry in ipairs(record.spells) do
            local name = type(entry) == "table" and entry.name or nil
            if type(name) == "string" and name ~= "" then
                local existing = known[name]
                local r = Skills.RankNumber(entry.rank)
                local rank = r or 0
                if not existing or rank > (existing.rank or 0) then
                    known[name] = {
                        name = name,
                        spellID = entry.spellID,
                        rank = rank,
                        icon = entry.icon,
                    }
                end
            end
        end
    end

    -- Resolve a single step to known status.
    local function stepKnown(step)
        -- An always step is advice with no spell: it shows at its
        -- position regardless of the spellbook.
        if step.always then
            return true, nil, step.name, nil
        end
        local ids = type(step.spell) == "table" and step.spell or (step.spell and { step.spell } or nil)
        local names = type(step.name) == "table" and step.name or (step.name and { step.name } or nil)
        local canMatchByName = locale == "enUS" or locale == "enGB"

        if ids then
            for idx, id in ipairs(ids) do
                local resolved
                if type(nameOf) == "function" then
                    resolved = nameOf(id)
                end
                if not resolved then
                    if canMatchByName and names and type(names[idx]) == "string" then
                        resolved = names[idx]
                    end
                end
                if resolved and known[resolved] then
                    return true, id, resolved, known[resolved].icon
                end
            end
        end

        -- Name-only match (no spell id).
        if canMatchByName and names then
            for _, n in ipairs(names) do
                local info = known[n]
                if info then
                    return true, names[1], n, info.icon
                end
            end
        end

        return false, nil, nil, nil
    end

    -- Format display text for a step.
    -- When a step has spell ids and nameOf resolves them, the display
    -- uses the resolved (localized) name for each known alternative.
    -- Otherwise the English name from the data is shown.
    local function stepDisplayText(step, knownNames)
        local names = type(step.name) == "table" and step.name or nil
        local stepIds = step.spell and (type(step.spell) == "table" and step.spell or { step.spell }) or nil

        -- Single name form: try nameOf when a spell id is available.
        if not names then
            local localized
            if stepIds and stepIds[1] and type(nameOf) == "function" then
                localized = nameOf(stepIds[1])
            end
            if type(localized) == "string" and localized ~= "" then
                return localized
            end
            return step.name
        end

        -- Collect which alternatives are known, in listed order.
        -- Use the localized name for a step that resolved one.
        local shown = {}
        for idx, n in ipairs(names) do
            -- Resolve the localized name for this alternative when available.
            local displayName = n
            if stepIds and stepIds[idx] and type(nameOf) == "function" then
                local localized = nameOf(stepIds[idx])
                if type(localized) == "string" and localized ~= "" then
                    displayName = localized
                end
            end
            if knownNames[displayName] then
                shown[#shown + 1] = displayName
            end
        end

        if #shown == 0 then
            return names[1]
        end
        return table.concat(shown, " / ")
    end

    -- Find the right band.
    local startBuild = classData.start
    local function findBand(buildObj, lvl)
        if not buildObj or not buildObj.bands then
            return nil, nil
        end
        for index, band in ipairs(buildObj.bands) do
            if lvl >= band.from and lvl <= band.to then
                return band, index
            end
        end
        return nil, nil
    end

    -- Check if every core step in a list is known.
    local function bandUsable(band)
        if not band then
            return false
        end
        local single = band.single or {}
        for _, step in ipairs(single) do
            -- An always step is advice, never part of the core check.
            if step.core and not step.always then
                local ok = stepKnown(step)
                if not ok then
                    return false
                end
            end
        end
        return true
    end

    -- Find the previous band in the same build (one band down).
    local function previousBand(buildObj, bandIndex)
        if bandIndex and bandIndex > 1 and buildObj and buildObj.bands then
            return buildObj.bands[bandIndex - 1], bandIndex - 1
        end
        return nil, nil
    end

    local simplified = false
    local basics = false
    local band, bandIndex = findBand(build, level)
    local resultBuild = build
    local resultHow = how

    -- For the start build, always use its band.
    if build.key == "start" then
        basics = true
        if not bandUsable(band) then
            return nil
        end
    else
        if not bandUsable(band) then
            local prev, prevIndex = previousBand(build, bandIndex)
            if bandUsable(prev) then
                band = prev
                bandIndex = prevIndex
                simplified = true
            elseif build.byForm then
                -- Form-aware builds never fall back to the start build:
                -- within the filtered form there is nothing to show.
                return nil
            else
                -- Fall back to the start build.
                basics = true
                simplified = false
                local startBand = findBand(startBuild, level)
                if bandUsable(startBand) then
                    band = startBand
                    resultBuild = startBuild
                    resultHow = "start"
                else
                    return nil
                end
            end
        end
    end

    -- Build the known set of step names for either-or display.
    local knownNames = {}
    for name, info in pairs(known) do
        knownNames[name] = info
    end

    -- Filter steps: keep only known ones.
    local function filterSteps(steps)
        local out = {}
        if not steps then
            return out
        end
        for _, step in ipairs(steps) do
            local ok, firstId, _, firstIcon = stepKnown(step)
            if ok then
                local text = stepDisplayText(step, knownNames)
                out[#out + 1] = {
                    text = text,
                    spellID = firstId,
                    icon = firstIcon,
                    note = step.note,
                }
            end
            -- Unknown steps drop entirely.
        end
        return out
    end

    local single = filterSteps(band.single)
    local aoe = filterSteps(band.aoe)

    -- Build the title.
    local strings = rotations.strings or {}
    local function lookup(key)
        if type(key) ~= "string" then
            return key
        end
        local found = strings[key]
        if type(found) == "string" then
            return found
        end
        return key
    end

    local title
    if basics then
        title = "Priority (basics)"
    else
        local label = lookup(build.label)
        if simplified then
            title = "Priority (" .. label .. ", level " .. tostring(level) .. "; simplified)"
        else
            title = "Priority (" .. label .. ", level " .. tostring(level) .. ")"
        end
    end

    -- Check stale/unsupported.
    local talentStatus = Skills.TalentStatus(record)

    return {
        title = title,
        build = resultBuild,
        how = resultHow,
        band = band,
        simplified = simplified,
        basics = basics,
        single = single,
        aoe = aoe,
        stale = talentStatus == "unavailable",
        unsupported = talentStatus == "unsupported",
        talentsAt = type(talents) == "table" and talents.at or nil,
    }
end

-- Maps a research-ledger publisher code to the key of the publisher that
-- owns it, so two codes of one owner count once. The owner of wowtbc.gg
-- is unknown so it never decides a count, and games.gg mirrors another
-- publisher, so neither appears here and their codes never count.
local PUBLISHER_OF = {
    WT = "WT",
    CC = "CC",
    GF = "GF",
    KL = "KL",
    WGG = "WOWGG",
    IVG = "WOWGG",
    IV = "WOWGG",
    MG = "METHOD",
    ME = "METHOD",
    WH = "HANDBOOK",
    HB = "HANDBOOK",
}

-- Counts distinct independent publishers among the given source codes.
-- Unknown codes (TBC, GG, RB, MOB, anything not in PUBLISHER_OF) never
-- count. For a Warlock, the CC code is treated as WT because the two
-- Warlock pages are near copies, so together they are one publisher.
function Skills.IndependentCount(sources, classToken)
    if type(sources) ~= "table" then
        return 0
    end
    local seen = {}
    local count = 0
    for _, entry in ipairs(sources) do
        if type(entry) == "string" then
            local owner = PUBLISHER_OF[entry]
            if owner then
                if classToken == "WARLOCK" and owner == "CC" then
                    owner = "WT"
                end
                if not seen[owner] then
                    seen[owner] = true
                    count = count + 1
                end
            end
        end
    end
    return count
end

-- Skills.SequenceFor(query, options) answers a plain query with the
-- sourced sequence for one band. It never reads a spellbook, and it
-- returns nil whenever a rule below fails, so a caller stays silent.
function Skills.SequenceFor(query, options)
    if type(query) ~= "table" then
        return nil
    end
    local classToken = query.class
    if type(classToken) ~= "string" then
        return nil
    end
    local level = query.level
    if type(level) ~= "number" then
        return nil
    end
    level = math.floor(level)
    if level < 1 then
        return nil
    end

    local opts = type(options) == "table" and options or {}
    local rotations = opts.rotations or ns.Rotations
    if type(rotations) ~= "table" or type(rotations.classes) ~= "table" then
        return nil
    end
    local classData = rotations.classes[classToken]
    if type(classData) ~= "table" then
        return nil
    end

    -- Normalize a label or key: lowercase, non-word characters removed.
    -- Returns "" when the input is not a string.
    local function normalize(text)
        if type(text) ~= "string" then
            return ""
        end
        local out = string.gsub(string.lower(text), "[^%w]", "")
        return out
    end

    -- Choose the build.
    local startBuild = classData.start
    local chosen
    if type(query.build) == "string" and query.build ~= "" then
        if query.build == "start" then
            chosen = startBuild
        else
            for _, build in ipairs(classData.builds or {}) do
                if type(build) == "table" and build.key == query.build then
                    chosen = build
                    break
                end
            end
            if not chosen then
                return nil
            end
        end
    elseif type(query.tree) == "string" and query.tree ~= "" then
        local wanted = normalize(query.tree)
        for _, build in ipairs(classData.builds or {}) do
            if type(build) == "table"
                and (normalize(build.label) == wanted or normalize(build.key) == wanted) then
                chosen = build
                break
            end
        end
        if not chosen then
            chosen = startBuild
        end
    else
        chosen = startBuild
    end
    if type(chosen) ~= "table" then
        return nil
    end
    if chosen.byForm then
        return nil
    end

    -- Find the band covering the level.
    local function bandAt(build)
        if type(build) ~= "table" then
            return nil
        end
        for _, band in ipairs(build.bands or {}) do
            if type(band) == "table"
                and type(band.from) == "number" and type(band.to) == "number"
                and band.from <= level and level <= band.to then
                return band
            end
        end
        return nil
    end

    local band = bandAt(chosen)
    local basics = (chosen == startBuild)
    if band == nil and chosen ~= startBuild and type(startBuild) == "table" then
        band = bandAt(startBuild)
        if band then
            chosen = startBuild
            basics = true
        end
    end
    if band == nil then
        return nil
    end

    -- The band needs at least three independent publishers.
    if Skills.IndependentCount(band.sources, classToken) < 3 then
        return nil
    end

    -- Collect kept steps from a list of steps.
    local function collect(steps)
        local list = {}
        for _, step in ipairs(steps or {}) do
            if type(step) == "table" then
                local own = step.sources
                local judged = own
                if own == nil then
                    judged = band.sources
                end
                if Skills.IndependentCount(judged, classToken) >= 3 then
                    local text
                    if type(step.name) == "table" then
                        text = table.concat(step.name, " / ")
                    else
                        text = step.name
                    end
                    if type(text) == "string" and text ~= "" then
                        local spell
                        if type(step.spell) == "table" then
                            spell = step.spell[1]
                        elseif type(step.spell) == "number" then
                            spell = step.spell
                        else
                            spell = nil
                        end
                        list[#list + 1] = {
                            name = text,
                            note = step.note,
                            spell = spell,
                        }
                    end
                end
            end
        end
        return list
    end

    local single = collect(band.single)
    local aoe = collect(band.aoe)

    -- Pull steps judge their own sources only: a step with none is never
    -- shown, because the band's list does not say who named the pull.
    local function collectPull(steps)
        local list = {}
        if type(steps) ~= "table" then
            return list
        end
        for _, step in ipairs(steps) do
            if type(step) == "table"
                and type(step.name) == "string" and step.name ~= ""
                and type(step.sources) == "table"
                and Skills.IndependentCount(step.sources, classToken) >= 3 then
                local spell = nil
                if type(step.spell) == "number" then
                    spell = step.spell
                end
                list[#list + 1] = { name = step.name, note = step.note, spell = spell }
            end
        end
        return list
    end
    local pull = collectPull(band.pull)
    if #single == 0 then
        return nil
    end

    return {
        schema = 1,
        class = classToken,
        build = chosen.key,
        buildLabel = chosen.label,
        from = band.from,
        to = band.to,
        basics = basics,
        checked = (band.checked == true),
        single = single,
        aoe = aoe,
        pull = pull,
    }
end

-- Mehlo Gear resolves this global at render time; it must not depend on
-- this addon beyond this plain table-returning hook.
_G.MehloSkills_RotationFor = function(query)
    return Skills.SequenceFor(query)
end
