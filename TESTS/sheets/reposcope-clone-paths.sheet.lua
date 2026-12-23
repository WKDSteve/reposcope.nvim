-- The clone prompt takes `~/<folder>` and `$VAR` (tasks reposcope.nvim/abnahme-runde-reposcope-nvim-im-echten-editor,
-- the second round of the acceptance): typed at the real prompt of <C-c>, the real git clones into the folder they
-- name -- no folder called `~` appears in the working directory, no "Invalid path". No network: git's
-- `url.<base>.insteadOf` sends https://github.com/ to a bare repository in a temp folder (as `reposcope.clone-real`).
return {
  id = "reposcope.clone-paths",
  title = "reposcope.nvim: the clone prompt expands ~/<folder> and $VAR before the real git clones there",
  task = "reposcope.nvim/abnahme-runde-reposcope-nvim-im-echten-editor",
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
      -- a home of its own, so that `~` and `$VAR` at the prompt lead to folders of this sheet
      _G.home = base .. "/home"
      vim.fn.mkdir(_G.home .. "/tilde-target", "p")
      vim.env.HOME = _G.home
      vim.env.USERPROFILE = _G.home
      _G.var_dir = base .. "/var-target"
      vim.fn.mkdir(_G.var_dir, "p")
      vim.env.REPOSCOPE_SHEET_DIR = _G.var_dir
      _G.setup({ readme_precache_count = 0, clone = { std_dir = _G.clone_dir, type = "git" } })
      _G.cloned_events = {}
      vim.api.nvim_create_autocmd("User", {
        pattern = "ReposcopeCloned",
        callback = function(a) _G.cloned_events[#_G.cloned_events + 1] = a.data end,
      })]],
      note = "a bare repository for bob/lantern, git sent there; a home with tilde-target/ and a folder named by $REPOSCOPE_SHEET_DIR",
    },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "lantern" },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    { wait = [[_G.preview():find("README of alice/spotlight", 1, true) ~= nil]] },
    { input = "<Down>", note = "to bob/lantern" },
    { wait = [[_G.selected() == 2 and _G.preview():find("README of bob/lantern", 1, true) ~= nil]] },
    { input = "<C-c>", note = "clone: the path prompt" },
    { input = "<C-u>~/tilde-target<CR>", note = "clear the offered folder, type ~/tilde-target" },
    { wait = [[#_G.cloned_events == 1]], timeout = 30000, note = "the real clone finished" },
    {
      expect = [[vim.fs.normalize(_G.cloned_events[1].path) == vim.fs.normalize(_G.home .. "/tilde-target/lantern")
        and vim.fn.isdirectory(_G.home .. "/tilde-target/lantern/.git") == 1]],
      note = "it went to the folder below the home",
    },
    {
      expect = [[vim.fn.isdirectory(vim.fn.getcwd() .. "/~") == 0 and not _G.noted("Invalid path")]],
      note = "no folder called ~ in the working directory, no Invalid path",
    },
    { expect = [[vim.fn.mode() == "i" and _G.in_field("keywords")]], note = "back in the prompt" },
    { input = "<C-c>", note = "clone again" },
    { input = "<C-u>$REPOSCOPE_SHEET_DIR<CR>", note = "type $REPOSCOPE_SHEET_DIR" },
    { wait = [[#_G.cloned_events == 2]], timeout = 30000, note = "the second real clone finished" },
    {
      expect = [[vim.fs.normalize(_G.cloned_events[2].path) == vim.fs.normalize(_G.var_dir .. "/lantern")
        and vim.fn.isdirectory(_G.var_dir .. "/lantern/.git") == 1]],
      note = "into the value of the variable",
    },
  },
  manual = {
    "In the real config: <C-c> with ~/<an existing folder> and with $REPOS_DIR clones there (a real repository from the network)",
  },
}
