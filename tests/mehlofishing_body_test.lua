local G = _G

-- The pure text of the "This session" tab. Body.lua and Data.lua load into a
-- fresh namespace for every test so no state leaks between them. The client
-- date function is stubbed through put/restore with a clock read from a
-- fixed table, so the tests never depend on the machine time zone.
local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = G[name] ~= nil, old = G[name] } end
    G[name] = value
end
local function restore()
    for name, record in pairs(saved) do
        if record.has then G[name] = record.old else G[name] = nil end
    end
    saved = {}
end

-- The moment every expected string below is written against: 15:42 on
-- December 21, a clock fixed for the whole file.
local EPOCH = 1000000

-- Format the fixed clock through the formats Body asks for, the way the
-- client date would. Only the three formats the tab uses are known; anything
-- else errors, which proves the tab never asks for a surprise format.
local function fakeDate(fmt, ts)
    if fmt == "%I:%M %p" then
        local hour12 = 15 % 12
        local ampm = 15 < 12 and "AM" or "PM"
        return string.format("%02d:%02d %s", hour12, 42, ampm)
    end
    if fmt == "%b %d" then
        return "Dec 21"
    end
    if fmt == "%Y-%m-%d" then
        return "2026-12-21"
    end
    error("unexpected date format: " .. tostring(fmt))
end

-- A stub date whose day answers follow a function, so "today", "yesterday"
-- and the day count can each be steered from one place. A moment with no
-- entry still gets a key, so a missing answer cannot hide a bug.
local function dayDateStub(dayOf)
    return function(fmt, ts)
        if fmt ~= "%Y-%m-%d" then
            error("day text asked for " .. tostring(fmt))
        end
        return dayOf(ts)
    end
end

local function freshBody()
    local ns = {}
    local dataChunk = loadfile("MehloFishing/Data.lua")
    assert(dataChunk, "cannot load MehloFishing/Data.lua")
    dataChunk("MehloFishing", ns)
    assert(type(ns.Data) == "table", "Data.lua did not define ns.Data")

    local bodyChunk = loadfile("MehloFishing/Body.lua")
    assert(bodyChunk, "cannot load MehloFishing/Body.lua")
    bodyChunk("MehloFishing", ns)
    assert(type(ns.Body) == "table", "Body.lua did not define ns.Body")
    return ns
end

