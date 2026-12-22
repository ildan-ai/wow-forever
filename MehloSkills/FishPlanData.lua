local _, ns = ...
local FishPlanData = {}
ns.FishPlanData = FishPlanData
-- Every value below is a recorded fact or a labeled estimate. The source of each block is listed in docs/sources/fish-plan.md.
-- An unknown stays nil or is marked unknown; it is never filled in from memory.

-- Crafts per skill point at Cooking, from the guide's 55 raw fish per 50 points.
FishPlanData.RATE = 1.1

-- Catches in one zone before the player's own share replaces the Classic share.
FishPlanData.MIN_SAMPLE = 30

-- Raw and cooked item ids plus display names for each fish species.
FishPlanData.FISH = {
    smallfish   = { raw = 6291, cooked = 6290, name = "Raw Brilliant Smallfish" },
    slitherskin = { raw = 6303, cooked = 787,  name = "Raw Slitherskin Mackerel" },
    longjaw     = { raw = 6289, cooked = 4592, name = "Raw Longjaw Mud Snapper" },
    albacore    = { raw = 6361, cooked = 5095, name = "Raw Rainbow Fin Albacore" },
    catfish     = { raw = 6308, cooked = 4593, name = "Raw Bristle Whisker Catfish" },
}

-- Ordered list of fishing stops with zone, level range, skill range,
-- spot description, candidate flag, alternate stop, requirements,
-- and fish share percentages from the guide.
FishPlanData.STOPS = {
    {
        id          = "durotar",
        name        = "Durotar coast",
        zone        = "Durotar",
        zoneLevel   = "1-10",
        from        = 1,
        to          = 75,
        spot        = "the coast next to Lau'Tiki, south of Sen'jin Village",
        shares = {
            { fish = "slitherskin", pct = 59.7 },
            { fish = "smallfish",   pct = 22.2 },
            { fish = "longjaw",     pct = 15.5 },
        },
    },
    {
        id          = "orgrimmar",
        name        = "Orgrimmar pond",
        zone        = "Orgrimmar",
        zoneLevel   = "1-60 (city)",
        from        = 75,
        to          = 130,
        spot        = "the pond in the Valley of Honor where the Fishing trainer stands",
        shares = {
            { fish = "longjaw",   pct = 59.8 },
            { fish = "catfish",   pct = 22.3 },
            { fish = "smallfish", pct = 16.9 },
        },
    },
    {
        id        = "stonetalon",
        name      = "Sun Rock Retreat pond",
        zone      = "Stonetalon Mountains",
        zoneLevel = "15-25",
        from      = 130,
        to        = 205,
        spot      = "the small pond in Sun Rock Retreat",
        needs     = "7 Nightcrawlers from Kulwia: use 2 up to Fishing 150, keep the other 5 for later",
    },
    {
        id          = "ashenvale",
        name        = "Mystral Lake",
        zone        = "Ashenvale",
        zoneLevel   = "19-30",
        from        = 130,
        to          = 205,
        alternateOf = "stonetalon",
        needs       = "Nightcrawlers from Shandrina",
    },
    {
        id    = "dustwallow",
        name  = "Dustwallow Marsh swamp",
        zone  = "Dustwallow Marsh",
        from  = 205,
        to    = 225,
    },
    {
        id        = "barrens",
        name      = "The Barrens",
        zone      = "The Barrens",
        zoneLevel = "10-33",
        candidate = true,
        shares = {
            { fish = "longjaw",     pct = 17.9 },
            { fish = "catfish",     pct = 6.4  },
            { fish = "slitherskin", pct = 5.5  },
            { fish = "albacore",    pct = 8.0  },
        },
    },
}

-- Estimate from the guide's fish counts. 205 and above has no guide count,
-- so there is no row: unknown.
FishPlanData.CATCHES_PER_POINT = {
    { from = 0,   to = 75,  perPoint = 0.96 },
    { from = 75,  to = 130, perPoint = 2.0  },
    { from = 130, to = 205, perPoint = 3.2  },
}

-- Fishing skill cap ranks with the rank name and requirement string from the guide.
FishPlanData.RANKS = {
    { max = 75,  learn = "Journeyman Fishing", needs = "Fishing 50 and character level 10" },
    { max = 150, learn = "Expert Fishing",     needs = "Fishing 125 and character level 20; the book is sold in Booty Bay" },
    { max = 225, learn = "Artisan Fishing",    needs = "Fishing 225, character level 35 and the quest Nat Pagle, Angler Extreme" },
}

-- Cooking skill cap ranks with the rank name and requirement string from the guide.
FishPlanData.COOK_RANKS = {
    { max = 75,  learn = "Journeyman Cooking", needs = "Cooking 50" },
    { max = 150, learn = "Expert Cooking",     needs = "Cooking 125 and the Expert Cookbook" },
}

-- Recipe purchase source by FISH key; only included where a source says.
FishPlanData.RECIPES = {
    longjaw = { from = 50,  sellers = "Naal Mistrunner in Thunder Bluff" },
    catfish = { from = 100, sellers = "Naal Mistrunner in Thunder Bluff" },
}

-- Cheapest-way cooking bands by skill range, matching the guide's route.
FishPlanData.COOK_BANDS = {
    { from = 1,   to = 50,  fish = "smallfish" },
    { from = 50,  to = 100, fish = "longjaw"   },
    { from = 100, to = 150, fish = "catfish"   },
}

-- Source labels for data provenance tracking.
FishPlanData.TAGS = {
    guide    = "Forever guide",
    ref      = "Classic ref",
    share    = "Classic share",
    unknown  = "unknown",
    yours    = "your data",
    estimate = "estimate",
}

return FishPlanData