-- <C-c> with clone.type = "wget": the real wget downloads the archive of the default branch `master` from GitHub, GitLab
-- and Codeberg, and of the branch `a/b` from GitLab. The server is
-- sheets/fixtures/fake_forge.lua on 127.0.0.1 (no network): it knows only the branches that exist and answers any
-- other with an HTML error page, so a wrong archive address leaves no valid .zip.
-- No `feature`: a machine without wget reports the skip instead of failing (docs/SHEETS.md of testing.nvim).
return {
  id = "reposcope.archive-wget",
  title = "reposcope.nvim: clone.type = wget saves a valid .zip of the default branch, for GitHub, GitLab and Codeberg",
  app = "fake-forge",
  sizes = { { rows = 40, cols = 140 } },
  prompts = "real",
  requires = {
    { lua = 'vim.fn.executable("wget") == 1', reason = "needs wget" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_own_instance.lua")
      -- the server has no README for these: that is a notice, not a prompt to answer
      vim.o.cmdheight = 8
      _G.base = vim.fs.normalize(vim.fn.tempname())
      _G.cloned_events = 0
      vim.api.nvim_create_autocmd("User", {
        pattern = "ReposcopeCloned",
        callback = function() _G.cloned_events = _G.cloned_events + 1 end,
      })
      ---Set up for `provider`, with an empty folder of its own at the clone prompt.
      _G.use = function(provider)
        _G.clone_dir = _G.base .. "/" .. provider
        vim.fn.mkdir(_G.clone_dir, "p")
        _G.setup(_G.archive_opts(provider, "wget"))
      end
      _G.use("github")]],
      note = "GitHub on the local server; clone.type = wget",
    },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "lantern" },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    {
      wait = [[#_G.list() == 1 and _G.list()[1]:find("corp/lantern", 1, true) ~= nil]],
      timeout = 15000,
      note = "the search of GitHub is answered",
    },
    { input = "<C-c>", note = "clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    {
      wait = [[_G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern.zip")]],
      timeout = 15000,
      note = "the download finished",
    },
    { expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/lantern.zip"), "zip")]], note = "a valid archive, no HTML page" },
    {
      expect = [[#_G.got("/corp/lantern/archive/refs/heads/master.zip") == 1 and _G.client("/corp/lantern/archive/refs/heads/master.zip") == "wget"]],
      note = "wget asked for the branch master",
    },

    { input = "<Esc>" },
    { keys = "<Esc>", note = "close the UI" },
    { wait = [[_G.rbuf("list") == nil or #vim.fn.win_findbuf(_G.rbuf("list")) == 0]] },
    { lua = [[_G.use("codeberg")]], note = "now Codeberg" },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    {
      wait = [[#_G.list() == 1 and _G.list()[1]:find("berg/lantern", 1, true) ~= nil]],
      timeout = 15000,
      note = "the search of Codeberg is answered",
    },
    { input = "<C-c>", note = "clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    {
      wait = [[_G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern.zip")]],
      timeout = 15000,
      note = "the download finished",
    },
    { expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/lantern.zip"), "zip")]], note = "a valid archive, no HTML page" },
    {
      expect = [[#_G.got("/berg/lantern/archive/master.zip") == 1 and _G.client("/berg/lantern/archive/master.zip") == "wget"]],
      note = "wget asked for the branch master",
    },

    { input = "<Esc>" },
    { keys = "<Esc>", note = "close the UI" },
    { wait = [[_G.rbuf("list") == nil or #vim.fn.win_findbuf(_G.rbuf("list")) == 0]] },
    { lua = [[_G.use("gitlab")]], note = "now GitLab" },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    {
      wait = [[#_G.list() == 3 and _G.list()[1]:find("own/lantern", 1, true) ~= nil]],
      timeout = 15000,
      note = "the search of GitLab is answered",
    },
    { input = "<C-c>", note = "clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    {
      wait = [[_G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern.zip")]],
      timeout = 15000,
      note = "the download finished",
    },
    { expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/lantern.zip"), "zip")]], note = "a valid archive, no HTML page" },
    {
      expect = [[#_G.got("/own/lantern/-/archive/master/lantern-master.zip") == 1 and _G.client("/own/lantern/-/archive/master/lantern-master.zip") == "wget"]],
      note = "wget asked for the branch master",
    },

    { input = "<Down>", note = "to own/slash, whose default branch is a/b" },
    { wait = [[_G.selected() == 2]] },
    { input = "<C-c>" },
    { input = "<CR>" },
    {
      wait = [[_G.noted("cloned successfully: " .. _G.clone_dir .. "/slash.zip") or _G.noted("Clone failed")]],
      timeout = 15000,
    },
    {
      expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/slash.zip"), "zip")]],
      note = "the branch with a slash is a valid archive too",
    },

    { input = "<Down>", note = "to own/lost, whose branch is gone: the server sends an HTML error page" },
    { wait = [[_G.selected() == 3]] },
    { input = "<C-c>" },
    { input = "<CR>" },
    { wait = [[_G.noted("Clone failed")]], timeout = 15000, note = "a message says so" },
    { expect = [[#_G.got("/own/lost/-/archive/gone/") == 1]], note = "the page was asked for" },
    {
      expect = [[_G.kind_of(_G.clone_dir .. "/lost.zip") == "no file"]],
      note = "and is not left as lost.zip",
    },
    { expect = [[_G.cloned_events == 0]], note = "an archive is no repository: User ReposcopeCloned never fired" },
  },
}
