-- TESTS/favorites_provider_spec.lua — a favorite is a repository of one provider (and, self-hosted, of one address):
-- the same `owner/name` elsewhere is another one. Files saved before that keep every entry and field, and an action
-- on a favorite asks the favorite's own provider, not the active one.
---@diagnostic disable: need-check-nil, undefined-field

return function(H)
  local dir, cleanup = H.fixture("favorites_provider")
  local config = require("reposcope.config")
  local getters = {
    get_favorites_path = dir .. "/favorites.json",
    get_legacy_favorites_path = dir .. "/legacy.json",
    get_readme_meta_path = dir .. "/readme_meta.json",
    get_readme_filecache_dir = dir .. "/readme",
  }
  local saved = {}
  for name, path in pairs(getters) do
    saved[name] = config[name]
    config[name] = function() return path end
  end
  local saved_provider, saved_providers = config.options.provider, config.options.providers
  config.options.provider, config.options.providers = "github", nil

  local function fresh()
    package.loaded["reposcope.state.favorites_state"] = nil
    return require("reposcope.state.favorites_state")
  end
  local function write(list) vim.fn.writefile({ vim.json.encode(list) }, getters.get_favorites_path) end
  local function read() return vim.json.decode(H.read(getters.get_favorites_path)) end
  local function by_name(list, name)
    for _, fav in ipairs(list) do
      if fav.name == name then return fav end
    end
  end
  local function repo(name, url, src)
    return { owner = { login = "o" }, name = name, description = "d", html_url = url, reposcope_source = src }
  end

  local ok, err = pcall(function()
    local github, gitlab = { provider = "github" }, { provider = "gitlab" }

    -- A file from before providers were recorded ------------------------------
    write({
      { owner = "o", name = "hub", html_url = "https://github.com/o/hub", note = "mine" },
      { owner = "o", name = "lab", html_url = "https://GitLab.com/o/lab.git" },
      { owner = "o", name = "bare" },
      { owner = "o", name = "own", html_url = "https://git.example.org/o/own.git" },
    })
    local favs = fresh()
    H.ok(favs.is_favorite("o", "hub"), "a github.com URL is GitHub")
    H.ok(favs.is_favorite("o", "lab", gitlab), "a gitlab.com URL is GitLab")
    H.falsy(favs.is_favorite("o", "lab", github), "and not GitHub's repository of that name")
    H.ok(favs.is_favorite("o", "bare"), "without a URL it is GitHub")

    -- The same name on another provider is another favorite --------------------
    H.ok(favs.toggle(repo("hub", "https://gitlab.com/o/hub.git", gitlab)), "added beside GitHub's")
    H.eq(#favs.list(), 5, "nothing replaced")
    local list = read()
    H.eq(#list, 5, "and nothing lost on disk")
    H.eq(by_name(list, "lab").provider, "gitlab", "the provider a URL proves is recorded")
    H.eq(list[1].note, "mine", "an unknown field stays")
    H.eq(by_name(list, "own").provider, nil, "a guess is not recorded")

    local unknown = require("reposcope.providers.source").of_favorite(by_name(list, "own"))
    favs.toggle(repo("own", "https://git.example.org/o/own.git", unknown))
    favs.toggle(repo("own", "https://git.example.org/o/own.git", unknown))
    H.eq(by_name(read(), "own").provider, nil, "nor when it is removed and added again")

    H.falsy(favs.is_favorite("o", "own", github), "nor is it GitHub's repository of that name")
    H.ok(favs.toggle(repo("own", "https://github.com/o/own", github)), "which is added beside it")
    H.falsy(favs.toggle(repo("own", "https://github.com/o/own", github)), "and removed again")
    H.ok(favs.is_favorite("o", "own", unknown), "without taking the other along")

    H.falsy(favs.toggle(repo("hub", "https://github.com/o/hub", github)), "GitHub's is removed")
    H.ok(fresh().is_favorite("o", "hub", gitlab), "GitLab's stays")

    -- An own instance --------------------------------------------------------
    config.options.providers = { gitlab = { base_url = "https://git.example.org" } }
    favs = fresh()
    local own = { provider = "gitlab", base_url = "https://git.example.org" }
    H.ok(favs.is_favorite("o", "own", own), "an old entry on the configured address is found there")
    H.falsy(favs.is_favorite("o", "hub", own), "gitlab.com's is another one")
    favs.toggle(repo("new", "https://git.example.org/o/new.git", own))
    H.eq(by_name(read(), "new").base_url, "https://git.example.org", "the address is saved")
    config.options.providers = nil
    H.ok(fresh().is_favorite("o", "new", own), "and kept when the configuration changes")
    H.falsy(fresh().is_favorite("o", "new", gitlab), "without becoming gitlab.com's")

    -- What a saved URL or address says about its host --------------------------
    local sources = require("reposcope.providers.source")
    local function scope_of(fav) return sources.scope(sources.of_favorite(fav)) end
    for url, scope in pairs({
      ["https://github.com.evil.example/o/r"] = "unknown@github.com.evil.example",
      ["https://github.com@evil.example/o/r"] = "unknown@evil.example",
      ["https://me:secret@git.example.org/o/r"] = "unknown@git.example.org",
      ["git@gitlab.com:o/r.git"] = "unknown@invalid",
      ["https://GITHUB.com/o/r/"] = "github",
    }) do
      H.eq(scope_of({ html_url = url }), scope, url)
      H.eq(sources.reachable(sources.of_favorite({ html_url = url })), scope == "github", url .. ": is it asked")
    end
    H.eq(
      scope_of({ provider = "gitlab", base_url = "HTTPS://Git.Example.org/" }),
      sources.scope(own),
      "case and a trailing slash of a saved address do not matter"
    )
    for _, bad in ipairs({ 5, "git.example.org", "https://a:b@git.example.org" }) do
      local src = sources.of_favorite({ provider = "gitlab", base_url = bad })
      H.falsy(sources.reachable(src), "an address that is none does not become gitlab.com: " .. tostring(bad))
    end

    -- Who is asked: the favorite's provider, not the active one ----------------
    local source = require("reposcope.providers.source")
    local asked, cloned = {}, {}
    local function entry(name)
      return {
        readme_manager = {
          fetch_for_selected = function() asked[#asked + 1] = name end,
          prefetch = function() asked[#asked + 1] = name end,
        },
        cloner = { clone = function(_, _, infos) cloned[#cloned + 1] = { name, infos } end },
        repo_fetcher = {},
        query_builder = {},
      }
    end
    local selected
    H.with_stubs({
      ["reposcope.providers.github.entrypoint"] = entry("github"),
      ["reposcope.providers.gitlab.entrypoint"] = entry("gitlab"),
      ["reposcope.providers.codeberg.entrypoint"] = entry("codeberg"),
      ["reposcope.cache.repository_cache"] = {
        get_selected = function() return selected end,
        clear_relevance_result = function() end,
      },
    }, { "reposcope.controllers.provider_controller", "reposcope.controllers.clone_info" }, function()
      local saved_input = vim.ui.input
      -- The controller binds `vim.ui.input` when it loads.
      vim.ui.input = function(_, on_confirm) on_confirm(dir) end
      package.loaded["reposcope.controllers.provider_controller"] = nil
      local controller = require("reposcope.controllers.provider_controller")
      vim.ui.input = saved_input

      selected = repo("lab", "https://gitlab.com/o/lab.git", gitlab)
      controller.prefetch_readme(selected)
      controller.start_clone()
      vim.wait(200, function() return #cloned == 1 end)
      H.eq(asked[1], "gitlab", "the README of a GitLab favorite is asked from GitLab")
      H.eq(cloned[1][1], "gitlab", "and GitLab's cloner clones it")
      H.eq(cloned[1][2].other_host, nil, "with the configured tool")

      -- Its instance is not configured any more: no request, and git for the clone.
      selected = repo("new", "https://git.example.org/o/new.git", own)
      local done
      controller.prefetch_readme(selected, function(okay) done = okay end)
      vim.wait(200, function() return done ~= nil end)
      H.eq(done, false, "no other host is asked in its place")
      H.eq(#asked, 1, "not even GitLab's public one")
      controller.start_clone()
      vim.wait(200, function() return #cloned == 2 end)
      H.eq(cloned[2][2].other_host, true, "the clone is told to use plain git")
    end)

    -- The README cache files under the favorite's provider --------------------
    local cache = require("reposcope.cache.readme_cache")
    cache.set_ram("o", "lab", "# gitlab", source.scope(gitlab))
    H.eq(cache.get("o", "lab", source.scope(gitlab)), "# gitlab", "found under GitLab")
    H.eq(cache.get_ram("o", "lab"), nil, "not as the active provider's README")
    cache.readme_cache["gitlab/o/lab"] = nil
  end)

  for name, fn in pairs(saved) do
    config[name] = fn
  end
  config.options.provider, config.options.providers = saved_provider, saved_providers
  package.loaded["reposcope.state.favorites_state"] = nil
  cleanup()

  if not ok then error(err, 0) end
end
