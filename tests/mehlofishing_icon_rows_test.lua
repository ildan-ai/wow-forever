-- End to end: the REAL Pick, Rows and Bar, driven through Bar.Refresh for the
-- five approved states plus the key hint placement. Every global goes through
-- put and is restored afterwards, the style of tests/mehlofishing_effective_test.lua.
-- The fake widget's catch-all __index is restricted to keys starting with an
-- uppercase letter, like tests/mehlofishing_rows_frames_test.lua, so the
-- lowercase fields such as .text and .bg read nil until a real method sets them.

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

-- Load Data, Pick, Tabs, Rows, PlanStop and Bar into a fresh namespace in that
-- order, the same chunk helper the other tests use. Body and Session are loaded
-- too because Tabs.Refresh (called from Bar.Refresh) reads ns.Body and
-- ns.Session; without them the refresh would error on a nil index.
local fish = {}
local function chunk(path)
    local c = assert(loadfile(path), path)
    c("MehloFishing", fish)
end
chunk("MehloFishing/Data.lua")
chunk("MehloFishing/Pick.lua")
chunk("MehloFishing/Body.lua")
chunk("MehloFishing/Session.lua")
chunk("MehloFishing/Tabs.lua")
chunk("MehloFishing/Rows.lua")
chunk("MehloFishing/PlanStop.lua")
chunk("MehloFishing/Bar.lua")
local Bar = fish.Bar

-- The real data of the approved states: Fishing Pole 6256 (+0), Aquadynamic
-- Fish Attractor 6533 (+100) x3, Bright Baubles 6532 (+75) x4, enchant 265 is
-- Bright Baubles.
local env = {
    itemName = function(id)
        if id == 6256 then return "Fishing Pole" end
        if id == 6533 then return "Aquadynamic Fish Attractor" end
        if id == 6532 then return "Bright Baubles" end
        return nil
    end,
    itemIcon = function(id)
        if id == 6256 then return 135874 end
        if id == 6533 then return 135876 end
        if id == 6532 then return 135875 end
        return nil
    end,
    lureInfo = function() return nil, nil end,
    fishKeys = function() return { "F1" } end,
    inCombat = function() return false end,
}

