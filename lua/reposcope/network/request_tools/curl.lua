---@module 'reposcope.network.request_tools.curl'
---@brief Executes HTTP requests using the `curl` CLI.
---@description
--- This module provides an asynchronous wrapper for performing HTTP requests
--- using the `curl` command-line tool. It supports header injection, metrics
--- tracking, debug output, and response piping via Neovim's `uv.spawn`.
--- It is a low-level utility for network access and is used by fetchers.

---@class CurlRequest : CurlRequestModule
local M = {}

-- SEC-21: spawn_capture's timeout_ms is opt-in ("no timer means no timeout"),
-- and this module never passed one -- every search/README/API request the
-- plugin makes could hang indefinitely on a stalled connection or an
-- unresponsive host, with no way for the plugin to give up and report
-- failure. 20s is generous for a JSON API call or a README fetch.
local DEFAULT_TIMEOUT_MS = 20000

-- SEC-21 also requires a byte cap, not just a timeout: the timeout bounds
-- time, not memory -- spawn_capture buffers the whole response in a Lua
-- string before this module's callback ever sees it, and readme_fetcher's
-- raw.githubusercontent.com fetch has no size guarantee from the server. 20
-- MiB is generous for a JSON API response or a README.
local DEFAULT_MAX_BYTES = 20 * 1024 * 1024

-- libuv Utilities
local hrtime = vim.uv.hrtime
-- Async spawn+capture (delegates the pipe/timer/handle bookkeeping)
local spawn_capture = require("lib.nvim.cross.uv.spawn_capture")
local curl_secrets = require("lib.nvim.net.curl")
local redact = require("reposcope.controllers.clone_failure").redact
-- Utilities and Debugging
local notify = require("reposcope.utils.debug").notify
local metrics = require("reposcope.utils.metrics")

-- curl exits 0 whatever the server answered, so the status is asked for: a line
-- behind the body. Not `--fail`, which drops the body and with it the reason a
-- forge gives (`{"message": "API rate limit exceeded ..."}`), and not
-- `--fail-with-body`, which curl only knows since 7.76.
local STATUS_LINE = "\\n%{http_code}"

---@private
---Takes the status line of `STATUS_LINE` off curl's output. Output without one
---is no answer of curl's own (a stand-in program); it is left whole.
---@param stdout string
---@return string body
---@return integer|nil status
local function split_status(stdout)
  local status = stdout:match("\n(%d%d%d)$")
  if not status then return stdout, nil end
  return stdout:sub(1, -5), tonumber(status)
end

-- How much of the text of a server is shown: characters of one text, entries of `errors`.
local MAX_REASON = 200
local MAX_ERRORS = 3

---@private
---A text of the server as one short line, nil when it is no text. What was sent as a credential is taken out, should
---the server repeat it.
---@param value any
---@param secrets string[]
---@return string|nil
local function one_line(value, secrets)
  if type(value) ~= "string" then return nil end
  for _, secret in ipairs(secrets) do
    value = value:gsub(vim.pesc(secret), "<redacted>")
  end
  -- \194[\128-\159]: the control characters above ASCII, in UTF-8
  local text = vim.trim((redact(value):gsub("\194[\128-\159]", " "):gsub("[%s%c]+", " ")))
  return text ~= "" and vim.fn.strcharpart(text, 0, MAX_REASON) or nil
end

