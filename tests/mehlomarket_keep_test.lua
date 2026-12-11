local ns = ...

-- Keep.lua reads no client globals, but the test harness stubs
-- CreateFrame the same way mehlomarket_test.lua does so the load
-- pattern is consistent.
local frameCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameCalls.events[#frameCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameCalls.scripts[script] = handler
        end,
    }
end

local keepNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua",
    "MehloMarket/Keep.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", keepNs)
end
local Market = keepNs.Market
local Keep = keepNs.Keep
assert(type(Market) == "table", "Data.lua did not define ns.Market")
assert(type(Keep) == "table", "Keep.lua did not define ns.Keep")

-- Restore CreateFrame so other tests see a clean world.
_G.CreateFrame = nil

-- Shared data: two characters on the same realm, in the Tailoring
-- range for Bolt of Linen Cloth (out=2996, from=1, to=43,
-- r={{id=2589,n=2}}), and a second profession entry (Leatherworking)
-- for a different path entry.
local function makeSkillsDB()
    return {
        version = 1,
        characters = {
            ["Player-6925-0123ABCD"] = {
                name = "Tailor",
                surname = "One",
                faction = "Alliance",
                level = 80,
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 40,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                            { out = 2997, learned = true, r = { { id = 2589, qty = 3 } }, diff = 1 },
                        },
                    },
                },
            },
            ["Player-6925-0123EFGH"] = {
                name = "Alt",
                surname = "",
                faction = "Alliance",
                level = 30,
                professions = {
                    Tailoring = {
                        skill = 1,
                        max = 450,
                        skillAtScan = 1,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
        },
    }
end

local function makeBagsDB()
    return {
        version = 1,
        characters = {
            ["Player-6925-0123ABCD"] = {
                bags = { [2589] = 5 },
                bank = { [2589] = 2 },
                mail = { [2589] = 1 },
                equipped = { [2589] = 0 },
            },
            ["Player-6925-0123EFGH"] = {
                bags = { [2589] = 10 },
            },
        },
    }
end

local function makePaths()
    return {
        entries = {
            { prof = "Tailoring", out = 2996, from = 1, to = 43,
                r = { { id = 2589, n = 2 } } },
            { prof = "Leatherworking", out = 2318, from = 1, to = 50,
                r = { { id = 2319, n = 3 } } },
        },
    }
end

local function makeCtx(overrides)
    local ctx = {
        paths = makePaths(),
        playerGUID = "Player-6925-0123ABCD",
        bind = "unbound",
        itemName = function(id)
            if id == 2996 then return "Bolt of Linen Cloth" end
            if id == 2318 then return "Light Leather" end
            return nil
        end,
    }
    if overrides then
        for k, v in pairs(overrides) do
            ctx[k] = v
        end
    end
    return ctx
end

local tests = {}

function tests.SendToAnotherCharacterInRange(ns, assert_eq)
    local snapshot = Keep.Snapshot(makeSkillsDB())
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "send", "kind is send")
    assert_eq(verdict.to, "Alt", "lower skill character is the target")
    assert_eq(verdict.guid, "Player-6925-0123EFGH", "alt guid")
    assert_eq(verdict.make, "Bolt of Linen Cloth", "crafted item name")
end

function tests.SkillEqualToFromCounts(ns, assert_eq)
    local db = makeSkillsDB()
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 1
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "send", "skill == from is in range")
    assert_eq(verdict.to, "Alt", "skill at lower bound works")
end

function tests.SkillEqualToToIsOutOfRange(ns, assert_eq)
    local db = makeSkillsDB()
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 43
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- The Alt is out of range; only TailorOne qualifies, and they're
    -- the logged-in character -> keep
    assert_eq(verdict.kind, "keep", "skill == to is out of range, keep instead")
    assert_eq(verdict.make, "Bolt of Linen Cloth", "keep with crafted name")
end

function tests.SkillAtMaxBlocks(ns, assert_eq)
    local db = makeSkillsDB()
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 450
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.max = 450
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- Alt has skill at max, blocked
    assert_eq(verdict.kind, "keep", "skill at max blocks, keep for the logged-in character")
    assert_eq(verdict.make, "Bolt of Linen Cloth", "tailor one is the only candidate")
end

function tests.RecipeNotKnownBlocks(ns, assert_eq)
    local db = makeSkillsDB()
    -- Remove the recipe from the Alt
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {}
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "keep", "alt cannot craft, keep for logged-in character")
end

function tests.ReagentQuantityMismatchBlocksSendAndGivesMaybe(ns, assert_eq)
    local db = makeSkillsDB()
    -- Put the player character out of range so neither character is a candidate
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    -- Alt has recipe with different quantity
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 3 } }, diff = 0 },
    }
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- No candidate at all: tailor one is out of range, the alt has
    -- wrong qty.  Alt's recipe r differs from the path, so maybe.
    assert_eq(verdict.kind, "maybe", "reagent mismatch gives maybe")
    assert_eq(verdict.name, "Alt", "maybe names the character")
    assert_eq(verdict.prof, "Tailoring", "maybe names the profession")
