local _ = ...

-- Mehlo Gear's scan is what ties an alt to the faction of the
-- character at the keyboard: only records that share it may be judged
-- as future owners of a hovered BoE. The saved values must also
-- survive the sanitizer that runs on every load.
local savedCreateFrame = _G.CreateFrame
_G.CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function() end,
    }
end

local gearNs = {}
for _, file in ipairs({ "Data.lua", "Scan.lua" }) do
    local chunk = loadfile("MehloGear/" .. file)
    assert(chunk, "cannot load MehloGear/" .. file)
    chunk("MehloGear", gearNs)
end
_G.CreateFrame = savedCreateFrame

local Gear = gearNs.Gear
local Scan = gearNs.Scan
assert(type(Gear) == "table" and type(Gear.EnsureDB) == "function",
    "MehloGear did not define Gear.EnsureDB")
assert(type(Scan) == "table", "MehloGear did not define ns.Scan")

-- An identity-only api: UnitGUID, UnitName, UnitClass, UnitLevel and
-- time are enough for the identity parts; the faction function is
-- optional so tests can drop it.
local function identityApi(opts)
    opts = opts or {}
    return {
        UnitGUID = function() return opts.guid or "guid-me" end,
        UnitName = function() return "Sila", "Dawnvale" end,
        UnitClass = function() return "Rogue", "ROGUE" end,
        UnitLevel = function() return 40 end,
        time = function() return 500 end,
        UnitFactionGroup = opts.faction,
    }
end

local tests = {}

function tests.ScanSavesFaction(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({
        faction = function() return "Alliance", "Alliance" end,
    })
    Scan.UpdateCharacter(db, api, { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.faction, "Alliance", "the faction is saved from UnitFactionGroup")
end

function tests.ScanSavesOnlyTheFirstFactionReturn(ns, assert_eq)
    -- UnitFactionGroup answers the English faction first and the
    -- localized name second; the record must hold the English one.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Horde", "Horde" end,
    }), { identity = true })
    assert_eq(db.characters["guid-me"].faction, "Horde", "the first return is saved")
    db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Horde", "Alliance" end,
    }), { identity = true })
    assert_eq(db.characters["guid-me"].faction, "Horde",
        "the localized second return is not saved")
end

function tests.ScanLeavesSavedFactionOnBadAnswers(ns, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Horde", "Horde" end,
    }), { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.faction, "Horde", "the first read saved the faction")

    -- A number is not a faction name: the saved faction stays.
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return 7 end,
    }), { identity = true })
    assert_eq(record.faction, "Horde", "a non-string faction answer is ignored")

    -- A client without the function says nothing at all.
    Scan.UpdateCharacter(db, identityApi({}), { identity = true })
    assert_eq(record.faction, "Horde", "a missing UnitFactionGroup leaves the faction alone")
end

function tests.ScanIgnoresEmptyFaction(ns, assert_eq)
    -- An empty string is not a faction: the record keeps whatever
    -- good value it already had, or nothing at all.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "", "" end,
    }), { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.faction, nil, "an empty faction answer saves nothing")

    -- A previously saved value survives an empty answer.
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    assert_eq(record.faction, "Alliance", "the good faction is saved first")
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "", "" end,
    }), { identity = true })
    assert_eq(record.faction, "Alliance",
        "an empty faction answer leaves the saved faction alone")
end

function tests.ScanNoLongerSavesARealm(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({
        faction = function() return "Alliance", "Alliance" end,
    })
    api.GetRealmName = function() return "Moonrunner" end
    Scan.UpdateCharacter(db, api, { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.realm, nil, "GetRealmName is never read, so no realm is saved")
    assert_eq(record.faction, "Alliance", "the faction is still saved")
end

function tests.EnsureDBKeepsStringFaction(ns, assert_eq)
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                faction = "Horde",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].faction, "Horde",
        "a saved string faction survives the sanitizer")
end

function tests.EnsureDBDropsEmptyFaction(ns, assert_eq)
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                faction = "",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].faction, nil,
        "an empty faction is dropped by the sanitizer")
end

function tests.EnsureDBDropsNonStringFaction(ns, assert_eq)
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                faction = {},
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].faction, nil, "a table faction is dropped")
end

function tests.EnsureDBDropsAStoredRealm(ns, assert_eq)
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                realm = "Moonrunner", faction = "Horde",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].realm, nil,
        "a stored realm is dropped by the sanitizer")
    assert_eq(fixed.characters["guid-me"].faction, "Horde",
        "a string faction stays beside a dropped realm")
end

function tests.ScanThenLoadKeepsTheFaction(ns, assert_eq)
    -- Round trip: what the scan saved must still be there after the
    -- sanitizer runs, so a saved string survives a reload.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    local fixed = Gear.EnsureDB(db)
    local record = fixed.characters["guid-me"]
    assert_eq(record.faction, "Alliance", "the scanned faction survives the load")
end

function tests.ScanIgnoresWhitespaceFaction(ns, assert_eq)
    -- Whitespace-only strings are not a faction either: the record
    -- keeps whatever good value it had, or nothing at all.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "  ", "  " end,
    }), { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.faction, nil, "a two-space faction answer saves nothing")

    -- A previously saved "Alliance" survives a later whitespace answer.
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    assert_eq(record.faction, "Alliance", "the good faction is saved first")
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "  ", "  " end,
    }), { identity = true })
    assert_eq(record.faction, "Alliance",
        "a two-space answer leaves the saved faction alone")

    -- Also cover a tab character.
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    assert_eq(record.faction, "Alliance", "the good faction is saved first")
    Scan.UpdateCharacter(db, identityApi({
        faction = function() return "\t", "\t" end,
    }), { identity = true })
    assert_eq(record.faction, "Alliance",
        "a tab answer leaves the saved faction alone")
end

function tests.EnsureDBDropsWhitespaceFaction(ns, assert_eq)
    -- A record whose faction is only whitespace must be dropped by the
    -- sanitizer just like an empty string.
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                faction = "\t",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].faction, nil,
        "a tab-only faction is dropped by the sanitizer")

    db.characters["guid-me"].faction = " "
    fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].faction, nil,
        "a single-space faction is dropped by the sanitizer")

    -- A faction with surrounding whitespace is kept exactly as given.
    db.characters["guid-me"].faction = " Alliance "
    fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].faction, " Alliance ",
        "a faction with leading and trailing space is not trimmed")
end

return tests
