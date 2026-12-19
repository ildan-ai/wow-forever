local _ = ...

-- The crafted upgrade API: which recorded characters a crafted item is
-- an upgrade for right now. The function does not exist yet, so every
-- test here fails until Tooltip.CraftedUpgradeFor lands.
local F = loadfile("tests/mehlogear_fixture.lua")()
F.load()

local gearNs = {}
for _, file in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Tooltip.lua" }) do
    local chunk = loadfile("MehloGear/" .. file)
    assert(chunk, "cannot load MehloGear/" .. file)
    chunk("MehloGear", gearNs)
end
local Gear = gearNs.Gear
local GearTooltip = gearNs.Tooltip
assert(type(Gear) == "table", "MehloGear did not define ns.Gear")
assert(type(GearTooltip) == "table", "MehloGear did not define ns.Tooltip")

-- The global is captured before any test runs, so the test that owns
-- it can put back whatever the surrounding harness had there.
local savedCraftedGlobal = _G.MehloGear_CraftedUpgradeFor

-- The stat keys the fixture's item stats are written with.
local S = {
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    ARMOR = "RESISTANCE0_NAME",
}

-- Every global the stubs replace is saved so each test puts the
-- client's world back exactly as it found it.
local GLOBAL_NAMES = { "C_Item", "C_TooltipInfo", "UnitGUID", "GameTooltip",
    "ITEM_BIND_ON_EQUIP", "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND",
    "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT",
    "ITEM_BIND_ON_PICKUP", "GetRealmName", "GetNormalizedRealmName",
    "INVTYPE_CHEST", "INVTYPE_WRIST", "INVTYPE_WEAPON" }
for name in pairs(F.strings) do
    GLOBAL_NAMES[#GLOBAL_NAMES + 1] = name
end

-- A crafted candidate the judge can read: the stub answers the full
-- 14 returns of C_Item.GetItemInfo from this spec, and fields can be
-- flipped from inside a test because the stub reads it at call time.
local function chestSpec(fields)
    local spec = {
        itemID = 9002, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_CHEST",
        classID = 4, subclassID = 3, bindType = 0,
    }
    for key, value in pairs(fields or {}) do
        if value == "none" then
            spec[key] = nil
        else
            spec[key] = value
        end
    end
    return spec
end

-- The stats the judge weighs: a big chest any empty slot gains from.
local items = {
    ["[Cand]"] = { stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 } },
    ["[WornBetter]"] = { stats = { [S.AGI] = 500, [S.STA] = 100, [S.ARMOR] = 900 } },
    -- A crafted one-hand sword and a lower-level worn sword, both with
    -- the speed the fixture prints the way item tooltips do.
    ["[CandWeapon]"] = { stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300,
        ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 40 }, speed = 2.60 },
    ["[WornWeapon]"] = { stats = { [S.AGI] = 10, [S.STA] = 10, [S.ARMOR] = 100,
        ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 20 }, speed = 2.60 },
}

-- Installs the client world the crafted answer reads, runs fn inside
-- pcall, then puts every replaced global back.
local function withWorld(spec, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    local api = F.api(items)
    local ok, err = pcall(function()
        _G.UnitGUID = function() return "Player-6925-03EC2B3B" end
        _G.ITEM_BIND_ON_EQUIP = "Binds when equipped"
        _G.ITEM_SOULBOUND = "Soulbound"
        _G.ITEM_BIND_ON_PICKUP = "Binds when picked up"
        _G.ITEM_ACCOUNTBOUND = "Binds to your account"
        _G.INVTYPE_CHEST = "Chest"
        _G.INVTYPE_WRIST = "Wrist"
        _G.INVTYPE_WEAPON = "Weapon"
        _G.C_TooltipInfo = {
            GetHyperlink = function(link)
                local raw = api.GetTooltipLines(link)
                if raw == nil then return nil end
                local out = {}
                for i = 1, #raw do
                    out[#out + 1] = {
                        leftText = raw[i].left,
                        rightText = raw[i].right,
                    }
                end
                return { lines = out }
            end,
        }
        _G.C_Item = {
            -- The crafted answer reads its facts straight from this
            -- call, so the stub returns the whole contract tuple.
            GetItemInfo = function()
                if spec.noInfo then return nil end
                return "Cand", spec.link, 2, 25, spec.minLevel,
                    "Armor", "Cloth", 1, spec.equipLoc, "tex",
                    10000, spec.classID, spec.subclassID, spec.bindType
            end,
            GetItemInfoInstant = function()
                return spec.itemID, "Armor", "Cloth", spec.equipLoc,
                    nil, spec.classID, spec.subclassID
            end,
            GetItemStats = function(link) return api.GetItemStats(link) end,
            GetItemSpell = function(link) return api.GetItemSpell(link) end,
        }
        for name in pairs(F.strings) do
            _G[name] = F.strings[name]
        end
        fn(spec)
    end)
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err, 0)
    end
