local timeline = require("straps_eyecandy.timeline")
local session = require("straps_eyecandy.session")
local M = {}
local api = vim.api

function M.offset(win)
  local cursor = api.nvim_win_get_cursor(win)
  local line = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), cursor[1] - 1, cursor[1], false)[1] or ""
  return vim.fn.strdisplaywidth(line:sub(1, cursor[2]))
end

function M.enter(tree)
  tree.scrub = { offset = M.offset(tree.timeline_win), views = {} }
end

function M.hold(tree)
  local scrub = tree.scrub
  if not scrub or M.offset(tree.timeline_win) == scrub.offset then return end
  local lnum = api.nvim_win_get_cursor(tree.timeline_win)[1]
  local byte = vim.fn.virtcol2col(tree.timeline_win, lnum, scrub.offset + 1)
  if byte > 0 then api.nvim_win_set_cursor(tree.timeline_win, { lnum, byte - 1 }) end
end

local function save(win, buf)
  local state = require("straps.state")
  local view = api.nvim_win_call(win, vim.fn.winsaveview)
  local draft = state.draft_row(buf)
  return { win = win, buf = buf, view = view, draft = draft, composing = draft ~= nil and view.lnum > draft, name = api.nvim_buf_get_name(buf) }
end

local function restore(saved)
  local win, buf, view = saved.win, saved.buf, saved.view
  if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then return end
  if api.nvim_buf_get_name(buf) ~= saved.name then
    if saved.composing then api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(buf), 0 }) end
    return
  end
  local draft = saved.composing and require("straps.state").draft_row(buf)
  if draft then
    view.lnum, view.topline = view.lnum + draft - saved.draft, math.max(1, view.topline + draft - saved.draft)
  end
  api.nvim_win_call(win, function() vim.fn.winrestview(view) end)
end

function M.move(tree, wins)
  local scrub, view = tree.scrub, tree.view
  if not scrub or not view then return end
  local offset = M.offset(tree.timeline_win)
  if offset == scrub.offset then return end
  scrub.offset = offset
  if not view.from then return end
  for _, win in ipairs(wins) do
    local buf = api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win)
    local span = buf and session.is(buf) and timeline.span_at(buf, view.from, view.to, view.bars, offset - view.label)
    local row = span and timeline.mark_row(buf, span.mark)
    if row then
      if not scrub.views[win] or scrub.views[win].buf ~= buf then scrub.views[win] = save(win, buf) end
      api.nvim_win_call(win, function() vim.fn.winrestview({ lnum = row + 1, topline = row + 1, col = 0, leftcol = 0 }) end)
    end
  end
end

function M.leave(tree)
  local scrub = tree.scrub
  tree.scrub = nil
  for _, saved in pairs(scrub and scrub.views or {}) do pcall(restore, saved) end
end

return M
