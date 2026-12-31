local highlights = require("straps_eyecandy.highlights")
local palettes = require("straps_eyecandy.palette")
local M = { GROUPS = 1000, STEP = 4, LIGHTER = 0.55, DARKER = 0.5 }
local palette, version, fg, bg

local function current()
  if version == highlights.version then return end
  palette, version = palettes.new("StrapsEyecandyTint", M.GROUPS, M.STEP), highlights.version
  fg, bg = highlights.normal()
end

function M.full()
  return palette ~= nil and palette.count >= M.GROUPS
end

function M.restart()
  palette, version = nil, nil
end

function M.count()
  return palette and palette.count or 0
end

function M.group(color)
  current()
  local red, green, blue = highlights.channels(color)
  return palette.group(palettes.pack(red, green, blue, M.STEP))
end

function M.toward(color, amount)
  current()
  if amount >= 0 then return highlights.mix(color, fg, M.LIGHTER * math.min(1, amount)) end
  return highlights.mix(color, bg, M.DARKER * math.min(1, -amount))
end

function M.shaded(group, color, amount)
  if not color or amount == 0 then return group end
  return M.group(M.toward(color, amount))
end

return M
