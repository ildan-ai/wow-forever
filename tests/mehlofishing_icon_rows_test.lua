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

-- Load Data, Pick, Tabs, Rows and Bar into a fresh namespace in that order,
-- the same chunk helper the other tests use. Body and Session are loaded too
-- because Tabs.Refresh (called from Bar.Refresh) reads ns.Body and ns.Session;
-- without them the refresh would error on a nil index.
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

-- The rows the tests read back. The fake's __index hands a no-op for unset
-- uppercase keys, so the widgets are located through rawget only.
local function widget(w, key)
    return rawget(w, key)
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
        eq(pbonus ~= nil and string.find(pbonus, "x3", 1, true) ~= nil, true)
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
}