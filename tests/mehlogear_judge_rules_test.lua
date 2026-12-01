local _ = ...

-- Stat judge rules, part B: item spells and effect lines, unknown stat keys, stat line matching, weapon speed bands, two-handers, off hands, rings and empty slots, dual wield, and the old gates.

local F = loadfile("tests/mehlogear_fixture.lua")()
local tests = {}

local near = function(a, b)
    return math.abs(a - b) < 1e-6
end

-- Key short names, matching the weights test convention.
local S = {
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
    SPI = "ITEM_MOD_SPIRIT_SHORT",
    ARMOR = "RESISTANCE0_NAME",
    DPS = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
    AP = "ITEM_MOD_ATTACK_POWER_SHORT",
    SP = "ITEM_MOD_SPELL_POWER_SHORT",
}

-- Default chest candidate: leather (classID 4, subclassID 2).
local DEFAULT_CAND = {
    itemID = 9002, link = "[Cand]", itemLevel = 20,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2,
}

-- Default worn chest slot.
local WORN_SLOT = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }

-- Build a link -> item spec table for the fixture's api with one worn
-- item keyed "[Worn]" and one candidate keyed "[Cand]".
local function itemsFor(wornStats, wornExtra, candStats, candExtra)
    local items = {}

    local wornSpec = { stats = wornStats }
    if wornExtra then
        for k, v in pairs(wornExtra) do
            wornSpec[k] = v
        end
    end
    items["[Worn]"] = wornSpec

    local candSpec = { stats = candStats }
    if candExtra then
        for k, v in pairs(candExtra) do
            candSpec[k] = v
        end
    end
    items["[Cand]"] = candSpec

    return items
end

-- Build a candidate item table that merges DEFAULT_CAND with overrides.
local function cand(overrides)
    local item = {}
    for k, v in pairs(DEFAULT_CAND) do
        item[k] = v
    end
    if overrides then
        for k, v in pairs(overrides) do
            item[k] = v
        end
    end
    return item
end

-- 10: JudgeItemSpells
-- Some cases that were silent are now low confidence with an ignored reason.
function tests.JudgeItemSpells(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- (a) AP 20 with spell "Equip effect": Equip line matches the known key.
    local result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.AP] = 20 }, { spell = "Equip effect" }),
        cand())
    assert_eq(type(result), "table", "10a: verdict is a table")
    assert_eq(result.verdict, "upgrade", "10a: upgrade")
    assert_eq(result.source, "stats", "10a: source is stats")

    -- (b) AGI 5 with spell "Proc": no Equip line, the spell is unexplained.
    -- Now low confidence, ignores the spell effect.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, { spell = "Proc" }),
        cand())
    assert_eq(type(result), "table", "10b: verdict is a table")
    assert_eq(result.verdict, "upgrade", "10b: upgrade")
    assert_eq(result.confidence, "low", "10b: low confidence")
    local found, _ = string.find(tostring(result.reason), "Ignores the Proc effect")
    assert_eq(found ~= nil, true,
        "10b: reason contains Ignores the Proc effect, got " .. tostring(result.reason))

    -- (c) AGI 5 with extra Use line and spell set: now low, Ignores a Use effect.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { spell = "Equip effect", extra = { "Use: Restores 10 health." } }),
        cand())
    assert_eq(type(result), "table", "10c: verdict is a table")
    assert_eq(result.verdict, "upgrade", "10c: upgrade")
    assert_eq(result.confidence, "low", "10c: low confidence")
    local foundC, _ = string.find(tostring(result.reason), "Ignores a Use effect")
    assert_eq(foundC ~= nil, true,
        "10c: reason contains Ignores a Use effect, got " .. tostring(result.reason))

    -- (d) extra Chance on hit line and spell set: now low, Ignores a proc effect.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { spell = "Equip effect",
                   extra = { "Chance on hit: Wounds the target." } }),
        cand())
    assert_eq(type(result), "table", "10d: verdict is a table")
    assert_eq(result.verdict, "upgrade", "10d: upgrade")
    assert_eq(result.confidence, "low", "10d: low confidence")
    local foundD, _ = string.find(tostring(result.reason), "Ignores a proc effect")
    assert_eq(foundD ~= nil, true,
        "10d: reason contains Ignores a proc effect, got " .. tostring(result.reason))

    -- (e) explicit lines with "Equip: Makes you happy." and spell set.
    -- Now low, Ignores an Equip effect.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { spell = "Equip effect",
                   lines = { { left = "Cand" }, { left = "+5 Agility" },
                             { left = "Equip: Makes you happy." } } }),
        cand())
    assert_eq(type(result), "table", "10e: verdict is a table")
    assert_eq(result.verdict, "upgrade", "10e: upgrade")
    assert_eq(result.confidence, "low", "10e: low confidence")
    local foundE, _ = string.find(tostring(result.reason), "Ignores an Equip effect")
    assert_eq(foundE ~= nil, true,
        "10e: reason contains Ignores an Equip effect, got " .. tostring(result.reason))

    -- Same lines but api has no GetItemSpell (spec without spell key).
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { lines = { { left = "Cand" }, { left = "+5 Agility" },
                             { left = "Equip: Makes you happy." } } }),
        cand())
    assert_eq(type(result), "table", "10e: no-spell verdict is a table")
    assert_eq(result.verdict, "upgrade", "10e: no-spell upgrade")
    assert_eq(result.confidence, "low", "10e: no-spell low confidence")
    local foundENo, _ = string.find(tostring(result.reason), "Ignores an Equip effect")
    assert_eq(foundENo ~= nil, true,
        "10e: no-spell reason contains Ignores an Equip effect, got " .. tostring(result.reason))

    -- (f) AP 20 but explicit lines say "Equip: +25 Attack Power.".
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AP] = 20 },
                 { spell = "Equip effect",
                   lines = { { left = "Cand" },
                             { left = "Equip: +25 Attack Power." } } }),
        cand())
    assert_eq(result, nil, "10f: nil for mismatched Equip line value")

    -- (g) apiOpts noLines = true and cand has a spell: nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.AP] = 20 }, { spell = "Equip effect" }),
        cand(), { noLines = true })
    assert_eq(result, nil, "10g: nil when lines unavailable and cand has spell")

    -- (h) noLines and no spell on either item: no verdict (no tooltip data).
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand(), { noLines = true })
    assert_eq(result, nil, "10h: nil when lines unavailable")

    -- (i) apiOpts noSpell = true: upgrade for (a).
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.AP] = 20 }, { spell = "Equip effect" }),
        cand(), { noSpell = true })
    assert_eq(type(result), "table", "10i(a): verdict is a table")
    assert_eq(result.verdict, "upgrade", "10i(a): upgrade")
    assert_eq(result.source, "stats", "10i(a): source is stats")

    -- noSpell = true with unexplained Equip line: now low.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { spell = "Equip effect",
                   lines = { { left = "Cand" }, { left = "+5 Agility" },
                             { left = "Equip: Makes you happy." } } }),
        cand(), { noSpell = true })
    assert_eq(type(result), "table", "10i: noSpell verdict is a table")
    assert_eq(result.verdict, "upgrade", "10i: noSpell upgrade")
    assert_eq(result.confidence, "low", "10i: noSpell low confidence")
    local foundINo, _ = string.find(tostring(result.reason), "Ignores an Equip effect")
    assert_eq(foundINo ~= nil, true,
        "10i: noSpell reason contains Ignores an Equip effect, got " .. tostring(result.reason))

    -- noSpell = true and noLines = true: nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.AP] = 20 }, { spell = "Equip effect" }),
        cand(), { noSpell = true, noLines = true })
    assert_eq(result, nil, "10i: nil when both noSpell and noLines")
