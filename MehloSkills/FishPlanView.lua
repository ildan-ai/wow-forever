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

-- Return a fish display name without the leading "Raw ".
local function plain(fishKey)
    return (data().FISH[fishKey].name:gsub("^Raw ", ""))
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

-- Create a footer block with the given link.
local function footerBlock(link)
    return {
        type = "footer",
        link = link,
        note = "Plan stop line on the Fishing bar reads from the same row"
    }
end

-- Create a table block with the given columns and rows.
local function tableBlock(columns, rows)
    return {
        type = "table",
        columns = columns,
        rows = rows
    }
end

-- Build the note block for the shares disclaimer in the expanded view.
local function buildSharesNoteBlock()
    local D = data()
    local runs = {
        { text = "Shares are community Classic drop data for the whole zone, not Forever. Once the catch log holds " .. D.MIN_SAMPLE .. " catches in a zone, your own share replaces the Classic one (tagged your data). The log keys by zone only.", color = "grey" }
    }
    return noteBlock(runs)
end

-- Build the note block for the cost estimate or the fallback in the expanded view.
local function buildExpandedNoteBlock(model)
    local more = model.more
    if type(more) ~= "table" then
        return nil
    end
    
    local D = data()
    local runs = {}
    
    if more.cost then
        local cost = more.cost
        local fishName = D.FISH[cost.fish].name
        local t = "Cooking " .. cost.from .. " to " .. cost.to .. " is about " .. cost.crafts .. " " .. fishName
        
        if type(cost.unit) == "number" then
            t = t .. " at " .. (FishPlanView.MoneyText(cost.unit) or "under 1c") .. " = " .. (FishPlanView.MoneyText(cost.total) or "under 1c")
        else
            t = t .. ", no price known"
        end
        
        t = t .. " (estimate at " .. D.RATE .. " crafts per point). Fishing is for Fishing skill; Cooking rides along. Other cooks are not planned in this version."
        
        runs[1] = { text = t, color = "grey" }
    else
        runs[1] = { text = "Other cooks are not planned in this version.", color = "grey" }
    end
    
    return noteBlock(runs)
end

-- Build the hero block for the stop mode.
local function buildHeroStopBlock(h, fishing, model)
    local stop = h.stop
    local paras = {}
    local D = data()
    
    -- a) Fishing stop title
    paras[1] = {
        { text = "Fishing stop for Fishing " .. fishing.skill .. ": " .. stop.name, color = "gold" }
    }
    
    -- b) Stand at
    if h.spot then
        paras[2] = {
            { text = "Stand at: " .. h.spot, color = "white" },
            { tag = "spot unknown", kind = "unknown" },
            { tag = "guide: " .. stop.zone .. " " .. stop.from .. "-" .. stop.to, kind = "guide" }
        }
    else
        paras[2] = {
            { text = "Stand at: no source names the spot", color = "white" },
            { tag = "unknown", kind = "unknown" },
            { tag = "guide: " .. stop.zone .. " " .. stop.from .. "-" .. stop.to, kind = "guide" }
        }
    end
    
    -- c) Done when
    if h.catches then
        paras[3] = {
            { text = "Done when: Fishing " .. h.doneAt .. " (" .. h.points .. " more points, about " .. h.catches .. " catches)", color = "white" },
            { tag = "estimate from guide counts", kind = "guide" }
        }
    else
        paras[3] = {
            { text = "Done when: Fishing " .. h.doneAt .. " (" .. h.points .. " more points)", color = "white" },
            { tag = "catches per point unknown", kind = "unknown" }
        }
    end
    
    -- d) Refusal message
    paras[4] = {
        { text = "If a cast is refused (skill too low or no fish): the stop is wrong. Try the next row in More and the catch log will note it.", color = "white" }
    }
    
    -- e) Level fit
    if h.levelsChar == nil then
        paras[5] = {
            { text = stop.zone .. " level:", color = "grey" },
            { tag = "unknown", kind = "unknown" }
        }
    else
        local rangeWord = h.levelsChar and "inside" or "outside"
        paras[5] = {
            { text = stop.zone .. " is level " .. stop.zoneLevel .. "; " .. model.name .. " is level " .. model.level .. ", " .. rangeWord .. " that range.", color = "grey" },
            { tag = "Classic ref", kind = "ref" }
        }
    end
    
    -- f) Bring
    if stop.needs then
        paras[6] = {
            { text = "Bring: " .. stop.needs .. ".", color = "white" },
            { tag = "Forever guide", kind = "guide" }
        }
    end
    
    -- g) Cooking points here
    if stop.shares == nil then
        paras[#paras + 1] = {
            { text = "Cooking points here:", color = "grey" },
            { tag = "unknown", kind = "unknown" }
        }
    elseif #h.cookFish > 0 then
        local names = {}
        for _, fishKey in ipairs(h.cookFish) do
            names[#names + 1] = plain(fishKey)
        end
        paras[#paras + 1] = {
            { text = "Cooking points here: " .. table.concat(names, ", ") .. ".", color = "white" },
            { tag = "Classic ref", kind = "ref" }
        }
    elseif model.cooking then
        paras[#paras + 1] = {
            { text = "Cooking points here: none from this stop's fish at Cooking " .. model.cooking.skill .. ".", color = "grey" }
        }
    else
        paras[#paras + 1] = {
            { text = "Cooking points here: no Cooking recorded.", color = "grey" }
        }
    end
    
    -- h) Verified status
    if h.verified then
        paras[#paras + 1] = {
            { text = "Verified by your catch log.", color = "white" },
            { tag = "your data", kind = "yours" }
        }
    else
        paras[#paras + 1] = {
            { text = "Not verified by a catch here yet.", color = "grey" }
        }
    end
    
    -- Gold is true only when mode is fish and the stop covers the skill
    local gold = (h.mode == "fish" and h.stop ~= nil and 
                  stop.from <= fishing.skill and fishing.skill < stop.to)
    
    return heroBlock(gold, paras)
