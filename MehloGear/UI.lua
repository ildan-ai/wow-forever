local _, ns = ...

local Gear = ns.Gear
local Sheet = ns.Sheet

local UI = {}
ns.UI = UI

local ADDON_NAME = "MehloGear"
local FRAME_NAME = "MehloGearFrame"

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
-- The stats pane sits right of the slot sheet, so the sheet keeps its
-- width and the pane takes its own column beside it, a gap away from
-- the sheet and inset from the window's edge.
local STATS_WIDTH = 210
local STATS_GAP = 8
local STATS_EDGE = 8
-- The narrowest model area worth drawing.
local MODEL_MIN_WIDTH = 120
-- The sheet's width in the default window; a bigger window gives the
-- extra to the model.
local DEFAULT_SHEET_WIDTH = 290
-- Title bar, inset border and bottom margin around the sheet.
local CHROME_HEIGHT = 115

-- The character sheet: item buttons down the left and right sides and
-- the weapons centred along the bottom, the way the game's own sheet
-- lays them out.
local SLOT_SIZE = 37
local SLOT_GAP = 4
local SLOT_EDGE = 8
-- The ammo slot is the client's slot 0, kept out of the 1..19 numbering.
local AMMO_SLOT = 0
-- The build line sits under the larger name line, so the slots start
-- lower than the sheet alone would need.
local BUILD_LINE_TOP = -26
local SLOTS_TOP = -40
-- The one-line sequence block sits at the very bottom of the sheet, under the pull block.
local SEQUENCE_HEIGHT = 14
local SEQUENCE_BOTTOM = 4
-- The one-line pull block sits directly above the sequence block.
local PULL_HEIGHT = 14
local PULL_BOTTOM = SEQUENCE_BOTTOM + SEQUENCE_HEIGHT
-- The priority block under the bottom weapon row and its gap to it.
local PRIORITY_HEIGHT = 30
local PRIORITY_GAP = 4
-- The priority block's gap above the pull and sequence blocks, which sit above the sheet's bottom edge.
local PRIORITY_BOTTOM = PULL_BOTTOM + PULL_HEIGHT
-- The gap above and below the stats column inside the inset.
local STATS_MARGIN = 4
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
-- The ammo slot is the fourth bottom button; the layout helper drops it
-- when it is not shown.
local BOTTOM_SLOTS = { 16, 17, 18, AMMO_SLOT }
-- The client's slot names, for the empty slot art.
local SLOT_KEYS = {
    "HeadSlot", "NeckSlot", "ShoulderSlot", "ShirtSlot", "ChestSlot",
    "WaistSlot", "LegsSlot", "FeetSlot", "WristSlot", "HandsSlot",
    "Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot", "BackSlot",
    "MainHandSlot", "SecondaryHandSlot", "RangedSlot", "TabardSlot",
}
-- The client's name for slot 0's empty art.
SLOT_KEYS[AMMO_SLOT] = "AmmoSlot"
local MAX_SLOT = #SLOT_KEYS
local SHIRT_SLOT = 4
local TABARD_SLOT = 19
local MAIN_HAND_SLOT = 16
local OFF_HAND_SLOT = 17
-- Slots that take an enchant on this client. The off hand takes one only
-- when it holds a weapon or a shield.
local ENCHANTABLE_SLOTS = { [1] = true, [3] = true, [5] = true, [7] = true,
    [8] = true, [9] = true, [10] = true, [15] = true, [16] = true }
local ENCHANTABLE_OFF_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_SHIELD = true }
-- The missing-enchant mark is a small solid square, so its size is fixed.
local MISSING_ENCHANT_SIZE = 6

-- Header line under the window title: the level follows this separator.
local HEADER_SEPARATOR = "  ·  "

-- The record's header line packs its parts tighter: single spaces around
-- the dot, so the level and the age read as one quiet run of text.
local HEADER_LINE_SEPARATOR = " · "

-- The resize grip's tooltip.
UI.GRIP_TIP = "Drag to resize. Right-click to reset the size."

local LAST_SEEN_FORMAT = "%Y-%m-%d %H:%M"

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

-- The character sheet's content height: from the top of the header line
-- (y = -8) to the bottom of the bottom weapon row plus an 8 px margin,
-- then the two-line priority block under the weapon row. The bottom row
-- sits below the left column, so the height uses the same arithmetic
-- slotAnchor uses for bottomY, then adds SLOT_SIZE, the margin and
-- PRIORITY_HEIGHT. The one-line pull block and the one-line sequence block under it add PULL_HEIGHT and SEQUENCE_HEIGHT.
function UI.SheetHeight()
    return -SLOTS_TOP + #LEFT_SLOTS * (SLOT_SIZE + SLOT_GAP) + SLOT_GAP + SLOT_SIZE + 8 + PRIORITY_HEIGHT + PULL_HEIGHT + SEQUENCE_HEIGHT
end

-- The narrowest the slot sheet can be: both slot columns plus the narrowest
-- useful model, and never narrower than the four-slot weapon row.
function UI.SheetMinWidth()
    return math.max(2 * (SLOT_EDGE + SLOT_SIZE + SLOT_GAP) + MODEL_MIN_WIDTH,
        4 * (SLOT_SIZE + SLOT_GAP) + 2 * SLOT_EDGE)
end

-- The stats pane: its width, the gap to the slot sheet and the margin to the window edge.
function UI.StatsRect()
    return { width = STATS_WIDTH, gap = STATS_GAP, edge = STATS_EDGE, margin = STATS_MARGIN }
end

-- The scroll child's width: the stats column less the scrollbar's room.
function UI.StatsRowWidth()
    return STATS_WIDTH - SIDEBAR_SCROLLBAR
end

-- The distance from the sheet's bottom edge up to the bottom edge of the
-- weapon row: the priority block and its gap sit below the row.
function UI.BottomRowOffset()
    return PRIORITY_BOTTOM + PRIORITY_HEIGHT + PRIORITY_GAP
end

-- The expand and collapse arrow a stats group header shows.
function UI.HeaderArrowTexture(arrow)
    if arrow == "collapsed" then
        return "Interface\\Buttons\\UI-PlusButton-UP"
    end
    return "Interface\\Buttons\\UI-MinusButton-UP"
end

-- Where the build line sits under the header, as an offset from the sheet's top.
function UI.BuildLineTop()
    return BUILD_LINE_TOP
end

-- The priority block under the bottom weapon row: its bottom edge sits
-- PRIORITY_BOTTOM above the sheet's bottom edge, and its height.
function UI.PriorityRect()
    return { bottom = PRIORITY_BOTTOM, height = PRIORITY_HEIGHT }
end

-- The sequence block under the priority block: its bottom edge sits SEQUENCE_BOTTOM above the sheet's bottom edge, and its height.
function UI.SequenceRect()
    return { bottom = SEQUENCE_BOTTOM, height = SEQUENCE_HEIGHT }
end

-- The pull block under the priority block and above the sequence block: its bottom edge sits PULL_BOTTOM above the sheet's bottom edge, and its height.
function UI.PullRect()
    return { bottom = PULL_BOTTOM, height = PULL_HEIGHT }
end

-- Pure helpers, shared with the tests.

-- The shared text for a missing enchant, used wherever the addon names one.
UI.NO_ENCHANT_TEXT = "No enchant"

-- The ammo slot is the client's slot 0; public so tests and callers can
-- name it instead of a bare 0.
UI.AMMO_SLOT = AMMO_SLOT

