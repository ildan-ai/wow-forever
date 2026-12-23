local _ = ...

-- MehloGear loads into its own namespace, never the shared one. Scan.lua
-- wires its own event frame at load time, so CreateFrame is stubbed the
-- same way the top of tests/mehlogear_test.lua stubs it. Restoring
-- _G.CreateFrame afterwards is not needed.
_G.CreateFrame = function()
    return { RegisterEvent = function() end, SetScript = function() end }
end

local gearNs = {}
for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "Scan.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", gearNs)
end
local Scan = gearNs.Scan
assert(type(Scan) == "table", "MehloGear did not define ns.Scan")

-- Builds an api-style table of client stat functions for Scan.ReadStats /
-- Scan.UpdateStats. `overrides` replaces or (when the value is the string
-- "absent") removes the named field.
local function fakeStatsApi(overrides)
    local api = {
        UnitStat = function(unit, index)
            return index * 100, index * 100 + 20, 20, 0
        end,
        UnitArmor = function(unit)
            return 1200, 1500, 1400, 300
        end,
        UnitAttackPower = function(unit)
            return 200, 50, -10
        end,
        UnitRangedAttackPower = function(unit)
            return 100, 0, 0
        end,
        UnitDefenseSkill = function(unit)
            return 300, 15
        end,
        UnitResistance = function(unit, damageClass)
            return damageClass * 10, damageClass * 10 + 1, damageClass * 10 + 5, 4
        end,
        GetCritChance = function() return 5.5 end,
        GetRangedCritChance = function() return 6.5 end,
        GetSpellCritChance = function() return 7.5 end,
        GetDodgeChance = function() return 3.5 end,
        GetParryChance = function() return 4.5 end,
        GetBlockChance = function() return 0 end,
        GetSpellBonusDamage = function(school)
            local t = { [2] = 50, [3] = 40, [4] = 60, [5] = 45, [6] = 70, [7] = 55 }
            return t[school]
        end,
        GetSpellBonusHealing = function() return 90 end,
        GetManaRegen = function() return 2, 6 end,
        GetExpertise = function() return 3, 2, 1 end,
        GetCombatRatingBonus = function(index) return index * 0.5 end,
        GetHitModifier = function() return 1 end,
        GetRangedHitModifier = function() return 2 end,
        GetSpellHitModifier = function() return 3 end,
        CR_HIT_MELEE = 6,
        CR_HIT_RANGED = 7,
        CR_HIT_SPELL = 8,
        InCombatLockdown = function() return false end,
        GetAuraDataByIndex = function(unit, index, filter) return nil end,
        UnitGUID = function() return "guid-war" end,
        time = function() return 777 end,
    }
    for name, value in pairs(overrides or {}) do
        if value == "absent" then
            api[name] = nil
        else
            api[name] = value
        end
    end
    return api
end

local tests = {}

function tests.ReadStatsAttributes(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi())
    assert_eq(r.status, "ok", "the attribute read is ok")
    local str = r.rows.STRENGTH
    assert_eq(str.value, 120, "strength value is current 100 + pos 20")
    assert_eq(str.base, 100, "strength base")
    assert_eq(str.pos, 20, "strength pos")
    assert_eq(str.neg, 0, "strength neg")
    local spirit = r.rows.SPIRIT
    assert_eq(spirit.value, 520, "spirit value is 4 * 100 + 120")
    assert_eq(spirit.base, 500, "spirit base")
end