end

-- Build the hero block for the learn mode with rank.
local function buildHeroLearnRankBlock(h, fishing)
    local paras = {}
    
    paras[1] = {
        { text = "Fishing is at its cap of " .. fishing.max .. ": learn " .. h.rank.learn .. ".", color = "gold" }
    }
    
    paras[2] = {
        { text = "Needs: " .. h.rank.needs .. ".", color = "white" },
        { tag = "Forever guide", kind = "guide" }
    }
    
    return heroBlock(false, paras)
end

-- Build the hero block for the learn mode without rank.
local function buildHeroLearnNoRankBlock(h, fishing)
    local paras = {}
    
    paras[1] = {
        { text = "Fishing is at its cap of " .. fishing.max .. ": the next rank is", color = "gold" },
        { tag = "unknown", kind = "unknown" }
    }
    
    return heroBlock(false, paras)
end

-- Build the hero block when no stop covers the skill.
local function buildHeroNoStopBlock(fishing)
    local paras = {}
    
    paras[1] = {
        { text = "No guide stop covers Fishing " .. fishing.skill .. ":", color = "gold" },
        { tag = "unknown", kind = "unknown" }
    }
    
    return heroBlock(false, paras)
end

-- Build the table block for the expanded view.
local function buildTableBlock(model, prepStepCount)
    local more = model.more
    if type(more) ~= "table" then
        return nil
    end
    
    local D = data()
    local rows = {}
    local columns = {
        "Stop",
        "Zone level",
        "What drops",
        "Status for " .. model.name .. " (Fishing " .. model.fishing.skill .. ")"
    }
    
    if type(more.stops) == "table" then
        for _, rowData in ipairs(more.stops) do
            local cells = {}
            
            -- Find the stop data from FishPlanData.STOPS
            local stopData = nil
            for _, stop in ipairs(D.STOPS) do
                if stop.id == rowData.id then
                    stopData = stop
                    break
                end
            end
            
            -- Cell 1: Stop name
            local cell1 = {}
            cell1[1] = { { text = rowData.name, color = "gold" } }
            if rowData.status == "candidate, not verified" then
                cell1[#cell1 + 1] = { { text = "candidate, not verified", color = "gold" } }
            end
            if stopData and stopData.from and stopData.to then
                cell1[#cell1 + 1] = { { tag = "guide: " .. stopData.from .. "-" .. stopData.to, kind = "guide" } }
            end
            if rowData.candidate then
                cell1[#cell1 + 1] = { { tag = "skill to fish unknown", kind = "unknown" } }
            end
            cells[1] = cell1
            
            -- Cell 2: Zone level
            local cell2 = {}
            if rowData.zoneLevel then
                cell2[1] = { 
                    { text = rowData.zoneLevel, color = "white" },
                    { tag = "Classic ref", kind = "ref" }
                }
            else
                cell2[1] = { { tag = "unknown", kind = "unknown" } }
            end
            cells[2] = cell2
            
            -- Cell 3: What drops
            local cell3 = {}
            if type(rowData.shares) == "table" and #rowData.shares > 0 then
                local parts = {}
                for _, entry in ipairs(rowData.shares) do
                    parts[#parts + 1] = plain(entry.fish) .. " " .. string.format("%.1f", entry.pct) .. "%"
                end
                local tagRun
                if rowData.sharesTag == D.TAGS.yours then
                    tagRun = { tag = "your data", kind = "yours" }
                else
                    tagRun = { tag = "Classic ref", kind = "ref" }
                end
                cell3[1] = { { text = table.concat(parts, ", "), color = "white" }, tagRun }
            else
                cell3[1] = { { tag = "unknown", kind = "unknown" } }
            end
            if rowData.candidate then
                cell3[#cell3 + 1] = { { tag = "Albacore drop in Forever unknown", kind = "unknown" } }
            end
            cells[3] = cell3
            
            -- Cell 4: Status
            local cell4 = {}
            local statusIdx = 1
            if rowData.status == "verified by your catches" then
                cell4[1] = {
                    { text = "Verified by your catches.", color = "white" },
                    { tag = "your data", kind = "yours" }
                }
                statusIdx = 2
            elseif rowData.status == "candidate, not verified" then
                cell4[1] = { { text = "No catches logged here yet.", color = "white" } }
                statusIdx = 2
            elseif rowData.status == "alternate stop" then
                cell4[1] = { { text = "Alternate stop.", color = "white" } }
                statusIdx = 2
            elseif rowData.status == "guide stop" then
                cell4[1] = { { text = "Guide stop.", color = "white" } }
                statusIdx = 2
            end
            
            -- Guide band status
            if stopData and stopData.from and stopData.to then
                local bandText
                if stopData.from <= model.fishing.skill and model.fishing.skill < stopData.to then
                    bandText = "Guide band includes " .. model.fishing.skill .. "."
                elseif model.fishing.skill < stopData.from then
                    bandText = "Guide band starts at Fishing " .. stopData.from .. "."
                else
                    bandText = "Guide band ends at Fishing " .. stopData.to .. "."
                end
                cell4[statusIdx] = { { text = bandText, color = "white" } }
                statusIdx = statusIdx + 1
            end
            
            -- Needs
            if rowData.needs then
                cell4[statusIdx] = { { text = "Bring: " .. rowData.needs .. ".", color = "white" } }
            end
            
            cells[4] = cell4
            
            rows[#rows + 1] = { cells = cells }
        end
    end
    
    return tableBlock(columns, rows)
end

-- Render a plan model as an array of blocks.
function FishPlanView.Blocks(model, expanded)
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

    -- Build hero block
    local hero = model.hero
    if hero.mode == "learn" then
        if hero.rank then
            blocks[#blocks + 1] = buildHeroLearnRankBlock(hero, model.fishing)
        else
            blocks[#blocks + 1] = buildHeroLearnNoRankBlock(hero, model.fishing)
        end
    elseif hero.stop == nil then
        blocks[#blocks + 1] = buildHeroNoStopBlock(model.fishing)
    else
        blocks[#blocks + 1] = buildHeroStopBlock(hero, model.fishing, model)
    end

    -- Build prep section
    local prepStepCount = 0
    if type(model.prep) == "table" then
        blocks[#blocks + 1] = headingBlock("Cooking prep (uses fish already in the bags; estimates)")

        if type(model.prep.rich) == "table" then
            for _, rich in ipairs(model.prep.rich) do
                local runs = { { text = rich.text, color = "white" } }
                if type(rich.tags) == "table" then
                    for _, tag in ipairs(rich.tags) do
                        runs[#runs + 1] = { tag = tag.text, kind = tag.kind }
                    end
                end
                blocks[#blocks + 1] = stepBlock(prepStepCount + 1, runs)
                prepStepCount = prepStepCount + 1
            end
        end

        if model.prep.whereCooks then
            local noteText = model.prep.whereCooks
            -- Remove trailing ": unknown" if present
            noteText = noteText:gsub(": unknown$", "")
            noteText = noteText .. ":"
            blocks[#blocks + 1] = noteBlock({
                { text = noteText, color = "grey" },
                { tag = "unknown", kind = "unknown" }
            })
        end
    end

    blocks[#blocks + 1] = dividerBlock()

    -- Footer
    local more = model.more
    local moreCount = 0
    if type(more) == "table" and type(more.after) == "table" then
        moreCount = #more.after
    end

    local linkText
    if expanded then
        linkText = "Hide more"
    else
        linkText = "More: Barrens candidate, other stops, after " .. model.fishing.max .. " (" .. moreCount .. ")"
    end

    blocks[#blocks + 1] = footerBlock(linkText)

    -- Expanded view additions
    if expanded and type(more) == "table" then
        -- Table block
        local tableB = buildTableBlock(model, prepStepCount)
        if tableB then
            blocks[#blocks + 1] = tableB
        end

        blocks[#blocks + 1] = buildSharesNoteBlock()

        local hasAfterSection = type(more.afterRich) == "table" and #more.afterRich > 0

        if hasAfterSection then
            blocks[#blocks + 1] = dividerBlock()

            blocks[#blocks + 1] = headingBlock("After " .. model.fishing.max)

            for i, rich in ipairs(more.afterRich) do
                local runs = { { text = rich.text, color = "white" } }
                if type(rich.tags) == "table" then
                    for _, tag in ipairs(rich.tags) do
                        runs[#runs + 1] = { tag = tag.text, kind = tag.kind }
                    end
                end
                blocks[#blocks + 1] = stepBlock(prepStepCount + i, runs)
            end

            blocks[#blocks + 1] = dividerBlock()
        end

        -- Cost note
        local noteB = buildExpandedNoteBlock(model)
        if noteB then
            blocks[#blocks + 1] = noteB
        end
    end

    return blocks
end

return FishPlanView