-- Tests for the thank you addon: strangers are thanked by name from the
-- caster GUID, with the last name appended when regional unique names are in
-- use. Every test loads the addon fresh behind a fake client and restores the
-- real globals afterwards, even when an assertion fails.

local G = _G
local realIpairs = ipairs

local savedNames = {
    "print", "GetTime", "issecretvalue", "UnitGUID", "UnitNameFromGUID",
    "C_ChatInfo", "C_UnitAuras", "CreateFrame", "ipairs",
    "RegionalUniqueNamesEnabled", "Constants",
}

-- Fresh fakes and a fresh addon load per test. The body runs under pcall and
-- gets a client table with the addon namespace, the fake world and helpers to
-- drive it. The fakes read the client's mutable fields at call time, so the
-- body can reconfigure the world between events.
local function withClient(body)
    local saved = {}
    for _, name in ipairs(savedNames) do
        saved[name] = G[name]
    end

    local client = {}
    client.now = 1000
    client.names = {}
    client.group = {}
    client.emotes = {}
    client.printed = {}
    client.secrets = {}
    client.auras = {}
    client.casters = {}
    client.surnames = false
    client.restricted = false
    client.constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }

    G.print = function(line)
        client.printed[#client.printed + 1] = line
    end
    G.GetTime = function()
        return client.now
    end
    G.issecretvalue = function(value)
        return client.secrets[value] == true
    end
    G.UnitGUID = function(unit)
        if unit == "player" then return "Player-me" end
        return client.group[unit]
    end
    G.UnitNameFromGUID = function(guid)
        if client.nameFn then return client.nameFn(guid) end
        local entry = client.names[guid]
        if not entry then return nil, "" end
        return entry[1], entry[2] or ""
    end
    G.C_ChatInfo = {
        PerformEmote = function(token, target, suppressMoveError)
            assert(suppressMoveError == true)
            client.emotes[#client.emotes + 1] = token .. " " .. target
            return client.restricted
        end,
    }
    G.C_UnitAuras = {
        GetAuraDataByAuraInstanceID = function(unit, id)
            assert(unit == "player")
            return client.auras[id]
        end,
        GetAuraCasterGUID = function(unit, id)
            assert(unit == "player")
            if not client.auras[id] then error("invalid aura instance") end
            return client.casters[id]
        end,
    }
    G.CreateFrame = function()
        return {
            RegisterUnitEvent = function(_, event, unit)
                assert(event == "UNIT_AURA" and unit == "player")
            end,
            SetScript = function(_, _, fn)
                client.onEvent = fn
            end,
        }
    end
    G.ipairs = realIpairs
    G.RegionalUniqueNamesEnabled = function()
        return client.surnames
    end
    G.Constants = client.constants

    local addon = {}
    assert(loadfile("MehloThanks/Core.lua"))("MehloThanks", addon)
    client.ns = addon

    local nextID = 0
    -- A buff on the player from the given caster GUID; returns its aura data.
    function client.buff(guid, name)
        nextID = nextID + 1
        local aura = { auraInstanceID = nextID, isHelpful = true, name = name or "Power Word: Fortitude" }
        client.auras[nextID], client.casters[nextID] = aura, guid
        return aura
    end
    function client.stranger(guid, name, realm)
        client.names[guid] = { name, realm }
    end
    function client.added(aura)
        client.onEvent(nil, "UNIT_AURA", "player", { addedAuras = { aura } })
    end

    local ok, err = pcall(body, client)
    for _, name in ipairs(savedNames) do
        G[name] = saved[name]
    end
    if not ok then
        error(err, 0)
    end
end

local function survives(client, update, assert_eq, label)
    assert_eq(pcall(client.onEvent, nil, "UNIT_AURA", "player", update), true, label)
end

local function strangerWindow(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-1", "Brightmane")
        client.added(client.buff("Player-1"))
        assert_eq(client.emotes[1], "THANK Brightmane", "a stranger with no unit token is thanked by name from the caster GUID")
        client.added(client.buff("Player-1"))
        assert_eq(#client.emotes, 1, "the same stranger is not thanked again inside the window")
        client.now = client.now + client.ns.WINDOW
        client.added(client.buff("Player-1"))
        assert_eq(#client.emotes, 2, "the same stranger is thanked again after the window")
    end)
end

local function groupMembers(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-2", "Partyfriend")
        client.stranger("Player-3", "Raidfriend")
        client.group.party1, client.group.raid4 = "Player-2", "Player-3"
        client.added(client.buff("Player-2"))
        client.added(client.buff("Player-3"))
        assert_eq(#client.emotes, 0, "group members are not thanked")
    end)
end

local function hiddenGroupMember(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-4", "Maybegrouped")
        client.group.party2 = "Player-x"
        client.secrets["Player-x"] = true
        client.added(client.buff("Player-4"))
        assert_eq(#client.emotes, 0, "a hidden group member's GUID means no thanks, in case it is the caster")
    end)
end

local function ownBuff(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-me", "Me")
        client.added(client.buff("Player-me"))
        assert_eq(#client.emotes, 0, "my own buff is not thanked")
    end)
end

local function npcAndDebuff(_, assert_eq)
    withClient(function(client)
        client.added(client.buff("Creature-0-1-2"))
        client.added({ auraInstanceID = 999, isHelpful = false, name = "Weakened Soul" })
        client.casters[999] = "Player-5"
        client.stranger("Player-5", "Debuffer")
        assert_eq(#client.emotes, 0, "an NPC's buff or a debuff is not thanked")
    end)
end

local function secretAuraOrCaster(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-6", "Veiled")
        local veiled = client.buff("Player-6")
        client.secrets[client.casters[veiled.auraInstanceID]] = true
        client.added(veiled)
        local info = { addedAuras = { client.buff("Player-6") } }
        client.secrets[info] = true
        client.onEvent(nil, "UNIT_AURA", "player", info)
        assert_eq(#client.emotes, 0, "secret aura data or a secret caster is left alone")
        assert_eq(#client.printed, 0, "a hidden caster prints nothing")
    end)
end

local function fullUpdate(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-7", "Oldbuff")
        client.onEvent(nil, "UNIT_AURA", "player", { isFullUpdate = true, addedAuras = { client.buff("Player-7") } })
        assert_eq(#client.emotes, 0, "a full update replays old buffs and thanks no one")
    end)
end

local function rebuffUpdate(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-8", "Rebuffer")
        local rebuff = client.buff("Player-8")
        client.onEvent(nil, "UNIT_AURA", "player", { updatedAuraInstanceIDs = { rebuff.auraInstanceID, 4242 } })
        assert_eq(client.emotes[1], "THANK Rebuffer", "a rebuff arrives as an update and is thanked")
        assert_eq(#client.emotes, 1, "an aura gone before it is read is skipped without an error")
    end)
end

local function secretName(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-9", "Hiddenname")
        client.secrets["Hiddenname"] = true
        client.added(client.buff("Player-9"))
        assert_eq(#client.emotes, 0, "a secret name is never passed to the emote")
    end)
end

local function plainName(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-10", "Farwalker", "Otherrealm")
        client.added(client.buff("Player-10"))
        assert_eq(client.emotes[1], "THANK Farwalker", "the emote takes the plain name, without the realm")
    end)
end

local function emotePrintsNothing(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-11", "Kindsoul")
        client.added(client.buff("Player-11"))
        assert_eq(#client.printed, 0, "a thank prints nothing in chat")
        client.restricted = true
        client.stranger("Player-12", "Blocked")
        client.added(client.buff("Player-12"))
        assert_eq(#client.printed, 0, "a restricted emote prints nothing in chat")
    end)
end

-- In combat the client hides parts of the update itself, and testing or
-- reading a hidden part errors.
local function combatHiddenFlag(_, assert_eq)
    withClient(function(client)
        G.ipairs = function(list)
            assert(not client.secrets[list], "read a secret table")
            return realIpairs(list)
        end
        client.stranger("Player-13", "Combatbuffer")
        client.secrets[false] = true
        survives(client, { isFullUpdate = false, addedAuras = { client.buff("Player-13") } }, assert_eq, "a hidden full update flag is no error")
        assert_eq(#client.emotes, 0, "a hidden full update flag thanks no one, since the buffs may be old")
    end)
end

local function hiddenLists(_, assert_eq)
    withClient(function(client)
        G.ipairs = function(list)
            assert(not client.secrets[list], "read a secret table")
            return realIpairs(list)
        end
        local function hiddenList()
            local list = {}
            client.secrets[list] = true
            return list
        end
        survives(client, { isFullUpdate = false, addedAuras = hiddenList() }, assert_eq, "a hidden list of new buffs is not read")
        survives(client, { isFullUpdate = false, updatedAuraInstanceIDs = hiddenList() }, assert_eq, "a hidden list of updated buffs is not read")
    end)
end

local function hiddenAuraID(_, assert_eq)
    withClient(function(client)
        G.ipairs = function(list)
            assert(not client.secrets[list], "read a secret table")
            return realIpairs(list)
        end
        client.stranger("Player-14", "Hiddenid")
        local hiddenID = client.buff("Player-14").auraInstanceID
        client.secrets[hiddenID] = true
        local realGet = G.C_UnitAuras.GetAuraDataByAuraInstanceID
        G.C_UnitAuras.GetAuraDataByAuraInstanceID = function(unit, id)
            assert(not client.secrets[id], "looked up a secret id")
            return realGet(unit, id)
        end
        survives(client, { isFullUpdate = false, updatedAuraInstanceIDs = { hiddenID } }, assert_eq, "a hidden buff id is not looked up")
    end)
end

local function surnameAppended(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.stranger("Player-20", "Kind", "Heart")
        client.added(client.buff("Player-20"))
        assert_eq(client.emotes[1], "THANK Kind Heart", "a surname in use is appended after a space")
    end)
end

local function separatorConstant(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR = "+"
        client.stranger("Player-20", "Kind", "Heart")
        client.added(client.buff("Player-20"))
        assert_eq(client.emotes[1], "THANK Kind+Heart", "the separator constant is used, not a literal space")
    end)
end

local function emptyLastName(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.stranger("Player-20", "Kind", "")
        client.added(client.buff("Player-20"))
        assert_eq(client.emotes[1], "THANK Kind", "an empty last name leaves just the first name, with no error")
    end)
end

local function nilLastName(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.nameFn = function()
            return "Kind", nil
        end
        client.stranger("Player-20", "Kind", "Heart")
        client.added(client.buff("Player-20"))
        assert_eq(client.emotes[1], "THANK Kind", "a nil last name leaves just the first name, with no error")
    end)
end

local function secretLastName(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.secrets["Heart"] = true
        -- A userdata sentinel: concatenating it would error, so a pass over
        -- the last name cannot hide behind a comparison.
        local hidden = newproxy(true)
        client.secrets[hidden] = true
        client.names["Player-20"] = { "Kind", hidden }
        client.added(client.buff("Player-20"))
        assert_eq(client.emotes[1], "THANK Kind", "a secret last name is left out, with no error")
    end)
end

local function realmNotSurname(_, assert_eq)
    withClient(function(client)
        client.stranger("Player-21", "Farwalker", "Otherrealm")
        client.added(client.buff("Player-21"))
        assert_eq(client.emotes[1], "THANK Farwalker", "a realm is never taken for a last name")
    end)
end

local function fullNameFirstReturn(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.stranger("Player-22", "Kind Heart", "Heart")
        client.added(client.buff("Player-22"))
        assert_eq(client.emotes[1], "THANK Kind Heart", "a first return that already holds both names is not doubled")
    end)
end

local function nilRegionalFlag(_, assert_eq)
    withClient(function(client)
        G.RegionalUniqueNamesEnabled = nil
        client.stranger("Player-23", "Kind", "Heart")
        client.added(client.buff("Player-23"))
        assert_eq(client.emotes[1], "THANK Kind", "a client without regional unique names still thanks the plain name, with no error")
    end)
end

local function sameFirstNameDifferentSurnames(_, assert_eq)
    withClient(function(client)
        client.surnames = true
        client.stranger("Player-24", "Kind", "Heart")
        client.stranger("Player-25", "Kind", "Bloom")
        client.added(client.buff("Player-24"))
        client.added(client.buff("Player-25"))
        assert_eq(client.emotes[1], "THANK Kind Heart", "a stranger is thanked with their own full name")
        assert_eq(client.emotes[2], "THANK Kind Bloom", "a second stranger with the same first name gets their own last name")
    end)
end

local function hiddenOwnGUID(_, assert_eq)
    withClient(function(client)
        client.secrets["Player-me"] = true
        client.stranger("Player-30", "Someone")
        client.added(client.buff("Player-30"))
        assert_eq(#client.emotes, 0, "a hidden own GUID means no thanks, in case the buff is my own")
    end)
end

return {
    strangerWindow = strangerWindow,
    groupMembers = groupMembers,
    hiddenGroupMember = hiddenGroupMember,
    ownBuff = ownBuff,
    npcAndDebuff = npcAndDebuff,
    secretAuraOrCaster = secretAuraOrCaster,
    fullUpdate = fullUpdate,
    rebuffUpdate = rebuffUpdate,
    secretName = secretName,
    plainName = plainName,
    emotePrintsNothing = emotePrintsNothing,
    combatHiddenFlag = combatHiddenFlag,
    hiddenLists = hiddenLists,
    hiddenAuraID = hiddenAuraID,
    surnameAppended = surnameAppended,
    separatorConstant = separatorConstant,
    emptyLastName = emptyLastName,
    nilLastName = nilLastName,
    secretLastName = secretLastName,
    realmNotSurname = realmNotSurname,
    fullNameFirstReturn = fullNameFirstReturn,
    nilRegionalFlag = nilRegionalFlag,
    sameFirstNameDifferentSurnames = sameFirstNameDifferentSurnames,
    hiddenOwnGUID = hiddenOwnGUID,
}