-- The character's full name: first name plus surname when one is stored.
function UI.DisplayName(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

-- Average item level the way the character sheet counts it: every slot
-- except shirt and tabard, with a two-hander in the main hand and nothing
-- in the off hand counted twice. Rounded to one decimal; nil when no slot
-- has a known level yet.
function UI.AverageItemLevel(record)
    local slots = type(record) == "table" and type(record.slots) == "table"
        and record.slots or nil
    if not slots then
        return nil
    end
    local total, count = 0, 0
    for slot = 1, MAX_SLOT do
        local entry = slots[slot]
        if slot ~= SHIRT_SLOT and slot ~= TABARD_SLOT
            and type(entry) == "table" and type(entry.itemLevel) == "number" then
            total = total + entry.itemLevel
            count = count + 1
            if slot == MAIN_HAND_SLOT and entry.equipLoc == "INVTYPE_2HWEAPON"
                and type(slots[OFF_HAND_SLOT]) ~= "table" then
                total = total + entry.itemLevel
                count = count + 1
            end
        end
    end
    if count == 0 then
        return nil
    end
    return math.floor((total / count) * 10 + 0.5) / 10
end

-- The enchant id is the second field of an item link's "item:" string;
-- nil when it is empty or 0, or when the text holds no item link.
function UI.EnchantID(link)
    if type(link) ~= "string" then
        return nil
    end
    local enchant = string.match(link, "item:%-?%d+:(%-?%d*)")
    local id = tonumber(enchant)
    if not id or id == 0 then
        return nil
    end
    return id
end

-- Whether a slot can take an enchant here, so an empty one is worth a mark.
function UI.NeedsEnchant(slot, equipLoc)
    if slot == OFF_HAND_SLOT then
        return ENCHANTABLE_OFF_HAND[equipLoc] == true
    end
    return ENCHANTABLE_SLOTS[slot] == true
end

-- Whether a slot wears the missing-enchant mark: an enchantable slot
-- whose link carries no enchant id, unless the settings turned the mark
-- off. Always answers a boolean.
function UI.MissingEnchant(slot, entry, settings)
    if type(entry) ~= "table" then
        return false
    end
    if type(settings) == "table" and settings.enchantMark == false then
        return false
    end
    return UI.NeedsEnchant(slot, entry.equipLoc) == true
        and UI.EnchantID(entry.link) == nil
end

-- Where a slot tooltip's item comes from: the worn item for the
-- logged-in character (the slot must be a number), the stored link for
-- anyone else, another character's record that has an id but no link
-- read by item id, and nothing when none of these is known.
function UI.SlotTooltipSource(isCurrent, slot, link, itemID)
    if isCurrent == true and type(slot) == "number" then
        return "inventory"
    end
    if type(link) == "string" then
        return "link"
    end
    if type(itemID) == "number" then
        return "itemid"
    end
    return nil
end

-- Whether a tooltip source must suppress the client's side-by-side
-- "Equipped" comparison: for the worn item the comparison would pit the
-- item against itself, while other characters' links keep the comparison
-- the way the game's sheet offers it.
function UI.SuppressesComparison(source)
    return source == "inventory"
end

-- How old a character's record is, in words: the logged-in character is
-- not aged at all, a record without a usable stamp was never recorded,
-- and everything else is banded into just now, minutes, hours and days
-- (singular for one day).
function UI.AgeText(record, isCurrent, now)
    if isCurrent then
        return "this character"
    end
    local lastSeen = type(record) == "table" and record.lastSeen or nil
    if type(lastSeen) ~= "number" or lastSeen <= 0 then
        return "not recorded yet"
    end
    local diff = math.max(now - lastSeen, 0)
    if diff < 60 then
        return "recorded just now"
    end
    if diff < 3600 then
        return "recorded " .. math.floor(diff / 60) .. " min ago"
    end
    if diff < 86400 then
        return "recorded " .. math.floor(diff / 3600) .. " h ago"
    end
    local days = math.floor(diff / 86400)
    if days == 1 then
        return "recorded 1 day ago"
    end
    return "recorded " .. days .. " days ago"
end

-- The header line for a record: the display name wrapped for coloring,
-- then the level (only when one was read) wrapped grey. The wrappers
-- default to passing the text through, so a plain line needs no client;
-- the age moved to the second line.
function UI.HeaderLine(record, isCurrent, now, wrapName, wrapGrey)
    if type(record) ~= "table" then
        return ""
    end
    wrapName = wrapName or function(text) return text end
    wrapGrey = wrapGrey or function(text) return text end
    local level = ""
    if type(record.level) == "number" and record.level > 0 then
        level = HEADER_LINE_SEPARATOR .. "Level " .. record.level
    end
    if level == "" then
        return wrapName(UI.DisplayName(record))
    end
    return wrapName(UI.DisplayName(record)) .. wrapGrey(level)
end

-- Where a slot sits on the sheet: its column ("left", "right" or
-- "bottom") and its 1-based place in that column.
function UI.SlotPosition(slot)
    for column, list in pairs({ left = LEFT_SLOTS, right = RIGHT_SLOTS, bottom = BOTTOM_SLOTS }) do
        for index = 1, #list do
            if list[index] == slot then
                return column, index
            end
        end
    end
    return nil, nil
end

-- Whether a record wears an ammo item: either the record says so itself
-- (a real boolean, not just a truthy value), or a slot 0 entry holds an
-- item. Always answers a boolean.
function UI.ShowsAmmo(record)
    if type(record) ~= "table" then
        return false
    end
    if record.usesAmmo == true then
        return true
    end
    if type(record.slots) == "table" then
        local ammo = record.slots[AMMO_SLOT]
        if type(ammo) == "table" and type(ammo.itemID) == "number" then
            return true
        end
    end
    return false
end

-- The sheet's geometry for a refresh: the frame width, both columns'
-- distance from the Inset's edges, and the bottom row's slots with the
-- x offset of each slot's centre from the sheet's centre. The layout
-- math lives here so tests can see it, the fake frames cannot.
function UI.SheetLayout(showAmmo)
    local bottomSlots = {}
    for index = 1, #BOTTOM_SLOTS do
        local slot = BOTTOM_SLOTS[index]
        if slot ~= AMMO_SLOT or showAmmo == true then
            bottomSlots[#bottomSlots + 1] = slot
        end
    end
    local count = #bottomSlots
    local bottomX = {}
    for index = 1, count do
        bottomX[bottomSlots[index]] = (index - (count + 1) / 2) * (SLOT_SIZE + SLOT_GAP)
    end
    return {
        width = UI.SheetMinWidth(),
        leftX = SLOT_EDGE,
        rightX = -SLOT_EDGE,
        bottomSlots = bottomSlots,
        bottomX = bottomX,
    }
end

-- Whether the sheet uses the logged-in character's own DressUpModel:
-- only when the selected record is that character's own save; other
-- characters are drawn by Figure.lua.
function UI.ShowsModel(selectedGuid, playerGuid, unrecorded)
    return unrecorded ~= true and type(selectedGuid) == "string"
        and selectedGuid ~= "" and selectedGuid == playerGuid
end

-- Where the model sits on the sheet: left and top are offsets from the
-- sheet's top-left corner (it starts below the item level line, inset by
-- the slot columns plus a gap), and bottom is a positive offset up from
-- the sheet's bottom edge (the weapon row's top edge plus a gap), so the
-- model grows with the sheet.
function UI.ModelRect()
    return {
        left = SLOT_EDGE + SLOT_SIZE + SLOT_GAP,
        top = SLOTS_TOP - 30,
        bottom = UI.BottomRowOffset() + SLOT_SIZE + SLOT_GAP,
    }
end

-- The item level line shown on the sheet and in a character row's tooltip: "Item level 15.5", or nil when no level is known.
function UI.ItemLevelLine(record)
    local average = UI.AverageItemLevel(record)
    if average == nil then
        return nil
    end
    return string.format("Item level %.1f", average)
end

-- The empty state message for the content area: nil when the
-- selected character has saved slots, "Log in on a character to
-- record its gear." when no character is saved, "Equip
-- something on this character to record it." when a character
-- has no saved slots, and an ask to log in when the entry is
-- unrecorded (it came only from another addon's saved table and
-- was never seen). The entry argument is the whole entry from
-- UI.Characters, or nil when there are no saved characters.
function UI.EmptyMessage(entry)
    if not entry then
        return "Log in on a character to record its gear."
    end
    if entry.unrecorded == true then
        local name = UI.DisplayName(entry.record)
        return "Not recorded yet.\nLog in on " .. name .. "."
    end
    local slots = type(entry.record) == "table" and type(entry.record.slots) == "table"
        and entry.record.slots or nil
    if slots then
        for slot = 1, MAX_SLOT do
            local slotEntry = slots[slot]
            if type(slotEntry) == "table" and type(slotEntry.itemID) == "number" then
                return nil
            end
        end
    end
    return "Equip something on this character to record it."
end

