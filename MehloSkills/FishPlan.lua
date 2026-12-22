local _, ns = ...

local FishPlan = {}
ns.FishPlan = FishPlan

-- Pure plan model builder: takes a context (saved character record,
-- live API reads, catch logs) and produces one table the UI can render.
-- The module reads no globals at load time.

local D -- set to ns.FishPlanData at load, guarded below

-- Read live skill lines from the C_SkillInfo API. Returns a table
-- keyed by profession name ("Fishing", "Cooking") with { skill, max },
-- or nil when nothing usable was found.
function FishPlan.ReadLive(api)
    if type(api) ~= "table" or type(api.C_SkillInfo) ~= "table" then
        return nil
    end
    local info = api.C_SkillInfo
    if type(info.GetNumSkillLines) ~= "function" or type(info.GetSkillLineInfo) ~= "function" then
        return nil
    end
    local ok, numLines = pcall(info.GetNumSkillLines)
    if not ok or type(numLines) ~= "number" then
        return nil
    end
    local result = {}
    for i = 1, numLines do
        local ok2, line = pcall(info.GetSkillLineInfo, i)
        if ok2 and type(line) == "table" and not line.isHeader then
            local name = line.name
            if (name == "Fishing" or name == "Cooking")
                and type(line.rank) == "number"
                and type(line.maxRank) == "number"
            then
                result[name] = { skill = line.rank, max = line.maxRank }
            end
        end
    end
    if next(result) == nil then
        return nil
    end
    return result
end

-- Pick the best skill table for a profession from live or record data.
-- Returns a fresh { skill, max } table or nil.
local function skillOf(ctx, prof)
    -- Live data wins when it has numeric skill and max.
    if type(ctx.live) == "table" then
        local entry = ctx.live[prof]
        if type(entry) == "table"
            and type(entry.skill) == "number"
            and type(entry.max) == "number"
        then
            return { skill = entry.skill, max = entry.max }
        end
    end
    -- Fall back to the saved record.
    local record = ctx.record
    if type(record) == "table"
        and type(record.professions) == "table"
    then
        local entry = record.professions[prof]
        if type(entry) == "table"
            and type(entry.skill) == "number"
            and type(entry.max) == "number"
        then
            return { skill = entry.skill, max = entry.max }
        end
    end
    return nil
end

-- Parse a zoneLevel string like "1-10" or "1-60 (city)" into low, high.
-- Returns nil when the pattern does not match.
local function parseZoneLevel(zoneLevel)
    if type(zoneLevel) ~= "string" then
        return nil
    end
    local a, b = zoneLevel:match("^(%d+)%-(%d+)")
    if not a or not b then
        return nil
    end
    return tonumber(a), tonumber(b)
end

-- Check whether a fish is still useful to cook at the current cooking
-- skill. A learned recipe whose trivial is above cooking skill means the
-- fish still levels cooking. Otherwise a COOK_BANDS row matching the
-- fish whose range covers cooking skill means the fish is the cheapest
-- way to cook at that skill. Returns a boolean.
local function usefulNow(ctx, model, fishKey)
    local cooking = model.cooking
    if cooking == nil then
        return false
    end
    local fish = D.FISH[fishKey]
    if type(fish) ~= "table" then
        return false
    end
    -- Check for a learned recipe that produces this fish's cooked form.
    local record = ctx.record
    if type(record) == "table"
        and type(record.professions) == "table"
        and type(record.professions.Cooking) == "table"
    then
        local recipes = record.professions.Cooking.recipes
        if type(recipes) == "table" then
            for _, entry in ipairs(recipes) do
                if type(entry) == "table"
                    and entry.learned == true
                    and entry.out == fish.cooked
                    and type(entry.trivial) == "number"
                then
                    if cooking.skill < entry.trivial then
                        return true
                    end
                end
            end
        end
    end
    -- Fall back to the generic cooking band table.
    for _, row in ipairs(D.COOK_BANDS) do
        if row.fish == fishKey then
            return row.from <= cooking.skill and cooking.skill < row.to
        end
    end
    return false
end

