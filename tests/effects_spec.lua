local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function start(prefer, opts, size)
  c = H.child(vim.tbl_extend("force", { home = false }, opts or {}), size)
  c.lua([[
    _G.prefer = ...
    local effects = require("straps_eyecandy.effects")
    effects.choose = function(names)
      return vim.tbl_contains(names, _G.prefer) and _G.prefer or names[1]
    end
    _G.freeze = function(ms) _G.clock = ms effects.now = function() return _G.clock end end
    _G.quantized = function(color)
      local palettes, step = require("straps_eyecandy.palette"), require("straps_eyecandy.tint").STEP
      local red, green, blue = palettes.unpack(palettes.pack(math.floor(color / 65536), math.floor(color / 256) % 256, color % 256, step), step)
      return red * 65536 + green * 256 + blue
    end
    _G.add = function(id, name, result, failed)
      local state = require("straps.state")
      if result ~= "only" then state.append(_G.s, "tool_use", { id = id, name = name }, "{}") end
      if result then state.append(_G.s, "tool_result", { id = id, is_error = failed or false }, "out") end
    end
  ]], prefer)
  c.session()
end
local function ask_cinch()
  c.lua([[_G.hold = true]])
  c.input("ihello<C-s>")
  c.settle(300)
end
local function run()
  ask_cinch()
  c.lua([[require("straps.state").append(_G.s, "assistant", nil, "answer")]])
  c.settle(c.lua([[return require("straps_eyecandy.effects").SNAP_MS]]) + 150)
end
local function finish()
  c.lua([[_G.hold = false for _, done in ipairs(_G.holding) do done() end]])
end
local function turn(...)
  c.lua([[local state = require("straps.state") state.append(_G.s, "user", nil, "question") state.append(_G.s, "assistant", nil, "answer")
    for _, call in ipairs({ ... }) do _G.add(unpack(call)) end]], ...)
  c.settle(200)
end
local function marks()
  return c.lua([[
    local out = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_create_namespace("straps_render"), 0, -1, { details = true })) do
      if mark[4].virt_text then
        local text, groups, cells = "", {}, {}
        for _, chunk in ipairs(mark[4].virt_text) do
          text = text .. chunk[1]
          groups[#groups + 1] = chunk[2]
          local fg = vim.api.nvim_get_hl(0, { name = chunk[2], link = false }).fg or -1
          for _, char in ipairs(vim.fn.split(chunk[1], "\\zs")) do cells[#cells + 1] = { char = char, group = chunk[2], fg = fg } end
        end
        out[#out + 1] = { text = text, row = mark[2], groups = table.concat(groups, " "), cells = cells }
      end
    end
    return out
  ]])
end
local function cinch()
  local found
  for _, mark in ipairs(marks()) do
    if mark.text:find("⟦ Cinch", 1, true) and mark.text:find("^═") then found = mark end
  end
  return found
end
local function draft()
  local all = marks()
  return all[#all]
end
local function frame()
  c.lua([[require("straps_eyecandy.headers").frame(_G.s)]])
end
local function at(ms)
  c.lua([[_G.freeze(...)]], ms)
  frame()
end
local function count(text, piece)
  return select(2, text:gsub(piece, ""))
end
local function has(mark, group)
  for _, cell in ipairs(mark.cells) do
    if cell.group == group then return true end
  end
  return false
end
local function contrast(fg)
  return c.lua([=[local highlights = require("straps_eyecandy.highlights") return highlights.contrast(..., select(2, highlights.normal()))]=], fg)
end
local function request()
  c.lua([[require("straps.dock").defer(_G.s, { mode = "deferred", present = function() end, done = function() end,
    spec = { name = "bash", target = "SENTINEL", title = "SENTINEL", preview = "SENTINEL",
      choices = { { key = "y", label = "yes", index = 1 } } } })]])
  c.settle(200)
  frame()
end
local function tall()
  turn()
  c.lua([=[require("straps.state").append(_G.s, "assistant", nil, ("line\n"):rep(60))]=])
  c.settle(200)
end
local function hold_redraws(resting)
  assert.are.equal(not resting, c.lua([=[
    local ticker = require("straps_eyecandy.ticker")
    _G.fast_redraw = ticker.smooth.step
    ticker.smooth.step = function() end
    ticker.step = function() end
    return ticker.smooth.running()
  ]=]))
end
local function fast_redraw(ms)
  c.lua([=[_G.freeze(...) _G.fast_redraw()]=], ms)
end
local function keys(normal)
  c.lua([=[vim.cmd("normal! " .. ...)]=], normal)
  c.flush()
end
local function fast_running()
  return c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=])
end
after_each(function() c.stop() end)

