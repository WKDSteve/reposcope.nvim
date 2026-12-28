-- TESTS/ui_lifecycle_spec.lua — what is left on screen when something happens at the wrong moment: an answer after
-- the UI was closed, a second start, a window that cannot open. Real windows, no request (nothing here searches).
---@diagnostic disable: need-check-nil

return function(H)
  local config = require("reposcope.config")
  local ui_state = require("reposcope.state.ui.ui_state")
  local prompt_config = require("reposcope.ui.prompt.prompt_config")
  local init = require("reposcope")
  local cache = require("reposcope.cache.repository_cache")
  local readme_cache = require("reposcope.cache.readme_cache")
  local provider_controller = require("reposcope.controllers.provider_controller")
  local popup = require("lib.nvim.notify.popup")

  local saved_fields = vim.deepcopy(prompt_config.get_fields())
  local saved_columns, saved_lines = vim.o.columns, vim.o.lines
  local real_deliver = popup.deliver
  local messages = {}
  popup.deliver = function(msg) messages[#messages + 1] = msg end

  local function repos(n)
    local items = {}
    for i = 1, n do
      items[i] = { name = "repo" .. i, owner = { login = "o" }, description = "d", updated_at = "" }
      -- In the RAM cache, so that no README is requested.
      readme_cache.set_ram("o", "repo" .. i, "# README " .. i)
    end
    return { total_count = n, items = items }
  end
  local function windows() return #vim.api.nvim_list_wins() end
  local function settle() vim.wait(260) end

  local home_buf = vim.api.nvim_create_buf(false, true)
  local home_win = vim.api.nvim_get_current_win()

  ---@param fn fun(before: integer)
  local function case(fn)
    config.setup({ prompt_fields = { "prefix", "keywords", "owner" }, readme_precache_count = 0 })
    vim.api.nvim_set_current_win(home_win)
    vim.api.nvim_win_set_buf(home_win, home_buf)
    vim.api.nvim_buf_set_lines(home_buf, 0, -1, false, { "one", "two", "three", "four" })
    cache.clear()
    cache.clear_relevance_result()
    messages = {}
    local before = windows()
    local ok, err = pcall(fn, before)
    pcall(init.close_ui)
    settle()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if win ~= home_win then pcall(vim.api.nvim_win_close, win, true) end
    end
    vim.o.columns, vim.o.lines = saved_columns, saved_lines
    ui_state.reset()
    if not ok then error(err, 0) end
  end

  local ok, err = pcall(function()
    ---------------------------------------------------------------------------
    -- The UI is closed while an answer is on its way
    ---------------------------------------------------------------------------
    case(function(before)
      init.open_ui()
      init.close_ui()
      cache.set(repos(3), true) -- what the fetcher does with the answer
      require("reposcope.controllers.repository_ui_loader").load_ui_after_fetch()
      settle()
      H.eq(windows(), before, "results that arrive after the UI was closed open no list window")
      H.eq(#messages, 0, "and say nothing: " .. table.concat(messages, " | "))

      init.open_ui()
      settle()
      H.eq(vim.api.nvim_buf_line_count(ui_state.buffers.list), 3, "the next start shows them")
      init.close_ui()

      require("reposcope.ui.actions.filter_repos").apply_filter("repo1")
      require("reposcope.ui.actions.sort_prompt").apply_sort("name")
      settle()
      H.eq(windows(), before, "nor does a filter or a sort without the UI")
    end)

    case(function()
      init.open_ui()
      cache.set(repos(3), true)
      require("reposcope.controllers.list_controller").display_repositories()
      vim.wait(50)
      provider_controller.fetch_readme_for_selected()
      init.close_ui()
      settle()
      H.eq(#messages, 0, "closing while a README is due raises no error popup: " .. table.concat(messages, " | "))
    end)

    case(function()
      init.open_ui()
      cache.set({ total_count = 0, items = {} }, true)
      require("reposcope.controllers.repository_ui_loader").load_ui_after_fetch()
      settle()
      H.eq(#messages, 1, "a search without results says so once: " .. table.concat(messages, " | "))
      H.contains(messages[1], "No repositories found", "and nothing about a list that is not there")
    end)

    ---------------------------------------------------------------------------
    -- Starting twice, closing twice
    ---------------------------------------------------------------------------
    case(function(before)
      init.open_ui()
      settle()
      local opened = windows()
      init.open_ui()
      settle()
      H.eq(windows(), opened, "a second start while the UI is open opens nothing twice")
      H.eq(ui_state.get_invocation_win(), home_win, "and still knows where the user came from")
      init.close_ui()
      H.eq(windows(), before, "so that closing leaves no prompt behind")
      H.eq(vim.api.nvim_get_current_win(), home_win, "and returns there")

      -- One window was closed by hand (`:close` fires no QuitPre): the start repairs the UI.
      init.open_ui()
      vim.api.nvim_win_close(ui_state.windows.prompt.keywords, true)
      vim.api.nvim_win_close(ui_state.windows.prompt.owner, true)
      init.open_ui()
      settle()
      H.eq(windows(), opened, "a start with the prompt gone opens the whole UI again")
      init.close_ui()
      H.eq(windows(), before, "and it closes completely")
    end)

    case(function()
      init.open_ui()
      init.close_ui()
      vim.api.nvim_win_set_cursor(home_win, { 4, 1 })
      init.close_ui()
      H.eq(vim.api.nvim_win_get_cursor(home_win)[1], 4, "a second close does not move the cursor back again")
      ui_state.reset()
      local closed, why = pcall(init.close_ui)
      H.ok(closed, "closing what was never opened is no error: " .. tostring(why))
    end)

    case(function(before)
      vim.api.nvim_win_set_cursor(home_win, { 4, 0 })
      init.open_ui()
      vim.api.nvim_buf_set_lines(home_buf, 0, -1, false, { "one" }) -- reloaded from disk, a formatter
      local closed, why = pcall(init.close_ui)
      H.ok(closed, "the text below may have become shorter meanwhile: " .. tostring(why))
      H.eq(windows(), before, "every window is closed all the same")
    end)

    ---------------------------------------------------------------------------
    -- The terminal was resized since the plugin was loaded
    ---------------------------------------------------------------------------
    case(function()
      vim.o.columns, vim.o.lines = 200, 60
      init.open_ui()
      local list = vim.api.nvim_win_get_config(ui_state.windows.list)
      local back = vim.api.nvim_win_get_config(ui_state.windows.backg)
      local preview = vim.api.nvim_win_get_config(ui_state.windows.preview)
      H.eq(back.width, 160, "the UI takes its share of the editor")
      H.eq(list.width, 79, "and the list its half of that")
      H.eq(list.col, back.col + 1, "at its left edge")
      H.eq(list.row + list.height, preview.row + preview.height, "down to where the preview ends")
    end)

    ---------------------------------------------------------------------------
    -- An editor too small for the windows
    ---------------------------------------------------------------------------
    case(function(before)
      vim.o.lines = 6
      local opened, why = pcall(init.open_ui)
      H.falsy(opened, "a list of no height cannot open")
      H.contains(tostring(why), "height", "the reason reaches the caller")
      settle()
      H.eq(windows(), before, "and what was open by then is closed again")
      H.eq(vim.fn.mode(), "n", "without insert mode in the user's text")
    end)

    ---------------------------------------------------------------------------
    -- No list, or a shorter one, under the selection
    ---------------------------------------------------------------------------
    case(function()
      local navigate = require("reposcope.ui.prompt.prompt_list_navigate")
      init.open_ui()
      cache.set({ total_count = 0, items = {} }, true) -- a search without a hit closes the list window
      require("reposcope.controllers.list_controller").display_repositories()
      settle()
      H.eq(ui_state.buffers.list, nil, "there is no list now")
      for _, direction in ipairs({ "up", "down" }) do
        local moved, why = pcall(navigate.navigate_list_in_prompt, direction)
        H.ok(moved, "an arrow key without results does nothing: " .. tostring(why))
      end
      H.ok(pcall(navigate.set_list_to, 1), "nor does going to a row")
    end)

    case(function()
      init.open_ui()
      cache.set(repos(12), true)
      require("reposcope.controllers.list_controller").display_repositories()
      settle()
      require("reposcope.ui.prompt.prompt_list_navigate").set_list_to(10)
      init.close_ui()
      init.open_ui() -- row 10 is kept
      settle()
      H.eq(cache.get_selected().name, "repo10", "the selected row survives close and start")
      messages = {}
      require("reposcope.ui.actions.filter_repos").apply_filter("repo1") -- repo1, repo10, repo11, repo12
      settle()
      H.eq(vim.api.nvim_buf_line_count(ui_state.buffers.list), 4, "the filter leaves four rows")
      local selected = cache.get_selected()
      H.ok(selected, "and one of them is selected, although row 10 is gone")
      H.eq(#messages, 0, "without an error popup: " .. table.concat(messages, " | "))
    end)

    ---------------------------------------------------------------------------
    -- What is typed is what is searched, in whatever mode
    ---------------------------------------------------------------------------
    case(function()
      local get_text = require("reposcope.state.ui.prompt_state").get_field_text
      init.open_ui()
      vim.api.nvim_set_current_win(ui_state.windows.prompt.keywords)
      local buf = ui_state.buffers.prompt.keywords
      for event, text in pairs({ TextChangedI = "typed", TextChanged = "pasted", TextChangedP = "completed" }) do
        vim.api.nvim_buf_set_lines(buf, 1, 2, false, { text })
        vim.api.nvim_exec_autocmds(event, { buffer = buf })
        H.eq(get_text("keywords"), text, "the search follows the field on " .. event)
      end
      vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "" })
      vim.api.nvim_exec_autocmds("TextChangedI", { buffer = buf })
    end)

    -- The file has two names for `require`. A second run of it would say the UI is closed while it is open, and the
    -- next start would open a second set of windows over the first.
    case(function(before)
      for _, names in ipairs({ { "reposcope", "reposcope.init" }, { "reposcope.init", "reposcope" } }) do
        package.loaded["reposcope"], package.loaded["reposcope.init"] = nil, nil
        local one = require(names[1])
        one.open_ui()
        local open = windows()
        local other = require(names[2])
        H.ok(one == other, names[2] .. " is the module that " .. names[1] .. " is")
        H.falsy(ui_state.is_closed(), "and the UI is still known to be open")
        other.open_ui()
        H.eq(windows(), open, "so a second start opens nothing")
        other.close_ui()
        settle()
        H.eq(windows(), before, "and a close leaves nothing behind")
      end
    end)

    -- A burst of <BS> (a held key, a slow link) must stop at column 0 of the input line, not delete it.
    case(function()
      init.open_ui()
      vim.api.nvim_set_current_win(ui_state.windows.prompt.keywords)
      local buf = ui_state.buffers.prompt.keywords
      vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "q" })
      vim.api.nvim_win_set_cursor(ui_state.windows.prompt.keywords, { 2, 0 })
      vim.api.nvim_feedkeys(vim.keycode("A<BS><BS><BS>"), "xt", false)
      H.eq(vim.api.nvim_buf_line_count(buf), 2, "the title line and the input line are still two")
      H.eq(vim.api.nvim_buf_get_lines(buf, 1, 2, false)[1], "", "and the text is gone")
    end)
  end)

  popup.deliver = real_deliver
  prompt_config.set_fields(saved_fields)
  cache.clear()
  cache.clear_relevance_result()
  pcall(vim.api.nvim_buf_delete, home_buf, { force = true })
  if not ok then error(err, 0) end
end
