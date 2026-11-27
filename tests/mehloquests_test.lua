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

local ns2 = {}
local chunk = loadfile("MehloQuests/Core.lua")
assert(chunk, "cannot load MehloQuests/Core.lua")
chunk("MehloQuests", ns2)
local Quests = ns2.Quests
assert(type(Quests) == "table", "Core.lua did not define ns.Quests")

-- One quest log and a handful of items cover every branch. Quest 101
-- wants linen cloth, quest 202 is ready to turn in, quest 303 sits
-- under a header so skipping headers stays honest.
local ENTRIES = {
    { questID = 303, title = "A Header", isHeader = true },
    { questID = 101, title = "Cloth Quota", isHeader = false },
    { questID = 202, title = "Berry Picking", isHeader = false },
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
        ReadyForTurnIn = function(questID)
            return questID == 202
        end,
        GetNextWaypoint = function(questID)
            if questID == 202 then
                return 84, 0.5, 0.6
            end
            return nil
        end,
        GetMapInfo = function(mapID)
            if mapID == 84 then
                return { name = "Stranglethorn Vale" }
            end
            return nil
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

local function testDescribeReady(ns, assert_eq)
    local info = Quests.Describe(makeApi(), 202)
    assert_eq(info.title, "Berry Picking", "title from the quest id")
    assert_eq(info.zone, "Stranglethorn Vale", "zone from the next waypoint's map")
    assert_eq(info.ready, true, "ready to turn in")
    assert_eq(info.inLog, true, "still in the log")
end

local function testDescribeNextZone(ns, assert_eq)
    local info = Quests.Describe(makeApi(), 101)
    assert_eq(info.title, "Cloth Quota", "title from the quest id")
    assert_eq(info.ready, false, "not ready to turn in")
    -- Quest 101 has no next waypoint yet.
    assert_eq(info.zone, nil, "no waypoint means no zone")
    assert_eq(info.inLog, true, "in the log")
end

local function testDescribeNotInLog(ns, assert_eq)
    local info = Quests.Describe(makeApi(), 404)
    assert_eq(info.inLog, false, "quest id outside the log")
    assert_eq(info.title, nil, "no title outside the log")
    assert_eq(info.ready, false, "not ready outside the log")
    assert_eq(info.zone, nil, "no zone outside the log")
end

local function testTooltipLinesReady(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Berry Picking", zone = "Stranglethorn Vale", ready = true, inLog = true },
        "V"
    )
    assert_eq(#lines, 3, "title, state and key hint")
    assert_eq(lines[1].text, "Quest: Berry Picking", "title line")
    assert_eq(lines[1].r, 1, "gold red")
    assert_eq(lines[1].g, 0.82, "gold green")
    assert_eq(lines[1].b, 0, "gold blue")
    assert_eq(lines[2].text, "Turn in ready", "ready line")
    assert_eq(lines[2].r, 0.1, "green red")
    assert_eq(lines[2].g, 1, "green green")
    assert_eq(lines[2].b, 0.1, "green blue")
    assert_eq(lines[3].text, "Press V to show on map", "key hint names the binding")
    assert_eq(lines[3].g, 0.6, "grey hint")
end

local function testTooltipLinesNextZone(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Cloth Quota", zone = "Elwynn Forest", ready = false, inLog = true },
        "Shift-M"
    )
    assert_eq(lines[2].text, "Next: Elwynn Forest", "zone line while not ready")
    assert_eq(lines[2].r, 1, "white red")
    assert_eq(lines[2].g, 1, "white green")
    assert_eq(lines[2].b, 1, "white blue")
    assert_eq(lines[3].text, "Press Shift-M to show on map", "compound keys read fine")
end

local function testTooltipLinesNoKey(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Cloth Quota", zone = nil, ready = false, inLog = true },
        nil
    )
    assert_eq(#lines, 2, "no state line without a zone, plus the hint")
    assert_eq(lines[2].text, "Map: minimap addon menu > Mehlo Quests", "hint without a binding")
    assert_eq(lines[2].r, 0.6, "grey red")
    assert_eq(lines[2].g, 0.6, "grey green")
    assert_eq(lines[2].b, 0.6, "grey blue")
end

local function testTooltipLinesNotInLog(ns, assert_eq)
    local lines = Quests.TooltipLines(
        { title = "Old Task", zone = nil, ready = false, inLog = false },
        nil
    )
    assert_eq(#lines, 2, "title and the not-in-log note only")
    assert_eq(lines[1].text, "Quest: Old Task", "title still shows")
    assert_eq(lines[2].text, "Not in your quest log", "outside-the-log note")
    assert_eq(lines[2].g, 0.6, "grey note")
end

local function testTooltipLinesForSeveralQuests(ns, assert_eq)
    -- Quest 101 shows only its title (no waypoint yet), quest 202 adds
    -- its turn-in line, and the key hint comes once, at the very end.
    local lines = Quests.TooltipLinesFor(makeApi(), { 101, 202 }, "V")
    assert_eq(#lines, 4, "one block per quest plus a single key hint")
    assert_eq(lines[1].text, "Quest: Cloth Quota", "first quest's block")
    assert_eq(lines[2].text, "Quest: Berry Picking", "second quest's block")
    assert_eq(lines[3].text, "Turn in ready", "second quest's state line")
    assert_eq(lines[4].text, "Press V to show on map", "one key hint, at the end")

    local unbound = Quests.TooltipLinesFor(makeApi(), { 202, 202 }, nil)
    assert_eq(#unbound, 5, "two identical quests still draw two blocks")
    assert_eq(unbound[3].text, "Quest: Berry Picking", "no hint between the blocks")
    assert_eq(unbound[5].text, "Map: minimap addon menu > Mehlo Quests", "hint without a binding")

    local single = Quests.TooltipLinesFor(makeApi(), { 202 }, "V")
    assert_eq(#single, 3, "one quest reads exactly as TooltipLines alone")
end

local function testShowOnMapInCombat(ns, assert_eq)
    local calls = { tracked = 0, details = 0, world = 0 }
    local api = makeApi({
        InCombatLockdown = function()
            return true
        end,
        SetSuperTrackedQuestID = function()
            calls.tracked = calls.tracked + 1
        end,
        QuestMapFrame_OpenToQuestDetails = function()
            calls.details = calls.details + 1
        end,
        OpenWorldMap = function()
            calls.world = calls.world + 1
        end,
    })
    assert_eq(Quests.ShowOnMap(api, 202), "combat", "combat blocks the map")
    assert_eq(calls.tracked, 0, "nothing tracked in combat")
    assert_eq(calls.details, 0, "no quest details in combat")
    assert_eq(calls.world, 0, "no world map in combat")
end

local function testShowOnMapOk(ns, assert_eq)
    local calls = { tracked = {}, details = {}, world = 0 }
    local api = makeApi({
        SetSuperTrackedQuestID = function(questID)
            calls.tracked[#calls.tracked + 1] = questID
        end,
        QuestMapFrame_OpenToQuestDetails = function(questID)
            calls.details[#calls.details + 1] = questID
        end,
        OpenWorldMap = function()
            calls.world = calls.world + 1
        end,
    })
    assert_eq(Quests.ShowOnMap(api, 202), "ok", "waypoint known, map opens")
    assert_eq(calls.tracked[1], 202, "quest super tracked")
    assert_eq(calls.details[1], 202, "quest details opened")
    assert_eq(calls.world, 0, "world map untouched when details exist")
end

local function testShowOnMapNowaypoint(ns, assert_eq)
    local calls = { tracked = {}, details = {}, world = {} }
    local api = makeApi({
        SetSuperTrackedQuestID = function(questID)
            calls.tracked[#calls.tracked + 1] = questID
        end,
        QuestMapFrame_OpenToQuestDetails = function(questID)
            calls.details[#calls.details + 1] = questID
        end,
        OpenWorldMap = function(mapID)
            calls.world[#calls.world + 1] = mapID
        end,
    })
    -- Quest 101 has no next waypoint.
    assert_eq(Quests.ShowOnMap(api, 101), "nowaypoint", "no waypoint reported")
    assert_eq(calls.tracked[1], 101, "still super tracked")
    assert_eq(calls.details[1], 101, "still opens the quest details")
    assert_eq(#calls.world, 0, "no world map without a waypoint")

    -- Without the quest details frame the world map is the fallback.
    local fallbackCalls = { world = {} }
    local fallback = makeApi({
        QuestMapFrame_OpenToQuestDetails = nil,
        OpenWorldMap = function(mapID)
            fallbackCalls.world[#fallbackCalls.world + 1] = mapID
        end,
    })
    assert_eq(Quests.ShowOnMap(fallback, 202), "ok", "fallback still succeeds")
    assert_eq(fallbackCalls.world[1], 84, "world map opens on the waypoint's map")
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
    local lines = Quests.CompartmentLines(nil)
    assert_eq(#lines, 2, "title plus one guidance line")
    assert_eq(lines[1].text, "Mehlo Quests", "tooltip title")
    assert_eq(lines[2].text, "Hover a quest item in your bags, then click here.", "what to do before any hover")
    assert_eq(lines[2].r, 0.6, "grey red")
    assert_eq(lines[2].g, 0.6, "grey green")
    assert_eq(lines[2].b, 0.6, "grey blue")
end

local function testCompartmentLinesWithHover(ns, assert_eq)
    local lines = Quests.CompartmentLines("Berry Picking")
    assert_eq(#lines, 2, "title plus one click line")
    assert_eq(lines[1].text, "Mehlo Quests", "tooltip title")
    assert_eq(lines[2].text, "Click: show Berry Picking on the map", "click line names the quest")
    assert_eq(lines[2].g, 1, "white click line")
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
        SetSuperTrackedQuestID = function(questID)
            calls.tracked[#calls.tracked + 1] = questID
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = realPrint
    _G.C_SuperTrack = nil
    assert_eq(#calls.messages, 1, "one chat line")
    assert_eq(calls.messages[1], "Mehlo Quests: hover a quest item in your bags first.", "the hover hint")
    assert_eq(#calls.tracked, 0, "nothing tracked without a hovered quest")
end

local function testCompartmentClickAfterHover(ns, assert_eq)
    Quests.RememberHovered(202, "Berry Picking")
    local calls = { messages = {}, tracked = {} }
    local realPrint = _G.print
    _G.print = function(message)
        calls.messages[#calls.messages + 1] = message
    end
    _G.C_SuperTrack = {
        SetSuperTrackedQuestID = function(questID)
            calls.tracked[#calls.tracked + 1] = questID
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = realPrint
    _G.C_SuperTrack = nil
    assert_eq(calls.tracked[1], 202, "the remembered quest is super tracked")
    assert_eq(#calls.messages, 1, "one chat line")
    assert_eq(calls.messages[1], "Mehlo Quests: no map point for this quest yet.", "the same no-waypoint line the key binding prints")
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
    assert_eq(calls.lines[1].text, "Click: show Cloth Quota on the map", "click line names the remembered quest")
    assert_eq(calls.shown, 1, "tooltip shown")
    assert_eq(calls.hidden, 1, "leave hides the tooltip")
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
        SetSuperTrackedQuestID = function(questID)
            calls.tracked[#calls.tracked + 1] = questID
        end,
    }
    _G.MehloQuests_OnCompartmentClick()
    _G.print = realPrint
    _G.C_SuperTrack = nil
    _G.C_QuestLog = realQuestLog
    assert_eq(#calls.messages, 1, "one chat line")
    assert_eq(calls.messages[1], "Mehlo Quests: hover a quest item in your bags first.", "the hover hint, not a map attempt")
    assert_eq(#calls.tracked, 0, "nothing tracked for a quest outside the log")
    local questID = Quests.LastHovered()
    assert_eq(questID, nil, "the gone quest is forgotten")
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
    assert_eq(calls.lines[1].text, "Hover a quest item in your bags, then click here.", "the hover hint replaces the click line")
    assert_eq(calls.lines[1].g, 0.6, "grey hover hint")
    assert_eq(calls.shown, 1, "tooltip shown")
    local questID = Quests.LastHovered()
    assert_eq(questID, nil, "the gone quest is forgotten")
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
    IndexBuiltOnce = testIndexBuiltOnceAndReused,
    QuestFrameEvents = testQuestFrameRegistersLogEvents,
    PlainItemFound = testPlainItemFoundByObjective,
    DescribeReady = testDescribeReady,
    DescribeNextZone = testDescribeNextZone,
    DescribeNotInLog = testDescribeNotInLog,
    LinesReady = testTooltipLinesReady,
    LinesNextZone = testTooltipLinesNextZone,
    LinesNoKey = testTooltipLinesNoKey,
    LinesNotInLog = testTooltipLinesNotInLog,
    LinesSeveralQuests = testTooltipLinesForSeveralQuests,
    ShowOnMapCombat = testShowOnMapInCombat,
    ShowOnMapOk = testShowOnMapOk,
    ShowOnMapNowaypoint = testShowOnMapNowaypoint,
    CompartmentLinesWithoutHover = testCompartmentLinesWithoutHover,
    CompartmentLinesWithHover = testCompartmentLinesWithHover,
    RememberHovered = testRememberHovered,
    CompartmentClickWithoutHover = testCompartmentClickWithoutHover,
    CompartmentClickAfterHover = testCompartmentClickAfterHover,
    CompartmentEnterAndLeave = testCompartmentEnterAndLeave,
    QuestTurnedInForgetsHover = testQuestTurnedInForgetsHover,
    QuestRemovedKeepsOrForgetsHover = testQuestRemovedKeepsOrForgetsHover,
    CompartmentClickWhenQuestGone = testCompartmentClickWhenQuestGone,
    CompartmentEnterWhenQuestGone = testCompartmentEnterWhenQuestGone,
}
