local overlay = require("straps_eyecandy.overlay")
local M = { DURATION_MS = 300, HOLD_MS = 60, WIDTH = 49 }

function M.text(progress)
  local gap = math.floor(10 * (1 - math.min(1, progress)) ^ 2 + 0.5)
  local strap = ("━"):rep(22 - gap)
  return strap .. "⟦" .. (gap == 0 and "═══" or "═" .. (" "):rep(2 * gap + 1) .. "═") .. "⟧" .. strap
end

function M.play(row, col, bands)
  if row < 1 or col < 1 or col + M.WIDTH - 1 > vim.o.columns then return end
  local function draw(self, elapsed)
    local text, marks = M.text(elapsed / M.DURATION_MS), {}
    for _, band in ipairs(bands(text, 0)) do marks[#marks + 1] = { 0, unpack(band) } end
    overlay.show(self, { text }, marks)
  end
  overlay.play({ kind = "fasten", ends_on_key = true, row = row, col = col, width = M.WIDTH, height = 1,
    duration = M.DURATION_MS + M.HOLD_MS, draw = draw })
end

return M