describe("result marks", function()
  it("adds a notch per finished call and keeps the notches", function()
    start()
    turn({ "a", "bash", "ok" }, { "b", "bash", "ok" }, { "d", "bash" })
    assert.are.equal(2, count(cinch().text, "╪"))
    assert(cinch().text:find("⟧", 1, true))
  end)
  it("is unbuckled during a run, and the closing buckle flashes with the strap turned round and fades", function()
    start()
    run()
    assert.is_nil(cinch().text:find("⟧", 1, true))
    c.lua([[_G.freeze(1000)]])
    finish()
    c.settle(300)
    local lit = cinch()
    assert(lit.text:find("⟧", 1, true))
    local expected = c.lua([=[
      local highlights, tint = require("straps_eyecandy.highlights"), require("straps_eyecandy.tint")
      local first, last = highlights.fine_color("Cinch", 0), highlights.fine_color("Cinch", 1)
      return { strap = _G.quantized(tint.toward(last, 0.6)), label = _G.quantized((highlights.normal())),
        later = _G.quantized(tint.toward(highlights.mix(first, last, 0.25), 0.15)), rest = first }]=])
    assert.are.equal(expected.strap, lit.cells[1].fg)
    assert.are.equal(expected.label, lit.cells[5].fg)
    at(1300)
    assert.are.equal(expected.later, cinch().cells[1].fg)
    assert(cinch().cells[5].fg ~= expected.label and cinch().cells[5].fg ~= expected.rest)
    c.settle(100)
    hold_redraws()
    fast_redraw(1333)
    assert(cinch().cells[1].fg ~= expected.later)
    at(1700)
    local rested = cinch()
    assert.is_nil(rested.groups:find("Tint", 1, true))
    assert.are.equal("StrapsEyecandyCinchFine1", rested.cells[1].group)
    assert.are.equal("StrapsEyecandyCinch1", rested.cells[5].group)
    assert.are.equal("StrapsEyecandyCinchFine80", rested.cells[#rested.cells].group)
  end)
  it("colors = false flashes with the working label and a turned strap, and does not fade", function()
    start(nil, { colors = false })
    run()
    c.lua([[_G.freeze(1000)]])
    finish()
    c.settle(300)
    assert.is_false(fast_running())
    for _, ms in ipairs({ 1000, 1500 }) do
      at(ms)
      local lit = cinch()
      assert.are.equal("StrapsEyecandyWorking", lit.cells[5].group)
      assert.are.equal("StrapsEyecandyCinchFine80", lit.cells[1].group)
      assert.are.equal("StrapsEyecandyCinchFine1", lit.cells[#lit.cells].group)
    end
    at(1700)
    assert.are.equal("StrapsEyecandyCinchFine1", cinch().cells[1].group)
    assert.are.equal("StrapsEyecandyCinch1", cinch().cells[5].group)
  end)
  it("stays unbuckled during a run with a failed call", function()
    start()
    run()
    c.lua([=[_G.add("a", "bash", "ok", true)]=])
    c.settle(900)
    frame()
    assert(cinch().text:find("╳", 1, true))
    assert.is_nil(cinch().text:find("⟧", 1, true))
  end)
  it("leaves out core's call count, which counts something else", function()
    start()
    turn({ "a", "bash", "ok" })
    assert.is_nil(cinch().text:find("1 call", 1, true))
  end)
  it("the flash goes away by itself", function()
    start()
    run()
    finish()
    c.settle(300)
    assert(cinch().groups:find("Tint", 1, true))
    vim.wait(3000, function() return cinch().groups:find("Tint", 1, true) == nil end, 100)
    assert.is_nil(cinch().groups:find("Tint", 1, true))
    c.settle(300)
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").running()]=]))
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
  end)
  it("counts the calls of a whole run on its newest header", function()
    start()
    c.lua([[
      local path = vim.fn.tempname()
      vim.fn.writefile({ "x" }, path)
      _G.path, _G.step = path, 0
      require("straps.registry").define({ name = "fn.provider", kind = "fn", source = [=[return function(req, ctx)
        _G.step = _G.step + 1
        local function read(id)
          return { type = "tool_use", id = id, name = "read_file", input = { path = _G.path, offset = tonumber(id:sub(2)) } }
        end
        local text = { type = "text", text = "working" }
        if _G.step == 1 then return { stop_reason = "tool_use", content = { text, read("t1"), read("t2") } } end
        if _G.step == 2 then return { stop_reason = "tool_use", content = { text, read("t3") } } end
        ctx.await(function(done) _G.holding[#_G.holding + 1] = done end)
        return { stop_reason = "end_turn", content = { { type = "text", text = "done" } } }
      end]=] })
    ]])
    c.input("ihello<C-s>")
    c.settle(1000)
    assert.are.equal(3, c.lua([[return _G.step]]))
    assert.are.equal(3, count(cinch().text, "╪"))
    assert.is_nil(cinch().text:find("⟧", 1, true))
    finish()
    c.settle(300)
    assert.are.equal(3, count(cinch().text, "╪"))
    assert(cinch().text:find("⟧", 1, true))
  end)
  it("stays inside the header however many calls finish", function()
    start()
    local calls = {}
    for i = 1, 60 do calls[i] = { "a" .. i, "bash", "ok" } end
    turn(unpack(calls))
    assert.are.equal(52, vim.fn.strdisplaywidth(cinch().text))
  end)
  it("a harness notice does not restart the count and a new message does", function()
    start()
    turn({ "a", "bash", "ok" })
    c.lua([[local state = require("straps.state")       state.append(_G.s, "user", nil, "[straps] notice")
      state.append(_G.s, "assistant", nil, "x")]])
    c.settle(200)
    assert.are.equal(1, count(cinch().text, "╪"))
    turn()
    assert.are.equal(0, count(cinch().text, "╪"))
  end)
  it("a harness notice on the marker's own line does not restart the count", function()
    start()
    turn({ "a", "bash", "ok" })
    c.lua([[
      local line = require("straps.state").transcript_end(_G.s)
      vim.api.nvim_buf_set_lines(_G.s, line, line, false, { "", "%%[straps:user]%% [straps] notice", "", "%%[straps:assistant]%%", "x" })
      require("straps.ui").apply_render(_G.s)]])
    c.settle(200)
    assert.are.equal(1, count(cinch().text, "╪"))
  end)
  it("blank lines before a harness notice or a new message do not change which one it is", function()
    start()
    turn({ "a", "bash", "ok" })
    c.lua([[local state = require("straps.state")       state.append(_G.s, "user", nil, "\n \n[straps] notice")
      state.append(_G.s, "assistant", nil, "x")]])
    c.settle(200)
    assert.are.equal(1, count(cinch().text, "╪"))
    c.lua([[local state = require("straps.state")       state.append(_G.s, "user", nil, "\n \nquestion")
      state.append(_G.s, "assistant", nil, "y")]])
    c.settle(200)
    assert.are.equal(0, count(cinch().text, "╪"))
  end)
  it("a second run leaves the first run's header closed", function()
    start()
    turn({ "a", "bash", "ok" })
    local first = cinch().text
    c.lua([[vim.schedule(function()
      vim.api.nvim_exec_autocmds("User", { pattern = "StrapsRunStart", data = { bufnr = _G.s } })
    end)
    require("straps.state").append(_G.s, "user", nil, "again")
    require("straps.loop").running = function() return true end
    require("straps.ui").apply_render(_G.s)]])
    assert.are.equal(first, cinch().text)
  end)
end)

describe("slack and taut", function()
  local function slack(text) return text:find("▔", 1, true) ~= nil or text:find("▁", 1, true) ~= nil end
  local function smooth() return c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]) end
  local function thinking(opts)
    start("slack", opts)
    ask_cinch()
    c.lua([=[_G.freeze(0) _G.add("z", "read_file", "ok") require("straps.state").append(_G.s, "assistant", nil, "Reading")
      _G.add("y", "read_file", "ok")]=])
    c.settle(200)
    at(0)
  end
  local function speak()
    c.lua([=[require("straps.state").append(_G.s, "assistant", nil, "Hello")]=])
    c.settle(150)
  end
  it("wobbles while Cinch thinks, at the header's width", function()
    thinking()
    local first = cinch().text
    assert(first:find("▔", 1, true) and first:find("▁", 1, true), first)
    assert.are.equal(52, vim.fn.strdisplaywidth(first))
    at(200)
    assert(first ~= cinch().text)
    assert.is_true(smooth())
  end)
  it("twangs at the first word, swaps sides, and rests", function()
    thinking()
    speak()
    local high = cinch().text
    assert(high:find("▔", 1, true) and not high:find("▁", 1, true), high)
    at(160)
    local low = cinch().text
    assert(low:find("▁", 1, true) and not low:find("▔", 1, true), low)
    at(900)
    assert(not slack(cinch().text), cinch().text)
    assert(cinch().groups:find("Tint", 1, true), cinch().groups)
    assert.is_true(smooth())
    at(1100)
    assert(not slack(cinch().text), cinch().text)
    assert.is_nil(cinch().groups:find("Tint", 1, true))
    c.settle(200)
    assert.is_false(smooth())
  end)
  it("moves in color between its changes of shape, lighter where it is high and darker where it is low", function()
    thinking()
    local first = cinch()
    at(5)
    assert.are.equal(first.text, cinch().text)
    assert(first.groups ~= cinch().groups)
    local high, low = math.huge, 0
    for _, cell in ipairs(first.cells) do
      if cell.char == "▔" then high = math.min(high, contrast(cell.fg)) end
      if cell.char == "▁" then low = math.max(low, contrast(cell.fg)) end
    end
    assert(high > low and low > 0, vim.inspect({ high, low }))
  end)
  it("colors = false wobbles and twangs in shape only", function()
    thinking({ colors = false })
    assert(slack(cinch().text), cinch().text)
    assert.is_nil(cinch().groups:find("Tint", 1, true))
    speak()
    assert(cinch().text:find("▔", 1, true), cinch().text)
    assert.is_nil(cinch().groups:find("Tint", 1, true))
    at(160)
    assert(cinch().text:find("▁", 1, true) and not cinch().text:find("▔", 1, true), cinch().text)
    at(1100)
    assert(not slack(cinch().text), cinch().text)
  end)
  it("twangs in color over the flash when you stop Cinch while it thinks", function()
    thinking()
    c.lua([=[require("straps.loop").stop(_G.s)]=])
    c.settle(400)
    at(100)
    local found = c.lua([=[
      local highlights, tint = require("straps_eyecandy.highlights"), require("straps_eyecandy.tint")
      local marks = vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_create_namespace("straps_render"), 0, -1, { details = true })
      local out = { low = 0, plain = 0, wrong = {} }
      for _, mark in ipairs(marks) do
        local cells = {}
        for _, chunk in ipairs(mark[4].virt_text or {}) do
          for _, char in ipairs(vim.fn.split(chunk[1], "\\zs")) do cells[#cells + 1] = { char, vim.api.nvim_get_hl(0, { name = chunk[2], link = false }).fg } end
        end
        if cells[5] and cells[5][1] == "⟦" and cells[7][1] == "C" then
          local fade = (1 - 100 / 600) ^ 2
          for i, cell in ipairs(cells) do
            local at = (i - 1) / (#cells - 1)
            local mixed = highlights.mix(highlights.fine_color("Cinch", at), highlights.fine_color("Cinch", 1 - at), fade)
            local flash = _G.quantized(tint.toward(mixed, 0.6 * fade))
            if cell[1] == "▁" then
              out.low = out.low + 1
              if highlights.contrast(cell[2], select(2, highlights.normal())) >= highlights.contrast(flash, select(2, highlights.normal())) then out.wrong[#out.wrong + 1] = i end
            elseif cell[1] == "═" and i <= 4 then
              out.plain = out.plain + 1
              if cell[2] ~= flash then out.wrong[#out.wrong + 1] = i end
            end
          end
        end
      end
      return out]=])
    assert(found.low > 3 and found.plain == 4 and #found.wrong == 0, vim.inspect(found))
  end)
  it("a tool call also pulls it tight", function()
    thinking()
    c.lua([=[_G.add("a", "bash")]=])
    c.settle(150)
    at(1100)
    assert(not slack(cinch().text), cinch().text)
  end)
  it("stopping while Cinch thinks leaves the strap tight", function()
    thinking()
    c.lua([=[require("straps.loop").stop(_G.s)]=])
    c.settle(400)
    at(1100)
    assert(not slack(cinch().text), cinch().text)
  end)
  it("wobbles on your message header until Cinch's first word, and never writes there after it", function()
    start("slack")
    ask_cinch()
    c.lua([=[_G.freeze(0)]=])
    at(0)
    assert.is_nil(cinch())
    assert(slack(draft().text), draft().text)
    assert(draft().text:find("type your message here", 1, true))
    speak()
    assert(not slack(draft().text), draft().text)
    assert(slack(cinch().text), cinch().text)
  end)
  it("does not wobble when Cinch's newest block has text below blank lines", function()
    start("slack")
    ask_cinch()
    c.lua([=[_G.freeze(0) require("straps.state").append(_G.s, "assistant", nil, "\n \nHello")]=])
    c.settle(150)
    at(1000)
    assert.is_false(slack(cinch().text), cinch().text)
  end)
  for name, body in pairs({ ["no text"] = "", ["only blank lines"] = "\n \n" }) do
    it("wobbles when Cinch's newest block has " .. name, function()
      start("slack")
      ask_cinch()
      c.lua([=[_G.freeze(0) require("straps.state").append(_G.s, "assistant", nil, ...)]=], body)
      c.settle(150)
      at(1000)
      assert.is_true(slack(cinch().text), cinch().text)
    end)
  end
  it("keeps wobbling when a system block follows the last result", function()
    thinking()
    c.lua([=[require("straps.state").append(_G.s, "system", nil, "note")]=])
    c.settle(150)
    at(1000)
    assert.is_true(slack(cinch().text), cinch().text)
  end)
  it("moves on every fast redraw while Cinch's header is displayed", function()
    thinking()
    hold_redraws()
    local before = cinch().text
    fast_redraw(100)
    assert(slack(cinch().text) and cinch().text ~= before, cinch().text)
  end)
  it("keeps the fast redraws running and moves every 120 ms while Cinch's header is out of view", function()
    start("slack")
    tall()
    ask_cinch()
    c.lua([=[_G.freeze(0) _G.add("z", "read_file", "ok") require("straps.state").append(_G.s, "assistant", nil, "Reading")
      _G.add("y", "read_file", "ok")]=])
    c.settle(200)
    at(0)
    hold_redraws()
    keys("gg")
    assert.is_true(c.lua([=[return vim.fn.line("w$") <= ...]=], cinch().row))
    local before = cinch().text
    fast_redraw(100)
    assert.are.equal(before, cinch().text)
    assert.is_true(fast_running())
    fast_redraw(130)
    local moved = cinch().text
    assert(slack(moved) and moved ~= before, moved)
    assert.is_true(fast_running())
    fast_redraw(240)
    assert.are.equal(moved, cinch().text)
  end)
  it("stays tight while one of two parallel calls is still open", function()
    thinking()
    c.lua([=[_G.add("p", "read_file") _G.add("q", "read_file") _G.add("p", "read_file", "only")]=])
    c.settle(200)
    at(1100)
    assert(not slack(cinch().text), cinch().text)
    c.lua([=[_G.add("q", "read_file", "only")]=])
    c.settle(200)
    at(1700)
    assert(slack(cinch().text), cinch().text)
  end)
  it("never replaces a failure", function()
    thinking()
    c.lua([=[_G.add("x", "bash", "ok", true)]=])
    c.settle(200)
    local wobbled = false
    for i = 1, 100 do
      at(i * 33)
      wobbled = wobbled or slack(cinch().text)
      assert(cinch().text:find("╳  ╳", 1, true), cinch().text)
    end
    assert.is_true(wobbled)
  end)
  it("does not move a chat that is not running", function()
    start("slack")
    c.lua([=[require("straps.state").append(_G.s, "user", nil, "q") require("straps.state").append(_G.s, "assistant", nil, "")]=])
    c.settle(200)
    assert(not slack(cinch().text), cinch().text)
    assert.is_false(smooth())
  end)
  it("animate = false keeps it tight", function()
    start("slack", { animate = false })
    run()
    assert(not slack(cinch().text), cinch().text)
  end)
end)

describe("strain", function()
  it("does not count time spent on a question, and one call's end leaves another's clock alone", function()
    start("strain")
    run()
    c.lua([=[_G.freeze(0) _G.add("a", "bash") _G.add("b", "read_file")]=])
    c.settle(200)
    c.lua([=[_G.asks = require("straps_eyecandy.session").needs_answer
      require("straps_eyecandy.session").needs_answer = function() return true end]=])
    at(60000)
    c.lua([=[require("straps_eyecandy.session").needs_answer = _G.asks]=])
    at(64000)
    assert.are.equal(0, count(cinch().text, "≈"))
    c.lua([=[_G.add("b", "read_file", "only")]=])
    c.settle(200)
    at(68000)
    assert(count(cinch().text, "≈") > 0)
  end)
  it("moves and never fills the strap", function()
    start("strain")
    run()
    c.lua([=[_G.freeze(0) _G.add("a", "bash")]=])
    c.settle(200)
    at(0)
    at(40000)
    local first = cinch().text
    at(40240)
    assert(first ~= cinch().text)
    for i = 1, 20 do
      at(40240 + i * 120)
      assert(count(cinch().text, "≈") < 32, cinch().text)
    end
  end)
  it("shakes its cells at different times inside a 120 ms step, and lights the cells that are about to change", function()
    start("strain")
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash")]])
    c.settle(200)
    at(0)
    local texts = {}
    for i = 0, 7 do
      at(40080 + i * 15)
      texts[cinch().text] = true
    end
    assert(vim.tbl_count(texts) > 2, vim.inspect(texts))
    assert(has(cinch(), "StrapsEyecandyHeatFine80") and cinch().groups:find("Tint", 1, true), cinch().groups)
    local plain = contrast(c.lua([=[return require("straps_eyecandy.highlights").fine_color("Heat", 1)]=]))
    for _, cell in ipairs(cinch().cells) do
      if cell.group:find("Tint", 1, true) then assert(contrast(cell.fg) > plain, vim.inspect(cell)) end
    end
  end)
  it("moves on every fast redraw", function()
    start("strain")
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash")]])
    c.settle(200)
    at(0)
    c.lua([=[require("straps_eyecandy.ticker").step = function() end]=])
    at(40000)
    c.settle(100)
    hold_redraws()
    local before = cinch().groups
    fast_redraw(40033)
    assert(before ~= cinch().groups)
  end)
  it("starts no fast redraws in a window with less than 52 columns of text", function()
    start("strain", nil, { 140, 24 })
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash") vim.cmd("vsplit") vim.wo.number = false vim.cmd("vertical resize 51")]])
    c.settle(200)
    at(0)
    c.lua([=[
      local smooth = require("straps_eyecandy.ticker").smooth
      local wake = smooth.wake
      _G.wakes = 0
      smooth.wake = function() _G.wakes = _G.wakes + 1 return wake() end]=])
    at(40000)
    c.settle(300)
    assert.are.equal(0, count(cinch().text, "≈"))
    assert.are.same({ 0, false }, c.lua([=[return { _G.wakes, require("straps_eyecandy.ticker").smooth.running() }]=]))
    c.lua([[vim.cmd("vertical resize 52")]])
    c.settle(300)
    assert(count(cinch().text, "≈") > 0 and c.lua([=[return _G.wakes]=]) > 0)
  end)
  it("colors = false shakes in one plain color", function()
    start("strain", { colors = false })
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash")]])
    c.settle(200)
    at(0)
    at(40000)
    assert(cinch().text:find("≈", 1, true) and has(cinch(), "StrapsEyecandyHeatFine80"), cinch().groups)
    assert.is_nil(cinch().groups:find("Tint", 1, true))
    local texts = {}
    for i = 0, 7 do
      at(40080 + i * 15)
      texts[cinch().text] = true
    end
    assert(vim.tbl_count(texts) > 2, vim.inspect(texts))
  end)
  it("starts after five seconds without a result, grows, and ends with the result", function()
    start("strain")
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash")]])
    c.settle(200)
    at(4900)
    assert.are.equal(0, count(cinch().text, "≈"))
    at(6000)
    local early = count(cinch().text, "≈")
    assert(early > 0 and has(cinch(), "StrapsEyecandyHeatFine4"), cinch().groups)
    at(31000)
    assert(count(cinch().text, "≈") > early and has(cinch(), "StrapsEyecandyHeatFine80"), cinch().groups)
    c.lua([[_G.add("a", "bash", "only")]])
    c.settle(200)
    at(31100)
    assert.are.equal(0, count(cinch().text, "≈"))
  end)
  it("does not count time spent waiting for permission", function()
    start("strain")
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash")]])
    c.settle(200)
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return true end]])
    at(60000)
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return false end]])
    at(60100)
    assert.are.equal(0, count(cinch().text, "≈"))
    at(66000)
    assert(count(cinch().text, "≈") > 0)
  end)
end)

describe("strain in a hidden chat", function()
  it("does not count time spent waiting for permission", function()
    start("strain")
    run()
    c.lua([=[_G.freeze(0) _G.add("a", "bash")
      vim.bo[_G.s].bufhidden = "hide"]=])
    c.settle(200)
    c.lua([=[vim.cmd("enew!") require("straps_eyecandy.session").needs_permission = function() return true end
      _G.freeze(60000) require("straps_eyecandy.ticker").step()
      require("straps_eyecandy.session").needs_permission = function() return false end
      vim.cmd("buffer " .. _G.s)]=])
    at(60100)
    assert.are.equal(0, count(cinch().text, "≈"))
  end)
end)

describe("failed and repaired calls", function()
  it("a failure snaps the strap and success of the same tool sews it", function()
    start()
    turn({ "a", "bash", "ok", true }, { "b", "read_file", "ok" })
    assert(cinch().text:find("╳  ╳", 1, true), cinch().text)
    c.lua([[_G.add("d", "bash", "ok")]])
    c.settle(200)
    assert(cinch().text:find("╫╫", 1, true), cinch().text)
    assert.is_nil(cinch().text:find("╳", 1, true))
  end)
  it("draws no tear after a success", function()
    start()
    turn({ "a", "bash", "ok" })
    assert.is_nil(cinch().text:find("╳", 1, true))
  end)
  it("stays inside the header however many calls fail", function()
    start()
    local calls = {}
    for i = 1, 30 do calls[i] = { "a" .. i, "bash", "ok", true } end
    turn(unpack(calls))
    assert.are.equal(52, vim.fn.strdisplaywidth(cinch().text))
  end)
end)

describe("results", function()
  it("show in call order with a strap cell between them", function()
    start()
    turn({ "a", "read_file", "ok" }, { "b", "read_file", "ok" }, { "d", "bash", "ok", true }, { "e", "read_file", "ok" })
    assert(cinch().text:find("═╪═╪═╳  ╳═╪═", 1, true), cinch().text)
  end)
  it("two failures can be counted", function()
    start()
    turn({ "a", "bash", "ok", true }, { "b", "make", "ok", true })
    assert(cinch().text:find("═╳  ╳═╳  ╳═", 1, true), cinch().text)
  end)
  it("drop the oldest successes first and keep the failure", function()
    start()
    local calls = { { "f", "make", "ok", true } }
    for i = 1, 40 do calls[#calls + 1] = { "a" .. i, "bash", "ok" } end
    turn(unpack(calls))
    assert(cinch().text:find("═╳  ╳═╪", 1, true), cinch().text)
    assert.are.equal(52, vim.fn.strdisplaywidth(cinch().text))
  end)
  it("become a count when the failures alone do not fit", function()
    start()
    local calls = {}
    for i = 1, 30 do calls[i] = { "a" .. i, "bash", "ok", true } end
    turn(unpack(calls))
    assert(cinch().text:find("═╳30═", 1, true), cinch().text)
  end)
  for _, name in ipairs({ "strain", "braid" }) do
    it("stay visible under " .. name, function()
      start(name)
      run()
      c.lua([=[_G.freeze(0) _G.add("a", "bash", "ok", true) _G.add("b", "read_file")
        if ... == "braid" then
          local child = require("straps.state").new_session({})
          vim.b[child].straps_parent = _G.s
          local loop = require("straps.loop")
          local real = loop.running_sessions
          loop.running_sessions = function() local list = real() list[#list + 1] = child return list end
        end]=], name)
      c.settle(200)
      at(0)
      local moved = false
      for i = 1, 100 do
        at(20000 + i * 120)
        moved = moved or cinch().text:find(name == "strain" and "≈" or "═╳═─", 1, true) ~= nil
        assert(cinch().text:find("╳  ╳═", 1, true), cinch().text)
      end
      assert.is_true(moved)
    end)
  end
end)

describe("one buckle for each answer", function()
  local function shapes()
    local stubs, straps = {}, 0
    for _, mark in ipairs(marks()) do
      if vim.startswith(mark.text, "══╡") then stubs[#stubs + 1] = mark.text end
      if mark.text:find("⟦ Cinch", 1, true) then straps = straps + 1 end
    end
    return stubs, straps
  end
  for _, animate in ipairs({ true, false }) do
    it("draws earlier headers as stubs with animate = " .. tostring(animate), function()
      start(nil, { animate = animate })
      c.lua([=[local state = require("straps.state") state.append(_G.s, "user", nil, "question") state.append(_G.s, "assistant", nil, "one")
        _G.add("a", "bash", "ok") state.append(_G.s, "assistant", nil, "two")]=])
      c.settle(200)
      local stubs, straps = shapes()
      assert.are.equal(1, #stubs)
      assert(stubs[1]:find("^══╡ 1 call"), stubs[1])
      assert.are.equal(1, straps)
      c.lua([=[require("straps.state").append(_G.s, "assistant", nil, "three")]=])
      c.settle(200)
      stubs, straps = shapes()
      assert.are.equal("══╡", stubs[2])
      assert.are.equal(1, straps)
    end)
  end
  it("leaves an answer with one header alone", function()
    start()
    turn({ "a", "bash", "ok" })
    turn({ "b", "bash", "ok" })
    local stubs, straps = shapes()
    assert.are.equal(0, #stubs)
    assert.are.equal(2, straps)
  end)
end)

describe("stitches on a full strap", function()
  it("keeps the failure that is not sewn", function()
    start()
    local calls = {}
    for i = 1, 12 do calls[i] = { "a" .. i, "bash", "ok", i ~= 11 } end
    turn(unpack(calls))
    assert.are.equal(1, count(cinch().text, "╳  ╳"))
    assert(count(cinch().text, "╫╫") >= 3, cinch().text)
  end)
end)

describe("older headers", function()
  it("get no braid, buckle or flash", function()
    start("braid")
    turn()
    turn()
    c.lua([=[
      local kid = vim.api.nvim_create_buf(false, true)
      vim.b[kid].straps_parent = _G.s
      require("straps.loop").running_sessions = function() return { kid } end
      require("straps.loop").running = function(buf) return buf == _G.s end
      require("straps_eyecandy.headers").frames(true)
    ]=])
    local cinches = vim.tbl_filter(function(mark) return vim.startswith(mark.text, "════") end, marks())
    assert.are.equal(2, #cinches)
    assert(cinches[1].text:find("⟧", 1, true) and not cinches[1].text:find("╳", 1, true))
    assert(cinches[2].text:find("╳", 1, true) and not cinches[2].text:find("⟧", 1, true))
    c.lua([=[
      require("straps.loop").running = function() return false end
      require("straps_eyecandy.effects").run_ended(_G.s)
      require("straps_eyecandy.headers").frames(true)
    ]=])
    cinches = vim.tbl_filter(function(mark) return vim.startswith(mark.text, "════") end, marks())
    assert.is_nil(cinches[1].groups:find("Tint", 1, true))
    assert(cinches[2].cells[5].group:find("Tint", 1, true), cinches[2].groups)
  end)
end)

describe("braid", function()
  it("has one hue per running subagent, fades from each to the next, and ends with them", function()
    start("braid")
    turn()
    c.lua([[
      _G.kids = {}
      for i = 1, 2 do
        local kid = vim.api.nvim_create_buf(false, true)
        vim.b[kid].straps_parent = _G.s
        _G.kids[i] = kid
      end
      require("straps.loop").running_sessions = function() return _G.kids end
    ]])
    at(0)
    local first = cinch()
    assert(first.text:find("═╳═─", 1, true), first.text)
    local hues = c.lua([=[local out = {}
      for _, name in ipairs({ "Read", "Edit", "Agent" }) do out[name] = _G.quantized(require("straps_eyecandy.highlights").color("StrapsEyecandyTool" .. name)) end
      return out]=])
    local seen = {}
    for _, cell in ipairs(first.cells) do seen[cell.fg] = true end
    assert(seen[hues.Read] and seen[hues.Edit] and not seen[hues.Agent], vim.inspect({ hues, first.cells }))
    local function woven()
      local colors = {}
      for _, cell in ipairs(cinch().cells) do
        if cell.group:find("Tint", 1, true) then colors[cell.fg] = true end
      end
      return vim.tbl_count(colors)
    end
    assert.are.equal(6, woven())
    at(120)
    assert.are.equal(first.text, cinch().text)
    assert.are.equal(5, woven())
    at(240)
    assert(first.text ~= cinch().text)
    assert.are.equal(52, vim.fn.strdisplaywidth(first.text))
    assert.is_true(fast_running())
    c.lua([[_G.kids = {} vim.api.nvim_exec_autocmds("User", { pattern = "StrapsStatusChanged", data = { bufnr = _G.s } })]])
    assert.is_nil(cinch().text:find("╳", 1, true))
    c.settle(150)
    assert.is_false(fast_running())
  end)
  it("colors = false and a strand without a text color each give a braid of plain groups", function()
    for _, case in ipairs({ { opts = { colors = false } }, { unset = "StrapsEyecandyToolEdit" } }) do
      start("braid", case.opts)
      if case.unset then c.lua([[vim.api.nvim_set_hl(0, ..., { bold = true })]], case.unset) end
      turn()
      c.lua([[
        _G.kids = {}
        for i = 1, 2 do
          local kid = vim.api.nvim_create_buf(false, true)
          vim.b[kid].straps_parent = _G.s
          _G.kids[i] = kid
        end
        require("straps.loop").running_sessions = function() return _G.kids end
      ]])
      at(120)
      assert(cinch() and cinch().text:find("═╳═─", 1, true), vim.inspect(marks()))
      assert.is_nil(cinch().groups:find("Tint", 1, true))
      c.settle(150)
      assert.is_false(fast_running())
      c.stop()
    end
    start()
  end)
  it("moves its sheen on every fast redraw", function()
    start("braid")
    turn()
    c.lua([[local kid = vim.api.nvim_create_buf(false, true)
      vim.b[kid].straps_parent = _G.s
      require("straps.loop").running_sessions = function() return { kid } end]])
    at(0)
    c.settle(100)
    hold_redraws()
    local before = cinch()
    fast_redraw(33)
    assert.are.equal(before.text, cinch().text)
    assert(before.groups ~= cinch().groups)
  end)
  it("without 'termguicolors' it has one plain hue per running subagent and no sheen", function()
    start("braid")
    c.lua([[vim.o.termguicolors = false]])
    turn()
    c.lua([[
      _G.kids = {}
      for i = 1, 2 do
        local kid = vim.api.nvim_create_buf(false, true)
        vim.b[kid].straps_parent = _G.s
        _G.kids[i] = kid
      end
      require("straps.loop").running_sessions = function() return _G.kids end
    ]])
    at(0)
    local first = cinch()
    assert(first.text:find("═╳═─", 1, true), first.text)
    assert(has(first, "StrapsEyecandyToolRead") and has(first, "StrapsEyecandyToolEdit") and not has(first, "StrapsEyecandyToolAgent"), first.groups)
    assert.is_nil(first.groups:find("Tint", 1, true))
    at(33)
    assert.are.equal(first.groups, cinch().groups)
    c.settle(150)
    assert.is_false(fast_running())
  end)
  it("ignores sessions with another parent", function()
    start("braid")
    turn()
    c.lua([[local other = vim.api.nvim_create_buf(false, true)
      vim.b[other].straps_parent = other
      require("straps.loop").running_sessions = function() return { other } end]])
    frame()
    assert.is_nil(cinch().text:find("╳", 1, true))
  end)
end)

describe("tug of war", function()
  it("pulls the draft strap while permission is needed and shows none of the request", function()
    start("tug")
    turn()
    c.lua([[_G.freeze(0)]])
    request()
    local first = draft().text
    assert(first:find("━◆═", 1, true), first)
    assert(vim.startswith(first, "⟦ you ⟧") and vim.endswith(first, "⟦ Cinch ⟧"), first)
    assert.is_nil(first:find("SENTINEL", 1, true))
    assert(c.see("━◆═"))
    at(600)
    assert(first ~= draft().text)
    assert.are.equal(vim.fn.strdisplaywidth(first), vim.fn.strdisplaywidth(draft().text))
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return false end]])
    frame()
    assert(draft().text:find("type your message here", 1, true))
  end)
end)

it("a command that exits with an error is a tear until the tool succeeds", function()
  start()
  turn()
  local function exits(id, code)
    c.lua([=[local id, code = ... local state = require("straps.state")
      state.append(_G.s, "tool_use", { id = id, name = "bash" }, "{}")
      state.append(_G.s, "tool_result", { id = id, is_error = false, exit = code }, "out")]=], id, code)
    c.settle(200)
  end
  exits("a", 1)
  assert(cinch().text:find("╳", 1, true), cinch().text)
  exits("b", nil)
  assert(cinch().text:find("╫", 1, true), cinch().text)
  assert.is_nil(cinch().text:find("╳", 1, true))
end)

describe("answering a request", function()
  local function answer(key)
    c.lua([=[
      local index = ({ y = 1, n = 2, x = 3 })[...]
      for _, entry in ipairs(require("straps.permission_review").entries()) do
        require("straps.permission_review").remove(entry)
        entry.done(index, "extra", nil)
      end
    ]=], key)
    frame()
  end
  local function ask(buf)
    c.lua([=[
      _G.answers = {}
      require("straps.dock").defer(... or _G.s, { mode = "deferred", present = function() end,
        done = function(...) _G.answers[#_G.answers + 1] = { select("#", ...), ... } end,
        spec = { name = "bash", target = "ls", title = "allow bash", preview = "ls",
          choices = { { key = "y", label = "yes", index = 1 }, { key = "n", label = "no", index = 2 },
            { key = "x", label = "other", index = 3 } } } })
    ]=], buf)
    c.settle(200)
    frame()
  end
  local function centered(knot)
    local text = draft().text
    local from, to = text:find("━" .. knot .. "═", 1, true)
    assert(from and vim.endswith(text, "⟦ Cinch ⟧"), text)
    local left = vim.fn.strdisplaywidth(text:sub(1, from + 2)) - vim.fn.strdisplaywidth("⟦ you ⟧")
    local right = vim.fn.strdisplaywidth(text:sub(to - 2)) - vim.fn.strdisplaywidth("⟦ Cinch ⟧")
    assert(math.abs(left - right) <= 1, text)
  end
  it("yes buckles the knot in the middle, and the answer reaches core unchanged", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("y")
    assert.are.same({ { 3, 1, "extra" } }, c.lua([=[return _G.answers]=]))
    at(500)
    centered("⟦◆⟧")
    at(2100)
    assert(draft().text:find("type your message here", 1, true))
  end)
  it("no ties a bow in the middle", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("n")
    assert.are.same({ { 3, 2, "extra" } }, c.lua([=[return _G.answers]=]))
    at(200)
    assert(not draft().text:find("⋈", 1, true))
    at(500)
    centered("⋈")
  end)
  it("the next request waits for the knot and starts a fresh tug", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    at(61000)
    assert(draft().text:find("Cinch z", 1, true))
    c.lua([=[
      for _, entry in ipairs(require("straps.permission_review").entries()) do
        require("straps.permission_review").remove(entry)
        entry.done(2)
      end
      require("straps.dock").defer(_G.s, { mode = "deferred", present = function() end, done = function() end,
        spec = { name = "bash", target = "ls", title = "allow bash", preview = "ls",
          choices = { { key = "y", label = "yes", index = 1 } } } })
    ]=])
    c.settle(200)
    at(61500)
    assert(draft().text:find("⋈", 1, true), draft().text)
    at(63100)
    assert(vim.endswith(draft().text, "═⟦ Cinch ⟧"), draft().text)
  end)
  it("a request that is cancelled does not age the next one", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    at(61000)
    c.lua([=[for _, entry in ipairs(require("straps.permission_review").entries()) do
      require("straps.permission_review").remove(entry) end]=])
    frame()
    ask()
    assert(vim.endswith(draft().text, "⟦ Cinch ⟧"), draft().text)
  end)
  it("a choice the plugin does not know shows no knot", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("x")
    assert.are.same({ { 3, 3, "extra" } }, c.lua([=[return _G.answers]=]))
    at(100)
    assert(draft().text:find("type your message here", 1, true), draft().text)
  end)
  it("redraws fast only while the knot pulls on the current tab page", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    local function fast()
      c.settle(200)
      return c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=])
    end
    assert.is_true(fast())
    c.lua([=[vim.cmd("tabnew")]=])
    frame()
    assert.is_false(fast())
    c.lua([=[vim.cmd("tabclose")]=])
    frame()
    assert.is_true(fast())
    at(61000)
    assert.is_false(fast())
  end)
  it("a subagent's answer shows in its parent chat", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0) _G.kid = vim.api.nvim_create_buf(false, true)
      vim.b[_G.kid].straps_session, vim.b[_G.kid].straps_parent = true, _G.s]=])
    ask(c.lua([=[return _G.kid]=]))
    assert(draft().text:find("◆", 1, true))
    answer("y")
    at(500)
    centered("⟦◆⟧")
  end)
  it("an error in the effect does not stop the answer", function()
    start("tug")
    c.lua([=[require("straps_eyecandy.effects").answered = function() error("broken") end]=])
    ask()
    answer("y")
    assert.are.same({ { 3, 1, "extra" } }, c.lua([=[return _G.answers]=]))
  end)
  it("a cancelled request shows no knot", function()
    start("tug")
    ask()
    c.lua([=[for _, entry in ipairs(require("straps.permission_review").entries()) do
      require("straps.permission_review").remove(entry) end]=])
    frame()
    assert(draft().text:find("type your message here", 1, true))
  end)
  it("Cinch whistles, then naps, and keeps the width", function()
    start("tug")
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    local width = vim.fn.strdisplaywidth(draft().text)
    for ms, label in pairs({ [14000] = "⟦ Cinch ⟧", [16000] = "⟦ Cinch ♪ ⟧", [59000] = "⟦ Cinch ♪ ⟧", [61200] = "⟦ Cinch z   ⟧" }) do
      c.lua([=[require("straps_eyecandy.effects").forget(_G.s)]=])
      at(0)
      at(ms)
      assert(vim.endswith(draft().text, label), draft().text)
      assert.are.equal(width, vim.fn.strdisplaywidth(draft().text))
    end
  end)
  it("the knot moves at most two cells a frame and its ticker stops after the answer", function()
    start("tug", nil, { 100, 24 })
    turn()
    c.lua([=[_G.freeze(0)]=])
    ask()
    local function knot() return vim.fn.strdisplaywidth(draft().text:match("^(.-)◆")) end
    local last, moved = knot(), 0
    for i = 1, 60 do
      at(i * 33)
      local now = knot()
      assert(math.abs(now - last) <= 2, now - last)
      moved = moved + math.abs(now - last)
      last = now
    end
    assert(moved > 10, moved)
    assert.is_true(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
    answer("y")
    at(9000)
    c.settle(300)
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
  end)
  it("a header scrolled into view while the strap is pulled shows the current frame at once", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    keys("gg")
    local hidden = draft().text
    fast_redraw(100)
    assert.are.equal(hidden, draft().text)
    keys("G")
    local shown = draft().text
    assert(shown ~= hidden, shown)
    frame()
    assert.are.equal(shown, draft().text)
  end)
  it("a header that only another window of the tab page shows keeps moving", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    c.lua([=[vim.cmd("split") vim.cmd("normal! gg")]=])
    c.settle(200)
    local before = draft().text
    fast_redraw(100)
    local shown = draft().text
    assert(shown ~= before, shown)
    frame()
    assert.are.equal(shown, draft().text)
  end)
  it("a header that only the first listed window of the tab page shows keeps moving", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    c.lua([=[vim.cmd("split") vim.cmd("normal! G") vim.cmd("wincmd j") vim.cmd("normal! gg")]=])
    c.settle(200)
    assert.are.same({ true, false }, c.lua([=[
      local shows = {}
      for _, win in ipairs(vim.fn.win_findbuf(_G.s)) do
        shows[#shows + 1] = vim.fn.line("w0", win) <= ... + 1 and vim.fn.line("w$", win) > ...
      end
      return shows]=], draft().row))
    local before = draft().text
    fast_redraw(100)
    assert(draft().text ~= before, before)
  end)
  it("a header that folds push out of view and bring back shows the current frame after the next fast redraw", function()
    start("tug")
    turn()
    c.lua([=[_G.add("a", "bash") require("straps.state").append(_G.s, "tool_result", { id = "a", is_error = false }, ("out\n"):rep(60))]=])
    c.settle(200)
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    keys("gg")
    c.lua([=[_G.scrolls = 0 vim.api.nvim_create_autocmd("WinScrolled", { callback = function() _G.scrolls = _G.scrolls + 1 end })]=])
    keys("zR")
    local hidden = draft().text
    fast_redraw(100)
    assert.are.equal(hidden, draft().text)
    keys("zM")
    assert.are.equal(0, c.lua([=[return _G.scrolls]=]))
    fast_redraw(110)
    local shown = draft().text
    assert(shown ~= hidden, shown)
    frame()
    assert.are.equal(shown, draft().text)
  end)
  it("the fast redraws stop with the resting text when the knot's time ends out of view, and scrolls there build it 120 ms later", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("y")
    hold_redraws()
    keys("gg")
    fast_redraw(1900)
    assert.is_true(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
    assert.is_nil(draft().text:find("type your message here", 1, true))
    fast_redraw(2100)
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
    assert(draft().text:find("type your message here", 1, true), draft().text)
    c.lua([=[
      local effects = require("straps_eyecandy.effects")
      local real = effects.of_draft
      _G.built, _G.scrolls = 0, 0
      effects.of_draft = function(...) _G.built = _G.built + 1 return real(...) end
      vim.api.nvim_create_autocmd("WinScrolled", { callback = function() _G.scrolls = _G.scrolls + 1 end })]=])
    local built = {}
    for i, scroll in ipairs({ { 2100, "\5" }, { 2219, "\25" }, { 2220, "\5" } }) do
      c.lua([=[_G.freeze(...)]=], scroll[1])
      keys(scroll[2])
      assert.are.same({ i, true }, c.lua([=[return { _G.scrolls, vim.fn.line("w$") < vim.fn.line("$") - 1 }]=]))
      built[i] = c.lua([=[return _G.built]=])
    end
    assert.are.same({ 0, 0, 1 }, built)
  end)
  it("a header behind open folds has its resting text when the fast redraws stop, and closing the folds shows it with no write", function()
    start("tug")
    turn()
    c.lua([=[_G.add("a", "bash") require("straps.state").append(_G.s, "tool_result", { id = "a", is_error = false }, ("out\n"):rep(60))]=])
    c.settle(200)
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("y")
    hold_redraws()
    keys("gg")
    keys("zR")
    local function displayed() return c.lua([=[return vim.fn.line("w$") > ...]=], draft().row) end
    assert.is_false(displayed())
    fast_redraw(1900)
    assert.is_true(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
    assert.is_nil(draft().text:find("type your message here", 1, true))
    fast_redraw(2100)
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
    assert(draft().text:find("type your message here", 1, true), draft().text)
    c.lua([=[
      local ns, set = vim.api.nvim_create_namespace("straps_render"), vim.api.nvim_buf_set_extmark
      _G.written, _G.scrolls = 0, 0
      vim.api.nvim_buf_set_extmark = function(buf, id, row, col, opts)
        if id == ns and opts.virt_text then _G.written = _G.written + 1 end
        return set(buf, id, row, col, opts)
      end
      vim.api.nvim_create_autocmd("WinScrolled", { callback = function() _G.scrolls = _G.scrolls + 1 end })]=])
    keys("zM")
    assert.is_true(displayed())
    assert.are.same({ 0, 0 }, c.lua([=[return { _G.scrolls, _G.written }]=]))
    assert(draft().text:find("type your message here", 1, true), draft().text)
  end)
  for name, key in pairs({ ["first"] = "zt", ["last"] = "zb" }) do
    it("a header on the " .. name .. " displayed line keeps moving", function()
      start("tug")
      tall()
      c.lua([=[_G.freeze(0)]=])
      ask()
      hold_redraws()
      c.lua([=[vim.api.nvim_win_set_cursor(0, { ... + 1, 0 })]=], draft().row)
      keys(key)
      assert.are.equal(draft().row + 1, c.lua([=[return vim.fn.line(...)]=], name == "first" and "w0" or "w$"))
      local before = draft().text
      fast_redraw(100)
      assert(draft().text ~= before, before)
    end)
  end
  it("headers turned off while the strap is pulled give a header that is out of view back to core on the next fast redraw", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    keys("gg")
    assert(draft().text:find("◆", 1, true) and draft().groups:find("Eyecandy", 1, true), vim.inspect(draft()))
    c.lua([=[require("straps_eyecandy.config").values.headers = false]=])
    fast_redraw(100)
    assert.is_nil(draft().text:find("◆", 1, true))
    assert.is_nil(draft().groups:find("Eyecandy", 1, true))
  end)
  it("animate turned off while the strap is pulled stops the fast redraws and rests a header that is out of view", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    keys("gg")
    fast_redraw(200)
    fast_redraw(400)
    assert.is_nil(draft().text:find("type your message here", 1, true))
    c.lua([=[require("straps_eyecandy.config").values.animate = false]=])
    fast_redraw(450)
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").smooth.running()]=]))
    assert(draft().text:find("type your message here", 1, true), draft().text)
  end)
  for how, change in pairs({
    ["another writer replaces its mark"] = [=[
      local ns, last = vim.api.nvim_create_namespace("straps_render"), nil
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(_G.s, ns, 0, -1, { details = true })) do
        if mark[4].virt_text then last = mark end
      end
      vim.api.nvim_buf_set_extmark(_G.s, ns, last[2], last[3], { id = last[1], virt_text = { { "other plugin", "Comment" } },
        virt_text_pos = "overlay" })]=],
    ["core stops rendering the session"] = [=[require("straps.ui").detach_render(_G.s)]=],
  }) do
    it("the fast redraws stop within 120 ms when a pulled header is out of view and " .. how, function()
      start("tug")
      tall()
      c.lua([=[_G.freeze(0)]=])
      ask()
      hold_redraws()
      keys("gg")
      fast_redraw(100)
      c.lua(change)
      fast_redraw(119)
      assert.is_true(fast_running())
      fast_redraw(120)
      assert.is_false(fast_running())
      if how:find("writer", 1, true) then assert.are.equal("other plugin", draft().text) end
    end)
  end
  it("a scroll shows a changed header that was out of view while no fast redraw runs", function()
    start()
    tall()
    keys("gg")
    assert.is_false(fast_running())
    c.lua([=[require("straps_eyecandy.config").values.keys = false]=])
    assert(draft().text:find("F2 menu", 1, true), draft().text)
    keys("G")
    assert(draft().text:find("type your message here", 1, true), draft().text)
    assert.is_nil(draft().text:find("F2 menu", 1, true))
  end)
  it("a scroll of a session window that is not current shows a changed header that was out of view", function()
    start()
    tall()
    hold_redraws(true)
    c.lua([=[_G.session_win = vim.api.nvim_get_current_win() vim.cmd("new")]=])
    c.settle(200)
    c.lua([=[vim.api.nvim_win_call(_G.session_win, function() vim.cmd("normal! gg") end)]=])
    c.settle(200)
    assert.is_true(c.lua([=[return vim.api.nvim_get_current_buf() ~= _G.s and vim.fn.line("w$", _G.session_win) <= ...]=], draft().row))
    c.lua([=[require("straps_eyecandy.config").values.keys = false]=])
    assert(draft().text:find("F2 menu", 1, true), draft().text)
    c.lua([=[vim.api.nvim_win_call(_G.session_win, function() vim.cmd("normal! G") end)]=])
    c.flush()
    c.settle(100)
    assert.is_nil(draft().text:find("F2 menu", 1, true))
  end)
  it("a scroll goes on to the other windows when an earlier WinScrolled command closed one of the scrolled windows", function()
    start()
    tall()
    hold_redraws(true)
    c.lua([=[
      _G.session_win = vim.api.nvim_get_current_win()
      vim.cmd("new")
      _G.closing = vim.api.nvim_get_current_win()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(("line\n"):rep(100), "\n"))
      vim.cmd("new")
      vim.api.nvim_win_call(_G.session_win, function() vim.cmd("normal! gg") end)]=])
    c.settle(200)
    c.lua([=[
      vim.api.nvim_create_autocmd("WinScrolled", { once = true, callback = function() vim.api.nvim_win_close(_G.closing, true) end })
      require("straps_eyecandy").setup(require("straps_eyecandy.config").values)
      require("straps_eyecandy.config").values.keys = false
      vim.v.errmsg = ""
      vim.api.nvim_win_call(_G.closing, function() vim.cmd("normal! G") end)
      vim.api.nvim_win_call(_G.session_win, function() vim.cmd("normal! G") end)]=])
    c.flush()
    c.settle(100)
    assert.are.same({ false, "" }, c.lua([=[return { vim.api.nvim_win_is_valid(_G.closing), vim.v.errmsg }]=]))
    assert.is_nil(draft().text:find("F2 menu", 1, true))
  end)
  it("a scroll checks each chat for a permission wait once, however often its effects ask", function()
    start()
    tall()
    hold_redraws(true)
    keys("gg")
    c.lua([=[
      local effects = require("straps_eyecandy.effects")
      local session = require("straps_eyecandy.session")
      local attention = require("straps.attention")
      local of_draft, wait, building = effects.of_draft, attention.permission_wait, false
      _G.scans, _G.builds = 0, 0
      attention.permission_wait = function(...)
        if building then _G.scans = _G.scans + 1 end
        return wait(...)
      end
      effects.of_draft = function(buf, ...)
        _G.builds, building = _G.builds + 1, true
        for _ = 1, 3 do session.needs_permission(buf) end
        building = false
        return of_draft(buf, ...)
      end
      require("straps_eyecandy.config").values.keys = false]=])
    keys("G")
    assert.are.same({ 1, 1 }, c.lua([=[return { _G.builds, _G.scans }]=]))
  end)
  for name, call in pairs({
    ["all chats"] = [=[require("straps_eyecandy.headers").frames()]=],
    ["one chat"] = [=[require("straps_eyecandy.headers").frame(_G.s)]=],
  }) do
    it("a frame for " .. name .. " draws a header out of view whose content changed within 120 ms of its last build", function()
      start("tug")
      tall()
      hold_redraws(true)
      c.lua([=[_G.freeze(0)]=])
      frame()
      keys("gg")
      assert.is_true(c.lua([=[return vim.fn.line("w$") <= ...]=], draft().row))
      assert.is_nil(draft().text:find("◆", 1, true))
      c.lua([=[require("straps_eyecandy.session").needs_permission = function() return true end _G.freeze(60)]=])
      c.lua(call)
      assert(draft().text:find("◆", 1, true), draft().text)
    end)
  end
  it("a fast redraw builds a header out of view that core drew again after a text change", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    c.lua([=[_G.session_win = vim.api.nvim_get_current_win() vim.cmd("new")]=])
    c.settle(200)
    c.lua([=[vim.api.nvim_win_call(_G.session_win, function() vim.cmd("normal! gg") end)]=])
    c.settle(200)
    c.lua([=[_G.freeze(1000) require("straps.state").append(_G.s, "system", nil, "note") require("straps.ui").apply_render(_G.s)]=])
    assert.is_true(c.lua([=[return vim.api.nvim_get_current_buf() ~= _G.s and vim.fn.line("w$", _G.session_win) <= ...]=], draft().row))
    local before = draft().text
    fast_redraw(1500)
    assert(draft().text ~= before, before)
  end)
  it("an error while a pulled header out of view is built gives that header to core until the error ends", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    keys("gg")
    c.lua([=[
      local effects = require("straps_eyecandy.effects")
      local real = effects.of_draft
      effects.of_draft = function(...)
        if _G.failing then error("broken") end
        return real(...)
      end
      _G.failing = true]=])
    fast_redraw(200)
    assert.is_nil(draft().text:find("◆", 1, true))
    assert.is_nil(draft().groups:find("Eyecandy", 1, true))
    c.lua([=[_G.failing = false]=])
    fast_redraw(400)
    assert(draft().text:find("◆", 1, true), draft().text)
  end)
  it("the fast redraws go on when a header out of view starts to be pulled within 120 ms of its last build", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    frame()
    keys("gg")
    assert.is_false(fast_running())
    c.lua([=[
      local smooth = require("straps_eyecandy.ticker").smooth
      _G.fast_redraw = smooth.step
      smooth.step = function() end
      require("straps_eyecandy.session").needs_permission = function() return true end]=])
    fast_redraw(60)
    assert(draft().text:find("◆", 1, true), draft().text)
    assert.is_true(fast_running())
  end)
  it("a header on the line below the last displayed line is not built within 120 ms of its last build", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    hold_redraws()
    c.lua([=[vim.api.nvim_win_set_cursor(0, { ..., 0 })]=], draft().row)
    keys("zb")
    assert.are.equal(draft().row, c.lua([=[return vim.fn.line("w$")]=]))
    local before = draft().text
    fast_redraw(100)
    assert.are.equal(before, draft().text)
  end)
  it("fast redraws build a header that is out of view at most once in 120 ms", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("y")
    hold_redraws()
    keys("gg")
    fast_redraw(0)
    assert.are.same({ 0, 1 }, c.lua([=[
      local effects, built, counts = require("straps_eyecandy.effects"), 0, {}
      local real = effects.of_draft
      effects.of_draft = function(...) built = built + 1 return real(...) end
      for i, ms in ipairs({ 119, 120 }) do
        _G.freeze(ms)
        for _ = 1, 3 do _G.fast_redraw() end
        counts[i] = built
      end
      effects.of_draft = real
      return counts]=]))
  end)
  it("a header scrolled back into view before the knot's time ends shows the current frame", function()
    start("tug")
    tall()
    c.lua([=[_G.freeze(0)]=])
    ask()
    answer("y")
    hold_redraws()
    keys("gg")
    fast_redraw(390)
    fast_redraw(500)
    assert.is_nil(draft().text:find("⟦◆⟧", 1, true))
    keys("G")
    centered("⟦◆⟧")
  end)
end)

describe("sag", function()
  local function idle()
    c.lua([[local effects = require("straps_eyecandy.effects") effects.IDLE_MS, effects.SAG_MS = 100, 200 effects.start_idle(_G.s)]])
    c.settle(900)
  end
  it("droops when the draft is left empty, rests, and a letter pulls it tight", function()
    start("sag")
    assert.is_nil(draft().text:find("▁", 1, true))
    idle()
    assert(draft().text:find("▂▁", 1, true), draft().text)
    assert(draft().text:find("type your message here", 1, true))
    assert.is_false(c.lua([[return require("straps_eyecandy.ticker").running()]]))
    assert.are.equal(0, c.lua([[return require("straps_eyecandy.effects").idle_timers()]]))
    c.lua([[require("straps.ui").apply_render(_G.s)]])
    assert(draft().text:find("▁", 1, true))
    c.input("ix")
    vim.wait(120, function() return not draft().text:find("▁", 1, true) end, 5)
    assert.is_nil(draft().text:find("▁", 1, true))
  end)
  it("droops deepest in the middle, over eight seconds after thirty", function()
    start("sag")
    local times = c.lua([=[local effects = require("straps_eyecandy.effects") return { effects.IDLE_MS, effects.SAG_MS }]=])
    assert.are.same({ 30000, 8000 }, times)
    c.lua([=[_G.freeze(0) require("straps_eyecandy.effects").IDLE_MS = 50 require("straps_eyecandy.effects").start_idle(_G.s)]=])
    c.settle(300)
    at(4000)
    assert(draft().text:find("━▃", 1, true) and draft().text:find("▃▂", 1, true) and not draft().text:find("▁", 1, true), draft().text)
    at(8000)
    assert(draft().text:find("━▃", 1, true) and draft().text:find("▃▂", 1, true) and draft().text:find("▂▁", 1, true)
      and draft().text:find("▁▂", 1, true) and draft().text:find("▂▃", 1, true) and vim.endswith(draft().text, "━"), draft().text)
    assert.is_nil(draft().text:find("▁━", 1, true))
    assert.is_nil(draft().text:find("━▂", 1, true))
  end)
  local function toward_background()
    return c.lua([=[
      local highlights = require("straps_eyecandy.highlights")
      local mark = vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_create_namespace("straps_render"), 0, -1, { details = true })
      local cells = {}
      for _, chunk in ipairs(mark[#mark][4].virt_text) do
        for _, char in ipairs(vim.fn.split(chunk[1], "\\zs")) do cells[#cells + 1] = { char, chunk[2] } end
      end
      local _, bg = highlights.normal()
      local dimmed, wrong, depth = 0, {}, { ["▃"] = { 0, 0 }, ["▁"] = { 0, 0 } }
      for i, cell in ipairs(cells) do
        if cell[2]:find("Tint", 1, true) then
          local base = { highlights.channels(_G.quantized(highlights.fine_color("You", (i - 1) / (#cells - 1)))) }
          local back = { highlights.channels(bg) }
          local fg = { highlights.channels(vim.api.nvim_get_hl(0, { name = cell[2] }).fg) }
          local moved = 0
          for part = 1, 3 do
            local least, most = math.min(base[part], back[part]) - 4, math.max(base[part], back[part]) + 4
            if fg[part] < least or fg[part] > most then wrong[#wrong + 1] = { i, cell[1], fg, base } end
            moved = moved + math.abs(fg[part] - base[part])
          end
          if moved > 12 then dimmed = dimmed + 1 end
          if depth[cell[1]] then depth[cell[1]] = { depth[cell[1]][1] + moved, depth[cell[1]][2] + 1 } end
        elseif cell[1] == "▁" then
          wrong[#wrong + 1] = { i, cell[1], cell[2] }
        end
      end
      return { dimmed = dimmed, wrong = wrong, shallow = depth["▃"][1] / depth["▃"][2], deep = depth["▁"][1] / depth["▁"][2] }]=])
  end
  it("dims toward the middle, and takes the colors of a new colorscheme while it rests", function()
    start("sag")
    idle()
    local found = toward_background()
    assert(found.dimmed > 10 and #found.wrong == 0, vim.inspect(found))
    assert(found.deep > found.shallow * 1.5, vim.inspect(found))
    c.lua([=[vim.api.nvim_set_hl(0, "Normal", { fg = 0xffffff, bg = 0xc00000 }) vim.cmd("doautocmd ColorScheme")]=])
    c.settle(300)
    found = toward_background()
    assert(found.dimmed > 10 and #found.wrong == 0, vim.inspect(found))
  end)
  it("starts the moving colors again when they reach their limit, and keeps the colors on the screen", function()
    start("sag")
    idle()
    local before = draft()
    c.lua([=[
      local tint = require("straps_eyecandy.tint")
      tint.GROUPS = tint.count() + 3
      for i = 1, 3 do tint.group(i * 0x200000) end
      _G.was_full = tint.full()
      require("straps_eyecandy.headers").frame(_G.s)]=])
    local after = draft()
    local state = c.lua([=[local tint = require("straps_eyecandy.tint") return { _G.was_full, tint.full(), tint.count() < tint.GROUPS - 3 }]=])
    assert.are.same({ true, false, true }, state)
    assert.are.equal(before.text, after.text)
    assert(before.groups ~= after.groups)
    for i, cell in ipairs(after.cells) do assert.are.equal(before.cells[i].fg, cell.fg, i) end
    assert(#toward_background().wrong == 0)
  end)
  it("colors = false droops in shape only", function()
    start("sag", { colors = false })
    idle()
    assert(draft().text:find("━▃", 1, true) and draft().text:find("▃▂", 1, true) and draft().text:find("▂▁", 1, true), draft().text)
    assert.is_nil(draft().groups:find("Tint", 1, true))
  end)
  it("does not droop while the draft has text or a run is active", function()
    start("sag")
    c.input("ihello")
    idle()
    assert.is_nil(draft().text:find("▁", 1, true))
    c.lua([[_G.hold = true]])
    c.input("<C-s>")
    c.settle(300)
    c.lua([[require("straps.state").append(_G.s, "assistant", nil, "answer")]])
    c.settle(700)
    idle()
    assert.is_nil(draft().text:find("▁", 1, true))
  end)
  it("starts waiting when a chat opens and stops when it is hidden", function()
    start("sag")
    assert.are.equal(1, c.lua([[return require("straps_eyecandy.effects").idle_timers()]]))
    c.lua([[vim.bo[_G.s].bufhidden = "hide" vim.cmd("enew!")]])
    assert.are.equal(0, c.lua([[return require("straps_eyecandy.effects").idle_timers()]]))
  end)
end)

describe("gradient", function()
  it("gives every strap cell its own step on Cinch's header, on yours and in the tug of war", function()
    start("tug")
    turn()
    local header = cinch()
    local seen, straps = {}, 0
    for _, cell in ipairs(header.cells) do
      if cell.char == "═" then
        straps = straps + 1
        seen[cell.group] = true
      end
    end
    assert(straps > 30 and straps == vim.tbl_count(seen), vim.inspect({ straps, seen }))
    assert.are.equal("StrapsEyecandyCinchFine1", header.cells[1].group)
    assert.are.equal("StrapsEyecandyCinchFine80", header.cells[52].group)
    local yours = vim.tbl_filter(function(mark) return vim.startswith(mark.text, "━") end, marks())[1]
    assert.are.equal("StrapsEyecandyYouFine1", yours.cells[1].group)
    assert.are.equal("StrapsEyecandyYouFine80", yours.cells[52].group)
    c.lua([=[require("straps_eyecandy.session").needs_permission = function() return true end _G.freeze(0)]=])
    frame()
    local pulled, groups = draft(), {}
    assert(pulled.text:find("◆", 1, true), pulled.text)
    for _, cell in ipairs(pulled.cells) do
      if cell.char == "━" or cell.char == "═" then groups[#groups + 1] = cell.group end
    end
    assert.are.equal("StrapsEyecandyYouFine1", groups[1])
    assert.are.equal("StrapsEyecandyCinchFine80", groups[#groups])
    assert.are.equal(#groups, vim.tbl_count(vim.iter(groups):fold({}, function(set, group) set[group] = true return set end)))
  end)
end)

describe("overlap", function()
  it("picks at random and keeps the pick while the set is unchanged", function()
    start(nil)
    run()
    c.lua([[local child = require("straps.state").new_session({})
      vim.b[child].straps_parent = _G.s
      local loop = require("straps.loop")
      local real = loop.running_sessions
      loop.running_sessions = function() local list = real() list[#list + 1] = child return list end
      _G.freeze(0) _G.add("a", "bash")
      require("straps_eyecandy.effects").choose = function(names)
      _G.rolls = (_G.rolls or 0) + 1
      return names[_G.rolls % #names + 1] end]])
    c.settle(200)
    at(0)
    local seen = {}
    for i = 1, 14 do
      at(i % 2 == 0 and 0 or 20000)
      c.lua([=[require("straps_eyecandy.effects").run_started(_G.s) require("straps_eyecandy.effects").forget(_G.s)]=])
      at(i * 100000)
      at(i * 100000 + 20000)
      if cinch().text:find("≈", 1, true) then seen.strain = true end
      if cinch().text:find("─", 1, true) then seen.braid = true end
    end
    assert.are.same({ strain = true, braid = true }, seen)
    local rolls, text = c.lua([[return _G.rolls]]), cinch().text
    c.lua([[for _ = 1, 50 do require("straps.ui").apply_render(_G.s) require("straps_eyecandy.headers").frame(_G.s) end]])
    assert.are.equal(rolls, c.lua([[return _G.rolls]]))
    assert.are.equal(text, cinch().text)
  end)
  it("the shipped choice uses every name", function()
    start(nil)
    assert.are.equal(3, c.lua([[
      package.loaded["straps_eyecandy.effects"] = nil
      local effects, seen = require("straps_eyecandy.effects"), {}
      for _ = 1, 200 do seen[effects.choose({ "a", "b", "c" })] = true end
      return vim.tbl_count(seen)
    ]]))
  end)
end)

describe("limits", function()
  it("damaged tool ids do not remove the headers", function()
    start()
    turn()
    c.lua([=[local state = require("straps.state")
      for _, id in ipairs({ 1, "a", vim.NIL }) do state.append(_G.s, "tool_use", { id = id, name = "bash" }, "{}") end
      require("straps.ui").apply_render(_G.s)]=])
    c.settle(200)
    assert(cinch())
  end)
  it("a frame checks each chat for a permission wait once, however often its effects ask", function()
    start()
    turn({ "a1", "bash" })
    local out = c.lua([=[
      for i = 1, 20 do
        vim.cmd("tabnew") vim.cmd("Straps") vim.b.straps_parent = _G.s vim.cmd("tabclose")
      end
      local attention = require("straps.attention")
      local wait = attention.permission_wait
      local calls = 0
      attention.permission_wait = function() calls = calls + 1 return false end
      local effects = require("straps_eyecandy.effects")
      local step = effects.advance
      local session = require("straps_eyecandy.session")
      local framed = 0
      effects.advance = function(buf, ...) framed = framed + 1 for _ = 1, 3 do session.needs_permission(buf) end return step(buf, ...) end
      require("straps_eyecandy.headers").frame(_G.s)
      effects.advance = step
      attention.permission_wait = wait
      return { calls = calls, framed = framed, value = session.within_frame(function() return 42 end) }
    ]=])
    assert(out.framed > 0)
    assert(out.calls <= 30, tostring(out.calls))
    assert.are.equal(42, out.value)
  end)
  it("a frame redraws only the newest Cinch header and the draft", function()
    start()
    for i = 1, 5 do turn({ "a" .. i, "bash", "ok", true }) end
    assert.are.equal(1, c.lua([=[
      local effects, drawn = require("straps_eyecandy.effects"), 0
      local real = effects.of_header
      effects.of_header = function(...) drawn = drawn + 1 return real(...) end
      require("straps_eyecandy.headers").frame(_G.s)
      return drawn]=]))
  end)
  it("a frame writes a header only when its content changed, and a full redraw writes every header", function()
    start("tug")
    turn({ "a", "bash", "ok" })
    c.lua([=[_G.freeze(0)]=])
    frame()
    local function writes(frames, every, all)
      return c.lua([=[
        local frames, every, all = ...
        local headers = require("straps_eyecandy.headers")
        local ns, set, written = vim.api.nvim_create_namespace("straps_render"), vim.api.nvim_buf_set_extmark, 0
        vim.api.nvim_buf_set_extmark = function(buf, id, row, col, opts)
          if id == ns and opts.virt_text then written = written + 1 end
          return set(buf, id, row, col, opts)
        end
        for _ = 1, frames do
          if all then headers.frames(every) else headers.frame(_G.s, every) end
        end
        vim.api.nvim_buf_set_extmark = set
        return written]=], frames, every or false, all or false)
    end
    assert.are.equal(0, writes(5))
    c.lua([=[require("straps_eyecandy.session").needs_permission = function() return true end]=])
    assert.are.equal(1, writes(1))
    assert(draft().text:find("◆", 1, true), draft().text)
    assert.are.equal(0, writes(5))
    assert.are.equal(2, writes(1, true))
    assert.are.equal(0, writes(5, false, true))
    assert.are.equal(2, writes(1, true, true))
  end)
  it("a frame after keys are turned off takes the menu key out of the draft header", function()
    start()
    turn()
    assert(draft().text:find("type your message here · F2 menu", 1, true), draft().text)
    c.lua([=[require("straps_eyecandy.config").values.keys = false]=])
    frame()
    assert(draft().text:find("type your message here", 1, true), draft().text)
    assert.is_nil(draft().text:find("F2 menu", 1, true))
  end)
  it("a frame after headers are turned off gives the header back to core", function()
    start()
    turn({ "a", "bash", "ok" })
    assert(cinch())
    c.lua([=[require("straps_eyecandy.config").values.headers = false]=])
    frame()
    assert.is_nil(cinch())
  end)
  it("an error while a header is built does not keep the header from the next frame", function()
    start()
    turn({ "a", "bash", "ok" })
    c.lua([=[
      local effects = require("straps_eyecandy.effects")
      local real = effects.of_header
      _G.failures = 1
      effects.of_header = function(...)
        if _G.failures > 0 then
          _G.failures = _G.failures - 1
          error("broken")
        end
        return real(...)
      end]=])
    frame()
    assert(cinch() and cinch().text:find("╪", 1, true), vim.inspect(marks()))
    c.lua([=[_G.failures = math.huge]=])
    frame()
    assert.is_nil(cinch())
    c.lua([=[_G.failures = 0]=])
    frame()
    assert(cinch() and cinch().text:find("╪", 1, true), vim.inspect(marks()))
  end)
  it("setup during a run restarts the mark after it was turned off", function()
    start()
    run()
    c.lua([=[require("straps_eyecandy").setup({ home = false, animate = false })]=])
    c.settle(300)
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").running()]=]))
    c.lua([=[require("straps_eyecandy").setup({ home = false, headers = false })]=])
    assert.is_true(c.lua([=[return require("straps_eyecandy.ticker").running()]=]))
  end)
  for name, opts in pairs({ animate = { animate = false }, headers = { headers = false } }) do
    it(name .. " = false runs no ticker, and only animate = false still shows results", function()
      start("strain", vim.tbl_extend("force", opts, { statusline = false }))
      turn({ "a", "bash", "ok", true })
      local shown = #vim.tbl_filter(function(mark) return mark.text:find("╳", 1, true) ~= nil end, marks())
      assert.are.equal(name == "animate" and 1 or 0, shown)
      run()
      assert.is_false(c.lua([[return require("straps_eyecandy.ticker").running()]]))
    end)
  end
  it("the ticker runs with the statusline off and stops after the run", function()
    start(nil, { statusline = false })
    run()
    assert.is_true(c.lua([[return require("straps_eyecandy.ticker").running()]]))
    finish()
    c.settle(1300)
    assert.is_false(c.lua([[return require("straps_eyecandy.ticker").running()]]))
  end)
  it("frames change no text, no tick and no modified flag", function()
    start("strain")
    run()
    c.lua([[_G.add("a", "bash")]])
    c.settle(200)
    assert.is_true(c.lua([[
      local function now()
        return { vim.api.nvim_buf_get_lines(_G.s, 0, -1, false), vim.b[_G.s].changedtick, vim.bo[_G.s].modified }
      end
      local before = now()
      for i = 1, 20 do _G.freeze(i * 4000) require("straps_eyecandy.headers").frame(_G.s) end
      return vim.deep_equal(before, now())
    ]]))
  end)
  it("streaming while frames run moves no header to another line", function()
    start("strain")
    run()
    c.lua([[
      _G.count = 0
      local timer = vim.uv.new_timer()
      timer:start(0, 15, vim.schedule_wrap(function()
        _G.count = _G.count + 1
        if _G.count > 50 then return timer:is_closing() or timer:close() end
        local line = require("straps.state").transcript_end(_G.s)
        vim.api.nvim_buf_set_lines(_G.s, line, line, false, { "streamed" })
        require("straps_eyecandy.headers").frame(_G.s)
        local ns = vim.api.nvim_create_namespace("straps_render")
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(_G.s, ns, 0, -1, { details = true, type = "virt_text" })) do
          local text = vim.api.nvim_buf_get_lines(_G.s, mark[2], mark[2] + 1, false)[1]
          if not vim.startswith(text, "%%[straps:") then _G.stray = text end
        end
      end))
    ]])
    c.settle(1500)
    assert(c.lua([[return _G.count]]) > 50)
    assert.is_nil(c.lua([[return _G.stray]]))
  end)
  it("a narrow window still shows a failure inside its width", function()
    start(nil, nil, { 120, 24 })
    turn({ "a", "bash", "ok", true })
    c.lua([[vim.cmd("vnew") vim.cmd("wincmd p") vim.cmd("vertical resize 40")]])
    c.settle(200)
    local before = assert(cinch().text:match("^(.-)╳"), cinch().text)
    assert(vim.fn.strdisplaywidth(before) < 36, cinch().text)
    assert(c.see("╳"))
  end)
  it("a narrow window counts the failures that a wide one shows one by one", function()
    start(nil, nil, { 120, 24 })
    local calls = {}
    for i = 1, 7 do calls[i] = { "a" .. i, "bash", "ok", true } end
    turn(unpack(calls))
    assert.are.equal(7, count(cinch().text, "╳  ╳"))
    c.lua([[vim.cmd("vnew") vim.cmd("wincmd p") vim.cmd("vertical resize 40")]])
    c.settle(200)
    assert(c.see("═╳7═"), table.concat(c.screen(), "\n"))
  end)
  local function seven_failures_in_two_tabs()
    start(nil, nil, { 120, 24 })
    local calls = {}
    for i = 1, 7 do calls[i] = { "a" .. i, "bash", "ok", true } end
    turn(unpack(calls))
    c.lua([[_G.near = vim.api.nvim_get_current_win()
      vim.cmd("tab split") vim.cmd("vnew") vim.cmd("wincmd p") vim.cmd("vertical resize 40")
      _G.far = vim.api.nvim_get_current_win()]])
    c.settle(200)
  end
  it("fits headers to the current tab's windows and reads no window of another tab", function()
    seven_failures_in_two_tabs()
    assert(cinch().text:find("═╳7═", 1, true), cinch().text)
    c.lua([[vim.cmd("tabprevious")]])
    c.settle(200)
    frame()
    local out = c.lua([[
      local read, real = {}, vim.fn.getwininfo
      rawset(vim.fn, "getwininfo", function(win, ...)
        if debug.getinfo(2, "S").short_src:find("headers.lua$") then read[#read + 1] = win end
        return real(win, ...)
      end)
      for _ = 1, 5 do require("straps_eyecandy.headers").frame(_G.s) end
      rawset(vim.fn, "getwininfo", real)
      return { read = read, near = _G.near, far = vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(_G.far)) }
    ]])
    assert(vim.tbl_contains(out.read, out.near), vim.inspect(out))
    for _, win in ipairs(out.far) do assert(not vim.tbl_contains(out.read, win), vim.inspect(out)) end
    assert.are.equal(7, count(cinch().text, "╳  ╳"))
    c.lua([[vim.cmd("tabnext")]])
    c.settle(200)
    assert(cinch().text:find("═╳7═", 1, true), cinch().text)
  end)
  it("keeps the current tab's fit when a window of another tab shows the session again", function()
    seven_failures_in_two_tabs()
    c.lua([[vim.cmd("tabprevious")]])
    c.settle(200)
    assert.are.equal(7, count(cinch().text, "╳  ╳"))
    local at_once = c.lua([[
      local win = vim.api.nvim_open_win(_G.s, false, { split = "below", win = _G.far })
      vim.api.nvim_win_call(win, function() require("straps.ui").show_session(_G.s, "none", { keep_unmodified = true }) end)
      local found
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_create_namespace("straps_render"), 0, -1, { details = true })) do
        local text = ""
        for _, chunk in ipairs(mark[4].virt_text or {}) do text = text .. chunk[1] end
        if text:find("⟦ Cinch", 1, true) and text:find("^═") then found = text end
      end
      return found
    ]])
    assert.are.equal(7, count(at_once, "╳  ╳"))
    c.settle(200)
    assert.are.equal(7, count(cinch().text, "╳  ╳"))
  end)
  it("draws headers after the tab it fitted them to closes without TabEnter", function()
    seven_failures_in_two_tabs()
    c.lua([[vim.cmd("noautocmd tabclose") require("straps.ui").apply_render(_G.s)]])
    assert.are.equal(7, count(assert(cinch(), vim.inspect(marks())).text, "╳  ╳"))
  end)
  it("shows the whole failure count beside core's run statistics at every width", function()
    start(nil, nil, { 120, 24 })
    local calls = {}
    for i = 1, 12 do calls[i] = { "a" .. i, "bash", "ok", true } end
    turn(unpack(calls))
    c.lua([[require("straps.ui").record_turn_stats(_G.s, "a1", 75000, 12300) require("straps.ui").apply_render(_G.s)
      vim.cmd("rightbelow vnew") vim.cmd("wincmd p")]])
    for _, width in ipairs({ 45, 34, 33, 30, 20, 16, 14 }) do
      c.lua([[vim.cmd("vertical resize " .. ...)]], width)
      c.settle(120)
      local row = assert(c.find("Cinch"), width)
      local line = vim.fn.strcharpart(c.screen()[row], 0, width)
      assert.are.equal("12", line:match("═╳(%d+)"), width .. ": " .. line)
      assert.are.equal(width >= 34, line:find("75s", 1, true) ~= nil, width .. ": " .. line)
    end
  end)
  it("keeps each header's own color and the draft's hint in a narrow window without failures", function()
    start(nil, nil, { 120, 24 })
    turn({ "a", "bash", "ok" })
    c.lua([[vim.cmd("rightbelow vnew") vim.cmd("wincmd p") vim.cmd("vertical resize 12")]])
    c.settle(150)
    for _, header in ipairs({ cinch(), draft() }) do assert.is_nil(header.groups:find("Heat", 1, true), header.groups) end
    assert(draft().text:find("type your message here", 1, true), draft().text)
  end)
  it("movement needs 52 columns of text in the narrowest window of the current tab", function()
    start("strain", nil, { 140, 24 })
    run()
    c.lua([=[_G.freeze(0) _G.add("a", "bash")]=])
    c.settle(200)
    at(0)
    at(20000)
    local function strained()
      c.settle(200)
      return #vim.tbl_filter(function(mark) return mark.text:find("≈", 1, true) ~= nil end, marks())
    end
    c.lua([=[vim.cmd("vsplit") vim.wo.number = false vim.cmd("vertical resize 52")]=])
    assert.are.equal(1, strained())
    c.lua([=[vim.cmd("vertical resize 51")]=])
    assert.are.equal(0, strained())
    c.lua([=[vim.cmd("vertical resize 52")]=])
    assert.are.equal(1, strained())
    c.lua([=[vim.wo.number = true]=])
    assert.are.equal(0, strained())
  end)
  it("the draft header fills a wide window up to 80 cells", function()
    start("sag", nil, { 70, 24 })
    assert.are.equal(70, vim.fn.strdisplaywidth(draft().text))
    c.lua([[vim.o.columns = 120]])
    c.settle(200)
    assert.are.equal(80, vim.fn.strdisplaywidth(draft().text))
  end)
  it("a stale effect is gone when a hidden chat returns", function()
    start("tug")
    request()
    assert(draft().text:find("◆", 1, true))
    c.lua([[vim.bo[_G.s].bufhidden = "hide" vim.cmd("enew!")
      require("straps_eyecandy.session").needs_permission = function() return false end
      vim.cmd("buffer " .. _G.s)]])
    c.settle(200)
    assert.is_nil(draft().text:find("◆", 1, true))
  end)
end)