end

function tests.ExtraReagentGivesNoSendAndMaybe(ns, assert_eq)
    local db = makeSkillsDB()
    -- Put the player character out of range
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    -- Alt has recipe with extra reagent
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 }, { id = 2320, qty = 1 } }, diff = 0 },
    }
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "maybe", "extra reagent gives maybe")
end

function tests.RecipesNotRecordedGivesMaybe(ns, assert_eq)
    local db = makeSkillsDB()
    -- Put the player character out of range
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    -- Alt has no recipes at all
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = nil
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "maybe", "recipes not recorded gives maybe")
    assert_eq(verdict.name, "Alt", "maybe names the character")
end

function tests.FreshTrivialDiffBlocks(ns, assert_eq)
    local db = makeSkillsDB()
    -- Put the player character out of range so they are not a candidate
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    -- Alt has diff == 3 and skillAtScan == skill: fresh trivial
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 3 },
    }
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skillAtScan = 1
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- TailorOne is out of range, Alt blocked by fresh trivial => no candidates.
    -- Alt is not in maybe either because recipe was found (reagents match)
    -- but diffOK is false (fresh trivial veto).
    assert_eq(verdict, nil, "fresh trivial blocks everything, nil verdict")
end

function tests.StaleTrivialDiffDoesNotBlock(ns, assert_eq)
    local db = makeSkillsDB()
    -- Alt has diff == 3 but skillAtScan differs from current skill:
    -- stale trivial, does not veto and does not rank (bestDiff = nil)
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 3 },
    }
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skillAtScan = 75
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- TailorOne (player) has diff 0 (bestDiff 0) which beats Alt's stale
    -- diff 3 (bestDiff nil). Player wins on bestDiff, so keep.
    assert_eq(verdict.kind, "keep", "stale trivial does not block, player has better diff")
    assert_eq(verdict.make, "Bolt of Linen Cloth", "player keeps")
end

function tests.NilDiffDoesNotBlock(ns, assert_eq)
    local db = makeSkillsDB()
    -- Alt has diff = nil, which gives bestDiff = nil (stale, does not rank).
    -- Player has diff = 0 (bestDiff = 0). Player wins on bestDiff, so keep.
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = nil },
    }
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "keep", "nil diff does not block, player has better diff")
end

function tests.OtherFactionBlocksSend(ns, assert_eq)
    local db = makeSkillsDB()
    db.characters["Player-6925-0123EFGH"].faction = "Horde"
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    assert_eq(verdict.kind, "keep", "other faction blocks send, keep for player")
end

function tests.OtherRealmBlocksSend(ns, assert_eq)
    local db = makeSkillsDB()
    -- A character with a different realm in the GUID
    db.characters["Player-1234-0123EFGH"] = {
        name = "OtherRealm",
        faction = "Alliance",
        professions = {
            Tailoring = {
                skill = 20,
                recipes = {
                    { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                },
            },
        },
    }
    db.characters["Player-6925-0123EFGH"] = nil
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "keep", "other realm blocks send, keep for player")
end

function tests.UnknownBindBlocksSendButNotKeep(ns, assert_eq)
    local db = makeSkillsDB()
    -- Remove TailorOne as a candidate: TailorOne is the player but
    -- set their skill out of range so only Alt qualifies.
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    local snapshot = Keep.Snapshot(db)
    local ctx = makeCtx({
        playerGUID = "Player-6925-0123ABCD",
        bind = "unknown",
    })
    -- ctx.playerGUID has skill out of range, so no candidate at all
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(verdict, nil, "unknown bind with no player candidate gives nil")
end

function tests.BoundBindBlocksSendButNotKeep(ns, assert_eq)
    local db = makeSkillsDB()
    -- Keep TailorOne out of range, Alt in range, bound bind should
    -- block Alt (not player) -> no candidate
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    local snapshot = Keep.Snapshot(db)
    local ctx = makeCtx({
        bind = "bound",
    })
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(verdict, nil, "bound bind with no player candidate gives nil")
end

