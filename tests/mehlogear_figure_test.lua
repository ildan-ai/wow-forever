-- Tests for drawing another character in its saved gear on a ModelScene
-- inside the Gear window: picking a character row asks the account for
-- that character's race and sex, sets the scene up, dresses the actor
-- with the saved items, and falls back to a log-in line when it cannot.
-- The tests drive the window through its public calls only.
local _ = ...
local tests = {}

-- The runner's assert_eq for the test that is running right now.
local eq

-- One saved character record, with the keys of extra copied over it.
local function char(name, surname, extra)
    local record = {
        name = name,
        surname = surname,
        class = "MAGE",
        level = 10,
        lastSeen = 1,
        slots = { [1] = { itemID = 101, link = "link101" } },
    }
    if type(extra) == "table" then
        for key, value in pairs(extra) do record[key] = value end
    end
    return record
end

-- The globals boot touches, so every one of them is put back.
local RESTORED = {
    "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList",
    "MehloGearFrame", "MehloGearDB", "MehloBagsDB", "MehloSkillsDB",
    "SLASH_MEHLOGEAR1", "MehloGear_Toggle", "MehloGear_OnCompartmentClick",
    "CAMERA_TRANSITION_TYPE_IMMEDIATE", "CAMERA_MODIFICATION_TYPE_DISCARD",
    "UnitGUID", "UnitSex", "GetPlayerInfoByGUID", "C_CreatureInfo",
    "C_Timer", "C_Item", "C_ClassColor", "GameTooltip",
    "SetItemButtonTexture", "time", "date",
}

-- Fields the UI reads as data, not as methods or template children: an
-- unset one must read nil, never the permissive dummy.
local DATA_KEYS = {
    "allPoints", "text", "color", "mouse", "template", "index", "kind",
    "parent", "selected", "background", "arrow", "title", "label", "value",
    "group", "nameLine", "suffixLine", "icon", "link", "itemID",
    "noEnchant", "slot", "mehloLevel", "mehloEnchant", "mehloStash",
    "PortraitContainer",
}

