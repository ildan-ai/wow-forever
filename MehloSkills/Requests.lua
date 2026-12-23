local _, ns = ...
local Requests = {}
ns.Requests = Requests

-- Pure module: no frames, no WoW globals. All functions tolerate nil or damaged input.

local STATES = { open = true, accepted = true, declined = true, sent = true }

local function isTable(v)
	return type(v) == "table"
end

local function isNonEmptyString(v)
	return type(v) == "string" and v ~= ""
end

-- Integer test for Lua 5.1: any number equals its floor only when it has no fraction.
local function isPositiveInt(v)
	return type(v) == "number" and v == math.floor(v) and v > 0 and v < math.huge
end

local function isValidCount(v)
	return type(v) == "number" and v >= 1 and v < math.huge
end

-- Copy a small spec entry so the request never keeps a reference to caller tables.
local function copyItem(it)
	if not isTable(it) then return nil end
	local id = it.id
	if not isPositiveInt(id) then return nil end
	local count = it.count
	if not isValidCount(count) then return nil end
	local src = it.src
	if src ~= "plan" and src ~= "recipe" then src = nil end
	return { id = id, count = count, src = src }
end

local function copyMaterials(r)
	local out = {}
	if isTable(r) then
		for _, m in ipairs(r) do
			if isTable(m) and isPositiveInt(m.id) and isValidCount(m.count) then
				out[#out + 1] = { id = m.id, count = m.count }
			end
		end
	end
	return out
end

-- Rebuild a craft with only valid fields; bad shapes become sane defaults.
local function copyCraft(c)
	if not isTable(c) then return nil end
	local recipeID = c.recipeID
	if type(recipeID) ~= "number" or recipeID ~= recipeID or recipeID == math.huge or recipeID == -math.huge then
		return nil
	end
	local count = c.count
	if not isValidCount(count) then return nil end
	local craft = { recipeID = recipeID, count = count }
	craft.recipe = type(c.recipe) == "string" and c.recipe or ""
	craft.out = type(c.out) == "number" and c.out or nil
	craft.makes = (type(c.makes) == "number" and c.makes >= 1) and c.makes or 1
	craft.profession = type(c.profession) == "string" and c.profession or nil
	local src = c.src
	if src ~= "plan" and src ~= "recipe" then src = nil end
	craft.src = src
	craft.r = copyMaterials(c.r)
	return craft
end

-- Escape a vertical bar so names stay readable when run through format strings.
function Requests.Esc(text)
	return (tostring(text):gsub("|", "||"))
end

-- First record with a real name wins; a missing surname can be filled from the other db.
function Requests.FullName(ctx, guid)
	if not isTable(ctx) then return nil end
	if not isNonEmptyString(guid) then return nil end
	local dbs = { ctx.skillsDB, ctx.bagsDB }
	local rec, recDB
	for _, db in ipairs(dbs) do
		local chars = isTable(db) and db.characters or nil
		local r = isTable(chars) and chars[guid] or nil
		if isTable(r) and isNonEmptyString(r.name) then
			rec, recDB = r, db
			break
		end
	end
	if not rec then return nil end
	local name = rec.name
	local surname = isNonEmptyString(rec.surname) and rec.surname or nil
	if not surname then
		-- Fill the gap from the other db's record when it knows a surname.
		local other = (recDB == ctx.skillsDB) and ctx.bagsDB or ctx.skillsDB
		local chars = isTable(other) and other.characters or nil
		local r2 = isTable(chars) and chars[guid] or nil
		if isTable(r2) and isNonEmptyString(r2.surname) then
			surname = r2.surname
		end
	end
	if surname then
		return name .. " " .. surname
	end
	return name
end

function Requests.DisplayName(ctx, guid)
	local n = Requests.FullName(ctx, guid)
	return (n and Requests.Esc(n)) or "another character"
end

-- The mail To box must hold a plain name; odd characters would break delivery.
function Requests.MailName(ctx, guid, uniqueNames)
	local full = Requests.FullName(ctx, guid)
	if not full then return nil end
	if string.find(full, "[|%c]") then return nil end
	local hasSurname
	if isTable(ctx) and isNonEmptyString(guid) then
		-- FullName already took the surname from either db, so a surname
		-- exists exactly when full differs from the plain name of the
		-- first record that has a name at all.
		for _, db in ipairs({ ctx.skillsDB, ctx.bagsDB }) do
			local chars = isTable(db) and db.characters or nil
			local r = isTable(chars) and chars[guid] or nil
			if isTable(r) and isNonEmptyString(r.name) then
				hasSurname = (full ~= r.name)
				break
			end
		end
	end
	if hasSurname then return full end
	if uniqueNames then return nil end
	return full
end

function Requests.Realm(guid)
	if type(guid) ~= "string" then return nil end
	return string.match(guid, "^Player%-(%d+)%-%x+$")
end

-- Mailing only makes sense inside one faction on one realm.
function Requests.CanMail(skillsDB, helper, asker)
	if helper == asker then return false end
	if not isTable(skillsDB) then return false end
	local chars = skillsDB.characters
	if not isTable(chars) then return false end
	local h, a = chars[helper], chars[asker]
	if not isTable(h) or not isTable(a) then return false end
	if type(h.faction) ~= "string" or type(a.faction) ~= "string" then return false end
	if h.faction ~= a.faction then return false end
	local rh, ra = Requests.Realm(helper), Requests.Realm(asker)
	if rh == nil or rh ~= ra then return false end
	return true
end

local function sanitizeItems(items)
	local out = {}
	if isTable(items) then
		for _, it in ipairs(items) do
			local c = copyItem(it)
			if c then out[#out + 1] = c end
		end
	end
	return out
end

local function sanitizeCrafts(crafts)
	local out = {}
	if isTable(crafts) then
		for _, c in ipairs(crafts) do
			local cc = copyCraft(c)
			if cc then out[#out + 1] = cc end
		end
	end
	return out
end

-- Repair stored requests in place so old or damaged saves cannot break callers.
function Requests.All(db)
	if not isTable(db) then return {} end
	if not isTable(db.requests) then
		db.requests = {}
	end
	local out = {}
	for _, r in ipairs(db.requests) do
		if isTable(r)
			and isNonEmptyString(r.asker)
			and isNonEmptyString(r.helper)
			and r.asker ~= r.helper
			and STATES[r.state]
		then
			r.items = sanitizeItems(r.items)
			r.crafts = sanitizeCrafts(r.crafts)
			if type(r.what) ~= "string" then r.what = nil end
			if type(r.asked) ~= "number" then r.asked = 0 end
			if isTable(r.sent) then
				r.sent = copyMaterials(r.sent)
				if #r.sent == 0 then r.sent = nil end
			else
				r.sent = nil
			end
			-- got is the lifetime mailed total; sanitize it just like sent.
			if isTable(r.got) then
				r.got = copyMaterials(r.got)
				if #r.got == 0 then r.got = nil end
			else
				r.got = nil
			end
			if (r.state == "open" or r.state == "accepted") and #r.items == 0 then
				-- An active request with nothing to mail is dead weight;
				-- crafts alone cannot be mailed, so they do not keep it.
			else
				out[#out + 1] = r
			end
		end
	end
	db.requests = out
	return out
end

function Requests.IsActive(r)
	return isTable(r) and (r.state == "open" or r.state == "accepted")
end

function Requests.Find(db, asker, helper)
	if not isNonEmptyString(asker) or not isNonEmptyString(helper) then return nil end
	for i, r in ipairs(Requests.All(db)) do
		if r.asker == asker and r.helper == helper then
			return r, i
		end
	end
	return nil
end

-- Shrink a spec craft to what is still missing after mailed goods.
-- Returns a craft table, or nil when nothing is left to craft.
local function stillAsked(craft, specItems, gotCount)
	if not isTable(craft) then return nil end
	local item
	if isTable(specItems) then
		for _, si in ipairs(specItems) do
			if isTable(si) and si.id == craft.out then item = si break end
		end
	end
	-- No matching spec item, so the craft is wanted as asked.
	if not item then return craft end
	local left = (item.count or 0) - (gotCount[craft.out] or 0)
	if left <= 0 then return nil end
	local makes = (type(craft.makes) == "number" and craft.makes >= 1) and craft.makes or 1
	local count = math.min(craft.count, math.ceil(left / makes))
	if count == craft.count then return craft end
	-- Partial ask: copy the craft and scale its reagents down with it.
	local copy = {}
	for k, v in pairs(craft) do copy[k] = v end
	copy.count = count
	if isTable(craft.r) then
		local r = {}
		for _, re in ipairs(craft.r) do
			if isTable(re) then
				r[#r + 1] = { id = re.id, count = math.ceil(re.count * count / craft.count) }
			end
		end
		copy.r = r
	end
	return copy
end

-- Keep only crafts whose output is mailed or feeds a kept craft. A
-- craft with no out stays as asked; otherwise its out must be a
-- requested item id or a reagent id of another kept craft. Passes
-- repeat until no more crafts become kept, so feeder chains survive.
local function neededCrafts(crafts, items)
	local ids = {}
	for _, it in ipairs(isTable(items) and items or {}) do
		if isTable(it) then ids[it.id] = true end
	end
	local kept = {}
	while true do
		local nextKept = {}
		for _, c in ipairs(isTable(crafts) and crafts or {}) do
			if isTable(c) then
				local keep = c.out == nil or ids[c.out] == true
				if keep then
					nextKept[#nextKept + 1] = c
					-- This craft's reagents now justify its own feeders.
					for _, re in ipairs(isTable(c.r) and c.r or {}) do
						if isTable(re) then ids[re.id] = true end
					end
				end
			end
		end
		-- The kept set only grows, so an equal count means a fixpoint.
		if #nextKept == #kept then return kept end
		kept = nextKept
	end
end

-- True when the request already covers everything the caller wants to add.
-- Goods already mailed (r.got) count toward the ask so they are not asked twice.
function Requests.Covers(request, spec)
	if not Requests.IsActive(request) or not isTable(spec) then return false end
	local hasAny = false
	local items = isTable(spec.items) and spec.items or nil
	local itemCount, gotCount = {}, {}
	for _, ri in ipairs(request.items or {}) do
		if isTable(ri) then itemCount[ri.id] = (itemCount[ri.id] or 0) + (ri.count or 0) end
	end
	for _, g in ipairs(request.got or {}) do
		if isTable(g) then gotCount[g.id] = (gotCount[g.id] or 0) + (g.count or 0) end
	end
	if items then
		for _, si in ipairs(items) do
			if isTable(si) then
				hasAny = true
				-- An id in neither list is not covered; both lists pool per id.
				local have = (itemCount[si.id] or 0) + (gotCount[si.id] or 0)
				if have < (si.count or 0) then return false end
			end
		end
	end
	local crafts = isTable(spec.crafts) and spec.crafts or nil
	if crafts then
		for _, sc in ipairs(crafts) do
			if isTable(sc) then
				hasAny = true
				-- Covered when the still-missing part of the craft fits
				-- inside a same-recipe craft of the request. A nil want
				-- means nothing is left to craft, so it is covered.
				local want = stillAsked(sc, items, gotCount)
				if want then
					local ok = false
					for _, rc in ipairs(request.crafts or {}) do
						if rc.recipeID == want.recipeID and rc.count >= want.count then
							ok = true
							break
						end
					end
					if not ok then return false end
				end
			end
		end
	end
	return hasAny
end

-- One request per pair: merge new asks into the live one or start over.
function Requests.Ask(db, asker, helper, spec, now)
	if not isTable(db) then return nil end
	if asker == helper then return nil end
	if not isNonEmptyString(asker) or not isNonEmptyString(helper) then return nil end
	if not isTable(spec) then return nil end
	local newItems = sanitizeItems(spec.items)
	local newCrafts = sanitizeCrafts(spec.crafts)
	-- Crafts alone cannot be mailed, so a spec with no items asks nothing.
	if #newItems == 0 then return nil end
	local existing, index = Requests.Find(db, asker, helper)
	if existing and Requests.IsActive(existing) then
		local wasCovered = Requests.Covers(existing, spec)
		-- Goods already mailed against this request shrink what is asked.
		local gotCount = {}
		for _, g in ipairs(existing.got or {}) do
			if isTable(g) then gotCount[g.id] = (gotCount[g.id] or 0) + (g.count or 0) end
		end
		for _, it in ipairs(newItems) do
			local count = it.count - (gotCount[it.id] or 0)
			local found
			for _, ri in ipairs(existing.items) do
				if ri.id == it.id then found = ri break end
			end
			if count <= 0 then
				-- All of it already arrived; drop the line instead of re-asking.
				if found then
					local pos
					for i, ri in ipairs(existing.items) do
						if ri == found then pos = i break end
					end
					table.remove(existing.items, pos)
				end
			elseif found then
				found.count = count
				found.src = it.src
			else
				existing.items[#existing.items + 1] = { id = it.id, count = count, src = it.src }
			end
		end
		for _, newCraft in ipairs(newCrafts) do
			-- Shrink to what is still missing after mailed goods; fully
			-- covered outputs drop out, feeder crafts stay as asked.
			local c = stillAsked(newCraft, newItems, gotCount)
			if c then
				local found
				for _, rc in ipairs(existing.crafts) do
					if rc.recipeID == c.recipeID then found = rc break end
				end
				if found then
					-- Replace the whole craft so stale fields cannot survive.
					local pos
					for i, rc in ipairs(existing.crafts) do
						if rc == found then pos = i break end
					end
					existing.crafts[pos] = c
				else
					existing.crafts[#existing.crafts + 1] = c
				end
			end
		end
		if not wasCovered then
			existing.state = "open"
			existing.shown = nil
		end
		existing.asked = now
		if type(spec.what) == "string" then
			existing.what = spec.what
		end
		return existing
	end
	local r = {
		asker = asker,
		helper = helper,
		items = newItems,
		crafts = newCrafts,
		what = type(spec.what) == "string" and spec.what or nil,
		asked = type(now) == "number" and now or 0,
		state = "open",
	}
	-- Keep the old sent list so a sent notice is still told about.
	r.sent = isTable(existing) and existing.sent or nil
	if r.sent ~= nil and #r.sent == 0 then r.sent = nil end
	if existing and index then
		db.requests[index] = r
	else
		local list = Requests.All(db)
		list[#list + 1] = r
	end
	return r
end

-- Cancel keeps a sent notice alive but drops nothing-to-send requests entirely.
function Requests.Cancel(db, asker, helper)
	local r, index = Requests.Find(db, asker, helper)
	if not r then return false end
	if isTable(r.sent) and #r.sent > 0 then
		r.state = "sent"
		r.items = {}
		r.crafts = {}
		return true
	end
	table.remove(db.requests, index)
	return true
end

function Requests.Accept(db, asker, helper)
	local r = Requests.Find(db, asker, helper)
	if r and r.state == "open" then
		r.state = "accepted"
		return true
	end
	return false
end

function Requests.Decline(db, asker, helper)
	local r = Requests.Find(db, asker, helper)
	if Requests.IsActive(r) then
		r.state = "declined"
		return true
	end
	return false
end

-- Active requests this helper owes, in stored order.
function Requests.ForHelper(db, helper)
	local out = {}
	if not isNonEmptyString(helper) then return out end
	for _, r in ipairs(Requests.All(db)) do
		if r.helper == helper and Requests.IsActive(r) then
			out[#out + 1] = r
		end
	end
	return out
end

-- Safe name lookup: a raising or broken itemName must not break the caller.
local function nameOf(itemName, id)
	if type(itemName) == "function" then
		local ok, name = pcall(itemName, id)
		if ok and type(name) == "string" then return name end
	end
	return "item " .. tostring(id)
end

-- Fold one delivered amount into a cumulative { id, count } list.
local function addDelivered(list, id, take)
	for _, s in ipairs(list) do
		if s.id == id then
			s.count = s.count + take
			return
		end
	end
	list[#list + 1] = { id = id, count = take }
end

-- Fold the attachment list of a confirmed mail into matching open requests,
-- shrinking items (and the crafts that would have made them) as they arrive.
function Requests.Sent(db, helper, recipient, attached, ctx, uniqueNames)
	if not isTable(db) then return false end
	if not isNonEmptyString(helper) then return false end
	if type(recipient) ~= "string" then return false end
	if not isTable(attached) then return false end
	-- The To box is free text; compare trimmed and case-insensitively.
	local want = string.lower(string.match(recipient, "^%s*(.-)%s*$") or "")
	if want == "" then return false end
	local remaining, attachedIds = {}, {}
	for _, a in ipairs(attached) do
		if isTable(a) and isPositiveInt(a.id) and isValidCount(a.count) then
			remaining[a.id] = (remaining[a.id] or 0) + a.count
			attachedIds[a.id] = true
		end
	end
	local changed = false
	for _, r in ipairs(Requests.All(db)) do
		if r.helper == helper and Requests.IsActive(r) then
			local mail = Requests.MailName(ctx, r.asker, uniqueNames)
			if mail and string.lower(mail) == want then
				for _, item in ipairs(r.items) do
					local have = remaining[item.id] or 0
					local take = math.min(item.count, have)
					if take > 0 then
						item.count = item.count - take
						remaining[item.id] = have - take
						-- sent feeds the one-shot notice; got is the
						-- lifetime mailed total and survives Notices.
						local sent = isTable(r.sent) and r.sent or nil
						if not sent then
							sent = {}
							r.sent = sent
						end
						addDelivered(sent, item.id, take)
						local got = isTable(r.got) and r.got or nil
						if not got then
							got = {}
							r.got = got
						end
						addDelivered(got, item.id, take)
						changed = true
					end
				end
				-- Drop fully delivered lines so stale rows cannot linger.
				local items = {}
				for _, item in ipairs(r.items) do
					if item.count > 0 then items[#items + 1] = item end
				end
				r.items = items
				-- Shrink each craft to what is still missing after this
				-- mail; reagent counts scale with the new run count.
				for _, craft in ipairs(r.crafts) do
					if isPositiveInt(craft.out) and attachedIds[craft.out] and craft.count > 0 then
						local makes = (type(craft.makes) == "number" and craft.makes >= 1) and craft.makes or 1
						local left = 0
						for _, item in ipairs(r.items) do
							if item.id == craft.out then left = item.count break end
						end
						local newCount = math.min(craft.count, math.ceil(left / makes))
						if newCount < craft.count then
							for _, re in ipairs(isTable(craft.r) and craft.r or {}) do
								if isTable(re) then
									re.count = math.ceil(re.count * newCount / craft.count)
								end
							end
							craft.count = newCount
						end
					end
				end
				local crafts = {}
				for _, craft in ipairs(r.crafts) do
					if craft.count > 0 then crafts[#crafts + 1] = craft end
				end
				r.crafts = crafts
				if #r.items == 0 then
					r.state = "sent"
					r.crafts = {}
				end
			end
		end
	end
	return changed
end

-- Turn finished requests into one notice line each for the asker, consuming them.
function Requests.Notices(db, asker, ctx, itemName)
	local out = {}
	if not isTable(db) or not isNonEmptyString(asker) then return out end
	local list = Requests.All(db)
	for _, r in ipairs(list) do
		if r.asker == asker then
			local who = Requests.DisplayName(ctx, r.helper)
			local hadSent = isTable(r.sent) and #r.sent > 0
			local line
			if hadSent then
				local parts = {}
				for _, s in ipairs(r.sent) do
					parts[#parts + 1] = s.count .. " " .. nameOf(itemName, s.id)
				end
				line = who .. " sent " .. table.concat(parts, ", ") .. ". Check your mail."
				r.sent = nil
			elseif r.state == "declined" then
				line = who .. " can't do your request."
			end
			if r.state == "declined" or r.state == "sent" then
				if r.state == "declined" and hadSent then
					line = line .. " " .. who .. " can't send the rest."
				end
				-- Removing here is what makes the notice one-shot.
				for i = #db.requests, 1, -1 do
					if db.requests[i] == r then table.remove(db.requests, i) end
				end
			end
			if line then out[#out + 1] = line end
		end
	end
	return out
end

-- The fewest stacks (at most limit) whose counts add up to exactly need, or nil.
local function exactStacks(stacks, need, limit)
	local best = { [0] = {} }
	for _, slot in ipairs(stacks) do
		-- Downwards, so one stack is never counted twice.
		for sum = need - slot.count, 0, -1 do
			local have, to = best[sum], sum + slot.count
			if have and #have < limit and (not best[to] or #best[to] > #have + 1) then
				local list = { unpack(have) }
				list[#list + 1] = slot
				best[to] = list
			end
		end
	end
	return best[need]
end

-- Pick bag slots for one mail's attachments, respecting the attachment cap.
function Requests.FillPlan(wanted, slots, max)
	local ops = {}
	if not isTable(wanted) or not isTable(slots) then return ops end
	if not isPositiveInt(max) then return ops end
	local used = {}
	for _, w in ipairs(wanted) do
		if #ops >= max then break end
		if isTable(w) and isPositiveInt(w.id) and isValidCount(w.count) then
			local stacks = {}
			for _, slot in ipairs(slots) do
				if isTable(slot) and slot.id == w.id
					and slot.bound ~= true and slot.locked ~= true
					and isPositiveInt(slot.count)
					and not used[slot]
				then
					stacks[#stacks + 1] = slot
				end
			end
			local left = w.count
			for _, slot in ipairs(exactStacks(stacks, left, max - #ops) or stacks) do
				if left <= 0 or #ops >= max then break end
				-- A slot split across two mails would be confusing, so use it once.
				local take = math.min(left, slot.count)
				used[slot] = true
				ops[#ops + 1] = { bag = slot.bag, slot = slot.slot, id = w.id, count = take, whole = (take == slot.count) }
				left = left - take
			end
		end
	end
	return ops
end

-- Compact shopping list per asker, in the order the helper sees the requests.
function Requests.Wanted(db, helper)
	local out = {}
	for _, r in ipairs(Requests.ForHelper(db, helper)) do
		if #r.items > 0 then
			local items = {}
			for _, it in ipairs(r.items) do
				items[#items + 1] = { id = it.id, count = it.count }
			end
			out[#out + 1] = { asker = r.asker, items = items }
		end
	end
	return out
end

-- Short age label; a broken stamp or clock degrades to a bare "Asked".
function Requests.AskedText(asked, now, dateFn)
	if type(asked) ~= "number" or type(now) ~= "number" then return "Asked" end
	if asked <= 0 or asked ~= asked or asked == math.huge or asked == -math.huge then return "Asked" end
	if type(dateFn) ~= "function" then return "Asked" end
	local ok, a = pcall(dateFn, "%Y%m%d", asked)
	if not ok then return "Asked" end
	local ok2, n = pcall(dateFn, "%Y%m%d", now)
	if not ok2 then return "Asked" end
	if a == n then return "Asked today" end
	local ok3, text = pcall(dateFn, "%b %d", asked)
	if not ok3 or type(text) ~= "string" then return "Asked" end
	return "Asked " .. text
end

-- Walking order for the helper: gather from the bank, craft, then mail it off.
function Requests.Steps(request, live, bank, itemName, bankAge)
	local out = {}
	if not isTable(request) then return out end
	local lv = isTable(live) and live or {}
	local bk = isTable(bank) and bank or {}
	local crafts = isTable(request.crafts) and request.crafts or {}
	local need, order = {}, {}
	local function needFor(id, count)
		if not isPositiveInt(id) or not isValidCount(count) then return end
		if need[id] == nil then
			need[id] = 0
			order[#order + 1] = id
		end
		need[id] = need[id] + count
	end
	-- Demand starts from the requested items, then grows by reagent
	-- counts of the crafts that are actually still needed.
	for _, item in ipairs(isTable(request.items) and request.items or {}) do
		if isTable(item) then
			needFor(item.id, item.count)
		end
	end
	-- Feeder crafts come first in the list, so the final crafts are
	-- handled first and their reagent demand feeds the earlier crafts.
	-- Two crafts can share one output, so count what earlier crafts
	-- already plan to make against the demand.
	local allocated = {}
	local runs = {}
	for i = #crafts, 1, -1 do
		local craft = crafts[i]
		if isTable(craft) and isValidCount(craft.count) and craft.count > 0 then
			local makes = (type(craft.makes) == "number" and craft.makes >= 1) and craft.makes or 1
			local run
			if isPositiveInt(craft.out) then
				local want = (need[craft.out] or 0) - (allocated[craft.out] or 0)
				local have = (type(lv[craft.out]) == "number" and lv[craft.out] or 0)
					+ (type(bk[craft.out]) == "number" and bk[craft.out] or 0)
				local lacking = math.max(want - have, 0)
				run = math.min(craft.count, math.ceil(lacking / makes))
				allocated[craft.out] = (allocated[craft.out] or 0) + run * makes
			else
				-- No output id, so the caller wants the craft as asked.
				run = craft.count
			end
			runs[craft] = run
			for _, re in ipairs(isTable(craft.r) and craft.r or {}) do
				if isTable(re) then
					needFor(re.id, math.ceil(re.count * run / craft.count))
				end
			end
		end
	end
	-- Output a craft still has to produce, per id.
	local madeBy = {}
	for _, craft in ipairs(crafts) do
		if isTable(craft) and isPositiveInt(craft.out) then
			local makes = (type(craft.makes) == "number" and craft.makes >= 1) and craft.makes or 1
			madeBy[craft.out] = (madeBy[craft.out] or 0) + (runs[craft] or 0) * makes
		end
	end
	local fromBank, shortAll = {}, {}
	local anyBank = false
	for _, id in ipairs(order) do
		local want = need[id] or 0
		local have = type(lv[id]) == "number" and lv[id] or 0
		local inBank = type(bk[id]) == "number" and bk[id] or 0
		fromBank[id] = math.min(math.max(want - have, 0), inBank)
		if fromBank[id] > 0 then anyBank = true end
		local short = want - have - fromBank[id] - (madeBy[id] or 0)
		if short > 0 then shortAll[id] = short end
	end
	local hasBankOrCraft = anyBank
	if anyBank then
		local parts = {}
		for _, id in ipairs(order) do
			if fromBank[id] > 0 then
				parts[#parts + 1] = fromBank[id] .. " " .. nameOf(itemName, id)
			end
		end
		out[#out + 1] = { left = "From your bank: " .. table.concat(parts, ", "), right = bankAge }
	end
	for _, craft in ipairs(crafts) do
		if isTable(craft) and isValidCount(craft.count) and (runs[craft] or 0) > 0 then
			hasBankOrCraft = true
			local makes = (type(craft.makes) == "number" and craft.makes >= 1) and craft.makes or 1
			local name
			if isPositiveInt(craft.out) then
				name = nameOf(itemName, craft.out)
			else
				name = Requests.Esc(craft.recipe or "")
			end
			local prof = type(craft.profession) == "string" and Requests.Esc(craft.profession) or nil
			out[#out + 1] = { left = "Craft " .. ((runs[craft] or 0) * makes) .. " " .. name, right = prof }
		end
	end
	local items = isTable(request.items) and request.items or {}
	if not hasBankOrCraft then
		-- Nothing to gather or craft, so spell out what each bag lookup means.
		for _, item in ipairs(items) do
			if isTable(item) and isPositiveInt(item.id) and isValidCount(item.count) then
				local have = type(lv[item.id]) == "number" and lv[item.id] or 0
				local right
				if have >= item.count then
					right = "in your bags"
				elseif have > 0 then
					right = have .. " in your bags"
				else
					right = "not in your bags"
				end
				out[#out + 1] = { left = "Mail " .. item.count .. " " .. nameOf(itemName, item.id), right = right }
			end
		end
	else
		local parts = {}
		for _, item in ipairs(items) do
			if isTable(item) and isPositiveInt(item.id) and isValidCount(item.count) then
				parts[#parts + 1] = item.count .. " " .. nameOf(itemName, item.id)
			end
		end
		if #parts > 0 then
			local text
			if #parts == 1 then
				text = parts[1]
			elseif #parts == 2 then
				text = parts[1] .. " and " .. parts[2]
			else
				local head = {}
				for i = 1, #parts - 1 do head[#head + 1] = parts[i] end
				text = table.concat(head, ", ") .. " and " .. parts[#parts]
			end
			out[#out + 1] = { left = "Mail " .. text, right = nil }
		end
	end
	-- Multi-step plans read better numbered; the short list stays unnumbered.
	if hasBankOrCraft then
		for i, step in ipairs(out) do
			step.left = i .. ". " .. step.left
		end
		for _, id in ipairs(order) do
			if shortAll[id] then
				out[#out + 1] = { left = "You still need " .. shortAll[id] .. " " .. nameOf(itemName, id), right = nil }
			end
		end
	end
	return out
end

-- Find one recipe in a character's saved professions. Profession names
-- are visited in sorted order so a guid that somehow lists the same
-- recipe id twice always answers the same record, and damaged saves
-- answer nil instead of raising.
local function findRecipe(skillsDB, guid, recipeID)
	if not isTable(skillsDB) or not isTable(skillsDB.characters) then
		return nil, nil
	end
	local record = skillsDB.characters[guid]
	if not isTable(record) or not isTable(record.professions) then
		return nil, nil
	end
	local names = {}
	for name in pairs(record.professions) do
		if type(name) == "string" then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local prof = record.professions[name]
		if isTable(prof) and isTable(prof.recipes) then
			for _, entry in ipairs(prof.recipes) do
				if isTable(entry) and entry.recipeID == recipeID then
					return entry, name
				end
			end
		end
	end
	return nil, nil
end

-- True only when ctx.isBound runs without error and says the item
-- binds on pickup. The pcall keeps a broken predicate from raising.
local function isBoundItem(ctx, id)
	if not isTable(ctx) or type(ctx.isBound) ~= "function" then
		return false
	end
	local ok, bound = pcall(ctx.isBound, id)
	return ok and bound == true
end

-- Turn one planner craft entry into a spec craft, adding the helper's
-- own feeder crafts first. The visited set is keyed on recipeID so a
-- feeder loop in the plan can recurse forever without hanging.
local function addPlanCraft(entry, ctx, helper, crafts, visited, result)
	local recipeID = entry.recipeID
	if visited[recipeID] then
		return
	end
	visited[recipeID] = true
	-- Reagents and profession come from the helper's saved recipe
	-- record; an unknown recipe still yields a craft with no reagents.
	local rec, profName = findRecipe(ctx.skillsDB, helper, recipeID)
	local r = {}
	if isTable(rec) and isTable(rec.r) then
		for _, reagent in ipairs(rec.r) do
			if isTable(reagent) and isPositiveInt(reagent.id)
				and type(reagent.qty) == "number" and reagent.qty > 0
				and reagent.qty < math.huge then
				r[#r + 1] = { id = reagent.id, count = reagent.qty * entry.crafts }
			end
		end
	end
	-- Feeders first: helper crafts whose output is one of these
	-- reagents, so a reader sees materials before the thing using them.
	for _, reagent in ipairs(r) do
		local list = isTable(result) and isTable(result.craft) and result.craft or nil
		if list then
			for _, feeder in ipairs(list) do
				if isTable(feeder) and feeder.guid == helper and feeder.forGuid == helper
					and feeder.out == reagent.id
					and isPositiveInt(feeder.recipeID)
					and isValidCount(feeder.crafts) then
					addPlanCraft(feeder, ctx, helper, crafts, visited, result)
				end
			end
		end
	end
	local recipe = isNonEmptyString(entry.recipe) and entry.recipe
		or (isNonEmptyString(rec and rec.name) and rec.name)
		or ""
	crafts[#crafts + 1] = {
		recipeID = recipeID,
		recipe = recipe,
		count = entry.crafts,
		out = isPositiveInt(entry.out) and entry.out or nil,
		makes = (type(entry.makes) == "number" and entry.makes >= 1) and entry.makes or nil,
		profession = profName,
		src = "plan",
		r = r,
	}
end

-- Build a request spec straight from a planner result: the items the
-- helper must send the asker, the crafts the helper must do for the
-- asker (feeders first), and the profession step that needs them.
function Requests.FromPlan(result, ctx, asker, helper)
	local items = {}
	local seen = {}
	-- Sum send counts per item id, sendNow first, then sendAfter, in
	-- first-seen order so the spec stays stable.
	if isTable(result) then
		for _, listName in ipairs({ "sendNow", "sendAfter" }) do
			local list = result[listName]
			if isTable(list) then
				for _, send in ipairs(list) do
					if isTable(send) and send.from == helper and send.to == asker
						and isPositiveInt(send.item) and isValidCount(send.count) then
						local id = send.item
						if seen[id] then
							items[seen[id]].count = items[seen[id]].count + send.count
						else
							seen[id] = #items + 1
							items[#items + 1] = { id = id, count = send.count, src = "plan" }
						end
					end
				end
			end
		end
	end
	-- Every craft the helper does for the asker, each with its own
	-- feeder crafts prepended, sharing one visited set across all of
	-- them so a recipe used twice is only listed once.
	local crafts = {}
	local visited = {}
	if isTable(result) and isTable(result.craft) then
		for _, entry in ipairs(result.craft) do
			if isTable(entry) and entry.guid == helper and entry.forGuid == asker
				and isPositiveInt(entry.recipeID) and isValidCount(entry.crafts) then
				addPlanCraft(entry, ctx, helper, crafts, visited, result)
			end
		end
		-- Crafted outputs the helper makes count as deliverable items
		-- too, unless the item was already asked for by id.
		for _, entry in ipairs(result.craft) do
			-- Only crafts this helper makes may be asked from this helper;
			-- another character's craft for the asker is not ours to send.
			if isTable(entry) and entry.guid == helper and entry.forGuid == asker
				and isPositiveInt(entry.out)
				and isValidCount(entry.count) and not seen[entry.out] then
				seen[entry.out] = #items + 1
				items[#items + 1] = { id = entry.out, count = entry.count, src = "plan" }
			end
		end
	end
	-- Bound on pickup items cannot travel, so they drop out of the
	-- items and out of any craft that would produce them.
	local kept, keptCrafts = {}, {}
	for _, item in ipairs(items) do
		if not isBoundItem(ctx, item.id) then
			kept[#kept + 1] = item
		end
	end
	for _, craft in ipairs(crafts) do
		if not (craft.out and isBoundItem(ctx, craft.out)) then
			keptCrafts[#keptCrafts + 1] = craft
		end
	end
	items, crafts = kept, keptCrafts
	-- A craft stays only when its output is mailed or feeds a kept craft.
	crafts = neededCrafts(crafts, items)
	if #items == 0 then
		-- Crafts alone cannot be mailed, so there is nothing to ask.
		return nil
	end
	-- Label the request with the asker's plan step that needs these
	-- ids: the first pick step whose reagents or outputs overlap.
	local ids = {}
	for _, item in ipairs(items) do
		ids[item.id] = true
	end
	for _, craft in ipairs(crafts) do
		if craft.out then
			ids[craft.out] = true
		end
		for _, reagent in ipairs(craft.r) do
			ids[reagent.id] = true
		end
	end
	local what
	if isTable(result) and isTable(result.picks) then
		for _, pick in ipairs(result.picks) do
			if isTable(pick) and pick.ok == true and pick.guid == asker and isTable(pick.steps) then
				for _, step in ipairs(pick.steps) do
					if isTable(step) and isTable(step.needs) then
						local hit = false
						for _, need in ipairs(step.needs) do
							if isTable(need) and ids[need.item] then
								hit = true
							end
						end
						if hit and isNonEmptyString(pick.profession) and isNonEmptyString(step.recipe) then
							what = pick.profession .. ": " .. step.recipe
						end
						if what then
							break
						end
					end
				end
			end
			if what then
				break
			end
		end
	end
	-- The raw planner counts are copied, not referenced, so later plan
	-- changes cannot mutate an accepted request.
	return { items = items, crafts = crafts, what = what }
end

-- Drop from this helper's active requests whatever the plan shows the
-- asker no longer needs. A plan that cannot speak for the asker (no
-- successful pick with real steps) keeps the request untouched, since
-- silence is not proof of no need.
function Requests.Trim(db, helper, result)
	if not isTable(db) or not isTable(result) or not isTable(result.picks) then
		return false
	end
	if not isNonEmptyString(helper) then return false end
	local changed = false
	for _, r in ipairs(Requests.ForHelper(db, helper)) do
		local asker = r.asker
		-- The plan can tell only when it walked real steps for this asker.
		local canTell = false
		for _, pick in ipairs(result.picks) do
			if isTable(pick) and pick.ok == true and pick.guid == asker
				and pick.noSteps ~= true then
				canTell = true
				break
			end
		end
		if canTell then
			-- Everything anybody plans to send this asker caps the need.
			local need = {}
			for _, listName in ipairs({ "sendNow", "sendAfter" }) do
				local list = result[listName]
				if isTable(list) then
					for _, send in ipairs(list) do
						if isTable(send) and send.to == asker
							and isPositiveInt(send.item) and isValidCount(send.count) then
							need[send.item] = (need[send.item] or 0) + send.count
						end
					end
				end
			end
			local oldItems = isTable(r.items) and r.items or {}
			local oldCrafts = isTable(r.crafts) and r.crafts or {}
			local items = {}
			for _, it in ipairs(oldItems) do
				local count
				if isTable(it) and isPositiveInt(it.id) then
					count = it.count
					-- Planned counts shrink to what the plan still needs;
					-- other sources are outside the plan's judgement.
					if it.src == "plan" and type(count) == "number" and count == count then
						count = math.min(count, need[it.id] or 0)
					end
				end
				if count ~= nil and isValidCount(count) then
					items[#items + 1] = { id = it.id, count = count, src = it.src }
				end
			end
			local crafts = {}
			for _, c in ipairs(oldCrafts) do
				local keep
				if isTable(c) and isPositiveInt(c.recipeID) then
					keep = c.src ~= "plan"
					if not keep then
						-- A planned craft survives only while the plan still
						-- crafts it for the asker, or for the helper while
						-- some item for the asker is still wanted.
						for _, entry in ipairs(isTable(result.craft) and result.craft or {}) do
							if isTable(entry) and entry.recipeID == c.recipeID
								and (entry.forGuid == asker
									or (entry.forGuid == helper and #items > 0)) then
								keep = true
								break
							end
						end
					end
				end
				if keep then crafts[#crafts + 1] = c end
			end
			-- A kept craft must still be mailed or feed a kept craft.
			crafts = neededCrafts(crafts, items)
			-- Kept crafts stay the same references in order, so length
			-- equality alone tells "nothing dropped".
			local same = #items == #oldItems and #crafts == #oldCrafts
			if same then
				for i, it in ipairs(items) do
					local o = oldItems[i]
					if not isTable(o) or o.id ~= it.id or o.count ~= it.count
						or o.src ~= it.src then
						same = false
						break
					end
				end
			end
			if not same then
				r.items = items
				r.crafts = crafts
				changed = true
			end
			-- Crafts alone cannot be mailed, so only empty items end it.
			if #items == 0 then
				if isTable(r.sent) and #r.sent > 0 then
					-- Keep the request only as a sent notice, like Cancel.
					if r.state ~= "sent" then
						r.state = "sent"
						changed = true
					end
					r.items = {}
					r.crafts = {}
				else
					local _, index = Requests.Find(db, asker, helper)
					if index and isTable(db.requests) then
						table.remove(db.requests, index)
					end
					changed = true
				end
			end
		end
	end
	return changed
end

-- Unbound copies one character holds in bags and bank, read straight
-- from the index so the owner's bound copies never inflate the count.
local function unboundCount(index, guid, id)
	local total = 0
	local perItem = isTable(index) and isTable(index.items) and index.items[id] or nil
	for _, h in ipairs(isTable(perItem) and perItem or {}) do
		if isTable(h) and h.guid == guid and (h.place == "bags" or h.place == "bank")
			and type(h.count) == "number" and h.count == h.count then
			local bound = type(h.bound) == "number" and h.bound or 0
			if bound > 0 and bound < math.huge then
				total = total + math.max(h.count - bound, 0)
			else
				total = total + h.count
			end
		end
	end
	return total
end

-- Unbound copies a guid holds, split by place. The viewer "" is
-- nobody, so Holders strips bound copies everywhere, which is exactly
-- what can travel to another character.
function Requests.Holdings(bagsDB, guid)
	local bags, bank = {}, {}
	local ok, index = pcall(function() return ns.Stock and ns.Stock.Get(bagsDB) end)
	if not ok or not isTable(index) or not isTable(index.items) then
		return bags, bank
	end
	for id in pairs(index.items) do
		if isPositiveInt(id) then
			local okH, holders = pcall(function() return ns.Stock.Holders(index, id, "") end)
			if okH and isTable(holders) then
				for _, h in ipairs(holders) do
					if isTable(h) and h.guid == guid
						and type(h.count) == "number" and h.count == h.count then
						if h.place == "bags" then
							bags[id] = (bags[id] or 0) + h.count
						elseif h.place == "bank" then
							bank[id] = (bank[id] or 0) + h.count
						end
					end
				end
			end
		end
	end
	return bags, bank
end

-- Ask buttons for one recipe page: who can mail the missing reagents,
-- and who can craft the item when the asker has not learned it yet.
function Requests.RecipeAsks(ctx, recipe, asker, excluded)
	if not isTable(ctx) or not isTable(recipe) then return {} end
	if not isPositiveInt(recipe.recipeID) then return {} end
	if not isNonEmptyString(asker) or not isNonEmptyString(recipe.name) then return {} end
	local name = recipe.name
	local okS, index = pcall(function() return ns.Stock and ns.Stock.Get(ctx.bagsDB) end)
	if not okS or not isTable(index) then return {} end
	local okK, knowerList = pcall(function()
		return ns.Knowers and ns.Knowers.Of(ns.Knowers.Get(ctx.skillsDB), recipe.recipeID)
	end)
	if not okK or not isTable(knowerList) then knowerList = {} end

	-- What the asker already holds: bags, bank and mail together.
	local function askerHas(id)
		local ok, holders = pcall(function() return ns.Stock.Holders(index, id, asker) end)
		local total = 0
		if ok and isTable(holders) then
			for _, h in ipairs(holders) do
				if isTable(h) and h.guid == asker
					and type(h.count) == "number" and h.count == h.count then
					total = total + h.count
				end
			end
		end
		return total
	end

	-- Shortage per reagent id, pooling duplicate ids in recipe.r and
	-- keeping first-appearance order for the walk below.
	local reagents = isTable(recipe.r) and recipe.r or {}
	local short, order, need = {}, {}, {}
	for _, re in ipairs(reagents) do
		if isTable(re) and isPositiveInt(re.id)
			and type(re.qty) == "number" and re.qty > 0 and re.qty < math.huge
			and need[re.id] == nil then
			order[#order + 1] = re.id
		end
	end
	for _, re in ipairs(reagents) do
		if isTable(re) and isPositiveInt(re.id)
			and type(re.qty) == "number" and re.qty > 0 and re.qty < math.huge then
			need[re.id] = (need[re.id] or 0) + re.qty
		end
	end
	for _, id in ipairs(order) do
		local lack = need[id] - askerHas(id)
		if lack > 0 then
			short[id] = lack
		end
	end

	-- Candidates: everyone seen in stock plus everyone who knows the
	-- recipe, deduped, never the asker or the excluded character, and
	-- only characters mail can actually reach.
	local seen, cands = {}, {}
	local okG, guidList = pcall(function() return ns.Stock.Guids(index) end)
	for _, list in ipairs({ okG and guidList or nil, knowerList }) do
		for _, guid in ipairs(isTable(list) and list or {}) do
			if type(guid) == "string" and not seen[guid] and guid ~= asker
				and guid ~= excluded
				and Requests.CanMail(ctx.skillsDB, guid, asker) then
				seen[guid] = true
				cands[#cands + 1] = guid
			end
		end
	end
	table.sort(cands, function(a, b)
		local na = Requests.FullName(ctx, a) or a
		local nb = Requests.FullName(ctx, b) or b
		if na ~= nb then return na < nb end
		return a < b
	end)

	-- Label: the asker's own profession, else the first knower's, so
	-- the reader sees which craft the ask targets.
	local what = name
	local _, askerProf = findRecipe(ctx.skillsDB, asker, recipe.recipeID)
	local prof = isNonEmptyString(askerProf) and askerProf or nil
	if not prof then
		for _, guid in ipairs(cands) do
			local _, p = findRecipe(ctx.skillsDB, guid, recipe.recipeID)
			if isNonEmptyString(p) then
				prof = p
				break
			end
		end
	end
	if prof then what = prof .. ": " .. name end

	local out = {}
	-- Crafting: only when the asker has not learned the recipe, the
	-- output can travel, and the candidate knows it. Only the first
	-- such candidate gets the craft, and a crafter gets no materials
	-- spec, so the asker is never asked twice for one recipe.
	local craftHelper
	local recipeOut = recipe.learned ~= true
		and type(recipe.out) == "number" and recipe.out == recipe.out
		and recipe.out > 0 and recipe.out < math.huge and recipe.out or nil
	if recipeOut and not isBoundItem(ctx, recipeOut) then
		for _, guid in ipairs(cands) do
			local rec, profName = findRecipe(ctx.skillsDB, guid, recipe.recipeID)
			-- A candidate who merely appears in the db has not learned
			-- the recipe, so only a learned record may craft it.
			if isTable(rec) and rec.learned == true then
				local makes = (type(recipe.makes) == "number" and recipe.makes >= 1
					and recipe.makes < math.huge) and recipe.makes or 1
				local r = {}
				for _, re in ipairs(reagents) do
					if isTable(re) and isPositiveInt(re.id)
						and type(re.qty) == "number" and re.qty > 0 and re.qty < math.huge then
						r[#r + 1] = { id = re.id, count = re.qty }
					end
				end
				out[#out + 1] = {
					helper = guid,
					spec = {
						items = { { id = recipeOut, count = makes, src = "recipe" } },
						crafts = { {
							recipeID = recipe.recipeID,
							recipe = name,
							count = 1,
							out = recipeOut,
							makes = makes,
							profession = profName,
							src = "recipe",
							r = r,
						} },
						what = what,
					},
				}
				craftHelper = guid
				break
			end
		end
	end
	-- Materials: walk the remaining candidates in order; each covers
	-- the still-short ids out of its own unbound bags and bank.
	for _, guid in ipairs(cands) do
		if guid ~= craftHelper then
			local items = {}
			for _, id in ipairs(order) do
				local lack = short[id]
				if lack and not isBoundItem(ctx, id) then
					local take = math.min(lack, unboundCount(index, guid, id))
					if take > 0 then
						items[#items + 1] = { id = id, count = take, src = "recipe" }
						short[id] = lack - take
					end
				end
			end
			if #items > 0 then
				out[#out + 1] = { helper = guid, spec = { items = items, crafts = {}, what = what } }
			end
		end
	end
	return out
end

return Requests
