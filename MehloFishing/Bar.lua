local _, ns = ...

local Bar = {}

-- Window size and its resize limits. The header ends near y 182, or lower
-- while the lure list is open or the plan stop rows show, and the minimum
-- height keeps at least five fish rows on the Lifetime tab with the plan
-- stop rows and the key hint shown.
Bar.WIDTH = 360
Bar.HEIGHT = 572
Bar.MIN_WIDTH = 340
Bar.MAX_WIDTH = 640
Bar.MIN_HEIGHT = 556
Bar.MAX_HEIGHT = 760
Bar.TICK_SECONDS = 15

-- While the world is loading, a hide is the game's own close, not the
-- player's.
Bar.loading = true
Bar.closedByPlayer = false

-- Vertical stack under the lure row. PLAN_TOP is where the key hint hangs
-- with the lure list closed, and where the plan stop block starts when no
-- hint shows. A shown hint moves the block down HINT_HEIGHT; the tabs and
-- body move down by the hint height plus PLAN_HEIGHT for whichever of the two shows.
Bar.PLAN_TOP = 182
Bar.HINT_HEIGHT = 18
Bar.PLAN_HEIGHT = 42

-- The list of keys bound to the fish key action, joined for display. keyTexts
-- is a list of strings from the binding query. When the list is empty or is
-- not a table the key has not been set yet and the caller shows "not set".
-- Returns the joined text and true when a binding exists, or "not set" and
-- false when it does not.
function Bar.KeyLine(keyTexts)
    if type(keyTexts) ~= "table" or #keyTexts == 0 then
        return "not set", false
    end
    return table.concat(keyTexts, ", "), true
end

-- Help text shown next to the key line, pointing the player at the right
-- place in the game UI. Kept as a constant on the module so both the bar and
-- any tooltip or help panel can read the same string.
Bar.KEY_HELP = "Set it in Key Bindings under Mehlo Fishing. Pick a key you use for nothing else."

-- The Fishing skill rank, max and bonus points. The C_SkillInfo table API wins
-- when present; GetSkillLineInfo(i) there returns one table with name, isHeader,
-- rank, modifier, maxRank. The legacy multi-return global shape is the fallback.
-- Both sources try every line inside pcall. Returns rank, maxRank, modifier-or-nil.
function Bar.FishingSkill(api)
    if type(api) ~= "table" then
        return nil, nil, nil
    end

    -- 1. C_SkillInfo table API.
    local csi = api.C_SkillInfo
    if type(csi) == "table" and type(csi.GetNumSkillLines) == "function"
        and type(csi.GetSkillLineInfo) == "function" then
        local ok, numLines = pcall(csi.GetNumSkillLines)
        if ok and type(numLines) == "number" then
            for index = 1, numLines do
                local lineOk, info = pcall(csi.GetSkillLineInfo, index)
                if lineOk and type(info) == "table"
                    and info.name == "Fishing" and info.isHeader ~= true
                    and type(info.rank) == "number" and type(info.maxRank) == "number" then
                    return info.rank, info.maxRank, type(info.modifier) == "number" and info.modifier or nil
                end
            end
        end
    end

    -- 2. Legacy global shape (multi-return GetSkillLineInfo).
    if type(api.GetNumSkillLines) ~= "function" then
        return nil, nil, nil
    end
    if type(api.GetSkillLineInfo) ~= "function" then
        return nil, nil, nil
    end
    local ok, numLines = pcall(api.GetNumSkillLines)
    if not ok or type(numLines) ~= "number" then
        return nil, nil, nil
    end
    for index = 1, numLines do
        local lineOk, name, isHeader, _, rank, _, modifier, maxRank = pcall(api.GetSkillLineInfo, index)
        if lineOk then
            if name == "Fishing" and not isHeader then
                if type(rank) == "number" and type(maxRank) == "number" then
                    return rank, maxRank, type(modifier) == "number" and modifier or nil
                end
            end
        end
    end
    return nil, nil, nil
end