function tests.KeepWhenLoggedInCharacterQualifies(ns, assert_eq)
    local snapshot = Keep.Snapshot(makeSkillsDB())
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- TailorOne (player) has skill 40, in range; Alt has skill 1 also
    -- in range.  Under sorting: holdings tie (both have same count?),
    -- then best diff (both 0), then lowest skill (Alt has 1, player
    -- has 40).  The data is crafted so TailorOne has the item: make
    -- TailorOne's counts nil to simulate unknown holdings, which
    -- skips the holdings step.  Both have best diff 0.  Alt has lower
    -- skill (1 < 40).  So Alt should win the ranking, but since
    -- player is not better under rules b-e (Alt is better on skill),
    -- send to Alt.
    -- Rebuild: give Alt a worse diff so player wins.
    local db = makeSkillsDB()
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 2 },
    }
    local snap = Keep.Snapshot(db)
    local v = Keep.Verdict(snap, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- TailorOne (player) diff 0 beats Alt diff 2
    assert_eq(v.kind, "keep", "player with better diff qualifies for keep")
    assert_eq(v.make, "Bolt of Linen Cloth", "keep has the crafted name")
end

function tests.TieGoesToKeep(ns, assert_eq)
    local db = makeSkillsDB()
    -- When the logged-in character and another have the same ranking
    -- on rules b-e (same skill, same diff), name tie would decide;
    -- but when holdings make the other win (fewer held), and the
    -- player is tied or better on b-e, keep wins.
    -- Set up: both same skill, but give the player fewer held.
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 40
    local bags = makeBagsDB()
    bags.characters["Player-6925-0123ABCD"] = { bags = { [2589] = 5 } }
    bags.characters["Player-6925-0123EFGH"] = { bags = { [2589] = 10 } }
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true })
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- Player has fewer held (5 < 10) and is tied on b-e -> keep
    assert_eq(verdict.kind, "keep", "ties on b-e with holdings advantage go to keep")

    -- Also: when player is strictly better on b-e, keep wins even if
    -- the other has fewer held.
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 2 },
    }
    bags.characters["Player-6925-0123ABCD"] = { bags = { [2589] = 100 } }
    bags.characters["Player-6925-0123EFGH"] = { bags = { [2589] = 0 } }
    local snap2 = Keep.Snapshot(db, bags, { [2589] = true })
    local v2 = Keep.Verdict(snap2, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- Alt has fewer held (0) but player has better diff (0 vs 2) -> keep
    assert_eq(v2.kind, "keep", "player better on diff even with more held")
end

function tests.HoldingsReorderCandidates(ns, assert_eq)
    local db = makeSkillsDB()
    local bags = makeBagsDB()
    -- Alt has more linen (bags=10), TailorOne has 8; both want to
    -- make bolt; the one with fewer held wins.
    bags.characters["Player-6925-0123ABCD"] = { bags = { [2589] = 8 }, bank = { [2589] = 2 }, mail = { [2589] = 1 }, equipped = { [2589] = 0 } }
    -- Adjust counts so Alt has more held: bags 10 vs bags 11.
    bags.characters["Player-6925-0123EFGH"] = { bags = { [2589] = 11 } }
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true })
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- TailorOne: 8+2+1+0 = 11, Alt: 11 (bags only) = 11 -> tie
    -- Make Alt have more: 12
    bags.characters["Player-6925-0123EFGH"] = { bags = { [2589] = 12 } }
    local snap2 = Keep.Snapshot(db, bags, { [2589] = true })
    local v2 = Keep.Verdict(snap2, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- TailorOne has 11, Alt has 12 -> TailorOne (player) has fewer,
    -- so keep
    assert_eq(v2.kind, "keep", "fewer held wins, player has fewer")
end

function tests.HoldingsNeverRemoveCandidate(ns, assert_eq)
    local db = makeSkillsDB()
    local bags = makeBagsDB()
    -- Alt has very few (bags=0), TailorOne has many, so Alt should
    -- win by holdings.
    bags.characters["Player-6925-0123ABCD"] = { bags = { [2589] = 100 } }
    bags.characters["Player-6925-0123EFGH"] = { bags = { [2589] = 0 } }
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true })
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- Alt has 0 held, player has 100 -> Alt wins -> send
    assert_eq(verdict.kind, "send", "alt with fewer held wins, send to alt")
    assert_eq(verdict.to, "Alt", "sent to the alt with fewer holdings")
end

function tests.NoBagsDataLeavesCandidate(ns, assert_eq)
    local db = makeSkillsDB()
    -- Put the player character out of range so only Alt is a candidate
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    -- Make a snapshot without bagsDB: no counts for anyone
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- No player candidate, no bags data -> both candidates have nil
    -- counts, holdings step skipped.  Best diff both 0, lowest skill
    -- only Alt qualifies (1), so send to Alt.
    assert_eq(verdict.kind, "send", "no bags data, alt with lower skill wins")
    assert_eq(verdict.to, "Alt", "no bags: alt is the target")
end

