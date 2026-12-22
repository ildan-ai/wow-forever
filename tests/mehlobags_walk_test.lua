-- Walk tests for MehloBags: the Shift-click path on the bag bar covers
-- (BlizzardBags.lua), the money frames' detachment from the game's
-- SmallMoneyFrameTemplate (UI.lua), and the mail events (Scan.lua). The
-- tests are expected to fail until the behaviour they pin exists.
local ns = ...
local tests = {}

-- BG1: BlizzardBags.lua ---------------------------------------------------

-- Fake UIParent marker table the parked anchor is relative to.
local UIPARENT = { name = "UIParent" }

-- Fake frame standing in for a Blizzard bag frame. Point handling is
-- recorded as a list of { point, relativeTo, relativePoint, x, y }.
-- Show, Hide, SetParent and SetScript error: if the addon ever calls
-- them on a Blizzard bag frame, every test using these fakes fails.
local function makeFakeFrame(shown, points)
    local frame = {
        shown = shown,
        points = points or {},
    }
    function frame:IsShown() return self.shown end
    function frame:GetNumPoints() return #self.points end
    function frame:GetPoint(index)
        local point = self.points[index]
        return point[1], point[2], point[3], point[4], point[5]
    end
    function frame:ClearAllPoints() self.points = {} end
    function frame:SetPoint(point, relativeTo, relativePoint, x, y)
        -- A real frame adds one point; only ClearAllPoints empties the list.
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x, y }
    end
    function frame:Show() error("Show called on a Blizzard bag frame") end
    function frame:Hide() error("Hide called on a Blizzard bag frame") end
    function frame:SetParent() error("SetParent called on a Blizzard bag frame") end
    function frame:SetScript() error("SetScript called on a Blizzard bag frame") end
    return frame
end

local PARKED = { "TOPLEFT", UIPARENT, "TOPRIGHT", 100, 0 }

