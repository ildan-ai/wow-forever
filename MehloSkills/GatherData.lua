local _, ns = ...
-- Where Mining, Herbalism and Skinning skill comes from: what to gather in
-- each skill band and the zones for it. Gathering needs no materials and
-- makes no item, so these rows never enter a shopping list. Facts only, see
-- docs/sources/professions.md. Zones are the Horde's; the Alliance is shown
-- only the contested ones. Pure: reads no globals.
local GatherData = {}
ns.GatherData = GatherData
-- Ore and herb nodes: { name, skill }, ordered by skill.
local NODES = {
    Mining = {
        { "Copper", 1 }, { "Tin", 65 }, { "Silver", 75 }, { "Iron", 125 },
        { "Gold", 155 }, { "Mithril", 175 }, { "Truesilver", 230 },
        { "Thorium", 245 }, { "Rich Thorium", 275 },
    },
    Herbalism = {
        { "Peacebloom", 1 }, { "Silverleaf", 1 }, { "Earthroot", 15 },
        { "Mageroyal", 50 }, { "Briarthorn", 70 }, { "Stranglekelp", 85 },
        { "Bruiseweed", 100 }, { "Wild Steelbloom", 115 }, { "Kingsblood", 125 },
        { "Liferoot", 150 }, { "Fadeleaf", 160 }, { "Goldthorn", 170 },
        { "Khadgar's Whisker", 185 }, { "Firebloom", 205 }, { "Purple Lotus", 210 },
        { "Sungrass", 230 }, { "Ghost Mushroom", 245 }, { "Gromsblood", 250 },
        { "Golden Sansam", 260 }, { "Dreamfoil", 270 },
        { "Mountain Silversage", 280 }, { "Plaguebloom", 285 },
    },
}
-- Skill bands: from, to, shown (zones in the row), zones, optional what.
local BANDS = {
    Mining = {
        { 1, 65, 1, { "Durotar" } },
        { 65, 125, 2, { "The Barrens", "Ashenvale" } },
        { 125, 175, 1, { "Thousand Needles", "Arathi Highlands", "Desolace" } },
        { 175, 245, 2, { "The Hinterlands", "Tanaris" } },
        { 245, 300, 2, { "Un'Goro Crater", "Winterspring" } },
    },
    Herbalism = {
        { 1, 70, 1, { "Durotar", "Mulgore", "Tirisfal Glades" } },
        { 70, 115, 1, { "Silverpine Forest" } },
        { 115, 170, 1, { "Stonetalon Mountains", "Hillsbrad Foothills" } },
        { 170, 205, 2, { "Stranglethorn Vale", "Arathi Highlands" } },
        { 205, 230, 2, { "Tanaris", "Searing Gorge" } },
        { 230, 270, 1, { "The Hinterlands" } },
        { 270, 300, 1, { "Felwood" } },
    },
    Skinning = {
        { 1, 75, 2, { "Durotar", "Mulgore" } },
        { 75, 150, 1, { "The Barrens" } },
        { 150, 225, 1, { "Thousand Needles" }, what = "Highperch wyverns (28-31)" },
        { 225, 250, 1, { "Feralas" } },
        { 250, 300, 1, { "Un'Goro Crater" } },
    },
}
-- Zones both factions share; the Alliance sees only these.
local CONTESTED = {
    "Ashenvale", "Stonetalon Mountains", "Hillsbrad Foothills", "Arathi Highlands",
    "Desolace", "Thousand Needles", "The Hinterlands", "Tanaris", "Searing Gorge",
    "Stranglethorn Vale", "Felwood", "Feralas", "Un'Goro Crater", "Winterspring",
}
local contestedSet = {}
for _, z in ipairs(CONTESTED) do contestedSet[z] = true end
-- Character level ranges for the zones that have one.
local ZONE_LEVELS = {
    ["Durotar"] = { 1, 10 }, ["The Barrens"] = { 10, 25 },
    ["Stonetalon Mountains"] = { 15, 27 }, ["Ashenvale"] = { 15, 30 },
    ["Thousand Needles"] = { 25, 35 }, ["Feralas"] = { 40, 50 },
}

function GatherData.Has(p)
    return p == "Mining" or p == "Herbalism" or p == "Skinning"
end

-- Highest creature level the given Skinning skill can skin.
function GatherData.MaxCreatureLevel(skill)
    if type(skill) ~= "number" or skill < 1 then return nil end
    if skill < 100 then return 10 + math.floor(skill / 10) end
    return math.floor(skill / 5)
end

local function NodeLabel(node, a)
    return node[2] <= a and node[1] or node[1] .. " from " .. node[2]
end

function GatherData.Steps(profession, from, to, faction, level)
    if not GatherData.Has(profession) or type(from) ~= "number" or type(to) ~= "number" then
        return {}, { { from = from, to = to, reason = "no-step" } }
    end
    local steps, gaps = {}, {}
    if from < 1 then gaps[#gaps + 1] = { from = from, to = math.min(to, 1), reason = "no-step" } end
    if to > 300 then gaps[#gaps + 1] = { from = math.max(from, 300), to = to, reason = "no-step" } end
    for _, band in ipairs(BANDS[profession]) do
        local a, b = math.max(from, band[1]), math.min(to, band[2])
        if a < b then
            local allowed = {}
            for _, zone in ipairs(band[4]) do
                if faction == "Horde" or contestedSet[zone] then
                    allowed[#allowed + 1] = zone
                end
            end
            local rowZones = {}
            for i, zone in ipairs(allowed) do
                if i > band[3] then break end
                rowZones[#rowZones + 1] = zone
            end
            local what, tips = nil, {}
            if profession == "Skinning" then
                what = band.what or "Skin beasts"
                tips[#tips + 1] = "At skill " .. a .. " you can skin beasts up to level "
                    .. GatherData.MaxCreatureLevel(a) .. "."
            else
                local labels, tipParts = {}, {}
                for _, node in ipairs(NODES[profession]) do
                    if node[2] >= band[1] and node[2] < band[2] and node[2] < b then
                        labels[#labels + 1] = NodeLabel(node, a)
                        tipParts[#tipParts + 1] = node[1] .. " " .. node[2]
                    end
                end
                if profession == "Mining" and #labels == 2 then
                    what = "Mine " .. labels[1] .. " and " .. labels[2]
                else
                    what = (profession == "Mining" and "Mine " or "") .. table.concat(labels, ", ")
                end
                tips[#tips + 1] = "Skill needed: " .. table.concat(tipParts, ", ") .. "."
            end
            if #allowed > 0 then
                tips[#tips + 1] = "Zones: " .. table.concat(allowed, ", ") .. "."
            end
            tips[#tips + 1] = "Nothing to buy or craft."
            local label = what
            if #rowZones > 0 then label = what .. ": " .. table.concat(rowZones, ", ") end
            local range = rowZones[1] and ZONE_LEVELS[rowZones[1]]
            local zoneNote = range and type(level) == "number" and range[1] > level
                and ("(" .. range[1] .. "-" .. range[2] .. ")") or nil
            steps[#steps + 1] = {
                from = a, to = b, gather = true, recipe = label, startsAt = a,
                minCrafts = 0, makes = 1, known = "yes", needs = {}, tip = tips, zoneNote = zoneNote,
            }
        end
    end
    return steps, gaps
end
return GatherData
