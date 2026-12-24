-- TESTS/sheets/_hosted.lua -- bob/lantern as a real repository for the sheets that clone while a panel of another
-- plugin is open. Not a sheet; the first step runs it with `dofile`, it loads _helpers.lua.
--
-- No network: git's `url.<base>.insteadOf` (GIT_CONFIG_COUNT) sends https://github.com/ to a folder of bare
-- repositories that holds bob/lantern only, so a clone of any other result fails. The user's git configuration is left
-- out. `curl` is a recording stand-in that succeeds, and an (empty) archive is what it leaves.
--
-- Defines `_G.repos_dir`, the folder that is cloned into and that holds one repository, `alpha`; `_G.make_repo(name)`
-- puts another one there behind reposcope's back; `_G.cloned_events` counts User ReposcopeCloned.

dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
_G.fake = _G.stand_ins({ "curl" })
local system = vim.system
---@diagnostic disable-next-line: duplicate-set-field
vim.system = function(cmd, ...)
  local at = cmd[1] == "curl" and vim.fn.index(cmd, "-o") or -1
  if at >= 0 then
    local file = assert(io.open(cmd[at + 2], "wb"))
    file:write("PK\5\6" .. ("\0"):rep(18))
    file:close()
  end
  return system(cmd, ...)
end
-- The dashboard's progress and git's lines about a failed clone are longer than the command line: no hit-enter prompt.
vim.o.cmdheight = 8

local base = vim.fs.normalize(vim.fn.tempname())
_G.repos_dir = base .. "/repos"
vim.fn.mkdir(_G.repos_dir, "p")
vim.fn.writefile({}, base .. "/gitconfig")
vim.env.GIT_CONFIG_GLOBAL = base .. "/gitconfig"
vim.env.GIT_CONFIG_NOSYSTEM = "1"

---@param args string[]
local function git(args)
  local r = vim.system(vim.list_extend({ "git" }, args), { cwd = base, text = true }):wait(30000)
  assert(r.code == 0, table.concat(args, " ") .. ": " .. tostring(r.stderr))
end

---A repository with one commit in `_G.repos_dir`.
---@param name string
---@return string path
function _G.make_repo(name)
  local dir = _G.repos_dir .. "/" .. name
  git({ "init", "-q", "-b", "main", dir })
  git({
    "-C",
    dir,
    "-c",
    "user.name=Sheet",
    "-c",
    "user.email=sheet@example.test",
    "commit",
    "-q",
    "--allow-empty",
    "-m",
    "init",
  })
  return dir
end

vim.fn.mkdir(base .. "/hosted/bob", "p")
git({ "clone", "-q", "--bare", _G.make_repo("alpha"), base .. "/hosted/bob/lantern" })
vim.env.GIT_CONFIG_COUNT = "1"
vim.env.GIT_CONFIG_KEY_0 = "url.file:///" .. (base .. "/hosted/"):gsub("^/", "") .. ".insteadOf"
vim.env.GIT_CONFIG_VALUE_0 = "https://github.com/"

_G.cloned_events = 0
vim.api.nvim_create_autocmd("User", {
  pattern = "ReposcopeCloned",
  callback = function() _G.cloned_events = _G.cloned_events + 1 end,
})

---The text of the panel of the other plugin, by its filetype; "" when no window shows it.
---@param filetype string
---@return string
function _G.panel(filetype)
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(w)
    if vim.bo[buf].filetype == filetype then return _G.text(buf) end
  end
  return ""
end

---Whether that panel has a line for repository `name`.
---@param filetype string
---@param name string
---@return boolean
function _G.has_row(filetype, name)
  for _, line in ipairs(vim.split(_G.panel(filetype), "\n")) do
    if (" " .. line .. " "):find(" " .. name .. " ", 1, true) then return true end
  end
  return false
end

---Use `tool` for the next clone.
---@param tool string
function _G.clone_with(tool) require("reposcope.config").options.clone.type = tool end

---Type <C-c> as if read from the keyboard already. Sent as input (reposcope-clone.sheet.lua does), it is Neovim's
---interrupt and reaches no mapping when it arrives while an event is handled, and with the timers of a second
---plugin and of the toasts that happens now and then.
function _G.type_clone() vim.api.nvim_feedkeys(vim.keycode("<C-c>"), "t", false) end
