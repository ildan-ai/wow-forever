local _, ns = ...

local FishPlanView = {}
ns.FishPlanView = FishPlanView

-- Local data reference, set inside functions so it is not read at load.
local D

-- Ensure the data module is loaded before use.
local function data()
    if not D then
        D = ns.FishPlanData
    end
    return D
end

-- Create a message block with a single white run.
local function messageBlock(text)
    return {
        type = "message",
        runs = { { text = text, color = "white" } }
    }
end

-- Create a header block.
local function headerBlock(model)
    return {
        type = "header",
        name = model.name,
        class = model.class,
        level = model.level,
        zone = model.zone,
        fishing = model.fishing,
        cooking = model.cooking
    }
end

-- Create a hero block with the given gold flag and paragraphs.
local function heroBlock(gold, paras)
    return {
        type = "hero",
        gold = gold,
        icon = "Interface\\Icons\\Trade_Fishing",
        paras = paras
    }
end

-- Create a heading block.
local function headingBlock(text)
    return { type = "heading", text = text }
end

-- Create a step block with the given number and runs.
local function stepBlock(n, runs)
    return { type = "step", n = n, runs = runs }
end

-- Create a note block with the given runs.
local function noteBlock(runs)
    return { type = "note", runs = runs }
end

-- Create a divider block.
local function dividerBlock()
    return { type = "divider" }
end

-- Fish name for display: short form, or name without the leading "Raw ".
local function fishName(e, short)
    local D = data()
    local entry = D.FISH[e.fish]
    if short then
        return entry.short
    end
    return (entry.name:gsub("^Raw ", ""))
end

