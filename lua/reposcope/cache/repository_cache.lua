---@module 'reposcope.cache.repository_cache'
---@brief Caches the most recent repository search results in memory
---@description
--- This module temporarily caches the result of repository queries against the
--- active provider's API. It is not persistent and is overwritten on each new
--- query. Other modules can access and use this data (e.g., list UI, README
--- fetcher, etc.)

---@class RepositoryCache : RepositoryCacheModule
local M = {}

-- Vim Utilities
local nvim_buf_get_lines = vim.api.nvim_buf_get_lines
local nvim_buf_line_count = vim.api.nvim_buf_line_count
local nvim_buf_is_valid = vim.api.nvim_buf_is_valid
-- State Management
local ui_state = require("reposcope.state.ui.ui_state")
local list_window = require("reposcope.ui.list.list_window")
-- Debugging & Utility
local is_dev_mode = require("reposcope.utils.debug").is_dev_mode
local notify = require("reposcope.utils.debug").notify
local ensure_string = require("reposcope.utils.core").ensure_string

---@type RepositoryResponse
M.repositories = { total_count = 0, items = {}, list = {} }

---First response from API (sorted after relevance)
---@type RepositoryApiResult
M.relevance_result = nil

---@private
---@internal
---@param repo table
---@param index integer
---@return table
local function _sanitize_repo(repo, index)
  ---@type string
  local name = ensure_string(repo.name)
  if name == "" then
    notify("[reposcope] Repository " .. index .. " missing valid 'name', inserted fallback", 2)
    name = "No name"
  end

  ---@type string
  local owner = ensure_string(repo.owner and repo.owner.login)
  if owner == "" then
    notify("[reposcope] Repository " .. index .. " missing valid 'owner.login', inserted fallback", 2)
    owner = "Unknown"
  end

  ---@type string
  -- One row per repository: GitLab descriptions are free text with line breaks, which a buffer line cannot hold.
  local desc = vim.trim((ensure_string(repo.description):gsub("[%s%c]+", " ")))
  if desc == "" then desc = "No description" end

  repo.name = name
  repo.owner = repo.owner or {}
  repo.owner.login = owner
  repo.description = desc

  return repo
end

