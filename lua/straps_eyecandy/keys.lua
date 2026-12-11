local config = require("straps_eyecandy.config")
local session = require("straps_eyecandy.session")
local M = {}
local api = vim.api
local mapped = {}
local groups = {}
local moving = {}
local positions = {}
local paste, listening
local travel = {}
for _, lhs in ipairs({ "<Up>", "<Down>", "<Left>", "<Right>", "<PageUp>", "<PageDown>", "<Home>", "<End>", "<S-Up>", "<S-Down>",
  "<C-Home>", "<C-End>", "<Esc>", "<C-c>", "<F2>", "<C-s>", "<ScrollWheelUp>", "<ScrollWheelDown>", "<LeftMouse>", "<LeftRelease>" }) do
  travel[api.nvim_replace_termcodes(lhs, true, true, true)] = true
end
local MENU = "straps: open the menu"

function M.installed(buf, mode, lhs)
  return (mapped[buf] or {})[mode .. lhs] == true
end

local function free(buf, mode, lhs)
  local info = api.nvim_buf_call(buf, function() return vim.fn.maparg(lhs, mode, false, true) end)
  if next(info) == nil then return true end
  local desc = info.desc or ""
  return info.buffer ~= 1 and (desc == MENU or desc == "vim.lsp.buf.signature_help()" or desc:match("^:help i_.*%-default$") ~= nil)
end

local function add(buf, mode, lhs, rhs, desc, opts)
  mapped[buf] = mapped[buf] or {}
  if mapped[buf][mode .. lhs] or not free(buf, mode, lhs) then return end
  vim.keymap.set(mode, lhs, rhs, vim.tbl_extend("force", { buffer = buf, desc = "straps: " .. desc }, opts or {}))
  mapped[buf][mode .. lhs] = true
end

local function draft_row(buf)
  return require("straps.state").draft_row(buf)
end

function M.in_history(buf)
  if vim.b[buf].straps_eyecandy_edit_history or api.nvim_get_current_buf() ~= buf then return false end
  local row = draft_row(buf)
  return row ~= nil and api.nvim_win_get_cursor(0)[1] <= row + 1
end

function M.toggle_history(buf)
  local on = not vim.b[buf].straps_eyecandy_edit_history
  vim.b[buf].straps_eyecandy_edit_history = on
  vim.notify(on and "straps: you can now edit old messages" or "straps: typing goes to your message again", vim.log.levels.INFO)
end

function M.open_menu()
  if api.nvim_get_mode().mode == "n" then return require("straps_eyecandy.menu").open() end
  vim.cmd.stopinsert()
  vim.schedule(function() require("straps_eyecandy.menu").open() end)
end

local function send()
  vim.cmd.stopinsert()
  vim.cmd("StrapsSend")
end

local function remember(buf)
  local row = draft_row(buf)
  if not row or M.in_history(buf) then return end
  local at = api.nvim_win_get_cursor(0)
  positions[buf] = { at[1] - row, at[2] }
end

function M.return_to_message(buf)
  local row = draft_row(buf)
  if not row then return end
  local last = api.nvim_buf_line_count(buf)
  local saved = positions[buf]
  local lnum = saved and math.min(last, row + saved[1]) or last
  if lnum <= row + 1 then return end
  local length = #api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1]
  api.nvim_win_set_cursor(0, { lnum, saved and math.min(saved[2], length) or length })
end

local function undo(buf)
  local state = require("straps.state")
  local function size()
    return #table.concat(state.transcript_lines(buf), "\n")
  end
  local view, before = vim.fn.winsaveview(), size()
  local at = vim.fn.undotree(buf).seq_cur
  vim.cmd("silent! undo")
  if vim.b[buf].straps_eyecandy_edit_history or size() >= before then return end
  vim.cmd("silent! undo " .. at)
  vim.fn.winrestview(view)
  vim.notify("straps: nothing left to undo in your message", vim.log.levels.INFO)
end

local function guard_key(buf, lhs, native, erases)
  add(buf, "i", lhs, function()
    if M.in_history(buf) then
      return ("<Cmd>lua require('straps_eyecandy.keys').return_to_message(%d)<CR>"):format(buf) .. (erases and "" or native)
    end
    local row = draft_row(buf)
    local at = api.nvim_win_get_cursor(0)
    if erases and row and at[1] == row + 2 and at[2] == 0 and not vim.b[buf].straps_eyecandy_edit_history then return "" end
    return native
  end, "type in your message (" .. lhs:gsub("[<>]", "") .. ")", { expr = true })
end

