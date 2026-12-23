local _, ns = ...
local FishPlanData = {}
ns.FishPlanData = FishPlanData
-- Every value below is recorded in docs/sources/fish-plan.md. A missing fact
-- stays nil and is left off the screen; it is never filled in from memory.

FishPlanData.RATE = 1.1
FishPlanData.MIN_SAMPLE = 30

FishPlanData.FISH = {
    smallfish   = { raw = 6291,  cooked = 6290,  name = "Raw Brilliant Smallfish",   short = "Smallfish" },
    slitherskin = { raw = 6303,  cooked = 787,   name = "Raw Slitherskin Mackerel",  short = "Slitherskin" },
    longjaw     = { raw = 6289,  cooked = 4592,  name = "Raw Longjaw Mud Snapper",   short = "Longjaw" },
    albacore    = { raw = 6361,  cooked = 5095,  name = "Raw Rainbow Fin Albacore",  short = "Rainbow Fin Albacore" },
    catfish     = { raw = 6308,  cooked = 4593,  name = "Raw Bristle Whisker Catfish", short = "Catfish" },
    trout       = { raw = 8365,  cooked = 8364,  name = "Raw Mithril Head Trout",    short = "Mithril Head Trout" },
    redgill     = { raw = 13758, cooked = 13930, name = "Raw Redgill",               short = "Redgill" },
}

FishPlanData.STOPS = {
    {
        id = "durotar",
        place = "Coast south of Sen'jin",
        label = "Durotar coast, south of Sen'jin",
        zone = "Durotar",
        uiMapID = 1411,
        levels = { 1, 10 },
        from = 1,
        to = 75,
        pin = "60.2, 75.3",
        cast = 1,
        nofail = 25,
        fish = { { fish = "slitherskin" } },
        summary = "Almost all Slitherskin",
    },
    {
        id = "orgrimmar",
        place = "Pool by Lumak",
        label = "Orgrimmar pool by Lumak",
        zone = "Orgrimmar",
        uiMapID = 1454,
        city = true,
        from = 75,
        to = 130,
        pin = "68.3, 30.3",
        cast = 1,
        nofail = 75,
        fish = { { fish = "longjaw", pct = 50 }, { fish = "catfish", pct = 30 }, { fish = "smallfish", pct = 18 } },
    },
    {
        id = "ratchet",
        place = "Ratchet coast",
        label = "Ratchet coast, The Barrens",
        zone = "The Barrens",
        uiMapID = 1413,
        levels = { 10, 25 },
        from = 75,
        to = 130,
        alternateOf = "orgrimmar",
        pin = "62.7, 38.7",
        cast = 1,
        nofail = 75,
        fish = { { fish = "albacore" }, { fish = "slitherskin" } },
    },
    {
        id = "stonetalon",
        place = "Sun Rock Retreat pond",
        label = "Sun Rock Retreat pond, Stonetalon",
        zone = "Stonetalon Mountains",
        uiMapID = 1442,
        levels = { 15, 27 },
        from = 130,
        to = 205,
        cast = 55,
        nofail = 150,
        bait = "Nightcrawlers from Kulwia in Sun Rock Retreat (45.4, 59.3).",
        fish = { { fish = "catfish", pct = 63 }, { fish = "longjaw", pct = 35 } },
    },
    {
        id = "ashenvale",
        place = "Mystral Lake",
        label = "or Mystral Lake, Ashenvale",
        zone = "Ashenvale",
        uiMapID = 1440,
        levels = { 15, 30 },
        from = 130,
        to = 205,
        alternateOf = "stonetalon",
        pin = "50.4, 72.8",
        cast = 55,
        nofail = 150,
        bait = "Nightcrawlers from Shandrina in Ashenvale (49.5, 67.1).",
        fish = { { fish = "catfish", pct = 67 }, { fish = "longjaw", pct = 32 } },
    },
    {
        id = "needles",
        place = "Darkcloud Pinnacle",
        label = "Darkcloud Pinnacle, Thousand Needles",
        zone = "Thousand Needles",
        uiMapID = 1441,
        levels = { 25, 35 },
        from = 205,
        to = 225,
        cast = 130,
        nofail = 225,
        pin = "34.9, 35.1",
        fish = { { fish = "trout" }, { fish = "catfish" } },
    },
    {
        id = "dustwallow",
        place = "Dustwallow swamp, not the sea",
        label = "or the Dustwallow swamp, not the sea",
        zone = "Dustwallow Marsh",
        uiMapID = 1445,
        levels = { 35, 45 },
        from = 205,
        to = 255,
        alternateOf = "needles",
        pin = "36.7, 60.0",
        cast = 130,
        nofail = 225,
        fish = { { fish = "trout" }, { fish = "catfish" } },
    },
    {
        id = "feralas",
        place = "Wildwind Lake by Camp Mojache",
        label = "Wildwind Lake by Camp Mojache, Feralas",
        zone = "Feralas",
        uiMapID = 1444,
        levels = { 40, 50 },
        from = 255,
        to = 300,
        pin = "75.0, 47.8",
        cast = 205,
        nofail = 300,
        bait = "12 Bright Baubles from Sheendra Tallgrass in Camp Mojache.",
        fish = { { fish = "redgill" } },
        summary = "Mostly Redgill",
    },
}

