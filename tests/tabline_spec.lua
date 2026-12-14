local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c
local VALUE = "%!v:lua.require'straps_eyecandy.tabline'.render()"

local function start(opts, size)
  c = H.child(vim.tbl_extend("force", { home = false }, opts or {}), size or { 140, 30 })
  c.session()
end

local function tabline()
  return c.lua([[return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true, highlights = true })]])
end

local function count_after(line, buf)
  local label = c.lua([[return require("straps_eyecandy.timeline").fit(require("straps_eyecandy.session").name(...), 18):gsub("%s+$",
    "")]], buf)
  local at = line.str:find(label, 1, true)
  assert(at, "missing " .. label .. " in " .. line.str)
  return line.str:match("^ (%d+/%d+) ", at + #label)
end

local function group_at(line, text)
  local at = line.str:find(text, 1, true)
  assert(at, "missing " .. text .. " in " .. line.str)
  local group
  for _, hl in ipairs(line.highlights) do
    if hl.start <= at - 1 then group = hl.group end
  end
  return group
end

describe("tabline", function()
  after_each(function() c.stop() end)

  it("takes the tabline when it is empty and gives it back when turned off", function()
    start()
    assert.are.equal(VALUE, c.lua([[return vim.o.tabline]]))
    c.lua([[require("straps_eyecandy").setup({ home = false, tabline = false })]])
    assert.are.equal("", c.lua([[return vim.o.tabline]]))
  end)

  it("leaves a tabline you set alone", function()
    start()
    c.lua([[vim.o.tabline = "mine"]])
    c.lua([[require("straps_eyecandy").setup({ home = false })]])
    assert.are.equal("mine", c.lua([[return vim.o.tabline]]))
  end)

  it("shows each root session with its state glyph and running count", function()
    start()
    local line = tabline()
    assert.are.equal("0/1", count_after(line, c.lua([[return _G.s]])))
    assert.are.equal("StrapsEyecandyTabMuted", group_at(line, "∙"))
    c.lua([[_G.hold = true require("straps.state").append(_G.s, "user", nil, "go") require("straps.provenance").start(_G.s)]])
    c.settle(200)
    line = tabline()
    assert.are.equal("StrapsEyecandyTabWorkingFg", group_at(line, "◆"))
    assert.are.equal("1/1", count_after(line, c.lua([[return _G.s]])))
  end)

  it("marks a tree that needs you", function()
    start()
    c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") local kid = vim.api.nvim_get_current_buf() vim.b[kid].straps_parent = _G.s vim.cmd("tabclose")
      _G.hold = true
      require("straps.state").append(kid, "user", nil, "go")
      require("straps.provenance").start(kid)
      local attention = require("straps.attention")
      local original = attention.permission_wait
      attention.permission_wait = function(buf) return buf == kid or original(buf) end
    ]])
    assert.are.equal("StrapsEyecandyTabWait", group_at(tabline(), "◆"))
  end)

  it("marks how the root's last run ended", function()
    start()
    c.lua([[vim.b[_G.s].straps_run_reason = "error"]])
    assert.are.equal("StrapsEyecandyTabFail", group_at(tabline(), "⟧"))
    c.lua([[vim.b[_G.s].straps_run_reason = "ok"]])
    assert.are.equal("StrapsEyecandyTabEndOk", group_at(tabline(), "⟧"))
    c.lua([[vim.b[_G.s].straps_run_reason = "cancelled"]])
    assert.are.equal("StrapsEyecandyTabMuted", group_at(tabline(), "⟧"))
  end)

  it("shows a running glyph while a subagent runs after its root finished", function()
    start()
    c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") local kid = vim.api.nvim_get_current_buf() vim.b[kid].straps_parent = _G.s vim.cmd("tabclose")
      vim.b[_G.s].straps_run_reason = "ok"
      _G.hold = true require("straps.state").append(kid, "user", nil, "go") require("straps.provenance").start(kid)
    ]])
    c.settle(200)
    local line = tabline()
    assert.are.equal("StrapsEyecandyTabWorkingFg", group_at(line, "◆"))
    assert.are.equal("1/2", count_after(line, c.lua([[return _G.s]])))
  end)

  it("drops ownership when another tabline replaces it, and takes an empty tabline back", function()
    start()
    c.lua([[vim.cmd("noautocmd set tabline=mine")]])
    assert.is_false(c.lua([[return require("straps_eyecandy.tabline").owned()]]))
    c.lua([[vim.o.tabline = "%!MyTabline()"]])
    assert.is_false(c.lua([[return require("straps_eyecandy.tabline").owned()]]))
    c.lua([[vim.o.tabline = ""]])
    assert.is_true(c.lua([[return require("straps_eyecandy.tabline").owned()]]))
  end)

  it("labels the tree tab and switches to it on a click", function()
    start()
    c.lua([[vim.cmd("StrapsTree") vim.cmd("tabnext 1")]])
    c.settle(200)
    local line = tabline()
    assert.truthy(line.str:find("⟦ tree: ", 1, true), line.str)
    c.lua([[require("straps_eyecandy.tabline").click(_G.s)]])
    assert.are.equal(2, c.lua([[return vim.fn.tabpagenr()]]))
  end)
