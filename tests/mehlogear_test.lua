local _ = ...

-- MehloGear loads into its own namespace, never the shared one. Scan.lua
-- wires its own event frame at load time, so CreateFrame is stubbed the
-- same way run.lua stubs it for MehloBags, and what the frame registers
-- is captured for the tests below.
local gearCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            gearCalls.events[#gearCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            gearCalls.scripts[script] = handler
        end,
    }
end

local gearNs = {}
local FILES = { "Data.lua", "Weights.lua", "Judge.lua", "Scan.lua" }
for index = 1, #FILES do
    local chunk = loadfile("MehloGear/" .. FILES[index])
    assert(chunk, "cannot load MehloGear/" .. FILES[index])
    chunk("MehloGear", gearNs)
end
local Gear = gearNs.Gear
assert(type(Gear) == "table", "MehloGear did not define ns.Gear")
assert(type(Gear.EnsureDB) == "function", "Data.lua did not define Gear.EnsureDB")
assert(type(Gear.Judge) == "function", "Judge.lua did not define Gear.Judge")
assert(type(Gear.Weights) == "table", "Weights.lua did not define Gear.Weights")
local Scan = gearNs.Scan
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

local F = loadfile("tests/mehlogear_fixture.lua")()

-- A saved record with a helm and both ring slots filled.
local function savedRecord()
    return {
        guid = "guid-rogue",
        name = "Sila", surname = "Dawnvale", class = "ROGUE", level = 40, lastSeen = 1,
        slots = {
            [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 },
            [11] = { itemID = 7300, link = "[Old Ring]", itemLevel = 20 },
            [12] = { itemID = 7301, link = "[Plain Ring]", itemLevel = 25 },
        },
    }
end

