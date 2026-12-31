local layout = require("straps_eyecandy.critter_view")
local highlights = require("straps_eyecandy.highlights")
local M = { TOY_MS = 2700 }
local CHASE_STEP_MS, SPRINT_MS, SLIP_AFTER_MS, SLIP_STEP_MS, SLIP_MS = 540, 2100, 5000, 600, 3600
local CATCH_WIDTH = vim.api.nvim_strwidth("⟦^╹^⟧╯><>")

function M.chance(n) return math.random(n) == 1 end

function M.slipping(s, t)
  local age = s.slip and s.pace and t - s.pace - SLIP_AFTER_MS
  return age and age >= 0 and age < SLIP_MS or false
end

function M.results(s, exchange, newest, done)
  if not exchange then return end
  local results = exchange.results
  if s.index ~= exchange.index then
    s.index, s.seen, s.calls, s.edit = exchange.index, {}, {}, nil
    done = newest and exchange.index > newest and 0 or #results
    for i = 1, done do s.seen[results[i].id] = true end
  end
  for i = done + 1, #results do
    local r = results[i]
    if not s.seen[r.id] and r.state == "ok" and highlights.family(r.name) == "Edit" then s.edit = true end
    s.seen[r.id] = true
  end
end

function M.finish(s, cheer)
  if cheer and M.chance(3) then
    s.start, s.chase = cheer, s.edit
    s.catch = s.chase and M.chance(3)
  end
  s.edit = nil
end

function M.update(s, running, asked, calls, t)
  if running or asked then
    if s.nest_visible and not asked then s.scatter = t end
    s.nest_visible = nil
    s.nest, s.cursor, s.start, s.caught, s.dream = nil, nil, nil, nil, nil
    s.find, s.sneeze, s.nod, s.bedding = nil, nil, nil, nil
  end
  if asked then
    s.scatter, s.toss, s.pace = nil, nil, nil
    s.paused = s.paused or t
    return
  end
  if s.paused then
    local delay = t - s.paused
    for _, call in pairs(s.calls or {}) do call.at = call.at + delay end
    if s.pile then s.pile = s.pile + delay end
    s.paused = nil
  end
  local open, continued = {}, false
  if running then
    for _, call in ipairs(calls) do
      if s.calls[call.id] then continued = true end
      open[call.id] = s.calls[call.id] or { at = t }
    end
  end
  if next(open) and not continued then s.pile = nil end
  s.calls = open
  if next(open) then
    s.toss, s.pace = nil, nil
    if #calls >= 2 then s.pile = s.pile or t end
  elseif s.pile then
    s.pile, s.toss = nil, t
  end
  if not running or asked then s.pace = nil end
end

local function pose(view, spot, text, x)
  local from, to = layout.free(view, spot.lnum, vim.api.nvim_strwidth(text), spot.up)
  if from then
    spot.scripted = true
    spot.text, spot.x = text, math.max(from, math.min(to, x or spot.x))
    return true
  end
end

local function prop(spot, text, dx, dy)
  spot.prop = { text = text, dx = dx, dy = dy or 0 }
end

local function ease(a, b, fraction)
  return math.floor(a + (b - a) * fraction * fraction * (3 - 2 * fraction) + 0.5)
end
local function celebrate(s, view, spot, age)
  local from = layout.free(view, spot.lnum, 7, spot.up)
  if not from then return end
  local finish = spot.x
  spot.celebrating = true
  if s.chase then
    local step = math.floor(age / CHASE_STEP_MS) + 1
    local faces = { "⟦•╸•⟧", "⟦·╸·⟧", "⟦>╸<══⟧", "⟦°╹°⟧", "⟦•╺•⟧", "⟦>╺<⟧", s.catch and "⟦^╹^⟧✦" or "⟦°╹°⟧?" }
    local offsets = { 0, 12, 14, 9, 6, 6, 11, 0 }
    pose(view, spot, faces[step], finish - ease(offsets[step], offsets[step + 1], age % CHASE_STEP_MS / CHASE_STEP_MS))
    if step < 7 then prop(spot, "✦", ({ 11, 9, 9, -4, -6, -3 })[step]) end
  else
    local distance = math.min(20, finish - from)
    local offset
    if age < 450 then offset = ease(0, -distance, age / 450)
    elseif age < 1000 then offset = ease(-distance, 4, (age - 450) / 550)
    else offset = ease(4, 0, (age - 1000) / 1100) end
    local face = age < 450 and "⟦•╺══•⟧" or age < 1000 and "⟦•══╸•⟧" or age < 1300 and "╴⟦>╻<⟧" or "⟦•╺•⟧"
    pose(view, spot, face, finish + offset)
  end