-- Everything the sheet text and stats pane show for one entry, so the frame
-- code only places strings. The logged-in character reads its live snapshot
-- when one is available; every other character shows the saved snapshot.
function UI.SheetModel(entry, isCurrent, live, collapsed, dateFn, env)
    local model = {
        buildLine = "",
        priorityLine = "",
        footer = Sheet.StatsFooter(nil, false, dateFn),
        rows = {},
        sequenceLine = "",
        sequenceNote = "",
        sequenceHint = "",
        pullLine = "",
        pullNote = "",
    }
    if type(entry) ~= "table" or entry.unrecorded == true or type(entry.record) ~= "table" then
        return model
    end
    local record = entry.record
    local buildKey = nil
    if type(env) == "table" then
        buildKey = Sheet.OverrideBuild(env.db, entry.guid)
    end
    model.buildLine = Sheet.BuildLine(record) or ""
    local suffix = Sheet.BuildSuffix(record, buildKey)
    if suffix ~= nil and model.buildLine ~= "" then
        model.buildLine = model.buildLine .. HEADER_SEPARATOR .. suffix
    end
    model.priorityLine = Sheet.PriorityLine(record, buildKey) or ""
    local fn = nil
    if type(env) == "table" then
        fn = env.fn
    end
    local view = Sheet.SequenceView(record, { fn = fn, buildKey = buildKey })
    if view.state == "ok" then
        model.sequenceLine = view.line
        model.sequenceNote = view.note or ""
        if type(view.pullLine) == "string" and view.pullLine ~= "" then
            model.pullLine = view.pullLine
            model.pullNote = view.note or ""
        end
    elseif view.state == "absent" then
        model.sequenceHint = view.hint
    end
    local useLive = isCurrent == true and type(live) == "table"
    local stats = useLive and live or record.stats
    model.footer = Sheet.StatsFooter(stats, useLive, dateFn)
    model.rows = Sheet.Rows(record.class, stats, collapsed or {}, Sheet.HighlightKeys(record, buildKey))
    return model
end

-- The line under the window title, the same rules as MehloBags'
-- header line: known parts joined, missing parts left out, nothing
-- known means an empty line. Here the level follows the character's
-- display name, and level 0 counts as not read yet.
function UI.HeaderText(record)
    if type(record) ~= "table" then
        return ""
    end
    local text = UI.DisplayName(record)
    if type(record.level) == "number" and record.level > 0 then
        text = text .. HEADER_SEPARATOR .. "Level " .. record.level
    end
    return text
end

-- Text for the last seen stamp: "now" for the logged-in character,
-- "never" for one without a stamp, the formatted stamp otherwise.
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