function tests.ReadStatsArmorDefenseAttackPower(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi())
    local armor = r.rows.ARMOR
    assert_eq(armor.value, 1500, "armor value is the effective armor")
    assert_eq(armor.base, 1200, "armor base")
    assert_eq(armor.pos, 300, "armor pos is the bonus armor")
    local defense = r.rows.DEFENSE
    assert_eq(defense.value, 315, "defense value is 300 + 15")
    assert_eq(defense.base, 300, "defense base")
    assert_eq(defense.pos, 15, "defense pos")
    assert_eq(defense.neg, nil, "no defense neg")
    local meleeAP = r.rows.MELEE_AP
    assert_eq(meleeAP.value, 240, "melee AP is 200 + 50 - 10")
    assert_eq(meleeAP.base, 200, "melee AP base")
    assert_eq(meleeAP.pos, 50, "melee AP pos")
    assert_eq(meleeAP.neg, -10, "melee AP neg")
    local rangedAP = r.rows.RANGED_AP
    assert_eq(rangedAP.value, 100, "ranged AP value")
    assert_eq(rangedAP.base, 100, "ranged AP base")
    assert_eq(rangedAP.pos, 0, "ranged AP pos")
    assert_eq(rangedAP.neg, 0, "ranged AP neg")

    -- A negative defense modifier lands in neg, not in pos.
    local lowDefense = Scan.ReadStats(fakeStatsApi({
        UnitDefenseSkill = function() return 300, -5 end,
    }))
    assert_eq(lowDefense.rows.DEFENSE.value, 295, "defense value 300 - 5")
    assert_eq(lowDefense.rows.DEFENSE.pos, nil, "no defense pos with a negative modifier")
    assert_eq(lowDefense.rows.DEFENSE.neg, -5, "the negative defense modifier is neg")

    -- Armor with no bonus at all omits pos.
    local plainArmor = Scan.ReadStats(fakeStatsApi({
        UnitArmor = function() return 1200, 1200, 1200, 0 end,
    }))
    assert_eq(plainArmor.rows.ARMOR.pos, nil, "zero bonus armor omits pos")
end

function tests.ReadStatsRates(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi())
    assert_eq(r.rows.MELEE_CRIT.value, 5.5, "melee crit")
    assert_eq(r.rows.RANGED_CRIT.value, 6.5, "ranged crit")
    assert_eq(r.rows.SPELL_CRIT.value, 7.5, "spell crit")
    assert_eq(r.rows.DODGE.value, 3.5, "dodge")
    assert_eq(r.rows.PARRY.value, 4.5, "parry")
    assert_eq(r.rows.BLOCK.value, 0, "block")
    -- Hit: rating bonus for CR_HIT_MELEE = 6 is 6 * 0.5 = 3, plus modifier 1.
    assert_eq(r.rows.MELEE_HIT.value, 4, "melee hit is 3 + 1")
    assert_eq(r.rows.RANGED_HIT.value, 5.5, "ranged hit is 3.5 + 2")
    assert_eq(r.rows.SPELL_HIT.value, 7, "spell hit is 4 + 3")
    assert_eq(r.rows.EXPERTISE.value, 3, "expertise is the first return")
end

function tests.ReadStatsSpellAndResistance(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi())
    assert_eq(r.rows.SPELL_DAMAGE.value, 40, "spell damage is the lowest school")
    assert_eq(r.rows.SPELL_HEALING.value, 90, "spell healing")
    assert_eq(r.rows.MANA_REGEN.value, 10, "mana regen is base 2 times 5")
    -- Fire is damage class 2: resistances 20, 21, 25, bonus 4.
    local fire = r.rows.RES_FIRE
    assert_eq(fire.value, 25, "fire resist value")
    assert_eq(fire.base, 20, "fire resist base")
    assert_eq(fire.pos, 4, "fire resist pos is the bonus")
    assert_eq(r.rows.RES_HOLY.value, 15, "holy resist is class 1")
    assert_eq(r.rows.RES_ARCANE.value, 65, "arcane resist is class 6")
end

function tests.ReadStatsSpellDamageSkipsMissingSchools(_, assert_eq)
    local api = fakeStatsApi()
    api.GetSpellBonusDamage = function(school)
        local t = { [2] = 50, [4] = 60, [5] = 45, [6] = 70, [7] = 55 }
        return t[school]
    end
    local r = Scan.ReadStats(api)
    assert_eq(r.rows.SPELL_DAMAGE.value, 45, "school 3 (40) skipped, lowest is 45")
end

