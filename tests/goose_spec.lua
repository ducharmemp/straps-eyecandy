local H = dofile(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h") .. "/helpers.lua")
local c, file
local SOURCE = { "local garden = {}", "", "function garden.water(plants, amount)", "  for index, plant in ipairs(plants) do",
  "    plant.height = plant.height + amount", "  end", "  return plants", "end", "", "return garden" }

local PROVIDER = [==[
  local call = ...
  _G.call, _G.results = call, {}
  require("straps.registry").define({ name = "fn.provider", kind = "fn", source = [=[return function(req, ctx)
    ctx.await(function(done) vim.schedule(done) end)
    local last = req.messages[#req.messages].content
    for _, part in ipairs(type(last) == "table" and last or {}) do
      if part.type == "tool_result" then
        _G.results[#_G.results + 1] = type(part.content) == "string" and part.content or vim.inspect(part.content)
        return { stop_reason = "end_turn", content = { { type = "text", text = "done" } } }
      end
    end
    vim.uv.sleep(_G.busy or 0)
    return { stop_reason = "tool_use", content = { vim.tbl_extend("force", { type = "tool_use", id = "t" .. ctx.bufnr }, _G.call) } }
  end]=] }, { scope = "global" })
  _G.go = function(buf)
    require("straps.state").append_text(buf, "go")
    require("straps.loop").start(buf)
  end
]==]

local function start(opts, size)
  c = H.child(vim.tbl_extend("force", { home = false }, opts or {}), size or { 120, 34 })
  c.lua([[
    _G.notify = vim.notify
    vim.notify = function(text) _G.warned = text end
    _G.game = function() local goose = package.loaded["straps_eyecandy.goose"] return goose and goose.game end
    _G.timers = function()
      local n = 0
      vim.uv.walk(function(h) if h:get_type() == "timer" and h:is_active() then n = n + 1 end end)
      return n
    end
  ]])
end

local function beside(lines)
  file = vim.fn.tempname() .. ".lua"
  vim.fn.writefile(lines or SOURCE, file)
  c.lua([[vim.cmd.edit(...) _G.file = vim.api.nvim_get_current_buf() vim.cmd("Straps") _G.s = vim.api.nvim_get_current_buf()]], file)
end

local function goose()
  c.lua([[vim.cmd.StrapsEgg("goose")]])
  c.settle(150)
end

local function eventually(code, ...)
  local args, value = { ... }, nil
  vim.wait(4000, function()
    value = c.lua(code, unpack(args))
    return value
  end, 20)
  return value
end

local function within(seconds, test)
  local limit, pid, late = vim.uv.new_timer(), vim.fn.jobpid(c.job), false
  limit:start(seconds * 1000, 0, function()
    late = true
    vim.uv.kill(pid, "sigkill")
  end)
  local ok, err = pcall(test)
  limit:close()
  assert(not late, ("Neovim did not answer within %d seconds"):format(seconds))
  if not ok then error(err, 0) end
end

local function at(word)
  c.lua([[
    local word, g = ..., _G.game()
    for _, letter in ipairs(g.garden.letters) do
      local found = g.garden:word_at(letter.hr, letter.hc)
      if found and require("straps_eyecandy.goose.garden").text(found) == word then
        return vim.api.nvim_win_set_cursor(g.win, { letter.hr + 1, vim.fn.virtcol2col(g.win, letter.hr + 1, letter.hc + 1) - 1 })
      end
    end
    error("no word " .. word)
  ]], word)
end

local function pond()
  c.lua([[local g = _G.game() local p = g.garden.pond
    local r, col = math.floor(p.r), math.floor(p.c)
    vim.api.nvim_win_set_cursor(g.win, { r + 1, math.max(0, vim.fn.virtcol2col(g.win, r + 1, col + 1) - 1) })]])
end

local function run(args, cwd)
  local done = vim.system(args, { cwd = cwd }):wait()
  assert(done.code == 0, table.concat(args, " ") .. "\n" .. (done.stderr or ""))
  return done.stdout
end

local repo
local function repository(files, init)
  repo = vim.fn.tempname()
  vim.fn.mkdir(repo, "p")
  for name, text in pairs(files) do
    vim.fn.mkdir(vim.fs.dirname(repo .. "/" .. name), "p")
    local out = assert(io.open(repo .. "/" .. name, "wb"))
    out:write(text)
    out:close()
  end
  for _, args in ipairs(init or { { "git", "init", "-q" }, { "git", "add", "-Af" } }) do run(args, repo) end
  c.lua([[vim.cmd.cd(...)]], repo)
end

local function prose(count, first)
  local lines = { first }
  for i = 1, count do lines[#lines + 1] = ("local value_%d = garden.water(plants, amount_%d)"):format(i, i) end
  return table.concat(lines, "\n") .. "\n"
end

local function chosen()
  return c.lua([[
    local pages = require("straps_eyecandy.goose.page")
    local page = pages.choose(22)
    if page.scratch then vim.api.nvim_buf_delete(page.buf, { force = true }) end
    return page.name or "tea page"
  ]])
end

local function plain()
  return c.lua([[
    local total, normal = 0, 0
    for _, letter in ipairs(_G.game().garden.letters) do
      total = total + 1
      if letter.hl == "Normal" then normal = normal + 1 end
    end
    return normal / total
  ]])
end

local function put(row, column)
  c.lua([[local win, row, column = _G.game().win, ...
    vim.api.nvim_win_set_cursor(win, { row, vim.fn.virtcol2col(win, row, column) - 1 })]], row, column)
end

local function hint() return c.lua([[return _G.game().note and _G.game().note.text]]) end

describe("goose", function()
  after_each(function()
    c.stop()
    if file then os.remove(file) end
    if repo then vim.fn.delete(repo, "rf") end
    file, repo = nil, nil
  end)

  it("is a :StrapsEgg name and walks on a copy of the file beside the session", function()
    start()
    beside()
    assert.are.same({ "goose" }, c.lua([[return vim.fn.getcompletion("StrapsEgg g", "cmdline")]]))
    local before = c.lua([[return { vim.api.nvim_buf_get_changedtick(_G.file), vim.api.nvim_buf_get_changedtick(_G.s) }]])
    goose()
    assert(c.see("garden.water("))
    at("plants")
    c.input("x")
    assert.equals(6, c.lua([[return #_G.game().bird.train]]))
    c.input("dd")
    c.input("p")
    assert.are.same(before, c.lua([[return { vim.api.nvim_buf_get_changedtick(_G.file), vim.api.nvim_buf_get_changedtick(_G.s) }]]))
    assert.are.same(SOURCE, vim.fn.readfile(file))
  end)

  it("uses its own page outside a repository when no file is visible", function()
    start()
    c.lua([[vim.cmd.cd(...)]], vim.fs.dirname(vim.fn.tempname()))
    c.session()
    goose()
    assert(c.see("kettle.temperature"))
    assert(plain() < 0.5)
  end)

  local python = ("def water(plants, amount=1):\n    return 'wet' if plants else None\n"):rep(20)
  for name, text in pairs({ ["bed.lua"] = prose(40), ["bed.py"] = python }) do
    it("keeps the colors of a project file, " .. name, function()
      start()
      repository({ [name] = text })
      c.lua([[vim.cmd.syntax("on")]])
      c.session()
      goose()
      assert.equals(name, c.lua([[return (_G.game().garden.name:gsub(":%d+$", ""))]]))
      assert(plain() < 0.7, plain())
    end)
  end

  it("keeps the colors of a file that was opened in the same tick", function()
    start()
    file = vim.fn.tempname() .. ".lua"
    vim.fn.writefile(SOURCE, file)
    c.lua([[vim.cmd.edit(...) vim.cmd("Straps") vim.cmd.StrapsEgg("goose")]], file)
    assert(plain() < 0.7, plain())
  end)

  it("paints the list over the code", function()
    start(nil, { 80, 26 })
    beside(vim.fn["repeat"]({ ("x"):rep(120) }, 30))
    goose()
    assert(c.see("x a goose's to-do list"))
  end)

  it("stops $ and } at the code and honks for keys that would edit", function()
    start()
    beside()
    goose()
    put(2, 13)
    c.input("$")
    assert.equals(29, c.lua([[return vim.fn.virtcol(".")]]))
    c.input("}")
    assert.equals(3, c.lua([[return vim.fn.line(".")]]))
    c.input("}")
    assert.equals(10, c.lua([[return vim.fn.line(".")]]))
    c.input("{")
    assert.equals(3, c.lua([[return vim.fn.line(".")]]))
    for _, key in ipairs({ "J", "~", "X", ">", "<lt>", "<C-a>" }) do
      c.lua([[_G.game().honking = 0]])
      c.input(key)
      assert(c.lua([[return _G.game().honking]]) > 0, key)
    end
    assert.equals("", c.lua([[return vim.v.errmsg]]))
  end)

  it("hints when the motion after d fails", function()
    start()
    beside()
    goose()
    for _, motion in ipairs({ "'x", "n", "]s", "A" }) do
      c.lua([[_G.game().note = nil]])
      vim.rpcrequest(c.job, "nvim_input", "d" .. motion)
      c.settle(120)
      assert.is_false(c.waits_for_key(), motion)
      assert(hint() and not hint():find("^d"), motion .. " " .. tostring(hint()))
    end
    assert.equals("", vim.trim(c.lua([[return vim.fn.execute("messages")]])))
  end)

  it("sets up with a core that has no added eggs", function()
    start()
    c.lua([[require("straps.eggs").add = nil require("straps_eyecandy").setup({ home = false })]])
  end)

  it("walks on the visible file first, and on a project file when that one is hidden", function()
    start()
    repository({ ["lua/bed.lua"] = prose(60) })
    beside()
    assert.matches(vim.pesc(vim.fs.basename(file)), chosen())
    c.lua([[vim.cmd.only()]])
    assert.equals("lua/bed.lua", chosen())
    goose()
    assert(c.see("lua/bed.lua:"))
    assert(c.see("garden.water(plants"))
    assert.is_true(c.lua([[return vim.iter(_G.game().garden.letters):any(function(letter) return letter.hl:find("^@keyword") ~= nil end)]]))
  end)

  for name, text in pairs({
    ["photo.lua"] = prose(40) .. "\0", ["big.lua"] = prose(6000), ["app.js"] = prose(40) .. ("x = 1; "):rep(100),
    ["values.yaml"] = prose(40), ["deploy.ppk"] = prose(40), ["Makefile"] = prose(40),
    ["api.lua"] = prose(40, "-- Code generated by a tool. DO NOT EDIT."),
    [".env"] = prose(40), [".nvim.lua"] = prose(40), ["app.min.js"] = prose(40),
    ["vendor/lib.lua"] = prose(40), [".secrets/prod.py"] = prose(40), ["prod.env.js"] = prose(40),
    ["deploy.sh"] = prose(40, "Bag Attributes\n\n\n\n\n\n\n-----BEGIN RSA PRIVATE KEY-----"),
    ["short.lua"] = "return 1\n", ["blank.lua"] = "return 1" .. ("\n"):rep(900),
  }) do
    it("does not walk on " .. name, function()
      start()
      repository({ [name] = text })
      c.session()
      assert.equals("tea page", chosen())
    end)
  end

  it("walks on a Markdown file", function()
    start()
    repository({ ["docs/BED.MD"] = prose(40) })
    c.session()
    assert.equals("docs/BED.MD", chosen())
  end)

  it("does not walk on a link, a deleted file or an untracked file, and tries again until one fits", function()
    start()
    local files = { ["good.lua"] = prose(40), ["gone.lua"] = prose(40) }
    for i = 1, 12 do files["short" .. i .. ".lua"] = "return 1\n" end
    repository(files, {
      { "ln", "-s", "good.lua", "link.lua" }, { "git", "init", "-q" }, { "git", "add", "-A" },
      { "rm", "gone.lua" }, { "cp", "good.lua", "new.lua" },
    })
    c.session()
    for _ = 1, 20 do assert.equals("good.lua", chosen()) end
  end)

  it("does not walk on a file outside the project through a linked directory", function()
    start()
    local outside = vim.fn.tempname()
    vim.fn.mkdir(outside)
    vim.fn.writefile(vim.split(prose(40), "\n"), outside .. "/bed.lua")
    repository({ ["dir/bed.lua"] = prose(40) })
    c.session()
    assert.equals("dir/bed.lua", chosen())
    run({ "rm", "-r", "dir" }, repo)
    run({ "ln", "-s", outside, "dir" }, repo)
    assert.equals("tea page", chosen())
  end)

  it("uses its own page in a repository without .git, also inside a Git repository", function()
    start()
    repository({ ["bed.lua"] = prose(40), ["inner/.jj/keep"] = "", ["inner/bed.lua"] = prose(40) })
    c.session()
    c.lua([[vim.cmd.cd("inner")]])
    assert.equals("tea page", chosen())
  end)

  it("lists a sparse index with a staged change and writes nothing", function()
    start()
    local commit = { "git", "-c", "user.name=t", "-c", "user.email=t", "-c", "commit.gpgsign=false", "commit", "-qm", "one" }
    repository({ ["in/bed.lua"] = prose(40), ["out/deep/far.lua"] = prose(40), ["out/a.lua"] = prose(40) }, {
      { "git", "init", "-q" }, { "git", "add", "-A" }, commit, { "git", "sparse-checkout", "set", "--sparse-index", "in" },
      { "sh", "-c", "echo return 1 > in/new.lua" }, { "git", "add", "--sparse", "in/new.lua" },
    })
    assert.matches("out/\n", run({ "git", "ls-files", "--sparse" }, repo))
    c.session()
    local list = "find . -type f -exec sha256sum {} + | sort; find . -printf '%p %T@ %l\\n' | sort"
    local before = run({ "sh", "-c", list }, repo)
    for _ = 1, 5 do assert.equals("in/bed.lua", chosen()) end
    assert.equals(before, run({ "sh", "-c", list }, repo))
  end)

  it("gives up on a slow listing", function()
    start()
    repository({ ["bed.lua"] = prose(40), ["bin/git"] = "#!/bin/sh\nexec sleep 5\n" })
    run({ "chmod", "+x", "bin/git" }, repo)
    c.session()
    c.lua([[vim.env.PATH = ... .. "/bin:" .. vim.env.PATH _G.began = vim.uv.hrtime()]], repo)
    assert.equals("tea page", chosen())
    assert(c.lua([[return (vim.uv.hrtime() - _G.began) / 1e6]]) < 1500)
  end)

  it("reads a project file without opening it", function()
    start()
    repository({ ["bed.lua"] = prose(60, "-- vim: set shiftwidth=7:") })
    c.session()
    c.lua([[
      _G.events = {}
      vim.o.modeline = true
      local opening = { "BufReadPre", "BufReadPost", "BufAdd", "FileType" }
      vim.api.nvim_create_autocmd(opening, { callback = function(ev) table.insert(_G.events, ev.event) end })
      _G.look = function()
        local bufs = vim.tbl_map(vim.api.nvim_buf_get_name, vim.api.nvim_list_bufs())
        return { bufs, vim.fn.getjumplist(), vim.v.oldfiles, vim.o.shiftwidth, _G.events }
      end
    ]])
    local before = c.lua([[return _G.look()]])
    assert.equals("bed.lua", chosen())
    assert.are.same(before, c.lua([[return _G.look()]]))
  end)

  it("walks somewhere else on another visit", function()
    start()
    repository({ ["bed.lua"] = prose(900) })
    c.session()
    local places = {}
    for _ = 1, 6 do
      goose()
      places[c.lua([[return _G.game().garden.name]])] = true
      c.input("q")
      c.settle(60)
    end
    assert(vim.tbl_count(places) > 2, vim.inspect(places))
  end)

  it("draws every shared Cinch face, turned the way Cinch goes", function()
    start()
    beside()
    goose()
    local found = c.lua([[
      local g, wrong, shown = _G.game(), {}, nil
      g.timer:stop()
      local k, canvas = g.keeper, g.canvas
      k.hop, k.tumble, k.stun, k.sitting, k.carry, k.wading = 0, 0, nil, nil, nil, false
      local function draw(text, facing)
        k.x, k.y, k.pose, k.facing = 30, 30, function() return text end, facing
        canvas:clear()
        k:draw(canvas, g.colors)
        local row, cells = {}, 13 * canvas.w
        for c = 25, 35 do
          local at = cells + c
          row[#row + 1] = canvas.text[at] and canvas.text[at][1] or canvas.pixels[at] and "#" or " "
        end
        return table.concat(row)
      end
      for name, texts in pairs(require("straps_eyecandy.faces")) do
        for _, text in ipairs(texts) do
          local eyes = vim.fn.split(text:match("⟦(.-)⟧"), "\\zs")
          shown = draw(text, 1)
          local both = shown:find("##" .. eyes[1] .. " ", 1, true) and shown:find(" " .. eyes[3] .. "##", 1, true)
          if not both then wrong[#wrong + 1] = name end
        end
      end
      local right, left = draw("⟦•╸•⟧╯", 1), draw("⟦•╸•⟧╯", -1)
      local holes = 0
      for _ = 1, 16 do
        k.x, k.y, k.wait, k.job = 24, 14, 999, nil
        if #g.rings == 0 then g.rings[1] = { x = 24, y = 10, t = 0 } end
        g:frame()
        for r = 4, 6 do
          for c = 20, 28 do
            if canvas.text[r * canvas.w + c] and (r ~= 5 or c < 22 or c > 26) then holes = holes + 1 end
          end
        end
      end
      draw("⟦•╸•⟧", 1)
      local top = {}
      for c = 26, 34 do top[#top + 1] = canvas.pixels[12 * canvas.w + c][1] == g.colors.cinch and "#" or "." end
      return { wrong, right, left, table.concat(top), holes }
    ]])
    assert.are.same({}, found[1])
    assert.equals(" ##• ╺ •##╯", found[2])
    assert.equals("╰##• ╸ •## ", found[3])
    assert.equals("###...###", found[4])
    assert.equals(0, found[5])
  end)

  it("shows what Cinch is doing on its face", function()
    start()
    beside()
    goose()
    local poses = c.lua([[
      local g, out = _G.game(), {}
      g.timer:stop()
      local k = g.keeper
      local function look(name, prepare)
        k.job, k.carry, k.stun, k.hop, k.tumble, k.mood, k.blink = nil, nil, nil, 0, 0, nil, 50
        prepare()
        out[name] = k:pose()
      end
      look("walk", function() end)
      look("carry", function() k.carry = { g.garden.letters[1] } end)
      look("startled", function() k:hear(3) end)
      look("honk", function()
        g.bird.asleep, g.bird.bx, g.bird.by, k.x, k.y, k.job = true, 20, 40, 41, 47, { kind = "sneak" }
        for _ = 1, 40 do
          k.wait = 0
          k:step()
          if k.mood then break end
        end
      end)
      g.tick = 0
      look("tug", function() k.job = { kind = "tug" } end)
      return out
    ]])
    assert.equals("⟦•╸•⟧", poses.walk)
    assert.equals("╰⟦•╸•⟧╯", poses.carry)
    assert.equals("⟦°╹°⟧!", poses.startled)
    assert.matches("%^╹%^", poses.honk)
    assert.equals("⟦>╸<⟧╯", poses.tug)
  end)

  it("gives up the hat to a snap at the hat, and the words behind Cinch to a snap at the buckle", function()
    start(nil, { 80, 26 })
    beside()
    goose()
    assert(c.see("x word or hat"))
    c.lua([[local g = _G.game() local k = g.keeper g.timer:stop() k.x, k.y, k.wait = 24, 18, 999
      g.errands = vim.deepcopy(require("straps_eyecandy.goose.script").errands)
      _G.crossed = function(id) return vim.iter(g.errands):any(function(errand) return errand.id == id and errand.done ~= nil end) end
      vim.api.nvim_win_set_cursor(g.win, { 7, 36 })]])
    c.input("x")
    assert.matches("aim for the hat", hint())
    put(8, 25)
    c.input("x")
    assert.equals("head", c.lua([[return _G.game().keeper.hat]]))
    assert(c.lua([[return #_G.game().bird.train]]) > 0)
    c.input("p")
    put(5, 25)
    c.input("x")
    assert.equals("goose", c.lua([[return _G.game().keeper.hat]]))
    assert.is_true(c.lua([[return _G.crossed("hat") and not _G.crossed("boat")]]))
    pond()
    c.input("p")
    assert.equals("pond", c.lua([[return _G.game().keeper.hat]]))
    assert.is_true(c.lua([[return _G.crossed("boat")]]))
    c.lua([[local g = _G.game() local word = { g.garden.letters[1] } g.garden:take(word) g.keeper.carry = word]])
    put(8, 25)
    c.input("<Space>")
    assert.is_true(c.lua([[return _G.crossed("drop") and _G.game().keeper.carry == nil]]))
  end)

  it("sends Cinch to put a word back without standing on it", function()
    start(nil, { 80, 26 })
    beside()
    goose()
    at("garden")
    c.input("x")
    c.input("G")
    c.input("p")
    c.lua([[local g = _G.game() g.timer:stop() g.keeper.wait = 0 _G.stood = nil
      for _ = 1, 900 do
        g:frame()
        if #g.garden.groups == 0 and not g.keeper.carry then _G.stood = { g.keeper.x, g.garden.w } break end
      end]])
    local stood = c.lua([[return _G.stood]])
    assert(stood, "the word is not back")
    assert(stood[1] + 4 < 18, vim.inspect(stood))
    assert(c.lua([[local k = _G.game().keeper while not k:reach(10, 2, 8, 1) do end return k.x]]) - 4 > 8)
    local away = c.lua([[
      return #vim.tbl_filter(function(letter) return letter.r ~= letter.hr or letter.c ~= letter.hc end, _G.game().garden.letters)
    ]])
    assert.equals(0, away)
  end)

  it("stays away with animate off or on a small screen", function()
    start({ animate = false })
    beside()
    goose()
    assert.matches("animate", c.lua([[return _G.warned]]))
    assert.equals(1, c.lua([[return #vim.api.nvim_list_tabpages()]]))
    c.stop()
    start(nil, { 79, 34 })
    beside()
    goose()
    assert.matches("80 columns", c.lua([[return _G.warned]]))
    assert.equals(1, c.lua([[return #vim.api.nvim_list_tabpages()]]))
  end)

  it("pauses for a gated tool call, and gy answers it from the garden", function()
    start(nil, nil)
    beside()
    c.lua(PROVIDER, { name = "bash", input = { command = "echo honk-$((40+2))" } })
    goose()
    c.lua([[_G.go(_G.s)]])
    assert(eventually([[return _G.game().paused]]))
    assert(c.see("The garden is paused"))
    assert(c.see("gy to review"))
    local tick = c.lua([[return _G.game().tick]])
    c.settle(300)
    assert.equals(tick, c.lua([[return _G.game().tick]]))
    c.input("gy")
    assert(c.see("echo honk-"))
    c.input("y")
    assert.matches("honk%-42", eventually([[return _G.results[1] ]]))
    assert(eventually([[return not _G.game().paused and _G.game().tick > ...]], tick))
  end)

  it("pauses for a question and drops the keys that were meant for the goose", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
    goose()
    c.lua([[_G.go(_G.s)]])
    assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
    c.input("2")
    c.input("<CR>")
    c.settle(100)
    assert.equals(0, c.lua([[return #_G.results]]))
    assert(eventually([[return _G.game().paused]]))
    assert(c.see("Which duck?"))
    c.settle(800)
    c.input("<C-w>k")
    c.input("gy")
    assert.is_true(c.lua([[return vim.api.nvim_get_current_buf() == _G.s]]))
    c.input("1")
    assert.matches("red", eventually([[return _G.results[1] ]]))
    assert(eventually([[return vim.api.nvim_get_current_win() == _G.game().win and not _G.game().paused]]))
  end)

  for name, busy in pairs({ ["after a busy moment"] = 400, ["while a key repeats"] = 0 }) do
    it("does not answer a question with a goose key " .. name, function()
      start()
      beside()
      c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
      c.lua([[_G.busy = ...]], busy)
      goose()
      c.lua([[vim.schedule(function() _G.go(_G.s) end)]])
      for _ = 1, 30 do
        vim.rpcnotify(c.job, "nvim_input", "<CR>")
        vim.wait(40)
      end
      assert.is_true(c.lua([[return require("straps.attention").waiting(_G.s)]]))
      assert.equals(0, c.lua([[return #_G.results]]))
      c.settle(900)
      c.input("2")
      assert.matches("blue", eventually([[return _G.results[1] ]]))
    end)
  end

  it("does not answer a question with a goose key pressed while the editor was busy after it opened", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
    goose()
    c.lua([[_G.go(_G.s)]])
    assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
    c.settle(620)
    vim.rpcnotify(c.job, "nvim_exec_lua", "vim.schedule(function() vim.uv.sleep(700) end)", {})
    vim.wait(100)
    vim.rpcnotify(c.job, "nvim_input", "<CR>")
    c.settle(800)
    assert.equals(0, c.lua([[return #_G.results]]))
  end)

  it("does not approve a modal request with a goose key", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "bash", input = { command = "echo honk-$((40+2))" } })
    c.lua([[require("straps").config.permission_review = "modal"]])
    goose()
    c.lua([[vim.schedule(function() _G.go(_G.s) end)]])
    for _ = 1, 30 do
      vim.rpcnotify(c.job, "nvim_input", "a")
      vim.wait(40)
    end
    assert.equals(0, c.lua([[return #_G.results]]))
    c.settle(900)
    c.input("y")
    assert.matches("honk%-42", eventually([[return _G.results[1] ]]))
  end)

  for name, gap in pairs({ ["at once"] = 0, ["300 ms apart"] = 300 }) do
    it("does not approve a modal request with a goose key when two sessions ask " .. name, function()
      start()
      beside()
      c.lua(PROVIDER, { name = "bash", input = { command = "echo honk-$((40+2))" } })
      c.lua([[require("straps").config.permission_review = "modal" _G.other = require("straps.state").new_session()]])
      goose()
      c.lua([[local gap = ... vim.schedule(function() _G.go(_G.s) end) vim.defer_fn(function() _G.go(_G.other) end, gap)]], gap)
      for _ = 1, 60 do
        vim.rpcnotify(c.job, "nvim_input", "a")
        vim.wait(40)
      end
      assert.equals(0, c.lua([[return #_G.results]]))
      assert.is_true(c.lua([[return require("straps.attention").waiting(_G.s) and require("straps.attention").waiting(_G.other)]]))
    end)
  end

  for name, open in pairs({ ["permission dialog"] = "_G.go(_G.s)", ["dialog without an event"] = "_G.ask()" }) do
    it("does not answer a " .. name .. " with a goose key in default settings", function()
      start()
      beside()
      c.lua(PROVIDER, { name = "runner", input = vim.empty_dict() })
      c.lua([[
        vim.api.nvim_create_autocmd("User", { pattern = "StrapsBlocked", callback = function() _G.event = true end })
        _G.ask = function()
          _G.choice = vim.fn.confirm("Run make deploy?", "&Cancel\n&Run once", 1)
          return "chosen"
        end
        require("straps.registry").define({
          name = "tool.runner", kind = "tool", capability = "read", doc = "asks",
          input_schema = { type = "object", properties = vim.empty_dict() },
          source = 'return function(_, ctx) return require("straps.attention").prompt(ctx, "permission", _G.ask) end',
        }, { scope = "global" })
      ]])
      goose()
      vim.rpcnotify(c.job, "nvim_exec_lua", "vim.schedule(function() " .. open .. " end)", {})
      for _ = 1, 30 do
        vim.rpcnotify(c.job, "nvim_input", "r")
        vim.wait(40)
      end
      assert.equals("r?", vim.rpcrequest(c.job, "nvim_get_mode").mode)
      vim.wait(900)
      vim.rpcrequest(c.job, "nvim_input", "r")
      vim.wait(100)
      assert.is_false(c.waits_for_key())
      assert.equals(2, c.lua([[return _G.choice]]))
      assert.equals(name == "permission dialog", c.lua([[return _G.event == true]]))
    end)
  end

  for name, block in pairs({ ["vim.fn.system"] = [[vim.fn.system("sleep 1.2")]], ["vim.wait"] = "vim.wait(1200)" }) do
    it("does not count time in " .. name .. " as a pause while a key repeats", function()
      start()
      beside()
      c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
      goose()
      c.lua([[local block = loadstring(...) vim.schedule(function() _G.go(_G.s) vim.defer_fn(block, 80) end)]], block)
      for _ = 1, 60 do
        vim.rpcnotify(c.job, "nvim_input", "<CR>")
        vim.wait(40)
      end
      assert.is_false(c.waits_for_key())
      assert.equals(0, c.lua([[return #_G.results]]))
      assert.is_true(c.lua([[return require("straps.attention").waiting(_G.s)]]))
      c.settle(900)
      c.input("2")
      assert.matches("blue", eventually([[return _G.results[1] ]]))
    end)
  end

  for name, setup in pairs({
    ["<F37> is mapped to nothing"] = [[vim.keymap.set({ "n", "i", "c" }, "<F37>", "<Nop>")]],
    ["its own key gets lost once"] = [[
      local input, sent = vim.api.nvim_input, false
      vim.api.nvim_input = function(keys) if sent then return input(keys) end sent = true end
    ]],
  }) do
    it("lets a question be answered when " .. name, function()
      start()
      beside()
      c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
      c.lua(setup)
      goose()
      c.lua([[_G.go(_G.s)]])
      assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
      c.settle(900)
      if name:find("lost") then
        c.input("2")
        c.settle(900)
      end
      c.input("<CR>")
      assert.matches("red", eventually([[return _G.results[1] ]]))
    end)
  end

  for name, message in pairs({
    ["a message of two lines"] = { mode = "r", key = "<CR>", code = [[_G.notify("one\ntwo", vim.log.levels.ERROR)]] },
    ["an error in a scheduled callback"] = { mode = "r", key = "<CR>", code = [[error("boom")]] },
    ["a message that stays open for longer than keys are ignored"] = { mode = "r", key = "<CR>", code = [[error("boom")]], open_ms = 5200 },
    ["a message longer than the screen"] = { mode = "rm", key = "<Space>", code = [[_G.notify(("line\n"):rep(80))]] },
  }) do
    it("lets ordinary keys close " .. name .. " and still ignores a held key", function()
      start()
      beside()
      within(20, function()
        c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
        goose()
        c.lua([[_G.go(_G.s)]])
        assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
        c.settle(500)
        vim.rpcnotify(c.job, "nvim_exec_lua", "vim.schedule(function() " .. message.code .. " end)", {})
        vim.wait(1000, function() return vim.rpcrequest(c.job, "nvim_get_mode").mode == message.mode end, 5)
        vim.wait(message.open_ms or 600)
        assert.equals(message.mode, vim.rpcrequest(c.job, "nvim_get_mode").mode)
        vim.rpcrequest(c.job, "nvim_input", message.key)
        vim.wait(500)
        for _ = 1, 40 do
          vim.rpcnotify(c.job, "nvim_input", message.key)
          vim.wait(33)
        end
        assert.is_false(c.waits_for_key())
        assert.equals(0, c.lua([[return #_G.results]]))
        assert.is_true(c.lua([[return require("straps.attention").waiting(_G.s)]]))
        c.settle(900)
        c.input("2")
        assert.matches("blue", eventually([[return _G.results[1] ]]))
      end)
    end)
  end

  it("ignores a key at a dialog that opens after a message stayed open for longer than keys are ignored", function()
    start()
    beside()
    within(20, function()
      c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
      goose()
      c.lua([[_G.go(_G.s)]])
      assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
      c.settle(500)
      local function mode() return vim.rpcrequest(c.job, "nvim_get_mode").mode end
      vim.rpcnotify(c.job, "nvim_exec_lua", [[vim.schedule(function() error("boom") end)]], {})
      assert(vim.wait(1000, function() return mode() == "r" end, 5))
      vim.wait(5600)
      vim.rpcnotify(c.job, "nvim_exec_lua", [[vim.schedule(function() _G.choice = vim.fn.confirm("Run make deploy?", "&Cancel\n&Run once", 1) end)]], {})
      vim.wait(500, function() return mode() == "r?" end, 5)
      if mode() == "r" then vim.rpcrequest(c.job, "nvim_input", "<CR>") end
      assert(vim.wait(1000, function() return mode() == "r?" end, 5))
      vim.rpcrequest(c.job, "nvim_input", "r")
      vim.wait(300)
      assert.equals("r?", mode())
      vim.wait(900)
      vim.rpcrequest(c.job, "nvim_input", "r")
      assert(vim.wait(1000, function() return mode() ~= "r?" end, 5))
      assert.equals(2, eventually([[return _G.choice]]))
    end)
  end)

  for name, press in pairs({
    ["Ctrl-C"] = { key = "<C-c>", mode = "r?", message = "" },
    ["q at a long message"] = { key = "q", mode = "rm", message = [[_G.notify(("line\n"):rep(80))]] },
  }) do
    it("closes a permission dialog without running anything on " .. name, function()
      start()
      beside()
      within(20, function()
        c.lua(PROVIDER, { name = "bash", input = { command = "echo honk" } })
        c.lua([[require("straps").config.permission_review = "modal"]])
        goose()
        c.lua([[local message = ... vim.schedule(function() _G.go(_G.s) end) vim.defer_fn(loadstring(message), 200)]], press.message)
        c.settle(400)
        assert.equals(press.mode, vim.rpcrequest(c.job, "nvim_get_mode").mode)
        within(3, function()
          vim.rpcrequest(c.job, "nvim_input", press.key)
          vim.wait(300)
          assert.not_equals("r?", vim.rpcrequest(c.job, "nvim_get_mode").mode)
        end)
        if vim.rpcrequest(c.job, "nvim_get_mode").mode:find("^rm?$") then vim.rpcrequest(c.job, "nvim_input", "<CR>") end
        vim.wait(300)
        assert.is_false(c.waits_for_key())
        assert.equals(0, c.lua([[return #_G.results]]))
        assert.is_false(c.lua([[return require("straps.attention").waiting(_G.s)]]))
      end)
    end)
  end

  for name, ask in pairs({
    question = "_G.go(_G.s)",
    dialog = [[_G.choice = vim.fn.confirm("Run make deploy?", "&Cancel\n&Run once", 1)]],
  }) do
    it("takes keys at a " .. name .. " after five seconds when no timer runs", function()
      start()
      beside()
      within(20, function()
        c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
        goose()
        c.lua([[
          local g = _G.game()
          local ignore = g.ignore_keys
          g.ignore_keys = function(self)
            local new = vim.uv.new_timer
            local function nothing() end
            vim.uv.new_timer = function() return { start = nothing, close = nothing, is_closing = nothing } end
            ignore(self)
            vim.uv.new_timer = new
          end
        ]])
        vim.rpcnotify(c.job, "nvim_exec_lua", "vim.schedule(function() " .. ask .. " end)", {})
        vim.wait(300)
        for _ = 1, 9 do
          vim.rpcnotify(c.job, "nvim_input", name == "question" and "2" or "r")
          vim.wait(500)
        end
        assert.equals(name == "dialog" and "r?" or "n", vim.rpcrequest(c.job, "nvim_get_mode").mode)
        if name == "question" then assert.equals(0, c.lua([[return #_G.results]])) end
        vim.wait(900)
        vim.rpcrequest(c.job, "nvim_input", "<M-C-S-F37>")
        vim.wait(100)
        vim.rpcrequest(c.job, "nvim_input", name == "question" and "<CR>" or "r")
        vim.wait(300)
        assert.equals("n", vim.rpcrequest(c.job, "nvim_get_mode").mode)
        if name == "question" then
          assert.matches("red", eventually([[return _G.results[1] ]]))
        else
          assert.equals(2, c.lua([[return _G.choice]]))
        end
      end)
    end)
  end

  it("keeps its own key out of an answer when the five seconds end", function()
    start()
    beside()
    within(20, function()
      goose()
      vim.rpcnotify(c.job, "nvim_exec_lua", [[vim.schedule(function() _G.text = vim.fn.input("Name: ") end) _G.game():ignore_keys()]], {})
      for _ = 1, 16 do
        vim.rpcnotify(c.job, "nvim_input", "z")
        vim.wait(300)
      end
      vim.wait(1000)
      vim.rpcrequest(c.job, "nvim_input", "duck<CR>")
      vim.wait(300)
      assert.is_false(c.waits_for_key())
      assert.equals("duck", c.lua([[return _G.text]]))
    end)
  end)

  it("does not count keys that a plugin feeds", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
    goose()
    c.lua([[_G.go(_G.s)
      vim.uv.new_timer():start(0, 100, vim.schedule_wrap(function() vim.api.nvim_feedkeys(vim.keycode("<Ignore>"), "n", false) end))]])
    assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
    c.settle(1000)
    c.input("1")
    assert.matches("red", eventually([[return _G.results[1] ]]))
  end)

  it("says that keys are ignored, and does not wait for the mouse to stop", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
    c.lua([[vim.o.mousemoveevent = true]])
    goose()
    c.lua([[_G.go(_G.s)]])
    assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
    c.input("2")
    assert(c.see("Keys are ignored"))
    for i = 1, 30 do
      vim.rpcnotify(c.job, "nvim_input_mouse", "move", "", "", 0, 5, i)
      vim.wait(40)
    end
    assert.is_nil(c.find("Keys are ignored"))
    c.input("1")
    assert.matches("red", eventually([[return _G.results[1] ]]))
  end)

  it("forgets a half-typed d when a question opens", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "ask_user", input = { question = "Which duck?", options = { "red", "blue" } } })
    goose()
    local before = c.lua([[return vim.on_key()]])
    c.input("d")
    assert.equals(before + 1, c.lua([[return vim.on_key()]]))
    for _ = 1, 2 do
      c.lua([[vim.api.nvim_exec_autocmds("User", { pattern = "StrapsBlocked", data = { bufnr = _G.s, kind = "question" } })]])
    end
    c.settle(450)
    assert.equals(before + 1, c.lua([[return vim.on_key()]]))
    c.settle(900)
    assert.equals(before, c.lua([[return vim.on_key()]]))
    c.lua([[_G.go(_G.s)]])
    assert(eventually([[return require("straps.attention").waiting(_G.s)]]))
    c.settle(900)
    c.input("1")
    assert.matches("red", eventually([[return _G.results[1] ]]))
  end)

  it("stops when an autocommand closes its window without WinClosed", function()
    start()
    beside()
    local timers = c.lua([[return _G.timers()]])
    goose()
    c.lua([[
      vim.api.nvim_create_autocmd("User", { pattern = "Close", callback = function() vim.cmd.tabclose() end })
      vim.api.nvim_exec_autocmds("User", { pattern = "Close" })
    ]])
    c.settle(300)
    assert.is_false(c.waits_for_key())
    assert.is_true(c.lua([[return _G.game() == nil]]))
    assert(c.lua([[return _G.timers()]]) <= timers)
    assert.equals("", c.lua([[return vim.v.errmsg]]))
    goose()
    assert.is_true(c.lua([[return _G.game() ~= nil]]))
  end)

  it("leaves the repeat command alone", function()
    start()
    beside()
    c.lua([[
      vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.file))
      vim.o.operatorfunc, _G.mine = "v:lua.mine", function() _G.ran = true end
    ]])
    c.input("g@l")
    c.input("x")
    c.lua([[_G.ran = nil vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.s))]])
    goose()
    for _, keys in ipairs({ "dd", "p", "2dw", "p", "D", "p", "vld", "p", "J", "~", ">", "gUw", "g~w", "gJ", "gqw", "gp", "gI",
      "]p", "gcc", "]<Space>", "vA", "<Esc>", "vgU", "<Esc>", "x", "p" }) do
      c.input(keys)
      c.settle(40)
    end
    c.input("q")
    c.settle(80)
    c.lua([[vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.file)) vim.api.nvim_win_set_cursor(0, { 1, 0 })]])
    local line = c.lua([[return vim.api.nvim_get_current_line()]])
    c.input(".")
    c.settle(80)
    assert.is_false(c.waits_for_key())
    assert.equals(line:sub(2), c.lua([[return vim.api.nvim_get_current_line()]]))
    assert.is_nil(c.lua([[return _G.ran]]))
  end)

  local all = "local garden = {}"
  local motions = { w = "local", ["2w"] = "local garden", fe = "local garde", ["$"] = all, iw = "local", d = all }
  for motion, expected in pairs(motions) do
    it("takes d" .. motion, function()
      start()
      beside()
      goose()
      at("local")
      c.input("d" .. motion)
      c.settle(60)
      assert.equals(expected, c.lua([[
        local letters = {}
        for i, link in ipairs(_G.game().bird.train) do letters[i] = link.letter end
        return require("straps_eyecandy.goose.garden").text(letters)
      ]]))
    end)
  end

  it("leaves when animate is turned off during play", function()
    start()
    beside()
    goose()
    c.lua([[require("straps_eyecandy").setup({ home = false, animate = false })]])
    assert(eventually([[return _G.game() == nil]]))
  end)

  it("opens again in the tick that closed it, and its last message fits on one line", function()
    start()
    beside()
    goose()
    c.lua([[local g = _G.game() g.sunk = { ("a"):rep(150), ("b"):rep(150) } g:leave() vim.cmd.StrapsEgg("goose")]])
    c.settle(200)
    assert.is_false(c.waits_for_key())
    assert.is_true(c.lua([[return _G.game() ~= nil]]))
    assert.equals("", c.lua([[return vim.v.errmsg]]))
    assert(c.see("Your file did not change"))
  end)

  it("stays paused until every chat has its answer", function()
    start()
    beside()
    c.lua(PROVIDER, { name = "bash", input = { command = "true" } })
    c.lua([[_G.other = require("straps.state").new_session()]])
    goose()
    c.lua([[_G.go(_G.s) _G.go(_G.other)]])
    assert(eventually([[return #require("straps.permission_review").entries() == 2]]))
    c.input("gy")
    c.settle(200)
    c.input("y")
    assert(eventually([[return #require("straps.permission_review").entries() == 1]]))
    c.settle(200)
    assert.is_true(c.lua([[return _G.game().paused]]))
  end)

  it("keeps the same garden through a resize and pauses when it no longer fits", function()
    start()
    beside()
    goose()
    local buf = c.lua([[return _G.game().buf]])
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 90, 20)
    assert(c.see("The garden needs 120 columns"))
    vim.rpcrequest(c.job, "nvim_ui_try_resize", 140, 40)
    assert(eventually([[return not _G.game().paused]]))
    assert.equals(buf, c.lua([[return _G.game().buf]]))
    assert.equals("", c.lua([[return vim.v.errmsg]]))
  end)

  for name, keys in pairs({
    q = "q", ZZ = "ZZ", quit = ":q<CR>", tabclose = ":tabclose<CR>", ["tabclose from another tab"] = "gt:tabclose 2<CR>",
    ["tabonly from another tab"] = "gt:tabonly<CR>", bwipeout = ":bwipeout<CR>", bdelete = ":bdelete<CR>", edit = ":edit $MYFILE<CR>",
    ["split and edit"] = ":split<CR><C-w>j:edit $MYFILE<CR>", ["quit after a split"] = ":split<CR><C-w>j:q<CR><C-w>k:q<CR>",
  }) do
    it("leaves nothing behind after " .. name, function()
      start()
      beside()
      vim.rpcrequest(c.job, "nvim_command", ("let $MYFILE = '%s'"):format(file))
      c.settle(400)
      c.lua([[vim.o.operatorfunc = "mine"]])
      local timers = c.lua([[return _G.timers()]])
      goose()
      c.input("dw")
      local buf = c.lua([[return _G.game().buf]])
      c.input(keys)
      assert(eventually([[return _G.game() == nil and not vim.api.nvim_buf_is_valid(...)]], buf), "still open")
      assert(eventually([[return _G.timers() <= ...]], timers), "a timer runs")
      assert.is_false(c.lua([[return (pcall(vim.api.nvim_get_autocmds, { group = "straps_eyecandy_goose" }))]]))
      assert.equals("mine", c.lua([[return vim.o.operatorfunc]]))
      assert.equals(1, c.lua([[return #vim.api.nvim_list_tabpages()]]) - (name:find("edit") and 1 or 0))
      assert.equals("", c.lua([[return vim.v.errmsg]]))
    end)
  end

  it("lets :qa quit", function()
    start()
    c.session()
    goose()
    vim.rpcnotify(c.job, "nvim_input", ":qa!<CR>")
    assert.equals(0, vim.fn.jobwait({ c.job }, 3000)[1])
  end)

  it("explains a snap that misses and a honk that does not carry", function()
    start()
    beside()
    goose()
    c.lua([[local g = _G.game() g.keeper.x, g.keeper.y = 100, 50 vim.api.nvim_win_set_cursor(g.win, { 13, 0 })]])
    c.input("dd")
    assert.matches("no word here", hint())
    c.input("<Space>")
    assert.matches("too far", hint())
    c.lua([[local g = _G.game() g.keeper.x, g.keeper.y = 50, 24 vim.api.nvim_win_set_cursor(g.win, { 13, 60 })]])
    c.input("<Space>")
    assert(c.lua([[return _G.game().keeper.stun ~= nil]]))
  end)

  it("crosses the word off when it sinks", function()
    start()
    beside()
    goose()
    at(c.lua([[return _G.game().word]]))
    c.input("x")
    pond()
    c.input("p")
    assert.is_true(c.lua([[return _G.game().errands[1].id == "pond" and _G.game().errands[1].done ~= nil]]))
  end)

  it("crosses off a honk, a won tug, a word from Cinch's hands, a nap and whole lines, and hides the list", function()
    start()
    beside()
    goose()
    assert(c.see("goose's to-do list"))
    c.input("<Tab>")
    c.settle(100)
    assert.is_nil(c.find("goose's to-do list"))
    c.lua([[
      local g = _G.game()
      g.timer:stop()
      g.errands = vim.deepcopy(require("straps_eyecandy.goose.script").errands)
      _G.crossed = function(id) return vim.iter(g.errands):any(function(errand) return errand.id == id and errand.done ~= nil end) end
      _G.calm = function(x, y)
        local k = g.keeper
        k.x, k.y, k.wait, k.job, k.stun, k.mood, k.carry, k.hop, k.tumble = x, y, 999, nil, nil, nil, nil, 0, 0
      end
      _G.calm(24, 18)
    ]])
    put(8, 25)
    c.input("<Space>")
    assert.is_true(c.lua([[return _G.crossed("honk")]]))
    c.lua([[local g = _G.game() _G.calm(24, 18) local word = { g.garden.letters[1] } g.garden:take(word) g.keeper.carry = word
      local held = { g.garden.letters[1] } g.garden:take(held) g.bird:grab(held)]])
    c.input("x")
    assert.matches("beak full", hint())
    assert.is_true(c.lua([[return #_G.game().keeper.carry == 1 and not _G.crossed("hands")]]))
    c.lua([[local g = _G.game() g.garden:restore(g.bird:release())]])
    c.input("x")
    assert.is_true(c.lua([[return _G.crossed("hands") and not _G.crossed("tug")]]))
    c.lua([[local g = _G.game() _G.calm(24, 18) g.keeper.wait, g.keeper.job, g.pulls = 0, { kind = "tug" }, 9 g:frame()]])
    assert.is_true(c.lua([[return _G.crossed("tug") and not _G.crossed("nap")]]))
    c.input("p")
    c.lua([[local g = _G.game() _G.calm(24, 50) g:frame() g.bird.still = 419 g:frame() g:frame()]])
    assert.is_true(c.lua([[return _G.crossed("nap") and not _G.crossed("line")]]))
    put(7, 15)
    c.input("5dd")
    c.settle(60)
    assert.is_true(c.lua([[return _G.crossed("line")]]))
  end)

  it("brings the sign before the words when the list is done, and sits down when the sign sinks", function()
    start()
    beside()
    goose()
    at("garden")
    c.input("x")
    c.input("G")
    c.input("p")
    c.lua([[
      local g = _G.game()
      g.timer:stop()
      _G.crossed = function(id) return vim.iter(g.errands):any(function(errand) return errand.id == id and errand.done ~= nil end) end
      _G.play = function(frames, finished)
        for at = 1, frames do
          g:frame()
          if finished() then return at end
        end
      end
      for _, errand in ipairs(g.errands) do g:done(errand.id) end
    ]])
    assert(c.lua([[local g = _G.game() return _G.play(600, function() return g.keeper.sign == "planted" end)]]))
    assert.equals(1, c.lua([[return #_G.game().garden.groups]]))
    c.lua([[local g = _G.game() vim.api.nvim_win_set_cursor(g.win, { g.keeper.sign_r + 1, g.keeper.sign_c })]])
    c.input("x")
    assert.is_true(c.lua([[return _G.crossed("sign") and not _G.crossed("sink")]]))
    pond()
    c.input("p")
    assert.is_true(c.lua([[return _G.crossed("sink")]]))
    assert(c.lua([[
      local g, fed = _G.game(), false
      return _G.play(3000, function()
        fed = fed or #g.crumbs > 0
        return fed and g.keeper.sitting and g.keeper.peace == #g.script.peace and g.keeper:pose():find("%-") ~= nil
      end)
    ]]))
    c.lua([[_G.game().note = nil]])
    c.input("<Space>")
    assert.is_nil(hint())
  end)

  it("writes a new list on another visit", function()
    start()
    beside()
    local lists = {}
    for _ = 1, 8 do
      goose()
      lists[c.lua([[return vim.iter(_G.game().errands):map(function(e) return e.id end):join("|")]])] = true
      c.input("q")
      c.settle(60)
    end
    assert(vim.tbl_count(lists) > 2, vim.inspect(lists))
  end)

  it("opens on a long file with a long line and keeps the colors after :colorscheme", function()
    start()
    local long = {}
    for i = 1, 100000 do long[i] = "local value_" .. i .. " = " .. i end
    long[2] = ("x"):rep(2000000)
    beside(long)
    c.lua([[local t = vim.uv.hrtime() vim.cmd.StrapsEgg("goose") _G.took = (vim.uv.hrtime() - t) / 1e6]])
    c.settle(300)
    assert(c.lua([[return _G.took]]) < 1000, c.lua([[return _G.took]]))
    c.lua([[vim.cmd.colorscheme("habamax")]])
    c.settle(200)
    c.lua([[vim.cmd.colorscheme("habamax")]])
    c.settle(200)
    local bare = c.lua([[
      local g = _G.game()
      local ns = vim.api.nvim_create_namespace("straps_eyecandy_goose")
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(g.buf, ns, 0, -1, { details = true })) do
        for _, chunk in ipairs(mark[4].virt_text) do
          if next(vim.api.nvim_get_hl(0, { name = chunk[2] })) == nil then return chunk[2] end
        end
      end
    ]])
    assert.is_nil(bare)
  end)
end)