-- Boots the addon files in toc order under fake frames and client calls,
-- opens the window and returns the env table.
local function boot(opts)
    opts = opts or {}
    local restored = {}
    for _, name in ipairs(RESTORED) do restored[name] = _G[name] end

    local e = { frames = {}, log = {}, timers = {}, asks = 0,
        uncached = {}, requested = {} }
    if type(opts.uncached) == "table" then
        for id, flag in pairs(opts.uncached) do e.uncached[id] = flag end
    end

    e.restore = function()
        for _, name in ipairs(RESTORED) do _G[name] = restored[name] end
    end

    local ok, err = pcall(function()
        local function log(entry) e.log[#e.log + 1] = entry end

        -- A permissive dummy: indexing gives itself, calling gives itself.
        local dummy
        dummy = setmetatable({}, {
            __index = function() return dummy end,
            __call = function() return dummy end,
        })
        local dataKey = {}
        for _, key in ipairs(DATA_KEYS) do dataKey[key] = true end

        -- The one actor of this env, shared by every GetPlayerActor call.
        local actor = {}
        function actor.ClearModel(self)
            log({ "clear" })
        end
        function actor.SetModelByUnit(self, unit, sheathe, autoDress, hide,
            native, bow, raceID)
            log({ "setmodel", unit, sheathe, autoDress, hide, native, bow,
                raceID })
            return opts.setModelFails ~= true
        end
        function actor.TryOn(self, link, hand)
            log({ "tryon", link, hand })
        end

        local function makeFrame(kind, parent, template)
            local f = {
                kind = kind, parent = parent, template = template,
                shown = true, points = {}, scripts = {},
            }
            f.Show = function(self)
                if not self.shown then
                    self.shown = true
                    local fn = self.scripts.OnShow
                    if fn then fn(self) end
                end
            end
            f.Hide = function(self)
                if self.shown then
                    self.shown = false
                    local fn = self.scripts.OnHide
                    if fn then fn(self) end
                end
            end
            f.SetShown = function(self, value)
                if value then self:Show() else self:Hide() end
            end
            f.IsShown = function(self) return self.shown end
            f.SetScript = function(self, name, fn)
                self.scripts[name] = fn
                -- The client turns clicks back on when a hover script is set.
                if name == "OnEnter" or name == "OnLeave" then
                    self.mouse = true
                    self.mouseClick = true
                end
            end
            f.GetScript = function(self, name) return self.scripts[name] end
            f.HookScript = function(self) end
            f.SetPoint = function(self, ...)
                self.points[#self.points + 1] = { ... }
            end
            f.ClearAllPoints = function(self) self.points = {} end
            f.SetAllPoints = function(self, other) self.allPoints = other end
            f.SetText = function(self, t) self.text = t end
            f.GetText = function(self) return self.text end
            f.SetTextColor = function(self, r, g, b)
                self.color = { r, g, b }
            end
            f.GetWidth = function(self) return 400 end
            f.GetHeight = function(self) return 400 end
            f.GetStringWidth = function(self) return 10 end
            f.GetUnboundedStringWidth = function(self) return 10 end
            f.GetVerticalScroll = function(self) return 0 end
            f.GetPoint = function(self)
                return "CENTER", nil, "CENTER", 0, 0
            end
            f.CreateFontString = function(self)
                return makeFrame("FontString", self)
            end
            f.CreateTexture = function(self)
                return makeFrame("Texture", self)
            end
            f.EnableMouse = function(self, value) self.mouse = value; self.mouseClick = value end
            f.SetMouseClickEnabled = function(self, value) self.mouseClick = value end
            if kind == "ModelScene" then
                f.TransitionToModelSceneID = function(self, id, t, m, force)
                    log({ "transition", id, t, m, force })
                    if opts.transitionError then error("boom") end
                end
                f.GetPlayerActor = function(self, a, b, raceFile, sex)
                    log({ "getactor", a, b, raceFile, sex })
                    return actor
                end
            end
            if kind == "DressUpModel" then
                f.SetUnit = function(self, unit)
                    log({ "setunit", unit })
                end
            end
            setmetatable(f, {
                __index = function(_, key)
                    if dataKey[key] then return nil end
                    return dummy
                end,
            })
            e.frames[#e.frames + 1] = f
            return f
        end

        _G.CreateFrame = function(kind, name, parent, template)
            local f = makeFrame(kind, parent, template)
            if name == "MehloGearFrame" then f.shown = false end
            return f
        end
        _G.UIParent = {
            GetWidth = function() return 1920 end,
            GetHeight = function() return 1080 end,
        }
        _G.UISpecialFrames = {}
        _G.SlashCmdList = {}
        _G.MehloGearFrame = nil
        _G.MehloGearDB = nil
        _G.MehloBagsDB = nil
        _G.MehloSkillsDB = nil
        _G.CAMERA_TRANSITION_TYPE_IMMEDIATE = 1
        _G.CAMERA_MODIFICATION_TYPE_DISCARD = 1
        _G.UnitGUID = function() return opts.me or "guid-me" end
        _G.UnitSex = function() return opts.mySex or 2 end
        _G.GetPlayerInfoByGUID = function(guid)
            e.asks = e.asks + 1
            if opts.info then return opts.info(guid, e.asks) end
            return nil
        end
        local races = {
            [1] = { "Human", "Human" },
            [2] = { "Orc", "Orc" },
            [5] = { "Undead", "Scourge" },
            [6] = { "Tauren", "Tauren" },
            [8] = { "Troll", "Troll" },
            [95] = { "Highborn Skyborne", "Skyborne" },
            [96] = { "Windshaper Skyborne", "Skyborne" },
        }
        _G.C_CreatureInfo = {
            GetRaceInfo = function(id)
                local race = races[id]
                if race then
                    return { raceName = race[1], clientFileString = race[2],
                        raceID = id }
                end
                return nil
            end,
        }
        _G.C_Timer = {
            After = function(delay, fn)
                e.timers[#e.timers + 1] = { delay = delay, fn = fn }
            end,
        }
        _G.C_Item = {
            GetItemInfoInstant = function(id)
                return id, nil, nil, nil, 134400
            end,
            GetItemInfo = function() return nil end,
            IsItemDataCachedByID = function(id)
                return not e.uncached[id]
            end,
            RequestLoadItemDataByID = function(id) e.requested[id] = true end,
        }
        _G.C_ClassColor = {
            GetClassColor = function(token)
                return {
                    WrapTextInColorCode = function(_, s)
                        return "<" .. token .. ">" .. s
                    end,
                }
            end,
        }
        local tooltip = { lines = {}, shown = false }
        tooltip.SetOwner = function(self, owner)
            self.owner = owner
            self.lines = {}
        end
        tooltip.AddLine = function(self, text, r, g, b, wrap)
            self.lines[#self.lines + 1] = { text = text, wrap = wrap }
        end
        tooltip.SetText = function(self, t) self.text = t end
        tooltip.Show = function(self) self.shown = true end
        tooltip.Hide = function(self) self.shown = false end
        tooltip.IsOwned = function(self, o) return self.owner == o end
        setmetatable(tooltip, {
            __index = function() return dummy end,
        })
        _G.GameTooltip = tooltip
        _G.SetItemButtonTexture = function() end
        _G.time = function() return 1000 end
        _G.date = os.date

        -- The roster: the logged-in character plus the ones the test names.
        local characters = {}
        characters["guid-me"] = char("Mehl", "Ze",
            { slots = { [1] = { itemID = 900, link = "link900" } } })
        if type(opts.characters) == "table" then
            for guid, record in pairs(opts.characters) do
                characters[guid] = record
            end
        end

        -- Load, in toc order, only the files the figure feature needs;
        -- Figure.lua joins here automatically once the toc lists it.
        local ns = {}
        local allowed = {
            Data = true, Weights = true, Judge = true, Sheet = true,
            Scan = true, Figure = true, UI = true,
        }
        local handle = assert(io.open("MehloGear/MehloGear.toc", "r"),
            "cannot read MehloGear/MehloGear.toc")
        for line in handle:lines() do
            local name = string.match(line, "^%s*([%w_]+)%.lua")
            if name and allowed[name] then
                local chunk = loadfile("MehloGear/" .. name .. ".lua")
                assert(chunk, "cannot load MehloGear/" .. name .. ".lua")
                chunk("MehloGear", ns)
            end
        end
        handle:close()

        e.ns = ns
        ns.db = ns.Gear.EnsureDB({ characters = characters })
        ns.UI.Toggle()
    end)
    if not ok then
        e.restore()
        error(err, 0)
    end

    -- The recorded client calls whose first field is name.
    e.calls = function(name)
        local out = {}
        for _, entry in ipairs(e.log) do
            if entry[1] == name then out[#out + 1] = entry end
        end
        return out
    end

    -- Run every queued timer, oldest first, at most one hundred of them.
    e.runTimers = function()
        for _ = 1, 100 do
            if #e.timers == 0 then break end
            local timer = table.remove(e.timers, 1)
            timer.fn()
        end
    end

    -- Run just the oldest queued timer, if there is one.
    e.runOne = function()
        if #e.timers > 0 then
            local timer = table.remove(e.timers, 1)
            timer.fn()
        end
    end

    -- Click exactly the row of the wanted character.
    e.pick = function(guid)
        local index
        for i, entry in ipairs(e.ns.UI.Characters(e.ns.db)) do
            if entry.guid == guid then
                index = i
                break
            end
        end
        for _, f in ipairs(e.frames) do
            if rawget(f, "index") == index and f.scripts.OnClick then
                f.scripts.OnClick(f)
                break
            end
        end
        eq(e.ns.UI.SelectedGuid(), guid,
            "picking the character " .. guid .. " selects it")
    end

    -- The shown log-in line for a character that cannot be drawn here.
    e.line = function()
        for _, f in ipairs(e.frames) do
            if f.kind == "FontString" and f.shown
                and type(f.text) == "string"
                and string.find(f.text, "Log in to ", 1, true) == 1
                and string.find(f.text, "to see this character here.", 1, true) then
                return f
            end
        end
        return nil
    end

    -- The ModelScene of the figure, or nil when none was built.
    e.scene = function()
        for _, f in ipairs(e.frames) do
            if f.kind == "ModelScene" then return f end
        end
        return nil
    end

    e.sceneCount = function()
        local count = 0
        for _, f in ipairs(e.frames) do
            if f.kind == "ModelScene" then count = count + 1 end
        end
        return count
    end

    -- The shown hover area of a drawn figure, or nil.
    e.hover = function()
        for _, f in ipairs(e.frames) do
            if f.shown and f.scripts.OnEnter and f.mouse == true
                and f.kind ~= "ItemButton" and f.kind ~= "Button" then
                return f
            end
        end
        return nil
    end

    return e
end

-- Runs the body under a fresh env and always puts the globals back.
local function withEnv(opts, body)
    local e = boot(opts)
    local ok, err = pcall(body, e)
    e.restore()
    if not ok then error(err, 0) end
end

-- Whether a call of the given name happened with these trailing parts.
local function hasCall(e, name, parts)
    for _, entry in ipairs(e.calls(name)) do
        local match = true
        for index = 1, #parts do
            if entry[index + 1] ~= parts[index] then
                match = false
                break
            end
        end
        if match then return true end
    end
    return false
end

-- The raceID parts of every setmodel call, joined for an order check.
local function setmodelRaceIDs(e)
    local ids = {}
    for index, entry in ipairs(e.calls("setmodel")) do
        ids[index] = tostring(entry[8])
    end
    return table.concat(ids, ",")
end

-- 1. The scanner keeps each character's race file, race name, race id and
-- sex, and a later read that cannot answer leaves all four alone.
function tests.ScanSavesRaceAndSex(_, assert_eq)
    eq = assert_eq
    withEnv({ characters = {} }, function(e)
        local db = { characters = {} }
        local api = {
            UnitGUID = function() return "g" end,
            UnitName = function() return "Mehl", "Om" end,
            UnitClass = function() return "Orc?", "WARRIOR" end,
            UnitRace = function() return "Orc", "Orc", 2 end,
            UnitSex = function() return 2 end,
            time = function() return 5 end,
        }
        local record = e.ns.Scan.UpdateCharacter(db, api, { identity = true })
        assert_eq(record.raceFile, "Orc", "the scan saves the race file")
        assert_eq(record.raceName, "Orc", "the scan saves the race name")
        assert_eq(record.raceID, 2, "the scan saves the race id")
        assert_eq(record.sex, 2, "the scan saves the sex")
        api.UnitRace = function() return nil end
        api.UnitSex = function() return nil end
        e.ns.Scan.UpdateCharacter(db, api, { identity = true })
        assert_eq(record.raceFile, "Orc",
            "an unanswered race read keeps the saved race file")
        assert_eq(record.raceName, "Orc",
            "an unanswered race read keeps the saved race name")
        assert_eq(record.raceID, 2,
            "an unanswered race read keeps the saved race id")
        assert_eq(record.sex, 2,
            "an unanswered sex read keeps the saved sex")
    end)
end

-- 2. Picking another character builds one ModelScene from the account's
-- answer and dresses it with the saved gear.
function tests.OtherCharacterIsDrawnFromTheAccountAnswer(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = { ["guid-od"] = char("Mehl", "Od") },
        info = function()
            return "Mage", "MAGE", "Undead", "Scourge", 2, "Mehl", "", 10
        end,
    }, function(e)
        e.pick("guid-od")
        e.runTimers()
        assert_eq(e.sceneCount(), 1, "exactly one ModelScene is built")
        local scene = e.scene()
        assert_eq(scene.template, "NonInteractableModelSceneMixinTemplate",
            "the scene uses the non-interactable template")
        assert_eq(hasCall(e, "transition", { 596, 1, 1, true }), true,
            "the scene transitions to the character's race immediately")
        assert_eq(hasCall(e, "getactor", { nil, nil, "scourge", 2 }), true,
            "the scene asks for the race's player actor")
        assert_eq(
            hasCall(e, "setmodel", { "player", false, false, false, true,
                false, 5 }),
            true, "the actor shows the character's race")
        assert_eq(hasCall(e, "tryon", { "link101", nil }), true,
            "the saved item is tried on the actor")
        local record = e.ns.db.characters["guid-od"]
        assert_eq(record.raceFile, "Scourge",
            "the answer's race file is saved on the record")
        assert_eq(record.raceName, "Undead",
            "the answer's race name is saved on the record")
        assert_eq(record.sex, 2,
            "the answer's sex is saved on the record")
        assert_eq(e.line(), nil,
            "a drawn character shows no log-in line")
    end)
end

-- 3. The logged-in character stays on the DressUpModel: no scene, no
-- log-in line and no figure hover area.
function tests.OwnCharacterKeepsTheDressUpModel(_, assert_eq)
    eq = assert_eq
    withEnv({}, function(e)
        assert_eq(e.sceneCount(), 0,
            "the own character builds no ModelScene")
        local setsUnit = false
        for _, entry in ipairs(e.calls("setunit")) do
            if entry[2] == "player" then setsUnit = true end
        end
        assert_eq(setsUnit, true,
            "the own character is drawn with SetUnit('player')")
        assert_eq(e.line(), nil, "the own character shows no log-in line")
        assert_eq(e.hover(), nil,
            "the own character has no figure hover area")
    end)
end

-- 4. Another character of a different sex cannot be dressed here, so the
-- named log-in line shows in grey instead.
function tests.OtherSexShowsTheNamedLine(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-oa"] = char("Mehl", "Oa",
                { raceFile = "Scourge", raceID = 5, sex = 3 }),
        },
    }, function(e)
        e.pick("guid-oa")
        e.runTimers()
        local line = e.line()
        assert_eq(line ~= nil, true,
            "another sex shows the log-in line")
        assert_eq(line.text,
            "Log in to Mehl Oa to see this character here.",
            "the log-in line names the character")
        local color = line.color
        assert_eq(color ~= nil and color[1] == color[2]
            and color[2] == color[3] and color[1] < 1, true,
            "the log-in line is grey")
        assert_eq(#e.calls("setmodel"), 0,
            "another sex draws no figure")
    end)
end

-- 5. A record saved before race data existed still opens, with the line
-- naming the character and no figure attempt.
function tests.OldRecordWithoutRaceStillOpens(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = { ["guid-on"] = char("Mehl", "On") },
    }, function(e)
        e.pick("guid-on")
        local line = e.line()
        assert_eq(line ~= nil, true,
            "a record without race data shows the log-in line")
        assert_eq(line.text,
            "Log in to Mehl On to see this character here.",
            "the log-in line names the character")
        assert_eq(#e.calls("setmodel"), 0,
            "a record without race data draws no figure")
    end)
end

-- 6. A scene whose setup fails hides the scene and shows the log-in line
-- instead of erroring, whether the model or the transition fails.
local function assertSetupFailure(opts, label)
    withEnv(opts, function(e)
        e.pick("guid-od")
        e.runTimers()
        local line = e.line()
        eq(line ~= nil, true,
            label .. ": the failed setup shows the log-in line")
        eq(line ~= nil and string.find(line.text, "Mehl Od", 1, true)
            ~= nil, true,
            label .. ": the log-in line names the character")
        eq(#e.calls("tryon"), 0,
            label .. ": a failed setup tries nothing on")
        local scene = e.scene()
        eq(scene ~= nil, true, label .. ": the scene was built")
        eq(scene ~= nil and scene.shown, false,
            label .. ": the failed scene is hidden")
    end)
end

function tests.SetupFailureShowsTheLine(_, assert_eq)
    eq = assert_eq
    local od = { ["guid-od"] = char("Mehl", "Od",
        { raceFile = "Scourge", raceID = 5, sex = 2 }) }
    assertSetupFailure({ characters = od, setModelFails = true },
        "a failing SetModelByUnit")
    assertSetupFailure({ characters = od, transitionError = true },
        "a failing scene transition")
end

-- 7. A character with no saved slots shows the empty-sheet message only,
-- never a second log-in line.
function tests.EmptyCharacterHasNoSecondLine(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-em"] = char("Mehl", "Em",
                { slots = {}, raceFile = "Orc", raceID = 2, sex = 3 }),
        },
    }, function(e)
        e.pick("guid-em")
        assert_eq(e.line(), nil,
            "an empty character shows no log-in line")
    end)
