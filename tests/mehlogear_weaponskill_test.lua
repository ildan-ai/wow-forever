local _ = ...

-- The weapon skill line: when the hovered weapon upgrade lands on a
-- character whose weapon skill lags the cap by 25 or more, the tooltip
-- warns about the misses the upgrade will not fix. The skill line id is
-- read from C_SkillInfo, so every broken answer there must stay silent.

local F = loadfile("tests/mehlogear_fixture.lua")()
F.load()

-- MehloGear_UpgradeVerdict is published the moment Tooltip.lua loads;
-- save what other test files see and put it back after loading.
local savedGlobalVerdict = _G.MehloGear_UpgradeVerdict

local gearNs = {}
for _, file in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Tooltip.lua" }) do
    local chunk = loadfile("MehloGear/" .. file)
    assert(chunk, "cannot load MehloGear/" .. file)
    chunk("MehloGear", gearNs)
end
local Gear = gearNs.Gear
local GearTooltip = gearNs.Tooltip
assert(type(Gear) == "table", "MehloGear did not define ns.Gear")
assert(type(GearTooltip) == "table", "MehloGear did not define ns.Tooltip")

_G.MehloGear_UpgradeVerdict = savedGlobalVerdict

-- The bind labels the hover cases share.
local BOE = "Binds when equipped"
local SOULBOUND = "Soulbound"
local boeLines = { { leftText = BOE } }

local ME_GUID = "Player-6925-03EC2B3B"
local ALT_GUID = "Player-6925-0000000A"

-- A one-hand mace: class 2 (weapon), subclass 4 (maces, skill line 54).
local function maceSpec(fields)
    local spec = {
        itemID = 9002, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_WEAPONMAINHAND",
        classID = 2, subclassID = 4,
    }
    for key, value in pairs(fields or {}) do
        spec[key] = value
    end
    return spec
end

-- The exact line the spec demands, with plain integer numbers.
local function skillText(name, current, maxRank)
    return "Your " .. name .. " skill is " .. current .. " of " .. maxRank
        .. ". You will miss more until it rises."
end

-- A C_SkillInfo stub: it records every skill line id it is asked about
-- and answers with info, or builds the info from the id when info is a
-- function, or raises when opts.raise is set.
local function skillApi(info, opts)
    opts = opts or {}
    local api = { asks = {} }
    function api.GetSkillLineInfoByID(id)
        api.asks[#api.asks + 1] = id
        if opts.raise then
            error("boom")
        end
        local answer = info
        if type(info) == "function" then
            answer = info(id)
        end
        return answer
    end
    return api
end

-- Installs one C_SkillInfo api for fn, then puts the client's back.
local function withSkillApi(api, fn)
    local saved = _G.C_SkillInfo
    _G.C_SkillInfo = api
    local ok, err = pcall(fn)
    _G.C_SkillInfo = saved
    if not ok then
        error(err, 0)
    end
end

-- The class 2 weapon subclass to skill line mappings the spec freezes.
local MAPPINGS = {
    { 0, 44 }, { 1, 172 }, { 2, 45 }, { 3, 46 }, { 4, 54 },
    { 5, 160 }, { 6, 229 }, { 7, 43 }, { 8, 55 }, { 10, 136 },
    { 13, 162 }, { 15, 173 }, { 16, 176 }, { 18, 226 }, { 19, 228 },
}

-- The globals the hover cases replace; every one is restored after the
-- case, whatever happened inside it.
local GLOBAL_NAMES = { "C_Item", "UnitGUID", "GameTooltip", "C_SkillInfo",
    "ITEM_BIND_ON_EQUIP", "ITEM_SOULBOUND" }

-- Installs the client world the hover needs, runs fn(calls) inside
-- pcall, restores Gear.Judge, gearNs.db and every replaced global.
-- The fake tooltip records every AddLine as { text, r, g, b } in order.
local function withWorld(spec, skill, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    local savedJudge = Gear.Judge
    local savedDb = gearNs.db
    local calls = {}
    local ok, err = pcall(function()
        _G.UnitGUID = function() return ME_GUID end
        _G.ITEM_BIND_ON_EQUIP = BOE
        _G.ITEM_SOULBOUND = SOULBOUND
        _G.C_Item = {
            GetItemInfo = function()
                return "Cand", spec.link, 2, 25, spec.minLevel,
                    nil, nil, nil, spec.equipLoc
            end,
            GetItemInfoInstant = function()
                return spec.itemID, "Weapon", "Mace", spec.equipLoc,
                    nil, spec.classID, spec.subclassID
            end,
        }
        _G.C_SkillInfo = skill
        _G.GameTooltip = {
            AddLine = function(_, text, r, g, b)
                calls[#calls + 1] = { text, r, g, b }
            end,
        }
        fn(calls)
    end)
    Gear.Judge = savedJudge
    gearNs.db = savedDb
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err, 0)
    end
    return calls
end

-- The stub verdict the hover cases stand on, replacing the real judge
-- so the tests never depend on stat weights.
local function upgradeVerdict()
    return {
        verdict = "upgrade", source = "stats", percent = 18, slot = 16,
        confidence = "medium", reason = "Strength > Stamina",
    }
end

-- A record with the identity fields the verdict path reads.
local function record(guid, level, fields)
    local r = {
        guid = guid, name = "Main", class = "WARRIOR", level = level,
        faction = "Alliance", slots = {},
    }
    for key, value in pairs(fields or {}) do
        r[key] = value
    end
    return r
end

local function dbWith(characters, settings)
    return { version = 1, characters = characters,
        settings = settings or {} }
end

-- No call in calls may carry the amber skill line color.
local function noAmber(calls, assert_eq)
    for i = 1, #calls do
        local call = calls[i]
        assert_eq(call[2] == 1 and call[3] == 0.7 and call[4] == 0.2, false,
            "line " .. i .. " is not the amber skill line")
    end
end

local tests = {}

-- 1. The shortfall boundary: 24 below the cap says nothing, 25 warns.
function tests.WeaponSkillLineShortfallBoundary(ns, assert_eq)
    assert_eq(type(GearTooltip.WeaponSkillLine), "function",
        "Tooltip defines WeaponSkillLine")
    withSkillApi(skillApi({ name = "Maces", rank = 71, maxRank = 95, modifier = 0 }), function()
        assert_eq(GearTooltip.WeaponSkillLine(2, 4), nil,
            "a skill 24 below the cap gives no line")
    end)
    local line
    withSkillApi(skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = 0 }), function()
        line = GearTooltip.WeaponSkillLine(2, 4)
    end)
    assert_eq(type(line), "table",
        "a skill 25 below the cap gives the warning line")
    assert_eq(line.text, skillText("Maces", 70, 95),
        "the line names the skill, the current skill and the cap")
    assert_eq(line.r, 1, "the warning line is amber red")
    assert_eq(line.g, 0.7, "the warning line is amber green")
    assert_eq(line.b, 0.2, "the warning line is amber blue")
