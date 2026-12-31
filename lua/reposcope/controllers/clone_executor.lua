---@module 'reposcope.controllers.clone_executor'
---@brief Executes shell clone commands and records metrics.
---@description
--- Executes cloning using a shell command, measures execution time,
--- and reports success/failure metrics. Also logs feedback to the user.
--- Provider-agnostic: shared by every provider's clone manager.

---@class CloneExecutor : CloneExecutorModule
local M = {}

local hrtime = vim.uv.hrtime
local toast = require("reposcope.utils.debug").toast
local failure = require("reposcope.utils.debug").failure
local redact = require("reposcope.controllers.clone_failure").redact
local summary = require("reposcope.controllers.clone_failure").summary
local metrics = require("reposcope.utils.metrics")
local safe_execute_shell_async = require("reposcope.utils.protection").safe_execute_shell_async

---libuv hands the device and file numbers to Lua as a double, which holds no integer above 2^53 exactly: two files
---whose numbers differ only there read as equal (NTFS numbers are often that large).
local EXACT_BELOW = 2 ^ 53

---Why an archive that exists is not downloaded over. An empty one is what a killed Neovim leaves behind, but also what
---a download another Neovim has just started looks like: it is named for the user to delete, never removed here.
---@param path string
---@return string
local function exists(path)
  local stat = vim.uv.fs_lstat(path)
  if not (stat and stat.type == "file" and stat.size == 0) then return path .. " already exists" end
  return path
    .. " already exists and is empty, probably left by an interrupted download."
    .. " If no download is running, delete this file and clone again"
end

---Makes the empty file the archive goes into: curl and wget fill a file that exists in place. "Exclusive" is what
---keeps a file of the user's, also one another Neovim is downloading: it is refused here, and never ours to remove.
---The descriptor stays open for `remove_mine` and is the caller's to close.
---@param path string
---@return uv.fs_stat.result|nil mine What `remove_mine` needs
---@return integer|string fd_or_err The descriptor, or why there is none
local function reserve(path)
  local fd, err, code = vim.uv.fs_open(path, "wx", 438) -- 0666, the umask applies
  if not fd then return nil, code == "EEXIST" and exists(path) or ("cannot write " .. path .. " (" .. err .. ")") end
  local stat, stat_err = vim.uv.fs_fstat(fd)
  if not stat then
    vim.uv.fs_close(fd)
    return nil, tostring(stat_err)
  end
  return stat, fd
end

---Whether `path` leads to the file open as `fd`, when the numbers cannot say: a time nobody else uses is written
---through the descriptor and looked for under the name.
---@param path string
---@param fd integer
---@return boolean
local function leads_to(path, fd)
  -- a year between 2001 and 2002, in even seconds (FAT keeps no others)
  local stamp = 1000000000 + 2 * (vim.uv.hrtime() % 10000000)
  if not vim.uv.fs_futime(fd, stamp, stamp) then return false end
  local seen = vim.uv.fs_lstat(path)
  return seen ~= nil and seen.mtime.sec == stamp
end

---Removes the archive, unless the file there is no longer the one `reserve` made.
---@param path string
---@param mine uv.fs_stat.result
---@param fd integer The descriptor of `reserve`
local function remove_mine(path, mine, fd)
  local now = vim.uv.fs_lstat(path)
  if
    now
    and now.ino == mine.ino
    and now.dev == mine.dev
    and now.birthtime.sec == mine.birthtime.sec
    and now.birthtime.nsec == mine.birthtime.nsec
    -- Equal and exact numbers are proof; equal but rounded ones are not.
    -- math.abs: a number with its highest bit set (NTFS) arrives negative, and is rounded just the same
    and ((math.abs(now.ino) < EXACT_BELOW and math.abs(now.dev) < EXACT_BELOW) or leads_to(path, fd))
  then
    vim.uv.fs_unlink(path)
  end
end

