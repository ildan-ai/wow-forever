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

-- The frame the bar widgets hang from, stored so the list builder can parent
-- into it. Set by Build.
Rows.frame = nil

-- The Pick.Carried list the last Paint received. OpenList reads it to fill
-- rows; SyncList reads it to refill.
Rows.carried = nil

-- Lure list geometry: rows hang from the frame top, each row is one line tall.
Rows.LIST_TOP = 178
Rows.LIST_ROW = 22

-- Whether the lure list is currently open.
Rows.listOpen = false

-- The picker click hook. Build points the picker's OnClick script here so the
-- wiring exists from the start; clicking toggles the lure list.
function Rows.OnPickerClick()
    if Rows.listOpen then
        Rows.CloseList()
    else
        Rows.OpenList()
    end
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

-- A thin 1-pixel border made of four textures around owner: top, bottom, left,
-- right. Returns { top, bottom, left, right }.
local function border(owner, r, g, b)
    local top = owner:CreateTexture(nil, "BORDER")
    top:SetPoint("TOPLEFT", owner, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", owner, "TOPRIGHT", 0, 0)
    top:SetHeight(1)

    local bottom = owner:CreateTexture(nil, "BORDER")
    bottom:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(1)

    local left = owner:CreateTexture(nil, "BORDER")
    left:SetPoint("TOPLEFT", owner, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", owner, "BOTTOMLEFT", 0, 0)
    left:SetWidth(1)

    local right = owner:CreateTexture(nil, "BORDER")
    right:SetPoint("TOPRIGHT", owner, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(1)

    top:SetColorTexture(r, g, b, 1)
    bottom:SetColorTexture(r, g, b, 1)
    left:SetColorTexture(r, g, b, 1)
    right:SetColorTexture(r, g, b, 1)

    return { top = top, bottom = bottom, left = left, right = right }
end

-- Build the pole and lure rows of the bar: the divider, label fonts, two icon
-- slots with names and bonuses, the notes, the two secure buttons the reparent
-- into this frame, and the hidden picker button. Every widget is created once;
-- a second call returns the same table and creates nothing new.
function Rows.Build(frame)
    if Rows.w ~= nil then
        return Rows.w
    end
    if type(frame) ~= "table" then
        return nil
    end

    local w = {}

    -- Divider line separating the header area from the pole/lure rows.
    w.divider = frame:CreateTexture(nil, "ARTWORK")
    w.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -90)
    w.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -90)
    w.divider:SetHeight(1)
    w.divider:SetColorTexture(0.23, 0.21, 0.18, 1)

    -- Column labels above the pole row.
    w.poleLabel = anchor(frame, "Font", "GameFontNormal", "TOPLEFT", 16, 108)
    w.poleLabel:SetText("Pole")
    w.poleLabel:SetJustifyH("LEFT")

    w.lureLabel = anchor(frame, "Font", "GameFontNormal", "TOPLEFT", 16, 147)
    w.lureLabel:SetText("Lure")
    w.lureLabel:SetJustifyH("LEFT")

    -- Pole row: icon slot, name, right-hand bonus and the note under the
    -- name. Both name and note stay one line and are cut when too long.
    w.poleIcon = anchor(frame, "Texture", nil, "TOPLEFT", 54, 99)
    w.poleIcon:SetSize(30, 30)

    w.poleName = anchor(frame, "Font", "GameFontHighlight", "TOPLEFT", 92, 101)
    w.poleName:SetWidth(200)
    w.poleName:SetWordWrap(false)
    w.poleName:SetJustifyH("LEFT")

    w.poleBonus = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.poleBonus:SetPoint("LEFT", w.poleName, "RIGHT", 4, 0)
    w.poleBonus:SetJustifyH("LEFT")

    w.poleNote = anchor(frame, "Font", "GameFontHighlightSmall", "TOPLEFT", 92, 120)
    w.poleNote:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -120)
    w.poleNote:SetWordWrap(false)
    w.poleNote:SetJustifyH("LEFT")
    w.poleNote:SetTextColor(0.6, 0.6, 0.6)

    -- Lure row: the dark socket the icon draws over, the icon itself, the
    -- name and right-hand bonus, then the note under the name. The
    -- socket sits at ARTWORK, the icon at OVERLAY, so the icon always covers
    -- the socket colour.
    w.lureSocket = anchor(frame, "Texture", nil, "TOPLEFT", 54, 138)
    w.lureSocket:SetSize(30, 30)
    w.lureSocket:SetColorTexture(0.08, 0.08, 0.08, 1)

    -- The icon is made directly because it needs the OVERLAY layer the helper
    -- does not offer.
    w.lureIcon = frame:CreateTexture(nil, "OVERLAY")
    w.lureIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 54, -138)
    w.lureIcon:SetSize(30, 30)

    w.lureName = anchor(frame, "Font", "GameFontHighlight", "TOPLEFT", 92, 141)
    w.lureName:SetWidth(200)
    w.lureName:SetWordWrap(false)
    w.lureName:SetJustifyH("LEFT")

    w.lureBonus = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.lureBonus:SetPoint("LEFT", w.lureName, "RIGHT", 4, 0)
    w.lureBonus:SetJustifyH("LEFT")

    w.lureNote = anchor(frame, "Font", "GameFontHighlightSmall", "TOPLEFT", 92, 157)
    w.lureNote:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -157)
    w.lureNote:SetWordWrap(false)
    w.lureNote:SetJustifyH("LEFT")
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
        equipButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -99)
        if equipButton.bg == nil then
            equipButton.bg = equipButton:CreateTexture(nil, "BACKGROUND")
            equipButton.bg:SetAllPoints(equipButton)
            equipButton.bg:SetColorTexture(0.48, 0.06, 0.06)
            equipButton.text = equipButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            equipButton.text:SetPoint("CENTER", equipButton)
            equipButton.text:SetText("Equip")
            equipButton.border = border(equipButton, 0.54, 0.48, 0.31)
        end
        equipButton:Hide()
        w.equipButton = equipButton
    end

    local lureButton = ns.Core ~= nil and ns.Core.lureButton or nil
    if type(lureButton) == "table" then
        if type(lureButton.SetParent) == "function" then
            lureButton:SetParent(frame)
        end
        -- The short row size, level with the picker beside the lure name: at y
        -- 146 it would cover the lure note line one row below.
        lureButton:SetSize(60, 18)
        lureButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -140)
        if lureButton.bg == nil then
            lureButton.bg = lureButton:CreateTexture(nil, "BACKGROUND")
            lureButton.bg:SetAllPoints(lureButton)
            lureButton.bg:SetColorTexture(0.48, 0.06, 0.06)
            lureButton.text = lureButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            lureButton.text:SetPoint("CENTER", lureButton)
            lureButton.text:SetText("Apply")
            lureButton.border = border(lureButton, 0.54, 0.48, 0.31)
        end
        lureButton:Hide()
        w.applyButton = lureButton
    end

    -- The picker: a plain button that opens the lure list. It is hidden until
    -- the pick state shows it. Its children carry the offered lure's icon,
    -- name, bonus, count and the arrow texture that says more than one kind
    -- waits.
    if type(_G.CreateFrame) == "function" then
        local picker = _G.CreateFrame("Button", nil, frame)
        picker:SetSize(180, 26)
        picker:SetPoint("TOPLEFT", frame, "TOPLEFT", 92, -136)
        picker:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -84, -136)
        picker:Hide()

        picker.bg = picker:CreateTexture(nil, "BACKGROUND")
        picker.bg:SetAllPoints(picker)
        picker.bg:SetColorTexture(0.11, 0.1, 0.08, 1)
        picker.border = border(picker, 0.42, 0.37, 0.29)

        picker.icon = picker:CreateTexture(nil, "ARTWORK")
        picker.icon:SetSize(16, 16)
        picker.icon:SetPoint("LEFT", picker, "LEFT", 3, 0)

        picker.name = picker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        picker.name:SetPoint("LEFT", picker, "LEFT", 23, 0)
        picker.name:SetPoint("RIGHT", picker, "RIGHT", -50, 0)
        picker.name:SetWordWrap(false)
        picker.name:SetJustifyH("LEFT")

        picker.bonus = picker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        picker.bonus:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -20, -3)
        picker.bonus:SetJustifyH("RIGHT")
        picker.bonus:SetTextColor(0.6, 0.6, 0.6)

        picker.count = picker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        picker.count:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -20, -14)
        picker.count:SetJustifyH("RIGHT")
        picker.count:SetTextColor(0.6, 0.6, 0.6)

        picker.arrow = picker:CreateTexture(nil, "OVERLAY")
        picker.arrow:SetSize(16, 16)
        picker.arrow:SetPoint("RIGHT", picker, "RIGHT", -2, 0)
        picker.arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
        picker.arrow:SetTexCoord(0.2, 0.8, 0.25, 0.75)

        if type(picker.RegisterForClicks) == "function" then
            picker:RegisterForClicks("LeftButtonUp")
        end
        if type(picker.SetScript) == "function" then
            picker:SetScript("OnClick", function()
                Rows.OnPickerClick()
            end)
        end
        w.picker = picker
    end

    Rows.w = w
    Rows.frame = frame
    return w
