local _, ns = ...

local Gear = ns.Gear

-- The judge scores by class and spec weights; anything outside the model
-- (set items, unidentified stats, non-class armor or weapons) or without a
-- weights row for its tree and level band gets no verdict.  The weights
-- table is read at call time.

-- Weapon inventory types used for multiple checks.
local WEAPON_LOCS = {
    ["INVTYPE_WEAPON"] = true,
    ["INVTYPE_WEAPONMAINHAND"] = true,
    ["INVTYPE_2HWEAPON"] = true,
    ["INVTYPE_WEAPONOFFHAND"] = true,
    ["INVTYPE_RANGED"] = true,
    ["INVTYPE_RANGEDRIGHT"] = true,
    ["INVTYPE_THROWN"] = true,
}
local RANGED_LOCS = {
    ["INVTYPE_RANGED"] = true,
    ["INVTYPE_RANGEDRIGHT"] = true,
    ["INVTYPE_THROWN"] = true,
}
local OFFHAND_LOCS = {
    ["INVTYPE_SHIELD"] = true,
    ["INVTYPE_HOLDABLE"] = true,
    ["INVTYPE_WEAPONOFFHAND"] = true,
}
local ONE_HAND_MAIN_LOCS = {
    ["INVTYPE_WEAPON"] = true,
    ["INVTYPE_WEAPONMAINHAND"] = true,
}
local NON_WEAPON_BAND_FREE_LOCS = {
    ["INVTYPE_SHIELD"] = true,
    ["INVTYPE_HOLDABLE"] = true,
}

-- Caches for stat patterns (keyed by strings table) and format patterns.
local statPatternCache = setmetatable({}, { __mode = "k" })
local formatPatternCache = {}

