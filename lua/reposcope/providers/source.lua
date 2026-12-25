---@module 'reposcope.providers.source'
---@brief Which forge a repository belongs to: the provider and, for an own instance, its address.
---@description
--- `owner/name` alone does not name a repository: the same one can exist on
--- GitHub, GitLab, Codeberg and on an own instance of each. A result set and a
--- saved favorite therefore carry a source. A repository without one belongs to
--- the active provider.

local urls = require("reposcope.providers.urls")

local M = {}

---@class RepoSource
---@field provider string
---@field base_url? string Address of an own instance; nil on the public host
---@field unknown_host? string The host of a saved URL when no provider is known to live there

---@param provider string
---@return RepoSource
local function configured(provider) return { provider = provider, base_url = urls.override(provider) } end

---The active provider, on its host.
---@return RepoSource
function M.active() return configured(require("reposcope.config").get_option("provider")) end

---The source a repository carries, else the active one.
---@param repo table|nil
---@return RepoSource
function M.of(repo) return repo and repo.reposcope_source or M.active() end

---The name the README cache and the favorites compare by; the same form as `urls.scope`.
---@param src RepoSource
---@return string
function M.scope(src)
  -- Not the provider's name: the entry would count as the public host's repository of the same `owner/name`.
  if src.unknown_host then return "unknown@" .. src.unknown_host end
  if not src.base_url then return src.provider end
  return src.provider .. "@" .. (src.base_url:gsub("^https?://", ""))
end

---The cache scope of a repository that carries a source; nil means the active provider.
---@param repo table|nil
---@return string|nil
function M.cache_scope(repo)
  local src = repo and repo.reposcope_source
  return src and M.scope(src) or nil
end

---Whether requests for this source go to its own host with the configuration as it is now.
---@param src RepoSource
---@return boolean
function M.reachable(src)
  if src.unknown_host then return false end
  return urls.override(src.provider) == src.base_url
end

---The source a repository URL names: a configured own instance first, then the public hosts.
---@param url any
---@return RepoSource|nil
function M.from_url(url)
  if type(url) ~= "string" then return nil end
  local scheme, host, path = url:match("^([Hh][Tt][Tt][Pp][Ss]?)://([^/]*)(.*)$")
  if not scheme then return nil end
  local normalized = scheme:lower() .. "://" .. host:lower() .. path
  for _, provider in ipairs(urls.NAMES) do
    local base = urls.override(provider)
    if base and vim.startswith(normalized, base .. "/") then return { provider = provider, base_url = base } end
  end
  local public = urls.public_provider(host)
  return public and { provider = public } or nil
end

---The source of a saved favorite. An entry from before providers were recorded is assigned from its URL, else it is
---GitHub; on a URL of an unknown host nothing is requested, since GitHub is not where it lives.
---@param fav table
---@return RepoSource
function M.of_favorite(fav)
  if type(fav.provider) == "string" and fav.provider ~= "" then
    if fav.base_url == nil or fav.base_url == vim.NIL or fav.base_url == "" then return { provider = fav.provider } end
    -- An address that is none must not turn into the public host.
    local base = urls.parse_base(fav.base_url)
    return { provider = fav.provider, base_url = base, unknown_host = not base and "invalid" or nil }
  end
  local found = M.from_url(fav.html_url)
  if found then return found end
  local url = type(fav.html_url) == "string" and fav.html_url or ""
  if url == "" then return { provider = "github" } end
  -- The host without a login: the scope is shown in the list and is part of a file name.
  local host = (url:match("^[^/]*://([^/?#]*)") or ""):gsub("^.*@", ""):lower()
  return { provider = "github", unknown_host = host ~= "" and host or "invalid" }
end

return M