end

-- Size the two row name font strings to their text so the bonus sits directly
-- after the name. Called at the end of Rows.Paint.
function Rows.Fit()
    if Rows.w == nil or Rows.frame == nil then
        return
    end

    local frameWidth = Rows.frame:GetWidth()
    if type(frameWidth) ~= "number" then
        frameWidth = 360
    end

    local poleMax = frameWidth - 142
    if Rows.equipShown == true then
        poleMax = poleMax - 68
    end

    local lureMax = frameWidth - 142

    local function fitName(fs, max)
        max = math.max(40, max)
        fs:SetWidth(0)
        local sw = fs.GetStringWidth and fs:GetStringWidth()
        if type(sw) == "number" and sw > 0 then
            fs:SetWidth(math.min(math.ceil(sw) + 1, max))
        else
            fs:SetWidth(max)
        end
    end

    fitName(Rows.w.poleName, poleMax)
    fitName(Rows.w.lureName, lureMax)
end

-- Paint the pole and lure rows from a model. Called on every view change and
-- after a timer tick while the bar is up. Returns early when Build has not run
-- or the model is malformed.
function Rows.Paint(model, inCombat, carried)
    if Rows.w == nil or type(model) ~= "table" then
        return
    end
    if type(model.pole) ~= "table" or type(model.lure) ~= "table" then
        return
    end

    Rows.carried = carried

    local w = Rows.w
    local combat = (inCombat == true)
    local pole = model.pole
    local lure = model.lure

    -- Helper: tint a border table's four edge textures. Does nothing when
    -- border is nil.
    local function tint(border, r, g, b)
        if border == nil then
            return
        end
        border.top:SetColorTexture(r, g, b, 1)
        border.bottom:SetColorTexture(r, g, b, 1)
        border.left:SetColorTexture(r, g, b, 1)
        border.right:SetColorTexture(r, g, b, 1)
    end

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
    -- skipped then. Colours update in combat, and a button that cannot be
    -- hidden there ("hidden") keeps the grey backing too.
    local function paintButton(button, state)
        if button == nil then
            return
        end
        if state == "disabled" or state == "hidden" then
            button.bg:SetColorTexture(0.25, 0.25, 0.25)
            button.text:SetTextColor(0.6, 0.6, 0.6)
            tint(button.border, 0.33, 0.33, 0.33)
        else
            button.bg:SetColorTexture(0.48, 0.06, 0.06)
            button.text:SetTextColor(1, 0.82, 0)
            tint(button.border, 0.54, 0.48, 0.31)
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
        w.poleName:SetTextColor(1, 1, 1)
    end

    paintBonus(w.poleBonus, pole.bonus, true)
    w.poleNote:SetText(pole.note)
    paintButton(w.equipButton, pole.equip)
    Rows.equipShown = (pole.equip ~= "hidden")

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
            w.lureName:SetTextColor(1, 1, 1)
        end
        paintBonus(w.lureBonus, lure.bonus, true)
        Rows.pickedName = nil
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
            w.lureName:SetTextColor(1, 1, 1)
        end
        Rows.pickedName = nil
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
                w.picker.icon:SetTexture(p.icon)
                w.picker.icon:SetDesaturated(combat or p.enabled == false)
                w.picker.name:SetText(p.name)
                if type(p.bonus) == "number" and type(p.count) == "number" then
                    w.picker.bonus:SetText("+" .. p.bonus)
                    w.picker.count:SetText("x" .. p.count)
                else
                    w.picker.bonus:SetText("")
                    w.picker.count:SetText("")
                end
                w.picker.bonus:SetTextColor(0.6, 0.6, 0.6)
                w.picker.count:SetTextColor(0.6, 0.6, 0.6)
                if p.enabled == true and not combat then
                    w.picker.name:SetTextColor(1, 1, 1)
                else
                    w.picker.name:SetTextColor(0.6, 0.6, 0.6)
                end
                if p.enabled == true and not combat then
                    tint(w.picker.border, 0.42, 0.37, 0.29)
                else
                    tint(w.picker.border, 0.33, 0.33, 0.33)
                end
                if p.arrow == true and p.enabled ~= false and not combat then
                    w.picker.arrow:Show()
                else
                    w.picker.arrow:Hide()
                end
                Rows.pickedName = p.name
                w.picker:Show()
            else
                Rows.pickedName = nil
                w.picker:Hide()
            end
        end
    end

    local noteY = (lure.state == "pick") and -164 or -157
    w.lureNote:ClearAllPoints()
    w.lureNote:SetPoint("TOPLEFT", Rows.frame, "TOPLEFT", 92, noteY)
    w.lureNote:SetPoint("TOPRIGHT", Rows.frame, "TOPRIGHT", -8, noteY)
    w.lureNote:SetText(lure.note)
    paintButton(w.applyButton, lure.apply)

    Rows.Fit()
    Rows.SyncList(lure, combat)
