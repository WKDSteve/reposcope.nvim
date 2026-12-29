---@module 'reposcope.state.query_stats'
---@brief Tracks how often each search query has been run, persisted across sessions.
---@description
--- Every real search (`prompt_input.on_enter`) increments a persisted counter
--- keyed by the exact built query string via `M.record`. Backs
--- `:Reposcope queries` (top-N by frequency), the query-history companion to
--- repository favorites (`state.favorites_state`).
---
--- Same persistence conventions as `state.session_state`/`state.favorites_state`:
--- a single JSON file under the plugin's cache directory, `safe_mkdir` before
--- writing, `pcall`-wrapped `io.open`/read/write/close, errors reported via
--- `utils.debug.notify`.

---@class QueryStats : QueryStatsModule
local M = {}

local get_query_stats_path = require("reposcope.config").get_query_stats_path
local notify = require("reposcope.utils.debug").notify
local is_readable_file = require("lib.nvim.fs.is_readable_file")
local fs_read = require("lib.nvim.fs.read")
local fs_json = require("lib.nvim.fs.json")

---@type table<string, integer>|nil
local _cache = nil
---The last write failed, so the memory knows more than the file.
---@type boolean
local _unsaved = false
---The file could not be read, so the memory holds only what this session counted on top of it.
---@type boolean
local _blind = false

---@internal
---@param path string
---@return table|nil on_disk
---@return boolean unread  the file is there but cannot be read
local function read_disk(path)
  local stat, _, code = (vim.uv or vim.loop).fs_stat(path)
  if not stat then return nil, code ~= "ENOENT" end
  local decoded, err = fs_json.read(path)
  if type(decoded) == "table" then return decoded, false end
  return nil, tostring(err):find("^read failed") ~= nil
end

---@internal
---@param raw string
---@return boolean
local function is_table(raw)
  local decoded = require("lib.nvim.json").decode((raw:gsub("^\239\187\191", "")))
  return type(decoded) == "table"
end

---Loads query run-counts from disk (cached after first call).
---
--- A decode failure on an existing file is not the same situation as no
--- file existing at all: `M.record()` always rewrites the WHOLE file via
--- `_save()`, so falling straight through to an empty table here means the
--- very next recorded query silently replaces a corrupt file with a
--- single-entry table -- the whole query-frequency history gone with no
--- trace it ever existed. The original bytes are backed up once, so "the
--- file was briefly unreadable" never turns into "the history is gone".
---@return table<string, integer>
function M.load()
  if _cache then return _cache end

  local path = get_query_stats_path()
  _blind = false
  if not is_readable_file(path) then
    local _, unread = read_disk(path)
    _blind = unread
    _cache = {}
    return _cache
  end

  local decoded, err = fs_json.read(path)
  if not decoded or type(decoded) ~= "table" then
    _blind = tostring(err):find("^read failed") ~= nil
    local raw = fs_read(path)
    if raw and raw ~= "" then
      notify("[reposcope] Query stats file is corrupt or invalid JSON: " .. tostring(err), 4)
      local _, backup, kerr = require("reposcope.utils.may_replace")(path, is_table)
      if backup then
        notify("[reposcope] Corrupt query stats file kept at " .. backup, 4)
      else
        notify("[reposcope] Failed to back up corrupt query stats file: " .. tostring(kerr), 4)
      end
    end
    _cache = {}
    return _cache
  end

  _cache = decoded
  return _cache
end

---@private
---@internal
---Writes the current in-memory query stats to disk.
---@return boolean success
local function _save()
  local path = get_query_stats_path()
  local safe, kerr = false, "the file could not be read" ---@type boolean, string?
  if not _blind then
    local _
    safe, _, kerr = require("reposcope.utils.may_replace")(path, is_table)
  end
  if not safe then
    notify("[reposcope] Query stats not saved, the file stays as it is: " .. tostring(kerr), 4)
    _unsaved = true
    return false
  end
  local ok, err = fs_json.write(path, _cache or {})
  if not ok then
    notify("[reposcope] Failed to write query stats file: " .. tostring(err), 4)
    _unsaved = true
    return false
  end

  _unsaved = false
  return true
end

---@private
---@internal
---Takes over what is on disk before a change: another Neovim may have saved since `load()`, and the whole file is
---rewritten. A file that is gone or unreadable changes nothing, the memory is the better copy then.
---@return table<string, integer>
local function _refresh()
  local stats = _cache or M.load()
  if _blind then
    local on_disk, unread = read_disk(get_query_stats_path())
    if on_disk then
      for query, count in pairs(stats) do
        on_disk[query] = (tonumber(on_disk[query]) or 0) + count
      end
      stats = on_disk
      _cache = stats
    end
    _blind = unread
    return stats
  end
  if _unsaved then return stats end
  local on_disk = is_readable_file(get_query_stats_path()) and fs_json.read(get_query_stats_path()) or nil
  if type(on_disk) == "table" then
    stats = on_disk
    _cache = stats
  end
  return stats
end

---Increments the persisted run-count for `query`. No-op for an empty/invalid query.
---@param query string
---@return nil
function M.record(query)
  if type(query) ~= "string" or query == "" then return end

  local stats = _refresh()
  stats[query] = (stats[query] or 0) + 1
  _save()
end

---Returns the top `n` queries by run count, most-frequent first (ties broken
--- alphabetically for a stable order).
---@param n integer
---@return { query: string, count: integer }[]
function M.top(n)
  local stats = M.load()

  local list = {}
  for query, count in pairs(stats) do
    list[#list + 1] = { query = query, count = count }
  end

  table.sort(list, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.query < b.query
  end)

  local top = {}
  for i = 1, math.min(n, #list) do
    top[i] = list[i]
  end
  return top
end

---Removes all recorded query stats.
---@return nil
function M.clear_all()
  _cache = {}
  _blind = false
  _save()
end

return M
