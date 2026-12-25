local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function setup()
  c = H.child({ home = false }, { 120, 30 })
  c.session()
  c.lua([[
    local timeline = require("straps_eyecandy.timeline")
    _G.clock = 0
    timeline.now = function() return _G.clock end
    _G.waited = 0
    require("straps.attention").wait_ms = function() return _G.waited end
    local state = require("straps.state")
    _G.at = function(ms) _G.clock = ms end
    _G.ev = function(ms, type, extra)
      _G.clock = ms
      timeline.event(_G.s, vim.tbl_extend("force", { type = type }, extra or {}))
    end
    _G.thinking = function(ms)
      state.append(_G.s, "assistant", nil, "")
      _G.ev(ms, "thinking", { turn = 1 })
    end
    _G.calls = function(...)
      for i, name in ipairs({ ... }) do state.append(_G.s, "tool_use", { id = "t" .. i, name = name }, "{}") end
    end
    _G.spans = function()
      local out = {}
      for _, span in ipairs(timeline.get(_G.s).spans) do
        local row = span.mark and timeline.mark_row(_G.s, span.mark)
        out[#out + 1] = { kind = span.kind, name = span.name, from = span.from, to = span.to, failed = span.failed or false, id = row }
      end
      return out
    end
    _G.ids = function()
      local out = {}
      for _, block in ipairs(state.list_blocks(_G.s)) do
        if block.kind == "tool_use" then out[#out + 1] = block.marker_lnum - 1 end
      end
      return out
    end
  ]])
end

local function tools(spans)
  local out = {}
  for _, span in ipairs(spans) do if span.kind == "tool" then out[#out + 1] = span end end
  return out
end

describe("timeline record", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("draws the axis, the lane label, the bars and the state into the buffer with their colors", function()
    local out = c.lua([[
      _G.ev(0, "start")
      _G.thinking(0)
      _G.calls("read_file")
      _G.ev(2000, "tool", { name = "read_file" })
      _G.ev(6000, "tool_done", { name = "read_file", is_error = false })
      _G.thinking(6000)
      _G.ev(8000, "done")
      require("straps_eyecandy.timeline").run_ended(_G.s, "ok")
      local buf = vim.api.nvim_create_buf(false, true)
      require("straps_eyecandy.timeline").draw(buf, { { buf = _G.s, depth = 0 } }, 100)
      local ns = vim.api.nvim_get_namespaces().straps_eyecandy_timeline_draw
      local groups = {}
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
        local text = vim.api.nvim_buf_get_text(buf, m[2], m[3], m[2], m[4].end_col, {})[1]
        groups[#groups + 1] = { row = m[2], text = text, group = m[4].hl_group }
      end
      return { lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false), groups = groups, lane =
        require("straps_eyecandy.highlights").lane(1), name = require("straps_eyecandy.session").name(_G.s) }
    ]])
    assert.are.equal(2, #out.lines)
    assert.truthy(out.lines[1]:find("│0s", 1, true), out.lines[1])
    local row = out.lines[2]
    assert.are.equal("⟦ " .. out.name:sub(1, 4), row:sub(1, #("⟦ " .. out.name:sub(1, 4))))
    assert.truthy(row:find("█▆", 1, true) and row:find("▆█", 1, true), row)
    assert.truthy(row:find("done 8s%s*$"), row)
    assert.truthy(row:find("█⟧", 1, true), row)
    local by = {}
    for _, g in ipairs(out.groups) do if g.row == 1 then by[#by + 1] = g end end
    assert.are.equal(out.lane, by[1].group)
    assert.truthy(by[1].text:find("⟧$"), by[1].text)
    local tool
    for _, g in ipairs(by) do if g.text:find("▆") then tool = g end end
    assert.truthy(tool and tool.group:find("^StrapsEyecandyTool"), vim.inspect(by))
    assert.are.equal("StrapsEyecandyMuted", by[#by].group)
    assert.truthy(by[#by].text:find("done 8s"), by[#by].text)
  end)

  it("names the progress hook when a chat has no timing", function()
    local out = c.lua([[
      local timeline, registry = require("straps_eyecandy.timeline"), require("straps.registry")
      local get = registry.get
      local out = { timeline.state(9999) }
      registry.get = function(name) if name == "hook.on_progress" then return { source = "return function() end" } end return get(name) end
      out[2] = timeline.state(9999)
      registry.get = function(name) if name == "hook.on_progress" then return nil end return get(name) end
      out[3] = timeline.state(9999)
      registry.get = function(name) if name == "hook.on_progress" then return { source = "return function() end" } end return get(name) end
      timeline.event(_G.s, { type = "start" })
      out[4] = timeline.state(9999)
      registry.get = get
      return out
    ]])
    assert.are.equal("no timing recorded in this Neovim", out[4])
    out[4] = nil
    assert.are.same({ "no timing recorded in this Neovim", "no timing: hook skips", "no timing: hook removed" }, out)
    for _, text in ipairs({ out[2], out[3] }) do assert(vim.api.nvim_strwidth(text) <= 23, text) end
  end)

  it("ranks a failed call shorter than one cell as failed at the cell that shows its fail mark", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      _G.thinking(0)
      _G.calls("grep")
      _G.ev(80, "tool", { name = "grep" })
      _G.ev(120, "tool_done", { name = "grep", is_error = true })
      table.insert(timeline.get(_G.s).spans, 1, { kind = "tool", name = "glob", from = 0, to = 900, mark = 1 })
      local cells = timeline.cells(_G.s, 0, 1000, 10, "StrapsEyecandyLane1")
      local col
      for i, cell in ipairs(cells) do if cell[1] == "╳" then col = i end end
      local span = timeline.span_at(_G.s, 0, 1000, 10, col)
      return { col = col, name = span and span.name, failed = span and span.failed }
    ]])
    assert.are.same({ col = 1, name = "grep", failed = true }, out)
  end)

  it("finds the span under a column at the window edges and nothing outside them", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      _G.thinking(0)
      _G.ev(500, "tool", { name = "grep" })
      _G.ev(5000, "tool_done", { name = "grep", is_error = false })
      local function kind(col) local span = timeline.span_at(_G.s, 1000, 2000, 10, col) return span and span.kind or false end
      return { kind(0), kind(1), kind(10), kind(11) }
    ]])
    assert.are.same({ false, "tool", "tool", false }, out)
  end)

  it("maps the k-th parallel tool event and the k-th tool_done to block k", function()
    local spans = c.lua([[
      _G.thinking(0)
      _G.calls("grep", "read_file")
      _G.ev(100, "tool", { name = "grep" })
      _G.ev(100, "tool", { name = "read_file" })
      _G.ev(300, "tool_done", { name = "grep", is_error = false })
      _G.ev(300, "tool_done", { name = "read_file", is_error = true })
      return { spans = _G.spans(), ids = _G.ids() }
    ]])
    local t = tools(spans.spans)
    assert.are.equal(2, #t)
    assert.are.same({ spans.ids[1], false, 100, 300 }, { t[1].id, t[1].failed, t[1].from, t[1].to })
    assert.are.same({ spans.ids[2], true, 100, 300 }, { t[2].id, t[2].failed, t[2].from, t[2].to })
  end)

  it("draws a denied serial call as a zero-length fail and gives the allowed call its own bar", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("bash", "bash")
      _G.ev(50, "gate", { name = "bash" })
      _G.ev(60, "gate", { name = "bash" })
      _G.ev(100, "tool", { name = "bash" })
      _G.ev(400, "tool_done", { name = "bash", is_error = true })
      _G.ev(400, "tool_done", { name = "bash", is_error = false })
      return { spans = _G.spans(), ids = _G.ids() }
    ]])
    local t = tools(out.spans)
    table.sort(t, function(a, b) return a.from < b.from end)
    assert.are.equal(2, #t)
    assert.are.same({ out.ids[1], true, 50, 50 }, { t[1].id, t[1].failed, t[1].from, t[1].to })
    assert.are.same({ out.ids[2], false, 100, 400 }, { t[2].id, t[2].failed, t[2].from, t[2].to })
    local model
    for _, span in ipairs(out.spans) do if span.kind == "model" then model = span end end
    assert.are.equal(50, model.to)
  end)

  it("gives two allowed calls after a denied one their own times", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("bash", "bash", "bash")
      _G.ev(10, "gate", { name = "bash" })
      _G.ev(20, "gate", { name = "bash" })
      _G.ev(30, "gate", { name = "bash" })
      _G.ev(100, "tool", { name = "bash" })
      _G.ev(200, "tool", { name = "bash" })
      _G.ev(300, "tool_done", { name = "bash", is_error = true })
      _G.ev(300, "tool_done", { name = "bash", is_error = false })
      _G.ev(300, "tool_done", { name = "bash", is_error = false })
      return { spans = _G.spans(), ids = _G.ids() }
    ]])
    local t = tools(out.spans)
    table.sort(t, function(a, b) return a.from < b.from end)
    assert.are.same({ out.ids[1], true, 10 }, { t[1].id, t[1].failed, t[1].from })
    assert.are.same({ out.ids[2], 100, 200 }, { t[2].id, t[2].from, t[2].to })
    assert.are.same({ out.ids[3], 200, 300 }, { t[3].id, t[3].from, t[3].to })
  end)

  it("resolves a denied call and an allowed call in separate segments", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("eval_lua", "eval_lua")
      _G.ev(10, "gate", { name = "eval_lua" })
      _G.ev(20, "tool_done", { name = "eval_lua", is_error = true })
      _G.ev(30, "gate", { name = "eval_lua" })
      _G.ev(40, "tool", { name = "eval_lua" })
      _G.ev(90, "tool_done", { name = "eval_lua", is_error = false })
      return { spans = _G.spans(), ids = _G.ids() }
    ]])
    local t = tools(out.spans)
    table.sort(t, function(a, b) return a.from < b.from end)
    assert.are.same({ out.ids[1], true, 10, 10 }, { t[1].id, t[1].failed, t[1].from, t[1].to })
    assert.are.same({ out.ids[2], false, 40, 90 }, { t[2].id, t[2].failed, t[2].from, t[2].to })
  end)

  it("draws a cancelled tail tool_done with no open segment on turn block k", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("grep", "bash")
      _G.ev(10, "gate", { name = "grep" })
      _G.ev(20, "tool", { name = "grep" })
      _G.ev(50, "tool_done", { name = "grep", is_error = false })
      _G.ev(60, "tool_done", { name = "bash", is_error = true })
      return { spans = _G.spans(), ids = _G.ids() }
    ]])
    local t = tools(out.spans)
    table.sort(t, function(a, b) return a.from < b.from end)
    assert.are.same({ out.ids[1], false, 20, 50 }, { t[1].id, t[1].failed, t[1].from, t[1].to })
    assert.are.same({ out.ids[2], true, 60, 60 }, { t[2].id, t[2].failed, t[2].from, t[2].to })
  end)

  it("treats a tool_done with no gate or open segment as serial", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("bash")
      _G.ev(60, "tool_done", { name = "bash", is_error = true })
      return { spans = _G.spans(), ids = _G.ids(), mode = require("straps_eyecandy.timeline").get(_G.s).turn.mode }
    ]])
    assert.are.equal("serial", out.mode)
    assert.are.same({ out.ids[1], true }, { tools(out.spans)[1].id, tools(out.spans)[1].failed })
  end)

  it("aligns a segment that a crash left open at done", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("bash")
      _G.ev(10, "gate", { name = "bash" })
      _G.ev(20, "tool", { name = "bash" })
      _G.ev(80, "done", { reason = "error" })
      return { spans = _G.spans(), ids = _G.ids(), ends = require("straps_eyecandy.timeline").get(_G.s).ends }
    ]])
    local t = tools(out.spans)
    assert.are.same({ out.ids[1], true, 20, 80 }, { t[1].id, t[1].failed, t[1].from, t[1].to })
    assert.are.equal("error", out.ends[1].reason)
  end)

  it("closes a run that ended without done with an error end", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.at(70)
      require("straps_eyecandy.timeline").run_ended(_G.s, "error")
      local r = require("straps_eyecandy.timeline").get(_G.s)
      return { to = r.spans[1].to, reason = r.ends[1].reason }
    ]])
    assert.are.same({ to = 70, reason = "error" }, out)
  end)

  it("records the time spent waiting on you as a wait span and cuts the model span there", function()
    local spans = c.lua([[
      _G.thinking(0)
      _G.waited = 300
      _G.ev(1000, "done", { reason = "ok" })
      return _G.spans()
    ]])
    assert.are.same({ "model", 0, 700 }, { spans[1].kind, spans[1].from, spans[1].to })
    assert.are.same({ "wait", 700, 1000 }, { spans[2].kind, spans[2].from, spans[2].to })
  end)

  it("cuts the model span where a wait starts when a sample, not an event, records the wait", function()
    local spans = c.lua([[
      require("straps.loop").running = function() return true end
      require("straps.attention").waiting = function() return false end
      _G.thinking(0)
      _G.waited = 300
      _G.at(1000)
      require("straps_eyecandy.timeline").sample(_G.s)
      return _G.spans()
    ]])
    assert.are.same({ "model", 0, 700 }, { spans[1].kind, spans[1].from, spans[1].to })
    assert.are.same({ "wait", 700, 1000 }, { spans[2].kind, spans[2].from, spans[2].to })
  end)

  it("marks a gated call whose tool_done never came when the next turn starts", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("bash")
      _G.ev(10, "gate", { name = "bash" })
      _G.ev(20, "tool", { name = "bash" })
      _G.thinking(500)
      local tool
      for _, span in ipairs(_G.spans()) do if span.kind == "tool" then tool = span end end
      return { id = tool and tool.id, ids = _G.ids(), to = tool and tool.to }
    ]])
    assert.are.equal(out.ids[1], out.id)
    assert.are.equal(500, out.to)
  end)

  it("marks the model span on the turn's own block after a commentary-only turn", function()
    local spans = c.lua([[
      local state = require("straps.state")
      state.append(_G.s, "assistant", nil, "")
      _G.ev(0, "thinking")
      vim.api.nvim_buf_set_lines(_G.s, -2, -1, false, { "first commentary" })
      _G.thinking(100)
      state.append(_G.s, "assistant", nil, "second")
      _G.calls("grep")
      _G.ev(150, "tool", { name = "grep" })
      _G.ev(200, "tool_done", { name = "grep", is_error = false })
      _G.ev(250, "done", { reason = "ok" })
      local out = {}
      for _, span in ipairs(require("straps_eyecandy.timeline").get(_G.s).spans) do
        if span.kind == "model" then out[#out + 1] = require("straps_eyecandy.timeline").mark_row(_G.s, span.mark) end
      end
      local blocks = state.list_blocks(_G.s)
      local assistants = {}
      for _, block in ipairs(blocks) do if block.kind == "assistant" then assistants[#assistants + 1] = block.marker_lnum - 1 end end
      return { marks = out, assistants = assistants }
    ]])
    assert.are.equal(2, #spans.marks)
    assert(spans.marks[1] ~= spans.marks[2], "both model spans marked the same block")
    assert.are.equal(spans.assistants[#spans.assistants - 1], spans.marks[2])
    assert.are.equal(spans.assistants[#spans.assistants - 2], spans.marks[1])
  end)
end)

describe("timeline model marks", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("leaves no mark on a turn whose marker core deleted before a nudge", function()
    local out = c.lua([[
      local state = require("straps.state")
      local timeline = require("straps_eyecandy.timeline")
      _G.thinking(0)
      local blocks = state.list_blocks(_G.s)
      local last = blocks[#blocks]
      vim.api.nvim_buf_set_lines(_G.s, last.marker_lnum - 1, last.last_lnum, false, {})
      state.append(_G.s, "user", nil, "[straps] nudge")
      _G.thinking(100)
      local spans = timeline.get(_G.s).spans
      return { first = spans[1].mark == nil, kind = spans[1].kind }
    ]])
    assert.are.same({ first = true, kind = "model" }, out)
  end)
end)

describe("timeline cells", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("keeps the seconds in a state that does not fit an 80-column row", function()
    local rows = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      _G.thinking(0)
      local out = {}
      for _, text in ipairs({ "waiting on you 41s", "registry_define 1m05s", "done 8s", "waiting on you 1h05m" }) do
        timeline.state = function() return text end
        local buf = vim.api.nvim_create_buf(false, true)
        timeline.draw(buf, { { buf = _G.s, depth = 0 } }, 80)
        out[#out + 1] = vim.api.nvim_buf_get_lines(buf, 1, 2, false)[1]
      end
      return out
    ]])
    assert.truthy(rows[1]:find(" waiting on … 41s%s*$"), rows[1])
    assert.truthy(rows[2]:find(" registry_… 1m05s%s*$"), rows[2])
    assert.truthy(rows[3]:find(" done 8s%s*$"), rows[3])
    assert.truthy(rows[4]:find(" waiting o… 1h05m%s*$"), rows[4])
  end)

  it("draws fail over wait over tool over model, and an end cap after the last span", function()
    local cells = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      _G.thinking(0)
      _G.calls("grep", "bash")
      _G.ev(400, "tool", { name = "grep" })
      _G.ev(400, "tool", { name = "bash" })
      _G.waited = 100
      _G.ev(600, "tool_done", { name = "grep", is_error = false })
      _G.ev(600, "tool_done", { name = "bash", is_error = true })
      _G.ev(850, "done", { reason = "ok" })
      local out = {}
      local groups = {}
      for _, cell in ipairs(timeline.cells(_G.s, 0, 1000, 10, "Lane")) do out[#out + 1] = cell[1] groups[#groups + 1] = cell[2] or "" end
      return { table.concat(out), groups }
    ]])
    assert.are.equal("████▆░╳  ⟧", cells[1])
    assert.are.same({ "Lane", "StrapsEyecandyToolRead", "StrapsEyecandyWait", "StrapsEyecandyFail", "StrapsEyecandyEndOk" },
      { cells[2][1], cells[2][5], cells[2][6], cells[2][7], cells[2][10] })
  end)

  for reason, group in pairs({ cancelled = "StrapsEyecandyMuted", error = "StrapsEyecandyFail" }) do
    it("draws the end cap of a run that ended with " .. reason .. " in " .. group, function()
      local cap = c.lua([[
        local timeline = require("straps_eyecandy.timeline")
        _G.thinking(0)
        _G.ev(850, "done", { reason = ... })
        local cells = timeline.cells(_G.s, 0, 1000, 10, "Lane")
        return { cells[10][1], cells[10][2] }
      ]], reason)
      assert.are.same({ "⟧", group }, cap)
    end)
  end
end)

describe("timeline memory", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("drops a chat's record when its buffer is wiped", function()
    local gone = c.lua([[
      _G.thinking(0)
      local buf = _G.s
      vim.cmd("enew")
      vim.api.nvim_buf_delete(buf, { force = true })
      return require("straps_eyecandy.timeline").get(buf) == nil
    ]])
    assert.is_true(gone)
  end)

  it("drops run ends older than the oldest kept span", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      timeline.CAP = 4
      for i = 0, 5 do
        _G.ev(i * 100, "start")
        _G.thinking(i * 100)
        _G.ev(i * 100 + 50, "done")
        timeline.run_ended(_G.s, "ok")
      end
      local r = timeline.get(_G.s)
      return { first = r.spans[1].from, ends = #r.ends, oldest = r.ends[1].at }
    ]])
    assert(out.ends < 6, vim.inspect(out))
    assert(out.oldest >= out.first, vim.inspect(out))
  end)

  it("starts the axis at the oldest kept span after the cap drops older ones", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      timeline.CAP = 4
      for i = 0, 5 do
        _G.ev(i * 1000, "start")
        _G.thinking(i * 1000)
        _G.ev(i * 1000 + 500, "done")
        timeline.run_ended(_G.s, "ok")
      end
      local r = timeline.get(_G.s)
      local oldest = math.huge
      for _, span in ipairs(r.spans) do oldest = math.min(oldest, span.from) end
      return { from = timeline.extent({ _G.s }), oldest = oldest }
    ]])
    assert.are.equal(out.oldest, out.from)
  end)
