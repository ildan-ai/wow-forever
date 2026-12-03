local ns = ...

-- MehloMarket/Scan.lua and its dependencies loaded into a private
-- namespace.  CreateFrame is stubbed while Scan.lua loads so the frame
-- captures its OnEvent script, then restored for the rest of the suite.
local savedCreateFrame = _G.CreateFrame
local frameEvents = {}
local frameScripts = {}
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameEvents[#frameEvents + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameScripts[script] = handler
        end,
    }
end
_G.Enum = nil

local scanNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua",
    "MehloMarket/Keep.lua",
    "MehloMarket/Paths.lua",
    "MehloMarket/Disenchant.lua",
    "MehloMarket/Scan.lua",
    "MehloMarket/Tooltip.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", scanNs)
end
_G.CreateFrame = savedCreateFrame

local Market = scanNs.Market
local Scan = scanNs.Scan
assert(type(Market) == "table", "Data.lua did not define ns.Market")
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

local tests = {}

-- Hold the session and db across the pure function tests that do not
-- use the event frame.
local function freshSession()
    return Scan.NewSession()
end

local function freshDB()
    return Market.EnsureDB(nil)
end

-- test 1: opening the auction house no longer calls ReplicateItems
function tests.AuctionHouseShowDoesNotCallReplicateItems(_, assert_eq)
    assert_eq(type(frameScripts.OnEvent), "function", "OnEvent handler exists")
    local savedCAH = _G.C_AuctionHouse
    local savedMehloDB = _G.MehloMarketDB
    local savedScanDb = scanNs.db
    local ok, err = pcall(function()
        local replicateCalls = 0
        _G.C_AuctionHouse = {
            ReplicateItems = function() replicateCalls = replicateCalls + 1 end,
            GetNumReplicateItems = function() return 0 end,
            GetReplicateItemInfo = function() return nil end,
        }
        Scan.ResetSession()
        scanNs.db = Market.EnsureDB(nil)
        _G.MehloMarketDB = scanNs.db
        frameScripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 0, "AUCTION_HOUSE_SHOW does not call ReplicateItems")
    end)
    _G.C_AuctionHouse = savedCAH
    _G.MehloMarketDB = savedMehloDB
    scanNs.db = savedScanDb
    if not ok then error(err, 0) end
end

-- test 2: Scan.Start
function tests.StartCallsReplicateOnceAndCooldownWorks(_, assert_eq)
    local replicateCalls = 0
    local api = {
        ReplicateItems = function() replicateCalls = replicateCalls + 1 end,
        GetNumReplicateItems = function() return 0 end,
        GetReplicateItemInfo = function() return nil end,
        time = function() return 500 end,
    }

    -- Start 1: calls ReplicateItems once, enters waiting
    local db = freshDB()
    local session = freshSession()
    local ok = Scan.Start(session, db, api, 500)
    assert_eq(ok, true, "first start returns true")
    assert_eq(replicateCalls, 1, "first start calls ReplicateItems once")
    assert_eq(session.phase, "waiting", "first start phase waiting")
    assert_eq(db.replicateRequested, 500, "first start sets replicateRequested")
    assert_eq(db.replicateCancelled, nil, "first start clears replicateCancelled")
    assert_eq(session.requestOpen, true, "first start opens the request")

    -- Start 2: while waiting, does nothing
    replicateCalls = 0
    ok = Scan.Start(session, db, api, 600)
    assert_eq(ok, false, "second start while waiting returns false")
    assert_eq(replicateCalls, 0, "second start while waiting does not call")
    assert_eq(session.phase, "waiting", "phase stays waiting")

    -- Finish the reading, deliver, phase goes to done
    Scan.OnWave(session, api, 500) -- total=0, phase still waiting
    -- Make a real wave with 1 item
    local api2 = {
        ReplicateItems = function() replicateCalls = replicateCalls + 1 end,
        GetNumReplicateItems = function() return 1 end,
        GetReplicateItemInfo = function(index)
            if index == 0 then
                return "Wool Cloth", "tex", 1, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return nil
        end,
        time = function() return 500 end,
    }
    Scan.OnWave(session, api2, 500)
    -- Step through until done
    local cap = 1000
    while session.phase == "reading" and cap > 0 do
        Scan.Step(session, db, api2, 500)
        cap = cap - 1
    end
    assert_eq(cap > 0, true, "reading finished")
    assert_eq(session.phase, "done", "phase done after delivery")

    -- Set replicateDelivered to match what Step set
    -- Actually Step sets replicateDelivered when complete or DELIVERED_SHARE
    assert_eq(db.replicateDelivered, 500, "delivered time set")

    -- Start 3: inside cooldown (same now 500), does nothing
    replicateCalls = 0
    ok = Scan.Start(session, db, api, 500)
    assert_eq(ok, false, "start inside cooldown returns false")
    assert_eq(replicateCalls, 0, "start inside cooldown does not call")

    -- One second before cooldown expires, still blocked
    replicateCalls = 0
    ok = Scan.Start(session, db, api, 500 + Market.REPLICATE_COOLDOWN - 1)
    assert_eq(ok, false, "start just before cooldown returns false")
    assert_eq(replicateCalls, 0, "start just before cooldown does not call")

    -- At exactly REPLICATE_COOLDOWN seconds after request, it starts again
    replicateCalls = 0
    ok = Scan.Start(session, db, api, 500 + Market.REPLICATE_COOLDOWN)
    assert_eq(ok, true, "start at cooldown boundary returns true")
    assert_eq(replicateCalls, 1, "start at cooldown boundary calls once")

    -- No api.ReplicateItems returns false
    local emptyApi = {
        time = function() return 500 end,
    }
    local session2 = freshSession()
    ok = Scan.Start(session2, freshDB(), emptyApi, 500)
    assert_eq(ok, false, "start with no ReplicateItems returns false")