-- One entry per saved character, recorded ones first, in display name
-- order (guid breaks ties, so the order is stable). Characters that only
-- other addons' saved tables know come after the recorded ones, marked
-- unrecorded, as fresh copies: the siblings are only read, never written.
function UI.Characters(db, siblingDBs)
    local list = {}
    local characters = type(db) == "table" and type(db.characters) == "table"
        and db.characters or nil
    if characters then
        for guid, record in pairs(characters) do
            list[#list + 1] = { guid = guid, record = record }
        end
    end
    if type(siblingDBs) == "table" then
        local seen = {}
        for index = 1, #siblingDBs do
            local sibling = siblingDBs[index]
            local siblingCharacters = type(sibling) == "table"
                and type(sibling.characters) == "table" and sibling.characters or nil
            if siblingCharacters then
                for guid, record in pairs(siblingCharacters) do
                    local taken = characters and characters[guid]
                    if type(guid) == "string" and not seen[guid] and not taken
                        and type(record) == "table"
                        and type(record.name) == "string" and record.name ~= "" then
                        seen[guid] = true
                        local copy = { name = record.name, lastSeen = 0 }
                        if type(record.surname) == "string" then
                            copy.surname = record.surname
                        end
                        if type(record.class) == "string" then
                            copy.class = record.class
                        end
                        if type(record.level) == "number" then
                            copy.level = record.level
                        end
                        list[#list + 1] = { guid = guid, unrecorded = true, record = copy }
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        local aUnrecorded = a.unrecorded == true
        local bUnrecorded = b.unrecorded == true
        if aUnrecorded ~= bUnrecorded then
            return bUnrecorded
        end
        local nameA, nameB = UI.DisplayName(a.record), UI.DisplayName(b.record)
        if nameA ~= nameB then
            return nameA < nameB
        end
        return tostring(a.guid) < tostring(b.guid)
    end)
    return list
end

-- A character row shows the first name and, under it, the surname; the
-- same parts UI.DisplayName joins.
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

-- The window's smallest size, measured from the content: the sidebar,
-- the slot sheet at its own minimum, then the stats column.
function UI.MinWidth()
    return SIDEBAR_WIDTH + UI.SheetMinWidth() + STATS_GAP + STATS_WIDTH + STATS_EDGE
end

-- The window's smallest height, measured from the content: the sheet
-- plus the title bar, border and bottom margin around it.
function UI.MinHeight()
    return UI.SheetHeight() + CHROME_HEIGHT
end

-- The size a fresh window opens at: the sheet at its default width.
function UI.DefaultSize()
    return SIDEBAR_WIDTH + DEFAULT_SHEET_WIDTH + STATS_GAP + STATS_WIDTH + STATS_EDGE, UI.MinHeight()
end

-- True for a finite number: not NaN and not +/- math.huge.
local function isFinite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

-- The muted second line: the talent build, then the context (this
-- character, or how old the record is), or the context alone when no
-- build is known.
function UI.SubLine(buildLine, record, isCurrent, now)
    local build = type(buildLine) == "string" and buildLine or ""
    if type(record) ~= "table" then
        return build
    end
    local context = UI.AgeText(record, isCurrent, now)
    if build == "" then
        return context
    end
    return build .. HEADER_LINE_SEPARATOR .. context
end

-- The fonts the name line may use, largest first.
UI.HEADER_FONTS = { "GameFontHighlightLarge", "GameFontHighlight", "GameFontHighlightSmall" }

-- The first font whose measured line fits the room; the first font when
-- the room or a measurement is unusable, the last when none fits.
function UI.FitFont(fonts, available, measure)
    if not isFinite(available) or available <= 0 then
        return fonts[1]
    end
    for index = 1, #fonts do
        local width = measure(fonts[index])
        if not isFinite(width) then
            return fonts[1]
        end
        if width <= available then
            return fonts[index]
        end
    end
    return fonts[#fonts]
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

-- A validated anchor record, or nil when the points are not anchor point
-- strings or the offsets are not finite numbers.
function UI.PlacementRecord(point, relPoint, x, y)
    if not Gear.IsAnchorPoint(point) or not Gear.IsAnchorPoint(relPoint) then
        return nil
    end
    if not isFinite(x) or not isFinite(y) then
        return nil
    end
    return { point = point, relPoint = relPoint, x = x, y = y }
end

-- The window size: a saved size is used only when it is a finite positive
-- number, raised to the minimum and capped at the screen when one is
-- known, with the minimum winning on a very small screen. No saved size
-- gives the default size, capped at the screen the same way.
function UI.WindowSize(settings, screenWidth, screenHeight)
    local width, height
    if type(settings) == "table" then
        local savedWidth = settings.windowWidth
        if isFinite(savedWidth) and savedWidth > 0 then
            width = math.max(savedWidth, UI.MinWidth())
            if isFinite(screenWidth) and screenWidth > 0 then
                width = math.max(UI.MinWidth(), math.min(width, math.floor(screenWidth)))
            end
        end
        local savedHeight = settings.windowHeight
        if isFinite(savedHeight) and savedHeight > 0 then
            height = math.max(savedHeight, UI.MinHeight())
            if isFinite(screenHeight) and screenHeight > 0 then
                height = math.max(UI.MinHeight(), math.min(height, math.floor(screenHeight)))
            end
        end
    end
    local defaultWidth, defaultHeight = UI.DefaultSize()
    if width == nil then
        if isFinite(screenWidth) and screenWidth > 0 then
            width = math.max(UI.MinWidth(), math.min(defaultWidth, math.floor(screenWidth)))
        else
            width = defaultWidth
        end
    end
    if height == nil then
        if isFinite(screenHeight) and screenHeight > 0 then
            height = math.max(UI.MinHeight(), math.min(defaultHeight, math.floor(screenHeight)))
        else
            height = defaultHeight
        end
    end
    return width, height
end

-- The window anchor: the saved position when it is a valid, on-screen
-- placement, otherwise the default. An off-screen or corrupted position
-- falls back to the default, returned as a fresh table each call.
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
    return {
        point = "CENTER",
        relPoint = "CENTER",
        x = 0,
        y = 0,
    }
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

-- Draw or clear a slot button's item level and missing-enchant mark.
-- info is nil for an empty slot, else { level, color, missingEnchant }.
-- The level sits at the slot's top left; the missing-enchant mark is a
-- small solid dim gold square at the bottom left, so it reads as a
-- quiet color patch rather than an icon.
function UI.ApplySlotOverlays(button, info)
    info = info or {}
    if info.level and not button.mehloLevel then
        button.mehloLevel = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        button.mehloLevel:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    end
    if button.mehloLevel then
        local color = info.color or { 1, 1, 1 }
        button.mehloLevel:SetText(info.level and tostring(info.level) or "")
        button.mehloLevel:SetTextColor(color[1], color[2], color[3])
    end
    if info.missingEnchant and not button.mehloEnchant then
        button.mehloEnchant = button:CreateTexture(nil, "OVERLAY")
        button.mehloEnchant:SetColorTexture(0.75, 0.6, 0.2, 0.9)
        button.mehloEnchant:SetSize(MISSING_ENCHANT_SIZE, MISSING_ENCHANT_SIZE)
        button.mehloEnchant:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 3, 3)
    end
    if button.mehloEnchant then
        button.mehloEnchant:SetShown(info.missingEnchant == true)
    end
end

-- The atlas behind the green stash glow on an upgrade slot.
UI.STASH_GLOW_ATLAS = "bags-glow-green"

-- Show or hide a slot button's stash glow. The texture is created at most
-- once per button, and only when the client actually knows the atlas, so
-- a missing art name degrades to a quiet no-op. Returns true only when
-- the glow is shown after the call.
function UI.ApplyStashGlow(button, on)
    if on and not button.mehloStash then
        local client = _G.C_Texture
        if type(client) ~= "table" or type(client.GetAtlasInfo) ~= "function" then
            return false
        end
        local ok, info = pcall(client.GetAtlasInfo, UI.STASH_GLOW_ATLAS)
        if not ok or not info then
            return false
        end
        local glow = button:CreateTexture(nil, "OVERLAY")
        glow:SetAtlas(UI.STASH_GLOW_ATLAS, true)
        glow:SetBlendMode("ADD")
        glow:SetPoint("CENTER", button, "CENTER")
        button.mehloStash = glow
    end
    if button.mehloStash then
        button.mehloStash:SetShown(on == true)
    end
    return on == true and button.mehloStash ~= nil
end

-- The stash's tooltip lines for a character's slot, as an array; a guid
-- that is not a string, a missing stash or a stash that raises or answers
-- junk all degrade to an empty table.
function UI.StashLines(guid, slot)
    if type(guid) ~= "string" or not (ns.Stash and ns.Stash.Lines) then
        return {}
    end
    local ok, lines = pcall(ns.Stash.Lines, guid, slot)
    if ok and type(lines) == "table" then
        return lines
    end
    return {}
end

-- Add the stash's lines for a character's slot to a tooltip in order,
-- one AddLine per line, and return how many lines were added.
function UI.AddStashLines(tooltip, guid, slot)
    local lines = UI.StashLines(guid, slot)
    for index = 1, #lines do
        local line = lines[index]
        tooltip:AddLine(line.text, line.r, line.g, line.b)
    end
    return #lines
end

-- Widget handles; everything is built by buildFrame on the first Toggle, so
-- loading this file never touches the client and tests can stub freely.
local frame
local emptyText
local headerText
local averageText
local sheetInset
local statsPane
local statsScroll
local statsChild
local statsRows = {}
local statsFooter
local buildText
local priorityText
local sequenceText
local pullText
local modelFrame
local figureNote
local gripButton
local userSizing = false
local sizingStartWidth
local sizingStartHeight
local slotButtons = {}
local sidebarScroll
local sidebarChild
local sidebarRows = {}
local rowGuids = {}
local rowRecords = {}
local rowUnrecorded = {}

local selectedGuid
local selectedEntry

-- The character the window shows.
function UI.SelectedGuid()
    return selectedGuid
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

local function hideTooltip()
    if _G.GameTooltip then
        _G.GameTooltip:Hide()
    end
end

-- The window reads the db Data.lua repairs; the scanner keeps filling
-- it while playing. When the window opens first, run the same repair.
local function currentDB()
    if not ns.db then
        ns.db = Gear.EnsureDB(_G.MehloGearDB)
        _G.MehloGearDB = ns.db
    end
    return ns.db
end

-- The game's empty slot art for a slot, or nil where the client has none.
local function emptySlotTexture(slot)
    local paperDoll = _G.C_PaperDollInfo
    if not (paperDoll and paperDoll.GetInventorySlotInfo) then
        return nil
    end
    local ok, _, texture = pcall(paperDoll.GetInventorySlotInfo, SLOT_KEYS[slot])
    return ok and texture or nil
end

-- Grey for quiet tooltip lines, from the client's grey color when it is
-- loaded, else a plain mid grey.
local function greyRGB()
    local grey = _G.GRAY_FONT_COLOR
    if type(grey) == "table" and type(grey.r) == "number" then
        return grey.r, grey.g, grey.b
    end
    return 0.5, 0.5, 0.5
end

-- A wrapper that colors text with the record's class color, or passes it
-- through unchanged when the client has no class colors for it. It needs
-- the client, so it is built fresh per refresh.
local function classWrap(record)
    return function(text)
        local color = C_ClassColor and C_ClassColor.GetClassColor
            and record and C_ClassColor.GetClassColor(record.class or "UNKNOWN")
        if color and color.WrapTextInColorCode then
            return color:WrapTextInColorCode(text)
        end
        return text
    end
end

-- A wrapper in the game's disabled grey, for names with no data behind
-- them; the raw text when the client lacks the color object.
local function grayWrap(text)
    if _G.GRAY_FONT_COLOR and _G.GRAY_FONT_COLOR.WrapTextInColorCode then
        return _G.GRAY_FONT_COLOR:WrapTextInColorCode(text)
    end
    return text
end

local function slotOnEnter(button)
    local tooltip = _G.GameTooltip
    if not tooltip then
        return
    end
    -- An empty slot carries no item to show, but the stash may name an
    -- upgrade for it; with no line it stays silent, like before.
    if not (button.link or button.itemID) then
        if #UI.StashLines(selectedGuid, button.slot) > 0 then
            tooltip:SetOwner(button, "ANCHOR_RIGHT")
            UI.AddStashLines(tooltip, selectedGuid, button.slot)
            tooltip:Show()
        end
        return
    end
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    -- The logged-in character reads the real worn item, so a soulbound
    -- piece shows as bound; everyone else reads the stored link, or the
    -- stored item id when the record has no link. On this client the
    -- worn ammo slot has an id but no link, so the link-based path
    -- stayed silent; the id-based path answers for it. A stale record
    -- never shows a removed item: an empty inventory slot hides
    -- the tooltip instead of falling back to the stored link.
    local source = UI.SlotTooltipSource(selectedGuid ~= nil and selectedGuid == currentGuid(), button.slot, button.link, button.itemID)
    local shown
    if source == "inventory" then
        -- The game's character sheet sets this before SetInventoryItem so
        -- the worn item is never compared against itself side by side;
        -- the client clears the field again when the tooltip clears.
        tooltip.suppressAutomaticCompareItem = UI.SuppressesComparison(source)
        shown = tooltip:SetInventoryItem("player", button.slot)
        -- The worn ammo slot holds an item without being linked, so
        -- SetInventoryItem shows nothing for it; its live item id still
        -- names the item.
        if not shown then
            local liveID = _G.GetInventoryItemID and _G.GetInventoryItemID("player", button.slot)
            if type(liveID) == "number" then
                tooltip:SetItemByID(liveID)
            else
                tooltip:Hide()
                return
            end
        end
    elseif source == "link" then
        -- Set it here too (false): a field left set by an earlier hover
        -- must never leak into another character's item tooltip.
        tooltip.suppressAutomaticCompareItem = UI.SuppressesComparison(source)
        tooltip:SetHyperlink(button.link)
    elseif source == "itemid" then
        -- Set it here too (false): a field left set by an earlier hover
        -- must never leak into another character's item tooltip.
        tooltip.suppressAutomaticCompareItem = UI.SuppressesComparison(source)
        tooltip:SetItemByID(button.itemID)
    end
    if button.noEnchant then
        tooltip:AddLine(UI.NO_ENCHANT_TEXT, greyRGB())
    end
    -- The stash's suggestion for the slot, under the item's own content.
    UI.AddStashLines(tooltip, selectedGuid, button.slot)
    tooltip:Show()
end

-- Leaving a slot clears the shared GameTooltip's suppress flag, so a
-- value set while hovering the worn item is restored on leave; the
-- tooltip object is shared, hence the explicit reset.
local function slotOnLeave(button)
    if _G.GameTooltip then
        _G.GameTooltip.suppressAutomaticCompareItem = false
    end
    hideTooltip()
end

-- Shift-click links the item in chat, like the game's own sheet.
local function slotOnClick(button)
    if button.link and HandleModifiedItemClick then
        HandleModifiedItemClick(button.link)
    end
end

local function slotAnchor(slot, inset, showAmmo)
    local column, index = UI.SlotPosition(slot)
    local y = SLOTS_TOP - (index - 1) * (SLOT_SIZE + SLOT_GAP)
    local layout = UI.SheetLayout(showAmmo)
    if column == "left" then
        return "TOPLEFT", inset, "TOPLEFT", layout.leftX, y
    elseif column == "right" then
        return "TOPRIGHT", inset, "TOPRIGHT", layout.rightX, y
    end
    -- The weapon row hangs a fixed distance above the sheet's bottom
    -- edge, so a taller sheet gives the extra height to the model.
    local x = layout.bottomX[slot] or 0
    return "BOTTOM", inset, "BOTTOM", x, UI.BottomRowOffset()
end

-- Whether the stash names an upgrade for a slot on the selected
-- character; nothing selected or no stash means no upgrade.
local function hasStashUpgrade(slot)
    return selectedGuid ~= nil and ns.Stash ~= nil
        and ns.Stash.HasUpgrade(selectedGuid, slot) == true
end

-- One slot: the item icon with its quality border and item level, or the
-- game's empty slot art.
local function drawSlot(slot, entry)
    local button = slotButtons[slot]
    if type(entry) ~= "table" or type(entry.itemID) ~= "number" then
        SetItemButtonTexture(button, emptySlotTexture(slot))
        optionalCall(SetItemButtonQuality, button, nil)
        UI.ApplySlotOverlays(button, nil)
        button.link = nil
        button.itemID = nil
        button.noEnchant = false
        UI.ApplyStashGlow(button, hasStashUpgrade(slot))
        return
    end
    local _, _, _, _, icon = C_Item.GetItemInfoInstant(entry.itemID)
    local _, _, quality = C_Item.GetItemInfo(entry.link or entry.itemID)
    SetItemButtonTexture(button, icon)
    optionalCall(SetItemButtonQuality, button, quality, entry.link)
    local color
    if quality and C_Item.GetItemQualityColor then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        color = { r, g, b }
    end
    -- One shared read answers both the mark and the tooltip note, so a
    -- slot never shows one without the other.
    local missing = UI.MissingEnchant(slot, entry, ns.db and ns.db.settings)
    UI.ApplySlotOverlays(button, {
        -- The ammo slot's level is noise: the sheet's average ignores it,
        -- so the button prints no level either.
        level = slot ~= AMMO_SLOT and entry.itemLevel or nil,
        color = color,
        missingEnchant = missing,
    })
    button.link = entry.link
    button.itemID = entry.itemID
    button.noEnchant = missing
    UI.ApplyStashGlow(button, hasStashUpgrade(slot))
end

-- Hovering a character row: the full display name in the class color and
-- the last seen stamp under it. A row known only from another addon's
-- save has no stamp, so its lines explain how to get one.
local function rowOnEnter(row)
    local tooltip = _G.GameTooltip
    local record = rowRecords[row.index]
    if not tooltip or not record then
        return
    end
    tooltip:SetOwner(row, "ANCHOR_RIGHT")
    if rowUnrecorded[row.index] then
        tooltip:AddLine(UI.DisplayName(record), greyRGB())
        tooltip:AddLine("Not recorded yet", greyRGB())
        tooltip:AddLine("Log in on " .. UI.DisplayName(record) .. " to record gear.", greyRGB())
        tooltip:Show()
        return
    end
    local name = UI.DisplayName(record)
    local color = C_ClassColor and C_ClassColor.GetClassColor
        and C_ClassColor.GetClassColor(record.class or "UNKNOWN")
    if color and color.WrapTextInColorCode then
        name = color:WrapTextInColorCode(name)
    end
    tooltip:AddLine(name)
    local isCurrent = rowGuids[row.index] ~= nil and rowGuids[row.index] == currentGuid()
    tooltip:AddLine("Last seen: " .. UI.LastSeenText(record, isCurrent, date))
    local zoneLine = UI.RowZoneLine(record)
    if zoneLine then
        tooltip:AddLine(zoneLine)
    end
    local itemLevel = UI.ItemLevelLine(record)
    if itemLevel then
        tooltip:AddLine(itemLevel)
    end
    tooltip:Show()
end

local function rowOnClick(row)
    local guid = rowGuids[row.index]
    if guid then
        selectedGuid = guid
        UI.Refresh()
    end
end

-- One row per character: a class icon plus a name line and a suffix
-- after it, anchored from the left, so a name too long for the column
-- ends in "..." instead of running out.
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
        -- One line per row: a name and, right after it, a suffix. The
        -- name clips to "..." when it runs out of room; the suffix
        -- trails the name and is never clipped. The suffix is the small
        -- font so it reads quieter than the name.
        local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        name:SetMaxLines(1)
        name:SetPoint("LEFT", row, "LEFT", textLeft, 0)
        row.nameLine = name
        local suffix = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        suffix:SetWordWrap(false)
        suffix:SetMaxLines(1)
        suffix:SetPoint("LEFT", name, "RIGHT", 0, 0)
        row.suffixLine = suffix
        row.textLeft = textLeft
        row:SetScript("OnClick", rowOnClick)
        row:SetScript("OnEnter", rowOnEnter)
        row:SetScript("OnLeave", hideTooltip)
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

-- Fill the character column. A refresh never scrolls it: the scroll frame
-- keeps its own offset, so a click or a wheel scroll stays where it is.
local function refreshCharacters()
    -- The sibling saves are only read here, as a fresh view each
    -- refresh, so their characters appear without being recorded.
    local characters = UI.Characters(ns.db, { _G.MehloBagsDB, _G.MehloSkillsDB })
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
            entry.unrecorded == true, classWrap(record), grayWrap)
        row.suffixLine:SetText(suffixText)
        -- Measure the name unclipped, then give it the room it needs: the
        -- suffix starts right after the name and never gets clipped.
        row.nameLine:SetWidth(4096)
        row.nameLine:SetText(nameText)
        local nameWidth = row.nameLine:GetStringWidth()
        local suffixWidth = row.suffixLine:GetStringWidth()
        local room = SIDEBAR_TEXT_ROOM
        row.nameLine:SetWidth(UI.SidebarNameWidth(nameWidth, suffixWidth, room))
        row.icon:SetDesaturated(entry.unrecorded == true)
        local atlasName = GetClassAtlas and GetClassAtlas(record.class or "UNKNOWN") or nil
        if atlasName then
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

