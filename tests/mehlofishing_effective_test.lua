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
        eq(rawget(brk, "text"), "Skill 34, pole +0, lure |cff1eff00+25|r (Shiny Bauble, 9 min left)")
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

    effective_pole_not_worn_drops_the_breakdown = function(_, eq)
        local view = { poleWorn = false, poleID = 6256, action = "cast", trip = 0 }
        local envStub = {
            lureInfo = function() return nil end,
            itemName = function(id) return "item" .. tostring(id) end,
            fishKeys = function() return {} end,
        }
        -- Nothing worn, so the parts cannot be checked: the total stands alone.
        local eff, brk = refresh(view, envStub, 0)
        eq(rawget(eff, "text"), "|cff1eff00" .. "34" .. "|r")
        eq(rawget(brk, "text"), "")
    end,
}