end

-- test 3: 6000 rows, sliced step-by-step
local function numberTextWithCommas(n)
    local s = tostring(n)
    local parts = {}
    while #s > 3 do
        parts[#parts + 1] = string.sub(s, -3)
        s = string.sub(s, 1, -4)
    end
    parts[#parts + 1] = s
    local result = ""
    for i = #parts, 1, -1 do
        if result ~= "" then
            result = result .. ","
        end
        result = result .. parts[i]
    end
    return result
end

function tests.ReadsRowsAcrossFramesAndMergesAtTheEnd(_, assert_eq)
    local NUM_ROWS = 6000
    local ITEM_COUNT = 50
    local getInfoCalls = 0

    local function makeItemInfo(index)
        local itemID = 1000 + (index % ITEM_COUNT)
        local buyout = (itemID * 10) + (index % 100)
        return "Item", "tex", 1, 0, false, 5, 0, buyout, 1, buyout,
            nil, nil, nil, "owner", "owner", 0, itemID, true
    end

    local api = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return NUM_ROWS end,
        GetReplicateItemInfo = function(index)
            getInfoCalls = getInfoCalls + 1
            return makeItemInfo(index)
        end,
        time = function() return 500 end,
    }

    assert_eq(Scan.ROWS_PER_FRAME < NUM_ROWS, true,
        "ROWS_PER_FRAME is less than 6000 for the test to work")

    local db = freshDB()
    -- No pre-seeding: a fresh db lets Start run (the cooldown is nil).
    local session = freshSession()

    -- Start scan
    Scan.Start(session, db, api, 500)
    assert_eq(session.phase, "waiting")

    -- Wave
    Scan.OnWave(session, api, 500)
    assert_eq(session.phase, "reading")
    assert_eq(session.pass.total, NUM_ROWS)

    -- Count step calls
    local expectedSteps = math.ceil((NUM_ROWS + 1) / Scan.ROWS_PER_FRAME)

    local stepCount = 0
    for step = 1, expectedSteps do
        getInfoCalls = 0
        Scan.Step(session, db, api, 500)
        stepCount = stepCount + 1
        if step == 1 then
            -- Check view after the first step on the same session and db
            local view = Scan.View(session, db, 500)
            assert_eq(view.state, "reading", "first step view state reading")
            assert_eq(view.progress > 0, true, "first step progress > 0")
            assert_eq(view.progress < 1, true, "first step progress < 1")
            assert_eq(string.sub(view.text, 1, 19), "Reading prices 128 ",
                "first step view text shows 128 of 6000")
        elseif step < expectedSteps then
            -- Check db.prices is still empty before the last step
            assert_eq(next(db.prices), nil,
                "no prices merged until the last step (step " .. step .. ")")
        end
        -- Every step makes at most ROWS_PER_FRAME GetReplicateItemInfo calls
        assert_eq(getInfoCalls <= Scan.ROWS_PER_FRAME, true,
            "step " .. step .. " makes at most ROWS_PER_FRAME calls")
    end

    assert_eq(session.phase, "done",
        "session phase done after all steps")
    assert_eq(stepCount, expectedSteps,
        "number of steps equals ceil((NUM_ROWS+1)/ROWS_PER_FRAME)")
    assert_eq(stepCount, math.ceil(6001 / Scan.ROWS_PER_FRAME),
        "exact step count for 6001 rows")

    -- Build expected prices from a single ReadReplicateRows call
    local expected = Market.EnsureDB(nil)
    local rows, _, _, _ = Scan.ReadReplicateRows(api)
    Market.MergePrices(expected, Market.UnitPricesFromRows(rows), 500, true)

    -- Compare item by item: every item in db.prices matches expected
    for itemID, entry in pairs(db.prices) do
        local exp = expected.prices[itemID]
        assert_eq(exp ~= nil, true,
            "item " .. itemID .. " found in expected prices")
        assert_eq(entry.unit, exp.unit, "item " .. itemID .. " unit matches")
        assert_eq(entry.auctions, exp.auctions,
            "item " .. itemID .. " auctions matches")
        if exp.quantity then
            assert_eq(entry.quantity, exp.quantity,
                "item " .. itemID .. " quantity matches")
        end
        if exp.seen then
            assert_eq(entry.seen, exp.seen,
                "item " .. itemID .. " seen matches")
        end
    end
    -- Every item in expected is also in db.prices
    for itemID, _ in pairs(expected.prices) do
        assert_eq(db.prices[itemID] ~= nil, true,
            "expected item " .. itemID .. " is in db.prices")
    end
end

-- test 4: Cancel mid-pass
function tests.CancelMidPassMergesPartialAndDoesNotPrune(_, assert_eq)
    local getInfoCalls = 0
    local function makeItemInfo(index)
        local itemID
        if index <= 255 then
            itemID = 5000 + (index % 10)
        else
            itemID = 7777
        end
        local buyout = 100 + itemID
        return "Item", "tex", 1, 0, false, 5, 0, buyout, 1, buyout,
            nil, nil, nil, "owner", "owner", 0, itemID, true
    end

    -- First, set up db with an item NOT in the fake rows
    local db = freshDB()
    db.prices = {
        [9999] = { unit = 200, seen = 10, auctions = 1 },
    }

    local api = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 6000 end,
        GetReplicateItemInfo = function(index)
            getInfoCalls = getInfoCalls + 1
            return makeItemInfo(index)
        end,
        time = function() return 500 end,
    }

    -- Cancel while waiting: "Stopped. No prices read."
    local session = freshSession()
    Scan.Start(session, db, api, 500)
    assert_eq(session.phase, "waiting")
    Scan.Cancel(session, db, 510)
    assert_eq(session.phase, "stopped")
    assert_eq(db.replicateCancelled, 510, "cancel records cancelled time")
    local view = Scan.View(session, db, 510)
    assert_eq(view.text, "Stopped. No prices read.",
        "cancel while waiting shows no prices read")

    -- New scan, cancel mid-pass after 2 steps.
    -- The first scan set db.replicateRequested = 500, so clear it so
    -- Start at 600 is not blocked by the cooldown.
    db.replicateRequested = nil
    local session2 = freshSession()
    Scan.Start(session2, db, api, 600)

    -- Wave
    getInfoCalls = 0
    Scan.OnWave(session2, api, 600)
    assert_eq(session2.phase, "reading")

    -- Step once (reads 0..127), step twice (reads 128..255)
    Scan.Step(session2, db, api, 600)
    Scan.Step(session2, db, api, 600)

    -- Cancel
    Scan.Cancel(session2, db, 610)
    assert_eq(session2.phase, "stopped")
    assert_eq(db.replicateCancelled, 610, "cancel records new cancelled time")

    -- Items with ids 5000..5009 (index % 10 for rows 0..255) should be in db.prices
    for id = 5000, 5009 do
        assert_eq(db.prices[id] ~= nil, true,
            "item " .. id .. " read before cancel is in prices")
    end
    -- Item 7777 is at index 256+, not yet read, so not in prices
    assert_eq(db.prices[7777], nil,
        "item 7777 not read before cancel is not in prices")
    -- Item 9999 (pre-existing, not in scan rows) should not be pruned
    assert_eq(db.prices[9999] ~= nil, true,
        "item 9999 not in scan is kept after cancel")
    assert_eq(db.prices[9999].unit, 200,
        "item 9999 unit unchanged after cancel")

    -- replicateDelivered should NOT be set
    assert_eq(db.replicateDelivered, nil,
        "replicateDelivered not set after cancel")

    -- SnapshotLoading should be false
    assert_eq(Market.SnapshotLoading(db, 610), false,
        "snapshot not loading after cancel")

    -- View text
    local view2 = Scan.View(session2, db, 610)
    assert_eq(view2.state, "stopped", "cancel view state stopped")
    assert_eq(view2.text, "Stopped. Kept prices for 10 items.",
        "cancel view text shows item count")
