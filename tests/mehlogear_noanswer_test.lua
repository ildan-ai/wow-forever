local _ = ...

-- The no-answer contract: when Gear has nothing to say about the
-- hovered item, Mehlo Market must be told so precisely. JudgesKind says
-- whether the item is the kind Gear judges at all, Verdicts reports
-- whether it ran, and UpgradeVerdict answers "none" only when Gear is
-- on, ran cleanly, and stayed silent on a kind it judges.
local F = loadfile("tests/mehlogear_fixture.lua")()
F.load()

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

-- The stat keys the fixture's item stats are written with.
local S = {
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    ARMOR = "RESISTANCE0_NAME",
}

local BOE = "Binds when equipped"
local SOULBOUND = "Soulbound"
local boeLines = { { leftText = BOE } }
local soulboundLines = { { leftText = SOULBOUND } }

-- Every _G string the judge reads comes from the fixture; the names
-- are captured so each test can put the client's world back.
local GLOBAL_NAMES = { "C_Item", "C_TooltipInfo", "UnitGUID", "GameTooltip",
    "ITEM_BIND_ON_EQUIP", "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND",
    "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT",
    "ITEM_BIND_ON_PICKUP", "GetRealmName", "GetNormalizedRealmName" }
for name in pairs(F.strings) do
    GLOBAL_NAMES[#GLOBAL_NAMES + 1] = name
end

-- A chest the judge can read: the fixture api answers the stats and
-- the tooltip lines, the spec answers the item facts the tooltip
-- itself reads off C_Item. Fields can be flipped from inside fn
-- because the stubs read the spec at call time.
local function chestSpec(fields)
    local spec = {
        itemID = 9002, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_CHEST",
        classID = 4, subclassID = 3,
    }
    for key, value in pairs(fields or {}) do
        spec[key] = value
    end
    return spec
end

local items = {
    ["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
    ["[Cand]"] = { stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 } },
    ["[WornBetter]"] = { stats = { [S.AGI] = 500, [S.STA] = 100, [S.ARMOR] = 900 } },
}

-- Installs the client world the Gear tooltip reads, runs fn inside
-- pcall, then puts every replaced global back.
local function withWorld(spec, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    local api = F.api(items)
    local ok, err = pcall(function()
        _G.UnitGUID = function() return "Player-6925-03EC2B3B" end
        _G.ITEM_BIND_ON_EQUIP = BOE
        _G.ITEM_SOULBOUND = SOULBOUND
        _G.C_TooltipInfo = {
            GetHyperlink = function(link)
                local raw = api.GetTooltipLines(link)
                if raw == nil then return nil end
                local out = {}
                for i = 1, #raw do
                    out[#out + 1] = {
                        leftText = raw[i].left,
                        rightText = raw[i].right,
                        leftColor = raw[i].red and { r = 1, g = 0, b = 0 } or nil,
                    }
                end
                return { lines = out }
            end,
        }
        _G.C_Item = {
            GetItemInfo = function()
                return "Cand", spec.link, 2, 25, spec.minLevel,
                    nil, nil, nil, spec.equipLoc
            end,
            GetItemInfoInstant = function()
                return spec.itemID, "Armor", "Cloth", spec.equipLoc,
                    nil, spec.classID, spec.subclassID
            end,
            GetItemStats = function(link) return api.GetItemStats(link) end,
            GetItemSpell = function(link) return api.GetItemSpell(link) end,
        }
        for name in pairs(F.strings) do
            _G[name] = F.strings[name]
        end
        fn(spec)
    end)
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err, 0)
    end
end

-- A record with the identity fields the verdicts read. Empty slots
-- make the chest an upgrade with an infinite gain.
local function record(guid, class, level, slots, fields)
    local r = F.record(class, level, slots, fields or {})
    r.guid = guid
    return r
end

local ME_GUID = "Player-6925-03EC2B3B"
local ALT_GUID = "Player-6925-0000000A"

-- The logged-in hunter already wears a better chest; the alt has an
-- empty one, so the hovered chest is a gain for the alt alone.
local function upgradeDB(opts)
    opts = opts or {}
    local me = record(ME_GUID, "HUNTER", 40,
        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
        { name = "Main", surname = "One", faction = "Alliance" })
    local alt = record(ALT_GUID, "HUNTER", opts.altLevel or 40, nil,
        { name = "Aldo", surname = "Wren", faction = "Alliance" })
    return {
        version = 1,
        characters = { [ME_GUID] = me, [ALT_GUID] = alt },
        settings = {},
    }
end

local function setDB(db)
    gearNs.db = db
    return db
end

-- Replaces Gear.Judge with a stub for fn's duration (the tooltip reads
-- Gear.Judge through the shared table at call time), restoring the
-- original on every path.
local function withJudgeStub(stub, fn)
    local saved = Gear.Judge
    Gear.Judge = stub
    local ok, err = pcall(fn)
    Gear.Judge = saved
    if not ok then
        error(err, 0)
    end
