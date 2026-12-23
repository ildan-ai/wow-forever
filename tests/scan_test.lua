local ns = ...

-- A fake of the WoW API surface Scan reads. `bags` maps bagID to a slot list
-- where nil entries are empty slots.
local function fakeApi(opts)
    opts = opts or {}
    local bags = opts.bags or {}
    local api = {}

    function api.GetContainerNumSlots(bagID)
        local slots = bags[bagID]
        return slots and slots.n or 0
    end

    function api.GetContainerItemInfo(bagID, slot)
        local slots = bags[bagID]
        return slots and slots[slot] or nil
    end

    function api.GetInboxNumItems()
        return #(opts.mail or {})
    end

    function api.GetInboxItem(mailIndex, attachIndex)
        local attachment = opts.mail[mailIndex][attachIndex]
        if not attachment then return nil end
        return attachment.name, attachment.itemID, nil, attachment.count
    end

    function api.GetInboxItemLink(mailIndex, attachIndex)
        local attachment = opts.mail[mailIndex][attachIndex]
        return attachment and attachment.link or nil
    end

    function api.GetInventoryItemID(_, slot)
        local item = (opts.equipped or {})[slot]
        return item and item.itemID or nil
    end

    function api.GetInventoryItemLink(_, slot)
        local item = (opts.equipped or {})[slot]
        return item and item.link or nil
    end

    api.UnitGUID = function() return "guid-rogue" end
    api.UnitName = function() return "Mehl", "Oa" end
    api.UnitClass = function() return "Rogue", "ROGUE" end
    api.UnitLevel = function() return opts.level end
    api.UnitRace = function() return opts.race, opts.raceToken end
    api.GetRealZoneText = function() return opts.zone end
    api.GetMoney = function() return opts.money or 0 end
    api.time = function() return 500 end
    api.maxAttachments = 16
    return api
end

local function item(itemID, count, link)
    return { itemID = itemID, stackCount = count, hyperlink = link }
end

local function backpack()
    return { [0] = { n = 4, item(2320, 5, "[Linen Cloth]"), nil, item(2589, 1, "[Wool Cloth]") } }
end

local function savedRogue()
    return {
        version = 1,
        characters = {
            ["guid-rogue"] = {
                name = "Mehl", class = "ROGUE", money = 0, lastSeen = 1,
                bags = { [111] = 1 }, bank = { [222] = 3 }, mail = {}, equipped = {},
                bagItems = { { itemID = 111, count = 1, link = "[Old Bag Item]" } },
                bankItems = { { itemID = 222, count = 3, link = "[Old Bank Item]" } },
                mailItems = {}, bankSeen = true, mailSeen = false,
            },
        },
    }
end

local tests = {}

function tests.ReadContainersSkipsEmptySlotsAndCountsSlots(ns, assert_eq)
    local items, slots = ns.Scan.ReadContainers(fakeApi({ bags = backpack() }), 0, 4)
    assert_eq(slots, 4, "slots summed across bags")
    assert_eq(#items, 2, "empty slots skipped")
    assert_eq(items[1].itemID, 2320, "slot order kept")
    assert_eq(items[1].count, 5, "stack count read")
    assert_eq(items[2].link, "[Wool Cloth]", "link read")
end

function tests.UpdateWithZeroBankSlotsKeepsSavedBank(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = backpack() }), { bank = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bank[222], 3, "saved bank counts kept")
    assert_eq(#record.bankItems, 1, "saved bank items kept")
end

function tests.UpdateWithZeroBagSlotsKeepsSavedBags(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({}), { bags = true })
    assert_eq(db.characters["guid-rogue"].bags[111], 1, "saved bags kept when not ready")
end

function tests.UpdateBankReadsCharacterBankTabs(ns, assert_eq)
    local db = savedRogue()
    local bags = { [6] = { n = 2, item(4306, 20, "[Silk Cloth]") }, [14] = { n = 1, item(4306, 5, "[Silk Cloth]") } }
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = bags }), { bank = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bank[4306], 25, "tabs 6 through 14 summed")
    assert_eq(record.bank[222], nil, "old bank replaced by a real read")
    assert_eq(record.bankSeen, true, "bank marked seen")
    assert_eq(record.bankTabs[6].slots, 2, "tab 6 slot count saved")
    assert_eq(record.bankTabs[14].slots, 1, "tab 14 slot count saved")
    assert_eq(record.bankTabs[6].items[1].itemID, 4306, "tab 6 items saved per tab")
