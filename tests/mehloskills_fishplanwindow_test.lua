local ns = ...

-- FishPlanWindow is the UI layer over FishPlan/FishPlanView. The host has no
-- rows any more: Refresh lays out positioned items with FishPlanLayout and
-- FishPlanDraw paints them onto pooled frames.

-- A recording fake frame: every method a real client frame has, storing what
-- it was told. Mirrors the helper in mehloskills_planwindow_test.lua, plus the
-- extra no-ops FishPlanWindow needs.
local function newFrame(kind)
    local f = { kind = kind, points = {}, scripts = {} }
    function f:SetText(text) f.text = text end
    function f:GetText() return f.text or "" end
    function f:GetStringHeight()
        local _, n = string.gsub(f.text or "", "\n", "")
        return 14 * (1 + n)
    end
    function f:GetStringWidth() return 6 * #(f.text or "") end
    function f:SetPoint(point, rel, relPoint, x, y)
        f.points[#f.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    function f:ClearAllPoints() f.points = {} end
    function f:SetHeight(h) f.height = h end function f:SetWidth(w) f.w = w end
    function f:SetSize(w, h) f.w = w; f.h = h end
    function f:Show() f.shown = true end function f:Hide() f.shown = false end
    function f:SetScript(name, fn) f.scripts[name] = fn end
    function f:EnableMouse(flag) f.mouse = flag end
    function f:SetColorTexture(r, g, b, a) f.color = { r, g, b, a } end
    function f:SetJustifyH(j) f.justifyH = j end
    function f:SetWordWrap(w) f.wrap = w end
    function f:SetFontObject(o) f.fontObject = o end
    function f:SetTextColor(r, g, b) f.color = { r = r, g = g, b = b } end
    function f:SetChecked(v) f.checked = v end
    function f:GetChecked() return f.checked end
    function f:SetEnabled(v) f.enabled = v end
    function f:Enable() f.enabled = true end
    function f:Disable() f.enabled = false end
    function f:GetWidth() return f.width end
    function f:IsShown() return f.shown == true end
    function f:SetTexture(t) f.texture = t end
    function f:SetVertexColor(r, g, b) f.vertex = { r, g, b } end
    function f:SetDrawLayer(layer, sub) f.layer = layer end
    function f:SetVerticalScroll(v)
        f.vscroll = v
        f.scrollCalls = (f.scrollCalls or 0) + 1
    end
    function f:SetScrollChild(child) f.scrollChild = child end
    function f:CreateTexture() return newFrame("Texture") end
    function f:CreateFontString() return newFrame("FontString") end
    -- Extra no-ops required by FishPlanWindow.
    function f:SetNormalFontObject() end
    function f:RegisterForClicks() end
    function f:SetAllPoints() end
    function f:SetClipsChildren() end
    function f:SetMinMaxValues() end
    function f:SetValue() end
    return f
end

-- Installs the fake client for one test and restores every global it
-- touched after, so no fake leaks into the next test file.
local function withGlobals(fn)
    local old = {
        CreateFrame = _G.CreateFrame,
        C_SkillInfo = _G.C_SkillInfo,
        MehloMarket_BuyPriceFor = _G.MehloMarket_BuyPriceFor,
        MehloFishing_GetCatches = _G.MehloFishing_GetCatches,
    }
    _G.CreateFrame = function(kind) return newFrame(kind) end
    _G.C_SkillInfo = nil
    _G.MehloMarket_BuyPriceFor = nil
    _G.MehloFishing_GetCatches = nil
    local ok, err = pcall(fn)
    _G.CreateFrame = old.CreateFrame
    _G.C_SkillInfo = old.C_SkillInfo
    _G.MehloMarket_BuyPriceFor = old.MehloMarket_BuyPriceFor
    _G.MehloFishing_GetCatches = old.MehloFishing_GetCatches
    if not ok then error(err, 0) end
end

local F = assert(loadfile("tests/mehloskills_plan_fixture.lua"))()

-- Load the modules FishPlanWindow depends on, in dependency order.
local function loadAll()
    local ns2 = {}
    local names = {
        "MehloSkills/Stock.lua",
        "MehloSkills/FishPlanData.lua",
        "MehloSkills/FishPlanPrep.lua",
        "MehloSkills/FishPlanView.lua",
        "MehloSkills/FishPlan.lua",
        "MehloSkills/FishPlanLayout.lua",
        "MehloSkills/FishPlanDraw.lua",
        "MehloSkills/FishPlanWindow.lua",
    }
    for _, name in ipairs(names) do
        local chunk = loadfile(name)
        assert(chunk, "cannot load " .. name)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.FishPlanWindow) == "table", "FishPlanWindow.lua did not define ns.FishPlanWindow")
    return ns2
end