end)

describe("timeline edge cases", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("drops the oldest span at the cap and still closes the open ones", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      timeline.CAP = 5
      for i = 0, 3 do
        _G.thinking(i * 100)
        _G.calls("grep")
        _G.ev(i * 100 + 50, "tool", { name = "grep" })
      end
      _G.ev(500, "done", { reason = "ok" })
      local r = timeline.get(_G.s)
      local open = 0
      for _, span in ipairs(r.spans) do if not span.to then open = open + 1 end end
      return { count = #r.spans, open = open, first = r.spans[1].from }
    ]])
    assert.are.same({ count = 5, open = 0, first = 150 }, out)
  end)

  it("draws a denied call in a parallel batch as a bar that ends in a fail, in core's event order", function()
    local t = tools(c.lua([[
      _G.thinking(0)
      _G.calls("grep", "bash")
      _G.ev(100, "tool", { name = "grep" })
      _G.ev(110, "tool", { name = "bash" })
      _G.ev(900, "tool_done", { name = "grep", is_error = false })
      _G.ev(900, "tool_done", { name = "bash", is_error = true })
      return _G.spans()
    ]]))
    assert.are.equal(2, #t)
    assert.are.same({ true, 110, 900 }, { t[2].failed, t[2].from, t[2].to })
    assert.are.same({ false, 100, 900 }, { t[1].failed or false, t[1].from, t[1].to })
  end)

  it("handles a cancel during a permission prompt", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("bash", "grep")
      _G.ev(10, "gate", { name = "bash" })
      _G.waited = 500
      _G.ev(510, "tool_done", { name = "bash", is_error = true })
      _G.ev(510, "tool_done", { name = "grep", is_error = true })
      _G.ev(520, "done", { reason = "cancelled" })
      local r = require("straps_eyecandy.timeline").get(_G.s)
      return { spans = _G.spans(), ends = r.ends }
    ]])
    local t = tools(out.spans)
    table.sort(t, function(a, b) return a.from < b.from end)
    assert.are.same({ 10, true }, { t[1].from, t[1].failed })
    assert.are.same({ 510, true }, { t[2].from, t[2].failed })
    assert.are.equal("cancelled", out.ends[1].reason)
  end)

  it("ignores events it has no rule for", function()
    local count = c.lua([[
      _G.thinking(0)
      local before = #require("straps_eyecandy.timeline").get(_G.s).spans
      _G.ev(50, "steer_queued")
      return #require("straps_eyecandy.timeline").get(_G.s).spans - before
    ]])
    assert.are.equal(0, count)
  end)

  it("reports the length of the last run only", function()
    local state = c.lua([[
      require("straps.loop").running = function() return false end
      _G.ev(0, "start")
      _G.thinking(0)
      _G.ev(10000, "done", { reason = "ok" })
      _G.ev(3600000, "start")
      _G.thinking(3600000)
      _G.ev(3605000, "done", { reason = "ok" })
      return require("straps_eyecandy.timeline").state(_G.s)
    ]])
    assert.are.equal("done 5s", state)
  end)

  it("never writes an axis label over another", function()
    local axis = c.lua([[return require("straps_eyecandy.timeline").axis(0, 2 * 86400000, 40)]])
    for label in axis:gmatch("│([^│]*)") do
      assert.truthy(label == "" or label:match("^%d+h%d%dm%s*$") or label:match("^%d+s%s*$"), axis)
    end
    assert.truthy(axis:find("│0s", 1, true), axis)
  end)

  it("picks the span a cell draws when two spans meet at its edge", function()
    local kind = c.lua([[
      _G.thinking(0)
      _G.calls("grep")
      _G.ev(400, "tool", { name = "grep" })
      _G.ev(600, "tool_done", { name = "grep", is_error = false })
      _G.ev(1000, "done", { reason = "ok" })
      local timeline = require("straps_eyecandy.timeline")
      return { timeline.span_at(_G.s, 0, 1000, 10, 4).kind, timeline.span_at(_G.s, 0, 1000, 10, 5).kind }
    ]])
    assert.are.same({ "model", "tool" }, kind)
  end)

  it("returns a span with no mark so the tree tab can say there is nothing to jump to", function()
    local out = c.lua([[
      local state = require("straps.state")
      _G.thinking(0)
      local blocks = state.list_blocks(_G.s)
      local last = blocks[#blocks]
      vim.api.nvim_buf_set_lines(_G.s, last.marker_lnum - 1, last.last_lnum, false, {})
      state.append(_G.s, "user", nil, "[straps] nudge")
      _G.ev(1000, "done", { reason = "ok" })
      local span = require("straps_eyecandy.timeline").span_at(_G.s, 0, 1000, 10, 3)
      return { kind = span and span.kind, mark = span and span.mark }
    ]])
    assert.are.same({ kind = "model" }, out)
  end)
end)

