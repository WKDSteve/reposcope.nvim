---@module 'reposcope.cache.readme_cache'
---@brief Manages caching of README files (RAM and file-based)
---@description
--- This module handles in-memory and file-based caching for repository README content.
--- It supports checking for cache hits, writing to disk, and clearing entries or the entire cache.
--- Used internally to reduce redundant network requests and improve performance.
---
--- Freshness metadata (`has_fresh`/`set_updated_at`) is a lightweight sidecar
--- JSON file (`config.get_readme_meta_path()`), keyed the same way as the RAM
--- cache, mapping "owner/repo" to the repository's `updated_at` (or
--- provider-equivalent) value *at the time its README was cached*. The
--- actual `.md` files stay pure content — no wrapping metadata — so they
--- remain directly readable/editable, matching the existing UX.

---@class ReadmeCache : ReadmeCacheModule
local M = {}

-- Vim Utilities
local readdir = vim.fn.readdir
-- Config Module
local config = require("reposcope.config")
local get_readme_filecache_dir = config.get_readme_filecache_dir
local get_readme_meta_path = config.get_readme_meta_path
-- Utility Modules
local notify = require("reposcope.utils.debug").notify
-- lib.nvim
local is_readable_file = require("lib.nvim.fs.is_readable_file")
local fs_read = require("lib.nvim.fs.read")
local write_atomic = require("lib.nvim.fs.write.atomic")
local fs_json = require("lib.nvim.fs.json")

M.readme_cache = {}

---@private
---@internal
---Same `owner/repo_name` pair can exist on more than one provider (GitHub,
---GitLab, Codeberg) with unrelated content. Without the active provider in
---the key/path, switching providers would silently serve a cached README
---fetched from a different backend for the same owner/name (PERF-46: the
---key must include every parameter that affects the result).
---The same holds for a provider moved to another host (`providers.<name>.base_url`),
---so the key names the host then; on the public one it is the plain provider name.
---@return string
local function _get_scope() return require("reposcope.providers.urls").scope(config.get_option("provider")) end

---@private
---@internal
---@param owner string
---@param repo_name string
---@param scope? string Provider scope of the repository (default: the active provider)
---@return string
local function _get_key(owner, repo_name, scope) return (scope or _get_scope()) .. "/" .. owner .. "/" .. repo_name end

---@private
---@internal
---One path segment's worth of a name that came off the network.
---
---`owner` and `repo_name` are fields of an API response, and they are
---concatenated into a filesystem path below. No real GitHub name can contain a
---separator, but "the server would never send that" is the assumption a cache
---directory should not be resting on: a hostile or compromised host answering
---with `..` or `a/../../b` would otherwise write outside the cache. Anything
---that is not a plain name character is replaced (see `exact`), and a segment that
---is only dots is refused outright.
---@param part string
---@param exact? boolean Keep distinct names distinct (owner and repository).
---@return string
local function _safe_segment(part, exact)
  -- With `exact` each other byte is spelled out, so `group/sub` and `group_sub` do not share a file.
  local cleaned = tostring(part or ""):gsub(
    "[^%w%._%-]",
    function(c) return exact and ("~%02x"):format(c:byte()) or "_" end
  )
  if cleaned == "" or cleaned:match("^%.+$") then return "_" end
  return cleaned
end

---@private
---@internal
---Provider-qualified for the same reason as `_get_key` above: the on-disk
---cache must not conflate two different providers' READMEs for the same
---owner/repo_name.
---@param owner string
---@param repo_name string
---@param scope? string
---@return string
local function _get_file_path(owner, repo_name, scope)
  return get_readme_filecache_dir()
    .. "/"
    .. _safe_segment(scope or _get_scope())
    .. "__"
    .. _safe_segment(owner, true)
    .. "__"
    .. _safe_segment(repo_name, true)
    .. ".md"
end

---@type table<string, string>|nil
local _meta = nil

---READMEs whose last write failed: the file is still the older text, so the newer stamp stays in memory.
---@type table<string, true|nil>
local _file_outdated = {}

