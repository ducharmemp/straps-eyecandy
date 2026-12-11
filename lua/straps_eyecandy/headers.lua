local highlights = require("straps_eyecandy.highlights")
local config = require("straps_eyecandy.config")
local effects = require("straps_eyecandy.effects")
local session = require("straps_eyecandy.session")
local ticker = require("straps_eyecandy.ticker")
local M = {}
local api = vim.api
local WIDTH, WIDEST = 52, 80
local ns = api.nvim_create_namespace("straps_render")
local records = {}
local wrapped, watching

M.SOURCE = [[return function(bufnr)
  local result = require("straps.ui")._render(bufnr)
  local ok, err = pcall(function() require("straps_eyecandy.headers").decorate(bufnr) end)
  if not ok then vim.notify_once("straps: could not draw the headers: " .. tostring(err), vim.log.levels.WARN) end
  return result
end]]

local roles = {
  StrapsRoleUser = { kind = "You", char = "━" },
  StrapsRoleAgent = { kind = "Cinch", char = "═" },
  StrapsRoleSystem = { kind = "System", char = "─" },
  StrapsRoleNotice = { kind = "Notice", char = "┄" },
}

local function parts_of(chunks)
  local role = chunks[2] and roles[chunks[2][2]]
  if not role or #chunks < 3 then return end
  local suffix = ""
  for i = 3, #chunks - 1 do suffix = suffix .. chunks[i][1] end
  local draft = suffix == " · draft"
  if draft then
    suffix = " type your message here" .. (config.values.keys and " · F2 menu" or "")
  elseif suffix ~= "" then
    suffix = suffix:gsub("^ · ", " ")
  end
  return { role = role, label = chunks[2][1], suffix = suffix, draft = draft }
end

local function room(buf)
  local least
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local info = vim.fn.getwininfo(win)[1]
    least = math.min(least or math.huge, info.width - info.textoff)
  end
  return least or WIDTH
end

local function build(buf, entry, available)
  local width = entry.draft and math.max(WIDTH, math.min(WIDEST, available)) or WIDTH
  local effect
  if available >= WIDTH then
    if entry.draft then
      effect = effects.of_draft(buf)
    elseif entry.exchange then
      effect = effects.of_header(buf, entry.exchange)
    end
  end
  entry.tugging = effect ~= nil and effect.name == "tug"
  entry.smooth = entry.tugging and not effect.napping or effect ~= nil and effect.smooth == true
  if entry.tugging then return effects.tug(effect, width) end
  local role = entry.role
  local function shade(offset, count)
    local cells = {}
    for i = 0, count - 1 do
      local step = math.min(highlights.STEPS, math.floor((offset + i) * highlights.STEPS / width) + 1)
      if effect and effect.flashing then step = highlights.STEPS + 1 - step end
      cells[i + 1] = { role.char, highlights.gradient(role.kind, step) }
    end
    return cells
  end
  local label = "⟦ " .. entry.label .. (effect and effect.unbuckled and "  " or " ⟧")
  local out = shade(0, 4)
  out[#out + 1] = { label, effect and effect.flashing and "StrapsEyecandyWorking" or highlights.gradient(role.kind, 1) }
  local used = 4 + vim.fn.strdisplaywidth(label)
  local suffix = entry.suffix
  if effect and effect.name == "ratchet" then suffix = suffix:gsub("^ %d+ calls?", ""):gsub("^ · ", " ") end
  if suffix ~= "" then
    out[#out + 1] = { suffix .. " ", "StrapsEyecandyMuted" }
    used = used + vim.fn.strdisplaywidth(suffix) + 1
  end
  vim.list_extend(out, effects.draw(shade(used, math.max(1, width - used)), effect))
  local merged = {}
  for _, chunk in ipairs(out) do
    local last = merged[#merged]
    if last and last[2] == chunk[2] then last[1] = last[1] .. chunk[1] else merged[#merged + 1] = { chunk[1], chunk[2] } end
  end
  return merged
end

local function write(buf, id, mark, entry, available)
  local chunks = build(buf, entry, available)
  local details = mark[3]
  entry.chunks = chunks
  if vim.deep_equal(details.virt_text, chunks) then
    return
  end
  api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], {
    id = id, virt_text = chunks, virt_text_pos = details.virt_text_pos, hl_mode = details.hl_mode,
  })
end

function M.decorate(buf)
  if not config.values.headers then
    records[buf] = nil
    return
  end
  local previous, record, available = records[buf] or {}, {}, room(buf)
  local by_row = {}
  if effects.enabled() then
    for _, exchange in ipairs(effects.analyze(buf)) do
      if exchange.header then by_row[exchange.header - 1] = exchange end
    end
  end
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true, type = "virt_text" })) do
    local id, details = mark[1], mark[4]
    local entry = details.virt_text and parts_of(details.virt_text)
    if not entry and previous[id] and vim.deep_equal(previous[id].chunks, details.virt_text) then entry = previous[id] end
    if entry then
      entry.exchange = not entry.draft and entry.role.kind == "Cinch" and by_row[mark[2]] or nil
      record[id] = entry
      write(buf, id, { mark[2], mark[3], details }, entry, available)
    end
  end
  records[buf] = record
