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
-- views of the current character: the Bags view, the All view (its bag
-- sections are the Bags view's own groups), and the Bank view while the
-- bank is open. Strict == true checks because saved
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
    if ctx.view == "all" then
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

-- Client layer state: the host frame, one pool per bag, and the
-- buttons the latest Place left on screen.
local host = nil
local hostShown = false
local pools = {}
local active = {}

-- Strict == true: a missing or stubbed global counts as out of combat,
-- and only the boolean true counts as combat.
local function inCombat()
    return _G.InCombatLockdown and _G.InCombatLockdown() == true
end

-- The Blizzard ContainerFrameItemButtonTemplate creates the child
-- textures BattlepayItemTexture and NewItemTexture on every button and
-- shows them by default, so the store highlight would stay visible.
-- Blizzard's own bags hide both per refresh for an item that is not
-- new; the addon never calls the mixin's UpdateNewItem, so this helper
-- hides them instead. Hiding a child texture of a button the addon
-- created is allowed, including in combat.
local function hideNewItemTextures(button)
    local battlepay = button.BattlepayItemTexture
    if battlepay then
        battlepay:Hide()
    end
    local newTexture = button.NewItemTexture
    if newTexture then
        newTexture:Hide()
    end
end

-- The buttons come from the Blizzard template, so the whole client
-- layer only works when that mixin table exists.
function Secure.Available()
    return type(_G.ContainerFrameItemButtonMixin) == "table"
end

-- Flatten the bag plan into cells in list order. Junk entries are
-- skipped so a bad plan cannot break the whole view.
function Secure.Cells(bags)
    local cells = {}
    if type(bags) ~= "table" then
        return cells
    end
    for _, entry in ipairs(bags) do
        if type(entry) == "table" and type(entry.bag) == "number" then
            for slot = 1, Secure.PoolSize(entry.slots) do
                cells[#cells + 1] = { bag = entry.bag, slot = slot }
            end
        end
    end
    return cells
end

-- One host frame stretched over the parent, so pool buttons have a
-- single surface to live on and one Hide covers the whole view.
function Secure.Init(parent)
    if host then
        return host
    end
    -- The addon never creates frames for the secure view in combat: the
    -- host and the pools are built out of combat, and a later pass retries.
    if inCombat() then
        return nil
    end
    host = _G.CreateFrame("Frame", nil, parent)
    host:SetAllPoints(parent)
    host:Hide()
    return host
end

function Secure.HostShown()
    return hostShown
end

-- A template button learns its bag from GetParent():GetID() and its
-- slot from its own GetID(), so each bag gets one plain parent frame
-- carrying the bag id and each button carries the slot id.
function Secure.EnsurePool(bagID, slots)
    if not host or inCombat() then
        return 0
    end
    local pool = pools[bagID]
    if not pool then
        pool = { parent = _G.CreateFrame("Frame", nil, host), buttons = {} }
        pool.parent:SetID(bagID)
        pools[bagID] = pool
    end
    local created = Secure.NewButtons(#pool.buttons, slots)
    for _ = 1, created do
        local button = _G.CreateFrame("ItemButton", nil, pool.parent,
            "ContainerFrameItemButtonTemplate")
        button:SetID(#pool.buttons + 1)
        -- The template's XML fixes a frame level, which would sit behind the window once the window is raised; follow the bag parent instead.
        button:SetFrameLevel(pool.parent:GetFrameLevel() + 1)
        hideNewItemTextures(button)
        pool.buttons[#pool.buttons + 1] = button
    end
    return created
end

function Secure.PoolCount(bagID)
    local pool = pools[bagID]
    if not pool then
        return 0
    end
    return #pool.buttons
end

-- Anchoring and visibility are protected in combat, so Place and Hide
-- bail out before touching a single frame; filling stays legal.
function Secure.Place(cells, anchor, positionFn)
    if not host or inCombat() then
        return false
    end
    local placed = {}
    local now = {}
    for index, cell in ipairs(cells or {}) do
        local pool = pools[cell.bag]
        local button = pool and pool.buttons[cell.slot]
        if button then
            local x, y = positionFn(index)
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
            button:Show()
            placed[button] = true
            now[#now + 1] = { button = button, bag = cell.bag, slot = cell.slot }
        end
    end
    -- Buttons dropped from the view keep their old anchor, so they
    -- hide instead of lingering on screen.
    for _, entry in ipairs(active) do
        if not placed[entry.button] then
            entry.button:Hide()
        end
    end
    active = now
    host:Show()
    hostShown = true
    return true
end

function Secure.Hide()
    if not host or inCombat() then
        return false
    end
    host:Hide()
    hostShown = false
    return true
end

-- The cooldown sweep on a button's child frame: the addon fills the
-- Blizzard template's own buttons, which never set their cooldown, so
-- without this a used Hearthstone shows no shading. Only reads and the
-- template-allowed writes happen here; no Show, Hide, SetPoint or
-- CreateFrame, since this runs in combat.
function Secure.ShowCooldown(button, bag, slot)
    if not button or not button.Cooldown then
        return
    end
    local start, duration, enable = 0, 0, 0
    if bag ~= nil then
        local container = _G.C_Container
        if container and container.GetContainerItemCooldown then
            start, duration, enable =
                container.GetContainerItemCooldown(bag, slot)
        end
    end
    if _G.CooldownFrame_Set then
        _G.CooldownFrame_Set(button.Cooldown, start, duration, enable)
    end
    -- Like Blizzard's own bags: a cooldown that has not started (a potion
    -- used in combat) greys the icon instead of sweeping.
    local tint = duration > 0 and enable == 0 and 0.4 or 1
    if _G.SetItemButtonTextureVertexColor then
        _G.SetItemButtonTextureVertexColor(button, tint, tint, tint)
    end
end

-- Filling only writes texture, count, quality, desaturation and the
-- cooldown sweep into existing buttons, which the template allows during
-- combat, so this never checks the lockdown and never touches layout.
-- Filling also keeps the template's new-item and store-item highlight
-- textures hidden. The mixin does the rendering, so nothing here may
-- write the fields it reads.
function Secure.Fill(extra)
    local container = _G.C_Container
    local getInfo = container and container.GetContainerItemInfo
    local filled = 0
    for _, entry in ipairs(active) do
        filled = filled + 1
        local info = getInfo and getInfo(entry.bag, entry.slot)
        -- Each setter is optional so a client without it is skipped,
        -- not a hard error.
        if _G.SetItemButtonTexture then
            _G.SetItemButtonTexture(entry.button, info and info.iconFileID)
        end
        if _G.SetItemButtonQuality then
            _G.SetItemButtonQuality(entry.button, info and info.quality,
                info and info.hyperlink, false, info and info.isBound)
        end
        if _G.SetItemButtonCount then
            _G.SetItemButtonCount(entry.button, info and info.stackCount)
        end
        if _G.SetItemButtonDesaturated then
            _G.SetItemButtonDesaturated(entry.button, info and info.isLocked)
        end
        Secure.ShowCooldown(entry.button,
            info and entry.bag or nil, info and entry.slot or nil)
        hideNewItemTextures(entry.button)
        if extra then
            extra(entry.button, entry.bag, entry.slot, info)
        end
    end
    return filled
end