function tests.TieBreakAcrossThreeCharacters(ns, assert_eq)
    local db = makeSkillsDB()
    -- Add a third character with same skill and diff, but name sorts
    -- after the others
    db.characters["Player-6925-ZZZZZZZZ"] = {
        name = "Zebra",
        faction = "Alliance",
        professions = {
            Tailoring = {
                skill = 40,
                recipes = {
                    { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                },
            },
        },
    }
    -- Make skill the same for all, none is the player
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 40
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- TailorOne is out of range, so only Alt and Zebra are candidates.
    -- Both have skill=40, same diff=0, holdings nil -> name ascending:
    -- "Alt" < "Zebra"
    assert_eq(verdict.to, "Alt", "name ascending: Alt wins")
end

function tests.ItemNameReturningNilGivesNil(ns, assert_eq)
    local snapshot = Keep.Snapshot(makeSkillsDB())
    local ctx = makeCtx({
        itemName = function() return nil end,
    })
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(verdict, nil, "itemName returning nil gives nil verdict")

    -- Empty string also gives nil
    ctx.itemName = function() return "" end
    verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(verdict, nil, "itemName returning empty string gives nil")
end

function tests.GarbageInputsNeverError(ns, assert_eq)
    local ok, result
    -- Snapshot nil
    ok, result = pcall(Keep.Verdict, nil, 2589, makeCtx())
    assert_eq(ok, true, "snapshot nil does not error")
    assert_eq(result, nil, "snapshot nil returns nil")

    -- Snapshot not a table
    ok, result = pcall(Keep.Verdict, "junk", 2589, makeCtx())
    assert_eq(ok, true, "snapshot string does not error")
    assert_eq(result, nil, "snapshot string returns nil")

    -- itemID wrong type
    ok, result = pcall(Keep.Verdict, {}, "junk", makeCtx())
    assert_eq(ok, true, "itemID string does not error")
    assert_eq(result, nil, "itemID string returns nil")

    -- ctx nil
    ok, result = pcall(Keep.Verdict, {}, 2589, nil)
    assert_eq(ok, true, "ctx nil does not error")
    assert_eq(result, nil, "ctx nil returns nil")

    -- ctx.paths not a table
    ok, result = pcall(Keep.Verdict, {}, 2589, { paths = "junk" })
    assert_eq(ok, true, "ctx.paths string does not error")
    assert_eq(result, nil, "ctx.paths string returns nil")

    -- ctx.paths.entries nil
    ok, result = pcall(Keep.Verdict, {}, 2589, { paths = { entries = nil }, itemName = function() end })
    assert_eq(ok, true, "paths.entries nil does not error")
    assert_eq(result, nil, "paths.entries nil returns nil")

    -- ctx.itemName nil
    ok, result = pcall(Keep.Verdict, {}, 2589, { paths = { entries = {} }, itemName = nil })
    assert_eq(ok, true, "ctx.itemName nil does not error")
    assert_eq(result, nil, "ctx.itemName nil returns nil")

    -- Snapshot with huge counts
    local db = makeSkillsDB()
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
    }
    local bags = { version = 1, characters = {
        ["Player-6925-0123ABCD"] = { bags = { [2589] = math.huge } },
    }}
    local snap = Keep.Snapshot(db, bags, { [2589] = true })
    assert_eq(type(snap), "table", "huge bags count does not break snapshot")
    -- math.huge fails the safeSum check (not >= 0? actually math.huge >= 0 is true,
    -- but math.huge ~= math.huge? No, math.huge == math.huge.
    -- math.huge is not negative but the count should be cleaned to 0 by
    -- the safeSum non-finite check: math.huge == math.huge is true, v >= 0
    -- is true, but math.floor(math.huge) is math.huge.  The function
    -- returns math.floor(v) which is math.huge, so the count is huge.
    -- This should not cause Verdict to error.
    ok, result = pcall(Keep.Verdict, snap, 2589, makeCtx())
    assert_eq(ok, true, "huge count does not error in verdict")
end

function tests.SnapshotWithStringIdsNeverError(ns, assert_eq)
    local db = makeSkillsDB()
    -- A recipe with string id in r list
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = "2589", qty = 2 } }, diff = 0 },
    }
    local snapshot = Keep.Snapshot(db)
    -- This should create the recipe with r = nil (invalid reagent)
    assert_eq(type(snapshot), "table", "string id snapshot is a table")
    local prof = snapshot.characters["Player-6925-0123EFGH"].professions.Tailoring
    assert_eq(prof.recipes[1].r, nil, "string id reagents become nil")
    local ok, result = pcall(Keep.Verdict, snapshot, 2589, makeCtx())
    assert_eq(ok, true, "verdict with string id reagents does not error")
end

function tests.SnapshotIsCopy(ns, assert_eq)
    local db = makeSkillsDB()
    local snapshot = Keep.Snapshot(db)
    -- Mutate the source after Snapshot
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 999
    -- The snapshot should still have the old value
    local c = snapshot.characters["Player-6925-0123ABCD"]
    assert_eq(c.professions.Tailoring.skill, 40, "snapshot is a copy: skill unchanged")
end

function tests.SnapshotReturnsNilOnVersionTwo(ns, assert_eq)
    local db = makeSkillsDB()
    db.version = 2
    local snapshot = Keep.Snapshot(db)
    assert_eq(snapshot, nil, "version 2 returns nil")
end

function tests.SnapshotReturnsNilOnMissingData(ns, assert_eq)
    assert_eq(Keep.Snapshot(nil), nil, "nil skillsDB returns nil")
    assert_eq(Keep.Snapshot("junk"), nil, "string skillsDB returns nil")
    assert_eq(Keep.Snapshot({ version = 1 }), nil, "no characters table returns nil")
    assert_eq(Keep.Snapshot({ version = 1, characters = "junk" }), nil,
        "string characters returns nil")
