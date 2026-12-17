-- Switching providers, section 8 (task reposcope.nvim/manual-checklist-run; ALL/manual-test-checklists/reposcope.md):
-- a GitHub search, then `setup({ provider = "gitlab" })`. The next search goes to GitLab only and shows GitLab's
-- projects, never the GitHub list of before; a GitLab that refuses the request (no token) fails with a message and
-- an empty list, not with GitHub results. The request tools are the fake of TESTS/sheets/_helpers.lua: no network.
return {
  id = "reposcope.provider-switch",
  feature = "reposcope.providers",
  title = "reposcope.nvim: after a switch to gitlab a search shows GitLab results only, a refused request fails cleanly",
  task = "reposcope.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.setup({ readme_precache_count = 0, gitlab_token = "" })]],
    },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "lantern" },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>", note = "a GitHub search" },
    { wait = [[#_G.list() == #_G.fixture and _G.list()[1] ~= ""]] },
    { expect = [[_G.has(_G.list()[1], "alice/spotlight")]] },
    { input = "<Esc>" },
    { keys = "<Esc>", note = "close the UI" },
    { wait = [[_G.rbuf("list") == nil or #vim.fn.win_findbuf(_G.rbuf("list")) == 0]] },
    {
      lua = [[_G.setup({ provider = "gitlab", gitlab_token = "" }); _G.before = #_G.requests]],
      note = "switch to gitlab, without a token",
    },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    {
      expect = [[(function()
        for _, line in ipairs(_G.list()) do
          if line:find("alice/spotlight", 1, true) or line:find("bob/lantern", 1, true) then
            error("the GitHub list of before is still shown: " .. line, 0)
          end
        end
        return true
      end)()]],
      note = "no GitHub results carried over into the GitLab UI",
    },
    {
      expect = [[_G.field("keywords") == "lantern"]],
      note = "the typed text stays (it is no provider's answer); only the result list is gone",
    },
    { input = "<End><BS><BS><BS><BS><BS><BS><BS>", note = "clear the field (its <BS> is a map that queues the key)" },
    { wait = [[_G.field("keywords") == ""]] },
    { input = "ember", note = "a fresh query" },
    { wait = [[_G.typed("keywords", "ember")]] },
    { input = "<CR>", note = "a GitLab search" },
    { wait = [[#_G.list() == #_G.gitlab_fixture and _G.list()[1] ~= ""]] },
    { expect = [[_G.has(table.concat(_G.list(), "\n"), "gl-group/gl-lantern")]], note = "GitLab's projects" },
    {
      expect = [[_G.asked("gitlab.com/api/v4/projects?search=ember&") == 1
        and _G.asked("api.github.com/search") == 1]],
      note = "the second search went to GitLab, the GitHub search stayed the one of before",
    },
    {
      -- a tall cmdline: the refused search (and any follow-up request it starts) reports with no hit-enter prompt,
      -- however many messages there are and whenever they arrive
      lua = [[_G.gitlab_answer = "unauthorized"
        vim.o.cmdheight = 8]],
      note = "GitLab now refuses (no token)",
    },
    { input = "<End><BS><BS><BS><BS><BS>" },
    { wait = [[_G.field("keywords") == ""]] },
    { input = "refused" },
    { wait = [[_G.typed("keywords", "refused")]] },
    { input = "<CR>" },
    { input = "<CR>" },
    {
      wait = [[_G.noted("No response from GitLab API") and _G.noted("401")]],
      note = "a message names the refused request",
    },
    {
      expect = [[(function()
        for _, line in ipairs(_G.list()) do
          if line:find("/", 1, true) then error("a list is shown after the refused search: " .. line, 0) end
        end
        return _G.asked("api.github.com/search") == 1
      end)()]],
      note = "an empty list, and no fallback request to GitHub",
    },
  },
  manual = {
    "Once with the real network: a GitLab search returns real GitLab projects and <C-c> clones one of them",
    "Once with the real network and no GitLab token: the search fails with GitLab's own error",
  },
}