end

-- A record with the identity fields the crafted answer reads. Empty
-- slots make the candidate an upgrade with an infinite gain.
local function record(guid, class, level, slots, fields)
    local r = F.record(class, level, slots, fields or {})
    r.guid = guid
    return r
end

-- The logged-in hunter and the same-server alt both have empty chest
-- slots, so both gain; both carry the server id and faction that tie
-- them together.
local ME_GUID = "Player-6925-03EC2B3B"
local ALT_GUID = "Player-6925-0000000A"
local function upgradeDB(opts)
    opts = opts or {}
    local me = record(ME_GUID, "HUNTER", opts.meLevel or 40, opts.meSlots,
        { name = "Main", surname = "One", faction = "Alliance" })
    local alt = record(ALT_GUID, "HUNTER", opts.altLevel or 40, opts.altSlots,
        { name = "Aldo", surname = "Wren", faction = "Alliance" })
    return {
        version = 1,
        characters = { [ME_GUID] = me, [ALT_GUID] = alt },
        settings = opts.settings or {},
    }
end

-- A beaten chest slot: the candidate gains nothing for that record.
local function beatenSlots()
    return { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") }
end

local function setDB(db)
    gearNs.db = db
    return db
end

-- Runs fn with a verified hunter and the default two-record world, so
-- the judge can weigh the candidate for both records. gearNs.db is
-- cleared again afterwards because it is a test-only global here.
local function withGains(spec, opts, fn)
    withWorld(spec, function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB(opts))
            fn(spec)
            gearNs.db = nil
        end)
    end)
end

local tests = {}

function tests.boe_upgrade_for_two(_, assert_eq)
    -- bindType 0: the current character plus every same-server
    -- same-faction record is judged. A record on another server and
    -- one of the other faction sit next to them in the db and must
    -- not appear.
    withGains(chestSpec(), {}, function()
        local db = gearNs.db
        db.characters["Player-1234-0000000C"] = record("Player-1234-0000000C",
            "HUNTER", 40, nil, { name = "Xara", faction = "Alliance" })
        db.characters["Player-6925-0000000B"] = record("Player-6925-0000000B",
            "HUNTER", 40, nil, { name = "Yuri", faction = "Horde" })
        local a = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(a), "table", "a gaining BoE chest answers a table")
        assert_eq(a.slot, "Chest", "the slot is the client's localized name")
        assert_eq(type(a.who), "table", "who is always a table")
        assert_eq(#a.who, 2, "only the current record and the faction alt gain")
        assert_eq(a.who[1].name, "Aldo Wren", "the names sort alphabetically")
        assert_eq(a.who[2].name, "Main One", "the current character is judged too")
        assert_eq(a.who[1].guid, ALT_GUID, "the entry carries the record's guid")
        assert_eq(a.who[2].guid, ME_GUID, "the own entry carries its guid")
    end)
end

function tests.bop_only_crafter(_, assert_eq)
    -- bindType 1 binds the item to whoever crafts it: even though the
    -- current character would gain too, only the crafter's record is
    -- judged.
    withGains(chestSpec({ bindType = 1 }), {}, function()
        local a = GearTooltip.CraftedUpgradeFor(9002, ALT_GUID)
        assert_eq(type(a), "table", "a crafted BoP answer names the crafter")
        assert_eq(#a.who, 1, "only the crafter's record is judged")
        assert_eq(a.who[1].guid, ALT_GUID, "the crafter is the alt")
        assert_eq(a.who[1].name, "Aldo Wren", "the crafter's name")
    end)
end

function tests.bop_without_crafter_nil(_, assert_eq)
    -- A BoP item with no crafter guid, or a guid that has no saved
    -- record, answers nobody.
    withGains(chestSpec({ bindType = 1 }), {}, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002, nil), nil,
            "no crafter guid, no answer")
        assert_eq(GearTooltip.CraftedUpgradeFor(9002, "Player-6925-FFFFFFFF"),
            nil, "a guid with no record answers nothing")
    end)