function tests.ReadStatsMissingFunctionOmitsOnlyThatRow(_, assert_eq)
    local noExpertise = Scan.ReadStats(fakeStatsApi({ GetExpertise = "absent" }))
    assert_eq(noExpertise.rows.EXPERTISE, nil, "a missing GetExpertise omits the row")
    assert_eq(noExpertise.rows.STRENGTH ~= nil, true, "the other rows still read")
    assert_eq(noExpertise.status, "ok", "the read is still ok")

    local noHitConst = Scan.ReadStats(fakeStatsApi({ CR_HIT_MELEE = "absent" }))
    assert_eq(noHitConst.rows.MELEE_HIT, nil, "a missing CR_HIT_MELEE omits melee hit")
    assert_eq(noHitConst.rows.RANGED_HIT ~= nil, true, "ranged hit still reads")
end

function tests.ReadStatsUnsupportedWithoutUnitStat(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({ UnitStat = "absent" }))
    assert_eq(r.status, "unsupported", "no UnitStat means the client cannot do this")
end

function tests.ReadStatsInCombatIsUnavailable(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({
        InCombatLockdown = function() return true end,
    }))
    assert_eq(r.status, "unavailable", "in combat the read is unavailable")
    assert_eq(next(r.rows), nil, "no rows while unavailable")
end

function tests.ReadStatsErrorOmitsThatRow(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({
        GetDodgeChance = function() error("boom") end,
    }))
    assert_eq(r.status, "ok", "one erroring function still reads ok")
    assert_eq(r.rows.DODGE, nil, "the erroring row is omitted")
    assert_eq(r.rows.PARRY.value, 4.5, "the neighboring parry row still reads")
end

function tests.ReadStatsWithASecretValueIsUnavailable(_, assert_eq)
    local api = fakeStatsApi()
    api.issecretvalue = function(value) return value == 3.5 end
    local r = Scan.ReadStats(api)
    assert_eq(r.status, "unavailable", "any secret value makes the whole read unavailable")
    assert_eq(next(r.rows), nil, "no rows are returned so a partial read cannot overwrite the snapshot")
end

function tests.ReadStatsNonNumbersAreOmitted(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({
        GetParryChance = function() return "x" end,
        GetCritChance = function() return 0 / 0 end,
    }))
    assert_eq(r.rows.PARRY, nil, "a string parry value is omitted")
    assert_eq(r.rows.MELEE_CRIT, nil, "a NaN crit value is omitted")
end

function tests.BuffsFlag(_, assert_eq)
    local function apiWithAuras(list)
        return fakeStatsApi({
            GetAuraDataByIndex = function(unit, index, filter)
                assert_eq(unit, "player", "unit")
                assert_eq(filter, "HELPFUL", "filter")
                return list[index]
            end,
        })
    end

    -- No auras at all.
    local none = Scan.ReadStats(apiWithAuras({}))
    assert_eq(none.buffs, false, "no auras means no buff flag")

    -- An aura with expirationTime 0 is not a real temporary buff.
    local expired = Scan.ReadStats(apiWithAuras({ { expirationTime = 0 } }))
    assert_eq(expired.buffs, false, "an aura that expires at 0 is not a buff")

    -- A timed aura counts.
    local timed = Scan.ReadStats(apiWithAuras({ { expirationTime = 123 } }))
    assert_eq(timed.buffs, true, "a timed aura flags buffs")

    -- An aura with no expirationTime at all: permanence unknown, count it.
    local unknown = Scan.ReadStats(apiWithAuras({ {} }))
    assert_eq(unknown.buffs, true, "an aura with unknown permanence flags buffs")

    -- A client without GetAuraDataByIndex cannot rule buffs out, so it
    -- flags them.
    local noApi = Scan.ReadStats(fakeStatsApi({ GetAuraDataByIndex = "absent" }))
    assert_eq(noApi.buffs, true, "a client without the aura api flags buffs")
end

