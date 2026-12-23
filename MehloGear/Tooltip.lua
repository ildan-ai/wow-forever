-- This file publishes the read-only global function
-- MehloGear_UpgradeVerdict(link, lines) so Mehlo Market can ask one
-- question about the hovered item. Market calls it only when it exists,
-- always inside pcall, and the answer is computed from saved records and
-- client reads alone: nothing is ever written by it.

local _, ns = ...

local Gear = ns.Gear

local Tooltip = {}
ns.Tooltip = Tooltip

-- Colors for the one line the addon adds: green for an upgrade, grey
-- when the hovered piece is not better. The line has no "Mehlo:"
-- prefix because one tooltip speaks in one voice; only Mehlo Market's
-- single advice line carries "Mehlo:".
local GREEN = { r = 0, g = 0.8, b = 0 }
local GREY = { r = 0.6, g = 0.6, b = 0.6 }
local AMBER = { r = 1, g = 0.7, b = 0.2 }

-- The status Mehlo Market reads to tell "Gear is on and has no answer"
-- from "Gear is off or does not judge this item".
local NO_ANSWER = "none"

-- Weapon skill line ids by weapon item subclass id, for
-- C_SkillInfo.GetSkillLineInfoByID. Subclasses 14 and 20 and all others
-- are absent.
local WEAPON_SKILL_LINE = {
    [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54,
    [5] = 160, [6] = 229, [7] = 43, [8] = 55, [10] = 136,
    [13] = 162, [15] = 173, [16] = 176, [18] = 226, [19] = 228,
}

-- The line for one verdict: "Mehlo: upgrade (medium confidence)" in green,
-- "Mehlo: not an upgrade (high confidence)" in grey, with detail = reason
-- when confidence is a valid word.
function Tooltip.VerdictLine(verdict)
    if type(verdict) ~= "table" then
        return nil
    end
    local text, color
    local conf = verdict.confidence
    local hasConf = conf == "high" or conf == "medium" or conf == "low"
    if verdict.verdict == "upgrade" then
        if type(verdict.atLevel) == "number" then
            text = "Mehlo: upgrade at level " .. tostring(verdict.atLevel)
            color = GREEN
            -- A future-level upgrade carries no confidence word or
            -- detail line; detail is explicitly nil.
            return { text = text, r = color.r, g = color.g, b = color.b, detail = nil }
        end
        if hasConf then
            text = "Mehlo: upgrade (" .. conf .. " confidence)"
        else
            text = "Mehlo: upgrade"
        end
        color = GREEN
    elseif verdict.verdict == "not" then
        if hasConf then
            text = "Mehlo: not an upgrade (" .. conf .. " confidence)"
        else
            text = "Mehlo: not an upgrade"
        end
        color = GREY
    else
        return nil
    end
    local detail
    if hasConf then
        detail = verdict.reason
    end
    return { text = text, r = color.r, g = color.g, b = color.b, detail = detail }
end

-- The weapon skill warning for an own upgrade: amber when the matching
-- skill is 25 or more points short. Only for weapons (classID 2) with a
-- known skill line. Called at most once per hover, so the reads stay
-- cheap; everything that could touch a protected value stays inside
-- one pcall.
function Tooltip.WeaponSkillLine(classID, subclassID)
    if classID ~= 2 then
        return nil
    end
    if type(subclassID) ~= "number" then
        return nil
    end
    local id = WEAPON_SKILL_LINE[subclassID]
    if not id then
        return nil
    end
    local ok, line = pcall(function()
        local skills = _G.C_SkillInfo
        if type(skills) ~= "table"
            or type(skills.GetSkillLineInfoByID) ~= "function" then
            return nil
        end
        local info = skills.GetSkillLineInfoByID(id)
        if type(info) ~= "table" then
            return nil
        end
        local name = info.name
        if type(name) ~= "string" or name == "" then
            return nil
        end
        local rank = info.rank
        local maxRank = info.maxRank
        if type(rank) ~= "number" or type(maxRank) ~= "number" then
            return nil
        end
        if not (rank == rank and rank > -math.huge and rank < math.huge) then
            return nil
        end
        if not (maxRank == maxRank and maxRank > -math.huge and maxRank < math.huge) then
            return nil
        end
        local modifier = info.modifier
        if modifier == nil then
            modifier = 0
        elseif type(modifier) ~= "number" then
            return nil
        elseif not (modifier == modifier and modifier > -math.huge and modifier < math.huge) then
            return nil
        end
        local current = rank + modifier
        if maxRank - current >= 25 then
            return {
                text = "Your " .. name .. " skill is "
                    .. string.format("%d", current) .. " of "
                    .. string.format("%d", maxRank)
                    .. ". You will miss more until it rises.",
                r = AMBER.r, g = AMBER.g, b = AMBER.b,
            }
        end
        return nil
    end)
    if not ok then
        return nil
    end
    return line
end

-- Level and equip location of the hovered item, read the way the
-- client hands them out; anything missing stays nil and the verdict
-- comes out unknown.
local function itemFacts(itemID, link)
    local facts = {}
    local item = _G.C_Item or {}
    if type(item.GetItemInfo) == "function" then
        -- The 15th return of GetItemInfo (bindType) says whether the
        -- item binds to whoever crafts it, which decides whose records
        -- a crafted-upgrade answer may judge.
        local ok, _, itemLink, _, _, minLevel, _, _, _, equipLoc,
            _, _, _, _, bindType = pcall(item.GetItemInfo, link or itemID)
        if ok then
            facts.link = type(itemLink) == "string" and itemLink or nil
            facts.minLevel = type(minLevel) == "number" and minLevel or nil
            facts.equipLoc = type(equipLoc) == "string" and equipLoc or nil
            facts.bindType = type(bindType) == "number" and bindType or nil
        end
    end
    -- Class and subclass (the 6th and 7th returns of GetItemInfoInstant,
    -- after pcall's own ok) tell the judge to skip profession tools.
    if type(item.GetItemInfoInstant) == "function" then
        local ok, _, _, _, _, _, classID, subclassID = pcall(item.GetItemInfoInstant, facts.link or link or itemID)
        if ok then
            facts.classID = type(classID) == "number" and classID or nil
            facts.subclassID = type(subclassID) == "number" and subclassID or nil
        end
    end
    return facts
end

-- Read tooltip lines from the client's C_TooltipInfo API.
-- Returns nil when tipApi.GetHyperlink is not a function, link is not a
-- string, the call errors, or the answer is not a table with a table
-- `lines`.  Otherwise returns an array with one entry per line:
-- { left = line.leftText (string or nil), right = line.rightText (string
-- or nil), red = true when line.leftColor or line.rightColor is a table
-- whose r >= 0.9 and g <= 0.2 and b <= 0.2, else false }.  Non-table
-- entries are skipped.
function Tooltip.ReadLines(tipApi, link)
    if type(tipApi) ~= "table" then
        return nil
    end
    if type(tipApi.GetHyperlink) ~= "function" then
        return nil
    end
    if type(link) ~= "string" then
        return nil
    end
    local ok, result = pcall(tipApi.GetHyperlink, link)
    if not ok then
        return nil
    end
    if type(result) ~= "table" then
        return nil
    end
    local lines = result.lines
    if type(lines) ~= "table" then
        return nil
    end
    local function isRed(color)
        if type(color) ~= "table" then
            return false
        end
        if type(color.r) ~= "number" or type(color.g) ~= "number" or type(color.b) ~= "number" then
            return false
        end
        return color.r >= 0.9 and color.g <= 0.2 and color.b <= 0.2
    end

    local out = {}
    for i = 1, #lines do
        local line = lines[i]
        if type(line) == "table" then
            local red = false
            if isRed(line.leftColor) or isRed(line.rightColor) then
                red = true
            end
            out[#out + 1] = {
                left = type(line.leftText) == "string" and line.leftText or nil,
                right = type(line.rightText) == "string" and line.rightText or nil,
                red = red,
            }
        end
    end
    return out
end

-- The saved record of the character actually playing, nil otherwise:
-- only they get asked through the stats judge, everybody else is judged
-- from whatever the record holds.
local function currentRecord()
    if not ns.db then
        return nil
    end
    local guid = _G.UnitGUID and _G.UnitGUID("player") or nil
    local characters = type(ns.db.characters) == "table" and ns.db.characters or nil
    local record = guid and characters and characters[guid] or nil
    return type(record) == "table" and record or nil
end

-- The same globals Gear.Judge uses, read lazily.
local function judgeApi()
    local C_Item = _G.C_Item or {}
    local GetTooltipLines
    local tipInfo = _G.C_TooltipInfo
    if type(tipInfo) == "table" and type(tipInfo.GetHyperlink) == "function" then
        GetTooltipLines = function(link)
            return Tooltip.ReadLines(tipInfo, link)
        end
    end
    return {
        UnitGUID = _G.UnitGUID,
        GetItemStats = C_Item.GetItemStats or _G.GetItemStats,
        GetItemInfo = C_Item.GetItemInfo or _G.GetItemInfo,
        GetItemSpell = C_Item.GetItemSpell or _G.GetItemSpell,
        GetTooltipLines = GetTooltipLines,
        strings = _G,
    }
end

-- Pick the link that carries the full stats of the tooltip item:
-- prefer a guid-resolved link (which includes enchant and suffix data
-- the API resolves), then the hyperlink the event gave us, else nil.
-- Modeled on Blizzard's TooltipUtil.GetDisplayedItem.
local function displayedLink(data)
    if type(data) == "table" and type(data.guid) == "string" then
        local C_Item = _G.C_Item
        if type(C_Item) == "table" and type(C_Item.GetItemLinkByGUID) == "function" then
            local ok, link = pcall(C_Item.GetItemLinkByGUID, data.guid)
            if ok and type(link) == "string" and link ~= "" then
                return link
            end
        end
    end
    if type(data) == "table" and type(data.hyperlink) == "string" and data.hyperlink ~= "" then
        return data.hyperlink
    end
    return nil
end

-- The bind lines that keep an item with one character. Each is read
-- from the client at call time; a global that is not a string says
-- nothing and is skipped, because a missing label cannot bind anything.
local BOUND_LINE_GLOBALS = {
    "ITEM_SOULBOUND",
    "ITEM_ACCOUNTBOUND",
    "ITEM_BNETACCOUNTBOUND",
    "ITEM_BIND_TO_ACCOUNT",
    "ITEM_BIND_TO_BNETACCOUNT",
    "ITEM_BIND_ON_PICKUP",
}

-- True when the tooltip shows the equip bind line and none of the lines
-- that tie the item to one character or account. A tooltip this reader
-- cannot parse says nothing, so the answer is false.
function Tooltip.IsUnboundBoE(lines)
    if type(lines) ~= "table" then
        return false
    end
    local bound = {}
    for _, name in ipairs(BOUND_LINE_GLOBALS) do
        local text = _G[name]
        if type(text) == "string" then
            bound[text] = true
        end
    end
    local equipBind = _G.ITEM_BIND_ON_EQUIP
    if type(equipBind) ~= "string" then
        equipBind = nil
    end
    local unbound = false
    for i = 1, #lines do
        local entry = lines[i]
        if type(entry) == "table" and type(entry.leftText) == "string" then
            if bound[entry.leftText] then
                return false
            end
            if entry.leftText == equipBind then
                unbound = true
            end
        end
    end
    return unbound
end

-- The server id inside a guid: the digits after the Player prefix, or
-- nil when the guid is not a string or does not parse as one. A well
-- formed guid is Player-<digits>-<hex digits> and nothing else, so the
-- whole shape must match. Same
-- server means both guids parse to the same id; a nil id matches
-- nobody, so an unreadable guid can never be judged a neighbour.
local function serverId(guid)
    if type(guid) ~= "string" then
        return nil
    end
    return guid:match("^Player%-(%d+)%-%x+$")
end

-- The verdict for one record at the level the item asks for it, same as
-- the block that was inlined in altEntries. Returns verdict, atLevel.
-- atLevel is nil when the record can wear the item now.
local function judgeAtOrAhead(api, record, item)
    local verdict = Gear.Judge(api, record, item)
    local atLevel
    if verdict == nil
        and type(item.minLevel) == "number"
        and type(record.level) == "number"
        and item.minLevel > record.level then
        local copy = {}
        for key, value in pairs(record) do
            copy[key] = value
        end
        copy.level = item.minLevel
        if type(record.specLevel) == "number"
            and record.specLevel >= record.level then
            copy.specLevel = item.minLevel
        end
        verdict = Gear.Judge(api, copy, item)
        atLevel = item.minLevel
    end
    return verdict, atLevel
end

-- The alt entries for an unbound BoE: one per same server, same faction
-- record whose judged answer is an upgrade now, or at the level the item
-- asks for. The record is never written to; the future-level judgement
-- reads a shallow copy whose level is raised to the item's requirement.
local function altEntries(api, item)
    local alts = {}
    local characters = type(ns.db) == "table"
        and type(ns.db.characters) == "table" and ns.db.characters or nil
    if not characters then
        return alts
    end
    local myRecord = currentRecord()
    if not myRecord then
        return alts
    end
    -- Faction ties the characters together; without mine no other
    -- record can be judged a neighbour. An empty string or one made
    -- only of whitespace is not a faction either.
    local myFaction = myRecord.faction
    if type(myFaction) ~= "string" or not myFaction:match("%S") then
        return alts
    end
    local myGuid = _G.UnitGUID and _G.UnitGUID("player") or nil
    local myServerId = serverId(myGuid)
    if not myServerId then
        return alts
    end
    for _, record in pairs(characters) do
        local recordServerId = serverId(record and record.guid or nil)
        if recordServerId and recordServerId == myServerId
            and not (myGuid ~= nil and record.guid == myGuid)
            and record ~= myRecord
            and type(record.faction) == "string" and record.faction:match("%S")
            and record.faction == myFaction
            and type(record.name) == "string" then
            local verdict, atLevel = judgeAtOrAhead(api, record, item)
            if type(verdict) == "table" and verdict.verdict == "upgrade" then
                local name = record.name
                if type(record.surname) == "string" and record.surname ~= "" then
                    name = name .. " " .. record.surname
                end
                alts[#alts + 1] = {
                    name = name,
                    level = record.level,
                    atLevel = atLevel,
                    gain = type(verdict.percent) == "number" and verdict.percent or math.huge,
                    confidence = verdict.confidence,
                    reason = verdict.reason,
                }
            end
        end
    end
    table.sort(alts, function(a, b)
        local ga = a.gain
        local gb = b.gain
        if type(ga) ~= "number" then ga = -math.huge end
        if type(gb) ~= "number" then gb = -math.huge end
        if ga ~= gb then
            return ga > gb
        end
        local na = tostring(a.name)
        local nb = tostring(b.name)
        if na ~= nb then
            return na < nb
        end
        return false
    end)
    return alts
end

-- The full answer about one hovered item: the logged-in character's own
-- verdict plus, for an unbound BoE, the alt entries. Any failure inside
-- stays inside: a raising client API answers nothing at all.
function Tooltip.Verdicts(link, lines)
    if type(link) ~= "string" or link == "" then
        return nil, false
    end
    if type(ns.db) ~= "table" then
        return nil, false
    end
    if not (Gear and Gear.Judge) then
        return nil, false
    end
    local ok, result = pcall(function()
        local itemID = tonumber(link:match("item:(%d+)"))
        local facts = itemFacts(itemID, link)
        -- Only equippable items get a verdict; a bag of ore has none.
        if not facts.equipLoc then
            return nil
        end
        local item = {
            itemID = itemID,
            link = link, equipLoc = facts.equipLoc,
            minLevel = facts.minLevel,
            classID = facts.classID, subclassID = facts.subclassID,
        }
        local api = judgeApi()
        local rec = currentRecord()
        local own, atLevel
        if rec then
            own, atLevel = judgeAtOrAhead(api, rec, item)
        end
        local alts = {}
        if Tooltip.IsUnboundBoE(lines) then
            alts = altEntries(api, item)
        end
        -- A non-table or unknown own verdict answers nothing.
        if type(own) ~= "table" or own.verdict == "unknown" then
            own = nil
        elseif atLevel ~= nil then
            -- A verdict at a future level that is not an upgrade says
            -- nothing: the item is unusable now and not an upgrade later.
            if own.verdict ~= "upgrade" then
                own = nil
            else
                -- Build a shallow copy so the shared verdict table from
                -- Gear.Judge is never mutated.
                local copy = {}
                for key, value in pairs(own) do
                    copy[key] = value
                end
                copy.atLevel = atLevel
                own = copy
            end
        end
        if own == nil and #alts == 0 then
            return nil
        end
        return { own = own, alts = alts, classID = facts.classID, subclassID = facts.subclassID }
    end)
    if not ok then
        return nil, false
    end
    return result, true
end

-- The one Market-facing line for the alt upgrades: green, naming the
-- first two characters, counting the rest. A future upgrade reads with
-- its level and without a confidence word, because the gain belongs to
-- a character who cannot wear the item yet.
function Tooltip.AltLine(alts)
    if type(alts) ~= "table" or #alts == 0 then
        return nil
    end
    local function render(entry)
        if type(entry) ~= "table" or type(entry.name) ~= "string" then
            return nil
        end
        if entry.atLevel ~= nil then
            return entry.name .. " at level " .. tostring(entry.atLevel)
        end
        return entry.name
    end
    local first = render(alts[1])
    if not first then
        return nil
    end
    local list
    local count = #alts
    if count == 1 then
        list = first
    elseif count == 2 then
        list = first .. " and " .. (render(alts[2]) or "?")
    else
        list = first .. ", " .. (render(alts[2]) or "?")
            .. " and " .. (count - 2) .. " more"
    end
    local text = "Mehlo: upgrade for " .. list
    local conf = type(alts[1]) == "table" and alts[1].confidence or nil
    if alts[1].atLevel == nil
        and (conf == "high" or conf == "medium" or conf == "low") then
        text = text .. " (" .. conf .. " confidence)"
    end
    local detail
    if type(alts[1].reason) == "string" then
        detail = alts[1].reason
    end
    return { text = text, r = GREEN.r, g = GREEN.g, b = GREEN.b, detail = detail }
end

-- True when the hovered item is a kind Gear judges at all. Read the same
-- way Verdicts reads it, and false on any trouble, so a failure never
-- claims "no answer".
local function judgedKind(link)
    local ok, judged = pcall(function()
        local itemID = tonumber(link:match("item:(%d+)"))
        local facts = itemFacts(itemID, link)
        if type(Gear.JudgesKind) ~= "function" then
            return false
        end
        return Gear.JudgesKind({
            equipLoc = facts.equipLoc,
            classID = facts.classID,
            subclassID = facts.subclassID,
        }) == true
    end)
    return ok and judged == true
end

-- The one-word answer Mehlo Market stands on, published so another addon
-- can ask without reaching into this addon's tables. The second return
-- value is a status: nil when Gear is off or the call failed (Market
-- behaves as today), NO_ANSWER when Gear ran and judged this item kind
-- but had no answer for it.
function Tooltip.UpgradeVerdict(link, lines)
    local ok, answer, status = pcall(function()
        if type(ns.db) ~= "table" then
            return nil
        end
        -- The Gear setting off means Gear shows and answers nothing.
        if type(ns.db.settings) == "table" and ns.db.settings.tooltipLine == false then
            return nil
        end
        local verdicts, ran = Tooltip.Verdicts(link, lines)
        if type(verdicts) ~= "table" then
            if ran == true and judgedKind(link) then
                return nil, NO_ANSWER
            end
            return nil
        end
        local own = verdicts.own
        if type(own) == "table" and own.verdict == "upgrade" then
            return "upgrade"
        end
        if type(verdicts.alts) == "table" and #verdicts.alts > 0 then
            return "upgrade"
        end
        if type(own) == "table" and own.verdict == "not" then
            return "not"
        end
        if ran == true and judgedKind(link) then
            return nil, NO_ANSWER
        end
        return nil
    end)
    if not ok then
        return nil
    end
    return answer, status
end

-- The crafted-upgrade answer Mehlo Skills asks for: which recorded
-- characters a crafted item would be an upgrade for right now. Bind on
-- pickup items only ever name the crafter; bind on equip and account
-- items name the current character plus the same-server same-faction
-- neighbours. Everything runs in one pcall and nothing is written.
function Tooltip.CraftedUpgradeFor(itemID, crafterGuid)
    local ok, answer = pcall(function()
        -- Junk ids and junk guids answer nothing instead of raising.
        if type(itemID) ~= "number" or itemID % 1 ~= 0 or itemID <= 0 then
            return nil
        end
        if crafterGuid ~= nil and type(crafterGuid) ~= "string" then
            return nil
        end
        if type(ns.db) ~= "table" then
            return nil
        end
        if not (Gear and Gear.Judge) then
            return nil
        end
        -- The Gear setting off means Gear shows and answers nothing.
        if type(ns.db.settings) == "table"
            and ns.db.settings.tooltipLine == false then
            return nil
        end
        local facts = itemFacts(itemID, nil)
        -- Without an equip location the item cannot be worn; without a
        -- link the judge has no stats to weigh.
        if not facts.equipLoc or type(facts.link) ~= "string" then
            return nil
        end
        local item = {
            itemID = itemID,
            link = facts.link,
            equipLoc = facts.equipLoc,
            minLevel = facts.minLevel,
            classID = facts.classID,
            subclassID = facts.subclassID,
        }
        local api = judgeApi()
        -- Bind type picks the candidate records. An unknown or missing
        -- bind type answers nothing rather than guessing. Each
        -- candidate keeps the key its record was stored under, which
        -- stands in for a guid the record itself does not carry.
        local candidates = {}
        local function addCandidate(record, key)
            candidates[#candidates + 1] = { record = record, key = key }
        end
        if facts.bindType == 1 then
            -- Bind on pickup: only the crafter's own record counts,
            -- because the item can never leave their hands.
            if type(crafterGuid) == "string" and type(ns.db.characters) == "table" then
                local record = ns.db.characters[crafterGuid]
                if type(record) == "table" then
                    addCandidate(record, crafterGuid)
                end
            end
        elseif facts.bindType == 0 or facts.bindType == 2 or facts.bindType == 3 then
            -- BoE and account-bound: the current character plus every
            -- same-server same-faction neighbour, the same test the
            -- unbound BoE alt list uses.
            local me = currentRecord()
            if not me then
                return nil
            end
            local myFaction = me.faction
            if type(myFaction) ~= "string" or not myFaction:match("%S") then
                return nil
            end
            local myGuid = _G.UnitGUID and _G.UnitGUID("player") or nil
            local myServerId = serverId(myGuid)
            if not myServerId then
                return nil
            end
            addCandidate(me, myGuid)
            local characters = type(ns.db.characters) == "table" and ns.db.characters or nil
            if characters then
                for key, record in pairs(characters) do
                    if type(record) == "table" then
                        local recordServerId = serverId(record.guid)
                        if recordServerId and recordServerId == myServerId
                            and record ~= me
                            and type(record.faction) == "string" and record.faction:match("%S")
                            and record.faction == myFaction then
                            addCandidate(record, key)
                        end
                    end
                end
            end
        else
            return nil
        end
        -- Judge every candidate now: a future-level upgrade is not a
        -- gain today, so atLevel must be nil for the entry to count.
        local who = {}
        for _, candidate in ipairs(candidates) do
            local record = candidate.record
            if type(record.name) == "string" then
                local verdict, atLevel = judgeAtOrAhead(api, record, item)
                if type(verdict) == "table" and verdict.verdict == "upgrade"
                    and atLevel == nil then
                    local name = record.name
                    if type(record.surname) == "string" and record.surname ~= "" then
                        name = name .. " " .. record.surname
                    end
                    -- The guid falls back to the db key when the record
                    -- itself does not carry one.
                    who[#who + 1] = {
                        guid = type(record.guid) == "string" and record.guid
                            or (type(candidate.key) == "string" and candidate.key or nil),
                        name = name,
                        seen = type(record.lastSeen) == "number" and record.lastSeen or nil,
                    }
                end
            end
        end
        if #who == 0 then
            return nil
        end
        table.sort(who, function(a, b)
            if a.name ~= b.name then
                return a.name < b.name
            end
            return tostring(a.guid) < tostring(b.guid)
        end)
        -- The slot label is the client's localized name; without it the
        -- equip location itself builds the same word.
        local slot = _G[facts.equipLoc]
        if type(slot) ~= "string" or slot == "" then
            slot = facts.equipLoc:gsub("^INVTYPE_", "")
            slot = slot:lower()
            slot = slot:sub(1, 1):upper() .. slot:sub(2)
        end
        return { slot = slot, who = who }
    end)
    if not ok then
        return nil
    end
    return answer
end

-- Globals are read inside the handler so loading this file never
-- touches the client API before it exists, and so tests can run first.
local function onItemTooltip(tooltip, data)
    if not ns.db then
        return
    end
    -- The Mehlo Gear setting turns the verdict line off.
    if type(ns.db.settings) == "table" and ns.db.settings.tooltipLine == false then
        return
    end
    if not (Gear and Gear.Judge) then
        return
    end
    if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then
        return
    end
    if type(data) ~= "table" or type(data.id) ~= "number" then
        return
    end
    -- Resolve the link that carries the exact stats (suffix, enchant, etc.).
    -- A suffixed item judged from its id would be judged on the wrong stats.
    local link = displayedLink(data)
    if not link then
        return
    end
    -- One call answers for the logged-in character and, when the item is
    -- an unbound BoE, for the alts that could use it.
    local verdicts = Tooltip.Verdicts(link, data.lines)
    if type(verdicts) ~= "table" then
        return
    end
    local line = Tooltip.VerdictLine(verdicts.own)
    if line then
        tooltip:AddLine(line.text, line.r, line.g, line.b)
        if line.detail then
            tooltip:AddLine(line.detail, 0.6, 0.6, 0.6)
        end
    end
    if type(verdicts.own) == "table"
        and verdicts.own.verdict == "upgrade"
        and verdicts.own.atLevel == nil then
        local skillLine = Tooltip.WeaponSkillLine(verdicts.classID, verdicts.subclassID)
        if skillLine then
            tooltip:AddLine(skillLine.text, skillLine.r, skillLine.g, skillLine.b)
        end
    end
    local altLine = Tooltip.AltLine(verdicts.alts)
    if altLine then
        tooltip:AddLine(altLine.text, altLine.r, altLine.g, altLine.b)
        if altLine.detail then
            tooltip:AddLine(altLine.detail, 0.6, 0.6, 0.6)
        end
    end
end

-- Shared with the Gear stash index, which judges stored items the same way the hover does.
Tooltip.ServerId = serverId
Tooltip.JudgeAtOrAhead = judgeAtOrAhead
Tooltip.JudgeApi = judgeApi

Tooltip.OnItemTooltip = onItemTooltip

-- The global is the very function the table exposes, set once at load so
-- Mehlo Market can call it inside pcall without reaching into the addon.
_G.MehloGear_UpgradeVerdict = Tooltip.UpgradeVerdict

-- Mehlo Skills asks the crafted-upgrade question through this global,
-- always inside pcall, and the answer is read-only: nothing is written.
_G.MehloGear_CraftedUpgradeFor = Tooltip.CraftedUpgradeFor

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end
