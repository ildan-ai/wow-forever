local _, ns = ...

-- Market calls the Mehlo Gear function MehloGear_UpgradeVerdict only
-- when it exists, inside pcall, so the two addons stay separate and one
-- tooltip never carries two contradicting Mehlo lines; a result other
-- than "upgrade" changes nothing.

local Market = ns.Market
local Disenchant = ns.Disenchant

local Tooltip = {}
ns.Tooltip = Tooltip

-- The advice line speaks in Blizzard gold; a price that is old or rests
-- on too few days reads grey, so it is not taken for a firm number.
local ADVICE_COLOR = { r = 1, g = 0.82, b = 0 }
local PLAIN = { r = 1, g = 1, b = 1 }
local DOUBTFUL = { r = 0.6, g = 0.6, b = 0.6 }

-- Return true when v is a finite (non-NaN, non-infinite) number.
local function finite(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local NO_ANSWER_TEXT = "Mehlo: no clear answer, compare before you sell"

local ADVICE_TEXT = {
    vendor = "Mehlo: sell to vendor",
    auction = "Mehlo: auction it",
    disenchant = "Mehlo: disenchant it",
}

-- A price for one item, and for a stack of more than one the stack's
-- total after it: "1s 20c each, 24s for 20". numberText renders the
-- count (the handler passes a BreakUpLargeNumbers wrapper in game,
-- tests get plain tostring).
local function priceText(unit, count, moneyText, numberText)
    local text = moneyText(unit)
    if type(count) == "number" and count > 1 then
        text = text .. " each, " .. moneyText(unit * count) .. " for " .. numberText(count)
    end
    return text
end

local function line(text, color, left, right)
    return { text = text, r = color.r, g = color.g, b = color.b, left = left, right = right }
end

-- The verdict-to-line for a usable verdict. send and keep use the
-- ADVICE_COLOR, maybe uses DOUBTFUL. Returns the line table.
-- Comments say why, never who or when.
local function verdictLine(verdict)
    if verdict.kind == "send" then
        return line("Mehlo: send it to " .. verdict.to .. " to make " .. verdict.make, ADVICE_COLOR)
    elseif verdict.kind == "keep" then
        return line("Mehlo: use it to make " .. verdict.make, ADVICE_COLOR)
    elseif verdict.kind == "maybe" then
        return line("Mehlo: " .. verdict.name .. " may need this for " .. verdict.prof .. ". Open their profession window to check.", DOUBTFUL)
    elseif verdict.kind == "learnkeep" then
        -- A holder at or above the required skill can craft from the
        -- item now, so it says "use it"; one below the skill cannot
        -- learn the recipe yet, so the item is still only worth keeping.
        if verdict.ready == true then
            return line("Mehlo: use it to learn at " .. verdict.prof .. " " .. string.format("%d", verdict.skill), ADVICE_COLOR)
        end
        return line("Mehlo: keep it to learn at " .. verdict.prof .. " " .. string.format("%d", verdict.skill), ADVICE_COLOR)
    elseif verdict.kind == "learnsend" then
        return line("Mehlo: send it to " .. verdict.to .. " to learn at " .. verdict.prof .. " " .. string.format("%d", verdict.skill), ADVICE_COLOR)
    end
    return nil
end

-- What the bind state allows. A bound item must never be advised to
-- the auction house, so only evidence of a tradable item says
-- "unbound": every other answer keeps both doors shut, including no
-- answer at all.
function Tooltip.Allowances(bind)
    local open = bind == "unbound"
    return { auction = open, altDisenchant = open }
end

-- The bind state of the item under the mouse, read from the tooltip's
-- own lines plus the game's answer for a bag slot. A bind line in the
-- tooltip outweighs the slot, the slot outweighs the equip line, and a
-- readable tooltip with no bind line at all leaves the item free.
function Tooltip.BindState(lines, labels, locationBound)
    local bound = type(labels) == "table" and labels.bound or nil
    local equip = type(labels) == "table" and labels.equip or nil
    local readable = false
    for _, data in ipairs(type(lines) == "table" and lines or {}) do
        if type(data) == "table" and type(data.leftText) == "string" then
            readable = true
            if type(bound) == "table" and bound[data.leftText] then
                return "bound"
            end
        end
    end
    if locationBound == true then
        return "bound"
    end
    if locationBound == false then
        return "unbound"
    end
    for _, data in ipairs(type(lines) == "table" and lines or {}) do
        if type(data) == "table" and type(data.leftText) == "string"
            and data.leftText == equip then
            return "unbound"
        end
    end
    if readable then
        return "unbound"
    end
    return "unknown"
end

-- The whole tooltip block for one item, as plain text lines with
-- colors. Pure: every price, item fact, skill, the UnitGUID of the
-- character at the keyboard and the stack count under the mouse arrive
-- in the arguments, so tests can fake the lot. moneyText renders copper
-- (the handler passes a GetMoneyString wrapper in game, tests and
-- anything else get Market.MoneyText). Each line shows only while its
-- setting is on. Empty when the item has no vendor price, no listing
-- and no market value. The optional opts carries what the caller knows
-- beyond the db: a bind answer, whether a scan snapshot is on its way,
-- and a number renderer.
function Tooltip.MarketLines(db, itemID, info, now, playerGUID, moneyText, count, opts)
    if type(moneyText) ~= "function" then
        moneyText = Market.MoneyText
    end
    if type(db) ~= "table" or type(info) ~= "table" then
        return {}
    end
    local shows = type(db.settings) == "table" and db.settings or {}
    local vendor = type(info.vendor) == "number" and info.vendor > 0 and info.vendor or nil
    local auction = Market.RecentPrice(db, itemID, now)
    local entry = type(db.prices) == "table" and db.prices[itemID] or nil
    local listed = type(entry) == "table" and type(entry.unit) == "number" and entry.unit > 0
    local marketValue, marketDays = Market.MarketValue(db, itemID, now)

    -- The bind state closes doors; without an answer from the tooltip
    -- everything stays open, exactly as the block read before the
    -- answer existed.
    local allow = { auction = true, altDisenchant = true }
    local loading = false
    if type(opts) == "table" then
        if type(opts.bind) == "string" then
            allow = Tooltip.Allowances(opts.bind)
        end
        loading = opts.loading == true
    end
    local numberText = type(opts) == "table" and type(opts.numberText) == "function"
        and opts.numberText or function(n) return tostring(n) end

    -- While a scan snapshot is on its way the market answers nothing
    -- yet, so a grey "Prices loading" line stands in for the missing
    -- market lines instead of an empty block; the vendor price comes
    -- from the item itself and still shows. A priced item (a listing or
    -- market value on file) never counts as loading.
    if loading and not listed and marketValue == nil
        and (shows.buyout ~= false or shows.market ~= false) then
        local lines = {}
        if vendor ~= nil and shows.vendor == true then
            local money = priceText(vendor, count, moneyText, numberText)
            lines[#lines + 1] = line("Vendor: " .. money, PLAIN, "Vendor:", money)
        end
        lines[#lines + 1] = line("Prices loading", DOUBTFUL)
        return lines
    end

    -- A verdict from Keep.Verdict: send, keep or maybe. When usable and
    -- both keep and advice settings are on, it replaces or removes the
    -- advice line. Read early so the early-return checks below can keep
    -- a verdict line when no price line would show.
    local verdict = nil
    if type(opts) == "table" then
        local v = opts.keep
        if type(v) == "table" and type(v.kind) == "string" then
            if shows.keep ~= false and shows.advice ~= false then
                local ok = false
                if v.kind == "send" then
                    ok = type(v.to) == "string" and v.to ~= ""
                        and type(v.make) == "string" and v.make ~= ""
                elseif v.kind == "keep" then
                    ok = type(v.make) == "string" and v.make ~= ""
                elseif v.kind == "maybe" then
                    ok = type(v.name) == "string" and v.name ~= ""
                        and type(v.prof) == "string" and v.prof ~= ""
                elseif v.kind == "learnkeep" then
                    ok = type(v.prof) == "string" and v.prof ~= ""
                        and finite(v.skill)
                elseif v.kind == "learnsend" then
                    ok = type(v.to) == "string" and v.to ~= ""
                        and type(v.prof) == "string" and v.prof ~= ""
                        and finite(v.skill)
                end
                if ok then
                    verdict = v
                end
            end
        end
    end

    if vendor == nil and not listed and marketValue == nil then
        if verdict then
            return { verdictLine(verdict) }
        end
        return {}
    end

    -- Disenchant advice belongs to the character at the keyboard: only
    -- their own Enchanting skill (stored under their UnitGUID) can end
    -- in "disenchant it". An alt's skill still earns the estimate line,
    -- tagged "(alt)", but only while the bind state leaves
    -- disenchanting open; the advice then stays between vendor and
    -- auction either way.
    local skill = Market.SkillOf(db, playerGUID)
    local mine = skill ~= nil and skill > 0
    local altEnchanter = not mine and Market.HasEnchanter(db) or false
    local disenchant = nil
    -- True when disenchanting is open to a character but the table has
    -- no confirmed answer for this item. The advice then says nothing,
    -- so "auction it" or "sell to vendor" never reads as if disenchanting
    -- had been compared and lost.
    local disenchantUnsourced = false
    if mine or (altEnchanter and allow.altDisenchant) then
        local kind = Disenchant.EquipLocKind(info.equipLoc)
        if kind then
            local isWeapon = kind == "weapon"
            local outcomes = Disenchant.Outcomes(info.quality, info.itemLevel, isWeapon, itemID)
            if #outcomes > 0 then
                disenchant = Disenchant.ExpectedValue(outcomes, function(materialID)
                    return Market.RecentPrice(db, materialID, now)
                end)
            elseif Disenchant.IsUnsourced(info.quality, info.itemLevel, isWeapon, itemID) then
                disenchantUnsourced = true
            end
        end
    end
    -- A zero estimate is no money line and no advice.
    if disenchant ~= nil and disenchant <= 0 then disenchant = nil end

    local lines = {}
    if vendor ~= nil and shows.vendor == true then
        local money = priceText(vendor, count, moneyText, numberText)
        lines[#lines + 1] = line("Vendor: " .. money, PLAIN, "Vendor:", money)
    end
    -- The lowest buyout with its scan age; past the recent window it
    -- reads grey and says "old", and no advice uses it. The money
    -- splits off to the right so the game can show the label and the
    -- coins on their own sides.
    if listed and shows.buyout ~= false then
        local parts = {}
        local age = Market.AgeText(now, entry.seen)
        if type(age) == "string" then
            parts[#parts + 1] = age
        end
        if auction == nil then
            parts[#parts + 1] = "old"
        end
        local money = priceText(entry.unit, count, moneyText, numberText)
        local left = "Lowest buyout:"
        local text = "Lowest buyout: " .. money
        if #parts > 0 then
            local tag = " (" .. table.concat(parts, ", ") .. ")"
            left = "Lowest buyout" .. tag .. ":"
            text = "Lowest buyout: " .. money .. tag
        end
        lines[#lines + 1] = line(text, auction and PLAIN or DOUBTFUL, left, money)
    end
    -- The market value: the median daily low. Until it rests on
    -- MIN_CONFIDENT_DAYS of data the line says how many days it has and
    -- reads grey.
    if marketValue ~= nil and shows.market ~= false then
        local confident = marketDays >= Market.MIN_CONFIDENT_DAYS
        local tag = confident and ""
            or " (" .. marketDays .. (marketDays == 1 and " day" or " days")
                .. " of data)"
        local money = priceText(marketValue, count, moneyText, numberText)
        local left = confident and "Market value:"
            or "Market value (" .. marketDays
                .. (marketDays == 1 and " day" or " days") .. " of data):"
        lines[#lines + 1] = line("Market value: " .. money .. tag,
            confident and PLAIN or DOUBTFUL, left, money)
    end
    if disenchant ~= nil and shows.disenchant ~= false then
        local tag = mine and "" or " (alt)"
        local money = "~" .. priceText(disenchant, count, moneyText, numberText)
        lines[#lines + 1] = line("Disenchant: " .. money .. tag, PLAIN,
            "Disenchant" .. tag .. ":", money)
    end
    -- With nothing but a vendor price to go on, the advice can only say
    -- "sell to vendor", which the game's own sell price line already
    -- implies; it shows only beside a price line of its own. The advice
    -- weighs the auction only while the bind state leaves it open.
    local gatedAuction = allow.auction and auction or nil
    if #lines == 0 and gatedAuction == nil and disenchant == nil then
        if verdict then
            lines[#lines + 1] = verdictLine(verdict)
        end
        return lines
    end
    if verdict then
        -- A maybe verdict removes the vendor, auction and disenchant
        -- advice line that would have been added below; the price lines
        -- stay. The grey line replaces the advice.
        lines[#lines + 1] = verdictLine(verdict)
    else
        -- On gear Mehlo Gear calls an upgrade the advice line steps
        -- aside, so the tooltip does not contradict itself; the price
        -- lines stay. Only the exact boolean true counts. When Gear
        -- reports no answer the grey no-answer line replaces the advice
        -- line that would have shown; the advice line never shows twice.
        local upgradeWins = type(opts) == "table" and opts.gearUpgrade == true
        local advice = not upgradeWins and Market.Advise(vendor, gatedAuction, disenchant, mine) or nil
        -- With no confirmed disenchant answer the plain advice is held
        -- back; the grey no-answer line below still takes its place when
        -- Mehlo Gear has no answer either.
        local held = false
        if advice and disenchantUnsourced then
            advice = nil
            held = true
        end
        local noAnswer = type(opts) == "table" and opts.gearNoAnswer == true
            and type(info.equipLoc) == "string" and info.equipLoc ~= ""
            and type(info.quality) == "number" and info.quality ~= 0
        if (advice or held) and shows.advice ~= false then
            if noAnswer then
                lines[#lines + 1] = line(NO_ANSWER_TEXT, DOUBTFUL)
            elseif advice then
                lines[#lines + 1] = line(ADVICE_TEXT[advice], ADVICE_COLOR)
            end
        end
    end
    return lines
end

-- Parse a recipe requirement line from the tooltip.
-- Reads _G.ITEM_MIN_SKILL and _G.ITEM_SPELL_KNOWN.
-- Returns (requirement, known) where requirement is { prof = string, skill = number }
-- or nil, known is a boolean.
-- A format string without exactly one %s then one %d, or a missing
-- global, returns nil, false.
function Tooltip.RecipeRequirement(lines)
    local raw = _G.ITEM_MIN_SKILL
    if type(raw) ~= "string" then
        return nil, false
    end
    local knownText = _G.ITEM_SPELL_KNOWN
    -- Find the %s and %d positions with plain find.
    local sStart, sEnd = raw:find("%s", 1, true)
    local dStart, dEnd = raw:find("%d", 1, true)
    if not sStart or not dStart or sStart > dStart then
        return nil, false
    end
    -- Escape Lua magic characters in each literal piece.
    local function esc(s)
        return s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    end
    local lead = esc(raw:sub(1, sStart - 1))
    local mid = esc(raw:sub(sEnd + 1, dStart - 1))
    local tail = esc(raw:sub(dEnd + 1))
    local pattern = "^" .. lead .. "(.+)" .. mid .. "(%d+)" .. tail .. "$"
    -- Strip |cRRGGBBAA (8 hex digits) and |r from a string.
    local function stripColor(s)
        if type(s) ~= "string" then
            return s
        end
        s = s:gsub("|c[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]" ..
            "[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]", "")
        s = s:gsub("|r", "")
        return s
    end
    local known = false
    local result = nil
    for _, line in ipairs(type(lines) == "table" and lines or {}) do
        if type(line) == "table" and type(line.leftText) == "string" then
            local cleaned = stripColor(line.leftText)
            if type(knownText) == "string" and knownText ~= "" and cleaned == knownText then
                known = true
            end
            if not result then
                local profName, skillStr = cleaned:match(pattern)
                if profName and skillStr then
                    local skill = tonumber(skillStr)
                    if finite(skill) then
                        result = { prof = profName, skill = skill }
                    end
                end
            end
        end
    end
    if result then
        return result, known
    end
    return nil, known
end

-- The taught name of a recipe item: the crafted result's name after the
-- first colon.  The item spell is the generic learn spell for every
-- recipe, so the item name is the only text that carries the crafted
-- result's name; a colon-less name yields no taught name, so no
-- character is judged as already knowing it, which keeps today's
-- permissive advice.
function Tooltip.TaughtName(itemName)
    if type(itemName) ~= "string" then
        return nil
    end
    local taught = itemName:match("^[^:]*:%s*(.-)%s*$")
    if type(taught) == "string" and taught ~= "" then
        return taught
    end
    return nil
end

local function currentDB()
    if not ns.db then
        ns.db = Market.EnsureDB(_G.MehloMarketDB)
        _G.MehloMarketDB = ns.db
    end
    return ns.db
end

-- Item facts for the id under the mouse. GetItemInfo answers positionally:
-- quality 3rd, itemLevel 4th, equipLoc 9th, sellPrice 11th (all nil until
-- the item is cached, which just means no advice this once).
local function readItemInfo(itemID)
    local item = _G.C_Item
    if not (item and type(item.GetItemInfo) == "function") then
        return nil
    end
    local _, _, quality, itemLevel, _, _, _, _, equipLoc, _, sellPrice =
        item.GetItemInfo(itemID)
    return {
        quality = quality,
        itemLevel = itemLevel,
        equipLoc = equipLoc,
        vendor = sellPrice,
    }
end

-- Blizzard's own money string in game, the plain helper everywhere
-- else. Both round half up to whole copper before rendering, because a
-- saved unit price can keep a fraction and the two paths must not
-- disagree.
local function moneyText(copper)
    if type(_G.GetMoneyString) == "function" then
        return _G.GetMoneyString(math.floor(copper + 0.5), true)
    end
    return Market.MoneyText(copper)
end

-- How many items the hovered slot holds, read from a bag slot button's
-- own bag and slot; 1 when the tooltip's owner is not a bag slot.
local function stackCount(tooltip)
    local owner = tooltip.GetOwner and tooltip:GetOwner() or nil
    local container = _G.C_Container
    if type(owner) ~= "table" or type(owner.GetBagID) ~= "function"
        or type(owner.GetID) ~= "function" or not container
        or type(container.GetContainerItemInfo) ~= "function" then
        return 1
    end
    -- The owner's own methods run inside the pcall too: an owner that has
    -- them without being a bag slot must not break the tooltip.
    local ok, info = pcall(function()
        return container.GetContainerItemInfo(owner:GetBagID(), owner:GetID())
    end)
    if ok and type(info) == "table" and type(info.stackCount) == "number" and info.stackCount > 0 then
        return info.stackCount
    end
    return 1
end

-- Which character holds the item under the mouse. Mehlo Bags tags its
-- view-only bag buttons with the guid of the character whose bags the
-- item sits in, so advice built for one character must not be read off
-- another. GetOwner may be missing, and a foreign owner frame can
-- error on the read, so the call and the field read share one pcall
-- like stackCount and slotBound; anything unreadable falls back to the
-- character at the keyboard.
local function holderGUID(tooltip, playerGUID)
    local ok, holder = pcall(function()
        local owner = tooltip.GetOwner and tooltip:GetOwner() or nil
        if type(owner) == "table" then
            return owner.holderGUID
        end
        return nil
    end)
    if ok and type(holder) == "string" and holder ~= "" then
        return holder
    end
    return playerGUID
end

-- The bind labels the tooltip lines can carry, read straight from the
-- client globals. A global the client does not define is skipped, so a
-- partial client still yields the labels it has.
local function bindLabels()
    local bound = {}
    for _, name in ipairs({ "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND",
        "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT",
        "ITEM_BIND_TO_BNETACCOUNT", "ITEM_BIND_ON_PICKUP" }) do
        if type(_G[name]) == "string" then
            bound[_G[name]] = true
        end
    end
    return { bound = bound, equip = _G.ITEM_BIND_ON_EQUIP }
end

-- The game's own bind answer for the hovered bag slot. It counts only
-- when the tooltip's owner is a bag slot button, the same detection the
-- stack count uses, and the client offers the item location API; any
-- failure leaves the question unanswered rather than breaking the
-- tooltip. An empty slot needs no extra check here.
local function slotBound(tooltip)
    local owner = tooltip.GetOwner and tooltip:GetOwner() or nil
    if type(owner) ~= "table" or type(owner.GetBagID) ~= "function"
        or type(owner.GetID) ~= "function" then
        return nil
    end
    local item = _G.C_Item
    local location = _G.ItemLocation
    if not (item and type(item.IsBound) == "function")
        or not (location and type(location.CreateFromBagAndSlot) == "function") then
        return nil
    end
    -- The owner's own methods run inside the pcall too: an owner that
    -- has them without being a bag slot must not break the tooltip.
    local ok, bound = pcall(function()
        return item.IsBound(location:CreateFromBagAndSlot(owner:GetBagID(), owner:GetID()))
    end)
    if ok and type(bound) == "boolean" then
        return bound
    end
    return nil
end

-- Large counts in the client's own format, plain tostring elsewhere: a
-- saved listed count can be big enough to want the rounding the game
-- applies, and the fallback keeps the line readable either way.
local function numberText(n)
    if type(_G.BreakUpLargeNumbers) == "function" then
        local ok, text = pcall(_G.BreakUpLargeNumbers, n)
        if ok and type(text) == "string" then
            return text
        end
    end
    return tostring(n)
end

-- Pick the link that carries the full stats of the tooltip item:
-- prefer a guid-resolved link (which includes enchant and suffix data
-- the API resolves), then the hyperlink the event gave us, else nil.
-- Modeled on Blizzard's TooltipUtil.GetDisplayedItem.
local function displayedLink(data)
    if type(data) == "table" and type(data.guid) == "string" then
        local C_Item = _G.C_Item
        if type(C_Item) == "table" and type(C_Item.GetItemLinkByGUID) == "function" then
            local ok, link = pcall(C_Item.GetItemLinkByGUID, data.guid)
            if ok and type(link) == "string" and link ~= "" then
                return link
            end
        end
    end
    if type(data) == "table" and type(data.hyperlink) == "string" and data.hyperlink ~= "" then
        return data.hyperlink
    end
    return nil
end

local function onItemTooltip(tooltip, data)
    if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then
        return
    end
    if type(data) ~= "table" or type(data.id) ~= "number" then
        return
    end
    local info = readItemInfo(data.id)
    if not info then
        return
    end
    local now = 0
    if type(_G.time) == "function" then
        now = _G.time()
    end
    local guid = nil
    if type(_G.UnitGUID) == "function" then
        guid = _G.UnitGUID("player")
    end
    if type(guid) ~= "string" then
        guid = nil
    end
    local db = currentDB()
    -- Which character the tooltip item belongs to: Mehlo Bags tags its
    -- view-only bag buttons with the holder's guid, so the keep and
    -- recipe advice must judge that character's skills, not the one at
    -- the keyboard. The disenchant advice below still reads guid on
    -- purpose: enchanting happens on the character at the keyboard.
    local holder = holderGUID(tooltip, guid)
    -- The bind state of the item under the mouse. The whole computation
    -- runs inside a pcall, and the slot answer is read inside that
    -- pcall too: a tooltip line the game marks unreadable, or an owner
    -- that misbehaves, can never break the tooltip, and on failure the
    -- state stays unknown, which opens no door and closes none.
    local bind = "unknown"
    local ok, answer = pcall(function()
        return Tooltip.BindState(data.lines, bindLabels(), slotBound(tooltip))
    end)
    if ok and type(answer) == "string" then
        bind = answer
    end
    -- Resolve the item name from the client cache.  Returns nil when
    -- C_Item.GetItemInfo is not available or the item is not yet cached;
    -- a name that is not cached yet gives no send or keep verdict this
    -- hover, and today's advice shows.
    local function itemName(id)
        local cItem = _G.C_Item
        if type(cItem) ~= "table" or type(cItem.GetItemInfo) ~= "function" then
            return nil
        end
        local ok, name = pcall(cItem.GetItemInfo, id)
        if ok and type(name) == "string" then
            return name
        end
        return nil
    end
    local keepVerdict = Tooltip.KeepVerdict(db, data.id, holder, bind,
        _G.MehloSkillsDB, _G.MehloBagsDB, itemName)
    if keepVerdict == nil then
        -- No existing Keep verdict: try a recipe verdict.  An existing
        -- Keep verdict wins over a recipe verdict.
        local ok, _, _, _, _, _, classID = pcall(_G.C_Item.GetItemInfoInstant, data.id)
        if ok and type(classID) == "number" then
            local facts = { classID = classID, itemName = itemName(data.id) }
            local recipeVerdict = Tooltip.RecipeVerdict(db, data.id, holder, bind,
                _G.MehloSkillsDB, data.lines, facts)
            if recipeVerdict then
                keepVerdict = recipeVerdict
            end
        end
    end
    local loading = Market.SnapshotLoading(db, now)
    -- Only gear the Mehlo Gear function exists for gets asked, and only
    -- on a slot an upgrade could fill: an absent function, an error, or
    -- any answer other than the exact string "upgrade" changes nothing,
    -- except that a nil answer with the exact status "none" marks
    -- "Gear has no answer".
    local gearUpgrade = false
    local gearNoAnswer = false
    if type(info.equipLoc) == "string" and info.equipLoc ~= ""
        and type(_G.MehloGear_UpgradeVerdict) == "function" then
        local link = displayedLink(data)
        if type(link) == "string" and link ~= "" then
            local verdictOk, verdict, status = pcall(_G.MehloGear_UpgradeVerdict, link, data.lines)
            if verdictOk and verdict == "upgrade" then
                gearUpgrade = true
            elseif verdictOk and verdict == nil and status == "none" then
                gearNoAnswer = true
            end
        end
    end
    local lines = Tooltip.MarketLines(db, data.id, info, now, guid, moneyText,
        stackCount(tooltip), { bind = bind, loading = loading, numberText = numberText,
            keep = keepVerdict, gearUpgrade = gearUpgrade,
            gearNoAnswer = gearNoAnswer })
    local fishLines = {}
    if type(ns.Fish) == "table" and type(ns.Fish.Lines) == "function" then
        local fishOk, result = pcall(ns.Fish.Lines, data.id, {
            now = now, playerGUID = guid, skillsDB = _G.MehloSkillsDB,
            bagsDB = _G.MehloBagsDB, getCatches = _G.MehloFishing_GetCatches })
        if fishOk and type(result) == "table" then fishLines = result end
    end
    for _, line in ipairs(fishLines) do
        table.insert(lines, line)
    end
    if #lines == 0 then
        return
    end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        -- A line with money splits label and coins onto their own
        -- sides; every other line reads as one string.
        if type(line.right) == "string" then
            tooltip:AddDoubleLine(line.left, line.right,
                line.r, line.g, line.b, line.r, line.g, line.b)
        else
            tooltip:AddLine(line.text, line.r, line.g, line.b, line.wrap)
        end
    end
end

-- Result of Keep.Verdict for an item, or nil when the keep setting is
-- off, when ns.Keep or ns.Paths is missing, or on any error. Pure:
-- depends only on its arguments and the globals it reads (ns.Keep,
-- ns.Paths). ns.Keep and ns.Paths are looked up at call time because
-- Keep.lua and Paths.lua load before Tooltip.lua in the .toc.
function Tooltip.KeepVerdict(db, itemID, playerGUID, bind, skillsDB, bagsDB, itemName)
    if type(db) ~= "table" or type(db.settings) ~= "table" then
        return nil
    end
    if db.settings.keep == false then
        return nil
    end
    local keepModule = ns.Keep
    local paths = ns.Paths
    if type(keepModule) ~= "table" or type(paths) ~= "table" then
        return nil
    end
    local ok, result = pcall(function()
        local snapshot = keepModule.Snapshot(skillsDB, bagsDB, { [itemID] = true })
        if not snapshot then
            return nil
        end
        return keepModule.Verdict(snapshot, itemID, {
            paths = paths,
            playerGUID = playerGUID,
            bind = bind,
            itemName = itemName,
        })
    end)
    if ok then
        return result
    end
    return nil
end

-- Result of Keep.RecipeVerdict for a recipe item, or nil when the item
-- is not a recipe, when the keep or advice setting is off, when no
-- requirement is found, when the recipe is already known, or on any
-- error.  Pure: depends only on its arguments and the globals it reads
-- (ns.Keep).
function Tooltip.RecipeVerdict(db, itemID, playerGUID, bind, skillsDB, lines, facts)
    if type(db) ~= "table" or type(db.settings) ~= "table" then
        return nil
    end
    local recipeClass = (_G.Enum and _G.Enum.ItemClass and _G.Enum.ItemClass.Recipe) or 9
    if type(facts) ~= "table" or facts.classID ~= recipeClass then
        return nil
    end
    if db.settings.keep == false then
        return nil
    end
    local req, known = Tooltip.RecipeRequirement(lines)
    if not req then
        return nil
    end
    if known then
        return nil
    end
    local keepModule = ns.Keep
    if type(keepModule) ~= "table" then
        return nil
    end
    local ok, result = pcall(function()
        local snapshot = keepModule.Snapshot(skillsDB)
        if not snapshot then
            return nil
        end
        return keepModule.RecipeVerdict(snapshot, req, {
            playerGUID = playerGUID,
            bind = bind,
            taughtName = Tooltip.TaughtName(facts.itemName),
        })
    end)
    if ok then
        return result
    end
    return nil
end

Tooltip.OnItemTooltip = onItemTooltip

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end