end

-- test 5: Wave after cancel changes nothing, and cooldown holds from the
-- original request whether or not the snapshot delivered.
function tests.WaveAfterCancelChangesNothing(_, assert_eq)
    local infoCalls = 0
    local api = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 100 end,
        GetReplicateItemInfo = function(index)
            infoCalls = infoCalls + 1
            return "Item", "tex", 1, 0, false, 5, 0, 100, 1, 100,
                nil, nil, nil, "owner", "owner", 0, 1000 + index, true
        end,
        time = function() return 500 end,
    }

    local db = freshDB()
    local session = freshSession()

    -- Start, cancel
    Scan.Start(session, db, api, 500)
    Scan.Cancel(session, db, 510)
    assert_eq(session.phase, "stopped")

    -- Wave after cancel
    infoCalls = 0
    Scan.OnWave(session, api, 520)
    -- Phase still stopped
    assert_eq(session.phase, "stopped", "phase stays stopped after wave")

    -- Step should make zero GetReplicateItemInfo calls
    Scan.Step(session, db, api, 520)
    assert_eq(infoCalls, 0, "no GetReplicateItemInfo calls after cancel wave")

    -- New Start is blocked by cooldown: the cancelled request was made at
    -- 500, and 520 is only 20 seconds later — the cooldown still holds.
    infoCalls = 0
    local ok = Scan.Start(session, db, api, 520)
    assert_eq(ok, false, "start after cancel blocked by cooldown")
    assert_eq(session.phase, "stopped", "phase stays stopped after blocked start")

    -- Once the cooldown expires, a start works again
    local apiLate = {
        ReplicateItems = function() infoCalls = infoCalls + 1 end,
        GetNumReplicateItems = function() return 100 end,
        GetReplicateItemInfo = function(index)
            return "Item", "tex", 1, 0, false, 5, 0, 100, 1, 100,
                nil, nil, nil, "owner", "owner", 0, 1000 + index, true
        end,
        time = function() return 500 + Market.REPLICATE_COOLDOWN end,
    }
    infoCalls = 0
    ok = Scan.Start(session, db, apiLate, 500 + Market.REPLICATE_COOLDOWN)
    assert_eq(ok, true, "start after cooldown expires works")
    assert_eq(session.phase, "waiting", "new start phase waiting")
    assert_eq(session.requestOpen, true, "new start request open")
