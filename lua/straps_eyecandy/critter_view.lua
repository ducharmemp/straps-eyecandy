local headers = require("straps_eyecandy.headers")
local M = { MAX_AGE_MS = 500, ASLEEP_AGE_MS = 5000, PACING = 8 }
local api, fn = vim.api, vim.fn
local cached = {}
local progress_seen = {}
local progress_ns, critter_ns = api.nvim_create_namespace("straps_progress"), api.nvim_create_namespace("straps_eyecandy_critter")
local strapped = { user = true, assistant = true, system = true }

function M.forget()
  cached, progress_seen = {}, {}
end

local function text_end(view, win, lnum, first_row, markers)
  local closed = fn.foldclosed(lnum)
  if closed ~= -1 then return first_row, view.left + api.nvim_strwidth(fn.foldtextresult(lnum)) - 1 end
  if markers[lnum] then return first_row, view.left + math.min(markers[lnum], view.right - view.left + 1) - 1 end
  local text = fn.getline(lnum)
  if text == "" then return first_row, view.left - 1 end
  local last = fn.screenpos(win, lnum, #text)
  if last.row == 0 then return first_row, view.right end
  return last.row, math.max(last.endcol, view.left - 1)
end

local function marker_widths(blocks, draft)
  local widths = {}
  for _, block in ipairs(blocks) do
    if strapped[block.kind] then widths[block.marker_lnum] = headers.WIDTH end
  end
  if draft then widths[draft] = headers.WIDEST end
  return widths
end

local function read_lines(view, win, markers)
  api.nvim_win_call(win, function()
    local lnum = view.top
    while lnum <= view.bottom do
      local first = fn.screenpos(win, lnum, 1)
      if first.row > 0 then
        local row, finish = text_end(view, win, lnum, first.row, markers)
        view.rows[lnum], view.ends[row], view.lines[first.row] = row, finish, lnum
      end
      local stop = fn.foldclosedend(lnum)
      lnum = (stop ~= -1 and stop or lnum) + 1
    end
  end)
end

local function chunks_width(chunks)
  local width = 0
  for _, chunk in ipairs(chunks) do width = width + api.nvim_strwidth(chunk[1]) end
  return width
end

local function block_virtual_text(view)
  for lnum, row in pairs(view.rows) do
    local finish = view.ends[row]
    for _, mark in ipairs(api.nvim_buf_get_extmarks(view.buf, -1, { lnum - 1, 0 }, { lnum - 1, -1 }, { details = true, type = "virt_text" })) do
      local how = mark[4]
      if how.virt_text_win_col and how.ns_id ~= critter_ns then finish = math.max(finish, view.left + how.virt_text_win_col + chunks_width(how.virt_text) - 1)
      elseif how.virt_text_pos == "eol" then finish = finish + 1 + chunks_width(how.virt_text)
      elseif how.virt_text_pos == "right_align" or how.virt_text_pos == "eol_right_align" then finish = view.right end
    end
    view.ends[row] = math.min(finish, view.right)
  end
end

local function progress_mark(buf)
  local tick, from = api.nvim_buf_get_changedtick(buf), 0
  if progress_seen.buf == buf and progress_seen.tick == tick then
    local blocks = require("straps.state").list_blocks(buf)
    from = math.min(progress_seen.row or math.huge, blocks[#blocks] and blocks[#blocks].marker_lnum - 1 or 0)
  end
  local mark = api.nvim_buf_get_extmarks(buf, progress_ns, { from, 0 }, -1, { details = true, limit = 1 })[1]
  progress_seen = { buf = buf, tick = tick, row = mark and mark[2] }
  return mark
end

local function progress_key(mark)
  return mark and mark[2] .. ":" .. chunks_width(mark[4].virt_text or {}) or ""
end

local function border_width(border, side)
  if type(border) ~= "table" then return 0 end
  local part = border[(side - 1) % #border + 1]
  return (type(part) == "table" and part[1] or part) ~= "" and 1 or 0
end

local function block_floats(view)
  for _, other in ipairs(api.nvim_tabpage_list_wins(0)) do
    local shape = api.nvim_win_get_config(other)
    if shape.relative ~= "" then
      local box, border = fn.getwininfo(other)[1], shape.border
      local height = box.winbar + box.height + (box.status_height or 0)
      local bottom = box.winrow + border_width(border, 2) + height + border_width(border, 6) - 1
      local right = box.wincol + border_width(border, 8) + box.width + border_width(border, 4) - 1
      local beside = box.wincol > view.right or right < view.left
      local see_through = vim.w[other].straps_eyecandy_overlay and vim.wo[other].winblend == 100
      if not beside and not see_through then
        for row = box.winrow, bottom do view.ends[row] = view.right end
      end
    end
  end
end

local function call_repaints(buf)
  local read = require("straps.ui").call_repaints
  return read and read(buf) or 0
end

function M.read(win, buf, now, asleep)
  local top, progress = api.nvim_win_call(win, fn.winsaveview), progress_mark(buf)
  local key = table.concat({ win, buf, api.nvim_buf_get_changedtick(buf), top.topline, top.leftcol,
    fn.screenpos(win, api.nvim_buf_line_count(buf), 1).row, api.nvim_win_get_width(win), api.nvim_win_get_height(win),
    #api.nvim_tabpage_list_wins(0), fn.getwininfo(win)[1].textoff, fn.line("w$", win), progress_key(progress), call_repaints(buf) }, ":")
  if cached.key == key and now - cached.at < (asleep and M.ASLEEP_AGE_MS or M.MAX_AGE_MS) then return cached.view end
  local state = require("straps.state")
  local info = fn.getwininfo(win)[1]
  local blocks, draft = state.list_blocks(buf), state.draft_row(buf)
  local view = { win = win, buf = buf, top = fn.line("w0", win), bottom = fn.line("w$", win), left = info.wincol + info.textoff,
    right = info.wincol + info.width - 1, rows = {}, ends = {}, lines = {}, blocks = #blocks, draft = draft and draft + 1 }
  read_lines(view, win, marker_widths(blocks, view.draft))
  block_virtual_text(view)
  local first = info.winrow + info.winbar
  for row = first, first + info.height - 1 do view.ends[row] = view.ends[row] or view.right end
  block_floats(view)
  if progress and progress[4].virt_lines_above then view.below_progress = progress[2] + 1 end
  cached = { key = key, at = now, view = view }
  return view
end

function M.row(view, spot)
  return view.rows[spot.lnum] and view.rows[spot.lnum] - (spot.up or 0)
end

function M.arrived(actor, spot)
  return not actor.path and not actor.spark and actor.x == spot.x
end

function M.free(view, lnum, width, up)
  local row = view.rows[lnum] and view.rows[lnum] - (up or 0)
  if not row or not view.ends[row] or not view.lines[row] then return end
  local from = view.ends[row] < view.left and view.left + 1 or view.ends[row] + 2
  if from + width - 1 <= view.right then return from, view.right - width + 1 end
end

function M.above(view, lnum, width, reach)
  local limit = view.left + reach - width
  local up = view.below_progress == lnum and 2 or 1
  local from, to = M.free(view, lnum, width, up)
  if from and from <= limit then return from, math.min(to, limit), up end
  from, to = M.free(view, lnum, width)
  if from then return from, math.min(to, from + M.PACING), 0 end
end

return M
