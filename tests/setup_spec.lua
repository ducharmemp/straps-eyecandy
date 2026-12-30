local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local config, highlights = require("straps_eyecandy.config"), require("straps_eyecandy.highlights")

it("setup works and health warns when Straps has no function that the compaction hole wraps", function()
  local c = H.child(false)
  c.lua([[require("straps.rollover_store").commit = nil
    require("straps.context_management").apply = nil
    require("straps").setup({ session_dir = vim.fn.tempname(), terminal_status = false })
    require("straps-render").setup()
    require("straps_eyecandy").setup({ home = false })
    vim.cmd("checkhealth straps_eyecandy")
    vim.wait(5000, function() return vim.bo.filetype == "checkhealth" end, 5)]])
  local text = c.lua([[return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), " ")]]):gsub("%s+", " ")
  c.stop()
  assert(text:find("no straps.rollover_store.commit or straps.context_management.apply", 1, true), text)
end)

describe("setup options", function()
  it("rejects unknown keys and wrong types", function()
    assert.has_error(function() config.apply({ colour = true }) end, "straps_eyecandy: unknown option colour")
    assert.has_error(function() config.apply({ home = "yes" }) end, "straps_eyecandy: home must be true or false")
    assert.has_error(function() config.apply("x") end, "straps_eyecandy: setup options must be a table")
  end)
  it("has everything on by default except the critter", function()
    for name, value in pairs(config.defaults) do assert.are.equal(name ~= "critter", value, name) end
  end)
  it("starts from the defaults on every call", function()
    config.apply({ home = false })
    assert.is_true(config.apply({}).home)
  end)
end)