end

local function cursor(s, view, spot, t)
  local row, col = vim.fn.screenrow(), vim.fn.screencol()
  local prev = s.cursor
  local dx = col - spot.x - 2
  local distance = math.abs(dx) + 4 * math.abs(row - layout.row(view, spot))
  if not prev or prev.row ~= row or prev.col ~= col then
    local side = dx < 0 and -1 or 1
    local offset, face
    if prev and prev.distance <= 10 and distance > prev.distance then
      offset, face = side * 3, "⟦•╹•⟧╯"
    elseif prev and distance <= 10 then
      offset = distance <= 4 and -side * 5 or 0
      face = side < 0 and "⟦•╺•⟧" or "⟦•╸•⟧"
    end
    s.cursor = { row = row, col = col, distance = distance, at = t, offset = offset, face = face }
  end
  local c = s.cursor
  if c.face and t - c.at < 1100 then
    pose(view, spot, c.face, spot.x + c.offset)
    return true
  end
end

local function punctuation(memory, view, spot, age)
  local s = memory.scene
  if s.find == nil then s.find = not memory.pocket and M.chance(4) end
  if not s.find then return end
  if age < 600 then
    pose(view, spot, "⟦•╺•⟧")
    prop(spot, ";", -3)
  elseif age < 1400 then
    pose(view, spot, ";╰⟦°╺°⟧", spot.x - 2)
  elseif age < 2000 then
    pose(view, spot, "⟦•╻•⟧;", spot.x - 1)
  else
    pose(view, spot, "⟦^╹^⟧")
    memory.pocket = ";"
  end
end

local function sneeze(s, view, spot, age)
  if s.sneeze == nil then
    s.sneeze = M.chance(5)
    s.abort = s.sneeze and M.chance(3)
  end
  if not s.sneeze then return end
  if age < 1200 then
    pose(view, spot, age < 600 and "⟦·╹·⟧" or "⟦>╹<⟧")
  elseif s.abort then
    if age < 1800 then pose(view, spot, "⟦°╻°⟧") end
  elseif age < 1600 then
    pose(view, spot, "⟦>╸<⟧", spot.x - 4)
    prop(spot, "˙·", 6)
  else
    pose(view, spot, "⟦·╻·⟧", spot.x - ease(4, 0, (age - 1600) / 1200))
  end
end

