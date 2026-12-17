local _ = ...

-- Hover-line rendering tests for MehloGear/StashText.lua: the exact text
-- and colors of stash and craft candidate lines, including gain rounding,
-- carried phrasing, age notes, mats notes and junk filtering.

local gearNs = {}
local chunk = loadfile("MehloGear/StashText.lua")
assert(chunk, "cannot load MehloGear/StashText.lua")
chunk("MehloGear", gearNs)
local StashText = gearNs.StashText

local tests = {}

local GREEN = { r = 0, g = 0.8, b = 0 }
local GREY = { r = 0.6, g = 0.6, b = 0.6 }

-- Helper: check text and color of one rendered line against a palette entry.
local function checkLine(assert_eq, lines, i, text, color, label)
    assert_eq(#lines >= i, true, label .. " has at least " .. i .. " line(s)")
    assert_eq(lines[i].text, text, label .. " line " .. i .. " text")
    assert_eq(lines[i].r, color.r, label .. " line " .. i .. " red")
    assert_eq(lines[i].g, color.g, label .. " line " .. i .. " green")
    assert_eq(lines[i].b, color.b, label .. " line " .. i .. " blue")
end

-- The three worked examples from the spec, exact strings and green main lines.
function tests.WorkedExamples(_, assert_eq)
    local lines = StashText.Lines({
        { kind = "stash", itemID = 111, link = "[Chest]", gain = 0.08,
          holderName = "Bank Alt", place = "bank", carried = false },
    })
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - Bank Alt's bank, +8%", GREEN, "example 1")

    lines = StashText.Lines({
        { kind = "stash", itemID = 111, link = "[Chest]", gain = 0.08, atLevel = 22,
          holderName = "Bank Alt", place = "bank", carried = false },
    })
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - Bank Alt's bank, +8% at 22", GREEN, "example 2")

    lines = StashText.Lines({
        { kind = "stash", itemID = 111, link = "[Chest]", gain = nil,
          holderName = "Me", place = "bags", carried = true },
    })
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - already in your bags, for the empty slot",
        GREEN, "example 3")

    lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12,
          crafterName = "Tar", mats = nil },
    })
    checkLine(assert_eq, lines, 1,
        "Tar can make: [Vest] +12%", GREEN, "example craft")
end

-- Gain rounding: floor(gain * 100 + 0.5), with 100 and up meaning "far better".
function tests.GainRounding(_, assert_eq)
    local function gainText(gain)
        local lines = StashText.Lines({
            { kind = "stash", itemID = 1, link = "[Chest]", gain = gain,
              holderName = "Me", place = "bags", carried = true },
        })
        return lines[1].text
    end

    assert_eq(gainText(0.085),
        "Better in your stash: [Chest] - already in your bags, +9%",
        "0.085 rounds to 9")
    assert_eq(gainText(0.084),
        "Better in your stash: [Chest] - already in your bags, +8%",
        "0.084 rounds to 8")
    assert_eq(gainText(0.995),
        "Better in your stash: [Chest] - already in your bags, far better",
        "0.995 rounds to 100, far better")
    assert_eq(gainText(2.5),
        "Better in your stash: [Chest] - already in your bags, far better",
        "2.5 is far better")
    assert_eq(gainText(0),
        "Better in your stash: [Chest] - already in your bags, +0%",
        "zero gain shows +0%")
end

-- Carried candidates say "in your bank" / "already in your bags";
-- uncarried ones name the holder for both places.
function tests.CarriedVariants(_, assert_eq)
    local function stashLine(place, carried)
        local lines = StashText.Lines({
            { kind = "stash", itemID = 1, link = "[Chest]", gain = 0.05,
              holderName = "Bank Alt", place = place, carried = carried },
        })
        return lines[1].text
    end

    assert_eq(stashLine("bank", true),
        "Better in your stash: [Chest] - in your bank, +5%",
        "carried bank phrasing")
    assert_eq(stashLine("bags", true),
        "Better in your stash: [Chest] - already in your bags, +5%",
        "carried bags phrasing")
    assert_eq(stashLine("bank", false),
        "Better in your stash: [Chest] - Bank Alt's bank, +5%",
        "uncarried bank names the holder")
    assert_eq(stashLine("bags", false),
        "Better in your stash: [Chest] - Bank Alt's bags, +5%",
        "uncarried bags names the holder")