-- The standard world: one Horde Orc in Thunder Bluff at level 20 with
-- Fishing 34/75 and Cooking 53/150 (one learned Longjaw recipe). A bags
-- db holds 21 Raw Longjaw Mud Snapper (6289) for G1. Returns db, bags.
local function world()
    local db = {}
    local rec = F.char(db, "G1", "Oc", nil)
    rec.level = 20
    rec.zone = "Thunder Bluff"
    rec.faction = "Horde"
    F.prof(db, "G1", "Fishing", 34, 75, nil)
    F.prof(db, "G1", "Cooking", 53, 150, {
        F.recipe(1, "Longjaw", true, 4592, { { 6289, 1 } }, { trivial = 130 }),
    })
    local bags = F.bagsDB()
    F.hold(bags, "G1", "bags", 6289, 21)
    return db, bags
end

local tests = {}

-- Every shown text of a host, in pool order.
local function shownTexts(host)
    local out = {}
    for _, fs in ipairs(host.texts or {}) do
        if fs.shown == true then
            out[#out + 1] = fs.text
        end
    end
    return out
end

-- Does the joined text list contain one entry?
local function hasShownText(list, want)
    for _, text in ipairs(list) do
        if text == want then
            return true
        end
    end
    return false
end

-- A world for a named character: the header shows "Name Surname (level)"
-- with live skill numbers taken from the saved record.
local function liveWorld()
    local db = {}
    local rec = F.char(db, "G1", "Mehl", "Oc")
    rec.class = "SHAMAN"
    rec.level = 20
    rec.zone = "Thunder Bluff"
    rec.faction = "Horde"
    F.prof(db, "G1", "Fishing", 139, 225, nil)
    F.prof(db, "G1", "Cooking", 134, 150, {
        F.recipe(1, "Longjaw", true, 4592, { { 6289, 1 } }, { trivial = 130 }),
    })
    local bags = F.bagsDB()
    F.hold(bags, "G1", "bags", 6289, 21)
    return db, bags
end

-- 1. CtxRecord: a context for a non-logged selected character has no live data.
function tests.CtxRecord(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.guid, "G1", "ctx.guid is the selected guid")
        assert_eq(ctx.record, db.characters.G1, "ctx.record is the selected character record")
        assert_eq(ctx.live, nil, "ctx.live is nil when selected does not match logged")
    end)
end

-- 2. CtxLive: a context for the logged character carries live skill data.
function tests.CtxLive(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G1", selectedGuid = "G1" }
        _G.C_SkillInfo = {
            GetNumSkillLines = function() return 2 end,
            GetSkillLineInfo = function(i)
                if i == 1 then return { name = "Fishing", rank = 135, maxRank = 225 } end
                return { name = "Cooking", rank = 124, maxRank = 150 }
            end,
        }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.live.Fishing.skill, 135, "ctx.live.Fishing.skill reads the live rank")
        assert_eq(ctx.live.Cooking.max, 150, "ctx.live.Cooking.max reads the live max rank")
    end)
end

-- 3. CtxCounts: bag counts work, nil bags means no counts function.
function tests.CtxCounts(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.counts(6289), 21, "ctx.counts(6289) returns 21 from bags")
        assert_eq(ctx.counts(6308), 0, "ctx.counts(6308) returns 0 for an unheld item")
    end)
    withGlobals(function()
        local ns2 = loadAll()
        local db, _ = world()
        local env = { skills = db, bags = F.bagsDB(), loggedGuid = "G2", selectedGuid = "G1" }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.counts, nil, "ctx.counts is nil when bags has no record for the selected guid")
    end)
    withGlobals(function()
        local ns2 = loadAll()
        local db, _ = world()
        local env = { skills = db, bags = nil, loggedGuid = "G2", selectedGuid = "G1" }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.counts, nil, "ctx.counts is nil when env.bags is nil")
    end)
end

-- 4. CtxPrice: price reads through MehloMarket_BuyPriceFor; nil global means nil.
function tests.CtxPrice(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        _G.MehloMarket_BuyPriceFor = function(id)
            if id == 6289 then return { unit = 10, seen = 1 } end
            return nil
        end
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.price(6289), 10, "ctx.price(6289) returns 10 from the global")
        assert_eq(ctx.price(6308), nil, "ctx.price(6308) returns nil for an unknown item")
    end)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(type(ctx.price), "function", "ctx.price is still a function with the global nil")
        assert_eq(ctx.price(6289), nil, "ctx.price(6289) returns nil when the global is nil")
    end)
end