describe("timeline runs", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("names each way a run ends in the state", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local out = {}
      for i, reason in ipairs({ "ok", "cancelled", "error", "max_turns", "stalled", "blank", "truncated", "refused" }) do
        _G.ev(i * 10000, "start")
        _G.ev(i * 10000 + 3000, "done", { reason = reason })
        timeline.run_ended(_G.s, reason)
        out[reason] = timeline.state(_G.s)
      end
      return out
    ]])
    assert.are.same({ ok = "done 3s", cancelled = "stopped 3s", error = "error 3s", max_turns = "turn limit 3s", stalled = "stalled 3s",
      blank = "blank 3s", truncated = "cut off 3s", refused = "refused 3s" }, out)
  end)

  it("shows an error, not the previous run, when a run ended without done", function()
    local state = c.lua([[
      _G.ev(0, "start")
      _G.thinking(0)
      _G.ev(1000, "done", { reason = "ok" })
      _G.ev(5000, "start")
      _G.thinking(5000)
      _G.ev(7000, "tool", { name = "grep" })
      require("straps.loop").running = function() return false end
      return require("straps_eyecandy.timeline").state(_G.s)
    ]])
    assert.are.equal("error 2s", state)
  end)

  it("ends a turn an earlier run left open when the next run starts", function()
    local out = c.lua([[
      _G.thinking(0)
      _G.calls("grep")
      _G.ev(200, "tool", { name = "grep" })
      _G.ev(3600000, "start")
      local r = require("straps_eyecandy.timeline").get(_G.s)
      local tool
      for _, span in ipairs(r.spans) do if span.kind == "tool" then tool = span end end
      return { to = tool.to, reason = r.ends[1] and r.ends[1].reason }
    ]])
    assert.are.same({ to = 200, reason = "error" }, out)
  end)

  it("adds no wait span for waiting that happened before the record began", function()
    local kinds = c.lua([[
      _G.waited = 5000
      _G.thinking(0)
      local out = {}
      for _, span in ipairs(require("straps_eyecandy.timeline").get(_G.s).spans) do out[#out + 1] = span.kind end
      return out
    ]])
    assert.are.same({ "model" }, kinds)
  end)

  it("draws an open wait up to now", function()
    local cells = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      require("straps.attention").waiting = function() return true end
      _G.waited = 400
      _G.at(1000)
      local out = {}
      for _, cell in ipairs(timeline.cells(_G.s, 0, 1000, 10, "Lane")) do out[#out + 1] = cell[1] end
      return table.concat(out)
    ]])
    assert.are.equal("██████░░░░", cells)
  end)

  it("deletes the jump marks of spans the cap drops", function()
    local count = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      timeline.CAP = 2
      for i = 0, 4 do
        _G.thinking(i * 100)
        _G.calls("grep")
        _G.ev(i * 100 + 10, "tool", { name = "grep" })
        _G.ev(i * 100 + 20, "tool_done", { name = "grep", is_error = false })
      end
      return #vim.api.nvim_buf_get_extmarks(_G.s, timeline.ns, 0, -1, {})
    ]])
    assert(count <= 2, "marks left: " .. count)
  end)

  it("jumps to the call, not the wait, from a cell where both draw", function()
    local kind = c.lua([[
      _G.thinking(0)
      _G.calls("grep")
      _G.ev(100, "tool", { name = "grep" })
      _G.waited = 400
      _G.ev(900, "tool_done", { name = "grep", is_error = false })
      _G.ev(1000, "done", { reason = "ok" })
      return require("straps_eyecandy.timeline").span_at(_G.s, 0, 1000, 10, 7).kind
    ]])
    assert.are.equal("tool", kind)
  end)
