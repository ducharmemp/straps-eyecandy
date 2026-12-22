local M = {}

M.defaults = {
  headers = true, colors = true, statusline = true, keys = true, home = true, animate = true,
  tree = true, tabline = true, agents = true, critter = false, compaction = true, rope = true,
}
M.values = vim.deepcopy(M.defaults)

function M.apply(opts)
  assert(opts == nil or type(opts) == "table", "straps_eyecandy: setup options must be a table")
  for key, value in pairs(opts or {}) do
    assert(M.defaults[key] ~= nil, "straps_eyecandy: unknown option " .. tostring(key))
    assert(type(value) == "boolean", "straps_eyecandy: " .. key .. " must be true or false")
  end
  M.values = vim.tbl_extend("force", M.defaults, opts or {})
  return M.values
end

return M