-- The total skill as colored text: the number wrapped in the client's green
-- color codes with no label, since "Effective" now has its own row. A total
-- that is not a number shows nothing rather than a guess.
function Bar.EffectiveText(total)
    if type(total) ~= "number" then
        return ""
    end
    return "|cff1eff00" .. total .. "|r"
end

-- Whole minutes left on the enchant, rounded up and floored at one, since any
-- time still running deserves at least one visible minute. Nil when ms is not a
-- number or below zero, so callers can treat a missing timer separately.
function Bar.MinutesLeft(ms)
    if type(ms) ~= "number" or ms < 0 then
        return nil
    end
    return math.max(1, math.ceil(ms / 60000))
end

-- One line breaking the effective skill into its parts: the base rank, the pole
-- bonus, and the lure bonus. The line itself is grey; only a bonus above zero
-- is colored green. Without a numeric rank, pole or lure there is no honest
-- breakdown, so the line stays empty. The lure name and minutes live in the
-- lure row, not here.
function Bar.BreakdownText(rank, pole, lure)
    if type(rank) ~= "number" or type(pole) ~= "number" or type(lure) ~= "number" then
        return ""
    end
    local function bonus(n)
        if n > 0 then
            return "|cff1eff00+" .. n .. "|r"
        end
        return "+" .. n
    end
    local text = "Skill " .. rank .. ", pole " .. bonus(pole)
    if lure == 0 then
        return text .. ", no lure"
    end
    text = text .. ", lure " .. bonus(lure)
    return text
end

-- The Fishing skill as a display string: "Fishing rank/max" when both numbers
-- are present, or an empty string when either is missing. An unknown skill
-- shows nothing rather than a guess.
function Bar.SkillText(rank, maxRank)
    if type(rank) == "number" and type(maxRank) == "number" then
        return "Fishing " .. rank .. "/" .. maxRank
    end
    return ""
end

-- A placement record for saving window position. Returns a table with the four
-- fields when point and relPoint are strings and x and y are numbers, or nil
-- when any piece is missing or the wrong type. Used by the frame code to
-- persist and restore the bar position.
function Bar.PlacementRecord(point, relPoint, x, y)
    if type(point) ~= "string" or type(relPoint) ~= "string" then
        return nil
    end
    if type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    return { point = point, relPoint = relPoint, x = x, y = y }
end

-- Run a template helper only when the client really has one, so the same code
-- loads under plain Lua with fake frames where ButtonFrameTemplate_HidePortrait
-- and friends are missing.
local function optionalCall(fn, ...)
    if type(fn) == "function" then
        return fn(...)
    end
    return nil
end

-- The anchor every line of the bar hangs from. frame is the one the text hangs
-- from, so SetPoint can receive the five values this returns directly. Left-
-- aligned rows (any point other than "TOPRIGHT") keep their offsets measured
-- from the frame's LEFT edge and y counting downward: the relative point is the
-- frame's TOPLEFT whatever the caller's point is. Right-aligned rows ("TOPRIGHT")
-- measure x from the frame's RIGHT edge instead, so callers pass a value <= 0;
-- without that, a line at x = -16 would anchor its own right edge 16 pixels off
-- the frame. Returns the relative point as well so the row knows which edge it
-- hangs from.
function Bar.Anchor(frame, point, x, y)
    if point == "TOPRIGHT" then
        return "TOPRIGHT", frame, "TOPRIGHT", x, -y
    end
    return point, frame, "TOPLEFT", x, -y
end

-- Clamp a window size into the resize limits and round it to whole pixels.
-- Each argument that is not a number, or is NaN or infinite, falls back to its
-- default (Bar.WIDTH / Bar.HEIGHT); every result then lands in [MIN, MAX] for
-- its axis. Rounding uses math.floor(v + 0.5), so halves round up. Returns the
-- width and the height. Used by the resizable frame before SetSize.
function Bar.ClampSize(width, height)
    if type(width) ~= "number" or width ~= width or width == math.huge or width == -math.huge then
        width = Bar.WIDTH
    end
    if type(height) ~= "number" or height ~= height or height == math.huge or height == -math.huge then
        height = Bar.HEIGHT
    end
    if width < Bar.MIN_WIDTH then
        width = Bar.MIN_WIDTH
    elseif width > Bar.MAX_WIDTH then
        width = Bar.MAX_WIDTH
    end
    if height < Bar.MIN_HEIGHT then
        height = Bar.MIN_HEIGHT
    elseif height > Bar.MAX_HEIGHT then
        height = Bar.MAX_HEIGHT
    end
    return math.floor(width + 0.5), math.floor(height + 0.5)
