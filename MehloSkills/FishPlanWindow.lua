local _, ns = ...

local FishPlanWindow = {}
ns.FishPlanWindow = FishPlanWindow

-- Build the context FishPlan.Build reads. Every global is resolved at
-- call time through _G so the module can load without a client.
function FishPlanWindow.Ctx(env)
    if type(env) ~= "table" then
        env = {}
    end

    local ctx = {}
    ctx.map = _G.C_Map

    local guid = env.selectedGuid
    ctx.guid = guid

    -- Record: only when skills, characters and guid are all valid.
    if type(env.skills) == "table" then
        local chars = env.skills.characters
        if type(chars) == "table" and guid ~= nil then
            ctx.record = chars[guid]
        end
    end

    -- Live: only for the logged character with a usable skill API.
    if guid ~= nil and guid == env.loggedGuid and type(ns.FishPlan) == "table" then
        ctx.live = ns.FishPlan.ReadLive({ C_SkillInfo = _G.C_SkillInfo })
    end

    -- Counts: a character with no bag record is unknown, not empty.
    if type(env.bags) == "table" and type(ns.Stock) == "table" then
        local ok, index = pcall(ns.Stock.Get, env.bags)
        if ok and ns.Stock.Known(index, guid) == true then
            ctx.counts = function(itemID)
                return ns.Stock.BagCount(index, itemID, guid)
            end
        end
    end

    -- Price: always a function; returns nil when the global is absent or
    -- the result lacks a numeric unit.
    ctx.price = function(itemID)
        if type(_G.MehloMarket_BuyPriceFor) ~= "function" then
            return nil
        end
        local ok, result = pcall(_G.MehloMarket_BuyPriceFor, itemID)
        if ok and type(result) == "table" and type(result.unit) == "number" then
            return result.unit
        end
        return nil
    end

    -- Catches: the Fishing addon owns that global; error or nil means nil.
    if type(_G.MehloFishing_GetCatches) == "function" then
        local ok, result = pcall(_G.MehloFishing_GetCatches, guid)
        if ok and type(result) == "table" then
            ctx.catches = result
        end
    end

    ctx.now = env.now

    return ctx
end

-- Build the host around a scroll pane. Returns nil when the client cannot
-- make frames or no parent was given, like PlanFrame.Create does.
function FishPlanWindow.Create(parent, envFn)
    if type(_G.CreateFrame) ~= "function" or type(parent) ~= "table" then
        return nil
    end
    local host = { envFn = envFn }
    host.frame = _G.CreateFrame("Frame", nil, parent)
    host.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -30)
    host.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 8)
    host.frame:Hide()
    host.scroll = _G.CreateFrame("ScrollFrame", nil, host.frame, "UIPanelScrollFrameTemplate")
    host.scroll:SetPoint("TOPLEFT", host.frame, "TOPLEFT", 4, -4)
    host.scroll:SetPoint("BOTTOMRIGHT", host.frame, "BOTTOMRIGHT", -24, 4)
    host.child = _G.CreateFrame("Frame", nil, host.scroll)
    host.child:SetSize(520, 10)
    host.scroll:SetScrollChild(host.child)
    -- The pane reports its width late on first show and again on every resize.
    host.scroll:SetScript("OnSizeChanged", function()
        if not host.frame:IsShown() then return end
        local measured = host.scroll:GetWidth()
        if type(measured) == "number" and measured > 40 and measured - 8 ~= host.width then
            FishPlanWindow.Refresh(host)
        end
    end)
    return host
end

local function measureWith(host)
    return function(text, font)
        local fs = host.measureText
        if not fs then
            fs = host.child:CreateFontString(nil, "OVERLAY")
            fs:Hide()
            host.measureText = fs
        end
        local object = font == "small" and "GameFontHighlightSmall" or (font == "normal" and "GameFontNormal" or "GameFontHighlight")
        fs:SetFontObject(object)
        fs:SetText(text)
        local w = fs:GetStringWidth()
        if type(w) == "number" and w > 0 then return w end
        return 6 * #text
    end
end

-- Rebuild the rows from the current env. Returns "combat" while the client
-- is locked down and nil for a non-table host; "ok" on success.
function FishPlanWindow.Refresh(host)
    if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
        return "combat"
    end
    if type(host) ~= "table" then
        return nil
    end

    -- A throwing envFn must not take the redraw down with it.
    local ok, env = pcall(host.envFn)
    if not ok or type(env) ~= "table" then
        env = {}
    end

    local model = ns.FishPlan.Build(FishPlanWindow.Ctx(env))
    local blocks = ns.FishPlanView.Blocks(model)

    -- Follow the pane width only when the client reports a usable number.
    local measured = host.scroll:GetWidth()
    local width = 520
    if type(measured) == "number" and measured > 40 then
        width = measured - 8
    end

    host.measure = host.measure or measureWith(host)
    local result = ns.FishPlanLayout.Layout(blocks, width, host.measure)
    ns.FishPlanDraw.Draw(host, result.items)
    host.child:SetSize(width, math.max(result.height, 10))
    host.width = width
    host.layout = result
    return "ok"
end

function FishPlanWindow.Open(host)
    if type(host) == "table" then
        host.frame:Show()
        return FishPlanWindow.Refresh(host)
    end
end

function FishPlanWindow.Close(host)
    if type(host) == "table" then
        host.frame:Hide()
    end
end

-- Build the plan and return a concise stop suggestion for the tab.
-- Returns nil when the build fails, the hero is missing, or the hero has
-- no actionable stop or rank.
function FishPlanWindow.Stop(env)
    local ok, model = pcall(ns.FishPlan.Build, FishPlanWindow.Ctx(env))
    if not ok or type(model) ~= "table" or model.status ~= "ok" then
        return nil
    end
    if type(model.hero) ~= "table" then
        return nil
    end
    
    local hero = model.hero
    if hero.mode == "fish" and type(hero.stop) == "table" then
        local s = hero.stop
        local detail = "Fishing to " .. hero.doneAt .. ". " .. (s.pin and ("At " .. s.pin .. ".") or "No map pin yet.")
        if hero.above then
            detail = detail .. " Zone " .. hero.lo .. "-" .. hero.hi .. ", above your level."
        end
        return {
            zone = s.zone,
            text = "Plan stop: " .. s.place,
            detail = detail,
        }
    elseif hero.mode == "learn" and type(hero.rank) == "table" then
        return {
            zone = nil,
            text = "Plan: learn " .. hero.rank.learn,
            detail = hero.locked and ("Needs level " .. hero.rank.level .. ".") or "Fishing is at its cap.",
        }
    end
    
    return nil
end

-- Global reader: resolves the player guid from _G and delegates to Stop.
_G.MehloSkills_FishPlanStop = function()
    local guid = type(_G.UnitGUID) == "function" and _G.UnitGUID("player") or nil
    if not guid then
        return nil
    end
    return FishPlanWindow.Stop({
        skills = ns.db,
        bags = _G.MehloBagsDB,
        loggedGuid = guid,
        selectedGuid = guid,
        now = type(_G.time) == "function" and _G.time() or nil,
    })
end

return FishPlanWindow