end

-- The lure list frame, created once by BuildList. nil until the first open.
-- Holds row buttons created on demand by ListRow.
Rows.list = nil
Rows.listRows = {}

-- Create the list backing frame once. Every row button is a child of this
-- frame; rows are made on demand by ListRow and kept in Rows.listRows.
local function buildList()
    if Rows.list ~= nil then
        return Rows.list
    end
    if Rows.frame == nil or type(_G.CreateFrame) ~= "function" then
        return nil
    end

    local list = _G.CreateFrame("Frame", nil, Rows.frame)
    list:SetHeight(Rows.LIST_ROW)
    list:SetPoint("TOPLEFT", Rows.frame, "TOPLEFT", 54, -Rows.LIST_TOP)
    list:SetPoint("TOPRIGHT", Rows.frame, "TOPRIGHT", -16, -Rows.LIST_TOP)

    local bg = list:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(list)
    bg:SetColorTexture(0.08, 0.07, 0.05, 0.97)

    list.border = border(list, 0.42, 0.37, 0.29)

    list:Hide()
    Rows.list = list
    return list
end

-- The row button at position i, created on first use and cached in
-- Rows.listRows. Each row is a Button one LIST_ROW tall, stretched across the
-- list with TOPLEFT and TOPRIGHT anchors, with a selected backdrop texture, an
-- icon texture, a name font string, a bonus font string, a count font string
-- and a highlight texture. OnClick calls Rows.ChooseRow(i) at click time.
local function listRow(i)
    local list = buildList()
    if list == nil then
        return nil
    end
    if Rows.listRows[i] ~= nil then
        return Rows.listRows[i]
    end

    local row = _G.CreateFrame("Button", nil, list)
    row:SetHeight(Rows.LIST_ROW)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * Rows.LIST_ROW)
    row:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -(i - 1) * Rows.LIST_ROW)

    row.selected = row:CreateTexture(nil, "BORDER")
    row.selected:SetAllPoints(row)
    row.selected:SetColorTexture(0.17, 0.14, 0.09, 1)
    row.selected:Hide()

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row, "LEFT", 26, 0)
    row.name:SetWidth(150)
    row.name:SetWordWrap(false)
    row.name:SetJustifyH("LEFT")

    row.bonus = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.bonus:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
    row.bonus:SetTextColor(0.6, 0.6, 0.6)

    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.count:SetJustifyH("RIGHT")
    row.count:SetTextColor(0.6, 0.6, 0.6)

    if type(row.RegisterForClicks) == "function" then
        row:RegisterForClicks("LeftButtonUp")
    end
    if type(row.SetScript) == "function" then
        row:SetScript("OnClick", function()
            Rows.ChooseRow(i)
        end)
    end
    if type(row.SetHighlightTexture) == "function" then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    end

    Rows.listRows[i] = row
    return row
