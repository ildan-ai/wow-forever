local _, ns = ...

local Market = ns.Market

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "MehloMarket"

-- The Enchanting profession's skill line id; a character needs a skill
-- above zero on that line for disenchant advice to be on the table.
local ENCHANTING_SKILL_LINE = 333

-- Pack a call's results so a nil in them cannot truncate a walk: the
-- count answer says how many values arrived, the table holds them all.
local function pack(...)
    return select("#", ...), { ... }
end

-- One character's enchanting skill, 0 when they have none. GetProfessions
-- answers with a handful of profession indexes, primaries first, and
-- only the one whose skill line id is 333 is Enchanting (the skill is
-- GetProfessionInfo's third return). It can answer nil in an early slot,
-- so the return count is used to walk the values instead of ipairs,
-- which would stop at the first nil.
local function enchantingSkill(api)
    if type(api.GetProfessions) ~= "function"
        or type(api.GetProfessionInfo) ~= "function" then
        return nil
    end
    local count, indexes = pack(api.GetProfessions())
    for i = 1, count do
        local index = indexes[i]
        if type(index) == "number" then
            local _, _, skill, _, _, _, skillLine = api.GetProfessionInfo(index)
            if skillLine == ENCHANTING_SKILL_LINE then
                return type(skill) == "number" and skill or 0
            end
        end
    end
    return nil
end

-- Stamp the current character's enchanting skill, keyed by their GUID,
-- so any character's enchanting can answer the tooltip later.
function Scan.RecordEnchanting(db, api)
    if type(db) ~= "table" then
        return nil
    end
    local guid = api.UnitGUID and api.UnitGUID("player")
    if type(guid) ~= "string" then
        return nil
    end
    if type(db.enchanters) ~= "table" then
        db.enchanters = {}
    end
    local skill = enchantingSkill(api)
    db.enchanters[guid] = skill and skill > 0 and skill or 0
    return db.enchanters[guid]
end

-- Shared per-row logic for reading a single replicate item index.
-- Returns (itemID, count, buyoutPrice, hasAllInfo) or nils when the
-- row has no item id. Both ReadReplicateRows and the step reader use
-- this so the two cannot drift.
local function readRow(api, index)
    local _, _, count, _, _, _, _, _, _, buyoutPrice,
        _, _, _, _, _, _, itemID, hasAllInfo = api.GetReplicateItemInfo(index)
    return itemID, count, buyoutPrice, hasAllInfo
end

-- Read every replicated row into plain { itemID, count, buyoutPrice }
-- records for the price builder. GetReplicateItemInfo returns a long
-- positional list; the parts that matter are count (3rd), the whole
-- stack's buyoutPrice (10th), itemID (17th) and hasAllInfo (18th). Rows
-- without all their info or without a positive buyout carry nothing.
-- The second answer says whether the snapshot is complete: that is only
-- true when numItems rows answered with an item id and all their info,
-- because one row still loading means the market was not fully seen.
-- The third answer is how many rows carried an item id without an
-- explicit hasAllInfo = false (the readable rows), and the fourth the
-- total the client claimed, so a caller can tell a full snapshot from
-- a thin first wave. The generated API docs do not say whether the
-- index starts at 0 or 1, so both ends are read and only answering
-- rows are counted.
function Scan.ReadReplicateRows(api)
    local rows = {}
    if type(api.GetNumReplicateItems) ~= "function"
        or type(api.GetReplicateItemInfo) ~= "function" then
        return rows, false
    end
    local numItems = api.GetNumReplicateItems() or 0
    local answered = 0
    local readable = 0
    for index = 0, numItems do
        local itemID, count, buyoutPrice, hasAllInfo = readRow(api, index)
        -- hasAllInfo is nilable in the API docs; only an explicit true
        -- counts the row as fully read.
        if type(itemID) == "number" and itemID > 0 and hasAllInfo == true then
            answered = answered + 1
        end
        -- The readable test mirrors the row-keeping branch below, minus
        -- the count and buyout checks: a readable row may still carry
        -- no price.
        if type(itemID) == "number" and itemID > 0 and hasAllInfo ~= false then
            readable = readable + 1
        end
        if type(itemID) == "number" and itemID > 0
            and type(count) == "number" and count > 0
            and type(buyoutPrice) == "number" and buyoutPrice > 0
            and hasAllInfo ~= false then
            rows[#rows + 1] = { itemID = itemID, count = count, buyoutPrice = buyoutPrice }
        end
    end
    return rows, numItems > 0 and answered >= numItems, readable, numItems
end

-- Max rows read per Scan.Step: small enough that a frame stays light,
-- large enough that a 6000 row list reads in under a second at 60
-- frames per second. The pass reads indexes 0 .. total inclusive on
-- purpose (the docs do not say which base the client uses).
Scan.ROWS_PER_FRAME = 128

-- Extra passes over an unchanged total, allowed while that total stays
-- below its best score: rows can arrive late without changing
-- GetNumReplicateItems, and reading an unloaded row can itself make the
-- client fire another wave, so the retries must stay bounded.
Scan.MAX_IDLE_PASSES = 3

-- Create a fresh pass table over the given total row count.
local function newPass(total)
    return { next = 0, last = total, total = total, rows = {}, answered = 0, readable = 0 }
end

-- Clear the progress scorecard when a pass begins over a different
-- total: the best score belongs to the old total and must not hold the
-- new one back.
local function resetProgress(session)
    session.best = nil
    session.idle = 0
end

-- How long a Done / Stopped message shows before fading to idle.
Scan.MESSAGE_SECONDS = 10

-- A new session starts idle and tracks what the scanner is doing.
function Scan.NewSession()
    return { phase = "idle" }
end

Scan.session = Scan.NewSession()

function Scan.ResetSession()
    Scan.session = Scan.NewSession()
end

-- Seconds left on the cooldown, or nil when the cooldown does not hold.
-- The client limits ReplicateItems requests to one per
-- REPLICATE_COOLDOWN seconds regardless of whether the snapshot
-- delivered, so the cooldown holds from replicateRequested whether or
-- not delivery happened (a cancelled or closed scan still waits).
-- A request time in the future or an age at or past the cooldown
-- returns nil.
function Scan.CooldownLeft(db, now)
    if type(db) ~= "table" or type(now) ~= "number" then
        return nil
    end
    local requested = db.replicateRequested
    if type(requested) ~= "number" then
        return nil
    end
    local age = now - requested
    if age < 0 or age >= Market.REPLICATE_COOLDOWN then
        return nil
    end
    return Market.REPLICATE_COOLDOWN - age
end

-- Start a scan: calls ReplicateItems once unless a cooldown or the
-- phase or a missing api says no. Returns true when a scan started.
function Scan.Start(session, db, api, now)
    if type(api.ReplicateItems) ~= "function" then
        return false
    end
    if session.phase == "waiting" or session.phase == "reading" then
        return false
    end
    if Scan.CooldownLeft(db, now) ~= nil then
        return false
    end
    api.ReplicateItems()
    db.replicateRequested = now
    db.replicateCancelled = nil
    session.phase = "waiting"
    session.waitStart = now
    session.requestOpen = true
    session.pass = nil
    resetProgress(session)
    session.itemCount = nil
    session.partial = false
    return true
end

-- Notes the wave total from GetNumReplicateItems. Never calls
-- GetReplicateItemInfo. Rows can keep arriving in waves that leave the
-- total unchanged, and a pass that hits unloaded rows can itself make
-- the client fire another wave, so passes are restarted over the same
-- total only a bounded number of times: session.best is the highest
-- (answered + readable) any pass of this total reached, and session.idle
-- counts the passes in a row that did not beat it.
function Scan.OnWave(session, api, now)
    if type(api.GetNumReplicateItems) ~= "function" then
        return
    end
    if not session.requestOpen then
        return
    end
    local total = api.GetNumReplicateItems() or 0
    session.latestTotal = total
    -- A pass already reading this wave records only that it happened, so
    -- the step that finishes it knows a wave followed and can retry; the
    -- pass OnWave itself starts is not marked, or the first pass would
    -- always count as wave-backed.
    if session.phase == "reading" and session.pass then
        session.pass.waved = true
    end
    if session.phase == "waiting" then
        -- A first wave or a grown total starts reading at once; an
        -- unchanged total only earns another pass while retries remain.
        if total > 0 and (total ~= session.lastTotal or (session.idle or 0) < Scan.MAX_IDLE_PASSES) then
            if total ~= session.lastTotal then
                resetProgress(session)
            end
            session.phase = "reading"
            session.pass = newPass(total)
        end
    elseif session.phase == "done" and total > (session.lastTotal or 0) then
        resetProgress(session)
        session.phase = "reading"
        session.pass = newPass(total)
    elseif session.phase == "done" and total == session.lastTotal and total > 0
        and session.partial == true and (session.idle or 0) < Scan.MAX_IDLE_PASSES then
        -- The pass that finished did not read every row, so this wave
        -- may carry the missing ones even though the total is the same.
        session.phase = "reading"
        session.pass = newPass(total)
    end
    -- A reading phase records only latestTotal; the pass carries on and
    -- notices a different total at step time.
end

-- Reads rows from the current pass's next index up to ROWS_PER_FRAME,
-- merging at the end of a delivered pass.  A superseded pass (latestTotal
-- shows a different positive total) is discarded and a new pass starts
-- over the different total. A pass that finished but did not deliver can
-- be repeated over the same total while a wave followed it (rows may
-- have become readable) and retries remain, so progress is scored: the
-- best (answered + readable) any pass of this total reached, and how
-- many passes in a row failed to beat it.
function Scan.Step(session, db, api, now)
    if session.phase ~= "reading" then
        return
    end
    local pass = session.pass
    if not pass then
        return
    end
    if type(api.GetReplicateItemInfo) ~= "function" then
        return
    end

    local endIndex = pass.next + Scan.ROWS_PER_FRAME - 1
    if endIndex > pass.last then
        endIndex = pass.last
    end

    for index = pass.next, endIndex do
        local itemID, count, buyoutPrice, hasAllInfo = readRow(api, index)
        if type(itemID) == "number" and itemID > 0 and hasAllInfo == true then
            pass.answered = pass.answered + 1
        end
        if type(itemID) == "number" and itemID > 0 and hasAllInfo ~= false then
            pass.readable = pass.readable + 1
        end
        if type(itemID) == "number" and itemID > 0
            and type(count) == "number" and count > 0
            and type(buyoutPrice) == "number" and buyoutPrice > 0
            and hasAllInfo ~= false then
            pass.rows[#pass.rows + 1] = { itemID = itemID, count = count, buyoutPrice = buyoutPrice }
        end
    end

    pass.next = endIndex + 1

    -- The pass is done when the last index has been read (next > last).
    if pass.next <= pass.last then
        return
    end

    -- A superseded pass: a wave with a different positive total arrived
    -- mid-pass. Discard without merging and start a new pass over the
    -- different total.
    if session.latestTotal and session.latestTotal > 0 and session.latestTotal ~= pass.total then
        resetProgress(session)
        session.pass = newPass(session.latestTotal)
        return
    end

    -- Pass finished normally. Merge once at the end.
    local complete = pass.total > 0 and pass.answered >= pass.total
    local prices = Market.UnitPricesFromRows(pass.rows)
    if #pass.rows > 0 or complete then
        Market.MergePrices(db, prices, now, complete)
    end

    -- Count distinct item ids for the message.
    local itemCount = 0
    for _ in pairs(prices) do
        itemCount = itemCount + 1
    end

    session.lastTotal = pass.total
    session.itemCount = itemCount
    session.partial = not complete

    -- Score the pass against this total's best, so unchanged-total
    -- retries stop once they stop improving.
    local score = pass.answered + pass.readable
    if session.best == nil or score > session.best then
        session.best = score
        session.idle = 0
    else
        session.idle = (session.idle or 0) + 1
    end

    local delivered = complete
        or (pass.total > 0 and pass.readable >= pass.total * Market.DELIVERED_SHARE)
    if delivered then
        db.replicateDelivered = now
    end

    -- An undelivered pass a wave followed can be worth repeating over
    -- the same total: rows may have become readable since, and reading
    -- an unloaded row can itself make the client fire another wave. The
    -- retry is bounded by the idle count.
    if not complete and pass.waved and session.idle < Scan.MAX_IDLE_PASSES then
        session.pass = newPass(pass.total)
        session.phase = "reading"
        return
    end

    if delivered then
        session.phase = "done"
        session.endedAt = now
    else
        session.phase = "waiting"
        session.waitStart = now
    end
end

-- Cancel stops the reader mid-flight. Merges any rows already read
-- with complete = false. Does not set replicateDelivered.
function Scan.Cancel(session, db, now)
    if session.phase ~= "waiting" and session.phase ~= "reading" then
        return
    end
    session.requestOpen = false

    local itemCount = 0
    if session.phase == "reading" and session.pass and #session.pass.rows > 0 then
        local prices = Market.UnitPricesFromRows(session.pass.rows)
        Market.MergePrices(db, prices, now, false)
        for _ in pairs(prices) do
            itemCount = itemCount + 1
        end
    end

    -- The message count must not drop below what an earlier pass of
    -- this same request already merged.
    if type(session.itemCount) == "number" and session.itemCount > itemCount then
        itemCount = session.itemCount
    end
    session.phase = "stopped"
    session.endedAt = now
    session.itemCount = itemCount
    db.replicateCancelled = now
end

-- Close behaves like Cancel when waiting or reading; otherwise it
-- resets to idle.
function Scan.Close(session, db, now)
    if session.phase == "waiting" or session.phase == "reading" then
        Scan.Cancel(session, db, now)
    else
        session.requestOpen = false
        session.phase = "idle"
    end
end

-- Build a view table for drawing the bar. numberText is an optional
-- formatting function for large numbers; defaults to tostring.
function Scan.View(session, db, now, numberText)
    if type(numberText) ~= "function" then
        numberText = tostring
    end

    local function cooldownView()
        local left = Scan.CooldownLeft(db, now)
        if left then
            local minutes = math.ceil(left / 60)
            if minutes < 1 then
                minutes = 1
            end
            local age
            if type(db) == "table" and type(db.replicateDelivered) == "number" then
                age = Market.AgeText(now, db.replicateDelivered)
                age = "Prices from " .. (age or "just now") .. ". "
            else
                age = ""
            end
            return {
                state = "cooldown",
                text = age .. "Next scan in " .. minutes .. " min.",
                progress = 0,
                buttonText = "Scan prices",
                buttonEnabled = false,
            }
        end
        return nil
    end

    if session.phase == "waiting" then
        local elapsed = now - session.waitStart
        if elapsed < 0 then
            elapsed = 0
        end
        local minutes = math.floor(elapsed / 60)
        local seconds = elapsed % 60
        local timeStr = minutes .. ":" .. string.format("%02d", seconds)
        return {
            state = "waiting",
            text = "Waiting for the auction house price list (" .. timeStr .. ")",
            progress = 0,
            elapsed = elapsed,
            buttonText = "Cancel",
            buttonEnabled = true,
        }
    end

    if session.phase == "reading" then
        local pass = session.pass
        local total = pass and pass.total or 0
        local read = pass and pass.next or 0
        if read > total then
            read = total
        end
        local progress = total > 0 and read / total or 0
        return {
            state = "reading",
            text = "Reading prices " .. numberText(read) .. " of " .. numberText(total),
            progress = progress,
            buttonText = "Cancel",
            buttonEnabled = true,
        }
    end

    if session.phase == "done" then
        local endedAt = session.endedAt
        if endedAt and now - endedAt < Scan.MESSAGE_SECONDS then
            return {
                state = "done",
                text = "Prices updated for " .. numberText(session.itemCount or 0) .. " items",
                progress = 1,
                buttonText = "Scan prices",
                buttonEnabled = Scan.CooldownLeft(db, now) == nil,
            }
        end
    end

    if session.phase == "stopped" then
        local endedAt = session.endedAt
        if endedAt and now - endedAt < Scan.MESSAGE_SECONDS then
            local text
            if session.itemCount and session.itemCount > 0 then
                text = "Stopped. Kept prices for " .. numberText(session.itemCount) .. " items."
            else
                text = "Stopped. No prices read."
            end
            return {
                state = "stopped",
                text = text,
                progress = 0,
                buttonText = "Scan prices",
                buttonEnabled = Scan.CooldownLeft(db, now) == nil,
            }
        end
    end

    -- Fall through: idle, or a done/stopped message that expired.
    local cd = cooldownView()
    if cd then
        return cd
    end

    -- Idle
    local text
    if type(db) == "table" and type(db.replicateDelivered) == "number" then
        local age = Market.AgeText(now, db.replicateDelivered)
        text = "Prices from " .. (age or "just now")
    else
        text = "No prices yet"
    end
    return {
        state = "idle",
        text = text,
        progress = 0,
        buttonText = "Scan prices",
        buttonEnabled = true,
    }
end

-- Globals are read lazily so loading this file never calls the client
-- API, and so tests can run before any of these exist.
local function buildApi()
    local auctionHouse = _G.C_AuctionHouse or {}
    return {
        ReplicateItems = auctionHouse.ReplicateItems,
        GetNumReplicateItems = auctionHouse.GetNumReplicateItems,
        GetReplicateItemInfo = auctionHouse.GetReplicateItemInfo,
        GetProfessions = _G.GetProfessions,
        GetProfessionInfo = _G.GetProfessionInfo,
        UnitGUID = _G.UnitGUID,
        time = _G.time,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = Market.EnsureDB(_G.MehloMarketDB)
        _G.MehloMarketDB = ns.db
    end
    return ns.db
end

-- Click wrapper: uses the real client. Waiting or reading cancels;
-- otherwise starts.
function Scan.Click()
    local api = buildApi()
    local db = currentDB()
    local now = type(api.time) == "function" and api.time() or 0

    if Scan.session.phase == "waiting" or Scan.session.phase == "reading" then
        Scan.Cancel(Scan.session, db, now)
    else
        Scan.Start(Scan.session, db, api, now)
    end
end

-- Tick wrapper: steps the reader and returns a view. numberText uses
-- the client's own formatting when available.
function Scan.Tick()
    local api = buildApi()
    local db = currentDB()
    local now = type(api.time) == "function" and api.time() or 0

    Scan.Step(Scan.session, db, api, now)

    local numberText = type(_G.BreakUpLargeNumbers) == "function"
        and _G.BreakUpLargeNumbers or tostring
    return Scan.View(Scan.session, db, now, numberText)
end

-- Opening the auction house shows the scan bar (read only: nothing is
-- bought, bid, posted or cancelled here). The update event later
-- delivers the snapshot through the session reader.
local function handleEvent(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName == ADDON_NAME then
            currentDB()
        end
        return
    end
    if event == "AUCTION_HOUSE_SHOW" then
        if type(ns.ScanBar) == "table" and type(ns.ScanBar.Show) == "function" then
            ns.ScanBar.Show()
        end
        return
    end
    if event == "REPLICATE_ITEM_LIST_UPDATE" then
        local api = buildApi()
        local now = type(api.time) == "function" and api.time() or 0
        Scan.OnWave(Scan.session, api, now)
        return
    end
    if event == "AUCTION_HOUSE_CLOSED" then
        local api = buildApi()
        local db = currentDB()
        local now = type(api.time) == "function" and api.time() or 0
        Scan.Close(Scan.session, db, now)
        return
    end
    if event == "PLAYER_LOGIN" or event == "SKILL_LINES_CHANGED" then
        Scan.RecordEnchanting(currentDB(), buildApi())
        return
    end
end

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "SKILL_LINES_CHANGED",
    "AUCTION_HOUSE_SHOW",
    "REPLICATE_ITEM_LIST_UPDATE",
    "AUCTION_HOUSE_CLOSED",
}

local frame = CreateFrame("Frame")
for index = 1, #REGISTERED_EVENTS do
    frame:RegisterEvent(REGISTERED_EVENTS[index])
end
frame:SetScript("OnEvent", handleEvent)