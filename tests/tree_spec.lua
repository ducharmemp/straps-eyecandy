local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local PRELUDE = [[
  _G.flush = function()
    local done = false
    vim.schedule(function() done = true end)
    assert(vim.wait(1500, function() return done and not (_G.tree() or {}).scheduled end, 5), "tree pass still queued")
  end
  _G.kids = {}
  _G.child = function(parent)
    vim.cmd("tabnew")
    vim.cmd("Straps")
    local buf = vim.api.nvim_get_current_buf()
    vim.b[buf].straps_parent = parent or _G.s
    vim.cmd("tabclose")
    _G.kids[#_G.kids + 1] = buf
    return buf
  end
  _G.run = function(buf)
    _G.hold = true
    require("straps.state").append(buf, "user", nil, "go")
    require("straps.provenance").start(buf)
  end
  _G.tree = function() return require("straps_eyecandy.tree").get() end
  _G.layout = function()
    local d = _G.tree()
    local out = { panes = {}, root = vim.api.nvim_win_get_height(d.root_win), root_width = vim.api.nvim_win_get_width(d.root_win),
      timeline = d.timeline_win and vim.api.nvim_win_is_valid(d.timeline_win) and vim.api.nvim_win_get_height(d.timeline_win), hidden =
        d.hidden, wins = #vim.api.nvim_tabpage_list_wins(0),
      winbar = d.timeline_win and vim.api.nvim_win_is_valid(d.timeline_win) and vim.wo[d.timeline_win].winbar, fallback = d.fallback,
        layout = d.layout }
    for _, slot in ipairs(d.slots) do
      if vim.api.nvim_win_is_valid(slot.win) then
        out.panes[#out.panes + 1] = { buf = slot.buf, height = vim.api.nvim_win_get_height(slot.win), win = slot.win }
      end
    end
    return out
  end
  _G.shown = function(buf)
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.api.nvim_win_get_buf(win) == buf then return true end
    end
    return false
  end
]]

local function start(size, count, opts)
  c = H.child(vim.tbl_extend("force", { home = false }, opts or {}), size)
  c.session()
  c.lua(PRELUDE)
  c.lua([[for _ = 1, ... do _G.child() end]], count or 0)
end

local function open()
  c.lua([[vim.cmd("StrapsTree")]])
  c.flush()
  return c.lua([[return _G.layout()]])
end

local function heights(layout)
  local out = {}
  for _, pane in ipairs(layout.panes) do out[#out + 1] = pane.height end
  return out
end

describe("tree tab layout", function()
  after_each(function() c.stop() end)

  it("walks the session tree a fixed number of times per pass however many running children lack a pane", function()
    start({ 140, 40 }, 20)
    open()
    local calls = c.lua([[
      for _, kid in ipairs(_G.kids) do _G.run(kid) end
      vim.wait(100)
      local session = require("straps_eyecandy.session")
      local walk = session.tree
      local count = 0
      session.tree = function(...) count = count + 1 return walk(...) end
      require("straps_eyecandy.tree").pass(_G.tree())
      session.tree = walk
      return count
    ]])
    assert(calls < 15, tostring(calls))
  end)

  it("says nothing about room on a short screen when the chat has no subagents", function()
    start({ 80, 16 }, 0)
    local said = c.lua([[
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return said
    ]])
    assert.is_nil(said)
  end)

  it("stacks panes under the chat in tree order at 80x40", function()
    start({ 80, 40 }, 3)
    open()
    local order = c.lua([[
      local d, out = _G.tree(), {}
      local rows = {}
      for _, slot in ipairs(d.slots) do rows[#rows + 1] = { slot.buf, vim.api.nvim_win_get_position(slot.win)[1] } end
      table.sort(rows, function(a, b) return a[2] < b[2] end)
      for _, row in ipairs(rows) do out[#out + 1] = row[1] end
      return { out = out, kids = _G.kids, layout = d.layout }
    ]])
    assert.are.equal("stacked", order.layout)
    assert.are.same(order.kids, order.out)
  end)

  it("keeps the cursor in the chat when a pane opens or swaps while the tree tab is in the background", function()
    start({ 80, 24 }, 4)
    open()
    local out = c.lua([[
      local d = _G.tree()
      vim.api.nvim_set_current_win(d.root_win)
      vim.cmd("tabnext 1")
      _G.run(_G.kids[4])
      vim.wait(800)
      vim.cmd("tabnext 2")
      return { root = vim.api.nvim_get_current_win() == d.root_win }
    ]])
    assert.are.same({ root = true }, out)
  end)

  it("puts three children in a right column of equal panes at 140x40", function()
    start({ 140, 40 }, 3)
    local layout = open()
    local h = heights(layout)
    assert.are.equal(3, #h)
    assert(math.max(unpack(h)) - math.min(unpack(h)) <= 1, vim.inspect(h))
    assert.are.equal(6, layout.timeline)
    assert.are.equal(77, layout.root_width)
    local order = c.lua([[
      local d, out = _G.tree(), {}
      local rows = {}
      for _, slot in ipairs(d.slots) do rows[#rows + 1] = { slot.buf, vim.api.nvim_win_get_position(slot.win)[1] } end
      table.sort(rows, function(a, b) return a[2] < b[2] end)
      for _, row in ipairs(rows) do out[#out + 1] = row[1] end
      return { out = out, kids = _G.kids }
    ]])
    assert.are.same(order.kids, order.out)
  end)

  it("gives four children in a right column heights that differ by at most one row", function()
    start({ 140, 40 }, 4)
    c.lua([[for _, kid in ipairs(_G.kids) do _G.run(kid) end]])
    local h = heights(open())
    assert.are.equal(4, #h)
    assert(math.max(unpack(h)) - math.min(unpack(h)) <= 1, vim.inspect(h))
  end)

  it("stacks two two-row panes under the root at 80x24 with four children", function()
    start({ 80, 24 }, 4)
    local layout = open()
    assert.are.same({ 2, 2 }, heights(layout))
    assert(layout.root >= 7, "root height " .. layout.root)
    assert.are.equal(7, layout.timeline)
  end)

  it("shows the timeline only and says so once when rows run out", function()
    start({ 80, 20 }, 4)
    local layout = open()
    assert.are.same({}, heights(layout))
    assert.is_true(layout.fallback)
    assert.are.equal(9, layout.root)
    c.lua([[vim.cmd("doautocmd VimResized")]])
    c.flush()
    local count = c.lua([[      return #vim.tbl_filter(function(line) return line:find("the tree tab needs more room", 1, true) end,
      vim.split(vim.fn.execute("messages"), "\n"))
    ]])
    assert.are.equal(1, count)
  end)

  it("sets the root width when the first pane opens after the tree tab opened", function()
    start({ 140, 40 }, 0)
    open()
    c.lua([[_G.run(_G.child())]])
    c.flush()
    assert.are.equal(77, c.lua([[return _G.layout()]]).root_width)
  end)

  it("keeps core's fold fill character in tree tab windows", function()
    start({ 140, 40 }, 1)
    c.lua([[vim.wo.fillchars = "fold: "]])
    open()
    local value = c.lua([[return vim.wo[_G.tree().root_win].fillchars]])
    assert.truthy(value:find("fold: ", 1, true), value)
    assert.truthy(value:find("vert:┃", 1, true), value)
  end)

  it("opens a pane for a child that starts running and shares the column again", function()
    start({ 140, 40 }, 2)
    open()
    c.lua([[_G.run(_G.child())]])
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    assert.are.equal(3, #layout.panes)
    assert.are.equal(c.lua([[return _G.kids[3] ]]), layout.panes[3].buf)
    local h = heights(layout)
    assert(math.max(unpack(h)) - math.min(unpack(h)) <= 1, vim.inspect(h))
    assert.are.equal(6, layout.timeline)
  end)
end)

describe("tree tab and other windows", function()
  after_each(function() c.stop() end)

  it("changes no height and opens no pane while a window core opened is in the tab", function()
    start({ 140, 40 }, 1)
    c.lua([[_G.run(_G.kids[1])]])
    open()
    local before = c.lua([[vim.cmd("botright 5split") vim.cmd("wincmd p") return _G.layout()]])
    c.flush()
    c.lua([[_G.run(_G.child())]])
    c.flush()
    local after = c.lua([[return _G.layout()]])
    assert.are.same(heights(before), heights(after))
    assert.are.equal(before.timeline, after.timeline)
    assert.are.equal(1, after.hidden)
    assert.truthy(after.winbar:find("+1 not shown", 1, true))
    c.lua([[vim.cmd("wincmd b") vim.cmd("close")]])
    c.flush()
    local closed = c.lua([[return _G.layout()]])
    assert.are.equal(2, #closed.panes)
    assert.are.equal(5, closed.timeline)
  end)

  it("still gives a finished child's pane to a child that needs you while such a window is open", function()
    start({ 80, 24 }, 4)
    c.lua([[_G.run(_G.kids[1])]])
    open()
    local waiting = c.lua([[
      vim.cmd("botright 3split") vim.cmd("wincmd p")
      local target = _G.kids[4]
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(buf) return buf == target or original(buf) end
      return target
    ]])
    c.settle(900)
    local bufs = {}
    for _, pane in ipairs(c.lua([[return _G.layout()]]).panes) do bufs[#bufs + 1] = pane.buf end
    assert.truthy(vim.tbl_contains(bufs, waiting), vim.inspect(bufs))
  end)

  it("treats a pane where you opened another buffer as yours and never swaps it", function()
    start({ 80, 24 }, 4)
    c.lua([[_G.run(_G.kids[1])]])
    local layout = open()
    local mine = c.lua([[
      local win
      for _, slot in ipairs(_G.tree().slots) do if slot.buf ~= _G.kids[1] then win = slot.win end end
      vim.api.nvim_win_call(win, function() vim.cmd("enew") end)
      _G.mine_buf = vim.api.nvim_win_get_buf(win)
      return win
    ]])
    c.flush()
    c.lua([[_G.run(_G.kids[4])]])
    c.settle(500)
    assert.are.equal(c.lua([[return _G.mine_buf]]), c.lua([[return vim.api.nvim_win_get_buf(...)]], mine))
  end)

  it("keeps the pane you are in when you enter a float", function()
    start({ 80, 24 }, 4)
    local layout = open()
    c.lua([[vim.api.nvim_set_current_win(...)]], layout.panes[1].win)
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 20)
    c.flush()
    c.lua([[vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, { relative = "editor", row = 1, col = 1, width = 20, height
      = 3 })]])
    c.lua([[vim.cmd("doautocmd VimResized")]])
    c.flush()
    assert.are.equal(1, #c.lua([[return _G.layout()]]).panes)
  end)

  it("ignores floating windows", function()
    start({ 140, 40 }, 2)
    local before = open()
    c.lua([[vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, { relative = "editor", row = 2, col = 2, width = 30,
      height = 12 })]])
    c.flush()
    local after = c.lua([[return _G.layout()]])
    assert.are.same(heights(before), heights(after))
    assert.are.equal(0, after.hidden)
    c.lua([[_G.run(_G.child())]])
    c.flush()
    assert.are.equal(3, #c.lua([[return _G.layout()]]).panes)
  end)
end)

describe("tree tab panes", function()
  after_each(function() c.stop() end)

  it("counts the pane you are in toward the cap", function()
    start({ 80, 24 }, 4)
    local layout = open()
    c.lua([[vim.api.nvim_set_current_win(...)]], layout.panes[1].win)
    c.lua([[vim.cmd("doautocmd VimResized")]])
    c.flush()
    layout = c.lua([[return _G.layout()]])
    assert.are.equal(2, #layout.panes)
    assert(layout.root >= 7, "root height " .. layout.root)
  end)

  it("counts the pane you are in toward the cap while every child runs", function()
    start({ 80, 24 }, 4)
    c.lua([[for i = 1, 4 do _G.run(_G.kids[i]) end]])
    local layout = open()
    c.lua([[vim.api.nvim_set_current_win(...)]], layout.panes[1].win)
    c.lua([[vim.cmd("doautocmd VimResized")]])
    c.flush()
    assert.are.equal(2, #c.lua([[return _G.layout()]]).panes)
  end)

  it("closes the other pane, not yours, when the cap drops to one", function()
    start({ 80, 24 }, 4)
    local layout = open()
    local mine = layout.panes[1].win
    c.lua([[vim.api.nvim_set_current_win(...)]], mine)
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 21)
    c.flush()
    layout = c.lua([[return _G.layout()]])
    assert.are.equal(1, #layout.panes)
    assert.are.equal(mine, layout.panes[1].win)
  end)

  it("closes the pane of the child that started first, not the lower buffer number", function()
    start({ 80, 30 }, 3)
    open()
    c.lua([[for _, i in ipairs({ 3, 2, 1 }) do _G.run(_G.kids[i]) vim.wait(20) end]])
    c.flush()
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 24)
    c.flush()
    local bufs = {}
    for _, pane in ipairs(c.lua([[return _G.layout()]]).panes) do bufs[#bufs + 1] = pane.buf end
    assert.truthy(vim.tbl_contains(bufs, c.lua([[return _G.kids[1] ]])), vim.inspect(bufs))
    assert.is_false(vim.tbl_contains(bufs, c.lua([[return _G.kids[3] ]])), vim.inspect(bufs))
  end)

  it("gives the timeline's rows to new panes when you close it", function()
    start({ 80, 24 }, 4)
    open()
    c.lua([[vim.api.nvim_win_close(_G.tree().timeline_win, false)]])
    c.flush()
    assert(#c.lua([[return _G.layout()]]).panes > 2, "panes did not grow")
  end)

  it("counts the timeline when it picks the layout", function()
    start({ 140, 14 }, 1)
    assert.are.equal("stacked", open().layout)
  end)

  it("keeps working when you open another buffer in the timeline window, and :StrapsTree brings the timeline back", function()
    start({ 140, 40 }, 1)
    open()
    c.lua([[vim.api.nvim_set_current_win(_G.tree().timeline_win) vim.cmd("enew") _G.run(_G.kids[1])]])
    c.flush()
    assert.is_false(c.waits_for_key())
    assert.is_nil(c.lua([[return _G.tree().error]]))
    c.lua([[vim.cmd("wincmd t") vim.cmd("StrapsTree")]])
    c.flush()
    local name = c.lua([[local d = _G.tree() return vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(d.timeline_win))]])
    assert.truthy(name:find("timeline", 1, true), name)
  end)

  it("keeps a subagent's findings when its pane opens", function()
    start({ 140, 40 }, 1)
    c.lua([[
      local item = { filename = vim.api.nvim_buf_get_name(_G.s), lnum = 1, text = "finding" }
      assert(require("straps.findings").set_locations(_G.kids[1], { title = "t", items = { item } }, false) ==
        require("straps.findings").STORE_KIND)
    ]])
    local layout = open()
    local count = c.lua([[return #vim.fn.getloclist(...)]], layout.panes[1].win)
    assert.are.equal(1, count)
  end)

  it("keeps a location list you built in a pane when another subagent takes the pane", function()
    start({ 80, 24 }, 4)
    local layout = open()
    local win = layout.panes[1].win
    c.lua([[
      local win = ...
      vim.fn.setloclist(win, {}, " ", { title = "my grep", items = { { filename = "x", lnum = 1, text = "mine" } } })
      local target = _G.kids[4]
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == target or original(b) end
    ]], win)
    c.settle(900)
    local out = c.lua([[
      local win = ...
      local stack = {}
      for nr = 1, vim.fn.getloclist(win, { nr = "$" }).nr do stack[#stack + 1] = vim.fn.getloclist(win, { nr = nr, title = 0 }).title end
      return { shows = vim.api.nvim_win_get_buf(win) == _G.kids[4], stack = stack }
    ]], win)
    assert.is_true(out.shows)
    assert.truthy(vim.tbl_contains(out.stack, "my grep"), vim.inspect(out.stack))
  end)

  it("drops the old subagent's findings when another subagent takes its pane", function()
    start({ 80, 24 }, 4)
    local layout = open()
    local win = layout.panes[1].win
    c.lua([[
      local win = ...
      local buf = vim.api.nvim_win_get_buf(win)
      require("straps.findings").set_locations(buf, { title = "t", items = { { filename = "x", lnum = 1, text = "old" } } }, false)
      local target = _G.kids[4]
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == target or original(b) end
    ]], win)
    c.settle(900)
    local out = c.lua([[
      local target = _G.kids[4]
      for _, w in ipairs(vim.fn.win_findbuf(target)) do return #vim.fn.getloclist(w) end
    ]])
    assert.are.equal(0, out)
  end)

  it("does not copy the root chat's findings into the timeline or the panes", function()
    start({ 140, 40 }, 2)
    c.lua([[require("straps.findings").set_locations(_G.s, { title = "root list", items = { { filename = "x", lnum = 1, text = "root" } }
      }, false)]])
    local layout = open()
    local sizes = c.lua([[
      local d, out = _G.tree(), {}
      out[#out + 1] = vim.fn.getloclist(d.timeline_win, { size = 1 }).size
      for _, slot in ipairs(d.slots) do out[#out + 1] = vim.fn.getloclist(slot.win, { size = 1 }).size end
      out[#out + 1] = vim.fn.getloclist(d.root_win, { size = 1 }).size
      return out
    ]])
    assert.are.same({ 0, 0, 0, 1 }, sizes)
    assert.are.equal(2, #layout.panes)
  end)

  it("closes the panes instead of squeezing them when the editor gets too narrow for two columns", function()
    start({ 140, 40 }, 2)
    open()
    local narrow = c.lua([[return 2 * (require("straps_eyecandy.tree").ROOT_MIN + vim.fn.getwininfo(_G.tree().root_win)[1].textoff) + 3]])
    vim.rpcrequest(c.job, "nvim_ui_try_resize", narrow, 40)
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    assert.are.equal(2, #layout.panes)
    for _, pane in ipairs(layout.panes) do
      local width = c.lua([[return vim.api.nvim_win_get_width(...)]], pane.win)
      assert(width >= 50, "pane width " .. width .. " at " .. narrow .. " columns")
    end
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 85, 40)
    c.flush()
    layout = c.lua([[return _G.layout()]])
    assert.is_true(layout.fallback)
    assert(#layout.panes <= 1, "panes left open: " .. #layout.panes)
  end)

  it("clears a layout error after a pass that succeeds", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local draw = timeline.draw
      timeline.draw = function() error("boom") end
      require("straps_eyecandy.tree").pass(_G.tree())
      local failed = _G.tree().error ~= nil
      timeline.draw = draw
      require("straps_eyecandy.tree").pass(_G.tree())
      return { failed, _G.tree().error == nil }
    ]])
    assert.are.same({ true, true }, out)
  end)

  it("retries a failed pass after RETRY_MS and not on every tick", function()
    start({ 80, 24 }, 4)
    local layout = open()
    c.lua([[
      local tree = require("straps_eyecandy.tree")
      tree.RETRY_MS = 1500
      _G.passes = 0
      local pass = tree.pass
      tree.pass = function(...) _G.passes = _G.passes + 1 return pass(...) end
      for _, kid in ipairs(_G.kids) do if #vim.fn.win_findbuf(kid) == 0 then _G.target = kid end end
      local timeline = require("straps_eyecandy.timeline")
      _G.draw = timeline.draw
      timeline.draw = function() error("boom") end
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == _G.target or original(b) end
    ]], layout.panes[1].win)
    c.settle(1200)
    assert.truthy(c.lua([[return _G.tree().error]]))
    assert(c.lua([[return _G.passes]]) <= 2, c.lua([[return _G.passes]]) .. " passes")
    c.lua([[require("straps_eyecandy.timeline").draw = _G.draw]])
    c.settle(1500)
    assert.is_nil(c.lua([[return _G.tree().error]]))
  end)

  it("stops resizing the root window when it shows your own file", function()
    start({ 80, 30 }, 2)
    open()
    c.lua([[vim.api.nvim_set_current_win(_G.tree().root_win) vim.cmd("enew") vim.cmd("resize 5")]])
    c.lua([[_G.run(_G.kids[1])]])
    c.flush()
    assert.are.equal(5, c.lua([[return vim.api.nvim_win_get_height(_G.tree().root_win)]]))
  end)

  it("sets stacked heights in one pass after the screen grows and shrinks back", function()
    start({ 80, 24 }, 4)
    open()
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 40)
    c.flush()
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 24)
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    local heights = {}
    for _, pane in ipairs(layout.panes) do heights[#heights + 1] = pane.height end
    assert.are.same({ 2, 2 }, heights)
    assert.are.equal(7, layout.timeline)
  end)

  it("grows the timeline when a fifth child appears", function()
    start({ 80, 34 }, 4)
    open()
    c.lua([[_G.child()]])
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    assert.are.equal(8, layout.timeline)
    for _, pane in ipairs(layout.panes) do assert.are.equal(2, pane.height) end
  end)

  it("adds no since-you-left divider to a subagent whose pane another subagent takes", function()
    start({ 80, 24 }, 0)
    c.lua([[
      _G.kids = {}
      for i = 1, 4 do
        local b = require("straps.state").new_session({ subagent = true })
        vim.b[b].straps_parent = _G.s
        _G.kids[i] = b
      end
    ]])
    local layout = open()
    local out = c.lua([[
      local old = vim.api.nvim_win_get_buf(...)
      assert(not require("straps.since_you_left").wants_output(old))
      local target
      for _, kid in ipairs(_G.kids) do if #vim.fn.win_findbuf(kid) == 0 then target = kid end end
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == target or original(b) end
      _G.old = old
      return { old = old, target = target }
    ]], layout.panes[1].win)
    c.settle(900)
    assert.are.equal(0, #c.lua([[return vim.fn.win_findbuf(_G.old)]]))
    assert.is_false(c.lua([[return require("straps.since_you_left").wants_output(_G.old)]]))
    assert.truthy(out.target)
  end)

  it("keeps the root chat's width when a narrow screen leaves your pane open", function()
    start({ 140, 40 }, 2)
    local layout = open()
    c.lua([[vim.api.nvim_set_current_win(...)]], layout.panes[1].win)
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 85, 40)
    c.flush()
    local width = c.lua([[return vim.api.nvim_win_get_width(_G.tree().root_win)]])
    assert(width >= 42, "root width " .. width)
    local pane = c.lua([[return vim.api.nvim_win_get_width(...)]], layout.panes[1].win)
    assert(pane >= 20, "pane width " .. pane)
  end)

  it("lays the tree tab out again when you enter its tab after a resize in another tab", function()
    start({ 80, 30 }, 4)
    open()
    c.lua([[vim.cmd("tabnext 1")]])
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 24)
    c.flush()
    c.lua([[vim.cmd("tabnext 2")]])
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    assert.are.equal(7, layout.timeline)
    assert(layout.root >= 7, "root height " .. layout.root)
    for _, pane in ipairs(layout.panes) do assert.are.equal(2, pane.height) end
  end)

  it("says to leave the command-line window when :StrapsTree runs there", function()
    start({ 140, 40 }, 1)
    open()
    vim.rpcrequest(c.job, "nvim_input", "q:")
    c.flush()
    local said = c.lua([[
      local said
      vim.notify = function(text) said = text end
      local ok, err = pcall(require("straps_eyecandy.tree").open, _G.s)
      return ok and said or tostring(err)
    ]])
    vim.rpcrequest(c.job, "nvim_input", "<C-c><C-c>")
    assert.truthy(said and said:find("leave the command-line window", 1, true), tostring(said))
  end)

  it("gives a waiting child its pane after you leave the command-line window", function()
    start({ 80, 24 }, 4)
    local layout = open()
    c.lua([[
      for _, kid in ipairs(_G.kids) do if #vim.fn.win_findbuf(kid) == 0 then _G.target = kid end end
    ]], layout.panes[1].win)
    vim.rpcrequest(c.job, "nvim_input", "q:")
    c.flush()
    assert.are.equal(":", c.lua([[return vim.fn.getcmdwintype()]]))
    c.lua([[
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == _G.target or original(b) end
    ]])
    c.settle(900)
    vim.rpcrequest(c.job, "nvim_input", "<C-c><C-c>")
    c.settle(900)
    assert.are.equal("", c.lua([[return vim.fn.getcmdwintype()]]))
    assert.are.equal(1, c.lua([[return #vim.fn.win_findbuf(_G.target)]]))
    assert.is_nil(c.lua([[return _G.tree().error]]))
    assert.is_nil(c.lua([[return vim.fn.execute("messages"):find("layout failed", 1, true)]]))
  end)

  it("keeps :StrapsAsk aimed at the chat you used last after a swap", function()
    start({ 80, 24 }, 4)
    local layout = open()
    local out = c.lua([[
      for _, kid in ipairs(_G.kids) do if #vim.fn.win_findbuf(kid) == 0 then _G.target = kid end end
      vim.cmd("tabnext 1") vim.cmd("enew")
      _G.code = vim.api.nvim_get_current_buf()
      _G.before = require("straps.ask").target(_G.code)
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == _G.target or original(b) end
      return true
    ]], layout.panes[1].win)
    c.settle(900)
    assert.are.equal(1, c.lua([[return #vim.fn.win_findbuf(_G.target)]]))
    assert.are.equal(c.lua([[return _G.before]]), c.lua([[return require("straps.ask").target(_G.code)]]))
    assert.truthy(out)
  end)

  it("takes a pane back after you return it to its subagent", function()
    start({ 80, 24 }, 4)
    local layout = open()
    local win = layout.panes[1].win
    c.lua([[
      local win = ...
      _G.kid = vim.api.nvim_win_get_buf(win)
      vim.api.nvim_set_current_win(win)
      vim.cmd("enew")
      require("straps_eyecandy.tree").pass(_G.tree())
      vim.cmd("buffer " .. _G.kid)
      vim.cmd("wincmd t")
    ]], win)
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 40)
    c.flush()
    assert(#c.lua([[return _G.layout()]]).panes > 2, "the tree stopped opening panes")
  end)

  it("keeps your pane size when a chat outside the tree tab runs or you switch tabs and back", function()
    start({ 140, 40 }, 2)
    local layout = open()
    local win = layout.panes[1].win
    c.lua([[vim.api.nvim_set_current_win(...) vim.cmd("resize 25")]], win)
    c.lua([[vim.cmd("tabnext 1") vim.cmd("enew") _G.other = require("straps.state").new_session({}) vim.cmd("tabnext 2")]])
    c.flush()
    assert.are.equal(25, c.lua([[return vim.api.nvim_win_get_height(...)]], win))
    c.lua([[_G.run(_G.other)]])
    c.flush()
    assert.are.equal(25, c.lua([[return vim.api.nvim_win_get_height(...)]], win))
  end)

  it("does not mark a pane closed by hand when the window showed your own buffer", function()
    start({ 140, 40 }, 2)
    local layout = open()
    local kid = layout.panes[1].buf
    c.lua([[vim.api.nvim_set_current_win(...) vim.cmd("enew") vim.cmd("close")]], layout.panes[1].win)
    c.flush()
    assert.is_nil(c.lua([[return _G.tree().closed[...] ]], kid))
  end)

  it("leaves your own D mapping in the agents list alone", function()
    start({ 100, 30 }, 0)
    local lhs = c.lua([[
      vim.cmd("StrapsAgents")
      vim.keymap.set("n", "D", "<Nop>", { buffer = 0, desc = "mine" })
      vim.cmd("doautocmd BufEnter")
      require("straps_eyecandy.tree").teardown()
      return vim.fn.maparg("D", "n", false, true).desc
    ]])
    assert.are.equal("mine", lhs)
  end)

  it("forgets a tree tab whose tab closed without autocommands", function()
    start({ 100, 30 }, 1)
    open()
    c.lua([[vim.cmd("noautocmd tabclose")]])
    c.settle(800)
    assert.is_nil(c.lua([[return next(require("straps_eyecandy.tree").all())]]))
  end)

  it("gives the last pane its own row count with laststatus=0 and the timeline closed", function()
    start({ 80, 30 }, 4)
    open()
    c.lua([[vim.o.laststatus = 0 vim.api.nvim_win_close(_G.tree().timeline_win, false)]])
    c.flush()
    for _, pane in ipairs(c.lua([[return _G.layout()]]).panes) do assert.are.equal(2, pane.height) end
  end)

  it("loads the project registry only for the chat you open, not for each pane", function()
    start({ 140, 40 }, 3)
    local calls = c.lua([[
      local straps = require("straps")
      _G.loads = 0
      local load = straps.load_project_registry
      straps.load_project_registry = function(...) _G.loads = _G.loads + 1 return load(...) end
      vim.cmd("StrapsTree")
      _G.run(_G.kids[1])
      return true
    ]])
    c.flush()
    assert.truthy(calls)
    assert.are.equal(1, c.lua([[return _G.loads]]))
    assert.are.equal(3, #c.lua([[return _G.layout()]]).panes)
  end)

  it("opens with ambiwidth=double and keeps the user's fillchars", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      vim.o.ambiwidth = "double"
      local ok, err = pcall(vim.cmd, "StrapsTree")
      local d = require("straps_eyecandy.tree").get()
      return { ok = ok, err = err and tostring(err), tree = d ~= nil, fill = d and vim.wo[d.root_win].fillchars }
    ]])
    assert.is_true(out.ok, out.err)
    assert.is_true(out.tree)
    assert.is_nil(out.fill:find("┃", 1, true), out.fill)
  end)

  it("closes the new tab and reports the error when the tree tab cannot open", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      local ui = require("straps.ui")
      local show = ui.show_session
      ui.show_session = function() error("boom") end
      local ok = pcall(vim.cmd, "StrapsTree")
      ui.show_session = show
      return { ok = ok, tabs = #vim.api.nvim_list_tabpages(), tree = next(require("straps_eyecandy.tree").all()) ~= nil, msg =
        vim.fn.execute("messages") }
    ]])
    assert.is_true(out.ok)
    assert.are.equal(1, out.tabs)
    assert.is_false(out.tree)
    assert.truthy(out.msg:find("the tree tab could not open: boom", 1, true), out.msg)
  end)

  it("reports a TabNew autocommand error and leaves no extra tab", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      vim.api.nvim_create_autocmd("TabNew", { once = true, callback = function() error("tabnew boom") end })
      local said
      vim.notify = function(text) said = text end
      local ok = pcall(vim.cmd, "StrapsTree")
      return { ok = ok, tabs = #vim.api.nvim_list_tabpages(), said = said }
    ]])
    assert.is_true(out.ok)
    assert.are.equal(1, out.tabs)
    assert.truthy(out.said and out.said:find("could not open: tabnew boom", 1, true), tostring(out.said))
  end)

  it("opens a new tree tab when the old tree tab's chat window shows a file you opened", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local file = vim.fn.tempname()
      vim.api.nvim_set_current_win(d.root_win)
      vim.cmd("edit " .. file)
      vim.cmd("tabnew")
      vim.api.nvim_set_current_buf(_G.s)
      vim.cmd("StrapsTree")
      local now = require("straps_eyecandy.tree").get()
      local shown = false
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do shown = shown or vim.api.nvim_win_get_buf(w) == _G.s end
      return { new = now ~= nil and now ~= d, shown = shown, kept = vim.api.nvim_win_get_buf(d.root_win) ~= _G.s }
    ]])
    assert.are.same({ new = true, shown = true, kept = true }, out)
  end)

  it("keeps the tree tab and warns when a FileType autocommand fails on first open", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      vim.api.nvim_create_autocmd("FileType", { pattern = "strapstimeline", once = true, callback = function() error("ft boom") end })
      local said = {}
      vim.notify = function(text) said[#said + 1] = text end
      vim.cmd("StrapsTree")
      local d = require("straps_eyecandy.tree").get()
      return { tree = d ~= nil, timeline = d ~= nil and d.timeline_win ~= nil and vim.api.nvim_win_is_valid(d.timeline_win), said = table.concat(said, "|") }
    ]])
    assert.is_true(out.tree)
    assert.is_true(out.timeline)
    assert.truthy(out.said:find("ft boom", 1, true), out.said)
  end)

  it("keeps your tab when a TabNewEntered autocommand goes back to it", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      local mine = vim.api.nvim_get_current_tabpage()
      vim.api.nvim_create_autocmd("TabNewEntered", { once = true, callback = function() vim.cmd("tabprevious") end })
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return { mine = vim.api.nvim_tabpage_is_valid(mine), tabs = #vim.api.nvim_list_tabpages(), said = said }
    ]])
    assert.is_true(out.mine)
    assert.are.equal(1, out.tabs)
    assert.truthy(out.said and out.said:find("could not open", 1, true), tostring(out.said))
  end)

  it("reports a FileType error when reopening the timeline instead of saying there is no room", function()
    start({ 140, 40 }, 1)
    open()
    local said = c.lua([[
      vim.api.nvim_win_close(_G.tree().timeline_win, true)
      vim.api.nvim_create_autocmd("FileType", { pattern = "strapstimeline", once = true, callback = function() error("ft boom") end })
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return said
    ]])
    assert.truthy(said and said:find("ft boom", 1, true), tostring(said))
  end)

  it("keeps a tab you moved the timeline to with <C-w>T when the tree tab ends", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      vim.api.nvim_set_current_win(d.timeline_win)
      vim.cmd("wincmd T")
      local moved = vim.api.nvim_get_current_tabpage()
      vim.api.nvim_win_close(d.root_win, true)
      _G.flush()
      return { moved = vim.api.nvim_tabpage_is_valid(moved) }
    ]])
    assert.are.same({ moved = true }, out)
  end)

  it("does not take over or wipe a sidebar that a TabNewEntered autocommand opened", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      vim.api.nvim_create_autocmd("TabNewEntered", { once = true, callback = function()
        vim.cmd("topleft 30vnew") vim.bo.buftype = "nofile" vim.bo.bufhidden = "hide" _G.side = vim.api.nvim_get_current_buf()
      end })
      vim.notify = function() end
      pcall(vim.cmd, "StrapsTree")
      return { side = vim.api.nvim_buf_is_valid(_G.side), shown = vim.fn.bufwinid(_G.side) ~= -1 and vim.api.nvim_win_get_buf(vim.fn.bufwinid(_G.side)) == _G.side }
    ]])
    assert.are.same({ side = true, shown = true }, out)
  end)

  for _, case in ipairs({ { layout = "split", size = { 140, 40 } }, { layout = "stacked", size = { 80, 40 } } }) do
    it("sets up a " .. case.layout .. " pane whose BufWinEnter autocommand failed once like the others", function()
      start(case.size, 2)
      local out = c.lua([[
        local target = _G.kids[2]
        vim.api.nvim_create_autocmd("BufWinEnter", { once = true, buffer = target, callback = function() error("bwe boom") end })
        vim.notify = function() end
        vim.cmd("StrapsTree")
        _G.flush()
        local d = require("straps_eyecandy.tree").get()
        local out = { layout = d.layout }
        for _, slot in ipairs(d.slots) do
          out[slot.buf == target and "target" or "other"] = { fillchars = vim.wo[slot.win].fillchars, fix = vim.wo[slot.win].winfixheight }
        end
        return out
      ]])
      assert.are.equal(case.layout, out.layout)
      assert.are.same(out.other, out.target)
    end)
  end

  it("forgets the tree tab without an error when an API call moves the chat window to another tab", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local errors = {}
      local notify = vim.notify
      vim.notify = function(m) errors[#errors + 1] = m end
      local first = vim.api.nvim_list_tabpages()[1]
      vim.api.nvim_win_set_config(d.root_win, { split = "right", win = vim.api.nvim_tabpage_get_win(first) })
      vim.wait(800)
      local early = next(require("straps_eyecandy.tree").all()) == nil
      vim.cmd("tabclose " .. vim.api.nvim_tabpage_get_number(d.tab))
      _G.flush()
      vim.notify = notify
      return { early = early, trees = next(require("straps_eyecandy.tree").all()) == nil, errmsg = vim.v.errmsg, errors = errors }
    ]])
    assert.are.same({ early = true, trees = true, errmsg = "", errors = {} }, out)
  end)

  it("lets go of a pane that an API call moves to another tab and opens new panes in the tree tab", function()
    start({ 140, 40 }, 3)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local pane = d.slots[1].win
      local first = vim.api.nvim_list_tabpages()[1]
      vim.api.nvim_win_set_config(pane, { split = "right", win = vim.api.nvim_tabpage_get_win(first) })
      _G.flush()
      _G.run(_G.kids[3])
      _G.flush()
      local where = {}
      for _, w in ipairs(vim.fn.win_findbuf(_G.kids[3])) do where[#where + 1] = vim.api.nvim_win_get_tabpage(w) == d.tab end
      local tracked = false
      for _, slot in ipairs(d.slots) do tracked = tracked or slot.win == pane end
      return { where = where, tracked = tracked, fix = vim.wo[pane].winfixheight or vim.wo[pane].winfixwidth }
    ]])
    assert.are.same({ where = { true }, tracked = false, fix = false }, out)
  end)

  it("reopens the timeline in the tree tab after an API call moves it to another tab", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local moved = d.timeline_win
      local first = vim.api.nvim_list_tabpages()[1]
      vim.api.nvim_win_set_config(moved, { split = "right", win = vim.api.nvim_tabpage_get_win(first) })
      _G.flush()
      vim.cmd("StrapsTree")
      _G.flush()
      return { tab = vim.api.nvim_win_get_tabpage(d.timeline_win) == d.tab, new = d.timeline_win ~= moved }
    ]])
    assert.are.same({ tab = true, new = true }, out)
  end)

  it("opens a new tree tab when :StrapsTree runs right after an API call moves the chat window away", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local first = vim.api.nvim_list_tabpages()[1]
      vim.api.nvim_win_set_config(d.root_win, { split = "right", win = vim.api.nvim_tabpage_get_win(first) })
      vim.cmd("tabnext 1")
      vim.api.nvim_set_current_win(d.root_win)
      vim.cmd("StrapsTree")
      local now = require("straps_eyecandy.tree").get()
      return { tree = now ~= nil and now ~= d, current = now ~= nil and now.tab == vim.api.nvim_get_current_tabpage() }
    ]])
    assert.are.same({ tree = true, current = true }, out)
  end)

  it("stops the tree tab timer when the tree tab is forgotten while it opens", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      local timers = {}
      local new = vim.uv.new_timer
      vim.uv.new_timer = function() local t = new() timers[#timers + 1] = t return t end
      vim.api.nvim_create_autocmd("FileType", { pattern = "strapstimeline", once = true, callback = function()
        vim.schedule(function() end)
        local d = require("straps_eyecandy.tree").get()
        if d then vim.api.nvim_win_close(d.root_win, true) end
      end })
      vim.notify = function() end
      pcall(vim.cmd, "StrapsTree")
      vim.wait(1200)
      vim.uv.new_timer = new
      local active = 0
      local need = require("straps_eyecandy.tree").NEED_MS
      for _, t in ipairs(timers) do if not t:is_closing() and t:is_active() and t:get_repeat() == need then active = active + 1 end end
      return { active = active, trees = next(require("straps_eyecandy.tree").all()) == nil }
    ]])
    assert.are.same({ active = 0, trees = true }, out)
  end)

  it("closes a window that a BufWinEnter autocommand opened before a pane open failed", function()
    start({ 140, 40 }, 2)
    local out = c.lua([[
      local target = _G.kids[2]
      vim.notify = function() end
      local armed = true
      vim.api.nvim_create_autocmd("BufWinEnter", { buffer = target, callback = function()
        if not armed then return end
        armed = false
        vim.cmd("new")
        error("bwe boom")
      end })
      vim.cmd("StrapsTree")
      _G.flush()
      local d = require("straps_eyecandy.tree").get()
      local strays = 0
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(d.tab)) do
        local known = w == d.root_win or w == d.timeline_win
        for _, slot in ipairs(d.slots) do known = known or slot.win == w end
        if not known and vim.api.nvim_win_get_config(w).relative == "" then strays = strays + 1 end
      end
      return strays
    ]])
    assert.are.equal(0, out)
  end)

  it("keeps managing a pane whose BufWinEnter autocommand failed once", function()
    start({ 140, 40 }, 2)
    local out = c.lua([[
      local target = _G.kids[2]
      vim.api.nvim_create_autocmd("BufWinEnter", { once = true, buffer = target, callback = function() error("bwe boom") end })
      vim.notify = function() end
      vim.cmd("StrapsTree")
      _G.flush()
      local d = require("straps_eyecandy.tree").get()
      local tracked = false
      for _, slot in ipairs(d.slots) do if slot.buf == target then tracked = true end end
      local strays = 0
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(d.tab)) do
        local known = w == d.root_win or w == d.timeline_win
        for _, slot in ipairs(d.slots) do known = known or slot.win == w end
        if not known and vim.api.nvim_win_get_config(w).relative == "" then strays = strays + 1 end
      end
      return { tracked = tracked, strays = strays }
    ]])
    assert.are.same({ tracked = true, strays = 0 }, out)
  end)

  it("opens the timeline in the tree tab when an autocommand switches tabs during open", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      vim.api.nvim_create_autocmd("BufWinEnter", { once = true, buffer = _G.s, callback = function() vim.cmd("tabprevious") end })
      vim.notify = function() end
      pcall(vim.cmd, "StrapsTree")
      local d = require("straps_eyecandy.tree").get(vim.api.nvim_list_tabpages()[2])
      return { same = d ~= nil and d.timeline_win ~= nil and vim.api.nvim_win_get_tabpage(d.timeline_win) == d.tab }
    ]])
    assert.are.same({ same = true }, out)
  end)

  it("opens a new tree tab when the old tree tab's chat window closed just before :StrapsTree", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local old = _G.tree()
      vim.api.nvim_win_close(old.root_win, true)
      vim.cmd("tabnext 1")
      vim.cmd("StrapsTree")
      local d = require("straps_eyecandy.tree").get()
      return { fresh = d ~= nil and d ~= old and vim.api.nvim_win_is_valid(d.root_win) }
    ]])
    assert.are.same({ fresh = true }, out)
  end)

  it("says it needs more room to show panes when it opens on a short screen with subagents", function()
    start({ 80, 10 }, 2)
    local said = c.lua([[
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return said
    ]])
    assert.are.equal("straps: the tree tab needs more room to show subagent panes", said)
  end)

  for _, case in ipairs({ { layout = "split", size = { 140, 40 }, move = "J" }, { layout = "stacked", size = { 80, 40 }, move = "L" } }) do
    it("stops sizing and opening panes after you move a pane with <C-w>" .. case.move .. " in the " .. case.layout .. " layout", function()
      start(case.size, 2)
      open()
      local out = c.lua([[
        local move = ...
        local d = _G.tree()
        local slot = d.slots[1]
        vim.api.nvim_set_current_win(slot.win)
        vim.cmd("wincmd " .. move)
        _G.flush()
        vim.api.nvim_win_close(d.slots[2] and d.slots[2].win or slot.win, true)
        _G.flush()
        local before = #d.slots
        _G.run(_G.kids[2])
        vim.wait(800)
        return { layout = d.layout, before = before, after = #d.slots }
      ]], case.move)
      assert.are.equal(case.layout, out.layout)
      assert.are.equal(out.before, out.after, vim.inspect(out))
    end)
  end

  it("keeps a timeline mapping and window option that a FileType autocommand sets", function()
    start({ 140, 40 }, 1)
    local out = c.lua([[
      vim.api.nvim_create_autocmd("FileType", { pattern = "strapstimeline", callback = function(ev)
        vim.keymap.set("n", "<CR>", "<Nop>", { buffer = ev.buf, desc = "USER" })
        vim.wo.number = true
      end })
      vim.cmd("StrapsTree")
      local d = require("straps_eyecandy.tree").get()
      local desc vim.api.nvim_buf_call(d.timeline_buf, function() desc = vim.fn.maparg("<CR>", "n", false, true).desc end)
      return { desc = desc, number = vim.wo[d.timeline_win].number }
    ]])
    assert.are.same({ desc = "USER", number = true }, out)
  end)

  it("leaves a pane with winfixbuf alone and keeps laying out", function()
    start({ 80, 24 }, 4)
    local layout = open()
    c.lua([[
      local d = _G.tree()
      _G.pinned = {}
      for _, slot in ipairs(d.slots) do
        vim.wo[slot.win].winfixbuf = true
        _G.pinned[slot.win] = slot.buf
      end
      for _, kid in ipairs(_G.kids) do if #vim.fn.win_findbuf(kid) == 0 then _G.target = kid end end
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(b) return b == _G.target or original(b) end
    ]])
    c.settle(900)
    assert.is_nil(c.lua([[return _G.tree().error]]))
    local after = c.lua([[return _G.layout()]])
    assert.are.equal(#layout.panes, #after.panes)
    assert.are.equal(1, after.hidden)
    assert.is_true(c.lua([[
      for win, buf in pairs(_G.pinned) do
        if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then return false end
      end
      return next(_G.pinned) ~= nil
    ]]))
  end)

  it("does not stop for a hit-enter prompt when the fallback notice fires on a narrow screen", function()
    start({ 62, 14 }, 3)
    c.lua([[for i = 1, 3 do _G.run(_G.kids[i]) end vim.cmd("StrapsTree")]])
    c.flush()
    assert.is_false(c.waits_for_key())
  end)

  it("does not stop for a hit-enter prompt with laststatus=0 on a short screen", function()
    start({ 80, 16 }, 4)
    c.lua([[vim.o.laststatus = 0 for i = 1, 4 do _G.run(_G.kids[i]) end vim.cmd("StrapsTree")]])
    c.flush()
    assert.is_false(c.waits_for_key())
  end)

  it("sizes side-by-side panes to winminheight", function()
    start({ 140, 20 }, 4)
    local out = c.lua([[
      vim.o.winheight = 3
      vim.o.winminheight = 3
      for i = 1, 4 do _G.run(_G.kids[i]) end
      vim.cmd("StrapsTree")
      return { error = _G.tree().error or false }
    ]])
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    assert.is_false(out.error)
    assert.are.equal("split", layout.layout)
    assert.are.equal(2, #layout.panes)
    assert.are.equal(2, layout.hidden)
  end)

  it("counts a global winbar in each pane with session_winbar off", function()
    start({ 80, 24 }, 4, nil)
    local layout = c.lua([[
      require("straps").config.session_winbar = false
      vim.go.winbar = "USERBAR"
      vim.cmd("StrapsTree")
      return true
    ]])
    c.flush()
    layout = c.lua([[return _G.layout()]])
    assert(layout.root >= 7, vim.inspect(layout))
    assert(#layout.panes > 0, vim.inspect(layout))
    for _, pane in ipairs(layout.panes) do assert.are.equal(2, pane.height, vim.inspect(layout)) end
  end)

  it("lays the tree tab out again when winminheight changes", function()
    start({ 80, 30 }, 2)
    open()
    c.lua([[vim.o.winheight = 4 vim.o.winminheight = 4]])
    assert.are.equal(4, c.lua([[return vim.o.winminheight]]))
    c.flush()
    local layout = c.lua([[return _G.layout()]])
    assert.are.equal(2, #layout.panes)
    for _, pane in ipairs(layout.panes) do assert.are.equal(5, pane.height) end
  end)

  it("draws the rows on screen after the lane count shrinks below the scrolled top line", function()
    start({ 120, 40 }, 9)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local timeline = require("straps_eyecandy.timeline")
      for _, kid in ipairs(_G.kids) do
        timeline.event(kid, { type = "start" })
        timeline.event(kid, { type = "thinking", turn = 1 })
        timeline.event(kid, { type = "done", reason = "ok" })
      end
      require("straps_eyecandy.tree").draw(d)
      vim.api.nvim_win_call(d.timeline_win, function() vim.cmd("normal! G") vim.fn.winrestview({ topline = 9 }) end)
      local lanes = {}
      for i = 1, 2 do lanes[i] = { buf = _G.kids[i], depth = 1 } end
      local top = vim.api.nvim_win_call(d.timeline_win, function() return vim.fn.line("w0") end)
      require("straps_eyecandy.tree").draw(d, lanes)
      local line = vim.api.nvim_buf_get_lines(d.timeline_buf, 1, 2, false)[1]
      return { top = top, bars = line:find("█", 1, true) ~= nil }
    ]])
    assert(out.top > 3, vim.inspect(out))
    assert.is_true(out.bars)
  end)

  it("draws bars only in the timeline rows on screen and the others at the next draw after a scroll", function()
    start({ 120, 40 }, 9)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local function bars(row)
        local line = vim.api.nvim_buf_get_lines(d.timeline_buf, row - 1, row, false)[1] or ""
        return line:find("█", 1, true) ~= nil
      end
      local timeline = require("straps_eyecandy.timeline")
      for _, kid in ipairs(_G.kids) do
        _G.run(kid)
        timeline.event(kid, { type = "start" })
        timeline.event(kid, { type = "thinking", turn = 1 })
      end
      require("straps_eyecandy.tree").draw(d)
      local last = vim.api.nvim_buf_line_count(d.timeline_buf)
      local before = { top = bars(3), bottom = bars(last) }
      vim.api.nvim_win_call(d.timeline_win, function() vim.cmd("normal! G") end)
      return { before = before, last = last }
    ]])
    c.flush()
    local after = c.lua([[
      local d = _G.tree()
      local line = vim.api.nvim_buf_get_lines(d.timeline_buf, ... - 1, ..., false)[1]
      return line:find("█", 1, true) ~= nil
    ]], out.last)
    assert.is_true(out.before.top)
    assert.is_false(out.before.bottom)
    assert.is_true(after)
  end)

  it("puts the chat in the window you are in when an autocommand opens an unnamed sidebar in the new tab", function()
    start({ 140, 40 }, 2)
    c.lua([[
      vim.api.nvim_create_autocmd("TabNewEntered", { once = true, callback = function()
        local cur = vim.api.nvim_get_current_win()
        vim.cmd("botright 30vnew") vim.bo.buftype = "nofile"
        vim.api.nvim_set_current_win(cur)
      end })
    ]])
    local layout = open()
    assert(layout.root_width > 30, vim.inspect(layout))
  end)

  it("counts a winbar that a plugin sets in each window with session_winbar off", function()
    start({ 100, 24 }, 4)
    c.lua([[
      require("straps").config.session_winbar = false
      vim.api.nvim_create_autocmd({ "BufWinEnter", "WinNew" }, { callback = function()
        if vim.bo.buftype ~= "nofile" then vim.wo.winbar = "%f" end
      end })
      vim.wo.winbar = "%f"
    ]])
    local layout = open()
    assert(layout.root >= 7, vim.inspect(layout))
    assert(#layout.panes > 0, vim.inspect(layout))
    for _, pane in ipairs(layout.panes) do assert.are.equal(2, pane.height, vim.inspect(layout)) end
  end)

  it("recomputes its colors when background changes without a colorscheme", function()
    start({ 120, 40 }, 0)
    local out = c.lua([[
      vim.o.termguicolors = true
      vim.g.colors_name = nil
      local before = vim.api.nvim_get_hl(0, { name = "StrapsEyecandyCinch1", link = false }).fg
      vim.o.background = "light"
      return { before = before, after = vim.api.nvim_get_hl(0, { name = "StrapsEyecandyCinch1", link = false }).fg }
    ]])
    assert.are_not.equal(out.before, out.after)
  end)

  it("draws scrolled-in timeline rows when nothing runs", function()
    start({ 120, 40 }, 9)
    c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      for _, kid in ipairs(_G.kids) do timeline.event(kid, { type = "start" }) timeline.event(kid, { type = "thinking", turn = 1 }) end
      _G.flush()
      for _, kid in ipairs(_G.kids) do timeline.event(kid, { type = "done", reason = "ok" }) end
    ]])
    open()
    c.settle(500)
    c.lua([[vim.api.nvim_set_current_win(_G.tree().timeline_win)]])
    c.input("G")
    c.flush()
    local last = c.lua([[
      local d = _G.tree()
      return vim.api.nvim_buf_get_lines(d.timeline_buf, -2, -1, false)[1]:find("█", 1, true) ~= nil
    ]])
    assert.is_true(last)
  end)

  it("keeps every timeline lane unfolded with a global foldmethod=indent", function()
    start({ 80, 24 }, 4)
    local closed = c.lua([[
      vim.o.foldmethod, vim.o.shiftwidth = "indent", 1
      vim.cmd("StrapsTree")
      local d = _G.tree()
      return vim.api.nvim_win_call(d.timeline_win, function()
        local out = {}
        for l = 1, vim.api.nvim_buf_line_count(d.timeline_buf) do
          if vim.fn.foldclosed(l) ~= -1 then out[#out + 1] = l end
        end
        return out
      end)
    ]])
    assert.are.same({}, closed)
  end)

  it("sizes stacked panes to winminheight", function()
    for _, min in ipairs({ 3, 4 }) do
      start({ 80, 30 }, 4)
      local out = c.lua([[
        vim.o.winheight = math.max(vim.o.winheight, ...) vim.o.winminheight = ...
        for i = 1, 2 do _G.run(_G.kids[i]) end
        vim.cmd("StrapsTree")
        return { error = _G.tree().error }
      ]], min)
      c.flush()
      local layout = c.lua([[return _G.layout()]])
      assert.is_nil(out.error)
      assert.is_nil(c.lua([[return _G.tree().error]]))
      assert(layout.root >= 7, vim.inspect(layout))
      for _, pane in ipairs(layout.panes) do assert.are.equal(min + 1, pane.height) end
      c.stop()
    end
    start({ 80, 24 }, 0)
  end)

  it("opens with a comma in fillchars", function()
    start({ 120, 40 }, 1)
    local out = c.lua([[
      vim.o.fillchars = "fold:,,eob:x"
      vim.cmd("StrapsTree")
      return { tree = _G.tree() ~= nil, msg = vim.fn.execute("messages") }
    ]])
    assert.is_true(out.tree, out.msg)
  end)

  it("leaves no buffer behind when the timeline window cannot open", function()
    start({ 120, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      vim.api.nvim_win_close(d.timeline_win, true)
      local before = #vim.api.nvim_list_bufs()
      local open_win = vim.api.nvim_open_win
      vim.api.nvim_open_win = function() error("E36: Not enough room") end
      vim.cmd("StrapsTree")
      vim.api.nvim_open_win = open_win
      return { before = before, after = #vim.api.nvim_list_bufs() }
    ]])
    assert.are.equal(out.before, out.after)
  end)

  it("ends the timeline when straps reports a run end without a done event", function()
    start({ 120, 40 }, 0)
    open()
    local reasons = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      timeline.event(_G.s, { type = "start" })
      timeline.event(_G.s, { type = "thinking", turn = 1 })
      vim.api.nvim_exec_autocmds("User", { pattern = "StrapsRunEnd", data = { bufnr = _G.s, reason = "error" } })
      local out = {}
      for _, e in ipairs(timeline.get(_G.s).ends) do out[#out + 1] = e.reason end
      return out
    ]])
    assert.are.same({ "error" }, reasons)
  end)

  it("keeps no undo history in the timeline and does not follow the chat's scrollbind", function()
    start({ 120, 40 }, 1)
    local out = c.lua([[
      vim.wo.scrollbind, vim.wo.cursorbind = true, true
      vim.cmd("StrapsTree")
      local d = _G.tree()
      return { undo = vim.bo[d.timeline_buf].undolevels, scb = vim.wo[d.timeline_win].scrollbind,
        crb = vim.wo[d.timeline_win].cursorbind }
    ]])
    assert.are.same({ undo = -1, scb = false, crb = false }, out)
  end)

  it("says so when it has no room to reopen the timeline", function()
    start({ 120, 40 }, 1)
    open()
    local msg = c.lua([[
      local d = _G.tree()
      vim.api.nvim_win_close(d.timeline_win, true)
      local open_win = vim.api.nvim_open_win
      vim.api.nvim_open_win = function() error("E36: Not enough room") end
      vim.cmd("StrapsTree")
      vim.api.nvim_open_win = open_win
      return vim.fn.execute("messages")
    ]])
    assert.truthy(msg:find("no room for the timeline", 1, true), msg)
  end)

  it("draws a long run's timeline about once a second, not on every tick", function()
    start({ 120, 40 }, 1)
    open()
    c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      _G.shift = 0
      timeline.now = function() return vim.uv.now() + _G.shift end
      _G.run(_G.kids[1])
      timeline.event(_G.kids[1], { type = "start" })
      timeline.event(_G.kids[1], { type = "thinking", turn = 1 })
    ]])
    c.settle(300)
    local draws = c.lua([[
      _G.shift = 600000
      local timeline = require("straps_eyecandy.timeline")
      require("straps_eyecandy.tree").draw(_G.tree())
      _G.draws = 0
      local draw = timeline.draw
      timeline.draw = function(...) _G.draws = _G.draws + 1 return draw(...) end
      return true
    ]])
    c.settle(1300)
    draws = c.lua([[return _G.draws]])
    assert(draws >= 1 and draws <= 3, draws .. " draws")
    c.lua([[
      require("straps_eyecandy.tree").draw(_G.tree())
      _G.draws = 0
      require("straps_eyecandy.timeline").event(_G.kids[1], { type = "tool", name = "grep" })
    ]])
    c.settle(300)
    assert.are.equal(1, c.lua([[return _G.draws]]))
  end)

  it("does not redraw a tree tab whose tab is in the background", function()
    start({ 120, 40 }, 1)
    open()
    c.lua([[
      _G.run(_G.kids[1])
    ]])
    assert(vim.wait(700, function() return c.lua([[return _G.tree().signature == _G.kids[1] .. "r"]]) end, 10))
    c.lua([[
      vim.cmd("tabprevious")
      local tree = require("straps_eyecandy.tree")
      _G.draws = 0
      local draw = tree.draw
      tree.draw = function(...) _G.draws = _G.draws + 1 return draw(...) end
    ]])
    c.settle(600)
    assert.are.equal(0, c.lua([[return _G.draws]]))
  end)

  it("does not redraw a background tree tab with animate off", function()
    start({ 120, 40 }, 1, { animate = false })
    open()
    c.lua([[_G.run(_G.kids[1])]])
    assert(vim.wait(700, function() return c.lua([[return _G.tree().signature == _G.kids[1] .. "r"]]) end, 10))
    c.lua([[
      vim.cmd("tabprevious")
      local tree = require("straps_eyecandy.tree")
      _G.draws = 0
      local draw = tree.draw
      tree.draw = function(...) _G.draws = _G.draws + 1 return draw(...) end
    ]])
    c.settle(1200)
    assert.are.equal(0, c.lua([[return _G.draws]]))
  end)

  it("fits the timeline rows inside the window when it has a statuscolumn, line numbers or a colorcolumn", function()
    start({ 120, 40 }, 1)
    local out = c.lua([[
      vim.o.statuscolumn = "%s%=%l "
      vim.o.colorcolumn = "80"
      vim.cmd("StrapsTree")
      vim.cmd("redraw")
      local d = require("straps_eyecandy.tree").get()
      vim.wo[d.timeline_win].number = true
      vim.cmd("redraw")
      require("straps_eyecandy.tree").draw(d)
      local info = vim.fn.getwininfo(d.timeline_win)[1]
      local line = vim.api.nvim_buf_get_lines(d.timeline_buf, 1, 2, false)[1]
      return { line = line, cc = vim.wo[d.timeline_win].colorcolumn, room = info.width - info.textoff, used = vim.api.nvim_strwidth(line) }
    ]])
    assert.are.equal("", out.cc)
    assert(out.used <= out.room, out.used .. " > " .. out.room .. " " .. out.line)
  end)

  it("keeps managing panes after you close the timeline", function()
    start({ 80, 24 }, 4)
    c.lua([[_G.run(_G.kids[1])]])
    open()
    local waiting = c.lua([[
      vim.api.nvim_win_close(_G.tree().timeline_win, false)
      local target = _G.kids[4]
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(buf) return buf == target or original(buf) end
      return target
    ]])
    c.settle(900)
    assert.is_true(c.lua([[return _G.shown(...)]], waiting))
  end)

  it("ignores Enter in a timeline whose tree tab closed", function()
    start({ 120, 40 }, 1)
    open()
    local out = c.lua([[
      local tree = require("straps_eyecandy.tree")
      local d = _G.tree()
      vim.cmd("tabclose")
      vim.cmd("enew")
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "b", "c" })
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      return { pcall(tree.jump, d) }
    ]])
    assert.is_true(out[1], tostring(out[2]))
  end)

  it("deletes the old timeline buffer when the timeline moved to another tab and you reopen it", function()
    start({ 120, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local old = d.timeline_buf
      vim.api.nvim_set_current_win(d.timeline_win)
      vim.cmd("wincmd T")
      vim.cmd("tabprevious")
      vim.cmd("StrapsTree")
      return { old = vim.api.nvim_buf_is_valid(old), name = vim.api.nvim_buf_get_name(_G.tree().timeline_buf) }
    ]])
    assert.is_false(out.old)
    assert.truthy(out.name:find("straps://tree/", 1, true), out.name)
  end)

  it("drops every timeline record when setup turns the tree tab off", function()
    start({ 120, 40 }, 0)
    local gone = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      timeline.event(_G.s, { type = "start" })
      require("straps_eyecandy").setup({ home = false, tree = false })
      return timeline.get(_G.s) == nil
    ]])
    assert.is_true(gone)
  end)

  it("leaves a modified buffer that an autocommand shows in the new tab alone", function()
    start({ 120, 40 }, 0)
    local out = c.lua([[
      vim.o.hidden = true
      vim.cmd("tabnew")
      local mine = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_lines(mine, 0, -1, false, { "unsaved" })
      vim.cmd("tabclose")
      vim.api.nvim_create_autocmd("TabNewEntered", { once = true, command = "buffer " .. mine })
      local tabs = #vim.api.nvim_list_tabpages()
      vim.cmd("StrapsTree")
      return { valid = vim.api.nvim_buf_is_valid(mine), modified = vim.bo[mine].modified, hidden = vim.bo[mine].bufhidden,
        tabs = #vim.api.nvim_list_tabpages() - tabs }
    ]])
    assert.is_true(out.valid)
    assert.is_true(out.modified)
    assert.are.equal("", out.hidden)
    assert.are.equal(0, out.tabs)
  end)

  it("lays the tree tab out again when showtabline changes", function()
    start({ 80, 30 }, 2)
    open()
    local passes = c.lua([[
      local tree = require("straps_eyecandy.tree")
      local pass = tree.pass
      _G.passes = 0
      tree.pass = function(...) _G.passes = _G.passes + 1 return pass(...) end
      vim.o.showtabline = 0
      vim.wait(100)
      return _G.passes
    ]])
    assert.are.equal(1, passes)
  end)

  it("says so when Enter is on a lane whose chat has no pane", function()
    start({ 120, 40 }, 1)
    open()
    local said = c.lua([[
      local d = _G.tree()
      for _, slot in ipairs(d.slots) do vim.api.nvim_win_close(slot.win, true) end
      local said
      vim.notify = function(text) said = text end
      vim.api.nvim_set_current_win(d.timeline_win)
      for row, buf in pairs(d.view.rows) do if buf == _G.kids[1] then vim.api.nvim_win_set_cursor(0, { row, 0 }) end end
      require("straps_eyecandy.tree").jump(d)
      return said
    ]])
    assert.truthy(said and said:find("has no pane", 1, true), tostring(said))
  end)

  it("opens no second tree tab when you run :StrapsTree from a non-chat window in the tree tab", function()
    start({ 120, 40 }, 1)
    open()
    local out = c.lua([[
      local tabs = #vim.api.nvim_list_tabpages()
      vim.cmd("botright new")
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return { tabs = #vim.api.nvim_list_tabpages() - tabs, said = said or false }
    ]])
    assert.are.equal(0, out.tabs)
    assert.is_false(out.said)
  end)

  it("gives a finished child's pane to a child that needs permission within one timer period", function()
    start({ 80, 24 }, 4)
    c.lua([[_G.run(_G.kids[1])]])
    local layout = open()
    assert.are.equal(2, #layout.panes)
    local before = c.lua([[return vim.api.nvim_get_current_win()]])
    local waiting = c.lua([[
      local target = _G.kids[4]
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(buf) return buf == target or original(buf) end
      return target
    ]])
    c.settle(800)
    layout = c.lua([[return _G.layout()]])
    local bufs = {}
    for _, pane in ipairs(layout.panes) do bufs[#bufs + 1] = pane.buf end
    assert.truthy(vim.tbl_contains(bufs, waiting), vim.inspect(bufs))
    assert.truthy(vim.tbl_contains(bufs, c.lua([[return _G.kids[1] ]])))
    assert.are.equal(before, c.lua([[return vim.api.nvim_get_current_win()]]))
  end)

  it("does not refill a pane you closed until that child runs again", function()
    start({ 140, 40 }, 2)
    local layout = open()
    local closed = layout.panes[1].buf
    c.lua([[vim.api.nvim_win_close(..., false)]], layout.panes[1].win)
    c.flush()
    assert.is_false(c.lua([[return _G.shown(...)]], closed))
    c.lua([[_G.run(...)]], closed)
    c.flush()
    assert.is_true(c.lua([[return _G.shown(...)]], closed))
  end)

  it("keeps a pane you closed open after it reopened because its child needed you", function()
    start({ 140, 40 }, 2)
    local layout = open()
    local closed = layout.panes[1].buf
    c.lua([[vim.api.nvim_win_close(..., false)]], layout.panes[1].win)
    c.flush()
    c.lua([[
      _G.target = ...
      local attention = require("straps.attention")
      _G.original = attention.permission_wait
      attention.permission_wait = function(b) return b == _G.target or _G.original(b) end
    ]], closed)
    c.settle(900)
    assert.is_true(c.lua([[return _G.shown(...)]], closed))
    c.lua([[require("straps.attention").permission_wait = _G.original]])
    c.settle(900)
    assert.is_true(c.lua([[return _G.shown(...)]], closed))
  end)

  it("never takes focus when it opens a pane", function()
    start({ 140, 40 }, 1)
    open()
    local before = c.lua([[return vim.api.nvim_get_current_win()]])
    c.lua([[_G.run(_G.child())]])
    c.flush()
    assert.are.equal(before, c.lua([[return vim.api.nvim_get_current_win()]]))
  end)

  it("keeps the pane you are in when the rows run out and closes it after you leave", function()
    start({ 80, 24 }, 4)
    local layout = open()
    c.lua([[vim.api.nvim_set_current_win(...)]], layout.panes[1].win)
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 80, 20)
    c.flush()
    layout = c.lua([[return _G.layout()]])
    assert.are.equal(1, #layout.panes)
    c.lua([[vim.api.nvim_set_current_win(_G.tree().root_win)]])
    c.flush()
    assert.are.equal(0, #c.lua([[return _G.layout()]]).panes)
  end)
end)

describe("tree tab lifecycle", function()
  after_each(function() c.stop() end)

  it("switches to the existing tree tab instead of opening a second one", function()
    start({ 140, 40 }, 1)
    open()
    c.lua([[vim.cmd("tabnext 1") vim.cmd("StrapsTree")]])
    assert.are.equal(2, c.lua([[return #vim.api.nvim_list_tabpages()]]))
    assert.are.equal(2, c.lua([[return vim.fn.tabpagenr()]]))
  end)

  it("reopens the timeline on the next :StrapsTree after you close it", function()
    start({ 140, 40 }, 1)
    open()
    c.lua([[vim.api.nvim_win_close(_G.tree().timeline_win, false)]])
    c.flush()
    c.lua([[vim.cmd("StrapsTree")]])
    c.flush()
    assert.are.equal(2, c.lua([[return #vim.api.nvim_list_tabpages()]]))
    assert.is_true(c.lua([[return vim.api.nvim_win_is_valid(_G.tree().timeline_win)]]))
  end)

  it("keeps the tab and your windows when you close the root window", function()
    start({ 140, 40 }, 1)
    open()
    local mine = c.lua([[vim.cmd("botright split") local win = vim.api.nvim_get_current_win() vim.api.nvim_win_close(_G.tree().root_win,
      false) return win]])
    c.flush()
    assert.are.equal(2, c.lua([[return #vim.api.nvim_list_tabpages()]]))
    assert.is_true(c.lua([[return vim.api.nvim_win_is_valid(...)]], mine))
    assert.is_nil(c.lua([[return next(require("straps_eyecandy.tree").all())]]))
  end)

  it("forgets the tree tab and leaves its tab open without the timeline when the root session is wiped", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local tab, timeline = d.tab, d.timeline_buf
      vim.cmd("tabnext 1") vim.cmd("enew")
      vim.api.nvim_buf_delete(_G.s, { force = true })
      _G.flush()
      return { tabs = #vim.api.nvim_list_tabpages(), tab = vim.api.nvim_tabpage_is_valid(tab),
        timeline = vim.api.nvim_buf_is_valid(timeline), trees = next(require("straps_eyecandy.tree").all()) == nil }
    ]])
    assert.are.same({ tabs = 2, tab = true, timeline = false, trees = true }, out)
  end)

  it("leaves the tree tab open when the root session is wiped and you have your own window there", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      vim.o.hidden = false
      vim.cmd("botright vnew")
      local term = vim.fn.jobstart({ "sleep", "100" }, { term = true })
      local buf = vim.api.nvim_get_current_buf()
      vim.cmd("tabnext 1") vim.cmd("enew")
      vim.api.nvim_buf_delete(_G.s, { force = true })
      _G.flush()
      local alive = vim.fn.jobwait({ term }, 0)[1] == -1
      vim.fn.jobstop(term)
      return { tabs = #vim.api.nvim_list_tabpages(), buf = vim.api.nvim_buf_is_valid(buf), alive = alive, trees = next(require("straps_eyecandy.tree").all()) == nil }
    ]])
    assert.are.same({ tabs = 2, buf = true, alive = true, trees = true }, out)
  end)

  it("lays the tree tab out again when an option that changes its room is set", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local tree = require("straps_eyecandy.tree")
      local pass = tree.pass
      local passes = {}
      vim.o.winheight = 5
      _G.flush()
      for _, name in ipairs({ "showtabline", "laststatus", "cmdheight", "winminheight", "winheight", "winbar" }) do
        local count = 0
        tree.pass = function(...) count = count + 1 return pass(...) end
        local old = vim.o[name]
        vim.o[name] = name == "winbar" and "BAR" or name == "laststatus" and 3 or name == "winheight" and 6 or 2
        _G.flush()
        vim.o[name] = old
        _G.flush()
        passes[name] = count > 0
      end
      tree.pass = pass
      return passes
    ]])
    assert.are.same({ showtabline = true, laststatus = true, cmdheight = true, winminheight = true, winheight = true, winbar = true }, out)
  end)

  it("records a subagent's wait while the tree tab is in the background", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      _G.run(_G.kids[1])
      _G.flush()
      vim.cmd("tabnew")
      local loop, attention = require("straps.loop"), require("straps.attention")
      local running, wait_ms = loop.running, attention.wait_ms
      loop.running = function(b) return b == _G.kids[1] or running(b) end
      attention.wait_ms = function(b) if b == _G.kids[1] then return 5000 end return wait_ms(b) end
      vim.wait(require("straps_eyecandy.tree").NEED_MS * 3)
      local waits = 0
      local r = require("straps_eyecandy.timeline").get(_G.kids[1])
      for _, span in ipairs(r and r.spans or {}) do if span.kind == "wait" then waits = waits + 1 end end
      loop.running, attention.wait_ms = running, wait_ms
      return waits
    ]])
    assert.are.equal(1, out)
  end)

  for _, case in ipairs({ { layout = "split", size = { 140, 30 }, kids = 4 }, { layout = "stacked", size = { 80, 40 }, kids = 4 } }) do
    it("opens every " .. case.layout .. " pane with noequalalways", function()
      start(case.size, case.kids)
      local out = c.lua([[
        vim.o.equalalways = false
        vim.notify = function() end
        for i = 1, #_G.kids do _G.run(_G.kids[i]) end
        vim.cmd("StrapsTree")
        _G.flush()
        local d = _G.tree()
        return { layout = d.layout, error = d.error or false, panes = #d.slots }
      ]])
      assert.are.same({ layout = case.layout, error = false, panes = case.kids }, out)
    end)
  end

  it("keeps a pane you closed in place closed while another pane is moved", function()
    start({ 140, 40 }, 3)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local a, b = d.slots[1], d.slots[2]
      vim.api.nvim_set_current_win(a.win)
      vim.cmd("wincmd K")
      _G.flush()
      vim.api.nvim_win_close(b.win, true)
      _G.flush()
      vim.api.nvim_win_close(a.win, true)
      _G.flush()
      return { b = d.closed[b.buf] == true, shown_b = #vim.fn.win_findbuf(b.buf), a = d.closed[a.buf] == true }
    ]])
    assert.are.same({ b = true, shown_b = 0, a = false }, out)
  end)

  for _, move in ipairs({ "J", "K" }) do
  it("reopens a stacked pane in place after you move it with <C-w>" .. move .. " and close it", function()
    start({ 80, 30 }, 2)
    open()
    local out = c.lua([[
      local move = ...
      local d = _G.tree()
      local slot = d.slots[1]
      local buf = slot.buf
      vim.api.nvim_set_current_win(slot.win)
      vim.cmd("wincmd " .. move)
      _G.flush()
      vim.api.nvim_win_close(slot.win, true)
      _G.flush()
      return { layout = d.layout, closed = d.closed[buf] == true, shown = #vim.fn.win_findbuf(buf) }
    ]], move)
    assert.are.same({ layout = "stacked", closed = false, shown = 1 }, out)
  end)
  end

  it("frees a stacked pane window you open a file in from the tree tab's fixed height", function()
    start({ 80, 40 }, 2)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local win = d.slots[1].win
      local fixed = vim.wo[win].winfixheight
      vim.api.nvim_set_current_win(win)
      vim.cmd("edit " .. vim.fn.tempname())
      require("straps_eyecandy.tree").pass(d)
      local during = vim.wo[win].winfixheight
      vim.api.nvim_win_close(d.root_win, true)
      _G.flush()
      return { layout = d.layout, fixed = fixed, during = during, after = vim.wo[win].winfixheight }
    ]])
    assert.are.same({ layout = "stacked", fixed = true, during = false, after = false }, out)
  end)

  for _, case in ipairs({ { size = { 80, 30 }, kids = 2, wmh = 5 }, { size = { 80, 30 }, kids = 1, wmh = 10 }, { size = { 80, 60 }, kids = 4, wmh = 10 } }) do
    it("sizes the timeline and chat for winminheight " .. case.wmh .. " at " .. case.size[1] .. "x" .. case.size[2] .. " without a layout error", function()
      start(case.size, case.kids)
      local out = c.lua([[
        local wmh = ...
        vim.o.winheight = wmh
        vim.o.winminheight = wmh
        local said = {}
        vim.notify = function(text) said[#said + 1] = text end
        for i = 1, #_G.kids do _G.run(_G.kids[i]) end
        vim.cmd("StrapsTree")
        _G.flush()
        local d = _G.tree()
        local text = 0
        if d and vim.api.nvim_win_is_valid(d.root_win) then text = vim.api.nvim_win_get_height(d.root_win) end
        return { error = d and d.error or false, said = table.concat(said, "|"), root = text }
      ]], case.wmh)
      assert.is_false(out.error, vim.inspect(out))
      assert.is_nil(out.said:find("layout failed", 1, true), out.said)
      assert(out.root >= 7, vim.inspect(out))
    end)
  end

  it("lets go of a pane that an API call turns into a float and opens the next pane", function()
    start({ 140, 40 }, 3)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local pane = d.slots[1].win
      vim.api.nvim_win_set_config(pane, { relative = "editor", row = 1, col = 1, width = 30, height = 5 })
      _G.flush()
      _G.run(_G.kids[3])
      _G.flush()
      local tracked = false
      for _, slot in ipairs(d.slots) do tracked = tracked or slot.win == pane end
      local shown = false
      for _, w in ipairs(vim.fn.win_findbuf(_G.kids[3])) do shown = shown or (vim.api.nvim_win_get_tabpage(w) == d.tab and vim.api.nvim_win_get_config(w).relative == "") end
      return { tracked = tracked, shown = shown }
    ]])
    assert.are.same({ tracked = false, shown = true }, out)
  end)

  it("reopens a moved pane in place after you close it", function()
    start({ 140, 40 }, 2)
    open()
    local out = c.lua([[
      local d = _G.tree()
      local slot = d.slots[1]
      local buf = slot.buf
      vim.api.nvim_set_current_win(slot.win)
      vim.cmd("wincmd K")
      _G.flush()
      vim.api.nvim_win_close(slot.win, true)
      _G.flush()
      return { closed = d.closed[buf] == true, shown = #vim.fn.win_findbuf(buf) }
    ]])
    assert.are.same({ closed = false, shown = 1 }, out)
  end)

  it("gives the extra rows to the bottom panes on screen after you swap two panes", function()
    start({ 140, 41 }, 3)
    open()
    local out = c.lua([[
      local d = _G.tree()
      vim.api.nvim_set_current_win(d.slots[1].win)
      vim.cmd("wincmd x")
      require("straps_eyecandy.tree").pass(d)
      local wins = {}
      for _, slot in ipairs(d.slots) do wins[#wins + 1] = slot.win end
      table.sort(wins, function(a, b) return vim.api.nvim_win_get_position(a)[1] < vim.api.nvim_win_get_position(b)[1] end)
      local heights = {}
      for _, win in ipairs(wins) do heights[#heights + 1] = vim.api.nvim_win_get_height(win) end
      return heights
    ]])
    for i = 2, #out do assert(out[i] >= out[i - 1], vim.inspect(out)) end
    assert(out[#out] > out[1], vim.inspect(out))
  end)

  local kept = {
    ["a terminal started in place in a pane"] = [[
      vim.api.nvim_set_current_win(d.slots[1].win) vim.cmd("enew")
      _G.job = vim.fn.jobstart({ "sleep", "100" }, { term = true })
      return vim.api.nvim_get_current_buf()
    ]],
    ["scratch text in the chat window"] = [[
      vim.api.nvim_set_current_win(d.root_win) vim.cmd("enew")
      vim.bo.buftype, vim.bo.bufhidden = "nofile", "wipe"
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "my notes" })
      return vim.api.nvim_get_current_buf()
    ]],
    ["an empty named file you have not written"] = [[
      vim.api.nvim_set_current_win(d.slots[1].win) vim.cmd("edit unsaved_" .. vim.fn.getpid() .. ".txt")
      return vim.api.nvim_get_current_buf()
    ]],
    ["an empty nofile buffer that hides"] = [[
      vim.api.nvim_set_current_win(d.root_win) vim.cmd("enew")
      vim.bo.buftype, vim.bo.bufhidden = "nofile", "hide"
      return vim.api.nvim_get_current_buf()
    ]],
    ["unnamed text marked unmodified"] = [[
      vim.api.nvim_set_current_win(d.root_win) vim.cmd("enew")
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "kept text" })
      vim.bo.modified = false
      vim.bo.bufhidden = "wipe"
      return vim.api.nvim_get_current_buf()
    ]],
    ["an unnamed empty buffer marked modified"] = [[
      vim.api.nvim_set_current_win(d.root_win) vim.cmd("enew")
      vim.bo.modified = true
      return vim.api.nvim_get_current_buf()
    ]],
    ["a floating terminal"] = [[
      local scratch = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_open_win(scratch, true, { relative = "editor", row = 1, col = 1, width = 20, height = 4 })
      _G.job = vim.fn.jobstart({ "sleep", "100" }, { term = true })
      return vim.api.nvim_get_current_buf()
    ]],
  }
  for name, make in pairs(kept) do
    it("leaves the tree tab open when the root session is wiped with " .. name .. " in it", function()
      start({ 140, 40 }, 1)
      open()
      local out = c.lua([[
        vim.o.hidden = false
        local d = _G.tree()
        local buf = loadstring(...)()
        vim.cmd("tabnext 1") vim.cmd("enew")
        vim.api.nvim_buf_delete(_G.s, { force = true })
        _G.flush()
        local alive = not _G.job or vim.fn.jobwait({ _G.job }, 0)[1] == -1
        if _G.job then vim.fn.jobstop(_G.job) end
        return { tabs = #vim.api.nvim_list_tabpages(), buf = vim.api.nvim_buf_is_valid(buf), alive = alive }
      ]], "local d = _G.tree() " .. make)
      assert.are.same({ tabs = 2, buf = true, alive = true }, out)
    end)
  end

  it("forgets the tree tab when its tab closes", function()
    start({ 140, 40 }, 1)
    open()
    c.lua([[vim.cmd("tabclose")]])
    c.flush()
    assert.is_nil(c.lua([[return next(require("straps_eyecandy.tree").all())]]))
  end)

  it("opens the tree tab for the agent under the cursor with D in the agents list", function()
    start({ 140, 40 }, 1)
    c.lua([[vim.cmd("StrapsAgents")]])
    c.flush()
    local row = c.lua([[
      local agents = require("straps.agents")
      local buf = vim.api.nvim_get_current_buf()
      for lnum = 1, vim.api.nvim_buf_line_count(buf) do
        local entry = agents.line(buf, lnum)
        if entry and entry.bufnr == _G.kids[1] then return lnum end
      end
    ]])
    c.lua([[vim.api.nvim_win_set_cursor(0, { ..., 0 })]], row)
    c.input("D")
    c.flush()
    assert.are.equal(c.lua([[return _G.s]]), c.lua([[return _G.tree() and _G.tree().root]]))
  end)

  it("says to put the cursor on an agent when D is pressed on the heading", function()
    start({ 140, 40 }, 1)
    c.lua([[vim.cmd("StrapsAgents")]])
    c.flush()
    c.lua([[vim.api.nvim_win_set_cursor(0, { 1, 0 }) _G.said = nil vim.notify = function(text) _G.said = text end]])
    c.input("D")
    c.flush()
    local said = c.lua([[return _G.said]])
    assert.truthy(said and said:find("put the cursor on an agent", 1, true), tostring(said))
  end)
end)

describe("tree tab timeline", function()
  after_each(function() c.stop() end)

  it("keeps redrawing during a run with animate off", function()
    start({ 140, 40 }, 0, { animate = false })
    c.lua([[_G.run(_G.s)]])
    open()
    local first = c.lua([[return vim.api.nvim_buf_get_lines(_G.tree().timeline_buf, 1, 2, false)[1] ]])
    c.settle(1700)
    local later = c.lua([[return vim.api.nvim_buf_get_lines(_G.tree().timeline_buf, 1, 2, false)[1] ]])
    assert.are_not.equal(first, later)
  end)

  it("redraws an idle timeline when a chat in the tree tab gets a new name", function()
    start({ 140, 40 }, 1)
    open()
    c.flush()
    c.lua([[vim.b[_G.kids[1] ].straps_task = "brandnewtask" require("straps_eyecandy.session").name(_G.kids[1])]])
    c.flush()
    local text = c.lua([[return table.concat(vim.api.nvim_buf_get_lines(_G.tree().timeline_buf, 0, -1, false), "\n")]])
    assert.truthy(text:find("brandnewtask", 1, true), text)
  end)

  it("says so when Enter is on a turn that left no block", function()
    start({ 140, 40 }, 1)
    open()
    local said = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local kid = _G.kids[1]
      timeline.event(kid, { type = "start" })
      timeline.event(kid, { type = "thinking", turn = 1 })
      _G.flush()
      timeline.event(kid, { type = "done", reason = "ok" })
      local d = _G.tree()
      require("straps_eyecandy.tree").draw(d)
      vim.api.nvim_set_current_win(d.timeline_win)
      for row, buf in pairs(d.view.rows) do
        if buf == kid then
          local line = vim.api.nvim_buf_get_lines(d.timeline_buf, row - 1, row, false)[1]
          vim.api.nvim_win_set_cursor(0, { row, line:find("█", 1, true) - 1 })
        end
      end
      local said
      vim.notify = function(text) said = text end
      require("straps_eyecandy.tree").jump(d)
      return said
    ]])
    assert.truthy(said and said:find("left no block", 1, true), tostring(said))
  end)

  it("says to open a chat first when :StrapsTree runs from a plain buffer", function()
    start({ 140, 40 }, 0)
    local said = c.lua([[
      vim.cmd("tabnew")
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return said
    ]])
    assert.truthy(said and said:find("open a session first, then :StrapsTree", 1, true), tostring(said))
  end)

  it("keeps redrawing a run after you leave the tree tab and return with headers, statusline and tabline off", function()
    start({ 140, 40 }, 0, { headers = false, statusline = false, tabline = false })
    c.lua([[_G.run(_G.s)]])
    open()
    c.lua([[vim.cmd("tabnext 1")]])
    c.settle(1000)
    c.lua([[vim.cmd("tabnext 2")]])
    c.flush()
    local first = c.lua([[return vim.api.nvim_buf_get_lines(_G.tree().timeline_buf, 1, 2, false)[1] ]])
    c.settle(1700)
    local later = c.lua([[return vim.api.nvim_buf_get_lines(_G.tree().timeline_buf, 1, 2, false)[1] ]])
    assert.are_not.equal(first, later)
  end)

  it("clears the window sizes it fixed when it stops managing the tab", function()
    start({ 140, 40 }, 2)
    local layout = open()
    local out = c.lua([[
      local root = _G.tree().root_win
      local before = vim.wo[root].winfixwidth
      require("straps_eyecandy").setup({ home = false, tree = false })
      return { before = before, after = vim.wo[root].winfixwidth }
    ]])
    assert.are.same({ before = true, after = false }, out)
    assert.truthy(layout)
  end)

  it("clears the stacked panes' fixed heights when it stops managing the tab", function()
    start({ 80, 24 }, 2)
    open()
    local out = c.lua([[
      local wins = {}
      for _, slot in ipairs(_G.tree().slots) do wins[#wins + 1] = slot.win end
      local before = {}
      for _, w in ipairs(wins) do before[#before + 1] = vim.wo[w].winfixheight end
      require("straps_eyecandy").setup({ home = false, tree = false })
      local after = {}
      for _, w in ipairs(wins) do after[#after + 1] = vim.wo[w].winfixheight end
      return { before = before, after = after }
    ]])
    assert.are.same({ before = { true, true }, after = { false, false } }, out)
  end)

  it("keeps the tab when you run :only in the timeline", function()
    start({ 140, 40 }, 1)
    open()
    local out = c.lua([[
      local tab = vim.api.nvim_get_current_tabpage()
      vim.api.nvim_set_current_win(_G.tree().timeline_win)
      vim.cmd("only")
      _G.tab = tab
      return true
    ]])
    c.flush()
    out = c.lua([[return { same = vim.api.nvim_get_current_tabpage() == _G.tab, valid = vim.api.nvim_tabpage_is_valid(_G.tab),
      fixed = vim.wo.winfixheight }]])
    assert.are.same({ same = true, valid = true, fixed = false }, out)
  end)

  it("jumps to the tool call under the cursor with Enter", function()
    start({ 140, 40 }, 0)
    local target = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local state = require("straps.state")
      _G.clock = 0
      timeline.now = function() return _G.clock end
      local function ev(ms, type, extra) _G.clock = ms timeline.event(_G.s, vim.tbl_extend("force", { type = type }, extra or {})) end
      state.append(_G.s, "assistant", nil, "")
      ev(0, "thinking")
      state.append(_G.s, "tool_use", { id = "a", name = "grep" }, "{}")
      ev(1000, "tool", { name = "grep" })
      ev(9000, "tool_done", { name = "grep", is_error = false })
      ev(10000, "done", { reason = "ok" })
      for _, block in ipairs(state.list_blocks(_G.s)) do if block.kind == "tool_use" then return block.marker_lnum end end
    ]])
    open()
    c.lua([[
      local d = _G.tree()
      vim.api.nvim_set_current_win(d.timeline_win)
      local col = d.view.label + 1 + math.floor(d.view.bars / 2)
      local line = vim.api.nvim_buf_get_lines(d.timeline_buf, 1, 2, false)[1]
      vim.api.nvim_win_set_cursor(0, { 2, vim.str_byteindex(line, "utf-32", col) })
    ]])
    c.input("<CR>")
    c.flush()
    local at = c.lua([[return { win = vim.api.nvim_get_current_win(), root = _G.tree().root_win, row = vim.api.nvim_win_get_cursor(0)[1]
      }]])
    assert.are.equal(at.root, at.win)
    assert.are.equal(target, at.row)
  end)