end

-- 10j: JudgeEquipAttackPowerShort
function tests.JudgeEquipAttackPowerShort(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- Tooltip line "Equip: +4 Attack Power." with stats AP=4: explained,
    -- no early false from the Equip check.
    local result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.AP] = 4 },
                 { spell = "Equip effect",
                   lines = { { left = "Cand" }, { left = "+5 Agility" },
                             { left = "Equip: +4 Attack Power." } } }),
        cand())
    assert_eq(type(result), "table", "10j: AP short line verdict is a table")
    assert_eq(result.verdict, "upgrade", "10j: AP short line upgrade")
    assert_eq(result.source, "stats", "10j: AP short line source is stats")

    -- Same line but stats have AP=5: mismatch, nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.AP] = 5 },
                 { spell = "Equip effect",
                   lines = { { left = "Cand" }, { left = "+5 Agility" },
                             { left = "Equip: +4 Attack Power." } } }),
        cand())
    assert_eq(result, nil, "10j: AP short line mismatch nil")
end

-- 11: JudgeUnknownStatKeysAreLow
-- Unknown stat keys now produce a low confidence verdict instead of nil.
function tests.JudgeUnknownStatKeysAreLow(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- Cand with an unknown key: now low.
    local result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, ITEM_MOD_FOOBAR_SHORT = 3 }, nil),
        cand())
    assert_eq(type(result), "table", "11: cand with unknown key returns a table")
    assert_eq(result.verdict, "upgrade", "11: candidate upgrade")
    assert_eq(result.confidence, "low", "11: low confidence")
    local found, _ = string.find(tostring(result.reason), "Ignores")
    assert_eq(found ~= nil, true,
        "11: reason contains Ignores, got " .. tostring(result.reason))

    -- Worn with an unknown key: now low.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40, ITEM_MOD_FOOBAR_SHORT = 3 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand())
    assert_eq(type(result), "table", "11: worn with unknown key returns a table")
    assert_eq(result.verdict, "upgrade", "11: worn upgrade")
    assert_eq(result.confidence, "low", "11: worn low confidence")
    local foundW, _ = string.find(tostring(result.reason), "Ignores")
    assert_eq(foundW ~= nil, true,
        "11: worn reason contains Ignores, got " .. tostring(result.reason))

    -- Known key with weight 0 (SP for rogue) with Equip line and spell:
    -- still judged.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.SP] = 6 },
                 { spell = "Equip effect" }),
        cand())
    -- Rogue default: AGI 1.4, SP 0 (weight 0), ARMOR 0.02
    -- cand score: 5*1.4 + 6*0 = 7
    -- worn score: 3*1.4 + 40*0.02 = 4.2 + 0.8 = 5
    -- upgrade
    assert_eq(type(result), "table", "11: verdict is a table for known key with weight 0")
    assert_eq(result.verdict, "upgrade", "11: upgrade")
    assert_eq(result.source, "stats", "11: source is stats")
end

