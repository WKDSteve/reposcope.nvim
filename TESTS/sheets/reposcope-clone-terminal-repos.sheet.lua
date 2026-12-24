-- User ReposcopeCloned as terminal.nvim takes it: with :Terminal repos open, the repository that <C-c> clones gets its
-- row without r. A download with clone.type = "curl" and a failed clone fire no event, so no row appears. The real
-- terminal.nvim and the real git, against a bare repository in a temp folder (_hosted.lua): no network, `gh` is a
-- recording stand-in. No `feature`: without terminal.nvim the sheet is a skip (docs/SHEETS.md of testing.nvim).
return {
  id = "reposcope.clone-terminal-repos",
  title = "reposcope.nvim: a clone appears in the open :Terminal repos (terminal.nvim) by itself; curl or a failure adds nothing",
  minit = "TESTS/sheets/minit-listeners.lua",
  sizes = { { rows = 40, cols = 140 } },
  prompts = "real",
  fakes = { "gh" },
  requires = {
    { lua = [[vim.fn.executable("git") == 1]], reason = "git on the PATH" },
    {
      lua = [[#vim.api.nvim_get_runtime_file("lua/terminal/init.lua", false) > 0]],
      reason = "terminal.nvim not found (TESTS/sheets/minit-listeners.lua)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_hosted.lua")
      -- the panel asks again every 15 s by itself: not while this sheet runs, so only the event can redraw it
      require("terminal.repos.panel").REFRESH_MS = 3600000
      vim.env.TMUX, vim.env.TMUX_PANE, vim.env.WEZTERM_PANE = nil, nil, nil
      require("terminal").setup({})
      _G.shown = function(name) return _G.has_row("terminal-repos", name) end
      _G.setup({ readme_precache_count = 0, clone = { std_dir = _G.repos_dir, type = "git" } })]],
      note = "alpha in the clone folder, bob/lantern on the local host; terminal.nvim set up",
    },
    { keys = ":Terminal repos<CR>", note = "the panel, with no terminal open" },
    { wait = [[_G.panel("terminal-repos"):find("no repositories", 1, true) ~= nil]], timeout = 15000 },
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
    { wait = [[_G.shown("lantern")]], timeout = 15000, note = "its row is there, without r" },
    { expect = [[_G.shown("alpha") == false]] },

    { lua = [[_G.before = _G.panel("terminal-repos")]] },
    { input = "<Down>", note = "to carol/beacon" },
    { wait = [[_G.selected() == 3 and _G.preview():find("README of carol/beacon", 1, true) ~= nil]] },
    { lua = [[_G.clone_with("curl")]], note = "clone.type = curl" },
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
      expect = [[_G.cloned_events == 1 and _G.panel("terminal-repos") == _G.before]],
      note = "neither fired the event, and the panel did not change",
    },
  },
}
