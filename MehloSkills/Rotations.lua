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
                    -- unverified in game
                    -- Sources: WT, WGG, WH, MG, GF
                    {
                        from = 1,
                        to = 60,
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
                        -- Sources: WT, WGG, WH, GF
                        {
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
                        -- Sources: WT, WGG, WH, GF, MG, CC
                        {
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
                        -- Sources: WT, WGG, MG, CC, WH
                        {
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
                        -- Sources: WT, WGG, GF
                        {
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
                        -- Sources: WT, WH, MG
                        {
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
                        -- Sources: WT, WGG, MG, CC, WH
                        {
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
                        -- Sources: WT, WH, WGG, MG, GF
                        {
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
                        -- Sources: WGG, MG, CC, WH, WT
                        {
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
                    -- Sources: WT, WGG, MG, WH
                    {
                        from = 1,
                        to = 60,
                        single = {
                            { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                            { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                            { spell = 5171, name = "Slice and Dice", note = "keep up" },
                        },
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
                        -- Sources: WT, WGG, MG
                        {
                            from = 10,
                            to = 39,
                            single = {
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points", core = true },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                        },
                        -- unverified in game
                        -- Sources: WGG, CC, MG, WT, WH
                        {
                            from = 40,
                            to = 60,
                            single = {
                                { spell = nil, name = "Shank", note = "on cooldown, not near the Energy cap" }, -- id not collected yet
                                { spell = 14177, name = "Cold Blood", note = "before a 5 point Eviscerate" },
                                { spell = 2098, name = "Eviscerate", note = "at 4 to 5 combo points", core = true },
                                { spell = nil, name = "Mutilate", note = "to build", core = true }, -- id not collected yet
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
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
                        -- Sources: WT, WGG, WH, MG
                        {
                            from = 10,
                            to = 29,
                            single = {
                                { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                        },
                        -- unverified in game
                        -- Sources: WT, WGG, CC, WH, MG
                        {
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
                        -- Sources: WT, WGG, MG, CC, WH
                        {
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
                        -- Sources: WT, WGG, MG
                        {
                            from = 10,
                            to = 29,
                            single = {
                                { spell = 1752, name = "Sinister Strike", note = "to build", core = true },
                                { spell = 2098, name = "Eviscerate", note = "at 3 to 5 combo points" },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                        },
                        -- unverified in game
                        -- Sources: WT, WGG, MG, CC, WH
                        {
                            from = 30,
                            to = 60,
                            single = {
                                { spell = 1943, name = "Rupture", note = "keep up, at 5 combo points" },
                                { spell = 1316709, name = "Death Mark", note = "once your bleeds are up" },
                                { spell = 2098, name = "Eviscerate", note = "to spend spare combo points" },
                                { spell = 16511, name = "Hemorrhage", note = "to build", core = true },
                                { spell = 5171, name = "Slice and Dice", note = "keep up" },
                            },
                        },
                    },
                },
            },
        },
    },
}

ns.Rotations = rotations