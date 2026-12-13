local _ = ...

-- Weights data checks and the archetype known-answer fixtures: every class ships verified, rows are non-negative, usable tables, the closed Equip format list, and one set of verdicts per role.

local F = loadfile("tests/mehlogear_fixture.lua")()
local gearNs = F.load()
local Gear = gearNs.Gear
local Weights = Gear.Weights

local near = function(a, b)
    return math.abs(a - b) < 1e-6
end

local ALL_NINE = {
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "SHAMAN", "MAGE", "WARLOCK", "DRUID",
}

local tests = {}

-- 1: All nine classes ship verified.
function tests.WeightsAllNineClassesShipVerified(ns, assert_eq)
    for i = 1, #ALL_NINE do
        local token = ALL_NINE[i]
        assert_eq(type(Weights.CLASSES[token]), "table",
            token .. " exists in CLASSES")
        assert_eq(Weights.IsVerified(token), true,
            token .. " is verified")
    end
    assert_eq(Weights.IsVerified("NOPE"), false,
        "unknown class not verified")
end

-- 2: Every value in every shipped row is a number >= 0, and exactly nine rows ship.
function tests.WeightsRowsAreNonNegativeNumbers(ns, assert_eq)
    local bands = { "leveling", "endgame" }
    local rowCount = 0
    for ci = 1, #ALL_NINE do
        local token = ALL_NINE[ci]
        local entry = Weights.CLASSES[token]
        assert_eq(type(entry), "table", token .. " class entry")
        for tree = 1, 3 do
            local trees = entry.trees
            if trees and trees[tree] then
                for bi = 1, #bands do
                    local band = bands[bi]
                    local row = trees[tree][band]
                    if row then
                        rowCount = rowCount + 1
                        for key, value in pairs(row) do
                            assert_eq(type(value), "number",
                                token .. " tree " .. tree .. " " .. band
                                .. "[" .. key .. "] is a number")
                            assert_eq(value >= 0, true,
                                token .. " tree " .. tree .. " " .. band
                                .. "[" .. key .. "] >= 0")
                        end
                    end
                end
            end
        end
    end
    assert_eq(rowCount, 28,
        "exactly twenty-eight rows ship across all classes, got " .. rowCount)
end

-- 3: The 22 keys every shipped row must list.
function tests.WeightsDefaultRowListsEveryKey(ns, assert_eq)
    local required = {
        "ITEM_MOD_STRENGTH_SHORT",
        "ITEM_MOD_AGILITY_SHORT",
        "ITEM_MOD_STAMINA_SHORT",
        "ITEM_MOD_INTELLECT_SHORT",
        "ITEM_MOD_SPIRIT_SHORT",
        "ITEM_MOD_ATTACK_POWER_SHORT",
        "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
        "ITEM_MOD_FERAL_ATTACK_POWER_SHORT",
        "ITEM_MOD_SPELL_POWER_SHORT",
        "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
        "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
        "ITEM_MOD_CRIT_RATING_SHORT",
        "ITEM_MOD_HIT_RATING_SHORT",
        "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
        "ITEM_MOD_DODGE_RATING_SHORT",
        "ITEM_MOD_PARRY_RATING_SHORT",
        "ITEM_MOD_BLOCK_RATING_SHORT",
        "ITEM_MOD_BLOCK_VALUE_SHORT",
        "ITEM_MOD_MANA_REGENERATION_SHORT",
        "RESISTANCE0_NAME",
        "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
        "RANGED_DPS",
    }
    assert_eq(#required, 22, "22 required keys")

    -- Every shipped row lists every key.
    local bands = { "leveling", "endgame" }
    for ci = 1, #ALL_NINE do
        local token = ALL_NINE[ci]
        local entry = Weights.CLASSES[token]
        for tree = 1, 3 do
            if entry.trees and entry.trees[tree] then
                for bi = 1, #bands do
                    local band = bands[bi]
                    local row = entry.trees[tree][band]
                    if row then
                        for ki = 1, #required do
                            local key = required[ki]
                            local val = row[key]
                            assert_eq(val ~= nil, true,
                                token .. " tree " .. tree .. " " .. band
                                .. " has key " .. key)
                            assert_eq(type(val), "number",
                                token .. " tree " .. tree .. " " .. band
                                .. " " .. key .. " is a number")
                        end
                    end
                end
            end
        end
    end
end

-- 4: Row picks the right table.
function tests.WeightsRowPicksTheTree(ns, assert_eq)
    local priest = Weights.Row("PRIEST", 3, 60)
    assert_eq(priest, Weights.CLASSES.PRIEST.trees[3].endgame,
        "Row(PRIEST, 3, 60) is the priest endgame tree row")
    assert_eq(type(priest), "table", "priest row is a table")

    local hunter = Weights.Row("HUNTER", 1, 59)
    assert_eq(hunter, Weights.CLASSES.HUNTER.trees[1].leveling,
        "Row(HUNTER, 1, 59) is the hunter leveling tree row")
    assert_eq(type(hunter), "table", "hunter row is a table")

    local shaman = Weights.Row("SHAMAN", 3, 60)
    assert_eq(shaman, Weights.CLASSES.SHAMAN.trees[3].endgame,
        "Row(SHAMAN, 3, 60) is the shaman endgame tree row")
    assert_eq(type(shaman), "table", "shaman row is a table")

    assert_eq(type(Weights.Row("WARRIOR", 3, 60)), "table",
        "Row(WARRIOR, 3, 60) is a table (now a shipped row)")
    assert_eq(Weights.Row("WARRIOR", nil, 60), nil,
        "Row(WARRIOR, nil, 60) is nil (nil tree)")
    assert_eq(Weights.Row("NOPE", 1, 60), nil,
        "Row(NOPE, 1, 60) is nil")
end

-- 5: The Rogue leveling row: identity for all three trees, endgame identity
-- at 60, and the owner-ruled stat order.
function tests.WeightsRogueLevelingRow(ns, assert_eq)
    for t = 1, 3 do
        assert_eq(Weights.Row("ROGUE", t, 17),
            Weights.CLASSES.ROGUE.trees[t].leveling,
            "Row(ROGUE, " .. t .. ", 17) is the Rogue leveling tree row")
    end
    assert_eq(Weights.Row("ROGUE", 1, 60),
        Weights.CLASSES.ROGUE.trees[1].endgame,
        "Row(ROGUE, 1, 60) is still the Rogue endgame tree row")

    -- Crit > Agility > Attack Power = Strength > Stamina > Hit.
    local row = Weights.CLASSES.ROGUE.trees[2].leveling
    assert_eq(row["ITEM_MOD_CRIT_RATING_SHORT"] > row["ITEM_MOD_AGILITY_SHORT"], true,
        "Rogue leveling Crit > Agility")
    assert_eq(row["ITEM_MOD_AGILITY_SHORT"] > row["ITEM_MOD_ATTACK_POWER_SHORT"], true,
        "Rogue leveling Agility > Attack Power")
    assert_eq(row["ITEM_MOD_ATTACK_POWER_SHORT"], row["ITEM_MOD_STRENGTH_SHORT"],
        "Rogue leveling Attack Power = Strength")
    assert_eq(row["ITEM_MOD_ATTACK_POWER_SHORT"] > row["ITEM_MOD_STAMINA_SHORT"], true,
        "Rogue leveling Attack Power > Stamina")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"] > row["ITEM_MOD_HIT_RATING_SHORT"], true,
        "Rogue leveling Stamina > Hit")
