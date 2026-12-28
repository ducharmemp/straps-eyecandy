local highlights = require("straps_eyecandy.highlights")
local session = require("straps_eyecandy.session")
local M = { CAP = 4000, LABEL = 18 }
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_timeline")
local draw_ns = api.nvim_create_namespace("straps_eyecandy_timeline_draw")
local records = {}

M.ns = ns

function M.now()
  return vim.uv.hrtime() / 1e6
end

local function wait_ms(buf)
  return require("straps.attention").wait_ms(buf)
end

function M.get(buf)
  return records[buf]
end

function M.forget(buf)
  if buf then records[buf] = nil else records = {} end
end

local function record(buf)
  local r = records[buf]
  if not r then
    r = { buf = buf, spans = {}, ends = {}, last_wait = wait_ms(buf) }
    records[buf] = r
  end
  return r
end

local function add(r, span)
  r.spans[#r.spans + 1] = span
  if #r.spans > M.CAP then
    local dropped = table.remove(r.spans, 1)
    if dropped.mark and api.nvim_buf_is_valid(r.buf) then pcall(api.nvim_buf_del_extmark, r.buf, ns, dropped.mark) end
    r.closed = math.max(0, (r.closed or 0) - 1)
    local oldest = math.huge
    for _, kept in ipairs(r.spans) do oldest = math.min(oldest, kept.from) end
    r.first = oldest
    while r.ends[1] and r.ends[1].at < oldest do table.remove(r.ends, 1) end
  end
  return span
end

local function open_spans(r)
  return function(_, i)
    i = i - 1
    while i > (r.closed or 0) do
      if not r.spans[i].to then return i, r.spans[i] end
      i = i - 1
    end
  end, nil, #r.spans + 1
end

local function close(span, at)
  if span and not span.to then span.to = math.max(span.from, at) end
end

local function close_all(r, at)
  for _, span in open_spans(r) do close(span, at) end
  r.closed = #r.spans
end

local function mark_at(buf, block)
  if not block or not api.nvim_buf_is_valid(buf) then return end
  local ok, id = pcall(api.nvim_buf_set_extmark, buf, ns, block.marker_lnum - 1, 0, { invalidate = true })
  return ok and id or nil
end

local function blocks_from(buf, n)
  local out = {}
  for index, block in ipairs(require("straps.state").list_blocks(buf)) do
    if index >= n then out[#out + 1] = block end
  end
  return out
end

local function mark_model(buf, turn, limit)
  local span = turn and turn.model
  if not span or span.mark then return end
  for index, block in ipairs(require("straps.state").list_blocks(buf)) do
    if index >= turn.n and (not limit or index < limit) and (block.kind == "assistant" or block.kind == "tool_use") then
      span.mark = mark_at(buf, block)
      return
    end
  end
end

local function turn_blocks(buf, turn)
  if turn.calls then return turn.calls end
  turn.calls = {}
  for _, block in ipairs(blocks_from(buf, turn.n)) do
    if block.kind == "tool_use" then
      turn.calls[#turn.calls + 1] = { name = (block.attrs or {}).name or "tool", mark = mark_at(buf, block) }
    end
  end
  mark_model(buf, turn)
  return turn.calls
end

local function call(buf, turn, k)
  local calls = turn_blocks(buf, turn)
  return calls[k] or {}
end

local function denied(r, at, block)
  add(r, { kind = "tool", from = at, to = at, name = block.name or "tool", failed = true, mark = block.mark })
end

local function align(r, segment)
  local slots, blocks = segment.slots, segment.blocks
  local si = 1
  for bi, block in ipairs(blocks) do
    local ok = block.result == false
    local slot = slots[si]
    local take = false
    if slot and slot.name == block.name then
      if ok then
        take = true
      else
        local left, needed = 0, 0
        for j = si, #slots do
          if slots[j].name == block.name then left = left + 1 end
        end
        for j = bi + 1, #blocks do
          if blocks[j].name == block.name and blocks[j].result == false then needed = needed + 1 end
        end
        take = left > needed
      end
    end
    if take then
      slot.mark, slot.failed = block.mark, not ok
      si = si + 1
    elseif not ok then
      denied(r, block.gate or block.done or segment.ended, block)
    end
  end
end

local function end_segment(r, at)
  local segment = r.turn and r.turn.segment
  if not segment then return end
  segment.ended = at
  for _, block in ipairs(segment.blocks) do
    if block.result == nil then
      block.result = true
      block.done = at
    end
  end
  align(r, segment)
  r.turn.segment = nil
end

local handlers = {}

function handlers.thinking(buf, r, now)
  local n = #require("straps.state").list_blocks(buf)
  if r.turn then
    end_segment(r, now)
    mark_model(buf, r.turn, n)
  end
  close_all(r, now)
  r.turn = { n = n, gates = 0, tools = 0, dones = 0 }
  r.turn.model = add(r, { kind = "model", from = now })
end

function handlers.gate(buf, r, now, ev)
  local turn = r.turn
  if not turn then return end
  turn.mode = "serial"
  close(turn.model, now)
  turn.gates = turn.gates + 1
  local block = call(buf, turn, turn.gates)
  turn.segment = turn.segment or { blocks = {}, slots = {}, reported = 0 }
  local entry = { name = block.name or ev.name, mark = block.mark, gate = now }
  table.insert(turn.segment.blocks, entry)
end

function handlers.tool(buf, r, now, ev)
  local turn = r.turn
  if not turn then return end
  close(turn.model, now)
  turn.tools = turn.tools + 1
  if turn.mode == "serial" then
    local segment = turn.segment
    if not segment then return end
    close(segment.open, now)
    segment.open = add(r, { kind = "tool", from = now, name = ev.name })
    table.insert(segment.slots, segment.open)
    return
  end
  turn.mode = "parallel"
  local block = call(buf, turn, turn.tools)
  turn.open = turn.open or {}
  turn.open[turn.tools] = add(r, { kind = "tool", from = now, name = ev.name or block.name, mark = block.mark })
end

function handlers.tool_done(buf, r, now, ev)
  local turn = r.turn
  if not turn then return end
  close(turn.model, now)
  turn.dones = turn.dones + 1
  local k = turn.dones
  if turn.mode == "parallel" then
    local span = turn.open and turn.open[k]
    if span then
      close(span, now)
      span.failed = ev.is_error == true
    elseif ev.is_error then
      denied(r, now, call(buf, turn, k))
    end
    return
  end
  turn.mode = "serial"
  local segment = turn.segment
  if not segment then
    if ev.is_error then denied(r, now, call(buf, turn, k)) end
    return
  end
  close(segment.open, now)
  segment.open = nil
  segment.reported = segment.reported + 1
  local entry = segment.blocks[segment.reported]
  if entry then
    entry.result = ev.is_error == true
    entry.done = now
  end
  if segment.reported >= #segment.blocks then end_segment(r, now) end
end

function handlers.start(buf, r, now)
  local _, open = open_spans(r)(nil, #r.spans + 1)
  if not r.turn and not open then return end
  local at = r.before or now
  if r.turn then end_segment(r, at) end
  close_all(r, at)
  r.ends[#r.ends + 1] = { at = at, reason = "error" }
  r.turn = nil
end

function handlers.done(buf, r, now, ev)
  if r.turn then
    end_segment(r, now)
    mark_model(buf, r.turn)
  end
  close_all(r, now)
  r.ends[#r.ends + 1] = { at = now, reason = ev.reason or "ok" }
  r.turn = nil
end

local version = 0
local received = false

function M.version()
  return version
end

local running = session.running

function M.sample(buf)
  local r = records[buf]
  if not r or not running(buf) or require("straps.attention").waiting(buf) then return end
  local last_end = r.ends[#r.ends]
  if last_end and last_end.at >= (r.last or 0) then return end
  local waited = wait_ms(buf) - r.last_wait
  if waited <= 0 then return end
  local now = M.now()
  local from = now - waited
  if r.turn and r.turn.model and not r.turn.model.to and r.turn.model.from < from then close(r.turn.model, from) end
  add(r, { kind = "wait", from = from, to = now })
  r.last_wait = r.last_wait + waited
  r.wait_from = nil
  r.cache = nil
  version = version + 1
end

function M.event(buf, ev)
  if type(buf) ~= "number" or type(ev) ~= "table" or not api.nvim_buf_is_valid(buf) then return end
  received = true
  local r = record(buf)
  local now = M.now()
  local waited = wait_ms(buf) - r.last_wait
  r.last_wait = r.last_wait + math.max(0, waited)
  if waited > 0 and ev.type ~= "start" then
    local from = now - waited
    if r.turn and r.turn.model and not r.turn.model.to and r.turn.model.from < from then close(r.turn.model, from) end
    add(r, { kind = "wait", from = from, to = now })
    r.wait_from = r.wait_from or from
  end
  if not require("straps.attention").waiting(buf) then r.wait_from = nil end
  if ev.type == "start" or not r.run_from or (not r.turn and r.ends[#r.ends] and r.ends[#r.ends].at >= (r.last or 0)) then
    r.run_from = now
  end
  r.cache = nil
  r.first = r.first or now
  r.before = r.last
  r.last = now
  local handler = handlers[ev.type]
  if handler then handler(buf, r, now, ev) end
  version = version + 1
end

function M.run_ended(buf, reason)
  local r = records[buf]
  if not r then return end
  local open = r.turn ~= nil
  for _, span in ipairs(r.spans) do open = open or not span.to end
  if not open then return end
  local now = M.now()
  if r.turn then end_segment(r, now) end
  close_all(r, now)
  r.ends[#r.ends + 1] = { at = now, reason = reason or "error" }
  r.last = now
  r.turn = nil
  r.cache = nil
  version = version + 1
end

local function extras(buf, r, now)
  local ended = not running(buf)
  local stop = ended and (r.last or now) or now
  local wait
  if not ended and require("straps.attention").waiting(buf) then
    local open = wait_ms(buf) - r.last_wait
    if open > 0 then wait = { kind = "wait", from = now - open, to = now } end
  end
  local ends = r.ends
  local last_end = ends[#ends]
  local dangling = open_spans(r)(nil, #r.spans + 1) ~= nil
  if ended and dangling and not (last_end and last_end.at >= (r.last or 0)) then
    ends = vim.list_extend({}, ends)
    ends[#ends + 1] = { at = stop, reason = "error" }
  end
  return stop, wait, ends
end

local function live(buf, r, now)
  local stop, wait, ends = extras(buf, r, now)
  local spans = {}
  for _, span in ipairs(r.spans) do
    spans[#spans + 1] = span.to and span or setmetatable({ to = stop }, { __index = span })
  end
  if wait then spans[#spans + 1] = wait end
  return spans, ends
end

local RANK = { model = 2, tool = 3 }
local FAIL = "StrapsEyecandyFail"

function M.cells(buf, from, to, width, lane)
  local r = records[buf]
  local chars, groups, ranks = {}, {}, {}
  for i = 1, width do chars[i], ranks[i] = " ", 0 end
  local function result()
    local out = {}
    for i = 1, width do out[i] = { chars[i], groups[i], ranks[i] } end
    return out
  end
  if not r or width < 1 or to <= from then return result() end
  local key = from .. ":" .. to .. ":" .. width .. ":" .. lane .. ":" .. tostring(require("straps_eyecandy.config").values.colors)
  local still = not running(buf)
  if still and r.cache and r.cache.key == key then return r.cache.out end
  local stop, wait, ends = extras(buf, r, M.now())
  local scale = width / (to - from)
  local least = 1 / scale
  local floor, max, min = math.floor, math.max, math.min
  local function paint(span_from, span_to, char, group, rank, failed)
    if span_to < from or span_from > to then return end
    local first = max(1, min(width, floor((span_from - from) * scale) + 1))
    local last = max(1, min(width, floor((span_to - from) * scale) + 1))
    if failed and span_to - span_from < least then
      if ranks[first] < 5 then chars[first], groups[first], ranks[first] = "╳", FAIL, 5 end
      return
    end
    for i = first, last do
      if rank > ranks[i] then chars[i], groups[i], ranks[i] = char, group, rank end
    end
    if failed and ranks[last] < 5 then chars[last], groups[last], ranks[last] = "╳", FAIL, 5 end
  end
  local tool_group = highlights.tool
  for _, span in ipairs(r.spans) do
    local kind = span.kind
    local span_to = span.to or stop
    if kind == "model" then
      paint(span.from, span_to, "█", lane, 2, false)
    elseif kind == "wait" then
      paint(span.from, span_to, "░", "StrapsEyecandyWait", 4, false)
    else
      paint(span.from, span_to, "▆", tool_group(span.name or "") or lane, 3, span.failed)
    end
  end
  if wait then paint(wait.from, wait.to, "░", "StrapsEyecandyWait", 4, false) end
  for _, finish in ipairs(ends) do
    if finish.at >= from and finish.at <= to then
      local i = min(width, max(1, min(width, floor((finish.at - from) * scale) + 1)) + 1)
      if ranks[i] == 0 then
        chars[i], ranks[i] = "⟧", 1
        groups[i] = finish.reason == "ok" and "StrapsEyecandyEndOk" or finish.reason == "cancelled" and "StrapsEyecandyMuted" or FAIL
      end
    end
  end
  local out = result()
  r.cache = still and { key = key, out = out } or nil
  return out
end

M.REASONS = { ok = "done", cancelled = "stopped", error = "error", max_turns = "turn limit", stalled = "stalled", blank = "blank",
  truncated = "cut off", refused = "refused" }

local function seconds(ms)
  ms = math.max(0, ms or 0) / 1000
  if ms >= 3600 then return ("%dh%02dm"):format(ms / 3600, (ms % 3600) / 60) end
  if ms >= 60 then return ("%dm%02ds"):format(ms / 60, ms % 60) end
  return ("%ds"):format(ms)
end

function M.no_timing()
  local hook = require("straps.registry").get("hook.on_progress")
  if not hook then return "no timing: hook removed" end
  if not received and hook.source ~= require("straps_eyecandy.statusline").SOURCE then return "no timing: hook skips" end
  return "no timing recorded in this Neovim"
end

function M.state(buf)
  local r = records[buf]
  if not r then return M.no_timing() end
  local now = M.now()
  if running(buf) then
    if require("straps.attention").waiting(buf) then
      local open = wait_ms(buf) - r.last_wait
      return "waiting on you " .. seconds(r.wait_from and (now - r.wait_from) or open)
    end
    local _, open = open_spans(r)(nil, #r.spans + 1)
    if open then
      local word = open.kind == "model" and "thinking" or open.name or "tool"
      return word .. " " .. seconds(now - open.from)
    end
    return "running"
  end
  local stop, _, ends = extras(buf, r, now)
  local last = ends[#ends]
  local total = stop - (r.run_from or r.first or now)
  if not last then return "idle" end
  return (M.REASONS[last.reason] or last.reason) .. " " .. seconds(total)
end

function M.span_at(buf, from, to, width, col)
  local r = records[buf]
  if not r or width < 1 or to <= from then return end
  local spans = live(buf, r, M.now())
  local scale = width / (to - from)
  local best, rank
  if col < 1 or col > width then return end
  for _, span in ipairs(spans) do
    local first = math.floor((span.from - from) * scale) + 1
    local last = math.floor((span.to - from) * scale) + 1
    if first <= col and col <= last then
      local base = span.kind == "wait" and 1 or RANK[span.kind] or 0
      local short = span.to - span.from < 1 / scale
      if span.failed and col == (short and first or last) then base = 5 end
      local value = base * 2 + (span.mark and 1 or 0)
      if not rank or value > rank then best, rank = span, value end
    end
  end
  return best
end

function M.mark_row(buf, mark)
  if not mark or not api.nvim_buf_is_valid(buf) then return end
  local pos = api.nvim_buf_get_extmark_by_id(buf, ns, mark, { details = true })
  if not pos[1] or (pos[3] and pos[3].invalid) then return end
  return pos[1]
end

local STEPS = { 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200 }

function M.extent(bufs)
  local from, to, active
  for _, buf in ipairs(bufs) do
    local r = records[buf]
    if r and r.first then
      from = math.min(from or r.first, r.first)
      to = math.max(to or r.last, r.last)
      active = active or running(buf)
    end
  end
  if not from then return end
  if active then to = M.now() end
  return from, math.max(to, from + 1000), active
end

function M.axis(from, to, width)
  local line = {}
  for i = 1, width do line[i] = " " end
  if width < 1 or to <= from then return table.concat(line) end
  local span = (to - from) / 1000
  local step = STEPS[#STEPS]
  for _, value in ipairs(STEPS) do
    if width * value / span >= 8 then step = value break end
  end
  local t, free = 0, 1
  while t <= span do
    local col = math.floor(t / span * width) + 1
    local text = "│" .. seconds(t * 1000)
    local length = vim.fn.strchars(text)
    if col >= free and col + length - 1 <= width then
      for i = 0, length - 1 do line[col + i] = vim.fn.strcharpart(text, i, 1) end
      free = col + length + 1
    end
    t = t + step
  end
  return table.concat(line)
end

local function fit(text, width)
  if vim.fn.strdisplaywidth(text) <= width then return text .. (" "):rep(width - vim.fn.strdisplaywidth(text)) end
  local out = vim.fn.strcharpart(text, 0, math.max(0, width - 1))
  while vim.fn.strdisplaywidth(out) > width - 1 and out ~= "" do out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1) end
  return out .. "…" .. (" "):rep(width - vim.fn.strdisplaywidth(out) - 1)
end
M.fit = fit

local function fit_state(text, width)
  local word, duration = text:match("^(.-) (%d+[hms]%d*[ms]?)$")
  if not word or vim.fn.strdisplaywidth(text) <= width then return fit(text, width) end
  return fit(word, width - #duration - 1) .. " " .. duration
end

local function fit_unseen(text, count, width)
  if not count or count == 0 then return fit_state(text, width) end
  local prefix = "+" .. count .. " "
  local room = math.max(1, width - #prefix)
  local word = text:match("^(.-) %d+[hms]%d*[ms]?$")
  if word and vim.fn.strdisplaywidth(text) > room then text = word end
  return prefix .. fit(text, room)
end

function M.draw(buf, lanes, width, shown, unseen)
  local label = math.min(M.LABEL, math.max(8, math.floor(width / 4)))
  local state = math.min(24, math.max(10, math.floor(width / 5)))
  local bars = math.max(1, width - label - state - 2)
  local bufs = {}
  for _, lane in ipairs(lanes) do bufs[#bufs + 1] = lane.buf end
  local from, to, active = M.extent(bufs)
  if shown and shown[1] > #lanes + 1 then shown = { 1, shown[2] - shown[1] + 1 } end
  if from and not active then to = to + 2 * (to - from) / math.max(1, bars - 2) end
  local lines, marks, layout = {}, {}, { label = label, bars = bars, from = from, to = to, rows = {} }
  lines[1] = (" "):rep(label + 1) .. (from and M.axis(from, to, bars) or fit(M.no_timing(), bars))
  marks[#marks + 1] = { 0, 0, #lines[1], "StrapsEyecandyMuted" }
  for _, lane in ipairs(lanes) do
    local group = highlights.lane(session.lane(lane.buf))
    local name = (" "):rep(math.min(lane.depth, 3)) .. "⟦ " .. session.name(lane.buf)
    local head = fit(name, label - 2) .. " ⟧"
    local row = { head, " " }
    local row_marks = { { 0, #head, group } }
    local at = #head + 1
    local visible = not shown or (#lines + 1 >= shown[1] and #lines + 1 <= shown[2])
    local cells = from and visible and M.cells(lane.buf, from, to, bars, group) or {}
    for i = 1, bars do
      local c = cells[i] or { " " }
      row[#row + 1] = c[1]
      local prev = row_marks[#row_marks]
      if c[2] and prev and prev[3] == c[2] and prev[2] == at then prev[2] = at + #c[1]
      elseif c[2] then row_marks[#row_marks + 1] = { at, at + #c[1], c[2] } end
      at = at + #c[1]
    end
    local tail = " " .. fit(fit_unseen(M.state(lane.buf), unseen and unseen[lane.buf], state), state)
    row[#row + 1] = tail
    row_marks[#row_marks + 1] = { at, at + #tail, "StrapsEyecandyMuted" }
    lines[#lines + 1] = table.concat(row)
    for _, mark in ipairs(row_marks) do marks[#marks + 1] = { #lines - 1, mark[1], mark[2], mark[3] } end
    layout.rows[#lines] = lane.buf
  end
  local drawn = vim.b[buf].straps_eyecandy_drawn
  local parts = { table.concat(lines, "\n") }
  for i, mark in ipairs(marks) do parts[i + 1] = mark[1] .. "," .. mark[2] .. "," .. mark[3] .. "," .. mark[4] end
  local signature = table.concat(parts, "|")
  if drawn == signature then return layout end
  vim.b[buf].straps_eyecandy_drawn = signature
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  api.nvim_buf_clear_namespace(buf, draw_ns, 0, -1)
  for _, mark in ipairs(marks) do
    pcall(api.nvim_buf_set_extmark, buf, draw_ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  return layout
end

return M
