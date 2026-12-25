-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- TESTS/query_stats_spec.lua — the persisted search-frequency counters behind
-- `:Reposcope queries`. Runs against a fixture file, with
-- `config.get_query_stats_path` redirected before the module is loaded.

return function(H)
  local dir, cleanup = H.fixture("query_stats")
  local path = dir .. "/query_stats.json"

  local config = require("reposcope.config")
  local saved_path_fn = config.get_query_stats_path
  config.get_query_stats_path = function() return path end

  local function reload()
    package.loaded["reposcope.state.query_stats"] = nil
    return require("reposcope.state.query_stats")
  end

  local ok, err = pcall(function()
    -------------------------------------------------------------------------
    -- Nothing recorded yet
    -------------------------------------------------------------------------
    local stats = reload()
    H.eq(next(stats.load()), nil, "a missing file loads as an empty table")
    H.eq(#stats.top(10), 0, "with no top queries")

    -------------------------------------------------------------------------
    -- Recording
    -------------------------------------------------------------------------
    stats.record("neovim plugin")
    stats.record("neovim plugin")
    stats.record("telescope")
    H.eq(stats.load()["neovim plugin"], 2, "a repeated query is counted twice")
    H.eq(stats.load()["telescope"], 1, "and a single one once")
    H.ok(vim.fn.filereadable(path) == 1, "the counts are persisted immediately")

    -- Nothing meaningful to record must not create a phantom entry.
    stats.record("")
    stats.record(nil)
    stats.record(42)
    H.eq(vim.tbl_count(stats.load()), 2, "an empty or non-string query records nothing")

    -------------------------------------------------------------------------
    -- Ranking
    -------------------------------------------------------------------------
    stats.record("zzz")
    stats.record("aaa")
    local top = stats.top(10)
    H.eq(top[1].query, "neovim plugin", "the most frequent query comes first")
    H.eq(top[1].count, 2, "with its count")
    -- Ties are broken alphabetically, so the list does not reshuffle between
    -- two runs that recorded the same thing.
    H.eq(top[2].query, "aaa", "ties are broken alphabetically, ascending")
    H.eq(top[3].query, "telescope", "so the order is stable across runs")
    H.eq(top[4].query, "zzz", "all the way down")

    H.eq(#stats.top(2), 2, "top(n) returns at most n")
    H.eq(#stats.top(0), 0, "top(0) returns nothing")
    H.eq(#stats.top(100), 4, "and asking for more than exists returns what there is")

    -------------------------------------------------------------------------
    -- Persistence across sessions
    -------------------------------------------------------------------------
    local reloaded = reload()
    H.eq(reloaded.load()["neovim plugin"], 2, "the counts survive a fresh load")
    reloaded.record("neovim plugin")
    H.eq(reloaded.load()["neovim plugin"], 3, "and keep accumulating from where they were")

    -------------------------------------------------------------------------
    -- A corrupt file is reported, backed up, and stepped over
    -------------------------------------------------------------------------
    vim.fn.writefile({ "{not json" }, path)
    local corrupt_path = path .. ".corrupt"
    vim.fn.delete(corrupt_path)

    local corrupt = reload()
    H.eq(next(corrupt.load()), nil, "a corrupt file loads as empty rather than raising")
    H.ok(vim.fn.filereadable(corrupt_path) == 1, "corrupt file was backed up to query_stats.json.corrupt")
    H.eq(H.read(corrupt_path), "{not json", "backup preserves the original corrupt bytes")

    corrupt.record("fresh start")
    H.eq(corrupt.load()["fresh start"], 1, "and recording still works afterwards")

    -- The earliest backup must survive a second corruption: a later restart
    -- that still finds the file corrupt must not clobber the first-corruption
    -- copy with a second, possibly different one (mirrors readme_cache.lua).
    vim.fn.writefile({ "{different corruption" }, path)
    local again = reload()
    H.eq(next(again.load()), nil, "a second corruption also loads as empty")
    H.eq(H.read(corrupt_path), "{not json", "but the existing backup is left untouched")
    H.eq(H.read(path .. ".corrupt.2"), "{different corruption", "and the second version has a file of its own")

    -- A file that cannot be read for a while keeps its counts.
    do
      vim.fn.writefile({ '{"old":5}' }, path)
      local json = require("lib.nvim.fs.json")
      local real_read, real_open = json.read, io.open
      json.read = function(p)
        if p == path then return nil, "read failed: locked" end
        return real_read(p)
      end
      -- luacheck: ignore 122
      io.open = function(p, mode)
        if p == path then return nil, "Permission denied" end
        return real_open(p, mode)
      end
      local locked = reload()
      local ran, err = pcall(locked.record, "while-locked")
      -- luacheck: ignore 122
      json.read, io.open = real_read, real_open
      assert(ran, err)
      H.eq(vim.fn.readfile(path)[1], '{"old":5}', "nothing is written while the file cannot be read")
      locked.record("after")
      local stored = assert(json.read(path))
      H.eq(stored.old, 5, "the stored count survives the next save")
      H.eq(stored["while-locked"], 1, "and what was counted meanwhile is added")
      H.eq(stored.after, 1)
    end

    -- Without the helper there is no copy, so nothing is written over the file.
    do
      local name = "lib.nvim.fs.quarantine"
      local loaded, preload = package.loaded[name], package.preload[name]
      package.loaded[name] = nil
      package.preload[name] = function() error("not there") end
      -- lib.nvim.fs.may_replace holds its own reference to it, so that one has to be loaded anew
      local dependent = "lib.nvim.fs.may_replace"
      local kept = package.loaded[dependent]
      package.loaded[dependent] = nil
      vim.fn.writefile({ "{third corruption" }, path)
      reload().record("lost?")
      package.loaded[name], package.preload[name] = loaded, preload
      package.loaded[dependent] = kept
      H.eq(H.read(path), "{third corruption", "without a copy the file stays as it is")
    end

    -- lib.nvim.fs.may_replace decides; an older lib.nvim copies nothing, so a broken file stays.
    do
      local name = "lib.nvim.fs.may_replace"
      local loaded, preload = package.loaded[name], package.preload[name]
      local function with_lib(module, fn)
        package.loaded[name] = nil
        package.preload[name] = function()
          if module then return module end
          error("not there")
        end
        local ran, err = pcall(fn)
        package.loaded[name], package.preload[name] = loaded, preload
        assert(ran, err)
      end

      vim.fn.writefile({ '{"held":1}' }, path)
      with_lib(function() return false, nil, "lib says no" end, function() reload().record("held") end)
      H.eq(H.read(path), '{"held":1}', "lib.nvim.fs.may_replace is asked and obeyed")

      with_lib(nil, function()
        vim.fn.writefile({ "{fourth corruption" }, path)
        reload().record("lost?")
        H.eq(H.read(path), "{fourth corruption", "a broken file is not replaced without the lib check")
        H.eq(vim.fn.filereadable(path .. ".corrupt.3"), 0, "with no copy made")
        vim.fn.writefile({ '{"held":1}' }, path)
        reload().record("held")
        H.eq(vim.json.decode(H.read(path)).held, 2, "a healthy file is still saved")
        -- a refusal for another reason names that reason, not the older lib.nvim
        local may_replace = require("reposcope.utils.may_replace")
        local real_stat = vim.uv.fs_stat
        vim.uv.fs_stat = function(p, ...)
          local stat, err, code = real_stat(p, ...)
          if stat and p == path then stat.size = stat.size + 1 end
          return stat, err, code
        end
        local ran, safe, _, why = pcall(may_replace, path, function() return true end)
        vim.uv.fs_stat = real_stat
        H.ok(ran and safe == false, "a short read is refused")
        H.contains(why or "", "short read", "and says so")
      end)
    end

    -------------------------------------------------------------------------
    -- An empty file is not "corrupt" -- nothing to report, nothing to back up
    -------------------------------------------------------------------------
    vim.fn.delete(corrupt_path)
    vim.fn.writefile({}, path)
    local empty = reload()
    H.eq(next(empty.load()), nil, "an empty file loads as empty rather than raising")
    H.eq(vim.fn.filereadable(corrupt_path), 0, "and no backup slot is consumed for it")

    empty.record("after empty")
    H.eq(empty.load()["after empty"], 1, "recording still works afterwards")

    -------------------------------------------------------------------------
    -- Clearing
    -------------------------------------------------------------------------
    corrupt.clear_all()
    H.eq(next(corrupt.load()), nil, "clear_all empties the counters")
    H.eq(#corrupt.top(5), 0, "with nothing left to rank")
    H.eq(next(reload().load()), nil, "and the empty state is what the next session reads")
  end)

  config.get_query_stats_path = saved_path_fn
  package.loaded["reposcope.state.query_stats"] = nil
  cleanup()
  if not ok then error(err, 0) end
end
