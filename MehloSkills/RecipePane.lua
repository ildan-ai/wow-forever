local _, ns = ...

local unpack = unpack or table.unpack

local RecipePane = {}
ns.RecipePane = RecipePane

-- The pure half of the recipe pane: which difficulty word a row earns,
-- what color and craft count a list row shows, and the detail table the
-- pane renders. Like Stock, Knowers and RecipeMaterials: no frames, no
-- globals, every module and api read at call time.

-- Color hexes spelled out so the wrapped text stays readable and every
-- line keeps the |cff<hex>text|r shape the pane expects.
local GREEN = "40c040"
local RED = "ff4040"
local GREY = "808080"

local function wrap(hex, text)
    return "|cff" .. hex .. text .. "|r"
end

-- Call anything the save, the game api or a sibling module could break
-- on. Every api call goes through here so a damaged save or a throwing
-- function degrades to a plain nil instead of an error.
local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local results = { pcall(fn, ...) }
    if not results[1] then
        return nil
    end
    return unpack(results, 2)
end

-- Split a six digit hex color into the 0..1 components the row color
-- needs. A damaged hex simply leaves the color unset.
local function hexToColor(hex)
    if type(hex) ~= "string" or #hex ~= 6 then
        return nil
    end
    local n = tonumber(hex, 16)
    if not n then
        return nil
    end
    return math.floor(n / 65536) / 255, math.floor(n / 256) % 256 / 255, n % 256 / 255
end

-- A character name via RecipeMaterials, read at call time so load order
-- never matters; a missing module degrades to the placeholder name.
local function nameOf(ctx, guid)
    local materials = ns.RecipeMaterials
    if type(materials) == "table" and type(materials.NameOf) == "function" then
        local ok, name = pcall(materials.NameOf, ctx, guid)
        if ok and type(name) == "string" then
            return name
        end
    end
    return "Unknown"
end

-- The difficulty word a learned recipe really is, given the character's
-- current skill. Returns word, hex, stale for learned recipes only: an
-- unlearned recipe's saved diff was recorded from someone else's skill,
-- so it is never used.
function RecipePane.Effective(recipe, profession, difficulty)
    if type(recipe) ~= "table" or recipe.learned ~= true then
        return nil
    end
    local skill = type(profession) == "table" and profession.skill or nil
    -- At or above the trivial point the recipe is grey no matter what
    -- diff was recorded when it was learned, and that never goes stale.
    if type(skill) == "number" and type(recipe.trivial) == "number"
        and skill >= recipe.trivial then
        local word, hex = call(difficulty, 3)
        return word, hex, false
    end
    if type(recipe.diff) ~= "number" then
        return nil
    end
    local word, hex = call(difficulty, recipe.diff)
    if word == nil then
        return nil
    end
    -- The saved diff is only trustworthy when the skill is known and
    -- has not moved since the scan that wrote it; a missing skill or a
    -- missing stamp both count as moved, so they read as stale.
    local skillAtScan = type(profession) == "table" and profession.skillAtScan or nil
    local stale = not (type(skill) == "number" and skillAtScan == skill)
    return word, hex, stale
end

-- One list row's extras: the difficulty color of a learned recipe and
-- how many crafts the viewed character's own bags allow. Bank copies do
-- not count here, only what this character carries.
function RecipePane.RowInfo(recipe, profession, index, guid, difficulty)
    local info = {}
    if type(recipe) ~= "table" or recipe.learned ~= true then
        -- An unlearned row stays plain and silent.
        return info
    end
    local _, hex, stale = RecipePane.Effective(recipe, profession, difficulty)
    -- A stale difficulty must not color the row: the saved diff may no
    -- longer match the character's real skill. An exact grey from the
    -- trivial rule has stale false and still colors.
    if not stale then
        local r, g, b = hexToColor(hex)
        if r then
            info.color = { r = r, g = g, b = b }
        end
    end
    -- Crafts need both a bag index to count in and a reagent list to
    -- count against; without either the count is simply unknown.
    if index ~= nil and type(recipe.r) == "table" then
        local stock = ns.Stock
        -- When the bags save has no record for this character its bags
        -- are unknown, not empty, so no craft count is claimed. Known
        -- is read through ns.Stock at call time; without it the count
        -- behaves as before.
        local known = call(stock and stock.Known, index, guid)
        if known ~= false then
            local n = call(stock.Crafts, recipe.r, function(id)
                return call(stock.BagCount, index, id, guid)
            end)
            if type(n) == "number" then
                info.crafts = n
            end
        end
    end
    return info
end

