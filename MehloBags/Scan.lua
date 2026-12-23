local _, ns = ...

local Data = ns.Data

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "MehloBags"

-- Bag IDs: backpack 0, bags 1-4, reagent bag 5; character bank tabs 6-14.
-- Enum values are preferred when the client provides them, literals otherwise.
local bagIndex = _G.Enum and _G.Enum.BagIndex or nil
local FIRST_BAG = (bagIndex and bagIndex.Backpack) or 0
local LAST_BAG = (bagIndex and bagIndex.ReagentBag) or 5
local LAST_REGULAR_BAG = (bagIndex and bagIndex.Bag_4) or 4
local REAGENT_BAG = (bagIndex and bagIndex.ReagentBag) or 5
local FIRST_BANK_TAB = (bagIndex and bagIndex.CharacterBankTab_1) or 6
local LAST_BANK_TAB = (bagIndex and bagIndex.CharacterBankTab_9) or 14

local DEFAULT_MAX_ATTACHMENTS = 16

-- The bag equipped in each bag slot, the backpack through the reagent
-- bag: { [bagID] = { slots, itemID, link } }. The backpack is built in, so
-- it has a size and no item; an empty bag slot has neither and is left out.
function Scan.ReadBagContainers(api)
    local containers = {}
    for bagID = FIRST_BAG, LAST_BAG do
        local slots = api.GetContainerNumSlots(bagID) or 0
        local inventoryID = api.ContainerIDToInventoryID and bagID ~= FIRST_BAG
            and api.ContainerIDToInventoryID(bagID) or nil
        local itemID = inventoryID and api.GetInventoryItemID("player", inventoryID) or nil
        if slots > 0 then
            containers[bagID] = {
                slots = slots,
                itemID = itemID,
                link = inventoryID and api.GetInventoryItemLink("player", inventoryID) or nil,
            }
        end
    end
    return containers
end

-- Read every non-empty slot of a bag range into a flat item list,
-- together with the total number of slots seen. Each item is tagged
-- with the group name passed in.
function Scan.ReadContainers(api, firstBag, lastBag, group)
    local items = {}
    local slots = 0
    for bagID = firstBag, lastBag do
        local numSlots = api.GetContainerNumSlots(bagID) or 0
        slots = slots + numSlots
        for slot = 1, numSlots do
            local info = api.GetContainerItemInfo(bagID, slot)
            if type(info) == "table" and type(info.itemID) == "number" then
                items[#items + 1] = {
                    itemID = info.itemID,
                    count = type(info.stackCount) == "number" and info.stackCount or 1,
                    link = info.hyperlink,
                    -- Bound status and where the item sits, for BoE glows
                    -- and slot tooltips. Mail and equipped reads do not
                    -- carry these fields.
                    isBound = info.isBound,
                    bag = bagID,
                    slot = slot,
                    group = group,
                }
            end
        end
    end
    return items, slots
end

function Scan.ReadMail(api)
    local items = {}
    local numItems = api.GetInboxNumItems() or 0
    local maxAttachments = api.maxAttachments or DEFAULT_MAX_ATTACHMENTS
    for mailIndex = 1, numItems do
        for attachIndex = 1, maxAttachments do
            local _, itemID, _, count = api.GetInboxItem(mailIndex, attachIndex)
            if itemID then
                items[#items + 1] = {
                    itemID = itemID,
                    count = count or 1,
                    link = api.GetInboxItemLink(mailIndex, attachIndex),
                }
            end
        end
    end
    return items
end

function Scan.ReadEquipped(api)
    local items = {}
    local firstSlot = api.INVSLOT_FIRST_EQUIPPED or 1
    local lastSlot = api.INVSLOT_LAST_EQUIPPED or 19
    for slot = firstSlot, lastSlot do
        local itemID = api.GetInventoryItemID("player", slot)
        if itemID then
            items[#items + 1] = {
                itemID = itemID,
                count = 1,
                link = api.GetInventoryItemLink("player", slot),
            }
        end
    end
    return items
end

local function ensureRecord(db, guid)
    if type(db) ~= "table" or type(guid) ~= "string" then
        return nil
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    local record = db.characters[guid]
    if type(record) ~= "table" then
        record = {
            money = 0,
            lastSeen = 0,
            bags = {},
            bank = {},
            mail = {},
            equipped = {},
            bagItems = {},
            bagSlots = {},
            bankItems = {},
            bankTabs = {},
            mailItems = {},
            bankSeen = false,
            mailSeen = false,
        }
        db.characters[guid] = record
    end
    return record
end

