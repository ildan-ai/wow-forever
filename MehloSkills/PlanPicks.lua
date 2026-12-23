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
-- saved, so a refused call changes nothing at all. On a valid choice a
-- new level count also re-aims every active pick, because the goal of
-- a pick is the skill it was checked at plus the level count, so a
-- new count means a new goal for the same skill.
function PlanPicks.SetLevels(settings, n, skills, loggedGuid, stepsFn)
    if type(settings) ~= "table" or not isChoice(n) then
        return false
    end
    settings.planLevels = n
    if type(skills) ~= "table" then
        return true
    end
    -- Active materializes the first use default, so a first use gets
    -- saved here too instead of staying virtual.
    local picks = PlanPicks.Active(settings, skills, loggedGuid, stepsFn)
    for _, pick in ipairs(picks) do
        local skill = PlanPicks.SkillNow(skills, pick.guid, pick.profession)
        if skill then
            pick.goal = skill + n
        else
            pick.goal = nil
        end
    end
    -- A pick whose skill is unknown keeps no goal, and an empty list
    -- is only stored when something was saved before.
    if #picks >= 1 or type(settings.planPicks) == "table" then
        settings.planPicks = picks
    end
    return true
end

-- True when the profession yields a non empty step list, or when
-- GatherData covers it: a profession has steps when the steps source
-- lists some or GatherData covers it. The steps source is a function
-- that may be missing, return nil or error, so every failure path
-- collapses to a plain false.
function PlanPicks.HasSteps(stepsFn, profession)
    if type(stepsFn) ~= "function" then
        return false
    end
    if type(ns.GatherData) == "table" and ns.GatherData.Has(profession) == true then
        return true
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

-- The skill a character has in a profession right now, as a whole
-- number. Any damaged shape on the way in gives nil instead of an
-- error, so callers never need to guard.
function PlanPicks.SkillNow(skills, guid, profession)
    if type(skills) ~= "table" then
        return nil
    end
    local characters = skills.characters
    if type(characters) ~= "table" then
        return nil
    end
    local record = characters[guid]
    if type(record) ~= "table" then
        return nil
    end
    local professions = record.professions
    if type(professions) ~= "table" then
        return nil
    end
    local data = professions[profession]
    if type(data) ~= "table" then
        return nil
    end
    local skill = data.skill
    -- NaN fails its own equality test and the infinities fail the
    -- range check, so only a finite whole number counts.
    if type(skill) ~= "number" or skill ~= skill
        or skill == math.huge or skill == -math.huge or skill < 0 then
        return nil
    end
    return math.floor(skill)
end

-- True only for a saved goal that is a whole number in range. NaN
-- fails its own equality test, the infinities fail the range check
-- and a fractional value fails the floor check.
local function validGoal(g)
    if type(g) ~= "number" or g ~= g
        or g == math.huge or g == -math.huge then
        return false
    end
    return g == math.floor(g) and g >= 1 and g <= 100000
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
        -- The saved list is walked by its integer keys, ascending, so
        -- a hole never hides the picks after it, and at most 500 keys
        -- are taken so damaged data cannot stall the Plan tab.
        local slots = {}
        for k in pairs(settings.planPicks) do
            if type(k) == "number" and k == math.floor(k) and k >= 1 then
                slots[#slots + 1] = k
            end
        end
        table.sort(slots)
        -- Duplicates keep the first, so each pair is remembered by key.
        local seen = {}
        local last = math.min(#slots, 500)
        for i = 1, last do
            local pick = settings.planPicks[slots[i]]
            if type(pick) == "table"
                and type(pick.guid) == "string"
                and type(pick.profession) == "string"
                and isSavedProfession(skills, pick.guid, pick.profession) then
                local key = pick.guid .. "\1" .. pick.profession
                if not seen[key] then
                    seen[key] = true
                    -- The goal travels with the pick, but only when it
                    -- is a valid saved goal; anything else reads as no
                    -- goal at all.
                    out[#out + 1] = {
                        guid = pick.guid,
                        profession = pick.profession,
                        goal = validGoal(pick.goal) and pick.goal or nil,
                    }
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
        -- The goal is the skill at the moment it was checked plus the
        -- level count, saved uncapped; the planner caps later. An
        -- unknown skill means no goal at all.
        local goal = nil
        local skill = PlanPicks.SkillNow(skills, guid, profession)
        if skill then
            goal = skill + PlanPicks.Levels(settings)
        end
        list[#list + 1] = { guid = guid, profession = profession, goal = goal }
    else
        if not at then
            return false
        end
        table.remove(list, at)
    end
    -- A fresh array of fresh tables, so no shared references leak into
    -- the save. An empty list is stored as an empty table, which keeps
    -- the first use default from coming back. The goal of every other
    -- pick travels along untouched; the goal field is only written
    -- when there is one.
    local stored = {}
    for _, pick in ipairs(list) do
        local entry = { guid = pick.guid, profession = pick.profession }
        if pick.goal ~= nil then
            entry.goal = pick.goal
        end
        stored[#stored + 1] = entry
    end
    settings.planPicks = stored
    return true
end

-- Give a goal once to every active pick that has none, so picks saved
-- before goals existed or picks whose skill was unknown become aimable
-- without ever moving a goal that is already there. Returns true only
-- when something was saved.
function PlanPicks.Ensure(settings, skills, loggedGuid, stepsFn)
    if type(settings) ~= "table" or type(skills) ~= "table" then
        return false
    end
    local picks = PlanPicks.Active(settings, skills, loggedGuid, stepsFn)
    local levels = PlanPicks.Levels(settings)
    local added = false
    for _, pick in ipairs(picks) do
        if pick.goal == nil then
            local skill = PlanPicks.SkillNow(skills, pick.guid, pick.profession)
            if skill then
                pick.goal = skill + levels
                added = true
            end
        end
    end
    if not added then
        return false
    end
    -- The saved list is written even when it came from the first use
    -- default, so the goals just given cannot evaporate.
    settings.planPicks = picks
    return true
end

-- The currently-used cheaper recipe for a guid/profession, or nil when
-- the route is used. Returns recipe name or true (meaning 'any best').
function PlanPicks.CheaperWay(settings, guid, profession)
  if type(settings) ~= "table" or type(guid) ~= "string" or type(profession) ~= "string" then
    return nil
  end
  if type(settings.cheaperWay) ~= "table" then
    return nil
  end
  return settings.cheaperWay[guid .. "/" .. profession]
end

-- Store the active cheaper recipe for this profession.
function PlanPicks.SetCheaperWay(settings, guid, profession, recipe)
  if type(settings) ~= "table" or type(guid) ~= "string" or type(profession) ~= "string" then
    return false
  end
  if settings.cheaperWay == nil then
    settings.cheaperWay = {}
  end
  settings.cheaperWay[guid .. "/" .. profession] = recipe
  return true
end

-- Clear the cheaper way, reverting to the route.
function PlanPicks.ClearCheaperWay(settings, guid, profession)
  if type(settings) ~= "table" or type(guid) ~= "string" or type(profession) ~= "string" then
    return false
  end
  if type(settings.cheaperWay) == "table" then
    settings.cheaperWay[guid .. "/" .. profession] = nil
  end
  return true
end
