local _, ns = ...

local PlanView = {}

ns.PlanView = PlanView

-- Reads a frame or fontstring method behind a pcall and keeps the answer
-- only when it is a number, so a stub or a damaged frame cannot poison
-- the layout arithmetic with a string or a thrown error.
local function measure(fs, method, default)
    local ok, value = pcall(function()
        return fs[method](fs)
    end)
    if ok and type(value) == "number" then
        return value
    end
    return default
end

-- Font object and text colour for each row style. Applied to all three
-- font strings every draw so a reused frame never keeps a stale look.
local STYLE_FONT = {
    heading = "GameFontNormal",
    note = "GameFontHighlight",
    warn = "GameFontHighlight",
    dim = "GameFontHighlight",
    bad = "GameFontHighlight",
}

local STYLE_COLOR = {
    note = { 0.6, 0.6, 0.6 },
    warn = { 1, 0.72, 0.3 },
    dim = { 0.6, 0.6, 0.6 },
    bad = { 1, 0.25, 0.25 },
    heading = { 1, 0.82, 0 },
}

-- Builds one pooled row frame: rule texture, three font strings and the
-- hover scripts, all armed once so reuse never rewires them. Everything
-- the client offers is read at call time so tests run without the game.
local function newRow(pane)
    local frame = _G.CreateFrame("Button", nil, pane.child)
    frame.rule = frame:CreateTexture(nil, "ARTWORK")
    frame.rule:SetColorTexture(1, 1, 1, 0.15)
    frame.rule:SetHeight(1)
    frame.rule:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, 0)
    frame.rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, 0)
    frame.rule:Hide()
    frame.left = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.mid = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.right = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame:SetScript("OnEnter", function(self)
        PlanView.ShowRowTip(self)
    end)
    frame:SetScript("OnLeave", function()
        if type(_G.GameTooltip) == "table" then
            _G.GameTooltip:Hide()
        end
    end)
    return frame
end

-- The check box is made lazily, the first time a row carries a check, so
-- plain rows never pay for a widget they will not use. The click routes
-- through the pane callback with the row's own check data.
local function ensureCheck(pane, frame)
    if type(frame.check) == "table" then
        return frame.check
    end
    local check = _G.CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetScript("OnClick", function(self)
        local cb = pane.onToggle
        local d = frame.rowData
        if type(cb) == "function" and d and d.check then
            cb(d.check.guid, d.check.profession, self:GetChecked() == true)
        end
    end)
    frame.check = check
    return check
end

-- Hides one of the three text slots, always clearing the text first so
-- a hidden string can never leak stale text into a later measurement.
local function hideSlot(fs)
    fs:SetText("")
    fs:Hide()
end

-- Applies the row style's font object and colour to every text slot so
-- a recycled frame never shows the previous row's look.
local function styleTexts(frame, style)
    local font = STYLE_FONT[style] or "GameFontHighlight"
    local color = STYLE_COLOR[style]
    for _, fs in ipairs({ frame.left, frame.mid, frame.right }) do
        fs:SetFontObject(font)
        if color then
            fs:SetTextColor(color[1], color[2], color[3])
        else
            fs:SetTextColor(1, 1, 1)
        end
    end
end

-- Draws the left slot of a plain row and answers its height: notes and
-- warns always wrap, anything else wraps only when it would overflow.
-- The wrap case answers the measured height instead of a fixed line.
local function drawPlainLeft(frame, row, xLeft, avail, topOff, leftWidth)
    local left = frame.left
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", xLeft, -topOff)
    left:SetJustifyH("LEFT")
    local wraps = row.style == "note" or row.style == "warn" or leftWidth > avail
    if wraps then
        left:SetWordWrap(true)
        left:SetWidth(avail)
        local h = measure(left, "GetStringHeight", 16)
        if h < 16 then
            h = 16
        end
        return h
    end
    left:SetWordWrap(false)
    return 16
end

-- Draws the right slot of a plain row. When left and right no longer
-- share the line the right text drops to its own line and the row grows
-- by one line height. The offset moves the right edge in when buttons
-- share the row.
local function drawPlainRight(frame, row, avail, topOff, height, offset)
    if type(offset) ~= "number" then
        offset = 4
    end
    local right = frame.right
    if type(row.right) ~= "string" or row.right == "" then
        hideSlot(right)
        return height
    end
    right:SetText(row.right)
    right:SetWidth(0)
    local leftWidth = measure(frame.left, "GetStringWidth", 0)
    local rightWidth = measure(right, "GetStringWidth", 0)
    right:ClearAllPoints()
    right:SetJustifyH("RIGHT")
    if leftWidth + rightWidth + 8 > avail then
        right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -offset, -(topOff + height))
        right:Show()
        return height + 16
    end
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -offset, -topOff)
    right:Show()
    return height
