local _, ns = ...

local Data = ns.Data

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "AltInventory"

-- Bag IDs: backpack 0, bags 1-4, reagent bag 5; character bank tabs 6-14.
-- Enum values are preferred when the client provides them, literals otherwise.
local bagIndex = _G.Enum and _G.Enum.BagIndex or nil
local FIRST_BAG = (bagIndex and bagIndex.Backpack) or 0
local LAST_BAG = (bagIndex and bagIndex.ReagentBag) or 5
local FIRST_BANK_TAB = (bagIndex and bagIndex.CharacterBankTab_1) or 6
local LAST_BANK_TAB = (bagIndex and bagIndex.CharacterBankTab_9) or 14

local DEFAULT_MAX_ATTACHMENTS = 16

-- Read every non-empty slot of a bag range into a flat item list,
-- together with the total number of slots seen.
function Scan.ReadContainers(api, firstBag, lastBag)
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
            bankItems = {},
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
function Scan.UpdateCharacter(db, api, parts)
    parts = parts or {}
    local guid = api.UnitGUID("player")
    local record = ensureRecord(db, guid)
    if not record then
        return nil
    end
    local name, surname = api.UnitName("player")
    local _, classToken = api.UnitClass("player")
    record.name = name
    record.surname = surname
    record.class = classToken
    record.lastSeen = api.time()
    if parts.money then
        record.money = api.GetMoney() or 0
    end
    if parts.bags then
        local items, slots = Scan.ReadContainers(api, FIRST_BAG, LAST_BAG)
        if slots > 0 then
            record.bags = Data.Summarize(items)
            record.bagItems = items
        end
    end
    if parts.bank then
        local items, slots = Scan.ReadContainers(api, FIRST_BANK_TAB, LAST_BANK_TAB)
        if slots > 0 then
            record.bank = Data.Summarize(items)
            record.bankItems = items
            record.bankSeen = true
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

-- Parts read per event. Bank parts only while the bank frame is open,
-- mail parts only while the mailbox events say the inbox is readable.
local EVENT_PARTS = {
    PLAYER_LOGIN = { bags = true, equipped = true, money = true },
    BAG_UPDATE_DELAYED = { bags = true },
    PLAYER_MONEY = { money = true },
    PLAYER_EQUIPMENT_CHANGED = { equipped = true },
    BANKFRAME_OPENED = { bank = true },
    MAIL_SHOW = { mail = true },
    MAIL_INBOX_UPDATE = { mail = true },
}

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "BAG_UPDATE_DELAYED",
    "PLAYER_MONEY",
    "PLAYER_EQUIPMENT_CHANGED",
    "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED",
    "MAIL_SHOW",
    "MAIL_INBOX_UPDATE",
}

local bankOpen = false

-- Globals are read lazily so loading this file never calls the client API,
-- and so tests can run before any of these exist.
local function buildApi()
    local container = _G.C_Container or {}
    return {
        GetContainerNumSlots = container.GetContainerNumSlots,
        GetContainerItemInfo = container.GetContainerItemInfo,
        GetInboxNumItems = _G.GetInboxNumItems,
        GetInboxItem = _G.GetInboxItem,
        GetInboxItemLink = _G.GetInboxItemLink,
        GetInventoryItemID = _G.GetInventoryItemID,
        GetInventoryItemLink = _G.GetInventoryItemLink,
        UnitGUID = _G.UnitGUID,
        UnitName = _G.UnitName,
        UnitClass = _G.UnitClass,
        GetMoney = _G.GetMoney,
        time = _G.time,
        maxAttachments = _G.ATTACHMENTS_MAX_RECEIVE,
        INVSLOT_FIRST_EQUIPPED = _G.INVSLOT_FIRST_EQUIPPED,
        INVSLOT_LAST_EQUIPPED = _G.INVSLOT_LAST_EQUIPPED,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = Data.EnsureDB(_G.AltInventoryDB)
        _G.AltInventoryDB = ns.db
    end
    return ns.db
end

local function handleEvent(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName == ADDON_NAME then
            currentDB()
        end
        return
    end
    if event == "BANKFRAME_CLOSED" then
        bankOpen = false
        return
    end
    if event == "BANKFRAME_OPENED" then
        bankOpen = true
    end
    local parts = EVENT_PARTS[event]
    if not parts then
        return
    end
    if event == "BAG_UPDATE_DELAYED" and bankOpen then
        parts = { bags = true, bank = true }
    end
    Scan.UpdateCharacter(currentDB(), buildApi(), parts)
end

local frame = CreateFrame("Frame")
for index = 1, #REGISTERED_EVENTS do
    frame:RegisterEvent(REGISTERED_EVENTS[index])
end
frame:SetScript("OnEvent", handleEvent)
