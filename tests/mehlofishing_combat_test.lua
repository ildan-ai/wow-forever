-- Combat lockdown tests: during a fight nothing secure or protected is
-- touched, the overrides are cleared at fight start, and the window shows
-- stand-in widgets while the real secure buttons sit outside the frame. The
-- fake world and put/restore pair follow tests/mehlofishing_env_test.lua and
-- tests/mehlofishing_icon_rows_test.lua; every test restores the globals.

local G = _G
local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = G[name] ~= nil, old = G[name] } end
    G[name] = value
end
local function restore()
    for n, r in pairs(saved) do
        if r.has then G[n] = r.old else G[n] = nil end
    end
    saved = {}
end

-- The strict fake world. A lockdown flag, a violation list, a timer queue and
-- a widget factory with the protection guards, then the full set of client
-- globals, and only then the addon modules load into a fresh namespace.
local function world(opts)
    opts = opts or {}
    local w = {}
    w.lockdown = false
    w.violations = {}
    w.rightDown = false
    w.stopped = nil
    w.equipped = 6256
    w.bagItem = nil
    w.widgets = {}
    w.created = {}
    w.bindingCalls = {}
    w.timers = {}

    local function violate(msg)
        w.violations[#w.violations + 1] = msg
        error(msg, 0)
    end

    local function isInside(a, b)
        if a == b then return true end
        local p = a
        while p ~= nil do
            p = p.parent
            if p == b then return true end
        end
        return false
    end

    local function secure(x)
        return type(x) == "table" and type(x.template) == "string"
            and string.find(x.template, "Secure", 1, true) ~= nil
    end

    local function touchesWindow(sw, win)
        if isInside(sw, win) then return true end
        local pts = rawget(sw, "points") or {}
        for i = 1, #pts do
            local rel = pts[i][2]
            if type(rel) == "table" and isInside(rel, win) then return true end
        end
        return false
    end

    local function protectedWindow(win)
        for _, s in ipairs(w.widgets) do
            if secure(s) and touchesWindow(s, win) then return true end
        end
        return false
    end

    -- A non-secure widget is protected when it sits inside a protected window.
    local function isProtected(x)
        if secure(x) then return false end
        local p = x
        while p ~= nil do
            if protectedWindow(p) then return true end
            p = p.parent
        end
        return false
    end

    local function newWidget(kind, name, parent, template)
        local v = {
            kind = kind, name = name, parent = parent, template = template,
            points = {}, scripts = {}, events = {}, unitEvents = {}, attrs = {},
            shown = true, enabled = true,
        }
        setmetatable(v, {
            __index = function(_, key)
                if type(key) == "string" and string.match(key, "^%u") then
                    return function() end
                end
                return nil
            end,
        })
        function v:SetParent(p) rawset(self, "parent", p) end
        function v:GetParent() return rawget(self, "parent") end
        function v:SetPoint(...)
            local a = { ... }
            if #a >= 5 then
                a.point, a.rel, a.relPoint, a.x, a.y = a[1], a[2], a[3], a[4], a[5]
            elseif #a == 3 then
                a.point, a.x, a.y = a[1], a[2], a[3]
            else
                a.point = a[1]
            end
            local pts = rawget(self, "points") or {}
            pts[#pts + 1] = a
            rawset(self, "points", pts)
        end
        function v:ClearAllPoints() rawset(self, "points", {}) end
        function v:SetSize(x, y) rawset(self, "size", { x, y }) end
        function v:SetWidth(x) rawset(self, "width", x) end
        function v:GetWidth() return rawget(self, "width") or 360 end
        function v:SetHeight(x) rawset(self, "height", x) end
        function v:GetHeight() return rawget(self, "height") or 572 end
        function v:Show() rawset(self, "shown", true) end
        function v:Hide() rawset(self, "shown", false) end
        function v:IsShown() return rawget(self, "shown") end
        function v:Enable() rawset(self, "enabled", true) end
        function v:Disable() rawset(self, "enabled", false) end
        function v:IsEnabled() return rawget(self, "enabled") end
        function v:SetText(t) rawset(self, "text", t) end
        function v:GetText() return rawget(self, "text") end
        function v:SetAttribute(k, val)
            local attrs = rawget(self, "attrs") or {}
            attrs[k] = val
            rawset(self, "attrs", attrs)
        end
        function v:GetAttribute(k)
            local attrs = rawget(self, "attrs")
            return attrs and attrs[k] or nil
        end
        function v:SetScript(n, h)
            local scripts = rawget(self, "scripts") or {}
            scripts[n] = h
            rawset(self, "scripts", scripts)
        end
        function v:RegisterEvent(n) rawget(self, "events")[n] = true end
        function v:RegisterUnitEvent(n, u)
            rawget(self, "events")[n] = nil
            rawget(self, "unitEvents")[n] = u
        end
        function v:StartMoving() end
        function v:StopMovingOrSizing() end
        function v:StartSizing(point) rawset(self, "sizing", point) end
        function v:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
        function v:CreateTexture()
            local t = newWidget("Texture", nil, self, nil)
            return t
        end
        function v:CreateFontString()
            local f = newWidget("FontString", nil, self, nil)
            return f
        end
        w.widgets[#w.widgets + 1] = v

        -- In lockdown a secure widget may not be moved, resized, shown, hidden,
        -- enabled, disabled or retexted; a protected non-secure widget may not
        -- be shown, hidden, moved, sized or re-anchored.
        local secureBlocked = {
            SetParent = true, SetPoint = true, ClearAllPoints = true, SetSize = true,
            SetWidth = true, SetHeight = true, Show = true, Hide = true, Enable = true,
            Disable = true, SetText = true, SetAttribute = true,
        }
        local protectedBlocked = {
            Show = true, Hide = true, StartMoving = true, StartSizing = true,
            StopMovingOrSizing = true, SetPoint = true, ClearAllPoints = true,
        }
        local names = {
            "SetParent", "SetPoint", "ClearAllPoints", "SetSize", "SetWidth",
            "SetHeight", "Show", "Hide", "Enable", "Disable", "SetText",
            "SetAttribute", "StartMoving", "StartSizing", "StopMovingOrSizing",
        }
        for _, mname in ipairs(names) do
            local orig = v[mname]
            v[mname] = function(self, ...)
                if w.lockdown then
                    if secure(self) and secureBlocked[mname] then
                        violate("secure widget " .. tostring(self.name) .. ": " .. mname .. " in lockdown")
                    end
                    if not secure(self) and protectedBlocked[mname] and isProtected(self) then
                        violate("protected widget " .. tostring(self.name) .. ": " .. mname .. " in lockdown")
                    end
                end
                return orig(self, ...)
            end
        end
        return v
    end

    w.isInside = isInside
    w.touchesWindow = touchesWindow
    w.secure = secure
    w.newWidget = newWidget
    w.find = function(name)
        for _, v in ipairs(w.created) do
            if v.name == name then return v end
        end
        return nil
    end

    -- Client globals. Binding writers record every call and refuse to write
    -- anything while lockdown holds.
    put("CreateFrame", function(kind, name, parent, template)
        local v = newWidget(kind, name, parent, template)
        w.created[#w.created + 1] = v
        if opts.inset == true and name == "MehloFishingBar" then
            local inset = newWidget("Frame", name .. "Inset", v, nil)
            inset:SetPoint("TOPLEFT", nil, nil, 4, -60)
            rawset(v, "Inset", inset)
        end
        return v
    end)
    put("UIParent", newWidget("Frame", "UIParent", nil, nil))
    put("UISpecialFrames", {})
    put("RegisterStateDriver", function() end)
    local function binding(fn)
        return function(frame, ...)
            w.bindingCalls[#w.bindingCalls + 1] = { fn = fn, frame = frame, ... }
            if w.lockdown then violate(fn .. " in lockdown") end
        end
    end
    put("SetOverrideBinding", binding("SetOverrideBinding"))
    put("SetOverrideBindingSpell", binding("SetOverrideBindingSpell"))
    put("ClearOverrideBindings", binding("ClearOverrideBindings"))
    put("IsMouseButtonDown", function(button)
        if button == "RightButton" then return w.rightDown end
        return false
    end)
    put("IsMouselooking", function() return true end)
    put("MouselookStop", function() w.stopped = true end)
    put("GetBindingKey", function() return "F1" end)
    put("GetBindingText", function(key) return key end)
    put("UnitGUID", function() return "Player-1" end)
    put("GetInventoryItemID", function() return w.equipped end)
    put("NUM_BAG_SLOTS", 0)
    w.containerNumSlots = function() return 1 end
    w.containerItem = function()
        if w.bagItem then return { itemID = w.bagItem, stackCount = 1 } end
    end
    put("C_Container", {
        GetContainerNumSlots = function(bag) return w.containerNumSlots(bag) end,
        GetContainerItemInfo = function(bag, slot) return w.containerItem(bag, slot) end,
    })
    put("C_Item", {
        GetItemNameByID = function(id) return "Item" .. id end,
        GetItemIconByID = function(id) return 1 end,
    })
    put("C_Timer", {
        After = function(_, fn) w.timers[#w.timers + 1] = fn end,
        NewTicker = function() return { Cancel = function() end } end,
    })
    put("InCombatLockdown", function() return w.lockdown end)
    put("GetCVar", function() return "0" end)
    put("SetCVar", function() end)
    put("UnitExists", function() return false end)
    put("UnitIsDeadOrGhost", function() return false end)
    put("GetWeaponEnchantInfo", function() return false end)
    put("GetItemInfo", function() return nil end)
    put("GetNumSkillLines", function() return 1 end)
    put("GetSkillLineInfo", function() return "Fishing", false, true, 34, 0, 0, 75 end)
    put("time", os.time)
    put("date", os.date)
    -- The globals Core.lua writes while it loads, reserved so restore clears them.
    put("BINDING_HEADER_MEHLOFISHING", nil)
    put("BINDING_NAME_CLICK MehloFishingKey:LeftButton", nil)
    put("MehloFishing_GetCatches", nil)
    put("MehloFishing_OnCompartmentClick", nil)

    -- Timers: runTimers(n) runs n batches (default 5); each batch takes the
    -- queued callbacks and clears the queue before running them.
    local function runTimers(batches)
        for _ = 1, batches or 5 do
            local batch = w.timers
            w.timers = {}
            for i = 1, #batch do batch[i]() end
        end
    end
    w.runTimers = runTimers

    -- The addon loads after the globals are in, Core creates its frames at load.
    local ns = {}
    local order = {
        "Data", "Pick", "Catches", "Session", "Body", "Tabs", "Rows", "Cvars",
        "Keys", "Env", "Core", "PlanStop", "Bar",
    }
    for _, f in ipairs(order) do
        local chunk = assert(loadfile("MehloFishing/" .. f .. ".lua"), "cannot load " .. f)
        chunk("MehloFishing", ns)
    end
    ns.db = { settings = {}, characters = {}, catches = {} }
    ns.Keys.Init(ns.Core.env, ns.db)
    w.ns = ns

    -- The fight edges. At the start the event fires while lockdown is still
    -- false, then lockdown closes; at the end lockdown opens first.
    w.fightStarts = function()
        ns.Core.OnEvent("PLAYER_REGEN_DISABLED")
        w.lockdown = true
    end
    w.fightEnds = function()
        w.lockdown = false
        ns.Core.OnEvent("PLAYER_REGEN_ENABLED")
    end
    return w
end

-- Run one test against a fresh world; the globals are always restored, even
-- when the body errors, and the error is rethrown afterwards.
local function runWorld(opts, fn)
    local ok, err = pcall(function()
        local w = world(opts)
        fn(w)
    end)
    restore()
    if not ok then error(err, 0) end
end

local tests = {}

-- 1. The combat state snippet clears the bindings when the state turns 1 (the
-- number), not the string, and leaves them alone for 0.
tests.combat_snippet_clears_on_the_number_one = function(_, eq)
    runWorld({}, function(w)
        local snippet = w.ns.Core.frames.owner.attrs["_onstate-combat"]
        local flag = false
        local fakeSelf = { ClearBindings = function() flag = true end }
        local fn = assert(loadstring("local self, newstate = ...\n" .. snippet))
        fn(fakeSelf, 1)
        eq(flag, true)
        flag = false
        fn(fakeSelf, 0)
        eq(flag, false)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 2. At fight start the override bindings are cleared while lockdown is still
-- open, so the clear itself writes no binding.
tests.fight_start_clears_the_overrides_before_lockdown = function(_, eq)
    runWorld({}, function(w)
        w.ns.Core.env.overrideInteract({ "F1" })
        w.bindingCalls = {}
        w.fightStarts()
        local cleared = false
        for _, call in ipairs(w.bindingCalls) do
            if call.fn == "ClearOverrideBindings" then cleared = true end
        end
        eq(cleared, true)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 3. The BUTTON2 cast override set before the fight is healed after the right
-- button is released: no mouselook stop while the button is held, then the
-- stop and the flag clear once it is up.
tests.fight_start_with_the_right_button_held_heals_after_release = function(_, eq)
    runWorld({}, function(w)
        eq(w.ns.Core.env.overrideCast("BUTTON2"), true)
        w.rightDown = true
        w.fightStarts()
        eq(w.stopped, nil)
        w.rightDown = false
        w.runTimers()
        eq(w.stopped, true)
        eq(w.ns.Core.frames.button2, false)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 4. The deferred BUTTON2 clear fires inside lockdown and must not write a
-- binding then; it still drops the flag and heals the mouselook.
tests.deferred_button2_clear_in_lockdown_writes_no_binding = function(_, eq)
    runWorld({}, function(w)
        eq(w.ns.Core.env.overrideCast("BUTTON2"), true)
        w.rightDown = true
        w.ns.Core.env.clearOverrides()
        w.lockdown = true
        w.rightDown = false
        w.runTimers()
        eq(#w.violations, 0, w.violations[1])
        eq(w.ns.Core.frames.button2, false)
        eq(w.stopped, true)
    end)
end

-- 5. During a fight nothing secure is in the window: the buttons sit outside,
-- the window still shows, hides, toggles, drags and resizes without touching
-- anything protected, and after the fight the buttons are back inside.
tests.nothing_secure_is_in_the_window_during_a_fight = function(_, eq)
    runWorld({}, function(w)
        w.equipped = 2092
        w.bagItem = 6256
        w.ns.Bar.Show()
        local equip = w.ns.Core.equipButton
        local lure = w.ns.Core.lureButton
        local window = w.ns.Bar.frame
        eq(w.touchesWindow(equip, window), true)
        w.fightStarts()
        eq(w.touchesWindow(equip, window), false)
        eq(w.touchesWindow(lure, window), false)
        w.ns.Bar.Hide()
        eq(w.ns.Bar.IsShown(), false)
        w.ns.Bar.Show()
        eq(w.ns.Bar.IsShown(), true)
        w.ns.Bar.Toggle()
        w.ns.Bar.Toggle()
        window.scripts.OnDragStart(window)
        window.scripts.OnDragStop(window)
        local grip = w.find("MehloFishingBarGrip")
        grip.scripts.OnMouseDown(grip)
        eq(window.sizing, "BOTTOMRIGHT")
        grip.scripts.OnMouseUp(grip)
        eq(#w.violations, 0, w.violations[1])
        eq(window.sizing, "BOTTOMRIGHT")
        w.fightEnds()
        eq(w.isInside(equip, window), true)
        eq(w.isInside(lure, window), true)
        eq(equip:IsShown(), true)
    end)
end

-- 6. The first build inside a fight leaves the secure buttons outside the
-- window; the fight end repaint brings them in.
tests.first_build_in_a_fight_leaves_the_secure_buttons_alone = function(_, eq)
    runWorld({}, function(w)
        w.lockdown = true
        w.ns.Bar.Show()
        eq(w.ns.Bar.IsShown(), true)
        eq(w.isInside(w.ns.Core.equipButton, w.ns.Bar.frame), false)
        eq(#w.violations, 0, w.violations[1])
        w.fightEnds()
        eq(w.isInside(w.ns.Core.equipButton, w.ns.Bar.frame), true)
        eq(w.isInside(w.ns.Core.lureButton, w.ns.Bar.frame), true)
    end)
end

-- 7. The repaint at fight start reads as in combat: the pole note carries the
-- combat wording and the equip button is replaced by a disabled stand-in
-- inside the window.
tests.the_repaint_at_fight_start_reads_as_in_combat = function(_, eq)
    runWorld({}, function(w)
        w.equipped = 2092
        w.bagItem = 6256
        w.ns.Keys.Evaluate()
        w.ns.Bar.Show()
        w.fightStarts()
        local rows = w.ns.Rows.w
        eq(rows.poleNote:GetText(), "In your bags. In combat.")
        eq(rows.equipStandIn:IsShown(), true)
        eq(rows.equipStandIn:IsEnabled(), false)
        eq(rows.equipStandIn.template, "UIPanelButtonTemplate")
        eq(rows.equipStandIn:GetParent(), w.ns.Bar.frame)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 8. Swapping to a weapon during a fight shows a grey equip stand-in once the
-- equipment change event arrives.
tests.swapping_to_a_weapon_in_a_fight_shows_a_grey_equip = function(_, eq)
    runWorld({}, function(w)
        w.ns.Keys.Evaluate()
        w.ns.Bar.Show()
        w.fightStarts()
        eq(w.ns.Rows.w.equipStandIn:IsShown(), false)
        w.equipped = 2092
        w.bagItem = 6256
        w.ns.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
        w.runTimers()
        eq(w.ns.Rows.w.equipStandIn:IsShown(), true)
        eq(w.ns.Rows.w.equipStandIn:IsEnabled(), false)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 9. The channel and inventory events are registered for the player unit
-- only, not as plain events.
tests.channel_and_inventory_events_register_for_the_player_only = function(_, eq)
    runWorld({}, function(w)
        local frame = w.ns.Core.eventFrame
        local names = {
            "UNIT_SPELLCAST_CHANNEL_START",
            "UNIT_SPELLCAST_CHANNEL_STOP",
            "UNIT_INVENTORY_CHANGED",
        }
        for _, name in ipairs(names) do
            eq(frame.unitEvents[name], "player")
            eq(frame.events[name], nil)
        end
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 10. A soft target whose name is a hidden value (comparing it raises) reads
-- as nil: the name check must not touch or return the hidden value itself.
tests.a_hidden_soft_target_name_reads_as_nil = function(_, eq)
    runWorld({}, function(w)
        local hidden = setmetatable({}, { __eq = function() error("compared a hidden value") end })
        local realType = type
        put("type", function(v)
            if rawequal(v, hidden) then return "string" end
            return realType(v)
        end)
        put("UnitExists", function() return true end)
        put("UnitName", function() return hidden end)
        put("issecretvalue", function(v) return rawequal(v, hidden) end)
        local r = w.ns.Core.env.softTargetName()
        eq(rawequal(r, nil), true)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 11. The item info events share one debounced pass: a failed load queues
-- nothing, successful loads queue exactly one evaluate and one redraw.
tests.item_info_events_queue_one_evaluate_and_redraw = function(_, eq)
    runWorld({}, function(w)
        local evaluates = 0
        local refreshes = 0
        w.ns.Keys.Evaluate = function() evaluates = evaluates + 1 end
        w.ns.Bar.Refresh = function() refreshes = refreshes + 1 end
        w.ns.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 1, false)
        w.runTimers()
        eq(evaluates, 0)
        eq(refreshes, 0)
        w.ns.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 1, true)
        w.ns.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 1, true)
        w.ns.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 1, true)
        eq(evaluates, 0)
        w.runTimers()
        eq(evaluates, 1)
        eq(refreshes, 1)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 12. With the one key off the double right-click still casts Fishing, but
-- not while the bobber channel is running.
tests.double_right_click_casts_with_one_key_off = function(_, eq)
    runWorld({}, function(w)
        w.ns.db.settings.oneKey = false
        w.ns.Keys.Evaluate()
        w.bindingCalls = {}
        w.ns.Keys.OnRightClickUp(false)
        w.runTimers(1)
        local casted = false
        for _, call in ipairs(w.bindingCalls) do
            if call.fn == "SetOverrideBindingSpell" and call.key == "BUTTON2" then casted = true end
        end
        eq(casted, true)

        put("UnitChannelInfo", function()
            return "Fishing", nil, nil, nil, nil, nil, nil, 7620
        end)
        w.ns.Keys.Evaluate()
        w.bindingCalls = {}
        w.ns.Keys.OnRightClickUp(false)
        w.runTimers(1)
        for _, call in ipairs(w.bindingCalls) do
            eq(call.fn == "SetOverrideBindingSpell" and call.key == "BUTTON2", false)
        end
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 13. The lure enchant read prefers the paperdoll API: its table answers id
-- and milliseconds first, its silence falls through to GetWeaponEnchantInfo.
tests.temporary_enchant_is_read_from_the_paperdoll_api_first = function(_, eq)
    runWorld({}, function(w)
        put("C_PaperDollInfo", {
            GetTemporaryEnchantmentInfo = function(slot)
                eq(slot, 16)
                return { remainingTimeMs = 120000, enchantID = 265 }
            end,
        })
        put("GetWeaponEnchantInfo", function() return false end)
        local id, ms = w.ns.Core.env.lureInfo()
        eq(id, 265)
        eq(ms, 120000)
        eq(w.ns.Core.env.mainHandEnchanted(), true)

        put("C_PaperDollInfo", {
            GetTemporaryEnchantmentInfo = function() return nil end,
        })
        eq(w.ns.Core.env.lureInfo(), nil)
        eq(w.ns.Core.env.mainHandEnchanted(), false)

        put("C_PaperDollInfo", nil)
        put("GetWeaponEnchantInfo", function() return true, 90000, 0, 263 end)
        id, ms = w.ns.Core.env.lureInfo()
        eq(id, 263)
        eq(ms, 90000)
        eq(w.ns.Core.env.mainHandEnchanted(), true)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 14. The equip and apply buttons use the open-plan button template and sit
-- anchored to the window's right edge; the stand-ins match them; no texture
-- was added to the secure buttons.
tests.equip_and_apply_use_the_open_plan_button_template = function(_, eq)
    runWorld({}, function(w)
        local equip = w.ns.Core.equipButton
        local lure = w.ns.Core.lureButton
        eq(equip.template, "UIPanelButtonTemplate,SecureActionButtonTemplate")
        eq(lure.template, "UIPanelButtonTemplate,SecureActionButtonTemplate")
        w.ns.Bar.Show()
        local window = w.ns.Bar.frame
        local last = equip.points[#equip.points]
        eq(last[1], "TOPRIGHT")
        eq(last[2], window)
        eq(last[3], "TOPRIGHT")
        eq(last[4], -16)
        eq(last[5], -97)
        local lastLure = lure.points[#lure.points]
        eq(lastLure[1], "TOPRIGHT")
        eq(lastLure[4], -16)
        eq(lastLure[5], -138)
        eq(equip.size[1], 84)
        eq(equip.size[2], 22)
        eq(equip:GetText(), "Equip")
        eq(lure:GetText(), "Apply")
        eq(w.ns.Rows.w.picker.points[2][4], -108)
        local rows = w.ns.Rows.w
        eq(rows.equipStandIn.size[1], 84)
        eq(rows.equipStandIn.size[2], 22)
        eq(rows.equipStandIn.points[#rows.equipStandIn.points][5], -97)
        eq(rows.equipStandIn:GetText(), "Equip")
        eq(rows.applyStandIn.size[1], 84)
        eq(rows.applyStandIn.size[2], 22)
        eq(rows.applyStandIn.points[#rows.applyStandIn.points][5], -138)
        eq(rows.applyStandIn:GetText(), "Apply")
        eq(equip.bg, nil)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 15. Apply stays grey out of combat until the pole is worn, and comes back
-- once it is.
tests.apply_is_disabled_out_of_combat_until_the_pole_is_worn = function(_, eq)
    runWorld({}, function(w)
        w.equipped = 2092
        w.bagItem = 6256
        w.containerNumSlots = function() return 2 end
        w.containerItem = function(_, slot)
            if slot == 1 then return { itemID = 6256, stackCount = 1 } end
            if slot == 2 then return { itemID = 6532, stackCount = 1 } end
        end
        w.ns.Keys.Evaluate()
        w.ns.Bar.Show()
        local lure = w.ns.Core.lureButton
        eq(lure:IsShown(), true)
        eq(lure:IsEnabled(), false)
        w.equipped = 6256
        w.bagItem = 6532
        w.containerNumSlots = function() return 1 end
        w.containerItem = function(_, slot)
            if slot == 1 then return { itemID = 6532, stackCount = 1 } end
        end
        w.ns.Keys.Evaluate()
        w.ns.Bar.Refresh()
        eq(lure:IsEnabled(), true)
        eq(#w.violations, 0, w.violations[1])
    end)
end

-- 16. The inset spans from y -26 so it covers the header rows: the name, the
-- effective label and the breakdown all start below the inset top.
tests.the_inset_top_covers_the_header_rows = function(_, eq)
    runWorld({ inset = true }, function(w)
        w.ns.Bar.Show()
        local window = w.ns.Bar.frame
        local inset = window.Inset
        local lastTopLeft = nil
        for i = #inset.points, 1, -1 do
            if inset.points[i][1] == "TOPLEFT" then
                lastTopLeft = inset.points[i]
                break
            end
        end
        eq(lastTopLeft[2], window)
        eq(lastTopLeft[4], 4)
        eq(lastTopLeft[5], -26)
        local rows = { w.ns.Bar.w.name, w.ns.Bar.w.effectiveLabel, w.ns.Bar.w.breakdown }
        for _, row in ipairs(rows) do
            eq(row.points[1][5] < -26, true)
        end
        eq(#w.violations, 0, w.violations[1])
    end)
end

return tests