function tests.ReadStatsHasteTakesTheLargest(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({
        GetMeleeHaste = function() return 10.5 end,
        GetRangedHaste = function() return 8, 4 end,
        UnitSpellHaste = function() return 6 end,
    }))
    assert_eq(r.rows.MELEE_HASTE.value, 12, "ranged 8 + quiver 4 beats melee 10.5")
    assert_eq(r.rows.SPELL_HASTE.value, 6, "spell haste")

    r = Scan.ReadStats(fakeStatsApi({
        GetMeleeHaste = function() return 15 end,
        GetRangedHaste = function() return 8, 4 end,
        UnitSpellHaste = function() return 6 end,
    }))
    assert_eq(r.rows.MELEE_HASTE.value, 15, "melee haste wins when it is larger")
end

function tests.ReadStatsHasteQuiverMissing(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({
        GetMeleeHaste = "absent",
        GetRangedHaste = function() return 8 end,
    }))
    assert_eq(r.rows.MELEE_HASTE.value, 8, "a missing quiver result counts as 0")
end

function tests.ReadStatsHasteAbsentWhenCallsMissing(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi())
    assert_eq(r.rows.MELEE_HASTE, nil, "no haste api means no MELEE_HASTE row")
    assert_eq(r.rows.SPELL_HASTE, nil, "no haste api means no SPELL_HASTE row")
    assert_eq(r.rows.MELEE_CRIT.value, 5.5, "the other rows still read")
end

function tests.ReadStatsHasteGuards(_, assert_eq)
    -- (a) A secret melee haste value is omitted.
    local api = fakeStatsApi({
        issecretvalue = function(v) return v == 99 end,
        GetMeleeHaste = function() return 99 end,
        GetRangedHaste = "absent",
    })
    local r = Scan.ReadStats(api)
    assert_eq(r.rows.MELEE_HASTE, nil, "a secret melee haste is omitted")

    -- (b) A NaN spell haste is omitted.
    r = Scan.ReadStats(fakeStatsApi({
        UnitSpellHaste = function() return 0 / 0 end,
    }))
    assert_eq(r.rows.SPELL_HASTE, nil, "a NaN spell haste is omitted")

    -- (c) An erroring spell haste is omitted, the read stays ok.
    r = Scan.ReadStats(fakeStatsApi({
        UnitSpellHaste = function() error("boom") end,
    }))
    assert_eq(r.rows.SPELL_HASTE, nil, "an erroring spell haste is omitted")
    assert_eq(r.status, "ok", "the read is still ok")

    -- (d) A string melee haste is omitted.
    r = Scan.ReadStats(fakeStatsApi({
        GetMeleeHaste = function() return "12" end,
        GetRangedHaste = "absent",
    }))
    assert_eq(r.rows.MELEE_HASTE, nil, "a string melee haste is omitted")

    -- (e) In combat nothing reads at all.
    r = Scan.ReadStats(fakeStatsApi({
        InCombatLockdown = function() return true end,
        GetMeleeHaste = function() return 10 end,
        UnitSpellHaste = function() return 6 end,
    }))
    assert_eq(r.status, "unavailable", "in combat the read is unavailable")
    assert_eq(next(r.rows), nil, "in combat there are no rows at all")
end

function tests.ReadStatsHasteUsesPlayerUnit(_, assert_eq)
    local r = Scan.ReadStats(fakeStatsApi({
        UnitSpellHaste = function(unit)
            if unit == "player" then return 7 end
        end,
    }))
    assert_eq(r.rows.SPELL_HASTE.value, 7, "spell haste reads the player unit")
end