end

-- Age note appears only from one full day on, as a grey line right after
-- the main line; carried candidates still name their holder.
function tests.AgeNote(_, assert_eq)
    local function withAge(age)
        return StashText.Lines({
            { kind = "stash", itemID = 1, link = "[Chest]", gain = 0.05,
              holderName = "Bank Alt", place = "bank", carried = false, age = age },
        })
    end

    local lines = withAge(86399)
    assert_eq(#lines, 1, "one second short of a day: no note")
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - Bank Alt's bank, +5%", GREEN, "age 86399")

    lines = withAge(86400)
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - Bank Alt's bank, +5%", GREEN, "age 86400 main")
    checkLine(assert_eq, lines, 2,
        "Bank Alt last seen 1 day ago, bank may be older", GREY, "age 86400 note")

    lines = withAge(259200)
    assert_eq(lines[2].text,
        "Bank Alt last seen 3 days ago, bank may be older",
        "three days ago")

    assert_eq(#withAge(nil), 1, "nil age: no note")

    lines = StashText.Lines({
        { kind = "stash", itemID = 1, link = "[Chest]", gain = 0.05,
          holderName = "Tar", place = "bags", carried = true, age = 172800 },
    })
    checkLine(assert_eq, lines, 2,
        "Tar last seen 2 days ago, bank may be older", GREY, "carried note names holder")
end

function tests.BankScanNote(_, assert_eq)
    local function with(fields)
        local candidate = { kind = "stash", itemID = 1, link = "[Chest]", gain = 0.05,
            holderName = "Bank Alt", place = "bank", carried = false }
        for key, value in pairs(fields) do
            candidate[key] = value
        end
        return StashText.Lines({ candidate })
    end

    assert_eq(#with({ bankAge = 86399 }), 1, "one second short of a day: no scan note")
    checkLine(assert_eq, with({ bankAge = 86400 }), 2,
        "Bank Alt's bank seen 1 day ago", GREY, "one day scan note")
    checkLine(assert_eq, with({ bankAge = 259200 }), 2,
        "Bank Alt's bank seen 3 days ago", GREY, "three day scan note")
    -- The scan note replaces the last seen note, it does not stack on it.
    local both = with({ bankAge = 259200, age = 600000 })
    assert_eq(#both, 2, "scan note takes the place of the last seen note")
    assert_eq(both[2].text, "Bank Alt's bank seen 3 days ago", "scan note wins over last seen")
    -- A fresh scan under a day does not hide the old last seen note.
    checkLine(assert_eq, with({ bankAge = 100, age = 172800 }), 2,
        "Bank Alt last seen 2 days ago, bank may be older", GREY, "old note when scan is fresh")
    assert_eq(#with({}), 1, "no scan time and no age: no note")
end

-- Craft main lines with atLevel and with a nil gain.
function tests.CraftMainLines(_, assert_eq)
    local lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12, atLevel = 22,
          crafterName = "Tar" },
    })
    checkLine(assert_eq, lines, 1,
        "Tar can make: [Vest] +12% at 22", GREEN, "craft with atLevel")

    lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = nil,
          crafterName = "Tar" },
    })
    checkLine(assert_eq, lines, 1,
        "Tar can make: [Vest] for the empty slot", GREEN, "craft with nil gain")
end