-- A fake of the client globals Scan's wiring reads: `equipped` maps slot
-- to { itemID, link, level }, and ids in `uncached` report as not cached
-- until a load request clears them.  An optional fourth parameter
-- `traitSpec` adds C_SpecializationInfo and C_Traits fakes built from it.
local function fakeGlobals(equipped, uncached, requests, traitSpec)
    equipped = equipped or {}
    uncached = uncached or {}
    requests = requests or {}
    local globals = {
        UnitGUID = function() return "guid-rogue" end,
        UnitName = function() return "Sila", "Dawnvale" end,
        UnitClass = function() return "Rogue", "ROGUE" end,
        UnitLevel = function() return 40 end,
        time = function() return 500 end,
        GetInventoryItemID = function(_, slot)
            return equipped[slot] and equipped[slot].itemID or nil
        end,
        GetInventoryItemLink = function(_, slot)
            return equipped[slot] and equipped[slot].link or nil
        end,
        C_Item = {
            GetDetailedItemLevelInfo = function(linkOrID)
                for _, item in pairs(equipped) do
                    if (linkOrID == item.link or linkOrID == item.itemID)
                        and uncached[item.itemID] ~= true then
                        return item.level
                    end
                end
                return nil
            end,
            IsItemDataCachedByID = function(itemID)
                return uncached[itemID] ~= true
            end,
            -- Loading is asynchronous in game: the request only records
            -- itself; a test marks the item loaded before it fires
            -- ITEM_DATA_LOAD_RESULT.
            RequestLoadItemDataByID = function(itemID)
                requests[#requests + 1] = itemID
            end,
        },
        C_Timer = { After = function(_, callback) callback() end },
    }
    if traitSpec then
        local api = traitSpec
        globals.C_SpecializationInfo = {
            GetActiveSpecGroup = api.GetActiveSpecGroup,
            GetCombatConfigIDForSpecGroup = api.GetCombatConfigIDForSpecGroup,
        }
        globals.C_Traits = {
            GetConfigInfo = api.GetConfigInfo,
            GetGroupDisplayInfoByTreeID = api.GetGroupDisplayInfoByTreeID,
            GetGroupCurrencyInfo = api.GetGroupCurrencyInfo,
        }
    end
    return globals
end

-- Stub just the client globals the wiring reads, run fn, then put the
-- globals back so other tests see a clean world.
local GLOBAL_NAMES = { "UnitGUID", "UnitName", "UnitClass", "UnitLevel", "time",
    "GetInventoryItemID", "GetInventoryItemLink", "C_Item", "C_Timer",
    "C_SpecializationInfo", "C_Traits" }

local function withGlobals(globals, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    for name, value in pairs(globals) do
        _G[name] = value
    end
    local ok, err = pcall(fn)
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

-- Builds an api-style table for Scan.ReadSpec / Scan.UpdateSpec.
-- `groups` is an array of three numbers (points spent per tree in tree
-- order, e.g. { 5, 20, 3 }).  `opts` can set:
--   noTraits = true        (omit all five trait functions, the "unsupported" case)
--   brokenGroup = n        (the n-th group's currency entry has empty currencyInfos)
--   errorOn = "GetConfigInfo"  (that function raises error("boom"))
--   unknownGroup = true    (add an entry with a non-matching traitNodeGroupID)
--   duplicateGroup = n     (add a second entry with the same traitNodeGroupID)
local function fakeTraitApi(groups, opts)
    opts = opts or {}
    local api = {}

    api.GetActiveSpecGroup = function() return 1 end
    api.GetCombatConfigIDForSpecGroup = function(g) return 900 + g end

    api.UnitGUID = function() return "guid-rogue" end
    api.time = function() return 500 end
    api.UnitName = function() return "Sila", "Dawnvale" end
    api.UnitClass = function() return "Rogue", "ROGUE" end
    api.UnitLevel = function() return 40 end

    if opts.noTraits then
        return api
    end

    api.GetConfigInfo = function(configID)
        if opts.errorOn == "GetConfigInfo" then
            error("boom")
        end
        return { treeIDs = { 77 } }
    end

    api.GetGroupDisplayInfoByTreeID = function(treeID)
        return {
            { groupID = 101, displayName = "A" },
            { groupID = 102, displayName = "B" },
            { groupID = 103, displayName = "C" },
        }
    end

    api.GetGroupCurrencyInfo = function(configID, groupIDs)
        local result = {}
        for i = 1, #groupIDs do
            local gid = groupIDs[i]
            local pos = gid - 100
            if opts.brokenGroup == pos then
                result[#result + 1] = { traitNodeGroupID = gid, currencyInfos = {} }
            elseif (groups[pos] or 0) > 0 then
                result[#result + 1] = { traitNodeGroupID = gid, currencyInfos = { { spent = groups[pos] } } }
            end
            if opts.duplicateGroup == pos then
                result[#result + 1] = { traitNodeGroupID = gid, currencyInfos = { { spent = groups[pos] or 0 } } }
            end
        end
        if opts.unknownGroup then
            result[#result + 1] = { traitNodeGroupID = 999, currencyInfos = { { spent = 3 } } }
        end
        return result
    end

    return api
end

-- Converts a trait api table (from fakeTraitApi) into the globals shape
-- for the event wiring tests (ScanRegistersGearEvents, ScanTalentEvents).
local function globalsFromTraitApi(api)
    return {
        C_SpecializationInfo = {
            GetActiveSpecGroup = api.GetActiveSpecGroup,
            GetCombatConfigIDForSpecGroup = api.GetCombatConfigIDForSpecGroup,
        },
        C_Traits = {
            GetConfigInfo = api.GetConfigInfo,
            GetGroupDisplayInfoByTreeID = api.GetGroupDisplayInfoByTreeID,
            GetGroupCurrencyInfo = api.GetGroupCurrencyInfo,
        },
    }
end

local tests = {}

function tests.SlotForCandidates(ns, assert_eq)
    local finger = Gear.SlotFor("INVTYPE_FINGER")
    assert_eq(#finger, 2, "a ring lists both slots")
    assert_eq(finger[1], 11, "first ring slot")
    assert_eq(finger[2], 12, "second ring slot")
    local trinket = Gear.SlotFor("INVTYPE_TRINKET")
    assert_eq(#trinket, 2, "a trinket lists both slots")
    assert_eq(trinket[1], 13, "first trinket slot")
    assert_eq(trinket[2], 14, "second trinket slot")
    assert_eq(Gear.SlotFor("INVTYPE_2HWEAPON")[1], 16, "two-hand goes to the main hand slot")
    assert_eq(Gear.SlotFor("INVTYPE_SHIELD")[1], 17, "shield goes to the off hand slot")
    assert_eq(Gear.SlotFor("INVTYPE_WEAPONOFFHAND")[1], 17, "off hand weapon shares the shield slot")
    assert_eq(Gear.SlotFor("INVTYPE_HEAD")[1], 1, "head slot")
    assert_eq(Gear.SlotFor("INVTYPE_ROBE")[1], 5, "robe shares the chest slot")
    assert_eq(Gear.SlotFor("INVTYPE_RELIC")[1], 18, "relic goes to the ranged slot")
    assert_eq(Gear.SlotFor("INVTYPE_NO_SUCH_THING"), nil, "unknown equip locations map to nothing")
end

function tests.EnsureDBKeepsCharacters(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", surname = "Dawnvale", class = "ROGUE", level = 40, lastSeen = 10,
                slots = {
                    [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 },
                    [2] = "not an item",
                    ["junk"] = { itemID = "no" },
                },
            },
            ["guid-broken"] = "not a record",
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed == db, true, "EnsureDB repairs in place")
    assert_eq(fixed.version, 1, "version filled in")
    local record = fixed.characters["guid-rogue"]
    assert_eq(record.name, "Sila", "character kept")
    assert_eq(record.slots[1].itemID, 7000, "good slot entry kept")
    assert_eq(record.slots[1].itemLevel, 10, "slot item level kept")
    assert_eq(record.slots[2], nil, "malformed slot entry dropped")
    assert_eq(record.slots["junk"], nil, "non-numeric slot key dropped")
    assert_eq(type(fixed.characters["guid-broken"]), "table", "malformed record rebuilt, key kept")

    local fresh = Gear.EnsureDB(nil)
    assert_eq(type(fresh), "table", "nil db becomes a table")
    assert_eq(type(fresh.characters), "table", "characters table created")
    assert_eq(fresh.version, 1, "fresh db versioned")
end

function tests.ScanRegistersGearEvents(ns, assert_eq)
    local registered = {}
    for _, event in ipairs(gearCalls.events) do
        registered[event] = true
    end
    assert_eq(registered.ADDON_LOADED, true, "addon loaded registered")
    assert_eq(registered.PLAYER_ENTERING_WORLD, true, "entering world registered")
    assert_eq(registered.PLAYER_EQUIPMENT_CHANGED, true, "equipment changes registered")
    assert_eq(registered.ITEM_DATA_LOAD_RESULT, true, "item data loads registered")
    assert_eq(registered.TRAIT_CONFIG_UPDATED, true, "trait config updated registered")
    assert_eq(registered.PLAYER_TALENT_UPDATE, true, "player talent update registered")
    assert_eq(type(gearCalls.scripts.OnEvent), "function", "the addon frame handles its own events")
end

function tests.ScanAllEmptyReadKeepsSavedSlots(ns, assert_eq)
    local db = { version = 1, characters = { ["guid-rogue"] = savedRecord() } }
    -- Nothing readable in any slot: the client is still loading, not the
    -- character standing bare.
    local api = fakeGlobals({})
    Scan.UpdateCharacter(db, api, { identity = true, slots = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.slots[1].itemID, 7000, "saved helm kept")
    assert_eq(record.slots[1].itemLevel, 10, "saved helm level kept")
    assert_eq(record.slots[11].itemID, 7300, "saved ring kept")
end

function tests.ScanReadsIdentityAndSlots(ns, assert_eq)
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
        [11] = { itemID = 7300, link = "[Old Ring]", level = 20 },
    }
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, fakeGlobals(equipped), { identity = true, slots = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.name, "Sila", "first name recorded")
    assert_eq(record.surname, "Dawnvale", "surname recorded")
    assert_eq(record.class, "ROGUE", "class token recorded")
    assert_eq(record.level, 40, "level recorded")
    assert_eq(record.lastSeen, 500, "last seen stamped")
    assert_eq(record.slots[1].itemID, 7000, "helm recorded")
    assert_eq(record.slots[1].itemLevel, 10, "helm level recorded")
    assert_eq(record.slots[11].itemLevel, 20, "ring level recorded")
    assert_eq(record.slots[12], nil, "empty ring slot not stored")
    assert_eq(record.slots[19], nil, "an empty tabard slot is nothing")
end

function tests.ScanEnteringWorldRecordsGear(ns, assert_eq)
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
    }
    withGlobals(fakeGlobals(equipped), function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(record.name, "Sila", "identity recorded on entering the world")
        assert_eq(record.level, 40, "level recorded")
        assert_eq(record.slots[1].itemLevel, 10, "slots read a second later")
    end)
end

function tests.ScanEquipmentChangedUpdatesOneSlot(ns, assert_eq)
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
        [11] = { itemID = 7300, link = "[Old Ring]", level = 20 },
    }
    withGlobals(fakeGlobals(equipped), function()
        gearNs.db = { version = 1, characters = { ["guid-rogue"] = savedRecord() } }
        -- New legs in slot 7, everything else untouched.
        equipped[7] = { itemID = 7500, link = "[Bright Legs]", level = 15 }
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 7)
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(record.slots[7].itemID, 7500, "the changed slot read")
        assert_eq(record.slots[7].itemLevel, 15, "the changed slot's level read")
        assert_eq(record.slots[1].itemID, 7000, "the helm slot untouched")
        assert_eq(record.slots[11].itemID, 7300, "the ring slot untouched")

        -- Legs unequipped again: the slot empties, the rest stays.
        equipped[7] = nil
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 7)
        assert_eq(record.slots[7], nil, "a cleared slot is removed")
        assert_eq(record.slots[1].itemID, 7000, "the helm slot still untouched")
    end)
end

function tests.ScanPartialReadKeepsUnreadableSlot(ns, assert_eq)
    -- A full read that cannot read one slot keeps that slot's saved item.
    local record = savedRecord()
    local db = { version = 1, characters = { ["guid-rogue"] = record } }
    -- Slot 1 is readable, slot 11 is not (no item id returned, but slot 11
    -- has saved data). Slot 1 should update, slot 11 should stay.
    local equipped = {
        [1] = { itemID = 7777, link = "[New Helm]", level = 30 },
    }
    Scan.UpdateCharacter(db, fakeGlobals(equipped), { identity = true, slots = true })
    local rec = db.characters["guid-rogue"]
    assert_eq(rec.slots[1].itemID, 7777, "the readable slot updated")
    assert_eq(rec.slots[11].itemID, 7300, "the unreadable slot kept its saved ring")
    assert_eq(rec.slots[12].itemID, 7301, "other saved slots untouched")
end

function tests.ScanRequestsUncachedItemAndFillsOnLoad(ns, assert_eq)
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
        [7] = { itemID = 7500, link = "[Bright Legs]", level = 15 },
    }
    local uncached = { [7500] = true }
    local requests = {}
    withGlobals(fakeGlobals(equipped, uncached, requests), function()
        gearNs.db = { version = 1, characters = { ["guid-rogue"] = savedRecord() } }
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 7)
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(requests[1], 7500, "a load request went out for the uncached item")
        assert_eq(record.slots[7].itemID, 7500, "the slot stored without a level yet")
        assert_eq(record.slots[7].itemLevel, nil, "the level waits for the item data")

        -- The load lands: the entry fills in with the level.
        uncached[7500] = nil
        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 7500)
        assert_eq(record.slots[7].itemLevel, 15, "the level filled in once loaded")
        assert_eq(record.slots[1].itemLevel, 10, "the helm slot untouched")

        -- An unrelated load result changes nothing.
        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 9999)
        assert_eq(record.slots[7].itemLevel, 15, "still the level just filled in")
    end)
