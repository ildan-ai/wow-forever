local _, ns = ...

local Bar = {}

-- Window size and its resize limits. The lowest row of the bar sits at y 304
-- ("This trip"), and a row needs about 40 pixels of room above the frame's
-- bottom border so its text never rides the border. 304 + 40 is the floor;
-- HEIGHT is set to the full 356 below that line and doubles as MIN_HEIGHT, so
-- the frame can grow taller but never shrink past the last row.
Bar.WIDTH = 330
Bar.HEIGHT = 356
Bar.MIN_WIDTH = 300
Bar.MAX_WIDTH = 600
Bar.MIN_HEIGHT = 356
Bar.MAX_HEIGHT = 520

-- What the one key does on the next press, shown as text on the bar. The
-- decision comes from the view that Keys.Evaluate publishes; the oneKeyOn flag
-- lets the caller say the player turned the addon off in Settings, and
-- poleName is the display name of the pole in the bags so the text can use
-- the real item name rather than a generic label.
function Bar.NextPress(view, oneKeyOn, poleName)
    if oneKeyOn == false then
        return "nothing (the one key is off in Settings)"
    end
    if view == nil or type(view) ~= "table" then
        return "nothing (no Fishing Pole in your bags)"
    end
    if view.action == "equip" then
        return "put on " .. (poleName or "your Fishing Pole")
    end
    if view.action == "cast" then
        return "cast Fishing"
    end
    if view.action == "loot" then
        return "loot the bobber"
    end
    if view.action == "wait" then
        return "nothing yet (the target is not the bobber)"
    end
    -- Any other action, including nil or a view that is not a table, means
    -- there is no pole to act on. When one is worn the action is genuinely
    -- "nothing"; when none is worn the player simply lacks a pole.
    if view.poleWorn ~= true then
        return "nothing (no Fishing Pole in your bags)"
    end
    return "nothing"
end

-- The grey hint line under the next press text. Always the same string,
-- but kept as a function so callers do not hardcode the message and a later
-- change has one place to update.
function Bar.NextHint()
    return "Changes as you fish: cast, then loot."
end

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

-- Two lines about the fishing pole: what is worn (or in bags) and an optional
-- note. poleName is the display name from the item cache, or nil when the
-- client has not resolved the tooltip yet. Returns the main text and a note
-- or nil.
function Bar.PoleLine(view, poleName)
    if view == nil or type(view) ~= "table" then
        return "none in bags", nil
    end
    local label = poleName or "Fishing Pole"
    if view.poleWorn == true then
        return label .. " (on)", nil
    end
    if view.poleID ~= nil then
        return label .. " (in bags)", "The fish key equips it first."
    end
    return "none in bags", nil
end

-- Two lines about the lure: where it is and whether the apply button should
-- show. Returns the main text and a boolean saying whether the button appears.
-- The button only shows when a lure is carried and the pole is worn, since a
-- lure can only be applied to a pole already in hand.
function Bar.LureLine(view)
    if view == nil or type(view) ~= "table" then
        return "none in bags", false
    end
    if view.lureOn == true then
        return "on the pole", false
    end
    if view.lureID ~= nil then
        local count = view.lureCount or 1
        return (view.lureName or "Lure") .. " x" .. count, view.poleWorn == true
    end
    return "none in bags", false
end

-- The catch count for the current trip as text. One fish reads "1 fish"
-- (singular), any other positive count reads "N fish". Non-number, negative
-- or zero counts read "0 fish".
function Bar.TripText(n)
    if type(n) ~= "number" or n < 1 then
        return "0 fish"
    end
    local count = math.floor(n)
    if count == 1 then
        return "1 fish"
    end
    return count .. " fish"
end

-- The Fishing skill rank, max and bonus points from the client skill API. The
-- client returns name, isHeader, isExpanded, rank, tempPoints, modifier, maxRank
-- in that order; the modifier counts the bonus points from pole, lure and gear.
-- Walks every skill line looking for the first non-header line named "Fishing"
-- with a numeric rank and maxRank. Both client functions are called inside a
-- pcall so a missing or broken API never throws. Returns rank, maxRank and the
-- modifier (the number or nil when it is not a number) when found, or nil, nil
-- and nil otherwise. Callers that ask for two values keep working unchanged.
function Bar.FishingSkill(api)
    if type(api) ~= "table" then
        return nil, nil, nil
    end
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

