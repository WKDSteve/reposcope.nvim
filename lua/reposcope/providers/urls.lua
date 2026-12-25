---@module 'reposcope.providers.urls'
---@brief The one place that knows the host of each provider, and which host may see its token.
---@description
--- Every provider URL (search API, README raw and API, clone archive, the
--- html page opened in a browser) is built from the bases answered here, so a
--- single override moves a provider to another host -- a GitHub Enterprise or
--- self-hosted GitLab/Forgejo instance, or a local fake server in a spec.
---
--- An override is the `base_url` of `providers.<name>` in `setup()` or the
--- environment variable `REPOSCOPE_<NAME>_BASE_URL` (option first). A single
--- override replaces the api, raw and html host of that provider together;
--- the path of the forge's API (`/api/v3`, `/api/v4`, `/api/v1`) is appended
--- here. With neither set the public hosts below apply.
---
--- **Tokens stay with the public host.** The configured token was issued for
--- github.com, gitlab.com or codeberg.org; `may_send_token` answers false for
--- every other address until `providers.<name>.send_token = true` says so, and
--- then only over https and only for the `base_url` that stands beside it in
--- `setup()`.
---
--- **An unusable override never falls back to the public host**: the search
--- text meant for a private instance would go to a stranger. The bases are
--- empty then, and the HTTP client reports `problem()` instead of a request.

local M = {}

---@class ProviderHosts
---@field api string
---@field raw string
---@field html string

---@class ProviderOverride
---@field base string The normalized base URL
---@field from_setup boolean True for `base_url` of `setup()`, false for the environment variable
---@field send_token boolean `send_token` of `setup()`

---@type table<string, ProviderHosts>
local PUBLIC = {
  github = {
    api = "https://api.github.com",
    raw = "https://raw.githubusercontent.com",
    html = "https://github.com",
  },
  gitlab = { api = "https://gitlab.com/api/v4", raw = "https://gitlab.com", html = "https://gitlab.com" },
  codeberg = { api = "https://codeberg.org/api/v1", raw = "https://codeberg.org", html = "https://codeberg.org" },
}

-- Appended to an overridden base to reach the API, and the raw files, of that forge.
local API_PREFIX = { github = "/api/v3", gitlab = "/api/v4", codeberg = "/api/v1" }
local RAW_PREFIX = { github = "/raw", gitlab = "", codeberg = "" }

---The providers that have a host, sorted.
---@type string[]
M.NAMES = { "codeberg", "github", "gitlab" }

---Checks and normalizes a base URL: scheme and host in lower case, no trailing slash.
---The reason never repeats the value, which may hold a password.
---@param value any
---@return string|nil base
---@return string|nil err
function M.parse_base(value)
  if type(value) ~= "string" then return nil, "must be a string, got " .. type(value) end
  if value:find("[%s%c]") then return nil, "must not contain spaces, line breaks or control characters" end
  if value:find("@", 1, true) then return nil, "must not contain credentials (user:password@host)" end

  local scheme, rest = value:match("^(%a[%w+.-]*)://(.*)$")
  scheme = scheme and scheme:lower()
  if scheme ~= "http" and scheme ~= "https" then return nil, "must start with https:// or http://" end

  local authority, path = rest:match("^([^/]*)(.*)$")
  local host, port = authority:match("^(%[[%x:.]+%])(.*)$")
  if not host then
    host, port = authority:match("^(%w[%w.-]*)(.*)$")
  end
  if not host then return nil, "has no valid host" end
  if port ~= "" then
    local number = tonumber(port:match("^:(%d+)$"))
    if not number or number < 1 or number > 65535 then return nil, "has no valid host or port" end
  end
  if path:find("[^%w._~/-]") then return nil, "must be a plain address, without query, fragment or escapes" end

  return (scheme .. "://" .. (host .. port):lower() .. path:gsub("/+$", ""))
end