end

function tests.StatusStrings(ns, assert_eq)
    assert_eq(Keep.Status(nil),
        "Needs Mehlo Skills to know what your other characters can craft",
        "nil snapshot status")

    local snapshot = { known = 0 }
    assert_eq(Keep.Status(snapshot), "Knows 0 characters' professions",
        "zero characters")

    snapshot.known = 1
    assert_eq(Keep.Status(snapshot), "Knows 1 character's professions",
        "one character singular")

    snapshot.known = 3
    assert_eq(Keep.Status(snapshot), "Knows 3 characters' professions",
        "multiple characters plural")
end

function tests.GuidRealmParse(ns, assert_eq)
    -- Use Verdict internals indirectly: a character with a guid on
    -- a different realm should be blocked from sending; same realm
    -- should be allowed.
    local db = makeSkillsDB()
    -- Change Alt to a different realm
    db.characters["Player-1234-0123EFGH"] = {
        name = "Alt",
        faction = "Alliance",
        professions = {
            Tailoring = {
                skill = 20,
                recipes = {
                    { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                },
            },
        },
    }
    db.characters["Player-6925-0123EFGH"] = nil
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    -- Alt is on realm "1234", player on "6925": blocks send
    -- Player candidate is in range and is the only one -> keep
    assert_eq(verdict.kind, "keep", "different realm blocks send")

    -- Same realm should work: add Alt on correct realm
    db.characters["Player-6925-0123EFGH"] = {
        name = "Alt",
        faction = "Alliance",
        professions = {
            Tailoring = {
                skill = 20,
                skillAtScan = 20,
                recipes = {
                    { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                },
            },
        },
    }
    snapshot = Keep.Snapshot(db)
    verdict = Keep.Verdict(snapshot, 2589, makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    }))
    assert_eq(verdict.kind, "send", "same realm allows send")
    assert_eq(verdict.to, "Alt", "same realm alt is target")
end

function tests.SkillAtMaxBlocksWhenMaxIsNumber(ns, assert_eq)
    local db = makeSkillsDB()
    -- Alt at max
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 450
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.max = 450
    -- Player also at max
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 450
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.max = 450
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict, nil, "all candidates at max, nil verdict")
end

function tests.SnapshotCountsWithWanted(ns, assert_eq)
    local db = makeSkillsDB()
    local bags = makeBagsDB()
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true, [2320] = true })
    local c = snapshot.characters["Player-6925-0123ABCD"]
    assert_eq(type(c.counts), "table", "counts is a table when wanted is set")
    assert_eq(c.counts[2589], 5 + 2 + 1 + 0, "bags+bank+mail+equipped = 8")
    -- 2320 was wanted but not in bags data: 0 from each field
    assert_eq(c.counts[2320], 0, "missing item counts as 0")

    -- Character with a bags record: counts is computed
    local alt = snapshot.characters["Player-6925-0123EFGH"]
    assert_eq(type(alt.counts), "table", "character with bags record has counts table")
    assert_eq(alt.counts[2589], 10, "alt has 10 linen from bags")
end

function tests.SnapshotWithoutWantedNoCounts(ns, assert_eq)
    local db = makeSkillsDB()
    local snapshot = Keep.Snapshot(db, makeBagsDB())
    local c = snapshot.characters["Player-6925-0123ABCD"]
    assert_eq(c.counts, nil, "no wanted table, no counts")
end

