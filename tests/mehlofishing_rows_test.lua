local ns = ...

-- Load Data, Pick, and Rows into a fresh namespace so the tests exercise the
-- real data and module logic without touching the shared namespace.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local pickChunk = loadfile("MehloFishing/Pick.lua")
assert(pickChunk, "cannot load MehloFishing/Pick.lua")
pickChunk("MehloFishing", fish)
assert(type(fish.Pick) == "table", "Pick.lua did not define ns.Pick")

local rowsChunk = loadfile("MehloFishing/Rows.lua")
assert(rowsChunk, "cannot load MehloFishing/Rows.lua")
rowsChunk("MehloFishing", fish)
assert(type(fish.Rows) == "table", "Rows.lua did not define ns.Rows")

local Data = fish.Data
local Pick = fish.Pick
local Rows = fish.Rows

-- Fake env with itemName, itemIcon and lureInfo backed by real data values.
-- Each override replaces the default function for that key. To suppress a
-- function entirely, set the override to a function that returns nil.
local function makeEnv(overrides)
    overrides = overrides or {}
    local env = {}
    env.itemName = overrides.itemName or function(id)
        if id == 6256 then return "Fishing Pole" end
        if id == 6533 then return "Aquadynamic Fish Attractor" end
        if id == 6532 then return "Bright Baubles" end
        return nil
    end
    env.itemIcon = overrides.itemIcon or function(id)
        if id == 6256 then return 62560 end
        if id == 6533 then return 65330 end
        if id == 6532 then return 65320 end
        return nil
    end
    env.lureInfo = overrides.lureInfo or function()
        return nil, nil
    end
    return env
end

return {
    -- Test 1: pole worn, no lure, carried both lures.
    pole_worn_no_lure_carried = function(_, assert_eq)
        local env = makeEnv()
        local view = {
            poleWorn = true,
            poleID = 6256,
            carried = Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon),
            picked = nil,
        }
        -- Set picked to strongest after building the list.
        view.picked = Pick.Choose(view.carried, nil)

        local m = Rows.Input(view, env, nil, false)
        assert_eq(m.poleWorn, true)
        assert_eq(m.poleID, 6256)
        assert_eq(m.poleName, "Fishing Pole")
        assert_eq(m.poleIcon, 62560)
        assert_eq(m.poleBonus, 0)
        assert_eq(m.lureOnID, nil)

        local model = Rows.Model(view, env, nil, false)
        assert_eq(model.pole.state, "worn")
        assert_eq(model.lure.state, "pick")
        -- Strongest carried lure is 6533 (Aquadynamic Fish Attractor, bonus 100).
        assert_eq(model.lure.picker.name, "Aquadynamic Fish Attractor")
        assert_eq(model.lure.picker.bonus, 100)
    end,

    -- Test 2: lure on via enchant 265 (maps to 6532), 540000 ms, 9 minutes.
    lure_on_enchant_265 = function(_, assert_eq)
        local env = makeEnv({
            lureInfo = function()
                return 265, 540000
            end,
        })
        local view = { poleWorn = true, poleID = 6256 }

        local m = Rows.Input(view, env, 9, false)
        assert_eq(m.lureOnID, 6532)
        assert_eq(m.lureOnName, "Bright Baubles")
        assert_eq(m.lureOnIcon, 65320)
        assert_eq(m.lureOnBonus, 75)

        local model = Rows.Model(view, env, 9, false)
        assert_eq(model.lure.state, "on")
        assert_eq(model.lure.note, "On the pole, ~9 min left")
    end,

    -- Test 3: unknown enchant 99999 maps to -1, name stays nil, model shows
    -- "A lure" as the fallback name.
    unknown_enchant_99999 = function(_, assert_eq)
        local env = makeEnv({
            lureInfo = function()
                return 99999, nil
            end,
        })
        local view = { poleWorn = true, poleID = 6256 }

        local m = Rows.Input(view, env, nil, false)
        assert_eq(m.lureOnID, -1)
        assert_eq(m.lureOnName, nil)
        assert_eq(m.lureOnIcon, nil)
        assert_eq(m.lureOnBonus, nil)

        local model = Rows.Model(view, env, nil, false)
        assert_eq(model.lure.state, "on")
        assert_eq(model.lure.name, "A lure")
    end,

    -- Test 4: pole in bags only (not worn). Out of combat: equip enabled.
    -- In combat: equip disabled, lure picker enabled false.
    pole_in_bags_combat_toggle = function(_, assert_eq)
        local env = makeEnv()
        local view = {
            poleWorn = false,
            poleID = 6256,
            carried = Pick.Carried({ [6533] = 3 }, env.itemName, env.itemIcon),
        }
        view.picked = Pick.Choose(view.carried, nil)

        local model = Rows.Model(view, env, nil, false)
        assert_eq(model.pole.state, "bags")
        assert_eq(model.pole.equip, "enabled")
        assert_eq(model.lure.picker.enabled, true)

        local fighting = Rows.Model(view, env, nil, true)
        assert_eq(fighting.pole.equip, "disabled")
        assert_eq(fighting.lure.picker.enabled, false)
    end,

    -- Test 5: nothing carried, no pole: both rows state "none".
    nothing_carried_no_pole = function(_, assert_eq)
        local env = makeEnv()
        local view = {}

        local model = Rows.Model(view, env, nil, false)
        assert_eq(model.pole.state, "none")
        assert_eq(model.lure.state, "none")
    end,

    -- Test 6: nil view and nil env do not error and give pole.state "none".
    nil_view_nil_env = function(_, assert_eq)
        local model = Rows.Model(nil, nil, nil, nil)
        assert_eq(model.pole.state, "none")
        assert_eq(model.lure.state, "none")
    end,

    -- Test 7: env without itemIcon: poleIcon nil, no error.
    env_without_item_icon = function(_, assert_eq)
        -- Build an env with only itemName and lureInfo, no itemIcon.
        local env = {
            itemName = function(id)
                if id == 6256 then return "Fishing Pole" end
                return nil
            end,
            lureInfo = function()
                return nil, nil
            end,
        }
        local view = { poleWorn = true, poleID = 6256 }

        local m = Rows.Input(view, env, nil, false)
        assert_eq(m.poleIcon, nil)
        -- No error means we get here.
        local model = Rows.Model(view, env, nil, false)
        assert_eq(model.pole.state, "worn")
    end,
}