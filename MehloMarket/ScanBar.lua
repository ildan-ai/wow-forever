local _, ns = ...

local Scan = ns.Scan

local ScanBar = {}
ns.ScanBar = ScanBar

-- The bar frame and its children, created once on the first Show call.
local bar

-- Compute the y offset for the bar below the auction house tabs.
-- frameBottom is AuctionHouseFrame:GetBottom(), tabBottom is
-- AuctionHouseFrameBuyTab:GetBottom(). When both are numbers the
-- result places the bar's top just below the tab bottom; otherwise
-- a fixed offset that works when the tab frame is absent.
function ScanBar.TopOffset(frameBottom, tabBottom)
    if type(frameBottom) == "number" and type(tabBottom) == "number" then
        return -2 - (frameBottom - tabBottom)
    end
    return -32
end

-- Return a value in 0..1 that sweeps from 0 to 1 and back over a
-- period of about 2 seconds, for an indeterminate progress bar.
function ScanBar.BusyValue(elapsedSeconds)
    local t = elapsedSeconds % 2
    if t <= 1 then
        return t
    end
    return 2 - t
end

-- Width of the row beside the tabs: from the last tab's right edge (plus
-- the 4 unit gap) to the frame's right edge. One anchor and a width keep
-- the row level with the tab; a second anchor on the frame's right side
-- would pull it toward the frame's vertical middle. 400 when either edge
-- is unknown.
function ScanBar.RowWidth(frameRight, tabRight)
    if type(frameRight) == "number" and type(tabRight) == "number" then
        local width = frameRight - tabRight - 4
        if width > 0 then
            return width
        end
    end
    return 400
end

-- Return the last visible tab button in the auction house frame.
-- Used to anchor the scan bar row next to the tab row.
function ScanBar.LastTab(frame)
    if type(frame.Tabs) == "table" and #frame.Tabs > 0 then
        return frame.Tabs[#frame.Tabs]
    end
    if _G.AuctionHouseFrameAuctionsTab then
        return _G.AuctionHouseFrameAuctionsTab
    end
    return nil
end

-- Draw one view onto the four widgets. Kept free of globals so it can
-- be driven without a client. The waiting state uses BusyValue for an
-- indeterminate look instead of the fixed zero progress.
-- Takes an optional third argument clock: a fractional seconds value
-- used instead of view.elapsed when view.state is "waiting" and clock
-- is a number. That lets the caller supply a sub-second clock so the
-- busy bar sweeps smoothly every frame instead of jumping.
-- Scanning disables the button and shows the cancel widget.
function ScanBar.Draw(widgets, view, clock)
    widgets.text:SetText(view.text)
    widgets.bar:SetMinMaxValues(0, 1)
    if view.state == "waiting" then
        local elapsed = type(clock) == "number" and clock or view.elapsed
        widgets.bar:SetValue(ScanBar.BusyValue(elapsed))
    else
        widgets.bar:SetValue(view.progress)
    end

    local scanning = view.state == "waiting" or view.state == "reading"
    widgets.button:SetText("Scan prices")
    if view.buttonEnabled and not scanning then
        widgets.button:Enable()
    else
        widgets.button:Disable()
    end

    if scanning then
        widgets.cancel:Show()
    else
        widgets.cancel:Hide()
    end
end

-- Show the scan bar. Does nothing when AuctionHouseFrame is missing.
-- On the first call, builds the bar and its children parented to the
-- auction house frame. When a tab button exists the row sits beside
-- the tabs; otherwise it falls back below the frame.
function ScanBar.Show()
    if not _G.AuctionHouseFrame then
        return
    end
    if not bar then
        bar = CreateFrame("Frame", "MehloMarketScanBar", _G.AuctionHouseFrame)

        local lastTab = ScanBar.LastTab(_G.AuctionHouseFrame)

        if lastTab then
            -- Beside the tab row: the tab's height, its top edge, and a
            -- width that reaches the frame's right edge.
            bar:SetHeight(lastTab:GetHeight())
            bar:SetPoint("TOPLEFT", lastTab, "TOPRIGHT", 4, 0)
            bar:SetWidth(ScanBar.RowWidth(_G.AuctionHouseFrame:GetRight(), lastTab:GetRight()))
        else
            -- Fallback: below the frame.
            bar:SetHeight(26)
            local offset = -2
            if _G.AuctionHouseFrameBuyTab then
                local frameBottom = _G.AuctionHouseFrame:GetBottom()
                local tabBottom = _G.AuctionHouseFrameBuyTab:GetBottom()
                offset = ScanBar.TopOffset(frameBottom, tabBottom)
            end
            bar:SetPoint("TOPLEFT", _G.AuctionHouseFrame, "BOTTOMLEFT", 0, offset)
            bar:SetPoint("TOPRIGHT", _G.AuctionHouseFrame, "BOTTOMRIGHT", 0, offset)
        end

        local tabHeight = lastTab and lastTab:GetHeight() or 0
        local buttonHeight = tabHeight > 0 and (tabHeight - 4) or 22

        -- Cancel button (rightmost), hidden by default
        local cancel = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
        cancel:SetSize(20, 20)
        cancel:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
        cancel:SetScript("OnClick", function()
            Scan.Click()
        end)
        cancel:Hide()

        -- Progress bar
        local statusBar = CreateFrame("StatusBar", nil, bar)
        statusBar:SetSize(120, 8)
        statusBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        statusBar:SetMinMaxValues(0, 1)
        -- One anchor: RIGHT against the cancel button centres it vertically.
        statusBar:SetPoint("RIGHT", cancel, "LEFT", -4, 0)

        -- Status text, no word wrap (clips when too long)
        local text = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetJustifyH("LEFT")

        -- Scan prices button (leftmost)
        local button = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        button:SetWidth(110)
        button:SetHeight(buttonHeight)
        button:SetPoint("LEFT", bar, "LEFT", 0, 0)
        button:SetScript("OnClick", function()
            Scan.Click()
        end)

        -- Text anchors depend on button and statusBar, so set after both exist
        text:SetPoint("LEFT", button, "RIGHT", 6, 0)
        text:SetPoint("RIGHT", statusBar, "LEFT", -6, 0)

        bar:SetScript("OnUpdate", function()
            local view = Scan.Tick()
            -- Pass _G.GetTime() (fractional frame clock) as the third
            -- argument so the busy bar sweeps smoothly while waiting.
            local clock = type(_G.GetTime) == "function" and _G.GetTime() or nil
            ScanBar.Draw({ text = text, bar = statusBar, button = button, cancel = cancel }, view, clock)
        end)
    end
    bar:Show()
end