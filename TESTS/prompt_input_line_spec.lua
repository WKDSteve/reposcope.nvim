-- TESTS/prompt_input_line_spec.lua — a prompt field keeps its input line: after `dd`, and after a `<BS>` that joined
-- it to the title line, what is typed is still read.

return function(H)
  local prompt_autocmds = require("reposcope.ui.prompt.prompt_autocmds")
  local prompt_state = require("reposcope.state.ui.prompt_state")
  local ui_state = require("reposcope.state.ui.ui_state")

  local saved_prompt, saved_input = ui_state.buffers.prompt, prompt_state.input
  local home = vim.api.nvim_get_current_buf()
  local buf = vim.api.nvim_create_buf(false, true)
  ui_state.buffers.prompt = { owner = buf }
  prompt_state.input = {}

  local function changed() vim.api.nvim_exec_autocmds("TextChanged", { group = "reposcope_prompt_autocmds" }) end
  local function lines() return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "|") end

  local ok, err = pcall(function()
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { " ", "nvim" })
    prompt_autocmds.setup_autocmds()

    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.cmd("normal! dd")
    changed()
    H.eq(lines(), " |", "`dd` empties the field and leaves its input line")
    H.eq(vim.api.nvim_win_get_cursor(0)[1], 2, "with the cursor on it")
    H.eq(prompt_state.get_field_text("owner"), "", "and nothing to search for")

    -- `<BS>` in column 0 of line 2
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { " nvim" })
    changed()
    H.eq(lines(), " |nvim", "joined lines come apart again")
    H.eq(prompt_state.get_field_text("owner"), "nvim", "and the text is kept")
  end)

  prompt_autocmds.cleanup_autocmds()
  vim.api.nvim_set_current_buf(home)
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  ui_state.buffers.prompt, prompt_state.input = saved_prompt, saved_input
  if not ok then error(err, 0) end
end