-- A 0-slot read means the containers are not ready (unpurchased tab,
-- closed bank, client still loading); the saved data must survive it.
-- Bank reads go per tab: a tab reporting 0 slots keeps its previous
-- entry (bank tabs cannot be un-purchased), a tab reporting slots
-- replaces it, and the flat list and counts are rebuilt from the tabs.
function Scan.UpdateCharacter(db, api, parts)
    parts = parts or {}
    local guid = api.UnitGUID("player")
    local record = ensureRecord(db, guid)
    if not record then
        return nil
    end
    -- Who the character header shows: name, class, level, race and zone.
    -- A call returning nothing leaves its field nil instead of stale.
    -- The last name is the exception: it is kept while the first name
    -- is unchanged.
    local name, surname = api.UnitName("player")
    local className, classToken = api.UnitClass("player")
    if type(surname) == "string" and surname ~= "" then
        record.surname = surname
    elseif record.name ~= name then
        record.surname = nil
    end
    record.name = name
    record.class = classToken
    record.className = className
    record.level = api.UnitLevel("player")
    record.race = api.UnitRace("player")
    record.zone = api.GetRealZoneText()
    record.lastSeen = api.time()
    if parts.money then
        record.money = api.GetMoney() or 0
    end
    if parts.bags then
        local allItems = {}
        local bagSlots = {}
        local function readGroup(name, first, last)
            local items, slots = Scan.ReadContainers(api, first, last, name)
            bagSlots[name] = slots
            for index = 1, #items do
                allItems[#allItems + 1] = items[index]
            end
        end
        readGroup("bags", FIRST_BAG, LAST_REGULAR_BAG)
        readGroup("reagent", REAGENT_BAG, REAGENT_BAG)
        local showKeyring = type(api.ShouldShowKeyring) == "function" and api.ShouldShowKeyring()
        if showKeyring then
            local keyringID = (bagIndex and bagIndex.Keyring) or -1
            readGroup("keyring", keyringID, keyringID)
        end
        local total = 0
        for _, s in pairs(bagSlots) do
            total = total + s
        end
        if total > 0 then
            record.bags = Data.Summarize(allItems)
            record.bagItems = allItems
            record.bagSlots = bagSlots
            record.bagContainers = Scan.ReadBagContainers(api)
        end
    end
    if parts.bank then
        local bankTabs = record.bankTabs
        if type(bankTabs) ~= "table" then
            bankTabs = {}
            record.bankTabs = bankTabs
        end
        local ready = false
        for bagID = FIRST_BANK_TAB, LAST_BANK_TAB do
            local numSlots = api.GetContainerNumSlots(bagID) or 0
            if numSlots > 0 then
                ready = true
                bankTabs[bagID] = {
                    slots = numSlots,
                    items = Scan.ReadContainers(api, bagID, bagID),
                }
            end
        end
        if ready then
            record.bankItems = Data.BankItemsFromTabs(bankTabs)
            record.bank = Data.Summarize(record.bankItems)
            record.bankSeen = true
            -- When the bank was last actually read, so readers can tell how stale bank data is.
            record.bankScannedAt = api.time()
        end
    end
    if parts.mail then
        local items = Scan.ReadMail(api)
        record.mail = Data.Summarize(items)
        record.mailItems = items
        record.mailSeen = true
    end
    if parts.equipped then
        local items = Scan.ReadEquipped(api)
        record.equipped = Data.Summarize(items)
    end
    return record
end

-- Parts read per event. Bags are read on BAG_UPDATE_DELAYED, and once
-- shortly after PLAYER_ENTERING_WORLD, because a UI reload or a login does
-- not always fire BAG_UPDATE_DELAYED (an early read would see 0 slots, which
-- the all-zero guard keeps from wiping saved data).
-- Bank parts only while the bank frame is open, mail parts only while the
-- mailbox events say the inbox is readable.
local EVENT_PARTS = {
    PLAYER_LOGIN = { equipped = true, money = true },
    BAG_UPDATE_DELAYED = { bags = true },
    PLAYER_MONEY = { money = true },
    PLAYER_EQUIPMENT_CHANGED = { equipped = true },
    -- MAIL_SHOW is deliberately absent: the inbox is not loaded yet when
    -- it fires, so saving there would record nothing (or wipe real data).
    -- MAIL_INBOX_UPDATE reads the inbox once it is readable.
    MAIL_INBOX_UPDATE = { mail = true },
    -- Identity only: an empty parts table means no bag, bank or mail read.
    ZONE_CHANGED_NEW_AREA = {},
}

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "PLAYER_ENTERING_WORLD",
    "BAG_UPDATE_DELAYED",
    "PLAYER_MONEY",
    "PLAYER_EQUIPMENT_CHANGED",
    "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED",
    "MAIL_INBOX_UPDATE",
    "ZONE_CHANGED_NEW_AREA",
}

