local _, ns = ...

local Figure = {}
ns.Figure = Figure

-- Draws another character in its saved gear on a ModelScene. Loading this
-- file touches no client API and creates no frame: everything here is
-- built lazily on the first Show, so the test runner and older clients
-- can load the file without a client behind it.

-- True when the record carries enough race data to dress a figure here:
-- a race file string the scene can look an actor up by, and a sex the
-- client understands (2 or 3).
function Figure.Known(record)
    if type(record) ~= "table" then
        return false
    end
    if type(record.raceFile) ~= "string" or record.raceFile == "" then
        return false
    end
    return record.sex == 2 or record.sex == 3
end

-- The account lookup state: which guid is being asked about, how many
-- times it was asked, whether a retry timer is out, and a generation
-- counter so timers scheduled for one guid do not fire into the next.
local lookGuid
local asks = 0
local pending = false
local lookGen = 0

-- Ask the account what race and sex a guid is, saving the answer on the
-- record. Returns true once the record is known enough to draw; false
-- means not yet, and again is called when the answer may have changed.
-- Asking stops after six tries so an unknown guid never asks forever.
function Figure.Look(guid, record, again)
    if lookGuid ~= guid then
        lookGuid = guid
        asks = 0
        pending = false
        lookGen = lookGen + 1
    end
    if Figure.Known(record) then
        return true
    end
    if pending or asks >= 6 or type(_G.GetPlayerInfoByGUID) ~= "function" then
        return false
    end
    asks = asks + 1
    -- The client answers localizedClass, englishClass, localizedRace,
    -- englishRace, sex, name, realm, level; it may return nothing at all
    -- while the account data is still loading.
    local ok, _, _, raceName, raceFile, sex = pcall(_G.GetPlayerInfoByGUID, guid)
    if ok then
        -- Only a real answer replaces what is saved; nil never wipes a
        -- known race or sex.
        if type(raceFile) == "string" and raceFile ~= "" then
            record.raceFile = raceFile
        end
        if type(raceName) == "string" and raceName ~= "" then
            record.raceName = raceName
        end
        if sex == 2 or sex == 3 then
            record.sex = sex
        end
        if Figure.Known(record) then
            return true
        end
    end
    if asks < 6 and _G.C_Timer and _G.C_Timer.After then
        -- One retry, a second later; a timer from an older guid dies on
        -- its generation check instead of answering the wrong character.
        pending = true
        local gen = lookGen
        _G.C_Timer.After(1, function()
            if gen ~= lookGen then
                return
            end
            pending = false
            again()
        end)
    end
    return false
end

-- The race id to draw with: the saved one when there is one, otherwise
-- the id of the first race whose file string matches, preferring the one
-- whose localized name matches too (two races can share a file string).
function Figure.RaceID(record)
    if type(record) == "table" and type(record.raceID) == "number" then
        return record.raceID
    end
    local raceFile = type(record) == "table" and record.raceFile or nil
    local raceName = type(record) == "table" and record.raceName or nil
    local info = _G.C_CreatureInfo
    if type(raceFile) ~= "string"
        or type(info) ~= "table"
        or type(info.GetRaceInfo) ~= "function" then
        return nil
    end
    local firstMatch
    for id = 1, 120 do
        local ok, race = pcall(info.GetRaceInfo, id)
        if ok and type(race) == "table"
            and type(race.clientFileString) == "string"
            and string.lower(race.clientFileString) == string.lower(raceFile) then
            if race.raceName == raceName then
                return id
            end
            if firstMatch == nil then
                firstMatch = id
            end
        end
    end
    return firstMatch
end

-- The slots to dress, in dress order. Neck, rings, trinkets and ammo are
-- never drawn, and the range slot joins only when both hands are empty.
-- The main hand goes on last: when the played character cannot use two
-- weapons, the client keeps only the last one put on.
local BASE_SLOTS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 15, 19, 17, 16 }

