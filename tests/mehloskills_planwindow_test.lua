local ns = ...

-- PlanWindow over the fake client: the refresh cycle (build only when the
-- signature changed), combat deferral, the item name wait, the resize
-- redraw, open and close, the hooks and the damaged data paths. A fresh
-- module set per test, matching tests/mehloskills_planview_test.lua, so
-- no module state leaks between tests.
local F = assert(loadfile("tests/mehloskills_plan_fixture.lua"))()

-- A recording fake frame: every method a real client frame has, storing what it was told.
local function newFrame(kind)
    local f = { kind = kind, points = {}, scripts = {} }
    function f:SetText(text) f.text = text end
    function f:GetText() return f.text or "" end
    -- 14 per line: one line plus one extra per newline in the text.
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
    -- Only a stored width counts; a frame nobody measured answers nil.
    function f:GetWidth() return f.width end
    function f:SetVerticalScroll(v)
        f.vscroll = v
        f.scrollCalls = (f.scrollCalls or 0) + 1
    end
    function f:SetScrollChild(child) f.scrollChild = child end
    function f:CreateTexture() return newFrame("Texture") end
    function f:CreateFontString() return newFrame("FontString") end
    return f
end

-- A recording fake tooltip: calls land in .calls rows as { op, args }.
local function newTooltip()
    local tt = { calls = {} }
    local function rec(op, ...)
        local args = { ... }
        tt.calls[#tt.calls + 1] = { op = op, args = args }
    end
    function tt:SetOwner(owner, anchor) rec("SetOwner", owner, anchor) end
    function tt:SetHyperlink(link) rec("SetHyperlink", link) end
    function tt:AddLine(...) rec("AddLine", ...) end
    function tt:AddDoubleLine(...) rec("AddDoubleLine", ...) end
    function tt:Show() rec("Show") end function tt:Hide() rec("Hide") end
    return tt
end

-- Installs the fake client for one test and restores every global it
-- touched after, so no fake leaks into the next test file.
local function withGlobals(fn)
    local old = {
        CreateFrame = _G.CreateFrame,
        GameTooltip = _G.GameTooltip,
        InCombatLockdown = _G.InCombatLockdown,
        C_Item = _G.C_Item,
        C_Timer = _G.C_Timer,
        MehloMarket_LevelingStepsFor = _G.MehloMarket_LevelingStepsFor,
        MehloMarket_BuyPriceFor = _G.MehloMarket_BuyPriceFor,
    }
    _G.C_Item = nil
    _G.C_Timer = nil
    _G.InCombatLockdown = nil
    _G.MehloMarket_BuyPriceFor = nil
    _G.MehloMarket_LevelingStepsFor = nil
    _G.CreateFrame = function(kind) return newFrame(kind) end
    _G.GameTooltip = newTooltip()
    local ok, err = pcall(fn)
    _G.CreateFrame = old.CreateFrame
    _G.GameTooltip = old.GameTooltip
    _G.InCombatLockdown = old.InCombatLockdown
    _G.C_Item = old.C_Item
    _G.C_Timer = old.C_Timer
    _G.MehloMarket_LevelingStepsFor = old.MehloMarket_LevelingStepsFor
    _G.MehloMarket_BuyPriceFor = old.MehloMarket_BuyPriceFor
    if not ok then error(err, 0) end
end

-- A fresh namespace per test, loaded in dependency order.
local function loadAll()
    local ns2 = {}
    local names = { "Stock", "Plan", "ProfFormat", "PlanPicks", "PlanModel",
        "PlanTips", "PlanLeft", "PlanRight", "PlanView", "PlanFrame", "PlanWindow" }
    for _, name in ipairs(names) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.PlanWindow) == "table", "PlanWindow.lua did not define ns.PlanWindow")
    return ns2
end