-- 12: JudgeStatLinesMustMatchTheKeys
function tests.JudgeStatLinesMustMatchTheKeys(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- Explicit lines "+4 Agility" with stats AGI 5: nil (mismatch).
    local result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { lines = { { left = "Cand" }, { left = "+4 Agility" } } }),
        cand())
    assert_eq(result, nil, "12: line value mismatch nil")

    -- Stats { AGI 5, STA 3 } with lines that omit Stamina: nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5, [S.STA] = 3 },
                 { lines = { { left = "Cand" }, { left = "+5 Agility" } } }),
        cand())
    assert_eq(result, nil, "12: line omits Stamina nil")

    -- Lines that include "+3 Stamina" with stats { AGI 5 }: nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { lines = { { left = "Cand" }, { left = "+5 Agility" },
                             { left = "+3 Stamina" } } }),
        cand())
    assert_eq(result, nil, "12: extra line in tooltip nil")

    -- Exact match: "upgrade".
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 },
                 { lines = { { left = "Cand" }, { left = "+5 Agility" } } }),
        cand())
    assert_eq(type(result), "table", "12: exact match verdict is a table")
    assert_eq(result.verdict, "upgrade", "12: exact match upgrade")
    assert_eq(result.source, "stats", "12: exact match source is stats")

    -- Negative stat: STR -2, ARMOR 10, line "-2 Strength": score clamps at 0.
    -- Worn { AGI 7, STA 3, ARMOR 40 }
    -- worn score: 7*1.4 + 3*0.2 + 40*0.02 = 9.8 + 0.6 + 0.8 = 11.2
    -- cand score: -2*1.0 + 10*0.02 = -2 + 0.2 = -1.8, clamps to 0.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 7, [S.STA] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.STR] = -2, [S.ARMOR] = 10 },
                 { lines = { { left = "Cand" }, { left = "-2 Strength" } } }),
        cand())
    assert_eq(type(result), "table", "12: negative stat verdict is a table")
    assert_eq(result.verdict, "not", "12: negative stat is not")
    assert_eq(result.source, "stats", "12: negative stat source is stats")
end

-- 13: JudgeWeaponSpeedRules
function tests.JudgeWeaponSpeedRules(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    local WORN_MH = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }

    -- Cand INVTYPE_WEAPONMAINHAND (2, 7), worn slot 16 { AGI 4, DPS 10 }
    -- speed 2.0, cand { AGI 8, DPS 12 } clear gain.
    -- ROGUE default: AGI 1.4, DPS 12
    -- worn score: 4*1.4 + 10*12 = 5.6 + 120 = 125.6
    -- cand score: 8*1.4 + 12*12 = 11.2 + 144 = 155.2

    -- Cand speed nil (no Speed line): nil.
    local result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = nil }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(result, nil, "13: cand speed nil nil")

    -- Worn speed nil: nil.
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = nil },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.6 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(result, nil, "13: worn speed nil nil")

    -- Cand speed 2.6: "upgrade".
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.6 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(type(result), "table", "13: speed 2.6 verdict is a table")
    assert_eq(result.verdict, "upgrade", "13: speed 2.6 upgrade")
    assert_eq(result.source, "stats", "13: speed 2.6 source is stats")

    -- Cand speed 2.7: "upgrade".
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.7 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(type(result), "table", "13: speed 2.7 verdict is a table")
    assert_eq(result.verdict, "upgrade", "13: speed 2.7 upgrade")
    assert_eq(result.source, "stats", "13: speed 2.7 source is stats")

    -- Cand speed 2.71: nil (worn 2.0 is under 2.0 band, cand 2.71 over 2.7).
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.71 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(result, nil, "13: speed 2.71 nil")

    -- Cand speed 1.99: nil (worn 2.0 is over 2.0, cand 1.99 under).
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 1.99 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(result, nil, "13: speed 1.99 nil")

    -- Both under 2.0: worn 1.5, cand 1.99: "upgrade".
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 1.5 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 1.99 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(type(result), "table", "13: both under 2.0 verdict is a table")
    assert_eq(result.verdict, "upgrade", "13: both under 2.0 upgrade")
    assert_eq(result.source, "stats", "13: both under 2.0 source is stats")

    -- Both over 2.7: worn 3.0, cand 2.8: "upgrade".
    result = judge("ROGUE", 40, WORN_MH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 3.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.8 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }))
    assert_eq(type(result), "table", "13: both over 2.7 verdict is a table")
    assert_eq(result.verdict, "upgrade", "13: both over 2.7 upgrade")
    assert_eq(result.source, "stats", "13: both over 2.7 source is stats")

    -- Off hand: INVTYPE_WEAPONOFFHAND compared with worn slot 17 weapon.
    local WORN_OH = { [17] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONOFFHAND") }
    result = judge("ROGUE", 40, WORN_OH,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.6 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 7 }))
    assert_eq(type(result), "table", "13: off hand verdict is a table")
    assert_eq(result.verdict, "upgrade", "13: off hand upgrade")
    assert_eq(result.source, "stats", "13: off hand source is stats")
end

