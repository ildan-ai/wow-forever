local _, ns = ...
local Window = {}
ns.Window = Window

-- Mehlo Market's own small window (prices age, the tooltip checkboxes,
-- known professions).

Window.WIDTH = 340
Window.HEIGHT = 300
Window.NOTE_HEIGHT = 16
Window.TICK_SECONDS = 1

-- How long ago a price was seen, as text. nil unless both times are
-- numbers; a negative age (seen in the future) counts as 0.
function Window.AgeText(now, seen)
    if type(now) ~= "number" or type(seen) ~= "number" then
        return nil
    end
    local age = now - seen
    if age < 0 then
        age = 0
    end
    local n, unit
    if age < 60 then
        return "just now"
    elseif age < 3600 then
        n, unit = math.floor(age / 60), "minute"
    elseif age < 86400 then
        n, unit = math.floor(age / 3600), "hour"
    else
        n, unit = math.floor(age / 86400), "day"
    end
    return n .. " " .. unit .. (n == 1 and "" or "s") .. " old"
end

-- The age line for the window: how fresh the price data is. A delivered
-- snapshot's time wins; without one, the newest price's seen time stands
-- in (a cancelled or partial scan stores prices without a delivery time).
-- db may be nil or not a table: then it is treated as empty.
function Window.PriceAge(db, now, newestSeen)
    if type(db) ~= "table" then
        db = nil
    end
    if ns.Market.SnapshotLoading(db, now) then
        return "loading", false
    end
    local seen = newestSeen
    if db and type(db.replicateDelivered) == "number" then
        seen = db.replicateDelivered
    end
    local text = Window.AgeText(now, seen)
    if text then
        return text, false
    end
    return "none yet", true
end

-- Count the entries with a listed price, and the newest seen time among
-- them. Entries with only history (no listing) do not count.
function Window.CountPrices(db)
    local prices = type(db) == "table" and type(db.prices) == "table"
        and db.prices or nil
    if not prices then
        return 0, nil
    end
    local count = 0
    local newestSeen = nil
    for _, entry in pairs(prices) do
        if type(entry) == "table" and type(entry.unit) == "number" then
            count = count + 1
            if type(entry.seen) == "number"
                and (newestSeen == nil or entry.seen > newestSeen) then
                newestSeen = entry.seen
            end
        end
    end
    return count, newestSeen
end

-- Fraction of the width/height an anchor name sits at: LEFT is 0, RIGHT
-- is 1, otherwise centred; BOTTOM is 0, TOP is 1, otherwise centred.
local function anchorFraction(name, low, high)
    if string.find(name, low, 1, true) then
        return 0
    elseif string.find(name, high, 1, true) then
        return 1
    end
    return 0.5
end

-- Whether a window of that size put at place = { point, relPoint, x, y }
-- is reachable on the screen. The title bar must stay on screen so the
-- window can be dragged.
function Window.ValidPlace(place, screenW, screenH, width, height)
    if type(place) ~= "table" or type(place.point) ~= "string"
        or type(place.relPoint) ~= "string"
        or type(place.x) ~= "number" or type(place.y) ~= "number" then
        return false
    end
    if type(screenW) ~= "number" or type(screenH) ~= "number" then
        return true
    end
    local fx = anchorFraction(place.relPoint, "LEFT", "RIGHT")
        * screenW + place.x - anchorFraction(place.point, "LEFT", "RIGHT") * width
    local fy = anchorFraction(place.relPoint, "BOTTOM", "TOP")
        * screenH + place.y - anchorFraction(place.point, "BOTTOM", "TOP") * height
    local left = fx
    local bottom = fy
    local top = bottom + height
    return (math.min(left + width, screenW) - math.max(left, 0) >= 40)
        and top >= 40 and top <= screenH + 1
end

-- The database this session works on, so tests can swap it out.
local function currentDB()
    return ns.Settings.CurrentDB()
end

-- The game clock, or 0 when no clock exists in this environment.
local function now()
    if type(_G.time) == "function" then
        return _G.time()
    end
    return 0
end

-- Count the priced entries once per open, so a pass over the prices happens
-- only when the underlying data has changed.
local function counts()
    if not Window.cache then
        local count, newest = Window.CountPrices(currentDB())
        Window.cache = { count = count, newest = newest }
    end
    return Window.cache
end

