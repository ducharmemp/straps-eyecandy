local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function start(size, opts)
  c = H.child(vim.tbl_extend("force", { home = false, critter = true }, opts or {}), size or { 100, 40 })
  c.lua([[
    _G.state = require("straps.state")
    _G.critter = require("straps_eyecandy.critter")
    _G.critter.now = function() return _G.clock end
    require("straps_eyecandy.critter_scenes").chance = function() return false end
    _G.clock = 0
    _G.busy = false
    local loop = require("straps.loop")
    local running, sessions = loop.running, loop.running_sessions
    loop.running = function(buf) return _G.busy and buf == _G.s or running(buf) end
    loop.running_sessions = function() return vim.list_extend(_G.busy and { _G.s } or {}, _G.kids or sessions()) end
    _G.use = function(id, name) _G.state.append(_G.s, "tool_use", { id = id, name = name }, "{}") end
    _G.done = function(id, failed) _G.state.append(_G.s, "tool_result", { id = id, is_error = failed or false }, "out") end
    _G.say = function(kind, text) _G.state.append(_G.s, kind, nil, text) end
  ]])
  c.session()
end
local function step(ms, times)
  for _ = 1, times or 1 do
    c.lua([[_G.clock = _G.clock + ... require("straps_eyecandy.critter_view").forget() _G.critter.frame()]], ms)
  end
end
local function settle() step(200, 40) end
local function sprites()
  local out = {}
  for _, sprite in ipairs(c.lua([[return _G.critter.sprites()]])) do out[sprite.key] = sprite end
  return out
end
local function main() return sprites().main end
local function row_of(text) return (assert(c.find(text), "not on screen: " .. text .. "\n" .. table.concat(c.screen(), "\n"))) end
local function talk()
  c.lua([[_G.say("user", "question") _G.say("assistant", "answer")]])
  c.settle(150)
