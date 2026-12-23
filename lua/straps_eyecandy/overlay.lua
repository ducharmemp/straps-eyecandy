local M = { TICK_MS = 33 }
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_overlay")
local open, listening = {}, false

function M.now()
  return vim.uv.hrtime() / 1e6
end

function M.close(overlay)
  if not open[overlay] then return end
  overlay.ending = true
  pcall(api.nvim_win_close, overlay.win, true)
  if api.nvim_win_is_valid(overlay.win) then return end
  open[overlay] = nil
  overlay.timer:stop()
  overlay.timer:close()
  if next(open) == nil and listening then
    listening = false
    vim.on_key(nil, ns)
  end
end

local function key_pressed(_, typed)
  if typed == "" then return end
  local ending = {}
  for overlay in pairs(open) do if overlay.ends_on_key then ending[#ending + 1] = overlay end end
  vim.schedule(function() for _, overlay in ipairs(ending) do M.close(overlay) end end)
end

function M.count(kind)
  local count = 0
  for overlay in pairs(open) do if overlay.kind == kind then count = count + 1 end end
  return count
end

function M.is(win)
  return vim.w[win].straps_eyecandy_overlay == true
end

function M.show(overlay, lines, marks)
  api.nvim_buf_set_lines(overlay.buf, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(overlay.buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(overlay.buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
end

local function join(cells, width)
  local parts, spans, byte = {}, {}, 0
  for col = 1, width do
    local cell, last = cells[col], spans[#spans]
    local char = cell and cell[1] or " "
    if cell and last and last[3] == cell[2] and last[2] == byte then last[2] = byte + #char
    elseif cell then spans[#spans + 1] = { byte, byte + #char, cell[2] } end
    parts[col], byte = char, byte + #char
  end
  return table.concat(parts), spans
end

function M.show_cells(overlay, cells)
  local lines, marks = {}, {}
  for row = 1, overlay.height do
    local text, spans = join(cells[row] or {}, overlay.width)
    lines[row] = text
    for _, span in ipairs(spans) do marks[#marks + 1] = { row - 1, unpack(span) } end
  end
  M.show(overlay, lines, marks)
end

local function step(overlay)
  if not open[overlay] then return end
  if vim.o.columns ~= overlay.columns or vim.o.lines ~= overlay.lines then return M.close(overlay) end
  local elapsed = M.now() - overlay.began
  if overlay.ending or elapsed >= overlay.duration or not api.nvim_win_is_valid(overlay.win) then return M.close(overlay) end
  local ok, go_on = pcall(overlay.draw, overlay, elapsed)
  if not ok or go_on == false then M.close(overlay) end
end

function M.play(overlay)
  overlay.buf, overlay.began = api.nvim_create_buf(false, true), M.now()
  vim.bo[overlay.buf].bufhidden, vim.bo[overlay.buf].undolevels = "wipe", -1
  local ok, win = pcall(api.nvim_open_win, overlay.buf, false, { relative = "editor", row = overlay.row - 1, col = overlay.col - 1,
    width = overlay.width, height = overlay.height, style = "minimal", border = "none", focusable = false, mouse = false,
    noautocmd = true, zindex = 45 })
  if not ok then
    api.nvim_buf_delete(overlay.buf, { force = true })
    error(win, 0)
  end
  overlay.win, overlay.timer, overlay.columns, overlay.lines = win, vim.uv.new_timer(), vim.o.columns, vim.o.lines
  vim.w[overlay.win].straps_eyecandy_overlay = true
  vim.wo[overlay.win].winhighlight, vim.wo[overlay.win].wrap = "NormalFloat:Normal", false
  if overlay.see_through then vim.wo[overlay.win].winblend = 100 end
  open[overlay] = true
  if not listening then
    listening = true
    vim.on_key(key_pressed, ns)
  end
  step(overlay)
  if open[overlay] then overlay.timer:start(M.TICK_MS, M.TICK_MS, vim.schedule_wrap(function() step(overlay) end)) end
  return overlay
end

return M
