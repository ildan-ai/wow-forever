-- Tests for the Fill half of MehloBags/Secure.lua. Fill touches client
-- globals and frames, so every test runs inside fakes.run.
local ns = ...

local fakes = loadfile("tests/secure_fakes.lua")()

local tests = {}

local FILL_GLOBALS = {
    "SetItemButtonTexture", "SetItemButtonQuality",
    "SetItemButtonCount", "SetItemButtonDesaturated",
}

function tests.FillWorksInCombatWithoutTouchingLayout(ns, assert_eq)
    fakes.run(function(env)
        local Secure = env.secure

        -- Capture every created frame so pool buttons can be found by id.
        local created = {}
        local baseCreate = _G.CreateFrame
        env.set("CreateFrame", function(kind, name, parent, template)
            local frame = baseCreate(kind, name, parent, template)
            created[#created + 1] = frame
            return frame
        end)

        -- Slot (0,1) holds an item, slot (0,2) is empty.
        local item = {
            iconFileID = 135, quality = 2, hyperlink = "link",
            stackCount = 5, isLocked = true, isBound = false,
        }
        env.set("C_Container", { GetContainerItemInfo = function(bag, slot)
            if bag == 0 and slot == 1 then
                return item
            end
            return nil
        end })

        -- Build the pool and place both cells while not in combat.
        local parent = _G.CreateFrame("Frame")
        Secure.Init(parent)
        assert_eq(Secure.EnsurePool(0, 2), 2, "two buttons created")

        local buttons = {}
        for _, frame in ipairs(created) do
            if frame.kind == "ItemButton" then
                buttons[frame.id] = frame
            end
        end

        local anchor = _G.CreateFrame("Frame")
        local cells = { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } }
        assert_eq(Secure.Place(cells, anchor, function(index)
            return index * 10, 0
        end), true, "both cells placed")

        -- Recording stubs for the four SetItemButton* globals.
        local calls = {}
        for _, name in ipairs(FILL_GLOBALS) do
            local list = {}
            calls[name] = list
            env.set(name, function(button, ...)
                list[#list + 1] = { button = button, args = { ... } }
            end)
        end

        -- Fill runs in combat and must only fill, never touch layout.
        local extraCalls = {}
        env.clear()
        env.combat = true
        local filled = Secure.Fill(function(button, bag, slot, info)
            extraCalls[#extraCalls + 1] = {
                button = button, bag = bag, slot = slot, info = info,
            }
        end)
        assert_eq(filled, 2, "both buttons filled")

        -- The item slot gets icon, quality, link, count and locked flag.
        assert_eq(calls.SetItemButtonTexture[1].button, buttons[1], "texture on slot 1")
        assert_eq(calls.SetItemButtonTexture[1].args[1], 135, "icon id passed")
        assert_eq(calls.SetItemButtonQuality[1].button, buttons[1], "quality on slot 1")
        assert_eq(calls.SetItemButtonQuality[1].args[1], 2, "quality passed")
        assert_eq(calls.SetItemButtonQuality[1].args[2], "link", "hyperlink passed")
        assert_eq(calls.SetItemButtonCount[1].button, buttons[1], "count on slot 1")
        assert_eq(calls.SetItemButtonCount[1].args[1], 5, "stack count passed")
        assert_eq(calls.SetItemButtonDesaturated[1].button, buttons[1], "desaturated on slot 1")
        assert_eq(calls.SetItemButtonDesaturated[1].args[1], true, "locked flag passed")

        -- The empty slot gets nil for every value argument.
        for _, name in ipairs(FILL_GLOBALS) do
            local record = calls[name][2]
            assert_eq(record.button, buttons[2], name .. " on slot 2")
            assert_eq(record.args[1], nil, name .. " value is nil without info")
            assert_eq(record.args[2], nil, name .. " second value is nil without info")
        end

        -- Filling must not show, hide, move or create any frame.
        for _, name in ipairs({ "Show", "Hide", "SetPoint", "ClearAllPoints", "CreateFrame" }) do
            assert_eq(#env.calls(name), 0, "no " .. name .. " call while filling")
        end

        -- extra sees button, bag, slot and info for both slots.
        assert_eq(#extraCalls, 2, "extra called once per button")
        assert_eq(extraCalls[1].button, buttons[1], "extra gets the item button")
        assert_eq(extraCalls[1].bag, 0, "extra gets the bag")
        assert_eq(extraCalls[1].slot, 1, "extra gets the slot")
        assert_eq(extraCalls[1].info, item, "extra gets the info table")
        assert_eq(extraCalls[2].button, buttons[2], "extra gets the empty button")
        assert_eq(extraCalls[2].bag, 0, "extra gets the bag")
        assert_eq(extraCalls[2].slot, 2, "extra gets the slot")
        assert_eq(extraCalls[2].info, nil, "extra gets nil info without an item")
    end)
end

function tests.FillSkipsMissingGlobals(ns, assert_eq)
    fakes.run(function(env)
        local Secure = env.secure

        -- Slot data is available, but the four setter globals are nil.
        env.set("C_Container", { GetContainerItemInfo = function()
            return nil
        end })
        for _, name in ipairs(FILL_GLOBALS) do
            env.set(name, nil)
        end

        local parent = _G.CreateFrame("Frame")
        Secure.Init(parent)
        assert_eq(Secure.EnsurePool(0, 2), 2, "two buttons created")

        local anchor = _G.CreateFrame("Frame")
        local cells = { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } }
        assert_eq(Secure.Place(cells, anchor, function(index)
            return index, 0
        end), true, "both cells placed")

        -- Fill must skip each nil global instead of erroring, even in combat.
        env.combat = true
        assert_eq(Secure.Fill(), 2, "fills without error")
    end)
end

return tests
