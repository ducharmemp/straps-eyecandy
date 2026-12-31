local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function start(size)
  c = H.child({ home = false, critter = true }, size or { 110, 48 })
  c.session()
  c.lua([[
    _G.critter = require("straps_eyecandy.critter")
    _G.state = require("straps.state")
    _G.clock, _G.kids = 0, {}
    _G.critter.now = function() return _G.clock end
    _G.critter.setup()
    require("straps_eyecandy.critter_scenes").chance = function() return false end
    local loop = require("straps.loop")
    loop.running = function(buf) return buf == _G.s end
    loop.running_sessions = function() return _G.kids end
    _G.state.append(_G.s, "user", nil, "question")
    vim.api.nvim_win_set_cursor(0, { _G.state.transcript_end(_G.s), 0 })
    _G.state.append(_G.s, "assistant", nil, "answer")
    _G.kid = _G.state.new_session({})
    vim.b[_G.kid].straps_parent = _G.s
    _G.kids = { _G.kid }
    _G.critter.frame()
  ]])
end

local function frame(ms)
  return c.lua([[
    local target = _G.clock + ...
    while _G.clock + 35 < target do
      _G.clock = _G.clock + 35
      _G.critter.frame()
    end
    _G.clock = target
    _G.critter.frame()
    vim.cmd("redraw")
    local result = {}
    for _, sprite in ipairs(_G.critter.sprites()) do
      local text = ""
      for col = sprite.col, sprite.col + sprite.width - 1 do text = text .. vim.fn.screenstring(sprite.row, col) end
      sprite.text = text
      result[sprite.key == "main" and "main" or sprite.name] = sprite
    end
    return result
  ]], ms)
end

