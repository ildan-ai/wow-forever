local _, ns = ...

local PlanTips = {}

-- Pure hover text builders for the Plan tab. Each function turns a piece
-- of the planner result into a tip table the drawing file can show, and
-- nothing here touches the UI or the saved data, so tests load it
-- standalone. Every builder returns a fresh table and gives nil for
-- inputs that cannot make a tip.

-- A tip is { title, icon, lines, blocks, foot }; a block groups rows
-- under a heading with an optional total. Kept as plain data so the
-- drawing file stays free to lay it out however it likes.

-- Small lookup with a fallback: the shared modules may be missing when
-- this file loads alone, so every cross module call is guarded.
local function itemTitle(ctx, item)
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.ItemName) == "function" then
        return ns.PlanModel.ItemName(ctx, item)
    end
    return "item " .. tostring(item)
end

local function whoFor(ctx, guid, suffix)
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.Who) == "function" then
        return ns.PlanModel.Who(ctx, guid, suffix)
    end
    return tostring(guid)
end

-- The icon comes from the game and the name source can be half broken,
-- so the lookup runs inside a pcall and only a number counts as an icon.
local function iconFor(ctx, item)
    if type(ctx) ~= "table" or type(ctx.itemIcon) ~= "function" then
        return nil
    end
    local ok, icon = pcall(ctx.itemIcon, item)
    if ok and type(icon) == "number" then
        return icon
    end
    return nil
end

-- At least one craft always happens, so the floor tip speaks about the
-- minimum, not a precise count: yellow and green crafts waste points.
function PlanTips.Floor(crafts, note)
    if type(crafts) ~= "number" or crafts < 1 then
        return nil
    end
    local plural = "s"
    if crafts == 1 then
        plural = ""
    end
    local lines = { "One skill point per craft. A recipe that is yellow or green for this character gives fewer points, so you may need more crafts." }
    if type(note) == "string" and note ~= "" then
        lines[2] = note
    end
    return {
        title = "At least " .. crafts .. " craft" .. plural,
        icon = nil,
        lines = lines,
        blocks = nil,
        foot = nil,
    }
end