end

-- The width a text row may use inside the frame: everything left of the right
-- margin (16 pixels). A non-number frameWidth gives the floor of 40 pixels, so
-- callers never multiply by a bad measurement.
function Bar.WrapWidth(frameWidth, left)
    if type(frameWidth) ~= "number" then
        return 40
    end
    return math.max(40, frameWidth - left - 16)
end

-- One fixed row of the bar: a FontString parented to the frame at a set point,
-- anchored from the TOPLEFT of the frame with offsets counted downward as the
-- picture lays out the rows. Every label on the bar comes through here so no
-- line repeats the parenting boilerplate.
local function line(font, point, x, y, width, justify)
    -- The global MehloFishingBar name is the frame itself, so anchor to this
    -- module's field; reading _G.MehloFishingBar.frame would be nil.
    local text = Bar.frame:CreateFontString(nil, "OVERLAY", font)
    -- Bar.Anchor keeps the relative point TOPLEFT for every row, so the x
    -- offsets in the layout below are all measured from the left edge.
    text:SetPoint(Bar.Anchor(Bar.frame, point, x, y))
    if width then
        text:SetWidth(width)
    end
    text:SetJustifyH(justify)
    -- Every row stays one line and is cut off when it runs past its width, so
    -- a bad width never reflows the whole layout; rows that should wrap turn
    -- this back on in Layout.
    text:SetWordWrap(false)
    return text
end

-- Size the three plan rows for a frame width. The label row takes a fixed 66
-- pixels beside the name, or everything up to the button strip (122 pixels
-- from the right edge) when the whole text shows with no split name; the name
-- row gets what is left between the label and the button, and the detail line
-- wraps under them all. Called from Layout on every resize and from Refresh
-- once PlanStop.Apply has answered whether the text splits. Does nothing
-- before Build made a frame and its widgets.
function Bar.SizePlan(width)
    if Bar.w == nil or Bar.w.planStop == nil or Bar.w.planName == nil then
        return
    end
    if type(width) ~= "number" then
        width = Bar.WIDTH
    end
    if Bar.planWhole == true then
        Bar.w.planStop:SetWidth(math.max(40, width - 122))
    else
        Bar.w.planStop:SetWidth(66)
    end
    Bar.w.planName:SetWidth(math.max(40, width - 190))
    Bar.w.planDetail:SetWidth(Bar.WrapWidth(width, 32))
    Bar.w.planStop:SetWordWrap(false)
    Bar.w.planName:SetWordWrap(false)
    Bar.w.planDetail:SetWordWrap(false)
end

-- Re-measure every row against the frame's current width. Called whenever the
-- frame changes size (the OnSizeChanged script) so wrapped rows grow with the
-- window instead of leaving text clipped at the old width. Does nothing until
-- Build has made a frame and its widgets, because there is nothing to reflow
-- before that point. The right column is anchored from the frame's right edge
-- (see Bar.Anchor), so it follows the resize on its own; only these widths are
-- measured here.
function Bar.Layout()
    if Bar.frame == nil or Bar.w == nil then
        return
    end
    local w = Bar.w
    -- A measurement that is not a number would make every width below nonsense,
    -- so fall back to the shipped width in that case.
    local width = Bar.frame:GetWidth()
    if type(width) ~= "number" then
        width = Bar.WIDTH
    end
    -- Rows that may wrap get room up to the 16-pixel right margin after their
    -- left offset, and stay wrapping so long notes fold onto more lines.
    w.breakdown:SetWidth(Bar.WrapWidth(width, 16))
    w.breakdown:SetWordWrap(true)
    w.breakdown:SetHeight(28)
    -- The text sits at the top of its box, clear of the divider under the header.
    w.breakdown:SetJustifyV("TOP")
    -- The player name keeps its room beside the skill line, but is floored so a
    -- narrow window still shows part of a name; it stays one line.
    w.name:SetWidth(math.max(40, width - 130))
    w.name:SetWordWrap(false)
    w.keyHint:SetWidth(Bar.WrapWidth(width, 16))
    w.keyHint:SetWordWrap(true)
    Bar.SizePlan(width)
    if ns.Rows ~= nil and type(ns.Rows.Fit) == "function" then ns.Rows.Fit() end
    -- A resized window changes how many body lines fit.
    if ns.Tabs ~= nil and type(ns.Tabs.Refresh) == "function" and Bar.frame:IsShown() == true then
        ns.Tabs.Refresh()
    end
