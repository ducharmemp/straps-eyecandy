local session = require("straps_eyecandy.session")
local timeline = require("straps_eyecandy.timeline")
local ticker = require("straps_eyecandy.ticker")
local M = { MAX = 4, ROOT_MIN = 56, NEED_MS = 500, RETRY_MS = 5000, SECOND_MS = 1000, TICK_MS = require("straps_eyecandy.ticker").INTERVAL }
local api = vim.api
local decks = {}
local started = {}
local FILL = { vert = "┃", horiz = "━", horizup = "┻", horizdown = "┳", vertleft = "┫", vertright = "┣", verthoriz = "╋" }

function M.get(tab)
  return decks[tab or api.nvim_get_current_tabpage()]
end

function M.all()
  return decks
end

local function valid(win)
  return win and api.nvim_win_is_valid(win)
end

local function children(deck)
  local out = {}
  for _, item in ipairs(session.tree(deck.root)) do
    if item.buf ~= deck.root then out[#out + 1] = item end
  end
  return out
end

local function lanes(deck)
  return session.tree(deck.root)
end

local function timeline_height(deck)
  return math.max(vim.o.winminheight + 1, 4, math.min(8, #lanes(deck) + 2))
end

local function winbar_rows(deck)
  if require("straps").config.session_winbar ~= false or vim.go.winbar ~= "" then return 1 end
  local win = deck and deck.root_win
  return (win and api.nvim_win_is_valid(win) and vim.wo[win].winbar ~= "") and 1 or 0
end

local function root_min(deck)
  return math.max(8, vim.o.winminheight + winbar_rows(deck) + 1)
end

local function pane_rows(deck)
  return math.max(1, vim.o.winminheight) + winbar_rows(deck)
end

local function rows()
  local tabline = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #api.nvim_list_tabpages() > 1)) and 1 or 0
  return vim.o.lines - vim.o.cmdheight - tabline
end

local function planned_cost(deck)
  return timeline_height(deck) + 1 - (vim.o.laststatus == 0 and 1 or 0)
end

local function is_float(win)
  return api.nvim_win_get_config(win).relative ~= ""
end

local function in_tab(deck, win)
  return valid(win) and api.nvim_win_get_tabpage(win) == deck.tab
end
local function timeline_open(deck)
  return in_tab(deck, deck.timeline_win) and api.nvim_win_get_buf(deck.timeline_win) == deck.timeline_buf
end

local function timeline_cost(deck)
  if not timeline_open(deck) then return 0 end
  return planned_cost(deck)
end

local function textoff(win)
  local info = valid(win) and vim.fn.getwininfo(win)[1]
  return info and info.textoff or 0
end

local function fits_split(deck)
  return vim.o.columns >= 2 * (M.ROOT_MIN + textoff(deck.root_win)) + 1
end

local function root_width(deck)
  local off = textoff(deck.root_win)
  return math.min(math.max(M.ROOT_MIN + off, math.floor(vim.o.columns * 0.55)), vim.o.columns - M.ROOT_MIN - 1 - off)
end

local function own_list(win, buf, keep, before)
  local current = vim.fn.getloclist(win, { id = 0, title = 0 })
  local old = before and require("straps.findings").stored(before)
  local mine = current.id == 0 or current.id == vim.w[win].straps_deck_list or (old ~= nil and current.title == old.title)
  if not keep or mine then pcall(vim.fn.setloclist, win, {}, "f") end
  vim.w[win].straps_deck_list = nil
  local stored = buf and require("straps.findings").stored(buf)
  if stored then
    pcall(vim.fn.setloclist, win, {}, " ", { title = stored.title, items = stored.items })
    vim.w[win].straps_deck_list = vim.fn.getloclist(win, { id = 0 }).id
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

local function slot_wins(deck)
  local out, taken = {}, {}
  deck.left = deck.left or {}
  for _, slot in ipairs(deck.slots) do
    if not in_tab(deck, slot.win) or is_float(slot.win) then
      if valid(slot.win) then
        vim.wo[slot.win][0].winfixheight = false
        vim.wo[slot.win][0].winfixwidth = false
      end
    elseif api.nvim_win_get_buf(slot.win) == slot.buf then
      out[#out + 1] = slot
      taken[slot.buf] = true
    else
      deck.left[slot.win] = true
      vim.wo[slot.win][0].winfixheight = false
      vim.wo[slot.win][0].winfixwidth = false
    end
  end
  local tree = {}
  for _, item in ipairs(children(deck)) do tree[item.buf] = true end
  for win in pairs(deck.left) do
    if not in_tab(deck, win) then
      deck.left[win] = nil
    else
      local buf = api.nvim_win_get_buf(win)
      if tree[buf] and not taken[buf] then
        out[#out + 1] = { win = win, buf = buf }
        taken[buf] = true
        deck.left[win] = nil
        if deck.layout == "stacked" then vim.wo[win][0].winfixheight = true end
      end
    end
  end
  deck.slots = out
  return out
end


local function misplaced(deck)
  local slots, count = {}, 0
  for _, slot in ipairs(deck.slots) do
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
  local layout = vim.fn.winlayout(api.nvim_tabpage_get_number(deck.tab))
  local timeline = timeline_open(deck) and deck.timeline_win
  local body
  if count == 0 then
    body = layout
    if timeline then
      if layout[1] ~= "col" or #layout[2] ~= 2 or not leaf(layout[2][2], timeline) then return true end
      body = layout[2][1]
    end
    return not leaf(body, deck.root_win)
  end
  if deck.layout == "stacked" then
    if layout[1] ~= "col" then return true end
    local list = layout[2]
    local last = #list
    if timeline then
      if not leaf(list[last], timeline) then return true end
      last = last - 1
    end
    return not leaf(list[1], deck.root_win) or not panes(list, 2, last)
  end
  body = layout
  if timeline then
    if layout[1] ~= "col" or #layout[2] ~= 2 or not leaf(layout[2][2], timeline) then return true end
    body = layout[2][1]
  end
  if body[1] ~= "row" or #body[2] ~= 2 or not leaf(body[2][1], deck.root_win) then return true end
  local column = body[2][2]
  if count == 1 then return not panes({ column }, 1, 1) end
  return column[1] ~= "col" or not panes(column[2], 1, #column[2])
end

local function in_place(deck, win)
  local layout = vim.fn.winlayout(api.nvim_tabpage_get_number(deck.tab))
  local function index(list, target)
    for i, node in ipairs(list) do
      if node[1] == "leaf" and node[2] == target then return i end
    end
  end
  if deck.layout == "stacked" then
    if layout[1] ~= "col" then return false end
    local at, root = index(layout[2], win), index(layout[2], deck.root_win)
    local timeline = timeline_open(deck) and index(layout[2], deck.timeline_win)
    return at ~= nil and root ~= nil and at > root and (not timeline or at < timeline)
  end
  local body = layout
  if layout[1] == "col" then
    for _, node in ipairs(layout[2]) do
      if node[1] == "row" and node[2][1][1] == "leaf" and node[2][1][2] == deck.root_win then body = node end
    end
  end
  if body[1] ~= "row" or #body[2] ~= 2 or body[2][1][1] ~= "leaf" or body[2][1][2] ~= deck.root_win then return false end
  local column = body[2][2]
  if column[1] == "leaf" then return column[2] == win end
  return column[1] == "col" and index(column[2], win) ~= nil
end

local function foreign(deck)
  local known = { [deck.root_win] = true }
  if timeline_open(deck) then known[deck.timeline_win] = true end
  if valid(deck.root_win) and api.nvim_win_get_buf(deck.root_win) ~= deck.root then known[deck.root_win] = nil end
  for _, slot in ipairs(deck.slots) do known[slot.win] = true end
  local out = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(deck.tab)) do
    if not known[win] and not is_float(win) then out[#out + 1] = win end
  end
  return out
end

local function current(deck)
  local win = api.nvim_tabpage_get_win(deck.tab)
  if is_float(win) then return deck.here end
  return win
end

local function cap(deck)
  local spare = rows() - timeline_cost(deck)
  local pane = pane_rows(deck) + 1
  if deck.layout == "split" then
    if spare < root_min(deck) or not fits_split(deck) then return 0, true end
    return math.min(M.MAX, math.floor(spare / pane)), false
  end
  if spare < root_min(deck) + pane then return 0, true end
  return math.min(M.MAX, math.floor((spare - root_min(deck)) / pane)), false
end

local function shown_elsewhere(deck, buf)
  for _, win in ipairs(api.nvim_tabpage_list_wins(deck.tab)) do
    if not is_float(win) and api.nvim_win_get_buf(win) == buf then return true end
  end
  return false
end

local function wanted(deck)
  local need, run, done = {}, {}, {}
  for _, item in ipairs(children(deck)) do
    local buf = item.buf
    if session.needs_you(buf) then
      need[#need + 1] = buf
      deck.closed[buf] = nil
    elseif not deck.closed[buf] then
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

local function slot_of(deck, buf)
  for _, slot in ipairs(deck.slots) do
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

local function open_pane(deck, buf)
  local slots = slot_wins(deck)
  local config
  if deck.layout == "split" then
    local last = slots[#slots]
    config = last and { split = "below", win = last.win } or { split = "right", win = deck.root_win }
  else
    local last = slots[#slots]
    config = { split = "below", win = last and last.win or deck.root_win, height = pane_rows(deck) }
  end
  if slots[#slots] then pcall(api.nvim_win_set_height, slots[#slots].win, api.nvim_win_get_height(slots[#slots].win) + pane_rows(deck) + 1) end
  local before = {}
  for _, w in ipairs(api.nvim_tabpage_list_wins(deck.tab)) do before[w] = true end
  local opened, win = pcall(api.nvim_open_win, buf, false, config)
  if not opened then
    for _, w in ipairs(api.nvim_tabpage_list_wins(deck.tab)) do
      if not before[w] and not is_float(w) then
        if api.nvim_win_get_buf(w) == buf then
          table.insert(deck.slots, { win = w, buf = buf })
          pcall(show, w, buf)
          if deck.layout == "stacked" then vim.wo[w][0].winfixheight = true end
        else
          pcall(api.nvim_win_close, w, true)
        end
      end
    end
    error(win, 0)
  end
  table.insert(deck.slots, { win = win, buf = buf })
  if deck.layout == "stacked" then vim.wo[win][0].winfixheight = true end
  show(win, buf)
end

local function close_slot(slot)
  if valid(slot.win) then pcall(api.nvim_win_close, slot.win, false) end
end

local function notify_fallback(deck, on)
  if on and not deck.fallback then
    say(#deck.slots > 0 and "straps: the deck needs more room; it closed the other panes"
      or "straps: the deck needs more room to show subagent panes", vim.log.levels.INFO)
  end
  deck.fallback = on
end

local function set_heights(deck)
  local slots = slot_wins(deck)
  if timeline_open(deck) then api.nvim_win_set_height(deck.timeline_win, timeline_height(deck)) end
  if #slots == 0 then return end
  if deck.layout == "split" then
    if fits_split(deck) then
      api.nvim_win_set_width(deck.root_win, root_width(deck))
      vim.wo[deck.root_win][0].winfixwidth = true
    else
      local off = textoff(deck.root_win)
      local narrow = math.min(M.ROOT_MIN + off, vim.o.columns - math.max(vim.o.winwidth, 20) - 1)
      api.nvim_win_set_width(deck.root_win, math.max(math.floor(vim.o.columns / 2), narrow))
    end
    local total = api.nvim_win_get_height(deck.root_win) + 1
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
      api.nvim_win_set_height(slot.win, pane_rows(deck))
      used = used + api.nvim_win_get_height(slot.win) + 1
    end
    local status = (vim.o.laststatus ~= 0 or timeline_open(deck)) and 1 or 0
    api.nvim_win_set_height(deck.root_win, math.max(1, rows() - timeline_cost(deck) - used - status))
  end
end

local forget

local function left_tab(deck)
  return not api.nvim_tabpage_is_valid(deck.tab) or not valid(deck.root_win) or api.nvim_win_get_tabpage(deck.root_win) ~= deck.tab
end

function M.pass(deck)
  if deck.mutating then return end
  if left_tab(deck) then
    if decks[deck.tab] == deck then forget(deck.tab) end
    return
  end
  if vim.fn.getcmdwintype() ~= "" then
    deck.pending = true
    return
  end
  deck.pending = nil
  deck.background = deck.tab ~= api.nvim_get_current_tabpage() or nil
  local focused = deck.background and api.nvim_tabpage_get_win(deck.tab)
  deck.mutating = true
  local ok, err = pcall(function()
    slot_wins(deck)
    local need, run, done = wanted(deck)
    deck.hidden = 0
    local here = current(deck)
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
    local frozen = #foreign(deck) > 0 or misplaced(deck)
    local limit = 0
    if not frozen then
      local fallback
      limit, fallback = cap(deck)
      notify_fallback(deck, fallback and (#deck.slots > 0 or #need + #run + #done > 0))
      local order = {}
      for index, slot in ipairs(deck.slots) do order[#order + 1] = { slot = slot, index = index } end
      table.sort(order, function(x, y)
        local rx, ry = keep[x.slot.buf] or 0, keep[y.slot.buf] or 0
        if rx ~= ry then return rx < ry end
        local px, py = position[x.slot.buf] or math.huge, position[y.slot.buf] or math.huge
        if px ~= py then return px > py end
        return x.index > y.index
      end)
      local count = #deck.slots
      for _, item in ipairs(order) do
        local slot = item.slot
        if slot.win ~= here and (count > limit or not keep[slot.buf]) then
          close_slot(slot)
          count = count - 1
        end
      end
      slot_wins(deck)
    end
    for _, list in ipairs({ need, run }) do
      for _, buf in ipairs(list) do
        if not slot_of(deck, buf) and not shown_elsewhere(deck, buf) then
          if not frozen and #deck.slots < limit then
            open_pane(deck, buf)
          else
            local spare
            for _, slot in ipairs(deck.slots) do
              local rank = keep[slot.buf] or 0
              local usable = slot.win ~= here and not vim.wo[slot.win].winfixbuf
              if usable and rank < (keep[buf] or 0) and (not spare or rank < (keep[spare.buf] or 0)) then spare = slot end
            end
            if spare and show(spare.win, buf, true) then
              spare.buf = buf
              slot_wins(deck)
            else
              deck.hidden = deck.hidden + 1
            end
          end
        end
      end
    end
    if frozen then return end
    for _, buf in ipairs(done) do
      if #deck.slots < limit and not slot_of(deck, buf) and not shown_elsewhere(deck, buf) then open_pane(deck, buf) end
    end
    local before
    for _ = 1, 3 do
      set_heights(deck)
      local now = {}
      for _, win in ipairs(api.nvim_tabpage_list_wins(deck.tab)) do now[#now + 1] = api.nvim_win_get_height(win) end
      now = table.concat(now, ",")
      if now == before then break end
      before = now
    end
  end)
  deck.mutating = false
  if focused and valid(focused) and api.nvim_tabpage_is_valid(deck.tab) then pcall(api.nvim_tabpage_set_win, deck.tab, focused) end
  if ok then ok, err = pcall(M.draw, deck) end
  if ok then deck.failed, deck.error = nil, nil end
  if not ok and not deck.failed then
    deck.failed = true
    deck.error = tostring(err)
    say("straps: the deck layout failed; see :checkhealth straps_eyecandy", vim.log.levels.WARN)
  end
end

local function need_signature(deck, tree)
  local parts = {}
  for _, item in ipairs(tree or session.tree(deck.root)) do
    if item.buf ~= deck.root then
      parts[#parts + 1] = item.buf .. (session.needs_you(item.buf) and "n" or "") .. (session.running(item.buf) and "r" or "")
    end
  end
  return table.concat(parts, ",")
end

function M.draw(deck, tree)
  if not timeline_open(deck) then return end
  local width = session.text_width(deck.timeline_win)
  local top = vim.fn.line("w0", deck.timeline_win)
  local shown = { top, top + api.nvim_win_get_height(deck.timeline_win) - 1 }
  deck.view = timeline.draw(deck.timeline_buf, tree or lanes(deck), width, shown)
  deck.drawn_version = timeline.version()
  local view = deck.view
  local column = view and view.from and (view.to - view.from) / math.max(1, view.bars) or M.SECOND_MS
  deck.next_draw = timeline.now() + math.max(M.TICK_MS, math.min(M.SECOND_MS, column))
  local bar = M.winbar(deck)
  if vim.wo[deck.timeline_win].winbar ~= bar then vim.wo[deck.timeline_win].winbar = bar end
end

function M.winbar(deck)
  local text = "%#StrapsEyecandyCinch1#━━⟦ timeline ⟧%#StrapsEyecandyMuted#"
  if (deck.hidden or 0) > 0 then text = text .. " +" .. deck.hidden .. " not shown" end
  return text
end

local function refresh(deck, tree)
  tree = tree or lanes(deck)
  local active = false
  for _, item in ipairs(tree) do
    timeline.sample(item.buf)
    active = active or session.running(item.buf)
  end
  if active and (deck.drawn_version ~= timeline.version() or timeline.now() >= (deck.next_draw or 0)) then
    pcall(M.draw, deck, tree)
  end
  return active
end

local function animate()
  local more = false
  for _, deck in pairs(decks) do
    if api.nvim_tabpage_is_valid(deck.tab) and deck.tab == api.nvim_get_current_tabpage() then
      more = refresh(deck) or more
    end
  end
  return more
end

function forget(tab)
  local deck = decks[tab]
  if not deck then return end
  decks[tab] = nil
  if deck.timer then
    deck.timer:stop()
    deck.timer:close()
  end
  if deck.timeline_buf and api.nvim_buf_is_valid(deck.timeline_buf) then
    for _, shown in ipairs(vim.fn.win_findbuf(deck.timeline_buf)) do
      local others = 0
      for _, win in ipairs(api.nvim_tabpage_list_wins(api.nvim_win_get_tabpage(shown))) do
        if win ~= shown and not is_float(win) then others = others + 1 end
      end
      if others == 0 then pcall(api.nvim_win_set_buf, shown, api.nvim_create_buf(true, false)) end
    end
  end
  local wins = { deck.root_win, deck.timeline_win }
  for _, slot in ipairs(deck.slots) do wins[#wins + 1] = slot.win end
  for _, win in ipairs(wins) do
    if valid(win) then
      vim.wo[win][0].winfixwidth, vim.wo[win][0].winfixheight = false, false
    end
  end
  if deck.timeline_buf and api.nvim_buf_is_valid(deck.timeline_buf) then pcall(api.nvim_buf_delete, deck.timeline_buf, { force = true }) end
end

function M.jump(deck)
  if decks[deck.tab] ~= deck or not api.nvim_tabpage_is_valid(deck.tab) then return end
  local view = deck.view
  if not view then return end
  local cursor = api.nvim_win_get_cursor(0)
  local buf = view.rows[cursor[1]]
  if not buf then return end
  local col = vim.fn.strdisplaywidth(api.nvim_get_current_line():sub(1, cursor[2])) - view.label
  local span = view.from and col >= 1 and timeline.span_at(buf, view.from, view.to, view.bars, col)
  local win
  for _, w in ipairs(api.nvim_tabpage_list_wins(deck.tab)) do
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

local function make_timeline(deck)
  if deck.timeline_buf and api.nvim_buf_is_valid(deck.timeline_buf) then pcall(api.nvim_buf_delete, deck.timeline_buf, { force = true }) end
  local buf = api.nvim_create_buf(false, true)
  pcall(api.nvim_buf_set_name, buf, ("straps://deck/%d/timeline"):format(deck.tab))
  vim.bo[buf].bufhidden, vim.bo[buf].modifiable = "wipe", false
  vim.bo[buf].undolevels = -1
  local opened, win = pcall(api.nvim_win_call, deck.root_win, function()
    return api.nvim_open_win(buf, false, { split = "below", win = -1, height = timeline_height(deck) })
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
    vim.keymap.set("n", lhs, function() M.jump(deck) end, { buffer = buf, silent = true, nowait = true })
  end
  deck.timeline_buf, deck.timeline_win = buf, win
  local typed, err = pcall(api.nvim_win_call, win, function() vim.bo[buf].filetype = "strapsdeck" end)
  if not typed then say("straps: " .. session.cause(err), vim.log.levels.WARN) end
end

function M.open(target)
  if vim.fn.getcmdwintype() ~= "" then
    say("straps: leave the command-line window first", vim.log.levels.INFO)
    return
  end
  local buf = target or api.nvim_get_current_buf()
  local here = decks[api.nvim_get_current_tabpage()]
  local root = session.root_of(buf) or (not target and here and here.root)
  if not root then
    say("straps: open a session first, then :StrapsDeck", vim.log.levels.INFO)
    return
  end
  for tab, deck in pairs(decks) do
    if deck.root == root and api.nvim_tabpage_is_valid(tab) and (left_tab(deck) or not shown_elsewhere(deck, root)) then forget(tab)
    elseif deck.root == root and api.nvim_tabpage_is_valid(tab) then
      api.nvim_set_current_tabpage(tab)
      if not timeline_open(deck) then
        deck.mutating = true
        local made, err = pcall(make_timeline, deck)
        deck.mutating = false
        if not made and not timeline_open(deck) then
          say("straps: the deck has no room for the timeline", vim.log.levels.INFO)
        elseif not made then
          say("straps: " .. session.cause(err), vim.log.levels.WARN)
        end
      end
      M.pass(deck)
      return deck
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
    say("straps: the deck could not open: " .. session.cause(failure), vim.log.levels.WARN)
    return
  end
  local win
  if not tab or tab ~= api.nvim_get_current_tabpage() then
    discard()
    say("straps: the deck could not open: an autocommand left the new tab", vim.log.levels.WARN)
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
    say("straps: the deck could not open: an autocommand replaced the new tab's window", vim.log.levels.WARN)
    return
  end
  api.nvim_set_current_win(win)
  vim.bo[api.nvim_win_get_buf(win)].bufhidden = "wipe"
  local deck = { root = root, tab = tab, root_win = win, slots = {}, closed = {}, hidden = 0 }
  decks[tab] = deck
  deck.mutating = true
  local ok, err = pcall(function()
    require("straps.ui").show_session(root, "none", { keep_unmodified = true })
    fill(win)
    deck.layout = (fits_split(deck) and rows() - planned_cost(deck) >= 8) and "split" or "stacked"
    own_list(win, root)
    make_timeline(deck)
  end)
  deck.mutating = false
  if not ok then
    forget(tab)
    if api.nvim_tabpage_is_valid(tab) and #api.nvim_list_tabpages() > 1 then
      pcall(vim.cmd, api.nvim_tabpage_get_number(tab) .. "tabclose")
    end
    say("straps: the deck could not open: " .. session.cause(err), vim.log.levels.WARN)
    return
  end
  M.pass(deck)
  if decks[tab] ~= deck then return end
  deck.signature = need_signature(deck)
  deck.timer = vim.uv.new_timer()
  deck.timer:start(M.NEED_MS, M.NEED_MS, vim.schedule_wrap(function()
    if decks[tab] ~= deck then return end
    if left_tab(deck) then
      forget(tab)
      return
    end
    local tree = lanes(deck)
    local signature = need_signature(deck, tree)
    if signature ~= deck.signature or (deck.failed and vim.uv.now() >= (deck.retry_at or 0)) then
      deck.signature = signature
      M.pass(deck)
      if deck.pending then deck.signature = nil end
      if deck.failed then deck.retry_at = vim.uv.now() + M.RETRY_MS end
    elseif tab ~= api.nvim_get_current_tabpage() then
      for _, item in ipairs(tree) do timeline.sample(item.buf) end
    elseif not require("straps_eyecandy.config").values.animate or not ticker.running() then
      if refresh(deck, tree) and require("straps_eyecandy.config").values.animate then ticker.wake() end
    end
  end))
  if session.running(root) then ticker.wake() end
  return deck
end

local function deck_of_win(win)
  local ok, tab = pcall(api.nvim_win_get_tabpage, win)
  return ok and decks[tab] or nil
end

local function schedule_pass(deck)
  if deck.scheduled then return end
  deck.scheduled = true
  vim.schedule(function()
    deck.scheduled = false
    if decks[deck.tab] == deck then M.pass(deck) end
  end)
end

local function pass_all()
  for _, deck in pairs(decks) do schedule_pass(deck) end
end

local function closed(win)
  if not valid(win) then return end
  local deck = deck_of_win(win)
  if not deck then return end
  if is_float(win) then
    schedule_pass(deck)
    return
  end
  local tab = deck.tab
  if win == deck.root_win then
    vim.schedule(function() if decks[tab] == deck then forget(tab) end end)
    return
  end
  if win == deck.timeline_win then
    deck.timeline_win = nil
    schedule_pass(deck)
    return
  end
  if deck.mutating then return end
  local ok, placed = pcall(in_place, deck, win)
  for _, slot in ipairs(deck.slots) do
    if slot.win == win and api.nvim_win_get_buf(win) == slot.buf and (not ok or placed) then deck.closed[slot.buf] = true end
  end
  schedule_pass(deck)
end

local function wiped(buf)
  timeline.forget(buf)
  started[buf] = nil
  for tab, deck in pairs(decks) do
    if deck.root == buf then
      vim.schedule(function()
        if decks[tab] == deck then forget(tab) end
      end)
    end
  end
end

local function deck_key()
  local buf = api.nvim_get_current_buf()
  local entry = require("straps.agents").line(buf, api.nvim_win_get_cursor(0)[1])
  if entry and entry.kind == "saved" then
    say("straps: open the chat first", vim.log.levels.INFO)
    return
  end
  if not entry or not entry.bufnr then
    say("straps: put the cursor on an agent to open its deck", vim.log.levels.INFO)
    return
  end
  M.open(entry.bufnr)
end

local function map_agents(buf, on)
  if not api.nvim_buf_is_valid(buf) or api.nvim_buf_get_name(buf) ~= "straps://agents" then return end
  local current = api.nvim_buf_call(buf, function() return vim.fn.maparg("D", "n", false, true) end)
  local ours = current.desc == "straps: open the deck"
  if on then
    if current.buffer == 1 and not ours then return end
    vim.keymap.set("n", "D", deck_key, { buffer = buf, silent = true, nowait = true, desc = "straps: open the deck" })
  elseif ours and current.buffer == 1 then
    pcall(vim.keymap.del, "n", "D", { buffer = buf })
  end
end

function M.setup()
  local group = api.nvim_create_augroup("StrapsEyecandyDeck", { clear = true })
  api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, { group = group, callback = function(ev) map_agents(ev.buf, true) end })
  for _, buf in ipairs(api.nvim_list_bufs()) do map_agents(buf, true) end
  api.nvim_create_autocmd("WinNew", { group = group, callback = function()
    local win = api.nvim_get_current_win()
    local deck = deck_of_win(win)
    if deck and not deck.mutating and not is_float(win) then schedule_pass(deck) end
  end })
  api.nvim_create_autocmd("WinClosed", { group = group, callback = function(ev) closed(tonumber(ev.match)) end })
  api.nvim_create_autocmd("WinScrolled", { group = group, callback = function()
    local deck = decks[api.nvim_get_current_tabpage()]
    if deck and vim.v.event[tostring(deck.timeline_win)] then pcall(M.draw, deck) end
  end })
  api.nvim_create_autocmd("WinEnter", { group = group, callback = function()
    local win = api.nvim_get_current_win()
    local deck = deck_of_win(win)
    if not deck or deck.mutating or is_float(win) then return end
    deck.here = win
    if #slot_wins(deck) > select(1, cap(deck)) then schedule_pass(deck) end
  end })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) wiped(ev.buf) end })
  api.nvim_create_autocmd("TabEnter", { group = group, callback = function()
    local deck = decks[api.nvim_get_current_tabpage()]
    if deck and (deck.background or deck.pending or deck.failed) then schedule_pass(deck) end
  end })

  api.nvim_create_autocmd({ "VimResized", "TabNew", "TabClosed" }, { group = group, callback = pass_all })
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = { "showtabline", "laststatus", "cmdheight", "winminheight", "winheight", "winbar" }, callback = pass_all })
  api.nvim_create_autocmd("User", { group = group, pattern = { "StrapsRunStart", "StrapsRunEnd" }, callback = function(ev)
    local buf = ev.data and ev.data.bufnr
    if buf and ev.match == "StrapsRunEnd" then timeline.run_ended(buf, ev.data.reason) end
    if buf and ev.match == "StrapsRunStart" then started[buf] = vim.uv.hrtime() end
    for _, deck in pairs(decks) do
      if not buf or session.root_of(buf) == deck.root then
        if buf and ev.match == "StrapsRunStart" then deck.closed[buf] = nil end
        schedule_pass(deck)
      end
    end
    if ev.match == "StrapsRunStart" then ticker.wake() end
  end })

  ticker.subscribe("deck", animate)
end

function M.renamed(buf)
  local deck = decks[api.nvim_get_current_tabpage()]
  if deck and session.root_of(buf) == deck.root then M.draw(deck) end
end

function M.teardown()
  pcall(api.nvim_del_augroup_by_name, "StrapsEyecandyDeck")
  timeline.forget()
  ticker.subscribe("deck", nil)
  for tab in pairs(decks) do forget(tab) end
  for _, buf in ipairs(api.nvim_list_bufs()) do map_agents(buf, false) end
end

return M
