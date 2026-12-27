---@module 'reposcope.state.session_state'
---@brief Persists and restores the last search session (provider, prompt input, filter, sort).
---@description
--- A "session" here is the last search context: which provider was active,
--- which prompt fields were visible and what was typed into them, the last
--- built search query, and the last-applied filter text and sort mode. It is
--- explicitly saved/restored/cleared via `:Reposcope session save|restore|clear`
--- — nothing is persisted automatically.
---
--- The session is a single JSON file under the plugin's cache directory,
--- following the same conventions as `cache.readme_cache` (`safe_mkdir`
--- before writing, `pcall`-wrapped `io.open`/read/write/close, errors
--- reported via `utils.debug.notify`). Unlike the README cache it is a
--- single evolving file, not a keyed per-entry cache, so `save()` always
--- overwrites rather than skipping when the file already exists.

---@class SessionState : SessionStateModule
local M = {}

-- Config & Utilities
local get_session_path = require("reposcope.config").get_session_path
local notify = require("reposcope.utils.debug").notify
local is_readable_file = require("lib.nvim.fs.is_readable_file")
local fs_json = require("lib.nvim.fs.json")

-- State this module reads from / writes back into
local config = require("reposcope.config")
local prompt_config = require("reposcope.ui.prompt.prompt_config")
local prompt_state = require("reposcope.state.ui.prompt_state")
local prompt_input = require("reposcope.ui.prompt.prompt_input")
local filter_repos = require("reposcope.ui.actions.filter_repos")
local sort_prompt = require("reposcope.ui.actions.sort_prompt")
local provider_controller = require("reposcope.controllers.provider_controller")
local repository_cache = require("reposcope.cache.repository_cache")

---Gathers the current search context and writes it to the session file,
--- overwriting any previous session.
---@return boolean success
function M.save()
  -- The favorites of the start view are not the results of `query`: neither are their filter and sort mode.
  local of_search = repository_cache.origin ~= "favorites"

  ---@type SessionData
  local data = {
    provider = provider_controller.get_active_provider(),
    fields = prompt_config.get_fields(),
    input = vim.deepcopy(prompt_state.input),
    query = prompt_input.get_last_query(),
    filter_text = of_search and filter_repos.get_current_filter() or "",
    sort_mode = of_search and sort_prompt.get_current_sort() or "relevance",
  }

  local path = get_session_path()
  local ok, err = fs_json.write(path, data)
  if not ok then
    notify("[reposcope] Failed to write session file: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end

  notify("[reposcope] Session saved.", vim.log.levels.INFO)
  return true
end

---@private
---Writes `text` into the input line of prompt field `field`, when its buffer exists.
---@param field string
---@param text string
---@return nil
local function show_in_prompt(field, text)
  local buf = (require("reposcope.state.ui.ui_state").buffers.prompt or {})[field]
  if type(buf) ~= "number" or not vim.api.nvim_buf_is_valid(buf) or not vim.bo[buf].modifiable then return end
  vim.api.nvim_buf_set_lines(buf, 1, 2, false, { text })
end

---@private
---The words of a query, whatever their order.
---@param query string
---@return string
local function words(query)
  local list = vim.split(query, "%s+", { trimempty = true })
  table.sort(list)
  return table.concat(list, " ")
end

---Reads the persisted session (if any) and re-applies it: restores the
--- prompt fields/input and active provider, re-runs the last search, then
--- reapplies the saved filter/sort once the search completes.
---@return boolean success
function M.restore()
  local path = get_session_path()
  if not is_readable_file(path) then
    notify("[reposcope] No saved session found.", vim.log.levels.WARN)
    return false
  end

  local data, err = fs_json.read(path)
  if not data or type(data) ~= "table" then
    notify("[reposcope] Session file is corrupt or invalid JSON: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end

  if type(data.provider) == "string" and data.provider ~= "" then config.options.provider = data.provider end

  if type(data.fields) == "table" then
    local shown = table.concat(prompt_config.get_fields(), " ")
    prompt_config.set_fields(data.fields)
    -- An open prompt has the windows of the fields before: what is typed into one that is no field any more would be
    -- left out of the search, so the UI is built again.
    if
      table.concat(prompt_config.get_fields(), " ") ~= shown and not require("reposcope.state.ui.ui_state").is_closed()
    then
      local ui = require("reposcope.init")
      ui.close_ui()
      ui.open_ui()
    end
  end

  if type(data.input) == "table" then
    -- Every input field, not only the saved ones (a field typed into after
    -- the save would keep its text and join the next search), and into the
    -- field buffers too: they outlive close/open, and a prompt showing other
    -- text than the state searched for something the user could not see.
    for _, field in ipairs(prompt_config.get_available_fields()) do
      if field ~= "prefix" then
        local text = type(data.input[field]) == "string" and data.input[field] or ""
        prompt_state.set_field_text(field, text)
        show_in_prompt(field, text)
      end
    end
  end

  local query = type(data.query) == "string" and data.query or ""
  if query == "" then
    notify("[reposcope] Session restored (no previous search to re-run).", vim.log.levels.INFO)
    return true
  end

  -- Older sessions have the fields of the query in any order: take the one the restored prompt gives now, or <CR> on
  -- it would be another search.
  local built = provider_controller.build_query(prompt_input.collect())
  if words(built) == words(query) then query = built end

  -- A search like one from the prompt: `save` records it, <CR> on the same prompt refreshes it, and the filter and
  -- sort mode of the search before are gone, also when the session has none.
  prompt_input.remember_search(query)

  provider_controller.search_repositories(query, function()
    prompt_input.remember_search(query)
    if type(data.filter_text) == "string" and data.filter_text ~= "" then
      filter_repos.apply_filter(data.filter_text)
    end
    if type(data.sort_mode) == "string" and data.sort_mode ~= "relevance" then
      sort_prompt.apply_sort(data.sort_mode)
    end
  end)

  notify("[reposcope] Session restored.", vim.log.levels.INFO)
  return true
end

---Removes the persisted session file, if any.
---@return boolean removed
function M.clear()
  local path = get_session_path()
  if not is_readable_file(path) then
    notify("[reposcope] No saved session to clear.", vim.log.levels.INFO)
    return false
  end

  local ok = os.remove(path)
  if ok then
    notify("[reposcope] Session cleared.", vim.log.levels.INFO)
  else
    notify("[reposcope] Failed to remove session file: " .. path, vim.log.levels.ERROR)
  end
  return ok ~= nil
end

return M