end

-- 6: The judge speaks for a leveling Rogue: a level 17 Rogue (spec 2)
-- wearing legs with 40 armor, offered legs with the same armor plus
-- 3 Agility, sees an upgrade, so Agility alone carries the verdict.
function tests.WeightsRogueLevelingJudgeUpgrade(ns, assert_eq)
    local wornSlots = { [7] = F.slot(9001, "[Worn]", "INVTYPE_LEGS") }
    local record = F.record("ROGUE", 17, wornSlots, { spec = 2, specPoints = 17 })
    local legs = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_LEGS", classID = 4, subclassID = 2,
    }
    local api = F.api({
        ["[Cand]"] = { stats = {
            ["ITEM_MOD_AGILITY_SHORT"] = 3, ["RESISTANCE0_NAME"] = 40 } },
        ["[Worn]"] = { stats = { ["RESISTANCE0_NAME"] = 40 } },
    })
    local v = Gear.Judge(api, record, legs)
    assert_eq(type(v), "table", "level 17 Rogue gets a verdict")
    assert_eq(v.verdict, "upgrade", "level 17 Rogue sees an upgrade")
end

-- The Shadow Priest leveling row: identity at 17, endgame identity at 60,
-- and the owner-ruled stat order.
function tests.WeightsShadowLevelingRow(ns, assert_eq)
    assert_eq(Weights.Row("PRIEST", 3, 17),
        Weights.CLASSES.PRIEST.trees[3].leveling,
        "Row(PRIEST, 3, 17) is the Shadow leveling tree row")
    assert_eq(Weights.Row("PRIEST", 3, 60),
        Weights.CLASSES.PRIEST.trees[3].endgame,
        "Row(PRIEST, 3, 60) is still the Shadow endgame tree row")

    -- Intellect = Spell Power = Spell Damage > Stamina = Spirit > armor.
    local row = Weights.CLASSES.PRIEST.trees[3].leveling
    assert_eq(row["ITEM_MOD_INTELLECT_SHORT"], row["ITEM_MOD_SPELL_POWER_SHORT"],
        "Shadow leveling Intellect = Spell Power")
    assert_eq(row["ITEM_MOD_SPELL_POWER_SHORT"], row["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"],
        "Shadow leveling Spell Power = Spell Damage")
    assert_eq(row["ITEM_MOD_INTELLECT_SHORT"] > row["ITEM_MOD_STAMINA_SHORT"], true,
        "Shadow leveling Intellect > Stamina")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"], row["ITEM_MOD_SPIRIT_SHORT"],
        "Shadow leveling Stamina = Spirit")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"] > row["RESISTANCE0_NAME"], true,
        "Shadow leveling Stamina > armor")
end

-- The judge speaks for a leveling Shadow Priest: a level 17 Shadow Priest
-- wearing cloth legs with 40 armor, offered cloth legs with the same armor
-- plus 3 Intellect, sees an upgrade.
function tests.WeightsShadowLevelingJudgeUpgrade(ns, assert_eq)
    local wornSlots = { [7] = F.slot(9001, "[Worn]", "INVTYPE_LEGS") }
    local record = F.record("PRIEST", 17, wornSlots, { spec = 3, specPoints = 17 })
    local legs = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_LEGS", classID = 4, subclassID = 1,
    }
    local api = F.api({
        ["[Cand]"] = { stats = {
            ["ITEM_MOD_INTELLECT_SHORT"] = 3, ["RESISTANCE0_NAME"] = 40 } },
        ["[Worn]"] = { stats = { ["RESISTANCE0_NAME"] = 40 } },
    })
    local v = Gear.Judge(api, record, legs)
    assert_eq(type(v), "table", "level 17 Shadow Priest gets a verdict")
    assert_eq(v.verdict, "upgrade", "level 17 Shadow Priest sees an upgrade")
end

-- The Arms Warrior leveling row: identity at 17, and the owner-ruled stat
-- order.
function tests.WeightsArmsWarriorLevelingRow(ns, assert_eq)
    assert_eq(Weights.Row("WARRIOR", 1, 17),
        Weights.CLASSES.WARRIOR.trees[1].leveling,
        "Row(WARRIOR, 1, 17) is the Arms leveling tree row")

    -- Weapon DPS > Strength = Attack Power > Stamina > Agility > armor.
    local row = Weights.CLASSES.WARRIOR.trees[1].leveling
    assert_eq(row["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] > row["ITEM_MOD_STRENGTH_SHORT"], true,
        "Arms leveling weapon DPS > Strength")
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"], row["ITEM_MOD_ATTACK_POWER_SHORT"],
        "Arms leveling Strength = Attack Power")
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"] > row["ITEM_MOD_STAMINA_SHORT"], true,
        "Arms leveling Strength > Stamina")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"] > row["ITEM_MOD_AGILITY_SHORT"], true,
        "Arms leveling Stamina > Agility")
    assert_eq(row["ITEM_MOD_AGILITY_SHORT"] > row["RESISTANCE0_NAME"], true,
        "Arms leveling Agility > armor")
end

-- The judge speaks for a leveling Arms Warrior: a level 17 Arms Warrior
-- wearing leather legs with 40 armor, offered leather legs with the same
-- armor plus 3 Strength, sees an upgrade.
function tests.WeightsArmsWarriorLevelingJudgeUpgrade(ns, assert_eq)
    local wornSlots = { [7] = F.slot(9001, "[Worn]", "INVTYPE_LEGS") }
    local record = F.record("WARRIOR", 17, wornSlots, { spec = 1, specPoints = 17 })
    local legs = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_LEGS", classID = 4, subclassID = 2,
    }
    local api = F.api({
        ["[Cand]"] = { stats = {
            ["ITEM_MOD_STRENGTH_SHORT"] = 3, ["RESISTANCE0_NAME"] = 40 } },
        ["[Worn]"] = { stats = { ["RESISTANCE0_NAME"] = 40 } },
    })
    local v = Gear.Judge(api, record, legs)
    assert_eq(type(v), "table", "level 17 Arms Warrior gets a verdict")
    assert_eq(v.verdict, "upgrade", "level 17 Arms Warrior sees an upgrade")
end

-- The Retribution Paladin leveling row: identity at 17, endgame identity
-- at 60, and the owner-ruled stat order.
function tests.WeightsRetributionPaladinLevelingRow(ns, assert_eq)
    assert_eq(Weights.Row("PALADIN", 3, 17),
        Weights.CLASSES.PALADIN.trees[3].leveling,
        "Row(PALADIN, 3, 17) is the Retribution leveling tree row")
    assert_eq(Weights.Row("PALADIN", 3, 60),
        Weights.CLASSES.PALADIN.trees[3].endgame,
        "Row(PALADIN, 3, 60) is still the Retribution endgame tree row")

    -- Strength = Attack Power > Stamina > Spell Power = Spell Damage >
    -- Intellect > armor.
    local row = Weights.CLASSES.PALADIN.trees[3].leveling
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"], row["ITEM_MOD_ATTACK_POWER_SHORT"],
        "Retribution leveling Strength = Attack Power")
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"] > row["ITEM_MOD_STAMINA_SHORT"], true,
        "Retribution leveling Strength > Stamina")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"] > row["ITEM_MOD_SPELL_POWER_SHORT"], true,
        "Retribution leveling Stamina > Spell Power")
    assert_eq(row["ITEM_MOD_SPELL_POWER_SHORT"], row["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"],
        "Retribution leveling Spell Power = Spell Damage")
    assert_eq(row["ITEM_MOD_SPELL_POWER_SHORT"] > row["ITEM_MOD_INTELLECT_SHORT"], true,
        "Retribution leveling Spell Power > Intellect")
    assert_eq(row["ITEM_MOD_INTELLECT_SHORT"] > row["RESISTANCE0_NAME"], true,
        "Retribution leveling Intellect > armor")
