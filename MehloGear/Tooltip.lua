local _, ns = ...

local Gear = ns.Gear

local Tooltip = {}
ns.Tooltip = Tooltip

-- Colors for the one line the addon adds: green for an upgrade, grey
-- when the hovered piece is not better. The line has no "Mehlo:"
-- prefix because one tooltip speaks in one voice; only Mehlo Market's
-- single advice line carries "Mehlo:".
local GREEN = { r = 0, g = 0.8, b = 0 }
local GREY = { r = 0.6, g = 0.6, b = 0.6 }

-- The line for one verdict: "Mehlo: upgrade (medium confidence)" in green,
-- "Mehlo: not an upgrade (high confidence)" in grey, with detail = reason
-- when confidence is a valid word.
function Tooltip.VerdictLine(verdict)
    if type(verdict) ~= "table" then
        return nil
    end
    local text, color
    local conf = verdict.confidence
    local hasConf = conf == "high" or conf == "medium" or conf == "low"
    if verdict.verdict == "upgrade" then
        if hasConf then
            text = "Mehlo: upgrade (" .. conf .. " confidence)"
        else
            text = "Mehlo: upgrade"
        end
        color = GREEN
    elseif verdict.verdict == "not" then
        if hasConf then
            text = "Mehlo: not an upgrade (" .. conf .. " confidence)"
        else
            text = "Mehlo: not an upgrade"
        end
        color = GREY
    else
        return nil
    end
    local detail
    if hasConf then
        detail = verdict.reason
    end
    return { text = text, r = color.r, g = color.g, b = color.b, detail = detail }
end

-- Level and equip location of the hovered item, read the way the
-- client hands them out; anything missing stays nil and the verdict
-- comes out unknown.
local function itemFacts(itemID, link)
    local facts = {}
    local item = _G.C_Item or {}
    if type(item.GetItemInfo) == "function" then
        local ok, _, itemLink, _, _, minLevel, _, _, _, equipLoc =
            pcall(item.GetItemInfo, link or itemID)
        if ok then
            facts.link = type(itemLink) == "string" and itemLink or nil
            facts.minLevel = type(minLevel) == "number" and minLevel or nil
            facts.equipLoc = type(equipLoc) == "string" and equipLoc or nil
        end
    end
    -- Class and subclass (the 6th and 7th returns of GetItemInfoInstant,
    -- after pcall's own ok) tell the judge to skip profession tools.
    if type(item.GetItemInfoInstant) == "function" then
        local ok, _, _, _, _, _, classID, subclassID = pcall(item.GetItemInfoInstant, facts.link or link or itemID)
        if ok then
            facts.classID = type(classID) == "number" and classID or nil
            facts.subclassID = type(subclassID) == "number" and subclassID or nil
        end
    end
    return facts
end

-- Read tooltip lines from the client's C_TooltipInfo API.
-- Returns nil when tipApi.GetHyperlink is not a function, link is not a
-- string, the call errors, or the answer is not a table with a table
-- `lines`.  Otherwise returns an array with one entry per line:
-- { left = line.leftText (string or nil), right = line.rightText (string
-- or nil), red = true when line.leftColor or line.rightColor is a table
-- whose r >= 0.9 and g <= 0.2 and b <= 0.2, else false }.  Non-table
-- entries are skipped.
function Tooltip.ReadLines(tipApi, link)
    if type(tipApi) ~= "table" then
        return nil
    end
    if type(tipApi.GetHyperlink) ~= "function" then
        return nil
    end
    if type(link) ~= "string" then
        return nil
    end
    local ok, result = pcall(tipApi.GetHyperlink, link)
    if not ok then
        return nil
    end
    if type(result) ~= "table" then
        return nil
    end
    local lines = result.lines
    if type(lines) ~= "table" then
        return nil
    end
    local function isRed(color)
        if type(color) ~= "table" then
            return false
        end
        if type(color.r) ~= "number" or type(color.g) ~= "number" or type(color.b) ~= "number" then
            return false
        end
        return color.r >= 0.9 and color.g <= 0.2 and color.b <= 0.2
    end

    local out = {}
    for i = 1, #lines do
        local line = lines[i]
        if type(line) == "table" then
            local red = false
            if isRed(line.leftColor) or isRed(line.rightColor) then
                red = true
            end
            out[#out + 1] = {
                left = type(line.leftText) == "string" and line.leftText or nil,
                right = type(line.rightText) == "string" and line.rightText or nil,
                red = red,
            }
        end
    end
    return out
end

-- The saved record of the character actually playing, nil otherwise:
-- only they get asked through the stats judge, everybody else is judged
-- from whatever the record holds.
local function currentRecord()
    if not ns.db then
        return nil
    end
    local guid = _G.UnitGUID and _G.UnitGUID("player") or nil
    local characters = type(ns.db.characters) == "table" and ns.db.characters or nil
    local record = guid and characters and characters[guid] or nil
    return type(record) == "table" and record or nil
end

-- The same globals Gear.Judge uses, read lazily.
local function judgeApi()
    local C_Item = _G.C_Item or {}
    local GetTooltipLines
    local tipInfo = _G.C_TooltipInfo
    if type(tipInfo) == "table" and type(tipInfo.GetHyperlink) == "function" then
        GetTooltipLines = function(link)
            return Tooltip.ReadLines(tipInfo, link)
        end
    end
    return {
        UnitGUID = _G.UnitGUID,
        GetItemStats = C_Item.GetItemStats or _G.GetItemStats,
        GetItemInfo = C_Item.GetItemInfo or _G.GetItemInfo,
        GetItemSpell = C_Item.GetItemSpell or _G.GetItemSpell,
        GetTooltipLines = GetTooltipLines,
        strings = _G,
    }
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

-- Globals are read inside the handler so loading this file never
-- touches the client API before it exists, and so tests can run first.
local function onItemTooltip(tooltip, data)
    if not ns.db then
        return
    end
    -- The Mehlo Gear setting turns the verdict line off.
    if type(ns.db.settings) == "table" and ns.db.settings.tooltipLine == false then
        return
    end
    if not (Gear and Gear.Judge) then
        return
    end
    if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then
        return
    end
    if type(data) ~= "table" or type(data.id) ~= "number" then
        return
    end
    -- Resolve the link that carries the exact stats (suffix, enchant, etc.).
    -- A suffixed item judged from its id would be judged on the wrong stats.
    local link = displayedLink(data)
    if not link then
        return
    end
    local facts = itemFacts(data.id, link)
    -- Only equippable items get a verdict; a bag of ore has none.
    if not facts.equipLoc then
        return
    end
    local item = {
        itemID = data.id,
        link = link, equipLoc = facts.equipLoc,
        minLevel = facts.minLevel,
        classID = facts.classID, subclassID = facts.subclassID,
    }
    local line = Tooltip.VerdictLine(Gear.Judge(judgeApi(), currentRecord(), item))
    if not line then
        return
    end
    tooltip:AddLine(line.text, line.r, line.g, line.b)
    if line.detail then
        tooltip:AddLine(line.detail, 0.6, 0.6, 0.6)
    end
end

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end
