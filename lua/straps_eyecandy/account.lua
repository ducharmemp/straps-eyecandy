local M = {}
local names = { anthropic = "Anthropic", openai = "OpenAI", llamacpp = "llama.cpp", claudecode = "Claude Code" }
local details = {
  missing = "needed to chat",
  broken = "not working · :checkhealth straps",
  ready = "%s · ready",
  no_key_needed = "%s · no key needed",
  cli = "%s · sign in outside Straps",
}
local read_by = {
  anthropic = { "anthropic_messages" },
  openai = { "openai_oauth_credential", "openai_codex_credential", "openai_codex_request" },
  llamacpp = { "anthropic_messages" },
}

local function config()
  return require("straps").config
end

local function built_in(provider)
  local registry = require("straps.registry")
  local slot = require("straps.provider").provider_slot(provider)
  if not registry.is_default("fn.provider_" .. provider) then return false end
  if slot.cli then return true end
  if not (registry.is_default(slot.key_fn) and registry.is_default("fn.api_key_store")) then return false end
  for _, name in ipairs(read_by[provider]) do
    if not registry.is_default("fn." .. name) then return false end
  end
  return true
end

local function holds_credential(provider)
  local registry = require("straps.registry")
  local reads = { { "fn.api_key_store", provider } }
  if provider == "openai" then vim.list_extend(reads, { { "fn.openai_oauth_credential" }, { "fn.openai_codex_credential" } }) end
  for _, read in ipairs(reads) do
    local ok, value, path = pcall(registry.call, read[1], read[2])
    if not ok or value then return true end
    local code = path and select(3, vim.uv.fs_stat(path))
    if code and code ~= "ENOENT" then return true end
  end
  return false
end

local function state_of(provider)
  local providers = require("straps.provider")
  local slot = providers.provider_slot(provider)
  if slot.cli then return "cli" end
  local base = providers.base_url(provider, config())
  if not base then return "broken" end
  if not slot.key_required then return "no_key_needed" end
  local ok, key = pcall(require("straps.registry").call, slot.key_fn, { base_url = base, refresh = false })
  if ok and providers.clean_key(key) then return "ready" end
  return (ok or holds_credential(provider)) and "broken" or "missing"
end

function M.status()
  local registry = require("straps.registry")
  local providers = require("straps.provider")
  if not (registry.is_default("fn.provider") and registry.is_default("fn.provider_pref")) then return { state = "unknown" } end
  local provider, _, unreadable = providers.resolve_provider(nil, config())
  if unreadable then return { state = "broken" } end
  local slot = providers.provider_slot(provider)
  if not registry.get("fn.provider_" .. provider) or (not slot.cli and not registry.get(slot.key_fn)) then return { state = "broken" } end
  if not built_in(provider) then return { state = "unknown" } end
  return { provider = provider, state = state_of(provider) }
end

function M.needs_sign_in(status)
  return status.state == "missing" or status.state == "broken"
end

function M.detail(status)
  return (details[status.state] or ""):format(names[status.provider or ""] or "")
end

local function use(provider)
  if require("straps.provider").resolve_provider(nil, config()) == provider then return end
  require("straps.ui").set_provider(provider, { quiet = true })
end

local last_choice, last_used = 0, 0

local function use_after(provider)
  last_choice = last_choice + 1
  local choice = last_choice
  return function()
    if choice < last_used then return end
    last_used = choice
    use(provider)
  end
end

local function log_in(...)
  local args = { ... }
  require("straps.ui").login(args, { on_stored = use_after(args[1]) })
end

local function pick_model(provider)
  local activate = use_after(provider)
  require("straps.ui").pick_model({ provider = provider, on_picked = function()
    activate()
    require("straps_eyecandy.home").refresh()
  end })
end
local function choices()
  local providers = require("straps.provider")
  local out = {}
  local openai = require("straps.registry").get("fn.openai_oauth_login") ~= nil
  if openai then
    out[#out + 1] = { text = "ChatGPT subscription", run = function() log_in("openai") end }
  end
  out[#out + 1] = { text = "Anthropic API key", run = function() log_in("anthropic", "key") end }
  if openai then
    out[#out + 1] = { text = "OpenAI API key", run = function() log_in("openai", "key") end }
  end
  out[#out + 1] = { text = "Claude Code", run = function() pick_model("claudecode") end }
  local base = providers.base_url("llamacpp", config())
  out[#out + 1] = { text = "llama.cpp server you run" .. (base and " at " .. providers.redact_url(base) or ""),
    run = function() pick_model("llamacpp") end }
  return out
end

function M.sign_in()
  require("straps.ui").pick(choices(), {
    prompt = "Sign in with",
    format_item = function(choice) return choice.text end,
  }, function(choice)
    if choice then choice.run() end
  end)
end

return M
