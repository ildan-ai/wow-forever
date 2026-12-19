local _, ns = ...

local PlanPicks = {}
ns.PlanPicks = PlanPicks

-- The saved choices for the Plan tab: which characters' professions the
-- plan covers and how many levels a plan spans. A pure index over the
-- saved data: the module reads no globals and touches no UI, so tests
-- can load it standalone.

-- The levels a plan may span and the choice a fresh install gets.
PlanPicks.CHOICES = { 5, 10, 20, 50 }
PlanPicks.DEFAULT = 20

-- True only when n is one of the offered choices, compared with == so
-- a numeric string never passes as a level count.
local function isChoice(n)
    for _, choice in ipairs(PlanPicks.CHOICES) do
        if n == choice then
            return true
        end
    end
    return false
end

-- The saved level count when it is a real choice, else the default.
function PlanPicks.Levels(settings)
    if type(settings) == "table" and isChoice(settings.planLevels) then
        return settings.planLevels
    end
    return PlanPicks.DEFAULT
end

-- Store a level count. Only a real choice on a real settings table is
-- saved, so a refused call changes nothing at all.
function PlanPicks.SetLevels(settings, n)
    if type(settings) ~= "table" or not isChoice(n) then
        return false
    end
    settings.planLevels = n
    return true
end

-- True only when the profession yields a non empty step list. The
-- steps source is a function that may be missing, return nil or
-- error, so every failure path collapses to a plain false.
function PlanPicks.HasSteps(stepsFn, profession)
    if type(stepsFn) ~= "function" then
        return false
    end
    local ok, list = pcall(stepsFn, profession)
    if not ok or type(list) ~= "table" then
        return false
    end
    return #list > 0
end

-- True only when guid names a saved character and profession is a
-- saved profession of that character. Shared by the read and write
-- paths so both accept exactly the same shapes.
local function isSavedProfession(skills, guid, profession)
    if type(guid) ~= "string" or type(profession) ~= "string" then
        return false
    end
    local characters = skills.characters
    if type(characters) ~= "table" then
        return false
    end
    local record = characters[guid]
    if type(record) ~= "table" then
        return false
    end
    local professions = record.professions
    if type(professions) ~= "table" then
        return false
    end
    return type(professions[profession]) == "table"
end

-- The first use default for one guid: every saved profession with a
-- step list, sorted ascending. No guid or no saved record means no
-- picks at all.
local function defaultPicks(skills, loggedGuid, stepsFn)
    local out = {}
    if type(loggedGuid) ~= "string" or type(skills.characters) ~= "table" then
        return out
    end
    local record = skills.characters[loggedGuid]
    if type(record) ~= "table" or type(record.professions) ~= "table" then
        return out
    end
    local names = {}
    for name, value in pairs(record.professions) do
        if type(name) == "string" and type(value) == "table"
            and PlanPicks.HasSteps(stepsFn, name) then
            names[#names + 1] = name
        end
    end
    table.sort(names, function(a, b)
        return a < b
    end)
    for _, name in ipairs(names) do
        out[#out + 1] = { guid = loggedGuid, profession = name }
    end
    return out
end

-- The picks the Plan tab shows, as a fresh array of fresh tables. A
-- saved list is filtered to picks that still name a real saved
-- profession, keeping the first of any duplicate; anything damaged
-- falls back to the first use default. Never writes to settings.
function PlanPicks.Active(settings, skills, loggedGuid, stepsFn)
    local out = {}
    if type(skills) ~= "table" or type(skills.characters) ~= "table" then
        return out
    end
    if type(settings) == "table" and type(settings.planPicks) == "table" then
        -- Duplicates keep the first, so each pair is remembered by key.
        local seen = {}
        for _, pick in ipairs(settings.planPicks) do
            if type(pick) == "table"
                and type(pick.guid) == "string"
                and type(pick.profession) == "string"
                and isSavedProfession(skills, pick.guid, pick.profession) then
                local key = pick.guid .. "\1" .. pick.profession
                if not seen[key] then
                    seen[key] = true
                    out[#out + 1] = { guid = pick.guid, profession = pick.profession }
                end
            end
        end
        return out
    end
    -- Nothing saved, or the saved list is damaged: the default applies.
    return defaultPicks(skills, loggedGuid, stepsFn)
end

-- Add or remove one pick in the saved list. Reading through Active
-- first means the first use default is materialized as it stood, so a
-- later removal cannot silently resurrect it.
function PlanPicks.Set(settings, skills, loggedGuid, stepsFn, guid, profession, on)
    if type(settings) ~= "table" or type(skills) ~= "table" then
        return false
    end
    if on ~= true and on ~= false then
        return false
    end
    local list = PlanPicks.Active(settings, skills, loggedGuid, stepsFn)
    -- Where the pick sits in the list, if anywhere.
    local at = nil
    for i, pick in ipairs(list) do
        if pick.guid == guid and pick.profession == profession then
            at = i
        end
    end
    if on == true then
        if at then
            return false
        end
        if not isSavedProfession(skills, guid, profession)
            or not PlanPicks.HasSteps(stepsFn, profession) then
            return false
        end
        list[#list + 1] = { guid = guid, profession = profession }
    else
        if not at then
            return false
        end
        table.remove(list, at)
    end
    -- A fresh array of fresh tables, so no shared references leak into
    -- the save. An empty list is stored as an empty table, which keeps
    -- the first use default from coming back.
    local stored = {}
    for _, pick in ipairs(list) do
        stored[#stored + 1] = { guid = pick.guid, profession = pick.profession }
    end
    settings.planPicks = stored
    return true
end
