local _, ns = ...

local Rows = {}

-- Build the input table that Pick.Rows takes from the live view and env.
-- view: the Keys view (poleWorn, poleID, carried, picked).
-- env: the Core env (itemName(id), itemIcon(id), lureInfo()).
-- minutes: whole minutes left on the enchant, the caller computes it.
-- inCombat: boolean.
-- Any argument may be nil or lack a function; treated as absent, never errors.
function Rows.Input(view, env, minutes, inCombat)
    local m = {}

    local poleID = nil
    if view ~= nil and view.poleID ~= nil then
        poleID = view.poleID
        m.poleID = poleID
    end
    if view ~= nil then
        m.poleWorn = (view.poleWorn == true)
    else
        m.poleWorn = false
    end

    if poleID ~= nil then
        if env ~= nil and type(env.itemName) == "function" then
            m.poleName = env.itemName(poleID)
        end
        if env ~= nil and type(env.itemIcon) == "function" then
            m.poleIcon = env.itemIcon(poleID)
        end
        m.poleBonus = ns.Data.PoleBonus(poleID)
    end

    -- Lure info: call env.lureInfo() for enchantID and ms. When enchantID is
    -- not nil, map it through LURE_BY_ENCHANT; if the result is a number use
    -- it as lureOnID, else -1 for an unrecognised enchant. For a recognised id
    -- (> 0) also resolve name, icon and bonus. For -1 leave those nil.
    if env ~= nil and type(env.lureInfo) == "function" then
        local enchantID = env.lureInfo()
        if enchantID ~= nil then
            local mapped = ns.Data.LURE_BY_ENCHANT[enchantID]
            local lureOnID
            if type(mapped) == "number" then
                lureOnID = mapped
            else
                lureOnID = -1
            end
            m.lureOnID = lureOnID
            if lureOnID > 0 then
                if type(env.itemName) == "function" then
                    m.lureOnName = env.itemName(lureOnID)
                end
                if type(env.itemIcon) == "function" then
                    m.lureOnIcon = env.itemIcon(lureOnID)
                end
                m.lureOnBonus = ns.Data.LureBonus(lureOnID)
            end
        end
    end

    m.minutes = minutes
    if view ~= nil then
        m.carried = view.carried
        m.picked = view.picked
    end
    m.inCombat = (inCombat == true)

    return m
end

-- Build the model Pick.Rows would produce from the current state, without
-- touching any frame. Same arguments as Input.
function Rows.Model(view, env, minutes, inCombat)
    return ns.Pick.Rows(Rows.Input(view, env, minutes, inCombat))
end

-- The widget table Build fills in. nil until Build has run once, so a second
-- call can tell a built bar from a fresh one.
Rows.w = nil

-- The picker click hook. Build points the picker's OnClick script here so the
-- wiring exists from the start; the step that opens the picker replaces this
-- function with the real list handler. Empty until then.
function Rows.OnPickerClick()
end

-- Place one widget of the pole and lure rows: create a texture or font string
-- on frame and anchor it at (x, -y) from the given corner of the frame. The y
-- offset is positive in the call and becomes negative here: TOPLEFT rows hang
-- from (x, -y), TOPRIGHT rows from (x, -y) with x negative for the right edge.
-- Returns the new widget.
local function anchor(frame, kind, font, point, x, y)
    local widget
    if kind == "Texture" then
        widget = frame:CreateTexture(nil, "ARTWORK")
    else
        widget = frame:CreateFontString(nil, "OVERLAY", font)
    end
    widget:SetPoint(point, frame, point, x, -y)
    return widget
end