-- Fake world: a shared widget list and one recording widget factory. The
-- metatable's __index only answers keys that start with an uppercase letter
-- with a no-op, so the lowercase fields stay readable as nil through rawget
-- until a real method writes them. SetText records into "text", SetPoint and
-- ClearAllPoints record the recorded points list, and Show/Hide/SetParent/
-- SetSize/SetText record into the fields the tests read.
local all = {}
local function newWidget(kind, name)
    local w = {
        kind = kind,
        name = name,
        points = {},
        text = nil,
        shown = true, -- the fake frame stays visible so Refresh keeps going
        scripts = {},
    }
    setmetatable(w, {
        __index = function(_, key)
            if type(key) == "string" and key:match("^%u") then
                return function() end
            end
        end,
    })
    function w:SetText(t)
        rawset(self, "text", t)
    end
    function w:Enable()
        rawset(self, "enabled", true)
    end
    function w:Disable()
        rawset(self, "enabled", false)
    end
    function w:GetText()
        return rawget(self, "text") or ""
    end
    function w:IsShown()
        return rawget(self, "shown")
    end
    function w:Show()
        rawset(self, "shown", true)
    end
    function w:Hide()
        rawset(self, "shown", false)
    end
    function w:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end
    function w:SetPoint(...)
        local pts = rawget(self, "points")
        if pts == nil then
            pts = {}
            rawset(self, "points", pts)
        end
        pts[#pts + 1] = { ... }
    end
    function w:ClearAllPoints()
        rawset(self, "points", {})
    end
    function w:SetSize(width, height)
        rawset(self, "size", { width, height })
    end
    function w:SetWidth(width)
        rawset(self, "width", width)
    end
    function w:SetHeight(height)
        rawset(self, "height", height)
    end
    function w:SetWordWrap(flag)
        rawset(self, "wordWrap", flag)
    end
    function w:SetJustifyH(justify)
        rawset(self, "justifyH", justify)
    end
    function w:SetJustifyV(justify)
        rawset(self, "justifyV", justify)
    end
    function w:SetParent(parent)
        rawset(self, "parent", parent)
    end
    function w:SetColorTexture(r, g, b, a)
        rawset(self, "colorTexture", { r, g, b, a })
    end
    function w:SetAllPoints(other)
        rawset(self, "allPoints", other)
    end
    function w:SetTexture(texture)
        rawset(self, "texture", texture)
    end
    function w:SetDesaturated(flag)
        rawset(self, "desaturated", flag)
    end
    function w:SetTextColor(r, g, b)
        rawset(self, "textColor", { r, g, b })
    end
    function w:RegisterForClicks(...)
        -- The client rejects a click name it does not know, so the fake must too.
        for _, click in ipairs({ ... }) do
            local button = click:match("^(%a+)Up$") or click:match("^(%a+)Down$")
            local known = button == "Any" or button == "LeftButton" or button == "RightButton" or button == "MiddleButton"
            assert(known, "bad argument to RegisterForClicks: " .. click)
        end
        rawset(self, "registeredClicks", { ... })
    end
    function w:CreateTexture(...)
        local t = newWidget("Texture", nil)
        all[#all + 1] = t
        return t
    end
    function w:CreateFontString(...)
        local f = newWidget("FontString", nil)
        all[#all + 1] = f
        return f
    end
    return w
end

local createFrameStub = function(kind, name, parent, template)
    local f = newWidget(kind, name)
    f.parent = parent
    f.template = template
    all[#all + 1] = f
    return f
end

-- Reset the module state between builds: the shared Tabs keeps its tab table
-- across loads, so clear it; and the Rows module keeps its widget cache.
local function resetState()
    all = {}
    Bar.frame = nil
    Bar.w = nil
    Bar.ticker = nil
    fish.Rows.w = nil
    fish.Rows.frame = nil
    fish.Rows.carried = nil
    fish.Rows.list = nil
    fish.Rows.listRows = {}
    fish.Rows.listOpen = false
    fish.Tabs.tabs = {}
    fish.Tabs.pool = {}
    fish.Tabs.parent = nil
    fish.Tabs.selected = "This session"
    fish.Tabs.extra = 0
    fish.Tabs.planExtra = 0
end

-- The two secure buttons the fake Core carries. They are plain tables with the
-- same widget metatable and record SetText, Show, Hide, SetParent, SetPoint
-- and SetSize.
local function makeButton(kind, name)
    return newWidget(kind, name)
end

-- Build once per scenario: fresh widgets, fresh database, fake client
-- installed, Core and Keys wired. The frame answers IsShown with true so
-- Refresh keeps going after the build. Returns frame, equip, apply.
local function build()
    resetState()
    fish.db = { settings = {}, characters = {}, catches = {} }
    local equip = makeButton("Button", "MehloFishingEquip")
    local lure = makeButton("Button", "MehloFishingLure")
    fish.Core = {
        env = env,
        lureButton = lure,
        equipButton = equip,
    }
    put("CreateFrame", createFrameStub)
    put("UIParent", newWidget("Frame", "UIParent"))
    put("UISpecialFrames", {})
    local ok, err = pcall(Bar.Build)
    if not ok then
        restore()
        error(err)
    end
    rawset(Bar.frame, "shown", true)
    return Bar.frame, equip, lure
end

-- Install the client globals the Refresh body reads and run one scenario:
-- wire Keys to the given view, install the globals, call Bar.Refresh once,
-- then restore the globals. Returns the frame, the equip button and the
-- apply button so the test can read what the paint recorded. The modifier is
-- the Fishing skill bonus the client reports; it must equal pole + lure for
-- the breakdown to survive the cross-check in Data.EffectiveSkill.
local function run(view, combat, modifier)
    local frame, equip, apply = build()
    fish.Keys = {
        GetView = function() return view end,
        SetPick = function() return true end,
    }
    put("UnitGUID", function() return "Player-1" end)
    put("GetNumSkillLines", function() return 1 end)
    put("GetSkillLineInfo", function() return "Fishing", false, true, 34, 0, modifier or 0, 75 end)
    put("InCombatLockdown", function() return combat == true end)
    put("GetBindingText", function(key) return key end)
    put("C_Timer", nil)
    local ok, err = pcall(Bar.Refresh)
    restore()
    if not ok then error(err) end
    return frame, equip, apply
end

-- Second Refresh on the window the last run() built, without going through
-- build() again. Puts the client globals the Refresh body reads (plus the two
-- plan globals when withPlan is true), calls Bar.Refresh once, then restores
-- the globals so nothing leaks into the next test. run() does not touch
-- MehloSkills_FishPlanStop or MehloSkills_OpenFishPlan, so globals put before
-- run() survive until run's own restore; this helper lets a test refresh a
-- second time with the plan globals absent.
local function refreshSameWindow(withPlan)
    put("CreateFrame", createFrameStub)
    put("InCombatLockdown", function() return false end)
    put("UnitGUID", function() return "Player-1" end)
    put("GetNumSkillLines", function() return 1 end)
    put("GetSkillLineInfo", function() return "Fishing", false, true, 34, 0, 0, 75 end)
    put("GetBindingText", function(key) return key end)
    put("C_Timer", nil)
    if withPlan then
        put("MehloSkills_FishPlanStop", function()
            return { text = "Plan stop: Durotar coast", detail = "Detail." }
        end)
        put("MehloSkills_OpenFishPlan", function() end)
    end
    local ok, err = pcall(Bar.Refresh)
    restore()
    if not ok then error(err) end
end

-- The rows the tests read back. The fake's __index hands a no-op for unset
-- uppercase keys, so the widgets are located through rawget only.
local function widget(w, key)
    return rawget(w, key)
end

-- The y of the current anchor of a widget: the recorded points are positional
-- tables {point, rel, relPoint, x, y} and the last entry is the current one.
local function lastY(w)
    local pts = rawget(w, "points")
    local last = pts[#pts]
    return last[5]
end

-- The recorded plan rows, the tab strip and the first body line, located
-- through rawget only.
local function planYs()
    local w = Bar.w
    return {
        planButton = widget(w, "planButton"),
        planStop = widget(w, "planStop"),
        planDetail = widget(w, "planDetail"),
        keyHint = widget(w, "keyHint"),
        tab = fish.Tabs.tabs["This session"],
        pool1 = fish.Tabs.pool[1],
    }
end

-- Put the two plan globals so Bar.Refresh paints the plan rows during the
-- call. The test must call restore() itself after the refresh: the globals
-- were put BEFORE run, so run's restore() clears them too.
local function putPlanGlobals()
    put("MehloSkills_FishPlanStop", function()
        return { text = "Plan stop: Durotar coast", detail = "Detail." }
    end)
    put("MehloSkills_OpenFishPlan", function() end)
end

-- Open (or close again, on the second call) the lure list on the window the
-- last run() built. CreateFrame and InCombatLockdown are put around the click
-- hook, plus the two plan globals so any refresh the hook triggers still
-- paints the plan rows.
local function clickPicker()
    put("CreateFrame", createFrameStub)
    put("InCombatLockdown", function() return false end)
    putPlanGlobals()
    local ok, err = pcall(fish.Rows.OnPickerClick)
    restore()
    if not ok then error(err) end
end

local function pickView(poleWorn, counts)
    local carried = fish.Pick.Carried(counts, env.itemName, env.itemIcon)
    local view = { poleWorn = poleWorn, poleID = 6256, carried = carried, picked = fish.Pick.Choose(carried, nil) }
    return view
end

local function at(widget, i, point, rel, relPoint, x, y)
    local pt = widget.points[i]
    if pt[1] ~= point then error("at: point mismatch at index " .. i .. ": expected " .. tostring(point) .. ", got " .. tostring(pt[1]), 2) end
    if pt[2] ~= rel then error("at: rel mismatch at index " .. i .. ": expected " .. tostring(rel) .. ", got " .. tostring(pt[2]), 2) end
    if pt[3] ~= relPoint then error("at: relPoint mismatch at index " .. i .. ": expected " .. tostring(relPoint) .. ", got " .. tostring(pt[3]), 2) end
    if pt[4] ~= x then error("at: x mismatch at index " .. i .. ": expected " .. tostring(x) .. ", got " .. tostring(pt[4]), 2) end
    if pt[5] ~= y then error("at: y mismatch at index " .. i .. ": expected " .. tostring(y) .. ", got " .. tostring(pt[5]), 2) end
end

return {
    -- 1. Pole worn, Bright Baubles on (enchant 265, 540000 ms): the lure row
    -- names the lure, shows its +75 bonus and the minutes left, the pole note
    -- says Worn, the picker hides and the breakdown carries the parts.
    state_pole_worn_lure_on = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = true, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return 265, 540000 end

        local frame = run(view, false, 75)

        local w = fish.Rows.w
        local lureName = widget(w, "lureName")
        local lureBonus = widget(w, "lureBonus")
        local lureNote = widget(w, "lureNote")
        local poleNote = widget(w, "poleNote")
        local picker = widget(w, "picker")
        local breakdown = widget(Bar.w, "breakdown")

        eq(rawget(lureName, "text"), "Bright Baubles")
        local bonus = rawget(lureBonus, "text")
        eq(bonus ~= nil and string.find(bonus, "+75", 1, true) ~= nil, true)
        local note = rawget(lureNote, "text")
        eq(note ~= nil and string.find(note, "min left", 1, true) ~= nil, true)
        eq(rawget(poleNote, "text"), "Worn")
        eq(rawget(picker, "shown"), false)

        local brk = rawget(breakdown, "text")
        eq(brk ~= nil and string.find(brk, "pole +0", 1, true) ~= nil, true)
        eq(brk ~= nil and string.find(brk, "lure", 1, true) ~= nil, true)
    end,

    -- 2. No lure on, two kinds carried: the picker shows the strongest offer
    -- (Aquadynamic, +100, three of them), its arrow shows, the note tells the
    -- player to pick one and Apply, and the breakdown ends with "no lure".
    state_no_lure_two_kinds = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = true, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        run(view, false)

        local w = fish.Rows.w
        local picker = widget(w, "picker")
        local pickerName = widget(picker, "name")
        local pickerBonus = widget(picker, "bonus")
        local pickerArrow = widget(picker, "arrow")
        local lureNote = widget(w, "lureNote")
        local breakdown = widget(Bar.w, "breakdown")

        eq(rawget(picker, "shown"), true)
        eq(rawget(pickerName, "text"), env.itemName(6533))
        local pbonus = rawget(pickerBonus, "text")
        eq(pbonus ~= nil and string.find(pbonus, "+100", 1, true) ~= nil, true)
        eq(rawget(widget(picker, "count"), "text"), "x3")
        eq(rawget(pickerArrow, "shown"), true)
        eq(rawget(lureNote, "text"), "None on. Pick one, then Apply.")

        local brk = rawget(breakdown, "text")
        eq(brk ~= nil and string.sub(brk, -9) == ", no lure", true)
    end,

    -- 3. Pole only in the bags: the note says the fish key also equips it and
    -- the equip button gets a Show call.
    state_pole_in_bags = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = false, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        local frame, equip, apply = run(view, false)

        local w = fish.Rows.w
        local poleNote = widget(w, "poleNote")
        eq(rawget(poleNote, "text"), "In your bags. The fish key also equips it.")
        -- Rows.Build hides the buttons, Paint shows the equip button (enabled).
        -- The apply button also shows but is disabled (grey backing).
        eq(rawget(equip, "shown"), true)
        eq(rawget(apply, "shown"), true)
    end,

    -- 4. In combat: Bar.Refresh reads InCombatLockdown itself and hands the
    -- flag into the model, so the notes carry the combat wording.
    state_in_combat = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = false, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        run(view, true)

        local w = fish.Rows.w
        local poleNote = widget(w, "poleNote")
        local lureNote = widget(w, "lureNote")
        local pNote = rawget(poleNote, "text")
        local lNote = rawget(lureNote, "text")
        eq(pNote ~= nil and string.find(pNote, "In combat", 1, true) ~= nil, true)
        eq(lNote ~= nil and string.find(lNote, "In combat", 1, true) ~= nil, true)
    end,

    -- 5. Nothing carried: the lure note reads "None in your bags".
    state_none_carried = function(_, eq)
        local carried = fish.Pick.Carried({}, env.itemName, env.itemIcon)
        local view = { poleWorn = true, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        run(view, false)

        local w = fish.Rows.w
        local lureNote = widget(w, "lureNote")
        eq(rawget(lureNote, "text"), "None in your bags")
    end,

    -- 6. The key hint hangs at y -182 from the frame top; opening the list
    -- (Tabs.extra 44) pushes it to y -226. Bar.Anchor flips the sign, so the
    -- recorded tuple is { "TOPLEFT", frame, "TOPLEFT", 16, -182 }; the
    -- assertions read the tuple positions directly.
    key_hint_sits_at_182_and_follows_the_tabs_offset = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        run(view, false)

        local keyHint = widget(Bar.w, "keyHint")
        local pts = rawget(keyHint, "points")
        local last = pts[#pts]
        eq(last[1], "TOPLEFT")
        eq(last[2], Bar.frame)
        eq(last[3], "TOPLEFT")
        eq(last[4], 16)
        eq(last[5], -182)

        fish.Tabs.extra = 44
        Bar.PlaceKeyHint()
        pts = rawget(keyHint, "points")
        last = pts[#pts]
        eq(last[1], "TOPLEFT")
        eq(last[2], Bar.frame)
        eq(last[3], "TOPLEFT")
        eq(last[4], 16)
        eq(last[5], -226)
    end,

    -- 7. Opening the picker list triggers the height change hook wired in
    -- Rows.Build, which repositions the key hint under the two row list and
    -- redraws the body through Tabs.Refresh.
    list_height_change_moves_the_hint_and_redraws_the_body = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = true, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        run(view, false)

        local refreshCount = 0
        local origRefresh = fish.Tabs.Refresh
        fish.Tabs.Refresh = function()
            refreshCount = refreshCount + 1
        end
        local origSetOffset = fish.Tabs.SetOffset
        fish.Tabs.SetOffset = function(px)
            fish.Tabs.extra = px
        end

        put("CreateFrame", createFrameStub)
        put("InCombatLockdown", function() return false end)
        local ok, err = pcall(fish.Rows.OnPickerClick)
        restore()

        fish.Tabs.Refresh = origRefresh
        fish.Tabs.SetOffset = origSetOffset
        if not ok then error(err) end

        eq(refreshCount >= 1, true)

        local keyHint = widget(Bar.w, "keyHint")
        local pts = rawget(keyHint, "points")
        local last = pts[#pts]
        local expectedY = -(182 + 2 * fish.Rows.LIST_ROW)
        eq(last[5], expectedY)
    end,

    -- 8. With no plan globals and the key hint hidden, the tab strip and the
    -- body stay at their base offsets: Tabs.planExtra 0, first tab y -182,
    -- first body line y -224.
    plan_hidden_keeps_tabs_and_body = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        run(view, false)

        local y = planYs()
        eq(fish.Tabs.planExtra, 0)
        eq(lastY(y.tab), -182)
        eq(lastY(y.pool1), -224)
    end,

    -- 9. The plan rows sit below the lure row, above the tab strip: button
    -- -182, planStop -187, planDetail -208, first tab -224, pool[1] -266.
    plan_rows_sit_below_the_lure_row = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        run(view, false)

        local y = planYs()
        eq(lastY(y.planButton), -182)
        eq(lastY(y.planStop), -187)
        eq(lastY(y.planDetail), -208)
        eq(lastY(y.tab), -224)
        eq(lastY(y.pool1), -266)
    end,

    -- 10. With the key hint shown, the plan rows move down with it: hint -182,
    -- button -200, planStop -205, planDetail -226, first tab -242. The
    -- bottom of the hint (182 + 30 = 212) must clear the tab strip.
    plan_rows_sit_below_the_key_hint = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        env.fishKeys = function() return {} end
        putPlanGlobals()
        run(view, false)
        env.fishKeys = function() return { "F1" } end

        local y = planYs()
        eq(lastY(y.keyHint), -182)
        eq(lastY(y.planButton), -200)
        eq(lastY(y.planStop), -205)
        eq(lastY(y.planDetail), -226)
        eq(lastY(y.tab), -242)
        eq(182 + 30 <= 242, true)
    end,

    -- 11. The plan rows follow the open lure list: with the list open
    -- (Tabs.extra 44) the button sits at -226, planStop -231, planDetail
    -- -252, first tab -268; clicking the picker again closes the list and the
    -- button returns to -182, the tab strip to -224.
    plan_rows_follow_the_open_lure_list = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = true, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        run(view, false)

        local y = planYs()
        clickPicker()
        eq(lastY(y.planButton), -226)
        eq(lastY(y.planStop), -231)
        eq(lastY(y.planDetail), -252)
        eq(lastY(y.tab), -268)

        clickPicker()
        eq(lastY(y.planButton), -182)
        eq(lastY(y.tab), -224)
    end,

    -- 12. Key hint shown and the list open: the hint sits at -226, the button
    -- at -244, planStop at -249 and the first tab at -286.
    plan_rows_below_hint_and_open_list = function(_, eq)
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local view = { poleWorn = true, poleID = 6256 }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        env.lureInfo = function() return nil, nil end

        env.fishKeys = function() return {} end
        putPlanGlobals()
        run(view, false)
        clickPicker()
        env.fishKeys = function() return { "F1" } end

        local y = planYs()
        eq(lastY(y.keyHint), -226)
        eq(lastY(y.planButton), -244)
        eq(lastY(y.planStop), -249)
        eq(lastY(y.tab), -286)
    end,

    -- 13. When the plan rows leave, the tabs move back: refreshing without the
    -- plan globals brings the first tab to -182, Tabs.planExtra to 0 and
    -- hides planStop.
    plan_leaving_moves_tabs_back = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        run(view, false)

        refreshSameWindow(false)

        local y = planYs()
        eq(lastY(y.tab), -182)
        eq(fish.Tabs.planExtra, 0)
        eq(rawget(y.planStop, "shown"), false)
    end,

    -- 14. In combat the plan rows still move, but no secure button is created
    -- or anchored again: the equip and apply button keep their point counts
    -- across a second in-combat refresh with the plan globals.
    plan_rows_in_combat_move_no_secure_button = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        local frame, equip, apply = run(view, true)

        local y = planYs()
        eq(lastY(y.planStop), -187)
        eq(lastY(y.tab), -224)

        local equipPoints = #rawget(equip, "points")
        local applyPoints = #rawget(apply, "points")
        refreshSameWindow(true)
        eq(#rawget(equip, "points"), equipPoints)
        eq(#rawget(apply, "points"), applyPoints)
    end,

    -- 15. On a narrow window the plan row clears the button: Layout gives
    -- planStop a width of 66 (the fixed label width) and planName a width of
    -- 150 (340 - 190); the name's left edge (340 - 106 - 150) stays right of
    -- the label's right edge (16 + 66), and the button's strip (16 + 84) stays
    -- left of the name's right edge (106).
    narrow_window_plan_text_clears_the_button = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        run(view, false)

        rawset(Bar.frame, "GetWidth", function() return 340 end)
        put("CreateFrame", createFrameStub)
        local ok, err = pcall(Bar.Layout)
        restore()
        if not ok then error(err) end

        eq(Bar.w.planStop.width, 66)
        eq(Bar.w.planName.width, 150)
        eq(340 - 106 - 150 >= 16 + 66, true)
        eq(106 >= 16 + 84, true)
    end,

    -- 16. The capacity counts the plan rows: with Tabs.extra 0 and
    -- Tabs.planExtra 42 the frame fits 12 rows at height 496; without the
    -- plan offset it fits 15.
    capacity_counts_the_plan_rows = function(_, eq)
        fish.Tabs.extra = 0
        fish.Tabs.planExtra = 42
        eq(fish.Tabs.Capacity(496), 12)
        fish.Tabs.planExtra = 0
        eq(fish.Tabs.Capacity(496), 15)
    end,

    -- 17. The plan row matches the approved picture: planStop carries the
    -- "Plan stop" label, planName carries the rest of the guide text right-
    -- aligned beside the button (TOPRIGHT at x -106, same y as planStop), and
    -- the button is a UIPanelButtonTemplate 84 x 22 with "Open plan" set.
    plan_row_matches_the_picture = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        run(view, false)

        local y = planYs()
        eq(rawget(y.planStop, "text"), "Plan stop")
        eq(rawget(widget(Bar.w, "planName"), "text"), "Durotar coast")

        local pts = rawget(widget(Bar.w, "planName"), "points")
        local last = pts[#pts]
        eq(last[1], "TOPRIGHT")
        eq(last[4], -106)
        eq(last[5], -187)

        eq(y.planButton.template, "UIPanelButtonTemplate")
        eq(rawget(y.planButton, "size")[1], 84)
        eq(rawget(y.planButton, "size")[2], 22)
        -- The new button sets its label through Button:SetText, not through a
        -- child font string: the label sits in the button's own text field.
        eq(rawget(y.planButton, "text"), "Open plan")
    end,

    -- 18. Text without the "Plan stop: " prefix shows whole: planStop carries
    -- the entire string and planName stays empty. Layout gives the whole-text
    -- row the room up to the button strip: max(40, 360 - 122) = 238 at the
    -- default frame width 360.
    plan_text_without_the_prefix_shows_whole = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        put("MehloSkills_FishPlanStop", function()
            return { text = "Plan: learn Journeyman Fishing", detail = "Detail." }
        end)
        put("MehloSkills_OpenFishPlan", function() end)
        run(view, false)

        local y = planYs()
        eq(rawget(y.planStop, "text"), "Plan: learn Journeyman Fishing")
        eq(rawget(widget(Bar.w, "planName"), "text"), "")
        eq(Bar.w.planStop.width, 238)
    end,

    -- 19. When the plan leaves, the name row goes with it: refreshing without
    -- the plan globals clears planName's text and hides the row.
    plan_row_hides_name_when_the_plan_leaves = function(_, eq)
        local view = { poleWorn = true, poleID = 6256 }
        env.lureInfo = function() return nil, nil end

        putPlanGlobals()
        run(view, false)

        refreshSameWindow(false)

        local y = planYs()
        eq(rawget(widget(Bar.w, "planName"), "text"), "")
        eq(rawget(y.planStop, "shown"), false)
    end,

    -- 20. Labels and column positions: the pole label, lure label, icons,
    -- sockets, names, bonuses and notes all land at the expected points with
    -- the expected alignment and text colours.
    look_labels_and_columns = function(_, eq)
        env.lureInfo = function() return 265, 540000 end
        local BOTH = { [6533] = 3, [6532] = 4 }
        local frame = run(pickView(true, BOTH), false, 75)

        local w = fish.Rows.w
        eq(w.poleLabel.text, "Pole")
        at(w.poleLabel, 1, "TOPLEFT", frame, "TOPLEFT", 16, -108)
        eq(w.lureLabel.text, "Lure")
        at(w.lureLabel, 1, "TOPLEFT", frame, "TOPLEFT", 16, -147)
        at(w.poleIcon, 1, "TOPLEFT", frame, "TOPLEFT", 54, -99)
        at(w.lureIcon, 1, "TOPLEFT", frame, "TOPLEFT", 54, -138)
        at(w.lureSocket, 1, "TOPLEFT", frame, "TOPLEFT", 54, -138)
        at(w.poleName, 1, "TOPLEFT", frame, "TOPLEFT", 92, -101)
        eq(w.poleName.justifyH, "LEFT")
        at(w.lureName, 1, "TOPLEFT", frame, "TOPLEFT", 92, -141)
        eq(w.lureName.justifyH, "LEFT")
        at(w.poleNote, 1, "TOPLEFT", frame, "TOPLEFT", 92, -120)
        eq(w.poleNote.justifyH, "LEFT")
        at(w.lureNote, 1, "TOPLEFT", frame, "TOPLEFT", 92, -157)
        eq(w.lureNote.justifyH, "LEFT")
    end,

    -- 21. Bonus follows the name: the pole bonus anchors LEFT of the pole name
    -- right edge, the lure bonus anchors LEFT of the lure name right edge, and
    -- the text colours and alpha are as expected.
    look_bonus_follows_the_name = function(_, eq)
        env.lureInfo = function() return 265, 540000 end
        local BOTH = { [6533] = 3, [6532] = 4 }
        run(pickView(true, BOTH), false, 75)

        local w = fish.Rows.w
        at(w.poleBonus, 1, "LEFT", w.poleName, "RIGHT", 4, 0)
        at(w.lureBonus, 1, "LEFT", w.lureName, "RIGHT", 4, 0)
        eq(table.concat(w.poleName.textColor, ","), "1,1,1")
        eq(table.concat(w.lureName.textColor, ","), "1,1,1")
        eq(table.concat(w.lureBonus.textColor, ","), "0.12,1,0")
        eq(w.poleBonus.textColor[1], 0.6)
    end,

    -- 22. Header divider: the divider frame spans the full width with a thin
    -- height of 1 at y -90.
    look_header_divider = function(_, eq)
        env.lureInfo = function() return nil, nil end
        local BOTH = { [6533] = 3, [6532] = 4 }
        local frame = run(pickView(true, BOTH), false)

        local w = fish.Rows.w
        at(w.divider, 1, "TOPLEFT", frame, "TOPLEFT", 16, -90)
        at(w.divider, 2, "TOPRIGHT", frame, "TOPRIGHT", -16, -90)
        eq(w.divider.height, 1)
        eq(Bar.w.breakdown.justifyV, "TOP")
    end,

    -- 23. Picker box: the picker is 26px tall, anchored at x 92 to x -108 at
    -- y -136, with a coloured border top, a background texture, bonus and count
    -- sub-widgets, and an arrow texture.
    look_picker_box = function(_, eq)
        env.lureInfo = function() return nil, nil end
        local BOTH = { [6533] = 3, [6532] = 4 }
        local frame = run(pickView(true, BOTH), false)

        local p = fish.Rows.w.picker
        eq(p.size[2], 26)
        at(p, 1, "TOPLEFT", frame, "TOPLEFT", 92, -136)
        at(p, 2, "TOPRIGHT", frame, "TOPRIGHT", -108, -136)
        eq(p.border.top.colorTexture[1], 0.42)
        eq(p.bg ~= nil, true)
        eq(p.bonus.text, "+100")
        eq(p.count.text, "x3")
        eq(p.bonus.textColor[1], 0.6)
        eq(p.count.textColor[1], 0.6)
        eq(p.arrow.kind, "Texture")
        eq(p.arrow.texture, "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
        eq(p.name.justifyH, "LEFT")
        eq(p.name.textColor[1], 1)
        eq(p.name.textColor[2], 1)
        -- The lure note sits at y -164 to make room for the taller picker.
        eq(fish.Rows.w.lureNote.points[1][5], -164)
    end,

    -- 24. Open list panel: the list frame spans the full width below the
    -- picker at y -178, with a coloured border top, and the row buttons carry
    -- name, bonus, count, and selected highlight sub-widgets.
    look_open_list_panel = function(_, eq)
        env.lureInfo = function() return nil, nil end
        local BOTH = { [6533] = 3, [6532] = 4 }
        local frame = run(pickView(true, BOTH), false)
        clickPicker()

        local list = fish.Rows.list
        at(list, 1, "TOPLEFT", frame, "TOPLEFT", 54, -178)
        at(list, 2, "TOPRIGHT", frame, "TOPRIGHT", -16, -178)
        eq(list.border.top.colorTexture[1], 0.42)

        local r1 = fish.Rows.listRows[1]
        local r2 = fish.Rows.listRows[2]
        eq(r1.name.justifyH, "LEFT")
        eq(r1.bonus.text, "+100")
        eq(r1.count.text, "x3")
        at(r1.bonus, 1, "LEFT", r1.name, "RIGHT", 4, 0)
        at(r1.count, 1, "RIGHT", r1, "RIGHT", -6, 0)
        eq(r1.selected.shown, true)
        eq(r2.selected.shown, false)
    end,

    -- 25. Pole in bags: the breakdown text names the skill, the no-pole and
    -- no-lure state, and the equip and apply buttons anchor to the right with
    -- their own labels: equip enabled, apply disabled, and no custom backing
    -- (the panel template paints them).
    look_pole_in_bags = function(_, eq)
        env.lureInfo = function() return nil, nil end
        local BOTH = { [6533] = 3, [6532] = 4 }
        local frame, equip, apply = run(pickView(false, BOTH), false)

        eq(Bar.w.breakdown.text, "Skill 34, no pole, no lure")
        at(equip, 1, "TOPRIGHT", frame, "TOPRIGHT", -16, -97)
        at(apply, 1, "TOPRIGHT", frame, "TOPRIGHT", -16, -138)
        eq(rawget(equip, "enabled"), true)
        eq(rawget(apply, "enabled"), false)
        eq(rawget(equip, "bg"), nil)
    end,

    -- 26. Combat: no method runs on the secure buttons, so the disabled equip
    -- stand-in shows in their place; the picker and pole name still turn grey
    -- with the combat border colour and the picker arrow hides.
    look_combat = function(_, eq)
        env.lureInfo = function() return nil, nil end
        local BOTH = { [6533] = 3, [6532] = 4 }
        run(pickView(false, BOTH), true)

        eq(rawget(fish.Rows.w.equipStandIn, "shown"), true)
        eq(rawget(fish.Rows.w.equipStandIn, "enabled"), false)
        eq(fish.Rows.w.picker.border.top.colorTexture[1], 0.33)
        eq(fish.Rows.w.picker.arrow.shown, false)
        eq(fish.Rows.w.poleName.textColor[1], 0.6)
    end,

    -- 27. Nothing carried: the lure name says "None on" left-aligned, and the
    -- picker is hidden.
    look_none_carried = function(_, eq)
        env.lureInfo = function() return nil, nil end
        run(pickView(true, {}), false)

        local w = fish.Rows.w
        eq(w.lureName.text, "None on")
        eq(w.lureName.justifyH, "LEFT")
        eq(w.picker.shown, false)
    end,

    -- 28. Five fish rows fit: at the new minimum height 556 and default 572
    -- the lifetime body can still show at least 5 rows.
    look_five_fish_rows_fit = function(_, eq)
        env.lureInfo = function() return nil, nil end
        run(pickView(true, {}), false)

        eq(Bar.MIN_HEIGHT, 556)
        eq(Bar.HEIGHT, 572)
        local _, h = Bar.ClampSize(400, 480)
        eq(h, 556)

        fish.Tabs.extra = 0
        fish.Tabs.planExtra = 60
        local model = {
            state = "rows",
            header = "h",
            note = "n",
            worthNote = "p",
            total = { count = 9, worth = "1" },
            rows = {
                { name = "f", count = 1, worth = "1", last = "today" },
                { name = "f", count = 1, worth = "1", last = "today" },
                { name = "f", count = 1, worth = "1", last = "today" },
                { name = "f", count = 1, worth = "1", last = "today" },
                { name = "f", count = 1, worth = "1", last = "today" },
                { name = "f", count = 1, worth = "1", last = "today" },
                { name = "f", count = 1, worth = "1", last = "today" },
            },
            zones = {
                { zone = "z", fish = 1, sessions = "1" },
                { zone = "z", fish = 1, sessions = "1" },
            },
        }
        for _, height in ipairs({556, 572}) do
            local lines = fish.Tabs.LifetimeLines(model, fish.Tabs.Capacity(height))
            local count = 0
            for _, line in ipairs(lines) do
                if line.kind == "row" then
                    count = count + 1
                end
            end
            eq(count >= 5, true)
        end
        fish.Tabs.planExtra = 0
    end,

    -- 29. Tabs close the gap: the tab strip starts at y 182 and the body at
    -- y 224, tighter than the current 208/250.
    look_tabs_close_the_gap = function(_, eq)
        env.lureInfo = function() return nil, nil end
        run(pickView(true, {}), false)

        eq(fish.Tabs.TAB_TOP, 182)
        eq(fish.Tabs.BODY_TOP, 224)
    end,
}