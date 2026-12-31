local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function start(opts, size)
  c = H.child(vim.tbl_extend("force", { home = false }, opts or {}), size or { 100, 30 })
  c.session()
  c.lua([[
    vim.o.termguicolors = true
    local state = require("straps.state")
    state.append(_G.s, "assistant", nil, ("old words here\n"):rep(60))
    vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(_G.s), 0 })
    _G.clock = 0
    require("straps_eyecandy.overlay").now = function() return _G.clock end
    _G.count = function() return require("straps_eyecandy.overlay").count("hole") end
    _G.original = function(buf)
      state.replace_transcript(buf, { "%%[straps:user]%%", "SUMMARY" })
      vim.b[buf].straps_context_compaction = { status = "applied", earliest_line = _G.first or 1 }
      return "path", nil, "third"
    end
  ]])
  c.settle(200)
end

local function rewrap(module, name)
  c.lua([[
    local module, name = ...
    package.loaded["straps_eyecandy.hole"] = nil
    local target = require("straps." .. module)
    target[name] = function(...) return _G.original(...) end
    if require("straps_eyecandy.config").values.compaction then require("straps_eyecandy.hole").setup() end
    _G.run = function() return target[name](_G.s, "x") end
  ]], module, name)
end

local function count() return c.lua([[return _G.count()]]) end