-- The standard world: one warrior with Mining, one route step, one pick.
-- Returns the db, the settings table and the env table the envFn hands
-- back, so a test can mutate any of them between refreshes.
local function world(opts)
    opts = opts or {}
    local db = {}
    local record = F.char(db, "G1", "Mehl", "Oc")
    record.level = 20
    record.class = "WARRIOR"
    F.prof(db, "G1", "Mining", 10, 75, nil)
    local step = F.step("Mining", "Smelt Copper", 2841, 10, 40, { { id = 2770, n = 1 } })
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ step })
    -- A price source that knows nothing: the ore lands in the unpriced
    -- list instead of turning the whole price table off.
    _G.MehloMarket_BuyPriceFor = function() return nil end
    local settings = {
        planPicks = opts.picks or { { guid = "G1", profession = "Mining" } },
        planLevels = opts.levels or 5,
    }
    local env = {
        skills = db,
        bags = nil,
        settings = settings,
        loggedGuid = "G1",
        selectedGuid = "G1",
        now = 1000000,
    }
    return db, settings, env
end

-- One pane as PlanWindow expects it: a child, a scroll with a known
-- width, fresh row state and the anchor its tips open towards.
local function pane(anchor)
    local scroll = newFrame("ScrollFrame")
    scroll.width = 300
    return { child = newFrame("Frame"), scroll = scroll, state = {}, anchor = anchor }
end

local function newHost(envFn)
    return {
        frame = newFrame("Frame"),
        state = { envFn = envFn },
        left = pane("ANCHOR_LEFT"),
        right = pane("ANCHOR_RIGHT"),
    }
end

-- Wrap the planner so a test can count how often the plan was rebuilt.
local function countBuilds(ns2)
    local builds = 0
    local real = ns2.Plan.Build
    ns2.Plan.Build = function(input)
        builds = builds + 1
        return real(input)
    end
    return function() return builds end
end

-- The index of the first pool row whose left text matches exactly, or
-- with a prefix when prefix is true. nil when no row matches.
local function findLeft(pool, wanted, prefix)
    for i = 1, #pool do
        local frame = pool[i]
        local text = type(frame) == "table" and type(frame.left) == "table" and frame.left.text or nil
        if type(text) == "string" then
            if prefix then
                if string.sub(text, 1, #wanted) == wanted then
                    return i
                end
            elseif text == wanted then
                return i
            end
        end
    end
    return nil
end

local tests = {}

-- a. Refresh draws both panes with the real rows and answers timings.
function tests.refresh_draws_both_panes(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "a full world draws")
        local left = host.left.state.pool
        assert_eq(left[1].left.text, "|cffc79c6eMehl Oc|r|cff808080 (20)|r|cff808080 (you)|r",
            "the first left row is the character row with level and you mark")
        local at = findLeft(left, "Mining")
        assert_eq(type(at) == "number", true, "a Mining row is drawn")
        local check = left[at].check
        assert_eq(type(check) == "table", true, "the Mining row carries a check box")
        assert_eq(check.checked, true, "the picked Mining row is checked")
        local right = host.right.state.pool
        local buy = findLeft(right, "5 item 2770")
        assert_eq(type(buy) == "number", true,
            "the unpriced need shows as 5 item 2770 without known names")
        assert_eq(right[buy].right.text, "no price", "the unpriced row says no price")
        assert_eq(type(host.left.child.h) == "number" and host.left.child.h >= 10, true,
            "the left child was sized to the drawn content")
        local t = ns2.PlanWindow.Timing(host)
        assert_eq(type(t.buildMs) == "number" and t.buildMs >= 0, true, "buildMs is a number")
        assert_eq(type(t.drawMs) == "number" and t.drawMs >= 0, true, "drawMs is a number")
    end)
end

