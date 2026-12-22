local _, ns = ...

local FishPlanLayout = {}
ns.FishPlanLayout = FishPlanLayout

-- Constants
local LINE = 16
local CHIP_H = 14
local SMALL_LINE = 12
local GAP = 6
local PARA_GAP = 1

local measure  -- set by Layout for this pass

-- Wrap text into lines fitting maxWidth
local function wrap(text, font, maxWidth)
    if not text or text == "" then return {""} end
    local words = {}
    for word in text:gmatch("%S+") do
        words[#words + 1] = word
    end
    
    local lines = {}
    local currentLine = ""
    
    for _, word in ipairs(words) do
        if currentLine == "" then
            currentLine = word
        else
            local testLine = currentLine .. " " .. word
            if measure(testLine, font) <= maxWidth then
                currentLine = testLine
            else
                lines[#lines + 1] = currentLine
                currentLine = word
            end
        end
    end
    
    if currentLine ~= "" then
        lines[#lines + 1] = currentLine
    end
    
    if #lines == 0 then
        lines[#lines + 1] = ""
    end
    
    return lines
end

local function words(text)
    local out = {}
    for word in tostring(text):gmatch("%S+") do out[#out + 1] = word end
    return out
end

local function emitChip(items, kind, x, y, w, h, lines)
    items[#items + 1] = { type = "box", role = "chip", border = kind, thick = 1, x = x, y = y, w = w, h = h }
    for i, text in ipairs(lines) do
        local tw = (#lines == 1) and (w - 8) or measure(text, "small")
        items[#items + 1] = { type = "text", role = "chip", font = "small", color = kind, text = text,
            x = x + 4, y = y + 1 + (i - 1) * SMALL_LINE, w = tw, h = SMALL_LINE }
    end
end

local function flow(items, runs, x0, y0, width)
    if not runs or #runs == 0 then return 0 end
    local space = measure(" ", "highlight")
    local curx, line = 0, 0
    for _, run in ipairs(runs) do
        if run.tag then
            local cw = measure(run.tag, "small") + 8
            local start = (curx == 0) and 0 or (curx + space)
            if cw <= width then
                if start + cw > width then line, start = line + 1, 0 end
                emitChip(items, run.kind, x0 + start, y0 + line * LINE + 1, cw, CHIP_H, { run.tag })
                curx = start + cw
            else
                if curx > 0 then line, curx = line + 1, 0 end
                local lines = wrap(run.tag, "small", width - 8)
                local h = #lines * SMALL_LINE + 2
                emitChip(items, run.kind, x0, y0 + line * LINE + 1, width, h, lines)
                line = line + math.ceil(h / LINE)
            end
        else
            local segment, start = nil, 0
            local function flush()
                if segment then
                    local w = measure(segment, "highlight")
                    items[#items + 1] = { type = "text", font = "highlight", color = run.color, class = run.class,
                        role = run.role, text = segment, x = x0 + start, y = y0 + line * LINE + 1, w = w, h = LINE - 1 }
                    curx = start + w
                    segment = nil
                end
            end
            for _, word in ipairs(words(run.text)) do
                if segment then
                    local candidate = segment .. " " .. word
                    if start + measure(candidate, "highlight") <= width then
                        segment = candidate
                    else
                        flush()
                        line, curx = line + 1, 0
                        segment, start = word, 0
                    end
                else
                    start = (curx == 0) and 0 or (curx + space)
                    if curx > 0 and start + measure(word, "highlight") > width then
                        line, curx, start = line + 1, 0, 0
                    end
                    segment = word
                end
            end
            flush()
        end
    end
    local used = line + ((curx > 0) and 1 or 0)
    return math.max(used, 1) * LINE
end

local function paras(items, list, x0, y0, width)
    local total = 0
    for i, para in ipairs(list or {}) do
        if i > 1 then total = total + PARA_GAP end
        total = total + flow(items, para, x0, y0 + total, width)
    end
    return total
end

-- Main layout function
function FishPlanLayout.Layout(blocks, width, measureFn)
    measure = measureFn
    
    local items = {}
    local y = 4
    
    for _, block in ipairs(blocks) do
        if block.type == "message" or block.type == "note" then
            local h = flow(items, block.runs, 0, y, width)
            y = y + h + GAP
            
        elseif block.type == "heading" then
            local h = flow(items, { { text = block.text, color = "gold" } }, 0, y, width)
            y = y + h + GAP
            
        elseif block.type == "header" then
            -- Left side runs
            local leftRuns = {}
            
            if block.name then
                table.insert(leftRuns, {
                    text = block.name,
                    color = "class",
                    class = block.class,
                    role = "who"
                })
            end
            
            if block.level then
                table.insert(leftRuns, {
                    text = string.format(" (%d)", block.level),
                    color = "grey"
                })
            end
            
            if block.zone then
                table.insert(leftRuns, {
                    text = " in " .. block.zone,
                    color = "grey"
                })
            end
            
            -- Right side segments
            local rightSegments = {}
            local rightWidth = 0
            
            -- Fishing part
            if block.fishing then
                table.insert(rightSegments, {text = "Fishing ", color = "white"})
                table.insert(rightSegments, {text = tostring(block.fishing.skill or ""), color = "gold"})
                table.insert(rightSegments, {text = "/" .. tostring(block.fishing.max or ""), color = "grey"})
            end
            
            -- Cooking part
            if block.cooking then
                table.insert(rightSegments, {text = "   Cooking ", color = "white"})
                table.insert(rightSegments, {text = tostring(block.cooking.skill or ""), color = "gold"})
                table.insert(rightSegments, {text = "/" .. tostring(block.cooking.max or ""), color = "grey"})
            elseif block.fishing then
                -- If no cooking but has fishing, show cooking as unknown
                table.insert(rightSegments, {text = "   Cooking ", color = "white"})
                table.insert(rightSegments, {text = "unknown", color = "grey"})
            end
            
            -- Calculate widths
            for i, seg in ipairs(rightSegments) do
                rightWidth = rightWidth + measure(seg.text, "highlight")
            end
            
            -- Flow left content
            local leftStart = #items + 1
            local leftHeight = flow(items, leftRuns, 0, y, width)
            
            -- Determine position for right group
            local leftEnd = 0
            for idx = leftStart, #items do
                local item = items[idx]
                if item.y < y + LINE then
                    leftEnd = math.max(leftEnd, item.x + item.w)
                end
            end
            
            local rightStartX
            local offset
            local blockHeight
            
            if (leftHeight <= LINE and leftEnd + 12 + rightWidth <= width) then
                rightStartX = width - rightWidth
                offset = 0
                blockHeight = leftHeight + 2
            else
                rightStartX = 0
                offset = leftHeight
                blockHeight = leftHeight + LINE + 2
            end
            
            -- Place right segments sequentially
            local curRightX = rightStartX
            for _, seg in ipairs(rightSegments) do
                local segW = measure(seg.text, "highlight")
                items[#items + 1] = {
                    type = "text",
                    font = "highlight",
                    color = seg.color,
                    role = "skills",
                    text = seg.text,
                    x = curRightX,
                    y = y + offset + 1,
                    w = segW,
                    h = LINE - 1
                }
                curRightX = curRightX + segW
            end
            
            y = y + blockHeight + GAP
            
        elseif block.type == "hero" then
            local PAD = 9
            local ICON = 32
            
            -- Add box first with h = 0
            local borderStyle = block.gold and "gold" or "plain"
            local thickness = block.gold and 2 or 1
            
            local box = {
                type = "box",
                role = "hero",
                border = borderStyle,
                fill = "hero",
                thick = thickness,
                x = 0,
                y = y,
                w = width,
                h = 0
            }
            
            items[#items + 1] = box
            
            -- Icon item
            items[#items + 1] = {
                type = "icon",
                texture = block.icon,
                x = PAD,
                y = y + PAD,
                w = ICON,
                h = ICON
            }
            
            -- Flow paras at specified position
            local h = paras(items, block.paras, PAD + ICON + 10, y + PAD, width - (PAD + ICON + 10) - PAD)
            box.h = math.max(h, ICON) + 2 * PAD
            y = y + box.h + GAP
            
        elseif block.type == "step" then
            local n = block.n
            local circleSize = 18
            local numberText = tostring(n)
            local numberWidth = measure(numberText, "small")
            
            -- Circle item
            items[#items + 1] = {
                type = "circle",
                x = 0,
                y = y,
                w = circleSize,
                h = circleSize
            }
            
            -- Number text item
            local numX = (circleSize - numberWidth) / 2
            items[#items + 1] = {
                type = "text",
                role = "number",
                font = "small",
                color = "gold",
                text = numberText,
                x = numX,
                y = y + 3,
                w = numberWidth,
                h = SMALL_LINE
            }
            
            -- Flow content at offset position
            local contentHeight = flow(items, block.runs or {}, 26, y, width - 26)
            
            local stepHeight = math.max(contentHeight, circleSize) + 2
            
            y = y + stepHeight + GAP
            
        elseif block.type == "divider" then
            items[#items + 1] = {
                type = "rule",
                shade = "sep",
                x = 0,
                y = y,
                w = width,
                h = 1
            }
            
            y = y + 1 + GAP
            
        elseif block.type == "footer" then
            local linkText = block.link
            local noteText = block.note
            
            -- Link item
            local linkW = measure(linkText, "highlight")
            items[#items + 1] = {
                type = "link",
                text = linkText,
                x = 0,
                y = y,
                w = linkW,
                h = LINE
            }
            
            -- Check if we can fit note on same line
            local N = measure(noteText, "small")
            
            if linkW + 12 + N <= width then
                -- Place footnote on same line
                items[#items + 1] = {
                    type = "text",
                    role = "footnote",
                    font = "small",
                    color = "grey",
                    text = noteText,
                    x = width - N,
                    y = y + 2,
                    w = N,
                    h = SMALL_LINE
                }
                
                y = y + LINE + GAP
            else
                -- Flow note below link
                local first = #items + 1
                local h = flow(items, { { text = noteText, color = "grey" } }, 0, y + LINE, width)
                for i = first, #items do
                    items[i].role = "footnote"
                end
                y = y + LINE + h + GAP
            end
            
        elseif block.type == "table" then
            local GAPX = 8
            local fractions = {0.23, 0.14, 0.315, 0.315}
            
            local usable = width - 3 * GAPX
            local colWidths = {}
            local colX = {}
            local sumPrev = 0
            
            for i = 1, 4 do
                colWidths[i] = math.floor(usable * fractions[i])
                colX[i] = sumPrev + (i - 1) * GAPX
                sumPrev = sumPrev + colWidths[i]
            end
            
            -- Header row
            local headerHeight = LINE
            
            for i = 1, 4 do
                local first = #items + 1
                local h = flow(items, {{text = block.columns[i], color = "gold"}}, colX[i], y, colWidths[i])
                for k = first, #items do
                    items[k].col = i
                end
                headerHeight = math.max(headerHeight, h)
            end
            
            -- Separator rule after header
            items[#items + 1] = {
                type = "rule",
                shade = "sep",
                x = 0,
                y = y + headerHeight + 2,
                w = width,
                h = 1
            }
            
            y = y + headerHeight + 2 + 1 + 6
            
            -- Data rows
            for _, row in ipairs(block.rows or {}) do
                local rowHeight = LINE
                
                -- Process each cell
                for i = 1, 4 do
                    local first = #items + 1
                    local h = paras(items, (row.cells or {})[i], colX[i], y, colWidths[i])
                    for k = first, #items do
                        items[k].col = i
                    end
                    rowHeight = math.max(rowHeight, h)
                end
                
                -- Row separator
                items[#items + 1] = {
                    type = "rule",
                    shade = "row",
                    x = 0,
                    y = y + rowHeight + 2,
                    w = width,
                    h = 1
                }
                
                y = y + rowHeight + 2 + 1 + 6
            end
        end
    end
    
    local height = y - GAP + 4
    
    return {
        items = items,
        height = height,
        width = width
    }
end

return FishPlanLayout