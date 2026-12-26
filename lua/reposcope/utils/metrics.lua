---@module 'reposcope.utils.metrics'
---@brief Tracks and logs all API-related request metrics and cache hits in Reposcope.
---@see reposcope.types.classes.utils

---@class ReposcopeMetrics : ReposcopeMetricsModule
---@see reposcope.types.classes.utils
local M = {}

-- Vim Utilities
local fs_stat = vim.uv.fs_stat
-- lib.nvim
local is_readable_file = require("lib.nvim.fs.is_readable_file")
local fs_json = require("lib.nvim.fs.json")
-- Project Imports
local notify = require("reposcope.utils.debug").notify
local config = require("reposcope.config")

---@type ReqCount
M.req_count = {
  successful = 0, -- Successful API requests in this session
  failed = 0, -- Failed API requests in this session
  cache_hitted = 0, -- Cache hits in this session
  fcache_hitted = 0, -- Filecache hits in this session
}

---Retrieves the current session request counts
---@return RequestMetricsData
function M.get_session_requests()
  return {
    successful = M.req_count.successful,
    failed = M.req_count.failed,
    cache_hitted = M.req_count.cache_hitted,
    fcache_hitted = M.req_count.fcache_hitted,
  }
end

---Retrieves the total request counts from the file
---@return RequestMetricsData
function M.get_total_requests()
  local log_path = config.get_option("logfile_path")
  if not log_path then
    notify("[reposcope] Stats not available, logfile path invalid", 4)
    return { successful = 0, failed = 0, cache_hitted = 0, fcache_hitted = 0 }
  end

  if not is_readable_file(log_path) then return { successful = 0, failed = 0, cache_hitted = 0, fcache_hitted = 0 } end

  local file_stats = fs_stat(log_path)
  if file_stats and file_stats.size == 0 then
    return { successful = 0, failed = 0, cache_hitted = 0, fcache_hitted = 0 }
  end

  local json_data, err = fs_json.read(log_path)
  if type(json_data) ~= "table" then
    notify("[reposcope] Error reading stats file: " .. tostring(err or "not a request log"), 4)
    return { successful = 0, failed = 0, cache_hitted = 0, fcache_hitted = 0 }
  end

  local successful, failed, cache_hitted, fcache_hitted = 0, 0, 0, 0

  for _, log in pairs(json_data) do
    -- a hand-edited log can hold entries that are no objects; they count as nothing
    local kind = type(log) == "table" and log.type or nil
    if kind == "api_success" then
      successful = successful + 1
    elseif kind == "api_failed" then
      failed = failed + 1
    elseif kind == "cache_hit" then
      cache_hitted = cache_hitted + 1
    elseif kind == "filecache_hit" then
      fcache_hitted = fcache_hitted + 1
    end
  end

  return {
    successful = successful,
    failed = failed,
    cache_hitted = cache_hitted,
    fcache_hitted = fcache_hitted,
  }
end

---@private
---@internal
---Whether this is a request log: a JSON object. `null` decodes to a table shared by all of lib.nvim, and an entry
---added to a list would leave a file that is neither.
---@param decoded any
---@return boolean
local function is_log(decoded)
  return type(decoded) == "table"
    and decoded ~= require("lib.lua.null").NULL
    and (next(decoded) == nil or not vim.islist(decoded))
end

---@private
---@internal
---@param raw string
---@return boolean
local function decodes(raw) return is_log(require("lib.nvim.json").decode((raw:gsub("^\239\187\191", "")))) end

---The last reason a log file was left alone, so that not every request repeats it.
---@type table<string, string>
local _refused = {}

---@private
---@internal
---The entries of the log file, which the caller rewrites as a whole. A file that does not decode is copied beside
---itself first (`utils.may_replace`: `.corrupt`, `.corrupt.2`, …), each broken version once.
---@param log_path string
---@return table|nil logs nil when the file must stay as it is: not readable, or broken and not copied
local function read_logs(log_path)
  local decoded, read_err = fs_json.read(log_path)
  if is_log(decoded) then
    _refused[log_path] = nil
    return decoded
  end

  local safe, backup, why = require("reposcope.utils.may_replace")(log_path, decodes)
  if safe and not backup then
    -- nothing to lose only when there is nothing: a file that could not be read above but can be now has entries
    local stat = fs_stat(log_path)
    if stat and stat.size > 0 then
      safe, why = false, read_err or "it changed while it was read"
    end
  end
  if not safe then
    why = tostring(why)
    if _refused[log_path] ~= why then
      _refused[log_path] = why
      notify(("[reposcope] Request not logged, '%s' stays as it is: %s"):format(log_path, why), vim.log.levels.ERROR)
    end
    return nil
  end

  _refused[log_path] = nil
  if backup then
    local what = read_err and ("not valid JSON (%s)"):format(read_err) or "not a request log"
    notify(("[reposcope] '%s' is %s; original kept at '%s'"):format(log_path, what, backup), vim.log.levels.ERROR)
  end
  return {}
end

---Changes of the log files, in the order they came.
---@type (fun())[]
local _queue = {}
local _writing = false