end
local function covered(advance)
  return c.lua([[
    if ... then _G.clock = _G.clock + ... require("straps_eyecandy.critter_view").forget() _G.critter.frame() end
    vim.cmd("redraw")
    local ns = vim.api.nvim_get_namespaces().straps_eyecandy_critter
    local sprites, bad = _G.critter.sprites(), {}
    for i, one in ipairs(sprites) do
      for j = i + 1, #sprites do
        local two = sprites[j]
        if one.row == two.row and one.col < two.col + two.width and two.col < one.col + one.width then bad[#bad + 1] = "sprites touch" end
      end
    end
    for _, one in ipairs(sprites) do
      if vim.fn.screenstring(one.row, one.col) == " " or vim.fn.screenstring(one.row, one.col + one.width - 1) == "" then
        bad[#bad + 1] = one.name .. " is not where it says"
      end
    end
    local marks = vim.api.nvim_buf_get_extmarks(_G.s, ns, 0, -1, { details = true })
    vim.api.nvim_buf_clear_namespace(_G.s, ns, 0, -1)
    vim.cmd("redraw")
    for _, one in ipairs(sprites) do
      local text = ""
      for col = one.col, one.col + one.width - 1 do text = text .. vim.fn.screenstring(one.row, col) end
      if text:find("%S") then bad[#bad + 1] = one.name .. " over " .. text end
    end
    for _, mark in ipairs(marks) do
      local how = mark[4]
      vim.api.nvim_buf_set_extmark(_G.s, ns, mark[2], mark[3], { id = mark[1], virt_text = how.virt_text, virt_text_win_col = how.virt_text_win_col,
        hl_mode = how.hl_mode, priority = how.priority })
    end
    return bad]], advance)
end
after_each(function() c.stop() end)

describe("Cinch antics", function()
  local function ready()
    start({ 140, 40 })
    talk()
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function() return true end]])
    step(33, 45)
  end
  local function frame(ms)
    return c.lua([[
      local target = _G.clock + ...
      while _G.clock + 33 < target do
        _G.clock = _G.clock + 33
        _G.critter.frame()
      end
      _G.clock = target
      _G.critter.frame()
      vim.cmd("redraw")
      local out = {}
      for _, sprite in ipairs(_G.critter.sprites()) do
        local text = ""
        for x = sprite.col, sprite.col + sprite.width - 1 do text = text .. vim.fn.screenstring(sprite.row, x) end
        out[sprite.key] = text
      end
      local ns = vim.api.nvim_get_namespaces().straps_eyecandy_critter
      out.marks = #vim.api.nvim_buf_get_extmarks(_G.s, ns, 0, -1, {})
      return out]], ms)
  end
  local function finish()
    c.lua([[_G.busy = false vim.b[_G.s].straps_run_reason = "ok"]])
    frame(0)
  end
  it("starts a successful retry with a cautious smile before cheering", function()
    ready()
    c.lua([[_G.busy = true
      for i, tool in ipairs({ "bash", "read_file", "bash" }) do _G.use(tostring(i), tool) _G.done(tostring(i), true) end]])
    frame(0)
    c.lua([[_G.use("ok", "bash") _G.done("ok")]])
    frame(500)
    c.lua([[_G.use("read", "read_file") _G.done("read")]])
    frame(0)
    local sewing, smile, still, cheer = frame(500), frame(200), frame(550), frame(150)
    local after = frame(700)
    assert.are.same({ false, "⟦·ᴗ·⟧", "⟦·ᴗ·⟧", true, "⟦•╸•══⟧" },
      { sewing.main == "⟦·ᴗ·⟧", smile.main, still.main, cheer.main:find("⟦^╹^⟧", 1, true) ~= nil, after.main })
  end)
  it("skids before reversing motion at speed", function()
    ready()
    c.lua([[require("straps_eyecandy.critter_scenes").pose = function(_, _, spot) spot.x = _G.target end _G.target = 20]])
    frame(264)
    local before = main().col
    c.lua([[_G.target = 80]])
    local slide = frame(99)
    local drift = main().col - before
    frame(330)
    assert.are.same({ "⟦═•╸•⟧╶", -2, true }, { slide.main, drift, main().col > before })
  end)
  it("pants and wipes its brow after second wind motion", function()
    ready()
    c.lua([[require("straps_eyecandy.critter_scenes").pose = function(_, _, spot) spot.x = 9 end]])
    local poses = {}
    for _ = 1, 140 do
      local face = frame(33).main
      if poses[#poses] and poses[#poses].face == face then
        poses[#poses].ms = poses[#poses].ms + 33
      elseif #poses > 0 or face == "⟦>╻<⟧" then
        poses[#poses + 1] = { face = face, ms = 33 }
      end
    end
    for i, want in ipairs({ { "⟦>╻<⟧", 360 }, { "⟦-°-⟧", 360 }, { "⟦>╻<⟧", 360 }, { "⟦-°-⟧", 360 }, { "⟦-╹-⟧╯", 720 } }) do
      assert.is_true(poses[i].face == want[1] and math.abs(poses[i].ms - want[2]) <= 33, vim.inspect(poses))
    end
  end)
  it("shows second wind motion on the way to a tool", function()
    ready()
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function(n) return n == 12 end
      _G.busy = true _G.use("a", "bash")]])
    c.settle(150)
    local sweat = false
    for _ = 1, 80 do
      local text = frame(33).main
      if text == "⟦>╻<⟧˙" then sweat = true end
    end
    assert.is_true(sweat)
  end)
  for _, mode in ipairs({ "tired", "skip", "short", "interrupt" }) do
    it("times second wind motion: " .. mode, function()
      ready()
      local result = c.lua([[
        local mode = ...
        local scenes = require("straps_eyecandy.critter_scenes")
        local rolls, swept, cols = 0, {}, {}
        scenes.chance = function(n)
          if n == 12 then rolls = rolls + 1 return mode ~= "skip" end
          return false
        end
        local target = mode == "short" and 45 or 9
        local pose = scenes.pose
        scenes.pose = function(memory, view, spot, t, sleep)
          spot.x = target
          if mode == "interrupt" and #cols >= 16 then
            spot.name, memory.scene.pile, memory.scene.toss = "work", t, nil
            pose(memory, view, spot, t, sleep)
          end
        end
        local interrupted = false
        for i = 1, 60 do
          _G.clock = _G.clock + 33
          _G.critter.frame()
          local ns = vim.api.nvim_get_namespaces().straps_eyecandy_critter
          local mark = vim.api.nvim_buf_get_extmarks(_G.s, ns, 0, -1, {details = true})[1]
          local text = mark[4].virt_text[1][1]
          cols[i] = mark[4].virt_text_win_col
          if text == "⟦>╻<⟧˙" or text == "⟦-╻-⟧;" then swept[text] = true end
          if i == 17 then interrupted = text == "⟦•╸•⟧▤" end
        end
        return { rolls, vim.tbl_count(swept), interrupted, cols[1] - cols[6], cols[16] - cols[21], cols[34] - cols[39], cols[60] }]], mode)
      local expected = {
        tired = { 1, 2, false, 12, 4, 12, 8 }, skip = { 1, 0, false, 12, 12, 0, 8 },
        short = { 0, 0, false, 12, 0, 0, 44 }, interrupt = { 1, 2, true, 12, 12, 0, 8 },
      }
      assert.are.same(expected[mode], result)
    end)
  end
  for _, tool in ipairs({ "edit_file", "bash" }) do
    it("keeps celebration motion continuous after " .. tool, function()
      ready()
      c.lua([[_G.busy = true _G.use("a", ...)]], tool)
      frame(0)
      c.lua([[_G.done("a")]])
      frame(1500)
      finish()
      local travel = c.lua([[
        local elapsed, previous, origin, far, jump = 0, nil, nil, 0, 0
        repeat
          local delay = _G.critter.frame()
          for _, sprite in ipairs(_G.critter.sprites()) do
            if sprite.key == "main" and elapsed >= 1960 then
              origin = origin or sprite.col
              far = math.max(far, origin - sprite.col)
              jump = math.max(jump, math.abs(sprite.col - (previous or sprite.col)))
              previous = sprite.col
            end
          end
          _G.clock, elapsed = _G.clock + delay, elapsed + delay
        until elapsed > 6100
        return { jump, far, previous - origin }]])
      assert.is_true(travel[1] <= 3 and travel[2] >= 8 and travel[3] == 1, vim.inspect(travel))
    end)
  end
  it("spaces resting blinks apart between bouts of motion", function()
    ready()
    local blinks = 0
    for _ = 1, 20 do if frame(180).main == "⟦-╸-⟧" then blinks = blinks + 1 end end
    assert.are.equal(1, blinks)
  end)
  it("chases an edit spark after cheering and clears the prop on interruption", function()
    ready()
    c.lua([[_G.busy = true _G.use("e", "edit_file")]])
    frame(0)
    c.lua([[_G.done("e")]])
    finish()
    local first = frame(2200)
    local bad = covered()
    local pounce, catch = frame(1080), frame(2200)
    c.lua([[_G.busy = true _G.use("again", "edit_file")]])
    frame(0)
    c.lua([[_G.done("again")]])
    finish()
    local chasing = frame(2200)
    c.lua([[_G.busy = true]])
    local next_run = frame(0)
    assert.are.same({ "✦", {}, "⟦>╸<══⟧", "⟦^╹^⟧✦", "✦", 1, "think" },
      { first.prop, bad, pounce.main, catch.main, chasing.prop, next_run.marks, main().name })
  end)
  it("swings while thinking and skids after success", function()
    ready()
    c.lua([[_G.busy = true]])
    frame(0)
    local swing = frame(6300)
    finish()
    local dash, skid, walk = frame(2200), frame(1050), frame(400)
    assert.are.same({ "╱⟦°╻°⟧", "⟦•╺══•⟧", "╴⟦>╻<⟧", "⟦•╺•⟧" }, { swing.main, dash.main, skid.main, walk.main })
  end)
  it("times consecutive commands separately and tosses the pile on drain", function()
    ready()
    c.lua([[_G.busy = true _G.use("a", "bash")]])
    frame(0)
    frame(2000)
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return true end]])
    frame(0)
    frame(11000)
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return false end]])
    frame(0)
    local cast, catch = frame(8100), frame(3400)
    c.lua([[_G.done("a") _G.use("b", "bash")]])
    frame(0)
    local fresh = frame(2000)
    c.lua([[_G.use("c", "bash")]])
    frame(0)
    local pile = frame(2200)
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return true end]])
    frame(100)
    c.lua([[_G.done("b") require("straps_eyecandy.session").needs_permission = function() return false end]])
    frame(100)
    frame(2000)
    c.lua([[_G.done("c")]])
    frame(0)
    local toss = frame(800)
    c.lua([[_G.use("d", "bash") _G.use("e", "bash")]])
    frame(0)
    c.lua([[_G.done("d") _G.done("e") _G.use("f", "bash")]])
    frame(0)
    frame(2000)
    local replacement = frame(9000)
    assert.are.same({ "⟦•╸•⟧╱─┐", "⟦^╹^⟧╯;", true, "▤▤⟦• •⟧▤▤", "▤ ˙ ▤", "⟦•╸•⟧╱─┐" },
      { cast.main, catch.main, fresh.main:find("⟦•╺•⟧", 1, true) ~= nil, pile.main, toss.prop, replacement.main })
  end)
  it("keeps the semicolon when work interrupts the walk to a nest", function()
    ready()
    frame(23990 - c.lua([[return _G.clock]]))
    c.lua([[local scenes = require("straps_eyecandy.critter_scenes")
      local pose = scenes.pose
      scenes.pose = function(memory, view, spot, t, sleep)
        pose(memory, view, spot, t, sleep)
        if spot and spot.on_draw then
          _G.destination = spot.lnum
          spot.lnum, spot.up = view.top, 0
          scenes.pose = pose
        end
      end]])
    local walk = frame(33)
    c.lua([[_G.busy = true]])
    frame(0)
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function(n) return n == 3 end]])
    finish()
    local next_nest = frame(24500)
    assert.are.same({ true, "✦", "⟦^╸^⟧╯;" }, { c.lua([[return _G.destination ~= nil]]), walk.main, next_nest.main })
  end)
  it("builds a nest, dreams, wakes and scatters the nest", function()
    ready()
    local gather, bed, dream, bad, wake = frame(24500 - c.lua([[return _G.clock]])), frame(6000), frame(1400), frame(6000), frame(600)
    c.lua([[_G.busy = true]])
    frame(0)
    local scattered = frame(650)
    assert.are.same({ "⟦^╸^⟧╯;", "(,⟦-╻-⟧ z;)", "(✓)", "(build ✗)", "⟦°╹°⟧!", ", ; )" },
      { gather.main, bed.main, dream.prop, bad.prop, wake.main, scattered.prop })
  end)
  it("reacts to a moving cursor without a layout refresh", function()
    ready()
    local at = main()
    c.lua([[local row, col = ...; vim.fn.screenrow = function() return row end; vim.fn.screencol = function() return col end]], at.row, at.col - 6)
    local look = frame(20)
    c.lua([[local col = ...; vim.fn.screencol = function() return col end]], at.col)
    frame(20)
    local scoot = main().col
    c.lua([[local col = ...; vim.fn.screencol = function() return col end]], at.col - 15)
    local follow = frame(20)
    assert.are.same({ "⟦•╺•⟧", true, "⟦•╹•⟧╯" }, { look.main, scoot > at.col, follow.main })
  end)
  it("drops the toy on return after an absence", function()
    ready()
    c.lua([[vim.cmd("tabnew")]])
    frame(0)
    frame(6000)
    c.lua([[vim.cmd("tabprevious")]])
    local play, caught, held, still = frame(0), frame(900), frame(880), frame(20)
    assert.are.same({ "⟦^╹^⟧╯○", "⟦°╹°⟧!", "⟦°╹°⟧!", "⟦•╹•⟧" }, { play.main, caught.main, held.main, still.main })
    frame(900)
    assert.are.same({ nil, ";" }, { frame(5900).prop, frame(200).prop })
  end)