-- The header line under the window title names who the window is
-- looking at: the display name in the class color, then the level and
-- the record's age grey. The portrait shows their class icon, set on
-- every refresh. Everything is guarded: the atlas lookup and the
-- template's portrait texture can be missing.
local function refreshHeader()
    local record = selectedEntry and selectedEntry.record or nil
    -- Only treat the entry as this character when it comes from our own save; unrecorded entries (known only via another addon) must not claim "this character".
    local isCurrent = selectedEntry ~= nil and selectedEntry.unrecorded ~= true and selectedEntry.guid == currentGuid()
    local now = _G.time and _G.time() or 0
    headerText:SetText(UI.HeaderLine(record, isCurrent, now, classWrap(record), grayWrap))
    -- The name line steps down a font rather than clip the level; the room
    -- is the sheet's width less both side margins.
    local sheetWidth = sheetInset and numericGetter(sheetInset, "GetWidth") or nil
    local room = sheetWidth and (sheetWidth - 2 * SLOT_EDGE) or nil
    local font = UI.FitFont(UI.HEADER_FONTS, room, function(candidate)
        headerText:SetFontObject(candidate)
        return numericGetter(headerText, "GetUnboundedStringWidth")
            or numericGetter(headerText, "GetStringWidth")
    end)
    headerText:SetFontObject(font)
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