end

-- test 6: Close mid-pass behaves like Cancel
function tests.CloseMidPassBehavesLikeCancel(_, assert_eq)
    local api = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 600 end,
        GetReplicateItemInfo = function(index)
            return "Item", "tex", 1, 0, false, 5, 0, 100, 1, 100,
                nil, nil, nil, "owner", "owner", 0, 1000 + index, true
        end,
        time = function() return 500 end,
    }

    local db = freshDB()
    db.prices = {
        [9999] = { unit = 200, seen = 10, auctions = 1 },
    }

    -- Close mid-pass
    local session = freshSession()
    Scan.Start(session, db, api, 500)
    Scan.OnWave(session, api, 500)
    Scan.Step(session, db, api, 500) -- reads first chunk
    Scan.Close(session, db, 510)

    assert_eq(session.phase, "stopped", "close mid-pass phase stopped")
    assert_eq(db.replicateCancelled, 510, "close mid-pass sets cancelled")
    assert_eq(db.replicateDelivered, nil, "close mid-pass no delivery")
    assert_eq(Market.SnapshotLoading(db, 510), false,
        "close mid-pass not loading")
    -- Item from step should be merged
    assert_eq(db.prices[1000] ~= nil, true,
        "close mid-pass merged rows")
    -- Item not in rows kept
    assert_eq(db.prices[9999] ~= nil, true,
        "close mid-pass kept unseen item")

    -- Close while idle leaves phase idle
    local session2 = freshSession()
    assert_eq(session2.phase, "idle")
    Scan.Close(session2, db, 600)
    assert_eq(session2.phase, "idle", "close while idle stays idle")
    assert_eq(session2.requestOpen, false, "close while idle sets requestOpen false")

    -- AUCTION_HOUSE_CLOSED through captured OnEvent stops reader.
    -- The earlier Start set db.replicateRequested = 500, so nil it so
    -- this Start at 800 is not blocked by the cooldown.
    local savedMehloDB = _G.MehloMarketDB
    local savedScanDb = scanNs.db
    local ok, err = pcall(function()
        Scan.ResetSession()
        db.replicateRequested = nil
        Scan.Start(Scan.session, db, api, 800)
        Scan.OnWave(Scan.session, api, 800)
        assert_eq(Scan.session.phase, "reading")
        _G.MehloMarketDB = db
        scanNs.db = db
        frameScripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        assert_eq(Scan.session.phase, "stopped",
            "AUCTION_HOUSE_CLOSED through OnEvent stops reader")
    end)
    _G.MehloMarketDB = savedMehloDB
    scanNs.db = savedScanDb
    if not ok then error(err, 0) end
end