end)

describe("timeline state while running", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("names the newest open call, then thinking, then the wait", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      require("straps.loop").running = function() return true end
      local out = {}
      _G.thinking(0)
      _G.at(2000)
      out[#out + 1] = timeline.state(_G.s)
      _G.calls("grep", "bash")
      _G.ev(2000, "gate", { name = "grep" })
      _G.ev(2000, "gate", { name = "bash" })
      _G.ev(2100, "tool", { name = "grep" })
      _G.ev(2600, "tool", { name = "bash" })
      _G.at(5600)
      out[#out + 1] = timeline.state(_G.s)
      require("straps.attention").waiting = function() return true end
      _G.waited = 1000
      _G.ev(6600, "steer_queued", {})
      _G.at(7600)
      out[#out + 1] = timeline.state(_G.s)
      return out
    ]])
    assert.are.same({ "thinking 2s", "bash 3s", "waiting on you 2s" }, out)
  end)

  it("counts one wait from its start when two events arrive during it", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      require("straps.attention").waiting = function() return true end
      _G.waited = 1000
      _G.ev(2000, "steer_queued", {})
      _G.waited = 3000
      _G.ev(4000, "steer_queued", {})
      _G.at(5000)
      return timeline.state(_G.s)
    ]])
    assert.are.equal("waiting on you 4s", out)
  end)

  it("draws no wait for waiting that happened between runs", function()
    local out = c.lua([[
      _G.ev(0, "start")
      _G.thinking(0)
      _G.ev(1000, "done")
      require("straps_eyecandy.timeline").run_ended(_G.s, "ok")
      _G.waited = 8000
      _G.ev(600000, "start")
      local waits = 0
      for _, span in ipairs(_G.spans()) do if span.kind == "wait" then waits = waits + 1 end end
      return waits
    ]])
    assert.are.equal(0, out)
  end)

  it("places a wait that ends inside a parallel batch where it happened", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local attention = require("straps.attention")
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      _G.calls("pa", "pb")
      _G.ev(1000, "tool", { name = "pa" })
      _G.ev(1001, "tool", { name = "pb" })
      attention.waiting = function() return false end
      _G.waited = 10000
      _G.at(11001)
      timeline.sample(_G.s)
      _G.ev(71001, "tool_done", { name = "pa", is_error = false })
      _G.ev(71001, "tool_done", { name = "pb", is_error = false })
      local waits = {}
      for _, span in ipairs(_G.spans()) do if span.kind == "wait" then waits[#waits + 1] = { span.from, span.to } end end
      return waits
    ]])
    assert.are.same({ { 1001, 11001 } }, out)
  end)

  it("samples waits when the statusline of a chat redraws", function()
    local out = c.lua([[
      local attention = require("straps.attention")
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      attention.waiting = function() return false end
      _G.waited = 3000
      _G.at(5000)
      vim.cmd("redrawstatus!")
      local waits = {}
      for _, span in ipairs(_G.spans()) do if span.kind == "wait" then waits[#waits + 1] = { span.from, span.to } end end
      return waits
    ]])
    assert.are.same({ { 2000, 5000 } }, out)
  end)

  it("counts only the second wait when a sample, not an event, ends the first", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local attention = require("straps.attention")
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      attention.waiting = function() return true end
      _G.waited = 1000
      _G.ev(2000, "steer_queued", {})
      _G.waited = 1500
      attention.waiting = function() return false end
      _G.at(2500)
      timeline.sample(_G.s)
      attention.waiting = function() return true end
      _G.waited = 3500
      _G.at(62000)
      return timeline.state(_G.s)
    ]])
    assert.are.equal("waiting on you 2s", out)
  end)

  it("counts only the second wait when a run waits twice", function()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local attention = require("straps.attention")
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      attention.waiting = function() return true end
      _G.waited = 1000
      _G.ev(2000, "steer_queued", {})
      attention.waiting = function() return false end
      _G.ev(3000, "steer_queued", {})
      attention.waiting = function() return true end
      _G.waited = 2000
      _G.ev(60000, "steer_queued", {})
      _G.at(62000)
      return timeline.state(_G.s)
    ]])
    assert.are.equal("waiting on you 3s", out)
  end)
