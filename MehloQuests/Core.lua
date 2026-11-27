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

-- The item class id C_Item.GetItemInfoInstant reports for quest
-- items (Enum.ItemClass.Questitem), spelled out as a number so the
-- check works even when the Enum table is not loaded yet.
local QUEST_ITEM_CLASS_ID = 12

-- Evidence that an item can belong to a quest at all: the container
-- info says so for a hovered bag slot, and otherwise the item's class
-- does. Without either signal the quest log is not scanned.
local function isQuestItem(api, itemID, bagID, slot)
    if type(bagID) == "number" and type(slot) == "number" and api.GetContainerItemQuestInfo then
        local info = api.GetContainerItemQuestInfo(bagID, slot)
        if type(info) == "table" and info.isQuestItem then
            return true
        end
    end
    if type(api.GetItemInfoInstant) == "function" then
        local _, _, _, _, _, classID = api.GetItemInfoInstant(itemID)
        return classID == QUEST_ITEM_CLASS_ID
    end
    return false
end

-- Every quest the item may belong to. A hovered bag slot answers
-- directly from the container; that id is exact, so it is the only
-- one. Otherwise the quest log is scanned for item objectives naming
-- the item, and only when the item is a quest item at all. Headers
-- carry no objectives but are skipped anyway. Quests whose matching
-- objective still needs the item come first, then the finished ones,
-- each in log order, so two quests wanting the same-named item both
-- show up instead of collapsing into the first.
function Quests.FindQuests(api, itemID, bagID, slot)
    if type(bagID) == "number" and type(slot) == "number" and api.GetContainerItemQuestInfo then
        local info = api.GetContainerItemQuestInfo(bagID, slot)
        if type(info) == "table" and info.questID then
            return { info.questID }
        end
    end
    if not api.GetItemNameByID or not api.GetNumQuestLogEntries or not api.GetInfo then
        return {}
    end
    if not isQuestItem(api, itemID, bagID, slot) then
        return {}
    end
    local wanted = plainLower(api.GetItemNameByID(itemID))
    if not wanted then
        return {}
    end
    local open, done = {}, {}
    local numEntries = api.GetNumQuestLogEntries() or 0
    for index = 1, numEntries do
        local entry = api.GetInfo(index)
        if type(entry) == "table" and entry.questID and not entry.isHeader
            and type(api.GetQuestObjectives) == "function" then
            local matched, unfinished = false, false
            local objectives = api.GetQuestObjectives(entry.questID)
            if type(objectives) == "table" then
                for _, objective in ipairs(objectives) do
                    if objective.type == "item" and type(objective.text) == "string" then
                        local name = objective.text
                        local colon = string.find(name, ":", 1, true)
                        if colon then
                            name = string.sub(name, 1, colon - 1)
                        end
                        if plainLower(name) == wanted then
                            matched = true
                            if objective.finished ~= true then
                                unfinished = true
                            end
                        end
                    end
                end
            end
            if matched then
                if unfinished then
                    open[#open + 1] = entry.questID
                else
                    done[#done + 1] = entry.questID
                end
            end
        end
    end
    local questIDs = {}
    for _, questID in ipairs(open) do
        questIDs[#questIDs + 1] = questID
    end
    for _, questID in ipairs(done) do
        questIDs[#questIDs + 1] = questID
    end
    return questIDs
end

-- The quest an item belongs to: the first of FindQuests, which puts
-- the quest that still needs the item ahead of the finished ones.
function Quests.FindQuest(api, itemID, bagID, slot)
    return Quests.FindQuests(api, itemID, bagID, slot)[1]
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

-- The grey line telling the player how the map binding works: it
-- points at the binding when one is set, and at the options screen
-- when it is not.
local function keyHintLine(bindingKey)
    if bindingKey then
        return { text = "Press " .. bindingKey .. " to show on map", r = 0.6, g = 0.6, b = 0.6 }
    end
    return { text = "Set a key: Key Bindings > AddOns > Mehlo Quests", r = 0.6, g = 0.6, b = 0.6 }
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

-- Globals are read inside these helpers so loading this file never
-- touches the client API, and so tests can run before any of it exists.
local function buildApi()
    local container = _G.C_Container or {}
    local questLog = _G.C_QuestLog or {}
    local map = _G.C_Map or {}
    local superTrack = _G.C_SuperTrack or {}
    local item = _G.C_Item or {}
    return {
        GetContainerItemQuestInfo = container.GetContainerItemQuestInfo,
        GetItemNameByID = item.GetItemNameByID,
        GetItemInfoInstant = item.GetItemInfoInstant,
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
    local questIDs = Quests.FindQuests(api, data.id, owner:GetBagID(), slot)
    if questIDs[1] == nil then
        return
    end
    local bindingKey = nil
    if type(_G.GetBindingKey) == "function" then
        bindingKey = _G.GetBindingKey("MEHLOQUESTS_SHOWMAP")
    end
    local lines = Quests.TooltipLinesFor(api, questIDs, bindingKey)
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        tooltip:AddLine(line.text, line.r, line.g, line.b)
    end
end

if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end

-- Key binding handler, named by Bindings.xml. Hovering a quest item
-- and pressing the key opens the map on it; the chat line only speaks
-- up when something went wrong.
function _G.MehloQuests_ShowHovered()
    local itemID, bagID, slot = hoveredItem()
    if not itemID then
        return
    end
    local api = buildApi()
    local questID = Quests.FindQuest(api, itemID, bagID, slot)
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

_G.BINDING_HEADER_MEHLOQUESTS = "Mehlo Quests"
_G.BINDING_NAME_MEHLOQUESTS_SHOWMAP = "Show hovered quest item on map"
