local config = require("straps_eyecandy.config")
local M = {}
local api = vim.api
local applied = {}

M.STEPS = 8
M.FILL_CONTRAST = 1.5

local gradients = {
  You = { { "Function", "DiagnosticInfo" }, { "Special", "String", "DiagnosticOk" }, "StrapsRoleUser" },
  Cinch = { { "Keyword", "DiagnosticWarn" }, { "Constant", "DiagnosticError" }, "StrapsRoleAgent" },
  Notice = { { "Identifier", "DiagnosticHint" }, { "Type", "DiagnosticInfo" }, "StrapsRoleNotice" },
  System = { { "Comment" }, { "Comment" }, "StrapsRoleSystem" },
  Heat = { { "DiagnosticWarn" }, { "DiagnosticError" }, "DiagnosticError" },
}
local families = {
  Read = "Function", Edit = "String", Delete = "DiagnosticError", Run = "Constant", Web = "Special", Agent = "Keyword",
}
local labels = {
  Typing = { "String", "DiagnosticOk" }, Commands = { "Function", "DiagnosticInfo" },
  Working = { "Keyword", "DiagnosticHint" }, Needs = { "DiagnosticWarn" },
}
local links = {
  Button = "PmenuSel", Text = "StatusLine", Key = "Special", Muted = "Comment", MarkText = "Special",
  MenuTalk = "Function", MenuLook = "Keyword", MenuChange = "String", MenuLearn = "Constant",
}

local bar = { Mark = "Special", GaugeOk = "DiagnosticOk", GaugeWarn = "DiagnosticWarn", GaugeFull = "DiagnosticError" }
local hues = {
  Fail = { "DiagnosticError" }, Wait = { "DiagnosticWarn" }, EndOk = { "DiagnosticOk" }, WorkingFg = labels.Working,
  GaugeOkFg = { "DiagnosticOk" }, GaugeWarnFg = { "DiagnosticWarn" }, GaugeFullFg = { "DiagnosticError" },
}
local lane_sources = { "Cinch1", "You1", "Notice1", "Cinch8", "You8", "Notice8", "Cinch4", "You4", "Notice4" }
local tab_states = { "WorkingFg", "EndOk", "Fail", "Muted" }
local lanes = { "StrapsEyecandyCinch1" }

local tools = {
  Read = { "read_file", "read_node", "read_symbol", "grep", "glob", "tree", "path_info", "symbols", "workspace_symbols",
    "definition", "references", "hover", "diagnostics", "diagnostic_at", "diagnostic_next", "node_at", "help_search",
    "lsp_status", "tree_sitter_status", "context_retrieve", "registry_get", "registry_list", "skill" },
  Edit = { "write_file", "edit_file", "patch_file", "bulk_replace", "rename_symbol", "format", "code_action",
    "fix_diagnostic", "move_file", "move_files", "undo_edit" },
  Delete = { "delete_file", "delete_files" },
  Run = { "bash", "eval_lua", "run_in_terminal", "run_quickfix" },
  Web = { "fetch_url" },
  Agent = { "spawn", "spawn_wait", "send_message", "watch_agent", "unwatch_agent", "agents" },
}
local family_of = {}
for family, names in pairs(tools) do
  for _, name in ipairs(names) do family_of[name] = family end
end

local function color(group)
  return api.nvim_get_hl(0, { name = group, link = false }).fg
end

local function pick(candidates, taken)
  local plain = color("Normal")
  for _, group in ipairs(candidates) do
    local hue = color(group)
    if hue and hue ~= plain and hue ~= taken then return hue, group end
  end
  return color(candidates[1]), candidates[1]
end

function M.channels(value)
  return math.floor(value / 65536), math.floor(value / 256) % 256, value % 256
end

local function mix(from, to, t)
  local r1, g1, b1 = M.channels(from)
  local r2, g2, b2 = M.channels(to)
  local function lerp(a, b) return math.floor(a + (b - a) * t + 0.5) end
  return lerp(r1, r2) * 65536 + lerp(g1, g2) * 256 + lerp(b1, b2)
end

local function luminance(value)
  local function linear(c)
    c = c / 255
    return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
  end
  local r, g, b = M.channels(value)
  return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
end

function M.contrast(a, b)
  local x, y = luminance(a), luminance(b)
  if x < y then x, y = y, x end
  return (x + 0.05) / (y + 0.05)
end

local function readable(bg)
  return M.contrast(0x000000, bg) >= M.contrast(0xffffff, bg) and 0x000000 or 0xffffff
end

local function line_bg(base)
  local line = api.nvim_get_hl(0, { name = base, link = false })
  if line.reverse then return line.fg or color("Normal") end
  return line.bg
end

local function on_line(group, base, glyph)
  local line = api.nvim_get_hl(0, { name = base, link = false })
  local fg, bg = line.fg, line.bg
  if line.reverse then fg, bg = bg or color("Normal"), fg or color("Normal") end
  local hue = color(group)
  if not vim.o.termguicolors or not bg or not hue then return { link = group } end
  if glyph then
    local toward = readable(bg)
    for step = 0, 10 do
      local tried = mix(hue, toward, step / 10)
      if M.contrast(tried, bg) >= 3 then return { fg = tried, bg = bg } end
    end
    return { fg = toward, bg = bg }
  end
  if M.contrast(hue, bg) < 4.5 then hue = (fg and M.contrast(fg, bg) >= 4.5) and fg or readable(bg) end
  return { fg = hue, bg = bg }
end

