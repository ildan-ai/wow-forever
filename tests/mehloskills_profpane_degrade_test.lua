local ns = ...

-- The pane with the optional pieces gone: no bag addon, no market or
-- gear extension, damaged saved data, and all gone at once. Degraded
-- must mean smaller and plainer, never broken. Real modules load
-- beside the new one as in tests/mehloskills_profpane_test.lua, plus
-- ProfPaneView for the draw test; all reads are at call time.
local ns2 = {}
for _, file in ipairs({ "Stock.lua", "Knowers.lua", "RecipeMaterials.lua", "RecipePane.lua",
    "ProfFormat.lua", "ProfMaterials.lua", "ProfPane.lua", "ProfPaneView.lua" }) do
    local chunk = loadfile("MehloSkills/" .. file)
    assert(chunk, "cannot load MehloSkills/" .. file)
    chunk("MehloSkills", ns2)
end
assert(type(ns2.ProfPane) == "table", "ProfPane.lua did not define ns.ProfPane")
assert(type(ns2.ProfPane.Model) == "function", "ProfPane.lua did not define ProfPane.Model")
local Stock, Model = ns2.Stock, ns2.ProfPane.Model
local tests = {}

-- The same five character household fixture as the profpane test.
local NOW = 1000000
local OC = "Player-6925-0000000A"
local OD = "Player-6925-0000000B"
local GUID_C, GUID_D, GUID_E = "Player-6925-0000000C", "Player-6925-0000000D", "Player-6925-0000000E"
local GUIDS = { OC, OD, GUID_C, GUID_D, GUID_E }
local CHAR = {
    [OC] = { name = "Mehl", surname = "Oc", class = "WARRIOR" },
    [OD] = { name = "Mehl", surname = "Od", class = "PALADIN" },
    [GUID_C] = { name = "Mehl", surname = "On", class = "HUNTER" },
    [GUID_D] = { name = "Mehl", surname = "Os", class = "MAGE" },
    [GUID_E] = { name = "Mehl", surname = "Ot", class = "PRIEST" },
}

local skillsDB = { characters = {} }
for guid, spec in pairs(CHAR) do
    skillsDB.characters[guid] = { name = spec.name, surname = spec.surname, class = spec.class }
end

local NAMES = { [2841] = "Bronze Bar" }
local function item(itemID, count) return { itemID = itemID, count = count } end
local function recordFor(guid, spec)
    local record = { bankItems = {}, mailItems = {}, bankSeen = true,
        lastSeen = NOW - 3600, bankScannedAt = NOW - 7200 }
    if spec.bank then record.bankItems = spec.bank end   if spec.bags then record.bagItems = spec.bags end
    for key, value in pairs(CHAR[guid]) do record[key] = value end
    return record
end
-- Every optional addon answers something real, so Worth making has all three rows.
local function fullExt()
    return { steps = function() return { { out = 8050, from = 100, to = 150 } } end,
        buy = function() return { unit = 50, seen = NOW - 600 } end,
        sale = function() return { unit = 12345, seen = NOW - 600 } end,
        upgrade = function() return { slot = "Head",
            who = { { guid = OC, seen = NOW - 7200 } } } end }
end

-- The base recipe: a learned smithing item taking five Bronze Bars.
local function baseRecipe()
    return { name = "Bronze Mace", out = 8050, learned = true, diff = 3,
        r = { { id = 2841, qty = 5 } } }
end
-- The ctx under test, copied from the profpane test: real Stock index
-- and memo, stubbed api, per test overrides on top. An override of
-- false removes the key, so a test can say "absent".
local function ctxFor(overrides)
    overrides = overrides or {}
    local bagsDB = { characters = {} }
    local specs = {}
    for _, guid in ipairs(GUIDS) do specs[guid] = {} end
    for guid, extra in pairs(overrides.holdings or {}) do
        for key, value in pairs(extra) do specs[guid][key] = value end
    end
    for guid, spec in pairs(specs) do bagsDB.characters[guid] = recordFor(guid, spec) end
    local ctx = { recipe = baseRecipe(), professionName = "Blacksmithing",
        profession = { skill = 100, max = 300, skillAtScan = 100, recipes = {} },
        guid = OC, loggedGuid = OC, skillsDB = skillsDB, bagsDB = bagsDB, now = NOW,
        api = { ItemName = function(id) return NAMES[id] end,
            ItemIcon = function(id) return 133000 + id end },
        ext = {} }
    ctx.index = Stock.Build(bagsDB)
    ctx.memo = Stock.Memo(ctx.index, ctx.guid)
    for key, value in pairs(overrides) do
        -- No `x and v or nil` here: an override could be false.
        if key ~= "holdings" then
            if value == false then ctx[key] = nil else ctx[key] = value end
        end
    end
    return ctx