end

-- The judge speaks for a leveling Retribution Paladin: a level 17
-- Retribution Paladin wearing leather legs with 40 armor, offered leather
-- legs with the same armor plus 3 Strength, sees an upgrade.
function tests.WeightsRetributionPaladinLevelingJudgeUpgrade(ns, assert_eq)
    local wornSlots = { [7] = F.slot(9001, "[Worn]", "INVTYPE_LEGS") }
    local record = F.record("PALADIN", 17, wornSlots, { spec = 3, specPoints = 17 })
    local legs = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_LEGS", classID = 4, subclassID = 2,
    }
    local api = F.api({
        ["[Cand]"] = { stats = {
            ["ITEM_MOD_STRENGTH_SHORT"] = 3, ["RESISTANCE0_NAME"] = 40 } },
        ["[Worn]"] = { stats = { ["RESISTANCE0_NAME"] = 40 } },
    })
    local v = Gear.Judge(api, record, legs)
    assert_eq(type(v), "table", "level 17 Retribution Paladin gets a verdict")
    assert_eq(v.verdict, "upgrade", "level 17 Retribution Paladin sees an upgrade")
end

-- The Feral Druid leveling row: identity at 17, and the owner-ruled stat
-- order.
function tests.WeightsFeralDruidLevelingRow(ns, assert_eq)
    assert_eq(Weights.Row("DRUID", 2, 17),
        Weights.CLASSES.DRUID.trees[2].leveling,
        "Row(DRUID, 2, 17) is the Feral leveling tree row")

    -- Strength = Agility = Attack Power = feral Attack Power > Stamina =
    -- Intellect = Spirit > armor; weapon DPS weighs 0.
    local row = Weights.CLASSES.DRUID.trees[2].leveling
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"], row["ITEM_MOD_AGILITY_SHORT"],
        "Feral leveling Strength = Agility")
    assert_eq(row["ITEM_MOD_AGILITY_SHORT"], row["ITEM_MOD_ATTACK_POWER_SHORT"],
        "Feral leveling Agility = Attack Power")
    assert_eq(row["ITEM_MOD_ATTACK_POWER_SHORT"], row["ITEM_MOD_FERAL_ATTACK_POWER_SHORT"],
        "Feral leveling Attack Power = feral Attack Power")
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"] > row["ITEM_MOD_STAMINA_SHORT"], true,
        "Feral leveling Strength > Stamina")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"], row["ITEM_MOD_INTELLECT_SHORT"],
        "Feral leveling Stamina = Intellect")
    assert_eq(row["ITEM_MOD_INTELLECT_SHORT"], row["ITEM_MOD_SPIRIT_SHORT"],
        "Feral leveling Intellect = Spirit")
    assert_eq(row["ITEM_MOD_STAMINA_SHORT"] > row["RESISTANCE0_NAME"], true,
        "Feral leveling Stamina > armor")
    assert_eq(row["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"], 0,
        "Feral leveling weapon DPS weighs 0")
end

-- The judge speaks for a leveling Feral Druid: a level 17 Feral Druid
-- wearing leather legs with 40 armor, offered leather legs with the same
-- armor plus 3 Agility, sees an upgrade.
function tests.WeightsFeralDruidLevelingJudgeUpgrade(ns, assert_eq)
    local wornSlots = { [7] = F.slot(9001, "[Worn]", "INVTYPE_LEGS") }
    local record = F.record("DRUID", 17, wornSlots, { spec = 2, specPoints = 17 })
    local legs = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_LEGS", classID = 4, subclassID = 2,
    }
    local api = F.api({
        ["[Cand]"] = { stats = {
            ["ITEM_MOD_AGILITY_SHORT"] = 3, ["RESISTANCE0_NAME"] = 40 } },
        ["[Worn]"] = { stats = { ["RESISTANCE0_NAME"] = 40 } },
    })
    local v = Gear.Judge(api, record, legs)
    assert_eq(type(v), "table", "level 17 Feral Druid gets a verdict")
    assert_eq(v.verdict, "upgrade", "level 17 Feral Druid sees an upgrade")
end

-- The Enhancement Shaman leveling row: identity at 17, and the owner-ruled
-- stat order.
function tests.WeightsEnhancementShamanLevelingRow(ns, assert_eq)
    assert_eq(Weights.Row("SHAMAN", 2, 17),
        Weights.CLASSES.SHAMAN.trees[2].leveling,
        "Row(SHAMAN, 2, 17) is the Enhancement leveling tree row")

    -- Hit > Strength > Intellect > Crit > Spell Damage > Agility > Stamina.
    local row = Weights.CLASSES.SHAMAN.trees[2].leveling
    assert_eq(row["ITEM_MOD_HIT_RATING_SHORT"] > row["ITEM_MOD_STRENGTH_SHORT"], true,
        "Enhancement leveling Hit > Strength")
    assert_eq(row["ITEM_MOD_STRENGTH_SHORT"] > row["ITEM_MOD_INTELLECT_SHORT"], true,
        "Enhancement leveling Strength > Intellect")
    assert_eq(row["ITEM_MOD_INTELLECT_SHORT"] > row["ITEM_MOD_CRIT_RATING_SHORT"], true,
        "Enhancement leveling Intellect > Crit")
    assert_eq(row["ITEM_MOD_CRIT_RATING_SHORT"] > row["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"], true,
        "Enhancement leveling Crit > Spell Damage")
    assert_eq(row["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] > row["ITEM_MOD_AGILITY_SHORT"], true,
        "Enhancement leveling Spell Damage > Agility")
    assert_eq(row["ITEM_MOD_AGILITY_SHORT"] > row["ITEM_MOD_STAMINA_SHORT"], true,
        "Enhancement leveling Agility > Stamina")
end

-- The judge speaks for a leveling Enhancement Shaman: a level 17
-- Enhancement Shaman wearing leather legs with 40 armor, offered leather
-- legs with the same armor plus 3 Strength, sees an upgrade.  Strength, the
-- second stat, because the fixture has no tooltip format for Hit and the
-- judge needs every known stat on a tooltip line.
function tests.WeightsEnhancementShamanLevelingJudgeUpgrade(ns, assert_eq)
    local wornSlots = { [7] = F.slot(9001, "[Worn]", "INVTYPE_LEGS") }
    local record = F.record("SHAMAN", 17, wornSlots, { spec = 2, specPoints = 17 })
    local legs = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_LEGS", classID = 4, subclassID = 2,
    }
    local api = F.api({
        ["[Cand]"] = { stats = {
            ["ITEM_MOD_STRENGTH_SHORT"] = 3, ["RESISTANCE0_NAME"] = 40 } },
        ["[Worn]"] = { stats = { ["RESISTANCE0_NAME"] = 40 } },
    })
    local v = Gear.Judge(api, record, legs)
    assert_eq(type(v), "table", "level 17 Enhancement Shaman gets a verdict")
    assert_eq(v.verdict, "upgrade", "level 17 Enhancement Shaman sees an upgrade")
