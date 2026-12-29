-- TESTS/config_spec.lua — reposcope.config: what `setup()` does to the option
-- table.

return function(H)
  local config = require("reposcope.config")
  local DEFAULTS = require("reposcope.config.DEFAULTS")

  -- Exercise every boolean and number option that actually exists, so this
  -- spec does not have to be edited every time the option surface grows. Both
  -- kinds can be changed to a value of the same type, which setup() accepts
  -- for any of them (a string would be rejected by the options that are
  -- validated). One picked key was not enough: which one `pairs` returned
  -- first differs between hosts, and a `true` default that setup() validates
  -- only failed on Windows once. Skips the three token fields: like
  -- `clone.std_dir`, config/init.lua re-resolves them from the environment
  -- right after requiring DEFAULTS (LUA-06), so config.options[key] can
  -- legitimately differ from DEFAULTS[key] for those -- and on a machine with
  -- GITHUB_TOKEN set, it does.
  local names = {}
  for k, v in pairs(DEFAULTS) do
    if type(v) == "boolean" or type(v) == "number" then names[#names + 1] = k end
  end
  table.sort(names)
  H.ok(#names > 0, "DEFAULTS has at least one boolean or number option to test against")

  for _, k in ipairs(names) do
    local original = DEFAULTS[k]

    -- Defaults ----------------------------------------------------------------
    config.setup({})
    H.eq(config.options[k], original, k .. ": the option table starts at the defaults")

    -- A user value wins -------------------------------------------------------
    -- Not an `and/or` chain: `not original` is false for a `true` default,
    -- which would fall through to the next branch.
    local changed
    if type(original) == "boolean" then
      changed = not original
    else
      changed = original + 1
    end
    config.setup({ [k] = changed })
    H.eq(config.options[k], changed, k .. ": a user value wins")
    H.eq(DEFAULTS[k], original, k .. ": and DEFAULTS itself is not mutated")

    -- setup() rebuilds from defaults -------------------------------------------
    -- The merge target is a fresh table on every call:
    --
    --   M.options = vim.tbl_deep_extend("force", {}, defaults, opts)
    --
    -- so a later call cannot inherit anything an earlier one set -- `setup({})`
    -- is the documented way to get back to the defaults, and it actually does.
    config.setup({})
    H.eq(config.options[k], original, k .. ": setup({}) resets to the defaults")

    config.setup({ [k] = changed })
    H.eq(config.options[k], changed, k .. ": a later setup() call still applies its own value")

    config.setup({ [k] = original })
    H.eq(config.options[k], original, k .. ": restoring takes an explicit value")
  end
  local key, original = names[1], DEFAULTS[names[1]]

  -- Invalid input -------------------------------------------------------------
  -- A non-table is reported and ignored rather than raising: setup() runs from
  -- a user's config, where a crash costs them the rest of their startup.
  local ok = pcall(config.setup, "not a table")
  H.ok(ok, "a non-table argument does not raise")
  H.eq(config.options[key], original, "and changes nothing")

  -- A wrong type is reported and falls back to the default.
  config.setup({ results_limit = "many" })
  H.eq(config.options.results_limit, DEFAULTS.results_limit, "a wrong-typed option falls back to its default")
  config.setup({})

  -- So does a number that cannot be a number of results; setup() names it.
  do
    local debug = require("reposcope.utils.debug")
    local real_notify, said = debug.notify, {}
    debug.notify = function(msg) said[#said + 1] = msg end
    local ok_limit, err_limit = pcall(function()
      for _, bad in ipairs({ 0, -1, 2.5, math.huge }) do
        said = {}
        config.setup({ results_limit = bad })
        H.eq(config.options.results_limit, DEFAULTS.results_limit, "results_limit = " .. bad .. " becomes the default")
        H.contains(said[1], "results_limit (expected a whole number from 1", "and is reported")
      end
      said = {}
      config.setup({ results_limit = 500 })
      H.eq(config.options.results_limit, 500, "more than a provider answers is no error, each provider caps it")
      H.eq(#said, 0, "and is not reported")
    end)
    debug.notify = real_notify
    config.setup({})
    if not ok_limit then error(err_limit, 0) end
  end

  -- A layout the UI does not build is reported at setup() and the default applies.
  do
    local debug = require("reposcope.utils.debug")
    local real_notify, said = debug.notify, {}
    debug.notify = function(msg) said[#said + 1] = msg end
    local ok_layout, err_layout = pcall(function()
      config.setup({ layout = "float" })
      H.eq(config.options.layout, "default", "an unknown layout falls back to the default")
      H.ok(
        said[1] and said[1]:find('layout (only "default" is implemented, got "float")', 1, true),
        "and setup() names it: " .. tostring(said[1])
      )
      said = {}
      config.setup({ layout = "default" })
      H.eq(#said, 0, "the default layout is not reported")
    end)
    debug.notify = real_notify
    config.setup({})
    if not ok_layout then error(err_layout, 0) end
  end

  -- readme_viewer.border and stats.border take what nvim_open_win takes; anything else is reported and dropped.
  do
    local debug = require("reposcope.utils.debug")
    local real_notify, said = debug.notify, {}
    debug.notify = function(msg) said[#said + 1] = msg end
    local ok_border, err_border = pcall(function()
      for _, name in ipairs({ "readme_viewer", "stats" }) do
        config.setup({})
        H.eq(config.get_option(name).border, nil, name .. ".border has no default: 'winborder' decides")
        local pieces = { { "+", "Special" }, "-", "+", "|" }
        for _, border in ipairs({ "none", "", "double", "shadow", { "x" }, { "" }, { "a", "" }, pieces }) do
          said = {}
          config.setup({ [name] = { border = border } })
          H.eq(#said, 0, name .. ".border takes " .. vim.inspect(border))
          H.ok(vim.deep_equal(config.get_option(name).border, border), "and keeps it")
        end
        local wrong = {
          "nope",
          1,
          false,
          {},
          { "a", "b", "c" },
          { 1 },
          { { 1 } },
          { a = "x" },
          { "ab" },
          { "a", "漢" },
          { { "x", "H", "y" } },
          { {} },
          { { "x", true } },
          { "", "a" },
        }
        for _, border in ipairs(wrong) do
          said = {}
          config.setup({ [name] = { border = border } })
          H.contains(said[1], name .. ".border (expected a border", vim.inspect(border) .. " is reported")
          H.eq(config.get_option(name).border, nil, "and it counts as unset")
        end
        said = {}
        config.setup({ [name] = { bordr = "double" } })
        H.contains(said[1], name .. ".bordr", "a typo in the group is reported")
        said = {}
        config.setup({ [name] = "double" })
        H.contains(said[1], name .. " (expected table, got string)", "a non-table is reported")
        H.eq(config.get_option(name).border, nil, "and the group is still a table, without a border")
      end
    end)
    debug.notify = real_notify
    config.setup({})
    if not ok_border then error(err_border, 0) end
  end

  -- keymap_opts takes silent, noremap and nowait: nowait reaches the two global mappings, anything else is
  -- dropped and setup() names it together with the three it does take.
  do
    local debug = require("reposcope.utils.debug")
    local real_notify, said = debug.notify, {}
    debug.notify = function(msg) said[#said + 1] = msg end
    local ok_opts, err_opts = pcall(function()
      local function mapped()
        require("reposcope.bindings.keymaps").set_user_keymaps(
          config.get_option("keymaps"),
          config.get_option("keymap_opts")
        )
        return vim.fn.maparg("<leader>rs", "n", false, true)
      end

      config.setup({ keymap_opts = { nowait = true } })
      H.eq(#said, 0, "nowait is not reported")
      H.eq(mapped().nowait, 1, "nowait = true reaches the mapping")
      config.setup({})
      H.eq(mapped().nowait, 0, "and is off by default")

      config.setup({ keymap_opts = { buffer = true, expr = true, callback = function() end, silent = false } })
      for _, name in ipairs({ "buffer", "expr", "callback" }) do
        H.eq(config.options.keymap_opts[name], nil, "keymap_opts." .. name .. " is dropped")
        H.contains(said[1], "keymap_opts." .. name, "and named")
      end
      H.contains(said[1], "keymap_opts takes only silent, noremap and nowait", "with what it does take")
      H.eq(config.options.keymap_opts.silent, false, "the allowed neighbour still applies")

      -- a wrong type is reported and the default applies: vim.keymap.set would raise on it
      for _, wrong in ipairs({ true, "silent" }) do
        said = {}
        config.setup({ keymap_opts = wrong })
        H.contains(said[1], "keymap_opts (expected table, got " .. type(wrong) .. ")", "a non-table is reported")
        H.eq(mapped().silent, 1, "and the mapping gets the defaults")
      end
      said = {}
      config.setup({ keymap_opts = { nowait = "yes", silent = false } })
      H.contains(said[1], "keymap_opts.nowait (expected boolean, got string)", "a non-boolean entry is reported")
      H.eq(mapped().nowait, 0, "its default applies")
      H.eq(mapped().silent, 0, "and its neighbour is kept")

      said = {}
      config.setup({ no_such_option = true })
      H.excludes(said[1], "keymap_opts takes", "the hint is only for keymap_opts")
    end)
    debug.notify = real_notify
    pcall(vim.keymap.del, "n", "<leader>rs")
    pcall(vim.keymap.del, "n", "<leader>rc")
    config.setup({})
    if not ok_opts then error(err_opts, 0) end
  end

  -- The options share no table with the defaults ------------------------------
  -- A write into a section the user never overrode must not reach the defaults
  -- the next setup() starts from.
  local baseline = vim.deepcopy(config.options.prompt_keymaps)
  config.setup({})
  config.options.prompt_keymaps.confirm = "<C-y>"
  config.options.prompt_keymaps.focus_next[1] = "<C-y>"
  config.options.clone.type = "wget"
  config.setup({})
  H.eq(config.options.prompt_keymaps.confirm, baseline.confirm, "a scalar written into a section is gone after setup()")
  H.eq(
    config.options.prompt_keymaps.focus_next[1],
    baseline.focus_next[1],
    "a list element written into a section is gone"
  )
  H.eq(config.options.clone.type, DEFAULTS.clone.type, "a nested option written is gone")
  H.eq(DEFAULTS.prompt_keymaps.confirm, baseline.confirm, "and the DEFAULTS module was never touched")

  local given = { prompt_keymaps = { focus_next = { "<C-j>" } } }
  config.setup(given)
  config.options.prompt_keymaps.focus_next[1] = "<C-k>"
  H.eq(given.prompt_keymaps.focus_next[1], "<C-j>", "the caller's opts are not shared with the options")
  config.setup({})
end
