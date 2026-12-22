local ns = ...

-- FishPlanLayout turns the blocks rendered by FishPlanView.Blocks into
-- positioned draw items. Every test here builds the same model (Mehl Oc,
-- level 20, Thunder Bluff, Fishing 139/225, Cooking 134/150), renders
-- blocks, and lays them out at a fixed width with a measure stub.

-- A fresh module and namespace per test so module state stays clean.
-- The loader loads FishPlanData, then FishPlanPrep, then FishPlanView,
-- then FishPlan, then FishPlanLayout.
local function loadLayout()
    local ns2 = {}
    for _, file in ipairs({
        "MehloSkills/FishPlanData.lua",
        "MehloSkills/FishPlanPrep.lua",
        "MehloSkills/FishPlanView.lua",
        "MehloSkills/FishPlan.lua",
        "MehloSkills/FishPlanLayout.lua",
    }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.FishPlanView) == "table", "FishPlanView.lua did not define ns.FishPlanView")
    assert(type(ns2.FishPlanLayout) == "table", "FishPlanLayout.lua did not define ns.FishPlanLayout")
    return ns2.FishPlan, ns2.FishPlanView, ns2.FishPlanLayout
end

-- One saved character record for a Horde Orc in Thunder Bluff at level
-- 20 with Fishing and Cooking set by the arguments.
local function ctxFor(fishing, fishingMax, cooking, cookingMax)
    return {
        guid = "Player-1",
        record = {
            name = "Mehl",
            surname = "Oc",
            class = "SHAMAN",
            level = 20,
            zone = "Thunder Bluff",
            faction = "Horde",
            professions = {
                Fishing = { skill = fishing, max = fishingMax },
                Cooking = {
                    skill = cooking,
                    max = cookingMax,
                    recipes = {
                        { name = "Longjaw", recipeID = 1, out = 4592, r = { { 6289, 1 } }, trivial = 130, learned = true },
                    },
                },
            },
        },
        counts = function(id) return ({ [6289] = 21, [6308] = 5, [6291] = 2 })[id] or 0 end,
        price = function(id) return ({ [6289] = 10 })[id] end,
    }
end

-- Deterministic text metric: six pixels per character.
local function measure(text, font)
    return 6 * #text
end

-- Blocks for the shared model at the given expand state.
local function blocksFor(expanded)
    local FishPlan, View = loadLayout()
    return View.Blocks(FishPlan.Build(ctxFor(139, 225, 134, 150)), expanded)
end

-- The first item matching the predicate, or nil.
local function findItem(items, pred)
    for _, it in ipairs(items) do
        if pred(it) then
            return it
        end
    end
    return nil
end

