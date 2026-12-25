---@module 'reposcope.providers.github.readme.readme_manager'
---@brief Controls fetching and caching of repository README files
---@description
--- This module coordinates the download and caching of README files using
--- the readme_fetcher module. It checks for cached data and handles UI updates
--- after successfully retrieving README content, either from RAM, file, or network.
---
---All readme fetch calls must go through this manager to ensure
--- proper lifecycle tracking via UUIDs and `request_state`. This ensures
--- that requests are not duplicated and are tracked cleanly.
--- The manager performs UUID validation, request registration, and
--- fallback handling on failure.

---@class ReadmeManager : ReadmeManagerModule
local M = {}

-- Debugging and Utilities
local notify = require("reposcope.utils.debug").notify
local generate_uuid = require("reposcope.utils.core").generate_uuid
local metrics = require("reposcope.utils.metrics")
local request_state = require("reposcope.state.requests_state")
-- Readme Utilities and Cache
local readme_fetch_api = require("reposcope.providers.github.readme.readme_fetcher").fetch_api
local readme_fetch_raw = require("reposcope.providers.github.readme.readme_fetcher").fetch_raw
local set_ram = require("reposcope.cache.readme_cache").set_ram
local set_file = require("reposcope.cache.readme_cache").set_file
local set_updated_at = require("reposcope.cache.readme_cache").set_updated_at
local has = require("reposcope.cache.readme_cache").has
local has_fresh = require("reposcope.cache.readme_cache").has_fresh
local get_selected_repo = require("reposcope.cache.repository_cache").get_selected
-- UI related
local update_preview = require("reposcope.ui.preview.preview_manager").update_preview
local inject_content = require("reposcope.ui.preview.preview_manager").inject_content
local clear_preview = require("reposcope.ui.preview.preview_manager").clear_preview
local ui_state = require("reposcope.state.ui.ui_state")
local get_option = require("reposcope.config").get_option
local urls_scope = require("reposcope.providers.urls").scope
local cache_scope = require("reposcope.providers.source").cache_scope

-- Shown in the preview when a repository has no README we can reach. Plenty of
-- repositories simply do not carry one, so this is an ordinary outcome of
-- walking the list — not an error worth a message of its own.
local UNAVAILABLE_MSG = "README from this repository couldn't be fetched."

---@private
---@internal
---Whether `owner/repo_name` is still the selected entry.
---@param owner string
---@param repo_name string
---@return boolean
local function _is_selected(owner, repo_name, key)
  local selected = get_selected_repo()
  return selected ~= nil
    and selected.name == repo_name
    and selected.owner ~= nil
    and selected.owner.login == owner
    and cache_scope(selected) == key
end

---@private
---@internal
---The provider on its host, as the README cache files it. An answer that comes after a switch would be filed (and
---later shown) as the README of the same `owner/repo` on the new one.
---@return string
local function _scope() return urls_scope(get_option("provider")) end

---@private
---@internal
---Puts `UNAVAILABLE_MSG` in the preview, but only while `owner/repo_name` is
--- still the selected entry: a fetch that fails after the user has already
--- moved on must not paint over the README of whatever they moved to.
---@param owner string
---@param repo_name string
---@return nil
local function _show_unavailable(owner, repo_name, key)
  if not _is_selected(owner, repo_name, key) then return end

  local buf = ui_state.buffers.preview
  if not buf then return end

  clear_preview() -- Drops a drawn README image along with the old text
  inject_content(buf, { UNAVAILABLE_MSG }, "text")
end

---@private
---@internal
---@param owner string
---@param repo_name string
---@param branch string
---@param uuid string
---@param updated_at string|nil
---@param scope string `_scope()` when the README was asked for
---@return nil
local function _fetch_from_api(owner, repo_name, branch, uuid, updated_at, scope, key)
  readme_fetch_api(owner, repo_name, branch, function(success, content, err)
    if not success or not content then
      notify("[reposcope] API README fetch failed for " .. owner .. "/" .. repo_name .. ": " .. (err or "not found"), 2)
      request_state.end_request(uuid)
      vim.schedule(function() _show_unavailable(owner, repo_name, key) end)
      return
    end

    vim.schedule(function()
      request_state.end_request(uuid)
      if _scope() ~= scope then return end
      set_ram(owner, repo_name, content, key)
      set_file(owner, repo_name, content, key)
      set_updated_at(owner, repo_name, updated_at, key)
      -- Cached either way, but the preview belongs to the entry selected by now.
      if _is_selected(owner, repo_name, key) then update_preview(owner, repo_name, key) end
    end)
  end)
end

---@private
---@internal
---@param repo Repository
---@param owner string
---@param repo_name string
---@return nil
local function _record_metrics(repo, owner, repo_name)
  local uuid = generate_uuid()
  local ok, source = has(owner, repo_name, cache_scope(repo))

  if not ok or not metrics.record_metrics() then return end

  if source == "ram" then
    metrics.increase_cache_hit(uuid, repo_name, source, "readme_manager", repo.html_url)
  elseif source == "file" then
    metrics.increase_fcache_hit(uuid, repo_name, source, "readme_manager", repo.html_url)
  end
end

---@private
---@internal
---Checks whether a string looks like an `http(s)://` URL.
---@param url string
---@return boolean
local function is_valid_url(url) return type(url) == "string" and url:match("^https?://") end

