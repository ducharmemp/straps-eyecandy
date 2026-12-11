local M = {}
local api = vim.api

function M.is(buf)
  return buf and api.nvim_buf_is_valid(buf) and vim.b[buf].straps_session == true
end

function M.running(buf)
  local loop = package.loaded["straps.loop"]
  return loop ~= nil and loop.running(buf)
end

local function descends(buf, ancestor)
  local seen = {}
  while type(buf) == "number" and api.nvim_buf_is_valid(buf) and not seen[buf] do
    if buf == ancestor then return true end
    seen[buf] = true
    buf = vim.b[buf].straps_parent
  end
  return false
end

function M.needs_permission(buf)
  local attention = require("straps.attention")
  local dock = require("straps.dock")
  for _, other in ipairs(api.nvim_list_bufs()) do
    if M.is(other) and descends(other, buf) and (attention.permission_wait(other) or dock.has_permission(other)) then
      return true
    end
  end
  return false
end

function M.needs_answer(buf)
  return require("straps.attention").waiting(buf) == true
end

function M.to_draft(buf)
  local win = api.nvim_get_current_win()
  if api.nvim_win_get_buf(win) ~= buf then return end
  require("straps.state").open_draft(buf)
  api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(buf), 0 })
  vim.cmd("startinsert!")
end

function M.to_question(buf)
  api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(buf), 0 })
  vim.notify("straps: press a number to pick an answer, or o to type your own", vim.log.levels.INFO)
end

function M.new_chat()
  local origin = api.nvim_get_current_win()
  local from = api.nvim_get_current_buf()
  local replace = M.is(from) or vim.bo[from].filetype == "strapshome"
  vim.cmd("Straps")
  local win = api.nvim_get_current_win()
  if not M.is(api.nvim_get_current_buf()) then return end
  if replace and win ~= origin and api.nvim_win_is_valid(origin) then api.nvim_win_close(origin, false) end
  vim.cmd("startinsert!")
  return api.nvim_get_current_buf()
end

function M.resume(path)
  local notify = vim.notify
  vim.notify = function(message, ...)
    local room = vim.o.columns - 14
    if vim.fn.strdisplaywidth(message) > room then message = vim.fn.strcharpart(message, 0, room - 1) .. "…" end
    return notify(message, ...)
  end
  local ok, err = pcall(function() require("straps.ui").resume_session(path, "none") end)
  vim.notify = notify
  if not ok then error(err, 0) end
end

function M.quit()
  vim.cmd("confirm qall")
end

return M