end

function tests.ScanSurvivesLoadResultsThatArriveInsideTheRequest(ns, assert_eq)
    -- The client can answer a load request before the request returns, and
    -- the item can still read as not cached at that moment.
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
        [7] = { itemID = 7500, link = "[Bright Legs]", level = 15 },
    }
    local uncached = { [7000] = true, [7500] = true }
    local asked = {}
    local queued = {}
    local globals = fakeGlobals(equipped, uncached)
    globals.C_Timer = { After = function(_, callback) queued[#queued + 1] = callback end }
    globals.C_Item.RequestLoadItemDataByID = function(itemID)
        asked[itemID] = (asked[itemID] or 0) + 1
        assert(asked[itemID] < 5, "the scan keeps asking for the same item")
        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", itemID)
    end
    local function runQueued()
        local due = queued
        queued = {}
        for _, callback in ipairs(due) do
            callback()
        end
    end
    withGlobals(globals, function()
        gearNs.db = { version = 1, characters = { ["guid-rogue"] = savedRecord() } }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        runQueued()
        assert_eq(asked[7000], 1, "the helm was asked for once")
        assert_eq(asked[7500], 1, "the legs were asked for once")

        -- The data is there by the time the queued re-read runs.
        uncached[7000], uncached[7500] = nil, nil
        runQueued()
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(record.slots[1].itemLevel, 10, "the re-read filled in the helm")
        assert_eq(record.slots[7].itemLevel, 15, "the re-read filled in the legs")
    end)
end

function tests.ScanAsksAgainAfterAFailedLoadOnlyOnAFreshRead(ns, assert_eq)
    local equipped = { [7] = { itemID = 7500, link = "[Bright Legs]", level = 15 } }
    local requests = {}
    withGlobals(fakeGlobals(equipped, { [7500] = true }, requests), function()
        gearNs.db = { version = 1, characters = { ["guid-rogue"] = savedRecord() } }
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 7)
        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 7500)
        assert_eq(#requests, 1, "the re-read does not ask for the item just answered")

        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 7)
        assert_eq(#requests, 2, "a fresh equipment read asks again")
    end)
end

function tests.ScanRecordsEquipLoc(ns, assert_eq)
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
        [11] = { itemID = 7300, link = "[Old Ring]", level = 20 },
    }
    local api = fakeGlobals(equipped)
    -- GetItemInfoInstant's fourth return is the equip location.
    api.C_Item.GetItemInfoInstant = function(linkOrID)
        if linkOrID == 7000 or linkOrID == "[Old Helm]" then
            return 7000, "Armor", "Miscellaneous", "INVTYPE_HEAD"
        end
        if linkOrID == 7300 or linkOrID == "[Old Ring]" then
            return 7300, "Armor", "Cloth", "INVTYPE_FINGER"
        end
        return nil
    end
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, api, { identity = true, slots = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.slots[1].itemID, 7000, "helm recorded")
    assert_eq(record.slots[1].equipLoc, "INVTYPE_HEAD", "the helm's equip location recorded")
    assert_eq(record.slots[11].equipLoc, "INVTYPE_FINGER", "the ring's equip location recorded")
end

