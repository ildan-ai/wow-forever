local _, ns = ...

local FishPlanView = {}
ns.FishPlanView = FishPlanView

-- Local data reference, set inside functions so it is not read at load.
local D -- set to ns.FishPlanData inside functions

-- Ensure the data module is loaded before use.
local function data()
    if not D then
        D = ns.FishPlanData
    end
    return D
end

-- Format copper as a money string.
function FishPlanView.MoneyText(copper)
    if type(copper) ~= "number" or copper < 1 then
        return nil
    end
    local c = math.floor(copper)
    local g = math.floor(c / 10000)
    local s = math.floor(c % 10000 / 100)
    local cc = c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if cc > 0 then parts[#parts + 1] = cc .. "c" end
    return table.concat(parts, " ")
end

-- Stub for the expanded more-section; a later task fills this.
local function appendMore(model, lines)
end

-- Build a line table for the view.
local function add(lines, kind, text)
    lines[#lines + 1] = { text = text, kind = kind }
end

-- Return a fish display name without the leading "Raw ".
local function plain(fishKey)
    return data().FISH[fishKey].name:gsub("^Raw ", "")
end

-- Render a plan model as an array of line tables.
function FishPlanView.Lines(model, expanded)
    local lines = {}

    if type(model) ~= "table" or model.status == "no-character" then
        add(lines, "text", "Pick a character at the left to see a fish plan.")
        return lines
    end

    if model.status == "not-horde" then
        add(lines, "text", "The fish plan covers Horde characters only. " .. (model.name or "This character") .. " is not Horde.")
        return lines
    end

    if model.status == "no-fishing" then
        add(lines, "text", (model.name or "This character") .. " has no Fishing recorded. Learn Fishing, log in once, and the plan appears.")
        return lines
    end

    -- status == "ok"
    local fishing = model.fishing
    local cooking = model.cooking

    -- Head line
    local headText = model.name .. ", level " .. model.level .. ", " .. model.zone .. ": Fishing " .. fishing.skill .. " of " .. fishing.max
    if cooking then
        headText = headText .. ", Cooking " .. cooking.skill .. " of " .. cooking.max
    else
        headText = headText .. ", no Cooking recorded"
    end
    add(lines, "head", headText)

    -- Hero section
    local hero = model.hero
    if hero.mode == "learn" then
        local rank = hero.rank
        if rank then
            add(lines, "hero", "Fishing is at its cap of " .. fishing.max .. ": learn " .. rank.learn .. ".")
            add(lines, "text", "Needs: " .. rank.needs .. ".")
        else
            add(lines, "hero", "Fishing is at its cap of " .. fishing.max .. ": the next rank is unknown.")
        end
    elseif hero.stop == nil then
        add(lines, "hero", "No guide stop covers Fishing " .. fishing.skill .. ": unknown.")
    else
        local h = hero
        local stop = h.stop
        add(lines, "hero", "Fishing stop for Fishing " .. fishing.skill .. ": " .. stop.name)
        if h.spot then
            add(lines, "text", "Stand at: " .. h.spot .. " (spot unknown; Forever guide)")
        else
            add(lines, "text", "Stand at: unknown (no source names the spot)")
        end
        if h.catches then
            add(lines, "text", "Done when: Fishing " .. h.doneAt .. " (" .. h.points .. " more points, about " .. h.catches .. " catches; estimate from guide counts)")
        else
            add(lines, "text", "Done when: Fishing " .. h.doneAt .. " (" .. h.points .. " more points; catches per point unknown)")
        end
        add(lines, "text", "If a cast is refused (skill too low or no fish): the stop is wrong. Try the next row in More and the catch log will note it.")
        -- Level line
        local zone = stop.zone
        local zl = stop.zoneLevel
        if h.levelsChar == nil then
            add(lines, "text", zone .. " level: unknown.")
        else
            add(lines, "text", zone .. " is level " .. zl .. " (Classic ref); " .. model.name .. " is level " .. model.level .. ", " .. (h.levelsChar and "inside" or "outside") .. " that range.")
        end
        if stop.needs then
            add(lines, "text", "Bring: " .. stop.needs)
        end
        -- Cook fish line
        if h.cookFish and #h.cookFish > 0 then
            local names = {}
            for _, fishKey in ipairs(h.cookFish) do
                names[#names + 1] = plain(fishKey)
            end
            add(lines, "text", "Cooking points here: " .. table.concat(names, ", ") .. " (Classic ref share).")
        else
            if cooking then
                add(lines, "text", "Cooking points here: none from this stop's fish at Cooking " .. cooking.skill .. ".")
            else
                add(lines, "text", "Cooking points here: no Cooking recorded.")
            end
        end
        if h.verified then
            add(lines, "text", "Verified by your catch log.")
        else
            add(lines, "text", "Not verified by a catch here yet.")
        end
    end

    -- Prep section
    if type(model.prep) == "table" then
        add(lines, "head", "Cooking prep (uses fish already in the bags; estimates)")
        if type(model.prep.steps) == "table" then
            for i, step in ipairs(model.prep.steps) do
                add(lines, "step", i .. ". " .. step)
            end
        end
        if model.prep.whereCooks then
            add(lines, "unknown", model.prep.whereCooks)
        end
    end

    -- Link line
    local more = model.more
    local moreCount = 0
    if type(more) == "table" and type(more.after) == "table" then
        moreCount = #more.after
    end
    if expanded then
        add(lines, "link", "Hide more")
    else
        add(lines, "link", "More: Barrens candidate, other stops, after " .. fishing.max .. " (" .. moreCount .. ")")
    end

    if expanded then
        appendMore(model, lines)
    end

    return lines
end

return FishPlanView