end

-- A Judge stub that answers value for every record.
local function judgeAlways(value)
    return function() return value end
end

-- A Judge stub that answers by the record's level: the future-level
-- re-judge path calls Judge on a shallow copy whose level was raised to
-- the item's minLevel, so the raised level is how the stub tells the
-- re-judge apart from the first call.
local function judgeLevelSplit(threshold, below, atOrAbove)
    return function(_, rec)
        if type(rec) == "table" and type(rec.level) == "number"
            and rec.level >= threshold then
            return atOrAbove
        end
        return below
    end
end

local tests = {}

-- A: JudgesKind splits slot kinds from everything Gear must not judge.
function tests.JudgesKindTrueForSlotEquipLocs(ns, assert_eq)
    local slots = { "INVTYPE_CHEST", "INVTYPE_FINGER", "INVTYPE_WEAPON",
        "INVTYPE_2HWEAPON", "INVTYPE_SHIELD", "INVTYPE_RANGED",
        "INVTYPE_THROWN" }
    for _, equipLoc in ipairs(slots) do
        assert_eq(Gear.JudgesKind({ equipLoc = equipLoc }), true,
            equipLoc .. " maps to a character slot, so Gear judges it")
    end
end

function tests.JudgesKindFalseForExcludedKinds(ns, assert_eq)
    local excluded = {
        { equipLoc = "INVTYPE_BAG", classID = 1, subclassID = 0 },
        { equipLoc = "INVTYPE_QUIVER", classID = 1, subclassID = 2 },
        { equipLoc = "INVTYPE_BODY", classID = 4, subclassID = 0 },
        { equipLoc = "INVTYPE_TABARD", classID = 4, subclassID = 0 },
        { equipLoc = "INVTYPE_RELIC", classID = 4, subclassID = 7 },
        { equipLoc = "INVTYPE_WHATEVER", classID = 4, subclassID = 3 },
    }
    for _, item in ipairs(excluded) do
        assert_eq(Gear.JudgesKind(item), false,
            item.equipLoc .. " is not a judged slot, so Gear stays silent")
    end
end

function tests.JudgesKindFalseForProfessionTools(ns, assert_eq)
    -- Class 2 tools are profession tools even though the client hands
    -- them a weapon equip location.
    local picks = {
        { equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 14 },
        { equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 14 },
        { equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 20 },
    }
    for _, item in ipairs(picks) do
        assert_eq(Gear.JudgesKind(item), false,
            "class 2 subclass " .. tostring(item.subclassID)
            .. " is a profession tool, not gear")
    end
end

function tests.JudgesKindFalseForMissingOrJunkEquipLoc(ns, assert_eq)
    assert_eq(Gear.JudgesKind({ equipLoc = nil }), false,
        "a nil equip location names no slot")
    assert_eq(Gear.JudgesKind({ equipLoc = "" }), false,
        "an empty equip location names no slot")
    assert_eq(Gear.JudgesKind({ equipLoc = 5 }), false,
        "a non-string equip location names no slot")
    assert_eq(Gear.JudgesKind({ classID = 4, subclassID = 3 }), false,
        "an item without an equip location field is not gear")
    assert_eq(Gear.JudgesKind(nil), false, "no item at all is not gear")
    assert_eq(Gear.JudgesKind("chest"), false,
        "a non-table item is not gear")
    assert_eq(Gear.JudgesKind(5), false,
        "a number is not gear")
end

