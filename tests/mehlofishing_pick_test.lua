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
}