end

-- 5: IsKnown returns correct answers.
function tests.WeightsIsKnown(ns, assert_eq)
    assert_eq(Weights.IsKnown("ROGUE", "ITEM_MOD_AGILITY_SHORT"), true,
        "ROGUE knows AGILITY")
    assert_eq(Weights.IsKnown("ROGUE", "ITEM_MOD_SPELL_POWER_SHORT"), true,
        "ROGUE knows SPELL_POWER (weight 0)")
    assert_eq(Weights.IsKnown("ROGUE", "ITEM_MOD_HEALTH_SHORT"), true,
        "ROGUE knows HEALTH (neutral)")
    assert_eq(Weights.IsKnown("ROGUE", "ITEM_MOD_FOOBAR_SHORT"), false,
        "ROGUE does not know FOOBAR")
    assert_eq(Weights.IsKnown("NOPE", "ITEM_MOD_AGILITY_SHORT"), false,
        "unknown class knows nothing")
end

-- 6: Score computes correctly.
function tests.WeightsScore(ns, assert_eq)
    local row = F.LEGACY.ROGUE.default
    -- AGILITY * 1.4 + STAMINA * 0.2 + ARMOR * 0.02 = 7*1.4 + 3*0.2 + 40*0.02
    -- = 9.8 + 0.6 + 0.8 = 11.2
    local s1 = Weights.Score(row, {
        ITEM_MOD_AGILITY_SHORT = 7,
        ITEM_MOD_STAMINA_SHORT = 3,
        RESISTANCE0_NAME = 40,
    })
    assert_eq(near(s1, 11.2), true,
        "Score rogue default with agi/stam/armor = 11.2, got " .. s1)

    -- Hunter frozen row: melee DPS weight 1.5, ranged DPS weight 20.
    local hunterRow = F.LEGACY.HUNTER.default
    local s2 = Weights.Score(hunterRow, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 })
    assert_eq(near(s2, 15), true,
        "Score hunter default DPS=10 melee = 15, got " .. s2)

    -- Ranged weight: RANGED_DPS is 20 for hunter, so 10 * 20 = 200
    local s3 = Weights.Score(hunterRow, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }, true)
    assert_eq(near(s3, 200), true,
        "Score hunter default DPS=10 ranged = 200, got " .. s3)

    -- Non-number stat value is skipped.
    local s4 = Weights.Score(row, {
        ITEM_MOD_AGILITY_SHORT = 5,
        ITEM_MOD_STAMINA_SHORT = "three",
    })
    assert_eq(near(s4, 7), true,
        "Score skips non-number values, got " .. s4)

    assert_eq(Weights.Score(nil, { a = 1 }), 0, "Score(nil, ...) is 0")
    assert_eq(Weights.Score(row, nil), 0, "Score(row, nil) is 0")
end

-- 7: Armor suitability checks.
function tests.WeightsArmorUsable(ns, assert_eq)
    -- HUNTER: level 39 mail (4, 3) -> false (mail at 40)
    assert_eq(Weights.ArmorUsable("HUNTER", 39, 4, 3, "INVTYPE_CHEST"), false,
        "Hunter level 39 mail chest is false")
    -- HUNTER: level 40 mail -> true
    assert_eq(Weights.ArmorUsable("HUNTER", 40, 4, 3, "INVTYPE_CHEST"), true,
        "Hunter level 40 mail chest is true")
    -- HUNTER: leather level 1 -> true
    assert_eq(Weights.ArmorUsable("HUNTER", 1, 4, 2, "INVTYPE_CHEST"), true,
        "Hunter level 1 leather chest is true")
    -- HUNTER: plate level 60 -> false
    assert_eq(Weights.ArmorUsable("HUNTER", 60, 4, 4, "INVTYPE_CHEST"), false,
        "Hunter level 60 plate chest is false")

    -- WARRIOR: level 39 plate -> false
    assert_eq(Weights.ArmorUsable("WARRIOR", 39, 4, 4, "INVTYPE_CHEST"), false,
        "Warrior level 39 plate chest is false")
    -- WARRIOR: level 40 plate -> true
    assert_eq(Weights.ArmorUsable("WARRIOR", 40, 4, 4, "INVTYPE_CHEST"), true,
        "Warrior level 40 plate chest is true")

    -- MAGE: leather -> false
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 2, "INVTYPE_CHEST"), false,
        "Mage leather chest is false")
    -- MAGE: cloth -> true
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 1, "INVTYPE_CHEST"), true,
        "Mage cloth chest is true")

    -- Shield: WARRIOR true, MAGE false, HUNTER false
    assert_eq(Weights.ArmorUsable("WARRIOR", 40, 4, 6, "INVTYPE_SHIELD"), true,
        "Warrior shield is true")
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 6, "INVTYPE_SHIELD"), false,
        "Mage shield is false")
    assert_eq(Weights.ArmorUsable("HUNTER", 40, 4, 6, "INVTYPE_SHIELD"), false,
        "Hunter shield is false")

    -- Exempt slots: ring, neck, trinket, cloak -> true for MAGE
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 1, "INVTYPE_FINGER"), true,
        "Mage ring is true (exempt)")
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 1, "INVTYPE_NECK"), true,
        "Mage neck is true (exempt)")
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 1, "INVTYPE_TRINKET"), true,
        "Mage trinket is true (exempt)")
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 1, "INVTYPE_CLOAK"), true,
        "Mage cloak is true (exempt)")

    -- Holdable with subclass 0 -> true
    assert_eq(Weights.ArmorUsable("MAGE", 40, 4, 0, "INVTYPE_HOLDABLE"), true,
        "Holdable subclass 0 is true")

    -- Relic subclass 7 -> nil
    assert_eq(Weights.ArmorUsable("DRUID", 40, 4, 7, "INVTYPE_RELIC"), nil,
        "Relic subclass 7 is nil")

    -- classID 2 -> nil
    assert_eq(Weights.ArmorUsable("WARRIOR", 40, 2, 4, "INVTYPE_CHEST"), nil,
        "classID 2 is nil")

    -- Non-number level -> nil for body armor but true for a ring
    assert_eq(Weights.ArmorUsable("WARRIOR", "40", 4, 4, "INVTYPE_CHEST"), nil,
        "string level on chest is nil")
    assert_eq(Weights.ArmorUsable("WARRIOR", "40", 4, 1, "INVTYPE_FINGER"), true,
        "ring is usable with a non-number level (exempt slot)")

    -- subclassID nil -> nil for body armor
    local result = Weights.ArmorUsable("WARRIOR", 40, 4, nil, "INVTYPE_CHEST")
    assert_eq(result, nil,
        "nil subclassID on chest gives nil, got " .. tostring(result))

    -- Unknown class -> nil
    assert_eq(Weights.ArmorUsable("NOPE", 40, 4, 1, "INVTYPE_CHEST"), nil,
        "unknown class is nil")
end

