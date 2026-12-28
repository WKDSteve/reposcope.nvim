---@module 'reposcope.controllers.start_view_controller'
---@brief Populates the repository list with favorites on a fresh UI open.
---@description
--- Reposcope used to always start from an empty prompt and an empty list —
--- every `:Reposcope start` began at zero, even with favorites already
--- persisted. `M.show_favorites_if_any()`, called once from `init.open_ui()`,
--- converts the persisted favorites into a `Repository[]` and feeds them
--- through the exact same display path a real search result would use
--- (`repository_cache.set` + `list_controller.display_repositories`), so
--- list navigation, README preview, sorting and filtering all work
--- identically on the start view as on a real search result.
---
--- Favorite READMEs were already snapshotted at toggle time
--- (`favorites_state.toggle`), so they're pre-warmed into `readme_cache`'s
--- RAM store before the first `fetch_readme_for_selected()` call — the
--- existing `readme_manager` already checks the cache before ever hitting
--- the network (`has(owner, repo_name)`), so this needs no special-cased
--- preview path; the win is automatic.

---@class StartViewController : StartViewControllerModule
local M = {}

local favorites_state = require("reposcope.state.favorites_state")
local repository_cache = require("reposcope.cache.repository_cache")
local source = require("reposcope.providers.source")
local readme_cache = require("reposcope.cache.readme_cache")
local list_controller = require("reposcope.controllers.list_controller")
local forget_filter_and_sort = require("reposcope.ui.prompt.prompt_input").forget_filter_and_sort
local notify = require("reposcope.utils.debug").notify

---@private
---@internal
---@param fav FavoriteRepo
---@return Repository
local function to_repository(fav)
  return {
    name = fav.name,
    description = fav.description,
    html_url = fav.html_url,
    owner = { login = fav.owner },
    default_branch = fav.default_branch,
    stargazers_count = fav.stargazers_count,
    reposcope_source = source.of_favorite(fav),
  }
end

---Populates the list with favorited repositories, if any, and warms the
--- preview for the first entry. No-op (returns `false`) if there are none —
--- the caller falls back to the normal empty-prompt start.
---@return boolean shown
function M.show_favorites_if_any()
  local favorites = favorites_state.list()
  if #favorites == 0 then return false end

  ---@type Repository[]
  local items = {}
  for i, fav in ipairs(favorites) do
    items[i] = to_repository(fav)
    local scope = source.cache_scope(items[i])
    -- The snapshot is from the day of favoriting: it must not hide a README that was fetched since.
    if fav.readme and not readme_cache.get(fav.owner, fav.name, scope) then
      readme_cache.set_ram(fav.owner, fav.name, fav.readme, scope)
    end
  end

  repository_cache.set({ total_count = #items, items = items }, true)
  repository_cache.origin = "favorites"
  forget_filter_and_sort()
  -- A new result set starts at its first entry. The row the former search had
  -- selected (kept across close/open) may not exist among the favorites, and
  -- then no README was previewed at all.
  require("reposcope.state.ui.ui_state").list.last_selected_line = 1
  require("reposcope.ui.list.list_window").highlighted_line = 1
  list_controller.display_repositories()
  require("reposcope.controllers.provider_controller").fetch_readme_for_selected()

  notify(("[reposcope] Showing %d favorite%s"):format(#items, #items == 1 and "" or "s"), 2)
  return true
end

return M