-- The dress list: one entry per worn slot worth drawing, with the hand
-- name for the two weapon slots so weapons land in the right hand.
local function dressItems(record)
    local list = {}
    local slots = type(record) == "table" and type(record.slots) == "table"
        and record.slots or nil
    if not slots then
        return list
    end
    local order = {}
    for index = 1, #BASE_SLOTS do
        order[#order + 1] = BASE_SLOTS[index]
    end
    local handWorn = (type(slots[16]) == "table"
            and (slots[16].itemID or slots[16].link) ~= nil)
        or (type(slots[17]) == "table"
            and (slots[17].itemID or slots[17].link) ~= nil)
    if not handWorn then
        order[#order + 1] = 18
    end
    for index = 1, #order do
        local slot = order[index]
        local entry = slots[slot]
        if type(entry) == "table" and type(entry.link) == "string" and entry.link ~= "" then
            list[#list + 1] = {
                link = entry.link,
                itemID = type(entry.itemID) == "number" and entry.itemID or nil,
                hand = slot == 16 and "MAINHANDSLOT"
                    or slot == 17 and "SECONDARYHANDSLOT"
                    or nil,
            }
        end
    end
    return list
end

-- Whether an item's data is fully readable; an answer that is not a
-- clear "not cached" counts as cached, so a missing or odd client never
-- stalls the draw.
local function isItemCached(itemID)
    local item = _G.C_Item
    if type(item) ~= "table" or type(item.IsItemDataCachedByID) ~= "function" then
        return true
    end
    local ok, cached = pcall(item.IsItemDataCachedByID, itemID)
    if not ok then
        return true
    end
    return cached ~= false
end

-- True when every numbered item in the list is readable; a missing API
-- counts as all cached so the draw is never held back by one.
local function allCached(items)
    for index = 1, #items do
        local itemID = items[index].itemID
        if type(itemID) == "number" and not isItemCached(itemID) then
            return false
        end
    end
    return true
end

-- The figure state. One scene and one hover frame serve every draw; the
-- generation counter retires timers from an older draw.
local scene
local actor
local hover
local current
local shownKey
local generation = 0
local waiting = false
local failed = false
local complete = false

-- The hover frame over the drawn figure: it carries the character's name
-- and an explanation on the shared tooltip. Creating it once and reusing
-- it keeps the scene area from piling up frames; a failure to create it
-- only means no tooltip, never a broken draw.
local function showHover()
    if not current then
        return
    end
    if not hover then
        local ok = pcall(function()
            hover = _G.CreateFrame("Frame", nil, current.parent)
            local rect = current.rect
            hover:SetPoint("TOPLEFT", current.parent, "TOPLEFT", rect.left, rect.top)
            hover:SetPoint("BOTTOMRIGHT", current.parent, "BOTTOMRIGHT", -rect.left, rect.bottom)
            hover:EnableMouse(true)
            hover:SetScript("OnEnter", function(self)
                local tooltip = _G.GameTooltip
                if tooltip then
                    tooltip:SetOwner(self, "ANCHOR_RIGHT")
                    tooltip:AddLine(current.title)
                    tooltip:AddLine(current.body, 1, 1, 1, true)
                    tooltip:Show()
                end
            end)
            local function release(self)
                local tooltip = _G.GameTooltip
                if tooltip and tooltip.IsOwned and tooltip:IsOwned(self) then
                    tooltip:Hide()
                end
            end
            hover:SetScript("OnLeave", release)
            hover:SetScript("OnHide", release)
            -- Clicks pass through, so a drag that starts on the figure still
            -- moves the window. Setting a hover script turns clicks back on,
            -- so this comes after the scripts.
            hover:SetMouseClickEnabled(false)
        end)
        if not ok then
            hover = nil
        end
    end
    if hover then
        hover:Show()
    end
end

-- Dress the actor. Every client call sits inside one pcall so a missing
-- template, a failed transition or a failed model never breaks the
-- window; the log-in line takes over instead.
local function draw(items, ready)
    local record = current.record
    local ok = pcall(function()
        if not scene then
            scene = _G.CreateFrame("ModelScene", nil, current.parent,
                "NonInteractableModelSceneMixinTemplate")
            local rect = current.rect
            scene:SetPoint("TOPLEFT", current.parent, "TOPLEFT", rect.left, rect.top)
            scene:SetPoint("BOTTOMRIGHT", current.parent, "BOTTOMRIGHT", -rect.left, rect.bottom)
        end
        scene:Show()
        scene:TransitionToModelSceneID(596,
            _G.CAMERA_TRANSITION_TYPE_IMMEDIATE,
            _G.CAMERA_MODIFICATION_TYPE_DISCARD, true)
        -- Without this the previous figure stays on screen behind the
        -- new one, wearing its own gear.
        if actor then
            actor:ClearModel()
        end
        local found = scene:GetPlayerActor(nil, nil, string.lower(record.raceFile), record.sex)
        if not found then
            error("no actor")
        end
        actor = found
        -- Argument order: unit, sheatheWeapons, autoDress, hideWeapons,
        -- usePlayerNativeForm, holdBowString, customRaceID.
        if actor:SetModelByUnit("player", false, false, false, true, false, current.raceID) == false then
            error("no model")
        end
        for index = 1, #items do
            local entry = items[index]
            pcall(actor.TryOn, actor, entry.link, entry.hand)
        end
    end)
    if not ok then
        if scene then
            pcall(scene.Hide, scene)
        end
        failed = true
        if current.onFail then
            current.onFail()
        end
        return
    end
    complete = ready
    showHover()
end

-- Show a character in its saved gear. The key covers everything the
-- drawn figure depends on: the guid, the race id, the sex and every
-- item link, so any change redraws and any repeat is a no-op.
function Figure.Show(args)
    if type(args) ~= "table" then
        return
    end
    -- The latest arguments win, even on a repeat: a refresh that only
    -- changes the tooltip text still updates it.
    current = args
    local items = dressItems(args.record)
    local parts = {
        tostring(args.guid),
        tostring(args.raceID),
        tostring(type(args.record) == "table" and args.record.sex or nil),
    }
    for index = 1, #items do
        parts[#parts + 1] = items[index].link
    end
    local key = table.concat(parts, "|")
    if key == shownKey then
        if failed then
            if args.onFail then
                args.onFail()
            end
            return
        end
        if waiting then
            return
        end
        -- Already drawn and nothing loading: nothing to do. Only a draw
        -- that finished with items still loading is worth another try.
        if complete or not allCached(items) then
            return
        end
    end
    Figure.Clear()
    shownKey = key
    local gen = generation
    -- Ask once for every item whose data is not readable yet; the client
    -- can answer a request inside the call itself.
    for index = 1, #items do
        local itemID = items[index].itemID
        if type(itemID) == "number" and not isItemCached(itemID) then
            local item = _G.C_Item
            if type(item) == "table" and type(item.RequestLoadItemDataByID) == "function" then
                pcall(item.RequestLoadItemDataByID, itemID)
            end
        end
    end
    -- Wait for the item data to load before dressing, with a bounded
    -- number of tries so a never-loading item still draws a figure.
    local tries = 0
    local function step()
        if gen ~= generation then
            return
        end
        local ready = allCached(items)
        if ready or tries >= 10 or not (_G.C_Timer and _G.C_Timer.After) then
            waiting = false
            draw(items, ready)
            return
        end
        tries = tries + 1
        waiting = true
        _G.C_Timer.After(0.2, step)
    end
    step()
end

-- Take the figure off the screen. The lookup state is kept: a guid that
-- could not be answered is not asked about again from scratch.
function Figure.Clear()
    generation = generation + 1
    shownKey = nil
    waiting = false
    failed = false
    complete = false
    if scene then
        pcall(scene.Hide, scene)
    end
    if hover then
        pcall(hover.Hide, hover)
    end
end

-- Forget everything, the lookup state included: the window reopened, or
-- the selection has no figure of this kind.
function Figure.Reset()
    Figure.Clear()
    lookGuid = nil
    asks = 0
    pending = false
    lookGen = lookGen + 1
end
