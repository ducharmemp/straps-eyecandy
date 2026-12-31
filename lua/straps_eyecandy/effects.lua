local highlights = require("straps_eyecandy.highlights")
local config = require("straps_eyecandy.config")
local session = require("straps_eyecandy.session")
local tint = require("straps_eyecandy.tint")
local M = { IDLE_MS = 30000, SAG_MS = 8000, FLASH_MS = 600, STRAIN_MS = 5000, STRAIN_FULL_MS = 30000, PULL_MS = 400,
  WIN_MS = 2000, SNAP_MS = 1000 }
local api = vim.api
local picks, clocks, flashes, sags = {}, {}, {}, {}
local idle = {}
local tugs, wins = {}, {}
local slacks, snaps = {}, {}

local moods = {
  { after = 0, label = "Cinch", speed = 1, reach = 0.26 },
  { after = 15000, label = "Cinch ♪", speed = 0.8, reach = 0.16 },
  { after = 60000, label = "Cinch zzz", speed = 0.2, reach = 0.08 },
}

local outcomes = { y = "yes", a = "yes", d = "yes", p = "yes", l = "yes", n = "no" }
local knots = { yes = "⟦◆⟧", no = "⋈" }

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
  for _, line in ipairs(lines) do
    if line:find("%S") then return require("straps.state").notice_of(line) == nil end
  end
  return false
end

local function blank(buf, block)
  for _, line in ipairs(api.nvim_buf_get_lines(buf, block.first_lnum - 1, block.last_lnum, false)) do
    if line:find("%S") then return false end
  end
  return true
end

