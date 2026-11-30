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
local FILES = { "Data.lua", "Judge.lua", "Scan.lua" }
for index = 1, #FILES do
    local chunk = loadfile("MehloGear/" .. FILES[index])
    assert(chunk, "cannot load MehloGear/" .. FILES[index])
    chunk("MehloGear", gearNs)
end
local Gear = gearNs.Gear
assert(type(Gear) == "table", "MehloGear did not define ns.Gear")
assert(type(Gear.EnsureDB) == "function", "Data.lua did not define Gear.EnsureDB")
assert(type(Gear.Judge) == "function", "Judge.lua did not define Gear.Judge")
local Scan = gearNs.Scan
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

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

-- Judge reads Pawn and the current guid off the api table, never off _G.
local function judgeApi(opts)
    opts = opts or {}
    return {
        UnitGUID = function() return opts.guid or "guid-rogue" end,
        PawnShouldItemLinkHaveUpgradeArrow = opts.pawn,
        PawnGetItemData = opts.itemData,
        PawnIsItemAnUpgrade = opts.isUpgrade,
    }
end

-- A fake of the client globals Scan's wiring reads: `equipped` maps slot
-- to { itemID, link, level }, and ids in `uncached` report as not cached
-- until a load request clears them.
local function fakeGlobals(equipped, uncached, requests)
    equipped = equipped or {}
    uncached = uncached or {}
    requests = requests or {}
    return {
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
end

-- Stub just the client globals the wiring reads, run fn, then put the
-- globals back so other tests see a clean world.
local GLOBAL_NAMES = { "UnitGUID", "UnitName", "UnitClass", "UnitLevel", "time",
    "GetInventoryItemID", "GetInventoryItemLink", "C_Item", "C_Timer" }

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

function tests.JudgeByItemLevelUpgrade(ns, assert_eq)
    local verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "higher item level is an upgrade")
    assert_eq(verdict.source, "itemlevel", "no pawn in the api, item level answers")
    assert_eq(verdict.delta, 5, "delta is the level difference")
    assert_eq(verdict.slot, 1, "compared against the helm slot")
end

function tests.JudgeByItemLevelNot(ns, assert_eq)
    local verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Dim Helm]", itemLevel = 8, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "not", "lower item level is not an upgrade")
    assert_eq(verdict.source, "itemlevel", "item level answered")
    assert_eq(verdict.delta, -2, "delta goes negative for a loss")
    assert_eq(verdict.slot, 1, "compared against the helm slot")
end

function tests.JudgeNoVerdictAboveTheCharacterLevel(ns, assert_eq)
    local verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = 41 })
    assert_eq(verdict, nil, "item above the character level gets no verdict")

    local record = savedRecord()
    record.level = 15
    verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = 20 })
    assert_eq(verdict, nil, "item above a level 15 character gets no verdict")
end

function tests.JudgeVerdictAtExactlyTheCharacterLevel(ns, assert_eq)
    local verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = 40 })
    assert_eq(verdict.verdict, "upgrade", "item at exactly the character level is an upgrade")

    verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = 1 })
    assert_eq(verdict.verdict, "upgrade", "item well below the character level is an upgrade")
end

function tests.JudgeKeepsTheVerdictWithoutLevelData(ns, assert_eq)
    local record = savedRecord()
    record.level = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = 99 })
    assert_eq(verdict.verdict, "upgrade", "no character level skips the required level rule")

    record = savedRecord()
    record.level = "40"
    verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = 99 })
    assert_eq(verdict.verdict, "upgrade", "string character level skips the required level rule")

    verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = nil })
    assert_eq(verdict.verdict, "upgrade", "no required level skips the required level rule")

    verdict = Gear.Judge(judgeApi(), savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD", minLevel = "99" })
    assert_eq(verdict.verdict, "upgrade", "string required level skips the required level rule")
end

function tests.JudgeEmptySlotIsUpgrade(ns, assert_eq)
    local record = savedRecord()
    record.slots = {}
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "an empty slot counts as an upgrade")
    assert_eq(verdict.delta, 15, "the empty slot levels from nothing")
    assert_eq(verdict.slot, 1, "the empty candidate slot is named")
end

