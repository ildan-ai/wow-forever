local ns = ...

-- MehloFishing loads into its own namespace, the same way MehloQuests does.
-- Data.lua defines the state machine and helpers; Catches.lua owns the saved
-- catch log and its read models.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local catchesChunk = loadfile("MehloFishing/Catches.lua")
assert(catchesChunk, "cannot load MehloFishing/Catches.lua")
catchesChunk("MehloFishing", fish)
assert(type(fish.Catches) == "table", "Catches.lua did not define ns.Catches")

local Data = fish.Data
local Catches = fish.Catches

-- NextAction: what should the addon do next given the assembled state? The
-- rule order matters: off, in combat, worn pole (cast or loot), missing pole
-- with one carried (equip), nothing at all.
return {
    next_action_none_when_setting_off = function(_, assert_eq)
        local action = Data.NextAction({ settingOn = false, poleWorn = true })
        assert_eq(action, "none")
    end,

    next_action_none_in_combat = function(_, assert_eq)
        assert_eq(Data.NextAction({ settingOn = true, inCombat = true, poleWorn = true }), "none")
        assert_eq(
            Data.NextAction({ settingOn = true, inCombat = true, poleInBags = 6256 }),
            "none"
        )
    end,

    next_action_equip_when_pole_in_bags = function(_, assert_eq)
        local action = Data.NextAction({ settingOn = true, poleWorn = false, poleInBags = 6256 })
        assert_eq(action, "equip")
    end,

    next_action_none_without_a_pole = function(_, assert_eq)
        local action = Data.NextAction({ settingOn = true, poleWorn = false, poleInBags = nil })
        assert_eq(action, "none")
    end,

    next_action_cast_with_pole_worn = function(_, assert_eq)
        local action = Data.NextAction({ settingOn = true, poleWorn = true })
        assert_eq(action, "cast")
    end,

    next_action_loot_when_bobber_out = function(_, assert_eq)
        -- A channel alone is not enough; the bobber must be the interact target.
        assert_eq(
            Data.NextAction({ settingOn = true, poleWorn = true, channeling = true, bobberTargeted = true }),
            "loot"
        )
        -- bobberTargeted nil counts as targeted by this implementation.
        assert_eq(
            Data.NextAction({ settingOn = true, poleWorn = true, channeling = true, bobberTargeted = nil }),
            "loot"
        )
    end,

    next_action_waits_when_target_is_not_the_bobber = function(_, assert_eq)
        assert_eq(
            Data.NextAction({ settingOn = true, poleWorn = true, channeling = true, bobberTargeted = false }),
            "wait"
        )
    end,

    -- FindPole: walk POLE_ORDER from newest to oldest, first positive count wins.
    find_pole_prefers_best = function(_, assert_eq)
        assert_eq(Data.FindPole({ [6256] = 1, [6365] = 1 }), 6365)
        assert_eq(Data.FindPole({ [19970] = 1, [6256] = 1 }), 19970)
        assert_eq(Data.FindPole({}), nil)
        assert_eq(Data.FindPole({ [6256] = 0 }), nil)
        assert_eq(Data.FindPole(nil), nil)
    end,

    -- FindLure: best known name wins; a lure with no cached name is skipped so
    -- the client never applies a wrong bonus.
    find_lure_best_with_known_name = function(_, assert_eq)
        local id, count, name = Data.FindLure(
            { [6529] = 3, [6530] = 5 },
            function(itemID) return "Name" .. itemID end
        )
        assert_eq(id, 6530)
        assert_eq(count, 5)
        assert_eq(name, "Name6530")
    end,

    find_lure_skips_unknown_name = function(_, assert_eq)
        local id, count, name = Data.FindLure(
            { [6533] = 1, [6529] = 2 },
            function(itemID)
                if itemID == 6533 then
                    return nil
                end
                return "Shiny Bauble"
            end
        )
        assert_eq(id, 6529)
        assert_eq(count, 2)
        assert_eq(name, "Shiny Bauble")
    end,

    find_lure_none = function(_, assert_eq)
        local id, count, name = Data.FindLure({ [6256] = 1 }, function() return "x" end)
        assert_eq(id, nil)
        assert_eq(count, nil)
        assert_eq(name, nil)
    end,

    -- ItemIDFromLink: pull the number out of an item link string.
    item_id_from_link = function(_, assert_eq)
        assert_eq(Data.ItemIDFromLink("|cff1eff00|Hitem:6256::::::::20:::::|h[Fishing Pole]|h|r"), 6256)
        assert_eq(Data.ItemIDFromLink("not a link"), nil)
        assert_eq(Data.ItemIDFromLink(nil), nil)
    end,

    -- DesiredCVars: which cvars to set while the pole is worn. Empty when the
    -- pole is off; soft target when oneKey is on; volume trio when splash is on.
    desired_cvars_empty_when_pole_off = function(_, assert_eq)
        local t = Data.DesiredCVars({ oneKey = true, splash = true }, false)
        assert_eq(next(t), nil)
    end,

    desired_cvars_all_on = function(_, assert_eq)
        local t = Data.DesiredCVars({ oneKey = true, splash = true }, true, true)
        assert_eq(t.SoftTargetInteract, "3")
        assert_eq(t.Sound_SFXVolume, "1")
        assert_eq(t.Sound_MusicVolume, "0")
        assert_eq(t.Sound_AmbienceVolume, "0")
    end,

    desired_cvars_splash_off = function(_, assert_eq)
        local t = Data.DesiredCVars({ oneKey = true, splash = false }, true, true)
        assert_eq(t.SoftTargetInteract, "3")
        assert_eq(t.Sound_SFXVolume, nil)
    end,

    -- Without a bobber out (channeling false) the soft target cvar is not
    -- wanted; the splash volume still follows the setting.
    desired_cvars_no_soft_target_without_a_bobber = function(_, assert_eq)
        local t = Data.DesiredCVars({ oneKey = true, splash = true }, true, false)
        assert_eq(t.SoftTargetInteract, nil)
        assert_eq(t.Sound_SFXVolume, "1")
    end,

    desired_cvars_one_key_off = function(_, assert_eq)
        local t = Data.DesiredCVars({ oneKey = false, splash = true }, true)
        assert_eq(t.SoftTargetInteract, nil)
        assert_eq(t.Sound_SFXVolume, "1")
    end,

    -- Each copy stands alone: mutating the returned table must never touch the
    -- constant tables inside Data.SOFT_TARGET / Data.SPLASH.
    desired_cvars_returns_copy = function(_, assert_eq)
        local first = Data.DesiredCVars({ oneKey = true, splash = true }, true, true)
        first.SoftTargetInteract = "9"
        local second = Data.DesiredCVars({ oneKey = true, splash = true }, true, true)
        assert_eq(second.SoftTargetInteract, "3")
        assert_eq(Data.SOFT_TARGET.SoftTargetInteract, "3")
    end,

    -- SnapshotCVars keeps only strings: numbers and nil are dropped.
    snapshot_cvars_keeps_strings_only = function(_, assert_eq)
        local names = { "A", "B", "C" }
        local snapshot = Data.SnapshotCVars(function(name)
            if name == "A" then
                return "1"
            elseif name == "B" then
                return 2
            end
            return nil
        end, names)
        assert_eq(snapshot.A, "1")
        assert_eq(snapshot.B, nil)
        assert_eq(snapshot.C, nil)
    end,

    -- EnsureDB: fill in defaults without dropping choices the player made.
    ensure_db_defaults = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        assert_eq(db.version, 1)
        assert_eq(db.settings.oneKey, true)
        assert_eq(db.settings.doubleClick, true)
        assert_eq(db.settings.splash, true)
        assert_eq(db.settings.showBar, true)
        assert_eq(type(db.characters), "table")
        assert_eq(type(db.catches), "table")
        assert_eq(db.restore, nil)
        assert_eq(db.windowPoint, nil)
    end,

    ensure_db_keeps_player_choices = function(_, assert_eq)
        local db = Data.EnsureDB({
            settings = { splash = false, oneKey = "yes" },
            restore = { SoftTargetInteract = "1" },
        })
        -- A non-boolean choice ("yes") is replaced by the default.
        assert_eq(db.settings.splash, false)
        assert_eq(db.settings.oneKey, true)
        -- Valid extra data survives.
        assert_eq(db.restore.SoftTargetInteract, "1")
    end,

    -- EnsureDB keeps sessions only as a table and installed only as a number;
    -- bad types are reset or dropped so a corrupt save cannot poison lookups.
    ensuredb_keeps_sessions_and_installed = function(_, assert_eq)
        local kept = Data.EnsureDB({ sessions = { G1 = { Durotar = 4 } }, installed = 7 })
        assert_eq(type(kept.sessions), "table")
        assert_eq(kept.sessions.G1.Durotar, 4)
        assert_eq(kept.installed, 7)

        local resetSessions = Data.EnsureDB({ sessions = "nope" })
        assert_eq(type(resetSessions.sessions), "table")

        local missingSessions = Data.EnsureDB(nil)
        assert_eq(type(missingSessions.sessions), "table")

        local droppedInstalled = Data.EnsureDB({ installed = "old" })
        assert_eq(droppedInstalled.installed, nil)

        local freshInstalled = Data.EnsureDB(nil)
        assert_eq(freshInstalled.installed, nil)
    end,

    -- CountSession: raises the counter for guid+zone, rejects anything else
    -- without touching the database.
    count_session_raises_and_rejects = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        assert_eq(Catches.CountSession(db, "G1", "Durotar"), true)
        assert_eq(db.sessions.G1.Durotar, 1)
        assert_eq(Catches.CountSession(db, "G1", "Durotar"), true)
        assert_eq(db.sessions.G1.Durotar, 2)
        assert_eq(Catches.CountSession(db, "G2", "Durotar"), true)
        assert_eq(db.sessions.G2.Durotar, 1)

        -- Rejections leave the saved numbers alone.
        assert_eq(Catches.CountSession(nil, "G1", "Durotar"), false)
        assert_eq(Catches.CountSession({}, "G1", "Durotar"), false)
        assert_eq(Catches.CountSession(db, "", "Durotar"), false)
        assert_eq(Catches.CountSession(db, "G1", ""), false)
        assert_eq(Catches.CountSession(db, 5, "Durotar"), false)
        assert_eq(Catches.CountSession(db, "G1", 5), false)
        assert_eq(db.sessions.G1.Durotar, 2)
    end,

    -- EnsureDB keeps windowSize only when it is a table, same as windowPoint.
    ensure_db_window_size_must_be_a_table = function(_, assert_eq)
        local kept = Data.EnsureDB({ windowSize = { width = 400, height = 360 } })
        assert_eq(type(kept.windowSize), "table")
        assert_eq(kept.windowSize.width, 400)
        local dropped = Data.EnsureDB({ windowSize = 500 })
        assert_eq(dropped.windowSize, nil)
        local missing = Data.EnsureDB(nil)
        assert_eq(missing.windowSize, nil)
    end,

    -- ParseLoot: fishing catches only, every api call type-checked first.
    parse_loot_reads_item_slots = function(_, assert_eq)
        local api = {
            IsFishingLoot = function() return true end,
            GetNumLootItems = function() return 3 end,
            LootSlotHasItem = function(index)
                return index == 1 or index == 3
            end,
            GetLootSlotLink = function(index)
                if index == 1 then
                    return "|Hitem:6291::::|h[x]|h"
                elseif index == 3 then
                    return "|Hitem:6303::::|h[y]|h"
                end
                return nil
            end,
            GetLootSlotInfo = function(index)
                if index == 1 then
                    return "icon", "name", 4
                elseif index == 3 then
                    return "icon", "name", 1
                end
                return nil, nil, 0
            end,
        }
        local list = Data.ParseLoot(api)
        assert_eq(#list, 2)
        assert_eq(list[1].itemID, 6291)
        assert_eq(list[1].count, 4)
        assert_eq(list[2].itemID, 6303)
        assert_eq(list[2].count, 1)
    end,

    parse_loot_ignores_non_fishing_loot = function(_, assert_eq)
        local list = Data.ParseLoot({ IsFishingLoot = function() return false end })
        assert_eq(#list, 0)
    end,

    -- Every entry point copes with a missing API instead of erroring.
    parse_loot_survives_missing_api = function(_, assert_eq)
        local partial = Data.ParseLoot({ IsFishingLoot = function() return true end })
        assert_eq(#partial, 0)
        local noneAtAll = Data.ParseLoot(nil)
        assert_eq(#noneAtAll, 0)
    end,

    -- MoneyText: client formatter when it exists, fallback otherwise. Zero and
    -- non-numbers give nothing back.
    money_text_fallback = function(_, assert_eq)
        local saved = _G.GetMoneyString
        _G.GetMoneyString = nil
        assert_eq(Data.MoneyText(107), "1s 7c")
        assert_eq(Data.MoneyText(92), "92c")
        assert_eq(Data.MoneyText(1284), "12s 84c")
        assert_eq(Data.MoneyText(10003), "1g 0s 3c")
        assert_eq(Data.MoneyText(500), "5s")
        assert_eq(Data.MoneyText(0), nil)
        assert_eq(Data.MoneyText("x"), nil)
        _G.GetMoneyString = saved
    end,

    money_text_uses_client_string = function(_, assert_eq)
        local saved = _G.GetMoneyString
        _G.GetMoneyString = function(c, t)
            return "client:" .. c .. ":" .. tostring(t)
        end
        assert_eq(Data.MoneyText(107), "client:107:true")
        _G.GetMoneyString = saved
    end,

    -- AgeText: words for how long ago something was seen.
    age_text = function(_, assert_eq)
        assert_eq(Data.AgeText(1000, 990), "just now")
        assert_eq(Data.AgeText(1000, 1000 - 120), "2m ago")
        assert_eq(Data.AgeText(10000, 10000 - 7300), "2h ago")
        assert_eq(Data.AgeText(1000000, 1000000 - 90000), "1d ago")
        -- Future seen times clamp to just now.
        assert_eq(Data.AgeText(5, 10), "just now")
        assert_eq(Data.AgeText("a", 1), nil)
    end,

    display_name = function(_, assert_eq)
        assert_eq(Data.DisplayName({ name = "Mehl", surname = "Oc" }), "Mehl Oc")
        assert_eq(Data.DisplayName({ name = "Mehl" }), "Mehl")
        assert_eq(Data.DisplayName(nil), "Unknown")
    end,

    -- Record: add one catch, grow existing ones. Bad input is rejected whole.
    record_creates_and_adds = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        local ok = Catches.Record(db, "G1", "Orgrimmar", 6291, 2, 100)
        assert_eq(ok, true)
        local entry = db.catches.G1.Orgrimmar[6291]
        assert_eq(entry.count, 2)
        assert_eq(entry.first, 100)
        assert_eq(entry.last, 100)

        local again = Catches.Record(db, "G1", "Orgrimmar", 6291, 3, 200)
        assert_eq(again, true)
        assert_eq(db.catches.G1.Orgrimmar[6291].count, 5)
        assert_eq(db.catches.G1.Orgrimmar[6291].first, 100)
        assert_eq(db.catches.G1.Orgrimmar[6291].last, 200)
    end,

    record_rejects_bad_input = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        assert_eq(Catches.Record(db, "", "Z", 1, 1, 1), false)
        assert_eq(Catches.Record(db, "G", "", 1, 1, 1), false)
        assert_eq(Catches.Record(db, "G", "Z", 0, 1, 1), false)
        assert_eq(Catches.Record(db, "G", "Z", 1.5, 1, 1), false)
        assert_eq(Catches.Record(db, "G", "Z", 1, 0, 1), false)
        assert_eq(Catches.Record(db, "G", "Z", 1, 1.5, 1), false)
        assert_eq(Catches.Record(db, "G", "Z", 1, 1, "x"), false)
        -- No database at all.
        assert_eq(Catches.Record(nil, "G", "Z", 1, 1, 1), false)
        assert_eq(next(db.catches), nil)
    end,

    -- Zones: one summary per zone, sorted by zone name, rows sorted by count
    -- desc with ties broken by item id asc. Totals count priced rows only.
    zones_sorted_priced_and_totaled = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 12, 900)
        Catches.Record(db, "G1", "Orgrimmar", 6303, 7, 800)
        Catches.Record(db, "G1", "Orgrimmar", 6308, 3, 700)
        Catches.Record(db, "G1", "Durotar", 6291, 1, 600)

        local priceFn = function(itemID)
            if itemID == 6291 then
                return { unit = 107, seen = 900 }
            elseif itemID == 6303 then
                return { unit = 92, seen = 800 }
            end
            return nil
        end

        local zones = Catches.Zones(db, "G1", priceFn, 1000)
        assert_eq(#zones, 2)
        assert_eq(zones[1].zone, "Durotar")
        assert_eq(zones[2].zone, "Orgrimmar")

        local org = zones[2]
        assert_eq(org.fish, 22)
        -- 12*107 + 7*92 = 1284 + 644 = 1928
        assert_eq(org.total, 1928)
        -- Oldest seen among priced rows only: 6303 at 800 beats 6291 at 900.
        assert_eq(org.oldestSeen, 800)
        -- Rows ordered by count desc: 12, 7, 3.
        assert_eq(org.rows[1].itemID, 6291)
        assert_eq(org.rows[2].itemID, 6303)
        assert_eq(org.rows[3].itemID, 6308)
        -- Unpriced row has no unit or total, but still counts toward fish.
        assert_eq(org.rows[3].unit, nil)
        assert_eq(org.rows[3].total, nil)
    end,

    zones_unpriced_has_no_total = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 12, 900)
        Catches.Record(db, "G1", "Orgrimmar", 6303, 7, 800)
        Catches.Record(db, "G1", "Durotar", 6291, 1, 600)

        local zones = Catches.Zones(db, "G1", function() return nil end, 1000)
        for _, zone in ipairs(zones) do
            assert_eq(zone.total, nil)
            assert_eq(zone.oldestSeen, nil)
            assert_eq(zone.fish > 0, true)
        end
    end,

    zones_tie_breaks_by_item_id = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Z", 9, 2, 100)
        Catches.Record(db, "G1", "Z", 5, 2, 100)
        local zones = Catches.Zones(db, "G1", nil, 1000)
        assert_eq(#zones, 1)
        -- Equal counts: lower item id comes first.
        assert_eq(zones[1].rows[1].itemID, 5)
        assert_eq(zones[1].rows[2].itemID, 9)
    end,

    zones_survives_price_error = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Z", 6291, 1, 100)
        local zones = Catches.Zones(db, "G1", function()
            error("boom")
        end, 1000)
        assert_eq(#zones, 1)
        assert_eq(zones[1].rows[1].unit, nil)
    end,

    zones_empty_for_unknown_character = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        local result = Catches.Zones(db, "nobody", nil, 1)
        assert_eq(#result, 0)
    end,

    -- Lifetime: catches of every zone fold into one row per item, counts and
    -- last summed across zones, rows sorted by count desc then itemID asc.
    lifetime_sums_items_across_zones = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 3, 100)
        Catches.Record(db, "G1", "Orgrimmar", 6303, 5, 200)
        Catches.Record(db, "G1", "Durotar", 6291, 2, 300)

        local life = Catches.Lifetime(db, "G1", nil)
        assert_eq(life.fish, 10)
        assert_eq(#life.rows, 2)
        -- Counts summed: 6291 three plus two beats 6303 with five.
        assert_eq(life.rows[1].itemID, 6291)
        assert_eq(life.rows[1].count, 5)
        assert_eq(life.rows[1].last, 300)
        assert_eq(life.rows[2].itemID, 6303)
        assert_eq(life.rows[2].count, 5)
        assert_eq(life.rows[2].last, 200)
        -- Zones fold too: Orgrimmar has more fish than Durotar.
        assert_eq(#life.zones, 2)
        assert_eq(life.zones[1].zone, "Orgrimmar")
        assert_eq(life.zones[1].fish, 8)
        assert_eq(life.zones[2].zone, "Durotar")
        assert_eq(life.zones[2].fish, 2)
        -- Corrupt entries are skipped like in Zones.
        db.catches.G1.Orgrimmar[7] = { count = "x" }
        assert_eq(Catches.Lifetime(db, "G1", nil).fish, 10)
    end,

    -- Lifetime prices through priceFn exactly like Zones does: worth sums only
    -- priced rows, unpriced counts the rest, oldestSeen is the earliest seen
    -- among priced rows. A broken price result never breaks the fold.
    lifetime_prices_and_unpriced = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 4, 100)
        Catches.Record(db, "G1", "Orgrimmar", 6303, 2, 50)
        Catches.Record(db, "G1", "Durotar", 6308, 3, 400)

        local life = Catches.Lifetime(db, "G1", function(itemID)
            if itemID == 6291 then
                return { unit = 107, seen = 900 }
            elseif itemID == 6303 then
                error("boom")
            end
            return nil
        end)

        -- Only 6291 is priced: 4 * 107 = 428; the others have no price.
        assert_eq(life.worth, 428)
        assert_eq(life.unpriced, 2)
        assert_eq(life.oldestSeen, 900)
        -- Rows carry the same numbers.
        assert_eq(life.rows[1].total, 428)
        assert_eq(life.rows[2].unit, nil)
        assert_eq(life.rows[2].total, nil)
        assert_eq(life.rows[3].unit, nil)
        assert_eq(life.rows[3].total, nil)

        -- Nothing priced at all: worth stays nil and every row is unpriced.
        local none = Catches.Lifetime(db, "G1", function() return nil end)
        assert_eq(none.worth, nil)
        assert_eq(none.unpriced, 3)
        assert_eq(none.oldestSeen, nil)
    end,

    -- Lifetime reads sessions from db.sessions: a zone recorded there shows
    -- its number, an old save without one shows nil rather than a made-up
    -- count.
    lifetime_zone_sessions_nil_for_old_data = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 1, 100)
        Catches.Record(db, "G1", "Durotar", 6291, 1, 100)

        -- Old save: nothing was ever counted, both zones show nil.
        local old = Catches.Lifetime(db, "G1", nil)
        assert_eq(old.zones[1].sessions, nil)
        assert_eq(old.zones[2].sessions, nil)

        -- Counted going forward: recorded zones show the number.
        assert_eq(Catches.CountSession(db, "G1", "Durotar"), true)
        assert_eq(Catches.CountSession(db, "G1", "Durotar"), true)
        local fresh = Catches.Lifetime(db, "G1", nil)
        -- Durotar has the session record; Orgrimmar still has none.
        local durotar, orgrimmar = fresh.zones[1], fresh.zones[2]
        assert_eq(durotar.zone ~= "Durotar", false)
        assert_eq(durotar.sessions, 2)
        local other = durotar.zone == "Durotar" and orgrimmar or durotar
        assert_eq(other.sessions, nil)

        -- A corrupt entry under 1 never becomes a fake session count.
        db.sessions.G1["Bad Zone"] = "nope"
        Catches.Record(db, "G1", "Bad Zone", 6291, 1, 100)
        local badZone = Catches.Lifetime(db, "G1", nil)
        for _, zone in ipairs(badZone.zones) do
            if zone.zone == "Bad Zone" then
                assert_eq(zone.sessions, nil)
            end
        end
    end,

    -- Lifetime with no database, no catches or a broken shape returns the
    -- empty summary instead of failing.
    lifetime_empty_shapes = function(_, assert_eq)
        local empty = Catches.Lifetime(nil, "G1", nil)
        assert_eq(empty.fish, 0)
        assert_eq(empty.unpriced, 0)
        assert_eq(#empty.rows, 0)
        assert_eq(#empty.zones, 0)

        local unknown = Catches.Lifetime(Data.EnsureDB(nil), "nobody", nil)
        assert_eq(unknown.fish, 0)
        assert_eq(#unknown.rows, 0)
        assert_eq(#unknown.zones, 0)

        local broken = Catches.Lifetime({ catches = "not a table" }, "G1", nil)
        assert_eq(broken.fish, 0)
        assert_eq(#broken.rows, 0)
        assert_eq(#broken.zones, 0)
    end,

    -- Copy: hand out a fresh table the caller may mutate freely.
    copy_is_independent = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 2, 100)
        local c = Catches.Copy(db, "G1")
        c.Orgrimmar[6291].count = 999
        c.Orgrimmar.extra = 1
        assert_eq(db.catches.G1.Orgrimmar[6291].count, 2)
        assert_eq(db.catches.G1.Orgrimmar.extra, nil)

        local nobody = Catches.Copy(db, "nobody")
        assert_eq(next(nobody), nil)
    end,

    -- SetCharacter: store identity fields; optional fields only when usable.
    set_character_stores_optional_fields = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.SetCharacter(db, "G1", "Mehl", "Oc", 20, "WARRIOR")
        local rec = db.characters["G1"]
        assert_eq(rec.name, "Mehl")
        assert_eq(rec.surname, "Oc")
        assert_eq(rec.level, 20)
        assert_eq(rec.class, "WARRIOR")

        Catches.SetCharacter(db, "G2", "Zed", "", nil, nil)
        local rec2 = db.characters["G2"]
        assert_eq(rec2.name, "Zed")
        assert_eq(rec2.surname, nil)
        assert_eq(rec2.level, nil)

        -- Bad guid: stores nothing.
        Catches.SetCharacter(db, 5, "X")
        assert_eq(db.characters["5"], nil)
        assert_eq(type(db.characters["5"]), "nil")
    end,

    -- EffectiveSkill: rank plus modifier, with pole and lure pieces shown
    -- only while they add up to the game's own total.
    effective_skill_without_a_lure = function(_, assert_eq)
        local total, pole, lure = Data.EffectiveSkill(34, 0, 6256, nil)
        assert_eq(total, 34)
        assert_eq(pole, 0)
        assert_eq(lure, 0)
    end,

    effective_skill_with_a_lure = function(_, assert_eq)
        local total, pole, lure = Data.EffectiveSkill(34, 25, 6256, 6529)
        assert_eq(total, 59)
        assert_eq(pole, 0)
        assert_eq(lure, 25)
    end,

    effective_skill_pole_and_lure = function(_, assert_eq)
        local total, pole, lure = Data.EffectiveSkill(34, 30, 6365, 6529)
        assert_eq(total, 64)
        assert_eq(pole, 5)
        assert_eq(lure, 25)
    end,

    effective_skill_with_the_arcanite_pole = function(_, assert_eq)
        local total, pole, lure = Data.EffectiveSkill(34, 35, 19970, nil)
        assert_eq(total, 69)
        assert_eq(pole, 35)
        assert_eq(lure, 0)
    end,

    effective_skill_mismatch_keeps_only_the_total = function(_, assert_eq)
        local total, pole, lure = Data.EffectiveSkill(34, 40, 6256, 6529)
        assert_eq(total, 74)
        assert_eq(pole, nil)
        assert_eq(lure, nil)

        total, pole, lure = Data.EffectiveSkill(34, 5, 999, nil)
        assert_eq(total, 39)
        assert_eq(pole, nil)
        assert_eq(lure, nil)

        total, pole, lure = Data.EffectiveSkill(34, 25, 6256, 1)
        assert_eq(total, 59)
        assert_eq(pole, nil)
        assert_eq(lure, nil)
    end,

    effective_skill_missing_modifier = function(_, assert_eq)
        assert_eq(Data.EffectiveSkill(34, nil, 6256, nil), nil)
        assert_eq(Data.EffectiveSkill(nil, 5, 6256, nil), nil)
        local nan = 0 / 0
        assert_eq(Data.EffectiveSkill(nan, 5, 6256, nil), nil)
        assert_eq(Data.EffectiveSkill(34, nan, 6256, nil), nil)
    end,

    -- The bonus tables stay consistent with the order lists above them.
    pole_and_lure_bonus_lookups = function(_, assert_eq)
        assert_eq(Data.PoleBonus(19970), 35)
        assert_eq(Data.PoleBonus(1), nil)
        assert_eq(Data.PoleBonus("x"), nil)
        assert_eq(Data.LureBonus(6533), 100)
        assert_eq(Data.LureBonus(1), nil)
        for _, id in ipairs(Data.POLE_ORDER) do
            assert_eq(type(Data.POLE_BONUS[id]), "number")
        end
        for enchant, lureID in pairs(Data.LURE_BY_ENCHANT) do
            assert_eq(Data.LURE_IDS[lureID], true)
        end
    end,

    -- 265 was seen in game on a plain Fishing Pole with a +75 modifier, so it
    -- is Bright Baubles (item 6532, bonus 75); 266 (item 6533, bonus 100) is
    -- inferred from that and not yet seen in game.
    lure_enchant_265_is_bright_baubles_plus_75 = function(_, assert_eq)
        assert_eq(Data.LURE_BY_ENCHANT[265], 6532)
        assert_eq(Data.LureBonus(Data.LURE_BY_ENCHANT[265]), 75)
        assert_eq(Data.LURE_BY_ENCHANT[266], 6533)
        assert_eq(Data.LureBonus(Data.LURE_BY_ENCHANT[266]), 100)
    end,

    -- A call with no last name must not erase the saved one while the
    -- first name is unchanged; only a renamed character loses the surname.
    -- The first call of every case is ("Mehl", "Oa") for the same guid.
    set_character_keeps_surname_when_nil = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.SetCharacter(db, "G1", "Mehl", "Oa", 20, "MAGE")
        assert_eq(db.characters["G1"].surname, "Oa", "surname stored first")
        Catches.SetCharacter(db, "G1", "Mehl", nil, 20, "MAGE")
        assert_eq(db.characters["G1"].surname, "Oa", "a nil surname keeps the saved one")
    end,

    set_character_keeps_surname_when_empty = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.SetCharacter(db, "G1", "Mehl", "Oa", 20, "MAGE")
        assert_eq(db.characters["G1"].surname, "Oa", "surname stored first")
        Catches.SetCharacter(db, "G1", "Mehl", "", 20, "MAGE")
        assert_eq(db.characters["G1"].surname, "Oa", "an empty surname keeps the saved one")
    end,

    set_character_replaces_surname = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.SetCharacter(db, "G1", "Mehl", "Oa", 20, "MAGE")
        Catches.SetCharacter(db, "G1", "Mehl", "Om", 20, "MAGE")
        assert_eq(db.characters["G1"].surname, "Om", "a non-empty surname replaces the old one")
    end,

    set_character_rename_drops_surname = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.SetCharacter(db, "G1", "Mehl", "Oa", 20, "MAGE")
        Catches.SetCharacter(db, "G1", "Ash", nil, 20, "MAGE")
        assert_eq(db.characters["G1"].name, "Ash", "the renamed first name is stored")
        assert_eq(db.characters["G1"].surname, nil, "a renamed character loses the surname")

        Catches.SetCharacter(db, "G2", "Mehl", "Oa", 20, "MAGE")
        Catches.SetCharacter(db, "G2", "Ash", "", 20, "MAGE")
        assert_eq(db.characters["G2"].surname, nil, "a renamed character with an empty surname too")
    end,

    set_character_other_guid_does_not_inherit_surname = function(_, assert_eq)
        local db = Data.EnsureDB(nil)
        Catches.SetCharacter(db, "G1", "Mehl", "Oa", 20, "MAGE")
        Catches.SetCharacter(db, "G2", "Mehl", nil, 20, "MAGE")
        assert_eq(db.characters["G1"].surname, "Oa", "the first guid keeps its surname")
        assert_eq(db.characters["G2"].surname, nil, "the other guid gets none of it")
    end,
}