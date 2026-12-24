-- User ReposcopeCloned as gitsuite.nvim takes it: with :Git dashboard open on the folder that <C-c> clones into, the new
-- repository gets its row without R. A download with clone.type = "curl" and a failed clone fire no event, so nothing is
-- read again. The real gitsuite.nvim and the real git, against a bare repository in a temp folder (_hosted.lua): no
-- network. No `feature`: without gitsuite.nvim the sheet is a skip (docs/SHEETS.md of testing.nvim).
return {
  id = "reposcope.clone-dashboard",
  title = "reposcope.nvim: a clone appears in the open :Git dashboard (gitsuite.nvim) by itself; curl or a failure changes nothing",
  minit = "TESTS/sheets/minit-listeners.lua",
  sizes = { { rows = 40, cols = 140 } },
  prompts = "real",
  requires = {
    { lua = [[vim.fn.executable("git") == 1]], reason = "git on the PATH" },
    {
      lua = [[#vim.api.nvim_get_runtime_file("lua/gitsuite/init.lua", false) > 0]],
      reason = "gitsuite.nvim not found (TESTS/sheets/minit-listeners.lua)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_hosted.lua")
      require("gitsuite").setup({ progress_style = "statusline", dashboard = { fetch_on_open = false } })
      _G.shown = function(name) return _G.has_row("gitsuite-dashboard", name) end
      _G.setup({ readme_precache_count = 0, clone = { std_dir = _G.repos_dir, type = "git" } })]],
      note = "alpha in the clone folder, bob/lantern on the local host; gitsuite.nvim set up",
    },
    { lua = [[vim.cmd("Git dashboard " .. vim.fn.fnameescape(_G.repos_dir))]], note = ":Git dashboard <clone folder>" },
    {
      wait = [[_G.shown("alpha") and not _G.panel("gitsuite-dashboard"):find("scanning", 1, true)
        and not _G.shown("lantern")]],
      timeout = 15000,
      note = "the dashboard has read the one repository (its last step moves the cursor of the current window)",
    },
    { keys = ":Reposcope start<CR>", note = "reposcope, with the panel still open" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "lantern" },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    { wait = [[#_G.list() == #_G.fixture and _G.selected() == 1]] },
    { input = "<Down>", note = "to bob/lantern" },
    { wait = [[_G.selected() == 2 and _G.preview():find("README of bob/lantern", 1, true) ~= nil]] },
    { lua = "_G.type_clone()", note = "<C-c>: the path prompt offers the folder" },
    { input = "<CR>", note = "take it" },
    { wait = [[_G.cloned_events == 1]], timeout = 30000, note = "the real clone finished" },
    { wait = [[_G.shown("lantern")]], timeout = 15000, note = "its row is there, without R" },
    { expect = [[_G.shown("alpha") == true]] },

    { lua = [[_G.before = _G.panel("gitsuite-dashboard")]] },
    { input = "<Down>", note = "to carol/beacon" },
    { wait = [[_G.selected() == 3 and _G.preview():find("README of carol/beacon", 1, true) ~= nil]] },
    {
      lua = [[_G.make_repo("witness"); _G.clone_with("curl")]],
      note = "a repository the dashboard has not seen: any re-read would show it; clone.type = curl",
    },
    { lua = "_G.type_clone()", note = "<C-c>" },
    { input = "<CR>" },
    {
      wait = [[_G.noted("Repository cloned successfully: " .. _G.repos_dir .. "/beacon.zip")]],
      timeout = 15000,
      note = "an archive, no repository",
    },
    { lua = [[_G.clone_with("git")]] },
    { input = "<Down>", note = "to alice/prism, which the host does not have" },
    { wait = [[_G.selected() == 4 and _G.preview():find("README of alice/prism", 1, true) ~= nil]] },
    { lua = "_G.type_clone()", note = "<C-c>" },
    { input = "<CR>" },
    { wait = [[_G.noted("Clone failed")]], timeout = 30000, note = "the clone fails" },
    { lua = "vim.wait(1000)", note = "time for a refresh that must not come" },
    {
      expect = [[_G.cloned_events == 1 and not _G.shown("witness") and _G.panel("gitsuite-dashboard") == _G.before]],
      note = "neither fired the event, and the panel did not change",
    },

    { input = "<Esc>" },
    { keys = "<Esc>", note = "close reposcope" },
    { wait = [[_G.rbuf("list") == nil or #vim.fn.win_findbuf(_G.rbuf("list")) == 0]] },
    {
      lua = [[for _, w in ipairs(vim.api.nvim_list_wins()) do
        if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == "gitsuite-dashboard" then vim.api.nvim_set_current_win(w) end
      end]],
    },
    { keys = "R", note = "R by hand" },
    { wait = [[_G.shown("witness")]], timeout = 15000, note = "shows it, so a re-read would have been seen" },
  },
}
