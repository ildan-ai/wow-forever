local _, ns = ...

local Skills = ns.Skills

local UI = {}
ns.SkillsUI = UI

local ADDON_NAME = "MehloSkills"
local FRAME_NAME = "MehloSkillsFrame"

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
-- Room the row's text gets: the row spans the scroll frame (left edge
-- 2*SIDEBAR_PAD in, right edge SIDEBAR_SCROLLBAR short of the column)
-- minus the icon and its padding and a right pad.
local SIDEBAR_TEXT_ROOM = SIDEBAR_WIDTH - SIDEBAR_SCROLLBAR - 2 * SIDEBAR_PAD - (SIDEBAR_PAD + SIDEBAR_ICON_SIZE + SIDEBAR_PAD) - SIDEBAR_PAD
local FRAME_HEIGHT = 520
-- Minimum frame width; a narrower value clamps to this.
local MIN_FRAME_WIDTH = 780
local DEFAULT_FRAME_WIDTH = 870
local MAX_FRAME_WIDTH = 1400

-- Chrome around the list well's scroll frame: 4 px left inset plus
-- 22 px scrollbar margin (UIPanelScrollFrameTemplate draws the bar
-- outside the scroll frame's right edge). Subtract from the Geometry
-- list width to get the scroll frame's content area.
local LIST_WELL_CHROME = 26

-- The list: one row per spell, service or profession, with an icon and
-- three columns (name, rank, level).
local ROW_HEIGHT = 24
local ROW_ICON_SIZE = 20
local COLUMN_NAME_LEFT = ROW_ICON_SIZE + 6
local COLUMN_RANK_WIDTH = 76
local COLUMN_LEVEL_WIDTH = 48
-- Section titles take a little more room than a row so groups read apart;
-- each starts with its open or closed mark.
local TITLE_HEIGHT = 22
local TITLE_MARK_SIZE = 14
local MARK_OPEN = "Interface\\Buttons\\UI-MinusButton-Up"
local MARK_CLOSED = "Interface\\Buttons\\UI-PlusButton-Up"
-- Groups that start closed: long lists that are rarely the point.
local CLOSED_BY_DEFAULT = { ["trainer:later"] = true, ["trainer:known"] = true,
    ["pettraining:later"] = true, ["pettraining:known"] = true,
    ["petskill:later"] = true, ["petskill:known"] = true }
-- The controls row under the view tabs; it sets the row's height.
local TAB_SIZE = 24
local OTHER_GROUP = "No tab"

-- The priority strip is 80 px tall (F2: one title line plus two step
-- lines), with room for the build dropdown inside the border.
local STRIP_HEIGHT = 80

-- Header line under the window title: the level follows this separator.
local HEADER_SEPARATOR = " · "
-- Between the parts of a group title or a summary.
local PART_SEPARATOR = "  ·  "

local VIEWS = { "Spells", "Trainer", "Professions", "Pets", "Plan", "Fish plan" }
local NOT_RECORDED = "Not recorded yet."
local SPELLS_HOW = "Log in on %s."
local TRAINER_HOW = "Talk to your class trainer on %s."
local PROFESSIONS_HOW = "Open each profession window on %s."
local PETS_HOW = {
    HUNTER = "Call your pet, then open Beast Training once, on %s.",
    WARLOCK = "Summon each minion once, and visit a demon trainer, on %s.",
}
local NO_PETS = "Only hunters and warlocks have pets."
local NO_MATCH_FORMAT = "No %s match \"%s\"."
local NOTHING_TO_TRAIN = "Nothing to train right now"
local LAST_SEEN_FORMAT = "%Y-%m-%d %H:%M"
-- Right-hand detail colors: green when the character can train it now,
-- grey while it waits for a level.
local READY_COLOR = { 0.25, 1, 0.25 }
local WAITING_COLOR = { 0.6, 0.6, 0.6 }
local DETAIL_COLOR = { 1, 1, 1 }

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

-- How old a record's save is: the current character is fresh by
-- definition, a usable stamp names its band (just now, minutes, hours,
-- days) and anything else says it was never recorded.
function UI.AgeText(record, isCurrent, now)
    if isCurrent then
        return "this character"
    end
    local lastSeen = type(record) == "table" and record.lastSeen or nil
    if type(lastSeen) ~= "number" or lastSeen <= 0 then
        return "not recorded yet"
    end
    local delta = math.max(now - lastSeen, 0)
    if delta < 60 then
        return "recorded just now"
    end
    if delta < 3600 then
        return "recorded " .. math.floor(delta / 60) .. " min ago"
    end
    if delta < 86400 then
        return "recorded " .. math.floor(delta / 3600) .. " h ago"
    end
    local days = math.floor(delta / 86400)
    if days == 1 then
        return "recorded 1 day ago"
    end
    return "recorded " .. days .. " days ago"
end

-- A copy known only from another addon's save is not this addon's
-- record of the logged-in character, so its header must not say
-- "this character".
function UI.HeaderIsCurrent(entry, currentGuid)
    return type(entry) == "table" and entry.recorded == true
        and currentGuid ~= nil and entry.guid == currentGuid
end

-- The line under the window title: the title above stays the addon's
-- name only, so this line names the character, its level and how old
-- the record is; the name takes the class color and the rest is grey.
function UI.HeaderText(record, isCurrent, now, paint)
    if type(record) ~= "table" then
        return ""
    end
    paint = paint or function(text) return text end
    local detail = UI.AgeText(record, isCurrent, now)
    if type(record.level) == "number" and record.level > 0 then
        detail = "Level " .. record.level .. HEADER_SEPARATOR .. detail
    end
    return paint(UI.DisplayName(record), "class", record.class)
        .. paint(HEADER_SEPARATOR .. detail, "grey")
end

-- Full display name: first name plus surname when there is one.
function UI.DisplayName(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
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

-- Money text: the client's money string when the client has one, else
-- the plain split into gold, silver and copper. Nothing is shown for a
-- zero or non-number cost, and a zero part never stands alone.
function UI.MoneyText(copper)
    if type(copper) ~= "number" or copper <= 0 then
        return nil
    end
    if type(_G.GetMoneyString) == "function" then
        return _G.GetMoneyString(copper, true)
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local coins = copper % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = gold .. "g"
    end
    if silver > 0 or (gold > 0 and coins > 0) then
        parts[#parts + 1] = silver .. "s"
    end
    if coins > 0 then
        parts[#parts + 1] = coins .. "c"
    end
    return table.concat(parts, " ")
end

-- "Rank 3/5" when the top rank is known and higher, "Rank 3" otherwise,
-- and nothing for a spell without ranks.
function UI.RankText(rank, maxRank)
    if type(rank) ~= "number" then
        return ""
    end
    if type(maxRank) == "number" and maxRank > rank then
        return "Rank " .. rank .. "/" .. maxRank
    end
    return "Rank " .. rank
end

-- A passive row has no level of its own: until level 2 it reads
-- "Passive", other rows keep the level column's "Level N".
function UI.LevelText(level, passive)
    if passive == true and (type(level) ~= "number" or level <= 1) then
        return "Passive"
    end
    if type(level) ~= "number" then
        return ""
    end
    return "Level " .. level
end

-- The next rank the trainer sells: "Next: Rank 4 at 20, 20s". The cost is
-- left out when the trainer list did not give one.
function UI.NextRankText(nextRank)
    if type(nextRank) ~= "table" or type(nextRank.rank) ~= "number" then
        return ""
    end
    local text = "Next: Rank " .. nextRank.rank
    if type(nextRank.level) == "number" then
        text = text .. " at " .. nextRank.level
    end
    local cost = UI.MoneyText(nextRank.cost)
    if cost then
        text = text .. ", " .. cost
    end
    return text
end

-- A group's total cost text, with a "+" when a service in it had no
-- cost, so a partial sum never reads as the whole one. Nothing is
-- offered when the group had no cost to show.
local function costText(cost, points)
    if not points then
        return UI.MoneyText(cost)
    end
    if type(cost) ~= "number" or cost <= 0 then
        return nil
    end
    return cost .. (cost == 1 and " point" or " points")
end

local function groupCostText(group)
    local text = costText(group.cost, group.points)
    if not text then
        return nil
    end
    if group.missingCost then
        text = text .. "+"
    end
    return text
end

-- A trainer group's title: what stage it names, how many it holds and,
-- for what is still to buy, the total cost.
function UI.GroupTitle(group)
    local name
    if group.key == "now" then
        name = "Can learn now"
    elseif group.key == "next" then
        name = "Next few levels"
    elseif group.key == "later" then
        name = "Later"
    else
        name = "Known"
    end
    local text = name .. " (" .. #group.services .. ")"
    if group.key ~= "known" and #group.services > 0 then
        local cost = groupCostText(group)
        if cost then
            text = text .. PART_SEPARATOR .. cost
        end
    end
    return text
end

-- Where the next group's services land: the low and high level among
-- them when any carry one, else the character's next level.
local function nextLevelText(group, level)
    local low, high
    for index = 1, #group.services do
        local value = group.services[index].level
        if type(value) == "number" then
            if not low then
                low, high = value, value
            elseif value < low then
                low = value
            elseif value > high then
                high = value
            end
        end
    end
    if low then
        if low == high then
            return " at level " .. low
        end
        return " from level " .. low
    end
    return type(level) == "number" and (" at level " .. (level + 1)) or " next level"
end

-- The trainer view's summary line: what can be trained now and what the
-- next levels bring, each with its cost when one is known. When the next
-- levels bring nothing, the first level that does is named instead.
function UI.TrainerSummary(groups, level)
    local parts = {}
    local now, nextGroup = groups[1], groups[2]
    if #now.services > 0 then
        local text = #now.services .. " ready now"
        local cost = groupCostText(now)
        if cost then
            text = text .. " for " .. cost
        end
        parts[#parts + 1] = text
    else
        parts[#parts + 1] = NOTHING_TO_TRAIN
    end
    if #nextGroup.services > 0 then
        local text = #nextGroup.services .. " more" .. nextLevelText(nextGroup, level)
        local cost = groupCostText(nextGroup)
        if cost then
            text = text .. " for " .. cost
        end
        parts[#parts + 1] = text
    else
        local unlock = Skills.NextUnlock(groups)
        if unlock then
            local text = "Next at level " .. unlock.level .. ": " .. unlock.count
            local cost = groupCostText(unlock)
            if cost then
                text = text .. " for " .. cost
            end
            parts[#parts + 1] = text
        end
    end
    return table.concat(parts, PART_SEPARATOR)
end

-- Layout geometry: the frame width clamped to at least MIN_FRAME_WIDTH; sidebar, list,
-- detail and insets at each width. Non-number input gives the default.
-- The optional view splits the room on the Professions view: the list
-- and detail share what is left of the sidebar and insets evenly, so
-- wide panes fit recipe panes side by side. Every other view keeps the
-- fixed 245 detail pane.
function UI.Geometry(frameWidth, view)
    local fw = type(frameWidth) == "number" and math.max(frameWidth, MIN_FRAME_WIDTH) or DEFAULT_FRAME_WIDTH
    if view == "Professions" then
        -- Half the room each: the list takes the floor, the detail the
        -- remainder, so the two always fill the room exactly.
        local avail = fw - SIDEBAR_WIDTH - 50
        local list = math.floor(avail / 2)
        return {
            frame = fw,
            sidebar = SIDEBAR_WIDTH,
            detail = avail - list,
            list = list,
            insets = 50,
        }
    end
    return {
        frame = fw,
        sidebar = SIDEBAR_WIDTH,
        detail = 245,
        list = fw - SIDEBAR_WIDTH - 245 - 50,
        insets = 50,
    }
end

-- The list well width from Geometry at the given frame width and view.
function UI.ListWidth(frameWidth, view)
    return UI.Geometry(frameWidth, view).list
end

-- True for a finite number: not NaN and not +/- math.huge.
local function isFinite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

-- A validated anchor record, or nil when the points are not anchor point
-- strings or the offsets are not finite numbers.
function UI.PlacementRecord(point, relPoint, x, y)
    if not Skills.IsAnchorPoint(point) or not Skills.IsAnchorPoint(relPoint) then
        return nil
    end
    if not isFinite(x) or not isFinite(y) then
        return nil
    end
    return { point = point, relPoint = relPoint, x = x, y = y }
end

-- Size to build the frame at: the default unless a saved size survives
-- validation. A saved size always wins over the default; the minimum wins on
-- a very small screen; height is free up to the screen. The default width is
-- NOT screen-capped, so a wide screen never stretches an unsaved frame.
function UI.WindowSize(settings, screenWidth, screenHeight)
    local width = DEFAULT_FRAME_WIDTH
    local height = FRAME_HEIGHT
    if type(settings) == "table" then
        if isFinite(settings.windowWidth) and settings.windowWidth > 0 then
            width = math.min(math.max(settings.windowWidth, MIN_FRAME_WIDTH), MAX_FRAME_WIDTH)
            if isFinite(screenWidth) and screenWidth > 0 then
                width = math.max(MIN_FRAME_WIDTH, math.min(width, math.floor(screenWidth)))
            end
        end
        if isFinite(settings.windowHeight) and settings.windowHeight > 0 then
            height = math.max(settings.windowHeight, FRAME_HEIGHT)
            if isFinite(screenHeight) and screenHeight > 0 then
                height = math.max(FRAME_HEIGHT, math.min(height, math.floor(screenHeight)))
            end
        end
    end
    return width, height
end

-- The default anchor, used whenever no valid placement can be restored.
function UI.WindowAnchor()
    return { point = "CENTER", relPoint = "CENTER", x = 0, y = 0 }
end

-- The saved anchor as a PlacementRecord when it fits on the current screen;
-- an off-screen or corrupted position falls back to the default anchor.
function UI.WindowPlacement(settings, screenWidth, screenHeight)
    if type(settings) == "table" and type(settings.windowPoint) == "table" then
        local p = settings.windowPoint
        local record = UI.PlacementRecord(p.point, p.relPoint, p.x, p.y)
        if record
            and (not (isFinite(screenWidth) and screenWidth > 0) or math.abs(record.x) <= screenWidth)
            and (not (isFinite(screenHeight) and screenHeight > 0) or math.abs(record.y) <= screenHeight)
        then
            return record
        end
    end
    return UI.WindowAnchor()
end

-- Bounds the frame build clamps resizing to, kept in one place so callers
-- never hardcode the minimum size.
function UI.MinWindowSize()
    return MIN_FRAME_WIDTH, FRAME_HEIGHT
end

-- Upper width bound for the frame build, matching the saved-size clamp.
function UI.MaxWindowWidth()
    return MAX_FRAME_WIDTH
end

-- Return measured width only when it is a positive finite number, else
-- the fallback. GetWidth may return 0 before layout, and 0 is truthy.
function UI.ChooseWidth(measured, fallback)
    if type(measured) == "number" and measured > 0 and measured < math.huge then
        return measured
    end
    return fallback
end

-- Level column text: "Level 20" for a positive number, else "".
function UI.LevelLabel(level)
    if type(level) == "number" and level > 0 then
        return "Level " .. level
    end
    return ""
end

-- Rank column text: "Rank 3 of 5" when a max is known, else "Rank 3".
function UI.RankLabel(rank, maxRank)
    if type(rank) ~= "number" then
        return ""
    end
    if type(maxRank) == "number" and maxRank > rank then
        return "Rank " .. rank .. " of " .. maxRank
    end
    return "Rank " .. rank
end

-- Profession skill column text: "Skill 150 of 225" when both are
-- numbers, else "".
function UI.SkillLabel(skill, max)
    if type(skill) == "number" and type(max) == "number" then
        return "Skill " .. skill .. " of " .. max
    end
    return ""
end

-- A group title such as "Arcane (7)" returns the name part unchanged and
-- the trailing "(N)" in a dim grey color code. Text without a trailing
-- "(N)" part returns unchanged.
function UI.TitleMarkup(title)
    if type(title) ~= "string" then
        return ""
    end
    local count = string.match(title, " %((%d+)%)$")
    if count then
        local prefix = string.sub(title, 1, #title - #count - 3)
        return prefix .. " |cff808080(" .. count .. ")|r"
    end
    return title
end

-- How much the list well's bottom edge rises for the trainer tab's bar.
-- The bar is 24 px and sits under the list well with an 8 px gap; when
-- the bar is shown, the list well's bottom moves up by that total.
-- hasTrainerSeen is true only when the character has a trainer.seen
-- stamp that is a positive number (meaning the trainer was visited and
-- data was recorded).
function UI.ListBottomOffset(view, hasTrainerSeen, stripState)
    if view == "Trainer" and hasTrainerSeen then
        -- Trainer bar (24 px) plus 8 px gap.
        return 32
    end
    if view == "Spells" and (stripState == "ok" or stripState == "unsupported") then
        -- Strip (80 px) plus 8 px gap. The unsupported state still needs
        -- the strip frame to show a dim line.
        return STRIP_HEIGHT + 8
    end
    return 0
end

-- Key of the next selectable row (entries that have a key and are not
-- titles or messages) one step up (-1) or down (+1) from currentKey,
-- clamped at the ends. With no current key, delta +1 gives the first row
-- and -1 the last. Returns nil when there are no selectable rows.
function UI.NextSelectable(entries, currentKey, delta)
    if type(entries) ~= "table" or #entries == 0 then
        return nil
    end
    local selectable = {}
    for index = 1, #entries do
        local entry = entries[index]
        if type(entry.key) == "string" and not entry.title and not entry.message then
            selectable[#selectable + 1] = { key = entry.key, index = index }
        end
    end
    if #selectable == 0 then
        return nil
    end
    if type(currentKey) ~= "string" or currentKey == "" then
        if delta > 0 then
            return selectable[1].key
        end
        return selectable[#selectable].key
    end
    local currentIndex
    for idx = 1, #selectable do
        if selectable[idx].key == currentKey then
            currentIndex = idx
            break
        end
    end
    if not currentIndex then
        if delta > 0 then
            return selectable[1].key
        end
        return selectable[#selectable].key
    end
    local target = currentIndex + delta
    if target < 1 then
        target = 1
    elseif target > #selectable then
        target = #selectable
    end
    return selectable[target].key
end

-- Trainer bar: countText (e.g. "3 ready now" or "Nothing to train right
-- now") and copper total for the ready group (nil when 0 or missing).
function UI.TrainerBar(groups)
    if type(groups) ~= "table" or #groups < 1 then
        return NOTHING_TO_TRAIN, nil
    end
    local now = groups[1]
    if type(now) ~= "table" or now.key ~= "now" then
        return NOTHING_TO_TRAIN, nil
    end
    if #now.services == 0 then
        return NOTHING_TO_TRAIN, nil
    end
    local countText = #now.services .. " ready now"
    local copper = type(now.cost) == "number" and now.cost > 0 and now.cost or nil
    return countText, copper
end

-- The "next levels" part of the existing TrainerSummary (the text after
-- the first part), "" when none.
function UI.TrainerNextText(groups, level)
    if type(groups) ~= "table" or #groups < 2 then
        return ""
    end
    local nextGroup = groups[2]
    if type(nextGroup) ~= "table" then
        return ""
    end
    if #nextGroup.services > 0 then
        local text = #nextGroup.services .. " more" .. nextLevelText(nextGroup, level)
        local cost = groupCostText(nextGroup)
        if cost then
            text = text .. " for " .. cost
        end
        return text
    end
    local unlock = Skills.NextUnlock(groups)
    if unlock then
        local text = "Next at level " .. unlock.level .. ": " .. unlock.count
        local cost = groupCostText(unlock)
        if cost then
            text = text .. " for " .. cost
        end
        return text
    end
    return ""
end

-- Empty state text for the detail pane: what the view is about when
-- nothing is selected.
function UI.EmptyDetailText(view)
    if view == "Trainer" then
        return "Select a skill."
    elseif view == "Professions" then
        return "Select a profession."
    elseif view == "Pets" then
        return "Select a pet ability."
    end
    return "Select a spell."
end

-- Skill bar fraction: a number 0..1 (0 when invalid).
function UI.SkillBarFraction(skill, max)
    if type(skill) == "number" and type(max) == "number" and max > 0 then
        return math.max(0, math.min(1, skill / max))
    end
    return 0
end

-- Shared rotation options for the strip: rotations table, nameOf function
-- (pcall-wrapped C_Spell.GetSpellName or nil), and locale string.
local function rotationOptions()
    local rotations = type(ns.Rotations) == "table" and ns.Rotations or nil
    local nameOf = nil
    if C_Spell and C_Spell.GetSpellName then
        nameOf = function(id)
            local ok, name = pcall(C_Spell.GetSpellName, id)
            if ok and type(name) == "string" and name ~= "" then
                return name
            end
            return nil
        end
    end
    local locale = GetLocale and GetLocale() or "enUS"
    -- Current shapeshift form, read at call time: nil unless the client
    -- exposes GetShapeshiftFormID and it reports a known form.
    local form = nil
    local getter = type(_G) == "table" and _G.GetShapeshiftFormID or nil
    if type(getter) == "function" then
        form = Skills.CurrentForm(getter)
    end
    return {
        rotations = rotations,
        nameOf = nameOf,
        locale = locale,
        form = form,
    }
end

-- The priority strip state: "hidden", "unsupported" or "ok".
-- options is passed through to RotationFor; when nil, uses the default
-- rotationOptions (enUS locale, no nameOf).
function UI.StripState(record, settings, options)
    if type(settings) ~= "table" or settings.showRotation == false then
        return "hidden"
    end
    if type(record) ~= "table" then
        return "hidden"
    end
    local status = Skills.TalentStatus(record)
    if not status then
        return "hidden"
    end
    local classToken = record.class
    local opts = options or rotationOptions()
    local rotations = opts.rotations or type(ns.Rotations) == "table" and ns.Rotations or nil
    if not rotations or not rotations.classes or not rotations.classes[classToken] then
        return "hidden"
    end
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        locale = opts.locale or "enUS",
        nameOf = opts.nameOf,
        form = opts.form,
    })
    if not result then
        return "hidden"
    end
    if status == "unsupported" then
        return "unsupported"
    end
    return "ok"
end

-- Format a step for display: "(Fireball (on Missile Barrage))".
-- When withIcon is a positive number, prepend |T<icon>:14|t .
function UI.StripStepText(step, withIcon)
    local text = step.text or ""
    if step.note and step.note ~= "" then
        text = text .. " (" .. step.note .. ")"
    end
    if type(withIcon) == "number" and withIcon > 0 and step.icon then
        text = "|T" .. step.icon .. ":14|t " .. text
    end
    return text
end

-- Build a line of numbered steps: "Single: 1 Arcane Wrath (to open)  2 Arcane Missiles ..."
-- label is the prefix ("Single:" or "Groups:"); steps is the list of {text, note, icon};
-- fits(candidateText) returns true when the candidate fits the available width.
-- Returns text, shownCount, truncated. Always shows the first step; caps at 5.
-- Joining is always with two spaces: label + " " + step1 + "  " + step2 + "  " + "..." (two spaces before terminator).
function UI.StripLine(label, steps, fits)
    if type(steps) ~= "table" or #steps == 0 then
        return "", 0, false
    end
    local parts = { label }
    local shown = 0
    for idx, step in ipairs(steps) do
        if idx > 5 then
            parts[#parts + 1] = "..."
            return table.concat(parts, "  "), shown, true
        end
        local candidate
        if shown == 0 then
            -- The first step always fits.
            candidate = label .. " 1 " .. UI.StripStepText(step)
        else
            candidate = table.concat(parts, "  ") .. "  " .. (idx) .. " " .. UI.StripStepText(step)
        end
        if idx > 1 and fits and not fits(candidate) then
            parts[#parts + 1] = "..."
            return table.concat(parts, "  "), shown, true
        end
        -- Add the step.
        if shown == 0 then
            parts[1] = label .. " 1 " .. UI.StripStepText(step)
        else
            parts[#parts + 1] = (idx) .. " " .. UI.StripStepText(step)
        end
        shown = shown + 1
    end
    return table.concat(parts, "  "), shown, false
end

-- Full tooltip lines for the strip: title, instruction, numbered single
-- steps, then Groups heading and numbered aoe steps.
function UI.StripTooltipLines(result)
    if type(result) ~= "table" then
        return {}
    end
    local lines = {}
    lines[#lines + 1] = result.title or ""
    lines[#lines + 1] = "Cast the highest one that is ready."
    if type(result.single) == "table" and #result.single > 0 then
        for idx, step in ipairs(result.single) do
            lines[#lines + 1] = tostring(idx) .. ". " .. UI.StripStepText(step)
        end
    end
    if type(result.aoe) == "table" and #result.aoe > 0 then
        lines[#lines + 1] = "Groups:"
        for idx, step in ipairs(result.aoe) do
            lines[#lines + 1] = tostring(idx) .. ". " .. UI.StripStepText(step)
        end
    end
    return lines
end

-- The strip title, with a stale date when applicable.
function UI.StripTitle(result, dateFn)
    if type(result) ~= "table" then
        return ""
    end
    local title = result.title or ""
    if result.stale and result.talentsAt and type(dateFn) == "function" then
        local dateText = dateFn("%Y-%m-%d", result.talentsAt)
        title = title .. "  ·  Talents as of " .. dateText
    end
    return title
end

-- Set a manual build choice on a record. "auto" stores nil.
function UI.StripBuildChoice(record, key)
    if type(key) ~= "string" or key == "auto" or key == "" then
        record.rotationBuild = nil
    else
        record.rotationBuild = key
    end
    return record.rotationBuild
end

-- The saved build choice or "auto".
function UI.StripBuildSelected(record)
    local rb = type(record) == "table" and record.rotationBuild or nil
    if type(rb) == "string" and rb ~= "" then
        return rb
    end
    return "auto"
end

-- Stats and description for a detail pane row with a spell id: cast
-- time and range from GetSpellInfo, description from
-- GetSpellDescription with the tooltip lines as fallback (the name and
-- rank text are filtered out of the fallback). Returns stats (list or
-- nil) and description (string or nil). Shared by spell rows, trainer
-- services and pet abilities, which all carry a spell id.
local function spellDetails(spellID, name, rankText, apiInj)
    -- Stats: cast time and range from the api.
    local stats = {}
    if type(apiInj.GetSpellInfo) == "function" then
        local ok, info = pcall(apiInj.GetSpellInfo, spellID)
        if ok and type(info) == "table" then
            if type(info.castTime) == "number" then
                if info.castTime == 0 then
                    stats[#stats + 1] = "Instant"
                else
                    stats[#stats + 1] = (info.castTime / 1000) .. " sec cast"
                end
            end
            -- Melee and self spells report 0, which is no range to show.
            if type(info.maxRange) == "number" and info.maxRange > 0 then
                if type(info.minRange) == "number" and info.minRange > 0 then
                    stats[#stats + 1] = info.minRange .. " to " .. info.maxRange .. " yd range"
                else
                    stats[#stats + 1] = info.maxRange .. " yd range"
                end
            end
        end
    end

    -- Description from GetSpellDescription, fallback to tooltip lines.
    local description
    if type(apiInj.GetSpellDescription) == "function" then
        local ok, desc = pcall(apiInj.GetSpellDescription, spellID)
        if ok and type(desc) == "string" and desc ~= "" then
            description = desc
        end
    end
    if not description and type(apiInj.TooltipLines) == "function" then
        local ok, lines = pcall(apiInj.TooltipLines, spellID)
        if ok and type(lines) == "table" then
            -- Filter: remove lines that are just the name, bare rank text,
            -- or the exact rank text.
            local filtered = {}
            for _, line in ipairs(lines) do
                if type(line) == "string" and line ~= name
                    and line ~= rankText
                    and not string.match(line, "^Rank %d+") then
                    filtered[#filtered + 1] = line
                end
            end
            if #filtered > 0 then
                description = table.concat(filtered, "\n")
            end
        end
    end
    return #stats > 0 and stats or nil, description
end

-- Detail pane content for a list entry. api is injected:
--   { GetSpellInfo = fn(spellID) -> { castTime, minRange, maxRange } | nil,
--     GetSpellDescription = fn(spellID) -> string | nil,
--     TooltipLines = fn(spellID) -> list of strings | nil }
-- Returns nil for a nil entry.
function UI.DetailFor(entry, record, api)
    if not entry or not entry.detail then
        return nil
    end
    local detail = entry.detail
    local kind = detail.kind

    if kind == "spell" then
        local row = detail.row
        if not row then
            return nil
        end
        local icon = row.icon
        local name = row.name or ""
        local rank = UI.RankText(row.rank, row.maxRank)
        local apiInj = type(api) == "table" and api or {}

        -- Meta line: school and level.
        local pieces = {}
        if type(row.line) == "string" and row.line ~= "" then
            pieces[#pieces + 1] = row.line
        end
        if row.passive == true then
            pieces[#pieces + 1] = "Passive"
        elseif type(row.level) == "number" and row.level > 0 then
            pieces[#pieces + 1] = "Level " .. row.level
        end
        local meta = #pieces > 0 and table.concat(pieces, "  ·  ") or nil

        -- Stats and description, from the shared spell helper.
        local stats, description = spellDetails(row.spellID, name, rank, apiInj)

        -- Status and cost for spells with a next rank.
        local status
        local cost
        local nextRank = row.nextRank
        if nextRank then
            if nextRank.ready then
                status = "Next rank ready to train"
            elseif type(nextRank.level) == "number" then
                status = "Next rank at level " .. nextRank.level
            end
            cost = UI.MoneyText(nextRank.cost)
        end

        return {
            icon = icon,
            name = name,
            rank = rank,
            meta = meta,
            stats = stats,
            description = description,
            status = status,
            cost = cost,
            kind = "spell",
        }
    end

    if kind == "service" then
        local service = detail.service
        local statusKey = detail.status
        if not service then
            return nil
        end
        local icon = service.icon
        local name = service.name or ""
        local rank = UI.RankText(service.rank)
        local metaPieces = {}
        if type(service.level) == "number" and service.level > 0 then
            metaPieces[#metaPieces + 1] = "Level " .. service.level
        end
        local meta = #metaPieces > 0 and table.concat(metaPieces, "  ·  ") or nil
        local status
        if statusKey == "now" then
            status = "Ready to train"
        elseif statusKey == "next" then
            if type(service.level) == "number" then
                status = "Later, level " .. service.level
            else
                status = "Later"
            end
        elseif statusKey == "later" then
            if type(service.level) == "number" then
                status = "Later, level " .. service.level
            else
                status = "Later"
            end
        elseif statusKey == "known" then
            status = "Known"
        end
        local cost = costText(service.cost, service.points)
        -- A service carries its rank's spell id from the trainer
        -- tooltip, so the pane shows the same stats and description a
        -- spell row gets. Rows saved before the id was read have none.
        local stats, description
        if type(service.spellID) == "number" then
            local apiInj = type(api) == "table" and api or {}
            stats, description = spellDetails(service.spellID, name, rank, apiInj)
        end
        return {
            icon = icon,
            name = name,
            rank = rank,
            meta = meta,
            status = status,
            cost = cost,
            stats = stats,
            description = description,
            kind = "service",
        }
    end

    if kind == "petability" then
        local ability = detail.ability
        local rank = UI.RankText(Skills.RankNumber(ability.rank))
        -- Pet abilities carry the spell id they were read with, so the
        -- pane shows the same stats and description a spell row gets.
        local stats, description
        if type(ability.spellID) == "number" then
            local apiInj = type(api) == "table" and api or {}
            stats, description = spellDetails(ability.spellID, ability.name, rank, apiInj)
        end
        return {
            icon = ability.icon,
            name = ability.name,
            rank = rank,
            stats = stats,
            description = description,
            kind = kind,
        }
    end

    if kind == "recipe" then
        local recipe = detail.recipe
        if type(recipe) ~= "table" then
            return nil
        end
        -- RecipePane owns the icon, the Makes line, the difficulty stats
        -- and the reagent lines now; the pane module always loads from
        -- the toc, so a missing module simply leaves no detail.
        local pane = ns.RecipePane
        if type(pane) ~= "table" or type(pane.Detail) ~= "function" then
            return nil
        end
        local apiInj = type(api) == "table" and api or {}
        -- guid, skillsDB, bagsDB and now come from the injected Recipe
        -- api; old callers pass none of them and the pane degrades.
        local injected = type(apiInj.Recipe) == "table" and apiInj.Recipe or nil
        local professions = type(record) == "table" and record.professions or nil
        local professionRecord
        if type(professions) == "table" then
            professionRecord = professions[detail.profession]
        end
        return pane.Detail({
            recipe = recipe,
            professionName = detail.profession,
            profession = professionRecord,
            guid = injected and injected.guid or nil,
            skillsDB = injected and injected.skillsDB or nil,
            bagsDB = injected and injected.bagsDB or nil,
            now = injected and injected.now or nil,
            difficulty = UI.RecipeDifficulty,
            api = apiInj,
        })
    end

    if kind == "profession" then
        local name = detail.name or ""
        local profession = detail.profession
        local known, total = 0, 0
        local hasRecipes = false
        local seen = false
        if type(profession) == "table" then
            known, total = Skills.RecipeCounts(profession)
            hasRecipes = total > 0
            seen = type(profession.recipesSeen) == "number" and profession.recipesSeen > 0
        end
        local status
        if hasRecipes then
            status = "Recipes " .. known .. "/" .. total
        elseif seen then
            status = "No recipes"
        else
            status = "Not recorded yet"
        end
        return {
            icon = type(profession) == "table" and profession.icon or nil,
            name = name,
            status = status,
            kind = "profession",
        }
    end

    return nil
end

-- The sort and group buttons' labels.
function UI.SortLabel(sort)
    return sort == "name" and "Sort: Name" or "Sort: Level"
end

-- The Sort dropdown's choices: the dropdown shows both and marks the
-- current one; the closed button's text stays SortLabel.
function UI.SortOptions()
    return {
        { value = "level", label = "Level" },
        { value = "name", label = "Name" },
    }
end

function UI.GroupLabel(group)
    return group == "none" and "Group: None" or "Group: School"
end

-- The Group button shows on the Spells view with no tab selected, for
-- a character whose spells have tabs to group by.
function UI.ShowsGroupButton(view, tab, tabCount)
    return view == "Spells" and tab == nil and tabCount > 0
end

-- The can make filter's controls: a check box plus a source dropdown.
-- They show on the Professions view only, and only for a character
-- whose bags this addon has scanned: without a bags save there is
-- nothing to count crafts from.
function UI.ShowsCanMakeControls(view, hasBags)
    return view == "Professions" and hasBags == true
end

-- The check box's label: it reads on with the dropdown that names the
-- source the filter counts crafts from.
UI.CanMakeCheckLabel = "Only what I can make, using"

-- The dropdown's choices: fresh list every call, so callers cannot
-- mutate the shared one by picking a value.
function UI.UsingOptions()
    return {
        { value = "bags", label = "my bags" },
        { value = "bankmail", label = "my bags, bank and mail" },
        { value = "all", label = "all characters" },
    }
end

-- A source value's dropdown label; anything unknown falls back to the
-- bags choice, the same way the filter treats a missing save.
function UI.UsingLabel(value)
    if value == "bankmail" then
        return "my bags, bank and mail"
    elseif value == "all" then
        return "all characters"
    end
    return "my bags"
end

-- The detail pane's line when the filter empties the list: it names the
-- source the filter counted, so the player knows what to fill.
function UI.EmptyUsingMessage(using)
    if using == "bankmail" then
        return "Nothing in your bags, bank or mail makes a recipe right now."
    elseif using == "all" then
        return "Nothing on any character makes a recipe right now."
    end
    return "Nothing in your bags makes a recipe right now."
end

-- Where the detail title sits: beside the recipe's icon when one is
-- drawn, against the pane's edge when none is.
function UI.DetailTitleLayout(hasIcon)
    if hasIcon == true then
        return { nameAnchor = "icon", textLeft = 46 }
    end
    return { nameAnchor = "child", textLeft = 4 }
end

-- Bag and trade skill data events that ask for a refresh; anything else
-- is ignored. Kept as data so the check works before any frame exists.
local DATA_EVENTS = {
    BAG_UPDATE_DELAYED = true,
    BANKFRAME_CLOSED = true,
    MAIL_INBOX_UPDATE = true,
    TRADE_SKILL_SHOW = true,
    TRADE_SKILL_LIST_UPDATE = true,
    SKILL_LINES_CHANGED = true,
}
-- The Plan tab rebuilds its plan only when asked; a data event marks it
-- stale so the next refresh rebuilds once, in the same debounced refresh
-- the other views use.
function UI.InvalidatePlan()
    if type(UI.planHost) == "table" and type(ns.PlanWindow) == "table" then
        ns.PlanWindow.Invalidate(UI.planHost)
    end
end

local refreshQueued = false
local refreshWaiting = false

-- One bag or trade skill event: schedule one debounced refresh. The one
-- second delay lets the bag addon finish saving before the list rereads
-- it, and many events in a row queue a single timer. Combat defers the
-- refresh to PLAYER_REGEN_ENABLED instead of refreshing mid fight.
function UI.OnDataEvent(event, inCombat)
    if event == "PLAYER_REGEN_ENABLED" then
        if not refreshWaiting then
            return "ignored"
        end
        refreshWaiting = false
    elseif not DATA_EVENTS[event] then
        return "ignored"
    elseif inCombat == true then
        refreshWaiting = true
        return "waiting"
    end
    -- Already queued: the pending timer will refresh with the newest
    -- data, so nothing new is scheduled.
    if refreshQueued then
        return "scheduled"
    end
    refreshQueued = true
    local timer = _G.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(1, function()
            refreshQueued = false
            -- A refresh touches secured widgets, which combat forbids: it
            -- waits for the regen event instead of running mid fight.
            if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
                refreshWaiting = true
                return
            end
            UI.InvalidatePlan()
            UI.Refresh()
        end)
    else
        -- No timer api (tests, odd environments): refresh right away.
        refreshQueued = false
        UI.InvalidatePlan()
        UI.Refresh()
    end
    return "scheduled"
end

-- A recipe group's difficulty words and colors, by saved diff number.
local RECIPE_DIFFICULTY = {
    [0] = { "Orange", "ff8040" },
    [1] = { "Yellow", "ffff00" },
    [2] = { "Green", "40c040" },
    [3] = { "Grey", "808080" },
}

-- The word and color for a recipe's difficulty number; anything else
-- (nil, a string, an out-of-range number) has none.
function UI.RecipeDifficulty(diff)
    if type(diff) ~= "number" then
        return nil, nil
    end
    local entry = RECIPE_DIFFICULTY[diff]
    if not entry then
        return nil, nil
    end
    return entry[1], entry[2]
end

-- Whether the pane of a recipe shows this item: true only when the
-- entry is a recipe detail whose output item or reagent list is the
-- item, so its pane redraws when the name arrives. Unlearned recipes
-- count too, because they carry out and r as well.
function UI.RecipeUsesItem(entry, itemID)
    if type(itemID) ~= "number" then
        return false
    end
    if type(entry) ~= "table" then
        return false
    end
    if type(entry.detail) ~= "table" then
        return false
    end
    if entry.detail.kind ~= "recipe" then
        return false
    end
    if type(entry.detail.recipe) ~= "table" then
        return false
    end
    if entry.detail.recipe.out == itemID then
        return true
    end
    if type(entry.detail.recipe.r) ~= "table" then
        return false
    end
    for index = 1, #entry.detail.recipe.r do
        local reagent = entry.detail.recipe.r[index]
        if type(reagent) == "table" and reagent.id == itemID then
            return true
        end
    end
    return false
end

-- Whether a group is closed: the player's last click, else its default.
-- Unlearned recipe groups start closed (a long list that is rarely the
-- point); known groups and every other key follow CLOSED_BY_DEFAULT,
-- so known recipe groups start open.
function UI.IsClosed(closed, key)
    local state
    if type(closed) == "table" then
        state = closed[key]
    end
    if state == nil then
        if type(key) == "string" and string.sub(key, 1, 10) == "unlearned:" then
            return true
        end
        return CLOSED_BY_DEFAULT[key] == true
    end
    return state
end

-- The spells view's summary line: how many spells, and how many of them
-- have a rank ready to train.
function UI.SpellsSummary(rows)
    local ready = 0
    for index = 1, #rows do
        local nextRank = rows[index].nextRank
        if nextRank and nextRank.ready then
            ready = ready + 1
        end
    end
    local text = #rows .. (#rows == 1 and " spell" or " spells")
    if ready > 0 then
        text = text .. PART_SEPARATOR .. ready .. " with a new rank ready to train"
    end
    return text
end

-- Saved profession names, alphabetical for the Professions list; a key
-- that is not a string, or a value that is not a table, is skipped the
-- way a repair left them.
function UI.SortedProfessionNames(record)
    local names = {}
    local professions = type(record) == "table" and record.professions or nil
    if type(professions) == "table" then
        for name, profession in pairs(professions) do
            if type(name) == "string" and type(profession) == "table" then
                names[#names + 1] = name
            end
        end
    end
    table.sort(names)
    return names
end

-- Message for the Spells view when no spell name was saved: the line
-- saying how to fill it; nil once one is.
function UI.SpellsEmptyMessage(record)
    if #Skills.SpellRows(record) == 0 then
        return string.format(SPELLS_HOW, UI.DisplayName(record))
    end
    return nil
end

-- Message for the Trainer view when this character never visited the
-- trainer: the line saying how to fill it; nil once a visit was recorded.
function UI.TrainerEmptyMessage(record)
    local trainer = type(record) == "table" and record.trainer or nil
    if not (type(trainer) == "table" and type(trainer.seen) == "number"
        and trainer.seen > 0) then
        return string.format(TRAINER_HOW, UI.DisplayName(record))
    end
    return nil
end

-- Message for the Professions view when nothing was recorded yet: the
-- line saying how to fill it.
function UI.ProfessionsEmptyMessage(record)
    if #UI.SortedProfessionNames(record) == 0 then
        return string.format(PROFESSIONS_HOW, UI.DisplayName(record))
    end
    return nil
end

-- A not-recorded view's placeholder lines: the state, then the line
-- saying how to fill it, both grey.
function UI.NotRecordedEntries(how)
    return { { message = NOT_RECORDED, grey = true }, { message = how, grey = true } }
end

local function noMatch(query, noun)
    if query == "" then
        return { { message = "Empty" } }
    end
    return { { message = string.format(NO_MATCH_FORMAT, noun, query) } }
end

local function titleEntry(text, key, closed)
    return { title = text, key = key, closed = UI.IsClosed(closed, key) }
end

local function trainerEntries(record, options)
    local query = options.query
    local message = UI.TrainerEmptyMessage(record)
    if message then
        return UI.NotRecordedEntries(message), ""
    end
    local level = record.level
    local groups = Skills.TrainerGroups(record, query, options.sort)
    local entries = {}
    for index = 1, #groups do
        local group = groups[index]
        -- An empty group is left out; the summary line says when nothing
        -- is ready to train. A closed group keeps only its title.
        if #group.services > 0 then
            local title = titleEntry(UI.GroupTitle(group), "trainer:" .. group.key, options.closed)
            entries[#entries + 1] = title
            for serviceIndex = 1, title.closed and 0 or #group.services do
                local service = group.services[serviceIndex]
                entries[#entries + 1] = {
                    key = "service:" .. service.name .. ":" .. tostring(service.rank or 0),
                    icon = service.icon,
                    name = service.name,
                    rank = UI.RankLabel(service.rank),
                    level = UI.LevelLabel(service.level),
                    right = "",
                    ready = group.key == "now",
                    dim = service.superseded or nil,
                    detail = { kind = "service", service = service, status = group.key },
                }
            end
        end
    end
    local summary = UI.TrainerSummary(Skills.TrainerGroups(record), level)
    if #entries == 0 then
        return noMatch(query, "skills"), query ~= "" and "" or summary
    end
    return entries, summary
end

local function spellEntry(row)
    local nextRank = row.nextRank
    return {
        key = "spell:" .. row.name,
        icon = row.icon,
        name = row.name,
        spellID = row.spellID,
        rank = UI.RankLabel(row.rank, row.maxRank),
        -- No level column in spell rows; the level stays in the detail pane.
        level = "",
        right = "",
        ready = nextRank and nextRank.ready or nil,
        dim = nil,
        detail = { kind = "spell", row = row },
    }
end

local function inTab(row, tab)
    return tab == nil or row.line == tab
end

-- The Spells view: one tab's spells as a flat list, or every spell,
-- grouped under its spell book tab (book order, "Other" last for spells
-- saved before tabs were) or flat with group "none".
local function spellEntries(record, options)
    local message = UI.SpellsEmptyMessage(record)
    if message then
        return UI.NotRecordedEntries(message), ""
    end
    local tab = options.tab
    local rows = {}
    local all = Skills.SpellRows(record, options.query, options.sort)
    for index = 1, #all do
        if inTab(all[index], tab) then
            rows[#rows + 1] = all[index]
        end
    end
    if #rows == 0 then
        return noMatch(options.query, "spells"), ""
    end
    local tabRows = {}
    local unfiltered = Skills.SpellRows(record)
    for index = 1, #unfiltered do
        if inTab(unfiltered[index], tab) then
            tabRows[#tabRows + 1] = unfiltered[index]
        end
    end
    local summary = UI.SpellsSummary(tabRows)
    local entries = {}
    local lines = Skills.SpellLines(record)
    -- A save from before tabs were recorded has none: a single "Other"
    -- heading would say nothing, so it lists flat.
    if tab ~= nil or options.group == "none" or #lines == 0 then
        for index = 1, #rows do
            entries[index] = spellEntry(rows[index])
        end
        return entries, summary
    end
    -- One group per tab in book order, then the spells with no tab under
    -- "No tab"; a real tab of any name stays its own group.
    local order = {}
    for index = 1, #lines do
        order[#order + 1] = { name = lines[index].name, line = lines[index].name }
    end
    order[#order + 1] = { name = OTHER_GROUP, key = "spells:" }
    for index = 1, #order do
        local group = order[index]
        local members = {}
        for rowIndex = 1, #rows do
            if rows[rowIndex].line == group.line then
                members[#members + 1] = rows[rowIndex]
            end
        end
        if #members > 0 then
            local key = group.key or ("spells:" .. group.name)
            local title = titleEntry(group.name .. " (" .. #members .. ")", key, options.closed)
            entries[#entries + 1] = title
            for rowIndex = 1, title.closed and 0 or #members do
                entries[#entries + 1] = spellEntry(members[rowIndex])
            end
        end
    end
    return entries, summary
end

-- The recipe rows under one profession's row: a "You know (K)" title
-- over the kept known rows, then, when unlearned recipes are kept, a
-- "Not learned (U)" title over them. ProfList does the sorting (known
-- rows by difficulty color, then name) and the using filter, so this
-- only narrows by search and lays the rows out. A group with nothing
-- kept gets no title at all, so a title never floats above empty
-- space. While searching, only matching recipes are kept and both
-- groups are forced open; with the filter active the known group is
-- forced open and the unlearned one is dropped by ProfList. facts
-- carries what ProfList needs: the character's guid, the stock index
-- and the filter source.
local function recipeEntries(profession, professionName, query, closed, facts)
    if type(profession) ~= "table" or type(profession.recipes) ~= "table" then
        return {}, false, false
    end
    local profList = ns.ProfList
    if type(profList) ~= "table" or type(profList.Rows) ~= "function" then
        -- No pane module, no rows: an empty result, the way the old
        -- guard answered.
        return {}, false, false
    end
    local result = profList.Rows({
        profession = profession,
        guid = facts.guid,
        index = facts.index,
        difficulty = UI.RecipeDifficulty,
        using = facts.using,
    })
    local searching = type(query) == "string" and query ~= ""
    local matched = 0
    if searching then
        for _, item in ipairs(result.known) do
            if Skills.MatchesSearch(item.recipe.name, query) then
                matched = matched + 1
            end
        end
        for _, item in ipairs(result.unlearned) do
            if Skills.MatchesSearch(item.recipe.name, query) then
                matched = matched + 1
            end
        end
    end
    -- A search with no match keeps nothing: under the filter the
    -- profession must not be listed at all, not forced open whole.
    if result.active and searching and matched == 0 then
        return {}, false, result.active
    end
    local knownKept = {}
    local unlearnedKept = {}
    local forceOpen = false
    if searching and matched > 0 then
        -- Only the matching recipes, and the groups open to show them.
        for _, item in ipairs(result.known) do
            if Skills.MatchesSearch(item.recipe.name, query) then
                knownKept[#knownKept + 1] = item
            end
        end
        for _, item in ipairs(result.unlearned) do
            if Skills.MatchesSearch(item.recipe.name, query) then
                unlearnedKept[#unlearnedKept + 1] = item
            end
        end
        forceOpen = true
    else
        for _, item in ipairs(result.known) do
            knownKept[#knownKept + 1] = item
        end
        for _, item in ipairs(result.unlearned) do
            unlearnedKept[#unlearnedKept + 1] = item
        end
    end
    -- An active filter always has something to show when anything is
    -- kept: the known group opens the way a search with matches does.
    if result.active then
        forceOpen = true
    end
    if #knownKept == 0 and #unlearnedKept == 0 then
        return {}, false, result.active
    end
    local entries = {}
    local function addRows(list, unlearned)
        for _, item in ipairs(list) do
            local recipe = item.recipe
            local idPart
            if type(recipe.recipeID) == "number" then
                idPart = recipe.recipeID
            else
                idPart = "#" .. item.index
            end
            local entry = {
                key = "recipe:" .. professionName .. ":" .. idPart,
                name = recipe.name,
                detail = { kind = "recipe", recipe = recipe, profession = professionName },
            }
            -- Unlearned rows read grey and carry no color, no rank and
            -- no right hand text; known rows earn their difficulty
            -- color and ProfList's right hand text.
            if unlearned then
                entry.grey = true
            else
                entry.grey = false
                entry.nameColor = item.color
                if type(item.right) == "string" and item.right ~= "" then
                    entry.rank = item.right
                end
            end
            if type(recipe.icon) == "number" then
                entry.icon = recipe.icon
            end
            entries[#entries + 1] = entry
        end
    end
    if #knownKept > 0 then
        local title = titleEntry("You know (" .. #knownKept .. ")",
            "known:" .. professionName, closed)
        if forceOpen then
            title.closed = false
        end
        entries[#entries + 1] = title
        -- A closed title stands alone; its rows stay hidden.
        if not title.closed then
            addRows(knownKept, false)
        end
    end
    if #unlearnedKept > 0 and not result.active then
        local title = titleEntry("Not learned (" .. #unlearnedKept .. ")",
            "unlearned:" .. professionName, closed)
        if forceOpen then
            title.closed = false
        end
        entries[#entries + 1] = title
        if not title.closed then
            addRows(unlearnedKept, true)
        end
    end
    return entries, forceOpen, result.active
end

local function professionEntries(record, options)
    local query = options.query
    local message = UI.ProfessionsEmptyMessage(record)
    if message then
        return UI.NotRecordedEntries(message), ""
    end
    -- Only the three source names count as a filter; anything else
    -- filters nothing.
    local using = options.using
    if using ~= "bags" and using ~= "bankmail" and using ~= "all" then
        using = nil
    end
    -- Recipe rows need the stock index for their craft counts too, not
    -- just the filter; Stock.Get memoizes, so the bags are scanned once
    -- however many recipes read the index afterwards.
    local stock = ns.Stock and ns.Stock.Get(options.bagsDB) or nil
    -- Stock.Get builds an index from whatever bags save it is handed, so
    -- an index existing does not mean this character has a record in it;
    -- Known is what says the viewed guid's bags were scanned. Known is
    -- read at call time through ns.Stock because another module fills it
    -- in, and the guard keeps older builds without it working.
    local known = false
    if type(ns.Stock) == "table" and type(ns.Stock.Known) == "function" then
        known = ns.Stock.Known(stock, options.guid) == true
    end
    -- The bags filter stays inactive for a character whose bags were
    -- never scanned: an unscanned list cannot prove a recipe
    -- unmakeable. The wider sources still filter an unscanned
    -- character. And the index is withheld in that case, so the rows
    -- never borrow another character's bag counts as their rank.
    local active = stock ~= nil and using ~= nil
        and (using ~= "bags" or known)
    local facts = { guid = options.guid, index = stock, using = using }
    if using == "bags" and not known then
        facts.index = nil
    end
    local entries = {}
    local anyUnrecorded = false
    local names = UI.SortedProfessionNames(record)
    for index = 1, #names do
        local name = names[index]
        local profession = record.professions[name]
        local recipeList, recipeMatched, filterActive = recipeEntries(profession, name, query,
            options.closed, facts)
        -- With the filter active a profession with nothing kept is not
        -- listed, searching or not; without it an empty recipeList still
        -- shows the profession row.
        if not (filterActive and #recipeList == 0) then
            -- A recipe-name hit shows the profession even when its own
            -- name does not match.
            if Skills.MatchesSearch(name, query) or recipeMatched then
                local _, total = Skills.RecipeCounts(profession)
                local skillText = ""
                local fraction = 0
                if type(profession.skill) == "number" and type(profession.max) == "number" then
                    skillText = UI.SkillLabel(profession.skill, profession.max)
                    fraction = UI.SkillBarFraction(profession.skill, profession.max)
                end
                -- A profession without recipes seen counts as unrecorded.
                if total == 0 and type(profession.recipesSeen) ~= "number" then
                    anyUnrecorded = true
                end
                entries[#entries + 1] = {
                    key = "profession:" .. name,
                    icon = type(profession) == "table" and profession.icon or nil,
                    name = name,
                    skillText = skillText,
                    fraction = fraction,
                    tall = true,
                    right = "",
                    detail = { kind = "profession", name = name, profession = profession },
                }
                for recipeIndex = 1, #recipeList do
                    entries[#entries + 1] = recipeList[recipeIndex]
                end
            end
        end
    end
    if #entries == 0 then
        -- The bags message is the filter's answer, so it only makes sense
        -- when no search is narrowing the list; a query that kept nothing
        -- is a search miss and reads as one.
        local queryEmpty = query == nil or query == ""
        if active and queryEmpty then
            -- Nothing craftable in the chosen source: one grey line
            -- naming that source instead of the no-match text, so the
            -- filter's result reads as bags, not as a search that found
            -- nothing.
            return { { message = UI.EmptyUsingMessage(using), grey = true } }, ""
        end
        return noMatch(query, "skills"), ""
    end
    if anyUnrecorded then
        entries[#entries + 1] = { message = string.format(PROFESSIONS_HOW, UI.DisplayName(record)), grey = true }
    end
    -- The craft counts in this list come from the viewed character's
    -- saved bags, so the summary says how old that save is; a fresh
    -- save and a missing one need no caveat.
    local summary = ""
    if type(options.guid) == "string" and type(options.bagsDB) == "table"
        and type(options.bagsDB.characters) == "table" then
        local bagRecord = options.bagsDB.characters[options.guid]
        if type(bagRecord) == "table" then
            local lastSeen = bagRecord.lastSeen
            if type(lastSeen) == "number" and type(options.now) == "number" then
                local age = options.now - lastSeen
                if age >= 86400 then
                    local days = math.floor(age / 86400)
                    -- A plain if instead of and/or: the word choice is a
                    -- value, not a boolean, and "0 days ago" must stay.
                    local span = " days ago"
                    if days == 1 then
                        span = " day ago"
                    end
                    summary = "Bag counts from " .. days .. span
                end
            elseif type(lastSeen) ~= "number" and type(bagRecord.bagItems) == "table" then
                -- A bag list with no numeric lastSeen is undated; the
                -- counts are real but their age is unknowable.
                summary = "Bag counts have no date"
            end
        end
    end
    return entries, summary
end

-- A pet's title: its name and family, its level, and for a hunter's pet
-- the training points it has left.
local function petTitle(pet)
    local text = pet.name .. " (" .. pet.family .. ")"
    if pet.level then
        text = text .. ", level " .. pet.level
    end
    if pet.points then
        local left = pet.points.total - pet.points.used
        text = text .. ", " .. left .. (left == 1 and " point left" or " points left")
    end
    return text
end

local function petEntries(record, options)
    local how = type(record) == "table" and PETS_HOW[record.class] or nil
    if not how then
        return { { message = NO_PETS, grey = true } }, ""
    end
    local pets = Skills.Pets(record)
    if #pets == 0 and not record.petTrainer and not record.grimoires
        and not record.petSkills then
        return UI.NotRecordedEntries(string.format(how, UI.DisplayName(record))), ""
    end
    local entries = {}
    for index = 1, #pets do
        local pet = pets[index]
        local key = "pet:" .. pet.family .. "|" .. pet.name
        local rows = {}
        for abilityIndex = 1, #pet.abilities do
            local ability = pet.abilities[abilityIndex]
            if ability.name and Skills.MatchesSearch(ability.name, options.query) then
                rows[#rows + 1] = {
                    key = key .. ":" .. ability.spellID,
                    icon = ability.icon,
                    name = ability.name,
                    spellID = ability.spellID,
                    rank = UI.RankLabel(Skills.RankNumber(ability.rank)),
                    level = "",
                    right = "",
                    detail = { kind = "petability", ability = ability },
                }
            end
        end
        -- While searching, a pet with nothing that matches is left out.
        if #rows > 0 or options.query == "" then
            local title = titleEntry(petTitle(pet), key, options.closed)
            entries[#entries + 1] = title
            for rowIndex = 1, title.closed and 0 or #rows do
                entries[#entries + 1] = rows[rowIndex]
            end
        end
    end
    -- Beast Training lists one pet at a time, so its groups name that pet.
    local trainer = record.class == "HUNTER" and record.petTrainer or nil
    local trained = trainer and record.pets and record.pets[trainer.pet] or nil
    local prefix = trained and (trained.name .. ": ") or ""
    local groups = Skills.PetTraining(record, options.query, options.sort)
    for index = 1, #groups do
        local group = groups[index]
        if #group.services > 0 then
            local title = titleEntry(prefix .. UI.GroupTitle(group), "pettraining:" .. group.key,
                options.closed)
            entries[#entries + 1] = title
            for serviceIndex = 1, title.closed and 0 or #group.services do
                local service = group.services[serviceIndex]
                entries[#entries + 1] = {
                    key = "pettraining:" .. service.name .. ":" .. tostring(service.rank or 0),
                    icon = service.icon,
                    name = service.name,
                    rank = UI.RankLabel(service.rank),
                    level = UI.LevelLabel(service.level),
                    right = costText(service.cost, service.points) or "",
                    ready = group.key == "now",
                    detail = { kind = "service", service = service, status = group.key },
                }
            end
        end
    end
    -- The pet trainer NPC's own list, in the same groups but priced in
    -- copper, so the cost reads as money.
    local skillGroups = Skills.PetSkillGroups(record, options.query, options.sort)
    for index = 1, #skillGroups do
        local group = skillGroups[index]
        if #group.services > 0 then
            local title = titleEntry("Pet trainer: " .. UI.GroupTitle(group),
                "petskill:" .. group.key, options.closed)
            entries[#entries + 1] = title
            for serviceIndex = 1, title.closed and 0 or #group.services do
                local service = group.services[serviceIndex]
                entries[#entries + 1] = {
                    key = "petskill:" .. service.name .. ":" .. tostring(service.rank or 0),
                    icon = service.icon,
                    name = service.name,
                    rank = UI.RankLabel(service.rank),
                    level = UI.LevelLabel(service.level),
                    right = costText(service.cost, service.points) or "",
                    ready = group.key == "now",
                    detail = { kind = "service", service = service, status = group.key },
                }
            end
        end
    end
    if #entries == 0 then
        return noMatch(options.query, "pet abilities"), ""
    end
    return entries, ""
end

-- What a view draws for a character: a list of entries and the summary
-- line above it. An entry is a group title ({ title, key, closed }), a
-- placeholder line ({ message, grey }) or a row ({ icon, name, rank,
-- level, right, color, spellID, rankInline }); rankInline draws the rank grey
-- after the name instead of in the rank column. options: query keeps
-- only matching names, sort is "level" or "name", group is "school" or
-- "none" (Spells), tab is a spell book tab name or nil for all (Spells),
-- closed maps a group key to the player's open or closed choice; guid,
-- bagsDB and using feed the recipe rows' using filter (guid is the
-- character's guid, bagsDB the bags save the index is built from, and
-- using the filter source: nil, "bags", "bankmail" or "all"); now
-- is the current time, so the Professions summary can say how old the
-- bag counts are.
function UI.ViewEntries(record, view, options)
    options = type(options) == "table" and options or {}
    local resolved = {
        query = type(options.query) == "string" and options.query or "",
        sort = options.sort,
        group = options.group,
        tab = options.tab,
        closed = options.closed,
        guid = options.guid,
        bagsDB = options.bagsDB,
        using = options.using,
        now = options.now,
    }
    if view == "Trainer" then
        return trainerEntries(record, resolved)
    elseif view == "Professions" then
        return professionEntries(record, resolved)
    elseif view == "Pets" then
        return petEntries(record, resolved)
    end
    return spellEntries(record, resolved)
end

-- One entry per character for the sidebar: this addon's saves first,
-- then the ones only other addons' dbs know. Own entries carry the
-- record itself with recorded = true; a sibling entry is a fresh copy
-- of name, surname, class and level with recorded = false, so the
-- sibling saves are never touched. A guid is listed once, own ones
-- always, sibling ones only when not listed before; entries sort by
-- recorded first, then display name, then guid.
function UI.Characters(db, siblings)
    local list = {}
    local listed = {}
    local characters = type(db) == "table" and type(db.characters) == "table"
        and db.characters or nil
    if characters then
        for guid, record in pairs(characters) do
            if type(guid) == "string" and type(record) == "table" then
                listed[guid] = true
                list[#list + 1] = { guid = guid, record = record, recorded = true }
            end
        end
    end
    if type(siblings) == "table" then
        for _, sibling in pairs(siblings) do
            local siblingChars = type(sibling) == "table"
                and type(sibling.characters) == "table" and sibling.characters or nil
            if siblingChars then
                for guid, record in pairs(siblingChars) do
                    if type(guid) == "string" and type(record) == "table"
                        and type(record.name) == "string" and not listed[guid] then
                        listed[guid] = true
                        list[#list + 1] = {
                            guid = guid,
                            record = {
                                name = record.name,
                                surname = type(record.surname) == "string"
                                    and record.surname or nil,
                                class = type(record.class) == "string"
                                    and record.class or nil,
                                level = type(record.level) == "number"
                                    and record.level or nil,
                            },
                            recorded = false,
                        }
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.recorded ~= b.recorded then
            return a.recorded
        end
        local aName = UI.DisplayName(a.record)
        local bName = UI.DisplayName(b.record)
        if aName ~= bName then
            return aName < bName
        end
        return a.guid < b.guid
    end)
    return list
end

-- Other addons' dbs the list also draws from: characters only they
-- scanned show up unrecorded until this addon scans them too.
function UI.SiblingDBs()
    return { _G.MehloBagsDB, _G.MehloGearDB }
end

-- How many services a recorded character can train now, as "N to
-- train"; empty when nothing waits or the trainer was never visited,
-- so a row without news keeps its label as it is.
function UI.ToTrainText(record)
    local trainer = type(record) == "table" and record.trainer or nil
    if not (type(trainer) == "table" and type(trainer.seen) == "number"
        and trainer.seen > 0) then
        return ""
    end
    local now = Skills.TrainerGroups(record)[1]
    if not (type(now) == "table" and now.key == "now" and #now.services > 0) then
        return ""
    end
    return #now.services .. " to train"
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

-- A row's two lines: the painted name and a painted suffix. The name
-- takes the class color when the row is recorded, grey when it is not;
-- the suffix gathers the level and " (you)" only, in that order. paint
-- wraps each part; without one the text stays plain. The suffix is a
-- separate string so a long name can be clipped without ever cutting
-- the level or the marker. A nil record is safe: the class is read
-- only on a table.
function UI.SidebarRowLine(record, isCurrent, recorded, paint)
    paint = paint or function(text) return text end
    local name, surname = UI.SidebarRowText(record)
    local text = name
    if surname then
        text = name .. " " .. surname
    end
    local nameText
    if recorded then
        nameText = paint(text, "class", type(record) == "table" and record.class or nil)
    else
        nameText = paint(text, "grey")
    end
    local suffixText = ""
    if type(record) == "table" and type(record.level) == "number" then
        suffixText = suffixText .. paint(" (" .. record.level .. ")", "grey")
    end
    if isCurrent then
        suffixText = suffixText .. paint(" (you)", "grey")
    end
    return nameText, suffixText
end

-- The name is clipped to the room left after the suffix, so the suffix
-- is never the part cut; an unmeasured name is treated as unbounded and
-- an unmeasured suffix as taking no room.
function UI.SidebarNameWidth(nameWidth, suffixWidth, available)
    if type(nameWidth) ~= "number" then
        nameWidth = math.huge
    end
    if type(suffixWidth) ~= "number" then
        suffixWidth = 0
    end
    return math.min(nameWidth, math.max(available - suffixWidth, 0))
end

-- Hover text for a sidebar row with no save: what state it is in and
-- how to fill it.
function UI.NotRecordedTooltip(record)
    return "Not recorded yet",
        "Log in on " .. UI.DisplayName(record) .. " to record skills."
end

-- The hover line with the zone a character was last in; nil when none is
-- saved, so the tooltip never shows a placeholder.
function UI.RowZoneLine(record)
    if type(record) == "table" and type(record.zone) == "string" and record.zone ~= "" then
        return "Zone: " .. record.zone
    end
    return nil
end

-- The hover lines under a character row's name: the not-recorded
-- placeholder lines for a row with no save, otherwise the last seen
-- stamp and, when one waits, the to-train count.
function UI.RowTooltipLines(record, recorded, isCurrent, dateFn)
    local lines = {}
    if not recorded then
        local title, how = UI.NotRecordedTooltip(record)
        lines[#lines + 1] = title
        lines[#lines + 1] = how
        return lines
    end
    lines[#lines + 1] = "Last seen: " .. UI.LastSeenText(record, isCurrent, dateFn)
    local toTrain = UI.ToTrainText(record)
    if type(toTrain) == "string" and toTrain ~= "" then
        lines[#lines + 1] = toTrain
    end
    return lines
end

-- A row's top offset inside the column's scroll child.
function UI.SidebarRowOffset(index, rowHeight)
    return -(index - 1) * rowHeight
end

-- The SetVerticalScroll value that brings row index into view: 0 shows
-- the first row and the value grows downwards. A row already in view
-- keeps the current value; otherwise the list moves the least it can.
-- When top is passed as a non-nil number, it is used directly instead
-- of computing (index - 1) * rowHeight (for mixed-height lists). The
-- rowHeight parameter then carries the entry's own height.
function UI.SidebarScrollFor(index, rowHeight, viewHeight, current, top)
    local t
    if type(top) == "number" then
        t = top
    else
        t = (index - 1) * rowHeight
    end
    local bottom = t + rowHeight
    if t < current then
        return t
    end
    if bottom > current + viewHeight then
        return math.max(bottom - viewHeight, 0)
    end
    return current
end

-- The height of a single entry (title, tall row, or plain row).
-- Returns nil for a nil entry.
function UI.EntryHeight(entry)
    if type(entry) ~= "table" then
        return nil
    end
    if entry.title then
        return TITLE_HEIGHT
    end
    if entry.tall then
        return 36
    end
    return ROW_HEIGHT
end

-- The y offset (negative, down from 0) of an entry in the drawn list,
-- summing the heights of all entries before it. index 1 returns 0.
-- Returns 0 when entries is not a list or index is out of range.
function UI.EntryTop(entries, index)
    if type(entries) ~= "table" or type(index) ~= "number" or index < 1 then
        return 0
    end
    local top = 0
    for idx = 1, index - 1 do
        local entry = entries[idx]
        local h = UI.EntryHeight(entry) or ROW_HEIGHT
        top = top + h
    end
    return top
end

-- Whether the list overflows its view: both sizes must be finite
-- numbers and the content taller, so anything unmeasured says no.
function UI.NeedsScrollbar(contentHeight, viewHeight)
    if type(contentHeight) ~= "number" or type(viewHeight) ~= "number" then
        return false
    end
    local finite = contentHeight == contentHeight
        and viewHeight == viewHeight
        and contentHeight ~= math.huge and viewHeight ~= math.huge
        and contentHeight ~= -math.huge and viewHeight ~= -math.huge
    return finite and contentHeight > viewHeight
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

-- Widget handles; everything is built by buildFrame on the first Toggle, so
-- loading this file never touches the client and tests can stub freely.
local frame
local listWell
local listChild
local detailWell
local headerText
local summaryText
local viewTabs = {}
local controlsRow
local sortButton
local groupButton
-- The Professions view's own frames live in one table because a Lua function
-- may capture at most 60 upvalues.
local profView = {}
local sidebarScroll
local sidebarChild
-- The list's scroll frame; refreshes check it for the scrollbar.
local listScroll
-- Detail pane widgets.
local detailScroll
local detailChild
local detailIcon
local detailName
local detailRank
local detailMeta
local detailDivider
local detailStats
local detailStatus
local detailCost
local detailDesc
-- Trainer bar under the list well.
local trainerBarFrame
local trainerBarLeft
local trainerBarRight
-- Priority strip frame under the list well (Spells view only).
local stripFrame
local stripTitle
local stripSingle
local stripAoe
local stripDropdown
-- Measuring FontString for fits.
local stripMeasure
local sidebarRows = {}
local rowGuids = {}
local rowRecords = {}
local rowRecorded = {}
-- The list's pools: rows and group titles.
local listRows = {}
local titleLines = {}

-- What kind of row an entry needs: "tall" (profession with a skill bar),
-- "message" or "plain" (spell or service row). Pure, for tests.
function UI.RowKind(entry)
    if type(entry) ~= "table" then
        return "plain"
    end
    if entry.tall == true then
        return "tall"
    end
    if entry.message ~= nil then
        return "message"
    end
    return "plain"
end

local selectedGuid
local selectedEntry
local selectedKey
-- Last drawn entries, for tests and selection navigation.
local lastEntries = {}
-- Spells stays the default: it is what every character always has,
-- while the trainer and profession lists depend on visits.
local selectedView = "Spells"
local searchQuery = ""
-- Which groups the player opened or closed; it lasts for the session.
local closedGroups = {}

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
        ns.db = Skills.EnsureDB(_G.MehloSkillsDB)
        _G.MehloSkillsDB = ns.db
    end
    return ns.db
end

-- Current view key; the view tabs change it.
function UI.SelectView(view)
    selectedView = view
    UI.Refresh()
end

-- The search box's text; it never touches the selected view.
function UI.SetSearch(text)
    searchQuery = type(text) == "string" and text or ""
    UI.Refresh()
end

function UI.SelectedView()
    return selectedView
end

-- The character the window shows.
function UI.SelectedGuid()
    return selectedGuid
end

-- Hovering a character row: the full display name in the class color
-- and, under it, the lines from UI.RowTooltipLines.
local function rowOnEnter(row)
    local tooltip = _G.GameTooltip
    local record = rowRecords[row.index]
    if not tooltip or not record then
        return
    end
    local name = UI.DisplayName(record)
    local color = C_ClassColor and C_ClassColor.GetClassColor
        and C_ClassColor.GetClassColor(record.class or "UNKNOWN")
    if color and color.WrapTextInColorCode then
        name = color:WrapTextInColorCode(name)
    end
    tooltip:SetOwner(row, "ANCHOR_RIGHT")
    tooltip:AddLine(name)
    local isCurrent = rowGuids[row.index] ~= nil and rowGuids[row.index] == currentGuid()
    local lines = UI.RowTooltipLines(record, rowRecorded[row.index], isCurrent, date)
    if rowRecorded[row.index] then
        local zoneLine = UI.RowZoneLine(record)
        if zoneLine then
            table.insert(lines, 2, zoneLine)
        end
    end
    for lineIndex = 1, #lines do
        tooltip:AddLine(lines[lineIndex])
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

-- Wraps a label part for a sidebar row: the grey tone uses the game's
-- grey color and the class tone the class color, each only when the
-- client has it; anything else stays plain text.
local function paintText(text, tone, class)
    if tone == "grey" then
        local grey = _G.GRAY_FONT_COLOR
        if grey and grey.WrapTextInColorCode then
            return grey:WrapTextInColorCode(text)
        end
        return text
    end
    if tone == "class" then
        local color = C_ClassColor and C_ClassColor.GetClassColor
            and C_ClassColor.GetClassColor(class or "UNKNOWN")
        if color and color.WrapTextInColorCode then
            return color:WrapTextInColorCode(text)
        end
        return text
    end
    return text
end

-- One row per character: class icon, a name line that clips and a
-- suffix line that never does; both sit left-aligned, the suffix right
-- after the name.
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
        -- Embedded color codes show through GameFontHighlight.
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

-- The scroll frames hide their bar while the child fits the view, and
-- the template reads scrollBarHideable when the scroll range changes;
-- each refresh rechecks both, so a refill shows the bar back when the
-- list grew taller than its view.
local function updateScrollbars()
    local checks = {
        { child = listChild, scroll = listScroll },
        { child = sidebarChild, scroll = sidebarScroll },
        { child = detailChild, scroll = detailScroll },
    }
    for index = 1, #checks do
        local check = checks[index]
        local childHeight = numericGetter(check.child, "GetHeight")
        local viewHeight = numericGetter(check.scroll, "GetHeight")
        if childHeight and viewHeight and check.scroll.ScrollBar then
            check.scroll.ScrollBar:SetShown(UI.NeedsScrollbar(childHeight, viewHeight))
        end
    end
end

-- Fill the character column. A refresh never scrolls it: the scroll frame
-- keeps its own offset, so a click or a wheel scroll stays where it is.
local function refreshCharacters()
    local characters = UI.Characters(ns.db, UI.SiblingDBs())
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
        local isCurrent = entry.guid ~= nil and entry.guid == currentGuid()
        -- Measure the name unclipped, then give it the room it needs;
        -- the suffix starts right after the name.
        local nameText, suffixText = UI.SidebarRowLine(record, isCurrent, entry.recorded, paintText)
        row.levelLine:SetText(suffixText)
        row.nameLine:SetWidth(4096)
        row.nameLine:SetText(nameText)
        local nameWidth = numericGetter(row.nameLine, "GetStringWidth")
        local suffixWidth = numericGetter(row.levelLine, "GetStringWidth")
        row.nameLine:SetWidth(UI.SidebarNameWidth(nameWidth, suffixWidth, SIDEBAR_TEXT_ROOM))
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
        rowRecorded[index] = entry.recorded
    end
    for index = #characters + 1, #sidebarRows do
        sidebarRows[index]:Hide()
        rowGuids[index] = nil
        rowRecords[index] = nil
        rowRecorded[index] = nil
    end
    sidebarChild:SetHeight(math.max(#characters, 1) * SIDEBAR_ROW_HEIGHT)
    updateScrollbars()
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

-- Title, header line and portrait name who the window is looking at,
-- the way Blizzard's Character window does. Everything is guarded: the
-- atlas lookup and the template's portrait texture can be missing.
local function refreshHeader()
    local record = selectedEntry and selectedEntry.record or nil
    headerText:SetText(UI.HeaderText(record,
        UI.HeaderIsCurrent(selectedEntry, currentGuid()),
        time and time() or 0, paintText))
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
    for view, tab in pairs(viewTabs) do
        tab:SetSelected(view == selectedView)
    end
end

-- Hovering a spell row shows the game's spell tooltip.
local function listRowOnEnter(row)
    local tooltip = _G.GameTooltip
    if not tooltip or not row.entry or not row.entry.spellID or not tooltip.SetSpellByID then
        return
    end
    tooltip:SetOwner(row, "ANCHOR_RIGHT")
    tooltip:SetSpellByID(row.entry.spellID)
    tooltip:Show()
end

local function rowOnClick(row)
    if row.entry and type(row.entry.key) == "string" then
        UI.SelectKey(row.entry.key)
    end
end

-- A click on a group title opens or closes it.
local function titleOnClick(title)
    if title.key then
        closedGroups[title.key] = not UI.IsClosed(closedGroups, title.key)
        UI.Refresh()
    end
end

-- One row builder that creates every part (icon, selected highlight, name,
-- rank, level, skillText, barBg, barFill). Parts are shown or hidden by
-- drawEntries per row kind.
local function ensureRow(index)
    local row = listRows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, listChild)
    row:SetHeight(ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    -- Persistent selection highlight.
    local selected = row:CreateTexture(nil, "BACKGROUND")
    selected:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    selected:SetBlendMode("ADD")
    selected:SetAllPoints(row)
    selected:Hide()
    row.selected = selected
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ROW_ICON_SIZE, ROW_ICON_SIZE)
    icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.icon = icon
    -- Name font string (left-aligned, anchored anew per row kind in drawEntries).
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    name:SetPoint("LEFT", row, "LEFT", COLUMN_NAME_LEFT, 0)
    name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.nameText = name
    -- Rank font string: right-aligned, anchored to the level text's left.
    local rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rank:SetJustifyH("RIGHT")
    rank:SetWordWrap(false)
    rank:SetWidth(COLUMN_RANK_WIDTH)
    row.rankText = rank
    -- Level font string: right-aligned to the row's right edge.
    local level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    level:SetJustifyH("RIGHT")
    level:SetWordWrap(false)
    level:SetWidth(COLUMN_LEVEL_WIDTH)
    row.levelText = level
    row.rankText:SetTextColor(unpack(WAITING_COLOR))
    row.levelText:SetTextColor(unpack(WAITING_COLOR))
    -- Skill text: right-aligned, only shown for tall rows.
    local skill = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    skill:SetJustifyH("RIGHT")
    skill:SetWordWrap(false)
    skill:SetWidth(96)
    row.skillText = skill
    -- Skill bar: dark background, 6 px tall.
    local barBg = row:CreateTexture(nil, "ARTWORK")
    barBg:SetColorTexture(0.1, 0.1, 0.1, 0.6)
    barBg:SetHeight(6)
    row.barBg = barBg
    local barFill = row:CreateTexture(nil, "ARTWORK")
    barFill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    barFill:SetHeight(6)
    barFill:SetVertexColor(0.2, 0.65, 0.25)
    barFill:SetWidth(0)
    row.barFill = barFill
    row:SetScript("OnEnter", listRowOnEnter)
    row:SetScript("OnLeave", hideTooltip)
    row:SetScript("OnClick", rowOnClick)
    listRows[index] = row
    return row
end

local function titleLine(index)
    local line = titleLines[index]
    if not line then
        line = CreateFrame("Button", nil, listChild)
        line:SetHeight(TITLE_HEIGHT)
        line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local mark = line:CreateTexture(nil, "ARTWORK")
        mark:SetSize(TITLE_MARK_SIZE, TITLE_MARK_SIZE)
        mark:SetPoint("LEFT", line, "LEFT", 2, 0)
        line.mark = mark
        local text = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetJustifyH("LEFT")
        text:SetPoint("LEFT", line, "LEFT", TITLE_MARK_SIZE + 6, 0)
        text:SetPoint("RIGHT", line, "RIGHT", -4, 0)
        line.text = text
        line:SetScript("OnClick", titleOnClick)
        titleLines[index] = line
    end
    return line
end

-- Accept the scroll frame width only when it is a number greater than 0,
-- else return the geometry fallback. GetWidth may report 0 before layout.
local function measuredListWidth()
    local measured = numericGetter(listScroll, "GetWidth")
    return UI.ChooseWidth(measured, UI.Geometry(numericGetter(frame, "GetWidth"), selectedView).list - LIST_WELL_CHROME)
end

-- Draw a view's entries top down: titles and rows come from their own
-- pools. Rows anchor TOPLEFT and TOPRIGHT so they follow the list well's
-- width. Returns the list's height.
local function drawEntries(entries)
    lastEntries = entries
    local rowIndex, titleIndex = 0, 0
    local y = 0
    local listWidth = measuredListWidth()
    for idx = 1, #entries do
        local entry = entries[idx]
        if entry.title then
            titleIndex = titleIndex + 1
            local line = titleLine(titleIndex)
            line:SetWidth(listWidth)
            line.text:SetText(UI.TitleMarkup(entry.title))
            line.mark:SetTexture(entry.closed and MARK_CLOSED or MARK_OPEN)
            line.key = entry.key
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, y)
            line:SetPoint("TOPRIGHT", listChild, "TOPRIGHT", 0, y)
            line:Show()
            y = y - TITLE_HEIGHT
        else
            rowIndex = rowIndex + 1
            local row = ensureRow(rowIndex)
            row.entry = entry
            row:SetWidth(listWidth)
            -- Reset per-kind state: hide profession parts and rank/level text,
            -- reset icon to normal, reset name color.
            row.skillText:Hide()
            row.barBg:Hide()
            row.barFill:Hide()
            row.icon:SetDesaturated(false)
            row.icon:SetAlpha(1)
            row.nameText:SetTextColor(unpack(DETAIL_COLOR))
            row.rankText:SetTextColor(unpack(WAITING_COLOR))
            row.levelText:SetTextColor(unpack(WAITING_COLOR))
            local kind = UI.RowKind(entry)
            if kind == "message" then
                row:SetHeight(ROW_HEIGHT)
                row.nameText:SetText(entry.message)
                row.nameText:SetTextColor(unpack(entry.grey and WAITING_COLOR or DETAIL_COLOR))
                -- Span the row width for message rows.
                row.nameText:ClearAllPoints()
                row.nameText:SetPoint("LEFT", row, "LEFT", COLUMN_NAME_LEFT, 0)
                row.nameText:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                row.icon:Hide()
                row.rankText:SetText("")
                row.levelText:SetText("")
                row.selected:Hide()
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", listChild, "TOPLEFT", 4, y)
                row:SetPoint("TOPRIGHT", listChild, "TOPRIGHT", -4, y)
                y = y - ROW_HEIGHT
            elseif kind == "tall" then
                -- Profession row: 36 px, icon bigger, skill bar, no rank/level.
                row:SetHeight(36)
                if entry.icon then
                    row.icon:SetTexture(entry.icon)
                    row.icon:SetSize(24, 24)
                    row.icon:Show()
                else
                    row.icon:Hide()
                end
                row.nameText:SetText(entry.name or "")
                row.nameText:SetTextColor(unpack(DETAIL_COLOR))
                row.rankText:SetText("")
                row.levelText:SetText("")
                row.skillText:SetText(entry.skillText or "")
                row.skillText:Show()
                local barWidth = listWidth - 32 - 4 - 8
                row.barBg:ClearAllPoints()
                row.barBg:SetPoint("LEFT", row, "LEFT", 32, -8)
                row.barBg:SetPoint("RIGHT", row, "RIGHT", -4, -8)
                row.barBg:SetWidth(math.max(barWidth, 0))
                row.barBg:Show()
                row.barFill:ClearAllPoints()
                row.barFill:SetPoint("LEFT", row.barBg, "LEFT", 0, 0)
                local fillWidth = barWidth * (entry.fraction or 0)
                if fillWidth > 0 then
                    row.barFill:SetWidth(fillWidth)
                    row.barFill:Show()
                else
                    row.barFill:Hide()
                end
                -- An unanchored font string is not drawn, so anchor the skill text.
                row.skillText:ClearAllPoints()
                row.skillText:SetPoint("RIGHT", row, "RIGHT", -4, 6)
                -- Anchor name right to the skill text.
                row.nameText:ClearAllPoints()
                row.nameText:SetPoint("LEFT", row, "LEFT", 32, 6)
                row.nameText:SetPoint("RIGHT", row.skillText, "LEFT", -4, 0)
                row.rankText:ClearAllPoints()
                row.rankText:SetPoint("RIGHT", row.levelText, "LEFT", -2, 0)
                row.levelText:ClearAllPoints()
                row.levelText:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, y)
                row:SetPoint("TOPRIGHT", listChild, "TOPRIGHT", 0, y)
                y = y - 36
            else
                -- Plain row: spell or service.
                row:SetHeight(ROW_HEIGHT)
                if entry.icon then
                    row.icon:SetTexture(entry.icon)
                    row.icon:SetSize(ROW_ICON_SIZE, ROW_ICON_SIZE)
                    row.icon:Show()
                else
                    row.icon:Hide()
                end
                row.nameText:SetText(entry.name or "")
                row.nameText:SetTextColor(unpack(DETAIL_COLOR))
                if entry.grey == true then
                    row.nameText:SetTextColor(unpack(WAITING_COLOR))
                end
                row.rankText:SetText(entry.rank or "")
                row.levelText:SetText(entry.level or "")
                -- Anchor level right, rank left of level, name left of
                -- rank. Spell rows have no level text: rank takes the row
                -- edge so the name column gains the freed width.
                row.levelText:ClearAllPoints()
                if (entry.level or "") ~= "" then
                    row.levelText:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                    row.rankText:ClearAllPoints()
                    row.rankText:SetPoint("RIGHT", row.levelText, "LEFT", -2, 0)
                else
                    row.rankText:ClearAllPoints()
                    row.rankText:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                end
                row.nameText:ClearAllPoints()
                row.nameText:SetPoint("LEFT", row, "LEFT", COLUMN_NAME_LEFT, 0)
                row.nameText:SetPoint("RIGHT", row.rankText, "LEFT", -4, 0)
                row.skillText:Hide()
                row.barBg:Hide()
                row.barFill:Hide()
                -- Dimmed row: icon desaturated + alpha.
                if entry.dim then
                    row.icon:SetDesaturated(true)
                    row.icon:SetAlpha(0.5)
                end
                -- Ready rows: green name and rank.
                if entry.ready then
                    row.nameText:SetTextColor(unpack(READY_COLOR))
                    row.rankText:SetTextColor(unpack(READY_COLOR))
                end
                -- Recipe name colors win over the default, but only when
                -- the READY color above did not already apply.
                if not entry.ready and entry.grey ~= true
                    and type(entry.nameColor) == "table" then
                    row.nameText:SetTextColor(entry.nameColor.r, entry.nameColor.g, entry.nameColor.b)
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, y)
                row:SetPoint("TOPRIGHT", listChild, "TOPRIGHT", 0, y)
                y = y - ROW_HEIGHT
            end
            -- Selection highlight (for all non-title entries).
            local isSelected = type(entry.key) == "string" and entry.key == selectedKey
            row.selected:SetShown(isSelected)
            row:Show()
        end
    end
    -- Hide unused rows.
    for idx = rowIndex + 1, #listRows do
        listRows[idx].entry = nil
        listRows[idx].spellID = nil
        listRows[idx]:Hide()
    end
    for idx = titleIndex + 1, #titleLines do
        titleLines[idx].text:SetText("")
        titleLines[idx].key = nil
        titleLines[idx]:Hide()
    end
    return -y
end

-- The saved sort and group choices; Data.lua's repair fills them, and a
-- db set up some other way still gets a table to write to.
local function settings()
    if type(ns.db.settings) ~= "table" then
        ns.db.settings = {}
    end
    return ns.db.settings
end

-- The controls row: the group button shows on the Spells view only and
-- the sort dropdown on every view but Professions.
local function refreshControls()
    local record = selectedEntry and selectedEntry.record or nil
    local lines = selectedView == "Spells" and Skills.SpellLines(record) or {}
    sortButton:SetShown(selectedView ~= "Professions" and selectedView ~= "Plan" and selectedView ~= "Fish plan")
    groupButton:SetText(UI.GroupLabel(settings().group))
    -- Grouping needs spell book tabs to group by; when it hides, Sort
    -- moves into its place so the row keeps no gap.
    local showGroup = UI.ShowsGroupButton(selectedView, nil, #lines)
    groupButton:SetShown(showGroup)
    -- Can-make filter controls: shown only when the bags database has
    -- records at all, because crafts are counted from those records.
    -- Computed with a plain if so the flag is always a strict boolean.
    local hasBags = false
    if type(_G.MehloBagsDB) == "table"
        and type(_G.MehloBagsDB.characters) == "table" then
        hasBags = true
    end
    local showCanMake = UI.ShowsCanMakeControls(selectedView, hasBags)
    profView.check:SetShown(showCanMake)
    profView.drop:SetShown(showCanMake)
    profView.check:SetChecked(settings().canMakeOnly == true)
    -- Rebuilding the menu re-runs the selection translator, so the shown
    -- source choice follows the saved setting after a view switch.
    if profView.drop.GenerateMenu then
        profView.drop:GenerateMenu()
    end
    -- The column headers name the list's columns and exist only on the
    -- Professions view, where the list shows recipes.
    profView.headerName:SetShown(selectedView == "Professions")
    profView.headerRight:SetShown(selectedView == "Professions")
    sortButton:ClearAllPoints()
    sortButton:SetPoint("RIGHT", controlsRow, "RIGHT", showGroup and -116 or 0, 0)
    -- Rebuilding the menu re-runs the selection translator, so the shown
    -- choice follows the saved sort after a re-anchor or view switch.
    if sortButton.GenerateMenu then
        sortButton:GenerateMenu()
    end
end

-- Selection: pick a row by its key and ensure it is visible.
function UI.SelectKey(key)
    selectedKey = key
    UI.Refresh()
end

function UI.SelectedKey()
    return selectedKey
end

-- The last drawn entries; nil when none were drawn yet.
function UI.CurrentEntries()
    return lastEntries
end

-- Move the selection by delta (+1 or -1) using the last drawn entries.
-- Scrolls the list so the selected row is visible. Does nothing in
-- combat or when entries are empty.
function UI.MoveSelection(delta)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local nextKey = UI.NextSelectable(lastEntries, selectedKey, delta)
    if nextKey then
        selectedKey = nextKey
        UI.Refresh()
        -- Scroll the list well so the selected row is visible.
        if listScroll then
            local viewHeight = numericGetter(listScroll, "GetHeight")
            local scrollVal = numericGetter(listScroll, "GetVerticalScroll") or 0
            if viewHeight and viewHeight > 0 then
                for idx = 1, #lastEntries do
                    local entry = lastEntries[idx]
                    if type(entry.key) == "string" and entry.key == selectedKey then
                        local entryHeight = UI.EntryHeight(entry) or ROW_HEIGHT
                        local top = UI.EntryTop(lastEntries, idx)
                        listScroll:SetVerticalScroll(UI.SidebarScrollFor(
                            nil, entryHeight, viewHeight, scrollVal, top))
                        break
                    end
                end
            end
        end
    end
end

-- Reposition the list well with the given bottom offset (from
-- ListBottomOffset). Used by refreshList and the OnSizeChanged handler.
-- Also repositions the trainer bar and strip to match the list well's width.
local function placeListWell(botOffset)
    local inFrame = frame and frame.Inset or nil
    if not inFrame then
        return
    end
    -- The top sits lower on the Professions view, leaving room for the
    -- column headers above the list.
    local top = 102
    if selectedView == "Professions" then
        top = 122
    end
    listWell:ClearAllPoints()
    listWell:SetPoint("TOPLEFT", inFrame, "TOPLEFT", 8, -top)
    listWell:SetPoint("BOTTOMLEFT", inFrame, "BOTTOMLEFT", 8, 8 + (botOffset or 0))
    local listWidth = UI.Geometry(numericGetter(frame, "GetWidth") or DEFAULT_FRAME_WIDTH, selectedView).list
    listWell:SetWidth(listWidth)

    -- Trainer bar and strip span only the list well's width, not the detail well.
    for _, bar in ipairs({ trainerBarFrame, stripFrame }) do
        if bar then
            bar:ClearAllPoints()
            bar:SetPoint("BOTTOMLEFT", inFrame, "BOTTOMLEFT", 8, 8)
            bar:SetWidth(listWidth)
        end
    end
end

-- Draw the Professions recipe pane through the shared pane view. Returns
-- true only when the pane was drawn, so refreshDetail can fall back to
-- the generic detail layout whenever the modules or the model are absent.
local function drawProfessionPane(entry, record, api, width)
    if type(ns.ProfPane) ~= "table" or type(ns.ProfPaneView) ~= "table" then
        return false
    end
    if type(ns.ProfPane.Model) ~= "function" or type(ns.ProfPaneView.Draw) ~= "function" then
        return false
    end
    if type(profView.host) ~= "table" then
        return false
    end
    local detail = entry.detail
    -- The profession record feeds the pane's rank and known-count data.
    local professionRecord = nil
    if type(record) == "table" and type(record.professions) == "table"
            and type(record.professions[detail.profession]) == "table" then
        professionRecord = record.professions[detail.profession]
    end
    -- Read at call time so a missing UnitGUID or a throwing client can
    -- never break the draw; nil just means "not logged in".
    local loggedGuid = nil
    if type(_G.UnitGUID) == "function" then
        local ok, guid = pcall(_G.UnitGUID, "player")
        if ok then
            loggedGuid = guid
        end
    end
    local ctx = {
        recipe = detail.recipe,
        professionName = detail.profession,
        profession = professionRecord,
        guid = api.Recipe.guid,
        loggedGuid = loggedGuid,
        skillsDB = api.Recipe.skillsDB,
        bagsDB = api.Recipe.bagsDB,
        now = api.Recipe.now,
        difficulty = UI.RecipeDifficulty,
        api = { ItemName = api.ItemName, ItemIcon = api.ItemIcon },
        ext = {
            steps = _G.MehloMarket_LevelingStepsFor,
            buy = _G.MehloMarket_BuyPriceFor,
            sale = _G.MehloMarket_SaleValueFor,
            upgrade = _G.MehloGear_CraftedUpgradeFor,
        },
    }
    local model = ns.ProfPane.Model(ctx)
    if model == nil then
        return false
    end
    -- Hide every generic detail element so only the pane's own frames show.
    detailName:SetTextColor(1, 1, 1)
    detailMeta:SetTextColor(unpack(WAITING_COLOR))
    detailMeta:SetWordWrap(true)
    detailDesc:Hide()
    detailStats:Hide()
    detailStatus:Hide()
    detailCost:Hide()
    detailRank:Hide()
    local height = ns.ProfPaneView.Draw(profView.host, model, width)
    if type(height) ~= "number" then
        return false
    end
    -- The width is the pane's content width, so the child adds the insets
    -- back and the height never shrinks below the empty-state floor.
    detailChild:SetSize(width + 8, math.max(height, 100))
    if detailScroll then
        detailScroll:SetVerticalScroll(0)
    end
    return true
end

-- Draw the detail pane for the selected entry. Hides all elements and
-- sets them per type.
local function refreshDetail()
    local record = selectedEntry and selectedEntry.record or nil
    local entries = lastEntries
    local entry
    if selectedKey and entries then
        for idx = 1, #entries do
            if entries[idx].key == selectedKey then
                entry = entries[idx]
                break
            end
        end
    end

    -- Hide all detail elements by default.
    detailIcon:Hide()
    detailName:SetText("")
    detailRank:SetText("")
    detailMeta:SetText("")
    detailDivider:Hide()
    detailStats:SetText("")
    detailStatus:SetText("")
    detailCost:SetText("")
    detailDesc:SetText("")

    -- Put the Professions pane away and restore the generic layout's
    -- geometry so every other path draws on unchanged ground.
    if ns.ProfPaneView and ns.ProfPaneView.Hide and profView.host then
        ns.ProfPaneView.Hide(profView.host)
    end
    detailIcon:SetSize(36, 36)
    detailMeta:SetWordWrap(false)

    if not entry then
        -- Empty state: dim text, no icon, every other element hidden.
        detailIcon:Hide()
        detailName:SetText(UI.EmptyDetailText(selectedView))
        detailName:SetTextColor(unpack(WAITING_COLOR))
        detailName:ClearAllPoints()
        detailName:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 10, -6)
        detailName:SetPoint("RIGHT", detailChild, "RIGHT", -10, 0)
        detailName:Show()
        if detailScroll then
            detailScroll:SetVerticalScroll(0)
        end
        detailChild:SetHeight(100)
        return
    end

    -- Set icon position.
    detailIcon:ClearAllPoints()
    detailIcon:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -4)

    -- Width for text elements: the detail scroll frame's width minus insets.
    local dsw = numericGetter(detailScroll, "GetWidth") or 245
    local contentWidth = dsw - 8
    local descWidth = contentWidth - 8

    -- Build api from the client, wrapped in pcalls.
    local api = {}
    if C_Spell then
        if C_Spell.GetSpellInfo then
            api.GetSpellInfo = function(id)
                local info = C_Spell.GetSpellInfo(id)
                if info then
                    return { castTime = info.castTime, minRange = info.minRange, maxRange = info.maxRange }
                end
                return nil
            end
        end
        if C_Spell.GetSpellDescription then
            api.GetSpellDescription = C_Spell.GetSpellDescription
        end
    end
    if C_TooltipInfo and C_TooltipInfo.GetSpellByID then
        api.TooltipLines = function(id)
            local tt = C_TooltipInfo.GetSpellByID(id)
            if tt and tt.lines then
                local lines = {}
                for idx = 1, #tt.lines do
                    if type(tt.lines[idx].leftText) == "string" then
                        lines[#lines + 1] = tt.lines[idx].leftText
                    end
                end
                return lines
            end
            return nil
        end
    end
    if C_Item and C_Item.GetItemInfo then
        api.ItemName = function(id)
            local name = C_Item.GetItemInfo(id)
            return name
        end
    end
    if C_Item and C_Item.GetItemInfoInstant then
        api.ItemIcon = function(id)
            local _, _, _, _, icon = C_Item.GetItemInfoInstant(id)
            return icon
        end
    end
    -- Recipe inputs: the selected entry's guid, the saved skills and the
    -- shared bags database, plus the current time used to date old bag records.
    api.Recipe = {
        guid = selectedEntry and selectedEntry.guid or nil,
        skillsDB = ns.db,
        bagsDB = _G.MehloBagsDB,
        now = type(_G.time) == "function" and _G.time() or nil,
    }

    -- The Professions recipe draws through the shared pane view; when
    -- that pane drew, the generic detail layout has nothing left to do.
    if selectedView == "Professions" and type(entry.detail) == "table"
            and entry.detail.kind == "recipe"
            and drawProfessionPane(entry, record, api, dsw - 8) then
        return
    end

    local d = UI.DetailFor(entry, record, api)
    if not d then
        detailIcon:Hide()
        detailName:SetText(UI.EmptyDetailText(selectedView))
        detailName:SetTextColor(unpack(WAITING_COLOR))
        detailName:ClearAllPoints()
        detailName:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 10, -6)
        detailName:SetPoint("RIGHT", detailChild, "RIGHT", -10, 0)
        detailName:Show()
        detailChild:SetHeight(100)
        return
    end

    -- Reset text colors to white for the new entry.
    detailName:SetTextColor(1, 1, 1)
    detailRank:SetTextColor(unpack(WAITING_COLOR))
    detailMeta:SetTextColor(unpack(WAITING_COLOR))
    detailStats:SetTextColor(1, 1, 1)
    detailDesc:SetTextColor(1, 1, 1)

    -- Icon (shown when a texture is available; hidden with a cleared
    -- texture so the previous entry's icon does not linger).
    if d.icon then
        detailIcon:SetTexture(d.icon)
        detailIcon:Show()
    else
        detailIcon:SetTexture(nil)
        detailIcon:Hide()
    end

    -- Name: anchored next to the icon when one is shown, at the pane's
    -- left edge otherwise (an entry without an icon must not indent).
    local layout = UI.DetailTitleLayout(d.icon ~= nil)
    detailName:SetText(d.name or "")
    detailName:ClearAllPoints()
    if layout.nameAnchor == "icon" then
        detailName:SetPoint("TOPLEFT", detailIcon, "TOPRIGHT", 6, 0)
    else
        detailName:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -4)
    end
    detailName:SetPoint("RIGHT", detailChild, "RIGHT", -4, 0)
    detailName:Show()

    -- Find the bottom of the tallest element in the icon area. Without an
    -- icon the name height alone sets the area bottom.
    local iconBottom
    if d.icon then
        iconBottom = -4 - 36 -- icon y = -4, height 36
    end
    local nameHeight = numericGetter(detailName, "GetStringHeight") or 14
    local nameBottom = -4 - nameHeight -- name y = -4
    local areaBottom = nameBottom
    if iconBottom and iconBottom < areaBottom then
        areaBottom = iconBottom
    end

    -- Rank under the name (or under the icon if no rank).
    if d.rank and d.rank ~= "" then
        detailRank:SetText(d.rank)
        detailRank:ClearAllPoints()
        detailRank:SetPoint("TOPLEFT", detailChild, "TOPLEFT", layout.textLeft, areaBottom)
        detailRank:Show()
        local rankHeight = numericGetter(detailRank, "GetStringHeight") or 14
        areaBottom = areaBottom - rankHeight
    else
        detailRank:Hide()
    end

    -- Area bottom now is below icon, name and rank.
    local lastY = areaBottom - 6

    -- Meta line: school and level.
    if d.meta then
        -- Wrap long meta lines inside the pane.
        detailMeta:SetWidth(descWidth)
        detailMeta:SetText(d.meta)
        detailMeta:ClearAllPoints()
        detailMeta:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY)
        detailMeta:Show()
        local metaHeight = numericGetter(detailMeta, "GetStringHeight") or 14
        lastY = lastY - metaHeight - 6
    else
        detailMeta:Hide()
    end

    -- Divider.
    detailDivider:ClearAllPoints()
    detailDivider:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY)
    detailDivider:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", -4, lastY)
    detailDivider:Show()
    lastY = lastY - 1 - 6

    -- Stats: cast time and range.
    if d.stats and #d.stats > 0 then
        -- Wrap long stats lines inside the pane.
        detailStats:SetWidth(descWidth)
        detailStats:SetText(table.concat(d.stats, "  ·  "))
        detailStats:ClearAllPoints()
        detailStats:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY)
        detailStats:Show()
        local statsHeight = numericGetter(detailStats, "GetStringHeight") or 14
        lastY = lastY - statsHeight - 6
    else
        detailStats:Hide()
    end

    -- Status and cost: status on its own line, cost on its own line under it.
    if d.status then
        detailStatus:SetText(d.status)
        if d.kind == "service" then
            local statusKey = entry.detail and entry.detail.status or ""
            if statusKey == "now" or statusKey == "known" then
                detailStatus:SetTextColor(unpack(READY_COLOR))
            else
                detailStatus:SetTextColor(unpack(WAITING_COLOR))
            end
        elseif d.kind == "recipe" then
            if d.learned == true then
                detailStatus:SetTextColor(unpack(READY_COLOR))
            else
                detailStatus:SetTextColor(unpack(WAITING_COLOR))
            end
        elseif type(entry.ready) == "boolean" and entry.ready then
            detailStatus:SetTextColor(unpack(READY_COLOR))
        else
            detailStatus:SetTextColor(unpack(WAITING_COLOR))
        end
        detailStatus:ClearAllPoints()
        detailStatus:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY)
        detailStatus:Show()
        local statusHeight = numericGetter(detailStatus, "GetStringHeight") or 14
        lastY = lastY - statusHeight
        if d.cost then
            detailCost:SetText(d.cost)
            detailCost:SetTextColor(unpack(WAITING_COLOR))
            detailCost:ClearAllPoints()
            detailCost:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY - 6)
            detailCost:Show()
            local costHeight = numericGetter(detailCost, "GetStringHeight") or 14
            lastY = lastY - 6 - costHeight
        else
            detailCost:Hide()
            lastY = lastY - 6
        end
    elseif d.cost then
        detailStatus:SetText(d.cost)
        detailStatus:SetTextColor(unpack(WAITING_COLOR))
        detailStatus:ClearAllPoints()
        detailStatus:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY)
        detailStatus:Show()
        local costHeight = numericGetter(detailStatus, "GetStringHeight") or 14
        lastY = lastY - costHeight - 6
        detailCost:Hide()
    else
        detailStatus:Hide()
        detailCost:Hide()
    end

    -- Description text.
    if d.description then
        detailDesc:SetWidth(descWidth)
        detailDesc:SetText(d.description)
        detailDesc:ClearAllPoints()
        detailDesc:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, lastY - 6)
        detailDesc:Show()
        local textHeight = numericGetter(detailDesc, "GetStringHeight") or 14
        lastY = lastY - 6 - textHeight - 8
    else
        detailDesc:Hide()
    end

    detailChild:SetSize(dsw, math.max(-lastY + 10, 100))
    if detailScroll then
        detailScroll:SetVerticalScroll(0)
    end
end

-- When an item name arrives from the client, redraw the detail pane only
-- if the selected recipe uses that item as a reagent.
function UI.OnItemInfo(itemID)
    if not frame then
        return
    end
    if not frame:IsShown() then
        return
    end
    if selectedView == "Fish plan" then return end
    if selectedView == "Plan" then if type(UI.planHost) == "table" and type(ns.PlanWindow) == "table" then ns.PlanWindow.OnItemInfo(UI.planHost) end return end
    if type(selectedKey) ~= "string" then
        return
    end
    local entry
    for index = 1, #lastEntries do
        if lastEntries[index].key == selectedKey then
            entry = lastEntries[index]
            break
        end
    end
    if UI.RecipeUsesItem(entry, itemID) then
        refreshDetail()
    end
end

local function refreshList()
    local record = selectedEntry and selectedEntry.record or nil
    -- using names the source the can-make filter counts from; a plain
    -- if keeps nil out of the options table when the filter is off.
    local using = nil
    if selectedView == "Professions" and settings().canMakeOnly == true then
        using = settings().canMakeUsing
    end
    local entries, summary = UI.ViewEntries(record, selectedView, {
        query = searchQuery,
        sort = settings().sort,
        group = settings().group,
        closed = closedGroups,
        guid = selectedEntry and selectedEntry.guid or nil,
        bagsDB = _G.MehloBagsDB,
        using = using,
        -- The time the summary needs to say how old the bag counts are;
        -- nil outside the game so old saves read as fresh there.
        now = type(_G.time) == "function" and _G.time() or nil,
    })

    -- Adjust the list well's bottom to make room for the trainer bar or strip.
    local stripState = UI.StripState(record, settings())
    local hasTrainer = record and type(record.trainer) == "table"
        and type(record.trainer.seen) == "number" and record.trainer.seen > 0
    local botOffset = UI.ListBottomOffset(selectedView, hasTrainer, stripState)
    placeListWell(botOffset)

    summaryText:SetText(summary or "")
    local height = drawEntries(entries)
    local scrollWidth = measuredListWidth()
    listChild:SetSize(scrollWidth, math.max(height, ROW_HEIGHT))
    -- Clear selection if the selected key is no longer in the entries.
    if selectedKey then
        local found = false
        for idx = 1, #entries do
            if entries[idx].key == selectedKey then
                found = true
                break
            end
        end
        if not found then
            selectedKey = nil
        end
    end
    updateScrollbars()
end

-- The summary line above the wells: on the Trainer tab it shows the
-- next levels text (the existing TrainerSummary stays for tests); on
-- other tabs the existing summary stands.
local function refreshSummary()
    local record = selectedEntry and selectedEntry.record or nil
    if selectedView == "Trainer" then
        local groups = record and Skills.TrainerGroups(record) or nil
        if groups then
            local countText, copper = UI.TrainerBar(groups)
            local nextText = UI.TrainerNextText(groups, record and record.level or nil)
            if nextText and nextText ~= "" then
                summaryText:SetText(countText .. "  ·  " .. nextText)
            else
                summaryText:SetText(countText)
            end
        end
    end
    -- Other views keep the existing summary from refreshList.
end

local function refreshTrainerBar()
    local record = selectedEntry and selectedEntry.record or nil
    if selectedView == "Trainer" and record then
        local groups = Skills.TrainerGroups(record)
        local countText, copper = UI.TrainerBar(groups)
        trainerBarLeft:SetText(countText)
        if copper then
            local money = UI.MoneyText(copper)
            if money then
                trainerBarRight:SetText(money)
                trainerBarRight:Show()
            else
                trainerBarRight:Hide()
            end
        else
            trainerBarRight:Hide()
        end
        trainerBarFrame:Show()
    else
        trainerBarFrame:Hide()
    end
end

-- The last rotation result for tooltip access.
local stripResult

local function refreshStrip()
    local record = selectedEntry and selectedEntry.record or nil
    local s = settings()

    -- The strip only shows on the Spells view.
    if selectedView ~= "Spells" then
        if stripFrame then
            stripFrame:Hide()
        end
        return
    end

    local stripState = UI.StripState(record, s)

    if stripState ~= "ok" and stripState ~= "unsupported" then
        if stripFrame then
            stripFrame:Hide()
        end
        return
    end

    -- Ensure the strip frame exists.
    if not stripFrame then
        -- The strip is created and positioned in buildFrame; this guard
        -- is for the first refresh before buildFrame runs.
        return
    end

    if stripState == "unsupported" then
        stripTitle:SetText("Talent data not available on this client")
        stripTitle:SetTextColor(unpack(WAITING_COLOR))
        stripSingle:Hide()
        stripAoe:Hide()
        if stripDropdown then
            stripDropdown:Hide()
        end
        stripFrame:Show()
        return
    end

    -- Build the rotation result using shared rotation options.
    local opts = rotationOptions()
    local rotations = opts.rotations
    local result = Skills.RotationFor(record, {
        rotations = rotations,
        nameOf = opts.nameOf,
        locale = opts.locale,
        form = opts.form,
    })

    if not result or (#result.single == 0 and #result.aoe == 0) then
        stripFrame:Hide()
        return
    end

    -- Title.
    local dateFn = function(fmt, stamp)
        if type(date) == "function" then
            return date(fmt, stamp)
        end
        return tostring(stamp)
    end
    stripTitle:SetText(UI.StripTitle(result, dateFn))
    stripTitle:SetTextColor(unpack(DETAIL_COLOR))
    stripTitle:Show()

    -- Ensure the measuring FontString exists.
    if not stripMeasure then
        stripMeasure = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        stripMeasure:Hide()
        stripMeasure:SetWordWrap(false)
        stripMeasure:SetMaxLines(1)
    end

    -- Fits function: measures candidate text against the available width.
    local availableWidth = numericGetter(stripFrame, "GetWidth") or 200
    stripMeasure:SetWidth(0)
    local function fits(candidateText)
        stripMeasure:SetText(candidateText or "")
        local w = numericGetter(stripMeasure, "GetStringWidth") or 0
        return w <= availableWidth - 12
    end

    -- Single line.
    if #result.single > 0 then
        local text, _, truncated = UI.StripLine("Single:", result.single, fits)
        if text == "" then
            stripSingle:Hide()
        else
            stripSingle:SetText(text)
            stripSingle:Show()
        end
    else
        stripSingle:Hide()
    end

    -- Aoe line.
    if #result.aoe > 0 then
        local text, _, truncated = UI.StripLine("Groups:", result.aoe, fits)
        if text == "" then
            stripAoe:Hide()
        else
            stripAoe:SetText(text)
            stripAoe:Show()
        end
    else
        stripAoe:Hide()
    end

    -- Store the result for the tooltip OnEnter handler (set once in buildFrame).
    stripResult = result

    -- Dropdown for build selection.
    if stripDropdown and record then
        local classToken = record.class
        local choices = Skills.RotationBuildChoices(rotations, classToken)
        local selected = UI.StripBuildSelected(record)
        if #choices > 1 then
            stripDropdown:Show()
            if stripDropdown.SetupMenu then
                stripDropdown:SetSelectionTranslator(function(selection)
                    for _, c in ipairs(choices) do
                        if c.key == selection.data then
                            return c.label
                        end
                    end
                    return selection.data or "Auto"
                end)
                stripDropdown:SetupMenu(function(_, root)
                    for _, c in ipairs(choices) do
                        root:CreateRadio(c.label,
                            function(value) return selected == value end,
                            function(value)
                                UI.StripBuildChoice(record, value)
                                UI.Refresh()
                            end,
                            c.key)
                    end
                end)
            end
        else
            stripDropdown:Hide()
        end
    end

    stripFrame:Show()
end

-- The Plan tab draws through ns.PlanWindow into its own frames. While it
-- shows, the shared list and detail wells, the search box, the header
-- line and the summary step aside; for every other view they come back
-- and the tab closes. Answers true when the Plan tab is the one showing.
local function refreshPlan()
    local plan = ns.PlanWindow
    local host = UI.planHost
    if selectedView == "Plan" and type(plan) == "table" and not host then
        host = plan.Create(frame.Inset, function()
            return {
                skills = ns.db,
                bags = _G.MehloBagsDB,
                settings = settings(),
                loggedGuid = currentGuid(),
                selectedGuid = selectedGuid,
                now = type(_G.time) == "function" and _G.time() or nil,
            }
        end, function() refreshWaiting = true end)
        UI.planHost = host
    end
    local onPlan = selectedView == "Plan" and type(plan) == "table" and type(host) == "table"
    listWell:SetShown(not onPlan)
    detailWell:SetShown(not onPlan)
    if profView.search then
        profView.search:SetShown(not onPlan)
    end
    if not onPlan then
        if type(host) == "table" and type(plan) == "table" and UI.planOpen == true then
            plan.Close(host)
        end
        UI.planOpen = false
        return false
    end
    headerText:SetText("")
    summaryText:SetText("")
    local status
    if UI.planOpen == true then
        status = plan.Refresh(host)
    else
        UI.planOpen = true
        status = plan.Open(host)
    end
    -- Combat forbids touching the frames; the same wait flag the data
    -- events use brings the refresh back when combat ends.
    if status == "combat" then
        refreshWaiting = true
    end
    return true
end

-- The Fish plan tab draws through ns.FishPlanWindow into its own frames.
-- While it shows, the wells, search box, header and summary step aside.
-- It never shows the wells itself: refreshPlan does that for every other
-- view. Answers true when the Fish plan tab is the one showing.
local function refreshFishPlan()
    local fish = ns.FishPlanWindow
    local host = UI.fishPlanHost
    if selectedView == "Fish plan" and type(fish) == "table" and not host then
        host = fish.Create(frame.Inset, function()
            return {
                skills = ns.db,
                bags = _G.MehloBagsDB,
                settings = settings(),
                loggedGuid = currentGuid(),
                selectedGuid = selectedGuid,
                now = type(_G.time) == "function" and _G.time() or nil,
            }
        end)
        UI.fishPlanHost = host
    end
    local onFish = selectedView == "Fish plan" and type(fish) == "table" and type(host) == "table"
    if not onFish then
        if type(host) == "table" and type(fish) == "table" and UI.fishPlanOpen == true then
            fish.Close(host)
        end
        UI.fishPlanOpen = false
        return false
    end
    listWell:Hide()
    -- Leaving the Plan tab for this one: close its host, which refreshPlan
    -- would have done but is skipped while this tab shows.
    if type(UI.planHost) == "table" and type(ns.PlanWindow) == "table" and UI.planOpen == true then
        ns.PlanWindow.Close(UI.planHost)
    end
    UI.planOpen = false
    detailWell:Hide()
    if profView.search then
        profView.search:Hide()
    end
    headerText:SetText("")
    summaryText:SetText("")
    local status
    if UI.fishPlanOpen == true then
        status = fish.Refresh(host)
    else
        UI.fishPlanOpen = true
        status = fish.Open(host)
    end
    -- Combat forbids touching frames; the wait flag retries after combat.
    if status == "combat" then
        refreshWaiting = true
    end
    return true
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    refreshCharacters()
    refreshHeader()
    refreshControls()
    if not refreshFishPlan() and not refreshPlan() then
        refreshList()
        refreshDetail()
        refreshSummary()
    end
    refreshTrainerBar()
    refreshStrip()
end

-- Tip shown on the resize grip.
UI.GRIP_TIP = "Drag to resize. Right-click to reset the size."

-- The screen's width and height, nil where the client gives none.
local function screenSize()
    if not _G.UIParent then
        return nil, nil
    end
    return numericGetter(_G.UIParent, "GetWidth"), numericGetter(_G.UIParent, "GetHeight")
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

-- Sets the window to its wanted size: the saved size when the player chose
-- one, otherwise the default.
function UI.ApplyWindowSize()
    if not frame then
        return
    end
    local screenWidth, screenHeight = screenSize()
    local saved = type(ns.db) == "table" and ns.db.settings or nil
    local width, height = UI.WindowSize(saved, screenWidth, screenHeight)
    frame:SetSize(width, height)
end

-- A grip drag in progress, and the size it started from, so a click that
-- moves nothing saves nothing.
local userSizing = false
local sizingStartWidth
local sizingStartHeight

-- Ends a grip drag: stop sizing, remember the size only when the drag
-- changed it, and remember the position the drag left behind. Safe to call
-- when no drag is running.
local function endSizing()
    if not userSizing then
        return
    end
    userSizing = false
    frame:StopMovingOrSizing()
    local width = numericGetter(frame, "GetWidth")
    local height = numericGetter(frame, "GetHeight")
    if width and height and type(ns.db) == "table" and type(ns.db.settings) == "table" then
        if width ~= sizingStartWidth or height ~= sizingStartHeight then
            ns.db.settings.windowWidth = width
            ns.db.settings.windowHeight = height
        end
    end
    sizingStartWidth = nil
    sizingStartHeight = nil
    UI.SavePlacement()
end

-- Sets the frame's opening size and position: where the player last left
-- it, else centered.
local function applyInitialWindow()
    -- Opens where the player last left it, else centered.
    local screenWidth, screenHeight = screenSize()
    local saved = type(ns.db) == "table" and ns.db.settings or nil
    local width, height = UI.WindowSize(saved, screenWidth, screenHeight)
    frame:SetSize(width, height)
    local anchor = UI.WindowPlacement(saved, screenWidth, screenHeight)
    frame:SetPoint(anchor.point, UIParent, anchor.relPoint, anchor.x, anchor.y)
    -- Width runs from the minimum to the maximum, height is free up to the screen.
    frame:SetResizeBounds(MIN_FRAME_WIDTH, FRAME_HEIGHT, MAX_FRAME_WIDTH, math.max(FRAME_HEIGHT, screenHeight or FRAME_HEIGHT))
end

-- Builds the resize grip, with the drag handlers that remember the size.
local function createGrip()
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 6)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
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
    grip:SetScript("OnMouseUp", endSizing)
    grip:SetScript("OnEnter", function()
        if _G.GameTooltip then
            _G.GameTooltip:SetOwner(grip, "ANCHOR_TOP")
            _G.GameTooltip:SetText(UI.GRIP_TIP)
            _G.GameTooltip:Show()
        end
    end)
    grip:SetScript("OnLeave", function()
        if _G.GameTooltip then
            _G.GameTooltip:Hide()
        end
    end)
end

-- Keyboard state must track combat: SetPropagateKeyboardInput is restricted
-- in combat lockdown, so sync keyboard enabled-ness only outside of combat.
-- A method on UI, not a local: buildFrame is at LuaJIT's upvalue limit.
function UI.SyncKeyboard(f)
    f:EnableKeyboard(not (InCombatLockdown and InCombatLockdown()))
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    applyInitialWindow()
    frame:SetTitle("Mehlo Skills")
    optionalCall(ButtonFrameTemplate_ShowPortrait, frame)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:SetToplevel(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        UI.SavePlacement()
    end)
    -- Resize grip.
    frame:SetResizable(true)
    createGrip()
    frame:Hide()
    table.insert(_G.UISpecialFrames, FRAME_NAME)

    -- OnShow: scan and refresh.
    frame:SetScript("OnShow", function()
        UI.SyncKeyboard(frame)
        -- Reopening the window on the Plan tab must rebuild the plan,
        -- because nothing else marks it stale between sessions.
        UI.InvalidatePlan()
        frame:Raise()
        if ns.Scan and ns.Scan.RefreshCurrent then
            ns.Scan.RefreshCurrent()
        end
        UI.Refresh()
        scrollToSelected()
    end)

    -- OnEvent: refresh when the shapeshift form changes while the window is open.
    if type(frame.RegisterEvent) == "function" and type(frame.SetScript) == "function" then
        pcall(frame.RegisterEvent, frame, "UPDATE_SHAPESHIFT_FORM")
        pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
        -- Data events: bag, bank, mail and trade skill changes can all
        -- change what the player can make right now.
        pcall(frame.RegisterEvent, frame, "BAG_UPDATE_DELAYED")
        pcall(frame.RegisterEvent, frame, "BANKFRAME_CLOSED")
        pcall(frame.RegisterEvent, frame, "MAIL_INBOX_UPDATE")
        pcall(frame.RegisterEvent, frame, "TRADE_SKILL_SHOW")
        pcall(frame.RegisterEvent, frame, "TRADE_SKILL_LIST_UPDATE")
        pcall(frame.RegisterEvent, frame, "SKILL_LINES_CHANGED")
        pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_ENABLED")
        pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_DISABLED")
        frame:SetScript("OnEvent", function(_, event, itemID)
            if event == "PLAYER_REGEN_DISABLED" then
                -- Fires just before lockdown starts, so InCombatLockdown still says no.
                frame:EnableKeyboard(false)
                return
            end
            if event == "PLAYER_REGEN_ENABLED" then
                frame:EnableKeyboard(true)
            end
            if event == "GET_ITEM_INFO_RECEIVED" then
                UI.OnItemInfo(itemID)
                return
            end
            -- Data events only record that data changed; the debounced
            -- timer does the refresh so nothing heavy runs in combat.
            if event == "BAG_UPDATE_DELAYED"
                or event == "BANKFRAME_CLOSED"
                or event == "MAIL_INBOX_UPDATE"
                or event == "TRADE_SKILL_SHOW"
                or event == "TRADE_SKILL_LIST_UPDATE"
                or event == "SKILL_LINES_CHANGED"
                or event == "PLAYER_REGEN_ENABLED" then
                local inCombat = false
                if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
                    inCombat = true
                end
                UI.OnDataEvent(event, inCombat)
                return
            end
            if type(frame.IsShown) == "function" and frame:IsShown() then
                UI.Refresh()
            end
        end)
    end

    -- OnSizeChanged: update list well width and refresh rows. Guard against
    -- recursion: only act when the width or height actually changed.
    local lastFrameWidth
    local lastFrameHeight
    frame:SetScript("OnSizeChanged", function()
        if not listWell then
            return
        end
        local fw = numericGetter(frame, "GetWidth")
        local fh = numericGetter(frame, "GetHeight")
        if (fw and fw ~= lastFrameWidth) or (fh and fh ~= lastFrameHeight) then
            if fw then
                lastFrameWidth = fw
            end
            if fh then
                lastFrameHeight = fh
            end
            -- Determine offsets for the trainer bar or strip.
            local record = selectedEntry and selectedEntry.record or nil
            local hasTrainer = record and type(record.trainer) == "table"
                and type(record.trainer.seen) == "number" and record.trainer.seen > 0
            local stripState = UI.StripState(record, settings())
            local botOffset = UI.ListBottomOffset(selectedView, hasTrainer, stripState)
            placeListWell(botOffset)
            UI.Refresh()
        end
    end)

    -- Keyboard navigation: Up and Down move the selection.
    frame:SetScript("OnKeyDown", function(_, key)
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if selectedView == "Plan" or selectedView == "Fish plan" then frame:SetPropagateKeyboardInput(true) return end
        if key == "UP" then
            UI.MoveSelection(-1)
            frame:SetPropagateKeyboardInput(false)
        elseif key == "DOWN" then
            UI.MoveSelection(1)
            frame:SetPropagateKeyboardInput(false)
        else
            frame:SetPropagateKeyboardInput(true)
        end
    end)
    UI.SyncKeyboard(frame)

    -- The Inset holds the header line, the view tabs and search, the
    -- summary line and the two wells. It moves right to make room for the
    -- character column.
    local inset = frame.Inset
    UI.ShiftLeftAnchors(inset, SIDEBAR_WIDTH)

    -- The character column fills the window's left side under the portrait.
    sidebarScroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Characters", frame, "UIPanelScrollFrameTemplate")
    sidebarScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 2 * SIDEBAR_PAD, SIDEBAR_TOP)
    sidebarScroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", SIDEBAR_WIDTH - SIDEBAR_SCROLLBAR, SIDEBAR_BOTTOM)
    sidebarChild = CreateFrame("Frame", nil, sidebarScroll)
    sidebarScroll:SetScrollChild(sidebarChild)
    sidebarScroll.scrollBarHideable = true
    local function fitSidebarChild()
        local width = numericGetter(sidebarScroll, "GetWidth")
        if width then
            sidebarChild:SetWidth(width)
        end
    end
    sidebarScroll:SetScript("OnSizeChanged", fitSidebarChild)
    fitSidebarChild()

    headerText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headerText:SetPoint("TOP", inset, "TOP", 0, -8)

    -- View tabs.
    local previousTab
    viewTabs = {}
    for index, view in ipairs(VIEWS) do
        local tab = CreateFrame("Button", FRAME_NAME .. view, inset, "MinimalTabTemplate")
        tab.tabText = view
        tab.Text:SetText(view)
        local textWidth = numericGetter(tab.Text, "GetStringWidth")
        if type(textWidth) == "number" then
            tab:SetWidth(textWidth + 40)
        end
        tab:SetHeight(37)
        if index == 1 then
            tab:SetPoint("BOTTOMLEFT", inset, "TOPLEFT", 6, -2)
        else
            tab:SetPoint("LEFT", previousTab, "RIGHT", 5, 0)
        end
        tab:SetScript("OnClick", function()
            UI.SelectView(view)
        end)
        viewTabs[view] = tab
        previousTab = tab
    end

    -- Search box.
    local search = CreateFrame("EditBox", FRAME_NAME .. "Search", inset, "SearchBoxTemplate")
    search:SetSize(160, 20)
    search:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -12, -27)
    search:HookScript("OnTextChanged", function(self)
        UI.SetSearch(self:GetText())
    end)
    -- The Plan tab hides the shared search box, so it must know where
    -- the box lives to put it away and bring it back.
    profView.search = search

    -- Controls row: sort and group.
    controlsRow = CreateFrame("Frame", nil, inset)
    controlsRow:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -54)
    controlsRow:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -12, -54)
    controlsRow:SetHeight(TAB_SIZE)
    groupButton = CreateFrame("Button", FRAME_NAME .. "Group", controlsRow, "UIPanelButtonTemplate")
    groupButton:SetSize(110, 22)
    groupButton:SetPoint("RIGHT", controlsRow, "RIGHT", 0, 0)
    groupButton:SetScript("OnClick", function()
        settings().group = settings().group == "none" and "school" or "none"
        UI.Refresh()
    end)
    -- Can-make filter: a check box plus a source dropdown. The check's
    -- label text sits to its RIGHT, so the check itself anchors far
    -- enough left of the dropdown to leave the label room to render.
    profView.drop = CreateFrame("DropdownButton", FRAME_NAME .. "CanMakeUsing", controlsRow, "WowStyle1DropdownTemplate")
    profView.drop:SetSize(190, 22)
    profView.drop:SetPoint("RIGHT", controlsRow, "RIGHT", 0, 0)
    if profView.drop.SetupMenu then
        profView.drop:SetSelectionTranslator(function(selection)
            return UI.UsingLabel(selection.data)
        end)
        profView.drop:SetupMenu(function(_, root)
            for _, option in ipairs(UI.UsingOptions()) do
                root:CreateRadio(option.label,
                    function(value) return settings().canMakeUsing == value end,
                    function(value)
                        settings().canMakeUsing = value
                        UI.Refresh()
                    end,
                    option.value)
            end
        end)
    end
    profView.check = CreateFrame("CheckButton", FRAME_NAME .. "CanMakeOnly", controlsRow, "UICheckButtonTemplate")
    profView.check:SetSize(24, 24)
    profView.check:SetPoint("RIGHT", profView.drop, "LEFT", -188, 0)
    if profView.check.Text then
        profView.check.Text:SetText(UI.CanMakeCheckLabel)
    end
    profView.check:SetScript("OnClick", function()
        -- Plain if/else so the saved value stays a strict boolean.
        if settings().canMakeOnly == true then
            settings().canMakeOnly = false
        else
            settings().canMakeOnly = true
        end
        UI.Refresh()
    end)
    sortButton = CreateFrame("DropdownButton", FRAME_NAME .. "Sort", controlsRow, "WowStyle1DropdownTemplate")
    sortButton:SetSize(120, 22)
    sortButton:SetPoint("RIGHT", controlsRow, "RIGHT", -116, 0)
    if sortButton.SetupMenu then
        sortButton:SetSelectionTranslator(function(selection)
            return UI.SortLabel(selection.data)
        end)
        sortButton:SetupMenu(function(_, root)
            for _, option in ipairs(UI.SortOptions()) do
                root:CreateRadio(option.label,
                    function(value) return settings().sort == value end,
                    function(value)
                        settings().sort = value
                        UI.Refresh()
                    end,
                    option.value)
            end
        end)
    end

    summaryText = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summaryText:SetJustifyH("LEFT")
    summaryText:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -84)
    summaryText:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, -84)

    -- Two framed wells inside the Inset: list on left, detail on right.
    local geom = UI.Geometry(DEFAULT_FRAME_WIDTH)

    listWell = CreateFrame("Frame", FRAME_NAME .. "ListWell", inset, "InsetFrameTemplate")
    listWell:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -102)
    listWell:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 8, 8)
    listWell:SetWidth(geom.list)

    -- Column headers above the list well; hidden until refreshControls
    -- shows them on the Professions view.
    profView.headerName = inset:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    profView.headerName:SetText("Recipe")
    profView.headerName:SetJustifyH("LEFT")
    profView.headerName:SetPoint("BOTTOMLEFT", listWell, "TOPLEFT", 6, 3)
    profView.headerName:Hide()
    profView.headerRight = inset:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    profView.headerRight:SetText("Can make")
    profView.headerRight:SetJustifyH("RIGHT")
    profView.headerRight:SetPoint("BOTTOMRIGHT", listWell, "TOPRIGHT", -26, 3)
    profView.headerRight:Hide()

    detailWell = CreateFrame("Frame", FRAME_NAME .. "DetailWell", inset, "InsetFrameTemplate")
    detailWell:SetPoint("TOPLEFT", listWell, "TOPRIGHT", 8, 0)
    detailWell:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 8)
    detailWell:SetWidth(geom.detail)

    -- List scroll frame inside the list well.
    local scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", listWell, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", listWell, "TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", listWell, "BOTTOMRIGHT", -22, 4)
    listChild = CreateFrame("Frame", FRAME_NAME .. "List", scroll)
    listChild:SetSize(geom.list, ROW_HEIGHT)
    scroll:SetScrollChild(listChild)
    scroll.scrollBarHideable = true
    listScroll = scroll

    -- OnSizeChanged for the scroll frame: update child width. GetWidth
    -- may report 0 before layout; only accept a positive finite value.
    scroll:SetScript("OnSizeChanged", function()
        local w = measuredListWidth()
        if w and listChild then
            listChild:SetWidth(w)
        end
    end)

    listRows = {}
    titleLines = {}

    -- Detail pane (inside the detail well, scrollable).
    detailScroll = CreateFrame("ScrollFrame", FRAME_NAME .. "DetailScroll", detailWell, "UIPanelScrollFrameTemplate")
    detailScroll:SetPoint("TOPLEFT", detailWell, "TOPLEFT", 4, -4)
    detailScroll:SetPoint("BOTTOMRIGHT", detailWell, "BOTTOMRIGHT", -22, 4)
    detailChild = CreateFrame("Frame", FRAME_NAME .. "Detail", detailScroll)
    detailChild:SetSize(geom.detail, 200)
    detailScroll:SetScrollChild(detailChild)
    detailScroll.scrollBarHideable = true
    -- Keep the child width in sync when the scroll frame resizes.
    detailScroll:SetScript("OnSizeChanged", function()
        local w = numericGetter(detailScroll, "GetWidth")
        if w and detailChild then
            detailChild:SetWidth(w)
        end
    end)

    -- Detail pane elements, created once and reused.
    detailIcon = detailChild:CreateTexture(nil, "ARTWORK")
    detailIcon:SetSize(36, 36)
    detailIcon:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -4)

    detailName = detailChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    detailName:SetJustifyH("LEFT")
    detailName:SetWordWrap(true)
    detailName:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 46, -4)
    detailName:SetPoint("RIGHT", detailChild, "RIGHT", -4, 0)

    detailRank = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailRank:SetJustifyH("LEFT")
    detailRank:SetWordWrap(false)
    detailRank:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 46, -28)

    detailMeta = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailMeta:SetJustifyH("LEFT")
    detailMeta:SetWordWrap(false)
    detailMeta:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -48)
    detailMeta:SetTextColor(unpack(WAITING_COLOR))

    detailDivider = detailChild:CreateTexture(nil, "ARTWORK")
    detailDivider:SetColorTexture(1, 1, 1, 0.15)
    detailDivider:SetHeight(1)
    detailDivider:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -56)
    detailDivider:SetPoint("TOPRIGHT", detailChild, "TOPRIGHT", -4, -56)

    -- The Professions pane draws through ProfPaneView, which needs a host
    -- table plus an invisible hit button that carries the item tooltip.
    profView.iconHit = CreateFrame("Button", nil, detailChild)
    if type(ns.ProfPaneView) == "table" and ns.ProfPaneView.AttachTooltip then
        ns.ProfPaneView.AttachTooltip(profView.iconHit)
    end
    profView.iconHit:Hide()
    profView.state = {}
    profView.host = {
        child = detailChild,
        state = profView.state,
        icon = detailIcon,
        iconHit = profView.iconHit,
        name = detailName,
        sub = detailMeta,
        divider = detailDivider,
    }

    detailStats = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailStats:SetJustifyH("LEFT")
    detailStats:SetWordWrap(false)
    detailStats:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -62)

    detailStatus = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailStatus:SetJustifyH("LEFT")
    detailStatus:SetWordWrap(false)
    detailStatus:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -78)

    detailCost = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailCost:SetJustifyH("LEFT")
    detailCost:SetWordWrap(false)
    detailCost:SetPoint("LEFT", detailStatus, "RIGHT", 8, 0)
    detailCost:SetPoint("TOP", detailStatus, "TOP", 0, 0)

    detailDesc = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    detailDesc:SetJustifyH("LEFT")
    detailDesc:SetWordWrap(true)
    detailDesc:SetWidth(geom.detail - 16)
    detailDesc:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 4, -102)

    -- Trainer bar under the list well (shown only on the Trainer tab).
    trainerBarFrame = CreateFrame("Frame", FRAME_NAME .. "TrainerBar", inset)
    trainerBarFrame:SetHeight(24)
    trainerBarFrame:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 8, 8)
    -- Bottom border so it sits on the inset's lower edge.
    local barBg = trainerBarFrame:CreateTexture(nil, "BACKGROUND")
    barBg:SetColorTexture(0.1, 0.1, 0.1, 0.5)
    barBg:SetAllPoints(trainerBarFrame)
    trainerBarLeft = trainerBarFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    trainerBarLeft:SetJustifyH("LEFT")
    trainerBarLeft:SetPoint("LEFT", trainerBarFrame, "LEFT", 6, 0)
    trainerBarRight = trainerBarFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    trainerBarRight:SetJustifyH("RIGHT")
    trainerBarRight:SetPoint("RIGHT", trainerBarFrame, "RIGHT", -6, 0)
    trainerBarFrame:Hide()

    -- Priority strip under the list well (Spells view only).
    stripFrame = CreateFrame("Frame", FRAME_NAME .. "Strip", inset, "InsetFrameTemplate")
    stripFrame:SetHeight(STRIP_HEIGHT)
    stripFrame:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 8, 8)
    stripFrame:EnableMouse(true)
    stripFrame:SetScript("OnEnter", function()
        local tooltip = _G.GameTooltip
        if not tooltip then
            return
        end
        local lines = UI.StripTooltipLines(stripResult)
        if #lines == 0 then
            return
        end
        tooltip:SetOwner(stripFrame, "ANCHOR_TOPLEFT")
        for _, line in ipairs(lines) do
            tooltip:AddLine(line)
        end
        tooltip:Show()
    end)
    stripFrame:SetScript("OnLeave", function()
        if _G.GameTooltip then
            _G.GameTooltip:Hide()
        end
    end)
    stripFrame:Hide()

    stripTitle = stripFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    stripTitle:SetJustifyH("LEFT")
    stripTitle:SetWordWrap(false)
    stripTitle:SetMaxLines(1)
    stripTitle:SetPoint("TOPLEFT", stripFrame, "TOPLEFT", 10, -11)
    stripTitle:SetPoint("RIGHT", stripFrame, "RIGHT", -132, 0)

    -- Build choice dropdown on the same line as the title.
    stripDropdown = CreateFrame("DropdownButton", FRAME_NAME .. "StripDrop", stripFrame, "WowStyle1DropdownTemplate")
    stripDropdown:SetSize(110, 20)
    stripDropdown:SetPoint("RIGHT", stripFrame, "RIGHT", -10, 0)
    stripDropdown:SetPoint("TOP", stripFrame, "TOP", 0, -8)

    stripSingle = stripFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    stripSingle:SetJustifyH("LEFT")
    stripSingle:SetWordWrap(false)
    stripSingle:SetMaxLines(1)
    stripSingle:SetPoint("TOPLEFT", stripFrame, "TOPLEFT", 10, -36)
    stripSingle:SetPoint("RIGHT", stripFrame, "RIGHT", -10, 0)

    stripAoe = stripFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    stripAoe:SetJustifyH("LEFT")
    stripAoe:SetWordWrap(false)
    stripAoe:SetMaxLines(1)
    stripAoe:SetPoint("TOPLEFT", stripFrame, "TOPLEFT", 10, -56)
    stripAoe:SetPoint("RIGHT", stripFrame, "RIGHT", -10, 0)

    MehloSkillsFrame = frame
end

function UI.Toggle()
    if not frame then
        currentDB()
        buildFrame()
    end
    if not frame then
        return
    end
    currentDB()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

-- Opens the window on the Fish plan tab; the Fishing bar link calls it.
function UI.OpenFishPlan()
    if not frame then
        currentDB()
        buildFrame()
    end
    if not frame then
        return
    end
    currentDB()
    if not frame:IsShown() then
        frame:Show()
    end
    UI.SelectView("Fish plan")
end

-- Slash command and the addon compartment entry.
SLASH_MEHLOSKILLS1 = "/mskills"
SlashCmdList.MEHLOSKILLS = UI.Toggle
MehloSkills_Toggle = UI.Toggle
MehloSkills_OnCompartmentClick = MehloSkills_Toggle
_G.MehloSkills_OpenFishPlan = UI.OpenFishPlan
