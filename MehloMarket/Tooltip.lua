local _, ns = ...

local Market = ns.Market
local Disenchant = ns.Disenchant

local Tooltip = {}
ns.Tooltip = Tooltip

-- The advice line speaks in Blizzard gold.
local ADVICE_COLOR = { r = 1, g = 0.82, b = 0 }

local ADVICE_TEXT = {
    vendor = "Mehlo: sell to vendor",
    auction = "Mehlo: auction it",
    disenchant = "Mehlo: disenchant it",
}

-- The whole tooltip block for one item, as plain text lines with
-- colors. Pure: every price, item fact, skill and the UnitGUID of the
-- character at the keyboard arrive in the arguments, so tests can fake
-- the lot. moneyText renders copper (the handler passes a
-- GetCoinTextureString wrapper in game, tests and anything else get
-- Market.MoneyText). Empty when the item has neither a vendor price nor
-- a recent auction price.
function Tooltip.MarketLines(db, itemID, info, now, playerGUID, moneyText)
    if type(moneyText) ~= "function" then
        moneyText = Market.MoneyText
    end
    if type(db) ~= "table" or type(info) ~= "table" then
        return {}
    end
    local vendor = type(info.vendor) == "number" and info.vendor > 0 and info.vendor or nil
    local auction = Market.RecentPrice(db, itemID, now)
    if vendor == nil and auction == nil then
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
    if vendor ~= nil then
        lines[#lines + 1] = { text = "Vendor: " .. moneyText(vendor), r = 1, g = 1, b = 1 }
    end
    if auction ~= nil then
        local entry = type(db.prices) == "table" and db.prices[itemID] or nil
        local age = entry and Market.AgeText(now, entry.seen) or ""
        lines[#lines + 1] = {
            text = "Auction: " .. moneyText(auction) .. " (" .. age .. ")",
            r = 1, g = 1, b = 1,
        }
    end
    if disenchant ~= nil then
        local tag = mine and "" or " (alt)"
        lines[#lines + 1] = {
            text = "Disenchant: ~" .. moneyText(disenchant) .. tag,
            r = 1, g = 1, b = 1,
        }
    end
    local advice = Market.Advise(vendor, auction, disenchant, mine)
    if advice then
        lines[#lines + 1] = {
            text = ADVICE_TEXT[advice],
            r = ADVICE_COLOR.r, g = ADVICE_COLOR.g, b = ADVICE_COLOR.b,
        }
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
    local lines = Tooltip.MarketLines(currentDB(), data.id, info, now, guid, moneyText)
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