-- Sum the numeric count fields in catches[zone] where every entry is a
-- table. Returns 0 when the zone is missing or empty.
local function sumCatches(catches, zone)
    if type(catches) ~= "table" or type(catches[zone]) ~= "table" then
        return 0
    end
    local total = 0
    for _, entry in pairs(catches[zone]) do
        if type(entry) == "table" and type(entry.count) == "number" then
            total = total + entry.count
        end
    end
    return total
end

-- Determine the hero section: the next fishing stop to level toward.
-- Returns a table with mode, stop, spot, doneAt, points, catches,
-- levelsChar, cookFish, and verified.
local function hero(ctx, model)
    local fishing = model.fishing
    local skill = fishing.skill

    -- At or above the skill cap: learn mode with the rank entry.
    if skill >= fishing.max then
        local rank = nil
        for _, entry in ipairs(D.RANKS) do
            if entry.max == fishing.max then
                rank = entry
                break
            end
        end
        return { mode = "learn", rank = rank }
    end

    -- Find the first eligible stop: no candidate flag, no alternateOf,
    -- has a from bound, and skill falls in [from, to).
    local stop = nil
    for _, candidate in ipairs(D.STOPS) do
        if not candidate.candidate
            and not candidate.alternateOf
            and type(candidate.from) == "number"
            and candidate.from <= skill
            and skill < candidate.to
        then
            stop = candidate
            break
        end
    end

    if not stop then
        return { mode = "fish", stop = nil }
    end

    local h = { mode = "fish", stop = stop, spot = stop.spot }

    -- doneAt is the lower of the stop upper bound and the skill cap.
    h.doneAt = math.min(stop.to, fishing.max)
    h.points = h.doneAt - skill

    -- Catches estimate from the per-point table, using epsilon subtraction
    -- to absorb floating point rounding before ceil.
    local row = nil
    for _, r in ipairs(D.CATCHES_PER_POINT) do
        if r.from <= skill and skill < r.to then
            row = r
            break
        end
    end
    if row then
        h.catches = math.ceil(h.points * row.perPoint - 1e-9)
    end

    -- Character level fit for this stop's zone.
    local a, b = parseZoneLevel(stop.zoneLevel)
    if a and b then
        local recordLevel = ctx.record and ctx.record.level
        if type(recordLevel) == "number" then
            if recordLevel >= a and recordLevel <= b then
                h.levelsChar = true
            else
                h.levelsChar = false
            end
        end
    end

    -- Fish that are still worth cooking at the current cooking skill.
    h.cookFish = {}
    local shares = stop.shares or {}
    for _, share in ipairs(shares) do
        if usefulNow(ctx, model, share.fish) then
            h.cookFish[#h.cookFish + 1] = share.fish
        end
    end

    -- Whether the player has caught fish in this zone before.
    h.verified = sumCatches(ctx.catches, stop.zone) > 0

    return h
end

-- Build the full plan model from a context table. Returns a table with
-- status, name, level, zone, fishing, cooking, hero, and optionally prep
-- and more from FishPlanPrep.
function FishPlan.Build(ctx)
    -- Late-bound data reference so the module loads without FishPlanData.
    if not D then
        D = ns.FishPlanData
    end

    if type(ctx) ~= "table" or type(ctx.record) ~= "table" then
        return { status = "no-character" }
    end

    local record = ctx.record

    local displayName = record.name
    if type(record.surname) == "string" and record.surname ~= "" then
        displayName = displayName .. " " .. record.surname
    end

    if record.faction ~= "Horde" then
        return { status = "not-horde", name = displayName, class = record.class }
    end

    local model = {
        status = "ok",
        name = displayName,
        class = record.class,
        level = record.level,
        zone = record.zone,
    }

    model.fishing = skillOf(ctx, "Fishing")
    model.cooking = skillOf(ctx, "Cooking")

    if model.fishing == nil then
        model.status = "no-fishing"
        return model
    end

    model.hero = hero(ctx, model)

    -- FishPlanPrep may add preparation steps and extras. Wrapped in
    -- pcall so a failure in the prep module does not break the hero.
    if type(ns.FishPlanPrep) == "table" and type(ns.FishPlanPrep.Build) == "function" then
        local ok, prep, more = pcall(ns.FishPlanPrep.Build, ctx, model)
        if ok then
            model.prep = prep
            model.more = more
        end
    end

    return model
end

return FishPlan