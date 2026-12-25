-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- TESTS/favorites_state_spec.lua — persisted favorites: load/toggle, and
-- that a corrupt favorites.json is backed up rather than silently discarded.

return function(H)
  local dir, cleanup = H.fixture("favorites_state")
  local favorites_path = dir .. "/favorites.json"

  local config = require("reposcope.config")
  local original_get_path = config.get_favorites_path
  config.get_favorites_path = function() return favorites_path end

  local function reload()
    package.loaded["reposcope.state.favorites_state"] = nil
    package.loaded["reposcope.cache.readme_cache"] = package.loaded["reposcope.cache.readme_cache"] or nil
    return require("reposcope.state.favorites_state")
  end

  local ok, err = pcall(function()
    -- Toggle on / off ----------------------------------------------------------
    local favs = reload()
    local repo = {
      owner = { login = "nvim-telescope" },
      name = "telescope.nvim",
      description = "Find files",
      html_url = "https://github.com/nvim-telescope/telescope.nvim",
      default_branch = "master",
      stargazers_count = 100,
    }

    H.falsy(favs.is_favorite("nvim-telescope", "telescope.nvim"), "not a favorite yet")
    local now_fav = favs.toggle(repo)
    H.ok(now_fav, "toggle() reports true when adding")
    H.ok(favs.is_favorite("nvim-telescope", "telescope.nvim"), "is_favorite() sees the addition")
    H.eq(#favs.list(), 1, "one persisted favorite")

    local now_unfav = favs.toggle(repo)
    H.falsy(now_unfav, "toggle() reports false when removing")
    H.falsy(favs.is_favorite("nvim-telescope", "telescope.nvim"), "is_favorite() sees the removal")

    -- Corrupt file is backed up, not silently discarded -------------------------
    favs.toggle(repo) -- re-add, so there is something real to lose
    H.eq(#favs.list(), 1, "one favorite persisted before corrupting the file")

    vim.fn.writefile({ "{not valid json" }, favorites_path)
    local corrupt_path = favorites_path .. ".corrupt"
    vim.fn.delete(corrupt_path)

    favs = reload()
    local loaded = favs.load()
    H.eq(type(loaded), "table", "corrupt file loads as a table, not an error")
    H.eq(#loaded, 0, "corrupt file loads as empty, not a crash")
    H.ok(vim.fn.filereadable(corrupt_path) == 1, "corrupt file was backed up to favorites.json.corrupt")
    H.eq(H.read(corrupt_path), "{not valid json", "backup preserves the original corrupt bytes")

    -- The bug this guards against: toggling now must not have silently
    -- destroyed the corrupt file without a trace -- it already is backed up
    -- above, and the very next toggle only has to not error out.
    favs.toggle(repo)
    H.eq(#favs.list(), 1, "toggling after a corrupt load still works and persists")

    -- A later load() while the file is still corrupt must not clobber an
    -- existing backup with a second, possibly different one (LLS-31: the
    -- backup write itself is a plain io.open/file:write, whose failure is a
    -- nil/false return rather than a Lua error, so only a real check of the
    -- handle and the write result -- not a bare pcall around them -- would
    -- ever have caught it not firing here).
    vim.fn.writefile({ "{different corruption" }, favorites_path)
    favs = reload()
    favs.load()
    H.eq(H.read(corrupt_path), "{not valid json", "the first backup survives a second corrupt load")
    vim.fn.delete(corrupt_path .. ".2")
    vim.fn.delete(corrupt_path)

    -- An empty file is not "corrupt" -- nothing to report, nothing to back
    -- up (same as cache.readme_cache's freshness sidecar).
    vim.fn.writefile({}, favorites_path)
    favs = reload()
    local empty_loaded = favs.load()
    H.eq(type(empty_loaded), "table", "an empty file loads as a table, not an error")
    H.eq(#empty_loaded, 0, "and as empty")
    H.eq(vim.fn.filereadable(corrupt_path), 0, "no backup slot is consumed for it")

    -- Every broken version is kept, not only the first ----------------------------
    vim.fn.writefile({ "{first" }, favorites_path)
    reload().toggle(repo)
    vim.fn.writefile({ "{second" }, favorites_path)
    reload().toggle(repo)
    H.eq(H.read(corrupt_path), "{first", "the first broken file is kept")
    H.eq(H.read(corrupt_path .. ".2"), "{second", "and so is a later one")

    -- An object is no list of favorites: an entry added to it would not be found again.
    local newer = '{"version":2,"favorites":[]}'
    vim.fn.writefile({ newer }, favorites_path)
    reload().toggle(repo)
    H.eq(H.read(corrupt_path .. ".3"), newer, "a file of another shape is kept as it was")
    H.eq(#reload().list(), 1, "and the new favorite is readable")

    -- Entries nothing can be done with stay in the file and out of the views -------
    local odd = '[5,"x",{"owner":null,"name":"b"},{"owner":"o","name":"c","readme":null,"stargazers_count":"9"}]'
    vim.fn.writefile({ odd }, favorites_path)
    favs = reload()
    local list = favs.list()
    H.eq(#list, 1, "only what names a repository is listed")
    H.eq(list[1].name, "c", "an entry with odd fields is")
    H.eq(list[1].readme, nil, "a JSON null is no README")
    H.eq(list[1].stargazers_count, nil, "and a text no number")
    favs.toggle(repo)
    local raw = vim.json.decode(H.read(favorites_path))
    H.eq(#raw, 5, "nothing is dropped from the file")
    H.eq(raw[4].stargazers_count, "9", "not even a field")

    -- A file that cannot be read for a moment, or not be written, costs nobody's entries ---
    local fs_json = require("lib.nvim.fs.json")
    local real_read, real_write = fs_json.read, fs_json.write
    local real_may = package.loaded["reposcope.utils.may_replace"]
    local stubbed, stub_err = pcall(function()
      vim.fn.writefile({ '[{"owner":"o","name":"old"}]' }, favorites_path)
      fs_json.read = function() return nil, "read failed: EBUSY" end
      package.loaded["reposcope.utils.may_replace"] = function() return false, nil, "EBUSY" end
      favs = reload()
      favs.toggle(repo)
      H.eq(H.read(favorites_path), '[{"owner":"o","name":"old"}]', "an unreadable file is not written over")
      fs_json.read, package.loaded["reposcope.utils.may_replace"] = real_read, real_may

      fs_json.write = function() return false, "disk full" end
      favs.toggle({ owner = { login = "o" }, name = "second" })
      fs_json.write = real_write
      -- Another Neovim saves in the meantime.
      vim.fn.writefile({ '[{"owner":"o","name":"old"},{"owner":"o","name":"other"}]' }, favorites_path)
      favs.toggle({ owner = { login = "o" }, name = "third" })
      local names = vim.tbl_map(function(fav) return fav.name end, reload().list())
      H.eq(table.concat(names, " "), "old other telescope.nvim second third", "every change is made up for, once")
    end)
    fs_json.read, fs_json.write = real_read, real_write
    package.loaded["reposcope.utils.may_replace"] = real_may
    if not stubbed then error(stub_err, 0) end
  end)

  config.get_favorites_path = original_get_path
  package.loaded["reposcope.state.favorites_state"] = nil
  cleanup()

  if not ok then error(err, 0) end
end
