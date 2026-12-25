local session, script = require("straps_eyecandy.session"), require("straps_eyecandy.goose.script")
local M = { LIST_MS = 300, TRIES = 40, STARTS = 6, WORDS = 30, LARGEST = 256 * 1024, LONGEST = 400 }
local api, fn = vim.api, vim.fn
local LISTING = { "git", "-c", "core.fsmonitor=false", "ls-files", "--sparse", "-z" }
local SOURCE = "bash c cc clj cpp cs css dart erl ex exs fish go h hpp hs html java jl js jsx kt lua md ml nim nix php pl pony py r rb rs "
  .. "scala scss sh sql swift ts tsx vim zig zsh"
local ACCEPTED = vim.split(SOURCE, " ")
local SKIPPED_NAMES = { "%.min%.", "%.pb%.", "_pb2", "%.generated%.", "%.env%.", "secret", "credential" }
local SKIPPED_DIRECTORIES = { node_modules = true, vendor = true, third_party = true, dist = true }
local GENERATED = { "@generated", "do not edit", "auto%-?generated", "automatically generated" }

local function skipped(path)
  path = path:lower()
  if not vim.list_contains(ACCEPTED, path:match("%.(%w+)$")) then return true end
  for part in path:gmatch("[^/]+") do
    if SKIPPED_DIRECTORIES[part] then return true end
  end
  return vim.iter(SKIPPED_NAMES):any(function(pattern) return path:find(pattern) ~= nil end)
end

local function listed(root)
  if not vim.uv.fs_stat(root .. "/.git") then return {} end
  local ok, process = pcall(vim.system, LISTING, { cwd = root, text = false })
  local result = ok and process:wait(M.LIST_MS)
  return result and result.code == 0 and vim.split(result.stdout, "\0", { plain = true, trimempty = true }) or {}
end

local function read(root, name)
  local path = root .. "/" .. name
  if vim.uv.fs_realpath(path) ~= vim.uv.fs_realpath(root) .. "/" .. name then return end
  local stat = vim.uv.fs_lstat(path)
  if not stat or stat.type ~= "file" or stat.size > M.LARGEST then return end
  if require("straps.protected_paths").match(path) then return end
  local file = io.open(path, "rb")
  if not file then return end
  local text = file:read("*a")
  file:close()
  if not text or text:find("\0", 1, true) or text:lower():find("begin [%w ]*private key") then return end
  local lines = vim.split(text:gsub("\r\n", "\n"), "\n", { plain = true })
  local head = table.concat(lines, "\n", 1, math.min(5, #lines)):lower()
  if vim.iter(GENERATED):any(function(pattern) return head:find(pattern) ~= nil end) then return end
  if vim.iter(lines):any(function(line) return #line > M.LONGEST end) then return end
  return lines
end

local function words(lines, first, height)
  local _, count = table.concat(lines, " ", first + 1, math.min(#lines, first + height)):gsub("[%a_][%w_][%w_]+", "")
  return count
end

local function passage(lines, height)
  for _ = 1, M.STARTS do
    local first = math.random(0, math.max(0, #lines - height))
    if words(lines, first, height) >= M.WORDS then return first end
  end
end

local function scratch(lines, kind)
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local language = kind and vim.treesitter.language.get_lang(kind)
  if language and pcall(vim.treesitter.start, buf, language) then return buf end
  if kind and vim.g.syntax_on then
    api.nvim_buf_call(buf, function() pcall(vim.cmd.runtime, { "syntax/" .. kind .. ".vim", bang = true }) end)
  end
  return buf
end

local function visible()
  local found, used
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    local at = fn.getbufinfo(buf)[1].lastused
    local file = vim.bo[buf].buftype == "" and vim.bo[buf].buflisted and api.nvim_buf_get_name(buf) ~= "" and not session.is(buf)
    if file and (not found or at > used) then found, used = win, at end
  end
  if not found then return end
  local buf = api.nvim_win_get_buf(found)
  return { buf = buf, first = fn.line("w0", found) - 1, name = fn.fnamemodify(api.nvim_buf_get_name(buf), ":~:.") }
end

local function project(height)
  local root = vim.fs.root(fn.getcwd(), { ".jj", ".git" })
  local paths = root and listed(root) or {}
  for _ = 1, math.min(M.TRIES, #paths) do
    local at = math.random(#paths)
    local path = paths[at]
    paths[at] = paths[#paths]
    paths[#paths] = nil
    local lines = not skipped(path) and read(root, path)
    local first = lines and passage(lines, height)
    if first then
      local kind = vim.filetype.match({ filename = path, contents = lines })
      return { buf = scratch(lines, kind), first = first, name = path, scratch = true }
    end
  end
end

function M.shipped()
  return { buf = scratch(script.page, "lua"), first = 0, scratch = true }
end

function M.choose(height)
  return visible() or project(height) or M.shipped()
end

return M