end

-- Remember the window size so reopening the bar restores it. Clamped through
-- ClampSize first, so a broken measurement never persists an unusable size.
-- Skipped without a built frame or a database, since there is neither a size
-- to read nor somewhere to save one.
function Bar.SaveSize()
    if Bar.frame ~= nil and type(ns.db) == "table" then
        local width, height = Bar.ClampSize(Bar.frame:GetWidth(), Bar.frame:GetHeight())
        ns.db.windowSize = { width = width, height = height }
    end
end

-- Place the key hint under the lure row, further down while the lure list is
-- open (Tabs.extra is the list height). Does nothing before Build.
function Bar.PlaceKeyHint()
    if Bar.frame == nil or Bar.w == nil or Bar.w.keyHint == nil then
        return
    end
    local extra = ns.Tabs ~= nil and type(ns.Tabs.extra) == "number" and ns.Tabs.extra or 0
    Bar.w.keyHint:ClearAllPoints()
    Bar.w.keyHint:SetPoint(Bar.Anchor(Bar.frame, "TOPLEFT", 16, Bar.PLAN_TOP + extra))
end

-- Place the plan stop block under everything that reads above it: the icon
-- rows, the key hint when one shows, and the open lure list (Tabs.extra). The
-- label hangs from the left column at the same top y, the name right-aligned
-- beside the button off the right edge, and the detail line indented below.
-- Then the tab strip and body follow the block's height through
-- Tabs.SetPlanOffset, so the tabs move down only while the hint or the rows show. Does
-- nothing before Build made the frame and its widgets; never touches a secure
-- button.
function Bar.PlacePlan()
    if Bar.frame == nil or Bar.w == nil or Bar.w.planStop == nil then
        return
    end
    local extra = ns.Tabs ~= nil and type(ns.Tabs.extra) == "number" and ns.Tabs.extra or 0
    local top = Bar.PLAN_TOP + extra + ((Bar.hintShown == true) and Bar.HINT_HEIGHT or 0)
    Bar.w.planButton:ClearAllPoints()
    Bar.w.planButton:SetPoint("TOPRIGHT", Bar.frame, "TOPRIGHT", -16, -top)
    Bar.w.planStop:ClearAllPoints()
    Bar.w.planStop:SetPoint(Bar.Anchor(Bar.frame, "TOPLEFT", 16, top + 5))
    Bar.w.planName:ClearAllPoints()
    Bar.w.planName:SetPoint(Bar.Anchor(Bar.frame, "TOPRIGHT", -106, top + 5))
    Bar.w.planDetail:ClearAllPoints()
    Bar.w.planDetail:SetPoint(Bar.Anchor(Bar.frame, "TOPLEFT", 32, top + 26))
    if ns.Tabs ~= nil and type(ns.Tabs.SetPlanOffset) == "function" then
        local below = ((Bar.hintShown == true) and Bar.HINT_HEIGHT or 0) + ((Bar.planShown == true) and Bar.PLAN_HEIGHT or 0)
        ns.Tabs.SetPlanOffset(below)
    end
end