end

-- Factor the row fill out so both OpenList and SyncList share it. Each row i
-- gets the carried entry at index i: icon SetTexture, name SetText, bonus
-- "+N" and count "xCOUNT" as separate strings, the name fitted to its text,
-- and the row tinted when it is the picked lure. Rows beyond the list length
-- are hidden. The list height is set to n * LIST_ROW.
local function fillRows()
    local list = Rows.list
    if list == nil then
        return 0
    end
    local carried = Rows.carried
    local n = (type(carried) == "table") and #carried or 0

    for i = 1, n do
        local row = listRow(i)
        if row ~= nil then
            local entry = carried[i]
            row.icon:SetTexture(entry.icon)
            row.name:SetText(entry.name)
            if type(entry.bonus) == "number" and type(entry.count) == "number" then
                row.bonus:SetText("+" .. entry.bonus)
                row.count:SetText("x" .. entry.count)
            else
                row.bonus:SetText("")
                row.count:SetText("")
            end

            local frameWidth = Rows.frame:GetWidth()
            if type(frameWidth) ~= "number" then
                frameWidth = 360
            end
            local max = math.max(40, frameWidth - 166)
            row.name:SetWidth(0)
            local sw = row.name.GetStringWidth and row.name:GetStringWidth()
            if type(sw) == "number" and sw > 0 then
                row.name:SetWidth(math.min(math.ceil(sw) + 1, max))
            else
                row.name:SetWidth(max)
            end

            if Rows.pickedName ~= nil and entry.name == Rows.pickedName then
                row.selected:Show()
            else
                row.selected:Hide()
            end
            row:Show()
        end
    end
    for i = n + 1, #Rows.listRows do
        local row = Rows.listRows[i]
        if row ~= nil then
            row:Hide()
        end
    end

    list:SetHeight(n * Rows.LIST_ROW)
    return n
