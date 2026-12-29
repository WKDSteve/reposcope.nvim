---@module 'reposcope.state.favorites_state'
---@brief Persists favorite repositories (metadata + README) across sessions.
---@description
--- A favorite is a lightweight snapshot of a `Repository` (owner, name,
--- description, html_url, default_branch, stargazers_count) plus, if already
--- cached, its README content: metadata and the matching README are persisted
--- together, so a favorite is self-contained and doesn't need a live re-fetch
--- to be useful later (e.g. as a start view).
---
--- A favorite is identified by its provider (plus `base_url` for an own
--- instance) and `owner/name`. Entries saved before that are assigned on read
--- from their URL (`providers.source.of_favorite`); a save records it only when
--- the URL proves it. Entries and fields this version does not know are kept.
---
--- Stored as a single JSON file under `stdpath("data")`, not the cache: the
--- user made this list, emptying the cache must not take it. A file from the
--- former place is moved over on first use. Follows the same conventions as `state.session_state` (`safe_mkdir` before
--- writing, errors reported via `utils.debug.notify`). A corrupt file is
--- backed up before being replaced (`utils.may_replace`, as in
--- `cache.readme_cache`/`state.query_stats`).
--- Loaded once and cached in memory; `toggle()` re-reads the file (a second
--- Neovim may have changed it) and re-saves immediately, so a crash never
--- loses more than the single most recent change.

---@class FavoritesState : FavoritesStateModule
local M = {}

local get_favorites_path = require("reposcope.config").get_favorites_path
local get_legacy_favorites_path = require("reposcope.config").get_legacy_favorites_path
local notify = require("reposcope.utils.debug").notify
local readme_cache_get = require("reposcope.cache.readme_cache").get
local is_readable_file = require("lib.nvim.fs.is_readable_file")
local fs_read = require("lib.nvim.fs.read")
local fs_json = require("lib.nvim.fs.json")
local source = require("reposcope.providers.source")

---@type FavoriteRepo[]|nil
local _cache = nil
---Changes the file does not have yet, because it could not be read or written: each one is applied again to what the
---file holds by then.
---@type (fun(favs: FavoriteRepo[]): FavoriteRepo[])[]
local _pending = {}

---@private
---@internal
---Whether this is a favorites file. A JSON object is none (a later format, or another file): an entry appended to it
---would neither be found again nor leave the object as it was.
---@param decoded any
---@return boolean
local function is_favorites(decoded) return type(decoded) == "table" and (next(decoded) == nil or vim.islist(decoded)) end

---@private
---@internal
---@param raw string
---@return boolean
local function decodes(raw) return is_favorites(require("lib.nvim.json").decode((raw:gsub("^\239\187\191", "")))) end

---@private
---@internal
---@param path string
---@return FavoriteRepo[]|nil on_disk
---@return string|nil broken The file was read and is no favorites file: why
local function read_disk(path)
  if not is_readable_file(path) then return nil end
  local decoded, err = fs_json.read(path)
  if decoded and is_favorites(decoded) then return next(decoded) and decoded or {} end
  if tostring(err):find("^read failed") then return nil end
  return nil, err and tostring(err) or "not a list"
end

---@private
---@internal
---Moves the favorites of the former place below the cache directory to where they live now. A file that is already
---there wins, and `excl` keeps a second Neovim that moves at the same time from writing over it.
---@return string path The file to read: the former one when it could not be moved
local function _migrate()
  local path, legacy = get_favorites_path(), get_legacy_favorites_path()
  if vim.uv.fs_stat(path) or not is_readable_file(legacy) then return path end

  pcall(vim.fn.mkdir, vim.fs.dirname(path), "p")
  local flags = { excl = true } ---@type table
  local copied, err = vim.uv.fs_copyfile(legacy, path, flags)
  if copied then
    vim.uv.fs_unlink(legacy)
    return path
  end
  if vim.uv.fs_stat(path) then return path end
  notify("[reposcope] Failed to move the favorites out of the cache directory: " .. tostring(err), 4)
  return legacy
end

---Loads favorites from disk (cached after first call).
---
--- The whole file is rewritten on every change, so a file that does not decode is copied beside itself first (each
--- broken version once), and one that cannot be read is never replaced: `_save()` refuses, and the next change is
--- made to what the file holds once it can be read again.
---@return FavoriteRepo[]
function M.load()
  if _cache then return _cache end

  local path = _migrate()
  local on_disk, broken = read_disk(path)
  local raw = broken and fs_read(path)
  if raw and raw ~= "" then
    notify("[reposcope] Favorites file is corrupt or invalid JSON: " .. broken, 4)
    local _, backup, kerr = require("reposcope.utils.may_replace")(path, decodes)
    if backup then
      notify("[reposcope] Corrupt favorites file kept at " .. backup, 4)
    else
      notify("[reposcope] Failed to back up corrupt favorites file: " .. tostring(kerr), 4)
    end
  end

  local favs = on_disk or {}
  _cache = favs
  return favs