-- 8: Weapon suitability checks.
function tests.WeightsWeaponUsable(ns, assert_eq)
    -- MAGE staff (2, 10) true
    assert_eq(Weights.WeaponUsable("MAGE", 2, 10), true,
        "Mage staff is true")
    -- MAGE sword (2, 7) true
    assert_eq(Weights.WeaponUsable("MAGE", 2, 7), true,
        "Mage sword is true")
    -- MAGE axe (2, 0) false
    assert_eq(Weights.WeaponUsable("MAGE", 2, 0), false,
        "Mage axe is false")
    -- WARRIOR (2, 8) true
    assert_eq(Weights.WeaponUsable("WARRIOR", 2, 8), true,
        "Warrior 2h sword is true")
    -- ROGUE two-hand sword (2, 8) false
    assert_eq(Weights.WeaponUsable("ROGUE", 2, 8), false,
        "Rogue 2h sword is false")
    -- DRUID (2, 15) true
    assert_eq(Weights.WeaponUsable("DRUID", 2, 15), true,
        "Druid dagger is true")
    -- classID 4 -> nil
    assert_eq(Weights.WeaponUsable("WARRIOR", 4, 7), nil,
        "classID 4 is nil")
    -- Unknown class -> nil
    assert_eq(Weights.WeaponUsable("NOPE", 2, 7), nil,
        "unknown class is nil")
end

-- Forever class rules that differ from Classic or were missing.
function tests.WeightsForeverClassRules(ns, assert_eq)
    assert_eq(Weights.WeaponUsable("DRUID", 2, 6), true, "Druid polearm is true")
    assert_eq(Weights.WeaponUsable("HUNTER", 2, 16), true, "Hunter thrown is true")
    assert_eq(Weights.WeaponUsable("ROGUE", 2, 0), true, "Rogue one-handed axe is true")
    assert_eq(Weights.CLASSES.SHAMAN.dualWield, false, "Shaman cannot dual wield")
end

-- 9: Equip formats are closed.
function tests.WeightsEquipFormatsAreClosed(ns, assert_eq)
    local seen = {}
    for i = 1, #Weights.EQUIP_FORMATS do
        local ef = Weights.EQUIP_FORMATS[i]
        local count = select(2, ef.format:gsub("%%d", ""))
        assert_eq(count, 1,
            "EQUIP_FORMATS[" .. i .. "] has exactly one %d, got " .. count)
        assert_eq(ef.format:sub(-1), ".",
            "EQUIP_FORMATS[" .. i .. "] ends with '.'")
        local key = ef.key
        assert_eq(key:sub(1, 9), "ITEM_MOD_",
            "EQUIP_FORMATS[" .. i .. "] key starts with ITEM_MOD_")
        assert_eq(key:sub(-6), "_SHORT",
            "EQUIP_FORMATS[" .. i .. "] key ends with _SHORT")
        assert_eq(seen[key], nil,
            "EQUIP_FORMATS key " .. key .. " is not duplicated")
        seen[key] = true
    end
end

-- 10: Equip pair formats are closed.
function tests.WeightsEquipPairFormatsAreClosed(ns, assert_eq)
    for i = 1, #Weights.EQUIP_PAIR_FORMATS do
        local epf = Weights.EQUIP_PAIR_FORMATS[i]
        local count = select(2, epf.format:gsub("%%d", ""))
        assert_eq(count, 2,
            "EQUIP_PAIR_FORMATS[" .. i .. "] has exactly two %d, got " .. count)
        assert_eq(epf.format:sub(-1), ".",
            "EQUIP_PAIR_FORMATS[" .. i .. "] ends with '.'")
        local keys = epf.keys
        assert_eq(type(keys), "table",
            "EQUIP_PAIR_FORMATS[" .. i .. "] keys is a table")
        assert_eq(#keys, 2,
            "EQUIP_PAIR_FORMATS[" .. i .. "] has exactly two keys")
        for ki = 1, 2 do
            local key = keys[ki]
            assert_eq(key:sub(1, 9), "ITEM_MOD_",
                "EQUIP_PAIR_FORMATS[" .. i .. "] key " .. ki .. " starts with ITEM_MOD_")
            assert_eq(key:sub(-6), "_SHORT",
                "EQUIP_PAIR_FORMATS[" .. i .. "] key " .. ki .. " ends with _SHORT")
        end
        assert_eq(keys[1] ~= keys[2], true,
            "EQUIP_PAIR_FORMATS[" .. i .. "] keys are distinct")
    end
end

-- 11: Margins are correct.
function tests.WeightsMargins(ns, assert_eq)
    assert_eq(near(Weights.MARGIN.armor, 0.05), true,
        "MARGIN.armor == 0.05, got " .. tostring(Weights.MARGIN.armor))
    assert_eq(near(Weights.MARGIN.weapon, 0.10), true,
        "MARGIN.weapon == 0.10, got " .. tostring(Weights.MARGIN.weapon))
    assert_eq(Weights.STALE_LEVEL_OFFSET, 9,
        "STALE_LEVEL_OFFSET == 9, got " .. tostring(Weights.STALE_LEVEL_OFFSET))
end

-- Helper: builds item spec for the fixture.
local function itemSpec(stats, extra)
    local spec = { stats = stats }
    if extra then
        for key, value in pairs(extra) do
            spec[key] = value
        end
    end
    return spec
end

-- Helper: builds a case table for the archetype fixtures.
-- The case table stores everything the loop needs.
local function nearEnough(a, b)
    return math.abs(a - b) < 1e-6
end

-- Equip format keys (from Weights.EQUIP_FORMATS) that get "Equip:" lines.
-- We check them against the fixture's tooltip generator: if a stat key
-- appears in EQUIP_FORMATS, the fixture adds an Equip line and we need
-- to set spell = "Equip effect" on that item spec.
local EQUIP_KEYS = {}
for i = 1, #Weights.EQUIP_FORMATS do
    EQUIP_KEYS[Weights.EQUIP_FORMATS[i].key] = true
end

-- Key short names (for writing the cases compactly).
-- We expand them to full key names below.
-- The test uses full key names everywhere, but the case definitions
-- use them through a local expansion function.
local S = {
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
    SPI = "ITEM_MOD_SPIRIT_SHORT",
    ARMOR = "RESISTANCE0_NAME",
    DPS = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
    DEF = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
    BLOCKV = "ITEM_MOD_BLOCK_VALUE_SHORT",
    HEAL = "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
    STR_MELEE = nil, -- not a key
    AGI_MELEE = nil,
    HUNTER_RANGED = nil,
    CASTER = nil,
    HEALER = nil,
    TANK = nil,
}

-- Archetype fixture cases.
local CASES = {}

-- Agility melee, ROGUE spec 1, INVTYPE_CHEST, 4/2
-- DRIVER
CASES[#CASES + 1] = {
    name = "AGI-DRIVER",
    class = "ROGUE", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2,
    worn = { [S.AGI] = 7, [S.STA] = 3, [S.ARMOR] = 40 },
    cand = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 },
    wornIlvl = 15, candIlvl = 18,
    wornScore = 11.2, candScore = 8.8,
    expect = "not",
}

-- AGI-GAIN
CASES[#CASES + 1] = {
    name = "AGI-GAIN",
    class = "ROGUE", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2,
    worn = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 },
    cand = { [S.AGI] = 8, [S.STA] = 2, [S.ARMOR] = 40 },
    wornIlvl = 18, candIlvl = 12,
    wornScore = 8.8, candScore = 12.4,
    expect = "upgrade",
}