-- Show or hide the model; re-running the scene or unit setup is also how
-- the model re-dresses after an equipment change. A setup failure hides
-- the model instead of erroring.
local function refreshModel(show)
    if not modelFrame then
        return
    end
    if not show then
        modelFrame:Hide()
        return
    end
    modelFrame:Show()
    local ok = pcall(modelFrame.SetUnit, modelFrame, "player")
    if not ok then
        modelFrame:Hide()
    end
end

-- Draw the selected character's figure on the sheet, or the log-in line
-- where a figure cannot be drawn. ns.Figure may be absent (older loads,
-- some tests), so every use is guarded.
local function refreshFigure(record, message)
    if not ns.Figure or not sheetInset then
        return
    end
    local own = UI.ShowsModel(selectedGuid, currentGuid(), false)
    if message ~= nil or own or not record or not selectedGuid then
        if figureNote then
            figureNote:Hide()
        end
        ns.Figure.Reset()
        return
    end
    local name = UI.DisplayName(record)
    local function showNote()
        if not figureNote then
            figureNote = sheetInset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            local rect = UI.ModelRect()
            figureNote:SetPoint("TOPLEFT", sheetInset, "TOPLEFT", rect.left, rect.top)
            figureNote:SetPoint("BOTTOMRIGHT", sheetInset, "BOTTOMRIGHT", -rect.left, rect.bottom)
            figureNote:SetJustifyH("CENTER")
            figureNote:SetJustifyV("MIDDLE")
            figureNote:SetWordWrap(true)
        end
        figureNote:SetTextColor(greyRGB())
        figureNote:SetText("Log in to " .. name .. " to see this character here.")
        figureNote:Show()
    end
    if not ns.Figure.Look(selectedGuid, record, function() UI.Refresh() end) then
        ns.Figure.Clear()
        showNote()
        return
    end
    local mySex = nil
    if type(_G.UnitSex) == "function" then
        local ok, sex = pcall(_G.UnitSex, "player")
        if ok then
            mySex = sex
        end
    end
    local raceID = ns.Figure.RaceID(record)
    -- The client can only build a body of the logged-in character's sex,
    -- so the other sex is never drawn.
    if record.sex ~= mySex or not raceID then
        ns.Figure.Clear()
        showNote()
        return
    end
    if figureNote then
        figureNote:Hide()
    end
    ns.Figure.Show({
        parent = sheetInset,
        rect = UI.ModelRect(),
        guid = selectedGuid,
        record = record,
        raceID = raceID,
        title = classWrap(record)(name),
        body = "Race and gear are " .. name .. "'s. Face, hair and skin show only while you play " .. name .. ".",
        onFail = showNote,
    })
end

-- Every slot of the sheet, with the average item level between the two
-- columns; the empty message shows instead when there is nothing to draw.
local function refreshSlots()
    local record = selectedEntry and selectedEntry.record or nil
    local message = UI.EmptyMessage(selectedEntry)
    emptyText:SetText(message or "")
    emptyText:SetShown(message ~= nil)
    -- An unrecorded entry's ask-to-log-in line reads quiet grey; every
    -- other empty message keeps the plain white.
    if selectedEntry and selectedEntry.unrecorded then
        emptyText:SetTextColor(greyRGB())
    else
        emptyText:SetTextColor(1, 1, 1)
    end
    local slots = record and type(record.slots) == "table" and record.slots or {}
    -- Whether the character wears ammo decides the bottom row's shape:
    -- with ammo it is the four slots of BOTTOM_SLOTS, without it the
    -- three weapon slots re-centre on their own.
    local showAmmo = UI.ShowsAmmo(record)
    -- The bottom row moves with the layout, so it is re-placed on every
    -- refresh; the columns keep their build-time anchors.
    if sheetInset then
        for _, slot in ipairs(BOTTOM_SLOTS) do
            local button = slotButtons[slot]
            button:ClearAllPoints()
            button:SetPoint(slotAnchor(slot, sheetInset, showAmmo))
        end
    end
    for slot = AMMO_SLOT, MAX_SLOT do
        -- A hidden slot is not drawn: the ammo slot only shows for a
        -- character that uses or carries ammo.
        local shown = message == nil and (slot ~= AMMO_SLOT or showAmmo)
        slotButtons[slot]:SetShown(shown)
        if shown then
            drawSlot(slot, slots[slot])
        end
    end
    refreshModel(message == nil and UI.ShowsModel(selectedGuid, currentGuid(),
        selectedEntry ~= nil and selectedEntry.unrecorded == true))
    refreshFigure(record, message)
    averageText:SetText(UI.ItemLevelLine(record) or "")
end

-- Paints a texture with a stock atlas, or with a plain colour when the
-- client does not know the atlas, so a missing art name never raises.
local function paintTexture(texture, atlas, r, g, b, a)
    local painted = false
    local getInfo = _G.C_Texture and _G.C_Texture.GetAtlasInfo
    if atlas and type(texture.SetAtlas) == "function" and type(getInfo) == "function" then
        local okInfo, info = pcall(getInfo, atlas)
        if okInfo and info then
            painted = pcall(texture.SetAtlas, texture, atlas)
        end
    end
    if not painted then
        texture:SetColorTexture(r, g, b, a)
    end
end

-- The sequence block text: the line with its grey "not yet checked" note, or the muted hint alone, or nothing.
function UI.SequenceText(model)
    if type(model) ~= "table" then return "" end
    if type(model.sequenceLine) == "string" and model.sequenceLine ~= "" then
        local text = model.sequenceLine
        if type(model.sequenceNote) == "string" and model.sequenceNote ~= "" then
            text = text .. "  |cff8c8c8c(" .. model.sequenceNote .. ")|r"
        end
        return text
    end
    if type(model.sequenceHint) == "string" and model.sequenceHint ~= "" then
        return "|cff8c8c8c" .. model.sequenceHint .. "|r"
    end
    return ""
end

-- The pull block text: the Pull line with its grey "not yet checked" note, or nothing. It never shows the Skills hint; the sequence line owns that.
function UI.PullText(model)
    if type(model) ~= "table" then return "" end
    if type(model.pullLine) ~= "string" or model.pullLine == "" then return "" end
    local text = model.pullLine
    if type(model.pullNote) == "string" and model.pullNote ~= "" then
        text = text .. "  |cff8c8c8c(" .. model.pullNote .. ")|r"
    end
    return text
end

