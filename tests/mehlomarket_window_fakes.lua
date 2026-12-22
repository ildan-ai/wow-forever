-- Test-only helper for MehloMarket/Window.lua: fakes the client globals the
-- window touches (frames, tooltip, combat lockdown, time) so tests can load
-- the real modules against stand-ins instead of the client. Loaded with
-- `local H = assert(loadfile("tests/mehlomarket_window_fakes.lua"))()`; the
-- chunk returns the helper table, not a test suite.

-- Fake frames expose only the methods the real code is allowed to call.
-- Anything else stays nil, so a forbidden call shows up as "attempt to call
-- a nil value". Every fake records its state so tests can read it.
local FRAME_METHODS = {
    "SetSize", "SetWidth", "SetHeight", "SetPoint", "ClearAllPoints",
    "GetPoint", "Show", "Hide", "IsShown", "SetScript", "SetMovable",
    "EnableMouse", "SetClampedToScreen", "SetToplevel", "RegisterForDrag",
    "RegisterEvent", "StartMoving", "StopMovingOrSizing", "SetTitle",
    "SetChecked", "GetChecked", "SetHitRectInsets", "CreateFontString",
    "CreateTexture",
}
local FONTSTRING_METHODS = {
    "SetPoint", "SetText", "GetText", "SetTextColor", "SetJustifyH",
    "SetWidth", "SetHeight", "SetWordWrap", "Show", "Hide", "IsShown",
}
local TEXTURE_METHODS = { "SetPoint", "SetHeight", "SetColorTexture" }

local function fakeRegion(methods, kind)
    local region = { kind = kind, points = {}, shown = true, text = nil }
    for _, name in ipairs(methods) do
        region[name] = function(self, ...)
            local args = { ... }
            if name == "SetPoint" then
                self.points[#self.points + 1] = args
            elseif name == "ClearAllPoints" then
                self.points = {}
            elseif name == "GetPoint" then
                if self.dropPoint then return unpack(self.dropPoint) end
            elseif name == "SetText" then
                self.text = args[1]
            elseif name == "GetText" then
                return self.text
            elseif name == "Show" then
                self.shown = true
            elseif name == "Hide" then
                self.shown = false
            elseif name == "IsShown" then
                return self.shown
            elseif name == "SetSize" then
                self.width, self.height = args[1], args[2]
            elseif name == "SetWidth" then
                self.width = args[1]
            elseif name == "SetHeight" then
                self.height = args[1]
            elseif name == "SetChecked" then
                self.checked = args[1] == true
            elseif name == "GetChecked" then
                return self.checked == true
            elseif name == "SetHitRectInsets" then
                self.hitInsets = { args[1], args[2], args[3], args[4] }
            end
        end
    end
    return region
end

local function fakeFrame(world, kind, name, template)
    local frame = fakeRegion(FRAME_METHODS, kind)
    frame.name, frame.template = name, template
    frame.scripts, frame.children = {}, {}
    frame.SetScript = function(self, script, handler) self.scripts[script] = handler end
    frame.Show = function(self)
        if not self.shown then
            self.shown = true
            if self.scripts.OnShow then self.scripts.OnShow(self) end
        end
    end
    frame.Hide = function(self)
        if self.shown then
            self.shown = false
            if self.scripts.OnHide then self.scripts.OnHide(self) end
        end
    end
    frame.CreateFontString = function(self, ...)
        local font = fakeRegion(FONTSTRING_METHODS, "FontString")
        self.children[#self.children + 1] = font
        return font
    end
    frame.CreateTexture = function(self, ...)
        local texture = fakeRegion(TEXTURE_METHODS, "Texture")
        self.children[#self.children + 1] = texture
        return texture
    end
    if template == "ButtonFrameTemplate" then
        frame.Inset = fakeRegion({ "SetPoint" }, "Inset")
    end
    world.frames[#world.frames + 1] = frame
    return frame
end

-- withWorld(body): install the fakes, build world, call body(world) inside
-- pcall, then always put every touched global back -- including ones the
-- body created or changed and frame names recorded by CreateFrame -- and
-- rethrow the error afterwards.
local function withWorld(body)
    local world = { now = 1000000, combat = false, frames = {}, tooltip = {} }

    -- Track every global write (stubs, frame names, MehloMarketDB, body
    -- writes) so restore can put back the original value, even nil.
    local touched, original, seen = {}, {}, {}
    local function record(name)
        if not seen[name] then
            seen[name] = true
            touched[#touched + 1] = name
            original[name] = rawget(_G, name)
        end
    end
    local priorMeta = getmetatable(_G)
    setmetatable(_G, { __newindex = function(_, name, value)
        record(name)
        rawset(_G, name, value)
    end })
    local function set(name, value)
        record(name)
        rawset(_G, name, value)
    end

    set("UIParent", { GetWidth = function() return 1000 end,
        GetHeight = function() return 800 end })
    set("UISpecialFrames", {})
    set("SlashCmdList", {})
    set("InCombatLockdown", function() return world.combat end)
    set("time", function() return world.now end)
    set("Settings", nil)
    set("MehloSkillsDB", nil)
    set("MehloMarketDB", nil)
    set("GetBuildInfo", nil)
    set("BreakUpLargeNumbers", nil)
    set("ButtonFrameTemplate_HidePortrait", function() end)
    set("ButtonFrameTemplate_HideButtonBar", function() end)
    set("GameTooltip", fakeRegion({
        "SetOwner", "SetText", "AddLine", "Show", "Hide",
    }, "Tooltip"))
    -- GameTooltip calls go to world.tooltip as {kind=..., args={...}}.
    for _, name in ipairs({ "SetOwner", "SetText", "AddLine", "Show", "Hide" }) do
        _G.GameTooltip[name] = function(self, ...)
            world.tooltip[#world.tooltip + 1] = { kind = name, args = { ... } }
        end
    end
    set("CreateFrame", function(kind, name, parent, template)
        if world.combat and template and template:find("Secure", 1, true) then
            error("restricted in combat", 0)
        end
        local frame = fakeFrame(world, kind, name, template)
        if type(name) == "string" then set(name, frame) end
        return frame
    end)

    function world.load()
        local mns = {}
        for _, name in ipairs({ "Data", "Keep", "Paths", "Settings", "Window" }) do
            local chunk = loadfile("MehloMarket/" .. name .. ".lua")
            if not chunk then error("cannot load MehloMarket/" .. name, 0) end
            chunk("MehloMarket", mns)
        end
        mns.db = mns.Market.EnsureDB(nil)
        _G.MehloMarketDB = mns.db
        return mns
    end

    local ok, err = pcall(body, world)

    -- Restore in reverse install order, drop the tracker, then rethrow.
    setmetatable(_G, priorMeta)
    for index = #touched, 1, -1 do
        rawset(_G, touched[index], original[touched[index]])
    end
    if not ok then error(err, 0) end
end

return { withWorld = withWorld }
