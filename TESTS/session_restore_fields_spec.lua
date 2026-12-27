-- TESTS/session_restore_fields_spec.lua — `session restore` with the UI open shows the fields of the session: a window
-- of a field that is none any more would take text that no search reads.

return function(H)
  local config = require("reposcope.config")
  local prompt_config = require("reposcope.ui.prompt.prompt_config")
  local prompt_state = require("reposcope.state.ui.prompt_state")
  local session = require("reposcope.state.session_state")
  local ui_state = require("reposcope.state.ui.ui_state")
  local init = require("reposcope.init")

  local saved_fields = vim.deepcopy(prompt_config.get_fields())
  local saved_input = vim.deepcopy(prompt_state.input)
  local path = config.get_session_path()

  local function shown(field)
    local win = (ui_state.windows.prompt or {})[field]
    return type(win) == "number" and vim.api.nvim_win_is_valid(win)
  end

  local ok, err = pcall(function()
    config.setup({ prompt_fields = { "keywords", "owner" }, keymaps = false })
    -- No query: nothing is searched.
    local written = require("lib.nvim.fs.json").write(path, {
      fields = { "keywords", "topic" },
      input = { topic = "tui" },
      query = "",
    })
    H.ok(written, "the session is there")

    init.open_ui()
    H.ok(shown("owner"), "open with the configured fields")
    H.ok(session.restore(), "restored")
    vim.wait(100)

    H.ok(shown("topic"), "the field of the session has its window")
    H.falsy(shown("owner"), "and the other one none")
    local line = vim.api.nvim_buf_get_lines(ui_state.buffers.prompt.topic, 1, 2, false)[1]
    H.eq(line, "tui", "with the saved text in it")
  end)

  pcall(init.close_ui)
  vim.wait(150)
  os.remove(path)
  prompt_config.set_fields(saved_fields)
  prompt_state.input = saved_input
  if not ok then error(err, 0) end
end