---@internal
---@param raw string
---@return boolean
local function is_table(raw)
  local decoded = require("lib.nvim.json").decode((raw:gsub("^\239\187\191", "")))
  return type(decoded) == "table"
end

---The metadata file could not be read: `_meta` holds only what this session added.
local _meta_blind = false

---@private
---@internal
---Loads the freshness-metadata file from disk (cached after first call).
---
--- A decode failure on an existing file is not the same situation as no
--- file existing at all: `_save_meta()` always rewrites the WHOLE file, so
--- falling straight through to an empty table here means the very next
--- `set_updated_at()` call silently replaces a corrupt metadata file with a
--- single-entry table -- every previously recorded freshness marker gone
--- with no trace it ever existed (each loses its `has_fresh` check and
--- looks stale until the README is refetched). The original bytes are
--- backed up once, so "the file was briefly unreadable" never turns into
--- "the freshness history is gone" (ERR-11, same idiom as
--- state.favorites_state/state.query_stats).
---@return table<string, string>
local function _load_meta()
  if _meta then return _meta end

  local path = get_readme_meta_path()
  _meta_blind = false
  if not is_readable_file(path) then
    local stat, _, code = (vim.uv or vim.loop).fs_stat(path)
    _meta_blind = stat ~= nil or code ~= "ENOENT"
    _meta = {}
    return _meta
  end

  local decoded, err = fs_json.read(path)
  if not decoded or type(decoded) ~= "table" then
    _meta_blind = tostring(err):find("^read failed") ~= nil
    local raw = fs_read(path)
    if raw and raw ~= "" then
      notify("[reposcope] README freshness metadata is corrupt or invalid JSON: " .. tostring(err), 3)
      local _, backup, kerr = require("reposcope.utils.may_replace")(path, is_table)
      if backup then
        notify("[reposcope] Corrupt README freshness metadata kept at " .. backup, 3)
      else
        notify("[reposcope] Failed to back up corrupt README freshness metadata file: " .. tostring(kerr), 3)
      end
    end
    _meta = {}
    return _meta
  end

  _meta = decoded
  return _meta
end

---@private
---@internal
---Writes the freshness metadata to disk. With `key` only that entry changes and the rest of the file stays as it is
---there: another Neovim may have recorded READMEs since `_load_meta()`, and an entry lost here is a README trusted
---forever. Those foreign entries are not taken into memory, where the RAM copies of this session are older.
---@param key? string
---@return boolean success
local function _save_meta(key)
  local path = get_readme_meta_path()
  local data = _meta or {}
  if key then
    local on_disk, read_err
    if is_readable_file(path) then
      on_disk, read_err = fs_json.read(path)
    end
    if type(on_disk) == "table" then
      if _meta_blind then
        for other, stamp in pairs(data) do
          on_disk[other] = stamp
        end
        _meta, _meta_blind = on_disk, false
      end
      on_disk[key] = data[key]
      data = on_disk
    elseif tostring(read_err):find("^read failed") or (_meta_blind and not is_readable_file(path)) then
      local stat, _, code = (vim.uv or vim.loop).fs_stat(path)
      if stat or code ~= "ENOENT" then
        notify("[reposcope] README freshness metadata not saved, the file cannot be read", 3)
        return false
      end
      _meta_blind = false
    end
  end
  local safe, _, kerr = require("reposcope.utils.may_replace")(path, is_table)
  if not safe then
    notify("[reposcope] README freshness metadata not saved, the file stays as it is: " .. tostring(kerr), 3)
    return false
  end
  local ok, err = fs_json.write(path, data)
  if not ok then
    notify("[reposcope] Failed to write README freshness metadata: " .. tostring(err), 3)
    return false
  end

  return true
end

---Returns the README content for a given repository from cache (RAM or file)
---@param owner string
---@param repo_name string
---@return string|nil
function M.get(owner, repo_name, scope)
  local ok, source = M.has(owner, repo_name, scope)
  if not ok then return nil end

  if source == "ram" then
    return M.get_ram(owner, repo_name, scope)
  elseif source == "file" then
    return M.get_file(owner, repo_name, scope)
  end
end

