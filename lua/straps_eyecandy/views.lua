local M = {}

local function layout()
  local loaded = package.loaded["straps_layout"]
  if type(loaded) == "table" and loaded.active and loaded.active() then return loaded end
end

function M.active()
  return layout() ~= nil
end

function M.register(lookup)
  local plugin = layout()
  if plugin then plugin.register_pane_lookup(lookup) end
end

function M.count(lanes)
  local out = { lanes = {}, total = 0, elsewhere = 0 }
  local plugin = layout()
  if not plugin then return out end
  for _, lane in ipairs(lanes) do out.lanes[lane.buf] = 0 end
  for _, view in ipairs(plugin.list()) do
    local here = view.session and out.lanes[view.session]
    if not view.seen and here then
      out.lanes[view.session] = here + 1
      out.total = out.total + 1
    elseif not view.seen then
      out.elsewhere = out.elsewhere + 1
    end
  end
  return out
end

function M.open_oldest(session)
  local plugin = layout()
  local found = false
  for _, view in ipairs(plugin and plugin.list() or {}) do
    if not view.seen and (session == nil or view.session == session) then
      found = true
      local _, why = plugin.open(view.id, { tab = true })
      if why ~= "missing" then return true end
    end
  end
  return found
end

return M
