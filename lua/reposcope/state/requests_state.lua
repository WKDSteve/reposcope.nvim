---@module 'reposcope.state.requests_state'
---@brief Manages the lifecycle state of asynchronous requests using UUIDs
---@description
--- This module tracks ongoing requests using UUIDs. It supports registering new
--- requests with an initial inactive state, marking them active, ending them,
--- and checking if they are registered or currently active.

---@class RequestStateManager : RequestStateManagerModule
local M = {}

---@type table<string, boolean>
M.requests = {}

---Registers a new UUID in an inactive state
---@param uuid string
function M.register_request(uuid)
  if uuid and type(uuid) == "string" and uuid ~= "" then M.requests[uuid] = false end
end

---Marks a registered UUID as active
---@param uuid string
function M.start_request(uuid)
  if M.requests[uuid] == false then M.requests[uuid] = true end
end

---Marks a UUID request as completed
---@param uuid string
function M.end_request(uuid) M.requests[uuid] = nil end

---Checks if a UUID was registered
---@param uuid string
---@return boolean
function M.is_registered(uuid) return M.requests[uuid] ~= nil end

---Checks if a UUID is currently marked active
---@param uuid string
---@return boolean
function M.is_request_active(uuid) return M.requests[uuid] == true end

---The search that was started last: its number, and the provider (on its host) it went to.
---@type integer
local search_number = 0
---@type string|nil
local search_scope = nil

---@return string
local function current_scope()
  return require("reposcope.providers.urls").scope(require("reposcope.config").get_option("provider"))
end

---Marks the start of a repository search. The answers of all earlier ones are late from here on.
---@return integer search Hand it to `is_latest_search` when the answer is in
function M.begin_search()
  search_number = search_number + 1
  search_scope = current_scope()
  return search_number
end

---Whether the answer of `search` is still wanted: no later search was started, and the provider is still the one
---that was asked.
---@param search integer
---@return boolean
function M.is_latest_search(search) return search == search_number and search_scope == current_scope() end

---Clears all tracked UUID requests
function M.clear_all_requests() M.requests = {} end

return M
