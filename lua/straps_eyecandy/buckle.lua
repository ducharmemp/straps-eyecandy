local highlights = require("straps_eyecandy.highlights")
local config = require("straps_eyecandy.config")
local overlay = require("straps_eyecandy.overlay")
local palettes = require("straps_eyecandy.palette")
local M = { WIDTH = 48, HEIGHT = 18, FRAMES = 90, FRONT = 45, TURNS = 3, TICK_MS = 63 }
local api = vim.api
local ns = api.nvim_create_namespace("straps_eyecandy_buckle")
local GROUP = "StrapsEyecandyLogo"
local kinds, HUES = { "You", "Cinch", "Notice" }, 12
local FAR, NEAR, STEPS = 5.2, 0.006, 28
local abs, max, min, sqrt, floor = math.abs, math.max, math.min, math.sqrt, math.floor
local frames, groups, count, palette = {}, {}, 0, nil
local playing

function M.forget()
  frames, groups, count, palette = {}, {}, 0, nil
end

local function refresh()
  if palette then return end
  palette = { metal = { palettes.color_of(highlights.gradient("Cinch", 1)) } }
  for i = 0, HUES - 1 do
    local at = i * #kinds * highlights.STEPS / HUES
    palette[i] = { palettes.color_of(highlights.gradient(kinds[floor(at / highlights.STEPS) + 1], floor(at) % highlights.STEPS + 1)) }
  end
end

local function group_of(fore, back)
  local fg, bg = palettes.hex(unpack(fore)), back and palettes.hex(unpack(back)) or nil
  local key = fg .. (bg or "")
  if not groups[key] then
    count = count + 1
    groups[key] = GROUP .. count
    api.nvim_set_hl(0, groups[key], { fg = fg, bg = bg })
  end
  return groups[key]
end

local function box(x, y, z, bx, by, bz, round)
  local qx, qy, qz = abs(x) - bx, abs(y) - by, abs(z) - bz
  local ox, oy, oz = max(qx, 0), max(qy, 0), max(qz, 0)
  return sqrt(ox * ox + oy * oy + oz * oz) + min(max(qx, qy, qz), 0) - round
end

local function scene_at(turn)
  local ca, sa = math.cos(turn), math.sin(turn)
  local tilt = 0.45 * sa
  local cb, sb = math.cos(tilt), math.sin(tilt)
  return function(x, y, z)
    local x1, z1 = ca * x + sa * z, ca * z - sa * x
    local y1, z2 = cb * y + sb * z1, cb * z1 - sb * y
    local frame = max(box(x1, y1, z2, 0.8, 0.62, 0.08, 0.07), -box(x1, y1, z2, 0.52, 0.36, 1, 0.05))
    local prong = box(x1 - 0.05, y1, z2 - 0.14, 0.72, 0.045, 0.03, 0.03)
    local strap = box(x1, y1, z2 + 0.02 - 0.04 * math.sin(x1 * 5 + turn * 3), 1.75, 0.27, 0.012, 0.015)
    if frame < strap and frame < prong then return frame, "frame", x1 end
    if prong < strap then return prong, "prong", x1 end
    return strap, "strap", x1
  end
end

local function hit(scene, dx, dy, dz)
  local along, distance, part, x1 = 0, nil, nil, nil
  for _ = 1, STEPS do
    distance, part, x1 = scene(dx * along, dy * along, dz * along - 3.1)
    if distance < NEAR then break end
    along = along + distance * 0.9
    if along > FAR then return end
  end
  if distance <= 0.03 then return along, distance, part, x1 end
end