-- The total skill as text in green: the number wrapped in the client's color
-- codes. A total that is not a number shows nothing rather than a guess.
function Bar.EffectiveText(total)
    if type(total) ~= "number" then
        return ""
    end
    return "Effective |cff1eff00" .. total .. "|r"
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
-- bonus, and the lure bonus with its name and remaining minutes when known.
-- Without a numeric rank, pole or lure there is no honest breakdown, so the
-- line stays empty.
function Bar.BreakdownText(rank, pole, lure, lureName, minutes)
    if type(rank) ~= "number" or type(pole) ~= "number" or type(lure) ~= "number" then
        return ""
    end
    local text = "Skill " .. rank .. ", pole +" .. pole
    if lure == 0 then
        return text .. ", no lure"
    end
    text = text .. ", lure +" .. lure
    local note = ""
    if type(lureName) == "string" and lureName ~= "" then
        note = lureName
    end
    if type(minutes) == "number" then
        note = (note ~= "" and note .. ", " or "") .. minutes .. " min left"
    end
    if note ~= "" then
        text = text .. " (" .. note .. ")"
    end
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
    -- The effective rows share that room: the total stays one line under a
    -- wide window, while the breakdown folds when it runs long.
    w.effective:SetWidth(Bar.WrapWidth(width, 16))
    w.effective:SetWordWrap(false)
    w.breakdown:SetWidth(Bar.WrapWidth(width, 16))
    w.breakdown:SetWordWrap(true)
    w.breakdown:SetHeight(28)
    w.next:SetWidth(Bar.WrapWidth(width, 62))
    w.next:SetWordWrap(true)
    w.keyHelp:SetWidth(Bar.WrapWidth(width, 32))
    w.keyHelp:SetWordWrap(true)
    w.poleNote:SetWidth(Bar.WrapWidth(width, 32))
    w.poleNote:SetWordWrap(true)
    w.poleNote:SetHeight(24)
    -- The player name keeps its room beside the skill line, but is floored so a
    -- narrow window still shows part of a name; it stays one line.
    w.name:SetWidth(math.max(40, width - 130))
    w.name:SetWordWrap(false)
    -- The splash label reads better on one line even as the window shrinks.
    w.splashText:SetWidth(Bar.WrapWidth(width, 42))
    w.splashText:SetWordWrap(false)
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

