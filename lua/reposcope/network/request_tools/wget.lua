---@module 'reposcope.network.request_tools.wget'
---@brief Executes HTTP requests using the `wget` CLI.
---@description
--- This module provides an asynchronous wrapper around performing HTTP GET requests
--- using the `wget` command-line tool. It supports header injection, debug output,
--- and response piping using Neovim's `uv.spawn`. Unlike `curl`, it only supports GET.
--- It is a low-level utility used internally for network access in Reposcope.

---@class WgetRequest : WgetRequestModule
local M = {}

-- SEC-21: see curl.lua's own note -- spawn_capture's timeout_ms is opt-in,
-- and this module never passed one either. Same 20s default for the same
-- reason (a JSON API call or a README fetch, not a large download).
local DEFAULT_TIMEOUT_MS = 20000

-- SEC-21 also gave curl.lua an explicit `--max-filesize` byte cap, because
-- spawn_capture buffers the whole response in memory before this module's
-- callback ever sees it, and readme_fetcher.fetch_raw's
-- raw.githubusercontent.com URL is exactly the third-party-sized download
-- that exposes. wget is reached for that same URL whenever `gh` and `curl`
-- are both unavailable (checks.resolve_request_tool's fallback order), so it
-- shares the exposure -- but unlike curl, wget has no per-file size flag:
-- `--quota` explicitly does not apply to a single URL (wget(1): "quota will
-- never affect downloading a single file"). Throttling the transfer rate
-- bounds the same buffer indirectly instead: at 1 MiB/s, the existing 20s
-- timeout above already caps a still-sending response to roughly the ~20
-- MiB curl.lua enforces directly. It is an approximation, not a hard limit.
local DEFAULT_RATE_LIMIT = "1m"

-- libuv
local uv = vim.uv or vim.loop
-- Async spawn+capture (delegates the pipe/timer/handle bookkeeping)
local spawn_capture = require("lib.nvim.cross.uv.spawn_capture")

-- Utilities
local notify = require("reposcope.utils.debug").notify
local metrics = require("reposcope.utils.metrics")

---Issues a WGET request asynchronously and returns the response via callback
---@param method string Only "GET" is supported
---@param url string Full URL to request
---@param callback fun(response: string|nil, err?: string): nil
---@param _headers? table<string, string> Ignored in current implementation (wget has limited header support)
---@param debug? boolean Enables verbose stderr output
---@param context? string Optional metrics label
---@param uuid? string Optional unique request identifier
---@return nil
function M.request(method, url, callback, _headers, debug, context, uuid)
  if method ~= "GET" then
    callback(nil, "wget only supports GET method")
    return
  end

  local start_time = uv.hrtime()
  local safe_uuid = uuid or "n/a"
  local safe_context = context or "unspecified"

  local args = {
    "--quiet",
    "--limit-rate=" .. DEFAULT_RATE_LIMIT, -- SEC-21: bounds spawn_capture's buffer indirectly
    "--output-document=-", -- write to stdout
    url,
  }

  notify("[reposcope] WGET Request: wget " .. table.concat(args, " "), vim.log.levels.TRACE)

  local argv = { "wget" }
  for _, a in ipairs(args) do
    argv[#argv + 1] = a
  end

  -- Completed env (PATH + session/keyring vars) — mainly PATH here, wget is
  -- rarely installed system-wide on Windows.
  local env = require("reposcope.utils.spawn_env").array()

  spawn_capture(argv, { env = env, timeout_ms = DEFAULT_TIMEOUT_MS }, function(result)
    -- A process a signal ended (the OOM killer, `kill`) reports exit code 0 beside the signal: what it wrote so far
    -- is cut short, and would be cached as the README or read as the answer.
    local killed_by = result.signal or 0
    local succeeded = result.ok and killed_by == 0
    local duration = (uv.hrtime() - start_time) / 1e6

    if debug and result.stderr ~= "" then notify("[reposcope] wget stderr: " .. result.stderr, vim.log.levels.TRACE) end

    if not succeeded then
      if metrics.record_metrics() then
        metrics.increase_failed(safe_uuid, url, "wget", safe_context, duration, result.code, "wget error", url)
      end
      if result.timed_out then
        callback(nil, "wget request timed out after " .. DEFAULT_TIMEOUT_MS .. "ms")
      elseif result.ok then
        callback(nil, "wget was ended by signal " .. killed_by)
      else
        callback(nil, "wget request failed (code " .. result.code .. ")")
      end
    else
      if metrics.record_metrics() then
        metrics.increase_success(safe_uuid, url, "wget", safe_context, duration, 200, url)
      end
      callback(result.stdout)
    end
  end)
end

return M