end

function tests.BankReadStampsTheScanTime(ns, assert_eq)
    local db = savedRogue()
    local bags = { [6] = { n = 2, item(4306, 20, "[Silk Cloth]") } }
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = bags }), { bank = true })
    assert_eq(db.characters["guid-rogue"].bankScannedAt, 500, "bank scan time is the api clock")
end

function tests.ZeroSlotBankReadLeavesTheScanTimeAlone(ns, assert_eq)
    local db = savedRogue()
    db.characters["guid-rogue"].bankScannedAt = 321
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = backpack() }), { bank = true })
    assert_eq(db.characters["guid-rogue"].bankScannedAt, 321, "unready bank keeps the old scan time")
end

function tests.BagReadDoesNotStampTheBankScanTime(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = backpack() }), { bags = true })
    assert_eq(db.characters["guid-rogue"].bankScannedAt, nil, "a bag scan is not a bank scan")
end

-- A character whose bank was already read once, with tab 7 saved.
local function savedRogueWithTabs()
    local db = savedRogue()
    local record = db.characters["guid-rogue"]
    record.bankTabs = {
        [7] = { slots = 3, items = { { itemID = 222, count = 3, link = "[Old Bank Item]" } } },
    }
    return db
end

function tests.BankReadWithMissingTabKeepsSavedTab(ns, assert_eq)
    local db = savedRogueWithTabs()
    -- Tab 6 is ready, tab 7 is not loaded yet and reports 0 slots.
    local bags = { [6] = { n = 2, item(4306, 20, "[Silk Cloth]") } }
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = bags }), { bank = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bankTabs[7].slots, 3, "zero-slot tab keeps its saved entry")
    assert_eq(record.bankTabs[6].slots, 2, "ready tab replaces its entry")
    assert_eq(record.bank[222], 3, "saved tab counts kept")
    assert_eq(record.bank[4306], 20, "read tab counts added")
    assert_eq(#record.bankItems, 2, "flat list holds both tabs")
    assert_eq(record.bankItems[1].itemID, 4306, "tab 6 items first")
    assert_eq(record.bankItems[2].itemID, 222, "tab 7 items second, in bagID order")
end

function tests.LaterBankReadReplacesAnEarlierTab(ns, assert_eq)
    local db = savedRogueWithTabs()
    local first = { [6] = { n = 2, item(4306, 20, "[Silk Cloth]") } }
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = first }), { bank = true })
    -- Later visit: tab 7 is now loaded, while tab 6 reports 0 slots.
    local later = { [7] = { n = 1, item(4306, 2, "[Silk Cloth]") } }
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = later }), { bank = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bankTabs[6].slots, 2, "zero-slot tab 6 kept from before")
    assert_eq(record.bankTabs[7].slots, 1, "present tab 7 replaces its entry")
    assert_eq(record.bank[4306], 22, "both tabs summed")
    assert_eq(record.bank[222], nil, "replaced tab items dropped")
    assert_eq(#record.bankItems, 2, "flat list rebuilt from tabs")
    assert_eq(record.bankItems[2].itemID, 4306, "new tab 7 item present")
end

function tests.SurnameStoredFromUnitName(ns, assert_eq)
    local db = { version = 1, characters = {} }
    ns.Scan.UpdateCharacter(db, fakeApi({ money = 1234 }), { money = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.name, "Mehl", "first name")
    assert_eq(record.surname, "Oa", "surname from the second return")
    assert_eq(record.class, "ROGUE", "class file token")
    assert_eq(record.money, 1234, "money read")
    assert_eq(record.lastSeen, 500, "last seen stamped")
end

function tests.IdentityFieldsStoredFromUnitCalls(ns, assert_eq)
    local db = { version = 1, characters = {} }
    ns.Scan.UpdateCharacter(db, fakeApi({
        level = 12, race = "Night Elf", raceToken = "NIGHTELF", zone = "Stormwind City",
    }), { money = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.level, 12, "level from UnitLevel")
    assert_eq(record.race, "Night Elf", "localized race from UnitRace")
    assert_eq(record.className, "Rogue", "localized class name from UnitClass")
    assert_eq(record.zone, "Stormwind City", "zone from GetRealZoneText")
end

function tests.MissingIdentityValuesStayNil(ns, assert_eq)
    local db = savedRogue()
    local record = db.characters["guid-rogue"]
    record.level = 99
    record.race = "Old Race"
    record.zone = "Old Zone"
    ns.Scan.UpdateCharacter(db, fakeApi({}), { money = true })
    assert_eq(record.name, "Mehl", "name still stored")
    assert_eq(record.class, "ROGUE", "class token still stored")
    assert_eq(record.level, nil, "no level reported")
    assert_eq(record.race, nil, "no race reported")
    assert_eq(record.zone, nil, "no zone reported")
end

function tests.PartsNotListedAreLeftUntouched(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({ bags = backpack(), money = 99 }), { money = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.money, 99, "money updated")
    assert_eq(record.bags[111], 1, "bags untouched")
    assert_eq(record.bank[222], 3, "bank untouched")
end

function tests.ReadMailAndEquipped(ns, assert_eq)
    local api = fakeApi({
        mail = { { { itemID = 2320, count = 2, link = "[Linen Cloth]" } }, {} },
        equipped = { [1] = { itemID = 7000, link = "[Cap]" }, [19] = { itemID = 7001, link = "[Tabard]" } },
    })
    local mail = ns.Scan.ReadMail(api)
    assert_eq(#mail, 1, "one attachment")
    assert_eq(mail[1].count, 2, "attachment count")
    local equipped = ns.Scan.ReadEquipped(api)
    assert_eq(#equipped, 2, "slots 1 through 19 read")
    assert_eq(equipped[2].itemID, 7001, "last equipped slot read")
    assert_eq(mail[1].bag, nil, "mail items carry no bag or slot")
    assert_eq(equipped[1].bag, nil, "equipped items carry no bag or slot")
end

-- Stub just the client globals the scanner reads for the current character,
-- run fn, then put the globals back so other tests see a clean world.
-- containerCalls counts GetContainerNumSlots invocations so tests can
-- prove a scan read no bags.
local containerCalls = 0
local function withClient(fn)
    local names = { "C_Container", "C_Timer", "UnitGUID", "UnitName", "UnitClass",
        "UnitLevel", "UnitRace", "GetRealZoneText",
        "GetMoney", "time", "GetInventoryItemID", "GetInventoryItemLink" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    _G.C_Container = {
        GetContainerNumSlots = function(bagID)
            containerCalls = containerCalls + 1
            return bagID == 0 and 2 or 0
        end,
        GetContainerItemInfo = function(bagID, slot)
            if bagID == 0 and slot == 1 then
                return { itemID = 2320, stackCount = 5, hyperlink = "[Linen Cloth]" }
            end
        end,
    }
    _G.C_Timer = { After = function(_, callback) callback() end }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.UnitName = function() return "Mehl", "Oa" end
    _G.UnitClass = function() return "Rogue", "ROGUE" end
    _G.UnitLevel = function() return 70 end
    _G.UnitRace = function() return "Scourge", "SCOURGE" end
    _G.GetRealZoneText = function() return "Dalaran" end
    _G.GetMoney = function() return 0 end
    _G.time = function() return 500 end
    _G.GetInventoryItemID = function() return nil end
    _G.GetInventoryItemLink = function() return nil end
    containerCalls = 0
    local ok, err = pcall(fn)
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

function tests.EnteringWorldReadsBags(ns, assert_eq)
    withClient(function()
        ns.db = { version = 1, characters = {} }
        local found = false
        for _, event in ipairs(ns.scanWiring.events) do
            if event == "PLAYER_ENTERING_WORLD" then found = true end
        end
        assert_eq(found, true, "PLAYER_ENTERING_WORLD registered")
        ns.scanWiring.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        assert_eq(ns.db.characters["guid-rogue"].bags[2320], 5, "bags read after a reload")
    end)
end

-- A zone change must refresh the identity fields only: the header cannot
-- read "Mulgore" while the character stands in the Barrens, and no bag,
-- bank or mail read may run for it.
function tests.ZoneChangedUpdatesIdentityOnly(ns, assert_eq)
    withClient(function()
        ns.db = { version = 1, characters = {} }
        local found = false
        for _, event in ipairs(ns.scanWiring.events) do
            if event == "ZONE_CHANGED_NEW_AREA" then found = true end
        end
        assert_eq(found, true, "ZONE_CHANGED_NEW_AREA registered")
        _G.GetRealZoneText = function() return "The Barrens" end
        ns.scanWiring.scripts.OnEvent(nil, "ZONE_CHANGED_NEW_AREA")
        local record = ns.db.characters["guid-rogue"]
        assert_eq(record.zone, "The Barrens", "zone read on zone change")
        assert_eq(record.lastSeen, 500, "last seen stamped on zone change")
        assert_eq(record.name, "Mehl", "identity read on zone change")
        assert_eq(record.bags[2320], nil, "no bag read on zone change")
        assert_eq(containerCalls, 0, "GetContainerNumSlots not called")
    end)
end

function tests.RefreshCurrentReadsBags(ns, assert_eq)
    withClient(function()
        ns.db = { version = 1, characters = {} }
        assert_eq(type(ns.Scan.RefreshCurrent), "function", "RefreshCurrent exists")
        ns.Scan.RefreshCurrent()
        assert_eq(ns.db.characters["guid-rogue"].bags[2320], 5, "bags read on demand")
    end)
end

function tests.RefreshCurrentStoresIdentity(ns, assert_eq)
    withClient(function()
        ns.db = { version = 1, characters = {} }
        ns.Scan.RefreshCurrent()
        local record = ns.db.characters["guid-rogue"]
        assert_eq(record.level, 70, "level read on demand")
        assert_eq(record.race, "Scourge", "localized race read on demand")
        assert_eq(record.className, "Rogue", "localized class name read on demand")
        assert_eq(record.zone, "Dalaran", "zone read on demand")
    end)
end

function tests.BagsReadStoresBagSlots(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeApi({ bags = backpack() })
    ns.Scan.UpdateCharacter(db, api, { bags = true })
    local record = db.characters["guid-rogue"]
    assert_eq(type(record.bagSlots), "table", "bagSlots table created")
    assert_eq(record.bagSlots.bags, 4, "bags group slot count")
    assert_eq(record.bagSlots.reagent, 0, "reagent bag with 0 slots")
    assert_eq(record.bagSlots.keyring, nil, "no keyring group without ShouldShowKeyring")
end

function tests.BagsReadTagsItemsWithGroup(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeApi({ bags = backpack() })
    ns.Scan.UpdateCharacter(db, api, { bags = true })
    local record = db.characters["guid-rogue"]
    assert_eq(#record.bagItems, 2, "two items")
    assert_eq(record.bagItems[1].group, "bags", "first item tagged with group")
    assert_eq(record.bagItems[2].group, "bags", "second item tagged with group")
end

function tests.BagsReadIncludesKeyringWhenAvailable(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local bags = backpack()
    -- Add a keyring slot.
    bags[-1] = { n = 1, item(13183, 1, "[Skeleton Key]") }
    local api = fakeApi({ bags = bags })
    api.ShouldShowKeyring = function() return true end
    ns.Scan.UpdateCharacter(db, api, { bags = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bagSlots.bags, 4, "bags slot count")
    assert_eq(record.bagSlots.keyring, 1, "keyring slot count")
    assert_eq(record.bags[13183], 1, "keyring item in counts")
    assert_eq(#record.bagItems, 3, "three items total: two from backback, one key")
    -- The key item is in the last position; find it by group tag.
    local foundKey = false
    for i = 1, #record.bagItems do
        if record.bagItems[i].group == "keyring" then
            foundKey = true
            assert_eq(record.bagItems[i].itemID, 13183, "key item ID")
        end
    end
    assert_eq(foundKey, true, "keyring item found")
end

-- The scan must save where the item sits and whether it is bound, for
-- bag, keyring and bank tab items alike. Without these the addon cannot
-- glow BoE items or show slot locations.
function tests.ReadContainersSavesBoundBagAndSlot(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local bags = {
        [0] = { n = 2,
            { itemID = 2320, stackCount = 5, hyperlink = "[Linen Cloth]", isBound = true },
            { itemID = 2589, stackCount = 1, hyperlink = "[Wool Cloth]", isBound = false },
        },
        [-1] = { n = 1, { itemID = 13183, stackCount = 1, hyperlink = "[Skeleton Key]", isBound = true } },
        [6] = { n = 1, { itemID = 4306, stackCount = 20, hyperlink = "[Silk Cloth]", isBound = false } },
    }
    local api = fakeApi({ bags = bags })
    api.ShouldShowKeyring = function() return true end
    ns.Scan.UpdateCharacter(db, api, { bags = true, bank = true })
    local record = db.characters["guid-rogue"]

    assert_eq(#record.bagItems, 3, "backpack items plus keyring item")
    assert_eq(record.bagItems[1].isBound, true, "bound flag saved for bag item")
    assert_eq(record.bagItems[1].bag, 0, "backpack bag ID saved")
    assert_eq(record.bagItems[1].slot, 1, "slot number saved")
    assert_eq(record.bagItems[2].isBound, false, "unbound flag saved")
    assert_eq(record.bagItems[2].bag, 0, "second item bag ID saved")
    assert_eq(record.bagItems[2].slot, 2, "second item slot number saved")
    assert_eq(record.bagItems[3].isBound, true, "keyring bound flag saved")
    assert_eq(record.bagItems[3].bag, -1, "keyring reads as bag -1")
    assert_eq(record.bagItems[3].slot, 1, "keyring slot number saved")

    assert_eq(record.bankTabs[6].items[1].isBound, false, "bank tab bound flag saved")
    assert_eq(record.bankTabs[6].items[1].bag, 6, "bank tab bag ID saved")
    assert_eq(record.bankTabs[6].items[1].slot, 1, "bank tab slot number saved")
    assert_eq(record.bankItems[1].bag, 6, "flat bank list carries bag")
    assert_eq(record.bankItems[1].slot, 1, "flat bank list carries slot")
end

function tests.BagsReadSkipsKeyringWhenFunctionAbsent(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local bags = backpack()
    bags[-1] = { n = 1, item(13183, 1, "[Skeleton Key]") }
    local api = fakeApi({ bags = bags })
    -- No ShouldShowKeyring at all.
    ns.Scan.UpdateCharacter(db, api, { bags = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bagSlots.keyring, nil, "keyring not read")
end

function tests.BagsReadIncludesReagentBag(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local bags = backpack()
    bags[5] = { n = 2, item(3371, 20, "[Empty Vial]") }
    local api = fakeApi({ bags = bags })
    ns.Scan.UpdateCharacter(db, api, { bags = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.bagSlots.bags, 4, "bags slot count")
    assert_eq(record.bagSlots.reagent, 2, "reagent bag slot count")
    assert_eq(record.bags[3371], 20, "reagent item in counts")
    assert_eq(#record.bagItems, 3, "three items total")
    -- Check that the reagent item has the right group tag.
    local found = false
    for i = 1, #record.bagItems do
        if record.bagItems[i].itemID == 3371 then
            assert_eq(record.bagItems[i].group, "reagent", "reagent item tagged with reagent")
            found = true
        end
    end
    assert_eq(found, true, "reagent item found in bagItems")
end


-- The equipped bags: each bag slot's size, item and link, read through the
-- inventory slot the client maps it to; the backpack has no item.
function tests.BagsReadRecordsEquippedBagsAndSurvivesTwoLoads(ns, assert_eq)
    local reload = loadfile("tests/bags_roundtrip.lua")()
    local db = { version = 1, characters = {} }
    local api = fakeApi({
        bags = { [0] = { n = 16 }, [1] = { n = 6 }, [2] = { n = 10 }, [5] = { n = 16 } },
        equipped = {
            [31] = { itemID = 4496, link = "[Small Brown Pouch]" },
            [32] = { itemID = 4245, link = "[Small Silk Pack]" },
            [35] = { itemID = 1000, link = "[Reagent Bag]" },
        },
    })
    api.ContainerIDToInventoryID = function(bagID) return 30 + bagID end
    ns.Scan.UpdateCharacter(db, api, { bags = true })
    local bags = db.characters["guid-rogue"].bagContainers
    assert_eq(bags[0].slots, 16, "backpack size")
    assert_eq(bags[0].itemID, nil, "the backpack is no item")
    assert_eq(bags[1].slots, 6, "a six slot bag")
    assert_eq(bags[1].itemID, 4496, "its item")
    assert_eq(bags[1].link, "[Small Brown Pouch]", "its link")
    assert_eq(bags[2].slots, 10, "a ten slot bag")
    assert_eq(bags[3], nil, "an empty bag slot is left out")
    assert_eq(bags[5].itemID, 1000, "the reagent bag")
    -- A field added to saved data must survive the load cleanup, twice.
    -- Each load goes through a file, like the client saving and reloading
    -- its SavedVariables, so the saved tables are fresh copies each time.
    db = reload(db)
    ns.Data.EnsureDB(db)
    db = reload(db)
    ns.Data.EnsureDB(db)
    bags = db.characters["guid-rogue"].bagContainers
    assert_eq(bags[1].slots, 6, "size kept after two loads")
    assert_eq(bags[1].itemID, 4496, "item kept after two loads")
    assert_eq(bags[1].link, "[Small Brown Pouch]", "link kept after two loads")
    assert_eq(bags[0].slots, 16, "backpack kept after two loads")
    -- A corrupted save keeps its good bags and drops the rest.
    db.characters["guid-rogue"].bagContainers = {
        [1] = { slots = 8, itemID = "x", link = 5 },
        [2] = { slots = "ten" },
        bad = { slots = 6 },
    }
    ns.Data.EnsureDB(db)
    bags = db.characters["guid-rogue"].bagContainers
    assert_eq(bags[1].slots, 8, "good size kept")
    assert_eq(bags[1].itemID, nil, "bad item id dropped")
    assert_eq(bags[1].link, nil, "bad link dropped")
    assert_eq(bags[2], nil, "bag without a numeric size dropped")
    assert_eq(bags.bad, nil, "non numeric bag id dropped")
end

-- A scan that gets no last name must not erase the saved one while the
-- first name is unchanged; only a renamed character loses the surname.
-- The first read of every case returns ("Mehl", "Oa").
function tests.RescanWithoutSurnameKeepsSavedSurname(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({}), { money = true })
    local api = fakeApi({})
    api.UnitName = function() return "Mehl", nil end
    ns.Scan.UpdateCharacter(db, api, { money = true })
    assert_eq(db.characters["guid-rogue"].surname, "Oa", "a nil surname keeps the saved one")
end

function tests.RescanWithEmptySurnameKeepsSavedSurname(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({}), { money = true })
    local api = fakeApi({})
    api.UnitName = function() return "Mehl", "" end
    ns.Scan.UpdateCharacter(db, api, { money = true })
    assert_eq(db.characters["guid-rogue"].surname, "Oa", "an empty surname keeps the saved one")
end

function tests.RescanWithNewSurnameStoresIt(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({}), { money = true })
    local api = fakeApi({})
    api.UnitName = function() return "Mehl", "Om" end
    ns.Scan.UpdateCharacter(db, api, { money = true })
    assert_eq(db.characters["guid-rogue"].surname, "Om", "a non-empty surname replaces the old one")
end

function tests.RescanWithAnotherFirstNameDropsSurname(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({}), { money = true })
    local api = fakeApi({})
    api.UnitName = function() return "Ash", nil end
    ns.Scan.UpdateCharacter(db, api, { money = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.name, "Ash", "the renamed first name is stored")
    assert_eq(record.surname, nil, "a renamed character loses the saved surname")
end

function tests.RescanWithAnotherFirstNameAndEmptySurnameDropsSurname(ns, assert_eq)
    local db = savedRogue()
    ns.Scan.UpdateCharacter(db, fakeApi({}), { money = true })
    local api = fakeApi({})
    api.UnitName = function() return "Ash", "" end
    ns.Scan.UpdateCharacter(db, api, { money = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.name, "Ash", "the renamed first name is stored")
    assert_eq(record.surname, nil, "a renamed character loses the saved surname")
end

return tests