-- The learned skill line: profession and skill, the colored difficulty
-- word, a stale note when the scan is old, and the grey point.
local function learnedStats(ctx, parts)
    local recipe = ctx.recipe
    local profession = ctx.profession
    local base = type(ctx.professionName) == "string" and ctx.professionName or ""
    local skill = type(profession) == "table" and profession.skill or nil
    if type(skill) == "number" then
        base = base == "" and tostring(skill) or base .. " " .. tostring(skill)
    end
    local word, hex, stale = RecipePane.Effective(recipe, profession, ctx.difficulty)
    if word then
        local colored = wrap(hex or GREY, word)
        base = base == "" and colored or base .. " - " .. colored
        if stale then
            base = base .. " when last opened"
        end
    end
    local trivial = recipe.trivial
    if type(trivial) == "number" and trivial > 0 then
        if word == "Grey" then
            -- Grey means nothing is learned from crafting it any more.
            base = base == "" and "no skill gain" or base .. ", no skill gain"
        elseif base ~= "" then
            base = base .. ", grey at " .. tostring(trivial)
        else
            base = "Grey at " .. tostring(trivial)
        end
    end
    if base ~= "" then
        parts[#parts + 1] = base
    end
end

-- The unlearned lines: where the character's skill stands and where the
-- recipe would turn grey. No colors, because nothing is crafted yet.
local function unlearnedStats(ctx, parts)
    local recipe = ctx.recipe
    local profession = ctx.profession
    local skill = type(profession) == "table" and profession.skill or nil
    if type(skill) == "number" then
        local max = type(profession) == "table" and profession.max or nil
        local line = "Your " .. tostring(ctx.professionName) .. " is " .. tostring(skill)
        if type(max) == "number" then
            line = line .. " of " .. tostring(max)
        end
        parts[#parts + 1] = line
    end
    if type(recipe.trivial) == "number" and recipe.trivial > 0 then
        parts[#parts + 1] = "grey at " .. tostring(recipe.trivial)
    end
end

-- The Nearby and Tool needs, with a blank line after them when any
-- appeared. Unknown need types are skipped so the pane never claims
-- whether a need is met.
local function addNeeds(lines, recipe)
    local added = false
    if type(recipe.needs) == "table" then
        for _, need in ipairs(recipe.needs) do
            if type(need) == "table" and type(need.name) == "string" then
                if need.type == 0 then
                    lines[#lines + 1] = "Nearby: " .. need.name
                    added = true
                elseif need.type == 1 then
                    lines[#lines + 1] = "Tool: " .. need.name
                    added = true
                end
            end
        end
    end
    if added then
        lines[#lines + 1] = ""
    end
end

-- Other characters who also know this recipe, in name order. The viewed
-- character is left out because the pane is about who else can help.
local function addKnownBy(lines, ctx)
    local recipe = ctx.recipe
    if type(recipe.recipeID) ~= "number" then
        return
    end
    local knowers = ns.Knowers
    if type(knowers) ~= "table" then
        return
    end
    local index = call(knowers.Get, ctx.skillsDB)
    if type(index) ~= "table" then
        return
    end
    local guids = call(knowers.Of, index, recipe.recipeID)
    if type(guids) ~= "table" then
        return
    end
    local named = {}
    for _, guid in ipairs(guids) do
        if guid ~= ctx.guid then
            named[#named + 1] = nameOf(ctx, guid)
        end
    end
    if #named == 0 then
        return
    end
    table.sort(named)
    lines[#lines + 1] = "Known by: " .. table.concat(named, ", ")
end

-- The full detail table the pane shows for one recipe.
function RecipePane.Detail(ctx)
    if type(ctx) ~= "table" then
        return nil
    end
    local recipe = type(ctx.recipe) == "table" and ctx.recipe or {}
    local learned = recipe.learned and true or false
    local detail = {
        kind = "recipe",
        learned = learned,
        status = learned and "Learned" or "Not learned",
        name = type(recipe.name) == "string" and recipe.name or "",
    }

    -- Icon: the api's icon wins because it is always current, the saved
    -- one is the fallback for items the api does not know yet.
    local api = type(ctx.api) == "table" and ctx.api or nil
    if type(recipe.out) == "number" then
        local icon = call(api and api.ItemIcon, recipe.out)
        if type(icon) == "number" then
            detail.icon = icon
        end
    end
    if detail.icon == nil and type(recipe.icon) == "number" then
        detail.icon = recipe.icon
    end

    -- Meta: what the recipe makes. An uncached name falls back to the
    -- item id and marks the whole detail pending.
    local pending = nil
    if type(recipe.out) == "number" then
        local name = call(api and api.ItemName, recipe.out)
        if not (type(name) == "string" and name ~= "") then
            name = "Item " .. tostring(recipe.out)
            pending = true
        end
        local makes = type(recipe.makes) == "number" and recipe.makes or nil
        local many = makes ~= nil and makes > 1
        local meta = "Makes: " .. name
        if many then
            meta = meta .. " x" .. tostring(makes)
        end
        -- The title already says the output name when they match and
        -- there is no multiplier to add.
        if not (name == recipe.name and not many) then
            detail.meta = meta
        end
    end

    -- Stats: the skill line(s) above the description.
    local stats = {}
    if learned then
        learnedStats(ctx, stats)
    else
        unlearnedStats(ctx, stats)
    end
    if #stats > 0 then
        detail.stats = stats
    end

    -- Description: needs, then the materials block or its placeholder,
    -- then who else knows the recipe.
    local lines = {}
    addNeeds(lines, recipe)
    local materials = ns.RecipeMaterials
    local matLines, matPending
    if type(materials) == "table" and type(materials.Lines) == "function" then
        matLines, matPending = call(materials.Lines, ctx)
    end
    if type(matLines) == "table" then
        for _, line in ipairs(matLines) do
            lines[#lines + 1] = line
        end
    elseif learned then
        lines[#lines + 1] = "Reagents not recorded yet."
    else
        lines[#lines + 1] = "Materials are not recorded yet. "
            .. "Open this profession once on this character to record them."
    end
    addKnownBy(lines, ctx)
    detail.description = table.concat(lines, "\n")

    -- Pending means some name was missing somewhere; never show a false
    -- positive just because the materials module is absent.
    detail.pending = (pending == true) or (matPending == true)
    return detail
end

return RecipePane
