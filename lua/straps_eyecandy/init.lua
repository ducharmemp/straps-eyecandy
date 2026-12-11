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
  require("straps_eyecandy.config").apply(opts)
  assert(pcall(require, "straps"), "straps_eyecandy: straps.nvim is missing from runtimepath")
  require("straps_eyecandy.highlights").setup()
  require("straps_eyecandy.headers").setup()
  require("straps_eyecandy.statusline").setup()
  local keys = require("straps_eyecandy.keys")
  keys.setup()
  local group = api.nvim_create_augroup("StrapsEyecandy", { clear = true })
  api.nvim_create_autocmd({ "BufWinEnter", "BufEnter", "InsertLeave" }, { group = group, callback = function(ev) keys.attach(ev.buf) end })
  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsStatusChanged", callback = function(ev)
    local buf = ev.data and ev.data.bufnr
    if buf then keys.attach(buf) end
  end })
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.b[buf].straps_session == true then
      keys.attach(buf)
      require("straps.ui").apply_render(buf)
    end
  end
  if not ready then require("straps_eyecandy.home").setup() end
  ready = true
  return M
end

return M