---@private
---@internal
---Whether `repo`'s README has to be fetched through the API rather than the
--- raw host. `raw.githubusercontent.com` answers 404 for a private repository
--- even when the request carries credentials — it does not honor them the way
--- `api.github.com` does — so for those the raw attempt is a process spawn
--- that cannot succeed, paid on every list step. The API is the only path that
--- works, so take it directly. An own instance (`providers.github.base_url`)
--- answers its raw route with a redirect or a login page, never reliably with
--- the file, so it is asked through the API as well.
---@param repo Repository
---@return boolean
local function needs_api(repo)
  return repo.private == true or require("reposcope.providers.urls").override("github") ~= nil
end

---Fetches and caches (RAM + file) `repo`'s README in the background, without
--- touching the preview window or `request_state` — for pre-caching upcoming
--- list entries (`repository_ui_loader`'s post-search warm-up), not the
--- current selection. No-op if already fresh, or if the fetch fails
--- (silent: this is a background optimization, not a user-facing action —
--- a normal fetch still happens if/when the repository is actually selected).
---
---One request per repository, deliberately: no raw-then-API retry, since the
--- point is to be cheap. Private repositories go to the API instead of the raw
--- host rather than in addition to it (see `needs_api`) — before that they
--- were never pre-cached at all, because the only request they made was the
--- one that always 404s.
---`on_done` (optional) is told how it ended: `true` when the README is cached
--- afterwards (fetched now, or already fresh), `false` when it is not. Always
--- called on the main loop. `repo.prefer_api` forces the API route (the raw
--- host only knows the one spelling `README.md`, the API resolves whatever the
--- repository calls its README), for a caller that has no repository record.
---@param repo Repository
---@param on_done? fun(ok: boolean): nil
---@return nil
function M.prefetch(repo, on_done)
  local function finish(ok)
    if on_done then vim.schedule(function() on_done(ok) end) end
  end

  if not repo or not repo.name or not repo.owner or not repo.owner.login then return finish(false) end

  local owner = repo.owner.login
  local repo_name = repo.name
  local branch = repo.default_branch or "main"
  local key = cache_scope(repo)
  local scope = _scope()

  if has_fresh(owner, repo_name, repo.updated_at, key) then return finish(true) end

  local urls = require("reposcope.providers.github.readme.readme_urls").get_urls(owner, repo_name, branch)
  if not is_valid_url(urls.raw) then return finish(false) end

  local function store(success, content)
    if not success or not content then return finish(false) end
    vim.schedule(function()
      if _scope() ~= scope then
        if on_done then on_done(false) end
        return
      end
      set_ram(owner, repo_name, content, key)
      -- "cached" means "on disk" for `on_done`: a failed write is reported as such.
      local written = set_file(owner, repo_name, content, key) ~= false
      -- A record without `updated_at` (a caller with no repository record, see
      -- `prefer_api`) still gets a stamp: with none, a later search result
      -- carrying a real `updated_at` would find nothing to compare against and
      -- trust this entry forever.
      set_updated_at(owner, repo_name, repo.updated_at or (repo.prefer_api and "unknown" or nil), key)
      if on_done then on_done(written) end
    end)
  end

  if needs_api(repo) or repo.prefer_api == true then
    readme_fetch_api(owner, repo_name, branch, store)
  else
    readme_fetch_raw(owner, repo_name, branch, store)
  end
end

---Fetches the README for the currently selected repository
---@param uuid string
---@return nil
---@see reposcope.providers.codeberg.readme.readme_manager, reposcope.providers.gitlab.readme.readme_manager
function M.fetch_for_selected(uuid)
  if not request_state.is_registered(uuid) then return end
  if request_state.is_request_active(uuid) then return end
  request_state.start_request(uuid)

  local scope = _scope()
  local repo = get_selected_repo()
  if not repo or not repo.name or not repo.owner or not repo.owner.login then
    request_state.end_request(uuid)
    vim.schedule(function() require("reposcope.ui.preview.preview_manager").clear_preview() end)
    return
  end

  local owner = repo.owner.login
  local repo_name = repo.name
  local branch = repo.default_branch or "main"
  local key = cache_scope(repo)

  local urls = require("reposcope.providers.github.readme.readme_urls").get_urls(owner, repo_name, branch)

  if not is_valid_url(urls.raw) then
    request_state.end_request(uuid)
    vim.schedule(function() require("reposcope.ui.preview.preview_manager").clear_preview() end)
    return
  end

  if has_fresh(owner, repo_name, repo.updated_at, key) then
    _record_metrics(repo, owner, repo_name)
    request_state.end_request(uuid)
    vim.schedule(function() update_preview(owner, repo_name, key) end)
    return
  end

  if needs_api(repo) then
    _fetch_from_api(owner, repo_name, branch, uuid, repo.updated_at, scope, key)
    return
  end

  readme_fetch_raw(owner, repo_name, branch, function(success, content, err)
    if success and content then
      vim.schedule(function()
        request_state.end_request(uuid)
        if _scope() ~= scope then return end
        set_ram(owner, repo_name, content, key)
        set_file(owner, repo_name, content, key)
        set_updated_at(owner, repo_name, repo.updated_at, key)
        -- Cached either way, but the preview belongs to the entry selected by now.
        if _is_selected(owner, repo_name, key) then update_preview(owner, repo_name, key) end
      end)
    else
      -- A missing README.md on `branch` is the common case here, not a fault:
      -- report it to dev mode only and let the API fallback have its turn. It
      -- is the fallback that decides whether the user sees anything.
      notify("[reposcope] Raw README fetch failed for " .. owner .. "/" .. repo_name .. ": " .. (err or "not found"), 2)
      _fetch_from_api(owner, repo_name, branch, uuid, repo.updated_at, scope, key)
    end
  end)
end

return M
