local _, ns = ...

local ProfPaneView = {}

ns.ProfPaneView = ProfPaneView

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

-- Wires the item tooltip scripts on a pool or hit frame. Read at call
-- time so the test stub and the live client both work; safe on junk.
function ProfPaneView.AttachTooltip(frame)
    if type(frame) ~= "table" then
        return
    end
    frame:SetScript("OnEnter", function(self)
        if type(self.itemID) == "number" and type(_G.GameTooltip) == "table" then
            _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            _G.GameTooltip:SetHyperlink("item:" .. self.itemID)
            _G.GameTooltip:Show()
        end
    end)
    frame:SetScript("OnLeave", function()
        if type(_G.GameTooltip) == "table" then
            _G.GameTooltip:Hide()
        end
    end)
end

-- Builds one pool frame with its texture and font strings, armed with
-- the tooltip scripts at birth so reuse never rewires them.
local function newLineFrame(host)
    local frame = _G.CreateFrame("Button", nil, host.child)
    frame.iconTex = frame:CreateTexture(nil, "ARTWORK")
    frame.iconTex:SetSize(16, 16)
    frame.left = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.right = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    ProfPaneView.AttachTooltip(frame)
    return frame
end

-- The title block: icon, name, sub and the hit button. Returns the
-- title height so the divider and the first line can hang under it.
local function drawTitle(host, model, width)
    local hasIcon = type(model.icon) == "number"
    if hasIcon then
        host.icon:SetTexture(model.icon)
        host.icon:SetSize(40, 40)
        host.icon:ClearAllPoints()
        host.icon:SetPoint("TOPLEFT", host.child, "TOPLEFT", 4, -4)
        host.icon:Show()
    else
        host.icon:Hide()
    end
    local textLeft = 50
    if not hasIcon then
        textLeft = 4
    end
    host.name:SetText(model.name)
    host.name:ClearAllPoints()
    host.name:SetPoint("TOPLEFT", host.child, "TOPLEFT", textLeft, -4)
    host.name:SetPoint("RIGHT", host.child, "RIGHT", -4, 0)
    host.name:Show()
    host.sub:SetWidth(width - textLeft - 4)
    host.sub:SetText(model.sub or "")
    host.sub:ClearAllPoints()
    host.sub:SetPoint("TOPLEFT", host.name, "BOTTOMLEFT", 0, -2)
    host.sub:Show()
    local nameH = measure(host.name, "GetStringHeight", 14)
    local subH = measure(host.sub, "GetStringHeight", 14)
    local title = 4 + nameH + 2 + subH + 4
    if title < 48 then
        title = 48
    end
    if type(host.iconHit) == "table" then
        host.iconHit:SetSize(40, 40)
        host.iconHit:ClearAllPoints()
        host.iconHit:SetPoint("TOPLEFT", host.child, "TOPLEFT", 4, -4)
        host.iconHit.itemID = model.itemID
        host.iconHit:EnableMouse(model.itemID ~= nil)
        host.iconHit:Show()
        ProfPaneView.AttachTooltip(host.iconHit)
    end
    return title
end

-- Places the left font string and answers the line height it needs:
-- a note wraps and measures itself, everything else stays one line.
local function drawLeft(frame, line, kind, width, xLeft)
    local left = frame.left
    left:SetText(line.left or "")
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", xLeft, 0)
    left:SetJustifyH("LEFT")
    if kind == "heading" then
        left:SetFontObject("GameFontNormal")
    else
        left:SetFontObject("GameFontHighlight")
    end
    if kind == "note" then
        left:SetWordWrap(true)
        left:SetWidth(width - xLeft - 4)
        local h = measure(left, "GetStringHeight", 14)
        if h < 16 then
            h = 16
        end
        return h
    end
    left:SetWordWrap(false)
    return 16
end

-- Places the right font string and answers the height it adds: when
-- left and right no longer fit side by side the right text drops to a
-- second line and the row doubles in height.
local function drawRight(frame, line, kind, width, xLeft, baseHeight)
    local right = frame.right
    if type(line.right) ~= "string" or line.right == "" then
        right:SetText("")
        right:Hide()
        return baseHeight
    end
    right:SetText(line.right)
    local leftWidth = measure(frame.left, "GetStringWidth", 0)
    local rightWidth = measure(right, "GetStringWidth", 0)
    local fits = width - xLeft - 4
    right:ClearAllPoints()
    right:SetJustifyH("RIGHT")
    if leftWidth + rightWidth + 8 > fits then
        right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -16)
        right:Show()
        return 32
    end
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, 0)
    right:Show()
    return baseHeight