-- WRONG-STATS
CASES[#CASES + 1] = {
    name = "AGI-WRONG-STATS",
    class = "ROGUE", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2,
    worn = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 },
    cand = { [S.INT] = 10, [S.SPI] = 6, [S.STA] = 4, [S.ARMOR] = 40 },
    wornIlvl = 18, candIlvl = 25,
    wornScore = 8.8, candScore = 1.6,
    expect = "not",
}

-- INSIDE-MARGIN
CASES[#CASES + 1] = {
    name = "AGI-INSIDE-MARGIN",
    class = "ROGUE", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 2,
    worn = { [S.AGI] = 10, [S.ARMOR] = 50 },
    cand = { [S.AGI] = 10, [S.STA] = 1, [S.ARMOR] = 50 },
    wornIlvl = 10, candIlvl = 30,
    wornScore = 15, candScore = 15.2,
    expect = "silent",
}

-- Strength melee, WARRIOR spec nil, INVTYPE_CHEST, 4/4
-- STR-GAIN
CASES[#CASES + 1] = {
    name = "STR-GAIN",
    class = "WARRIOR", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STR] = 6, [S.STA] = 4, [S.ARMOR] = 100 },
    cand = { [S.STR] = 8, [S.STA] = 2, [S.ARMOR] = 100 },
    wornIlvl = 30, candIlvl = 20,
    wornScore = 16.2, candScore = 19.6,
    expect = "upgrade",
}

-- STAMINA-ONLY
CASES[#CASES + 1] = {
    name = "STR-STAMINA-ONLY",
    class = "WARRIOR", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STR] = 6, [S.STA] = 4, [S.ARMOR] = 100 },
    cand = { [S.STA] = 12, [S.ARMOR] = 110 },
    wornIlvl = 20, candIlvl = 40,
    wornScore = 16.2, candScore = 6.9,
    expect = "not",
}

-- MIXED
CASES[#CASES + 1] = {
    name = "STR-MIXED",
    class = "WARRIOR", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STR] = 6, [S.STA] = 4, [S.ARMOR] = 100 },
    cand = { [S.STR] = 6, [S.AGI] = 3, [S.STA] = 4, [S.ARMOR] = 100 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 16.2, candScore = 19.2,
    expect = "upgrade",
}

-- ARMOR-ONLY-GAIN
CASES[#CASES + 1] = {
    name = "STR-ARMOR-ONLY-GAIN",
    class = "WARRIOR", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STR] = 6, [S.STA] = 4, [S.ARMOR] = 100 },
    cand = { [S.STR] = 6, [S.STA] = 4, [S.ARMOR] = 140 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 16.2, candScore = 17.4,
    expect = "upgrade",
}

-- TWO-HAND-INSIDE-MARGIN
CASES[#CASES + 1] = {
    name = "STR-TWO-HAND-INSIDE-MARGIN",
    class = "WARRIOR", spec = nil, level = 40,
    equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8,
    worn = { [S.STR] = 5, [S.DPS] = 20 },
    cand = { [S.STR] = 3, [S.DPS] = 21 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 290, candScore = 300,
    expect = "silent",
    speed = 3.4,
}

-- TWO-HAND-GAIN
CASES[#CASES + 1] = {
    name = "STR-TWO-HAND-GAIN",
    class = "WARRIOR", spec = nil, level = 40,
    equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 8,
    worn = { [S.STR] = 5, [S.DPS] = 20 },
    cand = { [S.STR] = 3, [S.DPS] = 23 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 290, candScore = 328,
    expect = "upgrade",
    speed = 3.4,
}

-- Tank, WARRIOR spec 3, INVTYPE_CHEST, 4/4
-- DPS-CHEST-FOR-A-TANK
-- TANK template: STA*2 + STR*0.8 + ARMOR*0.1
-- worn: STA 8*2 + STR 3*0.8 + ARMOR 150*0.1 = 16 + 2.4 + 15 = 33.4
-- cand: STR 9*0.8 + STA 3*2 + ARMOR 150*0.1 = 7.2 + 6 + 15 = 28.2
CASES[#CASES + 1] = {
    name = "TANK-DPS-CHEST-FOR-A-TANK",
    class = "WARRIOR", spec = 3, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STA] = 8, [S.STR] = 3, [S.ARMOR] = 150 },
    cand = { [S.STR] = 9, [S.STA] = 3, [S.ARMOR] = 150 },
    wornIlvl = 30, candIlvl = 30,
    wornScore = 33.4, candScore = 28.2,
    expect = "not",
}

-- TANK-GAIN
-- worn: STA 8*2 + STR 3*0.8 + ARMOR 150*0.1 = 33.4
-- cand: STA 10*2 + DEF 3*2 + ARMOR 150*0.1 = 20 + 6 + 15 = 41
CASES[#CASES + 1] = {
    name = "TANK-GAIN",
    class = "WARRIOR", spec = 3, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STA] = 8, [S.STR] = 3, [S.ARMOR] = 150 },
    cand = { [S.STA] = 10, [S.DEF] = 3, [S.ARMOR] = 150 },
    wornIlvl = 30, candIlvl = 30,
    wornScore = 33.4, candScore = 41,
    expect = "upgrade",
}

-- SHIELD
-- TANK: BLOCKV * 0.5
CASES[#CASES + 1] = {
    name = "TANK-SHIELD",
    class = "WARRIOR", spec = 3, level = 40,
    equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6,
    worn = { [S.STA] = 4, [S.BLOCKV] = 20, [S.ARMOR] = 400 },
    cand = { [S.STA] = 6, [S.BLOCKV] = 22, [S.ARMOR] = 380 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 58, candScore = 61,
    expect = "upgrade",
    -- blockv is an Equip format key, so items need spell = "Equip effect"
}

-- SAME-CHEST-OTHER-SPEC (WARRIOR spec 1, items swapped from DPS-CHEST)
CASES[#CASES + 1] = {
    name = "TANK-SAME-CHEST-OTHER-SPEC",
    class = "WARRIOR", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STR] = 9, [S.STA] = 3, [S.ARMOR] = 150 },
    cand = { [S.STA] = 8, [S.STR] = 3, [S.ARMOR] = 150 },
    wornIlvl = 30, candIlvl = 30,
    wornScore = 23.4, candScore = 12.9,
    expect = "not",
}

-- DPS-CHEST-FOR-A-TANK with spec 1 (worn tank chest, cand dps chest)
CASES[#CASES + 1] = {
    name = "TANK-DPS-CHEST-FOR-A-TANK-AS-FURY",
    class = "WARRIOR", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    worn = { [S.STA] = 8, [S.STR] = 3, [S.ARMOR] = 150 },
    cand = { [S.STR] = 9, [S.STA] = 3, [S.ARMOR] = 150 },
    wornIlvl = 30, candIlvl = 30,
    wornScore = 12.9, candScore = 23.4,
    expect = "upgrade",
}

