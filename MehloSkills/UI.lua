local _, ns = ...

local Skills = ns.Skills

local UI = {}
ns.SkillsUI = UI

local ADDON_NAME = "MehloSkills"
local FRAME_NAME = "MehloSkillsFrame"

-- The character column on the left side; the Inset and everything in it
-- keep their size and move right by this much.
local SIDEBAR_WIDTH = 170
local SIDEBAR_ROW_HEIGHT = 24
-- The column runs from under the portrait to just above the bottom edge.
local SIDEBAR_TOP = -64
local SIDEBAR_BOTTOM = 8
-- UIPanelScrollFrameTemplate draws its scrollbar outside the scroll
-- frame's right edge; this keeps the bar inside the column.
local SIDEBAR_SCROLLBAR = 22
local SIDEBAR_ICON_SIZE = 18
local SIDEBAR_PAD = 4
local CONTENT_WIDTH = 560
local FRAME_WIDTH = CONTENT_WIDTH + SIDEBAR_WIDTH
local FRAME_HEIGHT = 520
-- The Inset sits inside the template's border and the scroll keeps an
-- 8px margin each side, so the scroll child is that much narrower.
local LIST_WIDTH = CONTENT_WIDTH - 48

-- The list: one row per spell, service or profession, with an icon and
-- four columns (name, rank, level and the right-hand detail).
local ROW_HEIGHT = 20
local ROW_ICON_SIZE = 18
local COLUMN_NAME = ROW_ICON_SIZE + 6
local COLUMN_RANK = 230
local COLUMN_LEVEL = 310
local COLUMN_RIGHT = 370
-- Section titles take a little more room than a row so groups read apart;
-- each starts with its open or closed mark.
local TITLE_HEIGHT = 22
local TITLE_MARK_SIZE = 14
local MARK_OPEN = "Interface\\Buttons\\UI-MinusButton-Up"
local MARK_CLOSED = "Interface\\Buttons\\UI-PlusButton-Up"
-- Groups that start closed: long lists that are rarely the point.
local CLOSED_BY_DEFAULT = { ["trainer:later"] = true, ["trainer:known"] = true }
-- The controls row under the view tabs: spell book tabs on the left,
-- the sort and group buttons on the right.
local TAB_SIZE = 24
local TAB_GAP = 4
local ALL_TAB_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local OTHER_GROUP = "No tab"

-- Header line under the window title: the level follows this separator.
local HEADER_SEPARATOR = " · "
-- Between the parts of a group title or a summary.
local PART_SEPARATOR = "  ·  "

local VIEWS = { "Spells", "Trainer", "Professions" }
local NOT_RECORDED = "Not recorded yet."
local SPELLS_HOW = "Log in on %s."
local TRAINER_HOW = "Talk to your class trainer on %s."
local PROFESSIONS_HOW = "Open each profession window on %s."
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

-- Where a trainer row's grey rank text starts: right after the name and
-- never past the name column.
function UI.InlineRankLeft(nameWidth)
    return COLUMN_NAME + math.min(nameWidth, COLUMN_RANK - 4 - COLUMN_NAME) + 6
end

-- A group's total cost text, with a "+" when a service in it had no
-- cost, so a partial sum never reads as the whole one. Nothing is
-- offered when the group had no cost to show.
local function groupCostText(group)
    local text = UI.MoneyText(group.cost)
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

-- The Group button shows on the Spells view's All tab, for a character
-- whose spells have tabs to group by.
function UI.ShowsGroupButton(view, tab, tabCount)
    return view == "Spells" and tab == nil and tabCount > 0
end

-- Whether a group is closed: the player's last click, else its default.
function UI.IsClosed(closed, key)
    local state
    if type(closed) == "table" then
        state = closed[key]
    end
    if state == nil then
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
                    icon = service.icon,
                    name = service.name,
                    rankInline = true,
                    rank = UI.RankText(service.rank),
                    level = UI.LevelText(service.level),
                    right = group.key ~= "known" and (UI.MoneyText(service.cost) or "") or "",
                    color = group.key == "now" and READY_COLOR or DETAIL_COLOR,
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
        icon = row.icon,
        name = row.name,
        spellID = row.spellID,
        rank = UI.RankText(row.rank, row.maxRank),
        level = UI.LevelText(row.level, row.passive),
        right = UI.NextRankText(nextRank),
        color = (nextRank and nextRank.ready) and READY_COLOR or WAITING_COLOR,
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

