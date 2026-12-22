-- Tests for ns.PlanStop: Read, Apply, Open, and integration with Bar.Build/Refresh.
-- PlanStop.lua does not exist yet; these tests fail until it lands.
-- Harness style copied from tests/mehlofishing_resize_test.lua.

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

-- Fake widget that records text and shown state.
local function newFakeWidget()
    local w = {
        text = nil,
        shown = nil,
        points = {},
        width = nil,
        height = nil,
    }
    function w:SetText(t) self.text = t end
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false end
    function w:SetPoint(point, rel, relPoint, x, y)
        self.points[#self.points + 1] = {
            point = point, rel = rel, relPoint = relPoint, x = x, y = y,
        }
    end
    function w:ClearAllPoints() self.points = {} end
    function w:SetWidth(v) self.width = v end
    function w:SetHeight(v) self.height = v end
    function w:GetWidth() return rawget(self, "width") or 330 end
    function w:GetHeight() return rawget(self, "height") or 356 end
    function w:SetSize(wid, hei) self.width = wid; self.height = hei end
    function w:SetWordWrap(v) self.wordWrap = v end
    function w:SetResizable(v) self.resizable = v end
    function w:SetResizeBounds(a, b, c, d) self.bounds = { a, b, c, d } end
    function w:SetScript(scriptName, handler)
        if type(rawget(self, "scripts")) ~= "table" then rawset(self, "scripts", {}) end
        self.scripts[scriptName] = handler
    end
    function w:StartSizing(point) self.sizing = point end
    function w:StopMovingOrSizing() self.stopped = true end
    function w:SetMovable(v) self.movable = v end
    function w:EnableMouse(v) self.mouseEnabled = v end
    function w:SetClampedToScreen(v) self.clamped = v end
    function w:SetToplevel(v) self.toplevel = v end
    function w:RegisterForDrag(...) end
    function w:SetNormalTexture(...) end
    function w:SetHighlightTexture(...) end
    function w:SetPushedTexture(...) end
    function w:SetParent(p) self.parent = p end
    function w:CreateFontString(...)
        local f = newFakeWidget()
        return f
    end
    function w:CreateTexture(...)
        local t = newFakeWidget()
        return t
    end
    function w:SetAllPoints(...) end
    function w:SetColorTexture(...) end
    function w:IsShown() return rawget(self, "shown") == true end
    function w:StartMoving(...) end
    function w:GetPoint(n)
        local p = rawget(self, "points")
        if p and p[n] then
            local pt = p[n]
            return pt.point, pt.rel, pt.relPoint, pt.x, pt.y
        end
        return nil
    end
    setmetatable(w, {
        __index = function(_, key)
            return function() end
        end,
    })
    return w
end

-- Frame class used for builds.
local frameClass
local createFrameStub

frameClass = newFakeWidget

createFrameStub = function(kind, name, parent, template)
    local f = frameClass(kind, name)
    f.parent = parent
    f.template = template
    return f
end

-- Load a module chunk into a fresh namespace.
local function chunk(path, fish)
    local c = assert(loadfile(path), path)
    c("MehloFishing", fish)
end

-- Build a fresh fake world, install globals, run Bar.Build.
-- Returns the frame, the widget list, and the fish namespace.
local function buildBar()
    local all = {}
    local fish = {}
    local db = {
        settings = {},
        characters = {},
        catches = {},
    }
    -- Load Data first (provides DEFAULT_SETTINGS, DisplayName, etc.)
    chunk("MehloFishing/Data.lua", fish)
    for k, v in pairs(fish.Data.DEFAULT_SETTINGS or {}) do db.settings[k] = v end
    -- Load PlanStop before Bar so Bar can reference ns.PlanStop.
    chunk("MehloFishing/PlanStop.lua", fish)
    -- Load Bar.
    chunk("MehloFishing/Bar.lua", fish)

    local Bar = fish.Bar
    Bar.frame = nil
    Bar.w = nil

    put("CreateFrame", createFrameStub)
    put("UIParent", newFakeWidget())
    put("UISpecialFrames", {})
    put("InCombatLockdown", function() return false end)

    fish.db = db

    local ok, err = pcall(Bar.Build)
    restore()
    if not ok then error(err) end
    return Bar.frame, all, fish
end