local function idle(memory, view, spot, t, age, sleep)
  local s = memory.scene
  if s.caught and t - s.caught < M.TOY_MS then
    local dt = t - s.caught
    pose(view, spot, dt < 900 and "⟦^╹^⟧╯○" or dt < 1800 and "⟦°╹°⟧!" or "⟦•╹•⟧")
    if dt >= 900 and dt < 1800 then prop(spot, "○", 7, 1) end
  elseif s.start and t >= s.start and t - s.start < (s.chase and 7 * CHASE_STEP_MS or SPRINT_MS) then
    celebrate(s, view, spot, t - s.start)
  elseif spot.name == "rest" and cursor(s, view, spot, t) then
    return
  elseif age >= 6000 and age < 8600 then
    punctuation(memory, view, spot, age - 6000)
  elseif age >= 13000 and age < 15800 then
    sneeze(s, view, spot, age - 13000)
  elseif age >= sleep - 9000 and age < sleep - 6000 then
    if s.nod == nil then s.nod = M.chance(3) end
    if s.nod then
      local step = math.floor((age - sleep + 9000) / 600) + 1
      pose(view, spot, ({ "⟦-╹-⟧", "⟦-╻-⟧", "⟦°╹°⟧!", "⟦O╹O⟧", "⟦·╹·⟧" })[step])
    end
  elseif age >= sleep - 6000 then
    if s.nest == nil then s.nest = M.chance(3) end
    local frame
    if age > sleep then
      local cycle = math.floor((age - sleep) / 14000)
      if s.dream ~= cycle then s.dream, s.bad = cycle, M.chance(6) end
      frame = math.floor((age - sleep) % 14000 / 700)
      if s.bad and frame == 12 then
        pose(view, spot, "⟦°╹°⟧!")
        return
      end
    end
    s.nest_visible = nil
    if s.nest then
      local stage = math.min(4, math.floor((age - sleep + 6000) / 1400) + 1)
      local bed = ({ "⟦•╸•⟧╯,", ",⟦•╸•⟧╯;", "(,⟦•╺•⟧;)", "(,⟦-╻-⟧ z;)" })[stage]
      local saved = memory.pocket or s.bedding
      if saved and stage == 1 then bed = "⟦^╸^⟧╯" .. saved end
      if pose(view, spot, bed, spot.x - 2) then
        spot.on_draw = function()
          s.nest_visible = true
          if memory.pocket then s.bedding, memory.pocket = memory.pocket, nil end
        end
      end
    end
    if not frame then return end
    if frame >= 2 and frame <= 10 then
      prop(spot, ({ "(✓)", "(><>)", "((•))" })[math.floor((frame - 2) / 3) + 1], -7)
    elseif s.bad and frame == 11 then
      prop(spot, "(build ✗)", -11)
    end
  end
end

local function work(s, view, spot, t)
  local call = s.calls[spot.id]
  if s.pile then
    local count = math.min(3, 1 + math.floor((t - s.pile) / 600))
    pose(view, spot, ({ "⟦•╸•⟧▤", "▤⟦•╸•⟧▤", "▤▤⟦• •⟧▤▤" })[count])
  elseif call and highlights.family(spot.tool) == "Run" and (call.fishing_from or spot.pose_at - call.at >= 10000) then
    if not call.fishing_from then
      if spot.loop_returning then call.greeting_pose = spot.pose_at end
      if call.greeting_pose == spot.pose_at then return end
      call.fishing_from, call.fish = spot.pose_at - call.at, M.chance(3)
    end
    if not call.fish then return end
    local age = t - call.at - call.fishing_from
    spot.width = CATCH_WIDTH
    if age % 9000 >= 4680 then return end
    local catch = ({ ";", "}", "><>" })[math.floor(age / 9000) % 3 + 1]
    pose(view, spot, age % 9000 < 3300 and "⟦•╸•⟧╱─┐" or "⟦^╹^⟧╯" .. catch)
    if age % 9000 < 3300 then prop(spot, "│", 7, 1) end
  end
end

function M.pose(memory, view, spot, t, sleep)
  local s = memory.scene
  if not spot or spot.clickable or spot.name ~= "sleep" then s.nest_visible = nil end
  if not spot or spot.clickable then return end
  if spot.name == "think" then
    if not s.pace then s.pace, s.slip = t, M.chance(4) end
    if M.slipping(s, t) then
      local step = math.floor((t - s.pace - SLIP_AFTER_MS) / SLIP_STEP_MS) + 1
      local text = ({ "⟦°╹°⟧!", "╭⟦>╻<⟧", "╱⟦°╻°⟧", "╲⟦°╻°⟧", "╭⟦>╻<⟧", "⟦^╹^⟧╯" })[step]
      spot.direct = true
      pose(view, spot, text)
    end
  elseif spot.name == "work" then
    work(s, view, spot, t)
  elseif spot.name == "rest" or spot.name == "sleep" then
    idle(memory, view, spot, t, t - memory.still, sleep)
  elseif spot.name ~= "cheer" then
    s.toss, s.scatter = nil, nil
    return
  end
  if s.scatter and t - s.scatter < 800 then
    prop(spot, ", ; )", 7 + math.floor((t - s.scatter) / 120))
  elseif s.toss and t - s.toss < 1000 then
    spot.direct = true
    prop(spot, "▤ ˙ ▤", 8 + math.floor((t - s.toss) / 160), t - s.toss < 500 and -1 or 0)
  end
end

return M