-- 14: JudgeTwoHanderComparesBothHands
function tests.JudgeTwoHanderComparesBothHands(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- Cand INVTYPE_2HWEAPON (2, 8). Worn MH slot 16 { STR 20 } speed 2.8,
    -- worn OH slot 17 { STR 10 } speed 1.8; cand { STR 40 } speed 3.4.
    -- WARRIOR default: STR 2.0, DPS 14
    -- worn MH: 20*2.0 = 40; worn OH: 10*2.0 = 20; total = 60
    -- cand: 40*2.0 = 80
    -- "upgrade", percent near (80-60)/60 = 1/3.
    local recordSlots = {
        [16] = F.slot(9001, "[Worn MH]", "INVTYPE_WEAPONMAINHAND"),
        [17] = F.slot(9002, "[Worn OH]", "INVTYPE_WEAPONOFFHAND"),
    }
    local items = {
        ["[Worn MH]"] = { stats = { [S.STR] = 20 }, speed = 2.8 },
        ["[Worn OH]"] = { stats = { [S.STR] = 10 }, speed = 1.8 },
        ["[Cand]"] = { stats = { [S.STR] = 40 }, speed = 3.4 },
    }
    local record = F.record("WARRIOR", 40, recordSlots,
        { spec = nil, specPoints = 40 })
    local api = F.api(items)
    local result = F.withVerified(Gear, "WARRIOR", function()
        return Gear.Judge(api, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8 })
    end)
    assert_eq(type(result), "table", "14a: verdict is a table")
    assert_eq(result.verdict, "upgrade", "14a: upgrade")
    assert_eq(result.source, "stats", "14a: source is stats")
    assert_eq(near(result.percent, 1/3), true,
        "14a: percent near 1/3, got " .. tostring(result.percent))

    -- Same with worn MH speed 2.0: nil (2.0 under 2.0, 3.4 over 2.7).
    items = {
        ["[Worn MH]"] = { stats = { [S.STR] = 20 }, speed = 2.0 },
        ["[Worn OH]"] = { stats = { [S.STR] = 10 }, speed = 1.8 },
        ["[Cand]"] = { stats = { [S.STR] = 40 }, speed = 3.4 },
    }
    api = F.api(items)
    result = F.withVerified(Gear, "WARRIOR", function()
        return Gear.Judge(api, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8 })
    end)
    assert_eq(result, nil, "14b: worn MH speed 2.0 and cand 3.4 nil")

    -- OH is a shield (4, 6, { STA 4, ARMOR 400 }).
    -- WARRIOR default: STR 2.0, STA 0.3, ARMOR 0.03
    -- shield score: 4*0.3 + 400*0.03 = 1.2 + 12 = 13.2
    -- worn total: 20*2.0 + 13.2 = 40 + 13.2 = 53.2
    -- cand { STR 30 } speed 3.4: 30*2.0 = 60
    -- percent: (60-53.2)/53.2 = 6.8/53.2 = 0.127819...
    local SHIELD_SLOTS = {
        [16] = F.slot(9001, "[Worn MH]", "INVTYPE_WEAPONMAINHAND"),
        [17] = F.slot(9002, "[Worn Shield]", "INVTYPE_SHIELD"),
    }
    items = {
        ["[Worn MH]"] = { stats = { [S.STR] = 20 }, speed = 2.8 },
        ["[Worn Shield]"] = { stats = { [S.STA] = 4, [S.ARMOR] = 400 } },
        ["[Cand]"] = { stats = { [S.STR] = 30 }, speed = 3.4 },
    }
    record = F.record("WARRIOR", 40, SHIELD_SLOTS,
        { spec = nil, specPoints = 40 })
    api = F.api(items)
    result = F.withVerified(Gear, "WARRIOR", function()
        return Gear.Judge(api, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8 })
    end)
    assert_eq(type(result), "table", "14c: verdict is a table")
    assert_eq(result.verdict, "upgrade", "14c: upgrade")
    assert_eq(result.source, "stats", "14c: source is stats")
    assert_eq(near(result.percent, 6.8/53.2), true,
        "14c: percent near 0.1278, got " .. tostring(result.percent))

    -- Worn only a two-hander in 16 (nothing in 17): compared with main hand
    -- alone.
    local WORN_2H = { [16] = F.slot(9001, "[Worn]", "INVTYPE_2HWEAPON") }
    local function judge(...) return F.judge(Gear, ...) end
    result = judge("WARRIOR", 40, WORN_2H,
        itemsFor({ [S.STR] = 20 }, { speed = 2.8 },
                 { [S.STR] = 30 }, { speed = 3.4 }),
        cand({ equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8 }),
        nil,
        { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "14d: verdict is a table")
    assert_eq(result.verdict, "upgrade", "14d: upgrade")
    assert_eq(result.source, "stats", "14d: source is stats")
end

-- 14e: JudgeTwoHanderWithAnUnrecognizedOffHandIsSilent
function tests.JudgeTwoHanderWithAnUnrecognizedOffHandIsSilent(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- Cand INVTYPE_2HWEAPON (2, 8). Worn MH slot 16 { STR 20 } speed 2.8,
    -- worn OH slot 17 with equipLoc nil, then "INVTYPE_BOGUS", then
    -- "INVTYPE_WEAPONOFFHAND" (control). WARRIOR verified, level 40.
    -- nil and "INVTYPE_BOGUS" should return nil; weaponoffhand should
    -- give "upgrade" (control).
    local function judge(ohEquipLoc)
        local recordSlots = {
            [16] = F.slot(9001, "[Worn MH]", "INVTYPE_WEAPONMAINHAND"),
            [17] = F.slot(9002, "[Worn OH]", ohEquipLoc),
        }
        local items = {
            ["[Worn MH]"] = { stats = { [S.STR] = 20 }, speed = 2.8 },
            ["[Worn OH]"] = { stats = { [S.STR] = 10 }, speed = 1.8 },
            ["[Cand]"] = { stats = { [S.STR] = 40 }, speed = 3.4 },
        }
        local record = F.record("WARRIOR", 40, recordSlots,
            { spec = nil, specPoints = 40 })
        local api = F.api(items)
        return F.withVerified(Gear, "WARRIOR", function()
            return Gear.Judge(api, record,
                { itemID = 9003, link = "[Cand]", itemLevel = 20,
                  equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8 })
        end)
    end

    local result = judge(nil)
    assert_eq(result, nil, "14e: nil equipLoc gives nil")

    result = judge("INVTYPE_BOGUS")
    assert_eq(result, nil, "14e: bogus equipLoc gives nil")

    result = judge("INVTYPE_WEAPONOFFHAND")
    assert_eq(type(result), "table", "14e: verdict is a table")
    assert_eq(result.verdict, "upgrade", "14e: upgrade")
    assert_eq(result.source, "stats", "14e: source is stats")
    assert_eq(near(result.percent, 1/3), true,
        "14e: percent near 1/3, got " .. tostring(result.percent))
end

-- 15: JudgeOffhandAndOneHandBesideATwoHander
function tests.JudgeOffhandAndOneHandBesideATwoHander(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    local WORN_2H = { [16] = F.slot(9001, "[Worn]", "INVTYPE_2HWEAPON") }
    local STATS_WORN = { [S.STR] = 20 }

    -- Shield cand (INVTYPE_SHIELD, 4, 6): { verdict "not", slot 16, percent nil }.
    local result = judge("WARRIOR", 40, WORN_2H,
        itemsFor(STATS_WORN, { speed = 3.4 },
                 { [S.STA] = 5, [S.ARMOR] = 200 }, nil),
        cand({ equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "15: shield beside two-hander verdict is a table")
    assert_eq(result.verdict, "not", "15: shield beside two-hander is not")
    assert_eq(result.slot, 16, "15: slot is the two-hander")
    assert_eq(result.source, "stats", "15: source is stats")
    assert_eq(result.percent, nil, "15: percent is nil")

    -- INVTYPE_HOLDABLE: { verdict "not", slot 16, percent nil }.
    result = judge("WARRIOR", 40, WORN_2H,
        itemsFor(STATS_WORN, { speed = 3.4 },
                 { [S.STA] = 5 }, nil),
        cand({ equipLoc = "INVTYPE_HOLDABLE", classID = 4, subclassID = 0 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "15: holdable beside two-hander verdict is a table")
    assert_eq(result.verdict, "not", "15: holdable beside two-hander is not")
    assert_eq(result.slot, 16, "15: slot is the two-hander")

    -- INVTYPE_WEAPONOFFHAND: { verdict "not", slot 16, percent nil }.
    result = judge("WARRIOR", 40, WORN_2H,
        itemsFor(STATS_WORN, { speed = 3.4 },
                 { [S.STR] = 5, [S.DPS] = 10 }, { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 7 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "15: offhand weapon beside two-hander verdict is a table")
    assert_eq(result.verdict, "not", "15: offhand weapon beside two-hander is not")
    assert_eq(result.slot, 16, "15: slot is the two-hander")

    -- INVTYPE_WEAPON and INVTYPE_WEAPONMAINHAND cands: nil.
    result = judge("WARRIOR", 40, WORN_2H,
        itemsFor(STATS_WORN, { speed = 3.4 },
                 { [S.STR] = 5, [S.DPS] = 10 }, { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 7 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(result, nil, "15: one-hander beside two-hander nil")

    result = judge("WARRIOR", 40, WORN_2H,
        itemsFor(STATS_WORN, { speed = 3.4 },
                 { [S.STR] = 5, [S.DPS] = 10 }, { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(result, nil, "15: main hand weapon beside two-hander nil")

    -- Same shield with a one-hander worn in 16 (equipLoc INVTYPE_WEAPON,
    -- with stats and speed) and 17 empty: "upgrade" with slot 17.
    local WORN_1H = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPON") }
    result = judge("WARRIOR", 40, WORN_1H,
        itemsFor({ [S.STR] = 10, [S.DPS] = 5 }, { speed = 2.0 },
                 { [S.STA] = 5, [S.ARMOR] = 200 }, nil),
        cand({ equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "15: shield beside one-hander verdict is a table")
    assert_eq(result.verdict, "upgrade", "15: shield beside one-hander upgrade")
    assert_eq(result.slot, 17, "15: slot is the off hand")
    assert_eq(result.source, "stats", "15: source is stats")

    -- Worn slot 16 with no recorded equipLoc is treated as not a two-hander.
    local WORN_NO_LOC = { [16] = { itemID = 9001, link = "[Worn]", itemLevel = 10 } }
    result = judge("WARRIOR", 40, WORN_NO_LOC,
        itemsFor(
            { [S.STR] = 10, [S.DPS] = 5 }, { speed = 2.0,
                lines = { { left = "Worn" }, { left = "+10 Strength" } } },
            { [S.STA] = 5, [S.ARMOR] = 200 }, nil),
        cand({ equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "15: no equipLoc shield verdict is a table")
    assert_eq(result.verdict, "upgrade", "15: no equipLoc shield upgrade")
    assert_eq(result.slot, 17, "15: no equipLoc shield slot 17")
end

-- 16: JudgeEmptySlotsAndRings
function tests.JudgeEmptySlotsAndRings(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- Empty chest slot, cand { AGI 5 }: "upgrade", percent nil, slot 5.
    local result = judge("ROGUE", 40, {},
        itemsFor(nil, nil,
                 { [S.AGI] = 5 }, nil),
        cand())
    assert_eq(type(result), "table", "16a: empty chest verdict is a table")
    assert_eq(result.verdict, "upgrade", "16a: empty chest upgrade")
    assert_eq(result.percent, nil, "16a: percent nil")
    assert_eq(result.slot, 5, "16a: slot 5")
    assert_eq(result.source, "stats", "16a: source is stats")

    -- Empty slot but cand scores zero ({ INT 5 }, rogue weight 0): nil.
    result = judge("ROGUE", 40, {},
        itemsFor(nil, nil,
                 { [S.INT] = 5 }, nil),
        cand())
    assert_eq(result, nil, "16b: zero scoring chest nil")

    -- Rings: worn slot 11 { AGI 3 } (score 4.2), slot 12 { AGI 10 } (14),
    -- cand { AGI 6 } (8.4): "upgrade", slot 11, percent near 1.0.
    local RING_SLOTS = {
        [11] = F.slot(9101, "[Ring A]", "INVTYPE_FINGER"),
        [12] = F.slot(9102, "[Ring B]", "INVTYPE_FINGER"),
    }
    -- worn 11: 3*1.4 = 4.2; worn 12: 10*1.4 = 14; cand: 6*1.4 = 8.4
    -- Compared against slot 11 (the weaker, score 4.2).
    -- percent: (8.4 - 4.2) / 4.2 = 1.0
    local ringItems = {
        ["[Ring A]"] = { stats = { [S.AGI] = 3 } },
        ["[Ring B]"] = { stats = { [S.AGI] = 10 } },
        ["[Cand]"] = { stats = { [S.AGI] = 6 } },
    }
    result = judge("ROGUE", 40, RING_SLOTS,
        ringItems,
        cand({ itemID = 9002, equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0 }),
        nil, { spec = nil, specPoints = 40 })
    assert_eq(type(result), "table", "16c: ring verdict is a table")
    assert_eq(result.verdict, "upgrade", "16c: ring upgrade")
    assert_eq(result.slot, 11, "16c: slot 11 (weaker)")
    assert_eq(result.source, "stats", "16c: source is stats")
    assert_eq(near(result.percent, 1.0), true,
        "16c: percent near 1.0, got " .. tostring(result.percent))

    -- Slot 12 empty and slot 11 worn: "upgrade", slot 12, percent nil.
    local RING_SLOTS_12_EMPTY = {
        [11] = F.slot(9101, "[Ring A]", "INVTYPE_FINGER"),
    }
    local ringItems12Empty = {
        ["[Ring A]"] = { stats = { [S.AGI] = 3 } },
        ["[Cand]"] = { stats = { [S.AGI] = 6 } },
    }
    result = judge("ROGUE", 40, RING_SLOTS_12_EMPTY,
        ringItems12Empty,
        cand({ itemID = 9002, equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0 }))
    assert_eq(type(result), "table", "16d: ring with empty slot verdict is a table")
    assert_eq(result.verdict, "upgrade", "16d: ring with empty slot upgrade")
    assert_eq(result.slot, 12, "16d: slot 12 (empty)")
    assert_eq(result.percent, nil, "16d: percent nil")
    assert_eq(result.source, "stats", "16d: source is stats")

    -- Worn ring with set = 7 in either ring slot: now low.
    local RING_SLOTS_SET = {
        [11] = F.slot(9101, "[Ring A]", "INVTYPE_FINGER"),
        [12] = F.slot(9102, "[Ring B]", "INVTYPE_FINGER"),
    }
    local ringItemsSetBoth = {
        ["[Ring A]"] = { stats = { [S.AGI] = 3 }, set = 7 },
        ["[Ring B]"] = { stats = { [S.AGI] = 10 }, set = 7 },
        ["[Cand]"] = { stats = { [S.AGI] = 6 } },
    }
    local record = F.record("ROGUE", 40, RING_SLOTS_SET,
        { spec = nil, specPoints = 40 })
    local api = F.api(ringItemsSetBoth)
    result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, record,
            { itemID = 9002, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0 })
    end)
    assert_eq(type(result), "table", "16e: ring with set 7 in both slots returns a table")
    assert_eq(result.verdict, "upgrade", "16e: ring with set 7 both slots upgrade")
    assert_eq(result.confidence, "low", "16e: ring with set 7 both slots low confidence")
    local foundBoth, _ = string.find(tostring(result.reason), "Ignores the set bonus")
    assert_eq(foundBoth ~= nil, true,
        "16e: both slots set reason contains Ignores the set bonus, got "
        .. tostring(result.reason))

    -- A worn ring with set = 7 in just slot 11: now low.
    local ringItemsSetOne = {
        ["[Ring A]"] = { stats = { [S.AGI] = 3 }, set = 7 },
        ["[Ring B]"] = { stats = { [S.AGI] = 10 } },
        ["[Cand]"] = { stats = { [S.AGI] = 6 } },
    }
    record = F.record("ROGUE", 40, RING_SLOTS_SET,
        { spec = nil, specPoints = 40 })
    api = F.api(ringItemsSetOne)
    result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, record,
            { itemID = 9002, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0 })
    end)
    assert_eq(type(result), "table", "16e: ring with set 7 in slot 11 returns a table")
    assert_eq(result.verdict, "upgrade", "16e: ring with set 7 slot 11 upgrade")
    assert_eq(result.confidence, "low", "16e: ring with set 7 slot 11 low confidence")
    local foundOne, _ = string.find(tostring(result.reason), "Ignores the set bonus")
    assert_eq(foundOne ~= nil, true,
        "16e: slot 11 set reason contains Ignores the set bonus, got "
        .. tostring(result.reason))

    -- Same cand but both rings stronger by margin: "not".
    local ringItemsBothStronger = {
        ["[Ring A]"] = { stats = { [S.AGI] = 10 } },
        ["[Ring B]"] = { stats = { [S.AGI] = 10 } },
        ["[Cand]"] = { stats = { [S.AGI] = 6 } },
    }
    result = judge("ROGUE", 40, RING_SLOTS,
        ringItemsBothStronger,
        cand({ itemID = 9002, equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0 }),
        nil, { spec = nil, specPoints = 40 })
    -- worn weaker: AGI 10 = 14; cand: 8.4; "not"
    assert_eq(type(result), "table", "16f: ring stronger verdict is a table")
    assert_eq(result.verdict, "not", "16f: ring stronger not")
    assert_eq(result.source, "stats", "16f: source is stats")
end

-- 17: JudgeDualWieldClassesCompareBothHands
function tests.JudgeDualWieldClassesCompareBothHands(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- ROGUE dual wield: worn MH slot 16 { AGI 10, DPS 10 } speed 2.0,
    -- worn OH slot 17 { AGI 2, DPS 6 } speed 2.0,
    -- cand INVTYPE_WEAPON { AGI 4, DPS 9 } speed 2.0.
    -- ROGUE default: AGI 1.4, DPS 12
    -- worn MH: 10*1.4 + 10*12 = 14 + 120 = 134
    -- worn OH: 2*1.4 + 6*12 = 2.8 + 72 = 74.8
    -- cand: 4*1.4 + 9*12 = 5.6 + 108 = 113.6
    -- compared against OH (74.8): "upgrade"
    local DUAL_SLOTS = {
        [16] = F.slot(9001, "[Worn MH]", "INVTYPE_WEAPONMAINHAND"),
        [17] = F.slot(9002, "[Worn OH]", "INVTYPE_WEAPONOFFHAND"),
    }
    local items = {
        ["[Worn MH]"] = { stats = { [S.AGI] = 10, [S.DPS] = 10 }, speed = 2.0 },
        ["[Worn OH]"] = { stats = { [S.AGI] = 2, [S.DPS] = 6 }, speed = 2.0 },
        ["[Cand]"] = { stats = { [S.AGI] = 4, [S.DPS] = 9 }, speed = 2.0 },
    }
    local record = F.record("ROGUE", 40, DUAL_SLOTS,
        { spec = nil, specPoints = 40 })
    local api = F.api(items)
    local result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 7 })
    end)
    assert_eq(type(result), "table", "17: rogue dual wield verdict is a table")
    assert_eq(result.verdict, "upgrade", "17: rogue dual wield upgrade")
    assert_eq(result.slot, 17, "17: slot is the off hand")
    assert_eq(result.source, "stats", "17: source is stats")

    -- PALADIN (not dual wield): worn MH { STR 10, DPS 10 } (160),
    -- cand INVTYPE_WEAPON { STR 4, DPS 9 } (134), both speed 2.0.
    -- Compared against MH: "not", slot 16.
    -- PALADIN default = STR_MELEE: STR 2.0, DPS 14
    -- worn MH: 10*2.0 + 10*14 = 20 + 140 = 160
    -- cand: 4*2.0 + 9*14 = 8 + 126 = 134
    items = {
        ["[Worn MH]"] = { stats = { [S.STR] = 10, [S.DPS] = 10 }, speed = 2.0 },
        ["[Worn OH]"] = { stats = { [S.STR] = 3, [S.DPS] = 5 }, speed = 2.0 },
        ["[Cand]"] = { stats = { [S.STR] = 4, [S.DPS] = 9 }, speed = 2.0 },
    }
    record = F.record("PALADIN", 40, DUAL_SLOTS,
        { spec = nil, specPoints = 40 })
    api = F.api(items)
    result = F.withVerified(Gear, "PALADIN", function()
        return Gear.Judge(api, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 7 })
    end)
    assert_eq(type(result), "table", "17: paladin not dual wield verdict is a table")
    assert_eq(result.verdict, "not", "17: paladin not dual wield not")
    assert_eq(result.slot, 16, "17: slot is the main hand")
    assert_eq(result.source, "stats", "17: source is stats")
end

-- 18: JudgeWornSlotWithoutEquipLocIsSilentForWeapons
function tests.JudgeWornSlotWithoutEquipLocIsSilentForWeapons(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- ROGUE verified, level 40.  Worn slot 17 entry with NO equipLoc.
    -- Candidate is INVTYPE_WEAPONOFFHAND (2, 15 dagger), stats AGI 8 DPS 12,
    -- speed 2.0.  Worn item has stats AGI 4 DPS 10, speed 2.0.
    -- Without equipLoc the speed check is skipped but missing data must be
    -- silent: result nil.
    local wornSlots = { [17] = F.slot(9001, "[Worn]", nil) }
    wornSlots[17].equipLoc = nil
    local result = judge("ROGUE", 40, wornSlots,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 15 }))
    assert_eq(result, nil, "18a: worn slot 17 nil equipLoc nil")

    -- Same setup with equipLoc = "INVTYPE_WEAPONOFFHAND": "upgrade" (control).
    local wornSlots2 = { [17] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONOFFHAND") }
    result = judge("ROGUE", 40, wornSlots2,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 15 }))
    assert_eq(type(result), "table", "18b: worn slot 17 weapon equipLoc verdict is a table")
    assert_eq(result.verdict, "upgrade", "18b: worn slot 17 weapon equipLoc upgrade")
    assert_eq(result.source, "stats", "18b: source is stats")
end

-- 19: JudgeWornSlotWithUnknownEquipLocIsSilentForWeapons
function tests.JudgeWornSlotWithUnknownEquipLocIsSilentForWeapons(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- ROGUE off hand setup.  Worn slot 17 with equipLoc "INVTYPE_BOGUS": nil.
    local wornSlots = { [17] = F.slot(9001, "[Worn]", "INVTYPE_BOGUS") }
    local result = judge("ROGUE", 40, wornSlots,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 15 }))
    assert_eq(result, nil, "19a: worn slot 17 INVTYPE_BOGUS nil")

    -- Worn slot 17 with equipLoc "INVTYPE_HOLDABLE" (stats { INT 5 }),
    -- known non-weapon off hand: judged normally, clear gain "upgrade".
    local wornSlots2 = { [17] = F.slot(9001, "[Worn]", "INVTYPE_HOLDABLE") }
    result = judge("ROGUE", 40, wornSlots2,
        itemsFor({ [S.INT] = 5 }, nil,
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 15 }))
    assert_eq(type(result), "table", "19b: worn holdable verdict is a table")
    assert_eq(result.verdict, "upgrade", "19b: worn holdable upgrade")
    assert_eq(result.source, "stats", "19b: source is stats")

    -- Control with INVTYPE_WEAPONOFFHAND and equal speed bands: "upgrade".
    local wornSlots3 = { [17] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONOFFHAND") }
    result = judge("ROGUE", 40, wornSlots3,
        itemsFor({ [S.AGI] = 4, [S.DPS] = 10 },
                 { speed = 2.0 },
                 { [S.AGI] = 8, [S.DPS] = 12 },
                 { speed = 2.0 }),
        cand({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 15 }))
    assert_eq(type(result), "table", "19c: worn weapon off hand control verdict is a table")
    assert_eq(result.verdict, "upgrade", "19c: worn weapon off hand control upgrade")
    assert_eq(result.source, "stats", "19c: source is stats")
end

-- 20: JudgeOldGatesStillHold
function tests.JudgeOldGatesStillHold(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- item that is worn (same itemID in a compared slot): nil.
    local wornRecord = F.record("ROGUE", 40, WORN_SLOT)
    local api = F.api({ ["[Cand]"] = { stats = { [S.AGI] = 5 } } })
    local result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, wornRecord,
            { itemID = 9001, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2 })
    end)
    assert_eq(result, nil, "18: worn item same itemID nil")

    -- minLevel 41 with character level 40: nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand({ minLevel = 41 }))
    assert_eq(result, nil, "18: minLevel 41 with level 40 nil")

    -- minLevel 40: judged.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand({ minLevel = 40 }))
    assert_eq(type(result), "table", "18: minLevel 40 verdict is a table")
    assert_eq(result.verdict, "upgrade", "18: minLevel 40 upgrade")

    -- tool (2, 14): nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand({ classID = 2, subclassID = 14, equipLoc = "INVTYPE_WEAPONMAINHAND" }))
    assert_eq(result, nil, "18: tool (2,14) nil")

    -- tool (2, 20): nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand({ classID = 2, subclassID = 20, equipLoc = "INVTYPE_WEAPONMAINHAND" }))
    assert_eq(result, nil, "18: tool (2,20) nil")

    -- item with no equipLoc: nil.
    local noEquipLoc = cand()
    noEquipLoc.equipLoc = nil
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        noEquipLoc)
    assert_eq(result, nil, "18: no equipLoc nil")

    -- equipLoc "INVTYPE_RELIC": nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand({ equipLoc = "INVTYPE_RELIC" }))
    assert_eq(result, nil, "18: INVTYPE_RELIC nil")

    -- equipLoc "INVTYPE_BAG": nil.
    result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand({ equipLoc = "INVTYPE_BAG" }))
    assert_eq(result, nil, "18: INVTYPE_BAG nil")

    -- record nil: nil.
    local recordEmpty = F.record("ROGUE", 40, {})
    api = F.api({ ["[Cand]"] = { stats = { [S.AGI] = 5 } } })
    result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, nil,
            { itemID = 9002, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2 })
    end)
    assert_eq(result, nil, "18: record nil nil")

    -- item nil: nil.
    api = F.api({})
    result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, recordEmpty, nil)
    end)
    assert_eq(result, nil, "18: item nil nil")

    -- item not a table: nil.
    result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, recordEmpty, "not a table")
    end)
    assert_eq(result, nil, "18: item not a table nil")
