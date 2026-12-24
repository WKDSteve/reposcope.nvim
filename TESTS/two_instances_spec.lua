-- TESTS/two_instances_spec.lua — two Neovims on the same favorites, query and freshness files.
--
-- Each module loads its file once and rewrites the whole of it on every change. The second instance is played by a
-- second copy of the module: same files, its own memory.
---@diagnostic disable: need-check-nil

return function(H)
  local dir, cleanup = H.fixture("two_instances")
  local config = require("reposcope.config")
  local getters = {
    get_favorites_path = dir .. "/favorites.json",
    get_query_stats_path = dir .. "/query_stats.json",
    get_readme_meta_path = dir .. "/readme_meta.json",
    get_readme_filecache_dir = dir .. "/readme",
  }
  local saved = {}
  for name, path in pairs(getters) do
    saved[name] = config[name]
    config[name] = function() return path end
  end

  ---@param module string
  local function instance(module)
    package.loaded[module] = nil
    return require(module)
  end
  local function repo(name) return { owner = { login = "o" }, name = name, description = "d" } end

  local ok, err = pcall(function()
    -- Favorites
    do
      local one, two = instance("reposcope.state.favorites_state"), instance("reposcope.state.favorites_state")
      one.load()
      two.load()
      one.toggle(repo("from-one"))
      two.toggle(repo("from-two"))
      local fresh = instance("reposcope.state.favorites_state")
      H.ok(fresh.is_favorite("o", "from-one"), "a favorite of the first Neovim survives one added in the second")
      H.ok(fresh.is_favorite("o", "from-two"), "and the second is saved too")

      -- `one` still shows from-two without a mark: its toggle means "add", not "undo what the other did".
      H.ok(one.toggle(repo("from-two")), "toggling a repository the other Neovim added means adding it")
      H.eq(#instance("reposcope.state.favorites_state").list(), 2, "once, and nothing is removed")

      H.falsy(two.toggle(repo("from-one")), "a favorite taken over from the file can be removed")
      H.falsy(one.toggle(repo("from-one")), "and removing it in the first as well does not bring it back")
      H.eq(#instance("reposcope.state.favorites_state").list(), 1, "one is left")

      -- The file breaks under a running session: the memory is the better copy.
      vim.fn.writefile({ "{broken" }, getters.get_favorites_path)
      one.toggle(repo("later"))
      H.eq(#instance("reposcope.state.favorites_state").list(), 2, "an unreadable file does not cost the favorites")
    end

    -- Query counts
    do
      local one, two = instance("reposcope.state.query_stats"), instance("reposcope.state.query_stats")
      one.load()
      two.load()
      one.record("lua")
      two.record("lua")
      two.record("vim")
      local fresh = instance("reposcope.state.query_stats")
      H.eq(fresh.load().lua, 2, "both searches of the same query count")
      H.eq(fresh.load().vim, 1, "and neither Neovim drops the other's queries")
    end

    -- README freshness: an entry lost here is a README that is never fetched again.
    do
      local one, two = instance("reposcope.cache.readme_cache"), instance("reposcope.cache.readme_cache")
      one.get_cached_updated_at("o", "a")
      two.get_cached_updated_at("o", "a")
      one.set_file("o", "a", "# a")
      one.set_updated_at("o", "a", "v1")
      two.set_file("o", "b", "# b")
      two.set_updated_at("o", "b", "v1")
      local fresh = instance("reposcope.cache.readme_cache")
      H.falsy(fresh.has_fresh("o", "a", "v2"), "a README of the first Neovim still goes stale after the second saved")
      H.falsy(fresh.has_fresh("o", "b", "v2"), "as does the second's own")

      -- The RAM copy of `one` is the text of v1, whatever the file says by now.
      one.set_ram("o", "a", "# a")
      two.set_updated_at("o", "a", "v2")
      one.set_updated_at("o", "c", "v1")
      H.falsy(one.has_fresh("o", "a", "v2"), "a newer stamp of the other does not make this session's old text fresh")

      two.clear("o", "b")
      H.eq(
        instance("reposcope.cache.readme_cache").get_cached_updated_at("o", "c"),
        "v1",
        "clearing one README keeps the stamps of the other Neovim"
      )
    end
  end)

  for name, fn in pairs(saved) do
    config[name] = fn
  end
  for _, module in ipairs({ "state.favorites_state", "state.query_stats", "cache.readme_cache" }) do
    package.loaded["reposcope." .. module] = nil
  end
  cleanup()
  if not ok then error(err, 0) end
end