-- Describe what drops at a stop, from shares and the stop's own summary.
local function fishText(shares, stop, short)
    local list = shares.list or {}
    local names = {}
    for _, e in ipairs(list) do
        names[#names + 1] = fishName(e, short)
    end
    if list[1] and list[1].pct then
        local parts = {}
        for _, e in ipairs(list) do
            parts[#parts + 1] = fishName(e, short) .. " " .. math.floor(e.pct + 0.5) .. "%"
        end
        return table.concat(parts, ", ")
    elseif not shares.mine and stop.summary then
        return stop.summary
    else
        return table.concat(names, ", then ")
    end
end

-- Hero paragraph for the fish mode: where to stand.
local function fishPara1(h, s)
    local runs = {}
    local t = "Fish now: " .. s.place
    if s.pin then
        t = t .. " (" .. s.pin .. ")"
    end
    t = t .. ", " .. s.zone
    runs[1] = { text = t, color = "gold" }
    if h.lo then
        if h.above then
            runs[2] = { text = "(" .. h.lo .. "-" .. h.hi .. ", above your level)", color = "red" }
        else
            runs[2] = { text = "(" .. h.lo .. "-" .. h.hi .. ")", color = "gold" }
        end
    end
    return runs
end

-- Hero paragraph for the fish mode: bait and no-fail note.
local function fishPara2(model, s)
    local parts = {}
    if s.bait then
        parts[#parts + 1] = "Bait: " .. s.bait
    end
    if model.fishing.skill < s.nofail then
        parts[#parts + 1] = "From " .. s.nofail .. " no fish get away."
    else
        parts[#parts + 1] = "No fish get away."
    end
    return { { text = table.concat(parts, " "), color = "white" } }
end

-- Hero paragraph for the fish mode: what you catch.
local function fishPara3(h, s)
    local runs = {
        { text = "You catch: " .. fishText(h.shares, s, false) .. ".", color = "white" }
    }
    if h.shares.chip then
        runs[2] = { tag = h.shares.chip, kind = "yours" }
    end
    return runs
end

-- Hero paragraph for the fish mode: when the stop is done and what follows.
local function fishPara4(h)
    local t = "Done at: Fishing " .. h.doneAt
    if h.catches then
        local n = h.catches
        if n >= 20 then
            n = math.floor((n + 5) / 10) * 10
        end
        t = t .. ", about " .. n .. " more catches"
    end
    t = t .. "."
    if h.nextRank then
        t = t .. " Then learn " .. h.nextRank.learn .. "."
        return { { text = t, color = "white" } }
    elseif h.nextStop then
        if h.nextLo then
            return {
                { text = t .. " Then " .. h.nextStop.zone, color = "white" },
                { text = "(" .. h.nextLo .. "-" .. h.nextHi .. (h.nextAbove and ", above your level" or "") .. ").", color = "grey" }
            }
        end
        return { { text = t .. " Then " .. h.nextStop.zone .. ".", color = "white" } }
    end
    return { { text = t, color = "white" } }
end

-- Hero block for the fish mode.
local function fishHeroBlock(h, model)
    local s = h.stop
    return heroBlock(true, {
        fishPara1(h, s),
        fishPara2(model, s),
        fishPara3(h, s),
        fishPara4(h)
    })
end

-- Hero block for the learn mode.
local function learnHeroBlock(h)
    local r = h.rank
    local paras
    if r.max == 225 then
        if h.locked then
            paras = {
                { { text = "Fishing stops at 225 until level " .. r.level .. ".", color = "gold" } },
                { { text = "Then " .. data().QUEST, color = "white" } }
            }
        else
            paras = {
                { { text = "Fishing is at 225: learn " .. r.learn .. ".", color = "gold" } },
                { { text = data().QUEST, color = "white" } }
            }
        end
    else
        paras = {
            { { text = "Fishing is at its cap of " .. r.max .. ": learn " .. r.learn .. ".", color = "gold" } },
            { { text = "Needs Fishing " .. r.skill .. " and level " .. r.level .. (r.from and (", " .. r.from) or "") .. ".", color = "white" } }
        }
    end
    return heroBlock(false, paras)
end

-- Hero block for the done mode.
local function doneHeroBlock(model)
    return heroBlock(false, {
        { { text = "Fishing is at its cap of " .. model.fishing.max .. ".", color = "gold" } }
    })
end

-- Hero block for the none mode.
local function noneHeroBlock(model)
    return heroBlock(false, {
        { { text = "No stop covers Fishing " .. model.fishing.skill .. ".", color = "gold" } }
    })
end

-- The rank whose cap equals the fishing cap.
local function rankForMax(max)
    for _, rank in ipairs(data().RANKS) do
        if rank.max == max then
            return rank
        end
    end
    return nil
end

-- Cell: zone level range for a table row.
local function zoneLevelCell(r)
    if r.stop.city then
        return { { { text = "city", color = "white" } } }
    elseif not r.lo then
        return { {} }
    elseif r.above then
        return { {
            { text = r.lo .. "-" .. r.hi, color = "red" },
            { text = "above your level", color = "white" }
        } }
    end
    return { { { text = r.lo .. "-" .. r.hi, color = "white" } } }
end

-- The "All stops" table block.
local function tableBlock(model)
    local rows = {}
    for _, r in ipairs(model.rows) do
        local s = r.stop
        local cell1 = { {
            { text = s.label .. (s.pin and (" (" .. s.pin .. ")") or ""), color = r.current and "gold" or "white" }
        } }
        if not s.pin then
            cell1[2] = { { text = "(no map pin yet)", color = "grey" } }
        end
        local cell5 = { {
            { text = fishText(r.shares, s, true), color = "white" }
        } }
        rows[#rows + 1] = {
            cells = {
                cell1,
                { { { text = s.from .. "-" .. s.to, color = "white" } } },
                { { { text = tostring(s.cast), color = "white" } } },
                zoneLevelCell(r),
                cell5
            }
        }
    end
    return {
        type = "table",
        columns = { "All stops", "Fishing", "Skill to cast", "Zone level", "Main fish" },
        widths = { 0.32, 0.12, 0.11, 0.17, 0.28 },
        rows = rows
    }
end

-- Render a plan model as an array of blocks.
function FishPlanView.Blocks(model)
    local blocks = {}

    if type(model) ~= "table" or model.status == nil or model.status == "no-character" then
        blocks[#blocks + 1] = messageBlock("Pick a character at the left to see a fish plan.")
        return blocks
    end

    if model.status == "not-horde" then
        blocks[#blocks + 1] = messageBlock("The fish plan covers Horde characters only. " .. (model.name or "This character") .. " is not Horde.")
        return blocks
    end

    if model.status == "no-fishing" then
        blocks[#blocks + 1] = messageBlock((model.name or "This character") .. " has no Fishing recorded. Learn Fishing, log in once, and the plan appears.")
        return blocks
    end

    -- status == "ok"
    blocks[#blocks + 1] = headerBlock(model)

    local hero = model.hero
    if hero.mode == "fish" then
        blocks[#blocks + 1] = fishHeroBlock(hero, model)
    elseif hero.mode == "learn" then
        blocks[#blocks + 1] = learnHeroBlock(hero)
    elseif hero.mode == "done" then
        blocks[#blocks + 1] = doneHeroBlock(model)
    else
        blocks[#blocks + 1] = noneHeroBlock(model)
    end

    if #model.cook > 0 then
        blocks[#blocks + 1] = headingBlock("Cooking along the way")
        for i, line in ipairs(model.cook) do
            blocks[#blocks + 1] = stepBlock(i, { { text = line, color = "white" } })
        end
    end

    blocks[#blocks + 1] = dividerBlock()
    blocks[#blocks + 1] = tableBlock(model)

    if hero.mode == "fish" then
        local rank = rankForMax(model.fishing.max)
        if rank and model.fishing.max < 300 then
            local text
            if rank.max == 225 then
                text = "Fishing stops at 225"
                if model.level and model.level < rank.level then
                    text = text .. " until level " .. rank.level
                end
                text = text .. ". Then " .. data().QUEST
            else
                text = "Fishing stops at " .. rank.max .. " until you learn " .. rank.learn ..
                    ": Fishing " .. rank.skill .. " and level " .. rank.level ..
                    (rank.from and (", " .. rank.from) or "") .. "."
            end
            blocks[#blocks + 1] = stepBlock("!", { { text = text, color = "white" } })
        end

        local skill = model.fishing.skill
        local text
        if skill < 225 then
            text = "Catches needed from 205 to 225: no Forever count yet. From 225 to 300 it is about 210 fish."
        elseif skill == 225 then
            text = "From 225 to 300 it is about 210 fish."
        end
        if text then
            blocks[#blocks + 1] = noteBlock({ { text = text, color = "grey" } })
        end
    end

    return blocks
end

return FishPlanView
