---@module 'reposcope.network.clients.api_client'
---@brief High-level HTTP API request handler for Reposcope
---@description
--- Provides a high-level wrapper around HTTP requests for Reposcope.
--- Prevents duplicate requests by UUID, injects headers, and delegates execution.

---@class APIClient : APIClientModule
local M = {}

-- HTTP Client
local http_client_request = require("reposcope.network.clients.http_client").request

-- Per-provider default `Accept` header
local DEFAULT_ACCEPT = {
  github = "application/vnd.github+json",
}

---Sends a generalized API request (GET, POST, etc.)
---@param method string
---@param url string
---@param callback fun(response: string|nil, error?: string|nil)
---@param headers? table
---@param context? string
---@param provider? string Whom the URL belongs to (default: the active provider)
---@return nil
function M.request(method, url, callback, headers, context, provider)
  context = context or "general"

  provider = provider or require("reposcope.config").get_option("provider")
  local accept = DEFAULT_ACCEPT[provider] or "application/json"
  headers = vim.tbl_extend("force", { ["Accept"] = accept }, type(headers) == "table" and headers or {})

  http_client_request(method, url, function(response, error)
    if error then
      callback(nil, error)
      return
    end

    callback(response, nil)
  end, headers, nil, context, provider)
end

return M
