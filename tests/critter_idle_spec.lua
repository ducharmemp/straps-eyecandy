dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local scenes = require("straps_eyecandy.critter_scenes")
local chance = scenes.chance
local view = { rows = { 1 }, ends = { 1 }, lines = { "" }, left = 1, right = 80 }
local memory

local function frame(age, travelling)
  local spot = { name = age > 30000 and "sleep" or "rest", lnum = 1, x = 76, text = "rest" }
  scenes.pose(memory, view, spot, memory.still + age, 30000)
  if spot.on_draw and not travelling then spot.on_draw() end
  return spot
end

describe("Cinch at rest", function()
  before_each(function()
    memory = { scene = {}, still = 100 }
    scenes.chance = function() return true end
  end)
  after_each(function() scenes.chance = chance end)

  it("nods, startles and tries to keep eyes open before gathering bedding", function()
    assert.are.same({ "⟦-╹-⟧", "⟦-╻-⟧", "⟦°╹°⟧!", "⟦O╹O⟧", "⟦·╹·⟧", "⟦•╸•⟧╯," },
      { frame(21000).text, frame(21600).text, frame(22200).text, frame(22800).text, frame(23400).text, frame(24000).text })
  end)

  it("examines a semicolon and saves it across a run for the next nest", function()
    local found, held, tucked = frame(6000), frame(6700), frame(7500)
    frame(8100)
    scenes.update(memory.scene, true, false, {}, 9000)
    memory.still = 11000
    local saved, next_search, nest = memory.pocket, frame(6000), frame(24000)
    assert.are.same({ ";", ";╰⟦°╺°⟧", "⟦•╻•⟧;", ";", "rest", "⟦^╸^⟧╯;", true },
      { found.prop and found.prop.text, held.text, tucked.text, saved, next_search.text, nest.text, memory.pocket == nil })
  end)

  it("keeps the semicolon when work interrupts travel to the nest", function()
    memory.pocket = ";"
    frame(24000, true)
    scenes.update(memory.scene, true, false, {}, 24200)
    assert.are.same({ ";", true }, { memory.pocket, memory.scene.scatter == nil })
  end)
  it("keeps the semicolon until the nest fits", function()
    memory.pocket, view.ends[1] = ";", 75
    local narrow = frame(24000)
    scenes.update(memory.scene, true, false, {}, 24200)
    view.ends[1] = 1
    assert.is_nil(memory.scene.scatter)
    memory.still = 25000
    local saved, wide = memory.pocket, frame(24200)
    assert.are.same({ "rest", ";", "⟦^╸^⟧╯;", true }, { narrow.text, saved, wide.text, memory.pocket == nil })
  end)

  it("does not scatter a nest that no longer fits", function()
    frame(24000)
    view.ends[1] = 75
    frame(25600)
    view.ends[1] = 1
    scenes.update(memory.scene, true, false, {}, 26000)
    assert.is_nil(memory.scene.scatter)
  end)

  it("builds up a sneeze, recoils four cells and eases back", function()
    scenes.chance = function(n) return n == 5 end
    local breath, squint, recoil = frame(13000), frame(13600), frame(14200)
    assert.are.same({ "⟦·╹·⟧", "⟦>╹<⟧", "˙·", 72, 73, 74, 75, 76 },
      { breath.text, squint.text, recoil.prop and recoil.prop.text, recoil.x, frame(14900).x, frame(15200).x, frame(15500).x, frame(15799).x })
  end)

  it("keeps the semicolon when only the startled face appears", function()
    memory.pocket, view.ends[1] = ";", 75
    frame(24000)
    view.ends[1] = 1
    local wake = frame(38400)
    scenes.update(memory.scene, true, false, {}, 38600)
    assert.are.same({ "⟦°╹°⟧!", ";", true }, { wake.text, memory.pocket, memory.scene.scatter == nil })
  end)

  it("can lose the sneeze before recoil", function()
    local squint, pause, rest = frame(13600), frame(14200), frame(14900)
    assert.are.same({ "⟦>╹<⟧", "⟦°╻°⟧", 76, true, "rest" }, { squint.text, pause.text, pause.x, pause.prop == nil, rest.text })
  end)
end)
