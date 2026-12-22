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

-- The index key for text entries (log objectives and summaries): a
-- table, so it can never collide with an item name's string key.
local TEXT_KEY = {}
Quests.TEXT_KEY = TEXT_KEY

-- True when GetItemInfoInstant answers class 12 for the item.
local function isQuestItem(api, itemID)
    if type(api.GetItemInfoInstant) ~= "function" then
        return false
    end
    local _, _, _, _, _, itemClass = api.GetItemInfoInstant(itemID)
    return itemClass == 12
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

-- True when lowerName appears in lowerText as a whole word: the character
-- before the match must be absent or non-alphanumeric, and the character
-- after must be absent or non-alphanumeric, with a single trailing "s"
-- also accepted before that boundary (so "silithid egg" matches both
-- "silithid egg" and "silithid eggs"). Both arguments must already be
-- lower-cased plain text.
local function namesItem(lowerText, lowerName)
    if type(lowerText) ~= "string" or type(lowerName) ~= "string" or lowerName == "" then
        return false
    end
    -- A plain find, then the neighbours are checked by hand, so a name
    -- that starts or ends with punctuation still matches.
    local start = 1
    while true do
        local first, last = string.find(lowerText, lowerName, start, true)
        if not first then
            return false
        end
        local after = last + 1
        if string.sub(lowerText, after, after) == "s" then
            after = after + 1
        end
        local before = string.sub(lowerText, first - 1, first - 1)
        -- Bytes 128-255 are parts of UTF-8 letters, so they count as
        -- word characters too.
        if not string.find(before, "[%w\128-\255]")
            and not string.find(string.sub(lowerText, after, after), "[%w\128-\255]") then
            return true
        end
        start = first + 1
    end
end