describe("compaction black hole", function()
  after_each(function() c.stop() end)

  for module, name in pairs({ rollover_store = "commit", context_management = "apply" }) do
    it("plays after " .. name .. " with the old text, passes every value on and leaves the new transcript alone", function()
      start()
      rewrap(module, name)
      local out = c.lua([[local kept = vim.F.pack_len(_G.run())
        return { n = kept.n, third = kept[3], shown = _G.count() }]])
      assert.are.same({ n = 3, third = "third", shown = 1 }, out)
      assert(c.see("old words here"))
      c.lua([[_G.clock = 800]])
      assert(c.see("▀"))
      c.lua([[_G.clock = 2200]])
      assert(c.see("lines packed away"))
      c.lua([[_G.clock = 2600]])
      c.settle(150)
      assert.are.equal(0, count())
      c.input("gg")
      assert(c.see("SUMMARY"))
      assert.is_nil(c.find("old words"))
      assert.are.equal("SUMMARY", c.lua([[return vim.api.nvim_buf_get_lines(_G.s, 1, 2, false)[1] ]]))
    end)
  end

  it("does not play when the commit fails, the apply is refused, or the option or animate is off", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[_G.original = function() return nil, "no" end]])
    assert.are.same({ "no", 0 }, c.lua([[local _, why = _G.run() return { why, _G.count() }]]))
    rewrap("context_management", "apply")
    c.lua([[_G.original = function(buf) vim.b[buf].straps_context_compaction = { status = "refused" } return "req" end _G.run()]])
    assert.are.equal(0, count())
    for _, off in ipairs({ "compaction", "animate" }) do
      c.stop()
      start({ [off] = false })
      rewrap("rollover_store", "commit")
      c.lua([[_G.run()]])
      assert.are.equal(0, count())
    end
  end)

  it("ends above the message you are writing", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[_G.original = function() return "path" end _G.run()]])
    local out = c.lua([[local draft = vim.fn.screenpos(0, require("straps.state").draft_row(_G.s) + 1, 1).row
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.w[win].straps_eyecandy_overlay then return { draft, vim.api.nvim_win_get_position(win)[1] + vim.api.nvim_win_get_height(win) } end
      end]])
    assert(out[1] > 0 and out[2] < out[1], vim.inspect(out))
  end)

  it("does not play over a long message whose start is scrolled off the top", function()
    for _, case in ipairs({ { 4800, false }, { 1600, true } }) do
      start()
      rewrap("rollover_store", "commit")
      c.lua([[local size, smooth = ...
        vim.wo.wrap, vim.wo.smoothscroll = true, smooth
        local last = vim.api.nvim_buf_line_count(_G.s)
        vim.api.nvim_buf_set_lines(_G.s, last - 1, last, false, { ("mine "):rep(size / 5), smooth and "second" or nil })
        vim.api.nvim_win_set_cursor(0, { last, smooth and 0 or size - 2 })
        if smooth then vim.fn.winrestview({ lnum = last + 1, topline = last, skipcol = 300 }) end]], case[1], case[2])
      c.settle(150)
      local out = c.lua([[local w0, draft = vim.fn.line("w0"), require("straps.state").draft_row(_G.s)
        local row = vim.fn.screenpos(0, w0, 1).row
        _G.original = function() return "path" end
        _G.run()
        return { w0 > draft, row, _G.count() }]])
      assert.are.same({ true, 0, 0 }, out, vim.inspect(case))
      if not case[2] then c.stop() end
    end
  end)

  it("covers the rows of the text that went, and no other row, with wraps, folds, splits, virtual lines and scrolling", function()
    start()
    rewrap("context_management", "apply")
    local out = c.lua([[
      math.randomseed(6)
      local state, overlay, rnd = require("straps.state"), require("straps_eyecandy.overlay"), math.random
      local ns = vim.api.nvim_create_namespace("test_virtual_lines")
      _G.original = function(buf) vim.b[buf].straps_context_compaction = { status = "applied", earliest_line = _G.first } return "x" end
      local function words(letter) return (letter:rep(4) .. " "):rep(rnd() < 0.3 and rnd(20, 500) or rnd(1, 12)) end
      local function fill(buf, draft)
        vim.bo[buf].modifiable = true
        vim.api.nvim_buf_set_lines(buf, -1, -1, false, { "x" })
        for lnum = 1, vim.api.nvim_buf_line_count(buf) do
          if not vim.fn.getbufoneline(buf, lnum):find("^%%%%%[straps") then
            local letter = lnum > draft and "D" or lnum < _G.first and "K" or "C"
            vim.api.nvim_buf_set_lines(buf, lnum - 1, lnum, false, { words(letter) })
          end
          if rnd() < 0.15 then
            local letter = lnum > draft and "D" or lnum < _G.first and "K" or "V"
            vim.api.nvim_buf_set_extmark(buf, ns, lnum - 1, 0, { virt_lines_above = true, virt_lines = { { { letter:rep(9) } }, { { letter:rep(9) } } } })
          end
        end
      end
      local function arrange(draft, last)
        vim.wo.wrap, vim.wo.smoothscroll, vim.wo.foldmethod = rnd() < 0.8, rnd() < 0.5, "manual"
        vim.cmd("silent! normal! zE")
        if rnd() < 0.4 then
          local from = rnd(1, draft - 1)
          vim.cmd(from .. "," .. rnd(from, draft) .. "fold")
        end
        vim.api.nvim_win_set_cursor(0, { rnd() < 0.4 and last or rnd(last), 0 })
        vim.cmd("normal! " .. ({ "zt", "zb", "zz", "$" })[rnd(4)])
        if rnd() < 0.5 then vim.cmd("normal! " .. rnd(8) .. (rnd() < 0.5 and "\5" or "\25")) end
      end
      local played, wrong = 0, {}
      for i = 1, 150 do
        vim.cmd("silent only")
        overlay.now = function() return 0 end
        vim.api.nvim_buf_clear_namespace(_G.s, ns, 0, -1)
        state.replace_transcript(_G.s, {})
        for _ = 1, rnd(2, 9) do state.append(_G.s, rnd() < 0.5 and "assistant" or "user", nil, "x\nx\nx") end
        local draft = state.draft_row(_G.s)
        _G.first = rnd() < 0.5 and rnd(1, draft) or 1
        fill(_G.s, draft)
        if rnd() < 0.4 then vim.cmd(rnd() < 0.5 and "split" or "vsplit") end
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          vim.api.nvim_win_call(win, function() arrange(draft, vim.api.nvim_buf_line_count(_G.s)) end)
        end
        vim.cmd("redraw")
        local function text(row, box)
          local line = {}
          for col = box.wincol, box.wincol + box.width - 1 do line[#line + 1] = vim.fn.screenstring(row, col) end
          return table.concat(line)
        end
        local places = {}
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          local box = vim.fn.getwininfo(win)[1]
          local rows = {}
          for row = box.winrow, box.winrow + box.winbar + box.height - 1 do rows[row] = text(row, box) end
          places[box.winrow .. ":" .. box.wincol] = { rows = rows, last = box.winrow + box.winbar + box.height - 1, col = box.wincol }
        end
        _G.run()
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if overlay.is(win) then
            played = played + 1
            local corner, height = vim.api.nvim_win_get_position(win), vim.api.nvim_win_get_height(win)
            local from, to = corner[1] + 1, corner[1] + height
            for _, place in pairs(places) do
              if place.col == corner[2] + 1 and place.rows[from] then
                for row, line in pairs(place.rows) do
                  local inside = row >= from and row <= to
                  if inside and (line:find("DDD") or line:find("KKK")) or not inside and line:find("CCC") then
                    wrong[#wrong + 1] = ("screen %d, row %d of %d to %d: %s"):format(i, row, from, to, line:sub(1, 40))
                  end
                end
                if to > place.last then wrong[#wrong + 1] = "below the window in screen " .. i end
              end
            end
          end
        end
        overlay.now = function() return 1e6 end
        vim.wait(1000, function() return overlay.count("hole") == 0 end, 5)
      end
      return { played, vim.list_slice(wrong, 1, 5) }]])
    assert(out[1] > 30, out[1])
    assert.are.same({}, out[2])
  end)

  it("counts the virtual lines above the first line of the window", function()
    start()
    rewrap("context_management", "apply")
    local out = c.lua([[local ns, lnum = vim.api.nvim_create_namespace("test_virtual_lines"), vim.fn.line("w0") + 5
      vim.api.nvim_buf_set_extmark(_G.s, ns, lnum - 1, 0, { virt_lines_above = true, virt_lines = { { { "one" } }, { { "two" } }, { { "three" } } } })
      vim.cmd("normal! " .. lnum - 1 .. "Gzt\5\5")
      vim.cmd("redraw")
      _G.first = lnum + 1
      local fill, expected = vim.fn.winsaveview().topfill, vim.fn.screenpos(0, lnum + 1, 1).row
      _G.run()
      for _, w in ipairs(vim.api.nvim_list_wins()) do
        if require("straps_eyecandy.overlay").is(w) then return { fill, expected, vim.api.nvim_win_get_position(w)[1] + 1 } end
      end]])
    assert.are.equal(2, out[1], vim.inspect(out))
    assert.are.equal(out[2], out[3])
  end)

  it("ends when its window moves, changes size or closes", function()
    for i, change in ipairs({ [[vim.cmd("topleft 5new")]], [[vim.cmd("belowright 5new")]], [[vim.cmd("vsplit") vim.api.nvim_win_close(_G.w, true)]] }) do
      start()
      rewrap("rollover_store", "commit")
      c.lua([[_G.w = vim.api.nvim_get_current_win() _G.original = function() return "path" end _G.run()]])
      assert.are.equal(1, count())
      c.lua(change)
      c.settle(120)
      assert.are.equal(0, count(), "change " .. i)
      if i < 3 then c.stop() end
    end
  end)

  it("ends when the screen is resized", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[_G.original = function() return "path" end _G.run()]])
    assert.are.equal(1, count())
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 50, 15)
    c.settle(120)
    assert.are.equal(0, count())
  end)

  it("leaves no buffer when its window cannot open", function()
    start()
    local out = c.lua([[local before = #vim.api.nvim_list_bufs()
      local ok, err = pcall(require("straps_eyecandy.overlay").play, { row = 1, col = 1, width = 0, height = 1, duration = 100, draw = function() end })
      return { ok, err, #vim.api.nvim_list_bufs() - before }]])
    assert.is_false(out[1])
    assert(out[2]:find("width", 1, true), out[2])
    assert.are.equal(0, out[3])
  end)

  it("passes a core error through unchanged", function()
    start()
    rewrap("context_management", "apply")
    local out = c.lua([[local thrown = { "core" } _G.original = function() error(thrown, 0) end
      local ok, err = pcall(_G.run) return { ok, err == thrown, _G.count() }]])
    assert.are.same({ false, true, 0 }, out)
  end)

  it("stays away while Cinch waits for you, and leaves when a request arrives", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[local session = require("straps_eyecandy.session") _G.asks = true _G.original = function() return "path" end
      session.blocked = function(buf) return _G.asks and buf == (_G.asker or _G.s) end _G.run()]])
    assert.are.equal(0, count())
    c.lua([[_G.asks = false _G.run()]])
    assert.are.equal(1, count())
    c.lua([[_G.asks = true]])
    c.settle(120)
    assert.are.equal(0, count())
    c.lua([[vim.cmd("vnew") _G.asker = vim.api.nvim_get_current_buf() vim.cmd("wincmd p") _G.run()]])
    assert.are.equal(0, count())
  end)

  it("ends when animate or the option goes off, and works again when it is back on", function()
    for _, off in ipairs({ "animate", "compaction" }) do
      start()
      rewrap("rollover_store", "commit")
      c.lua([[_G.original = function() return "path" end _G.run()]])
      assert.are.equal(1, count())
      c.lua([[require("straps_eyecandy").setup({ home = false, [...] = false })]], off)
      c.settle(120)
      assert.are.equal(0, count())
      c.lua([[_G.run()]])
      assert.are.equal(0, count())
      c.lua([[require("straps_eyecandy").setup({ home = false }) _G.run()]])
      assert.are.equal(1, count())
      c.stop()
    end
    start()
  end)

  it("closes its window after a mapping that waits for a key", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[vim.keymap.set("n", "gz", function() vim.fn.getcharstr() return "" end, { expr = true })
      _G.original = function() return "path" end _G.run()]])
    c.input("gz")
    c.settle(150)
    c.input("x")
    c.settle(200)
    local out = c.lua([[local floats = 0
      for _, win in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(win).relative ~= "" then floats = floats + 1 end end
      return { floats, _G.count(), vim.api.nvim_exec2("messages", { output = true }).output }]])
    assert.are.same({ 0, 0, "" }, out)
  end)

  it("does not play when core waited in between, because the screen may have changed", function()
    start()
    rewrap("context_management", "apply")
    c.lua([[_G.original = function(buf)
        coroutine.yield()
        vim.b[buf].straps_context_compaction = { status = "applied", earliest_line = 1 }
        return "req"
      end
      _G.task = coroutine.create(function() _G.value = _G.run() end)
      assert(coroutine.resume(_G.task))]])
    c.lua([[vim.cmd("tabnew")]])
    c.settle(50)
    c.lua([[assert(coroutine.resume(_G.task))]])
    assert.are.same({ "req", 0 }, c.lua([[return { _G.value, _G.count() }]]))
  end)

  it("ends on a key, which still types into the draft", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[_G.original = function() return "path" end _G.run()]])
    c.settle(100)
    assert.are.equal(1, count())
    c.input("Ahello")
    c.settle(100)
    assert.are.equal(0, count())
    assert(c.lua([[return table.concat(vim.api.nvim_buf_get_lines(_G.s, -2, -1, false))]]):find("hello", 1, true))
  end)

  it("takes no focus and no mouse, and plays nothing with no window on the session", function()
    start()
    rewrap("rollover_store", "commit")
    local seen = c.lua([[local win = vim.api.nvim_get_current_win() _G.run()
      for _, w in ipairs(vim.api.nvim_list_wins()) do
        if require("straps_eyecandy.overlay").is(w) then local at = vim.api.nvim_win_get_config(w) return { at.focusable, at.mouse, win == vim.api.nvim_get_current_win() } end
      end]])
    assert.are.same({ false, false, true }, seen)
    c.input("<Esc>")
    c.lua([[vim.cmd("tabnew") _G.run()]])
    assert.are.equal(0, count())
  end)

  it("starts below the lines an apply kept", function()
    start()
    rewrap("context_management", "apply")
    local out = c.lua([[local top = vim.fn.line("w0")
      _G.first = top + 8
      local expected = vim.fn.screenpos(0, _G.first, 1).row
      _G.run()
      for _, w in ipairs(vim.api.nvim_list_wins()) do
        if require("straps_eyecandy.overlay").is(w) then return { expected, vim.api.nvim_win_get_position(w)[1] + 1 } end
      end]])
    assert.are.equal(out[1], out[2])
  end)

  it("leaves a wrapped line that an apply kept alone", function()
    start()
    rewrap("context_management", "apply")
    c.lua([[vim.bo.modifiable = true vim.wo.wrap = true
      local top = vim.fn.line("w0")
      vim.api.nvim_buf_set_lines(_G.s, top + 2, top + 3, false, { ("kept words "):rep(50) })
      vim.fn.winrestview({ lnum = top, topline = top, col = 0 })
      _G.first = top + 4]])
    c.settle(150)
    local out = c.lua([[local rows = vim.fn.screenpos(0, _G.first, 1).row - vim.fn.screenpos(0, _G.first - 1, 1).row
      local expected = vim.fn.screenpos(0, _G.first, 1).row
      _G.run()
      for _, w in ipairs(vim.api.nvim_list_wins()) do
        if require("straps_eyecandy.overlay").is(w) then return { rows, expected, vim.api.nvim_win_get_position(w)[1] + 1 } end
      end
      return { rows, expected }]])
    assert(out[1] > 3, vim.inspect(out))
    assert.are.equal(out[2], out[3])
  end)

  it("does not play when only kept text is on the screen", function()
    start()
    rewrap("context_management", "apply")
    c.lua([[vim.bo.modifiable = true vim.wo.wrap = true
      vim.api.nvim_buf_set_lines(_G.s, 20, 21, false, { ("kept words "):rep(400) })
      vim.fn.winrestview({ lnum = 21, topline = 21, col = 0 })]])
    c.settle(150)
    c.lua([[_G.first = vim.fn.line("w$") + 1 _G.run()]])
    assert.are.equal(0, count())
  end)

  it("needs four rows of old text", function()
    for rows = 3, 4 do
      start()
      rewrap("context_management", "apply")
      c.lua([[local rows = ...
        local draft = vim.fn.screenpos(0, require("straps.state").draft_row(_G.s) + 1, 1).row
        for lnum = vim.fn.line("w0"), vim.fn.line("w$") do
          if vim.fn.screenpos(0, lnum, 1).row == draft - rows then _G.first = lnum end
        end
        assert(_G.first)
        _G.run()]], rows)
      assert.are.equal(rows == 4 and 1 or 0, count(), rows .. " rows")
      if rows == 3 then c.stop() end
    end
  end)

  it("does not play after :StrapsCompact", function()
    start()
    local before = c.lua([[for i = 1, 30 do
        require("straps.state").append(_G.s, "assistant", nil, "next")
        require("straps.state").append(_G.s, "tool_use", { id = "a" .. i, name = "bash" }, "{}")
        require("straps.state").append(_G.s, "tool_result", { id = "a" .. i }, ("a long result\n"):rep(100))
      end
      return vim.api.nvim_buf_line_count(_G.s)]])
    c.lua([[_G.played = 0
      local overlay = require("straps_eyecandy.overlay")
      local play = overlay.play
      overlay.play = function(...) _G.played = _G.played + 1 return play(...) end
      vim.notify = function() end
      vim.cmd("StrapsCompact")]])
    c.settle(600)
    assert(c.lua([[return vim.api.nvim_buf_line_count(0)]]) < before, "nothing was compacted")
    assert.are.equal(0, c.lua([[return _G.played]]))
  end)

  it("says what it packed away", function()
    start()
    assert.are.same({ "1 line packed away", "20 lines packed away", "context compacted" }, c.lua([[local label = require("straps_eyecandy.hole").label
      return { label(1), label(20), label(-3) }]]))
  end)

  it("draws the ring with two colors in a cell and the strap with one step a cell", function()
    start()
    rewrap("rollover_store", "commit")
    c.lua([[_G.run() _G.clock = 800]])
    assert(c.see("▀"))
    local function groups(prefix)
      return c.lua([=[
        local prefix = ...
        local out = { both = 0, upper = 0, lower = 0, names = 0, unlit = 0, between = 0 }
        local seen = {}
        local palettes, hole = require("straps_eyecandy.palette"), require("straps_eyecandy.hole")
        local red, green, blue = require("straps_eyecandy.highlights").channels(vim.api.nvim_get_hl(0, { name = "Normal" }).bg)
        red, green, blue = palettes.unpack(palettes.pack(red, green, blue, hole.RING_STEP), hole.RING_STEP)
        local ground = red * 65536 + green * 256 + blue
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.w[win].straps_eyecandy_overlay then
            local buf = vim.api.nvim_win_get_buf(win)
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
              local name = mark[4].hl_group
              if vim.startswith(name, prefix) then
                seen[name] = true
                local text = vim.api.nvim_buf_get_text(buf, mark[2], mark[3], mark[2], mark[4].end_col, {})[1]
                local hl = vim.api.nvim_get_hl(0, { name = name })
                if hl.fg == ground or hl.bg == ground then out.unlit = out.unlit + 1 end
                if hl.fg and hl.fg % 256 % 17 ~= 0 then out.between = out.between + 1 end
                if vim.api.nvim_get_hl(0, { name = name }).bg then out.both = out.both + 1
                elseif text:find("▀", 1, true) then out.upper = out.upper + 1
                elseif text:find("▄", 1, true) then out.lower = out.lower + 1 end
              end
            end
          end
        end
        out.names = vim.tbl_count(seen)
        return out]=], prefix)
    end
    local ring = groups("StrapsEyecandyHoleRing")
    local most = c.lua([[local hole = require("straps_eyecandy.hole") return hole.RING_LEVELS * (hole.RING_LEVELS + 1)]])
    assert(ring.both > 0 and ring.upper > 0 and ring.lower > 0 and ring.names > 8 and ring.names <= most, vim.inspect(ring))
    assert.are.equal(0, ring.unlit)
    assert(ring.names > 8 * 9 and ring.between > 0, vim.inspect(ring))
    assert.is_nil(c.find("█"))
    c.lua([[_G.clock = 2200]])
    assert(c.see("lines packed away"))
    assert(groups("StrapsEyecandyCinchFine").names > 40)
  end)

  for name, without in pairs({ ["Normal has no background"] = [[vim.api.nvim_set_hl(0, "Normal", { fg = 0xffffff })]], ["'termguicolors' is off"] = [[vim.o.termguicolors = false]] }) do
    it("draws the ring with one color in a cell when " .. name, function()
      start()
      c.lua(without)
      rewrap("rollover_store", "commit")
      c.lua([[_G.run() _G.clock = 800]])
      assert(c.see("█"))
      local out = c.lua([=[
        local out = { backgrounds = 0, groups = 0, dark = 0 }
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.w[win].straps_eyecandy_overlay then
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(win), -1, 0, -1, { details = true })) do
              local hl = vim.api.nvim_get_hl(0, { name = mark[4].hl_group })
              if vim.startswith(mark[4].hl_group, "StrapsEyecandyHoleRing") then
                out.groups = out.groups + 1
                if hl.bg or hl.ctermbg then out.backgrounds = out.backgrounds + 1 end
                if hl.fg < 0x400000 then out.dark = out.dark + 1 end
              end
            end
          end
        end
        return out]=])
      assert(out.groups > 8 and out.backgrounds == 0 and out.dark == 0, vim.inspect(out))
      assert(c.find("▀") and c.find("▄"), table.concat(c.screen(), "\n"))
    end)
  end

  it("creates at most 600 colors, and reuses the nearest one after that", function()
    start()
    local out = c.lua([[local palettes = require("straps_eyecandy.palette")
      local palette = palettes.new("StrapsEyecandyTestColor", 5)
      for i = 0, 200 do assert(vim.fn.hlexists(palette.group(i * 7)) == 1) end
      return { palette.count, palette.group(0) == palette.group(1), require("straps_eyecandy.hole").GROUPS }]])
    assert.are.same({ 5, true, 600 }, out)
  end)
