---@diagnostic disable: need-check-nil
-- TESTS/favorites_move_spec.lua — the favorites moved from the cache directory to `stdpath("data")`: a file from
-- the former place is taken over once, and never over a file that is already at the new one.

return function(H)
  local dir, cleanup = H.fixture("favorites_move")
  local config = require("reposcope.config")
  local saved_path, saved_legacy = config.get_favorites_path, config.get_legacy_favorites_path

  -- A fresh session with its own pair of places below the fixture.
  local function session(case)
    local legacy = dir .. "/" .. case .. "/cache/favorites.json"
    local path = dir .. "/" .. case .. "/data/favorites.json"
    vim.fn.mkdir(vim.fs.dirname(legacy), "p")
    config.get_favorites_path = function() return path end
    config.get_legacy_favorites_path = function() return legacy end
    local function load_module()
      package.loaded["reposcope.state.favorites_state"] = nil
      return require("reposcope.state.favorites_state")
    end
    return load_module, path, legacy
  end
  local function entry(name) return vim.json.encode({ { owner = "o", name = name } }) end
  local function exists(path) return vim.uv.fs_stat(path) ~= nil end

  local ok, err = pcall(function()
    local load_module, path, legacy = session("moved")
    vim.fn.writefile({ entry("kept") }, legacy)
    H.ok(load_module().is_favorite("o", "kept"), "a favorite saved in the cache directory is still one")
    H.ok(exists(path), "the file is at the new place")
    H.falsy(exists(legacy), "and no longer in the cache")

    load_module, path, legacy = session("both")
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile({ entry("newer") }, path)
    vim.fn.writefile({ entry("older") }, legacy)
    local favorites = load_module()
    H.ok(favorites.is_favorite("o", "newer"), "the file at the new place wins")
    H.falsy(favorites.is_favorite("o", "older"), "the former one is not taken over it")

    load_module, path, legacy = session("cleared")
    vim.fn.writefile({ entry("gone") }, legacy)
    load_module().clear_all()
    H.falsy(exists(legacy), "clearing before the first read leaves no former file behind")
    vim.fn.delete(path)
    H.eq(#load_module().list(), 0, "which would bring the cleared favorites back")

    -- The new place cannot be made: a file stands where its folder would be.
    load_module, path, legacy = session("stuck")
    vim.fn.writefile({ "x" }, vim.fs.dirname(path))
    vim.fn.writefile({ entry("stays") }, legacy)
    H.ok(load_module().is_favorite("o", "stays"), "what cannot be moved is read where it is")
    H.ok(exists(legacy), "and stays there")
  end)

  config.get_favorites_path, config.get_legacy_favorites_path = saved_path, saved_legacy
  package.loaded["reposcope.state.favorites_state"] = nil
  cleanup()
  assert(ok, err)
end