end

-- 8. An account answer that arrives late turns the log-in line into a
-- drawn figure with the answered race.
function tests.NilThenFilledAnswerDrawsTheFigure(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = { ["guid-od"] = char("Mehl", "Od") },
        info = function(guid, n)
            if n == 1 then return nil end
            return "Mage", "MAGE", "Undead", "Scourge", 2, "Mehl", "", 10
        end,
    }, function(e)
        e.pick("guid-od")
        assert_eq(e.line() ~= nil, true,
            "the unanswered character shows the log-in line")
        assert_eq(#e.calls("setmodel"), 0,
            "nothing is drawn before the account answers")
        e.runTimers()
        local models = e.calls("setmodel")
        assert_eq(#models, 1, "the filled answer draws one figure")
        assert_eq(models[1] ~= nil and models[1][8], 5,
            "the figure uses the answered race id")
        assert_eq(e.line(), nil,
            "the log-in line is gone once the figure draws")
    end)
end

-- 9. Asking the account for an unknown race stops after a few tries, and
-- a later refresh does not start asking again.
function tests.AskingStopsAfterAFewTries(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = { ["guid-od"] = char("Mehl", "Od") },
    }, function(e)
        e.pick("guid-od")
        e.runTimers()
        assert_eq(e.asks, 6, "asking the account stops after six tries")
        e.ns.UI.Refresh()
        e.runTimers()
        assert_eq(e.asks, 6, "a refresh does not ask the account again")
    end)