end

-- Makes the row's action buttons lazily on the row frame, sizes each to
-- its text and answers the width they take, so the text can keep clear
-- of them instead of being cut off.
local function drawButtons(frame, row, yOffset)
    if type(yOffset) ~= "number" then
        yOffset = 0
    end
    local taken = 0
    local first = nil
    if type(row.button) == "table" and type(row.button.text) == "string" then
        if frame.btn == nil then
            local btn = _G.CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
            btn:SetHeight(20)
            -- The click runs behind a pcall so a bad action never throws
            -- into the game's widget handler.
            btn:SetScript("OnClick", function(self)
                if type(self.action) == "function" then
                    pcall(self.action)
                end
            end)
            frame.btn = btn
        end
        local btn = frame.btn
        btn:SetText(row.button.text)
        local w = measure(btn, "GetTextWidth", 60) + 24
        if w < 60 then
            w = 60
        end
        btn:SetWidth(w)
        btn.action = row.button.onClick
        btn:ClearAllPoints()
        btn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -yOffset)
        btn:Show()
        first = btn
        taken = w
    else
        -- A reused frame must never keep a stale button or action.
        if frame.btn ~= nil then
            frame.btn:Hide()
            frame.btn.action = nil
        end
    end
    if type(row.button2) == "table" and type(row.button2.text) == "string" then
        if frame.btn2 == nil then
            local btn2 = _G.CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
            btn2:SetHeight(20)
            btn2:SetScript("OnClick", function(self)
                if type(self.action) == "function" then
                    pcall(self.action)
                end
            end)
            frame.btn2 = btn2
        end
        local btn2 = frame.btn2
        btn2:SetText(row.button2.text)
        local w = measure(btn2, "GetTextWidth", 60) + 24
        if w < 60 then
            w = 60
        end
        btn2:SetWidth(w)
        btn2.action = row.button2.onClick
        btn2:ClearAllPoints()
        -- The second button sits to the left of the first, or on the row
        -- edge when there is no first button at all.
        if first ~= nil then
            btn2:SetPoint("TOPRIGHT", first, "TOPLEFT", -6, 0)
        else
            btn2:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -yOffset)
        end
        btn2:Show()
        taken = taken + w
        if first ~= nil then
            taken = taken + 6
        end
    else
        if frame.btn2 ~= nil then
            frame.btn2:Hide()
            frame.btn2.action = nil
        end
    end
    return taken
end

-- Draws a column row: two 100 px money columns on the right. In a wide
-- pane all three share one line; in a narrow pane the columns drop below
-- the wrapped left text. A missing right text just hides that column.
local function drawColumns(frame, row, xLeft, avail, topOff)
    local left = frame.left
    local mid = frame.mid
    local right = frame.right
    -- Measured with wrapping off: the wide layout needs the unwrapped
    -- width to decide whether the columns fit beside the text.
    left:SetWordWrap(false)
    local leftWidth = measure(left, "GetStringWidth", 0)
    left:ClearAllPoints()
    left:SetJustifyH("LEFT")
    mid:ClearAllPoints()
    mid:SetJustifyH("RIGHT")
    right:ClearAllPoints()
    right:SetJustifyH("RIGHT")
    if leftWidth + 200 + 12 <= avail then
        left:SetWordWrap(false)
        left:SetPoint("TOPLEFT", frame, "TOPLEFT", xLeft, -topOff)
        left:SetWidth(avail - 200 - 8)
        left:Show()
        mid:SetWidth(100)
        mid:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -104, -topOff)
        mid:Show()
        if type(row.right) == "string" and row.right ~= "" then
            right:SetText(row.right)
            right:SetWidth(100)
            right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -topOff)
            right:Show()
        else
            hideSlot(right)
        end
        return 16
    end
    left:SetWordWrap(true)
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", xLeft, -topOff)
    left:SetWidth(avail)
    local h = measure(left, "GetStringHeight", 16)
    if h < 16 then
        h = 16
    end
    left:Show()
    mid:SetWidth(100)
    mid:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -104, -(topOff + h))
    mid:Show()
    if type(row.right) == "string" and row.right ~= "" then
        right:SetText(row.right)
        right:SetWidth(100)
        right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -(topOff + h))
        right:Show()
    else
        hideSlot(right)
    end
    return h + 16
