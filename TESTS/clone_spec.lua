-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- TESTS/clone_spec.lua — the clone path: argv builders, the per-provider
-- managers, the shared info lookup and the shared executor.
--
-- No process is started. `controllers.clone_executor` is stubbed for the
-- manager blocks, and `utils.protection.safe_execute_shell_async` for the
-- executor block, so what is asserted is the exact argv that would have been
-- handed to the OS.

return function(H)
  ---------------------------------------------------------------------------
  -- Argv builders
  ---------------------------------------------------------------------------
  do
    local github = require("reposcope.providers.github.clone.clone_command")
    local url = "https://github.com/nvim-telescope/telescope.nvim.git"
    local out = "/tmp/clones/telescope.nvim"

    -- The point of returning a table rather than a shell string: a path
    -- with a space needs no quoting and behaves the same on cmd.exe and sh.
    local git = github.build_command("git", url, out)
    H.eq(git[1], "git", "the default tool is git")
    H.eq(git[2], "clone", "cloning")
    H.eq(git[3], url, "from the repository URL")
    H.eq(git[4], out, "into the target directory")
    H.eq(#git, 4, "and nothing else")

    H.eq(#github.build_command("", url, out), 4, "an unset clone type also means git")
    H.eq(github.build_command("anything-else", url, out)[1], "git", "as does an unrecognised one")

    local gh = github.build_command("gh", url, out)
    H.eq(table.concat(gh, " "), "gh repo clone " .. url .. " " .. out, "gh has its own subcommand")

    local curl = github.build_command("curl", url, out)
    H.eq(curl[1], "curl", "curl downloads an archive instead of cloning")
    H.eq(curl[2], "-L", "following redirects")
    -- Without --fail a 404 (a branch that does not exist) ends with exit 0, its error page is saved as
    -- <target>.zip, and the user is told the repository was cloned.
    H.eq(curl[3], "--fail", "failing on an HTTP error instead of saving the error page")
    H.eq(curl[4], "--max-time", "with a timeout")
    H.eq(curl[5], "300", "of 300s -- generous, because this is a whole repository")
    H.eq(curl[6], "-o", "written to a file")
    H.eq(curl[7], out .. ".zip", "named after the target directory")
    H.eq(
      curl[8],
      "https://github.com/nvim-telescope/telescope.nvim/archive/HEAD.zip",
      "from GitHub's own archive route, on the default branch when none is known"
    )

    -- The search API's html_url has no `.git`, and the default branch is not always `main`.
    H.eq(
      github.build_command("curl", "https://github.com/curl/curl", out, "master")[8],
      "https://github.com/curl/curl/archive/refs/heads/master.zip",
      "a bare html_url gets the archive route of the repository's own default branch"
    )

    local wget = github.build_command("wget", url, out)
    H.eq(wget[1], "wget", "wget does the same")
    H.eq(wget[2], "--timeout=300", "with its own timeout spelling")
    H.eq(wget[3], "-O", "writing to")
    H.eq(wget[4], out .. ".zip", "the same archive name")
    H.eq(wget[5], curl[8], "and the same URL")
  end

  do
    local gitlab = require("reposcope.providers.gitlab.clone.clone_command")
    local url = "https://gitlab.com/gitlab-org/gitlab-runner.git"
    local out = "/tmp/clones/gitlab-runner"

    H.eq(gitlab.build_command("git", url, out)[1], "git", "git clone is the default here too")
    -- gh is a GitHub CLI; asking for it on GitLab must not produce a `gh` argv.
    H.eq(gitlab.build_command("gh", url, out)[1], "git", "gh is not supported for GitLab and degrades to git")

    local curl = gitlab.build_command("curl", url, out)
    H.eq(
      curl[#curl],
      "https://gitlab.com/gitlab-org/gitlab-runner/-/archive/HEAD/gitlab-runner-HEAD.zip",
      "GitLab's archive route is /-/archive/<branch>/<repo>-<branch>.zip, HEAD when no branch is known"
    )
    H.eq(
      gitlab.build_command("curl", url, out, "master")[#curl],
      "https://gitlab.com/gitlab-org/gitlab-runner/-/archive/master/gitlab-runner-master.zip",
      "the repository's default branch, when known"
    )
    H.eq(curl[3], "--fail", "GitLab's curl fails on an HTTP error too")

    -- A nested group is part of the path, so the greedy owner match has to
    -- keep all of it.
    local nested = gitlab.build_command("curl", "https://gitlab.com/group/sub/proj.git", out)
    H.contains(nested[#nested], "https://gitlab.com/group/sub/proj/-/archive/", "a nested group survives the URL parse")

    -- A URL that does not look like gitlab.com still yields a usable name.
    local odd = gitlab.build_command("wget", "https://self.hosted/team/thing.git", out)
    H.contains(odd[#odd], "/thing/-/archive/HEAD/thing-HEAD.zip", "an unrecognised host still derives the project name")
  end

  do
    local codeberg = require("reposcope.providers.codeberg.clone.clone_command")
    local url = "https://codeberg.org/forgejo/forgejo.git"
    local out = "/tmp/clones/forgejo"

    H.eq(codeberg.build_command("git", url, out)[1], "git", "git clone is the default")
    H.eq(codeberg.build_command("gh", url, out)[1], "git", "gh is not supported for Codeberg either")

    local curl = codeberg.build_command("curl", url, out)
    H.eq(
      curl[#curl],
      "https://codeberg.org/forgejo/forgejo/archive/HEAD.zip",
      "Gitea's archive route is /<owner>/<repo>/archive/<branch>.zip, HEAD when no branch is known"
    )
    H.eq(
      codeberg.build_command("curl", url, out, "forgejo")[#curl],
      "https://codeberg.org/forgejo/forgejo/archive/forgejo.zip",
      "the repository's default branch, when known"
    )
    H.eq(curl[3], "--fail", "Codeberg's curl fails on an HTTP error too")
    H.eq(
      codeberg.build_command("wget", url, out)[#codeberg.build_command("wget", url, out)],
      curl[#curl],
      "same URL for wget"
    )
  end

  -- A branch name is data: Git allows `#` and `%` in it, which would end the address or start an escape.
  for name, url in pairs({
    github = "https://github.com/o/r/archive/refs/heads/fix%231/50%25.zip",
    gitlab = "https://gitlab.com/o/r/-/archive/fix%231/50%25/r-fix%231-50%25.zip",
    codeberg = "https://codeberg.org/o/r/archive/fix%231/50%25.zip",
  }) do
    local build = require("reposcope.providers." .. name .. ".clone.clone_command").build_command
    local argv = build("curl", require("reposcope.providers.urls").html(name) .. "/o/r.git", "/tmp/r", "fix#1/50%")
    H.eq(argv[#argv], url, name .. ": the branch is encoded in the archive address")
  end

  ---------------------------------------------------------------------------
  -- clone_info: what the managers clone
  ---------------------------------------------------------------------------
  do
    local function with_info(selected, fn)
      H.with_stubs(
        {
          ["reposcope.cache.repository_cache"] = { get_selected = function() return selected end },
        },
        { "reposcope.controllers.clone_info" },
        function() fn(require("reposcope.controllers.clone_info").get_clone_informations()) end
      )
    end

    with_info(nil, function(info) H.eq(info, nil, "no selection means nothing to clone") end)
    with_info(
      { html_url = "https://x/y.git" },
      function(info) H.eq(info, nil, "a repository without a name is refused") end
    )
    with_info({ name = "y" }, function(info) H.eq(info, nil, "a repository without a URL is refused") end)
    with_info(
      { name = "", html_url = "https://x/y.git" },
      function(info) H.eq(info, nil, "an empty name is refused") end
    )
    for _, name in ipairs({ "..", ".", "../../outside", "a/b", "a\\b", "a\nb" }) do
      with_info(
        { name = name, html_url = "https://x/y.git" },
        function(info) H.eq(info, nil, ("a name that leaves the clone directory is refused: %q"):format(name)) end
      )
    end
    with_info(
      { name = "y", html_url = "--upload-pack=x" },
      function(info) H.eq(info, nil, "a URL the tool would read as an option is refused") end
    )
    with_info({ name = "y", html_url = "" }, function(info) H.eq(info, nil, "an empty URL is refused") end)
    for _, url in ipairs({
      "ext::sh -c x",
      "file:///c/x",
      "\\\\host\\share\\y",
      "//host/share/y",
      "https:///y",
      "https://h/y z",
    }) do
      with_info({ name = "y", html_url = url }, function(info) H.eq(info, nil, "no web address: " .. url) end)
    end
    with_info({ name = "telescope.nvim", html_url = "https://github.com/t/telescope.nvim.git" }, function(info)
      H.eq(info.name, "telescope.nvim", "a complete selection yields the name")
      H.eq(info.url, "https://github.com/t/telescope.nvim.git", "and the URL")
      H.eq(info.branch, nil, "and no branch when the provider reported none")
      H.eq(info.label, "telescope.nvim", "named without an owner when there is none")
    end)
    with_info(
      { name = "curl", html_url = "https://github.com/curl/curl", default_branch = "master" },
      function(info) H.eq(info.branch, "master", "the default branch the search reported is carried along") end
    )
  end

  ---------------------------------------------------------------------------
  -- The managers
  ---------------------------------------------------------------------------
  local MANAGERS = {
    -- `suffix` is what the configured tool appends to the computed output
    -- directory: nothing for a real clone, `.zip` for an archive download.
    {
      name = "github",
      module = "reposcope.providers.github.clone.clone_manager",
      tool = "gh",
      head = "gh",
      suffix = "",
    },
    {
      name = "gitlab",
      module = "reposcope.providers.gitlab.clone.clone_manager",
      tool = "curl",
      head = "curl",
      suffix = ".zip",
    },
    {
      name = "codeberg",
      module = "reposcope.providers.codeberg.clone.clone_manager",
      tool = "git",
      head = "git",
      suffix = "",
    },
  }

  local dir, cleanup = H.fixture("clone")
  local ok_all, err_all = pcall(function()
    for _, m in ipairs(MANAGERS) do
      -- `isdir`, when given, stands in for vim.fn.isdirectory while the manager
      -- is loaded and run (it captures the function at require time).
      local function with_manager(fn, isdir)
        local env = {
          executed = {},
          mkdirs = {},
          notes = {},
          info = { name = "telescope.nvim", url = "https://github.com/t/telescope.nvim.git", branch = "master" },
        }
        H.with_stubs({
          ["reposcope.controllers.clone_info"] = {
            get_clone_informations = function() return env.info end,
          },
          ["reposcope.controllers.clone_executor"] = {
            execute = function(cmd, uuid, repo_name, repo_url)
              env.executed[#env.executed + 1] = { cmd = cmd, uuid = uuid, repo_name = repo_name, repo_url = repo_url }
            end,
          },
          ["reposcope.utils.protection"] = {
            safe_mkdir = function(path)
              env.mkdirs[#env.mkdirs + 1] = path
              return true
            end,
          },
          ["reposcope.utils.debug"] = {
            notify = function(msg) env.notes[#env.notes + 1] = msg end,
            is_dev_mode = function() return false end,
            debugf = function() end,
            options = { dev_mode = false },
          },
        }, { m.module }, function()
          local real_isdirectory = vim.fn.isdirectory
          if isdir then vim.fn.isdirectory = isdir end
          local config = require("reposcope.config")
          local saved = config.options.clone.type
          config.options.clone.type = m.tool

          local request_state = require("reposcope.state.requests_state")
          request_state.clear_all_requests()

          local ok, err = pcall(fn, require(m.module), env, request_state)

          config.options.clone.type = saved
          vim.fn.isdirectory = real_isdirectory
          request_state.clear_all_requests()
          if not ok then error(err, 0) end
        end)
      end

      -- Gating -------------------------------------------------------------
      with_manager(function(manager, env, request_state)
        manager.clone(dir, "unknown")
        H.eq(#env.executed, 0, m.name .. ": an unregistered UUID clones nothing")
        H.contains(env.notes[1], "UUID is not registered", "and says why")

        request_state.register_request("x")
        request_state.start_request("x")
        manager.clone(dir, "x")
        H.eq(#env.executed, 0, "an already-active UUID is skipped")
        H.contains(env.notes[2], "Already active", "and says why")
      end)

      -- The happy path -----------------------------------------------------
      with_manager(function(manager, env, request_state)
        request_state.register_request("y")
        manager.clone(dir, "y")

        H.eq(#env.executed, 1, m.name .. ": one clone is executed")
        H.eq(env.executed[1].cmd[1], m.head, "with the configured tool at the head of argv")
        H.eq(env.executed[1].repo_name, "telescope.nvim", "the repository name is passed for metrics")
        H.eq(env.executed[1].repo_url, "https://github.com/t/telescope.nvim.git", "as is the URL")
        if m.suffix == ".zip" then
          local cmd = env.executed[1].cmd
          H.contains(cmd[#cmd], "/master/", m.name .. ": the archive is the selected repository's default branch")
        end
        H.eq(env.executed[1].uuid, "y", "and the request UUID")
        H.has(env.executed[1].cmd, dir .. "/telescope.nvim" .. m.suffix, "the target is <dir>/<repo name>")
        H.falsy(request_state.is_registered("y"), "the request is closed once the clone has been handed off")
      end)

      -- What the caller names is cloned, not what is selected by now --------
      with_manager(function(manager, env, request_state)
        request_state.register_request("i")
        manager.clone(dir, "i", { name = "asked", url = "https://x/a/asked", branch = "main" })
        H.eq(env.executed[1].repo_name, "asked", m.name .. ": the repository of the question is cloned")
        H.eq(env.executed[1].repo_url, "https://x/a/asked", "from its URL")
        H.has(env.executed[1].cmd, dir .. "/asked" .. m.suffix, "into its directory")
      end)

      -- A trailing separator must not produce a doubled one ----------------
      with_manager(function(manager, env, request_state)
        request_state.register_request("z")
        manager.clone(dir .. "///", "z")
        H.has(
          env.executed[1].cmd,
          dir .. "/telescope.nvim" .. m.suffix,
          m.name .. ": trailing slashes are collapsed, not doubled"
        )
      end)

      -- Windows: a Tab-completed directory comes back with backslashes, and
      -- only `/` is stripped. Documented rather than pinned as a defect --
      -- the Win32 API accepts the mixed separator, so the clone still lands
      -- in the right place; the argv just looks like `E:\repos\/telescope.nvim`.
      -- The directory is declared to exist so the case runs on every OS.
      with_manager(function(manager, env, request_state)
        request_state.register_request("w")
        manager.clone("E:\\repos\\", "w")
        H.has(
          env.executed[1].cmd,
          "E:\\repos\\/telescope.nvim" .. m.suffix,
          m.name .. ": a trailing backslash is not collapsed"
        )
      end, function() return 1 end)

      -- Nothing to clone ---------------------------------------------------
      with_manager(function(manager, env, request_state)
        env.info = nil
        request_state.register_request("n")
        manager.clone(dir, "n")
        H.eq(#env.executed, 0, m.name .. ": with no selected repository nothing is executed")
        H.falsy(request_state.is_registered("n"), "and the request is closed rather than left active")
      end)

      -- A mistyped directory is rejected ----------------------------------
      -- `vim.fn.isdirectory()` answers with 0 or 1, and `0` is truthy in Lua:
      -- the guard compares with 1, or a missing directory went straight to
      -- `git clone` and the "Invalid path" branch was unreachable.
      with_manager(function(manager, env, request_state)
        request_state.register_request("bad")
        manager.clone(dir .. "/definitely-not-there", "bad")

        H.eq(#env.executed, 0, m.name .. ": a non-existent target directory starts no process")
        H.contains(table.concat(env.notes, "\n"), "Invalid path", "and says why")
        H.falsy(request_state.is_registered("bad"), "and the request is closed rather than left registered")
      end)

      -- `~` and `$VAR` typed at the prompt -----------------------------------
      -- isdirectory() expands neither: without the expansion `~/<dir>` was
      -- refused as "Invalid path" (and before that went to git as a literal `~`).
      with_manager(function(manager, env, request_state)
        local home, base = vim.fs.dirname(dir), vim.fs.basename(dir)
        -- os_homedir() reads HOME, and USERPROFILE on Windows.
        local saved_home, saved_profile = vim.env.HOME, vim.env.USERPROFILE
        local saved_var = vim.env.REPOSCOPE_CLONE_SPEC_DIR
        vim.env.HOME = home
        vim.env.USERPROFILE = home
        vim.env.REPOSCOPE_CLONE_SPEC_DIR = dir
        local ok, err = pcall(function()
          request_state.register_request("tilde")
          manager.clone("~/" .. base, "tilde")
          request_state.register_request("var")
          manager.clone("$REPOSCOPE_CLONE_SPEC_DIR", "var")
        end)
        vim.env.HOME = saved_home
        vim.env.USERPROFILE = saved_profile
        vim.env.REPOSCOPE_CLONE_SPEC_DIR = saved_var
        if not ok then error(err, 0) end

        H.eq(#env.executed, 2, m.name .. ": a `~` or `$VAR` path is expanded, not refused")
        H.has(env.executed[1].cmd, home .. "/" .. base .. "/telescope.nvim" .. m.suffix, "`~` is the home directory")
        H.has(env.executed[2].cmd, dir .. "/telescope.nvim" .. m.suffix, "and `$VAR` the variable's value")
      end)

      -- The target directory is left to the tool: git/gh create it (and refuse
      -- a non-empty one), curl/wget write <target>.zip next to it.
      with_manager(function(manager, env, request_state)
        request_state.register_request("ok")
        manager.clone(dir, "ok")
        H.eq(#env.executed, 1, m.name .. ": an existing directory is cloned into")
        H.eq(#env.mkdirs, 0, "and no target directory is created up front")
      end)
    end
  end)
  cleanup()
  if not ok_all then error(err_all, 0) end

  ---------------------------------------------------------------------------
  -- The executor
  ---------------------------------------------------------------------------
  do
    ---@param content string|nil what a download (`-o`/`-O <file>`) writes into its file
    local function with_executor(success, output, fn, content)
      -- `notes` are failure() calls (a toast, the whole text in the history) and dev-mode-gated notify() calls (only
      -- level >= WARN reach the user outside dev mode), tagged with which of the two it was; `toasts` are info() and toast() calls, shown
      -- always, each tagged with which of the two it was (toast() never echoes).
      local env = { spawned = {}, metrics = {}, notes = {}, toasts = {} }
      H.with_stubs(
        {
          ["reposcope.utils.protection"] = {
            safe_execute_shell_async = function(cmd, on_done)
              env.spawned[#env.spawned + 1] = cmd
              if content then
                local file = assert(io.open(cmd[3], "wb"))
                file:write(content)
                file:close()
              end
              on_done(success, output)
              return { stop = function() end }
            end,
          },
          ["reposcope.utils.metrics"] = {
            record_metrics = function() return true end,
            increase_success = function(_uuid, _name, source, context, _duration, status, url)
              env.metrics[#env.metrics + 1] =
                { kind = "success", source = source, context = context, status = status, url = url }
            end,
            increase_failed = function(_uuid, _name, source, _context, _duration, status, err, url)
              env.metrics[#env.metrics + 1] =
                { kind = "failed", source = source, status = status, err = err, url = url }
            end,
          },
          ["reposcope.utils.debug"] = {
            notify = function(msg) env.notes[#env.notes + 1] = "notify: " .. msg end,
            failure = function(msg, details)
              env.notes[#env.notes + 1] = "failure: " .. msg
              env.details = details
            end,
            info = function(msg) env.toasts[#env.toasts + 1] = "info: " .. msg end,
            toast = function(msg) env.toasts[#env.toasts + 1] = "toast: " .. msg end,
            is_dev_mode = function() return false end,
            debugf = function() end,
            options = { dev_mode = false },
          },
        },
        { "reposcope.controllers.clone_executor" },
        function() fn(require("reposcope.controllers.clone_executor"), env) end
      )
    end

    with_executor(true, "", function(executor, env)
      executor.execute({ "git", "clone", "https://x/y.git", "/tmp/y" }, "uuid", "y", "https://x/y.git", "/tmp/y")
      H.eq(env.spawned[1][1], "git", "the argv reaches the async runner unchanged")
      H.eq(#env.spawned[1], 4, "with all four elements")
      H.eq(env.metrics[1].kind, "success", "a successful clone is recorded as one")
      H.eq(env.metrics[1].source, "clone", "tagged as a clone")
      H.eq(env.metrics[1].context, "clone_repo", "in the clone context")
      H.eq(env.metrics[1].status, 200, "with a synthetic 200 -- there is no HTTP status here")
      -- Outside dev mode too: a clone runs in the background for seconds to
      -- minutes, and these two toasts are all that shows it started and ended.
      H.contains(env.toasts[1], "Cloning y into /tmp/y", "the start is said outside dev mode, with the target")
      H.contains(env.toasts[2], "cloned successfully: /tmp/y", "and so is the success")
      -- Neither echoes: the clone starts right after the path prompt, and an echo
      -- stacked under the answered prompt line stops the editor at a hit-enter
      -- prompt (reposcope's notify_messages defaults to true).
      H.contains(env.toasts[1], "toast: ", "the start is a toast only, kept out of :messages")
      H.contains(env.toasts[2], "toast: ", "and so is the success")
    end)

    with_executor(false, "fatal: repository not found", function(executor, env)
      executor.execute({ "git", "clone", "https://x/missing.git", "/tmp/m" }, "uuid", "m", "https://x/missing.git")
      H.eq(env.metrics[1].kind, "failed", "a failed clone is recorded as one")
      H.eq(env.metrics[1].status, 500, "with a synthetic 500")
      H.eq(env.metrics[1].err, "fatal: repository not found", "carrying git's own message")
      H.eq(
        env.notes[1],
        "failure: [reposcope] Clone failed: fatal: repository not found",
        "which the user also sees, as a toast: notify() echoes and stops at a hit-enter prompt"
      )
      H.eq(env.details, nil, "one line is all there is")
    end)

    -- What git and the archive tools really write: the toast has the line that says why, the history every line.
    for _, case in ipairs({
      {
        "Cloning into '/tmp/m'...\nremote: Repository not found.\nfatal: repository 'https://x/m.git/' not found",
        "fatal: repository 'https://x/m.git/' not found",
      },
      { "Cloning into '/tmp/m'...\nKeine Rechte\nBitte prüfen", "Keine Rechte" },
      {
        "  % Total    % Received % Xferd\n  Dload  Upload\ncurl: (22) The requested URL returned error: 404",
        "curl: (22) The requested URL returned error: 404",
      },
      {
        "--2026-01-01 10:00:00--  https://x/m.zip\nResolving x (x)... ::1\nConnecting to x (x)|::1|:443... connected.\n"
          .. "HTTP request sent, awaiting response... 404 Not Found\n2026-01-01 10:00:00 ERROR 404: Not Found.",
        "ERROR 404: Not Found.",
      },
      {
        "--2026-01-01 10:00:00--  https://x/m.zip\nConnecting to x (x)|::1|:443... failed: Connection refused.",
        "failed: Connection refused.",
      },
    }) do
      with_executor(false, case[1], function(executor, env)
        executor.execute({ "git", "clone", "u", "/tmp/m" }, "uuid", "m", "u", "/tmp/m")
        H.contains(env.notes[1], "Clone failed: " .. case[2] .. " (", "the toast says why")
        H.contains(env.notes[1], ":Reposcope messages", "and where the rest is")
        H.falsy(env.notes[1]:find("\n", 1, true), "in one line")
        H.contains(env.details, case[1], "nothing of the output is lost")
      end)
    end

    -- An address in the output, or the repository's own, may hold a login or the signature of a download.
    with_executor(
      false,
      "Cloning into 'm'...\n"
        .. "warning: redirecting to https://user:p@ss-secret@x/m.git/\n"
        .. "Location: https://cdn.x/m.zip?token=secret&x=1 [following]\n"
        .. "fatal: Authentication failed for 'https://secret@x/m.git/'",
      function(executor, env)
        executor.execute({ "git", "clone", "u", "/tmp/m" }, "uuid", "m", "https://me:secret@x/m.git", "/tmp/m")
        local told = table.concat({ env.notes[1], env.details, env.metrics[1].err, env.metrics[1].url }, "\n")
        H.falsy(told:find("secret", 1, true), "neither the toast, the history nor the log on disk shows it: " .. told)
        H.contains(env.notes[1], "fatal: Authentication failed for 'https://x/m.git/'", "the place is still named")
        H.contains(env.details, "https://cdn.x/m.zip?...", "also of a redirect")
      end
    )
    with_executor(true, "", function(executor, env)
      executor.execute({ "git", "clone", "u", "/tmp/m" }, "uuid", "m", "https://me:secret@x/m.git", "/tmp/m")
      H.eq(env.metrics[1].url, "https://x/m.git", "the log of a success has no login either")
    end)

    -- A failure with no output at all still produces a readable message.
    with_executor(false, nil, function(executor, env)
      executor.execute({ "git", "clone" }, "uuid", "m")
      H.contains(table.concat(env.notes, "\n"), "unknown error", "an empty failure still reads as a sentence")
    end)

    -- The cross-plugin event: fired once per successful git clone, with path and url.
    do
      local seen = {}
      local id = vim.api.nvim_create_autocmd("User", {
        pattern = "ReposcopeCloned",
        callback = function(a) seen[#seen + 1] = a.data end,
      })
      with_executor(
        true,
        "",
        function(executor)
          executor.execute({ "git", "clone", "https://x/y.git", "/tmp/y" }, "uuid", "y", "https://x/y.git", "/tmp/y")
        end
      )
      H.eq(#seen, 1, "a successful clone fires User ReposcopeCloned once")
      H.eq(seen[1] and seen[1].path, "/tmp/y", "with the repository path")
      H.eq(seen[1] and seen[1].url, "https://x/y.git", "and the URL")
      with_executor(
        false,
        "fatal",
        function(executor) executor.execute({ "git", "clone", "u", "/tmp/m" }, "uuid", "m", "u", "/tmp/m") end
      )
      H.eq(#seen, 1, "a failed clone fires nothing")
      local download_dir, remove = H.fixture("clone")
      local target = download_dir .. "/z"
      with_executor(true, "", function(executor, env)
        executor.execute({ "curl", "-o", target .. ".zip", "u" }, "uuid", "z", "u", target)
        H.contains(env.toasts[2], "cloned successfully: " .. target .. ".zip", "an archive download names the archive")
      end, "PK\3\4...")
      remove()
      H.eq(#seen, 1, "an archive download is no repository: no event")
      vim.api.nvim_del_autocmd(id)
    end

    -- An archive download must not cost the user a file: curl and wget replace what is there.
    do
      local archive_dir, remove = H.fixture("clone")
      local target = archive_dir .. "/z"
      local ok, err = pcall(function()
        vim.fn.writefile({ "mine" }, target .. ".zip")
        with_executor(false, "404", function(executor, env)
          executor.execute({ "wget", "-O", target .. ".zip", "u" }, "uuid", "z", "u", target)
          H.eq(#env.spawned, 0, "an archive that exists is not downloaded over")
          H.contains(table.concat(env.notes, "\n"), "already exists", "and the user is told")
          H.falsy(table.concat(env.notes, "\n"):find("empty", 1, true), "and not that it is empty")
          H.eq(H.read(target .. ".zip"), "mine", "it keeps its content")
        end)

        -- An empty one was left by a killed Neovim, or belongs to a download that has just begun elsewhere.
        vim.fn.writefile({}, target .. ".zip")
        with_executor(false, "404", function(executor, env)
          executor.execute({ "curl", "-o", target .. ".zip", "u" }, "uuid", "z", "u", target)
          local said = table.concat(env.notes, "\n")
          H.eq(#env.spawned, 0, "an empty archive is not downloaded over either")
          H.contains(said, target .. ".zip already exists and is empty", "the user is told which file it is")
          H.contains(said, "interrupted download", "where it probably comes from")
          H.contains(said, "delete this file", "and what to do")
          H.ok(vim.uv.fs_stat(target .. ".zip"), "it is not removed")
        end)

        -- wget leaves an empty file behind a 404, curl a torn one behind a lost connection.
        local function download(success, content)
          vim.fn.delete(target .. ".zip")
          local got
          with_executor(success, "404", function(executor, env)
            executor.execute({ "wget", "-O", target .. ".zip", "u" }, "uuid", "z", "u", target)
            got = env
          end, content)
          got.said = table.concat(got.notes, "\n")
          got.left = vim.uv.fs_stat(target .. ".zip") ~= nil
          return got
        end
        H.falsy(download(false, "").left, "a failed download leaves no broken archive")
        H.falsy(download(false).left, "nor an empty file when nothing was written at all")

        -- A server that wants a login redirects to its sign-in page, a 200: the tool reports success.
        for _, page in ipairs({ "<!DOCTYPE html>\n<html>", "\239\187\191\n <!doctype HTML>", "<html lang='en'>" }) do
          local env = download(true, page)
          H.contains(env.said, "a web page instead of an archive", "a web page is no archive")
          H.falsy(env.left, "and does not stay as a .zip")
          H.eq(#env.toasts, 1, "nothing says that the clone succeeded")
          H.eq(env.metrics[1].kind, "failed", "the metrics know as well")
        end
        H.contains(download(true, '{"message":"no"}').said, "no .zip archive", "another answer is not called a page")
        H.contains(download(true, "").said, "sent nothing", "an empty answer is told as one")
        for _, zip in ipairs({ "PK\3\4rest", "PK\5\6" .. ("\0"):rep(18) }) do
          local env = download(true, zip)
          H.ok(env.left, "an archive stays, the empty one of a repository without files too")
          H.eq(#env.notes, 0, "without a complaint")
        end

        -- While the download runs the file is replaced by one of the user's: that one is not ours to remove.
        vim.fn.delete(target .. ".zip")
        with_executor(false, "404", function()
          package.loaded["reposcope.controllers.clone_executor"] = nil
          package.loaded["reposcope.utils.protection"].safe_execute_shell_async = function(_, on_done)
            vim.fn.writefile({ "mine" }, target .. ".new")
            -- ours is moved aside first: Windows does not rename over a file that is open
            assert(vim.uv.fs_rename(target .. ".zip", target .. ".aside"))
            assert(vim.uv.fs_rename(target .. ".new", target .. ".zip"))
            vim.fn.delete(target .. ".aside")
            on_done(false, "404")
          end
          require("reposcope.controllers.clone_executor").execute(
            { "wget", "-O", target .. ".zip", "u" },
            "uuid",
            "z",
            "u",
            target
          )
          H.eq(H.read(target .. ".zip"), "mine", "a file put there meanwhile survives a failed download")
        end)

        -- Device and file numbers above 2^53 are rounded in Lua, so another file can answer the same ones (and on
        -- Windows the same creation time, when it takes over a name just freed): that alone is no reason to remove it.
        -- negative: a number with its highest bit set (NTFS)
        for _, number in ipairs({ 2 ^ 55, -(2 ^ 55) }) do
          vim.fn.delete(target .. ".zip")
          local real_lstat, real_fstat = vim.uv.fs_lstat, vim.uv.fs_fstat
          ---@param real function
          local function alike(real)
            return function(...)
              local st = real(...)
              if st then
                -- a small device in the negative round: only the file number itself is in question there
                st.ino, st.dev, st.birthtime = number, number < 0 and 1 or 2 ^ 54, { sec = 1, nsec = 0 }
              end
              return st
            end
          end
          vim.uv.fs_lstat, vim.uv.fs_fstat = alike(real_lstat), alike(real_fstat)
          local ran, failed = pcall(function()
            H.falsy(download(false, "half").left, "a failed download is still removed when the numbers are large")
            vim.fn.delete(target .. ".zip")
            with_executor(false, "404", function()
              package.loaded["reposcope.controllers.clone_executor"] = nil
              package.loaded["reposcope.utils.protection"].safe_execute_shell_async = function(_, on_done)
                vim.fn.writefile({ "mine" }, target .. ".new")
                -- ours is moved aside first: Windows does not rename over a file that is open
                assert(vim.uv.fs_rename(target .. ".zip", target .. ".aside"))
                assert(vim.uv.fs_rename(target .. ".new", target .. ".zip"))
                vim.fn.delete(target .. ".aside")
                on_done(false, "404")
              end
              require("reposcope.controllers.clone_executor").execute(
                { "wget", "-O", target .. ".zip", "u" },
                "uuid",
                "z",
                "u",
                target
              )
              H.eq(H.read(target .. ".zip"), "mine", "a file whose rounded numbers read as ours survives")
            end)
          end)
          vim.uv.fs_lstat, vim.uv.fs_fstat = real_lstat, real_fstat
          if not ran then error(failed, 0) end
        end

        with_executor(true, "", function(executor, env)
          executor.execute({ "curl", "-o", archive_dir .. "/no/z.zip", "u" }, "uuid", "z", "u", archive_dir .. "/no/z")
          H.eq(#env.spawned, 0, "nothing is downloaded where no file can be made")
          H.contains(env.notes[1], "cannot write", "and the user is told")
        end)
      end)
      remove()
      if not ok then error(err, 0) end
    end
  end
end
