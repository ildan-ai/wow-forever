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
assert(type(scanNs.Disenchant) == "table", "Disenchant.lua did not define ns.Disenchant")

local tests = {}

local NOW = 1000000

-- Build the stored price entry the merge tests start from.
local function storedEntry(seen)
    return {
        unit = 50,
        seen = seen,
        auctions = 3,
        quantity = 9,
        history = { { day = Market.Day(seen), unit = 50 } },
    }
end

local function freshPrices(unit)
    return { [100] = { unit = unit, auctions = 1, quantity = 2 } }
end

-- 1: a partial wave with a higher price keeps the stored entry as is.
function tests.PartialWaveWithHigherPriceKeepsStoredEntry(_, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = { [100] = storedEntry(NOW - 86400) }
    Market.MergePrices(db, freshPrices(80), NOW, false)
    local entry = db.prices[100]
    assert_eq(entry.unit, 50, "partial higher price keeps stored unit")
    assert_eq(entry.seen, NOW - 86400, "partial higher price keeps stored seen")
    assert_eq(entry.auctions, 3, "partial higher price keeps stored auctions")
    assert_eq(entry.quantity, 9, "partial higher price keeps stored quantity")
    assert_eq(#entry.history, 1, "partial higher price adds no history day")
end

-- 2: a partial wave with a higher price the same day leaves today's
-- history entry alone too.
function tests.PartialWaveWithHigherPriceSameDayKeepsTodaysHistory(_, assert_eq)
    local db = Market.EnsureDB(nil)
    local entry = storedEntry(NOW - 10)
    entry.history = { { day = Market.Day(NOW), unit = 50 } }
    db.prices = { [100] = entry }
    Market.MergePrices(db, freshPrices(80), NOW, false)
    entry = db.prices[100]
    assert_eq(entry.unit, 50, "same day higher price keeps stored unit")
    assert_eq(entry.seen, NOW - 10, "same day higher price keeps stored seen")
    assert_eq(entry.history[1].unit, 50,
        "same day higher price keeps today's history unit")
end

-- 3: a partial wave with a lower price replaces the stored entry.
function tests.PartialWaveWithLowerPriceReplacesStoredEntry(_, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = { [100] = storedEntry(NOW - 86400) }
    Market.MergePrices(db, freshPrices(40), NOW, false)
    local entry = db.prices[100]
    assert_eq(entry.unit, 40, "partial lower price replaces stored unit")
    assert_eq(entry.seen, NOW, "partial lower price sets seen to now")
end

-- 4: an entry older than RECENT_SECONDS is replaceable by a partial
-- wave; one exactly RECENT_SECONDS old is still recent and kept.
function tests.PartialWaveReplacesOnlyEntriesOlderThanRecentSeconds(_, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = { [100] = storedEntry(NOW - Market.RECENT_SECONDS - 1) }
    Market.MergePrices(db, freshPrices(80), NOW, false)
    local entry = db.prices[100]
    assert_eq(entry.unit, 80, "too old stored entry is replaced")
    assert_eq(entry.seen, NOW, "too old stored entry gets a fresh seen")

    db = Market.EnsureDB(nil)
    db.prices = { [100] = storedEntry(NOW - Market.RECENT_SECONDS) }
    Market.MergePrices(db, freshPrices(80), NOW, false)
    entry = db.prices[100]
    assert_eq(entry.unit, 50, "entry exactly RECENT_SECONDS old is kept")
    assert_eq(entry.seen, NOW - Market.RECENT_SECONDS,
        "entry exactly RECENT_SECONDS old keeps its seen")
end

-- 5: a completed scan always replaces with the fresh price.
function tests.CompleteScanReplacesStoredEntryWithFreshPrice(_, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = { [100] = storedEntry(NOW - 10) }
    Market.MergePrices(db, freshPrices(80), NOW, true)
    local entry = db.prices[100]
    assert_eq(entry.unit, 80, "complete scan replaces stored unit")
    assert_eq(entry.seen, NOW, "complete scan sets seen to now")
end

-- 6: Cancel mid-pass merges as a partial wave, so a stored recent price
-- survives a higher priced row.
function tests.CancelMergeKeepsStoredLowerPrice(_, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = { [100] = storedEntry(NOW - 10) }
    local session = {
        phase = "reading",
        requestOpen = true,
        pass = { rows = { { itemID = 100, count = 1, buyoutPrice = 80 } } },
    }
    Scan.Cancel(session, db, NOW)
    local entry = db.prices[100]
    assert_eq(entry.unit, 50, "cancel merge keeps stored unit")
    assert_eq(entry.seen, NOW - 10, "cancel merge keeps stored seen")
end

-- 7: GetProfessions answering nil before the Enchanting index still
-- records the skill.
function tests.RecordEnchantingSkipsNilProfessionIndexes(_, assert_eq)
    local api = {
        UnitGUID = function() return "guid-me" end,
        GetProfessions = function() return nil, 5 end,
        GetProfessionInfo = function(index)
            if index ~= 5 then
                error("GetProfessionInfo called with index " .. tostring(index))
            end
            return "Enchanting", nil, 150, nil, nil, nil, 333
        end,
    }
    local skill = Scan.RecordEnchanting({}, api)
    assert_eq(skill, 150, "RecordEnchanting returns the enchanting skill")
end

-- 8: while the replicate cooldown holds, the button is disabled even
-- during the stopped message; with no cooldown it stays enabled.
function tests.StoppedViewDisablesButtonDuringCooldown(_, assert_eq)
    local db = Market.EnsureDB(nil)
    local session = { phase = "stopped", endedAt = NOW, itemCount = 0 }

    db.replicateRequested = NOW - 10
    local view = Scan.View(session, db, NOW)
    assert_eq(view.buttonEnabled, false,
        "stopped view disables the button while the cooldown holds")

    db.replicateRequested = nil
    view = Scan.View(session, db, NOW)
    assert_eq(view.buttonEnabled, true,
        "stopped view enables the button with no cooldown")
end

-- 9: cloaks count as armor for disenchant advice.
function tests.CloakEquipLocCountsAsArmor(_, assert_eq)
    assert_eq(scanNs.Disenchant.EquipLocKind("INVTYPE_CLOAK"), "armor",
        "INVTYPE_CLOAK is armor")
end

-- Wave tests: small row budget, four rows, a readiness table controls
-- which indexes answer hasAllInfo = true. Not ready rows answer the
-- item id but no count, no buyout and hasAllInfo = false.
local function waveApi(ready, counter)
    return {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 4 end,
        GetReplicateItemInfo = function(index)
            counter.n = counter.n + 1
            if index == 0 then
                return nil
            end
            if ready[index] then
                return "Item", "tex", 1, 0, false, 5, 0, 100 + index, 1,
                    100 + index, nil, nil, nil, "owner", "owner", 0,
                    200 + index, true
            end
            return "Item", "tex", nil, 0, false, 5, 0, nil, 1, nil,
                nil, nil, nil, "owner", "owner", 0, 200 + index, false
        end,
        time = function() return 500 end,
    }
end

-- Step until the pass is over, capped so a bug cannot hang the test.
local function runPass(session, db, api)
    local cap = 100
    while session.phase == "reading" and cap > 0 do
        Scan.Step(session, db, api, 500)
        cap = cap - 1
    end
end

-- Run a body with Scan.ROWS_PER_FRAME changed, always restoring it.
local function withRowsPerFrame(value, body)
    local saved = Scan.ROWS_PER_FRAME
    Scan.ROWS_PER_FRAME = value
    local ok, err = pcall(body)
    Scan.ROWS_PER_FRAME = saved
    if not ok then
        error(err, 0)
    end
end

-- 10: a wave lands during a pass that had already read unready rows,
-- so one more pass is needed.
function tests.WaveDuringPassStillDeliversRows(_, assert_eq)
    withRowsPerFrame(4, function()
        local ready = {}
        local counter = { n = 0 }
        local api = waveApi(ready, counter)
        local db = Market.EnsureDB(nil)
        local session = Scan.NewSession()
        Scan.Start(session, db, api, 500)
        Scan.OnWave(session, api, 500)
        Scan.Step(session, db, api, 500) -- reads indexes 0..3, rows 1..3 unready

        ready[1], ready[2], ready[3], ready[4] = true, true, true, true
        Scan.OnWave(session, api, 500) -- same total
        runPass(session, db, api)

        assert_eq(session.phase, "done", "pass ends done after the wave")
        assert_eq(db.prices[201] ~= nil, true,
            "item 201 read before the wave is merged")
        assert_eq(db.prices[204] ~= nil, true,
            "item 204 read after the wave is merged")
    end)
end

-- 11: a wave after a delivered but partial pass restarts reading, and
-- the newly readable row lands on the second pass.
function tests.WaveAfterPartialDeliveryRestartsAndMergesMissingRow(_, assert_eq)
    withRowsPerFrame(2, function()
        local ready = { [1] = true, [2] = true, [3] = true }
        local counter = { n = 0 }
        local api = waveApi(ready, counter)
        local db = Market.EnsureDB(nil)
        local session = Scan.NewSession()
        Scan.Start(session, db, api, 500)
        Scan.OnWave(session, api, 500)
        runPass(session, db, api)

        assert_eq(session.phase, "done", "3 of 4 readable rows deliver")
        assert_eq(db.prices[204], nil,
            "item 204 unreadable in the first pass is not merged")

        ready[4] = true
        Scan.OnWave(session, api, 500) -- same total
        assert_eq(session.phase, "reading",
            "wave after a partial delivery restarts reading")
        runPass(session, db, api)
        assert_eq(session.phase, "done", "second pass ends done")
        assert_eq(db.prices[204] ~= nil, true,
            "item 204 merged after the second pass")
        assert_eq(db.prices[204].unit, 104, "item 204 unit is its buyout")
    end)
end

-- 12: after a pass that read every row, a wave with the same total
-- does not restart reading.
function tests.WaveAfterCompletePassKeepsDonePhase(_, assert_eq)
    withRowsPerFrame(2, function()
        local ready = { [1] = true, [2] = true, [3] = true, [4] = true }
        local counter = { n = 0 }
        local api = waveApi(ready, counter)
        local db = Market.EnsureDB(nil)
        local session = Scan.NewSession()
        Scan.Start(session, db, api, 500)
        Scan.OnWave(session, api, 500)
        runPass(session, db, api)
        assert_eq(session.phase, "done", "full pass ends done")

        Scan.OnWave(session, api, 500) -- same total
        assert_eq(session.phase, "done",
            "wave with the same total after a complete pass keeps done")
    end)
end

-- 13: waves keep arriving while rows never all turn readable; the
-- reader gives up instead of polling forever, but it does retry at
-- least one extra pass before stopping.
function tests.WavesWithNeverReadableRowsStopPollingAfterRetries(_, assert_eq)
    withRowsPerFrame(2, function()
        local ready = { [1] = true, [2] = true, [3] = true }
        local counter = { n = 0 }
        local api = waveApi(ready, counter)
        local db = Market.EnsureDB(nil)
        local session = Scan.NewSession()
        Scan.Start(session, db, api, 500)

        for _ = 1, 40 do
            Scan.OnWave(session, api, 500)
            Scan.Step(session, db, api, 500)
        end
        local callsAfter40 = counter.n

        for _ = 1, 40 do
            Scan.OnWave(session, api, 500)
            Scan.Step(session, db, api, 500)
        end

        assert_eq(counter.n, callsAfter40,
            "no more GetReplicateItemInfo calls once the reader gives up")
        assert_eq(session.phase, "done", "session ends done")
        assert_eq(counter.n > 5, true,
            "at least one extra pass ran after the first one")
    end)
end

-- 14: the same with only one readable row, where no pass ever
-- delivers: the reader still stops calling after a bounded number of
-- rounds.
function tests.WavesWithSingleReadableRowAlsoStopPolling(_, assert_eq)
    withRowsPerFrame(2, function()
        local ready = { [1] = true }
        local counter = { n = 0 }
        local api = waveApi(ready, counter)
        local db = Market.EnsureDB(nil)
        local session = Scan.NewSession()
        Scan.Start(session, db, api, 500)

        for _ = 1, 40 do
            Scan.OnWave(session, api, 500)
            Scan.Step(session, db, api, 500)
        end
        local callsAfter40 = counter.n

        for _ = 1, 40 do
            Scan.OnWave(session, api, 500)
            Scan.Step(session, db, api, 500)
        end

        assert_eq(counter.n, callsAfter40,
            "no more calls when no pass ever delivers")
    end)
end

-- 15: waves arriving during a pass still end in done with retries
-- bounded, mirroring test 13.
function tests.WavesDuringPassesStillEndDoneWithBoundedCalls(_, assert_eq)
    withRowsPerFrame(2, function()
        local ready = { [1] = true, [2] = true, [3] = true }
        local counter = { n = 0 }
        local api = waveApi(ready, counter)
        local db = Market.EnsureDB(nil)
        local session = Scan.NewSession()
        Scan.Start(session, db, api, 500)

        for _ = 1, 40 do
            Scan.OnWave(session, api, 500)
            Scan.Step(session, db, api, 500)
        end

        assert_eq(session.phase, "done", "repeated waves still end done")
        assert_eq(counter.n > 5, true,
            "more than one pass of calls happened")
    end)
end

return tests