---@private
---The override of a provider, or nil. `err` is set when one is configured but unusable.
---@param provider string
---@return ProviderOverride|nil override
---@return string|nil err
local function resolve(provider)
  local ok, config = pcall(require, "reposcope.config")
  local opts = ok and type(config.options) == "table" and config.options.providers or nil
  if opts ~= nil and type(opts) ~= "table" then return nil, "providers must be a table, got " .. type(opts) end

  local option = "providers." .. provider
  local entry = opts and opts[provider]
  if entry ~= nil and type(entry) ~= "table" then
    return nil, option .. ' must be a table such as { base_url = "https://..." }, got ' .. type(entry)
  end

  local value, source, from_setup = entry and entry.base_url, option .. ".base_url", true
  if value == nil or value == "" then
    source, from_setup = "REPOSCOPE_" .. provider:upper() .. "_BASE_URL", false
    value = require("reposcope.utils.env").get(source)
  end
  if value == nil or value == "" then return nil end

  local base, err = M.parse_base(value)
  if not base then return nil, source .. " " .. err end
  -- The public host spelled out is no override (its API lives elsewhere than `<base>/api/v3`).
  if base == PUBLIC[provider].html then return nil end

  local send_token = entry and entry.send_token
  if send_token ~= nil and type(send_token) ~= "boolean" then
    return nil, option .. ".send_token must be true or false, got " .. type(send_token)
  end
  return { base = base, from_setup = from_setup, send_token = send_token == true }
end

---The provider whose public host `host` is, or nil.
---@param host string
---@return string|nil
function M.public_provider(host)
  for provider, hosts in pairs(PUBLIC) do
    if hosts.html:match("^https://(.+)$") == host:lower() then return provider end
  end
end

---What is wrong with the configured address of a provider, or nil. While it is
---wrong, `hosts` answers empty bases and nothing is requested.
---@param provider string
---@return string|nil
function M.problem(provider)
  if not PUBLIC[provider] then return nil end
  local _, err = resolve(provider)
  return err
end

---The other host a provider was moved to, or nil while it is on its public one.
---@param provider string
---@return string|nil
function M.override(provider)
  if not PUBLIC[provider] then return nil end
  local found = resolve(provider)
  return found and found.base
end

---Hosts of a provider, without a trailing slash; all empty while `problem` answers.
---@param provider string "github" | "gitlab" | "codeberg"
---@return ProviderHosts
function M.hosts(provider)
  local public = PUBLIC[provider]
  assert(public, "Unknown provider: " .. tostring(provider))
  local found, err = resolve(provider)
  if err then return { api = "", raw = "", html = "" } end
  if not found then return vim.deepcopy(public) end
  return { api = found.base .. API_PREFIX[provider], raw = found.base .. RAW_PREFIX[provider], html = found.base }
end

---@param provider string
---@return string
function M.api(provider) return M.hosts(provider).api end

---@param provider string
---@return string
function M.raw(provider) return M.hosts(provider).raw end

---@param provider string
---@return string
function M.html(provider) return M.hosts(provider).html end

---The page of a repository in a browser: the address its provider reported, without the `.git` that
---GitLab's and Codeberg's clone URLs carry. That is the right host for an own instance and for a
---favorite of another provider, too. Built from the active provider's host when there is none.
---@param repo table A `Repository`; needs `html_url`, or `owner.login` and `name`
---@return string|nil url
---@return string|nil err
function M.page(repo)
  local reported = repo.html_url
  if type(reported) == "string" and reported:match("^https?://") then return (reported:gsub("%.git$", "")) end

  local provider = repo.reposcope_source and repo.reposcope_source.provider
    or require("reposcope.config").get_option("provider")
  if not PUBLIC[provider] then return nil, "Unknown provider: " .. tostring(provider) end
  local err = M.problem(provider)
  if err then return nil, err end
  return M.html(provider) .. "/" .. repo.owner.login .. "/" .. repo.name
end

---A name for a provider *on its host*, for caches: the same `owner/repo` on
---github.com and on an own instance are two repositories. The plain provider
---name while it is on its public host.
---@param provider string
---@return string
function M.scope(provider)
  local base = M.override(provider)
  return base and (provider .. "@" .. base:gsub("^https?://", "")) or provider
end

---Whether the token of `provider` may go to `url`. False whenever in doubt:
---the URL is not on a host of that provider, or the provider was moved to
---another host and the user has not approved exactly that one.
---@param provider string
---@param url string
---@return boolean allowed
---@return string|nil reason Set only when `allowed` is false
function M.may_send_token(provider, url)
  if not PUBLIC[provider] then return false, "unknown provider" end
  local found, err = resolve(provider)
  if err then return false, err end

  local on_host = false
  for _, base in pairs(M.hosts(provider)) do
    -- The slash matters: "https://api.github.com.example.org" is another host.
    if type(url) == "string" and vim.startswith(url, base .. "/") then on_host = true end
  end
  if not on_host then return false, "not a host of " .. provider end
  if not found then return true end

  if not found.send_token then return false, "providers." .. provider .. ".send_token is not set" end
  if not found.from_setup then return false, "the address comes from the environment, not from setup()" end
  if not vim.startswith(found.base, "https://") then return false, "the address is not https" end
  return true
end

return M
