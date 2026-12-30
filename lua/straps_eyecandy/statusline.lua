local config = require("straps_eyecandy.config")
local session = require("straps_eyecandy.session")
local ticker = require("straps_eyecandy.ticker")
local M = {}
local api = vim.api
local EXPRESSION = "%{%v:lua.require'straps_eyecandy.statusline'.render()%}"
local stock = api.nvim_get_option_info2("statusline", {}).default
local updating
local shown, asked = {}, {}
local redrawn

M.SOURCE = "return function(ev, ctx)\n  return require('straps_eyecandy.statusline').progress(ctx.bufnr, ev)\nend"

local actions = {
  { name = "send", run = function() vim.cmd("StrapsSend") end },
  { name = "stop", run = function() vim.cmd("StrapsStop") end },
  { name = "note", run = function() session.to_draft(api.nvim_get_current_buf()) end },
  { name = "review", run = function() vim.cmd("StrapsPermission") end },
  { name = "answer", run = function() session.to_question(api.nvim_get_current_buf()) end },
  { name = "menu", run = function() require("straps_eyecandy.menu").open() end },
}
local action_id = {}
for i, action in ipairs(actions) do action_id[action.name] = i end

function M.click(id, clicks, button)
  if vim.fn.getcmdwintype() ~= "" or clicks > 1 or button ~= "l" or not actions[id] then return end
  local win = vim.fn.getmousepos().winid
  if not api.nvim_win_is_valid(win) or not session.is(api.nvim_win_get_buf(win)) then return end
  vim.cmd.stopinsert()
  vim.schedule(function()
    if not api.nvim_win_is_valid(win) or not session.is(api.nvim_win_get_buf(win)) then return end
    api.nvim_set_current_win(win)
    local ok, err = pcall(actions[id].run)
    if not ok then vim.notify("straps: " .. tostring(err), vim.log.levels.ERROR) end
  end)
end

local function button(name, text, rank)
  return { text = "[" .. text .. "]", group = "StrapsEyecandyButton", click = action_id[name], rank = rank, gap = 1 }
end

local function label(text, group)
  return { text = "⟦ " .. text .. " ⟧", group = "StrapsEyecandy" .. group, rank = 1, gap = 1 }
end

local function sentence(text, rank)
  return { text = text, group = "StrapsEyecandyText", rank = rank or 5, gap = 1 }
end

local function strap_mark()
  local at = math.floor(vim.uv.hrtime() / 120e6) % 10
  return { text = ("━"):rep(at) .. "◆" .. ("━"):rep(9 - at), group = "StrapsEyecandyMark", rank = 7, gap = 1 }
end

local function menu_button()
  return button("menu", require("straps_eyecandy.keys").installed(api.nvim_get_current_buf(), "n", "<F2>") and "Menu F2" or "Menu", 3)
end

