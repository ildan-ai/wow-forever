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

-- Draw one view onto three widgets. Kept free of globals so it can be
-- driven without a client. The waiting state uses BusyValue for an
-- indeterminate look instead of the fixed zero progress.
function ScanBar.Draw(widgets, view)
    widgets.text:SetText(view.text)
    widgets.bar:SetMinMaxValues(0, 1)
    if view.state == "waiting" then
        widgets.bar:SetValue(ScanBar.BusyValue(view.elapsed))
    else
        widgets.bar:SetValue(view.progress)
    end
    widgets.button:SetText(view.buttonText)
    if view.buttonEnabled then
        widgets.button:Enable()
    else
        widgets.button:Disable()
    end
end

-- Show the scan bar. Does nothing when AuctionHouseFrame is missing.
-- On the first call, builds the bar and its children parented to the
-- auction house frame, just outside its bottom edge, below the tabs
-- when AuctionHouseFrameBuyTab exists.
function ScanBar.Show()
    if not _G.AuctionHouseFrame then
        return
    end
    if not bar then
        bar = CreateFrame("Frame", "MehloMarketScanBar", _G.AuctionHouseFrame)
        bar:SetHeight(26)

        -- Place the bar below the auction house tabs. When the buy tab
        -- exists, compute the offset from the tab bottom; otherwise use
        -- the original -2 from Blizzard's bottom edge.
        local offset = -2
        if _G.AuctionHouseFrameBuyTab then
            local frameBottom = _G.AuctionHouseFrame:GetBottom()
            local tabBottom = _G.AuctionHouseFrameBuyTab:GetBottom()
            offset = ScanBar.TopOffset(frameBottom, tabBottom)
        end
        bar:SetPoint("TOPLEFT", _G.AuctionHouseFrame, "BOTTOMLEFT", 0, offset)
        bar:SetPoint("TOPRIGHT", _G.AuctionHouseFrame, "BOTTOMRIGHT", 0, offset)

        local text = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetWidth(260)
        text:SetJustifyH("LEFT")
        text:SetPoint("LEFT", bar, "LEFT", 4, 0)

        local statusBar = CreateFrame("StatusBar", nil, bar)
        statusBar:SetHeight(12)
        statusBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        statusBar:SetMinMaxValues(0, 1)
        statusBar:SetPoint("LEFT", text, "RIGHT", 4, 0)
        statusBar:SetPoint("RIGHT", bar, "RIGHT", -120, 0)

        local button = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        button:SetWidth(110)
        button:SetHeight(22)
        button:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
        button:SetScript("OnClick", function()
            Scan.Click()
        end)

        bar:SetScript("OnUpdate", function()
            local view = Scan.Tick()
            ScanBar.Draw({ text = text, bar = statusBar, button = button }, view)
        end)
    end
    bar:Show()
end