local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_tour")
local CARD = 58
local active
local SLOW = "Press the second key right after the first."

local function path()
  return vim.fn.stdpath("state") .. "/straps-eyecandy.json"
end

function M.completed()
  if vim.fn.filereadable(path()) == 0 then return false end
  local ok, value = pcall(vim.json.decode, table.concat(vim.fn.readfile(path()), "\n"))
  return ok and type(value) == "table" and value.tour == true
end

local function record()
  local ok, err = pcall(function()
    vim.fn.mkdir(vim.fn.stdpath("state"), "p")
    vim.fn.writefile({ vim.json.encode({ tour = true }) }, path())
  end)
  if not ok then vim.notify("straps: could not save that you took the tour: " .. tostring(err), vim.log.levels.WARN) end
end

local steps = {
  { "Start typing", "COMMANDS · Keys tell Vim what to do.", "Practice here. Nothing goes to Cinch.", "→ Press i to start typing." },
  { "Write a message", "TYPING · Type a question about your tests.", "Enter adds a new line. Esc keeps your draft.", "→ Press Esc to return to commands." },
  { "Send a message", "COMMANDS · Press i to resume typing.", "Ctrl-S sends in either mode.", "→ Press Enter to send your practice message." },
  { "Find shortcuts", "Cinch replied below your message.", "In a chat, the menu lists actions and their keys.", "→ Press F2 to open the practice menu." },
  { "Jump between messages", "The cursor marks your message. Find the reply.", "]] goes forward and [[ goes back.", "→ Press ] twice." },
  { "Review a request", "NEEDS YOU · Cinch wants permission to run a command.", "Review the command before you decide.", "→ Press g, then y to see the request." },
  { "Answer a request", "Cinch wants to run: make test", "Practice only. Neither choice runs the command.", "→ Press y to allow or n to decline." },
}

local function finish(tab)
  if tab.done then return end
  tab.done = true
  if active == tab then active = nil end
  pcall(api.nvim_del_augroup_by_id, tab.group)
  if api.nvim_win_is_valid(tab.card) then pcall(api.nvim_win_close, tab.card, true) end
  if api.nvim_win_is_valid(tab.win) and api.nvim_win_get_buf(tab.win) == tab.buf then
    if #api.nvim_list_tabpages() > 1 then
      pcall(api.nvim_win_close, tab.win, true)
    else
      api.nvim_win_call(tab.win, function() vim.cmd("enew!") end)
    end
  end
  if api.nvim_buf_is_valid(tab.buf) then pcall(api.nvim_buf_delete, tab.buf, { force = true }) end
end

