-- Tests for the BattlepayItemTexture / NewItemTexture handling in
-- MehloBags/Secure.lua. The Blizzard ContainerFrameItemButtonTemplate
-- ships with those child textures shown; EnsurePool and Fill must keep
-- them hidden on every pool button.
local ns = ...

local fakes = loadfile("tests/secure_fakes.lua")()

local tests = {}

-- withTemplateChildren(body): wrap CreateFrame so every ItemButton gets
-- the two template child textures as plain fake tables. Each child starts
-- shown (as on the client) and hides/shows only its own shown flag; the
-- children never touch env.log. body receives the list of decorated
-- buttons in creation order.
local function withTemplateChildren(env, body)
    local buttons = {}
    local baseCreate = _G.CreateFrame
    env.set("CreateFrame", function(kind, name, parent, template)
        local frame = baseCreate(kind, name, parent, template)
        if kind == "ItemButton" then
            for _, childName in ipairs({ "BattlepayItemTexture", "NewItemTexture" }) do
                frame[childName] = {
                    shown = true,
                    Hide = function(self) self.shown = false end,
                    Show = function(self) self.shown = true end,
                }
            end
            buttons[#buttons + 1] = frame
        end
        return frame
    end)
    body(buttons)
end

function tests.EnsurePoolHidesTheStoreHighlightOnEveryNewButton(ns, assert_eq)
    fakes.run(function(env)
        withTemplateChildren(env, function(buttons)
            local Secure = env.secure

            -- The pool needs a host, so Init first and start from a clean log.
            env.secure.Init({})
            env.clear()

            assert_eq(Secure.EnsurePool(0, 3), 3, "three buttons created")
            assert_eq(#buttons, 3, "three decorated buttons collected")

            for index, button in ipairs(buttons) do
                assert_eq(button.BattlepayItemTexture.shown, false,
                    "button " .. index .. " hides BattlepayItemTexture")
                assert_eq(button.NewItemTexture.shown, false,
                    "button " .. index .. " hides NewItemTexture")
            end
        end)
    end)
end

function tests.FillKeepsTheStoreHighlightHidden(ns, assert_eq)
    fakes.run(function(env)
        withTemplateChildren(env, function(buttons)
            local Secure = env.secure

            -- No container data at all: Fill only has to keep the
            -- textures hidden, never fill real items.
            env.set("C_Container", { GetContainerItemInfo = function()
                return nil
            end })

            local parent = _G.CreateFrame("Frame")
            Secure.Init(parent)
            assert_eq(Secure.EnsurePool(0, 2), 2, "two buttons created")
            assert_eq(#buttons, 2, "two decorated buttons collected")

            local anchor = _G.CreateFrame("Frame")
            local cells = { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } }
            assert_eq(Secure.Place(cells, anchor, function(index)
                return index * 10, 0
            end), true, "both cells placed")

            -- Simulate the client showing both textures on both buttons.
            for _, button in ipairs(buttons) do
                button.BattlepayItemTexture.shown = true
                button.NewItemTexture.shown = true
            end

            -- Fill (even in combat) must hide both textures again.
            env.combat = true
            assert_eq(Secure.Fill(), 2, "fills both empty buttons")

            for index, button in ipairs(buttons) do
                assert_eq(button.BattlepayItemTexture.shown, false,
                    "fill hides BattlepayItemTexture on button " .. index)
                assert_eq(button.NewItemTexture.shown, false,
                    "fill hides NewItemTexture on button " .. index)
            end
        end)
    end)
end

function tests.FillSurvivesButtonsWithoutTheChildren(ns, assert_eq)
    fakes.run(function(env)
        local Secure = env.secure

        -- Plain fake buttons: no template children at all, so Fill must
        -- not assume the textures exist.
        env.set("C_Container", { GetContainerItemInfo = function()
            return nil
        end })

        local parent = _G.CreateFrame("Frame")
        Secure.Init(parent)
        assert_eq(Secure.EnsurePool(0, 2), 2, "two buttons created")

        local anchor = _G.CreateFrame("Frame")
        local cells = { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } }
        assert_eq(Secure.Place(cells, anchor, function(index)
            return index * 10, 0
        end), true, "both cells placed")

        assert_eq(Secure.Fill(), 2, "fills without touching missing children")
    end)
end

return tests