-- Draws the build line, the priority line and the stats pane for the
-- selected character from UI.SheetModel.
local function refreshSheet()
    if not statsChild then
        return
    end
    local settings = type(ns.db) == "table" and ns.db.settings or nil
    local collapsed = settings and settings.statsCollapsed or {}
    local isCurrent = selectedEntry ~= nil and selectedEntry.unrecorded ~= true
        and selectedEntry.guid == currentGuid()
    -- The logged-in character reads the client now, so the numbers move while
    -- the window is open; nothing is saved by this read.
    local live = nil
    if isCurrent and ns.Scan and ns.Scan.LiveStats then
        live = ns.Scan.LiveStats()
    end
    local model = UI.SheetModel(selectedEntry, isCurrent, live, collapsed, _G.date,
        { fn = _G.MehloSkills_RotationFor, db = _G.MehloSkillsDB })
    local record = selectedEntry and selectedEntry.record or nil
    buildText:SetText(UI.SubLine(model.buildLine, record, isCurrent,
        _G.time and _G.time() or 0))
    priorityText:SetText(model.priorityLine)
    sequenceText:SetText(UI.SequenceText(model))
    pullText:SetText(UI.PullText(model))
    statsFooter:SetText(model.footer)
    local y = 0
    for index = 1, #model.rows do
        local entry = model.rows[index]
        local button = statsRows[index]
        if not button then
            button = CreateFrame("Button", nil, statsChild)
            button.background = button:CreateTexture(nil, "BACKGROUND")
            button.background:SetAllPoints(button)
            button.arrow = button:CreateTexture(nil, "ARTWORK")
            button.arrow:SetSize(14, 14)
            button.arrow:SetPoint("LEFT", button, "LEFT", 8, 0)
            button.title = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            button.title:SetPoint("CENTER", button, "CENTER", 0, 1)
            button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            button.label:SetPoint("LEFT", button, "LEFT", 11, 0)
            button.value = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            button.value:SetPoint("RIGHT", button, "RIGHT", -8, 0)
            button:SetScript("OnClick", function(self)
                if self.group and type(ns.db) == "table" and type(ns.db.settings) == "table" then
                    local saved = ns.db.settings.statsCollapsed
                    if type(saved) ~= "table" then
                        saved = {}
                        ns.db.settings.statsCollapsed = saved
                    end
                    saved[self.group] = (not saved[self.group]) or nil
                    UI.Refresh()
                end
            end)
            statsRows[index] = button
        end
        local height = entry.kind == "header" and Sheet.HEADER_HEIGHT or Sheet.ROW_HEIGHT
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", statsChild, "TOPLEFT", 0, -y)
        button:SetPoint("TOPRIGHT", statsChild, "TOPRIGHT", 0, -y)
        button:SetHeight(height)
        if entry.kind == "header" then
            button.group = entry.group
            paintTexture(button.background, "UI-Character-Info-Title", 0.12, 0.1, 0.05, 0.9)
            button.background:Show()
            button.arrow:SetTexture(UI.HeaderArrowTexture(entry.arrow))
            button.arrow:Show()
            button.title:SetText(entry.title)
            button.title:Show()
            button.label:Hide()
            button.value:Hide()
        else
            button.group = nil
            button.arrow:Hide()
            button.title:Hide()
            if entry.stripe then
                paintTexture(button.background, "UI-Character-Info-Line-Bounce", 1, 1, 1, 0.06)
                button.background:Show()
            else
                button.background:Hide()
            end
            button.label:SetText(entry.label)
            button.label:Show()
            if entry.highlight then
                button.label:SetTextColor(1, 0.82, 0)
            else
                button.label:SetTextColor(0.8, 0.8, 0.8)
            end
            button.value:SetText(entry.text)
            button.value:Show()
            if entry.tint == "good" then
                button.value:SetTextColor(0.1, 1, 0.1)
            elseif entry.tint == "bad" then
                button.value:SetTextColor(1, 0.1, 0.1)
            else
                button.value:SetTextColor(1, 1, 1)
            end
        end
        button:Show()
        y = y + height
    end
    for index = #model.rows + 1, #statsRows do
        statsRows[index]:Hide()
    end
    statsChild:SetHeight(math.max(Sheet.ContentHeight(model.rows), 1))
end
UI.RefreshSheet = refreshSheet

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    refreshCharacters()
    refreshHeader()
    refreshSlots()
    refreshSheet()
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

-- The screen's size, nil when the client (or a fake) cannot measure it.
local function screenSize()
    if not _G.UIParent then
        return nil, nil
    end
    return numericGetter(_G.UIParent, "GetWidth"), numericGetter(_G.UIParent, "GetHeight")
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
        -- A click that moves nothing keeps the default size: save only if
        -- the drag actually changed the size.
        if width ~= sizingStartWidth or height ~= sizingStartHeight then
            ns.db.settings.windowWidth = width
            ns.db.settings.windowHeight = height
        end
    end
    sizingStartWidth = nil
    sizingStartHeight = nil
    UI.SavePlacement()
end

-- Drops the saved size so the window is rebuilt at its default on the
-- next open, and applies it right away.
local function resetWindowSize()
    if type(ns.db) == "table" and type(ns.db.settings) == "table" then
        ns.db.settings.windowWidth = nil
        ns.db.settings.windowHeight = nil
    end
    local screenWidth, screenHeight = screenSize()
    frame:SetSize(UI.WindowSize(type(ns.db) == "table" and ns.db.settings or nil,
        screenWidth, screenHeight))
end

-- The 3D model between the slot columns, built once. A DressUpModel with
-- SetUnit("player") draws the logged-in character dressed (checked in game);
-- a bare ModelScene does not, because Blizzard's character-sheet scene setup
-- needs the scene mixin that only its own template carries. A missing frame
-- type leaves no model and no error, so the sheet still works everywhere.
local function buildModel(sheet)
    local rect = UI.ModelRect()
    local ok, model = pcall(CreateFrame, "DressUpModel", nil, sheet)
    if not (ok and model) then
        return
    end
    model:SetPoint("TOPLEFT", sheet, "TOPLEFT", rect.left, rect.top)
    model:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -rect.left, rect.bottom)
    model:Hide()
    modelFrame = model
end

-- The shown character's slots change only when the item is actually one
-- they wear, so unrelated item-info events never need a redraw.
local function wearsItem(itemID)
    if not (selectedEntry and selectedEntry.record and selectedEntry.record.slots) then
        return false
    end
    for _, slotEntry in pairs(selectedEntry.record.slots) do
        if type(slotEntry) == "table" and slotEntry.itemID == itemID then
            return true
        end
    end
    return false
end

local itemRefreshQueued = false

-- GET_ITEM_INFO_RECEIVED arrives for every item in the game, often in
-- bursts, so fold a burst into one redraw instead of one per event.
local function scheduleItemRefresh()
    if itemRefreshQueued then
        return
    end
    itemRefreshQueued = true
    if not (_G.C_Timer and _G.C_Timer.After) then
        itemRefreshQueued = false
        UI.Refresh()
        return
    end
    _G.C_Timer.After(0, function()
        itemRefreshQueued = false
        UI.Refresh()
    end)
end