-- Build the pole and lure rows of the bar: the two icon slots, their name and
-- bonus lines, the notes, the two secure buttons the reparent into this frame,
-- and the hidden picker button. Every widget is created once; a second call
-- returns the same table and creates nothing new.
function Rows.Build(frame)
    if Rows.w ~= nil then
        return Rows.w
    end
    if type(frame) ~= "table" then
        return nil
    end

    local w = {}

    -- The pole row: icon slot, name, right-hand bonus and the note under the
    -- name. Both name and note stay one line and are cut when too long.
    w.poleIcon = anchor(frame, "Texture", nil, "TOPLEFT", 16, 104)
    w.poleIcon:SetSize(30, 30)

    w.poleName = anchor(frame, "Font", "GameFontNormal", "TOPLEFT", 54, 106)
    w.poleName:SetWidth(200)
    w.poleName:SetWordWrap(false)
    w.poleName:SetJustifyH("LEFT")

    w.poleBonus = anchor(frame, "Font", "GameFontHighlight", "TOPRIGHT", -16, 106)
    w.poleBonus:SetJustifyH("RIGHT")

    w.poleNote = anchor(frame, "Font", "GameFontHighlightSmall", "TOPLEFT", 54, 122)
    w.poleNote:SetWidth(200)
    w.poleNote:SetWordWrap(false)
    w.poleNote:SetTextColor(0.6, 0.6, 0.6)

    -- The lure row: the dark socket the icon draws over, the icon itself, the
    -- name and right-hand bonus, then the wider note under the name. The
    -- socket sits at ARTWORK, the icon at OVERLAY, so the icon always covers
    -- the socket colour.
    w.lureSocket = anchor(frame, "Texture", nil, "TOPLEFT", 16, 140)
    w.lureSocket:SetSize(30, 30)
    w.lureSocket:SetColorTexture(0.08, 0.08, 0.08, 1)

    -- The icon is made directly because it needs the OVERLAY layer the helper
    -- does not offer.
    w.lureIcon = frame:CreateTexture(nil, "OVERLAY")
    w.lureIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -140)
    w.lureIcon:SetSize(30, 30)

    w.lureName = anchor(frame, "Font", "GameFontNormal", "TOPLEFT", 54, 142)
    w.lureName:SetWidth(200)
    w.lureName:SetWordWrap(false)

    w.lureBonus = anchor(frame, "Font", "GameFontHighlight", "TOPRIGHT", -16, 142)
    w.lureBonus:SetJustifyH("RIGHT")

    w.lureNote = anchor(frame, "Font", "GameFontHighlightSmall", "TOPLEFT", 54, 158)
    w.lureNote:SetWidth(280)
    w.lureNote:SetWordWrap(false)
    w.lureNote:SetTextColor(0.6, 0.6, 0.6)

    -- The two secure buttons: reparented into this frame so they move and hide
    -- with it, resized, anchored off the right edge, styled with the dark red
    -- backing and the small label, then hidden until Refresh decides to show
    -- one. Styled only once per button, so a later build keeps the look the
    -- first build gave it.
    local equipButton = ns.Core ~= nil and ns.Core.equipButton or nil
    if type(equipButton) == "table" then
        if type(equipButton.SetParent) == "function" then
            equipButton:SetParent(frame)
        end
        equipButton:SetSize(60, 18)
        equipButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -120)
        if equipButton.bg == nil then
            equipButton.bg = equipButton:CreateTexture(nil, "BACKGROUND")
            equipButton.bg:SetAllPoints(equipButton)
            equipButton.bg:SetColorTexture(0.48, 0.06, 0.06)
            equipButton.text = equipButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            equipButton.text:SetPoint("CENTER", equipButton)
            equipButton.text:SetText("Equip")
        end
        equipButton:Hide()
        w.equipButton = equipButton
    end

    local lureButton = ns.Core ~= nil and ns.Core.lureButton or nil
    if type(lureButton) == "table" then
        if type(lureButton.SetParent) == "function" then
            lureButton:SetParent(frame)
        end
        lureButton:SetSize(60, 20)
        lureButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -146)
        if lureButton.bg == nil then
            lureButton.bg = lureButton:CreateTexture(nil, "BACKGROUND")
            lureButton.bg:SetAllPoints(lureButton)
            lureButton.bg:SetColorTexture(0.48, 0.06, 0.06)
            lureButton.text = lureButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            lureButton.text:SetPoint("CENTER", lureButton)
            lureButton.text:SetText("Apply")
        end
        lureButton:Hide()
        w.applyButton = lureButton
    end

    -- The picker: a plain button that opens the lure list. It is hidden until
    -- the pick state shows it. Its children carry the offered lure's icon,
    -- name, bonus and the arrow that says more than one kind waits. The name
    -- is fixed width with no wrap, so a long name is cut with an ellipsis.
    if type(_G.CreateFrame) == "function" then
        local picker = _G.CreateFrame("Button", nil, frame)
        picker:SetSize(180, 18)
        picker:SetPoint("TOPLEFT", frame, "TOPLEFT", 54, -140)
        picker:Hide()

        picker.icon = picker:CreateTexture(nil, "ARTWORK")
        picker.icon:SetSize(16, 16)
        picker.icon:SetPoint("LEFT", picker, "LEFT", 2, 0)

        picker.name = picker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        picker.name:SetPoint("LEFT", picker, "LEFT", 22, 0)
        picker.name:SetWidth(150)
        picker.name:SetWordWrap(false)

        picker.bonus = picker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        picker.bonus:SetPoint("LEFT", picker.name, "RIGHT", 4, 0)
        picker.bonus:SetTextColor(0.6, 0.6, 0.6)

        picker.arrow = picker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        picker.arrow:SetPoint("RIGHT", picker, "RIGHT", -4, 0)
        picker.arrow:SetText("v")

        if type(picker.RegisterForClicks) == "function" then
            picker:RegisterForClicks("LeftUp")
        end
        if type(picker.SetScript) == "function" then
            picker:SetScript("OnClick", function()
                Rows.OnPickerClick()
            end)
        end
        w.picker = picker
    end

    Rows.w = w
    return w
end

