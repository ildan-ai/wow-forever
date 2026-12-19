local _, ns = ...

local PlanFrame = {}
ns.PlanFrame = PlanFrame

-- The frames of the Plan tab: the level dropdown on the top line and
-- the two scroll panes under it. Only layout lives here; the rows
-- inside the panes are the caller's business.

-- Numeric getter guard: real frames answer GetWidth with a number,
-- fake frames answer with themselves, so anything but a number means
-- "no measurement" and the caller keeps the width it already has.
-- The pcall keeps a stub that throws from turning into a hard error.
local function measuredWidth(obj)
    if type(obj) ~= "table" then
        return nil
    end
    local getter = obj.GetWidth
    if type(getter) ~= "function" then
        return nil
    end
    local ok, value = pcall(getter, obj)
    if not ok then
        return nil
    end
    if type(value) == "number" then
        return value
    end
    return nil
end

-- Hook wrappers: the hooks table is built by the caller and any entry
-- may be missing, so each call site guards once here instead of
-- sprinkling type checks through the builders.
local function callOnToggle(hooks, guid, profession, checked)
    if type(hooks) == "table" and type(hooks.onToggle) == "function" then
        return hooks.onToggle(guid, profession, checked)
    end
    return nil
end

local function buildPane(host, side, anchor, box, topOffset)
    local pane = {
        state = {},
        anchor = anchor,
        onToggle = function(guid, profession, checked)
            return callOnToggle(host.hooks, guid, profession, checked)
        end,
    }
    local scroll = _G.CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -topOffset)
    scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -24, 4)
    local child = _G.CreateFrame("Frame", nil, scroll)
    child:SetSize(240, 10)
    scroll:SetScrollChild(child)
    scroll.scrollBarHideable = true
    pane.box = box
    pane.scroll = scroll
    pane.child = child
    -- GetWidth may report 0 before layout; only a positive number
    -- counts as a measurement the child width can follow.
    scroll:SetScript("OnSizeChanged", function()
        local width = PlanFrame.PaneWidth(pane)
        if width then
            child:SetWidth(width)
        end
        if type(host.onSize) == "function" then
            host.onSize()
        end
    end)
    host[side] = pane
    return pane
end

-- Build the whole tab. Returns nil when the client cannot make frames
-- or no parent was given, so the caller can fall back cleanly.
function PlanFrame.Create(parent, hooks)
    if type(_G.CreateFrame) ~= "function" or type(parent) ~= "table" then
        return nil
    end
    hooks = hooks or {}
    local host = { frame = nil, state = {}, hooks = hooks, lead = nil, drop = nil, tail = nil, hint = nil, left = nil, right = nil, onSize = nil }
    local frame = _G.CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -30)
    frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 8)
    frame:Hide()
    host.frame = frame

    -- Top line: lead text, level dropdown, tail text, so the whole
    -- line reads as "Plan the next N skill points" with N as the
    -- chosen level count.
    local lead = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lead:SetText("Plan the next")
    lead:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -4)
    host.lead = lead
    local drop = _G.CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
    drop:SetSize(70, 22)
    drop:SetPoint("LEFT", lead, "RIGHT", 8, 0)
    host.drop = drop
    local callGetLevels = function()
        if type(hooks.getLevels) == "function" then
            return hooks.getLevels()
        end
        return nil
    end
    local callOnLevels = function(n)
        if type(hooks.onLevels) == "function" then
            return hooks.onLevels(n)
        end
        return nil
    end
    if drop.SetupMenu then
        drop:SetSelectionTranslator(function(selection)
            return tostring(selection.data)
        end)
        drop:SetupMenu(function(_, root)
            local choices = {}
            if ns.PlanPicks then
                choices = ns.PlanPicks.CHOICES
            end
            for _, n in ipairs(choices) do
                root:CreateRadio(tostring(n),
                    function(value) return callGetLevels() == value end,
                    function(value) return callOnLevels(value) end,
                    n)
            end
        end)
    end
    local tail = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tail:SetText("skill points")
    tail:SetPoint("LEFT", drop, "RIGHT", 8, 0)
    host.tail = tail
    -- The hint sits right of the tail and may wrap to two lines on a
    -- narrow window, so it anchors to the frame's right edge too.
    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetText("Professions checked below. Everything you hold is used once.")
    hint:SetTextColor(0.6, 0.6, 0.6, 1)
    hint:SetJustifyH("RIGHT")
    hint:SetWordWrap(true)
    hint:SetPoint("TOPLEFT", tail, "TOPRIGHT", 16, 4)
    hint:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
    host.hint = hint

    -- Two framed wells: left for the pick order, right for the target
    -- levels. Each takes half the width from its own side of centre.
    local leftBox = _G.CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    leftBox:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -30)
    leftBox:SetPoint("BOTTOMRIGHT", frame, "BOTTOM", -3, 0)
    local rightBox = _G.CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    rightBox:SetPoint("TOPLEFT", frame, "TOP", 3, -30)
    rightBox:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)

    -- Column headers on the left box only; the right box starts its
    -- list right at the top, hence its smaller top offset.
    local leftHeader = leftBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    leftHeader:SetText("Plan, in pick order")
    leftHeader:SetPoint("TOPLEFT", leftBox, "TOPLEFT", 8, -6)
    local rightHeader = leftBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rightHeader:SetText("Skill now to target")
    rightHeader:SetJustifyH("RIGHT")
    rightHeader:SetPoint("TOPRIGHT", leftBox, "TOPRIGHT", -26, -6)

    -- Tips open away from the neighbouring pane, so the left pane's
    -- anchors go left and the right pane's go right.
    buildPane(host, "left", "ANCHOR_LEFT", leftBox, 26)
    buildPane(host, "right", "ANCHOR_RIGHT", rightBox, 4)

    -- The frame resizes with the window; the panes report the same
    -- through their own OnSizeChanged, so the caller gets one
    -- onSize call per geometry change either way.
    frame:SetScript("OnSizeChanged", function()
        if type(host.onSize) == "function" then
            host.onSize()
        end
    end)
    return host
end

-- The usable width of one pane's scroll frame, or nil when the client
-- cannot answer with a positive number yet.
function PlanFrame.PaneWidth(pane)
    if type(pane) ~= "table" then
        return nil
    end
    local width = measuredWidth(pane.scroll)
    if type(width) == "number" and width > 0 then
        return width
    end
    return nil
end

function PlanFrame.Show(host)
    if type(host) == "table" and host.frame then
        host.frame:Show()
    end
end

function PlanFrame.Hide(host)
    if type(host) == "table" and host.frame then
        host.frame:Hide()
    end
end

-- Rebuild the dropdown's menu so the shown choice follows the saved
-- level count instead of the last one clicked.
function PlanFrame.SyncLevels(host)
    if type(host) ~= "table" then
        return
    end
    local drop = host.drop
    if type(drop) == "table" and type(drop.GenerateMenu) == "function" then
        drop:GenerateMenu()
    end
end

return PlanFrame
