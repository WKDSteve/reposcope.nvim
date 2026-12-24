-- A clone that fails, with the command line one row high as Neovim starts with: what goes wrong comes as a toast like
-- the start and the success do, and nothing stops the editor at a hit-enter prompt (the runner reports one as a
-- failure of the step). git's own lines are all in `:Reposcope messages`. The real git, sent to a folder of bare
-- repositories that has no carol/beacon (_hosted.lua): no network.
return {
  id = "reposcope.clone-fail",
  title = "reposcope.nvim: a failed clone is a toast with the reason, without a hit-enter prompt; :Reposcope messages has all",
  sizes = { { rows = 40, cols = 80 } },
  prompts = "real",
  requires = {
    { lua = [[vim.fn.executable("git") == 1]], reason = "git on the PATH" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_hosted.lua")
      vim.o.cmdheight = 1
      _G.setup({ readme_precache_count = 0, clone = { std_dir = _G.repos_dir, type = "git" } })
      ---The toast on screen that holds `part`, its lines joined without the breaks of the wrapping.
      _G.toast_with = function(part)
        for _, w in ipairs(_G.toasts()) do
          local text = _G.text(vim.api.nvim_win_get_buf(w)):gsub("%s+", " ")
          if text:find(part, 1, true) then return text end
        end
      end]],
      note = "the host has bob/lantern only; the command line has one row",
    },
    { keys = ":Reposcope start<CR>" },
    { wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] },
    { input = "lantern" },
    { wait = [[_G.typed("keywords", "lantern")]] },
    { input = "<CR>" },
    { wait = [[#_G.list() == #_G.fixture and _G.preview():find("README of alice/spotlight", 1, true) ~= nil]] },
    { lua = "_G.type_clone()", note = "<C-c> on alice/spotlight, which the host does not have" },
    { input = "<CR>", note = "into the offered folder" },
    {
      wait = [[_G.toast_with("Clone failed: fatal: ") ~= nil]],
      timeout = 30000,
      note = "the toast names git's reason",
    },
    {
      expect = [[_G.toast_with("Clone failed"):find(":Reposcope messages", 1, true) ~= nil
        and not _G.toast_with("Cloning into")]],
      note = "and where the rest is, not git's other lines",
    },
    { lua = "vim.wait(500)", note = "time for a late echo" },
    { expect = [[vim.fn.mode() == "i" and _G.in_field("keywords")]], note = "back in the prompt, no hit-enter prompt" },
    { lua = "_G.type_clone()", note = "<C-c> again" },
    { input = "<C-u>/no/such/folder<CR>", note = "a folder that does not exist" },
    { wait = [[_G.toast_with("Invalid path") ~= nil]], note = "is a toast too" },
    { lua = "vim.wait(500)" },
    { expect = [[vim.fn.mode() == "i" and _G.in_field("keywords")]], note = "without a hit-enter prompt" },
    { input = "<Esc>" },
    { keys = "<Esc>", note = "close reposcope" },
    { wait = [[_G.rbuf("list") == nil or #vim.fn.win_findbuf(_G.rbuf("list")) == 0]] },
    { keys = ":Reposcope messages<CR>" },
    { wait = [[_G.focused("Clone failed, the whole output")]] },
    {
      expect = [[_G.has(_G.text(), "Cloning into") and _G.has(_G.text(), "fatal: ")
        and _G.has(_G.text(), "and the repository exists.")]],
      note = "every line git wrote is there",
    },
  },
}