-- Mats note: the spec's worked example, a two-group case, and crafts
-- with no mats at all; the note is grey.
function tests.MatsNote(_, assert_eq)
    local lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12,
          crafterName = "Tar", mats = {
            { id = 200, name = "Medium Leather", need = 6, have = 4,
              elsewhere = { { holderName = "Bank Alt", place = "bank", count = 2 } } },
            { id = 201, name = "item 201", need = 1, have = 0, elsewhere = {} },
        } },
    })
    checkLine(assert_eq, lines, 1,
        "Tar can make: [Vest] +12%", GREEN, "mats main line")
    checkLine(assert_eq, lines, 2,
        "mats: 4/6 Medium Leather (2 in Bank Alt's bank), 0/1 item 201",
        GREY, "mats worked example")

    lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12,
          crafterName = "Tar", mats = {
            { id = 300, name = "Iron Bar", need = 10, have = 9,
              elsewhere = {
                { holderName = "Bank Alt", place = "bank", count = 2 },
                { holderName = "Tar", place = "bags", count = 7 },
              } },
        } },
    })
    checkLine(assert_eq, lines, 2,
        "mats: 9/10 Iron Bar (2 in Bank Alt's bank, 7 in Tar's bags)",
        GREY, "two elsewhere groups")

    lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12,
          crafterName = "Tar", mats = {} },
    })
    assert_eq(#lines, 1, "empty mats: no note")

    lines = StashText.Lines({
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12,
          crafterName = "Tar", mats = nil },
    })
    assert_eq(#lines, 1, "nil mats: no note")
end

-- Missing link falls back to "item <itemID>" for both kinds.
function tests.MissingLinkFallback(_, assert_eq)
    local lines = StashText.Lines({
        { kind = "stash", itemID = 12345, link = nil, gain = 0.05,
          holderName = "Bank Alt", place = "bank", carried = false },
    })
    checkLine(assert_eq, lines, 1,
        "Better in your stash: item 12345 - Bank Alt's bank, +5%", GREEN, "stash fallback")

    lines = StashText.Lines({
        { kind = "craft", itemID = 12345, link = nil, gain = 0.05,
          crafterName = "Tar" },
    })
    checkLine(assert_eq, lines, 1,
        "Tar can make: item 12345 +5%", GREEN, "craft fallback")
end

-- Two candidates: the second's main line comes after the first's notes.
function tests.OrderTwoCandidates(_, assert_eq)
    local lines = StashText.Lines({
        { kind = "stash", itemID = 1, link = "[Chest]", gain = 0.05,
          holderName = "Bank Alt", place = "bank", carried = false, age = 86400 },
        { kind = "craft", itemID = 222, link = "[Vest]", gain = 0.12,
          crafterName = "Tar", mats = {
            { id = 200, name = "Medium Leather", need = 6, have = 4,
              elsewhere = { { holderName = "Bank Alt", place = "bank", count = 2 } } },
        } },
    })
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - Bank Alt's bank, +5%", GREEN, "order stash main")
    checkLine(assert_eq, lines, 2,
        "Bank Alt last seen 1 day ago, bank may be older", GREY, "order stash note")
    checkLine(assert_eq, lines, 3,
        "Tar can make: [Vest] +12%", GREEN, "order craft main")
    checkLine(assert_eq, lines, 4,
        "mats: 4/6 Medium Leather (2 in Bank Alt's bank)", GREY, "order craft mats")
end

-- Junk in and out: non-table candidates, non-table entries and unknown
-- kinds are skipped; the good candidate still renders.
function tests.JunkSkipped(_, assert_eq)
    assert_eq(#StashText.Lines(nil), 0, "nil candidates give no lines")
    assert_eq(#StashText.Lines("x"), 0, "string candidates give no lines")
    assert_eq(#StashText.Lines({}), 0, "empty candidates give no lines")

    local lines = StashText.Lines({
        "x",
        { kind = "gossip", holderName = "Bank Alt" },
        { kind = "stash", itemID = 1, link = "[Chest]", gain = 0.05,
          holderName = "Bank Alt", place = "bank", carried = false },
    })
    assert_eq(#lines, 1, "junk entries skipped, good one kept")
    checkLine(assert_eq, lines, 1,
        "Better in your stash: [Chest] - Bank Alt's bank, +5%", GREEN, "kept line")
end

return tests
