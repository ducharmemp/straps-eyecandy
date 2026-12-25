local M = {}
local api, fn = vim.api, vim.fn
local LEFT, PARSED_BYTES = 12, 1024 * 1024
local Garden = {}
Garden.__index = Garden

local function colorer(buf, first, last)
  local highlighter = vim.treesitter.highlighter.active[buf]
  if not highlighter then
    return function(row, col)
      local name = vim.b[buf].current_syntax and fn.synIDattr(fn.synID(row + 1, col + 1, 1), "name") or ""
      return name ~= "" and name or "Normal"
    end
  end
  if api.nvim_buf_get_offset(buf, api.nvim_buf_line_count(buf)) < PARSED_BYTES then highlighter.tree:parse({ first, last }) end
  local rows = {}
  highlighter.tree:for_each_tree(function(tree, language)
    local query = vim.treesitter.query.get(language:lang(), "highlights")
    if not query then return end
    for id, node in query:iter_captures(tree:root(), buf, first, last) do
      local name = query.captures[id]
      if name ~= "spell" and name ~= "nospell" and name ~= "conceal" and name:sub(1, 1) ~= "_" then
        local from_row, from, to_row, to = node:range()
        for row = math.max(first, from_row), math.min(last, to_row) do
          local span = { row == from_row and from or 0, row == to_row and to or math.huge, "@" .. name .. "." .. language:lang() }
          rows[row] = rows[row] or {}
          table.insert(rows[row], span)
        end
      end
    end
  end)
  return function(row, col)
    for _, span in vim.iter(rows[row] or {}):rev():enumerate() do
      if span[1] <= col and col < span[2] then return span[3] end
    end
    return "Normal"
  end
end

function M.new(source, first, width, height, tabstop)
  local garden = setmetatable({ w = width, h = height, letters = {}, groups = {}, top = 1 }, Garden)
  local rows = math.min(9, math.max(6, math.floor(height * 0.3)))
  local cols = math.min(40, math.floor(width * 0.4))
  garden.pond = { r = height - rows / 2 - 1.5, c = width - cols / 2 - 2, rr = rows / 2, rc = cols / 2 }
  local lines = api.nvim_buf_get_lines(source, first, first + height - garden.top - 1, false)
  api.nvim_buf_call(source, function() garden:sow(lines, first, tabstop, colorer(source, first, first + height)) end)
  garden:index()
  return garden
end