-- Caster, MAGE spec nil, INVTYPE_CHEST, 4/1
-- LEATHER-FOR-A-MAGE-STATS
-- CASTER: INT*1 + STA*0.5 + SPI*0.3 + ARMOR*0.005
-- worn: 8*1 + 4*0.5 + 3*0.3 + 20*0.005 = 8 + 2 + 0.9 + 0.1 = 11.0
-- cand: 7*1 + 3*0.5 + 6*0.5 + 60*0.005 ... wait, STR and AGI have no weight, so 0
-- cand: STA 6*0.5 + ARMOR 60*0.005 = 3 + 0.3 = 3.3
CASES[#CASES + 1] = {
    name = "CASTER-LEATHER-FOR-A-MAGE-STATS",
    class = "MAGE", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 8, [S.STA] = 4, [S.SPI] = 3, [S.ARMOR] = 20 },
    cand = { [S.STR] = 7, [S.AGI] = 3, [S.STA] = 6, [S.ARMOR] = 60 },
    wornIlvl = 20, candIlvl = 40,
    wornScore = 11.0, candScore = 3.3,
    expect = "not",
}

-- INT-GAIN
-- worn: 11.0
-- cand: INT 10*1 + STA 4*0.5 + SPI 1*0.3 + ARMOR 20*0.005 = 10 + 2 + 0.3 + 0.1 = 12.4
CASES[#CASES + 1] = {
    name = "CASTER-INT-GAIN",
    class = "MAGE", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 8, [S.STA] = 4, [S.SPI] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 10, [S.STA] = 4, [S.SPI] = 1, [S.ARMOR] = 20 },
    wornIlvl = 20, candIlvl = 15,
    wornScore = 11.0, candScore = 12.4,
    expect = "upgrade",
}

-- SPIRIT-STAMINA
-- cand: INT 6*1 + STA 8*0.5 + SPI 6*0.3 + ARMOR 20*0.005 = 6 + 4 + 1.8 + 0.1 = 11.9
CASES[#CASES + 1] = {
    name = "CASTER-SPIRIT-STAMINA",
    class = "MAGE", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 8, [S.STA] = 4, [S.SPI] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 6, [S.STA] = 8, [S.SPI] = 6, [S.ARMOR] = 20 },
    wornIlvl = 20, candIlvl = 15,
    wornScore = 11.0, candScore = 11.9,
    expect = "upgrade",
}

-- INSIDE-MARGIN
-- cand: INT 8*1 + STA 4*0.5 + SPI 3*0.3 + ARMOR 25*0.005 = 8 + 2 + 0.9 + 0.125 = 11.025
CASES[#CASES + 1] = {
    name = "CASTER-INSIDE-MARGIN",
    class = "MAGE", spec = nil, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 8, [S.STA] = 4, [S.SPI] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 8, [S.STA] = 4, [S.SPI] = 3, [S.ARMOR] = 25 },
    wornIlvl = 20, candIlvl = 15,
    wornScore = 11.0, candScore = 11.025,
    expect = "silent",
}

-- Healer, PRIEST spec 1, INVTYPE_CHEST, 4/1
-- HEALER: SPI*0.8 + INT*1.2 + STA*0.3 + ARMOR*0.005
-- worn: INT 6*1.2 + SPI 6*0.8 + STA 3*0.3 + ARMOR 20*0.005 = 7.2 + 4.8 + 0.9 + 0.1 = 13.0
-- SHADOW-GEAR-FOR-A-HEALER cand: INT 8*1.2 + STA 5*0.3 + ARMOR 20*0.005 = 9.6 + 1.5 + 0.1 = 11.2
CASES[#CASES + 1] = {
    name = "HEALER-SHADOW-GEAR-FOR-A-HEALER",
    class = "PRIEST", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 6, [S.SPI] = 6, [S.STA] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 8, [S.STA] = 5, [S.ARMOR] = 20 },
    wornIlvl = 20, candIlvl = 30,
    wornScore = 13.0, candScore = 11.2,
    expect = "not",
}

-- SPIRIT-GAIN
-- cand: INT 6*1.2 + SPI 9*0.8 + STA 3*0.3 + ARMOR 20*0.005 = 7.2 + 7.2 + 0.9 + 0.1 = 15.4
CASES[#CASES + 1] = {
    name = "HEALER-SPIRIT-GAIN",
    class = "PRIEST", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 6, [S.SPI] = 6, [S.STA] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 6, [S.SPI] = 9, [S.STA] = 3, [S.ARMOR] = 20 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 13.0, candScore = 15.4,
    expect = "upgrade",
}

-- HEALING-EQUIP-LINE
-- HEALER: HEAL*2.0
-- cand: INT 5*1.2 + HEAL 12*2.0 + STA 3*0.3 + ARMOR 20*0.005 = 6 + 24 + 0.9 + 0.1 = 31
-- HEAL is an Equip line key, so spell = "Equip effect"
CASES[#CASES + 1] = {
    name = "HEALER-HEALING-EQUIP-LINE",
    class = "PRIEST", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 6, [S.SPI] = 6, [S.STA] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 5, [S.HEAL] = 12, [S.STA] = 3, [S.ARMOR] = 20 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 13.0, candScore = 31,
    expect = "upgrade",
}