function tests.EnsureDBKeepsStringEquipLoc(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                slots = {
                    [16] = { itemID = 8000, itemLevel = 20, equipLoc = "INVTYPE_SHIELD" },
                    [17] = { itemID = 8001, itemLevel = 5, equipLoc = 5 },
                },
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    local record = fixed.characters["guid-rogue"]
    assert_eq(record.slots[16].equipLoc, "INVTYPE_SHIELD", "a string equip loc kept")
    assert_eq(record.slots[17].equipLoc, nil, "a non-string equip loc dropped")
end

function tests.EnsureDBFillsSettingDefaults(ns, assert_eq)
    local fresh = Gear.EnsureDB(nil)
    assert_eq(type(fresh.settings), "table", "nil db gains a settings table")
    assert_eq(fresh.settings.enchantMark, true, "fresh db defaults enchantMark to true")
    assert_eq(fresh.settings.tooltipLine, true, "fresh db defaults tooltipLine to true")

    local db = Gear.EnsureDB({ characters = {} })
    assert_eq(type(db.settings), "table", "a db without settings gains one")
    assert_eq(db.settings.enchantMark, true, "existing db defaults enchantMark to true")
    assert_eq(db.settings.tooltipLine, true, "existing db defaults tooltipLine to true")
end

function tests.EnsureDBKeepsSwitchedOffSettings(ns, assert_eq)
    local db = Gear.EnsureDB({
        characters = {},
        settings = { enchantMark = false, tooltipLine = false },
    })
    assert_eq(db.settings.enchantMark, false, "a saved false enchantMark stays off")
    assert_eq(db.settings.tooltipLine, false, "a saved false tooltipLine stays off")
end

function tests.EnsureDBTwoLoadsKeepSettings(ns, assert_eq)
    local db = Gear.EnsureDB({ characters = {}, settings = { enchantMark = false } })
    local settings = db.settings
    db.settings.tooltipLine = false

    local again = Gear.EnsureDB(Gear.EnsureDB(db))
    assert_eq(again == db, true, "the second load repairs the same db in place")
    assert_eq(again.settings == settings, true, "the settings table identity survives two loads")
    assert_eq(again.settings.enchantMark, false, "the saved enchantMark off switch survives")
    assert_eq(again.settings.tooltipLine, false, "the saved tooltipLine off switch survives")
end

function tests.EnsureDBRepairsCorruptedSettings(ns, assert_eq)
    local junk = Gear.EnsureDB({ characters = {}, settings = "junk" })
    assert_eq(type(junk.settings), "table", "a string settings value becomes a table")
    assert_eq(junk.settings.enchantMark, true, "repaired settings default enchantMark to true")
    assert_eq(junk.settings.tooltipLine, true, "repaired settings default tooltipLine to true")

    local mixed = { enchantMark = "no", tooltipLine = 5 }
    local db = Gear.EnsureDB({ characters = {}, settings = mixed })
    assert_eq(db.settings == mixed, true, "a settings table is repaired in place")
    assert_eq(db.settings.enchantMark, true, "a non-boolean enchantMark gets the default")
    assert_eq(db.settings.tooltipLine, true, "a non-boolean tooltipLine gets the default")

    local number = Gear.EnsureDB({ characters = {}, settings = 42 })
    assert_eq(type(number.settings), "table", "a numeric settings value becomes a table")
    assert_eq(number.settings.enchantMark, true, "repaired settings default enchantMark to true")
    assert_eq(number.settings.tooltipLine, true, "repaired settings default tooltipLine to true")
end

-- The ammo slot sits below the equipped range at slot 0; the client names
-- it INVSLOT_AMMO. It is recorded like any other slot, but an all-ammo
-- read must not count as a filled one, or a still-loading client would
-- wipe the saved gear.
function tests.ScanRecordsTheAmmoSlot(ns, assert_eq)
    local equipped = {
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
        [0] = { itemID = 2512, link = "[Rough Arrow]", level = 1 },
    }
    local api = fakeGlobals(equipped)
    api.INVSLOT_AMMO = 0
    local slots, filled = Scan.ReadSlots(api)
    assert_eq(filled, 1, "the ammo slot does not count as a filled slot")
    assert_eq(slots[0].itemID, 2512, "the ammo slot is read")
    assert_eq(slots[0].link, "[Rough Arrow]", "the ammo slot's link read")
    assert_eq(slots[0].itemLevel, 1, "the ammo slot's level read")
    assert_eq(slots[1].itemID, 7000, "the helm slot read as usual")

    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, api, { identity = true, slots = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.slots[0].itemID, 2512, "the ammo slot recorded")
    assert_eq(record.slots[1].itemID, 7000, "the helm recorded")
end

function tests.ScanAmmoAloneDoesNotCountAsAFilledRead(ns, assert_eq)
    -- Only the ammo slot answers: the client is still loading the rest,
    -- so nothing in the saved record may be touched.
    local slots, filled = Scan.ReadSlots(fakeGlobals({
        [0] = { itemID = 2512, link = "[Rough Arrow]", level = 1 },
    }))
    assert_eq(filled, 0, "an ammo-only read counts as an unfilled read")
    assert_eq(slots[0].itemID, 2512, "the ammo slot itself is still read")

    local db = { version = 1, characters = { ["guid-rogue"] = savedRecord() } }
    Scan.UpdateCharacter(db, fakeGlobals({
        [0] = { itemID = 2512, link = "[Rough Arrow]", level = 1 },
    }), { identity = true, slots = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.slots[1].itemID, 7000, "the saved helm kept")
    assert_eq(record.slots[11].itemID, 7300, "the saved ring kept")
    assert_eq(record.slots[0], nil, "an unfilled read stores no ammo slot")
end

function tests.ScanRecordsUsesAmmo(ns, assert_eq)
    local api = fakeGlobals({
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
    })
    local db = { version = 1, characters = {} }
    api.UnitUsesAmmo = function() return true end
    Scan.UpdateCharacter(db, api, { identity = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.usesAmmo, true, "UnitUsesAmmo's boolean recorded")

    -- A non-boolean answer says nothing: the saved value stays.
    api.UnitUsesAmmo = function() return "maybe" end
    Scan.UpdateCharacter(db, api, { identity = true })
    assert_eq(record.usesAmmo, true, "a non-boolean answer leaves usesAmmo alone")

    -- No UnitUsesAmmo at all (an older client): the value still stays.
    api.UnitUsesAmmo = nil
    Scan.UpdateCharacter(db, api, { identity = true })
    assert_eq(record.usesAmmo, true, "a missing UnitUsesAmmo leaves usesAmmo alone")
end

function tests.ScanEquipmentChangedClearsTheAmmoSlot(ns, assert_eq)
    local record = savedRecord()
    record.slots[0] = { itemID = 2512, link = "[Rough Arrow]", itemLevel = 1 }
    local db = { version = 1, characters = { ["guid-rogue"] = record } }
    -- The quiver emptied: no slot 0 item id or link comes back.
    local api = fakeGlobals({
        [1] = { itemID = 7000, link = "[Old Helm]", level = 10 },
    })
    Scan.UpdateSlot(db, api, 0)
    assert_eq(db.characters["guid-rogue"].slots[0], nil, "an emptied ammo slot is removed")
    assert_eq(db.characters["guid-rogue"].slots[1].itemID, 7000, "the helm slot untouched")
end

function tests.EnsureDBRepairsUsesAmmoAndAmmoSlot(ns, assert_eq)
    local good = Gear.EnsureDB({
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                usesAmmo = true,
                slots = {
                    [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 },
                    [0] = { itemID = 2512, link = "[Rough Arrow]", itemLevel = 1 },
                },
            },
        },
    })
    local record = good.characters["guid-rogue"]
    assert_eq(record.usesAmmo, true, "a boolean usesAmmo kept")
    assert_eq(record.slots[0].itemID, 2512, "a well formed ammo slot kept")
    assert_eq(record.slots[0].itemLevel, 1, "the ammo slot's level kept")
    assert_eq(record.slots[1].itemID, 7000, "the helm kept")

    local broken = Gear.EnsureDB({
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                usesAmmo = "yes",
                slots = { [0] = "x" },
            },
            ["guid-mage"] = {
                guid = "guid-mage",
                name = "Umo", class = "MAGE", level = 20, lastSeen = 2,
                usesAmmo = 5,
            },
        },
    })
    assert_eq(broken.characters["guid-rogue"].usesAmmo, false,
        "a non-boolean usesAmmo becomes false")
    assert_eq(broken.characters["guid-rogue"].slots[0], nil,
        "a malformed ammo slot entry dropped")
    assert_eq(broken.characters["guid-mage"].usesAmmo, false,
        "a numeric usesAmmo becomes false")

    local absent = Gear.EnsureDB({
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                slots = { [1] = { itemID = 7000, itemLevel = 10 } },
            },
        },
    })
    assert_eq(absent.characters["guid-rogue"].usesAmmo, false,
        "an absent usesAmmo defaults to false")

    local db = Gear.EnsureDB({
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                usesAmmo = true,
                slots = { [0] = { itemID = 2512, link = "[Rough Arrow]", itemLevel = 1 } },
            },
        },
    })
    local again = Gear.EnsureDB(Gear.EnsureDB(db))
    assert_eq(again == db, true, "the second load repairs the same db in place")
    assert_eq(again.characters["guid-rogue"].usesAmmo, true,
        "usesAmmo true survives two loads")
    assert_eq(again.characters["guid-rogue"].slots[0].itemID, 2512,
        "the ammo slot survives two loads")
