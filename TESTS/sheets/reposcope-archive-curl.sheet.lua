-- <C-c> with clone.type = "curl": the real curl downloads the archive of the default branch `master` from GitHub, GitLab
-- and Codeberg, and of the branch `a/b` from GitLab. The server is
-- sheets/fixtures/fake_forge.lua on 127.0.0.1 (no network): it knows only the branches that exist and answers any
-- other with an HTML error page, so a wrong archive address leaves no valid .zip.
-- A repository that needs a login redirects to a sign-in page, which is no error for the tool.
-- No `feature`: a machine without curl reports the skip instead of failing (docs/SHEETS.md of testing.nvim).
return {
  id = "reposcope.archive-curl",
  title = "reposcope.nvim: clone.type = curl saves a valid .zip of the default branch, for GitHub, GitLab and Codeberg",
  app = "fake-forge",
  sizes = { { rows = 40, cols = 140 } },
  prompts = "real",
  requires = {
    { lua = 'vim.fn.executable("curl") == 1', reason = "needs curl" },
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
        _G.setup(_G.archive_opts(provider, "curl"))
      end
      _G.use("github")]],
      note = "GitHub on the local server; clone.type = curl",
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
    { lua = "_G.type_clone()", note = "<C-c>, clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    { wait = "_G.clone_started(1)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.clone_ok() and _G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern.zip")]],
      timeout = 15000,
      note = "the download finished",
    },
    { expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/lantern.zip"), "zip")]], note = "a valid archive, no HTML page" },
    {
      expect = [[#_G.got("/corp/lantern/archive/refs/heads/master.zip") == 1 and _G.client("/corp/lantern/archive/refs/heads/master.zip") == "curl"]],
      note = "curl asked for the branch master",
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
    { lua = "_G.type_clone()", note = "<C-c>, clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    { wait = "_G.clone_started(2)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.clone_ok() and _G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern.zip")]],
      timeout = 15000,
      note = "the download finished",
    },
    { expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/lantern.zip"), "zip")]], note = "a valid archive, no HTML page" },
    {
      expect = [[#_G.got("/berg/lantern/archive/master.zip") == 1 and _G.client("/berg/lantern/archive/master.zip") == "curl"]],
      note = "curl asked for the branch master",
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
    { lua = "_G.type_clone()", note = "<C-c>, clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    { wait = "_G.clone_started(3)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.clone_ok() and _G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern.zip")]],
      timeout = 15000,
      note = "the download finished",
    },
    { expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/lantern.zip"), "zip")]], note = "a valid archive, no HTML page" },
    {
      expect = [[#_G.got("/own/lantern/-/archive/master/lantern-master.zip") == 1 and _G.client("/own/lantern/-/archive/master/lantern-master.zip") == "curl"]],
      note = "curl asked for the branch master",
    },

    { input = "<Down>", note = "to own/slash, whose default branch is a/b" },
    { wait = [[_G.selected() == 2]] },
    { lua = "_G.type_clone()", note = "<C-c>" },
    { input = "<CR>" },
    { wait = "_G.clone_started(4)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.clone_ok() and _G.noted("cloned successfully: " .. _G.clone_dir .. "/slash.zip")]],
      timeout = 15000,
    },
    {
      expect = [[_G.has(_G.kind_of(_G.clone_dir .. "/slash.zip"), "zip")]],
      note = "the branch with a slash is a valid archive too",
    },

    { input = "<Down>", note = "to own/lost, whose branch is gone: the server sends an HTML error page" },
    { wait = [[_G.selected() == 3]] },
    { lua = "_G.type_clone()", note = "<C-c>" },
    { input = "<CR>" },
    { wait = "_G.clone_started(5)", timeout = 10000, note = "the clone started" },
    { wait = [[_G.noted("Clone failed")]], timeout = 15000, note = "a message says so" },
    { expect = [[#_G.got("/own/lost/-/archive/gone/") == 1]], note = "the page was asked for" },
    {
      expect = [[_G.kind_of(_G.clone_dir .. "/lost.zip") == "no file"]],
      note = "and is not left as lost.zip",
    },

    { input = "<End><BS><BS><BS><BS><BS><BS><BS>", note = "clear the field" },
    { wait = [[_G.field("keywords") == ""]] },
    { input = "locked" },
    { wait = [[_G.typed("keywords", "locked")]] },
    { input = "<CR>" },
    {
      wait = [[#_G.list() == 2 and _G.list()[1]:find("own/private", 1, true) ~= nil and _G.selected() == 1]],
      timeout = 15000,
    },
    { lua = "_G.type_clone()", note = "<C-c> on own/private: the server redirects to its sign-in page, a 200" },
    { input = "<CR>" },
    { wait = "_G.clone_started(6)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.noted("sent a web page instead of an archive")]],
      timeout = 15000,
      note = "a message says what came",
    },
    { expect = [[#_G.got("/users/sign_in") == 1]], note = "curl followed the redirect" },
    {
      expect = [[_G.kind_of(_G.clone_dir .. "/private.zip") == "no file"
        and not _G.noted("cloned successfully: " .. _G.clone_dir .. "/private.zip")]],
      note = "the page is not left as private.zip",
    },
    { lua = [[vim.fn.writefile({ "mine" }, _G.clone_dir .. "/private.zip")]], note = "a file of the user's is there" },
    { lua = "_G.type_clone()", note = "<C-c> again" },
    { input = "<CR>" },
    { wait = [[_G.noted("private.zip already exists")]], timeout = 15000, note = "refused" },
    {
      expect = [[vim.fn.readfile(_G.clone_dir .. "/private.zip")[1] == "mine" and #_G.got("/users/sign_in") == 1]],
      note = "it is untouched, and nothing was downloaded",
    },
    { input = "<Down>", note = "to own/bare, a repository without files" },
    { wait = [[_G.selected() == 2]] },
    { lua = "_G.type_clone()", note = "<C-c>" },
    { input = "<CR>" },
    { wait = "_G.clone_started(7)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.clone_ok() and _G.noted("cloned successfully: " .. _G.clone_dir .. "/bare.zip")]],
      timeout = 15000,
      note = "its empty archive is an archive",
    },
    { expect = [[vim.fn.getfsize(_G.clone_dir .. "/bare.zip") == 22]], note = "and stays" },
    { expect = [[_G.cloned_events == 0]], note = "an archive is no repository: User ReposcopeCloned never fired" },
  },
}
