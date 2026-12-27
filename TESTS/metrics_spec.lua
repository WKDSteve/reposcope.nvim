-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- TESTS/metrics_spec.lua — request bookkeeping: the session counters, the
-- JSON request log behind `:Reposcope stats`, and the
-- two pure aggregations in `utils.stats` that read the same file.
--
-- `reposcope.config` is replaced wholesale before `metrics` is required: the
-- log path is a module-level constant computed from `stdpath("cache")`, so
-- overriding an option would not move it -- and a test that wrote into the
-- user's real cache directory would be a defect of its own.

return function(H)
  local dir, cleanup = H.fixture("metrics")
  local log_path = dir .. "/request_log.json"

  ---@param opts table  { log_max?: integer, metrics?: boolean, token?: string }
  ---@param fn fun(metrics: table, notes: string[], config_stub: table): nil
  local function with_metrics(opts, fn)
    local notes = {}
    local config_stub = {
      options = {
        metrics = opts.metrics ~= false,
        log_max = opts.log_max or 1000,
        github_token = opts.token or "",
      },
      get_option = function(key)
        if key ~= "logfile_path" then return nil end
        -- `log_path = false` models "the plugin has no usable log path".
        if opts.log_path == false then return nil end
        return opts.log_path or log_path
      end,
    }

    H.with_stubs({
      ["reposcope.config"] = config_stub,
      ["reposcope.utils.debug"] = {
        notify = function(msg) notes[#notes + 1] = msg end,
        is_dev_mode = function() return false end,
        debugf = function() end,
        options = { dev_mode = false },
      },
    }, { "reposcope.utils.metrics" }, function() fn(require("reposcope.utils.metrics"), notes, config_stub) end)
  end

  local ok, err = pcall(function()
    -------------------------------------------------------------------------
    -- Session counters
    -------------------------------------------------------------------------
    -- Its own log file: these calls also write log entries, and a scheduled
    -- write landing after the next block deleted the shared file would make
    -- that block's counts non-deterministic.
    with_metrics({ log_path = dir .. "/counters.json" }, function(metrics)
      local start = metrics.get_session_requests()
      H.eq(start.successful, 0, "a fresh session has recorded no successes")
      H.eq(start.failed, 0, "no failures")
      H.eq(start.cache_hitted, 0, "no cache hits")
      H.eq(start.fcache_hitted, 0, "and no filecache hits")

      metrics.increase_success("u1", "q", "curl", "ctx", 12.5, 200, "https://x")
      metrics.increase_success("u2", "q", "curl", "ctx", 12.5, 200, "https://x")
      metrics.increase_failed("u3", "q", "gh", "ctx", 1, 404, "not found", "https://x")
      metrics.increase_cache_hit("u4", "q", "ram", "readme_manager", "https://x")
      metrics.increase_fcache_hit("u5", "q", "file", "readme_manager", "https://x")

      local after = metrics.get_session_requests()
      H.eq(after.successful, 2, "successes are counted")
      H.eq(after.failed, 1, "failures separately")
      H.eq(after.cache_hitted, 1, "RAM hits separately again")
      H.eq(after.fcache_hitted, 1, "and disk hits on their own")

      -- The returned table is a snapshot, not the live counter.
      after.successful = 99
      H.eq(metrics.get_session_requests().successful, 2, "the snapshot is a copy, not the live counters")
    end)

    -------------------------------------------------------------------------
    -- record_metrics is the on/off switch every call site checks first
    -------------------------------------------------------------------------
    with_metrics({ metrics = false, log_path = dir .. "/counters.json" }, function(metrics, _, config_stub)
      H.falsy(metrics.record_metrics(), "recording is off by default")
      H.ok(metrics.toggle_record_metrics(), "toggling turns it on")
      H.ok(config_stub.options.metrics, "which is stored in the configuration, not a module-local")
      H.falsy(metrics.toggle_record_metrics(), "and toggling again turns it off")
      H.ok(metrics.set_record_metrics(true), "it can also be set outright")
      H.ok(metrics.record_metrics(), "and reads back")
    end)

    -------------------------------------------------------------------------
    -- The request log on disk
    -------------------------------------------------------------------------
    vim.fn.delete(log_path)
    with_metrics({}, function(metrics)
      metrics.increase_success("uuid-a", "nvim", "curl", "fetch_repositories", 42.0, 200, "https://api/x")
      -- The write is scheduled: logging must never happen on the hot path of
      -- a response callback.
      vim.wait(500, function() return vim.fn.filereadable(log_path) == 1 end)

      local logs = vim.json.decode(H.read(log_path))
      local entry = logs["uuid-a:api_success"]
      H.ok(
        entry,
        "the entry is keyed by UUID and type, so a retry of the same request overwrites rather than duplicates"
      )
      H.eq(entry.type, "api_success", "carrying its type")
      H.eq(entry.query, "nvim", "the query")
      H.eq(entry.source, "curl", "the tool that made the request")
      H.eq(entry.context, "fetch_repositories", "the context")
      H.eq(entry.duration_ms, 42.0, "the measured duration")
      H.eq(entry.status_code, 200, "the status")
      H.eq(entry.url, "https://api/x", "and the URL verbatim, not one derived from the query")
      H.contains(entry.timestamp, "T", "with an ISO-8601 UTC timestamp")
      H.contains(entry.timestamp, "Z", "explicitly in UTC")

      metrics.increase_failed("uuid-b", "nvim", "gh", "fetch_repositories", 7, 404, "not found", "https://api/y")
      vim.wait(500, function() return H.read(log_path):find("uuid-b", 1, true) ~= nil end)
      logs = vim.json.decode(H.read(log_path))
      H.eq(logs["uuid-b:api_failed"].error_message, "not found", "a failure records the error message")
      H.eq(vim.tbl_count(logs), 2, "and the log accumulates rather than being replaced")
    end)

    -- An invalid UUID is refused outright: the key is built from it.
    with_metrics({ log_path = dir .. "/counters.json" }, function(metrics, notes)
      metrics.increase_success(42, "q", "curl", "ctx", 1, 200)
      vim.wait(100)
      H.contains(table.concat(notes, "\n"), "Invalid UUID type", "a non-string UUID is reported and not logged")
    end)

    -- The log is bounded: over `log_max`, the oldest entry is evicted.
    vim.fn.delete(log_path)
    with_metrics({ log_max = 3 }, function(metrics)
      for i = 1, 6 do
        metrics.increase_success("uuid-" .. i, "q", "curl", "ctx", 1, 200)
        vim.wait(
          200,
          function() return vim.fn.filereadable(log_path) == 1 and H.read(log_path):find("uuid-" .. i, 1, true) ~= nil end
        )
      end
      local count = vim.tbl_count(vim.json.decode(H.read(log_path)))
      H.ok(count <= 4, "the log stays bounded by log_max rather than growing forever")
      H.ok(count >= 3, "while still keeping roughly that many entries")
    end)

    -- Evicted by age, and down to the bound (it may have been lowered).
    local old = {}
    for i = 1, 20 do
      old[("%x-old"):format(i * 7919)] = { type = "cache_hit", timestamp = ("2026-01-%02dT00:00:00Z"):format(i) }
    end
    vim.fn.writefile({ vim.json.encode(old) }, log_path)
    with_metrics({ log_max = 3 }, function(metrics)
      metrics.increase_success("newest", "q", "curl", "ctx", 1, 200)
      vim.wait(500, function() return H.read(log_path):find("newest", 1, true) ~= nil end)
      local logs = vim.json.decode(H.read(log_path))
      H.eq(vim.tbl_count(logs), 3, "the log is cut down to log_max")
      H.ok(logs["newest:api_success"], "the new entry is in it")
      H.ok(logs[("%x-old"):format(20 * 7919)] and logs[("%x-old"):format(19 * 7919)], "with the latest of the others")
    end)
    vim.fn.delete(log_path)

    -- A write that waits (Windows refuses the rename for a moment, `fs_json.write` retries after a `vim.wait`) lets
    -- the event loop run: the next entry must not be made from the log without this one.
    local fs_json = require("lib.nvim.fs.json")
    local real_write, writes = fs_json.write, 0
    fs_json.write = function(...)
      writes = writes + 1
      if writes == 1 then vim.wait(30) end
      return real_write(...)
    end
    local waited, wait_err = pcall(with_metrics, {}, function(metrics)
      for i = 1, 4 do
        metrics.increase_success("overlap-" .. i, "q", "curl", "ctx", 1, 200)
      end
      vim.wait(2000, function() return writes >= 4 end)
      vim.wait(50)
      H.eq(vim.tbl_count(vim.json.decode(H.read(log_path))), 4, "no entry is lost to a write that had to wait")
    end)
    fs_json.write = real_write
    vim.fn.delete(log_path)
    if not waited then error(wait_err, 0) end

    -- A corrupt log is started over rather than crashing the next request --
    -- but the corrupt bytes are backed up first (ERR-11): the load-modify-
    -- save cycle below would otherwise silently overwrite them with a
    -- single-entry log and no trace they ever existed.
    local backup_path = log_path .. ".corrupt"
    vim.fn.delete(backup_path)
    vim.fn.writefile({ "{not json" }, log_path)
    with_metrics({}, function(metrics, notes)
      metrics.increase_success("after-corruption", "q", "curl", "ctx", 1, 200)
      vim.wait(500, function() return H.read(log_path):find("after-corruption", 1, true) ~= nil end)
      H.contains(table.concat(notes, "\n"), "is not valid JSON", "the corruption is reported")
      H.contains(table.concat(notes, "\n"), backup_path, "naming where the original was kept")
      H.ok(
        vim.json.decode(H.read(log_path))["after-corruption:api_success"],
        "and the new entry is written to a fresh log"
      )
      H.eq(vim.fn.filereadable(backup_path), 1, "the corrupt original is preserved alongside the fresh log")
      H.contains(H.read(backup_path), "{not json", "holding the original, unrecoverable-otherwise bytes")

      -- A second, different broken version must not be dropped because a backup is there already.
      vim.fn.writefile({ "{second" }, log_path)
      metrics.increase_success("after-second", "q", "curl", "ctx", 1, 200)
      vim.wait(500, function() return H.read(log_path):find("after-second", 1, true) ~= nil end)
      H.contains(H.read(backup_path), "{not json", "the first broken version stays")
      H.eq(vim.fn.filereadable(backup_path .. ".2"), 1, "the second one gets its own file")
      H.contains(H.read(backup_path .. ".2"), "{second", "holding its bytes")
      H.contains(table.concat(notes, "\n"), backup_path .. ".2", "and the notice names that file")
    end)
    vim.fn.delete(backup_path)
    vim.fn.delete(backup_path .. ".2")

    -- Valid JSON that is no log is lost to a rewrite just the same.
    for name, content in pairs({ null = "null", list = '[{"type":"api_success"}]' }) do
      vim.fn.writefile({ content }, log_path)
      with_metrics({}, function(metrics, notes)
        metrics.increase_success("after-" .. name, "q", "curl", "ctx", 1, 200)
        vim.wait(500, function() return H.read(log_path):find("after-" .. name, 1, true) ~= nil end)
        H.eq(vim.fn.filereadable(backup_path), 1, name .. ": the original is kept")
        H.contains(H.read(backup_path), content, name .. ": with its bytes")
        H.contains(table.concat(notes, "\n"), "is not a request log", name .. ": and that is reported")
        H.eq(vim.tbl_count(vim.json.decode(H.read(log_path))), 1, name .. ": the fresh log holds the new entry only")
      end)
      vim.fn.delete(backup_path)
    end

    -- No copy, no write: the broken log stays, and only the first request says so.
    local helper = "reposcope.utils.may_replace"
    local real_may = package.loaded[helper]
    package.loaded[helper] = function() return false, nil, "EBUSY" end
    vim.fn.writefile({ "{stays" }, log_path)
    local refused, refused_err = pcall(with_metrics, {}, function(metrics, notes)
      metrics.increase_success("refused-1", "q", "curl", "ctx", 1, 200)
      metrics.increase_success("refused-2", "q", "curl", "ctx", 1, 200)
      vim.wait(500, function() return #notes > 0 end)
      vim.wait(50)
      H.contains(H.read(log_path), "{stays", "a log that could not be copied is not replaced")
      H.eq(#notes, 1, "said once, not per request")
      H.contains(notes[1] or "", "EBUSY", "with the reason")
    end)
    package.loaded[helper] = real_may
    vim.fn.delete(log_path)
    if not refused then error(refused_err, 0) end

    -- A log that cannot be read for a moment is no empty log.
    local real_read = fs_json.read
    fs_json.read = function() return nil, "read failed: EBUSY" end
    vim.fn.writefile({ '{"kept:api_success":{"type":"api_success"}}' }, log_path)
    local unread, unread_err = pcall(with_metrics, {}, function(metrics, notes)
      metrics.increase_success("unread", "q", "curl", "ctx", 1, 200)
      vim.wait(500, function() return #notes > 0 end)
      H.contains(H.read(log_path), "kept:api_success", "the entries of an unreadable log are not replaced")
      H.contains(notes[1] or "", "EBUSY", "and the reason is reported")
    end)
    fs_json.read = real_read
    vim.fn.delete(log_path)
    if not unread then error(unread_err, 0) end

    -------------------------------------------------------------------------
    -- Totals read back from the log
    -------------------------------------------------------------------------
    vim.fn.delete(log_path)
    with_metrics({}, function(metrics)
      local zero = metrics.get_total_requests()
      H.eq(zero.successful, 0, "a missing log file totals zero, silently")
      H.eq(zero.failed, 0, "across every counter")

      vim.fn.writefile({}, log_path)
      H.eq(metrics.get_total_requests().successful, 0, "an empty log file totals zero too")

      vim.fn.writefile({
        vim.json.encode({
          ["a:api_success"] = { type = "api_success", duration_ms = 10, query = "alpha" },
          ["b:api_success"] = { type = "api_success", duration_ms = 30, query = "alpha" },
          ["c:api_failed"] = { type = "api_failed", query = "beta" },
          ["d:cache_hit"] = { type = "cache_hit", query = "alpha" },
          ["e:filecache_hit"] = { type = "filecache_hit", query = "gamma" },
          ["f:something_else"] = { type = "unrecognised" },
        }),
      }, log_path)

      local totals = metrics.get_total_requests()
      H.eq(totals.successful, 2, "successes are totalled by type")
      H.eq(totals.failed, 1, "failures too")
      H.eq(totals.cache_hitted, 1, "RAM hits")
      H.eq(totals.fcache_hitted, 1, "and disk hits -- an unrecognised type is ignored, not miscounted")
    end)

    with_metrics({ log_path = false }, function(metrics, notes)
      local totals = metrics.get_total_requests()
      H.eq(totals.successful, 0, "without a log path the totals are zero")
      H.contains(table.concat(notes, "\n"), "logfile path invalid", "and the reason is reported")
    end)

    vim.fn.writefile({ "{not json" }, log_path)
    with_metrics({}, function(metrics, notes)
      H.eq(metrics.get_total_requests().successful, 0, "a corrupt log totals zero")
      H.contains(table.concat(notes, "\n"), "Error reading stats file", "and is reported")
    end)

    -------------------------------------------------------------------------
    -- utils.stats: the aggregations behind `:Reposcope stats`
    -------------------------------------------------------------------------
    local function with_stats(fn)
      H.with_stubs({
        ["reposcope.config"] = {
          options = { metrics = true, log_max = 1000 },
          get_option = function(key)
            if key == "logfile_path" then return log_path end
            return nil
          end,
        },
      }, { "reposcope.utils.stats", "reposcope.utils.metrics" }, function() fn(require("reposcope.utils.stats")) end)
    end

    vim.fn.writefile({
      vim.json.encode({
        ["a:api_success"] = { type = "api_success", duration_ms = 10, query = "alpha" },
        ["b:api_success"] = { type = "api_success", duration_ms = 30, query = "alpha" },
        ["c:api_failed"] = { type = "api_failed", query = "beta" },
      }),
    }, log_path)

    with_stats(function(stats)
      local average, frequent = stats.calculate_extended_stats()
      -- The average is over *successful* requests only: a failure that
      -- returned in 1ms because the host refused the connection says nothing
      -- about how fast the API is.
      H.eq(average, 20, "the average duration is taken over successful requests only")
      H.eq(frequent, "alpha", "and the most frequent query wins")

      H.eq(stats.get_most_frequent_query({}), "N/A", "with no queries at all there is no answer")
      H.eq(stats.get_most_frequent_query({ only = 1 }), "only", "a single query is trivially the most frequent")
      H.eq(stats.get_most_frequent_query({ a = 5, b = 2 }), "a", "otherwise the highest count wins")
    end)

    vim.fn.delete(log_path)
    local notes = {}
    H.with_stubs({
      ["reposcope.utils.debug"] = { notify = function(message) notes[#notes + 1] = message end },
      ["reposcope.config"] = {
        options = { metrics = false },
        get_option = function(key)
          if key == "logfile_path" then return log_path end
          return nil
        end,
      },
    }, { "reposcope.utils.stats", "reposcope.utils.metrics" }, function()
      local average, frequent = require("reposcope.utils.stats").calculate_extended_stats()
      H.eq(average, 0, "with no log file the average is zero")
      H.eq(frequent, "N/A", "and there is no most-frequent query")
    end)
    H.eq(#notes, 0, "a log that was never written is no error: " .. table.concat(notes, "\n"))

    vim.fn.writefile({ "{not json" }, log_path)
    with_stats(function(stats)
      local average, frequent = stats.calculate_extended_stats()
      H.eq(average, 0, "a corrupt log yields zero rather than raising")
      H.eq(frequent, "N/A", "and no query")
    end)

    -- Only failures logged: the divide-by-zero guard.
    vim.fn.writefile({ vim.json.encode({ ["c:api_failed"] = { type = "api_failed", query = "beta" } }) }, log_path)
    with_stats(function(stats)
      local average, frequent = stats.calculate_extended_stats()
      H.eq(average, 0, "with no successful request there is no average to divide")
      H.eq(frequent, "beta", "but a failed request's query still counts towards frequency")
    end)

    -- Entries that are no objects (a hand-edited log) are skipped by both readers, not indexed.
    local good = '{"type":"api_success","duration_ms":8,"query":"alpha"}'
    for _, text in ipairs({ '{"a":1,"b":true,"c":"x","d":' .. good .. "}", "[1,false," .. good .. "]" }) do
      vim.fn.writefile({ text }, log_path)
      with_stats(function(stats)
        local totals = require("reposcope.utils.metrics").get_total_requests()
        H.eq(totals.successful, 1, "the good entry is counted in " .. text)
        H.eq(totals.failed, 0, "nothing else is")
        local average, frequent = stats.calculate_extended_stats()
        H.eq(average, 8, "and averaged")
        H.eq(frequent, "alpha", "with its query")
      end)
    end

    -- a log that is one plain value has no entries to walk
    for _, text in ipairs({ "5", "true", '"text"' }) do
      vim.fn.writefile({ text }, log_path)
      with_stats(function(stats)
        H.eq(require("reposcope.utils.metrics").get_total_requests().successful, 0, "nothing is counted in " .. text)
        local average, frequent = stats.calculate_extended_stats()
        H.eq(average, 0, "nor averaged")
        H.eq(frequent, "N/A", "nor named")
      end)
    end
  end)

  cleanup()
  if not ok then error(err, 0) end
end
