local _, ns = ...

local Data = ns.Data

local UI = {}
ns.UI = UI

local ADDON_NAME = "MehloBags"
local FRAME_NAME = "MehloBagsFrame"

-- The character column on the left side; the Inset and everything in it
-- keep their size and move right by this much.
local SIDEBAR_WIDTH = 200
local SIDEBAR_ROW_HEIGHT = 30
-- The column runs from under the portrait to just above the bottom edge.
local SIDEBAR_TOP = -64
local SIDEBAR_BOTTOM = 8
-- UIPanelScrollFrameTemplate draws its scrollbar outside the scroll
-- frame's right edge; this keeps the bar inside the column.
local SIDEBAR_SCROLLBAR = 22
local SIDEBAR_ICON_SIZE = 18
local SIDEBAR_PAD = 4
-- The row spans the scroll frame (its left edge 2*SIDEBAR_PAD in, its
-- right edge SIDEBAR_SCROLLBAR short of the column), minus the icon and
-- its padding and a right pad.
local SIDEBAR_TEXT_ROOM = SIDEBAR_WIDTH - SIDEBAR_SCROLLBAR - 2 * SIDEBAR_PAD
    - (SIDEBAR_PAD + SIDEBAR_ICON_SIZE + SIDEBAR_PAD) - SIDEBAR_PAD
-- 20px taller than the plain template: the character header line under
-- the window title takes the Inset's top row.
local FRAME_HEIGHT = 540
-- Columns when the scroll frame cannot be measured yet (tests, first build).
local PER_ROW = 8
-- The grid never grows past this many columns, however wide the window.
local MAX_COLUMNS = 12
-- Where the window sits: it opens in the bottom right corner where the
-- default bags open, above the action bars.
local WINDOW_ANCHOR_X = -10
local WINDOW_ANCHOR_Y = 90
local BUTTON_SIZE = 37
-- A small gap around every slot; the grid lays out cells of button plus gap.
local SLOT_GAP = 3
local CELL_SIZE = BUTTON_SIZE + SLOT_GAP
-- Every slot sits on the default bags' slot frame, drawn at full strength
-- so an empty slot reads as a slot; the merchant's slot art if the client
-- lacks the atlas.
local SLOT_ATLAS = "bags-item-slot64"
local SLOT_TEXTURE = "Interface\\Buttons\\UI-EmptySlot"
-- The bag bar along the bottom: one button per bag slot, laid out like the
-- game's own bag buttons, reagent bag on the left and the backpack on the
-- right. Bag IDs: backpack 0, bags 1-4, reagent bag 5.
local BAG_BAR_IDS = { 5, 4, 3, 2, 1, 0 }
local BAG_BAR_SIZE = 30
local BAG_BAR_GAP = 4
-- The bar sits above the money row; the grid ends above it, high enough that
-- the scrollbar's down arrow, which hangs about 16 px below the scroll
-- frame, clears the bar. The inset's bottom edge is 26 above the window
-- bottom, so 26 + 44 = 70 matches FooterLayout().bagBar.bottom.
local BAG_BAR_BOTTOM = 44
local SCROLL_ARROW_HANG = 20
local GRID_BOTTOM = BAG_BAR_BOTTOM + BAG_BAR_SIZE + SCROLL_ARROW_HANG
local BACKPACK_ICON = "Interface\\Buttons\\Button-Backpack-Up"
-- The client's slot names for each bag ID, for the empty slot art.
local BAG_SLOT_KEYS = { [1] = "Bag0Slot", [2] = "Bag1Slot", [3] = "Bag2Slot",
    [4] = "Bag3Slot", [5] = "ReagentBag0Slot" }
local TITLE_HEIGHT = 18
local SECTION_GAP = 8
-- Item overlays, the way the default bags and the leading bag addons mark
-- an icon: item level top left in its quality color, "BoE" bottom left, the
-- junk coin top right, the stack count bottom right (the item button's
-- own), and a glow on new items.
local JUNK_ICON = "Interface\\Buttons\\UI-GroupLoot-Coin-Up"
local JUNK_ICON_SIZE = 14
local NEW_ITEM_ATLAS = "bags-glow-white"
local BOE_COLOR = { 0.1, 1.0, 0.1 }
-- Where each overlay family sits on the icon: the item level at the top
-- left, the BoE tag at the bottom left, and the junk coin at the top
-- right; the stack count keeps its spot at the bottom right on the item
-- button itself.
local OVERLAY_ANCHORS = {
    level = { point = "TOPLEFT", x = 2, y = -2 },
    boe = { point = "BOTTOMLEFT", x = 2, y = 2 },
    junk = { point = "TOPRIGHT", x = -1, y = -1 },
}
local ITEM_CLASS_WEAPON = 2
local ITEM_CLASS_ARMOR = 4
-- Armor and weapon equip locations that are not gear worth a level.
local NO_LEVEL_EQUIP_LOCS = {
    INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BAG = true,
    INVTYPE_TABARD = true,
    INVTYPE_BODY = true,
}
-- Weapon subclasses that are tools: Miscellaneous (14) and Fishing Pole
-- (20), the same rule Mehlo Gear's judge uses.
local TOOL_WEAPON_SUBCLASSES = { [14] = true, [20] = true }

-- Header line under the window title: UI.HeaderText joins the known
-- parts with spaces and the zone follows this separator.
local HEADER_SEPARATOR = "  ·  "

-- View tabs left to right: the combined All view first, then one tab per
-- source.
local VIEWS = { "all", "Bags", "Bank", "Mail" }
local VIEW_LABELS = { all = "All", Bags = "Bags", Bank = "Bank", Mail = "Mail" }
local VIEW_LISTS = { Bags = "bagItems", Bank = "bankItems", Mail = "mailItems" }
-- Bag sub-group display labels.
local BAGS_LABELS = { bags = "Bags", reagent = "Reagent bag", keyring = "Keyring" }
-- Bag groups, in the All view's display order.
local BAGS_GROUPS = { "bags", "reagent", "keyring" }
-- The keyring holds only keys: its slots are not bag space, so it draws
-- no empty slots and stays out of the used and total counts.
local KEYRING_GROUP = "keyring"
local EMPTY_FALLBACK = "Empty"

local LAST_SEEN_FORMAT = "%Y-%m-%d %H:%M"
local REFRESH_THROTTLE = 0.2

-- Numeric getter guard: real frames answer GetWidth/GetHeight with
-- numbers, fake frames answer with themselves, so anything but a number
-- means "no measurement" and callers keep their existing anchors.
local function numericGetter(obj, method)
    local getter = obj[method]
    if type(getter) ~= "function" then
        return nil
    end
    local value = getter(obj)
    if type(value) == "number" then
        return value
    end
    return nil
end

-- Pure helpers, shared with the tests.

-- Offsets of a grid slot: index 1 sits at the top left, rows run downwards.
-- Columns that fill width, and the stride between them: the leftover
-- width is shared out evenly so the grid spans the whole window. A width
-- under one button (0 before the first layout pass) is not a measurement,
-- so the grid keeps PER_ROW columns at the button size until the scroll
-- frame's size change redraws it.
function UI.GridColumns(width, size, maxColumns)
    size = size or BUTTON_SIZE
    if type(width) ~= "number" or width < size then
        -- No usable measurement: the fallback column count, still capped
        -- when a cap was given.
        local fallback = type(maxColumns) == "number"
            and math.min(PER_ROW, maxColumns) or PER_ROW
        return fallback, size
    end
    local columns = math.floor(width / size)
    -- A cap shrinks the count and spreads the width over the capped count,
    -- so the grid still spans the window.
    if type(maxColumns) == "number" and columns > maxColumns then
        columns = maxColumns
    end
    return columns, width / columns
end

-- The hard cap on the grid's column count.
function UI.MaxColumns()
    return MAX_COLUMNS
end

-- Full window width for a given column count: the character column plus
-- the Inset's own margins (4 left, 6 right) and the scroll frame's extra
-- 8 left and 30 right, which leave room for the scrollbar, plus the grid.
function UI.WindowWidth(columns)
    return SIDEBAR_WIDTH + 48 + columns * CELL_SIZE
end

-- Auto-height, resizable window sizing helpers (pure; no frame code here).

-- The tabs row, search box and footer need about this much width.
local MIN_COLUMNS = 10
-- The widest the player may drag the window.
local MAX_WINDOW_COLUMNS = 16
-- The ButtonFrameTemplate inset's offsets from the window top and bottom.
local INSET_TOP = 60
local INSET_BOTTOM = 26
-- The scroll frame's top offset inside the inset (it is anchored at inset
-- TOPLEFT 8, -78 in buildFrame).
local GRID_TOP = 78
-- The tallest the window may grow, as a fraction of the screen height.
local MAX_HEIGHT_FRACTION = 0.85

-- Narrowest window: the tabs row, search box and footer need about this
-- much width.
function UI.MinColumns()
    return MIN_COLUMNS
end

-- Widest window the player may drag to, in grid columns.
function UI.MaxWindowColumns()
    return MAX_WINDOW_COLUMNS
end

-- The original fixed window height, the floor for auto-height.
function UI.MinHeight()
    return FRAME_HEIGHT
end

-- Inverse of UI.WindowWidth, so WindowWidth(n) maps back to n. A width
-- that is not a number (or is NaN) is no measurement: the default columns.
function UI.ColumnsForWidth(width)
    if type(width) ~= "number" or width ~= width then
        return MAX_COLUMNS
    end
    local columns = math.floor((width - (SIDEBAR_WIDTH + 48)) / CELL_SIZE)
    if columns < MIN_COLUMNS then
        return MIN_COLUMNS
    end
    if columns > MAX_WINDOW_COLUMNS then
        return MAX_WINDOW_COLUMNS
    end
    return columns
end

-- Search box sizing. The widest the box may be, the narrowest that still
-- shows a useful query, the gap kept clear of the last view tab and the
-- margin kept between the box and the inset's right edge.
UI.SEARCH_MAX_WIDTH = 160
UI.SEARCH_MIN_WIDTH = 100
local SEARCH_TAB_GAP = 12
local SEARCH_RIGHT_INSET = 8

-- Width for the search box given the inset's right edge and the right edge
-- of the last view tab. A missing or NaN measurement is no measurement, so
-- the full width, the same fallback ColumnsForWidth uses.
function UI.SearchBoxWidth(insetRight, lastTabRight)
    if type(insetRight) ~= "number" or insetRight ~= insetRight
        or type(lastTabRight) ~= "number" or lastTabRight ~= lastTabRight then
        return UI.SEARCH_MAX_WIDTH
    end
    return math.max(UI.SEARCH_MIN_WIDTH,
        math.min(UI.SEARCH_MAX_WIDTH,
            insetRight - SEARCH_RIGHT_INSET - lastTabRight - SEARCH_TAB_GAP))
end

-- Everything in the window that is not the scrolling grid: the inset's
-- top and bottom margins and the scroll frame's top offset inside it.
function UI.WindowChromeHeight()
    return INSET_TOP + GRID_TOP + GRID_BOTTOM + INSET_BOTTOM
end

-- The window height that fits a view. contentHeight is the whole window
-- height wanted (chrome plus grid content); screenHeight caps it at
-- MAX_HEIGHT_FRACTION of the screen, floored. A missing or NaN
-- contentHeight counts as FRAME_HEIGHT; a missing, NaN or non-positive
-- screenHeight means no cap measurement, so FRAME_HEIGHT. The minimum
-- wins over the cap on a very small screen.
function UI.AutoHeight(contentHeight, screenHeight)
    if type(contentHeight) ~= "number" or contentHeight ~= contentHeight then
        contentHeight = FRAME_HEIGHT
    end
    if type(screenHeight) ~= "number" or screenHeight ~= screenHeight
        or screenHeight <= 0 then
        return FRAME_HEIGHT
    end
    local cap = math.floor(screenHeight * MAX_HEIGHT_FRACTION)
    return math.max(FRAME_HEIGHT, math.min(math.ceil(contentHeight), cap))
end

-- Tip shown on the resize grip.
UI.GRIP_TIP = "Drag to resize. Right-click to fit to contents."

-- True for a finite number: not NaN and not +/- math.huge.
local function isFinite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

-- A validated anchor record, or nil when the points are not anchor point
-- strings or the offsets are not finite numbers.
function UI.PlacementRecord(point, relPoint, x, y)
    if not Data.IsAnchorPoint(point) or not Data.IsAnchorPoint(relPoint) then
        return nil
    end
    if not isFinite(x) or not isFinite(y) then
        return nil
    end
    return { point = point, relPoint = relPoint, x = x, y = y }
end

-- The window size: a saved size always wins over auto-height. settings
-- may be any type; windowWidth and windowHeight are read only when it is
-- a table. Widths clamp to the allowed column range, heights to
-- FRAME_HEIGHT, and a valid screen measurement caps both, with the
-- minimum winning on a very small screen.
function UI.WindowSize(settings, screenWidth, screenHeight, contentHeight)
    local width, height
    if type(settings) == "table" then
        local savedWidth = settings.windowWidth
        if isFinite(savedWidth) and savedWidth > 0 then
            width = math.min(math.max(savedWidth,
                UI.WindowWidth(MIN_COLUMNS)),
                UI.WindowWidth(MAX_WINDOW_COLUMNS))
            if isFinite(screenWidth) and screenWidth > 0 then
                local cap = math.floor(screenWidth)
                width = math.max(UI.WindowWidth(MIN_COLUMNS),
                    math.min(width, cap))
            end
        end
        local savedHeight = settings.windowHeight
        if isFinite(savedHeight) and savedHeight > 0 then
            height = math.max(savedHeight, FRAME_HEIGHT)
            if isFinite(screenHeight) and screenHeight > 0 then
                local cap = math.floor(screenHeight)
                height = math.max(FRAME_HEIGHT, math.min(height, cap))
            end
        end
    end
    if width == nil then
        width = UI.WindowWidth(MAX_COLUMNS)
    end
    if height == nil then
        height = UI.AutoHeight(contentHeight, screenHeight)
    end
    return width, height
end

-- The window anchor: the saved position when it is a valid, on-screen
-- placement, otherwise the default. An off-screen or corrupted position
-- falls back to the default.
function UI.WindowPlacement(settings, screenWidth, screenHeight)
    if type(settings) == "table"
        and type(settings.windowPoint) == "table" then
        local p = settings.windowPoint
        local record = UI.PlacementRecord(p.point, p.relPoint, p.x, p.y)
        if record
            and (not (isFinite(screenWidth) and screenWidth > 0)
                or math.abs(record.x) <= screenWidth)
            and (not (isFinite(screenHeight) and screenHeight > 0)
                or math.abs(record.y) <= screenHeight) then
            return record
        end
    end
    return UI.WindowAnchor()
