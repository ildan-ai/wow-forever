local _, ns = ...

local Gear = ns.Gear
local Weights = {}
Gear.Weights = Weights

-- Weights are our own numbers from stat priorities per role, non-negative,
-- in "attack power equivalent" units.  Every class is switched on; the
-- verified flag stays only so a class can be switched off.  A tree or level
-- band with no weight row still gives no verdict.

Weights.ARMOR_KEY = "RESISTANCE0_NAME"
Weights.DPS_KEY = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"
Weights.RANGED_DPS_KEY = "RANGED_DPS"

Weights.MARGIN = { armor = 0.05, weapon = 0.10 }
-- A margin twice the verdict threshold counts as wide.
Weights.WIDE_MARGIN_FACTOR = 2
Weights.STALE_LEVEL_OFFSET = 9

-- Level band switch: below this level the leveling row is used, at or
-- above it the endgame row.
Weights.ENDGAME_LEVEL = 60

Weights.NO_LINE_KEYS = {
    [Weights.ARMOR_KEY] = true,
    [Weights.DPS_KEY] = true,
    ["RESISTANCE1_NAME"] = true,
    ["RESISTANCE2_NAME"] = true,
    ["RESISTANCE3_NAME"] = true,
    ["RESISTANCE4_NAME"] = true,
    ["RESISTANCE5_NAME"] = true,
    ["RESISTANCE6_NAME"] = true,
}

Weights.NEUTRAL_KEYS = {
    ["ITEM_MOD_HEALTH_SHORT"] = true,
    ["ITEM_MOD_MANA_SHORT"] = true,
    ["ITEM_MOD_HEALTH_REGENERATION_SHORT"] = true,
    ["RESISTANCE1_NAME"] = true,
    ["RESISTANCE2_NAME"] = true,
    ["RESISTANCE3_NAME"] = true,
    ["RESISTANCE4_NAME"] = true,
    ["RESISTANCE5_NAME"] = true,
    ["RESISTANCE6_NAME"] = true,
}

-- Band rows for the specs where three or more independent publishers agree
-- on a row.  A row ships where they agree on its top stat, and its agreement
-- depth says how many stats they agree on.  Every row lists every key from
-- ALL_DEFAULT_KEYS (defaultRow starts them all at 0 and then overwrites from
-- the template).

-- Only the stats named in each row's comment come from the publishers.  The
-- other small weights (Stamina, armor, mana regeneration, melee weapon DPS
-- and the like) are our own tie-breakers, all set below the second agreed
-- stat, so that giving up armor or Stamina still costs score.  Ranged
-- weapon DPS in the Beast Mastery row is an agreed stat, not a tie-breaker.
-- Melee weapon DPS in the Rogue, Retribution and Enhancement leveling rows is
-- not a tie-breaker either: the owner ruled it heavy, because melee damage
-- while leveling comes mostly from the weapon.

-- Shadow Priest at 60: Hit, then spell damage, then crit; then Intellect,
-- then Spirit.  Rests on Warcraft Tavern, Icy Veins and wow.gg (counted as
-- one publisher), Conquest Capped, Method, Mobalytics.
-- Hit only counts at endgame.
local SHADOW_ENDGAME = {
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.4,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.6,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
    ["RANGED_DPS"] = 1.0,
}

-- Restoration Druid at 60: Healing power, then Intellect, then Spirit;
-- healers do not value Hit.  Rests on Method, Conquest Capped, Icy Veins
-- and wow.gg (counted as one publisher).
-- Damage and healing spell power is healing power too.
local RESTORATION_DRUID_ENDGAME = {
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.2,
    ["ITEM_MOD_SPIRIT_SHORT"] = 1.0,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.6,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
}

-- Restoration Shaman at 60: Healing power, then crit, then Intellect;
-- healers do not value Hit.  Rests on Icy Veins and wow.gg (counted as one
-- publisher), Conquest Capped, Method.
-- Damage and healing spell power is healing power too.
local RESTORATION_SHAMAN_ENDGAME = {
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.2,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.6,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.4,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
}