-- A gathering step tip shows what to collect and where. The caller's
-- tip list is copied, not shared, so edits never leak back.
function PlanTips.Gather(step)
    if type(step) ~= "table"
        or type(step.from) ~= "number"
        or type(step.to) ~= "number"
        or type(step.tip) ~= "table" then
        return nil
    end
    local lines = {}
    for _, line in ipairs(step.tip) do
        if type(line) == "string" then
            lines[#lines + 1] = line
        end
    end
    return {
        title = "Gathering, " .. step.from .. " to " .. step.to,
        icon = nil,
        lines = lines,
        blocks = nil,
        foot = nil,
    }
end

-- A profession with no route at all reads as a clear exclusion, not as
-- an error, so the player knows why the tab stays quiet about it.
function PlanTips.NoSteps(profession)
    if type(profession) ~= "string" or profession == "" then
        return nil
    end
    return {
        title = profession,
        icon = nil,
        lines = { "Mehlo has no leveling steps for " .. profession .. ". It stays out of the plan." },
        blocks = nil,
        foot = nil,
    }
end

-- A skill range no checked route covers is reported as a gap. When the
-- plan still carries a range it plans from the far end, and the tip
-- says so instead of leaving the reader to guess.
function PlanTips.Gap(profession, from, to, planned)
    if type(profession) ~= "string" or type(from) ~= "number" or type(to) ~= "number" then
        return nil
    end
    local tail = ""
    if planned == true then
        tail = " It plans from " .. to .. "."
    end
    return {
        title = "No step in the route, " .. from .. " to " .. to,
        icon = nil,
        lines = { "No checked guide route covers these skill points for " .. profession .. ". The plan does not guess one." .. tail },
        blocks = nil,
        foot = nil,
    }
end

-- How much each pick wants of one item: the sum over every step need
-- that names the item, kept in pick order and only for nonzero wants.
local function wantedList(result, item)
    local wanted = {}
    if type(result.picks) ~= "table" then
        return wanted
    end
    for i, pick in ipairs(result.picks) do
        if type(pick) == "table" then
            local sum = 0
            if type(pick.steps) == "table" then
                for _, step in ipairs(pick.steps) do
                    if type(step) == "table" and type(step.needs) == "table" then
                        for _, need in ipairs(step.needs) do
                            if type(need) == "table" and need.item == item
                                and type(need.need) == "number" then
                                sum = sum + need.need
                            end
                        end
                    end
                end
            end
            if sum > 0 then
                wanted[#wanted + 1] = {
                    pick = i,
                    guid = pick.guid,
                    profession = pick.profession,
                    want = sum,
                }
            end
        end
    end
    return wanted
end

-- The suffix only joins when a profession name exists, so junk input
-- cannot turn into text like ", nil" on screen.
local function whoWithProfession(ctx, guid, profession)
    local suffix = nil
    if type(profession) == "string" then
        suffix = ", " .. profession
    end
    return whoFor(ctx, guid, suffix)
end

-- Held copies grouped per character: one row per guid, ascending guid,
-- with the nonzero places spelled out in the fixed bags, bank, mail
-- order so the text never depends on the index's internal sort.
local function heldBlock(ctx, item)
    if type(ctx) ~= "table" or type(ctx.stock) ~= "table" then
        return nil
    end
    if type(ns.Stock) ~= "table" or type(ns.Stock.Holders) ~= "function" then
        return nil
    end
    local holders = ns.Stock.Holders(ctx.stock, item, nil)
    if type(holders) ~= "table" or #holders == 0 then
        return nil
    end
    local groups = {}
    local byGuid = {}
    for _, holder in ipairs(holders) do
        if type(holder) == "table" then
            local guid = holder.guid
            local group = byGuid[guid]
            if not group then
                group = { guid = guid, total = 0, counts = {} }
                byGuid[guid] = group
                groups[#groups + 1] = group
            end
            local count = 0
            if type(holder.count) == "number" then
                count = holder.count
            end
            group.total = group.total + count
            local place = holder.place
            if type(place) == "string" then
                group.counts[place] = (group.counts[place] or 0) + count
            end
        end
    end
    table.sort(groups, function(a, b)
        return tostring(a.guid) < tostring(b.guid)
    end)
    local rows = {}
    local grand = 0
    for _, group in ipairs(groups) do
        local pieces = {}
        -- The place order is fixed by hand so mail can never leap
        -- ahead of bags just because of a table walk order.
        for _, place in ipairs({ "bags", "bank", "mail" }) do
            local count = group.counts[place] or 0
            if count > 0 then
                pieces[#pieces + 1] = place .. " " .. count
            end
        end
        local who = whoFor(ctx, group.guid)
        if group.guid == ctx.loggedGuid
            and type(ns.ProfFormat) == "table"
            and type(ns.ProfFormat.Grey) == "function" then
            who = who .. ns.ProfFormat.Grey(" (you)")
        end
        rows[#rows + 1] = { who, tostring(group.total) .. " (" .. table.concat(pieces, ", ") .. ")" }
        grand = grand + group.total
    end
    return {
        heading = "Held",
        rows = rows,
        total = { "Total", tostring(grand) },
    }
end

-- Which picks the contested units were given out to: the first winner
-- plus every later claim on the same item, each pick listed once,
-- sorted by pick index.
local function givenEntries(result, item, c)
    local given = {}
    local used = {}
    local function add(entry)
        if type(entry) == "table" and type(entry.pick) == "number"
            and not used[entry.pick] then
            used[entry.pick] = true
            given[#given + 1] = {
                pick = entry.pick,
                guid = entry.guid,
                got = entry.got,
            }
        end
    end
    add(c.first)
    if type(result.contested) == "table" then
        for _, entry in ipairs(result.contested) do
            if type(entry) == "table" and entry.item == item then
                add(entry.later)
            end
        end
    end
    table.sort(given, function(a, b)
        return a.pick < b.pick
    end)
    return given
end

local function buildContested(model, ctx, c)
    local result = model.result
    local item = c.item

    local tip = {}
    tip.title = itemTitle(ctx, item)
    tip.icon = iconFor(ctx, item)

    local wanted = wantedList(result, item)
    tip.lines = { #wanted .. " plans want it. Each held unit is given out once." }

    local wantByPick = {}
    local wantSum = 0
    for _, w in ipairs(wanted) do
        wantByPick[w.pick] = w
        wantSum = wantSum + w.want
    end

    local blocks = {}

    local wantedRows = {}
    for _, w in ipairs(wanted) do
        wantedRows[#wantedRows + 1] = { whoWithProfession(ctx, w.guid, w.profession), tostring(w.want) }
    end
    blocks[#blocks + 1] = {
        heading = "Wanted, in pick order",
        rows = wantedRows,
        total = { "Total", tostring(wantSum) },
    }

    local held = heldBlock(ctx, item)
    if held then
        blocks[#blocks + 1] = held
    end

    -- A pick short of its want is named as short, and the total short
    -- count feeds the foot line so the reader sees the gap at a glance.
    local givenRows = {}
    local totalShort = 0
    for _, entry in ipairs(givenEntries(result, item, c)) do
        local got = 0
        if type(entry.got) == "number" then
            got = entry.got
        end
        local text = "gets " .. tostring(got)
        local w = wantByPick[entry.pick]
        if w and type(w.want) == "number" and w.want - got > 0 then
            text = text .. ", short " .. (w.want - got)
            totalShort = totalShort + (w.want - got)
        end
        givenRows[#givenRows + 1] = { whoFor(ctx, entry.guid), text }
    end
    blocks[#blocks + 1] = {
        heading = "Given out",
        rows = givenRows,
        total = nil,
    }

    -- The foot names the shortfall, then any crafts the plan already
    -- schedules for the item, since those close part of the gap.
    local foot = ""
    if totalShort > 0 then
        foot = "Short " .. totalShort .. "."
    end
    local crafts = 0
    local makes = 0
    if type(result.craft) == "table" then
        for _, entry in ipairs(result.craft) do
            if type(entry) == "table" and entry.out == item
                and type(entry.crafts) == "number" then
                crafts = crafts + entry.crafts
                local per = 0
                if type(entry.makes) == "number" then
                    per = entry.makes
                end
                makes = makes + entry.crafts * per
            end
        end
    end
    if crafts > 0 then
        if foot ~= "" then
            foot = foot .. " "
        end
        local plural = "s"
        if crafts == 1 then
            plural = ""
        end
        foot = foot .. "The plan crafts " .. crafts .. " time" .. plural
            .. " (makes " .. makes .. ")."
    end
    tip.blocks = blocks
    if foot ~= "" then
        tip.foot = foot
    else
        tip.foot = nil
    end
    return tip
end

-- The contested item tip. The whole build runs under a pcall because a
-- damaged result table must degrade to no tip, never break the tab.
function PlanTips.Contested(model, ctx, c)
    if type(model) ~= "table" or type(model.result) ~= "table" or type(c) ~= "table" then
        return nil
    end
    local ok, tip = pcall(buildContested, model, ctx, c)
    if ok then
        return tip
    end
    return nil
end

function PlanTips.CheaperWay(alt)
    if type(alt) ~= "table" then
        return nil
    end
    local lines = {}
    if alt.saveCopper ~= nil then
        local pct = math.floor((alt.savePct or 0) * 100)
        local routeSpend = (alt.spend or 0) + alt.saveCopper
        lines[#lines + 1] = "Route spends " .. tostring(math.floor(routeSpend)) .. "c."
        lines[#lines + 1] = "This alternative spends " .. tostring(math.floor(alt.spend or 0)) .. "c."
        lines[#lines + 1] = "Saves " .. tostring(math.floor(alt.saveCopper)) .. "c (" .. pct .. " percent)."
    end
    if alt.back ~= nil then
        lines[#lines + 1] = "Come back: " .. tostring(math.floor(alt.back)) .. "c."
    end
    -- Make-or-buy: for reagents a learned recipe crafts cheaper than the
    -- market, one line each, plain copper amounts. Costs are already
    -- per unit; when the craft yields more than one per craft that is
    -- said out loud so the numbers stay comparable.
    if type(alt.parts) == "table" then
        for _, part in ipairs(alt.parts) do
            if type(part) == "table" and type(part.buyCost) == "number"
                and type(part.craftCost) == "number" then
                local save = part.buyCost - part.craftCost
                if save > 0 then
                    local name = part.name
                    if type(name) ~= "string" or name == "" then
                        name = "item " .. tostring(part.itemId)
                    end
                    local line = name .. ": buy " .. tostring(math.floor(part.buyCost))
                        .. "c, make " .. tostring(math.floor(part.craftCost)) .. "c"
                    if type(part.makes) == "number" and part.makes > 1 then
                        line = line .. " per unit"
                    end
                    line = line .. " (saves " .. tostring(math.floor(save)) .. "c)"
                    lines[#lines + 1] = line
                end
            end
        end
    end
    return {
        title = alt.recipe,
        icon = nil,
        lines = lines,
        blocks = nil,
        foot = "What you hold counts as free. The game does not say when it turns yellow.",
    }
end

ns.PlanTips = PlanTips

return PlanTips
