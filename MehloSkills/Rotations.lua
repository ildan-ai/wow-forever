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

-- Tree order: Arcane=1, Fire=2, Frost=3. This order is from the in-game
-- check and may need updating after the first test.
local rotations = {
    strings = {
        -- Labels for the three Mage builds
        Arcane = "Arcane",
        Fire = "Fire",
        Frost = "Frost",
        -- Notes used in steps
        ["to finish"] = "to finish",
        ["when out of mana"] = "when out of mana",
        ["on Missile Barrage"] = "on Missile Barrage",
        ["x1 to x3"] = "x1 to x3",
        ["to open"] = "to open",
        ["on Arcane Wrath"] = "on Arcane Wrath",
        ["after the opener"] = "after the opener",
        ["at 3 Heating Up"] = "at 3 Heating Up",
        ["on cooldown"] = "on cooldown",
        ["on a frozen target"] = "on a frozen target",
        ["on Fingers of Frost"] = "on Fingers of Frost",
        ["at full Winter's Chill"] = "at full Winter's Chill",
        ["when safe"] = "when safe",
        ["keep up"] = "keep up",
        ["on long fights"] = "on long fights",
        ["on cooldown"] = "on cooldown",
    },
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
    },
}

ns.Rotations = rotations