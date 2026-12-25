-- TESTS/sheets/_helpers.lua -- what the reposcope.nvim test sheets need in their child editor. Not a sheet
-- (`testing.sheet` only reads *.sheet.lua); a sheet's first step runs it with `dofile`, the child's cwd is the
-- project root. The directory is in the spec's @cache-inputs, so a change here re-runs the sheets.
--
-- Nothing here reaches GitHub, GitLab or Codeberg: the three request tools (gh, curl, wget) are replaced by a fake
-- that answers from the fixture below and records every URL it was asked for. The cache directory of the plugin
-- (stdpath("cache")/reposcope) is a fresh temp directory per sheet, so the user's real favorites, sessions and
-- READMEs are never read or written.

vim.opt.shortmess:append("I")
vim.o.swapfile = false
vim.o.hidden = true
-- The preview and the README views switch buffers between "text" and "markdown". The undo_ftplugin of Neovim's own
-- markdown ftplugin then runs `silent! nunmap <buffer> [[` and friends, which leaves E31 in v:errmsg, nothing shown;
-- a `keys` step would count that as an error of the plugin. Without the ftplugin's maps there is nothing to undo.
vim.g.no_markdown_maps = 1

---The project root (the child's cwd when the first step runs).
_G.root = vim.fs.normalize(vim.fn.getcwd())

-- stdpath("cache") reads $XDG_CACHE_HOME on every call; reposcope.config resolves its cache root when it is first
-- required, which is below, after this line.
_G.cache_home = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(_G.cache_home, "p")
vim.env.XDG_CACHE_HOME = _G.cache_home
-- The favorites live under stdpath("data"), resolved at the same moment.
_G.data_home = vim.fs.normalize(vim.fn.tempname())
vim.env.XDG_DATA_HOME = _G.data_home

---Fixture: what the fake GitHub search answers. Owner, name and description differ on purpose, so a filter can match
---one part alone.
---@type table[]
_G.fixture = {
  { owner = "alice", name = "spotlight", desc = "Search everything fast", stars = 50 },
  { owner = "bob", name = "lantern", desc = "A lamp for the terminal", stars = 300 },
  { owner = "carol", name = "beacon", desc = "Signals across editors", stars = 10 },
  { owner = "alice", name = "prism", desc = "Splits light into colors", stars = 120 },
  { owner = "dave", name = "torch", desc = "Burns through logs", stars = 75 },
  { owner = "erin", name = "candle", desc = "Small and steady", stars = 5 },
  { owner = "frank", name = "flare", desc = "Very bright, very short", stars = 900 },
}

---@type string[] every URL the fake was asked for, in order
_G.requests = {}

---The search answer for the fixture, as the GitHub API would send it.
---@return string
local function search_body()
  local items = {}
  for i, r in ipairs(_G.fixture) do
    items[i] = {
      name = r.name,
      owner = { login = r.owner },
      description = r.desc,
      html_url = "https://github.com/" .. r.owner .. "/" .. r.name,
      default_branch = "main",
      stargazers_count = r.stars,
      forks_count = i,
      updated_at = ("2026-0%d-01T00:00:00Z"):format(i),
      language = "Lua",
    }
  end
  return vim.json.encode({ total_count = #items, items = items })
end

---The README the fake sends for `owner/repo`; nil for a repository that does not exist.
---@param owner string
---@param repo string
---@return string|nil
function _G.readme_of(owner, repo)
  if repo == "missing" then return nil end
  if repo == "flare" then return "<div>\n<h1>flare</h1>\n</div>\n" end
  return ("# %s\n\nREADME of %s/%s from the fake host.\n"):format(repo, owner, repo)
end

---Fixture: what the fake GitLab project search answers (GitLab's flat array shape, other names than on GitHub).
---@type table[]
_G.gitlab_fixture = {
  { group = "gl-group", path = "gl-lantern", desc = "A lamp hosted on GitLab", stars = 40 },
  { group = "gl-group", path = "gl-ember", desc = "Glows after the fire", stars = 7 },
}

---How the fake GitLab host answers a search: "ok" (the fixture) or "unauthorized" (what a token-less request that
---GitLab refuses looks like to the request tool: no body, an error).
_G.gitlab_answer = "ok"

---The GitLab search answer for the fixture.
---@return string
local function gitlab_body()
  local items = {}
  for i, p in ipairs(_G.gitlab_fixture) do
    items[i] = {
      path = p.path,
      description = p.desc,
      namespace = { path = p.group },
      http_url_to_repo = "https://gitlab.com/" .. p.group .. "/" .. p.path .. ".git",
      web_url = "https://gitlab.com/" .. p.group .. "/" .. p.path,
      default_branch = "main",
      star_count = p.stars,
      last_activity_at = "2026-01-01T00:00:00Z",
    }
  end
  return vim.json.encode(items)
end

---The fake request: answers asynchronously, like a spawned process.
---@param method string
---@param url string
---@param callback fun(response: string|nil, err?: string)
local function fake_request(method, url, callback)
  _G.requests[#_G.requests + 1] = url
  vim.defer_fn(function()
    if method == "GET" and url:find("^https://gitlab%.com/api/v4/projects%?search=") then
      if _G.gitlab_answer == "unauthorized" then
        callback(nil, "fake host: 401 Unauthorized for " .. url)
      else
        callback(gitlab_body())
      end
      return
    end
    if method == "GET" and url:find("/search/repositories?q=", 1, true) then
      callback(search_body())
      return
    end
    local owner, repo = url:match("^https://raw%.githubusercontent%.com/([^/]+)/([^/]+)/")
    if not owner then
      owner, repo = url:match("^https://api%.github%.com/repos/([^/]+)/([^/]+)/readme")
    end
    local body = owner and _G.readme_of(owner, repo)
    if body and url:find("api.github.com", 1, true) then
      body = vim.json.encode({ content = vim.base64.encode(body) })
    end
    if body then
      callback(body)
    else
      callback(nil, "fake host: 404 for " .. url)
    end
  end, 20)
end

---The search answer as JSON text, for a stand-in program that prints it.
_G.search_body = search_body

-- A sheet that sets `_G.real_request_tools = true` (or `_G.real_opener = true`) before this file keeps the real
-- request tools (the real system opener) and sends the programs to recording stand-ins (`_G.stand_ins` below)
-- instead, so the plugin's own process starts run and `testing perf` sees them.
if not _G.real_request_tools then
  for _, tool in ipairs({ "gh", "curl", "wget" }) do
    require("reposcope.network.request_tools." .. tool).request = fake_request
  end
  -- No PATH probe: the fake stands in for whichever tool would be found.
  require("reposcope.utils.checks").ensure_request_tool = function() return true end
end

if not _G.real_opener then
  -- The system opener (browser) is a recorder: `_G.opened` holds every URL handed to it.
  _G.opened = {}
  require("reposcope.utils.os").open_url = function(url) _G.opened[#_G.opened + 1] = url end
end

---Recording stand-ins (testing.fake_programs) for `programs`: every `vim.system`/`jobstart` of one of them goes to its
---stand-in by absolute path (TESTS/sheets/fixtures/stand_in_paths.lua, which says why the PATH alone is not enough;
---loaded with `load(text, "=name")`, so `testing perf` keeps the plugin's line as the caller). They are first on the
---PATH too, for a probe like `executable()`.
---@param programs table<string, Testing.FakeProgram>|string[] names, or `name = { stdout = ..., exit_code = ... }`
---@return Testing.FakePrograms
function _G.stand_ins(programs)
  local fake = require("testing.fake_programs").new(programs)
  vim.env.PATH = fake:path()
  -- lib.nvim remembers per name whether a program was found: an answer from the old PATH would stand
  require("lib.nvim.cross.executable").clear()
  local path = _G.root .. "/TESTS/sheets/fixtures/stand_in_paths.lua"
  local chunk = assert(load(table.concat(vim.fn.readfile(path), "\n"), "=reposcope_stand_in_paths"))
  chunk(fake.dir, fake.names)
  return fake
end

---How many calls of stand-in `program` had `part` (plain) somewhere in their arguments. The arguments are joined by
---a space: the Windows `.cmd` stand-in splits an argument at `=` and `,`, so a part never spans one of those.
---@param fake Testing.FakePrograms
---@param program string
---@param part string
---@return integer
function _G.called(fake, program, part)
  local n = 0
  for _, call in ipairs(fake:calls(program)) do
    if table.concat(call.argv, " "):find(part, 1, true) then n = n + 1 end
  end
  return n
end

---How many requests so far went to a URL holding `part` (plain).
---@param part string
---@return integer
function _G.asked(part)
  local n = 0
  for _, url in ipairs(_G.requests) do
    if url:find(part, 1, true) then n = n + 1 end
  end
  return n
end

---Whether a toast of reposcope so far holds `text` (plain), read from the history behind `:Reposcope messages`.
---@param text string
---@return boolean
function _G.noted(text)
  for _, entry in ipairs(require("lib.nvim.notify.popup").history("reposcope")) do
    if tostring(entry.message):find(text, 1, true) then return true end
  end
  return false
end

---`text` holds `part` (plain), or an error that shows the text.
---@param text string
---@param part string
---@return boolean
function _G.has(text, part)
  if not tostring(text):find(part, 1, true) then
    error(("no %s in %s"):format(vim.inspect(part), vim.inspect(text)), 0)
  end
  return true
end

---The lines of a buffer (default the current one) as one string, joined by a newline.
---@param buf integer|nil
---@return string
function _G.text(buf) return table.concat(vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false), "\n") end

---The reposcope buffer `name` of ui_state (list, preview, prompt, ...).
---@param name string
---@return integer|nil
function _G.rbuf(name)
  local b = require("reposcope.state.ui.ui_state").buffers[name]
  return (type(b) == "number" and vim.api.nvim_buf_is_valid(b)) and b or nil
end

---The text typed into prompt field `name` (keywords, owner, language): its second line.
---@param name string
---@return string|nil
function _G.field(name)
  local b = (require("reposcope.state.ui.ui_state").buffers.prompt or {})[name]
  if not (b and vim.api.nvim_buf_is_valid(b)) then return nil end
  return vim.api.nvim_buf_get_lines(b, 1, 2, false)[1]
end

---The lines of the result list.
---@return string[]
function _G.list()
  local b = _G.rbuf("list")
  return b and vim.api.nvim_buf_get_lines(b, 0, -1, false) or {}
end

---The text of the README preview.
---@return string
function _G.preview()
  local b = _G.rbuf("preview")
  return b and _G.text(b) or ""
end

---The 1-based list line that is selected.
---@return integer|nil
function _G.selected() return require("reposcope.ui.list.list_window").highlighted_line end

---Whether float `w` is a toast of lib.nvim's notify popup: not focusable, on the toast layer of the kit's theme
---(zindex 70, above dialogs and previews).
---@param w integer
---@return boolean
local function is_toast(w)
  local cfg = vim.api.nvim_win_get_config(w)
  return cfg.relative ~= "" and cfg.focusable == false and (cfg.zindex or 0) >= 70
end

---The floating windows of this tab, toasts left out (a notice must not count as an open dialog).
---@return integer[]
function _G.floats()
  return vim.tbl_filter(
    function(w) return vim.api.nvim_win_get_config(w).relative ~= "" and not is_toast(w) end,
    vim.api.nvim_tabpage_list_wins(0)
  )
end

---The 1-based rows of the list that carry the favorite mark.
---@return integer[]
function _G.marked()
  local b, rows = _G.rbuf("list"), {}
  if not b then return rows end
  local ns = vim.api.nvim_create_namespace("reposcope.list.favorites")
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(b, ns, 0, -1, { details = true })) do
    if m[4].virt_text and m[4].virt_text[1][1] == "\u{2605} " then rows[#rows + 1] = m[2] + 1 end
  end
  return rows
end

---The toasts on screen.
---@return integer[]
function _G.toasts() return vim.tbl_filter(is_toast, vim.api.nvim_tabpage_list_wins(0)) end

---The buffer of the focused window holds `part` (plain).
---@param part string
---@return boolean
function _G.focused(part) return _G.text():find(part, 1, true) ~= nil end

---Load reposcope with these options, as a lazy.nvim spec would on first use.
---@param opts table|nil
function _G.setup(opts) require("reposcope").setup(opts or {}) end

---Field `name` shows `text` and the prompt state has it (what a search reads). The state follows the field on
---TextChangedI, which fires once the typed keys are through: a key queued right behind the text (a <Tab> to the next
---field) would otherwise arrive first, which a person typing never does.
---@param name string
---@param text string
---@return boolean
function _G.typed(name, text)
  return _G.field(name) == text and require("reposcope.state.ui.prompt_state").get_field_text(name) == text
end

---The cursor is in prompt field `name`.
---@param name string
---@return boolean
function _G.in_field(name)
  return vim.api.nvim_get_current_buf() == (require("reposcope.state.ui.ui_state").buffers.prompt or {})[name]
end

---The keys of the prompt table (section 1.2) of docs/BINDINGS.md, every `<...>` or single key in its key column.
---@return string[]
function _G.documented_keys()
  local keys, inside = {}, false
  for _, line in ipairs(vim.fn.readfile(_G.root .. "/docs/BINDINGS.md")) do
    if line:match("^### 1%.2 ") then
      inside = true
    elseif line:match("^### ") then
      inside = false
    elseif inside and line:match("^| `%l") then
      local col = vim.split(line, "|", { plain = true })[3]
      for key in col:gmatch("`([^`]+)`") do
        keys[#keys + 1] = key
      end
    end
  end
  return keys
end

---Type <C-c> as if read from the keyboard already. Sent as `input`, it is Neovim's interrupt and reaches no mapping
---when it arrives while an event is handled (a timer, a scheduled redraw, a toast), which happens now and then.
function _G.type_clone() vim.api.nvim_feedkeys(vim.keycode("<C-c>"), "t", false) end

---Whether at least `n` clones were started so far, by their toast "Cloning <name> into <target>...". Waited for on its
---own, it tells a clone that never started (a lost key, a refused target) from one that failed or takes too long.
---@param n integer
---@return boolean
function _G.clone_started(n)
  local count = 0
  for _, entry in ipairs(require("lib.nvim.notify.popup").history("reposcope")) do
    if tostring(entry.message):find("Cloning %S+ into ") then count = count + 1 end
  end
  return count >= n
end

---True, or an error with the message when the clone started last has failed: a `wait` for its end then stops at once
---and says why, instead of running into its timeout.
---@return boolean
function _G.clone_ok()
  local failed
  for _, entry in ipairs(require("lib.nvim.notify.popup").history("reposcope")) do
    local message = tostring(entry.message)
    if message:find("Cloning %S+ into ") then
      failed = nil
    elseif message:find("Clone failed: ", 1, true) then
      failed = message
    end
  end
  if failed then error(failed, 0) end
  return true
end