end

-- 10. Two characters sharing a first name keep their own race: the drawn
-- figures use each character's own answered race id.
function tests.SharedFirstNameCharactersKeepTheirOwnRace(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-om"] = char("Mehl", "Om"),
            ["guid-od"] = char("Mehl", "Od"),
        },
        info = function(guid)
            if guid == "guid-om" then
                return "Warrior", "WARRIOR", "Orc", "Orc", 2,
                    "Mehl", "Om", 10
            end
            return "Warrior", "WARRIOR", "Undead", "Scourge", 2,
                "Mehl", "Od", 10
        end,
    }, function(e)
        e.pick("guid-om")
        e.runTimers()
        e.pick("guid-od")
        e.runTimers()
        assert_eq(setmodelRaceIDs(e), "2,5",
            "the figures draw with each character's own race id, in pick order")
        assert_eq(e.ns.db.characters["guid-om"].raceFile, "Orc",
            "the Orc keeps its own race file")
        assert_eq(e.ns.db.characters["guid-od"].raceFile, "Scourge",
            "the Scourge keeps its own race file")
    end)
end

-- 11. A drawn figure has a hover area naming the character and explaining
-- what the model shows, sized to the model area, and only for others.
function tests.HoverTooltipOnAnotherCharacterOnly(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-od"] = char("Mehl", "Od",
                { raceFile = "Scourge", raceID = 5, sex = 2 }),
        },
        info = function()
            return "Mage", "MAGE", "Undead", "Scourge", 2, "Mehl", "Od", 10
        end,
    }, function(e)
        assert_eq(e.hover(), nil,
            "the own character's sheet has no figure hover area")
        e.pick("guid-od")
        e.runTimers()
        local hover = e.hover()
        assert_eq(hover ~= nil, true,
            "the drawn figure has a hover area")
        assert_eq(hover.mouseClick, false,
            "a drag that starts on the figure reaches the window")
        hover.scripts.OnEnter(hover)
        local tooltip = _G.GameTooltip
        assert_eq(tooltip.lines[1].text, "<MAGE>Mehl Od",
            "the hover names the character in the class color")
        assert_eq(tooltip.lines[2].text,
            "Race and gear are Mehl Od's. Face, hair and skin show only "
                .. "while you play Mehl Od.",
            "the hover explains what the model shows")
        assert_eq(tooltip.lines[2].wrap, true,
            "the explanation line wraps")
        assert_eq(tooltip.shown, true, "the hover shows the tooltip")
        local rect = e.ns.UI.ModelRect()
        local byName = {}
        for _, point in ipairs(hover.points) do
            byName[point[1]] = point
        end
        assert_eq(byName["TOPLEFT"] ~= nil, true,
            "the hover area has a TOPLEFT anchor")
        assert_eq(byName["TOPLEFT"][4], rect.left,
            "the hover area starts at the model's left edge")
        assert_eq(byName["TOPLEFT"][5], rect.top,
            "the hover area starts at the model's top edge")
        assert_eq(byName["BOTTOMRIGHT"] ~= nil, true,
            "the hover area has a BOTTOMRIGHT anchor")
        assert_eq(byName["BOTTOMRIGHT"][4], -rect.left,
            "the hover area ends at the model's right edge")
        assert_eq(byName["BOTTOMRIGHT"][5], rect.bottom,
            "the hover area ends at the model's bottom edge")
        e.pick("guid-me")
        assert_eq(e.hover(), nil,
            "picking the own character removes the hover area")
    end)