function tests.JudgeRingComparesLowerRing(ns, assert_eq)
    local record = savedRecord()
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Ring]", itemLevel = 22, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict.verdict, "upgrade", "above the weaker ring")
    assert_eq(verdict.slot, 11, "the weaker ring slot is compared")
    assert_eq(verdict.delta, 2, "delta against the weaker ring")

    verdict = Gear.Judge(judgeApi(), record,
        { link = "[Dim Ring]", itemLevel = 18, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict.verdict, "not", "below the weaker ring")
    assert_eq(verdict.slot, 11, "still compared against the weaker ring")
    assert_eq(verdict.delta, -2, "negative against the weaker ring")
end

function tests.JudgeWornItemGetsNoVerdict(ns, assert_eq)
    local record = savedRecord()
    record.slots[2] = { itemID = 7100, link = "[Old Neck]", itemLevel = 12, equipLoc = "INVTYPE_NECK" }
    local verdict = Gear.Judge(judgeApi(), record,
        { itemID = 7100, link = "[Old Neck]", itemLevel = 12, equipLoc = "INVTYPE_NECK" })
    assert_eq(verdict, nil, "the worn neck itself gets no verdict")

    verdict = Gear.Judge(judgeApi(), record,
        { itemID = 7000, link = "[Old Helm]", itemLevel = 10, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict, nil, "the worn helm itself gets no verdict")
end

function tests.JudgeDifferentItemStillGetsVerdict(ns, assert_eq)
    local record = savedRecord()
    record.slots[2] = { itemID = 7100, link = "[Old Neck]", itemLevel = 12, equipLoc = "INVTYPE_NECK" }
    local verdict = Gear.Judge(judgeApi(), record,
        { itemID = 7101, link = "[New Neck]", itemLevel = 20, equipLoc = "INVTYPE_NECK" })
    assert_eq(verdict.verdict, "upgrade", "a different neck is still an upgrade")
    assert_eq(verdict.slot, 2, "compared against the neck slot")

    verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "no itemID means no self-check")
end

function tests.JudgeRingWornInEitherSlotGetsNoVerdict(ns, assert_eq)
    local record = savedRecord()
    local verdict = Gear.Judge(judgeApi(), record,
        { itemID = 7300, link = "[Old Ring]", itemLevel = 20, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict, nil, "the ring worn in slot 11 gets no verdict")

    verdict = Gear.Judge(judgeApi(), record,
        { itemID = 7301, link = "[Plain Ring]", itemLevel = 25, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict, nil, "the ring worn in slot 12 gets no verdict")

    verdict = Gear.Judge(judgeApi(), record,
        { itemID = 7302, link = "[Bright Ring]", itemLevel = 30, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict.verdict, "upgrade", "a different ring still gets a verdict")
end

function tests.JudgePawnUpgradePercent(ns, assert_eq)
    local upgradeInfo = {
        { ScaleName = "HeadScale", LocalizedScaleName = "Head Scale",
          PercentUpgrade = 0.05 },
        { ScaleName = "RingScale", LocalizedScaleName = "Ring Scale",
          PercentUpgrade = 0.12, ExistingItemLink = "[Old Ring]" },
    }
    local api = judgeApi({
        pawn = function(link, forUpgrade) return true end,
        itemData = function(link) return { link = link } end,
        isUpgrade = function(itemTable) return upgradeInfo end,
    })
    local verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Ring]", itemLevel = 30, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict.verdict, "upgrade", "pawn's upgrade arrow decides")
    assert_eq(verdict.source, "pawn", "pawn answered")
    assert_eq(verdict.percent, 0.12, "the best percent upgrade wins")
    assert_eq(verdict.slot, 11, "the slot pawn upgraded from is named")
end

function tests.JudgePawnSaysNot(ns, assert_eq)
    local api = judgeApi({
        pawn = function() return false end,
    })
    local verdict = Gear.Judge(api, savedRecord(),
        { link = "[Dim Ring]", itemLevel = 30, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict.verdict, "not", "pawn's no arrow is a no")
    assert_eq(verdict.source, "pawn", "pawn answered")
    assert_eq(verdict.percent, nil, "no percent without upgrade info")
end

function tests.JudgePawnCannotAnswerYet(ns, assert_eq)
    local api = judgeApi({
        pawn = function() return nil end,
    })
    local verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "unknown", "nil from pawn means ask again later")
    assert_eq(verdict.source, "pawn", "pawn was asked, it just could not say")
end

function tests.JudgePawnErrorIsNotACrash(ns, assert_eq)
    local api = judgeApi({
        pawn = function() error("pawn blew up") end,
    })
    local verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "unknown", "an erroring pawn counts as no answer")
    assert_eq(verdict.source, "pawn", "pawn was still the source asked")

    -- The upgrade arrow works but the scales blow up: still an upgrade,
    -- just without a percent.
    api = judgeApi({
        pawn = function() return true end,
        itemData = function() return { link = "[Bright Helm]" } end,
        isUpgrade = function() error("no scales loaded") end,
    })
    verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "the arrow alone still decides")
    assert_eq(verdict.percent, nil, "no percent without usable upgrade info")

    -- With no upgrade info at all the verdict survives too.
    api = judgeApi({ pawn = function() return true end })
    verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "pawn true with no helpers is an upgrade")
    assert_eq(verdict.percent, nil, "no percent without upgrade info")