-- test 7: Growing total mid-pass supersedes
function tests.GrowingTotalSupersedesPass(_, assert_eq)
    local function makeRow(index, itemID, buyout)
        return "Item", "tex", 1, 0, false, 5, 0, buyout, 1, buyout,
            nil, nil, nil, "owner", "owner", 0, itemID, true
    end

    local requested = {}
    local api = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 300 end,
        GetReplicateItemInfo = function(index)
            requested[index] = true
            return makeRow(index, 10000 + index, 100 + index)
        end,
        time = function() return 500 end,
    }

    local db = freshDB()
    local session = freshSession()
    Scan.Start(session, db, api, 500)

    -- Wave with 300
    Scan.OnWave(session, api, 500)
    assert_eq(session.phase, "reading")

    -- Step once (reads 0..127)
    Scan.Step(session, db, api, 500)
    -- Nothing merged yet (the 300 pass is not done)
    assert_eq(next(db.prices), nil, "no prices after first step")

    -- Now the total grows to 900
    local api2 = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 900 end,
        GetReplicateItemInfo = function(index)
            requested[index] = true
            return makeRow(index, 20000 + index, 200 + index)
        end,
        time = function() return 500 end,
    }
    Scan.OnWave(session, api2, 500)
    -- The 300 pass should be superseded, nothing merged
    assert_eq(next(db.prices), nil, "no prices merged on supersede")

    -- Step through to completion (using 900-row api)
    local cap = 1000
    while session.phase == "reading" and cap > 0 do
        Scan.Step(session, db, api2, 500)
        cap = cap - 1
    end
    assert_eq(cap > 0, true, "reading finished within cap")
    assert_eq(session.phase, "done", "phase done after big pass")

    -- Final prices have rows from 900 api, none from 300 api
    assert_eq(db.prices[20000] ~= nil, true,
        "item 20000 (index 0 of 900) is in prices")
    assert_eq(db.prices[20899] ~= nil, true,
        "item 20899 (index 899) is in prices")
    -- None of the 300-api items survived
    for id = 10000, 10299 do
        assert_eq(db.prices[id], nil,
            "item " .. id .. " from superseded pass is not in prices")
    end

    -- Every index 0..900 was requested at some point
    for idx = 0, 900 do
        assert_eq(requested[idx], true,
            "index " .. idx .. " was requested during the test")
    end

    -- After a delivered pass, a later bigger wave starts a new pass
    local api3 = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 1000 end,
        GetReplicateItemInfo = function(index)
            return makeRow(index, 30000 + index, 300 + index)
        end,
        time = function() return 500 end,
    }
    Scan.OnWave(session, api3, 600)
    assert_eq(session.phase, "reading", "bigger wave after done starts new pass")
    assert_eq(Scan.View(session, db, 600).state, "reading",
        "view state is reading after bigger wave")

    -- Equal or smaller wave does not start a new pass
    Scan.Cancel(session, db, 700)
    -- phase now stopped
    -- Reset to done state and test smaller wave
    local session2 = freshSession()
    local db2 = freshDB()
    Scan.Start(session2, db2, api2, 800)
    Scan.OnWave(session2, api2, 800)
    local s = math.ceil((900 + 1) / Scan.ROWS_PER_FRAME)
    for i = 1, s do
        Scan.Step(session2, db2, api2, 800)
    end
    assert_eq(session2.phase, "done")

    -- Smaller wave (500 < 900)
    local apiSmall = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 500 end,
        time = function() return 805 end,
    }
    Scan.OnWave(session2, apiSmall, 805)
    assert_eq(session2.phase, "done", "smaller wave after done stays done")
    assert_eq(Scan.View(session2, db2, 805).state, "done",
        "view state stays done after smaller wave")
end

-- test 8: Shrinking total mid-pass supersedes
function tests.ShrinkingTotalSupersedesPass(_, assert_eq)
    local function makeRow(index, itemID, buyout)
        return "Item", "tex", 1, 0, false, 5, 0, buyout, 1, buyout,
            nil, nil, nil, "owner", "owner", 0, itemID, true
    end

    -- First api with 600 rows
    local api600 = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 600 end,
        GetReplicateItemInfo = function(index)
            return makeRow(index, 40000 + index, 100 + index)
        end,
        time = function() return 500 end,
    }

    local db = freshDB()
    local session = freshSession()
    Scan.Start(session, db, api600, 500)

    -- Wave with 600
    Scan.OnWave(session, api600, 500)
    assert_eq(session.phase, "reading")

    -- Step once (reads 0..127)
    Scan.Step(session, db, api600, 500)
    -- Nothing merged yet (the 600 pass is not done)
    assert_eq(next(db.prices), nil, "no prices after first step")

    -- Now a smaller total arrives: 300 rows
    local api300 = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 300 end,
        GetReplicateItemInfo = function(index)
            return makeRow(index, 50000 + index, 200 + index)
        end,
        time = function() return 500 end,
    }
    Scan.OnWave(session, api300, 500)
    -- The 600 pass should be superseded, nothing merged
    assert_eq(next(db.prices), nil, "no prices merged on supersede")

    -- Step through to completion (using 300-row api)
    local cap = 1000
    while session.phase == "reading" and cap > 0 do
        Scan.Step(session, db, api300, 500)
        cap = cap - 1
    end
    assert_eq(cap > 0, true, "reading finished within cap")
    assert_eq(session.phase, "done", "phase done after small pass")

    -- Final prices have rows from 300 api, none from 600 api
    assert_eq(db.prices[50000] ~= nil, true,
        "item 50000 (index 0 of 300) is in prices")
    assert_eq(db.prices[50299] ~= nil, true,
        "item 50299 (index 299) is in prices")
    -- None of the 600-api items survived
    for id = 40000, 40599 do
        assert_eq(db.prices[id], nil,
            "item " .. id .. " from superseded pass is not in prices")
    end
end

