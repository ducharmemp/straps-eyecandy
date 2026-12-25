local M = {}
local api = vim.api
local ready = false

function M.ready()
  return ready
end

function M.statusline()
  return require("straps_eyecandy.statusline").render()
end

function M.setup(opts)
  assert(pcall(require, "straps"), "straps_eyecandy: straps.nvim is missing from runtimepath")
  assert(require("straps.ui").add_decorator, "straps_eyecandy: update straps.nvim for decorator support")
  assert(require("straps.ui").set_provider, "straps_eyecandy: update straps.nvim for sign-in support")
  local ok, renderer = pcall(require, "straps-render")
  assert(ok and renderer.ready and renderer.ready(),
    "straps_eyecandy: install straps-render.nvim and call require('straps-render').setup() first")
  require("straps_eyecandy.config").apply(opts)
  require("straps_eyecandy.highlights").setup()
  local home = package.loaded["straps_eyecandy.home"]
  if home and home.recolor then home.recolor() end
  require("straps_eyecandy.headers").setup()
  require("straps_eyecandy.statusline").setup()
  local values = require("straps_eyecandy.config").values
  local tree = require("straps_eyecandy.tree")
  if values.tree then tree.setup() else tree.teardown() end
  require("straps_eyecandy.session").watch_renames()
  require("straps_eyecandy.tabline").setup(values.tabline)
  require("straps_eyecandy.agents").setup(values.agents)
  if values.compaction and values.animate then require("straps_eyecandy.hole").setup() end
  local critter = package.loaded["straps_eyecandy.critter"]
  if critter then critter.teardown() end
  local eggs = require("straps.eggs")
  if eggs.add then eggs.add("goose", function() return require("straps_eyecandy.goose").start() end) end
  local keys = require("straps_eyecandy.keys")
  keys.setup()
  local group = api.nvim_create_augroup("StrapsEyecandy", { clear = true })
  api.nvim_create_autocmd({ "BufWinEnter", "BufEnter", "InsertLeave" }, { group = group, callback = function(ev) keys.attach(ev.buf) end })
  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsStatusChanged", callback = function(ev)
    local buf = ev.data and ev.data.bufnr
    if buf then keys.attach(buf) end
  end })
  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsCredentialsChanged", callback = function() require("straps_eyecandy.home").refresh() end })
  api.nvim_create_autocmd("BufFilePost", { group = group, callback = function(ev)
    require("straps_eyecandy.session").refresh_name(ev.buf)
  end })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev)
    require("straps_eyecandy.session").forget(ev.buf)
  end })
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.b[buf].straps_session == true then
      keys.attach(buf)
      require("straps.ui").apply_render(buf)
    end
  end
  if values.critter and values.headers and values.animate then require("straps_eyecandy.critter").setup() end
  if not ready then require("straps_eyecandy.home").setup() end
  ready = true
  return M
end

return M
