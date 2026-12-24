---@module 'reposcope.controllers.list_controller'
---@brief Manages the interaction between the state and list UI.
---@description
--- The ListController is responsible for displaying the list of repositories
--- based on the current state. It does not perform API requests but only manages
--- the UI and the state interaction.

---@class ListController : ListControllerModule
local M = {}

-- UI Components (List Window and Management)
local open_window = require("reposcope.ui.list.list_window").open_window
local clear_list = require("reposcope.ui.list.list_manager").clear_list
local show_list = require("reposcope.ui.list.list_manager").show_list
local ui_state = require("reposcope.state.ui.ui_state")
local list_config = require("reposcope.ui.list.list_config")
-- State Management (Repositories State)
local repository_cache_get = require("reposcope.cache.repository_cache").get
-- Utility Modules (Text Manipulation, Debugging)
local cut_text_for_line = require("reposcope.utils.text").cut_text_for_line
local notify = require("reposcope.utils.debug").notify

---Displays the list of repositories from the state. Does nothing while the UI is closed (a search answered after the
--- close, a `:Reposcope filter` without it): a list window alone has no key that closes it. The next start draws them.
---@return nil
function M.display_repositories()
  if ui_state.is_closed() then return end

  if not open_window() then
    notify("[reposcope] List window initialization failed.", 4)
    return
  end

  ---@type RepositoryResponse
  local json_data = repository_cache_get()
  if not json_data or not json_data.items then
    notify("[reposcope] No repositories loaded.", 3)
    clear_list()
    return
  end

  -- A favorited row gets `favorite_mark` drawn in front of it (inline virtual text, list_window.mark_favorites),
  -- which takes columns of the window: every row leaves room for it, since a toggle redraws the marks only.
  local mark = require("reposcope.config").get_option("favorite_mark")
  local mark_width = type(mark) == "string" and vim.fn.strdisplaywidth(mark) or 0
  local list_width = math.floor(list_config.width - 1) - mark_width

  -- Prepare local aliases for hot-loop efficiency
  ---@type Repository[]
  local items = json_data.items or {} -- Safely fallback to empty table
  local linebuf = {} -- Preallocated line buffer (avoids table.insert overhead)
  local fmt = string.format -- Localize string.format to reduce global lookups
  local cut = cut_text_for_line -- Local alias for line trimming function

  for i = 1, #items do
    local repo = items[i]

    local owner = (repo.owner and repo.owner.login) or "Unknown"
    local name = repo.name or "No name"
    local desc = repo.description

    if type(desc) ~= "string" then
      notify(fmt("[reposcope] Skipped invalid repo description for %s/%s (type: %s)", owner, name, type(desc)), 3)
      desc = "No description"
    end

    local line = fmt("%s/%s: %s", owner, name, desc)
    linebuf[#linebuf + 1] = cut(0, list_width, line)
  end

  show_list(linebuf)
end

return M
