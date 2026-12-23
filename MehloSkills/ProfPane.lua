local _, ns = ...

local ProfPane = {}

ns.ProfPane = ProfPane

-- The recipe detail model: the sub line under the recipe name, the can
-- make rows from the stock index, the materials block and the worth
-- making rows. Pure data only, no frames and no globals, so the pane
-- renders it and tests can build it outside the game. Every module is
-- read at call time, never at load, so load order does not matter.

-- Run a function behind a pcall and hand back its first answer, or nil
-- when the function is missing or throws. Every call into sibling
-- modules, the api stubs and the extensions goes through here, so a
-- damaged save or a throwing extension can never raise out of Model.
local function callSafe(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if not ok then
        return nil
    end
    return value
end

-- Painters behind a pcall. When ProfFormat is missing or throws the
-- raw text stands in, so a line still says something readable instead
-- of losing the string or dying on a concat with nil.
local function grey(text)
    local painted = callSafe(ns.ProfFormat.Grey, text)
    if type(painted) == "string" then
        return painted
    end
    return text
end

local function red(text)
    local painted = callSafe(ns.ProfFormat.Red, text)
    if type(painted) == "string" then
        return painted
    end
    return text
end

local function paint(hex, text)
    local painted = callSafe(ns.ProfFormat.Paint, hex, text)
    if type(painted) == "string" then
        return painted
    end
    return text
end

-- The saved diff words used when the caller gives no difficulty
-- function: the same mapping the tests stub, so the sub still colors.
local function defaultDifficulty(diff)
    if diff == 3 then
        return "Grey", "808080"
    end
    if diff == 2 then
        return "Yellow", "ffff00"
    end
    return "Orange", "ff8040"
end

-- The sub line under the recipe name: the difficulty status, the grey
-- trivial point, the tools it needs and how many it makes.
local function subText(ctx)
    local recipe = ctx.recipe
    local parts = {}
    local word = nil
    local status = nil
    if recipe.learned == true then
        local diffFn = defaultDifficulty
        if type(ctx.difficulty) == "function" then
            diffFn = ctx.difficulty
        end
        local pane = ns.RecipePane
        local ok, w, h, s
        if type(pane) == "table" and type(pane.Effective) == "function" then
            ok, w, h, s = pcall(pane.Effective, recipe, ctx.profession, diffFn)
        end
        if ok and type(w) == "string" then
            word = w
            status = paint(h or "808080", w)
            if s == true then
                status = status .. grey(" when last opened")
            end
        else
            -- No usable difficulty word reads as a plain Learned.
            status = "Learned"
        end
    else
        -- An unlearned recipe's saved diff was recorded from someone
        -- else's skill, so it never colors the sub.
        status = red("Not learned")
    end
    parts[#parts + 1] = status
    local trivial = recipe.trivial
    if type(trivial) == "number" and trivial > 0 then
        -- The grey point rides outside the paint, so it stays plain.
        if word == "Grey" then
            parts[#parts] = parts[#parts] .. ", no skill gain"
        else
            parts[#parts] = parts[#parts] .. ", grey at " .. trivial
        end
    end
    local needs = recipe.needs
    if type(needs) == "table" then
        local names = {}
        for _, entry in ipairs(needs) do
            if type(entry) == "table" and type(entry.name) == "string"
                and (entry.type == 0 or entry.type == 1) then
                names[#names + 1] = entry.name
            end
        end
        if #names > 0 then
            parts[#parts + 1] = table.concat(names, ", ")
        end
    end
    if type(recipe.makes) == "number" and recipe.makes > 1 then
        parts[#parts + 1] = "Makes " .. recipe.makes
    end
    local sep = grey(" · ")
    if type(sep) ~= "string" then
        sep = " · "
    end
    return table.concat(parts, sep)
end

-- The crafts a reagent list allows against one bucket of the memo. A
-- damaged memo or list answers nil, which the caller turns into a
-- plain zero only when the place is known to have been scanned.
local function craftsOf(recipe, memo, field)
    local counts = callSafe(ns.Stock.Crafts, recipe.r, function(id)
        local c = callSafe(memo, id)
        if type(c) == "table" then
            return c[field]
        end
        return nil
    end)
    if type(counts) == "number" then
        return counts
    end
    return nil
end

-- "bags", "bank and mail", "bags, bank and mail": every place but the
-- last joined with a comma, the last two with "and".
local function placeList(names)
    if #names == 1 then
        return names[1]
    end
    local head = {}
    for i = 1, #names - 1 do
        head[i] = names[i]
    end
    return table.concat(head, ", ") .. " and " .. names[#names]
end

-- A heading carries a gap only when it is not the very first line of
-- the list, so the list opens tight at the top.
local function addHeading(lines, text)
    local line = { kind = "heading", left = text }
    if #lines > 0 then
        line.gap = true
    end
    lines[#lines + 1] = line
end

-- The can make rows: how many crafts the viewer's bags, their own
-- places and the whole household allow. An unscanned place reads as
-- unknown, never as an empty zero.
local function addCanMake(lines, ctx, recipe, index, memo)
    if type(index) ~= "table" or type(memo) ~= "function" then
        return nil
    end
    addHeading(lines, "Can make")
    local rowOne = { kind = "row", left = "From your bags" }
    if callSafe(ns.Stock.Recorded, index, ctx.guid, "bags") == true then
        rowOne.right = tostring(craftsOf(recipe, memo, "bags") or 0)
    else
        rowOne.right = grey("bags not recorded yet")
    end
    lines[#lines + 1] = rowOne
    local missing = {}
    for _, place in ipairs({ "bags", "bank", "mail" }) do
        if callSafe(ns.Stock.Recorded, index, ctx.guid, place) ~= true then
            missing[#missing + 1] = place
        end
    end
    local rowTwo = { kind = "row", left = "With your bank and mail too" }
    if #missing > 0 then
        rowTwo.right = grey(placeList(missing) .. " not recorded yet")
    else
        rowTwo.right = tostring(craftsOf(recipe, memo, "own") or 0)
    end
    lines[#lines + 1] = rowTwo
    return nil
end

-- The viewed character's own learned recipe that crafts one item, the
-- first one found across their professions, or nil when none.
local function findSubRecipe(ctx, itemID)
    local skills = ctx.skillsDB
    if type(skills) ~= "table" or type(skills.characters) ~= "table" then
        return nil
    end
    local record = skills.characters[ctx.guid]
    if type(record) ~= "table" or type(record.professions) ~= "table" then
        return nil
    end
    for _, prof in pairs(record.professions) do
        if type(prof) == "table" and type(prof.recipes) == "table" then
            for _, entry in ipairs(prof.recipes) do
                if type(entry) == "table" and entry.learned == true
                    and entry.out == itemID then
                    return entry
                end
            end
        end
    end
    return nil
end

-- How many crafts the viewer's own version of the item allows from
-- their bags, times what one craft makes. nil when they do not know a
-- recipe for it, their bags were never scanned, or the list is unusable.
local function viewerCraftsFor(ctx, memo, index, itemID)
    local sub = findSubRecipe(ctx, itemID)
    if type(sub) ~= "table" then
        return nil
    end
    if type(index) ~= "table" then
        return nil
    end
    if callSafe(ns.Stock.Recorded, index, ctx.guid, "bags") ~= true then
        return nil
    end
    local crafts = callSafe(ns.Stock.Crafts, sub.r, function(id)
        local c = callSafe(memo, id)
        if type(c) == "table" then
            return c.bags
        end
        return nil
    end)
    if type(crafts) ~= "number" then
        return nil
    end
    local makes = 1
    if type(sub.makes) == "number" then
        makes = sub.makes
    end
    return crafts * makes
end

-- The maker lookup the materials block asks per reagent: whether the
-- viewer knows a recipe for the item, which other characters do, and
-- how many the viewer could craft from their own bags.
local function makeMakers(ctx, memo, index)
    return function(itemID)
        local knowers = callSafe(ns.Knowers.Get, ctx.skillsDB)
        local making = callSafe(ns.Knowers.Making, knowers, itemID)
        if type(making) ~= "table" then
            making = {}
        end
        local viewerKnows = false
        local others = {}
        for _, guid in ipairs(making) do
            if guid == ctx.guid then
                viewerKnows = true
            elseif type(guid) == "string" then
                others[#others + 1] = guid
            end
        end
        table.sort(others, function(a, b)
            local nameA = callSafe(ns.ProfFormat.NameOf, ctx, a) or a
            local nameB = callSafe(ns.ProfFormat.NameOf, ctx, b) or b
            if nameA ~= nameB then
                return nameA < nameB
            end
            return a < b
        end)
        return {
            viewerKnows = viewerKnows,
            others = others,
            viewerCrafts = viewerCraftsFor(ctx, memo, index, itemID),
        }
    end
end

-- Painted helpers for the worth rows, so a missing ProfFormat degrades
-- to raw text instead of a concat with nil. Who paints one entry's name
-- or nil when the guid is not a string.
local function whoOf(ctx, guid)
    local painted = callSafe(ns.ProfFormat.Who, ctx, guid)
    if type(painted) == "string" then
        return painted
    end
    return nil
end

local function joinOf(parts)
    local painted = callSafe(ns.ProfFormat.Join, parts)
    if type(painted) == "string" then
        return painted
    end
    return nil
end

local function moneyOf(unit)
    local painted = callSafe(ns.ProfFormat.Money, unit)
    if type(painted) == "string" then
        return painted
    end
    return nil
end

local function ageOf(now, seen)
    local painted = callSafe(ns.ProfFormat.Age, now, seen)
    if type(painted) == "string" then
        return painted
    end
    return nil
end

-- The upgrade row: which worn slot the recipe output improves, who
-- wears it now and how long ago their gear was seen. The extension
-- takes the recipe output and, for a learned recipe, the viewer as the
-- likely crafter, so it can prefer their own version.
local function upgradeRow(ctx, recipe, learned)
    local ext = ctx.ext
    if type(ext) ~= "table" then
        return nil
    end
    local crafter = nil
    if learned then
        crafter = ctx.guid
    end
    local answer = callSafe(ext.upgrade, recipe.out, crafter)
    if type(answer) ~= "table" or type(answer.slot) ~= "string"
        or type(answer.who) ~= "table" or #answer.who < 1 then
        return nil
    end
    -- Only entries that name a wearer as a string can be listed; an
    -- answer left with none of them gives no row at all.
    local names = {}
    local oldest = nil
    local allSeen = true
    local count = 0
    for _, entry in ipairs(answer.who) do
        if type(entry) == "table" and type(entry.guid) == "string" then
            local painted = whoOf(ctx, entry.guid)
            if painted ~= nil then
                count = count + 1
                names[count] = painted
            end
            -- The age needs every kept wearer stamped, oldest first.
            if type(entry.seen) == "number" then
                if oldest == nil or entry.seen < oldest then
                    oldest = entry.seen
                end
            else
                allSeen = false
            end
        else
            allSeen = false
        end
    end
    if count < 1 then
        return nil
    end
    local right = nil
    local namesText = joinOf(names)
    if namesText == nil then
        return nil
    end
    if allSeen and type(ctx.now) == "number" and oldest ~= nil then
        local age = ageOf(ctx.now, oldest)
        if age ~= nil then
            right = grey("gear seen " .. age)
        end
    end
    if right == nil then
        right = grey("gear age unknown")
    end
    return { kind = "row", left = answer.slot .. " upgrade for " .. namesText, right = right }
end

-- The leveling row: the extension's step list filtered to the steps
-- for this recipe, kept in list order.  A step matches when it crafts
-- the recipe's output item, or when it is an enchant entry matching
-- by spell id or recipe name (so an enchant step with no output never
-- matches every recipe that has no output).
local function levelingRow(ctx, recipe)
    local ext = ctx.ext
    if type(ext) ~= "table" then
        return nil
    end
    local answer = callSafe(ext.steps, ctx.professionName)
    if type(answer) ~= "table" then
        return nil
    end
    local parts = {}
    for _, entry in ipairs(answer) do
        if type(entry) == "table"
            and type(entry.from) == "number" and type(entry.to) == "number"
            and ((entry.out ~= nil and entry.out == recipe.out)
                or (entry.spell ~= nil
                    and (entry.spell == recipe.recipeID
                        or (type(entry.recipe) == "string" and entry.recipe == recipe.name)))) then
            parts[#parts + 1] = entry.from .. " to " .. entry.to
        end
    end
    if #parts < 1 then
        return nil
    end
    local text = joinOf(parts)
    if text == nil then
        return nil
    end
    text = "skill " .. text
    return { kind = "row", left = "Leveling route", right = text }
end

-- The sale row: what one craft sells for after the auction cut, with
-- the price age when both the now and the answer's seen are known.
local function saleRow(ctx, recipe)
    local ext = ctx.ext
    if type(ext) ~= "table" then
        return nil
    end
    local answer = callSafe(ext.sale, recipe.out)
    if type(answer) ~= "table" or type(answer.unit) ~= "number"
        or answer.unit <= 0 or answer.unit == math.huge then
        return nil
    end
    local money = moneyOf(answer.unit)
    if money == nil then
        return nil
    end
    local left = "Sells for, after the cut"
    if type(ctx.now) == "number" and type(answer.seen) == "number" then
        local age = ageOf(ctx.now, answer.seen)
        if age ~= nil then
            left = left .. " " .. grey("(" .. age .. ")")
        end
    end
    return { kind = "row", left = left, right = money }
end

-- The Worth making section: up to three rows collected first, so the
-- heading only appears when at least one hint actually produced
-- something. Called last, after the materials block.
local function addWorth(lines, ctx, recipe, learned)
    local rows = {}
    local row = upgradeRow(ctx, recipe, learned)
    if row ~= nil then
        rows[#rows + 1] = row
    end
    row = levelingRow(ctx, recipe)
    if row ~= nil then
        rows[#rows + 1] = row
    end
    row = saleRow(ctx, recipe)
    if row ~= nil then
        rows[#rows + 1] = row
    end
    if #rows > 0 then
        addHeading(lines, "Worth making?")
        for _, worthRow in ipairs(rows) do
            lines[#lines + 1] = worthRow
        end
    end
end

-- The body of Model, run inside one pcall so any surprise anywhere
-- still leaves the caller with nil instead of an error.
local function build(ctx)
    local recipe = ctx.recipe
    local out = {
        name = recipe.name,
        itemID = recipe.out,
        learned = recipe.learned == true,
        sub = subText(ctx),
        lines = {},
        pending = false,
    }
    local lines = out.lines
    local api = ctx.api
    local icon = nil
    if type(api) == "table" then
        icon = callSafe(api.ItemIcon, recipe.out)
    end
    if type(icon) ~= "number" and type(recipe.icon) == "number" then
        icon = recipe.icon
    end
    if type(icon) == "number" then
        out.icon = icon
    end
    local index = callSafe(ns.Stock.Get, ctx.bagsDB)
    if type(index) ~= "table" then
        index = nil
    end
    local memo = nil
    if type(index) == "table" then
        memo = callSafe(ns.Stock.Memo, index, ctx.guid)
        if type(memo) ~= "function" then
            memo = nil
        end
    end
    local makers = makeMakers(ctx, memo, index)
    local materials = callSafe(ns.ProfMaterials.Build, {
        recipe = recipe,
        guid = ctx.guid,
        loggedGuid = ctx.loggedGuid,
        skillsDB = ctx.skillsDB,
        bagsDB = ctx.bagsDB,
        now = ctx.now,
        api = api,
        ext = ctx.ext,
        index = index,
        memo = memo,
        makers = makers,
    })
    if materials ~= nil then
        -- Can make rows only when the viewer knows the recipe and a
        -- stock index exists to count against.
        if out.learned then
            addCanMake(lines, ctx, recipe, index, memo)
            if materials.others == true
                and type(index) == "table" and type(memo) == "function" then
                lines[#lines + 1] = {
                    kind = "row",
                    left = "With all characters",
                    right = tostring(craftsOf(recipe, memo, "all") or 0),
                }
            end
        end
        addHeading(lines, "Materials for 1")
        for _, line in ipairs(materials.lines or {}) do
            lines[#lines + 1] = line
        end
        if materials.pending == true then
            out.pending = true
        end
    else
        -- No usable reagent list: one note that fits the learned flag.
        if out.learned then
            lines[#lines + 1] = {
                kind = "note",
                left = grey("Reagents not recorded yet."),
            }
        else
            lines[#lines + 1] = {
                kind = "note",
                left = grey("Materials are not recorded yet. Open this "
                    .. "profession once on this character to record them."),
            }
        end
    end
    -- RequestsUI can add its own lines (for example pending requests)
    -- ahead of the worth summary.
    if type(ns.RequestsUI) == "table" and type(ns.RequestsUI.RecipeLines) == "function" then
        for _, line in ipairs(ns.RequestsUI.RecipeLines(ctx)) do
            lines[#lines + 1] = line
        end
    end
    addWorth(lines, ctx, recipe, out.learned)
    return out
end

--- Model turns a recipe context into the detail lines, or nil when the
--- context or the recipe name is damaged. It never throws: the whole
--- build runs inside one pcall.
function ProfPane.Model(ctx)
    if type(ctx) ~= "table" or type(ctx.recipe) ~= "table"
        or type(ctx.recipe.name) ~= "string" then
        return nil
    end
    local ok, out = pcall(build, ctx)
    if not ok then
        return nil
    end
    return out
end

return ProfPane
