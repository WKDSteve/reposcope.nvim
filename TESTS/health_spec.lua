-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- TESTS/health_spec.lua — `:checkhealth reposcope`.
--
-- `vim.health` is replaced with a recorder before `health.lua` is required
-- (it binds the module at load time), and the things it reports on --
-- installed binaries, the configured tool, the token, images.nvim -- are
-- scripted. Nothing here depends on what happens to be installed on the
-- machine running the suite, which is the point: a health check whose
-- own test only passes on the author's laptop reports nothing.

return function(H)
  ---`opts.missing` names modules `health.lua`'s `_try_require` seam answers as absent (the real loader
  ---stays untouched, see the seam's comment); everything else it requires for real.
  ---@param opts table  { available: table<string,boolean>, request_tool: string, token: boolean, images: table|false, missing: table<string,boolean>? }
  ---@param fn fun(report: table[]): nil
  local function with_health(opts, fn)
    local report = {}
    local function record(kind)
      return function(msg, advice) report[#report + 1] = { kind = kind, msg = msg, advice = advice } end
    end

    local original_health = vim.health
    ---@diagnostic disable-next-line: assign-type-mismatch
    vim.health = {
      start = record("start"),
      ok = record("ok"),
      info = record("info"),
      warn = record("warn"),
      error = record("error"),
    }

    local stubs = {
      ["reposcope.utils.checks"] = {
        has_binary = function(name) return opts.available[name] == true end,
        first_available = function() return nil end,
        resolve_request_tool = function() end,
        ensure_request_tool = function() end,
      },
      ["reposcope.config"] = {
        options = {},
        get_option = function(key)
          if key == "request_tool" then return opts.request_tool end
          return nil
        end,
      },
      ["reposcope.utils.env"] = {
        get = function(name) return name == "GITHUB_TOKEN" and opts.token and "gho_x" or nil end,
        has = function() return opts.token == true end,
      },
      -- lib.nvim's command composer is deliberately NOT stubbed: `usrcmds.lua`
      -- registers its routes through it at load time, and `health.lua`'s very
      -- first check is `pcall(require, "reposcope.init")`, which pulls that
      -- file in. A partial double there turns the whole check into "Failed to
      -- load core modules" -- which is exactly the failure this spec would
      -- then be asserting against. Its own `checkhealth` report simply lands
      -- in the recorder alongside reposcope's.
    }

    if opts.images == false then
      package.preload["images.config"] = function() error("not installed", 0) end
    else
      stubs["images.config"] = { get = function() return opts.images end }
    end

    local ok, err = pcall(function()
      H.with_stubs(stubs, { "reposcope.health" }, function()
        local mod = require("reposcope.health")
        if opts.missing then
          local real = mod._try_require
          mod._try_require = function(name)
            if opts.missing[name] then return false, "module '" .. name .. "' not found" end
            return real(name)
          end
          local installed = mod._installed
          mod._installed = function(name, repo) return not opts.missing[name] and installed(name, repo) end
        end
        mod.check()
        fn(report)
      end)
    end)

    package.preload["images.config"] = nil
    vim.health = original_health
    if not ok then error(err, 0) end
  end

  ---@param report table[]
  ---@param kind string
  ---@param needle string
  ---@return table|nil
  local function entry(report, kind, needle)
    for _, e in ipairs(report) do
      if e.kind == kind and type(e.msg) == "string" and e.msg:find(needle, 1, true) then return e end
    end
    return nil
  end

  ---------------------------------------------------------------------------
  -- Everything in place
  ---------------------------------------------------------------------------
  with_health({
    available = { gh = true, curl = true, wget = true },
    request_tool = "gh",
    token = true,
    images = { display = { remote = { enabled = true, max_bytes = 1024 * 1024 } } },
  }, function(report)
    H.eq(report[1].kind, "start", "the check opens a section")
    H.ok(entry(report, "ok", "lib.nvim found"), "lib.nvim is reported as present")
    H.ok(entry(report, "ok", "ui.nvim found"), "and ui.nvim too")
    H.ok(entry(report, "ok", "Core Reposcope modules loaded"), "the modules load")
    H.ok(entry(report, "ok", "gh is installed"), "each installed tool is reported")
    H.ok(entry(report, "ok", "curl is installed"), "for all of them")
    H.ok(entry(report, "ok", "wget is installed"), "including wget")
    H.ok(entry(report, "ok", "Configured request tool: gh"), "the configured tool is named")
    H.ok(entry(report, "ok", "GITHUB_TOKEN environment variable set"), "the token is acknowledged")
    H.ok(entry(report, "ok", "images.nvim remote images enabled"), "images.nvim is reported as usable")
    H.contains(
      entry(report, "ok", "images.nvim remote images enabled").msg,
      "1.0 MB",
      "with its effective download cap"
    )
    H.falsy(entry(report, "error", ""), "and nothing is an error")
  end)

  ---------------------------------------------------------------------------
  -- The required plugins (README, docs/requirements.md): a missing one is
  -- named as the thing to install, before the core-module check could call
  -- the installed plugin broken, and the check reports instead of throwing.
  ---------------------------------------------------------------------------
  with_health({
    available = { curl = true },
    request_tool = "curl",
    token = true,
    images = false,
    missing = { ["lib.nvim"] = true },
  }, function(report)
    local err = entry(report, "error", "lib.nvim is not installed")
    H.ok(err, "a missing lib.nvim is an error")
    H.contains(table.concat(err.advice, " "), "WKDSteve/lib.nvim", "naming where to get it")
    H.falsy(entry(report, "error", "Failed to load core modules"), "not a call to reinstall reposcope.nvim")
    H.falsy(entry(report, "error", "ui.nvim"), "ui.kit needs lib.nvim, so ui.nvim is not judged without it")
    H.falsy(entry(report, "ok", "Core Reposcope modules loaded"), "the check stops there")
  end)

  with_health({
    available = { curl = true },
    request_tool = "curl",
    token = true,
    images = false,
    missing = { ["ui.kit"] = true },
  }, function(report)
    H.ok(entry(report, "ok", "lib.nvim found"), "lib.nvim is there")
    local err = entry(report, "error", "ui.nvim is not installed")
    H.ok(err, "a missing ui.nvim is an error")
    H.contains(table.concat(err.advice, " "), "WKDSteve/ui.nvim", "naming where to get it")
    H.falsy(entry(report, "error", "Failed to load core modules"), "not a call to reinstall reposcope.nvim")
    H.falsy(entry(report, "ok", "Core Reposcope modules loaded"), "the check stops there")
  end)

  -- A lib.nvim without the usercmd composer (an old one) ends the report with that finding.
  with_health({
    available = { curl = true },
    request_tool = "curl",
    token = true,
    images = false,
    missing = { ["lib.nvim.bindings.usercmd.composer"] = true },
  }, function(report)
    H.ok(entry(report, "ok", "Core Reposcope modules loaded"), "the rest of the check runs")
    local err = entry(report, "error", "no usercmd composer")
    H.ok(err, "the missing composer is an error, not a traceback")
    H.contains(table.concat(err.advice, " "), "Update lib.nvim", "with the remedy")
  end)

  ---------------------------------------------------------------------------
  -- hover.nvim: without it `reposcope.hover` registers nothing, silently
  ---------------------------------------------------------------------------
  with_health(
    {
      available = { curl = true },
      request_tool = "curl",
      token = true,
      images = false,
      missing = { ["hover.registry"] = true },
    },
    function(report) H.ok(entry(report, "info", "hover.nvim not installed"), "a missing hover.nvim is information") end
  )

  -- Listed by lazy.nvim and not loaded yet: installed, and the report leaves it unloaded.
  local lazy, preload, hover_loads = package.loaded["lazy.core.config"], package.preload["hover.registry"], 0
  package.loaded["lazy.core.config"] = { plugins = { ["hover.nvim"] = { dir = vim.uv.cwd() } } }
  package.preload["hover.registry"] = function()
    hover_loads = hover_loads + 1
    return {}
  end
  local ran, failure = pcall(
    with_health,
    { available = { curl = true }, request_tool = "curl", token = true, images = false },
    function(report)
      H.ok(entry(report, "ok", "hover.nvim found"), "an unloaded hover.nvim is not missing")
      H.eq(hover_loads, 0, "and the report does not load it")
    end
  )
  package.loaded["lazy.core.config"], package.preload["hover.registry"] = lazy, preload
  package.loaded["hover.registry"] = nil
  if not ran then error(failure, 0) end

  ---------------------------------------------------------------------------
  -- One tool missing is not a problem; all three missing is
  ---------------------------------------------------------------------------
  with_health({ available = { curl = true }, request_tool = "curl", token = true, images = false }, function(report)
    -- Only one of the three is needed, so a missing one is informational.
    H.ok(entry(report, "info", "gh is not installed"), "a missing tool is reported as information")
    H.ok(entry(report, "info", "wget is not installed"), "for each of them")
    H.falsy(entry(report, "error", "No usable request tool"), "while another tool is present, this is not an error")
  end)

  with_health({ available = {}, request_tool = "curl", token = true, images = false }, function(report)
    local err = entry(report, "error", "No usable request tool")
    H.ok(err, "with none of the three installed, the plugin cannot work and says so")
    H.ok(err.advice, "with advice attached")
    H.contains(table.concat(err.advice, " "), "Install one of", "naming the remedy")
  end)

  ---------------------------------------------------------------------------
  -- A misconfigured request tool
  ---------------------------------------------------------------------------
  with_health({ available = { curl = true }, request_tool = "httpie", token = true, images = false }, function(report)
    local warn = entry(report, "warn", "Request tool not properly configured")
    H.ok(warn, "a tool outside the supported three is a warning")
    H.contains(warn.msg, "httpie", "naming what was configured")
    H.contains(table.concat(warn.advice, " "), "'gh', 'curl' or 'wget'", "and what is supported")
  end)

  ---------------------------------------------------------------------------
  -- The token is optional, but its absence is worth saying
  ---------------------------------------------------------------------------
  with_health({ available = { curl = true }, request_tool = "curl", token = false, images = false }, function(report)
    local warn = entry(report, "warn", "GITHUB_TOKEN not set")
    H.ok(warn, "a missing token is a warning, not an error -- the plugin still works")
    H.contains(table.concat(warn.advice, " "), "5000", "with the concrete rate-limit difference as the reason")
  end)

  ---------------------------------------------------------------------------
  -- Prompt field configuration (ERR-22): an invalid entry is a warning, and
  -- when every entry is invalid the fallback to defaults is reported too --
  -- not just silently swallowed at a notify level invisible outside dev mode.
  ---------------------------------------------------------------------------
  local prompt_config = require("reposcope.ui.prompt.prompt_config")
  local saved_fields = vim.deepcopy(prompt_config.get_fields())

  prompt_config.set_fields({ "prefix", "keywords", "owner" })
  with_health(
    { available = { curl = true }, request_tool = "curl", token = true, images = false },
    function(report) H.ok(entry(report, "ok", "Prompt fields configured"), "an all-valid configuration reports ok") end
  )

  prompt_config.set_fields({ "not-a-real-field" })
  with_health({ available = { curl = true }, request_tool = "curl", token = true, images = false }, function(report)
    local warn = entry(report, "warn", "Ignored invalid prompt field")
    H.ok(warn, "an invalid field is reported as a warning")
    H.contains(warn.msg, "not-a-real-field", "naming what was rejected")
    H.ok(entry(report, "warn", "using defaults"), "and that it fell back to the defaults")
  end)

  prompt_config.set_fields(saved_fields)

  ---------------------------------------------------------------------------
  -- images.nvim: absent, present-but-off, and present-with-a-large-cap
  ---------------------------------------------------------------------------
  with_health({ available = { curl = true }, request_tool = "curl", token = true, images = false }, function(report)
    local info = entry(report, "info", "images.nvim not installed")
    H.ok(info, "images.nvim being absent is information, not a problem")
    H.contains(info.msg, "nothing else is affected", "and the message says the rest of the plugin is unaffected")
  end)

  with_health({
    available = { curl = true },
    request_tool = "curl",
    token = true,
    images = { display = { remote = { enabled = false } } },
  }, function(report)
    local info = entry(report, "info", "remote images are off")
    H.ok(info, "images.nvim installed but not configured for remote images is reported")
    H.contains(info.msg, "display.remote.enabled", "naming the setting to change")
  end)

  with_health({
    available = { curl = true },
    request_tool = "curl",
    token = true,
    images = { display = { remote = { enabled = true } } },
  }, function(report)
    -- No explicit cap: images.nvim's own 20 MB default is what applies, and
    -- the check reports that rather than inventing one of its own.
    H.contains(
      entry(report, "ok", "remote images enabled").msg,
      "20.0 MB",
      "an unset cap is reported as images.nvim's default"
    )
    H.ok(entry(report, "info", "232 kB on average"), "and a cap that large draws a sizing note")
  end)

  with_health(
    {
      available = { curl = true },
      request_tool = "curl",
      token = true,
      images = { display = { remote = { enabled = true, max_bytes = 1024 * 1024 } } },
    },
    function(report) H.falsy(entry(report, "info", "232 kB on average"), "a cap of 1 MB or less needs no sizing note") end
  )
end