end

function tests.JudgePawnIgnoredForOtherCharacter(ns, assert_eq)
    local api = judgeApi({
        guid = "guid-mage",
        pawn = function() return true end,
        itemData = function() return {} end,
        isUpgrade = function() return { { PercentUpgrade = 0.5 } } end,
    })
    local verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "pawn saw the mage's helm, item level still says upgrade")
    assert_eq(verdict.source, "itemlevel", "another character's record never asks pawn")
    assert_eq(verdict.delta, 5, "delta comes from the item levels")
    assert_eq(verdict.slot, 1, "compared against the helm slot")
end

function tests.JudgeWithoutPawnFallsBackToItemLevel(ns, assert_eq)
    -- An api that names no pawn functions at all, like the game without
    -- Pawn installed.
    local api = { UnitGUID = function() return "guid-rogue" end }
    local verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "higher item level wins without pawn")
    assert_eq(verdict.source, "itemlevel", "item level is the only source left")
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

function tests.JudgeUnknownItemLevelEquipped(ns, assert_eq)
    -- An equipped slot whose item level is not known yet yields unknown.
    local record = savedRecord()
    record.slots[1].itemLevel = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "unknown", "unknown equipped level")
    assert_eq(verdict.source, "itemlevel", "item level source")
    assert_eq(verdict.slot, 1, "the candidate slot with unknown level")
    assert_eq(verdict.delta, nil, "no delta when unknown")
end

function tests.JudgeUnknownItemLevelCompetingSlot(ns, assert_eq)
    -- A ring slot whose level is unknown makes the ring verdict unknown.
    local record = savedRecord()
    record.slots[11].itemLevel = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Ring]", itemLevel = 22, equipLoc = "INVTYPE_FINGER" })
    assert_eq(verdict.verdict, "unknown", "a ring with unknown competing slot")
    assert_eq(verdict.source, "itemlevel", "item level source")
end

function tests.JudgeUnknownCandidateItemLevel(ns, assert_eq)
    -- A candidate with no item level yet cannot be compared at all.
    local record = savedRecord()
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Mystery Helm]", equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "unknown", "no candidate item level is unknown")
    assert_eq(verdict.source, "itemlevel", "item level source")
    assert_eq(verdict.slot, 1, "the compared slot is still named")
    assert_eq(verdict.delta, nil, "no delta without a candidate level")
end

function tests.JudgeTwoHandAgainstBothHands(ns, assert_eq)
    local record = savedRecord()
    record.slots[16] = { itemID = 8000, link = "[Sword]", itemLevel = 15 }
    record.slots[17] = { itemID = 8001, link = "[Dagger]", itemLevel = 20 }
    -- Two-hander compares against the higher: 20.
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Greatsword]", itemLevel = 22, equipLoc = "INVTYPE_2HWEAPON" })
    assert_eq(verdict.verdict, "upgrade", "above the higher off-hand")
    assert_eq(verdict.source, "itemlevel", "item level source")
    assert_eq(verdict.delta, 2, "delta against the higher level")

    verdict = Gear.Judge(judgeApi(), record,
        { link = "[Weak Greatsword]", itemLevel = 18, equipLoc = "INVTYPE_2HWEAPON" })
    assert_eq(verdict.verdict, "not", "below the higher off-hand")
    assert_eq(verdict.delta, -2, "negative delta against the higher")
end

function tests.JudgeTwoHandAgainstMainHandOnly(ns, assert_eq)
    local record = savedRecord()
    record.slots[16] = { itemID = 8000, link = "[Sword]", itemLevel = 15 }
    record.slots[17] = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Greatsword]", itemLevel = 22, equipLoc = "INVTYPE_2HWEAPON" })
    assert_eq(verdict.verdict, "upgrade", "above the main hand")
    assert_eq(verdict.delta, 7, "delta against the main hand")
    assert_eq(verdict.slot, 16, "compared against the main hand slot")
end