end

-- 12. A figure waits for item data: the uncached item is requested and
-- nothing is dressed until it loads, and the wait stays bounded.
function tests.FigureWaitsForItemData(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-od"] = char("Mehl", "Od",
                { raceFile = "Scourge", raceID = 5, sex = 2 }),
        },
        uncached = { [101] = true },
    }, function(e)
        e.pick("guid-od")
        assert_eq(e.requested[101], true,
            "the uncached item's data is requested")
        assert_eq(#e.calls("tryon"), 0,
            "nothing is tried on before the item data loads")
        local scene = e.scene()
        assert_eq(scene == nil or scene.shown == false, true,
            "the waiting figure is not drawn yet")
        e.uncached[101] = nil
        e.runTimers()
        local tryons = e.calls("tryon")
        assert_eq(#tryons, 1, "the loaded item is tried on once")
        assert_eq(tryons[1] ~= nil and tryons[1][2], "link101",
            "the tried-on item is the saved one")
        assert_eq(e.scene() ~= nil and e.scene().shown, true,
            "the scene is shown once dressed")
    end)

    -- A second env where the item data never arrives, so after a
    -- bounded wait of about two seconds the figure shows what there is.
    withEnv({
        characters = {
            ["guid-od"] = char("Mehl", "Od",
                { raceFile = "Scourge", raceID = 5, sex = 2 }),
        },
        uncached = { [101] = true },
    }, function(e)
        e.pick("guid-od")
        local runs = 0
        while #e.calls("tryon") == 0 and runs < 100 do
            e.runOne()
            runs = runs + 1
        end
        assert_eq(#e.calls("tryon") > 0, true,
            "the cached figure is dressed eventually")
        assert_eq(runs >= 5 and runs <= 15, true,
            "the wait until the try-on is bounded, ran " .. runs .. " timers")
        e.runTimers()
        assert_eq(e.calls("tryon")[1][2], "link101",
            "the tried-on item is the saved one")
        assert_eq(e.scene() ~= nil and e.scene().shown, true,
            "the scene is shown once dressed")
    end)