end

-- Draws one model row into a pooled frame and answers the new y cursor
-- after the row. The rule adds 4 px of height and pushes the text down
-- to make room for the thin line above it.
local function drawRow(pane, frame, row, width, y)
    frame.rowData = row
    frame.itemID = row.itemID
    frame.anchorPoint = pane.anchor
    if row.itemID ~= nil or row.tip ~= nil then
        frame:EnableMouse(true)
    else
        frame:EnableMouse(false)
    end
    local showRule = row.rule == true
    if showRule then
        frame.rule:Show()
    else
        frame.rule:Hide()
    end
    local topOff = 0
    if showRule then
        topOff = 4
    end
    if type(row.check) == "table" then
        topOff = topOff + 2
        local check = ensureCheck(pane, frame)
        check:ClearAllPoints()
        check:SetPoint("TOPLEFT", frame, "TOPLEFT", row.indent or 0, 2)
        check:SetChecked(row.check.checked == true)
        if check.SetEnabled then
            check:SetEnabled(row.check.enabled == true)
        elseif row.check.enabled == true then
            check:Enable()
        else
            check:Disable()
        end
        check:Show()
    elseif type(frame.check) == "table" then
        frame.check:Hide()
    end
    local xLeft = row.indent or 0
    if row.check then
        xLeft = xLeft + 24
    end
    local avail = width - xLeft - 4
    local hasButtons = row.button ~= nil or row.button2 ~= nil
    local taken = 0
    if hasButtons then
        -- Lay the buttons out first so the text knows what width is left.
        taken = drawButtons(frame, row, 0)
    else
        -- A row without buttons must still clear any stale ones.
        if frame.btn ~= nil then
            frame.btn:Hide()
            frame.btn.action = nil
        end
        if frame.btn2 ~= nil then
            frame.btn2:Hide()
            frame.btn2.action = nil
        end
    end
    local rightOff = 4
    local ownLine = false
    if hasButtons then
        local space = avail - taken - 8
        if space < 60 then
            -- Buttons drop to their own line under the text rather than
            -- squeeze the text below a readable width.
            ownLine = true
        else
            avail = space
            rightOff = taken + 8
        end
    end
    styleTexts(frame, row.style)
    if type(row.mid) == "string" then
        frame.mid:SetText(row.mid)
    else
        frame.mid:SetText("")
    end
    frame.left:SetWidth(0)
    frame.mid:SetWidth(0)
    frame.right:SetWidth(0)
    local left = frame.left
    local mid = frame.mid
    left:SetText(row.left or "")
    local height
    if type(row.mid) == "string" then
        height = drawColumns(frame, row, xLeft, avail, topOff)
    else
        local wraps = row.style == "note" or row.style == "warn"
        local leftWidth = 0
        if not wraps then
            left:SetWordWrap(false)
            leftWidth = measure(left, "GetStringWidth", 0)
        end
        height = drawPlainLeft(frame, row, xLeft, avail, topOff, leftWidth)
        height = drawPlainRight(frame, row, avail, topOff, height, rightOff)
    end
    if ownLine then
        drawButtons(frame, row, height)
        height = height + 24
    end
    if left:GetText() ~= "" then
        left:Show()
    else
        hideSlot(left)
    end
    if mid:GetText() ~= "" then
        mid:Show()
    else
        hideSlot(mid)
    end
    -- The rule line costs 4 extra pixels of height on top of the text.
    if type(row.check) == "table" and height < 20 then
        height = 20
    end
    -- A row carrying buttons keeps room for the 20 px button.
    if hasButtons and height < 22 then
        height = 22
    end
    if showRule then
        height = height + 4
    end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", pane.child, "TOPLEFT", 0, y)
    frame:SetPoint("TOPRIGHT", pane.child, "TOPRIGHT", 0, y)
    frame:SetHeight(height)
    frame:Show()
    return y - height
end