-- B: the second value of UpgradeVerdict is "none" only when Gear is
-- on, ran cleanly, and stayed silent on a kind it judges.
function tests.UpgradeVerdictAnswersNoneOnlyWhenSilentOnAJudgedKind(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())

            -- A silent judge on a chest: nil answer, "none" status.
            withJudgeStub(judgeAlways(nil), function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil, "a nil judge answers nothing")
                assert_eq(status, "none",
                    "a judged kind with no answer reads as none")
            end)

            -- An unknown verdict is reduced to nil: still "none".
            withJudgeStub(judgeAlways(
                { verdict = "unknown", source = "stats", slot = 5 }), function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil, "an unknown verdict answers nothing")
                assert_eq(status, "none",
                    "an unknown verdict on a judged kind still reads none")
            end)

            -- An upgrade keeps nil as its second value.
            withJudgeStub(judgeAlways(
                { verdict = "upgrade", confidence = "low", reason = "x", slot = 5 }),
            function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, "upgrade", "an upgrade answer stands")
                assert_eq(status, nil,
                    "an upgrade carries no none status")
            end)

            -- A "not" keeps nil as its second value.
            withJudgeStub(judgeAlways(
                { verdict = "not", confidence = "high", reason = "x", slot = 5 }),
            function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, "not", "a not answer stands")
                assert_eq(status, nil, "a not carries no none status")
            end)

        end)
    end)

    -- The weapon world: class 2 subclass 5, two-hand equip location.
    local weaponSpec = chestSpec({
        equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 5,
    })
    withWorld(weaponSpec, function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            withJudgeStub(judgeAlways(nil), function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil, "a silent weapon answers nothing")
                assert_eq(status, "none",
                    "a weapon is a judged kind, so silence reads none")
            end)
        end)
    end)

    -- A later level: the re-judge at the item's minLevel decides. A
    -- "not" there is reduced by Verdicts to nil, and the kind is still
    -- judged, so the status stays "none".
    local futureSpec = chestSpec({ minLevel = 50 })
    withWorld(futureSpec, function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            withJudgeStub(judgeLevelSplit(50, nil,
                { verdict = "upgrade", confidence = "low", reason = "x", slot = 5 }),
            function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, "upgrade",
                    "a future-level upgrade answers upgrade")
                assert_eq(status, nil,
                    "an upgrade answer carries no none status")
            end)
            withJudgeStub(judgeLevelSplit(50, nil,
                { verdict = "not", confidence = "high", reason = "x", slot = 5 }),
            function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil,
                    "a future-level not is reduced to nil by Verdicts")
                assert_eq(status, "none",
                    "a future-level not on a judged kind still reads none")
            end)
        end)
    end)
end

-- C: when Gear is off, the db is missing, the link is junk, or the
-- judge crashed, the status must not claim "none".
function tests.UpgradeVerdictGivesNoStatusOnFailurePaths(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())

            -- The Gear setting off: Gear shows and answers nothing.
            local db = upgradeDB()
            db.settings.tooltipLine = false
            setDB(db)
            withJudgeStub(judgeAlways(nil), function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil, "the setting off answers nothing")
                assert_eq(status, nil,
                    "the setting off carries no none status")
            end)
            setDB(upgradeDB())

            -- No saved characters at all.
            gearNs.db = nil
            withJudgeStub(judgeAlways(nil), function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil, "no db answers nothing")
                assert_eq(status, nil, "no db carries no none status")
            end)
            setDB(upgradeDB())

            -- Junk links.
            withJudgeStub(judgeAlways(nil), function()
                local answer, status = GearTooltip.UpgradeVerdict("", boeLines)
                assert_eq(answer, nil, "an empty link answers nothing")
                assert_eq(status, nil, "an empty link carries no none status")
                answer, status = GearTooltip.UpgradeVerdict(5, boeLines)
                assert_eq(answer, nil, "a non-string link answers nothing")
                assert_eq(status, nil,
                    "a non-string link carries no none status")
            end)

            -- A judge that raises: Verdicts must report it did not run
            -- cleanly, so the status is never "none".
            withJudgeStub(function() error("boom") end, function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer, nil, "a crashing judge answers nothing")
                assert_eq(status, nil,
                    "a crashing judge carries no none status")
            end)
            gearNs.db = nil
        end)
    end)
end