end

local function advance(buf)
  for _, entry in pairs(records[buf]) do
    if entry.exchange and entry.exchange.last then effects.advance(buf, entry.exchange) end
  end
end

function M.frame(buf, every)
  if not records[buf] then return end
  advance(buf)
  local available = room(buf)
  for id, entry in pairs(records[buf]) do
    if entry.draft or entry.exchange and (every or entry.exchange.last) then
      local mark = api.nvim_buf_get_extmark_by_id(buf, ns, id, { details = true })
      if mark[3] and vim.deep_equal(mark[3].virt_text, entry.chunks) then write(buf, id, mark, entry, available) end
    end
  end
end

local function smooth_frames()
  local more = false
  for buf, record in pairs(records) do
    if effects.on_screen(buf) then
      local available = room(buf)
      for id, entry in pairs(record) do
        local moving = entry.draft or entry.exchange and entry.exchange.last
        local mark = moving and api.nvim_buf_get_extmark_by_id(buf, ns, id, { details = true })
        if mark and mark[3] and vim.deep_equal(mark[3].virt_text, entry.chunks) then
          write(buf, id, mark, entry, available)
          more = more or entry.smooth
        end
      end
    end
  end
  return more
end

local function watch_answers()
  if watching then return end
  watching = true
  local dock = require("straps.dock")
  local defer = dock.defer
  dock.defer = function(buf, entry)
    if type(entry) == "table" and type(entry.done) == "function" then
      local done = entry.done
      entry.done = function(...)
        pcall(effects.answered, buf, entry.spec, (...))
        return done(...)
      end
    end
    return defer(buf, entry)
  end
end

function M.frames(every)
  for buf in pairs(records) do
    if #vim.fn.win_findbuf(buf) > 0 then
      M.frame(buf, every)
    else
      advance(buf)
    end
  end
end

local function watch()
  local group = api.nvim_create_augroup("StrapsEyecandyHeaders", { clear = true })
  local function on(events, pattern, callback)
    api.nvim_create_autocmd(events, { group = group, pattern = pattern, callback = callback })
  end
  local function later() vim.schedule(function() M.frames(true) end) end
  local function wake_if_moving()
    if effects.moving() then ticker.wake() end
  end
  on({ "WinResized", "WinClosed" }, nil, later)
  on("OptionSet", { "number", "relativenumber", "numberwidth", "signcolumn", "foldcolumn" }, later)
  on("BufWinEnter", nil, function(ev)
    if not session.is(ev.buf) then return later() end
    effects.start_idle(ev.buf)
    later()
    wake_if_moving()
  end)
  on({ "TextChanged", "TextChangedI" }, nil, function(ev)
    if not session.is(ev.buf) then return end
    effects.start_idle(ev.buf)
    M.frame(ev.buf)
  end)
  on("BufHidden", nil, function(ev) effects.clear_idle(ev.buf) end)
  on("BufWipeout", nil, function(ev)
    effects.forget(ev.buf)
    records[ev.buf] = nil
  end)
  on("User", "StrapsRunStart", function(ev)
    effects.run_started(ev.data.bufnr)
    wake_if_moving()
  end)
  on("User", "StrapsRunEnd", function(ev)
    effects.run_ended(ev.data.bufnr)
    M.frames()
    wake_if_moving()
  end)
  on("User", "StrapsStatusChanged", function() M.frames() end)
  ticker.smooth.subscribe("headers", smooth_frames)
  watch_answers()
  ticker.subscribe("headers", function()
    local moving = effects.moving()
    M.frames()
    return moving
  end)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if session.is(buf) then effects.start_idle(buf) end
  end
  wake_if_moving()
end

local function color_tools()
  if wrapped then return end
  local ui = require("straps.ui")
  local core = ui._fold_summary
  if type(core) ~= "function" then return end
  wrapped = true
  ui._fold_summary = function(...)
    local chunks = core(...)
    pcall(function()
      local group = chunks[1][1] == "▸ " and highlights.tool(chunks[2][1])
      if group then chunks[2][2] = group end
    end)
    return chunks
  end
end

function M.status()
  local entry = require("straps.registry").get("fn.render")
  if entry and entry.source == M.SOURCE then return "active" end
  if entry and not require("straps.registry").is_default("fn.render") then return "replaced" end
  return "inactive"
end

function M.setup()
  color_tools()
  watch()
  if not config.values.headers then return end
  local registry = require("straps.registry")
  if M.status() == "inactive" then
    local doc = "Core's transcript rendering with strap headers."
    local spec = { name = "fn.render", kind = "fn", doc = doc, source = M.SOURCE }
    local ok = pcall(registry.define, spec, { scope = "global" })
    if not ok then vim.notify("straps: headers stay as they were", vim.log.levels.WARN) end
  end
end

return M