-- One pass over the quest log: every item objective's name (the text
-- before the colon) maps to the quests listing it, in log order, so a
-- lookup is a table read instead of a rescan. Headers carry no
-- objectives but are skipped anyway. The finished flag says whether
-- every matching objective of that quest is done, and text keeps the
-- objective's own wording, the unfinished one when they differ.
-- Text entries (log objectives and summaries) are recorded under a
-- sentinel key and used as a fallback when no item-objective match exists.
function Quests.BuildIndex(api)
    local index = {}
    if type(api.GetNumQuestLogEntries) ~= "function"
        or type(api.GetInfo) ~= "function"
        or type(api.GetQuestObjectives) ~= "function" then
        return index
    end
    index[TEXT_KEY] = {}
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
                                    -- The unfinished text wins: a later
                                    -- objective only replaces the text
                                    -- when the hit so far was finished,
                                    -- so the flag is read before it is
                                    -- updated with this objective.
                                    if hit.finished and objective.finished ~= true then
                                        hit.text = objective.text
                                    end
                                    hit.finished = hit.finished and objective.finished == true
                                    seen = true
                                end
                            end
                            if not seen then
                                hits[#hits + 1] = {
                                    questID = entry.questID,
                                    finished = objective.finished == true,
                                    text = objective.text,
                                }
                            end
                        end
                    end
                    -- Log objectives (delivery items, tools, etc.) have
                    -- type "log" and a text describing what to bring or do.
                    if objective.type == "log" and type(objective.text) == "string" then
                        index[TEXT_KEY][#index[TEXT_KEY] + 1] = {
                            questID = entry.questID,
                            text = objective.text,
                            finished = objective.finished == true,
                        }
                    end
                end
            end
            -- Summary text from GetQuestLogQuestText: the second return
            -- is the objective summary, which often names delivery items.
            if type(api.GetQuestLogQuestText) == "function" then
                local _, summary = api.GetQuestLogQuestText(entryIndex)
                if type(summary) == "string" and summary ~= "" then
                    local summaryFinished = type(api.IsComplete) == "function" and api.IsComplete(entry.questID) == true
                    index[TEXT_KEY][#index[TEXT_KEY] + 1] = {
                        questID = entry.questID,
                        text = summary,
                        finished = summaryFinished,
                    }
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
-- When no item-objective hit exists, text entries (log objectives and
-- summaries that name the item) are used as a fallback for quest items only.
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
    if type(hits) == "table" then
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
    -- No item-objective hit: fall back to text entries for quest items only.
    if not isQuestItem(api, itemID) then
        return {}
    end
    local textEntries = index[TEXT_KEY]
    if type(textEntries) ~= "table" then
        return {}
    end
    -- One row per quest in log order; a quest is finished only when
    -- every entry naming the item is, as for item objectives.
    local order = {}
    local done = {}
    for _, entry in ipairs(textEntries) do
        if namesItem(plainLower(entry.text), wanted) then
            if done[entry.questID] == nil then
                order[#order + 1] = entry.questID
                done[entry.questID] = entry.finished == true
            else
                done[entry.questID] = done[entry.questID] and entry.finished == true
            end
        end
    end
    local questIDs = {}
    for _, questID in ipairs(order) do
        if not done[questID] then
            questIDs[#questIDs + 1] = questID
        end
    end
    for _, questID in ipairs(order) do
        if done[questID] then
            questIDs[#questIDs + 1] = questID
        end
    end
    return questIDs
end

-- The quest an item belongs to: the first of FindQuests, which puts
-- the quest that still needs the item ahead of the finished ones.
function Quests.FindQuest(api, itemID, bagID, slot, index)
    return Quests.FindQuests(api, itemID, bagID, slot, index)[1]
end

-- The objective text for one quest of one item: the hit of that quest
-- under the item's plain name. The index is built here when none is
-- passed, so a lone lookup costs one log scan and nothing more.
-- When no item-objective hit exists for that quest, the first text
-- entry (log objective or summary) that names the item is returned
-- for quest items only.
function Quests.ObjectiveFor(api, index, itemID, questID)
    if not api.GetItemNameByID then
        return nil
    end
    local wanted = plainLower(api.GetItemNameByID(itemID))
    if not wanted then
        return nil
    end
    if type(index) ~= "table" then
        index = Quests.BuildIndex(api)
    end
    local hits = index[wanted]
    if type(hits) == "table" then
        for _, hit in ipairs(hits) do
            if hit.questID == questID then
                return hit.text, hit.finished
            end
        end
    end
    -- No item-objective hit for this quest: search text entries for quest items only.
    if isQuestItem(api, itemID) then
        local textEntries = index[TEXT_KEY]
        if type(textEntries) == "table" then
            -- The first unfinished entry wins, then the first finished one.
            local finishedText = nil
            for _, entry in ipairs(textEntries) do
                if entry.questID == questID and namesItem(plainLower(entry.text), wanted) then
                    if entry.finished ~= true then
                        return entry.text, false
                    end
                    finishedText = finishedText or entry.text
                end
            end
            if finishedText then
                return finishedText, true
            end
        end
    end
    return nil
end

-- The best point for a quest: the next waypoint when it answers,
-- otherwise the quest's marker on the current map when that map
-- carries one.
function Quests.MapPointFor(api, questID)
    if type(api.GetNextWaypoint) == "function" then
        local mapID, x, y = api.GetNextWaypoint(questID)
        if type(mapID) == "number" and type(x) == "number" and type(y) == "number" then
            return mapID, x, y
        end
    end
    if type(api.GetBestMapForUnit) == "function" then
        local mapID = api.GetBestMapForUnit("player")
        if type(mapID) == "number" and type(api.GetQuestsOnMap) == "function" then
            local quests = api.GetQuestsOnMap(mapID)
            if type(quests) == "table" then
                for _, entry in ipairs(quests) do
                    if type(entry) == "table" and entry.questID == questID
                        and type(entry.x) == "number" and type(entry.y) == "number" then
                        return mapID, entry.x, entry.y
                    end
                end
            end
        end
    end
    return nil
end

-- One row of facts about a quest: its title, the level from its log
-- entry with the difficulty color that level gets, and whether it is
-- in the log at all.  zone is a string or nil: zoneIsNextStep is true
-- when it comes from the quest's map point (next waypoint or, for a
-- step in the current zone, the quest's marker on the current map),
-- false when it is the quest log heading text (which may be a zone, a
-- class or a category).
function Quests.Describe(api, questID)
    local info = { title = nil, level = nil, levelColor = nil, inLog = false, zone = nil, zoneIsNextStep = false }
    local logIndex = nil
    if type(api.GetLogIndexForQuestID) == "function" then
        logIndex = api.GetLogIndexForQuestID(questID)
        info.inLog = logIndex ~= nil
    end
    if type(api.GetTitleForQuestID) == "function" then
        info.title = api.GetTitleForQuestID(questID)
    end
    local entry = logIndex and type(api.GetInfo) == "function" and api.GetInfo(logIndex) or nil
    if not info.title and type(entry) == "table" then
        info.title = entry.title
    end
    -- The level only counts when the log entry really has a number,
    -- and the color only when the client answers with one that is
    -- usable as-is.
    if type(entry) == "table" and type(entry.level) == "number" then
        info.level = entry.level
        if type(api.GetQuestDifficultyColor) == "function" then
            local color = api.GetQuestDifficultyColor(entry.level)
            if type(color) == "table" and type(color.r) == "number"
                and type(color.g) == "number" and type(color.b) == "number" then
                info.levelColor = color
            end
        end
    end
    -- Zone info: the quest's map point (next waypoint or, for a step
    -- in the current zone, the quest's marker on the current map)
    -- gives the mapID for the zone name; the quest log heading above
    -- the quest is the fallback.
    if info.inLog then
        local mapID = Quests.MapPointFor(api, questID)
        if type(mapID) == "number" and type(api.GetMapInfo) == "function" then
            local mapInfo = api.GetMapInfo(mapID)
            if type(mapInfo) == "table" and type(mapInfo.name) == "string" and mapInfo.name ~= "" then
                info.zone = mapInfo.name
                info.zoneIsNextStep = true
            end
        end
        if not info.zone and logIndex then
            -- Walk up from the entry above this quest to the first
            -- header, so the nearest heading wins.
            for i = logIndex - 1, 1, -1 do
                local header = type(api.GetInfo) == "function" and api.GetInfo(i) or nil
                if type(header) == "table" and header.isHeader then
                    if type(header.title) == "string" and header.title ~= "" then
                        info.zone = header.title
                        info.zoneIsNextStep = false
                    end
                    break
                end
            end
        end
    end
    return info
end

-- The grey line telling the player how a waypoint gets set: Ctrl-click
-- is the primary way, and the key binding is mentioned too when set.
local function keyHintLine(bindingKey)
    if bindingKey then
        return { text = "Ctrl-click or press " .. bindingKey .. ": set waypoint", r = 0.6, g = 0.6, b = 0.6 }
    end
    return { text = "Ctrl-click: set waypoint", r = 0.6, g = 0.6, b = 0.6 }
end

-- The tooltip lines for one quest, colored per line: the title, then
-- the matching objective's progress when there is one, then the level
-- in its difficulty color, then the zone line when the quest is in
-- the log and the zone is known.  A quest outside the log only gets
-- its title and the note, and the key hint is left off so a tooltip
-- listing several quests can carry it just once.
function Quests.TooltipLines(info, objectiveText, objectiveFinished)
    local lines = {}
    -- A quest name still loading is nil: show "(loading)" rather than
    -- the string "nil".
    local title = type(info.title) == "string" and info.title ~= "" and info.title
        or "(loading)"
    lines[1] = { text = "Quest: " .. title, r = 1, g = 0.82, b = 0 }
    if not info.inLog then
        lines[2] = { text = "Not in your quest log", r = 0.6, g = 0.6, b = 0.6 }
        return lines
    end
    if type(objectiveText) == "string" then
        -- The objective text can be the quest's whole summary paragraph,
        -- so it wraps: without it the tooltip stretches across the screen.
        if objectiveFinished == true then
            lines[#lines + 1] = { text = objectiveText, r = 0.1, g = 1, b = 0.1, wrap = true }
        else
            lines[#lines + 1] = { text = objectiveText, r = 1, g = 1, b = 1, wrap = true }
        end
    end
    if type(info.level) == "number" then
        local color = info.levelColor
        if type(color) ~= "table" then
            color = { r = 1, g = 1, b = 1 }
        end
        lines[#lines + 1] = { text = "Level " .. info.level, r = color.r, g = color.g, b = color.b }
    end
    -- Zone line: after the level, before the key hint.  Only shown
    -- when the quest is in the log and the zone is a non-empty string.
    if info.inLog and type(info.zone) == "string" and info.zone ~= "" then
        if info.zoneIsNextStep then
            lines[#lines + 1] = { text = "Next step: " .. info.zone, r = 0.8, g = 0.8, b = 0.8 }
        else
            lines[#lines + 1] = { text = "Quest log: " .. info.zone, r = 0.8, g = 0.8, b = 0.8 }
        end
    end
    return lines
end

-- The lines for one or more quests on the same item: one block per
-- quest, drawn exactly as TooltipLines draws it, with the key hint
-- only once at the very end, since the binding opens the first quest.
function Quests.TooltipLinesFor(api, questIDs, bindingKey, index, itemID)
    local lines = {}
    for _, questID in ipairs(questIDs or {}) do
        local info = Quests.Describe(api, questID)
        local objectiveText, objectiveFinished = Quests.ObjectiveFor(api, index, itemID, questID)
        local block = Quests.TooltipLines(info, objectiveText, objectiveFinished)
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
-- has been hovered yet, then where the key binding stands. Pure, so
-- tests can read it directly.
function Quests.CompartmentLines(lastTitle, bindingKey)
    local lines = {
        { text = "Mehlo Quests", r = 1, g = 0.82, b = 0 },
    }
    if lastTitle then
        lines[2] = { text = "Click: set a waypoint for " .. tostring(lastTitle), r = 1, g = 1, b = 1 }
    else
        lines[2] = { text = "Click: waypoint for the last quest item you hovered", r = 0.6, g = 0.6, b = 0.6 }
    end
    if bindingKey then
        lines[3] = { text = "Key: " .. bindingKey .. " on a quest item", r = 0.6, g = 0.6, b = 0.6 }
    else
        lines[3] = { text = "Key: not set (Key Bindings > AddOns)", r = 0.6, g = 0.6, b = 0.6 }
    end
    return lines
end

-- Send the quest's map point (next waypoint or, for a step in the
-- current zone, the quest's marker on the current map) to a waypoint:
-- to TomTom when that addon is loaded, otherwise to Blizzard's map
-- pin. No frame is opened, and persistent stays false so nothing of
-- TomTom's saved data is written. In combat nothing is touched at all.
function Quests.SendWaypoint(api, questID)
    if api.InCombatLockdown and api.InCombatLockdown() then
        return "combat"
    end
    local mapID, x, y = Quests.MapPointFor(api, questID)
    if type(mapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
        return "nowaypoint"
    end
    local title = api.GetTitleForQuestID and api.GetTitleForQuestID(questID) or nil
    if api.IsAddOnLoaded and api.IsAddOnLoaded("TomTom")
        and type(api.TomTom) == "table" and type(api.TomTom.AddWaypoint) == "function" then
        api.TomTom:AddWaypoint(mapID, x, y, {
            title = title,
            from = "Mehlo Quests",
            persistent = false,
            minimap = true,
            world = true,
        })
        return "tomtom"
    end
    if type(api.CreatePoint) ~= "function"
        or type(api.SetUserWaypoint) ~= "function"
        or type(api.SetSuperTrackedUserWaypoint) ~= "function" then
        return "nopin"
    end
    if type(api.CanSetUserWaypointOnMap) == "function" and api.CanSetUserWaypointOnMap(mapID) ~= true then
        return "nopin"
    end
    if api.SetUserWaypoint(api.CreatePoint(mapID, x, y)) == false then
        return "nopin"
    end
    api.SetSuperTrackedUserWaypoint(true)
    return "blizzard"
end

-- The saved settings: one saved variable holding one tooltip flag.
-- The save is repaired wherever it is read, so a missing or broken
-- table never breaks a hover, and the repair is cheap and idempotent
-- enough to run on every use.
function Quests.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    -- Only the tooltip flag is kept: a stale key from an older
    -- layout would otherwise linger in the saved data forever.
    for key in pairs(db.settings) do
        if key ~= "tooltip" then
            db.settings[key] = nil
        end
    end
    if type(db.settings.tooltip) ~= "boolean" then
        db.settings.tooltip = true
    end
    if type(db.version) ~= "number" then
        db.version = 1
    end
    return db
end

-- The tooltip only hides on an explicit false: a missing or broken
-- save leaves the setting on, so the default is to show.
function Quests.TooltipEnabled(db)
    if type(db) ~= "table" then
        return true
    end
    if type(db.settings) ~= "table" then
        return true
    end
    return db.settings.tooltip ~= false
end

Quests.CHECKBOX = {
    key = "tooltip",
    variable = "MEHLOQUESTS_SHOW_TOOLTIP",
    label = "Quest line in item tooltips",
    tooltip = "Show the quest, your progress and its level when you point at a quest item in your bags.",
}

-- Build the Settings panel entry: one vertical category with one
-- checkbox writing straight into the saved settings table. Without
-- the Settings API there is nothing to build and nothing to touch.
function Quests.RegisterSettings()
    local settingsApi = _G.Settings
    if not (settingsApi and settingsApi.RegisterVerticalLayoutCategory) then
        return nil
    end
    local db = Quests.EnsureDB(_G.MehloQuestsDB)
    _G.MehloQuestsDB = db
    local category = settingsApi.RegisterVerticalLayoutCategory("Mehlo Quests")
    -- Argument order follows the client's signature (category,
    -- variable, variableKey, variableTable, variableType, name,
    -- defaultValue): the checkbox writes db.settings[key],
    -- Blizzard_Settings.lua defines it that way and the other Mehlo
    -- addons call it the same way.
    local setting = settingsApi.RegisterAddOnSetting(
        category, Quests.CHECKBOX.variable, Quests.CHECKBOX.key, db.settings,
        "boolean", Quests.CHECKBOX.label, true)
    if setting then
        settingsApi.CreateCheckbox(category, setting, Quests.CHECKBOX.tooltip)
    end
    settingsApi.RegisterAddOnCategory(category)
    return category
end

-- The save is read and repaired on every use instead of cached: the
-- repair is idempotent and cheap, and a changed _G.MehloQuestsDB has
-- to be seen by the next read.
local function currentDB()
    local db = Quests.EnsureDB(_G.MehloQuestsDB)
    _G.MehloQuestsDB = db
    return db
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
        GetItemInfoInstant = item.GetItemInfoInstant,
        GetNumQuestLogEntries = questLog.GetNumQuestLogEntries,
        GetInfo = questLog.GetInfo,
        GetTitleForQuestID = questLog.GetTitleForQuestID,
        GetLogIndexForQuestID = questLog.GetLogIndexForQuestID,
        GetQuestDifficultyColor = _G.GetQuestDifficultyColor,
        GetQuestObjectives = questLog.GetQuestObjectives,
        GetQuestLogQuestText = _G.GetQuestLogQuestText,
        IsComplete = questLog.IsComplete,
        GetNextWaypoint = questLog.GetNextWaypoint,
        GetBestMapForUnit = map.GetBestMapForUnit,
        GetQuestsOnMap = questLog.GetQuestsOnMap,
        GetMapInfo = map.GetMapInfo,
        IsAddOnLoaded = _G.C_AddOns and _G.C_AddOns.IsAddOnLoaded,
        TomTom = _G.TomTom,
        CreatePoint = _G.UiMapPoint and _G.UiMapPoint.CreateFromCoordinates,
        CanSetUserWaypointOnMap = map.CanSetUserWaypointOnMap,
        SetUserWaypoint = map.SetUserWaypoint,
        SetSuperTrackedUserWaypoint = superTrack.SetSuperTrackedUserWaypoint,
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
-- menu can set a waypoint for it without a key binding. Declared before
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

local function onAddonEvent(_, event, questID)
    -- The settings panel is built once at login, when the client's
    -- Settings API is ready; the log events never touch it.
    if event == "PLAYER_LOGIN" then
        Quests.RegisterSettings()
        return
    end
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
-- Login is not a quest log change: it is when the settings entry is
-- registered, so it gets its own event next to the log ones.
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", onAddonEvent)

-- What is under the mouse, if anything: an item id from the tooltip
-- and the bag, slot, and owner frame from the button it belongs to.
-- The owner is returned too so the Ctrl-click path can verify the
-- click landed on the frame that owns the tooltip.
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
    return itemID, owner:GetBagID(), slot, owner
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
    local db = currentDB()
    -- The hover is remembered even when the tooltip block is off, so
    -- the key binding and the compartment menu still have a quest.
    Quests.RememberHovered(questIDs[1], Quests.Describe(api, questIDs[1]).title)
    if Quests.TooltipEnabled(db) then
        local lines = Quests.TooltipLinesFor(api, questIDs, bindingKey, questsIndex(api), data.id)
        tooltip:AddLine(" ")
        for _, line in ipairs(lines) do
            tooltip:AddLine(line.text, line.r, line.g, line.b, line.wrap)
        end
    end
end

-- Exposed so the tests can call the callback directly instead of
-- going through the post call registration below.
Quests.OnItemTooltip = onItemTooltip

if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end

-- One shared path for the key binding and the compartment click: it
-- sends the waypoint and, only on a failure result, says so in chat.
-- A set waypoint prints nothing at all.
local function sendWaypointAndReport(questID)
    local result = Quests.SendWaypoint(buildApi(), questID)
    if result == "combat" then
        print("Mehlo Quests: can't set a waypoint in combat.")
    elseif result == "nowaypoint" then
        print("Mehlo Quests: no map point for this quest yet.")
    elseif result == "nopin" then
        print("Mehlo Quests: the map would not take a waypoint here.")
    end
end

-- Shared path for the key binding and Ctrl-click: read the hovered
-- item from the tooltip and set a waypoint when there is one. When
-- requiredItemID is given it must match the hovered item, so a click
-- from chat, another frame or a stale tooltip does nothing.
local function setWaypointForHovered(requiredItemID)
    local itemID, bagID, slot, owner = hoveredItem()
    if not itemID then
        return
    end
    -- The click must be on the same bag item the tooltip shows:
    -- a different item id means the waypoint is not for this click.
    if requiredItemID ~= nil and itemID ~= requiredItemID then
        return
    end
    -- Ctrl-click path: the click must land on the tooltip owner frame so a stale bag tooltip cannot pass the id check.
    if requiredItemID ~= nil then
        if type(owner.IsMouseOver) ~= "function" or not owner:IsMouseOver() then
            return
        end
    end
    local api = buildApi()
    local questID = Quests.FindQuest(api, itemID, bagID, slot, questsIndex(api))
    if not questID then
        return
    end
    sendWaypointAndReport(questID)
end

-- Key binding handler, named by Bindings.xml. Hovering an item a
-- quest objective names and pressing the key sets a waypoint for it;
-- the chat line only speaks up when something went wrong. No
-- required item id is passed so the hovered item always counts.
function _G.MehloQuests_ShowHovered()
    setWaypointForHovered(nil)
end

-- Hook on HandleModifiedItemClick: a Ctrl-click (the dressing-room
-- modifier) on a quest item sets a waypoint for its quest. Shift-click
-- is left alone so it still links items into chat. hooksecurefunc runs
-- after Blizzard's function and never replaces or blocks it, so the
-- secure click path is untouched.
local function onModifiedItemClick(link)
    -- Act only when the click is the dressing-room modifier (Ctrl).
    -- Fall back to IsControlKeyDown when the client lacks IsModifiedClick.
    local isCtrl = false
    if _G.IsModifiedClick then
        isCtrl = _G.IsModifiedClick("DRESSUP")
    else
        isCtrl = _G.IsControlKeyDown and _G.IsControlKeyDown()
    end
    if not isCtrl then
        return
    end
    -- Shift-click links items into chat; leave it untouched.
    if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
        return
    end
    -- Parse the item ID from the link so the waypoint is only set
    -- when the clicked item matches the hovered one. A click from
    -- chat, another frame or a stale tooltip returns nothing.
    if type(link) ~= "string" then
        return
    end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then
        return
    end
    setWaypointForHovered(id)
end

-- Exposed so tests can call the handler directly.
Quests.OnModifiedItemClick = onModifiedItemClick

-- Register the modified-item-click hook once at load, guarded so a
-- client without hooksecurefunc or HandleModifiedItemClick never
-- breaks anything.
if type(_G.hooksecurefunc) == "function" and type(_G.HandleModifiedItemClick) == "function" then
    _G.hooksecurefunc("HandleModifiedItemClick", onModifiedItemClick)
end

-- Minimap addon compartment menu, named by the .toc metadata. The
-- click is the no-key path to the waypoint: it runs the same
-- SendWaypoint steps as the key binding, on the last quest whose item
-- was hovered.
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
    sendWaypointAndReport(questID)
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
    local bindingKey = nil
    if type(_G.GetBindingKey) == "function" then
        bindingKey = _G.GetBindingKey("MEHLOQUESTS_SHOWMAP")
    end
    local lines = Quests.CompartmentLines(title, bindingKey)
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
_G.BINDING_NAME_MEHLOQUESTS_SHOWMAP = "Set waypoint for hovered quest item"
