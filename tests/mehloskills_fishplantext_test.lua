local ns = ...

-- FishPlanView.Blocks renders a FishPlan model into display blocks. This
-- test pins the whole rendered screen for one Horde character: the exact
-- hero paras, cooking steps, table rows and trailing note. The block API
-- described here does not exist yet, so the test fails until it lands.

-- A fresh module and namespace per test so module state stays clean.
-- The loader loads FishPlanData, then FishPlanPrep, then FishPlanView,
-- then FishPlan so FishPlan can call into Prep and View can render.
local function loadPlan()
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
    assert(type(ns2.FishPlan) == "table", "FishPlan.lua did not define ns.FishPlan")
    assert(type(ns2.FishPlanView) == "table", "FishPlanView.lua did not define ns.FishPlanView")
    return ns2.FishPlan, ns2.FishPlanView
end

-- The saved record for character A: a level 20 Horde Orc shaman in the
-- Stonetalon Mountains with Fishing 145/225 and Cooking 134/150 whose
-- recipes are all learned. catches holds the character's own catch log.
local function ctxFor()
    return {
        guid = "Player-1",
        record = {
            name = "Mehl",
            surname = "Oc",
            class = "SHAMAN",
            level = 20,
            zone = "Stonetalon Mountains",
            faction = "Horde",
            professions = {
                Fishing = { skill = 145, max = 225 },
                Cooking = {
                    skill = 134,
                    max = 150,
                    recipes = {
                        { out = 4593, learned = true },
                        { out = 4592, learned = true },
                        { out = 5095, learned = true },
                        { out = 787, learned = true },
                    },
                },
            },
        },
        catches = {
            ["Stonetalon Mountains"] = {
                [6308] = { count = 14 },
                [6289] = { count = 7 },
            },
        },
    }
end

-- One para as plain text: text runs give their text, tag runs give
-- "[<tag text>]", all joined with one space.
local function paraString(para)
    local parts = {}
    for _, run in ipairs(para) do
        if run.tag ~= nil then
            parts[#parts + 1] = "[" .. tostring(run.tag) .. "]"
        else
            parts[#parts + 1] = run.text
        end
    end
    return table.concat(parts, " ")
end

-- One cell as plain text: every para joined with one space.
local function cellString(cell)
    local parts = {}
    for _, para in ipairs(cell) do
        parts[#parts + 1] = paraString(para)
    end
    return table.concat(parts, " ")
end

-- Dump the blocks to display lines, skipping header and divider blocks:
-- one line per hero para, the heading text, "n: text" per step, the note
-- text, and one line per table row with its cell texts joined by "|".
local function dumpBlocks(blocks)
    local lines = {}
    for _, b in ipairs(blocks) do
        if b.type == "hero" then
            for _, para in ipairs(b.paras) do
                lines[#lines + 1] = paraString(para)
            end
        elseif b.type == "heading" then
            lines[#lines + 1] = b.text
        elseif b.type == "step" then
            lines[#lines + 1] = tostring(b.n) .. ": " .. paraString(b.runs)
        elseif b.type == "note" or b.type == "message" then
            lines[#lines + 1] = paraString(b.runs)
        elseif b.type == "table" then
            for _, row in ipairs(b.rows) do
                local cells = {}
                for _, cell in ipairs(row.cells) do
                    cells[#cells + 1] = cellString(cell)
                end
                lines[#lines + 1] = table.concat(cells, "|")
            end
        end
    end
    return lines
end

local tests = {}

-- View: the whole screen for character A. Fishing 145 in Stonetalon with
-- logged catches picks the Sun Rock stop and the 205-300 table spread.
function tests.ScreenForMehlOc(_, assert_eq)
    local FishPlan, View = loadPlan()
    local blocks = View.Blocks(FishPlan.Build(ctxFor()))
    local dump = table.concat(dumpBlocks(blocks), "\n")
    local expected = table.concat({
        "Fish now: Sun Rock Retreat pond, Stonetalon Mountains (15-27)",
        "Bait: Nightcrawlers from Kulwia in Sun Rock Retreat (45.4, 59.3). From 150 no fish get away.",
        "You catch: Bristle Whisker Catfish 63%, Longjaw Mud Snapper 35%. [your 21 catches: 67% and 33%]",
        "Done at: Fishing 205, about 190 more catches. Then Thousand Needles (25-35, above your level).",
        "Cooking along the way",
        "1: Cook Catfish to 150. About 18 fish. Any campfire works.",
        "2: Buy the Expert Cookbook from Wulan in Shadowprey Village, Desolace (26.2, 69.8). You have the skill for it now. Without it Cooking stops at 150.",
        "3: Keep cooking Catfish to 175, then Mithril Head Trout to 225. Shankys in Orgrimmar (70.0, 29.4) sells that recipe.",
        "Durotar coast, south of Sen'jin (60.2, 75.3)|1-75|1|1-10|Almost all Slitherskin",
        "Orgrimmar pool by Lumak (68.3, 30.3)|75-130|1|city|Longjaw 50%, Catfish 30%, Smallfish 18%",
        "Ratchet coast, The Barrens (62.7, 38.7)|75-130|1|10-25|Rainbow Fin Albacore, then Slitherskin",
        "Sun Rock Retreat pond, Stonetalon (no map pin yet)|130-205|55|15-27|Catfish 63%, Longjaw 35%",
        "or Mystral Lake, Ashenvale (50.4, 72.8)|130-205|55|15-30|Catfish 67%, Longjaw 32%",
        "Darkcloud Pinnacle, Thousand Needles (34.9, 35.1)|205-225|130|25-35 above your level|Mithril Head Trout, then Catfish",
        "or the Dustwallow swamp, not the sea (36.7, 60.0)|205-255|130|35-45 above your level|Mithril Head Trout, then Catfish",
        "Wildwind Lake by Camp Mojache, Feralas (75.0, 47.8)|255-300|205|40-50 above your level|Mostly Redgill",
        "!: Fishing stops at 225 until level 35. Then Nat Pagle in Dustwallow Marsh (58.6, 60.0) asks for four fish, from Stranglethorn, Swamp of Sorrows, Desolace and Feralas.",
        "Catches needed from 205 to 225: no Forever count yet. From 225 to 300 it is about 210 fish.",
    }, "\n")
    assert_eq(dump, expected, "the rendered screen matches the expected lines")
end

return tests
