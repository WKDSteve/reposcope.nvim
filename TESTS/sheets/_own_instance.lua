-- TESTS/sheets/_own_instance.lua -- what the sheets with the real curl and wget need on top of _helpers.lua, which it
-- loads. Not a sheet; the first step of reposcope-real-curl and reposcope-real-wget runs it with `dofile`. Every
-- request goes to the app `fake-forge` (sheets/fixtures/fake_forge.lua), whose address is in TESTING_APP_LINK.

_G.real_request_tools = true
dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
_G.link = vim.env.TESTING_APP_LINK

-- Nothing of this machine takes part: no proxy, no ~/.curlrc, ~/.wgetrc, ~/.netrc and no wgetrc of the system, which
-- could send the requests elsewhere, bring a login along or change the answer.
for _, name in ipairs({ "http_proxy", "https_proxy", "ftp_proxy", "all_proxy", "no_proxy" }) do
  vim.env[name], vim.env[name:upper()] = nil, nil
end
for _, name in ipairs({ "WGETRC", "WGET2RC", "NETRC" }) do
  vim.env[name] = nil
end
local empty = _G.cache_home .. "/empty-wgetrc"
vim.fn.writefile({}, empty)
vim.env.SYSTEM_WGETRC, vim.env.SYSTEM_WGET2RC = empty, empty
vim.env.HOME, vim.env.CURL_HOME, vim.env.XDG_CONFIG_HOME = _G.cache_home, _G.cache_home, _G.cache_home
-- A ~/.curlrc of our own that follows redirects: a user may have one.
vim.fn.writefile({ "location" }, _G.cache_home .. "/.curlrc")

---Every request the server got so far, narrowed to paths holding `part` (plain).
---@param part string
---@return table[]
function _G.got(part)
  local path = vim.env.TESTING_APP_TEMP .. "/requests.jsonl"
  if not vim.uv.fs_stat(path) then return {} end
  local found = {}
  for _, line in ipairs(vim.fn.readfile(path)) do
    local request = vim.json.decode(line)
    if request.path:find(part, 1, true) then found[#found + 1] = request end
  end
  return found
end

---The program that made the last request for `part`, by its User-Agent: "curl", "wget" (wget2 as well).
---@param part string
---@return string|nil
function _G.client(part)
  local all = _G.got(part)
  return #all > 0 and (all[#all].headers["user-agent"] or ""):lower():match("^%a+") or nil
end

---How many requests carried a credential.
---@return integer
function _G.credentials()
  local n = 0
  for _, request in ipairs(_G.got("")) do
    if request.headers["private-token"] or request.headers["authorization"] then n = n + 1 end
  end
  return n
end

---Options that put GitLab and GitHub on the server, with a token and its approval: the address is http.
---@param opts table
---@return table
function _G.own(opts)
  local at = { base_url = _G.link, send_token = true }
  return vim.tbl_extend("force", {
    readme_precache_count = 0,
    gitlab_token = "glpat_invented",
    github_token = "gho_invented",
    providers = { gitlab = at, github = at },
  }, opts)
end

---Searches GitLab for `query` without the UI; `_G.refused` says that it failed.
---@param query string
function _G.fetch(query)
  _G.refused = nil
  require("reposcope.providers.gitlab.repositories.repository_fetcher").fetch_repositories(
    query,
    function() _G.refused = false end,
    function() _G.refused = true end
  )
end
