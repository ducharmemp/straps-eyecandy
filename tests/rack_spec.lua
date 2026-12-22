local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c

describe("weave", function()
  local rack = require("straps_eyecandy.rack")
  it("is the same four cells for the same path and differs between paths", function()
    local seen = {}
    for i = 1, 200 do
      local cells = rack.weave("/chats/" .. i .. ".straps")
      assert.are.equal(4, #cells)
      assert.are.same(cells, (rack.weave("/chats/" .. i .. ".straps")))
      for _, cell in ipairs(cells) do
        assert.are.equal(1, vim.fn.strdisplaywidth(cell))
        assert.are_not.equal("╳", cell)
      end
      seen[table.concat(cells)] = true
    end
    assert(vim.tbl_count(seen) >= 150, tostring(vim.tbl_count(seen)))
  end)
end)

describe("how a chat ended", function()
  local rack = require("straps_eyecandy.rack")
  local ASKED = "%%[straps:user_original]%%\nfix it\n"
  local SAID = "%%[straps:assistant_message]%%\nDone.\n"
  local CALL = '%%[straps:tool_use]%% {"id":"a","name":"bash"}\n{}\n'
  for name, case in pairs({
    ["Cinch's last word"] = { ASKED .. SAID, "answered" },
    ["a run error"] = { ASKED .. "%%[straps:assistant_message]%%\nstraps: run error: overloaded\n", "failed" },
    ["a cancelled run"] = { ASKED .. SAID .. "%%[straps:user]%%\n[straps] run cancelled (:StrapsStop)\n", "notice" },
    ["a failed result"] = { ASKED .. CALL .. '%%[straps:tool_result]%% {"id":"a","is_error":true}\nno\n', "failed" },
    ["a result with an exit code"] = { ASKED .. CALL .. '%%[straps:tool_result]%% {"id":"a","is_error":false,"exit":2}\nno\n', "failed" },
    ["a good result"] = { ASKED .. CALL .. '%%[straps:tool_result]%% {"id":"a","is_error":false}\nyes\n', nil },
    ["an open call"] = { ASKED .. CALL, "open" },
    ["a question with no answer"] = { ASKED, "unanswered" },
    ["an empty message after an answer"] = { ASKED .. SAID .. "%%[straps:user]%%\n\n", "answered" },
    ["an unsent draft"] = { ASKED .. SAID .. "%%[straps:user]%%\n\n%%[straps:draft]%%\nunsent words\n", "answered" },
    ["only the system prompt"] = { "%%[straps:system]%%\nYou are Cinch.\n", nil },
    ["an answer with no text"] = { ASKED .. "%%[straps:assistant_message]%%\n\n", nil },
    ["nothing"] = { "", nil },
    ["a cut block"] = { "ne of a long answer\nmore\n", nil },
  }) do
    it("reads " .. name, function() assert.are.equal(case[2], (rack.ending(case[1]))) end)
  end
  it("grows the strap from 3 to 8 cells", function()
    local last = 0
    for size, cells in pairs({ [0] = 3, [32768] = 3, [65536] = 4, [262144] = 6, [1048576] = 8, [99999999] = 8 }) do
      assert.are.equal(cells, rack.length(size))
      last = math.max(last, cells)
    end
    assert.are.equal(8, last)
  end)
  it("reads the end of a file larger than the tail, and copes with one that is gone", function()
    local path = vim.fn.tempname()
    vim.fn.writefile(vim.split(ASKED .. "%%[straps:assistant_message]%%\n" .. ("long line of text\n"):rep(9000) .. CALL, "\n"), path)
    local strap = rack.strap(path)
    assert.are.equal("◆", strap[#strap][1])
    assert.are.equal(rack.length(vim.uv.fs_stat(path).size), #strap)
    assert.are.same({}, rack.strap(path .. ".gone"))
    vim.fn.writefile({ "%%[straps:assistant_message]%%", ("x"):rep(rack.TAIL_BYTES + 1) }, path)
    local cut = rack.strap(path)
    assert.are_not.equal("⟧", cut[#cut][1])
  end)
end)

describe("recent chats", function()
  after_each(function() c.stop() end)
  it("show a strap between the title and the time, and no row passes 49 cells", function()
    c = H.child({ home = false }, { 100, 30 })
    c.lua([[local dir = require("straps").config.session_dir
      vim.fn.mkdir(dir, "p")
      local long = "A very long title that has to be cut somewhere"
      vim.fn.writefile({ "%%[straps:user_original]%%", long, ("x"):rep(2000000), "%%[straps:assistant_message]%%", "Done." }, dir .. "/a.straps")
      vim.fn.writefile({ "%%[straps:user_original]%%", "short", '%%[straps:tool_use]%% {"id":"a","name":"bash"}', "{}" }, dir .. "/b.straps")
      vim.uv.fs_utime(dir .. "/a.straps", 1500000000, 1500000000)
      require("straps_eyecandy.home").open()]])
    assert(c.see("Recent chats"))
    local long = c.screen()[assert(c.see("A very long title th"))]
    local short = c.screen()[assert(c.see("short"))]
    assert.are.equal(49, vim.fn.strdisplaywidth(vim.trim(long)) + 3, long)
    assert(long:find("⟧ 2017%-07%-1%d$"), long)
    assert(short:find("◆ ", 1, true), short)
    assert.are.equal(49, vim.fn.strdisplaywidth(vim.trim(short)) + 3, short)
    c.input("1")
    c.settle(200)
    assert.is_true(c.lua([[return vim.b.straps_session == true]]))
  end)
end)
