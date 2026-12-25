local M = {}
local api = vim.api
local Canvas = {}
Canvas.__index = Canvas

function M.color(group, key, fallback)
  local hl = api.nvim_get_hl(0, { name = group, link = false })
  return hl[key] or fallback
end

function M.mix(a, b, amount)
  local out = 0
  for _, unit in ipairs({ 65536, 256, 1 }) do
    local x, y = math.floor(a / unit) % 256, math.floor(b / unit) % 256
    out = out + math.floor(x + (y - x) * amount + 0.5) * unit
  end
  return out
end

local function nearest_256(rgb)
  local r, g, b = math.floor(rgb / 65536) % 256, math.floor(rgb / 256) % 256, rgb % 256
  local function level(v) return math.floor(v / 255 * 5 + 0.5) end
  return 16 + 36 * level(r) + 6 * level(g) + level(b)
end

function M.new(buf, width, height, ns)
  return setmetatable({ buf = buf, w = width, h = height, ns = ns, groups = {}, seen = {}, marks = {} }, Canvas)
end

function Canvas:group(fg, bg, style)
  local name = ("StrapsEyecandyGoose_%s_%s_%s"):format(fg and ("%06x"):format(fg) or "n", bg and ("%06x"):format(bg) or "n", style or "")
  if not self.groups[name] then
    self.groups[name] = true
    api.nvim_set_hl(0, name, {
      fg = fg, bg = bg, ctermfg = fg and nearest_256(fg), ctermbg = bg and nearest_256(bg),
      bold = style == "bold" or nil, strikethrough = style == "strike" or nil, italic = style == "italic" or nil,
    })
  end
  return name
end

function Canvas:recolor()
  self.groups, self.seen = {}, {}
end

function Canvas:clear()
  self.pixels, self.text = {}, {}
end

function Canvas:pixel(x, y, color)
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  if x < 0 or x >= self.w or y < 0 or y >= self.h * 2 then return end
  local at = math.floor(y / 2) * self.w + x
  local cell = self.pixels[at]
  if not cell then
    cell = {}
    self.pixels[at] = cell
  end
  cell[y % 2 + 1] = color
  self.text[at] = nil
end

function Canvas:sprite(rows, x, y, colors, flip)
  for j, row in ipairs(rows) do
    for i = 1, #row do
      local color = colors[row:sub(i, i)]
      if color then self:pixel(flip and x + #row - i or x + i - 1, y + j - 1, color) end
    end
  end
end

function Canvas:put(r, c, ch, group, style)
  r, c = math.floor(r + 0.5), math.floor(c + 0.5)
  if r < 0 or r >= self.h or c < 0 or c >= self.w then return end
  self.text[r * self.w + c] = { ch, group, style }
end

function Canvas:write(r, c, text, group, style)
  for i, ch in ipairs(vim.fn.split(text, "\\zs")) do self:put(r, c + i - 1, ch, group, style) end
end

function Canvas:cell(at, ground)
  local text = self.text[at]
  if text then return text[1], type(text[2]) == "number" and self:group(text[2], ground, text[3]) or text[2] end
  local pixel = self.pixels[at]
  if not pixel then return nil end
  local top, bottom = pixel[1], pixel[2]
  if top and bottom then
    if top == bottom then return "█", self:group(top) end
    return "▀", self:group(top, bottom)
  end
  if top then return "▀", self:group(top, ground) end
  return "▄", self:group(bottom, ground)
end

function Canvas:flush(ground_at)
  for r = 0, self.h - 1 do
    local segments, chunks, start, last = {}, nil, nil, nil
    for c = 0, self.w - 1 do
      local at = r * self.w + c
      local ch, group = self:cell(at, ground_at(at))
      if ch then
        if last ~= c - 1 or not chunks then
          chunks = {}
          segments[#segments + 1] = { c, chunks }
        end
        local tail = chunks[#chunks]
        if tail and tail[2] == group then tail[1] = tail[1] .. ch else chunks[#chunks + 1] = { ch, group } end
        last = c
      end
    end
    local parts = {}
    for _, segment in ipairs(segments) do
      parts[#parts + 1] = segment[1]
      for _, chunk in ipairs(segment[2]) do parts[#parts + 1] = chunk[1] .. "\1" .. chunk[2] end
    end
    local signature = table.concat(parts, "\2")
    if signature ~= self.seen[r] then
      self.seen[r] = signature
      for _, id in ipairs(self.marks[r] or {}) do api.nvim_buf_del_extmark(self.buf, self.ns, id) end
      self.marks[r] = {}
      for _, segment in ipairs(segments) do
        table.insert(self.marks[r], api.nvim_buf_set_extmark(self.buf, self.ns, r, 0, {
          virt_text = segment[2], virt_text_win_col = segment[1], priority = 200,
        }))
      end
    end
  end
end

return M