end)

describe("compaction black hole on the real core", function()
  after_each(function() c.stop() end)

  local function watch()
    c.lua([[_G.plays, _G.kinds = 0, {}
      local overlay = require("straps_eyecandy.overlay")
      local play = overlay.play
      overlay.play = function(one) _G.plays = _G.plays + 1 return play(one) end
      vim.notify = function(text) _G.said = text end]])
  end

  it("plays after an automatic compaction moved the chat to a new file", function()
    c = H.child(false, { 100, 30 })
    c.lua([==[
      vim.o.swapfile, vim.o.termguicolors = false, true
      vim.cmd("filetype plugin on")
      require("straps").setup({ session_dir = vim.fn.tempname(), terminal_status = false, gzip = false, provider = "anthropic", model = "chain-fixture",
        models = { { id = "chain-fixture", context = 32000, max_output = 4096 } }, max_tokens = 4096, max_tool_result_bytes = 200000 })
      require("straps-render").setup()
      vim.cmd.runtime("plugin/straps.lua") vim.cmd.runtime("plugin/straps_eyecandy.lua")
      local registry = require("straps.registry")
      local function define(name, kind, source) registry.define({ name = name, kind = kind, capability = kind == "tool" and "agent_tool" or nil, source = source }) end
      define("fn.system_prompt", "fn", "return function() return 'SYSTEM' end")
      define("hook.confirm", "hook", "return function() return true end")
      define("fn.anthropic_api_key", "fn", "return function() return 'fixture', 'env' end")
      define("fn.build_tools", "fn", "return function() return {{ name = 'record', description = 'fixture', input_schema = { type = 'object', properties = { n = { type = 'integer' } } } }} end")
      define("tool.record", "tool", "return function() return string.rep(string.rep('aaaa bbbb ', 8) .. string.char(10), 860) end")
      require("straps_eyecandy").setup({ home = false })
      vim.cmd("Straps") vim.cmd("only")
      _G.s = vim.api.nvim_get_current_buf()
      _G.path, _G.turns = vim.api.nvim_buf_get_name(_G.s), 0
      local system = vim.system
      vim.system = function(argv, opts, done)
        if not (type(opts) == "table" and opts.stdin and tostring(argv[1]):find("curl")) then return system(argv, opts, done) end
        local part = { type = "text", text = "SUMMARY" }
        if not opts.stdin:find("Write a historical handoff", 1, true) then
          _G.turns = _G.turns + 1
          part = _G.turns < 3 and { type = "tool_use", id = "tool-" .. _G.turns, name = "record", input = { n = _G.turns } } or { type = "text", text = "FINISHED" }
        end
        vim.defer_fn(function()
          local function event(value) opts.stdout(nil, "data: " .. vim.json.encode(value) .. "\n\n") end
          local text = part.type == "text"
          event({ type = "message_start", message = { usage = { input_tokens = 10, output_tokens = 0 } } })
          event({ type = "content_block_start", index = 0, content_block = text and { type = "text", text = "" } or part })
          event({ type = "content_block_delta", index = 0, delta = text and { type = "text_delta", text = part.text }
            or { type = "input_json_delta", partial_json = vim.json.encode(part.input) } })
          event({ type = "content_block_stop", index = 0 })
          event({ type = "message_delta", delta = { stop_reason = text and "end_turn" or "tool_use" }, usage = { output_tokens = 10 } })
          event({ type = "message_stop" })
          done({ code = 0, stderr = "STRAPS_HTTP_STATUS:200\n" })
        end, 50)
        return { kill = function() end }
      end
    ]==])
    watch()
    c.settle(300)
    c.input("ihello there<Esc>")
    c.lua([[vim.schedule(function() vim.cmd("StrapsSend") end)]])
    vim.wait(8000, function()
      return c.lua([[return _G.turns >= 3 and not require("straps.loop").running(_G.s)]])
    end, 100)
    local out = c.lua([[return { plays = _G.plays, moved = _G.path ~= vim.api.nvim_buf_get_name(_G.s),
      text = table.concat(vim.api.nvim_buf_get_lines(_G.s, 0, -1, false), "\n") }]])
    assert.is_true(out.moved)
    assert(out.plays >= 1, tostring(out.plays))
    assert(out.text:find("SUMMARY", 1, true) and out.text:find("FINISHED", 1, true))
  end)

  it("plays after :StrapsContextApply and not when it is refused", function()
    c = H.child({ home = false }, { 100, 40 })
    c.session()
    watch()
    c.lua([[
      local straps, registry, state = require("straps"), require("straps.registry"), require("straps.state")
      straps.config.provider, straps.config.llamacpp_model = "llamacpp", "offline-accounting-model"
      straps.config.context_management = { enabled = true, mode = "mechanical", input_limit = 100000, reserve_tokens = 1000,
        trigger = 0.001, target = 0.95, minimum_savings = 20, keep_turns = 1 }
      registry.define({ name = "fn.build_tools", kind = "fn", source = "return function() return {} end" })
      state.append(_G.s, "user", nil, "first")
      state.append(_G.s, "tool_use", { id = "one", name = "read_file" }, '{"path":"a"}')
      state.append(_G.s, "tool_result", { id = "one" }, ("evidence line\n"):rep(900))
      state.append(_G.s, "user", nil, "second")
      state.append(_G.s, "assistant", nil, "later")
      state.append(_G.s, "user", nil, "third")
      vim.cmd("silent write")
      vim.cmd("StrapsContextApply")
    ]])
    c.settle(300)
    assert.are.equal(0, c.lua([[return _G.plays]]))
    c.lua([[vim.cmd("StrapsContextPreview")]])
    c.settle(500)
    c.lua([[vim.api.nvim_set_current_win(vim.fn.win_findbuf(_G.s)[1]) vim.cmd("normal! zR")]])
    c.lua([[vim.cmd("StrapsContextApply")]])
    c.settle(300)
    local out = c.lua([[return { plays = _G.plays, status = (vim.b[_G.s].straps_context_compaction or {}).status, said = _G.said }]])
    assert.are.equal("applied", out.status, out.said)
    assert.are.equal(1, out.plays)
  end)
end)
