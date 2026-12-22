-- Tests for MehloBags/Secure.lua. Only the pure helpers are covered;
-- they run with no client globals, so bag ids are literal numbers.
local ns = ...

-- Load Secure.lua once and hang its API on the shared namespace.
local function loadSecure()
    if ns.Secure then
        return
    end
    local chunk = loadfile("MehloBags/Secure.lua")
    assert(chunk, "cannot load MehloBags/Secure.lua")
    chunk("MehloBags", ns)
    assert(type(ns.Secure) == "table", "Secure.lua did not define ns.Secure")
end

loadSecure()

local tests = {}

function tests.BagIDsForEachGroup(ns, assert_eq)
    local bags = ns.Secure.BagIDs("bags")
    assert_eq(#bags, 5, "five bag slots")
    assert_eq(bags[1], 0, "backpack first")
    assert_eq(bags[2], 1, "first bag")
    assert_eq(bags[3], 2, "second bag")
    assert_eq(bags[4], 3, "third bag")
    assert_eq(bags[5], 4, "fourth bag")

    local reagent = ns.Secure.BagIDs("reagent")
    assert_eq(#reagent, 1, "one reagent slot")
    assert_eq(reagent[1], 5, "reagent bag id")

    local keyring = ns.Secure.BagIDs("keyring")
    assert_eq(#keyring, 1, "one keyring slot")
    assert_eq(keyring[1], -1, "keyring bag id")

    local bank = ns.Secure.BagIDs("bank")
    assert_eq(#bank, 9, "nine bank slots")
    assert_eq(bank[1], 6, "first bank bag")
    assert_eq(bank[9], 14, "last bank bag")

    -- Unrecognized groups must yield an empty table, not an error.
    assert_eq(#ns.Secure.BagIDs(nil), 0, "nil group is empty")
    assert_eq(#ns.Secure.BagIDs("x"), 0, "unknown string group is empty")
    assert_eq(#ns.Secure.BagIDs(5), 0, "number group is empty")
end

function tests.BagIDsReturnsAFreshList(ns, assert_eq)
    local first = ns.Secure.BagIDs("bags")
    first[1] = 99
    first[#first + 1] = 42
    -- Mutating one result must not leak into later calls.
    local second = ns.Secure.BagIDs("bags")
    assert_eq(#second, 5, "same length as before")
    assert_eq(second[1], 0, "backpack untouched")
    assert_eq(second[6], nil, "no stray entry appended")
end

function tests.ButtonKindSecureOnlyForTheCurrentCharactersLiveViews(ns, assert_eq)
    -- Secure buttons only for the live views of the current character.
    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "Bags",
        bankOpen = false,
        searching = false,
    }), "secure", "current Bags is secure")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "Bags",
        bankOpen = false,
        searching = true,
    }), "view", "searching keeps the view buttons")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = false,
        view = "Bags",
        bankOpen = false,
        searching = false,
    }), "view", "other character Bags is a view")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "all",
        bankOpen = false,
        searching = false,
    }), "secure", "the all view of the current character is live")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "Mail",
        bankOpen = false,
        searching = false,
    }), "view", "the mail view is a view")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "Bank",
        bankOpen = true,
        searching = false,
    }), "secure", "current open Bank is secure")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "Bank",
        bankOpen = false,
        searching = false,
    }), "view", "closed Bank is a view")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = false,
        view = "Bank",
        bankOpen = true,
        searching = false,
    }), "view", "other character Bank is a view")

    -- Missing context can never be secure.
    assert_eq(ns.Secure.ButtonKind(nil), "view", "nil context is a view")

    -- Truthiness is strict: only the boolean true counts.
    assert_eq(ns.Secure.ButtonKind({
        isCurrent = "yes",
        view = "Bags",
        bankOpen = false,
        searching = false,
    }), "view", "a truthy string isCurrent is not current")

    assert_eq(ns.Secure.ButtonKind({
        isCurrent = true,
        view = "Bank",
        bankOpen = 1,
        searching = false,
    }), "view", "a truthy number bankOpen is not open")
end

