local _, ns = ...

-- Rotation data: plain tables, no code. Every string label and note goes
-- through the strings table for localization. Lookups fall back to the
-- key itself when no translation exists.
--
-- A build is a table with:
--   key - unique identifier
--   label - key into strings for the display name
--   match - list of { group = <index>, min = <points>, most = true }
--   bands - list of { from, to, single = {steps}, aoe = {steps} }
--   A band may carry sources = { "WT", "CC", ... }, the publisher codes
--   from the research ledgers; a band with no sources is never shown.
--   A band may also carry pull = { steps }, each step with its own sources
--   (a step with no sources of its own is never shown, and never inherits the band's).
-- A step is:
--   spell = id or list of ids (nil for name-only match on English clients)
--   name = English name or list of names
--   note = key into strings for condition text
--   core = true means the band is unusable without this step

-- Tree order guess: Arcane=1, Fire=2, Frost=3. Unverified until the
-- in-game check records the real order and group ids. The manual build
-- choice covers a wrong guess.
local rotations = {
    -- Holds localized text keyed by the English text. Lookups fall back
    -- to the key itself when no translation exists.
    strings = {},
    classes = {
        MAGE = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    {
                        from = 1,
                        to = 60,
                        single = {
                            { spell = { 116, 133 }, name = { "Frostbolt", "Fireball" }, core = true },
                            { spell = 2136, name = "Fire Blast", note = "to finish" },
                            { spell = 5019, name = "Shoot", note = "when out of mana" },
                        },
                        aoe = {
                            { spell = 1449, name = "Arcane Explosion" },
                        },
                    },
                },
            },
            builds = {
                -- Arcane build
                {
                    key = "arcane",
                    label = "Arcane",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            from = 10,
                            to = 19,
                            single = {
                                { spell = 133, name = "Fireball", core = true },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = 2136, name = "Fire Blast", note = "to finish" },
                            },
                            aoe = {
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 20,
                            to = 24,
                            single = {
                                { spell = nil, name = "Arcane Blast", note = "x1 to x3", core = true }, -- id not collected yet
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = 2136, name = "Fire Blast", note = "to finish" },
                            },
                            aoe = {
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 25,
                            to = 29,
                            single = {
                                { spell = nil, name = "Arcane Wrath", note = "to open", core = true }, -- id not collected yet
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = nil, name = "Arcane Blast", core = true }, -- id not collected yet
                            },
                            aoe = {
                                { spell = 2120, name = "Flamestrike", note = "to open" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 30,
                            to = 39,
                            single = {
                                { spell = nil, name = "Arcane Wrath", note = "to open", core = true }, -- id not collected yet
                                { spell = 12043, name = "Presence of Mind", note = "on Arcane Wrath" },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = nil, name = "Arcane Blast", core = true }, -- id not collected yet
                            },
                            aoe = {
                                { spell = 2120, name = "Flamestrike", note = "to open" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 40,
                            to = 49,
                            single = {
                                { spell = 12042, name = "Arcane Power", note = "after the opener" },
                                { spell = nil, name = "Arcane Wrath", note = "to open", core = true }, -- id not collected yet
                                { spell = 12043, name = "Presence of Mind", note = "on Arcane Wrath" },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = nil, name = "Arcane Blast", core = true }, -- id not collected yet
                            },
                            aoe = {
                                { spell = 2120, name = "Flamestrike", note = "to open" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 50,
                            to = 60,
                            single = {
                                { spell = 11366, name = "Pyroblast", note = "to open" },
                                { spell = 12042, name = "Arcane Power", note = "after the opener" },
                                { spell = nil, name = "Arcane Wrath", note = "to open", core = true }, -- id not collected yet
                                { spell = 12043, name = "Presence of Mind", note = "on Arcane Wrath" },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = nil, name = "Arcane Blast", core = true }, -- id not collected yet
                            },
                            aoe = {
                                { spell = 2120, name = "Flamestrike", note = "to open" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                    },
                },
                -- Fire build
                {
                    key = "fire",
                    label = "Fire",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            from = 10,
                            to = 19,
                            single = {
                                { spell = 133, name = "Fireball", core = true },
                                { spell = 2136, name = "Fire Blast", note = "to finish" },
                            },
                            aoe = {
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 20,
                            to = 24,
                            single = {
                                { spell = 11366, name = "Pyroblast", note = "to open" },
                                { spell = 133, name = "Fireball", core = true },
                                { spell = 2136, name = "Fire Blast", note = "to finish" },
                            },
                            aoe = {
                                { spell = 2120, name = "Flamestrike" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 25,
                            to = 29,
                            single = {
                                { spell = 11366, name = "Pyroblast", note = "at 3 Heating Up" },
                                { spell = 2136, name = "Fire Blast", note = "on cooldown" },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = 133, name = "Fireball", core = true },
                            },
                            aoe = {
                                { spell = 2120, name = "Flamestrike" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 30,
                            to = 39,
                            single = {
                                { spell = 11366, name = "Pyroblast", note = "at 3 Heating Up" },
                                { spell = 2136, name = "Fire Blast", note = "on cooldown" },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = 133, name = "Fireball", core = true },
                            },
                            aoe = {
                                { spell = 11113, name = "Blast Wave" },
                                { spell = 2120, name = "Flamestrike" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 11129, name = "Combustion", note = "on cooldown" },
                                { spell = 2948, name = "Scorch", note = "on long fights" },
                                { spell = 11366, name = "Pyroblast", note = "at 3 Heating Up" },
                                { spell = 2136, name = "Fire Blast", note = "on cooldown" },
                                { spell = 5143, name = "Arcane Missiles", note = "on Missile Barrage" },
                                { spell = 133, name = "Fireball", core = true },
                            },
                            aoe = {
                                { spell = 11113, name = "Blast Wave" },
                                { spell = 2120, name = "Flamestrike" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                    },
                },
                -- Frost build
                {
                    key = "frost",
                    label = "Frost",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            from = 10,
                            to = 19,
                            single = {
                                { spell = 116, name = "Frostbolt", core = true },
                                { spell = 2136, name = "Fire Blast", note = "to finish" },
                            },
                            aoe = {
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 20,
                            to = 29,
                            single = {
                                { spell = 116, name = "Frostbolt", core = true },
                                { spell = nil, name = "Ice Lance", note = "on a frozen target" }, -- id not collected yet
                                { spell = 2136, name = "Fire Blast", note = "to finish" },
                            },
                            aoe = {
                                { spell = 122, name = "Frost Nova" },
                                { spell = 1449, name = "Arcane Explosion" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 30,
                            to = 39,
                            single = {
                                { spell = nil, name = "Ice Lance", note = "on Fingers of Frost" }, -- id not collected yet
                                { spell = 120, name = "Cone of Cold", note = "at full Winter's Chill" },
                                { spell = 116, name = "Frostbolt", core = true },
                            },
                            aoe = {
                                { spell = 120, name = "Cone of Cold" },
                                { spell = 1449, name = "Arcane Explosion" },
                                { spell = 10, name = "Blizzard", note = "when safe" },
                            },
                        },
                        -- unverified in game
                        {
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 11426, name = "Ice Barrier", note = "keep up" },
                                { spell = nil, name = "Ice Lance", note = "on Fingers of Frost" }, -- id not collected yet
                                { spell = 120, name = "Cone of Cold", note = "at full Winter's Chill" },
                                { spell = 116, name = "Frostbolt", core = true },
                            },
                            aoe = {
                                { spell = 120, name = "Cone of Cold" },
                                { spell = 1449, name = "Arcane Explosion" },
                                { spell = 10, name = "Blizzard", note = "when safe" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Arms=1, Fury=2, Protection=3. Unverified until
        -- the in-game check records the real order and group ids. The
        -- manual build choice covers a wrong guess.
        WARRIOR = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- A start list is consensus only inside its own band; outside it the reader shows nothing.
                    -- unverified in game
                    {
                        sources = { "WT", "WGG", "WH", "MG", "GF" },
                        from = 1,
                        to = 11,
                        single = {
                            { spell = 100, name = "Charge", note = "to open" },
                            { spell = 772, name = "Rend", note = "if the target will live" },
                            { spell = 7384, name = "Overpower", note = "on proc" },
                            { spell = 78, name = "Heroic Strike", note = "with spare Rage", core = true },
                            { spell = 6673, name = "Battle Shout", note = "keep up" },
                        },
                        aoe = {
                            { spell = 6343, name = "Thunder Clap" },
                            { spell = 845, name = "Cleave", note = "with spare Rage" },
                        },
                    },
                },
            },
            builds = {
                -- Arms build
                {
                    key = "arms",
                    label = "Arms",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "WH", "GF" },
                            from = 12,
                            to = 29,
                            single = {
                                { spell = 100, name = "Charge", note = "to open" },
                                { spell = 772, name = "Rend", note = "if the target will live" },
                                { spell = 7384, name = "Overpower", note = "on proc" },
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage", core = true },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 6343, name = "Thunder Clap" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "WH", "GF", "MG", "CC" },
                            from = 30,
                            to = 39,
                            single = {
                                { spell = 100, name = "Charge", note = "to open" },
                                { spell = 772, name = "Rend", note = "if the target will live" },
                                { spell = 7384, name = "Overpower", note = "on proc" },
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage", core = true },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 12292, name = "Sweeping Strikes", note = "2 or more targets" },
                                { spell = 6343, name = "Thunder Clap" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG", "CC", "WH" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 772, name = "Rend", note = "keep up" },
                                { spell = 7384, name = "Overpower", note = "on proc", core = true },
                                { spell = 12294, name = "Mortal Strike", core = true },
                                { spell = 1310222, name = "Spearing Strike", note = "on Giants or Dragonkin" },
                                { spell = nil, name = "Slam" }, -- id not collected yet
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage" },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 12292, name = "Sweeping Strikes", note = "2 or more targets" },
                                { spell = 1680, name = "Whirlwind", note = "3 or more targets, in Berserker Stance" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                    },
                },
                -- Fury build
                {
                    key = "fury",
                    label = "Fury",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "GF" },
                            from = 12,
                            to = 35,
                            single = {
                                { spell = 100, name = "Charge", note = "to open" },
                                { spell = 772, name = "Rend", note = "if the target will live" },
                                { spell = 7384, name = "Overpower", note = "on proc" },
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage", core = true },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 6343, name = "Thunder Clap" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WH", "MG" },
                            from = 36,
                            to = 39,
                            single = {
                                { spell = 100, name = "Charge", note = "to open" },
                                { spell = 772, name = "Rend", note = "if the target will live" },
                                { spell = 7384, name = "Overpower", note = "on proc" },
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage", core = true },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 1680, name = "Whirlwind", note = "2 or more targets, in Berserker Stance" },
                                { spell = 6343, name = "Thunder Clap" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG", "CC", "WH" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 5308, name = "Execute", note = "below 20 percent health" },
                                { spell = 23881, name = "Bloodthirst", core = true },
                                { spell = 1680, name = "Whirlwind", core = true },
                                { spell = 7384, name = "Overpower", note = "on proc, with low Rage" },
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage" },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 1680, name = "Whirlwind" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                    },
                },
                -- Protection build
                {
                    key = "protection",
                    label = "Protection",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WH", "WGG", "MG", "GF" },
                            from = 10,
                            to = 39,
                            single = {
                                { spell = 100, name = "Charge", note = "to open" },
                                { spell = 6572, name = "Revenge", note = "when available" },
                            },
                            aoe = {
                                { spell = 6343, name = "Thunder Clap" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WGG", "MG", "CC", "WH", "WT" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 2565, name = "Shield Block", note = "on cooldown" },
                                { spell = { 23922, 6572 }, name = { "Shield Slam", "Revenge" }, note = "on cooldown", core = true },
                                { spell = 7386, name = "Sunder Armor", note = "to 5 stacks" },
                                { spell = 78, name = "Heroic Strike", note = "with spare Rage" },
                                { spell = 6673, name = "Battle Shout", note = "keep up" },
                            },
                            aoe = {
                                { spell = 6343, name = "Thunder Clap" },
                                { spell = 1160, name = "Demoralizing Shout" },
                                { spell = 845, name = "Cleave", note = "with spare Rage" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Assassination=1, Combat=2, Subtlety=3.
        -- Unverified until the in-game check records the real order and
        -- group ids. The manual build choice covers a wrong guess.
        ROGUE = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "WGG", "MG", "WH" },
                        from = 1,
                        to = 9,
                        single = {
                            { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                            { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                            { spell = 5171, name = "Slice and Dice", note = "keep up" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Assassination build
                {
                    key = "assassination",
                    label = "Assassination",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG" },
                            from = 10,
                            to = 39,
                            single = {
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points", core = true },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WGG", "CC", "MG", "WT", "WH" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = nil, name = "Shank", note = "on cooldown, not near the Energy cap" }, -- id not collected yet
                                { spell = 14177, name = "Cold Blood", note = "before a 5 point Eviscerate" },
                                { spell = 2098, name = "Eviscerate", note = "at 4 to 5 combo points", core = true },
                                { spell = nil, name = "Mutilate", note = "to build", core = true }, -- id not collected yet
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {},
                        },
                    },
                },
                -- Combat build
                {
                    key = "combat",
                    label = "Combat",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "WH", "MG" },
                            from = 10,
                            to = 29,
                            single = {
                                { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "CC", "WH", "MG" },
                            from = 30,
                            to = 39,
                            single = {
                                { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {
                                { spell = 13877, name = "Blade Flurry", note = "2 or more targets" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG", "CC", "WH" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = nil, name = "Shank", note = "on cooldown, not near the Energy cap" }, -- id not collected yet
                                { spell = 2098, name = "Eviscerate", note = "at 5 combo points", core = true },
                                { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {
                                { spell = 13877, name = "Blade Flurry", note = "2 or more targets" },
                                { spell = nil, name = "Shank", note = "on cooldown, not near the Energy cap" }, -- id not collected yet
                                { spell = 2098, name = "Eviscerate", note = "at 5 combo points" },
                                { spell = 1752, name = "Sinister Strike", note = "to build" },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                        },
                    },
                },
                -- Subtlety build
                {
                    key = "subtlety",
                    label = "Subtlety",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG" },
                            from = 10,
                            to = 29,
                            single = {
                                { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG", "CC", "WH" },
                            from = 30,
                            to = 60,
                            single = {
                                { spell = 1943, name = "Rupture", note = "keep up, at 5 combo points" },
                                { spell = 1316709, name = "Death Mark", note = "once your bleeds are up" },
                                { spell = 2098, name = "Eviscerate", note = "to spend spare combo points" },
                                { spell = 16511, name = "Hemorrhage", note = "to build", core = true },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                            aoe = {},
                        },
                    },
                },
            },
        },
        -- Tree order guess: Beast Mastery=1, Marksmanship=2, Survival=3. Unverified until the in-game check records the real order and group ids. The manual build choice covers a wrong guess.
        HUNTER = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "MG", "WH", "WGG" },
                        from = 1,
                        to = 9,
                        single = {
                            { spell = 1130, name = "Hunter's Mark", note = "to open" },
                            { spell = 75, name = "Auto Shot", core = true },
                            { spell = 1978, name = "Serpent Sting", note = "on targets that live" },
                            { spell = 3044, name = "Arcane Shot" },
                            { spell = 2973, name = "Raptor Strike", note = "in melee" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Beast Mastery build
                {
                    key = "beastmastery",
                    label = "Beast Mastery",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "MG", "WH" },
                            from = 10,
                            to = 24,
                            single = {
                                { spell = 1130, name = "Hunter's Mark", note = "to open" },
                                { spell = 75, name = "Auto Shot", core = true },
                                { spell = 1978, name = "Serpent Sting", note = "on targets that live" },
                                { spell = 3044, name = "Arcane Shot" },
                                { spell = 2973, name = "Raptor Strike", note = "in melee" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "MG", "WH", "WT", "WGG" },
                            from = 25,
                            to = 39,
                            single = {
                                { spell = 1130, name = "Hunter's Mark", note = "to open" },
                                { spell = 75, name = "Auto Shot", core = true },
                                { spell = 1978, name = "Serpent Sting", note = "on targets that live" },
                                { spell = 1293241, name = "Summon Hawk", note = "keep two up" },
                                { spell = 3044, name = "Arcane Shot" },
                                { spell = 2973, name = "Raptor Strike", note = "in melee" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "CC", "WH" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 19574, name = "Bestial Wrath", note = "on cooldown" },
                                { spell = 1293241, name = "Summon Hawk", note = "keep two up" },
                                { spell = 19434, name = "Aimed Shot", core = true },
                                { spell = 3044, name = "Arcane Shot", note = "only when both hawks are up" },
                                { spell = 1130, name = "Hunter's Mark", note = "keep up" },
                            },
                            aoe = {
                                { spell = 2643, name = "Multi-Shot" },
                                { spell = 1510, name = "Volley", note = "large packs" },
                            },
                        },
                    },
                },
                -- Marksmanship build
                {
                    key = "marksmanship",
                    label = "Marksmanship",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WH", "WGG" },
                            from = 20,
                            to = 39,
                            single = {
                                { spell = 1130, name = "Hunter's Mark", note = "to open" },
                                { spell = 75, name = "Auto Shot", core = true },
                                { spell = 1978, name = "Serpent Sting" },
                                { spell = { 19434, 3044 }, name = { "Aimed Shot", "Arcane Shot" }, note = "no fixed order" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WGG", "CC", "WH", "WT" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 19434, name = "Aimed Shot", core = true },
                                { spell = 1310687, name = "Sniper Shot", note = "when you can stand still about 4 seconds" },
                                { spell = 3044, name = "Arcane Shot" },
                                { spell = 1130, name = "Hunter's Mark", note = "keep up" },
                            },
                            aoe = {
                                { spell = 2643, name = "Multi-Shot" },
                                { spell = 1510, name = "Volley", note = "large packs" },
                            },
                        },
                    },
                },
                -- Survival build
                {
                    key = "survival",
                    label = "Survival",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "WH", "WGG" },
                            from = 20,
                            to = 29,
                            single = {
                                { spell = 1130, name = "Hunter's Mark", note = "to open" },
                                { spell = 75, name = "Auto Shot", core = true },
                                { spell = 1978, name = "Serpent Sting", note = "before you go into melee" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WGG", "MG", "CC", "WT", "WH" },
                            from = 30,
                            to = 60,
                            single = {
                                { spell = 1495, name = "Mongoose Bite", note = "on proc", core = true },
                                { spell = 2973, name = "Raptor Strike", core = true },
                                { spell = 1317257, name = "Strider Kick" },
                                { spell = 13795, name = "Immolation Trap", note = "in melee" },
                                { spell = 1130, name = "Hunter's Mark", note = "keep up" },
                            },
                            aoe = {
                                { spell = { 2643, 13813 }, name = { "Multi-Shot", "Explosive Trap" }, note = "no fixed order" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Balance=1, Feral Combat=2, Restoration=3. Unverified until the in-game check records the real order and group ids. The manual build choice covers a wrong guess.
        DRUID = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "MG", "WH" },
                        from = 1,
                        to = 9,
                        pull = {
                            { spell = 5176, name = "Wrath", sources = { "WT", "MG", "WH" } },
                        },
                        single = {
                            { spell = 5176, name = "Wrath", note = "to pull", core = true },
                            { spell = 8921, name = "Moonfire", note = "keep up" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Balance build
                {
                    key = "balance",
                    label = "Balance",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "MG", "WH" },
                            from = 10,
                            to = 19,
                            pull = {
                                { spell = 5176, name = "Wrath", sources = { "WT", "MG", "WH" } },
                            },
                            single = {
                                { spell = 5176, name = "Wrath", note = "to pull", core = true },
                                { spell = 8921, name = "Moonfire", note = "keep up" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG" },
                            from = 20,
                            to = 29,
                            single = {
                                { spell = 8921, name = "Moonfire", note = "keep up" },
                                { spell = { 5176, 2912 }, name = { "Wrath", "Starfire" }, note = "no fixed order", core = true },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "MG", "CC", "WH", "KL" },
                            from = 30,
                            to = 60,
                            single = {
                                { spell = 8921, name = "Moonfire", note = "keep up" },
                                { spell = 5570, name = "Insect Swarm", note = "keep up" },
                                { spell = 2912, name = "Starfire", note = "with Eclipse charges", core = true },
                                { spell = 5176, name = "Wrath", core = true },
                            },
                            aoe = {
                                { spell = 8921, name = "Moonfire", note = "on each target" },
                                { spell = 5570, name = "Insect Swarm", note = "on each target" },
                                { spell = 16914, name = "Hurricane", note = "large packs" },
                            },
                        },
                    },
                },
                -- Feral build
                {
                    key = "feral",
                    label = "Feral Combat",
                    byForm = true,
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "MG", "WGG" },
                            from = 10,
                            to = 19,
                            form = "bear",
                            single = {
                                { spell = 99, name = "Demoralizing Roar" },
                                { spell = 6807, name = "Maul", core = true },
                            },
                            aoe = {
                                { spell = 99, name = "Demoralizing Roar" },
                                { spell = 779, name = "Swipe" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "MG", "WH", "WGG" },
                            from = 20,
                            to = 39,
                            form = "cat",
                            single = {
                                { spell = 770, name = "Faerie Fire", note = "keep up" },
                                { spell = 1822, name = "Rake", note = "keep up" },
                                { spell = 1079, name = "Rip", note = "at 4 to 5 combo points if the target will live" },
                                { spell = 22568, name = "Ferocious Bite", note = "at 4 to 5 combo points to finish" },
                                { spell = { 1082, 5221 }, name = { "Claw", "Shred" }, note = "Shred from behind, Claw from the front", core = true },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "CC", "WH", "KL", "WT", "WGG" },
                            from = 40,
                            to = 60,
                            form = "cat",
                            single = {
                                { spell = 1322605, name = "Shifting Power", note = "when Energy is low" },
                                { spell = 1079, name = "Rip", note = "at 5 combo points, keep up", core = true },
                                { spell = 1822, name = "Rake", note = "keep up" },
                                { spell = 22568, name = "Ferocious Bite", note = "at 5 combo points, only while Rip has time left" },
                                { spell = { 5221, 1082 }, name = { "Shred", "Claw" }, note = "Shred from behind, Claw from the front", core = true },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "WGG", "CC" },
                            from = 40,
                            to = 60,
                            form = "bear",
                            single = {
                                { spell = 407995, name = "Primal Bite", note = "on cooldown", core = true },
                                { spell = nil, name = "Lacerate", note = "to 5 stacks", core = true }, -- id not collected yet
                                { spell = 6807, name = "Maul", note = "with spare Rage" },
                            },
                            aoe = {
                                { spell = 99, name = "Demoralizing Roar" },
                                { spell = 779, name = "Swipe" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Discipline=1, Holy=2, Shadow=3. Unverified until the in-game check records the real order and group ids. The manual build choice covers a wrong guess.
        PRIEST = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "CC", "ME" },
                        from = 1,
                        to = 9,
                        pull = {
                            { spell = 17, name = "Power Word: Shield", sources = { "WT", "CC", "ME" } },
                        },
                        single = {
                            { spell = 17, name = "Power Word: Shield", note = "before the pull" },
                            { spell = 585, name = "Smite", core = true },
                            { spell = 589, name = "Shadow Word: Pain" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Discipline build
                {
                    key = "discipline",
                    label = "Discipline",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "ME", "IVG" },
                            from = 10,
                            to = 29,
                            pull = {
                                { spell = 17, name = "Power Word: Shield", sources = { "WT", "CC", "ME" } },
                            },
                            single = {
                                { spell = 17, name = "Power Word: Shield", note = "before the pull" },
                                { spell = 589, name = "Shadow Word: Pain" },
                                { spell = 5019, name = "Shoot", note = "to finish" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "CC", "IVG", "HB" },
                            from = 30,
                            to = 60,
                            single = {
                                { spell = 17, name = "Power Word: Shield", core = true },
                                { spell = nil, name = "Penance", core = true }, -- id not collected yet
                            },
                            aoe = {
                                { spell = 596, name = "Prayer of Healing" },
                            },
                        },
                    },
                },
                -- Holy build
                {
                    key = "holy",
                    label = "Holy",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "CC", "IVG", "ME", "HB" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = nil, name = "Prayer of Mending", note = "on the tank, on cooldown", core = true }, -- id not collected yet
                            },
                            aoe = {
                                { spell = nil, name = "Prayer of Mending" }, -- id not collected yet
                                { spell = 596, name = "Prayer of Healing", note = "3 or more hurt" },
                            },
                        },
                    },
                },
                -- Shadow build
                {
                    key = "shadow",
                    label = "Shadow",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "ME" },
                            from = 10,
                            to = 19,
                            pull = {
                                { spell = 17, name = "Power Word: Shield", sources = { "WT", "CC", "ME" } },
                            },
                            single = {
                                { spell = 17, name = "Power Word: Shield", note = "before the pull" },
                                { spell = 8092, name = "Mind Blast", note = "to open" },
                                { spell = 589, name = "Shadow Word: Pain", core = true },
                                { spell = 5019, name = "Shoot", note = "to finish" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "IVG", "CC", "ME" },
                            from = 20,
                            to = 39,
                            single = {
                                { spell = 17, name = "Power Word: Shield", note = "before the pull" },
                                { spell = 8092, name = "Mind Blast" },
                                { spell = 589, name = "Shadow Word: Pain", core = true },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "IVG", "ME" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 589, name = "Shadow Word: Pain", note = "when missing", core = true },
                                { spell = 2944, name = "Devouring Plague", note = "when missing" },
                                { spell = 8092, name = "Mind Blast", note = "on cooldown", core = true },
                                { spell = nil, name = "Shadow Word: Death", note = "on cooldown when the backlash is safe" }, -- id not collected yet
                                { spell = 15407, name = "Mind Flay", note = "filler, full channel", core = true },
                                { spell = 15286, name = "Vampiric Embrace", note = "keep up" },
                            },
                            aoe = {
                                { spell = 589, name = "Shadow Word: Pain", note = "on each mob that will live about 10 seconds" },
                                { spell = 2944, name = "Devouring Plague", note = "on the kill target" },
                                { spell = 8092, name = "Mind Blast", note = "on the kill target" },
                                { spell = nil, name = "Shadow Word: Death", note = "on the kill target" }, -- id not collected yet
                                { spell = 15407, name = "Mind Flay", note = "on the kill target" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Affliction=1, Demonology=2, Destruction=3. Unverified until the in-game check records the real order and group ids. The manual build choice covers a wrong guess.
        WARLOCK = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "CC", "ME", "IVG" },
                        from = 1,
                        to = 9,
                        single = {
                            { spell = { 348, 172, 980, 686 }, name = { "Immolate", "Corruption", "Bane of Agony", "Shadow Bolt" }, note = "no fixed order", core = true },
                            { spell = 5019, name = "Shoot", note = "to finish" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Affliction build
                {
                    key = "affliction",
                    label = "Affliction",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "IVG", "ME" },
                            from = 10,
                            to = 29,
                            single = {
                                { spell = 980, name = "Bane of Agony" },
                                { spell = 172, name = "Corruption", core = true },
                                { spell = 5019, name = "Shoot", note = "to finish" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "IVG", "ME" },
                            from = 30,
                            to = 39,
                            single = {
                                { spell = 980, name = "Bane of Agony" },
                                { spell = 172, name = "Corruption", core = true },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "IVG", "ME" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = { 980, 172 }, name = { "Bane of Agony", "Corruption" }, note = "keep up, no fixed order", core = true },
                                { spell = 18265, name = "Siphon Life" },
                                { spell = 1316697, name = "Wrack", core = true },
                                { spell = nil, name = "Your assigned curse", always = true },
                            },
                            aoe = {},
                        },
                    },
                },
                -- Demonology build
                {
                    key = "demonology",
                    label = "Demonology",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "IVG", "CC", "ME" },
                            from = 10,
                            to = 24,
                            single = {
                                { spell = 980, name = "Bane of Agony" },
                                { spell = 172, name = "Corruption", core = true },
                                { spell = 5019, name = "Shoot", note = "to finish" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "IVG", "ME" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = { 980, 172, 348 }, name = { "Bane of Agony", "Corruption", "Immolate" }, note = "keep up, no fixed order", core = true },
                                { spell = nil, name = "Your assigned curse", always = true },
                            },
                            aoe = {},
                        },
                    },
                },
                -- Destruction build
                {
                    key = "destruction",
                    label = "Destruction",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "ME", "IVG" },
                            from = 10,
                            to = 24,
                            single = {
                                { spell = 348, name = "Immolate", core = true },
                                { spell = 686, name = "Shadow Bolt", core = true },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "ME", "IVG" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 348, name = "Immolate", note = "keep up", core = true },
                                { spell = nil, name = { "Corruption", "Conflagrate", "Shadowburn" }, note = "no fixed order" }, -- id not collected yet
                                { spell = nil, name = "Incinerate", note = "filler", core = true }, -- id not collected yet
                                { spell = nil, name = "Your assigned curse", always = true },
                            },
                            aoe = {
                                { spell = 1225228, name = "Bane of Havoc", note = "on a second target" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Holy=1, Protection=2, Retribution=3. Unverified until the in-game check records the real order and group ids. The manual build choice covers a wrong guess.
        PALADIN = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "CC", "ME", "IVG" },
                        from = 1,
                        to = 9,
                        single = {
                            { spell = 20271, name = "Judgement", core = true },
                            { spell = 679, name = "Holy Strike", core = true },
                            { spell = 20154, name = "Seal of Righteousness", note = "keep up" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Holy build
                {
                    key = "holy",
                    label = "Holy",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "CC", "ME", "IVG", "HB" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 19750, name = "Flash of Light", core = true },
                                { spell = 635, name = "Holy Light", note = "on an Infusion of Light proc" },
                                { spell = nil, name = "Holy Shock", note = "when moving or in an emergency" }, -- id not collected yet
                            },
                            aoe = {},
                        },
                    },
                },
                -- Protection build
                {
                    key = "protection",
                    label = "Protection",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "IVG", "CC" },
                            from = 10,
                            to = 29,
                            single = {
                                { spell = 20271, name = "Judgement", core = true },
                                { spell = nil, name = "Seal of Fury", note = "keep up" }, -- id not collected yet
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "ME", "IVG", "HB", "CC", "WT" },
                            from = 30,
                            to = 60,
                            pull = {
                                { spell = 25780, name = "Righteous Fury", sources = { "IVG", "HB", "ME" } },
                            },
                            single = {
                                { spell = 20925, name = "Holy Shield", note = "on cooldown" },
                                { spell = 20271, name = "Judgement", note = "on cooldown", core = true },
                                { spell = 679, name = "Holy Strike", note = "on cooldown" },
                                { spell = 26573, name = "Consecration", note = "if mana allows" },
                                { spell = nil, name = "Seal of Fury", note = "keep up" }, -- id not collected yet
                                { spell = 25780, name = "Righteous Fury", note = "before the pull" },
                            },
                            aoe = {
                                { spell = 26573, name = "Consecration" },
                            },
                        },
                    },
                },
                -- Retribution build
                {
                    key = "retribution",
                    label = "Retribution",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "ME", "IVG" },
                            from = 10,
                            to = 19,
                            single = {
                                { spell = 20271, name = "Judgement", core = true },
                                { spell = 679, name = "Holy Strike", core = true },
                                { spell = 20154, name = "Seal of Righteousness", note = "keep up" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "ME", "HB", "IVG" },
                            from = 20,
                            to = 60,
                            single = {
                                { spell = 20271, name = "Judgement", core = true },
                                { spell = 679, name = "Holy Strike", core = true },
                                { spell = 879, name = "Exorcism", note = "on Undead or Demons only" },
                                { spell = 26573, name = "Consecration", note = "if mana allows" },
                                { spell = 20375, name = "Seal of Command", note = "keep up" },
                            },
                            aoe = {
                                { spell = 26573, name = "Consecration" },
                            },
                        },
                    },
                },
            },
        },
        -- Tree order guess: Elemental=1, Enhancement=2, Restoration=3. Unverified until the in-game check records the real order and group ids. The manual build choice covers a wrong guess.
        SHAMAN = {
            start = {
                key = "start",
                label = nil,
                match = nil,
                bands = {
                    -- unverified in game
                    {
                        sources = { "WT", "HB", "IVG", "CC", "ME" },
                        from = 1,
                        to = 9,
                        pull = {
                            { spell = 8017, name = "Rockbiter Weapon", sources = { "WT", "CC", "ME", "IVG" } },
                            { spell = 403, name = "Lightning Bolt", sources = { "WT", "HB", "IVG" } },
                        },
                        single = {
                            { spell = 403, name = "Lightning Bolt", note = "to pull", core = true },
                            { spell = 8042, name = "Earth Shock" },
                            { spell = 8017, name = "Rockbiter Weapon", note = "keep up, before the pull" },
                            { spell = 324, name = "Lightning Shield", note = "keep up" },
                        },
                        aoe = {},
                    },
                },
            },
            builds = {
                -- Elemental build
                {
                    key = "elemental",
                    label = "Elemental",
                    match = { { group = 1, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "WT", "IVG", "CC", "ME" },
                            from = 10,
                            to = 39,
                            single = {
                                { spell = 3599, name = "Searing Totem" },
                                { spell = 8050, name = "Flame Shock", core = true },
                                { spell = 403, name = "Lightning Bolt" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "CC", "ME", "IVG", "WT" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 3599, name = "Searing Totem", note = "recast" },
                                { spell = 8050, name = "Flame Shock", core = true },
                                { spell = 16166, name = "Lightning Mastery", note = "on cooldown" },
                                { spell = 403, name = "Lightning Bolt", core = true },
                            },
                            aoe = {
                                { spell = 8190, name = "Magma Totem" },
                                { spell = 16166, name = "Lightning Mastery" },
                                { spell = 421, name = "Chain Lightning" },
                            },
                        },
                    },
                },
                -- Enhancement build
                {
                    key = "enhancement",
                    label = "Enhancement",
                    match = { { group = 2, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "CC", "IVG", "WT" },
                            from = 10,
                            to = 24,
                            single = {
                                { spell = 3599, name = "Searing Totem" },
                                { spell = 8050, name = "Flame Shock", core = true },
                                { spell = 8042, name = "Earth Shock" },
                            },
                            aoe = {},
                        },
                        -- unverified in game
                        {
                            sources = { "CC", "WT", "ME" },
                            from = 25,
                            to = 39,
                            single = {
                                { spell = 3599, name = "Searing Totem" },
                                { spell = 8050, name = "Flame Shock", core = true },
                                { spell = 17364, name = "Stormstrike", core = true },
                                { spell = 8042, name = "Earth Shock" },
                            },
                            aoe = {
                                { spell = 8190, name = "Magma Totem" },
                                { spell = nil, name = "Fire Nova", note = "on cooldown" }, -- id not collected yet
                                { spell = 17364, name = "Stormstrike" },
                            },
                        },
                        -- unverified in game
                        {
                            sources = { "WT", "CC", "ME", "IVG" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 425336, name = "Rage of the Farseer", note = "at the start of a fight" },
                                { spell = 8050, name = "Flame Shock", note = "keep up", core = true },
                                { spell = 17364, name = "Stormstrike", core = true },
                                { spell = 403, name = "Lightning Bolt", note = "at 5 Maelstrom Weapon stacks" },
                                { spell = 8042, name = "Earth Shock", note = "filler" },
                                { spell = 8232, name = "Windfury Weapon", note = "keep up" },
                            },
                            aoe = {
                                { spell = 8190, name = "Magma Totem" },
                                { spell = nil, name = "Fire Nova", note = "on cooldown" }, -- id not collected yet
                                { spell = 17364, name = "Stormstrike" },
                            },
                        },
                    },
                },
                -- Restoration build
                {
                    key = "restoration",
                    label = "Restoration",
                    match = { { group = 3, min = 5, most = true } },
                    bands = {
                        -- unverified in game
                        {
                            sources = { "CC", "IVG", "ME" },
                            from = 40,
                            to = 60,
                            single = {
                                { spell = 408521, name = "Riptide", note = "on cooldown", core = true },
                                { spell = 331, name = "Healing Wave", core = true },
                                { spell = 408510, name = "Water Shield", note = "keep up" },
                            },
                            aoe = {
                                { spell = 408521, name = "Riptide" },
                                { spell = 1064, name = "Chain Heal", note = "on the Riptide target" },
                            },
                        },
                    },
                },
            },
        },
    },
}

ns.Rotations = rotations