-- INSIDE-MARGIN
-- cand: INT 6*1.2 + SPI 6*0.8 + STA 4*0.3 + ARMOR 20*0.005 = 7.2 + 4.8 + 1.2 + 0.1 = 13.3
CASES[#CASES + 1] = {
    name = "HEALER-INSIDE-MARGIN",
    class = "PRIEST", spec = 1, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    worn = { [S.INT] = 6, [S.SPI] = 6, [S.STA] = 3, [S.ARMOR] = 20 },
    cand = { [S.INT] = 6, [S.SPI] = 6, [S.STA] = 4, [S.ARMOR] = 20 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 13.0, candScore = 13.3,
    expect = "silent",
}

-- Hunter, HUNTER spec 2, INVTYPE_CHEST, 4/3
-- HUNTER_RANGED: AGI*2.2 + STA*0.4 + STR*0.4 + ARMOR*0.02
-- worn: AGI 8*2.2 + STA 4*0.4 + ARMOR 60*0.02 = 17.6 + 1.6 + 1.2 = 20.4
-- CHEST-STRENGTH-FOR-A-HUNTER cand: STR 8*0.4 + STA 6*0.4 + ARMOR 100*0.02 = 3.2 + 2.4 + 2.0 = 7.6
CASES[#CASES + 1] = {
    name = "HUNTER-CHEST-STRENGTH-FOR-A-HUNTER",
    class = "HUNTER", spec = 2, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 3,
    worn = { [S.AGI] = 8, [S.STA] = 4, [S.ARMOR] = 60 },
    cand = { [S.STR] = 8, [S.STA] = 6, [S.ARMOR] = 100 },
    wornIlvl = 20, candIlvl = 35,
    wornScore = 20.4, candScore = 7.6,
    expect = "not",
}

-- CHEST-AGILITY-GAIN
-- cand: AGI 10*2.2 + STA 3*0.4 + ARMOR 60*0.02 = 22 + 1.2 + 1.2 = 24.4
CASES[#CASES + 1] = {
    name = "HUNTER-CHEST-AGILITY-GAIN",
    class = "HUNTER", spec = 2, level = 40,
    equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 3,
    worn = { [S.AGI] = 8, [S.STA] = 4, [S.ARMOR] = 60 },
    cand = { [S.AGI] = 10, [S.STA] = 3, [S.ARMOR] = 60 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 20.4, candScore = 24.4,
    expect = "upgrade",
}

-- BOW-INSIDE-MARGIN
-- HUNTER_RANGED: AGI*2.2 + DPS*1.5 (melee) but ranged=true so DPS uses RANGED_DPS=20
-- worn: AGI 3*2.2 + DPS 18*20 = 6.6 + 360 = 366.6
-- cand: AGI 0 + DPS 20*20 = 400
-- margin is 0.10 (weapon), (400-366.6)/366.6 = 0.091... < 0.10 -> silent
CASES[#CASES + 1] = {
    name = "HUNTER-BOW-INSIDE-MARGIN",
    class = "HUNTER", spec = 2, level = 40,
    equipLoc = "INVTYPE_RANGED", classID = 2, subclassID = 2,
    worn = { [S.AGI] = 3, [S.DPS] = 18 },
    cand = { [S.DPS] = 20 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 366.6, candScore = 400,
    expect = "silent",
    speed = 2.6,
    ranged = true,
}

-- BOW-GAIN
-- cand: DPS 21*20 = 420, (420-366.6)/366.6 = 0.1456... > 0.10 -> upgrade
CASES[#CASES + 1] = {
    name = "HUNTER-BOW-GAIN",
    class = "HUNTER", spec = 2, level = 40,
    equipLoc = "INVTYPE_RANGED", classID = 2, subclassID = 2,
    worn = { [S.AGI] = 3, [S.DPS] = 18 },
    cand = { [S.DPS] = 21 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 366.6, candScore = 420,
    expect = "upgrade",
    speed = 2.6,
    ranged = true,
}

-- MELEE-WEAPON-INSIDE-MARGIN
-- HUNTER spec 2: AGI*2.2 + DPS*1.5 (melee, not ranged)
-- worn: AGI 4*2.2 + DPS 10*1.5 = 8.8 + 15 = 23.8
-- cand: AGI 6*2.2 + DPS 8*1.5 = 13.2 + 12 = 25.2
-- (25.2-23.8)/23.8 = 0.0588... < 0.10 (weapon margin) -> silent
CASES[#CASES + 1] = {
    name = "HUNTER-MELEE-WEAPON-INSIDE-MARGIN",
    class = "HUNTER", spec = 2, level = 40,
    equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7,
    worn = { [S.AGI] = 4, [S.DPS] = 10 },
    cand = { [S.AGI] = 6, [S.DPS] = 8 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 23.8, candScore = 25.2,
    expect = "silent",
    speed = 2.0,
}

-- MELEE-WEAPON-GAIN
-- cand: AGI 8*2.2 + DPS 8*1.5 = 17.6 + 12 = 29.6
-- (29.6-23.8)/23.8 = 0.2437 > 0.10 -> upgrade
CASES[#CASES + 1] = {
    name = "HUNTER-MELEE-WEAPON-GAIN",
    class = "HUNTER", spec = 2, level = 40,
    equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7,
    worn = { [S.AGI] = 4, [S.DPS] = 10 },
    cand = { [S.AGI] = 8, [S.DPS] = 8 },
    wornIlvl = 20, candIlvl = 20,
    wornScore = 23.8, candScore = 29.6,
    expect = "upgrade",
    speed = 2.0,
}

-- Determine which stat keys are Equip format keys so we can set spell on items.
local function isEquipKey(key)
    return EQUIP_KEYS[key] == true
end

-- Check if any stat in worn or cand needs spell = "Equip effect".
local function needsSpell(stats)
    if stats == nil then
        return false
    end
    for key in pairs(stats) do
        if isEquipKey(key) then
            return true
        end
    end
    return false
end

-- 11: Archetype fixtures (known-answer comparisons through Gear.Judge).
function tests.WeightsArchetypeFixtures(ns, assert_eq)
    for ci = 1, #CASES do
        local tc = CASES[ci]
        local name = tc.name

        -- Build items.
        local function buildItem(stats, ilvl, extra)
            local spec = { stats = stats }
            if stats and needsSpell(stats) then
                spec.spell = "Equip effect"
            end
            if tc.speed then
                spec.speed = tc.speed
            end
            if extra then
                for k, v in pairs(extra) do
                    spec[k] = v
                end
            end
            return spec
        end

        local wornStats = tc.worn
        local candStats = tc.cand
        local wornSpec = buildItem(wornStats, tc.wornIlvl)
        local candSpec = buildItem(candStats, tc.candIlvl)

        local items = {
            ["[Worn]"] = wornSpec,
            ["[Cand]"] = candSpec,
        }

        -- Determine slot number.
        local slots = Gear.SlotFor(tc.equipLoc)
        local slotNumber = slots and slots[1] or 16

        -- Build record.
        local recordSlots = {}
        recordSlots[slotNumber] = F.slot(9001, "[Worn]", tc.equipLoc)
        -- For two-handers, also clear the other hand.
        if tc.equipLoc == "INVTYPE_2HWEAPON" then
            recordSlots[16] = F.slot(9001, "[Worn]", tc.equipLoc)
            recordSlots[17] = nil
        end

        local record = F.record(tc.class, tc.level, recordSlots, {
            spec = tc.spec,
            specPoints = 40,
        })

        -- Build candidate item.
        local item = {
            itemID = 9002,
            link = "[Cand]",
            itemLevel = tc.candIlvl,
            equipLoc = tc.equipLoc,
            classID = tc.classID,
            subclassID = tc.subclassID,
        }

        -- Build api.
        local api = F.api(items)

        -- Determine if ranged slot.
        local ranged = tc.ranged or false
        if tc.equipLoc == "INVTYPE_RANGED"
            or tc.equipLoc == "INVTYPE_RANGEDRIGHT"
            or tc.equipLoc == "INVTYPE_THROWN" then
            ranged = true
        end

        -- Run inside withVerified.
        F.withVerified(Gear, tc.class, function()
            local row = Weights.Row(tc.class, tc.spec)

            -- Verify scores via Weights.Score.
            local actualWornScore = Weights.Score(row, wornStats, ranged)
            assert_eq(nearEnough(actualWornScore, tc.wornScore), true,
                name .. ": worn score expected " .. tc.wornScore
                .. ", got " .. actualWornScore)

            local actualCandScore = Weights.Score(row, candStats, ranged)
            assert_eq(nearEnough(actualCandScore, tc.candScore), true,
                name .. ": cand score expected " .. tc.candScore
                .. ", got " .. actualCandScore)

            -- Call Gear.Judge.
            local verdict = Gear.Judge(api, record, item)

            if tc.expect == "silent" then
                -- No verdict for silent cases.
                assert_eq(verdict, nil,
                    name .. ": expected nil verdict, got "
                    .. tostring(verdict) .. " (" .. tostring(verdict and verdict.verdict) .. ")")
            else
                -- Non-nil verdict.
                assert_eq(type(verdict), "table",
                    name .. ": expected a verdict table, got " .. tostring(verdict))
                assert_eq(verdict.verdict, tc.expect,
                    name .. ": verdict expected " .. tc.expect
                    .. ", got " .. tostring(verdict.verdict))
                assert_eq(verdict.source, "stats",
                    name .. ": source expected stats, got "
                    .. tostring(verdict.source))

                if tc.expect == "upgrade" and tc.wornScore > 0 then
                    local expectedPercent = (tc.candScore - tc.wornScore) / tc.wornScore
                    assert_eq(nearEnough(verdict.percent, expectedPercent), true,
                        name .. ": percent expected " .. expectedPercent
                        .. ", got " .. tostring(verdict.percent))
                else
                    assert_eq(verdict.percent, nil,
                        name .. ": percent expected nil, got "
                        .. tostring(verdict.percent))
                end
            end
        end)
    end
end

return tests