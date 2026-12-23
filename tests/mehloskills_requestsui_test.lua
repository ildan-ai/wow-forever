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
-- A fake mail api with a cursor, attachment slots and a split log.
local function fakeApi(slots, pre)
  local cursor, attached = nil, {}
  local api = { attached = attached, splits = {} }
  for name, read in pairs({ nameText = "name", subjectText = "subject", bodyText = "body" }) do
    api[name] = function() return pre[read] or "" end
  end
  api.setName, api.setSubject = function(s) pre.name = s end, function(s) pre.subject = s end
  api.hasItem, api.cursorHasItem = function(i) return attached[i] ~= nil end,
    function() return cursor ~= nil end
  api.money, api.cod, api.slots = function() return pre.money or 0 end,
    function() return 0 end, function() return slots end
  api.clearCursor, api.pickup = function() cursor = nil end, function() cursor = { picked = true } end
  api.split = function(b, s, n) cursor = { bag = b, slot = s, n = n }
    api.splits[#api.splits + 1] = n end
  api.attach, api.maxAttach = function(i) attached[i] = cursor; cursor = nil end, 12
  return api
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
  local ok, msg, pre, splits
  withGlobals({ CreateFrame = false, hooksecurefunc = false }, function()
    local mod, db = loadRequests(), newDB()
    ask(mod.Requests, db)
    pre = {}
    local api = fakeApi({ { bag = 0, slot = 1, id = 785, count = 20 } }, pre)
    ok, msg = mod.RequestsUI.Fill(api, db, nil, OM, OW)
    splits = api.splits
  end)
  assert_eq(ok == true and msg == "Filled. Check it, then press Send."
    and pre.name == "Mehl Ow" and pre.subject == "Items you asked for", true,
    "the fill succeeds and names the asker")
  assert_eq(#splits == 1 and splits[1] == 13, true, "exactly one split with n=13")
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
return tests
