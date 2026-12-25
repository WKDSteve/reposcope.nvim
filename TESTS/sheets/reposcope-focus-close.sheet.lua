-- Live check: the keys that move between the prompt fields, and the ways to close the UI from inside: :quit in the
-- prompt, the list and the preview, <C-w> in the list. Each takes the whole UI down and leaves the user's own window
-- and unsaved text alone. Fake request tools (TESTS/sheets/_helpers.lua): no network.
return {
  id = "reposcope.focus-close",
  feature = "reposcope.views",
  title = "reposcope.nvim: focus keys of the prompt; :quit and <C-w> close the whole UI",
  sizes = { { rows = 40, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.setup()
      vim.o.hidden = true
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "my text" })
      _G.mine = vim.api.nvim_get_current_buf()]],
      note = "a window with unsaved text",
    },

    { keys = ":Reposcope start<CR>", note = "open" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]], note = "the prompt is open" },
    { input = "<Tab>", note = "next field" },
    { wait = [[_G.in_field("owner")]], note = "owner" },
    { input = "<C-l>", note = "next field" },
    { wait = [[_G.in_field("language")]], note = "language" },
    { input = "<S-Tab>", note = "field before" },
    { wait = [[_G.in_field("owner")]], note = "owner" },
    { input = "<C-h>", note = "field before" },
    { wait = [[_G.in_field("keywords")]], note = "keywords" },
    { input = "<C-w>", note = "next field, nothing is closed" },
    { wait = [[_G.in_field("owner")]], note = "owner" },
    { expect = [[#_G.floats() > 0 and vim.fn.mode() == "i"]], note = "still typing" },
    { input = "<Esc>", note = "normal mode" },
    { wait = [[vim.fn.mode() == "n"]], note = "the prompt stays" },
    { input = "<C-w>", note = "in normal mode too" },
    { wait = [[_G.in_field("language")]], note = "the next field" },
    { keys = ":quit<CR>", note = "quit the window of the field" },
    {
      wait = [[#_G.floats() == 0 and _G.rbuf("list") == nil and _G.rbuf("preview") == nil and _G.rbuf("backg") == nil
        and vim.fn.bufnr("reposcope://prompt_keywords") == -1]],
      note = "the whole UI is gone",
    },
    {
      expect = [[#vim.api.nvim_list_wins() == 1 and vim.api.nvim_get_current_buf() == _G.mine
        and vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "my text" })]],
      note = "the window with the text of before is left, the text too",
    },

    { keys = ":Reposcope start<CR>", note = "open again" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]], note = "the prompt is open" },
    {
      lua = [[vim.cmd.stopinsert()
      vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.rbuf("list")))]],
      note = "into the list",
    },
    { wait = [[vim.fn.mode() == "n"]], note = "normal mode" },
    { keys = ":quit<CR>", note = "quit this window" },
    {
      wait = [[#_G.floats() == 0 and _G.rbuf("list") == nil and _G.rbuf("preview") == nil and _G.rbuf("backg") == nil
        and vim.fn.bufnr("reposcope://prompt_keywords") == -1]],
      note = "the whole UI is gone",
    },
    {
      expect = [[#vim.api.nvim_list_wins() == 1 and vim.api.nvim_get_current_buf() == _G.mine
        and vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "my text" })]],
      note = "the window with the text of before is left, the text too",
    },

    { keys = ":Reposcope start<CR>", note = "open again" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]], note = "the prompt is open" },
    {
      lua = [[vim.cmd.stopinsert()
      vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.rbuf("preview")))]],
      note = "into the preview",
    },
    { wait = [[vim.fn.mode() == "n"]], note = "normal mode" },
    { keys = ":quit<CR>", note = "quit this window" },
    {
      wait = [[#_G.floats() == 0 and _G.rbuf("list") == nil and _G.rbuf("preview") == nil and _G.rbuf("backg") == nil
        and vim.fn.bufnr("reposcope://prompt_keywords") == -1]],
      note = "the whole UI is gone",
    },
    {
      expect = [[#vim.api.nvim_list_wins() == 1 and vim.api.nvim_get_current_buf() == _G.mine
        and vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "my text" })]],
      note = "the window with the text of before is left, the text too",
    },

    { keys = ":Reposcope start<CR>", note = "open again" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]], note = "the prompt is open" },
    {
      lua = [[vim.cmd.stopinsert()
      vim.api.nvim_set_current_win(vim.fn.bufwinid(_G.rbuf("list")))]],
      note = "into the list",
    },
    { wait = [[vim.fn.mode() == "n"]], note = "normal mode" },
    { input = "<C-w>", note = "<C-w> in the list" },
    {
      wait = [[#_G.floats() == 0 and _G.rbuf("list") == nil and _G.rbuf("preview") == nil and _G.rbuf("backg") == nil
        and vim.fn.bufnr("reposcope://prompt_keywords") == -1]],
      note = "closes the UI",
    },
    {
      expect = [[#vim.api.nvim_list_wins() == 1 and vim.api.nvim_get_current_buf() == _G.mine
        and vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "my text" })]],
      note = "the window with the text of before is left, the text too",
    },
  },
}