end

-- New talent spec tests below.

function tests.ScanReadSpecPicksTheTreeWithMostPoints(ns, assert_eq)
    local r1 = Scan.ReadSpec(fakeTraitApi({ 5, 20, 3 }))
    assert_eq(r1.status, "ok", "three-tree read is ok")
    assert_eq(r1.tree, 2, "tree 2 has the most points (20)")
    assert_eq(r1.points, 28, "total points is 28")

    local r2 = Scan.ReadSpec(fakeTraitApi({ 31, 0, 0 }))
    assert_eq(r2.status, "ok", "single-tree read is ok")
    assert_eq(r2.tree, 1, "tree 1 has the most points (31)")
    assert_eq(r2.points, 31, "total points is 31")

    local r3 = Scan.ReadSpec(fakeTraitApi({ 0, 2, 40 }))
    assert_eq(r3.status, "ok", "tail-tree read is ok")
    assert_eq(r3.tree, 3, "tree 3 has the most points (40)")
    assert_eq(r3.points, 42, "total points is 42")
end

function tests.ScanReadSpecTieOrNothingIsNoTree(ns, assert_eq)
    local r1 = Scan.ReadSpec(fakeTraitApi({ 10, 10, 4 }))
    assert_eq(r1.status, "ok", "tie read is ok")
    assert_eq(r1.tree, nil, "tie gives no tree")
    assert_eq(r1.points, 24, "total points is 24")

    local r2 = Scan.ReadSpec(fakeTraitApi({ 0, 0, 0 }))
    assert_eq(r2.status, "ok", "zero read is ok")
    assert_eq(r2.tree, nil, "zero gives no tree")
    assert_eq(r2.points, 0, "total points is 0")
end

function tests.ScanReadSpecWithoutTraitCallsIsUnsupported(ns, assert_eq)
    local r = Scan.ReadSpec(fakeTraitApi({ 5, 20, 3 }, { noTraits = true }))
    assert_eq(r.status, "unsupported", "no traits gives unsupported")
    assert_eq(r.tree, nil, "tree is nil")
    assert_eq(r.points, nil, "points is nil")
end

function tests.ScanReadSpecPartialReadIsUnavailableNotZero(ns, assert_eq)
    local r1 = Scan.ReadSpec(fakeTraitApi({ 5, 20, 3 }, { brokenGroup = 2 }))
    assert_eq(r1.status, "unavailable", "broken group gives unavailable")
    assert_eq(r1.tree, nil, "tree is nil when unavailable")
    assert_eq(r1.points, nil, "points is nil when unavailable")

    local r2 = Scan.ReadSpec(fakeTraitApi({ 5, 20, 3 }, { errorOn = "GetConfigInfo" }))
    assert_eq(r2.status, "unavailable", "error on GetConfigInfo gives unavailable")
    assert_eq(r2.tree, nil, "tree is nil on error")
    assert_eq(r2.points, nil, "points is nil on error")
end

function tests.ScanReadSpecRealMageShape(ns, assert_eq)
    -- Level 14 Mage with 5 points in Arcane only: one entry for the first
    -- group (spent 5), the other two groups have no entry.
    local r = Scan.ReadSpec(fakeTraitApi({ 5, 0, 0 }))
    assert_eq(r.status, "ok", "mage shape is ok")
    assert_eq(r.tree, 1, "tree 1 has the most points (5)")
    assert_eq(r.points, 5, "total points is 5")
end

-- A points value that is not a whole, non-negative count fails closed.
function tests.ScanReadSpecBadSpentValue(ns, assert_eq)
    local bad = { -1, 2.5, 0 / 0, math.huge }
    for i = 1, #bad do
        local api = fakeTraitApi({ 5, 0, 0 })
        local value = bad[i]
        api.GetGroupCurrencyInfo = function()
            return { { traitNodeGroupID = 101, currencyInfos = { { spent = value } } } }
        end
        local r = Scan.ReadSpec(api)
        assert_eq(r.status, "unavailable", "bad spent value " .. i .. " is unavailable")
    end
end

function tests.ScanReadSpecZeroEntries(ns, assert_eq)
    -- No entries at all: every group has spent 0.
    local r = Scan.ReadSpec(fakeTraitApi({ 0, 0, 0 }))
    assert_eq(r.status, "ok", "zero entries is ok")
    assert_eq(r.tree, nil, "no tree when all zero")
    assert_eq(r.points, 0, "total points is 0")
end

function tests.ScanReadSpecUnknownGroupID(ns, assert_eq)
    -- An entry with traitNodeGroupID not among the three display groupIDs.
    local r = Scan.ReadSpec(fakeTraitApi({ 5, 0, 0 }, { unknownGroup = true }))
    assert_eq(r.status, "unavailable", "unknown groupID gives unavailable")
    assert_eq(r.tree, nil, "tree is nil")
    assert_eq(r.points, nil, "points is nil")
