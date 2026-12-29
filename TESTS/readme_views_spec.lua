-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- TESTS/readme_views_spec.lua — the two README actions bound to the prompt:
-- `<C-b>` (editor: a plain, editable buffer) and `<C-v>` (viewer: a read-only
-- fullscreen float).
--
-- Both share one decision that is easy to get wrong and invisible when it is:
-- a README that is actually HTML is opened in the browser instead of being
-- dumped as markup into a markdown buffer. The caches and the URL opener are
-- stubbed; the buffers and the window are real.

return function(H)
  local ui_state = require("reposcope.state.ui.ui_state")

  ---@param env table
  ---@param module string
  ---@param fn fun(action: table, env: table): nil
  local function with_action(env, module, fn)
    env.opened_urls = {}
    env.notes = {}
    env.autocmds = {}

    H.with_stubs({
      ["reposcope.cache.repository_cache"] = {
        get_selected = function() return env.selected end,
      },
      ["reposcope.cache.readme_cache"] = {
        get = function() return env.content end,
        get_ram = function() return env.ram end,
        get_file = function() return env.file end,
      },
      ["reposcope.utils.os"] = {
        open_url = function(url) env.opened_urls[#env.opened_urls + 1] = url end,
        is_windows = function() return false end,
      },
      ["reposcope.ui.prompt.prompt_autocmds"] = {
        setup_autocmds = function() env.autocmds[#env.autocmds + 1] = "setup" end,
        cleanup_autocmds = function() env.autocmds[#env.autocmds + 1] = "cleanup" end,
      },
      ["reposcope.utils.debug"] = {
        notify = function(msg) env.notes[#env.notes + 1] = msg end,
        is_dev_mode = function() return false end,
        debugf = function() end,
        options = { dev_mode = false },
      },
    }, { module }, function() fn(require(module), env) end)
  end

  local REPO = { name = "telescope.nvim", owner = { login = "nvim-telescope" } }

  ---Every buffer whose name contains `needle`.
  local function buffers_named(needle)
    local found = {}
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_name(buf):find(needle, 1, true) then
        found[#found + 1] = buf
      end
    end
    return found
  end

  ---------------------------------------------------------------------------
  -- readme_editor
  ---------------------------------------------------------------------------
  with_action({}, "reposcope.ui.actions.readme_editor", function(editor, env)
    editor.open_editor()
    H.contains(env.notes[1], "No repository selected", "with nothing selected the editor says so")

    env.selected = { owner = { login = "o" } }
    editor.open_editor()
    H.contains(env.notes[2], "No repository selected", "and a selection without a name is the same non-event")
  end)

  with_action({ selected = REPO, ram = "# From RAM\n\nbody" }, "reposcope.ui.actions.readme_editor", function(editor)
    local before = #buffers_named("reposcope://README.md")
    editor.open_editor()

    local buffers = buffers_named("reposcope://README.md (telescope.nvim)")
    H.eq(#buffers, before + 1, "a buffer is created for the README")
    local buf = buffers[#buffers]
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    H.eq(lines[1], "# From RAM", "with the cached content, split into lines")
    H.eq(lines[3], "body", "all of it")
    H.eq(vim.bo[buf].filetype, "markdown", "rendered as markdown")
    -- Editable on purpose: this is the half of the pair that exists so the
    -- README can be edited or scripted against, unlike the viewer.
    H.ok(vim.bo[buf].modifiable, "and editable -- that is what distinguishes it from the viewer")
    H.falsy(vim.bo[buf].readonly, "not read-only")

    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  -- Pressed twice, and for two repositories of the same name.
  with_action({ selected = REPO, ram = "# One" }, "reposcope.ui.actions.readme_editor", function(editor, env)
    local all = #vim.api.nvim_list_bufs()
    editor.open_editor()
    local again, why = pcall(editor.open_editor)
    H.ok(again, "a second press is no error: " .. tostring(why))
    H.eq(#vim.api.nvim_list_bufs(), all + 1, "and leaves no second buffer of the same text")

    local first = buffers_named("reposcope://README.md (telescope.nvim)")[1]
    vim.api.nvim_buf_set_lines(first, 0, -1, false, { "# Edited" })
    env.selected = { name = REPO.name, owner = { login = "a-fork" } }
    editor.open_editor()
    H.eq(vim.api.nvim_buf_get_lines(first, 0, -1, false)[1], "# Edited", "an edited README is not written over")
    local buffers = buffers_named("reposcope://README.md (telescope.nvim)")
    H.eq(#buffers, 2, "the other one gets a buffer of its own")
    H.eq(vim.api.nvim_buf_get_lines(buffers[2], 0, -1, false)[1], "# One", "with its text")
    for _, buf in ipairs(buffers) do
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end)

  -- RAM first, disk second, and a placeholder rather than an empty buffer.
  with_action({ selected = REPO, file = "# From disk" }, "reposcope.ui.actions.readme_editor", function(editor, env)
    editor.open_editor()
    local buffers = buffers_named("reposcope://README.md (telescope.nvim)")
    H.eq(
      vim.api.nvim_buf_get_lines(buffers[#buffers], 0, -1, false)[1],
      "# From disk",
      "a RAM miss falls through to the file cache"
    )
    H.contains(table.concat(env.notes, "\n"), "README not cached for", "and says it had to")
    vim.api.nvim_buf_delete(buffers[#buffers], { force = true })
  end)

  with_action({ selected = REPO }, "reposcope.ui.actions.readme_editor", function(editor, env)
    editor.open_editor()
    local buffers = buffers_named("reposcope://README.md (telescope.nvim)")
    H.eq(
      vim.api.nvim_buf_get_lines(buffers[#buffers], 0, -1, false)[1],
      "README not cached yet.",
      "with nothing cached at all, a sentence is shown rather than an empty buffer"
    )
    H.contains(table.concat(env.notes, "\n"), "not filecached", "and both misses are reported")
    vim.api.nvim_buf_delete(buffers[#buffers], { force = true })
  end)

  -- A README that is really HTML: rendering it as markdown would show markup.
  for _, markup in ipairs({ "<html>x</html>", "<head>x", "<body>x", "<div>x</div>" }) do
    with_action({ selected = REPO, ram = markup }, "reposcope.ui.actions.readme_editor", function(editor, env)
      local before = #buffers_named("reposcope://README.md")
      editor.open_editor()
      H.eq(#env.opened_urls, 1, "HTML content goes to the browser instead: " .. markup)
      H.eq(env.opened_urls[1], "https://github.com/nvim-telescope/telescope.nvim", "at the repository's page")
      H.eq(#buffers_named("reposcope://README.md"), before, "and no buffer is created")
    end)
  end

  -- The page is the one the provider reported: github.com only for GitHub.
  for module, open in pairs({
    ["reposcope.ui.actions.readme_editor"] = "open_editor",
    ["reposcope.ui.actions.readme_viewer"] = "open_viewer",
  }) do
    local gitlab = {
      name = "tool",
      owner = { login = "group/sub" },
      html_url = "https://gitlab.com/group/sub/tool.git",
    }
    with_action({ selected = gitlab, ram = "<div>x</div>", content = "<div>x</div>" }, module, function(action, env)
      action[open]()
      H.eq(env.opened_urls[1], "https://gitlab.com/group/sub/tool", module .. ": opens the page on its own host")
    end)
  end

  ---------------------------------------------------------------------------
  -- readme_viewer
  ---------------------------------------------------------------------------
  with_action({}, "reposcope.ui.actions.readme_viewer", function(viewer, env)
    viewer.open_viewer()
    H.contains(env.notes[1], "No repository selected", "with nothing selected the viewer says so")
  end)

  with_action({ selected = REPO }, "reposcope.ui.actions.readme_viewer", function(viewer, env)
    viewer.open_viewer()
    H.eq(ui_state.buffers.readme_viewer, nil, "an uncached README opens nothing at all")
    H.eq(#env.opened_urls, 0, "and does not fall back to the browser either")
  end)

  with_action(
    { selected = REPO, content = "<html><body>x</body></html>" },
    "reposcope.ui.actions.readme_viewer",
    function(viewer, env)
      viewer.open_viewer()
      H.eq(#env.opened_urls, 1, "an HTML README opens in the browser")
      H.eq(env.opened_urls[1], "https://github.com/nvim-telescope/telescope.nvim", "at the repository's page")
      H.eq(ui_state.buffers.readme_viewer, nil, "without creating a viewer buffer")
      H.contains(table.concat(env.notes, "\n"), "Opened in browser", "and the user is told where it went")
    end
  )

  -- The border: readme_viewer.border, also against 'winborder'; unset, it is single.
  with_action({ selected = REPO, content = "# Telescope" }, "reposcope.ui.actions.readme_viewer", function(viewer)
    local options = require("reposcope.config").options
    local saved = options.readme_viewer
    ui_state.set_closed(false)
    local function border_with(opts)
      if opts then options.readme_viewer = opts end
      viewer.open_viewer()
      local border = vim.api.nvim_win_get_config(ui_state.windows.readme_viewer).border
      viewer.close_viewer()
      return border
    end
    local ok, err = pcall(function()
      H.eq(border_with()[1], "┌", "the viewer has the single border by default")
      H.eq(border_with({ border = "double" })[1], "╔", "readme_viewer.border picks another")
      H.eq(border_with({ border = { "x" } })[1], "x", "or its own characters")
      local none = border_with({ border = "none" })
      H.ok(none == nil or none == "none", "or none")
      if vim.fn.exists("&winborder") == 1 then
        local winborder = vim.o.winborder
        vim.o.winborder = "double"
        local rounded, empty = border_with({ border = "rounded" }), border_with({ border = "" })
        vim.o.winborder = winborder
        H.eq(rounded[1], "╭", "readme_viewer.border wins over 'winborder'")
        H.ok(empty == nil or empty == "none", "an empty one too")
      end
    end)
    options.readme_viewer = saved
    if not ok then error(err, 0) end
  end)

  with_action(
    { selected = REPO, content = "# Telescope\n\nFind files" },
    "reposcope.ui.actions.readme_viewer",
    function(viewer, env)
      local saved_buf, saved_win = ui_state.buffers.readme_viewer, ui_state.windows.readme_viewer
      ui_state.buffers.readme_viewer, ui_state.windows.readme_viewer = nil, nil
      ui_state.set_closed(false)
      local windows_before = #vim.api.nvim_list_wins()

      local ok, err = pcall(function()
        viewer.open_viewer()

        local buf = ui_state.buffers.readme_viewer
        H.ok(buf and vim.api.nvim_buf_is_valid(buf), "a viewer buffer is created")
        H.eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1], "# Telescope", "holding the cached README")
        H.eq(vim.bo[buf].filetype, "markdown", "as markdown")
        -- Read-only, unlike the editor: this one is for looking at.
        H.falsy(vim.bo[buf].modifiable, "and not modifiable")
        H.ok(vim.bo[buf].readonly, "explicitly read-only")
        H.eq(vim.bo[buf].buftype, "nofile", "and not backed by a file")

        local win = ui_state.windows.readme_viewer
        H.ok(win and vim.api.nvim_win_is_valid(win), "a window is opened for it")
        H.eq(#vim.api.nvim_list_wins(), windows_before + 1, "exactly one")
        H.eq(vim.api.nvim_get_current_win(), win, "and focused")
        H.ok(vim.wo[win].wrap, "with wrapping on, since README lines are prose")

        -- The prompt's own autocmds have to stand down while the viewer owns
        -- the screen, or the cursor lock fights the reader.
        H.has(env.autocmds, "cleanup", "the prompt autocmds are torn down while the viewer is up")

        local has_q = false
        for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do
          if m.lhs == "q" then has_q = true end
        end
        H.ok(has_q, "`q` is bound to close the viewer")

        -- Pressed again while it is open (the mouse leads back to the prompt).
        local reopen_ok, reopen_err = pcall(viewer.open_viewer)
        H.ok(reopen_ok, "opening it again is no error: " .. tostring(reopen_err))
        H.eq(#vim.api.nvim_list_wins(), windows_before + 1, "there is still one viewer")
        H.eq(vim.api.nvim_get_current_buf(), ui_state.buffers.readme_viewer, "and it is the focused one")
        H.eq(env.autocmds[#env.autocmds], "cleanup", "the prompt autocmds stay away while it is up")

        viewer.close_viewer()
        H.eq(ui_state.buffers.readme_viewer, nil, "closing forgets the buffer")

        if vim.fn.exists("&winborder") == 1 then
          local winborder, seen = vim.o.winborder, {}
          for _, option in ipairs({ "", "double" }) do
            vim.o.winborder = option
            viewer.open_viewer()
            seen[#seen + 1] = vim.api.nvim_win_get_config(ui_state.windows.readme_viewer).border[1]
            viewer.close_viewer()
          end
          vim.o.winborder = winborder
          H.eq(table.concat(seen, " "), "┌ ╔", "the border is ours until 'winborder' is set")
        end
        H.eq(env.autocmds[#env.autocmds], "setup", "and the prompt autocmds are put back")

        -- `:close` instead of `q`: the prompt would stop tracking what is typed.
        viewer.open_viewer()
        vim.cmd("close")
        H.eq(env.autocmds[#env.autocmds], "setup", "they are put back after a plain :close too")
        H.eq(#vim.api.nvim_list_wins(), windows_before, "with no window left")

        -- nvim-treesitter's main branch has no :TSBufEnable.
        package.loaded["nvim-treesitter"] = {}
        local ts_ok, ts_err = pcall(viewer.open_viewer)
        package.loaded["nvim-treesitter"] = nil
        H.ok(ts_ok, "a treesitter without its old command does not stop the viewer: " .. tostring(ts_err))
        viewer.close_viewer()
      end)

      -- `bufhidden = "wipe"` means closing the window already took the buffer.
      if ui_state.windows.readme_viewer and vim.api.nvim_win_is_valid(ui_state.windows.readme_viewer) then
        vim.api.nvim_win_close(ui_state.windows.readme_viewer, true)
      end
      ui_state.buffers.readme_viewer, ui_state.windows.readme_viewer = saved_buf, saved_win
      if not ok then error(err, 0) end
    end
  )

  with_action({ selected = REPO }, "reposcope.ui.actions.readme_viewer", function(viewer, env)
    -- An invalid buffer handle must be refused rather than raising out of
    -- nvim_buf_set_keymap.
    viewer.set_viewer_keymap(nil)
    viewer.set_viewer_keymap(999999)
    H.contains(
      table.concat(env.notes, "\n"),
      "buffer is invalid",
      "setting the keymap on a dead buffer is reported, not raised"
    )

    -- Closing when nothing is open is a no-op, which matters because `q` and
    -- `:Reposcope close` can both reach it.
    local ok = pcall(viewer.close_viewer)
    H.ok(ok, "closing a viewer that is not open is harmless")
  end)

  -- A README with Windows line ends.
  for _, action in ipairs({ "readme_viewer", "readme_editor" }) do
    with_action(
      { selected = REPO, content = "# A\r\n\r\nb\r\n", ram = "# A\r\n\r\nb\r\n" },
      "reposcope.ui.actions." .. action,
      function(module)
        (module.open_viewer or module.open_editor)()
        local buf = buffers_named("reposcope://README.md")[1]
        H.eq(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "|"), "# A||b|", action .. " shows no ^M")
        vim.api.nvim_buf_delete(buf, { force = true })
      end
    )
  end

  local shown = vim.api.nvim_create_buf(false, true)
  local saved_preview = ui_state.buffers.preview
  ui_state.buffers.preview = shown
  ui_state.set_closed(false)
  H.with_stubs(
    { ["reposcope.cache.readme_cache"] = { get = function() return "# A\r\nb" end } },
    { "reposcope.ui.preview.preview_manager" },
    function() require("reposcope.ui.preview.preview_manager").update_preview("o", "r") end
  )
  H.eq(table.concat(vim.api.nvim_buf_get_lines(shown, 0, -1, false), "|"), "# A|b", "nor does the preview")
  ui_state.buffers.preview = saved_preview
  vim.api.nvim_buf_delete(shown, { force = true })
end
