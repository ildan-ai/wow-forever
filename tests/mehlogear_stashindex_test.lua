local _ = ...

-- Stash-side index tests for MehloGear/StashIndex.lua: target and
-- partner selection, which stashed holdings become candidates, gain
-- extraction, per-slot ranking with the cap, and Build over targets.

local gearNs = {}
for _, file in ipairs({ "Data.lua", "Tooltip.lua", "StashIndex.lua" }) do
    local chunk = loadfile("MehloGear/" .. file)
    assert(chunk, "cannot load MehloGear/" .. file)
    chunk("MehloGear", gearNs)
end
local StashIndex = gearNs.StashIndex

local tests = {}

local TAR = "Player-100-0000000A"
local BANK = "Player-100-0000000B"
local AAA = "Player-100-0000000C"
local OTHER = "Player-200-0000000D"
local ALLI = "Player-100-0000000E"

local function characterRecord(guid, name, faction)
    return {
        guid = guid,
        name = name,
        faction = faction or "Horde",
        class = "WARRIOR",
        level = 30,
        slots = {},
    }
end

local function makeCtx(overrides)
    local ctx = {
        characters = {
            [TAR] = characterRecord(TAR, "Tar"),
            [BANK] = characterRecord(BANK, "Bank Alt"),
            [AAA] = characterRecord(AAA, "Aaa Alt"),
            [OTHER] = characterRecord(OTHER, "Zug Other"),
            [ALLI] = characterRecord(ALLI, "Baa Ally", "Alliance"),
        },
        holdings = {},
        recipes = {},
        now = 1000000,
        judgeCalls = {},
        requested = {},
        facts = {},
        verdicts = {},
    }
    ctx.characters[TAR].surname = "Thunderhorn"

    ctx.itemFacts = function(itemID, link)
        return ctx.facts[itemID]
    end
    ctx.request = function(itemID)
        ctx.requested[#ctx.requested + 1] = itemID
    end
    ctx.itemName = function(itemID)
        return "Item" .. itemID
    end
    ctx.judge = function(record, item)
        ctx.judgeCalls[#ctx.judgeCalls + 1] = {
            guid = record.guid,
            itemID = item.itemID,
            link = item.link,
            equipLoc = item.equipLoc,
            minLevel = item.minLevel,
            classID = item.classID,
            subclassID = item.subclassID,
            record = record,
        }
        local entry = ctx.verdicts[record.guid .. ":" .. item.itemID]
        if not entry then
            return nil
        end
        return entry, entry.at
    end

    if overrides then
        for k, v in pairs(overrides) do
            ctx[k] = v
        end
    end
    return ctx
end

local function put(ctx, guid, place, itemID, isBound, link)
    local h = ctx.holdings[guid]
    if not h then
        h = { lastSeen = nil, items = {} }
        ctx.holdings[guid] = h
    end
    h.items[#h.items + 1] = {
        itemID = itemID,
        link = link,
        count = 1,
        isBound = isBound,
        place = place,
    }
end

local function addFact(ctx, itemID, overrides)
    local f = {
        link = "[I" .. itemID .. "]",
        equipLoc = "INVTYPE_CHEST",
        minLevel = 10,
        classID = 4,
        subclassID = 3,
    }
    if overrides then
        for k, v in pairs(overrides) do
            f[k] = v
        end
    end
    ctx.facts[itemID] = f
end

local function targetsOf(ctx)
    return StashIndex.Targets(ctx.characters)
end

local function findTarget(targets, guid)
    for _, t in ipairs(targets) do
        if t.guid == guid then
            return t
        end
    end
    return nil
end

-- Compare every candidate field one by one.
local function eqCand(assert_eq, c, exp, msg)
    assert_eq(c.kind, exp.kind, msg .. " kind")
    assert_eq(c.itemID, exp.itemID, msg .. " itemID")
    assert_eq(c.link, exp.link, msg .. " link")
    assert_eq(c.gain, exp.gain, msg .. " gain")
    assert_eq(c.atLevel, exp.atLevel, msg .. " atLevel")
    assert_eq(c.holderGuid, exp.holderGuid, msg .. " holderGuid")
    assert_eq(c.holderName, exp.holderName, msg .. " holderName")
    assert_eq(c.place, exp.place, msg .. " place")
    assert_eq(c.carried, exp.carried, msg .. " carried")
    assert_eq(c.age, exp.age, msg .. " age")
end

-- 1. Targets keeps valid characters only and sorts by name then guid.
function tests.TargetsValidAndSorted(_, assert_eq)
    local ctx = makeCtx()
    local chars = ctx.characters
    chars[5] = characterRecord("Player-100-0000000F", "Num Key")
    chars["Player-100-000000AA"] = {
        guid = "Player-100-0000000F",
        name = "Key Mismatch",
        faction = "Horde",
    }
    chars["Player-100-000000AB"] = {
        guid = "Creature-0-1",
        name = "Critter",
        faction = "Horde",
    }
    chars["Player-100-000000AC"] = {
        guid = "Player-100-000000AC",
        name = "Blank Fac",
        faction = "  ",
    }
    chars["Player-100-000000AD"] = {
        guid = "Player-100-000000AD",
        name = "No Fac",
    }
    chars["Player-100-000000AE"] = {
        guid = "Player-100-000000AE",
        faction = "Horde",
    }

    local targets = StashIndex.Targets(chars)
    assert_eq(#targets, 5, "five valid targets")
    assert_eq(targets[1].name, "Aaa Alt", "first is Aaa Alt")
    assert_eq(targets[2].name, "Baa Ally", "second is Baa Ally")
    assert_eq(targets[3].name, "Bank Alt", "third is Bank Alt")
    assert_eq(targets[4].name, "Tar Thunderhorn", "surname makes First Last")
    assert_eq(targets[5].name, "Zug Other", "fifth is Zug Other")

    assert_eq(targets[1].guid, AAA, "Aaa Alt guid")
    assert_eq(targets[1].record.name, "Aaa Alt", "Aaa Alt record")
    assert_eq(targets[1].server, "100", "Aaa Alt server")
    assert_eq(targets[1].faction, "Horde", "Aaa Alt faction")
    assert_eq(targets[4].guid, TAR, "Tar guid")
    assert_eq(targets[4].server, "100", "Tar server")
    assert_eq(targets[4].faction, "Horde", "Tar faction")
    assert_eq(targets[5].server, "200", "other server string")
    assert_eq(targets[2].faction, "Alliance", "alliance faction")

    local none = StashIndex.Targets(nil)
    assert_eq(type(none), "table", "non-table gives a table")
    assert_eq(next(none), nil, "non-table gives empty")
end

-- 2. A partner's unbound bag item becomes a stash candidate for Tar.
function tests.StashFromPartner(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 1)
    put(ctx, BANK, "bags", 1, false)
    ctx.verdicts[TAR .. ":1"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    local list = result[5]
    assert_eq(list and #list, 1, "one candidate in slot 5")
    eqCand(assert_eq, list[1], {
        kind = "stash",
        itemID = 1,
        link = "[I1]",
        gain = 0.08,
        atLevel = nil,
        holderGuid = BANK,
        holderName = "Bank Alt",
        place = "bags",
        carried = false,
        age = nil,
    }, "stash candidate")

    assert_eq(#ctx.judgeCalls, 1, "judge called once")
    local call = ctx.judgeCalls[1]
    assert_eq(call.guid, TAR, "judged for Tar")
    assert_eq(call.itemID, 1, "judge itemID")
    assert_eq(call.link, "[I1]", "judge link from facts")
    assert_eq(call.equipLoc, "INVTYPE_CHEST", "judge equipLoc")
    assert_eq(call.minLevel, 10, "judge minLevel")
    assert_eq(call.classID, 4, "judge classID")
    assert_eq(call.subclassID, 3, "judge subclassID")
    assert_eq(call.record.name, "Tar", "judge record is Tar's")
end

-- 3. A holding's own link wins over the facts link.
function tests.HoldingLinkWins(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 1)
    put(ctx, BANK, "bags", 1, false, "[Held]")
    ctx.verdicts[TAR .. ":1"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5][1].link, "[Held]", "candidate keeps holding link")
    assert_eq(ctx.judgeCalls[1].link, "[Held]", "judge saw holding link")
end

-- 4. Bound or unknown-bound partner items never move; the holder's own
-- copies always count.
function tests.BoundRulesByHolder(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 10)
    addFact(ctx, 11)
    put(ctx, BANK, "bags", 10, nil)
    put(ctx, BANK, "bags", 11, true)
    ctx.verdicts[TAR .. ":10"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    ctx.verdicts[TAR .. ":11"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(next(result), nil, "partner bound items are not candidates")
    assert_eq(#ctx.judgeCalls, 0, "judge not called for bound partner items")

    put(ctx, TAR, "bags", 10, true)
    put(ctx, TAR, "bags", 11, true)
    result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 2, "own items are candidates")
    assert_eq(result[5][1].carried, true, "own item carried")
    assert_eq(result[5][2].carried, true, "own bound item carried")
    assert_eq(result[5][1].holderName, "Tar Thunderhorn", "holder is Tar")
end

-- 5. Other-server and other-faction partners are ignored entirely.
function tests.OtherServerFactionIgnored(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 20)
    addFact(ctx, 21)
    put(ctx, OTHER, "bags", 20, false)
    put(ctx, ALLI, "bags", 21, false)
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(next(result), nil, "no candidates from other server/faction")
    assert_eq(#ctx.judgeCalls, 0, "judge never called")
end

-- 6. Uncached and non-equippable items are skipped; uncached items are
-- requested once no matter how many partners hold them.
function tests.UncachedAndUnequippable(_, assert_eq)
    local ctx = makeCtx()
    put(ctx, BANK, "bags", 1, false)
    put(ctx, AAA, "bags", 1, false)
    addFact(ctx, 2, { equipLoc = "" })
    put(ctx, BANK, "bags", 2, false)
    addFact(ctx, 3, { equipLoc = "INVTYPE_BAG" })
    put(ctx, BANK, "bags", 3, false)
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(next(result), nil, "no candidates")
    assert_eq(#ctx.judgeCalls, 0, "judge never called")
    assert_eq(#ctx.requested, 1, "requested exactly once")
    assert_eq(ctx.requested[1], 1, "requested the uncached itemID")
end

-- 7. Non-upgrade or malformed verdicts give nothing; atLevel carries over.
function tests.VerdictFilteringAndAtLevel(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 70)
    addFact(ctx, 71)
    addFact(ctx, 72)
    addFact(ctx, 73)
    addFact(ctx, 74)
    put(ctx, BANK, "bags", 70, false)
    put(ctx, BANK, "bags", 71, false)
    put(ctx, BANK, "bags", 72, false)
    put(ctx, BANK, "bags", 73, false)
    put(ctx, BANK, "bags", 74, false)
    ctx.verdicts[TAR .. ":70"] = { verdict = "not", slot = 5, percent = 0.5 }
    ctx.verdicts[TAR .. ":71"] = { verdict = "unknown", slot = 5, percent = 0.5 }
    ctx.verdicts[TAR .. ":73"] = { verdict = "upgrade", percent = 0.1 }
    ctx.verdicts[TAR .. ":74"] = { verdict = "upgrade", slot = 5, percent = 0.1, at = 22 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 1, "only the upgrade survives")
    assert_eq(result[5][1].itemID, 74, "item 74 is the candidate")
    assert_eq(result[5][1].atLevel, 22, "atLevel carried onto candidate")
end

-- 8. The same link is deduped: the target's own copy wins, otherwise the
-- first partner in partner order wins.
function tests.DedupeByLink(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 1)
    put(ctx, TAR, "bags", 1, true)
    put(ctx, BANK, "bank", 1, false)
    ctx.verdicts[TAR .. ":1"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 1, "own copy beats partner copy")
    assert_eq(result[5][1].carried, true, "kept copy is the carried one")
    assert_eq(result[5][1].holderName, "Tar Thunderhorn", "kept holder is Tar")

    local ctx2 = makeCtx()
    addFact(ctx2, 2)
    addFact(ctx2, 3)
    put(ctx2, BANK, "bags", 2, false, "[D]")
    put(ctx2, AAA, "bags", 3, false, "[D]")
    ctx2.verdicts[TAR .. ":2"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    ctx2.verdicts[TAR .. ":3"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    local targets2 = targetsOf(ctx2)

    local result2 = StashIndex.ForTarget(ctx2, findTarget(targets2, TAR), targets2)
    assert_eq(result2[5] and #result2[5], 1, "one candidate across partners")
    assert_eq(result2[5][1].holderName, "Aaa Alt", "first partner in order wins")
end

-- 9. Bank age comes from the holder's lastSeen, only for bank items.
function tests.BankAge(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 30)
    addFact(ctx, 31)
    addFact(ctx, 32)
    addFact(ctx, 33)
    put(ctx, BANK, "bank", 30, false)
    put(ctx, BANK, "bags", 31, false)
    put(ctx, BANK, "bank", 32, false)
    put(ctx, BANK, "bank", 33, false)
    ctx.verdicts[TAR .. ":30"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    ctx.verdicts[TAR .. ":31"] = { verdict = "upgrade", slot = 6, percent = 0.08 }
    ctx.verdicts[TAR .. ":32"] = { verdict = "upgrade", slot = 7, percent = 0.08 }
    ctx.verdicts[TAR .. ":33"] = { verdict = "upgrade", slot = 8, percent = 0.08 }
    local targets = targetsOf(ctx)
    local tar = findTarget(targets, TAR)

    ctx.holdings[BANK].lastSeen = 999000
    local result = StashIndex.ForTarget(ctx, tar, targets)
    assert_eq(result[5][1].age, 1000, "bank age is now minus lastSeen")
    assert_eq(result[6][1].age, nil, "bags items have no age")

    ctx.holdings[BANK].lastSeen = nil
    result = StashIndex.ForTarget(ctx, tar, targets)
    assert_eq(result[7][1].age, nil, "nil lastSeen gives nil age")

    ctx.holdings[BANK].lastSeen = 1000500
    result = StashIndex.ForTarget(ctx, tar, targets)
    assert_eq(result[8][1].age, nil, "future lastSeen gives nil age")
end

-- 9b. Bank scan age comes from the holder's bankScannedAt, only for bank items.
function tests.BankScanAge(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 34)
    addFact(ctx, 35)
    addFact(ctx, 36)
    addFact(ctx, 37)
    put(ctx, BANK, "bank", 34, false)
    put(ctx, BANK, "bags", 35, false)
    put(ctx, BANK, "bank", 36, false)
    put(ctx, BANK, "bank", 37, false)
    ctx.verdicts[TAR .. ":34"] = { verdict = "upgrade", slot = 5, percent = 0.08 }
    ctx.verdicts[TAR .. ":35"] = { verdict = "upgrade", slot = 6, percent = 0.08 }
    ctx.verdicts[TAR .. ":36"] = { verdict = "upgrade", slot = 7, percent = 0.08 }
    ctx.verdicts[TAR .. ":37"] = { verdict = "upgrade", slot = 8, percent = 0.08 }
    local targets = targetsOf(ctx)
    local tar = findTarget(targets, TAR)

    ctx.holdings[BANK].bankScannedAt = 990000
    local result = StashIndex.ForTarget(ctx, tar, targets)
    assert_eq(result[5][1].bankAge, 10000, "bank scan age is now minus bankScannedAt")
    assert_eq(result[6][1].bankAge, nil, "bags items have no bank scan age")

    ctx.holdings[BANK].bankScannedAt = nil
    result = StashIndex.ForTarget(ctx, tar, targets)
    assert_eq(result[7][1].bankAge, nil, "no scan time gives nil bankAge")

    ctx.holdings[BANK].bankScannedAt = 1000500
    result = StashIndex.ForTarget(ctx, tar, targets)
    assert_eq(result[8][1].bankAge, nil, "future scan time gives nil bankAge")
end

-- 10. A nil gain ranks first (treated as infinity) in its slot.
function tests.NilGainRanksFirst(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 40)
    addFact(ctx, 41)
    put(ctx, BANK, "bags", 40, false)
    put(ctx, BANK, "bags", 41, false)
    ctx.verdicts[TAR .. ":40"] = { verdict = "upgrade", slot = 5, percent = nil }
    ctx.verdicts[TAR .. ":41"] = { verdict = "upgrade", slot = 5, percent = 0.5 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 2, "two candidates")
    assert_eq(result[5][1].itemID, 40, "nil gain ranks first")
    assert_eq(result[5][1].gain, nil, "nil gain stays nil")
    assert_eq(result[5][2].gain, 0.5, "second has gain 0.5")
end

-- 11. Ranking is by gain descending with a cap of three per slot; ties
-- break by holderName then itemID.
function tests.RankingAndCap(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 50)
    addFact(ctx, 51)
    addFact(ctx, 52)
    addFact(ctx, 53)
    addFact(ctx, 55)
    addFact(ctx, 56)
    put(ctx, BANK, "bags", 50, false)
    put(ctx, BANK, "bags", 51, false)
    put(ctx, BANK, "bags", 52, false)
    put(ctx, AAA, "bags", 53, false)
    put(ctx, BANK, "bags", 55, false)
    put(ctx, AAA, "bags", 56, false)
    ctx.verdicts[TAR .. ":50"] = { verdict = "upgrade", slot = 5, percent = 0.10 }
    ctx.verdicts[TAR .. ":51"] = { verdict = "upgrade", slot = 5, percent = 0.30 }
    ctx.verdicts[TAR .. ":52"] = { verdict = "upgrade", slot = 5, percent = 0.20 }
    ctx.verdicts[TAR .. ":53"] = { verdict = "upgrade", slot = 5, percent = 0.25 }
    ctx.verdicts[TAR .. ":55"] = { verdict = "upgrade", slot = 5, percent = 0.05 }
    ctx.verdicts[TAR .. ":56"] = { verdict = "upgrade", slot = 5, percent = 0.20 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 3, "cap keeps three")
    assert_eq(result[5][1].gain, 0.30, "first gain 0.30")
    assert_eq(result[5][2].gain, 0.25, "second gain 0.25")
    assert_eq(result[5][3].gain, 0.20, "third gain 0.20")
    assert_eq(result[5][3].itemID, 56, "gain tie goes to Aaa Alt first")
    assert_eq(result[5][3].holderName, "Aaa Alt", "tie holder name ascending")

    local ctx2 = makeCtx()
    addFact(ctx2, 60)
    addFact(ctx2, 61)
    put(ctx2, AAA, "bags", 61, false)
    put(ctx2, AAA, "bags", 60, false)
    ctx2.verdicts[TAR .. ":60"] = { verdict = "upgrade", slot = 5, percent = 0.20 }
    ctx2.verdicts[TAR .. ":61"] = { verdict = "upgrade", slot = 5, percent = 0.20 }
    local targets2 = targetsOf(ctx2)

    local result2 = StashIndex.ForTarget(ctx2, findTarget(targets2, TAR), targets2)
    assert_eq(result2[5][1].itemID, 60, "same holder tie goes to lower itemID")
    assert_eq(result2[5][2].itemID, 61, "then the higher itemID")
end

-- 12. Wearable-now candidates (atLevel nil) rank ahead of future-level ones,
-- so the cap of three never drops one for a future-level candidate even when
-- its gain is smaller.
function tests.WearableNowSurvivesTheCap(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 60)
    addFact(ctx, 61)
    addFact(ctx, 62)
    addFact(ctx, 63)
    put(ctx, BANK, "bags", 60, false)
    put(ctx, BANK, "bags", 61, false)
    put(ctx, BANK, "bags", 62, false)
    put(ctx, BANK, "bags", 63, false)
    ctx.verdicts[TAR .. ":60"] = { verdict = "upgrade", slot = 5, percent = 0.40, at = 22 }
    ctx.verdicts[TAR .. ":61"] = { verdict = "upgrade", slot = 5, percent = 0.35, at = 24 }
    ctx.verdicts[TAR .. ":62"] = { verdict = "upgrade", slot = 5, percent = 0.30, at = 25 }
    ctx.verdicts[TAR .. ":63"] = { verdict = "upgrade", slot = 5, percent = 0.05 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 3, "cap keeps three")
    assert_eq(result[5][1].itemID, 63, "the wearable-now item ranks first despite the smallest gain")
    assert_eq(result[5][1].atLevel == nil, true)
    assert_eq(result[5][2].itemID, 60, "future-level items follow by gain")
    assert_eq(result[5][3].itemID == 61, true)
end

-- 13. A slot with only future-level candidates still lists them (the hover
-- needs them); only the glow ignores them.
function tests.FutureLevelOnlySlotKeepsItsCandidates(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 70)
    put(ctx, BANK, "bags", 70, false)
    ctx.verdicts[TAR .. ":70"] = { verdict = "upgrade", slot = 5, percent = 0.2, at = 22 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 1, "future-level candidate stays listed")
    assert_eq(result[5][1].atLevel, 22, "atLevel preserved")
end

-- 14. Verdicts file candidates under their own slot numbers.
function tests.TwoSlots(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 80)
    addFact(ctx, 81)
    put(ctx, BANK, "bags", 80, false)
    put(ctx, BANK, "bags", 81, false)
    ctx.verdicts[TAR .. ":80"] = { verdict = "upgrade", slot = 5, percent = 0.2 }
    ctx.verdicts[TAR .. ":81"] = { verdict = "upgrade", slot = 6, percent = 0.3 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[5] and #result[5], 1, "slot 5 has one")
    assert_eq(result[5][1].itemID, 80, "slot 5 item")
    assert_eq(result[6] and #result[6], 1, "slot 6 has one")
    assert_eq(result[6][1].itemID, 81, "slot 6 item")
    assert_eq(result[7], nil, "slot 7 absent")
end

-- 13. Build gives every target an entry; empty ones stay empty and
-- partners do not leak across servers.
function tests.BuildPerTarget(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 1)
    put(ctx, BANK, "bags", 1, false)
    ctx.verdicts[TAR .. ":1"] = { verdict = "upgrade", slot = 5, percent = 0.08 }

    local build = StashIndex.Build(ctx)
    assert_eq(type(build[TAR]), "table", "Tar gets an entry")
    assert_eq(build[TAR][5] and #build[TAR][5], 1, "Tar has its candidate")
    assert_eq(build[TAR][5][1].itemID, 1, "Tar's candidate item")

    assert_eq(type(build[BANK]), "table", "Bank Alt gets an entry")
    assert_eq(next(build[BANK]), nil, "Bank Alt entry is empty")

    assert_eq(type(build[OTHER]), "table", "other server gets an entry")
    assert_eq(next(build[OTHER]), nil, "other server entry is empty")

    assert_eq(type(build[ALLI]), "table", "alliance gets an entry")
    assert_eq(next(build[ALLI]), nil, "alliance entry is empty")
end

-- 14. The exported rank constants.
function tests.RankConstants(_, assert_eq)
    assert_eq(StashIndex.MAX_PER_SLOT, 3, "MAX_PER_SLOT is 3")
    assert_eq(StashIndex.CRAFT_CLOSE, 0.10, "CRAFT_CLOSE is 0.10")
end

-- 15. A surname stored as the empty string must not leave a trailing
-- space in the target's display name.

function tests.EmptySurnameGivesNoTrailingSpace(_, assert_eq)
    local ctx = makeCtx()
    ctx.characters[TAR].name = "Mehl"
    ctx.characters[TAR].surname = ""
    local targets = targetsOf(ctx)
    local tar = findTarget(targets, TAR)
    assert_eq(tar.name, "Mehl", "an empty surname leaves the first name alone")
end

return tests
