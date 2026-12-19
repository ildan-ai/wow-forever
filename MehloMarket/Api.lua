local _, ns = ...

-- This file publishes read-only answers other Mehlo addons ask for through
-- plain global functions; each returns a fresh copy and never throws.

local Api = {}

-- Deep copy of one step, so callers can mutate their answer without
-- touching the shared curated list.
local function copyStep(entry)
    local copy = {}
    for k, v in pairs(entry) do
        if k == "r" and type(v) == "table" then
            local reagents = {}
            for i, reagent in ipairs(v) do
                local rCopy = {}
                for rk, rv in pairs(reagent) do
                    rCopy[rk] = rv
                end
                reagents[i] = rCopy
            end
            copy[k] = reagents
        else
            copy[k] = v
        end
    end
    return copy
end

-- Only a non-empty string names a profession; anything else has no steps.
local function isProfession(profession)
    return type(profession) == "string" and profession ~= ""
end

-- One lookup shared by both price answers so the validation, recency
-- window and fresh-copy rule cannot drift apart.
local function priceFor(db, itemID, now, sale)
    if type(db) ~= "table" or type(now) ~= "number" then
        return nil
    end
    if type(itemID) ~= "number" or itemID ~= math.floor(itemID) or itemID <= 0 then
        return nil
    end
    local unit = ns.Market.RecentPrice(db, itemID, now)
    if type(unit) ~= "number" or not (unit > 0) or unit >= math.huge then
        return nil
    end
    local entry = db.prices[itemID]
    local seen = entry.seen
    if type(seen) ~= "number" then
        return nil
    end
    if not sale then
        return { unit = unit, seen = seen }
    end
    local verdict, net = ns.Market.Advise(nil, unit, nil, false)
    -- Only an auction answer is a sale the seller can actually make, and
    -- the net has to be a real positive price for the answer to mean.
    if verdict ~= "auction" or type(net) ~= "number" or not (net > 0) or net >= math.huge then
        return nil
    end
    return { unit = net, seen = seen }
end

function Api.StepsFor(profession)
    local ok, list = pcall(function()
        if not isProfession(profession) then
            return nil
        end
        local found = nil
        for _, entry in ipairs(ns.Paths.entries) do
            if entry.prof == profession then
                found = found or {}
                found[#found + 1] = copyStep(entry)
            end
        end
        return found
    end)
    if ok then
        return list
    end
    return nil
end

function Api.BuyPrice(db, itemID, now)
    local ok, price = pcall(priceFor, db, itemID, now, false)
    if ok then
        return price
    end
    return nil
end

function Api.SaleValue(db, itemID, now)
    local ok, price = pcall(priceFor, db, itemID, now, true)
    if ok then
        return price
    end
    return nil
end

-- The wrappers below run inside a game client where a thrown error from
-- another addon would surface as a UI bug, so each one swallows everything.

function _G.MehloMarket_LevelingStepsFor(profession)
    local ok, list = pcall(Api.StepsFor, profession)
    if ok then
        return list
    end
    return nil
end

local function timeNow()
    -- The clock exists in the client but stubs may drop it in tests.
    if type(_G.time) == "function" then
        return _G.time()
    end
    return 0
end

local function dbFor()
    -- Read the live database at call time; the addon may not have built
    -- one yet on first use.
    if ns.db ~= nil then
        return ns.db
    end
    return ns.Market.EnsureDB(_G.MehloMarketDB)
end

function _G.MehloMarket_BuyPriceFor(itemID)
    local ok, price = pcall(function() return Api.BuyPrice(dbFor(), itemID, timeNow()) end)
    if ok then
        return price
    end
    return nil
end

function _G.MehloMarket_SaleValueFor(itemID)
    local ok, price = pcall(function() return Api.SaleValue(dbFor(), itemID, timeNow()) end)
    if ok then
        return price
    end
    return nil
end

ns.Api = Api