-- b. The plan rebuilds only when the signature changed or the caller forced it.
function tests.rebuild_only_when_needed(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, settings, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 1, "the first refresh builds once")
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 1, "an unchanged world does not rebuild")
        ns2.PlanWindow.Invalidate(host)
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 2, "an invalidation forces one rebuild")
        settings.planLevels = 10
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 3, "a changed level count changes the signature and rebuilds")
        -- A different selected character only remakes the rows: the
        -- signature does not cover the selection on purpose.
        local g2 = F.char(db, "G2", "Mehl", "Oa")
        g2.level = 20
        g2.class = "ROGUE"
        env.selectedGuid = "G2"
        assert_eq(findLeft(host.left.state.pool, "|cfffff569Mehl Oa|r|cff808080 (20)|r") == nil, true,
            "the second character has no row yet")
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 3, "a selection change does not rebuild")
        assert_eq(type(findLeft(host.left.state.pool, "|cfffff569Mehl Oa|r|cff808080 (20)|r")) == "number",
            true, "the remade rows show the newly selected character")
    end)
end

-- c. Combat defers the whole refresh and clears again afterwards.
function tests.combat_defers_the_refresh(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        _G.InCombatLockdown = function() return true end
        assert_eq(ns2.PlanWindow.Refresh(host), "combat", "combat answers combat")
        assert_eq(host.state.waiting, true, "the refresh is marked as waiting")
        assert_eq(builds(), 0, "combat builds nothing")
        assert_eq(host.left.state.pool, nil, "the left pane stays empty")
        assert_eq(host.right.state.pool, nil, "the right pane stays empty")
        _G.InCombatLockdown = nil
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "out of combat the tab draws")
        assert_eq(host.state.waiting, false, "the waiting flag clears")
        assert_eq(builds(), 1, "the deferred refresh builds once")
    end)
end