function tests.UpdateStatsStoresTheSnapshot(_, assert_eq)
    local db = { version = 1, characters = {} }
    local record = Scan.UpdateStats(db, fakeStatsApi())
    assert_eq(record == db.characters["guid-war"], true, "the record is stored by guid")
    assert_eq(record.guid, "guid-war", "the record carries the guid")
    assert_eq(record.stats.capturedAt, 777, "the snapshot is time stamped")
    assert_eq(record.stats.rows.STRENGTH.value, 120, "the rows are stored")
    assert_eq(record.stats.buffs, nil, "no buffs means no buff field")

    local withBuff = Scan.UpdateStats(db, fakeStatsApi({
        GetAuraDataByIndex = function(unit, index, filter)
            if index == 1 then return { expirationTime = 50 } end
            return nil
        end,
    }))
    assert_eq(withBuff.stats.buffs, true, "a temporary aura is flagged in the snapshot")
end

function tests.UpdateStatsKeepsTheOldSnapshotWhenUnavailable(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateStats(db, fakeStatsApi())

    -- In combat the fresh read is unavailable, the old snapshot stays.
    Scan.UpdateStats(db, fakeStatsApi({
        InCombatLockdown = function() return true end,
        time = function() return 999 end,
    }))
    assert_eq(db.characters["guid-war"].stats.capturedAt, 777, "the old snapshot is kept")

    -- Without a guid there is nothing to write to.
    local noGuid = Scan.UpdateStats(db, fakeStatsApi({
        UnitGUID = function() return nil end,
    }))
    assert_eq(noGuid, nil, "no guid means no record")
end

-- A minimal api table for the identity read: only what Scan.UpdateCharacter
-- touches when parts.identity is set and nothing else.
local function gearIdentityApi(overrides)
    local api = {
        UnitGUID = function() return "guid-war" end,
        UnitName = function() return "Mehl", "Oa" end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }
    for name, value in pairs(overrides or {}) do
        api[name] = value
    end
    return api
end

-- A scan that gets no last name must not erase the saved one while the
-- first name is unchanged; only a renamed character loses the surname.
-- The first read of every case returns ("Mehl", "Oa").
function tests.RescanWithoutSurnameKeepsSavedSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, gearIdentityApi(), { identity = true })
    assert_eq(db.characters["guid-war"].surname, "Oa", "surname stored on the first read")
    Scan.UpdateCharacter(db, gearIdentityApi({
        UnitName = function() return "Mehl", nil end,
    }), { identity = true })
    assert_eq(db.characters["guid-war"].surname, "Oa", "a nil surname keeps the saved one")
end

function tests.RescanWithEmptySurnameKeepsSavedSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, gearIdentityApi(), { identity = true })
    assert_eq(db.characters["guid-war"].surname, "Oa", "surname stored on the first read")
    Scan.UpdateCharacter(db, gearIdentityApi({
        UnitName = function() return "Mehl", "" end,
    }), { identity = true })
    assert_eq(db.characters["guid-war"].surname, "Oa", "an empty surname keeps the saved one")
end

function tests.RescanWithNewSurnameStoresIt(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, gearIdentityApi(), { identity = true })
    Scan.UpdateCharacter(db, gearIdentityApi({
        UnitName = function() return "Mehl", "Om" end,
    }), { identity = true })
    assert_eq(db.characters["guid-war"].surname, "Om", "a non-empty surname replaces the old one")
end

function tests.RescanWithAnotherFirstNameDropsSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, gearIdentityApi(), { identity = true })
    Scan.UpdateCharacter(db, gearIdentityApi({
        UnitName = function() return "Ash", nil end,
    }), { identity = true })
    local record = db.characters["guid-war"]
    assert_eq(record.name, "Ash", "the renamed first name is stored")
    assert_eq(record.surname, nil, "a renamed character loses the saved surname")
end

function tests.RescanWithAnotherFirstNameAndEmptySurnameDropsSurname(_, assert_eq)
    local db = { version = 1, characters = {} }
    Scan.UpdateCharacter(db, gearIdentityApi(), { identity = true })
    Scan.UpdateCharacter(db, gearIdentityApi({
        UnitName = function() return "Ash", "" end,
    }), { identity = true })
    local record = db.characters["guid-war"]
    assert_eq(record.name, "Ash", "the renamed first name is stored")
    assert_eq(record.surname, nil, "a renamed character loses the saved surname")
end

return tests
