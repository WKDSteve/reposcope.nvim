-- TESTS/prompt_field_cursor_spec.lua — going back to a prompt field puts the cursor behind its text, so that typing
-- continues it.

return function(H)
  local config = require("reposcope.config")
  local prompt_config = require("reposcope.ui.prompt.prompt_config")
  local focus = require("reposcope.ui.prompt.prompt_focus")
  local ui_state = require("reposcope.state.ui.ui_state")
  local init = require("reposcope.init")

  local saved_fields = vim.deepcopy(prompt_config.get_fields())
  local ok, err = pcall(function()
    config.setup({ prompt_fields = { "keywords", "owner" }, keymaps = false })
    init.open_ui()
    local buf = ui_state.buffers.prompt.keywords
    vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "lantern" })

    focus.focus_field("owner")
    focus.focus_field("keywords")

    H.eq(vim.api.nvim_get_current_buf(), buf, "back in the keywords field")
    local cursor = vim.api.nvim_win_get_cursor(0)
    H.eq(cursor[1], 2, "on the input line")
    -- Normal mode stops on the last character; insert mode goes one further.
    H.ok(cursor[2] >= #"lantern" - 1, "at the end of the text, not in column " .. cursor[2])
  end)

  pcall(init.close_ui)
  vim.wait(150)
  prompt_config.set_fields(saved_fields)
  if not ok then error(err, 0) end
end