function tests.SnapshotSkipsCharactersWithUnreadableProfessions(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                name = "Broken",
                professions = "junk",
            },
            ["Player-6925-BBBB"] = {
                name = "Missing",
                -- no professions field
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    assert_eq(snapshot.known, 0, "no readable professions, known is 0")
end

function tests.DisplayNameWithSurname(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                name = "Bob",
                surname = "Builder",
                professions = {
                    Tailoring = {
                        skill = 1,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local c = snapshot.characters["Player-6925-AAAA"]
    assert_eq(c.name, "Bob Builder", "surname appended with space")
end

function tests.DisplayNameNoSurname(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                name = "Bob",
                professions = {
                    Tailoring = {
                        skill = 1,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local c = snapshot.characters["Player-6925-AAAA"]
    assert_eq(c.name, "Bob", "no surname, just name")
end

function tests.DisplayNameUnknown(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                professions = {
                    Tailoring = {
                        skill = 1,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local c = snapshot.characters["Player-6925-AAAA"]
    assert_eq(c.name, "Unknown", "no name field is Unknown")
end

function tests.RecipeCapAt2000PerProfession(ns, assert_eq)
    local recipes = {}
    for i = 1, 2500 do
        recipes[i] = { out = i, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 }
    end
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                name = "Crafter",
                professions = {
                    Tailoring = {
                        skill = 100,
                        recipes = recipes,
                    },
                },
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local prof = snapshot.characters["Player-6925-AAAA"].professions.Tailoring
    assert_eq(#prof.recipes, 2000, "at most 2000 recipes copied")
end

function tests.ReagentCapAt20Pairs(ns, assert_eq)
    local r = {}
    for i = 1, 30 do
        r[i] = { id = 2589 + i, qty = 1 }
    end
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                name = "Crafter",
                professions = {
                    Tailoring = {
                        skill = 100,
                        recipes = {
                            { out = 2996, learned = true, r = r, diff = 0 },
                        },
                    },
                },
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local recipe = snapshot.characters["Player-6925-AAAA"].professions.Tailoring.recipes[1]
    assert_eq(recipe.r, nil, "over 20 reagent pairs returns nil")
end

function tests.NegativeCountsCountAsZero(ns, assert_eq)
    local db = makeSkillsDB()
    local bags = { version = 1, characters = {
        ["Player-6925-0123ABCD"] = { bags = { [2589] = -5 }, bank = { [2589] = -3 } },
    }}
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true })
    local c = snapshot.characters["Player-6925-0123ABCD"]
    assert_eq(c.counts[2589], 0, "negative counts count as zero")
end

function tests.NonfiniteCountsCountAsZero(ns, assert_eq)
    local db = makeSkillsDB()
    local bags = { version = 1, characters = {
        ["Player-6925-0123ABCD"] = { bags = { [2589] = 0 / 0 }, bank = { [2589] = math.huge } },
    }}
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true })
    local c = snapshot.characters["Player-6925-0123ABCD"]
    assert_eq(c.counts[2589], 0, "nan and inf counts count as zero")
end

function tests.UnrecordedLoggedInCharacterGivesNoSend(ns, assert_eq)
    local db = makeSkillsDB()
    -- Remove the logged-in character's record from the snapshot
    db.characters["Player-6925-0123ABCD"] = nil
    -- Keep the alt character (same realm, qualifying)
    local snapshot = Keep.Snapshot(db)
    local ctx = makeCtx({
        playerGUID = "Player-6925-0123ABCD",
    })
    -- playerGUID is not in snapshot.characters, so no send should
    -- be emitted even though the alt qualifies as a candidate.
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(verdict, nil, "unrecorded logged-in character gives nil verdict")
end

function tests.NaNSkillGivesNoVerdict(ns, assert_eq)
    local db = makeSkillsDB()
    -- Give the alt a NaN skill
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = 0 / 0
    local snapshot = Keep.Snapshot(db)
    -- Player has skill 40 (in range), alt has NaN skill (fails inRange)
    -- Only player qualifies -> keep
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "keep", "NaN skill on alt, player keeps")

    -- Put player's skill out of range so only the alt would qualify.
    -- With NaN skill on alt, no candidate at all -> nil (no maybe either)
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    snapshot = Keep.Snapshot(db)
    verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict, nil, "NaN skill on only candidate gives nil, no maybe")
end

function tests.InfiniteSkillGivesNoVerdict(ns, assert_eq)
    local db = makeSkillsDB()
    -- Give the alt an infinite skill (math.huge)
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.skill = math.huge
    local snapshot = Keep.Snapshot(db)
    -- Only player qualifies -> keep
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "keep", "infinite skill on alt, player keeps")

    -- Put player out of range -> no candidate, nil
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    snapshot = Keep.Snapshot(db)
    verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict, nil, "infinite skill on only candidate gives nil")
end

function tests.NaNMaxTreatedAsUnknownMax(ns, assert_eq)
    local db = makeSkillsDB()
    -- Give the alt a NaN max.  inRange should treat NaN max as unknown
    -- (not finite) and not check skill < max, so skill is still judged
    -- by the range.
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.max = 0 / 0
    -- Alt has skill 1, well below to=43, so should be in range
    local snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    -- Both players in range, alt has lower skill -> send to alt
    assert_eq(verdict.kind, "send", "NaN max treated as unknown, alt is still sendable")
    assert_eq(verdict.to, "Alt", "NaN max alt is the target")
end

function tests.NaNDiffTreatedAsNil(ns, assert_eq)
    local db = makeSkillsDB()
    -- Give the alt a recipe with NaN diff.  copyCharacter should
    -- convert it to nil (finite check fails).
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 / 0 },
    }
    local snapshot = Keep.Snapshot(db)
    local recipe = snapshot.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes[1]
    assert_eq(recipe.diff, nil, "NaN diff becomes nil in snapshot")
    -- Player has better diff (0) -> keep
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "keep", "NaN diff on alt, player with diff 0 keeps")
end

