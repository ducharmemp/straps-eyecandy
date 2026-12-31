dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local reactions = require("straps_eyecandy.critter_reactions")
local scenes = require("straps_eyecandy.critter_scenes")
local memory, view

local function frame(t, name, options)
  local spot = vim.tbl_extend("force", { name = name, lnum = 1, x = 12, text = name, pose_at = t }, options or {})
  reactions.pose(memory, view, spot, t)
  return spot
end

describe("Cinch reactions", function()
  before_each(function()
    memory = { scene = { calls = {} } }
    view = { win = vim.api.nvim_get_current_win(), left = 1, right = 40, rows = { 1 }, ends = { 3 }, lines = { 1 } }
  end)

  it("taps, checks the watch, looks left toward the cursor and resumes tugging", function()
    scenes.update(memory.scene, true, true, {}, 100)
    local faces = {}
    for _, t in ipairs({ 5499, 5500, 5860, 6940, 8380, 9820 }) do
      local spot = frame(t, "tug", { priority = true })
      faces[#faces + 1] = spot.priority and spot.text
    end
    assert.same({ "tug", "⟦-╹-⟧╯", "⟦-╹-⟧╴", "⟦·╸·⟧╯◷", "⟦•╺•⟧?", "tug" }, faces)
  end)

  it("counts active read time and removes spectacles when the call ends", function()
    local call = { id = 1, tool = "read_file" }
    local function read(t, asked, done)
      scenes.update(memory.scene, true, asked, done and {} or { call }, t)
      return frame(t, asked and "tug" or "work", call).text
    end
    assert.same({ "work", "tug", "work", "work", "⟦⊙╹⊙⟧▤", "work" },
      { read(0), read(500, true), read(1000), read(3200), read(3500), read(3600, false, true) })
  end)

  it("squashes then stretches within the available row and recovers", function()
    frame(0, "rest")
    memory.scene.width = memory.scene.width + 1
    local squash = frame(100, "rest")
    memory.scene.width = memory.scene.width - 1
    local stretch = frame(200, "rest", { x = 36 })
    assert.same({ "⟦><⟧", "⟦•══╹══•⟧", 32, true, "⟦•══╹══•⟧", "rest" },
      { squash.text, stretch.text, stretch.x, stretch.scripted, frame(919, "rest", { x = 36 }).text, frame(920, "rest").text })
  end)

  it("leaves priority scenes and narrow rows alone while stretching", function()
    frame(0, "rest")
    memory.scene.width = memory.scene.width - 1
    local alert = frame(100, "shock", { priority = true })
    local script = frame(120, "rest", { scripted = true })
    view.right = 10
    assert.same({ "shock", "rest", "rest" }, { alert.text, script.text, frame(130, "rest", { x = 5 }).text })
  end)
end)
