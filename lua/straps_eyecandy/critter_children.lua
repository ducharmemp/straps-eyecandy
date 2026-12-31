local highlights = require("straps_eyecandy.highlights")
local layout = require("straps_eyecandy.critter_view")
local scenes = require("straps_eyecandy.critter_scenes")
local session = require("straps_eyecandy.session")
local LOOP_SPACING, LANE_WIDTH, MAIN_ROOM = 5, 7, 10
local BIRTH_POSE_MS, SWAY_MS, BLINK_FROM_MS, BLINK_UNTIL_MS, RUN_BACK_MS, WAIT_MS = 240, 720, 270, 450, 450, 3000
local BIRTH, SWAY, BLINK_STEP = { "·", "(", "()" }, { 0, -1, 0, 1 }, 3
local FADE = { text = "·", ms = 240 }
local HIGH_FIVE = { { text = "╯✦╰(^)", ms = 900 }, FADE }
local MISS = { { text = "╯ ╱(°)", ms = 900 }, FADE }
local LINGER = { HIGH_FIVE[1], { text = "╯» (°)", ms = 900 }, { text = "╮ (•)", ms = 720 }, { text = "╰♥(^)", ms = 1800 }, FADE }

local function return_pose(actor, t)
  if not actor.greeted then return t - actor.leaving < RUN_BACK_MS + WAIT_MS and "(•)" or nil end
  local age = t - actor.greeted
  for _, pose in ipairs(actor.poses) do
    if age < pose.ms then return pose.text end
    age = age - pose.ms
  end
end

local function children_of(buf, t, actors, hide)
  local list, running = {}, {}
  for _, child in ipairs(require("straps.loop").running_sessions()) do
    if vim.b[child].straps_parent == buf then
      local actor = actors[child]
      if not actor or actor.leaving then
        if actor then hide(actor) end
        actors[child] = { child = child, born = t, first_step = #list }
      end
      running[child] = true
      list[#list + 1] = child
    end
  end
  for key, actor in pairs(actors) do
    if actor.child and not running[key] then
      if not actor.leaving then
        actor.leaving, actor.poses = t, scenes.chance(5) and MISS or scenes.chance(6) and LINGER or HIGH_FIVE
      end
      if return_pose(actor, t) and vim.api.nvim_buf_is_valid(key) then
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

local function free_lane(actors)
  local used, lane = {}, 0
  for _, actor in pairs(actors) do
    if actor.lane then used[actor.lane] = true end
  end
  while used[lane] do lane = lane + 1 end
  return lane
end

local function return_target(view, main, spot, t, actor, x, slipping)
  if not spot or not main.mark or main.clickable then return end
  local lnum = view.lines[main.row]
  if not lnum then return end
  local arrived = layout.arrived(main, spot) and not spot.celebrating and not slipping
  if arrived and t - actor.leaving >= RUN_BACK_MS then actor.greeted = actor.greeted or t end
  local text = return_pose(actor, t)
  local target = main.col + math.max(main.width, spot.width or 0) + 1 + actor.lane * LANE_WIDTH
  if x then target = target + math.floor(math.max(0, x - target) * math.max(0, 1 - (t - actor.leaving) / RUN_BACK_MS)) end
  if target + vim.api.nvim_strwidth(text) - 1 > view.right then return end
  return { name = "child", lnum = lnum, x = target, text = text, direct = true }
end

local function patrol(actor, i, t, header, from, to)
  if not from then return end
  local age, x = t - actor.born, from + (i - 1) * LOOP_SPACING + 4
  local birth = #BIRTH * BIRTH_POSE_MS
  local text
  if age < birth then
    text = BIRTH[math.floor(age / BIRTH_POSE_MS) + 1]
    x = x + (i % 2 == 1 and -1 or 1) * math.floor((1 - age / birth) * 4)
  else
    local step = (math.floor((age - birth) / SWAY_MS) + actor.first_step) % #SWAY + 1
    local within = (age - birth) % SWAY_MS
    x = x + SWAY[step]
    text = step == BLINK_STEP and within >= BLINK_FROM_MS and within < BLINK_UNTIL_MS and "(-)" or "(•)"
  end
  if x <= to then return { name = "child", lnum = header, x = x, text = text, direct = true } end
end

return function(view, header, spot, t, actors, place, hide, slipping)
  local list = children_of(view.buf, t, actors, hide)
  local from, to
  if header then from, to = layout.free(view, header, 3) end
  if from and spot and layout.row(view, spot) == view.rows[header] then from = from + layout.PACING + MAIN_ROOM end
  for i, child in ipairs(list) do
    local actor, target = actors[child], nil
    if actor.leaving and spot and spot.priority then
      hide(actor)
      actors[child] = nil
    else
      if actor.leaving then
        actor.lane = actor.lane or free_lane(actors)
        target = return_target(view, actors.main, spot, t, actor, from and from + (i - 1) * LOOP_SPACING + 4, slipping)
      else
        target = patrol(actor, i, t, header, from, to)
      end
      if target then
        place(view, actor, target, highlights.lane(session.lane(child)), t)
      else
        hide(actor)
        if actor.greeted then actors[child] = nil end
      end
    end
  end
  return #list > 0
end
