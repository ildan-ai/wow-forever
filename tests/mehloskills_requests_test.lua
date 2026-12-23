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

function tests.fill_plan_prefers_stacks_that_add_up(_, assert_eq)
	local R = load().Requests
	local one = R.FillPlan({ { id = 785, count = 13 } },
		{ { bag = 0, slot = 1, id = 785, count = 20 }, { bag = 0, slot = 2, id = 785, count = 13 } }, 12)
	assert_eq(#one, 1, "one stack already matches")
	assert_eq(one[1].slot, 2, "the matching stack is used")
	assert_eq(one[1].whole, true, "it goes whole")
	local two = R.FillPlan({ { id = 785, count = 13 } },
		{ { bag = 0, slot = 1, id = 785, count = 12 }, { bag = 0, slot = 2, id = 785, count = 5 },
			{ bag = 0, slot = 3, id = 785, count = 8 } }, 12)
	assert_eq(#two, 2, "two stacks add up")
	assert_eq(two[1].whole and two[2].whole, true, "neither is split")
	assert_eq(two[1].slot + two[2].slot, 5, "the 5 and the 8 are used")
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

function tests.asking_again_after_a_part_send_does_not_ask_for_it_twice(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local spec = { items = { { id = 785, count = 20, src = "plan" } } }
	R.Ask(db, OW, OM, spec, 100)
	R.Sent(db, OM, "Mehl Ow", { { id = 785, count = 13 } }, { skillsDB = db }, true)
	assert_eq(R.Covers(R.Find(db, OW, OM), spec), true, "the request still covers the ask after a part send")
	R.Ask(db, OW, OM, spec, 200)
	assert_eq(R.Find(db, OW, OM).items[1].count, 7, "asking again keeps only the missing part")
end

function tests.a_part_send_of_crafted_goods_keeps_the_rest_of_the_craft(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local spec = {
		items = { { id = 6338, count = 4, src = "plan" } },
		crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 2, out = 6338,
			makes = 2, profession = "Blacksmithing", src = "plan",
			r = { { id = 2842, count = 2 }, { id = 3470, count = 4 } } } },
	}
	R.Ask(db, OW, OM, spec, 1)
	R.Sent(db, OM, "Mehl Ow", { { id = 6338, count = 1 } }, { skillsDB = db }, true)
	local r = R.Find(db, OW, OM)
	assert_eq(r.crafts[1].count, 2, "one mailed copy is not yet a whole craft")
	R.Sent(db, OM, "Mehl Ow", { { id = 6338, count = 2 } }, { skillsDB = db }, true)
	assert_eq(r.crafts[1].count, 1, "a second mail of the output pays for one craft")
	assert_eq(r.crafts[1].r[1].count, 1, "the Silver Bar cost drops with the craft")
	assert_eq(r.crafts[1].r[2].count, 2, "the Rough Grinding Stone cost drops with the craft")
end

function tests.steps_drop_a_craft_that_is_already_in_the_bags(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local r = R.Ask(db, OW, OM, {
		items = { { id = 6338, count = 1, src = "plan" } },
		crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 1, out = 6338,
			makes = 1, profession = "Blacksmithing", src = "plan",
			r = { { id = 2842, count = 1 }, { id = 3470, count = 2 } } } },
	}, 1)
	local rows = R.Steps(r, { [6338] = 1 }, {}, names)
	assert_eq(#rows, 1, "a craft already in the bags is not a step")
	assert_eq(rows[1].left, "Mail 1 Silver Rod", "only the mail step remains")
	assert_eq(rows[1].right, "in your bags", "the mail step reads as ready")
end

function tests.only_a_character_who_learned_the_recipe_is_asked_to_craft(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	db.characters[OC].professions.Cooking = {
		recipes = { { recipeID = 9, name = "Soup", learned = false, out = 500, makes = 1,
			r = { { id = 785, qty = 1 } } } },
	}
	db.characters[OM].professions.Cooking = {
		recipes = { { recipeID = 9, name = "Soup", learned = true, out = 500, makes = 1,
			r = { { id = 785, qty = 1 } } } },
	}
	local bagsDB = { characters = {
		[OW] = { bagItems = {} },
		[OC] = { bagItems = { { itemID = 785, count = 5 } } },
		[OM] = { bagItems = {} },
	} }
	local recipe = { recipeID = 9, name = "Soup", learned = false, out = 500, makes = 1,
		r = { { id = 785, qty = 1 } } }
	local asks = R.RecipeAsks({ skillsDB = db, bagsDB = bagsDB }, recipe, OW, OW)
	local craft
	for _, ask in ipairs(asks) do
		if ask.spec.crafts and #ask.spec.crafts == 1 then craft = ask end
	end
	assert_eq(craft.helper, OM, "the character who learned the recipe is asked to craft")
	for _, ask in ipairs(asks) do
		if ask.spec.crafts and #ask.spec.crafts > 0 then
			assert_eq(ask.helper == OC, false, "a character without the recipe is never asked to craft")
		end
	end
end

function tests.a_surname_from_the_bags_record_is_enough_to_mail(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	db.characters[OM].surname = nil
	local bagsDB = { characters = { [OM] = { name = "Mehl", surname = "Om" } } }
	assert_eq(R.MailName({ skillsDB = db, bagsDB = bagsDB }, OM, true), "Mehl Om",
		"the bags record supplies the missing surname")
end

function tests.a_feeder_craft_stays_asked_and_covered(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local spec = {
		items = { { id = 6338, count = 1, src = "plan" } },
		crafts = {
			{ recipeID = 1, recipe = "Silver Bar", count = 1, out = 2842, makes = 1, src = "plan", r = {} },
			{ recipeID = 7818, recipe = "Silver Rod", count = 1, out = 6338, makes = 1, src = "plan",
				r = { { id = 2842, count = 1 } } },
		},
	}
	R.Ask(db, OW, OM, spec, 100)
	assert_eq(R.Covers(R.Find(db, OW, OM), spec), true, "a request covers its own feeder craft")
	R.Ask(db, OW, OM, spec, 200)
	assert_eq(#R.Find(db, OW, OM).crafts, 2, "asking again keeps both crafts")
	db = makeDB()
	R.Ask(db, OW, OM, { items = spec.items }, 100)
	R.Ask(db, OW, OM, spec, 200)
	assert_eq(#R.Find(db, OW, OM).crafts, 2, "a merge adds the feeder craft too")
end

function tests.asking_again_after_a_part_craft_keeps_the_smaller_craft(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local spec = {
		items = { { id = 6338, count = 2, src = "plan" } },
		crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 2, out = 6338,
			makes = 1, src = "plan", r = { { id = 2842, count = 2 } } } },
	}
	R.Ask(db, OW, OM, spec, 1)
	R.Sent(db, OM, "Mehl Ow", { { id = 6338, count = 1 } }, { skillsDB = db }, true)
	assert_eq(R.Covers(R.Find(db, OW, OM), spec), true, "the request still covers the ask after a part craft")
	R.Ask(db, OW, OM, spec, 2)
	local r = R.Find(db, OW, OM)
	assert_eq(r.items[1].count, 1, "asking again keeps only the missing output")
	assert_eq(r.crafts[1].count, 1, "the craft count shrinks with the ask")
	assert_eq(r.crafts[1].r[1].count, 1, "the reagent count shrinks with the craft")
end

function tests.adding_a_craft_to_an_accepted_request_reopens_it(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local items = { { id = 6338, count = 1, src = "recipe" } }
	R.Ask(db, OW, OM, { items = items }, 1)
	R.Accept(db, OW, OM)
	R.Find(db, OW, OM).shown = true
	local spec = {
		items = items,
		crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 1, out = 6338,
			makes = 1, src = "recipe", r = { { id = 2842, count = 1 } } } },
	}
	assert_eq(R.Covers(R.Find(db, OW, OM), spec), false, "an accepted request without the craft is not covered")
	R.Ask(db, OW, OM, spec, 2)
	local r = R.Find(db, OW, OM)
	assert_eq(r.state, "open", "the new craft reopens the request")
	assert_eq(r.shown, nil, "the reopened request is shown again")
end

function tests.a_request_always_has_something_to_mail(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	assert_eq(R.Ask(db, OW, OM, { crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 1, out = 6338, makes = 1, src = "plan", r = {} } } }, 1), nil)
	R.Ask(db, OW, OM, { items = { { id = 6338, count = 1, src = "plan" } }, crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 1, out = 6338, makes = 1, src = "plan", r = {} } } }, 1)
	R.Trim(db, OM, { picks = { { ok = true, guid = OW } }, sendNow = {}, sendAfter = {}, craft = { { guid = OM, recipeID = 7818, forGuid = OW, out = 6338, crafts = 1 } } })
	assert_eq(R.Find(db, OW, OM), nil)
end

function tests.a_bound_output_takes_its_feeder_craft_with_it(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	local result = {
		sendNow = { { from = OM, to = OW, item = 785, count = 1, place = "bags" } },
		sendAfter = {},
		picks = {},
		craft = { { guid = OM, recipeID = 1, recipe = "Silver Bar", out = 2842, crafts = 1, makes = 1, forGuid = OM, count = 1 },
			{ guid = OM, recipeID = 7818, recipe = "Silver Rod", out = 6338, crafts = 1, makes = 1, forGuid = OW, count = 1 } },
	}
	db.characters[OM].professions.Blacksmithing = {
		recipes = { { recipeID = 7818, name = "Silver Rod", learned = true, out = 6338,
			r = { { id = 2842, qty = 1 } } } },
	}
	local spec = R.FromPlan(result, { skillsDB = db, isBound = function(id) return id == 6338 end }, OW, OM)
	assert_eq(#spec.crafts, 0, "a bound output takes its feeder craft with it")
	assert_eq(#spec.items, 1, "only the mailable item is asked")
	assert_eq(spec.items[1].id, 785, "the asked item is the mailable one")
end

function tests.two_recipes_for_one_item_are_not_both_crafted_for_one_copy(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	R.Ask(db, OW, OM, { items = { { id = 6338, count = 1, src = "recipe" } },
		crafts = { { recipeID = 1, recipe = "A", count = 1, out = 6338, makes = 1, src = "recipe", r = {} },
			{ recipeID = 2, recipe = "B", count = 1, out = 6338, makes = 1, src = "recipe", r = {} } } }, 1)
	local rows = R.Steps(R.Find(db, OW, OM), {}, {}, names)
	local n = 0
	for _, row in ipairs(rows) do
		if string.find(row.left, "Craft", 1, true) then n = n + 1 end
	end
	assert_eq(n, 1, "only one craft for one copy")
end

function tests.using_an_asked_item_does_not_keep_an_orphan_craft(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	-- The bar is mailed. The tube uses the bar but only feeds the bound rod.
	local result = {
		sendNow = { { from = OM, to = OW, item = 2842, count = 1, place = "bags" } },
		sendAfter = {},
		picks = {},
		craft = { { guid = OM, recipeID = 2, recipe = "Silver Tube", out = 999, crafts = 1, makes = 1, forGuid = OM, count = 1 },
			{ guid = OM, recipeID = 7818, recipe = "Silver Rod", out = 6338, crafts = 1, makes = 1, forGuid = OW, count = 1 } },
	}
	local tube = { recipeID = 2, name = "Silver Tube", learned = true, out = 999, r = { { id = 2842, qty = 1 } } }
	local rod = { recipeID = 7818, name = "Silver Rod", learned = true, out = 6338, r = { { id = 999, qty = 1 } } }
	db.characters[OM].professions.Blacksmithing = { recipes = { tube, rod } }
	local spec = R.FromPlan(result, { skillsDB = db, isBound = function(id) return id == 6338 end }, OW, OM)
	assert_eq(#spec.items, 1, "the bar itself is still asked for")
	assert_eq(#spec.crafts, 0, "a craft that feeds nothing mailed is dropped")
end

function tests.a_damaged_reagent_does_not_stop_the_trim(_, assert_eq)
	local R = load().Requests
	local db = makeDB()
	R.Ask(db, OW, OM, { items = { { id = 6338, count = 1, src = "recipe" } },
		crafts = { { recipeID = 7818, recipe = "Silver Rod", count = 1, out = 6338, makes = 1, src = "recipe", r = { { id = 2842, count = 1 } } } } }, 1)
	R.Find(db, OW, OM).crafts[1].r[1].id = nil
	local ok = pcall(R.Trim, db, OM, { picks = { { ok = true, guid = OW } }, sendNow = {}, sendAfter = {}, craft = {} })
	assert_eq(ok, true, "a reagent with no id is skipped, not an error")
	assert_eq(#R.Find(db, OW, OM).items, 1, "the request survives")
end

return tests
