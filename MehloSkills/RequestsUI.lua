local _, ns = ...
local RequestsUI = {}
ns.RequestsUI = RequestsUI

local Requests = ns and ns.Requests

-- Name lookup context for Requests.FullName / DisplayName.
local function nameCtx(db, bagsDB)
	return { skillsDB = db, bagsDB = bagsDB, isBound = RequestsUI.IsBound }
end

local function currentDB()
	if type(ns) == "table" and type(ns.db) == "table" then return ns.db end
	if type(_G.MehloSkillsDB) == "table" then return _G.MehloSkillsDB end
	return nil
end

-- Guarded item name; queues a data load when the info is not cached yet.
function RequestsUI.ItemName(id)
	local ci = _G.C_Item
	if ci and ci.GetItemInfo then
		local ok, name = pcall(ci.GetItemInfo, id)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	if ci and ci.RequestLoadItemDataByID then pcall(ci.RequestLoadItemDataByID, id) end
	return nil
end

-- bindType is the 14th value of GetItemInfo; 1 means soulbound on pickup.
function RequestsUI.IsBound(id)
	local ci = _G.C_Item
	if not (ci and ci.GetItemInfo) then return false end
	local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(ci.GetItemInfo, id)
	return ok and bindType == 1 or false
end

RequestsUI.NameCtx = nameCtx

local function ageText(seen, now)
	if type(seen) ~= "number" or type(now) ~= "number" then return nil end
	local d = math.floor((now - seen) / 86400)
	if d < 1 then return "bank seen today" end
	if d == 1 then return "bank seen 1 day ago" end
	return "bank seen " .. d .. " days ago"
end

local dateFn = _G.date or (type(os) == "table" and os.date) or nil