end)
describe("Cinch in the session", function()
  it("stays unloaded with the default options", function()
    c = H.child({ home = false })
    c.session()
    assert.is_false(c.lua([[return package.loaded["straps_eyecandy.critter"] ~= nil or package.loaded["straps_eyecandy.critter_view"] ~= nil]]))
  end)
  for name, opts in pairs({ headers = { headers = false }, animate = { animate = false } }) do
    it("stays away with " .. name .. " = false", function()
      c = H.child(vim.tbl_extend("force", { home = false, critter = true }, opts))
      c.session()
      assert.is_false(c.lua([[return package.loaded["straps_eyecandy.critter"] ~= nil]]))
    end)
  end
  it("rests by the message header, then sleeps after 30 seconds", function()
    start()
    talk()
    settle()
    assert.are.equal("rest", main().name)
    assert(math.abs(main().row - row_of("type your message here")) <= 1, vim.inspect(main()))
    step(30000)
    assert.are.equal("sleep", main().name)
    assert(c.see("⟦-╻-⟧ z"))
  end)
  it("crawls by Cinch's header while Cinch thinks", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    settle()
    local from, moved = main(), false
    assert.are.equal("think", from.name)
    assert(math.abs(from.row - row_of("⟦ Cinch")) <= 1, vim.inspect(from))
    for _ = 1, 10 do
      step(240)
      moved = moved or main().col ~= from.col
    end
    assert.is_true(moved)
  end)
  it("crawls by your message header before Cinch's first word", function()
    start()
    c.lua([[_G.say("user", "question") _G.busy = true]])
    c.settle(150)
    settle()
    assert.are.equal("think", main().name)
    assert(math.abs(main().row - row_of("type your message here")) <= 1, vim.inspect(main()))
  end)
  for tool, look in pairs({ read_file = "⟧▤", edit_file = "⟦•╸•⟧╱▀", bash = "⟦•╺•⟧◜", mystery = "⟧…" }) do
    it("works on the row of an open " .. tool .. " call", function()
      start()
      talk()
      c.lua([[_G.busy = true _G.use("a", ...)]], tool)
      c.settle(150)
      settle()
      assert.are.equal("work", main().name)
      assert.are.equal(row_of("▸ " .. tool), main().row)
      local seen = false
      for _ = 1, 8 do
        step(180)
        c.lua([[vim.cmd("redraw")]])
        seen = seen or c.find(look) ~= nil
      end
      assert.is_true(seen)
    end)
  end
  it("visits each of two open calls", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.use("a", "read_file") _G.use("b", "bash")]])
    c.settle(150)
    local rows = {}
    for _ = 1, 40 do
      step(200)
      if main() and main().name == "work" then rows[main().tool] = true end
    end
    assert.are.same({ read_file = true, bash = true }, rows)
  end)
  it("is startled by a failure and sews when the tool succeeds", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.use("a", "bash")]])
    settle()
    c.lua([[_G.done("a", true)]])
    step(100)
    assert.are.equal("shock", main().name)
    step(1450)
    assert.are.equal("think", main().name)
    c.lua([[_G.use("b", "bash") _G.done("b")]])
    step(100)
    assert.are.equal("sew", main().name)
    step(2530)
    assert.are.equal("think", main().name)
  end)
  it("does not react to old failures when a chat opens", function()
    start()
    c.lua([[_G.critter.teardown() _G.say("user", "q") _G.say("assistant", "a") _G.use("a", "bash") _G.done("a", true) _G.critter.setup()]])
    step(100)
    assert.are.equal("rest", main().name)
  end)
  it("does not react on return to what happened while you were in another tab", function()
    start()
    talk()
    settle()
    c.lua([[vim.cmd("tabnew")]])
    step(100)
    c.lua([[_G.say("user", "next") _G.say("assistant", "a") _G.use("a", "bash") _G.done("a", true)]])
    step(100)
    c.lua([[vim.cmd("tabprevious")]])
    step(100)
    assert.are.equal("rest", main().name)
    c.lua([[_G.use("b", "bash") _G.done("b")]])
    step(100)
    assert.are.equal("sew", main().name)
  end)
  it("does not cheer on return for a run that ended while you were away", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    settle()
    c.lua([[vim.cmd("tabnew") _G.busy = false]])
    step(5000)
    c.lua([[vim.cmd("tabprevious")]])
    step(100)
    assert.are.equal("rest", main().name)
    c.lua([[_G.busy = true]])
    step(100)
    c.lua([[_G.busy = false vim.b[_G.s].straps_run_reason = "ok"]])
    step(100)
    assert.are.equal("cheer", main().name)
  end)
  it("does not replay an old failure after an undo and a redo", function()
    start()
    talk()
    settle()
    c.lua([[vim.o.undolevels = vim.o.undolevels _G.say("user", "next") _G.say("assistant", "a") _G.use("a", "bash") _G.done("a", true)
      _G.changes = vim.fn.undotree(_G.s).seq_cur]])
    step(100)
    assert.are.equal("shock", main().name)
    step(3000)
    c.lua([[vim.cmd("silent undo 1")]])
    step(100)
    c.lua([[vim.cmd("silent undo " .. _G.changes)]])
    step(100)
    assert.are.equal("rest", main().name)
  end)
  it("remembers a no you gave from another tab", function()
    start()
    talk()
    settle()
    c.lua([[vim.cmd("tabnew")]])
    step(100)
    c.lua([[_G.say("user", "next") _G.say("assistant", "a") _G.use("a", "bash")]])
    c.lua([[require("straps_eyecandy.effects").on_denied(_G.s, "bash") vim.cmd("tabprevious")]])
    step(100)
    step(3000)
    c.lua([[_G.done("a", true)]])
    step(100)
    assert.are.equal("rest", main().name)
  end)
  it("shows only in the current window when two windows show the session", function()
    start({ 100, 24 })
    talk()
    c.lua([[vim.cmd("vsplit")]])
    for _, side in ipairs({ "h", "l" }) do
      c.lua([[vim.cmd("wincmd " .. ...)]], side)
      settle()
      local out = c.lua([[vim.cmd("redraw")
        local sprite, edge = _G.critter.sprites()[1], vim.fn.win_screenpos(vim.fn.winnr("l"))[2]
        local here, there = 0, 0
        for row = 1, vim.o.lines do
          for col = 1, vim.o.columns do
            if vim.fn.screenstring(row, col) == "╹" then
              if (col >= edge) == (sprite.col >= edge) then here = here + 1 else there = there + 1 end
            end
          end
        end
        return { here, there }]])
      assert.are.same({ 1, 0 }, out, side)
    end
  end)
  it("rests when a run ends with a call left open", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.use("a", "bash")]])
    settle()
    c.lua([[_G.busy = false]])
    settle()
    assert.are.equal("rest", main().name)
  end)
  it("does not cheer when a run is stopped or fails", function()
    start()
    talk()
    for _, reason in ipairs({ "cancelled", "error" }) do
      c.lua([[_G.busy = true]])
      settle()
      c.lua([[_G.busy = false vim.b[_G.s].straps_run_reason = ...]], reason)
      step(100)
      assert.are.equal("rest", main().name, reason)
    end
  end)
  it("cheers when a run ends", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    settle()
    c.lua([[_G.busy = false vim.b[_G.s].straps_run_reason = "ok"]])
    step(100)
    assert.are.equal("cheer", main().name)
    step(2200)
    assert.are.equal("rest", main().name)
  end)
  for _, mode in ipairs({ "delayed", "redirected" }) do
    it("keeps " .. mode .. " motion on adjacent rows", function()
      start()
      talk()
      c.lua([[_G.busy = true]])
      settle()
      local origin = main().row
      c.lua([[_G.say("assistant", ("line\n"):rep(8)) _G.use("a", "bash")]])
      c.settle(150)
      local previous, jump, far = origin, 0, 0
      for i = 1, 100 do
        if i == 12 and mode == "redirected" then c.lua([[_G.done("a")]]) end
        step(i == 12 and mode == "delayed" and 500 or 33)
        local row = main().row
        jump, far, previous = math.max(jump, math.abs(row - previous)), math.max(far, row - origin), row
      end
      local arrived = mode == "redirected" and previous == origin + 2 or mode == "delayed" and previous > origin + 4
      assert.is_true(jump <= 1 and far > 2 and arrived, vim.inspect({ jump, far, previous, origin }))
    end)
  end
  it("walks from one place to the next", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    settle()
    c.lua([[_G.say("assistant", ("line\n"):rep(8)) _G.use("a", "bash")]])
    c.settle(150)
    local first, seen = main(), {}
    for _ = 1, 60 do
      step(33)
      seen[#seen + 1] = main().row
    end
    local last = seen[#seen]
    assert(last > first.row + 4, first.row .. " to " .. last)
    local between = vim.tbl_filter(function(row) return row > first.row and row < last end, seen)
    assert(#between > 2, vim.inspect(seen))
  end)
  it("draws each belt loop in its subagent's lane color", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.kids = {}
      for i = 1, 2 do local kid = _G.state.new_session({}) vim.b[kid].straps_parent = _G.s _G.kids[i] = kid end]])
    settle()
    local out = c.lua([[local want, got = {}, {}
      for _, kid in ipairs(_G.kids) do want[#want + 1] = require("straps_eyecandy.highlights").lane(require("straps_eyecandy.session").lane(kid)) end
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_get_namespaces().straps_eyecandy_critter, 0, -1, { details = true })) do
        local chunk = mark[4].virt_text[1]
        if chunk[1]:find("^%(") then got[#got + 1] = chunk[2] end
      end
      table.sort(want) table.sort(got)
      return { want, got }]])
    assert.are.equal(2, #out[1])
    assert.are.same(out[1], out[2])
  end)
  it("sends one belt loop out for each running subagent", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.kids = {}
      for i = 1, 2 do local kid = _G.state.new_session({}) vim.b[kid].straps_parent = _G.s _G.kids[i] = kid end]])
    settle()
    local loops = 0
    for key, sprite in pairs(sprites()) do
      if key ~= "main" then
        loops = loops + 1
        assert.are.equal(row_of("⟦ Cinch"), sprite.row)
        assert.are.equal(3, sprite.width)
      end
    end
    assert.are.equal(2, loops)
    c.lua([[_G.kids = {}]])
    step(33, 60)
    assert.are.same({ "main" }, vim.tbl_keys(sprites()))
  end)
  it("stays out of a subagent's session", function()
    start()
    talk()
    settle()
    assert(main())
    c.lua([[vim.b[_G.s].straps_parent = 1]])
    step(100)
    assert.are.same({}, sprites())
  end)