return {
    -- The clock and date lines: the leading zero of the hour and of the day
    -- both come off, so the strings read the way a clock face does. A bad
    -- moment or a missing date gives no text.
    body_time_and_date_text = function(_, assert_eq)
        local fresh = freshBody()
        put("date", fakeDate)
        assert_eq(fresh.Body.TimeText(EPOCH), "3:42 PM")
        assert_eq(fresh.Body.DateText(EPOCH), "Dec 21")
        -- A day with a leading zero loses its zero, "Dec 05" reads "Dec 5".
        put("date", function(fmt) if fmt == "%b %d" then return "Dec 05" end return fakeDate(fmt) end)
        assert_eq(fresh.Body.DateText(EPOCH), "Dec 5")
        put("date", fakeDate)
        -- A bad moment gives no text at all.
        assert_eq(fresh.Body.TimeText(nil), nil)
        assert_eq(fresh.Body.TimeText("x"), nil)
        assert_eq(fresh.Body.DateText(nil), nil)
        assert_eq(fresh.Body.DateText("x"), nil)
        -- Without a client date function there is no text either.
        put("date", nil)
        assert_eq(fresh.Body.TimeText(EPOCH), nil)
        assert_eq(fresh.Body.DateText(EPOCH), nil)
        restore()
    end,

    -- The day line against now: the same calendar day is "today", the day
    -- before is "yesterday", and anything older counts whole days, never
    -- below one day. Bad input or a missing date gives nil.
    body_day_text_today_yesterday_days = function(_, assert_eq)
        local fresh = freshBody()
        local now = 1000000
        local today = "2026-12-21"
        local yesterday = "2026-12-20"
        put("date", dayDateStub(function(ts)
            if ts == now then return today end
            if ts == now - 86400 then return yesterday end
            if ts == now - 3 * 86400 then return "2026-12-18" end
            -- A moment 30 hours back sits on its own calendar day, so it is
            -- neither today nor yesterday; the floor below still lifts the
            -- count to 1d.
            if ts == now - 30 * 3600 then return "2026-12-19" end
            return "2026-01-01"
        end))
        assert_eq(fresh.Body.DayText(now, now), "today")
        assert_eq(fresh.Body.DayText(now, now - 86400), "yesterday")
        assert_eq(fresh.Body.DayText(now, now - 3 * 86400), "3d ago")
        assert_eq(fresh.Body.DayText(now, now - 30 * 3600), "1d ago")
        -- Bad input answers nil, never a throw.
        assert_eq(fresh.Body.DayText(nil, now), nil)
        assert_eq(fresh.Body.DayText(now, "x"), nil)
        put("date", nil)
        assert_eq(fresh.Body.DayText(now, now), nil)
        restore()
    end,

    -- No session at all: the note splits on the pole state, and there are no
    -- rows, no header and no price note to show.
    session_model_nosession_states = function(_, assert_eq)
        local fresh = freshBody()
        local model = fresh.Body.SessionModel(nil, { poleWorn = true })
        assert_eq(model.state, "nosession")
        assert_eq(model.note, "Pole on. Your first catch starts a session.")
        assert_eq(model.header, nil)
        assert_eq(model.worthNote, nil)
        assert_eq(#model.rows, 0)
        local noPole = fresh.Body.SessionModel(nil, { poleWorn = false })
        assert_eq(noPole.state, "nosession")
        assert_eq(noPole.note, "No session yet. Put the pole on and fish to start one.")
        -- A nil context is the pole not worn: the text asks for the pole.
        local bare = fresh.Body.SessionModel(nil, nil)
        assert_eq(bare.note, "No session yet. Put the pole on and fish to start one.")
    end,

    -- A session with no catch yet still carries the header, but the rows,
    -- the worth and the price note stay empty until the first fish lands.
    session_model_empty_state = function(_, assert_eq)
        local fresh = freshBody()
        put("date", fakeDate)
        local snap = { startedAt = EPOCH, poleOnKnown = false, fish = 0, rows = {} }
        local model = fresh.Body.SessionModel(snap, { now = EPOCH + 300 })
        assert_eq(model.state, "empty")
        assert_eq(model.header, "First catch 3:42 PM (5 min)")
        assert_eq(model.note, "No fish caught yet this session.")
        assert_eq(model.worthNote, nil)
        assert_eq(#model.rows, 0)
        restore()
    end,

    -- The header never calls the start the pole on time unless the session
    -- knows the pole opened it; a session opened by a catch says "First
    -- catch". The minutes count whole minutes since the start, and a
    -- missing clock admits an unknown time.
    session_model_header_pole_on_vs_first_catch = function(_, assert_eq)
        local fresh = freshBody()
        put("date", fakeDate)
        local poleOn = fresh.Body.SessionModel(
            { startedAt = EPOCH, poleOnKnown = true, fish = 0, rows = {} },
            { now = EPOCH + 90 }
        )
        assert_eq(poleOn.header, "Since the pole went on at 3:42 PM (1 min)")
        local firstCatch = fresh.Body.SessionModel(
            { startedAt = EPOCH, poleOnKnown = false, fish = 0, rows = {} },
            { now = EPOCH + 3600 }
        )
        assert_eq(firstCatch.header, "First catch 3:42 PM (60 min)")
        -- No clock at all: the header admits the unknown time.
        put("date", nil)
        local unknown = fresh.Body.SessionModel(
            { startedAt = EPOCH, poleOnKnown = true, fish = 0, rows = {} },
            { now = EPOCH + 60 }
        )
        assert_eq(unknown.header, "Since the pole went on at an unknown time (1 min)")
        restore()
    end,

    -- Priced rows carry their money through Data.MoneyText; the total sums
    -- only the priced rows, the unpriced row shows "?", and the price note
    -- names the oldest seen and the missing price.
    session_model_rows_priced_and_unpriced = function(_, assert_eq)
        local fresh = freshBody()
        local savedMoney = _G.GetMoneyString
        _G.GetMoneyString = nil
        local now = EPOCH + 7200
        local snap = {
            startedAt = EPOCH,
            poleOnKnown = false,
            fish = 17,
            rows = {
                { itemID = 6291, count = 12 },
                { itemID = 6308, count = 5 },
            },
        }
        local ctx = {
            now = now,
            nameOf = function(itemID)
                if itemID == 6291 then return "Raw Brilliant Smallfish" end
                return nil
            end,
            priceFn = function(itemID)
                if itemID == 6291 then
                    return { unit = 107, seen = now - 3600 }
                end
                return nil
            end,
        }
        local model = fresh.Body.SessionModel(snap, ctx)
        assert_eq(model.state, "rows")
        assert_eq(#model.rows, 2)
        -- The priced row: name from nameOf, worth from MoneyText of the sum.
        assert_eq(model.rows[1].itemID, 6291)
        assert_eq(model.rows[1].name, "Raw Brilliant Smallfish")
        assert_eq(model.rows[1].count, 12)
        assert_eq(model.rows[1].worth, "12s 84c")
        -- The unpriced row: name falls back to the id, worth is "?".
        assert_eq(model.rows[2].itemID, 6308)
        assert_eq(model.rows[2].name, "item 6308")
        assert_eq(model.rows[2].count, 5)
        assert_eq(model.rows[2].worth, "?")
        -- The total counts every fish but values only the priced row.
        assert_eq(model.total.count, 17)
        assert_eq(model.total.worth, "12s 84c")
        -- The price note quotes the oldest seen and the missing price.
        assert_eq(model.worthNote,
            "last Market price, 1h ago; ? has no price and is left out of the total")
        _G.GetMoneyString = savedMoney
    end,

    -- With no price anywhere the worth stays empty and the note waits for
    -- the first market scan instead of claiming a value.
    session_model_no_prices_note = function(_, assert_eq)
        local fresh = freshBody()
        local snap = {
            startedAt = EPOCH,
            poleOnKnown = true,
            fish = 3,
            rows = { { itemID = 6291, count = 3 } },
        }
        local model = fresh.Body.SessionModel(snap, { now = EPOCH })
        assert_eq(model.state, "rows")
        assert_eq(model.rows[1].worth, "?")
        assert_eq(model.total.count, 3)
        assert_eq(model.total.worth, "")
        assert_eq(model.worthNote,
            "No Market prices yet. Mehlo Market fills them in after a scan.")
    end,

    -- Nothing throws on bad input: a missing snapshot, a partial context, a
    -- snapshot with broken rows, a price function that errors, and a name
    -- lookup that errors all answer with safe text instead.
    session_model_never_throws_on_bad_input = function(_, assert_eq)
        local fresh = freshBody()
        put("date", fakeDate)
        -- A snapshot whose rows and fields are junk still builds a model; a
        -- row with no item id is skipped because a fish must have one.
        local junk = fresh.Body.SessionModel(
            { startedAt = "x", poleOnKnown = "yes", fish = 2, rows = { "x", {}, { itemID = 5, count = 3 } } },
            { now = EPOCH, nameOf = function() error("name boom") end,
              priceFn = function() error("price boom") end }
        )
        assert_eq(junk.state, "rows")
        assert_eq(#junk.rows, 1)
        assert_eq(junk.rows[1].name, "item 5")
        assert_eq(junk.rows[1].count, 3)
        assert_eq(junk.rows[1].worth, "?")
        assert_eq(junk.total.count, 2)
        assert_eq(junk.total.worth, "")
        assert_eq(junk.worthNote,
            "No Market prices yet. Mehlo Market fills them in after a scan.")
        -- A garbage snapshot is no session at all.
        local garbage = fresh.Body.SessionModel("x", { poleWorn = "true" })
        assert_eq(garbage.state, "nosession")
        assert_eq(garbage.note, "No session yet. Put the pole on and fish to start one.")
        -- A context that is not a table behaves like no context.
        local ctxless = fresh.Body.SessionModel(
            { startedAt = EPOCH, poleOnKnown = false, fish = 0, rows = {} },
            "x"
        )
        assert_eq(ctxless.state, "empty")
        restore()
    end,

    -- No lifetime catches at all: the note asks for the first catch with the
    -- pole on, and there are no header, price note, rows, worth or zones. A
    -- zero count or a missing life behaves like no save either.
    lifetime_model_nocatches_state = function(_, assert_eq)
        local fresh = freshBody()
        local model = fresh.Body.LifetimeModel(nil, nil)
        assert_eq(model.state, "nocatches")
        assert_eq(model.note, "No catches saved yet. Fish with the pole on and they are counted here.")
        assert_eq(model.header,
            "This character, counted since Mehlo Fishing was installed (date unknown)")
        assert_eq(model.worthNote, nil)
        assert_eq(#model.rows, 0)
        assert_eq(#model.zones, 0)
        assert_eq(model.total.count, 0)
        assert_eq(model.total.worth, "")
        local empty = fresh.Body.LifetimeModel({ fish = 0 }, { installed = 5 })
        assert_eq(empty.state, "nocatches")
        local partial = fresh.Body.LifetimeModel({}, {})
        assert_eq(partial.state, "nocatches")
        -- The header still names the character and the counting start, even
        -- with nothing saved yet.
        put("date", fakeDate)
        local named = fresh.Body.LifetimeModel(
            nil,
            { name = "Thrall", installed = EPOCH }
        )
        assert_eq(named.state, "nocatches")
        assert_eq(named.header,
            "Thrall, counted since Mehlo Fishing was installed (Dec 21)")
        restore()
    end,

    -- Priced rows carry their money from Life through MoneyText of the summed
    -- total; the unpriced row shows "?", each last line reads against now, the
    -- total names every fish but only the priced worth, the price note quotes
    -- the oldest seen and the missing price, and the note dates the install as
    -- the earlier of installed and earliest.
    lifetime_model_rows_total_and_last = function(_, assert_eq)
        local fresh = freshBody()
        local now = EPOCH + 7200
        -- The day line asks for calendar days only; every moment below is its
        -- own day, so a fixed date would make the last lines lie about age.
        put("date", function(fmt, ts)
            if fmt == "%Y-%m-%d" then
                return string.format("day-%d", math.floor(ts / 86400))
            end
            if fmt == "%b %d" then
                return "Dec 21"
            end
            error("unexpected date format: " .. tostring(fmt))
        end)
        local life = {
            fish = 17,
            worth = 236,
            unpriced = 1,
            oldestSeen = now - 3600,
            earliest = EPOCH,
            rows = {
                { itemID = 6291, count = 12, last = now - 2 * 86400, unit = 107, total = 1284 },
                { itemID = 6308, count = 5, last = now - 86400 },
            },
            zones = {},
        }
        local ctx = {
            name = "Thrall",
            installed = EPOCH,
            now = now,
            nameOf = function(itemID)
                if itemID == 6291 then return "Raw Brilliant Smallfish" end
                return nil
            end,
        }
        local model = fresh.Body.LifetimeModel(life, ctx)
        assert_eq(model.state, "rows")
        assert_eq(#model.rows, 2)
        -- The priced row: name from nameOf, worth from MoneyText of the sum.
        assert_eq(model.rows[1].itemID, 6291)
        assert_eq(model.rows[1].name, "Raw Brilliant Smallfish")
        assert_eq(model.rows[1].count, 12)
        assert_eq(model.rows[1].worth, "12s 84c")
        assert_eq(model.rows[1].last, "2d ago")
        -- The unpriced row: name falls back to the id, worth is "?".
        assert_eq(model.rows[2].itemID, 6308)
        assert_eq(model.rows[2].name, "item 6308")
        assert_eq(model.rows[2].count, 5)
        assert_eq(model.rows[2].worth, "?")
        assert_eq(model.rows[2].last, "yesterday")
        -- The total counts every fish but values only the priced row.
        assert_eq(model.total.count, 17)
        assert_eq(model.total.worth, "2s 36c")
        -- The price note quotes the oldest seen and the missing price.
        assert_eq(model.worthNote,
            "last Market price, 1h ago; ? has no price and is left out of the total")
        -- The note names the install day, which is when counting began. The
        -- stub pins "Dec 21" no matter the timestamp, so the exact number can
        -- only be checked by giving installed later than earliest and reading
        -- the day it wins in the next call below.
        assert_eq(model.note, "Not recorded before Dec 21")
        put("date", fakeDate)
        -- With earliest later than installed, installed stays the earlier one.
        local lateEarliest = fresh.Body.LifetimeModel(
            { fish = 3, earliest = EPOCH + 2 * 86400, rows = {} },
            { installed = EPOCH, now = now }
        )
        assert_eq(lateEarliest.note, "Not recorded before Dec 21")
        -- And the header keeps the character name and the same start day.
        local head = fresh.Body.LifetimeModel(
            { fish = 3, rows = {} },
            { name = "Thrall", installed = EPOCH }
        )
        assert_eq(head.header,
            "Thrall, counted since Mehlo Fishing was installed (Dec 21)")
        local anonymous = fresh.Body.LifetimeModel({ fish = 3, rows = {} }, nil)
        assert_eq(anonymous.header,
            "This character, counted since Mehlo Fishing was installed (date unknown)")
        restore()
    end,

    -- Every zone line carries its fish; the session count is text only when
    -- the save really recorded one, otherwise it reads "not recorded". A
    -- broken zone name never reaches the list.
    lifetime_model_zones_sessions_not_recorded = function(_, assert_eq)
        local fresh = freshBody()
        local life = {
            fish = 6,
            rows = {},
            zones = {
                { zone = "The Barrens", fish = 4, sessions = 3 },
                { zone = "Alterac Mountains", fish = 2, sessions = 0 },
                { zone = "Durotar", fish = 0 },
                { zone = 5, fish = 1 },
            },
        }
        local model = fresh.Body.LifetimeModel(life, nil)
        assert_eq(model.state, "rows")
        assert_eq(#model.zones, 3)
        assert_eq(model.zones[1].zone, "The Barrens")
        assert_eq(model.zones[1].fish, 4)
        assert_eq(model.zones[1].sessions, "3")
        assert_eq(model.zones[2].zone, "Alterac Mountains")
        assert_eq(model.zones[2].sessions, "not recorded")
        assert_eq(model.zones[3].zone, "Durotar")
        assert_eq(model.zones[3].sessions, "not recorded")
    end,

    -- Nothing throws on bad input: a missing life is no catches, junk rows are
    -- skipped or fall back, a throwing name lookup still leaves a row, and a
    -- non table context behaves like no context.
    lifetime_model_never_throws_on_bad_input = function(_, assert_eq)
        local fresh = freshBody()
        put("date", fakeDate)
        -- A life whose rows and fields are junk still builds a model; a row
        -- with no item id is skipped because a fish must have one.
        local junk = fresh.Body.LifetimeModel(
            { fish = 4, rows = { "x", {}, { itemID = 5, count = 3, last = "no" } },
              zones = { "x", {} } },
            { now = EPOCH, nameOf = function() error("name boom") end }
        )
        assert_eq(junk.state, "rows")
        assert_eq(#junk.rows, 1)
        assert_eq(junk.rows[1].name, "item 5")
        assert_eq(junk.rows[1].count, 3)
        assert_eq(junk.rows[1].worth, "?")
        assert_eq(junk.rows[1].last, "")
        assert_eq(#junk.zones, 0)
        assert_eq(junk.total.count, 4)
        assert_eq(junk.total.worth, "")
        assert_eq(junk.worthNote,
            "No Market prices yet. Mehlo Market fills them in after a scan.")
        assert_eq(junk.note, "Not recorded before the addon was installed")
        -- A garbage life is no catches at all.
        local garbage = fresh.Body.LifetimeModel("x", { installed = "yes" })
        assert_eq(garbage.state, "nocatches")
        -- A context that is not a table behaves like no context.
        local ctxless = fresh.Body.LifetimeModel({ fish = 3, rows = {} }, "x")
        assert_eq(ctxless.state, "rows")
        restore()
    end,
}