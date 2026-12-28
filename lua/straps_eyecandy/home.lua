local highlights = require("straps_eyecandy.highlights")
local session = require("straps_eyecandy.session")
local config = require("straps_eyecandy.config")
local buckle = require("straps_eyecandy.buckle")
local rack = require("straps_eyecandy.rack")
local account = require("straps_eyecandy.account")
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_home")
local NAME = "straps://home"
local piped = false
local chosen = {}
local shown = {}
local pressed = {}

local logo = {
  "███████╗████████╗██████╗  █████╗ ██████╗ ███████╗",
  "██╔════╝╚══██╔══╝██╔══██╗██╔══██╗██╔══██╗██╔════╝",
  "███████╗   ██║   ██████╔╝███████║██████╔╝███████╗",
  "╚════██║   ██║   ██╔══██╗██╔══██║██╔═══╝ ╚════██║",
  "███████║   ██║   ██║  ██║██║  ██║██║     ███████║",
  "╚══════╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝     ╚══════╝",
}
local BODY = 49
local TITLE, TIME = 22, 10
local RECENT = 5
local LOGO_ROWS, LETTER_ROWS = 36, 26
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

local actions, registered, revision = {}, {}, 0
local announced = false

local function ready()
  if announced then return end
  announced = true
  api.nvim_exec_autocmds("User", { pattern = "StrapsHomeReady", modeline = false })
end

local function single_line(value)
  return type(value) == "string" and not value:find("%c")
end

