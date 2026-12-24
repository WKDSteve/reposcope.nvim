-- Why there is no sheet with the real gh beside reposcope-real-curl and reposcope-real-wget. Always a skip, so that the
-- report names the gap; reposcope-request-tools covers what gh is started with.
return {
  id = "reposcope.real-gh",
  title = "reposcope.nvim: the real gh (not checked here)",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    {
      lua = "false",
      reason = "gh only talks https, to GitHub or to a GH_HOST it holds a login for, never to the local server",
    },
  },
  steps = {
    { expect = [[vim.fn.executable("gh") == 1]] },
  },
}