end

---@private
---@internal
---Takes over what is on disk before a change: another Neovim may have saved since `load()`, and the whole file is
---rewritten. A file that is gone or unreadable changes nothing, the memory is the better copy then.
---@return FavoriteRepo[]
local function _refresh()
  local favs = _cache or M.load()
  local on_disk = read_disk(get_favorites_path())
  if on_disk then
    for _, change in ipairs(_pending) do
      on_disk = change(on_disk)
    end
    favs = on_disk
    _cache = favs
  end
  return favs
end

---@private
---@internal
---Writes the current in-memory favorites list to disk.
---@param change fun(favs: FavoriteRepo[]): FavoriteRepo[] What was just done to it, kept until it is saved
---@return boolean success
local function _save(change)
  _pending[#_pending + 1] = change
  local path = get_favorites_path()
  local safe, _, kerr = require("reposcope.utils.may_replace")(path, decodes)
  if not safe then
    notify("[reposcope] Favorites not saved, the file stays as it is: " .. tostring(kerr), 4)
    return false
  end
  for _, fav in ipairs(_cache or {}) do
    local found = type(fav) == "table" and fav.provider == nil and source.from_url(fav.html_url) or nil
    if found then
      fav.provider, fav.base_url = found.provider, found.base_url
    end
  end
  local ok, err = fs_json.write(path, _cache or {})
  if not ok then
    notify("[reposcope] Failed to write favorites file: " .. tostring(err), 4)
    return false
  end

  _pending = {}
  return true
end

---@private
---@internal
---@param fav table
---@param owner string
---@param name string
---@param scope string
---@return boolean
local function _matches(fav, owner, name, scope)
  return type(fav) == "table"
    and fav.owner == owner
    and fav.name == name
    and source.scope(source.of_favorite(fav)) == scope
end

---Checks whether a repository is favorited.
---@param owner string
---@param name string
---@param src? RepoSource Where the repository lives (default: the active provider)
---@return boolean
function M.is_favorite(owner, name, src)
  local favs = M.load()
  local scope = source.scope(src or source.active())
  for i = 1, #favs do
    if _matches(favs[i], owner, name, scope) then return true end
  end
  return false
end

---Toggles a repository's favorite status. Adding a favorite snapshots its
--- metadata and (if already cached) its README content; removing drops the
--- entry entirely.
---@param repo Repository
---@return boolean is_favorite_now
function M.toggle(repo)
  local owner = repo.owner and repo.owner.login
  local name = repo.name
  local src = source.of(repo)
  local scope = source.scope(src)
  -- What the user toggles is the state they see, not one another Neovim made of it meanwhile.
  local adding = not M.is_favorite(owner, name, src)
  _refresh()

  local function without(favs)
    return vim.tbl_filter(function(fav) return not _matches(fav, owner, name, scope) end, favs)
  end
  if not adding then
    _cache = without(_cache)
    _save(without)
    return false
  end
  if M.is_favorite(owner, name, src) then return true end

  local entry = {
    -- A URL on an unknown host stays unassigned: written as "github" it would be asked there from then on.
    provider = not src.unknown_host and src.provider or nil,
    base_url = src.base_url,
    owner = owner,
    name = name,
    description = repo.description,
    html_url = repo.html_url,
    default_branch = repo.default_branch,
    stargazers_count = repo.stargazers_count,
    readme = readme_cache_get(owner, name, scope),
  }
  local function with(favs)
    favs = without(favs)
    favs[#favs + 1] = entry
    return favs
  end
  _cache = with(_cache)
  _save(with)
  return true
end

---Type of the fields the readers of `list()` use.
local FIELDS = {
  owner = "string",
  name = "string",
  description = "string",
  html_url = "string",
  default_branch = "string",
  stargazers_count = "number",
  readme = "string",
}

---Returns a deep copy of the persisted favorites that name a repository. An entry that does not, and a field of
---another type (a JSON null, a hand-made edit), stay in the file and are left out here.
---@return FavoriteRepo[]
function M.list()
  local list = {}
  for _, fav in ipairs(M.load()) do
    if type(fav) == "table" then
      local copy = vim.deepcopy(fav)
      for field, kind in pairs(FIELDS) do
        if type(copy[field]) ~= kind then copy[field] = nil end
      end
      if (copy.owner or "") ~= "" and (copy.name or "") ~= "" then list[#list + 1] = copy end
    end
  end
  return list
end

---Removes all favorites.
---@return nil
function M.clear_all()
  -- Else the former file would stay behind, and be moved over as soon as the new one is gone.
  _migrate()
  _cache, _pending = {}, {}
  _save(function() return {} end)
end

return M
