---@module 'reposcope.controllers.provider_controller'
---@brief Dispatches actions to the currently selected provider implementation.
---@description
--- This controller routes generic operations like `fetch_repositories`, `fetch_readme_for_selected`,
--- or `clone_repository` to the currently selected provider (e.g., GitHub, GitLab, Codeberg).
--- It provides a stable interface that abstracts away provider-specific logic and unifies
--- request tracking and dispatching logic.
---
--- All dispatched functions support UUID-based request tracking via the RequestStateManager.
---@class ProviderController : ProviderControllerModule
local M = {}

-- Vim Utilities
local ui_input = vim.ui.input
-- Utilities and Core
local debounce_with_counter = require("reposcope.utils.protection").debounce_with_counter
local generate_uuid = require("reposcope.utils.core").generate_uuid
local ui_state = require("reposcope.state.ui.ui_state")
local get_clone_informations = require("reposcope.controllers.clone_info").get_clone_informations
-- Request Tracking
local register_request = require("reposcope.state.requests_state").register_request
local end_request = require("reposcope.state.requests_state").end_request
-- Config Access
local get_config_option = require("reposcope.config").get_option
-- Debug Output
local notify = require("reposcope.utils.debug").notify
local clear_relevance_result = require("reposcope.cache.repository_cache").clear_relevance_result

-- Provider Entry Points
local providers = {
  github = require("reposcope.providers.github.entrypoint"),
  gitlab = require("reposcope.providers.gitlab.entrypoint"),
  codeberg = require("reposcope.providers.codeberg.entrypoint"),
}

---Sorted list of every registered provider identifier
---@return string[]
local function _registered_providers()
  local names = vim.tbl_keys(providers)
  table.sort(names)
  return names
end
M.get_registered_providers = _registered_providers

---Returns the currently active provider identifier (e.g., "github")
---@return string
function M.get_active_provider() return require("reposcope.config").get_option("provider") end

local _source_provider, _show_saved_readme

---@private
---@internal
---Resolves the currently selected provider string from config
---@return string The active provider identifier (e.g., "github")
local function _get_provider() return M.get_active_provider() end

---@private
---@internal
---Resolves the active provider's entrypoint table, notifying once if the
--- configured `provider` option doesn't match a registered provider.
---@return ProviderEntrypoint|nil
local function _resolve_provider()
  local name = _get_provider()
  local entry = providers[name]
  if not entry then
    notify(
      "[reposcope] Unknown provider '"
        .. tostring(name)
        .. "'. Available: "
        .. table.concat(_registered_providers(), ", "),
      4
    )
    return nil
  end
  return entry
end

---@private
---@internal
---The entrypoint to ask about a repository of `src`; nil when its host is not configured (any more).
---@param src RepoSource
---@return ProviderEntrypoint|nil
function _source_provider(src)
  if require("reposcope.providers.source").reachable(src) then return providers[src.provider] end
end

---@private
---@internal
---A favorite whose host is not asked: the README that was saved with it, or the note that there is none.
---@param repo Repository
---@return nil
function _show_saved_readme(repo)
  local scope = require("reposcope.providers.source").cache_scope(repo)
  local preview = require("reposcope.ui.preview.preview_manager")
  local owner, name = repo.owner.login, repo.name
  vim.schedule(function()
    if require("reposcope.cache.readme_cache").has(owner, name, scope) then
      return preview.update_preview(owner, name, scope)
    end
    preview.clear_preview()
    local buf = ui_state.buffers.preview
    if buf then preview.inject_content(buf, { "README from this repository couldn't be fetched." }, "text") end
  end)
end

