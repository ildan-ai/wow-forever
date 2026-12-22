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

return FishPlanWindow