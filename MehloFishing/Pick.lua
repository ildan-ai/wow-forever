local _, ns = ...

local Pick = {}

-- Lures above the player's skill are NOT filtered because the client gives no
-- requirement for them; that filter is unverified and left out on purpose.

-- Build the list of lures the player carries, strongest first in the order of
-- Data.LURES. Each entry: { id, bonus, count, name, icon }. A lure whose name
-- is unknown is left out; the client has not cached it yet and a later
-- item-info event will bring it back. Returns an empty list when counts is
-- not a table or nameOf is not a function.
function Pick.Carried(counts, nameOf, iconOf)
    local list = {}
    if type(counts) ~= "table" or type(nameOf) ~= "function" then
        return list
    end
    for index = 1, #ns.Data.LURES do
        local lure = ns.Data.LURES[index]
        local count = counts[lure.id]
        if type(count) == "number" and count > 0 then
            local name = nameOf(lure.id)
            if type(name) == "string" and name ~= "" then
                local icon = nil
                if type(iconOf) == "function" then
                    icon = iconOf(lure.id)
                end
                list[#list + 1] = {
                    id = lure.id,
                    bonus = lure.bonus,
                    count = count,
                    name = name,
                    icon = icon,
                }
            end
        end
    end
    return list
end

-- Return the entry whose id equals pickedID, else the strongest (list[1]),
-- else nil. This is what moves the pick to the next strongest when a stack
-- runs out, because the gone lure is no longer in the list.
function Pick.Choose(list, pickedID)
    if type(list) ~= "table" then
        return nil
    end
    if pickedID ~= nil then
        for index = 1, #list do
            if list[index].id == pickedID then
                return list[index]
            end
        end
    end
    return list[1]
end

-- True when the picker should show an arrow: two or more kinds are carried.
function Pick.CanChoose(list)
    return type(list) == "table" and #list > 1
end

-- What the Pole row and the Lure row of the window show, as plain data. This
-- is the only place the states, notes and button states of the two rows are
-- decided, so the window code only paints. Colors stay out of the module: the
-- window paints a pole bonus above 0 and a lure in state "on" green and a
-- picker bonus grey, and it knows which fields to use for that.
--
-- Input m: poleWorn, poleID (the worn pole or the best in the bags), poleName,
-- poleIcon, poleBonus, lureOnID (the enchant item on the pole; nil when none,
-- -1 when an enchant is on but not recognised), lureOnName, lureOnIcon,
-- lureOnBonus, minutes (whole minutes left), carried (a Pick.Carried list),
-- picked (a Pick.Choose entry or nil), inCombat. Everything is optional.
function Pick.Rows(m)
    if type(m) ~= "table" then
        m = {}
    end
    local inCombat = m.inCombat == true
    local pole = {}
    if m.poleID == nil then
        -- Nothing anywhere: the window hides the equip button.
        pole.state = "none"
        pole.name = "No pole"
        pole.note = "None in your bags"
        pole.equip = "hidden"
    elseif m.poleWorn == true then
        pole.state = "worn"
        pole.icon = m.poleIcon
        pole.name = m.poleName or "Fishing Pole"
        pole.bonus = m.poleBonus
        pole.note = "Worn"
        pole.equip = "hidden"
    else
        -- Only in the bags: outside combat the fish key equips it too, so
        -- the button exists; in combat nothing can be equipped.
        pole.state = "bags"
        pole.icon = m.poleIcon
        pole.name = m.poleName or "Fishing Pole"
        pole.bonus = m.poleBonus
        if inCombat then
            pole.note = "In your bags. In combat."
            pole.equip = "disabled"
        else
            pole.note = "In your bags. The fish key also equips it."
            pole.equip = "enabled"
        end
    end

    local lure
    if m.lureOnID ~= nil then
        -- A lure is already on the pole, recognised or not; picking cannot
        -- run until it is used up or removed.
        lure = {
            state = "on",
            icon = m.lureOnIcon,
            name = m.lureOnName or "A lure",
            bonus = m.lureOnBonus,
            note = m.minutes and ("On the pole, ~" .. m.minutes .. " min left")
                or "On the pole",
            apply = "hidden",
        }
    elseif m.picked ~= nil then
        -- None on, one carried: the window paints the picker bonus grey, the
        -- apply button is live only with the pole on and out of combat.
        lure = {
            state = "pick",
            picker = {
                icon = m.picked.icon,
                name = m.picked.name,
                bonus = m.picked.bonus,
                count = m.picked.count,
                arrow = Pick.CanChoose(m.carried),
                enabled = not inCombat,
            },
            apply = (m.poleWorn == true and not inCombat) and "enabled" or "disabled",
            note = inCombat and "In combat. Equip and Apply return after the fight."
                or (m.poleWorn == true and "None on. Pick one, then Apply."
                    or "Equip the pole first."),
        }
    else
        lure = {
            state = "none",
            name = "None on",
            note = "None in your bags",
            apply = "hidden",
        }
    end

    return { pole = pole, lure = lure }
end

ns.Pick = Pick