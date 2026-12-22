-- Tests for the "all" tab live/view behaviour of the logged-in character.
-- Follows tests/run.lua: the chunk returns a table of test(ns, assert_eq).
-- Each test builds its own fresh addon under a fake WoW environment.

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        local detail = (message or "assert_eq failed")
            .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual)
        error(detail, 2)
    end
end

local SAVED = {
    "CreateFrame", "UISpecialFrames", "SlashCmdList", "UIParent",
    "C_Item", "C_Container", "C_ActionBar", "C_ClassColor", "UnitGUID",
    "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update",
    "InCombatLockdown", "ContainerFrameItemButtonMixin", "MehloBagsFrame",
    "SLASH_MEHLOBAGS1", "BINDING_HEADER_MEHLOBAGS",
    "BINDING_NAME_MEHLOBAGS_TOGGLE", "MehloBags_Toggle",
    "MehloBags_OnCompartmentClick", "MehloGearDB", "MehloSkillsDB",
}

local function harness(body)
    local saved = {}
    for _, name in ipairs(SAVED) do
        saved[#saved + 1] = { name = name, value = _G[name] }
    end

    local ran, err = pcall(function()
        local env = { combat = false, bankOpen = false, guid = "guid-me", all = {} }
        env.textures = 0
        env.slots = { [0] = 4, [1] = 2, [5] = 2, [-1] = 2, [6] = 3 }

        local function new(kind, name, parent, template)
            local obj = {
                kind = kind, name = name, parent = parent, template = template,
                shown = true, point = nil, text = "", id = 0, scripts = {},
            }
            local mt
            mt = {
                __index = function(t, k)
                    if type(k) == "string" then
                        local b = string.byte(k, 1)
                        if b >= 65 and b <= 90 then
                            local child = new(kind, nil, t, nil)
                            rawset(t, k, child)
                            return child
                        end
                    end
                    return nil
                end,
                __call = function()
                    return new("Stub")
                end,
            }
            -- Only frames are protected; a button's child textures are not.
            obj.protected =
                (template == "ContainerFrameItemButtonTemplate")
                or (kind == "Frame" and parent ~= nil
                    and (parent == env.grid or rawget(parent, "protected") == true))
            setmetatable(obj, mt)
            if name == "MehloBagsFrameGrid" then
                env.grid = obj
            end
            env.all[#env.all + 1] = obj
            return obj
        end

        local function guarded(methodName, fn)
            return function(self, a, b, c, d, e)
                if env.combat and self.protected then
                    error("protected call in combat: " .. methodName)
                end
                return fn(self, a, b, c, d, e)
            end
        end

        env.new = new

        _G.CreateFrame = function(kind, name, parent, template)
            if env.combat and parent ~= nil and rawget(parent, "protected") == true then
                error("CreateFrame on a protected parent in combat")
            end
            return new(kind, name, parent, template)
        end

        _G.UISpecialFrames = {}
        _G.SlashCmdList = {}
        _G.UIParent = new("Frame")

        _G.C_Item = {
            GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
            GetItemInfo = function() return nil end,
        }
        _G.C_Container = {
            GetContainerNumSlots = function(bag) return env.slots[bag] or 0 end,
            GetContainerItemInfo = function() return nil end,
        }
        _G.C_ActionBar = { ShouldShowKeyring = function() return true end }
        _G.C_ClassColor = {
            GetClassColor = function()
                return { WrapTextInColorCode = function(_, t) return t end }
            end,
        }
        _G.UnitGUID = function() return env.guid end
        _G.SetItemButtonTexture = function() env.textures = env.textures + 1 end
        _G.SetItemButtonCount = function() end
        _G.MoneyFrame_Update = function() end
        _G.InCombatLockdown = function() return env.combat end
        _G.ContainerFrameItemButtonMixin = {}
        _G.MehloGearDB = nil
        _G.MehloSkillsDB = nil

        local real = {
            Show = function(self) self.shown = true end,
            Hide = function(self) self.shown = false end,
            SetShown = function(self, v) self.shown = v and true or false end,
            SetPoint = function(self, p, rel, rp, x, y)
                if x == nil and type(rel) == "number" then
                    x, y = rel, rp
                end
                if type(x) == "number" then
                    self.point = { x = x, y = y }
                end
            end,
            ClearAllPoints = function(self) self.point = nil end,
            SetAllPoints = function() end,
            SetID = function(self, v) self.id = v end,
            SetFrameLevel = function() end,
            SetSize = function(self, w, h) self.width = w end,
            SetParent = function(self, p) self.parent = p end,
        }
        local methodNames = { "Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints",
            "SetAllPoints", "SetID", "SetFrameLevel", "SetSize", "SetParent" }
        env.installReal = function(obj)
            for _, methodName in ipairs(methodNames) do
                rawset(obj, methodName, guarded(methodName, real[methodName]))
            end
            rawset(obj, "IsShown", function(self) return self.shown end)
            rawset(obj, "GetID", function(self) return self.id end)
            rawset(obj, "GetFrameLevel", function() return 5 end)
            rawset(obj, "SetText", function(self, v) self.text = v or "" end)
            rawset(obj, "GetText", function(self) return self.text end)
            rawset(obj, "GetStringWidth", function() return 10 end)
            rawset(obj, "SetScript", function(self, script, fn)
                self.scripts[script] = fn
            end)
            rawset(obj, "HookScript", function(self, script, fn)
                if self.scripts[script] == nil then
                    self.scripts[script] = fn
                end
            end)
            rawset(obj, "CreateFontString", function(self, _, _, template)
                return new("FontString", nil, self, template)
            end)
            rawset(obj, "CreateTexture", function(self)
                return new("Texture", nil, self)
            end)
        end

        -- Every fake frame gets the real methods up front.
        local baseNew = new
        new = function(kind, name, parent, template)
            local obj = baseNew(kind, name, parent, template)
            env.installReal(obj)
            return obj
        end
        -- Recreate the frames already made with the plain new above.
        env.all = {}
        env.grid = nil
        _G.UIParent = new("Frame")

        local a = {}
        loadfile("MehloBags/Data.lua")("MehloBags", a)
        a.Scan = { IsBankOpen = function() return env.bankOpen end }
        loadfile("MehloBags/Secure.lua")("MehloBags", a)
        loadfile("MehloBags/UI.lua")("MehloBags", a)

        a.db = {
            version = 1,
            settings = { showEmpty = false },
            characters = {
                ["guid-me"] = {
                    name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
                    bags = {}, bank = {}, mail = {}, equipped = {},
                    bagItems = {
                        { itemID = 2581, count = 1, link = "[a]", group = "bags", bag = 0, slot = 3 },
                        { itemID = 5396, count = 1, link = "[k]", group = "keyring", bag = -1, slot = 1 },
                    },
                    bagSlots = { bags = 6, reagent = 2, keyring = 2 },
                    bankItems = { { itemID = 2592, count = 1, link = "[b]" } },
                    bankTabs = { [6] = { slots = 3, items = { { itemID = 2592, count = 1, link = "[b]" } } } },
                    mailItems = { { itemID = 2593, count = 1, link = "[m]" } },
                    bankSeen = true, mailSeen = true,
                },
            },
        }

        a.UI.PrepareSecure()
        _G.MehloBagsFrame:Show()

        env.a = a
        env.UI = a.UI

        env.live = function()
            local out = {}
            for _, o in ipairs(env.all) do
                if o.template == "ContainerFrameItemButtonTemplate"
                    and o.shown and o.point ~= nil
                    and o.parent ~= nil and o.parent.parent ~= nil
                    and o.parent.parent.shown and o.parent.shown then
                    out[#out + 1] = o
                end
            end
            return out
        end

        env.view = function()
            local out = {}
            for _, o in ipairs(env.all) do
                if o.kind == "ItemButton" and o.parent == env.grid
                    and o.shown and o.point ~= nil then
                    out[#out + 1] = o
                end
            end
            return out
        end

        env.liveKeys = function()
            local keys = {}
            for _, o in ipairs(env.live()) do
                keys[#keys + 1] = o.parent.id .. ":" .. o.id .. ":"
                    .. o.point.x .. ":" .. o.point.y
            end
            table.sort(keys)
            return table.concat(keys, ",")
        end

        env.snapshot = function()
            local parts = {}
            for _, o in ipairs(env.live()) do
                parts[#parts + 1] = "L:" .. o.parent.id .. ":" .. o.id .. ":"
                    .. o.point.x .. ":" .. o.point.y
            end
            for _, o in ipairs(env.view()) do
                parts[#parts + 1] = "V:" .. o.point.x .. ":" .. o.point.y
            end
            table.sort(parts)
            return table.concat(parts, ",")
        end

        env.titles = function()
            local parts = {}
            for _, o in ipairs(env.all) do
                if o.kind == "FontString" and o.parent == env.grid
                    and o.template == "GameFontNormal"
                    and o.text ~= nil and o.text ~= "" then
                    parts[#parts + 1] = o.text
                end
            end
            return table.concat(parts, "|")
        end

        env.overlaps = function()
            local buttons = {}
            for _, o in ipairs(env.live()) do buttons[#buttons + 1] = o end
            for _, o in ipairs(env.view()) do buttons[#buttons + 1] = o end
            local count = 0
            for i = 1, #buttons do
                for j = i + 1, #buttons do
                    local p, q = buttons[i].point, buttons[j].point
                    if p and q
                        and math.abs(p.x - q.x) < 30
                        and math.abs(p.y - q.y) < 30 then
                        count = count + 1
                    end
                end
            end
            return count
        end

        body(env)
    end)

    for _, entry in ipairs(saved) do
        _G[entry.name] = entry.value
    end

    if not ran then
        error(err, 0)
    end
end

local function appendBankItems(env, n)
    local bankItems = env.a.db.characters["guid-me"].bankItems
    for _ = 1, n do
        bankItems[#bankItems + 1] = { itemID = 2592, count = 1, link = "[b]" }
    end
end

local function minViewY(env)
    local min
    for _, o in ipairs(env.view()) do
        if min == nil or o.point.y < min then min = o.point.y end
    end
    return min
end

local function findEditBox(env)
    for _, o in ipairs(env.all) do
        if o.kind == "EditBox" then return o end
    end
    error("no EditBox found", 2)
end

local tests = {}

function tests.AllTabCurrentCharacterBagsAreLive(ns)
    harness(function(env)
        env.UI.SelectView("all")
        assert_eq(#env.live(), 10, "live buttons with bank closed")
        assert_eq(#env.view(), 2, "view-only buttons (bank item + mail item)")
    end)
end

function tests.AllTabLiveKeysMatchBagsTab(ns)
    harness(function(env)
        env.UI.SelectView("Bags")
        local keys = env.liveKeys()
        env.UI.SelectView("all")
        assert_eq(env.liveKeys(), keys, "all tab live keys match Bags tab")
    end)
end

function tests.AllTabBankOpenMakesBankLive(ns)
    harness(function(env)
        env.bankOpen = true
        env.UI.SelectView("all")
        assert_eq(#env.live(), 13, "live buttons with bank open")
        assert_eq(#env.view(), 1, "view-only buttons (mail only)")
    end)
end

function tests.AllTabShowEmptyNoOverlaps(ns)
    harness(function(env)
        env.a.db.settings.showEmpty = true
        env.UI.SelectView("all")
        assert_eq(env.overlaps(), 0, "overlaps with bank closed")
        assert_eq(#env.live(), 10, "live buttons with bank closed")
        assert_eq(#env.view(), 4, "view-only buttons (3 bank slots + mail)")

        env.bankOpen = true
        env.UI.Refresh()
        assert_eq(env.overlaps(), 0, "overlaps with bank open")
        assert_eq(#env.live(), 13, "live buttons with bank open")
        assert_eq(#env.view(), 1, "view-only buttons after bank opens")

        env.bankOpen = false
        env.UI.Refresh()
        assert_eq(env.overlaps(), 0, "overlaps after bank closes")
        assert_eq(#env.live(), 10, "live buttons after bank closes")
        assert_eq(#env.view(), 4, "view-only buttons after bank closes")
    end)
end

function tests.AllTabOtherCharacterTitlesStable(ns)
    harness(function(env)
        env.a.db.settings.showEmpty = true
        env.guid = "guid-other"
        env.UI.SelectView("all")
        assert_eq(#env.live(), 0, "no live buttons for other character")
        local kept = env.titles()

        env.guid = "guid-me"
        env.UI.Refresh()
        assert_eq(#env.live(), 10, "live buttons after returning to own character")
        assert_eq(env.titles(), kept, "titles unchanged after refresh")
    end)
end

function tests.AllTabOtherCharacterBankOpenViewOnly(ns)
    harness(function(env)
        env.guid = "guid-other"
        env.bankOpen = true
        env.UI.SelectView("all")
        assert_eq(#env.live(), 0, "no live buttons for other character")
        assert(#env.view() > 0, "expected view-only buttons for other character")
    end)
end

function tests.AllTabSearchIsViewOnly(ns)
    harness(function(env)
        env.UI.SelectView("all")
        local box = findEditBox(env)
        box.text = "zzz"
        local handler = box.scripts.OnTextChanged
        assert(type(handler) == "function", "EditBox has no OnTextChanged script")
        handler(box)
        assert_eq(#env.live(), 0, "no live buttons while searching")
    end)
end

function tests.AllTabCombatRefreshKeepsLayout(ns)
    harness(function(env)
        env.UI.SelectView("all")
        local snap = env.snapshot()
        env.combat = true
        env.textures = 0
        env.UI.Refresh()
        assert_eq(env.snapshot(), snap, "snapshot unchanged during combat refresh")
        assert(env.textures >= 10, "expected textures to still be set in combat")
        assert_eq(env.UI.SecureNote(), "", "no secure note for in-place refresh")
    end)
end

function tests.AllTabCombatTabSwitchBothWays(ns)
    harness(function(env)
        env.UI.SelectView("Bags")
        local snap = env.snapshot()
        env.combat = true
        env.UI.SelectView("all")
        assert_eq(env.snapshot(), snap, "snapshot unchanged switching to all in combat")
        assert_eq(env.UI.SecureNote(), "Views change after combat", "note after to-all switch")

        env.combat = false
        env.UI.SelectView("all")
        snap = env.snapshot()
        env.combat = true
        env.UI.SelectView("Bags")
        assert_eq(env.snapshot(), snap, "snapshot unchanged switching to Bags in combat")
        assert_eq(env.UI.SecureNote(), "Views change after combat", "note after to-Bags switch")
    end)
end

function tests.AllTabOpenInCombatIsViewOnly(ns)
    harness(function(env)
        env.combat = true
        env.UI.SelectView("all")
        assert_eq(#env.live(), 0, "no live buttons when opened in combat")
        assert_eq(#env.view(), 4, "view-only buttons when opened in combat")
        assert_eq(env.UI.SecureNote(), "Bag actions return after combat", "note when opened in combat")
    end)
end

function tests.AllTabBankOpensInCombat(ns)
    harness(function(env)
        env.UI.SelectView("all")
        local snap = env.snapshot()
        env.combat = true
        env.bankOpen = true
        env.UI.Refresh()
        assert_eq(env.snapshot(), snap, "snapshot unchanged when bank opens in combat")
        assert_eq(env.UI.SecureNote(), "Views change after combat", "note after bank opens in combat")

        env.combat = false
        env.UI.OnCombatEnd()
        assert_eq(#env.live(), 13, "live buttons after combat ends")
        assert_eq(env.overlaps(), 0, "no overlaps after combat ends")
    end)
end

function tests.AllTabBankClosesInCombat(ns)
    harness(function(env)
        env.bankOpen = true
        env.UI.SelectView("all")
        local snap = env.snapshot()
        env.combat = true
        env.bankOpen = false
        env.UI.Refresh()
        assert_eq(env.snapshot(), snap, "snapshot unchanged when bank closes in combat")
        assert_eq(env.UI.SecureNote(), "Views change after combat", "note after bank closes in combat")

        env.combat = false
        env.UI.OnCombatEnd()
        assert_eq(#env.live(), 10, "live buttons after combat ends")
    end)
end

function tests.AllTabSavedBankGrowthPushesMailDown(ns)
    harness(function(env)
        env.UI.SelectView("all")
        local beforeY = minViewY(env)
        local keys = env.liveKeys()
        appendBankItems(env, 40)
        env.UI.Refresh()
        assert_eq(#env.live(), 10, "live buttons after bank growth")
        assert_eq(env.liveKeys(), keys, "live keys unchanged after bank growth")
        assert(minViewY(env) < beforeY, "mail section moved down after bank growth")
        assert_eq(env.overlaps(), 0, "no overlaps after bank growth")
    end)
end

function tests.AllTabSavedBankGrowthInCombat(ns)
    harness(function(env)
        env.UI.SelectView("all")
        local snap = env.snapshot()
        env.combat = true
        appendBankItems(env, 40)
        env.UI.Refresh()
        assert_eq(env.snapshot(), snap, "snapshot unchanged after growth during combat")

        env.combat = false
        env.UI.OnCombatEnd()
        assert(env.snapshot() ~= snap, "snapshot changed after combat ends")
        assert_eq(env.overlaps(), 0, "no overlaps after combat ends")
    end)
end

function tests.AllTabKeyringSettingHidesKeyring(ns)
    harness(function(env)
        env.UI.SelectView("all")
        env.a.db.settings.showKeyring = false
        env.UI.Refresh()
        assert_eq(#env.live(), 8, "live buttons without keyring")
        assert_eq(env.overlaps(), 0, "no overlaps without keyring")
        local titles = env.titles()
        assert(string.find(titles, "Keyring", 1, true) == nil, "Keyring title still present")
        assert(string.find(titles, "Mail", 1, true) ~= nil, "Mail title missing")
    end)
end

return tests
