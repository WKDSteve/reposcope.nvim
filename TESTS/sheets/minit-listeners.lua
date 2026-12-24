-- TESTS/sheets/minit-listeners.lua -- the minimal_init of the sheets about the plugins that listen for `User
-- ReposcopeCloned`: gitsuite.nvim (:Git dashboard) and terminal.nvim (:Terminal repos). It runs TESTS/minimal_init.lua
-- and puts each of the two on the runtimepath when it can be found ($<NAME>_DIR, .deps/<name>, beside this checkout or
-- beside the main checkout of a worktree, the plugin manager's directory). They are optional: without one its sheet
-- says so through `requires` and is a skip.

local init = dofile(vim.fs.joinpath(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)), "..", "minimal_init.lua"))
local root = init.root

-- A worktree's `.git` is a file ("gitdir: <main>/.git/worktrees/<name>"): read it, start no process.
local main_root
do
  local ok, lines = pcall(vim.fn.readfile, root .. "/.git", "", 1)
  local gitdir = ok and lines[1] and lines[1]:match("^gitdir:%s*(.-)%s*$")
  if gitdir and not gitdir:match("^%a:[/\\]") and not gitdir:match("^[/\\]") then
    gitdir = vim.fn.fnamemodify(root .. "/" .. gitdir, ":p")
  end
  main_root = gitdir and vim.fs.normalize(gitdir):match("^(.*)/%.git/worktrees/[^/]+$")
end

for _, name in ipairs({ "gitsuite.nvim", "terminal.nvim" }) do
  for _, dir in ipairs({
    vim.env[(name:upper():gsub("[^%w]", "_")) .. "_DIR"] or "",
    root .. "/.deps/" .. name,
    vim.fs.dirname(root) .. "/" .. name,
    main_root and (vim.fs.dirname(main_root) .. "/" .. name) or "",
    vim.fs.normalize(vim.fn.stdpath("data")) .. "/lazy/" .. name,
  }) do
    if dir ~= "" and vim.fn.isdirectory(dir .. "/lua") == 1 then
      vim.opt.rtp:append(dir)
      break
    end
  end
end

return init
