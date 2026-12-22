local highlights = require("straps_eyecandy.highlights")
local config = require("straps_eyecandy.config")
local effects = require("straps_eyecandy.effects")
local session = require("straps_eyecandy.session")
local ticker = require("straps_eyecandy.ticker")
local M = {}
local api = vim.api
local WIDTH, WIDEST = 52, 80
M.WIDTH, M.WIDEST = WIDTH, WIDEST
local records = {}
local registered, watching

local roles = {
  StrapsRoleUser = { kind = "You", char = "━" },
  StrapsRoleAgent = { kind = "Cinch", char = "═" },
  StrapsRoleSystem = { kind = "System", char = "─" },
  StrapsRoleNotice = { kind = "Notice", char = "┄" },
}

local function parts_of(info, chunks)
  local role = roles[info.role.hl]
  if not role or #chunks < 3 then return end
  local suffix = ""
  for i = 3, #chunks - 1 do suffix = suffix .. chunks[i][1] end
  local draft = info.kind == "draft"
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

local function stub(entry)
  local group = highlights.gradient(entry.role.kind, 1)
  local chunks = { { "══╡", group } }
  if entry.suffix ~= "" then chunks[2] = { entry.suffix, "StrapsEyecandyMuted" } end
  return chunks
end

local function build(buf, entry, available)
  local width = entry.draft and math.max(WIDTH, math.min(WIDEST, available)) or WIDTH
  local effect
  if entry.exchange then
    effect = effects.of_header(buf, entry.exchange)
    if available < WIDTH then effect = { results = effect.results } end
  elseif entry.draft and available >= WIDTH then
    effect = effects.of_draft(buf, entry.live)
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
  if entry.exchange then suffix = suffix:gsub("^ %d+ calls?", ""):gsub("^ · ", " ") end
  local failures = effects.failure_count(effect and effect.results)
  if failures ~= "" then
    local need = api.nvim_strwidth(failures) + 1
    if available - used - vim.fn.strdisplaywidth(suffix) - 1 < need then suffix = "" end
    if available - used < need then
      return { { role.char .. failures, highlights.gradient("Heat", highlights.STEPS) }, { label, highlights.gradient(role.kind, 1) } }
    end
  end
  if suffix ~= "" then
    out[#out + 1] = { suffix .. " ", "StrapsEyecandyMuted" }
    used = used + vim.fn.strdisplaywidth(suffix) + 1
  end
  vim.list_extend(out, effects.draw(shade(used, math.max(1, width - used)), effect, available - used))
  local merged = {}
  for _, chunk in ipairs(out) do
    local last = merged[#merged]
    if last and last[2] == chunk[2] then last[1] = last[1] .. chunk[1] else merged[#merged + 1] = { chunk[1], chunk[2] } end
  end
  return merged
end

local function disable(buf)
  records[buf] = nil
end

local function header(info, chunks, handle)
  local buf, row = info.buf, info.row
  if not config.values.headers then
    disable(buf)
    return chunks
  end
  local tick = api.nvim_buf_get_changedtick(buf)
  local record = records[buf]
  if not record or record.tick ~= tick then
    record = { tick = tick, entries = {} }
    records[buf] = record
  end
  local entry = parts_of(info, chunks)
  if not entry then
    record.entries[row] = nil
    return chunks
  end
  if entry.role.kind == "Cinch" or entry.draft then
    if not record.exchanges then
      record.exchanges, record.stubs = {}, {}
      for _, exchange in ipairs(effects.analyze(buf)) do
        for _, lnum in ipairs(exchange.rows) do record.stubs[lnum - 1] = lnum ~= exchange.header end
        if exchange.header then record.exchanges[exchange.header - 1] = exchange end
        if exchange.last then record.live = exchange end
      end
    end
    if entry.draft then entry.live = record.live else entry.exchange = record.exchanges[row] end
  end
  if entry.role.kind == "Cinch" and record.stubs[row] then
    record.entries[row] = nil
    return stub(entry)
  end
  chunks = build(buf, entry, (entry.draft or entry.exchange) and room(buf) or WIDTH)
  if entry.draft or entry.exchange then
    entry.handle = handle
    record.entries[row] = entry
  else
    record.entries[row] = nil
  end
  return chunks
end

local function current(buf)
  local record = records[buf]
  if not record then return end
  if not api.nvim_buf_is_loaded(buf) or api.nvim_buf_get_changedtick(buf) ~= record.tick then
    disable(buf)
    return
  end
  return record.entries
end

local function advance(buf, entries)
  for _, entry in pairs(entries) do
    if entry.exchange and entry.exchange.last then effects.advance(buf, entry.exchange) end
  end
end

local function redraw(entries, every)
  local more = false
  for row, entry in pairs(entries) do
    if every or entry.draft or entry.exchange.last then
      if not entry.handle:redraw() then
        entries[row] = nil
      elseif entries[row] and entries[row].smooth then
        more = true
      end
    end
  end
  return more
end

function M.frame(buf, every)
  local entries = current(buf)
  if not entries then return end
  session.within_frame(function()
    advance(buf, entries)
    redraw(entries, every)
  end)
end

local function smooth_frames()
  local more = false
  for buf in pairs(records) do
    local entries = current(buf)
    if entries and effects.on_screen(buf) then more = redraw(entries) or more end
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
  session.within_frame(function()
    for buf in pairs(records) do
      local entries = current(buf)
      if entries then
        advance(buf, entries)
        if #vim.fn.win_findbuf(buf) > 0 then redraw(entries, every) end
      end
    end
  end)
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

local function fold(_, chunks)
  local group = chunks[1][1] == "▸ " and chunks[2] and highlights.tool(chunks[2][1])
  if group then chunks[2][2] = group end
  return chunks
end

function M.status()
  return registered and config.values.headers and "active" or "inactive"
end

function M.setup()
  if not registered then
    require("straps-render").register("eyecandy", { header = header, fold = fold, disable = disable })
    registered = true
  end
  watch()
end

return M