end)

describe("requests", function()
  local function ask()
    c.lua([[_G.use("a", "bash")
      require("straps.dock").defer(_G.s, { mode = "deferred", present = function() end, done = function() end,
        spec = { name = "bash", target = "ls", title = "allow bash", preview = "ls",
          choices = { { key = "y", label = "yes", index = 1 }, { key = "n", label = "no", index = 2 } } } })]])
    c.settle(150)
  end
  local function answer(index)
    c.lua([[for _, entry in ipairs(require("straps.permission_review").entries()) do
      require("straps.permission_review").remove(entry) entry.done(...) end]], index)
  end
  it("pulls while you decide, shrugs at a no, and neither starts nor sews after it", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    ask()
    settle()
    assert.are.equal("tug", main().name)
    answer(2)
    c.lua([[_G.done("a", true)]])
    step(100)
    assert.are.equal("shrug", main().name)
    step(2200)
    assert.are.equal("think", main().name)
    c.lua([[_G.use("b", "bash") _G.done("b")]])
    step(100)
    assert.are.equal("think", main().name)
  end)
  it("one no covers one failure", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    ask()
    settle()
    answer(2)
    c.lua([[_G.done("a", true)]])
    step(100)
    step(2200)
    c.lua([[_G.use("b", "bash") _G.done("b", true)]])
    step(100)
    assert.are.equal("shock", main().name)
  end)
  it("does not shrug at a yes, and a failure after it is a failure", function()
    start()
    talk()
    c.lua([=[_G.busy = true]=])
    ask()
    settle()
    answer(1)
    step(100)
    assert.are.equal("work", main().name)
    c.lua([=[_G.done("a", true)]=])
    step(100)
    assert.are.equal("shock", main().name)
  end)
  it("is startled by a denial the dock did not see", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.use("a", "bash")]])
    settle()
    c.lua([[_G.state.append(_G.s, "tool_result", { id = "a", is_error = true }, "user denied: denied by the user")]])
    step(100)
    assert.are.equal("shock", main().name)
  end)
  it("does not shrug at a subagent's denial", function()
    start()
    talk()
    c.lua([[_G.busy = true]])
    settle()
    c.lua([[local kid = vim.api.nvim_create_buf(false, true) vim.b[kid].straps_session, vim.b[kid].straps_parent = true, _G.s
      require("straps_eyecandy.effects").answered(kid, { name = "bash", choices = { { key = "n", index = 2 } } }, 2)]])
    step(100)
    assert.are.equal("think", main().name)
  end)
end)

describe("the survey of the window", function()
  it("is made again when the number column or a fold changes what is on screen", function()
    start({ 90, 20 })
    c.lua([[_G.say("user", "question") _G.use("b", "bash") _G.done("b") for i = 1, 30 do _G.say("assistant", "part") _G.use("a" .. i, "bash") _G.state.append(_G.s, "tool_result", { id = "a" .. i }, ("out\n"):rep(30)) end]])
    c.settle(200)
    local out = c.lua([[local view = require("straps_eyecandy.critter_view")
      local function read() local now = view.read(vim.api.nvim_get_current_win(), _G.s, 0) return { now.left, now.bottom } end
      local out = {}
      vim.cmd("normal! zMgg")
      out[1] = read()
      vim.wo.number = true
      out[2] = read()
      vim.wo.number = false
      read()
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      vim.cmd("normal! zR")
      out[3] = { read()[2], vim.fn.line("w$") }
      return out]])
    assert(out[2][1] > out[1][1], vim.inspect(out))
    assert(out[1][2] ~= out[3][2], vim.inspect(out))
    assert.are.equal(out[3][2], out[3][1])
  end)
  it("follows the number column at once while Cinch sleeps", function()
    start()
    talk()
    settle()
    step(31000)
    step(1000)
    assert.are.equal("sleep", main().name)
    local frames = c.lua([[_G.frames = 0 local frame = _G.critter.frame _G.critter.frame = function() _G.frames = _G.frames + 1 return frame() end
      _G.critter.SOONEST_MS = 1 vim.wait(60) _G.frames = 0 vim.wo.number = true return 0]])
    c.settle(150)
    assert(c.lua([[return _G.frames]]) > frames)
  end)
end)

describe("peeking at a chat that grew past the window", function()
  it("counts the block that pushed your message off the screen", function()
    start({ 90, 20 })
    talk()
    c.lua([[_G.busy = true vim.api.nvim_win_set_cursor(0, { 1, 0 })]])
    settle()
    c.lua([[_G.say("assistant", ("line\n"):rep(40)) vim.fn.winrestview({ lnum = 1, topline = 1 })]])
    settle()
    assert(c.see("↓ 1 new"))
    c.lua([[_G.say("assistant", "more")]])
    step(100)
    assert(c.see("↓ 2 new"))
  end)
end)

