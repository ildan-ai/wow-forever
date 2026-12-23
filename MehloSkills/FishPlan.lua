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

-- Live zone level range for a stop: read the map API only when the
-- zone name from the API matches the stop's zone. Returns lo, hi.
function FishPlan.ZoneLevel(map, stop)
    if type(stop) == "table" and stop.city then
        return nil
    end
    if type(map) == "table"
        and type(map.GetMapInfo) == "function"
        and type(map.GetMapLevels) == "function"
    then
        local id = stop and stop.uiMapID
        local ok, info = pcall(map.GetMapInfo, id)
        if ok and type(info) == "table" and info.name == stop.zone then
            local ok2, lo, hi = pcall(map.GetMapLevels, id)
            if ok2 and type(lo) == "number" and type(hi) == "number"
                and lo > 0 and hi > 0
            then
                return lo, hi
            end
        end
    end
    if type(stop) ~= "table" or type(stop.levels) ~= "table" then
        return nil
    end
    return stop.levels[1], stop.levels[2]
end

-- Pick the stop covering a fishing skill: plain stops first, then any
-- stop including alternates. Returns nil when none applies.
local function stopAt(skill)
    local s = math.max(skill, 1)
    if type(D.STOPS) ~= "table" then
        return nil
    end
    for _, stop in ipairs(D.STOPS) do
        if not stop.alternateOf
            and stop.from <= s and s < stop.to
        then
            return stop
        end
    end
    for _, stop in ipairs(D.STOPS) do
        if stop.from <= s and s < stop.to then
            return stop
        end
    end
    return nil
end

-- Whether a zone's lower level bound is above the character level.
local function above(level, lo)
    return (type(level) == "number"
        and type(lo) == "number"
        and lo > level)
end

-- Determine the hero section: the next fishing stop to level toward.
-- Returns a table with mode, stop, doneAt, points, catches, and the
-- next stop/rank fields where they apply.
local function hero(ctx, model)
    local skill, max = model.fishing.skill, model.fishing.max
    local rank = nil
    if type(D.RANKS) == "table" then
        for _, entry in ipairs(D.RANKS) do
            if entry.max == max then
                rank = entry
                break
            end
        end
    end

    -- At or above the cap (or past the guide's 300 range): learn mode.
    if skill >= max or skill >= 300 then
        if rank then
            local locked = (model.level ~= nil and model.level < rank.level)
            return { mode = "learn", rank = rank, locked = locked }
        end
        return { mode = "done" }
    end

    local stop = stopAt(skill)
    if not stop then
        return { mode = "none" }
    end

    local h = { mode = "fish", stop = stop, doneAt = math.min(stop.to, max) }
    h.points = h.doneAt - skill

    -- Catches estimate from the per-point table, with epsilon rounding.
    for _, row in ipairs(D.CATCHES_PER_POINT) do
        if row.from <= skill and skill < row.to and h.doneAt <= row.to then
            h.catches = math.ceil(h.points * row.perPoint - 1e-9)
            break
        end
    end

    -- What comes after this stop: a rank to learn, or the next stop.
    if h.doneAt >= max and h.doneAt < 300 then
        h.nextRank = rank
    elseif h.doneAt < 300 then
        local n = stopAt(h.doneAt)
        if n then
            h.nextStop = n
            local lo, hi = FishPlan.ZoneLevel(ctx.map, n)
            h.nextLo, h.nextHi = lo, hi
            h.nextAbove = above(model.level, lo)
        end
    end

    h.lo, h.hi = FishPlan.ZoneLevel(ctx.map, stop)
    h.above = above(model.level, h.lo)
    h.shares = ns.FishPlanPrep.Shares(ctx, stop)
    return h
end

-- Build the full plan model from a context table. Returns a table with
-- status, name, level, zone, fishing, cooking, hero, rows, and cook.
function FishPlan.Build(ctx)
    -- Late-bound data reference so the module loads without FishPlanData.
    if not D then
        D = ns.FishPlanData
    end

    if type(ctx) ~= "table" or type(ctx.record) ~= "table" then
        return { status = "no-character" }
    end

    local record = ctx.record

    local displayName = "This character"
    if type(record.name) == "string" and record.name ~= "" then
        displayName = record.name
    end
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
    }
    if type(record.level) == "number" then
        model.level = record.level
    end
    if type(record.zone) == "string" then
        model.zone = record.zone
    end

    model.fishing = skillOf(ctx, "Fishing")
    model.cooking = skillOf(ctx, "Cooking")

    if model.fishing == nil then
        model.status = "no-fishing"
        return model
    end

    model.hero = hero(ctx, model)

    -- One row per guide stop, in data order.
    model.rows = {}
    for _, stop in ipairs(D.STOPS) do
        local lo, hi = FishPlan.ZoneLevel(ctx.map, stop)
        model.rows[#model.rows + 1] = {
            stop = stop,
            lo = lo,
            hi = hi,
            above = above(model.level, lo),
            current = (model.hero.stop == stop),
            shares = ns.FishPlanPrep.Shares(ctx, stop),
        }
    end

    -- Cooking preparation steps, wrapped in pcall so a failure in the
    -- prep module does not break the hero.
    local ok, steps = pcall(ns.FishPlanPrep.Cooking, ctx, model)
    model.cook = ok and steps or {}

    return model
end

return FishPlan