-- test 10: Thin first wave
function tests.ThinFirstWaveReturnsToWaiting(_, assert_eq)
    local function makeRow(index, itemID, hasAllInfo)
        if hasAllInfo == nil then
            return "Item", "tex", 1, 0, false, 5, 0, 100, 1, 100,
                nil, nil, nil, "owner", "owner", 0, itemID, true
        end
        if hasAllInfo then
            return "Item", "tex", 1, 0, false, 5, 0, 100, 1, 100,
                nil, nil, nil, "owner", "owner", 0, itemID, true
        end
        return "Item", "tex", 1, 0, false, 5, 0, 100, 1, 100,
            nil, nil, nil, "owner", "owner", 0, itemID, false
    end

    -- 4 rows claimed, only 1 readable
    local api = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 4 end,
        GetReplicateItemInfo = function(index)
            if index == 0 then
                return makeRow(0, 2589, true)
            end
            return makeRow(index, 1000 + index, false)
        end,
        time = function() return 500 end,
    }

    local db = freshDB()
    local session = freshSession()
    -- No pre-seeding: a fresh db lets Start run.
    Scan.Start(session, db, api, 500)
    Scan.OnWave(session, api, 500)

    -- Step through
    local cap = 100
    while session.phase == "reading" and cap > 0 do
        Scan.Step(session, db, api, 500)
        cap = cap - 1
    end
    -- The pass has 4+1=5 indexes, only 0 has hasAllInfo=true
    -- answered = 1 (only index 0), total = 4, answered < total so complete=false
    -- readable = 1, total*DELIVERED_SHARE = 4*0.5 = 2, 1 < 2 so no delivery
    -- Since not delivered, phase goes back to "waiting"
    assert_eq(session.phase, "waiting", "thin first wave goes back to waiting")
    -- Row 0 priced row should be merged
    assert_eq(db.prices[2589] ~= nil, true, "thin wave merges readable row")
    assert_eq(db.prices[2589].unit, 100, "thin wave row has correct price")
    -- replicateDelivered not set
    assert_eq(db.replicateDelivered, nil, "thin wave no delivery set")

    -- Later bigger wave of 6 fully readable rows
    local api2 = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 6 end,
        GetReplicateItemInfo = function(index)
            return makeRow(index, 2000 + index, true)
        end,
        time = function() return 510 end,
    }
    Scan.OnWave(session, api2, 510)
    assert_eq(session.phase, "reading", "bigger wave after thin starts reading")
    local cap2 = 100
    while session.phase == "reading" and cap2 > 0 do
        Scan.Step(session, db, api2, 510)
        cap2 = cap2 - 1
    end
    assert_eq(session.phase, "done",
        "bigger wave finishes with phase done")
    assert_eq(db.replicateDelivered, 510,
        "bigger wave sets replicateDelivered to now")
end

