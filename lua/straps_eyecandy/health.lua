local M = {}

function M.check()
  local health = vim.health
  health.start("straps_eyecandy")
  if not pcall(require, "straps") then
    health.error("straps.nvim is missing from runtimepath")
    return
  end
  local ok, renderer = pcall(require, "straps-render")
  if not require("straps.ui").add_decorator then
    health.error("Update straps.nvim for decorator support")
    return
  end
  if not require("straps.ui").set_provider then
    health.error("Update straps.nvim for sign-in support")
    return
  end
  if not ok or not renderer.ready or not renderer.ready() then
    health.error("Install straps-render.nvim and call require('straps-render').setup() before EyeCandy")
    return
  end
  health.ok("straps-render is ready")
  local eyecandy = require("straps_eyecandy")
  if not eyecandy.ready() then
    health.warn("setup() has not run", "Call require('straps_eyecandy').setup() after require('straps-render').setup().")
    return
  end
  local values = require("straps_eyecandy.config").values
  local names = vim.tbl_keys(values)
  table.sort(names)
  for _, name in ipairs(names) do health.info(name .. ": " .. tostring(values[name])) end
  if values.headers and not require("straps.registry").is_default("fn.render") then
    health.warn("Custom fn.render must call straps.ui._render to draw EyeCandy headers")
  elseif require("straps_eyecandy.headers").status() == "active" then
    health.ok("strap headers are active")
  end
  if values.statusline then
    local stock = vim.api.nvim_get_option_info2("statusline", {}).default
    if vim.api.nvim_get_option_value("statusline", { scope = "global" }) == stock then health.ok("statusline buttons are active")
    else health.warn("you have a custom statusline", "Add %{%v:lua.require'straps_eyecandy'.statusline()%} to it.") end
  end
  if values.tabline then
    local value = vim.api.nvim_get_option_value("tabline", { scope = "global" })
    if not require("straps_eyecandy.tabline").owned() then
      health.info(value == "" and "the tabline is empty and the plugin has not taken it yet"
        or "you have a custom tabline, so the plugin's tabline is off")
    elseif not require("straps_eyecandy.tabline").shown() then
      health.info(("showtabline is %d, so Neovim hides the tabline now"):format(vim.o.showtabline))
    else
      health.ok("the tabline is active")
    end
  end
  if values.tree then
    if type(require("straps.ui").progress_info) ~= "function" then
      health.warn("this straps has no ui.progress_info, so the tree tab's timeline records nothing", "Update straps.")
    elseif not require("straps.registry").get("hook.on_progress") then
      health.warn("hook.on_progress is removed, so the tree tab's timeline records nothing")
    elseif require("straps.registry").get("hook.on_progress").source == require("straps_eyecandy.statusline").SOURCE then
      health.ok("the tree tab's timeline receives run progress")
    else
      health.warn("hook.on_progress is redefined, so the tree tab's timeline records only what your hook forwards",
        "Forward events to require('straps_eyecandy.statusline').progress(ctx.bufnr, ev) in your hook.")
    end
    for tab, d in pairs(require("straps_eyecandy.tree").all()) do
      if d.error and vim.api.nvim_tabpage_is_valid(tab) then
        health.warn(("tab %d: the tree tab failed to lay out: %s"):format(vim.api.nvim_tabpage_get_number(tab), d.error))
      end
    end
  end
  if values.critter then
    if values.headers and values.animate then health.ok("Cinch walks around in the session")
    else health.warn("critter needs headers and animate, so Cinch stays away", "Turn on headers and animate, or turn off critter.") end
  end
  if values.compaction and values.animate then
    local missing = require("straps_eyecandy.hole").missing()
    if #missing == 0 then health.ok("compactions play the black hole")
    else health.warn("this Straps has no " .. table.concat(missing, " or ") .. ", so those compactions play nothing", "Update straps-eyecandy.") end
  end
  if not values.animate then
    if values.compaction then health.info("animate is off, so a compaction plays nothing") end
    if values.rope and values.tree then health.info("animate is off, so the tree tab throws no rope") end
  end
  if values.agents then
    if require("straps_eyecandy.agents").owned() then
      health.ok("the :StrapsAgents styling is active")
    else
      health.info("fn.agents_render is redefined, so the plugin leaves :StrapsAgents alone")
    end
  end
  if vim.o.termguicolors then health.ok("termguicolors is on")
  else health.info("termguicolors is off, so header gradients and label colors are reduced") end
end

return M
