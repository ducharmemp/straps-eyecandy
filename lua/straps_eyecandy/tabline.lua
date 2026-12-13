local session = require("straps_eyecandy.session")
local M = { LABEL_MIN = 12 }
local api = vim.api
local VALUE = "%!v:lua.require'straps_eyecandy.tabline'.render()"
local owned = false
local updating = false

local function escape(text)
  return (text:gsub("%%", "%%%%"))
end

local function tab_label(tab)
  local deck = require("straps_eyecandy.deck").get(tab)
  local function name(buf)
    local ok, text = pcall(session.name, buf)
    return ok and text or "?"
  end
  if deck and api.nvim_buf_is_valid(deck.root) then return "⟦ deck: " .. name(deck.root) .. " ⟧" end
  local win = api.nvim_tabpage_get_win(tab)
  if api.nvim_win_get_config(win).relative ~= "" then
    local number = api.nvim_tabpage_get_number(tab)
    local function usable(w)
      return type(w) == "number" and api.nvim_win_is_valid(w) and api.nvim_win_get_tabpage(w) == tab and api.nvim_win_get_config(w).relative == ""
    end
    local previous = vim.fn.win_getid(vim.fn.tabpagewinnr(number, "#"), number)
    local last = vim.t[tab].straps_eyecandy_window
    if usable(last) then
      win = last
    elseif usable(previous) then
      win = previous
    else
      for _, other in ipairs(api.nvim_tabpage_list_wins(tab)) do
        if api.nvim_win_get_config(other).relative == "" then win = other end
      end
    end
  end
  local buf = api.nvim_win_get_buf(win)
  if session.is(buf) then return name(buf) end
  if vim.bo[buf].buftype == "quickfix" then
    return vim.fn.getwininfo(win)[1].loclist == 1 and "[Location List]" or "[Quickfix List]"
  end
  local name = api.nvim_buf_get_name(buf)
  if name == "" then return "[No Name]" end
  if vim.bo[buf].buftype == "terminal" then
    local title = vim.b[buf].term_title
    if type(title) == "string" and title ~= "" and not title:find("^term://") then return title end
    return name:match("^term://.-//%d+:(.*)$") or name
  end
  local tail = vim.fn.fnamemodify(name, ":t")
  if tail ~= "" then return tail end
  local bare = name:gsub("/+$", "")
  tail = vim.fn.fnamemodify(bare, ":t")
  return (tail ~= "" and tail or bare) .. "/"
end

function M.shorten(label, width)
  if api.nvim_strwidth(label) <= width then return label end
  local chars = vim.fn.strchars(label)
  local room = width - 1
  local head, tail = "", ""
  local front, back = 0, chars - 1
  while front <= back do
    local take_front = api.nvim_strwidth(head) < api.nvim_strwidth(tail)
    local char = vim.fn.strcharpart(label, take_front and front or back, 1)
    if api.nvim_strwidth(head) + api.nvim_strwidth(tail) + api.nvim_strwidth(char) > room then break end
    if take_front then head, front = head .. char, front + 1 else tail, back = char .. tail, back - 1 end
  end
  return head .. "…" .. tail
end

