local _, ns = ...

local PlanLeft = {}

-- Pure row builder for the left pane of the Plan tab. It turns a planner
-- result into the shared row model (left, right, indent, style, tip...)
-- and touches no frames and no saved data, so tests load it standalone.
-- Every cross module call happens at call time, so a missing module
-- degrades instead of breaking the file that loaded first.

-- Guarded tip lookup: a missing PlanTips or a builder that refuses its
-- input just means no tip, never an error in the row walk.
local function tip(name, ...)
    if type(ns.PlanTips) ~= "table" then
        return nil
    end
    local build = ns.PlanTips[name]
    if type(build) ~= "function" then
        return nil
    end
    local ok, value = pcall(build, ...)
    if ok and type(value) == "table" then
        return value
    end
    return nil
end

local function moneyText(copper)
    if type(ns.ProfFormat) == "table" and type(ns.ProfFormat.Money) == "function" then
        local text = ns.ProfFormat.Money(copper)
        if type(text) == "string" then
            return text
        end
    end
    return tostring(math.floor(copper)) .. "c"
end

local function itemName(ctx, id)
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.ItemName) == "function" then
        return ns.PlanModel.ItemName(ctx, id)
    end
    return "item " .. tostring(id)
end

local function who(ctx, guid)
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.Who) == "function" then
        return ns.PlanModel.Who(ctx, guid)
    end
    return tostring(guid)
end

-- The character row: painted name, then the level and the you mark in
-- grey so they read as metadata next to the name.
local function characterRow(ctx, characters, guid, isFirst)
    local record = characters[guid]
    local left = who(ctx, guid)
    if type(record) == "table" and type(record.level) == "number" then
        left = left .. ns.ProfFormat.Grey(" (" .. record.level .. ")")
    end
    if guid == ctx.loggedGuid then
        left = left .. ns.ProfFormat.Grey(" (you)")
    end
    local gap = 6
    if isFirst then
        gap = 0
    end
    return { left = left, gap = gap }
end