-- d. Missing item names are requested once, then a later name arrival remakes the rows.
function tests.item_names_request_once_then_redraw(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        local requests = {}
        _G.C_Item = {
            GetItemInfo = function() return nil end,
            RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end,
        }
        ns2.PlanWindow.Refresh(host)
        ns2.PlanWindow.Refresh(host)
        assert_eq(#requests, 1, "two refreshes request item 2770 exactly once")
        assert_eq(requests[1], 2770, "the requested id is 2770")
        _G.C_Item = {
            GetItemInfo = function() return "Copper Ore" end,
            RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end,
        }
        local before = builds()
        assert_eq(ns2.PlanWindow.OnItemInfo(host), "now",
            "without a timer api the redraw happens at once")
        assert_eq(type(findLeft(host.right.state.pool, "5 Copper Ore")) == "number", true,
            "the right row now shows the real item name")
        assert_eq(builds(), before, "a name arrival never rebuilds the plan")
    end)
end

-- e. With a timer api the redraw is scheduled once and debounced.
function tests.item_names_schedule_through_the_timer(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        local queued = {}
        _G.C_Timer = { After = function(sec, fn) queued[#queued + 1] = fn end }
        ns2.PlanWindow.Refresh(host)
        assert_eq(type(findLeft(host.right.state.pool, "5 item 2770")) == "number", true,
            "without names the row shows the plain fallback")
        assert_eq(ns2.PlanWindow.OnItemInfo(host), "scheduled", "the first call schedules")
        assert_eq(ns2.PlanWindow.OnItemInfo(host), "scheduled", "the second call also answers scheduled")
        assert_eq(#queued, 1, "the two calls queue exactly one function")
        _G.C_Item = { GetItemInfo = function() return "Copper Ore" end }
        queued[1]()
        assert_eq(type(findLeft(host.right.state.pool, "5 Copper Ore")) == "number", true,
            "the queued refresh picked up the item name")
        local before = builds()
        ns2.PlanWindow.OnItemInfo(host)
        assert_eq(#queued, 2, "a later call queues again")
        assert_eq(builds(), before, "scheduled refreshes still never rebuild")
    end)
end

-- f. A pane width change redraws the cached rows without a rebuild.
function tests.redraw_follows_the_pane_width(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        ns2.PlanWindow.Refresh(host)
        assert_eq(host.left.child.w, 300, "the first draw uses the 300 wide scroll")
        host.left.scroll.width = 200
        ns2.PlanWindow.Redraw(host)
        assert_eq(host.left.child.w, 200, "the redraw follows the new pane width")
        assert_eq(builds(), 1, "a resize never rebuilds the plan")
        -- A host with no cached rows: redraw does nothing and must not throw.
        local fresh = newHost(function() return env end)
        ns2.PlanWindow.Redraw(fresh)
        assert_eq(fresh.left.child.h, nil, "a redraw without cached rows draws nothing")
    end)
end

-- g. Open shows the frame, resets each scroll once, and Close hides everything.
function tests.open_and_close(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        local host = newHost(function() return env end)
        assert_eq(ns2.PlanWindow.Open(host), "drawn", "open draws the tab")
        assert_eq(host.frame.shown, true, "open shows the frame")
        assert_eq(host.left.scroll.scrollCalls, 1, "the left scroll resets once")
        assert_eq(host.left.scroll.vscroll, 0, "the left scroll goes to the top")
        assert_eq(host.right.scroll.scrollCalls, 1, "the right scroll resets once")
        assert_eq(host.right.scroll.vscroll, 0, "the right scroll goes to the top")
        ns2.PlanWindow.Refresh(host)
        assert_eq(host.left.scroll.scrollCalls, 1, "a plain refresh does not scroll again")
        assert_eq(host.right.scroll.scrollCalls, 1, "the right pane does not scroll again either")
        ns2.PlanWindow.Close(host)
        assert_eq(host.frame.shown, false, "close hides the frame")
        for i = 1, #host.left.state.pool do
            assert_eq(host.left.state.pool[i].shown, false, "left pooled row " .. i .. " is hidden")
        end
        for i = 1, #host.right.state.pool do
            assert_eq(host.right.state.pool[i].shown, false, "right pooled row " .. i .. " is hidden")
        end
    end)
end

-- h. The hooks created with the frame toggle picks and levels.
function tests.hooks_toggle_and_levels(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, settings, env = world()
        local host = ns2.PlanWindow.Create(newFrame("Frame"), function() return env end)
        assert_eq(type(host) == "table", true, "Create builds a host table")
        assert_eq(type(host.hooks) == "table" and type(host.hooks.onToggle) == "function", true,
            "the host carries an onToggle hook")
        local builds = countBuilds(ns2)
        host.hooks.onToggle("G1", "Mining", false)
        assert_eq(type(settings.planPicks) == "table" and next(settings.planPicks) == nil, true,
            "unchecking removes the pick and stores an empty table")
        assert_eq(type(findLeft(host.right.state.pool,
            "Nothing is checked. Check a profession at the left to plan it.")) == "number", true,
            "the right pane explains the empty plan")
        assert_eq(#host.left.state.pool >= 1, true, "the left pane stays drawn")
        host.hooks.onToggle("G1", "Mining", true)
        assert_eq(#settings.planPicks == 1 and settings.planPicks[1].guid == "G1"
            and settings.planPicks[1].profession == "Mining", true,
            "checking again restores the pick")
        -- A profession without steps can never be picked.
        F.prof(db, "G1", "Cooking", 5, 75, nil)
        host.hooks.onToggle("G1", "Cooking", true)
        assert_eq(#settings.planPicks == 1 and settings.planPicks[1].profession == "Mining", true,
            "a profession without steps changes nothing")
        host.hooks.onLevels(20)
        assert_eq(settings.planLevels, 20, "a real choice is stored")
        host.hooks.onLevels(7)
        assert_eq(settings.planLevels, 20, "a number off the menu is refused")
        assert_eq(host.hooks.getLevels(), 20, "getLevels reads the saved level back")
    end)
end

-- The level choice resets each saved pick's goal to the skill now plus
-- the chosen count, reading the skills the env carries.
function tests.level_choice_resets_goals(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, settings, env = world()
        -- A saved pick with a stale goal: the skill was 10 when the
        -- goal of 30 (10 plus 20) was saved, and it has risen since.
        settings.planPicks = { { guid = "G1", profession = "Mining", goal = 30 } }
        F.prof(db, "G1", "Mining", 40, 75, nil)
        local host = ns2.PlanWindow.Create(newFrame("Frame"), function() return env end)
        host.hooks.onLevels(5)
        assert_eq(settings.planLevels, 5, "the choice is stored")
        assert_eq(#settings.planPicks == 1 and settings.planPicks[1].guid == "G1"
            and settings.planPicks[1].profession == "Mining", true,
            "the pick survives the reset")
        assert_eq(settings.planPicks[1].goal, 45,
            "the goal resets to the skill now plus the chosen count")
    end)
end

-- A skill change alone must rebuild the plan: the skill now sits in the
-- signature, so the stale model cannot survive a refresh.
function tests.skill_change_rebuilds(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, _, env = world()
        local host = newHost(function() return env end)
        local builds = countBuilds(ns2)
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 1, "the first refresh builds once")
        F.prof(db, "G1", "Mining", 11, 75, nil)
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 2, "a risen skill rebuilds the plan without an Invalidate")
        ns2.PlanWindow.Refresh(host)
        assert_eq(builds(), 2, "an unchanged second refresh does not rebuild")
    end)
end

-- i. Damaged and deleted data degrade instead of throwing.
function tests.damaged_and_deleted_data(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, settings, env = world()
        local host = newHost(function() return env end)
        -- A junk pick list falls back to the first use default.
        settings.planPicks = "junk"
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "a junk pick list still draws")
        local at = findLeft(host.left.state.pool, "Mining")
        assert_eq(type(at) == "number", true, "the default pick for the logged character draws")
        assert_eq(host.left.state.pool[at].check.checked, true, "the defaulted pick is checked")
        -- A pick for a deleted character is filtered out.
        settings.planPicks = { { guid = "GONE", profession = "Mining" } }
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "a deleted guid draws without throwing")
        -- A broken env degrades to a drawn or empty answer, never an error.
        local nilHost = newHost(function() return nil end)
        local ok, result = pcall(ns2.PlanWindow.Refresh, nilHost)
        assert_eq(ok, true, "a nil env does not throw")
        assert_eq(result == "drawn" or result == "empty", true, "a nil env answers a status string")
        local junkHost = newHost(function() return "x" end)
        ok, result = pcall(ns2.PlanWindow.Refresh, junkHost)
        assert_eq(ok, true, "a non table env does not throw")
        assert_eq(result == "drawn" or result == "empty", true,
            "a non table env answers a status string")
        assert_eq(ns2.PlanWindow.Refresh(nil), "empty", "a nil host answers empty")
    end)
end

-- j. Missing companion addons show their warnings instead of failing.
function tests.missing_addons_warn(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        -- No Market: the left pane leads with the steps warning.
        local _, _, env = world()
        _G.MehloMarket_LevelingStepsFor = nil
        local host = newHost(function() return env end)
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "without Market the tab still draws")
        assert_eq(host.left.state.pool[1].left.text,
            "Mehlo Market is not installed. It supplies the leveling steps, "
            .. "so nothing can be planned without it.",
            "the left pane leads with the Market warning")
        -- Market back, no bags: the right pane leads with the holdings warning.
        local _, _, env2 = world()
        local host2 = newHost(function() return env2 end)
        assert_eq(ns2.PlanWindow.Refresh(host2), "drawn", "with Market and no bags the tab draws")
        assert_eq(host2.right.state.pool[1].left.text,
            "Holdings are not recorded yet, because Mehlo Bags is not installed. "
            .. "The plan lists everything to buy.",
            "the right pane leads with the Bags warning")
        -- Both absent together: still just a draw, no error anywhere.
        local _, _, env3 = world()
        _G.MehloMarket_LevelingStepsFor = nil
        _G.MehloMarket_BuyPriceFor = nil
        local host3 = newHost(function() return env3 end)
        assert_eq(ns2.PlanWindow.Refresh(host3), "drawn", "both addons absent draws without error")
    end)
end

-- k. Two characters sharing a first name both get their own coloured row.
function tests.two_characters_same_first_name(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, settings, env = world()
        local g2 = F.char(db, "G2", "Mehl", "Oa")
        g2.level = 20
        g2.class = "ROGUE"
        F.prof(db, "G2", "Mining", 20, 75, nil)
        settings.planPicks = {
            { guid = "G1", profession = "Mining" },
            { guid = "G2", profession = "Mining" },
        }
        local host = newHost(function() return env end)
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "two characters draw")
        local first = findLeft(host.left.state.pool, "|cffc79c6eMehl Oc|r", true)
        local second = findLeft(host.left.state.pool, "|cfffff569Mehl Oa|r", true)
        assert_eq(type(first) == "number", true, "the warrior character row is drawn")
        assert_eq(type(second) == "number", true, "the rogue character row is drawn")
        assert_eq(first < second, true, "the first pick order character comes first")
    end)