end

-- 21: JudgeSpeedLabelIsMatchedLiterally
function tests.JudgeSpeedLabelIsMatchedLiterally(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- Copy F.strings and replace the speed label with one containing Lua
    -- magic characters.
    local customStrings = {}
    for k, v in pairs(F.strings) do
        customStrings[k] = v
    end
    customStrings.WEAPON_SPEED = "Spd. [x]"

    local WORN_MH = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }

    -- Explicit tooltip lines with the label "Spd. [x]" (not "Speed")
    -- for both worn and candidate weapons.
    local items = {
        ["[Worn]"] = { stats = { [S.AGI] = 4, [S.DPS] = 10 },
                       lines = { { left = "Name" }, { left = "+4 Agility" },
                                 { left = "Sword", right = "Spd. [x] 2.60" } } },
        ["[Cand]"] = { stats = { [S.AGI] = 8, [S.DPS] = 12 },
                       lines = { { left = "Name" }, { left = "+8 Agility" },
                                 { left = "Sword", right = "Spd. [x] 2.60" } } },
    }

    -- Build the api table, then replace strings with our custom copy.
    local record = F.record("ROGUE", 40, WORN_MH, { spec = nil, specPoints = 40 })
    local api = F.api(items)
    api.strings = customStrings

    local result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 })
    end)
    assert_eq(type(result), "table", "21: label with magic chars verdict is a table")
    assert_eq(result.verdict, "upgrade", "21: label with magic chars upgrade")
    assert_eq(result.source, "stats", "21: label with magic chars source is stats")

    -- Control: label "Speed" with line "Spd. [x] 2.60" gives nil.
    local items2 = {
        ["[Worn]"] = { stats = { [S.AGI] = 4, [S.DPS] = 10 },
                       lines = { { left = "Name" }, { left = "+4 Agility" },
                                 { left = "Sword", right = "Spd. [x] 2.60" } } },
        ["[Cand]"] = { stats = { [S.AGI] = 8, [S.DPS] = 12 },
                       lines = { { left = "Name" }, { left = "+8 Agility" },
                                 { left = "Sword", right = "Spd. [x] 2.60" } } },
    }
    local api2 = F.api(items2)
    -- api2.strings already has WEAPON_SPEED = "Speed" from F.strings
    result = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api2, record,
            { itemID = 9003, link = "[Cand]", itemLevel = 20,
              equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 })
    end)
    assert_eq(result, nil, "21: label Speed with Spd. [x] line gives nil")
end

-- 22: JudgeNoTooltipDataGivesNoVerdict
function tests.JudgeNoTooltipDataGivesNoVerdict(ns, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- ROGUE chest cand with AGI 5, worn { AGI 3, ARMOR 40 }, no
    -- tooltip lines (noLines = true).  Without lines the judge cannot
    -- verify stats against the tooltip, so no verdict is given.
    local result = judge("ROGUE", 40, WORN_SLOT,
        itemsFor({ [S.AGI] = 3, [S.ARMOR] = 40 }, nil,
                 { [S.AGI] = 5 }, nil),
        cand(), { noLines = true })
    assert_eq(result, nil, "22: no tooltip lines gives nil verdict")
end

return tests