local function professionEntries(record, options)
    local query = options.query
    local message = UI.ProfessionsEmptyMessage(record)
    if message then
        return UI.NotRecordedEntries(message), ""
    end
    local entries = {}
    local anyUnrecorded = false
    local names = UI.SortedProfessionNames(record)
    for index = 1, #names do
        local name = names[index]
        if Skills.MatchesSearch(name, query) then
            local profession = record.professions[name]
            local known, total = Skills.RecipeCounts(profession)
            local skill = ""
            local right, color
            if total > 0 then
                right = "Recipes " .. known .. "/" .. total
                color = DETAIL_COLOR
            elseif type(profession.recipesSeen) == "number" and profession.recipesSeen > 0 then
                right = "Empty"
                color = DETAIL_COLOR
            else
                right = NOT_RECORDED
                color = WAITING_COLOR
                anyUnrecorded = true
            end
            if type(profession.skill) == "number" and type(profession.max) == "number" then
                skill = profession.skill .. "/" .. profession.max
            end
            entries[#entries + 1] = {
                name = name,
                rank = skill,
                level = "",
                right = right,
                color = color,
            }
        end
    end
    if #entries == 0 then
        return noMatch(query, "skills"), ""
    end
    if anyUnrecorded then
        entries[#entries + 1] = { message = string.format(PROFESSIONS_HOW, UI.DisplayName(record)), grey = true }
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
-- closed maps a group key to the player's open or closed choice.
function UI.ViewEntries(record, view, options)
    options = type(options) == "table" and options or {}
    local resolved = {
        query = type(options.query) == "string" and options.query or "",
        sort = options.sort,
        group = options.group,
        tab = options.tab,
        closed = options.closed,
    }
    if view == "Trainer" then
        return trainerEntries(record, resolved)
    elseif view == "Professions" then
        return professionEntries(record, resolved)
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

-- A sidebar row's label: the display name in the class color when the
-- row is recorded, grey when it is not, plus the to-train count and
-- " (you)" on the current character. paint wraps each part; without one
-- the text stays plain. A nil record is safe: the class is read only on
-- a table.
function UI.SidebarRowLabel(record, isCurrent, recorded, paint)
    paint = paint or function(text) return text end
    local name = UI.DisplayName(record)
    local text
    if recorded then
        text = paint(name, "class", type(record) == "table" and record.class or nil)
    else
        text = paint(name, "grey")
    end
    -- The count trails the name and leads the "(you)" suffix, so the
    -- suffix always reads last.
    local toTrain
    if recorded then
        toTrain = UI.ToTrainText(record)
    end
    if toTrain and toTrain ~= "" then
        text = text .. paint(" " .. toTrain, "grey")
    end
    if isCurrent then
        text = text .. paint(" (you)", "grey")
    end
    return text
end

-- Hover text for a sidebar row with no save: what state it is in and
-- how to fill it.
function UI.NotRecordedTooltip(record)
    return "Not recorded yet",
        "Log in on " .. UI.DisplayName(record) .. " to record skills."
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
local list
local headerText
local summaryText
local viewTabs = {}
local tabButtons = {}
local controlsRow
local sortButton
local groupButton
local sidebarScroll
local sidebarChild
local sidebarRows = {}
local rowGuids = {}
local rowRecords = {}
local rowRecorded = {}
-- The list's pools: rows (icon and four columns) and group titles.
local listRows = {}
local titleLines = {}

local selectedGuid
local selectedEntry
-- Spells stays the default: it is what every character always has,
-- while the trainer and profession lists depend on visits.
local selectedView = "Spells"
local searchQuery = ""
-- The Spells view's spell book tab (nil is all), and which groups the
-- player opened or closed; both last for the session.
local selectedTab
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
-- and, for a row with no save of its own, the lines saying so and how
-- to fill it; otherwise the last seen stamp under it.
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
    if not rowRecorded[row.index] then
        local title, how = UI.NotRecordedTooltip(record)
        tooltip:AddLine(title)
        tooltip:AddLine(how)
    else
        local isCurrent = rowGuids[row.index] ~= nil and rowGuids[row.index] == currentGuid()
        tooltip:AddLine("Last seen: " .. UI.LastSeenText(record, isCurrent, date))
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

-- One row per character: class icon and one label line naming the
-- character, anchored left and right so a name too long for the column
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
        local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        name:SetMaxLines(1)
        name:SetPoint("LEFT", row, "LEFT", textLeft, 0)
        name:SetPoint("RIGHT", row, "RIGHT", -SIDEBAR_PAD, 0)
        row.nameLine = name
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
        row.nameLine:SetText(UI.SidebarRowLabel(record, isCurrent, entry.recorded, paintText))
        row.nameLine:SetTextColor(1, 1, 1)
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
    if not tooltip or not row.spellID or not tooltip.SetSpellByID then
        return
    end
    tooltip:SetOwner(row, "ANCHOR_RIGHT")
    tooltip:SetSpellByID(row.spellID)
    tooltip:Show()
end

local function columnText(row, font, left, right)
    local text = row:CreateFontString(nil, "OVERLAY", font)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    text:SetPoint("LEFT", row, "LEFT", left, 0)
    if right then
        text:SetPoint("RIGHT", row, "LEFT", right - 4, 0)
    else
        text:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    end
    return text
end

local function listRow(index)
    local row = listRows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, list)
    row:SetSize(LIST_WIDTH, ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ROW_ICON_SIZE, ROW_ICON_SIZE)
    icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.icon = icon
    row.nameText = columnText(row, "GameFontHighlight", COLUMN_NAME, COLUMN_RANK)
    row.rankText = columnText(row, "GameFontHighlightSmall", COLUMN_RANK, COLUMN_LEVEL)
    row.levelText = columnText(row, "GameFontHighlightSmall", COLUMN_LEVEL, COLUMN_RIGHT)
    row.rightText = columnText(row, "GameFontHighlightSmall", COLUMN_RIGHT, nil)
    row:SetScript("OnEnter", listRowOnEnter)
    row:SetScript("OnLeave", hideTooltip)
    listRows[index] = row
    return row