return {
    ReadNoGlobal = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop
            put("MehloSkills_FishPlanStop", nil)
            local result = PlanStop.Read()
            eq(result, nil)
        end)
        restore()
        if not ok then error(err) end
    end,

    ReadError = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop

            -- Global is a function that errors.
            put("MehloSkills_FishPlanStop", function() error("x") end)
            local r = PlanStop.Read()
            eq(r, nil)

            -- Global returns 5 (not a table).
            put("MehloSkills_FishPlanStop", function() return 5 end)
            r = PlanStop.Read()
            eq(r, nil)

            -- Global returns { text = 4 } (text is not a string).
            put("MehloSkills_FishPlanStop", function() return { text = 4 } end)
            r = PlanStop.Read()
            eq(r, nil)
        end)
        restore()
        if not ok then error(err) end
    end,

    ReadData = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop

            -- Full data with opener present.
            put("MehloSkills_FishPlanStop", function()
                return {
                    zone = "Durotar",
                    text = "Plan stop: Durotar coast",
                    detail = "Guide fit, not verified by a catch. Spot unknown.",
                }
            end)
            put("MehloSkills_OpenFishPlan", function() end)
            local r = PlanStop.Read()
            eq(r ~= nil, true)
            eq(r.text, "Plan stop: Durotar coast")
            eq(r.detail, "Guide fit, not verified by a catch. Spot unknown.")
            eq(r.canOpen, true)

            -- With the opener nil, canOpen is false.
            put("MehloSkills_OpenFishPlan", nil)
            r = PlanStop.Read()
            eq(r.canOpen, false)

            -- With detail missing, detail is "".
            put("MehloSkills_FishPlanStop", function()
                return { text = "some text" }
            end)
            put("MehloSkills_OpenFishPlan", function() end)
            r = PlanStop.Read()
            eq(r.detail, "")
        end)
        restore()
        if not ok then error(err) end
    end,

    ApplyShows = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop

            -- Build a fake w with planStop, planDetail, planButton fields.
            local planStop = newFakeWidget()
            local planName = newFakeWidget()
            local planDetail = newFakeWidget()
            local planButton = newFakeWidget()
            local w = {
                planStop = planStop,
                planName = planName,
                planDetail = planDetail,
                planButton = planButton,
            }

            -- With data and opener, all four shown, correct text.
            put("MehloSkills_FishPlanStop", function()
                return {
                    text = "Plan stop: Durotar coast",
                    detail = "Detail text.",
                }
            end)
            put("MehloSkills_OpenFishPlan", function() end)
            PlanStop.Apply(w)
            eq(planStop.text, "Plan stop")
            eq(planName.text, "Durotar coast")
            eq(planDetail.text, "Detail text.")
            eq(planStop.shown, true)
            eq(planName.shown, true)
            eq(planDetail.shown, true)
            eq(planButton.shown, true)

            -- Without the opener, button is hidden.
            put("MehloSkills_OpenFishPlan", nil)
            PlanStop.Apply(w)
            eq(planStop.text, "Plan stop")
            eq(planName.text, "Durotar coast")
            eq(planDetail.text, "Detail text.")
            eq(planStop.shown, true)
            eq(planName.shown, true)
            eq(planDetail.shown, true)
            eq(planButton.shown, false)

            -- Nil w: no error.
            PlanStop.Apply(nil)

            -- Missing fields: no error.
            PlanStop.Apply({})
        end)
        restore()
        if not ok then error(err) end
    end,

    ApplyClears = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop

            local planStop = newFakeWidget()
            local planName = newFakeWidget()
            local planDetail = newFakeWidget()
            local planButton = newFakeWidget()
            -- Start all four shown.
            planStop.shown = true
            planName.shown = true
            planDetail.shown = true
            planButton.shown = true
            local w = {
                planStop = planStop,
                planName = planName,
                planDetail = planDetail,
                planButton = planButton,
            }

            -- No global: texts cleared to "" and all four hidden.
            put("MehloSkills_FishPlanStop", nil)
            PlanStop.Apply(w)
            eq(planStop.text, "")
            eq(planName.text, "")
            eq(planDetail.text, "")
            eq(planStop.shown, false)
            eq(planName.shown, false)
            eq(planDetail.shown, false)
            eq(planButton.shown, false)
        end)
        restore()
        if not ok then error(err) end
    end,

    -- Apply answers shown and whole: with the "Plan stop: " prefix the rows
    -- show split between planStop and planName (shown true, whole false); a
    -- text without the prefix shows whole in planStop (shown true, whole
    -- true). The return values are what Bar.Refresh stacks the tab strip on.
    ApplyWholeText = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop

            local planStop = newFakeWidget()
            local planName = newFakeWidget()
            local planDetail = newFakeWidget()
            local planButton = newFakeWidget()
            local w = {
                planStop = planStop,
                planName = planName,
                planDetail = planDetail,
                planButton = planButton,
            }

            -- Text without the prefix: the whole string shows in planStop,
            -- planName stays empty, and both returns are true.
            put("MehloSkills_FishPlanStop", function()
                return {
                    text = "Plan: learn Journeyman Fishing",
                    detail = "Detail text.",
                }
            end)
            put("MehloSkills_OpenFishPlan", function() end)
            local shown, whole = PlanStop.Apply(w)
            eq(shown, true)
            eq(whole, true)
            eq(planStop.text, "Plan: learn Journeyman Fishing")
            eq(planName.text, "")

            -- The prefixed text splits the label from the name: shown true,
            -- whole false.
            put("MehloSkills_FishPlanStop", function()
                return {
                    text = "Plan stop: Durotar coast",
                    detail = "Detail text.",
                }
            end)
            shown, whole = PlanStop.Apply(w)
            eq(shown, true)
            eq(whole, false)
            eq(planStop.text, "Plan stop")
            eq(planName.text, "Durotar coast")
        end)
        restore()
        if not ok then error(err) end
    end,

    OpenCalls = function(_, eq)
        local ok, err = pcall(function()
            local fish = {}
            chunk("MehloFishing/PlanStop.lua", fish)
            local PlanStop = fish.PlanStop

            -- Opener sets a flag -> Open returns true and flag is set.
            local called = false
            put("MehloSkills_OpenFishPlan", function() called = true end)
            local r = PlanStop.Open()
            eq(r, true)
            eq(called, true)

            -- Opener nil -> false.
            put("MehloSkills_OpenFishPlan", nil)
            r = PlanStop.Open()
            eq(r, false)

            -- Opener errors -> still returns true, no error escapes.
            put("MehloSkills_OpenFishPlan", function() error("boom") end)
            r = PlanStop.Open()
            eq(r, true)
        end)
        restore()
        if not ok then error(err) end
    end,

    BarBuildHasRows = function(_, eq)
        local ok, err = pcall(function()
            local frame, all, fish = buildBar()
            local Bar = fish.Bar

            -- The three plan stop widgets exist.
            eq(type(Bar.w.planStop), "table")
            eq(type(Bar.w.planDetail), "table")
            eq(type(Bar.w.planButton), "table")

            -- planStop's point list has an entry whose y matches the y that
            -- Bar.Anchor(Bar.frame, "TOPLEFT", 16, 187) returns as its 5th value.
            local _, _, _, _, expectedYStop = Bar.Anchor(Bar.frame, "TOPLEFT", 16, 187)
            local foundStop = false
            for _, p in ipairs(Bar.w.planStop.points) do
                if p.y == expectedYStop then
                    foundStop = true
                    break
                end
            end
            eq(foundStop, true)

            -- planDetail's point list has an entry whose y matches the y that
            -- Bar.Anchor(Bar.frame, "TOPLEFT", 16, 208) returns as its 5th value.
            local _, _, _, _, expectedYDetail = Bar.Anchor(Bar.frame, "TOPLEFT", 16, 208)
            local foundDetail = false
            for _, p in ipairs(Bar.w.planDetail.points) do
                if p.y == expectedYDetail then
                    foundDetail = true
                    break
                end
            end
            eq(foundDetail, true)

            -- Set the global to return data, make the frame shown, call Refresh.
            put("UnitGUID", function() return "guid-test" end)
            put("MehloSkills_FishPlanStop", function()
                return {
                    text = "Plan stop: Durotar coast",
                    detail = "Guide fit, not verified by a catch. Spot unknown.",
                }
            end)
            put("MehloSkills_OpenFishPlan", function() end)

            -- Make the frame shown so Refresh does not bail.
            rawset(Bar.frame, "shown", true)

            -- Refresh needs a db with characters.
            fish.db = fish.db or {}
            fish.db.characters = fish.db.characters or {}

            Bar.Refresh()

            -- The prefix splits into the fixed label and the name: planStop
            -- shows "Plan stop" and planName shows the rest.
            eq(Bar.w.planStop.text, "Plan stop")
            eq(Bar.w.planName.text, "Durotar coast")
        end)
        restore()
        if not ok then error(err) end
    end,
}