function M.register(spec)
  assert(type(spec) == "table", "straps-eyecandy: expected a Home action")
  local key, text, run, detail = spec.key, spec.text, spec.run, spec.detail
  assert(type(key) == "string" and key:match("^[a-zA-Z]$"), "straps-eyecandy: expected one letter")
  assert(not key:match("[inrstq]") and not registered[key], "straps-eyecandy: Home key in use: " .. key)
  assert(single_line(text) and text:find("%S"), "straps-eyecandy: expected a single-line Home label")
  assert(type(run) == "function", "straps-eyecandy: expected a Home callback")
  assert(detail == nil or single_line(detail) or type(detail) == "function", "straps-eyecandy: invalid Home detail")
  local item = { key = key, text = text, detail = detail or "" }
  item.run = function() if registered[key] == item then run() end end
  registered[key] = item
  actions[#actions + 1] = item
  revision = revision + 1
  M.refresh()
  return function()
    if registered[key] ~= item then return end
    registered[key] = nil
    for i, entry in ipairs(actions) do
      if entry == item then table.remove(actions, i) break end
    end
    revision = revision + 1
    M.refresh()
  end
end

local function progress()
  local details = {}
  for _, item in ipairs(actions) do
    local value = item.detail
    if type(value) == "function" then
      local ok, result = pcall(value)
      value = ok and single_line(result) and result or ""
    end
    details[item.key] = value
  end
  return { account = account.status(), toured = tour_done(), revision = revision, details = details }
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

local function subagent(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and vim.b[buf].straps_parent then return true end
  local file = io.open(path, "r")
  if not file then return false end
  local child = false
  local marker = require("straps.state").match_marker
  for line in file:lines() do
    local kind = marker(line)
    if kind and kind ~= "system" then break end
    if line == "# You are a subagent" or vim.startswith(line, "The source session is your parent: it created this fork") then
      child = true
    elseif vim.startswith(line, "The user forked this session by hand with :StrapsFork") then
      child = false
    end
  end
  file:close()
  return child
end

local function recent_chats()
  local state = require("straps.state")
  local chats, seen = {}, {}
  local limit = RECENT
  while #chats < RECENT do
    local batch = state.list_sessions({ limit = limit, exclude = seen })
    for _, item in ipairs(batch) do
      seen[item.path] = true
      if not subagent(item.path) then chats[#chats + 1] = item end
      if #chats == RECENT then return chats end
    end
    if #batch < limit then break end
    limit = limit * 2
  end
  return chats
end

local function sessions()
  local out = {}
  local ok, ui = pcall(require, "straps.ui")
  if not ok then return out end
  for _, item in ipairs(recent_chats()) do
    local title = vim.trim(ui.display_text(item.summary or item.name))
    title = vim.trim(require("straps_eyecandy.timeline").fit(title, TITLE))
    out[#out + 1] = { path = item.path, title = title, strap = rack.strap(item.path), when = ui._relative_time and ui._relative_time(item.mtime) or "" }
  end
  return out
end

local function draw(buf, recent, snapshot)
  local win = vim.fn.bufwinid(buf)
  if win == -1 then win = vim.fn.win_findbuf(buf)[1] end
  if not win then return end
  local before, now = shown[buf], snapshot or progress()
  shown[buf] = now
  local urgent = account.needs_sign_in(now.account)
  local was_urgent = before and account.needs_sign_in(before.account)
  local views = {}
  for _, shown_in in ipairs(vim.fn.win_findbuf(buf)) do
    local cursor = api.nvim_win_get_cursor(shown_in)
    local key = urgent and "s" or "n"
    if chosen[buf] then
      local row = chosen[buf](cursor[1])
      key = row and row.key
      if row and row.item and registered[key] ~= row.item then key = "n" end
    end
    if key == "s" and was_urgent and not urgent then key = "n" end
    if key == "n" and urgent and not was_urgent then key = "s" end
    views[shown_in] = { key = key, cursor = cursor }
  end
  local pad = (" "):rep(math.max(0, math.floor((api.nvim_win_get_width(win) - BODY) / 2)))
  local lines, marks, rows = {}, {}, {}
  local function line(text) lines[#lines + 1] = text == "" and "" or pad .. text end
  local function rainbow(text)
    line(text)
    for _, band in ipairs(bands(text, #pad)) do marks[#marks + 1] = { #lines - 1, unpack(band) } end
  end
  local function action(key, text, detail, run, item)
    local left = ("   %s   %s"):format(key, text)
    local gap = math.max(1, BODY - vim.fn.strdisplaywidth(left) - vim.fn.strdisplaywidth(detail))
    line(left .. (" "):rep(gap) .. detail)
    marks[#marks + 1] = { #lines - 1, #pad + 3, #pad + 3 + #key, "StrapsEyecandyKey" }
    if detail ~= "" then marks[#marks + 1] = { #lines - 1, #lines[#lines] - #detail, #lines[#lines], "StrapsEyecandyMuted" } end
    rows[#lines] = { key = key, run = run, item = item }
  end
  local function heading(text)
    line(text)
    marks[#marks + 1] = { #lines - 1, #pad, #pad + #text, "StrapsEyecandyMenuTalk" }
  end

  local logo_at, strap_at
  local function start_chat()
    local at = strap_at and vim.fn.screenpos(0, strap_at, #pad + 1)
    if not session.new_chat() then return end
    if at and config.values.animate then require("straps_eyecandy.fasten").play(at.row, at.col, bands) end
  end

  line("")
  if api.nvim_win_get_height(win) >= LOGO_ROWS and vim.o.termguicolors then
    logo_at = #lines
    for _ = 1, buckle.HEIGHT do line("") end
    rainbow(("━"):rep(18) .. "⟦  straps   ⟧" .. ("━"):rep(18))
  elseif api.nvim_win_get_height(win) >= LETTER_ROWS then
    for _, text in ipairs(logo) do rainbow(text) end
    rainbow(("━"):rep(22) .. "⟦═══⟧" .. ("━"):rep(22))
  else
    rainbow(("━"):rep(18) .. "⟦  straps   ⟧" .. ("━"):rep(18))
  end
  strap_at = #lines
  line("")
  heading("What would you like to do?")
  local function sign_in_row() action("s", "Sign in", account.detail(now.account), account.sign_in) end
  if urgent then sign_in_row() end
  action("n", "Start a new chat", "", start_chat)
  local latest = recent and recent[1]
  if latest then
    action("r", "Go back to your last chat", "", function() session.resume(latest.path) end)
  end
  action("t", "Take the tour", now.toured and "done" or urgent and "works without signing in" or "start here",
    function() vim.cmd("StrapsTour") end)
  if not urgent then sign_in_row() end
  for _, item in ipairs(actions) do action(item.key, item.text, now.details[item.key] or "", item.run, item) end
  action("q", "Quit Neovim", "", session.quit)
  if not recent then
    line("")
    line("   looking for your chats…")
  elseif latest then
    line("")
    heading("Recent chats")
    for i, item in ipairs(recent) do
      local strap = ""
      for _, chunk in ipairs(item.strap) do strap = strap .. chunk[1] end
      local time = (" "):rep(TIME - vim.fn.strdisplaywidth(item.when)) .. item.when
      local detail = strap .. (" "):rep(rack.MAX - #item.strap + 1) .. time
      action(tostring(i), item.title, detail, function() session.resume(item.path) end)
      local byte = #lines[#lines] - #detail
      marks[#marks][2] = byte + #strap
      for _, chunk in ipairs(item.strap) do
        marks[#marks + 1] = { #lines - 1, byte, byte + #chunk[1], chunk[2] }
        byte = byte + #chunk[1]
      end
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
  strap_at = strap_at + above
  logo_at = logo_at and logo_at + above

  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  vim.b[buf].straps_eyecandy_drawn = vim.b[buf].changedtick
  if logo_at then buckle.place(buf, logo_at, pad) else buckle.stop() end
  for lhs in pairs(vim.b[buf].straps_eyecandy_keys or {}) do pcall(vim.keymap.del, "n", lhs, { buffer = buf }) end
  local used = {}
  for _, row in pairs(rows) do
    vim.keymap.set("n", row.key, row.run, { buffer = buf, nowait = true })
    used[row.key] = true
  end
  vim.b[buf].straps_eyecandy_keys = used
  chosen[buf] = function(lnum) return rows[lnum] end
  vim.keymap.set("n", "<CR>", function()
    local row = rows[api.nvim_win_get_cursor(0)[1]]
    if row then row.run() end
  end, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    local inside = vim.list_contains(vim.fn.win_findbuf(buf), pos.winid) and pos.column > #pad
    local row = rows[pos.line]
    pressed[buf] = inside and row and { win = pos.winid, line = pos.line, key = row.key, item = row.item } or nil
    return "<LeftMouse>"
  end, { buffer = buf, nowait = true, expr = true })
  vim.keymap.set("n", "<LeftRelease>", function()
    local pos = vim.fn.getmousepos()
    local press = pressed[buf]
    local same = press and pos.winid == press.win and pos.line == press.line
    local row = same and rows[pos.line]
    pressed[buf] = nil
    if not row or row.key ~= press.key or row.item ~= press.item then return end
    row.run()
    local opened = api.nvim_get_current_buf()
    if row.item or opened == buf then return end
    local extra = { "<2-LeftMouse>", "<3-LeftMouse>", "<LeftMouse>" }
    local kept = {}
    vim.b[opened].straps_eyecandy_opening = true
    for _, mode in ipairs({ "n", "i" }) do
      for _, lhs in ipairs(extra) do
        local before = vim.fn.maparg(lhs, mode, false, true)
        kept[#kept + 1] = { mode = mode, lhs = lhs, before = before.buffer == 1 and before or nil }
        pcall(vim.keymap.set, mode, lhs, "<Nop>", { buffer = opened })
      end
    end
    vim.defer_fn(function()
      if not api.nvim_buf_is_valid(opened) then return end
      for _, key in ipairs(kept) do
        pcall(vim.keymap.del, key.mode, key.lhs, { buffer = opened })
        if key.before then api.nvim_buf_call(opened, function() vim.fn.mapset(key.mode, false, key.before) end) end
      end
      vim.b[opened].straps_eyecandy_opening = nil
      local critter = package.loaded["straps_eyecandy.critter"]
      if critter then critter.map_clicks(opened) end
    end, 500)
  end, { buffer = buf, nowait = true })
  vim.keymap.set("n", "i", start_chat, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<F2>", function() require("straps_eyecandy.menu").open() end, { buffer = buf, nowait = true })
  local at = {}
  for lnum, row in pairs(rows) do at[row.key] = lnum end
  for shown_in, view in pairs(views) do
    local lnum = view.key and at[view.key]
    api.nvim_win_set_cursor(shown_in, lnum and { lnum, #pad + 3 } or { math.min(view.cursor[1], #lines), view.cursor[2] })
  end
end

function M.refresh() end

function M.open()
  ready()
  vim.cmd.stopinsert()
  for _, other in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_get_name(other) == NAME then
      local open_in = vim.fn.win_findbuf(other)[1]
      if open_in then
        api.nvim_set_current_win(open_in)
        M.refresh()
        if M.recolor and vim.b[other].straps_eyecandy_drawn ~= vim.b[other].changedtick then M.recolor() end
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
  buckle.forget()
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
  local function recolor()
    vim.schedule(function()
      buckle.forget()
      if api.nvim_buf_is_valid(buf) then draw(buf, recent) end
    end)
  end
  M.recolor = recolor
  M.refresh = function()
    vim.schedule(function()
      if not api.nvim_buf_is_valid(buf) then return end
      local now = progress()
      if not vim.deep_equal(shown[buf], now) then draw(buf, recent, now) end
    end)
  end
  api.nvim_create_autocmd({ "WinEnter", "CursorHold" }, { group = group, buffer = buf, callback = function() M.refresh() end })
  api.nvim_create_autocmd("FocusGained", { group = group, callback = function() M.refresh() end })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = recolor })
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = { "termguicolors", "background" }, callback = recolor })
  api.nvim_create_autocmd("BufWipeout", { group = group, buffer = buf, callback = function()
    chosen[buf], shown[buf], pressed[buf] = nil, nil, nil
    if M.recolor == recolor then M.recolor = nil end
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
  ready()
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
