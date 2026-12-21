local _, ns = ...

local Bar = {}

-- What the one key does on the next press, shown as text on the bar. The
-- decision comes from the view that Keys.Evaluate publishes; the oneKeyOn flag
-- lets the caller say the player turned the addon off in Settings, and
-- poleName is the display name of the pole in the bags so the text can use
-- the real item name rather than a generic label.
function Bar.NextPress(view, oneKeyOn, poleName)
    if oneKeyOn == false then
        return "nothing (the one key is off in Settings)"
    end
    if view == nil or type(view) ~= "table" then
        return "nothing (no Fishing Pole in your bags)"
    end
    if view.action == "equip" then
        return "put on " .. (poleName or "your Fishing Pole")
    end
    if view.action == "cast" then
        return "cast Fishing"
    end
    if view.action == "loot" then
        return "loot the bobber"
    end
    if view.action == "wait" then
        return "nothing yet (the target is not the bobber)"
    end
    -- Any other action, including nil or a view that is not a table, means
    -- there is no pole to act on. When one is worn the action is genuinely
    -- "nothing"; when none is worn the player simply lacks a pole.
    if view.poleWorn ~= true then
        return "nothing (no Fishing Pole in your bags)"
    end
    return "nothing"
end

-- The grey hint line under the next press text. Always the same string,
-- but kept as a function so callers do not hardcode the message and a later
-- change has one place to update.
function Bar.NextHint()
    return "Changes as you fish: cast, then loot."
end

-- The list of keys bound to the fish key action, joined for display. keyTexts
-- is a list of strings from the binding query. When the list is empty or is
-- not a table the key has not been set yet and the caller shows "not set".
-- Returns the joined text and true when a binding exists, or "not set" and
-- false when it does not.
function Bar.KeyLine(keyTexts)
    if type(keyTexts) ~= "table" or #keyTexts == 0 then
        return "not set", false
    end
    return table.concat(keyTexts, ", "), true
end

-- Help text shown next to the key line, pointing the player at the right
-- place in the game UI. Kept as a constant on the module so both the bar and
-- any tooltip or help panel can read the same string.
Bar.KEY_HELP = "Set it in Key Bindings under Mehlo Fishing. Pick a key you use for nothing else."

-- Two lines about the fishing pole: what is worn (or in bags) and an optional
-- note. poleName is the display name from the item cache, or nil when the
-- client has not resolved the tooltip yet. Returns the main text and a note
-- or nil.
function Bar.PoleLine(view, poleName)
    if view == nil or type(view) ~= "table" then
        return "none in bags", nil
    end
    local label = poleName or "Fishing Pole"
    if view.poleWorn == true then
        return label .. " (on)", nil
    end
    if view.poleID ~= nil then
        return label .. " (in bags)", "The fish key equips it first."
    end
    return "none in bags", nil
end

-- Two lines about the lure: where it is and whether the apply button should
-- show. Returns the main text and a boolean saying whether the button appears.
-- The button only shows when a lure is carried and the pole is worn, since a
-- lure can only be applied to a pole already in hand.
function Bar.LureLine(view)
    if view == nil or type(view) ~= "table" then
        return "none in bags", false
    end
    if view.lureOn == true then
        return "on the pole", false
    end
    if view.lureID ~= nil then
        local count = view.lureCount or 1
        return (view.lureName or "Lure") .. " x" .. count, view.poleWorn == true
    end
    return "none in bags", false
end

-- The catch count for the current trip as text. One fish reads "1 fish"
-- (singular), any other positive count reads "N fish". Non-number, negative
-- or zero counts read "0 fish".
function Bar.TripText(n)
    if type(n) ~= "number" or n < 1 then
        return "0 fish"
    end
    local count = math.floor(n)
    if count == 1 then
        return "1 fish"
    end
    return count .. " fish"
end

-- The Fishing skill rank and max from the client skill API. Walks every skill
-- line looking for the first non-header line named "Fishing" with a numeric
-- rank and maxRank. Both client functions are called inside a pcall so a
-- missing or broken API never throws. Returns rank, maxRank when found, or
-- nil, nil otherwise.
function Bar.FishingSkill(api)
    if type(api) ~= "table" then
        return nil, nil
    end
    if type(api.GetNumSkillLines) ~= "function" then
        return nil, nil
    end
    if type(api.GetSkillLineInfo) ~= "function" then
        return nil, nil
    end
    local ok, numLines = pcall(api.GetNumSkillLines)
    if not ok or type(numLines) ~= "number" then
        return nil, nil
    end
    for index = 1, numLines do
        local lineOk, name, isHeader, _, rank, _, _, maxRank = pcall(api.GetSkillLineInfo, index)
        if lineOk then
            if name == "Fishing" and not isHeader then
                if type(rank) == "number" and type(maxRank) == "number" then
                    return rank, maxRank
                end
            end
        end
    end
    return nil, nil
end

-- The Fishing skill as a display string: "Fishing rank/max" when both numbers
-- are present, or an empty string when either is missing. An unknown skill
-- shows nothing rather than a guess.
function Bar.SkillText(rank, maxRank)
    if type(rank) == "number" and type(maxRank) == "number" then
        return "Fishing " .. rank .. "/" .. maxRank
    end
    return ""
end

-- A placement record for saving window position. Returns a table with the four
-- fields when point and relPoint are strings and x and y are numbers, or nil
-- when any piece is missing or the wrong type. Used by the frame code to
-- persist and restore the bar position.
function Bar.PlacementRecord(point, relPoint, x, y)
    if type(point) ~= "string" or type(relPoint) ~= "string" then
        return nil
    end
    if type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    return { point = point, relPoint = relPoint, x = x, y = y }
end

ns.Bar = Bar