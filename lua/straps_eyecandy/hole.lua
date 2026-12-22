local config = require("straps_eyecandy.config")
local highlights = require("straps_eyecandy.highlights")
local overlay = require("straps_eyecandy.overlay")
local palettes = require("straps_eyecandy.palette")
local session = require("straps_eyecandy.session")
local M = { DURATION_MS = 2500, GROUPS = 600, SMALLEST = 4 }
local api, fn = vim.api, vim.fn
local OPEN, FALL, SPREAD, SHUT, SNAP = 250, 700, 600, 1450, 250
local RING = { 255, 160, 70 }
local wrapped, missing, palette = false, {}, nil

local function area(win)
  if not api.nvim_win_is_valid(win) then return {} end
  local at = api.nvim_win_get_position(win)
  return { at[1], at[2], api.nvim_win_get_width(win), api.nvim_win_get_height(win) }
end

local function visible_rows(win, buf)
  local info, view = fn.getwininfo(win)[1], api.nvim_win_call(win, fn.winsaveview)
  local draft = require("straps.state").draft_row(buf)
  local top = info.winrow + info.winbar
  local place = { row = top, col = info.wincol, width = info.width, last = top + info.height - 1, lines = {}, top = view.topline,
    win = win, area = area(win) }
  local lnum, bottom, at = view.topline, math.min(fn.line("w$", win) + 1, api.nvim_buf_line_count(buf)), top
  while lnum <= bottom and at <= place.last do
    if draft and lnum > draft then
      place.last = at - 1
      break
    end
    place.lines[#place.lines + 1] = { lnum = lnum, row = at }
    local first = lnum == view.topline
    at = at + api.nvim_win_text_height(win, { start_row = lnum - 1, start_vcol = first and view.skipcol or nil, end_row = lnum - 1 }).all
    if first then at = at + view.topfill end
    lnum = math.max(lnum, api.nvim_win_call(win, function() return fn.foldclosedend(lnum) end)) + 1
  end
  return place
end

local function allowed()
  if not config.values.compaction or not config.values.animate then return false end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if session.blocked(api.nvim_win_get_buf(win)) then return false end
  end
  return true
end

local function look(buf)
  if not config.values.compaction or not config.values.animate then return end
  local places = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_buf(win) == buf and api.nvim_win_get_config(win).relative == "" then places[#places + 1] = visible_rows(win, buf) end
  end
  return #places > 0 and { places = places, lines = api.nvim_buf_line_count(buf) } or nil
end

local function cell_at(row, col, plain)
  local ok, cell = pcall(function() return api.nvim__inspect_cell(1, row - 1, col - 1) end)
  local char = ok and cell[1] or fn.screenstring(row, col)
  local fg = ok and type(cell[2]) == "table" and cell[2].foreground or nil
  return char, fg and { highlights.channels(fg) } or plain
end

local function copy(place)
  local plain, bodies = { palettes.color_of("Normal") }, {}
  local width, height = place.width, place.last - place.row + 1
  local cx, cy = width / 2, height / 2
  for row = 1, height do
    for col = 1, width do
      local char, color = cell_at(place.row + row - 1, place.col + col - 1, plain)
      if char:find("%S") and api.nvim_strwidth(char) == 1 then
        local dx, dy = col - cx, (row - cy) * 2
        bodies[#bodies + 1] = { char = char, row = row, col = col, color = color, radius = math.sqrt(dx * dx + dy * dy), angle = math.atan2(dy, dx) }
      end
    end
  end
  return bodies
end

local function draw_bodies(cells, bodies, t, cx, cy, width, height)
  local farthest = math.sqrt(cx * cx + cy * cy * 4)
  for _, body in ipairs(bodies) do
    local part = math.max(0, math.min(1, (t - OPEN / 2 - body.radius / farthest * SPREAD) / FALL))
    if part < 1 then
      local radius, angle = body.radius * (1 - part ^ 2.2), body.angle + 5.5 * part ^ 1.6
      local x = part == 0 and body.col or math.floor(cx + math.cos(angle) * radius + 0.5)
      local y = part == 0 and body.row or math.floor(cy + math.sin(angle) * radius / 2 + 0.5)
      if x >= 1 and x <= width and y >= 1 and y <= height then
        local color = body.color
        cells[y][x] = { body.char, palette.group(palettes.pack(color[1] + (RING[1] - color[1]) * part, color[2] + (RING[2] - color[2]) * part,
          color[3] + (RING[3] - color[3]) * part)) }
      end
    end
  end
end

local function draw_ring(cells, t, cx, cy, width, height)
  local size = math.min(9, height * 0.7) * math.min(1, t / OPEN) * math.max(0, math.min(1, (SHUT + SNAP - t) / SNAP))
  if size <= 0.5 then return end
  for y = math.max(1, math.floor(cy - size)), math.min(height, math.ceil(cy + size)) do
    for x = math.max(1, math.floor(cx - size - 4)), math.min(width, math.ceil(cx + size + 4)) do
      local dx, dy = x - cx, (y - cy) * 2
      local distance = math.sqrt(dx * dx + dy * dy)
      if distance < size then
        cells[y][x] = nil
      elseif distance < size + 3.5 then
        local glow = 0.6 + 0.4 * math.sin(math.atan2(dy, dx) * 2 - t * 0.009)
        cells[y][x] = { distance < size + 1.4 and "█" or distance < size + 2.5 and "▓" or "░",
          palette.group(palettes.pack(RING[1] * glow, RING[2] * glow, RING[3] * glow)) }
      end
    end
  end
end

local function draw_strap(cells, label, t, cy, width)
  local since = t - SHUT
  if since <= 0 then return end
  local text = "⟦ " .. label .. " ⟧"
  local reach = math.floor(math.min(width, 80) * (1 - (1 - math.min(1, since / SNAP)) ^ 3) / 2)
  local middle, row = math.floor(width / 2), math.max(1, math.floor(cy))
  for i = -reach, reach - 1 do
    local step = math.floor((i + reach) * highlights.STEPS / math.max(1, 2 * reach)) + 1
    if middle + i >= 1 and middle + i <= width then cells[row][middle + i] = { "═", highlights.gradient("Cinch", step) } end
  end
  if since < SNAP or #text > width then return end
  local left = middle - math.floor(api.nvim_strwidth(text) / 2)
  for i = 0, fn.strchars(text) - 1 do cells[row][left + i] = { fn.strcharpart(text, i, 1), highlights.gradient("Cinch", 1) } end
end

function M.label(removed)
  if removed <= 0 then return "context compacted" end
  return ("%d %s packed away"):format(removed, removed == 1 and "line" or "lines")
end

local function play(buf, seen, first)
  local label = M.label(seen.lines - api.nvim_buf_line_count(buf))
  local ready = {}
  for _, place in ipairs(seen.places) do
    if first and place.top < first then
      local changed = vim.iter(place.lines):find(function(line) return line.lnum >= first end)
      place.row = changed and changed.row or place.last + 1
    end
    local bodies = place.last - place.row + 1 >= M.SMALLEST and copy(place) or {}
    if #bodies > 0 then ready[#ready + 1] = { place = place, bodies = bodies } end
  end
  if overlay.count("hole") == 0 then palette = palettes.new("StrapsEyecandyHole", M.GROUPS) end
  for _, one in ipairs(ready) do
    local place, bodies = one.place, one.bodies
    local width, height = place.width, place.last - place.row + 1
    local function draw(self, t)
      if not allowed() or not vim.deep_equal(area(place.win), place.area) then return false end
      local cells = {}
      for row = 1, height do cells[row] = {} end
      draw_bodies(cells, bodies, t, width / 2, height / 2, width, height)
      draw_ring(cells, t, width / 2, height / 2, width, height)
      draw_strap(cells, label, t, height / 2, width)
      overlay.show_cells(self, cells)
    end
    overlay.play({ kind = "hole", ends_on_key = true, row = place.row, col = place.col, width = width, height = height,
      duration = M.DURATION_MS, draw = draw })
  end
end

local function pack(...)
  return { n = select("#", ...), ... }
end

local function wrap(module, name, first_changed)
  if not module then return end
  local original = module[name]
  module[name] = function(buf, ...)
    local ok, seen = pcall(look, buf)
    local yielded = false
    vim.schedule(function() yielded = true end)
    local result = pack(original(buf, ...))
    if ok and seen and not yielded then
      pcall(function()
        local worked, first = first_changed(buf, result[1])
        if worked then play(buf, seen, first) end
      end)
    end
    return unpack(result, 1, result.n)
  end
end

local function core(module, name)
  local ok, found = pcall(require, module)
  return ok and type(found) == "table" and type(found[name]) == "function" and found or nil
end

function M.missing()
  if not wrapped then M.setup() end
  return missing
end

function M.setup()
  if wrapped then return end
  wrapped = true
  local store, management = core("straps.rollover_store", "commit"), core("straps.context_management", "apply")
  if not store then missing[#missing + 1] = "straps.rollover_store.commit" end
  if not management then missing[#missing + 1] = "straps.context_management.apply" end
  wrap(store, "commit", function(_, path) return path ~= nil end)
  wrap(management, "apply", function(buf)
    local report = vim.b[buf].straps_context_compaction
    return type(report) == "table" and report.status == "applied", type(report) == "table" and report.earliest_line or nil
  end)
end

return M
