---@module 'reposcope.providers.urls'
---@brief The one place that knows the host of each provider.
---@description
--- Every provider URL (search API, README raw and API, clone archive, the
--- html page opened in a browser) is built from the bases answered here, so a
--- single override moves a provider to another host -- a GitHub Enterprise or
--- self-hosted GitLab/Forgejo instance, or a local fake server in a spec.
---
--- An override is the `base_url` of `providers.<name>` in `setup()` or the
--- environment variable `REPOSCOPE_<NAME>_BASE_URL` (option first). A single
--- override replaces the api, raw and html host of that provider together;
--- the path prefix of the forge's API (`/api/v4`, `/api/v1`) is appended here.
--- With neither set the public hosts below apply.

local M = {}

---@class ProviderHosts
---@field api string
---@field raw string
---@field html string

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

-- Appended to an overridden base to reach the API of that forge.
local API_PREFIX = { github = "", gitlab = "/api/v4", codeberg = "/api/v1" }

---@private
---@param provider string
---@return string|nil
local function override(provider)
  local ok, config = pcall(require, "reposcope.config")
  local opts = ok and type(config.options) == "table" and config.options.providers or nil
  local entry = type(opts) == "table" and opts[provider] or nil
  local base = type(entry) == "table" and entry.base_url or nil
  if type(base) ~= "string" or base == "" then
    base = require("reposcope.utils.env").get("REPOSCOPE_" .. provider:upper() .. "_BASE_URL")
  end
  if type(base) ~= "string" or base == "" then return nil end
  return (base:gsub("/+$", ""))
end

---Hosts of a provider, without a trailing slash.
---@param provider string "github" | "gitlab" | "codeberg"
---@return ProviderHosts
function M.hosts(provider)
  local public = PUBLIC[provider]
  assert(public, "Unknown provider: " .. tostring(provider))
  local base = override(provider)
  if not base then return vim.deepcopy(public) end
  return { api = base .. API_PREFIX[provider], raw = base, html = base }
end

---@param provider string
---@return string
function M.api(provider) return M.hosts(provider).api end

---@param provider string
---@return string
function M.raw(provider) return M.hosts(provider).raw end

---The page of a repository in a browser: the address its provider reported, without the `.git` that
---GitLab's and Codeberg's clone URLs carry. Built from the active provider's host when there is none.
---@param repo table A `Repository`; needs `html_url`, or `owner.login` and `name`
---@return string
function M.page(repo)
  local url = repo.html_url
  if type(url) == "string" and url:match("^https?://") then return (url:gsub("%.git$", "")) end
  local provider = require("reposcope.config").get_option("provider")
  return M.html(PUBLIC[provider] and provider or "github") .. "/" .. repo.owner.login .. "/" .. repo.name
end

---@param provider string
---@return string
function M.html(provider) return M.hosts(provider).html end

return M