-- Build the bar window once, the first time it is asked to show. Nothing runs
-- while this file loads; the caller decides when the window appears. A second
-- call finds the frame already built and does nothing.
function Bar.Build()
    if Bar.frame ~= nil then
        return
    end
    -- Reparenting the protected lure button is refused while lockdown holds, so
    -- build nothing in combat; the caller asks again once out of it.
    if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true then
        return
    end
    if type(_G.CreateFrame) ~= "function" or _G.UIParent == nil or type(_G.UISpecialFrames) ~= "table" then
        return
    end

    local frame = _G.CreateFrame("Frame", "MehloFishingBar", _G.UIParent, "ButtonFrameTemplate")
    optionalCall(_G.ButtonFrameTemplate_HidePortrait, frame)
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

    -- Keep the frame handle reachable while the helpers below build widgets,
    -- because the line() helper reads this module field instead of a local.
    Bar.frame = frame

    -- Widgets every refresh fills in. All of them are children of the frame.
    local w = {}
    Bar.w = w

    -- Row 36: who is playing and what their Fishing skill is. The value hangs
    -- from the frame's right edge, so it follows a wider window instead of
    -- sitting at a pixel fixed to the old 330-wide layout.
    w.name = line("GameFontHighlight", "TOPLEFT", 16, 36, nil, "LEFT")
    w.skill = line("GameFontHighlight", "TOPRIGHT", -16, 36, nil, "RIGHT")

    -- Rows 54 and 72: the effective skill total and its parts line. Layout
    -- gives each a width from the frame's current size; only these stay
    -- fixed-height here (the breakdown folds, the total stays one line).
    w.effective = line("GameFontHighlight", "TOPLEFT", 16, 54, nil, "LEFT")
    w.breakdown = line("GameFontHighlightSmall", "TOPLEFT", 16, 72, nil, "LEFT")
    w.breakdown:SetTextColor(0.6, 0.6, 0.6)

    -- Row 104: the icon for the next press, a gold-brown border behind it, and
    -- the two lines of what the one key will do next.
    local border = _G.CreateFrame("Frame", nil, frame)
    border:SetSize(40, 40)
    border:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -102)
    border.bg = border:CreateTexture(nil, "BACKGROUND")
    border.bg:SetAllPoints(border)
    border.bg:SetColorTexture(0.54, 0.48, 0.31)
    w.icon = _G.CreateFrame("Button", nil, frame)
    w.icon:SetSize(36, 36)
    w.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -104)
    w.iconTexture = w.icon:CreateTexture(nil, "ARTWORK")
    w.iconTexture:SetAllPoints(w.icon)
    w.next = line("GameFontNormal", "TOPLEFT", 62, 104, nil, "LEFT")
    -- Layout sets the wrapping width from the frame's current size; only the
    -- fixed height stays here.
    w.next:SetHeight(36)

    -- Rows 152 and 170: the fish key and its help hint.
    w.keyLabel = line("GameFontNormal", "TOPLEFT", 16, 152, nil, "LEFT")
    w.keyValue = line("GameFontHighlight", "TOPRIGHT", -16, 152, nil, "RIGHT")
    w.keyHelp = line("GameFontHighlightSmall", "TOPLEFT", 32, 170, nil, "LEFT")
    w.keyHelp:SetTextColor(0.6, 0.6, 0.6)
    -- Layout sets the wrapping width from the frame's current size; only the
    -- fixed height stays here.
    w.keyHelp:SetHeight(30)

    -- Rows 206 and 224: the pole in hand and a note about equipping it.
    w.poleLabel = line("GameFontNormal", "TOPLEFT", 16, 206, nil, "LEFT")
    w.poleValue = line("GameFontHighlight", "TOPRIGHT", -16, 206, nil, "RIGHT")
    w.poleNote = line("GameFontHighlightSmall", "TOPLEFT", 32, 224, nil, "LEFT")
    w.poleNote:SetTextColor(0.6, 0.6, 0.6)

    -- Row 250: the lure state and the secure button that applies it. The
    -- button stays hidden until Refresh decides a lure can be applied.
    w.lureLabel = line("GameFontNormal", "TOPLEFT", 16, 250, nil, "LEFT")
    w.lureValue = line("GameFontHighlight", "TOPRIGHT", -100, 250, nil, "RIGHT")
    local lureButton = ns.Core and ns.Core.lureButton
    if type(lureButton) == "table" then
        if type(lureButton.SetParent) == "function" then
            lureButton:SetParent(frame)
        end
        lureButton:SetSize(76, 18)
        -- Anchored from the frame's right edge like the other value rows, so
        -- it stays inside the window when the bar is resized.
        lureButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -248)
        if not Bar.lureStyled then
            -- Styled once: the dark red backing and the small label the
            -- template-less button would otherwise draw without.
            Bar.lureStyled = true
            lureButton.bg = lureButton:CreateTexture(nil, "BACKGROUND")
            lureButton.bg:SetAllPoints(lureButton)
            lureButton.bg:SetColorTexture(0.48, 0.06, 0.06)
            lureButton.text = lureButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            lureButton.text:SetPoint("CENTER", lureButton)
            lureButton.text:SetText("Use lure")
        end
        lureButton:Hide()
        w.lureButton = lureButton
    end

    -- Row 278: the splash setting, a check box and its own tooltip.
    w.splash = _G.CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    w.splash:SetSize(22, 22)
    w.splash:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -278)
    w.splashText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.splashText:SetPoint("LEFT", w.splash, "RIGHT", 4, 0)
    w.splashText:SetText("Louder splash while fishing")
    w.splash:SetScript("OnClick", function(self)
        if type(ns.db) == "table" then
            ns.db.settings.splash = (self:GetChecked() == true)
        end
        if ns.Keys ~= nil then
            ns.Keys.Evaluate()
        end
    end)
    w.splash:SetScript("OnEnter", function(self)
        if _G.GameTooltip ~= nil then
            _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            _G.GameTooltip:SetText("Sound effects up, music and ambient sound down. Your own levels come back when the pole comes off.")
            _G.GameTooltip:Show()
        end
    end)
    w.splash:SetScript("OnLeave", function()
        if _G.GameTooltip ~= nil then
            _G.GameTooltip:Hide()
        end
    end)

    -- Row 304: how many fish this trip caught. This is the fixed layout's
    -- lowest row; see Bar.WIDTH and Bar.HEIGHT at the top of the file for why
    -- the frame is tall enough to carry it clear of the bottom border.
    w.tripLabel = line("GameFontNormal", "TOPLEFT", 16, 304, nil, "LEFT")
    w.tripValue = line("GameFontHighlight", "TOPRIGHT", -16, 304, nil, "RIGHT")

    -- The drag grip in the corner. It drives StartSizing so the player can grab
    -- one small button instead of hunting the frame edge; on release the new
    -- size is saved. While lockdown holds, sizing would move the protected lure
    -- button anchored to this frame, which the client forbids, so the grip
    -- stays dead until combat ends.
    local grip = _G.CreateFrame("Button", "MehloFishingBarGrip", frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 6)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function()
        if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true then
            return
        end
        frame:StartSizing("BOTTOMRIGHT", true)
    end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        Bar.SaveSize()
    end)

    -- Widths are measured against the frame once every widget exists.
    Bar.Layout()

    return frame
end