end

function tests.ScanReadSpecDuplicateGroupID(ns, assert_eq)
    -- Two entries with the same traitNodeGroupID.
    local r = Scan.ReadSpec(fakeTraitApi({ 5, 0, 0 }, { duplicateGroup = 1 }))
    assert_eq(r.status, "unavailable", "duplicate groupID gives unavailable")
    assert_eq(r.tree, nil, "tree is nil")
    assert_eq(r.points, nil, "points is nil")
end

function tests.ScanUpdateSpecSavesSpecAndPoints(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeTraitApi({ 5, 20, 3 })

    local r1 = Scan.UpdateSpec(db, api)
    assert_eq(r1.spec, 2, "first save spec is tree 2")
    assert_eq(r1.specPoints, 28, "first save points is 28")
    assert_eq(db.characters["guid-rogue"].spec, 2, "db spec saved")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "db specPoints saved")

    -- Respec without reload
    local api2 = fakeTraitApi({ 31, 0, 0 })
    local r2 = Scan.UpdateSpec(db, api2)
    assert_eq(r2.spec, 1, "respec sets spec 1")
    assert_eq(r2.specPoints, 31, "respec sets points 31")
    assert_eq(db.characters["guid-rogue"].spec, 1, "db spec updated")
    assert_eq(db.characters["guid-rogue"].specPoints, 31, "db specPoints updated")

    -- Tie
    local api3 = fakeTraitApi({ 10, 10, 4 })
    local r3 = Scan.UpdateSpec(db, api3)
    assert_eq(r3.spec, nil, "tie sets spec nil")
    assert_eq(r3.specPoints, 24, "tie sets points 24")
    assert_eq(db.characters["guid-rogue"].spec, nil, "db spec nil")
    assert_eq(db.characters["guid-rogue"].specPoints, 24, "db specPoints 24")
end

function tests.ScanUpdateSpecKeepsTheLastGoodSpecWhenUnreadable(ns, assert_eq)
    local db = { version = 1, characters = {} }

    -- Save spec 2 first
    local api = fakeTraitApi({ 5, 20, 3 })
    Scan.UpdateSpec(db, api)
    assert_eq(db.characters["guid-rogue"].spec, 2, "saved spec is 2")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "saved points is 28")

    -- Broken read leaves spec 2 untouched
    local broken = fakeTraitApi({ 0, 0, 0 }, { brokenGroup = 2 })
    Scan.UpdateSpec(db, broken)
    assert_eq(db.characters["guid-rogue"].spec, 2, "broken read keeps spec 2")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "broken read keeps points 28")

    -- Unsupported read also leaves spec 2 untouched
    local unsupported = fakeTraitApi({ 0, 0, 0 }, { noTraits = true })
    Scan.UpdateSpec(db, unsupported)
    assert_eq(db.characters["guid-rogue"].spec, 2, "unsupported read keeps spec 2")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "unsupported read keeps points 28")
end

function tests.ScanTalentEventsRefreshTheSpec(ns, assert_eq)
    -- First trait api: tree 2 (most points)
    local points1 = { 5, 20, 3 }
    local api1 = fakeTraitApi(points1)
    local globals = fakeGlobals({}, nil, nil, api1)
    withGlobals(globals, function()
        gearNs.db = { version = 1, characters = {} }

        -- TRAIT_CONFIG_UPDATED should read the spec
        gearCalls.scripts.OnEvent(nil, "TRAIT_CONFIG_UPDATED")
        assert_eq(gearNs.db.characters["guid-rogue"].spec, 2,
            "TRAIT_CONFIG_UPDATED saves spec 2")
        assert_eq(gearNs.db.characters["guid-rogue"].specPoints, 28,
            "TRAIT_CONFIG_UPDATED saves points 28")

        -- Change the fake points to tree 1 and fire PLAYER_TALENT_UPDATE
        local points2 = { 31, 0, 0 }
        local api2 = fakeTraitApi(points2)
        -- Replace the globals with the new api
        for name, value in pairs(globalsFromTraitApi(api2)) do
            _G[name] = value
        end
        gearCalls.scripts.OnEvent(nil, "PLAYER_TALENT_UPDATE")
        assert_eq(gearNs.db.characters["guid-rogue"].spec, 1,
            "PLAYER_TALENT_UPDATE updates spec to 1")
        assert_eq(gearNs.db.characters["guid-rogue"].specPoints, 31,
            "PLAYER_TALENT_UPDATE updates points to 31")
    end)

    -- PLAYER_ENTERING_WORLD reads identity, slots and spec together
    local points3 = { 0, 2, 40 }
    local api3 = fakeTraitApi(points3)
    local globals3 = fakeGlobals({
        [5] = { itemID = 9001, link = "[Chest]", level = 10 },
    }, nil, nil, api3)
    withGlobals(globals3, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(record.spec, 3, "PLAYER_ENTERING_WORLD saves spec 3")
        assert_eq(record.specPoints, 42, "PLAYER_ENTERING_WORLD saves points 42")
        assert_eq(record.name, "Sila", "identity recorded as well")
        assert_eq(record.slots[5].itemID, 9001, "slots recorded as well")
    end)
end

