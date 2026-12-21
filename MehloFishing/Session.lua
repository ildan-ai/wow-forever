local _, ns = ...

local Session = {}

-- The memory only session the "This session" tab shows. It is never saved, so
-- a reload always starts with no session at all. A session begins with the
-- first pole on; it ends when the zone changes or when SESSION_IDLE_SECONDS
-- pass with no catch, and after it ends the next pole on or catch opens a new
-- one. Putting the pole off and on again does not end it, so the whole rule
-- lives in Ended below and every other function only calls it.

-- Fields holding the current session while it lives: startedAt is the second
-- it began, zone the zone name it began in, poleOnKnown true only when the
-- pole opened it, counts maps each item id to how many were caught and
-- lastActivity is the second of the most recent catch. There is no session
-- yet until one of these writes runs.
local startedAt
local zone
local poleOnKnown
local counts
local lastActivity

-- One decision for whether the running session has ended: true when a session
-- exists and either its zone differs from the zone now asked about or enough
-- idle time passed without a catch, where idle time runs from the last catch,
-- or from the start when nothing was caught. False when there is no session.
-- Keeping the rule here alone means a change to it touches one place only.
function Session.Ended(zoneAsk, now)
    if type(startedAt) ~= "number" then
        return false
    end
    local activity = lastActivity
    if type(activity) ~= "number" then
        activity = startedAt
    end
    if type(zone) == "string" and zone ~= "" then
        if type(zoneAsk) == "string" and zone ~= zoneAsk then
            return true
        end
    end
    if type(now) ~= "number" then
        return false
    end
    return now - activity > ns.Data.SESSION_IDLE_SECONDS
end

-- Start the session when there is none left: the given moment becomes the
-- start, the zone the session zone, poleOnKnown marks that the pole opened it
-- and the counts begin empty. An active session keeps everything it holds.
function Session.PoleOn(zoneStart, now)
    if type(startedAt) == "number" and not Session.Ended(zoneStart, now) then
        return
    end
    startedAt = now
    zone = zoneStart
    poleOnKnown = true
    counts = {}
    lastActivity = nil
end

-- Add one catch to the running session and say whether the session had no
-- catch before this call: true on the first catch of a session even when the
-- pole already opened it, so the caller can count one session per zone, false
-- on a later one. Every argument is checked first and a bad call leaves the
-- session untouched. A missing or ended session is started first, with
-- poleOnKnown false because no pole opened it. Then the count grows and the
-- last activity moves to now.
function Session.Add(zoneArg, itemID, count, now)
    if type(zoneArg) ~= "string" or zoneArg == "" then
        return false
    end
    if type(itemID) ~= "number" or itemID ~= math.floor(itemID) or itemID <= 0 then
        return false
    end
    if type(count) ~= "number" or count ~= math.floor(count) or count < 1 then
        return false
    end
    if type(now) ~= "number" then
        return false
    end
    if type(startedAt) ~= "number" or Session.Ended(zoneArg, now) then
        startedAt = now
        zone = zoneArg
        poleOnKnown = false
        counts = {}
        lastActivity = nil
    end
    local firstCatch = lastActivity == nil
    counts[itemID] = (counts[itemID] or 0) + count
    lastActivity = now
    return firstCatch
end

-- Clear every field when Ended reports the session over, so a round trip
-- through another zone cannot bring it back. Returns true only when a
-- session was dropped, false when nothing changed.
function Session.Observe(zoneAsk, now)
    if not Session.Ended(zoneAsk, now) then
        return false
    end
    startedAt = nil
    zone = nil
    poleOnKnown = nil
    counts = nil
    lastActivity = nil
    return true
end

-- Hand out the live session for display: nil when there is none or it has
-- ended. Otherwise a table built fresh on every call, sharing nothing with
-- the module state, so the caller may use it freely. Rows are sorted by count
-- descending with ties broken by item id ascending. fish is the sum of all
-- counts, zero and rows empty until the first catch.
function Session.Snapshot(zoneAsk, now)
    Session.Observe(zoneAsk, now)
    if type(startedAt) ~= "number" or Session.Ended(zoneAsk, now) then
        return nil
    end
    local rows = {}
    for itemID, count in pairs(counts or {}) do
        rows[#rows + 1] = { itemID = itemID, count = count }
    end
    table.sort(rows, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.itemID < b.itemID
    end)
    local fish = 0
    for index = 1, #rows do
        fish = fish + rows[index].count
    end
    return {
        startedAt = startedAt,
        poleOnKnown = poleOnKnown and true or false,
        zone = zone,
        fish = fish,
        rows = rows,
    }
end

ns.Session = Session