local function left_parts(buf, focused)
  local keys = require("straps_eyecandy.keys")
  local mode = focused and api.nvim_get_mode().mode:sub(1, 1) or "n"
  local typing = mode == "i" or mode == "R"
  if session.needs_permission(buf) then
    local parts = { label("NEEDS YOU", "Needs"), button("review", typing and "Review" or "Review gy", 2) }
    if session.running(buf) then parts[#parts + 1] = button("stop", "Stop", 3) end
    vim.list_extend(parts, { menu_button(), sentence("Cinch is asking for permission") })
    return parts
  end
  if session.needs_answer(buf) then
    return { label("NEEDS AN ANSWER", "Needs"), button("answer", "Answer", 2), menu_button(),
      sentence(typing and "click Answer, then press a number" or "press a number to pick") }
  end
  local send_key = keys.installed(buf, typing and "i" or "n", "<C-s>") and " Ctrl-S" or ""
  if session.running(buf) then
    local parts = { label("WORKING", "Working") }
    if config.values.animate then parts[#parts + 1] = strap_mark() end
    parts[#parts + 1] = button("stop", "Stop", 2)
    parts[#parts + 1] = typing and button("send", "Send note" .. send_key, 2) or button("note", "Add a note", 3)
    parts[#parts + 1] = menu_button()
    return parts
  end
  if typing then
    return { label("TYPING", "Typing"), button("send", "Send" .. send_key, 2), menu_button(), sentence("Esc for commands") }
  end
  return { label("COMMANDS", "Commands"), button("send", "Send Enter", 2), menu_button(), sentence("press i to type"),
    sentence("g? for keys", 7) }
end

local function progress_parts(buf)
  local read = require("straps.ui").progress_info
  local info = read and session.running(buf) and read(buf)
  if not info then return {} end
  local text = ("%s %ds"):format(info.phase, info.phase_seconds or info.seconds)
  local parts = { { text = text, group = "StrapsEyecandyText", rank = 4, gap = 1, progress = true } }
  if info.silent and info.silent >= 2 then
    parts[2] = { text = ("silent %ds"):format(info.silent), group = "StrapsEyecandyText", rank = 8, gap = 1 }
  end
  if info.turn and info.max then
    parts[#parts + 1] = { text = ("turn %d/%d"):format(info.turn, info.max), group = "StrapsEyecandyText", rank = 8, gap = 1 }
  end
  return parts
end

local gauges = {}
M.SLIDE_MS, M.SLIDE_FROM = 500, 10

function M.now()
  return vim.uv.hrtime() / 1e6
end

function M.belt(percent)
  local hole = math.max(1, math.min(10, math.floor(percent / 10) + 1))
  return ("∘"):rep(hole - 1) .. "●" .. ("∘"):rep(10 - hole)
end

local function sliding(gauge)
  return gauge.at ~= nil and M.now() - gauge.at < M.SLIDE_MS
end

local function gauge_position(buf, percent)
  local gauge = gauges[buf] or { percent = percent }
  gauges[buf] = gauge
  if percent ~= gauge.percent then
    local fell = gauge.percent - percent >= M.SLIDE_FROM and config.values.animate
    gauge.from, gauge.at = fell and gauge.percent or nil, fell and M.now() or nil
    gauge.percent = percent
    if fell then vim.schedule(ticker.wake) end
  end
  if not sliding(gauge) then return percent end
  return gauge.from + (percent - gauge.from) * (M.now() - gauge.at) / M.SLIDE_MS
end

local function right_parts(buf)
  local parts = progress_parts(buf)
  local ui = require("straps.ui")
  local ratchet = ui.ratchet_status(buf)
  if ratchet:find("done", 1, true) and not session.running(buf) then
    parts[#parts + 1] = { text = vim.trim(ratchet), group = "StrapsEyecandyGaugeOk", rank = 4, gap = 1 }
  end
  local info = ui.session_info(buf)
  local percent = info and info.context_pct
  if percent then
    local group = "StrapsEyecandyGauge" .. session.gauge_level(percent)
    parts[#parts + 1] = { text = M.belt(gauge_position(buf, percent)) .. " " .. percent .. "% context",
      group = group, rank = 6, gap = 1 }
  end
  return parts
end

local function cells(parts)
  local total = 0
  for _, part in ipairs(parts) do total = total + vim.fn.strdisplaywidth(part.text) + part.gap end
  return total
end

local function drop(parts, rank)
  for i = #parts, 1, -1 do
    if parts[i].rank == rank then return cells({ table.remove(parts, i) }) end
  end
end

local function format(parts)
  local out = {}
  for _, part in ipairs(parts) do
    local text = part.text:gsub("%%", "%%%%")
    local piece = "%#" .. part.group .. "#" .. text
    if part.click then
      piece = ("%%%d@v:lua.require'straps_eyecandy.statusline'.click@%s%%X"):format(part.click, piece)
    end
    out[#out + 1] = piece .. "%#StrapsEyecandyText#" .. (" "):rep(part.gap)
  end
  return table.concat(out)
end

function M.build(buf, width, focused)
  local left, right = left_parts(buf, focused), right_parts(buf)
  local used = cells(left) + cells(right) + 1
  for rank = 8, 2, -1 do
    while used > width do
      local freed = drop(right, rank) or drop(left, rank)
      if not freed then break end
      used = used - freed
    end
  end
  for _, part in ipairs(right) do
    if part.progress then shown[buf] = vim.uv.hrtime() end
  end
  return "%#StrapsEyecandyText# " .. format(left) .. "%=" .. format(right)
end

function M.render()
  local ok, value = pcall(function()
    local win = tonumber(vim.g.statusline_winid)
    if not win or not api.nvim_win_is_valid(win) then win = api.nvim_get_current_win() end
    local buf = api.nvim_win_get_buf(win)
    if not session.is(buf) then return "" end
    pcall(require("straps_eyecandy.timeline").sample, buf)
    pcall(session.name, buf)
    local width = vim.o.laststatus == 3 and vim.o.columns or api.nvim_win_get_width(win)
    return M.build(buf, width, win == (tonumber(vim.g.actual_curwin) or api.nvim_get_current_win()))
  end)
  return ok and value or " straps"
end

local function replaceable(value)
  return value == "" or value == stock or value == EXPRESSION or value:find("straps.ui'.ratchet_status()", 1, true) ~= nil
end

function M.reconcile()
  if updating then return end
  updating = true
  local global = api.nvim_get_option_value("statusline", { scope = "global" })
  local allowed = config.values.statusline and global == stock and (stock ~= "" or vim.o.rulerformat == "")
  for _, win in ipairs(api.nvim_list_wins()) do
    local opts = { win = win, scope = "local" }
    local value = api.nvim_get_option_value("statusline", opts)
    local want = allowed and session.is(api.nvim_win_get_buf(win)) and api.nvim_win_get_config(win).relative == ""
    if want and value ~= EXPRESSION and replaceable(value) then
      api.nvim_set_option_value("statusline", EXPRESSION, opts)
    elseif not want and value == EXPRESSION then
      api.nvim_set_option_value("statusline", "", opts)
    end
  end
  updating = false
end

local function redraw_all()
  redrawn = vim.uv.hrtime()
  shown = {}
  pcall(vim.cmd, "redrawstatus!")
end

function M.progress(buf, ev)
  if config.values.tree then pcall(require("straps_eyecandy.timeline").event, buf, ev) end
  asked[buf] = nil
  return require("straps.ui").progress(buf, ev, { inline = function()
    if #vim.fn.win_findbuf(buf) == 0 then
      shown[buf], asked[buf] = nil, nil
      return true
    end
    if not asked[buf] or not redrawn or vim.uv.hrtime() - redrawn >= ticker.INTERVAL * 1e6 then redraw_all() end
    asked[buf] = true
    return shown[buf] == nil
  end })
end

local function take_progress()
  local registry = require("straps.registry")
  if type(require("straps.ui").progress_info) ~= "function" or not registry.is_default("hook.on_progress") then return end
  local ok = pcall(registry.define, {
    name = "hook.on_progress", kind = "hook", doc = "Run progress in the statusline, or in the transcript where there is no room.",
    source = M.SOURCE,
  }, { scope = "global" })
  if not ok then vim.notify("straps: run progress stays in the transcript", vim.log.levels.WARN) end
end

function M.animating()
  return ticker.running() and #require("straps.loop").running_sessions() > 0
end

local function tick()
  if not config.values.statusline then return false end
  redraw_all()
  local moving = false
  for _, gauge in pairs(gauges) do moving = moving or sliding(gauge) end
  return moving or #require("straps.loop").running_sessions() > 0
end

function M.setup()
  local group = api.nvim_create_augroup("StrapsEyecandyStatusline", { clear = true })
  api.nvim_create_autocmd({ "BufWinEnter", "BufEnter", "WinEnter" }, { group = group, callback = M.reconcile })
  api.nvim_create_autocmd("WinNew", { group = group, callback = function() vim.schedule(M.reconcile) end })
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = { "statusline", "rulerformat" }, callback = M.reconcile })
  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsRunStart", callback = function()
    if config.values.statusline then ticker.wake() end
  end })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) gauges[ev.buf], asked[ev.buf] = nil, nil end })
  take_progress()
  ticker.subscribe("statusline", tick)
  if config.values.statusline and #require("straps.loop").running_sessions() > 0 then ticker.wake() end
  M.reconcile()
end

return M
