local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local ACTIVE_MS, ASLEEP_MS = 9000, 3000
local c = H.child({ home = false, critter = true }, { 100, 40 })
c.lua([=[
  _G.spent = 0
  local critter, headers = require("straps_eyecandy.critter"), require("straps_eyecandy.headers")
  local depth = 0
  for _, target in ipairs({ { critter, "frame" }, { headers, "frames" }, { headers, "frame" }, { require("straps_eyecandy.ticker").smooth, "step" } }) do
    local real = target[1][target[2]]
    target[1][target[2]] = function(...)
      if depth > 0 then return real(...) end
      depth = depth + 1
      local from = vim.uv.hrtime()
      local result = real(...)
      _G.spent, depth = _G.spent + (vim.uv.hrtime() - from) / 1e6, depth - 1
      return result
    end
  end
  local loop = require("straps.loop")
  loop.running = function(buf) return _G.busy and buf == _G.s end
  loop.running_sessions = function() return _G.busy and vim.list_extend({ _G.s }, _G.kids) or {} end
]=])
c.session()
c.lua([[
  local state = require("straps.state")
  _G.kids, _G.count = {}, 0
  function _G.event()
    _G.count = _G.count + 1
    local id = "c" .. math.floor(_G.count / 2)
    if _G.count % 10 == 1 then return state.append(_G.s, "assistant", nil, ("words "):rep(30)) end
    if _G.count % 2 == 0 then return state.append(_G.s, "tool_use", { id = id, name = _G.count % 4 == 0 and "bash" or "edit_file" }, "{}") end
    state.append(_G.s, "tool_result", { id = id, is_error = _G.count % 7 == 0 }, "out")
  end
  state.append(_G.s, "user", nil, "question")
  state.append(_G.s, "assistant", nil, "answer")
  for _ = 1, 30 do _G.event() end
  for i = 1, 2 do
    local kid = state.new_session({})
    vim.b[kid].straps_parent = _G.s
    _G.kids[i] = kid
  end
  _G.busy = true
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
]])
c.settle(500)
local function measure(ms, every)
  c.lua([[_G.spent = 0]])
  local from = vim.uv.hrtime()
  while (vim.uv.hrtime() - from) / 1e6 < ms do
    if every then c.lua([[_G.event()]]) end
    c.settle(every or ms)
  end
  return c.lua([[return _G.spent]]) / ((vim.uv.hrtime() - from) / 1e9)
end
local active = measure(ACTIVE_MS, 600)
c.lua([[_G.busy = false require("straps_eyecandy.critter").SLEEP_MS = 100]])
c.settle(6000)
local asleep = measure(ASLEEP_MS)
io.write(("active %.1f ms/s, asleep %.1f ms/s, %s\n"):format(active, asleep, vim.inspect(c.lua([[return vim.tbl_map(function(s) return s.name end, require("straps_eyecandy.critter").sprites())]]))))
c.stop()
