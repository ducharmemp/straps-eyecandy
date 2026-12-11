local highlights = require("straps_eyecandy.highlights")
local session = require("straps_eyecandy.session")
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_home")
local NAME = "straps://home"
local piped = false
local chosen = {}

local logo = {
  "███████╗████████╗██████╗  █████╗ ██████╗ ███████╗",
  "██╔════╝╚══██╔══╝██╔══██╗██╔══██╗██╔══██╗██╔════╝",
  "███████╗   ██║   ██████╔╝███████║██████╔╝███████╗",
  "╚════██║   ██║   ██╔══██╗██╔══██║██╔═══╝ ╚════██║",
  "███████║   ██║   ██║  ██║██║  ██║██║     ███████║",
  "╚══════╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝     ╚══════╝",
}
local BODY = 49
local tips = {
  "Press F2 to see everything you can do.",
  "Changed your mind? You can stop Cinch any time.",
  "You can send Cinch a note while it works.",
  "Cinch asks before it changes your files.",
  "The mouse works. Try clicking a button.",
}
local band_kinds = { "You", "Cinch", "Notice" }

local function tour_done()
  return require("straps_eyecandy.tour").completed()
end

local function bands(text, from)
  local count = vim.fn.strchars(text)
  local out = {}
  local byte = from
  for i = 0, count - 1 do
    local char = vim.fn.strcharpart(text, i, 1)
    local at = i * #band_kinds * highlights.STEPS / math.max(1, count)
    local kind = band_kinds[math.floor(at / highlights.STEPS) + 1]
    local group = highlights.gradient(kind, math.floor(at) % highlights.STEPS + 1)
    local last = out[#out]
    if last and last[3] == group then last[2] = byte + #char else out[#out + 1] = { byte, byte + #char, group } end
    byte = byte + #char
  end
  return out
end

local function sessions()
  local out = {}
  local ok, ui = pcall(require, "straps.ui")
  if not ok then return out end
  for _, item in ipairs(require("straps.state").list_sessions()) do
    if #out == 5 then break end
    local title = vim.trim(ui.display_text(item.summary or item.name))
    if vim.fn.strdisplaywidth(title) > 34 then title = vim.fn.strcharpart(title, 0, 33) .. "…" end
    out[#out + 1] = { path = item.path, title = title, when = ui._relative_time and ui._relative_time(item.mtime) or "" }
  end
  return out
end

local function draw(buf, recent)
  local win = vim.fn.bufwinid(buf)
  if win == -1 then return end
  local selected = chosen[buf] and chosen[buf](api.nvim_win_get_cursor(win)[1]) or "n"
  local pad = (" "):rep(math.max(0, math.floor((api.nvim_win_get_width(win) - BODY) / 2)))
  local lines, marks, rows = {}, {}, {}
  local function line(text) lines[#lines + 1] = text == "" and "" or pad .. text end
  local function rainbow(text)
    line(text)
    for _, band in ipairs(bands(text, #pad)) do marks[#marks + 1] = { #lines - 1, unpack(band) } end
  end
  local function action(key, text, detail, run)
    local left = ("   %s   %s"):format(key, text)
    local gap = math.max(1, BODY - vim.fn.strdisplaywidth(left) - vim.fn.strdisplaywidth(detail))
    line(left .. (" "):rep(gap) .. detail)
    marks[#marks + 1] = { #lines - 1, #pad + 3, #pad + 3 + #key, "StrapsEyecandyKey" }
    if detail ~= "" then marks[#marks + 1] = { #lines - 1, #lines[#lines] - #detail, #lines[#lines], "StrapsEyecandyMuted" } end
    rows[#lines] = { key = key, run = run }
  end
  local function heading(text)
    line(text)
    marks[#marks + 1] = { #lines - 1, #pad, #pad + #text, "StrapsEyecandyMenuTalk" }
  end

  line("")
  if api.nvim_win_get_height(win) >= 26 then
    for _, text in ipairs(logo) do rainbow(text) end
    rainbow(("━"):rep(22) .. "⟦═══⟧" .. ("━"):rep(22))
  else
    rainbow(("━"):rep(18) .. "⟦  straps   ⟧" .. ("━"):rep(18))
  end
  line("")
  heading("What would you like to do?")
  action("n", "Start a new chat", "", session.new_chat)
  local latest = recent and recent[1]
  if latest then
    action("r", "Go back to your last chat", "", function() session.resume(latest.path) end)
  end
  action("t", "Take the tour", tour_done() and "done" or "start here", function() vim.cmd("StrapsTour") end)
  action("s", "Sign in", "first time only", function() vim.cmd("StrapsLogin") end)
  action("q", "Quit Neovim", "", session.quit)
  if not recent then
    line("")
    line("   looking for your chats…")
  elseif latest then
    line("")
    heading("Recent chats")
    for i, item in ipairs(recent) do
      action(tostring(i), item.title, item.when, function() session.resume(item.path) end)
    end
  end
  line("")
  line("Tip: " .. tips[(tonumber(os.date("%j")) or 1) % #tips + 1])
  marks[#marks + 1] = { #lines - 1, #pad, #lines[#lines], "StrapsEyecandyMuted" }

  local above = math.max(0, math.floor((api.nvim_win_get_height(win) - #lines) / 3))
  for _ = 1, above do table.insert(lines, 1, "") end
  for _, mark in ipairs(marks) do mark[1] = mark[1] + above end
  local placed = {}
  for lnum, row in pairs(rows) do placed[lnum + above] = row end
  rows = placed

  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  for lhs in pairs(vim.b[buf].straps_eyecandy_keys or {}) do pcall(vim.keymap.del, "n", lhs, { buffer = buf }) end
  local used = {}
  for _, row in pairs(rows) do
    vim.keymap.set("n", row.key, row.run, { buffer = buf, nowait = true })
    used[row.key] = true
  end
  vim.b[buf].straps_eyecandy_keys = used
  chosen[buf] = function(lnum) return rows[lnum] and rows[lnum].key end
  vim.keymap.set("n", "<CR>", function()
    local row = rows[api.nvim_win_get_cursor(0)[1]]
    if row then row.run() end
  end, { buffer = buf, nowait = true })
  local pressed
  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    pressed = pos.winid == win and pos.column > #pad and pos.line or nil
    return "<LeftMouse>"
  end, { buffer = buf, nowait = true, expr = true })
  vim.keymap.set("n", "<LeftRelease>", function()
    local pos = vim.fn.getmousepos()
    local row = pos.winid == win and pos.line == pressed and rows[pos.line]
    pressed = nil
    if not row then return end
    row.run()
    local opened = api.nvim_get_current_buf()
    if opened == buf then return end
    local extra = { "<2-LeftMouse>", "<3-LeftMouse>", "<LeftMouse>" }
    for _, lhs in ipairs(extra) do pcall(vim.keymap.set, { "n", "i" }, lhs, "<Nop>", { buffer = opened }) end
    vim.defer_fn(function()
      for _, lhs in ipairs(extra) do pcall(vim.keymap.del, { "n", "i" }, lhs, { buffer = opened }) end
    end, 500)
  end, { buffer = buf, nowait = true })
  vim.keymap.set("n", "i", session.new_chat, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<F2>", function() require("straps_eyecandy.menu").open() end, { buffer = buf, nowait = true })
  for lnum, row in pairs(rows) do
    if row.key == selected then api.nvim_win_set_cursor(win, { lnum, #pad + 3 }) end
  end
end

function M.open()
  vim.cmd.stopinsert()
  for _, other in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_get_name(other) == NAME then
      local shown = vim.fn.win_findbuf(other)[1]
      if shown then
        api.nvim_set_current_win(shown)
        return other
      end
      api.nvim_buf_delete(other, { force = true })
    end
  end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local placed, why = pcall(api.nvim_win_set_buf, 0, buf)
  if not placed then
    pcall(api.nvim_buf_delete, buf, { force = true })
    vim.notify("straps: cannot open the home screen here: " .. tostring(why), vim.log.levels.WARN)
    return
  end
  api.nvim_buf_set_name(buf, NAME)
  vim.bo[buf].filetype = "strapshome"
  local win = api.nvim_get_current_win()
  for name, value in pairs({ number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", wrap = false,
    list = false, cursorline = true, fillchars = "eob: ", statusline = " straps " }) do
    vim.wo[win][0][name] = value
  end
  local recent
  draw(buf, nil)
  vim.schedule(function()
    if not api.nvim_buf_is_valid(buf) then return end
    recent = sessions()
    draw(buf, recent)
  end)
  local group = api.nvim_create_augroup("StrapsEyecandyHome" .. buf, { clear = true })
  api.nvim_create_autocmd({ "VimResized", "WinResized" }, { group = group, callback = function()
    if api.nvim_buf_is_valid(buf) then draw(buf, recent) end
  end })
  api.nvim_create_autocmd("BufWipeout", { group = group, buffer = buf, callback = function()
    chosen[buf] = nil
    vim.schedule(function() pcall(api.nvim_del_augroup_by_id, group) end)
  end })
  return buf
end

function M.wanted()
  if piped or vim.fn.argc() > 0 or #api.nvim_list_uis() == 0 or #api.nvim_list_wins() ~= 1 then return false end
  local buf = api.nvim_get_current_buf()
  return api.nvim_buf_get_name(buf) == "" and vim.bo[buf].buftype == "" and vim.bo[buf].filetype == ""
    and not vim.bo[buf].modified and api.nvim_buf_line_count(buf) == 1
    and api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
end

function M.setup()
  if not require("straps_eyecandy.config").values.home then return end
  local group = api.nvim_create_augroup("StrapsEyecandyStartup", { clear = true })
  local function maybe()
    vim.schedule(function()
      if api.nvim_get_mode().mode == "n" and M.wanted() then M.open() end
    end)
  end
  if vim.v.vim_did_enter == 1 then return maybe() end
  api.nvim_create_autocmd("StdinReadPre", { group = group, callback = function() piped = true end })
  api.nvim_create_autocmd("VimEnter", { group = group, once = true, callback = maybe })
end

return M