end

-- Where the window anchors: bottom right, where the default bags open.
function UI.WindowAnchor()
    return {
        point = "BOTTOMRIGHT",
        relPoint = "BOTTOMRIGHT",
        x = WINDOW_ANCHOR_X,
        y = WINDOW_ANCHOR_Y,
    }
end

-- The money row sits below the bag bar and the Auto-Sort button; the
-- account total is right-justified to the bag bar's right edge. There is
-- no slot-count line: the section titles carry the counts.
--
-- x is measured from the window's left edge and y from its bottom edge; each
-- piece is a { left, right, bottom, top } rectangle built from estimated text
-- sizes so layout decisions can be tested without a running client.
local FOOTER_MONEY_WIDTH = 150
local FOOTER_ACCOUNT_MONEY_WIDTH = 150
local FOOTER_LABEL_WIDTH = 55
local FOOTER_BAG_BAR_WIDTH = 200
local FOOTER_BAG_BAR_HEIGHT = 30
local FOOTER_SORT_WIDTH = 80
local FOOTER_SORT_HEIGHT = 22
local FOOTER_SORT_GAP = 8
-- The sort button's label and tooltip title.
UI.SORT_LABEL = "Auto-Sort"
UI.SORT_BUTTON_WIDTH = FOOTER_SORT_WIDTH
local FOOTER_TEXT_HEIGHT = 14
local FOOTER_ROW_GAP = 14
-- The money row's baseline sits low enough that the bag bar above it stays at 70 (42 + 14 text + 14 gap).
local FOOTER_MONEY_BOTTOM = 42
UI.FOOTER_ROW_GAP = FOOTER_ROW_GAP

function UI.FooterLayout(windowWidth)
    local money = {
        left = SIDEBAR_WIDTH + 16,
        bottom = FOOTER_MONEY_BOTTOM,
        right = SIDEBAR_WIDTH + 16 + FOOTER_MONEY_WIDTH,
        top = FOOTER_MONEY_BOTTOM + FOOTER_TEXT_HEIGHT,
    }
    local bagBar = {
        right = windowWidth - 14,
        bottom = money.top + FOOTER_ROW_GAP,
        left = windowWidth - 14 - FOOTER_BAG_BAR_WIDTH,
        top = money.top + FOOTER_ROW_GAP + FOOTER_BAG_BAR_HEIGHT,
    }
    local sort = {
        right = bagBar.left - FOOTER_SORT_GAP,
        left = bagBar.left - FOOTER_SORT_GAP - FOOTER_SORT_WIDTH,
        bottom = bagBar.bottom + 4,
        top = bagBar.bottom + 4 + FOOTER_SORT_HEIGHT,
    }
    local accountMoney = {
        right = bagBar.right,
        left = bagBar.right - FOOTER_ACCOUNT_MONEY_WIDTH,
        bottom = FOOTER_MONEY_BOTTOM,
        top = FOOTER_MONEY_BOTTOM + FOOTER_TEXT_HEIGHT,
    }
    local accountLabel = {
        right = accountMoney.left,
        left = accountMoney.left - FOOTER_LABEL_WIDTH,
        bottom = FOOTER_MONEY_BOTTOM,
        top = FOOTER_MONEY_BOTTOM + FOOTER_TEXT_HEIGHT,
    }
    return {
        money = money,
        accountLabel = accountLabel,
        accountMoney = accountMoney,
        bagBar = bagBar,
        sort = sort,
    }
end
-- centred in its cell; rows stay one button high.
function UI.GridPosition(index, perRow, size, stride, rowHeight)
    perRow = perRow or PER_ROW
    size = size or BUTTON_SIZE
    stride = stride or size
    rowHeight = rowHeight or size
    local row = math.floor((index - 1) / perRow)
    local column = (index - 1) % perRow
    return column * stride + (stride - size) / 2, -row * rowHeight
end

-- Message for the view's centre line, chosen by SectionState: how to
-- record a source never read, or "No mail"/"Empty" for a recorded source
-- with nothing in it. nil when items show or the view is not a single
-- source (the All view draws its sections instead).
local HOW_TO_RECORD = {
    Bags = "Log in on %s.",
    Bank = "Visit a banker on %s.",
    Mail = "Open a mailbox on %s.",
}

function UI.EmptyMessage(view, record, itemCount, name)
    if view ~= "Bags" and view ~= "Bank" and view ~= "Mail" then
        return nil
    end
    local state = UI.SectionState(view, record, itemCount)
    if state == "items" then
        return nil
    end
    if state == "empty" then
        return view == "Mail" and "No mail" or "Empty"
    end
    if type(name) ~= "string" then
        name = "this character"
    end
    return "Not recorded yet.\n" .. string.format(HOW_TO_RECORD[view], name)
end

-- Item level on the icon: armor and weapons only, minus the slots that
-- carry no meaningful level (bags, shirts, tabards, ignore-equip items)
-- and tools (fishing poles and miscellaneous weapons such as mining picks).
function UI.ShowsItemLevel(classID, equipLoc, subclassID)
    if classID ~= ITEM_CLASS_WEAPON and classID ~= ITEM_CLASS_ARMOR then
        return false
    end
    if classID == ITEM_CLASS_WEAPON and TOOL_WEAPON_SUBCLASSES[subclassID] then
        return false
    end
    return not NO_LEVEL_EQUIP_LOCS[equipLoc]
end

-- Poor quality is junk, the grey items the default bags mark with a coin.
function UI.IsJunk(quality)
    return quality == 0
end

-- A stack count's text on the icon and in tooltips: counts from a
-- thousand on go through the client's separator when it exists, read at
-- call time so tests can stub it; anything else stays plain.
function UI.CountText(count)
    if type(count) == "number" and count >= 1000
        and type(_G.BreakUpLargeNumbers) == "function" then
        return tostring(_G.BreakUpLargeNumbers(count))
    end
    return tostring(count)
end

-- Whether the stack count is too wide to print whole on the item
-- button's face: only a thousand and up.
function UI.AbbreviatesCount(count)
    return type(count) == "number" and count >= 1000
end

-- The search box's empty-state text: the example hint.
function UI.SearchHint()
    return "Search, try linen"
end

-- The grid's text when a search answers nothing: a non-empty query with
-- no results (or an unknown count) explains itself; anything else, an
-- empty query or matches, leaves the line blank.
function UI.SearchEmptyText(text, resultCount)
    if type(text) == "string" and text ~= ""
        and (resultCount == nil or resultCount == 0) then
        return "No items match"
    end
    return ""
end

-- The places search results group into, in display order; other `where`
-- values are ignored.
local SEARCH_PLACES = {
    { where = "bags", label = "Bags" },
    { where = "bank", label = "Bank" },
    { where = "mail", label = "Mail" },
}

-- Search results grouped into one section per place that holds any, in
-- the fixed SEARCH_PLACES order. Each entry carries the fields the grid
-- draws plus a tooltip line naming the place and the count.
function UI.SearchSections(results)
    if type(results) ~= "table" then
        return {}
    end
    local sections = {}
    for index = 1, #SEARCH_PLACES do
        local place = SEARCH_PLACES[index]
        local entries = {}
        for r = 1, #results do
            local result = results[r]
            if type(result) == "table" and result.where == place.where then
                entries[#entries + 1] = {
                    itemID = result.itemID,
                    count = result.count,
                    link = result.link,
                    -- The guid rides along so a drawn button can name the
                    -- character whose bags the item sits in; tooltip
                    -- advice must speak for that character, not the one
                    -- at the keyboard.
                    guid = result.guid,
                    tooltipLine = result.name .. " (" .. result.where
                        .. " " .. UI.CountText(result.count) .. ")",
                }
            end
        end
        -- Places with no results drop out, so the All-style stacking
        -- shows only places that answer the search.
        if #entries > 0 then
            sections[#sections + 1] = {
                where = place.where, label = place.label, entries = entries,
            }
        end
    end
    return sections
end

-- The "No items match" text must reflect what the grid draws, not the
-- raw result count, so it sums the entries actually shown per section.
function UI.SearchShownCount(sections)
    if type(sections) ~= "table" then
        return 0
    end
    local total = 0
    for i = 1, #sections do
        local section = sections[i]
        if type(section) == "table" and type(section.entries) == "table" then
            total = total + #section.entries
        end
    end
    return total
end

-- The character column sits at the window's left edge, so a tooltip
-- opened to the left lands outside the window instead of over the view
-- tabs.
function UI.RowTooltipAnchor()
    return "ANCHOR_LEFT"
end

-- The All view can stack at most these sections: bags, reagent bag,
-- keyring, bank, mail.
local MAX_SECTIONS = 5

function UI.MaxSections()
    return MAX_SECTIONS
end

-- Whether the keyring is hidden by the show keyring setting: the
-- default is on (keyring shown), so only an explicit false hides it.
-- Returns true when the setting table or the db are missing, meaning
-- the keyring stays shown; only a deliberate off hides it.
function UI.KeyringHidden()
    if type(ns.db) ~= "table" or type(ns.db.settings) ~= "table" then
        return false
    end
    return ns.db.settings.showKeyring == false
end

