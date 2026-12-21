local ns = ...

-- Bar.lua owns the text and logic shown on the fishing bar. It reads the view
-- that Keys.Evaluate publishes and turns it into display strings. We load Data
-- and Bar into a fresh namespace so every test works against a clean module.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local barChunk = loadfile("MehloFishing/Bar.lua")
assert(barChunk, "cannot load MehloFishing/Bar.lua")
barChunk("MehloFishing", fish)
assert(type(fish.Bar) == "table", "Bar.lua did not define ns.Bar")

local Bar = fish.Bar

return {
    -- Bar.NextPress: equip with and without a pole name
    next_press_equip_with_pole_name = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "equip", poleID = 6256 }, true, "Fishing Pole"),
            "put on Fishing Pole"
        )
    end,

    next_press_equip_without_pole_name = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "equip", poleID = 6256 }, true, nil),
            "put on your Fishing Pole"
        )
    end,

    -- Bar.NextPress: cast, loot, wait
    next_press_cast = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "cast", poleWorn = true }, true, nil),
            "cast Fishing"
        )
    end,

    next_press_loot = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "loot", poleWorn = true }, true, nil),
            "loot the bobber"
        )
    end,

    next_press_wait = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "wait", poleWorn = true }, true, nil),
            "nothing yet (the target is not the bobber)"
        )
    end,

    -- Bar.NextPress: oneKeyOn=false
    next_press_one_key_off = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "equip", poleID = 6256 }, false, "Fishing Pole"),
            "nothing (the one key is off in Settings)"
        )
    end,

    -- Bar.NextPress: nil view
    next_press_nil_view = function(_, assert_eq)
        assert_eq(
            Bar.NextPress(nil, true, nil),
            "nothing (no Fishing Pole in your bags)"
        )
    end,

    -- Bar.NextPress: view with poleWorn true and unknown action
    next_press_pole_worn_unknown_action = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "somethingElse", poleWorn = true }, true, nil),
            "nothing"
        )
    end,

    -- Bar.NextPress: no pole (unknown action without poleWorn)
    next_press_no_pole_unknown_action = function(_, assert_eq)
        assert_eq(
            Bar.NextPress({ action = "somethingElse", poleWorn = false }, true, nil),
            "nothing (no Fishing Pole in your bags)"
        )
    end,

    -- Bar.KeyLine: nil, empty, one key, two keys
    key_line_nil = function(_, assert_eq)
        local text, isSet = Bar.KeyLine(nil)
        assert_eq(text, "not set")
        assert_eq(isSet, false)
    end,

    key_line_empty = function(_, assert_eq)
        local text, isSet = Bar.KeyLine({})
        assert_eq(text, "not set")
        assert_eq(isSet, false)
    end,

    key_line_one_key = function(_, assert_eq)
        local text, isSet = Bar.KeyLine({ "F1" })
        assert_eq(text, "F1")
        assert_eq(isSet, true)
    end,

    key_line_two_keys_joined_by_comma_space = function(_, assert_eq)
        local text, isSet = Bar.KeyLine({ "F1", "F2" })
        assert_eq(text, "F1, F2")
        assert_eq(isSet, true)
    end,

    -- Bar.KEY_HELP exact string
    key_help_exact = function(_, assert_eq)
        assert_eq(
            Bar.KEY_HELP,
            "Set it in Key Bindings under Mehlo Fishing. Pick a key you use for nothing else."
        )
    end,

    -- Bar.NextHint exact string
    next_hint_exact = function(_, assert_eq)
        assert_eq(Bar.NextHint(), "Changes as you fish: cast, then loot.")
    end,

    -- Bar.PoleLine: worn, in bags (with note), none
    pole_line_worn = function(_, assert_eq)
        local text, note = Bar.PoleLine({ poleWorn = true, poleID = 6256 }, "Fishing Pole")
        assert_eq(text, "Fishing Pole (on)")
        assert_eq(note, nil)
    end,

    pole_line_in_bags_with_note = function(_, assert_eq)
        local text, note = Bar.PoleLine({ poleWorn = false, poleID = 6256 }, "Fishing Pole")
        assert_eq(text, "Fishing Pole (in bags)")
        assert_eq(note, "The fish key equips it first.")
    end,

    pole_line_none = function(_, assert_eq)
        local text, note = Bar.PoleLine({ poleWorn = false }, "Fishing Pole")
        assert_eq(text, "none in bags")
        assert_eq(note, nil)
    end,

    -- Bar.LureLine: on pole, in bags with pole worn (button true) and pole not
    -- worn (button false), none; with the exact text "Nightcrawlers x5"
    lure_line_on_pole = function(_, assert_eq)
        local text, button = Bar.LureLine({ lureOn = true })
        assert_eq(text, "on the pole")
        assert_eq(button, false)
    end,

    lure_line_in_bags_with_pole_worn = function(_, assert_eq)
        local text, button = Bar.LureLine({
            lureID = 6530,
            lureName = "Nightcrawlers",
            lureCount = 5,
            poleWorn = true,
        })
        assert_eq(text, "Nightcrawlers x5")
        assert_eq(button, true)
    end,

    lure_line_in_bags_with_pole_not_worn = function(_, assert_eq)
        local text, button = Bar.LureLine({
            lureID = 6530,
            lureName = "Nightcrawlers",
            lureCount = 5,
            poleWorn = false,
        })
        assert_eq(text, "Nightcrawlers x5")
        assert_eq(button, false)
    end,

    lure_line_none = function(_, assert_eq)
        local text, button = Bar.LureLine({})
        assert_eq(text, "none in bags")
        assert_eq(button, false)
    end,

    -- Bar.TripText: 0, 1, 2, nil, negative, 2.9
    trip_text_zero = function(_, assert_eq)
        assert_eq(Bar.TripText(0), "0 fish")
    end,

    trip_text_one = function(_, assert_eq)
        assert_eq(Bar.TripText(1), "1 fish")
    end,

    trip_text_two = function(_, assert_eq)
        assert_eq(Bar.TripText(2), "2 fish")
    end,

    trip_text_nil = function(_, assert_eq)
        assert_eq(Bar.TripText(nil), "0 fish")
    end,

    trip_text_negative = function(_, assert_eq)
        assert_eq(Bar.TripText(-3), "0 fish")
    end,

    trip_text_float_truncates = function(_, assert_eq)
        assert_eq(Bar.TripText(2.9), "2 fish")
    end,

    -- Bar.FishingSkill: finds rank and max among other skills and headers;
    -- ignores a header named Fishing; missing API; throwing API; non-numeric
    -- ranks
    fishing_skill_finds_rank_and_max = function(_, assert_eq)
        local api = {
            GetNumSkillLines = function()
                return 5
            end,
            GetSkillLineInfo = function(index)
                if index == 1 then
                    -- A header (isHeader = true) named something else
                    return "Professions", true, nil, nil, nil, nil, nil
                elseif index == 2 then
                    -- Fishing as a regular skill line with numeric rank and max
                    return "Fishing", false, nil, 34, nil, nil, 75
                elseif index == 3 then
                    -- Another skill
                    return "Cooking", false, nil, 50, nil, nil, 300
                end
                return nil
            end,
        }
        local rank, maxRank = Bar.FishingSkill(api)
        assert_eq(rank, 34)
        assert_eq(maxRank, 75)
    end,

    fishing_skill_ignores_header_named_fishing = function(_, assert_eq)
        local api = {
            GetNumSkillLines = function()
                return 3
            end,
            GetSkillLineInfo = function(index)
                if index == 1 then
                    -- A header named "Fishing" (e.g. the profession category)
                    return "Fishing", true, nil, 999, nil, nil, 999
                elseif index == 2 then
                    -- The actual Fishing skill line
                    return "Fishing", false, nil, 42, nil, nil, 300
                end
                return nil
            end,
        }
        local rank, maxRank = Bar.FishingSkill(api)
        assert_eq(rank, 42)
        assert_eq(maxRank, 300)
    end,

    fishing_skill_missing_api = function(_, assert_eq)
        local rank, maxRank = Bar.FishingSkill({})
        assert_eq(rank, nil)
        assert_eq(maxRank, nil)
    end,

    fishing_skill_throwing_api = function(_, assert_eq)
        local api = {
            GetNumSkillLines = function()
                error("boom")
            end,
            GetSkillLineInfo = function()
                return nil
            end,
        }
        local rank, maxRank = Bar.FishingSkill(api)
        assert_eq(rank, nil)
        assert_eq(maxRank, nil)
    end,

    fishing_skill_non_numeric_ranks = function(_, assert_eq)
        local api = {
            GetNumSkillLines = function()
                return 1
            end,
            GetSkillLineInfo = function()
                return "Fishing", false, nil, "not a number", nil, nil, "also not"
            end,
        }
        local rank, maxRank = Bar.FishingSkill(api)
        assert_eq(rank, nil)
        assert_eq(maxRank, nil)
    end,

    -- Bar.FishingSkill: the sixth return of GetSkillLineInfo (the skill modifier,
    -- the bonus points from pole, lure and gear) becomes the third value; when it
    -- is not a number the third answer stays nil.
    fishing_skill_returns_the_modifier = function(_, assert_eq)
        local api = {
            GetNumSkillLines = function()
                return 1
            end,
            GetSkillLineInfo = function()
                return "Fishing", false, true, 34, 0, 25, 75
            end,
        }
        local rank, maxRank, modifier = Bar.FishingSkill(api)
        assert_eq(rank, 34)
        assert_eq(maxRank, 75)
        assert_eq(modifier, 25)

        local nonNumericApi = {
            GetNumSkillLines = function()
                return 1
            end,
            GetSkillLineInfo = function()
                return "Fishing", false, true, 34, 0, "no number", 75
            end,
        }
        _, _, modifier = Bar.FishingSkill(nonNumericApi)
        assert_eq(modifier, nil)
    end,

    -- Bar.EffectiveText: the total wrapped in green color codes; anything else
    -- shows nothing.
    effective_text_shows_the_total_in_green = function(_, assert_eq)
        assert_eq(Bar.EffectiveText(59), "Effective |cff1eff0059|r")
        assert_eq(Bar.EffectiveText(nil), "")
        assert_eq(Bar.EffectiveText("59"), "")
    end,

    -- Bar.MinutesLeft: rounds up to whole minutes, floors at one, and answers
    -- nil for missing or negative timers. Zero milliseconds still counts as one.
    minutes_left_rounds_up_and_floors_at_one = function(_, assert_eq)
        assert_eq(Bar.MinutesLeft(540000), 9)
        assert_eq(Bar.MinutesLeft(1), 1)
        assert_eq(Bar.MinutesLeft(0), 1)
        assert_eq(Bar.MinutesLeft(nil), nil)
        assert_eq(Bar.MinutesLeft(-5), nil)
    end,

    -- Bar.BreakdownText: base plus pole, then either ", no lure" or the lure
    -- bonus with its name and minutes inside parentheses when known.
    breakdown_text_cases = function(_, assert_eq)
        assert_eq(Bar.BreakdownText(34, 0, 0), "Skill 34, pole +0, no lure")
        assert_eq(Bar.BreakdownText(34, 0, 25, "Shiny Bauble", 9),
            "Skill 34, pole +0, lure +25 (Shiny Bauble, 9 min left)")
        assert_eq(Bar.BreakdownText(34, 0, 25, nil, 9),
            "Skill 34, pole +0, lure +25 (9 min left)")
        assert_eq(Bar.BreakdownText(34, 0, 25), "Skill 34, pole +0, lure +25")
        assert_eq(Bar.BreakdownText(34, nil, 0), "")
    end,

    -- Bar.SkillText: "Fishing 34/75" and ""
    skill_text_with_numbers = function(_, assert_eq)
        assert_eq(Bar.SkillText(34, 75), "Fishing 34/75")
    end,

    skill_text_missing_numbers = function(_, assert_eq)
        assert_eq(Bar.SkillText(nil, nil), "")
        assert_eq(Bar.SkillText("34", 75), "")
        assert_eq(Bar.SkillText(34, "75"), "")
    end,

    -- Bar.Anchor: rows that hang from the left keep TOPLEFT; "TOPRIGHT" rows
    -- measure x from the frame's right edge, so callers pass values <= 0.
    -- Checked with select because the function hands back exactly five values.
    anchor_left_rows_measure_from_the_left_and_right_rows_from_the_right = function(_, assert_eq)
        local frame = {}
        local a, b, c, d, e = Bar.Anchor(frame, "TOPRIGHT", -16, 36)
        local f, g, h, i, j = Bar.Anchor(frame, "TOPLEFT", 16, 36)
        assert_eq(select("#", Bar.Anchor(frame, "TOPRIGHT", -16, 36)), 5)
        assert_eq(a, "TOPRIGHT")
        assert_eq(b, frame)
        assert_eq(c, "TOPRIGHT")
        assert_eq(d, -16)
        assert_eq(e, -36)
        assert_eq(f, "TOPLEFT")
        assert_eq(g, frame)
        assert_eq(h, "TOPLEFT")
        assert_eq(i, 16)
        assert_eq(j, -36)
    end,

    -- Bar.ClampSize: bad inputs fall back to the defaults, then clamp into the
    -- resize limits, rounding halves up.
    clamp_size_bad_inputs_give_defaults = function(_, assert_eq)
        local w, h = Bar.ClampSize(nil, nil)
        assert_eq(w, Bar.WIDTH)
        assert_eq(h, Bar.HEIGHT)
        w, h = Bar.ClampSize("x", "y")
        assert_eq(w, Bar.WIDTH)
        assert_eq(h, Bar.HEIGHT)
        -- An infinite size is not a usable measurement either, so it too
        -- falls back to the defaults instead of clamping into the limits.
        w, h = Bar.ClampSize(math.huge, math.huge)
        assert_eq(w, Bar.WIDTH)
        assert_eq(h, Bar.HEIGHT)
        w, h = Bar.ClampSize(0 / 0, 0 / 0) -- NaN falls back to the defaults
        assert_eq(w, Bar.WIDTH)
        assert_eq(h, Bar.HEIGHT)
        w, h = Bar.ClampSize(0, 0)
        assert_eq(w, Bar.MIN_WIDTH)
        assert_eq(h, Bar.MIN_HEIGHT)
    end,

    clamp_size_clamps_low_and_high = function(_, assert_eq)
        local w, h = Bar.ClampSize(10, 10)
        assert_eq(w, Bar.MIN_WIDTH)
        assert_eq(h, Bar.MIN_HEIGHT)
        w, h = Bar.ClampSize(9999, 9999)
        assert_eq(w, Bar.MAX_WIDTH)
        assert_eq(h, Bar.MAX_HEIGHT)
    end,

    clamp_size_rounds_to_nearest_integer = function(_, assert_eq)
        local w, h = Bar.ClampSize(400.4, 400.6)
        assert_eq(w, 400)
        assert_eq(h, 401)
        -- Passthrough of whole numbers.
        w, h = Bar.ClampSize(400, 400)
        assert_eq(w, 400)
        assert_eq(h, 400)
    end,

    -- Bar.WrapWidth: room left of the 16-pixel right margin, floored at 40.
    wrap_width_measures_inside_the_right_margin = function(_, assert_eq)
        assert_eq(Bar.WrapWidth(330, 62), 252)
        assert_eq(Bar.WrapWidth(100, 62), 40)
        assert_eq(Bar.WrapWidth(nil, 62), 40)
    end,

    -- The size constants: HEIGHT doubles as MIN_HEIGHT and WIDTH sits between
    -- the width bounds.
    size_constants_are_ordered = function(_, assert_eq)
        assert_eq(Bar.MIN_HEIGHT, Bar.HEIGHT)
        assert(Bar.MIN_WIDTH <= Bar.WIDTH and Bar.WIDTH <= Bar.MAX_WIDTH)
    end,

    -- Bar.PlacementRecord: valid and invalid
    placement_record_valid = function(_, assert_eq)
        local record = Bar.PlacementRecord("CENTER", "CENTER", 100, 200)
        assert_eq(type(record), "table")
        assert_eq(record.point, "CENTER")
        assert_eq(record.relPoint, "CENTER")
        assert_eq(record.x, 100)
        assert_eq(record.y, 200)
    end,

    placement_record_invalid_missing_point = function(_, assert_eq)
        local record = Bar.PlacementRecord(nil, "CENTER", 100, 200)
        assert_eq(record, nil)
    end,

    placement_record_invalid_missing_rel_point = function(_, assert_eq)
        local record = Bar.PlacementRecord("CENTER", nil, 100, 200)
        assert_eq(record, nil)
    end,

    placement_record_invalid_non_numeric_x = function(_, assert_eq)
        local record = Bar.PlacementRecord("CENTER", "CENTER", "100", 200)
        assert_eq(record, nil)
    end,

    placement_record_invalid_non_numeric_y = function(_, assert_eq)
        local record = Bar.PlacementRecord("CENTER", "CENTER", 100, "200")
        assert_eq(record, nil)
    end,

    -- The fixed layout's lowest row ("This trip") sits at y 304 and a row needs
    -- about 40 pixels of room above the frame's bottom border, so the bar must
    -- be at least 344 tall; the shipped size is 356. The width stays at 330.
    frame_is_tall_enough_for_the_lowest_row = function(_, assert_eq)
        assert(Bar.HEIGHT >= 304 + 40,
            "Bar.HEIGHT must leave room for the row at y 304 plus ~40px of space above the bottom border")
        assert_eq(Bar.WIDTH, 330)
    end,
}