local ns = ...

-- Load Data and Pick into a fresh namespace so the tests can exercise the
-- real lure data without touching the shared namespace the runner built.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local pickChunk = loadfile("MehloFishing/Pick.lua")
assert(pickChunk, "cannot load MehloFishing/Pick.lua")
pickChunk("MehloFishing", fish)
assert(type(fish.Pick) == "table", "Pick.lua did not define ns.Pick")

local Data = fish.Data
local Pick = fish.Pick

return {
    -- Carried returns strongest first with counts, names and icons.
    carried_returns_strongest_first = function(_, assert_eq)
        local list = Pick.Carried(
            { [6533] = 3, [6532] = 4 },
            function(id)
                if id == 6533 then return "Aquadynamic Fish Attractor" end
                if id == 6532 then return "Bright Baubles" end
                return nil
            end,
            function(id) return id * 10 end
        )
        assert_eq(#list, 2)
        assert_eq(list[1].id, 6533)
        assert_eq(list[1].bonus, 100)
        assert_eq(list[1].count, 3)
        assert_eq(list[1].name, "Aquadynamic Fish Attractor")
        assert_eq(list[1].icon, 65330)
        assert_eq(list[2].id, 6532)
        assert_eq(list[2].bonus, 75)
        assert_eq(list[2].count, 4)
        assert_eq(list[2].name, "Bright Baubles")
        assert_eq(list[2].icon, 65320)
    end,

    -- Carried leaves out a lure with count 0 and a lure with no name;
    -- returns {} for nil counts.
    carried_skips_zero_count_and_unknown_name = function(_, assert_eq)
        local list = Pick.Carried(
            { [6533] = 0, [6532] = 2 },
            function(id)
                -- 6533 has count 0 so its name never matters; 6532 has no
                -- name so it is left out too.
                return nil
            end
        )
        assert_eq(#list, 0)

        local empty = Pick.Carried(nil, function() return "x" end)
        assert_eq(type(empty), "table")
        assert_eq(#empty, 0)
    end,

    -- Carried keeps Data.LURES order when 7307 (75) and 6532 (75) are both
    -- carried. 7307 comes first in Data.LURES so it must come first.
    carried_preserves_lures_order = function(_, assert_eq)
        local list = Pick.Carried(
            { [7307] = 1, [6532] = 1 },
            function(id)
                if id == 7307 then return "Big Iron Hook" end
                if id == 6532 then return "Bright Baubles" end
                return nil
            end
        )
        assert_eq(#list, 2)
        assert_eq(list[1].id, 7307)
        assert_eq(list[2].id, 6532)
    end,

    -- Choose keeps a valid pick.
    choose_keeps_valid_pick = function(_, assert_eq)
        local list = Pick.Carried(
            { [6533] = 3, [6532] = 4 },
            function(id) return "Lure" .. id end
        )
        local entry = Pick.Choose(list, 6532)
        assert_eq(entry.id, 6532)
        assert_eq(entry.count, 4)
    end,

    -- Choose falls back to the strongest when the pick is gone or nil.
    choose_falls_back_to_strongest = function(_, assert_eq)
        local list = Pick.Carried(
            { [6533] = 3, [6532] = 4 },
            function(id) return "Lure" .. id end
        )
        -- Pick is gone: falls back to list[1] which is 6533.
        local gone = Pick.Choose(list, 9999)
        assert_eq(gone.id, 6533)
        -- nil pick: also falls back to list[1].
        local none = Pick.Choose(list, nil)
        assert_eq(none.id, 6533)
    end,

    -- Choose returns nil for an empty list.
    choose_nil_for_empty = function(_, assert_eq)
        local empty = Pick.Carried({}, function() return "x" end)
        assert_eq(Pick.Choose(empty, nil), nil)
        assert_eq(Pick.Choose(empty, 6533), nil)
    end,

    -- CanChoose false for 0 or 1 entries, true for 2.
    can_choose_threshold = function(_, assert_eq)
        local none = Pick.Carried({}, function() return "x" end)
        assert_eq(Pick.CanChoose(none), false)

        local one = Pick.Carried({ [6533] = 1 }, function(id) return "Lure" .. id end)
        assert_eq(Pick.CanChoose(one), false)

        local two = Pick.Carried(
            { [6533] = 1, [6532] = 1 },
            function(id) return "Lure" .. id end
        )
        assert_eq(Pick.CanChoose(two), true)
    end,

    -- Rows, pole row: worn pole, no pole anywhere, pole in the bags only.
    rows_pole_states = function(_, assert_eq)
        local worn = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            poleName = "Fishing Pole",
            poleIcon = 62560,
            poleBonus = 0,
        })
        assert_eq(worn.pole.state, "worn")
        assert_eq(worn.pole.name, "Fishing Pole")
        assert_eq(worn.pole.note, "Worn")
        assert_eq(worn.pole.equip, "hidden")

        local none = Pick.Rows({})
        assert_eq(none.pole.state, "none")
        assert_eq(none.pole.name, "No pole")
        assert_eq(none.pole.note, "None in your bags")
        assert_eq(none.pole.equip, "hidden")

        local bags = Pick.Rows({ poleID = 6256, poleBonus = 0 })
        assert_eq(bags.pole.state, "bags")
        assert_eq(bags.pole.equip, "enabled")
    end,

    -- Rows, lure row: the states "on", "pick" and "none" and the notes and
    -- buttons they carry.
    rows_lure_states = function(_, assert_eq)
        -- A lure on the pole hides the apply button; the minutes line only
        -- shows when minutes is known.
        local on = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            lureOnID = 6532,
            lureOnName = "Bright Baubles",
            lureOnBonus = 75,
            minutes = 2,
        })
        assert_eq(on.lure.state, "on")
        assert_eq(on.lure.name, "Bright Baubles")
        assert_eq(on.lure.note, "On the pole, ~2 min left")
        assert_eq(on.lure.apply, "hidden")

        local picked = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            carried = Pick.Carried({ [6533] = 3 }, function(id)
                return "Lure" .. id
            end),
            picked = { id = 6533, bonus = 100, count = 3, name = "Aquadynamic Fish Attractor", icon = 65330 },
        })
        assert_eq(picked.lure.state, "pick")
        assert_eq(picked.lure.apply, "enabled")
        assert_eq(picked.lure.note, "None on. Pick one, then Apply.")
        assert_eq(picked.lure.picker.bonus, 100)

        local none = Pick.Rows({ poleWorn = true, poleID = 6256 })
        assert_eq(none.lure.state, "none")
        assert_eq(none.lure.name, "None on")
        assert_eq(none.lure.note, "None in your bags")
        assert_eq(none.lure.apply, "hidden")
    end,

    -- Rows, pick row: the strongest carried lure is what is offered, the
    -- arrow only with two kinds, and the picker disabled while picking is
    -- locked by combat.
    rows_pick_presents_strongest = function(_, assert_eq)
        local carried = Pick.Carried(
            { [6533] = 3, [6532] = 4 },
            function(id)
                if id == 6533 then return "Aquadynamic Fish Attractor" end
                if id == 6532 then return "Bright Baubles" end
                return nil
            end
        )
        local picked = Pick.Choose(carried, nil)
        local out = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            carried = carried,
            picked = picked,
        })
        assert_eq(out.lure.state, "pick")
        assert_eq(out.lure.picker.name, "Aquadynamic Fish Attractor")
        assert_eq(out.lure.picker.count, 3)
        assert_eq(out.lure.picker.arrow, true)
        assert_eq(out.lure.apply, "enabled")

        -- Combat disables the picker itself and the apply button, and the
        -- note promises both return after the fight.
        local fighting = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            carried = carried,
            picked = picked,
            inCombat = true,
        })
        assert_eq(fighting.lure.picker.enabled, false)
        assert_eq(fighting.lure.apply, "disabled")
        assert_eq(fighting.lure.note, "In combat. Equip and Apply return after the fight.")
    end,

    -- Rows, pick row: one kind of lure carries no arrow.
    rows_pick_arrow_only_with_two_kinds = function(_, assert_eq)
        local carried = Pick.Carried(
            { [6533] = 3 },
            function(id) return "Lure" .. id end
        )
        local out = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            carried = carried,
            picked = Pick.Choose(carried, nil),
        })
        assert_eq(out.lure.state, "pick")
        assert_eq(out.lure.picker.arrow, false)
    end,

    -- Rows: a pole only in the bags, with lures carried, keeps the pick row
    -- alive but locks apply until the pole is on.
    rows_pole_in_bags_picks_disabled = function(_, assert_eq)
        local carried = Pick.Carried(
            { [6533] = 3, [6532] = 4 },
            function(id)
                if id == 6533 then return "Aquadynamic Fish Attractor" end
                if id == 6532 then return "Bright Baubles" end
                return nil
            end
        )
        local out = Pick.Rows({
            poleID = 6256,
            poleName = "Fishing Pole",
            poleBonus = 0,
            carried = carried,
            picked = Pick.Choose(carried, nil),
        })
        assert_eq(out.pole.state, "bags")
        assert_eq(out.pole.equip, "enabled")
        assert_eq(out.pole.note, "In your bags. The fish key also equips it.")
        assert_eq(out.lure.state, "pick")
        assert_eq(out.lure.picker.enabled, true)
        assert_eq(out.lure.apply, "disabled")
        assert_eq(out.lure.note, "Equip the pole first.")
    end,

    -- Rows: in combat with the pole in the bags, the pole button and the
    -- picker are disabled and the note says so.
    rows_in_combat_with_bags = function(_, assert_eq)
        local carried = Pick.Carried(
            { [6533] = 3 },
            function(id) return "Lure" .. id end
        )
        local out = Pick.Rows({
            poleID = 6256,
            poleName = "Fishing Pole",
            carried = carried,
            picked = Pick.Choose(carried, nil),
            inCombat = true,
        })
        assert_eq(out.pole.state, "bags")
        assert_eq(out.pole.equip, "disabled")
        assert_eq(out.pole.note, "In your bags. In combat.")
        assert_eq(out.lure.picker.enabled, false)
        assert_eq(out.lure.apply, "disabled")
        assert_eq(out.lure.note, "In combat. Equip and Apply return after the fight.")
    end,

    -- Rows: an enchant that is on but not recognised reads as "A lure" and
    -- shows no minutes line when minutes is unknown.
    rows_unrecognised_enchant = function(_, assert_eq)
        local out = Pick.Rows({
            poleWorn = true,
            poleID = 6256,
            lureOnID = -1,
        })
        assert_eq(out.lure.state, "on")
        assert_eq(out.lure.name, "A lure")
        assert_eq(out.lure.note, "On the pole")
        assert_eq(out.lure.apply, "hidden")
    end,
}