FishPlanData.CATCHES_PER_POINT = {
    { from = 0,   to = 75,  perPoint = 0.96 },
    { from = 75,  to = 130, perPoint = 2.0 },
    { from = 130, to = 205, perPoint = 3.2 },
    { from = 225, to = 255, perPoint = 2.0 },
    { from = 255, to = 300, perPoint = 10 / 3 },
}

FishPlanData.QUEST = "Nat Pagle in Dustwallow Marsh (58.6, 60.0) asks for four fish, from Stranglethorn, Swamp of Sorrows, Desolace and Feralas."

FishPlanData.RANKS = {
    { max = 75,  learn = "Journeyman Fishing", skill = 50,  level = 10 },
    { max = 150, learn = "Expert Fishing",       skill = 125, level = 20, from = "the book from Old Man Heming in Booty Bay (27.4, 77.0)" },
    { max = 225, learn = "Artisan Fishing",      skill = 225, level = 35, from = "the quest from Nat Pagle in Dustwallow Marsh (58.6, 60.0)" },
}

FishPlanData.COOK_RANKS = {
    { max = 75,  learn = "Journeyman Cooking", skill = 50,  act = "Learn Journeyman Cooking", detail = "" },
    { max = 150, learn = "Expert Cooking",     skill = 125, act = "Buy the Expert Cookbook",  detail = " from Wulan in Shadowprey Village, Desolace (26.2, 69.8)" },
    { max = 225, learn = "Artisan Cooking",    skill = 225, level = 35, act = "Do Clamlette Surprise",
      detail = " for Dirge Quikcleave in Gadgetzan (52.6, 28.1): 12 Giant Egg, 10 Zesty Clam Meat, 20 Alterac Swiss" },
}

FishPlanData.RECIPES = {
    longjaw = { sellers = "Naal Mistrunner in Thunder Bluff" },
    catfish = { sellers = "Naal Mistrunner in Thunder Bluff" },
    trout   = { sellers = "Shankys in Orgrimmar (70.0, 29.4)" },
    redgill = { sellers = "Kelsey Yance in Booty Bay (28.2, 74.4)" },
}

FishPlanData.COOK_BANDS = {
    { from = 1,   to = 50,  fish = "smallfish" },
    { from = 50,  to = 100, fish = "longjaw" },
    { from = 100, to = 175, fish = "catfish" },
    { from = 175, to = 225, fish = "trout" },
    { from = 225, to = 300, fish = "redgill" },
}

return FishPlanData
