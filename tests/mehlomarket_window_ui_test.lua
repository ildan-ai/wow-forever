local ns = ...

-- UI-level Window.lua tests: build the window against the fake client world
-- and read what the fakes recorded; the client flips a check before OnClick
-- runs, so tests SetChecked first.
local H = assert(loadfile("tests/mehlomarket_window_fakes.lua"))()

-- The client flips the check first: SetChecked, then the click handler sees
-- the new state through GetChecked.
local function click(box, value)
    box:SetChecked(value)
    box.scripts.OnClick(box)
end

local tests = {}

function tests.ToggleShowsHidesAndBuildsOnce(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        assert_eq(mns.Window.frame, nil, "nothing built before the first toggle")

        mns.Window.Toggle()
        local win = _G.MehloMarketWindow
        assert_eq(type(win), "table", "first toggle built the frame")
        assert_eq(win.name, "MehloMarketWindow", "frame name")
        assert_eq(win.template, "ButtonFrameTemplate", "frame template")
        assert_eq(mns.Window.frame, win, "Window.frame is the window")
        assert_eq(win:IsShown(), true, "first toggle shows")
        assert_eq(win.width, 340, "window width")
        assert_eq(win.height, 300, "window height without a build note")

        mns.Window.Toggle()
        assert_eq(win:IsShown(), false, "second toggle hides")
        mns.Window.Toggle()
        assert_eq(win:IsShown(), true, "third toggle shows again")

        -- The name is registered for escape-close exactly once.
        local count = 0
        for _, name in ipairs(_G.UISpecialFrames) do
            if name == "MehloMarketWindow" then count = count + 1 end
        end
        assert_eq(count, 1, "UISpecialFrames lists the name exactly once")
    end)
end

function tests.NoSecureTemplatesAndTogglesInCombat(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        world.combat = true

        mns.Window.Toggle()
        local win = _G.MehloMarketWindow
        assert_eq(win:IsShown(), true, "builds and shows in combat")
        mns.Window.Toggle()
        assert_eq(win:IsShown(), false, "hides in combat")
        mns.Window.Toggle()
        assert_eq(win:IsShown(), true, "shows again in combat")

        for _, frame in ipairs(world.frames) do
            local template = frame.template or ""
            assert_eq(template:find("Secure", 1, true), nil,
                "no Secure template, saw " .. tostring(template))
        end
    end)
end

function tests.WidgetsLabelsAndCheckedState(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local w = mns.Window.w

        local labels = {
            "Vendor price", "Lowest buyout", "Market value",
            "Disenchant estimate", "Advice: vendor, auction or disenchant",
            "Which of your characters needs it",
        }
        for i = 1, 6 do
            assert_eq(type(w.boxes[i]), "table", "box " .. i .. " exists")
            assert_eq(w.boxes[i].template, "UICheckButtonTemplate",
                "box " .. i .. " template")
            assert_eq(w.labels[i].text, labels[i], "label " .. i .. " text")
            assert_eq(w.boxes[i]:GetChecked(),
                mns.db.settings[mns.Settings.CHECKBOXES[i].key],
                "box " .. i .. " checked matches the setting on open")
            -- The label must be inside the click area.
            assert_eq(type(w.boxes[i].hitInsets), "table",
                "box " .. i .. " set hit rect insets")
            assert_eq(w.boxes[i].hitInsets[2] < 0, true,
                "box " .. i .. " hit insets right is negative")
        end
        assert_eq(type(w.age), "table", "age fontstring exists")
        assert_eq(type(w.countLabel), "table", "countLabel fontstring exists")
        assert_eq(type(w.count), "table", "count fontstring exists")
        assert_eq(type(w.note), "table", "note fontstring exists")
        assert_eq(type(w.pricesRow), "table", "pricesRow frame exists")
    end)
end

function tests.BoxClickWritesAllSixKeys(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local w = mns.Window.w

        for i = 1, 6 do
            local key = mns.Settings.CHECKBOXES[i].key
            local box = w.boxes[i]
            mns.db.settings[key] = false
            click(box, true)
            assert_eq(mns.db.settings[key], true, key .. " click on writes true")
            click(box, false)
            assert_eq(mns.db.settings[key], false, key .. " click off writes false")
        end
    end)
end

