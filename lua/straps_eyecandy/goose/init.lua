local canvases, gardens = require("straps_eyecandy.goose.canvas"), require("straps_eyecandy.goose.garden")
local pages = require("straps_eyecandy.goose.page")
local birds, keepers = require("straps_eyecandy.goose.bird"), require("straps_eyecandy.goose.keeper")
local highlights = require("straps_eyecandy.highlights")
local config, session = require("straps_eyecandy.config"), require("straps_eyecandy.session")
local M = { COLUMNS = 80, LINES = 26, MARGIN = 4 }
local api, fn = vim.api, vim.fn
local Game = {}
Game.__index = Game
local TICK_MS, QUIET_MS, BEAT_MS, LIMIT_MS = 33, 700, 50, 5000
local HONKS = { "i", "a", "o", "I", "A", "O", "c", "s", "r", "R", "S", "C", "X", "J", "~", ">", "<lt>", "=", "!", "&", "<C-a>", "<C-x>",
  "gu", "gU", "g~", "g?", "gJ", "gq", "gw", "gp", "gP", "gi", "gI", "gc", "gcc", "]p", "]P", "[p", "[P", "]<Space>", "[<Space>" }
local VISUAL_HONKS = { "c", "s", "r", "R", "S", "C", "X", "J", "~", ">", "<lt>", "=", "!", "u", "U", "p", "P", "A", "I",
  "gu", "gU", "g~", "g?", "gJ", "gq", "gw", "gc" }
local OPERATOR = "v:lua.require'straps_eyecandy.goose'.operate"
local script = require("straps_eyecandy.goose.script")
local KEYS = " x take a word or a hat   d{motion} take more   p let go   <Space> honk   <Tab> list   q leave"
local FEW_KEYS = " x word or hat   d{motion} more   p drop   <Space> honk   <Tab> list   q leave"
local LIST = { width = 32, tasks = 5 }
local LOOKS = {
  number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", wrap = false, list = false, cursorline = false,
  cursorcolumn = false, colorcolumn = "", spell = false, scrolloff = 0, sidescrolloff = 0, winbar = "",
  winhighlight = "Search:None,CurSearch:None,MatchParen:None",
}
local MOVES = " any motion moves the goose  "

local function palette()
  local get, mix = canvases.color, canvases.mix
  local dark = vim.o.background == "dark"
  local text = get("Normal", "fg", dark and 0xe0e2ea or 0x14161b)
  local ground = get("Normal", "bg", dark and 0x14161b or 0xe0e2ea)
  local warm, red = get("DiagnosticWarn", "fg", 0xfce094), get("DiagnosticError", "fg", 0xffc0b9)
  local blue, green = get("DiagnosticHint", "fg", 0xa6dbff), get("DiagnosticOk", "fg", 0xb3f6c0)
  local cinch = get(highlights.gradient("Cinch", 1), "fg", warm)
  return {
    text = text, ground = ground, white = text, wing = mix(text, ground, 0.28), eye = ground,
    beak = mix(warm, red, 0.6), band = red, warm = warm,
    cinch = cinch, inside = mix(cinch, ground, 0.82), hat = cinch == warm and mix(warm, ground, 0.3) or warm,
    can = mix(text, ground, 0.35), water = blue, pond = mix(blue, ground, 0.72), wave = mix(blue, ground, 0.45),
    held = warm, quiet = mix(text, ground, 0.55), grass = mix(green, ground, 0.6),
  }
end

