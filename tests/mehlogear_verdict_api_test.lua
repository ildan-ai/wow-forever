local _ = ...

-- The tooltip verdict API the Market owner rule stands on: Mehlo Gear
-- answers one read-only question about the hovered item, for the
-- character at the keyboard and, for an unbound BoE, for recorded
-- characters on the same server and faction.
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

-- The stat keys the fixture's item stats are written with.
local S = {
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    ARMOR = "RESISTANCE0_NAME",
}

-- The bind labels the tests share, and the hovered line arrays built
-- from them.
local BOE = "Binds when equipped"
local SOULBOUND = "Soulbound"
local boeLines = { { leftText = BOE } }
local soulboundLines = { { leftText = SOULBOUND } }

-- Every _G string the judge reads comes from the fixture; the names
-- are captured so each test can put the client's world back.
local GLOBAL_NAMES = { "C_Item", "C_TooltipInfo", "UnitGUID", "GameTooltip",
    "ITEM_BIND_ON_EQUIP", "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND",
    "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT",
    "ITEM_BIND_ON_PICKUP", "GetRealmName", "GetNormalizedRealmName" }
for name in pairs(F.strings) do
    GLOBAL_NAMES[#GLOBAL_NAMES + 1] = name
end

-- A chest the judge can read: the fixture api answers the stats and
-- the tooltip lines, the spec answers the item facts the tooltip
-- itself reads off C_Item. Fields can be flipped from inside fn
-- because the stubs read the spec at call time.
local function chestSpec(fields)
    local spec = {
        itemID = 9002, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_CHEST",
        classID = 4, subclassID = 3,
    }
    for key, value in pairs(fields or {}) do
        spec[key] = value
    end
    return spec
end

-- A hunter chest the logged-in character already beats, so own reads
-- "not" while an alt with an empty chest still gains.
local items = {
    ["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
    ["[Cand]"] = { stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 } },
    ["[WornBetter]"] = { stats = { [S.AGI] = 500, [S.STA] = 100, [S.ARMOR] = 900 } },
    ["[Robe]"] = {
        stats = {
            [S.ARMOR] = 39,
            ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = 20,
            ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 7,
        },
        lines = {
            { left = "Shimmering Robe of Healing" },
            { left = "Equip: Increases healing done by up to 20 and damage done by up to 7 for all magical spells and effects." },
        },
    },
}

-- A one-hand mace: outside the Hunter weapon list, so only usability
-- decides the answer.
local maceItems = {
    ["[Worn]"] = { stats = { [S.STR] = 5 }, speed = 2.0 },
    ["[Cand]"] = { stats = { [S.STR] = 5 }, speed = 2.0 },
}
local maceSpec = {
    itemID = 9002, link = "[Cand]",
    minLevel = 30, equipLoc = "INVTYPE_WEAPONMAINHAND",
    classID = 2, subclassID = 4, noLines = true,
}

-- Installs the client world the Gear tooltip reads, runs fn inside
-- pcall, then puts every replaced global back.
local function withWorld(spec, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    local api = F.api(items)
    local ok, err = pcall(function()
        _G.UnitGUID = function() return "Player-6925-03EC2B3B" end
        _G.ITEM_BIND_ON_EQUIP = BOE
        _G.ITEM_SOULBOUND = SOULBOUND
        _G.C_TooltipInfo = {
            GetHyperlink = function(link)
                if spec.noLines then return nil end
                local raw = api.GetTooltipLines(link)
                if raw == nil then return nil end
                local out = {}
                for i = 1, #raw do
                    out[#out + 1] = {
                        leftText = raw[i].left,
                        rightText = raw[i].right,
                        leftColor = raw[i].red and { r = 1, g = 0, b = 0 } or nil,
                    }
                end
                return { lines = out }
            end,
        }
        _G.C_Item = {
            GetItemInfo = function()
                return "Cand", spec.link, 2, 25, spec.minLevel,
                    nil, nil, nil, spec.equipLoc
            end,
            GetItemInfoInstant = function()
                return spec.itemID, "Armor", "Cloth", spec.equipLoc,
                    nil, spec.classID, spec.subclassID
            end,
            GetItemStats = spec.badStats
                and function() error("boom") end
                or function(link) return api.GetItemStats(link) end,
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

-- A record with the identity fields the verdicts read. Empty slots
-- make the chest an upgrade with an infinite gain.
local function record(guid, class, level, slots, fields)
    local r = F.record(class, level, slots, fields or {})
    r.guid = guid
    return r
end

-- The logged-in hunter already wears a better chest; the alt has an
-- empty one, so the hovered chest is a gain for the alt alone. Both
-- carry the server id and faction that tie them together.
local ME_GUID = "Player-6925-03EC2B3B"
local ALT_GUID = "Player-6925-0000000A"
local function upgradeDB(opts)
    opts = opts or {}
    local me = record(ME_GUID, "HUNTER", 40,
        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
        { name = "Main", surname = "One", faction = "Alliance" })
    local alt = record(ALT_GUID, "HUNTER", opts.altLevel or 40, opts.altSlots,
        { name = "Aldo", surname = "Wren", faction = "Alliance" })
    return {
        version = 1,
        characters = { [ME_GUID] = me, [ALT_GUID] = alt },
        settings = {},
    }
end

local function setDB(db)
    gearNs.db = db
    return db
end

local tests = {}

function tests.IsUnboundBoEReadsAnEquipLine(ns, assert_eq)
    withWorld(chestSpec(), function()
        assert_eq(GearTooltip.IsUnboundBoE(boeLines), true,
            "the binds-when-equipped line means unbound")
        assert_eq(GearTooltip.IsUnboundBoE(
            { { leftText = "junk" }, { leftText = BOE } }), true,
            "the equip line counts wherever it sits")
    end)
end

function tests.IsUnboundBoEFalseForBoundOrUnreadable(ns, assert_eq)
    withWorld(chestSpec(), function()
        assert_eq(GearTooltip.IsUnboundBoE(soulboundLines), false,
            "a soulbound item is not unbound")
        assert_eq(GearTooltip.IsUnboundBoE(
            { { leftText = SOULBOUND }, { leftText = BOE } }), false,
            "a soulbound line outweighs the equip line")
        _G.ITEM_ACCOUNTBOUND = "Binds to your account"
        assert_eq(GearTooltip.IsUnboundBoE(
            { { leftText = "Binds to your account" }, { leftText = BOE } }), false,
            "an account bound line outweighs the equip line")
        -- A global that is not a string says nothing and is ignored.
        _G.ITEM_BIND_ON_PICKUP = 5
        assert_eq(GearTooltip.IsUnboundBoE(boeLines), true,
            "a non-string bind global is ignored")
        assert_eq(GearTooltip.IsUnboundBoE(nil), false, "no lines at all")
        assert_eq(GearTooltip.IsUnboundBoE({}), false, "an empty tooltip")
        assert_eq(GearTooltip.IsUnboundBoE("junk"), false, "lines not a table")
        assert_eq(GearTooltip.IsUnboundBoE({ { }, "junk" }), false,
            "entries without a readable leftText say nothing")
    end)
end

function tests.UpgradeVerdictIsPublishedAsAGlobal(ns, assert_eq)
    -- Tooltip.lua must publish the read-only global as soon as it
    -- loads, as the very same function the table exposes.
    assert_eq(type(_G.MehloGear_UpgradeVerdict), "function",
        "Tooltip.lua publishes MehloGear_UpgradeVerdict")
    assert_eq(_G.MehloGear_UpgradeVerdict, GearTooltip.UpgradeVerdict,
        "the global is the table's UpgradeVerdict")
end

function tests.VerdictsAnswersNilForJunkOrUnequippable(ns, assert_eq)
    withWorld(chestSpec(), function(spec)
        F.withVerified(Gear, "HUNTER", function()
            setDB({ version = 1, characters = {}, settings = {} })
            assert_eq(GearTooltip.Verdicts(nil, boeLines), nil, "no link at all")
            assert_eq(GearTooltip.Verdicts(5, boeLines), nil, "a non-string link")
            assert_eq(GearTooltip.Verdicts("", boeLines), nil, "an empty link")
            spec.equipLoc = nil
            assert_eq(GearTooltip.Verdicts("[Cand]", boeLines), nil,
                "an item without an equip location is not gear")
            spec.equipLoc = "INVTYPE_CHEST"
            gearNs.db = nil
            assert_eq(GearTooltip.Verdicts("[Cand]", boeLines), nil,
                "no saved characters, no verdicts")
            -- A client API that raises must never break the tooltip.
            _G.C_Item.GetItemStats = function() error("boom") end
            setDB(upgradeDB())
            local ok, answer = pcall(function()
                return GearTooltip.Verdicts("[Cand]", boeLines)
            end)
            assert_eq(ok, true, "a raising API never escapes Verdicts")
            assert_eq(answer, nil, "a raising API answers nothing")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsJudgesTheLoggedInCharacter(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local me = record(ME_GUID, "HUNTER", 40, nil,
                { name = "Main", surname = "One", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a readable equippable item gives a table")
            assert_eq(type(v.own), "table", "the logged-in character gets a verdict")
            assert_eq(v.own.verdict, "upgrade", "an empty chest slot gains")
            assert_eq(v.own.confidence, "low", "the fixture row carries low confidence")
            assert_eq(type(v.own.reason), "string", "the verdict carries a reason")
            assert_eq(type(v.alts), "table", "alts is always a table")
            assert_eq(#v.alts, 0, "no other records, no alt entries")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsOwnNotWhenTheClassCannotUseIt(ns, assert_eq)
    -- A one-hand mace is not in the Hunter weapon list: usability
    -- decides, the stats never get weighed.
    local savedItems = items
    local spec = maceSpec
    -- withWorld closes over items; run the mace case through the same
    -- helper by swapping the table it reads.
    local ok, err = pcall(function()
        items = maceItems
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                local me = record(ME_GUID, "HUNTER", 40, nil,
                    { name = "Main", surname = "One", faction = "Alliance" })
                setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
                local v = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(type(v), "table", "a usable question still gets a table")
                assert_eq(v.own.verdict, "not", "a mace is not for hunters")
                assert_eq(type(v.own.reason), "string", "the not carries a reason")
                assert_eq(#v.alts, 0, "no alt can use it either")
                gearNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)
end

function tests.VerdictsFindsAnAltUpgradeForUnboundBoE(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a readable item gives a table")
            assert_eq(v.own.verdict, "not", "the logged-in hunter already beats it")
            assert_eq(#v.alts, 1, "one same-server alt gains")
            local entry = v.alts[1]
            assert_eq(entry.name, "Aldo Wren", "the surname joins the name when saved")
            assert_eq(entry.level, 40, "the alt's saved level")
            assert_eq(entry.atLevel, nil, "an upgrade now carries no future level")
            assert_eq(entry.gain, math.huge, "an empty slot gains infinitely")
            assert_eq(entry.confidence, "low", "the fixture row carries low confidence")
            assert_eq(type(entry.reason), "string", "the entry carries a reason")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsSkipsAltsOffServerOrFaction(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local function altRec(guid, name, faction)
                return record(guid, "HUNTER", 40, nil,
                    { name = name, faction = faction })
            end
            local db = {
                version = 1,
                characters = {
                    [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                        { name = "Main", surname = "One", faction = "Alliance" }),
                    [ALT_GUID] = altRec(ALT_GUID, "Aldo", "Alliance"),
                    ["Player-1234-0000000C"] = altRec("Player-1234-0000000C", "Xara", "Alliance"),
                    ["Player-6925-0000000B"] = altRec("Player-6925-0000000B", "Yuri", "Horde"),
                    ["Player-6925-0000000D"] = altRec("Player-6925-0000000D", "Zed", nil),
                },
                settings = {},
            }
            setDB(db)
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(#v.alts, 1, "only the same server and faction counts")
            assert_eq(v.alts[1].name, "Aldo", "the matching alt")

            -- The logged-in record's own faction is the other side of
            -- the comparison: missing there, no alt can match.
            db.characters[ME_GUID].faction = nil
            v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(#v.alts, 0, "no logged-in faction, no alts")

            -- A bound item belongs to nobody else, so no alt entries.
            db.characters[ME_GUID].faction = "Alliance"
            local v2 = GearTooltip.Verdicts("[Cand]", soulboundLines)
            assert_eq(type(v2), "table", "a bound item still gets a table")
            assert_eq(#v2.alts, 0, "a soulbound item is never an alt's gain")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsMalformedGuidNeverMatches(ns, assert_eq)
    -- A malformed or missing guid parses to no server id, so the alt
    -- can never be a neighbour, even when the faction agrees. Built
    -- like upgradeDB but with broken guids one at a time.
    local function malformedDB(altGuid)
        local alt = record(altGuid, "HUNTER", 40, nil,
            { name = "Aldo", surname = "Wren", faction = "Alliance" })
        return {
            version = 1,
            characters = {
                [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                    { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                    { name = "Main", surname = "One", faction = "Alliance" }),
                [altGuid or "some-key"] = alt,
            },
            settings = {},
        }
    end

    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local badGuids = { "garbage", "", "Player--0000000A",
                "Creature-0-6925-1-1-1-1", "6925",
                "Player-6925-", "Player-6925-garbage",
                "Player-6925-03EC2B3B-extra", "player-6925-03EC2B3B" }
            for _, bad in ipairs(badGuids) do
                setDB(malformedDB(bad))
                local v = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(type(v), "table", "a readable item gives a table")
                assert_eq(#v.alts, 0,
                    "a malformed or missing alt guid matches nobody")
            end

            -- A record with no guid field at all is its own case:
            -- the key exists but carries no value to parse.
            setDB(malformedDB(nil))
            local noGuid = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(noGuid), "table", "a readable item gives a table")
            assert_eq(#noGuid.alts, 0,
                "a record with no guid matches nobody")

            -- A live guid shaped like a prefix but not a whole guid
            -- matches nobody, even against a real-shaped alt and a
            -- logged-in record keyed by that live value.
            _G.UnitGUID = function() return "Player-6925-garbage" end
            local liveGuid = "Player-6925-garbage"
            local db = malformedDB(ALT_GUID)
            db.characters[liveGuid] = record(liveGuid, "HUNTER", 40,
                { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                { name = "Main", surname = "One", faction = "Alliance" })
            setDB(db)
            local live = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(live), "table", "a readable item gives a table")
            assert_eq(live == nil or #live.alts == 0, true,
                "a prefix-shaped live guid matches nobody")

            -- A live guid that parses to nothing matches nobody either.
            _G.UnitGUID = function() return "garbage" end
            setDB(malformedDB(ALT_GUID))
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(v == nil or #v.alts == 0, true, "a malformed live guid matches nobody")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsEmptyRealmNameNoLongerBlocks(ns, assert_eq)
    -- The realm APIs no longer decide the neighbourhood: same-server
    -- same-faction alts still gain even when the client answers no
    -- realm at all.
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            _G.GetRealmName = function() return "" end
            _G.GetNormalizedRealmName = function() return "" end
            setDB(upgradeDB())
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a readable item gives a table")
            assert_eq(#v.alts, 1, "the same-server alt still gains")
            assert_eq(v.alts[1].name, "Aldo Wren", "the matching alt")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsMarksAFutureUpgradeAtLevel(ns, assert_eq)
    withWorld(chestSpec({ minLevel = 40 }), function()
        F.withVerified(Gear, "HUNTER", function()
            -- Mail needs level 40: at 39 the level gate answers nil,
            -- at 40 the same chest is an upgrade.
            setDB(upgradeDB({ altLevel = 39 }))
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(#v.alts, 1, "the future level still counts")
            local entry = v.alts[1]
            assert_eq(entry.level, 39, "the alt's own saved level")
            assert_eq(entry.atLevel, 40, "the level the item becomes wearable")
            assert_eq(entry.gain, math.huge, "the gain is judged at that level")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "upgrade",
                "a future upgrade is an upgrade answer")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsSortsAltsByGainThenName(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local db = {
                version = 1,
                characters = {
                    [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                        { name = "Main", surname = "One", faction = "Alliance" }),
                    ["Player-6925-0000000A"] = record("Player-6925-0000000A", "HUNTER", 40,
                        { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") },
                        { name = "Aldo", faction = "Alliance" }),
                    ["Player-6925-0000000B"] = record("Player-6925-0000000B", "HUNTER", 40, nil,
                        { name = "Bram", surname = "Stone", faction = "Alliance" }),
                    ["Player-6925-0000000C"] = record("Player-6925-0000000C", "HUNTER", 40, nil,
                        { name = "Cara", surname = "Vale", faction = "Alliance" }),
                },
                settings = {},
            }
            setDB(db)
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(#v.alts, 3, "every same-server alt with a gain")
            assert_eq(v.alts[1].name, "Bram Stone", "an infinite gain leads")
            assert_eq(v.alts[2].name, "Cara Vale", "infinite gains tie by name")
            assert_eq(v.alts[3].name, "Aldo", "a percentage gain follows, no surname kept")
            assert_eq(v.alts[3].gain < math.huge, true, "the filled slot gains a percentage")
            assert_eq(v.alts[3].gain > 0, true, "and still gains")
            gearNs.db = nil
        end)
    end)
end

function tests.AltLineRendersTheList(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local function dbWithAlts(alts)
                local characters = {
                    [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                        { name = "Main", surname = "One", faction = "Alliance" }),
                }
                for i, alt in ipairs(alts) do
                    local key = "Player-6925-0000000" .. string.char(64 + i)
                    alt.guid = key
                    characters[key] = alt
                end
                return { version = 1, characters = characters, settings = {} }
            end
            local function altRec(name, surname)
                return record("Player-6925-0000000A", "HUNTER", 40, nil,
                    { name = name, surname = surname, faction = "Alliance" })
            end

            assert_eq(GearTooltip.AltLine(nil), nil, "no list, no line")
            assert_eq(GearTooltip.AltLine({}), nil, "an empty list, no line")

            -- One entry: the name with the confidence suffix.
            setDB(dbWithAlts({ altRec("Aldo", "Wren") }))
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            local line = GearTooltip.AltLine(v.alts)
            assert_eq(line.text, "Mehlo: upgrade for Aldo Wren (low confidence)",
                "one entry reads plain with its confidence")
            assert_eq(line.r, 0, "upgrade green red")
            assert_eq(line.g, 0.8, "upgrade green green")
            assert_eq(line.b, 0, "upgrade green blue")
            assert_eq(line.detail, v.alts[1].reason, "the detail is the first reason")

            -- Two entries joined with and, no remainder.
            setDB(dbWithAlts({ altRec("Aldo", "Wren"), altRec("Bram", "Stone") }))
            v = GearTooltip.Verdicts("[Cand]", boeLines)
            line = GearTooltip.AltLine(v.alts)
            assert_eq(line.text, "Mehlo: upgrade for Aldo Wren and Bram Stone (low confidence)",
                "two names join with and")

            -- Four entries: the first two shown, the rest counted.
            setDB(dbWithAlts({
                altRec("Aldo", "Wren"), altRec("Bram", "Stone"),
                altRec("Cara", "Vale"), altRec("Dori", "Ash"),
            }))
            v = GearTooltip.Verdicts("[Cand]", boeLines)
            line = GearTooltip.AltLine(v.alts)
            assert_eq(line.text,
                "Mehlo: upgrade for Aldo Wren, Bram Stone and 2 more (low confidence)",
                "the remainder is counted after the first two")
            gearNs.db = nil
        end)
    end)
end

function tests.AltLineRendersAFutureUpgradeAtLevel(ns, assert_eq)
    withWorld(chestSpec({ minLevel = 40 }), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB({ altLevel = 39 }))
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            local line = GearTooltip.AltLine(v.alts)
            assert_eq(line.text, "Mehlo: upgrade for Aldo Wren at level 40",
                "a future upgrade reads with its level and no confidence")
            assert_eq(line.detail, v.alts[1].reason, "the detail is still the first reason")
            gearNs.db = nil
        end)
    end)
end

function tests.UpgradeVerdictAnswersFollowTheOwnerRule(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            -- Own not, alt upgrade: the owner rule gives the item to
            -- Gear, so Market must yield its advice line.
            setDB(upgradeDB())
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "upgrade",
                "an alt's gain wins the item for Gear")
            assert_eq(_G.MehloGear_UpgradeVerdict("[Cand]", boeLines), "upgrade",
                "the global answers the same question")
            assert_eq(GearTooltip.UpgradeVerdict("junk", boeLines), nil,
                "a junk link answers nothing")

            -- Nobody gains: the market advice stays.
            setDB({
                version = 1,
                characters = {
                    [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                        { name = "Main", surname = "One", faction = "Alliance" }),
                },
                settings = {},
            })
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "not",
                "a beaten item is not an upgrade")

            -- The player turned Gear's line off: Gear shows nothing and
            -- answers nothing, so Market behaves as today.
            local db = upgradeDB()
            db.settings.tooltipLine = false
            setDB(db)
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), nil,
                "the Gear setting off answers nil")
            gearNs.db = nil
        end)
    end)
end

function tests.UpgradeVerdictAnswersUpgradeWithoutAnOwnVerdict(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            -- The logged-in record's class is not verified, so its own
            -- verdict is nil; the alt's gain still wins the item.
            local db = upgradeDB()
            db.characters[ME_GUID].class = "UNKNOWN"
            setDB(db)
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "upgrade",
                "an alt's gain needs no own verdict")
            gearNs.db = nil
        end)
    end)
end

function tests.OnItemTooltipAddsTheAltLineAfterTheOwnLine(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            local altLine = GearTooltip.AltLine(v.alts)
            local calls = {}
            _G.GameTooltip = {
                AddLine = function(_, ...)
                    calls[#calls + 1] = { args = { ... } }
                end,
            }
            GearTooltip.OnItemTooltip(_G.GameTooltip, {
                id = 9002, hyperlink = "[Cand]", lines = boeLines,
            })
            assert_eq(#calls, 4, "own line, own detail, alt line, alt detail")
            assert_eq(calls[1].args[1],
                "Mehlo: not an upgrade (" .. v.own.confidence .. " confidence)",
                "the logged-in verdict line comes first, as today")
            assert_eq(calls[2].args[1], v.own.reason, "the own detail follows")
            assert_eq(calls[3].args[1], altLine.text, "the alt line follows the own verdict")
            assert_eq(calls[3].args[2], 0, "the alt line is green")
            assert_eq(calls[3].args[3], 0.8, "the alt line is green")
            assert_eq(calls[4].args[1], altLine.detail, "the alt detail follows")
            assert_eq(calls[4].args[2], 0.6, "the alt detail reads grey")
            assert_eq(calls[4].args[3], 0.6, "the alt detail reads grey")
            assert_eq(calls[4].args[4], 0.6, "the alt detail reads grey")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsAltClassCannotEquipGetsNoEntry(ns, assert_eq)
    -- Mail is usable by hunters only from level 40 per
    -- Weights.ARMOR_BY_CLASS: at 26 with minLevel 20 met, only the
    -- class rule blocks, so the alt gets no entry and Market keeps
    -- its line.
    withWorld(chestSpec({ minLevel = 20 }), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB({ altLevel = 26 }))
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a readable item gives a table")
            assert_eq(v.own.verdict, "not", "the logged-in hunter already beats it")
            assert_eq(type(v.alts), "table", "alts is always a table")
            assert_eq(#v.alts, 0,
                "a hunter too low for mail gets no alt entry")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "not",
                "no alt gain, Market keeps its line")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsUnverifiedAltGetsNoEntry(ns, assert_eq)
    -- Only the logged-in hunter is verified; the mage is not, so even
    -- a cloth chest they could wear earns no alt entry.
    withWorld(chestSpec({ subclassID = 1 }), function()
        F.withUnverified(Gear, "MAGE", function()
            F.withVerified(Gear, "HUNTER", function()
                setDB({
                    version = 1,
                    characters = {
                        [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                            { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                            { name = "Main", surname = "One", faction = "Alliance" }),
                        [ALT_GUID] = record(ALT_GUID, "MAGE", 40, nil,
                            { name = "Aldo", surname = "Wren", faction = "Alliance" }),
                    },
                    settings = {},
                })
                local v = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(type(v), "table", "a readable item gives a table")
                assert_eq(type(v.alts), "table", "alts is always a table")
                assert_eq(#v.alts, 0,
                    "an unverified alt class gets no alt entry")
                gearNs.db = nil
            end)
        end)
    end)
end

function tests.UpgradeVerdictNilWhenLineSettingOff(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local db = upgradeDB()
            db.settings.tooltipLine = false
            setDB(db)
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), nil,
                "the Gear setting off answers nil even though an alt gains")
            gearNs.db = nil
        end)
    end)
end

function tests.VerdictsMoreThanTwoAlts(ns, assert_eq)
    -- Differing worn chest quality gives differing percentage gains:
    -- the closer the worn chest is to the candidate, the smaller the
    -- gain. The swap follows the mace test's pattern, because
    -- withWorld closes over the shared items table.
    local savedItems = items
    local spread = {
        ["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
        ["[WornMid]"] = { stats = { [S.AGI] = 20, [S.STA] = 10, [S.ARMOR] = 150 } },
        ["[WornHi]"] = { stats = { [S.AGI] = 35, [S.STA] = 15, [S.ARMOR] = 220 } },
        ["[WornBetter]"] = { stats = { [S.AGI] = 500, [S.STA] = 100, [S.ARMOR] = 900 } },
        ["[Cand]"] = { stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 } },
    }
    local ok, err = pcall(function()
        items = spread
        withWorld(chestSpec(), function()
            F.withVerified(Gear, "HUNTER", function()
                local function altRec(guid, name, surname, link)
                    local slots
                    if link then
                        slots = { [5] = F.slot(9001, link, "INVTYPE_CHEST") }
                    end
                    return record(guid, "HUNTER", 40, slots,
                        { name = name, surname = surname, faction = "Alliance" })
                end
                setDB({
                    version = 1,
                    characters = {
                        [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                            { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                            { name = "Main", surname = "One", faction = "Alliance" }),
                        ["Player-6925-0000000A"] = altRec("Player-6925-0000000A", "Alpha", "Ash", nil),
                        ["Player-6925-0000000B"] = altRec("Player-6925-0000000B", "Bravo", "Birch", "[Worn]"),
                        ["Player-6925-0000000C"] = altRec("Player-6925-0000000C", "Charlie", "Cedar", "[WornMid]"),
                        ["Player-6925-0000000D"] = altRec("Player-6925-0000000D", "Delta", "Dale", "[WornHi]"),
                    },
                    settings = {},
                })
                local v = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(#v.alts, 4, "every same-server alt with a gain")
                assert_eq(v.alts[1].name, "Alpha Ash", "an empty slot leads")
                assert_eq(v.alts[1].gain, math.huge, "the empty slot gains infinitely")
                assert_eq(v.alts[2].name, "Bravo Birch", "the weakest worn chest follows")
                assert_eq(v.alts[3].name, "Charlie Cedar", "the middle worn chest follows")
                assert_eq(v.alts[4].name, "Delta Dale", "the strongest worn chest is last")
                assert_eq(v.alts[2].gain > v.alts[3].gain, true,
                    "a weaker worn chest means a bigger gain")
                assert_eq(v.alts[3].gain > v.alts[4].gain, true,
                    "the gains differ and sort downward")

                -- Four entries: the first two shown, the rest counted.
                local line = GearTooltip.AltLine(v.alts)
                assert_eq(type(line), "table", "four entries give a line")
                assert_eq(type(line.text), "string", "the line carries text")
                assert_eq(string.find(line.text, "Alpha Ash", 1, true) ~= nil, true,
                    "the largest gain is named")
                assert_eq(string.find(line.text, "Bravo Birch", 1, true) ~= nil, true,
                    "the second largest gain is named")
                assert_eq(string.find(line.text, " and 2 more", 1, true) ~= nil, true,
                    "the remainder is counted after the first two")
                assert_eq(line.detail, v.alts[1].reason,
                    "the detail is the first entry's reason")
                gearNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)

    -- Built by hand: entries without a confidence word read plain, so
    -- the counted remainder closes the line.
    withWorld(chestSpec(), function()
        local handAlts = {
            { name = "Alpha Ash", gain = 40, reason = "alpha reason" },
            { name = "Bravo Birch", gain = 20, reason = "bravo reason" },
            { name = "Charlie Cedar", gain = 10, reason = "charlie reason" },
            { name = "Delta Dale", gain = 5, reason = "delta reason" },
        }
        local line = GearTooltip.AltLine(handAlts)
        assert_eq(type(line), "table", "hand entries give a line")
        assert_eq(string.sub(line.text, -#(" and 2 more")), " and 2 more",
            "the line ends with the counted remainder")
        assert_eq(line.detail, handAlts[1].reason,
            "the detail is the first entry's reason")
    end)
end

function tests.UpgradeVerdictNeverErrorsOnJunk(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            for _, junk in ipairs({ nil, 5, true, {}, "" }) do
                local okLink, answer = pcall(GearTooltip.UpgradeVerdict, junk, boeLines)
                assert_eq(okLink, true, "a junk link never raises")
                assert_eq(answer, nil, "a junk link answers nothing")
            end
            for _, junk in ipairs({ 5, "x", { 5 } }) do
                local okLines, answer = pcall(GearTooltip.UpgradeVerdict, "[Cand]", junk)
                assert_eq(okLines, true, "junk lines never raise")
                assert_eq(answer == nil or answer == "not", true,
                    "junk lines answer without an upgrade")
            end
            gearNs.db = nil
        end)
    end)
end

-- A BoE robe with the combined healing-and-damage Equip line awards
-- the robe to a level 20 alt the logged-in Hunter cannot use yet,
-- naming the alt at its future level.
function tests.VerdictsBoERobeNamesAnAltAtItsFutureLevel(ns, assert_eq)
    local robeSpec = chestSpec({ link = "[Robe]", minLevel = 20,
        classID = 4, subclassID = 1 })
    withWorld(robeSpec, function()
        local saved = {}
        for _, token in ipairs({ "HUNTER", "MAGE" }) do
            local entry = Gear.Weights.CLASSES[token]
            if entry then
                saved[token] = entry.verified
                entry.verified = true
            end
        end

        local me = record(ME_GUID, "HUNTER", 27, {},
            { name = "Mehl", surname = "On", faction = "Alliance",
              spec = 1, specPoints = 17, specLevel = 27 })
        local alt = record(ALT_GUID, "MAGE", 14, {},
            { name = "Mehl", surname = "Os", faction = "Alliance",
              spec = 1, specPoints = 4, specLevel = 14 })
        setDB({
            version = 1,
            characters = { [ME_GUID] = me, [ALT_GUID] = alt },
            settings = {},
        })

        local ok, err = pcall(function()
            local v = GearTooltip.Verdicts("[Robe]", boeLines)
            assert_eq(type(v), "table", "a robe gives a verdicts table")
            assert_eq(#v.alts, 1, "one alt gains with the robe")
            assert_eq(v.alts[1].atLevel, 20,
                "the mage alt needs level 20 for the cloth robe")
            local line = GearTooltip.AltLine(v.alts)
            assert_eq(line.text,
                "Mehlo: upgrade for Mehl Os at level 20",
                "the alt line reads the name, surname and future level")
        end)

        for token, value in pairs(saved) do
            local entry = Gear.Weights.CLASSES[token]
            if entry then
                entry.verified = value
            end
        end
        gearNs.db = nil
        if not ok then
            error(err, 0)
        end
    end)
end

function tests.VerdictsWhitespaceFactionMatchesNobody(ns, assert_eq)
    -- When both the logged-in record and the alt carry a whitespace-only
    -- faction, neither can be the other's neighbour, so no alt entries
    -- appear and the own verdict answers "not".
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            local me = gearNs.db.characters[ME_GUID]
            local alt = gearNs.db.characters[ALT_GUID]
            me.faction = " "
            alt.faction = " "
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a readable item gives a table")
            assert_eq(#v.alts, 0, "whitespace factions match nobody")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "not",
                "a whitespace faction gives no upgrade")
            gearNs.db = nil
        end)
    end)

    -- The logged-in faction is a real faction and the alt's faction is
    -- whitespace: no alt either.
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            local alt = gearNs.db.characters[ALT_GUID]
            alt.faction = " "
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a readable item gives a table")
            assert_eq(#v.alts, 0, "an alt with whitespace faction matches nobody")
            gearNs.db = nil
        end)
    end)
end

-- The logged-in character gets an own upgrade verdict for an item whose
-- minLevel is above the character's level, using the same
-- shallow-copy-and-rejudge logic the altEntries path already uses.
function tests.OwnFutureLevelUpgradeIsNamedWithItsLevel(ns, assert_eq)
    local spec = chestSpec({ minLevel = 50 })
    withWorld(spec, function()
        F.withVerified(Gear, "HUNTER", function()
            local me = record(ME_GUID, "HUNTER", 40, nil,
                { name = "Main", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "a future-level upgrade gives a table")
            assert_eq(type(v.own), "table", "own verdict is present")
            assert_eq(v.own.verdict, "upgrade",
                "future-level item is an upgrade")
            assert_eq(v.own.atLevel, 50,
                "own.atLevel is the item's minLevel")
            local line = GearTooltip.VerdictLine(v.own)
            assert_eq(type(line), "table",
                "an own future-level VerdictLine is a table")
            assert_eq(line.text, "Mehlo: upgrade at level 50",
                "future-level line reads upgrade at level N")
            assert_eq(line.r, 0, "upgrade line is green")
            assert_eq(line.g, 0.8, "upgrade line is green")
            assert_eq(line.b, 0, "upgrade line is green")
            assert_eq(line.detail, nil,
                "a future-level upgrade carries no detail line")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines),
                "upgrade",
                "UpgradeVerdict returns upgrade for a future-level own gain")
            gearNs.db = nil
        end)
    end)
end

function tests.OwnFutureLevelWorseThanWornShowsNothing(ns, assert_eq)
    local spec = chestSpec({ minLevel = 50 })
    withWorld(spec, function()
        F.withVerified(Gear, "HUNTER", function()
            local me = record(ME_GUID, "HUNTER", 40,
                { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                { name = "Main", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            -- The re-judge at level 50 sees the worn better chest and
            -- returns nil, so own is nil and Verdicts returns nil.
            local accepted = (v == nil)
                or (type(v) == "table" and v.own == nil)
            assert_eq(accepted, true,
                "no own verdict for a future-level worse-than-worn item")
            assert_eq(GearTooltip.VerdictLine(nil), nil,
                "VerdictLine(nil) returns nil")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), nil,
                "UpgradeVerdict is nil for a future-level worse item")
            gearNs.db = nil
        end)
    end)
end

function tests.OwnFutureLevelUnusableClassShowsNothing(ns, assert_eq)
    -- Mail chest (class 4, subclass 3) is unusable by MAGE (cloth only).
    local spec = chestSpec({ minLevel = 50 })
    withWorld(spec, function()
        F.withVerified(Gear, "MAGE", function()
            local me = record(ME_GUID, "MAGE", 40, nil,
                { name = "Main", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            local accepted = (v == nil)
                or (type(v) == "table" and v.own == nil)
            assert_eq(accepted, true,
                "no own verdict for a future-level item of an unusable class")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), nil,
                "no upgrade for a future-level item of an unusable class")
            gearNs.db = nil
        end)
    end)
end

function tests.OwnFutureLevelUnverifiedClassShowsNothing(ns, assert_eq)
    local spec = chestSpec({ minLevel = 50 })
    withWorld(spec, function()
        F.withUnverified(Gear, "HUNTER", function()
            local me = record(ME_GUID, "HUNTER", 40, nil,
                { name = "Main", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            local accepted = (v == nil)
                or (type(v) == "table" and v.own == nil)
            assert_eq(accepted, true,
                "no own verdict for a future-level item with unverified class")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), nil,
                "no upgrade for a future-level item with unverified class")
            gearNs.db = nil
        end)
    end)
end

-- Items at or below the character's level keep the existing behaviour:
-- own.atLevel is nil, and VerdictLine carries the confidence word.
function tests.OwnAtOrBelowLevelHasNoAtLevel(ns, assert_eq)
    -- minLevel == level.
    withWorld(chestSpec({ minLevel = 40 }), function()
        F.withVerified(Gear, "HUNTER", function()
            local me = record(ME_GUID, "HUNTER", 40, nil,
                { name = "Main", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "at-level item gives a table")
            assert_eq(v.own.verdict, "upgrade",
                "at-level item is an upgrade")
            assert_eq(v.own.atLevel, nil,
                "at-level own verdict has no atLevel")
            local line = GearTooltip.VerdictLine(v.own)
            assert_eq(line.text, "Mehlo: upgrade (low confidence)",
                "at-level line keeps its confidence word")
            gearNs.db = nil
        end)
    end)

    -- minLevel below level (default 30).
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            local me = record(ME_GUID, "HUNTER", 40, nil,
                { name = "Main", faction = "Alliance" })
            setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "below-level item gives a table")
            assert_eq(v.own.verdict, "upgrade",
                "below-level item is an upgrade")
            assert_eq(v.own.atLevel, nil,
                "below-level own verdict has no atLevel")
            local line = GearTooltip.VerdictLine(v.own)
            assert_eq(line.text, "Mehlo: upgrade (low confidence)",
                "below-level line keeps its confidence word")
            gearNs.db = nil
        end)
    end)
end

-- stale-spec scenario: like the alt path, a shallow copy with level =
-- item.minLevel and specLevel left at the stale value means Gear.Judge
-- sees no valid spec, so nil.  fresh-spec: specLevel is carried forward
-- and a valid upgrade is found.  Both are checked against an identical
-- ALT record on the same server+faction (empty chest) to confirm that
-- the own-future outcome matches the alt entry presence, and that the
-- saved record is never modified.
function tests.OwnFutureLevelStaleSpecFallsBackLikeTheAltPath(ns, assert_eq)
    local scenarios = {
        { name = "stale",  spec = 1, specPoints = 10, specLevel = 30 },
        { name = "fresh",  spec = 1, specPoints = 10, specLevel = 40 },
    }
    for _, sc in ipairs(scenarios) do
        local spec = chestSpec({ minLevel = 50 })
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                local ownFields = {
                    name = "Main", surname = "One", faction = "Alliance",
                    spec = sc.spec, specPoints = sc.specPoints,
                    specLevel = sc.specLevel,
                }
                local ownRec = record(ME_GUID, "HUNTER", 40, nil, ownFields)
                local altFields = {
                    name = "Aldo", surname = "Wren", faction = "Alliance",
                    spec = sc.spec, specPoints = sc.specPoints,
                    specLevel = sc.specLevel,
                }
                local altRec = record(ALT_GUID, "HUNTER", 40, nil, altFields)
                setDB({
                    version = 1,
                    characters = { [ME_GUID] = ownRec, [ALT_GUID] = altRec },
                    settings = {},
                })

                -- Capture the record fields before calling.
                local savedLevel = ownRec.level
                local savedSpecLevel = ownRec.specLevel
                local savedSpecPoints = ownRec.specPoints
                local savedSpec = ownRec.spec

                local v = GearTooltip.Verdicts("[Cand]", boeLines)

                -- Record is not modified.
                assert_eq(ownRec.level, savedLevel,
                    sc.name .. ": record.level unchanged")
                assert_eq(ownRec.specLevel, savedSpecLevel,
                    sc.name .. ": record.specLevel unchanged")
                assert_eq(ownRec.specPoints, savedSpecPoints,
                    sc.name .. ": record.specPoints unchanged")
                assert_eq(ownRec.spec, savedSpec,
                    sc.name .. ": record.spec unchanged")

                -- own-future presence matches alt entry presence.
                local ownPresent = type(v) == "table"
                    and type(v.own) == "table"
                local altCount = type(v) == "table" and #v.alts or 0
                if ownPresent then
                    assert_eq(altCount, 1,
                        sc.name .. ": one alt entry when own-future present")
                else
                    assert_eq(altCount, 0,
                        sc.name .. ": no alt entry when own-future absent")
                end

                gearNs.db = nil
            end)
        end)
    end
end

-- A future-level item whose only red line is the "Requires Level N"
-- requirement is usable despite the red line: the fix in Judge.lua
-- usable() skips the min-level requirement line when
-- record.level >= item.minLevel (true for the re-judge at the item's
-- level).  With an empty chest slot the item beats worn and upgrades.
function tests.OwnFutureLevelRedMinLevelLineStillUpgrades(ns, assert_eq)
    local savedItems = items
    local ok, err = pcall(function()
        items = {}
        for key, value in pairs(savedItems) do
            items[key] = value
        end
        items["[CandRedLevel]"] = {
            stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 },
            red = { string.format(F.strings.ITEM_MIN_LEVEL, 50) },
        }
        local spec = chestSpec({ minLevel = 50, link = "[CandRedLevel]" })
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                local me = record(ME_GUID, "HUNTER", 40, nil,
                    { name = "Main", faction = "Alliance" })
                setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
                local v = GearTooltip.Verdicts("[CandRedLevel]", boeLines)
                assert_eq(type(v), "table",
                    "future-level item with only min-level red gives a table")
                assert_eq(type(v.own), "table", "own verdict is present")
                assert_eq(v.own.verdict, "upgrade",
                    "min-level red line does not block the upgrade")
                assert_eq(v.own.atLevel, 50,
                    "own.atLevel is the item's minLevel")
                assert_eq(GearTooltip.UpgradeVerdict("[CandRedLevel]", boeLines),
                    "upgrade",
                    "UpgradeVerdict returns upgrade for min-level red only")
                gearNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)
end

-- A future-level item with a red line that is not the min-level
-- requirement (e.g. "Requires Blacksmithing (300)") is still unusable
-- even at the re-judged level, so own stays nil and no upgrade.
function tests.OwnFutureLevelOtherRedLineShowsNothing(ns, assert_eq)
    local savedItems = items
    local ok, err = pcall(function()
        items = {}
        for key, value in pairs(savedItems) do
            items[key] = value
        end
        items["[CandRedOther]"] = {
            stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 },
            red = {
                string.format(F.strings.ITEM_MIN_LEVEL, 50),
                "Requires Blacksmithing (300)",
            },
        }
        local spec = chestSpec({ minLevel = 50, link = "[CandRedOther]" })
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                local me = record(ME_GUID, "HUNTER", 40, nil,
                    { name = "Main", faction = "Alliance" })
                setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
                local v = GearTooltip.Verdicts("[CandRedOther]", boeLines)
                local accepted = (v == nil)
                    or (type(v) == "table" and v.own == nil)
                assert_eq(accepted, true,
                    "no own verdict when a non-min-level red line blocks")
                assert_eq(GearTooltip.UpgradeVerdict("[CandRedOther]", boeLines),
                    nil,
                    "UpgradeVerdict is nil when a non-min-level red line blocks")
                gearNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)
end

-- A future-level item whose only red line states a level requirement
-- higher than the character's future level (e.g. requires 60 but the
-- item is usable at 50) is still blocked: the parsed N (60) is above
-- record.level (50), so usable() returns false, and own stays nil.
function tests.OwnFutureLevelRedMinLevelLineAboveTheItemLevelShowsNothing(ns, assert_eq)
    local savedItems = items
    local ok, err = pcall(function()
        items = {}
        for key, value in pairs(savedItems) do
            items[key] = value
        end
        items["[CandRedHigher]"] = {
            stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 },
            red = { string.format(F.strings.ITEM_MIN_LEVEL, 60) },
        }
        local spec = chestSpec({ minLevel = 50, link = "[CandRedHigher]" })
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                local me = record(ME_GUID, "HUNTER", 40, nil,
                    { name = "Main", faction = "Alliance" })
                setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
                local v = GearTooltip.Verdicts("[CandRedHigher]", boeLines)
                local accepted = (v == nil)
                    or (type(v) == "table" and v.own == nil)
                assert_eq(accepted, true,
                    "no own verdict when the parsed level 60 is above the future level 50")
                assert_eq(GearTooltip.UpgradeVerdict("[CandRedHigher]", boeLines),
                    nil,
                    "UpgradeVerdict is nil when the parsed level 60 is above the future level")
                gearNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)
end

-- Item at or below the character's level with a red line that is not the
-- min-level requirement still makes the item unusable: the existing
-- behaviour is unchanged for other red lines.
function tests.OwnCurrentLevelRedLineStaysUnusable(ns, assert_eq)
    local savedItems = items
    local ok, err = pcall(function()
        items = {}
        for key, value in pairs(savedItems) do
            items[key] = value
        end
        items["[CandRedOther]"] = {
            stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 },
            red = { "Requires Blacksmithing (300)" },
        }
        local spec = chestSpec({ link = "[CandRedOther]" })
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                local me = record(ME_GUID, "HUNTER", 40, nil,
                    { name = "Main", faction = "Alliance" })
                setDB({ version = 1, characters = { [ME_GUID] = me }, settings = {} })
                local v = GearTooltip.Verdicts("[CandRedOther]", boeLines)
                assert_eq(type(v), "table",
                    "a current-level item with a red line gives a table")
                assert_eq(type(v.own), "table", "own verdict is present")
                assert_eq(v.own.verdict, "not",
                    "a non-min-level red line still blocks at current level")
                assert_eq(v.own.reason, "You cannot use this item",
                    "the reason is the unusable message from the red line")
                gearNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)
end

-- An alt whose surname is the empty string is named by its first name
-- alone, with no trailing space in the entry or the rendered line.

function tests.AltLineDropsAnEmptySurname(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB({ version = 1, characters = {
                [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                    { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                    { name = "Main", surname = "One", faction = "Alliance" }),
                [ALT_GUID] = record(ALT_GUID, "HUNTER", 40, nil,
                    { name = "Aldo", surname = "", faction = "Alliance" }),
            }, settings = {} })
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(#v.alts, 1, "the empty-surname alt still gains")
            assert_eq(v.alts[1].name, "Aldo", "the alt's name has no trailing space")
            local line = GearTooltip.AltLine(v.alts)
            assert_eq(line.text, "Mehlo: upgrade for Aldo (low confidence)",
                "the rendered line reads the bare first name")
            gearNs.db = nil
        end)
    end)
end

return tests