describe("peeking", function()
  local function scroll_away()
    c.lua([[_G.say("user", "question") _G.say("assistant", ("line\n"):rep(120)) _G.busy = true]])
    c.settle(150)
    c.lua([[vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0) - 60, 0 }) vim.cmd("normal! zt")]])
    step(100)
    c.lua([[_G.say("assistant", "more")]])
    step(100)
    step(400)
  end
  local function click()
    c.lua([[_G.critter.now = function() return vim.uv.hrtime() / 1e6 end]])
    c.settle(400)
    c.mouse(main().row, main().col + 2)
    c.settle(300)
    return c.lua([[return { vim.api.nvim_win_get_cursor(0)[1], vim.api.nvim_buf_line_count(0) }]])
  end
  it("says that Cinch needs you, without a new block", function()
    start({ 90, 20 })
    c.lua([[_G.say("user", "question") _G.say("assistant", ("line\n"):rep(120)) _G.busy = true vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })]])
    settle()
    c.lua([[vim.fn.winrestview({ lnum = 1, topline = 1 })]])
    settle()
    assert.is_nil(main())
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return true end]])
    settle()
    assert(c.see("↓ needs you"))
  end)
  it("counts new blocks after the chat got shorter", function()
    start({ 90, 20 })
    c.lua([[for i = 1, 5 do _G.say("assistant", "early") end]])
    scroll_away()
    c.lua([[local first, last
      for _, block in ipairs(_G.state.list_blocks(_G.s)) do
        if vim.fn.getbufoneline(_G.s, block.marker_lnum + 1) == "early" then first, last = first or block.marker_lnum, block.marker_lnum + 1 end
      end
      vim.api.nvim_buf_set_lines(_G.s, first - 1, last, false, {})]])
    step(100)
    c.lua([[_G.say("assistant", "one") _G.say("assistant", "two")]])
    step(100)
    assert(c.see("↓ 2 new"))
  end)
  it("counts new blocks at the edge and a click goes to the end", function()
    start({ 90, 20 })
    scroll_away()
    assert.are.equal("peek", main().name)
    assert.are.equal(90, main().col + main().width - 1)
    assert(c.see("↓ 1 new"))
    local at = click()
    assert.are.equal(at[2], at[1])
  end)
  it("a click works in a chat opened by a click on the home screen", function()
    start({ 90, 30 })
    c.lua([[require("straps_eyecandy.home").open()]])
    c.click("Start a new chat")
    c.settle(700)
    c.lua([[_G.s = vim.api.nvim_get_current_buf() vim.cmd("stopinsert")]])
    c.settle(100)
    assert.is_true(c.lua([[return vim.b.straps_session == true]]))
    scroll_away()
    local at = click()
    assert.are.equal(at[2], at[1])
  end)
  it("leaves your own mouse mapping alone", function()
    c = H.child({ home = false }, { 90, 20 })
    c.lua([[vim.keymap.set("n", "<LeftMouse>", "<LeftMouse>", { desc = "mine" })]])
    c.lua([[require("straps_eyecandy").setup({ home = false, critter = true })]])
    c.session()
    assert.are.equal("mine", c.lua([[return vim.fn.maparg("<LeftMouse>", "n", false, true).desc]]))
  end)
end)

describe("room", function()
  for _, size in ipairs({ { 100, 40 }, { 90, 30 }, { 64, 26 }, { 90, 11 } }) do
    it(("covers no text at %dx%d"):format(size[1], size[2]), function()
      start(size)
      talk()
      c.lua([[_G.busy = true _G.kids = {}
        for i = 1, 3 do local kid = _G.state.new_session({}) vim.b[kid].straps_parent = _G.s _G.kids[i] = kid end]])
      local drawn = 0
      for i = 1, 24 do
        if i % 6 == 1 then c.lua([[_G.use(...)]], "c" .. i, i % 4 == 1 and "read_file" or "bash") end
        if i % 6 == 4 then c.lua([[_G.done(...)]], "c" .. i - 3, i % 4 == 0) end
        if i % 8 == 5 then c.lua([[_G.say("assistant", ("word "):rep(...))]], i * 2) end
        c.settle(20)
        step(170)
        drawn = drawn + #vim.tbl_keys(sprites())
        assert.are.same({}, covered())
      end
      assert(drawn > 20, tostring(drawn))
    end)
  end
end)

describe("a long answer", function()
  for _, size in ipairs({ { 140, 30 }, { 70, 30 } }) do
    it(("keeps Cinch near the draft at %dx%d when the newest header is above the window"):format(size[1], size[2]), function()
      start(size)
      c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", ("a short line\n"):rep(60))
        require("straps.ui").progress(_G.s, { type = "thinking", turn = 1, max = 50 })
        vim.cmd("normal! G")]])
      c.settle(200)
      local top, headers_seen = unpack(c.lua([[local seen = {}
        for _, block in ipairs(_G.state.list_blocks(_G.s)) do if block.marker_lnum >= vim.fn.line("w0") then seen[#seen + 1] = block.kind end end
        return { vim.fn.line("w0"), seen }]]))
      assert(top > 10 and not vim.list_contains(headers_seen, "assistant"), vim.inspect(headers_seen))
      settle()
      local draft = c.lua([[return vim.fn.screenpos(0, _G.state.draft_row(_G.s) + 1, 1).row]])
      for _ = 1, 20 do
        assert.are.same({}, covered(200))
        local cinch = assert(main())
        assert.are.equal("think", cinch.name)
        assert(draft - cinch.row <= 2 and cinch.row <= draft, cinch.row .. " " .. draft)
      end
      if size[1] == 140 then
        c.lua([[_G.kids = {}
          for i = 1, 2 do local kid = _G.state.new_session({}) vim.b[kid].straps_parent = _G.s _G.kids[i] = kid end]])
        settle()
        assert.are.same({}, covered(200))
        local loops = vim.tbl_filter(function(sprite) return sprite.name == "child" end, c.lua([[return _G.critter.sprites()]]))
        assert.are.equal(2, #loops)
        for _, sprite in ipairs(loops) do assert.are.equal(draft, sprite.row) end
      end
      c.lua([[_G.use("a", "bash") _G.done("a", true)]])
      c.settle(100)
      step(200, 2)
      assert.are.equal("shock", assert(main()).name)
    end)
  end
end)

describe("a chat longer than the window", function()
  it("keeps Cinch at the open calls that are visible", function()
    start({ 140, 24 })
    c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", "looking")
      for i = 1, 24 do _G.use("a" .. i, "bash") end
      vim.cmd("normal! G")]])
    c.settle(300)
    settle()
    assert(c.lua([[local first
      for _, block in ipairs(_G.state.list_blocks(_G.s)) do first = first or block.kind == "tool_use" and block.marker_lnum end
      return first < vim.fn.line("w0")]]))
    for _ = 1, 60 do
      step(500)
      assert.are.equal("work", (main() or {}).name)
    end
  end)
  it("skips an open call whose row is full", function()
    start({ 140, 40 })
    c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", "looking")
      _G.state.append(_G.s, "tool_use", { id = "a", name = "bash" }, vim.json.encode({ command = ("x"):rep(300) }))
      _G.use("b", "bash")]])
    c.settle(300)
    settle()
    local row = assert(main()).row
    for _ = 1, 20 do
      step(300)
      local cinch = main() or {}
      assert.are.same({ "work", row }, { cinch.name, cinch.row })
    end
  end)
  it("works on an open call when the chat has no line for your message", function()
    start({ 140, 24 })
    c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", "looking")
      for i = 1, 24 do _G.use("a" .. i, "bash") end
      vim.api.nvim_buf_set_lines(_G.s, _G.state.draft_row(_G.s), -1, false, {})
      vim.bo[_G.s].modifiable = false
      vim.cmd("normal! G")]])
    c.settle(300)
    settle()
    assert.is_nil(c.lua([[return _G.state.draft_row(_G.s)]]))
    assert.are.equal("work", (main() or {}).name)
  end)
  it("hides Cinch when neither a header nor a line for your message is there", function()
    start({ 140, 24 })
    c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", ("a short line\n"):rep(60))
      vim.api.nvim_buf_set_lines(_G.s, _G.state.draft_row(_G.s), -1, false, {})
      vim.bo[_G.s].modifiable = false
      vim.cmd("normal! G")]])
    c.settle(300)
    settle()
    assert.is_nil(c.lua([[return _G.state.draft_row(_G.s)]]))
    assert.is_nil(main())
  end)
  it("hides Cinch in a narrow window instead of sending it far from the draft", function()
    start({ 40, 24 })
    c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", (("w"):rep(38) .. "\n"):rep(10) .. "short\n" .. (("w"):rep(38) .. "\n"):rep(12) .. ("w"):rep(38))
      require("straps.ui").progress(_G.s, { type = "thinking", turn = 1, max = 50 })
      vim.cmd("normal! G")]])
    c.settle(300)
    settle()
    local out = c.lua([[local headers = vim.tbl_filter(function(block) return block.kind == "assistant" end, _G.state.list_blocks(_G.s))
      return { vim.fn.screenpos(0, headers[1].marker_lnum, 1).row, vim.fn.screenpos(0, vim.fn.search("^short$", "nw"), 1).row }]])
    assert(out[1] == 0 and out[2] > 0, vim.inspect(out))
    assert.is_nil(main())
  end)
  it("works beside the first line of a closed fold that holds the open call", function()
    start({ 140, 40 })
    c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", "looking") _G.use("a", "bash")]])
    c.settle(200)
    local first = c.lua([[local from, to
      for _, block in ipairs(_G.state.list_blocks(_G.s)) do
        if block.kind == "assistant" then from = block.marker_lnum + 1 elseif block.kind == "tool_use" then to = block.marker_lnum end
      end
      vim.wo.foldmethod = "manual" vim.cmd("normal! zE") vim.wo.foldtext = "'folded'"
      vim.cmd(from .. "," .. to .. "fold")
      assert(vim.fn.foldclosed(to) == from and from < to)
      return from]])
    settle()
    local cinch = assert(main())
    assert.are.same({ "work", c.lua([[return vim.fn.screenpos(0, ..., 1).row]], first) }, { cinch.name, cinch.row })
  end)
