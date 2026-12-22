local highlights = require("straps_eyecandy.highlights")
local M = { MIN = 3, MAX = 8, TAIL_BYTES = 65536, SMALLEST = 32768 }
local WOVEN = { "═", "─", "╪", "┼", "╬", "╫" }
local kinds = { "You", "Cinch", "Notice" }
local DRAFT, RUN_ERROR = "%%[straps:draft]%%", "straps: run error:"
local ends = {
  answered = { "⟧", "StrapsEyecandyEndOk" }, failed = { "╳", "StrapsEyecandyFail" }, notice = { "╌", "StrapsEyecandyMuted" },
  open = { "◆", "StrapsEyecandyWait" }, unanswered = { "…", "StrapsEyecandyMuted" },
}

function M.weave(path)
  local digest, cells = vim.fn.sha256(path), {}
  for i = 1, 4 do cells[i] = WOVEN[tonumber(digest:sub(i * 2 - 1, i * 2), 16) % #WOVEN + 1] end
  return cells, kinds[tonumber(digest:sub(9, 10), 16) % #kinds + 1]
end

local function read_tail(path)
  local file = io.open(path, "rb")
  if not file then return end
  local size = file:seek("end")
  local from = math.max(0, size - M.TAIL_BYTES)
  file:seek("set", from)
  local text = file:read("*a") or ""
  file:close()
  return from > 0 and (text:match("\n(.*)$") or "") or text, size
end

local function blocks_of(text)
  local match, blocks = require("straps.state").match_marker, {}
  for _, line in ipairs(vim.split(text, "\n", { plain = true })) do
    if line == DRAFT then break end
    local kind, attrs, rest = match(line)
    if kind then blocks[#blocks + 1] = { kind = kind, attrs = attrs or {}, lines = { rest } }
    elseif blocks[#blocks] then table.insert(blocks[#blocks].lines, line) end
  end
  return blocks
end

function M.ending(text)
  local blocks = blocks_of(text)
  for i = #blocks, 1, -1 do
    local block = blocks[i]
    local body = vim.trim(table.concat(block.lines, "\n"))
    if block.kind == "tool_use" then return "open" end
    if block.kind == "tool_result" then
      return require("straps_eyecandy.session").failed(block.attrs) and "failed" or nil
    end
    if block.kind == "assistant" and body ~= "" then return vim.startswith(body, RUN_ERROR) and "failed" or "answered" end
    if block.kind == "user" and body ~= "" then return require("straps.state").notice_of(body) and "notice" or "unanswered" end
    if block.kind ~= "user" then return end
  end
end

function M.length(size)
  return math.max(M.MIN, math.min(M.MAX, M.MIN + math.floor(math.log(math.max(1, size / M.SMALLEST)) / math.log(2))))
end

function M.strap(path)
  local text, size = read_tail(path)
  if not text then return {} end
  local cells, kind = M.weave(path)
  local mark = ends[M.ending(text)]
  local length = M.length(size)
  local chunks = {}
  for i = 1, mark and length - 1 or length do
    chunks[i] = { cells[(i - 1) % #cells + 1], highlights.gradient(kind, math.floor((i - 1) * highlights.STEPS / length) + 1) }
  end
  if mark then chunks[#chunks + 1] = mark end
  return chunks
end

return M
