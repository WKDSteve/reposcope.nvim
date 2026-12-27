---@module 'reposcope.ui.actions.readme_editor'
---@brief Creates a hidden buffer containing the README content
---@description
--- This action loads the README content (from RAM or file cache) and places it in a hidden Neovim buffer.
--- It is triggered by a keymap and is useful for later reviewing or scripting (e.g., extract, export).

---@class ActionCreateReadmeEditor : ActionCreateReadmeEditorModule
local M = {}

-- Vim Utilities
local nvim_create_buf = vim.api.nvim_create_buf
local nvim_buf_set_lines = vim.api.nvim_buf_set_lines
local nvim_buf_set_name = vim.api.nvim_buf_set_name
-- Debugging Utility
local notify = require("reposcope.utils.debug").notify
-- Cache Management
local cache_get_file = require("reposcope.cache.readme_cache").get_file
local cache_get_ram = require("reposcope.cache.readme_cache").get_ram
local cache_get_selected_repo = require("reposcope.cache.repository_cache").get_selected
-- OS Utilities
local os = require("reposcope.utils.os")

---@private
---The buffer of exactly this name (`bufnr()` would read the name as a pattern).
---@param name string
---@return integer|nil
local function _buffer_named(name)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf) == name then return buf end
  end
  return nil
end

---Creates a hidden buffer with the README content of the selected repository.
---@return nil
function M.open_editor()
  local repo = cache_get_selected_repo()
  if not repo or not repo.name then
    notify("[reposcope] No repository selected or invalid.", 3)
    return
  end

  local owner = repo.owner.login
  local repo_name = repo.name

  -- Try loading from cache
  local scope = require("reposcope.providers.source").cache_scope(repo)
  local content = cache_get_ram(owner, repo_name, scope)
  if not content then
    notify("[reposcope] README not cached for: " .. repo_name, 3)
    content = cache_get_file(owner, repo_name, scope)
    if not content then
      notify("[reposcope] README not filecached for: " .. repo_name, 3)
      content = "README not cached yet."
    end
  end

  -- Open in browser if HTML-like
  if content:match("<html>") or content:match("<head>") or content:match("<body>") or content:match("<div>") then
    local url, err = require("reposcope.providers.urls").page(repo)
    if not url then
      notify("[reposcope] Cannot open the repository page: " .. err, 4)
      return
    end
    os.open_url(url)
    return
  end

  local lines = require("reposcope.utils.text").split_lines(content)

  -- The name may be taken: by this README, opened before, or by that of another owner's repository of the same name.
  -- What is in there may have been edited, so it is never written over.
  local base = "reposcope://README.md (" .. repo_name .. ")"
  local name, count = base, 1
  local taken = _buffer_named(name)
  while taken do
    if vim.api.nvim_buf_is_loaded(taken) and vim.deep_equal(vim.api.nvim_buf_get_lines(taken, 0, -1, false), lines) then
      vim.bo[taken].buflisted = true
      return
    end
    count = count + 1
    name = base .. " " .. count
    taken = _buffer_named(name)
  end

  local buf = nvim_create_buf(true, false) -- No window attached
  nvim_buf_set_lines(buf, 0, -1, false, lines)

  -- Annotate buffer
  nvim_buf_set_name(buf, name)

  vim.bo[buf].filetype = "markdown"
  vim.bo[buf].modifiable = true
  vim.bo[buf].readonly = false
  --vim.bo[buf].buftype = ""
  -- Filled, not edited: a modified buffer the user never touched would hold up `:qa`, and `:wqa` fails on its name.
  vim.bo[buf].modified = false
end

return M
