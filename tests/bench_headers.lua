local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local WARM_MS, MEASURE_MS, STREAM_MS, KIDS, STREAMING, EXCHANGES = 4000, 10000, 40, 4, 2, 40
local json = vim.env.STRAPS_BENCH_JSON_RTP
if not json or vim.fn.filereadable(json .. "/parser/json.so") == 0 or vim.fn.filereadable(json .. "/queries/json/highlights.scm") == 0 then
  io.write("set STRAPS_BENCH_JSON_RTP to a directory that holds parser/json.so and queries/json/highlights.scm\n")
  os.exit(1)
end
local BLOCK_LINES, FENCE = tonumber(vim.env.STRAPS_BENCH_BLOCK_LINES) or 0, vim.env.STRAPS_BENCH_FENCE == "1"
local c = H.child({ home = false }, { 220, 70 }, { "--cmd", "set rtp^=" .. json })
c.lua([=[
  local loop = require("straps.loop")
  _G.live, _G.all = {}, {}
  loop.running = function(buf) return _G.busy and _G.live[buf] == true end
  loop.running_sessions = function() return _G.busy and vim.deepcopy(_G.all) or {} end
]=])
c.session()
c.lua([=[
  local state, api = require("straps.state"), vim.api
  local kids, exchanges = ...
  local prose = table.concat({
    "Here is the **plan** for the `room()` change, with a [link](https://example.com/a) and some *emphasis* in it.", "", "## Findings", "",
    "- first item with `inline code` and **bold text**", "- second item, long enough to wrap past the edge of a narrow window when one shows it", "",
    "```lua", "local function room(buf)", "  return vim.fn.getwininfo(vim.fn.bufwinid(buf))[1].width", "end", "```", "",
  }, "\n")
  _G.prose = prose
  local function fill(buf, count)
    for i = 1, count do
      state.append(buf, "user", nil, "question " .. i)
      state.append(buf, "assistant", nil, prose:rep(3))
      state.append(buf, "tool_use", { id = "c" .. i, name = i % 2 == 0 and "bash" or "edit_file" }, "{}")
      state.append(buf, "tool_result", { id = "c" .. i, is_error = i % 7 == 0 }, "out\nmore output\n")
      state.append(buf, "assistant", nil, prose)
    end
  end
  _G.live[_G.s], _G.all[1] = true, _G.s
  fill(_G.s, exchanges)
  vim.cmd("tab split")
  for i = 1, kids do
    local kid = state.new_session({})
    vim.b[kid].straps_parent = _G.s
    fill(kid, math.floor(exchanges / 2))
    _G.live[kid], _G.all[i + 1] = true, kid
    vim.cmd("belowright sbuffer " .. kid)
  end
  vim.cmd("wincmd =")
  for _, win in ipairs(api.nvim_list_wins()) do
    api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(api.nvim_win_get_buf(win)), 0 })
  end
]=], KIDS, EXCHANGES)
c.settle(1500)
c.lua([=[
  local state, api = require("straps.state"), vim.api
  local every, streaming, block_lines, fence = ...
  _G.busy = true
  local streamed = {}
  for i, buf in ipairs(_G.all) do
    api.nvim_exec_autocmds("User", { pattern = "StrapsRunStart", data = { bufnr = buf } })
    if buf == _G.s then
      for call = 1, 3 do state.append(buf, "tool_use", { id = "agent" .. call, name = "agent" }, "{}") end
    elseif i - 1 <= streaming then
      state.append(buf, "assistant", nil, "")
      if block_lines > 0 then state.append_text(buf, (_G.prose .. "\n"):rep(math.ceil(block_lines / 13)), true) end
      if fence then state.append_text(buf, "```lua\n", true) end
      streamed[#streamed + 1] = buf
    else
      state.append(buf, "tool_use", { id = "last", name = "bash" }, "{}")
      state.append(buf, "tool_result", { id = "last" }, "out")
    end
    require("straps_eyecandy.statusline").progress(buf, { type = "thinking", turn = 1, max = 50 })
  end
  local pieces, sent = {}, 0
  for piece in ("Streamed **bold** `code` words and a [link](https://example.com), then more text.\n\n- an item\n"):gmatch("%S*%s*") do
    if piece ~= "" then pieces[#pieces + 1] = piece end
  end
  _G.stream = vim.uv.new_timer()
  _G.stream:start(every, every, vim.schedule_wrap(function()
    sent = sent + 1
    for _, buf in ipairs(streamed) do
      state.append_text(buf, pieces[sent % #pieces + 1], true)
      for _, win in ipairs(vim.fn.win_findbuf(buf)) do api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(buf), 0 }) end
    end
  end))
]=], STREAM_MS, STREAMING, BLOCK_LINES, FENCE)
c.settle(WARM_MS)
c.lua([=[
  local hrtime, api = vim.uv.hrtime, vim.api
  local measured = { late = 0, longest = 0, headers_ms = 0, header_calls = 0, other_tab_calls = 0, tree_changes = 0, status_redraws = 0 }
  _G.measured = measured
  local getwininfo = vim.fn.getwininfo
  rawset(vim.fn, "getwininfo", function(win, ...)
    if not debug.getinfo(2, "S").short_src:find("headers.lua$") then return getwininfo(win, ...) end
    measured.header_calls = measured.header_calls + 1
    if win and api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage() then measured.other_tab_calls = measured.other_tab_calls + 1 end
    local from = hrtime()
    local info = getwininfo(win, ...)
    measured.headers_ms = measured.headers_ms + (hrtime() - from) / 1e6
    return info
  end)
  local highlighter = vim.treesitter.highlighter
  local changed = highlighter.on_changedtree
  highlighter.on_changedtree = function(...)
    measured.tree_changes = measured.tree_changes + 1
    return changed(...)
  end
  local meta = getmetatable(vim.cmd)
  local call = meta.__call
  meta.__call = function(self, cmd, ...)
    if cmd == "redrawstatus!" then measured.status_redraws = measured.status_redraws + 1 end
    return call(self, cmd, ...)
  end
  local nvim_cmd = api.nvim_cmd
  api.nvim_cmd = function(cmd, ...)
    if cmd.cmd == "redrawstatus" then measured.status_redraws = measured.status_redraws + 1 end
    return nvim_cmd(cmd, ...)
  end
  local last = hrtime()
  _G.beat = vim.uv.new_timer()
  _G.beat:start(10, 10, function()
    local now = hrtime()
    local gap = (now - last) / 1e6
    last = now
    measured.longest = math.max(measured.longest, gap)
    if gap > 10 then measured.late = measured.late + gap - 10 end
  end)
  measured.from, measured.cpu = hrtime(), os.clock()
]=])
c.settle(MEASURE_MS)
local out = c.lua([=[
  local measured = _G.measured
  measured.wall = (vim.uv.hrtime() - measured.from) / 1e6
  measured.cpu = (os.clock() - measured.cpu) * 1e3
  return measured
]=])
io.write(("cpu %.1f%%, 10 ms timer late %.1f%%, longest stall %.0f ms, headers getwininfo %d calls %.0f ms with %d on another tab's windows, "):format(
  100 * out.cpu / out.wall, 100 * out.late / out.wall, out.longest, out.header_calls, out.headers_ms, out.other_tab_calls))
io.write(("%d tree changes, %d redrawstatus commands\n"):format(out.tree_changes, out.status_redraws))
c.stop()