describe("colors", function()
  local function hl(name, link) return vim.api.nvim_get_hl(0, { name = name, link = link }) end
  local function scheme(hue)
    vim.cmd("hi clear")
    vim.api.nvim_set_hl(0, "Function", { fg = hue })
    vim.api.nvim_set_hl(0, "Special", { fg = 0x5599ff })
    vim.api.nvim_set_hl(0, "String", { fg = hue })
    vim.cmd("doautocmd ColorScheme")
  end
  before_each(function()
    vim.o.termguicolors = true
    config.apply({})
    highlights.setup()
  end)

  it("runs the you strap from one hue to the other", function()
    scheme(0xff0000)
    assert.are.equal(0xff0000, hl("StrapsEyecandyYou1", false).fg)
    assert.are.equal(0x5599ff, hl("StrapsEyecandyYou8", false).fg)
    local middle = hl("StrapsEyecandyYou4", false).fg
    assert(middle ~= 0xff0000 and middle ~= 0x5599ff, "no blend")
  end)
  it("draws each tabline glyph readable on the tabline's background", function()
    scheme(0xff0000)
    vim.api.nvim_set_hl(0, "TabLine", { bg = hl("StrapsEyecandyWait", false).fg, fg = 0xffffff })
    vim.cmd("doautocmd ColorScheme")
    local fill = hl("TabLine", false).bg
    for _, name in ipairs({ "WorkingFg", "EndOk", "Fail", "Muted" }) do
      local tab = hl("StrapsEyecandyTab" .. name, false)
      assert.are.equal(fill, tab.bg, name)
      assert(highlights.contrast(tab.fg, tab.bg) >= 3, name)
    end
  end)
  it("keeps state colors readable on a light background", function()
    vim.cmd("hi clear")
    vim.api.nvim_set_hl(0, "Normal", { fg = 0x000000, bg = 0xffffff })
    vim.api.nvim_set_hl(0, "DiagnosticOk", { fg = 0xf0fff0 })
    vim.cmd("doautocmd ColorScheme")
    assert(highlights.contrast(hl("StrapsEyecandyEndOk", false).fg, 0xffffff) >= 3)
  end)
  it("keeps lane colors apart from the state colors", function()
    scheme(0xff0000)
    local states = {}
    for _, name in ipairs({ "Wait", "WorkingFg", "EndOk", "Fail" }) do states[hl("StrapsEyecandy" .. name, false).fg] = name end
    local seen = {}
    for i = 1, 9 do
      local fg = hl(highlights.lane(i), false).fg
      assert.is_nil(states[fg], highlights.lane(i))
      seen[fg] = true
    end
    assert(vim.tbl_count(seen) >= 3, vim.inspect(seen))
  end)
  it("finds a second lane color when every header starts on the running color and ends on one hue", function()
    vim.cmd("hi clear")
    for _, group in ipairs({ "Function", "Keyword", "Identifier" }) do vim.api.nvim_set_hl(0, group, { fg = 0xff4040 }) end
    for _, group in ipairs({ "Special", "Constant", "Type" }) do vim.api.nvim_set_hl(0, group, { fg = 0x4040ff }) end
    vim.cmd("doautocmd ColorScheme")
    local seen = {}
    for i = 1, 9 do seen[hl(highlights.lane(i), false).fg] = true end
    assert(vim.tbl_count(seen) >= 2, vim.inspect(seen))
    assert.are_not.equal(hl(highlights.lane(1), false).fg, hl(highlights.lane(2), false).fg)
  end)
  it("uses a lane color you link even when its source color repeats", function()
    vim.cmd("hi clear")
    for _, group in ipairs({ "Function", "Keyword", "Identifier" }) do vim.api.nvim_set_hl(0, group, { fg = 0xff4040 }) end
    for _, group in ipairs({ "Special", "Constant", "Type" }) do vim.api.nvim_set_hl(0, group, { fg = 0x4040ff }) end
    vim.api.nvim_set_hl(0, "StrapsEyecandyLane2", { fg = 0x22aa22 })
    vim.cmd("doautocmd ColorScheme")
    local used = {}
    for i = 1, 9 do used[highlights.lane(i)] = true end
    assert.is_true(used.StrapsEyecandyLane2, vim.inspect(used))
  end)
  it("keeps the tabline glyphs for needing you and running apart under habamax and pablo", function()
    for _, name in ipairs({ "pablo", "habamax" }) do
      vim.cmd("colorscheme " .. name)
      local wait, line = hl("StrapsEyecandyTabWait", false), hl("TabLine", false)
      assert(wait.bg and wait.bg ~= line.bg, name)
      assert.are.same(hl("StrapsEyecandyNeeds", false), wait)
    end
    assert.are_not.equal(hl("StrapsEyecandyTabWait", false).fg, hl("StrapsEyecandyTabWorkingFg", false).fg)
    assert.are_not.equal(hl("StrapsEyecandyTabEndOk", false).fg, hl("StrapsEyecandyTabFail", false).fg)
    vim.cmd("hi clear")
  end)
  it("draws the needing-you tab glyph bold on the tabline where the fill would blend into it", function()
    local seen = {}
    for _, case in ipairs({ { "desert", "dark" }, { "evening", "dark" }, { "zellner", "light" }, { "retrobox", "light" }, { "habamax", "dark" } }) do
      vim.o.background = case[2]
      vim.cmd("colorscheme " .. case[1])
      local fill, line = hl("StrapsEyecandyNeeds", false).bg, hl("TabLine", false).bg
      local wait, running = hl("StrapsEyecandyTabWait", false), hl("StrapsEyecandyTabWorkingFg", false)
      local low = highlights.contrast(fill, line) < 1.5
      seen[low] = true
      if low then
        assert.is_nil(hl("StrapsEyecandyTabWait", true).link, case[1])
        assert.are.equal(line, wait.bg, case[1])
        assert(highlights.contrast(wait.fg, line) >= 3, case[1])
        assert.is_true(wait.bold, case[1])
        assert.are_not.equal(running.fg, wait.fg, case[1])
      else
        assert.are.equal("StrapsEyecandyNeeds", hl("StrapsEyecandyTabWait", true).link, case[1])
      end
    end
    assert.are.same({ [true] = true, [false] = true }, seen)
    vim.o.background = "dark"
    vim.cmd("hi clear")
  end)
  it("compares the fill with a reversed tabline's foreground", function()
    vim.cmd("hi clear")
    vim.api.nvim_set_hl(0, "Normal", { fg = 0xdddddd, bg = 0x101010 })
    vim.api.nvim_set_hl(0, "DiagnosticWarn", { fg = 0xd7a000 })
    vim.api.nvim_set_hl(0, "TabLine", { fg = 0xd0a010, reverse = true })
    vim.cmd("doautocmd ColorScheme")
    local wait = hl("StrapsEyecandyTabWait", true)
    assert.is_nil(wait.link)
    assert.are.equal(0xd0a010, wait.bg)
    assert.is_true(wait.bold)
    vim.cmd("hi clear")
  end)
  it("recomputes the tabline glyphs after a later ColorScheme autocommand changes the tabline", function()
    local group = vim.api.nvim_create_augroup("UserLater", { clear = true })
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = function() vim.api.nvim_set_hl(0, "TabLine", { fg = 0xffffff }) end })
    vim.cmd("colorscheme habamax")
    vim.wait(50, function() return false end)
    assert.is_nil(hl("StrapsEyecandyTabWorkingFg", false).bg)
    vim.api.nvim_del_augroup_by_id(group)
    vim.cmd("hi clear")
  end)
  it("follows the colorscheme", function()
    scheme(0xff0000)
    scheme(0x00ff00)
    assert.are.equal(0x00ff00, hl("StrapsEyecandyYou1", false).fg)
  end)
  it("refreshes when the scheme does not clear groups", function()
    scheme(0xff0000)
    vim.api.nvim_set_hl(0, "Function", { fg = 0x00ff00 })
    vim.cmd("doautocmd ColorScheme")
    assert.are.equal(0x00ff00, hl("StrapsEyecandyYou1", false).fg)
  end)
  it("keeps the user's own link", function()
    scheme(0xff0000)
    vim.api.nvim_set_hl(0, "StrapsEyecandyYou1", { link = "Error" })
    highlights.apply()
    assert.are.equal("Error", hl("StrapsEyecandyYou1", true).link)
  end)
  it("filled labels are readable on every hue tried", function()
    for hue = 0, 0xffffff, 99991 do
      scheme(hue)
      local label = hl("StrapsEyecandyTyping", false)
      assert.are.equal(hue, label.bg)
      assert(highlights.contrast(label.fg, label.bg) >= 4.5, ("%06x"):format(hue))
    end
  end)
  it("uses plain links without termguicolors", function()
    vim.o.termguicolors = false
    scheme(0xff0000)
    assert.are.equal("Function", hl("StrapsEyecandyYou4", true).link)
    assert.is_true(hl("StrapsEyecandyTyping", false).cterm.reverse)
  end)
  it("gives each kind of tool its own group", function()
    local families = {
      read_file = "Read", edit_file = "Edit", delete_file = "Delete", bash = "Run", fetch_url = "Web", spawn = "Agent",
    }
    for tool, family in pairs(families) do
      assert.are.equal("StrapsEyecandyTool" .. family, highlights.tool(tool))
      assert(hl("StrapsEyecandyTool" .. family, true).link, family)
    end
    assert.is_nil(highlights.tool("ask_user"))
  end)
  it("defines every group the plugin draws with", function()
    local names = {
      "Button", "Text", "Key", "Muted", "MenuTalk", "MenuLook", "MenuChange", "MenuLearn", "Mark", "GaugeOk", "GaugeWarn", "GaugeFull",
    }
    for _, name in ipairs(names) do
      assert(next(hl("StrapsEyecandy" .. name, true)), name)
    end
  end)
  it("follows termguicolors", function()
    scheme(0xff0000)
    vim.o.termguicolors = false
    vim.cmd("doautocmd OptionSet termguicolors")
    assert.are.equal("Function", hl("StrapsEyecandyYou1", true).link)
  end)
  it("colors = false uses core's role colors and leaves tools alone", function()
    config.apply({ colors = false })
    scheme(0xff0000)
    assert.are.equal("StrapsRoleUser", hl("StrapsEyecandyYou4", true).link)
    assert.is_nil(highlights.tool("bash"))
    assert.are.equal("StatusLine", hl("StrapsEyecandyTyping", true).link)
  end)
  it("looks for another hue when the scheme repeats one or leaves one plain", function()
    scheme(0x5599ff)
    vim.api.nvim_set_hl(0, "Normal", { fg = 0xeeeeee })
    vim.api.nvim_set_hl(0, "Keyword", { fg = 0xeeeeee })
    vim.api.nvim_set_hl(0, "String", { fg = 0x00ff00 })
    vim.api.nvim_set_hl(0, "DiagnosticWarn", { fg = 0xffff00 })
    highlights.apply()
    assert.are.equal(0x5599ff, hl("StrapsEyecandyYou1", false).fg)
    assert.are.equal(0x00ff00, hl("StrapsEyecandyYou8", false).fg)
    assert.are.equal(0xffff00, hl("StrapsEyecandyCinch1", false).fg)
  end)
  it("keeps every header hue readable on the background", function()
    for bg, hue in pairs({ [0x000000] = 0x000033, [0xffffff] = 0xffffcc }) do
      scheme(hue)
      vim.api.nvim_set_hl(0, "Normal", { fg = 0xffffff - bg, bg = bg })
      highlights.apply()
      for step = 1, highlights.STEPS do
        assert(highlights.contrast(hl("StrapsEyecandyYou" .. step, false).fg, bg) >= 3, step)
      end
    end
  end)
  it("torn straps get their own bold hue, and the tug knot has one", function()
    vim.cmd("hi clear")
    vim.api.nvim_set_hl(0, "DiagnosticWarn", { fg = 0xffcc00 })
    vim.api.nvim_set_hl(0, "DiagnosticError", { fg = 0xffc0b9 })
    highlights.apply()
    local torn = hl("StrapsEyecandyHeat8", false)
    assert.is_true(torn.bold)
    assert(torn.fg ~= hl("StrapsEyecandyHeat1", false).fg and torn.fg ~= 0xffc0b9)
    for step = 1, 8 do assert(torn.fg ~= hl("StrapsEyecandyCinch" .. step, false).fg) end
    assert(next(hl("StrapsEyecandyMarkText", true)))
  end)
  it("colors = false keeps tool colors out of the braid", function()
    config.apply({ colors = false })
    assert.are.same({ "StrapsEyecandyCinch1" }, highlights.strands())
  end)
  it("gives subagents hues that differ", function()
    scheme(0xff0000)
    for _, group in ipairs({ "Function", "String", "Keyword" }) do vim.api.nvim_set_hl(0, group, { fg = 0x00ff00 }) end
    local seen = {}
    for _, group in ipairs(highlights.strands()) do
      local hue = hl(group, false).fg
      assert.is_nil(seen[hue])
      seen[hue] = true
    end
  end)
  it("a strap has the requested width and continues a wider one", function()
    local text, groups = "", {}
    for _, chunk in ipairs(highlights.strap("You", 20, "━")) do
      text = text .. chunk[1]
      groups[#groups + 1] = chunk[2]
    end
    assert.are.equal(20, vim.fn.strdisplaywidth(text))
    assert.are.equal("StrapsEyecandyYou1", groups[1])
    assert.are.equal("StrapsEyecandyYou8", groups[#groups])
    assert.are.equal("StrapsEyecandyYou5", highlights.strap("You", 2, "━", { total = 16, offset = 8 })[1][2])
  end)
end)