end

-- 13. An item answer that arrives after another character was picked
-- dresses only the character now shown.
function tests.LateItemAnswerDoesNotDressTheNewFigure(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-aa"] = char("Mehl", "Aa",
                { raceFile = "Orc", raceID = 2, sex = 2,
                    slots = { [1] = { itemID = 201, link = "link201" } } }),
            ["guid-bb"] = char("Mehl", "Bb",
                { raceFile = "Troll", raceID = 8, sex = 2,
                    slots = { [1] = { itemID = 301, link = "link301" } } }),
        },
        uncached = { [201] = true },
    }, function(e)
        e.pick("guid-aa")
        e.pick("guid-bb")
        e.uncached[201] = nil
        e.runTimers()
        local tryons = e.calls("tryon")
        assert_eq(#tryons > 0, true, "the shown figure is dressed")
        for _, entry in ipairs(tryons) do
            assert_eq(entry[2], "link301",
                "only the shown character's item is tried on")
        end
        local stale = false
        for _, entry in ipairs(e.calls("setmodel")) do
            if entry[8] == 2 then stale = true end
        end
        assert_eq(stale, false,
            "the abandoned character's race is never drawn")
    end)
end

-- 14. Only the slots worth dressing are tried on, weapons with their
-- hand, everything else without one.
function tests.SlotsAndHands(_, assert_eq)
    eq = assert_eq
    local slots = {}
    for _, slot in ipairs({ 1, 2, 3, 11, 12, 13, 14, 0, 16, 17, 18 }) do
        slots[slot] = {
            itemID = slot == 0 and 400 or 100 + slot,
            link = "s" .. slot,
        }
    end
    withEnv({
        characters = {
            ["guid-dw"] = char("Mehl", "Dw",
                { raceFile = "Scourge", raceID = 5, sex = 2,
                    slots = slots }),
        },
    }, function(e)
        e.pick("guid-dw")
        e.runTimers()
        local tryons = e.calls("tryon")
        local links = {}
        for index, entry in ipairs(tryons) do
            links[index] = entry[2]
        end
        assert_eq(table.concat(links, ","), "s1,s3,s17,s16",
            "exactly the head, shoulder and both hands are tried on, the main hand last")
        local mainHand, offHand, first
        for _, entry in ipairs(tryons) do
            if entry[2] == "s16" then mainHand = entry[3] end
            if entry[2] == "s17" then offHand = entry[3] end
            if entry[2] == "s1" then first = entry[3] end
        end
        assert_eq(mainHand, "MAINHANDSLOT",
            "the main hand is tried on with its slot name")
        assert_eq(offHand, "SECONDARYHANDSLOT",
            "the off hand is tried on with its slot name")
        assert_eq(first, nil,
            "every other slot is tried on without a hand")
    end)

    -- A second env wearing only a head and a range slot: the range slot
    -- is tried on as well.
    withEnv({
        characters = {
            ["guid-dw"] = char("Mehl", "Dw",
                { raceFile = "Scourge", raceID = 5, sex = 2,
                    slots = {
                        [1] = { itemID = 101, link = "s1" },
                        [18] = { itemID = 118, link = "s18" },
                    } }),
        },
    }, function(e)
        e.pick("guid-dw")
        e.runTimers()
        local tried = false
        for _, entry in ipairs(e.calls("tryon")) do
            if entry[2] == "s18" then tried = true end
        end
        assert_eq(tried, true, "a lone range slot is tried on")
    end)
