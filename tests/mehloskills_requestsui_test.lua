local ns = ...

-- RequestsUI over fakes. Each test loads the modules into one fresh ns
-- with CreateFrame and hooksecurefunc off so nothing gets registered.
local OW, OM = "Player-1-A", "Player-1-B"

-- Save the listed globals, set them (false means nil), run fn through
-- pcall, restore everything, then surface a failure with error(err, 0).
local function withGlobals(tbl, fn)
  local saved = {}
  for name, value in pairs(tbl) do
    saved[name] = _G[name]
    _G[name] = value == false and nil or value
  end
  local ok, a, b, c = pcall(fn)
  for name in pairs(tbl) do _G[name] = saved[name] end
  if not ok then error(a, 0) end
  return a, b, c
end
-- load() loads the named files, in order, into one fresh ns table.
local function load(files)
  local mod = {}
  for _, f in ipairs(files) do assert(loadfile(f))("MehloSkills", mod) end
  return mod
end
local function loadRequests()
  return load({ "MehloSkills/Stock.lua", "MehloSkills/Knowers.lua",
    "MehloSkills/Requests.lua", "MehloSkills/RequestsUI.lua" })
end
local function newDB()
  return { characters = {
    [OW] = { name = "Mehl", surname = "Ow", faction = "Horde", professions = {} },
    [OM] = { name = "Mehl", surname = "Om", faction = "Horde", professions = {} },
  }, requests = {} }
end
local function ask(R, db)
  return R.Ask(db, OW, OM, { items = { { id = 785, count = 13, src = "plan" } } }, 100)
