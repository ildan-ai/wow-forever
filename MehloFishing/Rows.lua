local _, ns = ...

local Rows = {}

-- Build the input table that Pick.Rows takes from the live view and env.
-- view: the Keys view (poleWorn, poleID, carried, picked).
-- env: the Core env (itemName(id), itemIcon(id), lureInfo()).
-- minutes: whole minutes left on the enchant, the caller computes it.
-- inCombat: boolean.
-- Any argument may be nil or lack a function; treated as absent, never errors.
function Rows.Input(view, env, minutes, inCombat)
    local m = {}

    local poleID = nil
    if view ~= nil and view.poleID ~= nil then
        poleID = view.poleID
        m.poleID = poleID
    end
    if view ~= nil then
        m.poleWorn = (view.poleWorn == true)
    else
        m.poleWorn = false
    end

    if poleID ~= nil then
        if env ~= nil and type(env.itemName) == "function" then
            m.poleName = env.itemName(poleID)
        end
        if env ~= nil and type(env.itemIcon) == "function" then
            m.poleIcon = env.itemIcon(poleID)
        end
        m.poleBonus = ns.Data.PoleBonus(poleID)
    end

    -- Lure info: call env.lureInfo() for enchantID and ms. When enchantID is
    -- not nil, map it through LURE_BY_ENCHANT; if the result is a number use
    -- it as lureOnID, else -1 for an unrecognised enchant. For a recognised id
    -- (> 0) also resolve name, icon and bonus. For -1 leave those nil.
    if env ~= nil and type(env.lureInfo) == "function" then
        local enchantID = env.lureInfo()
        if enchantID ~= nil then
            local mapped = ns.Data.LURE_BY_ENCHANT[enchantID]
            local lureOnID
            if type(mapped) == "number" then
                lureOnID = mapped
            else
                lureOnID = -1
            end
            m.lureOnID = lureOnID
            if lureOnID > 0 then
                if type(env.itemName) == "function" then
                    m.lureOnName = env.itemName(lureOnID)
                end
                if type(env.itemIcon) == "function" then
                    m.lureOnIcon = env.itemIcon(lureOnID)
                end
                m.lureOnBonus = ns.Data.LureBonus(lureOnID)
            end
        end
    end

    m.minutes = minutes
    if view ~= nil then
        m.carried = view.carried
        m.picked = view.picked
    end
    m.inCombat = (inCombat == true)

    return m
end

-- Build the model Pick.Rows would produce from the current state, without
-- touching any frame. Same arguments as Input.
function Rows.Model(view, env, minutes, inCombat)
    return ns.Pick.Rows(Rows.Input(view, env, minutes, inCombat))
end

ns.Rows = Rows