function tests.EnsureDBKeepsAValidSpec(ns, assert_eq)
    local db = {
        characters = {
            ["guid-a"] = {
                guid = "guid-a", name = "A", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 2, specPoints = 28,
            },
            ["guid-b"] = {
                guid = "guid-b", name = "B", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 3, specPoints = 0,
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-a"].spec, 2, "spec 2 kept")
    assert_eq(fixed.characters["guid-a"].specPoints, 28, "specPoints 28 kept")
    assert_eq(fixed.characters["guid-b"].spec, 3, "spec 3 kept")
    assert_eq(fixed.characters["guid-b"].specPoints, 0, "specPoints 0 kept")
end

function tests.EnsureDBDropsAMalformedSpec(ns, assert_eq)
    local db = {
        characters = {
            ["guid-a"] = {
                guid = "guid-a", name = "A", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = "2", specPoints = 28,
            },
            ["guid-b"] = {
                guid = "guid-b", name = "B", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 4, specPoints = 28,
            },
            ["guid-c"] = {
                guid = "guid-c", name = "C", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 0, specPoints = 28,
            },
            ["guid-d"] = {
                guid = "guid-d", name = "D", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 2.5, specPoints = 28,
            },
            ["guid-e"] = {
                guid = "guid-e", name = "E", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = true, specPoints = 28,
            },
            ["guid-f"] = {
                guid = "guid-f", name = "F", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = false, specPoints = 28,
            },
            ["guid-g"] = {
                guid = "guid-g", name = "G", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 2, specPoints = -3,
            },
            ["guid-h"] = {
                guid = "guid-h", name = "H", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 2, specPoints = "28",
            },
            ["guid-i"] = {
                guid = "guid-i", name = "I", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 2, specPoints = false,
            },
            ["guid-j"] = {
                guid = "guid-j", name = "J", class = "WARRIOR", level = 40, lastSeen = 1,
                spec = 2, specPoints = 0,
            },
        },
    }
    local fixed = Gear.EnsureDB(db)

    -- Bad specs become nil
    assert_eq(fixed.characters["guid-a"].spec, nil, "string spec becomes nil")
    assert_eq(fixed.characters["guid-b"].spec, nil, "spec 4 becomes nil (out of range)")
    assert_eq(fixed.characters["guid-c"].spec, nil, "spec 0 becomes nil")
    assert_eq(fixed.characters["guid-d"].spec, nil, "spec 2.5 becomes nil")
    assert_eq(fixed.characters["guid-e"].spec, nil, "spec true becomes nil")
    assert_eq(fixed.characters["guid-f"].spec, nil, "spec false becomes nil")

    -- Bad specPoints become nil
    assert_eq(fixed.characters["guid-g"].specPoints, nil, "specPoints -3 becomes nil")
    assert_eq(fixed.characters["guid-h"].specPoints, nil, "specPoints string becomes nil")
    assert_eq(fixed.characters["guid-i"].specPoints, nil, "specPoints false becomes nil")

    -- Valid spec with bad specPoints: spec kept, specPoints nil
    assert_eq(fixed.characters["guid-j"].spec, 2, "spec 2 kept even with 0 points")
    assert_eq(fixed.characters["guid-j"].specPoints, 0, "specPoints 0 kept")
end

function tests.SpecRoundTripReachesTheJudge(ns, assert_eq)
    local S = {
        STR = "ITEM_MOD_STRENGTH_SHORT",
        STA = "ITEM_MOD_STAMINA_SHORT",
        ARMOR = "RESISTANCE0_NAME",
    }

    -- Build an api with UnitClass returning Warrior, level 40
    local identityApi = {
        UnitGUID = function() return "guid-rogue" end,
        UnitName = function() return "Sila", "Dawnvale" end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitLevel = function() return 40 end,
        time = function() return 500 end,
        GetInventoryItemID = function() end,
        GetInventoryItemLink = function() end,
    }

    -- Build a db and write identity
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi, { identity = true })

    -- Now write spec: tree 3 (tank) with 40 points
    local traitApi = fakeTraitApi({ 3, 2, 35 })
    -- Override UnitClass to return Warrior for the spec write
    traitApi.UnitClass = function() return "Warrior", "WARRIOR" end
    Scan.UpdateSpec(db, traitApi)

    -- Verify the record has spec 3 and specPoints 40
    local record = db.characters["guid-rogue"]
    assert_eq(record.spec, 3, "spec is 3 (tank tree)")
    assert_eq(record.specPoints, 40, "specPoints is 40")

    -- Deep copy the db
    local function deepCopy(t)
        if type(t) ~= "table" then
            return t
        end
        local copy = {}
        for k, v in pairs(t) do
            copy[deepCopy(k)] = deepCopy(v)
        end
        return copy
    end
    local copied = deepCopy(db)

    -- Round trip through EnsureDB
    local loaded = Gear.EnsureDB(copied)
    local loadedRecord = loaded.characters["guid-rogue"]

    -- Build items: worn dps chest { STR 9, STA 3, ARMOR 150 },
    -- cand tank chest { STA 8, STR 3, ARMOR 150 }
    local items = {
        ["[Worn]"] = { stats = { [S.STR] = 9, [S.STA] = 3, [S.ARMOR] = 150 } },
        ["[Cand]"] = { stats = { [S.STA] = 8, [S.STR] = 3, [S.ARMOR] = 150 } },
    }

    local candItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    }

    local api = F.api(items, { guid = "guid-rogue" })

    -- Build the record with the loaded record's spec and a slot for the worn chest
    loadedRecord.slots[5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST")
    loadedRecord.guid = "guid-rogue"

    local gearNs2 = F.load()
    local Gear2 = gearNs2.Gear

    -- With spec 3 (tank row): upgrade
    F.withVerified(Gear2, "WARRIOR", function()
        loadedRecord.spec = 3
        loadedRecord.specPoints = 40
        local verdict = Gear2.Judge(api, loadedRecord, candItem)
        assert_eq(type(verdict), "table", "spec 3 verdict is a table")
        assert_eq(verdict.verdict, "upgrade", "spec 3 tank row gives upgrade")
    end)

    -- With spec removed: not (default STR_MELEE rows)
    F.withVerified(Gear2, "WARRIOR", function()
        loadedRecord.spec = nil
        loadedRecord.specPoints = 40
        local verdict = Gear2.Judge(api, loadedRecord, candItem)
        assert_eq(type(verdict), "table", "spec nil verdict is a table")
        assert_eq(verdict.verdict, "not", "spec nil default row gives not")
    end)
end

function tests.ScanUpdateSpecClearsTheSpecOnAFailedReadAfterATalentChange(ns, assert_eq)
    local db = { version = 1, characters = {} }

    -- Save spec 2 first with 28 points
    local api = fakeTraitApi({ 5, 20, 3 })
    Scan.UpdateSpec(db, api)
    assert_eq(db.characters["guid-rogue"].spec, 2, "saved spec is 2")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "saved points is 28")

    -- BrokenGroup read with clearOnFailure=true clears spec and specPoints
    local broken = fakeTraitApi({ 0, 0, 0 }, { brokenGroup = 2 })
    Scan.UpdateSpec(db, broken, true)
    assert_eq(db.characters["guid-rogue"].spec, nil, "broken read with clearOnFailure clears spec")
    assert_eq(db.characters["guid-rogue"].specPoints, nil, "broken read with clearOnFailure clears points")

    -- Save spec 2 again
    Scan.UpdateSpec(db, api)
    assert_eq(db.characters["guid-rogue"].spec, 2, "re-saved spec is 2")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "re-saved points is 28")

    -- Unsupported read (noTraits) with clearOnFailure=true also clears
    local unsupported = fakeTraitApi({ 0, 0, 0 }, { noTraits = true })
    Scan.UpdateSpec(db, unsupported, true)
    assert_eq(db.characters["guid-rogue"].spec, nil, "unsupported read with clearOnFailure clears spec")
    assert_eq(db.characters["guid-rogue"].specPoints, nil, "unsupported read with clearOnFailure clears points")

    -- Save spec 2 once more
    Scan.UpdateSpec(db, api)
    assert_eq(db.characters["guid-rogue"].spec, 2, "second re-saved spec is 2")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "second re-saved points is 28")

    -- Without clearOnFailure (nil or absent), broken read keeps spec 2
    local broken2 = fakeTraitApi({ 0, 0, 0 }, { brokenGroup = 3 })
    Scan.UpdateSpec(db, broken2)
    assert_eq(db.characters["guid-rogue"].spec, 2, "broken read without clearOnFailure keeps spec")
    assert_eq(db.characters["guid-rogue"].specPoints, 28, "broken read without clearOnFailure keeps points")