end

function tests.bind_unknown_nil(_, assert_eq)
    -- Only bind types 0, 1, 2 and 3 mean anything this reader knows;
    -- anything else answers nothing rather than guessing.
    withGains(chestSpec({ bindType = "none" }), {}, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
            "an unknown bind type answers nothing")
    end)
    withGains(chestSpec({ bindType = 4 }), {}, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
            "bind type 4 answers nothing")
    end)
end

function tests.uncached_item_nil(_, assert_eq)
    -- GetItemInfo returning nothing means the item is not cached yet,
    -- so there are no facts to judge from.
    withGains(chestSpec({ noInfo = true }), {}, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
            "an uncached item answers nothing")
    end)
end

function tests.not_equippable_nil(_, assert_eq)
    -- An item without an equip location cannot be worn by anyone.
    withGains(chestSpec({ equipLoc = "none" }), {}, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
            "an item without an equip location answers nothing")
    end)
end

function tests.setting_off_nil(_, assert_eq)
    -- The Gear setting off means Gear shows and answers nothing, the
    -- same rule UpgradeVerdict follows.
    withGains(chestSpec(), { settings = { tooltipLine = false } }, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
            "the tooltipLine setting off answers nothing")
    end)
end

function tests.nobody_gains_nil(_, assert_eq)
    -- Both records already wear a better chest, so nobody gains and
    -- the answer is nil rather than an empty who.
    withGains(chestSpec(), {
        meSlots = beatenSlots(), altSlots = beatenSlots(),
    }, function()
        assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
            "nobody gains, no answer")
    end)
end

function tests.future_level_not_counted(_, assert_eq)
    -- Mail needs level 40: both records sit below it, so each would
    -- only be an upgrade at a future level, and a future upgrade is
    -- not a gain right now.
    withGains(chestSpec({ minLevel = 40 }), { meLevel = 30, altLevel = 39 },
        function()
            assert_eq(GearTooltip.CraftedUpgradeFor(9002), nil,
                "an upgrade only at a future level does not count")
        end)
end

function tests.seen_and_slot(_, assert_eq)
    -- seen mirrors each record's lastSeen, nil when it was never
    -- saved; the slot name comes from _G[equipLoc].
    withGains(chestSpec({ equipLoc = "INVTYPE_WRIST" }), {}, function()
        local db = gearNs.db
        db.characters[ME_GUID].lastSeen = 111
        db.characters[ALT_GUID].lastSeen = 222
        local zed = record("Player-6925-0000000E", "HUNTER", 40, nil,
            { name = "Zed", faction = "Alliance" })
        -- A record with no lastSeen must read as seen = nil, so the
        -- default the fixture stamps in is removed by hand.
        zed.lastSeen = nil
        db.characters["Player-6925-0000000E"] = zed
        local a = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(a), "table", "a gaining wrist item answers a table")
        assert_eq(a.slot, "Wrist", "the slot is _G.INVTYPE_WRIST")
        assert_eq(#a.who, 3, "the third same-server alt gains too")
        assert_eq(a.who[1].name, "Aldo Wren", "sorted by name")
        assert_eq(a.who[1].seen, 222, "seen is the record's lastSeen")
        assert_eq(a.who[2].name, "Main One", "sorted by name")
        assert_eq(a.who[2].seen, 111, "seen is the record's lastSeen")
        assert_eq(a.who[3].name, "Zed", "sorted by name")
        assert_eq(a.who[3].seen, nil, "no lastSeen reads as no seen")
    end)

    -- With the localized global missing, the fallback builds the same
    -- word from the equip location itself.
    withWorld(chestSpec({ equipLoc = "INVTYPE_WRIST" }), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            -- Removing the global is what makes the fallback run.
            _G.INVTYPE_WRIST = nil
            local a = GearTooltip.CraftedUpgradeFor(9002)
            assert_eq(type(a), "table", "the fallback still answers")
            assert_eq(a.slot, "Wrist",
                "the fallback trims the prefix and capitalizes")
            gearNs.db = nil
        end)
    end)
end

