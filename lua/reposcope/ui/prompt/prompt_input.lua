---@module 'reposcope.ui.prompt.prompt_input'
---@brief Collects current input values from all active prompt fields and triggers a search.
---@description
--- A new search (another query, or the same one on another provider) starts without the filter and sort mode of the
--- one before. The same search run again is a refresh: its results are filtered and sorted as they were.

---@class UIPromptInput : UIPromptInputModule
local M = {}

-- State
local get_fields = require("reposcope.ui.prompt.prompt_config").get_fields
local get_field_text = require("reposcope.state.ui.prompt_state").get_field_text
-- Providers
local provider_controller = require("reposcope.controllers.provider_controller")
local search_repositories = provider_controller.search_repositories
local build_query = provider_controller.build_query
local provider_scope = require("reposcope.providers.urls").scope
local get_option = require("reposcope.config").get_option
-- What was done to the results
local repository_cache = require("reposcope.cache.repository_cache")
local filter_repos = require("reposcope.ui.actions.filter_repos")
local sort_prompt = require("reposcope.ui.actions.sort_prompt")
-- Query frequency tracking (":Reposcope queries")
local record_query = require("reposcope.state.query_stats").record
-- Utilities
local notify = require("reposcope.utils.debug").notify

---Last search query string that was run (empty if none yet)
---@type string
local _last_query = ""
---The provider, with its host, that `_last_query` went to
---@type string
local _last_scope = ""

---Forgets the filter and the sort mode without touching the list: for whoever replaces or drops the results.
---@return nil
function M.forget_filter_and_sort()
  filter_repos.forget_filter()
  sort_prompt.forget_sort()
end

---@private
---@internal
---Filters and sorts the refreshed results as the ones before them. Sorted first: a filter keeps the order.
---@return nil
local function reapply_filter_and_sort()
  if #(repository_cache.get().items or {}) == 0 then return end
  local filter, sort = filter_repos.get_current_filter(), sort_prompt.get_current_sort()
  if sort ~= "relevance" then sort_prompt.apply_sort(sort) end
  if filter ~= "" then filter_repos.apply_filter(filter) end
end

---Collects input from each active prompt field
---@return table<string, string> result Keyed by prompt field, containing non-empty values
function M.collect()
  ---@type table<string, string>
  local result = {}

  local fields = get_fields() or {}
  local get = get_field_text

  for i = 1, #fields do
    local field = fields[i]
    local text = get(field)
    if type(text) == "string" and text ~= "" then result[field] = text end
  end

  return result
end

---Handles <CR> key inside prompt – builds query and triggers provider
---@return nil
function M.on_enter()
  local input = M.collect()
  local query = build_query(input)

  if query == "" then
    notify("[reposcope] No input to search", 2)
    return
  end

  -- With the favorites in the list (the start view) there is nothing of that search to refresh.
  local is_refresh = query == _last_query
    and provider_scope(get_option("provider")) == _last_scope
    and repository_cache.origin ~= "favorites"

  record_query(query)
  if is_refresh then return search_repositories(query, reapply_filter_and_sort) end

  M.remember_search(query)
  -- Once more with the answer: a filter set while it was on its way was for the former list.
  search_repositories(query, M.forget_filter_and_sort)
end

---Takes `query`, on the active provider, as the last search, and forgets the filter and sort mode of the one before.
---@param query string
---@return nil
function M.remember_search(query)
  _last_query = query
  _last_scope = provider_scope(get_option("provider"))
  M.forget_filter_and_sort()
end

---Returns the last search query string that was run ("" if none yet)
---@return string
function M.get_last_query() return _last_query end

return M