end

-- 15. Moving from one figure to the next clears the model in between, so
-- the second character never wears the first one's leftovers.
function tests.ClearModelRunsBetweenTwoFigures(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-aa"] = char("Mehl", "Aa",
                { raceFile = "Orc", raceID = 2, sex = 2 }),
            ["guid-bb"] = char("Mehl", "Bb",
                { raceFile = "Troll", raceID = 8, sex = 2 }),
        },
    }, function(e)
        e.pick("guid-aa")
        e.runTimers()
        e.pick("guid-bb")
        e.runTimers()
        local first, second
        for index, entry in ipairs(e.log) do
            if entry[1] == "setmodel" then
                if not first then
                    first = index
                elseif not second then
                    second = index
                end
            end
        end
        assert_eq(first ~= nil and second ~= nil, true,
            "both figures were drawn")
        local cleared = false
        if first and second then
            for index = first + 1, second - 1 do
                if e.log[index][1] == "clear" then cleared = true end
            end
        end
        assert_eq(cleared, true,
            "the model is cleared between the two figures")
    end)
end

-- 16. The race id comes from the saved id when there is one, otherwise
-- from the saved localized race name.
function tests.RaceIdPrefersTheSavedIdThenTheLocalizedName(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-wi"] = char("Mehl", "Wi",
                { raceFile = "Skyborne",
                    raceName = "Windshaper Skyborne", sex = 2 }),
            ["guid-hb"] = char("Mehl", "Hb",
                { raceFile = "Skyborne",
                    raceName = "Windshaper Skyborne", raceID = 95,
                    sex = 2 }),
        },
    }, function(e)
        e.pick("guid-wi")
        e.runTimers()
        e.pick("guid-hb")
        e.runTimers()
        assert_eq(setmodelRaceIDs(e), "96,95",
            "the named race resolves through the race name, the saved id wins")
    end)