-- The minutes text in the lure row goes stale as the enchant runs down, so a
-- ticker repaints the window every TICK_SECONDS, but only while it is open and
-- a lure is on. No per-frame OnUpdate.
function Bar.StartTicker()
    if Bar.ticker ~= nil then
        return
    end
    local timer = _G.C_Timer
    if type(timer) ~= "table" or type(timer.NewTicker) ~= "function" then
        return
    end
    Bar.ticker = timer.NewTicker(Bar.TICK_SECONDS, function()
        Bar.Refresh()
    end)
end

function Bar.StopTicker()
    local ticker = Bar.ticker
    Bar.ticker = nil
    if type(ticker) == "table" and type(ticker.Cancel) == "function" then
        ticker:Cancel()
    end
end

-- The lure list changed height: the key hint and the body rows both hang from
-- the tabs offset, so move the hint and redraw the body now rather than at the
-- next unrelated refresh.
function Bar.OnRowsHeightChange()
    Bar.PlaceKeyHint()
    Bar.PlacePlan()
    if ns.Tabs ~= nil and type(ns.Tabs.Refresh) == "function" then
        ns.Tabs.Refresh()
    end
end

-- Build the bar window once, the first time it is asked to show. Nothing runs
-- while this file loads; the caller decides when the window appears. A second
-- call finds the frame already built and does nothing.
function Bar.Build()
    if Bar.frame ~= nil then
        return
    end
    if type(_G.CreateFrame) ~= "function" or _G.UIParent == nil or type(_G.UISpecialFrames) ~= "table" then
        return
    end

    local frame = _G.CreateFrame("Frame", "MehloFishingBar", _G.UIParent, "ButtonFrameTemplate")
    optionalCall(_G.ButtonFrameTemplate_HidePortrait, frame)
    -- The client template's inner panel starts 60 below the top, which splits
    -- the header rows across two backgrounds; 26 is the offset the client's
    -- own inset template uses. Only the top-left point moves.
    if type(frame.Inset) == "table" and type(frame.Inset.SetPoint) == "function" then
        frame.Inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -26)
    end
    if type(frame.SetTitle) == "function" then
        frame:SetTitle("Mehlo Fishing")
    end
    -- Open at the size the player left it, clamped into the resize limits so a
    -- corrupt save never opens an unusable window; ClampSize falls back to the
    -- shipped size when no measurement is there.
    local savedSize = type(ns.db) == "table" and ns.db.windowSize or nil
    if type(savedSize) ~= "table" then
        savedSize = {}
    end
    frame:SetSize(Bar.ClampSize(savedSize.width, savedSize.height))
    frame:SetResizable(true)
    -- Newer clients take one call with all four bounds; older ones expose two
    -- setters instead. Whichever exists gets the same numbers.
    if type(frame.SetResizeBounds) == "function" then
        frame:SetResizeBounds(Bar.MIN_WIDTH, Bar.MIN_HEIGHT, Bar.MAX_WIDTH, Bar.MAX_HEIGHT)
    else
        if type(frame.SetMinResize) == "function" then
            frame:SetMinResize(Bar.MIN_WIDTH, Bar.MIN_HEIGHT)
        end
        if type(frame.SetMaxResize) == "function" then
            frame:SetMaxResize(Bar.MAX_WIDTH, Bar.MAX_HEIGHT)
        end
    end
    -- Every resize reflows the rows, since their widths depend on the frame.
    frame:SetScript("OnSizeChanged", function()
        Bar.Layout()
    end)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:SetToplevel(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local point, relativeTo, relPoint, x, y = frame:GetPoint(1)
        if (relativeTo == nil or relativeTo == _G.UIParent) and type(ns.db) == "table" then
            ns.db.windowPoint = Bar.PlacementRecord(point, relPoint, x, y)
        end
    end)

    -- Open where the player left it, else dead center on the screen.
    local saved = type(ns.db) == "table" and ns.db.windowPoint or nil
    if type(saved) == "table" then
        frame:SetPoint(saved.point, _G.UIParent, saved.relPoint, saved.x, saved.y)
    else
        frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    end

    -- The name goes in UISpecialFrames so the Escape key closes the bar.
    frame:Hide()
    table.insert(_G.UISpecialFrames, "MehloFishingBar")

    -- Reopening the bar always shows the newest state, not a stale one.
    frame:SetScript("OnShow", function()
        Bar.Refresh()
    end)

    -- A hidden window must not keep a timer or an open list, and the tabs
    -- offset must return to 0 so the body does not stay pushed down.
    frame:SetScript("OnHide", function()
        Bar.StopTicker()
        if ns.Rows ~= nil and type(ns.Rows.CloseList) == "function" then
            ns.Rows.CloseList()
        end
        -- The whole interface hiding also fires OnHide while the bar itself
        -- stays shown, so only a hide with the frame no longer shown counts
        -- as a close the player chose.
        if (not Bar.loading) and frame:IsShown() ~= true then
            Bar.closedByPlayer = true
        end
    end)

    -- Keep the frame handle reachable while the helpers below build widgets,
    -- because the line() helper reads this module field instead of a local.
    Bar.frame = frame

    -- Widgets every refresh fills in. All of them are children of the frame.
    local w = {}
    Bar.w = w

    -- What the rows currently show, so PlacePlan can stack under the key hint
    -- and the tabs can follow the plan block. Refresh keeps both up to date,
    -- and whether the guide text shows whole rather than split.
    Bar.hintShown = false
    Bar.planShown = false
    Bar.planWhole = false

    -- Row 36: who is playing and what their Fishing skill is. The value hangs
    -- from the frame's right edge, so it follows a wider window instead of
    -- sitting at a pixel fixed to the old 330-wide layout.
    w.name = line("GameFontHighlight", "TOPLEFT", 16, 36, nil, "LEFT")
    w.skill = line("GameFontHighlight", "TOPRIGHT", -16, 36, nil, "RIGHT")

    -- Rows 54 and 72: the effective skill label and value, then its parts line.
    -- Layout gives the parts line a width from the frame's current size; it
    -- folds but the total stays one line.
    w.effectiveLabel = line("GameFontNormal", "TOPLEFT", 16, 54, nil, "LEFT")
    w.effectiveValue = line("GameFontHighlight", "TOPRIGHT", -16, 54, nil, "RIGHT")
    w.breakdown = line("GameFontHighlightSmall", "TOPLEFT", 16, 72, nil, "LEFT")
    w.breakdown:SetTextColor(0.6, 0.6, 0.6)

    -- Rows 90 to 176: the divider, the pole and lure icon rows and their secure buttons
    -- live in the Rows module, which paints them from the Pick model.
    if ns.Rows ~= nil and type(ns.Rows.Build) == "function" then
        ns.Rows.Build(frame)
        -- The open lure list pushes the key hint down, so Rows asks the bar to
        -- place it again whenever the list opens or closes.
        ns.Rows.onHeightChange = Bar.OnRowsHeightChange
    end

    -- Red hint shown only when no fish key is bound.
    w.keyHint = line("GameFontHighlightSmall", "TOPLEFT", 16, Bar.PLAN_TOP, nil, "LEFT")
    w.keyHint:SetHeight(14)
    Bar.PlaceKeyHint()

    -- Plan stop rows from the Skills fish plan, with a link into it. The
    -- rows start empty (hidden) below the icon block; PlacePlan hangs them at
    -- their current spot. One row: the label left, the name right-aligned
    -- beside the button, and the detail indented under both.
    w.planStop = line("GameFontNormal", "TOPLEFT", 16, Bar.PLAN_TOP + 5, nil, "LEFT")
    w.planStop:SetHeight(14)
    w.planName = line("GameFontHighlight", "TOPRIGHT", -106, Bar.PLAN_TOP + 5, nil, "RIGHT")
    w.planName:SetHeight(14)
    w.planDetail = line("GameFontHighlightSmall", "TOPLEFT", 32, Bar.PLAN_TOP + 26, nil, "LEFT")
    w.planDetail:SetHeight(14)
    w.planDetail:SetTextColor(0.6, 0.6, 0.6)
    w.planButton = _G.CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    w.planButton:SetSize(84, 22)
    w.planButton:SetText("Open plan")
    w.planButton:SetScript("OnClick", function()
        if ns.PlanStop ~= nil then
            ns.PlanStop.Open()
        end
    end)
    w.planButton:Hide()
    Bar.PlacePlan()

    -- The drag grip in the corner. It drives StartSizing so the player can grab
    -- one small button instead of hunting the frame edge; on release the new
    -- size is saved. Sizing works in a fight now, since the window itself is
    -- never protected.
    local grip = _G.CreateFrame("Button", "MehloFishingBarGrip", frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 6)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function()
        frame:StartSizing("BOTTOMRIGHT", true)
    end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        Bar.SaveSize()
    end)

    -- The tab strip and body belong to the window, so they are built once with it.
    if ns.Tabs ~= nil and type(ns.Tabs.BuildTabs) == "function" then
        ns.Tabs.BuildTabs(frame)
    end

    -- Widths are measured against the frame once every widget exists.
    Bar.Layout()

    return frame