-- Beast Mastery Hunter below 60: Ranged weapon DPS and Agility first, then
-- Hit.  Rests on wow.gg, Warcraft Tavern, wowhandbook, Mobalytics.
local BEAST_MASTERY_LEVELING = {
    ["RANGED_DPS"] = 20,
    ["ITEM_MOD_AGILITY_SHORT"] = 2.2,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.2,
    ["ITEM_MOD_RANGED_ATTACK_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 0.5,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.4,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.4,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.4,
    ["RESISTANCE0_NAME"] = 0.02,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 1.0,
}

-- Mage, all three trees, below 60: Spell power first, then Intellect.  Rests
-- on Warcraft Tavern, Method, Kami-labs.
-- Hit matters little against same level mobs while leveling.
local MAGE_LEVELING = {
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.8,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.6,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.4,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
    ["RANGED_DPS"] = 1.0,
}

-- Arcane: Intellect is worth more (Arcane Blast, Arcane Mind) but still below
-- spell power.  Rests on Warcraft Tavern, RankedBoost.
-- Built by copying MAGE_LEVELING and overriding Intellect.
local function copyAndOverride(base, overrides)
    local t = {}
    for k, v in pairs(base) do
        t[k] = v
    end
    for k, v in pairs(overrides) do
        t[k] = v
    end
    return t
end
local MAGE_LEVELING_ARCANE = copyAndOverride(MAGE_LEVELING, {
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.5,
})

-- Protection Paladin at 60: Defense first, then Stamina.  Rests on Method,
-- wowhandbook, Mobalytics.
local PROTECTION_PALADIN_ENDGAME = {
    ["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 1.8,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = 1.0,
    ["ITEM_MOD_PARRY_RATING_SHORT"] = 1.0,
    ["ITEM_MOD_BLOCK_RATING_SHORT"] = 0.8,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.6,
    ["ITEM_MOD_AGILITY_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_BLOCK_VALUE_SHORT"] = 0.4,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.3,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 0.3,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.2,
    ["RESISTANCE0_NAME"] = 0.1,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 4,
    ["RANGED_DPS"] = 1,
}

-- Retribution Paladin at 60: Hit first, then Expertise.  Rests on Icy Veins
-- and wow.gg (counted as one publisher), Method, Wowhead.
-- Expertise has no stat key yet, so it is not weighted; items carrying it get
-- no verdict.
-- Champion of the Light turns Intellect into spell power, so Intellect has
-- weight (Warcraft Tavern, Method); the order of Strength, spell power and
-- Crit below the second stat is ours.
local RETRIBUTION_PALADIN_ENDGAME = {
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.4,
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.5,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.2,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 1.0,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 0.8,
    ["ITEM_MOD_AGILITY_SHORT"] = 0.5,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.03,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
    ["RANGED_DPS"] = 1,
}

-- Rogue, all three trees, at 60: Hit, then Agility, then crit.  An owner
-- exception to the three-publisher bar: the publishers agree on this order
-- only once weapon damage and Expertise are set aside (Ranked Boost gives it
-- outright; Icy Veins puts weapon damage between Agility and crit; Conquest
-- Capped and Method lead with weapon damage and group Hit with Expertise;
-- wow.gg leads with Expertise).  Expertise has
-- no stat key yet.  Weapon DPS is weighted per point of DPS as in the
-- Retribution row; only weapons carry it, and Conquest Capped and Method
-- rank weapon damage first.
local ROGUE_ENDGAME = {
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.4,
    ["ITEM_MOD_AGILITY_SHORT"] = 1.8,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.2,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.5,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.5,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.03,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
    ["RANGED_DPS"] = 1,
}

-- Rogue, all three trees, below 60: Crit, then Agility, then Attack Power
-- and Strength.  An owner exception to the three-publisher bar: only the
-- Warcraft Tavern Forever leveling guide ranks leveling stats for this
-- ruleset, and it gives this order for every build.  Hit matters little
-- against same level mobs while leveling.  Weapon DPS is weighted as in the
-- endgame row by owner ruling, though the guide does not list it.
local ROGUE_LEVELING = {
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_AGILITY_SHORT"] = 1.8,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.9,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.9,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.4,
    ["RESISTANCE0_NAME"] = 0.03,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
    ["RANGED_DPS"] = 1,
}

-- Shadow Priest below 60: Intellect and spell damage first, then Stamina
-- and Spirit.  An owner exception to the three-publisher bar: only the
-- Warcraft Tavern Forever leveling guide ranks leveling stats for this
-- spec on this ruleset.  Intellect ties spell damage as the guide lists
-- them on one line.
local SHADOW_LEVELING = {
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 2.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 1.0,
    ["ITEM_MOD_SPIRIT_SHORT"] = 1.0,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.5,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
    ["RANGED_DPS"] = 1.0,
}

-- Arms Warrior below 60: weapon DPS, then Strength and Attack Power, then
-- Stamina, then Agility.  An owner exception to the three-publisher bar:
-- only the Warcraft Tavern Forever leveling guide ranks leveling stats for
-- this spec on this ruleset.  Weapon DPS is weighted as in the Rogue rows.
local ARMS_WARRIOR_LEVELING = {
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.8,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 1.8,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.6,
    ["ITEM_MOD_AGILITY_SHORT"] = 0.4,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.3,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.03,
    ["RANGED_DPS"] = 1,
}

-- Retribution Paladin below 60: Strength and Attack Power, then Stamina,
-- then spell power, then Intellect.  An owner exception to the
-- three-publisher bar: only the Warcraft Tavern Forever leveling guide
-- ranks leveling stats for this spec on this ruleset.  Weapon DPS is
-- weighted as in the Rogue rows by owner ruling, though the guide does not
-- list it.
local RETRIBUTION_PALADIN_LEVELING = {
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.8,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 1.8,
    ["ITEM_MOD_STAMINA_SHORT"] = 1.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 0.8,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 0.8,
    ["ITEM_MOD_INTELLECT_SHORT"] = 0.6,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.3,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.03,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
}

-- Feral Druid below 60: Strength, Agility and Attack Power first (feral
-- attack power counts as attack power), then Stamina, Intellect and Spirit.
-- An owner exception to the three-publisher bar: only the Warcraft Tavern
-- Forever leveling guide ranks leveling stats for this spec on this
-- ruleset.  Weapon DPS weighs 0 because feral forms ignore it.
local FERAL_DRUID_LEVELING = {
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.8,
    ["ITEM_MOD_AGILITY_SHORT"] = 1.8,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 1.8,
    ["ITEM_MOD_FERAL_ATTACK_POWER_SHORT"] = 1.8,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.8,
    ["ITEM_MOD_INTELLECT_SHORT"] = 0.8,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.8,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.4,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.03,
}

-- Enhancement Shaman below 60: Hit, then Strength, then Intellect, then
-- crit, then spell damage, then Agility.  An owner exception to the
-- three-publisher bar: only the Warcraft Tavern Forever leveling guide
-- ranks leveling stats for this spec on this ruleset.  Expertise has no
-- stat key yet, so it is not weighted.  Weapon DPS is weighted as in the
-- Rogue rows by owner ruling, though the guide does not list it.
local ENHANCEMENT_SHAMAN_LEVELING = {
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.8,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.9,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.9,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 0.8,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 0.8,
    ["ITEM_MOD_AGILITY_SHORT"] = 0.7,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.5,
    ["RESISTANCE0_NAME"] = 0.03,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
}

-- Elemental Shaman at 60: Hit and spell power are the top two; only two
-- publishers give their order, so they tie.  Rests on Icy Veins and wow.gg
-- (counted as one publisher), Conquest Capped, Method, Mobalytics, RankedBoost.
local ELEMENTAL_SHAMAN_ENDGAME = {
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.3,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.2,
    ["RESISTANCE0_NAME"] = 0.005,
    ["RANGED_DPS"] = 1.0,
}

-- Protection Warrior at 60: Stamina first; then Defense, Dodge, Parry, Block.
-- Rests on Icy Veins/wow.gg, Method, Mobalytics.  Only the main stat is
-- agreed.
local WARRIOR_PROTECTION_ENDGAME = {
    ["ITEM_MOD_STAMINA_SHORT"] = 2.0,
    ["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = 1.0,
    ["ITEM_MOD_PARRY_RATING_SHORT"] = 1.0,
    ["ITEM_MOD_BLOCK_RATING_SHORT"] = 0.8,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.6,
    ["ITEM_MOD_AGILITY_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_BLOCK_VALUE_SHORT"] = 0.4,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.3,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.2,
    ["RESISTANCE0_NAME"] = 0.1,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 4,
    ["RANGED_DPS"] = 1,
}

-- Discipline Priest at 60: Healing Power and Spell Power tie; then Intellect,
-- mana per 5 sec.  Rests on Warcraft Tavern, Icy Veins/wow.gg, Conquest
-- Capped.  Only the main stat is agreed.
local PRIEST_DISCIPLINE_ENDGAME = {
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.2,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 1.0,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.6,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
}

-- Holy Priest at 60: Healing Power and Spell Power tie; then Spirit, mana
-- per 5 sec.  Rests on Icy Veins/wow.gg, Conquest Capped, Method.  Only the
-- main stat is agreed.
local PRIEST_HOLY_ENDGAME = {
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPIRIT_SHORT"] = 1.0,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 1.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 0.9,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
}

-- Warlock, all three trees, below 60: Spell Power and Spell Damage tie; then
-- Intellect, Crit.  Rests on Warcraft Tavern, Method, wow.gg.  Only the main
-- stat is agreed.
local WARLOCK_LEVELING = {
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.8,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.6,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.4,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.005,
    ["RANGED_DPS"] = 1.0,
}

-- Elemental Shaman below 60: Spell Power and Spell Damage tie; then
-- Intellect, Crit.  Rests on Icy Veins, Mobalytics, Warcraft Tavern.  Only
-- the main stat is agreed.
local ELEMENTAL_SHAMAN_LEVELING = {
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.8,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.6,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 0.4,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.2,
    ["RESISTANCE0_NAME"] = 0.005,
}

-- Every key that can appear in a row, used so defaultRow lists every key.
local ALL_DEFAULT_KEYS = {
    ["ITEM_MOD_STRENGTH_SHORT"] = true,
    ["ITEM_MOD_AGILITY_SHORT"] = true,
    ["ITEM_MOD_STAMINA_SHORT"] = true,
    ["ITEM_MOD_INTELLECT_SHORT"] = true,
    ["ITEM_MOD_SPIRIT_SHORT"] = true,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = true,
    ["ITEM_MOD_RANGED_ATTACK_POWER_SHORT"] = true,
    ["ITEM_MOD_FERAL_ATTACK_POWER_SHORT"] = true,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = true,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = true,
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = true,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = true,
    ["ITEM_MOD_HIT_RATING_SHORT"] = true,
    ["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"] = true,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = true,
    ["ITEM_MOD_PARRY_RATING_SHORT"] = true,
    ["ITEM_MOD_BLOCK_RATING_SHORT"] = true,
    ["ITEM_MOD_BLOCK_VALUE_SHORT"] = true,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = true,
    ["RESISTANCE0_NAME"] = true,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = true,
    ["RANGED_DPS"] = true,
}

-- Builds a row: every key from ALL_DEFAULT_KEYS set to 0, then overwritten
-- from the template, so every row lists every key.
local function defaultRow(template)
    local r = {}
    for key in pairs(ALL_DEFAULT_KEYS) do
        r[key] = 0
    end
    for key, value in pairs(template) do
        r[key] = value
    end
    return r
end

local SHADOW_ENDGAME_ROW = defaultRow(SHADOW_ENDGAME)
local RESTORATION_DRUID_ENDGAME_ROW = defaultRow(RESTORATION_DRUID_ENDGAME)
local RESTORATION_SHAMAN_ENDGAME_ROW = defaultRow(RESTORATION_SHAMAN_ENDGAME)
local BEAST_MASTERY_LEVELING_ROW = defaultRow(BEAST_MASTERY_LEVELING)
local MAGE_LEVELING_ROW = defaultRow(MAGE_LEVELING)
local MAGE_LEVELING_ARCANE_ROW = defaultRow(MAGE_LEVELING_ARCANE)
local PROTECTION_PALADIN_ENDGAME_ROW = defaultRow(PROTECTION_PALADIN_ENDGAME)
local RETRIBUTION_PALADIN_ENDGAME_ROW = defaultRow(RETRIBUTION_PALADIN_ENDGAME)
local ROGUE_ENDGAME_ROW = defaultRow(ROGUE_ENDGAME)
local ROGUE_LEVELING_ROW = defaultRow(ROGUE_LEVELING)
local ELEMENTAL_SHAMAN_ENDGAME_ROW = defaultRow(ELEMENTAL_SHAMAN_ENDGAME)
local WARRIOR_PROTECTION_ENDGAME_ROW = defaultRow(WARRIOR_PROTECTION_ENDGAME)
local PRIEST_DISCIPLINE_ENDGAME_ROW = defaultRow(PRIEST_DISCIPLINE_ENDGAME)
local PRIEST_HOLY_ENDGAME_ROW = defaultRow(PRIEST_HOLY_ENDGAME)
local WARLOCK_LEVELING_ROW = defaultRow(WARLOCK_LEVELING)
local ELEMENTAL_SHAMAN_LEVELING_ROW = defaultRow(ELEMENTAL_SHAMAN_LEVELING)
local SHADOW_LEVELING_ROW = defaultRow(SHADOW_LEVELING)
local ARMS_WARRIOR_LEVELING_ROW = defaultRow(ARMS_WARRIOR_LEVELING)
local RETRIBUTION_PALADIN_LEVELING_ROW = defaultRow(RETRIBUTION_PALADIN_LEVELING)
local FERAL_DRUID_LEVELING_ROW = defaultRow(FERAL_DRUID_LEVELING)
local ENHANCEMENT_SHAMAN_LEVELING_ROW = defaultRow(ENHANCEMENT_SHAMAN_LEVELING)

-- A tree and level band with no row here has no verdict: a row ships only
-- where three or more independent publishers agree on the top two stats, or
-- where the owner ruled an exception (the Rogue rows and the owner-ruled
-- leveling rows for Shadow, Arms, Retribution, Feral and Enhancement).
-- Every class is switched on; a class with no rows here (none yet for one of them) stays quiet.
Weights.CLASSES = {
    WARRIOR = {
        verified = true,
        dualWield = true,
        trees = {
            [1] = { leveling = ARMS_WARRIOR_LEVELING_ROW },
            [3] = { endgame = WARRIOR_PROTECTION_ENDGAME_ROW },
        },
    },
    PALADIN = {
        verified = true,
        dualWield = false,
        trees = {
            [2] = { endgame = PROTECTION_PALADIN_ENDGAME_ROW },
            [3] = { endgame = RETRIBUTION_PALADIN_ENDGAME_ROW,
                    leveling = RETRIBUTION_PALADIN_LEVELING_ROW },
        },
    },
    HUNTER = {
        verified = true,
        dualWield = true,
        trees = {
            [1] = { leveling = BEAST_MASTERY_LEVELING_ROW },
        },
    },
    ROGUE = {
        verified = true,
        dualWield = true,
        trees = {
            [1] = { endgame = ROGUE_ENDGAME_ROW, leveling = ROGUE_LEVELING_ROW },
            [2] = { endgame = ROGUE_ENDGAME_ROW, leveling = ROGUE_LEVELING_ROW },
            [3] = { endgame = ROGUE_ENDGAME_ROW, leveling = ROGUE_LEVELING_ROW },
        },
    },
    PRIEST = {
        verified = true,
        dualWield = false,
        trees = {
            [1] = { endgame = PRIEST_DISCIPLINE_ENDGAME_ROW },
            [2] = { endgame = PRIEST_HOLY_ENDGAME_ROW },
            [3] = { endgame = SHADOW_ENDGAME_ROW, leveling = SHADOW_LEVELING_ROW },
        },
    },
    -- Shamans cannot dual wield on Forever.
    SHAMAN = {
        verified = true,
        dualWield = false,
        trees = {
            [1] = { endgame = ELEMENTAL_SHAMAN_ENDGAME_ROW, leveling = ELEMENTAL_SHAMAN_LEVELING_ROW },
            [2] = { leveling = ENHANCEMENT_SHAMAN_LEVELING_ROW },
            [3] = { endgame = RESTORATION_SHAMAN_ENDGAME_ROW },
        },
    },
    MAGE = {
        verified = true,
        dualWield = false,
        trees = {
            [1] = { leveling = MAGE_LEVELING_ARCANE_ROW },
            [2] = { leveling = MAGE_LEVELING_ROW },
            [3] = { leveling = MAGE_LEVELING_ROW },
        },
    },
    WARLOCK = {
        verified = true,
        dualWield = false,
        trees = {
            [1] = { leveling = WARLOCK_LEVELING_ROW },
            [2] = { leveling = WARLOCK_LEVELING_ROW },
            [3] = { leveling = WARLOCK_LEVELING_ROW },
        },
    },
    DRUID = {
        verified = true,
        dualWield = false,
        trees = {
            [2] = { leveling = FERAL_DRUID_LEVELING_ROW },
            [3] = { endgame = RESTORATION_DRUID_ENDGAME_ROW },
        },
    },
}

Weights.ARMOR_BY_CLASS = {
    WARRIOR = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true, [3] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true, [4] = true } },
        },
        shield = true,
    },
    PALADIN = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true, [3] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true, [4] = true } },
        },
        shield = true,
    },
    HUNTER = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true } },
        },
        shield = false,
    },
    ROGUE = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
        },
        shield = false,
    },
    PRIEST = {
        steps = {
            { level = 1, subclasses = { [1] = true } },
        },
        shield = false,
    },
    SHAMAN = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true } },
        },
        shield = true,
    },
    MAGE = {
        steps = {
            { level = 1, subclasses = { [1] = true } },
        },
        shield = false,
    },
    WARLOCK = {
        steps = {
            { level = 1, subclasses = { [1] = true } },
        },
        shield = false,
    },
    DRUID = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
        },
        shield = false,
    },
}

