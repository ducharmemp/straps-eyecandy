local overlay = require("straps_eyecandy.overlay")
local M = { DURATION_MS = 1500, MOST = 3 }
local FLY, TIGHTEN, LET_GO = 550, 1000, 1250

local dots = { { 0x01, 0x08 }, { 0x02, 0x10 }, { 0x04, 0x20 }, { 0x40, 0x80 } }

local function shape(t)
  local flown = math.min(1, t / FLY)
  local head = 1 - (1 - flown) ^ 2
  local slack = t < FLY and 1 or math.max(0, 1 - (t - FLY) / (TIGHTEN - FLY))
  local hum = t > FLY and t < LET_GO and math.exp(-(t - FLY) / 250) * math.sin((t - FLY) / 28) * 0.25 or 0
  local tail = math.max(0, (t - LET_GO) / (M.DURATION_MS - LET_GO))
  return tail, head, slack ^ 2 + hum
end

function M.cells(from, to, t, group, width, height)
  local tail, head, sag = shape(t)
  local bits, cells = {}, {}
  local x1, y1, x2, y2 = from.col * 2, from.row * 4, to.col * 2, to.row * 4
  local depth = math.min(28, math.abs(x2 - x1) * 0.18 + 6)
  for i = 1, 19 do
    local u = i / 20
    depth = math.min(depth, (y1 + (y2 - y1) * u) / (4 * u * (1 - u)))
  end
  local points = math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1), 20) * 1.5)
  for i = 0, points do
    local u = tail + (head - tail) * i / points
    local x = math.floor(x1 + (x2 - x1) * u + 0.5)
    local y = y1 + (y2 - y1) * u - depth * sag * 4 * u * (1 - u)
    for thick = 0, 1 do
      local dot_y = math.floor(y + 0.5) + thick
      local row, col = math.floor(dot_y / 4) + 1, math.floor(x / 2) + 1
      if row >= 1 and row <= height and col >= 1 and col <= width then
        bits[row] = bits[row] or {}
        bits[row][col] = bit.bor(bits[row][col] or 0, dots[dot_y % 4 + 1][x % 2 + 1])
      end
    end
  end
  for row, columns in pairs(bits) do
    cells[row] = {}
    for col, value in pairs(columns) do cells[row][col] = { vim.fn.nr2char(0x2800 + value), group } end
  end
  return cells
end

function M.throw(from, to, group, hauling, allowed)
  if overlay.count("rope") >= M.MOST then return end
  local margin = 4
  local tabline = vim.o.showtabline == 2 or vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1
  local first = tabline and 2 or 1
  local top, left = math.max(first, math.min(from.row, to.row) - margin), math.min(from.col, to.col)
  local width = math.abs(from.col - to.col) + 1
  local height = math.max(from.row, to.row) - top + 1
  local function inside(at) return { row = at.row - top, col = at.col - left } end
  local start, finish = inside(from), inside(to)
  local function draw(self, t)
    if not allowed() then return false end
    overlay.show_cells(self, M.cells(start, finish, hauling and M.DURATION_MS - t or t, group, width, height))
  end
  return overlay.play({ kind = "rope", row = top, col = left, width = width, height = height, duration = M.DURATION_MS,
    see_through = true, draw = draw })
end

return M
