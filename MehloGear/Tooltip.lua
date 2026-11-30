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

-- The line for one verdict: "Upgrade" in green, "Not an upgrade" in
-- grey, and nil when the judge could not answer. A verdict that came
-- from Pawn says so.
function Tooltip.VerdictLine(verdict)
    if type(verdict) ~= "table" then
        return nil
    end
    local text, color
    if verdict.verdict == "upgrade" then
        text = "Upgrade"
        color = GREEN
    elseif verdict.verdict == "not" then
        text = "Not an upgrade"
        color = GREY
    else
        return nil
    end
    if verdict.source == "pawn" then
        text = text .. " (Pawn)"
    end
    return { text = text, r = color.r, g = color.g, b = color.b }
end

-- Level and equip location of the hovered item, read the way the
-- client hands them out; anything missing stays nil and the verdict
-- comes out unknown.
local function itemFacts(itemID, link)
    local facts = {}
    local item = _G.C_Item or {}
    if type(item.GetItemInfo) == "function" then
        local ok, _, itemLink, _, itemLevel, minLevel, _, _, _, equipLoc =
            pcall(item.GetItemInfo, link or itemID)
        if ok then
            facts.link = type(itemLink) == "string" and itemLink or nil
            facts.itemLevel = type(itemLevel) == "number" and itemLevel or nil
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
    -- GetDetailedItemLevelInfo knows the real level when the plain one
    -- is only a placeholder.
    if type(item.GetDetailedItemLevelInfo) == "function" then
        local ok, level = pcall(item.GetDetailedItemLevelInfo, facts.link or link or itemID)
        if ok and type(level) == "number" then
            facts.itemLevel = level
        end
    end
    return facts
end

-- The saved record of the character actually playing, nil otherwise:
-- only they get asked through Pawn, everybody else is judged by item
-- level inside Gear.Judge.
local function currentRecord()
    if not ns.db then
        return nil
    end
    local guid = _G.UnitGUID and _G.UnitGUID("player") or nil
    local characters = type(ns.db.characters) == "table" and ns.db.characters or nil
    local record = guid and characters and characters[guid] or nil
    return type(record) == "table" and record or nil
end

-- The same globals Scan.lua hands to Gear.Judge, read lazily.
local function judgeApi()
    return {
        UnitGUID = _G.UnitGUID,
        PawnShouldItemLinkHaveUpgradeArrow = _G.PawnShouldItemLinkHaveUpgradeArrow,
        PawnGetItemData = _G.PawnGetItemData,
        PawnIsItemAnUpgrade = _G.PawnIsItemAnUpgrade,
    }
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
    local facts = itemFacts(data.id)
    -- Only equippable items get a verdict; a bag of ore has none.
    if not facts.equipLoc then
        return
    end
    local item = {
        itemID = data.id,
        link = facts.link, itemLevel = facts.itemLevel, equipLoc = facts.equipLoc,
        minLevel = facts.minLevel,
        classID = facts.classID, subclassID = facts.subclassID,
    }
    local line = Tooltip.VerdictLine(Gear.Judge(judgeApi(), currentRecord(), item))
    if not line then
        return
    end
    tooltip:AddLine(line.text, line.r, line.g, line.b)
end

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end