function Garden:sow(lines, first, tabstop, color)
  for i, line in ipairs(lines) do
    local cell, byte = LEFT, 0
    for _, ch in ipairs(fn.split(fn.strcharpart(line, 0, self.w), "\\zs")) do
      local span = ch == "\t" and tabstop - (cell - LEFT) % tabstop or fn.strdisplaywidth(ch)
      local r = i - 1 + self.top
      if ch:match("%S") and span == 1 and cell < self.w - 1 and not self:wet(r, cell, 1.12) then
        self.letters[#self.letters + 1] = { ch = ch, hl = color(first + i - 1, byte), hr = r, hc = cell, r = r, c = cell }
      end
      cell, byte = cell + span, byte + #ch
    end
  end
end

function Garden:wet(r, c, scale)
  local pond = self.pond
  local y, x = (r - pond.r) / pond.rr, (c - pond.c) / pond.rc
  return x * x + y * y <= (scale or 1)
end

function Garden:index()
  self.cells = {}
  for _, letter in ipairs(self.letters) do
    if not letter.away then
      local at = letter.r * self.w + letter.c
      local other = self.cells[at]
      if not other or (letter.group and not other.group) or (letter.group and other.group and letter.group.serial > other.group.serial) then
        self.cells[at] = letter
      end
    end
  end
  self.dirty = true
end

function Garden:at(r, c)
  return self.cells[r * self.w + c]
end

function Garden:word_at(r, c)
  for _, shift in ipairs({ 0, 1, -1, 2, -2 }) do
    local start = self:at(r, c + shift)
    if start then
      local found = { start }
      local keyword = start.ch:match("[%w_]")
      if not keyword then return found end
      for _, step in ipairs({ -1, 1 }) do
        local x = c + shift + step
        while true do
          local letter = self:at(r, x)
          if not letter or not letter.ch:match("[%w_]") or letter.group ~= start.group then break end
          table.insert(found, step < 0 and 1 or #found + 1, letter)
          x = x + step
        end
      end
      return found
    end
  end
end

function Garden:between(first, last, whole)
  local found = {}
  for r = first[1], last[1] do
    local from = (whole or r > first[1]) and 0 or first[2]
    local to = (whole or r < last[1]) and self.w - 1 or last[2]
    for c = from, to do
      local letter = self:at(r, c)
      if letter and #found < 160 then found[#found + 1] = letter end
    end
  end
  return found
end

function M.text(letters)
  local out = {}
  for i, letter in ipairs(letters) do
    local before = letters[i - 1]
    if before and (letter.hr ~= before.hr or letter.hc ~= before.hc + 1) then out[#out + 1] = " " end
    out[#out + 1] = letter.ch
  end
  return table.concat(out)
end

function Garden:take(letters)
  for _, letter in ipairs(letters) do
    if letter.group then
      local group = letter.group
      group.letters = vim.tbl_filter(function(other) return other ~= letter end, group.letters)
      if #group.letters == 0 then self.groups = vim.tbl_filter(function(other) return other ~= group end, self.groups) end
      letter.group = nil
    end
    letter.away = true
  end
  self:index()
end

function Garden:drop(letters, r, c)
  self.serial = (self.serial or 0) + 1
  local group = { letters = letters, serial = self.serial, wet = self:wet(r, c), text = M.text(letters) }
  r = math.max(0, math.min(self.h - 1, r))
  if group.wet then
    local at = r * self.w + c
    for _, letter in ipairs(letters) do
      for _ = 1, self.w * self.h do
        if self:wet(math.floor(at / self.w), at % self.w) then break end
        at = (at + 1) % (self.w * self.h)
      end
      letter.r, letter.c = math.floor(at / self.w), at % self.w
      at = at + 1
    end
  else
    c = math.max(0, math.min(c, self.w - #letters))
    for i, letter in ipairs(letters) do
      letter.r, letter.c = r, math.min(self.w - 1, c + i - 1)
    end
  end
  for _, letter in ipairs(letters) do letter.group, letter.away = group, nil end
  self.groups[#self.groups + 1] = group
  self:index()
  return group
end

function Garden:restore(letters)
  for _, letter in ipairs(letters) do
    letter.r, letter.c, letter.group, letter.away = letter.hr, letter.hc, nil, nil
  end
  self:index()
end

function Garden:drift()
  local moved
  for _, group in ipairs(self.groups) do
    if group.wet and not group.hooked then
      local step = math.random(-1, 1)
      local safe = step ~= 0
      for _, letter in ipairs(group.letters) do safe = safe and self:wet(letter.r, letter.c + step) end
      if safe then
        for _, letter in ipairs(group.letters) do letter.c = letter.c + step end
        moved = true
      end
    end
  end
  if moved then self:index() end
end

function Garden:paint(buf, ns)
  if not self.dirty then return end
  self.dirty = false
  self.shown = self.shown or {}
  for r = 0, self.h - 1 do
    local parts, marks, byte = {}, {}, 0
    for c = 0, self.w - 1 do
      local letter = self:at(r, c)
      local ch = letter and letter.ch or " "
      if letter and not letter.group then
        local last = marks[#marks]
        if last and last[3] == letter.hl and last[2] == byte then
          last[2] = byte + #ch
        else
          marks[#marks + 1] = { byte, byte + #ch, letter.hl }
        end
      end
      parts[#parts + 1] = ch
      byte = byte + #ch
    end
    local line = table.concat(parts)
    local signature = line .. vim.inspect(marks)
    if self.shown[r] ~= signature then
      self.shown[r] = signature
      vim.bo[buf].modifiable = true
      api.nvim_buf_set_text(buf, r, 0, r, -1, { line })
      vim.bo[buf].modifiable = false
      api.nvim_buf_clear_namespace(buf, ns, r, r + 1)
      for _, mark in ipairs(marks) do
        api.nvim_buf_set_extmark(buf, ns, r, mark[1], { end_col = mark[2], hl_group = mark[3] })
      end
    end
  end
end

return M
