local layout = require("straps_eyecandy.critter_view")
local M = {}

local function waiting(age, x)
  if age < 5000 then return end
  local beat = (age - 5000) % 6000
  if beat < 1440 then return beat % 360 < 180 and "⟦-╹-⟧╯" or "⟦-╹-⟧╴" end
  if beat < 2520 then return "⟦·╸·⟧╯◷" end
  if beat < 3600 then return vim.fn.screencol() < x + 2 and "⟦•╺•⟧?" or "⟦•╸•⟧?" end
end

function M.pose(memory, view, spot, t)
  local s = memory.scene
  local width = vim.api.nvim_win_get_width(view.win)
  if s.window ~= view.win then
    s.window, s.resize = view.win, nil
  elseif width ~= s.width then
    s.resize, s.shape = t, width < s.width and "⟦><⟧" or "⟦•══╹══•⟧"
  end
  s.width = width
  if not spot or spot.clickable or spot.scripted or spot.prop then return end
  local text
  if spot.name == "tug" and s.paused then
    text = waiting(t - s.paused, spot.x)
  elseif spot.priority or spot.name == "cheer" then
    return
  elseif spot.name == "work" and spot.tool == "read_file" and s.calls[spot.id] and t - s.calls[spot.id].at >= 3000 then
    text = "⟦⊙╹⊙⟧▤"
  elseif s.resize and t - s.resize < 540 then
    text = s.shape
  end
  if not text then return end
  local from, to = layout.free(view, spot.lnum, vim.api.nvim_strwidth(text), spot.up)
  if from then
    spot.scripted, spot.text, spot.x = true, text, math.max(from, math.min(to, spot.x))
  end
end

return M
