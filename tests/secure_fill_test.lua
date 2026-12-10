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

function tests.FillSetsCooldowns(ns, assert_eq)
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

        -- Slot (0,1) holds an item on cooldown, slot (0,2) is empty.
        local item = {
            iconFileID = 135, quality = 2, hyperlink = "link",
            stackCount = 1, isLocked = false, isBound = false,
        }
        local cooldownReads = {}
        env.set("C_Container", {
            GetContainerItemInfo = function(bag, slot)
                if bag == 0 and slot == 1 then
                    return item
                end
                return nil
            end,
            GetContainerItemCooldown = function(bag, slot)
                cooldownReads[#cooldownReads + 1] = { bag = bag, slot = slot }
                return 100, 3600, 1
            end,
        })

        local parent = _G.CreateFrame("Frame")
        Secure.Init(parent)
        assert_eq(Secure.EnsurePool(0, 2), 2, "two buttons created")

        local buttons = {}
        for _, frame in ipairs(created) do
            if frame.kind == "ItemButton" then
                buttons[frame.id] = frame
            end
        end

        -- Fake frames have no Cooldown child, so the tests provide one.
        buttons[1].Cooldown = {}
        buttons[2].Cooldown = {}

        local anchor = _G.CreateFrame("Frame")
        local cells = { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } }
        assert_eq(Secure.Place(cells, anchor, function(index)
            return index * 10, 0
        end), true, "both cells placed")

        local cooldownCalls, tintCalls = {}, {}
        env.set("CooldownFrame_Set", function(frame, start, duration, enable)
            cooldownCalls[#cooldownCalls + 1] =
                { frame = frame, start = start, duration = duration,
                    enable = enable }
        end)
        env.set("SetItemButtonTextureVertexColor", function(button, r, g, b)
            tintCalls[#tintCalls + 1] = { button = button, r = r, g = g, b = b }
        end)

        env.combat = true
        assert_eq(Secure.Fill(), 2, "both buttons filled")

        -- The item slot starts its sweep; the empty slot is cleared.
        assert_eq(#cooldownCalls, 2, "CooldownFrame_Set once per button")
        assert_eq(cooldownCalls[1].frame, buttons[1].Cooldown,
            "sweep on slot 1's cooldown frame")
        assert_eq(cooldownCalls[1].start, 100, "slot 1 start")
        assert_eq(cooldownCalls[1].duration, 3600, "slot 1 duration")
        assert_eq(cooldownCalls[1].enable, 1, "slot 1 enable")
        assert_eq(cooldownCalls[2].frame, buttons[2].Cooldown,
            "clear on slot 2's cooldown frame")
        assert_eq(cooldownCalls[2].start, 0, "slot 2 start")
        assert_eq(cooldownCalls[2].duration, 0, "slot 2 duration")
        assert_eq(cooldownCalls[2].enable, 0, "slot 2 enable")

        -- Both icons stay at full strength.
        assert_eq(#tintCalls, 2, "one tint per button")
        assert_eq(tintCalls[1].button, buttons[1], "tint on slot 1")
        assert_eq(tintCalls[1].r, 1, "slot 1 red")
        assert_eq(tintCalls[1].g, 1, "slot 1 green")
        assert_eq(tintCalls[1].b, 1, "slot 1 blue")
        assert_eq(tintCalls[2].button, buttons[2], "tint on slot 2")
        assert_eq(tintCalls[2].r, 1, "slot 2 red")
        assert_eq(tintCalls[2].g, 1, "slot 2 green")
        assert_eq(tintCalls[2].b, 1, "slot 2 blue")

        -- The empty slot must not ask the client for a cooldown.
        assert_eq(#cooldownReads, 1, "cooldown read once")
        assert_eq(cooldownReads[1].bag, 0, "read for bag 0")
        assert_eq(cooldownReads[1].slot, 1, "read for slot 1 only")
    end)
end

function tests.FillGreysUnstartedCooldown(ns, assert_eq)
    fakes.run(function(env)
        local Secure = env.secure

        -- Capture every created frame so the pool button can be found.
        local created = {}
        local baseCreate = _G.CreateFrame
        env.set("CreateFrame", function(kind, name, parent, template)
            local frame = baseCreate(kind, name, parent, template)
            created[#created + 1] = frame
            return frame
        end)

        -- Slot (0,1) holds an item whose cooldown has not started.
        local item = {
            iconFileID = 135, quality = 2, hyperlink = "link",
            stackCount = 1, isLocked = false, isBound = false,
        }
        env.set("C_Container", {
            GetContainerItemInfo = function()
                return item
            end,
            GetContainerItemCooldown = function()
                return 100, 120, 0
            end,
        })

        local parent = _G.CreateFrame("Frame")
        Secure.Init(parent)
        assert_eq(Secure.EnsurePool(0, 1), 1, "one button created")

        local buttons = {}
        for _, frame in ipairs(created) do
            if frame.kind == "ItemButton" then
                buttons[frame.id] = frame
            end
        end

        -- Fake frames have no Cooldown child, so the test provides one.
        buttons[1].Cooldown = {}

        local anchor = _G.CreateFrame("Frame")
        assert_eq(Secure.Place({ { bag = 0, slot = 1 } }, anchor, function()
            return 10, 0
        end), true, "cell placed")

        env.set("CooldownFrame_Set", function() end)
        local tintCalls = {}
        env.set("SetItemButtonTextureVertexColor", function(button, r, g, b)
            tintCalls[#tintCalls + 1] = { button = button, r = r, g = g, b = b }
        end)

        env.combat = true
        assert_eq(Secure.Fill(), 1, "button filled")

        -- A cooldown that has not started greys the icon instead.
        assert_eq(#tintCalls, 1, "one tint")
        assert_eq(tintCalls[1].button, buttons[1], "tint on the button")
        assert_eq(tintCalls[1].r, 0.4, "unstarted cooldown red")
        assert_eq(tintCalls[1].g, 0.4, "unstarted cooldown green")
        assert_eq(tintCalls[1].b, 0.4, "unstarted cooldown blue")
    end)
end

function tests.ShowCooldownWithoutCooldownField(ns, assert_eq)
    fakes.run(function(env)
        local Secure = env.secure

        -- No cooldown globals at all: the button has no Cooldown field,
        -- so ShowCooldown must return before touching anything.
        env.set("CooldownFrame_Set", nil)
        env.set("SetItemButtonTextureVertexColor", nil)
        local button = {}
        Secure.ShowCooldown(button, 0, 1)
        Secure.ShowCooldown(button)

        -- Fill also works for a pool button without a Cooldown field.
        env.set("C_Container", { GetContainerItemInfo = function()
            return nil
        end })

        local parent = _G.CreateFrame("Frame")
        Secure.Init(parent)
        assert_eq(Secure.EnsurePool(0, 1), 1, "one button created")

        local anchor = _G.CreateFrame("Frame")
        assert_eq(Secure.Place({ { bag = 0, slot = 1 } }, anchor, function()
            return 10, 0
        end), true, "cell placed")

        env.combat = true
        assert_eq(Secure.Fill(), 1, "fills without error")
    end)
end

return tests