end

-- A click on a group title opens or closes it.
local function titleOnClick(title)
    if title.key then
        closedGroups[title.key] = not UI.IsClosed(closedGroups, title.key)
        UI.Refresh()
    end
end

local function titleLine(index)
    local line = titleLines[index]
    if not line then
        line = CreateFrame("Button", nil, list)
        line:SetSize(LIST_WIDTH, TITLE_HEIGHT)
        line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local mark = line:CreateTexture(nil, "ARTWORK")
        mark:SetSize(TITLE_MARK_SIZE, TITLE_MARK_SIZE)
        mark:SetPoint("LEFT", line, "LEFT", 2, 0)
        line.mark = mark
        local text = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetJustifyH("LEFT")
        text:SetPoint("LEFT", line, "LEFT", TITLE_MARK_SIZE + 6, 0)
        line.text = text
        line:SetScript("OnClick", titleOnClick)
        titleLines[index] = line
    end
    return line
end

-- Draw a view's entries top down: titles and rows come from their own
-- pools, so a reused one keeps its font. A placeholder message is a row
-- with only its name column. Returns the list's height.
local function drawEntries(entries)
    local rowIndex, titleIndex = 0, 0
    local y = 0
    for index = 1, #entries do
        local entry = entries[index]
        if entry.title then
            titleIndex = titleIndex + 1
            local line = titleLine(titleIndex)
            line.text:SetText(entry.title)
            line.mark:SetTexture(entry.closed and MARK_CLOSED or MARK_OPEN)
            line.key = entry.key
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", list, "TOPLEFT", 0, y)
            line:Show()
            y = y - TITLE_HEIGHT
        else
            rowIndex = rowIndex + 1
            local row = listRow(rowIndex)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, y)
            if entry.icon then
                row.icon:SetTexture(entry.icon)
                row.icon:Show()
            else
                row.icon:Hide()
            end
            -- A message runs across the whole row; a name keeps its column.
            row.nameText:SetPoint("RIGHT", row, entry.message and "RIGHT" or "LEFT",
                entry.message and 0 or (COLUMN_RANK - 4), 0)
            row.nameText:SetText(entry.message or entry.name or "")
            row.nameText:SetTextColor(unpack(entry.grey and WAITING_COLOR or DETAIL_COLOR))
            row.rankText:SetText(entry.rank or "")
            row.rankText:ClearAllPoints()
            if entry.rankInline then
                row.rankText:SetPoint("LEFT", row, "LEFT",
                    UI.InlineRankLeft(numericGetter(row.nameText, "GetStringWidth") or 0), 0)
                row.rankText:SetPoint("RIGHT", row, "LEFT", COLUMN_LEVEL - 4, 0)
                row.rankText:SetTextColor(unpack(WAITING_COLOR))
            else
                row.rankText:SetPoint("LEFT", row, "LEFT", COLUMN_RANK, 0)
                row.rankText:SetPoint("RIGHT", row, "LEFT", COLUMN_LEVEL - 4, 0)
                row.rankText:SetTextColor(unpack(DETAIL_COLOR))
            end
            row.levelText:SetText(entry.level or "")
            row.rightText:SetText(entry.right or "")
            local color = entry.color or DETAIL_COLOR
            row.rightText:SetTextColor(color[1], color[2], color[3])
            row.spellID = entry.spellID
            row:Show()
            y = y - ROW_HEIGHT
        end
    end
    -- Rows past the current list are blanked and hidden, not freed.
    for index = rowIndex + 1, #listRows do
        listRows[index].spellID = nil
        listRows[index]:Hide()
    end
    for index = titleIndex + 1, #titleLines do
        titleLines[index].text:SetText("")
        titleLines[index].key = nil
        titleLines[index]:Hide()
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

