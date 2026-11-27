local _, ns = ...

local Quests = {}
ns.Quests = Quests

-- Lower-case plain text for comparisons: no patterns, so names with
-- dots or brackets match literally, and color codes are stripped.
local function plainLower(text)
    if type(text) ~= "string" then
        return nil
    end
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    text = string.gsub(text, "|H.-|h", "")
    text = string.gsub(text, "|h", "")
    return string.lower(text)
end

-- Objective text names the item with its count, either count first
-- ("6/12 Raptor Head", as this client writes it) or count last
-- ("Raptor Head: 6/12"). Returns just the item name.
function Quests.ObjectiveItemName(text)
    local name = string.gsub(text, "^%s*%d+%s*/%s*%d+%s+", "")
    name = string.gsub(name, "%s*:%s*%d+%s*/%s*%d+%s*$", "")
    name = string.gsub(name, "^%s+", "")
    name = string.gsub(name, "%s+$", "")
    return name
end

-- One pass over the quest log: every item objective's name (the text
-- before the colon) maps to the quests listing it, in log order, so a
-- lookup is a table read instead of a rescan. Headers carry no
-- objectives but are skipped anyway. The finished flag says whether
-- every matching objective of that quest is done.
function Quests.BuildIndex(api)
    local index = {}
    if type(api.GetNumQuestLogEntries) ~= "function"
        or type(api.GetInfo) ~= "function"
        or type(api.GetQuestObjectives) ~= "function" then
        return index
    end
    local numEntries = api.GetNumQuestLogEntries() or 0
    for entryIndex = 1, numEntries do
        local entry = api.GetInfo(entryIndex)
        if type(entry) == "table" and entry.questID and not entry.isHeader then
            local objectives = api.GetQuestObjectives(entry.questID)
            if type(objectives) == "table" then
                for _, objective in ipairs(objectives) do
                    if objective.type == "item" and type(objective.text) == "string" then
                        local key = plainLower(Quests.ObjectiveItemName(objective.text))
                        if key then
                            local hits = index[key]
                            if not hits then
                                hits = {}
                                index[key] = hits
                            end
                            -- A quest naming the same item twice counts
                            -- once, unfinished while any objective wants it.
                            local seen = false
                            for _, hit in ipairs(hits) do
                                if hit.questID == entry.questID then
                                    hit.finished = hit.finished and objective.finished == true
                                    seen = true
                                end
                            end
                            if not seen then
                                hits[#hits + 1] = { questID = entry.questID, finished = objective.finished == true }
                            end
                        end
                    end
                end
            end
        end
    end
    return index
end

-- Every quest the item may belong to. A hovered bag slot answers
-- directly from the container; that id is exact, so it is the only
-- one. Otherwise the item's name is looked up in a quest-log index,
-- built here when none is passed, so any item an objective names
-- counts, quest item or not: cloth and the like are objectives too.
-- Quests whose matching objective still needs the item come first,
-- then the finished ones, each in log order, so two quests wanting
-- the same-named item both show up instead of collapsing into the
-- first.
function Quests.FindQuests(api, itemID, bagID, slot, index)
    if type(bagID) == "number" and type(slot) == "number" and api.GetContainerItemQuestInfo then
        local info = api.GetContainerItemQuestInfo(bagID, slot)
        if type(info) == "table" and info.questID then
            return { info.questID }
        end
    end
    if not api.GetItemNameByID then
        return {}
    end
    local wanted = plainLower(api.GetItemNameByID(itemID))
    if not wanted then
        return {}
    end
    if type(index) ~= "table" then
        index = Quests.BuildIndex(api)
    end
    local hits = index[wanted]
    if type(hits) ~= "table" then
        return {}
    end
    local questIDs = {}
    for _, hit in ipairs(hits) do
        if hit.finished ~= true then
            questIDs[#questIDs + 1] = hit.questID
        end
    end
    for _, hit in ipairs(hits) do
        if hit.finished == true then
            questIDs[#questIDs + 1] = hit.questID
        end
    end
    return questIDs
end

-- The quest an item belongs to: the first of FindQuests, which puts
-- the quest that still needs the item ahead of the finished ones.
function Quests.FindQuest(api, itemID, bagID, slot, index)
    return Quests.FindQuests(api, itemID, bagID, slot, index)[1]
end

-- One row of facts about a quest: its title, the zone its next point
-- sits in, whether it can be turned in, and whether it is in the log.
function Quests.Describe(api, questID)
    local info = { title = nil, zone = nil, ready = false, inLog = false }
    if type(api.GetLogIndexForQuestID) == "function" then
        info.inLog = api.GetLogIndexForQuestID(questID) ~= nil
    end
    if type(api.GetTitleForQuestID) == "function" then
        info.title = api.GetTitleForQuestID(questID)
    end
    if not info.title and type(api.GetInfo) == "function" and type(api.GetLogIndexForQuestID) == "function" then
        local logIndex = api.GetLogIndexForQuestID(questID)
        local entry = logIndex and api.GetInfo(logIndex) or nil
        if type(entry) == "table" then
            info.title = entry.title
        end
    end
    if type(api.ReadyForTurnIn) == "function" then
        info.ready = api.ReadyForTurnIn(questID) == true
    end
    if type(api.GetNextWaypoint) == "function" and type(api.GetMapInfo) == "function" then
        local mapID = api.GetNextWaypoint(questID)
        local mapInfo = mapID and api.GetMapInfo(mapID) or nil
        if type(mapInfo) == "table" then
            info.zone = mapInfo.name
        end
    end
    return info
end

-- The grey line telling the player how the map opens: it points at
-- the binding when one is set, and at the minimap addon compartment
-- menu when it is not.
local function keyHintLine(bindingKey)
    if bindingKey then
        return { text = "Press " .. bindingKey .. " to show on map", r = 0.6, g = 0.6, b = 0.6 }
    end
    return { text = "Map: minimap addon menu > Mehlo Quests", r = 0.6, g = 0.6, b = 0.6 }
end

-- The tooltip lines for one quest, colored per line. A quest outside
-- the log only gets its title. The key hint is left off when asked,
-- so a tooltip listing several quests can carry it just once.
function Quests.TooltipLines(info, bindingKey, withHint)
    local lines = {}
    lines[1] = { text = "Quest: " .. tostring(info.title), r = 1, g = 0.82, b = 0 }
    if not info.inLog then
        lines[2] = { text = "Not in your quest log", r = 0.6, g = 0.6, b = 0.6 }
        return lines
    end
    if info.ready then
        lines[2] = { text = "Turn in ready", r = 0.1, g = 1, b = 0.1 }
    elseif info.zone then
        lines[2] = { text = "Next: " .. tostring(info.zone), r = 1, g = 1, b = 1 }
    end
    if withHint ~= false then
        lines[#lines + 1] = keyHintLine(bindingKey)
    end
    return lines
end

-- The lines for one or more quests on the same item: one block per
-- quest, drawn exactly as TooltipLines draws it, with the key hint
-- only once at the very end, since the binding opens the first quest.
function Quests.TooltipLinesFor(api, questIDs, bindingKey)
    local lines = {}
    for _, questID in ipairs(questIDs or {}) do
        local block = Quests.TooltipLines(Quests.Describe(api, questID), nil, false)
        for _, line in ipairs(block) do
            lines[#lines + 1] = line
        end
    end
    if lines[1] then
        lines[#lines + 1] = keyHintLine(bindingKey)
    end
    return lines
end

-- The minimap compartment menu's tooltip lines: the addon's name as
-- the title, then what a click does, or what to do when no quest item
-- has been hovered yet. Pure, so tests can read it directly.
function Quests.CompartmentLines(lastTitle)
    local lines = {
        { text = "Mehlo Quests", r = 1, g = 0.82, b = 0 },
    }
    if lastTitle then
        lines[2] = { text = "Click: show " .. tostring(lastTitle) .. " on the map", r = 1, g = 1, b = 1 }
    else
        lines[2] = { text = "Hover a quest item in your bags, then click here.", r = 0.6, g = 0.6, b = 0.6 }
    end
    return lines
end

-- Open the map on the quest's next point. In combat nothing is touched
-- at all; without a waypoint the quest is still tracked and its details
-- still open, so the player is one click away from the map.
function Quests.ShowOnMap(api, questID)
    if api.InCombatLockdown and api.InCombatLockdown() then
        return "combat"
    end
    if api.SetSuperTrackedQuestID then
        api.SetSuperTrackedQuestID(questID)
    end
    local mapID = nil
    if type(api.GetNextWaypoint) == "function" then
        mapID = api.GetNextWaypoint(questID)
    end
    local openDetails = api.QuestMapFrame_OpenToQuestDetails
    if type(openDetails) == "function" then
        openDetails(questID)
    elseif mapID and type(api.OpenWorldMap) == "function" then
        api.OpenWorldMap(mapID)
    end
    if mapID then
        return "ok"
    end
    return "nowaypoint"
end

-- Globals are read inside this helper so the lookups never call the
-- client API directly; the only thing built at load time is the
-- addon's own quest frame below, which tests stub CreateFrame for.
local function buildApi()
    local container = _G.C_Container or {}
    local questLog = _G.C_QuestLog or {}
    local map = _G.C_Map or {}
    local superTrack = _G.C_SuperTrack or {}
    local item = _G.C_Item or {}
    return {
        GetContainerItemQuestInfo = container.GetContainerItemQuestInfo,
        GetItemNameByID = item.GetItemNameByID,
        GetNumQuestLogEntries = questLog.GetNumQuestLogEntries,
        GetInfo = questLog.GetInfo,
        GetTitleForQuestID = questLog.GetTitleForQuestID,
        GetLogIndexForQuestID = questLog.GetLogIndexForQuestID,
        ReadyForTurnIn = questLog.ReadyForTurnIn,
        IsComplete = questLog.IsComplete,
        GetQuestObjectives = questLog.GetQuestObjectives,
        GetNextWaypoint = questLog.GetNextWaypoint,
        GetMapInfo = map.GetMapInfo,
        SetSuperTrackedQuestID = superTrack.SetSuperTrackedQuestID,
        QuestMapFrame_OpenToQuestDetails = _G.QuestMapFrame_OpenToQuestDetails,
        OpenWorldMap = _G.OpenWorldMap,
        InCombatLockdown = _G.InCombatLockdown,
    }
end

-- One quest-log index shared by the tooltip and the key binding:
-- built lazily on the first lookup and dropped when the quest log
-- changes, so a batch of hovers costs one scan instead of one per
-- tooltip.
local cachedIndex = nil

local function questsIndex(api)
    if cachedIndex == nil then
        cachedIndex = Quests.BuildIndex(api)
    end
    return cachedIndex
end

-- The last quest whose item the player hovered: the tooltip post call
-- remembers the first quest it showed, so the minimap addon compartment
-- menu can open the map on it without a key binding. Declared before
-- the frame wiring below, so the event handler can forget it when the
-- quest leaves the log.
local lastHovered = nil

function Quests.RememberHovered(questID, title)
    lastHovered = { questID = questID, title = title }
end

function Quests.LastHovered()
    if not lastHovered then
        return nil, nil
    end
    return lastHovered.questID, lastHovered.title
end

function Quests.ForgetHovered()
    lastHovered = nil
end

-- The remembered quest only counts while it is still in the log: a
-- quest that is no longer there cannot be opened, so the menu must
-- treat it as if nothing was hovered.
local function hoverGone(api, questID)
    if type(api.GetLogIndexForQuestID) ~= "function" then
        return false
    end
    return api.GetLogIndexForQuestID(questID) == nil
end

-- The addon's own frame: any quest log change just clears the index,
-- and the next lookup rebuilds it from the fresh log.
local QUEST_LOG_EVENTS = {
    "QUEST_LOG_UPDATE",
    "QUEST_ACCEPTED",
    "QUEST_REMOVED",
    "QUEST_TURNED_IN",
}

local function onQuestLogEvent(_, event, questID)
    -- The remembered hover is only for a quest still in the log: when
    -- that quest is turned in or abandoned, the menu entry for it goes
    -- too. Every other event just drops the index as before.
    if lastHovered and questID ~= nil and lastHovered.questID == questID
        and (event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN") then
        lastHovered = nil
    end
    cachedIndex = nil
end

local frame = CreateFrame("Frame")
for eventIndex = 1, #QUEST_LOG_EVENTS do
    frame:RegisterEvent(QUEST_LOG_EVENTS[eventIndex])
end
frame:SetScript("OnEvent", onQuestLogEvent)

-- What is under the mouse, if anything: an item id from the tooltip
-- and the bag and slot from the button it belongs to.
local function hoveredItem()
    local tooltip = _G.GameTooltip
    if not (tooltip and tooltip.IsShown and tooltip:IsShown()) then
        return nil
    end
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    if not (owner and owner.GetBagID) then
        return nil
    end
    local itemID = nil
    if tooltip.GetPrimaryTooltipData then
        local data = tooltip:GetPrimaryTooltipData()
        if type(data) == "table" and type(data.id) == "number" then
            itemID = data.id
        end
    end
    if not itemID then
        return nil
    end
    local slot = owner.GetID and owner:GetID() or nil
    return itemID, owner:GetBagID(), slot
end

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
local function onItemTooltip(tooltip, data)
    if tooltip ~= _G.GameTooltip then
        return
    end
    if type(data) ~= "table" or type(data.id) ~= "number" then
        return
    end
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    if not (owner and owner.GetBagID) then
        return
    end
    local api = buildApi()
    local slot = owner.GetID and owner:GetID() or nil
    local questIDs = Quests.FindQuests(api, data.id, owner:GetBagID(), slot, questsIndex(api))
    if questIDs[1] == nil then
        return
    end
    local bindingKey = nil
    if type(_G.GetBindingKey) == "function" then
        bindingKey = _G.GetBindingKey("MEHLOQUESTS_SHOWMAP")
    end
    local lines = Quests.TooltipLinesFor(api, questIDs, bindingKey)
    Quests.RememberHovered(questIDs[1], Quests.Describe(api, questIDs[1]).title)
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        tooltip:AddLine(line.text, line.r, line.g, line.b)
    end
end

if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end

-- Key binding handler, named by Bindings.xml. Hovering an item a
-- quest objective names and pressing the key opens the map on it; the
-- chat line only speaks up when something went wrong.
function _G.MehloQuests_ShowHovered()
    local itemID, bagID, slot = hoveredItem()
    if not itemID then
        return
    end
    local api = buildApi()
    local questID = Quests.FindQuest(api, itemID, bagID, slot, questsIndex(api))
    if not questID then
        return
    end
    local result = Quests.ShowOnMap(api, questID)
    if result == "combat" then
        print("Mehlo Quests: can't open the map in combat.")
    elseif result == "nowaypoint" then
        print("Mehlo Quests: no map point for this quest yet.")
    end
end

-- Minimap addon compartment menu, named by the .toc metadata. The
-- click is the no-key path to the map: it runs the same ShowOnMap
-- steps as the key binding, on the last quest whose item was hovered.
function _G.MehloQuests_OnCompartmentClick()
    local questID = Quests.LastHovered()
    if not questID then
        print("Mehlo Quests: hover a quest item in your bags first.")
        return
    end
    local api = buildApi()
    if hoverGone(api, questID) then
        -- The quest left the log since the hover; forget it and answer
        -- exactly as if nothing was hovered.
        Quests.ForgetHovered()
        print("Mehlo Quests: hover a quest item in your bags first.")
        return
    end
    local result = Quests.ShowOnMap(api, questID)
    if result == "combat" then
        print("Mehlo Quests: can't open the map in combat.")
    elseif result == "nowaypoint" then
        print("Mehlo Quests: no map point for this quest yet.")
    end
end

function _G.MehloQuests_OnCompartmentEnter(addonName, button)
    local tooltip = _G.GameTooltip
    if not tooltip then
        return
    end
    local questID, title = Quests.LastHovered()
    if questID and hoverGone(buildApi(), questID) then
        -- A remembered quest that left the log shows the hover hint,
        -- like the click path.
        Quests.ForgetHovered()
        title = nil
    end
    local lines = Quests.CompartmentLines(title)
    tooltip:SetOwner(button, "ANCHOR_LEFT")
    tooltip:SetText(lines[1].text)
    for lineIndex = 2, #lines do
        local line = lines[lineIndex]
        tooltip:AddLine(line.text, line.r, line.g, line.b)
    end
    tooltip:Show()
end

function _G.MehloQuests_OnCompartmentLeave()
    if _G.GameTooltip then
        _G.GameTooltip:Hide()
    end
end

_G.BINDING_HEADER_MEHLOQUESTS = "Mehlo Quests"
_G.BINDING_NAME_MEHLOQUESTS_SHOWMAP = "Show hovered quest item on map"
