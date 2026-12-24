-- TESTS/provider_urls_spec.lua -- the provider base URLs are central and overridable.
--
-- With `providers.<name>.base_url` (or REPOSCOPE_<NAME>_BASE_URL) set, search, README,
-- clone archive and browser URLs must all go to the overridden host, and no provider
-- host may be hard-wired anywhere else in lua/.

return function(H)
  local urls = require("reposcope.providers.urls")
  local config = require("reposcope.config")
  local FAKE = "http://127.0.0.1:8080"

  ---Runs `fn` with `providers.<name>.base_url` set, restoring the option afterwards.
  local function with_base(name, base, fn)
    local saved = vim.deepcopy(config.options.providers)
    config.options.providers = config.options.providers or {}
    config.options.providers[name] = { base_url = base }
    local ok, err = pcall(fn)
    config.options.providers = saved
    if not ok then error(err, 0) end
  end

  -- Defaults: the public hosts ------------------------------------------------
  H.eq(urls.api("github"), "https://api.github.com", "github api default")
  H.eq(urls.raw("github"), "https://raw.githubusercontent.com", "github raw default")
  H.eq(urls.html("github"), "https://github.com", "github html default")
  H.eq(urls.api("gitlab"), "https://gitlab.com/api/v4", "gitlab api default")
  H.eq(urls.api("codeberg"), "https://codeberg.org/api/v1", "codeberg api default")

  -- GitHub --------------------------------------------------------------------
  with_base("github", FAKE .. "/", function()
    local fetcher = require("reposcope.providers.github.repositories.repository_fetcher")
    H.eq(
      fetcher.build_url("lua"),
      FAKE .. "/api/v3/search/repositories?q=lua&per_page=25",
      "github search goes to the override"
    )
    local u = require("reposcope.providers.github.readme.readme_urls").get_urls("o", "r", "main")
    H.eq(u.raw, FAKE .. "/raw/o/r/main/README.md", "github raw README")
    H.eq(u.api, FAKE .. "/api/v3/repos/o/r/readme?ref=main", "github API README")
    H.eq(urls.html("github"), FAKE, "github html page")
    local blob = require("reposcope.providers.github.readme.readme_urls").get_urls(FAKE .. "/o/r/blob/dev/README.md")
    H.contains(blob.raw, "/o/r/dev/README.md", "a blob URL of the override host is understood")
  end)

  -- GitLab --------------------------------------------------------------------
  with_base("gitlab", FAKE, function()
    local fetcher = require("reposcope.providers.gitlab.repositories.repository_fetcher")
    H.eq(
      fetcher.build_url("lua"),
      FAKE .. "/api/v4/projects?search=lua&order_by=star_count&sort=desc&per_page=25",
      "gitlab search goes to the override"
    )
    local u = require("reposcope.providers.gitlab.readme.readme_urls").get_urls("g", "p", "main")
    H.eq(u.raw, FAKE .. "/g/p/-/raw/main/README.md", "gitlab raw README")
    H.contains(u.api, FAKE .. "/api/v4/projects/", "gitlab API README")
    local cmd = require("reposcope.providers.gitlab.clone.clone_command").build_command(
      "curl",
      FAKE .. "/g/p.git",
      "/tmp/p",
      "main"
    )
    H.eq(cmd[#cmd], FAKE .. "/g/p/-/archive/main/p-main.zip", "gitlab archive download goes to the override")
  end)

  -- Codeberg ------------------------------------------------------------------
  with_base("codeberg", FAKE, function()
    local fetcher = require("reposcope.providers.codeberg.repositories.repository_fetcher")
    H.eq(
      fetcher.build_url("lua"),
      FAKE .. "/api/v1/repos/search?q=lua&limit=25",
      "codeberg search goes to the override"
    )
    local u = require("reposcope.providers.codeberg.readme.readme_urls").get_urls("o", "r", "main")
    H.eq(u.raw, FAKE .. "/o/r/raw/branch/main/README.md", "codeberg raw README")
    H.eq(u.api, FAKE .. "/api/v1/repos/o/r/contents/README.md?ref=main", "codeberg API README")
  end)

  -- An empty override keeps the public host -----------------------------------
  with_base("github", "", function() H.eq(urls.api("github"), "https://api.github.com", "empty = default") end)

  -- Environment variable ------------------------------------------------------
  do
    vim.env.REPOSCOPE_GITLAB_BASE_URL = FAKE
    local ok, got = pcall(urls.api, "gitlab")
    vim.env.REPOSCOPE_GITLAB_BASE_URL = nil
    H.ok(ok, "env override does not raise")
    H.eq(got, FAKE .. "/api/v4", "REPOSCOPE_GITLAB_BASE_URL overrides")
  end

  -- Guard: no hard-wired provider host outside the central module --------------
  do
    local root = vim.fs.root(debug.getinfo(1, "S").source:sub(2), "lua") or "."
    local offenders = {}
    for name, type_ in vim.fs.dir(root .. "/lua", { depth = 10 }) do
      if type_ == "file" and name:match("%.lua$") and name ~= "reposcope/providers/urls.lua" then
        for i, line in ipairs(vim.fn.readfile(root .. "/lua/" .. name)) do
          local code = line:gsub("%-%-.*$", "")
          if code:find("github%.com") or code:find("gitlab%.com") or code:find("codeberg%.org") then
            if not name:match("health%.lua$") and not name:match("request_tools/gh%.lua$") then
              offenders[#offenders + 1] = name .. ":" .. i
            end
          end
        end
      end
    end
    H.eq(table.concat(offenders, ", "), "", "no provider host is hard-wired outside providers/urls.lua")
  end
end
