local _, ns = ...

local Secure = {}
ns.Secure = Secure

-- Notes the plan returns so the window can explain why an action was
-- held back instead of silently doing nothing.
Secure.NOTE_COMBAT = "Bag actions return after combat"
Secure.NOTE_DEFER = "Views change after combat"

-- Pool size is capped so a corrupt or hostile count cannot demand a
-- button for every item in the game.
local MAX_SLOTS = 200

-- Group names map to Enum.BagIndex field names; the literals are the
-- fallback when the client does not provide the Enum.
local GROUP_FIELDS = {
    bags = { "Backpack", "Bag_1", "Bag_2", "Bag_3", "Bag_4" },
    reagent = { "ReagentBag" },
    keyring = { "Keyring" },
    bank = {
        "CharacterBankTab_1", "CharacterBankTab_2", "CharacterBankTab_3",
        "CharacterBankTab_4", "CharacterBankTab_5", "CharacterBankTab_6",
        "CharacterBankTab_7", "CharacterBankTab_8", "CharacterBankTab_9",
    },
}

local FIELD_FALLBACKS = {
    Backpack = 0,
    Bag_1 = 1,
    Bag_2 = 2,
    Bag_3 = 3,
    Bag_4 = 4,
    ReagentBag = 5,
    CharacterBankTab_1 = 6,
    CharacterBankTab_2 = 7,
    CharacterBankTab_3 = 8,
    CharacterBankTab_4 = 9,
    CharacterBankTab_5 = 10,
    CharacterBankTab_6 = 11,
    CharacterBankTab_7 = 12,
    CharacterBankTab_8 = 13,
    CharacterBankTab_9 = 14,
}

-- Pure: return a fresh list of bag ids for the group. Enum fields are
-- read here and not at load, so a test that stubs Enum later still
-- changes the result. Unknown groups yield an empty table.
function Secure.BagIDs(group)
    local fields = GROUP_FIELDS[group]
    if not fields then
        return {}
    end
    local bagIndex = _G.Enum and _G.Enum.BagIndex or nil
    local ids = {}
    for index = 1, #fields do
        local field = fields[index]
        local id
        if field == "Keyring" then
            -- The client can drop the keyring from the Enum, so its
            -- fallback is applied even when the table exists.
            id = (bagIndex and bagIndex.Keyring) or -1
        else
            id = (bagIndex and bagIndex[field]) or FIELD_FALLBACKS[field]
        end
        ids[#ids + 1] = id
    end
    return ids
end

-- Pure: decide what a button does. Secure handling only for the live
-- views of the current character. Strict == true checks because saved
-- or client values may be any type, so a truthy string or number must
-- not pass for the boolean it is not.
function Secure.ButtonKind(ctx)
    if type(ctx) ~= "table" then
        return "view"
    end
    if ctx.isCurrent ~= true then
        return "view"
    end
    if ctx.searching == true then
        return "view"
    end
    if ctx.view == "Bags" then
        return "secure"
    end
    if ctx.view == "Bank" and ctx.bankOpen == true then
        return "secure"
    end
    return "view"
end

-- Pure: the plan for one refresh. In combat the secure host must never
-- be shown, hidden or re-anchored, so the plan only fills existing
-- buttons or falls back to views, and it never asks for a change to
-- the host itself. Only the boolean true counts as in combat.
function Secure.Plan(kind, inCombat, hostShown)
    if inCombat ~= true then
        return kind, nil
    end
    if kind == "secure" then
        -- Filling buttons is allowed in combat; moving the host is not.
        if hostShown == true then
            return "fill", nil
        end
        return "view", Secure.NOTE_COMBAT
    end
    if hostShown == true then
        return "defer", Secure.NOTE_DEFER
    end
    return "view", nil
end

-- Pure: clamp a slot count into the pool range. Non-numbers and NaN
-- (slots ~= slots) mean no count at all, so the pool stays empty.
function Secure.PoolSize(slots)
    if type(slots) ~= "number" or slots ~= slots then
        return 0
    end
    if slots < 0 then
        return 0
    end
    if slots > MAX_SLOTS then
        return MAX_SLOTS
    end
    return math.floor(slots)
end

-- Pure: how many buttons to create. Both sides go through PoolSize so
-- bad input counts as an empty pool, and the pool only ever grows.
function Secure.NewButtons(have, want)
    have = Secure.PoolSize(have)
    want = Secure.PoolSize(want)
    if want > have then
        return want - have
    end
    return 0
end