-- The All view's sections for a character record: one Bags section per
-- bag group with usable slot space in the record, then Bank and Mail.
-- A record with no usable groups (not a table, bagSlots missing or
-- empty) falls back to a single Bags section for the whole bags view.
function UI.AllSections(record)
    local sections = {}
    local bagSlots = type(record) == "table" and record.bagSlots or nil
    for index = 1, #BAGS_GROUPS do
        local name = BAGS_GROUPS[index]
        local hidden = name == "keyring" and UI.KeyringHidden()
        if not hidden then
            local slots = type(bagSlots) == "table" and bagSlots[name] or nil
            if type(slots) == "number" and slots > 0 then
                sections[#sections + 1] = {
                    view = "Bags", group = name, label = BAGS_LABELS[name],
                }
            end
        end
    end
    if #sections == 0 then
        sections[1] = { view = "Bags", group = nil, label = "Bags" }
    end
    sections[#sections + 1] = { view = "Bank", group = nil, label = "Bank" }
    sections[#sections + 1] = { view = "Mail", group = nil, label = "Mail" }
    return sections
end

-- The bag group names the Bags view draws, in display order, each
-- with usable slot space in the record. An empty list when the record
-- has no bagSlots table. The keyring is skipped when the setting hides it.
function UI.BagsViewGroups(record)
    local bagSlots = type(record) == "table" and record.bagSlots or nil
    if type(bagSlots) ~= "table" then
        return {}
    end
    local groups = {}
    for index = 1, #BAGS_GROUPS do
        local name = BAGS_GROUPS[index]
        if name == "keyring" and UI.KeyringHidden() then
            -- The keyring group drops out of the draw order.
        elseif type(bagSlots[name]) == "number" and bagSlots[name] > 0 then
            groups[#groups + 1] = name
        end
    end
    return groups
end

-- The sort acts on the logged-in character's real bags, never on a saved
-- view of another character, and the bank sort only works while the bank
-- is open, so the button hides otherwise.
function UI.SortAction(ctx)
    if type(ctx) ~= "table" then
        return { show = false, enabled = false, call = nil }
    end
    local show = ctx.isCurrent == true and ctx.searching ~= true
        and (ctx.view == "Bags"
            or (ctx.view == "Bank" and ctx.bankOpen == true))
    local call = nil
    if show then
        call = ctx.view == "Bags" and "SortBags" or "SortBankBags"
    end
    return {
        show = show,
        enabled = show and ctx.inCombat ~= true,
        call = call,
    }
end

-- What the sort button says it does.
function UI.SortTip(call)
    if call == "SortBags" then
        return "Sort the items in your bags."
    elseif call == "SortBankBags" then
        return "Sort the items in your bank."
    end
    return ""
end

-- Runs the context's sort through the container, called with a dot and
-- no arguments the way the Blizzard bag sort button calls
-- C_Container.SortBags(); nothing runs when the sort must not show or
-- the container lacks the function.
function UI.SortNow(ctx, container)
    local action = UI.SortAction(ctx)
    if action.show and action.enabled
        and type(container) == "table"
        and type(container[action.call]) == "function" then
        container[action.call]()
        return true
    end
    return false
end

-- "BoE" for gear whose slot reports it unbound; unknown (nil)
-- bound status never marks.
function UI.ShowsBoE(classID, equipLoc, unbound)
    return unbound == true and UI.ShowsItemLevel(classID, equipLoc, nil)
end

-- An item with no bind line must not read as BoE, and the save's
-- isBound==false alone cannot tell the two apart, so the mark needs the
-- bind type from the client's item data.
function UI.ShowsBoEMark(classID, equipLoc, unbound, bindType)
    local onEquip = (_G.Enum and _G.Enum.ItemBind and _G.Enum.ItemBind.OnEquip) or 2
    if type(bindType) ~= "number" or bindType ~= onEquip then
        return false
    end
    return UI.ShowsBoE(classID, equipLoc, unbound)
end

-- The client tracks new items only in the logged-in character's own bags:
-- bank and mail entries, and every other character's, are never checked.
-- Bag entries are the ones carrying a bag group.
function UI.ChecksNewItem(isCurrent, entry)
    return isCurrent == true and entry.inBags == true
        and type(entry.bag) == "number" and type(entry.slot) == "number"
end

-- A character row shows the first name and, under it, the surname; the
-- same parts Data.DisplayName joins.
function UI.SidebarRowText(record)
    local name = type(record) == "table" and record.name or nil
    if type(name) ~= "string" or name == "" then
        name = "Unknown"
    end
    local surname = type(record) == "table" and record.surname or nil
    if type(surname) ~= "string" or surname == "" then
        surname = nil
    end
    return name, surname
end

-- A row's top offset inside the column's scroll child.
function UI.SidebarRowOffset(index, rowHeight)
    return -(index - 1) * rowHeight
end

-- The SetVerticalScroll value that brings row index into view: 0 shows
-- the first row and the value grows downwards. A row already in view
-- keeps the current value; otherwise the list moves the least it can.
function UI.SidebarScrollFor(index, rowHeight, viewHeight, current)
    local top = (index - 1) * rowHeight
    local bottom = top + rowHeight
    if top < current then
        return top
    end
    if bottom > current + viewHeight then
        return math.max(bottom - viewHeight, 0)
    end
    return current
end

-- Move a region's left-side anchors right by dx and keep the rest, so a
-- template region keeps its right edge. ClearAllPoints drops every anchor,
-- so they are read first and set back.
function UI.ShiftLeftAnchors(region, dx)
    local points = {}
    for index = 1, numericGetter(region, "GetNumPoints") or 0 do
        local point, relativeTo, relativePoint, x, y = region:GetPoint(index)
        if string.find(point, "LEFT", 1, true) then
            x = x + dx
        end
        points[index] = { point, relativeTo, relativePoint, x, y }
    end
    region:ClearAllPoints()
    for index = 1, #points do
        region:SetPoint(unpack(points[index]))
    end
end

-- Number of empty slots for a bag group: total slots minus occupied slots.
-- Occupied is the number of raw entries in that group, never below 0.
function UI.EmptySlotCount(slots, occupied)
    if type(slots) ~= "number" or slots <= 0 then
        return 0
    end
    local occupied = type(occupied) == "number" and occupied or 0
    local empty = slots - occupied
    if empty < 0 then
        empty = 0
    end
    return empty
end

-- Whether a bag group is bag space: every group but the keyring.
function UI.IsBagSpace(group)
    return group ~= KEYRING_GROUP
end

-- Used and total slots in the bags: every bag group that is bag space, or
-- only group when given. nil, nil when the scan never recorded the bags'
-- sizes.
function UI.BagUsage(record, group)
    local bagSlots = type(record) == "table" and record.bagSlots or nil
    if type(bagSlots) ~= "table" or next(bagSlots) == nil then
        return nil, nil
    end
    local used, total = 0, 0
    local function counted(name)
        if group == nil then
            return UI.IsBagSpace(name)
        end
        return name == group
    end
    for name, slots in pairs(bagSlots) do
        if counted(name) then
            total = total + slots
        end
    end
    local bagItems = type(record.bagItems) == "table" and record.bagItems or {}
    for index = 1, #bagItems do
        local name = bagItems[index].group
        if bagSlots[name] and counted(name) then
            used = used + 1
        end
    end
    return used, total
end

-- Used and total slots across the bank tabs; nil, nil when the bank was
-- never recorded tab by tab.
function UI.BankUsage(record)
    local bankTabs = type(record) == "table" and record.bankTabs or nil
    if type(bankTabs) ~= "table" or next(bankTabs) == nil then
        return nil, nil
    end
    local used, total = 0, 0
    for _, tab in pairs(bankTabs) do
        total = total + (tab.slots or 0)
        used = used + (type(tab.items) == "table" and #tab.items or 0)
    end
    return used, total
end

-- "52/80", or nil when the total is unknown.
function UI.UsageText(used, total)
    if type(used) ~= "number" or type(total) ~= "number" then
        return nil
    end
    return used .. "/" .. total
end

-- The bag bar's entries, left to right: for each bag slot its bag ID and
-- what the save holds there ({ slots, itemID, link }), or no bag.
function UI.BagBarEntries(record)
    local containers = type(record) == "table" and record.bagContainers or nil
    local entries = {}
    for index = 1, #BAG_BAR_IDS do
        local bagID = BAG_BAR_IDS[index]
        local bag = type(containers) == "table" and containers[bagID] or nil
        entries[index] = { bagID = bagID, bag = bag }
    end
    return entries
end

-- A section title with its slot count after the label when one is known,
-- and the note (usually "Empty") after a separator when one is given.
function UI.SectionTitle(label, used, total, note)
    local text = label
    local usage = UI.UsageText(used, total)
    if usage then
        text = label .. "  " .. usage
    end
    if type(note) == "string" then
        text = text .. HEADER_SEPARATOR .. note
    end
    return text
end

-- A money line is worth drawing only for a real, positive amount: zero
-- reads as no money and nothing else counts as an amount at all.
function UI.ShowsMoney(copper)
    return type(copper) == "number" and copper > 0
end

-- Whether a single-source view draws its empty-slot grid under a small
-- "Empty" line: only for a recorded empty source with the setting strictly
-- on and recorded slots to draw. Mail has no grid and the All view draws
-- its sections, so both stay false.
function UI.ShowsEmptyGrid(view, record, state, showEmpty)
    if state ~= "empty" or showEmpty ~= true then
        return false
    end
    if view == "Bags" then
        local bagSlots = type(record) == "table" and record.bagSlots or nil
        return type(bagSlots) == "table" and next(bagSlots) ~= nil
    end
    if view == "Bank" then
        local bankTabs = type(record) == "table" and record.bankTabs or nil
        return type(bankTabs) == "table" and next(bankTabs) ~= nil
    end
    return false
end

-- Vertical layout for the All view's stacked sections. counts lists the item
-- count per section; each section is a title band followed by its grid, or,
-- for an empty section, one row of height for its empty line. Y offsets are
-- negative downwards from the top, like GridPosition. Sections are separated
-- by gap, with no trailing gap after the last one. Returns the per section
-- { titleY, gridY, height } list plus the total height of all sections.
function UI.SectionLayout(counts, perRow, size, titleHeight, gap)
    perRow = perRow or PER_ROW
    size = size or BUTTON_SIZE
    titleHeight = titleHeight or TITLE_HEIGHT
    gap = gap or SECTION_GAP
    local sections = {}
    local total = 0
    for index = 1, #counts do
        local count = counts[index] or 0
        local rows = count > 0 and math.ceil(count / perRow) or 1
        local height = titleHeight + rows * size
        sections[index] = {
            titleY = -total,
            gridY = -(total + titleHeight),
            height = height,
        }
        total = total + height
        if index < #counts then
            total = total + gap
        end
    end
    return sections, total
end

function UI.LastSeenText(record, isCurrent, dateFn)
    if isCurrent then
        return "now"
    end
    local lastSeen = (type(record) == "table" and record.lastSeen) or 0
    if lastSeen == 0 then
        return "never"
    end
    return dateFn(LAST_SEEN_FORMAT, lastSeen)
end

-- The line under the window title, the way Blizzard's Character window
-- names who you are looking at: "Level <level> <race> <className>", then
-- "  ·  <zone>" when a zone is stored. Missing parts are left out; with
-- only the class known the stored class name stands alone, and with
-- nothing known the line is empty.
function UI.HeaderText(record)
    if type(record) ~= "table" then
        return ""
    end
    local parts = {}
    if type(record.level) == "number" then
        parts[#parts + 1] = "Level " .. record.level
    end
    if type(record.race) == "string" and record.race ~= "" then
        parts[#parts + 1] = record.race
    end
    if type(record.className) == "string" and record.className ~= "" then
        parts[#parts + 1] = record.className
    end
    local text = table.concat(parts, " ")
    if text ~= "" and type(record.zone) == "string" and record.zone ~= "" then
        text = text .. HEADER_SEPARATOR .. record.zone
    end
    return text
end

-- How long ago a character was last seen, in words a list of characters
-- reads at a glance; the current character needs no stamp, and a missing
-- or zero stamp was never seen.
function UI.AgeText(lastSeen, isCurrent, now)
    if isCurrent then
        return "this character"
    end
    if type(lastSeen) ~= "number" or lastSeen <= 0 then
        return "not recorded yet"
    end
    local d = math.max(now - lastSeen, 0)
    if d < 60 then
        return "recorded just now"
    end
    if d < 3600 then
        return "recorded " .. math.floor(d / 60) .. " min ago"
    end
    if d < 86400 then
        return "recorded " .. math.floor(d / 3600) .. " h ago"
    end
    local days = math.floor(d / 86400)
    if days == 1 then
        return "recorded 1 day ago"
    end
    return "recorded " .. days .. " days ago"
end

-- One line for the window title area: the display name in its class
-- color, then the level and age in grey after a space-dot-space
-- separator, so a stale character still reads as one line. Empty with no
-- record.
function UI.HeaderLine(record, isCurrent, now, wrapClass, wrapGray)
    if type(record) ~= "table" then
        return ""
    end
    local rest = " · " .. UI.AgeText(record.lastSeen, isCurrent, now)
    if type(record.level) == "number" then
        rest = " · Level " .. record.level .. rest
    end
    return wrapClass(Data.DisplayName(record)) .. wrapGray(rest)
end

-- Whether a view's source was ever read on a character: the bags when the
-- save holds any bag slot or bag item, bank and mail by their seen flags.
-- Unknown views were never recorded.
function UI.IsRecorded(view, record)
    if type(record) ~= "table" then
        return false
    end
    if view == "Bags" then
        local bagSlots = type(record.bagSlots) == "table" and record.bagSlots or nil
        if bagSlots and next(bagSlots) ~= nil then
            return true
        end
        local bagItems = type(record.bagItems) == "table" and record.bagItems or nil
        return bagItems ~= nil and next(bagItems) ~= nil
    end
    if view == "Bank" then
        return record.bankSeen == true
    end
    if view == "Mail" then
        return record.mailSeen == true
    end
    return false
end

-- A view's state for its centre line: a source never read needs its how
-- line, a read-but-empty source its empty line, and items draw themselves.
function UI.SectionState(view, record, itemCount)
    if not UI.IsRecorded(view, record) then
        return "notrecorded"
    end
    if itemCount == nil or itemCount == 0 then
        return "empty"
    end
    return "items"
end

-- Where each overlay family anchors, for code that places overlays
-- without drawing them.
function UI.OverlayAnchors()
    return OVERLAY_ANCHORS
end

-- The view tabs in display order, each marked with whether it is the one
-- selected view.
function UI.TabList(selectedView)
    local tabs = {}
    for index, view in ipairs(VIEWS) do
        tabs[index] = {
            view = view, label = VIEW_LABELS[view], selected = view == selectedView,
        }
    end
    return tabs
end

-- The bag bar's notice when the scan never recorded the character's bags;
-- nil once bag containers exist.
function UI.BagBarNotice(record, name)
    local containers = type(record) == "table" and record.bagContainers or nil
    if type(containers) == "table" and next(containers) ~= nil then
        return nil
    end
    if type(name) ~= "string" then
        name = "this character"
    end
    -- The bags themselves were read before bag sizes were kept, so only
    -- the bar's containers are missing on such a save.
    if UI.IsRecorded("Bags", record) then
        return "Bag bar not recorded yet. Log in on " .. name .. "."
    end
    return "Not recorded yet. Log in on " .. name .. "."
end

-- The hover line with the zone a character was last in; nil when none is
-- saved, so the tooltip never shows a placeholder.
function UI.RowZoneLine(record)
    if type(record) == "table" and type(record.zone) == "string" and record.zone ~= "" then
        return "Zone: " .. record.zone
    end
    return nil
end

-- A sidebar row as two strings: nameText is the display name (name, plus
-- " " plus surname when there is one) in its class color, or grey when the
-- character has no data; suffixText is the level in " (level)" form and,
-- on the current character, a " (you)" marker, so the name can be clipped
-- without ever cutting the suffix.
function UI.SidebarRowLine(record, isCurrent, unrecorded, wrapClass, wrapGray)
    local name, surname = UI.SidebarRowText(record)
    local nameText = surname and name .. " " .. surname or name
    nameText = unrecorded and wrapGray(nameText) or wrapClass(nameText)
    local suffixText = ""
    if type(record) == "table" and type(record.level) == "number" then
        suffixText = suffixText .. wrapGray(" (" .. record.level .. ")")
    end
    if isCurrent then
        suffixText = suffixText .. wrapGray(" (you)")
    end
    return nameText, suffixText
end

-- The name is clipped to the room left after the level suffix, so the level
-- is never the part cut; an unmeasured name is treated as unbounded and an
-- unmeasured suffix as taking no room.
function UI.SidebarNameWidth(nameWidth, suffixWidth, available)
    if type(nameWidth) ~= "number" then
        nameWidth = math.huge
    end
    if type(suffixWidth) ~= "number" then
        suffixWidth = 0
    end
    return math.min(nameWidth, math.max(available - suffixWidth, 0))
end

-- A tooltip for a character with no data: what is missing and how to fix
-- it, in two lines.
function UI.UnrecordedTooltip(record)
    return "Not recorded yet",
        "Log in on " .. Data.DisplayName(record) .. " to record bags, bank and mail."
end

-- Item name for Data.Search: prefer the client's cached name, fall back to
-- the bracketed text in the link so search works before an item is cached.
local function nameOf(itemID, link)
    local name = C_Item.GetItemInfo(link or itemID)
    if name then
        return name
    end
    if link then
        return string.match(link, "%[(.-)%]")
    end
    return nil
end

-- Widget handles; everything is built by buildFrame on the first Toggle, so
-- loading this file never touches the client and tests can stub freely.
local frame
local grid
local scroll
local searchBox
local sortButton
local emptyText
local stateLine
local moneyFrame
local accountLabel
local accountMoneyFrame
local bagBarButtons = {}
-- The notice line along the bottom when the scan never recorded the bag
-- bar; it replaces the buttons instead of them.
local bagBarNotice
local tabButtons = {}
local headerText
local sidebarScroll
local sidebarChild
local sidebarRows = {}
local rowGuids = {}
local rowRecords = {}
-- Whether the row at this index lists a character known only through a
-- sibling save; rowOnEnter reads it for that row's how-to-record tooltip.
local rowUnrecorded = {}
-- Whether the grid being drawn is the logged-in character's own, the only
-- one whose new-item state the client knows.
local drawingCurrent = false
local itemButtons = {}
-- All view: one title FontString and one small empty line per section.
local sectionTitles = {}
local sectionEmptyLines = {}
-- The last note text the plan produced; it explains why a secure action
-- was held back instead of silently doing nothing.
local secureNote = ""
-- The note's FontString; buildFrame creates it, so nothing to write to
-- until the window exists.
local secureNoteLine
-- Whether a deferred plan must run again once combat ends.
local pendingAfterCombat = false
-- The view and layout the host's buttons are laid out for; nil when
-- nothing was placed through this window yet.
local securePlacedView

local selectedGuid
-- The interaction that opened the window (a mailbox, vendor or bank); nil
-- when the player opened it themselves.
local openedFor
-- A close requested while in combat, waiting for combat to end.
local pendingClose
local selectedEntry
-- Bags stays the default: it is always current, while bank and mail can be
-- older, so the combined All view is one click away rather than the start.
local selectedView = "Bags"
local searchText = ""
local refreshScheduled = false
-- True while the player is dragging the grip, so the automatic sizing does
-- not fight the drag.
local userSizing = false
-- The window size when a grip drag began; nil otherwise.
local sizingStartWidth
local sizingStartHeight
-- The resize grip; nil until the window is built.
local gripButton
-- A size change was requested while in combat and must run after it ends.
local pendingSize = false

-- Current view key; the All view is the default and the buttons change it.
function UI.SelectView(view)
    selectedView = view
    UI.Refresh()
end

function UI.SelectedView()
    return selectedView
end

-- Template helpers exist only in the client; skip them under fake frames.
local function optionalCall(fn, ...)
    if fn then
        return fn(...)
    end
    return nil
end

local function currentGuid()
    return UnitGUID and UnitGUID("player") or nil
end

-- A wrapper embedding text in the character's class color: the color code
-- travels inside the string, so a FontString set once carries it without a
-- SetTextColor call. The color is resolved per record, since every class
-- has its own.
local function classWrap(class)
    local color = C_ClassColor and C_ClassColor.GetClassColor
        and C_ClassColor.GetClassColor(class or "UNKNOWN")
    return function(text)
        if color and color.WrapTextInColorCode then
            return color:WrapTextInColorCode(text)
        end
        return text
    end
end

-- A wrapper in the game's disabled grey, for characters and ages with no
-- data behind them; the raw text when the client lacks the color object.
local function grayWrap(text)
    if _G.GRAY_FONT_COLOR and _G.GRAY_FONT_COLOR.WrapTextInColorCode then
        return _G.GRAY_FONT_COLOR:WrapTextInColorCode(text)
    end
    return text
end

-- Sibling addons' saves whose characters the column lists too. A nil save
-- is skipped rather than appended, so the list stays dense and ipairs-style
-- iteration in Data.KnownCharacters sees every entry.
local function siblingDBs()
    local list = {}
    if _G.MehloGearDB then
        list[#list + 1] = _G.MehloGearDB
    end
    if _G.MehloSkillsDB then
        list[#list + 1] = _G.MehloSkillsDB
    end
    return list
end

-- The client's wall clock, or 0 where it is absent, so age math in
-- the header line degrades to "not recorded yet" instead of erroring.
local function nowSeconds()
    if type(_G.time) == "function" then
        return _G.time()
    end
    return 0
end

local function clearSearch()
    searchText = ""
    if searchBox then
        searchBox:SetText("")
    end
end

-- One grid entry per occupied slot, in the order the scan read them, so
-- the grid shows the character's real slots: two stacks of the same item
-- are two buttons. When group is a string, only entries with that group
-- tag are included.
local function collectViewItems(record, view, group)
    local entries = record and record[VIEW_LISTS[view]] or nil
    local items = {}
    if type(entries) == "table" then
        for index = 1, #entries do
            local entry = entries[index]
            if group == nil or entry.group == group then
                local count = entry.count or 0
                if type(entry.itemID) == "number" and count > 0 then
                    items[#items + 1] = {
                        itemID = entry.itemID, count = count, link = entry.link,
                        bag = entry.bag, slot = entry.slot,
                        unbound = entry.isBound == false, inBags = entry.group ~= nil,
                    }
                end
            end
        end
    end
    return items
end

local function itemOnEnter(button)
    local tooltip = _G.GameTooltip
    if not tooltip or not button.itemID then
        return
    end
    local link = button.link
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    if link and (string.find(link, "|H", 1, true) or string.find(link, "|c", 1, true)) then
        tooltip:SetHyperlink(link)
    else
        tooltip:SetItemByID(button.itemID)
    end
    if button.tooltipLine then
        tooltip:AddLine(button.tooltipLine, 1, 1, 1, true)
    end
    tooltip:Show()
end

-- Exposed so tests can record the tooltip calls.
UI.ItemOnEnter = itemOnEnter

local function itemOnLeave()
    if _G.GameTooltip then
        _G.GameTooltip:Hide()
    end
end

-- ShowCooldown exists in the full addon; test loaders may load UI.lua
-- without Secure or with a stub lacking it, so the guard lives here and
-- the callers stay plain.
local function showCooldown(button, bag, slot)
    if ns.Secure and ns.Secure.ShowCooldown then
        ns.Secure.ShowCooldown(button, bag, slot)
    end
end

-- The pool grows on demand; buttons past the current list are hidden, not freed.
local function acquireItemButton(index)
    local button = itemButtons[index]
    if not button then
        button = CreateFrame("ItemButton", nil, grid)
        -- The plain ItemButton template has no cooldown child, so one is
        -- made here; it covers its parent like the template's own.
        button.Cooldown = CreateFrame("Cooldown", nil, button,
            "CooldownFrameTemplate")
        button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
        local slotFrame = button:CreateTexture(nil, "BACKGROUND")
        if not slotFrame:SetAtlas(SLOT_ATLAS) then
            slotFrame:SetTexture(SLOT_TEXTURE)
        end
        slotFrame:SetAllPoints(button)
        button:SetScript("OnEnter", itemOnEnter)
        button:SetScript("OnLeave", itemOnLeave)
        itemButtons[index] = button
    end
    return button
end

-- Draw or clear a button's overlays. info is nil for an empty or hidden
-- button, else { level, color, junk, boe, new }: the item level to print
-- (nil for none), its { r, g, b } quality color, and three flags. Regions
-- are made on first use and reused, so a pooled button never keeps a
-- previous item's marks.
function UI.ApplyOverlays(button, info)
    info = info or {}
    if info.level and not button.mehloLevel then
        button.mehloLevel = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        local anchor = OVERLAY_ANCHORS.level
        button.mehloLevel:SetPoint(anchor.point, button, anchor.point, anchor.x, anchor.y)
    end
    if button.mehloLevel then
        local color = info.color or { 1, 1, 1 }
        button.mehloLevel:SetText(info.level and tostring(info.level) or "")
        button.mehloLevel:SetTextColor(color[1], color[2], color[3])
    end
    if info.junk and not button.mehloJunk then
        button.mehloJunk = button:CreateTexture(nil, "OVERLAY")
        button.mehloJunk:SetTexture(JUNK_ICON)
        button.mehloJunk:SetSize(JUNK_ICON_SIZE, JUNK_ICON_SIZE)
        local anchor = OVERLAY_ANCHORS.junk
        button.mehloJunk:SetPoint(anchor.point, button, anchor.point, anchor.x, anchor.y)
    end
    if button.mehloJunk then
        button.mehloJunk:SetShown(info.junk == true)
    end
    if info.boe and not button.mehloBoE then
        button.mehloBoE = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        local anchor = OVERLAY_ANCHORS.boe
        button.mehloBoE:SetPoint(anchor.point, button, anchor.point, anchor.x, anchor.y)
        button.mehloBoE:SetTextColor(BOE_COLOR[1], BOE_COLOR[2], BOE_COLOR[3])
    end
    if button.mehloBoE then
        button.mehloBoE:SetText(info.boe and "BoE" or "")
    end
    if info.new and not button.mehloNew then
        button.mehloNew = button:CreateTexture(nil, "OVERLAY")
        button.mehloNew:SetAtlas(NEW_ITEM_ATLAS)
        button.mehloNew:SetBlendMode("ADD")
        button.mehloNew:SetAllPoints(button)
    end
    if button.mehloNew then
        button.mehloNew:SetShown(info.new == true)
    end
end

-- Overlay values for one grid entry, read from the client's item data.
-- Anything the client has not cached yet reads as nil and draws nothing;
-- the item load event redraws the grid once it arrives.
local function overlayInfo(entry, quality)
    local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(entry.itemID)
    local info = { junk = UI.IsJunk(quality) }
    if UI.ShowsItemLevel(classID, equipLoc, subclassID) and C_Item.GetDetailedItemLevelInfo then
        info.level = C_Item.GetDetailedItemLevelInfo(entry.link or entry.itemID)
        if quality and C_Item.GetItemQualityColor then
            local r, g, b = C_Item.GetItemQualityColor(quality)
            info.color = { r, g, b }
        end
    end
    local bindType = select(14, C_Item.GetItemInfo(entry.link or entry.itemID))
    info.boe = UI.ShowsBoEMark(classID, equipLoc, entry.unbound, bindType)
    if UI.ChecksNewItem(drawingCurrent, entry)
        and C_NewItems and C_NewItems.IsNewItem then
        info.new = C_NewItems.IsNewItem(entry.bag, entry.slot) == true
    end
    return info
end

-- Hide and clear every pooled button from index on.
local function hideItemButtonsFrom(index)
    for slot = index, #itemButtons do
        local button = itemButtons[slot]
        button.itemID = nil
        button.link = nil
        -- A hidden pooled button belongs to no character, so a reused
        -- one cannot name a holder its next entry never had.
        button.holderGUID = nil
        button.tooltipLine = nil
        UI.ApplyOverlays(button, nil)
        showCooldown(button)
        button:Hide()
    end
end

-- Blank the All view's section titles and empty lines; the flat grids own
-- the whole scroll child.
local function clearSections()
    for index = 1, #sectionTitles do
        sectionTitles[index]:SetText("")
        sectionEmptyLines[index]:SetText("")
    end
end

-- Grey for a source never read, plain for everything else.
local function stateColor(state)
    local gray = _G.GRAY_FONT_COLOR
    if state == "notrecorded" and gray and gray.GetRGB then
        return gray:GetRGB()
    end
    return 1, 1, 1
end

-- Set a state line's text and color together.
local function setStateText(fontString, text, state)
    fontString:SetText(text)
    fontString:SetTextColor(stateColor(state))
end

-- Draw entries into the shared pool starting at pool index startIndex; pool
-- indexes keep growing across sections. offsetY shifts the whole grid
-- downwards inside the scroll child and is negative, like GridPosition.
-- Returns the next free pool index.
local function drawItemButtons(entries, startIndex, offsetY, columns, stride)
    for localIndex = 1, #entries do
        local button = acquireItemButton(startIndex + localIndex)
        local entry = entries[localIndex]
        local _, _, _, _, icon = C_Item.GetItemInfoInstant(entry.itemID)
        local _, link, quality = C_Item.GetItemInfo(entry.link or entry.itemID)
        SetItemButtonTexture(button, icon)
        -- Abbreviate wide stack counts, so 10000 reads "10.0k" and fits.
        SetItemButtonCount(button, entry.count or 1, UI.AbbreviatesCount(entry.count))
        -- A nil quality clears the border a reused button may still carry.
        optionalCall(SetItemButtonQuality, button, quality, entry.link or link)
        if not entry.link and link then
            entry.link = link
        end
        UI.ApplyOverlays(button, overlayInfo(entry, quality))
        -- Own bag entries read the live cooldown; pooled buttons are
        -- reused, so every other entry must drop any old sweep.
        if UI.ChecksNewItem(drawingCurrent, entry) then
            showCooldown(button, entry.bag, entry.slot)
        else
            showCooldown(button)
        end
        button.itemID = entry.itemID
        button.link = entry.link
        -- The holder is the character whose bags the entry came from;
        -- tooltip advice must speak for that character, not the one at
        -- the keyboard. selectedEntry (declared above) is the fallback
        -- for entries that carry no guid of their own.
        button.holderGUID = entry.guid or (selectedEntry and selectedEntry.guid) or nil
        button.tooltipLine = entry.tooltipLine
        local x, y = UI.GridPosition(localIndex, columns, BUTTON_SIZE, stride, CELL_SIZE)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", grid, "TOPLEFT", x, y + (offsetY or 0))
        button:Show()
    end
    return startIndex + #entries
end

-- Draw empty slot buttons: no icon, no count, no quality, no item fields.
-- count is the number of empty buttons to draw. itemCount is the number of
-- regular items already drawn in this section, so empty buttons start after
-- them in the grid. Returns the next free pool index.
local function drawEmptyButtons(count, startIndex, offsetY, columns, stride, itemCount)
    itemCount = itemCount or 0
    for localIndex = 1, count do
        local button = acquireItemButton(startIndex + localIndex)
        SetItemButtonTexture(button, nil)
        SetItemButtonCount(button, 0)
        optionalCall(SetItemButtonQuality, button, nil)
        UI.ApplyOverlays(button, nil)
        showCooldown(button)
        button.itemID = nil
        button.link = nil
        -- An empty slot holds no item, so it names no holder either.
        button.holderGUID = nil
        button.tooltipLine = nil
        local x, y = UI.GridPosition(itemCount + localIndex, columns, BUTTON_SIZE, stride, CELL_SIZE)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", grid, "TOPLEFT", x, y + (offsetY or 0))
        button:Show()
    end
    return startIndex + count
end

-- Flat grid for one view or for search results.
local function gridColumns()
    return UI.GridColumns(scroll and numericGetter(scroll, "GetWidth"), CELL_SIZE,
        UI.ColumnsForWidth(frame and numericGetter(frame, "GetWidth")))
end

local function showItemButtons(entries)
    clearSections()
    local columns, stride = gridColumns()
    hideItemButtonsFrom(drawItemButtons(entries, 0, 0, columns, stride) + 1)
    local rows = math.ceil(math.max(#entries, 1) / columns)
    grid:SetSize(columns * stride, rows * CELL_SIZE)
end

-- The Bags view: titled sections for each bag group that has slots.
-- When bagSlots is missing (old saved data), falls back to one untitled
-- flat grid of all items.
local function showBagsSections(record)
    local bagSlots = type(record) == "table" and record.bagSlots or nil
    if not bagSlots or next(bagSlots) == nil then
        showItemButtons(collectViewItems(record, "Bags"))
        return
    end
    -- Blank every pooled title and empty line first: switching from the All
    -- view leaves titles such as "Bank  12/48" in the pool, and the Bags
    -- view must not display leftover titles for sections it never draws.
    clearSections()
    local groups = UI.BagsViewGroups(record)
    local counts = {}
    local items = {}
    local emptyCounts = {}
    local showEmpty = type(ns.db) == "table" and ns.db.settings and ns.db.settings.showEmpty
    for _, name in ipairs(groups) do
        local slots = bagSlots[name]
        local groupItems = collectViewItems(record, "Bags", name)
        items[#items + 1] = groupItems
        if showEmpty and UI.IsBagSpace(name) then
            local occupied = 0
            local bagItems = record.bagItems or {}
            for i = 1, #bagItems do
                if bagItems[i].group == name then
                    occupied = occupied + 1
                end
            end
            local empty = UI.EmptySlotCount(slots, occupied)
            emptyCounts[#emptyCounts + 1] = empty
            -- Include empty buttons in the section's item count so the
            -- grid layout has room for them.
            counts[#counts + 1] = #groupItems + empty
        else
            emptyCounts[#emptyCounts + 1] = 0
            counts[#counts + 1] = #groupItems
        end
    end
    local columns, stride = gridColumns()
    local layout, totalHeight = UI.SectionLayout(counts, columns, CELL_SIZE, TITLE_HEIGHT, SECTION_GAP)
    local nextIndex = 0
    for index, name in ipairs(groups) do
        local place = layout[index]
        local title = sectionTitles[index]
        title:SetText(UI.SectionTitle(BAGS_LABELS[name] or name, UI.BagUsage(record, name)))
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, place.titleY)
        local line = sectionEmptyLines[index]
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, place.gridY)
        if counts[index] > 0 then
            line:SetText("")
            nextIndex = drawItemButtons(items[index], nextIndex, place.gridY, columns, stride)
        else
            line:SetTextColor(1, 1, 1)
            line:SetText(EMPTY_FALLBACK)
        end
        -- Append empty slot buttons to this section, after the items.
        if emptyCounts[index] > 0 then
            nextIndex = drawEmptyButtons(emptyCounts[index], nextIndex, place.gridY, columns, stride, #items[index])
        end
    end
    hideItemButtonsFrom(nextIndex + 1)
    grid:SetSize(columns * stride, totalHeight)
end

-- The Bank view: one titled section for the whole bank, like the Bags
-- sections. With showEmpty, the empty slots of every bank tab follow the
-- items. Bank tabs can number up to nine, more than the section title
-- pool holds, so the tabs get no titled sections of their own; the whole
-- bank shares one title.
local function showBankSections(record)
    local items = collectViewItems(record, "Bank")
    local empty = 0
    local showEmpty = type(ns.db) == "table" and ns.db.settings and ns.db.settings.showEmpty
    local bankTabs = type(record) == "table" and record.bankTabs or nil
    if showEmpty and type(bankTabs) == "table" then
        for _, tab in pairs(bankTabs) do
            local occupied = type(tab.items) == "table" and #tab.items or 0
            empty = empty + UI.EmptySlotCount(tab.slots or 0, occupied)
        end
    end
    local columns, stride = gridColumns()
    local layout, totalHeight = UI.SectionLayout({ #items + empty }, columns, CELL_SIZE, TITLE_HEIGHT, SECTION_GAP)
    clearSections()
    local title = sectionTitles[1]
    title:SetText(UI.SectionTitle("Bank", UI.BankUsage(record)))
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, layout[1].titleY)
    local nextIndex = drawItemButtons(items, 0, layout[1].gridY, columns, stride)
    if empty > 0 then
        nextIndex = drawEmptyButtons(empty, nextIndex, layout[1].gridY, columns, stride, #items)
    end
    hideItemButtonsFrom(nextIndex + 1)
    grid:SetSize(columns * stride, totalHeight)
end

-- The All view: titled Bags/Bank/Mail sections stacked vertically inside the
-- scroll child, sharing one item button pool. Empty sections show their
-- placeholder line instead of a grid. Each Bags section follows the
-- Bags view's groups (bags, reagent, keyring). With showEmpty, a Bags
-- section appends the empty slots of its group and the Bank section the
-- empty slots of every bank tab; Mail has no empty slots.
-- The All view's section counts: each bag group on its own, the bank's
-- tabs; mail has no slots.
local function sectionUsage(section, record)
    if section.view == "Bags" then
        return UI.BagUsage(record, section.group)
    elseif section.view == "Bank" then
        return UI.BankUsage(record)
    end
    return nil, nil
end

-- A bag group the client reports now takes the live buttons; any other
-- keeps its saved section. The All view's saved Bags sections swap for
-- the live groups in the same display order, and the Bank section goes
-- live while the bank is open.
local function mergeLiveSections(saved, liveGroups)
    local merged = {}
    local liveByName = {}
    for _, group in ipairs(liveGroups) do
        liveByName[group.group] = group
    end
    local bagsCount = 0
    for _, name in ipairs(BAGS_GROUPS) do
        local live = liveByName[name]
        if live then
            merged[#merged + 1] = {
                view = "Bags", group = name, label = BAGS_LABELS[name], live = live,
            }
            bagsCount = bagsCount + 1
        else
            for _, section in ipairs(saved) do
                if section.view == "Bags" and section.group == name then
                    merged[#merged + 1] = section
                    bagsCount = bagsCount + 1
                end
            end
        end
    end
    if bagsCount == 0 then
        for _, section in ipairs(saved) do
            if section.view == "Bags" and section.group == nil then
                merged[#merged + 1] = section
                bagsCount = bagsCount + 1
            end
        end
    end
    for _, section in ipairs(saved) do
        if section.view ~= "Bags" then
            if section.view == "Bank" then
                section.live = liveByName.bank
            end
            merged[#merged + 1] = section
        end
    end
    return merged
end

local function showAllSections(record, liveGroups)
    local counts = {}
    local items = {}
    local emptyCounts = {}
    local sections = UI.AllSections(record)
    if liveGroups then
        sections = mergeLiveSections(sections, liveGroups)
    end
    -- Blank every pooled title and empty line first: the bank section can
    -- appear or disappear between draws, so a title for a section that is
    -- no longer drawn must not linger.
    clearSections()
    for index, section in ipairs(sections) do
        items[index] = collectViewItems(record, section.view, section.group)
        counts[index] = #items[index]
        emptyCounts[index] = 0
    end
    local showEmpty = type(ns.db) == "table" and ns.db.settings and ns.db.settings.showEmpty
    if showEmpty then
        -- Bags: the empty slots of each section's bag group; occupied is
        -- the number of raw bagItems entries tagged with that group.
        local bagSlots = type(record) == "table" and record.bagSlots or nil
        local bagItems = type(record) == "table" and record.bagItems or nil
        for index, section in ipairs(sections) do
            if section.view == "Bags" then
                if section.group == nil then
                    -- A whole-bags section sums over every bag group with
                    -- bag space.
                    if type(bagSlots) == "table" then
                        for name, slots in pairs(bagSlots) do
                            local occupied = 0
                            if not UI.IsBagSpace(name) then
                                slots = 0
                            end
                            if type(bagItems) == "table" then
                                for i = 1, #bagItems do
                                    if bagItems[i].group == name then
                                        occupied = occupied + 1
                                    end
                                end
                            end
                            emptyCounts[index] = emptyCounts[index]
                                + UI.EmptySlotCount(slots, occupied)
                        end
                    end
                elseif UI.IsBagSpace(section.group) then
                    -- Keyring has no empty slot count.
                    local slots = bagSlots and bagSlots[section.group] or nil
                    local occupied = 0
                    if type(bagItems) == "table" then
                        for i = 1, #bagItems do
                            if bagItems[i].group == section.group then
                                occupied = occupied + 1
                            end
                        end
                    end
                    emptyCounts[index] = emptyCounts[index]
                        + UI.EmptySlotCount(slots or 0, occupied)
                end
            elseif section.view == "Bank" then
                -- Bank: the empty slots of every bank tab.
                local bankTabs = type(record) == "table" and record.bankTabs or nil
                if type(bankTabs) == "table" then
                    for _, tab in pairs(bankTabs) do
                        local occupied = type(tab.items) == "table" and #tab.items or 0
                        emptyCounts[index] = emptyCounts[index]
                            + UI.EmptySlotCount(tab.slots or 0, occupied)
                    end
                end
            end
        end
    end
    for index = 1, #emptyCounts do
        if sections[index].live then
            -- Live counts come straight from the client: no saved empty
            -- slots and no "not recorded" state can apply.
            counts[index] = sections[index].live.total
            emptyCounts[index] = 0
        else
            -- A section with no items draws no empty slots: its placeholder
            -- line owns the section's single row. Only an unrecorded section
            -- loses them this way; a recorded empty one keeps its slots, since
            -- counts then includes them and the grid draws.
            if counts[index] == 0
                and UI.SectionState(sections[index].view, record, 0) ~= "empty" then
                emptyCounts[index] = 0
            end
            -- Include empty buttons in the section's item count so the grid
            -- layout has room for them.
            counts[index] = counts[index] + emptyCounts[index]
        end
    end
    local columns, stride = gridColumns()
    local layout, totalHeight = UI.SectionLayout(counts, columns, CELL_SIZE, TITLE_HEIGHT, SECTION_GAP)
    local nextIndex = 0
    local positions = {}
    for index, section in ipairs(sections) do
        local place = layout[index]
        local title = sectionTitles[index]
        -- A recorded empty section keeps its slots in counts but has no
        -- items, so its title carries the "Empty" note.
        local used, total = sectionUsage(section, record)
        local note = (#items[index] == 0 and counts[index] > 0) and "Empty" or nil
        title:SetText(UI.SectionTitle(section.label, used, total, note))
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, place.titleY)
        local line = sectionEmptyLines[index]
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, place.gridY)
        if section.live then
            -- The host's live buttons own this section's slots: the pool
            -- draws nothing here, but the host's cells sit at the same
            -- grid positions a view-only section would use.
            line:SetText("")
            for slot = 1, section.live.total do
                local x, y = UI.GridPosition(slot, columns, BUTTON_SIZE, stride, CELL_SIZE)
                positions[#positions + 1] = { x = x, y = y + place.gridY }
            end
        elseif counts[index] > 0 then
            line:SetText("")
            -- Back to plain: a line may have been grey while the section
            -- was unrecorded on the previous draw.
            line:SetTextColor(1, 1, 1)
            nextIndex = drawItemButtons(items[index], nextIndex, place.gridY, columns, stride)
            -- Append this section's empty slot buttons, after the items.
            if emptyCounts[index] > 0 then
                nextIndex = drawEmptyButtons(emptyCounts[index], nextIndex, place.gridY,
                    columns, stride, #items[index])
            end
        else
            local state = UI.SectionState(section.view, record, counts[index])
            setStateText(line, UI.EmptyMessage(section.view, record, counts[index],
                Data.DisplayName(record)) or EMPTY_FALLBACK, state)
        end
    end
    hideItemButtonsFrom(nextIndex + 1)
    grid:SetSize(columns * stride, totalHeight)
    return positions
end

-- Search results: titled sections, one per place that holds matches,
-- stacked like the All view. The pool holds three titles, matching the
-- three places a search can answer.
local function showSearchSections(sections)
    if #sections == 0 then
        showItemButtons({})
        return
    end
    local counts = {}
    for index = 1, #sections do
        counts[index] = #sections[index].entries
    end
    local columns, stride = gridColumns()
    local layout, totalHeight = UI.SectionLayout(counts, columns, CELL_SIZE, TITLE_HEIGHT, SECTION_GAP)
    -- Blank every title first: a reused pool slot may still show the
    -- previous draw's label.
    clearSections()
    local nextIndex = 0
    for index = 1, #sections do
        local section = sections[index]
        local place = layout[index]
        local title = sectionTitles[index]
        title:SetText(section.label)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, place.titleY)
        nextIndex = drawItemButtons(section.entries, nextIndex, place.gridY, columns, stride)
    end
    hideItemButtonsFrom(nextIndex + 1)
    grid:SetSize(columns * stride, totalHeight)
end

-- Hovering a character row: for a character with data, the full display
-- name in the class color and the last seen stamp under it; for a
-- sibling-only one, what is missing and how to record it.
local function rowOnEnter(row)
    local tooltip = _G.GameTooltip
    local record = rowRecords[row.index]
    if not tooltip or not record then
        return
    end
    if rowUnrecorded[row.index] then
        local first, second = UI.UnrecordedTooltip(record)
        tooltip:SetOwner(row, UI.RowTooltipAnchor())
        tooltip:AddLine(Data.DisplayName(record))
        tooltip:AddLine(first, 0.5, 0.5, 0.5, true)
        tooltip:AddLine(second, 1, 1, 1, true)
        tooltip:Show()
        return
    end
    local name = Data.DisplayName(record)
    local color = C_ClassColor and C_ClassColor.GetClassColor
        and C_ClassColor.GetClassColor(record.class or "UNKNOWN")
    if color and color.WrapTextInColorCode then
        name = color:WrapTextInColorCode(name)
    end
    tooltip:SetOwner(row, UI.RowTooltipAnchor())
    tooltip:AddLine(name)
    local isCurrent = rowGuids[row.index] ~= nil and rowGuids[row.index] == currentGuid()
    tooltip:AddLine("Last seen: " .. UI.LastSeenText(record, isCurrent, date), 1, 1, 1, true)
    local zoneLine = UI.RowZoneLine(record)
    if zoneLine then
        tooltip:AddLine(zoneLine, 1, 1, 1, true)
    end
    tooltip:Show()
end

-- Exposed so tests can record the tooltip calls.
UI.RowOnEnter = rowOnEnter

local function rowOnClick(row)
    local guid = rowGuids[row.index]
    if guid then
        selectedGuid = guid
        clearSearch()
        UI.Refresh()
    end
end

-- One row per character: a class icon plus a name line and the level
-- suffix after it, anchored from the left, so a name too long for the
-- column ends in "..." instead of running out.
local function ensureSidebarRows(count)
    for index = #sidebarRows + 1, count do
        local row = CreateFrame("Button", nil, sidebarChild)
        row.index = index
        row:SetHeight(SIDEBAR_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", sidebarChild, "TOPLEFT", 0, UI.SidebarRowOffset(index, SIDEBAR_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", sidebarChild, "TOPRIGHT", 0, UI.SidebarRowOffset(index, SIDEBAR_ROW_HEIGHT))
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local selected = row:CreateTexture(nil, "BACKGROUND")
        selected:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        selected:SetBlendMode("ADD")
        selected:SetAllPoints(row)
        selected:Hide()
        row.selected = selected
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
        icon:SetPoint("LEFT", row, "LEFT", SIDEBAR_PAD, 0)
        row.icon = icon
        local textLeft = SIDEBAR_PAD + SIDEBAR_ICON_SIZE + SIDEBAR_PAD
        -- Two FontStrings per row: Highlight shows embedded color codes,
        -- so the class color and the grey travel inside the text. The
        -- name clips to "..." when it runs out of room; the level suffix
        -- trails the name and is never clipped.
        local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        name:SetMaxLines(1)
        name:SetPoint("LEFT", row, "LEFT", textLeft, 0)
        row.nameLine = name
        local level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        level:SetJustifyH("LEFT")
        level:SetWordWrap(false)
        level:SetMaxLines(1)
        level:SetPoint("LEFT", name, "RIGHT", 0, 0)
        row.levelLine = level
        row.textLeft = textLeft
        row:SetScript("OnClick", rowOnClick)
        row:SetScript("OnEnter", rowOnEnter)
        row:SetScript("OnLeave", itemOnLeave)
        sidebarRows[index] = row
    end
end

local function selectedIndexIn(characters)
    for index, entry in ipairs(characters) do
        if entry.guid == selectedGuid then
            return index
        end
    end
    local guid = currentGuid()
    for index, entry in ipairs(characters) do
        if entry.guid == guid then
            return index
        end
    end
    if #characters > 0 then
        return 1
    end
    return nil
end

-- Pure: one entry per live bag group, each shaped as
-- { group = "bags", bags = { { bag = id, slots = n }, ... }, total = n }.
-- Bags with 0 slots drop out and groups whose total is 0 drop out, so the
-- plan never names an empty pool.
function UI.LiveGroups(view, slotsFn, showKeyring)
    local names = {}
    if ns.Secure == nil then
        return names
    end
    if view == "Bags" then
        names[1] = "bags"
        names[2] = "reagent"
        -- Strict == true because the caller's value can be any type and
        -- only a deliberate show must reveal the keyring. The display
        -- only setting hides it when the player chose to turn it off.
        if showKeyring == true and not UI.KeyringHidden() then
            names[3] = "keyring"
        end
    elseif view == "Bank" then
        names[1] = "bank"
    else
        return {}
    end
    local groups = {}
    for _, name in ipairs(names) do
        local bags = {}
        local total = 0
        for _, bagID in ipairs(ns.Secure.BagIDs(name)) do
            local slots = ns.Secure.PoolSize(slotsFn and slotsFn(bagID) or nil)
            if slots > 0 then
                bags[#bags + 1] = { bag = bagID, slots = slots }
                total = total + slots
            end
        end
        if total > 0 then
            groups[#groups + 1] = { group = name, bags = bags, total = total }
        end
    end
    return groups
end

function UI.SecureNote()
    return secureNote
end

local function setSecureNote(text)
    secureNote = text or ""
    if secureNoteLine then
        secureNoteLine:SetText(secureNote)
    end
end

local function inCombat()
    return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() == true
end

-- True when a measured size is within half a pixel of the wanted one. The
-- client reports sizes with rounding error, and an exact compare would
-- re-apply the size on every refresh.
local function sameSize(measured, wanted)
    return type(measured) == "number" and math.abs(measured - wanted) < 0.5
end

-- Sets the window to its wanted size: the saved size when the player chose
-- one, otherwise the height that fits the shown view. Never in combat: the
-- request is remembered and runs from OnCombatEnd. Skipped while the player
-- is dragging the grip.
function UI.ApplyWindowSize()
    if not frame or userSizing then
        return
    end
    if inCombat() then
        pendingSize = true
        return
    end
    pendingSize = false
    local settings = type(ns.db) == "table" and ns.db.settings or nil
    local gridHeight = grid and numericGetter(grid, "GetHeight")
    local content = gridHeight and (UI.WindowChromeHeight() + gridHeight) or nil
    local width, height = UI.WindowSize(settings,
        _G.UIParent and numericGetter(_G.UIParent, "GetWidth") or nil,
        _G.UIParent and numericGetter(_G.UIParent, "GetHeight") or nil,
        content)
    if sameSize(numericGetter(frame, "GetWidth"), width)
        and sameSize(numericGetter(frame, "GetHeight"), height) then
        return
    end
    frame:SetSize(width, height)
end

-- Remember where the player put the window. Only a placement relative to
-- the screen is saved; anything else keeps the default next time.
function UI.SavePlacement()
    if not frame or type(ns.db) ~= "table" or type(ns.db.settings) ~= "table" then
        return
    end
    local point, relativeTo, relPoint, x, y = frame:GetPoint(1)
    if relativeTo ~= nil and relativeTo ~= _G.UIParent then
        return
    end
    ns.db.settings.windowPoint = UI.PlacementRecord(point, relPoint, x, y)
end

local function liveSlots(bagID)
    local container = _G.C_Container
    local getter = container and container.GetContainerNumSlots
    if not getter then
        return nil
    end
    return getter(bagID)
end

local function keyringShown()
    local actionBar = _G.C_ActionBar
    local shouldShow = actionBar and actionBar.ShouldShowKeyring
    return shouldShow ~= nil and shouldShow() == true
end

-- The live groups for the selected view. The All view draws the Bags
-- view's groups, plus the bank's while the bank is open.
local function liveGroupsForView()
    if selectedView ~= "all" then
        return UI.LiveGroups(selectedView, liveSlots, keyringShown())
    end
    local groups = UI.LiveGroups("Bags", liveSlots, keyringShown())
    if ns.Scan and ns.Scan.IsBankOpen and ns.Scan.IsBankOpen() then
        for _, group in ipairs(UI.LiveGroups("Bank", liveSlots, false)) do
            groups[#groups + 1] = group
        end
    end
    return groups
end

-- A key naming the layout the secure host is placed in: the All view
-- gains a bank section while the bank is open, so its layout differs.
local function layoutKey(groups)
    if selectedView == "all" then
        for _, group in ipairs(groups) do
            if group.group == "bank" then
                return "all+bank"
            end
        end
    end
    return selectedView
end

-- The plan for the current refresh without drawing anything: what the
-- secure layer may do, the note explaining a held back action, and the
-- live bag groups a secure pass would draw.
local function currentPlan()
    if ns.Secure == nil or not ns.Secure.Available() then
        return "view", nil, {}
    end
    -- Resolve the selection the same way refreshCharacters does, minus
    -- every draw and sidebar write.
    local characters = Data.KnownCharacters(ns.db, siblingDBs())
    local entry = characters[selectedIndexIn(characters) or 0]
    local isCurrent = entry ~= nil and entry.guid == currentGuid()
    local kind = ns.Secure.ButtonKind({
        isCurrent = isCurrent,
        view = selectedView,
        bankOpen = ns.Scan and ns.Scan.IsBankOpen and ns.Scan.IsBankOpen() or false,
        searching = searchText ~= "",
    })
    local groups = {}
    if kind == "secure" then
        groups = liveGroupsForView()
        if #groups == 0 then
            -- Nothing live to draw yet, so a secure pass has no work.
            kind = "view"
        end
    end
    -- Fill never repositions buttons, so a live view switch over a shown
    -- host laid out for another view (or layout) would keep the old
    -- layout on screen; deferring the plan holds the switch until combat
    -- can re-place. A nil placed view means nothing was placed through
    -- this window, so it never blocks.
    if kind == "secure" and inCombat() and ns.Secure.HostShown()
        and securePlacedView ~= nil and securePlacedView ~= layoutKey(groups) then
        kind = "view"
    end
    local action, note = ns.Secure.Plan(kind, inCombat(), ns.Secure.HostShown())
    return action, note, groups
end

-- What the sort command needs to know right now: which character's view is
-- shown, which view it is, whether the bank is open, and whether a search
-- or combat blocks the sort.
local function sortContext()
    return {
        isCurrent = selectedEntry ~= nil and selectedEntry.guid == currentGuid(),
        view = selectedView,
        bankOpen = ns.Scan ~= nil and ns.Scan.IsBankOpen ~= nil and ns.Scan.IsBankOpen() or false,
        searching = searchText ~= "",
        inCombat = inCombat(),
    }
end

-- Fill the character column. A refresh never scrolls it: the scroll frame
-- keeps its own offset, so a click or a wheel scroll stays where it is.
local function refreshCharacters()
    local characters = Data.KnownCharacters(ns.db, siblingDBs())
    ensureSidebarRows(#characters)

    -- Default to the current character, then to the first one listed.
    local selectedIndex = selectedIndexIn(characters)
    selectedEntry = selectedIndex and characters[selectedIndex] or nil
    if selectedEntry then
        selectedGuid = selectedEntry.guid
    end

    for index, entry in ipairs(characters) do
        local row = sidebarRows[index]
        local record = entry.record
        local isCurrent = entry.guid == currentGuid()
        -- The color is embedded in the text: class color for characters
        -- with data, grey for the sibling-only ones.
        local nameText, suffixText = UI.SidebarRowLine(record, isCurrent,
            entry.unrecorded, classWrap(record.class), grayWrap)
        row.levelLine:SetText(suffixText)
        -- Measure the name unclipped, then give it the room it needs: the
        -- suffix starts right after the name and never gets clipped.
        row.nameLine:SetWidth(4096)
        row.nameLine:SetText(nameText)
        local nameWidth = row.nameLine:GetStringWidth()
        local suffixWidth = row.levelLine:GetStringWidth()
        row.nameLine:SetWidth(UI.SidebarNameWidth(nameWidth, suffixWidth, SIDEBAR_TEXT_ROOM))
        -- A sibling-only character has no scan behind it, so it draws no
        -- class icon either.
        local atlasName = GetClassAtlas and GetClassAtlas(record.class or "UNKNOWN") or nil
        if atlasName and entry.unrecorded ~= true then
            row.icon:SetAtlas(atlasName)
            row.icon:Show()
        else
            row.icon:Hide()
        end
        row.selected:SetShown(index == selectedIndex)
        row:Show()
        rowGuids[index] = entry.guid
        rowRecords[index] = record
        rowUnrecorded[index] = entry.unrecorded == true
    end
    for index = #characters + 1, #sidebarRows do
        sidebarRows[index]:Hide()
        rowGuids[index] = nil
        rowRecords[index] = nil
        rowUnrecorded[index] = nil
    end
    sidebarChild:SetHeight(math.max(#characters, 1) * SIDEBAR_ROW_HEIGHT)
end

-- When the window opens, bring the selected character's row into view.
local function scrollToSelected()
    local viewHeight = numericGetter(sidebarScroll, "GetHeight")
    local current = numericGetter(sidebarScroll, "GetVerticalScroll")
    if not (viewHeight and viewHeight > 0 and current) then
        return
    end
    for index = 1, #rowGuids do
        if rowGuids[index] == selectedGuid then
            sidebarScroll:SetVerticalScroll(UI.SidebarScrollFor(index, SIDEBAR_ROW_HEIGHT, viewHeight, current))
            return
        end
    end
end

-- The header line and portrait name who the window is looking at, the
-- way Blizzard's Character window does; the window title itself is set
-- once in buildFrame and never changes. Everything is guarded: the atlas
-- lookup and the template's portrait texture can be missing.
local function refreshHeader()
    local record = selectedEntry and selectedEntry.record or nil
    local isCurrent = selectedEntry ~= nil and selectedEntry.guid == currentGuid()
    -- A sibling-only record carries no lastSeen stamp, so its age reads
    -- "not recorded yet" on its own.
    headerText:SetText(UI.HeaderLine(record, isCurrent, nowSeconds(),
        classWrap(record and record.class), grayWrap))
    local atlasName = record and GetClassAtlas
        and GetClassAtlas(record.class or "UNKNOWN") or nil
    local portrait = frame.PortraitContainer and frame.PortraitContainer.portrait or nil
    if portrait then
        if atlasName and portrait.SetAtlas then
            portrait:SetAtlas(atlasName)
            portrait:Show()
        else
            portrait:Hide()
        end
    end
end

-- The game's empty art for a bag slot, or nil where the client has none.
local function emptyBagTexture(bagID)
    local paperDoll = _G.C_PaperDollInfo
    if not (BAG_SLOT_KEYS[bagID] and paperDoll and paperDoll.GetInventorySlotInfo) then
        return nil
    end
    local ok, _, texture = pcall(paperDoll.GetInventorySlotInfo, BAG_SLOT_KEYS[bagID])
    return ok and texture or nil
end

-- Hovering a bag: its tooltip and its size, so a small bag is easy to spot.
local function bagOnEnter(button)
    local tooltip = _G.GameTooltip
    if not tooltip then
        return
    end
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    if button.link then
        tooltip:SetHyperlink(button.link)
    elseif button.bagID == 0 then
        tooltip:AddLine("Backpack")
    else
        tooltip:AddLine("Empty bag slot")
    end
    if button.slots then
        tooltip:AddLine(button.slots .. " slots", 1, 1, 1)
    end
    tooltip:Show()
end

-- Each bag slot of the selected character: the bag's icon with its size
-- in the corner, the backpack's icon, or the empty slot art.
local function refreshBagBar(record)
    local notice = UI.BagBarNotice(record, Data.DisplayName(record))
    if notice then
        -- An unrecorded bag bar is a notice: the buttons hide and the
        -- line explains why, in grey.
        for index = 1, #bagBarButtons do
            bagBarButtons[index]:Hide()
        end
        setStateText(bagBarNotice, notice, "notrecorded")
        return
    end
    -- Back to the drawn bar: buttons show and the notice clears.
    for index = 1, #bagBarButtons do
        bagBarButtons[index]:Show()
    end
    setStateText(bagBarNotice, "", "items")
    local entries = UI.BagBarEntries(record)
    for index = 1, #entries do
        local entry = entries[index]
        local button = bagBarButtons[index]
        local bag = entry.bag
        local icon
        if bag and bag.itemID then
            local _, _, _, _, itemIcon = C_Item.GetItemInfoInstant(bag.itemID)
            icon = itemIcon
        elseif bag and entry.bagID == 0 then
            icon = BACKPACK_ICON
        else
            icon = emptyBagTexture(entry.bagID)
        end
        -- The icon region SetItemButtonTexture writes to, set directly so
        -- the bar stays apart from the grid's item drawing.
        local iconRegion = button.icon
        if iconRegion then
            iconRegion:SetShown(icon ~= nil)
            iconRegion:SetTexture(icon)
            iconRegion:SetTexCoord(0, 1, 0, 1)
        end
        SetItemButtonCount(button, bag and bag.slots or 0)
        local quality
        if bag and (bag.link or bag.itemID) then
            local _, _, itemQuality = C_Item.GetItemInfo(bag.link or bag.itemID)
            quality = itemQuality
        end
        optionalCall(SetItemButtonQuality, button, quality, bag and bag.link)
        button.bagID = entry.bagID
        button.link = bag and bag.link or nil
        button.slots = bag and bag.slots or nil
    end
end

local function refreshFooter()
    local record = selectedEntry and selectedEntry.record or nil
    refreshBagBar(record)
    -- A zero (or missing) amount reads as no money: the lines hide rather
    -- than being updated with 0.
    local money = record and record.money
    if UI.ShowsMoney(money) then
        moneyFrame:Show()
        MoneyFrame_Update(moneyFrame, money)
    else
        moneyFrame:Hide()
    end
    local total = Data.TotalMoney(ns.db)
    if UI.ShowsMoney(total) then
        accountLabel:Show()
        accountMoneyFrame:Show()
        MoneyFrame_Update(accountMoneyFrame, total)
    else
        accountLabel:Hide()
        accountMoneyFrame:Hide()
    end
end

-- Overlay pass for one secure host button: the fill hands over the raw
-- container info, so the entry is rebuilt in the shape overlayInfo reads
-- and an empty slot clears whatever a previous fill left behind.
local function secureOverlay(button, bag, slot, info)
    if info and info.itemID then
        local entry = { itemID = info.itemID, link = info.hyperlink, bag = bag,
            slot = slot, unbound = info.isBound == false }
        UI.ApplyOverlays(button, overlayInfo(entry, info.quality))
    else
        UI.ApplyOverlays(button, nil)
    end
end

-- The secure grid: slots stay in a fixed bag-by-bag order so a content
-- change never re-lays-out, and "Show empty slots" does not apply because
-- every slot must exist to accept a drop.
local function showSecureGrid(action, groups)
    setStateText(stateLine, "", "items")
    setStateText(emptyText, "", "items")
    drawingCurrent = true
    if action == "secure" then
        -- The addon's own view-only buttons would sit under the host, so
        -- they go away before the host takes the grid.
        hideItemButtonsFrom(1)
        if not ns.Secure.Init(grid) then
            return
        end
        local bags = {}
        for _, g in ipairs(groups) do
            for _, bag in ipairs(g.bags) do
                bags[#bags + 1] = { bag = bag.bag, slots = bag.slots }
                ns.Secure.EnsurePool(bag.bag, bag.slots)
            end
        end
        local cells = ns.Secure.Cells(bags)
        local columns, stride = gridColumns()
        local positionFn
        if selectedView == "Bags" then
            -- Titled sections like the Bags view's own drawing: one
            -- section per live group, laid out from its slot count.
            clearSections()
            local counts = {}
            for index, g in ipairs(groups) do
                counts[index] = g.total
            end
            local layout, totalHeight = UI.SectionLayout(counts, columns, CELL_SIZE,
                TITLE_HEIGHT, SECTION_GAP)
            local record = selectedEntry and selectedEntry.record
            for index, g in ipairs(groups) do
                local title = sectionTitles[index]
                title:SetText(UI.SectionTitle(BAGS_LABELS[g.group] or g.group,
                    UI.BagUsage(record, g.group)))
                title:ClearAllPoints()
                title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, layout[index].titleY)
            end
            -- Cell index to section: running totals of the slot counts
            -- give each section's first cell, so a local index feeds the
            -- grid position and the section's grid offset shifts it.
            local totals = {}
            local run = 0
            for index = 1, #counts do
                run = run + counts[index]
                totals[index] = run
            end
            positionFn = function(index)
                local section = 1
                for check = 1, #totals do
                    if index <= totals[check] then
                        section = check
                        break
                    end
                end
                local before = section > 1 and totals[section - 1] or 0
                local x, y = UI.GridPosition(index - before, columns, BUTTON_SIZE,
                    stride, CELL_SIZE)
                return x, y + layout[section].gridY
            end
            grid:SetSize(columns * stride, totalHeight)
        elseif selectedView == "all" then
            -- The All view: live bag sections over the host, saved
            -- sections (bank closed, mail) on the pool underneath, all
            -- sharing the Bags view's one layout.
            local positions = showAllSections(selectedEntry and selectedEntry.record, groups)
            positionFn = function(index)
                return positions[index].x, positions[index].y
            end
        else
            -- The Bank view gets one section title for the whole bank,
            -- like the Bags sections; the tabs get none of their own.
            clearSections()
            local layout, totalHeight = UI.SectionLayout({ #cells }, columns, CELL_SIZE,
                TITLE_HEIGHT, SECTION_GAP)
            local title = sectionTitles[1]
            title:SetText(UI.SectionTitle("Bank",
                UI.BankUsage(selectedEntry and selectedEntry.record)))
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, layout[1].titleY)
            positionFn = function(index)
                local x, y = UI.GridPosition(index, columns, BUTTON_SIZE, stride, CELL_SIZE)
                return x, y + layout[1].gridY
            end
            grid:SetSize(columns * stride, totalHeight)
        end
        ns.Secure.Place(cells, grid, positionFn)
        -- The host now carries this view's layout, so a later combat
        -- plan can tell when a switch would need a re-place.
        securePlacedView = layoutKey(groups)
        ns.Secure.Fill(secureOverlay)
    else
        -- Fill only: overlays and layout catch up after combat.
        pendingAfterCombat = true
        ns.Secure.Fill(nil)
    end
end

local function refreshGrid(action, groups)
    if action == "secure" or action == "fill" then
        showSecureGrid(action, groups)
        return
    end
    -- Leaving the live view: out of combat the host goes away so the
    -- view-only buttons own the grid; in combat the plan never gets here
    -- with a shown host.
    if ns.Secure and ns.Secure.HostShown() then
        ns.Secure.Hide()
        -- The host is gone, so no placed layout is on screen any more.
        securePlacedView = nil
    end
    if searchText ~= "" then
        local results = Data.Search(ns.db, searchText, nameOf)
        local sections = UI.SearchSections(results)
        setStateText(emptyText, UI.SearchEmptyText(searchText, UI.SearchShownCount(sections)), "items")
        setStateText(stateLine, "", "items")
        drawingCurrent = false
        showSearchSections(sections)
        return
    end

    local record = selectedEntry and selectedEntry.record or nil
    drawingCurrent = selectedEntry ~= nil and selectedEntry.guid == currentGuid()
    local itemCountForView = (selectedView == "Bags" or selectedView == "Bank"
        or selectedView == "Mail") and #collectViewItems(record, selectedView) or nil
    local name = Data.DisplayName(record)
    -- "Show empty slots" must be a strict true; a truthy non-true value
    -- keeps the empty-slot grids off.
    local showEmpty = type(ns.db.settings) == "table" and ns.db.settings.showEmpty == true
    -- Single views carry their state on the centre line; the All view
    -- draws its sections, so it never reads as a state here.
    local state = (selectedView ~= "all")
        and UI.SectionState(selectedView, record, itemCountForView) or "items"
    -- A recorded empty source with recorded slots and the setting on shows
    -- a small "Empty" line above its empty-slot grid instead.
    local gridWithLine = UI.ShowsEmptyGrid(selectedView, record, state, showEmpty)
    if gridWithLine then
        setStateText(stateLine, "Empty", "items")
        setStateText(emptyText, "", "items")
    else
        setStateText(stateLine, "", "items")
        setStateText(emptyText, UI.EmptyMessage(selectedView, record, itemCountForView,
            name) or "", state)
    end
    -- A single view with nothing to draw clears the sections and hides
    -- every button, so only the centre text shows; a drawn empty-slot grid
    -- falls through to the dispatch below, which draws the slots.
    if selectedView ~= "all" and state ~= "items" and not gridWithLine then
        showItemButtons({})
        return
    end
    if selectedView == "all" then
        showAllSections(record)
    elseif selectedView == "Bags" then
        showBagsSections(record)
    elseif selectedView == "Bank" then
        showBankSections(record)
    else
        showItemButtons(collectViewItems(record, selectedView))
    end
end

-- Show which view tab is selected: the template's own selection look,
-- driven from the shared tab list so the marks always match the view.
-- Searching never changes selectedView, so the selected tab stays.
local function refreshTabs()
    for _, entry in ipairs(UI.TabList(selectedView)) do
        local tab = tabButtons[entry.view]
        if tab then
            tab:SetSelected(entry.selected)
        end
    end
end

-- This only changes our own addon button, so it is safe in combat: the
-- button hides for another character's view, for the All and Mail views,
-- while searching, and for the bank until the bank is open, and is
-- disabled in combat.
function UI.RefreshSortButton()
    if sortButton == nil then
        return
    end
    local action = UI.SortAction(sortContext())
    sortButton:SetShown(action.show)
    sortButton.sortCall = action.call
    sortButton:SetEnabled(action.enabled)
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    -- The plan decides before anything draws. A deferred plan leaves the
    -- whole window as it is until combat ends, so the sidebar, header and
    -- grid never disagree.
    local action, note, groups = currentPlan()
    setSecureNote(note)
    if action == "defer" then
        pendingAfterCombat = true
        return
    end
    refreshCharacters()
    refreshHeader()
    refreshTabs()
    UI.RefreshSortButton()
    refreshFooter()
    refreshGrid(action, groups)
    UI.ApplyWindowSize()
end

-- Safe entry point for Scan.lua: refresh only when the window exists and is
-- on screen, so scan events before the first Toggle stay no-ops.
function UI.RefreshIfShown()
    if frame and frame:IsShown() then
        UI.Refresh()
    end
end

local function scheduleRefresh()
    if refreshScheduled then
        return
    end
    refreshScheduled = true
    C_Timer.After(REFRESH_THROTTLE, function()
        refreshScheduled = false
        UI.Refresh()
    end)
end

-- Ends a grip drag: stop sizing, remember the size and the position the
-- drag left behind. Safe to call when no drag is running.
local function endSizing()
    if not userSizing then
        return
    end
    userSizing = false
    frame:StopMovingOrSizing()
    local width = numericGetter(frame, "GetWidth")
    local height = numericGetter(frame, "GetHeight")
    if width and height and type(ns.db) == "table" and type(ns.db.settings) == "table" then
        -- A click that moves nothing keeps auto-height: save only if the
        -- drag actually changed the size.
        if width ~= sizingStartWidth or height ~= sizingStartHeight then
            ns.db.settings.windowWidth = width
            ns.db.settings.windowHeight = height
        end
    end
    sizingStartWidth = nil
    sizingStartHeight = nil
    UI.SavePlacement()
    UI.ApplyWindowSize()
end

-- SmallMoneyFrameTemplate makes the money lines live player-money frames:
-- the template registers PLAYER_MONEY/TRIAL_STATUS_UPDATE, its OnShow
-- repaints with the current character's gold, and its coin buttons open
-- the pick-up-money popup. These lines only display saved per-character
-- money, so the template behaviour is shed right after each CreateFrame.
-- MoneyFrame_Update calls stay untouched, so zero silver and copper
-- still render as today.
local function makeMoneyPassive(money)
    money:UnregisterAllEvents()
    money:SetScript("OnShow", nil)
    for _, coinName in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
        local coin = money[coinName]
        if coin then
            coin:EnableMouse(false)
        end
    end
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    -- Width and height come from the helpers so the grid and the window
    -- share one source of truth: the saved size, else the default size.
    local settings = type(ns.db) == "table" and ns.db.settings or nil
    local screenWidth = _G.UIParent and numericGetter(_G.UIParent, "GetWidth") or nil
    local screenHeight = _G.UIParent and numericGetter(_G.UIParent, "GetHeight") or nil
    local width, height = UI.WindowSize(settings, screenWidth, screenHeight, nil)
    frame:SetSize(width, height)
    -- The window opens where the player last left it, else where the
    -- default bags open: bottom right, above the bars.
    local anchor = UI.WindowPlacement(settings, screenWidth, screenHeight)
    frame:SetPoint(anchor.point, UIParent, anchor.relPoint, anchor.x, anchor.y)
    frame:SetTitle("Mehlo Bags")
    -- The portrait shows the selected character's class icon, set on
    -- every refresh; every template piece is guarded where it is used.
    optionalCall(ButtonFrameTemplate_ShowPortrait, frame)
    frame:SetMovable(true)
    frame:SetResizable(true)
    -- Width bounds are the allowed column range, height is free up to the screen.
    frame:SetResizeBounds(UI.WindowWidth(UI.MinColumns()), UI.MinHeight(),
        UI.WindowWidth(UI.MaxWindowColumns()), math.max(UI.MinHeight(), screenHeight or UI.MinHeight()))
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    -- Like the game's own windows: a click brings it in front of others.
    frame:SetToplevel(true)
    frame:RegisterForDrag("LeftButton")
    -- Moving re-anchors the secure item buttons, which is forbidden in combat.
    frame:SetScript("OnDragStart", function()
        if inCombat() then
            return
        end
        frame:StartMoving()
    end)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        UI.SavePlacement()
    end)
    frame:Hide()
    table.insert(_G.UISpecialFrames, FRAME_NAME)

    frame:SetScript("OnShow", function()
        -- Opening the window puts it in front of any other open window.
        frame:Raise()
        if ns.Scan and ns.Scan.RefreshCurrent then
            ns.Scan.RefreshCurrent()
        end
        UI.Refresh()
        scrollToSelected()
    end)
    -- Hooking our own window, not a Blizzard frame, keeps the template's
    -- own OnHide.
    frame:HookScript("OnHide", function()
        -- A window hidden any other way forgets why it was opened, so a
        -- later CloseFor for that interaction cannot match anymore.
        openedFor = nil
        pendingClose = nil
        UI.ReleaseSecureHost()
    end)
    frame:SetScript("OnEvent", function(self, event)
        if event == "GET_ITEM_INFO_RECEIVED" and self:IsShown() then
            scheduleRefresh()
        end
        -- Item locks and cooldown ticks churn while the grid is open, so
        -- the throttled refresh keeps the fill current without a burst
        -- of redraws.
        if (event == "ITEM_LOCK_CHANGED" or event == "BAG_UPDATE_COOLDOWN")
            and self:IsShown() then
            scheduleRefresh()
        end
        -- Combat lifting is the one chance the plan waited for, so the
        -- held back work runs here instead of on the next refresh.
        if event == "PLAYER_REGEN_ENABLED" then
            -- The grip is enabled again once combat ends.
            gripButton:SetEnabled(true)
            UI.OnCombatEnd()
        end
        -- The sort button disables on entering combat; the rest of the
        -- window needs no redraw for that.
        if event == "PLAYER_REGEN_DISABLED" then
            -- The grip is disabled while in combat: a drag in progress ends.
            -- A move that began before combat is stopped here, since moving
            -- re-anchors the secure item buttons.
            frame:StopMovingOrSizing()
            endSizing()
            gripButton:SetEnabled(false)
            UI.RefreshSortButton()
        end
    end)
    frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    frame:RegisterEvent("ITEM_LOCK_CHANGED")
    frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")

    -- The Inset holds everything below the title: the character header
    -- line on its top row, then the view buttons and search, the grid
    -- underneath, and the footer above the bottom edge. It moves right to
    -- make room for the character column and keeps its size.
    local inset = frame.Inset
    UI.ShiftLeftAnchors(inset, SIDEBAR_WIDTH)

    -- The character column fills the window's left side under the portrait.
    sidebarScroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Characters", frame, "UIPanelScrollFrameTemplate")
    sidebarScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 2 * SIDEBAR_PAD, SIDEBAR_TOP)
    sidebarScroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", SIDEBAR_WIDTH - SIDEBAR_SCROLLBAR, SIDEBAR_BOTTOM)
    sidebarChild = CreateFrame("Frame", nil, sidebarScroll)
    sidebarScroll:SetScrollChild(sidebarChild)
    -- Rows span the child's width, so the child follows the scroll frame's.
    local function fitSidebarChild()
        local width = numericGetter(sidebarScroll, "GetWidth")
        if width then
            sidebarChild:SetWidth(width)
        end
    end
    -- The template's own range handler hides the bar and its arrows when
    -- the content fits, so the column only shows a scrollbar it needs.
    sidebarScroll.scrollBarHideable = true
    sidebarScroll:SetScript("OnSizeChanged", fitSidebarChild)
    fitSidebarChild()

    -- The character header line takes the top of the Inset, under the
    -- window title; the view buttons row starts below it.
    headerText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headerText:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)

    -- View tabs, the same template the Options window uses for Game and
    -- AddOns. Commands would stay on UIPanelButtonTemplate, apart from these.
    tabButtons = {}
    local previousTab
    for _, view in ipairs(VIEWS) do
        local label = VIEW_LABELS[view]
        local tab = CreateFrame("Button", FRAME_NAME .. label .. "Tab", frame, "MinimalTabTemplate")
        tab.tabText = label
        if tab.OnLoad then
            tab:OnLoad()
        end
        if previousTab then
            tab:SetPoint("TOPLEFT", previousTab, "TOPRIGHT", 5, 0)
        else
            tab:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -20)
        end
        tab:SetScript("OnClick", function()
            UI.SelectView(view)
        end)
        tabButtons[view] = tab
        previousTab = tab
    end

    searchBox = CreateFrame("EditBox", FRAME_NAME .. "Search", frame, "SearchBoxTemplate")
    searchBox:SetSize(UI.SEARCH_MAX_WIDTH, 22)
    searchBox:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -8, -30)
    searchBox:SetAutoFocus(false)
    -- The empty box teaches by example: the hint names what a query looks like.
    if searchBox.Instructions then
        searchBox.Instructions:SetText(UI.SearchHint())
    end
    searchBox:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then
            SearchBoxTemplate_OnTextChanged(self)
        end
        searchText = self:GetText() or ""
        UI.Refresh()
    end)

    -- Fit the search box between the last view tab and the inset's right
    -- edge, so the Mail tab stays clickable at the narrowest window.
    -- The box is a plain EditBox, not secure, so resizing in combat is safe.
    local function fitSearchBox()
        local insetRight = numericGetter(inset, "GetRight")
        local lastTabRight = numericGetter(previousTab, "GetRight")
        searchBox:SetWidth(UI.SearchBoxWidth(insetRight, lastTabRight))
    end
    fitSearchBox()
    -- A live resize moves the inset's right edge, so refit the box then.
    inset:SetScript("OnSizeChanged", function()
        fitSearchBox()
    end)

    -- The command button sits in the footer at the left end of the bag bar
    -- row, apart from the view tabs and the search box.
    sortButton = CreateFrame("Button", FRAME_NAME .. "Sort", frame, "UIPanelButtonTemplate")
    sortButton:SetSize(FOOTER_SORT_WIDTH, FOOTER_SORT_HEIGHT)
    sortButton:SetText(UI.SORT_LABEL)
    local sortSpot = UI.FooterLayout(width).sort
    -- The right-edge offset does not depend on the window width, so the
    -- button keeps its place when the window is resized.
    sortButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(width - sortSpot.right), sortSpot.bottom)
    sortButton:SetScript("OnClick", function()
        if _G.PlaySound and _G.SOUNDKIT and _G.SOUNDKIT.UI_BAG_SORTING_01 then
            _G.PlaySound(_G.SOUNDKIT.UI_BAG_SORTING_01)
        end
        -- Sorting always goes through SortNow, so another character's
        -- saved view can never reach the real container API.
        UI.SortNow(sortContext(), _G.C_Container)
    end)
    -- Exposed so tests can record the tooltip calls.
    local function sortOnEnter()
        local tooltip = _G.GameTooltip
        if tooltip then
            tooltip:SetOwner(sortButton, "ANCHOR_TOP")
            tooltip:SetText(UI.SORT_LABEL)
            tooltip:AddLine(UI.SortTip(sortButton.sortCall), 1, 1, 1, true)
            tooltip:Show()
        end
    end
    UI.SortOnEnter = sortOnEnter
    sortButton:SetScript("OnEnter", sortOnEnter)
    sortButton:SetScript("OnLeave", itemOnLeave)

    -- The resize grip sits in the bottom right corner, like the chat window's.
    -- It is a plain button of ours: left drag sizes the window, right click
    -- drops the saved size so the window fits its contents again.
    gripButton = CreateFrame("Button", FRAME_NAME .. "Grip", frame)
    gripButton:SetSize(16, 16)
    gripButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 6)
    gripButton:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    gripButton:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    gripButton:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    gripButton:SetScript("OnMouseDown", function(_, button)
        -- Sizing re-anchors the secure item buttons: never in combat.
        if inCombat() then
            return
        end
        if button == "RightButton" then
            if type(ns.db) == "table" and type(ns.db.settings) == "table" then
                ns.db.settings.windowWidth = nil
                ns.db.settings.windowHeight = nil
            end
            UI.ApplyWindowSize()
            return
        end
        sizingStartWidth = numericGetter(frame, "GetWidth")
        sizingStartHeight = numericGetter(frame, "GetHeight")
        userSizing = true
        frame:StartSizing("BOTTOMRIGHT", true)
    end)
    gripButton:SetScript("OnMouseUp", endSizing)
    gripButton:SetScript("OnEnter", function()
        local tooltip = _G.GameTooltip
        if tooltip then
            tooltip:SetOwner(gripButton, "ANCHOR_TOP")
            tooltip:SetText(UI.GRIP_TIP)
            tooltip:Show()
        end
    end)
    gripButton:SetScript("OnLeave", itemOnLeave)

    scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", inset, "UIPanelScrollFrameTemplate")
    -- The template's own range handler hides the bar and its arrows when
    -- the content fits, so a short grid draws without a dead scrollbar.
    scroll.scrollBarHideable = true
    -- The state line takes the Inset's row under the tabs, so the grid
    -- starts below it.
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -78)
    -- The template hangs its scrollbar off the frame's right edge; 30px
    -- keeps it inside the Inset now that the grid runs the full width.
    -- The grid ends above the bag bar; the scrollbar's down-arrow hangs below
    -- the scroll frame, so the bar sits clear of it.
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -30, GRID_BOTTOM)
    -- The grid's columns come from this frame's width, so a resize (the
    -- first layout pass included) redraws them.
    scroll:SetScript("OnSizeChanged", function()
        if frame:IsShown() then
            scheduleRefresh()
        end
    end)
    grid = CreateFrame("Frame", FRAME_NAME .. "Grid", scroll)
    scroll:SetScrollChild(grid)

    -- The All view's per section strings live on the scroll child itself:
    -- a gold GameFontNormal title and a small highlight line for placeholders.
    sectionTitles = {}
    sectionEmptyLines = {}
    for index = 1, UI.MaxSections() do
        local title = grid:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetText("")
        title:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, 0)
        sectionTitles[index] = title
        local line = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line:SetText("")
        line:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, 0)
        sectionEmptyLines[index] = line
    end

    emptyText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("CENTER")

    -- The small line above the grid: "Empty" over a drawn empty-slot grid,
    -- empty otherwise, so the centre line stays free for real messages.
    stateLine = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    stateLine:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -62)
    stateLine:SetText("")

    -- The secure note fills the Inset's empty top right corner, right
    -- aligned so a held back reason reads away from the header line;
    -- grey keeps it quieter than the header it sits beside.
    secureNoteLine = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    secureNoteLine:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, -10)
    secureNoteLine:SetJustifyH("RIGHT")
    if _G.GRAY_FONT_COLOR then
        secureNoteLine:SetTextColor(_G.GRAY_FONT_COLOR:GetRGB())
    end
    secureNoteLine:SetText(secureNote)

    -- The footer sits above the frame's bottom edge, right of the
    -- character column; the shared layout keeps the money line and the
    -- bag bar out of each other. The money line is left-justified and the
    -- Account total is right-justified to the bag bar's right edge, below
    -- the bag bar and the sort button.
    local footer = UI.FooterLayout(width)
    moneyFrame = CreateFrame("Frame", FRAME_NAME .. "Money", frame, "SmallMoneyFrameTemplate")
    makeMoneyPassive(moneyFrame)
    moneyFrame:ClearAllPoints()
    moneyFrame:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", footer.money.left, footer.money.bottom)
    accountMoneyFrame = CreateFrame("Frame", FRAME_NAME .. "AccountMoney", frame, "SmallMoneyFrameTemplate")
    makeMoneyPassive(accountMoneyFrame)
    accountMoneyFrame:ClearAllPoints()
    accountMoneyFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT",
        -(width - footer.accountMoney.right), footer.accountMoney.bottom)
    accountLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    accountLabel:SetText("Account: ")
    accountLabel:SetPoint("BOTTOMRIGHT", accountMoneyFrame, "BOTTOMLEFT", 0, 2)

    -- The bag bar, right-aligned along the bottom like the game's bag buttons.
    bagBarButtons = {}
    for index = #BAG_BAR_IDS, 1, -1 do
        local button = CreateFrame("ItemButton", nil, inset)
        button:SetSize(BAG_BAR_SIZE, BAG_BAR_SIZE)
        local offset = (#BAG_BAR_IDS - index) * (BAG_BAR_SIZE + BAG_BAR_GAP)
        button:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8 - offset, BAG_BAR_BOTTOM)
        button:SetScript("OnEnter", bagOnEnter)
        button:SetScript("OnLeave", itemOnLeave)
        bagBarButtons[index] = button
    end

    -- The bag bar's notice sits above the buttons' row, right-aligned, so
    -- an unrecorded bar still explains itself in the bar's corner.
    bagBarNotice = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bagBarNotice:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, BAG_BAR_BOTTOM + 8)
    bagBarNotice:SetJustifyH("RIGHT")
    bagBarNotice:SetText("")

    MehloBagsFrame = frame
end

-- The window closed: hide the secure host so a stale live layout is not
-- left flagged as shown for the next open. Hiding is skipped in combat;
-- combat end releases it instead.
function UI.ReleaseSecureHost()
    if ns.Secure ~= nil and ns.Secure.HostShown() and not inCombat() then
        ns.Secure.Hide()
        securePlacedView = nil
    end
end

-- Build the host and the Bags pools while it is still safe: nothing
-- is created, parented, anchored, shown or hidden in combat, so the
-- pools exist before the first fight.
function UI.PrepareSecure()
    if ns.Secure == nil or not ns.Secure.Available() or inCombat() then
        return
    end
    if not frame then
        buildFrame()
    end
    if not frame or not ns.Secure.Init(grid) then
        return
    end
    for _, group in ipairs(UI.LiveGroups("Bags", liveSlots, keyringShown())) do
        for _, bag in ipairs(group.bags) do
            ns.Secure.EnsurePool(bag.bag, bag.slots)
        end
    end
end

-- Combat ended: whatever the plan held back can run now.
function UI.OnCombatEnd()
    local closing = pendingClose
    pendingClose = nil
    if closing then
        UI.CloseFor(closing)
    end
    pendingAfterCombat = false
    -- A window closed during combat could not release its host then.
    if frame and not frame:IsShown() then
        UI.ReleaseSecureHost()
    end
    UI.ApplyWindowSize()
    UI.PrepareSecure()
    UI.RefreshIfShown()
end

-- Whether the window is on screen, as a strict boolean: the fake frames
-- the tests use answer IsShown with themselves, so only a true counts.
function UI.IsShown()
    return frame ~= nil and frame:IsShown() == true
end

-- The interaction the window was opened for; nil when the player opened it.
function UI.OpenedFor()
    return openedFor
end

-- Opening a mailbox, vendor or bank shows the window for the logged-in
-- character (the one you can sell from), never in combat, and it remembers
-- why so closing the interaction closes it again.
function UI.OpenFor(reason, view)
    if inCombat() or UI.IsShown() then
        return false
    end
    if not frame then
        buildFrame()
    end
    if not frame then
        return false
    end
    selectedGuid = currentGuid()
    selectedView = view
    clearSearch()
    openedFor = reason
    pendingClose = nil
    frame:Show()
    return true
end

-- Only the interaction that opened the window may close it again.
function UI.CloseFor(reason)
    if openedFor ~= reason then
        return false
    end
    -- Hiding a window that holds protected buttons waits until combat ends,
    -- so the guard lives here and not only in the caller.
    if inCombat() then
        pendingClose = reason
        return false
    end
    openedFor = nil
    pendingClose = nil
    if frame and frame:IsShown() then
        frame:Hide()
    end
    return true
end

-- Hiding a window that holds protected buttons waits until combat ends,
-- so the close is only marked here and runs from OnCombatEnd.
function UI.CloseWhenOutOfCombat(reason)
    if openedFor == reason then
        pendingClose = reason
    end
end

function UI.Toggle()
    if not frame then
        buildFrame()
    end
    if not frame then
        return
    end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

-- Slash command, key binding header and the addon compartment entry.
SLASH_MEHLOBAGS1 = "/mbags"
SlashCmdList.MEHLOBAGS = UI.Toggle
BINDING_HEADER_MEHLOBAGS = "Mehlo Bags"
BINDING_NAME_MEHLOBAGS_TOGGLE = "Toggle Mehlo Bags"
MehloBags_Toggle = UI.Toggle
MehloBags_OnCompartmentClick = MehloBags_Toggle
