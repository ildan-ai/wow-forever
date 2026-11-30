-- Tests for Secure.EnsurePool and Secure.PoolCount against the fake
-- client globals in tests/secure_fakes.lua. Each run loads a fresh
-- module, so pool state never leaks between tests.
local ns = ...

local fakes = loadfile("tests/secure_fakes.lua")()

local tests = {}

function tests.EnsurePoolUsesTheBlizzardTemplateAndTheBagParent(ns, assert_eq)
    fakes.run(function(env)
        -- The pool needs a host, so Init first and start from a clean log.
        env.secure.Init({})
        env.clear()

        assert_eq(env.secure.EnsurePool(2, 3), 3, "three buttons created")

        -- One bag parent frame, then one ItemButton per slot.
        local created = env.calls("CreateFrame")
        assert_eq(#created, 4, "one bag parent and three buttons")
        assert_eq(created[1].args[1], "Frame", "bag parent kind is Frame")
        assert_eq(created[1].args[4], nil, "the bag parent has no template")

        -- The buttons point at the bag parent, so that frame is known
        -- from their parent argument, not from the CreateFrame log.
        local bagParent = created[2].args[3]
        assert_eq(type(bagParent), "table", "the bag parent is a frame")
        for index = 2, 4 do
            assert_eq(created[index].args[1], "ItemButton",
                "creation " .. index .. " is an ItemButton")
            assert_eq(created[index].args[4],
                "ContainerFrameItemButtonTemplate",
                "creation " .. index .. " uses the Blizzard template")
            assert_eq(created[index].args[3], bagParent,
                "creation " .. index .. " is parented to the bag parent")
        end

        -- The bag parent gets one SetID, then the buttons get slot ids
        -- in order 1, 2, 3.
        local setIDs = env.calls("SetID")
        assert_eq(#setIDs, 4, "one bag id and three slot ids")
        assert_eq(setIDs[1].frame, bagParent, "the bag id goes on the parent")
        assert_eq(setIDs[1].args[1], 2, "bag parent carries bag id 2")
        for slot = 1, 3 do
            assert_eq(setIDs[slot + 1].args[1], slot, "button " .. slot
                .. " carries slot id " .. slot)
        end

        -- The Blizzard template pins the button's frame level in its XML,
        -- so the client layer raises each button to its bag parent's level
        -- plus one (parent level 5 plus one).
        local setLevels = env.calls("SetFrameLevel")
        assert_eq(#setLevels, 3, "one SetFrameLevel per button")
        for slot = 1, 3 do
            local record = setLevels[slot]
            assert_eq(record.frame, setIDs[slot + 1].frame,
                "the level goes on button " .. slot .. ", not the bag parent")
            assert_eq(record.args[1], 6, "button " .. slot
                .. " sits one level above the bag parent")
        end

        -- Secure code must never touch the protected setter paths.
        assert_eq(#env.calls("SetBagID"), 0, "no SetBagID calls")
        assert_eq(#env.calls("SetAttribute"), 0, "no SetAttribute calls")
        assert_eq(#env.calls("SetScript"), 0, "no SetScript calls")

        -- A second call for the same size is a no-op.
        env.clear()
        assert_eq(env.secure.EnsurePool(2, 3), 0, "an even pool creates none")
        assert_eq(#env.log, 0, "no creation and no frame calls")

        -- Growing by two slots makes exactly two more buttons.
        assert_eq(env.secure.EnsurePool(2, 5), 2, "two new buttons")
        assert_eq(env.secure.PoolCount(2), 5, "bag 2 holds five buttons")
    end)
end

function tests.NoButtonIsCreatedInCombat(ns, assert_eq)
    fakes.run(function(env)
        -- The host can only be built out of combat.
        env.combat = false
        env.secure.Init({})
        env.clear()

        env.combat = true
        -- Combat lockdown forbids any creation, so the pool must stay
        -- empty and untouched.
        assert_eq(env.secure.EnsurePool(1, 20), 0, "no buttons in combat")
        assert_eq(#env.calls("CreateFrame"), 0, "no new CreateFrame entries")
        assert_eq(env.secure.PoolCount(1), 0, "the pool stays empty")
    end)
end

return tests