---Checks if a README is cached (RAM or File)
---@param owner string
---@param repo_name string
---@return boolean, "ram"|"file"|nil
function M.has(owner, repo_name, scope)
  if M.get_ram(owner, repo_name, scope) then return true, "ram" end

  if is_readable_file(_get_file_path(owner, repo_name, scope)) then return true, "file" end

  return false, nil
end

---Stores a README in RAM cache
---@param owner string
---@param repo_name string
---@return string|nil
function M.get_ram(owner, repo_name, scope) return M.readme_cache[_get_key(owner, repo_name, scope)] end

---Returns a README from RAM cache
---@param owner string
---@param repo_name string
---@param readme_text string
function M.set_ram(owner, repo_name, readme_text, scope) M.readme_cache[_get_key(owner, repo_name, scope)] = readme_text end

---Writes README content to the file cache
---@param owner string
---@param repo_name string
---@param readme_text string
---@return boolean
function M.set_file(owner, repo_name, readme_text, scope)
  local path = _get_file_path(owner, repo_name, scope)

  -- Always overwrites: every caller only reaches this after a real fetch
  -- succeeded, so an existing file here is a previous (possibly now stale,
  -- see has_fresh/set_updated_at) cache entry that must be replaced, not
  -- preserved. Replaced as a whole or not at all: written in place, a full
  -- disk or a crash left a torn README that later sessions showed as the
  -- cached one. The last line is terminated.
  local text = readme_text
  if text ~= "" and text:sub(-1) ~= "\n" then text = text .. "\n" end
  local ok, err = write_atomic(path, text, { mkdirp = true, tag = "readme" })

  _file_outdated[_get_key(owner, repo_name, scope)] = not ok or nil
  if not ok then
    notify("[reposcope] Error writing README cache: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end

  return true
end

---Where a repository's cached README lives on disk, whether or not it is
--- there yet.
---
--- Public because a consumer that wants the README as a *file* rather than as
--- a string -- hover.nvim's preview, which reads the head of a markdown file
--- -- would otherwise have to rebuild this path from the directory and the
--- naming scheme. That is a second source of truth for the layout, and it
--- falls behind the first one the moment either changes.
---@param owner string
---@param repo_name string
---@return string path
function M.file_path(owner, repo_name, scope) return _get_file_path(owner, repo_name, scope) end

---Loads README content from the file cache
---@param owner string
---@param repo_name string
---@return string|nil
function M.get_file(owner, repo_name, scope)
  local path = _get_file_path(owner, repo_name, scope)
  if not is_readable_file(path) then return nil end

  local content, err = fs_read(path)

  if not content then
    notify("[reposcope] Error reading README cache: " .. tostring(err), vim.log.levels.ERROR)
    return nil
  end

  M.readme_cache[_get_key(owner, repo_name, scope)] = content

  return content
end

---Returns the repository `updated_at` value recorded when its README was
--- last cached, or `nil` if never recorded (e.g. cached before this feature,
--- or the provider doesn't supply the field).
---@param owner string
---@param repo_name string
---@return string|nil
function M.get_cached_updated_at(owner, repo_name, scope) return _load_meta()[_get_key(owner, repo_name, scope)] end

---Records the repository `updated_at` value a README was cached under.
--- No-op for a nil/empty `updated_at` (nothing to compare against later).
---@param owner string
---@param repo_name string
---@param updated_at string|nil
---@return nil
function M.set_updated_at(owner, repo_name, updated_at, scope)
  if type(updated_at) ~= "string" or updated_at == "" then return end
  local meta = _load_meta()
  local key = _get_key(owner, repo_name, scope)
  meta[key] = updated_at
  if not _file_outdated[key] then _save_meta(key) end
end

---Like `M.has`, but additionally treats the cache as a miss when `updated_at`
--- is given and differs from the value recorded at cache time — i.e. the
--- repository changed since its README was cached, so the cached content may
--- be stale. When `updated_at` is nil/empty (provider doesn't supply it),
--- this degrades to plain `M.has` — no information to compare, so the
--- existing cache is trusted.
---@param owner string
---@param repo_name string
---@param updated_at string|nil
---@return boolean, "ram"|"file"|nil
function M.has_fresh(owner, repo_name, updated_at, scope)
  local ok, source = M.has(owner, repo_name, scope)
  if not ok then return false, nil end

  if type(updated_at) ~= "string" or updated_at == "" then return true, source end

  local cached_updated_at = M.get_cached_updated_at(owner, repo_name, scope)
  if cached_updated_at ~= nil and cached_updated_at ~= updated_at then return false, nil end

  return true, source
end

---Preloads every file-cached README into the RAM cache. NOT called from
--- `setup()` any more: it reads every cached file (O(N), unbounded, about 1 ms
--- each), while `get`/`has` already fall back to the file cache on first use.
--- Kept as an on-demand API.
---@return integer warmed Number of entries loaded into RAM
function M.warm_ram_from_file_cache()
  local dir = get_readme_filecache_dir()
  local warmed = 0

  -- The cache directory is created lazily, by the first `set_file` write
  -- (fs.write.to_file does the mkdir -p). Until someone has actually cached a
  -- README, it does not exist -- and this runs on every setup().
  --
  -- The `pcall` below does NOT cover that: `vim.fn.readdir` on a missing
  -- directory raises no Lua error, it *echoes* "E484: Can't open file <dir>"
  -- and returns an empty list. pcall reports ok=true, so the message reached
  -- the user on every single startup. Check for the directory instead.
  local stat = (vim.uv or vim.loop).fs_stat(dir)
  if not stat or stat.type ~= "directory" then return 0 end

  local ok, files = pcall(readdir, dir)
  if not ok or type(files) ~= "table" then return 0 end

  -- Filenames are `<provider>__<owner>__<repo_name>.md`. `get_ram`/`get_file`
  -- resolve the active provider from config themselves (PERF-46), so only
  -- entries for the *currently* active provider can be warmed here -- a file
  -- left over from a different provider would otherwise be read under the
  -- wrong key and warm the RAM cache with content for a provider that isn't
  -- even selected.
  local prefix = _safe_segment(_get_scope()) .. "__"

  for _, file in ipairs(files) do
    local owner, repo_name
    if vim.startswith(file, prefix) then
      owner, repo_name = file:sub(#prefix + 1):match("^(.+)__(.+)%.md$")
    end
    if owner and repo_name and not M.get_ram(owner, repo_name) then
      local content = M.get_file(owner, repo_name) -- also populates RAM as a side effect
      if content then warmed = warmed + 1 end
    end
  end

  return warmed
end

---Clears README cache for a repository (RAM, file or both)
---@param owner string
---@param repo_name string
---@param target? "ram"|"file"|"both"
---@return boolean
function M.clear(owner, repo_name, target)
  target = target or "both"
  local key = _get_key(owner, repo_name)
  local path = _get_file_path(owner, repo_name)
  local cleared = false

  if target == "ram" or target == "both" then
    if M.readme_cache[key] then
      M.readme_cache[key] = nil
      cleared = true
    end
  end

  if target == "file" or target == "both" then
    if is_readable_file(path) then
      os.remove(path)
      cleared = true
    end
  end

  if cleared then
    local meta = _load_meta()
    if meta[key] then
      meta[key] = nil
      _save_meta(key)
    end
  end

  return cleared
end

---Clears all README caches (RAM, file, and freshness metadata)
---@return boolean
function M.clear_all()
  M.readme_cache = {}
  _meta = {}
  _meta_blind = false
  _save_meta()

  local dir = get_readme_filecache_dir()
  local stat = (vim.uv or vim.loop).fs_stat(dir)

  -- Nothing on disk to clear, and readdir would echo E484 (see
  -- warm_ram_from_file_cache for why pcall does not suppress that).
  local ok, err = true, nil
  if stat and stat.type == "directory" then
    ok, err = pcall(function()
      for _, file in ipairs(readdir(dir)) do
        os.remove(dir .. "/" .. file)
      end
    end)
  end

  if not ok then notify("[reposcope] " .. err, 3) end

  collectgarbage("collect")
  return ok or false
end

return M