local function samePoints(actual, expected, assert_eq, message)
    assert_eq(#actual, #expected, message .. ": point count")
    for index = 1, #expected do
        for field = 1, 5 do
            assert_eq(actual[index][field], expected[index][field],
                message .. ": point " .. index .. " field " .. field)
        end
    end
end

-- Fake frame standing in for a bag bar button under a cover. IsMouseOver
-- reads the test's over flag, so a test can say where the mouse is.
local function makeFakeBagButton()
    local button = { level = 10, over = nil }
    function button:GetFrameLevel() return self.level end
    function button:IsMouseOver() return self.over == true end
    return button
end

-- Fake cover frame the addon builds over a bag bar button.
local function makeFakeCover()
    local cover = {
        shown = nil,
        allPointsOn = nil,
        frameLevel = nil,
        clicks = nil,
        mouseMotion = nil,
        scripts = {},
    }
    function cover:SetAllPoints(other) cover.allPointsOn = other end
    function cover:SetFrameLevel(level) cover.frameLevel = level end
    function cover:RegisterForClicks(...) cover.clicks = { ... } end
    function cover:SetMouseMotionEnabled(value) cover.mouseMotion = value end
    function cover:SetScript(script, fn) cover.scripts[script] = fn end
    function cover:SetShown(value) cover.shown = value end
    return cover
end

-- Load BlizzardBags.lua into a fresh table with the fakes and globals it
-- touches installed, and restore every saved global afterwards. frames
-- maps the frame names the file looks up to fake frames; barButtons maps
-- the bag bar button names to fake buttons. Returns the fresh ns, the
-- hooked post-hook under its name, the covers the file built and the
-- recorded CreateFrame calls.
local function loadBags(frames, barButtons)
    -- The frame names the file parks, as a fixed list: nil values cannot
    -- be recovered from a table used as a map, so restore walks the list.
    local parkedNames = { "ContainerFrameCombinedBags", "ContainerFrame1",
                          "ContainerFrame2", "ContainerFrame3",
                          "ContainerFrame4", "ContainerFrame5",
                          "ContainerFrame6", "ContainerFrame7",
                          "MainMenuBarBackpackButton", "CharacterBag0Slot",
                          "CharacterBag1Slot", "CharacterBag2Slot",
                          "CharacterBag3Slot", "CharacterReagentBag0Slot",
                          "KeyRingButton" }
    local saved = {
        create = _G.CreateFrame,
        uiparent = _G.UIParent,
        hook = _G.hooksecurefunc,
        anchors = _G.UpdateContainerFrameAnchors,
        combat = _G.InCombatLockdown,
        shift = _G.IsShiftKeyDown,
        cursor = _G.GetCursorInfo,
        parkedValues = {},
    }
    for _, name in ipairs(parkedNames) do
        saved.parkedValues[name] = _G[name]
    end
    local restore = function()
        _G.CreateFrame = saved.create
        _G.UIParent = saved.uiparent
        _G.hooksecurefunc = saved.hook
        _G.UpdateContainerFrameAnchors = saved.anchors
        _G.InCombatLockdown = saved.combat
        _G.IsShiftKeyDown = saved.shift
        _G.GetCursorInfo = saved.cursor
        for _, name in ipairs(parkedNames) do
            _G[name] = saved.parkedValues[name]
        end
    end
    _G.UIParent = UIPARENT
    _G.InCombatLockdown = function() return false end
    _G.IsShiftKeyDown = function() return false end
    _G.GetCursorInfo = function() return nil end
    for name, frame in pairs(frames or {}) do
        _G[name] = frame
    end
    for name, button in pairs(barButtons or {}) do
        _G[name] = button
    end
    local hooks = {}
    _G.hooksecurefunc = function(name, fn)
        hooks[#hooks + 1] = { name = name, fn = fn }
    end
    _G.UpdateContainerFrameAnchors = function() end
    local createCalls = {}
    local covers = {}
    local eventFrame
    _G.CreateFrame = function(kind, name, parent)
        -- The event frame the file builds at load is not a cover: only
        -- Button creations are recorded, anything else gets a fake event
        -- frame that records its registrations and scripts.
        if kind ~= "Button" then
            eventFrame = { events = {}, scripts = {} }
            function eventFrame:RegisterEvent(event)
                eventFrame.events[#eventFrame.events + 1] = event
            end
            function eventFrame:SetScript(script, fn)
                eventFrame.scripts[script] = fn
            end
            return eventFrame
        end
        createCalls[#createCalls + 1] = { kind = kind, name = name, parent = parent }
        local cover = makeFakeCover()
        covers[#covers + 1] = cover
        return cover
    end
    local mine = {
        db = { settings = { replaceBags = true } },
        Secure = { Available = function() return true end },
    }
    local toggleCalls = 0
    mine.UI = { Toggle = function() toggleCalls = toggleCalls + 1 end }
    local chunk = loadfile("MehloBags/BlizzardBags.lua")
    assert(chunk, "cannot load MehloBags/BlizzardBags.lua")
    chunk("MehloBags", mine)
    mine.toggleCalls = function() return toggleCalls end
    mine.createCalls = function() return createCalls end
    mine.covers = covers
    mine.eventFrame = eventFrame
    mine.hooks = hooks
    mine.restore = restore
    return mine
end

-- Fake buttons for the backpack and the first bag slot; the other bar
-- button names stay missing, so the covers count only the present ones.
-- The table is returned so a test can set the over flag on the buttons.
local function fakeBarButtons()
    return {
        MainMenuBarBackpackButton = makeFakeBagButton(),
        CharacterBag0Slot = makeFakeBagButton(),
    }
end

-- At a vendor, mailbox, bank or auction house the bags are parked off
-- screen and still open. The player Shift-left-clicks a bag bar button
-- (MODIFIER_STATE_CHANGED fired, then the click): the click must not
-- reach Blizzard's button, because that would close the already open
-- parked bags. The cover stays shown, and the click itself unparks the
-- real points instead of toggling the Mehlo window.
function tests.ParkedShownBagsKeepCoversOnShiftAndClickUnparks(ns, assert_eq)
    local real = { { "TOPLEFT", UIPARENT, "TOPLEFT", 3, 4 } }
    local frame = makeFakeFrame(true, real)
    local mine = loadBags({ ContainerFrame1 = frame }, fakeBarButtons())
    _G.IsShiftKeyDown = function() return true end
    mine.BlizzardBags.Park("merchant")
    samePoints(frame.points, { PARKED }, assert_eq, "the shown frame is parked")
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, true,
        "with parked shown bags, Shift must keep the covers up")
    mine.covers[1].scripts.OnClick()
    samePoints(frame.points, real, assert_eq, "the click restores the real points")
    assert_eq(mine.BlizzardBags.ParkedFor(), nil, "the click clears the park")
    assert_eq(mine.toggleCalls(), 0, "the click does not toggle the Mehlo window")
    mine.restore()
end

-- Parked but the bags are closed: the Shift click must reach Blizzard's
-- button, so the covers hide. When Blizzard then opens the bags and
-- re-places them (the hooked UpdateContainerFrameAnchors post-hook), the
-- fresh points must survive: the mouse is over a bar button, so this
-- opening is the player's own and the park is released.
function tests.ParkedClosedBagsHideCoversOnShiftAndOpenUnparks(ns, assert_eq)
    local fresh = { { "CENTER", UIPARENT, "CENTER", 0, 0 } }
    local frame = makeFakeFrame(false, { { "TOPLEFT", UIPARENT, "TOPLEFT", 1, 2 } })
    local buttons = fakeBarButtons()
    local mine = loadBags({ ContainerFrame2 = frame }, buttons)
    _G.IsShiftKeyDown = function() return true end
    mine.BlizzardBags.Park("merchant")
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, false,
        "with the bags closed, Shift must free Blizzard's button")
    -- The player's Shift click lands on Blizzard's button and the bags
    -- open with fresh points; the mouse is over the bar buttons.
    buttons.MainMenuBarBackpackButton.over = true
    buttons.CharacterBag0Slot.over = true
    frame.shown = true
    frame.points = fresh
    mine.hooks[1].fn()
    samePoints(frame.points, fresh, assert_eq,
        "the post-hook must not park the just opened bags")
    assert_eq(mine.BlizzardBags.ParkedFor(), nil,
        "the shift click on the bar released the park")
    mine.restore()
end

-- Parked, Shift down, but the mouse is not over any bar button: the
-- post-hook keeps parking the frame Blizzard just re-placed.
function tests.PostHookParksAgainWhenTheMouseIsOffTheBar(ns, assert_eq)
    local frame = makeFakeFrame(true, { { "TOPLEFT", UIPARENT, "TOPLEFT", 5, 6 } })
    local mine = loadBags({ ContainerFrame3 = frame }, fakeBarButtons())
    _G.IsShiftKeyDown = function() return true end
    mine.BlizzardBags.Park("merchant")
    samePoints(frame.points, { PARKED }, assert_eq, "the frame is parked")
    -- No over flag is set on any bar button: the mouse is elsewhere.
    mine.hooks[1].fn()
    samePoints(frame.points, { PARKED }, assert_eq, "the frame is parked again")
    mine.restore()
end

-- Unchanged behaviour: without a park, Shift frees Blizzard's button;
-- parked without Shift, the covers show and a click toggles Mehlo Bags.
function tests.ShiftAndParkCoverBehaviourWithoutTheClickPath(ns, assert_eq)
    local buttons = fakeBarButtons()
    local mine = loadBags(nil, buttons)
    _G.IsShiftKeyDown = function() return true end
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, false,
        "not parked, held Shift still frees the button")
    -- Parked, no Shift: the covers show and the click toggles.
    _G.IsShiftKeyDown = function() return false end
    mine.BlizzardBags.Park("merchant")
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, true,
        "parked without Shift, the cover shows")
    mine.covers[1].scripts.OnClick()
    assert_eq(mine.toggleCalls(), 1, "the click toggles Mehlo Bags")
    mine.restore()
end

-- BG2: UI.lua money frames ------------------------------------------------

-- A fake money frame the way the game's SmallMoneyFrameTemplate leaves
-- it: two events registered, an OnShow script that repaints with the
-- logged in character's money, and three coin buttons that open the
-- pick-up-money popup on click (mouse enabled).
local function makeMoneyFake(name)
    local fake = {
        name = name,
        events = { PLAYER_MONEY = true, TRIAL_STATUS_UPDATE = true },
        scripts = { OnShow = function() end },
    }
    function fake:UnregisterAllEvents()
        self.events = {}
    end
    function fake:UnregisterEvent(event)
        self.events[event] = nil
    end
    function fake:SetScript(script, fn)
        -- nil removes the script, like a real frame.
        if fn == nil then
            self.scripts[script] = nil
        else
            self.scripts[script] = fn
        end
    end
    -- The window anchors both money frames right after creating them.
    function fake:ClearAllPoints() end
    function fake:SetPoint() end
    for _, coinName in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
        local coin = { mouse = true }
        function coin:EnableMouse(value) coin.mouse = value == true end
        fake[coinName] = coin
    end
    return fake
end

-- Permissive self-returning fake for every other created frame: any
-- unknown field or method is the fake itself, so chains like
-- frame.Inset:SetPoint() work.
local genericFake
genericFake = setmetatable({}, {
    __index = function() return genericFake end,
    __call = function() return genericFake end,
})

-- After the window is built, both money frames must have shed everything
-- the game template does on their behalf: no registered events, no OnShow
-- repaint, and no clickable coin buttons.
function tests.MoneyFramesShedTheTemplateBehaviour(ns, assert_eq)
    local names = { "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList",
        "SLASH_MEHLOBAGS1", "BINDING_HEADER_MEHLOBAGS",
        "BINDING_NAME_MEHLOBAGS_TOGGLE", "MehloBags_Toggle",
        "MehloBags_OnCompartmentClick", "MehloBagsFrame", "MehloBagsDB",
        "ButtonFrameTemplate_ShowPortrait", "SearchBoxTemplate_OnTextChanged" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    local created = {}
    local moneyFakes = {}
    _G.CreateFrame = function(_, name, _, template)
        if template == "SmallMoneyFrameTemplate" then
            local fake = makeMoneyFake(name)
            moneyFakes[name] = fake
            created[#created + 1] = name
            return fake
        end
        return genericFake
    end
    _G.UIParent = {}
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    local ok, err = pcall(function()
        local fresh = {}
        local dataChunk = loadfile("MehloBags/Data.lua")
        assert(dataChunk, "cannot load MehloBags/Data.lua")
        dataChunk("MehloBags", fresh)
        local uiChunk = loadfile("MehloBags/UI.lua")
        assert(uiChunk, "cannot load MehloBags/UI.lua")
        uiChunk("MehloBags", fresh)
        assert(type(fresh.UI) == "table", "UI.lua did not define ns.UI")
        fresh.db = fresh.Data.EnsureDB(nil)
        -- Toggle builds the window on the first call.
        fresh.UI.Toggle()
    end)
    -- Restore every global, even if the build errored.
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err)
    end
    assert_eq(#created, 2, "both money frames were really created")
    local money = moneyFakes["MehloBagsFrameMoney"]
    local account = moneyFakes["MehloBagsFrameAccountMoney"]
    assert_eq(money ~= nil, true, "MehloBagsFrameMoney was created")
    assert_eq(account ~= nil, true, "MehloBagsFrameAccountMoney was created")
    for _, fake in ipairs({ money, account }) do
        assert_eq(next(fake.events), nil, fake.name .. ": no registered events")
        assert_eq(fake.scripts.OnShow, nil, fake.name .. ": no OnShow script")
        for _, coinName in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
            assert_eq(fake[coinName].mouse, false,
                fake.name .. "." .. coinName .. ": mouse disabled")
        end
    end
end

-- BG3: Scan.lua mail events ----------------------------------------------

-- Firing the scanner's OnEvent with MAIL_SHOW must not read or save the
-- inbox; MAIL_INBOX_UPDATE must read it. GetInboxNumItems calls are
-- counted, because that read is the inbox's doorway.
function tests.MailShowSkipsTheInboxAndInboxUpdateReadsIt(ns, assert_eq)
    local names = { "UnitGUID", "UnitName", "UnitClass", "UnitLevel",
        "UnitRace", "GetRealZoneText", "GetMoney", "time",
        "GetInboxNumItems", "GetInboxItem", "GetInboxItemLink",
        "C_Timer", "C_Container", "MehloBagsDB" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    local savedDb = ns.db
    local savedUI = ns.UI
    ns.UI = nil
    local inboxCalls = 0
    _G.UnitGUID = function() return "guid-walk-test" end
    _G.UnitName = function() return "Mehl", "Oa" end
    _G.UnitClass = function() return "Rogue", "ROGUE" end
    _G.UnitLevel = function() return 70 end
    _G.UnitRace = function() return "Scourge", "SCOURGE" end
    _G.GetRealZoneText = function() return "Dalaran" end
    _G.GetMoney = function() return 0 end
    _G.time = function() return 500 end
    _G.GetInboxNumItems = function()
        inboxCalls = inboxCalls + 1
        return 0
    end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end
    ns.db = ns.Data.EnsureDB(nil)
    local ok, err = pcall(function()
        assert_eq(type(ns.scanWiring), "table", "the runner wired the scanner")
        assert_eq(type(ns.scanWiring.scripts.OnEvent), "function",
            "the scanner has an OnEvent handler")
        ns.scanWiring.scripts.OnEvent(nil, "MAIL_SHOW")
        assert_eq(inboxCalls, 0, "MAIL_SHOW reads no inbox")
        ns.scanWiring.scripts.OnEvent(nil, "MAIL_INBOX_UPDATE")
        assert_eq(inboxCalls >= 1, true, "MAIL_INBOX_UPDATE reads the inbox")
    end)
    ns.db = savedDb
    ns.UI = savedUI
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err)
    end
end

return tests
