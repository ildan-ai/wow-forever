local _, ns = ...

local PlanModel = {}

-- Glue between the saved data and the planner for the Plan tab. It turns
-- the raw env (skills db, bags db, settings, globals) into one ctx table
-- and offers small read helpers over it. Every ns module and every
-- global is looked up at call time, never at load, so a missing module
-- degrades instead of breaking the file that loaded first.

-- Copy the plain env fields into a fresh ctx. Missing env or missing
-- fields just leave those fields nil, callers see one shape either way.
function PlanModel.Context(env)
    if type(env) ~= "table" then
        env = {}
    end
    local ctx = {}
    ctx.skills = env.skills
    ctx.bags = env.bags
    ctx.settings = env.settings
    ctx.loggedGuid = env.loggedGuid
    ctx.selectedGuid = env.selectedGuid
    ctx.now = env.now
    ctx.itemName = env.itemName
    ctx.itemIcon = env.itemIcon
    -- The stock index is built at call time so a fresh bags db is seen
    -- immediately; Stock.Get returns nil for a non-table bags db.
    if type(ns.Stock) == "table" and type(ns.Stock.Get) == "function" then
        ctx.stock = ns.Stock.Get(env.bags)
    end
    -- The route source and the price source are game globals that may
    -- or may not be installed, so both are read at call time.
    if type(_G.MehloMarket_LevelingStepsFor) == "function" then
        ctx.steps = _G.MehloMarket_LevelingStepsFor
    end
    if type(_G.MehloMarket_BuyPriceFor) == "function" then
        ctx.price = _G.MehloMarket_BuyPriceFor
    end
    -- The plan span comes from the saved settings when the picks module
    -- is loaded, otherwise the same default the picks module would use.
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.Levels) == "function" then
        ctx.levels = ns.PlanPicks.Levels(env.settings)
    else
        ctx.levels = 20
    end
    return ctx
end

-- Which characters have a positively scanned bank, keyed by guid. The
-- planner needs this to know which bank counts it may trust. A missing
-- stock index means the question cannot be answered at all.
function PlanModel.Banks(ctx)
    if type(ctx) ~= "table" or type(ctx.stock) ~= "table" then
        return nil
    end
    if type(ns.Stock) ~= "table" or type(ns.Stock.Guids) ~= "function"
        or type(ns.Stock.Recorded) ~= "function" then
        return nil
    end
    local banks = {}
    for _, guid in ipairs(ns.Stock.Guids(ctx.stock)) do
        banks[guid] = ns.Stock.Recorded(ctx.stock, guid, "bank") == true
    end
    return banks
end

-- Build the full plan model for the tab: the active picks, the planner
-- result and the two flags the view needs. Never throws, because the
-- plan must render even when half the data is damaged or missing.
function PlanModel.Build(ctx)
    if type(ctx) ~= "table" then
        ctx = {}
    end
    local model = { picks = {}, result = nil, levels = nil, failed = true }
    model.levels = ctx.levels
    -- The active picks come from the saved settings when the picks
    -- module is loaded; without it there is nothing to plan for.
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.Active) == "function" then
        local ok, picks = pcall(ns.PlanPicks.Active, ctx.settings, ctx.skills, ctx.loggedGuid, ctx.steps)
        if ok and type(picks) == "table" then
            model.picks = picks
        end
    end
    -- One planner input per active pick, same order, each carrying the
    -- shared level count the planner needs to set its targets.
    local input = {
        skills = ctx.skills,
        stock = ctx.stock,
        steps = ctx.steps,
        price = ctx.price,
        banks = PlanModel.Banks(ctx),
        now = ctx.now,
        picks = {},
    }
    for _, pick in ipairs(model.picks) do
        input.picks[#input.picks + 1] = {
            guid = pick.guid,
            profession = pick.profession,
            levels = ctx.levels,
        }
    end
    if type(ns.Plan) == "table" and type(ns.Plan.Build) == "function" then
        local ok, result = pcall(ns.Plan.Build, input)
        if ok then
            model.result = result
            model.failed = false
        end
    end
    return model
end

-- The skill now and the target for a profession that is not in the
-- plan. The planner answers this itself so the from and target rules
-- are never duplicated outside it. No steps, stock or price are passed
-- on purpose: only the level arithmetic is wanted here.
function PlanModel.RangeFor(ctx, guid, profession)
    if type(ctx) ~= "table" then
        ctx = {}
    end
    if type(ns.Plan) ~= "table" or type(ns.Plan.Build) ~= "function" then
        return nil
    end
    local ok, result = pcall(ns.Plan.Build, {
        skills = ctx.skills,
        picks = { { guid = guid, profession = profession, levels = ctx.levels } },
    })
    if not ok or type(result) ~= "table" then
        return nil
    end
    local pick = type(result.picks) == "table" and result.picks[1] or nil
    if type(pick) == "table" and pick.ok == true then
        return pick.from, pick.target
    end
    return nil
end

-- The display name for an item id, from whatever name source the env
-- carries. Every failure mode collapses to a plain readable fallback.
function PlanModel.ItemName(ctx, id)
    if type(ctx) == "table" and type(ctx.itemName) == "function" then
        local ok, name = pcall(ctx.itemName, id)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    return "item " .. tostring(id)
end

-- The painted character name for a guid, using the shared formatter.
-- Without the formatter there is nothing to paint, so the bare guid is
-- the honest answer.
function PlanModel.Who(ctx, guid, suffix)
    if type(ctx) ~= "table" then
        ctx = {}
    end
    if type(ns.ProfFormat) ~= "table" or type(ns.ProfFormat.Who) ~= "function" then
        return tostring(guid)
    end
    return ns.ProfFormat.Who({ skillsDB = ctx.skills, bagsDB = ctx.bags }, guid, suffix)
end

-- The age text for a seen stamp, or nil when the formatter cannot tell.
function PlanModel.Age(ctx, seen)
    if type(ns.ProfFormat) ~= "table" or type(ns.ProfFormat.Age) ~= "function" then
        return nil
    end
    local now = nil
    if type(ctx) == "table" then
        now = ctx.now
    end
    return ns.ProfFormat.Age(now, seen)
end

-- One word for where a stack sits, for the few places the view labels.
-- Anything unknown lands on "records" so no row ever labels as nil.
function PlanModel.PlaceWord(place)
    if place == "bags" then
        return "bags"
    elseif place == "bank" then
        return "bank"
    elseif place == "mail" then
        return "mail"
    end
    return "records"
end

ns.PlanModel = PlanModel

return PlanModel
