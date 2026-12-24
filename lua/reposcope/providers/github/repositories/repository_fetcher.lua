---@module 'reposcope.providers.github.repositories.repository_fetcher'
---@brief Fetches repositories from the GitHub API and updates the local cache.
---@description
--- This module is responsible for building the GitHub API request URL,
--- sending the repository search request, decoding the response,
--- and storing the result in the internal repository cache.
--- It does not interact with the user interface or trigger list updates.

---@class GithubRepositoryFetcher : RepositoryFetcherModule
local M = {}

-- API Request
local client_request = require("reposcope.network.clients.api_client").request
local owner_to_user = require("reposcope.providers.github.query_builder").owner_to_user
-- State & Cache
local repo_cache_set = require("reposcope.cache.repository_cache").set
local repo_cache_clear = require("reposcope.cache.repository_cache").clear
local request_state = require("reposcope.state.requests_state")
-- Utilities
local notify = require("reposcope.utils.debug").notify
local urlencode = require("reposcope.utils.encoding").urlencode
local page_size = require("reposcope.providers.page_size").get

-- Constants
local GITHUB_API_SEARCH_PATH = "/search/repositories?q=%s&per_page=%d"

---Builds the full GitHub API URL from a query
---@param query string
---@return string
function M.build_url(query)
  local encoded_query = urlencode(query or "")
  local path = string.format(GITHUB_API_SEARCH_PATH, encoded_query, page_size("github"))
  return require("reposcope.providers.urls").api("github") .. path
end

--- Fetches repositories from GitHub API and updates the repository cache
---@param query string The search query for GitHub repositories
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

  -- Here as well as in the query builder: a session saved before that wrote `user:` re-runs its query as it was saved.
  local url = M.build_url(owner_to_user(query))
  local search = request_state.begin_search()

  client_request("GET", url, function(response, err)
    -- Answers overtake each other: the results on screen belong to the last search, whoever answers last.
    if not request_state.is_latest_search(search) then
      notify("[reposcope] Dropped the late answer to: " .. query, 2)
      if on_superseded then on_superseded() end
      return
    end

    if err then
      notify("[reposcope] No response from GitHub API: " .. err, 4)
      repo_cache_clear()
      on_failure()
      return
    end

    -- `luanil`: a JSON null becomes nil. As vim.NIL it is truthy, so `owner or {}` and the like would keep it.
    local ok, parsed = pcall(vim.json.decode, response, { luanil = { object = true } })
    if not ok or type(parsed) ~= "table" or not parsed.items then
      notify("[reposcope] Invalid or empty GitHub API response.", 4)
      repo_cache_clear()
      on_failure()
      return
    end

    repo_cache_set(parsed, true)
    notify("[reposcope] " .. #parsed.items .. " repositories received from GitHub.", 2)
    vim.schedule(on_success)
  end, nil, "fetch_repositories")
end

return M