function tests.JudgePawnMissingGuidUsesItemLevel(ns, assert_eq)
    -- A record without a guid falls back to item level even when Pawn
    -- is available.
    local api = judgeApi({
        pawn = function() return true end,
        itemData = function() return {} end,
        isUpgrade = function() return { { PercentUpgrade = 0.5 } } end,
    })
    local record = savedRecord()
    record.guid = nil
    local verdict = Gear.Judge(api, record,
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD" })
    assert_eq(verdict.verdict, "upgrade", "item level judges without a guid")
    assert_eq(verdict.source, "itemlevel", "item level used")
    assert_eq(verdict.delta, 5, "delta from item levels")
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

function tests.JudgeShieldWithTwoHanderIsNot(ns, assert_eq)
    local record = savedRecord()
    record.slots[16] = { itemID = 8000, link = "[Great Axe]", itemLevel = 20,
        equipLoc = "INVTYPE_2HWEAPON" }
    record.slots[17] = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Shield]", itemLevel = 15, equipLoc = "INVTYPE_SHIELD" })
    assert_eq(verdict.verdict, "not", "a shield beside a two-hander is not an upgrade")
    assert_eq(verdict.source, "itemlevel", "item level source")
    assert_eq(verdict.slot, 16, "the two-hander's slot is named")
    assert_eq(verdict.delta, nil, "no delta without a level comparison")
    assert_eq(verdict.percent, nil, "no percent either")
end

function tests.JudgeOneHanderWithTwoHanderIsNot(ns, assert_eq)
    local record = savedRecord()
    record.slots[16] = { itemID = 8000, link = "[Great Axe]", itemLevel = 20,
        equipLoc = "INVTYPE_2HWEAPON" }
    record.slots[17] = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Sword]", itemLevel = 30, equipLoc = "INVTYPE_WEAPON" })
    assert_eq(verdict.verdict, "not", "a one-hander beside a two-hander is not an upgrade")
    assert_eq(verdict.source, "itemlevel", "item level source")
    assert_eq(verdict.slot, 16, "the two-hander's slot is named")
    for _, equipLoc in ipairs({ "INVTYPE_HOLDABLE", "INVTYPE_WEAPONOFFHAND", "INVTYPE_WEAPONMAINHAND" }) do
        local other = Gear.Judge(judgeApi(), record,
            { link = "[Other]", itemLevel = 30, equipLoc = equipLoc })
        assert_eq(other.verdict, "not", equipLoc .. " beside a two-hander is not an upgrade")
    end
end

function tests.JudgeShieldWithOneHanderStillCompares(ns, assert_eq)
    local record = savedRecord()
    record.slots[16] = { itemID = 8000, link = "[Sword]", itemLevel = 15,
        equipLoc = "INVTYPE_WEAPON" }
    record.slots[17] = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Shield]", itemLevel = 15, equipLoc = "INVTYPE_SHIELD" })
    assert_eq(verdict.verdict, "upgrade", "a shield beside a one-hander fills the empty off hand")
    assert_eq(verdict.slot, 17, "compared against the off hand slot")
end

function tests.JudgeShieldWithoutRecordedEquipLocKeepsOldRule(ns, assert_eq)
    local record = savedRecord()
    -- Records saved before the equipLoc field existed have none here.
    record.slots[16] = { itemID = 8000, link = "[Great Axe]", itemLevel = 20 }
    record.slots[17] = nil
    local verdict = Gear.Judge(judgeApi(), record,
        { link = "[Bright Shield]", itemLevel = 15, equipLoc = "INVTYPE_SHIELD" })
    assert_eq(verdict.verdict, "upgrade", "without a recorded equip loc the old rule stands")
    assert_eq(verdict.slot, 17, "compared against the off hand slot")
end

function tests.JudgeToolGetsNoVerdict(ns, assert_eq)
    -- 2 is Enum.ItemClass.Weapon, 14 Miscellaneous (mining picks), 20
    -- Fishing pole. The pawn arrow that would say true is ignored too.
    local api = judgeApi({
        pawn = function() return true end,
        itemData = function() return {} end,
        isUpgrade = function() return { { PercentUpgrade = 0.5 } } end,
    })
    local pick = { link = "[Mining Pick]", itemLevel = 30,
        equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 14 }
    local verdict = Gear.Judge(api, savedRecord(), pick)
    assert_eq(verdict, nil, "a mining pick gets no verdict")
    local pole = { link = "[Fishing Pole]", itemLevel = 30,
        equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 20 }
    verdict = Gear.Judge(api, savedRecord(), pole)
    assert_eq(verdict, nil, "a fishing pole gets no verdict")
    -- Not a tool: the same class without a tool subclass answers as usual.
    verdict = Gear.Judge(api, savedRecord(),
        { link = "[Bright Helm]", itemLevel = 15, equipLoc = "INVTYPE_HEAD",
          classID = 2, subclassID = 1 })
    assert_eq(verdict.verdict, "upgrade", "a weapon that is no tool is still judged")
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

return tests