local function record(ms)
  return c.lua([[
    local samples, finish = {}, _G.clock + ...
    while _G.clock < finish do
      _G.clock = _G.clock + 35
      local sample = { at = _G.clock, delay = _G.critter.frame() }
      vim.cmd("redraw")
      for _, sprite in ipairs(_G.critter.sprites()) do
        local text = ""
        for col = sprite.col, sprite.col + sprite.width - 1 do text = text .. vim.fn.screenstring(sprite.row, col) end
        local key = sprite.key == "main" and "main" or sprite.key == _G.kids2 and "second" or sprite.name
        sample[key] = { text = text, row = sprite.row, col = sprite.col, name = sprite.name, tool = sprite.tool }
      end
      samples[#samples + 1] = sample
    end
    return samples
  ]], ms)
end

local function holds(samples, key, text)
  local out, last = {}, nil
  for _, sample in ipairs(samples) do
    local one = sample[key]
    if one and (not text or one.text == text) then
      if not last or last.text ~= one.text or last.col ~= one.col or last.row ~= one.row then
        last = { text = one.text, row = one.row, col = one.col, at = sample.at }
        out[#out + 1] = last
      end
      last.ms = sample.at - last.at + 35
    else
      last = nil
    end
  end
  return out
end

local function travel()
  frame(2000)
  c.lua([[
    _G.state.append(_G.s, "assistant", nil, ("line\n"):rep(12))
    _G.state.append(_G.s, "tool_use", { id = "a", name = "bash" }, "{}")
  ]])
  return frame(0).main
end

after_each(function() c.stop() end)

describe("Cinch during travel", function()
  it("keeps the departure and high five across switches between splits", function()
    start()
    local born = frame(0).child
    local opening = frame(250).child
    c.lua([[vim.cmd("split")]])
    local leaving = frame(240).child
    local patrol = frame(240).child
    c.lua([[_G.kids = {}]])
    local back = frame(0).child
    c.lua([[vim.cmd("wincmd p")]])
    local greeting = frame(490)
    local fading = frame(910).child
    local gone = frame(245).child == nil
    assert.are.same({ "·", "(", "()", true, "(•)", "(•)", "╯✦╰(^)", true, 1, "·", true },
      { born.text, opening.text, leaving.text, leaving.col > born.col, patrol.text, back.text, greeting.child.text,
        greeting.child.row == greeting.main.row, greeting.child.col - greeting.main.col - greeting.main.width, fading.text, gone })
  end)

  it("shoos a lingering loop, welcomes it back and lets it fade", function()
    start()
    frame(2000)
    c.lua([[
      require("straps_eyecandy.critter_scenes").chance = function(n) return n == 6 end
      _G.kids = {}
    ]])
    frame(0)
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function() return false end]])
    local five, shoo, back, settled = frame(490).child, frame(900).child, frame(900).child, frame(720)
    local fading, gone = frame(1800).child, frame(250).child
    assert.are.same({ "╯✦╰(^)", "╯» (°)", "╮ (•)", "╰♥(^)", true, 1, "·", true },
      { five.text, shoo.text, back.text, settled.child.text, settled.child.row == settled.main.row,
        settled.child.col - settled.main.col - settled.main.width, fading.text, gone == nil })
  end)
  it("follows the walking parent and misses the high five after it arrives", function()
    start()
    travel()
    frame(325)
    c.lua([[
      require("straps_eyecandy.critter_scenes").chance = function(n) return n == 5 end
      _G.kids = {}
    ]])
    local following = frame(0)
    local samples = record(5000)
    local miss = holds(samples, "child", "╯ ╱(°)")
    assert.are.same({ "(•)", true, 1, true, true },
      { following.child.text, following.child.row == following.main.row, #miss, miss[1].ms >= 800, samples[#samples].child == nil })
    assert.are.equal(samples[#samples].main.row, miss[1].row)
  end)
  it("shows the permission gesture on the first frame of an interruption", function()
    start()
    local first = travel()
    local moving = frame(550).main
    c.lua([[require("straps_eyecandy.session").needs_permission = function() return true end]])
    c.lua([[_G.kids = {}]])
    local interrupted = frame(0).main
    local blocked = frame(225)
    assert.are.same({ true, "tug", "⟦>╸<⟧╯", true }, { moving.row > first.row, interrupted.name, interrupted.text, blocked.child == nil })
  end)
  it("shows shock on the first frame after a failure during travel", function()
    start()
    travel()
    frame(550)
    c.lua([[_G.state.append(_G.s, "tool_result", { id = "a", is_error = true }, "failed")]])
    local failed = frame(0).main
    assert.are.same({ "shock", "⟦°╹°⟧!" }, { failed.name, failed.text })
  end)
end)

describe("Cinch's timing", function()
  local function count(list, text)
    return #vim.tbl_filter(function(one) return one.text == text end, list)
  end

  local function ask()
    c.lua([=[
      local session = require("straps_eyecandy.session")
      _G.needs = session.needs_permission
      session.needs_permission = function() return true end
    ]=])
  end

  local function answer()
    c.lua([=[require("straps_eyecandy.session").needs_permission = _G.needs]=])
  end

  it("fishes between whole poses and keeps a greeting loop in place", function()
    start()
    c.lua([=[_G.state.append(_G.s, "tool_use", { id = "a", name = "bash" }, "{}")
      require("straps_eyecandy.critter_scenes").chance = function(n) return n == 3 end]=])
    frame(9300)
    c.lua("_G.kids = {}")
    local samples = record(9000)
    local five, fished = holds(samples, "child", "╯✦╰(^)"), false
    assert.is_true(#five == 1 and five[1].ms >= 800, vim.inspect(five))
    local poses = holds(samples, "main")
    for i = 2, #poses - 1 do
      fished = fished or poses[i].text:find("╱─┐", 1, true) ~= nil
      assert.is_true(poses[i].ms >= 350, vim.inspect(poses[i]))
    end
    assert.is_true(fished)
  end)

  it("visits every call, also those inside one closed fold", function()
    start()
    c.lua([=[
      _G.kids = {}
      for _, tool in ipairs({ "bash", "edit_file", "read_file" }) do _G.state.append(_G.s, "tool_use", { id = tool, name = tool }, "{}") end
      local blocks = {}
      for _, block in ipairs(_G.state.list_blocks(_G.s)) do if block.kind == "tool_use" then blocks[#blocks + 1] = block.marker_lnum end end
      vim.wo.foldmethod = "manual"
      vim.cmd("normal! zE")
      vim.cmd(blocks[1] .. "," .. blocks[3] - 1 .. "fold")
    ]=])
    local order, since = {}, {}
    for _, sample in ipairs(record(10500)) do
      local tool = sample.main and sample.main.name == "work" and sample.main.tool
      if tool and tool ~= order[#order] then order[#order + 1], since[#since + 1] = tool, sample.at end
    end
    assert.are.same({ "bash", "edit_file", "read_file", "bash" }, vim.list_slice(order, 1, 4))
    for i = 2, 4 do assert.is_true(math.abs(since[i] - since[i - 1] - 2520) <= 35, vim.inspect(since)) end
  end)

  it("sways a belt loop slowly and blinks once per cycle", function()
    start()
    frame(720)
    local samples = record(2880 * 2)
    local columns, mixed, blinks, was, since = {}, 0, 0, nil, nil
    for _, sample in ipairs(samples) do
      local one = sample.child
      if was then
        if one.col ~= was.col and one.text ~= was.text then mixed = mixed + 1 end
        if one.text == "(-)" and was.text ~= "(-)" then blinks = blinks + 1 end
      end
      if not was or one.col ~= was.col then
        if since then columns[#columns + 1] = sample.at - since end
        since = sample.at
      end
      was = one
    end
    table.remove(columns, 1)
    assert.are.same({ 0, 2 }, { mixed, blinks })
    local sway = {}
    for _, one in ipairs(holds(samples, "child", "(•)")) do sway[#sway + 1] = one.col end
    for _, one in ipairs(holds(samples, "child", "(-)")) do
      assert.are.same({ math.min(unpack(sway)) + 1, true }, { one.col, math.abs(one.ms - 180) <= 40 })
    end
    assert.is_true(#columns >= 5 and math.min(unpack(columns)) >= 700, vim.inspect(columns))
  end)

  it("holds the high five still while Cinch thinks", function()
    start()
    frame(3000)
    c.lua([[_G.kids = {}]])
    local five = holds(record(2000), "child", "╯✦╰(^)")
    assert.is_true(#five == 1 and five[1].ms >= 800, vim.inspect(five))
  end)

  it("waits for Cinch before the high five when the spawn call closes as the loop leaves", function()
    start()
    c.lua([[
      _G.state.append(_G.s, "assistant", nil, ("line\n"):rep(12))
      _G.state.append(_G.s, "tool_use", { id = "a", name = "spawn" }, "{}")
    ]])
    frame(3000)
    c.lua([[_G.state.append(_G.s, "tool_result", { id = "a" }, "out") _G.kids = {}]])
    local samples = record(5000)
    local five = holds(samples, "child", "╯✦╰(^)")
    assert.is_true(#five == 1 and five[1].ms >= 800, vim.inspect(five))
    assert.are.equal(samples[#samples].main.row, five[1].row)
  end)

  it("keeps each returning loop in its lane", function()
    start()
    c.lua([[
      _G.kids2 = _G.state.new_session({})
      vim.b[_G.kids2].straps_parent = _G.s
      _G.kids = { _G.kid, _G.kids2 }
    ]])
    frame(3000)
    c.lua([[_G.kids = { _G.kid }]])
    local samples = record(900)
    c.lua([[_G.kids = {}]])
    vim.list_extend(samples, record(3000))
    local first, second = holds(samples, "second", "╯✦╰(^)"), holds(samples, "child", "╯✦╰(^)")
    assert.is_true(#first == 1 and #second == 1 and first[1].ms >= 800 and second[1].ms >= 800, vim.inspect({ first, second }))
    assert.are.equal(7, second[1].col - first[1].col)
  end)

  it("stays at one call and beside the paper pile during a high five, then visits the next call", function()
    start()
    c.lua([[for _, id in ipairs({ "a", "b", "d" }) do _G.state.append(_G.s, "tool_use", { id = id, name = "spawn" }, "{}") end]])
    frame(4000)
    c.lua([[_G.kids = {} require("straps_eyecandy.critter_scenes").chance = function(n) return n == 6 end]])
    local samples = record(9000)
    local rows, piled, later = {}, 0, {}
    for _, sample in ipairs(samples) do
      if sample.child and sample.child.text ~= "(•)" then
        rows[sample.main.row] = true
        if sample.main.text == "▤▤⟦• •⟧▤▤" then piled = piled + 1 end
      elseif not sample.child then
        later[sample.main.row] = true
      end
    end
    assert.are.equal(1, vim.tbl_count(rows))
    assert.is_true(piled * 35 >= 4000, tostring(piled))
    assert.is_true(vim.tbl_count(later) >= 2)
  end)

  it("lets a loop leave without a high five when Cinch stays busy", function()
    start()
    frame(3000)
    c.lua([[local scenes = require("straps_eyecandy.critter_scenes") local pose = scenes.pose
      scenes.pose = function(memory, view, spot, ...) pose(memory, view, spot, ...) spot.celebrating = true end _G.kids = {}]])
    local samples = record(4000)
    local seen = holds(samples, "child", "(•)")
    local last = seen[#seen]
    assert.are.same({ 0, true, true },
      { #holds(samples, "child", "╯✦╰(^)"), last.at + last.ms - samples[1].at >= 3400, samples[#samples].child == nil })
  end)

  it("drops a returning loop for good when Cinch needs permission", function()
    start()
    frame(3000)
    c.lua([[_G.kids = {}]])
    frame(600)
    ask()
    local blocked = frame(100).child
    answer()
    assert.are.same({ true, 0 }, { blocked == nil, #holds(record(600), "child") })
  end)

  it("starts a tool on its first pose after a walk and after a permission request, and holds each pose", function()
    start()
    c.lua([[
      _G.kids = {}
      _G.state.append(_G.s, "assistant", nil, ("line\n"):rep(6))
      _G.state.append(_G.s, "tool_use", { id = "a", name = "read_file" }, "{}")
    ]])
    local first = record(5500)
    ask()
    frame(1000)
    c.lua([[_G.state.append(_G.s, "tool_use", { id = "b", name = "read_file" }, "{}")
      _G.state.append(_G.s, "tool_result", { id = "a" }, "out")]])
    answer()
    for _, samples in ipairs({ first, record(5500) }) do
      local target, poses = samples[#samples].main, {}
      for _, one in ipairs(holds(samples, "main")) do
        if one.row == target.row and one.col == target.col then poses[#poses + 1] = one end
      end
      assert.are.same({ "⟦•╸•⟧▤", "⟦•╸•⟧▥", "⟦⊙╹⊙⟧▤" }, { poses[1].text, poses[2].text, poses[#poses].text })
      for i = 1, #poses - 1 do assert.is_true(poses[i].ms >= 700 and poses[i].ms <= 800, vim.inspect(poses)) end
    end
  end)

  it("restarts the startled poses at a second failure", function()
    start()
    frame(3000)
    c.lua([[for _, id in ipairs({ "a", "b" }) do _G.state.append(_G.s, "tool_use", { id = id, name = "bash" }, "{}") end
      _G.state.append(_G.s, "tool_result", { id = "a", is_error = true }, "failed")]])
    frame(0)
    local before = frame(500).main.text
    c.lua([[_G.state.append(_G.s, "tool_result", { id = "b", is_error = true }, "failed")]])
    local again = frame(0).main.text
    local still, turned = frame(340).main.text, frame(30).main.text
    assert.are.same({ "⟦>╻<⟧!", "⟦°╹°⟧!", "⟦°╹°⟧!", "⟦>╻<⟧!" }, { before, again, still, turned })
  end)

  it("holds every cheer pose after a one-line answer", function()
    start()
    c.lua([[_G.kids = {}]])
    frame(3000)
    c.lua([[require("straps.loop").running = function() return false end vim.b[_G.s].straps_run_reason = "ok"]])
    local samples = vim.tbl_filter(function(sample) return sample.main and sample.main.name == "cheer" end, record(2300))
    local goal = samples[#samples].main
    local poses = vim.tbl_filter(function(one) return one.col == goal.col and one.row == goal.row end, holds(samples, "main"))
    assert.is_true(#poses >= 4 and count(poses, "⟦^╹^⟧╮") >= 2, vim.inspect(poses))
    for _, pose in ipairs(poses) do assert.is_true(pose.ms >= 350, vim.inspect(poses)) end
  end)

  local SLIP = { "⟦°╹°⟧!", "╭⟦>╻<⟧", "╱⟦°╻°⟧", "╲⟦°╻°⟧", "╭⟦>╻<⟧", "⟦^╹^⟧╯" }

  local function slips()
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function(n) return n == 4 end
      local loop = require("straps.loop") local running = loop.running
      loop.running = function() return false end _G.critter.frame() loop.running = running]])
  end

  local function columns_of(samples, key)
    local out = {}
    for _, sample in ipairs(samples) do
      local one = sample[key]
      if one and one.text ~= "(•)" and one.text ~= "·" then out[one.col] = true end
    end
    return vim.tbl_keys(out)
  end

  it("plays the whole slip on one cell and crawls on from it", function()
    start()
    c.lua("_G.kids = {}")
    slips()
    local poses, slip, after = holds(record(12000), "main"), {}, nil
    for _, one in ipairs(poses) do
      if #slip == #SLIP and not after then after = one end
      if not after and one.text == SLIP[#slip + 1] then slip[#slip + 1] = one end
    end
    assert.are.equal(#SLIP, #slip)
    for _, one in ipairs(slip) do
      assert.are.same({ slip[1].row, slip[1].col, true }, { one.row, one.col, one.ms >= 550 })
    end
    assert.is_true(math.abs(after.col - slip[1].col) <= 1, after.col .. " after " .. slip[1].col)
  end)

  for _, leave_at in ipairs({ 4600, 5500 }) do
    it("keeps the slip and the high five apart when a loop leaves at " .. leave_at, function()
      start()
      slips()
      frame(leave_at)
      c.lua("_G.kids = {}")
      local samples, slipped, both = record(9000), 0, 0
      for _, sample in ipairs(samples) do
        local slipping = vim.tbl_contains(SLIP, sample.main.text)
        if slipping then slipped = slipped + 1 end
        if slipping and sample.child and sample.child.text == "╯✦╰(^)" then both = both + 1 end
      end
      local five = holds(samples, "child", "╯✦╰(^)")
      assert.is_true(both == 0 and slipped * 35 >= 2900 and #five == 1 and five[1].ms >= 800, vim.inspect({ both, slipped, five }))
    end)
  end

  local function fail(id)
    return ([[_G.state.append(_G.s, "tool_use", { id = "%s", name = "bash" }, "{}")
      _G.state.append(_G.s, "tool_result", { id = "%s", is_error = true }, "failed")]]):format(id, id)
  end
  local acts = {
    { name = "tug", ms = 540, first = "⟦>╸<⟧╯", begin = function() ask() end },
    { name = "shrug", ms = 540, first = "╮⟦•╸•⟧╭", begin = function()
      c.lua([[require("straps_eyecandy.effects").on_denied(_G.s, "bash")]])
    end },
    { name = "shock", ms = 360, first = "⟦°╹°⟧!", begin = function() c.lua(fail("a")) end },
    { name = "sew", ms = 360, first = "⟦•╸•⟧╲", begin = function()
      c.lua(fail("a"))
      frame(1500)
      c.lua([[_G.state.append(_G.s, "tool_use", { id = "b", name = "bash" }, "{}")
        _G.state.append(_G.s, "tool_result", { id = "b" }, "out")]])
    end },
  }
  for tool, ms in pairs({ spawn = 720, edit_file = 540, bash = 360, unknown = 540 }) do
    acts[#acts + 1] = { name = "work", tool = tool, ms = ms, begin = function()
      c.lua([[_G.state.append(_G.s, "tool_use", { id = "a", name = ... }, "{}")]], tool)
    end }
  end
  for _, act in ipairs(acts) do
    it(("holds each %s pose %d ms%s"):format(act.name, act.ms, act.tool and " for " .. act.tool or ""), function()
      start()
      c.lua("_G.kids = {}")
      frame(3010)
      act.begin()
      local samples = vim.tbl_filter(function(sample) return sample.main and sample.main.name == act.name end, record(3500))
      local goal = samples[#samples].main
      samples = vim.tbl_filter(function(sample) return sample.main.row == goal.row and sample.main.col == goal.col end, samples)
      local poses = holds(samples, "main")
      if act.first then assert.are.equal(act.first, poses[1].text) end
      assert.is_true(#poses >= 4, vim.inspect(poses))
      for i = 1, #poses - 1 do assert.is_true(math.abs(poses[i].ms - act.ms) <= 35, vim.inspect(poses)) end
      for _, sample in ipairs(samples) do assert.are.equal(70, sample.delay) end
    end)
  end

  it("draws a resting Cinch every 180 ms", function()
    start()
    c.lua([[_G.kids = {} require("straps.loop").running = function() return false end]])
    frame(3000)
    for _, sample in ipairs(record(500)) do assert.are.same({ "rest", 180 }, { sample.main.name, sample.delay }) end
  end)

  it("keeps a lingering loop on one column beside Cinch as its tool poses change width", function()
    for tool, wait in pairs({ edit_file = 3000, bash = 12500 }) do
      start()
      c.lua([[_G.state.append(_G.s, "tool_use", { id = "a", name = ... }, "{}")
        require("straps_eyecandy.critter_scenes").chance = function(n) return n == 3 or n == 6 end]], tool)
      frame(wait)
      c.lua("_G.kids = {}")
      local samples = record(5500)
      assert.are.equal(1, #columns_of(samples, "child"), tool)
      assert.is_true(#holds(samples, "child", "╰♥(^)") == 1)
      c.stop()
    end
    start()
  end)

  it("keeps a loop's sway in step when its sibling leaves", function()
    start()
    c.lua([[
      _G.kids2 = _G.state.new_session({})
      vim.b[_G.kids2].straps_parent = _G.s
      _G.kids = { _G.kid, _G.kids2 }
    ]])
    local samples = record(4000)
    c.lua("_G.kids = { _G.kids2 }")
    vim.list_extend(samples, record(8000))
    local blinks = holds(samples, "second", "(-)")
    assert.are.equal(4, #blinks)
    for i = 2, #blinks do assert.is_true(math.abs(blinks[i].at - blinks[i - 1].at - 2880) <= 35, vim.inspect(blinks)) end
  end)

  for _, how in ipairs({ "session", "split" }) do
    it("starts a tool on its first pose again after a change of " .. how, function()
      start()
      c.lua([[_G.kids = {} _G.state.append(_G.s, "tool_use", { id = "a", name = "spawn" }, "{}")]])
      local arrived
      for _ = 1, 100 do
        local main = frame(35).main
        if main.text == "⟦•╹•⟧╮" then arrived = true break end
      end
      assert.is_true(arrived)
      if how == "session" then
        c.lua("vim.cmd.tabnew()")
        frame(0)
        c.lua("_G.clock = _G.clock + 1440 vim.cmd.tabprevious()")
      else
        c.lua("vim.cmd.split()")
      end
      assert.are.same({ "⟦•╹•⟧╯", "⟦•╹•⟧╯", "⟦•╹•⟧╮" }, { frame(0).main.text, frame(680).main.text, frame(60).main.text })
    end)
  end

  it("does not stop for a loop that has no room beside it", function()
    start({ 44, 48 })
    frame(700)
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function(n) return n == 6 end _G.kids = {}]])
    local samples, longest = record(3000), 0
    for _, one in ipairs(holds(samples, "main")) do longest = math.max(longest, one.ms) end
    assert.are.same({ 0, true }, { #holds(samples, "child", "╯✦╰(^)"), longest <= 800 })
  end)
end)
