local _, ns = ...

local PlanRight = {}

-- Pure row builder for the right pane of the Plan tab: the buy list, the
-- send lists, the craft list, the learn list and the record notes, all as
-- the shared row model. It touches no frames and no saved data, so tests
-- load it standalone. Every cross module call happens at call time, so a
-- missing module degrades instead of breaking the file that loaded first.

PlanRight.OLD_RECORD_SECONDS = 259200

-- Guarded helpers. Each one answers with usable text or nil so the row
-- walk never has to decide between a string and a false value.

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

local function plainName(ctx, guid)
    if type(ns.ProfFormat) == "table" and type(ns.ProfFormat.NameOf) == "function" then
        return ns.ProfFormat.NameOf({ skillsDB = ctx.skills, bagsDB = ctx.bags }, guid)
    end
    return tostring(guid)
end

local function ageText(ctx, seen)
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.Age) == "function" then
        return ns.PlanModel.Age(ctx, seen)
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
    return nil
end

local function grey(text)
    if type(ns.ProfFormat) == "table" and type(ns.ProfFormat.Grey) == "function" then
        return ns.ProfFormat.Grey(text)
    end
    return text
end

local function placeWord(place)
    if type(ns.PlanModel) == "table" and type(ns.PlanModel.PlaceWord) == "function" then
        return ns.PlanModel.PlaceWord(place)
    end
    return "records"
end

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