end

-- Makes the row's action button lazily on the row frame so plain lines
-- never pay for a widget they will not use.
local function ensureButton(frame)
    if frame.btn ~= nil then
        return frame.btn
    end
    local btn = _G.CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    btn:SetHeight(20)
    -- The click runs behind a pcall so a bad action never throws into
    -- the game's widget handler.
    btn:SetScript("OnClick", function(self)
        if type(self.action) == "function" then
            pcall(self.action)
        end
    end)
    frame.btn = btn
    return btn
end

-- Draws one model line into a pooled frame and answers its height.
local function drawLine(host, frame, line, width, y, first)
    local kind = line.kind
    if line.gap and not first then
        if kind == "heading" then
            y = y - 10
        else
            y = y - 8
        end
    end
    local xLeft = 22
    if kind == "heading" or kind == "row" then
        xLeft = 4
    end
    if kind == "material" and type(line.icon) == "number" then
        frame.iconTex:SetTexture(line.icon)
        frame.iconTex:ClearAllPoints()
        frame.iconTex:SetPoint("LEFT", frame, "LEFT", 4, 0)
        frame.iconTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, 0)
        frame.iconTex:Show()
    else
        frame.iconTex:Hide()
    end
    local baseHeight = drawLeft(frame, line, kind, width, xLeft)
    if kind == "material" and baseHeight == 16 then
        baseHeight = 18
    end
    local height = drawRight(frame, line, kind, width, xLeft, baseHeight)
    if type(line.button) == "table" and type(line.button.text) == "string" then
        local btn = ensureButton(frame)
        btn:SetText(line.button.text)
        -- Size to the text plus padding so a long full name is never cut.
        local w = measure(btn, "GetTextWidth", 60) + 24
        if w < 60 then
            w = 60
        end
        btn:SetWidth(w)
        btn.action = line.button.onClick
        btn:ClearAllPoints()
        btn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -height)
        btn:Show()
        height = height + 24
    elseif frame.btn ~= nil then
        -- A reused frame must never keep a stale button or action.
        frame.btn:Hide()
        frame.btn.action = nil
    end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", host.child, "TOPLEFT", 0, y)
    frame:SetPoint("TOPRIGHT", host.child, "TOPRIGHT", 0, y)
    frame:SetHeight(height)
    frame.itemID = line.itemID
    frame:EnableMouse(line.itemID ~= nil)
    frame:Show()
    return y - height
end

-- Paints the model into the host frames and answers the content height
-- in pixels, or nil on bad input, a missing client or a throw anywhere
-- in the drawing body. Everything the client offers is read at call
-- time, so the module loads and tests run without the game.
function ProfPaneView.Draw(host, model, width)
    if type(host) ~= "table" or type(model) ~= "table" then
        return nil
    end
    if type(_G.CreateFrame) ~= "function" then
        return nil
    end
    if type(width) ~= "number" then
        width = 240
    end
    if type(host.state) ~= "table" then
        host.state = {}
    end
    if type(host.state.pool) ~= "table" then
        host.state.pool = {}
    end
    local ok, result = pcall(function()
        local title = drawTitle(host, model, width)
        host.divider:ClearAllPoints()
        host.divider:SetPoint("TOPLEFT", host.child, "TOPLEFT", 4, -title)
        host.divider:SetPoint("TOPRIGHT", host.child, "TOPRIGHT", -4, -title)
        host.divider:Show()
        local y = -(title + 10)
        local pool = host.state.pool
        local lines = model.lines
        if type(lines) ~= "table" then
            lines = {}
        end
        for i = 1, #lines do
            local frame = pool[i]
            if type(frame) ~= "table" then
                frame = newLineFrame(host)
                pool[i] = frame
            end
            y = drawLine(host, frame, lines[i], width, y, i == 1)
        end
        for i = #lines + 1, #pool do
            pool[i]:Hide()
            pool[i].itemID = nil
        end
        return -y + 8
    end)
    if not ok then
        return nil
    end
    return result
end

-- Hides every pooled frame and the hit button; safe on any input so a
-- torn down host or a nil argument can never throw.
function ProfPaneView.Hide(host)
    if type(host) ~= "table" then
        return
    end
    if type(host.state) == "table" and type(host.state.pool) == "table" then
        for i = 1, #host.state.pool do
            local frame = host.state.pool[i]
            if type(frame) == "table" then
                frame:Hide()
            end
        end
    end
    if type(host.iconHit) == "table" then
        host.iconHit:Hide()
    end
end

return ProfPaneView