Weights.WEAPONS_BY_CLASS = {
    WARRIOR = {
        [0] = true, [1] = true, [2] = true, [3] = true, [4] = true,
        [5] = true, [6] = true, [7] = true, [8] = true, [10] = true,
        [13] = true, [15] = true, [16] = true, [18] = true,
    },
    PALADIN = {
        [0] = true, [1] = true, [4] = true, [5] = true, [6] = true,
        [7] = true, [8] = true,
    },
    HUNTER = {
        [0] = true, [1] = true, [2] = true, [3] = true, [6] = true,
        [7] = true, [8] = true, [10] = true, [13] = true, [15] = true,
        [16] = true, [18] = true,
    },
    ROGUE = {
        [0] = true, [2] = true, [3] = true, [4] = true, [7] = true,
        [13] = true, [15] = true, [16] = true, [18] = true,
    },
    PRIEST = {
        [4] = true, [10] = true, [15] = true, [19] = true,
    },
    SHAMAN = {
        [0] = true, [1] = true, [4] = true, [5] = true, [10] = true,
        [13] = true, [15] = true,
    },
    MAGE = {
        [7] = true, [10] = true, [15] = true, [19] = true,
    },
    WARLOCK = {
        [7] = true, [10] = true, [15] = true, [19] = true,
    },
    -- Polearms are new for Druids on Forever.
    DRUID = {
        [4] = true, [5] = true, [6] = true, [10] = true, [13] = true,
        [15] = true,
    },
}