end

-- In a fight Keys does not re-evaluate, so the worn pole in the view is stale after a weapon swap.
function Bar.CombatView(view, env)
    if env == nil or type(env.equippedID) ~= "function" then return view end
    local copy = {}
    for key, value in pairs(view) do copy[key] = value end
    local equipped = env.equippedID()
    local worn = equipped ~= nil and ns.Data.POLES[equipped] == true
    copy.poleWorn = worn
    if worn then copy.poleID = equipped
    else copy.poleID = type(env.bagCounts) == "function" and ns.Data.FindPole(env.bagCounts() or {}) or nil end
    return copy
end

-- Fill every widget from the newest view. Nothing happens without a built,
-- visible frame and a saved database, so the bar never writes before the
-- player opened it.
function Bar.Refresh(fighting)
    local frame = Bar.frame
    if frame == nil or ns.db == nil then
        return
    end
    if type(frame.IsShown) == "function" and frame:IsShown() ~= true then
        -- A hidden window must not keep the minutes ticker running.
        Bar.StopTicker()
        return
    end

    local w = Bar.w
    local view = (ns.Keys ~= nil and ns.Keys.GetView()) or {}
    local env = ns.Core and ns.Core.env

    -- The event that starts a fight arrives before lockdown, so the caller says so.
    local inCombat = fighting == true or (type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true)
    if inCombat then view = Bar.CombatView(view, env) end

    -- Name painted in the class color, level dimmed after it.
    local guid = (_G.UnitGUID ~= nil and _G.UnitGUID("player")) or nil
    local record = type(guid) == "string" and type(ns.db.characters) == "table" and ns.db.characters[guid] or nil
    local name = ns.Data.DisplayName(record)
    local class, level = nil, nil
    if record ~= nil then
        class = record.class
        level = record.level
    end
    -- GetClassColor throws on a nil class, so only look the color up when the
    -- record gave a real token; otherwise the name stays uncolored.
    local classColor
    if type(class) == "string" and _G.C_ClassColor ~= nil and type(_G.C_ClassColor.GetClassColor) == "function" then
        classColor = _G.C_ClassColor.GetClassColor(class) or nil
    end
    if classColor ~= nil and type(classColor.WrapTextInColorCode) == "function" then
        name = classColor:WrapTextInColorCode(name)
    end
    if type(level) == "number" then
        name = name .. " |cff9a9a9a(" .. level .. ")|r"
    end
    w.name:SetText(name)

    -- Skill rank straight from the client skill API, plus its modifier so the
    -- effective total below can be cross-checked against the parts.
    local rank, maxRank, modifier = Bar.FishingSkill({
        C_SkillInfo = _G.C_SkillInfo,
        GetNumSkillLines = _G.GetNumSkillLines,
        GetSkillLineInfo = _G.GetSkillLineInfo,
    })
    w.skill:SetText(Bar.SkillText(rank, maxRank))

    -- The effective total in green, and underneath it the one-line breakdown
    -- of base rank, pole and lure. The parts only show when they add up to
    -- the reported total, so a wrong entry hides the breakdown instead of
    -- printing a bad guess; an unknown enchant id is likewise left out rather
    -- than guessed. Only the pole actually worn counts toward the total.
    local wornPole = view.poleWorn == true and view.poleID or nil
    local lureID = nil
    local ms = nil
    local lureOn = false
    if env ~= nil and type(env.lureInfo) == "function" then
        local enchantID, timeLeft = env.lureInfo()
        ms = timeLeft
        lureOn = enchantID ~= nil
        if enchantID ~= nil then
            local mapped = ns.Data.LURE_BY_ENCHANT[enchantID]
            lureID = type(mapped) == "number" and mapped or -1
        end
    end
    -- The minutes text only goes stale while a lure is on, so the ticker runs
    -- only then; without a lure there is nothing to count down.
    if lureOn then
        Bar.StartTicker()
    else
        Bar.StopTicker()
    end
    local total, pole, lure = ns.Data.EffectiveSkill(rank, modifier, wornPole, lureID)
    w.effectiveLabel:SetText("Effective")
    w.effectiveValue:SetText(Bar.EffectiveText(total))
    -- With no pole worn there are no parts to add, so the line says so when
    -- the total is the bare rank.
    local breakdownText = ""
    if pole ~= nil then
        breakdownText = Bar.BreakdownText(rank, pole, lure)
    elseif view.poleWorn == false and total ~= nil and total == rank then
        breakdownText = "Skill " .. rank .. ", no pole, no lure"
    end
    w.breakdown:SetText(breakdownText)

    local names = {}
    if env ~= nil and type(env.fishKeys) == "function" then
        for _, key in ipairs(env.fishKeys()) do
            if type(_G.GetBindingText) == "function" then
                names[#names + 1] = _G.GetBindingText(key)
            else
                names[#names + 1] = key
            end
        end
    end
    local keyValue, isSet = Bar.KeyLine(names)
    w.keyHint:SetText(isSet and "" or ("|cffff5a4f" .. keyValue .. ". " .. Bar.KEY_HELP .. "|r"))
    Bar.hintShown = not isSet
    if ns.PlanStop ~= nil and w.planStop ~= nil then
        local shown, whole = ns.PlanStop.Apply(w)
        Bar.planShown = (shown == true)
        Bar.planWhole = (whole == true)
        Bar.SizePlan(Bar.frame:GetWidth())
    end

    -- The pole and lure rows: one pure model, then one paint.
    if ns.Rows ~= nil and type(ns.Rows.Model) == "function" and type(ns.Rows.Paint) == "function" then
        local model = ns.Rows.Model(view, env, Bar.MinutesLeft(ms), inCombat)
        ns.Rows.Paint(model, inCombat, view.carried)
        Bar.PlaceKeyHint()
    end
    -- The plan block follows whatever it stacks under, and the tabs move with
    -- it; both run on every refresh, not only when the rows painted above.
    Bar.PlacePlan()

    -- The body follows the same refresh as the rows above it.
    if ns.Tabs ~= nil and type(ns.Tabs.Refresh) == "function" then
        ns.Tabs.Refresh()
    end

end

-- Open the bar: build it once, then show and fill it.
function Bar.Show(tab)
    Bar.Build()
    if Bar.frame ~= nil then
        if tab ~= nil and ns.Tabs ~= nil and type(ns.Tabs.SelectTab) == "function" then
            ns.Tabs.SelectTab(tab)
        end
        Bar.frame:Show()
        Bar.closedByPlayer = false
        Bar.Refresh()
    end
end

-- Close the bar when it exists.
function Bar.Hide()
    if Bar.frame ~= nil then
        Bar.frame:Hide()
    end
end

-- Flip between shown and hidden.
function Bar.Toggle()
    if Bar.IsShown() then
        Bar.Hide()
    else
        Bar.Show()
    end
end

-- Whether the bar is built and open.
function Bar.IsShown()
    return Bar.frame ~= nil and Bar.frame:IsShown() == true
end

ns.Bar = Bar