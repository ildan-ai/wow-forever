local ns = ...

-- Formatting helpers for professions: age buckets, money strings, class
-- colors and painted character names. The module does not exist yet, so
-- every test fails until MehloSkills/ProfFormat.lua lands.

-- A fresh module per test, because nothing here should keep state but a
-- clean load keeps each test independent of the others.
local function loadFormat()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/ProfFormat.lua")
    assert(chunk, "cannot load MehloSkills/ProfFormat.lua")
    chunk("MehloSkills", ns2)
    local ProfFormat = ns2.ProfFormat
    assert(type(ProfFormat) == "table", "ProfFormat.lua did not define ns.ProfFormat")
    return ProfFormat
end

local tests = {}

-- Every bucket boundary in one place: the exact second each label flips
-- over, plus the negative distance that must still read as just now.
function tests.age_buckets(_, assert_eq)
    local pf = loadFormat()
    assert_eq(pf.Age(1000, 941), "just now", "59 seconds is just now")
    assert_eq(pf.Age(1000, 940), "1m ago", "60 seconds is 1m ago")
    assert_eq(pf.Age(1000, 1000 - 3599), "59m ago", "3599 seconds is 59m ago")
    assert_eq(pf.Age(1000, 1000 - 3600), "1h ago", "3600 seconds is 1h ago")
    assert_eq(pf.Age(1000, 1000 - 86399), "23h ago", "86399 seconds is 23h ago")
    assert_eq(pf.Age(1000, 1000 - 86400), "1d ago", "86400 seconds is 1d ago")
    assert_eq(pf.Age(1000, 1000 - 172800), "2d ago", "172800 seconds is 2d ago")
    assert_eq(pf.Age(1000, 1001), "just now", "a future seen time is just now")
end

-- Nil in, nil out: nothing numeric may reach the string builders.
function tests.age_bad_input(_, assert_eq)
    local pf = loadFormat()
    assert_eq(pf.Age(nil, 1000), nil, "a missing now gives nil")
    assert_eq(pf.Age(1000, nil), nil, "a missing seen gives nil")
    assert_eq(pf.Age("x", 1000), nil, "a string now gives nil")
    assert_eq(pf.Age(1000, {}), nil, "a table seen gives nil")
end

-- Copper split into gold, silver and copper parts, only the non-zero
-- ones, and the inputs that must give nil instead of a string.
function tests.money_parts(_, assert_eq)
    local pf = loadFormat()
    assert_eq(pf.Money(570), "5 |TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t 70 |TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
        "570 copper is five silver and seventy copper")
    assert_eq(pf.Money(10005), "1 |TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t 5 |TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
        "10005 copper is one gold and five copper, no silver part")
    assert_eq(pf.Money(100), "1 |TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
        "100 copper is one silver only")
    -- A positive amount rounds to the nearest copper, never below one.
    assert_eq(pf.Money(0.4), pf.Money(1), "0.4 rounds up to one copper")
    assert_eq(pf.Money(0.001), pf.Money(1), "0.001 still shows one copper")
    assert_eq(pf.Money(2.4), pf.Money(2), "2.4 rounds down to two")
    assert_eq(pf.Money(2.5), pf.Money(3), "2.5 rounds up to three")
    assert_eq(pf.Money(99.6), pf.Money(100), "99.6 rounds up to 100")
    assert_eq(pf.Money(1) ~= nil, true, "one copper has a money string")
    assert_eq(pf.Money(-0.4), nil, "a small negative amount gives nil")
    assert_eq(pf.Money(-5), nil, "a negative amount gives nil")
    assert_eq(pf.Money(0), nil, "zero gives nil because the floor is below one")
    assert_eq(pf.Money(0 / 0), nil, "nan gives nil")
    assert_eq(pf.Money(math.huge), nil, "infinity gives nil")
    assert_eq(pf.Money("5"), nil, "a string amount gives nil")
end

-- Paint wraps hex and text in the color escapes, and Grey and Red are
-- just Paint with fixed hexes. Bad inputs fall back to tostring or empty.
function tests.paint_and_grey_red(_, assert_eq)
    local pf = loadFormat()
    assert_eq(pf.Paint("ff7d0a", "hi"), "|cffff7d0ahi|r", "Paint wraps hex and text")
    assert_eq(pf.Grey("meh"), "|cff808080meh|r", "Grey paints with 808080")
    assert_eq(pf.Red("oom"), "|cffff4040oom|r", "Red paints with ff4040")
    assert_eq(pf.Paint("808080", 5), "|cff8080805|r", "a number text is tostringed")
    assert_eq(pf.Paint("808080", nil), "", "a nil text gives the empty string")
    assert_eq(pf.Paint(5, "hi"), "hi", "a non string hex gives the plain text")
end

