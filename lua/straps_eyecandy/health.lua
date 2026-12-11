local M = {}

function M.check()
  local health = vim.health
  health.start("straps_eyecandy")
  if not pcall(require, "straps") then
    health.error("straps.nvim is missing from runtimepath")
    return
  end
  local eyecandy = require("straps_eyecandy")
  if not eyecandy.ready() then
    health.warn("setup() has not run", "Call require('straps_eyecandy').setup() after require('straps').setup().")
    return
  end
  local values = require("straps_eyecandy.config").values
  local names = vim.tbl_keys(values)
  table.sort(names)
  for _, name in ipairs(names) do health.info(name .. ": " .. tostring(values[name])) end
  if values.headers then
    local status = require("straps_eyecandy.headers").status()
    if status == "active" then health.ok("strap headers are active")
    else health.warn("another definition of fn.render is in use, so strap headers are off") end
  end
  if values.statusline then
    local stock = vim.api.nvim_get_option_info2("statusline", {}).default
    if vim.api.nvim_get_option_value("statusline", { scope = "global" }) == stock then health.ok("statusline buttons are active")
    else health.warn("you have a custom statusline", "Add %{%v:lua.require'straps_eyecandy'.statusline()%} to it.") end
  end
  if vim.o.termguicolors then health.ok("termguicolors is on")
  else health.info("termguicolors is off, so header gradients and label colors are reduced") end
end

return M
