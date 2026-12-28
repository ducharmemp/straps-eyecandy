local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c
after_each(function() if c then c.stop() end end)

describe("home actions", function()
  local function open()
    c = H.child({})
    c.lua([[home = require("straps_eyecandy.home")
      runs = ""
      remove = home.register({ key = "u", text = "Check files", run = function() runs = runs .. "u" end })]])
    assert(c.see("Check files"))
  end

  it("leaves mouse mappings in an extension's destination buffer alone", function()
    open()
    c.lua([[home.register({ key = "w", text = "Open notes", run = function()
      vim.api.nvim_set_current_buf(vim.api.nvim_create_buf(false, true))
      vim.schedule(function() vim.keymap.set("n", "<LeftMouse>", "gg", { buffer = 0 }) end)
    end })]])
    c.click("Open notes")
    assert.are.equal("gg", c.lua([[vim.wait(600) return vim.fn.maparg("<LeftMouse>", "n")]]))
  end)
  it("rejects reserved keys, duplicates and keys outside the ASCII letters", function()
    open()
    for _, key in ipairs({ "n", "r", "s", "t", "i", "q", "u", "", "ab", "1", "-", "é" }) do
      assert.is_false(c.lua([[return pcall(home.register, { key = ..., text = "Other", run = function() end })]], key), key)
    end
    c.input("u")
    assert.are.equal("u", c.lua("return runs"))
  end)

  it("lists actions in registration order before Quit and runs them by key, click and Enter", function()
    open()
    c.lua([[home.register({ key = "N", text = "Read notes", detail = "two notes", run = function() runs = runs .. "N" end })]])
    local row = c.see("Read notes")
    assert.are.equal(row, c.find("two notes"))
    assert.are.equal(row - 1, c.find("Check files"))
    assert.are.equal(row + 1, c.find("Quit Neovim"))
    c.input("N")
    assert.are.equal("N", c.lua("return runs"))
    c.click("Check files")
    assert.are.equal("Nu", c.lua("return runs"))
    c.input("<CR>")
    assert.are.equal("Nuu", c.lua("return runs"))
  end)

  it("refreshes the detail and leaves it blank if the function throws or returns a number", function()
    c = H.child({})
    c.lua([[home = require("straps_eyecandy.home")
      detail = "first count"
      home.register({ key = "u", text = "Check files", run = function() end, detail = function()
        if detail == nil then error("no count") end
        return detail
      end })]])
    assert(c.see("first count"))
    for _, value in ipairs({ "next count", "last count" }) do
      c.lua("detail = ... home.refresh()", value)
      assert.are.equal(c.see(value), c.find("Check files"))
      c.lua([[if ... == "next count" then detail = 42 else detail = nil end home.refresh()]], value)
      c.flush()
      assert.are.equal("u   Check files", vim.trim(c.screen()[c.find("Check files")]))
    end
  end)

  it("drops the mapping and selects New chat when the selected action goes away", function()
    open()
    c.click("Check files")
    c.lua([[remove() remove()]])
    c.flush()
    assert.is_nil(c.find("Check files"))
    assert.are.equal("", c.lua([[return vim.fn.maparg("u", "n")]]))
    assert.are.equal(c.find("Start a new chat"), c.lua([[return vim.fn.winline()]]))
  end)

  it("ignores stale mappings, a stale remover and a release over a replacement with the same key", function()
    open()
    local row, col = c.find("Check files")
    vim.rpcrequest(c.job, "nvim_input_mouse", "left", "press", "", 0, row - 1, col)
    c.flush()
    assert.are.equal(row, c.lua([[return vim.fn.winline()]]))
    c.lua([[local old = vim.fn.maparg("u", "n", false, true).callback
      local enter = vim.fn.maparg("<CR>", "n", false, true).callback
      remove()
      home.register({ key = "u", text = "Other files", run = function() runs = runs .. "v" end })
      old() enter() remove()]])
    assert.are.equal("", c.lua("return runs"))
    assert.are.equal(row, c.see("Other files"))
    assert.are.equal(c.find("Start a new chat"), c.lua([[return vim.fn.winline()]]))
    vim.rpcrequest(c.job, "nvim_input_mouse", "left", "release", "", 0, row - 1, col)
    c.flush()
    assert.are.equal("", c.lua("return runs"))
    c.input("u")
    assert.are.equal("v", c.lua("return runs"))
  end)
end)

describe("StrapsHomeReady", function()
  for _, first in ipairs({ "setup with home disabled", "manual open" }) do
    it("fires once on " .. first, function()
      c = H.child(false)
      c.lua([[require("straps").setup({ session_dir = vim.fn.tempname(), terminal_status = false })
        require("straps-render").setup()
        vim.cmd.runtime("plugin/straps_eyecandy.lua")
        count = 0
        vim.api.nvim_create_autocmd("User", { pattern = "StrapsHomeReady", callback = function()
          count = count + 1
          require("straps_eyecandy.home").register({ key = "u", text = "Check files", run = function() end })
        end })]])
      local setup = [[require("straps_eyecandy").setup({ home = false })]]
      c.lua(first == "manual open" and [[vim.cmd("StrapsHome")]] or setup)
      assert.are.equal(1, c.lua("return count"))
      c.lua(setup)
      c.lua([[vim.cmd("StrapsHome")]])
      assert(c.see("Check files"))
      assert.are.equal(1, c.lua("return count"))
    end)
  end
end)