function M.summaries()
  local out, of = {}, {}
  local parents = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if session.is(buf) then parents[buf] = session.parent(buf) or false end
  end
  for buf in pairs(parents) do
    local root, seen = buf, { [buf] = true }
    local up = parents[root]
    while up and not seen[up] do
      root = up
      seen[root] = true
      up = parents[root]
    end
    if not of[root] then
      of[root] = { buf = root, running = 0, total = 0, needs = false }
      out[#out + 1] = of[root]
    end
    local entry = of[root]
    entry.total = entry.total + 1
    if session.running(buf) then entry.running = entry.running + 1 end
    entry.needs = entry.needs or session.needs_you(buf)
  end
  table.sort(out, function(a, b) return a.buf < b.buf end)
  return out
end

local function glyph(entry)
  if entry.needs then return "◆", "StrapsEyecandyTabWait" end
  if entry.running > 0 then return "◆", "StrapsEyecandyTabWorkingFg" end
  local char, _, group = require("straps_eyecandy.agents").ended(entry.buf)
  return char, (group:gsub("^StrapsEyecandy", "StrapsEyecandyTab"))
end

local function render()
  local parts = {}
  local current = api.nvim_get_current_tabpage()
  local listed, summaries = pcall(M.summaries)
  if not listed then summaries = {} end
  local running_all, total_all = 0, 0
  for _, entry in ipairs(summaries) do
    running_all, total_all = running_all + entry.running, total_all + entry.total
  end
  local totals = #summaries > 0 and ("  %d/%d "):format(running_all, total_all) or ""
  local tabs = api.nvim_list_tabpages()
  local labels, used = {}, 0
  for index, tab in ipairs(tabs) do
    labels[index] = vim.fn.strtrans(tab_label(tab))
    used = used + api.nvim_strwidth(labels[index]) + 2
  end
  local budget = vim.o.columns - api.nvim_strwidth(totals) - (#summaries > 0 and api.nvim_strwidth(" +" .. #summaries) or 0)
  if used > budget then
    local order = {}
    for index in ipairs(labels) do order[index] = index end
    table.sort(order, function(a, b) return api.nvim_strwidth(labels[a]) < api.nvim_strwidth(labels[b]) end)
    local left, count, each = budget, #tabs, M.LABEL_MIN
    for _, index in ipairs(order) do
      local width = api.nvim_strwidth(labels[index]) + 2
      if width * count > left then
        each = math.max(M.LABEL_MIN, math.floor(left / count) - 2)
        break
      end
      left, count = left - width, count - 1
    end
    used = 0
    for index, label in ipairs(labels) do
      labels[index] = M.shorten(label, each)
      used = used + api.nvim_strwidth(labels[index]) + 2
    end
  end
  local first, last = 1, #tabs
  if used > budget then
    local here = 1
    for index, tab in ipairs(tabs) do if tab == current then here = index end end
    local function width(index) return api.nvim_strwidth(labels[index]) + 2 end
    local function marks(lo, hi)
      return (lo > 1 and #tostring(lo - 1) + 2 or 0) + (hi < #tabs and #tostring(#tabs - hi) + 2 or 0)
    end
    first, last = here, here
    local taken = width(here)
    local grew = true
    while grew do
      grew = false
      if last < #tabs and taken + width(last + 1) + marks(first, last + 1) <= budget then
        last, taken, grew = last + 1, taken + width(last + 1), true
      end
      if first > 1 and taken + width(first - 1) + marks(first - 1, last) <= budget then
        first, taken, grew = first - 1, taken + width(first - 1), true
      end
    end
    used = taken + marks(first, last)
  end
  if first > 1 then parts[#parts + 1] = ("%%#TabLineFill#<%d "):format(first - 1) end
  for index = first, last do
    local group = tabs[index] == current and "%#TabLineSel#" or "%#TabLine#"
    parts[#parts + 1] = ("%s%%%dT %s %%T"):format(group, index, escape(labels[index]))
  end
  if last < #tabs then parts[#parts + 1] = ("%%#TabLineFill# %d>"):format(#tabs - last) end
  parts[#parts + 1] = "%#TabLineFill#%="
  local room = vim.o.columns - used - api.nvim_strwidth(totals)
  if room < api.nvim_strwidth(" +" .. #summaries) then
    room = room + api.nvim_strwidth(totals)
    totals = ""
  end
  local shown = 0
  for index, entry in ipairs(summaries) do
    local root = entry.buf
    local char, hl = glyph(entry)
    local named, name = pcall(session.name, root)
    local label = require("straps_eyecandy.timeline").fit(named and name or "?", 18):gsub("%s+$", "")
    local text = ("%s %s %d/%d "):format(char, label, entry.running, entry.total)
    local more = #summaries - index
    local reserve = more > 0 and api.nvim_strwidth(" +" .. more) or 0
    if api.nvim_strwidth(text) + reserve > room then
      local count = " +" .. (#summaries - shown)
      if api.nvim_strwidth(count) <= room then parts[#parts + 1] = "%#TabLineFill#" .. count end
      break
    end
    room = room - api.nvim_strwidth(text)
    shown = shown + 1
    parts[#parts + 1] = ("%%%d@v:lua.require'straps_eyecandy.tabline'.click@%%#%s#%s %%#TabLine#%s %d/%d %%X")
      :format(root, hl, char, escape(label), entry.running, entry.total)
  end
  if #summaries > 0 then parts[#parts + 1] = "%#TabLineFill#" .. totals end
  return table.concat(parts)
end

function M.render()
  local ok, out = pcall(render)
  return ok and out or "%#TabLineFill#"
end

function M.click(root, _, button)
  if button and button ~= "l" then return end
  if not session.is(root) then return end
  local deck = require("straps_eyecandy.deck")
  for tab, d in pairs(deck.all()) do
    if d.root == root and api.nvim_tabpage_is_valid(tab) then
      api.nvim_set_current_tabpage(tab)
      return
    end
  end
  local here = deck.get()
  local hidden = vim.bo.bufhidden
  local alone = #vim.fn.win_findbuf(api.nvim_get_current_buf()) == 1
  local hides = hidden == "hide" or (hidden == "" and vim.o.hidden)
  local stuck = vim.wo.winfixbuf or api.nvim_win_get_config(0).relative ~= "" or vim.bo.buftype == "quickfix"
    or (alone and not hides)
  local ok, err = pcall(require("straps.ui").show_session, root, (here or stuck) and "tab split" or "none")
  if not ok then
    session.notify("straps: " .. session.cause(err), vim.log.levels.WARN)
  end
end

local function signature()
  local parts = {}
  for _, entry in ipairs(M.summaries()) do
    parts[#parts + 1] = entry.buf .. ":" .. entry.running .. (entry.needs and "n" or "")
  end
  return table.concat(parts, ",")
end

local last_signature
function M.shown()
  return vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #api.nvim_list_tabpages() > 1)
end

local function watch()
  if not M.owned() or not M.shown() then return false end
  local now = signature()
  if now ~= last_signature then
    last_signature = now
    vim.cmd.redrawtabline()
  end
  return #require("straps.loop").running_sessions() > 0
end

local function reconcile()
  if updating then return end
  updating = true
  local value = api.nvim_get_option_value("tabline", { scope = "global" })
  if owned and value ~= VALUE then owned = false end
  if value == "" then
    api.nvim_set_option_value("tabline", VALUE, { scope = "global" })
    owned = true
  end
  updating = false
end

function M.owned()
  return owned and api.nvim_get_option_value("tabline", { scope = "global" }) == VALUE
end

local function redraw()
  if M.owned() then vim.cmd.redrawtabline() end
end

function M.setup(on)
  local group = api.nvim_create_augroup("StrapsEyecandyTabline", { clear = true })
  if not on then
    require("straps_eyecandy.ticker").subscribe("tabline", nil)
    if owned and api.nvim_get_option_value("tabline", { scope = "global" }) == VALUE then
      updating = true
      api.nvim_set_option_value("tabline", "", { scope = "global" })
      updating = false
    end
    owned = false
    return
  end
  reconcile()
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = "tabline", callback = reconcile })
  api.nvim_create_autocmd("VimEnter", { group = group, callback = reconcile })
  local ticker = require("straps_eyecandy.ticker")
  api.nvim_create_autocmd("User", { group = group, pattern = "StrapsRunStart", callback = function() ticker.wake() end })
  api.nvim_create_autocmd("TabNew", { group = group, callback = function()
    if #require("straps.loop").running_sessions() > 0 then ticker.wake() end
  end })
  ticker.subscribe("tabline", watch)
  local events = { "StrapsStatusChanged", "StrapsRunStart", "StrapsRunEnd" }
  api.nvim_create_autocmd("User", { group = group, pattern = events, callback = redraw })
  api.nvim_create_autocmd({ "BufEnter", "TabEnter", "BufWipeout" }, { group = group, callback = function() vim.schedule(redraw) end })
  api.nvim_create_autocmd("WinEnter", { group = group, callback = function()
    local win = api.nvim_get_current_win()
    if api.nvim_win_get_config(win).relative == "" then vim.t.straps_eyecandy_window = win end
  end })
end

return M