local function vivid(hue)
  local r, g, b = M.channels(hue)
  local most = math.max(r, g, b)
  local function widen(c) return math.max(0, most - (most - c) * 2) end
  return widen(r) * 65536 + widen(g) * 256 + widen(b)
end

local function legible(hue)
  local normal = api.nvim_get_hl(0, { name = "Normal", link = false })
  local bg = normal.bg or vim.o.background == "light" and 0xffffff or 0x000000
  local fg = normal.fg or readable(bg)
  for step = 0, 10 do
    local tried = mix(hue, fg, step / 10)
    if M.contrast(tried, bg) >= 3 then return tried end
  end
  return fg
end

local function set(name, spec)
  local current = api.nvim_get_hl(0, { name = name })
  if next(current) ~= nil and not vim.deep_equal(current, applied[name]) then return end
  api.nvim_set_hl(0, name, spec)
  applied[name] = api.nvim_get_hl(0, { name = name })
end

function M.gradient(kind, step)
  return "StrapsEyecandy" .. kind .. step
end

function M.strands()
  if not config.values.colors then return { M.gradient("Cinch", 1) } end
  local out, seen = {}, {}
  for _, group in ipairs({ "ToolRead", "ToolEdit", "ToolAgent", "ToolRun", "ToolWeb", "ToolDelete", "You1", "Notice1" }) do
    local name = "StrapsEyecandy" .. group
    local hue = color(name) or "none"
    if not seen[hue] then
      seen[hue] = true
      out[#out + 1] = name
    end
  end
  return out
end

function M.family(name)
  return family_of[name]
end

function M.tool(name)
  return config.values.colors and family_of[name] and "StrapsEyecandyTool" .. family_of[name] or nil
end

local function tab_wait()
  local fill, bg = api.nvim_get_hl(0, { name = "StrapsEyecandyNeeds", link = false }).bg, line_bg("TabLine")
  if not vim.o.termguicolors or not fill or not bg or M.contrast(fill, bg) >= M.FILL_CONTRAST then
    return { link = "StrapsEyecandyNeeds" }
  end
  return vim.tbl_extend("force", on_line("StrapsEyecandyWait", "TabLine", true), { bold = true })
end

function M.apply()
  local rich = config.values.colors
  for kind, pair in pairs(gradients) do
    local from, source = pick(pair[1])
    local to = pick(pair[2], from)
    local heat = kind == "Heat"
    if heat and to then to = vivid(to) end
    for step = 1, M.STEPS do
      if rich and vim.o.termguicolors and from and to then
        set(M.gradient(kind, step), { fg = legible(mix(from, to, (step - 1) / (M.STEPS - 1))), bold = heat or nil })
      else
        set(M.gradient(kind, step), { link = rich and source or pair[3] })
      end
    end
  end
  for family, source in pairs(families) do set("StrapsEyecandyTool" .. family, { link = source }) end
  for label, candidates in pairs(labels) do
    local hue = pick(candidates)
    if not rich then
      set("StrapsEyecandy" .. label, { link = "StatusLine" })
    elseif vim.o.termguicolors and hue then
      set("StrapsEyecandy" .. label, { bg = hue, fg = readable(hue), bold = true })
    else
      set("StrapsEyecandy" .. label, { reverse = true, bold = true, cterm = { reverse = true, bold = true } })
    end
  end
  for name, source in pairs(bar) do set("StrapsEyecandy" .. name, on_line(source, "StatusLine")) end
  for name, target in pairs(links) do set("StrapsEyecandy" .. name, { link = target }) end
  local taken = {}
  for name, candidates in pairs(hues) do
    local hue, source = pick(candidates)
    if vim.o.termguicolors and hue then hue = legible(hue) end
    set("StrapsEyecandy" .. name, (vim.o.termguicolors and hue) and { fg = hue } or { link = source })
    if hue and (name == "Fail" or name == "Wait" or name == "EndOk" or name == "WorkingFg") then taken[hue] = true end
  end
  for _, name in ipairs(tab_states) do set("StrapsEyecandyTab" .. name, on_line("StrapsEyecandy" .. name, "TabLine", true)) end
  set("StrapsEyecandyTabWait", tab_wait())
  lanes = {}
  local seen = {}
  for i, source in ipairs(lane_sources) do
    local name = "StrapsEyecandyLane" .. i
    set(name, { link = "StrapsEyecandy" .. source })
    local hue = color(name)
    if rich and hue and not seen[hue] and not taken[hue] then
      seen[hue] = true
      lanes[#lanes + 1] = name
    end
  end
  if #lanes == 0 then lanes = { "StrapsEyecandyCinch1" } end
end

function M.lane(index)
  return lanes[(index - 1) % #lanes + 1]
end

function M.strap(kind, width, char, first)
  local chunks = {}
  local total = first and first.total or width
  local offset = first and first.offset or 0
  for cell = 0, width - 1 do
    local step = math.min(M.STEPS, math.floor((offset + cell) * M.STEPS / math.max(1, total)) + 1)
    local group = M.gradient(kind, step)
    local last = chunks[#chunks]
    if last and last[2] == group then last[1] = last[1] .. char else chunks[#chunks + 1] = { char, group } end
  end
  return chunks
end

function M.setup()
  M.apply()
  local group = api.nvim_create_augroup("StrapsEyecandyColors", { clear = true })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = function()
    M.apply()
    vim.schedule(M.apply)
  end })
  api.nvim_create_autocmd("OptionSet", { group = group, pattern = { "termguicolors", "background" }, callback = M.apply })
end

return M
