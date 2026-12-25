local M = {}
local Bird = {}
Bird.__index = Bird

local BODY = {
  "W.........",
  "WWW...WWW.",
  ".WWWWWWWWW",
  ".WWGGGWWW.",
  "..WWWWWW..",
}
local WING_UP = { ".GG....", ".GGGG..", "..GGGG.", "...GGG." }
local WING_DOWN = { "...GGG.", "..GGGG.", ".GGGG..", ".GG...." }

function M.new(width, height)
  local start = { hx = -8, hy = 20, bx = -16, by = 24, dir = 1 }
  return setmetatable(vim.tbl_extend("error", start, { w = width, h = height, train = {}, stride = 0, still = 0, open = 0 }), Bird)
end

function Bird:aim(r, c)
  local change = c - (self.tc or c)
  if math.abs(change) >= 2 or (c - self.bx) * self.dir < 0 then
    if change ~= 0 then self.dir = change > 0 and 1 or -1 end
  end
  if self.tc and (self.tc ~= c or self.tr ~= r) then self.still = 0 end
  self.tr, self.tc = r, c
end

local function toward(from, to, share, limit)
  local step = (to - from) * share
  return from + math.max(-limit, math.min(limit, step))
end

function Bird:step(garden)
  self.still = self.still + 1
  self.open = math.max(0, self.open - 1)
  local heavy = 1 / (1 + #self.train / 60)
  local tx, ty = self.tc - self.dir, self.tr * 2 - 1
  if self.asleep then tx, ty = self.bx + self.dir * 2, self.by + 1 end
  self.hx = toward(self.hx, tx, 0.45, 7 * heavy)
  self.hy = toward(self.hy, math.max(1, ty), 0.45, 5 * heavy)
  local gx, gy = self.hx - self.dir * 5, math.min(self.h * 2 - 7, self.hy + 6)
  if self.asleep then gx, gy = self.bx, self.by end
  local wasx, wasy = self.bx, self.by
  self.bx = toward(self.bx, gx, 0.22, 3.6 * heavy)
  self.by = toward(self.by, gy, 0.22, 2.6 * heavy)
  local moved = math.abs(self.bx - wasx) + math.abs(self.by - wasy)
  self.speed = moved
  self.stride = self.stride + math.min(moved, 1.2)
  self.flying = moved > 1.9
  self.swimming = garden:wet(math.floor((self.by + 5) / 2), self.bx)
  local px, py = self.tc, self.tr
  if math.abs(self.hx - tx) > 1.5 or math.abs(self.hy - ty) > 2 then px, py = self.hx + self.dir, (self.hy + 1) / 2 end
  for i, link in ipairs(self.train) do
    local dx, dy = px - link.x, py - link.y
    local far = math.max(math.abs(dx), math.abs(dy))
    local reach = i == 1 and 0 or 1
    if far > reach then
      link.x, link.y = link.x + dx * (far - reach) / far, link.y + dy * (far - reach) / far
    end
    px, py = link.x, link.y
  end
end

function Bird:grab(letters)
  self.train = {}
  for i, letter in ipairs(letters) do self.train[i] = { letter = letter, x = letter.c, y = letter.r } end
end

function Bird:release()
  local letters = {}
  for i, link in ipairs(self.train) do letters[i] = link.letter end
  self.train = {}
  return letters
end

function Bird:stretch(x, y)
  local count = #self.train
  local first = self.train[1]
  for i, link in ipairs(self.train) do
    local share = count == 1 and 0.5 or (i - 1) / (count - 1)
    link.x = first.x + (x - first.x) * share
    link.y = first.y + (y - first.y) * share + (math.random() - 0.5) * 0.5
  end
end

function Bird:draw(canvas, colors)
  local flip = self.dir < 0
  local left = flip and self.bx or self.bx - 9
  local bob = (not self.flying and self.speed > 0.25) and math.floor(self.stride / 2) % 2 or 0
  local top = self.by - bob
  local paint = { W = colors.white, G = colors.wing }
  if not self.swimming and not self.flying and not self.asleep then
    local swing = self.speed > 0.15 and math.floor(self.stride / 2) % 2 or 0
    for i, foot in ipairs({ 3, 6 }) do
      local x = left + foot
      canvas:pixel(x, self.by + 5, colors.beak)
      if (i == 1) == (swing == 0) or self.speed <= 0.15 then
        canvas:pixel(x, self.by + 6, colors.beak)
        canvas:pixel(x + self.dir, self.by + 6, colors.beak)
      end
    end
  end
  canvas:sprite(BODY, left, top, paint, flip)
  local x0, y0 = self.bx - self.dir * 1.5, top + 1.5
  local x1, y1 = self.hx - self.dir * 3, self.hy
  local steps = math.max(1, math.ceil(math.max(math.abs(x1 - x0), math.abs(y1 - y0)) * 1.5))
  for i = 0, steps do
    local t = i / steps
    local x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
    canvas:pixel(x, y, colors.white)
    canvas:pixel(x - self.dir, y, colors.white)
  end
  if self.flying then
    local up = math.floor(self.stride / 2.4) % 2 == 0
    canvas:sprite(up and WING_UP or WING_DOWN, left + (flip and 1 or 2), up and top - 3 or top + 2, paint, flip)
  end
  local hx, hy, d = self.hx, self.hy, self.dir
  for i = 1, 3 do
    canvas:pixel(hx - d * i, hy - 1, colors.white)
    canvas:pixel(hx - d * i, hy - 2, colors.white)
    canvas:pixel(hx - d * i, hy, colors.white)
  end
  if self.asleep then
    canvas:pixel(hx - d * 2, hy - 1, colors.wing)
  else
    canvas:pixel(hx - d * 2, hy - 1, colors.eye)
  end
  canvas:pixel(hx, hy, colors.beak)
  if self.open > 0 then
    canvas:pixel(hx, hy - 1, colors.beak)
    canvas:pixel(hx + d, hy - 2, colors.beak)
    canvas:pixel(hx + d, hy + 1, colors.beak)
  else
    canvas:pixel(hx + d, hy, colors.beak)
  end
  local count = #self.train
  local backwards = count > 1 and self.train[count].x < self.train[1].x
  for i, link in ipairs(self.train) do
    canvas:put(link.y, link.x, self.train[backwards and count + 1 - i or i].letter.ch, colors.held)
  end
end

return M