end

-- 2. The modifier counts toward the current skill, positively or not.
function tests.WeaponSkillLineModifierCounts(ns, assert_eq)
    local function lineFor(rank, modifier, maxRank)
        local line
        withSkillApi(skillApi(
            { name = "Maces", rank = rank, maxRank = maxRank, modifier = modifier }),
            function()
                line = GearTooltip.WeaponSkillLine(2, 4)
            end)
        return line
    end
    local with = lineFor(60, 10, 95)
    assert_eq(type(with), "table",
        "a bonus modifier still leaves a big enough shortfall")
    assert_eq(with.text, skillText("Maces", 70, 95),
        "the shown current skill includes the modifier")
    assert_eq(lineFor(60, 11, 95), nil,
        "a modifier that shrinks the shortfall to 24 gives no line")
    local neg = lineFor(80, -5, 100)
    assert_eq(type(neg), "table",
        "a penalty modifier keeps the shortfall big enough to warn")
    assert_eq(neg.text, skillText("Maces", 75, 100),
        "a negative modifier lowers the shown current skill")
end

-- 3. Every weapon subclass asks for exactly its skill line id;
--    profession tools and anything else ask for nothing at all.
function tests.WeaponSkillLineMapsEveryWeaponSubclass(ns, assert_eq)
    assert_eq(type(GearTooltip.WeaponSkillLine), "function",
        "Tooltip defines WeaponSkillLine")
    for _, pair in ipairs(MAPPINGS) do
        local subclassID, skillLineID = pair[1], pair[2]
        local api = skillApi(function(id)
            return { name = "Skill " .. id, rank = 1, maxRank = 100, modifier = 0 }
        end)
        local line
        withSkillApi(api, function()
            line = GearTooltip.WeaponSkillLine(2, subclassID)
        end)
        assert_eq(#api.asks, 1,
            "subclass " .. subclassID .. " asks for exactly one skill line")
        assert_eq(api.asks[1], skillLineID,
            "weapon subclass " .. subclassID .. " maps to skill line " .. skillLineID)
        assert_eq(line ~= nil and line.text, skillText("Skill " .. skillLineID, 1, 100),
            "subclass " .. subclassID .. " reads the skill line's own name")
    end

    -- Subclasses 14 and 20 are profession tools, and any other subclass
    -- is unknown: no call to C_SkillInfo, no line.
    for _, subclassID in ipairs({ 14, 20, 9 }) do
        local api = skillApi(function(id)
            return { name = "Skill " .. id, rank = 1, maxRank = 100, modifier = 0 }
        end)
        local line
        withSkillApi(api, function()
            line = GearTooltip.WeaponSkillLine(2, subclassID)
        end)
        assert_eq(line, nil,
            "class 2 subclass " .. subclassID .. " gives no skill line")
        assert_eq(#api.asks, 0,
            "class 2 subclass " .. subclassID .. " never reaches C_SkillInfo")
    end

    -- A non-weapon class never maps either.
    local api = skillApi(function(id)
        return { name = "Skill " .. id, rank = 1, maxRank = 100, modifier = 0 }
    end)
    local line
    withSkillApi(api, function()
        line = GearTooltip.WeaponSkillLine(4, 4)
    end)
    assert_eq(line, nil, "class 4 gives no weapon skill line")
    assert_eq(#api.asks, 0, "class 4 never reaches C_SkillInfo")
end

-- 4. Every broken C_SkillInfo answer answers nil and never raises.
function tests.WeaponSkillLineJunkGivesNilNeverErrors(ns, assert_eq)
    assert_eq(type(GearTooltip.WeaponSkillLine), "function",
        "Tooltip defines WeaponSkillLine")
    local function answersNothing(message)
        local ok, result = pcall(GearTooltip.WeaponSkillLine, 2, 4)
        assert_eq(ok, true, message .. " (no error escapes)")
        assert_eq(result, nil, message)
    end
    withSkillApi(skillApi(nil), function()
        answersNothing("an unknown skill answers nothing")
    end)
    withSkillApi(skillApi("junk"), function()
        answersNothing("a non-table skill info answers nothing")
    end)
    withSkillApi(nil, function()
        answersNothing("a missing C_SkillInfo answers nothing")
    end)
    withSkillApi({}, function()
        answersNothing("a C_SkillInfo without GetSkillLineInfoByID answers nothing")
    end)
    withSkillApi(skillApi(nil, { raise = true }), function()
        answersNothing("a raising GetSkillLineInfoByID answers nothing")
    end)
    withSkillApi(skillApi({ name = "Maces", rank = "70", maxRank = 95, modifier = 0 }), function()
        answersNothing("a string rank answers nothing")
    end)
    withSkillApi(skillApi({ name = "Maces", rank = 70, maxRank = {}, modifier = 0 }), function()
        answersNothing("a table maxRank answers nothing")
    end)
    withSkillApi(skillApi({ name = "Maces", rank = 0 / 0, maxRank = 95, modifier = 0 }), function()
        answersNothing("a NaN rank answers nothing")
    end)
    withSkillApi(skillApi({ name = "Maces", rank = 70, maxRank = math.huge, modifier = 0 }), function()
        answersNothing("an infinite maxRank answers nothing")
    end)
    withSkillApi(skillApi({ rank = 70, maxRank = 95, modifier = 0 }), function()
        answersNothing("a missing skill name answers nothing")
    end)
    withSkillApi(skillApi({ name = "", rank = 70, maxRank = 95, modifier = 0 }), function()
        answersNothing("an empty skill name answers nothing")
    end)
    withSkillApi(skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = "5" }), function()
        answersNothing("a string modifier answers nothing")
    end)