-- The class token to hex table, including the unknown fallback.
function tests.class_hex_all(_, assert_eq)
    local pf = loadFormat()
    assert_eq(pf.ClassHex("WARRIOR"), "c79c6e", "warrior hex")
    assert_eq(pf.ClassHex("PALADIN"), "f58cba", "paladin hex")
    assert_eq(pf.ClassHex("HUNTER"), "abd473", "hunter hex")
    assert_eq(pf.ClassHex("ROGUE"), "fff569", "rogue hex")
    assert_eq(pf.ClassHex("PRIEST"), "ffffff", "priest hex")
    assert_eq(pf.ClassHex("SHAMAN"), "0070de", "shaman hex")
    assert_eq(pf.ClassHex("MAGE"), "69ccf0", "mage hex")
    assert_eq(pf.ClassHex("WARLOCK"), "9482c9", "warlock hex")
    assert_eq(pf.ClassHex("DRUID"), "ff7d0a", "druid hex")
    assert_eq(pf.ClassHex("MONK"), "ffffff", "an unknown class falls back to white")
    assert_eq(pf.ClassHex(nil), "ffffff", "a nil class falls back to white")
end

-- skillsDB wins over bagsDB, and junk of every shape gives nil instead
-- of an error.
function tests.class_of_order(_, assert_eq)
    local pf = loadFormat()
    local ctx = {
        skillsDB = { characters = { a = { class = "MAGE" } } },
        bagsDB = { characters = { a = { class = "WARRIOR" } } },
    }
    assert_eq(pf.ClassOf(ctx, "a"), "MAGE", "skillsDB wins when both dbs know the guid")
    local onlyBags = {
        skillsDB = { characters = {} },
        bagsDB = { characters = { a = { class = "WARRIOR" } } },
    }
    assert_eq(pf.ClassOf(onlyBags, "a"), "WARRIOR", "bagsDB is the fallback")
    local junk = { skillsDB = "x", bagsDB = 7 }
    assert_eq(pf.ClassOf(junk, "a"), nil, "non table dbs give nil")
    assert_eq(pf.ClassOf({ skillsDB = { characters = { a = 5 } } }, "a"), nil,
        "a non table record gives nil")
    assert_eq(pf.ClassOf({ skillsDB = { characters = { a = { class = 9 } } } }, "a"), nil,
        "a non string class gives nil")
    assert_eq(pf.ClassOf(nil, "a"), nil, "a nil ctx gives nil")
    assert_eq(pf.ClassOf({}, "a"), nil, "missing dbs give nil")
end

-- Who paints the display name in the class color with the suffix kept
-- inside the closing escape, and Unknown covers a missing record.
function tests.who_paints_name(_, assert_eq)
    local pf = loadFormat()
    local ctx = {
        skillsDB = { characters = { a = { class = "MAGE", name = "Nim", surname = "Bright" } } },
        bagsDB = { characters = {} },
    }
    assert_eq(pf.Who(ctx, "a"), "|cff69ccf0Nim Bright|r",
        "surname joins the name and the mage color is applied")
    assert_eq(pf.Who(ctx, "a", " (alts)"), "|cff69ccf0Nim Bright (alts)|r",
        "the suffix stays inside the paint")
    local bags = {
        skillsDB = { characters = {} },
        bagsDB = { characters = { b = { class = "DRUID", name = "Oak" } } },
    }
    assert_eq(pf.Who(bags, "b"), "|cffff7d0aOak|r",
        "a bagsDB only record still paints")
    assert_eq(pf.Who(nil, "a"), "|cffffffffUnknown|r",
        "a missing record is Unknown in the white fallback color")
    assert_eq(pf.Who({}, "a", "!"), "|cffffffffUnknown!|r",
        "missing dbs still give Unknown with the suffix")
end

-- NameOf: skillsDB first, then bagsDB, surname only when it is a
-- non-empty string, and Unknown when nothing is found.
function tests.name_of_fallbacks(_, assert_eq)
    local pf = loadFormat()
    local ctx = {
        skillsDB = { characters = { a = { name = "Nim", surname = "Bright" } } },
        bagsDB = { characters = { a = { name = "Other" } } },
    }
    assert_eq(pf.NameOf(ctx, "a"), "Nim Bright", "skillsDB wins and surname joins")
    local noSurname = { skillsDB = { characters = { a = { name = "Nim", surname = "" } } } }
    assert_eq(pf.NameOf(noSurname, "a"), "Nim", "an empty surname is skipped")
    local badSurname = { skillsDB = { characters = { a = { name = "Nim", surname = 5 } } } }
    assert_eq(pf.NameOf(badSurname, "a"), "Nim", "a non string surname is skipped")
    local noSurnameAtAll = { skillsDB = { characters = { a = { name = "Nim" } } } }
    assert_eq(pf.NameOf(noSurnameAtAll, "a"), "Nim", "a missing surname changes nothing")
    local bagsOnly = { bagsDB = { characters = { a = { name = "Oak" } } } }
    assert_eq(pf.NameOf(bagsOnly, "a"), "Oak", "bagsDB is the fallback")
    assert_eq(pf.NameOf(nil, "a"), "Unknown", "a nil ctx gives Unknown")
    assert_eq(pf.NameOf({}, "zzz"), "Unknown", "an unknown guid gives Unknown")
    assert_eq(pf.NameOf({ skillsDB = { characters = { a = { name = 5 } } } }, "a"), "Unknown",
        "a non string name falls through to Unknown")
end

-- Join is a plain table.concat with the comma separator.
function tests.join_list(_, assert_eq)
    local pf = loadFormat()
    assert_eq(pf.Join({ "a", "b", "c" }), "a, b, c", "three names join with comma and space")
    assert_eq(pf.Join({ "a" }), "a", "one name joins to itself")
    assert_eq(pf.Join({}), "", "an empty list joins to the empty string")
end

return tests