-- D: kinds Gear never judges answer nothing at all, both values nil,
-- even when the judge stub would have answered nil.
function tests.UpgradeVerdictAnswersNothingForExcludedKinds(ns, assert_eq)
    local kinds = {
        { name = "INVTYPE_BAG", classID = 1, subclassID = 0 },
        { name = "INVTYPE_QUIVER", classID = 1, subclassID = 2 },
        { name = "INVTYPE_BODY", classID = 4, subclassID = 0 },
        { name = "INVTYPE_TABARD", classID = 4, subclassID = 0 },
        { name = "INVTYPE_RELIC", classID = 4, subclassID = 7 },
        { name = "Mining Pick", classID = 2, subclassID = 14,
          equipLoc = "INVTYPE_WEAPONMAINHAND" },
        { name = "Fishing Pole", classID = 2, subclassID = 20,
          equipLoc = "INVTYPE_2HWEAPON" },
    }
    for _, kind in ipairs(kinds) do
        local spec = chestSpec({
            equipLoc = kind.equipLoc or kind.name,
            classID = kind.classID, subclassID = kind.subclassID,
        })
        withWorld(spec, function()
            F.withVerified(Gear, "HUNTER", function()
                setDB(upgradeDB())
                withJudgeStub(judgeAlways(nil), function()
                    local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                    assert_eq(answer == nil and status == nil, true,
                        kind.name .. " answers nothing, no status")
                end)
            end)
        end)
    end

    -- An item with no equip location at all is not a judged kind.
    withWorld(chestSpec(), function(spec)
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            spec.equipLoc = nil
            withJudgeStub(judgeAlways(nil), function()
                local answer, status = GearTooltip.UpgradeVerdict("[Cand]", boeLines)
                assert_eq(answer == nil and status == nil, true,
                    "an item with no equip location answers nothing, no status")
            end)
        end)
    end)
end

-- E: the published global is the same function and, called the way an
-- old Market calls it inside pcall keeping only the first value, still
-- answers exactly as before.
function tests.UpgradeVerdictGlobalKeepsItsSingleAnswer(ns, assert_eq)
    assert_eq(_G.MehloGear_UpgradeVerdict, GearTooltip.UpgradeVerdict,
        "the global is the table's UpgradeVerdict")

    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())
            local ok, answer = pcall(_G.MehloGear_UpgradeVerdict, "[Cand]", boeLines)
            assert_eq(ok, true, "the global never raises on a real link")
            assert_eq(answer, "upgrade",
                "the global answers upgrade when an alt gains")

            -- Nobody gains: the answer is "not".
            setDB({
                version = 1,
                characters = {
                    [ME_GUID] = record(ME_GUID, "HUNTER", 40,
                        { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") },
                        { name = "Main", surname = "One", faction = "Alliance" }),
                },
                settings = {},
            })
            ok, answer = pcall(_G.MehloGear_UpgradeVerdict, "[Cand]", boeLines)
            assert_eq(ok, true, "the global never raises on a beaten item")
            assert_eq(answer, "not", "the global answers not when nobody gains")

            -- A junk link answers nil.
            ok, answer = pcall(_G.MehloGear_UpgradeVerdict, "junk", boeLines)
            assert_eq(ok, true, "the global never raises on a junk link")
            assert_eq(answer, nil, "a junk link answers nothing")
            gearNs.db = nil
        end)
    end)
end

-- F: the second value of Verdicts marks whether it ran cleanly.
function tests.VerdictsSecondValueMarksARun(ns, assert_eq)
    withWorld(chestSpec(), function()
        F.withVerified(Gear, "HUNTER", function()
            setDB(upgradeDB())

            -- A normal run that answers nil still ran.
            withJudgeStub(judgeAlways(nil), function()
                local answer, ran = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(answer, nil, "a silent judge answers nothing")
                assert_eq(ran, true,
                    "a clean run that answers nil still reports it ran")
            end)

            -- A normal run that answers a table ran too.
            withJudgeStub(judgeAlways(
                { verdict = "upgrade", confidence = "low", reason = "x", slot = 5 }),
            function()
                local answer, ran = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(type(answer), "table", "an upgrade judge answers a table")
                assert_eq(ran, true, "a clean run that answers a table reports it ran")
            end)

            -- A judge that raises: the run did not finish cleanly.
            withJudgeStub(function() error("boom") end, function()
                local answer, ran = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(answer, nil, "a crashing judge answers nothing")
                assert_eq(ran ~= true, true,
                    "a crashing judge does not report a clean run")
            end)

            -- No db at all: the precondition failed before any run.
            gearNs.db = nil
            withJudgeStub(judgeAlways(nil), function()
                local answer, ran = GearTooltip.Verdicts("[Cand]", boeLines)
                assert_eq(answer, nil, "no db answers nothing")
                assert_eq(ran ~= true, true,
                    "a missing db does not report a run")
            end)
            gearNs.db = nil
        end)
    end)
end

return tests
