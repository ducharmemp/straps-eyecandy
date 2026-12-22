local highlights = require("straps_eyecandy.highlights")
local session = require("straps_eyecandy.session")
local ticker = require("straps_eyecandy.ticker")
local M = { NAME = "straps://agents", TITLE_MIN = 8 }
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_agents")
local enabled = false
local SPIN = { "◐", "◓", "◑", "◒" }

local function is_list(buf)
  return api.nvim_buf_is_valid(buf) and api.nvim_buf_get_name(buf) == M.NAME
end

local function depth(buf)
  local n, seen = 0, { [buf] = true }
  local parent = session.parent(buf)
  while parent and not seen[parent] do
    seen[parent] = true
    n = n + 1
    parent = session.parent(parent)
  end
  return n
end

local function frame()
  if not require("straps_eyecandy.config").values.animate then return SPIN[1] end
  return SPIN[math.floor(vim.uv.hrtime() / 1e6 / ticker.INTERVAL) % #SPIN + 1]
end

function M.ended(buf)
  local reason = vim.b[buf].straps_run_reason
  if reason == nil then return "∙", "idle", "StrapsEyecandyMuted" end
  if reason == "ok" then return "⟧", "done", "StrapsEyecandyEndOk" end
  if reason == "cancelled" then return "⟧", "stopped", "StrapsEyecandyMuted" end
  return "⟧", require("straps_eyecandy.timeline").REASONS[reason] or tostring(reason), "StrapsEyecandyFail"
end

function M.state(buf)
  if session.needs_you(buf) then return "◆", "needs you", "StrapsEyecandyWait" end
  if session.running(buf) then
    local phase = vim.b[buf].straps_phase
    return frame(), type(phase) == "string" and phase ~= "" and phase or "running", "StrapsEyecandyWorkingFg"
  end
  return M.ended(buf)
end

function M.gauge(pct, width)
  local shown = math.max(0, pct)
  pct = math.min(100, shown)
  local filled = math.floor(pct * width / 100)
  local group = "StrapsEyecandyGauge" .. session.gauge_level(pct) .. "Fg"
  local bar = ("═"):rep(math.max(0, filled - 1)) .. (filled > 0 and "╸" or "")
  return {
    { bar, group },
    { (" "):rep(width - vim.fn.strchars(bar)), "StrapsEyecandyMuted" },
    { (" %3d%%"):format(shown), group },
  }
end

local function chunks_width(chunks)
  local total = 0
  for _, chunk in ipairs(chunks) do total = total + vim.fn.strdisplaywidth(chunk[1]) end
  return total
end

local function pad(chunks, width)
  local used = chunks_width(chunks)
  if used < width then chunks[#chunks + 1] = { (" "):rep(width - used) } end
  return chunks
end

local function heading(text, width)
  local title, rest = text:match("^(%S+)%s*·?%s*(.*)$")
  local chunks = { { "━━", "StrapsEyecandyCinch1" }, { "⟦ " .. (title or text) .. " ⟧", "StrapsEyecandyCinch1" } }
  if rest and rest ~= "" then chunks[#chunks + 1] = { " " .. rest .. " ", "StrapsEyecandyMuted" } end
  local room = width - chunks_width(chunks)
  if room > 0 then vim.list_extend(chunks, highlights.strap("Cinch", room, "━")) end
  return chunks
end

local function guides(level)
  if level == 0 then return "" end
  return ("┃ "):rep(level - 1) .. "┣━"
end

function M.row(buf, width, folded)
  local level = depth(buf)
  local glyph, word, group = M.state(buf)
  local info = require("straps.ui").session_info(buf) or {}
  local lane = highlights.lane(session.lane(buf))
  local head = { { " " .. guides(level), lane }, { glyph .. " ", group } }
  local fit = require("straps_eyecandy.timeline").fit
  local function build(gauge, text)
    local tail = {}
    if gauge then vim.list_extend(tail, M.gauge(info.context_pct, 8)) tail[#tail + 1] = { "  " } end
    tail[#tail + 1] = { text, group }
    if folded then tail[#tail + 1] = { " · " .. folded .. (folded == 1 and " row" or " rows"), "StrapsEyecandyMuted" } end
    return tail, width - chunks_width(head) - chunks_width(tail) - 6
  end
  local tail, room = build(info.context_pct and width >= 60, word)
  if room < M.TITLE_MIN then tail, room = build(false, word) end
  if room < M.TITLE_MIN then
    local keep = math.max(1, api.nvim_strwidth(word) - (M.TITLE_MIN - room))
    tail, room = build(false, (fit(word, keep):gsub("%s+$", "")))
  end
  if room < 4 and folded then
    folded = nil
    tail, room = build(false, tail[#tail - 1][1])
  end
  if room < 4 then return end
  if width >= 60 and room - 5 >= vim.fn.strdisplaywidth(session.name(buf)) then
    tail[#tail + 1] = { " " .. table.concat((require("straps_eyecandy.rack").weave(api.nvim_buf_get_name(buf)))), lane }
  end
  local chunks = vim.deepcopy(head)
  local title = fit(session.name(buf), room):gsub("%s+$", "")
  chunks[#chunks + 1] = { "⟦ " .. title .. " ⟧", lane }
  chunks[#chunks + 1] = { (" "):rep(math.max(1, width - chunks_width(chunks) - chunks_width(tail))) }
  vim.list_extend(chunks, tail)
  return chunks
end


local function draw(win, buf, row)
  local entry = require("straps.agents").line(buf, row + 1)
  if not entry then return end
  local width = session.text_width(win)
  local folded
  local first = api.nvim_win_call(win, function() return vim.fn.foldclosed(row + 1) end)
  if first ~= -1 then
    if first ~= row + 1 then return end
    folded = api.nvim_win_call(win, function() return vim.fn.foldclosedend(row + 1) end) - first
  end
  local chunks
  if entry.bufnr and api.nvim_buf_is_valid(entry.bufnr) then
    chunks = M.row(entry.bufnr, width, folded)
  elseif type(entry.id) == "string" and entry.id:match("^section:") then
    local text = api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
    chunks = heading(vim.trim(text), width - (folded and 12 or 0))
    if folded then chunks[#chunks + 1] = { (" · %d %s"):format(folded, folded == 1 and "row" or "rows"), "StrapsEyecandyMuted" } end
  end
  if not chunks then return end
  pad(chunks, width)
  pcall(api.nvim_buf_set_extmark, buf, ns, row, 0, { virt_text = chunks, virt_text_pos = "overlay", hl_mode = "combine", ephemeral = true })
end

local function animate()
  if not enabled then return false end
  local any = false
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    if is_list(buf) then
      any = true
      pcall(api.nvim__redraw, { win = win, valid = false })
    end
  end
  return any and #require("straps.loop").running_sessions() > 0
end

function M.owned()
  return require("straps.registry").is_default("fn.agents_render")
end

function M.setup(on)
  enabled = on
  local group = api.nvim_create_augroup("StrapsEyecandyAgents", { clear = true })
  if not on then
    ticker.subscribe("agents", nil)
    return
  end
  api.nvim_set_decoration_provider(ns, {
    on_win = function(_, win, buf)
      return enabled and is_list(buf) and M.owned()
    end,
    on_line = function(_, win, buf, row)
      pcall(draw, win, buf, row)
    end,
  })
  api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, { group = group, callback = function(ev)
    if is_list(ev.buf) then ticker.wake() end
  end })
  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsRunStart", callback = function() ticker.wake() end })
  ticker.subscribe("agents", animate)
end

return M