-- Rows describing what a helper must send to an asker.
function RequestsUI.HelperRows(opts)
	local rows = {}
	if not (Requests and type(opts) == "table") then return rows end
	local ctx = nameCtx(opts.db, opts.bagsDB)
	local live, bank = {}, {}
	if type(opts.bagsDB) == "table" then
		local okL, l, b = pcall(Requests.Holdings, opts.bagsDB, opts.helper)
		if okL then live, bank = l or {}, b or {} end
	end
	-- Live bag counts win over the recorded holdings.
	local ci = _G.C_Item
	if ci and ci.GetItemCount then
		for _, r in ipairs(opts.requests or {}) do
			local ids = {}
			for _, it in ipairs(type(r.items) == "table" and r.items or {}) do
				if type(it) == "table" and type(it.id) == "number" then ids[it.id] = true end
			end
			for _, c in ipairs(type(r.crafts) == "table" and r.crafts or {}) do
				if type(c) == "table" then
					for _, m in ipairs(type(c.r) == "table" and c.r or {}) do
						if type(m) == "table" and type(m.id) == "number" then ids[m.id] = true end
					end
					if type(c.out) == "number" then ids[c.out] = true end
				end
			end
			for id in pairs(ids) do
				local ok, n = pcall(ci.GetItemCount, id)
				if ok and type(n) == "number" then live[id] = n end
			end
		end
	end
	for _, r in ipairs(opts.requests or {}) do
		rows[#rows + 1] = {
			left = Requests.DisplayName(ctx, r.asker) .. " needs items from you",
			style = "heading", gap = 10,
		}
		if r.what then
			rows[#rows + 1] = { left = "For " .. Requests.Esc(r.what) }
		end
		local bankAge = nil
		local chars = type(opts.bagsDB) == "table" and opts.bagsDB.characters or nil
		local rec = type(chars) == "table" and chars[opts.helper] or nil
		if rec then bankAge = ageText(rec.bankScannedAt, opts.now) end
		local steps = Requests.Steps(r, live, bank, opts.itemName or RequestsUI.ItemName, bankAge)
		for _, s in ipairs(type(steps) == "table" and steps or {}) do
			rows[#rows + 1] = { left = s.left, right = s.right, indent = 8 }
		end
		rows[#rows + 1] = {
			left = "At a mailbox, Mehlo fills in the name and the items. You press Send.",
			style = "note",
			button = {
				text = "Can't do it",
				onClick = function()
					Requests.Decline(opts.db, r.asker, r.helper)
					if opts.refresh then opts.refresh() end
				end,
			},
		}
		if r.state == "open" then
			rows[#rows].button2 = {
				text = "OK",
				onClick = function()
					Requests.Accept(opts.db, r.asker, r.helper)
					if opts.refresh then opts.refresh() end
				end,
			}
		end
	end
	return rows
end

-- The one button (plus status text) fitting this asker/helper pair and spec.
function RequestsUI.PairButton(opts, asker, helper, spec)
	if not Requests then return nil, nil end
	if type(asker) ~= "string" or type(helper) ~= "string" then return nil, nil end
	if helper == opts.logged then return nil, nil end
	local okC, can = pcall(Requests.CanMail, opts.db, helper, asker)
	if not okC or not can then return nil, nil end
	local r = Requests.Find(opts.db, asker, helper)
	-- Bags db is separate; fall back only when the caller has none.
	local label = "Ask " .. Requests.DisplayName(nameCtx(opts.db, opts.bagsDB or opts.db), helper)
	local function act(fn)
		return function()
			fn(opts.db, asker, helper)
			if opts.refresh then opts.refresh() end
		end
	end
	if r and Requests.IsActive(r) and (spec == nil or Requests.Covers(r, spec)) then
		return { text = "Cancel", onClick = act(Requests.Cancel) },
			Requests.AskedText(r.asked, opts.now, dateFn)
	end
	if spec == nil then
		return nil, (r and r.state == "sent") and "Sent" or nil
	end
	if r and r.state == "sent" then return nil, "Sent" end
	local ask = {
		text = label,
		onClick = function()
			Requests.Ask(opts.db, asker, helper, spec, opts.now)
			if opts.refresh then opts.refresh() end
		end,
	}
	if r and r.state == "declined" then
		return ask, Requests.DisplayName(nameCtx(opts.db, opts.bagsDB or opts.db), helper) .. " can't do it"
	end
	return ask, nil
end

-- Attach pair buttons to plan rows and put the helper's own asks on top.
function RequestsUI.Decorate(rows, model, ctx, refresh)
	if type(rows) ~= "table" then return rows end
	local ok, out = pcall(function()
		local db = ctx.skills
		local result = model and model.result or nil
		local seen, copy = {}, {}
		for _, row in ipairs(rows) do
			local p = type(row) == "table" and row.pair or nil
			local nr = row
			if type(p) == "table" and type(p.from) == "string" and type(p.to) == "string"
				and not seen[p.to .. "|" .. p.from] then
				seen[p.to .. "|" .. p.from] = true
				local spec = Requests.FromPlan(result, nameCtx(db, ctx.bags), p.to, p.from)
				local button, text = RequestsUI.PairButton(
					{ db = db, bagsDB = ctx.bags, logged = ctx.loggedGuid, now = ctx.now, refresh = refresh },
					p.to, p.from, spec)
				-- A text-only status still needs the copied row.
				if button or text then
					-- Rows are shared; copy before adding fields.
					nr = {}
					for k, v in pairs(row) do nr[k] = v end
					nr.button = button
					if text then
						nr.right = (type(row.right) == "string" and row.right .. ", " or "") .. text
					end
				end
			end
			copy[#copy + 1] = nr
		end
		local helper = Requests.ForHelper(db, ctx.loggedGuid)
		local top = RequestsUI.HelperRows({
			db = db, bagsDB = ctx.bags, helper = ctx.loggedGuid,
			now = ctx.now, requests = helper, refresh = refresh,
		})
		for i = #top, 1, -1 do table.insert(copy, 1, top[i]) end
		return copy
	end)
	if ok and type(out) == "table" then return out end
	return rows
end

-- Button rows for one recipe page: who can craft it or has materials.
function RequestsUI.RecipeLines(ctx)
	if not (Requests and type(ctx) == "table") then return {} end
	local ok, lines = pcall(function()
		local db = currentDB() or ctx.skillsDB
		local nctx = nameCtx(db, ctx.bagsDB)
		local refresh
		if ns.SkillsUI and ns.SkillsUI.Refresh then
			refresh = function() ns.SkillsUI.Refresh() end
		end
		local lines = {}
		for i, entry in ipairs(Requests.RecipeAsks(nctx, ctx.recipe, ctx.guid, ctx.loggedGuid)) do
			local button, text = RequestsUI.PairButton(
				{ db = db, bagsDB = ctx.bagsDB, logged = ctx.loggedGuid, now = ctx.now, refresh = refresh },
				ctx.guid, entry.helper, entry.spec)
			if button or text then
				lines[#lines + 1] = {
					kind = "row",
					left = Requests.DisplayName(nctx, entry.helper)
						.. (entry.spec.crafts[1] and " can craft it" or " has materials"),
					right = text,
					button = button,
					gap = i == 1 or nil,
				}
			end
		end
		return lines
	end)
	return (ok and type(lines) == "table") and lines or {}
end

-- The client may make surnames mandatory for mail; ask it at call time.
local function uniqueNames()
	local fn = _G.RegionalUniqueNamesEnabled
	if type(fn) ~= "function" then return false end
	local ok, on = pcall(fn)
	return ok and on == true or false
end

-- Read-only view of the real mail window. Nothing here sends mail or sets money.
function RequestsUI.GameMailApi()
	local container = _G.C_Container or {}
	return {
		nameText = function()
			local box = _G.SendMailNameEditBox
			return box and box:GetText() or ""
		end,
		subjectText = function()
			local box = _G.SendMailSubjectEditBox
			return box and box:GetText() or ""
		end,
		bodyText = function()
			local box = _G.SendMailBodyEditBox
			return box and box:GetText() or ""
		end,
		setName = function(s)
			local box = _G.SendMailNameEditBox
			if box and box.SetText then box:SetText(s) end
		end,
		setSubject = function(s)
			local box = _G.SendMailSubjectEditBox
			if box and box.SetText then box:SetText(s) end
		end,
		hasItem = function(i) return _G.HasSendMailItem(i) end,
		money = function()
			local m = _G.GetSendMailMoney() or 0
			if _G.MoneyInputFrame_GetCopper and _G.SendMailMoney then
				local typed = _G.MoneyInputFrame_GetCopper(_G.SendMailMoney) or 0
				if typed > m then m = typed end
			end
			return m
		end,
		cod = function() return _G.GetSendMailCOD() end,
		cursorHasItem = function() return _G.CursorHasItem() end,
		clearCursor = function()
			if _G.ClearCursor then _G.ClearCursor() end
		end,
		slots = function()
			local out = {}
			local maxBags = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5
			for bag = 0, maxBags do
				local num = container.GetContainerNumSlots and container.GetContainerNumSlots(bag) or 0
				for slot = 1, num do
					local info = container.GetContainerItemInfo and container.GetContainerItemInfo(bag, slot) or nil
					if type(info) == "table" and info.itemID then
						out[#out + 1] = {
							bag = bag, slot = slot, id = info.itemID,
							count = info.stackCount, bound = info.isBound, locked = info.isLocked,
						}
					end
				end
			end
			return out
		end,
		pickup = function(bag, slot)
			if container.PickupContainerItem then container.PickupContainerItem(bag, slot) end
		end,
		split = function(bag, slot, n)
			if container.SplitContainerItem then container.SplitContainerItem(bag, slot, n) end
		end,
		attach = function(i)
			if _G.ClickSendMailItemButton then _G.ClickSendMailItemButton(i) end
		end,
		-- Empty slots of ordinary bags; reagent and profession bags cannot take every item.
		freeSlots = function()
			local out = {}
			for bag = 0, _G.NUM_BAG_SLOTS or 4 do
				local family
				if container.GetContainerNumFreeSlots then _, family = container.GetContainerNumFreeSlots(bag) end
				local num = container.GetContainerNumSlots and container.GetContainerNumSlots(bag) or 0
				if (family or 0) == 0 and container.GetContainerItemInfo then
					for slot = 1, num do
						if not container.GetContainerItemInfo(bag, slot) then out[#out + 1] = { bag = bag, slot = slot } end
					end
				end
			end
			return out
		end,
		item = function(i)
			if not _G.GetSendMailItem then return nil end
			local _, itemID, _, count = _G.GetSendMailItem(i)
			return itemID, count
		end,
		detach = function(i)
			if _G.ClickSendMailItemButton then _G.ClickSendMailItemButton(i, true) end
		end,
		mailShown = function()
			local frame = _G.SendMailFrame
			return frame and frame:IsVisible() and true or false
		end,
		after = function(seconds, fn)
			if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(seconds, fn) end
		end,
		maxAttach = _G.ATTACHMENTS_MAX_SEND or 12,
	}
end

-- One fill at a time; set while a split is on its way to the bags.
local filling
local SPLIT_TICK, SPLIT_TICKS = 0.1, 30
local AGAIN = " Press Fill this mail again."

local function mailDirty(api)
	local function has(s) return s ~= nil and s ~= "" end
	if has(api.nameText()) or has(api.subjectText()) or has(api.bodyText()) then return true end
	if api.money() > 0 or api.cod() > 0 then return true end
	for i = 1, api.maxAttach do
		if api.hasItem(i) then return true end
	end
	return false
end

local function inSlot(api, bag, slot)
	for _, s in ipairs(api.slots()) do
		if s.bag == bag and s.slot == slot then return s end
	end
	return nil
end

-- True while the planned stack is in its slot, unlocked, at exactly that size.
local function ready(api, op)
	local s = inSlot(api, op.bag, op.slot)
	return s ~= nil and s.id == op.id and s.count == op.count and not s.locked
end

local function takeOff(api)
	api.clearCursor()
	for i = 1, api.maxAttach do
		if api.hasItem(i) then api.detach(i) end
	end
	-- The mail was empty before; the game may have written an item name here.
	api.setSubject("")
end

local function mailMatches(api, ops)
	for i = 1, api.maxAttach do
		local op = ops[i]
		if op then
			local id, count = api.item(i)
			if id ~= op.id or count ~= op.count then return false end
		elseif api.hasItem(i) then
			return false
		end
	end
	return true
end

-- Every stack is now its planned size: attach them whole, then read the mail back.
local function attachAll(api, ops, name, total)
	local filled = 0
	for i, op in ipairs(ops) do
		if not ready(api, op) then
			takeOff(api)
			return false, "Your bags changed." .. AGAIN
		end
		api.pickup(op.bag, op.slot)
		if not api.cursorHasItem() then break end
		api.attach(i)
		if api.cursorHasItem() then break end
		filled = filled + op.count
	end
	-- Anything still on the cursor means an attach did not go through cleanly.
	if api.cursorHasItem() or not mailMatches(api, ops) then
		takeOff(api)
		return false, "The mail did not match the request, so Mehlo took the items off."
	end
	api.setName(name)
	api.setSubject("Items you asked for")
	local message = "Filled. Check it, then press Send."
	if filled < total then
		if #ops >= api.maxAttach then
			message = message .. " Send this one, then fill another for the rest."
		else
			message = message .. " Not all of it is in your bags."
		end
	end
	return true, message
end

-- Move op's part of its stack into an empty slot; false when it cannot start.
local function startSplit(api, op)
	local to = api.freeSlots()[1]
	local from = inSlot(api, op.bag, op.slot)
	if not (to and from and from.id == op.id and from.count > op.count and not from.locked) then return false end
	api.split(op.bag, op.slot, op.count)
	if not api.cursorHasItem() then return false end
	api.pickup(to.bag, to.slot)
	if api.cursorHasItem() then return false end
	op.bag, op.slot = to.bag, to.slot
	return true
end

-- Why a waiting fill has to stop, or nil to carry on.
local function stopReason(api)
	if _G.InCombatLockdown and _G.InCombatLockdown() then return "Stopped: you are in combat." end
	if not api.mailShown() then return "Stopped: the mail window was closed." end
	if mailDirty(api) then return "Stopped: the mail was changed." end
	if api.cursorHasItem() then return "Stopped: you picked something up." end
	return nil
end

-- Split the part stacks one at a time, waiting for each, then attach. Returns
-- ok and a message when it ends at once, otherwise reports through done later.
local function splitThenAttach(api, ops, parts, name, total, done)
	local index, ticks = 0, 0
	local check, tick
	local function stop(ok, message)
		filling = nil
		if not ok then api.clearCursor() end
		return ok, message
	end
	local function nextSplit()
		index, ticks = index + 1, 0
		local op = parts[index]
		if not op then return stop(attachAll(api, ops, name, total)) end
		if not startSplit(api, op) then return stop(false, "The stack could not be split." .. AGAIN) end
		api.after(SPLIT_TICK, tick)
	end
	check = function()
		local why = stopReason(api)
		if why then return stop(false, why) end
		if ready(api, parts[index]) then return nextSplit() end
		ticks = ticks + 1
		if ticks >= SPLIT_TICKS then return stop(false, "The split took too long." .. AGAIN) end
		api.after(SPLIT_TICK, tick)
	end
	-- An error must still end the wait, or the button would stay stuck.
	local function run(step)
		local good, ok, message = pcall(step)
		if not good then ok, message = stop(false, "Something went wrong." .. AGAIN) end
		return ok, message
	end
	tick = function()
		local ok, message = run(check)
		if message and done then done(ok, message) end
	end
	filling = true
	local ok, message = run(nextSplit)
	if message then return ok, message end
	return nil, "Working. Splitting a stack."
end

-- Fill the open mail window with what was asked. Returns ok and a message, or
-- nil while it waits for a split (done then gets the result), or nothing when
-- a fill is already waiting.
function RequestsUI.Fill(api, db, bagsDB, helper, asker, done)
	if filling then return nil end
	if _G.InCombatLockdown and _G.InCombatLockdown() then
		return false, "Not during combat."
	end
	local wanted
	for _, w in ipairs(Requests.Wanted(db, helper)) do
		if w.asker == asker then wanted = w.items break end
	end
	if not wanted then return false, "Nothing is asked for." end
	local name = Requests.MailName(nameCtx(db, bagsDB), asker, uniqueNames())
	if not name then
		return false, "Mehlo cannot tell the full mail name. Open that character once, then try again."
	end
	if mailDirty(api) then return false, "This mail already has something in it. Clear it first." end
	if api.cursorHasItem() then return false, "Put down the item on your cursor first." end
	local ops = Requests.FillPlan(wanted, api.slots(), api.maxAttach)
	if #ops == 0 then return false, "Nothing asked for is in your bags." end
	local total, parts = 0, {}
	for _, it in ipairs(wanted) do total = total + it.count end
	for _, op in ipairs(ops) do
		if not op.whole then parts[#parts + 1] = op end
	end
	if #parts == 0 then return attachAll(api, ops, name, total) end
	if #api.freeSlots() < #parts then
		return false, "You need a free bag slot to split a stack. Nothing was attached."
	end
	return splitThenAttach(api, ops, parts, name, total, done)
end

-- Send accounting: remember what the mail held when Send was pressed.
local pending

function RequestsUI.OnSendCalled(recipient)
	local items = {}
	for i = 1, (_G.ATTACHMENTS_MAX_SEND or 12) do
		if _G.HasSendMailItem(i) then
			local _, itemID, _, count = _G.GetSendMailItem(i)
			if itemID then items[#items + 1] = { id = itemID, count = count or 1 } end
		end
	end
	pending = { to = recipient, items = items }
end

function RequestsUI.OnSendFailed()
	pending = nil
end

function RequestsUI.OnSendSuccess()
	local p = pending
	pending = nil
	if not p then return false end
	local db = currentDB()
	if not db then return false end
	local okGuid, guid = pcall(_G.UnitGUID, "player")
	if not okGuid or type(guid) ~= "string" then return false end
	-- Fold the sent items into the matching open request, if any.
	return Requests.Sent(db, guid, p.to, p.items, nameCtx(db, _G.MehloBagsDB), uniqueNames())
end

-- Small guarded helpers; every WoW global is read at call time.
local function playerGuid()
	local ok, guid = pcall(_G.UnitGUID, "player")
	return (ok and type(guid) == "string") and guid or nil
end
local function now() return _G.time and _G.time() or 0 end
local function inCombat() return (_G.InCombatLockdown and _G.InCombatLockdown()) or false end
local function after(seconds, fn) if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(seconds, fn) else fn() end end
local popup, popupTitle, popupPane, popupList, pendingPopup, pendingLogin, hiddenByCombat, mailRow, mailLines
local function buildPopup()
	-- Frames cannot be created while the combat lockdown is on.
	if inCombat() or type(_G.CreateFrame) ~= "function" then return end
	local frame = _G.CreateFrame("Frame", "MehloSkillsRequestPopup", _G.UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(460, 100) frame:SetPoint("CENTER", 0, 80) frame:SetFrameStrata("DIALOG")
	frame:EnableMouse(true) frame:Hide()
	-- Escape closes only the popup and leaves the requests UI open.
	if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, "MehloSkillsRequestPopup") end
	popupTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	popupTitle:SetPoint("TOP", 0, -5) popupTitle:SetText("Mehlo Skills")
	local child = _G.CreateFrame("Frame", nil, frame)
	child:SetPoint("TOPLEFT", 14, -32) child:SetSize(430, 10)
	popup = frame popupPane = { child = child, state = {}, anchor = "ANCHOR_RIGHT" }
end
function RequestsUI.RefreshPopup()
	if not popup or inCombat() then return end
	local db = currentDB() if not db or not Requests then return end
	local requests = {}
	for _, entry in ipairs(popupList or {}) do
		for _, r in ipairs(Requests.ForHelper(db, entry.helper) or {}) do
			if r.asker == entry.asker and r.state == "open" then requests[#requests + 1] = r end
		end
	end
	if #requests == 0 then popup:Hide() return end
	local ctx = nameCtx(db, _G.MehloBagsDB)
	if #requests == 1 then
		popupTitle:SetText(Requests.DisplayName(ctx, requests[1].asker) .. " needs items from you")
	else popupTitle:SetText("Your characters need items from you") end
	local rows = RequestsUI.HelperRows({ db = db, bagsDB = _G.MehloBagsDB, helper = playerGuid(),
		now = now(), requests = requests, refresh = RequestsUI.RefreshPopup })
	-- With one request the first row repeats the title.
	if #requests == 1 then table.remove(rows, 1) end
	local okH, height = pcall(ns.PlanView.Draw, popupPane, rows, 430)
	popupPane.child:SetSize(430, okH and height or 10)
	popup:SetHeight((okH and height or 10) + 46)
	popup:Show()
end
function RequestsUI.ShowPopup()
	if inCombat() then pendingPopup = true return end
	local db, guid = currentDB(), playerGuid()
	if not (db and guid) or not Requests then return end
	local list = {}
	-- Only unshown open requests, first four; a request pops up once.
	for _, r in ipairs(Requests.ForHelper(db, guid) or {}) do
		if r.state == "open" and r.shown ~= true and #list < 4 then
			r.shown = true
			list[#list + 1] = { asker = r.asker, helper = r.helper or guid }
		end
	end
	if #list > 0 then popupList = list end
	if #list == 0 and not (popupList and popupList[1]) then return end
	buildPopup() RequestsUI.RefreshPopup()
end
-- 2. Row above the mail window with one Fill button per open request.
function RequestsUI.RefreshMailRow()
	if inCombat() or not (_G.SendMailFrame and _G.MailFrame) then return end
	local db, guid = currentDB(), playerGuid()
	if not (db and guid) or not Requests then return end
	local wanted = Requests.Wanted(db, guid)
	if #wanted == 0 then if mailRow then mailRow:Hide() end return end
	if not mailRow then
		if type(_G.CreateFrame) ~= "function" then return end
		-- Parented to SendMailFrame so it shows and hides with that tab.
		mailRow = _G.CreateFrame("Frame", nil, _G.SendMailFrame, "BasicFrameTemplateWithInset")
		mailRow:SetPoint("BOTTOMLEFT", _G.MailFrame, "TOPLEFT", 0, 4) mailRow:SetFrameStrata("HIGH") mailRow:SetWidth(384)
		local title = mailRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("TOP", 0, -5) title:SetText("Mehlo requests") mailLines = {}
	end
	local ctx = nameCtx(db, _G.MehloBagsDB) local shown = 0
	for i = 1, 3 do
		local w, line = wanted[i], mailLines[i]
		if w then
			shown = shown + 1
			line = line or {}
			if not line.text then
				local text = mailRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				text:SetPoint("TOPLEFT", 14, -30 - (i - 1) * 44) text:SetWidth(250) text:SetJustifyH("LEFT")
				local button = _G.CreateFrame("Button", nil, mailRow, "UIPanelButtonTemplate")
				button:SetPoint("TOPRIGHT", -14, -26 - (i - 1) * 44)
				-- A width makes the note wrap.
				local note = mailRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				note:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -2) note:SetWidth(360) note:SetJustifyH("LEFT")
				line.text, line.button, line.note = text, button, note mailLines[i] = line
			end
			line.text:SetText("Request: " .. Requests.DisplayName(ctx, w.asker) .. ", "
				.. #w.items .. (#w.items == 1 and " item" or " items"))
			line.button:SetText("Fill this mail")
			line.button:SetWidth(math.max(100, (line.button:GetTextWidth() or 0) + 24)) -- label never clipped
			local dbC, guidC, asker = db, guid, w.asker
			line.button:SetScript("OnClick", function()
				-- No message means a fill is already waiting; leave its note alone.
				local function say(_, msg)
					if msg and line.note then line.note:SetText(msg) end
				end
				say(RequestsUI.Fill(RequestsUI.GameMailApi(), dbC, _G.MehloBagsDB, guidC, asker, say))
			end)
			if line.asker ~= w.asker then line.note:SetText("") end
			line.asker = w.asker
			line.text:Show() line.button:Show() line.note:Show()
		elseif line then
			line.text:Hide() line.button:Hide() line.note:Hide()
		end
	end
	mailRow:SetHeight(34 + shown * 44)
	mailRow:Show()
end
-- 3. Login: warm item names, print notices, trim stale asks, show the popup.
function RequestsUI.Login()
	if inCombat() then pendingLogin = true return end
	local db, guid = currentDB(), playerGuid()
	if not (db and guid) or not Requests then return end
	if #(Requests.All(db) or {}) == 0 then return end
	local tries = 0
	local function finish()
		if inCombat() then pendingLogin = true return end
		for _, line in ipairs(Requests.Notices(db, guid, nameCtx(db, _G.MehloBagsDB), RequestsUI.ItemName) or {}) do
			print("|cffffd100Mehlo Skills:|r " .. line)
		end
		if #(Requests.ForHelper(db, guid) or {}) > 0 and ns.PlanModel then
			pcall(function()
				local model = ns.PlanModel.Build(ns.PlanModel.Context({
					skills = db, bags = _G.MehloBagsDB, settings = db.settings,
					loggedGuid = guid, selectedGuid = guid, now = now(), itemName = RequestsUI.ItemName,
				}))
				if model and model.result then Requests.Trim(db, guid, model.result) end
			end)
		end
		RequestsUI.ShowPopup()
	end
	local function start()
		local cont = _G.C_Container
		-- Bag 0 may not be known yet on a fresh login; bounded retries.
		if cont and cont.GetContainerNumSlots and not (cont.GetContainerNumSlots(0) > 0) and tries < 10 then
			tries = tries + 1 after(2, start) return
		end
		-- Touch every item id so its name starts loading.
		for _, r in ipairs(Requests.All(db)) do
			for _, key in ipairs({ "items", "sent" }) do
				for _, it in ipairs(type(r[key]) == "table" and r[key] or {}) do
					local id = type(it) == "table" and it.id or it
					if type(id) == "number" then RequestsUI.ItemName(id) end
				end
			end
		end
		after(2, finish)
	end
	start()
end
-- 4. Event dispatch. Showing and filling wait out combat; hiding does not.
function RequestsUI.OnEvent(event, a1, a2)
	if event == "PLAYER_ENTERING_WORLD" then
		if a1 or a2 then after(3, RequestsUI.Login) end
	elseif event == "PLAYER_REGEN_DISABLED" then
		if popup and popup:IsShown() then popup:Hide() hiddenByCombat = true end
	elseif event == "PLAYER_REGEN_ENABLED" then
		local doLogin, doShow, doRestore = pendingLogin, pendingPopup, hiddenByCombat
		pendingLogin, pendingPopup, hiddenByCombat = nil, nil, nil
		if doLogin then RequestsUI.Login()
		elseif doRestore then RequestsUI.RefreshPopup()
		elseif doShow then RequestsUI.ShowPopup() end
	elseif event == "MAIL_SHOW" or event == "BAG_UPDATE_DELAYED" then
		local isBags = event == "BAG_UPDATE_DELAYED"
		after(0.2, function()
			RequestsUI.RefreshMailRow()
			if isBags and popup and popup:IsShown() then RequestsUI.RefreshPopup() end
		end)
	elseif event == "MAIL_SEND_SUCCESS" then
		RequestsUI.OnSendSuccess()
		if mailLines then for _, line in ipairs(mailLines) do line.asker = nil end end
		after(0.2, RequestsUI.RefreshMailRow)
		if ns.SkillsUI and ns.SkillsUI.Refresh then pcall(ns.SkillsUI.Refresh) end
	elseif event == "MAIL_FAILED" then RequestsUI.OnSendFailed() end
end
-- 5. Load-time wiring: the event frame and the single SendMail hook.
if type(_G.CreateFrame) == "function" then
	local frame = _G.CreateFrame("Frame")
	for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
		"MAIL_SHOW", "BAG_UPDATE_DELAYED", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do
		pcall(frame.RegisterEvent, frame, name)
	end
	if type(frame.SetScript) == "function" then
		frame:SetScript("OnEvent", function(_, event, a1, a2) RequestsUI.OnEvent(event, a1, a2) end)
	end
end
if type(_G.hooksecurefunc) == "function" and type(_G.SendMail) == "function" then
	hooksecurefunc("SendMail", function(recipient) pcall(RequestsUI.OnSendCalled, recipient) end)
end

return RequestsUI
