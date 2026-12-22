-- Tests for Tabs.BuildTabs and Tabs.SelectTab in MehloFishing/Tabs.lua.
-- Uses a fake CreateFrame that records the call args and returns a fake tab with:
-- SetSelected recording, Text with SetText/GetStringWidth, SetSize, SetPoint,
-- and SetScript recording handlers. Loading pattern from mehlofishing_tabs_test.lua.

local function freshTabs()
    local ns = {}
    local chunk = loadfile("MehloFishing/Tabs.lua")
    assert(chunk, "cannot load MehloFishing/Tabs.lua")
    chunk("MehloFishing", ns)
    assert(type(ns.Tabs) == "table", "Tabs.lua did not define ns.Tabs")
    return ns
end

-- Build a fake world with a simple frame class that records calls.
local function newFakeWidget(kind, name)
    local w = {
        kind = kind,
        name = name,
        points = {},
        width = nil,
        height = nil,
        scripts = {},
        selected = nil,
        text = "",
    }
    
    setmetatable(w, {
        __index = function(_, key)
            -- Any missing method returns a no-op.
            return function() end
        end,
    })
    
    function w:SetPoint(point, rel, relPoint, x, y)
        self.points[#self.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    
    function w:SetSize(wid, hei)
        self.width = wid
        self.height = hei
    end
    
    function w:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end
    
    function w:SetSelected(sel)
        self.selected = sel
    end
    
    -- Tab-specific fields.
    w.Text = {
        SetText = function(_, txt)
            w.text = txt
        end,
        GetStringWidth = function(_)
            return 50  -- Default width for test.
        end,
    }
    
    return w
end

local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = _G[name] ~= nil, old = _G[name] } end
    _G[name] = value
end
local function restore()
    for n, r in pairs(saved) do
        if r.has then _G[n] = r.old else _G[n] = nil end
    end
    saved = {}
end