-- test 11: Scan.View texts
function tests.ViewTextsMatchAllStates(_, assert_eq)
    local db = freshDB()
    local session = freshSession()

    -- Idle with nothing
    local view = Scan.View(session, db, 1000)
    assert_eq(view.text, "No prices yet", "idle no prices text")
    assert_eq(view.state, "idle", "idle no prices state")
    assert_eq(view.progress, 0, "idle no prices progress")
    assert_eq(view.buttonText, "Scan prices", "idle button text")
    assert_eq(view.buttonEnabled, true, "idle button enabled")

    -- Idle with a delivery 2 hours old, no cooldown
    db.replicateDelivered = 1000 - 7200
    -- replicateRequested not set (or very old) so no cooldown
    view = Scan.View(session, db, 1000)
    assert_eq(view.state, "idle", "idle with delivery state")
    assert_eq(view.text, "Prices from 2h ago", "idle with delivery text")
    assert_eq(view.buttonEnabled, true, "idle with delivery button enabled")

    -- Cooldown: requested 4 min ago, delivered 4 min ago
    db.replicateRequested = 1000 - 240
    db.replicateDelivered = 1000 - 240
    -- Now the cooldown is still active: now - requested = 240 < 900
    view = Scan.View(session, db, 1000)
    assert_eq(view.state, "cooldown", "cooldown state")
    assert_eq(view.text, "Prices from 4m ago. Next scan in 11 min.",
        "cooldown text")
    assert_eq(view.buttonEnabled, false, "cooldown button disabled")

    -- Waiting
    local session2 = freshSession()
    session2.phase = "waiting"
    session2.waitStart = 1000 - 23
    session2.requestOpen = true
    view = Scan.View(session2, db, 1000)
    assert_eq(view.state, "waiting", "waiting state")
    assert_eq(view.text, "Waiting for the auction house price list (0:23)",
        "waiting 23s text")
    assert_eq(view.progress, 0, "waiting progress 0")
    assert_eq(view.buttonText, "Cancel", "waiting button text Cancel")
    assert_eq(view.buttonEnabled, true, "waiting button enabled")

    session2.waitStart = 1000 - 83
    view = Scan.View(session2, db, 1000)
    assert_eq(view.text, "Waiting for the auction house price list (1:23)",
        "waiting 83s text")

    -- Reading
    local session3 = freshSession()
    session3.phase = "reading"
    session3.pass = { next = 2340, last = 6012, total = 6012, rows = {},
        answered = 0, readable = 0 }
    view = Scan.View(session3, db, 1000, numberTextWithCommas)
    assert_eq(view.state, "reading", "reading state")
    assert_eq(view.text, "Reading prices 2,340 of 6,012",
        "reading text with commas")
    local expectedProgress = 2340 / 6012
    assert_eq(math.abs(view.progress - expectedProgress) < 1e-9, true,
        "reading progress matches")
    -- Without numberText (default tostring)
    view = Scan.View(session3, db, 1000)
    assert_eq(view.text, "Reading prices 2340 of 6012",
        "reading text with default number text")

    -- Done within MESSAGE_SECONDS
    local dbDone = freshDB()
    local session4 = freshSession()
    session4.phase = "done"
    session4.endedAt = 1000 - 5
    session4.itemCount = 1980
    view = Scan.View(session4, dbDone, 1000, numberTextWithCommas)
    assert_eq(view.state, "done", "done state")
    assert_eq(view.text, "Prices updated for 1,980 items", "done text")
    assert_eq(view.progress, 1, "done progress 1")
    -- buttonEnabled should be true because cooldown is nil (we didn't set it up)
    assert_eq(view.buttonEnabled, true, "done button enabled (no cooldown)")

    -- Done expired, falls to cooldown or idle
    local session4b = freshSession()
    session4b.phase = "done"
    session4b.endedAt = 1000 - 20
    assert_eq(Scan.MESSAGE_SECONDS, 10, "MESSAGE_SECONDS is 10")
    -- An expired message gives way to the cooldown or idle view
    view = Scan.View(session4b, dbDone, 1000)
    assert_eq(view.state, "idle", "done expired falls to idle with fresh db")
    view = Scan.View(session4b, db, 1000)
    assert_eq(view.state, "cooldown", "done expired falls to cooldown when cooldown active")
    assert_eq(view.text, "Prices from 4m ago. Next scan in 11 min.",
        "done expired cooldown text")

    -- Stopped within MESSAGE_SECONDS
    local session5 = freshSession()
    session5.phase = "stopped"
    session5.endedAt = 1000 - 3
    session5.itemCount = 50
    view = Scan.View(session5, dbDone, 1000)
    assert_eq(view.state, "stopped", "stopped state")
    assert_eq(view.text, "Stopped. Kept prices for 50 items.", "stopped text")
    assert_eq(view.progress, 0, "stopped progress 0")
    -- button enabled because no cooldown
    assert_eq(view.buttonEnabled, true, "stopped button enabled")

    session5.itemCount = 0
    view = Scan.View(session5, dbDone, 1000)
    assert_eq(view.text, "Stopped. No prices read.", "stopped no prices text")

    -- Stopped expired, falls to cooldown or idle
    local session5b = freshSession()
    session5b.phase = "stopped"
    session5b.endedAt = 1000 - 20
    -- An expired message gives way to the cooldown or idle view
    view = Scan.View(session5b, dbDone, 1000)
    assert_eq(view.state, "idle", "stopped expired falls to idle with fresh db")
    view = Scan.View(session5b, db, 1000)
    assert_eq(view.state, "cooldown", "stopped expired falls to cooldown when cooldown active")
    assert_eq(view.text, "Prices from 4m ago. Next scan in 11 min.",
        "stopped expired cooldown text")
end

-- test 12: Market-level: EnsureDB keeps finite replicateCancelled
function tests.EnsureDBSanitizesCancelledAndSnapshotLoading(_, assert_eq)
    -- EnsureDB keeps a finite replicateCancelled
    local db = Market.EnsureDB({ replicateCancelled = 500 })
    assert_eq(db.replicateCancelled, 500, "finite replicateCancelled kept")

    -- Drops a string
    db = Market.EnsureDB({ replicateCancelled = "junk" })
    assert_eq(db.replicateCancelled, nil, "string replicateCancelled dropped")

    -- Drops nan
    db = Market.EnsureDB({ replicateCancelled = 0 / 0 })
    assert_eq(db.replicateCancelled, nil, "nan replicateCancelled dropped")

    -- Drops infinity
    db = Market.EnsureDB({ replicateCancelled = math.huge })
    assert_eq(db.replicateCancelled, nil, "infinity replicateCancelled dropped")

    -- SnapshotLoading false when cancelled >= requested
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateCancelled = 450 }, 500), false,
        "cancelled after request is not loading")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateCancelled = 400 }, 500), false,
        "cancelled equals request is not loading")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateCancelled = 399 }, 500), true,
        "cancelled before request is loading")
    -- Cancelled nil means no cancel
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400 }, 500), true,
        "no cancelled field is loading")

    -- StatusText no prices
    assert_eq(Market.StatusText(Market.EnsureDB(nil), 1000),
        "Click Scan prices at the auction house to load prices",
        "StatusText no prices")
end

