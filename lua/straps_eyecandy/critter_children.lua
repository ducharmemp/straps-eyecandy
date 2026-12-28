local highlights = require("straps_eyecandy.highlights")
local layout = require("straps_eyecandy.critter_view")
local scenes = require("straps_eyecandy.critter_scenes")
local session = require("straps_eyecandy.session")
local LOOP_SPACING, MAIN_ROOM = 5, 10

local function children_of(buf, t, actors, hide, grow_ms)
  local list, running = {}, {}
  for _, child in ipairs(require("straps.loop").running_sessions()) do
    if vim.b[child].straps_parent == buf then
      local actor = actors[child]
      if not actor or actor.leaving then
        if actor then hide(actor) end
        actors[child] = { child = child, born = t }
      end
      running[child] = true
      list[#list + 1] = child
    end
  end
  for key, actor in pairs(actors) do
    if actor.child and not running[key] then
      if not actor.leaving then
        actor.leaving, actor.miss = t, scenes.chance(5)
        actor.lingers = not actor.miss and scenes.chance(6)
      end
      if t - actor.leaving < grow_ms * (actor.lingers and 4 or 1) and vim.api.nvim_buf_is_valid(key) then
        list[#list + 1] = key
      else
        hide(actor)
        actors[key] = nil
      end
    end
  end
  table.sort(list)
  return list
end

local function greeting(actor, phase)
  if phase < 0.5 then return "(•)" end
  if phase < 5 / 6 then return actor.miss and "╯ ╱(°)" or "╯✦╰(^)" end
  if not actor.lingers then return "·" end
  if phase < 1.5 then return "╯» (°)" end
  if phase < 2 then return "╮ (•)" end
  if phase < 3.75 then return "╰♥(^)" end
  return "·"
end

local function returning(view, main, phase, actor, x, lane)
  if not main.mark or main.clickable then return end
  local lnum = view.lines[main.row]
  if not lnum then return end
  local text = greeting(actor, phase)
  local target = main.col + main.width + 1 + lane * 7
  if phase < 0.5 and x then target = target + math.floor(math.max(0, x - target) * (1 - phase * 2)) end
  if target + vim.api.nvim_strwidth(text) - 1 > view.right then return end
  return { name = "child", lnum = lnum, x = target, text = text, direct = true }
end

local function patrol(actor, i, t, grow_ms, header, from, to)
  if not from then return end
  local age = (t - actor.born) / grow_ms
  local x = from + (i - 1) * LOOP_SPACING + 4
  local text
  if age < 1 then
    text = ({ "·", "(", "()" })[math.floor(age * 3) + 1]
    local direction = i % 2 == 1 and -1 or 1
    x = x + direction * math.floor((1 - age) * 4)
  else
    x = x + math.floor(math.sin(t / 300 + i * 2) + 0.5)
    text = math.floor(t / 260 + i) % 2 == 0 and "(•)" or "(∙)"
  end
  if x <= to then return { name = "child", lnum = header, x = x, text = text, direct = true } end
end

return function(view, header, spot, t, actors, place, hide, grow_ms)
  local list = children_of(view.buf, t, actors, hide, grow_ms)
  local from, to, returning_count = nil, nil, 0
  if header then from, to = layout.free(view, header, 3) end
  if from and spot and layout.row(view, spot) == view.rows[header] then from = from + layout.PACING + MAIN_ROOM end
  for i, child in ipairs(list) do
    local actor, target = actors[child]
    if actor.leaving and spot and spot.priority then
      hide(actor)
    elseif actor.leaving then
      local x = from and from + (i - 1) * LOOP_SPACING + 4
      target = returning(view, actors.main, (t - actor.leaving) / grow_ms, actor, x, returning_count)
      returning_count = returning_count + 1
    else
      target = patrol(actor, i, t, grow_ms, header, from, to)
    end
    if target then
      place(view, actor, target, highlights.lane(session.lane(child)), t)
    else
      hide(actor)
    end
  end
  return #list > 0
end