local function show(tab)
  if not api.nvim_win_is_valid(tab.card) or not api.nvim_buf_is_valid(tab.card_buf) then
    return vim.schedule(function() finish(tab) end)
  end
  local lines, title
  if tab.step > #steps then
    title = "You did it"
    local account = require("straps_eyecandy.account")
    lines = { tab.decision .. " Nothing ran.", "In a chat, press g then ? for the list of keys.", "",
      account.needs_sign_in(account.status()) and "→ Press s to sign in, or q to leave."
        or "→ Press b to start a new chat, or q to leave." }
  elseif tab.menu then
    title = "Practice menu · chat shortcuts"
    lines = { "Next message       ]]", "Previous message   [[", "Every key and command   g?", "→ Press Esc to close the menu." }
  elseif tab.typing and tab.step == 3 then
    title = "3 of 7 · Send a message"
    lines = { "TYPING · Enter adds a new line.", "Esc returns to commands.", "", "→ Hold Ctrl and press S to send." }
  else
    local step = steps[tab.step]
    title = ("%d of %d · %s"):format(tab.step, #steps, step[1])
    lines = { step[2], step[3], tab.slow and SLOW or "", step[4] }
  end
  for i, text in ipairs(lines) do lines[i] = " " .. text end
  vim.bo[tab.card_buf].modifiable = true
  api.nvim_buf_set_lines(tab.card_buf, 0, -1, false, lines)
  vim.bo[tab.card_buf].modifiable = false
  api.nvim_buf_clear_namespace(tab.card_buf, ns, 0, -1)
  local last = #lines - 1
  api.nvim_buf_set_extmark(tab.card_buf, ns, last, 0, { end_col = #lines[#lines], hl_group = "StrapsEyecandyKey" })
  api.nvim_win_set_config(tab.card, { title = { { "━⟦ " .. title .. " ⟧", "StrapsEyecandyYou1" } } })
end

local function watch_first_key(tab)
  for step, first in pairs({ [5] = "]", [6] = "g" }) do
    if tab.step == step then
      vim.keymap.set("n", first, function()
        tab.slow = true
        show(tab)
      end, { buffer = tab.buf })
    elseif tab.step == step + 1 then
      vim.keymap.del("n", first, { buffer = tab.buf })
    end
  end
end

local function leave_for(tab, open)
  finish(tab)
  if api.nvim_win_is_valid(tab.origin) then api.nvim_set_current_win(tab.origin) end
  open()
end

local function offer_next(tab)
  for lhs, open in pairs({ b = require("straps_eyecandy.session").new_chat, s = require("straps_eyecandy.account").sign_in }) do
    vim.keymap.set("n", lhs, function() leave_for(tab, open) end, { buffer = tab.buf, nowait = true })
  end
end

local function advance(tab, from)
  if tab.done or tab.step ~= from then return end
  tab.step, tab.slow = from + 1, false
  watch_first_key(tab)
  if tab.step > #steps then
    offer_next(tab)
    record()
  end
  show(tab)
end

function M.step()
  return active and active.step
end

function M.open()
  vim.cmd.stopinsert()
  if active and api.nvim_win_is_valid(active.win) then
    api.nvim_set_current_win(active.win)
    return
  end
  local origin = api.nvim_get_current_win()
  vim.cmd("tabnew")
  local tab = { step = 1, origin = origin, win = api.nvim_get_current_win(), buf = api.nvim_create_buf(false, true) }
  local empty = api.nvim_get_current_buf()
  api.nvim_win_set_buf(tab.win, tab.buf)
  if api.nvim_buf_is_valid(empty) and api.nvim_buf_get_name(empty) == "" and empty ~= tab.buf then
    pcall(api.nvim_buf_delete, empty, {})
  end
  vim.bo[tab.buf].bufhidden = "wipe"
  vim.bo[tab.buf].filetype = "strapstour"
  local lines = {}
  for _ = 1, 8 do lines[#lines + 1] = "" end
  vim.list_extend(lines, { "Practice here. Press Esc, then q, to leave.", ("━"):rep(CARD), "" })
  api.nvim_buf_set_lines(tab.buf, 0, -1, false, lines)
  for name, value in pairs({ number = false, relativenumber = false, signcolumn = "no", fillchars = "eob: ", statusline = " practice " }) do
    vim.wo[tab.win][0][name] = value
  end
  tab.draft = #lines
  api.nvim_win_set_cursor(tab.win, { tab.draft, 0 })
  tab.card_buf = api.nvim_create_buf(false, true)
  vim.bo[tab.card_buf].bufhidden = "wipe"
  tab.card = api.nvim_open_win(tab.card_buf, false, {
    relative = "win", win = tab.win, row = 0, col = 0, width = math.min(CARD, vim.o.columns - 2), height = 4,
    style = "minimal", border = { "┏", "━", "┓", "┃", "┛", "━", "┗", "┃" }, focusable = false, title = "",
  })
  tab.group = api.nvim_create_augroup("StrapsEyecandyTour" .. tab.buf, { clear = true })
  active = tab
  local function on(event, fn)
    api.nvim_create_autocmd(event, { group = tab.group, buffer = tab.buf, callback = fn })
  end
  on("InsertEnter", function()
    tab.typing = true
    if tab.step == 3 then show(tab) else advance(tab, 1) end
  end)
  on("InsertLeave", function()
    tab.typing = false
    if tab.step == 3 then show(tab) else advance(tab, 2) end
  end)
  on("BufWinLeave", function() vim.schedule(function() finish(tab) end) end)
  api.nvim_create_autocmd("WinClosed", { group = tab.group, pattern = tostring(tab.win), callback = function()
    vim.schedule(function() if not tab.done then finish(tab) end end)
  end })
  local function map(modes, lhs, fn)
    vim.keymap.set(modes, lhs, fn, { buffer = tab.buf, nowait = true })
  end
  vim.keymap.set("i", "<BS>", function()
    local pos = api.nvim_win_get_cursor(tab.win)
    if pos[1] == tab.draft and pos[2] == 0 then return "" end
    return "<BS>"
  end, { buffer = tab.buf, expr = true })
  local function send()
    if tab.step ~= 3 then return end
    vim.cmd.stopinsert()
    api.nvim_buf_set_lines(tab.buf, tab.draft - 1, tab.draft - 1, false, { "⟦ you ⟧" })
    tab.reply = api.nvim_buf_line_count(tab.buf) + 1
    api.nvim_buf_set_lines(tab.buf, -1, -1, false, { "⟦ Cinch ⟧", "May I run the tests?" })
    api.nvim_win_set_cursor(tab.win, { tab.draft, 0 })
    vim.bo[tab.buf].modifiable = false
    advance(tab, 3)
  end
  map({ "n", "i" }, "<C-s>", send)
  map("n", "<CR>", send)
  local function close_menu()
    tab.menu = false
    advance(tab, 4)
  end
  map({ "n", "i" }, "<F2>", function()
    if tab.menu then return close_menu() end
    if tab.step ~= 4 then return end
    tab.menu = true
    show(tab)
  end)
  map("n", "<Esc>", function()
    if tab.menu then close_menu() end
  end)
  map("n", "]]", function()
    if tab.step ~= 5 then return end
    api.nvim_win_set_cursor(tab.win, { tab.reply, 0 })
    advance(tab, 5)
  end)
  map("n", "gy", function() advance(tab, 6) end)
  local function decide(answer)
    tab.decision = answer
    advance(tab, 7)
  end
  map("n", "y", function() decide("You approved the request.") end)
  map("n", "n", function() decide("You declined the request.") end)
  map("n", "q", function()
    if tab.menu then return close_menu() end
    finish(tab)
  end)
  show(tab)
end

return M
