local effects = require("straps_eyecandy.effects")
local headers = require("straps_eyecandy.headers")
local highlights = require("straps_eyecandy.highlights")
local layout = require("straps_eyecandy.critter_view")
local scenes = require("straps_eyecandy.critter_scenes")
local draw_children = require("straps_eyecandy.critter_children")
local session = require("straps_eyecandy.session")
local M = { SLEEP_MS = 30000, SHOCK_MS = 1300, SEW_MS = 2200, SHRUG_MS = 1800, CHEER_MS = 1800, GROW_MS = 450, SPARK_MS = 160,
  ALERT_MS = 300, MOVE_MS = 33, CRAWL_MS = 70, WORK_MS = 180, SLEEP_TICK_MS = 700, SOONEST_MS = 16 }
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace("straps_eyecandy_critter")
local COLUMNS_PER_SECOND, ROWS_PER_SECOND, STATUS_ROOM, LINES_UP = 70, 16, 9, 3
local CLICKS = { "<LeftMouse>", "<2-LeftMouse>" }
local actors, memories, analyses, attached, clicks, placed = {}, {}, {}, {}, {}, {}
local timer, home, alert_until, last_frame, home_buf
local generation = 0

local working = {
  Read = { "⟦•╸•⟧▤", "⟦•╸•⟧▥" }, Edit = { "⟦•╸•⟧╱▀", "⟦>╸<⟧━▄✦" }, Run = { "⟦•╺•⟧◜", "⟦•╺•⟧◝", "⟦•╺•⟧◞", "⟦•╺•⟧◟" },
  Agent = { "⟦•╹•⟧╯", "⟦•╹•⟧╮" },
}
working.Delete, working.Web = working.Edit, working.Read
local waiting = { "⟦•╸•⟧…", "⟦•╸•⟧‥" }
local acts = {
  tug = { "⟦>╸<⟧╯", "⟦•╸•⟧╯", "⟦>╸<⟧╯", "⟦•╺•⟧?" },
  shrug = { "╮⟦•╸•⟧╭", "╮⟦-╸-⟧╭" },
  shock = { "⟦°╹°⟧!", "⟦>╻<⟧!" },
  sew = { "⟦•╸•⟧╲", "⟦•╸•⟧╱", "⟦•╹•⟧─" },
  cheer = { "⟦^╹^⟧╯", "⟦^╹^⟧╮" },
  rest = { "⟦•╹•⟧", "⟦•╹•⟧", "⟦•╹•⟧", "⟦•╹•⟧", "⟦•╹•⟧", "⟦•╹•⟧", "⟦•╹•⟧", "⟦-╸-⟧" },
  sleep = { "⟦-╻-⟧ z  ", "⟦-╻-⟧ zz ", "⟦-╻-⟧ zzz" },
}
local LEVEL, STRETCHED, SPARKS = "⟦•╸•⟧", "⟦•╸•══⟧", { "✦", "·" }

function M.now()
  return vim.uv.hrtime() / 1e6
end

local function erase(actor)
  if actor.mark and api.nvim_buf_is_valid(actor.buf) then pcall(api.nvim_buf_del_extmark, actor.buf, ns, actor.mark) end
  actor.mark, actor.drawn = nil, nil
end

local function hide(actor)
  erase(actor)
  actor.row, actor.path, actor.spot, actor.spark, actor.name = nil, nil, nil, nil, nil
end

local function hide_all(keep_children)
  for key, actor in pairs(actors) do
    hide(actor)
    if actor.child and not keep_children then actors[key] = nil end
  end
end

