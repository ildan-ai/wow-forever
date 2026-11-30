-- Tests for the pure parts of the Secure client layer: the cell list
-- and the availability check. Cells and Available need no frames, so
-- Available only uses the fakes to install and restore the Blizzard
-- global it reads.
local ns = ...

-- Load Secure.lua once and hang its API on the shared namespace, the
-- same way tests/secure_test.lua does.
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

local fakes = loadfile("tests/secure_fakes.lua")()

local tests = {}

function tests.CellsListBagByBagInSlotOrder(ns, assert_eq)
    -- Two bags come back one after the other, slots counted from 1.
    local cells = ns.Secure.Cells({
        { bag = 0, slots = 2 },
        { bag = 3, slots = 1 },
    })
    assert_eq(#cells, 3, "two bags with two and one slots")
    assert_eq(cells[1].bag, 0, "first cell is the first bag")
    assert_eq(cells[1].slot, 1, "slots start at one")
    assert_eq(cells[2].bag, 0, "second cell is still the first bag")
    assert_eq(cells[2].slot, 2, "slots count up inside a bag")
    assert_eq(cells[3].bag, 3, "third cell is the second bag")
    assert_eq(cells[3].slot, 1, "the second bag restarts at slot one")

    -- A huge slot count caps at the pool limit, same as PoolSize.
    local capped = ns.Secure.Cells({ { bag = 0, slots = 1000 } })
    assert_eq(#capped, 200, "1000 slots cap at 200 cells")
    assert_eq(capped[200].slot, 200, "the last cell is slot 200")

    -- Junk entries are skipped, not fatal.
    local junk = ns.Secure.Cells({
        "not a table",
        { slots = 2 },
        { bag = "x", slots = 2 },
        { bag = 1, slots = 1 },
    })
    assert_eq(#junk, 1, "only the well formed entry survives")
    assert_eq(junk[1].bag, 1, "the surviving cell is the real bag")

    -- No input at all is an empty list, not an error.
    assert_eq(#ns.Secure.Cells(nil), 0, "nil bags give no cells")
end

function tests.AvailableNeedsTheBlizzardMixin(ns, assert_eq)
    fakes.run(function(env)
        -- The module is loaded fresh inside run, so use its Secure.
        local secure = env.secure

        -- Without the global at all the client layer cannot work.
        assert_eq(secure.Available(), false, "no mixin means not available")

        -- A non table global is just as useless as a missing one.
        env.set("ContainerFrameItemButtonMixin", "string")
        assert_eq(secure.Available(), false, "a string mixin is not available")

        -- A real table means the template mixin exists.
        env.set("ContainerFrameItemButtonMixin", {})
        assert_eq(secure.Available(), true, "a table mixin means available")
    end)
end

return tests
