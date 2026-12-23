local _, ns = ...

local Cvars = {}

-- The game may hand a number back in another form, such as "1" for "1.0".
local function sameValue(current, original)
    if current == original then
        return true
    end
    local a, b = tonumber(current), tonumber(original)
    return a ~= nil and a == b
end

-- Sync keeps the game settings that the fishing addon wants in effect.
-- It saves every original value into db.restore before changing it, so the value can be put back later.
-- db is the saved table that survives a reload, disconnect and death.
-- env provides getCVar(name) and setCVar(name, value).
-- desired is a table mapping name to the string value we want while fishing.
function Cvars.Sync(db, env, desired)
    if type(db) ~= "table" then
        return
    end

    -- A missing or invalid desired table means nothing is wanted right now.
    if type(desired) ~= "table" then
        desired = {}
    end

    -- Step 1: save originals and apply each requested setting.
    for name, value in pairs(desired) do
        if type(value) == "string" then
            -- Make sure the restore table exists before touching it.
            if type(db.restore) ~= "table" then
                db.restore = {}
            end

            -- Save the current value only once, never overwrite with an already changed value.
            if db.restore[name] == nil then
                local current = env.getCVar(name)
                -- If the current value is not a string we cannot save it, so leave this CVar alone.
                if type(current) == "string" then
                    db.restore[name] = current
                else
                    -- Skip this name entirely; no change is made when the original cannot be saved.
                    value = nil
                end
            end

            -- Apply the new value only when it differs from what the game currently has.
            if value ~= nil and env.getCVar(name) ~= value then
                env.setCVar(name, value)
            end
        end
    end

    -- Step 2: restore settings that are no longer wanted.
    if type(db.restore) == "table" then
        -- Collect the names first so the table is not modified while being iterated.
        local names = {}
        for name in pairs(db.restore) do
            names[#names + 1] = name
        end

        for _, name in ipairs(names) do
            if desired[name] == nil then
                local original = db.restore[name]
                if type(original) ~= "string" then
                    -- A bad saved value can never be put back.
                    db.restore[name] = nil
                else
                    -- A refused write must neither stop the other settings nor lose the original.
                    pcall(env.setCVar, name, original)
                    local ok, current = pcall(env.getCVar, name)
                    if ok and sameValue(current, original) then
                        db.restore[name] = nil
                    end
                end
            end
        end
    end

    -- Step 3: clean up an empty restore table.
    if type(db.restore) == "table" and next(db.restore) == nil then
        db.restore = nil
    end
end

-- Changed returns true when there is at least one saved original waiting to be restored.
function Cvars.Changed(db)
    return type(db) == "table" and type(db.restore) == "table" and next(db.restore) ~= nil
end

ns.Cvars = Cvars