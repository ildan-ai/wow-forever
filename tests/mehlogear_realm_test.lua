local _ = ...

-- Mehlo Gear's scan is what ties an alt to the realm and faction of
-- the character at the keyboard: only records that share both may be
-- judged as future owners of a hovered BoE. The saved values must also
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
-- time are enough for the identity parts; the realm and faction
-- functions are optional so tests can drop them.
local function identityApi(opts)
    opts = opts or {}
    return {
        UnitGUID = function() return opts.guid or "guid-me" end,
        UnitName = function() return "Sila", "Dawnvale" end,
        UnitClass = function() return "Rogue", "ROGUE" end,
        UnitLevel = function() return 40 end,
        time = function() return 500 end,
        GetRealmName = opts.realm,
        UnitFactionGroup = opts.faction,
    }
end

local tests = {}

function tests.ScanSavesRealmAndFaction(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi({
        realm = function() return "Moonrunner" end,
        faction = function() return "Alliance", "Alliance" end,
    })
    Scan.UpdateCharacter(db, api, { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.realm, "Moonrunner", "the realm is saved from GetRealmName")
    assert_eq(record.faction, "Alliance", "the faction is saved from UnitFactionGroup")
end

function tests.ScanSavesOnlyTheFirstFactionReturn(ns, assert_eq)
    -- UnitFactionGroup answers the English faction first and the
    -- localized name second; the record must hold the English one.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "Moonrunner" end,
        faction = function() return "Horde", "Horde" end,
    }), { identity = true })
    assert_eq(db.characters["guid-me"].faction, "Horde", "the first return is saved")
    db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "Moonrunner" end,
        faction = function() return "Horde", "Alliance" end,
    }), { identity = true })
    assert_eq(db.characters["guid-me"].faction, "Horde",
        "the localized second return is not saved")
end

function tests.ScanLeavesSavedRealmAndFactionOnBadAnswers(ns, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "Moonrunner" end,
        faction = function() return "Horde", "Horde" end,
    }), { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.realm, "Moonrunner", "the first read saved the realm")
    assert_eq(record.faction, "Horde", "the first read saved the faction")

    -- A number is not a realm name: the saved realm stays while a good
    -- faction read still lands.
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return 5 end,
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    assert_eq(record.realm, "Moonrunner", "a non-string realm answer is ignored")
    assert_eq(record.faction, "Alliance", "a good faction read still lands")

    -- A non-string faction answer works the same way.
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "Khaz Modan" end,
        faction = function() return 7 end,
    }), { identity = true })
    assert_eq(record.realm, "Khaz Modan", "a good realm read still lands")
    assert_eq(record.faction, "Alliance", "a non-string faction answer is ignored")

    -- A client without the functions says nothing at all.
    Scan.UpdateCharacter(db, identityApi({}), { identity = true })
    assert_eq(record.realm, "Khaz Modan", "a missing GetRealmName leaves the realm alone")
    assert_eq(record.faction, "Alliance", "a missing UnitFactionGroup leaves the faction alone")
end

function tests.ScanIgnoresEmptyRealmAndFaction(ns, assert_eq)
    -- An empty string is not a realm or a faction: the record keeps
    -- whatever good value it already had, or nothing at all.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "" end,
        faction = function() return "", "" end,
    }), { identity = true })
    local record = db.characters["guid-me"]
    assert_eq(record.realm, nil, "an empty realm answer saves nothing")
    assert_eq(record.faction, nil, "an empty faction answer saves nothing")

    -- A previously saved value survives an empty answer.
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "Moonrunner" end,
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    assert_eq(record.realm, "Moonrunner", "the good realm is saved first")
    assert_eq(record.faction, "Alliance", "the good faction is saved first")
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "" end,
        faction = function() return "", "" end,
    }), { identity = true })
    assert_eq(record.realm, "Moonrunner",
        "an empty realm answer leaves the saved realm alone")
    assert_eq(record.faction, "Alliance",
        "an empty faction answer leaves the saved faction alone")
end

function tests.EnsureDBDropsEmptyRealmAndFaction(ns, assert_eq)
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                realm = "", faction = "",
            },
            ["guid-alt"] = {
                guid = "guid-alt", name = "Umo", class = "MAGE",
                level = 20, lastSeen = 1,
                realm = "", faction = "Horde",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].realm, nil,
        "an empty realm is dropped by the sanitizer")
    assert_eq(fixed.characters["guid-me"].faction, nil,
        "an empty faction is dropped by the sanitizer")
    assert_eq(fixed.characters["guid-alt"].realm, nil,
        "an empty realm is dropped beside a good faction")
    assert_eq(fixed.characters["guid-alt"].faction, "Horde",
        "a string faction stays beside a dropped realm")
end

function tests.EnsureDBKeepsStringRealmAndFaction(ns, assert_eq)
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
    assert_eq(fixed.characters["guid-me"].realm, "Moonrunner",
        "a saved string realm survives the sanitizer")
    assert_eq(fixed.characters["guid-me"].faction, "Horde",
        "a saved string faction survives the sanitizer")
end

function tests.EnsureDBDropsNonStringRealmAndFaction(ns, assert_eq)
    local db = {
        characters = {
            ["guid-me"] = {
                guid = "guid-me", name = "Sila", class = "ROGUE",
                level = 40, lastSeen = 1,
                realm = 5, faction = {},
            },
            ["guid-alt"] = {
                guid = "guid-alt", name = "Umo", class = "MAGE",
                level = 20, lastSeen = 1,
                realm = true, faction = "Horde",
            },
        },
    }
    local fixed = Gear.EnsureDB(db)
    assert_eq(fixed.characters["guid-me"].realm, nil, "a numeric realm is dropped")
    assert_eq(fixed.characters["guid-me"].faction, nil, "a table faction is dropped")
    assert_eq(fixed.characters["guid-alt"].realm, nil, "a boolean realm is dropped")
    assert_eq(fixed.characters["guid-alt"].faction, "Horde",
        "a string faction stays beside a dropped realm")
end

function tests.ScanThenLoadKeepsTheRealm(ns, assert_eq)
    -- Round trip: what the scan saved must still be there after the
    -- sanitizer runs, so a saved string survives a reload.
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, identityApi({
        realm = function() return "Moonrunner" end,
        faction = function() return "Alliance", "Alliance" end,
    }), { identity = true })
    local fixed = Gear.EnsureDB(db)
    local record = fixed.characters["guid-me"]
    assert_eq(record.realm, "Moonrunner", "the scanned realm survives the load")
    assert_eq(record.faction, "Alliance", "the scanned faction survives the load")
end

return tests
