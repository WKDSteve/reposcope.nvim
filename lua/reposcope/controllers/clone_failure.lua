---@module 'reposcope.controllers.clone_failure'
---@brief What a failed clone is told as: one line of the tool's output, and all of it, without credentials.

---@class CloneFailure : CloneFailureModule
local M = {}

---Hides what an address may carry beside the place: the login (`https://user:token@host/`) and the query, which
---holds the signature of a download behind a redirect.
---@param text string
---@return string
function M.redact(text)
  return (text:gsub("(%a[%w+.-]*://)[^/%s'\"<>?#]*@", "%1"):gsub("(%a[%w+.-]*://[^%s'\"<>?#]*)%?[^%s'\"<>]*", "%1?..."))
end

-- The line that says why, most telling first: git (gh passes git's lines on), curl, wget. A translated git or wget has
-- other words; `summary` then takes a line by its place.
local REASONS = {
  "^fatal: .+",
  "^curl: .+",
  "^wget2?: .+",
  "ERROR %d%d%d.*",
  "^[Ee][Rr][Rr][Oo][Rr]: .+",
  "failed: .+",
}

---The one line of the tool's output that says what went wrong, for a toast. git announces what it does before the
---reason and explains after it, so without a known word it is the first line that is no announcement ("...").
---@param output string
---@return string
function M.summary(output)
  local lines = {}
  for line in output:gmatch("[^\r\n]+") do
    line = vim.trim(line)
    if line ~= "" then lines[#lines + 1] = line end
  end
  for _, pattern in ipairs(REASONS) do
    for _, line in ipairs(lines) do
      local reason = line:match(pattern)
      if reason then return reason end
    end
  end
  for _, line in ipairs(lines) do
    if not line:find("%.%.%.$") then return line end
  end
  return lines[1] or "unknown error"
end

return M
