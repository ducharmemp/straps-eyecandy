local config = require("straps_eyecandy.config")
local session = require("straps_eyecandy.session")
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_menu")
local WIDTH = 46

local function command(name)
  return function() vim.cmd(name) end
end

local function press(lhs)
  return function() api.nvim_feedkeys(lhs, "m", false) end
end

function M.sections(buf)
  local here = session.is(buf)
  local running = here and session.running(buf)
  local talk, look, change = {}, {}, {}
  if here then
    if session.needs_permission(buf) then
      talk[#talk + 1] = { "r", "Review Cinch's request", "gy", command("StrapsPermission") }
    end
    talk[#talk + 1] = { "w", "Write a message", "i", function() session.to_draft(buf) end }
    talk[#talk + 1] = { "s", running and "Send my note" or "Send my message", "Enter", command("StrapsSend") }
    if running then
      talk[#talk + 1] = { "x", "Stop Cinch", ":StrapsStop", command("StrapsStop") }
    else
      talk[#talk + 1] = { "c", "Let Cinch keep going", ":StrapsContinue", command("StrapsContinue") }
    end
    look[#look + 1] = { "n", "Next message", "]]", press("]]") }
    look[#look + 1] = { "p", "Previous message", "[[", press("[[") }
    look[#look + 1] = { "o", "List every message", "gO", function()
      require("straps.ui").outline(buf)
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local list = api.nvim_win_get_buf(win)
        if vim.bo[list].filetype == "qf" then
          api.nvim_set_current_win(win)
          vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = list, nowait = true })
        end
      end
    end }
    local editing = vim.b[buf].straps_eyecandy_edit_history
    if config.values.keys then
      change[#change + 1] = { "e", editing and "Stop editing old messages" or "Edit an old message", "",
        function() require("straps_eyecandy.keys").toggle_history(buf) end }
    end
  end
  talk[#talk + 1] = { "b", "Start a new chat", ":Straps", session.new_chat }
  if here and config.values.tree then
    look[#look + 1] = { "v", "Watch agents work", ":StrapsTree", command("StrapsTree") }
  end
  look[#look + 1] = { "d", "List every agent", ":StrapsAgents", command("StrapsAgents") }
  look[#look + 1] = { "a", "Open another chat", ":StrapsResume!", command("StrapsResume!") }
  look[#look + 1] = { "h", "Home", ":StrapsHome", command("StrapsHome") }
  change[#change + 1] = { "m", "Pick a model", ":StrapsModel", command("StrapsModel") }
  local pinned = here and vim.b[buf].straps_provider
  change[#change + 1] = { "l", "Sign in", pinned and ":StrapsLogin" or "",
    pinned and command("StrapsLogin") or require("straps_eyecandy.account").sign_in }
  local learn = { { "t", "Take the tour", ":StrapsTour", command("StrapsTour") } }
  look[#look + 1] = { "z", "Quit Neovim", ":qall", session.quit }
  if here then learn[#learn + 1] = { "g", "Every key and command", "g?", press("g?") } end
  local sections = {
    { "Talk", "StrapsEyecandyMenuTalk", talk }, { "Look around", "StrapsEyecandyMenuLook", look },
    { "Change", "StrapsEyecandyMenuChange", change },
  }
  table.insert(sections, here and 2 or 4, { "Learn", "StrapsEyecandyMenuLearn", learn })
  return sections
end

function M.open()
  if vim.fn.getcmdwintype() ~= "" then
    vim.notify("straps: close the command-line window first", vim.log.levels.WARN)
    return
  end
  local origin = api.nvim_get_current_win()
  local lines, marks, rows, order = {}, {}, {}, {}
  for _, section in ipairs(M.sections(api.nvim_get_current_buf())) do
    lines[#lines + 1] = " " .. section[1]
    marks[#marks + 1] = { #lines - 1, 0, #lines[#lines], section[2] }
    for _, row in ipairs(section[3]) do
      local left = ("   %s  %s"):format(row[1], row[2])
      local room = WIDTH - vim.fn.strdisplaywidth(left) - vim.fn.strdisplaywidth(row[3]) - 1
      local line = left .. (" "):rep(math.max(1, room)) .. row[3]
      lines[#lines + 1] = line
      marks[#marks + 1] = { #lines - 1, 3, 4, "StrapsEyecandyKey" }
      marks[#marks + 1] = { #lines - 1, #line - #row[3], #line, "StrapsEyecandyMuted" }
      rows[#lines] = row
      order[#order + 1] = #lines
    end
  end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  local width = math.max(1, math.min(WIDTH, vim.o.columns - 4))
  local height = math.max(1, math.min(#lines, vim.o.lines - 5))
  local win = api.nvim_open_win(buf, true, {
    relative = "editor", width = width, height = height, style = "minimal", zindex = 220,
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2) - 1),
    border = { "┏", "━", "┓", "┃", "┛", "━", "┗", "┃" },
    title = { { "━⟦ straps ⟧", "StrapsEyecandyYou1" } },
    footer = height < #lines and " more below · arrows, letter or click " or " arrows, letter or click · q closes ", footer_pos = "right",
  })
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false
  vim.wo[win].winfixbuf = true
  api.nvim_win_set_cursor(win, { order[1], 0 })
  local function close()
    if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
  end
  local function choose(row)
    if not row then return end
    close()
    if api.nvim_win_is_valid(origin) then api.nvim_set_current_win(origin) end
    local ok, err = pcall(row[4])
    if not ok then vim.notify("straps: " .. tostring(err), vim.log.levels.ERROR) end
  end
  local function map(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true })
  end
  local function step(delta)
    local line, at = api.nvim_win_get_cursor(win)[1], 1
    for i, lnum in ipairs(order) do
      if lnum <= line then at = i end
    end
    api.nvim_win_set_cursor(win, { order[(at - 1 + delta) % #order + 1], 0 })
  end
  for _, row in pairs(rows) do map(row[1], function() choose(row) end) end
  for _, lhs in ipairs({ "j", "<Down>" }) do map(lhs, function() step(1) end) end
  for _, lhs in ipairs({ "k", "<Up>" }) do map(lhs, function() step(-1) end) end
  for _, lhs in ipairs({ "q", "<Esc>", "<F2>" }) do map(lhs, close) end
  map("<CR>", function() choose(rows[api.nvim_win_get_cursor(win)[1]]) end)
  local pressed
  map("<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    pressed = { inside = pos.winid == win, line = pos.line }
  end)
  map("<LeftRelease>", function()
    if not pressed then return end
    local pos = vim.fn.getmousepos()
    if not pressed.inside then return close() end
    if pos.winid == win and pos.line == pressed.line then choose(rows[pos.line]) end
    pressed = nil
  end)
  api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = function() vim.schedule(close) end })
  return win
end

return M
