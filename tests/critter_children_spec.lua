local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

local function start()
  c = H.child({ home = false, critter = true }, { 110, 48 })
  c.session()
  c.lua([[
    _G.critter = require("straps_eyecandy.critter")
    _G.state = require("straps.state")
    _G.clock, _G.kids = 0, {}
    _G.critter.now = function() return _G.clock end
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
    _G.clock = _G.clock + ...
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
    local opening = frame(180).child
    c.lua([[vim.cmd("split")]])
    local leaving = frame(170).child
    local patrol = frame(100).child
    c.lua([[_G.kids = {}]])
    local back = frame(0).child
    c.lua([[vim.cmd("wincmd p")]])
    local greeting = frame(225)
    local fading = frame(175).child
    local gone = frame(50).child == nil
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
    local five, shoo, back, settled = frame(225).child, frame(225).child, frame(300).child, frame(250)
    local fading, gone = frame(750).child, frame(50).child
    assert.are.same({ "╯✦╰(^)", "╯» (°)", "╮ (•)", "╰♥(^)", true, 1, "·", true },
      { five.text, shoo.text, back.text, settled.child.text, settled.child.row == settled.main.row,
        settled.child.col - settled.main.col - settled.main.width, fading.text, gone == nil })
  end)
  it("keeps a missed high five beside the moving parent", function()
    start()
    local first = travel()
    frame(325)
    c.lua([[
      require("straps_eyecandy.critter_scenes").chance = function(n) return n == 5 end
      _G.kids = {}
    ]])
    frame(0)
    c.lua([[require("straps_eyecandy.critter_scenes").chance = function() return false end]])
    local a, b = frame(225), frame(125)
    assert.are.same({ true, "╯ ╱(°)", true, 1, true, "╯ ╱(°)", true, 1 },
      { a.main.row > first.row, a.child.text, a.child.row == a.main.row, a.child.col - a.main.col - a.main.width,
        b.main.row > a.main.row, b.child.text, b.child.row == b.main.row, b.child.col - b.main.col - b.main.width })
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
