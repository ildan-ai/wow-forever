local _ = ...

-- Craft-side index tests for MehloGear/StashIndex.lua: which recipes
-- become craft candidates, the binding rules on the output, judging and
-- verdict filtering, dedupe by output item, ordering against stash
-- candidates with the per-slot cap, and material summaries for the
-- candidates that survive the cap.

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
        names = {},
        nameCalls = {},
    }
    ctx.characters[TAR].surname = "Thunderhorn"

    ctx.itemFacts = function(itemID, link)
        return ctx.facts[itemID]
    end
    ctx.request = function(itemID)
        ctx.requested[#ctx.requested + 1] = itemID
    end
    ctx.itemName = function(itemID)
        ctx.nameCalls[#ctx.nameCalls + 1] = itemID
        return ctx.names[itemID]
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

local function learn(ctx, guid, outID, reagents)
    local list = ctx.recipes[guid]
    if not list then
        list = {}
        ctx.recipes[guid] = list
    end
    list[#list + 1] = { out = outID, reagents = reagents }
end

-- Give the just-added holding a count other than the default of one.
local function putCount(ctx, guid, place, itemID, isBound, count)
    put(ctx, guid, place, itemID, isBound)
    ctx.holdings[guid].items[#ctx.holdings[guid].items].count = count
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

-- 1. The target's own recipe becomes a craft candidate carrying the
-- output's identity, and the judge saw the facts link and the target's
-- record.
function tests.CraftCandidateShape(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 100, { bindType = 2 })
    learn(ctx, TAR, 100, nil)
    ctx.verdicts[TAR .. ":100"] = { verdict = "upgrade", slot = 6, percent = 0.12 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    local list = result[6]
    assert_eq(list and #list, 1, "one candidate in slot 6")
    local c = list[1]
    assert_eq(c.kind, "craft", "kind is craft")
    assert_eq(c.itemID, 100, "candidate is the output item")
    assert_eq(c.link, "[I100]", "link comes from the facts")
    assert_eq(c.gain, 0.12, "gain is the verdict percent")
    assert_eq(c.atLevel, nil, "no at level")
    assert_eq(c.crafterGuid, TAR, "crafter guid")
    assert_eq(c.crafterName, "Tar Thunderhorn", "crafter display name")
    assert_eq(c.mats, nil, "no reagents means no mats")
    assert_eq(c.holderGuid, nil, "no holder guid on craft")
    assert_eq(c.holderName, nil, "no holder name on craft")
    assert_eq(c.place, nil, "no place on craft")
    assert_eq(c.carried, nil, "no carried on craft")
    assert_eq(c.age, nil, "no age on craft")

    assert_eq(#ctx.judgeCalls, 1, "judge called once")
    assert_eq(ctx.judgeCalls[1].link, "[I100]", "judge saw the facts link")
    assert_eq(ctx.judgeCalls[1].record.name, "Tar", "judge saw the target record")
end

-- 2. A partner's craft output must be transferable; soulbound or
-- unknown-binding outputs only count when the target crafts it itself.
function tests.BindingRules(_, assert_eq)
    local function judgedFor(ctx, itemID)
        for _, call in ipairs(ctx.judgeCalls) do
            if call.itemID == itemID then
                return true
            end
        end
        return false
    end
    local function craftCase(bindType, extraLearn)
        local ctx = makeCtx()
        if bindType == nil then
            addFact(ctx, 101)
        else
            addFact(ctx, 101, { bindType = bindType })
        end
        learn(ctx, BANK, 101, nil)
        if extraLearn then
            learn(ctx, TAR, 101, nil)
        end
        ctx.verdicts[TAR .. ":101"] = { verdict = "upgrade", slot = 6, percent = 0.2 }
        local targets = targetsOf(ctx)
        return StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets), ctx
    end

    local result, ctx = craftCase(1, false)
    assert_eq(next(result), nil, "bind-on-pickup partner craft is no candidate")
    assert_eq(judgedFor(ctx, 101), false, "soulbound partner craft is never judged")

    result, ctx = craftCase(nil, false)
    assert_eq(next(result), nil, "unknown binding partner craft is no candidate")
    assert_eq(judgedFor(ctx, 101), false, "unknown binding partner craft is never judged")

    result, ctx = craftCase(0, false)
    assert_eq(result[6] and #result[6], 1, "unbindable partner craft is a candidate")
    assert_eq(result[6][1].crafterName, "Bank Alt", "crafter is the partner")

    result, ctx = craftCase(2, false)
    assert_eq(result[6] and #result[6], 1, "boe partner craft is a candidate")
    assert_eq(result[6][1].crafterName, "Bank Alt", "crafter is the partner")

    result, ctx = craftCase(1, true)
    assert_eq(result[6] and #result[6], 1, "soulbound output counts for its crafter")
    assert_eq(result[6][1].crafterName, "Tar Thunderhorn", "crafter is the target")
end

-- 3. Uncached outputs are requested once no matter how many partners
-- know the recipe; unequippable outputs are skipped untouched.
function tests.UncachedAndUnequippable(_, assert_eq)
    local ctx = makeCtx()
    learn(ctx, BANK, 102, nil)
    learn(ctx, AAA, 102, nil)
    addFact(ctx, 103, { equipLoc = "" })
    learn(ctx, BANK, 103, nil)
    addFact(ctx, 104, { equipLoc = "INVTYPE_BAG" })
    learn(ctx, BANK, 104, nil)
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(next(result), nil, "no candidates")
    assert_eq(#ctx.judgeCalls, 0, "judge never called")
    assert_eq(#ctx.requested, 1, "uncached output requested exactly once")
    assert_eq(ctx.requested[1], 102, "requested the uncached output")
end

-- 4. Non-upgrade or malformed verdicts file nothing; an upgrade with a
-- slot carries its at level onto the candidate.
function tests.VerdictFiltering(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 130, { bindType = 2 })
    addFact(ctx, 131, { bindType = 2 })
    addFact(ctx, 132, { bindType = 2 })
    addFact(ctx, 133, { bindType = 2 })
    addFact(ctx, 134, { bindType = 2 })
    learn(ctx, BANK, 130, nil)
    learn(ctx, BANK, 131, nil)
    learn(ctx, BANK, 132, nil)
    learn(ctx, BANK, 133, nil)
    learn(ctx, BANK, 134, nil)
    ctx.verdicts[TAR .. ":130"] = { verdict = "not", slot = 6, percent = 0.5 }
    ctx.verdicts[TAR .. ":131"] = { verdict = "unknown", slot = 6, percent = 0.5 }
    ctx.verdicts[TAR .. ":133"] = { verdict = "upgrade", percent = 0.2 }
    ctx.verdicts[TAR .. ":134"] = { verdict = "upgrade", slot = 6, percent = 0.2, at = 22 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[6] and #result[6], 1, "only the slotted upgrade survives")
    assert_eq(result[6][1].itemID, 134, "item 134 is the candidate")
    assert_eq(result[6][1].atLevel, 22, "atLevel carried onto the candidate")
end

-- 5. The same output is deduped across crafters: the target's own
-- recipe wins, otherwise the first partner in partner order, and the
-- judge sees the output once per call.
function tests.DedupeByOutput(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 105, { bindType = 2 })
    learn(ctx, BANK, 105, nil)
    learn(ctx, AAA, 105, nil)
    ctx.verdicts[TAR .. ":105"] = { verdict = "upgrade", slot = 6, percent = 0.1 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[6] and #result[6], 1, "one candidate across crafters")
    assert_eq(result[6][1].crafterName, "Aaa Alt", "first partner in order wins")
    assert_eq(#ctx.judgeCalls, 1, "judge called once for the output")

    local ctx2 = makeCtx()
    addFact(ctx2, 105, { bindType = 2 })
    learn(ctx2, BANK, 105, nil)
    learn(ctx2, AAA, 105, nil)
    learn(ctx2, TAR, 105, nil)
    ctx2.verdicts[TAR .. ":105"] = { verdict = "upgrade", slot = 6, percent = 0.1 }
    local targets2 = targetsOf(ctx2)

    local result2 = StashIndex.ForTarget(ctx2, findTarget(targets2, TAR), targets2)
    assert_eq(result2[6] and #result2[6], 1, "still one candidate")
    assert_eq(result2[6][1].crafterName, "Tar Thunderhorn", "the target's recipe wins")
    assert_eq(#ctx2.judgeCalls, 1, "judge called once for the output")
end

-- 6. Crafters on another server or another faction are not partners,
-- so their recipes never surface and never reach the judge.
function tests.OtherServerFactionCrafters(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 140, { bindType = 0 })
    addFact(ctx, 141, { bindType = 0 })
    learn(ctx, OTHER, 140, nil)
    learn(ctx, ALLI, 141, nil)
    ctx.verdicts[TAR .. ":140"] = { verdict = "upgrade", slot = 6, percent = 0.5 }
    ctx.verdicts[TAR .. ":141"] = { verdict = "upgrade", slot = 6, percent = 0.5 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(next(result), nil, "no candidates from other server/faction crafters")
    assert_eq(#ctx.judgeCalls, 0, "judge never called")
end

-- 7. Material summaries count everything the crafter holds, list only
-- unbound copies other partners hold, grouped and sorted, and fall
-- back to a generated name while requesting the real one.
function tests.MatsCounting(_, assert_eq)
    local ctx = makeCtx()
    -- Facts for the reagent keep the stash side from requesting it.
    addFact(ctx, 200)
    addFact(ctx, 106, { bindType = 2 })
    learn(ctx, BANK, 106, { { id = 200, qty = 6 }, { id = 201, qty = 1 } })
    ctx.verdicts[TAR .. ":106"] = { verdict = "upgrade", slot = 6, percent = 0.2 }
    ctx.names[200] = "Medium Leather"

    putCount(ctx, BANK, "bags", 200, true, 3)
    putCount(ctx, BANK, "bank", 200, nil, 1)
    putCount(ctx, AAA, "bank", 200, false, 2)
    putCount(ctx, AAA, "bags", 200, true, 5)
    putCount(ctx, AAA, "bags", 200, nil, 3)
    putCount(ctx, TAR, "bags", 200, false, 7)
    putCount(ctx, OTHER, "bags", 200, false, 9)
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    local mats = result[6][1].mats
    assert_eq(type(mats), "table", "mats are a table")
    assert_eq(#mats, 2, "one entry per reagent")

    assert_eq(mats[1].id, 200, "first reagent id")
    assert_eq(mats[1].name, "Medium Leather", "known reagent name")
    assert_eq(mats[1].need, 6, "first reagent need is its qty")
    assert_eq(mats[1].have, 4, "crafter holds 3 bound in bags plus 1 in bank")
    assert_eq(#mats[1].elsewhere, 2, "two unbound groups elsewhere")
    assert_eq(mats[1].elsewhere[1].holderName, "Aaa Alt", "first group holder")
    assert_eq(mats[1].elsewhere[1].place, "bank", "first group place")
    assert_eq(mats[1].elsewhere[1].count, 2, "first group count")
    assert_eq(mats[1].elsewhere[2].holderName, "Tar Thunderhorn", "second group holder")
    assert_eq(mats[1].elsewhere[2].place, "bags", "second group place")
    assert_eq(mats[1].elsewhere[2].count, 7, "second group count")

    assert_eq(mats[2].id, 201, "second reagent id")
    assert_eq(mats[2].name, "item 201", "unknown reagent falls back to a name")
    assert_eq(mats[2].need, 1, "second reagent need is its qty")
    assert_eq(mats[2].have, 0, "nobody holds the unknown reagent")
    assert_eq(type(mats[2].elsewhere), "table", "elsewhere is a table")
    assert_eq(next(mats[2].elsewhere), nil, "elsewhere is empty")

    local seen201, seen200 = 0, 0
    for _, id in ipairs(ctx.requested) do
        if id == 201 then
            seen201 = seen201 + 1
        end
        if id == 200 then
            seen200 = seen200 + 1
        end
    end
    assert_eq(seen201, 1, "unknown reagent requested exactly once")
    assert_eq(seen200, 0, "known reagent never requested")
end

-- Without Mehlo Bags the holdings are unknown: the craft is still
-- offered but carries no mats line and no reagent names are looked up;
-- with known holdings the mats list returns.
function tests.MatsUnknownWithoutBags(_, assert_eq)
    local function setup()
        local ctx = makeCtx()
        addFact(ctx, 200)
        addFact(ctx, 106, { bindType = 2 })
        learn(ctx, BANK, 106, { { id = 200, qty = 6 }, { id = 201, qty = 1 } })
        ctx.verdicts[TAR .. ":106"] = { verdict = "upgrade", slot = 6, percent = 0.2 }
        ctx.names[200] = "Medium Leather"
        return ctx
    end

    local ctx = setup()
    ctx.holdingsKnown = false
    local targets = targetsOf(ctx)
    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    local list = result[6]
    assert_eq(list and #list, 1, "the craft is still offered without bags")
    assert_eq(list[1].mats, nil, "no mats line when holdings are unknown")
    assert_eq(next(ctx.requested), nil, "no reagent was requested")
    assert_eq(next(ctx.nameCalls), nil, "no reagent name was looked up")

    ctx = setup()
    ctx.holdingsKnown = true
    targets = targetsOf(ctx)
    result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    local mats = result[6][1].mats
    assert_eq(type(mats), "table", "mats are a table")
    assert_eq(#mats, 2, "one entry per reagent")
end

-- 8. A recipe without reagents yields no mats at all.
function tests.MatsNilWithoutReagents(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 107, { bindType = 2 })
    learn(ctx, BANK, 107, nil)
    ctx.verdicts[TAR .. ":107"] = { verdict = "upgrade", slot = 6, percent = 0.15 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[6] and #result[6], 1, "candidate exists")
    assert_eq(result[6][1].mats, nil, "no reagents means mats stays nil")
end

-- 9. A craft competes with a stash candidate only when its score, the
-- gain minus the closeness margin, actually beats the stash gain.
function tests.StashAboveCraftWhenClose(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 110)
    put(ctx, BANK, "bags", 110, false)
    ctx.verdicts[TAR .. ":110"] = { verdict = "upgrade", slot = 6, percent = 0.08 }
    addFact(ctx, 111)
    learn(ctx, TAR, 111, nil)
    ctx.verdicts[TAR .. ":111"] = { verdict = "upgrade", slot = 6, percent = 0.12 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[6] and #result[6], 2, "both candidates kept")
    assert_eq(result[6][1].itemID, 110, "stash 0.08 beats craft 0.12 minus 0.10")
    assert_eq(result[6][2].itemID, 111, "craft comes second")

    local ctx2 = makeCtx()
    addFact(ctx2, 112)
    put(ctx2, BANK, "bags", 112, false)
    ctx2.verdicts[TAR .. ":112"] = { verdict = "upgrade", slot = 6, percent = 0.08 }
    addFact(ctx2, 113)
    learn(ctx2, TAR, 113, nil)
    ctx2.verdicts[TAR .. ":113"] = { verdict = "upgrade", slot = 6, percent = 0.30 }
    local targets2 = targetsOf(ctx2)

    local result2 = StashIndex.ForTarget(ctx2, findTarget(targets2, TAR), targets2)
    assert_eq(result2[6][1].itemID, 113, "craft 0.30 minus 0.10 beats stash 0.08")
    assert_eq(result2[6][2].itemID, 112, "stash comes second")

    local ctx3 = makeCtx()
    addFact(ctx3, 114)
    put(ctx3, BANK, "bags", 114, false)
    ctx3.verdicts[TAR .. ":114"] = { verdict = "upgrade", slot = 6, percent = nil }
    addFact(ctx3, 115)
    learn(ctx3, TAR, 115, nil)
    ctx3.verdicts[TAR .. ":115"] = { verdict = "upgrade", slot = 6, percent = nil }
    local targets3 = targetsOf(ctx3)

    local result3 = StashIndex.ForTarget(ctx3, findTarget(targets3, TAR), targets3)
    assert_eq(result3[6][1].itemID, 114, "two nil gains tie and stash wins the tie")
end

-- 10. The cap of three spans both kinds, and reagent names are only
-- looked up for candidates that survived it.
function tests.CapAcrossKindsAndMatsOnly(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 120)
    addFact(ctx, 121)
    put(ctx, BANK, "bags", 120, false)
    put(ctx, BANK, "bags", 121, false)
    ctx.verdicts[TAR .. ":120"] = { verdict = "upgrade", slot = 6, percent = 0.50 }
    ctx.verdicts[TAR .. ":121"] = { verdict = "upgrade", slot = 6, percent = 0.40 }
    addFact(ctx, 122, { bindType = 2 })
    addFact(ctx, 123, { bindType = 2 })
    learn(ctx, BANK, 122, { { id = 300, qty = 1 } })
    learn(ctx, BANK, 123, { { id = 301, qty = 1 } })
    ctx.verdicts[TAR .. ":122"] = { verdict = "upgrade", slot = 6, percent = 0.45 }
    ctx.verdicts[TAR .. ":123"] = { verdict = "upgrade", slot = 6, percent = 0.12 }
    local targets = targetsOf(ctx)

    local result = StashIndex.ForTarget(ctx, findTarget(targets, TAR), targets)
    assert_eq(result[6] and #result[6], 3, "cap keeps three of four")
    assert_eq(result[6][1].itemID, 120, "stash 0.50 first")
    assert_eq(result[6][2].itemID, 121, "stash 0.40 second")
    assert_eq(result[6][3].itemID, 122, "craft 0.45 minus 0.10 is 0.35, third")
    assert_eq(result[6][3].kind, "craft", "third is the craft")
    assert_eq(result[6][3].mats and #result[6][3].mats, 1, "survivor gets mats")

    local saw300, saw301 = false, false
    for _, id in ipairs(ctx.nameCalls) do
        if id == 300 then
            saw300 = true
        end
        if id == 301 then
            saw301 = true
        end
    end
    assert_eq(saw300, true, "reagent name looked up for the survivor")
    assert_eq(saw301, false, "cut candidate's reagent name never looked up")
end

-- 11. Build runs the craft side too and files it under the target.
function tests.BuildIncludesCraft(_, assert_eq)
    local ctx = makeCtx()
    addFact(ctx, 150, { bindType = 2 })
    learn(ctx, TAR, 150, nil)
    ctx.verdicts[TAR .. ":150"] = { verdict = "upgrade", slot = 5, percent = 0.1 }

    local build = StashIndex.Build(ctx)
    assert_eq(type(build[TAR]), "table", "Tar gets an entry")
    assert_eq(build[TAR][5] and #build[TAR][5], 1, "Tar has its candidate")
    assert_eq(build[TAR][5][1].kind, "craft", "the candidate is the craft")
    assert_eq(build[TAR][5][1].itemID, 150, "candidate is the crafted output")
    assert_eq(build[TAR][5][1].crafterName, "Tar Thunderhorn", "crafter is the target")
end

return tests