local function tabOnEnter(button)
    local tooltip = _G.GameTooltip
    if not tooltip then
        return
    end
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    tooltip:AddLine(button.tabName or "All")
    tooltip:Show()
end

local function tabOnClick(button)
    selectedTab = button.tabName
    UI.Refresh()
end

local function tabButton(index)
    local button = tabButtons[index]
    if button then
        return button
    end
    button = CreateFrame("Button", nil, controlsRow)
    button:SetSize(TAB_SIZE, TAB_SIZE)
    button:SetPoint("LEFT", controlsRow, "LEFT", (index - 1) * (TAB_SIZE + TAB_GAP), 0)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(button)
    button.icon = icon
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local selected = button:CreateTexture(nil, "OVERLAY")
    selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    selected:SetBlendMode("ADD")
    selected:SetAllPoints(button)
    button.selected = selected
    button:SetScript("OnClick", tabOnClick)
    button:SetScript("OnEnter", tabOnEnter)
    button:SetScript("OnLeave", hideTooltip)
    tabButtons[index] = button
    return button
end

-- The controls row: the spell book tabs (All first) and the group button
-- show on the Spells view only, the sort button on Spells and Trainer.
-- A tab the selected character does not have falls back to All.
local function refreshControls()
    local record = selectedEntry and selectedEntry.record or nil
    local spells = selectedView == "Spells"
    local lines = spells and Skills.SpellLines(record) or {}
    local known = false
    for index = 1, #lines do
        if lines[index].name == selectedTab then
            known = true
        end
    end
    if not known then
        selectedTab = nil
    end
    local count = spells and (#lines + 1) or 0
    for index = 1, count do
        local button = tabButton(index)
        local line = lines[index - 1]
        button.tabName = line and line.name or nil
        button.icon:SetTexture(line and line.icon or ALL_TAB_ICON)
        button.selected:SetShown(button.tabName == selectedTab)
        button:Show()
    end
    for index = count + 1, #tabButtons do
        tabButtons[index]:Hide()
    end
    sortButton:SetText(UI.SortLabel(settings().sort))
    sortButton:SetShown(selectedView ~= "Professions")
    groupButton:SetText(UI.GroupLabel(settings().group))
    -- Grouping needs tabs to group by and the All tab to show them; when
    -- it hides, Sort moves into its place so the row keeps no gap.
    local showGroup = UI.ShowsGroupButton(selectedView, selectedTab, #lines)
    groupButton:SetShown(showGroup)
    sortButton:ClearAllPoints()
    sortButton:SetPoint("RIGHT", controlsRow, "RIGHT", showGroup and -116 or 0, 0)
end

local function refreshList()
    local record = selectedEntry and selectedEntry.record or nil
    local entries, summary = UI.ViewEntries(record, selectedView, {
        query = searchQuery,
        sort = settings().sort,
        group = settings().group,
        tab = selectedTab,
        closed = closedGroups,
    })
    summaryText:SetText(summary or "")
    local height = drawEntries(entries)
    list:SetSize(LIST_WIDTH, math.max(height, ROW_HEIGHT))
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    refreshCharacters()
    refreshHeader()
    refreshControls()
    refreshList()
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetTitle("Mehlo Skills")
    -- The portrait shows the selected character's class icon, set on
    -- every refresh; every template piece is guarded where it is used.
    optionalCall(ButtonFrameTemplate_ShowPortrait, frame)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    -- Like the game's own windows: a click brings it in front of others.
    frame:SetToplevel(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    table.insert(_G.UISpecialFrames, FRAME_NAME)

    -- Opening the window reads the current character first, so the
    -- spell list is fresh before it draws, and puts the window in front.
    frame:SetScript("OnShow", function()
        frame:Raise()
        if ns.Scan and ns.Scan.RefreshCurrent then
            ns.Scan.RefreshCurrent()
        end
        UI.Refresh()
        scrollToSelected()
    end)

    -- The Inset holds the header line, the view tabs and search, the
    -- summary line and the list. It moves right to make room for the
    -- character column and keeps its size.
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
    sidebarScroll:SetScript("OnSizeChanged", fitSidebarChild)
    fitSidebarChild()

    headerText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headerText:SetPoint("TOP", inset, "TOP", 0, -8)

    -- The view tabs sit on the template Blizzard's Options window uses;
    -- its own OnLoad ran before the text was known, so the width is set
    -- here the same way its OnLoad does.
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

    -- Search narrows every view by name as you type. The template keeps
    -- its own text handler (hint text, clear button); this one is added
    -- after it.
    local search = CreateFrame("EditBox", FRAME_NAME .. "Search", inset, "SearchBoxTemplate")
    search:SetSize(160, 20)
    search:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -12, -27)
    search:HookScript("OnTextChanged", function(self)
        UI.SetSearch(self:GetText())
    end)

    -- The controls row: spell book tabs on the left, sort and group on
    -- the right; refreshControls shows what the current view uses.
    controlsRow = CreateFrame("Frame", nil, inset)
    controlsRow:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -54)
    controlsRow:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -12, -54)
    controlsRow:SetHeight(TAB_SIZE)
    tabButtons = {}
    groupButton = CreateFrame("Button", FRAME_NAME .. "Group", controlsRow, "UIPanelButtonTemplate")
    groupButton:SetSize(110, 22)
    groupButton:SetPoint("RIGHT", controlsRow, "RIGHT", 0, 0)
    groupButton:SetScript("OnClick", function()
        settings().group = settings().group == "none" and "school" or "none"
        UI.Refresh()
    end)
    sortButton = CreateFrame("Button", FRAME_NAME .. "Sort", controlsRow, "UIPanelButtonTemplate")
    sortButton:SetSize(100, 22)
    sortButton:SetPoint("RIGHT", controlsRow, "RIGHT", -116, 0)
    sortButton:SetScript("OnClick", function()
        settings().sort = settings().sort == "name" and "level" or "name"
        UI.Refresh()
    end)

    summaryText = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summaryText:SetJustifyH("LEFT")
    summaryText:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -84)
    summaryText:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, -84)

    local scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", inset, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -102)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -28, 8)
    list = CreateFrame("Frame", FRAME_NAME .. "List", scroll)
    list:SetSize(LIST_WIDTH, ROW_HEIGHT)
    scroll:SetScrollChild(list)

    listRows = {}
    titleLines = {}

    MehloSkillsFrame = frame
end

function UI.Toggle()
    if not frame then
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

-- Slash command and the addon compartment entry.
SLASH_MEHLOSKILLS1 = "/mskills"
SlashCmdList.MEHLOSKILLS = UI.Toggle
MehloSkills_Toggle = UI.Toggle
MehloSkills_OnCompartmentClick = MehloSkills_Toggle