function tests.BoxClickCallsSettingsSetValue(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()

        -- Minimal stand-in for the client settings API.
        local objects = {}
        _G.Settings = {
            RegisterVerticalLayoutCategory = function() return {}, {} end,
            RegisterAddOnCategory = function() end,
            CreateCheckbox = function() end,
            RegisterAddOnSetting = function(_, variable, key, tbl)
                local object = { key = key, tbl = tbl, values = {} }
                function object:SetValue(value)
                    self.values[#self.values + 1] = value
                    self.tbl[self.key] = value
                end
                objects[key] = object
                return object
            end,
        }
        assert_eq(mns.Settings.RegisterCategory() ~= nil, true,
            "RegisterCategory ran with the API present")

        mns.Window.Toggle()
        local w = mns.Window.w
        for i = 1, 6 do
            local key = mns.Settings.CHECKBOXES[i].key
            local box = w.boxes[i]
            mns.db.settings[key] = false
            click(box, true)
            local object = objects[key]
            assert_eq(type(object), "table", key .. " got a setting object")
            assert_eq(object.values[#object.values], true,
                key .. " SetValue called with true")
            click(box, false)
            assert_eq(object.values[#object.values], false,
                key .. " SetValue called with false")
        end
    end)
end

function tests.SettingChangedDirectlyShowsOnReopen(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local w = mns.Window.w
        local key = mns.Settings.CHECKBOXES[2].key -- buyout, default true
        assert_eq(w.boxes[2]:GetChecked(), mns.db.settings[key],
            "checked matches on first open")

        mns.Window.Toggle() -- close
        mns.db.settings[key] = not mns.db.settings[key]
        mns.Window.Toggle() -- reopen
        w = mns.Window.w
        assert_eq(w.boxes[2]:GetChecked(), mns.db.settings[key],
            "reopened box reflects the changed setting")
    end)
end

function tests.BoxHoverShowsTooltip(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local w = mns.Window.w

        for i = 1, 6 do
            local box = w.boxes[i]
            local base = #world.tooltip
            box.scripts.OnEnter(box)
            local owner = world.tooltip[base + 1]
            assert_eq(owner.kind, "SetOwner", "box " .. i .. " SetOwner first")
            assert_eq(owner.args[1], box, "box " .. i .. " owned by the box")
            assert_eq(owner.args[2], "ANCHOR_RIGHT", "box " .. i .. " anchor")
            local text = world.tooltip[base + 2]
            assert_eq(text.kind, "SetText", "box " .. i .. " SetText second")
            assert_eq(text.args[1], w.labels[i].text,
                "box " .. i .. " header is the label")
            local line = world.tooltip[base + 3]
            assert_eq(line.kind, "AddLine", "box " .. i .. " AddLine third")
            assert_eq(line.args[1], mns.Settings.CHECKBOXES[i].tooltip,
                "box " .. i .. " tooltip line")
            assert_eq(world.tooltip[base + 4].kind, "Show",
                "box " .. i .. " Show last")
            box.scripts.OnLeave(box)
            assert_eq(world.tooltip[base + 5].kind, "Hide",
                "box " .. i .. " OnLeave hides")
        end
    end)
end

function tests.AgeRowStatesAndColors(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local now = world.now
        mns.Window.Toggle()
        local w = mns.Window.w

        -- Record the colours the refresh paints from now on.
        local colors = {}
        w.age.SetTextColor = function(self, r, g, b)
            colors[#colors + 1] = { r, g, b }
        end

        assert_eq(w.age.text, "none yet", "no scan reads none yet")
        mns.Window.Toggle(); mns.Window.Toggle()
        w = mns.Window.w
        local red = colors[#colors]
        assert_eq(red[1], 1, "none yet red")
        assert_eq(red[2], 0.5, "none yet green")
        assert_eq(red[3], 0.25, "none yet blue")

        mns.db.replicateDelivered = now - 86400
        mns.Window.Toggle(); mns.Window.Toggle()
        w = mns.Window.w
        assert_eq(w.age.text, "1 day old", "delivered snapshot age")
        local white = colors[#colors]
        assert_eq(white[1], 1, "delivered red")
        assert_eq(white[2], 1, "delivered green")
        assert_eq(white[3], 1, "delivered blue")

        mns.db.replicateRequested = now - 10
        mns.Window.Toggle(); mns.Window.Toggle()
        w = mns.Window.w
        assert_eq(w.age.text, "loading", "requested snapshot reads loading")
    end)
end

function tests.PricesArrivingUpdateAgeWhileOpen(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local win, w = mns.Window.frame, mns.Window.w
        assert_eq(w.age.text, "none yet", "opened with no scan")

        mns.db.replicateDelivered = world.now
        mns.db.prices = { [1] = { unit = 5, seen = world.now } }
        win.scripts.OnUpdate(win, 1.5)
        assert_eq(w.age.text, "just now", "age refreshed while open")
    end)
end

function tests.PricesRowTooltipCountsItems(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()

        mns.db.prices = {
            [1] = { unit = 5, seen = 100, history = { { day = 1, unit = 5 } } },
            [2] = { unit = 7, seen = 200 },
            [3] = { seen = 300, history = { { day = 1, unit = 2 } } },
        }
        mns.Window.Toggle(); mns.Window.Toggle()
        local w = mns.Window.w
        local base = #world.tooltip
        w.pricesRow.scripts.OnEnter(w.pricesRow)
        local found = nil
        for index = base + 1, #world.tooltip do
            local call = world.tooltip[index]
            if call.kind == "SetText" then found = call.args[1] end
        end
        assert_eq(found, "2 items have a price", "two counted entries")

        mns.db.prices = { [1] = { unit = 5, seen = 100 } }
        mns.Window.Toggle(); mns.Window.Toggle()
        w = mns.Window.w
        base = #world.tooltip
        w.pricesRow.scripts.OnEnter(w.pricesRow)
        found = nil
        for index = base + 1, #world.tooltip do
            local call = world.tooltip[index]
            if call.kind == "SetText" then found = call.args[1] end
        end
        assert_eq(found, "1 item has a price", "one counted entry")
    end)
end

function tests.CountLabelReadsKeepSnapshot(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local w = mns.Window.w
        assert_eq(w.countLabel.text, "Characters with known professions",
            "count label text")
        assert_eq(w.count.text, "needs Mehlo Skills",
            "no MehloSkillsDB reads the hint")

        mns.Keep.Snapshot = function() return { known = 9 } end
        mns.Window.Toggle(); mns.Window.Toggle()
        w = mns.Window.w
        assert_eq(w.count.text, "9", "known count is shown")
    end)
end

function tests.BuildNoteShowsAndResizes(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        _G.GetBuildInfo = function() return mns.Paths.build end
        mns.Window.Toggle()
        local win, w = mns.Window.frame, mns.Window.w
        assert_eq(w.note:IsShown(), false, "matching build hides the note")
        assert_eq(win.height, 300, "matching build keeps 300")

        _G.GetBuildInfo = function() return "9.9.9" end
        mns.Window.Toggle(); mns.Window.Toggle()
        win, w = mns.Window.frame, mns.Window.w
        assert_eq(w.note:IsShown(), true, "mismatched build shows the note")
        assert_eq(w.note.text, "Leveling data is for build " .. mns.Paths.build,
            "note text names the addon build")
        assert_eq(win.height, 316, "note grows the window to 316")
    end)
end

function tests.MergedPricesRefreshAnOpenWindowWithoutADelivery(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local win, w = mns.Window.frame, mns.Window.w
        assert_eq(w.age.text, "none yet", "opened with no scan")

        -- A partial (not complete) scan stores prices but no delivery time.
        mns.Market.MergePrices(mns.db,
            { [1] = { unit = 5, auctions = 1, quantity = 1 } }, world.now, false)
        win.scripts.OnUpdate(win, 1.5)
        assert_eq(w.age.text, "just now", "partial scan ages from prices")

        world.now = world.now + 7200
        mns.Market.MergePrices(mns.db,
            { [2] = { unit = 9, auctions = 1, quantity = 1 } }, world.now, false)
        win.scripts.OnUpdate(win, 1.5)
        assert_eq(w.age.text, "just now", "no delivery time keeps the age fresh")

        local base = #world.tooltip
        w.pricesRow.scripts.OnEnter(w.pricesRow)
        local found = nil
        for index = base + 1, #world.tooltip do
            local call = world.tooltip[index]
            if call.kind == "SetText" then found = call.args[1] end
        end
        assert_eq(found, "2 items have a price", "both merged prices counted")
    end)
end

return tests