function tests.fresh_copy(_, assert_eq)
    -- Mutating the first answer must not touch the second: every call
    -- builds its own tables from the records.
    withGains(chestSpec(), {}, function()
        local first = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(first), "table", "the first call answers a table")
        first.slot = "zzz"
        first.who[1].name = "hacked"
        first.who[1].seen = 999
        first.who[1].guid = "hacked"
        first.who[#first.who + 1] = { guid = "hacked" }
        local second = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(second), "table", "the second call answers a table")
        assert_eq(second.slot, "Chest", "the slot is rebuilt")
        assert_eq(#second.who, 2, "the who list is rebuilt")
        assert_eq(second.who[1].name, "Aldo Wren", "the name is rebuilt")
        assert_eq(second.who[1].guid, ALT_GUID, "the guid is rebuilt")
        assert_eq(second.who[2].name, "Main One", "the second entry is rebuilt")
    end)
end

function tests.bad_input_never_throws(_, assert_eq)
    assert_eq(type(GearTooltip.CraftedUpgradeFor), "function",
        "CraftedUpgradeFor exists")
    -- Every junk itemID and junk crafter guid combination answers nil
    -- inside pcall: the crafted API must never raise on bad input.
    withGains(chestSpec(), {}, function()
        local itemIDs = { nil, "x", 0, -1, 1.5, true }
        local guids = { 5, true, {} }
        for _, itemID in ipairs(itemIDs) do
            for _, guid in ipairs(guids) do
                local ok, answer = pcall(GearTooltip.CraftedUpgradeFor,
                    itemID, guid)
                assert_eq(ok, true,
                    "junk input never raises (itemID " .. tostring(itemID) .. ")")
                assert_eq(answer, nil, "junk input answers nothing")
            end
        end
    end)
end

function tests.damaged_records_skipped(_, assert_eq)
    -- Saved data can hold junk next to good records: a number, a
    -- string and an empty table must be skipped without a throw while
    -- the good records still answer.
    withGains(chestSpec(), {}, function()
        local db = gearNs.db
        db.characters["junk-number"] = 5
        db.characters["junk-string"] = "nonsense"
        db.characters["junk-empty"] = {}
        local a = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(a), "table", "junk records never break the answer")
        assert_eq(#a.who, 2, "the good records still answer")
        assert_eq(a.who[1].name, "Aldo Wren", "the alt still gains")
        assert_eq(a.who[2].name, "Main One", "the current record still gains")
    end)
end

function tests.crafted_weapon_gets_an_answer(_, assert_eq)
    -- A crafted one-hand weapon: the tooltip line the client prints is
    -- "Speed 2.60" next to the weapon's speed (the SPEED string), not
    -- the character sheet's "Attack Speed" (WEAPON_SPEED). The worn
    -- sword is lower level and weaker but swings at the same speed, so
    -- the verdict is an upgrade and the answer names the weapon slot.
    withGains(chestSpec({
        link = "[CandWeapon]",
        equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 7,
    }), {
        meSlots = { [16] = F.slot(9003, "[WornWeapon]", "INVTYPE_WEAPON") },
    }, function()
        local a = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(a), "table",
            "a crafted weapon with a readable speed answers a table")
        assert_eq(a.slot, "Weapon",
            "the slot is the client's localized weapon name")
        assert_eq(type(a.who), "table", "who is always a table")
    end)
end

function tests.global_is_the_function(_, assert_eq)
    -- The global is published at load and is the very function the
    -- table exposes; the previous global is put back afterwards.
    assert_eq(type(_G.MehloGear_CraftedUpgradeFor), "function",
        "Tooltip.lua publishes MehloGear_CraftedUpgradeFor")
    withGains(chestSpec(), {}, function()
        local fromGlobal = _G.MehloGear_CraftedUpgradeFor(9002)
        local fromTable = GearTooltip.CraftedUpgradeFor(9002)
        assert_eq(type(fromGlobal), "table", "the global answers a table")
        assert_eq(type(fromTable), "table", "the table function answers a table")
        assert_eq(fromGlobal.slot, fromTable.slot,
            "the global answers the same slot")
        assert_eq(#fromGlobal.who, #fromTable.who,
            "the global answers the same who count")
        assert_eq(fromGlobal.who[1].name, fromTable.who[1].name,
            "the global answers the same first name")
        assert_eq(fromGlobal.who[2].name, fromTable.who[2].name,
            "the global answers the same second name")
    end)
    -- The previous value goes back whatever it was, nil or otherwise.
    _G.MehloGear_CraftedUpgradeFor = savedCraftedGlobal
end

return tests
