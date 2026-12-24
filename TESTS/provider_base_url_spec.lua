-- TESTS/provider_base_url_spec.lua -- what `providers.<name>.base_url` accepts, what it answers when it cannot be used,
-- and the places besides the URL builders that have to know the host (caches, browser page, clone, health).

return function(H)
  local urls = require("reposcope.providers.urls")
  local config = require("reposcope.config")

  -- Accepted, normalized --------------------------------------------------------------
  for given, want in pairs({
    ["https://git.example.org"] = "https://git.example.org",
    ["https://git.example.org///"] = "https://git.example.org",
    ["HTTPS://Git.Example.ORG/GitLab/"] = "https://git.example.org/GitLab",
    ["http://127.0.0.1:8080"] = "http://127.0.0.1:8080",
    ["http://[::1]:3000/forge"] = "http://[::1]:3000/forge",
  }) do
    H.eq(urls.parse_base(given), want, "accepted: " .. given)
  end

  -- Refused, with a reason that never repeats the value -----------------------------------
  for given, reason in pairs({
    ["ftp://git.example.org"] = "https:// or http://",
    ["git.example.org"] = "https:// or http://",
    ["file:///etc/passwd"] = "https:// or http://",
    ["https://user:hunter2@git.example.org"] = "credentials",
    ["ftp://user:hunter2@git.example.org"] = "credentials",
    ["https://git.example.org\\@evil.example"] = "credentials",
    ["https://git example.org"] = "spaces",
    [" https://git.example.org"] = "spaces",
    ["https://git.example.org\n"] = "line breaks",
    ["https://git.example.org\r\nX-Evil: 1"] = "line breaks",
    ["https://"] = "no valid host",
    ["https://-oProxy"] = "no valid host",
    ["https://git.example.org:0"] = "port",
    ["https://git.example.org:99999"] = "port",
    ["https://git.example.org:port"] = "port",
    ["https://git.example.org/?a=b"] = "query",
    ["https://git.example.org/#x"] = "query",
    ["https://git.example.org/a%0d"] = "escapes",
  }) do
    local base, err = urls.parse_base(given)
    H.eq(base, nil, "refused: " .. vim.inspect(given))
    H.contains(err, reason, "with its reason: " .. vim.inspect(given))
    H.excludes(err, "hunter2", "and without the password")
  end
  H.contains(select(2, urls.parse_base(5)), "string", "a number is refused too")

  ---Runs `fn` under these options; answers the notices of `setup()`.
  local function with(opts, fn)
    local notes = {}
    local debug_mod = require("reposcope.utils.debug")
    local saved = debug_mod.notify
    debug_mod.notify = function(msg) notes[#notes + 1] = msg end
    local ok, err = pcall(function()
      config.setup(opts)
      if fn then fn() end
    end)
    debug_mod.notify = saved
    config.setup({})
    if not ok then error(err, 0) end
    return table.concat(notes, "\n")
  end

  local function repo(owner, name, html_url) return { owner = { login = owner }, name = name, html_url = html_url } end

  -- setup() says what is wrong, and nothing falls back to the public host ---------------------
  for label, providers in pairs({
    ["providers.gitlab.base_url must start with"] = { gitlab = { base_url = "ftp://x" } },
    ["providers.gitlab.base_url must be a string"] = { gitlab = { base_url = 5 } },
    ["providers.gitlab must be a table"] = { gitlab = "https://git.example.org" },
    ["providers.gitlab.send_token must be true or false"] = {
      gitlab = { base_url = "https://git.example.org", send_token = "yes" },
    },
    ["providers must be a table"] = "https://git.example.org",
  }) do
    local said = with({ provider = "gitlab", providers = providers }, function()
      H.eq(urls.api("gitlab"), "", "no host while it is wrong: " .. label)
      H.eq((urls.page(repo("o", "r"))), nil, "and no page to open")
    end)
    H.contains(said, label, "setup() reports it")
    H.contains(said, "Nothing is requested from gitlab", "with the consequence")
  end
  H.eq(with({ providers = { github = { base_url = "https://git.example.org" } } }), "", "a usable address is no notice")

  do
    vim.env.REPOSCOPE_CODEBERG_BASE_URL = "ftp://x"
    local ok, said = pcall(with, {})
    vim.env.REPOSCOPE_CODEBERG_BASE_URL = nil
    H.ok(ok, "an unusable environment variable does not raise")
    H.contains(said, "REPOSCOPE_CODEBERG_BASE_URL must start with", "it is reported under its own name")
  end

  -- The public host spelled out is no override ----------------------------------------------
  with({ providers = { github = { base_url = "https://github.com/" } } }, function()
    H.eq(urls.override("github"), nil, "https://github.com is the public host")
    H.eq(urls.api("github"), "https://api.github.com", "with its own API host")
  end)

  -- An instance below a path ------------------------------------------------------------------
  local SUB = "https://git.example.org/forge"
  with({ providers = { github = { base_url = SUB }, gitlab = { base_url = SUB } } }, function()
    local zip = require("reposcope.providers.gitlab.clone.clone_command").build_command(
      "curl",
      SUB .. "/g/sub/p.git",
      "/tmp/p",
      "main"
    )
    H.eq(zip[#zip], SUB .. "/g/sub/p/-/archive/main/p-main.zip", "the path is not doubled in the archive URL")
    local blob = require("reposcope.providers.github.readme.readme_urls").get_urls(SUB .. "/o/r/blob/dev/README.md")
    H.eq(blob.api, SUB .. "/api/v3/repos/o/r/readme?ref=dev", "a blob URL below a path is taken apart")
  end)

  -- The page in the browser is the active provider's ------------------------------------------
  with(
    { provider = "gitlab" },
    function() H.eq(urls.page(repo("g", "p")), "https://gitlab.com/g/p", "GitLab's page") end
  )
  with({ provider = "codeberg", providers = { codeberg = { base_url = SUB } } }, function()
    H.eq(urls.page(repo("o", "r")), SUB .. "/o/r", "the own instance's page")
    H.eq(urls.page(repo("o", "r", SUB .. "/o/r.git")), SUB .. "/o/r", "the address it reported, as a page")
    H.eq(
      urls.page(repo("o", "r", "https://github.com/o/r")),
      "https://github.com/o/r",
      "a favorite of the public host is not looked for on the own instance"
    )
    H.eq(urls.page(repo("o", "r", "file:///etc/passwd")), SUB .. "/o/r", "an address that is no web page is not opened")
  end)
  for module, open in pairs({ readme_viewer = "open_viewer", readme_editor = "open_editor" }) do
    with({ provider = "gitlab" }, function()
      local opened = {}
      local html = function() return "<div>" end
      H.with_stubs({
        ["reposcope.cache.repository_cache"] = {
          get_selected = function() return { name = "p", owner = { login = "g" } } end,
        },
        ["reposcope.cache.readme_cache"] = { get = html, get_ram = html, get_file = html },
        ["reposcope.utils.os"] = { open_url = function(url) opened[#opened + 1] = url end },
      }, { "reposcope.ui.actions." .. module }, function()
        require("reposcope.ui.actions." .. module)[open]()
        H.eq(opened[1], "https://gitlab.com/g/p", module .. " opens the page of the active provider")
        config.options.providers = { gitlab = { base_url = "ftp://x" } }
        require("reposcope.ui.actions." .. module)[open]()
        H.eq(#opened, 1, module .. " opens nothing without a usable address")
      end)
    end)
  end

  -- The README cache tells hosts apart --------------------------------------------------------
  do
    local cache = require("reposcope.cache.readme_cache")
    local public = cache.file_path("o", "r")
    H.contains(public, "/github__o__r.md", "the public host keeps its file names")
    cache.set_ram("o", "r", "public text")
    with({ providers = { github = { base_url = "https://git.example.org" } } }, function()
      H.contains(cache.file_path("o", "r"), "/github_git.example.org__o__r.md", "an own instance has its own")
      H.eq(cache.get_ram("o", "r"), nil, "the README of github.com is not shown for it")
    end)
    H.eq(cache.get_ram("o", "r"), "public text", "and it is still there for github.com")

    with({ providers = { github = { base_url = "https://git.example.org" } } }, function()
      cache.set_ram("o", "r", "own text")
      cache.set_file("o", "r", "own text")
      cache.clear("o", "r", "ram")
      H.eq(cache.warm_ram_from_file_cache(), 1, "the warm-up reads the file of the own instance")
      H.contains(cache.get_ram("o", "r"), "own text", "under its own name")
      cache.clear("o", "r", "both")
    end)
    cache.clear("o", "r", "ram")
  end

  -- Results of one host are not shown for the next --------------------------------------------
  do
    local reposcope = require("reposcope")
    local results = require("reposcope.cache.repository_cache")
    local one = { total_count = 1, items = { { name = "r", owner = { login = "o" }, html_url = "https://x/o/r" } } }
    local own = { providers = { github = { base_url = "https://git.example.org" } } }
    reposcope.setup({})
    results.set(one, true)
    reposcope.setup({})
    H.eq(#results.get().items, 1, "the same host keeps its results")
    reposcope.setup(own)
    H.eq(#(results.get().items or {}), 0, "another host starts without them")
    reposcope.setup({})
  end

  -- An own GitHub instance is asked through the API only ------------------------------------------
  with({ providers = { github = { base_url = "https://git.example.org" } } }, function()
    local asked = {}
    local function fetch(kind)
      return function(_, _, _, cb)
        asked[#asked + 1] = kind
        cb(false)
      end
    end
    H.with_stubs({
      ["reposcope.providers.github.readme.readme_fetcher"] = { fetch_raw = fetch("raw"), fetch_api = fetch("api") },
    }, { "reposcope.providers.github.readme.readme_manager" }, function()
      local manager = require("reposcope.providers.github.readme.readme_manager")
      manager.prefetch({ name = "r", owner = { login = "o" } })
      H.eq(table.concat(asked, ","), "api", "never through the raw route, which redirects there")
    end)
  end)

  -- :checkhealth says where the token goes ------------------------------------------------------
  do
    local lines = {}
    local saved = vim.health
    local function record(msg) lines[#lines + 1] = msg end
    ---@diagnostic disable-next-line: assign-type-mismatch
    vim.health = { start = record, ok = record, info = record, warn = record, error = record }
    local ok, err = pcall(with, {
      providers = {
        github = { base_url = "https://a.example", send_token = true },
        gitlab = { base_url = "http://b.example", send_token = true },
        codeberg = { base_url = "ftp://c.example" },
      },
    }, function()
      H.with_stubs({}, { "reposcope.health" }, function() require("reposcope.health").check() end)
    end)
    vim.health = saved
    if not ok then error(err, 0) end
    local report = table.concat(lines, "\n")
    H.contains(report, "github is at https://a.example; its token is sent there", "approved")
    H.contains(report, "gitlab is at http://b.example; its token is not sent there: the address is not https", "plain")
    H.contains(report, "providers.codeberg.base_url must start with", "unusable")
  end
end