-- Fill every widget from the newest view. Nothing happens without a built,
-- visible frame and a saved database, so the bar never writes before the
-- player opened it. The lure button only moves out of combat, since a protected
-- frame may not be reparented while lockdown holds it.
function Bar.Refresh()
    local frame = Bar.frame
    if frame == nil or ns.db == nil then
        return
    end
    if type(frame.IsShown) == "function" and frame:IsShown() ~= true then
        return
    end

    local w = Bar.w
    local view = (ns.Keys ~= nil and ns.Keys.GetView()) or {}
    local env = ns.Core and ns.Core.env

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
    local rank, maxRank, modifier = Bar.FishingSkill({ GetNumSkillLines = _G.GetNumSkillLines, GetSkillLineInfo = _G.GetSkillLineInfo })
    w.skill:SetText(Bar.SkillText(rank, maxRank))

    -- The effective total in green, and underneath it the one-line breakdown
    -- of base rank, pole and lure. The parts only show when they add up to
    -- the reported total, so a wrong entry hides the breakdown instead of
    -- printing a bad guess; an unknown enchant id is likewise left out rather
    -- than guessed. Only the pole actually worn counts toward the total.
    local wornPole = view.poleWorn == true and view.poleID or nil
    local lureID = nil
    local ms = nil
    if env ~= nil and type(env.lureInfo) == "function" then
        local enchantID, timeLeft = env.lureInfo()
        ms = timeLeft
        if enchantID ~= nil then
            local mapped = ns.Data.LURE_BY_ENCHANT[enchantID]
            lureID = type(mapped) == "number" and mapped or -1
        end
    end
    local total, pole, lure = ns.Data.EffectiveSkill(rank, modifier, wornPole, lureID)
    w.effective:SetText(Bar.EffectiveText(total))
    local breakdownText = ""
    if pole ~= nil then
        local lureName = nil
        if lure > 0 and env ~= nil and type(env.itemName) == "function" then
            lureName = env.itemName(lureID)
        end
        breakdownText = Bar.BreakdownText(rank, pole, lure, lureName, Bar.MinutesLeft(ms))
    end
    w.breakdown:SetText(breakdownText)

    -- The real pole name when the item cache knows it, else nothing.
    local poleName = nil
    if env ~= nil and type(env.itemName) == "function" and view.poleID ~= nil then
        poleName = env.itemName(view.poleID)
    end

    -- What the one key does next, plus the grey hint beneath it.
    local text = Bar.NextPress(view, ns.db.settings.oneKey ~= false, poleName)
    w.next:SetText("|cffffd100Next press:|r " .. text .. "\n|cff9a9a9a" .. Bar.NextHint() .. "|r")

    -- The icon matching the next press: the pole's own icon, the fishing icon
    -- for the cast step, the fish icon for loot, a question mark otherwise.
    local path = "Interface\\Icons\\INV_Misc_QuestionMark"
    if view.action == "equip" and view.poleID ~= nil then
        path = nil
        if _G.C_Item ~= nil and type(_G.C_Item.GetItemIconByID) == "function" then
            path = _G.C_Item.GetItemIconByID(view.poleID)
        elseif type(_G.GetItemIcon) == "function" then
            path = _G.GetItemIcon(view.poleID)
        end
        if path == nil then
            path = "Interface\\Icons\\Trade_Fishing"
        end
    elseif view.action == "cast" then
        path = "Interface\\Icons\\Trade_Fishing"
    elseif view.action == "loot" then
        path = "Interface\\Icons\\INV_Misc_Fish_02"
    end
    w.iconTexture:SetTexture(path)

    -- The fish key line: bound names joined, or "not set" flagged red with the
    -- help text shown under it.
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
    w.keyLabel:SetText("Fish key")
    if isSet then
        w.keyValue:SetText(keyValue)
    else
        w.keyValue:SetText("|cffff5a4f" .. keyValue .. "|r")
    end
    w.keyHelp:SetText(isSet and "" or Bar.KEY_HELP)

    -- The pole line and its optional note.
    local poleText, poleNote = Bar.PoleLine(view, poleName)
    w.poleLabel:SetText("Pole")
    w.poleValue:SetText(poleText)
    w.poleNote:SetText(poleNote or "")

    -- The lure line. The secure button only changes parents out of combat; in
    -- combat it is left exactly as it is and the next refresh fixes it.
    w.lureLabel:SetText("Lure")
    local lureText, showButton = Bar.LureLine(view)
    w.lureValue:SetText(lureText)
    if w.lureButton ~= nil then
        local inCombat = (_G.InCombatLockdown ~= nil and type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true)
        if not inCombat then
            if showButton then
                w.lureButton:Show()
            else
                w.lureButton:Hide()
            end
        end
    end

    -- The splash check mirrors the setting, which defaults to on.
    if type(w.splash.SetChecked) == "function" then
        w.splash:SetChecked(ns.db.settings.splash ~= false)
    end

    -- This trip's catch count.
    w.tripLabel:SetText("This trip")
    w.tripValue:SetText(Bar.TripText(view.trip))
end

-- Open the bar: build it once, then show and fill it.
function Bar.Show()
    Bar.Build()
    if Bar.frame ~= nil then
        Bar.frame:Show()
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