-- test 13: Scan.Click and Scan.Tick wrappers
function tests.ClickAndTickWrappers(_, assert_eq)
    local savedCAH = _G.C_AuctionHouse
    local savedTime = _G.time
    local savedMehloDB = _G.MehloMarketDB
    local savedScanDb = scanNs.db
    local ok, err = pcall(function()
        local clickCalls = 0
        _G.C_AuctionHouse = {
            ReplicateItems = function() clickCalls = clickCalls + 1 end,
            GetNumReplicateItems = function() return 0 end,
            GetReplicateItemInfo = function() return nil end,
        }
        _G.time = function() return 500 end
        _G.MehloMarketDB = nil
        scanNs.db = nil

        Scan.ResetSession()

        -- Click starts
        Scan.Click()
        assert_eq(clickCalls, 1, "Click starts a scan, calls ReplicateItems")
        assert_eq(Scan.session.phase, "waiting", "Click phase waiting")

        -- Click again cancels
        Scan.Click()
        assert_eq(clickCalls, 1, "Click while waiting cancels, no new call")
        assert_eq(Scan.session.phase, "stopped", "Click cancels waiting")

        -- Click after cancel tries to start again, but the request at 500
        -- is still inside the 900s cooldown, so nothing happens.
        Scan.Click()
        assert_eq(clickCalls, 1, "Click inside cooldown does nothing")
        assert_eq(Scan.session.phase, "stopped", "Click inside cooldown stays stopped")

        -- Once the cooldown expires, click starts again.
        _G.time = function() return 500 + Market.REPLICATE_COOLDOWN end
        Scan.Click()
        assert_eq(clickCalls, 2, "Click after cooldown expires starts again")
        assert_eq(Scan.session.phase, "waiting", "Click after cooldown phase waiting")

        -- Tick returns a view table
        local view = Scan.Tick()
        assert_eq(type(view), "table", "Tick returns a table")
        assert_eq(type(view.state), "string", "Tick view has state")
        assert_eq(type(view.text), "string", "Tick view has text")
        assert_eq(type(view.buttonText), "string", "Tick view has buttonText")
        assert_eq(type(view.buttonEnabled), "boolean", "Tick view has buttonEnabled")
    end)
    _G.C_AuctionHouse = savedCAH
    _G.time = savedTime
    _G.MehloMarketDB = savedMehloDB
    scanNs.db = savedScanDb
    if not ok then error(err, 0) end
end

-- test 14: CooldownLeft after a cancelled request that never delivered
function tests.CooldownLeftHoldsWithNoDelivery(_, assert_eq)
    local db = freshDB()
    local COOLDOWN = Market.REPLICATE_COOLDOWN

    -- Request 100s ago, no delivery: cooldown left is COOLDOWN - 100
    db.replicateRequested = 100
    local left = Scan.CooldownLeft(db, 200)
    assert_eq(left, COOLDOWN - 100,
        "a request 100s ago with no delivery gives " .. (COOLDOWN - 100) .. "s left")

    -- Request 100s ago, delivery is older than the request: still holds
    db.replicateDelivered = 50
    left = Scan.CooldownLeft(db, 200)
    assert_eq(left, COOLDOWN - 100,
        "a request 100s ago with an older delivery gives " .. (COOLDOWN - 100) .. "s left")

    -- Request 100s ago, delivery after the request: still holds
    db.replicateDelivered = 150
    left = Scan.CooldownLeft(db, 200)
    assert_eq(left, COOLDOWN - 100,
        "a request 100s ago with a delivery after gives " .. (COOLDOWN - 100) .. "s left")

    -- Request 900s (or more) ago: cooldown expired, returns nil
    db.replicateRequested = 100
    db.replicateDelivered = nil
    left = Scan.CooldownLeft(db, 100 + COOLDOWN)
    assert_eq(left, nil,
        "a request " .. COOLDOWN .. "s or more ago gives nil (no delivery)")
    -- With delivery too
    db.replicateDelivered = 150
    left = Scan.CooldownLeft(db, 100 + COOLDOWN)
    assert_eq(left, nil,
        "a request " .. COOLDOWN .. "s or more ago gives nil (with delivery)")
end

-- test 15: Scan.View after Cancel on a waiting session that never
-- delivered shows cooldown state, button disabled, and "Next scan in
-- N min" text
function tests.ViewAfterCancelShowsCooldownWithoutDelivery(_, assert_eq)
    local db = freshDB()
    local session = freshSession()
    local COOLDOWN = Market.REPLICATE_COOLDOWN

    -- Request at 500, cancel at 560 (60 seconds later), no delivery
    db.replicateRequested = 500
    session.phase = "stopped"
    session.endedAt = 560

    local view = Scan.View(session, db, 560)
    -- The stopped message shows for MESSAGE_SECONDS (10), so at 560 the
    -- message is visible (endedAt=560, now=560, age=0 < 10)
    assert_eq(view.state, "stopped",
        "view state is stopped during the message window")

    -- After the message expires, the CooldownLeft path runs.
    -- Now = 560 + 11 = 571, which is 10+1 seconds after stopped.
    local view2 = Scan.View(session, db, 571)
    assert_eq(view2.state, "cooldown",
        "after message expiry, view shows cooldown state")
    assert_eq(view2.buttonEnabled, false,
        "cooldown button is disabled")
    -- age = 571 - 500 = 71 seconds. Cooldown left = 900 - 71 = 829s.
    -- ceil(829/60) = 14 minutes
    assert_eq(view2.text, "Next scan in 14 min.",
        "cooldown text says 'Next scan in 14 min.' when no delivery exists")
end

return tests