function tests.PlanTableInAndOutOfCombat(ns, assert_eq)
    assert_eq(ns.Secure.NOTE_COMBAT, "Bag actions return after combat", "combat note")
    assert_eq(ns.Secure.NOTE_DEFER, "Views change after combat", "defer note")

    -- Row 1: not in combat, secure kind, host shown.
    local action, note = ns.Secure.Plan("secure", false, true)
    assert_eq(action, "secure", "acts when not in combat")
    assert_eq(note, nil, "no note when not in combat")

    -- Row 2: not in combat, secure kind, host hidden.
    action, note = ns.Secure.Plan("secure", false, false)
    assert_eq(action, "secure", "acts even with the host hidden")
    assert_eq(note, nil, "no note when not in combat")

    -- Row 3: not in combat, view kind, host shown.
    action, note = ns.Secure.Plan("view", false, true)
    assert_eq(action, "view", "view stays a view when not in combat")
    assert_eq(note, nil, "no note when not in combat")

    -- Row 4: not in combat, view kind, host hidden.
    action, note = ns.Secure.Plan("view", false, false)
    assert_eq(action, "view", "view stays a view without the host")
    assert_eq(note, nil, "no note when not in combat")

    -- Row 5: in combat, secure kind, host shown.
    action, note = ns.Secure.Plan("secure", true, true)
    assert_eq(action, "fill", "host buttons fill while secure is held")
    assert_eq(note, nil, "no note while filling")

    -- Row 6: in combat, secure kind, host hidden.
    action, note = ns.Secure.Plan("secure", true, false)
    assert_eq(action, "view", "falls back to views in combat")
    assert_eq(note, ns.Secure.NOTE_COMBAT, "combat note explains the fallback")

    -- Row 7: in combat, view kind, host shown.
    action, note = ns.Secure.Plan("view", true, true)
    assert_eq(action, "defer", "view changes wait for combat to end")
    assert_eq(note, ns.Secure.NOTE_DEFER, "defer note explains the wait")

    -- Row 8: in combat, view kind, host hidden.
    action, note = ns.Secure.Plan("view", true, false)
    assert_eq(action, "view", "nothing to defer without the host")
    assert_eq(note, nil, "no note when nothing changes")

    -- Non-true flags count as false, so this is the not-in-combat row.
    action, note = ns.Secure.Plan("secure", 1, "yes")
    assert_eq(action, "secure", "a number combat flag is not combat")
    assert_eq(note, nil, "no note for a truthy non-boolean flag")
end

function tests.PoolSizeClampsAndFloors(ns, assert_eq)
    assert_eq(ns.Secure.PoolSize(20), 20, "exact pool size kept")
    assert_eq(ns.Secure.PoolSize(0), 0, "empty pool stays empty")
    assert_eq(ns.Secure.PoolSize(-3), 0, "negative counts clamp to zero")
    assert_eq(ns.Secure.PoolSize(7.9), 7, "fractional counts floor")
    assert_eq(ns.Secure.PoolSize("20"), 0, "a string is not a count")
    assert_eq(ns.Secure.PoolSize(nil), 0, "a missing count is zero")
    assert_eq(ns.Secure.PoolSize(1000), 200, "huge counts cap at the pool limit")
    assert_eq(ns.Secure.PoolSize(0 / 0), 0, "NaN is not a count")
    assert_eq(ns.Secure.PoolSize(math.huge), 200, "infinity caps at the pool limit")
end

function tests.NewButtonsOnlyGrows(ns, assert_eq)
    -- Both sides pass through PoolSize before the difference.
    assert_eq(ns.Secure.NewButtons(0, 20), 20, "empty pool creates all wanted")
    assert_eq(ns.Secure.NewButtons(20, 20), 0, "matching pools create none")
    assert_eq(ns.Secure.NewButtons(20, 16), 0, "the pool never shrinks")
    assert_eq(ns.Secure.NewButtons(4, nil), 0, "no target creates none")
    assert_eq(ns.Secure.NewButtons(nil, 6), 6, "no pool creates the target")
    assert_eq(ns.Secure.NewButtons("x", 3), 3, "a bad count is an empty pool")
end

return tests