local function draw(actor, view, text, group, row, col)
  local lnum = view.lines[row]
  if not lnum then return erase(actor) end
  local cell = col - view.left
  local drawn = table.concat({ view.buf, lnum, cell, text, group }, ":")
  if actor.buf ~= view.buf then erase(actor) end
  if actor.drawn ~= drawn then
    actor.mark = api.nvim_buf_set_extmark(view.buf, ns, lnum - 1, 0, { id = actor.mark, virt_text = { { text, group } },
      virt_text_win_col = cell, hl_mode = "combine", priority = 4000 })
  end
  actor.buf, actor.drawn, actor.row, actor.col, actor.width = view.buf, drawn, row, col, api.nvim_strwidth(text)
end

local function analysis(buf)
  local tick = api.nvim_buf_get_changedtick(buf)
  local hit = analyses[buf]
  if not hit or hit.tick ~= tick then
    local exchanges = effects.analyze(buf)
    hit = { tick = tick, exchange = exchanges[#exchanges], calls = {} }
    for id, lnum in pairs(hit.exchange and hit.exchange.open or {}) do
      hit.calls[#hit.calls + 1] = { id = id, lnum = lnum, name = hit.exchange.calls[id] }
    end
    table.sort(hit.calls, function(a, b) return a.lnum < b.lnum end)
    analyses[buf] = hit
  end
  return hit
end

local function react(memory, exchange, t, quiet)
  local shock, sew = memory.shock, memory.sew
  local index, results = exchange and exchange.index or 0, exchange and exchange.results or {}
  if memory.index ~= index or memory.done > #results then
    memory.done = memory.newest and index > memory.newest and 0 or #results
    memory.newest = math.max(memory.newest or 0, index)
    memory.index, memory.torn, memory.denied = index, {}, {}
  end
  for i = memory.done + 1, #results do
    local name, failed = results[i].name or "", results[i].state ~= "ok"
    if failed and (memory.denied[name] or 0) > 0 then
      memory.denied[name] = memory.denied[name] - 1
    elseif failed then
      memory.torn[name], memory.shock = true, t + M.SHOCK_MS
    elseif memory.torn[name] then
      memory.torn[name], memory.shock, memory.sew = nil, nil, t + M.SEW_MS
    end
  end
  memory.done = #results
  if quiet then memory.shock, memory.sew = shock, sew end
end

local function remember(buf, exchange, running, asked, t)
  local memory = memories[buf]
  if not memory then
    memory = { denied = {}, still = t, scene = {} }
    memories[buf] = memory
  end
  scenes.results(memory.scene, exchange, memory.newest, memory.done)
  react(memory, exchange, t)
  if running or asked then memory.still = nil else memory.still = memory.still or t end
  if running then memory.ran = true elseif memory.ran then
    memory.ran, memory.cheer = nil, vim.b[buf].straps_run_reason == "ok" and t + M.CHEER_MS or nil
    scenes.finish(memory.scene, memory.cheer)
  end
  return memory
end

local function widest(texts)
  local width = 0
  for _, text in ipairs(texts) do width = math.max(width, api.nvim_strwidth(text)) end
  return width
end

local function peek(view, memory, asked, beat)
  memory.hidden_from = math.min(memory.hidden_from or view.blocks, view.blocks)
  local fresh = view.blocks - memory.hidden_from
  if fresh <= 0 and not asked then return end
  local text = asked and "⟦•╺•⟧ ↓ needs you" or (beat % 6 < 1 and "⟦-╸-⟧" or "⟦•╹•⟧") .. " ↓ " .. fresh .. " new"
  for lnum = view.bottom, math.max(view.top, view.bottom - 6), -1 do
    local from, to = layout.free(view, lnum, api.nvim_strwidth(text))
    if from then return { name = "peek", lnum = lnum, x = to, text = text, clickable = true } end
  end
end

local function stand(view, name, header, reach, beat)
  local texts = acts[name]
  local from, to, up = layout.above(view, header, widest(texts), reach)
  if from then return { name = name, lnum = header, up = up, x = to, text = texts[beat % #texts + 1] } end
end

local function crawl(view, header, reach, t)
  local width, lnum = api.nvim_strwidth(STRETCHED), header
  local from, to, up = layout.above(view, header, width, reach)
  while not from and lnum > math.max(view.top, header - LINES_UP) do
    lnum = lnum - 1
    from, to = layout.free(view, lnum, width)
    if from then to, up = math.min(to, from + layout.PACING), 0 end
  end
  if not from then return end
  local span, step = math.max(1, to - from), math.floor(t / 240)
  return { name = "think", lnum = lnum, up = up, x = from + math.abs(step % (2 * span) - span), crawling = true,
    text = step % 2 == 0 and STRETCHED or LEVEL }
end

local function calls_with_room(view, calls)
  return api.nvim_win_call(view.win, function()
    local list = {}
    for _, call in ipairs(calls) do
      local folded = fn.foldclosed(call.lnum)
      local lnum = folded ~= -1 and folded or call.lnum
      local texts = working[highlights.family(call.name)] or waiting
      local width = widest(texts)
      local from = layout.free(view, lnum, width)
      if from then list[#list + 1] = { id = call.id, lnum = lnum, name = call.name, texts = texts, width = width, from = from } end
    end
    return list
  end)
end

local function work(view, calls, beat, t)
  calls = calls_with_room(view, calls)
  if #calls == 0 then return end
  local call = calls[math.floor(t / 1100) % #calls + 1]
  local texts, width, from = call.texts, call.width, call.from
  local reserved = from + STATUS_ROOM + width <= view.right and STATUS_ROOM or 1
  if from + reserved + width - 1 > view.right then reserved = 0 end
  return { name = "work", id = call.id, tool = call.name, lnum = call.lnum, x = from + reserved, text = texts[beat % #texts + 1] }
end

local function header_line(view, exchange)
  return exchange and view.rows[exchange.header] and exchange.header or view.draft
end

local function choose(view, found, t)
  local buf, exchange = view.buf, found.exchange
  local running, asked = session.running(buf), session.needs_permission(buf)
  local memory = remember(buf, exchange, running, asked, t)
  scenes.update(memory.scene, running, asked, found.calls, t)
  local beat = math.floor(t / M.WORK_MS)
  if view.draft and not view.rows[view.draft] and view.bottom < view.draft then return peek(view, memory, asked, beat) end
  memory.hidden_from = view.blocks
  local reach = math.min(headers.WIDEST, view.right - view.left + 1)
  local header = header_line(view, exchange)
  local header_reach = header == view.draft and reach or headers.WIDTH
  if asked then return view.draft and stand(view, "tug", view.draft, reach, beat) end
  for _, name in ipairs({ "shrug", "shock", "sew" }) do
    if header and memory[name] and t < memory[name] then return stand(view, name, header, header_reach, beat) end
  end
  if running and #found.calls > 0 then
    local spot = work(view, found.calls, beat, t)
    if spot then return spot end
  end
  if running then return header and crawl(view, header, header_reach, t) end
  if not view.draft then return end
  if memory.cheer and t < memory.cheer then return stand(view, "cheer", view.draft, reach, beat) end
  if memory.still and t - memory.still > M.SLEEP_MS then return stand(view, "sleep", view.draft, reach, math.floor(t / M.SLEEP_TICK_MS)) end
  return stand(view, "rest", view.draft, reach, beat)
end

local function route(view, actor, spot, width)
  local row, goal = layout.row(view, actor.spot), layout.row(view, spot)
  if not row or not goal then return end
  local points = { { x = actor.x, row = row, at = 0 }, { x = spot.x, row = goal } }
  if row ~= goal then
    local lane = 0
    for r = math.min(row, goal), math.max(row, goal) do lane = math.max(lane, (view.ends[r] or view.right) + 2) end
    if lane + width - 1 > view.right then return end
    lane = math.max(lane, math.min(actor.x, spot.x))
    points = { points[1], { x = lane, row = row }, { x = lane, row = goal }, points[2] }
  end
  for i = 2, #points do
    local a, b = points[i - 1], points[i]
    b.at = a.at + math.max(math.abs(a.x - b.x) / COLUMNS_PER_SECOND, math.abs(a.row - b.row) / ROWS_PER_SECOND) * 1000
  end
  return points
end

local function along(path, clock)
  for i = 2, #path do
    if clock < path[i].at then
      local a, b = path[i - 1], path[i]
      local part = (clock - a.at) / (b.at - a.at)
      return math.floor(a.x + (b.x - a.x) * part + 0.5), math.floor(a.row + (b.row - a.row) * part + 0.5), a.row ~= b.row
    end
  end
end

local function moving_text(clock, climbing)
  local stretched = math.floor(clock / 90) % 2 == 0
  if climbing then return stretched and "⟦°╹°═" or "⟦°╹°⟧" end
  return stretched and STRETCHED or LEVEL
end

local function start_move(view, actor, spot, t)
  if spot.direct or spot.priority or spot.clickable or actor.spot and actor.spot.direct then
    actor.path, actor.spark, actor.spot = nil, nil, nil
  elseif actor.top ~= view.top then
    actor.path = nil
  elseif actor.spot and not actor.path and (actor.spot.lnum ~= spot.lnum or actor.spot.up ~= spot.up) then
    actor.path, actor.began = route(view, actor, spot, api.nvim_strwidth(spot.text)), t
    if not actor.path then actor.spark = { at = t, x = actor.x, row = layout.row(view, actor.spot) } end
  end
  actor.top, actor.name, actor.tool = view.top, spot.name, spot.tool
end

local function position(view, actor, spot, t)
  local x, row, text = spot.x, layout.row(view, spot), spot.text
  if actor.path then
    local clock = t - actor.began
    local at, at_row, climbing = along(actor.path, clock)
    if at then return at, at_row, actor.child and text or moving_text(clock, climbing) end
    actor.path = nil
  elseif actor.spot and not spot.crawling and actor.x and math.abs(actor.x - x) > 1 and not actor.spark then
    x = actor.x + (x > actor.x and 1 or -1) * math.min(3, math.abs(x - actor.x))
  end
  if actor.spark then
    local age = t - actor.spark.at
    local char = SPARKS[math.floor(age / M.SPARK_MS * 2) % 2 + 1]
    if age < M.SPARK_MS and actor.spark.row then return actor.spark.x + 2, actor.spark.row, char end
    if age < 2 * M.SPARK_MS then return x + 2, row, char end
    actor.spark = nil
  end
  return x, row, text
end

local function taken(actor, row, x, width)
  for _, other in ipairs(placed) do
    local gap = other == actors.main and 1 or 0
    if other ~= actor and other.mark and other.row == row and x < other.col + other.width + gap and x + width > other.col - gap then return true end
  end
  return false
end

local function place(view, actor, spot, group, t)
  start_move(view, actor, spot, t)
  local x, row, text = position(view, actor, spot, t)
  x = math.max(x, (view.ends[row] or view.right) + 1)
  local width = api.nvim_strwidth(text)
  if x + width - 1 > view.right or taken(actor, row, x, width) then return hide(actor) end
  if not actor.path then actor.spot = spot end
  actor.x, actor.clickable = x, spot.clickable
  draw(actor, view, text, group, row, x)
  placed[#placed + 1] = actor
end

local function draw_prop(view, main, spot, group)
  local prop = actors.prop
  if prop then erase(prop) end
  if not (spot and spot.prop and main.mark and not main.path and not main.spark) then return end
  local row, x, text = main.row + spot.prop.dy, main.col + spot.prop.dx, spot.prop.text
  local width = api.nvim_strwidth(text)
  if not view.ends[row] or x <= view.ends[row] or x < view.left or x + width - 1 > view.right or taken(prop, row, x, width) then return end
  prop = prop or { name = "prop" }
  actors.prop, prop.name = prop, "prop"
  draw(prop, view, text, group, row, x)
end
local function shown()
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  if session.is(buf) and not vim.b[buf].straps_parent and api.nvim_win_get_config(win).relative == "" then return win, buf end
end

function M.frame()
  local win, buf = shown()
  local t = M.now()
  if home and home_buf ~= buf and memories[home_buf] then
    local old = memories[home_buf]
    old.away, old.scene, old.cheer = t, {}, nil
  end
  if not win then
    hide_all()
    home = nil
    return
  end
  local found = analysis(buf)
  if home ~= win or home_buf ~= buf then
    hide_all(home_buf == buf)
    pcall(api.nvim__ns_set, ns, { wins = { win } })
    local memory = memories[buf]
    if memory and memory.away then
      if t - memory.away >= 5000 and not memory.ran and scenes.chance(3) then memory.scene.caught = t end
      memory.away = nil
      react(memory, found.exchange, t, true)
      memory.ran = memory.ran and session.running(buf) or nil
    end
  end
  home, home_buf = win, buf
  actors.main, placed = actors.main or {}, {}
  local main = actors.main
  local view = layout.read(win, buf, t, main.name == "sleep")
  local spot = choose(view, found, t)
  local group = highlights.gradient("Cinch", 1)
  if spot then spot.priority = spot.name == "tug" or spot.name == "shock" or spot.name == "sew" or spot.name == "shrug" end
  scenes.pose(memories[buf], view, spot, t, M.SLEEP_MS)
  if spot and layout.row(view, spot) then place(view, main, spot, group, t) else hide(main) end
  local family = draw_children(view, found.exchange and header_line(view, found.exchange), spot, t, actors, place, hide, M.GROW_MS)
  draw_prop(view, main, spot, group)
  if main.path or main.spark or spot and main.mark and main.x ~= spot.x then return M.MOVE_MS end
  if family or spot and spot.crawling then return M.CRAWL_MS end
  return (main.name == "sleep" or not spot) and M.SLEEP_TICK_MS or M.WORK_MS
end

local function stop_timer()
  if not timer then return end
  timer:stop()
  timer:close()
  timer = nil
end

local tick

local function schedule(ms)
  local mine = generation
  timer = timer or vim.uv.new_timer()
  timer:start(math.max(1, math.floor(ms)), 0, vim.schedule_wrap(function()
    if mine == generation and timer then tick() end
  end))
end

function tick()
  last_frame = M.now()
  local ok, delay = pcall(session.within_frame, M.frame)
  if not ok then
    M.teardown()
    return vim.notify("straps: the critter stopped: " .. session.cause(delay), vim.log.levels.WARN)
  end
  if not delay then return stop_timer() end
  schedule(last_frame < (alert_until or 0) and M.MOVE_MS or delay)
end

local function wake()
  local t = M.now()
  alert_until = t + M.ALERT_MS
  if shown() or timer then schedule(M.SOONEST_MS - math.min(M.SOONEST_MS, t - (last_frame or 0))) end
end

function M.running()
  return timer ~= nil
end

function M.sprites()
  local out = {}
  for key, actor in pairs(actors) do
    if actor.mark then
      out[#out + 1] = { key = key, name = actor.name, tool = actor.tool, row = actor.row, col = actor.col, width = actor.width }
    end
  end
  return out
end

local CLICK_NOTE = "straps: go to the end when you click Cinch"

local function on_click(lhs)
  local pos, main = fn.getmousepos(), actors.main
  if main and main.mark and main.clickable and pos.winid == home and pos.screenrow == main.row
    and pos.screencol >= main.col and pos.screencol < main.col + main.width then
    vim.schedule(function()
      local last = api.nvim_buf_line_count(0)
      api.nvim_win_set_cursor(0, { last, #api.nvim_buf_get_lines(0, last - 1, last, false)[1] })
    end)
    return "<Ignore>"
  end
  return lhs
end

function M.map_clicks(buf)
  if clicks[buf] or not attached[buf] or vim.b[buf].straps_eyecandy_opening then return end
  clicks[buf] = {}
  for _, mode in ipairs({ "n", "i" }) do
    for _, lhs in ipairs(CLICKS) do
      local before = api.nvim_buf_call(buf, function() return fn.maparg(lhs, mode, false, true) end)
      local ours = require("straps_eyecandy.keys").installed(buf, mode, lhs)
      if next(before) == nil or ours then
        vim.keymap.set(mode, lhs, function() return on_click(ours and "<LeftMouse>" or lhs) end, { buffer = buf, expr = true, desc = CLICK_NOTE })
        table.insert(clicks[buf], { mode = mode, lhs = lhs, before = ours and before or nil })
      end
    end
  end
end

local function unmap_clicks(buf)
  for _, click in ipairs(api.nvim_buf_is_valid(buf) and clicks[buf] or {}) do
    local now = api.nvim_buf_call(buf, function() return fn.maparg(click.lhs, click.mode, false, true) end)
    if now.desc == CLICK_NOTE then
      vim.keymap.del(click.mode, click.lhs, { buffer = buf })
      if click.before then api.nvim_buf_call(buf, function() fn.mapset(click.mode, false, click.before) end) end
    end
  end
  clicks[buf] = nil
end

local function attach(buf)
  if attached[buf] or not session.is(buf) or not api.nvim_buf_is_loaded(buf) then return end
  local mine = generation
  attached[buf] = api.nvim_buf_attach(buf, false, {
    on_lines = function()
      if mine ~= generation then return true end
      if buf == api.nvim_get_current_buf() then wake() end
    end,
    on_detach = function()
      attached[buf] = nil
      vim.schedule(function()
        if mine ~= generation or not api.nvim_buf_is_valid(buf) then return end
        if not api.nvim_buf_is_loaded(buf) then clicks[buf] = nil end
        attach(buf)
      end)
    end,
  })
  M.map_clicks(buf)
end

local function denied(buf, name)
  local memory = memories[buf]
  if not memory or type(name) ~= "string" then return end
  name = name == "spawn provider disclosure" and "spawn" or name
  react(memory, analysis(buf).exchange, M.now(), not home or home_buf ~= buf)
  memory.denied[name] = (memory.denied[name] or 0) + 1
  memory.shrug = M.now() + M.SHRUG_MS
  wake()
end

function M.teardown()
  generation = generation + 1
  stop_timer()
  hide_all()
  effects.on_denied = nil
  pcall(api.nvim_del_augroup_by_name, "StrapsEyecandyCritter")
  for buf in pairs(clicks) do unmap_clicks(buf) end
  actors, memories, analyses, attached, home = {}, {}, {}, {}, nil
  layout.forget()
end

function M.setup()
  M.teardown()
  effects.on_denied = denied
  local mine = generation
  local group = api.nvim_create_augroup("StrapsEyecandyCritter", { clear = true })
  local function enter()
    if mine ~= generation then return end
    attach(api.nvim_get_current_buf())
    layout.forget()
    wake()
  end
  api.nvim_create_autocmd({ "WinEnter", "BufEnter", "TabEnter" }, { group = group, callback = function() vim.schedule(enter) end })
  api.nvim_create_autocmd({ "WinScrolled", "WinResized", "CursorMoved", "CursorMovedI" }, { group = group, callback = function()
    if home then wake() end
  end })
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = { "number", "relativenumber", "numberwidth", "signcolumn", "foldcolumn" },
    callback = function() if home then wake() end end })
  api.nvim_create_autocmd("User", { group = group, pattern = { "StrapsStatusChanged", "StrapsBlocked", "StrapsUnblocked", "StrapsRunStart",
    "StrapsRunEnd" }, callback = enter })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev)
    memories[ev.buf], analyses[ev.buf], clicks[ev.buf] = nil, nil, nil
  end })
  enter()
end

return M
