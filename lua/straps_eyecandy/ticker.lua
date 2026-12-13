local config = require("straps_eyecandy.config")

local function new(interval)
  local ticker = { INTERVAL = interval }
  local subscribers = {}
  local timer

  function ticker.subscribe(name, step)
    subscribers[name] = step
  end

  function ticker.running()
    return timer ~= nil
  end

  local function stop()
    if not timer then return end
    timer:stop()
    timer:close()
    timer = nil
  end

  function ticker.step()
    local more = false
    require("straps_eyecandy.session").within_frame(function()
      for _, step in pairs(subscribers) do
        local ok, wants = pcall(step)
        more = (ok and wants == true) or more
      end
    end)
    if not more or not config.values.animate then stop() end
  end

  function ticker.wake()
    if timer or not config.values.animate then return end
    timer = vim.uv.new_timer()
    timer:start(interval, interval, vim.schedule_wrap(function()
      if timer then ticker.step() end
    end))
  end

  return ticker
end

local M = new(120)
M.smooth = new(33)
return M