end

local function linesOfKind(out, kind)
    local found = {}
    for _, line in ipairs(out.lines) do if line.kind == kind then found[#found + 1] = line end end
    return found
end
-- True when a line of this kind says text on its left side.
local function has(out, kind, text)
    local texts = {}
    for _, line in ipairs(out.lines) do
        if line.kind == kind then texts[#texts + 1] = line.left end
    end
    return string.find(table.concat(texts, "\n"), text, 1, true) ~= nil
end
tests.only_bags_missing = function(_, assert_eq)
    local out = Model(ctxFor({ bagsDB = false, ext = fullExt() }))
    assert_eq(type(out), "table", "a ctx without bagsDB still builds a model")
    assert_eq(has(out, "heading", "Can make"), false, "no stock index, no can make section")
    assert_eq(has(out, "note", "Install Mehlo Bags"), true, "the install note is present")
    assert_eq(has(out, "heading", "Worth making?"), true, "the worth section survives")
    assert_eq(has(out, "row", "Leveling route") and has(out, "row", "Sells for")
        and has(out, "row", "upgrade for"), true, "the worth rows from ext survive")
end
tests.only_market_missing = function(_, assert_eq)
    local out = Model(ctxFor({
        holdings = { [OC] = { bags = { item(2841, 14) }, bank = { item(2841, 1) } } },
        ext = { upgrade = function()
            return { slot = "Head", who = { { guid = OC, seen = NOW - 7200 } } } end },
    }))
    assert_eq(type(out), "table", "a ctx without the market addon builds a model")
    assert_eq(has(out, "row", "upgrade for"), true, "the upgrade row survives")
    assert_eq(has(out, "row", "Leveling route") or has(out, "row", "Sells for")
        or has(out, "row", "Buy"), false, "no leveling, sale or buy row")
    -- Can make and materials read exactly as with a full ext: the
    -- pinned rights here are the ones the full ext model produces.
    local rows = linesOfKind(out, "row")
    assert_eq(rows[1].right == "2" and rows[2].right == "3", true,
        "the can make rows are unchanged")
    assert_eq(has(out, "material", "Bronze Bar"), true, "the material line is unchanged")
    assert_eq(#linesOfKind(out, "holder"), 1, "the holder block is unchanged")
end
tests.only_gear_missing = function(_, assert_eq)
    local ext = fullExt()
    ext.upgrade = nil
    local out = Model(ctxFor({ ext = ext }))
    assert_eq(type(out) == "table" and has(out, "row", "Leveling route")
        and has(out, "row", "Sells for"), true,
        "the model builds and the leveling and sale rows survive")
    assert_eq(has(out, "row", "upgrade for"), false, "no upgrade row without gear data")
end
tests.all_missing_together = function(_, assert_eq)
    local ctx = ctxFor({ bagsDB = false, ext = false,
        profession = { skill = 100, max = 300, recipes = {} } })
    -- An old saved record: only the fields the earliest scans wrote, no
    -- reagents and no saved skill, so nothing is known anywhere.
    ctx.recipe = { name = "Bronze Mace", learned = true, out = 8050 }
    local out = Model(ctx)
    assert_eq(type(out), "table", "the oldest record still builds a model")
    assert_eq(out.sub, "Learned", "a record without a saved diff reads as plain Learned")
    assert_eq(#out.lines == 1 and out.lines[1].kind == "note", true, "exactly one note line")
    assert_eq(out.lines[1].left, ns2.ProfFormat.Grey("Reagents not recorded yet."),
        "the note says the reagents were never recorded")
end
tests.all_ext_garbage = function(_, assert_eq)
    -- Every shape a damaged extension could answer, wrong field types
    -- included: none may produce a row and none may throw.
    local function nothing() end
    local garbage = { 3, "no", true, false, nothing, { unit = "x" },
        { slot = 5, who = "no" }, { slot = "Head", who = { { guid = 5, seen = "no" } } } }
    for i, answer in ipairs(garbage) do
        local ext = { steps = function() return answer end, buy = function() return answer end,
            sale = function() return answer end, upgrade = function() return answer end }
        local out = Model(ctxFor({ ext = ext }))
        assert_eq(type(out) == "table" and not has(out, "heading", "Worth making?"), true,
            "garbage answer " .. i .. ": a model, no worth section")
    end
end
tests.damaged_holdings = function(_, assert_eq)
    local bagsDB = { characters = {
        [OC] = recordFor(OC, { bags = { item(2841, 14) } }),
        [OD] = 7, [GUID_C] = "junk", [GUID_D] = {},
        [GUID_E] = { bagItems = { "junkstring", { itemID = "x", count = 5 },
            { itemID = 2841, count = -3 }, { itemID = 2841, count = math.huge } } },
    } }
    -- The index is rebuilt here because the damaged database replaces
    -- the fixture one only after ctxFor already built its index.
    local ctx = ctxFor({})
    ctx.bagsDB = bagsDB
    ctx.index = Stock.Build(bagsDB)
    ctx.memo = Stock.Memo(ctx.index, OC)
    local out = Model(ctx)
    assert_eq(type(out), "table", "a damaged bag database still builds a model")
    local rows = linesOfKind(out, "row")
    assert_eq(rows[1].left == "From your bags" and rows[1].right == "2", true,
        "junk entries add nothing: fourteen bars make two")
    assert_eq(has(out, "heading", "Materials for 1") and #linesOfKind(out, "holder") == 1,
        true, "the materials block survives with only the real holder listed")
end
tests.bound_copy_elsewhere = function(_, assert_eq)
    local out = Model(ctxFor({ holdings = {
        [OC] = { bags = { item(2841, 14) } },
        [OD] = { bags = { { itemID = 2841, count = 4, isBound = true } } },
    } }))
    assert_eq(type(out), "table", "bound copies elsewhere still build a model")
    assert_eq(has(out, "row", "With all characters") or has(out, "holder", "Od"), false,
        "nothing usable elsewhere: no all row, no holder line for that character")
end
tests.six_materials_five_characters = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.r = {}
    for i = 1, 6 do recipe.r[i] = { id = 2840 + i, qty = 1 } end
    local holdings = {}
    for c, guid in ipairs(GUIDS) do
        local bags = {}
        for i = 1, 6 do bags[i] = item(2840 + i, c * 10 + i) end
        holdings[guid] = { bags = bags }
    end
    local out = Model(ctxFor({ recipe = recipe, holdings = holdings }))
    assert_eq(type(out), "table", "a wide recipe on a full house builds a model")
    -- Walk the flat list: every material line is followed by five
    -- holder lines and a Total line, because all five hold it.
    for i, line in ipairs(out.lines) do
        if line.kind == "material" then
            for j = 1, 6 do
                assert_eq(out.lines[i + j].kind, "holder", "material " .. i .. " line " .. j)
            end
            assert_eq(out.lines[i + 6].left, "Total", "material " .. i .. " has a Total")
        end
        assert_eq(type(line.left), "string", "every line carries a string left side")
    end
    -- Now the draw: a tiny recording host, CreateFrame stubbed in _G
    -- for the test and restored after, so the pane scrolls through the
    -- fake client without the game.
    local savedCreate = _G.CreateFrame
    local function newFrame()
        local f = { points = {} }
        function f:SetText(text) f.text = text end
        function f:GetStringWidth() return 6 * #(f.text or "") end   function f:GetStringHeight() return 14 end
        function f:SetPoint(p, r, rp, x, y) f.points[#f.points + 1] = { p, r, rp, x, y } end
        function f:ClearAllPoints() f.points = {} end
        function f:SetHeight(h) f.height = h end   function f:SetWidth(w) f.width = w end
        function f:SetSize(w, h) f.width = w; f.height = h end
        function f:Show() end   function f:Hide() end   function f:SetScript() end
        function f:EnableMouse() end   function f:SetTexture() end   function f:SetJustifyH() end
        function f:SetWordWrap() end   function f:SetFontObject() end
        function f:CreateTexture() return newFrame() end   function f:CreateFontString() return newFrame() end
        return f
    end
    _G.CreateFrame = function() return newFrame() end
    local host = { child = newFrame(), state = {}, icon = newFrame(),
        name = newFrame(), sub = newFrame(), divider = newFrame() }
    -- Six materials times six lines each at one line height is the
    -- smallest a correct scroll can be; the pane never has a fixed
    -- height, it returns the content height it drew.
    local height = ns2.ProfPaneView.Draw(host, out, 240)
    _G.CreateFrame = savedCreate
    assert_eq(type(height), "number", "Draw returns a number height")
    assert(height > 6 * 6 * 16, "the drawn height exceeds six materials by six lines")
end
return tests