---@private
---@internal
---Runs the queued changes one after the other. `fs_json.write` waits with `vim.wait` when Windows refuses the rename,
---and that runs the next scheduled change in the middle of this one: it would read the log without this entry, and
---its own would be lost with the write that is still open.
---@return nil
local function run_queue()
  if _writing then return end
  _writing = true
  while #_queue > 0 do
    local ok, err = pcall(table.remove(_queue, 1))
    if not ok then notify("[reposcope] Failed to log a request: " .. tostring(err), vim.log.levels.ERROR) end
  end
  _writing = false
end

---@private
---@internal
---Logs request details to request_log.json in JSON object format
---@param uuid UUID request identifier
---@param data table The request data to log
---@return nil
local function log_request(uuid, data)
  -- Sicherstellen, dass uuid ein String ist
  if type(uuid) ~= "string" then
    notify("[reposcope] Invalid UUID type. Expected string, got " .. type(uuid), vim.log.levels.ERROR)
    return
  end

  -- `or 1000` alone only catches nil/false: a wrong-type value (e.g. a
  -- string typo'd in setup()) would sail through and then crash the
  -- `vim.tbl_count(logs) > log_max` comparison below with "attempt to
  -- compare number with string" (ERR-22). A non-positive number is also
  -- rejected here, not just a non-number, so it degrades the same way a
  -- missing value does rather than trimming the log to nothing on every
  -- write.
  local log_max = config.options.log_max
  if type(log_max) ~= "number" or log_max <= 0 then log_max = 1000 end
  local log_path = config.get_option("logfile_path")

  if not log_path then
    notify("[reposcope] log_path for log_request() is invalid.", 2)
    return
  end

  _queue[#_queue + 1] = function()
    local logs = read_logs(log_path)
    if not logs then return end

    -- Add new log entry
    local log_key = uuid .. ":" .. (data.type or "unknown")
    logs[log_key] = data

    -- Remove the oldest entries if too many logs exist. The keys are UUIDs, so `next()` names just any entry (the new
    -- one as well); and after `log_max` was lowered there is more than one to remove.
    local surplus = vim.tbl_count(logs) - log_max
    if surplus > 0 then
      local keys = vim.tbl_filter(function(key) return key ~= log_key end, vim.tbl_keys(logs))
      local function stamp(key)
        local entry = logs[key]
        return type(entry) == "table" and type(entry.timestamp) == "string" and entry.timestamp or ""
      end
      table.sort(keys, function(a, b) return stamp(a) < stamp(b) end)
      for i = 1, surplus do
        if keys[i] then logs[keys[i]] = nil end
      end
    end

    -- Encode and save logs to file with formatted JSON
    local ok, err = fs_json.write(log_path, logs)
    if not ok then
      notify("[reposcope] Failed to write logs to JSON: " .. tostring(err), 5)
      return
    end
  end
  vim.schedule(run_queue)
end

---Increases the successful request count
---@param uuid UUID
---@param query Query
---@param source string
---@param context string
---@param duration_ms number
---@param status_code number
---@param url? string The actual request URL, if available (logged verbatim, not derived from `query`/`source`)
---@return nil
function M.increase_success(uuid, query, source, context, duration_ms, status_code, url)
  M.req_count.successful = M.req_count.successful + 1
  log_request(uuid, {
    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    type = "api_success",
    query = query,
    source = source,
    context = context,
    duration_ms = duration_ms,
    status_code = status_code,
    url = url,
  })
end

---Increases the failed request count
---@param uuid UUID
---@param query Query
---@param source string
---@param context string
---@param duration_ms number
---@param status_code number
---@param error string
---@param url? string The actual request URL, if available (logged verbatim, not derived from `query`/`source`)
---@return nil
function M.increase_failed(uuid, query, source, context, duration_ms, status_code, error, url)
  M.req_count.failed = M.req_count.failed + 1
  log_request(uuid, {
    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    type = "api_failed",
    query = query,
    source = source,
    context = context,
    duration_ms = duration_ms,
    status_code = status_code,
    error_message = error,
    url = url,
  })
end

---Increases the cache hit count
---@param uuid UUID
---@param query Query
---@param source string
---@param context string
---@param url? string The repository URL, if available
---@return nil
function M.increase_cache_hit(uuid, query, source, context, url)
  M.req_count.cache_hitted = M.req_count.cache_hitted + 1
  log_request(uuid, {
    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    type = "cache_hit",
    query = query,
    source = source,
    context = context,
    url = url,
  })
end

---Increases the cache hit count
---@param uuid UUID
---@param query Query
---@param source string
---@param context string
---@param url? string The repository URL, if available
---@return nil
function M.increase_fcache_hit(uuid, query, source, context, url)
  M.req_count.fcache_hitted = M.req_count.fcache_hitted + 1
  log_request(uuid, {
    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    type = "filecache_hit",
    query = query,
    source = source,
    context = context,
    url = url,
  })
end

---Returns the current record metrics state
---@return boolean The current record metrics state
function M.record_metrics() return config.options.metrics end

---Toogle the current record metrics state
---@return boolean The current record metrics state
function M.toggle_record_metrics()
  config.options.metrics = not config.options.metrics
  return config.options.metrics
end

---Set the current record metrics state
---@param bool boolean Boolean value to set record metrics state
---@return boolean The current record metrics state
function M.set_record_metrics(bool)
  config.options.metrics = bool
  return config.options.metrics
end

return M