-- 5. CtxCatches: catches reads through MehloFishing_GetCatches; error or nil means nil.
function tests.CtxCatches(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        _G.MehloFishing_GetCatches = function(guid)
            return { Durotar = { [6303] = { count = 4 } } }
        end
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.catches.Durotar[6303].count, 4, "ctx.catches reads the catch table from the global")
    end)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        _G.MehloFishing_GetCatches = function(guid) error("boom") end
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.catches, nil, "ctx.catches is nil when the global throws")
    end)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local env = { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        local ctx = ns2.FishPlanWindow.Ctx(env)
        assert_eq(ctx.catches, nil, "ctx.catches is nil when the global is nil")
    end)
end

-- 6. OpenDraws: Open draws the positioned layout items onto pooled frames.
function tests.OpenDraws(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        local host = ns2.FishPlanWindow.Create({}, envFn)
        ns2.FishPlanWindow.Open(host)
        assert(type(host.layout) == "table" and type(host.layout.items) == "table",
            "host.layout.items exists")
        -- The text pool shows every text item in order, and only those.
        local expectedTexts = {}
        for _, item in ipairs(host.layout.items) do
            if item.type == "text" then
                expectedTexts[#expectedTexts + 1] = item.text
            end
        end
        local shown = shownTexts(host)
        assert_eq(#shown, #expectedTexts, "the number of shown texts equals the number of text items")
        for i = 1, #expectedTexts do
            assert_eq(shown[i], expectedTexts[i], "shown text " .. i .. " matches the layout text in order")
        end
        assert_eq(host.link.shown, true, "the More link is shown")
        local label = host.link.label.text or ""
        assert(label:sub(1, 5) == "More:", "the link label starts with More:")
        -- The scroll reports no width on the fake client, so the layout
        -- keeps its default 520.
        assert_eq(host.child.w, 520, "the child spans the default layout width")
        assert_eq(host.child.h, math.max(host.layout.height, 10), "the child height follows the layout height")
        -- At least one icon drawn from the hero block.
        assert(host.icons[1] ~= nil, "an icon was drawn")
        assert_eq(host.icons[1].texture, "Interface\\Icons\\Trade_Fishing",
            "the first icon is the hero fishing icon")
    end)
end

-- 7. ToggleMore: clicking the More link expands, clicking again collapses.
function tests.ToggleMore(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        local host = ns2.FishPlanWindow.Create({}, envFn)
        ns2.FishPlanWindow.Open(host)
        local firstCount = #shownTexts(host)
        host.link.scripts.OnClick()
        assert_eq(host.state.expanded, true, "clicking More expands the view")
        assert_eq(host.link.label.text, "Hide more", "the link now says Hide more after expanding")
        local expandedList = shownTexts(host)
        assert(#expandedList > firstCount, "the expanded view shows more texts than before")
        assert(hasShownText(expandedList, "Stop"), "Stop is among the shown texts when expanded")
        -- Click again to collapse.
        host.link.scripts.OnClick()
        assert_eq(host.state.expanded, false, "clicking Hide more collapses the view")
        local collapsedList = shownTexts(host)
        assert_eq(#collapsedList, firstCount, "the shown text count is back to the first count")
        assert(not hasShownText(collapsedList, "Stop"), "Stop is not among the shown texts after collapsing")
    end)
end

-- 8. CloseHides: Close hides the frame; Open shows it again.
function tests.CloseHides(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        local host = ns2.FishPlanWindow.Create({}, envFn)
        ns2.FishPlanWindow.Open(host)
        assert_eq(host.frame.shown, true, "Open shows the frame")
        ns2.FishPlanWindow.Close(host)
        assert_eq(host.frame.shown, false, "Close hides the frame")
        ns2.FishPlanWindow.Open(host)
        assert_eq(host.frame.shown, true, "Open after Close shows the frame again")
    end)
end

-- 9. NoCharacter: an env with no characters shows the pick-a-character text.
function tests.NoCharacter(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local envFn = function()
            return { skills = { characters = {} }, bags = nil, loggedGuid = "G2", selectedGuid = nil }
        end
        local host = ns2.FishPlanWindow.Create({}, envFn)
        ns2.FishPlanWindow.Open(host)
        local shown = shownTexts(host)
        assert_eq(table.concat(shown, " "),
            "Pick a character at the left to see a fish plan.",
            "the only shown text is the no-character message")
        assert_eq(host.link, nil, "no link exists when no character is selected")
    end)
end

-- 9b. Reflow: OnSizeChanged follows the pane width while the frame shows,
-- and ignores resizes while hidden.
function tests.Reflow(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        local host = ns2.FishPlanWindow.Create({}, envFn)
        ns2.FishPlanWindow.Open(host)
        -- A narrower pane reflows the layout to the measured width.
        host.scroll.width = 408
        host.scroll.scripts.OnSizeChanged()
        assert_eq(host.width, 400, "the host width follows the narrower pane")
        assert_eq(host.child.w, 400, "the child follows the narrowed width")
        for _, item in ipairs(host.layout.items) do
            if item.type == "text" then
                assert(item.x + item.w <= 400,
                    "shown text stays inside the new width: " .. tostring(item.text))
            end
        end
        -- A wider pane reflows as well.
        host.scroll.width = 1108
        host.scroll.scripts.OnSizeChanged()
        assert_eq(host.width, 1100, "the host width follows the wider pane")
        -- While hidden the pane reports nothing: the width stays put.
        host.frame:Hide()
        host.scroll.width = 608
        host.scroll.scripts.OnSizeChanged()
        assert_eq(host.width, 1100, "a hidden window keeps its last width")
    end)
end

-- 9c. LiveFixture: the header carries the full name and both skill numbers.
function tests.LiveFixture(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = liveWorld()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        local host = ns2.FishPlanWindow.Create({}, envFn)
        ns2.FishPlanWindow.Open(host)
        local joined = table.concat(shownTexts(host), " ")
        assert(joined:find("Mehl Oc", 1, true) ~= nil, "the header shows the full character name")
        assert(joined:find("139", 1, true) ~= nil, "the header shows the Fishing skill")
        assert(joined:find("134", 1, true) ~= nil, "the header shows the Cooking skill")
    end)
end

-- 10. NoClient: Create returns nil when CreateFrame is nil or parent is nil.
function tests.NoClient(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        _G.CreateFrame = nil
        local host = ns2.FishPlanWindow.Create({}, envFn)
        assert_eq(host, nil, "Create returns nil when CreateFrame is nil")
    end)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local envFn = function()
            return { skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" }
        end
        local host = ns2.FishPlanWindow.Create(nil, envFn)
        assert_eq(host, nil, "Create returns nil when parent is nil")
    end)
end

-- 11. StopFishing: world() has Fishing 34/75, so the hero stop is Durotar coast.
function tests.StopFishing(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local s = ns2.FishPlanWindow.Stop({ skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" })
        assert_eq(s.zone, "Durotar", "the stop zone is Durotar")
        assert_eq(s.text, "Plan stop: Durotar coast", "the stop text")
        assert_eq(s.detail, "Guide fit, not verified by a catch. Spot unknown.", "the stop detail")
    end)
end

-- 12. StopVerified: catches confirm the stop.
function tests.StopVerified(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        _G.MehloFishing_GetCatches = function() return { Durotar = { [6303] = { count = 4 } } } end
        local s = ns2.FishPlanWindow.Stop({ skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" })
        assert_eq(s.detail, "Verified by your catches. Spot unknown.", "the verified detail")
    end)
end

-- 13. StopLearn: Fishing at its cap means learn the next rank.
function tests.StopLearn(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        F.prof(db, "G1", "Fishing", 75, 75, nil)
        local s = ns2.FishPlanWindow.Stop({ skills = db, bags = bags, loggedGuid = "G2", selectedGuid = "G1" })
        assert_eq(s.zone, nil, "no zone for a learn stop")
        assert_eq(s.text, "Plan: learn Journeyman Fishing", "the learn text")
        assert_eq(s.detail, "Fishing is at its cap.", "the learn detail")
    end)
end

-- 14. StopNil: missing selectedGuid or no Fishing on the record returns nil.
function tests.StopNil(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        local s = ns2.FishPlanWindow.Stop({ skills = { characters = {} }, bags = bags, loggedGuid = "G2", selectedGuid = nil })
        assert_eq(s, nil, "nil selectedGuid returns nil")
        local db2 = {}
        F.char(db2, "G1", "Oc", nil)
        local s2 = ns2.FishPlanWindow.Stop({ skills = db2, bags = bags, loggedGuid = "G2", selectedGuid = "G1" })
        assert_eq(s2, nil, "no Fishing on the record returns nil")
    end)
end

-- 15. StopGlobal: the global wrapper reads from _G and returns the plan.
function tests.StopGlobal(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, bags = world()
        assert_eq(type(_G.MehloSkills_FishPlanStop), "function", "the global is a function")
        local oldUnitGUID = _G.UnitGUID
        local oldMehloBagsDB = _G.MehloBagsDB
        local oldGlobal = _G.MehloSkills_FishPlanStop
        _G.UnitGUID = function() return "G1" end
        ns2.db = db
        _G.MehloBagsDB = bags
        local s = _G.MehloSkills_FishPlanStop()
        assert_eq(s.text, "Plan stop: Durotar coast", "the global returns the stop text")
        _G.UnitGUID = nil
        local s2 = _G.MehloSkills_FishPlanStop()
        assert_eq(s2, nil, "nil UnitGUID returns nil")
        _G.UnitGUID = oldUnitGUID
        _G.MehloBagsDB = oldMehloBagsDB
        _G.MehloSkills_FishPlanStop = oldGlobal
    end)
end

return tests