function tests.NaNQtyDropsReagentList(ns, assert_eq)
    local db = makeSkillsDB()
    -- Give the alt a recipe where one reagent has NaN qty.
    -- copyReagents sees the non-finite qty and returns nil.
    db.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes = {
        { out = 2996, learned = true, r = { { id = 2589, qty = 0 / 0 } }, diff = 0 },
    }
    local snapshot = Keep.Snapshot(db)
    local recipe = snapshot.characters["Player-6925-0123EFGH"].professions.Tailoring.recipes[1]
    assert_eq(recipe.r, nil, "NaN qty drops reagent list to nil")
    -- Without matching reagents, alt's recipe differs from path -> maybe
    -- Put player out of range to see the maybe
    db.characters["Player-6925-0123ABCD"].professions.Tailoring.skill = 100
    snapshot = Keep.Snapshot(db)
    local verdict = Keep.Verdict(snapshot, 2589, makeCtx())
    assert_eq(verdict.kind, "maybe", "NaN qty on alt gives maybe")
    assert_eq(verdict.name, "Alt", "NaN qty maybe names the alt")
end

-- === Defect 1: bestDiff must require skillAtScan == s for freshness ===
function tests.FreshDiffRequiresMatchingSkillAtScan(ns, assert_eq)
    -- Two characters with the same recipe and equal skill (both 40).
    -- Char A has skillAtScan = 75 (stale diff 0 -> nil bestDiff).
    -- Char B has skillAtScan = 40 (fresh diff 1).
    -- B's fresh diff 1 ranks; A's stale diff 0 does not.  B wins by
    -- (b) best difficulty (A has nil, B has 1).
    -- A logged-in character (Zed) with empty professions is added so
    -- that canMailTo allows send to the others.
    local db = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = {
                name = "StaleChar",
                faction = "Alliance",
                level = 80,
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 75,  -- stale: skillAtScan ~= skill
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
            ["Player-6925-BBBB"] = {
                name = "FreshChar",
                faction = "Alliance",
                level = 80,
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 40,  -- fresh: matches skill
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 1 },
                        },
                    },
                },
            },
            ["Player-6925-PLAYER"] = {
                name = "Zed",
                faction = "Alliance",
                level = 1,
                professions = {},
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local ctx = {
        paths = {
            entries = {
                { prof = "Tailoring", out = 2996, from = 1, to = 43,
                    r = { { id = 2589, n = 2 } } },
            },
        },
        itemName = function(id)
            if id == 2996 then return "Bolt of Linen Cloth" end
            return nil
        end,
        playerGUID = "Player-6925-PLAYER",
        bind = "unbound",
    }
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    -- FreshChar has bestDiff=1, StaleChar has bestDiff=nil
    -- FreshChar wins by rule (b)
    assert_eq(verdict.kind, "send", "fresh char with matching skillAtScan wins")
    assert_eq(verdict.to, "FreshChar", "fresh char is the target")
    assert_eq(verdict.guid, "Player-6925-BBBB", "fresh char guid")
end

-- === Defect 2: consistent holdings ordering when some lack counts ===
function tests.ConsistentOrderingWhenSomeLackCounts(ns, assert_eq)
    -- Three candidates A, B, C.  A and B have counts[itemID] (non-nil),
    -- C has no Bags record at all (counts is nil).  With nil counts on C,
    -- holdings are ignored for ALL pairs, so the winner is decided by
    -- difficulty, skill, name, guid only (rule a skipped).
    -- Build so the old pairwise comparator would form a cycle: A beats B
    -- on diff, B beats C on diff, C would need to beat A on holdings but
    -- can't because C lacks counts.  Instead, with holdings skipped
    -- globally, the ordering is deterministic by diff then name.
    -- A logged-in character (Zed) with empty professions is added so
    -- that canMailTo allows send to the others.
    local db = {
        version = 1,
        characters = {
            ["Player-6925-PLAYER"] = {
                name = "Zed",
                faction = "Alliance",
                level = 1,
                professions = {},
            },
            ["Player-6925-AAAA"] = {
                name = "A",
                faction = "Alliance",
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 40,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
            ["Player-6925-BBBB"] = {
                name = "B",
                faction = "Alliance",
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 40,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 1 },
                        },
                    },
                },
            },
            ["Player-6925-CCCC"] = {
                name = "C",
                faction = "Alliance",
                professions = {
                    Tailoring = {
                        skill = 40,
                        max = 450,
                        skillAtScan = 40,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 2 },
                        },
                    },
                },
            },
        },
    }
    -- A and B get Bags records; C gets none (counts stays nil)
    local bags = {
        version = 1,
        characters = {
            ["Player-6925-AAAA"] = { bags = { [2589] = 100 } },
            ["Player-6925-BBBB"] = { bags = { [2589] = 50 } },
            -- C and PLAYER have no bags record
        },
    }
    local snapshot = Keep.Snapshot(db, bags, { [2589] = true })
    -- Verify C has nil counts
    local cChar = snapshot.characters["Player-6925-CCCC"]
    assert_eq(cChar.counts, nil, "C has no counts data")
    -- A and B have counts
    local aChar = snapshot.characters["Player-6925-AAAA"]
    assert_eq(type(aChar.counts), "table", "A has counts table")
    assert_eq(aChar.counts[2589], 100, "A holds 100")
    local bChar = snapshot.characters["Player-6925-BBBB"]
    assert_eq(bChar.counts[2589], 50, "B holds 50")

    local ctx = {
        paths = {
            entries = {
                { prof = "Tailoring", out = 2996, from = 1, to = 43,
                    r = { { id = 2589, n = 2 } } },
            },
        },
        itemName = function(id)
            if id == 2996 then return "Bolt of Linen Cloth" end
            return nil
        end,
        playerGUID = "Player-6925-PLAYER",
        bind = "unbound",
    }
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    -- With holdings skipped globally (C lacks counts), ordering is by
    -- diff then name.  A has diff 0 (best), B diff 1, C diff 2.
    -- Winner is A, the one with the best diff regardless of holdings.
    -- The logged-in character (Zed) has no relevant profession, so it
    -- never appears in the candidate pool and does not affect ranking.
    assert_eq(verdict.kind, "send", "consistent ordering when some lack counts")
    assert_eq(verdict.to, "A", "A wins on best diff with holdings skipped")
    assert_eq(verdict.guid, "Player-6925-AAAA", "A guid")
