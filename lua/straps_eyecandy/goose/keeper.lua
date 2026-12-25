local garden_text = require("straps_eyecandy.goose.garden").text
local faces = require("straps_eyecandy.faces")
local M = {}
local api = vim.api
local Keeper = {}
Keeper.__index = Keeper

M.HAT = { "..YYYYY..", "..RRRRR..", "YYYYYYYYY" }
M.SMALL_HAT = { ".YYY.", "YRRRY" }
local FRAME = { "CCCDDDCCC", "CDDDDDDDC", "CDDDDDDDC", "CDDDDDDDC", "CDDDDDDDC", "CCCDDDCCC" }
local CAN = { "..BB", "BBBB", ".BBB" }
local MIRROR = { ["╯"] = "╰", ["╰"] = "╯", ["╮"] = "╭", ["╭"] = "╮" }
local CARRYING = "╰⟦•╸•⟧╯"
local HALF, MIDDLE, HEADROOM = 4, 4, 12

M.HALF = HALF

function M.new(game)
  return setmetatable({
    game = game, x = game.garden.w * 0.55, y = 20, facing = -1, wait = 40, stride = 0, hat = "head", honks = {}, notes = {}, blink = 0,
  }, Keeper)
end

local function pick(list, avoid)
  local choice = list[math.random(#list)]
  if choice == avoid and #list > 1 then return pick(list, avoid) end
  return choice
end

function Keeper:say(text, ticks)
  self.speech = { text = text, left = ticks or 75 }
end

function Keeper:feel(name, ticks)
  self.mood = { name = name, left = ticks }
end

function Keeper:line(kind, word)
  local text = pick(self.game.script[kind], self.notes[kind])
  self.notes[kind] = text
  self:say(word and text:find("%%s") and text:format(word) or text)
end

function Keeper:remark(letters)
  self:feel("shrug", 40)
  local script, text = self.game.script, garden_text(letters)
  if #letters > 18 then return self:line("long") end
  local said = script.remarks[text]
  if said and self.notes.word ~= text then
    self.notes.word = text
    return self:say(said, 95)
  end
  self:line("missing", text)
end

function Keeper:inside(x, y)
  local garden = self.game.garden
  return math.max(HALF + 1, math.min(garden.w - HALF - 2, x)), math.max(HEADROOM, math.min(garden.h * 2 - 1, y))
end

function Keeper:go(x, y, pace)
  local garden = self.game.garden
  x, y = self:inside(x, y)
  local dx, dy = x - self.x, y - self.y
  local far = math.sqrt(dx * dx + dy * dy)
  self.wading = garden:wet(math.floor(self.y / 2), self.x)
  if self.wading then pace = pace * 0.4 end
  if far <= pace then
    self.x, self.y = x, y
    self.moving = false
    return true
  end
  if math.abs(dx) > 1 then self.facing = dx > 0 and 1 or -1 end
  self.x, self.y = self.x + dx / far * pace, self.y + dy / far * pace
  self.stride, self.moving = self.stride + pace, true
end

function Keeper:reach(r, from, to, pace)
  local left = from - HALF - 2
  local fits = left > HALF
  if not self:go(fits and left or to + HALF + 3, r * 2 + MIDDLE, pace) then return end
  self.facing = fits and 1 or -1
  return true
end

function Keeper:distance(r, c)
  return math.max(0, math.abs(c - self.x) - HALF) + math.abs(r * 2 - self.y + MIDDLE) * 0.8
end

function Keeper:hat_at(r, c)
  return self.hat == "head" and math.abs(c - self.x) <= HALF + 1 and math.abs(r - math.floor(self.y / 2) + 4) <= 1
end

function Keeper:load_at(r, c)
  return self.carry and math.abs(c - self.x) <= math.max(HALF, #self.carry / 2) + 1 and math.abs(r - self.y / 2 + 3) <= 3
end

function Keeper:drop_all(why)
  if self.carry then
    local r = math.floor(self.y / 2)
    self.game.garden:drop(self.carry, r, math.floor(self.x + HALF + 2))
    self.carry = nil
    self.game:done("drop")
  end
  if self.sign == "carried" then
    self.sign, self.sign_r, self.sign_c = "ground", math.floor(self.y / 2), math.min(self.game.garden.w - 6, math.floor(self.x + HALF + 6))
  end
  self.job, self.mood, self.stun = nil, nil, why == "tumble" and 55 or 34
  self.tumble = why == "tumble" and 40 or 0
end

function Keeper:hear(distance)
  local now = self.game.tick
  self.honks = vim.tbl_filter(function(at) return now - at < 420 end, self.honks)
  self.honks[#self.honks + 1] = now
  if distance > 21 then return end
  if #self.honks > 4 then
    if #self.honks % 2 == 1 then self:line("immune") end
    return
  end
  if self.peace then return self:say("Honk.", 60) end
  self.hop = 10
  self:line("startled")
  self:drop_all("honk")
  return true
end

function Keeper:tug()
  local game, bird = self.game, self.game.bird
  local job = self.job
  job.time = (job.time or 0) + 1
  if #bird.train == 0 then self.job = nil return end
  self.facing = bird.hx > self.x and 1 or -1
  local hand = { x = self.x + (HALF + 2) * self.facing, y = math.floor(self.y / 2) - 2 }
  bird:stretch(hand.x, hand.y)
  local first = bird.train[1]
  local gap = math.abs(first.x - hand.x) + math.abs(first.y - hand.y)
  local slack = #bird.train * 1.3 + 4
  if gap > slack then
    self.x, self.y = self:inside(self.x + (first.x - hand.x) * 0.07, self.y + (first.y - hand.y) * 0.14)
    self.stride = self.stride + 1
  end
  self.moving = gap > slack
  if game.pulls >= 9 then
    self:line("tug_lost")
    self:drop_all("tumble")
    if self.hat == "head" then
      local behind = math.floor(self.x - (HALF + 6) * self.facing)
      self.hat, self.hat_r, self.hat_c = "ground", math.floor(self.y / 2) - 1, math.max(4, math.min(game.garden.w - 5, behind))
    end
    game:done("tug")
  elseif job.time > 130 then
    self.carry = bird:release()
    self:feel("cheer", 30)
    self:line("tug_won")
    self.job = { kind = "return" }
  end
end

function Keeper:choose()
  local game, garden = self.game, self.game.garden
  if self.carry then return { kind = "return" } end
  if game.sign_ready and not self.sign then return { kind = "plant" } end
  if self.peace then return { kind = "peace" } end
  if self.hat == "ground" or self.hat == "pond" then return { kind = "hat" } end
  if self.sign == "ground" or self.sign == "pond" then
    if self.sign == "pond" then return { kind = "peace_soon" } end
    return { kind = "sign" }
  end
  for _, wet in ipairs({ false, true }) do
    for _, group in ipairs(garden.groups) do
      if group.wet == wet then return { kind = wet and "fish" or "fetch", group = group } end
    end
  end
  local calm = vim.tbl_filter(function(letter) return not letter.away and not letter.group end, garden.letters)
  if #calm == 0 then return { kind = "idle" } end
  return { kind = "tend", letter = calm[math.random(#calm)], delay = 0 }
end

local work = {}

function work.idle(self) self.job = nil self.wait = 60 end

function work.tend(self, job)
  if not self:reach(job.letter.r, job.letter.c - 4, job.letter.c + 4, 0.42) then return end
  job.delay = job.delay + 1
  self.watering = true
  if job.delay == 12 and math.random() < 0.6 then
    local word = self.game.garden:word_at(job.letter.hr, job.letter.hc)
    self:line("tend", word and garden_text(word) or job.letter.ch)
  end
  if job.delay > 70 then self.job, self.watering, self.wait = nil, nil, 20 end
end

function work.gap(self, job)
  if #self.game.bird.train == 0 then self.job = nil return end
  if self:reach(job.r, job.c, job.letters[#job.letters].hc, 0.8) then
    self:remark(job.letters)
    self.wait = 28
    self.job = { kind = "chase", said = 0 }
  end
end

function work.chase(self, job)
  local game, bird, garden = self.game, self.game.bird, self.game.garden
  local wants_hat = self.hat == "goose"
  local wants_sign = self.sign == "goose"
  if #bird.train == 0 and not wants_hat and not wants_sign then self.job = nil return end
  job.said = job.said + 1
  if job.said % 170 == 0 then self:line(wants_hat and #bird.train == 0 and "hat" or "chase") end
  if bird.swimming then
    local pond = garden.pond
    if self:go(pond.c - pond.rc - HALF - 2, pond.r * 2, 0.8) and job.said % 150 == 60 then self:line("bank") end
    return
  end
  local tail = bird.train[#bird.train]
  local x, y = tail and tail.x or bird.bx, tail and tail.y * 2 + MIDDLE or bird.by + MIDDLE + 2
  local side = self.x < x and -1 or 1
  local close = self:go(x + side * (HALF + 1), y, 0.85)
  if not close and math.abs(self.x - x) + math.abs(self.y - y) > 8 then return end
  if tail then
    self.job = { kind = "tug" }
    game.pulls = 0
    self:line("tug")
    game:hint("pull! move away")
  elseif bird.still < 50 then
    return
  elseif wants_hat then
    self.hat, self.job, self.wait = "head", nil, 50
    self:feel("cheer", 40)
    self:line("hat_back")
  else
    self.sign, self.job, self.wait = "carried", { kind = "plant" }, 20
    self:line("hat_back")
  end
end

function work.fetch(self, job)
  local group = job.group
  local first, last = group.letters[1], group.letters[#group.letters]
  if not first or not vim.tbl_contains(self.game.garden.groups, group) then self.job = nil return end
  if self:reach(first.r, first.c, last.c, 0.6) then
    self.carry = group.letters
    self.game.garden:take(vim.list_slice(group.letters))
    self.job, self.wait = { kind = "return" }, 14
  end
end

function work.fish(self, job)
  local garden, group = self.game.garden, job.group
  if #group.letters == 0 or not vim.tbl_contains(garden.groups, group) then self.job = nil return end
  local pond = garden.pond
  if not self:go(pond.c - pond.rc - HALF - 3, pond.r * 2, 0.6) then return end
  self.facing = 1
  job.time = (job.time or 0) + 1
  if job.time == 5 then self:line("fishing") end
  if job.time < 90 then return end
  local first = group.letters[1]
  group.hooked = true
  self.rod = { r = first.r, c = first.c }
  if job.time > 130 and job.time % 3 == 0 then
    for _, letter in ipairs(group.letters) do
      letter.c = math.max(math.floor(self.x + HALF + 4), letter.c - 1)
    end
    garden:index()
    if first.c <= self.x + HALF + 5 then
      self.carry, self.rod = group.letters, nil
      garden:take(vim.list_slice(group.letters))
      self.job, self.wait = { kind = "return" }, 14
    end
  end
end

work["return"] = function(self)
  if not self.carry then self.job = nil return end
  local home, last = self.carry[1], self.carry[#self.carry]
  if self:reach(home.hr, home.hc, last.hr == home.hr and last.hc or home.hc, 0.62) then
    self.game.garden:restore(self.carry)
    self.carry, self.job, self.wait = nil, nil, 30
    self:feel("cheer", 30)
    self:line("placed")
  end
end

function work.hat(self, job)
  if self.hat ~= "ground" and self.hat ~= "pond" then self.job = nil return end
  if self.hat == "pond" then
    local pond = self.game.garden.pond
    if not self:go(pond.c - pond.rc - HALF - 3, pond.r * 2, 0.7) then return end
    self.facing = 1
    job.time = (job.time or 0) + 1
    if job.time == 4 then self:say("My hat is a boat.", 80) end
    if job.time < 90 then return end
    self.rod = { r = self.hat_r, c = self.hat_c }
    if job.time > 120 then self.hat_c = self.hat_c - 0.3 end
    if self.hat_c > self.x + HALF + 6 then return end
    self.rod = nil
  elseif not self:reach(self.hat_r, self.hat_c - 4, self.hat_c + 4, 0.7) then
    return
  end
  self.hat, self.job, self.wait = "head", nil, 30
  self:feel("cheer", 30)
  self:line("hat_back")
end

function work.sign(self)
  if self:reach(self.sign_r, self.sign_c - 5, self.sign_c + 5, 0.7) then
    self.sign, self.job, self.wait = "carried", { kind = "plant" }, 20
  end
end

function work.plant(self, job)
  local garden = self.game.garden
  if not self.sign then self.sign = "carried" self:line("sign") end
  local pond = garden.pond
  if self:go(pond.c - pond.rc - HALF - 5, (pond.r - pond.rr) * 2 - 2, 0.6) then
    self.sign, self.sign_r, self.sign_c = "planted", math.floor(self.y / 2) - 1, math.floor(self.x + HALF + 7)
    self.job, self.wait = nil, 60
    self:say("There. Rules.", 90)
    self.game:sign_planted()
  end
end

function work.sneak(self)
  local bird = self.game.bird
  if not bird.asleep then self.job, self.speech = nil, nil return end
  if not self:go(bird.bx + bird.dir * (HALF + 10), bird.by + MIDDLE + 2, 0.3) then return end
  self.sneaked, self.job, self.wait, self.facing = true, nil, 70, bird.bx > self.x and 1 or -1
  self:feel("cheer", 60)
  self:say("HONK.", 60)
  self.game.rings[#self.game.rings + 1] = { x = self.x, y = self.y - MIDDLE, t = 0 }
  bird.asleep, bird.still, bird.open = false, 0, 12
  bird.hy, bird.by, bird.bx = bird.hy - 12, bird.by - 12, bird.bx - bird.dir * 12
  self.game:splash(math.floor(bird.by / 2) + 4, bird.bx)
  self.game:hint("!?")
end

function work.peace_soon(self)
  self.job, self.wait = { kind = "peace" }, 60
  self:say("...", 60)
  self.peace = 0
end

function work.peace(self, job)
  local garden, script = self.game.garden, self.game.script
  local pond = garden.pond
  if not self:go(pond.c - pond.rc - HALF, pond.r * 2 + 2, 0.45) then return end
  self.sitting = true
  job.time = (job.time or 0) + 1
  if job.time % 120 == 30 and self.peace < #script.peace then
    self.peace = self.peace + 1
    self:say(script.peace[self.peace], 100)
    if self.peace == 4 then self.oats = true end
  end
  if self.oats and job.time % 34 == 0 and #self.game.crumbs < 9 then
    table.insert(self.game.crumbs, {
      x = self.x + HALF + 1, y = self.y / 2 - 3, vx = 0.4 + math.random() * 0.7, vy = -0.35, floor = pond.r + math.random(-1, 2),
    })
  end
end

work.tug = Keeper.tug

function Keeper:step()
  local bird = self.game.bird
  if self.speech then
    self.speech.left = self.speech.left - 1
    if self.speech.left <= 0 then self.speech = nil end
  end
  if self.mood then
    self.mood.left = self.mood.left - 1
    if self.mood.left <= 0 then self.mood = nil end
  end
  self.blink = (self.blink + 1) % 110
  self.hop = math.max(0, (self.hop or 0) - 1)
  self.tumble = math.max(0, (self.tumble or 0) - 1)
  self.moving = false
  if self.stun then
    self.stun = self.stun - 1
    if self.stun <= 0 then self.stun = nil end
    return
  end
  local kind = self.job and self.job.kind
  local thief = #bird.train > 0 or self.hat == "goose" or self.sign == "goose"
  if thief and not self.carry and kind ~= "chase" and kind ~= "gap" and kind ~= "tug" and not (self.peace and #bird.train == 0) then
    self.rod, self.watering, self.sitting = nil, nil, nil
    for _, group in ipairs(self.game.garden.groups) do group.hooked = nil end
    if #bird.train > 0 then
      local letters = {}
      for i, link in ipairs(bird.train) do letters[i] = link.letter end
      local near = math.abs(bird.hx - self.x) < 45
      if near then
        self:remark(letters)
        self.job, self.wait = { kind = "chase", said = 0 }, 26
      else
        self.job, self.wait = { kind = "gap", r = letters[1].hr, c = letters[1].hc, letters = letters }, 10
      end
    else
      self:line(self.hat == "goose" and "hat" or "sign_taken")
      self.job, self.wait = { kind = "chase", said = 0 }, 40
    end
  end
  if self.wait > 0 then
    self.wait = self.wait - 1
    return
  end
  if bird.asleep and bird.still > 520 and not self.sneaked and not self.peace and (not self.job or kind == "tend") then
    self.job, self.watering = { kind = "sneak" }, nil
  end
  self.job = self.job or self:choose()
  work[self.job.kind](self, self.job)
end

function Keeper:pose()
  local beat = math.floor(self.game.tick / 5.5)
  local function moving(name) return faces[name][beat % #faces[name] + 1] end
  if self.tumble > 0 then return faces.shock[self.tumble % 4 < 2 and 1 or 2] end
  if self.stun then return self.hop > 0 and faces.shock[1] or moving("shock") end
  if self.mood then return moving(self.mood.name) end
  if self.job and self.job.kind == "tug" then return moving("tug") end
  if self.carry or self.sign == "carried" then return CARRYING end
  if self.sitting then return moving(self.peace >= #self.game.script.peace and not self.speech and "sleep" or "rest") end
  if self.blink < 4 then return "⟦-╸-⟧" end
  return "⟦•╸•⟧"
end

function M.face(text, facing)
  local left, face, right = text:match("^(.-)⟦(.-)⟧(.*)$")
  local nose = facing > 0 and "╺" or "╸"
  face = table.concat(vim.fn.split(face, "\\zs"), " "):gsub("╺", nose):gsub("╸", nose)
  if facing < 0 and MIRROR[right] then left, right = MIRROR[right], MIRROR[left] or "" end
  return left, face, right
end

function Keeper:draw(canvas, colors)
  local lift = self.hop > 0 and math.floor(math.sin(self.hop / 10 * math.pi) * 2.5) or 0
  local x, r = math.floor(self.x + 0.5) - HALF, math.floor(self.y / 2) - 3 - lift
  if self.tumble > 0 or self.sitting and not self.stun then
    r = r + 1
  elseif not self.wading then
    local swing = math.floor(self.stride / 2) % 2
    for i, foot in ipairs({ 2, 6 }) do
      canvas:pixel(x + foot, r * 2 + 6, colors.cinch)
      if not self.moving or (i == 1) == (swing == 0) then canvas:pixel(x + foot, r * 2 + 7, colors.cinch) end
    end
  end
  local y = r * 2
  canvas:sprite(FRAME, x, y, { C = colors.cinch, D = colors.inside })
  local left, face, right = M.face(self:pose(), self.facing)
  canvas:write(r + 1, x + 2, face, canvas:group(colors.cinch, colors.inside, "bold"))
  canvas:write(r + 1, x - api.nvim_strwidth(left), left, colors.cinch)
  canvas:write(r + 1, x + 9, right, colors.cinch)
  local crown = y - 2
  if self.hat == "head" then
    crown = y - (self.hop > 4 and 5 or 3)
    canvas:sprite(M.HAT, x, crown, { Y = colors.hat, R = colors.band })
  else
    canvas:pixel(x + 4, y - 1, colors.cinch)
    canvas:pixel(x + 5, y - 2, colors.cinch)
  end
  if self.watering then
    local ahead = self.facing > 0
    canvas:sprite(CAN, ahead and x + 9 or x - 4, y + 2, { B = colors.can }, not ahead)
    canvas:put(r + 3 + (self.game.tick % 12 < 6 and 0 or 0.6), ahead and x + 13 or x - 5, "'", colors.water)
  end
  local top = math.floor(crown / 2) - 1
  if self.carry then
    local width = math.min(#self.carry, 46)
    local from = math.max(0, math.min(canvas.w - width, math.floor(self.x - width / 2)))
    for i = 1, width do canvas:put(top, from + i - 1, self.carry[i].ch, colors.held, "bold") end
    top = top - 1
  end
  if self.sign == "carried" then self.game:draw_sign(canvas, top - 1, math.floor(self.x) - 5, true) top = top - 3 end
  if self.rod then
    local x0, y0, x1, y1 = x + 9, y, self.rod.c, self.rod.r * 2
    canvas:pixel(x0, y + 2, colors.beak)
    canvas:pixel(x0 + 1, y + 1, colors.beak)
    local steps = math.max(1, math.abs(x1 - x0))
    for i = 1, steps do
      local t = i / steps
      if i % 2 == 0 then canvas:put((y0 + (y1 - y0) * t - math.sin(t * math.pi) * 3) / 2, x0 + (x1 - x0) * t, "·", colors.quiet) end
    end
  end
  self.speech_row = top
end

return M