-- These wordings are recorded from the client in game (entries read from
-- the client: "+%d Attack Power." and "Increases damage and healing done
-- by magical spells and effects by up to %d.") and anything not listed
-- means no verdict.
Weights.EQUIP_FORMATS = {
    { format = "+%d Attack Power.", key = "ITEM_MOD_ATTACK_POWER_SHORT" },
    { format = "Increases ranged attack power by %d.", key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
    { format = "+%d Attack Power when fighting Cats, Bears, Dire Bears, and Moonkin forms only.", key = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" },
    { format = "Increases damage and healing done by magical spells and effects by up to %d.", key = "ITEM_MOD_SPELL_POWER_SHORT" },
    { format = "Increases healing done by spells and effects by up to %d.", key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
    { format = "Increases damage done by magical spells and effects by up to %d.", key = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" },
    { format = "Restores %d mana per 5 sec.", key = "ITEM_MOD_MANA_REGENERATION_SHORT" },
    { format = "Increases your defense skill by %d.", key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
    { format = "Increases your chance to dodge an attack by %d.", key = "ITEM_MOD_DODGE_RATING_SHORT" },
    { format = "Increases your chance to parry an attack by %d.", key = "ITEM_MOD_PARRY_RATING_SHORT" },
    { format = "Increases the block value of your shield by %d.", key = "ITEM_MOD_BLOCK_VALUE_SHORT" },
}

-- Pair formats: one Equip line explains two stats.  The wording was
-- recorded from the client in game and anything not listed means no
-- verdict.  The first %d maps to keys[1], the second to keys[2].
Weights.EQUIP_PAIR_FORMATS = {
    { format = "Increases healing done by up to %d and damage done by up to %d for all magical spells and effects.",
      keys = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" } },
}

function Weights.IsVerified(class)
    local entry = Weights.CLASSES[class]
    if type(entry) ~= "table" then
        return false
    end
    return entry.verified == true
end

-- Returns the weight row for a class, tree and level band, or nil when
-- there is no row: spec must be a whole number 1..3, level a number, and
-- the band is "endgame" when level >= Weights.ENDGAME_LEVEL, else
-- "leveling".  A tree and band with no row returns nil (no verdict).
function Weights.Row(class, spec, level)
    local entry = Weights.CLASSES[class]
    if type(entry) ~= "table" then
        return nil
    end
    if type(spec) ~= "number" or math.floor(spec) ~= spec
        or spec < 1 or spec > 3 then
        return nil
    end
    if type(level) ~= "number" then
        return nil
    end
    local band = level >= Weights.ENDGAME_LEVEL and "endgame" or "leveling"
    local trees = entry.trees
    if type(trees) ~= "table" then
        return nil
    end
    return trees[spec] and trees[spec][band] or nil
end

function Weights.IsKnown(class, key)
    local entry = Weights.CLASSES[class]
    if type(entry) ~= "table" then
        return false
    end
    if ALL_DEFAULT_KEYS[key] or Weights.NEUTRAL_KEYS[key] then
        return true
    end
    return false
end

function Weights.Score(row, stats, ranged)
    if type(row) ~= "table" then
        return 0
    end
    if type(stats) ~= "table" then
        return 0
    end
    local total = 0
    for key, value in pairs(stats) do
        if type(value) == "number" then
            local weight
            if key == Weights.DPS_KEY then
                if ranged then
                    weight = row[Weights.RANGED_DPS_KEY]
                else
                    weight = row[Weights.DPS_KEY]
                end
            else
                weight = row[key]
            end
            if type(weight) == "number" then
                total = total + weight * value
            end
        end
    end
    return total
end

function Weights.ArmorUsable(class, level, classID, subclassID, equipLoc)
    local entry = Weights.ARMOR_BY_CLASS[class]
    if type(entry) ~= "table" then
        return nil
    end
    if classID ~= 4 then
        return nil
    end
    if type(subclassID) ~= "number" then
        return nil
    end
    -- Exempt slots: these never get an armor verdict.
    if equipLoc == "INVTYPE_CLOAK" or equipLoc == "INVTYPE_NECK"
        or equipLoc == "INVTYPE_FINGER" or equipLoc == "INVTYPE_TRINKET" then
        return true
    end
    -- Relics and subclass 0 are not an armor wear check.
    if subclassID == 0 then
        return true
    end
    if subclassID == 6 then
        -- Shield: governed by the shield flag.
        return entry.shield
    end
    if subclassID >= 1 and subclassID <= 4 then
        if type(level) ~= "number" then
            return nil
        end
        -- Walk steps in reverse to find the step matching the level.
        local steps = entry.steps
        local found = nil
        for i = #steps, 1, -1 do
            local step = steps[i]
            if level >= step.level then
                found = step
                break
            end
        end
        if found == nil then
            return false
        end
        return found.subclasses[subclassID] == true
    end
    -- Any other subclassID (relics etc.) returns nil.
    return nil
end

function Weights.WeaponUsable(class, classID, subclassID)
    if classID ~= 2 then
        return nil
    end
    local entry = Weights.WEAPONS_BY_CLASS[class]
    if type(entry) ~= "table" then
        return nil
    end
    return entry[subclassID] == true
end

-- Agreement data per row, kept in a weak-keyed table so rows stay plain
-- stat -> weight tables that pairs() can iterate unchanged.
local AGREEMENTS = setmetatable({}, { __mode = "k" })

-- Registers agreement data for a row table.  Called right after building
-- each row.  depth is the number of individual stats in top; top is an
-- ordered list of stat keys (strings) or tables of tying keys.
local function agreed(row, depth, top)
    AGREEMENTS[row] = { depth = depth, top = top }
end

-- Register agreement for every existing row.
agreed(SHADOW_ENDGAME_ROW, 3,
    { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_CRIT_RATING_SHORT" })
agreed(RESTORATION_DRUID_ENDGAME_ROW, 3,
    { "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT" })
agreed(RESTORATION_SHAMAN_ENDGAME_ROW, 3,
    { "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_INTELLECT_SHORT" })
agreed(BEAST_MASTERY_LEVELING_ROW, 2,
    { { "RANGED_DPS", "ITEM_MOD_AGILITY_SHORT" } })
agreed(MAGE_LEVELING_ROW, 2,
    { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_INTELLECT_SHORT" })
agreed(MAGE_LEVELING_ARCANE_ROW, 2,
    { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_INTELLECT_SHORT" })
agreed(PROTECTION_PALADIN_ENDGAME_ROW, 2,
    { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "ITEM_MOD_STAMINA_SHORT" })
agreed(RETRIBUTION_PALADIN_ENDGAME_ROW, 2,
    { "ITEM_MOD_HIT_RATING_SHORT", "Expertise" })
-- Owner exception, not a three-publisher agreement.
agreed(ROGUE_ENDGAME_ROW, 3,
    { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_CRIT_RATING_SHORT" })
-- Owner exception, not a three-publisher agreement.
agreed(ROGUE_LEVELING_ROW, 2,
    { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_AGILITY_SHORT" })
agreed(ELEMENTAL_SHAMAN_ENDGAME_ROW, 2,
    { { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_SPELL_POWER_SHORT" } })
-- New depth 1 rows.
agreed(WARRIOR_PROTECTION_ENDGAME_ROW, 1,
    { "ITEM_MOD_STAMINA_SHORT" })
agreed(PRIEST_DISCIPLINE_ENDGAME_ROW, 1,
    { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" })
agreed(PRIEST_HOLY_ENDGAME_ROW, 1,
    { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" })
agreed(WARLOCK_LEVELING_ROW, 1,
    { "ITEM_MOD_SPELL_POWER_SHORT" })
agreed(ELEMENTAL_SHAMAN_LEVELING_ROW, 1,
    { "ITEM_MOD_SPELL_POWER_SHORT" })
-- Owner exception, not a three-publisher agreement.
agreed(SHADOW_LEVELING_ROW, 5,
    { { "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" },
      { "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_SPIRIT_SHORT" } })
-- Owner exception, not a three-publisher agreement.
agreed(ARMS_WARRIOR_LEVELING_ROW, 3,
    { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT" } })
-- Owner exception, not a three-publisher agreement.
agreed(RETRIBUTION_PALADIN_LEVELING_ROW, 3,
    { { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT" }, "ITEM_MOD_STAMINA_SHORT" })
-- Owner exception, not a three-publisher agreement.
agreed(FERAL_DRUID_LEVELING_ROW, 7,
    { { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT", "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" },
      { "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT" } })
-- Owner exception, not a three-publisher agreement.
agreed(ENHANCEMENT_SHAMAN_LEVELING_ROW, 2,
    { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_STRENGTH_SHORT" })

-- Returns agreement data for a row, or nil if the row has no data.
function Weights.Agreement(row)
    return AGREEMENTS[row]
end

-- Lookup table for stat display names.
local STAT_NAMES = {
    ["ITEM_MOD_STRENGTH_SHORT"] = "Strength",
    ["ITEM_MOD_AGILITY_SHORT"] = "Agility",
    ["ITEM_MOD_STAMINA_SHORT"] = "Stamina",
    ["ITEM_MOD_INTELLECT_SHORT"] = "Intellect",
    ["ITEM_MOD_SPIRIT_SHORT"] = "Spirit",
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = "Attack Power",
    ["ITEM_MOD_RANGED_ATTACK_POWER_SHORT"] = "Ranged Attack Power",
    ["ITEM_MOD_FERAL_ATTACK_POWER_SHORT"] = "Attack Power",
    ["ITEM_MOD_SPELL_POWER_SHORT"] = "Spell Power",
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = "Spell Damage",
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = "Healing Power",
    ["ITEM_MOD_CRIT_RATING_SHORT"] = "Crit",
    ["ITEM_MOD_HIT_RATING_SHORT"] = "Hit",
    ["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"] = "Defense",
    ["ITEM_MOD_DODGE_RATING_SHORT"] = "Dodge",
    ["ITEM_MOD_PARRY_RATING_SHORT"] = "Parry",
    ["ITEM_MOD_BLOCK_RATING_SHORT"] = "Block",
    ["ITEM_MOD_BLOCK_VALUE_SHORT"] = "Block Value",
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = "Mana per 5 sec",
    ["RESISTANCE0_NAME"] = "Armor",
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = "Damage per second",
    ["RANGED_DPS"] = "Ranged damage per second",
}

-- Returns the fallback display name for a stat key, or nil for unknown keys.
function Weights.StatName(key)
    return STAT_NAMES[key]
end