end)

describe("tabline updates and clicks", function()
  after_each(function() c.stop() end)

  it("redraws by itself when a running chat starts needing you", function()
    start()
    c.lua([[_G.hold = true require("straps.state").append(_G.s, "user", nil, "go") require("straps.provenance").start(_G.s)
      vim.cmd("tabnew")]])
    c.settle(300)
    c.lua([[
      local target = _G.s
      _G.renders = 0
      local tabline = require("straps_eyecandy.tabline")
      local render = tabline.render
      tabline.render = function() _G.renders = _G.renders + 1 return render() end
      require("straps.attention").permission_wait = function(buf) return buf == target end
    ]])
    c.settle(600)
    assert(c.lua([[return _G.renders]]) > 0, "the tabline never redrew")
  end)

  it("keeps its tabline after a render error", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew")
      local session = require("straps_eyecandy.session")
      local name = session.name
      session.name = function() error("boom") end
      vim.cmd("redraw")
      session.name = name
      vim.cmd("redraw")
      return { owned = require("straps_eyecandy.tabline").owned(), mode = vim.api.nvim_get_mode() }
    ]])
    assert.is_true(out.owned)
    assert.is_false(out.mode.blocking)
  end)

  it("cuts a notice by characters, not bytes", function()
    start()
    assert.are.equal("ab⟦", c.lua([[return require("straps_eyecandy.session").clip("ab⟦cd", 3)]]))
  end)

  it("redraws when a straps event fires", function()
    start()
    c.lua([[vim.cmd("tabnew")]])
    c.settle(300)
    local renders = c.lua([[
      _G.renders = 0
      local tabline = require("straps_eyecandy.tabline")
      local render = tabline.render
      tabline.render = function() _G.renders = _G.renders + 1 return render() end
      local out = {}
      for _, name in ipairs({ "StrapsStatusChanged", "StrapsRunStart", "StrapsRunEnd" }) do
        _G.renders = 0
        vim.api.nvim_exec_autocmds("User", { group = "StrapsEyecandyTabline", pattern = name })
        vim.cmd("redraw")
        out[#out + 1] = _G.renders
      end
      return out
    ]])
    for i, n in ipairs(renders) do assert(n > 0, "event " .. i .. " did not redraw the tabline") end
  end)

  it("does not render the tabline again when it reads a hidden chat's name again", function()
    start()
    local out = c.lua([[
      _G.renders = 0
      vim.cmd("tabnew") vim.cmd("Straps") local kid = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      local tabline = require("straps_eyecandy.tabline")
      local render = tabline.render
      tabline.render = function() _G.renders = _G.renders + 1 return render() end
      vim.cmd("tabnew") vim.cmd("redraw")
      _G.renders = 0
      for _ = 1, 10 do require("straps_eyecandy.session").name(kid) vim.cmd("redraw") end
      return { shown = #vim.fn.win_findbuf(kid), renders = _G.renders }
    ]])
    assert.are.equal(0, out.shown)
    assert(out.renders <= 1, out.renders .. " renders")
  end)

  it("shows a chat's new name as soon as its buffer is renamed", function()
    start()
    local out = c.lua([[
      local session = require("straps_eyecandy.session")
      local before = session.name(_G.s)
      vim.api.nvim_buf_set_name(_G.s, vim.api.nvim_buf_get_name(_G.s) .. "-x")
      return { before = before, after = session.name(_G.s) }
    ]])
    assert.are_not.equal(out.before, out.after, vim.inspect(out))
  end)

  it("redraws the tabline and the tree tab when :file renames a chat", function()
    start({}, { 120, 20 })
    c.lua([[vim.cmd("tabnew") vim.cmd("tabprevious") vim.cmd("redraw")]])
    c.settle(300)
    local out = c.lua([[
      _G.renamed = 0
      require("straps_eyecandy.tree").renamed = function() _G.renamed = _G.renamed + 1 end
      vim.api.nvim_buf_call(_G.s, function() vim.cmd("file renamedchat") end)
      vim.wait(100)
      return _G.renamed
    ]])
    c.settle(200)
    assert.are.equal(1, out)
    assert.truthy(c.screen()[1]:find("renamedchat", 1, true), c.screen()[1])
  end)

  it("asks for a redraw only when a chat's name changes", function()
    start()
    local out = c.lua([[
      local session = require("straps_eyecandy.session")
      session.CACHE_TTL = 0
      _G.renamed = 0
      require("straps_eyecandy.tree").renamed = function() _G.renamed = _G.renamed + 1 end
      session.name(_G.s)
      for _ = 1, 10 do session.name(_G.s) end
      vim.wait(50)
      local same = _G.renamed
      vim.b[_G.s].straps_task = "a new task"
      session.name(_G.s)
      vim.wait(50)
      return { same = same, changed = _G.renamed }
    ]])
    assert.are.same({ same = 0, changed = 1 }, out)
  end)

  it("switches to the tree tab when you click a chat with the mouse", function()
    start()
    c.lua([[vim.cmd("StrapsTree") vim.cmd("tabnext 1") vim.cmd("redrawtabline")]])
    c.settle(200)
    local row, col = c.find("0/1 ")
    c.mouse(row, col - 2)
    assert.are.equal(2, c.lua([[return vim.fn.tabpagenr()]]))
  end)

  it("shows a new title from :StrapsRename without another redraw when the chat is on screen", function()
    start({}, { 120, 20 })
    c.lua([[require("straps.state").append(_G.s, "user", nil, "go") require("straps.provenance").start(_G.s)]])
    c.settle(800)
    c.lua([[vim.cmd("tabnew") vim.cmd("tabprevious") vim.cmd("redraw")]])
    c.settle(300)
    c.lua([[require("straps.ui").rename_session(_G.s, "Brand new title")]])
    c.settle(300)
    assert.truthy(c.screen()[1]:find("Brand new title", 1, true), c.screen()[1])
  end)

  it("shows a new title from :StrapsRename when the chat is not on screen", function()
    start({}, { 120, 20 })
    c.lua([[vim.cmd("tabnew") vim.cmd("redraw")]])
    c.settle(300)
    c.lua([[require("straps.ui").rename_session(_G.s, "Hidden new title")]])
    c.settle(300)
    assert.truthy(c.screen()[1]:find("Hidden new title", 1, true), c.screen()[1])
  end)

  it("names a tab by the window you left when a float takes the focus", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, "alpha.txt")
      vim.cmd("vnew") vim.api.nvim_buf_set_name(0, "beta.txt")
      local scratch = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_open_win(scratch, true, { relative = "editor", row = 1, col = 1, width = 10, height = 2 })
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("beta.txt", 1, true), str)
    assert.is_nil(str:find("alpha.txt", 1, true), str)
  end)

  it("names a tab by the window you left when one float opens from another", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, "alpha.txt")
      vim.cmd("vnew") vim.api.nvim_buf_set_name(0, "beta.txt")
      for i = 1, 2 do
        local scratch = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_open_win(scratch, true, { relative = "editor", row = i, col = 1, width = 10, height = 2 })
      end
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("beta.txt", 1, true), str)
    assert.is_nil(str:find("alpha.txt", 1, true), str)
  end)

  it("names a tab by its file when a float has the focus", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, "underfloat.txt")
      local scratch = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_open_win(scratch, true, { relative = "editor", row = 1, col = 1, width = 10, height = 2 })
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("underfloat.txt", 1, true), str)
  end)

  it("labels a directory buffer and the quickfix list by name", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, "/tmp/somedir/")
      vim.cmd("tabnew") vim.cmd("copen")
      vim.cmd("tabnew") vim.fn.setloclist(0, { { filename = "x", lnum = 1, text = "x" } }) vim.cmd("lopen")
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find(" somedir/ ", 1, true), str)
    assert.truthy(str:find("[Quickfix List]", 1, true), str)
    assert.truthy(str:find("[Location List]", 1, true), str)
  end)

  it("shows control characters in a tab label the way Neovim draws them", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, "a\tb.txt")
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("a^Ib.txt", 1, true), str)
  end)

  it("gives the cells short tab labels leave unused to a long label", function()
    start({}, { 80, 20 })
    local str = c.lua([[
      for _, name in ipairs({ "a", "b", "a_very_long_file_name_that_says_what_it_holds_in_detail.txt" }) do
        vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, name)
      end
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    local label = str:match("(a_very%S*)")
    assert(label and vim.api.nvim_strwidth(label) >= 30, str)
  end)

  it("labels a terminal tab with its command", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.cmd("terminal echo hi /tmp/x")
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("echo hi /tmp/x", 1, true), str)
  end)

  it("opens a clicked chat outside the floating window you are in", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew")
      local float = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true,
        { relative = "editor", row = 2, col = 2, width = 30, height = 5 })
      require("straps_eyecandy.tabline").click(_G.s, 1, "l", "    ")
      local win = vim.api.nvim_get_current_win()
      return { float = win == float, relative = vim.api.nvim_win_get_config(win).relative, buf = vim.api.nvim_get_current_buf() == _G.s }
    ]])
    assert.are.same({ float = false, relative = "", buf = true }, out)
  end)

  it("keeps the tab labels when a chat summary raises an error", function()
    start()
    local str = c.lua([[
      vim.cmd("tabnew") vim.api.nvim_buf_set_name(0, "notes.txt")
      require("straps.dock").has_permission = function() error("boom") end
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("notes.txt", 1, true), str)
  end)

  it("keeps the tab labels and counts the chats that do not fit", function()
    start({}, { 100, 20 })
    c.lua([[
      for i = 1, 5 do vim.cmd("tabnew") vim.cmd("Straps") vim.b[vim.api.nvim_get_current_buf()].straps_task = "chat number " .. i
        vim.cmd("tabclose") end
      vim.cmd("tabnew")
      vim.cmd("1tabnext")
    ]])
    local line = c.lua([[return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true, maxwidth = 1000 })]])
    local label = c.lua([[return require("straps_eyecandy.session").name(_G.s)]])
    assert.are.equal(1, line.str:find(" " .. label, 1, true), line.str)
    local _, shown = line.str:gsub("chat number %d", "")
    local more = tonumber(line.str:match(" %+(%d+) "))
    assert(shown >= 1 and more, line.str)
    assert.are.equal(6, 1 + shown + more, line.str)
    local fitted = tabline().str
    assert.is_nil(fitted:find("<", 1, true), fitted)
    assert.truthy(fitted:find(" 0/6 $"), fitted)
  end)

  it("shortens the tab labels and keeps the current tab and the chat count when the tabs do not fit", function()
    start({}, { 100, 20 })
    local fitted = c.lua([[
      for i = 1, 12 do vim.cmd("tabnew some_long_file_name_number_" .. i .. ".txt") end
      for i = 1, 12 do vim.cmd("tabnew") vim.cmd("Straps") vim.cmd("tabclose") end
      vim.cmd("1tabnext")
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true, highlights = true })
    ]])
    assert.is_nil(fitted.str:find("<", 1, true), fitted.str)
    assert.are.equal("TabLineSel", fitted.highlights[1].group, vim.inspect(fitted.highlights[1]))
    assert.truthy(fitted.str:find("_1.txt", 1, true) and fitted.str:find("_2.txt", 1, true), fitted.str)
    assert.truthy(fitted.str:find(" %+%d+"), fitted.str)
    assert.truthy(fitted.str:find(" 0/13 $"), fitted.str)
  end)

  it("shortens a label with double-width characters to its cell budget", function()
    start()
    local width = c.lua([[
      local tabline = require("straps_eyecandy.tabline")
      return vim.api.nvim_strwidth(tabline.shorten("日本語のとても長いファイル名です番号3.txt", 12))
    ]])
    assert(width <= 12, "width " .. width)
    local widths = c.lua([[
      local tabline = require("straps_eyecandy.tabline")
      local out = {}
      for _, w in ipairs({ 11, 12, 13 }) do out[#out + 1] = vim.api.nvim_strwidth(tabline.shorten("abcdefghijklmnopqrstuvwxyz", w)) end
      return out
    ]])
    assert.are.same({ 11, 12, 13 }, widths)
  end)

  it("opens a clicked chat in a new tab when the current window keeps its buffer", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.cmd("enew") vim.wo.winfixbuf = true
      local ok = pcall(require("straps_eyecandy.tabline").click, _G.other, 1, "l", "    ")
      return { ok = ok, tabs = #vim.api.nvim_list_tabpages(), buf = vim.api.nvim_get_current_buf() == _G.other }
    ]])
    assert.are.same({ ok = true, tabs = 2, buf = true }, out)
  end)

  it("opens a clicked chat in a new tab when the current buffer is modified and unloads when hidden", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.o.hidden = true
      vim.cmd("enew") vim.bo.bufhidden = "wipe" vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
      local said
      vim.notify = function(text) said = text end
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      return { said = said, tabs = #vim.api.nvim_list_tabpages(), buf = vim.api.nvim_get_current_buf() == _G.other }
    ]])
    assert.are.same({ tabs = 2, buf = true }, out)
  end)

  it("opens a clicked chat in the current window from a modified chat with hidden off", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.o.hidden = false
      vim.cmd("enew") vim.bo.bufhidden = "hide" vim.api.nvim_buf_set_lines(0, 0, -1, false, { "draft" })
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      return { tabs = #vim.api.nvim_list_tabpages(), buf = vim.api.nvim_get_current_buf() == _G.other }
    ]])
    assert.are.same({ tabs = 1, buf = true }, out)
  end)

  it("opens a clicked chat in a new tab from a terminal whose buffer would be wiped", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.cmd("terminal") local term = vim.api.nvim_get_current_buf() vim.bo.bufhidden = "wipe"
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      return { tabs = #vim.api.nvim_list_tabpages(), term = vim.api.nvim_buf_is_valid(term) }
    ]])
    assert.are.same({ tabs = 2, term = true }, out)
  end)

  it("opens a clicked chat in a new tab from a terminal or scratch buffer with hidden off", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.o.hidden = false
      vim.cmd("enew") vim.cmd("terminal") local term = vim.api.nvim_get_current_buf()
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      local after_term = { tabs = #vim.api.nvim_list_tabpages(), term = vim.api.nvim_buf_is_valid(term) }
      vim.cmd("tabonly!") vim.cmd("enew!") vim.bo.buftype = "nofile" vim.api.nvim_buf_set_lines(0, 0, -1, false, { "notes" })
      local notes = vim.api.nvim_get_current_buf()
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      return { term = after_term, notes = vim.api.nvim_buf_get_lines(notes, 0, -1, false)[1], tabs = #vim.api.nvim_list_tabpages() }
    ]])
    assert.are.same({ term = { tabs = 2, term = true }, notes = "notes", tabs = 2 }, out)
  end)

  it("opens a clicked chat in a new tab from the quickfix window", function()
    start()
    local out = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.cmd("copen")
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      return { tabs = #vim.api.nvim_list_tabpages() }
    ]])
    assert.are.same({ tabs = 2 }, out)
  end)

  it("shows the cause when a click fails in an autocommand", function()
    start()
    local said = c.lua([[
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.cmd("enew")
      vim.api.nvim_create_autocmd("BufLeave", { buffer = 0, callback = function() error("lint plugin failed") end })
      local said
      vim.notify = function(text) said = text end
      require("straps_eyecandy.tabline").click(_G.other, 1, "l", "    ")
      return said
    ]])
    assert.truthy(said and said:find("straps: lint plugin failed", 1, true), tostring(said))
  end)

  it("keeps the tab labels when a chat name raises an error", function()
    start()
    local str = c.lua([[
      local session = require("straps_eyecandy.session")
      session.name = function() error("name boom") end
      return vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
    ]])
    assert.truthy(str:find("?", 1, true), str)
  end)

  it("ignores a right click on a chat", function()
    start()
    c.lua([[vim.cmd("StrapsTree") vim.cmd("tabnext 1") require("straps_eyecandy.tabline").click(_G.s, 1, "r", "    ")]])
    assert.are.equal(1, c.lua([[return vim.fn.tabpagenr()]]))
  end)

  it("keeps the current tab visible with forty tabs, wherever it is", function()
    start({}, { 100, 20 })
    local out = c.lua([[
      for i = 1, 39 do vim.cmd("tabnew tab_" .. i .. ".txt") end
      local out = {}
      for _, n in ipairs({ 1, 20, 40 }) do
        vim.cmd(n .. "tabnext")
        local line = vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true, highlights = true })
        local selected = false
        for _, hl in ipairs(line.highlights) do if hl.group == "TabLineSel" then selected = true end end
        out[#out + 1] = { n = n, str = line.str, truncated = line.str:sub(1, 1) == "<" and not line.str:match("^<%d"), selected =
          selected, total = line.str:find(" 0/1 $") ~= nil }
      end
      return out
    ]])
    for _, row in ipairs(out) do
      assert.is_false(row.truncated, row.n .. ": " .. row.str)
      assert.is_true(row.selected, row.n .. ": " .. row.str)
      assert.is_true(row.total, row.n .. ": " .. row.str)
    end
    local left, right = tonumber(out[2].str:match("^<(%d+) ")), tonumber(out[2].str:match(" (%d+)>"))
    local _, shown = out[2].str:gsub("tab_%d+%.txt", "")
    assert(left and right, out[2].str)
    assert.are.equal(40, left + shown + right + (out[2].str:find("[No Name]", 1, true) and 1 or 0), out[2].str)
  end)

  it("accounts for every chat at each screen width", function()
    start({}, { 140, 20 })
    local bad = c.lua([[
      for i = 1, 5 do vim.cmd("tabnew") vim.cmd("Straps") vim.b[vim.api.nvim_get_current_buf()].straps_task = "chat number " .. i
        vim.cmd("tabclose") end
      vim.cmd("tabnew")
      vim.cmd("1tabnext")
      local bad = {}
      for width = 30, 140 do
        vim.o.columns = width
        local str = vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true, maxwidth = 1000 }).str
        local fitted = vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true }).str
        local _, shown = str:gsub(" %d+/1 ", "")
        local more = tonumber(str:match(" %+(%d+)")) or 0
        if shown + more ~= 6 or fitted:find("<", 1, true) then bad[#bad + 1] = width .. ": " .. fitted end
      end
      return bad
    ]])
    assert.are.same({}, bad)
  end)

  it("shows a percent sign in a chat name as written", function()
    start()
    c.lua([[vim.b[_G.s].straps_task = "100%d done"]])
    assert.truthy(tabline().str:find("100%d done", 1, true), tabline().str)
  end)

  it("opens a clicked chat in a new tab when you are in a tree tab", function()
    start()
    c.lua([[
      vim.cmd("StrapsTree")
      local tree = require("straps_eyecandy.tree").get()
      vim.api.nvim_set_current_win(tree.timeline_win)
      vim.cmd("tabnew") vim.cmd("Straps") _G.other = vim.api.nvim_get_current_buf() vim.cmd("tabclose")
      vim.cmd("2tabnext")
      vim.api.nvim_set_current_win(tree.timeline_win)
      require("straps_eyecandy.tabline").click(_G.other)
    ]])
    c.settle(100)
    local out = c.lua([[
      local tree = require("straps_eyecandy.tree").all()
      local _, d = next(tree)
      return { tabs = #vim.api.nvim_list_tabpages(), timeline = vim.api.nvim_win_is_valid(d.timeline_win) and
        vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(d.timeline_win)) }
    ]])
    assert.are.equal(3, out.tabs)
    assert.truthy(out.timeline:find("timeline", 1, true))
    assert.is_true(c.lua([[return vim.api.nvim_win_get_buf(0) == _G.other and require("straps_eyecandy.tree").get() == nil]]))
  end)
end)
