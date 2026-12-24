---@module 'reposcope.providers.gitlab.repositories.repository_fetcher'
---@brief Fetches repositories from the GitLab API and updates the local cache.
---@description
--- This module is responsible for building the GitLab API request URL,
--- sending the project search request, decoding the response, normalizing
--- GitLab's project JSON into the shared `Repository` shape, and storing the
--- result in the internal repository cache. It does not interact with the
--- user interface.
---
--- GitLab's `/projects` search response is a flat JSON array (no wrapping
--- object, no `total_count`), unlike GitHub's `{total_count, items}` shape —
--- `total_count` is approximated as the number of items actually returned.

---@class GitlabRepositoryFetcher : RepositoryFetcherModule
local M = {}

-- API Request
local client_request = require("reposcope.network.clients.api_client").request
-- State & Cache
local repo_cache_set = require("reposcope.cache.repository_cache").set
local repo_cache_clear = require("reposcope.cache.repository_cache").clear
local request_state = require("reposcope.state.requests_state")
-- Utilities
local notify = require("reposcope.utils.debug").notify
local urlencode = require("reposcope.utils.encoding").urlencode
local page_size = require("reposcope.providers.page_size").get

-- Constants
local GITLAB_API_SEARCH_PATH = "/projects?search=%s&order_by=star_count&sort=desc&per_page=%d"

---Builds the full GitLab API URL from a query
---@param query string
---@return string
function M.build_url(query)
  local encoded_query = urlencode(query or "")
  local path = string.format(GITLAB_API_SEARCH_PATH, encoded_query, page_size("gitlab"))
  return require("reposcope.providers.urls").api("gitlab") .. path
end

---@private
---@internal
---`vim.json.decode` turns a JSON `null` into `vim.NIL` -- userdata, and
---therefore truthy, so it silently defeats the usual `a or b` fallback
---idiom (LUA-16). Returns real Lua `nil` instead, so a caller's own `or`
---fallback (or `table.sort` numeric comparison) applies as written.
---@param v any
---@return any
local function _denull(v)
  if v == vim.NIL then return nil end
  return v
end

---@private
---@internal
---Normalizes a single GitLab project object into the shared `Repository` shape
---@param project table
---@return Repository
local function _normalize(project)
  local namespace = _denull(project.namespace) or {}
  return {
    name = project.path,
    description = project.description or "",
    -- `.git`-suffixed clone URL (not `web_url`) so clone_command.lua can
    -- reliably parse owner/repo back out of it for zip-archive downloads
    html_url = _denull(project.http_url_to_repo) or _denull(project.web_url),
    -- `full_path`, not `path`: for a project in a subgroup `path` is only the
    -- last group, and every URL built from it (README, page) is a 404.
    owner = { login = _denull(namespace.full_path) or _denull(namespace.path) or "" },
    default_branch = _denull(project.default_branch),
    stargazers_count = _denull(project.star_count),
    -- GitLab projects have no `updated_at`; `last_activity_at` is the closest
    -- equivalent (bumped by pushes, issues, MRs, ...) for README-staleness checks.
    updated_at = _denull(project.last_activity_at),
  }
end

--- Fetches repositories from the GitLab API and updates the repository cache
---@param query string The search query for GitLab projects
---@param on_success fun(): nil Callback if the fetch succeeds
---@param on_failure fun(): nil Callback if the fetch fails
---@param on_superseded? fun(): nil Callback instead of the two when a later search made the answer obsolete
---@return nil
function M.fetch_repositories(query, on_success, on_failure, on_superseded)
  if query == "" then
    notify("[reposcope] Error: Search query is empty.", 4)
    on_failure()
    return
  end

  local url = M.build_url(query)
  local search = request_state.begin_search()

  client_request("GET", url, function(response, err)
    -- Answers overtake each other: the results on screen belong to the last search, whoever answers last.
    if not request_state.is_latest_search(search) then
      notify("[reposcope] Dropped the late answer to: " .. query, 2)
      if on_superseded then on_superseded() end
      return
    end

    if err then
      notify("[reposcope] No response from GitLab API: " .. err, 4)
      repo_cache_clear()
      on_failure()
      return
    end

    local ok, parsed = pcall(vim.json.decode, response)
    if not ok or type(parsed) ~= "table" then
      notify("[reposcope] Invalid or empty GitLab API response.", 4)
      repo_cache_clear()
      on_failure()
      return
    end

    local items = {}
    for i = 1, #parsed do
      items[i] = _normalize(parsed[i])
    end

    repo_cache_set({ total_count = #items, items = items }, true)
    notify("[reposcope] " .. #items .. " repositories received from GitLab.", 2)
    vim.schedule(on_success)
  end, nil, "fetch_repositories")
end

return M
