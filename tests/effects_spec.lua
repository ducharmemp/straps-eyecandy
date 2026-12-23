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
        local text, groups = "", {}
        for _, chunk in ipairs(mark[4].virt_text) do
          text = text .. chunk[1]
          groups[#groups + 1] = chunk[2]
        end
        out[#out + 1] = { text = text, row = mark[2], groups = table.concat(groups, " ") }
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
local function request()
  c.lua([[require("straps.dock").defer(_G.s, { mode = "deferred", present = function() end, done = function() end,
    spec = { name = "bash", target = "SENTINEL", title = "SENTINEL", preview = "SENTINEL",
      choices = { { key = "y", label = "yes", index = 1 } } } })]])
  c.settle(200)
  frame()
end
after_each(function() c.stop() end)

describe("result marks", function()
  it("adds a notch per finished call and keeps the notches", function()
    start()
    turn({ "a", "bash", "ok" }, { "b", "bash", "ok" }, { "d", "bash" })
    assert.are.equal(2, count(cinch().text, "╪"))
    assert(cinch().text:find("⟧", 1, true))
  end)
  it("is unbuckled during a run and flashes when the run ends", function()
    start()
    run()
    assert.is_nil(cinch().text:find("⟧", 1, true))
    c.lua([[_G.freeze(1000)]])
    finish()
    c.settle(300)
    assert(cinch().text:find("⟧", 1, true))
    assert(vim.endswith(cinch().groups, "Cinch1"), cinch().groups)
    assert(cinch().groups:find("Working", 1, true))
    at(1700)
    assert.is_nil(cinch().groups:find("Working", 1, true))
    assert(vim.endswith(cinch().groups, "Cinch8"), cinch().groups)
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
    assert(cinch().groups:find("Working", 1, true))
    vim.wait(3000, function() return cinch().groups:find("Working", 1, true) == nil end, 100)
    assert.is_nil(cinch().groups:find("Working", 1, true))
    assert.is_false(c.lua([=[return require("straps_eyecandy.ticker").running()]=]))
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
  local function thinking()
    start("slack")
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
    at(80)
    local low = cinch().text
    assert(low:find("▁", 1, true) and not low:find("▔", 1, true), low)
    at(600)
    assert(not slack(cinch().text), cinch().text)
    c.settle(200)
    assert.is_false(smooth())
  end)
  it("a tool call also pulls it tight", function()
    thinking()
    c.lua([=[_G.add("a", "bash")]=])
    c.settle(150)
    at(600)
    assert(not slack(cinch().text), cinch().text)
  end)
  it("stopping while Cinch thinks leaves the strap tight", function()
    thinking()
    c.lua([=[require("straps.loop").stop(_G.s)]=])
    c.settle(400)
    at(700)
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
  it("stays tight while one of two parallel calls is still open", function()
    thinking()
    c.lua([=[_G.add("p", "read_file") _G.add("q", "read_file") _G.add("p", "read_file", "only")]=])
    c.settle(200)
    at(600)
    assert(not slack(cinch().text), cinch().text)
    c.lua([=[_G.add("q", "read_file", "only")]=])
    c.settle(200)
    at(1200)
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
  it("starts after five seconds without a result, grows, and ends with the result", function()
    start("strain")
    run()
    c.lua([[_G.freeze(0) _G.add("a", "bash")]])
    c.settle(200)
    at(4900)
    assert.are.equal(0, count(cinch().text, "≈"))
    at(6000)
    local early = count(cinch().text, "≈")
    assert(early > 0 and cinch().groups:find("Heat1", 1, true), cinch().groups)
    at(31000)
    assert(count(cinch().text, "≈") > early and cinch().groups:find("Heat8", 1, true), cinch().text)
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
    assert.is_nil(cinches[1].groups:find("Working", 1, true))
    assert(cinches[2].groups:find("Working", 1, true))
  end)
end)

describe("braid", function()
  it("has one hue per running subagent and ends with them", function()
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
    assert(first.groups:find("ToolRead", 1, true) and first.groups:find("ToolEdit", 1, true))
    assert.is_nil(first.groups:find("ToolAgent", 1, true))
    at(240)
    assert(first.text ~= cinch().text)
    assert.are.equal(52, vim.fn.strdisplaywidth(first.text))
    c.lua([[_G.kids = {} vim.api.nvim_exec_autocmds("User", { pattern = "StrapsStatusChanged", data = { bufnr = _G.s } })]])
    assert.is_nil(cinch().text:find("╳", 1, true))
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
    assert(draft().text:find("━▂", 1, true) and not draft().text:find("▁", 1, true), draft().text)
    at(8000)
    assert(draft().text:find("━▂", 1, true) and draft().text:find("▂▁", 1, true) and draft().text:find("▁▂", 1, true)
      and vim.endswith(draft().text, "━"), draft().text)
    assert.is_nil(draft().text:find("▁━", 1, true))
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
  it("movement needs 52 columns of text in the narrowest window", function()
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
