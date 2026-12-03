local _, ns = ...

local Scan = ns.Scan

local ScanBar = {}
ns.ScanBar = ScanBar

-- The bar frame and its children, created once on the first Show call.
local bar

-- Draw a view onto the widgets. Only calls the methods the fake in the
-- scanbar test provides: SetText, SetMinMaxValues, SetValue, SetText,
-- Enable, Disable. Kept pure so the test does not need globals.
function ScanBar.Draw(widgets, view)
    widgets.text:SetText(view.text)
    widgets.bar:SetMinMaxValues(0, 1)
    widgets.bar:SetValue(view.progress)
    widgets.button:SetText(view.buttonText)
    if view.buttonEnabled then
        widgets.button:Enable()
    else
        widgets.button:Disable()
    end
end

-- Show the scan bar. Does nothing when AuctionHouseFrame is missing.
-- On the first call, builds the bar and its children parented to the
-- auction house frame, just outside its bottom edge.
function ScanBar.Show()
    if not _G.AuctionHouseFrame then
        return
    end
    if not bar then
        bar = CreateFrame("Frame", "MehloMarketScanBar", _G.AuctionHouseFrame)
        bar:SetHeight(26)
        bar:SetPoint("TOPLEFT", _G.AuctionHouseFrame, "BOTTOMLEFT", 0, -2)
        bar:SetPoint("TOPRIGHT", _G.AuctionHouseFrame, "BOTTOMRIGHT", 0, -2)

        local text = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetPoint("LEFT", bar, "LEFT", 4, 0)

        local statusBar = CreateFrame("StatusBar", nil, bar)
        statusBar:SetHeight(12)
        statusBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        statusBar:SetMinMaxValues(0, 1)
        statusBar:SetPoint("LEFT", text, "RIGHT", 4, 0)
        statusBar:SetPoint("RIGHT", bar, "RIGHT", -120, 0)
        statusBar:SetPoint("CENTER", bar, "CENTER", 0, 0)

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