function M.analyze(buf)
  local exchanges, final = {}, {}
  local current
  local function begin()
    current = { index = #exchanges + 1, results = {}, rows = {}, calls = {}, open = {} }
    exchanges[current.index] = current
  end
  for _, block in ipairs(require("straps.state").list_blocks(buf)) do
    local attrs = block.attrs or {}
    if block.kind == "user" then
      if starts_exchange(buf, block) then begin() end
    elseif block.kind ~= "system" and not current then
      begin()
    end
    if current and block.kind ~= "system" then final[current] = block end
    if block.kind == "assistant" then
      current.header = block.marker_lnum
      current.rows[#current.rows + 1] = block.marker_lnum
    elseif block.kind == "tool_use" and type(attrs.id) == "string" then
      current.calls[attrs.id], current.open[attrs.id] = attrs.name or "tool", block.marker_lnum
    elseif block.kind == "tool_result" and type(attrs.id) == "string" then
      local name = current.calls[attrs.id]
      current.open[attrs.id] = nil
      local state = "ok"
      if session.failed(attrs) then
        state = "failed"
      else
        for _, result in ipairs(current.results) do
          if result.name == name and result.state == "failed" then result.state = "sewn" end
        end
      end
      current.results[#current.results + 1] = { id = attrs.id, name = name, state = state }
    end
  end
  for _, exchange in ipairs(exchanges) do
    local block = final[exchange]
    exchange.waiting = block.kind == "user" or block.kind == "tool_result" or block.kind == "assistant" and blank(buf, block)
    exchange.last = exchange == current
    exchange.quiet = exchange.waiting and next(exchange.open) == nil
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

local function slack_of(buf, exchange, live, base, wide)
  local slack = live and exchange.quiet and pick(buf, exchange.index .. "/thinking", { base or "slack", base and "slack" }) == "slack"
  if slacks[buf] and not slack then snaps[buf] = M.now() end
  slacks[buf] = slack or nil
  if snaps[buf] and (slack or M.now() - snaps[buf] >= M.SNAP_MS) then snaps[buf] = nil end
  if not slack and not snaps[buf] then return end
  if wide and M.on_screen(buf) then require("straps_eyecandy.ticker").smooth.wake() end
  return slack and "slack" or "snap"
end

local function strands_of()
  local strands, colors = highlights.strands()
  return strands, #colors == #strands and highlights.colorful() and colors or nil
end

function M.of_header(buf, exchange, wide)
  if not M.enabled() then return { results = exchange.results } end
  local live = exchange.last and session.running(buf)
  local strain = live and strain_ms(buf, exchange) or 0
  local children = exchange.last and running_children(buf) or {}
  local names = {}
  if strain >= M.STRAIN_MS then names[#names + 1] = "strain" end
  if #children > 0 then names[#names + 1] = "braid" end
  local name = pick(buf, exchange.index, names)
  local springy = exchange.last and slack_of(buf, exchange, live, name, wide) or nil
  local fade = 0
  if exchange.last and not live and flashes[buf] then fade = math.max(0, math.min(1, 1 - (M.now() - flashes[buf]) / M.FLASH_MS)) ^ 2 end
  local strands, strand_colors
  if name == "braid" then strands, strand_colors = strands_of() end
  local quick = name == "strain" or strand_colors ~= nil or highlights.colorful() and fade > 0
  if wide and quick and M.on_screen(buf) then require("straps_eyecandy.ticker").smooth.wake() end
  return {
    name = springy or name,
    smooth = springy ~= nil or quick,
    snapped = snaps[buf] and M.now() - snaps[buf] or 0,
    unbuckled = live,
    fade = fade,
    results = exchange.results, children = children, strands = strands, strand_colors = strand_colors,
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
  return {
    name = "tug",
    position = win.from + (0.5 - win.from) * (1 - (1 - progress) ^ 3),
    label = "Cinch",
    knot = progress == 1 and knots[win.outcome] or nil,
  }
end

function M.answered(buf, spec, index)
  local key
  for _, choice in ipairs(type(spec) == "table" and spec.choices or {}) do
    if choice.index == index then key = choice.key end
  end
  local outcome = outcomes[key]
  if outcome == "no" and M.on_denied then M.on_denied(buf, spec.name) end
  local seen = {}
  while type(buf) == "number" and api.nvim_buf_is_valid(buf) and not seen[buf] do
    seen[buf] = true
    wins[buf] = outcome and { outcome = outcome, at = M.now(), from = tugs[buf] and tugs[buf].position or 0.5 }
    tugs[buf] = nil
    buf = vim.b[buf].straps_parent
  end
  require("straps_eyecandy.ticker").smooth.wake()
end

function M.of_draft(buf, exchange)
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
  if exchange and not exchange.header and not asked then
    local springy = slack_of(buf, exchange, exchange.last and session.running(buf), nil, true)
    if springy then return { name = springy, smooth = true, snapped = snaps[buf] and M.now() - snaps[buf] or 0 } end
  end
  return { name = name, depth = sags[buf] and math.min(1, (M.now() - sags[buf]) / M.SAG_MS) or 0 }
end

local draw = {}

local shapes = { ok = { "╪" }, sewn = { "╫", "╫" }, failed = { "╳", " ", " ", "╳" } }

local function fitting(results, room)
  local kept, used = {}, 0
  for i, result in ipairs(results) do
    kept[i] = result.state
    used = used + #shapes[result.state] + 1
  end
  for _, state in ipairs({ "ok", "sewn" }) do
    for i = 1, #results do
      if used <= room then break end
      if kept[i] == state then
        kept[i] = false
        used = used - #shapes[state] - 1
      end
    end
  end
  return kept, used <= room
end

function M.failure_count(results)
  local failed = #vim.tbl_filter(function(result) return result.state == "failed" end, results or {})
  return failed > 0 and "╳" .. failed or ""
end

local function draw_results(cells, results, plain, room)
  local torn = highlights.gradient("Heat", highlights.STEPS)
  local kept, fits = fitting(results, room)
  if not fits then
    for i, char in ipairs(vim.fn.split(M.failure_count(results), "\\zs")) do
      if cells[i + 1] then cells[i + 1] = { char, torn } end
    end
    return
  end
  local at = 2
  for i = 1, #results do
    if kept[i] then
      for _, char in ipairs(shapes[kept[i]]) do
        cells[at] = { char, kept[i] == "failed" and torn or plain[at][2] }
        at = at + 1
      end
      if cells[at] then cells[at] = plain[at] end
      at = at + 1
    end
  end
end

local function noise(i, at)
  return math.sin(i * 12.9898 + at * 78.233) * 43758.5453 % 1
end

function draw.strain(cells, effect)
  local frames = M.now() / require("straps_eyecandy.ticker").INTERVAL
  local at, part = math.floor(frames), frames % 1
  local blend = part * part * (3 - 2 * part)
  local limit = 0.15 + 0.35 * effect.heat
  local group, hot = highlights.fine("Heat", effect.heat), highlights.fine_color("Heat", effect.heat)
  for i = 2, #cells do
    local value = noise(i, at)
    value = value + (noise(i, at + 1) - value) * blend
    if value < limit then cells[i][1] = "≈" end
    cells[i][2] = tint.shaded(group, hot, 0.8 * math.max(0, 1 - math.abs(value - limit) / 0.12))
  end
end

function draw.braid(cells, effect)
  local strands, colors, weave = effect.strands, effect.strand_colors, { "═", "╳", "═", "─" }
  local turns = M.now() / (2 * require("straps_eyecandy.ticker").INTERVAL)
  local shift, part = math.floor(turns), turns % 1
  local function strand(at) return math.floor(at / #weave) % #effect.children % #strands + 1 end
  for i = 2, #cells do
    local at = i + shift
    local cell, from = cells[i], strand(at)
    cell[1], cell[2] = weave[at % #weave + 1], strands[from]
    if colors then
      local color = highlights.mix(colors[from], colors[strand(at + 1)], part)
      cell[2] = tint.group(tint.toward(color, 0.6 * math.cos(2 * math.pi * (i + turns) / #weave)))
    end
  end
end

function draw.sag(cells, effect)
  local levels = { "━", "▃", "▂", "▁" }
  for i, cell in ipairs(cells) do
    local middle = 1 - math.abs(2 * i - #cells - 1) / math.max(1, #cells)
    cell[1] = levels[1 + math.floor(middle * effect.depth * (#levels - 1) + 0.5)]
    cell[2] = tint.shaded(cell[2], cell[3], -0.6 * middle * effect.depth)
  end
end

local function lift(cell, height, least)
  cell[1] = height > least and "▔" or height < -least and "▁" or cell[1]
  cell[2] = tint.shaded(cell[2], cell[3], height)
end

function draw.slack(cells)
  local seconds = M.now() / 1000
  for i, cell in ipairs(cells) do
    local loose = math.min(1, (i - 1) / 4, (#cells - i) / 4)
    lift(cell, loose * math.sin(i * 0.5 - seconds * 5), 0.45)
  end
end

function draw.snap(cells, effect)
  local strength = math.exp(-effect.snapped / 360) * math.cos(effect.snapped * math.pi * 2 / 320)
  for i, cell in ipairs(cells) do
    lift(cell, strength * math.sin(math.pi * (i - 1) / math.max(1, #cells - 1)), 0.25)
  end
end

function M.draw(cells, effect, room)
  local marked = effect and effect.results and #effect.results > 0
  local plain = {}
  if marked then
    for i, cell in ipairs(cells) do plain[i] = { cell[1], cell[2] } end
  end
  if effect and draw[effect.name] then draw[effect.name](cells, effect) end
  if marked then
    draw_results(cells, effect.results, plain, math.min(#cells, room or #cells) - 1)
  end
  return cells
end

function M.tug(effect, width)
  local you, cinch = "⟦ you ⟧", "⟦ " .. effect.label .. " ⟧"
  local knot = effect.knot or "◆"
  local room = width - vim.fn.strdisplaywidth(you .. cinch .. knot)
  local left = math.floor(room * effect.position + 0.5)
  local out = { { you, highlights.gradient("You", 1) } }
  vim.list_extend(out, highlights.fine_strap("You", left, "━"))
  out[#out + 1] = { knot, "StrapsEyecandyMarkText" }
  vim.list_extend(out, highlights.fine_strap("Cinch", room - left, "═"))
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
