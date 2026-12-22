local ns = ...

-- MehloQuests loads into its own namespace, never the shared one.
-- Core.lua wires its own event frame at load time, so CreateFrame is
-- stubbed the same way run.lua stubs it for Scan.lua, and what the
-- frame registers is captured for the tests below.
local frameCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameCalls.events[#frameCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameCalls.scripts[script] = handler
        end,
    }
end

-- Core.lua registers its tooltip post call while the chunk runs, so
-- the registration API is stubbed just for the load; what it was
-- given is captured for the tests below and the real globals go back
-- right after the load.
local postCalls = {}
local savedTooltipDataProcessor = _G.TooltipDataProcessor
local savedEnum = _G.Enum
_G.TooltipDataProcessor = {
    AddTooltipPostCall = function(dataType, callback)
        postCalls[#postCalls + 1] = { dataType = dataType, callback = callback }
    end,
}
_G.Enum = { TooltipDataType = { Item = 23 } }

-- The modified-item-click hook is registered at load time; capture
-- hooksecurefunc calls the same way as the post calls above.
local hookCalls = {}
local savedHooksecurefunc = _G.hooksecurefunc
local savedHandleModified = _G.HandleModifiedItemClick
_G.hooksecurefunc = function(name, handler)
    hookCalls[#hookCalls + 1] = { name = name, handler = handler }
end
_G.HandleModifiedItemClick = function() end

local ns2 = {}
local chunk = loadfile("MehloQuests/Core.lua")
assert(chunk, "cannot load MehloQuests/Core.lua")
chunk("MehloQuests", ns2)
_G.TooltipDataProcessor = savedTooltipDataProcessor
_G.Enum = savedEnum
_G.hooksecurefunc = savedHooksecurefunc
_G.HandleModifiedItemClick = savedHandleModified
local Quests = ns2.Quests
assert(type(Quests) == "table", "Core.lua did not define ns.Quests")

-- One quest log and a handful of items cover every branch. Quest 101
-- wants linen cloth, quest 202 is ready to turn in, quest 303 sits
-- under a header so skipping headers stays honest.
local ENTRIES = {
    { questID = 303, title = "A Header", isHeader = true },
    { questID = 101, title = "Cloth Quota", isHeader = false, level = 12 },
    { questID = 202, title = "Berry Picking", isHeader = false, level = 9 },
}
local OBJECTIVES = {
    [101] = { { text = "Linen Cloth: 3/10", type = "item", finished = false } },
    [202] = { { text = "Tasty Berry: 1/1", type = "item", finished = true } },
    [303] = { { text = "Linen Cloth: 9/9", type = "item", finished = true } },
}

local function makeApi(overrides)
    local api = {
        GetContainerItemQuestInfo = function(bagID, slot)
            if bagID == 0 and slot == 3 then
                return { isQuestItem = true, questID = 101, isActive = true }
            end
            return { isQuestItem = false, questID = nil, isActive = false }
        end,
        GetItemNameByID = function(itemID)
            if itemID == 2320 then
                return "Linen Cloth"
            end
            if itemID == 3000 then
                return "A.B Root"
            end
            return nil
        end,
        GetItemInfoInstant = function(itemID)
            -- Sixth value is the item class id; 12 marks quest items.
            return nil, nil, nil, nil, nil, 12
        end,
        GetNumQuestLogEntries = function()
            return #ENTRIES
        end,
        GetInfo = function(index)
            return ENTRIES[index]
        end,
        GetQuestObjectives = function(questID)
            return OBJECTIVES[questID]
        end,
        GetTitleForQuestID = function(questID)
            for _, entry in ipairs(ENTRIES) do
                if entry.questID == questID and not entry.isHeader then
                    return entry.title
                end
            end
            return nil
        end,
        GetLogIndexForQuestID = function(questID)
            for index, entry in ipairs(ENTRIES) do
                if entry.questID == questID and not entry.isHeader then
                    return index
                end
            end
            return nil
        end,
        GetNextWaypoint = function(questID)
            if questID == 202 then
                return 84, 0.5, 0.6
            end
            return nil
        end,
        GetQuestDifficultyColor = function(level)
            if level == 12 then
                return { r = 1, g = 0.5, b = 0.25 }
            end
            return { r = 0.5, g = 0.5, b = 0.5 }
        end,
        InCombatLockdown = function()
            return false
        end,
    }
    if overrides then
        for name, value in pairs(overrides) do
            api[name] = value
        end
    end
    return api
end

local function testFindQuestFromContainer(ns, assert_eq)
    local api = makeApi()
    assert_eq(Quests.FindQuest(api, 2320, 0, 3), 101, "container slot answers first")
    -- Slot 5 holds nothing quest related, so the log scan takes over
    -- and still finds the linen cloth objective.
    assert_eq(Quests.FindQuest(api, 2320, 0, 5), 101, "empty container falls back to log scan")
end

local function testFindQuestByObjectiveName(ns, assert_eq)
    local api = makeApi()
    assert_eq(Quests.FindQuest(api, 2320), 101, "item name matches a linen cloth objective")

    -- Lower-case objective text still matches the item name.
    local lowered = makeApi({
        GetQuestObjectives = function(questID)
            if questID == 101 then
                return { { text = "linen cloth: 0/10", type = "item", finished = false } }
            end
            return OBJECTIVES[questID]
        end,
    })
    assert_eq(Quests.FindQuest(lowered, 2320), 101, "objective match ignores case")

    -- Dots are literal, not pattern magic.
    assert_eq(Quests.FindQuest(api, 3000), nil, "no objective names A.B Root yet")
    local dotted = makeApi({
        GetQuestObjectives = function(questID)
            if questID == 202 then
                return { { text = "a.b root: 1/2", type = "item", finished = false } }
            end
            return OBJECTIVES[questID]
        end,
    })
    assert_eq(Quests.FindQuest(dotted, 3000), 202, "dots in names compare as plain text")
end

local function testHeadersSkipped(ns, assert_eq)
    local api = makeApi()
    -- Quest 303 is a header carrying a linen cloth objective; the real
    -- quest 101 wins because headers never count.
    assert_eq(Quests.FindQuest(api, 2320), 101, "first non-header match wins")
end

local function testFindQuestsOrdersUnfinishedFirst(ns, assert_eq)
    -- Two quests both want linen cloth: the one earlier in the log is
    -- done collecting, the later one still needs some.
    local entries = {
        { questID = 111, title = "First Cloth", isHeader = false },
        { questID = 222, title = "Second Cloth", isHeader = false },
    }
    local objectives = {
        [111] = { { text = "Linen Cloth: 9/9", type = "item", finished = true } },
        [222] = { { text = "Linen Cloth: 0/5", type = "item", finished = false } },
    }
    local api = makeApi({
        GetNumQuestLogEntries = function()
            return #entries
        end,
        GetInfo = function(index)
            return entries[index]
        end,
        GetQuestObjectives = function(questID)
            return objectives[questID]
        end,
    })
    local questIDs = Quests.FindQuests(api, 2320)
    assert_eq(#questIDs, 2, "both linen cloth quests are listed")
    assert_eq(questIDs[1], 222, "the unfinished quest comes first")
    assert_eq(questIDs[2], 111, "the finished quest follows in log order")
    assert_eq(Quests.FindQuest(api, 2320), 222, "FindQuest takes the first of FindQuests")
end

local function testFindQuestsContainerAnswerIsExact(ns, assert_eq)
    local api = makeApi()
    local questIDs = Quests.FindQuests(api, 2320, 0, 3)
    assert_eq(#questIDs, 1, "a container quest id is the whole answer")
    assert_eq(questIDs[1], 101, "the container's own quest id")
end

local function testBuildIndexMapsObjectiveNames(ns, assert_eq)
    local index = Quests.BuildIndex(makeApi())
    local linen = index["linen cloth"]
    assert_eq(type(linen), "table", "the objective name is a key, lower-cased")
    assert_eq(#linen, 1, "one quest lists linen cloth, the header does not")
    assert_eq(linen[1].questID, 101, "the quest still needing the item")
    assert_eq(linen[1].finished, false, "its objective is unfinished")
    local berry = index["tasty berry"]
    assert_eq(type(berry), "table", "the ready quest is indexed too")
    assert_eq(berry[1].questID, 202, "the turn-in ready quest")
    assert_eq(berry[1].finished, true, "its objective is finished")
    assert_eq(index["a header"], nil, "headers never make it into the index")
end

local function testBuildIndexKeepsObjectiveText(ns, assert_eq)
    local index = Quests.BuildIndex(makeApi())
    assert_eq(index["linen cloth"][1].text, "Linen Cloth: 3/10", "the objective's own text, count first")

    -- Two objectives naming the same item make one hit: only every
    -- objective finished counts as finished, and the unfinished text
    -- wins over a finished one regardless of order.
    local finishedFirst = makeApi({
        GetQuestObjectives = function(questID)
            if questID == 101 then
                return {
                    { text = "5/5 Linen Cloth", type = "item", finished = true },
                    { text = "1/4 Linen Cloth", type = "item", finished = false },
                }
            end
            return OBJECTIVES[questID]
        end,
    })
    local hit = Quests.BuildIndex(finishedFirst)["linen cloth"][1]
    assert_eq(hit.finished, false, "an unfinished objective keeps the hit unfinished")
    assert_eq(hit.text, "1/4 Linen Cloth", "the unfinished text replaces the finished one")

    local unfinishedFirst = makeApi({
        GetQuestObjectives = function(questID)
            if questID == 101 then
                return {
                    { text = "1/4 Linen Cloth", type = "item", finished = false },
                    { text = "5/5 Linen Cloth", type = "item", finished = true },
                }
            end
            return OBJECTIVES[questID]
        end,
    })
    local reversed = Quests.BuildIndex(unfinishedFirst)["linen cloth"][1]
    assert_eq(reversed.finished, false, "reversing the order does not change finished")
    assert_eq(reversed.text, "1/4 Linen Cloth", "reversing the order does not change the text")
end

local function testObjectiveFor(ns, assert_eq)
    local api = makeApi()
    local index = Quests.BuildIndex(api)
    local text, finished = Quests.ObjectiveFor(api, index, 2320, 101)
    assert_eq(text, "Linen Cloth: 3/10", "the linen cloth objective of quest 101")
    assert_eq(finished, false, "its objective is unfinished")
    assert_eq(Quests.ObjectiveFor(api, index, 2320, 202), nil, "quest 202 wants no linen cloth")
    assert_eq(Quests.ObjectiveFor(api, index, 9999, 101), nil, "an unknown item has no hit")
    local builtText, builtFinished = Quests.ObjectiveFor(api, nil, 2320, 101)
    assert_eq(builtText, "Linen Cloth: 3/10", "a nil index is built inside the call")
    assert_eq(builtFinished, false, "and it still reports unfinished")
end

local function testIndexBuiltOnceAndReused(ns, assert_eq)
    -- Two lookups sharing one index: the first has none yet, so one is
    -- built; the second reuses the index the wiring kept, so the quest
    -- log is never read again.
    local calls = { builds = 0, objectives = 0 }
    local buildIndex = Quests.BuildIndex
    local builtIndex = nil
    Quests.BuildIndex = function(api)
        calls.builds = calls.builds + 1
        builtIndex = buildIndex(api)
        return builtIndex
    end
    local api = makeApi({
        GetQuestObjectives = function(questID)
            calls.objectives = calls.objectives + 1
            return OBJECTIVES[questID]
        end,
    })
    local first = Quests.FindQuests(api, 2320, nil, nil, nil)
    assert_eq(calls.builds, 1, "the first lookup builds the index")
    assert_eq(calls.objectives, 2, "objectives read once per non-header quest")
    local second = Quests.FindQuests(api, 2320, nil, nil, builtIndex)
    Quests.BuildIndex = buildIndex
    assert_eq(calls.builds, 1, "BuildIndex runs once across two lookups")
    assert_eq(calls.objectives, 2, "GetQuestObjectives is not called again")
    assert_eq(#second, #first, "the cached index answers the same")
    assert_eq(second[1], first[1], "same first quest from the cached index")
end

local function testQuestFrameRegistersLogEvents(ns, assert_eq)
    assert_eq(type(frameCalls.scripts.OnEvent), "function", "the addon frame handles its own events")
    local registered = {}
    for _, event in ipairs(frameCalls.events) do
        registered[event] = true
    end
    assert_eq(registered.QUEST_LOG_UPDATE, true, "quest log updates clear the index")
    assert_eq(registered.QUEST_ACCEPTED, true, "accepted quests clear the index")
    assert_eq(registered.QUEST_REMOVED, true, "removed quests clear the index")
    assert_eq(registered.QUEST_TURNED_IN, true, "turned-in quests clear the index")
end

local function testPlainItemFoundByObjective(ns, assert_eq)
    -- Linen cloth is class 7, not a quest item at all, but a quest
    -- objective names it, so the log index answers anyway.
    local calls = { instant = 0 }
    local api = makeApi({
        GetItemInfoInstant = function(itemID)
            calls.instant = calls.instant + 1
            return nil, nil, nil, nil, nil, 7
        end,
    })
    assert_eq(Quests.FindQuest(api, 2320), 101, "an ordinary item is chased into the log")
    assert_eq(#Quests.FindQuests(api, 2320), 1, "one quest wants the plain item")
    assert_eq(calls.instant, 0, "the item class is never asked for")
end

local function testDescribeLevel(ns, assert_eq)
    local info = Quests.Describe(makeApi(), 202)
    assert_eq(info.title, "Berry Picking", "title from the quest id")
    assert_eq(info.level, 9, "level from the quest log entry")
    assert_eq(info.inLog, true, "still in the log")
    assert_eq(info.levelColor.r, 0.5, "grey red for level 9")
    assert_eq(info.levelColor.g, 0.5, "grey green for level 9")
    assert_eq(info.levelColor.b, 0.5, "grey blue for level 9")

    local higher = Quests.Describe(makeApi(), 101)
    assert_eq(higher.level, 12, "level from the other entry")
    assert_eq(higher.levelColor.r, 1, "red for level 12")
    assert_eq(higher.levelColor.g, 0.5, "same green for level 12")
    assert_eq(higher.levelColor.b, 0.25, "blue for level 12")
end

local function testDescribeWithoutColor(ns, assert_eq)
    local api = makeApi()
    api.GetQuestDifficultyColor = nil
    local info = Quests.Describe(api, 101)
    assert_eq(info.level, 12, "level still read without the color function")
    assert_eq(info.levelColor, nil, "no color function means no level color")
end

local function testDescribeNotInLog(ns, assert_eq)
    local info = Quests.Describe(makeApi(), 404)
    assert_eq(info.inLog, false, "quest id outside the log")
    assert_eq(info.title, nil, "no title outside the log")
    assert_eq(info.level, nil, "no level outside the log")
    assert_eq(info.levelColor, nil, "no level color outside the log")
end

local function testDescribeZoneFromNextWaypoint(ns, assert_eq)
    -- GetNextWaypoint gives a map id, GetMapInfo gives a name: the
    -- zone is the next step.
    local api = makeApi({
        GetNextWaypoint = function(questID)
            if questID == 202 then
                return 1413, 0.5, 0.5
            end
            return nil
        end,
        GetMapInfo = function(mapID)
            if mapID == 1413 then
                return { name = "The Barrens" }
            end
            return nil
        end,
    })
    local info = Quests.Describe(api, 202)
    assert_eq(info.zone, "The Barrens", "zone comes from the waypoint map name")
    assert_eq(info.zoneIsNextStep, true, "flags it as the next step")
    local lines = Quests.TooltipLines(
        { title = "Berry Picking", level = 9, levelColor = { r = 0.5, g = 0.5, b = 0.5 },
          inLog = true, zone = info.zone, zoneIsNextStep = info.zoneIsNextStep },
        nil, nil
    )
    assert_eq(#lines, 3, "title, level and next-step zone")
    assert_eq(lines[3].text, "Next step: The Barrens", "the zone line says next step")
    assert_eq(lines[3].r, 0.8, "light grey red")
    assert_eq(lines[3].g, 0.8, "light grey green")
    assert_eq(lines[3].b, 0.8, "light grey blue")
end

local function testDescribeZoneFromLogHeading(ns, assert_eq)
    -- GetNextWaypoint returns nil, the nearest header above the quest
    -- in the log provides the heading.  Two headers and a quest sit
    -- above the target, proving the nearest one wins.
    local entries = {
        { questID = 301, title = "Tirisfal Glades", isHeader = true },
        { questID = 101, title = "Orc Quest", isHeader = false, level = 10 },
        { questID = 302, title = "Silverpine Forest", isHeader = true },
        { questID = 202, title = "Berry Picking", isHeader = false, level = 9 },
    }
    local api = makeApi({
        GetNumQuestLogEntries = function()
            return #entries
        end,
        GetInfo = function(index)
            return entries[index]
        end,
        GetTitleForQuestID = function(questID)
            for _, e in ipairs(entries) do
                if e.questID == questID then
                    return e.title
                end
            end
            return nil
        end,
        GetLogIndexForQuestID = function(questID)
            for i, e in ipairs(entries) do
                if e.questID == questID then
                    return i
                end
            end
            return nil
        end,
        GetNextWaypoint = function()
            return nil
        end,
    })
    local info = Quests.Describe(api, 202)
    assert_eq(info.zone, "Silverpine Forest", "the nearest header above the quest wins")
    assert_eq(info.zoneIsNextStep, false, "not the next step, it is the log heading")
    local lines = Quests.TooltipLines(
        { title = "Berry Picking", level = 9, levelColor = { r = 0.5, g = 0.5, b = 0.5 },
          inLog = true, zone = info.zone, zoneIsNextStep = info.zoneIsNextStep },
        nil, nil
    )
    assert_eq(lines[3].text, "Quest log: Silverpine Forest", "the heading line says quest log")
end

local function testDescribeZoneMissingMapAndNoHeader(ns, assert_eq)
    -- GetNextWaypoint returns a mapID, GetMapInfo returns nil, and no
    -- header is above the quest: no zone line.
    local entries = {
        { questID = 101, title = "Cloth Quota", isHeader = false, level = 12 },
    }
    local noMapNoHeader = makeApi({
        GetNumQuestLogEntries = function()
            return #entries
        end,
        GetInfo = function(index)
            return entries[index]
        end,
        GetLogIndexForQuestID = function(questID)
            for i, e in ipairs(entries) do
                if e.questID == questID then
                    return i
                end
            end
            return nil
        end,
        GetNextWaypoint = function(questID)
            if questID == 101 then
                return 1413, 0.5, 0.5
            end
            return nil
        end,
        GetMapInfo = function(mapID)
            if mapID == 1413 then
                return nil
            end
            return nil
        end,
    })
    local info = Quests.Describe(noMapNoHeader, 101)
    assert_eq(info.zone, nil, "no map name and no heading means no zone")
    local lines = Quests.TooltipLines(
        { title = "Cloth Quota", level = 12, inLog = true, zone = info.zone, zoneIsNextStep = false },
        nil, nil
    )
    assert_eq(#lines, 2, "title and level only, no zone line")

    -- GetMapInfo returns { name = "" }, a header "Durotar" is above:
    -- the heading line shows "Quest log: Durotar".
    local entriesWithHeader = {
        { questID = 303, title = "Durotar", isHeader = true },
        { questID = 101, title = "Cloth Quota", isHeader = false, level = 12 },
    }
    local mapEmptyName = makeApi({
        GetNumQuestLogEntries = function()
            return #entriesWithHeader
        end,
        GetInfo = function(index)
            return entriesWithHeader[index]
        end,
        GetLogIndexForQuestID = function(questID)
            for i, e in ipairs(entriesWithHeader) do
                if e.questID == questID then
                    return i
                end
            end
            return nil
        end,
        GetNextWaypoint = function(questID)
            if questID == 101 then
                return 1413, 0.5, 0.5
            end
            return nil
        end,
        GetMapInfo = function(mapID)
            if mapID == 1413 then
                return { name = "" }
            end
            return nil
        end,
    })
    local info2 = Quests.Describe(mapEmptyName, 101)
    assert_eq(info2.zone, "Durotar", "empty map name falls through to the log heading")
    assert_eq(info2.zoneIsNextStep, false, "it is the log heading, not the next step")
end

local function testDescribeZoneNonStringHeaderTitle(ns, assert_eq)
    -- The nearest heading has a non-string title (42) while an earlier
    -- heading is "Silverpine Forest": the non-string title is ignored
    -- and the walk stops at it, so no zone line is emitted.
    local entries = {
        { questID = 301, title = "Silverpine Forest", isHeader = true },
        { questID = 101, title = "Orc Quest", isHeader = false, level = 10 },
        { questID = 302, title = 42, isHeader = true },
        { questID = 202, title = "Berry Picking", isHeader = false, level = 9 },
    }
    local api = makeApi({
        GetNumQuestLogEntries = function()
            return #entries
        end,
        GetInfo = function(index)
            return entries[index]
        end,
        GetLogIndexForQuestID = function(questID)
            for i, e in ipairs(entries) do
                if e.questID == questID and not e.isHeader then
                    return i
                end
            end
            return nil
        end,
        GetNextWaypoint = function()
            return nil
        end,
    })
    local info = Quests.Describe(api, 202)
    assert_eq(info.zone, nil, "non-string header title yields no heading")
    assert_eq(info.zoneIsNextStep, false, "still not the next step")
end

local function testDescribeZoneMissingGetNextWaypoint(ns, assert_eq)
    -- GetNextWaypoint is missing from the api entirely: falls back
    -- to the nearest log header.
    local api = makeApi({
        GetNextWaypoint = nil,
    })
    local info = Quests.Describe(api, 202)
    assert_eq(info.zone, "A Header", "falls back to the log heading when GetNextWaypoint is absent")
    assert_eq(info.zoneIsNextStep, false, "fallback is never the next step")
end

local function testDescribeZoneNotInLog(ns, assert_eq)
    -- A quest outside the log has no zone line regardless of what
    -- the api says.
    local api = makeApi()
    local info = Quests.Describe(api, 404)
    assert_eq(info.inLog, false, "quest not in the log")
    assert_eq(info.zone, nil, "no zone for a quest outside the log")
    local lines = Quests.TooltipLines(
        { title = "Old Task", inLog = false, zone = nil, zoneIsNextStep = false },
        nil, nil
    )
    assert_eq(#lines, 2, "title and not-in-log note only")
end

local function testTooltipLinesProgressAndLevel(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Berry Picking", level = 9, levelColor = { r = 0.5, g = 0.5, b = 0.5 }, inLog = true },
        "6/12 Raptor Head",
        false
    )
    assert_eq(#lines, 3, "title, progress and level")
    assert_eq(lines[1].text, "Quest: Berry Picking", "title line")
    assert_eq(lines[1].r, 1, "gold red")
    assert_eq(lines[1].g, 0.82, "gold green")
    assert_eq(lines[1].b, 0, "gold blue")
    assert_eq(lines[2].text, "6/12 Raptor Head", "progress line keeps the count first")
    assert_eq(lines[2].r, 1, "white red")
    assert_eq(lines[2].g, 1, "white green")
    assert_eq(lines[2].b, 1, "white blue")
    assert_eq(lines[3].text, "Level 9", "level line")
    assert_eq(lines[3].r, 0.5, "grey red for level 9")
    assert_eq(lines[3].g, 0.5, "grey green for level 9")
    assert_eq(lines[3].b, 0.5, "grey blue for level 9")
end

-- A quest's objective text can be its whole summary paragraph, so
-- that line wraps; without it the tooltip grows as wide as the text.
local function testTooltipLinesObjectiveWraps(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "The Warsong Reports", level = 19, inLog = true, zone = "The Barrens" },
        "Open the Bundle of Reports. Take the Warsong Reports to the Warsong Scout, Warsong Runner, and Warsong Outrider.",
        false
    )
    assert_eq(lines[2].wrap, true, "the objective line wraps")
    assert_eq(lines[1].wrap, nil, "the title line does not wrap")
    assert_eq(lines[3].wrap, nil, "the level line does not wrap")
    assert_eq(lines[4].wrap, nil, "the zone line does not wrap")
end

local function testTooltipLinesFinishedProgressIsGreen(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Berry Picking", level = 9, levelColor = { r = 0.5, g = 0.5, b = 0.5 }, inLog = true },
        "6/12 Raptor Head",
        true
    )
    assert_eq(#lines, 3, "title, progress and level")
    assert_eq(lines[2].text, "6/12 Raptor Head", "the same progress text")
    assert_eq(lines[2].r, 0.1, "green red when finished")
    assert_eq(lines[2].g, 1, "green green when finished")
    assert_eq(lines[2].b, 0.1, "green blue when finished")
    assert_eq(lines[2].wrap, true, "a finished objective line wraps too")
end

local function testTooltipLinesWithoutProgressOrColor(ns, assert_eq)
    -- No objective text and no level color: only the title and the
    -- level show, both plain.
    local lines = Quests.TooltipLines({ title = "Cloth Quota", level = 12, inLog = true }, nil, nil)
    assert_eq(#lines, 2, "title and level, no progress")
    assert_eq(lines[1].text, "Quest: Cloth Quota", "title line")
    assert_eq(lines[2].text, "Level 12", "level line without the difficulty color")
    assert_eq(lines[2].r, 1, "white red")
    assert_eq(lines[2].g, 1, "white green")
    assert_eq(lines[2].b, 1, "white blue")
end

local function testTooltipLinesLoadingTitle(ns, assert_eq)
    -- A quest still loading shows a placeholder title instead of a
    -- name, and an empty title gets the same placeholder.
    local lines = Quests.TooltipLines({ title = nil, inLog = false }, nil, nil)
    assert_eq(lines[1].text, "Quest: (loading)", "nil title shows the loading placeholder")

    local emptyLines = Quests.TooltipLines({ title = "", inLog = false }, nil, nil)
    assert_eq(emptyLines[1].text, "Quest: (loading)", "empty title shows the loading placeholder too")

    local namedLines = Quests.TooltipLines({ title = "Red Linen Goods", inLog = false }, nil, nil)
    assert_eq(namedLines[1].text, "Quest: Red Linen Goods", "a real title is shown as-is")
end

local function testTooltipLinesNotInLog(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Old Task", inLog = false },
        "1/2 Thing",
        false
    )
    assert_eq(#lines, 2, "title and the not-in-log note only")
    assert_eq(lines[1].text, "Quest: Old Task", "title still shows")
    assert_eq(lines[2].text, "Not in your quest log", "outside-the-log note")
    assert_eq(lines[2].r, 0.6, "grey red")
    assert_eq(lines[2].g, 0.6, "grey note")
    assert_eq(lines[2].b, 0.6, "grey blue")
end

local function testTooltipLinesForSeveralQuests(ns, assert_eq)
    -- Quest 101 names linen cloth so its progress shows, quest 202
    -- does not, and the key hint comes once, at the very end.  Both
    -- quests sit under the log header "A Header" (entry 1) so the
    -- zone line shows the fallback heading for each.
    local api = makeApi()
    local index = Quests.BuildIndex(api)
    local lines = Quests.TooltipLinesFor(api, { 101, 202 }, "V", index, 2320)
    assert_eq(#lines, 8, "two quest blocks (title/progress/level/zone each) plus a single key hint")
    assert_eq(lines[1].text, "Quest: Cloth Quota", "first quest's title")
    assert_eq(lines[2].text, "Linen Cloth: 3/10", "first quest's progress")
    assert_eq(lines[3].text, "Level 12", "first quest's level")
    assert_eq(lines[4].text, "Quest log: A Header", "first quest's heading from the log")
    assert_eq(lines[4].r, 0.8, "heading line grey-light red")
    assert_eq(lines[4].g, 0.8, "heading line grey-light green")
    assert_eq(lines[4].b, 0.8, "heading line grey-light blue")
    assert_eq(lines[5].text, "Quest: Berry Picking", "second quest's title")
    assert_eq(lines[6].text, "Level 9", "second quest's level, no progress without a linen hit")
    assert_eq(lines[7].text, "Quest log: A Header", "second quest's heading from the log too")
    assert_eq(lines[8].text, "Ctrl-click or press V: set waypoint", "one key hint, at the end")
    assert_eq(lines[8].r, 0.6, "grey hint")
    assert_eq(lines[8].g, 0.6, "grey hint green")
    assert_eq(lines[8].b, 0.6, "grey hint blue")

    local unbound = Quests.TooltipLinesFor(api, { 202 }, nil, index, 2320)
    assert_eq(#unbound, 4, "title, level, zone and the unbound hint")
    assert_eq(unbound[4].text, "Ctrl-click: set waypoint", "hint without a binding")
    assert_eq(unbound[4].g, 0.6, "grey unbound hint")

    assert_eq(#Quests.TooltipLinesFor(api, {}, "V", index, 2320), 0, "no quest ids, no lines")
    assert_eq(#Quests.TooltipLinesFor(api, nil, "V", index, 2320), 0, "nil quest ids, no lines either")
end

local function testTooltipLinesForCountFirstObjective(ns, assert_eq)
    local api = makeApi({
        GetItemNameByID = function(itemID)
            return itemID == 4000 and "Raptor Head" or nil
        end,
        GetQuestObjectives = function(questID)
            if questID == 101 then
                return { { type = "item", text = "6/12 Raptor Head", finished = false } }
            end
            return {}
        end,
    })
    local index = Quests.BuildIndex(api)
    local lines = Quests.TooltipLinesFor(api, { 101 }, nil, index, 4000)
    assert_eq(#lines, 5, "title, progress, level, zone and the unbound hint")
    assert_eq(lines[2].text, "6/12 Raptor Head", "count-first progress text")
    assert_eq(lines[2].r, 1, "white red")
    assert_eq(lines[2].g, 1, "white green")
    assert_eq(lines[2].b, 1, "white blue")
    assert_eq(lines[3].text, "Level 12", "level line after the progress")
    assert_eq(lines[4].text, "Quest log: A Header", "heading line after the level")
    assert_eq(lines[4].r, 0.8, "heading line grey-light red")
    assert_eq(lines[5].text, "Ctrl-click: set waypoint", "hint without a binding")
    -- A nil index is rebuilt inside the call and answers the same.
    local again = Quests.TooltipLinesFor(api, { 101 }, nil, nil, 4000)
    assert_eq(again[2].text, "6/12 Raptor Head", "the rebuilt index finds the same progress")
end

local function testSendWaypointInCombat(ns, assert_eq)
    local calls = { add = 0, points = 0, set = 0, tracked = 0 }
    local api = makeApi({
        InCombatLockdown = function()
            return true
        end,
        IsAddOnLoaded = function()
            return true
        end,
        TomTom = {
            AddWaypoint = function()
                calls.add = calls.add + 1
                return 1
            end,
        },
        CreatePoint = function()
            calls.points = calls.points + 1
            return {}
        end,
        SetUserWaypoint = function()
            calls.set = calls.set + 1
            return true
        end,
        SetSuperTrackedUserWaypoint = function()
            calls.tracked = calls.tracked + 1
        end,
    })
    assert_eq(Quests.SendWaypoint(api, 202), "combat", "combat blocks the waypoint")
    assert_eq(calls.add, 0, "TomTom never hears of it in combat")
    assert_eq(calls.points, 0, "no point built in combat")
    assert_eq(calls.set, 0, "nothing pinned in combat")
    assert_eq(calls.tracked, 0, "nothing tracked in combat")
end

local function testSendWaypointTomTom(ns, assert_eq)
    local calls = { add = {}, points = 0, set = 0, tracked = 0 }
    local api = makeApi({
        IsAddOnLoaded = function(name)
            return name == "TomTom"
        end,
        CreatePoint = function()
            calls.points = calls.points + 1
            return {}
        end,
        SetUserWaypoint = function()
            calls.set = calls.set + 1
            return true
        end,
        SetSuperTrackedUserWaypoint = function()
            calls.tracked = calls.tracked + 1
        end,
    })
    api.TomTom = {
        AddWaypoint = function(self, mapID, x, y, opts)
            calls.add[#calls.add + 1] = { self = self, mapID = mapID, x = x, y = y, opts = opts }
            return 1
        end,
    }
    assert_eq(Quests.SendWaypoint(api, 202), "tomtom", "TomTom takes the waypoint")
    assert_eq(#calls.add, 1, "one AddWaypoint call")
    local add = calls.add[1]
    assert_eq(add.self, api.TomTom, "called with the colon, self is the TomTom table")
    assert_eq(add.mapID, 84, "the waypoint's map id")
    assert_eq(add.x, 0.5, "the fraction x as received")
    assert_eq(add.y, 0.6, "the fraction y as received")
    assert_eq(add.opts.title, "Berry Picking", "the quest's title")
    assert_eq(add.opts.from, "Mehlo Quests", "the addon tags the waypoint")
    assert_eq(add.opts.persistent, false, "nothing written to TomTom's saved data")
    assert_eq(add.opts.minimap, true, "minimap pin requested")
    assert_eq(add.opts.world, true, "world map pin requested")
    assert_eq(add.opts.crazy, nil, "TomTom's own arrow setting is left alone")
    assert_eq(calls.points, 0, "the Blizzard path never built a point")
    assert_eq(calls.set, 0, "the Blizzard path never pinned")
    assert_eq(calls.tracked, 0, "the Blizzard path never tracked")
end

local function testSendWaypointBlizzard(ns, assert_eq)
    local order = {}
    local calls = { can = {}, create = {}, set = {}, tracked = {} }
    local api = makeApi({
        IsAddOnLoaded = function()
            return false
        end,
        CanSetUserWaypointOnMap = function(mapID)
            order[#order + 1] = "can"
            calls.can[#calls.can + 1] = mapID
            return true
        end,
        CreatePoint = function(mapID, x, y)
            order[#order + 1] = "create"
            calls.create[#calls.create + 1] = { mapID = mapID, x = x, y = y }
            return { mapID = mapID, x = x, y = y }
        end,
        SetUserWaypoint = function(point)
            order[#order + 1] = "set"
            calls.set[#calls.set + 1] = point
            return true
        end,
        SetSuperTrackedUserWaypoint = function(flag)
            order[#order + 1] = "supertrack"
            calls.tracked[#calls.tracked + 1] = flag
        end,
    })
    assert_eq(Quests.SendWaypoint(api, 202), "blizzard", "the Blizzard pin takes the waypoint")
    assert_eq(calls.can[1], 84, "the map is asked first")
    assert_eq(calls.create[1].mapID, 84, "the point's map id")
    assert_eq(calls.create[1].x, 0.5, "the point's x")
    assert_eq(calls.create[1].y, 0.6, "the point's y")
    assert_eq(calls.set[1].mapID, 84, "the built point is what got pinned")
    assert_eq(calls.set[1].x, 0.5, "the built point's x")
    assert_eq(calls.set[1].y, 0.6, "the built point's y")
    assert_eq(calls.tracked[1], true, "the pin is super tracked")
    assert_eq(order[1], "can", "the map check comes first")
    assert_eq(order[2], "create", "create before pin")
    assert_eq(order[3], "set", "pin before tracking")
    assert_eq(order[4], "supertrack", "tracking last")
end

local function testSendWaypointBlizzardWhenTomTomIsBroken(ns, assert_eq)
    local calls = { set = 0, tracked = 0 }
    local recorders = {
        IsAddOnLoaded = function()
            return true
        end,
        CanSetUserWaypointOnMap = function()
            return true
        end,
        CreatePoint = function(mapID, x, y)
            return { mapID = mapID, x = x, y = y }
        end,
        SetUserWaypoint = function()
            calls.set = calls.set + 1
            return true
        end,
        SetSuperTrackedUserWaypoint = function()
            calls.tracked = calls.tracked + 1
        end,
    }
    -- TomTom says it is loaded but lost its AddWaypoint: the Blizzard
    -- path has to take over instead of dying on the broken table.
    local broken = makeApi(recorders)
    broken.TomTom = {}
    assert_eq(Quests.SendWaypoint(broken, 202), "blizzard", "a table without AddWaypoint falls through")
    assert_eq(calls.set, 1, "the Blizzard pin ran for the broken TomTom")

    -- The same when TomTom is not even a table.
    local missing = makeApi(recorders)
    assert_eq(Quests.SendWaypoint(missing, 202), "blizzard", "a nil TomTom falls through too")
    assert_eq(calls.set, 2, "the Blizzard pin ran again")
    assert_eq(calls.tracked, 2, "both runs ended super tracked")
end

local function testSendWaypointNoWaypoint(ns, assert_eq)
    local calls = { add = 0, points = 0, set = 0, tracked = 0 }
    local recorders = {
        IsAddOnLoaded = function()
            return true
        end,
        TomTom = {
            AddWaypoint = function()
                calls.add = calls.add + 1
                return 1
            end,
        },
        CreatePoint = function()
            calls.points = calls.points + 1
            return {}
        end,
        SetUserWaypoint = function()
            calls.set = calls.set + 1
            return true
        end,
        SetSuperTrackedUserWaypoint = function()
            calls.tracked = calls.tracked + 1
        end,
    }
    -- Quest 101 has no next waypoint.
    local none = makeApi(recorders)
    assert_eq(Quests.SendWaypoint(none, 101), "nowaypoint", "no waypoint reported")
    assert_eq(calls.add, 0, "TomTom never heard of it")
    assert_eq(calls.points + calls.set + calls.tracked, 0, "the Blizzard path never ran")

    -- A waypoint whose x is missing is no waypoint either.
    local half = makeApi({
        GetNextWaypoint = function()
            return 84, nil, 0.6
        end,
    })
    for name, value in pairs(recorders) do
        half[name] = value
    end
    assert_eq(Quests.SendWaypoint(half, 202), "nowaypoint", "a nil x is no waypoint")
    assert_eq(calls.add, 0, "still nothing handed to TomTom")
    assert_eq(calls.points + calls.set + calls.tracked, 0, "still nothing on the Blizzard path")
end

local function testSendWaypointNoPin(ns, assert_eq)
    -- (a) The map refuses waypoints on it at all.
    local calls = { can = 0, points = 0, set = 0, tracked = 0 }
    local refused = makeApi({
        IsAddOnLoaded = function()
            return false
        end,
        CanSetUserWaypointOnMap = function()
            calls.can = calls.can + 1
            return false
        end,
        CreatePoint = function()
            calls.points = calls.points + 1
            return {}
        end,
        SetUserWaypoint = function()
            calls.set = calls.set + 1
            return true
        end,
        SetSuperTrackedUserWaypoint = function()
            calls.tracked = calls.tracked + 1
        end,
    })
    assert_eq(Quests.SendWaypoint(refused, 202), "nopin", "the map says no")
    assert_eq(calls.can, 1, "the map was asked once")
    assert_eq(calls.set, 0, "SetUserWaypoint never ran")
    assert_eq(calls.points + calls.tracked, 0, "nothing built or tracked either")

    -- (b) Without the whole Blizzard pin trio there is nothing to do.
    local callsBare = { can = 0 }
    local bare = makeApi({
        IsAddOnLoaded = function()
            return false
        end,
        CanSetUserWaypointOnMap = function()
            callsBare.can = callsBare.can + 1
            return true
        end,
    })
    assert_eq(Quests.SendWaypoint(bare, 202), "nopin", "no pin functions, no pin")
    assert_eq(callsBare.can, 0, "the map is not even asked without the pin functions")

    -- (c) A pin the map will not keep is a failure too.
    local callsFalse = { tracked = 0 }
    local rejected = makeApi({
        IsAddOnLoaded = function()
            return false
        end,
        CanSetUserWaypointOnMap = function()
            return true
        end,
        CreatePoint = function(mapID, x, y)
            return { mapID = mapID, x = x, y = y }
        end,
        SetUserWaypoint = function()
            return false
        end,
        SetSuperTrackedUserWaypoint = function()
            callsFalse.tracked = callsFalse.tracked + 1
        end,
    })
    assert_eq(Quests.SendWaypoint(rejected, 202), "nopin", "a rejected pin reports nopin")
    assert_eq(callsFalse.tracked, 0, "nothing is super tracked after a rejected pin")
end

local function testObjectiveItemNameForms(ns, assert_eq)
    assert_eq(Quests.ObjectiveItemName("6/12 Raptor Head"), "Raptor Head", "count first")
    assert_eq(Quests.ObjectiveItemName("Raptor Head: 6/12"), "Raptor Head", "count last")
    assert_eq(Quests.ObjectiveItemName("Raptor Head"), "Raptor Head", "no count")
end

local function testFindQuestsCountFirstObjective(ns, assert_eq)
    local api = makeApi({
        GetItemNameByID = function(itemID)
            return itemID == 4000 and "Raptor Head" or nil
        end,
        GetQuestObjectives = function(questID)
            if questID == 101 then
                return { { type = "item", text = "6/12 Raptor Head", finished = false } }
            end
            return {}
        end,
    })
    local quests = Quests.FindQuests(api, 4000, nil, nil)
    assert_eq(#quests, 1, "count-first objective text matches the item name")
    assert_eq(quests[1], 101, "the raptor quest")
end

local function testCompartmentLinesWithoutHover(ns, assert_eq)
    local lines = Quests.CompartmentLines(nil, nil)
    assert_eq(#lines, 3, "title, click line and key line")
    assert_eq(lines[1].text, "Mehlo Quests", "tooltip title")
    assert_eq(lines[1].r, 1, "gold red")
    assert_eq(lines[1].g, 0.82, "gold green")
    assert_eq(lines[1].b, 0, "gold blue")
    assert_eq(lines[2].text, "Click: waypoint for the last quest item you hovered", "what to do before any hover")
    assert_eq(lines[2].r, 0.6, "grey red")
    assert_eq(lines[2].g, 0.6, "grey green")
    assert_eq(lines[2].b, 0.6, "grey blue")
    assert_eq(lines[3].text, "Key: not set (Key Bindings > AddOns)", "the unbound key line")
    assert_eq(lines[3].r, 0.6, "grey key red")
    assert_eq(lines[3].g, 0.6, "grey key green")
    assert_eq(lines[3].b, 0.6, "grey key blue")

    -- A set key with no hover changes only the key line.
    local keyed = Quests.CompartmentLines(nil, "V")
    assert_eq(#keyed, 3, "still three lines with only a key")
    assert_eq(keyed[2].text, "Click: waypoint for the last quest item you hovered", "the click line keeps its no-hover text")
    assert_eq(keyed[3].text, "Key: V on a quest item", "the key line names the binding")
end

local function testCompartmentLinesWithHover(ns, assert_eq)
    local lines = Quests.CompartmentLines("Berry Picking", "V")
    assert_eq(#lines, 3, "title, click line and key line")
    assert_eq(lines[1].text, "Mehlo Quests", "tooltip title")
    assert_eq(lines[2].text, "Click: set a waypoint for Berry Picking", "click line names the quest")
    assert_eq(lines[2].r, 1, "white red")
    assert_eq(lines[2].g, 1, "white green")
    assert_eq(lines[2].b, 1, "white blue")
    assert_eq(lines[3].text, "Key: V on a quest item", "the key line names the binding")
    assert_eq(lines[3].r, 0.6, "grey key red")
    assert_eq(lines[3].g, 0.6, "grey key green")
    assert_eq(lines[3].b, 0.6, "grey key blue")

    -- A hover without a key falls back to the unbound key line.
    local unbound = Quests.CompartmentLines("Berry Picking", nil)
    assert_eq(#unbound, 3, "still three lines with only a hover")
    assert_eq(unbound[2].text, "Click: set a waypoint for Berry Picking", "the click line keeps the quest name")
    assert_eq(unbound[2].g, 1, "white click line")
    assert_eq(unbound[3].text, "Key: not set (Key Bindings > AddOns)", "the unbound key line")
end

local function testRememberHovered(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    local questID, title = Quests.LastHovered()
    assert_eq(questID, 202, "the remembered quest id")
    assert_eq(title, "Berry Picking", "the remembered title")
    Quests.RememberHovered(nil, nil)
    questID, title = Quests.LastHovered()
    assert_eq(questID, nil, "forgetting clears the quest id")
    assert_eq(title, nil, "forgetting clears the title")
end

local function testCompartmentClickWithoutHover(ns, assert_eq)
    Quests.RememberHovered(nil, nil)
    local calls = { messages = {}, tracked = {} }
    local realPrint = _G.print
    _G.print = function(message)
        calls.messages[#calls.messages + 1] = message
    end
    _G.C_SuperTrack = {
        SetSuperTrackedUserWaypoint = function(flag)
            calls.tracked[#calls.tracked + 1] = flag
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = realPrint
    _G.C_SuperTrack = nil
    assert_eq(#calls.messages, 1, "one chat line")
    assert_eq(calls.messages[1], "Mehlo Quests: hover a quest item in your bags first.", "the hover hint")
    assert_eq(#calls.tracked, 0, "no user waypoint tracking without a hovered quest")
end

local function testCompartmentClickAfterHover(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    local calls = { messages = {}, tracked = {} }
    local realPrint = _G.print
    _G.print = function(message)
        calls.messages[#calls.messages + 1] = message
    end
    _G.C_SuperTrack = {
        SetSuperTrackedUserWaypoint = function(flag)
            calls.tracked[#calls.tracked + 1] = flag
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = realPrint
    _G.C_SuperTrack = nil
    assert_eq(#calls.messages, 1, "one chat line")
    assert_eq(calls.messages[1], "Mehlo Quests: no map point for this quest yet.", "the same no-waypoint line the key binding prints")
    assert_eq(#calls.tracked, 0, "no user waypoint tracking for a quest with no map point")
end

local function testCompartmentEnterAndLeave(ns, assert_eq)
    Quests.RememberHovered(101, "Cloth Quota")
    local calls = { lines = {}, shown = 0, hidden = 0, owner = {} }
    local realTooltip = _G.GameTooltip
    _G.GameTooltip = {
        SetOwner = function(_, button, anchor)
            calls.owner = { button = button, anchor = anchor }
        end,
        SetText = function(_, text)
            calls.title = text
        end,
        AddLine = function(_, text, r, g, b)
            calls.lines[#calls.lines + 1] = { text = text, r = r, g = g, b = b }
        end,
        Show = function()
            calls.shown = calls.shown + 1
        end,
        Hide = function()
            calls.hidden = calls.hidden + 1
        end,
    }
    _G.MehloQuests_OnCompartmentEnter("MehloQuests", "menuButton")
    _G.MehloQuests_OnCompartmentLeave()
    _G.GameTooltip = realTooltip
    assert_eq(calls.title, "Mehlo Quests", "tooltip titled")
    assert_eq(calls.owner.button, "menuButton", "owned by the menu button")
    assert_eq(calls.owner.anchor, "ANCHOR_LEFT", "anchor left")
    -- GetBindingKey is not a function here, so the key line is the
    -- unbound one and the enter shows exactly two lines.
    assert_eq(#calls.lines, 2, "click line and key line")
    assert_eq(calls.lines[1].text, "Click: set a waypoint for Cloth Quota", "click line names the remembered quest")
    assert_eq(calls.lines[1].r, 1, "white click red")
    assert_eq(calls.lines[1].g, 1, "white click green")
    assert_eq(calls.lines[1].b, 1, "white click blue")
    assert_eq(calls.lines[2].text, "Key: not set (Key Bindings > AddOns)", "the unbound key line")
    assert_eq(calls.lines[2].g, 0.6, "grey key line")
    assert_eq(calls.shown, 1, "tooltip shown")
    assert_eq(calls.hidden, 1, "leave hides the tooltip")
end

local function testCompartmentEnterNamesTheBoundKey(ns, assert_eq)
    Quests.RememberHovered(101, "Cloth Quota")
    -- The enter handler reads the global GetBindingKey, so the real
    -- global is saved and put back for the later tests.
    local savedBindingKey = _G.GetBindingKey
    _G.GetBindingKey = function(name)
        return name == "MEHLOQUESTS_SHOWMAP" and "V" or nil
    end
    local calls = { lines = {} }
    local realTooltip = _G.GameTooltip
    _G.GameTooltip = {
        SetOwner = function() end,
        SetText = function(_, text)
            calls.title = text
        end,
        AddLine = function(_, text, r, g, b)
            calls.lines[#calls.lines + 1] = { text = text, r = r, g = g, b = b }
        end,
        Show = function() end,
        Hide = function() end,
    }
    _G.MehloQuests_OnCompartmentEnter("MehloQuests", "menuButton")
    _G.GameTooltip = realTooltip
    _G.GetBindingKey = savedBindingKey
    assert_eq(calls.title, "Mehlo Quests", "tooltip titled")
    assert_eq(calls.lines[1].text, "Click: set a waypoint for Cloth Quota", "click line names the remembered quest")
    assert_eq(calls.lines[2].text, "Key: V on a quest item", "the key line names the bound key")
    assert_eq(calls.lines[2].g, 0.6, "grey key line")
end

-- The quest-log events reach the addon's own handler through the
-- frameCalls wiring captured at load time; the frame itself is just a
-- dummy self, as WoW passes the frame first.
local function fireLogEvent(event, questID)
    frameCalls.scripts.OnEvent(frameCalls, event, questID)
end

local function testQuestTurnedInForgetsHover(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    fireLogEvent("QUEST_TURNED_IN", 202)
    local questID, title = Quests.LastHovered()
    assert_eq(questID, nil, "a turned-in quest is forgotten")
    assert_eq(title, nil, "its title goes with it")
    Quests.ForgetHovered()
end

local function testQuestRemovedKeepsOrForgetsHover(ns, assert_eq)
    -- Another quest leaving the log changes nothing about the hover.
    Quests.RememberHovered(202, "Berry Picking")
    fireLogEvent("QUEST_REMOVED", 101)
    local questID, title = Quests.LastHovered()
    assert_eq(questID, 202, "a removed quest id that is not the remembered one keeps it")
    assert_eq(title, "Berry Picking", "the remembered title stays too")
    -- The remembered quest itself being removed forgets it.
    fireLogEvent("QUEST_REMOVED", 202)
    questID, title = Quests.LastHovered()
    assert_eq(questID, nil, "the removed quest is forgotten")
    assert_eq(title, nil, "its title goes with it")
end

local function testCompartmentClickWhenQuestGone(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    local realQuestLog = _G.C_QuestLog
    _G.C_QuestLog = {
        GetLogIndexForQuestID = function()
            return nil
        end,
    }
    local calls = { messages = {}, tracked = {} }
    local realPrint = _G.print
    _G.print = function(message)
        calls.messages[#calls.messages + 1] = message
    end
    _G.C_SuperTrack = {
        SetSuperTrackedUserWaypoint = function(flag)
            calls.tracked[#calls.tracked + 1] = flag
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = realPrint
    _G.C_SuperTrack = nil
    _G.C_QuestLog = realQuestLog
    assert_eq(#calls.messages, 1, "one chat line")
    assert_eq(calls.messages[1], "Mehlo Quests: hover a quest item in your bags first.", "the hover hint, not a map attempt")
    assert_eq(#calls.tracked, 0, "no user waypoint tracking for a quest outside the log")
    local questID = Quests.LastHovered()
    assert_eq(questID, nil, "the gone quest is forgotten")
end

local function testCompartmentClickSetsWaypointThroughTomTom(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    -- Every global the click handler may read is saved here and put
    -- back at the end, so later tests see the plain environment again.
    local savedPrint = _G.print
    local savedQuestLog = _G.C_QuestLog
    local savedAddOns = _G.C_AddOns
    local savedTomTom = _G.TomTom
    local adds = {}
    local messages = {}
    _G.print = function(message)
        messages[#messages + 1] = message
    end
    _G.C_QuestLog = {
        GetNextWaypoint = function()
            return 84, 0.5, 0.6
        end,
        GetTitleForQuestID = function()
            return "Berry Picking"
        end,
        GetLogIndexForQuestID = function()
            return 1
        end,
    }
    _G.C_AddOns = {
        IsAddOnLoaded = function(name)
            return name == "TomTom"
        end,
    }
    _G.TomTom = {
        AddWaypoint = function(self, mapID, x, y, opts)
            adds[#adds + 1] = { self = self, mapID = mapID, x = x, y = y, opts = opts }
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = savedPrint
    _G.TomTom = savedTomTom
    _G.C_AddOns = savedAddOns
    _G.C_QuestLog = savedQuestLog
    assert_eq(#adds, 1, "one AddWaypoint call")
    assert_eq(adds[1].mapID, 84, "the waypoint's map id")
    assert_eq(adds[1].x, 0.5, "the fraction x")
    assert_eq(adds[1].y, 0.6, "the fraction y")
    assert_eq(adds[1].opts.title, "Berry Picking", "the quest's title in the options")
    assert_eq(#messages, 0, "a set waypoint prints nothing")
end

local function testCompartmentClickSetsBlizzardPin(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    -- Every global the click handler may read is saved here and put
    -- back at the end, so later tests see the plain environment again.
    local savedPrint = _G.print
    local savedQuestLog = _G.C_QuestLog
    local savedAddOns = _G.C_AddOns
    local savedTomTom = _G.TomTom
    local savedUiMapPoint = _G.UiMapPoint
    local savedMap = _G.C_Map
    local savedSuperTrack = _G.C_SuperTrack
    local messages = {}
    local pins = {}
    local tracked = {}
    _G.print = function(message)
        messages[#messages + 1] = message
    end
    _G.C_QuestLog = {
        GetNextWaypoint = function()
            return 84, 0.5, 0.6
        end,
        GetTitleForQuestID = function()
            return "Berry Picking"
        end,
        GetLogIndexForQuestID = function()
            return 1
        end,
    }
    _G.C_AddOns = {
        IsAddOnLoaded = function()
            return false
        end,
    }
    _G.TomTom = nil
    _G.UiMapPoint = {
        CreateFromCoordinates = function(mapID, x, y)
            return { mapID = mapID, x = x, y = y }
        end,
    }
    _G.C_Map = {
        CanSetUserWaypointOnMap = function()
            return true
        end,
        SetUserWaypoint = function(point)
            pins[#pins + 1] = point
            return true
        end,
    }
    _G.C_SuperTrack = {
        SetSuperTrackedUserWaypoint = function(flag)
            tracked[#tracked + 1] = flag
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = savedPrint
    _G.C_SuperTrack = savedSuperTrack
    _G.C_Map = savedMap
    _G.UiMapPoint = savedUiMapPoint
    _G.TomTom = savedTomTom
    _G.C_AddOns = savedAddOns
    _G.C_QuestLog = savedQuestLog
    assert_eq(#pins, 1, "one SetUserWaypoint call")
    assert_eq(pins[1].mapID, 84, "the pin's map id")
    assert_eq(pins[1].x, 0.5, "the pin's x")
    assert_eq(pins[1].y, 0.6, "the pin's y")
    assert_eq(tracked[1], true, "the pin is super tracked")
    assert_eq(#messages, 0, "a set pin prints nothing")
end

local function testKeyHandlerWithoutHoverIsSilent(ns, assert_eq)
    Quests.RememberHovered(nil, nil)
    local realTooltip = _G.GameTooltip
    _G.GameTooltip = nil
    local messages = {}
    local realPrint = _G.print
    _G.print = function(message)
        messages[#messages + 1] = message
    end
    local ok, err = pcall(_G.MehloQuests_ShowHovered)
    _G.print = realPrint
    _G.GameTooltip = realTooltip
    assert_eq(ok, true, "the key handler runs without a tooltip object")
    assert_eq(err, nil, "no error surfaced")
    assert_eq(#messages, 0, "nothing hovered, nothing printed")
end

local function testCompartmentEnterWhenQuestGone(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    local realQuestLog = _G.C_QuestLog
    _G.C_QuestLog = {
        GetLogIndexForQuestID = function()
            return nil
        end,
    }
    local calls = { lines = {}, shown = 0, hidden = 0 }
    local realTooltip = _G.GameTooltip
    _G.GameTooltip = {
        SetOwner = function() end,
        SetText = function(_, text)
            calls.title = text
        end,
        AddLine = function(_, text, r, g, b)
            calls.lines[#calls.lines + 1] = { text = text, r = r, g = g, b = b }
        end,
        Show = function()
            calls.shown = calls.shown + 1
        end,
        Hide = function()
            calls.hidden = calls.hidden + 1
        end,
    }
    _G.MehloQuests_OnCompartmentEnter("MehloQuests", "menuButton")
    _G.GameTooltip = realTooltip
    _G.C_QuestLog = realQuestLog
    assert_eq(calls.title, "Mehlo Quests", "tooltip still titled")
    assert_eq(calls.lines[1].text, "Click: waypoint for the last quest item you hovered", "the no-hover click line")
    assert_eq(calls.lines[1].g, 0.6, "grey click line")
    assert_eq(calls.lines[2].text, "Key: not set (Key Bindings > AddOns)", "the unbound key line")
    assert_eq(calls.shown, 1, "tooltip shown")
    local questID = Quests.LastHovered()
    assert_eq(questID, nil, "the gone quest is forgotten")
end

-- The saved-setting tests need a Settings API that records what
-- RegisterSettings does with it, so one fake is built here and every
-- registration test installs a fresh copy and restores the globals.
local function makeFakeSettings()
    local fake = {
        settingArgs = {},
        checkboxArgs = {},
        registered = {},
    }
    function fake.RegisterVerticalLayoutCategory(name)
        fake.categoryName = name
        return { name = name }
    end
    function fake.RegisterAddOnSetting(category, variable, key, tbl, varType, label, default)
        fake.settingArgs[#fake.settingArgs + 1] = {
            category = category,
            variable = variable,
            key = key,
            tbl = tbl,
            varType = varType,
            label = label,
            default = default,
        }
        fake.setting = { key = key }
        return fake.setting
    end
    function fake.CreateCheckbox(category, setting, tooltip)
        fake.checkboxArgs[#fake.checkboxArgs + 1] = {
            category = category,
            setting = setting,
            tooltip = tooltip,
        }
        return {}
    end
    function fake.RegisterAddOnCategory(category)
        fake.registered[#fake.registered + 1] = category
    end
    return fake
end

local function testEnsureDBRepairsAndDefaults(ns, assert_eq)
    local db = Quests.EnsureDB(nil)
    assert_eq(type(db), "table", "a nil save becomes a table")
    assert_eq(db.version, 1, "a nil save gets version 1")
    assert_eq(db.settings.tooltip, true, "a nil save gets the tooltip default")

    db = Quests.EnsureDB("junk")
    assert_eq(type(db), "table", "a string save becomes a table")
    assert_eq(db.version, 1, "a string save gets version 1")
    assert_eq(db.settings.tooltip, true, "a string save gets the tooltip default")

    db = Quests.EnsureDB({ settings = "x" })
    assert_eq(type(db.settings), "table", "a string settings block is repaired")
    assert_eq(db.settings.tooltip, true, "repaired settings default to the tooltip on")

    db = Quests.EnsureDB({ settings = { tooltip = false } })
    assert_eq(db.settings.tooltip, false, "an explicit false is kept")

    db = Quests.EnsureDB({ settings = { tooltip = "yes" } })
    assert_eq(db.settings.tooltip, true, "a string tooltip is repaired to true")

    db = Quests.EnsureDB({ settings = { tooltip = 0 } })
    assert_eq(db.settings.tooltip, true, "a number tooltip is repaired to true")

    db = Quests.EnsureDB({ version = "2" })
    assert_eq(db.version, 1, "a string version is repaired to 1")

    db = Quests.EnsureDB({ version = 3 })
    assert_eq(db.version, 3, "a number version is kept")

    db = Quests.EnsureDB({ settings = { tooltip = true, extra = 5 } })
    assert_eq(db.settings.extra, nil, "unknown settings keys are dropped")
end

local function testEnsureDBIsIdempotent(ns, assert_eq)
    local once = Quests.EnsureDB({ settings = { tooltip = false }, version = 2 })
    local twice = Quests.EnsureDB(once)
    assert_eq(rawequal(twice, once), true, "the second load returns the same table")
    assert_eq(twice.settings.tooltip, false, "the kept false survives the second load")
    assert_eq(twice.version, 2, "the kept version survives the second load")

    -- A second pass over the defaults still yields the defaults.
    local again = Quests.EnsureDB(Quests.EnsureDB(nil))
    assert_eq(again.settings.tooltip, true, "a doubled nil save keeps the tooltip default")
    assert_eq(again.version, 1, "a doubled nil save keeps version 1")
end

local function testCorruptedSaveStillRepairs(ns, assert_eq)
    local corrupted = {
        5,
        true,
        function() end,
        { settings = { tooltip = {} } },
        { settings = true, version = {} },
    }
    for i, broken in ipairs(corrupted) do
        local saved = Quests.EnsureDB(broken)
        assert_eq(type(saved), "table", "corrupted save " .. i .. " still becomes a table")
        assert_eq(type(saved.settings), "table", "corrupted save " .. i .. " still gets settings")
        assert_eq(type(saved.settings.tooltip), "boolean", "corrupted save " .. i .. " gets a boolean tooltip")
        assert_eq(type(saved.version), "number", "corrupted save " .. i .. " gets a number version")
    end
end

local function testTooltipEnabled(ns, assert_eq)
    assert_eq(Quests.TooltipEnabled(nil), true, "no save means the tooltip shows")
    assert_eq(Quests.TooltipEnabled({}), true, "an empty save means the tooltip shows")
    assert_eq(Quests.TooltipEnabled({ settings = "bad" }), true, "a malformed settings block shows it")
    assert_eq(Quests.TooltipEnabled({ settings = { tooltip = true } }), true, "an explicit true shows it")
    assert_eq(Quests.TooltipEnabled({ settings = { tooltip = false } }), false, "an explicit false hides it")
    assert_eq(Quests.TooltipEnabled({ settings = { tooltip = "no" } }), true, "only an explicit false hides it")
end

local function testCheckboxLabelFitsThePanel(ns, assert_eq)
    assert_eq(type(Quests.CHECKBOX.label), "string", "the checkbox label is a string")
    assert_eq(#Quests.CHECKBOX.label <= 28, true, "the label fits the panel")
    assert_eq(Quests.CHECKBOX.key, "tooltip", "the checkbox keys the tooltip setting")
    assert_eq(Quests.CHECKBOX.variable, "MEHLOQUESTS_SHOW_TOOLTIP", "the checkbox names the saved variable")
    assert_eq(type(Quests.CHECKBOX.tooltip), "string", "the checkbox tooltip is a string")
    assert_eq(#Quests.CHECKBOX.tooltip > 0, true, "the checkbox tooltip is not empty")
end

local function testRegisterSettingsBuildsOneCheckbox(ns, assert_eq)
    local realSettings = _G.Settings
    local realDB = _G.MehloQuestsDB
    local fake = makeFakeSettings()
    local installedDB = { settings = { tooltip = false } }
    _G.Settings = fake
    _G.MehloQuestsDB = installedDB
    local category = Quests.RegisterSettings()
    local savedDB = _G.MehloQuestsDB
    _G.Settings = realSettings
    _G.MehloQuestsDB = realDB
    assert_eq(type(category), "table", "RegisterSettings returns the category")
    assert_eq(fake.categoryName, "Mehlo Quests", "the category is named for the addon")
    assert_eq(rawequal(savedDB, installedDB), true, "the saved variable is the EnsureDB'd table")
    assert_eq(savedDB.version, 1, "the saved variable carries the defaults version")
    assert_eq(#fake.settingArgs, 1, "one setting is registered")
    local args = fake.settingArgs[1]
    assert_eq(args.variable, "MEHLOQUESTS_SHOW_TOOLTIP", "the setting is bound to the saved variable")
    assert_eq(args.key, "tooltip", "the setting's key is the checkbox key")
    assert_eq(args.varType, "boolean", "the setting is a boolean")
    assert_eq(args.label, "Quest line in item tooltips", "the setting's label")
    assert_eq(args.default, true, "the setting defaults to on")
    assert_eq(rawequal(args.tbl, installedDB.settings), true, "the setting writes into the saved settings table")
    assert_eq(args.tbl.tooltip, false, "the saved false survives into the settings table")
    assert_eq(#fake.checkboxArgs, 1, "one checkbox is built")
    assert_eq(rawequal(fake.checkboxArgs[1].category, category), true, "the checkbox sits in the category")
    assert_eq(rawequal(fake.checkboxArgs[1].setting, fake.setting), true, "the checkbox uses the registered setting")
    assert_eq(fake.checkboxArgs[1].tooltip, Quests.CHECKBOX.tooltip, "the checkbox carries the tooltip text")
    assert_eq(#fake.registered, 1, "the category is registered once")
    assert_eq(rawequal(fake.registered[1], category), true, "the category itself is registered")
end

local function testRegisterSettingsWithoutTheApi(ns, assert_eq)
    local realSettings = _G.Settings
    local realDB = _G.MehloQuestsDB
    _G.Settings = nil
    _G.MehloQuestsDB = { settings = { tooltip = true } }
    local ok, result = pcall(Quests.RegisterSettings)
    _G.Settings = realSettings
    _G.MehloQuestsDB = realDB
    assert_eq(ok, true, "RegisterSettings runs without the Settings API")
    assert_eq(result, nil, "no Settings API, no category")
end

local function testLoginRegistersSettings(ns, assert_eq)
    local registered = {}
    for _, event in ipairs(frameCalls.events) do
        registered[event] = true
    end
    assert_eq(registered.PLAYER_LOGIN, true, "login is among the registered events")

    local realSettings = _G.Settings
    local realDB = _G.MehloQuestsDB
    local fake = makeFakeSettings()
    _G.Settings = fake
    _G.MehloQuestsDB = { settings = { tooltip = false } }
    frameCalls.scripts.OnEvent(frameCalls, "PLAYER_LOGIN")
    assert_eq(#fake.registered, 1, "login registers the category once")
    -- The quest-log events only clear the index, they never touch the
    -- settings panel.
    frameCalls.scripts.OnEvent(frameCalls, "QUEST_LOG_UPDATE")
    assert_eq(#fake.registered, 1, "another event registers nothing")
    _G.Settings = realSettings
    _G.MehloQuestsDB = realDB
end

-- The tooltip callback is exposed for the tests, so it can be called
-- directly with a fake tooltip instead of through Blizzard's post
-- call machinery.
local function makeHoverTooltip(lines)
    return {
        GetOwner = function()
            return {
                GetBagID = function()
                    return 0
                end,
                GetID = function()
                    return 3
                end,
            }
        end,
        AddLine = function(_, text, r, g, b, wrap)
            lines[#lines + 1] = { text = text, r = r, g = g, b = b, wrap = wrap }
        end,
    }
end

-- The callback reads the game globals through buildApi, so every
-- global it may touch is swapped here and put back afterwards. The
-- quest-log index is cached inside Core.lua, so the log event fires
-- once to clear it before fn runs.
local function withTooltipGlobals(fn)
    local saved = {
        container = _G.C_Container,
        item = _G.C_Item,
        questLog = _G.C_QuestLog,
        difficultyColor = _G.GetQuestDifficultyColor,
        bindingKey = _G.GetBindingKey,
        gameTooltip = _G.GameTooltip,
        db = _G.MehloQuestsDB,
    }
    _G.C_Container = {
        GetContainerItemQuestInfo = function()
            return { questID = 101 }
        end,
    }
    _G.C_Item = {
        GetItemNameByID = function()
            return "Linen Cloth"
        end,
    }
    _G.C_QuestLog = {
        GetNumQuestLogEntries = function()
            return 2
        end,
        GetInfo = function(i)
            return ({
                { questID = 303, title = "Mage", isHeader = true },
                { questID = 101, title = "Cloth Quota", isHeader = false, level = 12 },
            })[i]
        end,
        GetQuestObjectives = function()
            return { { type = "item", text = "3/10 Linen Cloth", finished = false } }
        end,
        GetTitleForQuestID = function()
            return "Cloth Quota"
        end,
        GetLogIndexForQuestID = function()
            return 2
        end,
    }
    _G.GetQuestDifficultyColor = function()
        return { r = 1, g = 0.5, b = 0.25 }
    end
    _G.GetBindingKey = nil
    frameCalls.scripts.OnEvent(frameCalls, "QUEST_LOG_UPDATE")
    fn()
    _G.C_Container = saved.container
    _G.C_Item = saved.item
    _G.C_QuestLog = saved.questLog
    _G.GetQuestDifficultyColor = saved.difficultyColor
    _G.GetBindingKey = saved.bindingKey
    _G.GameTooltip = saved.gameTooltip
    _G.MehloQuestsDB = saved.db
end

local function testTooltipPostCallIsRegistered(ns, assert_eq)
    assert_eq(#postCalls, 1, "exactly one post call registered at load")
    assert_eq(postCalls[1].dataType, 23, "the item tooltip data type")
    assert_eq(postCalls[1].callback, Quests.OnItemTooltip, "the callback is the exposed handler")
end

local function testItemTooltipAddsQuestBlock(ns, assert_eq)
    withTooltipGlobals(function()
        local lines = {}
        local tooltip = makeHoverTooltip(lines)
        _G.GameTooltip = tooltip
        _G.MehloQuestsDB = { settings = { tooltip = true } }
        Quests.OnItemTooltip(tooltip, { id = 2320 })
        -- Zone comes from the quest log header "Mage" (entry 1)
        -- above quest 101 (entry 2).
        assert_eq(#lines, 6, "spacer, title, progress, level, heading and hint")
        assert_eq(lines[1].text, " ", "a blank spacer first")
        assert_eq(lines[2].text, "Quest: Cloth Quota", "the quest's title")
        assert_eq(lines[2].r, 1, "gold title red")
        assert_eq(lines[2].g, 0.82, "gold title green")
        assert_eq(lines[2].b, 0, "gold title blue")
        assert_eq(lines[3].text, "3/10 Linen Cloth", "the objective's own progress")
        assert_eq(lines[3].r, 1, "white progress red")
        assert_eq(lines[3].g, 1, "white progress green")
        assert_eq(lines[3].b, 1, "white progress blue")
        assert_eq(lines[4].text, "Level 12", "the quest's level")
        assert_eq(lines[4].r, 1, "difficulty red")
        assert_eq(lines[4].g, 0.5, "difficulty green")
        assert_eq(lines[4].b, 0.25, "difficulty blue")
        assert_eq(lines[5].text, "Quest log: Mage", "heading from the quest log (class name)")
        assert_eq(lines[5].r, 0.8, "heading line grey-light red")
        assert_eq(lines[5].g, 0.8, "heading line grey-light green")
        assert_eq(lines[5].b, 0.8, "heading line grey-light blue")
        assert_eq(lines[6].text, "Ctrl-click: set waypoint", "the unbound hint")
        local questID, title = Quests.LastHovered()
        assert_eq(questID, 101, "the hovered quest id is remembered")
        assert_eq(title, "Cloth Quota", "the hovered title is remembered")
    end)
end

local function testItemTooltipWrapsObjectiveLine(ns, assert_eq)
    withTooltipGlobals(function()
        local lines = {}
        local tooltip = makeHoverTooltip(lines)
        _G.GameTooltip = tooltip
        _G.MehloQuestsDB = { settings = { tooltip = true } }
        Quests.OnItemTooltip(tooltip, { id = 2320 })
        assert_eq(lines[3].text, "3/10 Linen Cloth", "the objective line")
        assert_eq(lines[3].wrap, true, "the objective line is added with wrap on")
        assert_eq(lines[2].wrap, nil, "the title is added without wrap")
        assert_eq(lines[6].wrap, nil, "the hint is added without wrap")
    end)
end

local function testItemTooltipSettingOffAddsNothingButRemembers(ns, assert_eq)
    withTooltipGlobals(function()
        local lines = {}
        local tooltip = makeHoverTooltip(lines)
        _G.GameTooltip = tooltip
        _G.MehloQuestsDB = { settings = { tooltip = false } }
        Quests.RememberHovered(nil, nil)
        Quests.OnItemTooltip(tooltip, { id = 2320 })
        assert_eq(#lines, 0, "the setting off adds no line")
        local questID, title = Quests.LastHovered()
        assert_eq(questID, 101, "the key still has a quest to use")
        assert_eq(title, "Cloth Quota", "the key still has a title to use")
    end)
end

local function testItemTooltipIgnoresOtherTooltips(ns, assert_eq)
    withTooltipGlobals(function()
        Quests.RememberHovered(nil, nil)
        local lines = {}
        local tooltip = makeHoverTooltip(lines)
        _G.GameTooltip = tooltip
        _G.MehloQuestsDB = { settings = { tooltip = true } }
        -- A tooltip that is not GameTooltip is ignored entirely.
        local other = makeHoverTooltip({})
        Quests.OnItemTooltip(other, { id = 2320 })
        assert_eq(#lines, 0, "a foreign tooltip adds nothing")
        local questID, title = Quests.LastHovered()
        assert_eq(questID, nil, "a foreign tooltip remembers nothing")
        assert_eq(title, nil, "no title from a foreign tooltip either")
        -- Data without a numeric id is no item hover at all.
        Quests.OnItemTooltip(tooltip, { title = "no id here" })
        assert_eq(#lines, 0, "data without an id adds nothing")
        questID, title = Quests.LastHovered()
        assert_eq(questID, nil, "data without an id remembers nothing")
        assert_eq(title, nil, "and no title either")
    end)
end

local function testItemTooltipRepairsACorruptedSave(ns, assert_eq)
    withTooltipGlobals(function()
        local lines = {}
        local tooltip = makeHoverTooltip(lines)
        _G.GameTooltip = tooltip
        _G.MehloQuestsDB = "junk"
        local ok = pcall(Quests.OnItemTooltip, tooltip, { id = 2320 })
        assert_eq(ok, true, "a corrupted save does not break the callback")
        assert_eq(#lines, 6, "the default-on block still shows (title, progress, level, zone, hint)")
        local db = _G.MehloQuestsDB
        assert_eq(type(db), "table", "the save was repaired in place")
        assert_eq(db.settings.tooltip, true, "the repaired tooltip defaults to on")
    end)
end

-- The hint wording changed: tests updated for the Ctrl-click line are
-- listed here: testTooltipLinesForSeveralQuests, testTooltipLinesForCountFirstObjective,
-- testItemTooltipAddsQuestBlock.

local function testHookRegistered(ns, assert_eq)
    -- During the single load at the top of this file, hooksecurefunc was
    -- stubbed and both it and HandleModifiedItemClick existed, so the
    -- hook was registered once.
    assert_eq(#hookCalls, 1, "exactly one hooksecurefunc call at load")
    assert_eq(hookCalls[1].name, "HandleModifiedItemClick", "hooked on HandleModifiedItemClick")
    assert_eq(type(hookCalls[1].handler), "function", "hooked with a function handler")
    assert_eq(hookCalls[1].handler, Quests.OnModifiedItemClick, "the handler is the exposed one")
end

local function testNoHookWhenMissing(ns, assert_eq)
    -- Load Core.lua into a fresh namespace with hooksecurefunc=nil
    -- so the guard skips registration entirely.
    local savedPostCalls = postCalls
    local savedTooltip = _G.TooltipDataProcessor
    local savedEnumType = _G.Enum
    local savedCreateFrame = _G.CreateFrame
    local savedHook = _G.hooksecurefunc
    local savedHandle = _G.HandleModifiedItemClick
    _G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
    _G.TooltipDataProcessor = nil
    _G.Enum = nil
    _G.hooksecurefunc = nil
    _G.HandleModifiedItemClick = nil
    local ns3 = {}
    local chunk = loadfile("MehloQuests/Core.lua")
    assert(chunk, "cannot load MehloQuests/Core.lua")
    chunk("MehloQuests", ns3)
    _G.CreateFrame = savedCreateFrame
    _G.TooltipDataProcessor = savedTooltip
    _G.Enum = savedEnumType
    _G.hooksecurefunc = savedHook
    _G.HandleModifiedItemClick = savedHandle
    -- No hooksecurefunc call happened during this load because the
    -- guard was skipped. The hookCalls table from the first load
    -- keeps its single entry and nothing else.
    assert_eq(#hookCalls, 1, "loading with no hooksecurefunc registers nothing extra")
    -- The module still loads and exposes Quests.
    assert_eq(type(ns3.Quests), "table", "Core.lua loads without hooksecurefunc")
    assert_eq(type(ns3.Quests.OnModifiedItemClick), "function", "the handler is still exposed")
end

-- Helper: set up globals so Quests.OnModifiedItemClick can read a
-- hovered quest item and call through to SendWaypoint. The callbacks
-- record what happened instead of executing the real path. The
-- returned env.SetUserWaypointCalls counter tracks how many times
-- C_Map.SetUserWaypoint was invoked by the addon.
--
-- The stubs match the same pattern as withTooltipGlobals: the tooltip
-- owner (bag 0, slot 3) and quest-log stubs make the hovered item
-- resolve to quest 101 ("Cloth Quota") with a waypoint on map 84.
local function withCtrlClickGlobals(ctrlFn, shiftFn, questHasWaypoint, fn)
    local savedTooltip = _G.GameTooltip
    local savedModifiedClick = _G.IsModifiedClick
    local savedControlKey = _G.IsControlKeyDown
    local savedShiftKey = _G.IsShiftKeyDown
    local savedContainer = _G.C_Container
    local savedItem = _G.C_Item
    local savedQuestLog = _G.C_QuestLog
    local savedMap = _G.C_Map
    local savedSuperTrack = _G.C_SuperTrack
    local savedAddOns = _G.C_AddOns
    local savedTomTom = _G.TomTom
    local savedUiMapPoint = _G.UiMapPoint
    local savedMehloQuestsDB = _G.MehloQuestsDB

    local setUserWaypointCalls = 0

    _G.GameTooltip = {
        IsShown = function() return true end,
        GetOwner = function()
            return {
                GetBagID = function() return 0 end,
                GetID = function() return 3 end,
                IsMouseOver = function() return true end,
            }
        end,
        GetPrimaryTooltipData = function()
            return { id = 2320 }
        end,
    }
    _G.IsModifiedClick = ctrlFn
    _G.IsControlKeyDown = nil
    _G.IsShiftKeyDown = shiftFn
    -- These stubs match the withTooltipGlobals pattern so the hovered
    -- item (bag 0, slot 3) is found as quest 101, "Cloth Quota".
    _G.C_Container = {
        GetContainerItemQuestInfo = function()
            return { questID = 101, isQuestItem = true, isActive = true }
        end,
    }
    _G.C_Item = { GetItemNameByID = function() return "Linen Cloth" end }
    _G.C_QuestLog = {
        GetNumQuestLogEntries = function() return 2 end,
        GetInfo = function(i)
            return ({
                { questID = 101, title = "Cloth Quota", isHeader = false, level = 12 },
                { questID = 202, title = "Berry Picking", isHeader = false, level = 9 },
            })[i]
        end,
        GetQuestObjectives = function()
            return { { type = "item", text = "3/10 Linen Cloth", finished = false } }
        end,
        GetTitleForQuestID = function() return "Cloth Quota" end,
        GetLogIndexForQuestID = function() return 1 end,
        GetNextWaypoint = questHasWaypoint,
    }
    _G.C_Map = {
        CanSetUserWaypointOnMap = function() return true end,
        SetUserWaypoint = function(point)
            setUserWaypointCalls = setUserWaypointCalls + 1
            return true
        end,
    }
    _G.C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
    _G.C_AddOns = { IsAddOnLoaded = function() return false end }
    _G.TomTom = nil
    _G.UiMapPoint = { CreateFromCoordinates = function(mapID, x, y) return { mapID = mapID, x = x, y = y } end }
    _G.MehloQuestsDB = { settings = { tooltip = true } }
    -- Clear the cached quest-log index so the new stubs are picked up.
    frameCalls.scripts.OnEvent(frameCalls, "QUEST_LOG_UPDATE")

    local ok, err = pcall(fn)

    _G.GameTooltip = savedTooltip
    _G.IsModifiedClick = savedModifiedClick
    _G.IsControlKeyDown = savedControlKey
    _G.IsShiftKeyDown = savedShiftKey
    _G.C_Container = savedContainer
    _G.C_Item = savedItem
    _G.C_QuestLog = savedQuestLog
    _G.C_Map = savedMap
    _G.C_SuperTrack = savedSuperTrack
    _G.C_AddOns = savedAddOns
    _G.TomTom = savedTomTom
    _G.UiMapPoint = savedUiMapPoint
    _G.MehloQuestsDB = savedMehloQuestsDB

    if not ok then
        error("withCtrlClickGlobals: " .. tostring(err), 2)
    end

    -- Expose the call count on a well-known global so tests can
    -- read it after withCtrlClickGlobals returns. The global
    -- persists across tests but each call overwrites it, and no
    -- non-Ctrl-click test reads it.
    _G.MehloQuestsSetUserWaypointCalls = setUserWaypointCalls
end

local function testCtrlClickSetsWaypoint(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            -- Use a realistic link string whose item id (2320) matches
            -- the hovered item in the tooltip stub.
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    -- The handler parsed the item ID from the link, found it matched
    -- the hovered item, and called SendWaypoint which called
    -- C_Map.SetUserWaypoint exactly once.
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 1,
        "Ctrl-click on a quest item calls SetUserWaypoint exactly once")
end

local function testCtrlClickWithShiftDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return true end,  -- shift is down
        function() return 84, 0.5, 0.6 end,
        function()
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    -- Shift-click is left untouched: the handler returns early
    -- inside onModifiedItemClick before the link parsing.
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "Ctrl-click with shift does not call SetUserWaypoint")
end

local function testCtrlClickNoModifierDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return false end,  -- not Ctrl
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    -- Without the dressing-room modifier the handler returns early
    -- before the link parsing.
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "no modifier does not call SetUserWaypoint")
end

local function testCtrlClickNonQuestItemDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            _G.GameTooltip = {
                IsShown = function() return true end,
                GetOwner = function() return nil end,  -- no owner means no hovered item
                GetPrimaryTooltipData = function()
                    return { id = 1234 }
                end,
            }
            Quests.OnModifiedItemClick("|cffffffff|Hitem:1234::::::::60:::::|h[Test Item]|h|r")
        end
    )
    -- No hovered item owner means hoveredItem() returns nil, so
    -- setWaypointForHovered returns early without calling SendWaypoint.
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "Ctrl-click on a non-quest item does not call SetUserWaypoint")
end

local function testCtrlClickIsControlKeyDownFallback(ns, assert_eq)
    -- When IsModifiedClick is nil and IsControlKeyDown is true, the
    -- handler should fall back to IsControlKeyDown and set the waypoint.
    withCtrlClickGlobals(
        nil,  -- IsModifiedClick is missing
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            -- The handler reads IsControlKeyDown from the global;
            -- withCtrlClickGlobals leaves it nil by default, so set it here.
            _G.IsControlKeyDown = function() return true end
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 1,
        "IsControlKeyDown fallback calls SetUserWaypoint exactly once")
end

-- Ctrl-click with a link for a different item than the one the
-- tooltip is showing: the item id mismatch makes nothing happen.
local function testCtrlClickDifferentItemDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            -- The tooltip stub shows item 2320; the link says 6948
            -- (Hearthstone), so the ids differ and no waypoint is set.
            Quests.OnModifiedItemClick("|cffffffff|Hitem:6948::::::::60:::::|h[Hearthstone]|h|r")
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "item id mismatch does not call SetUserWaypoint")
end

-- Ctrl-click with a nil link: the type guard catches it early.
local function testCtrlClickNilLinkDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            Quests.OnModifiedItemClick(nil)
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "nil link does not call SetUserWaypoint")
end

-- Ctrl-click with a non-item link (a spell link) has no item:
-- part, so the pattern returns nothing and no waypoint is set.
local function testCtrlClickNonItemLinkDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            Quests.OnModifiedItemClick("|cff71d5ff|Hspell:133|h[Fireball]|h|r")
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "non-item link does not call SetUserWaypoint")
end

-- Ctrl-click when the tooltip owner lacks GetBagID (a chat frame
-- or any non-bag frame): hoveredItem() returns nil, so the
-- waypoint is never set.
local function testCtrlClickNoBagIdDoesNothing(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            _G.GameTooltip = {
                IsShown = function() return true end,
                GetOwner = function()
                    return { GetBagID = nil, GetID = function() return 5 end }
                end,
                GetPrimaryTooltipData = function()
                    return { id = 2320 }
                end,
            }
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "tooltip from a non-bag frame does not call SetUserWaypoint")
end

-- Same item id, but the tooltip owner is no longer under the mouse:
-- the IsMouseOver guard blocks the Ctrl-click path (0 calls).
local function testCtrlClickStaleTooltipNoMouseOver(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            _G.GameTooltip = {
                IsShown = function() return true end,
                GetOwner = function()
                    return {
                        GetBagID = function() return 0 end,
                        GetID = function() return 3 end,
                        IsMouseOver = function() return false end,
                    }
                end,
                GetPrimaryTooltipData = function()
                    return { id = 2320 }
                end,
            }
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "Ctrl-click with IsMouseOver false does not call SetUserWaypoint")
end

-- Same item id, but the owner has no IsMouseOver method at all (fail
-- closed): 0 calls.
local function testCtrlClickStaleTooltipNoIsMouseOver(ns, assert_eq)
    withCtrlClickGlobals(
        function(name) return name == "DRESSUP" end,
        function() return false end,
        function() return 84, 0.5, 0.6 end,
        function()
            _G.GameTooltip = {
                IsShown = function() return true end,
                GetOwner = function()
                    return {
                        GetBagID = function() return 0 end,
                        GetID = function() return 3 end,
                        -- no IsMouseOver at all
                    }
                end,
                GetPrimaryTooltipData = function()
                    return { id = 2320 }
                end,
            }
            Quests.OnModifiedItemClick("|cffffffff|Hitem:2320::::::::60:::::|h[Linen Cloth]|h|r")
        end
    )
    assert_eq(_G.MehloQuestsSetUserWaypointCalls, 0,
        "Ctrl-click with no IsMouseOver does not call SetUserWaypoint")
end

local function testHintLineNoBinding(ns, assert_eq)
    assert_eq(Quests.TooltipLinesFor(makeApi(), { 202 }, nil, nil, 2320)[4].text,
        "Ctrl-click: set waypoint", "unbound hint line (after zone)")
end

local function testHintLineWithBinding(ns, assert_eq)
    assert_eq(Quests.TooltipLinesFor(makeApi(), { 202 }, "K", nil, 2320)[4].text,
        "Ctrl-click or press K: set waypoint", "bound hint line (after zone)")
end

-- MapPointFor: GetNextWaypoint answer wins over the map marker.
local function testMapPointForNextWaypointWins(ns, assert_eq)
    local api = makeApi({
        GetNextWaypoint = function(questID)
            if questID == 202 then
                return 84, 0.5, 0.6
            end
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = function(mapID)
            if mapID == 1413 then
                return { { questID = 202, x = 0.1, y = 0.2 } }
            end
            return {}
        end,
    })
    local mapID, x, y = Quests.MapPointFor(api, 202)
    assert_eq(mapID, 84, "GetNextWaypoint mapID wins")
    assert_eq(x, 0.5, "GetNextWaypoint x wins")
    assert_eq(y, 0.6, "GetNextWaypoint y wins")
end

-- MapPointFor: GetNextWaypoint nil, quest on current map -> mapID from
-- GetBestMapForUnit and the entry's x, y.
local function testMapPointForFallbackToCurrentMap(ns, assert_eq)
    local api = makeApi({
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = function(mapID)
            if mapID == 1413 then
                return { { questID = 903, x = 0.5898, y = 0.3787 } }
            end
            return {}
        end,
    })
    local mapID, x, y = Quests.MapPointFor(api, 903)
    assert_eq(mapID, 1413, "mapID from GetBestMapForUnit")
    assert_eq(x, 0.5898, "x from the map marker")
    assert_eq(y, 0.3787, "y from the map marker")
end

-- MapPointFor: quest not on the current map -> nil; GetBestMapForUnit
-- nil -> nil; GetQuestsOnMap missing -> nil; an entry with a nil x ->
-- skipped.
local function testMapPointForEdgeCases(ns, assert_eq)
    -- Quest not on the current map.
    local noQuest = makeApi({
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = function(mapID)
            if mapID == 1413 then
                return { { questID = 999, x = 0.5, y = 0.5 } }
            end
            return {}
        end,
    })
    assert_eq(Quests.MapPointFor(noQuest, 903), nil, "quest not on current map -> nil")

    -- GetBestMapForUnit returns nil.
    local noBestMap = makeApi({
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return nil
        end,
        GetQuestsOnMap = function()
            return {}
        end,
    })
    assert_eq(Quests.MapPointFor(noBestMap, 903), nil, "GetBestMapForUnit nil -> nil")

    -- GetQuestsOnMap missing.
    local missingQuests = makeApi({
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = nil,
    })
    assert_eq(Quests.MapPointFor(missingQuests, 903), nil, "GetQuestsOnMap missing -> nil")

    -- An entry with a nil x is skipped.
    local nilX = makeApi({
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = function(mapID)
            if mapID == 1413 then
                return {
                    { questID = 903, x = nil, y = 0.3787 },
                    { questID = 903, x = 0.5898, y = 0.3787 },
                }
            end
            return {}
        end,
    })
    local mapID, x, y = Quests.MapPointFor(nilX, 903)
    assert_eq(mapID, 1413, "nil x entry skipped, second entry wins mapID")
    assert_eq(x, 0.5898, "nil x entry skipped, second entry wins x")
    assert_eq(y, 0.3787, "nil x entry skipped, second entry wins y")
end

-- SendWaypoint: GetNextWaypoint nil but quest on current map ->
-- "blizzard", and the point passed to CreatePoint is (1413, 0.5898, 0.3787).
local function testSendWaypointFromCurrentMap(ns, assert_eq)
    local calls = { can = {}, create = {}, set = {}, tracked = {} }
    local api = makeApi({
        IsAddOnLoaded = function()
            return false
        end,
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = function(mapID)
            if mapID == 1413 then
                return { { questID = 903, x = 0.5898, y = 0.3787 } }
            end
            return {}
        end,
        CanSetUserWaypointOnMap = function(mapID)
            calls.can[#calls.can + 1] = mapID
            return true
        end,
        CreatePoint = function(mapID, x, y)
            calls.create[#calls.create + 1] = { mapID = mapID, x = x, y = y }
            return { mapID = mapID, x = x, y = y }
        end,
        SetUserWaypoint = function(point)
            calls.set[#calls.set + 1] = point
            return true
        end,
        SetSuperTrackedUserWaypoint = function(flag)
            calls.tracked[#calls.tracked + 1] = flag
        end,
    })
    assert_eq(Quests.SendWaypoint(api, 903), "blizzard", "current map point -> blizzard")
    assert_eq(calls.create[1].mapID, 1413, "CreatePoint mapID is 1413")
    assert_eq(calls.create[1].x, 0.5898, "CreatePoint x is 0.5898")
    assert_eq(calls.create[1].y, 0.3787, "CreatePoint y is 0.3787")
end

-- Describe: GetNextWaypoint nil but quest on current map -> zone is
-- the GetMapInfo name of 1413 and zoneIsNextStep is true.
local function makeTextApi(overrides)
    local api = {
        GetContainerItemQuestInfo = function() return { isQuestItem = false, questID = nil, isActive = false } end,
        GetItemNameByID = function(itemID)
            if itemID == 2320 then return "Linen Cloth" end
            if itemID == 4321 then return "Broken Samophlange" end
            if itemID == 4322 then return "Digging Claw" end
            if itemID == 4323 then return "Silithid Egg" end
            if itemID == 4324 then return "Egg" end
            if itemID == 4325 then return "Claw" end
            if itemID == 4326 then return "Dried Seeds" end
            if itemID == 4327 then return "Clawhammer" end
            if itemID == 4328 then return "Silithid Eggshell" end
            return nil
        end,
        GetItemInfoInstant = function() return nil, nil, nil, nil, nil, 12 end,
        GetNumQuestLogEntries = function()
            return 4
        end,
        GetInfo = function(index)
            local entries = {
                { questID = 3921, title = "Broken Part", isHeader = false },
                -- quest 264: a pendant quest, no relevant items
                { questID = 868, title = "Egg Hunt", isHeader = false },
                { questID = 999, title = "Irrelevant", isHeader = false },
            }
            return entries[index]
        end,
        GetQuestObjectives = function(questID)
            if questID == 3921 then
                return { { text = "Bring the Broken Samophlange to Wenikee Boltbucket.", type = "log", finished = false } }
            end
            if questID == 868 then
                return {
                    { text = "0/12 Silithid Egg", type = "item", finished = false },
                }
            end
            if questID == 999 then
                return {
                    { text = "Collect a Silithid Eggshell", type = "log", finished = false },
                    { text = "Bring the Clawhammer", type = "log", finished = false },
                }
            end
            return {}
        end,
        GetQuestLogQuestText = function(entryIndex)
            local summaries = {
                [2] = "Bring 12 Silithid Eggs and the Digging Claw to Korran at the Crossroads.",
            }
            local summary = summaries[entryIndex]
            if summary then
                return "", summary
            end
            return "", ""
        end,
        GetTitleForQuestID = function(questID)
            local titles = {
                [3921] = "Broken Part",
                [868] = "Egg Hunt",
                [999] = "Irrelevant",
            }
            return titles[questID]
        end,
        GetLogIndexForQuestID = function(questID)
            local order = { [3921] = 1, [868] = 2, [999] = 3 }
            return order[questID]
        end,
    }
    if overrides then
        for name, value in pairs(overrides) do
            api[name] = value
        end
    end
    return api
end

local function testBuildIndexRecordsTextEntries(ns, assert_eq)
    local api = makeTextApi()
    local index = Quests.BuildIndex(api)
    local textEntries = index[Quests.TEXT_KEY]
    assert_eq(type(textEntries), "table", "TEXT_KEY exists in the index")
    -- quest 3921: 1 log objective
    -- quest 868: 1 summary from GetQuestLogQuestText
    -- quest 999: 2 log objectives
    -- Total: 4 text entries
    assert_eq(#textEntries, 4, "four text entries across all non-header quests")
    -- Check specific entries.
    local foundLog = false
    local foundSummary = false
    for _, entry in ipairs(textEntries) do
        if entry.questID == 3921 and entry.text == "Bring the Broken Samophlange to Wenikee Boltbucket." then
            foundLog = true
            assert_eq(entry.finished, false, "log objective is unfinished")
        end
        if entry.questID == 868 and entry.text == "Bring 12 Silithid Eggs and the Digging Claw to Korran at the Crossroads." then
            foundSummary = true
            assert_eq(entry.finished, false, "summary is marked unfinished")
        end
    end
    assert_eq(foundLog, true, "quest 3921 log objective is recorded")
    assert_eq(foundSummary, true, "quest 868 summary is recorded")
end

local function testFindQuestsFromLogObjective(ns, assert_eq)
    -- Broken Samophlange is named only in a log objective of quest 3921.
    local api = makeTextApi()
    local quests = Quests.FindQuests(api, 4321)
    assert_eq(#quests, 1, "log objective names the broken samophlange")
    assert_eq(quests[1], 3921, "the quest with the log objective")
end

local function testFindQuestsFromSummary(ns, assert_eq)
    -- Digging Claw is named only in the summary of quest 868 (from
    -- GetQuestLogQuestText, not from an objective).
    local api = makeTextApi()
    local quests = Quests.FindQuests(api, 4322)
    assert_eq(#quests, 1, "digging claw is named in the summary of quest 868")
    assert_eq(quests[1], 868, "the egg hunt quest")
end

local function testFindQuestsItemObjectiveWinsOverText(ns, assert_eq)
    -- Silithid Egg (4323) has an item objective in quest 868. When
    -- item-objective hits exist, text entries are NOT consulted even if
    -- another quest's text names the item. Override quest 999's log
    -- objectives to also mention "Silithid Eggs".
    local api = makeTextApi()
    -- Override quest 999 to mention "Silithid Eggs" too.
    api.GetQuestObjectives = function(questID)
        if questID == 3921 then
            return { { text = "Bring the Broken Samophlange to Wenikee Boltbucket.", type = "log", finished = false } }
        end
        if questID == 868 then
            return {
                { text = "0/12 Silithid Egg", type = "item", finished = false },
            }
        end
        if questID == 999 then
            return {
                { text = "Bring 12 Silithid Eggs and the Digging Claw to Korran at the Crossroads.", type = "log", finished = false },
                { text = "Bring the Clawhammer", type = "log", finished = false },
            }
        end
        return {}
    end
    local quests = Quests.FindQuests(api, 4323)
    assert_eq(#quests, 1, "item objective wins, only quest 868, not 999")
    assert_eq(quests[1], 868, "the egg hunt quest with the item objective")
end

local function testFindQuestsWithBoundaries(ns, assert_eq)
    -- Build a dedicated API for boundary testing: quest 111 has only
    -- "Collect a Silithid Eggshell" and "Bring the Clawhammer" as log
    -- objectives, with no standalone "Egg", "Eggs" or "Claw" words.
    local boundaryEntries = {
        { questID = 111, title = "Boundary Test", isHeader = false },
    }
    local boundaryObjectives = {
        [111] = {
            { text = "Collect a Silithid Eggshell", type = "log", finished = false },
            { text = "Bring the Clawhammer", type = "log", finished = false },
        },
    }
    local function makeBoundaryApi(overrides)
        local api = {
            GetContainerItemQuestInfo = function() return { isQuestItem = false, questID = nil, isActive = false } end,
            GetItemNameByID = function(itemID)
                if itemID == 4324 then return "Egg" end
                if itemID == 4328 then return "Silithid Egg" end
                if itemID == 4325 then return "Claw" end
                if itemID == 4327 then return "Clawhammer" end
                return nil
            end,
            GetItemInfoInstant = function() return nil, nil, nil, nil, nil, 12 end,
            GetNumQuestLogEntries = function() return #boundaryEntries end,
            GetInfo = function(index) return boundaryEntries[index] end,
            GetQuestObjectives = function(questID) return boundaryObjectives[questID] end,
            GetTitleForQuestID = function(questID)
                for _, e in ipairs(boundaryEntries) do
                    if e.questID == questID then return e.title end
                end
                return nil
            end,
            GetLogIndexForQuestID = function(questID)
                for i, e in ipairs(boundaryEntries) do
                    if e.questID == questID then return i end
                end
                return nil
            end,
        }
        if overrides then
            for name, value in pairs(overrides) do
                api[name] = value
            end
        end
        return api
    end

    -- "Egg" must NOT match "Collect a Silithid Eggshell" (word boundary:
    -- "Egg" followed by "shell" means "Egg" is not a standalone word).
    local api = makeBoundaryApi()
    local quests = Quests.FindQuests(api, 4324)
    assert_eq(#quests, 0, "'Egg' does not match 'Eggshell'")

    -- "Silithid Egg" also does NOT match "Eggshell" (even though
    -- "Egg" appears in "Eggshell", the full name "Silithid Egg" does not).
    local quests2 = Quests.FindQuests(api, 4328)
    assert_eq(#quests2, 0, "'Silithid Egg' does not match 'Eggshell'")

    -- "Claw" does NOT match "Bring the Clawhammer" (word boundary:
    -- after "Claw" comes "hammer" which is alphanumeric).
    local quests3 = Quests.FindQuests(api, 4325)
    assert_eq(#quests3, 0, "'Claw' does not match 'Clawhammer'")

    -- "Clawhammer" DOES match "Bring the Clawhammer".
    local quests4 = Quests.FindQuests(api, 4327)
    assert_eq(#quests4, 1, "'Clawhammer' matches 'Clawhammer'")
    assert_eq(quests4[1], 111, "the boundary test quest")
end

local function testFindQuestsNoTextMatch(ns, assert_eq)
    -- Dried Seeds (4326) is mentioned in no text at all.
    local api = makeTextApi()
    local quests = Quests.FindQuests(api, 4326)
    assert_eq(#quests, 0, "Dried Seeds appears in no text")
end

local function testObjectiveForTextEntry(ns, assert_eq)
    local api = makeTextApi()
    local index = Quests.BuildIndex(api)
    -- Broken Samophlange (quest 3921): first text entry that names it.
    local text, finished = Quests.ObjectiveFor(api, index, 4321, 3921)
    assert_eq(text, "Bring the Broken Samophlange to Wenikee Boltbucket.",
        "log objective text for the broken samophlange")
    assert_eq(finished, false, "its objective is unfinished")
    -- Digging Claw (quest 868): found through the summary.
    local dwText, dwFinished = Quests.ObjectiveFor(api, index, 4322, 868)
    assert_eq(dwText, "Bring 12 Silithid Eggs and the Digging Claw to Korran at the Crossroads.",
        "Digging Claw gets text from the summary")
    assert_eq(dwFinished, false, "its summary is marked unfinished")
end

local function testSummaryIsComplete(ns, assert_eq)
    -- Summary entry finished state uses IsComplete. Quest 868's summary
    -- (IsComplete == true for quest 868) names "Digging Claw". Override
    -- quest 3921's log objectives to also name "Digging Claw" (unfinished)
    -- so we get both an unfinished text entry and a finished summary entry
    -- for the same item, and FindQuests sorts unfinished before finished.
    local api = makeTextApi()
    api.IsComplete = function(questID)
        return questID == 868
    end
    -- Give quest 3921 a log objective that also names "Digging Claw".
    local savedObjectives = api.GetQuestObjectives
    api.GetQuestObjectives = function(questID)
        if questID == 3921 then
            return {
                { text = "Bring the Digging Claw and the Broken Samophlange to Wenikee.", type = "log", finished = false },
            }
        end
        return savedObjectives(questID)
    end
    local index = Quests.BuildIndex(api)
    -- ObjectiveFor: Digging Claw for quest 868 reports finished true.
    local text, finished = Quests.ObjectiveFor(api, index, 4322, 868)
    assert_eq(text, "Bring 12 Silithid Eggs and the Digging Claw to Korran at the Crossroads.",
        "Digging Claw gets text from the summary")
    assert_eq(finished, true, "summary is marked finished when IsComplete returns true")
    -- FindQuests: sort unfinished (3921's log objective) before finished (868's summary).
    local quests = Quests.FindQuests(api, 4322)
    assert_eq(#quests, 2, "both the log objective quest and the summary quest")
    assert_eq(quests[1], 3921, "the unfinished log objective quest comes first")
    assert_eq(quests[2], 868, "the finished summary quest comes second")
end

local function testFindQuestsTextFallbackForQuestItemOnly(ns, assert_eq)
    -- Build a dedicated API: an item named "Salty Sample" appears only in a log
    -- objective of quest 1001. With class 12 (quest item), text fallback finds it.
    -- With class 7 (trade goods), text fallback does not find it.
    local classEntries = {
        { questID = 1001, title = "Salty Sample Quest", isHeader = false },
    }
    local classObjectives = {
        [1001] = {
            { text = "Turn in the Salty Sample at the camp.", type = "log", finished = false },
        },
    }
    local function makeClassApi(itemClass)
        local api = {
            GetContainerItemQuestInfo = function() return { isQuestItem = false, questID = nil, isActive = false } end,
            GetItemNameByID = function(itemID)
                if itemID == 8001 then return "Salty Sample" end
                if itemID == 8002 then return "Dusty Relic" end
                return nil
            end,
            GetItemInfoInstant = function() return nil, nil, nil, nil, nil, itemClass end,
            GetNumQuestLogEntries = function() return #classEntries end,
            GetInfo = function(index) return classEntries[index] end,
            GetQuestObjectives = function(questID) return classObjectives[questID] end,
            GetTitleForQuestID = function(questID)
                for _, e in ipairs(classEntries) do
                    if e.questID == questID then return e.title end
                end
                return nil
            end,
            GetLogIndexForQuestID = function(questID)
                for i, e in ipairs(classEntries) do
                    if e.questID == questID then return i end
                end
                return nil
            end,
        }
        return api
    end
    -- Class 12 (quest item): found through text fallback.
    local api12 = makeClassApi(12)
    local quests12 = Quests.FindQuests(api12, 8001)
    assert_eq(#quests12, 1, "class 12 item found through text fallback")
    assert_eq(quests12[1], 1001, "the salty sample quest")
    -- Class 7 (trade goods): NOT found through text fallback.
    local api7 = makeClassApi(7)
    local quests7 = Quests.FindQuests(api7, 8001)
    assert_eq(#quests7, 0, "class 7 item not found through text fallback")
    -- ObjectiveFor also returns nil for class 7.
    local index7 = Quests.BuildIndex(api7)
    local text7, finished7 = Quests.ObjectiveFor(api7, index7, 8001, 1001)
    assert_eq(text7, nil, "class 7 item gets nil from ObjectiveFor text fallback")
    assert_eq(finished7, nil, "class 7 item gets nil from ObjectiveFor text fallback")
end

local function testFindQuestsMissingGetItemInfoInstant(ns, assert_eq)
    -- When GetItemInfoInstant is missing, text fallback is skipped without error.
    -- Use an API where a log objective names "Salty Sample" (item 8001).
    local noInstantEntries = {
        { questID = 1001, title = "Salty Sample Quest", isHeader = false },
    }
    local noInstantObjectives = {
        [1001] = {
            { text = "Turn in the Salty Sample at the camp.", type = "log", finished = false },
        },
    }
    local api = {
        GetContainerItemQuestInfo = function() return { isQuestItem = false, questID = nil, isActive = false } end,
        GetItemNameByID = function(itemID)
            if itemID == 8001 then return "Salty Sample" end
            return nil
        end,
        -- GetItemInfoInstant is intentionally omitted
        GetNumQuestLogEntries = function() return #noInstantEntries end,
        GetInfo = function(index) return noInstantEntries[index] end,
        GetQuestObjectives = function(questID) return noInstantObjectives[questID] end,
        GetTitleForQuestID = function(questID)
            for _, e in ipairs(noInstantEntries) do
                if e.questID == questID then return e.title end
            end
            return nil
        end,
        GetLogIndexForQuestID = function(questID)
            for i, e in ipairs(noInstantEntries) do
                if e.questID == questID then return i end
            end
            return nil
        end,
    }
    -- isQuestItem returns false when GetItemInfoInstant is missing, so text
    -- fallback is skipped but no error occurs.
    local ok, result = pcall(Quests.FindQuests, api, 8001)
    assert_eq(ok, true, "FindQuests does not error when GetItemInfoInstant is missing")
    assert_eq(#result, 0, "no text fallback when GetItemInfoInstant is missing")
    -- ObjectiveFor also returns nil without error.
    local index = Quests.BuildIndex(api)
    local ok2 = pcall(Quests.ObjectiveFor, api, index, 8001, 1001)
    assert_eq(ok2, true, "ObjectiveFor does not error when GetItemInfoInstant is missing")
end

local function testFindQuestsEscaping(ns, assert_eq)
    -- Build a dedicated API for escaping test: an item "Gnomish Lever (Broken)"
    -- (class 12) found in a log objective "Bring the Gnomish Lever (Broken) to Wenikee."
    -- and item "Lever." (with a literal dot) not found in "Bring the Lever and the Gear."
    local escapeEntries = {
        { questID = 500, title = "Escaping Test", isHeader = false },
        { questID = 501, title = "Lever Test", isHeader = false },
    }
    local escapeObjectives = {
        [500] = {
            { text = "Bring the Gnomish Lever (Broken) to Wenikee.", type = "log", finished = false },
        },
        [501] = {
            { text = "Bring the Lever and the Gear.", type = "log", finished = false },
        },
    }
    local function makeEscapeApi(overrides)
        local api = {
            GetContainerItemQuestInfo = function() return { isQuestItem = false, questID = nil, isActive = false } end,
            GetItemNameByID = function(itemID)
                if itemID == 9001 then return "Gnomish Lever (Broken)" end
                if itemID == 9002 then return "Lever." end
                if itemID == 9003 then return "Lever" end
                return nil
            end,
            GetItemInfoInstant = function() return nil, nil, nil, nil, nil, 12 end,
            GetNumQuestLogEntries = function() return #escapeEntries end,
            GetInfo = function(index) return escapeEntries[index] end,
            GetQuestObjectives = function(questID) return escapeObjectives[questID] end,
            GetTitleForQuestID = function(questID)
                for _, e in ipairs(escapeEntries) do
                    if e.questID == questID then return e.title end
                end
                return nil
            end,
            GetLogIndexForQuestID = function(questID)
                for i, e in ipairs(escapeEntries) do
                    if e.questID == questID then return i end
                end
                return nil
            end,
        }
        if overrides then
            for name, value in pairs(overrides) do
                api[name] = value
            end
        end
        return api
    end
    -- "Gnomish Lever (Broken)" matches "Bring the Gnomish Lever (Broken) to Wenikee."
    local api = makeEscapeApi()
    local quests = Quests.FindQuests(api, 9001)
    assert_eq(#quests, 1, "Gnomish Lever (Broken) found in its log objective")
    assert_eq(quests[1], 500, "the escaping test quest")
    -- "Lever." (with literal dot) must NOT match "Bring the Lever and the Gear." because
    -- "Lever." is not a substring of "Lever" (the dot is literal).
    local quests2 = Quests.FindQuests(api, 9002)
    assert_eq(#quests2, 0, "'Lever.' does not match 'Lever' due to literal dot")
    -- "Lever" (no dot) is a whole word in both objectives: quest 500's
    -- "Gnomish Lever (Broken)" and quest 501's "the Lever and the Gear".
    local quests3 = Quests.FindQuests(api, 9003)
    assert_eq(#quests3, 2, "'Lever' matches both log objectives")
    assert_eq(quests3[1], 500, "log order: the gnomish lever quest first")
    assert_eq(quests3[2], 501, "then the lever test quest")
end

local function testGetQuestLogQuestTextMissing(ns, assert_eq)
    -- When GetQuestLogQuestText is missing, log objectives still work.
    local api = makeTextApi()
    api.GetQuestLogQuestText = nil
    local ok, index = pcall(Quests.BuildIndex, api)
    assert_eq(ok, true, "BuildIndex does not error when GetQuestLogQuestText is missing")
    assert_eq(type(index[Quests.TEXT_KEY]), "table", "text entries still recorded from log objectives")
    -- Broken Samophlange still found through log objectives. Digging Claw
    -- (only in summary) is not found without GetQuestLogQuestText.
    local quests = Quests.FindQuests(api, 4321)
    assert_eq(#quests, 1, "log objective still works without GetQuestLogQuestText")
    assert_eq(quests[1], 3921, "the quest with the log objective")
    -- Without GetQuestLogQuestText, the Digging Claw summary is missing,
    -- so quest 868's Digging Claw is not found.
    local missing = Quests.FindQuests(api, 4322)
    assert_eq(#missing, 0, "no summary means Digging Claw is not found")
end

local function testDescribeZoneFromCurrentMap(ns, assert_eq)
    local api = makeApi({
        GetNextWaypoint = function()
            return nil
        end,
        GetBestMapForUnit = function()
            return 1413
        end,
        GetQuestsOnMap = function(mapID)
            if mapID == 1413 then
                return { { questID = 202, x = 0.5898, y = 0.3787 } }
            end
            return {}
        end,
        GetMapInfo = function(mapID)
            if mapID == 1413 then
                return { name = "The Barrens" }
            end
            return nil
        end,
    })
    local info = Quests.Describe(api, 202)
    assert_eq(info.zone, "The Barrens", "zone from the current map's marker")
    assert_eq(info.zoneIsNextStep, true, "flags it as the next step")
end

local function testTextEntriesUnfinishedWins(ns, assert_eq)
    -- Quest 700 names the item in a finished log objective and in an
    -- unfinished summary; quest 701 names it only in a finished log
    -- objective. 700 still needs the item, so it sorts first and its
    -- objective line is the unfinished one.
    local api = makeTextApi({
        GetItemNameByID = function() return "Broken Samophlange" end,
        GetNumQuestLogEntries = function() return 2 end,
        GetInfo = function(index)
            return ({ { questID = 701, title = "Done", isHeader = false },
                      { questID = 700, title = "Open", isHeader = false } })[index]
        end,
        GetQuestObjectives = function(questID)
            return { { text = "Find the Broken Samophlange.", type = "log", finished = true } }
        end,
        GetQuestLogQuestText = function(entryIndex)
            if entryIndex == 2 then
                return "", "Bring the Broken Samophlange to Wenikee."
            end
            return "", ""
        end,
        IsComplete = function() return false end,
    })
    local quests = Quests.FindQuests(api, 4321)
    assert_eq(#quests, 2, "both quests name the item")
    assert_eq(quests[1], 700, "the quest with an unfinished entry comes first")
    assert_eq(quests[2], 701, "the fully finished quest comes last")
    local text, finished = Quests.ObjectiveFor(api, nil, 4321, 700)
    assert_eq(text, "Bring the Broken Samophlange to Wenikee.", "the unfinished entry's text")
    assert_eq(finished, false, "reported unfinished")
end

local function testTextMatchUtf8Boundary(ns, assert_eq)
    -- A UTF-8 letter next to the name is part of the word, not a boundary.
    local api = makeTextApi({
        GetItemNameByID = function() return "Egg" end,
        GetNumQuestLogEntries = function() return 1 end,
        GetInfo = function() return { questID = 800, title = "Utf", isHeader = false } end,
        GetQuestObjectives = function()
            return { { text = "Bring the egg\195\169 home.", type = "log", finished = false } }
        end,
        GetQuestLogQuestText = function() return "", "" end,
    })
    assert_eq(#Quests.FindQuests(api, 4324), 0, "egg does not match inside egg + e-acute")
end

return {
    ObjectiveNameForms = testObjectiveItemNameForms,
    CountFirstObjective = testFindQuestsCountFirstObjective,
    FindFromContainer = testFindQuestFromContainer,
    FindByName = testFindQuestByObjectiveName,
    HeadersSkipped = testHeadersSkipped,
    FindQuestsOrder = testFindQuestsOrdersUnfinishedFirst,
    FindQuestsContainer = testFindQuestsContainerAnswerIsExact,
    BuildIndexNames = testBuildIndexMapsObjectiveNames,
    BuildIndexText = testBuildIndexKeepsObjectiveText,
    ObjectiveFor = testObjectiveFor,
    IndexBuiltOnce = testIndexBuiltOnceAndReused,
    QuestFrameEvents = testQuestFrameRegistersLogEvents,
    PlainItemFound = testPlainItemFoundByObjective,
    DescribeLevel = testDescribeLevel,
    DescribeWithoutColor = testDescribeWithoutColor,
    DescribeNotInLog = testDescribeNotInLog,
    DescribeZoneNextWaypoint = testDescribeZoneFromNextWaypoint,
    DescribeZoneLogHeading = testDescribeZoneFromLogHeading,
    DescribeZoneMissingMap = testDescribeZoneMissingMapAndNoHeader,
    DescribeZoneNonStringHeader = testDescribeZoneNonStringHeaderTitle,
    DescribeZoneMissingNextWaypoint = testDescribeZoneMissingGetNextWaypoint,
    DescribeZoneNotInLog = testDescribeZoneNotInLog,
    LinesProgressLevel = testTooltipLinesProgressAndLevel,
    LinesFinishedGreen = testTooltipLinesFinishedProgressIsGreen,
    LinesObjectiveWraps = testTooltipLinesObjectiveWraps,
    LinesNoProgressNoColor = testTooltipLinesWithoutProgressOrColor,
    LinesNotInLog = testTooltipLinesNotInLog,
    LinesLoadingTitle = testTooltipLinesLoadingTitle,
    LinesSeveralQuests = testTooltipLinesForSeveralQuests,
    LinesCountFirst = testTooltipLinesForCountFirstObjective,
    SendWaypointCombat = testSendWaypointInCombat,
    SendWaypointTomTom = testSendWaypointTomTom,
    SendWaypointBlizzard = testSendWaypointBlizzard,
    SendWaypointTomTomBroken = testSendWaypointBlizzardWhenTomTomIsBroken,
    SendWaypointNoWaypoint = testSendWaypointNoWaypoint,
    SendWaypointNoPin = testSendWaypointNoPin,
    CompartmentLinesWithoutHover = testCompartmentLinesWithoutHover,
    CompartmentLinesWithHover = testCompartmentLinesWithHover,
    RememberHovered = testRememberHovered,
    CompartmentClickWithoutHover = testCompartmentClickWithoutHover,
    CompartmentClickAfterHover = testCompartmentClickAfterHover,
    CompartmentEnterAndLeave = testCompartmentEnterAndLeave,
    CompartmentEnterBoundKey = testCompartmentEnterNamesTheBoundKey,
    QuestTurnedInForgetsHover = testQuestTurnedInForgetsHover,
    QuestRemovedKeepsOrForgetsHover = testQuestRemovedKeepsOrForgetsHover,
    CompartmentClickWhenQuestGone = testCompartmentClickWhenQuestGone,
    CompartmentClickTomTom = testCompartmentClickSetsWaypointThroughTomTom,
    CompartmentClickBlizzardPin = testCompartmentClickSetsBlizzardPin,
    KeyHandlerSilentWithoutHover = testKeyHandlerWithoutHoverIsSilent,
    CompartmentEnterWhenQuestGone = testCompartmentEnterWhenQuestGone,
    EnsureDBRepairs = testEnsureDBRepairsAndDefaults,
    EnsureDBIdempotent = testEnsureDBIsIdempotent,
    CorruptedSave = testCorruptedSaveStillRepairs,
    TooltipEnabled = testTooltipEnabled,
    CheckboxLabel = testCheckboxLabelFitsThePanel,
    RegisterSettings = testRegisterSettingsBuildsOneCheckbox,
    RegisterSettingsNoApi = testRegisterSettingsWithoutTheApi,
    LoginRegistersSettings = testLoginRegistersSettings,
    PostCallRegistered = testTooltipPostCallIsRegistered,
    ItemTooltipBlock = testItemTooltipAddsQuestBlock,
    ItemTooltipWrapsObjective = testItemTooltipWrapsObjectiveLine,
    ItemTooltipSettingOff = testItemTooltipSettingOffAddsNothingButRemembers,
    ItemTooltipIgnoresOthers = testItemTooltipIgnoresOtherTooltips,
    ItemTooltipCorruptedSave = testItemTooltipRepairsACorruptedSave,
    HookRegistered = testHookRegistered,
    NoHookWhenMissing = testNoHookWhenMissing,
    CtrlClickSetsWaypoint = testCtrlClickSetsWaypoint,
    CtrlClickWithShiftDoesNothing = testCtrlClickWithShiftDoesNothing,
    CtrlClickNoModifierDoesNothing = testCtrlClickNoModifierDoesNothing,
    CtrlClickNonQuestItemDoesNothing = testCtrlClickNonQuestItemDoesNothing,
    CtrlClickIsControlKeyDown = testCtrlClickIsControlKeyDownFallback,
    CtrlClickDifferentItemDoesNothing = testCtrlClickDifferentItemDoesNothing,
    CtrlClickNilLinkDoesNothing = testCtrlClickNilLinkDoesNothing,
    CtrlClickNonItemLinkDoesNothing = testCtrlClickNonItemLinkDoesNothing,
    CtrlClickNoBagIdDoesNothing = testCtrlClickNoBagIdDoesNothing,
    CtrlClickStaleTooltipNoMouseOver = testCtrlClickStaleTooltipNoMouseOver,
    CtrlClickStaleTooltipNoIsMouseOver = testCtrlClickStaleTooltipNoIsMouseOver,
    HintLineNoBinding = testHintLineNoBinding,
    HintLineWithBinding = testHintLineWithBinding,
    MapPointForNextWaypointWins = testMapPointForNextWaypointWins,
    MapPointForFallbackToCurrentMap = testMapPointForFallbackToCurrentMap,
    MapPointForEdgeCases = testMapPointForEdgeCases,
    SendWaypointFromCurrentMap = testSendWaypointFromCurrentMap,
    DescribeZoneFromCurrentMap = testDescribeZoneFromCurrentMap,
    BuildIndexRecordsTextEntries = testBuildIndexRecordsTextEntries,
    FindQuestsFromLogObjective = testFindQuestsFromLogObjective,
    FindQuestsFromSummary = testFindQuestsFromSummary,
    FindQuestsItemObjectiveWinsOverText = testFindQuestsItemObjectiveWinsOverText,
    FindQuestsWithBoundaries = testFindQuestsWithBoundaries,
    FindQuestsNoTextMatch = testFindQuestsNoTextMatch,
    ObjectiveForTextEntry = testObjectiveForTextEntry,
    GetQuestLogQuestTextMissing = testGetQuestLogQuestTextMissing,
    SummaryIsComplete = testSummaryIsComplete,
    TextFallbackForQuestItemOnly = testFindQuestsTextFallbackForQuestItemOnly,
    MissingGetItemInfoInstant = testFindQuestsMissingGetItemInfoInstant,
    Escaping = testFindQuestsEscaping,
    TextEntriesUnfinishedWins = testTextEntriesUnfinishedWins,
    TextMatchUtf8Boundary = testTextMatchUtf8Boundary,
}