-- Paints the shared row model into the pane's pooled frames and answers
-- the content height in pixels, or nil on bad input, a missing client or
-- a throw anywhere in the drawing body. Everything the client offers is
-- read at call time, so the module loads and tests run without the game.
function PlanView.Draw(pane, rows, width)
    if type(pane) ~= "table" or type(rows) ~= "table" then
        return nil
    end
    if type(_G.CreateFrame) ~= "function" then
        return nil
    end
    if type(width) ~= "number" then
        width = 240
    end
    if type(pane.state) ~= "table" then
        pane.state = {}
    end
    if type(pane.state.pool) ~= "table" then
        pane.state.pool = {}
    end
    local ok, result = pcall(function()
        local y = 0
        local pool = pane.state.pool
        for i = 1, #rows do
            local row = rows[i]
            if type(row) ~= "table" then
                row = {}
            end
            if i > 1 then
                y = y - (row.gap or 0)
            end
            local frame = pool[i]
            if type(frame) ~= "table" then
                frame = newRow(pane)
                pool[i] = frame
            end
            y = drawRow(pane, frame, row, width, y)
        end
        for i = #rows + 1, #pool do
            local frame = pool[i]
            frame:Hide()
            frame:EnableMouse(false)
            frame.rowData = nil
            frame.itemID = nil
        end
        return -y + 4
    end)
    if not ok then
        return nil
    end
    return result
end

-- Renders a tip table into the game tooltip. Every method is checked
-- before use so a stubbed or missing tooltip can never throw; the guard
-- reads at call time so the module also loads without the game.
function PlanView.ShowTip(owner, anchor, tip)
    local tt = _G.GameTooltip
    if type(tt) ~= "table" or type(tip) ~= "table" then
        return
    end
    if type(tt.SetOwner) ~= "function" then
        return
    end
    tt:SetOwner(owner, anchor)
    if type(tt.AddLine) ~= "function" then
        return
    end
    local title = tip.title
    if type(tip.icon) == "number" then
        title = "|T" .. tip.icon .. ":16|t " .. (title or "")
    end
    tt:AddLine(title, 1, 0.82, 0)
    if type(tip.lines) == "table" then
        for i = 1, #tip.lines do
            tt:AddLine(tip.lines[i], 1, 1, 1, true)
        end
    end
    if type(tip.blocks) == "table" and type(tt.AddDoubleLine) == "function" then
        for i = 1, #tip.blocks do
            local block = tip.blocks[i]
            if type(block) == "table" then
                tt:AddLine(" ")
                tt:AddLine(block.heading, 1, 0.82, 0)
                if type(block.rows) == "table" then
                    for j = 1, #block.rows do
                        local r = block.rows[j]
                        if type(r) == "table" then
                            tt:AddDoubleLine(r[1], r[2], 1, 1, 1, 1, 1, 1)
                        end
                    end
                end
                if type(block.total) == "table" then
                    tt:AddDoubleLine(block.total[1], block.total[2], 1, 0.82, 0, 1, 0.82, 0)
                end
            end
        end
    end
    if type(tip.foot) == "string" then
        tt:AddLine(" ")
        tt:AddLine(tip.foot, 0.6, 0.6, 0.6, true)
    end
    if type(tt.Show) == "function" then
        tt:Show()
    end
end

-- Hover entry point for a row frame: item rows open the item tooltip,
-- tip rows open the rendered tip table. The anchor comes from the pane
-- so tips never open over the neighbouring pane.
function PlanView.ShowRowTip(frame)
    if type(frame) ~= "table" then
        return
    end
    local tt = _G.GameTooltip
    local anchor = frame.anchorPoint
    if type(anchor) ~= "string" then
        anchor = "ANCHOR_RIGHT"
    end
    if type(frame.itemID) == "number" and type(tt) == "table"
        and type(tt.SetOwner) == "function" and type(tt.SetHyperlink) == "function" then
        tt:SetOwner(frame, anchor)
        tt:SetHyperlink("item:" .. frame.itemID)
        tt:Show()
    elseif type(frame.rowData) == "table" and type(frame.rowData.tip) == "table" then
        PlanView.ShowTip(frame, anchor, frame.rowData.tip)
    end
end

-- Hides every pooled frame (their check boxes are children and go with
-- them) and the game tooltip; safe on any input so a torn down pane or a
-- nil argument can never throw.
function PlanView.Hide(pane)
    if type(pane) ~= "table" then
        return
    end
    if type(pane.state) == "table" and type(pane.state.pool) == "table" then
        for i = 1, #pane.state.pool do
            local frame = pane.state.pool[i]
            if type(frame) == "table" then
                frame:Hide()
            end
        end
    end
    if type(_G.GameTooltip) == "table" then
        _G.GameTooltip:Hide()
    end
end

return PlanView