-- The warning rows that always lead the pane, in fixed order: missing
-- bags first, then undated records, then the stale record, then banks.
local function warningRows(rows, model, ctx)
    local result = model.result
    local stockMissing = result.stockMissing == true
    if stockMissing then
        rows[#rows + 1] = {
            style = "warn",
            left = "Holdings are not recorded yet, because Mehlo Bags is not installed. "
                .. "The plan lists everything to buy.",
        }
    end
    if not stockMissing then
        for _, u in ipairs(type(result.undated) == "table" and result.undated or {}) do
            rows[#rows + 1] = {
                style = "warn",
                left = plainName(ctx, u.guid) .. "'s " .. placeWord(u.place)
                    .. " has no date. Open it on " .. plainName(ctx, u.guid)
                    .. " to be sure of these counts.",
            }
        end
    end
    if not stockMissing and type(result.oldest) == "table" and type(result.oldest.seen) == "number"
        and type(ctx.now) == "number"
        and ctx.now - result.oldest.seen > PlanRight.OLD_RECORD_SECONDS then
        local age = ageText(ctx, result.oldest.seen)
        if age ~= nil then
            rows[#rows + 1] = {
                style = "warn",
                left = plainName(ctx, result.oldest.guid) .. "'s " .. placeWord(result.oldest.place)
                    .. " was recorded " .. age .. ". Open it on " .. plainName(ctx, result.oldest.guid)
                    .. " to refresh these counts.",
            }
        end
    end
    if not stockMissing and result.banksKnown == true
        and type(result.banksUnrecorded) == "table" and #result.banksUnrecorded >= 1 then
        if #result.banksUnrecorded == 1 then
            rows[#rows + 1] = {
                style = "warn",
                left = plainName(ctx, result.banksUnrecorded[1].guid)
                    .. "'s bank is not recorded yet. Open the bank on "
                    .. plainName(ctx, result.banksUnrecorded[1].guid) .. " to record it.",
            }
        else
            local names = {}
            for _, b in ipairs(result.banksUnrecorded) do
                names[#names + 1] = plainName(ctx, b.guid)
            end
            rows[#rows + 1] = {
                style = "warn",
                left = "Banks not recorded yet: " .. table.concat(names, ", ")
                    .. ". Open the bank on each to record it.",
            }
        end
    end
end

-- Every item to buy, priced or not, sorted by name then id so the list
-- never depends on the order the planner met them.
local function buyItems(model, ctx)
    local result = model.result
    local items = {}
    -- Wrap instead of writing into the entries: the planner result is a
    -- shared model, and the row builder must not leave marks on it.
    for _, entry in ipairs(type(result.buy) == "table" and result.buy or {}) do
        items[#items + 1] = { entry = entry, name = itemName(ctx, entry.item),
            unpriced = false }
    end
    for _, entry in ipairs(type(result.unpriced) == "table" and result.unpriced or {}) do
        items[#items + 1] = { entry = entry, name = itemName(ctx, entry.item),
            unpriced = true }
    end
    table.sort(items, function(a, b)
        local lowA = string.lower(a.name)
        local lowB = string.lower(b.name)
        if lowA ~= lowB then
            return lowA < lowB
        end
        return (a.entry.item or 0) < (b.entry.item or 0)
    end)
    return items
end

-- One buy row: fresh priced entries show both money columns, stale ones
-- grey out and explain themselves, unpriced ones show the gap honestly.
-- The entry comes wrapped with its display name so the result is never
-- written to.
local function buyRow(rows, ctx, wrapped)
    local entry = wrapped.entry
    if wrapped.unpriced == true then
        rows[#rows + 1] = {
            left = entry.count .. " " .. wrapped.name,
            right = "no price",
            itemID = entry.item,
        }
        return
    end
    local label = entry.count .. " " .. wrapped.name
    if type(entry.old) ~= "boolean" or entry.old ~= true then
        local each = moneyText(entry.unit)
        if each == nil then
            each = "no price"
        end
        local total = moneyText(entry.total)
        if total == nil then
            total = "no price"
        end
        rows[#rows + 1] = {
            left = label,
            mid = each,
            right = total,
            itemID = entry.item,
        }
        return
    end
    local each = moneyText(entry.unit)
    if each == nil then
        each = "no price"
    end
    rows[#rows + 1] = {
        left = grey(label),
        mid = grey(each),
        right = grey("not counted"),
        itemID = entry.item,
    }
    local age = ageText(ctx, entry.seen)
    local ageWord = age
    if ageWord == nil then
        ageWord = "old"
    end
    rows[#rows + 1] = {
        style = "note",
        indent = 14,
        left = "Last price was " .. ageWord .. ", too old to count. It is left out of the total.",
    }
end

-- The whole buy section: heading with the price age, either a plain
-- unpriced list or the column table, then the total with its suffix.
local function buyRows(rows, model, ctx)
    local result = model.result
    local unpriced = type(result.unpriced) == "table" and result.unpriced or {}
    local items = buyItems(model, ctx)
    local oldCount = 0
    for _, entry in ipairs(type(result.buy) == "table" and result.buy or {}) do
        if type(entry.old) == "boolean" and entry.old == true then
            oldCount = oldCount + 1
        end
    end
    local heading = "1. Buy"
    if type(result.oldestPrice) == "number" then
        local age = ageText(ctx, result.oldestPrice)
        if age ~= nil then
            heading = heading .. " " .. grey("(prices " .. age .. ")")
        end
    end
    rows[#rows + 1] = { style = "heading", gap = 10, left = heading }
    if result.priceMissing == true then
        rows[#rows + 1] = {
            style = "note",
            left = "Mehlo Market is not installed, so there are no prices.",
        }
        for _, wrapped in ipairs(items) do
            rows[#rows + 1] = {
                left = wrapped.entry.count .. " " .. wrapped.name,
                itemID = wrapped.entry.item,
                indent = 0,
            }
        end
        return
    end
    rows[#rows + 1] = { style = "dim", left = "Item", mid = "Each", right = "Total" }
    for _, entry in ipairs(items) do
        buyRow(rows, ctx, entry)
    end
    local parts = {}
    if #unpriced > 0 then
        parts[#parts + 1] = #unpriced .. " with no price"
    end
    if oldCount > 0 then
        parts[#parts + 1] = oldCount .. " with an old price left out"
    end
    local suffix = ", all priced"
    if #parts > 0 then
        suffix = ", " .. table.concat(parts, ", ")
    end
    local n = #items
    local plural = "s"
    if n == 1 then
        plural = ""
    end
    local total = moneyText(result.buyTotal)
    if total == nil then
        total = ""
    end
    rows[#rows + 1] = {
        style = "heading",
        rule = true,
        left = "Total for " .. n .. " item" .. plural .. suffix,
        right = total,
    }
end

-- The send sections share one walk: a group row whenever the from and to
-- pair changes, then one row per stack under it.
local function sendRows(rows, model, ctx, entries, heading, withRight)
    rows[#rows + 1] = { style = "heading", gap = 10, left = heading }
    local lastFrom, lastTo = nil, nil
    for _, entry in ipairs(entries) do
        if entry.from ~= lastFrom or entry.to ~= lastTo then
            rows[#rows + 1] = {
                gap = 3,
                left = who(ctx, entry.from) .. " to " .. who(ctx, entry.to),
            }
            lastFrom, lastTo = entry.from, entry.to
        end
        local row = {
            indent = 14,
            left = entry.count .. " " .. itemName(ctx, entry.item),
            itemID = entry.item,
        }
        if withRight then
            row.right = "from " .. placeWord(entry.place)
        end
        rows[#rows + 1] = row
    end
end

-- The craft rows: who crafts what for whom, with the floor tip.
local function craftRows(rows, model, ctx)
    rows[#rows + 1] = {
        style = "heading",
        gap = 10,
        left = "3. Craft first " .. grey("(counts are a floor)"),
    }
    for _, entry in ipairs(model.result.craft) do
        local plural = "s"
        if entry.crafts == 1 then
            plural = ""
        end
        rows[#rows + 1] = {
            indent = 22,
            left = who(ctx, entry.guid) .. ": " .. entry.recipe .. ", for " .. who(ctx, entry.forGuid),
            right = "at least " .. entry.crafts .. " craft" .. plural,
            tip = tip("Floor", entry.crafts),
        }
    end
end

-- The learn rows: which recipes to learn and at what skill.
local function learnRows(rows, model, ctx)
    rows[#rows + 1] = { style = "heading", gap = 10, left = "5. Learn" }
    for _, entry in ipairs(model.result.learn) do
        local note = ""
        if entry.known == "unknown" then
            note = ", if not learned yet"
        end
        rows[#rows + 1] = {
            indent = 22,
            left = who(ctx, entry.guid) .. ": " .. entry.recipe,
            right = "at skill " .. entry.atSkill .. note,
        }
    end
end

-- The record provenance rows, gathered first so the heading only shows
-- when at least one of them exists.
local function recordRows(model, ctx)
    local result = model.result
    local rows = {}
    if type(result.oldest) == "table" then
        local age = ageText(ctx, result.oldest.seen)
        local tail = ""
        if age ~= nil then
            tail = ", " .. age
        end
        rows[#rows + 1] = {
            left = "Oldest record used",
            right = plainName(ctx, result.oldest.guid) .. "'s " .. placeWord(result.oldest.place) .. tail,
        }
    end
    if result.stockMissing ~= true and type(result.undated) == "table" then
        for _, u in ipairs(result.undated) do
            rows[#rows + 1] = {
                left = plainName(ctx, u.guid) .. "'s " .. placeWord(u.place),
                right = "age not recorded",
            }
        end
    end
    if type(result.oldestPrice) == "number" then
        local age = ageText(ctx, result.oldestPrice)
        if age ~= nil then
            rows[#rows + 1] = { left = "Prices", right = age }
        end
    end
    return rows
end

-- The whole row walk, so one damaged record can only fail the pane into
-- its single note row, never half draw it.
local function buildRows(model, ctx)
    local result = model.result
    if type(result) ~= "table" then
        return { { style = "note", left = "The plan could not be worked out." } }
    end
    local picks = type(result.picks) == "table" and result.picks or {}
    if #picks == 0 then
        return {
            { style = "note", left = "Nothing is checked. Check a profession at the left to plan it." },
        }
    end

    local rows = {}
    warningRows(rows, model, ctx)

    local buy = type(result.buy) == "table" and result.buy or {}
    local unpriced = type(result.unpriced) == "table" and result.unpriced or {}
    if #buy + #unpriced > 0 then
        buyRows(rows, model, ctx)
    end

    local sendNow = type(result.sendNow) == "table" and result.sendNow or {}
    if #sendNow > 0 then
        sendRows(rows, model, ctx, sendNow, "2. Send now", true)
        rows[#rows + 1] = {
            style = "note",
            left = "Worn and soulbound items are never listed.",
        }
    end

    local craft = type(result.craft) == "table" and result.craft or {}
    if #craft > 0 then
        craftRows(rows, model, ctx)
    end

    local sendAfter = type(result.sendAfter) == "table" and result.sendAfter or {}
    if #sendAfter > 0 then
        sendRows(rows, model, ctx, sendAfter, "4. Send after crafting", false)
    end

    local learn = type(result.learn) == "table" and result.learn or {}
    if #learn > 0 then
        learnRows(rows, model, ctx)
    end

    local records = recordRows(model, ctx)
    if #records > 0 then
        rows[#rows + 1] = { style = "heading", gap = 10, left = "Records used" }
        for _, row in ipairs(records) do
            rows[#rows + 1] = row
        end
    end

    local onlyWarnings = true
    for _, row in ipairs(rows) do
        if row.style ~= "warn" then
            onlyWarnings = false
            break
        end
    end
    if onlyWarnings then
        rows[#rows + 1] = {
            style = "note",
            left = "Nothing to buy, send, craft or learn for these picks.",
        }
    end
    return rows
end

-- Rows builds the right pane rows for the plan tab and never throws: a
-- damaged model degrades to one grey note row.
function PlanRight.Rows(model, ctx)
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

ns.PlanRight = PlanRight

return PlanRight