end

-- 5. With an own upgrade verdict, the skill line lands directly after
--    the verdict line and its grey detail line, in amber.
function tests.OnItemTooltipAddsSkillLineAfterVerdictDetail(ns, assert_eq)
    local spec = maceSpec()
    local skill = skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({ [ME_GUID] = record(ME_GUID, 40) })
        Gear.Judge = function() return upgradeVerdict() end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = {} })
        assert_eq(#calls, 3,
            "verdict line, detail line, then the skill line")
        assert_eq(calls[1][1], "Mehlo: upgrade (medium confidence)",
            "the own upgrade verdict line comes first")
        assert_eq(calls[2][1], "Strength > Stamina",
            "the grey detail line follows the verdict line")
        assert_eq(calls[3][1], skillText("Maces", 70, 95),
            "the skill warning follows the detail line")
        assert_eq(calls[3][2], 1, "the skill line is amber red")
        assert_eq(calls[3][3], 0.7, "the skill line is amber green")
        assert_eq(calls[3][4], 0.2, "the skill line is amber blue")
        assert_eq(#skill.asks, 1, "the hover asks C_SkillInfo exactly once")
        assert_eq(skill.asks[1], 54,
            "the mace subclass asks for its skill line id")
    end)
end

-- 6. An upgrade that only arrives at a future level carries no skill
--    line: the character cannot equip the item yet.
function tests.OnItemTooltipNoSkillLineForUpgradeAtLevel(ns, assert_eq)
    local spec = maceSpec({ minLevel = 50 })
    local skill = skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({ [ME_GUID] = record(ME_GUID, 40) })
        Gear.Judge = function(api, judgeRecord, item)
            if type(item.minLevel) == "number"
                and type(judgeRecord.level) == "number"
                and judgeRecord.level < item.minLevel then
                return nil
            end
            return upgradeVerdict()
        end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = {} })
        assert_eq(#calls, 1,
            "an upgrade at level N adds only its own verdict line")
        assert_eq(calls[1][1], "Mehlo: upgrade at level 50",
            "the future upgrade reads with its level")
        noAmber(calls, assert_eq)
    end)
