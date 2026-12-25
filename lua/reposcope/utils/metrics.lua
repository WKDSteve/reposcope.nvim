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
local read_file = require("lib.nvim.fs.read")
local write_to_file = require("lib.nvim.fs.write.to_file")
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
  if not json_data then
    notify("[reposcope] Error reading stats file: " .. tostring(err), 4)
    return { successful = 0, failed = 0, cache_hitted = 0, fcache_hitted = 0 }
  end

  local successful, failed, cache_hitted, fcache_hitted = 0, 0, 0, 0

  for _, log in pairs(json_data) do
    if log.type == "api_success" then
      successful = successful + 1
    elseif log.type == "api_failed" then
      failed = failed + 1
    elseif log.type == "cache_hit" then
      cache_hitted = cache_hitted + 1
    elseif log.type == "filecache_hit" then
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
    local logs = {}

    -- Read existing log file if available
    if is_readable_file(log_path) then
      local decoded_logs, read_err = fs_json.read(log_path)
      if type(decoded_logs) == "table" then
        logs = decoded_logs
      else
        -- decoded_logs is nil here for two very different reasons: the file
        -- is empty (nothing lost, nothing to say) or it exists with content
        -- that failed to decode (genuinely corrupt). This function is a
        -- load-modify-save cycle -- fs_json.write() below unconditionally
        -- rewrites the whole file -- so collapsing both onto the same
        -- "start fresh" path would mean the very next request silently
        -- replaces a corrupt request_log.json with a single-entry log, with
        -- no trace the earlier entries ever existed. Back up the original
        -- bytes once before falling back to an empty log (ERR-11; same
        -- idiom as cmdlog.nvim's store.lua/favorites.lua).
        local raw_content = read_file(log_path)
        if raw_content and raw_content ~= "" then
          local backup_path = log_path .. ".corrupt"
          local backup_note
          if is_readable_file(backup_path) then
            backup_note = "original already kept at '" .. backup_path .. "'"
          else
            local backed_up, backup_err = write_to_file(backup_path, raw_content)
            -- The notice must not claim a backup exists when the write
            -- itself failed (e.g. a full disk or a read-only mount).
            backup_note = backed_up and ("original kept at '" .. backup_path .. "'")
              or ("failed to back up original: " .. tostring(backup_err))
          end
          notify(
            ("[reposcope] '%s' is not valid JSON (%s); %s"):format(log_path, tostring(read_err), backup_note),
            vim.log.levels.ERROR
          )
        end
      end
    end

    -- Ensure logs is always a table
    if type(logs) ~= "table" then logs = {} end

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
