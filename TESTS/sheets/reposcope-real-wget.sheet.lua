-- The real wget against a server of our own, as reposcope-real-curl does it for curl (see there): one search, a raw
-- README, one from the API after a 404, and a 500.
-- No `feature`: a machine without wget reports the skip instead of failing (docs/SHEETS.md of testing.nvim).
-- The token is made up; wget is never given one.

return {
  id = "reposcope.real-wget",
  title = "reposcope.nvim: the real wget searches and fetches READMEs from an own instance, without the token",
  app = "fake-forge",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    { lua = 'vim.fn.executable("wget") == 1', reason = "needs wget" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_own_instance.lua")
      _G.setup(_G.own({ provider = "gitlab", request_tool = "wget" }))]],
      note = "GitLab on the local server; request_tool = wget",
    },
    { keys = ":Reposcope start<CR>", note = "a GitLab search through the real wget" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "Glühwürmchen & 50%" },
    { wait = [[_G.typed("keywords", "Glühwürmchen & 50%")]] },
    { input = "<CR>" },
    {
      wait = [[#_G.got("=Gl%C3%BChw%C3%BCrmchen%20%26%2050%25") == 1]],
      timeout = 15000,
      note = "the search reached the server",
    },
    { wait = [[#_G.list() == 2 and _G.list()[1] ~= ""]], timeout = 15000, note = "the list is filled" },
    { expect = [[_G.has(_G.list()[1], "own/glow: Glüht – 50 % heller")]] },
    { expect = [[_G.client("/api/v4/projects?search=Gl") == "wget"]], note = "wget asked the server" },
    {
      wait = [[_G.preview():find("Grüße aus der Datei: ß € „Zitat“ 日本 %20 &amp;", 1, true) ~= nil]],
      timeout = 15000,
      note = "wget fetched the raw README, from a branch with special characters",
    },
    { input = "<Down>", note = "to ember, which has no raw README" },
    {
      wait = [[_G.preview():find("Grüße aus der API: ß € „Zitat“ 日本", 1, true) ~= nil]],
      timeout = 15000,
      note = "wget fails on the 404, the README comes from the API",
    },
    {
      expect = [[_G.client("/own/glow/-/raw/") == "wget" and _G.client("/own/ember/-/raw/") == "wget"
        and _G.client("/projects/own%2Fember/") == "wget"]],
    },
    { lua = [[_G.fetch("broken")]], note = "a search the server fails with 500" },
    {
      wait = [[_G.refused and _G.noted("wget request failed (code 8)")]],
      timeout = 15000,
      note = "is an error (8: the server answered with one), not an empty result",
    },
    { expect = [[#_G.got("") >= 5 and _G.credentials() == 0]], note = "no request carried a token" },
  },
}