local function pixel(scene, turn, px, py)
  local high = M.HEIGHT * 2
  local u, v = (px - M.WIDTH / 2) / high * 2, -(py - M.HEIGHT) / high * 2
  local length = sqrt(u * u + v * v + 3.2)
  local dx, dy, dz = u / length, v / length, 1.79 / length
  local along, distance, part, x1 = hit(scene, dx, dy, dz)
  if not along then return end
  local x, y, z, e = dx * along, dy * along, dz * along - 3.1, 0.01
  local nx, ny, nz = scene(x + e, y, z) - distance, scene(x, y + e, z) - distance, scene(x, y, z + e) - distance
  local n = sqrt(nx * nx + ny * ny + nz * nz) + 1e-9
  local light = max(0, (nx * 0.45 + ny * 0.6 - nz * 0.66) / n)
  local shine = 160 * floor(light ^ 18 * 3 + 0.5) / 3
  local base = part == "strap" and palette[floor((x1 * 0.25 + turn / (2 * math.pi)) * HUES) % HUES] or palette.metal
  local shade = floor((0.22 + 0.78 * light) * 11 + 0.5) / 11
  return { min(255, base[1] * shade + shine), min(255, base[2] * shade + shine), min(255, base[3] * shade + shine) }, part
end

function M.parts(index)
  refresh()
  local turn = index / M.FRAMES * 2 * math.pi
  local scene, rows = scene_at(turn), {}
  for y = 1, M.HEIGHT * 2 do
    rows[y] = {}
    for col = 1, M.WIDTH do rows[y][col] = select(2, pixel(scene, turn, col, y - 1)) or "" end
  end
  return rows
end

function M.frame(index)
  refresh()
  if frames[index] then return frames[index] end
  local turn = index / M.FRAMES * 2 * math.pi
  local scene, frame = scene_at(turn), {}
  for row = 1, M.HEIGHT do
    local cells = {}
    for col = 1, M.WIDTH do
      local upper, lower = pixel(scene, turn, col, row * 2 - 2), pixel(scene, turn, col, row * 2 - 1)
      if upper or lower then cells[col] = { upper and "▀" or "▄", group_of(upper or lower, upper and lower or nil) } end
    end
    local text, marks = overlay.join(cells, M.WIDTH)
    frame[row] = { text = text, marks = marks }
  end
  frames[index] = frame
  return frame
end

local function show(logo, index)
  local lines = {}
  local frame = M.frame(index)
  for row, line in ipairs(frame) do lines[row] = logo.pad .. line.text end
  vim.bo[logo.buf].modifiable = true
  api.nvim_buf_set_lines(logo.buf, logo.row, logo.row + M.HEIGHT, false, lines)
  vim.bo[logo.buf].modifiable = false
  api.nvim_buf_clear_namespace(logo.buf, ns, 0, -1)
  for row, line in ipairs(frame) do
    for _, mark in ipairs(line.marks) do
      api.nvim_buf_set_extmark(logo.buf, ns, logo.row + row - 1, #logo.pad + mark[1], { end_col = #logo.pad + mark[2], hl_group = mark[3] })
    end
  end
  logo.index = index
end

local function halt(logo)
  if not logo.timer then return end
  logo.timer:stop()
  logo.timer:close()
  logo.timer = nil
end

function M.step()
  local logo = playing
  if not logo then return end
  if not api.nvim_buf_is_valid(logo.buf) then return M.stop() end
  if not config.values.animate then
    logo.left = 0
    show(logo, M.FRONT)
  end
  if logo.left == 0 then return halt(logo) end
  logo.left = logo.left - 1
  show(logo, (logo.index + 1) % M.FRAMES)
end

function M.spin()
  local logo = playing
  if not logo or not config.values.animate then return end
  logo.left = M.TURNS * M.FRAMES + (M.FRONT - logo.index) % M.FRAMES
  if logo.timer then return end
  logo.timer = vim.uv.new_timer()
  logo.timer:start(M.TICK_MS, M.TICK_MS, vim.schedule_wrap(function()
    if playing == logo and logo.timer then M.step() end
  end))
end

function M.stop()
  if playing then halt(playing) end
  playing = nil
end

function M.place(buf, row, pad)
  if playing and playing.buf == buf then
    playing.row, playing.pad = row, pad
    return show(playing, playing.index)
  end
  M.stop()
  playing = { buf = buf, left = 0 }
  playing.row, playing.pad = row, pad
  show(playing, M.FRONT)
  M.spin()
end

function M.running()
  return playing ~= nil and playing.timer ~= nil
end

function M.index()
  return playing and playing.index
end

return M
