-- <C-c> with the real git, section 1 step 3 (task reposcope.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/reposcope.md): the repository lands in `clone.std_dir` on disk, with its files. No
-- network: git's own `url.<base>.insteadOf` (passed through GIT_CONFIG_COUNT) sends https://github.com/ to a bare
-- repository in a temp folder, and the user's git configuration is left out (GIT_CONFIG_GLOBAL is an empty file,
-- GIT_CONFIG_NOSYSTEM). The search and the READMEs are the fake of TESTS/sheets/_helpers.lua.
return {
  id = "reposcope.clone-real",
  title = "reposcope.nvim: <C-c> clones with the real git into clone.std_dir, the folder and its files are on disk",
  task = "reposcope.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  prompts = "real",
  requires = {
    { lua = [[vim.fn.executable("git") == 1]], reason = "git on the PATH" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      local base = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(base, "p")
      local gitconfig = base .. "/gitconfig"
      vim.fn.writefile({}, gitconfig)
      vim.env.GIT_CONFIG_GLOBAL = gitconfig
      vim.env.GIT_CONFIG_NOSYSTEM = "1"
      local function git(args, cwd)
        local r = vim.system(vim.list_extend({ "git" }, args), { cwd = cwd, text = true }):wait(30000)
        assert(r.code == 0, table.concat(args, " ") .. ": " .. tostring(r.stderr))
      end
      local work = base .. "/work"
      vim.fn.mkdir(work, "p")
      git({ "init", "-q", "-b", "main" }, work)
      vim.fn.writefile({ "# lantern", "", "A lamp for the terminal." }, work .. "/README.md")
      git({ "add", "README.md" }, work)
      git({ "-c", "user.name=Sheet", "-c", "user.email=sheet@example.test", "commit", "-q", "-m", "init" }, work)
      vim.fn.mkdir(base .. "/hosted/bob", "p")
      git({ "clone", "-q", "--bare", work, base .. "/hosted/bob/lantern" }, base)
      vim.env.GIT_CONFIG_COUNT = "1"
      vim.env.GIT_CONFIG_KEY_0 = "url.file:///" .. (base .. "/hosted/"):gsub("^/", "") .. ".insteadOf"
      vim.env.GIT_CONFIG_VALUE_0 = "https://github.com/"
      _G.clone_dir = base .. "/clones"
      vim.fn.mkdir(_G.clone_dir, "p")
      _G.setup({ readme_precache_count = 0, clone = { std_dir = _G.clone_dir, type = "git" } })
      _G.cloned_events = {}
      vim.api.nvim_create_autocmd("User", {
        pattern = "ReposcopeCloned",
        callback = function(a) _G.cloned_events[#_G.cloned_events + 1] = a.data end,
      })]],
      note = "a bare repository for bob/lantern, git sent there; clone.std_dir is an empty folder",
    },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "lantern" },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    { wait = [[_G.preview():find("README of alice/spotlight", 1, true) ~= nil]] },
    { input = "<Down>", note = "to bob/lantern" },
    { wait = [[_G.selected() == 2 and _G.preview():find("README of bob/lantern", 1, true) ~= nil]] },
    { lua = "_G.type_clone()", note = "<C-c>, clone: the path prompt offers clone.std_dir" },
    { input = "<CR>", note = "take it" },
    { wait = "_G.clone_started(1)", timeout = 10000, note = "the clone started" },
    { wait = [[_G.clone_ok() and #_G.cloned_events == 1]], timeout = 30000, note = "the real clone finished" },
    {
      expect = [[_G.cloned_events[1].path == _G.clone_dir .. "/lantern"]],
      note = "into clone.std_dir/<name>",
    },
    {
      expect = [[vim.fn.isdirectory(_G.clone_dir .. "/lantern/.git") == 1
        and vim.fn.readfile(_G.clone_dir .. "/lantern/README.md")[3] == "A lamp for the terminal."]],
      note = "the folder is on disk: a git checkout with the repository's README",
    },
    { wait = [[_G.noted("Repository cloned successfully: " .. _G.clone_dir .. "/lantern")]] },

    {
      lua = [[vim.api.nvim_clear_autocmds({ event = "User", pattern = "ReposcopeCloned" })
      _G.second = _G.clone_dir .. "-second"
      vim.g.second = _G.second
      vim.fn.mkdir(_G.second, "p")]],
      note = "now with nobody who listens for the event",
    },
    {
      expect = [[#vim.api.nvim_get_autocmds({ event = "User", pattern = "ReposcopeCloned" }) == 0
        and not pcall(require, "gitsuite") and not pcall(require, "terminal")]],
      note = "neither gitsuite.nvim nor terminal.nvim is there",
    },
    { lua = [[vim.v.errmsg = ""; vim.cmd("messages clear")]] },
    { lua = "_G.type_clone()", note = "<C-c>" },
    { input = "<C-u><C-r>=g:second<CR><CR>", note = "clone into another folder" },
    { wait = "_G.clone_started(2)", timeout = 10000, note = "the clone started" },
    {
      wait = [[_G.clone_ok() and _G.noted("Repository cloned successfully: " .. _G.second .. "/lantern")]],
      timeout = 30000,
      note = "the clone finished",
    },
    {
      expect = [[vim.fn.isdirectory(_G.second .. "/lantern/.git") == 1 and vim.v.errmsg == ""
        and not _G.noted("Clone failed") and vim.fn.execute("messages"):find("[Ee]rror") == nil]],
      note = "without an error message",
    },
  },
  manual = {
    "Once with the real network: <C-c> on a small GitHub repository clones it into the folder given at the prompt",
  },
}