---@private
---Dispatches a throttled README fetch request with skipped-call tracking.
---@description
--- This function wraps the README fetch in a debounced call with a 100ms delay.
--- It prevents redundant fetches during rapid UI navigation by skipping intermediate calls.
--- A counter is maintained to track how many fetches were skipped.
---
--- Use `schedule_readme_fetch_with_counter(uuid)` to trigger the fetch,
--- and `get_skipped_fetches()` to retrieve the number of skipped calls.
---
--- This is useful for diagnostics and performance tuning in the list navigation logic.
---@diagnostic disable-next-line: redundant-parameter
local _schedule_readme_fetch_with_counter, get_skipped = debounce_with_counter(function(uuid)
  if ui_state.is_closed() then return end_request(uuid) end
  local cache = require("reposcope.cache.repository_cache")
  local repo = cache.get_selected and cache.get_selected(true)
  local src = repo and repo.reposcope_source
  if repo and src and not _source_provider(src) then
    end_request(uuid)
    return _show_saved_readme(repo)
  end
  local provider
  if src then
    provider = _source_provider(src)
  else
    provider = _resolve_provider()
  end
  if provider then provider.readme_manager.fetch_for_selected(uuid) end
end, 100)
M.get_skipped_fetches = get_skipped

---Dispatches a README fetch request to the active provider.
---A UUID is generated and marked active via request_state.
---@return nil
function M.fetch_readme_for_selected()
  local uuid = generate_uuid()
  register_request(uuid)

  ---@diagnostic disable-next-line: redundant-parameter
  _schedule_readme_fetch_with_counter(uuid)
end

---Pre-caches `repo`'s README in the background via the active provider,
--- without touching the current selection or preview. Unlike
--- `fetch_readme_for_selected`, this is not debounced — it's meant to be
--- called once per repository right after a search, not on every list
--- navigation. Silent no-op if the provider can't be resolved or the repo
--- is invalid.
---@param repo Repository
---@param on_done? fun(ok: boolean): nil  Told how it ended (`false` when no provider could run it)
---@return nil
function M.prefetch_readme(repo, on_done)
  local provider
  if repo and repo.reposcope_source then
    provider = _source_provider(repo.reposcope_source)
  else
    provider = _resolve_provider()
  end
  if provider and provider.readme_manager.prefetch then
    provider.readme_manager.prefetch(repo, on_done)
  elseif on_done then
    vim.schedule(function() on_done(false) end)
  end
end

---Builds a provider-specific search query string from prompt input, using
--- the active provider's query builder.
---@param input table<string, string>
---@return string
function M.build_query(input)
  local provider = _resolve_provider()
  if not provider then return "" end
  return provider.query_builder.build(input)
end

---Dispatches a repository fetch (search) query to the active provider.
---UUID is registered for later activation and deduplication.
---@param query string The search query string for repositories
---@param on_success? fun(): nil Called once the fetch and UI update succeed
---@return nil
function M.search_repositories(query, on_success)
  local provider = _resolve_provider()
  if not provider then return end

  clear_relevance_result()
  local uuid = generate_uuid()
  register_request(uuid)
  provider.repo_fetcher.refresh_results(query, uuid, on_success)
end

---Prompts the user for a directory and dispatches a clone request
---to the active provider with the given target path.
---@description
--- The prompt stays open while the selection moves or a new search fills the
--- list. So the repository and its provider are read before the question, which
--- names the repository, and that one is cloned whatever is selected by then.
---@return nil
function M.start_clone()
  local infos = get_clone_informations()
  if not infos then return end
  local provider
  if infos.provider then
    provider = providers[infos.provider]
    if not provider then
      notify("[reposcope] Cannot clone: unknown provider '" .. tostring(infos.provider) .. "'", 4)
    end
  else
    provider = _resolve_provider()
  end
  if not provider then return end
  local label = infos.label or infos.name

  local clone = get_config_option("clone")
  local clone_dir = (type(clone) == "table" and clone.std_dir) or "./"

  ui_input({
    prompt = ("Clone %s into: "):format(label),
    default = clone_dir,
    -- `dir`, not `file`: a clone target can only ever be a directory, and
    -- `file` completion offers regular files alongside them — candidates that
    -- cannot be the answer.
    completion = "dir",
  }, function(input)
    if input then
      local uuid = generate_uuid()
      register_request(uuid)
      vim.schedule(function() provider.cloner.clone(input, uuid, infos) end)
    else
      notify(("[reposcope] Cloning %s canceled."):format(label), 2)
    end
  end)
end

return M