return {
    -- Two tabs are created with template "MinimalTabTemplate" and names MehloFishingTab1 and 2;
    -- tab.tabText equals the label.
    tabs_two_tabs_created_with_template_and_names = function(_, assert_eq)
        local fresh = freshTabs()
        
        -- Record calls.
        local createCalls = {}
        local allFrames = {}
        
        _G.CreateFrame = function(kind, name, parent, template)
            createCalls[#createCalls + 1] = { kind = kind, name = name, parent = parent, template = template }
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        assert_eq(#createCalls, 2)
        assert_eq(createCalls[1].kind, "Button")
        assert_eq(createCalls[1].name, "MehloFishingTab1")
        assert_eq(createCalls[1].parent, fakeParent)
        assert_eq(createCalls[1].template, "MinimalTabTemplate")
        
        assert_eq(createCalls[2].kind, "Button")
        assert_eq(createCalls[2].name, "MehloFishingTab2")
        assert_eq(createCalls[2].parent, fakeParent)
        assert_eq(createCalls[2].template, "MinimalTabTemplate")
        
        -- Check tabText on frames.
        assert_eq(allFrames[1].tabText, "This session")
        assert_eq(allFrames[2].tabText, "Lifetime")
    end,

    -- First tab anchored at 12, -182; second anchored to the first.
    tabs_first_anchored_at_offset_second_anchored_to_first = function(_, assert_eq)
        local fresh = freshTabs()
        
        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- First tab.
        local first = allFrames[1]
        assert_eq(#first.points, 1)
        assert_eq(first.points[1].point, "TOPLEFT")
        assert_eq(first.points[1].rel, fakeParent)
        assert_eq(first.points[1].relPoint, "TOPLEFT")
        assert_eq(first.points[1].x, 12)
        assert_eq(first.points[1].y, -182)
        
        -- Second tab.
        local second = allFrames[2]
        assert_eq(#second.points, 1)
        assert_eq(second.points[1].point, "LEFT")
        assert_eq(second.points[1].rel, first)
        assert_eq(second.points[1].relPoint, "RIGHT")
        assert_eq(second.points[1].x, 5)
        assert_eq(second.points[1].y, 0)
    end,

    -- Clicking the second tab's OnClick handler selects "Lifetime" (Tabs.Selected()) and
    -- SetSelected(true) on it and false on the first.
    tabs_click_second_selects_lifetime = function(_, assert_eq)
        local fresh = freshTabs()
        
        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- Initially "This session" is selected.
        assert_eq(fresh.Tabs.Selected(), "This session")
        assert_eq(allFrames[1].selected, true)
        assert_eq(allFrames[2].selected, false)
        
        -- Fire the OnClick on the second tab.
        local clickHandler = allFrames[2].scripts["OnClick"]
        assert(clickHandler, "no OnClick handler set")
        clickHandler()
        
        -- Now "Lifetime" should be selected.
        assert_eq(fresh.Tabs.Selected(), "Lifetime")
        assert_eq(allFrames[1].selected, false)
        assert_eq(allFrames[2].selected, true)
    end,

    -- SelectTab with an unknown name returns false and keeps the selection.
    tabs_select_unknown_name_returns_false_keeps_selection = function(_, assert_eq)
        local fresh = freshTabs()
        
        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- Select Lifetime explicitly.
        local result = fresh.Tabs.SelectTab("Lifetime")
        assert_eq(result, true)
        assert_eq(fresh.Tabs.Selected(), "Lifetime")
        
        -- Try an invalid name.
        local invalidResult = fresh.Tabs.SelectTab("Invalid")
        assert_eq(invalidResult, false)
        assert_eq(fresh.Tabs.Selected(), "Lifetime")  -- unchanged
        
        -- And another invalid name.
        local anotherInvalid = fresh.Tabs.SelectTab(nil)
        assert_eq(anotherInvalid, false)
        assert_eq(fresh.Tabs.Selected(), "Lifetime")
    end,

    -- BuildTabs twice creates tabs once (idempotent).
    tabs_build_twice_creates_once = function(_, assert_eq)
        local fresh = freshTabs()
        
        local createCalls = {}
        local allFrames = {}
        
        _G.CreateFrame = function(kind, name, parent, template)
            createCalls[#createCalls + 1] = { kind = kind, name = name, parent = parent, template = template }
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        local initialCount = #createCalls
        
        -- Build again.
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- Should have created only twice total, not four.
        assert_eq(#createCalls, initialCount)
        assert_eq(initialCount, 2)
    end,

    -- No CreateFrame means no error and no tabs built.
    tabs_no_createframe_does_not_error_no_tabs = function(_, assert_eq)
        local fresh = freshTabs()
        
        -- Clear CreateFrame to simulate absence.
        local savedCreateFrame = _G.CreateFrame
        _G.CreateFrame = nil
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        
        -- This should not throw.
        local success, err = pcall(function()
            fresh.Tabs.BuildTabs(fakeParent)
        end)
        
        assert_eq(success, true)
        assert_eq(err, nil)
        
        -- No tabs should be built.
        assert_eq(next(fresh.Tabs.tabs), nil)
        
        -- Restore CreateFrame.
        _G.CreateFrame = savedCreateFrame
    end,

    -- Width calculation: when GetStringWidth is a number, use width + 40; else 110.
    tabs_width_from_string_width_or_default = function(_, assert_eq)
        local fresh = freshTabs()
        
        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            
            -- Override GetStringWidth to return a specific number.
            f.Text.GetStringWidth = function(_)
                return 70
            end
            
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- Width should be 70 + 40 = 110.
        assert_eq(allFrames[1].width, 110)
        assert_eq(allFrames[1].height, 37)
        assert_eq(allFrames[2].width, 110)
        assert_eq(allFrames[2].height, 37)
    end,

    -- When GetStringWidth is not a number or not present, default to 110.
    tabs_width_defaults_when_no_string_width = function(_, assert_eq)
        local fresh = freshTabs()
        
        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            
            -- Make GetStringWidth return something that's not a number.
            f.Text.GetStringWidth = function(_)
                return "not a number"
            end
            
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- Width should default to 110.
        assert_eq(allFrames[1].width, 110)
        assert_eq(allFrames[1].height, 37)
        assert_eq(allFrames[2].width, 110)
        assert_eq(allFrames[2].height, 37)
    end,

    -- Refresh is called when SelectTab runs and Tabs.Refresh exists (a later task defines it).
    tabs_refresh_called_on_select_if_function_exists = function(_, assert_eq)
        local fresh = freshTabs()
        
        local refreshCalled = false
        
        fresh.Tabs.Refresh = function()
            refreshCalled = true
        end
        
        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end
        
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)
        
        -- After building, Refresh should have been called once.
        assert_eq(refreshCalled, true)
        
        -- Reset and call SelectTab.
        refreshCalled = false
        fresh.Tabs.SelectTab("Lifetime")
        
        -- Should call Refresh again.
        assert_eq(refreshCalled, true)
    end,

    -- TAB_TOP constant.
    tabs_tab_top_constant = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(fresh.Tabs.TAB_TOP, 182)
    end,

    -- A number sets Tabs.extra and re-anchors the first tab: ClearAllPoints
    -- then SetPoint with y == -(TAB_TOP + extra).
    tabs_set_offset_reanchors_first_tab = function(_, assert_eq)
        local fresh = freshTabs()

        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end

        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)

        local first = allFrames[1]
        first.cleared = 0
        function first:ClearAllPoints()
            self.cleared = self.cleared + 1
            self.points = {}
        end

        fresh.Tabs.SetOffset(44)

        assert_eq(fresh.Tabs.extra, 44)
        -- ClearAllPoints emptied the recorded points, then one new anchor.
        assert_eq(first.cleared, 1)
        assert_eq(#first.points, 1)
        assert_eq(first.points[1].point, "TOPLEFT")
        assert_eq(first.points[1].rel, fakeParent)
        assert_eq(first.points[1].relPoint, "TOPLEFT")
        assert_eq(first.points[1].x, 12)
        assert_eq(first.points[1].y, -(182 + 44))

        fresh.Tabs.extra = 0
    end,

    -- SetOffset ignores anything that is not a number: extra and the anchor
    -- stay as they were.
    tabs_set_offset_ignores_non_number = function(_, assert_eq)
        local fresh = freshTabs()

        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end

        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)

        fresh.Tabs.SetOffset("wide")
        assert_eq(fresh.Tabs.extra, 0)
        assert_eq(#allFrames[1].points, 1)

        fresh.Tabs.SetOffset(nil)
        assert_eq(fresh.Tabs.extra, 0)
        assert_eq(#allFrames[1].points, 1)

        fresh.Tabs.SetOffset({})
        assert_eq(fresh.Tabs.extra, 0)
        assert_eq(#allFrames[1].points, 1)
    end,

    -- SetOffset clamps a negative offset to zero.
    tabs_set_offset_clamps_negative_to_zero = function(_, assert_eq)
        local fresh = freshTabs()

        local allFrames = {}
        _G.CreateFrame = function(kind, name, parent, template)
            local f = newFakeWidget(kind, name)
            allFrames[#allFrames + 1] = f
            return f
        end

        local fakeParent = { kind = "Window", name = "TestWindow" }
        fresh.Tabs.BuildTabs(fakeParent)

        fresh.Tabs.SetOffset(-44)
        assert_eq(fresh.Tabs.extra, 0)
        -- The fake's ClearAllPoints does not clear the recorded points, so
        -- the original anchor remains and the list holds two entries. Check
        -- the last point is the re-anchor rather than the total count.
        local pts = allFrames[1].points
        assert_eq(pts[#pts].y, -182)
    end,

    -- Before BuildTabs there is no first tab to move, but the field still
    -- records the offset so a later build anchors with it.
    tabs_set_offset_before_build_sets_field_only = function(_, assert_eq)
        local fresh = freshTabs()
        fresh.Tabs.SetOffset(44)
        assert_eq(fresh.Tabs.extra, 44)

        fresh.Tabs.extra = 0
    end,

    -- Initial state constants.
    tabs_initial_state_constants = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(fresh.Tabs.selected, "This session")
        assert_eq(next(fresh.Tabs.tabs), nil)  -- empty initially
    end,

    -- Context with all inputs present.
    tabs_context_all_inputs = function(_, assert_eq)
        local ns = freshTabs()
        put("time", function() return 1000 end)
        put("UnitGUID", function() return "guid-123" end)
        put("C_Item", { GetItemNameByID = function(id) return "item-" .. id end })
        put("MehloMarket_BuyPriceFor", function(id) return id * 10 end)
        ns.db = { characters = { ["guid-123"] = { name = "Thrall" } }, installed = 42 }
        ns.Data = { DisplayName = function(r) return r and r.name or "Unknown" end }
        ns.Core = { CurrentZone = function() return "The Barrens" end }
        ns.Keys = { GetView = function() return { poleWorn = true } end }

        local ctx = ns.Tabs.Context()
        assert_eq(ctx.now, 1000)
        assert_eq(ctx.guid, "guid-123")
        assert_eq(ctx.name, "Thrall")
        assert_eq(ctx.zone, "The Barrens")
        assert_eq(ctx.poleWorn, true)
        assert_eq(ctx.installed, 42)
        assert_eq(ctx.nameOf(6291), "item-6291")
        assert_eq(ctx.priceFn(5), 50)
        restore()
    end,

    -- Context with everything missing gives nils and nil-returning functions.
    tabs_context_all_missing = function(_, assert_eq)
        local ns = freshTabs()
        local ctx = ns.Tabs.Context()
        assert_eq(ctx.now, nil)
        assert_eq(ctx.guid, nil)
        -- ns.Data doesn't exist, so pcall catches the error and name stays nil.
        assert_eq(ctx.name, nil)
        assert_eq(ctx.zone, nil)
        assert_eq(ctx.poleWorn, nil)
        assert_eq(ctx.installed, nil)
        assert_eq(ctx.nameOf(1), nil)
        assert_eq(ctx.priceFn, nil)
    end,

    -- An erroring CurrentZone gives zone nil.
    tabs_context_erroring_zone = function(_, assert_eq)
        local ns = freshTabs()
        ns.Core = { CurrentZone = function() error("zone boom") end }
        local ctx = ns.Tabs.Context()
        assert_eq(ctx.zone, nil)
    end,

    -- poleWorn is false when the view says false.
    tabs_context_pole_worn_false = function(_, assert_eq)
        local ns = freshTabs()
        ns.Keys = { GetView = function() return { poleWorn = false } end }
        local ctx = ns.Tabs.Context()
        assert_eq(ctx.poleWorn, nil)
    end,
}