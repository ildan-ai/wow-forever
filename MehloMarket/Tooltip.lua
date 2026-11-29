local _, ns = ...

local Market = ns.Market
local Disenchant = ns.Disenchant

local Tooltip = {}
ns.Tooltip = Tooltip

-- The advice line speaks in Blizzard gold; a price that is old or rests
-- on too few days reads grey, so it is not taken for a firm number.
local ADVICE_COLOR = { r = 1, g = 0.82, b = 0 }
local PLAIN = { r = 1, g = 1, b = 1 }
local DOUBTFUL = { r = 0.6, g = 0.6, b = 0.6 }

local ADVICE_TEXT = {
    vendor = "Mehlo: sell to vendor",
    auction = "Mehlo: auction it",
    disenchant = "Mehlo: disenchant it",
}

-- A price for one item, and for a stack of more than one the stack's
-- total after it: "1s 20c each, 24s for 20".
local function priceText(unit, count, moneyText)
    local text = moneyText(unit)
    if type(count) == "number" and count > 1 then
        text = text .. " each, " .. moneyText(unit * count) .. " for " .. count
    end
    return text
end

local function line(text, color)
    return { text = text, r = color.r, g = color.g, b = color.b }
end

-- The whole tooltip block for one item, as plain text lines with
-- colors. Pure: every price, item fact, skill, the UnitGUID of the
-- character at the keyboard and the stack count under the mouse arrive
-- in the arguments, so tests can fake the lot. moneyText renders copper
-- (the handler passes a GetCoinTextureString wrapper in game, tests and
-- anything else get Market.MoneyText). Each line shows only while its
-- setting is on. Empty when the item has no vendor price, no listing
-- and no market value.
function Tooltip.MarketLines(db, itemID, info, now, playerGUID, moneyText, count)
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
    if vendor == nil and not listed and marketValue == nil then
        return {}
    end

    -- Disenchant advice belongs to the character at the keyboard: only
    -- their own Enchanting skill (stored under their UnitGUID) can end
    -- in "disenchant it". An alt's skill still earns the estimate line,
    -- tagged "(alt)", but the advice then stays between vendor and
    -- auction.
    local skill = Market.SkillOf(db, playerGUID)
    local mine = skill ~= nil and skill > 0
    local altEnchanter = not mine and Market.HasEnchanter(db) or false
    local disenchant = nil
    if mine or altEnchanter then
        local kind = Disenchant.EquipLocKind(info.equipLoc)
        if kind then
            local isWeapon = kind == "weapon"
            local outcomes = Disenchant.Outcomes(info.quality, info.itemLevel, isWeapon)
            if #outcomes > 0 then
                disenchant = Disenchant.ExpectedValue(outcomes, function(materialID)
                    return Market.RecentPrice(db, materialID, now)
                end)
            end
        end
    end

    local lines = {}
    if vendor ~= nil and shows.vendor == true then
        lines[#lines + 1] = line("Vendor: " .. priceText(vendor, count, moneyText), PLAIN)
    end
    -- The lowest buyout with its scan age and how many are listed; past
    -- the recent window it reads grey and "old", and no advice uses it.
    if listed and shows.buyout ~= false then
        local parts = { Market.AgeText(now, entry.seen) or "" }
        if type(entry.quantity) == "number" then
            parts[#parts + 1] = entry.quantity .. " listed"
        end
        if auction == nil then
            parts[#parts + 1] = "old"
        end
        lines[#lines + 1] = line("Lowest buyout: " .. priceText(entry.unit, count, moneyText)
            .. " (" .. table.concat(parts, ", ") .. ")", auction and PLAIN or DOUBTFUL)
    end
    -- The market value: the median daily low, with the days it rests on;
    -- under MIN_CONFIDENT_DAYS it reads grey and says so.
    if marketValue ~= nil and shows.market ~= false then
        local confident = marketDays >= Market.MIN_CONFIDENT_DAYS
        local days = marketDays .. (marketDays == 1 and " day" or " days")
        lines[#lines + 1] = line("Market value: " .. priceText(marketValue, count, moneyText)
            .. " (" .. days .. (confident and "" or ", low confidence") .. ")",
            confident and PLAIN or DOUBTFUL)
    end
    if disenchant ~= nil and shows.disenchant ~= false then
        local tag = mine and "" or " (alt)"
        lines[#lines + 1] = line("Disenchant: ~" .. priceText(disenchant, count, moneyText) .. tag, PLAIN)
    end
    -- With nothing but a vendor price to go on, the advice can only say
    -- "sell to vendor", which the game's own sell price line already
    -- implies; it shows only beside a price line of its own.
    if #lines == 0 and auction == nil and disenchant == nil then
        return lines
    end
    local advice = Market.Advise(vendor, auction, disenchant, mine)
    if advice and shows.advice ~= false then
        lines[#lines + 1] = line(ADVICE_TEXT[advice], ADVICE_COLOR)
    end
    return lines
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

-- Coin textures in game, the plain helper everywhere else. Both round
-- half up to whole copper before rendering, because a saved unit price
-- can keep a fraction and the two paths must not disagree.
local function moneyText(copper)
    if type(_G.GetCoinTextureString) == "function" then
        return _G.GetCoinTextureString(math.floor(copper + 0.5))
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
    local lines = Tooltip.MarketLines(currentDB(), data.id, info, now, guid, moneyText,
        stackCount(tooltip))
    if #lines == 0 then
        return
    end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        tooltip:AddLine(line.text, line.r, line.g, line.b)
    end
end

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end
