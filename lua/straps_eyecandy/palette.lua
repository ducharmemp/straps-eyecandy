local highlights = require("straps_eyecandy.highlights")
local M = { STEP = 17 }
local UNLIKE = 3 * 255 ^ 2 + 1
local api = vim.api
local floor, max, min = math.floor, math.max, math.min

local function levels(step)
  return floor(255 / step) + 1
end

function M.pack(red, green, blue, step)
  step = step or M.STEP
  local count = levels(step)
  local most = count - 1
  red, green, blue = min(most, floor(red / step + 0.5)), min(most, floor(green / step + 0.5)), min(most, floor(blue / step + 0.5))
  return (max(0, red) * count + max(0, green)) * count + max(0, blue)
end

function M.unpack(color, step)
  step = step or M.STEP
  local count = levels(step)
  return floor(color / (count * count)) * step, floor(color / count) % count * step, color % count * step
end

function M.hex(red, green, blue)
  return ("#%02x%02x%02x"):format(floor(red), floor(green), floor(blue))
end

local function cube(red, green, blue)
  local function level(value) return floor(value / 51 + 0.5) end
  return 16 + 36 * level(red) + 6 * level(green) + level(blue)
end

function M.new(prefix, limit, step)
  local palette = { count = 0 }
  local groups, made = {}, {}
  local function far(a, b)
    local r1, g1, b1 = M.unpack(a, step)
    local r2, g2, b2 = M.unpack(b, step)
    return (r1 - r2) ^ 2 + (g1 - g2) ^ 2 + (b1 - b2) ^ 2
  end
  local function nearest(color, back)
    local best, name
    for _, known in ipairs(made) do
      local distance = far(color, known.color)
      if back and known.back then distance = distance + far(back, known.back) elseif back or known.back then distance = distance + UNLIKE end
      if not best or distance < best then best, name = distance, known.name end
    end
    return name
  end
  local function create(color, back)
    palette.count = palette.count + 1
    local name = prefix .. palette.count
    local spec = { fg = M.hex(M.unpack(color, step)), ctermfg = cube(M.unpack(color, step)) }
    if back then spec.bg, spec.ctermbg = M.hex(M.unpack(back, step)), cube(M.unpack(back, step)) end
    api.nvim_set_hl(0, name, spec)
    made[#made + 1] = { color = color, back = back, name = name }
    return name
  end
  function palette.group(color, back)
    local key = back and color .. ":" .. back or color
    if not groups[key] then groups[key] = palette.count >= limit and nearest(color, back) or create(color, back) end
    return groups[key]
  end
  return palette
end

function M.color_of(group)
  return highlights.channels(api.nvim_get_hl(0, { name = group, link = false }).fg or 0xc0c0c0)
end

return M
