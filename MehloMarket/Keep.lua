local _, ns = ...
local Keep = {}
ns.Keep = Keep

-- Read-only reader of MehloSkills and MehloBags saved variables plus
-- the decision logic of who should keep an item for their profession.
-- No client calls; never writes to the tables it reads.

-- Return true when v is a finite (non-NaN, non-infinite) number.
local function finite(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- Parse the second dash-separated field of a GUID as the realm segment.
-- "Player-6925-0123ABCD" returns "6925".  Returns nil when the GUID
-- does not split into at least two dash-delimited fields.
local function guidRealm(guid)
    if type(guid) ~= "string" then
        return nil
    end
    local first, rest = string.match(guid, "^([^-]+)-(.+)$")
    if not rest then
        return nil
    end
    local realm = string.match(rest, "^([^-]+)")
    return realm
end

-- Build a display name from name and optional surname.
-- Returns "Unknown" when name is not a string at all.
local function displayName(name, surname)
    if type(name) ~= "string" then
        return "Unknown"
    end
    if type(surname) == "string" and surname ~= "" then
        return name .. " " .. surname
    end
    return name
end

-- Deep-copy a recipe's r list, capping at 20 reagent pairs and
-- verifying each pair is well-formed.  Returns nil for junk or empty.
local function copyReagents(r)
    if type(r) ~= "table" or #r == 0 then
        return nil
    end
    local out = {}
    for i = 1, math.min(#r, 20) do
        local pair = r[i]
        if type(pair) ~= "table" then
            return nil
        end
        local id = pair.id
        local qty = pair.qty
        if not finite(id) or id <= 0 or not finite(qty)
            or qty ~= math.floor(qty) or qty <= 0 then
            return nil
        end
        out[i] = { id = id, qty = qty }
    end
    if #r > 20 then
        return nil
    end
    return out
end

-- Copy a single character record from the skillsDB.
-- Only learned recipes are included.
local function copyCharacter(guid, charEntry)
    if type(charEntry) ~= "table" then
        return nil
    end
    local professions = charEntry.professions
    if type(professions) ~= "table" then
        -- unreadable, skip this character entirely
        return nil
    end
    local c = {
        guid = guid,
        name = displayName(charEntry.name, charEntry.surname),
        faction = type(charEntry.faction) == "string" and charEntry.faction or nil,
        level = finite(charEntry.level) and charEntry.level or nil,
        professions = {},
        counts = nil,
    }
    for profName, p in pairs(professions) do
        if type(p) == "table" then
            local copied = {
                skill = finite(p.skill) and p.skill or nil,
                max = finite(p.max) and p.max or nil,
                skillAtScan = finite(p.skillAtScan) and p.skillAtScan or nil,
                recipes = nil,
            }
            local recipes = p.recipes
            if type(recipes) == "table" and next(recipes) ~= nil then
                local copiedRecipes = {}
                local count = 0
                for _, recipe in ipairs(recipes) do
                    if count >= 2000 then
                        break
                    end
                    if type(recipe) == "table" and recipe.learned == true then
                        copiedRecipes[#copiedRecipes + 1] = {
                            out = finite(recipe.out) and recipe.out or nil,
                            r = copyReagents(recipe.r),
                            diff = finite(recipe.diff) and recipe.diff or nil,
                            recipeID = type(recipe.recipeID) == "number" and recipe.recipeID or nil,
                            name = type(recipe.name) == "string" and recipe.name or nil,
                        }
                        count = count + 1
                    end
                end
                copied.recipes = copiedRecipes
            end
            c.professions[profName] = copied
        end
    end
    return c
end

-- Copy item counts from the bagsDB for one character, filtered by
-- the wanted set.
local function copyCounts(bagsDB, guid, wanted)
    if type(bagsDB) ~= "table" or type(bagsDB.characters) ~= "table" then
        return nil
    end
    local charData = bagsDB.characters[guid]
    if type(charData) ~= "table" then
        return nil
    end
    local counts = {}
    for itemID in pairs(wanted) do
        local function safeFieldSum(field)
            local t = charData[field]
            if type(t) ~= "table" then
                return 0
            end
            local v = t[itemID]
            if type(v) ~= "number" then
                return 0
            end
            if v == v and v >= 0 and v < math.huge then
                return math.floor(v)
            end
            return 0
        end
        local total = safeFieldSum("bags") + safeFieldSum("bank")
            + safeFieldSum("mail") + safeFieldSum("equipped")
        counts[itemID] = total
    end
    return counts
end

-- Take a snapshot of characters' professions and optional item counts.
-- Returns nil when skillsDB is not usable; returns a local copy so
-- later writes by the source addon cannot change it mid-computation.
function Keep.Snapshot(skillsDB, bagsDB, wanted)
    if type(skillsDB) ~= "table" then
        return nil
    end
    if skillsDB.version ~= 1 then
        return nil
    end
    local characters = skillsDB.characters
    if type(characters) ~= "table" then
        return nil
    end
    local snapshot = {
        characters = {},
        known = 0,
    }
    for guid, charEntry in pairs(characters) do
        if type(guid) == "string" then
            local c = copyCharacter(guid, charEntry)
            if c then
                -- Only count this character if its professions table
                -- had at least one readable profession, meaning it was
                -- successfully scanned.
                if next(c.professions) then
                    snapshot.known = snapshot.known + 1
                end
                if type(wanted) == "table" then
                    c.counts = copyCounts(bagsDB, guid, wanted)
                end
                snapshot.characters[guid] = c
            end
        end
    end
    return snapshot
end

-- Test whether a recipe's reagent list equals a given set of pairs.
-- Both sides are arrays of {id=, qty=} (recipes) or {id=, n=} (paths);
-- order is ignored.  The quantity field is read as n when qty is nil.
local function reagentsMatch(r, target)
    if type(r) ~= "table" or type(target) ~= "table" then
        return false
    end
    if #r ~= #target then
        return false
    end
    local function quantityOf(pair)
        return pair.qty ~= nil and pair.qty or pair.n
    end
    -- Build a frequency map from the target: each (id, qty) pair
    -- must appear the same number of times.
    local needed = {}
    for _, pair in ipairs(target) do
        local key = pair.id .. ":" .. tostring(quantityOf(pair))
        needed[key] = (needed[key] or 0) + 1
    end
    for _, pair in ipairs(r) do
        local key = pair.id .. ":" .. tostring(quantityOf(pair))
        if not needed[key] or needed[key] <= 0 then
            return false
        end
        needed[key] = needed[key] - 1
    end
    return true
end

-- Find a recipe within a profession that matches a paths entry.
-- An entry with a spell id matches by recipeID (falling back to the
-- recipe name); an entry with an output item matches by that item.
-- Returns the recipe entry, or nil.
local function findRecipe(prof, entry)
    if type(prof.recipes) ~= "table" then
        return nil
    end
    if entry.spell ~= nil then
        for _, recipe in ipairs(prof.recipes) do
            if recipe.recipeID == entry.spell then
                return recipe
            end
        end
        if type(entry.recipe) == "string" then
            for _, recipe in ipairs(prof.recipes) do
                if recipe.name == entry.recipe then
                    return recipe
                end
            end
        end
        return nil
    end
    if entry.out ~= nil then
        for _, recipe in ipairs(prof.recipes) do
            if recipe.out == entry.out then
                return recipe
            end
        end
        return nil
    end
    return nil
end

-- Determine whether a character has skill within the range for a
-- profession, and whether the skill has room to grow (skill < max
-- when max is set).  Non-finite values cause the check to fail.
local function inRange(prof, from, to)
    if not finite(prof.skill) then
        return false
    end
    if prof.skill < from or prof.skill >= to then
        return false
    end
    if finite(prof.max) and not (prof.skill < prof.max) then
        return false
    end
    return true
end

-- Difficulty rank for sorting: fresh diffs (0 -> 0, 1 -> 1, 2 -> 2)
-- come before stale/nil (3 -> 4).  3 with a stale skill is treated
-- as non-fresh.
local function diffRank(recipe, skillAtScan, currentSkill)
    if type(recipe.diff) ~= "number" or recipe.diff < 0 or recipe.diff > 3 then
        return 4
    end
    if recipe.diff == 3 then
        -- Fresh diff 3 means the skill was just learned: no candidate.
        -- When called from the ranking path this is a stale 3 or nil.
        -- Stale diff 3 ranks last among diffs.
        return 3
    end
    return recipe.diff
end

-- Veto: a fresh trivial recipe (diff == 3 and skill at scan equals
-- current skill) blocks candidacy.
local function isFreshTrivial(recipe, skillAtScan, currentSkill)
    if recipe.diff ~= 3 then
        return false
    end
    if type(skillAtScan) ~= "number" then
        return false
    end
    if type(currentSkill) ~= "number" then
        return false
    end
    return skillAtScan == currentSkill
end

-- Best difficulty value among fresh diffs for a character's recipes
-- matching an entry.  Returns nil when no matching recipe found or
-- all are stale/nil.  A diff is fresh only when skillAtScan equals
-- the character's current skill s; otherwise it is stale and does
-- not rank.
local function bestDiff(prof, entry, s)
    local recipe = findRecipe(prof, entry)
    if not recipe then
        return nil
    end
    if isFreshTrivial(recipe, prof.skillAtScan, s) then
        -- fresh trivial vetoes
        return nil
    end
    if type(recipe.diff) ~= "number" or recipe.diff < 0 or recipe.diff > 2 then
        -- stale or nil: does not rank
        return nil
    end
    -- A fresh diff requires skillAtScan to match current skill
    if type(prof.skillAtScan) ~= "number" or prof.skillAtScan ~= s then
        return nil
    end
    return recipe.diff
end

-- Candidate ranking comparison function.  decideHoldings must be a
-- boolean computed once (before sorting) that is true when every
-- ranked candidate has a non-nil counts[itemID]; when false, the
-- holdings step is skipped for every pair.
-- Returns true if a should sort before b.
-- Rules: (a) fewer held (counts[itemID]), (b) best difficulty among
-- fresh diffs, (c) lowest skill, (d) name ascending, (e) guid ascending.
-- Holdings only reorder and never remove a candidate; when any
-- candidate has nil counts the step is skipped.
local function candidateLess(a, b, itemID, decideHoldings)
    -- (a) fewest held
    if decideHoldings then
        local aCount = a.counts and a.counts[itemID]
        local bCount = b.counts and b.counts[itemID]
        if aCount ~= nil and bCount ~= nil and aCount ~= bCount then
            return aCount < bCount
        end
    end
    -- (b) best difficulty (lower is better)
    if a.bestDiff ~= b.bestDiff then
        if a.bestDiff ~= nil and b.bestDiff == nil then
            return true
        end
        if a.bestDiff == nil and b.bestDiff ~= nil then
            return false
        end
        if a.bestDiff ~= nil and b.bestDiff ~= nil then
            return a.bestDiff < b.bestDiff
        end
    end
    -- (c) lowest skill
    if a.skill ~= b.skill then
        return a.skill < b.skill
    end
    -- (d) name ascending
    if a.name ~= b.name then
        return a.name < b.name
    end
    -- (e) guid ascending
    return a.guid < b.guid
end

-- Check mailing rules for sending to another character.
-- Returns true if C qualifies to receive a mailed item.
local function canMailTo(c, playerGUID, snapshot, bind)
    if c.guid == playerGUID then
        return true
    end
    if bind ~= "unbound" then
        return false
    end
    if playerGUID == nil then
        return false
    end
    -- must share the same faction as the character holding the item
    local cChar = snapshot.characters[c.guid]
    if not cChar then
        return false
    end
    local cFaction = cChar.faction
    local playerChar = snapshot.characters[playerGUID]
    if not playerChar then
        return false
    end
    local playerFaction = playerChar.faction
    if type(playerFaction) ~= "string" or type(cFaction) ~= "string" then
        return false
    end
    if cFaction ~= playerFaction then
        return false
    end
    -- must be on the same realm
    local playerRealm = guidRealm(playerGUID)
    local cRealm = guidRealm(c.guid)
    if not playerRealm or not cRealm then
        return false
    end
    if cRealm ~= playerRealm then
        return false
    end
    return true
end

function Keep.Verdict(snapshot, itemID, ctx)
    if type(snapshot) ~= "table" or type(snapshot.characters) ~= "table" then
        return nil
    end
    if type(itemID) ~= "number" then
        return nil
    end
    if type(ctx) ~= "table" or type(ctx.paths) ~= "table" then
        return nil
    end
    local paths = ctx.paths.entries
    if type(paths) ~= "table" then
        return nil
    end
    local playerGUID = type(ctx.playerGUID) == "string" and ctx.playerGUID or nil
    local bind = ctx.bind
    local itemName = ctx.itemName
    if type(itemName) ~= "function" then
        return nil
    end

    -- For each character, the best entry and its metadata.
    -- candidate entries: guid -> { bestDiff, diffRank, to, profName, make, ... }
    local chars = {}
    -- maybe entries: guid -> { name, profName }
    local maybeChars = {}

    for _, entry in ipairs(paths) do
        if type(entry) == "table" then
            local r = entry.r
            if type(r) == "table" then
                local usesItem = false
                for _, reagent in ipairs(r) do
                    if reagent.id == itemID then
                        usesItem = true
                        break
                    end
                end
                if usesItem then
                    if not finite(entry.from) or not finite(entry.to) then
                        -- skip entry with non-finite bounds
                    else
                        local make = nil
                        if entry.spell ~= nil and type(entry.recipe) == "string" then
                            make = entry.recipe
                        elseif entry.out ~= nil then
                            make = itemName(entry.out)
                        end
                        if make ~= nil and type(make) == "string" and make ~= "" then
                            for guid, c in pairs(snapshot.characters) do
                                if type(c) == "table" then
                                    local prof = c.professions[entry.prof]
                                    if type(prof) == "table" then
                                        local s = prof.skill
                                        if inRange(prof, entry.from, entry.to) then
                                            local recipe = findRecipe(prof, entry)
                                            if recipe then
                                                -- Recipe found in the profession's recorded list.
                                                local recipeMatch = recipe.r ~= nil and reagentsMatch(recipe.r, r)
                                                if recipeMatch then
                                                    local diffOK = not isFreshTrivial(recipe, prof.skillAtScan, s)
                                                    if diffOK then
                                                        -- Candidate: has the matching recipe and is not
                                                        -- blocked by a fresh trivial diff.
                                                        local cur = chars[guid]
                                                        if not cur then
                                                            chars[guid] = {
                                                                guid = guid,
                                                                name = c.name,
                                                                skill = s,
                                                                counts = c.counts,
                                                                profName = entry.prof,
                                                                make = make,
                                                                bestDiff = bestDiff(prof, entry, s),
                                                                to = entry.to,
                                                            }
                                                        else
                                                            -- Keep the better entry: best fresh difficulty,
                                                            -- then lowest to.
                                                            local bestHere = bestDiff(prof, entry, s)
                                                            local replace = false
                                                            if bestHere ~= nil then
                                                                if cur.bestDiff == nil then
                                                                    replace = true
                                                                elseif bestHere < cur.bestDiff then
                                                                    replace = true
                                                                elseif bestHere == cur.bestDiff
                                                                    and entry.to < cur.to then
                                                                    replace = true
                                                                end
                                                            else
                                                                if cur.bestDiff == nil
                                                                    and entry.to < cur.to then
                                                                    replace = true
                                                                end
                                                            end
                                                            if replace then
                                                                cur.profName = entry.prof
                                                                cur.skill = s
                                                                cur.make = make
                                                                cur.bestDiff = bestHere
                                                                cur.to = entry.to
                                                            end
                                                        end
                                                    end
                                                else
                                                    -- Recipe exists but r is nil or differs: maybe.
                                                    if not maybeChars[guid] then
                                                        maybeChars[guid] = {
                                                            guid = guid,
                                                            name = c.name,
                                                            profName = entry.prof,
                                                        }
                                                    end
                                                end
                                            elseif prof.recipes == nil then
                                                -- No recipes recorded at all: maybe.
                                                if not maybeChars[guid] then
                                                    maybeChars[guid] = {
                                                        guid = guid,
                                                        name = c.name,
                                                        profName = entry.prof,
                                                    }
                                                end
                                            end
                                            -- recipes recorded but recipe not found: no maybe
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Filter candidates for mailing rules.
    local qualifying = {}
    local keepCandidate = nil
    for guid, cand in pairs(chars) do
        if cand.guid == playerGUID then
            keepCandidate = cand
        elseif canMailTo(cand, playerGUID, snapshot, bind) then
            qualifying[guid] = cand
        end
    end

    -- Rank all eligible candidates.
    local ranked = {}
    if keepCandidate then
        ranked[#ranked + 1] = keepCandidate
    end
    for _, cand in pairs(qualifying) do
        ranked[#ranked + 1] = cand
    end

    if #ranked == 0 then
        -- No candidate at all: check maybe candidates.
        -- Mailing rules apply the same as for send, except the player
        -- character always qualifies.
        local maybeRanked = {}
        for _, cand in pairs(maybeChars) do
            if cand.guid == playerGUID then
                maybeRanked[#maybeRanked + 1] = cand
            elseif canMailTo(cand, playerGUID, snapshot, bind) then
                maybeRanked[#maybeRanked + 1] = cand
            end
        end
        if #maybeRanked > 0 then
            table.sort(maybeRanked, function(a, b)
                if a.name ~= b.name then
                    return a.name < b.name
                end
                return a.guid < b.guid
            end)
            return {
                kind = "maybe",
                name = maybeRanked[1].name,
                prof = maybeRanked[1].profName,
            }
        end
        return nil
    end

    -- Sort all ranked candidates.  Decide once whether every candidate
    -- has non-nil counts[itemID]; if any lacks counts, skip holdings
    -- for every pair to maintain a consistent ordering.
    local decideHoldings = true
    for _, cand in ipairs(ranked) do
        if cand.counts ~= nil then
            if cand.counts[itemID] == nil then
                decideHoldings = false
                break
            end
        else
            decideHoldings = false
            break
        end
    end
    table.sort(ranked, function(a, b)
        return candidateLess(a, b, itemID, decideHoldings)
    end)

    local winner = ranked[1]

    -- The player character wins only when it is the unique best.
    if winner.guid == playerGUID then
        return { kind = "keep", make = winner.make }
    end

    -- Non-player won on holdings (rule a).  Compare player vs winner
    -- on rules b-e only.  If player is not strictly worse on those,
    -- keep wins.
    if keepCandidate then
        -- Compare winner vs player on bestDiff then skill only.
        -- Name and guid NEVER make a candidate beat the character
        -- holding the item.
        local function beatsBDiffSkill(a, b)
            if a.bestDiff ~= b.bestDiff then
                if a.bestDiff == nil then return false end
                if b.bestDiff == nil then return true end
                return a.bestDiff < b.bestDiff
            end
            if a.skill ~= b.skill then
                return a.skill < b.skill
            end
            -- Equal on both bestDiff and skill: keep wins (not strictly better)
            return false
        end
        -- keep wins when winner is not strictly better on bestDiff then skill
        if not beatsBDiffSkill(winner, keepCandidate) then
            return { kind = "keep", make = keepCandidate.make }
        end
    end

    return {
        kind = "send",
        to = winner.name,
        guid = winner.guid,
        make = winner.make,
    }
end

-- Audit paths entries: check that every output item and reagent item id
-- resolves through instantFn, and that the recipe name matches nameFn.
-- An entry without an output item (an enchant) has only its reagents
-- checked.  Returns a list of problem strings, empty when everything
-- is fine.  A non-table paths returns an empty list.  Every call runs
-- inside pcall so a failing Blizzard API never propagates.
function Keep.Audit(paths, instantFn, nameFn)
    if type(paths) ~= "table" then
        return {}
    end
    local entries = paths.entries
    if type(entries) ~= "table" then
        return {}
    end
    local problems = {}
    for _, entry in ipairs(entries) do
        if type(entry) == "table" then
            local recipe = entry.recipe or "?"
            if entry.out ~= nil then
                local ok1, outVal = pcall(instantFn, entry.out)
                if not ok1 or type(outVal) ~= "number" then
                    problems[#problems + 1] = recipe .. ": output " .. tostring(entry.out)
                        .. " unknown"
                end
            end
            local r = entry.r
            if type(r) == "table" then
                for _, pair in ipairs(r) do
                    if type(pair) == "table" then
                        local ok2, reagentVal = pcall(instantFn, pair.id)
                        if not ok2 or type(reagentVal) ~= "number" then
                            problems[#problems + 1] = recipe
                                .. ": reagent " .. tostring(pair.id) .. " unknown"
                        end
                    end
                end
            end
            local ok3, nameVal = pcall(nameFn, entry.out)
            if entry.out ~= nil and ok3 and type(nameVal) == "string" and nameVal ~= recipe then
                problems[#problems + 1] = recipe
                    .. ": output " .. tostring(entry.out)
                    .. " is named " .. nameVal
            end
        end
    end
    return problems
end

-- Decide whether a recipe item should be kept by the character holding
-- it to learn, or sent to an alt to learn.  The snapshot must have been
-- produced by Keep.Snapshot; req.prof is the profession name; req.skill
-- is the required skill level; ctx carries playerGUID, bind and
-- taughtName.
-- A character has learned the recipe when a recipe entry in that
-- profession has name matching ctx.taughtName (exact equality, only
-- when taughtName is a non-empty string).
-- Returns nil when inputs are invalid, when no character has the
-- profession, or when every character with the profession has already
-- learned the recipe.
-- Rank among alts: highest professions[req.prof].skill, then name
-- ascending, then guid ascending.  An alt whose skill is not a finite
-- number is skipped.
function Keep.RecipeVerdict(snapshot, req, ctx)
    if type(snapshot) ~= "table" or type(snapshot.characters) ~= "table" then
        return nil
    end
    if type(req) ~= "table" or type(req.prof) ~= "string" or req.prof == "" then
        return nil
    end
    if not finite(req.skill) then
        return nil
    end
    if type(ctx) ~= "table" then
        return nil
    end
    local bind = ctx.bind
    if bind ~= nil and type(bind) ~= "string" then
        return nil
    end
    local playerGUID = ctx.playerGUID
    if type(playerGUID) ~= "string" then
        return nil
    end
    local taughtName = ctx.taughtName

    local function hasLearned(c)
        if type(c.recipes) ~= "table" then
            return false
        end
        if type(taughtName) ~= "string" or taughtName == "" then
            return false
        end
        for _, recipe in ipairs(c.recipes) do
            if type(recipe) == "table" and recipe.name == taughtName then
                return true
            end
        end
        return false
    end

    local playerProf = nil
    local alts = {}

    for guid, c in pairs(snapshot.characters) do
        if type(c) == "table" then
            local prof = c.professions[req.prof]
            if type(prof) == "table" then
                if not hasLearned(prof) then
                    local skill = prof.skill
                    if finite(skill) then
                        if guid == playerGUID then
                            playerProf = prof
                        else
                            alts[#alts + 1] = {
                                guid = guid,
                                name = c.name,
                                skill = skill,
                                prof = prof,
                            }
                        end
                    end
                end
            end
        end
    end

    if playerProf then
        -- The character holding the item has the profession and has not
        -- learned the recipe: keep it. ready says whether their skill
        -- already meets the requirement, so the tooltip can say "use
        -- it" when the recipe is usable now.
        return {
            kind = "learnkeep",
            prof = req.prof,
            skill = req.skill,
            ready = playerProf.skill >= req.skill,
        }
    end

    if #alts == 0 then
        return nil
    end

    -- Filter alts that can receive mail.
    local qualifying = {}
    for _, alt in ipairs(alts) do
        if canMailTo(alt, playerGUID, snapshot, bind) then
            qualifying[#qualifying + 1] = alt
        end
    end

    if #qualifying == 0 then
        return nil
    end

    -- Sort: highest skill (descending), then name ascending, then guid ascending.
    table.sort(qualifying, function(a, b)
        if a.skill ~= b.skill then
            return a.skill > b.skill
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.guid < b.guid
    end)

    return {
        kind = "learnsend",
        prof = req.prof,
        skill = req.skill,
        to = qualifying[1].name,
        guid = qualifying[1].guid,
    }
end

function Keep.Status(snapshot)
    if type(snapshot) ~= "table" then
        return "Needs Mehlo Skills to know what your other characters can craft"
    end
    local known = type(snapshot.known) == "number" and snapshot.known or 0
    if known == 1 then
        return "Knows 1 character's professions"
    end
    return "Knows " .. known .. " characters' professions"
end