local bankOpen = false

-- The window reads this to decide whether the Bank view is live.
function Scan.IsBankOpen()
    return bankOpen == true
end

-- Globals are read lazily so loading this file never calls the client API,
-- and so tests can run before any of these exist.
local function buildApi()
    local container = _G.C_Container or {}
    local actionBar = _G.C_ActionBar or {}
    return {
        GetContainerNumSlots = container.GetContainerNumSlots,
        GetContainerItemInfo = container.GetContainerItemInfo,
        GetInboxNumItems = _G.GetInboxNumItems,
        GetInboxItem = _G.GetInboxItem,
        GetInboxItemLink = _G.GetInboxItemLink,
        GetInventoryItemID = _G.GetInventoryItemID,
        GetInventoryItemLink = _G.GetInventoryItemLink,
        ContainerIDToInventoryID = container.ContainerIDToInventoryID,
        UnitGUID = _G.UnitGUID,
        UnitName = _G.UnitName,
        UnitClass = _G.UnitClass,
        UnitLevel = _G.UnitLevel,
        UnitRace = _G.UnitRace,
        GetRealZoneText = _G.GetRealZoneText,
        GetMoney = _G.GetMoney,
        time = _G.time,
        ShouldShowKeyring = actionBar.ShouldShowKeyring,
        maxAttachments = _G.ATTACHMENTS_MAX_RECEIVE,
        INVSLOT_FIRST_EQUIPPED = _G.INVSLOT_FIRST_EQUIPPED,
        INVSLOT_LAST_EQUIPPED = _G.INVSLOT_LAST_EQUIPPED,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = Data.EnsureDB(_G.MehloBagsDB)
        _G.MehloBagsDB = ns.db
    end
    return ns.db
end

-- Nudge the open window after new data lands; the addon may not be loaded
-- (or may not have built its UI) yet, so the helper is checked first.
local function refreshUI()
    if ns.UI and ns.UI.RefreshIfShown then
        ns.UI.RefreshIfShown()
    end
end

-- BANKFRAME_OPENED fires before the bank containers are readable, so the
-- read is deferred. Without C_Timer the BAG_UPDATE_DELAYED-while-open path
-- still covers it.
local function readBankAfterDelay()
    local timer = _G.C_Timer
    if not (timer and timer.After) then
        return
    end
    timer.After(0.5, function()
        if bankOpen then
            Scan.UpdateCharacter(currentDB(), buildApi(), { bank = true })
            refreshUI()
        end
    end)
end

local CURRENT_PARTS = { bags = true, equipped = true, money = true }

-- Reads what the current character carries now. The window calls it on
-- show, so it never shows bags older than the moment it opened.
function Scan.RefreshCurrent()
    Scan.UpdateCharacter(currentDB(), buildApi(), CURRENT_PARTS)
end

local function refreshCurrentSoon()
    local function run()
        Scan.RefreshCurrent()
        -- The button pools are built right after the first bag read so
        -- they exist before any combat.
        if ns.UI and ns.UI.PrepareSecure then
            ns.UI.PrepareSecure()
        end
        refreshUI()
    end
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(1, run)
    else
        run()
    end
end

local function handleEvent(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName == ADDON_NAME then
            currentDB()
        end
        return
    end
    if event == "BANKFRAME_CLOSED" then
        -- The window shows the live bank buttons only while the bank is
        -- open, so it redraws on both edges.
        bankOpen = false
        refreshUI()
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        refreshCurrentSoon()
        return
    end
    if event == "BANKFRAME_OPENED" then
        -- The window shows the live bank buttons only while the bank is
        -- open, so it redraws on both edges.
        bankOpen = true
        readBankAfterDelay()
        refreshUI()
        return
    end
    local parts = EVENT_PARTS[event]
    if not parts then
        return
    end
    if event == "BAG_UPDATE_DELAYED" and bankOpen then
        parts = { bags = true, bank = true }
    end
    Scan.UpdateCharacter(currentDB(), buildApi(), parts)
    refreshUI()
end

local frame = CreateFrame("Frame")
for index = 1, #REGISTERED_EVENTS do
    frame:RegisterEvent(REGISTERED_EVENTS[index])
end
frame:SetScript("OnEvent", handleEvent)