end)

describe("timeline state in a parallel batch", function()
  before_each(setup)
  after_each(function() c.stop() end)

  it("names the call that started last", function()
    local state = c.lua([[
      require("straps.loop").running = function() return true end
      _G.thinking(0)
      _G.calls("grep", "bash")
      _G.ev(100, "tool", { name = "grep" })
      _G.ev(110, "tool", { name = "bash" })
      _G.at(3110)
      return require("straps_eyecandy.timeline").state(_G.s)
    ]])
    assert.are.equal("bash 3s", state)
  end)
end)

describe("timeline through core's loop", function()
  local c
  after_each(function() c.stop() end)

  local function run(read)
    c = H.child({ home = false }, { 140, 40 })
    c.session()
    c.lua([[
      local read = ...
      local registry = require("straps.registry")
      for _, name in ipairs({ "pa", "pb" }) do
        registry.define({ name = "tool." .. name, kind = "tool", capability = "agent_tool", read = read, doc = "probe", input_schema = { type = "object", properties
          = {} },
          source = "return function(_, ctx) local t = { from = vim.uv.hrtime() / 1e6 } _G.real = _G.real or {} _G.real['" .. name
            .. "'] = t vim.uv.update_time() ctx.await(function(done) vim.defer_fn(function() t.to = vim.uv.hrtime() / 1e6 done() end, "
            .. (name == "pa" and 50 or 300) .. ") end) return 'ok' end" })
        registry.grant(_G.s, registry.tool_grant_key(name))
      end
      _G.turn = 0
      registry.define({ name = "fn.provider", kind = "fn", source = [=[return function()
        _G.turn = _G.turn + 1
        if _G.turn == 1 then
          return { stop_reason = "tool_use", content = {
            { type = "tool_use", id = "a1", name = "pa", input = {} },
            { type = "tool_use", id = "b1", name = "pb", input = {} } } }
        end
        return { stop_reason = "end_turn", content = { { type = "text", text = "done" } } }
      end]=] })
      require("straps.state").append(_G.s, "user", nil, "go")
      require("straps.loop").start(_G.s)
    ]], read)
    assert(vim.wait(5000, function() return c.lua([[return not require("straps.loop").running(_G.s)]]) end, 50), "run did not finish")
    return c.lua([[
      local r = require("straps_eyecandy.timeline").get(_G.s)
      local tools, models, ends = {}, 0, {}
      for _, span in ipairs(r.spans) do
        if span.kind == "tool" then tools[span.name] = { from = span.from, to = span.to } end
        if span.kind == "model" then models = models + 1 end
      end
      for _, e in ipairs(r.ends) do ends[#ends + 1] = e.reason end
      local last_model, last_assistant
      for _, span in ipairs(r.spans) do if span.kind == "model" then last_model = span end end
      for _, block in ipairs(require("straps.state").list_blocks(_G.s)) do
        if block.kind == "assistant" then last_assistant = block.marker_lnum - 1 end
      end
      local mark = last_model and last_model.mark and require("straps_eyecandy.timeline").mark_row(_G.s, last_model.mark)
      return { tools = tools, models = models, ends = ends, mark = mark or false, assistant = last_assistant, real = _G.real }
    ]])
  end

  it("draws no wait for a prompt answered between two real runs", function()
    run(true)
    local waits = c.lua([[
      _G.turn = 0
      _G.rel = require("straps.attention").wait({ bufnr = _G.s }, "question")
      vim.wait(400)
      _G.rel()
      require("straps.state").append(_G.s, "user", nil, "again")
      require("straps.loop").start(_G.s)
      assert(vim.wait(5000, function() return not require("straps.loop").running(_G.s) end, 50), "run did not finish")
      local out = 0
      for _, span in ipairs(require("straps_eyecandy.timeline").get(_G.s).spans) do
        if span.kind == "wait" then out = out + 1 end
      end
      return out
    ]])
    assert.are.equal(0, waits)
  end)

  it("draws both bars of a parallel batch from the batch's start to its end", function()
    local out = run(true)
    assert.are.same({ "ok" }, out.ends)
    assert.are.equal(2, out.models)
    assert.are.equal(out.assistant, out.mark)
    local start = math.min(out.real.pa.from, out.real.pb.from)
    local finish = math.max(out.real.pa.to, out.real.pb.to)
    for _, name in ipairs({ "pa", "pb" }) do
      assert(out.tools[name].from <= start + 1, vim.inspect(out))
      assert(out.tools[name].to >= finish - 1, vim.inspect(out))
    end
  end)

  it("starts each serial call's bar after the one before it ends", function()
    local out = run(false)
    assert.are.same({ "ok" }, out.ends)
    assert(out.tools.pb.from >= out.tools.pa.to, vim.inspect(out))
    for _, name in ipairs({ "pa", "pb" }) do
      assert(out.tools[name].from <= out.real[name].from + 1, vim.inspect(out))
      assert(out.tools[name].to >= out.real[name].to - 1, vim.inspect(out))
    end
    assert(out.tools.pa.to <= out.real.pb.from + 1, vim.inspect(out))
  end)
end)