-- What the window's cached counts were built from: the replicate timestamps
-- of the current database, the scan phase while a session is running, and the
-- count of price merges this session. When this string changes, the cache is
-- stale.
local function signature()
    local db = currentDB()
    local parts = {
        tostring(db.replicateDelivered),
        tostring(db.replicateRequested),
        tostring(db.replicateCancelled),
        tostring(ns.Market.revision),
    }
    if ns.Scan and ns.Scan.session then
        table.insert(parts, tostring(ns.Scan.session.phase))
    end
    return table.concat(parts, ":")
end

-- A hairline across the window at the given offset from the top.
local function divider(y)
    local texture = Window.frame:CreateTexture(nil, "ARTWORK")
    texture:SetPoint("TOPLEFT", Window.frame, "TOPLEFT", 14, y)
    texture:SetPoint("TOPRIGHT", Window.frame, "TOPRIGHT", -14, y)
    texture:SetHeight(1)
    texture:SetColorTexture(1, 1, 1, 0.15)
end

-- Build the window once, the first time it is asked to show. Nothing runs
-- while this file loads; the caller decides when the window appears. A second
-- call finds the frame already built and returns it.
function Window.Build()
    if Window.frame ~= nil then
        return Window.frame
    end
    if type(_G.CreateFrame) ~= "function" or _G.UIParent == nil
        or type(_G.UISpecialFrames) ~= "table" then
        return
    end

    local frame = _G.CreateFrame("Frame", "MehloMarketWindow", _G.UIParent, "ButtonFrameTemplate")
    if type(_G.ButtonFrameTemplate_HidePortrait) == "function" then
        _G.ButtonFrameTemplate_HidePortrait(frame)
    end
    if type(_G.ButtonFrameTemplate_HideButtonBar) == "function" then
        _G.ButtonFrameTemplate_HideButtonBar(frame)
    end
    -- The client template's inner panel sits 60 below the top; 26 is the
    -- offset the client's own inset template uses.
    if type(frame.Inset) == "table" and type(frame.Inset.SetPoint) == "function" then
        frame.Inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -26)
    end
    if type(frame.SetTitle) == "function" then
        frame:SetTitle("Mehlo Market")
    end
    frame:SetSize(Window.WIDTH, Window.HEIGHT)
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
        if (relativeTo == nil or relativeTo == _G.UIParent) and type(point) == "string" then
            currentDB().windowPoint = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)

    -- Open where the player left it, else dead center on the screen.
    local saved = currentDB().windowPoint
    if type(saved) == "table"
        and Window.ValidPlace(saved, _G.UIParent:GetWidth(), _G.UIParent:GetHeight(),
            Window.WIDTH, Window.HEIGHT) then
        frame:SetPoint(saved.point, _G.UIParent, saved.relPoint, saved.x, saved.y)
    else
        frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    end

    -- The name goes in UISpecialFrames so the Escape key closes it, and no
    -- Game Menu follows.
    frame:Hide()
    table.insert(_G.UISpecialFrames, "MehloMarketWindow")

    -- Reopening the window always shows the newest state, not a stale one.
    frame:SetScript("OnShow", function()
        Window.cache = nil
        Window.signature = signature()
        Window.elapsed = 0
        Window.Refresh()
    end)
    frame:SetScript("OnUpdate", function(_, elapsed)
        Window.elapsed = Window.elapsed + elapsed
        if Window.elapsed >= Window.TICK_SECONDS then
            Window.elapsed = 0
            Window.Tick()
        end
    end)

    -- Keep the frame handle reachable while the helpers below build widgets,
    -- because the divider helper reads this module field instead of a local.
    Window.frame = frame
    local w = {}
    Window.w = w

    w.prices = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.prices:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -36)
    w.prices:SetText("Prices")

    w.age = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    w.age:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -36)

    -- An invisible row that shows how many items have a price on hover.
    w.pricesRow = _G.CreateFrame("Frame", nil, frame)
    w.pricesRow:SetSize(320, 22)
    w.pricesRow:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -32)
    w.pricesRow:EnableMouse(true)
    w.pricesRow:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then
            return
        end
        local count = counts().count
        local n = type(_G.BreakUpLargeNumbers) == "function"
            and _G.BreakUpLargeNumbers(count) or tostring(count)
        _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        _G.GameTooltip:SetText(n .. (count == 1 and " item has a price" or " items have a price"))
        _G.GameTooltip:Show()
    end)
    w.pricesRow:SetScript("OnLeave", function()
        if _G.GameTooltip then
            _G.GameTooltip:Hide()
        end
    end)

    w.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.hint:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -58)
    w.hint:SetText("To refresh, click |cffffd100Scan prices|r at the auction house.")
    w.hint:SetTextColor(0.81, 0.78, 0.72)

    divider(-77)
    divider(-265)

    w.header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.header:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -86)
    w.header:SetText("Show on item tooltips")

    w.boxes = {}
    w.labels = {}
    for i, box in ipairs(ns.Settings.CHECKBOXES) do
        local check = _G.CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("TOPLEFT", frame, "TOPLEFT", 11, -(102 + (i - 1) * 26))
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", check, "RIGHT", 4, 0)
        label:SetText(box.window)
        -- the label is part of the click and hover area
        check:SetHitRectInsets(0, -280, 0, 0)
        check:SetScript("OnClick", function(self)
            ns.Settings.SetLine(box.key, self:GetChecked() and true or false)
        end)
        check:SetScript("OnEnter", function(self)
            if _G.GameTooltip then
                _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                _G.GameTooltip:SetText(box.window)
                _G.GameTooltip:AddLine(box.tooltip, 1, 1, 1, true)
                _G.GameTooltip:Show()
            end
        end)
        check:SetScript("OnLeave", function()
            if _G.GameTooltip then
                _G.GameTooltip:Hide()
            end
        end)
        w.boxes[i] = check
        w.labels[i] = label
    end

    w.countLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.countLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -275)
    w.countLabel:SetText("Characters with known professions")

    w.count = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.count:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -275)

    w.note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.note:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -293)
    w.note:SetTextColor(0.6, 0.6, 0.6)
    w.note:Hide()

    return Window.frame