-- Paint the pole and lure rows from a model. Called on every view change and
-- after a timer tick while the bar is up. Returns early when Build has not run
-- or the model is malformed.
function Rows.Paint(model, inCombat)
    if Rows.w == nil or type(model) ~= "table" then
        return
    end
    if type(model.pole) ~= "table" or type(model.lure) ~= "table" then
        return
    end

    local w = Rows.w
    local combat = (inCombat == true)
    local pole = model.pole
    local lure = model.lure

    -- Helper: paint the bonus number text with the colour rule.
    local function bonusText(n)
        if type(n) ~= "number" then
            return ""
        end
        return "+" .. n
    end

    local function paintBonus(fs, n, green)
        fs:SetText(bonusText(n))
        if green and type(n) == "number" and n > 0 then
            fs:SetTextColor(0.12, 1, 0)
        else
            fs:SetTextColor(0.6, 0.6, 0.6)
        end
    end

    -- Helper: paint one secure button from its state string. The protected
    -- frames may not be hidden or shown in combat, so show/hide calls are
    -- skipped then. Colours update in combat.
    local function paintButton(button, state)
        if button == nil then
            return
        end
        if state == "disabled" then
            button.bg:SetColorTexture(0.25, 0.25, 0.25)
            button.text:SetTextColor(0.6, 0.6, 0.6)
        else
            button.bg:SetColorTexture(0.48, 0.06, 0.06)
            button.text:SetTextColor(1, 0.82, 0)
        end
        if not combat then
            if state == "hidden" then
                button:Hide()
            else
                button:Show()
            end
        end
    end

    -- Pole row. State "none" hides the icon; otherwise paint the icon, the
    -- name in yellow (grey in combat), the bonus, and the note. Equip the
    -- button through the shared helper.
    if pole.state == "none" then
        w.poleIcon:Hide()
    else
        w.poleIcon:SetTexture(pole.icon)
        w.poleIcon:Show()
        w.poleIcon:SetDesaturated(pole.state == "bags" or combat)
    end

    w.poleName:SetText(pole.name)
    if combat then
        w.poleName:SetTextColor(0.6, 0.6, 0.6)
    else
        w.poleName:SetTextColor(1, 0.82, 0)
    end

    paintBonus(w.poleBonus, pole.bonus, true)
    w.poleNote:SetText(pole.note)
    paintButton(w.equipButton, pole.equip)

    -- Lure row. State "on": the dark socket hides, the lure icon shows (greyed
    -- in combat like every other icon here). State "none": the socket shows,
    -- the icon hides. State "pick": the socket shows, the icon hides, the name
    -- clears and the picker fills the space. Apply is painted for every state.
    if lure.state == "on" then
        w.lureSocket:Hide()
        w.lureIcon:SetTexture(lure.icon)
        w.lureIcon:Show()
        w.lureIcon:SetDesaturated(combat)
        w.lureName:SetText(lure.name)
        if combat then
            w.lureName:SetTextColor(0.6, 0.6, 0.6)
        else
            w.lureName:SetTextColor(1, 0.82, 0)
        end
        paintBonus(w.lureBonus, lure.bonus, true)
        if w.picker ~= nil then
            w.picker:Hide()
        end
    elseif lure.state == "none" then
        w.lureSocket:Show()
        w.lureIcon:Hide()
        w.lureName:SetText(lure.name)
        if combat then
            w.lureName:SetTextColor(0.6, 0.6, 0.6)
        else
            w.lureName:SetTextColor(1, 0.82, 0)
        end
        paintBonus(w.lureBonus, nil, false)
        if w.picker ~= nil then
            w.picker:Hide()
        end
    else
        -- State "pick" or anything else: show the socket, hide the icon,
        -- clear the name and bonus, paint the note. When the model carries a
        -- picker table the picker shows the offered lure; the picker is a
        -- plain (non-protected) button, so Show and Hide are safe in combat.
        w.lureSocket:Show()
        w.lureIcon:Hide()
        w.lureName:SetText("")
        paintBonus(w.lureBonus, nil, false)
        if w.picker ~= nil then
            local p = lure.picker
            if type(p) == "table" then
                p = lure.picker
                w.picker.icon:SetTexture(p.icon)
                w.picker.icon:SetDesaturated(combat or p.enabled == false)
                w.picker.name:SetText(p.name)
                if type(p.bonus) == "number" and type(p.count) == "number" then
                    w.picker.bonus:SetText("+" .. p.bonus .. " x" .. p.count)
                else
                    w.picker.bonus:SetText("")
                end
                w.picker.bonus:SetTextColor(0.6, 0.6, 0.6)
                if p.enabled == true and not combat then
                    w.picker.name:SetTextColor(1, 0.82, 0)
                else
                    w.picker.name:SetTextColor(0.6, 0.6, 0.6)
                end
                if p.arrow == true and p.enabled ~= false and not combat then
                    w.picker.arrow:Show()
                else
                    w.picker.arrow:Hide()
                end
                w.picker:Show()
            else
                w.picker:Hide()
            end
        end
    end

    w.lureNote:SetText(lure.note)
    paintButton(w.applyButton, lure.apply)
end

ns.Rows = Rows