-- Steps and gaps merge into one route list ordered by where each spans
-- starts, so the rows read in skill order no matter how the planner
-- filled the two arrays. Ties keep the original relative order.
local function mergedRoute(pick)
    local list = {}
    local seq = 0
    for _, step in ipairs(type(pick.steps) == "table" and pick.steps or {}) do
        if type(step) == "table" and type(step.from) == "number" then
            seq = seq + 1
            list[#list + 1] = { from = step.from, step = step, seq = seq }
        end
    end
    for _, gap in ipairs(type(pick.gaps) == "table" and pick.gaps or {}) do
        if type(gap) == "table" and type(gap.from) == "number" then
            seq = seq + 1
            list[#list + 1] = { from = gap.from, gap = gap, seq = seq }
        end
    end
    table.sort(list, function(a, b)
        if a.from ~= b.from then
            return a.from < b.from
        end
        return a.seq < b.seq
    end)
    return list
end

-- The contested entries aimed at one pick, in result order. A pick with
-- no planner position (a reached one) has no contested rows at all.
local function contestedFor(result, pickIndex)
    local out = {}
    if pickIndex == nil then
        return out
    end
    if type(result.contested) == "table" then
        for _, c in ipairs(result.contested) do
            if type(c) == "table" and type(c.later) == "table" and c.later.pick == pickIndex then
                out[#out + 1] = c
            end
        end
    end
    return out
end

-- True when one of the step's needs names the item.
local function stepNeeds(step, item)
    if type(step.needs) ~= "table" then
        return false
    end
    for _, need in ipairs(step.needs) do
        if type(need) == "table" and need.item == item then
            return true
        end
    end
    return false
end

-- The contested note row: who won the held units and what item they
-- went to, aimed at the later pick that came up short.
local function contestedRow(model, ctx, c)
    return {
        style = "note",
        indent = 26,
        left = who(ctx, c.first.guid) .. " is picked first and gets the "
            .. itemName(ctx, c.item) .. " you hold (" .. tostring(c.first.got) .. ").",
        tip = tip("Contested", model, ctx, c),
    }
end

-- The name a step shows: the recipe name when the route carries one,
-- else the output item's name, else a plain fallback.
local function stepName(ctx, step)
    if type(step.recipe) == "string" and step.recipe ~= "" then
        return step.recipe
    end
    if type(step.out) == "number" then
        return itemName(ctx, step.out)
    end
    return "a recipe"
end

-- One step row plus the notes that hang straight under it: contested
-- items first met at this step, then the learned state of the recipe.
local function stepRows(model, ctx, block, step, contestedHere, at)
    local n = step.minCrafts
    local plural = "s"
    if n == 1 then
        plural = ""
    end
    -- A gathering step has no craft: one row with a gather tip and no
    -- right text, then nothing else hangs under it.
    if step.gather == true then
        local left = ns.ProfFormat.Grey("Skill") .. " " .. step.from .. " to " .. step.to
            .. "  " .. stepName(ctx, step)
        if type(step.zoneNote) == "string" then
            left = left .. " " .. ns.ProfFormat.Grey(step.zoneNote)
        end
        block[#block + 1] = {
            indent = 26,
            left = left,
            tip = tip("Gather", step),
        }
        return
    end
    block[#block + 1] = {
        indent = 26,
        left = ns.ProfFormat.Grey("Skill") .. " " .. step.from .. " to " .. step.to
            .. "  " .. stepName(ctx, step),
        right = "at least " .. n .. " craft" .. plural,
        tip = tip("Floor", n, step.quest),
    }
    for _, c in ipairs(contestedHere) do
        block[#block + 1] = contestedRow(model, ctx, c)
    end
    if step.known ~= "yes" and type(step.formula) == "string" then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "Formula: " .. step.formula,
        }
    elseif step.known == "no" and type(step.quest) == "string" then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "Not learned. It comes from a quest.",
        }
    elseif step.known == "no" then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "Not learned. Learn it at skill " .. step.startsAt .. ".",
        }
    elseif step.known == "unknown" then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "Not recorded yet whether it is learned. It is learned at skill "
                .. step.startsAt .. ".",
        }
    end
    -- Cheaper alternative line for this step (item 3 in the build list)
    if type(at) == "number" and type(model.alternatives) == "table" then
        local alts = model.alternatives[at]
        if type(alts) == "table" and step.from ~= nil then
            local alt = alts[step.from]
            if alt ~= nil and alt.show == true then
                local grey = type(ns.ProfFormat.Grey) == "function" and ns.ProfFormat.Grey or function(s) return s end
                block[#block + 1] = {
                    indent = 40,
                    left = grey("Cheaper: " .. alt.recipe .. ", orange now."),
                    right = grey("Spends " .. moneyText(alt.saveCopper) .. " less."),
                    tip = tip("CheaperWay", alt),
                }
            end
        end
    end
end

-- One gap row: a skill span no checked route covers, painted red so it
-- reads as a hole in the plan rather than ordinary progress.
local function gapRow(pick, gap)
    local planned = false
    if type(gap.to) == "number" and type(pick.target) == "number" then
        planned = gap.to < pick.target
    end
    return {
        indent = 26,
        left = ns.ProfFormat.Red("Skill " .. gap.from .. " to " .. gap.to),
        right = ns.ProfFormat.Red("no step in the route"),
        tip = tip("Gap", pick.profession, gap.from, gap.to, planned),
    }
end

