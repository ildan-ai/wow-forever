local ns = ...

-- MehloSkills/Requests.lua: asks, mail steps, sent folding, notices,
-- fill plans, trimming and recipe page asks.

local function load()
	local ns2 = {}
	for _, f in ipairs({ "MehloSkills/Stock.lua", "MehloSkills/Knowers.lua", "MehloSkills/Requests.lua" }) do
		assert(loadfile(f))("MehloSkills", ns2)
	end
	return ns2
end

local OW, OM, OC, OT = "Player-1-A", "Player-1-B", "Player-1-C", "Player-1-D"

local function makeDB()
	local db = { characters = {}, requests = {} }
	local surnames = { Ow = OW, Om = OM, Oc = OC, Ot = OT }
	for surname, guid in pairs(surnames) do
		db.characters[guid] = { name = "Mehl", surname = surname, faction = "Horde", professions = {} }
	end
	return db
end

local function names(id)
	local n = { [785] = "Mageroyal", [2450] = "Briarthorn", [1210] = "Shadowgem",
		[2842] = "Silver Bar", [3470] = "Rough Grinding Stone", [6338] = "Silver Rod" }
	return n[id]
end

local tests = {}

function tests.asking_twice_keeps_one_request(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" }, { id = 2450, count = 20, src = "plan" } } }, 100)
	local r = R.Ask(db, OW, OM, { items = { { id = 785, count = 15, src = "plan" } } }, 200)
	assert_eq(#db.requests, 1, "one request per asker/helper pair")
	assert_eq(r.items[1].count, 15, "the newer count wins")
	assert_eq(#r.items, 2, "the other asked item stays")
end

function tests.om_to_ow_steps_mail_from_bags(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local r = R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" }, { id = 2450, count = 20, src = "plan" } } }, 100)
	local rows = R.Steps(r, { [785] = 13, [2450] = 20 }, {}, names)
	assert_eq(#rows, 2, "two mail rows when both stacks are in the bags")
	assert_eq(rows[1].left, "Mail 13 Mageroyal", "the first row names the item")
	assert_eq(rows[1].right, "in your bags", "a full stack reads as ready")
	assert_eq(rows[2].left, "Mail 20 Briarthorn", "the second row follows the ask order")
end

function tests.oc_to_ot_silver_rod_from_the_bank(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	db.characters[OC].professions.Blacksmithing = {
		recipes = { { recipeID = 7818, name = "Silver Rod", learned = true, out = 6338,
			r = { { id = 2842, qty = 1 }, { id = 3470, qty = 2 } } } },
	}
	local result = {
		sendNow = { { from = OC, to = OT, item = 1210, count = 1, place = "bank" } },
		sendAfter = { { from = OC, to = OT, item = 6338, count = 1, place = "bags" } },
		craft = { { guid = OC, recipeID = 7818, recipe = "Silver Rod", out = 6338, crafts = 1, makes = 1, forGuid = OT, count = 1 } },
		picks = {},
	}
	local spec = R.FromPlan(result, { skillsDB = db }, OT, OC)
	local r = R.Ask(db, OT, OC, spec, 100)
	local rows = R.Steps(r, {}, { [1210] = 1, [2842] = 1, [3470] = 2 }, names)
	assert_eq(#rows, 3, "bank, craft and mail read as three steps")
	assert_eq(rows[1].left, "1. From your bank: 1 Shadowgem, 1 Silver Bar, 2 Rough Grinding Stone",
		"the bank step lists the reagents in ask order")
	assert_eq(rows[2].left, "2. Craft 1 Silver Rod", "the craft step names the output")
	assert_eq(rows[2].right, "Blacksmithing", "the craft step names the profession")
	assert_eq(rows[3].left, "3. Mail 1 Shadowgem and 1 Silver Rod", "the mail step lists both items")
end

function tests.shared_first_name_only_the_addressed_asker_is_paid(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local ctx = { skillsDB = db }
	R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
	R.Ask(db, OT, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
	assert_eq(R.Sent(db, OM, "Mehl Ow", { { id = 785, count = 13 } }, ctx, true), true,
		"a full name match is accepted")
	assert_eq(R.Find(db, OW, OM).state, "sent", "the addressed asker is paid")
	assert_eq(R.Find(db, OT, OM).items[1].count, 13, "the other asker keeps its ask")
	assert_eq(R.Sent(db, OM, "Mehl", { { id = 785, count = 13 } }, ctx, true), false,
		"a first name alone matches nobody when names are unique")
end

function tests.shared_last_name_only_the_addressed_asker_is_paid(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local a, b = "Player-1-A", "Player-1-D"
	db.characters[a].name, db.characters[a].surname = "Ann", "Stone"
	db.characters[b].name, db.characters[b].surname = "Bob", "Stone"
	local ctx = { skillsDB = db }
	R.Ask(db, a, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
	R.Ask(db, b, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
	assert_eq(R.Sent(db, OM, "bob stone", { { id = 785, count = 13 } }, ctx, true), true,
		"the To box matches case-insensitively")
	assert_eq(R.Find(db, b, OM).state, "sent", "the addressed asker is paid")
	assert_eq(R.Find(db, a, OM).items[1].count, 13, "the shared surname asker keeps its ask")
end

function tests.mail_name_is_never_the_first_name_alone(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	db.characters[OC] = { name = "Solo", faction = "Horde", professions = {} }
	local ctx = { skillsDB = db }
	assert_eq(R.MailName(ctx, OC, true), nil, "a unique first name is not a mail name")
	assert_eq(R.MailName(ctx, OM, true), "Mehl Om", "a full name is the mail name")
	assert_eq(R.DisplayName(ctx, OM), "Mehl Om", "the display name is the full name")
end

function tests.partial_send_then_full_and_one_notice(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local ctx = { skillsDB = db }
	local r = R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" }, { id = 2450, count = 20, src = "plan" } } }, 100)
	assert_eq(R.Sent(db, OM, "Mehl Ow", { { id = 785, count = 13 } }, ctx, true), true,
		"a partial mail counts")
	assert_eq(r.state, "open", "a partial mail leaves the request open")
	assert_eq(r.items[1].id, 2450, "the sent item is dropped from the ask")
	assert_eq(r.items[1].count, 20, "the unsent item keeps its count")
	assert_eq(R.Sent(db, OM, "Mehl Ow", { { id = 2450, count = 30 } }, ctx, true), true,
		"an over supplied mail counts once")
	assert_eq(r.state, "sent", "a full mail closes the request")
	assert_eq(r.sent[1].count, 13, "the first sent count is kept")
	assert_eq(r.sent[2].count, 20, "no negative counts after an oversupply")
	local lines = R.Notices(db, OW, ctx, names)
	assert_eq(#lines, 1, "one notice for the whole request")
	assert_eq(lines[1], "Mehl Om sent 13 Mageroyal, 20 Briarthorn. Check your mail.",
		"the notice lists what was sent")
	assert_eq(#db.requests, 0, "a told request is removed")
	assert_eq(#R.Notices(db, OW, ctx, names), 0, "the notice is told once")
end

function tests.declined_asker_hears_it_once(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local ctx = { skillsDB = db }
	R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
	assert_eq(R.Decline(db, OW, OM), true, "an open request can be declined")
	local lines = R.Notices(db, OW, ctx, names)
	assert_eq(#lines, 1, "one decline notice")
	assert_eq(lines[1], "Mehl Om can't do your request.", "the decline notice wording")
	assert_eq(#db.requests, 0, "a told decline is removed")
end

function tests.cannot_mail_other_faction_realm_or_self(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	db.characters["Player-1-F"] = { name = "Ally", surname = "One", faction = "Alliance", professions = {} }
	db.characters["Player-2-E"] = { name = "Mehl", surname = "Other", faction = "Horde", professions = {} }
	assert_eq(R.CanMail(db, "Player-1-F", OW), false, "a faction gap blocks mail")
	assert_eq(R.CanMail(db, "Player-2-E", OW), false, "a realm gap blocks mail")
	assert_eq(R.CanMail(db, OW, OW), false, "mailing to yourself is pointless")
	assert_eq(R.CanMail(db, OM, OW), true, "a same faction same realm helper can mail")
end

function tests.damaged_save_never_raises(_, assert_eq)
	local R = load().Requests
	local db = { characters = {}, requests = "x" }
	assert_eq(#R.All(db), 0, "a string request list repairs to nothing")
	db.requests = { 5, { asker = 1 }, { asker = OW, helper = OM, state = "open", items = { { id = "a", count = 1 } } } }
	assert_eq(#R.All(db), 0, "junk and empty requests repair away")
	assert_eq(#R.Steps(nil), 0, "a nil request steps nowhere")
	assert_eq(R.Sent(nil, OM, "Mehl Om", {}, { skillsDB = db }, true), false,
		"sent folding on a nil db answers false")
end

function tests.cancel_keeps_what_was_already_sent(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local ctx = { skillsDB = db }
	R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" }, { id = 2450, count = 20, src = "plan" } } }, 100)
	assert_eq(R.Sent(db, OM, "Mehl Ow", { { id = 785, count = 13 } }, ctx, true), true,
		"part of the ask is mailed")
	assert_eq(R.Cancel(db, OW, OM), true, "the rest can be cancelled")
	local lines = R.Notices(db, OW, ctx, names)
	assert_eq(#lines, 1, "a cancelled request still reports its mail")
	assert_eq(lines[1], "Mehl Om sent 13 Mageroyal. Check your mail.",
		"the notice keeps the already sent part")
end

function tests.fill_plan_splits_skips_bound_and_caps(_, assert_eq)
	local R = load().Requests
	local ops = R.FillPlan({ { id = 785, count = 13 } },
		{ { bag = 0, slot = 1, id = 785, count = 5, bound = true }, { bag = 0, slot = 2, id = 785, count = 20 } }, 12)
	assert_eq(#ops, 1, "a bound stack is skipped and one stack fills the ask")
	assert_eq(ops[1].slot, 2, "the unbound stack is used")
	assert_eq(ops[1].count, 13, "the op takes only what the ask wants")
	assert_eq(ops[1].whole, false, "a partly used stack is not whole")
	local many = {}
	for i = 1, 15 do many[i] = { bag = 0, slot = i, id = 785, count = 1 } end
	assert_eq(#R.FillPlan({ { id = 785, count = 15 } }, many, 12), 12,
		"the attachment cap limits the op count")
end

function tests.trim_keeps_when_the_plan_cannot_tell(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
	R.Trim(db, OM, { picks = {}, sendNow = {}, sendAfter = {}, craft = {} })
	assert_eq(R.Find(db, OW, OM).items[1].count, 13,
		"a plan without a real pick leaves the ask alone")
	R.Trim(db, OM, { picks = { { ok = true, guid = OW } },
		sendNow = { { from = OM, to = OW, item = 785, count = 4 } }, sendAfter = {}, craft = {} })
	assert_eq(R.Find(db, OW, OM).items[1].count, 4, "a planned send shrinks the ask")
	R.Trim(db, OM, { picks = { { ok = true, guid = OW } }, sendNow = {}, sendAfter = {}, craft = {} })
	assert_eq(R.Find(db, OW, OM), nil, "nothing left to send removes the request")
end

function tests.recipe_page_asks_the_holder(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local bagsDB = { characters = {
		[OW] = { bagItems = {} },
		[OM] = { bagItems = { { itemID = 785, count = 30 } } },
		[OC] = { bagItems = { { itemID = 785, count = 30, isBound = true } } },
	} }
	local recipe = { recipeID = 9, name = "Elixir", learned = true, r = { { id = 785, qty = 13 } } }
	local asks = R.RecipeAsks({ skillsDB = db, bagsDB = bagsDB }, recipe, OW, OW)
	assert_eq(#asks, 1, "only the holder of unbound copies is asked")
	assert_eq(asks[1].helper, OM, "the ask goes to the helper with mailable copies")
	assert_eq(asks[1].spec.items[1].count, 13, "the ask covers the shortage")
	assert_eq(#R.RecipeAsks({ skillsDB = db, bagsDB = bagsDB }, recipe, OW, OM), 0,
		"excluding the holder leaves nobody to ask")
end

return tests