end

-- 7. A "not" verdict still renders its grey line, but no skill line.
function tests.OnItemTooltipNoSkillLineForNotVerdict(ns, assert_eq)
    local spec = maceSpec()
    local skill = skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({ [ME_GUID] = record(ME_GUID, 40) })
        Gear.Judge = function()
            return { verdict = "not", confidence = "high", reason = "Beaten" }
        end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = {} })
        assert_eq(#calls, 2, "the not verdict keeps its line and detail")
        assert_eq(calls[1][1], "Mehlo: not an upgrade (high confidence)",
            "the not verdict line still shows")
        noAmber(calls, assert_eq)
    end)
end

-- 8. No verdict at all: nothing is added to the tooltip.
function tests.OnItemTooltipNoSkillLineWithoutAnyVerdict(ns, assert_eq)
    local spec = maceSpec()
    local skill = skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({ [ME_GUID] = record(ME_GUID, 40) })
        Gear.Judge = function() return nil end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = {} })
        assert_eq(#calls, 0, "no verdict, no lines at all")
        noAmber(calls, assert_eq)
    end)
end

-- 9. An alt-only upgrade on an unbound BoE shows the alt line but no
--    skill line, even though the logged-in skill sits 40 below the cap.
function tests.OnItemTooltipNoSkillLineForAltOnlyUpgrade(ns, assert_eq)
    local spec = maceSpec()
    local skill = skillApi({ name = "Maces", rank = 55, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({
            [ME_GUID] = record(ME_GUID, 40),
            [ALT_GUID] = record(ALT_GUID, 40,
                { name = "Aldo", surname = "Wren" }),
        })
        -- The logged-in character gets no verdict; the alt gains.
        Gear.Judge = function(api, judgeRecord)
            if judgeRecord.guid == ME_GUID then
                return nil
            end
            return upgradeVerdict()
        end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = boeLines })
        assert_eq(#calls, 2,
            "an alt-only upgrade adds the alt line and its detail only")
        assert_eq(calls[1][1], "Mehlo: upgrade for Aldo Wren (medium confidence)",
            "the alt line still shows for the alt's gain")
        noAmber(calls, assert_eq)
    end)
end

-- 10. The Gear setting tooltipLine off silences every Mehlo line,
--     the skill warning included.
function tests.OnItemTooltipNoSkillLineWhenSettingOff(ns, assert_eq)
    local spec = maceSpec()
    local skill = skillApi({ name = "Maces", rank = 70, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({ [ME_GUID] = record(ME_GUID, 40) },
            { tooltipLine = false })
        Gear.Judge = function() return upgradeVerdict() end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = {} })
        assert_eq(#calls, 0,
            "the setting off adds no lines, skill warning included")
        noAmber(calls, assert_eq)
    end)
end

-- 11. A non-weapon upgrade never warns, even when the skill would sit
--     far below the cap for a weapon.
function tests.OnItemTooltipNoSkillLineForNonWeapon(ns, assert_eq)
    local spec = maceSpec({ equipLoc = "INVTYPE_CHEST",
        classID = 4, subclassID = 3 })
    local skill = skillApi({ name = "Maces", rank = 55, maxRank = 95, modifier = 0 })
    withWorld(spec, skill, function(calls)
        gearNs.db = dbWith({ [ME_GUID] = record(ME_GUID, 40) })
        Gear.Judge = function() return upgradeVerdict() end
        GearTooltip.OnItemTooltip(_G.GameTooltip,
            { id = 9002, hyperlink = "[Cand]", lines = {} })
        assert_eq(#calls, 2,
            "a non-weapon upgrade keeps only its verdict line and detail")
        assert_eq(calls[1][1], "Mehlo: upgrade (medium confidence)",
            "the upgrade verdict line still shows for the chest")
        noAmber(calls, assert_eq)
        assert_eq(#skill.asks, 0,
            "a non-weapon never reaches C_SkillInfo")
    end)
end

return tests