---@private
---@internal
---@param repo table
---@return string
local function _build_repo_line(repo)
  local parts = {}
  parts[#parts + 1] = repo.owner.login
  parts[#parts + 1] = "/"
  parts[#parts + 1] = repo.name
  parts[#parts + 1] = ": "
  parts[#parts + 1] = repo.description
  return table.concat(parts)
end

---@private
---@internal
---@return nil
local function _validate_repo_list()
  local list = M.repositories.list
  local inspect = vim.inspect
  local log = notify

  for i = 1, #list do
    local line = list[i]
    if type(line) ~= "string" then
      log("[reposcope] [dev] Repo list line " .. i .. " is not a string: " .. type(line), 4)
      log(inspect(line), 4)
    end
  end
end

---Sets the repository cache and optionally stores the original relevance result.
---@param json RepositoryApiResult
---@param is_original? boolean Whether this is the original API response (default: false)
---@return nil
function M.set(json, is_original)
  if is_original == true then
    -- Who answered: a repository that does not say (the favorites of the start view do) belongs to the active
    -- provider, and keeps belonging to it after a later switch.
    local active = require("reposcope.providers.source").active()
    for _, repo in ipairs(json.items or {}) do
      repo.reposcope_source = repo.reposcope_source or active
    end
    M.relevance_result = vim.deepcopy(json)
    -- A new original result set: whoever made it says where it came from (the start view does).
    M.origin = nil
  end
  local sanitize = _sanitize_repo
  local build = _build_repo_line
  local items = json.items or {}
  local n = #items
  local list = { [n] = "" }

  for i = 1, n do
    local repo = sanitize(items[i], i)
    list[i] = build(repo)
  end

  M.repositories.total_count = json.total_count or 0
  M.repositories.items = items
  M.repositories.list = list

  if is_dev_mode() then _validate_repo_list() end
end

---Returns the cached JSON response
---@return RepositoryResponse
function M.get() return M.repositories end

---Every result of the last search, also those a filter hides, in the order they came. While the next search is on its
--- way there is only the list on screen.
---@return Repository[]
function M.get_all_items()
  if not M.relevance_result then return M.repositories.items end
  local items = M.relevance_result.items or {}
  -- Kept as the provider sent them: a gap in one gets its fallback here, as in `M.set`.
  for i = 1, #items do
    _sanitize_repo(items[i], i)
  end
  return items
end

---Returns a repository by its name
---@param repo_name string Repository name to search for
---@return Repository|nil
function M.get_by_name(repo_name)
  local items = M.repositories.items
  if type(items) ~= "table" then return nil end

  for i = 1, #items do
    local repo = items[i]
    if repo.name == repo_name then return repo end
  end

  notify("[reposcope] Repository not found: " .. repo_name, 3)
  return nil
end

---Returns the list of the actual repositories or table with empty string if the list is empty
---@return string[]
function M.get_list()
  local list = M.repositories.list

  if #list == 0 then list = { "" } end

  return list
end

---Owner and name of a row of the list, which `M.set` builds as "owner/name: description".
--- The one reader of that format: the selection and the favorite marks both go through it.
--- The owner is everything up to the last slash: a GitLab project can sit in a subgroup
--- ("group/subgroup/project"). Neither part holds a colon, so the description never counts.
---@param line string
---@return string|nil owner
---@return string|nil name
function M.parse_line(line)
  if type(line) ~= "string" then return nil, nil end
  -- The last slash is the border: a GitLab project in a subgroup has the owner "group/subgroup".
  local slug = line:match("^([^:]+)")
  if not slug then return nil, nil end
  return slug:match("^(.+)/([^/]+)$")
end

---Owner and name of row `index` of the list, also when the row was cut inside them: a long `owner/name` in a narrow
---window ends in "..." before its colon, and the row of the cache it was cut from has the rest.
---@param line string
---@param index integer
---@return string|nil owner
---@return string|nil name
function M.resolve_row(line, index)
  if type(line) == "string" and not line:find(":", 1, true) and line:sub(-3) == "..." then
    local full = M.repositories.list[index]
    if type(full) == "string" and vim.startswith(full, line:sub(1, -4)) then line = full end
  end
  return M.parse_line(line)
end

---Retrieves the currently selected repository based on the list entry.
---@param quiet? boolean Say nothing when there is no selection
---@return Repository|nil
function M.get_selected(quiet)
  if ui_state.is_closed() then return nil end
  local say = quiet and function() end or notify
  local data = M.get()
  local items = data and data.items
  if type(items) ~= "table" or #items == 0 then return nil end

  local selected = list_window.highlighted_line
  if not selected then
    say("[reposcope] No list item is currently selected.", 3)
    return nil
  end

  local list_buf = ui_state.buffers.list
  if type(list_buf) ~= "number" or not nvim_buf_is_valid(list_buf) then
    say("[reposcope] List buffer invalid or missing", 3)
    return nil
  end

  -- Avoid accessing a row that does not yet exist
  if selected > nvim_buf_line_count(list_buf) then
    local line_count = nvim_buf_line_count(list_buf)
    say("[reposcope] Selected line " .. selected .. " exceeds buffer line count " .. line_count, 3)
    return nil
  end

  -- Read the repository entry in the list (format: "username/reponame: description")
  local line = nvim_buf_get_lines(list_buf, selected - 1, selected, false)[1]
  if type(line) ~= "string" or line == "" then
    say("[reposcope] No content at selected line " .. selected, 3)
    return nil
  end

  local owner, repo_name = M.resolve_row(line, selected)
  if not owner or not repo_name then
    say("[reposcope] Invalid list line format: " .. line, 4)
    return nil
  end

  local function named(repo) return repo and repo.name == repo_name and repo.owner and repo.owner.login == owner end
  -- The row's own entry first: favorites of two providers can share `owner/name`.
  if named(items[selected]) then return items[selected] end
  for i = 1, #items do
    if named(items[i]) then return items[i] end
  end

  say("[reposcope] Repository not found: " .. owner .. "/" .. repo_name, 3)
  return nil
end

--- Clears the repository cache
---@return nil
function M.clear()
  for k in pairs(M.repositories.items) do
    M.repositories.items[k] = nil
  end
  for k in pairs(M.repositories.list) do
    M.repositories.list[k] = nil
  end
  M.repositories.total_count = 0
  notify("[reposcope] Repository state cleared.", 2)
end

---Restores the cached API result in original relevance order and updates the UI
---@description
--- This function resets the currently displayed repository list to match the
--- original API response (as received from the provider, sorted by relevance).
--- It replaces the current list with `M.relevance_result`, if available.
--- This is typically triggered by selecting `relevance` in `:Reposcope sort`.
---@return nil
function M.restore_relevance_sorting()
  if not M.relevance_result then return end
  M.set(M.relevance_result)

  require("reposcope.controllers.list_controller").display_repositories()
  require("reposcope.controllers.provider_controller").fetch_readme_for_selected()
end

---Clears the stored API response for relevance sorting
---@description
--- Removes the stored `relevance_result` object. This is typically done
--- before a new repository search is initiated, to ensure outdated results
--- are not reused when `relevance` sorting is triggered via `:Reposcope sort`.
---@return nil
function M.clear_relevance_result() M.relevance_result = nil end

---Where the current result set came from: "favorites" when the start view made
--- it of the saved favorites, nil for a search. Filter and sort keep it.
---@type "favorites"|nil
M.origin = nil

---Forgets the result set when the start view made it of the favorites, so
--- clearing the favorites takes it along (a later `:Reposcope start` of the
--- session would redraw it as the former results). A search's results stay.
---@return boolean forgotten
function M.forget_favorites_view()
  if M.origin ~= "favorites" then return false end
  M.clear()
  M.relevance_result = nil
  M.origin = nil
  return true
end

return M