-- Items of one type matching a predicate.
local function collect(items, wantType, pred)
    local out = {}
    for _, it in ipairs(items) do
        if it.type == wantType and (pred == nil or pred(it)) then
            out[#out + 1] = it
        end
    end
    return out
end

local tests = {}

-- Layout: at width 1100 the header keeps everything on one line: the
-- skills sit on the first row and the hero box starts right below them.
function tests.HeaderWide(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(false)
    local r = Layout.Layout(blocks, 1100, measure)

    local skills = collect(r.items, "text", function(it) return it.role == "skills" end)
    assert(#skills > 0, "the header emits skills items")
    for _, it in ipairs(skills) do
        assert_eq(it.y, 5, "every skills item sits on the first header row")
    end
    assert_eq(skills[1].x, 902, "the first skills item is right-aligned")

    local hero = findItem(r.items, function(it) return it.type == "box" and it.role == "hero" end)
    assert(hero ~= nil, "the hero box exists")
    assert_eq(hero.x, 0, "the hero box starts at x 0")
    assert_eq(hero.y, 28, "the hero box starts below the single-line header")
    assert_eq(hero.w, 1100, "the hero box spans the full width")
    assert_eq(hero.thick, 2, "the hero box border is thick")
    assert_eq(hero.border, "gold", "the hero box border is gold")
end

-- Layout: at width 500 the header still fits on one line but the skills
-- group moves further left.
function tests.HeaderMinimum(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(false)
    local r = Layout.Layout(blocks, 500, measure)

    local skills = collect(r.items, "text", function(it) return it.role == "skills" end)
    assert(#skills > 0, "the header emits skills items")
    assert_eq(skills[1].x, 302, "the first skills item starts at x 302")
    assert_eq(skills[1].y, 5, "the skills stay on the first header row")

    local hero = findItem(r.items, function(it) return it.type == "box" and it.role == "hero" end)
    assert(hero ~= nil, "the hero box exists")
    assert_eq(hero.y, 28, "the hero box starts below the single-line header")
    assert_eq(hero.w, 500, "the hero box spans the full width")
end

-- Layout: at width 300 the right skills group wraps to a second row and
-- the hero box moves down with it.
function tests.HeaderNarrow(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(false)
    local r = Layout.Layout(blocks, 300, measure)

    local skills = collect(r.items, "text", function(it) return it.role == "skills" end)
    assert(#skills > 0, "the header emits skills items")
    assert_eq(skills[1].x, 0, "the wrapped skills group starts at x 0")
    assert_eq(skills[1].y, 21, "the wrapped skills group sits on the second row")

    local hero = findItem(r.items, function(it) return it.type == "box" and it.role == "hero" end)
    assert(hero ~= nil, "the hero box exists")
    assert_eq(hero.y, 44, "the hero box moves down below the two-row header")
end

-- Layout: inside the hero box the icon sits at the left padding and the
-- first text run clears it with the standard gap.
function tests.HeroOffsets(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(false)
    local r = Layout.Layout(blocks, 500, measure)

    local icon = findItem(r.items, function(it) return it.type == "icon" end)
    assert(icon ~= nil, "the hero has an icon item")
    assert_eq(icon.x, 9, "the hero icon uses the left padding")
    assert_eq(icon.y, 37, "the hero icon sits at the top padding below the header")
    assert_eq(icon.w, 32, "the hero icon is 32 wide")
    assert_eq(icon.h, 32, "the hero icon is 32 tall")

    local title = findItem(r.items, function(it)
        return it.type == "text" and it.text == "Fishing stop for Fishing 139: Sun Rock Retreat pond"
    end)
    assert(title ~= nil, "the hero title text exists")
    assert_eq(title.x, 51, "the hero text clears the icon with a gap")
    assert_eq(title.y, 38, "the hero text sits one pixel below the box top")

    local hero = findItem(r.items, function(it) return it.type == "box" and it.role == "hero" end)
    assert(hero ~= nil, "the hero box exists")
    assert(hero.h >= 50, "the hero box is at least 50 tall")
end

-- Layout: the footer note sits next to the link when there is room and
-- falls below it when there is not.
function tests.FooterPlacement(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(false)

    -- Wide: note on the same line as the link, right aligned.
    local rWide = Layout.Layout(blocks, 1100, measure)
    local linkWide = findItem(rWide.items, function(it) return it.type == "link" end)
    assert(linkWide ~= nil, "the footer has a link item")
    local noteWide = findItem(rWide.items, function(it) return it.role == "footnote" end)
    assert(noteWide ~= nil, "the footer has a footnote item")
    assert_eq(noteWide.y, linkWide.y + 2, "the wide footer note sits on the link line")
    assert_eq(noteWide.x, 1100 - 342, "the wide footer note is right aligned")

    -- Narrow: note flows below the link.
    local rNarrow = Layout.Layout(blocks, 500, measure)
    local linkNarrow = findItem(rNarrow.items, function(it) return it.type == "link" end)
    assert(linkNarrow ~= nil, "the footer has a link item")
    local notes = {}
    for _, it in ipairs(rNarrow.items) do
        if it.role == "footnote" then
            notes[#notes + 1] = it
        end
    end
    assert(#notes > 0, "the narrow footer still has footnotes")
    for _, note in ipairs(notes) do
        assert(note.y > linkNarrow.y + 15, "the narrow footer note drops below the link")
    end
end

-- Layout: no item escapes the given width in either view state.
function tests.NothingLeavesTheWidth(_, assert_eq)
    local _, _, Layout = loadLayout()
    for _, width in ipairs({ 500, 870, 1100 }) do
        for _, expanded in ipairs({ false, true }) do
            local blocks = blocksFor(expanded)
            local r = Layout.Layout(blocks, width, measure)
            for i, it in ipairs(r.items) do
                assert(it.x >= 0, "item " .. i .. " has x >= 0 at width " .. width .. " expanded " .. tostring(expanded))
                assert(it.y >= 0, "item " .. i .. " has y >= 0 at width " .. width .. " expanded " .. tostring(expanded))
                assert(it.x + it.w <= width + 0.01, "item " .. i .. " fits the width at " .. width .. " expanded " .. tostring(expanded))
                assert(it.y + it.h <= r.height, "item " .. i .. " fits the height at " .. width .. " expanded " .. tostring(expanded))
            end
        end
    end
end

-- Layout: no two text items overlap each other, and no plain text item
-- overlaps a chip box (chip text lives inside its chip box by design).
local function intersects(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w
        and a.y < b.y + b.h and b.y < a.y + a.h
end

function tests.NoTextOverlaps(_, assert_eq)
    local _, _, Layout = loadLayout()
    for _, width in ipairs({ 500, 870, 1100 }) do
        for _, expanded in ipairs({ false, true }) do
            local blocks = blocksFor(expanded)
            local r = Layout.Layout(blocks, width, measure)
            local texts = collect(r.items, "text")
            for i = 1, #texts do
                for j = i + 1, #texts do
                    assert(not intersects(texts[i], texts[j]),
                        "no text overlap at width " .. width .. " expanded " .. tostring(expanded))
                end
            end
            local chipBoxes = collect(r.items, "box", function(it) return it.role == "chip" end)
            for _, t in ipairs(texts) do
                if t.role ~= "chip" then
                    for _, box in ipairs(chipBoxes) do
                        assert(not intersects(t, box),
                            "no plain text over a chip box at width " .. width .. " expanded " .. tostring(expanded))
                    end
                end
            end
        end
    end
end

-- Layout: every chip text item lies fully inside some chip box.
function tests.ChipsHoldTheirText(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(true)
    local r = Layout.Layout(blocks, 500, measure)
    local chipTexts = collect(r.items, "text", function(it) return it.role == "chip" end)
    assert(#chipTexts > 0, "the expanded view emits chip text")
    local chipBoxes = collect(r.items, "box", function(it) return it.role == "chip" end)
    for _, t in ipairs(chipTexts) do
        local found = false
        for _, box in ipairs(chipBoxes) do
            if t.x >= box.x and t.y >= box.y
                and t.x + t.w <= box.x + box.w
                and t.y + t.h <= box.y + box.h then
                found = true
                break
            end
        end
        assert(found, "a chip text lies inside a chip box: " .. tostring(t.text))
    end
end

-- Layout: table cells land within their column bands and every column
-- carries items.
function tests.TableColumns(_, assert_eq)
    local _, _, Layout = loadLayout()
    local blocks = blocksFor(true)
    local r = Layout.Layout(blocks, 500, measure)

    local usable = 500 - 24
    local fractions = { 0.23, 0.14, 0.315, 0.315 }
    local colWidths = {}
    local colX = {}
    local sumPrev = 0
    for i = 1, 4 do
        colWidths[i] = math.floor(usable * fractions[i])
        colX[i] = sumPrev + (i - 1) * 8
        sumPrev = sumPrev + colWidths[i]
    end

    local seen = {}
    for _, it in ipairs(r.items) do
        if it.col then
            assert_eq(it.col, it.col, "col index is a number")
            assert(it.col >= 1 and it.col <= 4, "col index is in range")
            assert(it.x >= colX[it.col] - 0.01,
                "col " .. it.col .. " item starts no left of its band")
            assert(it.x + it.w <= colX[it.col] + colWidths[it.col] + 0.01,
                "col " .. it.col .. " item ends no right of its band")
            seen[it.col] = true
        end
    end
    for i = 1, 4 do
        assert(seen[i], "column " .. i .. " has items")
    end
end

-- Layout: the expanded view is taller than the collapsed one at width 500.
function tests.ScrollHeightGrows(_, assert_eq)
    local _, _, Layout = loadLayout()
    local collapsed = Layout.Layout(blocksFor(false), 500, measure)
    local expanded = Layout.Layout(blocksFor(true), 500, measure)
    assert(expanded.height > collapsed.height,
        "the expanded layout is taller than the collapsed one")
end

return tests