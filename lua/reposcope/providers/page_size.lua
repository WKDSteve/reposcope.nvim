---@module 'reposcope.providers.page_size'
---@brief How many results one search asks for: `results_limit`, within what the provider answers at most.
---@description
--- A search is one request, so a provider's largest page is also the most results a search can have.

local M = {}

local DEFAULT = require("reposcope.config.DEFAULTS").results_limit

---The largest page of each provider: GitHub and GitLab document 100, Codeberg reports 50 (`max_response_items` of
---its `/settings/api`, the default of every Forgejo and Gitea).
---@type table<string, integer>
M.MAX = { github = 100, gitlab = 100, codeberg = 50 }

---Whether `value` can be a number of results: a whole number from 1.
---@param value any
---@return boolean
function M.is_valid(value)
  return type(value) == "number" and value >= 1 and value < math.huge and value == math.floor(value)
end

---The page size to request from `provider`. `setup()` has already reported an unusable `results_limit`; one written
---into the options past it counts as the default.
---@param provider string "github" | "gitlab" | "codeberg"
---@return integer
function M.get(provider)
  local limit = require("reposcope.config").get_option("results_limit")
  if not M.is_valid(limit) then limit = DEFAULT end
  return math.min(limit, M.MAX[provider])
end

return M
