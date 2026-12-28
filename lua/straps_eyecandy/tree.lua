local session = require("straps_eyecandy.session")
local timeline = require("straps_eyecandy.timeline")
local overlay = require("straps_eyecandy.overlay")
local rope = require("straps_eyecandy.rope")
local scrub = require("straps_eyecandy.scrub")
local views = require("straps_eyecandy.views")
local ticker = require("straps_eyecandy.ticker")
local M = { MAX = 4, ROOT_MIN = 56, NEED_MS = 500, RETRY_MS = 5000, SECOND_MS = 1000, THROW_MS = 2000, TICK_MS = require("straps_eyecandy.ticker").INTERVAL }
local api = vim.api
local trees = {}
local started = {}
local FILL = { vert = "┃", horiz = "━", horizup = "┻", horizdown = "┳", vertleft = "┫", vertright = "┣", verthoriz = "╋" }

function M.get(tab)
  return trees[tab or api.nvim_get_current_tabpage()]
end

function M.all()
  return trees
end

local function valid(win)
  return win and api.nvim_win_is_valid(win)
end

local function children(tree)
  local out = {}
  for _, item in ipairs(session.tree(tree.root)) do
    if item.buf ~= tree.root then out[#out + 1] = item end
  end
  return out
end

local function lanes(tree)
  return session.tree(tree.root)
end

local function timeline_height(tree)
  return math.max(vim.o.winminheight + 1, 4, math.min(8, #lanes(tree) + 2))
end

local function winbar_rows(tree)
  if require("straps").config.session_winbar ~= false or vim.go.winbar ~= "" then return 1 end
  local win = tree and tree.root_win
  return (win and api.nvim_win_is_valid(win) and vim.wo[win].winbar ~= "") and 1 or 0
end

local function root_min(tree)
  return math.max(8, vim.o.winminheight + winbar_rows(tree) + 1)
end

local function pane_rows(tree)
  return math.max(1, vim.o.winminheight) + winbar_rows(tree)
end

local function rows()
  local tabline = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #api.nvim_list_tabpages() > 1)) and 1 or 0
  return vim.o.lines - vim.o.cmdheight - tabline
end

local function planned_cost(tree)
  return timeline_height(tree) + 1 - (vim.o.laststatus == 0 and 1 or 0)
end

local function is_float(win)
  return api.nvim_win_get_config(win).relative ~= ""
end

local function in_tab(tree, win)
  return valid(win) and api.nvim_win_get_tabpage(win) == tree.tab
end
local function timeline_open(tree)
  return in_tab(tree, tree.timeline_win) and api.nvim_win_get_buf(tree.timeline_win) == tree.timeline_buf
end

local function timeline_cost(tree)
  if not timeline_open(tree) then return 0 end
  return planned_cost(tree)
end

local function textoff(win)
  local info = valid(win) and vim.fn.getwininfo(win)[1]
  return info and info.textoff or 0
end

local function fits_split(tree)
  return vim.o.columns >= 2 * (M.ROOT_MIN + textoff(tree.root_win)) + 1
end

local function root_width(tree)
  local off = textoff(tree.root_win)
  return math.min(math.max(M.ROOT_MIN + off, math.floor(vim.o.columns * 0.55)), vim.o.columns - M.ROOT_MIN - 1 - off)
end

local function own_list(win, buf, keep, before)
  local current = vim.fn.getloclist(win, { id = 0, title = 0 })
  local old = before and require("straps.findings").stored(before)
  local mine = current.id == 0 or current.id == vim.w[win].straps_tree_list or (old ~= nil and current.title == old.title)
  if not keep or mine then pcall(vim.fn.setloclist, win, {}, "f") end
  vim.w[win].straps_tree_list = nil
  local stored = buf and require("straps.findings").stored(buf)
  if stored then
    pcall(vim.fn.setloclist, win, {}, " ", { title = stored.title, items = stored.items })
    vim.w[win].straps_tree_list = vim.fn.getloclist(win, { id = 0 }).id
  end
end

local say = session.notify

local function quietly(fn)
  local straps = require("straps")
  local global, project = straps.load_global_registry, straps.load_project_registry
  straps.load_global_registry, straps.load_project_registry = function() end, function() end
  local ok, err = pcall(fn)
  straps.load_global_registry, straps.load_project_registry = global, project
  if not ok then error(err, 0) end
end

local function fill(win)
  local keys, order = {}, {}
  for item in vim.gsplit(vim.wo[win].fillchars, ",", { plain = true, trimempty = true }) do
    local key, value = item:match("^([^:]+):(.*)$")
    if key then
      if not keys[key] then order[#order + 1] = key end
      keys[key] = value
    end
  end
  for key, value in pairs(FILL) do
    if vim.fn.strwidth(value) == 1 then
      if not keys[key] then order[#order + 1] = key end
      keys[key] = value
    end
  end
  local parts = {}
  for _, key in ipairs(order) do parts[#parts + 1] = key .. ":" .. keys[key] end
  pcall(function() vim.wo[win][0].fillchars = table.concat(parts, ",") end)
end

local function slot_wins(tree)
  local out, taken = {}, {}
  tree.left = tree.left or {}
  for _, slot in ipairs(tree.slots) do
    if not in_tab(tree, slot.win) or is_float(slot.win) then
      if valid(slot.win) then
        vim.wo[slot.win][0].winfixheight = false
        vim.wo[slot.win][0].winfixwidth = false
      end
    elseif api.nvim_win_get_buf(slot.win) == slot.buf then
      out[#out + 1] = slot
      taken[slot.buf] = true
    else
      tree.left[slot.win] = true
      vim.wo[slot.win][0].winfixheight = false
      vim.wo[slot.win][0].winfixwidth = false
    end
  end
  local members = {}
  for _, item in ipairs(children(tree)) do members[item.buf] = true end
  for win in pairs(tree.left) do
    if not in_tab(tree, win) then
      tree.left[win] = nil
    else
      local buf = api.nvim_win_get_buf(win)
      if members[buf] and not taken[buf] then
        out[#out + 1] = { win = win, buf = buf }
        taken[buf] = true
        tree.left[win] = nil
        if tree.layout == "stacked" then vim.wo[win][0].winfixheight = true end
      end
    end
  end
  tree.slots = out
  return out
end


local function misplaced(tree)
  local slots, count = {}, 0
  for _, slot in ipairs(tree.slots) do
    if valid(slot.win) then slots[slot.win], count = true, count + 1 end
  end
  local function leaf(node, win) return node[1] == "leaf" and node[2] == win end
  local function panes(list, first, last)
    if last - first + 1 ~= count then return false end
    for i = first, last do
      if list[i][1] ~= "leaf" or not slots[list[i][2]] then return false end
    end
    return true
  end
  local layout = vim.fn.winlayout(api.nvim_tabpage_get_number(tree.tab))
  local timeline = timeline_open(tree) and tree.timeline_win
  local body
  if count == 0 then
    body = layout
    if timeline then
      if layout[1] ~= "col" or #layout[2] ~= 2 or not leaf(layout[2][2], timeline) then return true end
      body = layout[2][1]
    end
    return not leaf(body, tree.root_win)
  end
  if tree.layout == "stacked" then
    if layout[1] ~= "col" then return true end
    local list = layout[2]
    local last = #list
    if timeline then
      if not leaf(list[last], timeline) then return true end
      last = last - 1
    end
    return not leaf(list[1], tree.root_win) or not panes(list, 2, last)
  end
  body = layout
  if timeline then
    if layout[1] ~= "col" or #layout[2] ~= 2 or not leaf(layout[2][2], timeline) then return true end
    body = layout[2][1]
  end
  if body[1] ~= "row" or #body[2] ~= 2 or not leaf(body[2][1], tree.root_win) then return true end
  local column = body[2][2]
  if count == 1 then return not panes({ column }, 1, 1) end
  return column[1] ~= "col" or not panes(column[2], 1, #column[2])
end

local function in_place(tree, win)
  local layout = vim.fn.winlayout(api.nvim_tabpage_get_number(tree.tab))
  local function index(list, target)
    for i, node in ipairs(list) do
      if node[1] == "leaf" and node[2] == target then return i end
    end
  end
  if tree.layout == "stacked" then
    if layout[1] ~= "col" then return false end
    local at, root = index(layout[2], win), index(layout[2], tree.root_win)
    local timeline = timeline_open(tree) and index(layout[2], tree.timeline_win)
    return at ~= nil and root ~= nil and at > root and (not timeline or at < timeline)
  end
  local body = layout
  if layout[1] == "col" then
    for _, node in ipairs(layout[2]) do
      if node[1] == "row" and node[2][1][1] == "leaf" and node[2][1][2] == tree.root_win then body = node end
    end
  end
  if body[1] ~= "row" or #body[2] ~= 2 or body[2][1][1] ~= "leaf" or body[2][1][2] ~= tree.root_win then return false end
  local column = body[2][2]
  if column[1] == "leaf" then return column[2] == win end
  return column[1] == "col" and index(column[2], win) ~= nil
end

local function foreign(tree)
  local known = { [tree.root_win] = true }
  if timeline_open(tree) then known[tree.timeline_win] = true end
  if valid(tree.root_win) and api.nvim_win_get_buf(tree.root_win) ~= tree.root then known[tree.root_win] = nil end
  for _, slot in ipairs(tree.slots) do known[slot.win] = true end
  local out = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do
    if not known[win] and not is_float(win) then out[#out + 1] = win end
  end
  return out
end

local function current(tree)
  local win = api.nvim_tabpage_get_win(tree.tab)
  if is_float(win) then return tree.here end
  return win
end

local function cap(tree)
  local spare = rows() - timeline_cost(tree)
  local pane = pane_rows(tree) + 1
  if tree.layout == "split" then
    if spare < root_min(tree) or not fits_split(tree) then return 0, true end
    return math.min(M.MAX, math.floor(spare / pane)), false
  end
  if spare < root_min(tree) + pane then return 0, true end
  return math.min(M.MAX, math.floor((spare - root_min(tree)) / pane)), false
end

local function shown_elsewhere(tree, buf)
  for _, win in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do
    if not is_float(win) and api.nvim_win_get_buf(win) == buf then return true end
  end
  return false
end

local function wanted(tree)
  local need, run, done = {}, {}, {}
  for _, item in ipairs(children(tree)) do
    local buf = item.buf
    if session.needs_you(buf) then
      need[#need + 1] = buf
      tree.closed[buf] = nil
    elseif not tree.closed[buf] then
      if session.running(buf) then run[#run + 1] = buf else done[#done + 1] = buf end
    end
  end
  table.sort(run, function(a, b)
    local x, y = started[a] or 0, started[b] or 0
    if x ~= y then return x > y end
    return a > b
  end)
  return need, run, done
end

local function slot_of(tree, buf)
  for _, slot in ipairs(tree.slots) do
    if slot.buf == buf then return slot end
  end
end

local function show(win, buf, keep)
  local before = api.nvim_win_get_buf(win)
  local focus = vim.b[buf].straps_last_focus
  local ignored = vim.o.eventignore
  vim.o.eventignore = ignored == "" and "BufLeave" or ignored .. ",BufLeave"
  local ok, err = pcall(api.nvim_win_call, win, function()
    quietly(function() require("straps.ui").show_session(buf, "none", { keep_unmodified = true }) end)
  end)
  vim.o.eventignore = ignored
  vim.b[buf].straps_last_focus = focus
  if not ok then error(err, 0) end
  own_list(win, buf, keep, before)
  fill(win)
  return api.nvim_win_get_buf(win) == buf
end

local function open_pane(tree, buf)
  local slots = slot_wins(tree)
  local config
  if tree.layout == "split" then
    local last = slots[#slots]
    config = last and { split = "below", win = last.win } or { split = "right", win = tree.root_win }
  else
    local last = slots[#slots]
    config = { split = "below", win = last and last.win or tree.root_win, height = pane_rows(tree) }
  end
  if slots[#slots] then pcall(api.nvim_win_set_height, slots[#slots].win, api.nvim_win_get_height(slots[#slots].win) + pane_rows(tree) + 1) end
  local before = {}
  for _, w in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do before[w] = true end
  local opened, win = pcall(api.nvim_open_win, buf, false, config)
  if not opened then
    for _, w in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do
      if not before[w] and not is_float(w) then
        if api.nvim_win_get_buf(w) == buf then
          table.insert(tree.slots, { win = w, buf = buf })
          pcall(show, w, buf)
          if tree.layout == "stacked" then vim.wo[w][0].winfixheight = true end
        else
          pcall(api.nvim_win_close, w, true)
        end
      end
    end
    error(win, 0)
  end
  table.insert(tree.slots, { win = win, buf = buf })
  if tree.layout == "stacked" then vim.wo[win][0].winfixheight = true end
  show(win, buf)
end

local function close_slot(slot)
  if valid(slot.win) then pcall(api.nvim_win_close, slot.win, false) end
end

local function notify_fallback(tree, on)
  if on and not tree.fallback then
    say(#tree.slots > 0 and "straps: the tree tab needs more room; it closed the other panes"
      or "straps: the tree tab needs more room to show subagent panes", vim.log.levels.INFO)
  end
  tree.fallback = on
end

local function set_heights(tree)
  local slots = slot_wins(tree)
  if timeline_open(tree) then api.nvim_win_set_height(tree.timeline_win, timeline_height(tree)) end
  if #slots == 0 then return end
  if tree.layout == "split" then
    if fits_split(tree) then
      api.nvim_win_set_width(tree.root_win, root_width(tree))
      vim.wo[tree.root_win][0].winfixwidth = true
    else
      local off = textoff(tree.root_win)
      local narrow = math.min(M.ROOT_MIN + off, vim.o.columns - math.max(vim.o.winwidth, 20) - 1)
      api.nvim_win_set_width(tree.root_win, math.max(math.floor(vim.o.columns / 2), narrow))
    end
    local total = api.nvim_win_get_height(tree.root_win) + 1
    local share = math.floor(total / #slots)
    local extra = total - share * #slots
    local screen = vim.list_extend({}, slots)
    table.sort(screen, function(a, b) return api.nvim_win_get_position(a.win)[1] < api.nvim_win_get_position(b.win)[1] end)
    for i, slot in ipairs(screen) do
      local h = share - 1 + (i > #slots - extra and 1 or 0)
      api.nvim_win_set_height(slot.win, math.max(1, h))
    end
  else
    local used = 0
    for _, slot in ipairs(slots) do
      api.nvim_win_set_height(slot.win, pane_rows(tree))
      used = used + api.nvim_win_get_height(slot.win) + 1
    end
    local status = (vim.o.laststatus ~= 0 or timeline_open(tree)) and 1 or 0
    api.nvim_win_set_height(tree.root_win, math.max(1, rows() - timeline_cost(tree) - used - status))
  end
end

local forget

local function left_tab(tree)
  return not api.nvim_tabpage_is_valid(tree.tab) or not valid(tree.root_win) or api.nvim_win_get_tabpage(tree.root_win) ~= tree.tab
end

local function pane_of(tree, buf)
  local win = buf == tree.root and tree.root_win or (slot_of(tree, buf) or {}).win
  return win and valid(win) and api.nvim_win_get_buf(win) == buf and win or nil
end

local function header_at(win, buf)
  local top, bottom, found = vim.fn.line("w0", win), vim.fn.line("w$", win), nil
  for _, block in ipairs(require("straps.state").list_blocks(buf)) do
    if block.kind == "assistant" and block.marker_lnum >= top and block.marker_lnum <= bottom then
      local at = vim.fn.screenpos(win, block.marker_lnum, 1)
      if at.row > 0 then found = { row = at.row, col = at.col + math.min(20, math.floor(session.text_width(win) / 3)) } end
    end
  end
  return found
end

local function pane_for(buf)
  local tree = trees[api.nvim_get_current_tabpage()]
  if not tree or session.root_of(buf) ~= tree.root then return end
  M.pass(tree)
  return trees[tree.tab] == tree and pane_of(tree, buf) or nil
end

local function throw_ropes(tree)
  local throws = tree.throws or {}
  tree.throws = nil
  local config = require("straps_eyecandy.config")
  local function quiet()
    if not config.values.rope or not config.values.animate then return false end
    for _, item in ipairs(lanes(tree)) do if session.needs_you(item.buf) then return false end end
    return trees[tree.tab] == tree and tree.tab == api.nvim_get_current_tabpage()
  end
  if #throws == 0 or not quiet() then return end
  for _, throw in ipairs(throws) do
    local parent = api.nvim_buf_is_valid(throw.buf) and session.parent(throw.buf)
    local from_win, to_win = parent and pane_of(tree, parent), pane_of(tree, throw.buf)
    local from = from_win and to_win and vim.uv.now() - throw.at < M.THROW_MS and header_at(from_win, parent)
    if from then
      local info = vim.fn.getwininfo(to_win)[1]
      local to = { row = info.winrow + info.winbar, col = info.wincol + info.textoff }
      local from_at, to_at = api.nvim_win_get_position(from_win), api.nvim_win_get_position(to_win)
      local function allowed()
        return quiet() and pane_of(tree, parent) == from_win and pane_of(tree, throw.buf) == to_win
          and vim.deep_equal(from_at, api.nvim_win_get_position(from_win)) and vim.deep_equal(to_at, api.nvim_win_get_position(to_win))
      end
      tree.ropes = tree.ropes or {}
      if tree.ropes[throw.buf] then overlay.close(tree.ropes[throw.buf]) end
      tree.ropes[throw.buf] = rope.throw(from, to, require("straps_eyecandy.highlights").lane(session.lane(throw.buf)), throw.hauling, allowed)
    end
  end
end

function M.pass(tree)
  if tree.mutating then return end
  if left_tab(tree) then
    if trees[tree.tab] == tree then forget(tree.tab) end
    return
  end
  if vim.fn.getcmdwintype() ~= "" then
    tree.pending = true
    return
  end
  tree.pending = nil
  tree.background = tree.tab ~= api.nvim_get_current_tabpage() or nil
  local focused = tree.background and api.nvim_tabpage_get_win(tree.tab)
  tree.mutating = true
  local ok, err = pcall(function()
    slot_wins(tree)
    local need, run, done = wanted(tree)
    tree.hidden = 0
    local here = current(tree)
    local keep = {}
    for _, buf in ipairs(need) do keep[buf] = 3 end
    for _, buf in ipairs(run) do keep[buf] = keep[buf] or 2 end
    for _, buf in ipairs(done) do keep[buf] = keep[buf] or 1 end
    local position, next_position = {}, 0
    for _, list in ipairs({ need, run, done }) do
      for _, buf in ipairs(list) do
        next_position = next_position + 1
        position[buf] = position[buf] or next_position
      end
    end
    local frozen = #foreign(tree) > 0 or misplaced(tree)
    local limit = 0
    if not frozen then
      local fallback
      limit, fallback = cap(tree)
      notify_fallback(tree, fallback and (#tree.slots > 0 or #need + #run + #done > 0))
      local order = {}
      for index, slot in ipairs(tree.slots) do order[#order + 1] = { slot = slot, index = index } end
      table.sort(order, function(x, y)
        local rx, ry = keep[x.slot.buf] or 0, keep[y.slot.buf] or 0
        if rx ~= ry then return rx < ry end
        local px, py = position[x.slot.buf] or math.huge, position[y.slot.buf] or math.huge
        if px ~= py then return px > py end
        return x.index > y.index
      end)
      local count = #tree.slots
      for _, item in ipairs(order) do
        local slot = item.slot
        if slot.win ~= here and (count > limit or not keep[slot.buf]) then
          close_slot(slot)
          count = count - 1
        end
      end
      slot_wins(tree)
    end
    for _, list in ipairs({ need, run }) do
      for _, buf in ipairs(list) do
        if not slot_of(tree, buf) and not shown_elsewhere(tree, buf) then
          if not frozen and #tree.slots < limit then
            open_pane(tree, buf)
          else
            local spare
            for _, slot in ipairs(tree.slots) do
              local rank = keep[slot.buf] or 0
              local usable = slot.win ~= here and not vim.wo[slot.win].winfixbuf
              if usable and rank < (keep[buf] or 0) and (not spare or rank < (keep[spare.buf] or 0)) then spare = slot end
            end
            if spare and show(spare.win, buf, true) then
              spare.buf = buf
              slot_wins(tree)
            else
              tree.hidden = tree.hidden + 1
            end
          end
        end
      end
    end
    if frozen then return end
    for _, buf in ipairs(done) do
      if #tree.slots < limit and not slot_of(tree, buf) and not shown_elsewhere(tree, buf) then open_pane(tree, buf) end
    end
    local before
    for _ = 1, 3 do
      set_heights(tree)
      local now = {}
      for _, win in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do now[#now + 1] = api.nvim_win_get_height(win) end
      now = table.concat(now, ",")
      if now == before then break end
      before = now
    end
  end)
  tree.mutating = false
  if focused and valid(focused) and api.nvim_tabpage_is_valid(tree.tab) then pcall(api.nvim_tabpage_set_win, tree.tab, focused) end
  if ok then ok, err = pcall(M.draw, tree) end
  if ok then tree.failed, tree.error = nil, nil end
  if ok then pcall(throw_ropes, tree) end
  if not ok and not tree.failed then
    tree.failed = true
    tree.error = tostring(err)
    say("straps: the tree tab layout failed; see :checkhealth straps_eyecandy", vim.log.levels.WARN)
  end
end

local function need_signature(tree, lane_list)
  local parts = {}
  for _, item in ipairs(lane_list or session.tree(tree.root)) do
    if item.buf ~= tree.root then
      parts[#parts + 1] = item.buf .. (session.needs_you(item.buf) and "n" or "") .. (session.running(item.buf) and "r" or "")
    end
  end
  return table.concat(parts, ",")
end

function M.draw(tree, lane_list)
  if not timeline_open(tree) then return end
  local width = session.text_width(tree.timeline_win)
  local top = vim.fn.line("w0", tree.timeline_win)
  local shown = { top, top + api.nvim_win_get_height(tree.timeline_win) - 1 }
  lane_list = lane_list or lanes(tree)
  tree.unseen = views.count(lane_list)
  tree.view = timeline.draw(tree.timeline_buf, lane_list, width, shown, tree.unseen.lanes)
  tree.drawn_version = timeline.version()
  scrub.hold(tree)
  local view = tree.view
  local column = view and view.from and (view.to - view.from) / math.max(1, view.bars) or M.SECOND_MS
  tree.next_draw = timeline.now() + math.max(M.TICK_MS, math.min(M.SECOND_MS, column))
  local bar = M.winbar(tree)
  if vim.wo[tree.timeline_win].winbar ~= bar then vim.wo[tree.timeline_win].winbar = bar end
end

function M.winbar(tree)
  local text = "%#StrapsEyecandyCinch1#━━⟦ timeline ⟧%#StrapsEyecandyMuted#"
  if (tree.hidden or 0) > 0 then text = text .. " +" .. tree.hidden .. " not shown" end
  local unseen = tree.unseen
  if unseen.total > 0 then text = text .. " +" .. unseen.total .. " to see" end
  if unseen.elsewhere > 0 then text = text .. " +" .. unseen.elsewhere .. " elsewhere" end
  return text
end

local function refresh(tree, lane_list)
  lane_list = lane_list or lanes(tree)
  local active = false
  for _, item in ipairs(lane_list) do
    timeline.sample(item.buf)
    active = active or session.running(item.buf)
  end
  if active and (tree.drawn_version ~= timeline.version() or timeline.now() >= (tree.next_draw or 0)) then
    pcall(M.draw, tree, lane_list)
  end
  return active
end

local function animate()
  local more = false
  for _, tree in pairs(trees) do
    if api.nvim_tabpage_is_valid(tree.tab) and tree.tab == api.nvim_get_current_tabpage() then
      more = refresh(tree) or more
    end
  end
  return more
end

function forget(tab)
  local tree = trees[tab]
  if not tree then return end
  trees[tab] = nil
  if api.nvim_tabpage_is_valid(tab) then vim.t[tab].straps_no_views = nil end
  if tree.timer then
    tree.timer:stop()
    tree.timer:close()
  end
  if tree.timeline_buf and api.nvim_buf_is_valid(tree.timeline_buf) then
    for _, shown in ipairs(vim.fn.win_findbuf(tree.timeline_buf)) do
      local others = 0
      for _, win in ipairs(api.nvim_tabpage_list_wins(api.nvim_win_get_tabpage(shown))) do
        if win ~= shown and not is_float(win) then others = others + 1 end
      end
      if others == 0 then pcall(api.nvim_win_set_buf, shown, api.nvim_create_buf(true, false)) end
    end
  end
  local wins = { tree.root_win, tree.timeline_win }
  for _, slot in ipairs(tree.slots) do wins[#wins + 1] = slot.win end
  for _, win in ipairs(wins) do
    if valid(win) then
      vim.wo[win][0].winfixwidth, vim.wo[win][0].winfixheight = false, false
    end
  end
  if tree.timeline_buf and api.nvim_buf_is_valid(tree.timeline_buf) then pcall(api.nvim_buf_delete, tree.timeline_buf, { force = true }) end
end

function M.jump(tree)
  if trees[tree.tab] ~= tree or not api.nvim_tabpage_is_valid(tree.tab) then return end
  local view = tree.view
  if not view then return end
  local cursor = api.nvim_win_get_cursor(0)
  local buf = view.rows[cursor[1]]
  if not buf then return end
  local col = scrub.offset(0) - view.label
  local span = view.from and col >= 1 and timeline.span_at(buf, view.from, view.to, view.bars, col)
  local win
  for _, w in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do
    if api.nvim_win_get_buf(w) == buf and not is_float(w) then win = w end
  end
  if not win then
    say("straps: that session has no pane; open it with :StrapsAgents", vim.log.levels.INFO)
    return
  end
  api.nvim_set_current_win(win)
  if not span then return end
  local row = timeline.mark_row(buf, span.mark)
  if not row then
    say("straps: this turn left no block to jump to", vim.log.levels.INFO)
    return
  end
  api.nvim_win_set_cursor(win, { row + 1, 0 })
end

function M.view(tree)
  if not views.active() then
    say("straps: v needs straps-layout, and no fn.place_view of your own", vim.log.levels.INFO)
    return
  end
  local row = api.nvim_win_get_cursor(0)[1]
  local buf = tree.view and tree.view.rows[row]
  if row > 1 and not buf then return end
  if not views.open_oldest(buf) then say("straps: no unseen view here", vim.log.levels.INFO) end
end

local function make_timeline(tree)
  if tree.timeline_buf and api.nvim_buf_is_valid(tree.timeline_buf) then pcall(api.nvim_buf_delete, tree.timeline_buf, { force = true }) end
  local buf = api.nvim_create_buf(false, true)
  pcall(api.nvim_buf_set_name, buf, ("straps://tree/%d/timeline"):format(tree.tab))
  vim.bo[buf].bufhidden, vim.bo[buf].modifiable = "wipe", false
  vim.bo[buf].undolevels = -1
  local opened, win = pcall(api.nvim_win_call, tree.root_win, function()
    return api.nvim_open_win(buf, false, { split = "below", win = -1, height = timeline_height(tree) })
  end)
  if not opened then
    pcall(api.nvim_buf_delete, buf, { force = true })
    error(win, 0)
  end
  own_list(win, nil)
  local wo = vim.wo[win][0]
  wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn, wo.wrap = false, false, "no", "0", false
  wo.cursorline, wo.list, wo.spell = true, false, false
  wo.statuscolumn, wo.colorcolumn, wo.cursorcolumn = "", "", false
  wo.scrollbind, wo.cursorbind, wo.foldenable = false, false, false
  fill(win)
  vim.wo[win][0].winfixheight = true
  for _, lhs in ipairs({ "<CR>", "<2-LeftMouse>" }) do
    vim.keymap.set("n", lhs, function() M.jump(tree) end, { buffer = buf, silent = true, nowait = true })
  end
  vim.keymap.set("n", "v", function() M.view(tree) end,
    { buffer = buf, silent = true, nowait = true, desc = "straps: show this agent's oldest unseen view" })
  tree.timeline_buf, tree.timeline_win = buf, win
  local function on(event, callback)
    api.nvim_create_autocmd(event, { buffer = buf, callback = function()
      if api.nvim_get_current_win() == tree.timeline_win then callback() end
    end })
  end
  on("WinEnter", function() scrub.enter(tree) end)
  on("WinLeave", function() scrub.leave(tree) end)
  on("BufWinLeave", function() scrub.leave(tree) end)
  on("CursorMoved", function()
    local wins = { tree.root_win }
    for _, slot in ipairs(tree.slots) do wins[#wins + 1] = slot.win end
    scrub.move(tree, wins)
  end)
  local typed, err = pcall(api.nvim_win_call, win, function() vim.bo[buf].filetype = "strapstimeline" end)
  if not typed then say("straps: " .. session.cause(err), vim.log.levels.WARN) end
end

function M.open(target)
  if vim.fn.getcmdwintype() ~= "" then
    say("straps: leave the command-line window first", vim.log.levels.INFO)
    return
  end
  local buf = target or api.nvim_get_current_buf()
  local here = trees[api.nvim_get_current_tabpage()]
  local root = session.root_of(buf) or (not target and here and here.root)
  if not root then
    say("straps: open a session first, then :StrapsTree", vim.log.levels.INFO)
    return
  end
  for tab, tree in pairs(trees) do
    if tree.root == root and api.nvim_tabpage_is_valid(tab) and (left_tab(tree) or not shown_elsewhere(tree, root)) then forget(tab)
    elseif tree.root == root and api.nvim_tabpage_is_valid(tab) then
      api.nvim_set_current_tabpage(tab)
      if not timeline_open(tree) then
        tree.mutating = true
        local made, err = pcall(make_timeline, tree)
        tree.mutating = false
        if not made and not timeline_open(tree) then
          say("straps: the tree tab has no room for the timeline", vim.log.levels.INFO)
        elseif not made then
          say("straps: " .. session.cause(err), vim.log.levels.WARN)
        end
      end
      M.pass(tree)
      return tree
    end
  end
  local newest = vim.fn.bufnr("$")
  local existing = {}
  for _, t in ipairs(api.nvim_list_tabpages()) do existing[t] = true end
  local made, failure = pcall(vim.cmd, "tabnew")
  local tab
  for _, t in ipairs(api.nvim_list_tabpages()) do if not existing[t] then tab = t end end
  local function discard()
    if tab and api.nvim_tabpage_is_valid(tab) and #api.nvim_list_tabpages() > 1 then
      pcall(vim.cmd, api.nvim_tabpage_get_number(tab) .. "tabclose")
    end
  end
  if not made then
    discard()
    say("straps: the tree tab could not open: " .. session.cause(failure), vim.log.levels.WARN)
    return
  end
  local win
  if not tab or tab ~= api.nvim_get_current_tabpage() then
    discard()
    say("straps: the tree tab could not open: an autocommand left the new tab", vim.log.levels.WARN)
    return
  end
  for _, w in ipairs(api.nvim_tabpage_list_wins(tab)) do
    local b = api.nvim_win_get_buf(w)
    local fresh = b > newest and api.nvim_buf_get_name(b) == "" and not vim.bo[b].modified and not is_float(w)
      and vim.bo[b].buftype == "" and vim.bo[b].bufhidden == ""
    if fresh and (not win or w == api.nvim_get_current_win()) then win = w end
  end
  if not win then
    if #api.nvim_list_tabpages() > 1 then pcall(vim.cmd, api.nvim_tabpage_get_number(tab) .. "tabclose") end
    say("straps: the tree tab could not open: an autocommand replaced the new tab's window", vim.log.levels.WARN)
    return
  end
  api.nvim_set_current_win(win)
  vim.bo[api.nvim_win_get_buf(win)].bufhidden = "wipe"
  local tree = { root = root, tab = tab, root_win = win, slots = {}, closed = {}, hidden = 0 }
  trees[tab] = tree
  vim.t[tab].straps_no_views = true
  tree.mutating = true
  local ok, err = pcall(function()
    require("straps.ui").show_session(root, "none", { keep_unmodified = true })
    fill(win)
    tree.layout = (fits_split(tree) and rows() - planned_cost(tree) >= 8) and "split" or "stacked"
    own_list(win, root)
    make_timeline(tree)
  end)
  tree.mutating = false
  if not ok then
    forget(tab)
    if api.nvim_tabpage_is_valid(tab) and #api.nvim_list_tabpages() > 1 then
      pcall(vim.cmd, api.nvim_tabpage_get_number(tab) .. "tabclose")
    end
    say("straps: the tree tab could not open: " .. session.cause(err), vim.log.levels.WARN)
    return
  end
  M.pass(tree)
  if trees[tab] ~= tree then return end
  tree.signature = need_signature(tree)
  tree.timer = vim.uv.new_timer()
  tree.timer:start(M.NEED_MS, M.NEED_MS, vim.schedule_wrap(function()
    if trees[tab] ~= tree then return end
    if left_tab(tree) then
      forget(tab)
      return
    end
    local lane_list = lanes(tree)
    local signature = need_signature(tree, lane_list)
    if signature ~= tree.signature or (tree.failed and vim.uv.now() >= (tree.retry_at or 0)) then
      tree.signature = signature
      M.pass(tree)
      if tree.pending then tree.signature = nil end
      if tree.failed then tree.retry_at = vim.uv.now() + M.RETRY_MS end
    elseif tab ~= api.nvim_get_current_tabpage() then
      for _, item in ipairs(lane_list) do timeline.sample(item.buf) end
    elseif not require("straps_eyecandy.config").values.animate or not ticker.running() then
      if refresh(tree, lane_list) and require("straps_eyecandy.config").values.animate then ticker.wake() end
    end
  end))
  if session.running(root) then ticker.wake() end
  return tree
end

local function tree_of_win(win)
  local ok, tab = pcall(api.nvim_win_get_tabpage, win)
  return ok and trees[tab] or nil
end

local function schedule_pass(tree)
  if tree.scheduled then return end
  tree.scheduled = true
  vim.schedule(function()
    tree.scheduled = false
    if trees[tree.tab] == tree then M.pass(tree) end
  end)
end

local function pass_all()
  for _, tree in pairs(trees) do schedule_pass(tree) end
end

local function closed(win)
  if not valid(win) then return end
  local tree = tree_of_win(win)
  if not tree then return end
  if overlay.is(win) then return end
  if is_float(win) then
    schedule_pass(tree)
    return
  end
  local tab = tree.tab
  if win == tree.root_win then
    vim.schedule(function() if trees[tab] == tree then forget(tab) end end)
    return
  end
  if win == tree.timeline_win then
    tree.timeline_win = nil
    schedule_pass(tree)
    return
  end
  if tree.mutating then return end
  local ok, placed = pcall(in_place, tree, win)
  for _, slot in ipairs(tree.slots) do
    if slot.win == win and api.nvim_win_get_buf(win) == slot.buf and (not ok or placed) then tree.closed[slot.buf] = true end
  end
  schedule_pass(tree)
end

local function wiped(buf)
  timeline.forget(buf)
  started[buf] = nil
  for tab, tree in pairs(trees) do
    if tree.root == buf then
      vim.schedule(function()
        if trees[tab] == tree then forget(tab) end
      end)
    end
  end
end

local function tree_key()
  local buf = api.nvim_get_current_buf()
  local entry = require("straps.agents").line(buf, api.nvim_win_get_cursor(0)[1])
  if entry and entry.kind == "saved" then
    say("straps: open the chat first", vim.log.levels.INFO)
    return
  end
  if not entry or not entry.bufnr then
    say("straps: put the cursor on an agent to open its tree tab", vim.log.levels.INFO)
    return
  end
  M.open(entry.bufnr)
end

local function map_agents(buf, on)
  if not api.nvim_buf_is_valid(buf) or api.nvim_buf_get_name(buf) ~= "straps://agents" then return end
  local current = api.nvim_buf_call(buf, function() return vim.fn.maparg("D", "n", false, true) end)
  local ours = current.desc == "straps: open the tree tab"
  if on then
    if current.buffer == 1 and not ours then return end
    vim.keymap.set("n", "D", tree_key, { buffer = buf, silent = true, nowait = true, desc = "straps: open the tree tab" })
  elseif ours and current.buffer == 1 then
    pcall(vim.keymap.del, "n", "D", { buffer = buf })
  end
end

function M.setup()
  local group = api.nvim_create_augroup("StrapsEyecandyTree", { clear = true })
  views.register(pane_for)
  api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, { group = group, callback = function(ev) map_agents(ev.buf, true) end })
  for _, buf in ipairs(api.nvim_list_bufs()) do map_agents(buf, true) end
  api.nvim_create_autocmd("WinNew", { group = group, callback = function()
    local win = api.nvim_get_current_win()
    local tree = tree_of_win(win)
    if tree and not tree.mutating and not is_float(win) then schedule_pass(tree) end
  end })
  api.nvim_create_autocmd("WinClosed", { group = group, callback = function(ev) closed(tonumber(ev.match)) end })
  api.nvim_create_autocmd("WinScrolled", { group = group, callback = function()
    local tree = trees[api.nvim_get_current_tabpage()]
    if tree and vim.v.event[tostring(tree.timeline_win)] then pcall(M.draw, tree) end
  end })
  api.nvim_create_autocmd("WinEnter", { group = group, callback = function()
    local win = api.nvim_get_current_win()
    local tree = tree_of_win(win)
    if not tree or tree.mutating or is_float(win) then return end
    tree.here = win
    if #slot_wins(tree) > select(1, cap(tree)) then schedule_pass(tree) end
  end })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) wiped(ev.buf) end })
  api.nvim_create_autocmd("TabEnter", { group = group, callback = function()
    local tree = trees[api.nvim_get_current_tabpage()]
    if tree and (tree.background or tree.pending or tree.failed) then schedule_pass(tree) end
  end })

  api.nvim_create_autocmd({ "VimResized", "TabNew", "TabClosed" }, { group = group, callback = pass_all })
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = { "showtabline", "laststatus", "cmdheight", "winminheight", "winheight", "winbar" }, callback = pass_all })
  api.nvim_create_autocmd("User", { group = group, pattern = { "StrapsRunStart", "StrapsRunEnd" }, callback = function(ev)
    local buf = ev.data and ev.data.bufnr
    if buf and ev.match == "StrapsRunEnd" then timeline.run_ended(buf, ev.data.reason) end
    if buf and ev.match == "StrapsRunStart" then started[buf] = vim.uv.hrtime() end
    for _, tree in pairs(trees) do
      if not buf or session.root_of(buf) == tree.root then
        if buf and ev.match == "StrapsRunStart" then tree.closed[buf] = nil end
        local values = require("straps_eyecandy.config").values
        if buf and buf ~= tree.root and values.rope and values.animate and tree.tab == api.nvim_get_current_tabpage() then
          tree.throws = vim.tbl_filter(function(throw) return throw.buf ~= buf end, tree.throws or {})
          table.insert(tree.throws, { buf = buf, hauling = ev.match == "StrapsRunEnd", at = vim.uv.now() })
        end
        schedule_pass(tree)
      end
    end
    if ev.match == "StrapsRunStart" then ticker.wake() end
  end })

  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsViewsChanged", callback = function()
    views.register(pane_for)
    for _, tree in pairs(trees) do pcall(M.draw, tree) end
  end })

  ticker.subscribe("tree", animate)
end

function M.renamed(buf)
  local tree = trees[api.nvim_get_current_tabpage()]
  if tree and session.root_of(buf) == tree.root then M.draw(tree) end
end

function M.teardown()
  pcall(api.nvim_del_augroup_by_name, "StrapsEyecandyTree")
  timeline.forget()
  ticker.subscribe("tree", nil)
  for tab in pairs(trees) do forget(tab) end
  for _, buf in ipairs(api.nvim_list_bufs()) do map_agents(buf, false) end
end

return M