end)

describe("moving along the timeline", function()
  after_each(function() c.stop() end)

  local function record(size)
    start(size or { 140, 40 }, 2)
    c.lua([[
      local timeline, state = require("straps_eyecandy.timeline"), require("straps.state")
      _G.clock = 0
      timeline.now = function() return _G.clock end
      _G.ev = function(buf, ms, type, extra) _G.clock = ms timeline.event(buf, vim.tbl_extend("force", { type = type }, extra or {})) end
      local function call(buf, id, name, from, to)
        state.append(buf, "assistant", nil, ("text\n"):rep(60))
        _G.ev(buf, from - 100, "thinking")
        state.append(buf, "tool_use", { id = id, name = name }, "{}")
        _G.ev(buf, from, "tool", { name = name })
        _G.ev(buf, to, "tool_done", { name = name, is_error = false })
      end
      call(_G.s, "a", "grep", 100, 5000)
      call(_G.s, "b", "bash", 5000, 9900)
      state.append(_G.s, "assistant", nil, ("text\n"):rep(60))
      _G.ev(_G.s, 10000, "done", { reason = "ok" })
      local kid = _G.kids[1]
      call(kid, "k", "read_file", 100, 9900)
      state.append(kid, "assistant", nil, ("text\n"):rep(60))
      _G.ev(kid, 10000, "done", { reason = "ok" })
      _G.row_of = function(buf, id)
        for _, block in ipairs(state.list_blocks(buf)) do if block.attrs and block.attrs.id == id then return block.marker_lnum end end
      end
      _G.pane = function(buf)
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.api.nvim_win_get_buf(win) == buf then return win end end
      end
      _G.top = function(buf) return vim.fn.line("w0", _G.pane(buf)) end
      _G.views = function()
        local out = {}
        for i, buf in ipairs({ _G.s, _G.kids[1], _G.kids[2] }) do out[i] = vim.api.nvim_win_call(_G.pane(buf), vim.fn.winsaveview) end
        return out
      end
    ]])
    open()
    c.lua([[local d = _G.tree()
      for _, buf in ipairs({ _G.s, _G.kids[1] }) do vim.api.nvim_win_set_cursor(_G.pane(buf), { vim.api.nvim_buf_line_count(buf), 0 }) end]])
    c.flush()
    c.lua([[vim.api.nvim_set_current_win(_G.tree().timeline_win) vim.api.nvim_win_set_cursor(0, { 2, 0 })]])
    c.flush()
    c.lua([[_G.before = _G.views()]])
  end
  local function to(part, row)
    c.lua([[local part, row = ...
      local d = _G.tree()
      local col = d.view.label + 1 + math.floor(d.view.bars * part)
      vim.api.nvim_win_set_cursor(d.timeline_win, { row, vim.fn.virtcol2col(d.timeline_win, row, col + 1) - 1 })]], part, row or 2)
    c.flush()
  end
  local function at(name) return c.lua("return " .. name) end

  it("scrolls every pane to what its chat did then, and puts the views back when you leave", function()
    record()
    to(0.2)
    assert.are.equal(at([[_G.row_of(_G.s, "a")]]), at("_G.top(_G.s)"))
    assert.are.equal(at([[_G.row_of(_G.kids[1], "k")]]), at("_G.top(_G.kids[1])"))
    assert.are.same(at("_G.before[3]"), at("_G.views()[3]"))
    to(0.7)
    assert.are.equal(at([[_G.row_of(_G.s, "b")]]), at("_G.top(_G.s)"))
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.same(at("_G.before"), at("_G.views()"))
  end)

  it("puts every pane back when another buffer takes the timeline's window", function()
    for _, command in ipairs({ "enew", "edit notes.txt" }) do
      record()
      to(0.2)
      assert.are_not.equal(at("_G.before[1].topline"), at("_G.top(_G.s)"))
      c.lua([[vim.cmd(...)]], command)
      c.flush()
      for i, buf in ipairs({ "_G.s", "_G.kids[1]" }) do
        assert.are.equal(at("_G.before[" .. i .. "].lnum"), at("vim.api.nvim_win_get_cursor(_G.pane(" .. buf .. "))[1]"), command)
        assert.are.equal(at("_G.before[" .. i .. "].topline"), at("_G.top(" .. buf .. ")"), command)
      end
      if command == "enew" then c.stop() end
    end
  end)

  it("puts every cursor back when the timeline closes while you look back", function()
    for _, code in ipairs({ [[vim.cmd("quit")]], [[require("straps_eyecandy").setup({ tree = false })]] }) do
      record()
      to(0.2)
      c.lua("_G.w = { _G.pane(_G.s), _G.pane(_G.kids[1]) } _G.scrubbed = vim.api.nvim_win_get_cursor(_G.w[1])[1] " .. code)
      c.flush()
      assert.are_not.equal(at("_G.before[1].lnum"), at("_G.scrubbed"))
      for i = 1, 2 do
        local win = "_G.w[" .. i .. "]"
        assert.are.equal(at("_G.before[" .. i .. "].lnum"), at("vim.api.nvim_win_is_valid(" .. win .. ") and vim.api.nvim_win_get_cursor(" .. win .. ")[1]"), code)
      end
      if code:find("quit", 1, true) then c.stop() end
    end
  end)

  it("scrolls nothing on a redraw or on a move to another row in the same column", function()
    record()
    to(0.2)
    c.lua([[vim.api.nvim_win_call(_G.pane(_G.s), function() vim.cmd("normal! gg") end)]])
    c.input("j")
    c.input("k")
    c.lua([[vim.b[_G.tree().timeline_buf].straps_eyecandy_drawn = "" require("straps_eyecandy.tree").draw(_G.tree())]])
    c.flush()
    assert.are.equal(1, at("_G.top(_G.s)"))
  end)

  it("keeps the cursor in its cell when the bars before it change", function()
    record()
    to(0.7)
    local offset = at([[require("straps_eyecandy.scrub").offset(_G.tree().timeline_win)]])
    c.lua([[local timeline = require("straps_eyecandy.timeline")
      local cells = timeline.cells
      timeline.cells = function(...) local out = cells(...) for i = 1, 20 do out[i] = { " " } end return out end
      require("straps_eyecandy.tree").draw(_G.tree())]])
    assert.are.equal(offset, at([[require("straps_eyecandy.scrub").offset(_G.tree().timeline_win)]]))
  end)

  it("stays in the message you are writing when text arrives while you look back", function()
    record()
    to(0.2)
    c.lua([[local state = require("straps.state") for _ = 1, 6 do state.append(_G.s, "assistant", nil, "more\ntext") end]])
    c.flush()
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.same({ true, 0 }, at([[(function()
      local buf, lnum = _G.s, vim.api.nvim_win_get_cursor(_G.pane(_G.s))[1]
      return { lnum > require("straps.state").transcript_end(buf), vim.api.nvim_buf_line_count(buf) - lnum }
    end)()]]))
  end)

  it("keeps the lines you were reading when text arrives while you look back", function()
    record()
    local lnum = c.lua([[return vim.api.nvim_buf_line_count(_G.s) - 40]])
    c.lua([[local lnum = ... vim.api.nvim_win_call(_G.pane(_G.s), function() vim.fn.winrestview({ lnum = lnum, topline = lnum - 5, col = 0 }) end)]], lnum)
    to(0.2)
    c.lua([[require("straps.state").append(_G.s, "assistant", nil, "more\ntext")]])
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.same({ lnum, lnum - 5 }, at("{ _G.views()[1].lnum, _G.views()[1].topline }"))
  end)

  it("goes to the message after a compaction moved the chat to another file", function()
    record()
    to(0.2)
    c.lua([[vim.cmd("noautocmd call nvim_buf_set_name(" .. _G.s .. ", '" .. vim.fn.tempname() .. ".straps')")
      vim.api.nvim_buf_set_lines(_G.s, 1, vim.api.nvim_buf_line_count(_G.s) - 60, false, {})
      vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.is_true(at([[vim.api.nvim_win_get_cursor(_G.pane(_G.s))[1] == vim.api.nvim_buf_line_count(_G.s)]]))
  end)

  it("leaves the window where the timeline put it when a compaction moved the chat you were reading", function()
    record()
    c.lua([[vim.api.nvim_win_call(_G.pane(_G.s), function() vim.fn.winrestview({ lnum = 60, topline = 50, col = 0 }) end)]])
    c.flush()
    to(0.7)
    local function lnum() return c.lua([[return vim.api.nvim_win_get_cursor(_G.pane(_G.s))[1] ]]) end
    local scrubbed = lnum()
    assert.are_not.equal(60, scrubbed)
    c.lua([[vim.cmd("noautocmd call nvim_buf_set_name(" .. _G.s .. ", '" .. vim.fn.tempname() .. ".straps')")
      vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.equal(scrubbed, lnum())
  end)

  it("leaves a pane alone when it shows another buffer by then", function()
    record()
    to(0.2)
    local win = c.lua([[local win = _G.pane(_G.kids[1])
      local other = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(other, 0, -1, false, vim.fn["repeat"]({ "x" }, 2000))
      vim.api.nvim_win_set_buf(win, other)
      return win]])
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.equal(1, c.lua([[return vim.fn.line("w0", ...)]], win))
  end)

  it("restores the chat that took a pane while you look back", function()
    record()
    to(0.2)
    c.lua([[_G.w = _G.pane(_G.kids[1])
      for _, slot in ipairs(_G.tree().slots) do if slot.win == _G.w then slot.buf = _G.s end end
      vim.api.nvim_win_set_buf(_G.w, _G.s)]])
    c.flush()
    local lnum = c.lua([[return vim.api.nvim_buf_line_count(_G.s) - 40]])
    c.lua([[local lnum = ... vim.api.nvim_win_call(_G.w, function() vim.fn.winrestview({ lnum = lnum, topline = lnum - 10, col = 0 }) end)]], lnum)
    local function view() return c.lua([[return vim.api.nvim_win_call(_G.w, vim.fn.winsaveview)]]) end
    c.flush()
    local before = view()
    assert.are.equal(lnum, before.lnum)
    to(0.7)
    assert.are_not.equal(lnum, view().lnum)
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.same(before, view())
  end)

  it("keeps the since you left divider", function()
    record()
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.s))]])
    c.flush()
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    c.lua([[require("straps.state").append(_G.s, "assistant", nil, "news")]])
    c.settle(150)
    local function dividers()
      return at([[#vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_get_namespaces()["straps.since_you_left"], 0, -1, {})]])
    end
    local shown = dividers()
    assert(shown > 0, tostring(shown))
    c.lua([[vim.api.nvim_set_current_win(_G.tree().timeline_win)]])
    c.flush()
    to(0.2)
    c.lua([[vim.api.nvim_set_current_win(_G.pane(_G.kids[2]))]])
    c.flush()
    assert.are.equal(shown, dividers())
  end)

  it("Enter still jumps and leaves the other panes as they were", function()
    record()
    to(0.7)
    c.input("<CR>")
    c.flush()
    assert.are.equal(at([[_G.row_of(_G.s, "b")]]), at("vim.api.nvim_win_get_cursor(0)[1]"))
    assert.are.same(at("_G.before[2]"), at("_G.views()[2]"))
  end)
end)

describe("the rope in the tree tab", function()
  after_each(function() c.stop() end)

  local function ready(opts, children)
    start({ 140, 40 }, children or 2, opts)
    c.lua([[
      require("straps.state").append(_G.s, "assistant", nil, "I will ask for help.")
      _G.busy = {}
      local loop = require("straps.loop")
      local running = loop.running
      loop.running = function(buf) return _G.busy[buf] or running(buf) end
      _G.fire = function(buf, on)
        _G.busy[buf] = on or nil
        vim.api.nvim_exec_autocmds("User", { pattern = on and "StrapsRunStart" or "StrapsRunEnd", data = { bufnr = buf, reason = "ok" } })
      end
      local rope = require("straps_eyecandy.rope")
      local throw = rope.throw
      _G.throws = {}
      rope.throw = function(from, to, group, hauling, allowed) table.insert(_G.throws, { from = from, to = to, hauling = hauling }) return throw(from, to, group, hauling, allowed) end
      _G.ropes = function() return require("straps_eyecandy.overlay").count("rope") end
    ]])
    open()
    c.flush()
  end
  local function throws() return c.lua([[return _G.throws]]) end
  local function ropes() return c.lua([[return _G.ropes()]]) end

  it("flies when a subagent starts and is hauled back when it ends, once each, and keeps the focus", function()
    ready()
    assert.are.same({}, throws())
    local win = c.lua([[return vim.api.nvim_get_current_win()]])
    c.lua([[_G.fire(_G.kids[1], true)]])
    c.settle(200)
    assert.are.equal(1, #throws())
    assert.is_false(throws()[1].hauling)
    assert.are.equal(1, ropes())
    assert.are.equal(win, c.lua([[return vim.api.nvim_get_current_win()]]))
    c.settle(1500)
    assert.are.equal(0, ropes())
    c.lua([[_G.fire(_G.kids[1], false)]])
    c.settle(200)
    assert.are.equal(2, #throws())
    assert.is_true(throws()[2].hauling)
    c.settle(1500)
    assert.are.equal(0, ropes())
    assert.are.equal(2, #throws())
  end)

  it("ends at the subagent's pane and starts at its own parent", function()
    ready()
    c.lua([[vim.b[_G.kids[2] ].straps_parent = _G.kids[1]
      require("straps.state").append(_G.kids[1], "assistant", nil, "I need help too.")
      _G.fire(_G.kids[2], true)]])
    c.settle(200)
    local out = c.lua([[local function box(buf)
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_buf(win) == buf then local info = vim.fn.getwininfo(win)[1]
            return { info.winrow, info.winrow + info.height + info.winbar, info.wincol, info.wincol + info.width } end
        end
      end
      local function inside(at, area) return at.row >= area[1] and at.row < area[2] and at.col >= area[3] and at.col < area[4] end
      return { inside(_G.throws[1].from, box(_G.kids[1])), inside(_G.throws[1].to, box(_G.kids[2])) }]])
    assert.are.same({ true, true }, out)
  end)

  it("draws nothing without a header or a pane on screen, during a request, or with the option off", function()
    ready()
    c.lua([[local state = require("straps.state") state.replace_transcript(_G.s, { "%%[straps:user]%%", "x" }) _G.fire(_G.kids[1], true)]])
    c.settle(200)
    assert.are.equal(0, #throws())
    c.stop()
    ready()
    c.lua([[require("straps_eyecandy.session").needs_you = function(buf) return buf == _G.kids[2] end _G.fire(_G.kids[1], true)]])
    c.settle(200)
    assert.are.equal(0, #throws())
    for _, off in ipairs({ "rope", "animate" }) do
      c.stop()
      ready({ [off] = false })
      c.lua([[_G.fire(_G.kids[1], true)]])
      c.settle(200)
      assert.are.equal(0, #throws())
    end
    c.stop()
    ready()
    c.lua([[vim.cmd("tabnew") _G.fire(_G.kids[1], true)]])
    c.settle(200)
    c.lua([[vim.cmd("tabclose")]])
    c.settle(300)
    assert.are.equal(0, #throws())
  end)

  it("is hauled back along the way it flew", function()
    ready()
    local out = c.lua([[local overlay, rope = require("straps_eyecandy.overlay"), require("straps_eyecandy.rope")
      local clock = 0
      overlay.now = function() return clock end
      local function lines(hauling, at)
        clock = 0
        local one = rope.throw({ row = 20, col = 10 }, { row = 6, col = 90 }, "Normal", hauling, function() return true end)
        clock = at
        one.draw(one, at)
        local text = vim.api.nvim_buf_get_lines(one.buf, 0, -1, false)
        overlay.close(one)
        return text
      end
      return { vim.deep_equal(lines(false, 300), lines(true, 1200)), vim.deep_equal(lines(false, 1200), lines(true, 1200)) }]])
    assert.is_true(out[1])
    assert.is_false(out[2])
  end)

  it("ends when you open another tab", function()
    ready()
    c.lua([[_G.fire(_G.kids[1], true)]])
    c.settle(200)
    assert.are.equal(1, c.lua([[return _G.ropes()]]))
    c.lua([[vim.cmd("tabnew")]])
    c.settle(150)
    assert.are.equal(0, c.lua([[return _G.ropes()]]))
  end)

  it("stays below the tabline and on the screen", function()
    ready()
    c.lua([[_G.fire(_G.kids[1], true)]])
    c.settle(300)
    local out = c.lua([[local cells = require("straps_eyecandy.rope").cells
      local shown = {}
      for t = 0, 1500, 50 do
        for row, line in pairs(cells({ row = 8, col = 0 }, { row = 1, col = 70 }, t, "Normal", 71, 9)) do shown[row] = next(line) and true end
      end
      local top
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if require("straps_eyecandy.overlay").is(win) then top = vim.api.nvim_win_get_position(win)[1] end
      end
      return { top = top, rows = vim.tbl_count(shown) }]])
    assert(out.top >= 1, tostring(out.top))
    assert.are.equal(9, out.rows)
  end)

  it("drops the rope in flight when a request arrives or animate goes off", function()
    for _, change in ipairs({ [[require("straps_eyecandy.session").needs_you = function(buf) return buf == _G.kids[2] end]],
      [[require("straps_eyecandy.config").apply({ home = false, animate = false })]] }) do
      ready()
      c.lua([[_G.fire(_G.kids[1], true)]])
      c.settle(200)
      assert.are.equal(1, ropes())
      c.lua(change)
      c.settle(120)
      assert.are.equal(0, ropes())
      if change:find("needs_you", 1, true) then c.stop() end
    end
  end)

  it("draws only the last rope of a subagent that starts and ends quickly", function()
    ready()
    c.lua([[_G.fire(_G.kids[1], true) _G.fire(_G.kids[1], false)]])
    c.settle(200)
    assert.are.equal(1, #throws())
    assert.is_true(throws()[1].hauling)
    c.settle(1500)
    c.lua([[_G.fire(_G.kids[1], true)]])
    c.settle(200)
    c.lua([[_G.most = 0
      local throw = require("straps_eyecandy.rope").throw
      require("straps_eyecandy.rope").throw = function(...) local rope = throw(...) _G.most = math.max(_G.most, _G.ropes()) return rope end
      _G.fire(_G.kids[1], false)]])
    c.settle(200)
    assert.are.equal(3, #throws())
    assert.are.equal(1, c.lua([[return _G.most]]))
  end)

  it("ends when its pane closes, moves or shows another buffer, when the parent moves and when the screen is resized", function()
    for i, change in ipairs({ [[vim.api.nvim_win_close(_G.w, true)]], [[vim.cmd("topleft 5new")]], "", [[vim.api.nvim_win_set_height(_G.above, 4)]],
      [[vim.cmd("noautocmd call nvim_win_set_buf(" .. _G.w .. ", " .. vim.api.nvim_create_buf(false, true) .. ")")]],
      [[vim.cmd("noautocmd call nvim_win_set_buf(" .. _G.main .. ", " .. vim.api.nvim_create_buf(false, true) .. ")")]] }) do
      ready()
      c.lua([[_G.fire(_G.kids[2], true)
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_buf(win) == _G.kids[2] then _G.w = win end
          if vim.api.nvim_win_get_buf(win) == _G.kids[1] then _G.above = win end
          if vim.api.nvim_win_get_buf(win) == _G.s then _G.main = win end
        end]])
      c.settle(200)
      assert.are.equal(1, ropes())
      if i == 3 then vim.rpcrequest(c.job, "nvim_ui_try_resize", 150, 40) else c.lua(change) end
      c.settle(120)
      assert.are.equal(0, ropes(), "change " .. i)
      if i < 6 then c.stop() end
    end
  end)

  it("draws at most three at once", function()
    ready(nil, 4)
    c.lua([[local rope = require("straps_eyecandy.rope")
      for i = 1, 5 do rope.throw({ row = 10, col = 5 }, { row = 5 + i, col = 80 }, "Normal", false, function() return true end) end]])
    assert.are.equal(3, ropes())
  end)

  it("keeps a pane height you set while it flies", function()
    ready()
    c.lua([[_G.fire(_G.kids[1], true)]])
    c.settle(700)
    local height = c.lua([[for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.api.nvim_win_get_buf(win) == _G.kids[1] then _G.w = win end
      end
      vim.api.nvim_win_set_height(_G.w, vim.api.nvim_win_get_height(_G.w) - 4)
      assert(_G.ropes() == 1)
      return vim.api.nvim_win_get_height(_G.w)]])
    c.settle(1300)
    assert.are.equal(0, ropes())
    assert.are.equal(height, c.lua([[return vim.api.nvim_win_get_height(_G.w)]]))
  end)
end)

describe("tree tab setup", function()
  after_each(function() c.stop() end)

  it("health reports the tabline and the timeline feed, and warns when the feed is redefined", function()
    start({ 100, 30 }, 0)
    c.lua([[vim.cmd("checkhealth straps_eyecandy") vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)]])
    local text = c.lua([[return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")]])
    assert(text:find("the tabline is active", 1, true) and text:find("the tree tab's timeline receives run progress", 1, true), text)
    c.lua([[vim.cmd("bwipeout!") require("straps.registry").define({ name = "hook.on_progress", kind = "hook", source =
      "return function() end" }, { scope = "global" })
      vim.cmd("checkhealth straps_eyecandy")
      vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)]])
    text = c.lua([[return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")]])
    assert(text:find("the tree tab's timeline records only what your hook forwards", 1, true), text)
    c.lua([[vim.cmd("bwipeout!") require("straps.registry").remove("hook.on_progress", { scope = "global" })
      vim.cmd("checkhealth straps_eyecandy")
      vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)]])
    text = c.lua([[return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")]])
    assert(text:find("hook.on_progress is removed", 1, true), text)
    c.lua([[vim.cmd("bwipeout!") require("straps.ui").progress_info = nil vim.cmd("checkhealth straps_eyecandy") vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)]])
    text = c.lua([[return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")]])
    assert(text:find("no ui.progress_info", 1, true), text)
  end)

  it("health shows why a tree tab failed to lay out", function()
    start({ 140, 40 }, 1)
    open()
    local text = c.lua([[
      vim.notify = function() end
      local timeline = require("straps_eyecandy.timeline")
      local draw = timeline.draw
      timeline.draw = function() error("layout boom") end
      require("straps_eyecandy.tree").pass(_G.tree())
      timeline.draw = draw
      vim.cmd("checkhealth straps_eyecandy")
      vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)
      return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    ]])
    assert(text:find("failed to lay out", 1, true) and text:find("layout boom", 1, true), text)
  end)

  it("health reports a custom tabline, a hidden tabline and a redefined agents renderer", function()
    start({ 100, 30 }, 0)
    local function health(setup)
      return c.lua(setup .. [[
        vim.cmd("checkhealth straps_eyecandy")
        vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)
        local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
        vim.cmd("bwipeout!")
        return text
      ]])
    end
    local text = health([[vim.o.showtabline = 0]])
    assert(text:find("showtabline is 0", 1, true), text)
    text = health([[vim.o.showtabline = 2 vim.o.tabline = "custom"]])
    assert(text:find("you have a custom tabline", 1, true), text)
    text = health([[require("straps.registry").define({ name = "fn.agents_render", kind = "fn", source = "return function() return {} end" }, { scope = "global" })]])
    assert(text:find("fn.agents_render is redefined", 1, true), text)
  end)

  it("says the tree tab is off when :StrapsTree runs with tree = false", function()
    start({ 100, 30 }, 0)
    local said = c.lua([[
      require("straps_eyecandy").setup({ home = false, tree = false })
      local said
      vim.notify = function(text) said = text end
      vim.cmd("StrapsTree")
      return said
    ]])
    assert.truthy(said and said:find("the tree tab is off; set tree = true in setup()", 1, true), tostring(said))
  end)

  it("says to open a saved chat first when D is on a saved row", function()
    start({ 100, 30 }, 0)
    local said = c.lua([[
      vim.cmd("StrapsAgents")
      require("straps.agents").line = function() return { kind = "saved" } end
      _G.said = nil
      vim.notify = function(text) _G.said = text end
      vim.api.nvim_feedkeys("D", "x", false)
      return _G.said
    ]])
    assert.truthy(said and said:find("open the chat first", 1, true), tostring(said))
  end)

  it("rejects a tree option that is not a boolean", function()
    c = H.child(false)
    local err = c.lua([[return select(2, pcall(require("straps_eyecandy.config").apply, { tree = 1 }))]])
    assert.truthy(err:find("tree must be true or false", 1, true), err)
  end)

  it("tells you to run setup when :StrapsTree runs first", function()
    c = H.child(false)
    c.lua([[vim.cmd.runtime("plugin/straps_eyecandy.lua") vim.cmd("StrapsTree")]])
    assert.truthy(c.lua([[return vim.fn.execute("messages")]]):find("setup() first", 1, true))
  end)
end)

describe("agent views in a tree tab", function()
  if not H.layout_root then
    pending("needs STRAPS_LAYOUT_ROOT")
    return
  end

  after_each(function() c.stop() end)

  local function load_layout()
    c.lua([[
      vim.opt.rtp:append(...)
      vim.cmd.runtime("plugin/straps_layout.lua")
      _G.layout_plugin = require("straps_layout")
      _G.call = function(tool, input, session)
        local ok, out = pcall(require("straps.registry").call, "tool." .. tool, input, { bufnr = session or _G.s })
        return tostring(out)
      end
      require("straps.delegation").resolve_route = function() return { provider = "stub", transport = { curl = true } } end
      _G.spawn = function(session)
        _G.hold = true
        local before = {}
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do before[buf] = true end
        _G.said = _G.call("spawn", { task = "look", show = true }, session)
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if not before[buf] and vim.b[buf].straps_task then return buf end
        end
        error(_G.said)
      end
      _G.entries = function() return #_G.layout_plugin.list() end
      _G.state = function()
        local d = _G.layout()
        d.focus, d.mode, d.tabs = vim.api.nvim_get_current_win(), vim.api.nvim_get_mode().mode, #vim.api.nvim_list_tabpages()
        d.lines = vim.api.nvim_buf_get_lines(_G.tree().timeline_buf, 0, -1, false)
        return d
      end
    ]], H.layout_root)
  end

  local function start_with_layout(size, count)
    start(size, count)
    load_layout()
  end

  local function state()
    c.flush()
    return c.lua([[return _G.state()]])
  end

  it("changes no window, focus or mode, and counts each view on its agent's row", function()
    start_with_layout({ 140, 40 }, 2)
    open()
    c.input("i")
    local before = state()
    assert.are.equal("i", before.mode)
    local out = c.lua([[
      local path = vim.fn.tempname() .. ".txt"
      vim.fn.writefile({ "one", "two" }, path)
      local term = vim.api.nvim_create_buf(false, false)
      vim.api.nvim_buf_call(term, function() vim.fn.jobstart({ "true" }, { term = true }) end)
      vim.b[term].straps_terminal = { session = _G.kids[1], command = "true" }
      return { _G.call("show_terminal", { buffer = term }, _G.kids[1]), _G.call("show_user", { path = path }),
        _G.call("show_buffer", { content = "x" }, _G.kids[1]),
        _G.call("show_diff", { left = "a", right = "b" }, _G.kids[1]) }
    ]])
    for _, text in ipairs(out) do assert.truthy(text:find("not on screen", 1, true), text) end
    local after = state()
    for _, key in ipairs({ "wins", "root", "root_width", "timeline", "focus", "mode", "tabs" }) do
      assert.are.equal(before[key], after[key], key)
    end
    assert.are.same(heights(before), heights(after))
    assert.truthy(after.winbar:find("+4 to see", 1, true), after.winbar)
    assert.truthy(after.lines[2]:find("+1 ", 1, true), after.lines[2])
    assert.truthy(table.concat(after.lines, "\n", 3):find("+3 ", 1, true), vim.inspect(after.lines))
  end)

  it("opens the row's oldest unseen view with v, and any session's from the first line", function()
    start_with_layout({ 140, 40 }, 1)
    open()
    c.lua([[
      _G.call("show_buffer", { content = "root view" })
      _G.call("show_buffer", { content = "child old" }, _G.kids[1])
      _G.call("show_buffer", { content = "child new" }, _G.kids[1])
      _G.home = vim.api.nvim_get_current_tabpage()
      _G.press = function(row)
        vim.api.nvim_set_current_tabpage(_G.home)
        vim.api.nvim_set_current_win(_G.tree().timeline_win)
        vim.api.nvim_win_set_cursor(0, { row, 0 })
        vim.api.nvim_feedkeys("v", "x", false)
        return vim.api.nvim_get_current_line()
      end
    ]])
    c.flush()
    assert.are.equal("child old", c.lua([[return _G.press(3)]]))
    assert.are.equal("root view", c.lua([[return _G.press(1)]]))
    assert.are.equal("child new", c.lua([[return _G.press(3)]]))
    assert.are.equal(2, c.lua([[
      return #vim.tbl_filter(function(tab) return vim.t[tab].straps_views or vim.t[tab].straps_no_views end, vim.api.nvim_list_tabpages())
    ]]))
    c.lua([[vim.api.nvim_set_current_tabpage(_G.home)]])
    assert.falsy(state().winbar:find("to see", 1, true))
  end)

  it("skips a view that can no longer open", function()
    start_with_layout({ 140, 40 }, 0)
    open()
    local result = c.lua([[
      local path = vim.fn.tempname() .. ".txt"
      vim.fn.writefile({ "gone" }, path)
      _G.call("show_user", { path = path })
      _G.call("show_buffer", { content = "next view" })
      vim.api.nvim_buf_delete(vim.fn.bufnr(path), { force = true })
      vim.fn.delete(path)
      local home, said = vim.api.nvim_get_current_tabpage(), {}
      vim.notify = function(text) said[#said + 1] = text end
      local function press()
        vim.api.nvim_set_current_tabpage(home)
        vim.api.nvim_set_current_win(_G.tree().timeline_win)
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        vim.api.nvim_feedkeys("v", "x", false)
        return vim.api.nvim_get_current_line()
      end
      local line = press()
      said = {}
      press()
      return { line = line, said = table.concat(said, "\n") }
    ]])
    assert.are.equal("next view", result.line)
    assert.truthy(result.said:find("no such file", 1, true), result.said)
    assert.falsy(result.said:find("no unseen view", 1, true), result.said)
  end)

  it("warns once when the views tab cannot show another view", function()
    start_with_layout({ 140, 40 }, 0)
    open()
    local said = c.lua([[
      for i = 1, 4 do _G.call("show_buffer", { content = "v" .. i }) end
      local home = vim.api.nvim_get_current_tabpage()
      _G.layout_plugin.open(_G.layout_plugin.list()[1].id)
      vim.wo.winfixbuf = true
      vim.api.nvim_set_current_tabpage(home)
      local said = {}
      vim.notify = function(text) said[#said + 1] = text end
      vim.api.nvim_set_current_win(_G.tree().timeline_win)
      vim.api.nvim_win_set_cursor(0, { 2, 0 })
      vim.api.nvim_feedkeys("v", "x", false)
      return said
    ]])
    assert.are.equal(1, #said)
  end)

  it("gives a spawned child its pane when straps-layout loads after the tree opens", function()
    start({ 140, 40 }, 0)
    open()
    load_layout()
    local child = c.lua([[return _G.spawn()]])
    assert.are.equal(child, state().panes[1].buf)
    assert.are.equal(0, c.lua([[return _G.entries()]]))
  end)

  it("gives a spawned child its pane when straps-layout loads before eyecandy's setup", function()
    start({ 140, 40 }, 0)
    load_layout()
    c.lua([[_G.layout_plugin.register_pane_lookup(nil) require("straps_eyecandy.tree").setup()]])
    open()
    local child = c.lua([[return _G.spawn()]])
    assert.are.equal(child, state().panes[1].buf)
    assert.are.equal(0, c.lua([[return _G.entries()]]))
  end)

  it("keeps the whole count and the row width at any size", function()
    start({ 140, 40 }, 1)
    local rows = c.lua([[
      local timeline = require("straps_eyecandy.timeline")
      local original, buf, out = timeline.state, vim.api.nvim_create_buf(false, true), {}
      timeline.state = function() return "waiting on you 3m12s" end
      for _, width in ipairs({ 50, 80, 140 }) do
        for _, count in ipairs({ 0, 12 }) do
          local view = timeline.draw(buf, { { buf = _G.s, depth = 0 } }, width, nil, { [_G.s] = count })
          local row = vim.api.nvim_buf_get_lines(buf, 1, 2, false)[1]
          out[#out + 1] = { width = vim.fn.strdisplaywidth(row), bars = view.bars, label = view.label, text = row }
        end
      end
      timeline.state = original
      return out
    ]])
    assert.are.equal(6, #rows)
    for i = 1, #rows, 2 do
      local plain, counted = rows[i], rows[i + 1]
      assert.are.same({ plain.width, plain.bars, plain.label }, { counted.width, counted.bars, counted.label })
      assert.truthy(counted.text:find("+12 wai", 1, true), counted.text)
      assert.falsy(plain.text:find("+", 1, true), plain.text)
    end
  end)

  it("counts views from other sessions as elsewhere", function()
    start_with_layout({ 140, 40 }, 1)
    open()
    c.lua([[_G.call("show_buffer", { content = "x" }, require("straps.state").new_session())]])
    local after = state()
    assert.truthy(after.winbar:find("+1 elsewhere", 1, true), after.winbar)
    assert.falsy(after.winbar:find("to see", 1, true))
  end)

  it("gives a spawned child its pane and no other window or entry", function()
    start_with_layout({ 140, 40 }, 0)
    open()
    c.input("i")
    local before = state()
    local child = c.lua([[return _G.spawn()]])
    local after = state()
    assert.are.equal("i", before.mode)
    assert.are.equal("i", after.mode)
    assert.are.equal(before.focus, after.focus)
    assert.falsy(c.lua([[return _G.said]]):find("not on screen", 1, true))
    assert.are.equal(1, #after.panes)
    assert.are.equal(child, after.panes[1].buf)
    assert.are.equal(3, after.wins)
    assert.are.equal(0, c.lua([[return _G.entries()]]))
  end)

  it("stores a child without a pane, and marks it seen in the pane it gets later", function()
    start_with_layout({ 140, 40 }, 0)
    open()
    local child = c.lua([[vim.cmd("botright 3split") vim.cmd("wincmd p") return _G.spawn()]])
    c.flush()
    assert.truthy(c.lua([[return _G.said]]):find("not on screen", 1, true))
    assert.are.equal(1, c.lua([[return _G.entries()]]))
    c.lua([[vim.cmd("wincmd b") vim.cmd("close")]])
    local after = state()
    assert.are.equal(child, after.panes[1].buf)
    assert.is_false(c.lua([[return _G.layout_plugin.list()[1].seen]]))
    c.lua([[vim.api.nvim_set_current_win(...)]], after.panes[1].win)
    assert.is_true(c.lua([[return _G.layout_plugin.list()[1].seen]]))
  end)

  it("stores another root's child", function()
    start_with_layout({ 140, 40 }, 0)
    local before = open()
    c.lua([[_G.spawn(require("straps.state").new_session())]])
    local after = state()
    assert.are.equal(before.wins, after.wins)
    assert.are.equal(1, c.lua([[return _G.entries()]]))
  end)

  it("opens a spawned child in the ordinary tab while the root's tree tab is in the background", function()
    start_with_layout({ 200, 40 }, 0)
    open()
    local found = c.lua([[
      vim.cmd("tabfirst")
      assert(not vim.t.straps_no_views)
      local child = _G.spawn()
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.api.nvim_win_get_buf(win) == child then return true end
      end
      return false
    ]])
    assert.is_true(found)
    assert.are.equal(1, c.lua([[return _G.entries()]]))
  end)

  it("lets a tab show views again when the tree stops managing it", function()
    start_with_layout({ 200, 40 }, 0)
    open()
    assert.is_true(c.lua([[return vim.t.straps_no_views]]))
    c.lua([[vim.api.nvim_buf_delete(_G.s, { force = true })]])
    c.settle(100)
    assert.is_nil(c.lua([[return vim.t.straps_no_views]]))
  end)
end)
