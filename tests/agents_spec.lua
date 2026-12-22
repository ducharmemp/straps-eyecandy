local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function start(opts)
  c = H.child(vim.tbl_extend("force", { home = false }, opts or {}), { 100, 30 })
  c.session()
  c.lua([[
    vim.cmd("tabnew") vim.cmd("Straps") _G.kid = vim.api.nvim_get_current_buf() vim.b[_G.kid].straps_parent = _G.s vim.cmd("tabclose")
    require("straps.ui").session_info = function(buf) return buf == _G.kid and { context_pct = 50 } or {} end
    vim.cmd("StrapsAgents")
    vim.cmd("only")
  ]])
  c.settle(300)
end

describe("agents list", function()
  after_each(function() c.stop() end)

  it("draws the heading as a strap like the session buffer", function()
    start()
    assert.truthy(c.see("━━⟦ Agents ⟧"), table.concat(c.screen(), "\n"))
  end)

  it("draws each agent with tree guides, a bracketed title, a context gauge and its state", function()
    start()
    local screen = table.concat(c.screen(), "\n")
    local kid = c.lua([[return require("straps_eyecandy.session").name(_G.kid)]])
    local row = c.see("┣━∙ ⟦ " .. kid:sub(1, 10))
    assert.truthy(row, screen)
    local line = c.screen()[row]
    assert.truthy(line:find("═══╸", 1, true), line)
    local gauge = c.lua([[
      local out = ""
      for _, chunk in ipairs(require("straps_eyecandy.agents").gauge(50, 8)) do out = out .. chunk[1] end
      return out
    ]])
    assert.are.equal("═══╸      50%", gauge)
    local over = c.lua([[
      local out = ""
      for _, chunk in ipairs(require("straps_eyecandy.agents").gauge(130, 8)) do out = out .. chunk[1] end
      return out
    ]])
    assert.are.equal("═══════╸ 130%", over)
    assert.truthy(line:find("50%", 1, true), line)
    assert.truthy(line:find("idle", 1, true), line)
  end)

  it("shows needs you for a queued permission review and for an open question", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local dock = require("straps.dock")
      local has = dock.has_permission
      dock.has_permission = function(b) return b == _G.kid end
      local queued = select(2, agents.state(_G.kid))
      dock.has_permission = has
      local attention = require("straps.attention")
      local waiting = attention.waiting
      attention.waiting = function(b) return b == _G.kid end
      local asked = select(2, agents.state(_G.kid))
      attention.waiting = waiting
      return { queued = queued, asked = asked, plain = select(2, agents.state(_G.kid)) }
    ]])
    assert.are.same({ queued = "needs you", asked = "needs you", plain = "idle" }, out)
  end)

  it("draws nested guides and the word for each way a run ends", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      vim.cmd("tabnew") vim.cmd("Straps") local grand = vim.api.nvim_get_current_buf() vim.b[grand].straps_parent = _G.kid vim.cmd("tabclose")
      local function text(buf)
        local s = ""
        for _, chunk in ipairs(agents.row(buf, 90)) do s = s .. chunk[1] end
        return s
      end
      local words = {}
      for _, reason in ipairs({ "ok", "cancelled", "error" }) do
        vim.b[_G.kid].straps_run_reason = reason
        words[reason] = text(_G.kid)
      end
      return { nested = text(grand), words = words }
    ]])
    assert.truthy(out.nested:find("┃ ┣━", 1, true), out.nested)
    assert.truthy(out.words.ok:find("done", 1, true), out.words.ok)
    assert.truthy(out.words.cancelled:find("stopped", 1, true), out.words.cancelled)
    assert.is_nil(out.words.error:find("done", 1, true), out.words.error)
    assert.is_nil(out.words.error:find("stopped", 1, true), out.words.error)
    assert.truthy(out.words.error:find("error", 1, true), out.words.error)
    local ends = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local out = {}
      for _, reason in ipairs({ "ok", "cancelled", "error", "max_turns" }) do
        vim.b[_G.kid].straps_run_reason = reason
        local _, word, group = agents.ended(_G.kid)
        out[reason] = word .. " " .. group
      end
      return out
    ]])
    assert.are.same({ ok = "done StrapsEyecandyEndOk", cancelled = "stopped StrapsEyecandyMuted", error = "error StrapsEyecandyFail",
      max_turns = "turn limit StrapsEyecandyFail" }, ends)
  end)

  it("keeps the cursor line highlight under the overlay", function()
    start()
    local mode = c.lua([[
      local ns = vim.api.nvim_get_namespaces().straps_eyecandy_agents
      local captured
      local set = vim.api.nvim_buf_set_extmark
      vim.api.nvim_buf_set_extmark = function(buf, id, row, col, opts)
        if id == ns then captured = opts.hl_mode end
        return set(buf, id, row, col, opts)
      end
      vim.cmd("redraw!")
      vim.api.nvim_buf_set_extmark = set
      return captured
    ]])
    assert.are.equal("combine", mode)
  end)

  it("ends a wide row with the chat's weave and drops it before it shortens a title", function()
    start()
    local function row(width, title)
      return c.lua([[
        local width, title = ...
        require("straps_eyecandy.session").name = function() return title end
        local out = ""
        for _, chunk in ipairs(require("straps_eyecandy.agents").row(_G.kid, width)) do out = out .. chunk[1] end
        return { text = out, weave = " " .. table.concat((require("straps_eyecandy.rack").weave(vim.api.nvim_buf_get_name(_G.kid)))) }]], width, title)
    end
    local wide = row(100, "short")
    assert(vim.endswith(wide.text, wide.weave), wide.text)
    assert.are.equal(100, vim.fn.strdisplaywidth(wide.text))
    local full
    for length = 20, 90 do
      local tight = row(100, ("t"):rep(length))
      if not vim.endswith(tight.text, tight.weave) then full = full or tight.text end
      if full then assert(not vim.endswith(tight.text, tight.weave)) end
      if length == 60 then assert(not tight.text:find("…", 1, true), tight.text) end
      assert.are.equal(100, vim.fn.strdisplaywidth(tight.text))
    end
    assert(full and not full:find("…", 1, true), full)
    local narrow = row(59, "short")
    assert(not vim.endswith(narrow.text, narrow.weave), narrow.text)
  end)

  it("ends a closed fold row with its row count", function()
    start()
    c.lua([[
      local agents = require("straps.agents")
      local buf = vim.api.nvim_get_current_buf()
      for lnum = 1, vim.api.nvim_buf_line_count(buf) do
        local entry = agents.line(buf, lnum)
        if entry and entry.bufnr == _G.s then vim.api.nvim_win_set_cursor(0, { lnum, 0 }) vim.cmd("normal! zc") break end
      end
    ]])
    c.settle(100)
    local row = c.see("· 1 row")
    local line = c.screen()[row]
    assert.truthy(line:find("⟦ .- ⟧%s+idle · 1 row$") or line:find("⟦ .- ⟧%s+idle · 1 row%s"), line)
    assert.is_nil(line:find("▾", 1, true), line)
  end)

  it("leaves the core list alone when agents is off", function()
    start({ agents = false })
    assert.is_nil(c.find("━━⟦ Agents ⟧"))
    assert.truthy(c.find("Agents · "))
  end)

  it("redraws the list during a run with the tree tab and statusline off", function()
    start({ tree = false, statusline = false, headers = false, tabline = false })
    c.lua([[
      _G.redraws = 0
      local redraw = vim.api.nvim__redraw
      vim.api.nvim__redraw = function(opts) if opts and opts.win then _G.redraws = _G.redraws + 1 end return redraw(opts) end
      _G.hold = true
      require("straps.state").append(_G.kid, "user", nil, "go")
      require("straps.provenance").start(_G.kid)
    ]])
    c.settle(600)
    assert(c.lua([[return _G.redraws]]) > 1, "the list did not redraw")
  end)

  it("shows a running agent with the working color and one that needs you with the wait color", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local loop = require("straps.loop")
      local running = loop.running
      loop.running = function(b) return b == _G.kid or running(b) end
      local _, word1, group1 = agents.state(_G.kid)
      vim.b[_G.kid].straps_phase = "grep"
      _G.phase = select(2, agents.state(_G.kid))
      vim.b[_G.kid].straps_phase = nil
      require("straps.attention").permission_wait = function(b) return b == _G.kid end
      local glyph2, word2, group2 = agents.state(_G.kid)
      return { word1, group1, glyph2, word2, group2 }
    ]])
    assert.are.same({ "running", "StrapsEyecandyWorkingFg", "◆", "needs you", "StrapsEyecandyWait" }, out)
    assert.are.equal("grep", c.lua([[return _G.phase]]))
  end)

  it("leaves the list alone when you define your own fn.agents_render", function()
    start()
    c.lua([[
      require("straps.registry").define({ name = "fn.agents_render", kind = "fn", doc = "mine",
        source = "return function(buf) require('straps.ui')._agents_render(buf) vim.bo[buf].modifiable = true "
          .. "local l = vim.api.nvim_buf_get_lines(buf, 0, -1, false) for i, t in ipairs(l) do l[i] = 'MINE ' .. t end "
          .. "vim.api.nvim_buf_set_lines(buf, 0, -1, false, l) vim.bo[buf].modifiable = false end" }, { scope = "global" })
      vim.cmd("bwipeout") vim.cmd("StrapsAgents") vim.cmd("only")
    ]])
    c.settle(300)
    assert.is_nil(c.find("━━⟦"), table.concat(c.screen(), "\n"))
    assert.truthy(c.find("MINE"))
  end)

  it("gives each agent the lane color the timeline gives it", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps")
      local second = vim.api.nvim_get_current_buf()
      vim.b[second].straps_parent = _G.s
      vim.cmd("tabclose")
      local agents, highlights = require("straps_eyecandy.agents"), require("straps_eyecandy.highlights")
      agents.row(_G.kid, 90)
      vim.cmd("tabnew") vim.cmd("Straps")
      local third = vim.api.nvim_get_current_buf()
      vim.b[third].straps_parent = _G.s
      vim.cmd("tabclose")
      local index = {}
      for i, item in ipairs(require("straps_eyecandy.session").tree(_G.s)) do index[item.buf] = i end
      local scratch = vim.api.nvim_create_buf(false, true)
      local view = require("straps_eyecandy.timeline").draw(scratch, require("straps_eyecandy.session").tree(_G.s), 120)
      local ns = vim.api.nvim_get_namespaces().straps_eyecandy_timeline_draw
      local drawn = {}
      for row, buf in pairs(view.rows) do
        local mark = vim.api.nvim_buf_get_extmarks(scratch, ns, { row - 1, 0 }, { row - 1, 0 }, { details = true })[1]
        drawn[buf] = mark and mark[4].hl_group
      end
      return {
        third = { agents.row(third, 90)[1][2], highlights.lane(index[third]), drawn[third] },
        first = { agents.row(_G.kid, 90)[1][2], highlights.lane(index[_G.kid]), drawn[_G.kid] },
        second = { agents.row(second, 90)[1][2], highlights.lane(index[second]), drawn[second] },
      }
    ]])
    assert.are.equal(out.first[3], out.first[1])
    assert.are.equal(out.second[3], out.second[1])
    assert.are.equal(out.third[3], out.third[1])
    assert.are.equal(out.first[2], out.first[1])
    assert.are.equal(out.second[2], out.second[1])
    assert.are_not.equal(out.first[1], out.second[1])
    assert.are.equal(out.third[2], out.third[1])
  end)

  it("keeps an agent's lane color when an earlier sibling starts a subagent", function()
    start()
    local out = c.lua([[
      local session = require("straps_eyecandy.session")
      local function chat(parent)
        vim.cmd("tabnew") vim.cmd("Straps")
        local b = vim.api.nvim_get_current_buf()
        vim.b[b].straps_parent = parent
        vim.cmd("tabclose")
        return b
      end
      local later = chat(_G.s)
      local before = session.lane(later)
      chat(_G.kid)
      session.lane(chat(_G.kid))
      return { before, session.lane(later) }
    ]])
    assert.are.equal(out[1], out[2])
  end)

  it("colors the context gauge with the statusline's thresholds", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local out = {}
      for _, pct in ipairs({ 59, 60, 84, 85 }) do out[#out + 1] = agents.gauge(pct, 8)[1][2] end
      return out
    ]])
    assert.are.same({ "StrapsEyecandyGaugeOkFg", "StrapsEyecandyGaugeWarnFg", "StrapsEyecandyGaugeWarnFg", "StrapsEyecandyGaugeFullFg" },
      out)
  end)

  it("spins the glyph for a running agent with animate on", function()
    start()
    local glyphs = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local loop = require("straps.loop")
      local running = loop.running
      loop.running = function(b) return b == _G.kid or running(b) end
      local seen = {}
      for _ = 1, 6 do seen[agents.state(_G.kid)] = true vim.wait(130) end
      return vim.tbl_count(seen)
    ]])
    assert(glyphs > 1, tostring(glyphs))
  end)

  it("draws a still glyph for a running agent with animate off", function()
    start({ animate = false })
    local glyphs = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local loop = require("straps.loop")
      local running = loop.running
      loop.running = function(b) return b == _G.kid or running(b) end
      local seen = {}
      for _ = 1, 6 do seen[agents.state(_G.kid)] = true vim.wait(130) end
      return vim.tbl_count(seen)
    ]])
    assert.are.equal(1, glyphs)
  end)

  it("keeps a title and the window width when the state word is long", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local state = agents.state
      agents.state = function() return "◆", "tool: mcp__claude_ai_Notion__notion-get-context", "StrapsEyecandyWorkingFg" end
      local rows = {}
      for _, width in ipairs({ 30, 45, 70 }) do
        local text = ""
        for _, chunk in ipairs(agents.row(_G.kid, width)) do text = text .. chunk[1] end
        rows[#rows + 1] = { width = vim.api.nvim_strwidth(text), titled = text:find("⟦", 1, true) ~= nil, limit = width }
      end
      agents.state = state
      return rows
    ]])
    for _, row in ipairs(out) do
      assert.is_true(row.titled, vim.inspect(row))
      assert(row.width <= row.limit, vim.inspect(row))
    end
  end)

  it("fits a closed fold's row in a narrow window", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local rows = {}
      for width = 12, 19 do
        local text = ""
        for _, chunk in ipairs(agents.row(_G.kid, width, 123) or {}) do text = text .. chunk[1] end
        rows[#rows + 1] = { width = width, used = vim.api.nvim_strwidth(text), text = text }
      end
      return rows
    ]])
    for _, row in ipairs(out) do assert(row.used <= row.width, vim.inspect(row)) end
  end)

  it("leaves core's row when a deep agent's title cannot fit", function()
    start()
    local out = c.lua([[
      local agents = require("straps_eyecandy.agents")
      local parent, deep = _G.kid
      for _ = 1, 2 do
        vim.cmd("tabnew") vim.cmd("Straps") deep = vim.api.nvim_get_current_buf() vim.b[deep].straps_parent = parent vim.cmd("tabclose")
        parent = deep
      end
      local out = {}
      for width = 14, 22 do
        local row = agents.row(deep, width)
        local text = ""
        for _, chunk in ipairs(row or {}) do text = text .. chunk[1] end
        out[#out + 1] = { width = width, none = row == nil, titled = text:find("⟦", 1, true) ~= nil }
      end
      return out
    ]])
    for _, row in ipairs(out) do assert(row.none or row.titled, vim.inspect(row)) end
    assert.is_true(out[1].none)
    assert.is_true(out[#out].titled)
  end)

  it("stops drawing when setup turns agents off", function()
    start()
    c.lua([[require("straps_eyecandy").setup({ home = false, agents = false }) vim.cmd("redraw!")]])
    c.settle(100)
    assert.is_nil(c.find("━━⟦ Agents ⟧"))
  end)
end)