end

-- Open the lure list: build the frame, fill rows from Rows.carried, show the
-- list, push the tab strip and body down. Guarded: no-op when Build has not
-- run, when carried is missing, when fewer than two kinds are carried, or in
-- combat lockdown.
function Rows.OpenList()
    if Rows.w == nil then
        return
    end
    if Rows.carried == nil then
        return
    end
    if not ns.Pick.CanChoose(Rows.carried) then
        return
    end
    if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true then
        return
    end

    local list = buildList()
    if list == nil then
        return
    end

    local n = fillRows()
    list:Show()
    Rows.listOpen = true

    if ns.Tabs ~= nil and type(ns.Tabs.SetOffset) == "function" then
        ns.Tabs.SetOffset(n * Rows.LIST_ROW)
    end
    if type(Rows.onHeightChange) == "function" then
        Rows.onHeightChange()
    end
end

-- Close the lure list: hide the list, reset the tab offset, call the height
-- hook. No-op when never opened.
function Rows.CloseList()
    if not Rows.listOpen and Rows.list == nil then
        return
    end

    if Rows.list ~= nil then
        Rows.list:Hide()
    end
    Rows.listOpen = false

    if ns.Tabs ~= nil and type(ns.Tabs.SetOffset) == "function" then
        ns.Tabs.SetOffset(0)
    end
    if type(Rows.onHeightChange) == "function" then
        Rows.onHeightChange()
    end
end

-- Handle a row click: set the pick through ns.Keys, close the list, and
-- refresh the bar so the picker and macro update.
function Rows.ChooseRow(i)
    if Rows.carried == nil then
        return
    end
    local entry = Rows.carried[i]
    if entry == nil then
        return
    end

    if ns.Keys ~= nil and type(ns.Keys.SetPick) == "function" then
        ns.Keys.SetPick(entry.id)
    end

    Rows.CloseList()

    if ns.Bar ~= nil and type(ns.Bar.Refresh) == "function" then
        ns.Bar.Refresh()
    end
end

-- Keep the open list in step with the lure state: close it when the state
-- leaves "pick", combat starts, or fewer than two kinds are carried. When the
-- list stays open and carried changed, refill the rows so a used-up stack
-- disappears.
function Rows.SyncList(lure, combat)
    if not Rows.listOpen then
        return
    end
    if lure.state ~= "pick" or combat or not ns.Pick.CanChoose(Rows.carried) then
        Rows.CloseList()
    else
        -- Refill may shrink the list, so keep the tab strip under the new height.
        local n = fillRows()
        if ns.Tabs ~= nil and type(ns.Tabs.SetOffset) == "function" then
            ns.Tabs.SetOffset(n * Rows.LIST_ROW)
        end
        if type(Rows.onHeightChange) == "function" then
            Rows.onHeightChange()
        end
    end
end

ns.Rows = Rows