local function guard(buf)
  if groups[buf] then return end
  local group = api.nvim_create_augroup("StrapsEyecandyGuard" .. buf, { clear = true })
  groups[buf] = group
  api.nvim_create_autocmd("InsertEnter", { group = group, buffer = buf, callback = function()
    if not M.in_history(buf) then return end
    vim.v.char = "x"
    moving[buf] = true
    positions[buf] = nil
    M.return_to_message(buf)
    vim.schedule(function()
      if moving[buf] and api.nvim_get_current_buf() == buf and api.nvim_get_mode().mode:sub(1, 1) == "i" then M.return_to_message(buf) end
      moving[buf] = nil
    end)
  end })
  api.nvim_create_autocmd("InsertCharPre", { group = group, buffer = buf, callback = function()
    if moving[buf] or M.in_history(buf) then
      moving[buf] = nil
      M.return_to_message(buf)
    end
  end })
  api.nvim_create_autocmd({ "CursorMovedI", "TextChangedI" }, { group = group, buffer = buf, callback = function()
    if not moving[buf] then remember(buf) end
  end })
  api.nvim_create_autocmd("InsertLeave", { group = group, buffer = buf, callback = function() positions[buf] = nil end })
  api.nvim_create_autocmd("BufWipeout", { group = group, buffer = buf, callback = function()
    mapped[buf], groups[buf], moving[buf], positions[buf] = nil, nil, nil, nil
    pcall(api.nvim_del_augroup_by_id, group)
  end })
end

local function guard_mapped_keys()
  if listening then return end
  listening = vim.on_key(function(_, typed)
    local buf = api.nvim_get_current_buf()
    if not groups[buf] or not typed or typed == "" or travel[typed] then return end
    if api.nvim_get_mode().mode ~= "i" or not M.in_history(buf) then return end
    local lhs = vim.fn.keytrans(typed)
    if M.installed(buf, "i", lhs) or vim.fn.maparg(lhs, "i") == "" and vim.tbl_isempty(vim.fn.maparg(lhs, "i", false, true)) then return end
    M.return_to_message(buf)
  end)
end

local function guard_paste()
  if paste then return end
  paste = vim.paste
  vim.paste = function(lines, phase)
    local buf = api.nvim_get_current_buf()
    if groups[buf] and phase <= 1 and api.nvim_get_mode().mode:sub(1, 1) == "i" and M.in_history(buf) then M.return_to_message(buf) end
    return paste(lines, phase)
  end
end

function M.attach(buf)
  if not config.values.keys or not session.is(buf) then return end
  add(buf, "i", "<C-s>", send, "send your message")
  add(buf, "n", "<C-s>", send, "send your message")
  add(buf, "i", "<F2>", M.open_menu, "open the menu")
  add(buf, "n", "<F2>", M.open_menu, "open the menu")
  add(buf, "n", "u", function() undo(buf) end, "undo in your message")
  for _, lhs in ipairs({ "i", "a", "o", "I", "A", "O" }) do
    add(buf, "n", lhs, function()
      if not M.in_history(buf) then return lhs end
      return ("<Cmd>lua require('straps_eyecandy.session').to_draft(%d)<CR>"):format(buf)
    end, "type in your message (" .. lhs .. ")", { expr = true })
  end
  for _, lhs in ipairs({ "<2-LeftMouse>", "<3-LeftMouse>", "<4-LeftMouse>" }) do
    add(buf, "i", lhs, "<LeftMouse>", "click while typing (" .. lhs:gsub("[<>]", "") .. ")")
  end
  add(buf, "i", "<LeftDrag>", "<Nop>", "ignore dragging while typing")
  for _, lhs in ipairs({ "<BS>", "<C-h>" }) do guard_key(buf, lhs, lhs, true) end
  guard_key(buf, "<C-w>", "<C-g>u<C-w>", true)
  guard_key(buf, "<C-u>", "<C-g>u<C-u>", true)
  for _, lhs in ipairs({ "<CR>", "<C-j>", "<Del>", "<C-r>", "<C-t>", "<C-d>", "<C-v>", "<C-k>", "<C-a>", "<C-y>", "<C-e>" }) do
    guard_key(buf, lhs, lhs, false)
  end
  guard(buf)
end

local function detach()
  for buf, maps in pairs(mapped) do
    for key in pairs(maps) do pcall(vim.keymap.del, key:sub(1, 1), key:sub(2), { buffer = buf }) end
  end
  for _, group in pairs(groups) do pcall(api.nvim_del_augroup_by_id, group) end
  mapped, groups, moving, positions = {}, {}, {}, {}
  if vim.fn.maparg("<F2>", "n", false, true).desc == MENU then pcall(vim.keymap.del, "n", "<F2>") end
end

function M.setup()
  if not config.values.keys then return detach() end
  guard_paste()
  guard_mapped_keys()
  if vim.fn.maparg("<F2>", "n") == "" then vim.keymap.set("n", "<F2>", M.open_menu, { desc = MENU }) end
end

return M