-- The rows for one checked pick. Steps and gaps interleave in skill
-- order; contested items land under the first step that needs them, or
-- under the last step when none does, and are dropped when the pick has
-- no steps at all.
local function pickBlock(model, ctx, pick, pickIndex, at)
    local block = {}
    block[#block + 1] = {
        left = pick.profession,
        right = pick.from .. " to " .. pick.target,
        indent = 8,
        check = {
            guid = pick.guid,
            profession = pick.profession,
            checked = true,
            enabled = true,
        },
    }
    -- A reached pick has no planner steps behind it: the heading shows
    -- the goal it already met and one note tells the reader what to do
    -- next, before any contested or step logic runs.
    if pick.reached == true then
        block[1].right = "reached " .. pick.target
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "Goal reached. For a new goal, pick a number or uncheck and check it.",
        }
        return block
    end
    if pick.noSteps == true then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "No leveling steps for this profession yet.",
            tip = tip("NoSteps", pick.profession),
        }
        return block
    end
    local contested = contestedFor(model.result, pickIndex)
    -- Which contested item belongs under which step: the first step in
    -- route order whose needs name the item wins the row.
    local route = mergedRoute(pick)
    local stepAt = {}
    local stepCount = 0
    for _, entry in ipairs(route) do
        if entry.step ~= nil then
            stepCount = stepCount + 1
            for _, c in ipairs(contested) do
                if stepAt[c] == nil and stepNeeds(entry.step, c.item) then
                    stepAt[c] = stepCount
                end
            end
        end
    end
    local lastStepRow = nil
    local stepSeen = 0
    for _, entry in ipairs(route) do
        if entry.step ~= nil then
            stepSeen = stepSeen + 1
            lastStepRow = #block + 1
            local here = {}
            for _, c in ipairs(contested) do
                if stepAt[c] == stepSeen then
                    here[#here + 1] = c
                end
            end
            stepRows(model, ctx, block, entry.step, here, at)
        else
            block[#block + 1] = gapRow(pick, entry.gap)
        end
    end
    -- Contested items no step needs fall under the last step row, and
    -- vanish entirely when the pick never showed a step.
    if lastStepRow ~= nil then
        local at = lastStepRow
        for _, c in ipairs(contested) do
            if stepAt[c] == nil then
                at = at + 1
                table.insert(block, at, contestedRow(model, ctx, c))
            end
        end
    end
    if pick.capped == true then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "Stops at " .. pick.target .. ", the most this character can reach now.",
        }
    end
    return block
end

-- The rows for a saved profession that is not picked: grey when its
-- route is missing, with the range the planner would set for it.
local function uncheckedBlock(ctx, guid, profession)
    local enabled = false
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.HasSteps) == "function" then
        enabled = ns.PlanPicks.HasSteps(ctx.steps, profession) == true
    end
    local from, target = nil, nil
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.RangeFor) == "function" then
        from, target = ns.PlanModel.RangeFor(ctx, guid, profession)
    end
    local rangeText = nil
    if from ~= nil and target ~= nil then
        rangeText = from .. " to " .. target
    end
    -- Plain ifs here: a grey painted string is truthy, so and/or chains
    -- would pick the wrong branch and lose the range text.
    local left = nil
    if enabled then
        left = profession
    else
        left = ns.ProfFormat.Grey(profession)
    end
    local right = nil
    if rangeText ~= nil and not enabled then
        right = ns.ProfFormat.Grey(rangeText)
    else
        right = rangeText
    end
    local block = {
        {
            left = left,
            right = right,
            indent = 8,
            check = {
                guid = guid,
                profession = profession,
                checked = false,
                enabled = enabled,
            },
        },
    }
    if not enabled then
        block[#block + 1] = {
            style = "note",
            indent = 26,
            left = "No leveling steps for this profession yet.",
            tip = tip("NoSteps", profession),
        }
    end
    return block
end