local function survey(garden)
  local seen, funny, plain = {}, {}, {}
  for _, letter in ipairs(garden.letters) do
    local before = garden:at(letter.r, letter.c - 1)
    local covered = letter.r <= LIST.tasks + 1 and letter.c > garden.w - LIST.width - 14
    if not covered and letter.ch:match("[%w_]") and not (before and before.ch:match("[%w_]")) then
      local word = gardens.text(garden:word_at(letter.r, letter.c))
      if #word > 2 and #word < 11 and not seen[word] then
        seen[word] = true
        table.insert(script.remarks[word] and funny or plain, word)
      end
    end
  end
  local words = #funny > 0 and funny or plain
  return words[math.random(math.max(1, #words))]
end

local function errands_for(word)
  local list = word and { { id = "pond", text = ("put `%s` in the pond"):format(word) } } or {}
  local pool = vim.list_slice(script.errands)
  while #list < LIST.tasks do
    local errand = table.remove(pool, math.random(#pool))
    list[#list + 1] = { id = errand.id, text = errand.text }
  end
  return list
end

function Game:hint(text)
  self.note = { text = text, left = 70 }
end

function Game:done(id)
  for _, errand in ipairs(self.errands) do
    if errand.id == id and not errand.done then
      errand.done = self.tick
      local left = vim.tbl_filter(function(other) return not other.done end, self.errands)
      if #left == 0 and not self.sign_ready then self.sign_ready = true end
    end
  end
end

function Game:sign_planted()
  if self.sign_listed then return end
  self.sign_listed = true
  vim.list_extend(self.errands, { { id = "sign", text = "take the sign" }, { id = "sink", text = "put the sign in the pond" } })
end

function Game:cell()
  local r = api.nvim_win_get_cursor(self.win)[1] - 1
  local c = api.nvim_win_call(self.win, function() return fn.virtcol(".") end) - 1
  return r, c
end

function Game:honk()
  local bird, keeper = self.bird, self.keeper
  bird.open, bird.still, bird.asleep = 9, 0, false
  self.rings[#self.rings + 1] = { x = bird.hx, y = bird.hy, t = 0 }
  self.honking = 16
  local r, c = self:cell()
  local tugging = keeper.job and keeper.job.kind == "tug"
  if keeper:hear(keeper:distance(r, c)) then
    self:done("honk")
    if tugging then self:done("tug") end
  elseif not keeper.peace then
    self:hint(#keeper.honks > 4 and "Cinch is used to it, wait a little" or "too far away to startle Cinch")
  end
end

function Game:steal(letters)
  if not letters or #letters == 0 then
    local r, c = self:cell()
    local close = self.keeper:distance(r, c) < 14
    self:hint(close and self.keeper.hat == "head" and "missed, aim for the hat" or "snap! no word here")
    self.bird.open = 4
    return
  end
  if #self.bird.train > 0 or self.keeper.sign == "goose" then return self:hint("beak full, p lets go") end
  self.garden:take(letters)
  self.bird:grab(letters)
  self.bird.still = 0
  if #letters > 18 then self:done("line") end
end

function Game:take(count)
  local keeper, bird = self.keeper, self.bird
  if #bird.train > 0 or keeper.sign == "goose" then return self:hint("beak full, p lets go") end
  local r, c = self:cell()
  local standing = keeper.sign == "planted" or keeper.sign == "ground"
  if standing and math.abs(c - keeper.sign_c) <= 6 and math.abs(r - keeper.sign_r) <= 1 and #bird.train == 0 then
    keeper.sign = "goose"
    return self:done("sign")
  end
  if keeper:hat_at(r, c) and #bird.train == 0 and not keeper.carry then
    keeper.hat, bird.still = "goose", 0
    return self:done("hat")
  end
  if (keeper.hat == "ground" or keeper.hat == "pond") and math.abs(c - keeper.hat_c) <= 5 and math.abs(r - keeper.hat_r) <= 1 then
    keeper.hat = "goose"
    return self:done("hat")
  end
  if keeper:load_at(r, c) then
    local letters = keeper.carry
    keeper.carry, keeper.job = nil, nil
    self:steal(letters)
    self:done("hands")
    keeper:line("hand")
    keeper.job, keeper.wait = { kind = "chase", said = 0 }, 24
    return
  end
  local letters = self.garden:word_at(r, c)
  if letters and count > 1 then
    local last = letters[#letters]
    letters = self.garden:between({ r, letters[1].c }, { r, last.c + count - 1 })
  end
  self:steal(letters)
end

function Game:splash(r, c)
  self.splashes[#self.splashes + 1] = { r = r, c = c, t = 0 }
end

function Game:let_go()
  local keeper, bird = self.keeper, self.bird
  local r, c = self:cell()
  local wet = self.garden:wet(r, c)
  bird.still = 0
  if #bird.train > 0 then
    local group = self.garden:drop(bird:release(), r, c)
    if group.wet then
      self:splash(r, c)
      self.sunk[#self.sunk + 1] = group.text
      if self.word and group.text:find(self.word, 1, true) then self:done("pond") end
    end
  elseif keeper.sign == "goose" then
    keeper.sign, keeper.sign_r, keeper.sign_c = wet and "pond" or "ground", r, c
    if wet then self:splash(r, c) self:done("sink") end
  elseif keeper.hat == "goose" then
    keeper.hat, keeper.hat_r, keeper.hat_c = wet and "pond" or "ground", r, c
    if wet then self:splash(r, c) self:done("boat") end
  else
    self:hint("nothing in the beak")
  end
end

function Game:draw_sign(canvas, r, c, post)
  canvas:write(r, c, " NO HONKS ", canvas:group(self.colors.ground, self.colors.warm, "bold"))
  if post then canvas:put(r + 1, c + 4, "┃", self.colors.warm) end
end

function Game:ground()
  local canvas, garden, colors = self.canvas, self.garden, self.colors
  local name = garden.name or ""
  canvas:write(0, 2, fn.strcharpart(name, math.max(0, fn.strchars(name) - canvas.w + 4)), colors.quiet)
  for at, ch in pairs(self.tufts) do
    if not garden.cells[at] then canvas:put(math.floor(at / garden.w), at % garden.w, ch, ch == "*" and colors.warm or colors.grass) end
  end
  for _, at in ipairs(self.pond) do
    local r, c = math.floor(at / garden.w), at % garden.w
    local letter = garden.cells[at]
    local wave = math.sin(c * 0.55 + r * 2.1 + self.tick * 0.03) > 0.93
    canvas:put(r, c, letter and letter.ch or (wave and "~" or " "), letter and colors.text or colors.wave, letter and "bold" or nil)
  end
  for _, group in ipairs(garden.groups) do
    if not group.wet then
      for _, letter in ipairs(group.letters) do canvas:put(letter.r, letter.c, letter.ch, colors.held) end
    end
  end
  for _, letter in ipairs(garden.letters) do
    if (letter.away or letter.group) and not garden.cells[letter.hr * garden.w + letter.hc] then
      canvas:put(letter.hr, letter.hc, "·", colors.quiet)
    end
  end
end

function Game:ripples()
  local canvas, garden, colors = self.canvas, self.garden, self.colors
  self.rings = vim.tbl_filter(function(ring) return ring.t < 17 end, self.rings)
  for _, ring in ipairs(self.rings) do
    ring.t = ring.t + 1
    local radius = ring.t * 2
    for r = 0, garden.h - 1 do
      for c = math.max(0, math.floor(ring.x - radius - 2)), math.min(garden.w - 1, math.ceil(ring.x + radius + 2)) do
        local dx, dy = c - ring.x, r * 2 - ring.y
        local letter = garden.cells[r * garden.w + c]
        if letter and math.abs(math.sqrt(dx * dx + dy * dy) - radius) < 1.6 then
          canvas:put(r, c, " ", colors.text)
          canvas:put(r - 1, c, letter.ch, colors.beak, "bold")
        end
      end
    end
  end
  self.splashes = vim.tbl_filter(function(splash) return splash.t < 16 end, self.splashes)
  for _, splash in ipairs(self.splashes) do
    splash.t = splash.t + 1
    for i = -3, 3 do
      local height = math.sin(splash.t / 16 * math.pi) * (3.2 - math.abs(i) * 0.6)
      canvas:put(splash.r - height, splash.c + i * splash.t / 5, i % 2 == 0 and "o" or "'", colors.water, "bold")
    end
  end
end

function Game:list()
  if self.list_hidden then return end
  local canvas, colors = self.canvas, self.colors
  local c = canvas.w - LIST.width - 2
  for r = 1, #self.errands + 1 do canvas:write(r, c - 1, (" "):rep(LIST.width + 3), colors.text) end
  canvas:write(1, c, "a goose's to-do list", colors.text, "bold")
  for i, errand in ipairs(self.errands) do
    local fresh = errand.done and self.tick - errand.done < 40 and self.tick % 8 < 4
    local color = fresh and colors.warm or errand.done and colors.quiet or colors.text
    canvas:write(1 + i, c, "- ", color)
    canvas:write(1 + i, c + 2, errand.text, color, errand.done and "strike" or nil)
  end
end

local function wrapped(text, width)
  local rows = { "" }
  for word in text:gmatch("%S+") do
    local last = rows[#rows]
    if last ~= "" and #last + #word + 1 > width then
      rows[#rows + 1] = word
    else
      rows[#rows] = last == "" and word or last .. " " .. word
    end
  end
  return rows
end

function Game:bubble(text, r, x)
  local canvas = self.canvas
  local rows, width = wrapped(text, 30), 0
  for _, row in ipairs(rows) do width = math.max(width, api.nvim_strwidth(row)) end
  local c, top = math.floor(x - 3), r - #rows + 1
  if top < 0 then
    top = r + 2
    c = x > canvas.w / 2 and math.floor(x - keepers.HALF - width - 5) or math.floor(x + keepers.HALF + 4)
  end
  c, top = math.max(0, math.min(canvas.w - width - 2, c)), math.max(0, top)
  local group = canvas:group(self.colors.ground, self.colors.cinch)
  for i, row in ipairs(rows) do canvas:write(top + i - 1, c, " " .. row .. (" "):rep(width - api.nvim_strwidth(row) + 1), group) end
end

function Game:oats()
  local bird = self.bird
  self.crumbs = vim.tbl_filter(function(crumb)
    if math.abs(crumb.x - bird.hx) < 3 and math.abs(crumb.y * 2 - bird.hy) < 4 then
      bird.open = 4
      self:hint("nom")
      return false
    end
    return true
  end, self.crumbs)
  for _, crumb in ipairs(self.crumbs) do
    if crumb.y < crumb.floor or crumb.vy < 0 then
      crumb.x, crumb.y, crumb.vy = crumb.x + crumb.vx, crumb.y + crumb.vy, crumb.vy + 0.03
    end
    self.canvas:put(crumb.y, crumb.x, "•", self.colors.warm)
  end
end

function Game:frame()
  self.tick = self.tick + 1
  local garden, bird, keeper, canvas, colors = self.garden, self.bird, self.keeper, self.canvas, self.colors
  local r, c = self:cell()
  if keeper.job and keeper.job.kind == "tug" and bird.tc then
    local before = math.abs(bird.tc - keeper.x) + math.abs(bird.tr * 2 - keeper.y)
    if math.abs(c - keeper.x) + math.abs(r * 2 - keeper.y) > before then self.pulls = self.pulls + 1 end
  end
  if bird.tc and (bird.tc ~= c or bird.tr ~= r) then bird.asleep = false end
  bird:aim(r, c)
  if bird.still == 420 and #bird.train == 0 then
    bird.asleep = true
    self:done("nap")
  end
  if bird.asleep and bird.still == 560 and not keeper.speech and not keeper.peace then keeper:line("sleeping") end
  bird:step(garden)
  keeper:step()
  if self.tick % 24 == 0 then garden:drift() end
  garden:paint(self.buf, self.ink)
  canvas:clear()
  self:ground()
  self:list()
  if keeper.sign == "planted" then self:draw_sign(canvas, keeper.sign_r, keeper.sign_c - 5, true) end
  if keeper.sign == "ground" or keeper.sign == "pond" then self:draw_sign(canvas, keeper.sign_r, keeper.sign_c - 5) end
  if keeper.hat == "ground" or keeper.hat == "pond" then
    local bob = keeper.hat == "pond" and math.sin(self.tick * 0.12) or 0
    canvas:sprite(keepers.HAT, keeper.hat_c - 4, keeper.hat_r * 2 - 1 + bob, { Y = colors.hat, R = colors.band })
  end
  self:ripples()
  keeper:draw(canvas, colors)
  bird:draw(canvas, colors)
  if keeper.hat == "goose" then
    canvas:sprite(keepers.SMALL_HAT, bird.hx - bird.dir * 2 - 2, bird.hy - 4, { Y = colors.hat, R = colors.band })
  end
  if keeper.sign == "goose" then self:draw_sign(canvas, (bird.hy + 1) / 2, bird.dir > 0 and bird.hx or bird.hx - 9) end
  if bird.asleep then
    for i = 0, 2 do
      local t = (self.tick / 30 + i) % 3
      canvas:put(bird.by / 2 - 1 - t, bird.bx + t * 1.5, "z", colors.quiet)
    end
  end
  self:oats()
  if keeper.speech then self:bubble(keeper.speech.text, keeper.speech_row, keeper.x) end
  if (self.honking or 0) > 0 then
    self.honking = self.honking - 1
    local column = bird.dir > 0 and bird.hx + 3 or bird.hx - 8
    canvas:write(math.max(0, bird.hy / 2 - 1), math.max(0, math.min(canvas.w - 5, column)), "HONK!", colors.beak, "bold")
  end
  if self.note then
    self.note.left = self.note.left - 1
    local row, column = math.min(canvas.h - 1, math.floor(bird.by / 2) + 4), math.min(canvas.w - #self.note.text - 1, bird.bx - 5)
    canvas:write(row, math.max(0, column), self.note.text, colors.text, "italic")
    if self.note.left <= 0 then self.note = nil end
  end
  canvas:flush(function(at) return self.wet[at] and colors.pond or nil end)
end

function Game:stop()
  if self.stopped then return end
  self.stopped = true
  self.timer:stop()
  self.timer:close()
  pcall(api.nvim_del_augroup_by_id, self.group)
  self:listen(nil)
  M.game = nil
  local parts = { "Your file did not change." }
  if #self.sunk > 0 then parts[#parts + 1] = "In the pond: " .. table.concat(self.sunk, ", ") .. "." end
  if self.keeper.hat == "goose" then parts[#parts + 1] = "The goose left with the hat." end
  vim.schedule(function()
    if api.nvim_buf_is_valid(self.buf) then pcall(api.nvim_buf_delete, self.buf, { force = true }) end
    local text = table.concat(parts, " ")
    if #text > vim.v.echospace then text = fn.strcharpart(text, 0, math.max(0, vim.v.echospace - 1)) .. "…" end
    api.nvim_echo({ { text } }, false, {})
  end)
end

function Game:steal_between(first, last, whole)
  local function cell(mark)
    local line = api.nvim_buf_get_lines(self.buf, mark[1] - 1, mark[1], false)[1]
    return { mark[1] - 1, fn.strdisplaywidth(line:sub(1, mark[2])) }
  end
  self:steal(self.garden:between(cell(first), cell(last), whole))
end

function M.operate(kind)
  M.game.pulled = true
  M.game:steal_between(api.nvim_buf_get_mark(M.game.buf, "["), api.nvim_buf_get_mark(M.game.buf, "]"), kind == "line")
end

function Game:pull(motion)
  local before = vim.o.operatorfunc
  self.note, self.pulled = nil, nil
  vim.o.operatorfunc = OPERATOR
  local ok, problem = pcall(api.nvim_exec_autocmds, "User", { group = self.group, pattern = "StrapsEyecandyGoosePull", data = motion })
  vim.o.operatorfunc = before
  if not ok then error(problem, 0) end
  if not self.pulled then self:steal(nil) end
end

function Game:listen(callback)
  vim.on_key(callback, api.nvim_create_namespace("straps_eyecandy_goose_motion"))
end

local function motion_of(keys)
  local count, motion = keys:match("^([1-9]%d*)(.*)$")
  motion = motion or keys
  if motion == "" or motion:find("^[gfFtTia'`%[%]z]$") then return nil, true end
  if motion:find("^[/?:vV\3\22\27]") or motion:find("\27", 1, true) then return end
  return (count or "") .. (motion == "d" and "_" or motion)
end

function Game:await_motion()
  local count, keys = vim.v.count > 0 and vim.v.count or "", ""
  self.note = { text = "d", left = 300 }
  self:listen(function(key, typed)
    keys = keys .. (typed and typed ~= "" and typed or key)
    local motion, more = motion_of(keys)
    self.note = { text = "d" .. fn.keytrans(keys), left = 300 }
    if more then return "" end
    self:listen(nil)
    if not motion then
      self.note = nil
      return ""
    end
    vim.schedule(function()
      if not self.stopped and api.nvim_get_current_win() == self.win then self:pull(count .. "g@" .. motion) end
    end)
    return ""
  end)
end

local function maps(game)
  local function map(mode, lhs, rhs, opts)
    vim.keymap.set(mode, lhs, rhs, vim.tbl_extend("force", { buffer = game.buf, nowait = true, silent = true }, opts or {}))
  end
  local function geese(text) return function() game:hint(text) end end
  map("n", "x", function() game:take(vim.v.count1) end)
  map("n", "d", function() game:await_motion() end)
  map("n", "D", function() game:pull("g@$") end)
  for _, key in ipairs({ "d", "x" }) do
    map("x", key, function()
      local whole, first, last = fn.mode() == "V", fn.getpos("v"), fn.getpos(".")
      if first[2] > last[2] or first[2] == last[2] and first[3] > last[3] then first, last = last, first end
      api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
      game:steal_between({ first[2], first[3] - 1 }, { last[2], last[3] - 1 }, whole)
    end)
  end
  map("n", "p", function() game:let_go() end)
  map("n", "P", function() game:let_go() end)
  map("n", "<Space>", function() game:honk() end)
  map("n", "u", function() game:hint("geese do not undo") game.keeper:line("undo") end)
  for _, key in ipairs(HONKS) do map("n", key, function() game:honk() end) end
  for _, key in ipairs(VISUAL_HONKS) do map("x", key, function() game:honk() end) end
  map("n", ".", geese("honk?"))
  map("n", "<Tab>", function() game.list_hidden = not game.list_hidden end)
  map("n", "q", function() game:leave() end)
  map("n", "ZZ", function() game:leave() end)
  map("n", "gy", function() game:answer() end)
  map("n", "0", "^")
  map({ "n", "x" }, "$", "g_")
  map({ "n", "x" }, "}", [[<Cmd>call search('\S.*\n\zs\s*$\|\%$', 'W')<CR>]])
  map({ "n", "x" }, "{", [[<Cmd>call search('^\s*\n.*\S\|\%^', 'bW')<CR>]])
end

function Game:leave()
  local origin = self.origin
  self:stop()
  if api.nvim_win_is_valid(origin) then api.nvim_set_current_win(origin) end
end

function Game:answer()
  if #require("straps.permission_review").entries() > 0 then return vim.cmd.StrapsPermission() end
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if session.needs_you(buf) then
      local win = fn.bufwinid(buf)
      if win == -1 then win = fn.win_findbuf(buf)[1] end
      if win then return api.nvim_set_current_win(win) end
      if api.nvim_win_is_valid(self.origin) then api.nvim_set_current_win(self.origin) end
      return require("straps.ui").show_session(buf)
    end
  end
end

local quiet, since, guarding, LAST_KEY = 0, 0, false, "<M-C-S-F37>"

function Game:ignore_keys()
  self:listen(nil)
  quiet, since = 0, vim.uv.hrtime()
  if guarding then return end
  guarding = true
  local ns = api.nvim_create_namespace("straps_eyecandy_goose_keys")
  local timer, told, asked, beat = vim.uv.new_timer(), false, false, 0
  local function release()
    timer:close()
    guarding = false
    vim.on_key(nil, ns)
    if told then vim.schedule(function() api.nvim_echo({ { "" } }, false, {}) end) end
  end
  vim.on_key(function(key_code, typed)
    if api.nvim_get_mode().mode:find("^rm?$") then
      quiet, since = 0, vim.uv.hrtime()
      return
    end
    if vim.uv.hrtime() - since > LIMIT_MS * 1e6 then
      release()
      return fn.keytrans(typed) == LAST_KEY and "" or nil
    end
    if key_code == "\3" then return end
    local key = fn.keytrans(typed)
    if key == "" or key == "<MouseMove>" then return "" end
    asked = false
    if key == LAST_KEY then
      if quiet >= QUIET_MS then release() end
      return ""
    end
    quiet = 0
    if not told then vim.schedule(function() api.nvim_echo({ { "Keys are ignored until you pause for a moment." } }, false, {}) end) end
    told = true
    return ""
  end, ns)
  timer:start(BEAT_MS, BEAT_MS, vim.schedule_wrap(function()
    local now = vim.uv.hrtime()
    if timer:is_closing() or now - beat < BEAT_MS * 5e5 then return end
    beat = now
    if api.nvim_get_mode().mode:find("^rm?$") then
      quiet, asked, since = 0, false, now
      return
    end
    quiet = quiet + BEAT_MS
    if quiet < QUIET_MS or asked then return end
    asked = true
    api.nvim_input(LAST_KEY)
  end))
end

local function waiting()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if session.needs_you(buf) then return true end
  end
  return false
end

function Game:status()
  local width = api.nvim_win_get_width(self.win)
  local text
  if waiting() then
    text = " Cinch needs you in a chat. The garden is paused.   gy answer   q leave"
  elseif width < self.garden.w then
    text = (" The garden needs %d columns. It is paused.   q leave"):format(self.garden.w)
  end
  self.paused = text ~= nil
  text = text or width > #MOVES + #KEYS and MOVES .. KEYS or width > #KEYS and KEYS or FEW_KEYS
  if text ~= self.shown then
    self.shown = text
    api.nvim_set_option_value("statusline", text, { scope = "local", win = self.win })
  end
end

function Game:recolor()
  self.colors = palette()
  self.canvas:recolor()
end

local function plant(page, width, height)
  local first = math.max(0, math.min(page.first, api.nvim_buf_line_count(page.buf) - height + 2))
  local garden = gardens.new(page.buf, first, width, height, vim.bo[page.buf].tabstop)
  if page.scratch then api.nvim_buf_delete(page.buf, { force = true }) end
  if page.name then garden.name = page.name .. ":" .. first + 1 end
  return garden
end

function M.start()
  if M.game and api.nvim_win_is_valid(M.game.win) then return api.nvim_set_current_win(M.game.win) end
  if M.game then M.game:stop() end
  local left = fn.bufnr("^straps://garden$")
  if left ~= -1 then api.nvim_buf_delete(left, { force = true }) end
  if not config.values.animate then return "the goose needs straps-eyecandy's `animate` option" end
  if vim.o.columns < M.COLUMNS or vim.o.lines < M.LINES then
    return ("the goose needs a screen of at least %d columns and %d lines"):format(M.COLUMNS, M.LINES)
  end
  math.randomseed(vim.uv.hrtime() % 2 ^ 31)
  local origin = api.nvim_get_current_win()
  local page = pages.choose(vim.o.lines - M.MARGIN)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden, vim.bo[buf].undolevels = "wipe", -1
  api.nvim_buf_set_name(buf, "straps://garden")
  vim.cmd(("tab sbuffer %d"):format(buf))
  local win = api.nvim_get_current_win()
  for name, value in pairs(LOOKS) do api.nvim_set_option_value(name, value, { scope = "local", win = win }) end
  local width, height = api.nvim_win_get_width(win), api.nvim_win_get_height(win)
  local garden = plant(page, width, height)
  if #garden.letters < 20 then garden = plant(pages.shipped(), width, height) end
  local blank = {}
  for _ = 1, height do blank[#blank + 1] = (" "):rep(width) end
  api.nvim_buf_set_lines(buf, 0, -1, false, blank)
  vim.bo[buf].modifiable = false
  local game = setmetatable({
    buf = buf, win = win, origin = origin, garden = garden, colors = palette(),
    tick = 0, pulls = 0, sunk = {}, rings = {}, splashes = {}, crumbs = {}, tufts = {}, pond = {}, wet = {},
    script = script, canvas = canvases.new(buf, width, height, api.nvim_create_namespace("straps_eyecandy_goose")),
    ink = api.nvim_create_namespace("straps_eyecandy_goose_ink"), bird = birds.new(width, height),
  }, Game)
  M.game = game
  game.word = survey(garden)
  game.errands = errands_for(game.word)
  for r = 0, height - 1 do
    for c = 0, width - 1 do
      local at = r * width + c
      if garden:wet(r, c) then
        game.pond[#game.pond + 1], game.wet[at] = at, true
      elseif r > 0 and math.random() < 0.02 and not (r < 10 and c > width - 36) and not garden:wet(r, c, 1.2) then
        local pick = math.random(12)
        local alone = not garden:at(r, c) and not garden:at(r, c + 1) and not garden:at(r, c - 1)
        game.tufts[at] = alone and (pick == 1 and "*" or pick < 5 and "," or pick < 9 and "'" or '"') or nil
      end
    end
  end
  game.keeper = keepers.new(game)
  game.keeper:say("What a nice, quiet garden.", 100)
  maps(game)
  api.nvim_win_set_cursor(win, { height - 5, 24 })
  game.group = api.nvim_create_augroup("straps_eyecandy_goose", { clear = true })
  api.nvim_create_autocmd("WinClosed", { group = game.group, pattern = tostring(win), callback = function() game:stop() end })
  api.nvim_create_autocmd("BufWinLeave", { group = game.group, buffer = buf, callback = function() game:stop() end })
  api.nvim_create_autocmd("VimLeavePre", { group = game.group, callback = function() game:stop() end })
  local function guard(asks)
    if asks and (game.leaving or api.nvim_get_current_win() == win) then game:ignore_keys() end
  end
  api.nvim_create_autocmd("User", { group = game.group, pattern = "StrapsBlocked", callback = function(ev)
    guard(ev.data and ev.data.kind == "question")
  end })
  api.nvim_create_autocmd("ModeChanged", { group = game.group, callback = function() guard(vim.v.event.new_mode == "r?") end })
  api.nvim_create_autocmd("WinLeave", { group = game.group, buffer = buf, callback = function()
    game.leaving = true
    vim.schedule(function() game.leaving = nil end)
  end })
  api.nvim_create_autocmd("User", { group = game.group, pattern = "StrapsEyecandyGoosePull", callback = function(ev)
    local ok, problem = pcall(vim.cmd, "normal! " .. ev.data)
    if ok then return end
    game.pulled = true
    game:hint(problem:match("E%d+: .*") or "no such motion")
  end })
  api.nvim_create_autocmd("ColorScheme", { group = game.group, callback = function() game:recolor() end })
  game:status()
  game.timer = vim.uv.new_timer()
  game.timer:start(0, TICK_MS, vim.schedule_wrap(function()
    if game.stopped then return end
    if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then return game:stop() end
    if not config.values.animate then return game:leave() end
    if api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage() then return end
    local ok, problem = xpcall(function()
      game:status()
      if api.nvim_get_current_win() ~= win then return end
      if not game.paused then game:frame() end
    end, debug.traceback)
    if not ok then
      game:leave()
      api.nvim_echo({ { problem } }, true, { err = true })
    end
  end))
end

return M