end)

describe("the status text during a run", function()
  for _, size in ipairs({ { 140, 40 }, { 100, 40 }, { 70, 30 } }) do
    for _, stage in ipairs({ "message", "header", "words" }) do
      it(("does not cover Cinch at %dx%d after the %s"):format(size[1], size[2], stage), function()
        start(size)
        c.lua([[local stage = ...
          _G.busy = true
          _G.say("user", "please look at this")
          if stage ~= "message" then _G.say("assistant", stage == "words" and "some words" or "") end
          require("straps.ui").progress(_G.s, { type = "thinking", turn = 1, max = 50 })]], stage)
        assert(c.see("⏳ thinking"))
        settle()
        for _ = 1, 20 do
          assert.are.same({}, covered(200))
          assert.are.equal("think", (main() or {}).name)
        end
      end)
    end
  end
  it("notices status text that grows without a change to the chat", function()
    start({ 140, 40 })
    c.lua([[_G.busy = true _G.say("user", "please look at this")
      local progress = vim.api.nvim_create_namespace("straps_progress")
      _G.status = function(width)
        vim.api.nvim_buf_clear_namespace(_G.s, progress, 0, -1)
        vim.api.nvim_buf_set_extmark(_G.s, progress, _G.state.transcript_end(_G.s) - 1, 0, { virt_text = { { ("s"):rep(width) } }, virt_text_pos = "eol" })
      end
      _G.view = require("straps_eyecandy.critter_view")
      _G.finish = function()
        local seen = _G.view.read(vim.api.nvim_get_current_win(), _G.s, _G.clock)
        local row = seen.rows[_G.state.transcript_end(_G.s)]
        return seen.ends[row]
      end]])
    c.settle(200)
    assert.are.equal(12, c.lua([[_G.status(5) local before = _G.finish() _G.status(17) return _G.finish() - before]]))
  end)
  it("looks for the status text from the last block down while the chat does not change, and from an older row that still holds it", function()
    start({ 140, 40 })
    c.lua([[_G.busy = true _G.say("user", "please look at this") _G.say("assistant", "one") _G.use("a", "bash")
      local progress = vim.api.nvim_create_namespace("straps_progress")
      _G.status = function(row, width)
        vim.api.nvim_buf_clear_namespace(_G.s, progress, 0, -1)
        if width then vim.api.nvim_buf_set_extmark(_G.s, progress, row, 0, { virt_text = { { ("s"):rep(width) } }, virt_text_pos = "eol" }) end
      end
      _G.view = require("straps_eyecandy.critter_view")
      _G.read = function()
        local real, from = vim.api.nvim_buf_get_extmarks, nil
        vim.api.nvim_buf_get_extmarks = function(buf, ns, first, ...)
          if ns == progress then from = type(first) == "table" and first[1] or first end
          return real(buf, ns, first, ...)
        end
        local seen = _G.view.read(vim.api.nvim_get_current_win(), _G.s, _G.clock)
        vim.api.nvim_buf_get_extmarks = real
        return seen, from
      end]])
    c.settle(200)
    local out = c.lua([[
      local blocks = _G.state.list_blocks(_G.s)
      local last, old = blocks[#blocks].marker_lnum - 1, blocks[2].marker_lnum - 1
      local out = { last = last, old = old, from = {}, same = {} }
      local function step(row, width)
        if row then _G.status(row, width) end
        local seen, from = _G.read()
        out.from[#out.from + 1], out.same[#out.same + 1] = from, seen == out.view
        out.view = seen
      end
      _G.view.forget()
      _G.status(old, 5)
      step()
      step()
      step(old, 17)
      step(old)
      step()
      step(last + 1, 9)
      step()
      _G.status(old, 5)
      vim.api.nvim_buf_set_lines(_G.s, 1, 2, false, {})
      step()
      step()
      step(old - 1, 17)
      out.view = nil
      return out]])
    assert(out.old > 1 and out.last > out.old, vim.inspect(out))
    assert.are.same({ 0, out.old, out.old, out.old, out.last, out.last, out.last, 0, out.old - 1, out.old - 1 }, out.from)
    assert.are.same({ false, true, false, false, true, false, true, false, true, false }, out.same)
  end)
  it("does not read the lines inside a closed fold", function()
    start({ 140, 40 })
    c.lua([[_G.say("user", "question") _G.use("a", "bash")
      _G.state.append(_G.s, "tool_result", { id = "a" }, ("out\n"):rep(3000)) _G.say("assistant", "answer")]])
    c.settle(300)
    local out = c.lua([[local real, read = vim.api.nvim_buf_get_extmarks, 0
      local lines, seen = vim.api.nvim_buf_line_count(_G.s), require("straps_eyecandy.critter_view")
      vim.api.nvim_buf_get_extmarks = function(...) local marks = real(...) read = read + #marks return marks end
      seen.forget()
      local view = seen.read(vim.api.nvim_get_current_win(), _G.s, _G.clock)
      vim.api.nvim_buf_get_extmarks = real
      return { lines, view.bottom - view.top, read }]])
    assert(out[1] > 3000 and out[2] > 2500, vim.inspect(out))
    assert(out[3] < 200, vim.inspect(out))
  end)
  it("counts status text at a fixed column beside a header", function()
    start({ 140, 40 })
    c.lua([[_G.busy = true _G.say("user", "please look at this") _G.say("assistant", "")
      require("straps.ui").progress(_G.s, { type = "thinking", turn = 1, max = 50 })]])
    c.settle(200)
    local row = row_of("⏳ thinking")
    assert(c.screen()[row]:find("Cinch", 1, true), c.screen()[row])
    local out = c.lua([[local row = ...
      local seen = require("straps_eyecandy.critter_view")
      seen.forget()
      local finish, last = seen.read(vim.api.nvim_get_current_win(), _G.s, _G.clock).ends[row], 0
      for col = 1, vim.o.columns do if vim.fn.screenstring(row, col):find("%S") then last = col end end
      return { finish, last }]], row)
    assert.are.equal(out[2], out[1])
  end)
  it("moves Cinch when text of another plugin appears at the end of its line", function()
    start({ 140, 40 })
    talk()
    c.lua([[_G.critter.SLEEP_MS = 1e9]])
    settle()
    local row = assert(main()).row
    c.lua([[local at = ...
      for lnum = 1, vim.api.nvim_buf_line_count(0) do
        if vim.fn.screenpos(0, lnum, 1).row == at then
          vim.api.nvim_buf_set_extmark(0, vim.api.nvim_create_namespace("other"), lnum - 1, 0, { virt_text = { { ("note "):rep(20) } }, virt_text_pos = "eol" })
        end
      end]], row)
    settle()
    assert.are.same({}, covered())
    assert.are_not.equal(row, assert(main()).row)
  end)
end)

describe("floating windows", function()
  it("hide Cinch when they cover its place, and not when they are a rope or over another window", function()
    start({ 140, 40 })
    talk()
    c.lua([[_G.critter.SLEEP_MS = 1e9 vim.cmd("rightbelow vsplit | enew | wincmd p")]])
    settle()
    local home = assert(main())
    local function float(col, blend, up, border, ours, bar, status)
      c.lua([[local row, col, blend, up, border, ours, bar, status = ...
        if _G.float then vim.api.nvim_win_close(_G.float, true) end
        _G.float = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false,
          { relative = "editor", row = row - up, col = col, width = 12, height = 3, style = "minimal", focusable = false, border = border })
        vim.wo[_G.float].winblend, vim.w[_G.float].straps_eyecandy_overlay = blend, ours or nil
        vim.wo[_G.float].winbar = bar or ""
        if status then vim.wo[_G.float].statusline = status end]], home.row, col, blend, up, border, ours, bar, status)
      settle()
      return main() and { main().row, main().col }
    end
    local place = { home.row, home.col }
    assert.are.same(place, float(110, 0, 2, "none", false))
    assert.are.same(place, float(home.col - 3, 100, 2, "none", true))
    assert.are_not.same(place, float(home.col - 3, 0, 2, "none", false))
    assert.are.same(place, float(110, 0, 2, "none", false))
    assert.are_not.same(place, float(home.col - 3, 100, 2, "none", false))
    assert.are.same(place, float(110, 0, 2, "none", false))
    assert.are_not.same(place, float(home.col - 3, 0, 5, "single", false))
    assert.are.same(place, float(home.col - 3, 0, 4, "none", false))
    assert.are_not.same(place, float(home.col - 3, 0, 5, "single", false, "bar"))
    assert.are.same(place, float(home.col - 3, 0, 6, "single", false, "bar"))
    assert.are_not.same(place, float(home.col - 3, 0, 4, "none", false, nil, "status"))
    assert.are.same(place, float(home.col - 3, 0, 5, "none", false, nil, "status"))
    assert.are_not.same(place, float(home.col - 3, 0, 6, "single", false, nil, "status"))
    assert.are.same(place, float(home.col - 3, 0, 7, "single", false, nil, "status"))
  end)
end)

describe("side effects", function()
  local function marks()
    return c.lua([[return #vim.api.nvim_buf_get_extmarks(_G.s, vim.api.nvim_get_namespaces().straps_eyecandy_critter, 0, -1, {})]])
  end
  it("a hundred frames change no text, tick or modified flag, open no window and redraw no header", function()
    start()
    talk()
    c.lua([[_G.busy = true _G.use("a", "bash")]])
    c.settle(300)
    local out = c.lua([[
      local function now() return { vim.api.nvim_buf_get_lines(_G.s, 0, -1, false), vim.b[_G.s].changedtick, vim.bo[_G.s].modified, #vim.api.nvim_list_wins() } end
      local headers, drawn = require("straps_eyecandy.headers"), 0
      local frames = headers.frames
      headers.frames = function(every) if every then drawn = drawn + 1 end return frames(every) end
      local before = now()
      for i = 1, 100 do _G.clock = _G.clock + 90 _G.critter.frame() end
      vim.cmd("redraw")
      return { same = vim.deep_equal(before, now()), drawn = drawn }]])
    assert.is_true(out.same)
    assert.are.equal(0, out.drawn)
    assert.are.equal(1, marks())
  end)
  it("the context tool returns the same text with the option on and off", function()
    start()
    talk()
    settle()
    assert(main())
    local with = c.lua([[return require("straps.registry").call("tool.context", {}, { bufnr = _G.s })]])
    c.lua([[require("straps_eyecandy").setup({ home = false })]])
    assert.are.equal(with, c.lua([[return require("straps.registry").call("tool.context", {}, { bufnr = _G.s })]]))
  end)
  it("turning the option off removes the marks, the timer and the mouse mappings", function()
    start()
    talk()
    settle()
    assert.are.equal(1, marks())
    c.lua([[_G.queued = 0 vim.schedule(function() _G.critter.frame = function() _G.queued = _G.queued + 1 end end)
      vim.api.nvim_exec_autocmds("User", { pattern = "StrapsStatusChanged" })
      require("straps_eyecandy").setup({ home = false })]])
    c.settle(400)
    assert.are.equal(0, marks())
    assert.are.equal(0, c.lua([[return _G.queued]]))
    assert.is_false(c.lua([[return _G.critter.running()]]))
    c.lua([[_G.say("assistant", "after")]])
    c.settle(100)
    assert.are.equal(0, c.lua([[return _G.queued]]))
    assert.is_false(c.lua([[return _G.critter.running()]]))
    assert.are.equal("", c.lua([[return vim.fn.maparg("<LeftMouse>", "n")]]))
    assert.are.equal("straps: click while typing (2-LeftMouse)", c.lua([[return vim.fn.maparg("<2-LeftMouse>", "i", false, true).desc]]))
  end)
  it("ignores an event that was queued before the option went off", function()
    start()
    talk()
    c.lua([[vim.api.nvim_exec_autocmds("WinEnter", {}) require("straps_eyecandy").setup({ home = false })]])
    c.settle(400)
    assert.is_false(c.lua([[return _G.critter.running()]]))
    assert.are.equal(0, marks())
    assert.are.equal("", c.lua([[return vim.fn.maparg("<LeftMouse>", "n")]]))
  end)
  it("leaves a double-click to Neovim", function()
    start()
    c.lua([[_G.say("user", "question") _G.say("assistant", "a wonderful answer")]])
    c.settle(200)
    c.lua([[vim.fn.setreg('"', "")]])
    c.click("wonderful", 2)
    c.input("y")
    assert.are.equal("wonderful", c.lua([[return vim.fn.getreg('"')]]))
  end)
  it("takes clicks again after you delete the chat's buffer and open the chat again", function()
    start()
    talk()
    local function note() return c.lua([[return vim.fn.maparg("<LeftMouse>", "n", false, true).desc or ""]]) end
    local before = note()
    assert.are_not.equal("", before)
    c.lua([[vim.cmd("silent write!") _G.path = vim.api.nvim_buf_get_name(_G.s) vim.cmd("bdelete!")]])
    c.settle(200)
    c.lua([[vim.notify = function() end require("straps.ui").resume_session(_G.path, "none")]])
    c.settle(300)
    assert.is_true(c.lua([[return vim.b.straps_session == true]]))
    assert.are.equal(before, note())
  end)
  it("keeps a mouse mapping you make after it", function()
    start()
    talk()
    c.lua([[vim.keymap.set("n", "<LeftMouse>", "<LeftMouse>", { buffer = _G.s, desc = "mine" }) require("straps_eyecandy").setup({ home = false })]])
    assert.are.equal("mine", c.lua([[return vim.fn.maparg("<LeftMouse>", "n", false, true).desc]]))
  end)
  it("follows the keys option in both orders", function()
    start()
    talk()
    local function desc() return c.lua([[return vim.fn.maparg("<2-LeftMouse>", "i", false, true).desc]]) end
    c.lua([[require("straps_eyecandy").setup({ home = false, critter = true, keys = false })]])
    c.settle(100)
    assert.are.equal("straps: go to the end when you click Cinch", desc())
    c.lua([[require("straps_eyecandy").setup({ home = false, keys = false })]])
    c.settle(100)
    assert.is_nil(desc())
  end)
  it("takes a denied spawn disclosure as a denial of spawn", function()
    start()
    talk()
    c.lua([[_G.use("a", "spawn") require("straps_eyecandy.effects").on_denied(_G.s, "spawn provider disclosure") _G.done("a", true)]])
    step(10)
    assert.are.equal("shrug", main().name)
    c.lua([[_G.use("b", "spawn") _G.done("b")]])
    step(2250)
    assert.are.equal("rest", main().name)
  end)
  it("forgets an unused denial at the next message", function()
    start()
    talk()
    step(10)
    c.lua([[require("straps_eyecandy.effects").on_denied(_G.s, "bash")]])
    step(10)
    c.lua([[_G.say("user", "next") _G.say("assistant", "ok")]])
    step(4000)
    c.lua([[_G.use("a", "bash") _G.done("a", true)]])
    step(10)
    assert.are.equal("shock", main().name)
  end)
  it("shows only the subagents of the session in the window", function()
    start()
    talk()
    c.lua([[vim.cmd("tabnew") vim.cmd("Straps") local kid = vim.api.nvim_get_current_buf() vim.b[kid].straps_parent = _G.s vim.cmd("tabclose")
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      _G.kids = { kid } vim.api.nvim_set_current_buf(_G.s)]])
    step(1000, 3)
    assert.are.equal(2, #c.lua([[return _G.critter.sprites()]]))
    c.lua([[_G.state.append(_G.other, "user", nil, "q") _G.state.append(_G.other, "assistant", nil, "a")
      vim.api.nvim_set_current_buf(_G.other)]])
    step(10)
    for key in pairs(sprites()) do assert.are.equal("main", key) end
  end)
  it("stops outside a session and starts again when you return", function()
    start()
    talk()
    c.settle(400)
    assert.is_true(c.lua([[return _G.critter.running()]]))
    c.lua([[vim.cmd("tabnew")]])
    c.settle(400)
    assert.is_false(c.lua([[return _G.critter.running()]]))
    assert.are.equal(0, marks())
    c.lua([[vim.cmd("tabclose")]])
    c.settle(400)
    assert.is_true(c.lua([[return _G.critter.running()]]))
    c.lua([[vim.cmd("enew!") vim.cmd("bwipeout! " .. _G.s)]])
    c.settle(400)
    assert.is_false(c.lua([[return _G.critter.running()]]))
  end)
  it("still wakes for new text after the session's file is replaced", function()
    start()
    talk()
    c.lua([[vim.cmd("silent noautocmd write!") vim.cmd("silent noautocmd keepalt edit!")]])
    c.settle(300)
    c.lua([[vim.o.eventignore = "all" _G.clock = _G.clock + 60000 _G.critter.SLEEP_TICK_MS = 60000 _G.critter.frame()
      _G.critter.frame = function() _G.frames = (_G.frames or 0) + 1 return 60000 end]])
    c.settle(900)
    local before = c.lua([[return _G.frames or 0]])
    c.lua([[_G.say("assistant", "after")]])
    c.settle(200)
    assert(c.lua([[return _G.frames or 0]]) > before)
  end)
end)

describe("Cinch and the live tool rows", function()
  for _, case in ipairs({ { 54, true }, { 54, false }, { 70, false } }) do
    for _, reaction in ipairs({ "shock", "shrug", "sew" }) do
      it(("shows %s beside the progress row at %d columns, statusline %s"):format(reaction, case[1], tostring(case[2])), function()
        start({ case[1], 30 }, { statusline = case[2] })
        c.lua([[_G.busy = true _G.say("user", "question") _G.say("assistant", ("a short line\n"):rep(60))
          _G.report = function(ev) require("straps.registry").try_call("hook.on_progress", ev, { bufnr = _G.s }) end
          _G.report({ type = "thinking", turn = 1, max = 50 })
          vim.cmd("normal! G")]])
        c.settle(200)
        settle()
        c.lua([[_G.use("a", "bash") _G.done("a", true) _G.report({ type = "thinking", turn = 2, max = 50 })]])
        c.settle(100)
        if reaction == "shrug" then c.lua([[require("straps_eyecandy.effects").on_denied(_G.s, "bash")]]) end
        if reaction == "sew" then
          step(200, 2)
          c.lua([[_G.use("b", "bash") _G.done("b") _G.report({ type = "thinking", turn = 3, max = 50 })]])
          c.settle(100)
        end
        step(200, 2)
        local cinch = assert(main(), "no Cinch\n" .. table.concat(c.screen(), "\n"))
        assert.are.equal(reaction, cinch.name)
        assert.are.same({}, covered())
        assert.are.equal(row_of("<CR> steer") - 1, cinch.row)
      end)
    end
  end

  local function run(tools, read, confirm)
    c.lua([[
      local tools, read, confirm = ...
      local registry = require("straps.registry")
      _G.waiting = {}
      registry.define({ name = "tool.look", kind = "tool", doc = "x", capability = "read", read = read,
        source = [=[return function(input, ctx)
        ctx.await(function(resolve) _G.waiting[input.path] = resolve end)
        return "seen"
      end]=] }, { scope = "global" })
      registry.define({ name = "hook.confirm", kind = "hook", doc = "x", source = confirm }, { scope = "global" })
      local content = {}
      for i, path in ipairs(tools) do
        content[i] = { type = "tool_use", id = "call" .. i, name = "look", input = { path = path } }
      end
      registry.define({ name = "fn.provider", kind = "fn", doc = "x", source = [=[return function()
        if _G.asked then return { stop_reason = "end_turn", content = {} } end
        _G.asked = true
        return { stop_reason = "tool_use", content = _G.content }
      end]=] }, { scope = "global" })
      _G.content = content
      _G.say("user", "go")
      _G.critter.now = function() return vim.uv.hrtime() / 1e6 end
      require("straps.loop").start(_G.s)]], tools, read, confirm)
  end
  local LONG = "src/long/target/src/more/dirs/aa.lua"

  local function watch_overlap(text)
    c.lua([[
      _G.over, _G.met = 0, false
      local text = ...
      _G.worked = false
      vim.uv.new_timer():start(30, 30, vim.schedule_wrap(function()
        for _, block in ipairs(_G.state.list_blocks(_G.s)) do
          if block.kind == "tool_use" and vim.fn.foldclosed(block.marker_lnum) ~= -1 then
            local summary = vim.fn.foldtextresult(block.marker_lnum)
            _G.met = _G.met or summary:find(text, 1, true) ~= nil
            local row = vim.fn.screenpos(0, block.marker_lnum, 1).row
            for _, sprite in ipairs(_G.critter.sprites()) do
              _G.worked = _G.worked or sprite.row == row
              if sprite.row == row and sprite.col <= vim.api.nvim_strwidth(summary) then _G.over = _G.over + 1 end
            end
          end
        end
      end))]], text)
  end
  local function assert_clear()
    local met, worked, over = unpack(c.lua([[return { _G.met, _G.worked, _G.over }]]))
    assert.is_true(met)
    assert.is_true(worked)
    assert(over <= 4, over .. " samples with Cinch over the row")
  end

  for name, case in pairs({
    ["the time"] = { text = "· 2s", confirm = "return function() return true end" },
    ["the permission state"] = { text = "· permission", confirm = "return function(_, _, ctx) ctx.await(function() end) return true end" },
  }) do
    it("moves before " .. name .. " widens the row under Cinch", function()
      start({ 54, 24 })
      run({ LONG, LONG }, false, case.confirm)
      watch_overlap(case.text)
      c.settle(3200)
      assert_clear()
    end)
  end

  for _, delay in ipairs({ 550, 600 }) do
    it("moves before the time appears between two ticks of a timer that began " .. delay .. " ms earlier", function()
      start({ 54, 24 })
      run({ LONG, LONG }, true, ([[return function(_, _, ctx)
        if not _G.checked then
          _G.checked = true
          ctx.await(function(resolve) vim.defer_fn(resolve, %d) end)
        end
        return true
      end]]):format(delay))
      watch_overlap("· 2s")
      c.settle(3600)
      assert_clear()
    end)
  end

  it("works beside calls of a straps without call states, and with calls that have no id", function()
    start({ 100, 30 })
    c.lua([[
      _G.failed = {}
      local frame = _G.critter.frame
      _G.critter.frame = function(...)
        local ok, err = pcall(frame, ...)
        if not ok then _G.failed[#_G.failed + 1] = err end
      end
      _G.busy = true
      _G.say("user", "go")
      _G.use("a", "bash")]])
    c.settle(150)
    c.lua([[require("straps.loop").calls = function() return { { name = "look", state = "running", since = 0 } }, 0 end]])
    settle()
    assert.are.equal("work", assert(main()).name)
    c.lua([[require("straps.loop").calls, require("straps.ui").call_repaints = nil, nil]])
    settle()
    assert.are.equal("work", assert(main()).name)
    assert.are.same({}, c.lua([[return _G.failed]]))
  end)

  it("leaves a parallel call that has finished", function()
    start({ 100, 30 })
    run({ "one", "two" }, true, "return function() return true end")
    c.settle(600)
    c.lua([[_G.waiting.one()]])
    c.settle(1500)
    local two = row_of("two")
    assert(row_of("look · ok"))
    local worked = false
    for _ = 1, 12 do
      c.settle(300)
      local cinch = assert(main())
      worked = worked or cinch.name == "work"
      assert(cinch.name ~= "work" or cinch.row == two, cinch.row .. " " .. two)
    end
    assert.is_true(worked)
  end)

  for _, width in ipairs({ 80, 120 }) do
    it("shows the finished count in the status line at " .. width .. " columns", function()
      start({ width, 30 })
      run({ "one", "two" }, true, "return function() return true end")
      c.settle(300)
      c.lua([[_G.waiting.one()]])
      assert(c.see("1/2 calls finished"), table.concat(c.screen(), "\n"))
      assert.truthy(table.concat(c.screen(), "\n"):find("1/2 calls finished %d+s"))
    end)
  end
end)
