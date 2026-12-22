local highlights = require("straps_eyecandy.highlights")
local M = {}
local api = vim.api
local floor, max, min = math.floor, math.max, math.min

function M.pack(red, green, blue)
  local function part(value) return max(0, min(15, floor(value / 17 + 0.5))) end
  return part(red) * 256 + part(green) * 16 + part(blue)
end

function M.unpack(color)
  return floor(color / 256) * 17, floor(color / 16) % 16 * 17, color % 16 * 17
end

function M.hex(red, green, blue)
  return ("#%02x%02x%02x"):format(floor(red), floor(green), floor(blue))
end

local function cube(color)
  local function level(value) return floor(value / 51 + 0.5) end
  local red, green, blue = M.unpack(color)
  return 16 + 36 * level(red) + 6 * level(green) + level(blue)
end

local function far(a, b)
  local r1, g1, b1 = M.unpack(a)
  local r2, g2, b2 = M.unpack(b)
  return (r1 - r2) ^ 2 + (g1 - g2) ^ 2 + (b1 - b2) ^ 2
end

function M.new(prefix, limit)
  local palette = { count = 0 }
  local groups, made = {}, {}
  local function nearest(color)
    local best, name
    for _, known in ipairs(made) do
      local distance = far(color, known.color)
      if not best or distance < best then best, name = distance, known.name end
    end
    return name
  end
  function palette.group(color)
    if groups[color] then return groups[color] end
    local name
    if palette.count >= limit then name = nearest(color) else
      palette.count = palette.count + 1
      name = prefix .. palette.count
      api.nvim_set_hl(0, name, { fg = M.hex(M.unpack(color)), ctermfg = cube(color) })
      made[#made + 1] = { color = color, name = name }
    end
    groups[color] = name
    return name
  end
  return palette
end

function M.color_of(group)
  return highlights.channels(api.nvim_get_hl(0, { name = group, link = false }).fg or 0xc0c0c0)
end

return M