-- Characters in the save that no pick covers, listed after the plan so
-- the reader sees what is left out and why.
local function notInPlan(ctx, characters, inOrder)
    local guids = {}
    for guid, record in pairs(characters) do
        if type(guid) == "string" and type(record) == "table" and not inOrder[guid] then
            guids[#guids + 1] = guid
        end
    end
    if #guids == 0 then
        return {}
    end
    table.sort(guids, function(a, b)
        local nameA = ns.ProfFormat.NameOf({ skillsDB = ctx.skills, bagsDB = ctx.bags }, a)
        local nameB = ns.ProfFormat.NameOf({ skillsDB = ctx.skills, bagsDB = ctx.bags }, b)
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a < b
    end)
    local names = {}
    for _, guid in ipairs(guids) do
        names[#names + 1] = who(ctx, guid)
    end
    return {
        { left = "Not in this plan", right = ns.ProfFormat.Grey("(unchecked)"), gap = 8 },
        { style = "note", indent = 8, left = table.concat(names, ", ") },
    }
end

-- The pick pairs of one model, in order: entries when the model carries
-- them, else the planner result picks with their position. index is the
-- planner's position, at is the position that keys the alternatives.
-- Damaged entries are skipped, never drawn.
local function pickPairs(model)
    local out = {}
    if type(model.entries) == "table" then
        for at, entry in ipairs(model.entries) do
            local pick = type(entry) == "table" and entry.pick or nil
            if type(pick) == "table" and pick.ok == true then
                out[#out + 1] = { index = entry.index, at = at, pick = pick }
            end
        end
        return out
    end
    local result = model.result
    if type(result) == "table" and type(result.picks) == "table" then
        for i, pick in ipairs(result.picks) do
            if type(pick) == "table" and pick.ok == true then
                out[#out + 1] = { index = i, at = i, pick = pick }
            end
        end
    end
    return out
end

-- The pick order drives everything: guids appear in the order the
-- planner first used them, and the selected character is appended when
-- it has no picks of its own so its unchecked professions still show.
local function pickOrder(model, ctx, characters)
    local order = {}
    local seen = {}
    local byGuid = {}
    for _, pair in ipairs(pickPairs(model)) do
        local pick = pair.pick
        if type(pick.guid) == "string" then
            local list = byGuid[pick.guid]
            if list == nil then
                list = {}
                byGuid[pick.guid] = list
            end
            list[#list + 1] = pair
            if not seen[pick.guid] then
                seen[pick.guid] = true
                order[#order + 1] = pick.guid
            end
        end
    end
    if type(ctx.selectedGuid) == "string" and type(characters[ctx.selectedGuid]) == "table"
        and not seen[ctx.selectedGuid] then
        seen[ctx.selectedGuid] = true
        order[#order + 1] = ctx.selectedGuid
    end
    return order, byGuid, seen
end

-- The saved professions of one character that the plan does not pick,
-- ascending by name so the list never depends on pair order.
local function unpickedProfessions(record, picked)
    local names = {}
    local professions = type(record) == "table" and record.professions or nil
    if type(professions) == "table" then
        for name, value in pairs(professions) do
            if type(name) == "string" and type(value) == "table" and not picked[name] then
                names[#names + 1] = name
            end
        end
    end
    table.sort(names)
    return names
end

-- The whole row walk, so one damaged record can only fail the tab into
-- its single note row, never half draw it.
local function buildRows(model, ctx)
    local result = model.result
    if type(result) ~= "table" then
        return { { style = "note", left = "The plan could not be worked out." } }
    end
    local skills = ctx.skills
    local characters = type(skills) == "table" and skills.characters or nil
    if type(characters) ~= "table" then
        return { { style = "note", left = "No characters are recorded yet." } }
    end
    local anyRecord = false
    for _, record in pairs(characters) do
        if type(record) == "table" then
            anyRecord = true
            break
        end
    end
    if not anyRecord then
        return { { style = "note", left = "No characters are recorded yet." } }
    end

    local rows = {}
    if type(ctx.steps) ~= "function" then
        rows[#rows + 1] = {
            style = "warn",
            left = "Mehlo Market is not installed. It supplies the leveling steps, "
                .. "so nothing can be planned without it.",
        }
    end

    local order, byGuid, inOrder = pickOrder(model, ctx, characters)
    for position, guid in ipairs(order) do
        rows[#rows + 1] = characterRow(ctx, characters, guid, position == 1)
        local picked = {}
        for _, entry in ipairs(byGuid[guid] or {}) do
            picked[entry.pick.profession] = true
            for _, row in ipairs(pickBlock(model, ctx, entry.pick, entry.index, entry.at)) do
                rows[#rows + 1] = row
            end
        end
        if guid == ctx.selectedGuid then
            local record = characters[guid]
            for _, profession in ipairs(unpickedProfessions(record, picked)) do
                for _, row in ipairs(uncheckedBlock(ctx, guid, profession)) do
                    rows[#rows + 1] = row
                end
            end
        end
    end

    for _, row in ipairs(notInPlan(ctx, characters, inOrder)) do
        rows[#rows + 1] = row
    end
    return rows
end

-- Rows builds the left pane rows for the plan tab and never throws: a
-- damaged model degrades to one grey note row.
function PlanLeft.Rows(model, ctx)
    if type(model) ~= "table" then
        model = {}
    end
    if type(ctx) ~= "table" then
        ctx = {}
    end
    local ok, rows = pcall(buildRows, model, ctx)
    if ok and type(rows) == "table" then
        return rows
    end
    return { { style = "note", left = "The plan could not be drawn." } }
end

ns.PlanLeft = PlanLeft

return PlanLeft
