---@module 'reposcope.providers.gitlab.clone.clone_command'
---@brief Builds clone commands (argv tables) for different clone tools, GitLab-specific.
---@description
--- Generates the correct argv command to clone a GitLab repository, based on
--- the configured tool (gh is not supported for GitLab; git/curl/wget are).
--- GitLab's archive download convention differs from GitHub's, so the zip URL
--- is built from GitLab's own `/-/archive/<branch>/<repo>-<branch>.zip` route
--- (a slash of the branch is a dash in the file name) instead of a generic
--- `.git`-suffix substitution.

---@class GitlabCloneCommandBuilder : CloneCommandBuilderModule
local M = {}

local urlencode_path = require("reposcope.utils.encoding").urlencode_path

-- SEC-21: see the GitHub clone_command's own note -- an archive download can
-- be bounded with a single flag without imposing a byte-limit a real repo
-- archive could legitimately exceed.
local ARCHIVE_TIMEOUT_S = 300

---Creates the appropriate argv command for cloning
---@param clone_type string
---@param repo_url string The repository's clone URL (e.g. `https://gitlab.com/owner/repo.git`)
---@param output_dir string
---@param branch? string The repository's default branch; nil means GitLab's HEAD archive
---@return string[]
function M.build_command(clone_type, repo_url, output_dir, branch)
  local html = require("reposcope.providers.urls").html("gitlab")
  -- owner/repo, derived from the .git clone URL; an own instance may live below a path
  local owner, repo
  if html ~= "" and vim.startswith(repo_url, html .. "/") then
    owner, repo = repo_url:sub(#html + 2):match("^(.+)/([^/]+)%.git$")
  else
    owner, repo = repo_url:match("^https?://[^/]+/(.+)/([^/]+)%.git$")
  end
  repo = repo or repo_url:match("([^/]+)%.git$") or output_dir:match("([^/]+)$")
  if not branch or branch == "" then branch = "HEAD" end
  -- GitLab takes everything up to the last slash as the ref, so the file name must have none: `a/b` is `<repo>-a-b.zip`.
  local file = urlencode_path(repo .. "-" .. branch:gsub("/", "-"))
  branch = urlencode_path(branch)

  if clone_type == "curl" or clone_type == "wget" then
    local zip_url = html
      .. "/"
      .. (owner and (owner .. "/") or "")
      .. repo
      .. "/-/archive/"
      .. branch
      .. "/"
      .. file
      .. ".zip"

    if clone_type == "curl" then
      return { "curl", "-L", "--fail", "--max-time", tostring(ARCHIVE_TIMEOUT_S), "-o", output_dir .. ".zip", zip_url }
    else
      return { "wget", "--timeout=" .. ARCHIVE_TIMEOUT_S, "-O", output_dir .. ".zip", zip_url }
    end
  end

  return { "git", "clone", repo_url, output_dir }
end

return M