---@private
---What `errors` adds to a message that says only "Validation Failed": GitHub sends objects with a `message`, or with
---no more than `resource`, `field` and `code`; others send plain texts.
---@param errors any
---@param secrets string[]
---@return string|nil
local function error_details(errors, secrets)
  if type(errors) ~= "table" then return nil end
  local details = {}
  for i = 1, MAX_ERRORS do
    local entry = errors[i]
    local detail
    if type(entry) == "table" then
      detail = one_line(entry.message, secrets)
      if not detail then
        local parts = {}
        for _, key in ipairs({ "resource", "field", "code" }) do
          parts[#parts + 1] = one_line(entry[key], secrets)
        end
        detail = #parts > 0 and table.concat(parts, " ") or nil
      end
    else
      detail = one_line(entry, secrets)
    end
    details[#details + 1] = detail
  end
  return #details > 0 and vim.fn.strcharpart(table.concat(details, "; "), 0, MAX_REASON) or nil
end

---@private
---"HTTP 422: Validation Failed: Search q invalid", with the reason only when the body is the JSON error of a forge;
---a status below 400 is a redirect.
---@param status integer
---@param body string
---@param secrets string[] What was sent as a credential
---@return string
local function http_error(status, body, secrets)
  local text = "HTTP " .. status
  -- Said without the address: a login page's can carry a session or a return path.
  if status < 400 then return text .. ": redirected, not followed" end
  local ok, decoded = pcall(vim.json.decode, body)
  if not ok or type(decoded) ~= "table" then return text end
  local reason = one_line(decoded.message, secrets) or one_line(decoded.error, secrets)
  local details = error_details(decoded.errors, secrets)
  if reason then text = text .. ": " .. reason end
  if details and details ~= reason then text = text .. ": " .. details end
  return text
end

---Issues a CURL request asynchronously and returns the response via callback
---@param method string HTTP method to use (e.g. "GET", "POST")
---@param url string Target URL for the request
---@param callback fun(response: string|nil, err?: string): nil Callback that receives response or error
---@param headers? table<string, string> Optional HTTP headers
---@param debug? boolean Enables verbose stderr logging
---@param context? string Optional label for metrics (e.g. "fetch_readme")
---@param uuid? string Optional unique identifier for request tracking
---@return nil
function M.request(method, url, callback, headers, debug, context, uuid)
  local start_time = hrtime()
  local safe_uuid = uuid or "n/a"
  local safe_context = context or "unspecified"

  -- A credential-bearing header goes into a curl config fed on stdin (`-K -`),
  -- never into argv: a process's command line is readable by any other process
  -- on the machine (`ps`, Win32_Process), so an `-H "Authorization: …"` there
  -- is public for the lifetime of the request.
  local args = { "-s", "-X", method, "--max-filesize", tostring(DEFAULT_MAX_BYTES), "--write-out", STATUS_LINE, url }
  local config, redacted, secrets = {}, {}, {}
  for k, v in pairs(headers or {}) do
    if curl_secrets.is_secret_header(k) then
      config[#config + 1] = "header = " .. curl_secrets.config_quote(k .. ": " .. v)
      redacted[#redacted + 1] = "-H " .. k .. ": <redacted>"
      -- the token alone, without the "Bearer" before it
      secrets[#secrets + 1] = v:match("(%S+)%s*$")
    else
      table.insert(args, "-H")
      table.insert(args, k .. ": " .. v)
      redacted[#redacted + 1] = "-H " .. k .. ": " .. v
    end
  end

  -- The log line is built from `redacted`, not `args`: this used to print the
  -- full command including the Authorization header, and :messages is the
  -- first thing that gets pasted into a bug report.
  notify("[reposcope] CURL Request: curl " .. table.concat(args, " ") .. " " .. table.concat(redacted, " "), 1)

  local argv = { "curl" }
  if #config > 0 then
    argv[#argv + 1] = "-K"
    argv[#argv + 1] = "-"
    -- A `location` in the user's ~/.curlrc would carry a custom header such as
    -- PRIVATE-TOKEN on to whatever host a redirect names.
    argv[#argv + 1] = "--no-location"
  end
  for _, a in ipairs(args) do
    argv[#argv + 1] = a
  end

  -- Completed env (PATH + session/keyring vars) — curl's stored credentials
  -- (.netrc, cookie jars) depend on HOME/session vars just as much as gh does.
  local env = require("reposcope.utils.spawn_env").array()

  local stdin = #config > 0 and (table.concat(config, "\n") .. "\n") or nil

  spawn_capture(argv, { env = env, stdin = stdin, timeout_ms = DEFAULT_TIMEOUT_MS }, function(result)
    -- A process a signal ended (the OOM killer, `kill`) reports exit code 0 beside the signal: what it wrote so far
    -- is cut short, and would be cached as the README or read as the answer.
    local killed_by = result.signal or 0
    local succeeded = result.ok and killed_by == 0
    local duration = (hrtime() - start_time) / 1e6 -- ms

    if debug and result.stderr ~= "" then notify("[reposcope] curl stderr: " .. result.stderr, 4) end

    local body, status = split_status(result.stdout)

    -- A redirect is not followed (no `--location`), and its body is never what was asked for.
    if status and status >= 300 and not result.timed_out and killed_by == 0 then
      if metrics.record_metrics() then
        metrics.increase_failed(safe_uuid, url, "curl", safe_context, duration, status, "HTTP " .. status, url)
      end
      callback(nil, "curl request failed (" .. http_error(status, body, secrets) .. ")")
    elseif not succeeded then
      if metrics.record_metrics() then
        metrics.increase_failed(safe_uuid, url, "curl", safe_context, duration, result.code, "curl error", url)
      end
      if result.timed_out then
        callback(nil, "curl request timed out after " .. DEFAULT_TIMEOUT_MS .. "ms")
      elseif result.ok then
        callback(nil, "curl was ended by signal " .. killed_by)
      else
        callback(nil, "curl request failed (code " .. result.code .. ")")
      end
    else
      if metrics.record_metrics() then
        metrics.increase_success(safe_uuid, url, "curl", safe_context, duration, status or 200, url)
      end
      callback(body)
    end
  end)
end

return M