local function onItemInfoReceived(itemID, success)
    if success ~= true or not wearsItem(itemID) then
        return
    end
    scheduleItemRefresh()
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    -- Width, height and anchor come from the helpers so a saved size and
    -- position survive a reopen; no save means the build-time defaults.
    local settings = type(ns.db) == "table" and ns.db.settings or nil
    local screenWidth, screenHeight = screenSize()
    frame:SetSize(UI.WindowSize(settings, screenWidth, screenHeight))
    local anchor = UI.WindowPlacement(settings, screenWidth, screenHeight)
    frame:SetPoint(anchor.point, UIParent, anchor.relPoint, anchor.x, anchor.y)
    frame:SetTitle("Mehlo Gear")
    -- The portrait shows the selected character's class icon, set on
    -- every refresh; every template piece is guarded where it is used.
    optionalCall(ButtonFrameTemplate_ShowPortrait, frame)
    frame:SetMovable(true)
    frame:SetResizable(true)
    -- The window can grow to the screen's size; where the screen cannot be
    -- measured the minimum is the ceiling, so the window stays at its size.
    frame:SetResizeBounds(UI.MinWidth(), UI.MinHeight(),
        math.max(UI.MinWidth(), screenWidth or UI.MinWidth()),
        math.max(UI.MinHeight(), screenHeight or UI.MinHeight()))
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    -- Like the game's own windows: a click brings it in front of others.
    frame:SetToplevel(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        UI.SavePlacement()
    end)
    -- A window hidden mid-drag never runs its mouse scripts, so the hide
    -- itself ends the sizing.
    frame:HookScript("OnHide", endSizing)
    frame:Hide()
    table.insert(_G.UISpecialFrames, FRAME_NAME)

    frame:SetScript("OnShow", function()
        -- Opening the window puts it in front of any other open window.
        frame:Raise()
        -- The stash may have changed while the window was closed; ask it
        -- to catch up before the refresh reads it.
        if ns.Stash and ns.Stash.Poll then
            ns.Stash.Poll()
        end
        -- A reopened window draws again and may ask the account again.
        if ns.Figure then
            ns.Figure.Reset()
        end
        UI.Refresh()
        scrollToSelected()
    end)
    -- Quality borders arrive once the client has the item, and the model
    -- re-dresses when the player's equipment changes; redraw then. Item
    -- events arrive for every item in the game, so only successful loads
    -- of items the shown character wears redraw, a burst folds into one
    -- redraw, and everything else is ignored.
    frame:SetScript("OnEvent", function(self, event, ...)
        if not self:IsShown() then
            return
        end
        if event == "PLAYER_EQUIPMENT_CHANGED" then
            UI.Refresh()
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            onItemInfoReceived(...)
        end
    end)
    frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")

    -- The Inset holds the character sheet and the sidebar. The stats pane
    -- hangs off the inset's right edge and the sheet fills the rest, both
    -- anchored top and bottom to the inset so a taller or wider window
    -- gives the extra room to the model and to the stats list. The slot
    -- buttons keep their size.
    local inset = frame.Inset
    UI.ShiftLeftAnchors(inset, SIDEBAR_WIDTH)

    statsPane = CreateFrame("Frame", nil, inset)
    statsPane:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -STATS_EDGE, -STATS_MARGIN)
    statsPane:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -STATS_EDGE, STATS_MARGIN)
    statsPane:SetWidth(STATS_WIDTH)

    local sheet = CreateFrame("Frame", nil, inset)
    sheet:SetPoint("TOPLEFT", inset, "TOPLEFT", 0, 0)
    sheet:SetPoint("BOTTOMRIGHT", statsPane, "BOTTOMLEFT", -STATS_GAP, -STATS_MARGIN)
    sheetInset = sheet
    -- A resize re-fits the name line.
    sheet:SetScript("OnSizeChanged", function() if frame and frame:IsShown() then refreshHeader() end end)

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
    sidebarScroll:SetScript("OnSizeChanged", fitSidebarChild)
    fitSidebarChild()

    -- The character header line takes the top of the sheet, under the
    -- window title. The name line is the largest text and the build line
    -- under it is muted, so both anchors stop at SLOT_EDGE from the
    -- sheet's edges and the text is kept to a single centred line: a long
    -- name ends in "..." instead of running out of the window.
    headerText = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    headerText:SetPoint("TOPLEFT", sheet, "TOPLEFT", SLOT_EDGE, -8)
    headerText:SetPoint("TOPRIGHT", sheet, "TOPRIGHT", -SLOT_EDGE, -8)
    headerText:SetJustifyH("CENTER")
    headerText:SetWordWrap(false)
    headerText:SetMaxLines(1)

    -- The build line (tree names with points) sits under the header line:
    -- it carries the build and the context, muted against the larger name
    -- line above it.
    buildText = sheet:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    buildText:SetPoint("TOPLEFT", sheet, "TOPLEFT", SLOT_EDGE, UI.BuildLineTop())
    buildText:SetPoint("TOPRIGHT", sheet, "TOPRIGHT", -SLOT_EDGE, UI.BuildLineTop())
    buildText:SetJustifyH("CENTER")
    buildText:SetWordWrap(false)
    buildText:SetMaxLines(1)

    -- The average item level sits between the two slot columns.
    averageText = sheet:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    averageText:SetPoint("TOP", sheet, "TOP", 0, SLOTS_TOP - 4)
    -- The model goes in before the slot buttons so the slots draw above it.
    buildModel(sheet)

    -- Empty state message, shown when no character is saved or the
    -- selected character has no saved slots.
    emptyText = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyText:SetPoint("TOP", sheet, "TOP", 0, -32)
    emptyText:Hide()

    -- The ammo slot is slot 0, so it joins the loop; its empty art comes
    -- from emptySlotTexture through SLOT_KEYS[0] = "AmmoSlot".
    slotButtons = {}
    for slot = AMMO_SLOT, MAX_SLOT do
        local button = CreateFrame("ItemButton", nil, sheet)
        button.slot = slot
        button:SetSize(SLOT_SIZE, SLOT_SIZE)
        button:SetPoint(slotAnchor(slot, sheet, true))
        button:SetScript("OnEnter", slotOnEnter)
        button:SetScript("OnLeave", slotOnLeave)
        button:SetScript("OnClick", slotOnClick)
        slotButtons[slot] = button
    end

    -- The stat priority sits under the weapon row, up to two lines.
    local priorityRect = UI.PriorityRect()
    priorityText = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    priorityText:SetPoint("BOTTOMLEFT", sheet, "BOTTOMLEFT", SLOT_EDGE, priorityRect.bottom)
    priorityText:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -SLOT_EDGE, priorityRect.bottom)
    priorityText:SetHeight(priorityRect.height)
    priorityText:SetJustifyH("CENTER")
    priorityText:SetJustifyV("TOP")
    priorityText:SetMaxLines(2)

    -- The sourced pull sits above the sequence line, one line.
    local pullRect = UI.PullRect()
    pullText = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pullText:SetPoint("BOTTOMLEFT", sheet, "BOTTOMLEFT", SLOT_EDGE, pullRect.bottom)
    pullText:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -SLOT_EDGE, pullRect.bottom)
    pullText:SetHeight(pullRect.height)
    pullText:SetJustifyH("CENTER")
    pullText:SetJustifyV("TOP")
    pullText:SetWordWrap(false)
    pullText:SetMaxLines(1)

    -- The sourced sequence sits under the priority block, one line.
    local sequenceRect = UI.SequenceRect()
    sequenceText = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sequenceText:SetPoint("BOTTOMLEFT", sheet, "BOTTOMLEFT", SLOT_EDGE, sequenceRect.bottom)
    sequenceText:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -SLOT_EDGE, sequenceRect.bottom)
    sequenceText:SetHeight(sequenceRect.height)
    sequenceText:SetJustifyH("CENTER")
    sequenceText:SetJustifyV("TOP")
    sequenceText:SetWordWrap(false)
    sequenceText:SetMaxLines(1)

    -- The stats column scrolls when the window is short; the pane's scroll
    -- viewport grows with the window, and groups collapse by
    -- clicking their header (saved in settings.statsCollapsed).
    statsScroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Stats", statsPane, "UIPanelScrollFrameTemplate")
    statsScroll:SetPoint("TOPLEFT", statsPane, "TOPLEFT", 0, -4)
    statsScroll:SetPoint("BOTTOMRIGHT", statsPane, "BOTTOMRIGHT", -SIDEBAR_SCROLLBAR, 20)
    statsChild = CreateFrame("Frame", nil, statsScroll)
    statsChild:SetSize(UI.StatsRowWidth(), 1)
    statsScroll:SetScrollChild(statsChild)
    statsFooter = statsPane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    statsFooter:SetPoint("BOTTOMLEFT", statsPane, "BOTTOMLEFT", 0, 2)
    statsFooter:SetPoint("BOTTOMRIGHT", statsPane, "BOTTOMRIGHT", 0, 2)
    statsFooter:SetJustifyH("LEFT")
    statsFooter:SetWordWrap(false)
    statsFooter:SetMaxLines(1)

    -- The logged-in character's numbers are read live once a second while
    -- the window is open (a timer, never an aura or stat event).
    local sinceLive = 0
    statsPane:SetScript("OnUpdate", function(_, elapsed)
        sinceLive = sinceLive + (type(elapsed) == "number" and elapsed or 0)
        if sinceLive < 1 then
            return
        end
        sinceLive = 0
        if ns.Stash and ns.Stash.Poll then
            ns.Stash.Poll()
        end
        if frame and frame:IsShown() then
            refreshSheet()
        end
    end)

    -- The resize grip sits in the bottom right corner, like the chat
    -- window's. It is a plain button of ours: left drag sizes the window,
    -- right click drops the saved size back to the default.
    gripButton = CreateFrame("Button", FRAME_NAME .. "Grip", frame)
    gripButton:SetSize(16, 16)
    gripButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 6)
    gripButton:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    gripButton:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    gripButton:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    gripButton:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            resetWindowSize()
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
    gripButton:SetScript("OnLeave", hideTooltip)

    MehloGearFrame = frame
end

function UI.Toggle()
    currentDB()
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

-- Slash command and the addon compartment entry; nothing opens on its
-- own and no key binding is needed.
SLASH_MEHLOGEAR1 = "/mgear"
SlashCmdList.MEHLOGEAR = UI.Toggle
MehloGear_Toggle = UI.Toggle
MehloGear_OnCompartmentClick = MehloGear_Toggle