end
local specItems = { items = { { id = 785, count = 13, src = "plan" } } }
-- A fake mail window and bags that behave as measured in game: the send slot
-- ignores a split on the cursor and takes the source slot's whole stack, and a
-- split placed in an empty slot lands only after a server round trip.
-- opts: lag (ticks until a split lands, default 2; false means never),
-- free (empty bag slots, default 4), extra (added to every attached count).
local function fakeApi(slots, pre, opts)
  opts = opts or {}
  local lag = opts.lag
  if lag == nil then lag = 2 end
  local bags, free, timers, moves, attached = {}, {}, {}, {}, {}
  local cursor
  for _, s in ipairs(slots) do
    bags[#bags + 1] = { bag = s.bag, slot = s.slot, id = s.id, count = s.count,
      bound = s.bound, locked = s.locked }
  end
  for i = 1, (opts.free or 4) do free[i] = { bag = 1, slot = i } end
  local function at(bag, slot)
    for _, v in ipairs(bags) do
      if v.bag == bag and v.slot == slot then return v end
    end
  end
  local api = { attached = attached, splits = {}, shown = true, maxAttach = 12 }
  for name, read in pairs({ nameText = "name", subjectText = "subject", bodyText = "body" }) do
    api[name] = function() return pre[read] or "" end
  end
  api.setName, api.setSubject = function(s) pre.name = s end, function(s) pre.subject = s end
  api.money, api.cod = function() return pre.money or 0 end, function() return 0 end
  api.mailShown = function() return api.shown end
  api.hasItem = function(i) return attached[i] ~= nil end
  api.item = function(i)
    local a = attached[i]
    if a then return a.id, a.count end
  end
  api.cursorHasItem = function() return cursor ~= nil end
  api.clearCursor = function() cursor = nil end
  -- The player picks up something of their own.
  api.holdCursor = function() cursor = { from = { id = 1, count = 1 } } end
  api.slots = function()
    local out = {}
    for i, v in ipairs(bags) do
      out[i] = { bag = v.bag, slot = v.slot, id = v.id, count = v.count,
        bound = v.bound, locked = v.locked }
    end
    return out
  end
  api.freeSlots = function()
    local out = {}
    for _, f in ipairs(free) do
      if not at(f.bag, f.slot) then out[#out + 1] = { bag = f.bag, slot = f.slot } end
    end
    return out
  end
  api.split = function(bag, slot, n)
    local v = at(bag, slot)
    if cursor or not v or v.locked or n >= v.count then return end
    cursor = { from = v, n = n }
    api.splits[#api.splits + 1] = n
  end
  api.pickup = function(bag, slot)
    local v = at(bag, slot)
    if cursor == nil then
      if v and not v.locked then cursor = { from = v } end
    elseif cursor.n and not v then
      cursor.from.locked = true
      moves[#moves + 1] = { from = cursor.from, n = cursor.n, bag = bag, slot = slot, left = lag }
      cursor = nil
    end
  end
  api.attach = function(i)
    if not cursor then return end
    local v = cursor.from
    attached[i] = { id = v.id, count = v.count + (opts.extra or 0), from = v }
    v.locked = true
    cursor = nil
    if (pre.subject or "") == "" then pre.subject = "An item name" end
  end
  api.detach = function(i)
    if attached[i] then attached[i].from.locked = false end
    attached[i] = nil
  end
  api.after = function(_, fn) timers[#timers + 1] = fn end
  -- One tick: splits that are due land, then the waiting timers run.
  api.tick = function()
    for i = #moves, 1, -1 do
      local m = moves[i]
      if m.left then
        m.left = m.left - 1
        if m.left <= 0 then
          m.from.count = m.from.count - m.n
          m.from.locked = false
          bags[#bags + 1] = { bag = m.bag, slot = m.slot, id = m.from.id, count = m.n }
          table.remove(moves, i)
        end
      end
    end
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do fn() end
  end
  api.run = function()
    local n = 0
    while #timers > 0 and n < 200 do
      n = n + 1
      api.tick()
    end
  end
  return api
end
-- Press the button, let the timers run out, and collect what was reported.
local function press(UI, api, db)
  local res = {}
  local ok, msg = UI.Fill(api, db, nil, OM, OW, function(o, m) res.ok, res.msg = o, m end)
  if ok ~= nil then res.ok, res.msg = ok, msg end
  res.first = msg
  api.run()
  return res
end
local function fillCase(pre, slots)
  local ok, msg, name, first
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod, db = loadRequests(), newDB()
    ask(mod.Requests, db)
    local api = fakeApi(slots or {}, pre)
    ok, msg = mod.RequestsUI.Fill(api, db, nil, OM, OW)
    name, first = pre.name, api.attached[1]
  end)
  return ok, msg, name, first
end
local dirty = "This mail already has something in it. Clear it first."

local tests = {}
function tests.fill_refuses_a_mail_that_has_text(_, assert_eq)
  local ok, msg, name, first = fillCase({ body = "hi" })
  assert_eq(ok == false and msg == dirty and name == nil and first == nil, true,
    "the dirty mail is refused untouched")
end
function tests.fill_refuses_money(_, assert_eq)
  local ok, msg, name, first = fillCase({ money = 1 })
  assert_eq(ok == false and msg == dirty and name == nil and first == nil, true,
    "the money mail is refused untouched")
end
function tests.fill_attaches_split_stack_and_names_the_asker(_, assert_eq)
  local pre, api, res = {}, nil, nil
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod, db = loadRequests(), newDB()
    ask(mod.Requests, db)
    api = fakeApi({ { bag = 0, slot = 1, id = 785, count = 20 } }, pre)
    res = press(mod.RequestsUI, api, db)
  end)
  assert_eq(api.attached[1] and api.attached[1].count, 13, "the mail holds exactly what was asked")
  assert_eq(api.attached[2], nil, "nothing else is attached")
  assert_eq(res.first, "Working. Splitting a stack.", "the press says it is working")
  assert_eq(res.ok == true and res.msg == "Filled. Check it, then press Send."
    and pre.name == "Mehl Ow" and pre.subject == "Items you asked for", true,
    "the fill succeeds and names the asker")
  assert_eq(#api.splits == 1 and api.splits[1] == 13, true, "exactly one split with n=13")
  assert_eq(api.cursorHasItem(), false, "the cursor is left empty")
end
function tests.send_is_counted_only_on_success(_, assert_eq)
  local db = newDB()
  withGlobals({ CreateFrame = false, hooksecurefunc = false,
    UnitGUID = function() return OM end, MehloSkillsDB = db,
    HasSendMailItem = function(i) return i == 1 end,
    GetSendMailItem = function() return "Mageroyal", 785, 1, 13 end }, function()
    local mod = loadRequests()
    mod.db = db; ask(mod.Requests, db)
    local UI = mod.RequestsUI
    UI.OnSendCalled("Mehl Ow"); UI.OnSendFailed(); UI.OnSendSuccess()
    local r = mod.Requests.Find(db, OW, OM)
    assert_eq(r.state == "open" and r.items[1].count == 13, true,
      "a failed send leaves the open request untouched")
    UI.OnSendCalled("Mehl Ow"); UI.OnSendSuccess()
    assert_eq(r.state, "sent", "a successful send marks the request sent")
  end)
end
function tests.source_never_sends_or_sets_money(_, assert_eq)
  local text = assert(io.open("MehloSkills/RequestsUI.lua", "r")):read("*a")
  assert_eq(string.find(text, "SetSendMailMoney(", 1, true), nil, "no SetSendMailMoney call")
  assert_eq(string.find(text, "SetSendMailCOD(", 1, true), nil, "no SetSendMailCOD call")
  assert_eq(string.find(text, "_G.SendMail(", 1, true), nil, "no direct SendMail call")
end
function tests.ask_button_uses_the_full_name_and_flips_to_cancel(_, assert_eq)
  local db = newDB()
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local UI = loadRequests().RequestsUI
    local opts = { db = db, logged = OW, now = 100 }
    local b, t = UI.PairButton(opts, OW, OM, specItems)
    assert_eq(b.text == "Ask Mehl Om" and t == nil, true, "the fresh ask names the helper")
    b.onClick()
    local b2, t2 = UI.PairButton(opts, OW, OM, specItems)
    assert_eq(b2.text == "Cancel" and t2 == "Asked today", true,
      "the button flips to cancel with the ask age")
    b2.onClick()
    assert_eq(#db.requests, 0, "cancelling removes the request")
  end)
end
function tests.no_button_for_the_character_played_or_other_faction(_, assert_eq)
  local db = newDB()
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local UI = loadRequests().RequestsUI
    assert_eq(UI.PairButton({ db = db, logged = OM, now = 100 }, OW, OM, specItems), nil,
      "the character played gets no button")
    db.characters[OM].faction = "Alliance"
    assert_eq(UI.PairButton({ db = db, logged = OW, now = 100 }, OW, OM, specItems), nil,
      "the other faction gets no button")
  end)
end
function tests.decorate_adds_one_button_per_pair_and_shows_requests_on_top(_, assert_eq)
  local db = newDB()
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod = loadRequests()
    local rows = { { left = "a", pair = { from = OM, to = OW } },
      { left = "b", pair = { from = OM, to = OW } } }
    local model = { result = {
      sendNow = { { from = OM, to = OW, item = 785, count = 13, place = "bags" } },
      sendAfter = {}, craft = {}, picks = {} } }
    local out = mod.RequestsUI.Decorate(rows, model, { skills = db, loggedGuid = OW, now = 100 })
    assert_eq(out[1].button.text, "Ask Mehl Om", "the first pair row gets the ask button")
    assert_eq(out[2].button, nil, "the repeated pair gets no second button")
    assert_eq(rows[1].button, nil, "the input rows stay untouched")
    -- Now the logged character owes the ask: the request rows lead.
    ask(mod.Requests, db)
    local out2 = mod.RequestsUI.Decorate({}, model, { skills = db, loggedGuid = OM, now = 100 })
    assert_eq(out2[1].left, "Mehl Ow needs items from you", "the request heading leads the rows")
    local note
    for _, row in ipairs(out2) do
      if row.button and row.button.text == "Can't do it" then note = row end
    end
    assert_eq(note ~= nil and note.button2.text == "OK", true,
      "the note row carries decline and OK buttons")
    note.button2.onClick()
    assert_eq(mod.Requests.Find(db, OW, OM).state, "accepted", "OK accepts the request")
  end)
end
function tests.login_prints_once_and_waits_out_combat(_, assert_eq)
  local db, mod, lines = newDB(), nil, {}
  withGlobals({ CreateFrame = false, hooksecurefunc = false,
    InCombatLockdown = function() return true end }, function()
    mod = loadRequests()
    ask(mod.Requests, db)
    mod.Requests.Decline(db, OW, OM)
    mod.RequestsUI.Login()
  end)
  withGlobals({ CreateFrame = false, hooksecurefunc = false,
    InCombatLockdown = function() return false end,
    UnitGUID = function() return OW end,
    print = function(...)
      local parts = {}
      for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
      lines[#lines + 1] = table.concat(parts, " ")
    end,
    MehloSkillsDB = db, C_Timer = false, C_Container = false, C_Item = false }, function()
    mod.RequestsUI.OnEvent("PLAYER_REGEN_ENABLED")
    assert_eq(#lines, 1, "combat ends with exactly one notice")
    assert_eq(string.find(lines[1], "Mehl Om can't do your request.", 1, true) ~= nil, true,
      "the notice names the helper and the decline")
    mod.RequestsUI.Login()
    assert_eq(#lines, 1, "a second login prints nothing more")
  end)
end
function tests.popup_marks_a_request_shown_once(_, assert_eq)
  local db = newDB()
  withGlobals({ CreateFrame = false, hooksecurefunc = false,
    UnitGUID = function() return OM end,
    InCombatLockdown = function() return false end,
    MehloSkillsDB = db }, function()
    local mod = loadRequests()
    ask(mod.Requests, db)
    mod.RequestsUI.ShowPopup()
    local r = mod.Requests.Find(db, OW, OM)
    assert_eq(r.shown == true and r.state == "open", true,
      "the popup marks the request shown and keeps it open")
  end)
end
-- A recording fake frame, kept minimal for the PlanView button draw.
local function newFrame(kind)
  local f = { kind = kind, points = {}, scripts = {} }
  f.SetText, f.GetText = function(_, t) f.text = t end, function() return f.text or "" end
  f.GetTextWidth, f.GetStringWidth, f.GetStringHeight = function() return 7 * #(f.text or "") end,
    function() return 6 * #(f.text or "") end, function() return 14 end
  f.SetPoint = function(_, p, rel, rp, x, y)
    f.points[#f.points + 1] = { point = p, rel = rel, relPoint = rp, x = x, y = y }
  end
  f.ClearAllPoints, f.SetHeight = function() f.points = {} end, function(_, h) f.height = h end
  f.SetWidth, f.SetSize = function(_, w) f.w = w end, function(_, w, h) f.w, f.h = w, h end
  f.Show, f.Hide = function() f.shown = true end, function() f.shown = false end
  f.SetScript = function(_, n, fn) f.scripts[n] = fn end
  f.SetJustifyH, f.SetWordWrap = function(_, j) f.justifyH = j end, function(_, w) f.wrap = w end
  f.SetFontObject, f.SetTextColor = function(_, o) f.fontObject = o end, function() end
  f.CreateTexture, f.CreateFontString = function() return newFrame("Texture") end,
    function() return newFrame("FontString") end
  f.SetColorTexture, f.EnableMouse = function() end, function() end
  return f
end
function tests.plan_view_button_is_as_wide_as_a_long_name(_, assert_eq)
  local pane, label = nil, "Ask Mehlissandra Thunderwhisper"
  withGlobals({ CreateFrame = function() return newFrame("Button") end }, function()
    local mod = load({ "MehloSkills/PlanView.lua" })
    pane = { child = newFrame("Frame"), state = {} }
    mod.PlanView.Draw(pane, { { left = "x",
      button = { text = label, onClick = function() end } } }, 400)
  end)
  assert_eq(pane.state.pool[1].btn.w, 7 * #label + 24, "the button hugs the long name")
end
function tests.plan_rows_mark_send_and_craft_pairs(_, assert_eq)
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod = load({ "MehloSkills/Stock.lua", "MehloSkills/ProfFormat.lua",
      "MehloSkills/PlanModel.lua", "MehloSkills/PlanTips.lua", "MehloSkills/PlanRight.lua" })
    local rows = mod.PlanRight.Rows({
      picks = { {} },
      result = { sendNow = { { from = OM, to = OW, item = 785, count = 13, place = "bags" } },
        craft = { { guid = OM, recipe = "Silver Rod", crafts = 1, forGuid = OW } },
        sendAfter = {}, buy = {}, unpriced = {}, learn = {} },
    }, { skills = newDB() })
    local marked = 0
    for _, row in ipairs(rows) do
      if row.pair and row.pair.from == OM and row.pair.to == OW then marked = marked + 1 end
    end
    assert_eq(marked >= 2, true, "the send group and the craft row both carry the pair")
  end)
end
function tests.recipe_page_model_lines_carry_the_ask_button(_, assert_eq)
  local db = newDB()
  withGlobals({ CreateFrame = false, hooksecurefunc = false, MehloSkillsDB = false }, function()
    local mod = loadRequests()
    local lines = mod.RequestsUI.RecipeLines({
      recipe = { recipeID = 9, name = "Elixir", learned = true, r = { { id = 785, qty = 13 } } },
      guid = OW, loggedGuid = OW, skillsDB = db, now = 100,
      bagsDB = { characters = { [OW] = { bagItems = {} },
        [OM] = { bagItems = { { itemID = 785, count = 30 } } } } },
    })
    assert_eq(#lines, 1, "one line covers the one short reagent")
    assert_eq(lines[1].left, "Mehl Om has materials", "the line names the holder")
    assert_eq(lines[1].button.text, "Ask Mehl Om", "the line carries the ask button")
  end)
end
-- One press over a fresh request for 13 of item 785. opts go to the fake;
-- during(api, pre, world) runs after the press and before the timers.
local function fillRun(slots, opts, during)
  local pre, world, out = {}, { combat = false }, {}
  withGlobals({ CreateFrame = false, hooksecurefunc = false,
    InCombatLockdown = function() return world.combat end }, function()
    local mod, db = loadRequests(), newDB()
    ask(mod.Requests, db)
    local api = fakeApi(slots or { { bag = 0, slot = 1, id = 785, count = 20 } }, pre, opts)
    local res = {}
    local function done(o, m) res.ok, res.msg = o, m end
    local ok, msg = mod.RequestsUI.Fill(api, db, nil, OM, OW, done)
    if ok ~= nil then res.ok, res.msg = ok, msg end
    res.first = msg
    if during then during(api, pre, world) end
    api.run()
    out.api, out.pre, out.res, out.db, out.UI = api, pre, res, db, mod.RequestsUI
    -- Press again, for the tests that need a later press.
    out.again = function()
      local r = press(mod.RequestsUI, api, db)
      return r
    end
  end)
  return out
end
-- Nothing attached, nothing on the cursor, and the given message.
local function assertStopped(assert_eq, out, message)
  assert_eq(out.res.msg, message, "the message")
  assert_eq(out.res.ok, false, "the fill does not report success")
  assert_eq(out.api.attached[1], nil, "nothing is attached")
  assert_eq(out.api.cursorHasItem(), false, "the cursor is left empty")
end

function tests.second_press_while_waiting_does_nothing(_, assert_eq)
  local second = {}
  local pre = {}
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod, db = loadRequests(), newDB()
    ask(mod.Requests, db)
    local api = fakeApi({ { bag = 0, slot = 1, id = 785, count = 20 } }, pre)
    mod.RequestsUI.Fill(api, db, nil, OM, OW)
    second.ok, second.msg = mod.RequestsUI.Fill(api, db, nil, OM, OW)
    api.run()
    second.api = api
  end)
  assert_eq(second.ok, nil, "the second press reports no result")
  assert_eq(second.msg, nil, "the second press says nothing")
  assert_eq(#second.api.splits, 1, "the stack is split once")
  assert_eq(second.api.attached[1] and second.api.attached[1].count, 13, "the first fill still finishes")
end
function tests.a_retry_does_not_split_again(_, assert_eq)
  local out = fillRun()
  assert_eq(#out.api.splits, 1, "the first fill splits")
  out.api.detach(1)
  out.pre.name, out.pre.subject = nil, nil
  local r
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function() r = out.again() end)
  assert_eq(r.ok, true, "the retry fills")
  assert_eq(#out.api.splits, 1, "the retry does not split")
  assert_eq(out.api.attached[1] and out.api.attached[1].count, 13, "the retry attaches the split stack")
end
function tests.whole_and_split_stacks_add_up_to_the_ask(_, assert_eq)
  local out = fillRun({ { bag = 0, slot = 1, id = 785, count = 5 }, { bag = 0, slot = 2, id = 785, count = 20 } })
  assert_eq(out.res.ok, true, "the fill succeeds")
  assert_eq(out.api.attached[1].count, 5, "the small stack goes whole")
  assert_eq(out.api.attached[2].count, 8, "the rest is split off")
  assert_eq(out.api.attached[3], nil, "nothing else is attached")
end
function tests.a_split_that_never_lands_times_out(_, assert_eq)
  local out = fillRun(nil, { lag = false })
  assertStopped(assert_eq, out, "The split took too long. Press Fill this mail again.")
  local r
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function() r = out.again() end)
  assert_eq(r.msg ~= nil, true, "a later press is answered")
end
function tests.closing_the_mail_stops_the_wait(_, assert_eq)
  local out = fillRun(nil, nil, function(api) api.shown = false end)
  assertStopped(assert_eq, out, "Stopped: the mail window was closed.")
end
function tests.combat_stops_the_wait(_, assert_eq)
  local out = fillRun(nil, nil, function(_, _, world) world.combat = true end)
  -- The timers run inside the same globals only if combat is read at run time.
  assertStopped(assert_eq, out, "Stopped: you are in combat.")
end
function tests.a_changed_mail_stops_the_wait(_, assert_eq)
  local out = fillRun(nil, nil, function(_, pre) pre.body = "hi" end)
  assertStopped(assert_eq, out, "Stopped: the mail was changed.")
end
function tests.picking_something_up_stops_the_wait(_, assert_eq)
  local out = fillRun(nil, nil, function(api) api.holdCursor() end)
  assertStopped(assert_eq, out, "Stopped: you picked something up.")
end
function tests.a_wrong_count_in_the_mail_is_taken_off(_, assert_eq)
  local out = fillRun({ { bag = 0, slot = 1, id = 785, count = 13 } }, { extra = 1 })
  assertStopped(assert_eq, out, "The mail did not match the request, so Mehlo took the items off.")
  assert_eq(out.pre.subject, "", "the subject the game wrote is cleared")
  assert_eq(out.pre.name, nil, "no name is filled in")
end
function tests.no_free_bag_slot_attaches_nothing(_, assert_eq)
  local out = fillRun({ { bag = 0, slot = 1, id = 785, count = 5 }, { bag = 0, slot = 2, id = 785, count = 20 } },
    { free = 0 })
  assertStopped(assert_eq, out, "You need a free bag slot to split a stack. Nothing was attached.")
  assert_eq(#out.api.splits, 0, "nothing is split")
end
function tests.an_item_left_on_the_cursor_is_not_filled(_, assert_eq)
  local out
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod, db, pre = loadRequests(), newDB(), {}
    ask(mod.Requests, db)
    local api = fakeApi({ { bag = 0, slot = 1, id = 785, count = 13 } }, pre)
    local attach = api.attach
    api.attach = function(i) attach(i) api.holdCursor() end
    out = { api = api, pre = pre, res = press(mod.RequestsUI, api, db) }
  end)
  assertStopped(assert_eq, out, "The mail did not match the request, so Mehlo took the items off.")
  assert_eq(out.pre.name, nil, "no name is filled in")
end
function tests.an_error_in_the_first_split_does_not_stick_the_button(_, assert_eq)
  local out, later
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod, db, pre = loadRequests(), newDB(), {}
    ask(mod.Requests, db)
    local api = fakeApi({ { bag = 0, slot = 1, id = 785, count = 20 } }, pre)
    local split = api.split
    api.split = function() error("boom") end
    out = { api = api, res = press(mod.RequestsUI, api, db) }
    assertStopped(assert_eq, out, "Something went wrong. Press Fill this mail again.")
    api.split = split
    later = press(mod.RequestsUI, api, db)
  end)
  assert_eq(later.ok, true, "the next press fills")
end
return tests
