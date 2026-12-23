-- FishPlanView renders a FishPlan model as display blocks; these tests load it plus its data/model modules.
local ns2 = {}
for _, file in ipairs({
    "MehloSkills/FishPlanData.lua",
    "MehloSkills/FishPlanPrep.lua",
    "MehloSkills/FishPlanView.lua",
    "MehloSkills/FishPlan.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloSkills", ns2)
end
local Build, Blocks = ns2.FishPlan.Build, ns2.FishPlanView.Blocks
assert(type(Build) == "function" and type(Blocks) == "function", "missing modules")
-- A Horde Orc record in Orgrimmar: Fishing at the given skill/cap, Cooking at 134/150.
local function ctxFor(fishing, fishingMax, level)
    return { record = {
        name = "Mehl", surname = "Oc", class = "SHAMAN", faction = "Horde",
        level = level, zone = "Orgrimmar",
        professions = {
            Fishing = { skill = fishing, max = fishingMax },
            Cooking = { skill = 134, max = 150, recipes = {} },
        },
    } }
end
-- Concatenate every string under keys "text" and "tag", recursively.
local function allText(blocks)
    local out = {}
    local function walk(v)
        if type(v) ~= "table" then return end
        for k, item in pairs(v) do
            if (k == "text" or k == "tag") and type(item) == "string" then
                out[#out + 1] = item
            end
            walk(item)
        end
    end
    walk(blocks)
    return table.concat(out, " ")
end
-- The table row whose first cell's first run text starts with prefix.
local function findRow(blocks, prefix)
    for _, block in ipairs(blocks) do
        if block.type == "table" then
            for _, row in ipairs(block.rows) do
                local cell = row.cells[1][1][1]
                if cell.text and cell.text:sub(1, #prefix) == prefix then return row end
            end
        end
    end
end
local tests = {}
function tests.ModelName(_, assert_eq)
    local model = Build(ctxFor(34, 75, 20))
    assert_eq(model.name, "Mehl Oc", "the name joins name and surname")
    assert_eq(model.class, "SHAMAN", "the class is copied from the record")
    local noSurname = ctxFor(34, 75, 20)
    noSurname.record.surname = nil
    assert_eq(Build(noSurname).name, "Mehl", "a nil surname leaves the bare name")
    local emptySurname = ctxFor(34, 75, 20); emptySurname.record.surname = ""
    assert_eq(Build(emptySurname).name, "Mehl", "an empty surname leaves the bare name")
end
function tests.ModelClassOnStatuses(_, assert_eq)
    local alliance = ctxFor(34, 75, 20)
    alliance.record.faction = "Alliance"
    assert_eq(Build(alliance).status, "not-horde", "an Alliance record is not-horde")
    assert_eq(Build(alliance).name, "Mehl Oc", "the not-horde model keeps the name")
    local noFish = ctxFor(34, 75, 20); noFish.record.professions.Fishing = nil
    local m2 = Build(noFish)
    assert_eq(m2.status, "no-fishing", "a record without Fishing is no-fishing")
    assert_eq(m2.name, "Mehl Oc", "the no-fishing model keeps the name")
end
function tests.MessageBlocks(_, assert_eq)
    local none = Blocks(nil)
    assert_eq(#none, 1, "Blocks(nil) is one message block")
    assert_eq(none[1].runs[1].text,
        "Pick a character at the left to see a fish plan.", "the no-character message")
    local alliance = ctxFor(34, 75, 20); alliance.record.faction = "Alliance"
    assert_eq(Blocks(Build(alliance))[1].runs[1].text,
        "The fish plan covers Horde characters only. Mehl Oc is not Horde.",
        "the not-horde message names the character")
end
function tests.SweepNeverRaisesOrSaysUnknown(_, assert_eq)
    local first = nil
    for _, max in ipairs({ 75, 150, 225, 300 }) do for skill = 0, max do
      for _, level in ipairs({ 1, 20, 40 }) do
        local ok, blocks = pcall(function() return Blocks(Build(ctxFor(skill, max, level))) end)
        local text = ok and type(blocks) == "table" and allText(blocks) or nil
        if not text then
            first = string.format("pcall failed at %d/%d/%d", skill, max, level)
        elseif text:lower():find("unknown", 1, true) then
            first = string.format("unknown at %d/%d/%d", skill, max, level)
        elseif text:find("Classic", 1, true) then
            first = string.format("Classic at %d/%d/%d", skill, max, level)
        end
        if first then break end
      end
      if first then break end
    end
    if first then break end end
    assert_eq(first, nil, "no sweep combination failed")
end
function tests.CappedHeroNotGold(_, assert_eq)
    local capped75 = Blocks(Build(ctxFor(75, 75, 20)))
    assert_eq(capped75[2].type, "hero", "the second block is the hero")
    assert_eq(capped75[2].gold, false, "a learn-mode hero is not gold")
    assert_eq(capped75[2].paras[1][1].text,
        "Fishing is at its cap of 75: learn Journeyman Fishing.", "cap 75 learn para")
    assert_eq(Blocks(Build(ctxFor(225, 225, 40)))[2].paras[1][1].text,
        "Fishing is at 225: learn Artisan Fishing.", "cap 225 learn para")
    assert_eq(Blocks(Build(ctxFor(300, 300, 40)))[2].paras[1][1].text,
        "Fishing is at its cap of 300.", "cap 300 done para")
end
function tests.OwnShareInTable(_, assert_eq)
    local ctx = ctxFor(145, 225, 20)
    ctx.catches = { ["Stonetalon Mountains"] = { [6289] = { count = 57 }, [6308] = { count = 110 } } }
    local blocks = Blocks(Build(ctx))
    local row = findRow(blocks, "Sun Rock")
    assert_eq(row ~= nil, true, "a Sun Rock row is in the table")
    local cell5 = row.cells[5]
    assert_eq(cell5[1][1].text, "Catfish 66%, Longjaw 34%",
        "the row's main fish uses the own catch shares")
    assert_eq(cell5[2].tag, "your 167 catches", "the row's tag names the own catch total")
    local hero = blocks[2]
    assert_eq(hero.paras[3][1].text, "You catch: Bristle Whisker Catfish 66%, Longjaw Mud Snapper 34%.",
        "the hero third para lists the own shares")
    assert_eq(hero.paras[3][2].tag, "your 167 catches", "the hero third para tag names the total")
end
return tests

