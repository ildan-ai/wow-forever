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

-- Build the full plan model for the tab: the active picks with their
-- skill, goal and reached flag, the planner result, one entry per pick
-- and the flags the view needs. Never throws, because the
-- plan must render even when half the data is damaged or missing.
function PlanModel.Build(ctx)
    if type(ctx) ~= "table" then
        ctx = {}
    end
    local model = { picks = {}, result = nil, levels = nil, failed = true,
        entries = {}, allReached = false }
    model.levels = ctx.levels
    -- A pick saved without a goal gets one exactly once, and the goal
    -- is saved, so the next build aims at the same place. Its result
    -- is not needed here, so it is ignored.
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.Ensure) == "function" then
        pcall(ns.PlanPicks.Ensure, ctx.settings, ctx.skills, ctx.loggedGuid, ctx.steps)
    end
    -- The active picks come from the saved settings when the picks
    -- module is loaded; without it there is nothing to plan for.
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.Active) == "function" then
        local ok, picks = pcall(ns.PlanPicks.Active, ctx.settings, ctx.skills, ctx.loggedGuid, ctx.steps)
        if ok and type(picks) == "table" then
            model.picks = picks
        end
    end
    -- Each pick carries the skill it has now, the goal it aims at and
    -- whether that goal is already reached. A pick without a saved
    -- goal aims one level count ahead as a transient value only. The
    -- skill source is guarded so a missing or erroring module leaves
    -- the pick unplannable instead of breaking the build.
    local skillNow
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.SkillNow) == "function" then
        skillNow = ns.PlanPicks.SkillNow
    end
    for _, pick in ipairs(model.picks) do
        local skill = nil
        if skillNow then
            local okSkill, value = pcall(skillNow, ctx.skills, pick.guid, pick.profession)
            if okSkill then
                skill = value
            end
        end
        local goal = pick.goal
        if goal == nil and skill ~= nil and type(ctx.levels) == "number" then
            goal = skill + ctx.levels
        end
        pick.skill = skill
        pick.goal = goal
        pick.reached = skill ~= nil and goal ~= nil and skill >= goal
    end
    -- One planner input per pick that is not reached yet, same order,
    -- each carrying the span from the skill now to the saved goal. The
    -- planner caps at the character's maximum itself.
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
        if not pick.reached then
            local levels = ctx.levels
            if type(pick.skill) == "number" and type(pick.goal) == "number" then
                levels = pick.goal - pick.skill
            end
            input.picks[#input.picks + 1] = {
                guid = pick.guid,
                profession = pick.profession,
                levels = levels,
            }
        end
    end
    if type(ns.Plan) == "table" and type(ns.Plan.Build) == "function" then
        local ok, result = pcall(ns.Plan.Build, input)
        if ok and type(result) == "table" then
            model.result = result
            model.failed = false
        elseif #input.picks == 0 then
            -- An empty plan must still render, so a planner that fails
            -- on no picks falls back to the plain empty result.
            model.result = {
                picks = {},
                sendNow = {},
                sendAfter = {},
                craft = {},
                buy = {},
                unpriced = {},
                learn = {},
                contested = {},
                buyTotal = 0,
                leftOut = 0,
                banksUnrecorded = {},
                undated = {},
                banksKnown = false,
            }
            model.failed = false
        end
    end
    -- One entry per pick, same order. Open picks map to result.picks
    -- in order; a pick whose goal is already reached gets a stub so
    -- the view can show it as done. Damage that leaves result.picks
    -- short leaves the missing picks unmapped.
    local resultPicks = {}
    if type(model.result) == "table" and type(model.result.picks) == "table" then
        resultPicks = model.result.picks
    end
    local at = 0
    local allReached = #model.picks > 0
    for i, pick in ipairs(model.picks) do
        if pick.reached then
            model.entries[i] = {
                pick = {
                    ok = true,
                    reached = true,
                    guid = pick.guid,
                    profession = pick.profession,
                    from = pick.skill,
                    target = pick.goal,
                    steps = {},
                    gaps = {},
                },
                index = nil,
            }
        else
            at = at + 1
            local planned = resultPicks[at]
            model.entries[i] = {
                pick = planned,
                index = type(planned) == "table" and at or nil,
            }
            allReached = false
        end
    end
    model.allReached = allReached
    -- Cheapest-way alternatives for each active pick, computed at build time
    -- so the view layer never needs the price functions.
    if type(ns.CheapestWay) == "table" and type(ns.CheapestWay.Alternatives) == "function"
        and type(ctx) == "table" and type(ctx.price) == "function" then
      local saleFor = type(_G.MehloMarket_SaleValueFor) == "function" and _G.MehloMarket_SaleValueFor or nil
      -- CheapestWay.Alternatives wants a number per itemID, but
      -- MehloMarket_SaleValueFor answers a { unit = copper, seen = time }
      -- table, so unwrap the unit here and keep nil when it has none.
      local altSale = nil
      if saleFor ~= nil then
        altSale = function(itemID)
          local answer = saleFor(itemID)
          if type(answer) == "table" then
            return answer.unit
          end
          return nil
        end
      end
      if altSale ~= nil and type(ctx.skills) == "table" then
        local helds = {}
        for i, entry in ipairs(model.entries) do
          if type(entry) == "table" and type(entry.pick) == "table" and entry.pick.ok == true then
            if model.alternatives == nil then
              model.alternatives = {}
            end
            -- What the crafter holds counts as free when the alternatives are priced.
            local held = nil
            if type(ctx.stock) == "table" and type(ns.Stock) == "table"
                and type(ns.Stock.Held) == "function" and entry.pick.guid ~= nil then
              held = ns.Stock.Held(ctx.stock, entry.pick.guid)
            end
            if entry.pick.guid ~= nil and helds[entry.pick.guid] == nil then
              helds[entry.pick.guid] = held
            end
            model.alternatives[i] = ns.CheapestWay.Alternatives(entry.pick, ctx.skills, ctx.price, altSale, held)
          end
        end
        -- held stock is per character, so only picks of one character share it.
        if type(ns.CheapestWay.TotalSaving) == "function" then
          local guids, lists, shown = {}, {}, {}
          for i, entry in ipairs(model.entries) do
            local guid = type(entry) == "table" and type(entry.pick) == "table" and entry.pick.guid or nil
            if guid ~= nil and model.alternatives ~= nil and model.alternatives[i] ~= nil then
              if lists[guid] == nil then
                guids[#guids + 1] = guid
                lists[guid] = {}
                shown[guid] = false
              end
              lists[guid][#lists[guid] + 1] = { pick = entry.pick, alts = model.alternatives[i] }
              for _, alt in pairs(model.alternatives[i]) do
                if type(alt) == "table" and alt.show == true then
                  shown[guid] = true
                end
              end
            end
          end
          for _, guid in ipairs(guids) do
            if shown[guid] then
              local saving = ns.CheapestWay.TotalSaving(lists[guid], ctx.skills, ctx.price, helds[guid])
              if saving == false then
                model.cheaperTotal = false
              elseif model.cheaperTotal ~= false then
                model.cheaperTotal = (model.cheaperTotal or 0) + saving
              end
            end
          end
        end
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
