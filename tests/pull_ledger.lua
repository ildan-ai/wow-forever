-- Pull steps per rotation band, transcribed from the research ledgers.
-- Edit only from the ledgers: each band's `pull` in Rotations.lua must
-- match its row here, and a band with no row carries no pull steps.
return {
    DRUID = {
        ["start/1-9"] = { { name = "Wrath", sources = { "WT", "MG", "WH" } } },
        ["balance/10-19"] = { { name = "Wrath", sources = { "WT", "MG", "WH" } } },
    },
    PRIEST = {
        ["start/1-9"] = { { name = "Power Word: Shield", sources = { "WT", "CC", "ME" } } },
        ["discipline/10-29"] = { { name = "Power Word: Shield", sources = { "WT", "CC", "ME" } } },
        ["shadow/10-19"] = { { name = "Power Word: Shield", sources = { "WT", "CC", "ME" } } },
    },
    PALADIN = {
        ["protection/30-60"] = { { name = "Righteous Fury", sources = { "IVG", "HB", "ME" } } },
    },
    SHAMAN = {
        ["start/1-9"] = {
            { name = "Rockbiter Weapon", sources = { "WT", "CC", "ME", "IVG" } },
            { name = "Lightning Bolt", sources = { "WT", "HB", "IVG" } },
        },
    },
}