-- Strip coloring: remove "|c" followed by 8 hex digits and "|r".
local function stripColors(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The Lua magic characters that need escaping in a pattern.
-- The set is: ^ $ ( ) . [ ] * + - ?
local MAGIC_CHARS = {
    ["^"] = "%^", ["$"] = "%$", ["("] = "%(", [")"] = "%)",
    ["."] = "%.", ["["] = "%[", ["]"] = "%]", ["*"] = "%*",
    ["+"] = "%+", ["-"] = "%-", ["?"] = "%?",
}

-- Escape the Lua magic characters in a string (not % since we need %d/%c).
local function escapeMagic(s)
    local result = ""
    for i = 1, #s do
        local c = s:sub(i, i)
        local esc = MAGIC_CHARS[c]
        if esc then
            result = result .. esc
        else
            result = result .. c
        end
    end
    return result
end

-- Turn a client format string with %c and %d into an anchored Lua pattern.
-- Returns nil when fmt is not a string or still contains another
-- %-conversion such as %s.
local function formatPattern(fmt)
    if type(fmt) ~= "string" then
        return nil
    end
    -- Check for any unconverted %-seq that is not %c or %d.
    local i = 1
    while i <= #fmt do
        local c = fmt:sub(i, i)
        if c == "%" then
            local nextc = fmt:sub(i + 1, i + 1)
            if nextc == "" or (nextc ~= "c" and nextc ~= "d") then
                return nil
            end
            i = i + 2
        elseif c == "\\" then
            -- skip escaped char
            i = i + 2
        else
            i = i + 1
        end
    end
    -- Escape magic chars.
    local escaped = escapeMagic(fmt)
    -- Replace %c and %d with capture groups.
    local pattern = escaped:gsub("%%c", "([%%+%%%-])"):gsub("%%d", "(%%d+)")
    return "^" .. pattern .. "$"
end

-- Match a pattern against text and return the signed number.
-- With two captures the first is the sign ("-" negates), the last is the number.
local function matchValue(pattern, text)
    local match = { text:match(pattern) }
    if #match == 0 then
        return nil
    end
    local sign, num
    if #match >= 2 then
        sign = match[1]
        num = match[#match]
    else
        sign = "+"
        num = match[1]
    end
    local n = tonumber(num)
    if n == nil then
        return nil
    end
    if sign == "-" then
        return -n
    end
    return n
end

-- Read tooltip lines: nil when api.GetTooltipLines is not a function, link
-- is not a string, the call errors, or the answer is not a table.
local function readLines(api, link)
    if type(api.GetTooltipLines) ~= "function" then
        return nil
    end
    if type(link) ~= "string" then
        return nil
    end
    local ok, result = pcall(api.GetTooltipLines, link)
    if not ok or type(result) ~= "table" then
        return nil
    end
    return result
end

-- Read item stats: nil when api.GetItemStats is not a function, link not a
-- string, call errors, the answer is not a table or it is empty.
local function readStats(api, link)
    if type(api.GetItemStats) ~= "function" then
        return nil
    end
    if type(link) ~= "string" then
        return nil
    end
    local ok, result = pcall(api.GetItemStats, link)
    if not ok then
        return nil
    end
    if type(result) ~= "table" then
        return nil
    end
    local count = 0
    for _ in pairs(result) do
        count = count + 1
    end
    if count == 0 then
        return nil
    end
    return result
end

-- Parse the weapon speed from tooltip lines.
local function parseSpeed(api, lines)
    if lines == nil then
        return nil
    end
    local speedLabel = "Speed"
    if type(api.strings) == "table" and type(api.strings.WEAPON_SPEED) == "string" then
        speedLabel = api.strings.WEAPON_SPEED
    end
    -- Escape Lua magic characters so a label like "Spd. [x]" is matched
    -- literally.
    local escapedLabel = escapeMagic(speedLabel)
    local pattern = "^" .. escapedLabel .. "%s+(%d+[%.,]?%d*)$"
    for i = 1, #lines do
        local line = lines[i]
        local text
        if type(line.right) == "string" then
            text = stripColors(line.right)
        elseif type(line.left) == "string" then
            text = stripColors(line.left)
        else
            text = ""
        end
        local m = { text:match(pattern) }
        if #m > 0 then
            local s = m[1]
            s = s:gsub(",", ".")
            local n = tonumber(s)
            if n then
                return n
            end
        end
    end
    return nil
end

-- Speed band: 1 below 2.0, 2 from 2.0 up to and including 2.7, 3 above 2.7.
local function speedBand(speed)
    if speed < 2.0 then
        return 1
    elseif speed <= 2.7 then
        return 2
    end
    return 3
end

-- Check whether an item has a set ID.
-- Returns found (boolean), setID.  found is false when api.GetItemInfo is
-- not a function, the call errors or its first return is nil.
local function setIDOf(api, link)
    if type(api.GetItemInfo) ~= "function" then
        return false, nil
    end
    if type(link) ~= "string" then
        return false, nil
    end
    local results = { pcall(api.GetItemInfo, link) }
    local ok = results[1]
    local name = results[2]
    local setID = results[17]
    if not ok then
        return false, nil
    end
    if name == nil then
        return false, nil
    end
    return true, setID
end

-- Verify that every stat key is known, the item has no set, and the
-- effect and stat lines match expectations.
-- No tooltip data: stats cannot be checked against the tooltip, so no verdict.
local function effectsAndStatsOk(api, class, link, stats, lines)
    local strings = api.strings
    if type(strings) ~= "table" then
        return false
    end

    local spellKnown = false
    local hasSpell = false
    if type(api.GetItemSpell) == "function" then
        local ok, spellName = pcall(api.GetItemSpell, link)
        if ok then
            spellKnown = true
            hasSpell = spellName ~= nil
        else
            spellKnown = false
        end
    end

    if lines == nil then
        return false
    end

    -- Lines are available.
    local ONEQUIP = strings.ITEM_SPELL_TRIGGER_ONEQUIP
    local ONUSE = strings.ITEM_SPELL_TRIGGER_ONUSE
    local ONPROC = strings.ITEM_SPELL_TRIGGER_ONPROC
    if type(ONEQUIP) ~= "string" or type(ONUSE) ~= "string" or type(ONPROC) ~= "string" then
        return false
    end

    -- Build stat format patterns from strings (cached per strings table).
    local statPatterns = statPatternCache[strings]
    if statPatterns == nil then
        statPatterns = {}
        for name, fmt in pairs(strings) do
            if type(name) == "string" and name:sub(1, 9) == "ITEM_MOD_" and name:sub(-6) ~= "_SHORT" and type(fmt) == "string" then
                local key = name .. "_SHORT"
                local pat = formatPattern(fmt)
                if pat ~= nil then
                    statPatterns[key] = pat
                end
            end
        end
        statPatternCache[strings] = statPatterns
    end

    local matched = {}
    local explained = false

    local W = Gear.Weights
    for li = 1, #lines do
        local line = lines[li]
        local text = stripColors(line.left or "")
        if text ~= "" then
            -- OnProc or OnUse lines: return false.
            if text:sub(1, #ONUSE) == ONUSE then
                return false
            end
            if text:sub(1, #ONPROC) == ONPROC then
                return false
            end

            -- Try stat patterns first.
            local statMatched = false
            for key, pat in pairs(statPatterns) do
                local n = matchValue(pat, text)
                if n ~= nil then
                    if stats[key] ~= n then
                        return false
                    end
                    matched[key] = true
                    if text:sub(1, #ONEQUIP) == ONEQUIP then
                        explained = true
                    end
                    statMatched = true
                    break
                end
            end
            if statMatched then
                -- Continue to the next line.
            elseif text:sub(1, #ONEQUIP) == ONEQUIP then
                -- Strip the trigger prefix and leading space.
                local rest = text:sub(#ONEQUIP + 1)
                rest = rest:match("^%s*(.*)$")
                local equipMatch = false
                for ei = 1, #W.EQUIP_FORMATS do
                    local ef = W.EQUIP_FORMATS[ei]
                    local pat = formatPatternCache[ef.format]
                    if pat == nil then
                        pat = formatPattern(ef.format)
                        formatPatternCache[ef.format] = pat
                    end
                    if pat then
                        local n = matchValue(pat, rest)
                        if n ~= nil then
                            if stats[ef.key] ~= n then
                                return false
                            end
                            matched[ef.key] = true
                            explained = true
                            equipMatch = true
                            break
                        end
                    end
                end
                if not equipMatch then
                    return false
                end
            end
        end
    end

    if hasSpell and not explained then
        return false
    end

    for key in pairs(stats) do
        if not W.NO_LINE_KEYS[key] then
            if not matched[key] then
                return false
            end
        end
    end

    return true
end

-- Check whether an item fits the model: all stats are known, no set, and
-- effects and stats match.
local function itemInModel(api, class, link, stats)
    local W = Gear.Weights
    for key in pairs(stats) do
        if not W.IsKnown(class, key) then
            return false
        end
    end

    local found, setID = setIDOf(api, link)
    if not found then
        return false
    end
    if found and setID ~= nil and setID ~= 0 then
        return false
    end

    local lines = readLines(api, link)
    return effectsAndStatsOk(api, class, link, stats, lines)
end

-- Determine usability: returns true, false or nil.
local function usable(api, record, item, isCurrent, lines)
    local tableAnswer
    if item.classID == 4 then
        tableAnswer = Gear.Weights.ArmorUsable(record.class, record.level, 4, item.subclassID, item.equipLoc)
    elseif item.classID == 2 then
        tableAnswer = Gear.Weights.WeaponUsable(record.class, 2, item.subclassID)
    else
        tableAnswer = nil
    end

    if isCurrent then
        if lines ~= nil then
            for i = 1, #lines do
                if lines[i].red == true then
                    return false
                end
            end
            if tableAnswer == false then
                return nil
            end
            return true
        else
            return tableAnswer
        end
    end

    -- Not the current character.
    if type(api.strings) ~= "table" then
        return nil
    end
    if lines == nil then
        return nil
    end

    local strings = api.strings
    local classesPrefix = strings.ITEM_CLASSES_ALLOWED
    local racesPrefix = strings.ITEM_RACES_ALLOWED
    local minLevelPrefix = strings.ITEM_MIN_LEVEL

    local classesCheck = nil -- nil means not seen yet
    if type(classesPrefix) == "string" then
        local prefix = classesPrefix:match("^(.-)%%s")
        if prefix then
            classesCheck = prefix
        end
    end
    local racesCheck = nil
    if type(racesPrefix) == "string" then
        local prefix = racesPrefix:match("^(.-)%%s")
        if prefix then
            racesCheck = prefix
        end
    end
    local minLevelCheck = nil
    if type(minLevelPrefix) == "string" then
        local beforeD = minLevelPrefix:match("^(.-)%%d")
        if beforeD then
            minLevelCheck = beforeD
        end
    end
    -- The first word of ITEM_MIN_LEVEL.
    local minLevelFirstWord = nil
    if type(minLevelPrefix) == "string" then
        minLevelFirstWord = minLevelPrefix:match("^(%S+)")
    end

    local className = nil
    if classesCheck and strings.LOCALIZED_CLASS_NAMES_MALE then
        className = strings.LOCALIZED_CLASS_NAMES_MALE[record.class]
    end

    for i = 1, #lines do
        local text = stripColors(lines[i].left or "")
        if text ~= "" then
            if classesCheck and text:sub(1, #classesCheck) == classesCheck then
                if className == nil then
                    return nil
                end
                if not text:find(className, 1, true) then
                    return false
                end
                -- Continue to next line.
            elseif racesCheck and text:sub(1, #racesCheck) == racesCheck then
                return nil
            elseif minLevelFirstWord and text:sub(1, #minLevelFirstWord) == minLevelFirstWord then
                if minLevelCheck and text:sub(1, #minLevelCheck) == minLevelCheck then
                    -- Accept level requirements.
                else
                    return nil
                end
            end
        end
    end

    return tableAnswer
end

-- Return the tree index to use: record.spec when valid (integer 1-3,
-- specPoints is a number and not stale), otherwise nil for the default.
local function specFor(record, W)
    local spec = record.spec
    if type(spec) ~= "number" then
        return nil
    end
    if math.floor(spec) ~= spec then
        return nil
    end
    if spec < 1 or spec > 3 then
        return nil
    end
    local points = record.specPoints
    if type(points) ~= "number" then
        return nil
    end
    local level = type(record.level) == "number" and record.level or 0
    if points < level - W.STALE_LEVEL_OFFSET then
        return nil
    end
    return spec
end

-- Slots for a given equip location, with the dual wield override for
-- INVTYPE_WEAPON on dual-wielding classes.
local function slotsFor(record, equipLoc)
    if equipLoc == "INVTYPE_RELIC" then
        return nil
    end
    local slots = Gear.SlotFor(equipLoc)
    if slots == nil then
        return nil
    end
    if equipLoc ~= "INVTYPE_WEAPON" then
        return slots
    end
    local class = record.class
    local W = Gear.Weights
    local entry = W and W.CLASSES[class]
    if entry and entry.dualWield then
        return { 16, 17 }
    end
    return slots
end

-- Compute score, clamped to non-negative.
local function score(W, row, stats, ranged)
    local s = W.Score(row, stats, ranged)
    if s < 0 then
        return 0
    end
    return s
end

-- Profession tools are not weapons to judge.
local function isTool(item)
    if item.classID ~= 2 then
        return false
    end
    return item.subclassID == 14 or item.subclassID == 20
end

-- Is item better for the character in record?
-- Returns nil (no verdict) or { verdict, source, percent, slot }.
function Gear.Judge(api, record, item)
    if type(item) ~= "table" then
        return nil
    end
    if isTool(item) then
        return nil
    end
    record = type(record) == "table" and record or {}
    api = type(api) == "table" and api or {}

    local W = Gear.Weights
    local class = record.class
    if not W or not W.IsVerified(class) then
        return nil
    end

    -- Level gate.
    if type(record.level) == "number" and type(item.minLevel) == "number"
        and item.minLevel > record.level then
        return nil
    end

    local slots = slotsFor(record, item.equipLoc)
    if slots == nil or #slots == 0 then
        return nil
    end

    -- Worn self: same itemID in a compared slot.
    if type(item.itemID) == "number" and type(record.slots) == "table" then
        for i = 1, #slots do
            local entry = record.slots[slots[i]]
            if type(entry) == "table" and entry.itemID == item.itemID then
                return nil
            end
        end
    end

    -- The two-hander worn rule.
    local mainEntry = type(record.slots) == "table" and record.slots[16] or nil
    if type(mainEntry) == "table" and mainEntry.equipLoc == "INVTYPE_2HWEAPON" then
        if OFFHAND_LOCS[item.equipLoc] then
            return { verdict = "not", source = "stats", percent = nil, slot = 16 }
        end
        if ONE_HAND_MAIN_LOCS[item.equipLoc] then
            return nil
        end
    end

    local playerGuid
    if type(record.guid) == "string" and type(api.UnitGUID) == "function" then
        local ok, guid = pcall(api.UnitGUID, "player")
        if ok then
            playerGuid = guid
        end
    end
    local isCurrent = type(record.guid) == "string" and playerGuid == record.guid

    local lines = readLines(api, item.link)
    local u = usable(api, record, item, isCurrent, lines)
    if u == false then
        return { verdict = "not", source = "stats", percent = nil, slot = slots[1] }
    end
    if u == nil then
        return nil
    end

    -- A tree or level band without a row has no verdict (the "not" answer
    -- above comes from the class armor and weapon rules, which need no
    -- weights).
    local row = W.Row(class, specFor(record, W), record.level)
    if row == nil then
        return nil
    end

    local stats = readStats(api, item.link)
    if stats == nil then
        return { verdict = "unknown", source = "stats", percent = nil, slot = slots[1] }
    end

    if not itemInModel(api, class, item.link, stats) then
        return nil
    end

    local ranged = RANGED_LOCS[item.equipLoc] ~= nil
    local isWeapon = WEAPON_LOCS[item.equipLoc] ~= nil
    local margin = isWeapon and W.MARGIN.weapon or W.MARGIN.armor

    -- Candidate speed for weapons.
    local candSpeed
    if isWeapon then
        candSpeed = parseSpeed(api, lines)
        if candSpeed == nil then
            return nil
        end
    end

    -- Build options.
    local options = {}
    if item.equipLoc == "INVTYPE_2HWEAPON" then
        -- One option combining both hands.
        options[#options + 1] = {
            slot = 16,
            speedFrom = 16,
        }
    else
        for i = 1, #slots do
            options[#options + 1] = {
                slot = slots[i],
                speedFrom = slots[i],
            }
        end
    end

    -- Compute worn scores.
    local unknownVerdict = { verdict = "unknown", source = "stats", percent = nil, slot = slots[1] }
    for oi = 1, #options do
        local opt = options[oi]
        local slot = opt.slot
        local entry = type(record.slots) == "table" and record.slots[slot] or nil
        if entry == nil then
            opt.worn = 0
        else
            local link = entry.link
            if type(link) ~= "string" then
                return unknownVerdict
            end
            local wstats = readStats(api, link)
            if wstats == nil then
                return unknownVerdict
            end
            if not itemInModel(api, class, link, wstats) then
                return nil
            end
            local wRanged = RANGED_LOCS[entry.equipLoc] == true or slot == 18
            opt.worn = score(W, row, wstats, wRanged)
        end

        -- Speed band rule for weapons.
        if isWeapon then
            local speedEntry
            if opt.speedFrom == 16 and item.equipLoc == "INVTYPE_2HWEAPON" then
                -- For 2H candidate, the band is determined by the MH worn.
                speedEntry = type(record.slots) == "table" and record.slots[opt.speedFrom] or nil
            else
                speedEntry = type(record.slots) == "table" and record.slots[opt.speedFrom] or nil
            end
            if speedEntry ~= nil then
                local wepLoc = speedEntry.equipLoc
                -- Missing equipLoc means the worn entry data is incomplete;
                -- return silent instead of guessing the speed band.
                if wepLoc == nil then
                    return nil
                end
                -- Only check speed if the worn item is a weapon.
                if WEAPON_LOCS[wepLoc] then
                    local wornLines = readLines(api, speedEntry.link)
                    if wornLines == nil then
                        return nil
                    end
                    local wspeed = parseSpeed(api, wornLines)
                    if wspeed == nil then
                        return nil
                    end
                    if speedBand(wspeed) ~= speedBand(candSpeed) then
                        return nil
                    end
                elseif not NON_WEAPON_BAND_FREE_LOCS[wepLoc] then
                    -- An unrecognized equip location: no verdict.
                    return nil
                end
            end
        end
    end

    -- For the two-hander option, sum both hands.
    if item.equipLoc == "INVTYPE_2HWEAPON" then
        local ohEntry = type(record.slots) == "table" and record.slots[17] or nil
        if ohEntry ~= nil then
            if type(ohEntry.equipLoc) ~= "string" or
               (not WEAPON_LOCS[ohEntry.equipLoc] and not NON_WEAPON_BAND_FREE_LOCS[ohEntry.equipLoc]) then
                return nil
            end
            local ohLink = ohEntry.link
            if type(ohLink) == "string" then
                local ohStats = readStats(api, ohLink)
                if ohStats == nil then
                    return unknownVerdict
                end
                if not itemInModel(api, class, ohLink, ohStats) then
                    return nil
                end
                local ohRanged = RANGED_LOCS[ohEntry.equipLoc] == true or false
                options[1].worn = options[1].worn + score(W, row, ohStats, ohRanged)
            else
                return unknownVerdict
            end
        end
    end

    local cand = score(W, row, stats, ranged)

    -- Evaluate each option.
    local upgradeOptions = {}
    local notOptions = {}

    for oi = 1, #options do
        local opt = options[oi]
        local gain = cand - opt.worn

        local isUpgrade
        if opt.worn <= 0 and cand > 0 then
            isUpgrade = true
        elseif opt.worn > 0 and gain > 0 and gain >= opt.worn * margin - 1e-9 then
            isUpgrade = true
        else
            isUpgrade = false
        end

        local isNot
        if opt.worn > 0 and cand < opt.worn and (opt.worn - cand) >= opt.worn * margin - 1e-9 then
            isNot = true
        else
            isNot = false
        end

        if isUpgrade then
            upgradeOptions[#upgradeOptions + 1] = { slot = opt.slot, gain = gain, worn = opt.worn }
        end
        if isNot then
            notOptions[#notOptions + 1] = { slot = opt.slot, gain = cand - opt.worn }
        end
    end

    if #upgradeOptions > 0 then
        -- Pick the upgrade option with the largest gain; tie goes to first.
        local best = upgradeOptions[1]
        for i = 2, #upgradeOptions do
            if upgradeOptions[i].gain > best.gain then
                best = upgradeOptions[i]
            end
        end
        local pct
        if best.worn > 0 then
            pct = best.gain / best.worn
        else
            pct = nil
        end
        return { verdict = "upgrade", source = "stats", percent = pct, slot = best.slot }
    end

    if #options == #notOptions then
        -- Every option is a "not"; pick the option with the lowest gain (first).
        local best = notOptions[1]
        for i = 2, #notOptions do
            if notOptions[i].gain < best.gain then
                best = notOptions[i]
            end
        end
        return { verdict = "not", source = "stats", percent = nil, slot = best.slot }
    end

    return nil
end