end

-- l. A long list grows the child and the pool instead of being cut off.
function tests.long_lists_scroll(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local db, settings, env = world()
        local picks = {}
        for i = 1, 60 do
            local guid = "C" .. i
            local record = F.char(db, guid, "Mehl", "C" .. i)
            record.level = 20
            record.class = "WARRIOR"
            F.prof(db, guid, "Mining", 10, 75, nil)
            picks[i] = { guid = guid, profession = "Mining" }
        end
        settings.planPicks = picks
        local host = newHost(function() return env end)
        assert_eq(ns2.PlanWindow.Refresh(host), "drawn", "sixty characters draw")
        assert_eq(host.left.child.h > 60 * 16, true,
            "the child is taller than sixty rows of 16")
        assert_eq(#host.left.state.pool > 60, true,
            "the pool holds more frames than sixty character rows")
    end)
end

-- m. A combat hit during a toggle defers through the onDeferred callback.
function tests.onDeferred_runs_when_a_toggle_hits_combat(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        _G.InCombatLockdown = function() return true end
        local calls = 0
        local host = ns2.PlanWindow.Create(newFrame("Frame"), function() return env end,
            function() calls = calls + 1 end)
        host.hooks.onToggle("G1", "Mining", false)
        assert_eq(calls, 1, "the deferred refresh runs once when combat blocks the toggle")
    end)
end

-- n. A combat hit during the item name wait defers through onDeferred too.
function tests.onDeferred_runs_when_item_info_arrives_in_combat(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        _G.InCombatLockdown = function() return true end
        local calls = 0
        local host = ns2.PlanWindow.Create(newFrame("Frame"), function() return env end,
            function() calls = calls + 1 end)
        assert_eq(ns2.PlanWindow.OnItemInfo(host), "now",
            "without a timer api the item info path answers now")
        assert_eq(calls, 1, "the deferred refresh runs once when combat blocks the redraw")
    end)
end

-- o. A shape changing hook marks the scroll for a reset even in combat.
function tests.hook_change_sets_resetScroll(_, assert_eq)
    withGlobals(function()
        local ns2 = loadAll()
        local _, _, env = world()
        _G.InCombatLockdown = function() return true end
        local host = ns2.PlanWindow.Create(newFrame("Frame"), function() return env end)
        host.hooks.onToggle("G1", "Mining", false)
        assert_eq(host.state.resetScroll, true,
            "a toggle in combat marks the scroll for a reset")
        host.hooks.onLevels(20)
        assert_eq(host.state.resetScroll, true,
            "a level change in combat marks the scroll for a reset")
    end)
end

return tests