end

-- Once a second while the window is open: forget the counts when the data
-- changed, then redraw the age line and the checkboxes.
function Window.Tick()
    if not Window.frame then
        return
    end
    local sig = signature()
    if sig ~= Window.signature then
        Window.signature = sig
        Window.cache = nil
    end
    Window.RefreshPrices()
end

-- The fast part of a refresh: the age line and the checkbox states.
function Window.RefreshPrices()
    local data = currentDB()
    local t = now()
    local newest
    -- Only then is a pass over the prices needed.
    if type(data.replicateDelivered) ~= "number"
        and not ns.Market.SnapshotLoading(data, t) then
        newest = counts().newest
    end
    local text, missing = Window.PriceAge(data, t, newest)
    Window.w.age:SetText(text)
    if missing then
        Window.w.age:SetTextColor(1, 0.5, 0.25)
    else
        Window.w.age:SetTextColor(1, 1, 1)
    end
    -- The Options page writes the same table.
    for i, box in ipairs(ns.Settings.CHECKBOXES) do
        Window.w.boxes[i]:SetChecked(data.settings[box.key] == true)
    end
end

-- The full refresh: prices plus the professions count and the note line,
-- which changes the window's height.
function Window.Refresh()
    if not Window.frame then
        return
    end
    Window.RefreshPrices()
    local ok, snapshot = pcall(ns.Keep.Snapshot, _G.MehloSkillsDB)
    if not ok then
        snapshot = nil
    end
    if type(snapshot) == "table" then
        Window.w.count:SetText(tostring(snapshot.known or 0))
    else
        Window.w.count:SetText("needs Mehlo Skills")
    end
    -- GetBuildInfo returns several values; keep only the first.
    local version = type(_G.GetBuildInfo) == "function"
        and (select(1, _G.GetBuildInfo())) or nil
    local note = ns.Settings.PanelNotes(snapshot, version)[2]
    if note then
        Window.w.note:SetText(note)
        Window.w.note:Show()
        Window.frame:SetHeight(Window.HEIGHT + Window.NOTE_HEIGHT)
    else
        Window.w.note:Hide()
        Window.frame:SetHeight(Window.HEIGHT)
    end
end

-- Show the window if it is hidden, hide it if it is showing.
function Window.Toggle()
    Window.Build()
    if not Window.frame then
        return
    end
    if Window.frame:IsShown() then
        Window.frame:Hide()
    else
        Window.frame:Show()
    end
end
