---@module 'reposcope.controllers.clone_info'
---@brief Extracts repository name and URL for cloning.
---@description
--- Returns basic information needed for cloning the currently selected repository:
--- name and URL. Validates presence and structure before use.
--- Provider-agnostic: reads from the shared repository cache, shared by every
--- provider's clone manager.

---@class CloneInfoLookup : CloneInfoLookupModule
local M = {}

local notify = require("reposcope.utils.debug").notify

---Gets the name, URL and default branch of the selected repository, and how a message names it
---@return CloneInfo|nil
function M.get_clone_informations()
  local repo = require("reposcope.cache.repository_cache").get_selected()
  if not repo then
    notify("[reposcope] Error cloning: Repository is nil", 4)
    return nil
  end

  local name = repo.name or ""
  local url = repo.html_url or ""

  -- The name becomes a folder below the one the user chose, and it comes from the server: `../x` would leave it.
  if name == "" or name:match("^%.+$") or name:find("[/\\%c]") then
    notify("[reposcope] Error cloning: Repository name is invalid", 4)
    return nil
  end

  -- Every provider reports http(s). Anything else would be more than an address to git: an option (`-…`), a program
  -- (`ext::…`), a local folder or a network share.
  if type(url) ~= "string" or not url:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/%s%c]") or url:find("[%s%c]") then
    notify("[reposcope] Error cloning: Repository URL is invalid", 4)
    return nil
  end

  -- The default branch decides which archive curl/wget download; a provider
  -- that did not report one leaves it nil, and the builder falls back to HEAD.
  local branch = type(repo.default_branch) == "string" and repo.default_branch ~= "" and repo.default_branch or nil

  -- The owner is only shown, never part of a path; the list writes a repository the same way.
  local owner = type(repo.owner) == "table" and repo.owner.login
  local named = type(owner) == "string" and owner ~= "" and not owner:find("%c")

  -- A favorite of another provider is cloned by that provider's cloner; one whose instance is not configured (any
  -- more) by plain git from its URL, so that no login or archive address of another host is used.
  local source = require("reposcope.providers.source")
  local src = repo.reposcope_source

  return {
    name = name,
    url = url,
    branch = branch,
    label = named and (owner .. "/" .. name) or name,
    provider = src and src.provider or nil,
    other_host = src ~= nil and not source.reachable(src) or nil,
  }
end

return M