end

function tests.ScanTalentEventFailedReadClearsTheSpec(ns, assert_eq)
    -- Save spec 2 first with 28 points
    local points = { 5, 20, 3 }
    local initialApi = fakeTraitApi(points)
    local globals = fakeGlobals({}, nil, nil, initialApi)
    withGlobals(globals, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "TRAIT_CONFIG_UPDATED")
        assert_eq(gearNs.db.characters["guid-rogue"].spec, 2, "initial spec saved")
        assert_eq(gearNs.db.characters["guid-rogue"].specPoints, 28, "initial points saved")
    end)

    -- Replace the trait globals with broken ones and fire PLAYER_TALENT_UPDATE
    local brokenTraitApi = fakeTraitApi({ 0, 0, 0 }, { brokenGroup = 2 })
    local brokenGlobals = fakeGlobals({}, nil, nil, brokenTraitApi)
    withGlobals(brokenGlobals, function()
        gearCalls.scripts.OnEvent(nil, "PLAYER_TALENT_UPDATE")
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(record.spec, nil, "PLAYER_TALENT_UPDATE with broken traits clears spec")
        assert_eq(record.specPoints, nil, "PLAYER_TALENT_UPDATE with broken traits clears points")
    end)

    -- Save spec 2 again and verify PLAYER_ENTERING_WORLD keeps it
    withGlobals(globals, function()
        gearCalls.scripts.OnEvent(nil, "PLAYER_TALENT_UPDATE")
        assert_eq(gearNs.db.characters["guid-rogue"].spec, 2, "re-saved spec is 2")
        assert_eq(gearNs.db.characters["guid-rogue"].specPoints, 28, "re-saved points is 28")
    end)

    -- PLAYER_ENTERING_WORLD with the same broken fakes keeps spec 2
    withGlobals(brokenGlobals, function()
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-rogue"]
        assert_eq(record.spec, 2, "PLAYER_ENTERING_WORLD with broken traits keeps spec")
        assert_eq(record.specPoints, 28, "PLAYER_ENTERING_WORLD with broken traits keeps points")
    end)
end

function tests.ScanUpdateZoneSavesAZone(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    local record = Scan.UpdateZone(db, api)
    assert_eq(type(record), "table", "UpdateZone returns the record")
    assert_eq(record.zone, "Stormwind City", "zone saved")
    assert_eq(record.guid, "guid-rogue", "record created for the current player")
end

function tests.ScanUpdateZoneKeepsTheSavedZoneWithEmptyString(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    Scan.UpdateZone(db, api)
    local record = db.characters["guid-rogue"]
    assert_eq(record.zone, "Stormwind City", "zone saved in setup")
    api.GetRealZoneText = function() return "" end
    local result = Scan.UpdateZone(db, api)
    assert_eq(result.zone, "Stormwind City", "empty string leaves the saved zone unchanged")
end

function tests.ScanUpdateZoneKeepsTheSavedZoneWithNilApiAnswer(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    Scan.UpdateZone(db, api)
    api.GetRealZoneText = function() return nil end
    Scan.UpdateZone(db, api)
    assert_eq(db.characters["guid-rogue"].zone, "Stormwind City", "nil answer leaves the saved zone unchanged")
end

function tests.ScanUpdateZoneKeepsTheSavedZoneWithNumberAnswer(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    Scan.UpdateZone(db, api)
    api.GetRealZoneText = function() return 5 end
    Scan.UpdateZone(db, api)
    assert_eq(db.characters["guid-rogue"].zone, "Stormwind City", "a number answer leaves the saved zone unchanged")
end

function tests.ScanUpdateZoneWithoutGetRealZoneTextDoesNotError(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    Scan.UpdateZone(db, api)
    local record = db.characters["guid-rogue"]
    assert_eq(record.zone, "Stormwind City", "zone saved in setup")
    local api2 = fakeGlobals({})
    api2.GetRealZoneText = nil
    local result = Scan.UpdateZone(db, api2)
    assert_eq(result.zone, "Stormwind City", "missing GetRealZoneText keeps the saved zone")
end

function tests.ScanUpdateZoneWithNoGetRealZoneTextReturnsRecord(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = nil
    local result = Scan.UpdateZone(db, api)
    assert_eq(type(result), "table", "returns the record even without GetRealZoneText")
end

function tests.ScanUpdateCharacterWithIdentitySavesZone(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    Scan.UpdateCharacter(db, api, { identity = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.zone, "Stormwind City", "UpdateCharacter with identity saves the zone")
    assert_eq(record.name, "Sila", "identity saved too")
end

function tests.ScanUpdateCharacterWithIdentityKeepsZoneOnEmptyString(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = fakeGlobals({})
    api.GetRealZoneText = function() return "Stormwind City" end
    Scan.UpdateCharacter(db, api, { identity = true })
    local record = db.characters["guid-rogue"]
    assert_eq(record.zone, "Stormwind City", "zone saved in setup")
    api.GetRealZoneText = function() return "" end
    Scan.UpdateCharacter(db, api, { identity = true })
    assert_eq(record.zone, "Stormwind City", "empty string leaves the saved zone unchanged")
end

function tests.ScanRegistrationIncludesZoneChangedNewArea(ns, assert_eq)
    local registered = {}
    for _, event in ipairs(gearCalls.events) do
        registered[event] = true
    end
    assert_eq(registered.ZONE_CHANGED_NEW_AREA, true, "ZONE_CHANGED_NEW_AREA registered")
end

function tests.EnsureDBKeepsStringZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                zone = "Stormwind City",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-rogue"].zone, "Stormwind City", "string zone kept")
end

function tests.EnsureDBDropsNumberZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                zone = 5,
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-rogue"].zone, nil, "number zone dropped")
end

function tests.EnsureDBDropsEmptyStringZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                zone = "",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-rogue"].zone, nil, "empty string zone dropped")
end

function tests.EnsureDBDropsBooleanZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                zone = true,
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-rogue"].zone, nil, "boolean zone dropped")
end

function tests.EnsureDBDropsTableZone(ns, assert_eq)
    local db = {
        characters = {
            ["guid-rogue"] = {
                guid = "guid-rogue",
                name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
                zone = {},
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-rogue"].zone, nil, "table zone dropped")
end

return tests