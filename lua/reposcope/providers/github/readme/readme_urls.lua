---@module 'reposcope.providers.github.readme.readme_urls'
---@brief Constructs URLs to fetch repository README files
---@description
--- This module provides utility functions for generating standardized URLs for fetching
--- README files from GitHub. It supports both the RAW GitHub content URL and the GitHub
--- API endpoint used to fetch metadata (and encoded content).
---
--- It is used by the readme_fetcher and manager modules to construct targets for HTTP requests.

---@class ReadmeUrlBuilder : ReadmeUrlBuilderModule
local M = {}

local urlencode_path = require("reposcope.utils.encoding").urlencode_path

---Returns both the raw content and API URLs for a given repository README.
---Accepts either explicit `owner`, `repo`, `branch` or a GitHub blob URL.
---@param owner string GitHub owner OR full blob URL (e.g. https://github.com/user/repo/blob/branch/README.md)
---@param repo? string Repository name
---@param branch? string Branch name (optional, defaults to "main")
---@return ReadmeURLs
function M.get_urls(owner, repo, branch)
  -- Case 1: full GitHub blob URL
  if owner:match("^https?://[^/]+/.+/blob/.+/README%.md$") then
    local o, r, b = owner:match("^https?://.-([^/]+)/([^/]+)/blob/([^/]+)/README%.md$")
    assert(o and r and b, "Invalid GitHub blob URL")
    -- The branch of an address is encoded already.
    owner, repo, branch = o, r, require("lib.nvim.uri").decode(b)
  else
    -- Normal argument-based mode
    assert(type(owner) == "string" and owner ~= "", "Invalid owner")
    assert(type(repo) == "string" and repo ~= "", "Invalid repository name")
    branch = branch or "main"
    assert(type(branch) == "string" and branch ~= "", "Invalid branch")
  end

  branch = urlencode_path(branch)
  local hosts = require("reposcope.providers.urls").hosts("github")
  local raw_url = hosts.raw .. "/" .. owner .. "/" .. repo .. "/" .. branch .. "/README.md"
  -- `/readme` rather than `/contents/README.md`: it resolves whatever the
  -- repository actually calls its README (`readme.md`, `README.rst`, ...)
  -- instead of only the one spelling, and answers with the same
  -- `{content, encoding = "base64"}` shape, so `fetch_api` decodes it unchanged.
  local api_url = hosts.api .. "/repos/" .. owner .. "/" .. repo .. "/readme?ref=" .. branch

  return {
    raw = raw_url,
    api = api_url,
  }
end

return M
