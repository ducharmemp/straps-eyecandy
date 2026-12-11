local highlights = require("straps_eyecandy.highlights")
local config = require("straps_eyecandy.config")
local session = require("straps_eyecandy.session")
local M = { IDLE_MS = 30000, SAG_MS = 8000, FLASH_MS = 600, STRAIN_MS = 5000, STRAIN_FULL_MS = 30000, PULL_MS = 400,
  WIN_MS = 2000, SNAP_MS = 500 }
local api = vim.api
local picks, clocks, flashes, sags = {}, {}, {}, {}
local idle = {}
local tugs, wins = {}, {}
local slacks, snaps = {}, {}

local moods = {
  { after = 0, label = "Cinch", speed = 1, reach = 0.26 },
  { after = 15000, label = "Cinch?", speed = 1.3, reach = 0.3 },
  { after = 30000, label = "CINCH?!", speed = 1.8, reach = 0.36 },
  { after = 60000, label = "Cinch zzz", speed = 0.2, reach = 0.08 },
}

local winners = { y = "cinch", a = "cinch", d = "cinch", p = "cinch", l = "cinch", n = "you" }

function M.now()
  return vim.uv.hrtime() / 1e6
end

function M.choose(names)
  return names[vim.fn.rand() % #names + 1]
end

function M.enabled()
  return config.values.headers and config.values.animate
end

local function starts_exchange(buf, block)
  local lines = api.nvim_buf_get_lines(buf, block.marker_lnum - 1, block.last_lnum, false)
  if not lines[1] then return false end
  lines[1] = lines[1]:gsub("^%%%%%[straps:.-%]%%%% ?", "")
  local text = table.concat(lines, "\n")
  return text:find("%S") ~= nil and require("straps.state").notice_of(text) == nil
end

function M.analyze(buf)
  local exchanges = {}
  local current
  local function begin()
    current = { index = #exchanges + 1, finished = 0, failures = {}, calls = {}, open = {} }
    exchanges[current.index] = current
  end
  for _, block in ipairs(require("straps.state").list_blocks(buf)) do
    local attrs = block.attrs or {}
    if block.kind == "user" then
      if starts_exchange(buf, block) then begin() end
    elseif block.kind ~= "system" and not current then
      begin()
    end
    if current and block.kind ~= "system" then
      local body = api.nvim_buf_get_lines(buf, block.first_lnum - 1, block.last_lnum, false)
      current.quiet = block.kind == "assistant" and not table.concat(body):find("%S")
    end
    if block.kind == "assistant" then
      current.header = block.marker_lnum
    elseif block.kind == "tool_use" and type(attrs.id) == "string" then
      current.calls[attrs.id], current.open[attrs.id] = attrs.name or "tool", true
    elseif block.kind == "tool_result" and type(attrs.id) == "string" then
      local name = current.calls[attrs.id]
      current.open[attrs.id] = nil
      current.finished = current.finished + 1
      if attrs.is_error == true or type(attrs.exit) == "number" and attrs.exit ~= 0 then
        current.failures[#current.failures + 1] = { name = name, sewn = false }
      else
        for _, failure in ipairs(current.failures) do
          if failure.name == name then failure.sewn = true end
        end
      end
    end
  end
  for _, exchange in ipairs(exchanges) do
    exchange.last = exchange == current
  end
  return exchanges
end

local function running_children(buf)
  return vim.tbl_filter(function(other) return vim.b[other].straps_parent == buf end, require("straps.loop").running_sessions())
end

function M.advance(buf, exchange)
  local now = M.now()
  local clock = clocks[buf] or { elapsed = {}, at = now }
  local waiting = session.needs_permission(buf) or session.needs_answer(buf)
  local elapsed = {}
  for id in pairs(exchange.open) do
    elapsed[id] = clock.elapsed[id] and clock.elapsed[id] + (waiting and 0 or now - clock.at) or 0
  end
  clocks[buf] = { elapsed = elapsed, at = now }
end

local function strain_ms(buf, exchange)
  local longest = 0
  for id, ms in pairs(clocks[buf] and clocks[buf].elapsed or {}) do
    if exchange.open[id] then longest = math.max(longest, ms) end
  end
  return longest
end

local function pick(buf, key, names)
  picks[buf] = picks[buf] or {}
  local set = table.concat(names, ",")
  local kept = picks[buf][key]
  if not kept or kept.set ~= set then
    kept = { set = set, name = #names > 0 and M.choose(names) or nil }
    picks[buf][key] = kept
  end
  return kept.name
end

function M.on_screen(buf)
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_buf(win) == buf then return true end
  end
  return false
end

local function slack_of(buf, exchange, live, base)
  local slack = live and exchange.quiet and pick(buf, exchange.index .. "/thinking", { base or "slack", base and "slack" }) == "slack"
  if slacks[buf] and not slack then snaps[buf] = M.now() end
  slacks[buf] = slack or nil
  if snaps[buf] and (slack or M.now() - snaps[buf] >= M.SNAP_MS) then snaps[buf] = nil end
  if not slack and not snaps[buf] then return end
  if M.on_screen(buf) then require("straps_eyecandy.ticker").smooth.wake() end
  return slack and "slack" or "snap"
end

function M.of_header(buf, exchange)
  if not M.enabled() then return end
  local live = exchange.last and session.running(buf)
  local strain = live and strain_ms(buf, exchange) or 0
  local children = exchange.last and running_children(buf) or {}
  local names = {}
  if exchange.finished > 0 then names[#names + 1] = "ratchet" end
  if strain >= M.STRAIN_MS then names[#names + 1] = "strain" end
  if #exchange.failures > 0 then names[#names + 1] = "stitches" end
  if #children > 0 then names[#names + 1] = "braid" end
  local name = pick(buf, exchange.index, names)
  local springy = exchange.last and slack_of(buf, exchange, live, name) or nil
  local flashing = exchange.last and not live and flashes[buf] ~= nil and M.now() - flashes[buf] < M.FLASH_MS
  return {
    name = springy or name,
    smooth = springy ~= nil,
    snapped = snaps[buf] and M.now() - snaps[buf] or 0,
    unbuckled = live,
    flashing = flashing,
    finished = exchange.finished, failures = exchange.failures, children = children,
    heat = math.min(1, math.max(0, (strain - M.STRAIN_MS) / (M.STRAIN_FULL_MS - M.STRAIN_MS))),
  }
end

local function draft_empty(buf)
  return vim.trim(require("straps.state").draft_text(buf) or "") == ""
end

local function can_sag(buf)
  return M.enabled() and session.is(buf) and #vim.fn.win_findbuf(buf) > 0 and not session.running(buf) and draft_empty(buf)
end

local function tug_of(buf)
  local now = M.now()
  local tug = tugs[buf] or { since = now, at = now, phase = 0, position = 0.5 }
  tugs[buf] = tug
  local mood = moods[1]
  for _, other in ipairs(moods) do
    if now - tug.since >= other.after then mood = other end
  end
  tug.phase = tug.phase + (now - tug.at) / 1000 * mood.speed
  tug.at = now
  tug.position = 0.5 + mood.reach * (math.sin(tug.phase * 1.26) + 0.25 * math.sin(tug.phase * 3.1)) / 1.25
  local label = mood.label
  local napping = mood == moods[#moods]
  if napping then
    local z = 1 + math.floor(now / 600) % 3
    label = "Cinch " .. ("z"):rep(z) .. (" "):rep(3 - z)
  end
  return { name = "tug", position = tug.position, label = label, napping = napping }
end

local function win_of(buf)
  local win = wins[buf]
  local since = win and M.now() - win.at
  if not win or since >= M.WIN_MS then
    wins[buf] = nil
    return
  end
  local progress = math.min(1, since / M.PULL_MS)
  local goal = win.winner == "cinch" and 1 or 0
  return {
    name = "tug",
    position = win.from + (goal - win.from) * (1 - (1 - progress) ^ 3),
    label = win.winner == "you" and progress == 1 and "ɥɔuᴉƆ" or "Cinch",
  }
end

function M.answered(buf, spec, index)
  local key
  for _, choice in ipairs(type(spec) == "table" and spec.choices or {}) do
    if choice.index == index then key = choice.key end
  end
  local winner = winners[key]
  local seen = {}
  while type(buf) == "number" and api.nvim_buf_is_valid(buf) and not seen[buf] do
    seen[buf] = true
    wins[buf] = winner and { winner = winner, at = M.now(), from = tugs[buf] and tugs[buf].position or 0.5 }
    tugs[buf] = nil
    buf = vim.b[buf].straps_parent
  end
  require("straps_eyecandy.ticker").smooth.wake()
end


function M.of_draft(buf)
  if not M.enabled() then return end
  local asked = session.needs_permission(buf)
  if not asked then tugs[buf] = nil end
  local names = {}
  if asked then names[#names + 1] = "tug" end
  if sags[buf] and can_sag(buf) then names[#names + 1] = "sag" end
  local name = pick(buf, "draft", names)
  local tug = win_of(buf) or name == "tug" and tug_of(buf)
  if tug then
    if not tug.napping and M.on_screen(buf) then require("straps_eyecandy.ticker").smooth.wake() end
    return tug
  end
  return { name = name, depth = sags[buf] and math.min(1, (M.now() - sags[buf]) / M.SAG_MS) or 0 }
end

local function frame_number()
  return math.floor(M.now() / require("straps_eyecandy.ticker").INTERVAL)
end

local draw = {}

function draw.ratchet(cells, effect)
  for notch = 1, effect.finished do
    local cell = cells[notch * 2]
    if cell then cell[1] = "╪" end
  end
end

function draw.strain(cells, effect)
  local at = frame_number()
  local group = highlights.gradient("Heat", 1 + math.floor(effect.heat * (highlights.STEPS - 1) + 0.5))
  for i = 2, #cells do
    cells[i][2] = group
    local noise = math.sin(i * 12.9898 + at * 78.233) * 43758.5453 % 1
    if noise < 0.15 + 0.35 * effect.heat then cells[i][1] = "≈" end
  end
end

function draw.stitches(cells, effect)
  local room, shown = #cells - 1, {}
  for _, sewn in ipairs({ false, true }) do
    for i = #effect.failures, 1, -1 do
      local width = sewn and 4 or 6
      if effect.failures[i].sewn == sewn and width <= room then
        shown[i] = true
        room = room - width
      end
    end
  end
  local at = 3
  for i, failure in ipairs(effect.failures) do
    if shown[i] then
      local marks = failure.sewn and { "╫", "╫" } or { "╳", " ", " ", "╳" }
      for n, mark in ipairs(marks) do
        local group = failure.sewn and cells[at + n - 1][2] or highlights.gradient("Heat", highlights.STEPS)
        cells[at + n - 1] = { mark, group }
      end
      at = at + #marks + 2
    end
  end
end

function draw.braid(cells, effect)
  local strands, weave = highlights.strands(), { "═", "╳", "═", "─" }
  local shift = math.floor(frame_number() / 2)
  for i = 2, #cells do
    local at = i + shift
    local strand = (math.floor(at / #weave) % #effect.children) % #strands + 1
    cells[i] = { weave[at % #weave + 1], strands[strand] }
  end
end

function draw.sag(cells, effect)
  local levels = { "━", "▂", "▁" }
  for i, cell in ipairs(cells) do
    local middle = 1 - math.abs(2 * i - #cells - 1) / math.max(1, #cells)
    cell[1] = levels[1 + math.floor(middle * effect.depth * 2 + 0.5)]
  end
end

local function lift(cell, height, least)
  cell[1] = height > least and "▔" or height < -least and "▁" or cell[1]
end

function draw.slack(cells)
  local seconds = M.now() / 1000
  for i, cell in ipairs(cells) do
    local loose = math.min(1, (i - 1) / 4, (#cells - i) / 4)
    lift(cell, loose * math.sin(i * 0.5 - seconds * 5), 0.45)
  end
end

function draw.snap(cells, effect)
  local strength = math.exp(-effect.snapped / 180) * math.cos(effect.snapped * math.pi * 2 / 160)
  for i, cell in ipairs(cells) do
    lift(cell, strength * math.sin(math.pi * (i - 1) / math.max(1, #cells - 1)), 0.25)
  end
end

function M.draw(cells, effect)
  if effect and draw[effect.name] then draw[effect.name](cells, effect) end
  return cells
end

function M.tug(effect, width)
  local you, cinch = "⟦ you ⟧", "⟦ " .. effect.label .. " ⟧"
  local room = width - vim.fn.strdisplaywidth(you .. cinch) - 1
  local left = math.floor(room * effect.position + 0.5)
  local out = { { you, highlights.gradient("You", 1) } }
  vim.list_extend(out, highlights.strap("You", left, "━"))
  out[#out + 1] = { "◆", "StrapsEyecandyMarkText" }
  vim.list_extend(out, highlights.strap("Cinch", room - left, "═"))
  out[#out + 1] = { cinch, highlights.gradient("Cinch", highlights.STEPS) }
  return out
end

function M.moving()
  if not M.enabled() then return false end
  if #require("straps.loop").running_sessions() > 0 then return true end
  local now = M.now()
  for _, at in pairs(flashes) do
    if now - at < M.FLASH_MS then return true end
  end
  for buf, at in pairs(sags) do
    if now - at < M.SAG_MS and can_sag(buf) then return true end
  end
  return false
end

local function cancel_idle(buf)
  local timer = idle[buf]
  idle[buf] = nil
  if timer then
    timer:stop()
    timer:close()
  end
end

function M.idle_timers()
  return vim.tbl_count(idle)
end

function M.start_idle(buf)
  cancel_idle(buf)
  if can_sag(buf) and sags[buf] then return end
  sags[buf] = nil
  if not can_sag(buf) then return end
  local timer = vim.uv.new_timer()
  idle[buf] = timer
  timer:start(M.IDLE_MS, 0, vim.schedule_wrap(function()
    if idle[buf] ~= timer then return end
    cancel_idle(buf)
    if not can_sag(buf) then return end
    sags[buf] = M.now()
    require("straps_eyecandy.ticker").wake()
  end))
end

function M.clear_idle(buf)
  cancel_idle(buf)
  sags[buf] = nil
end

function M.run_started(buf)
  M.clear_idle(buf)
  flashes[buf], clocks[buf], wins[buf], tugs[buf] = nil, nil, nil, nil
  slacks[buf], snaps[buf] = nil, nil
  if picks[buf] then picks[buf].draft = nil end
end

function M.run_ended(buf)
  flashes[buf] = M.now()
  M.start_idle(buf)
end

function M.forget(buf)
  M.clear_idle(buf)
  picks[buf], clocks[buf], flashes[buf], wins[buf], tugs[buf] = nil, nil, nil, nil, nil
  slacks[buf], snaps[buf] = nil, nil
end

return M
