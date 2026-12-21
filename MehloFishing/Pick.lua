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

ns.Pick = Pick