end

-- === Defect 3: cur.skill updates when a better path entry replaces ===
function tests.ReplacementEntryUpdatesSkill(ns, assert_eq)
    -- One character (TailorOne) has Tailoring skill 10 and Leatherworking
    -- skill 100.  Both professions have a path entry using item 2589.
    -- The Leatherworking entry has the better fresh diff (0 vs 2).
    -- A second character (Alt) has Tailoring skill 50 and the same
    -- recipe with diff 0.  Both characters have the same bestDiff (0),
    -- so rule (c) lowest skill decides.  TailorOne's skill should be
    -- 100 (from Leatherworking, the replacing entry), not 10.
    -- Alt has skill 50 < 100, so Alt wins.
    -- A logged-in character (Zed) with empty professions is added so
    -- that canMailTo allows send to the others.
    local db = {
        version = 1,
        characters = {
            ["Player-6925-PLAYER"] = {
                name = "Zed",
                faction = "Alliance",
                level = 1,
                professions = {},
            },
            ["Player-6925-0123ABCD"] = {
                name = "TailorOne",
                faction = "Alliance",
                level = 80,
                professions = {
                    Tailoring = {
                        skill = 10,
                        max = 450,
                        skillAtScan = 10,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 2 },
                        },
                    },
                    Leatherworking = {
                        skill = 100,
                        max = 450,
                        skillAtScan = 100,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
            ["Player-6925-0123EFGH"] = {
                name = "Alt",
                faction = "Alliance",
                level = 30,
                professions = {
                    Tailoring = {
                        skill = 50,
                        max = 450,
                        skillAtScan = 50,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
        },
    }
    local snapshot = Keep.Snapshot(db)
    local ctx = {
        paths = {
            entries = {
                { prof = "Tailoring", out = 2996, from = 1, to = 60,
                    r = { { id = 2589, n = 2 } } },
                { prof = "Leatherworking", out = 2996, from = 1, to = 150,
                    r = { { id = 2589, n = 2 } } },
            },
        },
        itemName = function(id)
            if id == 2996 then return "Bolt of Linen Cloth" end
            return nil
        end,
        playerGUID = "Player-6925-PLAYER",
        bind = "unbound",
    }
    -- Verify: TailorOne has Tailoring (skill=10, diff=2) and
    -- Leatherworking (skill=100, diff=0).  Leatherworking path has a
    -- better diff (0 < 2) so it replaces.  After replacement,
    -- TailorOne's skill should be 100.
    -- Alt has Tailoring skill=50, diff=0.  bestDiff ties (both 0),
    -- skill decides: Alt skill=50 < TailorOne skill=100, so Alt wins.
    -- The logged-in character (Zed) has no relevant profession, so it
    -- never appears in the candidate pool and does not affect ranking.
    local verdict = Keep.Verdict(snapshot, 2589, ctx)
    assert_eq(verdict.kind, "send", "alt with lower skill wins after replacement updates skill")
    assert_eq(verdict.to, "Alt", "alt is the target")
    assert_eq(verdict.guid, "Player-6925-0123EFGH", "alt guid")
end

-- The same holder test for a crafting reagent: when the item sits on
-- the alt, the alt is the character whose verdict is asked for, so the
-- alt holding the item keeps it instead of being sent their own item.
function tests.HoldingCharacterKeepsItsReagent(ns, assert_eq)
    local snapshot = Keep.Snapshot(makeSkillsDB())
    local verdict = Keep.Verdict(snapshot, 2589,
        makeCtx({ playerGUID = "Player-6925-0123EFGH" }))
    assert_eq(verdict.kind, "keep", "the holding alt keeps, not send")
    assert_eq(verdict.make, "Bolt of Linen Cloth", "keep with crafted name")
end

return tests