---What is wrong with a downloaded archive, nil when it starts like one. A server that wants a login answers with a
---redirect to its sign-in page, a 200: the tool reports success, and the page would lie there as a .zip.
---@param path string
---@return string|nil
local function no_archive(path)
  local file = io.open(path, "rb")
  local head = file and file:read(512) or ""
  if file then file:close() end
  local magic = head:sub(1, 4)
  -- the header of a first entry, or the end record alone: the archive of a repository without files
  if magic == "PK\3\4" or magic == "PK\5\6" then return nil end
  if head == "" then return "the server sent nothing" end
  local text = head:gsub("^\239\187\191", ""):lower()
  if text:find("^%s*<!doctype html") or text:find("<html", 1, true) then
    return "the server sent a web page instead of an archive: the repository may need a login"
  end
  return "what the server sent is no .zip archive"
end

---@param cmd string[]
---@param uuid string
---@param repo_name string
---@param repo_url? string The repository's clone/web URL, for metrics logging
---@param repo_path? string Target directory of the clone; with it a successful git/gh clone fires `User ReposcopeCloned`
---@return nil
--- Asynchronous: `git clone` is a network operation that runs for seconds and,
--- on a large repository or a slow link, minutes. It used to go through the
--- blocking `safe_execute_shell`, freezing Neovim for the whole clone. Nothing
--- here consumed a return value -- the function only notifies and records
--- metrics -- so moving it behind a callback changes no caller.
---
--- The duration measurement still spans the real wall-clock time of the clone;
--- `start` is captured before the spawn and read in the callback.
function M.execute(cmd, uuid, repo_name, repo_url, repo_path)
  local start = hrtime()
  local logged_url = repo_url and redact(repo_url)
  local is_repository = cmd[1] == "git" or cmd[1] == "gh"
  -- Where the result lands: the repository directory, or the archive beside it for curl/wget.
  local target = repo_path and (is_repository and repo_path or repo_path .. ".zip")

  -- git and gh refuse a directory that holds something; curl and wget replace the archive without asking (wget
  -- empties it before the first byte arrives, also when the server then answers 404).
  local archive = not is_repository and target or nil
  local mine, fd
  if archive then
    mine, fd = reserve(archive)
    if not mine then return failure("[reposcope] Clone refused: " .. fd) end
  end

  -- Start and success are said outside dev mode too: a clone runs for seconds to
  -- minutes in the background, and without them nothing shows it started or finished.
  -- Toasts only (no :messages echo), a failure too: this runs right after the path prompt, and an
  -- echo under the answered prompt line would stop the editor at a hit-enter prompt.
  toast("[reposcope] Cloning " .. repo_name .. (target and (" into " .. target) or "") .. "...")

  safe_execute_shell_async(cmd, function(success, output)
    local duration = (hrtime() - start) / 1e6
    if success and archive then
      local wrong = no_archive(archive)
      if wrong then
        success, output = false, wrong
      end
    end
    if archive then
      -- What lies there after a failure is the torn or empty download, or the page that came instead.
      if not success then
        remove_mine(archive, mine, fd --[[@as integer]])
      end
      vim.uv.fs_close(fd --[[@as integer]])
    end

    if success then
      if metrics.record_metrics() then
        metrics.increase_success(uuid, repo_name, "clone", "clone_repo", duration, 200, logged_url)
      end
      toast("[reposcope] Repository cloned successfully" .. (target and (": " .. target) or ""))
      -- Soft integration point: gitsuite / terminal.nvim listen for this and pick the repo up.
      -- curl/wget only download an archive, so no repository exists there yet: no event.
      if repo_path and is_repository then
        vim.api.nvim_exec_autocmds("User", {
          pattern = "ReposcopeCloned",
          modeline = false,
          data = { path = repo_path, url = repo_url },
        })
      end
    else
      -- The address may carry a login; neither the screen nor the log on disk shows it.
      local reason = redact(((output or ""):gsub("%s+$", "")))
      if metrics.record_metrics() then
        metrics.increase_failed(uuid, repo_name, "clone", "clone_repo", duration, 500, reason, logged_url)
      end
      local line = summary(reason)
      if line == reason or reason == "" then
        failure("[reposcope] Clone failed: " .. line)
      else
        failure(
          "[reposcope] Clone failed: " .. line .. " (all of it: :Reposcope messages)",
          "[reposcope] Clone failed, the whole output:\n" .. reason
        )
      end
    end
  end)
end

return M
