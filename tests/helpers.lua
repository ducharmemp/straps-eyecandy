vim.env.XDG_CONFIG_HOME = vim.fn.tempname()
vim.env.XDG_STATE_HOME = vim.fn.tempname()
vim.env.XDG_DATA_HOME = vim.fn.tempname()
for _, name in ipairs({ "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME" }) do vim.fn.mkdir(vim.env[name], "p") end

for _, name in ipairs({ "ANTHROPIC_API_KEY", "OPENAI_API_KEY", "LLAMACPP_API_KEY", "LLAMA_API_KEY" }) do vim.env[name] = nil end

local here = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(here, ":p:h:h")
local straps_root = vim.env.STRAPS_ROOT
if not straps_root or straps_root == "" then
  straps_root = vim.fn.fnamemodify(root .. "/../straps", ":p"):gsub("/$", "")
end
assert(vim.fn.isdirectory(straps_root .. "/lua/straps") == 1, "no straps checkout at " .. straps_root .. " (set STRAPS_ROOT)")
local render_root = vim.env.STRAPS_RENDER_ROOT
if not render_root or render_root == "" then
  render_root = vim.fn.fnamemodify(root .. "/../straps-render.nvim", ":p"):gsub("/$", "")
end
assert(vim.fn.isdirectory(render_root .. "/lua/straps-render") == 1, "no straps-render checkout at " .. render_root .. " (set STRAPS_RENDER_ROOT)")

vim.opt.rtp:prepend(render_root)
vim.opt.rtp:prepend(straps_root)
vim.opt.rtp:prepend(root)
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;"
  .. straps_root .. "/lua/?.lua;" .. straps_root .. "/lua/?/init.lua;" .. package.path

local layout_root = vim.env.STRAPS_LAYOUT_ROOT
if layout_root == "" then layout_root = nil end
assert(not layout_root or vim.fn.isdirectory(layout_root .. "/lua/straps_layout") == 1,
  "no straps-layout checkout at " .. tostring(layout_root) .. " (set or unset STRAPS_LAYOUT_ROOT)")

local H = { root = root, straps_root = straps_root, render_root = render_root, layout_root = layout_root }

local BOOT = [[
  local opts, real_provider = ...
  vim.o.termguicolors = true
  vim.o.mouse = "a"
  vim.o.swapfile = false
  vim.cmd("filetype plugin on")
  require("straps").setup({ session_dir = vim.fn.tempname(), terminal_status = false })
  require("straps-render").setup()
  vim.cmd.runtime("plugin/straps.lua")
  vim.cmd.runtime("plugin/straps_eyecandy.lua")
  _G.sends, _G.holding = 0, {}
  if not real_provider then require("straps.registry").define({ name = "fn.provider", kind = "fn", source = [=[return function(req, ctx)
    _G.sends = _G.sends + 1
    if _G.hold then ctx.await(function(done)
      _G.holding[#_G.holding + 1] = done
      ctx.on_cancel(function() done() end)
    end) end
    return { stop_reason = "end_turn", content = { { type = "text", text = "the stub reply" } } }
  end]=] }) end
  require("straps_eyecandy").setup(opts)
]]

function H.child(opts, size, args, real_provider)
  local child = {}
  local command = { vim.env.NVIM_PROG or vim.v.progpath, "--embed", "-u", "NONE", "-i", "NONE" }
  if vim.env.NVIM_PROG then command = vim.list_extend({ "env", "-u", "VIMRUNTIME" }, command) end
  vim.list_extend(command, args or {})
  child.job = vim.fn.jobstart(command, { rpc = true })
  size = size or { 80, 24 }
  vim.rpcrequest(child.job, "nvim_ui_attach", size[1], size[2], { rgb = true })

  function child.lua(code, ...)
    local value = vim.rpcrequest(child.job, "nvim_exec_lua", code, { ... })
    if value == vim.NIL then return nil end
    return value
  end

  function child.waits_for_key()
    local mode = vim.rpcrequest(child.job, "nvim_get_mode")
    return mode.blocking or mode.mode:find("^r") ~= nil
  end

  function child.settle(ms)
    vim.wait(ms or 120, function() return false end, 10)
  end

  function child.flush()
    if vim.rpcrequest(child.job, "nvim_get_mode").blocking then return end
    child.lua([[vim.schedule(function() _G.flushed = true end)]])
    assert(vim.wait(1500, function()
      return child.lua([[local done = _G.flushed _G.flushed = nil return done]])
    end, 5), "child did not process queued events")
  end
  function child.input(keys)
    vim.rpcrequest(child.job, "nvim_input", keys)
    child.flush()
  end

  function child.mode()
    return vim.rpcrequest(child.job, "nvim_get_mode").mode
  end

  function child.screen()
    return child.lua([[
      local out = {}
      for row = 1, vim.o.lines do
        local line = {}
        for col = 1, vim.o.columns do line[col] = vim.fn.screenstring(row, col) end
        out[row] = (table.concat(line):gsub("%s+$", ""))
      end
      return out
    ]])
  end

  function child.find(text, from)
    for row, line in ipairs(child.screen()) do
      local at = row >= (from or 1) and line:find(text, 1, true)
      if at then return row, vim.fn.strdisplaywidth(line:sub(1, at - 1)) + 1 end
    end
  end

  function child.see(text, from)
    local row, col
    vim.wait(1500, function()
      row, col = child.find(text, from)
      return row ~= nil
    end, 25)
    return row, col
  end

  function child.click(text, times, from)
    local row, col = child.see(text, from)
    assert(row, "not on screen: " .. text .. "\n" .. table.concat(child.screen(), "\n"))
    for _ = 1, times or 1 do child.mouse(row, col + 1) end
    child.settle(200)
  end

  function child.mouse(row, col, release_row)
    for _, kind in ipairs({ "press", "release" }) do
      local at = kind == "release" and release_row or row
      vim.rpcrequest(child.job, "nvim_input_mouse", "left", kind, "", 0, at - 1, col - 1)
      if release_row and kind == "press" then child.flush() end
    end
    child.settle(60)
  end

  function child.session()
    child.lua([[vim.cmd("Straps") vim.cmd("only") _G.s = vim.api.nvim_get_current_buf()]])
    child.flush()
    assert(not child.waits_for_key(), "opening a session blocked input")
  end

  function child.transcript()
    return child.lua([[return table.concat(require("straps.state").transcript_lines(_G.s), "\n")]])
  end

  function child.draft()
    return child.lua([[return require("straps.state").draft_text(_G.s)]])
  end

  function child.stop()
    vim.fn.jobstop(child.job)
  end

  child.lua([[for _, path in ipairs({ ... }) do vim.opt.rtp:prepend(path) end]], render_root, straps_root, root)
  if opts ~= false then child.lua(BOOT, opts or {}, real_provider or false) end
  child.flush()
  return child
end

return H
