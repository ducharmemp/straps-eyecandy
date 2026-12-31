local highlights = require("straps_eyecandy.highlights")
local config = require("straps_eyecandy.config")
local effects = require("straps_eyecandy.effects")
local session = require("straps_eyecandy.session")
local ticker = require("straps_eyecandy.ticker")
local tint = require("straps_eyecandy.tint")
local M = {}
local api = vim.api
local WIDTH, WIDEST = 52, 80
M.WIDTH, M.WIDEST = WIDTH, WIDEST
local records = {}
local registered, watching
local viewed_tab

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
  if not draft and suffix ~= "" then suffix = suffix:gsub("^ · ", " ") end
  return { role = role, label = chunks[2][1], suffix = suffix, draft = draft }
end

local function record_tab()
  viewed_tab = api.nvim_get_current_tabpage()
end

local function viewed_wins(buf)
  local wins = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(viewed_tab and api.nvim_tabpage_is_valid(viewed_tab) and viewed_tab or 0)) do
    if api.nvim_win_get_buf(win) == buf then wins[#wins + 1] = win end
  end
  return wins
end

local function room(buf)
  local least
  for _, win in ipairs(viewed_wins(buf)) do
    local info = vim.fn.getwininfo(win)[1]
    least = math.min(least or math.huge, info.width - info.textoff)
  end
  return least or WIDTH
end

local function displayed_spans(buf)
  local spans = {}
  for _, win in ipairs(viewed_wins(buf)) do spans[#spans + 1] = { vim.fn.line("w0", win) - 1, vim.fn.line("w$", win) - 1 } end
  return spans
end

local function displayed(spans, row)
  for _, span in ipairs(spans) do
    if row >= span[1] and row <= span[2] then return true end
  end
  return false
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
    effect = effects.of_header(buf, entry.exchange, available >= WIDTH)
    if available < WIDTH then effect = { results = effect.results } end
  elseif entry.draft and available >= WIDTH then
    effect = effects.of_draft(buf, entry.live)
  end
  entry.tugging = effect ~= nil and effect.name == "tug"
  entry.smooth = entry.tugging and not effect.napping or effect ~= nil and effect.smooth == true
  if entry.tugging then return effects.tug(effect, width) end
  local role = entry.role
  local fade = effect and effect.fade or 0
  local function shade(offset, count)
    local cells = {}
    for i = 0, count - 1 do
      local at = math.min(1, (offset + i) / (width - 1))
      local color = highlights.fine_color(role.kind, at)
      if fade == 0 then
        cells[i + 1] = { role.char, highlights.fine(role.kind, at), color }
      else
        local turned = highlights.fine_color(role.kind, 1 - at)
        local faded = color and turned and tint.toward(highlights.mix(color, turned, fade), 0.6 * fade)
        cells[i + 1] = { role.char, faded and tint.group(faded) or highlights.fine(role.kind, 1 - at), faded or nil }
      end
    end
    return cells
  end
  local label = "⟦ " .. entry.label .. (effect and effect.unbuckled and "  " or " ⟧")
  local out = shade(0, 4)
  local label_group, label_color = highlights.gradient(role.kind, 1), highlights.fine_color(role.kind, 0)
  if fade > 0 then label_group = label_color and tint.group(highlights.mix(label_color, (highlights.normal()), fade)) or "StrapsEyecandyWorking" end
  out[#out + 1] = { label, label_group }
  local used = 4 + vim.fn.strdisplaywidth(label)
  local suffix = entry.draft and " type your message here" .. (config.values.keys and " · F2 menu" or "") or entry.suffix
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
  local prior = record.entries[row]
  if prior then entry.built_at = prior.built_at end
  if prior and prior.built_chunks then
    chunks, entry.smooth = prior.built_chunks, prior.smooth
  else
    chunks = build(buf, entry, (entry.draft or entry.exchange) and room(buf) or WIDTH)
  end
  if entry.draft or entry.exchange then
    entry.handle, entry.drawn_chunks = handle, chunks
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

local function draw(buf, entries, row, skipping, available)
  local entry = entries[row]
  local built, chunks
  if skipping then built, chunks = pcall(build, buf, entry, available or room(buf)) end
  if built and vim.deep_equal(entry.drawn_chunks, chunks) then return entry.smooth == true end
  entry.built_chunks, entry.drawn_chunks = built and chunks or nil, nil
  if not entry.handle:redraw() then
    entries[row] = nil
    return false
  end
  return entries[row] ~= nil and entries[row].smooth == true
end

local function redraw(buf, entries, every, spans, postponed)
  local more = false
  local skipping = not every and config.values.headers
  local now = effects.now()
  local available = skipping and room(buf) or nil
  for row, entry in pairs(entries) do
    if every or entry.draft or entry.exchange.last then
      local since = now - (entry.built_at or -math.huge)
      if spans and config.values.headers and not displayed(spans, row) and since >= 0 and since < ticker.INTERVAL then
        postponed[#postponed + 1] = { buf = buf, entries = entries, row = row }
        more = more or entry.smooth == true
      else
        entry.built_at = now
        more = draw(buf, entries, row, skipping, available) or more
      end
    end
  end
  return more
end

function M.frame(buf, every)
  if tint.full() then return M.frames(true) end
  record_tab()
  local entries = current(buf)
  if not entries then return end
  session.within_frame(function()
    advance(buf, entries)
    redraw(buf, entries, every)
  end)
end

local function smooth_frames(only)
  if tint.full() then M.frames(true) end
  record_tab()
  local more, postponed = false, {}
  for buf in pairs(records) do
    local entries = (not only or only[buf]) and current(buf)
    local spans = entries and displayed_spans(buf)
    if spans and #spans > 0 then more = redraw(buf, entries, false, spans, postponed) or more end
  end
  if only or more and config.values.animate then return more end
  for _, late in ipairs(postponed) do
    if late.entries[late.row] then more = draw(late.buf, late.entries, late.row, config.values.headers) or more end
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
  if tint.full() then
    tint.restart()
    every = true
  end
  record_tab()
  session.within_frame(function()
    for buf in pairs(records) do
      local entries = current(buf)
      if entries then
        advance(buf, entries)
        if #vim.fn.win_findbuf(buf) > 0 then redraw(buf, entries, every) end
      end
    end
  end)
end

local function watch()
  record_tab()
  local group = api.nvim_create_augroup("StrapsEyecandyHeaders", { clear = true })
  local function on(events, pattern, callback)
    api.nvim_create_autocmd(events, { group = group, pattern = pattern, callback = callback })
  end
  local function later() vim.schedule(function() M.frames(true) end) end
  local function wake_if_moving()
    if effects.moving() then ticker.wake() end
  end
  on({ "WinResized", "WinClosed" }, nil, later)
  on("TabEnter", nil, function()
    record_tab()
    later()
  end)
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
  on("WinScrolled", nil, function()
    local scrolled = {}
    for id in pairs(vim.v.event) do
      local win = tonumber(id)
      if win and api.nvim_win_is_valid(win) then scrolled[api.nvim_win_get_buf(win)] = true end
    end
    session.within_frame(function() smooth_frames(scrolled) end)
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
  on("User", "StrapsEyecandyColors", later)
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