end

-- 17. A refresh that changes nothing about the figure never re-runs the
-- model setup.
function tests.RefreshDoesNotRedrawTheSameFigure(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-od"] = char("Mehl", "Od",
                { raceFile = "Scourge", raceID = 5, sex = 2 }),
        },
    }, function(e)
        e.pick("guid-od")
        e.runTimers()
        e.ns.UI.Refresh()
        e.ns.UI.Refresh()
        e.runTimers()
        assert_eq(#e.calls("setmodel"), 1,
            "refreshing the same character never redraws the figure")
    end)
end

-- 18. Picking a character again gets a fresh round of asks.
function tests.ReselectingACharacterAsksTheAccountAgain(_, assert_eq)
    eq = assert_eq
    withEnv({
        characters = {
            ["guid-od"] = char("Mehl", "Od"),
            ["guid-bb"] = char("Mehl", "Bb",
                { raceFile = "Troll", raceID = 8, sex = 2 }),
        },
    }, function(e)
        e.pick("guid-od")
        e.runTimers()
        assert_eq(e.asks, 6, "asking the account stops after six tries")
        e.pick("guid-bb")
        e.runTimers()
        assert_eq(e.asks, 6,
            "the saved character does not ask the account")
        e.pick("guid-od")
        e.runTimers()
        assert_eq(e.asks, 12,
            "selecting the character again asks the account again")
    end)
end

-- 19. A race or sex read that raises does not stop the scan: the level is
-- still saved and the earlier race and sex fields are left alone.
function tests.ScanSurvivesARaisingRaceOrSexCall(_, assert_eq)
    eq = assert_eq
    withEnv({ characters = {} }, function(e)
        local db = {
            characters = {
                g = {
                    guid = "g",
                    name = "Mehl",
                    raceFile = "Orc",
                    raceName = "Orc",
                    raceID = 2,
                    sex = 2,
                    slots = {},
                },
            },
        }
        local api = {
            UnitGUID = function() return "g" end,
            UnitName = function() return "Mehl", "Om" end,
            UnitRace = function() error("boom") end,
            UnitSex = function() error("boom") end,
            UnitLevel = function() return 12 end,
            time = function() return 5 end,
        }
        e.ns.Scan.UpdateCharacter(db, api, { identity = true })
        assert_eq(db.characters.g.level, 12,
            "the scan carries on past a raising race call")
        assert_eq(db.characters.g.raceFile, "Orc",
            "a raising race read keeps the saved race file")
        assert_eq(db.characters.g.raceName, "Orc",
            "a raising race read keeps the saved race name")
        assert_eq(db.characters.g.raceID, 2,
            "a raising race read keeps the saved race id")
        assert_eq(db.characters.g.sex, 2,
            "a raising sex read keeps the saved sex")
    end)
end

return tests
