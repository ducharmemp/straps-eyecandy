local M = {}
local api = vim.api

function M.gauge_level(pct)
  return pct >= 85 and "Full" or pct >= 60 and "Warn" or "Ok"
end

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

local asking

local function asking_trees()
  local attention = require("straps.attention")
  local dock = require("straps.dock")
  local set = {}
  for _, other in ipairs(api.nvim_list_bufs()) do
    if M.is(other) and (attention.permission_wait(other) or dock.has_permission(other)) then
      local seen, at = {}, other
      while type(at) == "number" and api.nvim_buf_is_valid(at) and not seen[at] do
        set[at], seen[at] = true, true
        at = vim.b[at].straps_parent
      end
    end
  end
  return set
end

local function finish(ok, ...)
  asking = nil
  if not ok then error((...), 0) end
  return ...
end

function M.within_frame(fn)
  if asking ~= nil then return fn() end
  asking = false
  return finish(xpcall(fn, debug.traceback))
end

function M.needs_permission(buf)
  if asking ~= nil then
    asking = asking or asking_trees()
    return asking[buf] == true
  end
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

function M.needs_you(buf)
  return M.is(buf) and (require("straps.attention").permission_wait(buf) == true or require("straps.dock").has_permission(buf) == true
    or M.needs_answer(buf))
end

function M.failed(attrs)
  return attrs.is_error == true or type(attrs.exit) == "number" and attrs.exit ~= 0
end

function M.blocked(buf)
  return M.needs_you(buf) or M.needs_permission(buf)
end

function M.parent(buf)
  local parent = vim.b[buf].straps_parent
  if type(parent) == "number" and parent ~= buf and M.is(parent) then return parent end
end

function M.root_of(buf)
  if not M.is(buf) then return end
  local seen = { [buf] = true }
  local parent = M.parent(buf)
  while parent and not seen[parent] do
    seen[parent] = true
    buf = parent
    parent = M.parent(buf)
  end
  return buf
end

function M.tree(root)
  local children = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local parent = buf ~= root and M.is(buf) and M.parent(buf)
    if parent then
      children[parent] = children[parent] or {}
      table.insert(children[parent], buf)
    end
  end
  local out, seen = {}, {}
  local function visit(buf, depth)
    if seen[buf] then return end
    seen[buf] = true
    out[#out + 1] = { buf = buf, depth = depth }
    for _, child in ipairs(children[buf] or {}) do visit(child, depth + 1) end
  end
  if M.is(root) then visit(root, 0) end
  return out
end

function M.clip(text, width)
  width = math.max(1, width)
  if api.nvim_strwidth(text) <= width then return text end
  local out = text
  while api.nvim_strwidth(out) > width do out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1) end
  return out
end

function M.cause(err)
  local last = tostring(err):match("^[^\n]*")
  while last:find(":%d+: ") do last = last:match(":%d+: (.*)$") end
  return (last:gsub("^Lua: ", ""))
end

function M.notify(text, level)
  local room = vim.v.echospace - 1
  if api.nvim_strwidth(text) > room then text = text:gsub("^straps: ", "") end
  vim.notify(M.clip(text, room), level)
end

function M.text_width(win)
  local info = api.nvim_win_is_valid(win) and vim.fn.getwininfo(win)[1]
  return info and info.width - info.textoff or 0
end

local names = {}
M.CACHE_TTL = 1000

local lanes = {}

function M.forget(buf)
  if buf then
    names[buf], lanes[buf] = nil, nil
    for _, hit in pairs(lanes) do hit.index[buf] = nil end
  else
    names, lanes = {}, {}
  end
end

function M.refresh_name(buf)
  local hit = names[buf]
  names[buf] = hit and { text = hit.text, at = hit.at } or nil
  if M.is(buf) then pcall(M.name, buf) end
end

function M.lane(buf)
  local root = M.root_of(buf) or buf
  local hit = lanes[root]
  if not hit then
    hit = { index = {}, count = 0 }
    lanes[root] = hit
  end
  if not hit.index[buf] then
    for _, item in ipairs(M.tree(root)) do
      if not hit.index[item.buf] then
        hit.count = hit.count + 1
        hit.index[item.buf] = hit.count
      end
    end
  end
  return hit.index[buf] or 1
end

local function meta_key(buf)
  local path = api.nvim_buf_get_name(buf)
  if not path:match("%.straps$") then return "" end
  local stat = vim.uv.fs_stat(require("straps.state").session_meta_path(path))
  return stat and (stat.size .. ":" .. stat.mtime.sec .. ":" .. stat.mtime.nsec) or ""
end

local function renamed(buf)
  vim.schedule(function()
    pcall(vim.cmd, "redrawtabline")
    local tree = package.loaded["straps_eyecandy.tree"]
    if tree and tree.renamed then pcall(tree.renamed, buf) end
  end)
end

local watching_renames = false

function M.watch_renames()
  if watching_renames then return end
  watching_renames = true
  local ui = require("straps.ui")
  local forget = ui.forget_session_title
  ui.forget_session_title = function(bufnr, ...)
    local result = { forget(bufnr, ...) }
    pcall(function()
      if names[bufnr] then names[bufnr].key = nil end
      M.name(bufnr)
    end)
    return unpack(result)
  end
end

function M.name(buf)
  local now = vim.uv.now()
  local hit = names[buf]
  local task = vim.b[buf].straps_task
  local key = meta_key(buf) .. "|" .. tostring(task)
  if hit and hit.key == key and now - hit.at < M.CACHE_TTL then return hit.text end
  local ui = require("straps.ui")
  local label, title = ui.session_identity(buf)
  local text = ui.display_text(title or (type(task) == "string" and task ~= "" and task) or label)
  names[buf] = { text = text, at = now, key = key }
  if hit and hit.text ~= text then renamed(buf) end
  return text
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
