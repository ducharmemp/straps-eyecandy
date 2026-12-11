local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_tour")
local CARD = 58
local active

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
  { "Start typing", "Neovim has two modes. In one, keys are commands.", "In the other, keys type letters.", "→ Press i to start typing." },
  { "Stop typing", "Now keys type letters. Try a word.", "When you finish, go back to commands.", "→ Press Esc to stop typing." },
  { "Send a message", "In a real chat, this sends your words to Cinch.", "Here, nothing is sent.", "→ Press Ctrl-S." },
  { "Open the menu", "Forgot a key? The menu lists everything.", "In a real chat, you can click it too.", "→ Press F2." },
  { "Jump between messages", "Long chats are easy to move through.", "]] goes forward and [[ goes back.", "→ Press Esc, then ] twice." },
  { "See a request", "Cinch asks before it changes things.",
    "  ⟦ NEEDS YOU ⟧ shows at the bottom. You can click it.", "→ Press Esc, then g, then y." },
  { "Answer a request", "Cinch wants to run:  make test", "y means yes. n means no.", "→ Press y or n. This one is only practice." },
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
    lines = { "You know everything you need to start.", "", "Press q to leave. Press F2 any time for the menu." }
  else
    local step = steps[tab.step]
    title = ("%d of %d · %s"):format(tab.step, #steps, step[1])
    lines = { step[2], step[3], "", step[4] }
  end
  for i, text in ipairs(lines) do lines[i] = " " .. text end
  vim.bo[tab.card_buf].modifiable = true
  api.nvim_buf_set_lines(tab.card_buf, 0, -1, false, lines)
  vim.bo[tab.card_buf].modifiable = false
  api.nvim_buf_clear_namespace(tab.card_buf, ns, 0, -1)
  local last = #lines - 1
  if tab.step <= #steps then
    api.nvim_buf_set_extmark(tab.card_buf, ns, last, 0, { end_col = #lines[#lines], hl_group = "StrapsEyecandyKey" })
  end
  api.nvim_win_set_config(tab.card, { title = { { "━⟦ " .. title .. " ⟧", "StrapsEyecandyYou1" } } })
end

local function advance(tab, from)
  if tab.done or tab.step ~= from then return end
  tab.step = from + 1
  if tab.step > #steps then record() end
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
  vim.cmd("tabnew")
  local tab = { step = 1, win = api.nvim_get_current_win(), buf = api.nvim_create_buf(false, true) }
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
  api.nvim_win_set_cursor(tab.win, { #lines, 0 })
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
  on("InsertEnter", function() advance(tab, 1) end)
  on("InsertLeave", function() advance(tab, 2) end)
  on("BufWinLeave", function() vim.schedule(function() finish(tab) end) end)
  api.nvim_create_autocmd("WinClosed", { group = tab.group, pattern = tostring(tab.win), callback = function()
    vim.schedule(function() if not tab.done then finish(tab) end end)
  end })
  local function map(modes, lhs, fn)
    vim.keymap.set(modes, lhs, fn, { buffer = tab.buf, nowait = true })
  end
  map({ "n", "i" }, "<C-s>", function()
    vim.cmd.stopinsert()
    advance(tab, 3)
  end)
  map({ "n", "i" }, "<F2>", function()
    vim.cmd.stopinsert()
    advance(tab, 4)
  end)
  map("n", "]]", function() advance(tab, 5) end)
  map("n", "gy", function() advance(tab, 6) end)
  map("n", "y", function() advance(tab, 7) end)
  map("n", "n", function() advance(tab, 7) end)
  map("n", "q", function() finish(tab) end)
  show(tab)
end

return M
