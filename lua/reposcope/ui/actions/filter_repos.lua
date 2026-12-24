---@module 'reposcope.ui.actions.filter_repos'
---@brief Provides logic for filtering the repository list by substring
---@description
--- This module implements the logic for filtering the cached list of repositories
--- based on a case-insensitive substring query. The filtering operates on the format
--- "owner/name: description" and is intended for use with commands like
--- `:Reposcope filter`. An empty or missing query brings back all results, in
--- the active sort mode.

local M = {}

-- Cache
local get_all_items = require("reposcope.cache.repository_cache").get_all_items
local repository_cache_set = require("reposcope.cache.repository_cache").set
local restore_relevance_sorting = require("reposcope.cache.repository_cache").restore_relevance_sorting
-- UI
local display_repositories = require("reposcope.controllers.list_controller").display_repositories
local fetch_readme_for_selected = require("reposcope.controllers.provider_controller").fetch_readme_for_selected
-- Debugging
local notify = require("reposcope.utils.debug").notify

---Last filter text applied via `apply_filter` (empty string if none/cleared)
---@type string
local _current_filter = ""

---Applies a substring filter to all results of the search, not to what a filter before it left over, or resets it if
--- query is empty.
---@param query string Case-insensitive substring to search for
---@return nil
function M.apply_filter(query)
  query = (query or ""):lower()
  _current_filter = query

  if query == "" then
    restore_relevance_sorting()
    -- The sort mode is not the filter's to undo. Required here: the two modules use each other.
    local sort_prompt = require("reposcope.ui.actions.sort_prompt")
    local sort, items = sort_prompt.get_current_sort(), require("reposcope.cache.repository_cache").get().items
    if sort ~= "relevance" and #(items or {}) > 0 then sort_prompt.apply_sort(sort) end
    notify("[reposcope] Filter cleared – showing all repositories", vim.log.levels.INFO)
    return
  end

  local filtered = {}
  for _, repo in ipairs(get_all_items()) do
    local full = (repo.owner.login .. "/" .. repo.name .. ": " .. (repo.description or "")):lower()
    if full:find(query, 1, true) then table.insert(filtered, repo) end
  end

  repository_cache_set({ total_count = #filtered, items = filtered }, false)

  -- The full list is in relevance order. `apply_sort` draws the list as well. Required here: it uses this module.
  local by = require("reposcope.ui.actions.sort_prompt")
  if by.get_current_sort() ~= "relevance" and #filtered > 0 then return by.apply_sort(by.get_current_sort()) end

  display_repositories()
  fetch_readme_for_selected()
end

---Forgets the filter text without touching the list: for a new search, whose results come unfiltered.
---@return nil
function M.forget_filter() _current_filter = "" end

---Returns the last filter text applied via `apply_filter` ("" if none/cleared)
---@return string
function M.get_current_filter() return _current_filter end

return M
