-- The effective skill rows of the bar: what Refresh fills into w.effectiveValue
-- and w.breakdown for every case the client can throw at them. Every global goes
-- through put so it is restored afterwards, in the style of
-- tests/mehlofishing_resize_test.lua; field checks use rawget because the fake's
-- catch-all __index would hand back a no-op function for an unset key.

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

-- The fake world every build creates into: shared widget list plus the stubs.
local all = {}

-- Fake widget. Fields are read with rawget where they matter; anything not
-- defined falls through to a no-op method via __index. SetText records into
-- "text" so the tests can compare what was written.
local function newWidget(kind, name)
    local w = {
        kind = kind,
        name = name,
        text = nil,
        scripts = {},
        shown = true, -- the fake frame stays visible so Refresh keeps going
    }
    setmetatable(w, {
        __index = function(_, key)
            return function() end
        end,
    })
    function w:SetText(t)
        self.text = t
    end
    function w:GetText()
        return rawget(self, "text") or ""
    end
    function w:IsShown()
        return rawget(self, "shown")
    end
    function w:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end
    function w:SetPoint(...)
        -- rawget/rawset because the catch-all __index would otherwise hand back
        -- a no-op function for "points" on first read.
        local pts = rawget(self, "points")
        if pts == nil then
            pts = {}
            rawset(self, "points", pts)
        end
        pts[#pts + 1] = { ... }
    end
    function w:CreateFontString(...)
        local f = newWidget("FontString", nil)
        all[#all + 1] = f
        return f
    end
    function w:CreateTexture(...)
        local t = newWidget("Texture", nil)
        all[#all + 1] = t
        return t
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

-- Load Data and Bar into a fresh namespace, as the other tests load them.
local function chunk(path, fish)
    local c = assert(loadfile(path), path)
    c("MehloFishing", fish)
end

local fish = {}
chunk("MehloFishing/Data.lua", fish)
chunk("MehloFishing/Bar.lua", fish)
local Bar = fish.Bar

-- Build once per call: fresh widgets, fake client installed, defaults database.
-- The frame answers IsShown with true so Refresh keeps going after the build.
local function build()
    all = {}
    Bar.frame = nil
    Bar.w = nil
    fish.db = { settings = {}, characters = {}, catches = {} }
    put("CreateFrame", createFrameStub)
    put("UIParent", newWidget("Frame", "UIParent"))
    put("UISpecialFrames", {})
    local ok, err = pcall(Bar.Build)
    restore()
    if not ok then error(err) end
    return Bar.frame
end

-- Run one scenario: build, wire Keys/Core to the given view and env, install
-- the client globals the Refresh body reads (UNITGUID/skill API/lockdown/binding
-- text), run Refresh, and restore them all. Returns the effective value and
-- breakdown rows so the test can read their recorded SetText values.
local function refresh(view, envStub, modifier, skillLineOverride)
    local frame = build()
    -- Make sure a build before this point left the bar visible for Refresh.
    rawset(frame, "shown", true)
    fish.Keys = { GetView = function() return view end }
    fish.Core = { env = envStub }
    put("UnitGUID", function() return "Player-1" end)
    put("GetNumSkillLines", function() return 1 end)
    put("GetSkillLineInfo", function(index)
        if skillLineOverride then return skillLineOverride(index) end
        return "Fishing", false, true, 34, 0, modifier, 75
    end)
    put("InCombatLockdown", function() return false end)
    put("GetBindingText", function(key) return key end)
    local ok, err = pcall(Bar.Refresh)
    restore()
    if not ok then error(err) end
    return Bar.w.effectiveValue, Bar.w.breakdown
end

-- A lure-on scenario for the ticker tests: build, wire a lure into env, install
-- the client globals Refresh reads, then run Refresh with C_Timer stubbed so the
-- ticker is recorded rather than scheduled. The caller keeps control of the
-- stub between calls, so this helper does not restore globals; the test does.
-- Returns the frame so the test can fire its OnHide script.
local function buildLureFrame()
    local frame = build()
    rawset(frame, "shown", true)
    fish.Keys = { GetView = function() return { poleWorn = true, poleID = 6256 } end }
    fish.Core = { env = {
        lureInfo = function() return 263, 540000 end,
        itemName = function(id) return "item" .. tostring(id) end,
        fishKeys = function() return {} end,
    } }
    put("UnitGUID", function() return "Player-1" end)
    put("GetNumSkillLines", function() return 1 end)
    put("GetSkillLineInfo", function() return "Fishing", false, true, 34, 0, 25, 75 end)
    put("InCombatLockdown", function() return false end)
    put("GetBindingText", function(key) return key end)
    return frame
end

return {
    effective_no_lure = function(_, eq)
        local view = { poleWorn = true, poleID = 6256, action = "cast", trip = 0 }
        local envStub = {
            lureInfo = function() return nil end,
            itemName = function(id) return "item" .. tostring(id) end,
            fishKeys = function() return {} end,
        }
        local eff, brk = refresh(view, envStub, 0)
        eq(rawget(eff, "text"), "|cff1eff00" .. "34" .. "|r")
        eq(rawget(brk, "text"), "Skill 34, pole +0, no lure")
        eq(rawget(Bar.w.effectiveLabel, "text"), "Effective")
    end,

    effective_with_a_lure = function(_, eq)
        local view = { poleWorn = true, poleID = 6256, action = "cast", trip = 0 }
        local envStub = {
            lureInfo = function() return 263, 540000 end,
            itemName = function(id)
                if id == 6529 then return "Shiny Bauble" end
                return "item" .. tostring(id)
            end,
            fishKeys = function() return {} end,
        }
        local eff, brk = refresh(view, envStub, 25)
        eq(rawget(eff, "text"), "|cff1eff00" .. "59" .. "|r")
        eq(rawget(brk, "text"), "Skill 34, pole +0, lure |cff1eff00+25|r")
    end,

    effective_mismatch_shows_only_the_total = function(_, eq)
        local view = { poleWorn = true, poleID = 6256, action = "cast", trip = 0 }
        -- No lure but a modifier that does not add up to any part: total only.
        local envStub = {
            lureInfo = function() return nil end,
            itemName = function(id) return "item" .. tostring(id) end,
            fishKeys = function() return {} end,
        }
        local eff, brk = refresh(view, envStub, 40)
        eq(rawget(eff, "text"), "|cff1eff00" .. "74" .. "|r")
        eq(rawget(brk, "text"), "")
        -- An unknown enchant id maps to no lure bonus either: total only.
        local unknownEnv = {
            lureInfo = function() return 99999, 60000 end,
            itemName = function(id) return "item" .. tostring(id) end,
            fishKeys = function() return {} end,
        }
        eff, brk = refresh(view, unknownEnv, 25)
        eq(rawget(eff, "text"), "|cff1eff00" .. "59" .. "|r")
        eq(rawget(brk, "text"), "")
    end,

    effective_missing_modifier_shows_nothing = function(_, eq)
        local view = { poleWorn = true, poleID = 6256, action = "cast", trip = 0 }
        local envStub = {
            lureInfo = function() return nil end,
            itemName = function(id) return "item" .. tostring(id) end,
            fishKeys = function() return {} end,
        }
        -- Skill line stops after the rank: the sixth value comes back nil, so
        -- there is no honest total and both lines stay empty.
        local eff, brk = refresh(view, envStub, nil, function(_)
            return "Fishing", false, true, 34, 0, nil, 75
        end)
        eq(rawget(eff, "text"), "")
        eq(rawget(brk, "text"), "")
    end,

    effective_pole_not_worn_says_no_pole = function(_, eq)
        local view = { poleWorn = false, poleID = 6256, action = "cast", trip = 0 }
        local envStub = {
            lureInfo = function() return nil end,
            itemName = function(id) return "item" .. tostring(id) end,
            fishKeys = function() return {} end,
        }
        -- Nothing worn and the total is the bare rank, so the line says so.
        local eff, brk = refresh(view, envStub, 0)
        eq(rawget(eff, "text"), "|cff1eff00" .. "34" .. "|r")
        eq(rawget(brk, "text"), "Skill 34, no pole, no lure")
        eff, brk = refresh(view, envStub, 5)
        eq(rawget(eff, "text"), "|cff1eff00" .. "39" .. "|r")
        eq(rawget(brk, "text"), "")
    end,

    -- The lure-row minutes ticker: a 15-second C_Timer ticker repaints the
    -- window only while a lure is on, and stops when the lure goes away.
    ticker_starts_only_while_a_lure_is_on = function(_, eq)
        Bar.ticker = nil
        local savedTimer = _G.C_Timer
        local sec, fn, cancelled = nil, nil, false
        _G.C_Timer = {
            NewTicker = function(s, f)
                sec = s
                fn = f
                return { Cancel = function() cancelled = true end }
            end,
        }
        local ok, err = pcall(function()
            buildLureFrame()
            -- A lure is on, so Refresh starts exactly one ticker at 15 seconds.
            Bar.Refresh()
            eq(sec, 15)
            eq(type(fn), "function")
            eq(Bar.ticker ~= nil, true)
            -- A second Refresh must not create a second ticker.
            local before = Bar.ticker
            Bar.Refresh()
            eq(Bar.ticker, before)

            -- No lure on: the ticker is cancelled and forgotten.
            fish.Core.env.lureInfo = function() return nil end
            Bar.Refresh()
            eq(cancelled, true)
            eq(Bar.ticker, nil)
        end)
        _G.C_Timer = savedTimer
        Bar.ticker = nil
        restore()
        if not ok then error(err) end
    end,

    -- The recorded ticker callback repaints the window: calling it runs
    -- Bar.Refresh, which writes the effective row again.
    ticker_callback_refreshes = function(_, eq)
        Bar.ticker = nil
        local savedTimer = _G.C_Timer
        local fn = nil
        _G.C_Timer = {
            NewTicker = function(s, f)
                fn = f
                return { Cancel = function() end }
            end,
        }
        local ok, err = pcall(function()
            buildLureFrame()
            Bar.Refresh()
            eq(type(fn), "function")
            -- Count SetText calls on the effective row: the callback must
            -- repaint it through Bar.Refresh.
            local eff = Bar.w.effectiveValue
            local before = rawget(eff, "text")
            local calls = 0
            local realSetText = eff.SetText
            eff.SetText = function(self, t)
                calls = calls + 1
                realSetText(self, t)
            end
            fn()
            eq(calls > 0, true)
            eq(rawget(eff, "text"), before)
        end)
        _G.C_Timer = savedTimer
        Bar.ticker = nil
        restore()
        if not ok then error(err) end
    end,

    -- Hiding the window stops the ticker and closes the open lure list, so a
    -- hidden frame keeps neither a timer nor a pushed-down tab offset.
    hiding_the_window_stops_the_ticker_and_closes_the_list = function(_, eq)
        Bar.ticker = nil
        local savedTimer = _G.C_Timer
        local cancelled, closed = false, false
        _G.C_Timer = {
            NewTicker = function(s, f)
                return { Cancel = function() cancelled = true end }
            end,
        }
        local ok, err = pcall(function()
            local frame = buildLureFrame()
            Bar.Refresh()
            eq(Bar.ticker ~= nil, true)
            -- Wire a Rows stub whose CloseList records the call.
            fish.Rows = { CloseList = function() closed = true end }
            -- Fire the frame's OnHide script.
            frame.scripts.OnHide(frame)
            eq(cancelled, true)
            eq(Bar.ticker, nil)
            eq(closed, true)
            fish.Rows = nil
        end)
        _G.C_Timer = savedTimer
        Bar.ticker = nil
        restore()
        if not ok then error(err) end
    end,

    -- Without C_Timer the ticker code must not error and must leave no ticker.
    no_ticker_without_C_Timer = function(_, eq)
        Bar.ticker = nil
        local savedTimer = _G.C_Timer
        _G.C_Timer = nil
        local ok, err = pcall(function()
            buildLureFrame()
            Bar.Refresh()
            eq(Bar.ticker, nil)
        end)
        _G.C_Timer = savedTimer
        Bar.ticker = nil
        restore()
        if not ok then error(err) end
    end,
}
