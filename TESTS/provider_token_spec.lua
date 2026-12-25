-- TESTS/provider_token_spec.lua -- a token never leaves for an address the user did not approve.
--
-- The real http_client and the real request tools run here; only the process start (`spawn_capture`) is replaced, so
-- "sent" means what curl, wget or gh would have been given: argv, stdin (curl's config) and environment. All tokens
-- are made up. Every "not sent" stands beside a "sent" for the same code path, so it cannot hold by accident.

return function(H)
  local urls = require("reposcope.providers.urls")
  local config = require("reposcope.config")

  local TOKENS = { github = "gho_invented", gitlab = "glpat_invented", codeberg = "cb_invented" }
  local PUBLIC_API = {
    github = "https://api.github.com/x",
    gitlab = "https://gitlab.com/api/v4/x",
    codeberg = "https://codeberg.org/api/v1/x",
  }
  local OWN = "https://git.example.org"

  ---Runs `fn(send, notes)` with a fresh configuration. `send(url)` makes one request and answers everything the
  ---started process was given as one string, its argv, and the callback's error.
  ---`answer` is what the program ends with (default: success).
  local function with(opts, env, fn, answer)
    local spawned, notes = {}, {}
    for name, value in pairs(env or {}) do
      vim.env[name] = value
    end
    local ok, err = pcall(H.with_stubs, {
      ["lib.nvim.cross.uv.spawn_capture"] = function(argv, spawn_opts, on_done)
        spawned[#spawned + 1] = { argv = argv, opts = spawn_opts }
        on_done(answer or { ok = true, code = 0, stdout = "{}", stderr = "", timed_out = false })
      end,
      -- Only what reposcope adds to the environment is of interest, not the machine's own.
      ["reposcope.utils.spawn_env"] = { array = function(vars) return { vim.inspect(vars or {}) } end },
      ["reposcope.utils.checks"] = { ensure_request_tool = function() return true end },
      ["reposcope.utils.debug"] = {
        notify = function(msg, level) notes[#notes + 1] = { msg = msg, level = level } end,
        is_dev_mode = function() return false end,
      },
    }, {
      "reposcope.network.request_tools.gh",
      "reposcope.network.request_tools.curl",
      "reposcope.network.request_tools.wget",
      "reposcope.network.clients.http_client",
      "reposcope.network.clients.api_client",
    }, function()
      config.setup(vim.tbl_extend("force", {
        request_tool = "curl",
        github_token = TOKENS.github,
        gitlab_token = TOKENS.gitlab,
        codeberg_token = TOKENS.codeberg,
      }, opts))
      local client = require("reposcope.network.clients.http_client")
      fn(function(url)
        local before, failure = #spawned, nil
        client.request("GET", url, function(_, e) failure = e end, nil, nil, "spec")
        local call = spawned[before + 1]
        if not call then return nil, nil, failure end
        return table.concat(call.argv, "\n") .. "\n" .. (call.opts.stdin or "") .. table.concat(call.opts.env, "\n"),
          call.argv,
          failure
      end, notes, spawned)
    end)
    for name in pairs(env or {}) do
      vim.env[name] = nil
    end
    config.setup({})
    if not ok then error(err, 0) end
  end

  local function lacks_every_token(given, label)
    for provider, token in pairs(TOKENS) do
      H.excludes(given, token, label .. ": the " .. provider .. " token is not in it")
    end
  end

  for _, name in ipairs(urls.NAMES) do
    local token = TOKENS[name]

    -- The public host: as before
    with({ provider = name }, nil, function(send)
      H.contains(send(PUBLIC_API[name]), token, name .. ": the public host gets its token")
      lacks_every_token(send("https://elsewhere.example/x"), name .. ", a host that is not the provider's")
      lacks_every_token(
        send(PUBLIC_API[name]:gsub("/x$", ".evil.example/x"):gsub("/api/v%d", "")),
        name .. ", lookalike"
      )
    end)

    -- Another address, by option and by environment: nothing goes along
    for _, tool in ipairs({ "gh", "curl", "wget" }) do
      with({ provider = name, request_tool = tool, providers = { [name] = { base_url = OWN } } }, nil, function(send)
        local given, argv = send(urls.api(name) .. "/x")
        H.contains(given, OWN .. "/api/", name .. "/" .. tool .. ": the request goes to the own instance")
        lacks_every_token(given, name .. "/" .. tool .. ", own instance")
        H.ok(argv[1] ~= "gh", name .. "/" .. tool .. ": gh, which attaches its own login, is not started")
      end)
    end

    local env = { ["REPOSCOPE_" .. name:upper() .. "_BASE_URL"] = OWN }
    with({ provider = name }, env, function(send)
      local given = send(urls.api(name) .. "/x")
      H.contains(given, OWN, name .. ": the environment moves the provider")
      lacks_every_token(given, name .. ", address from the environment")
    end)
    -- send_token approves the address beside it in setup(), not one that comes from elsewhere.
    with(
      { provider = name, providers = { [name] = { send_token = true } } },
      env,
      function(send)
        lacks_every_token(send(urls.api(name) .. "/x"), name .. ", send_token with an address from the environment")
      end
    )

    -- Approved: exactly this provider's token, on stdin and not in argv
    local approved = { provider = name, providers = { [name] = { base_url = OWN, send_token = true } } }
    with(approved, nil, function(send)
      local given, argv = send(urls.api(name) .. "/x")
      H.contains(given, token, name .. ": send_token sends the token to the own instance")
      H.excludes(table.concat(argv, "\n"), token, name .. ": and keeps it out of argv")
      H.has(argv, "--no-location", name .. ": a redirect is not followed with a token, whatever ~/.curlrc says")
      lacks_every_token(send(PUBLIC_API[name]), name .. ", the public host once the provider has moved")
      lacks_every_token(send(OWN .. ".evil.example/x"), name .. ", a host that only starts like the approved one")
      lacks_every_token(send(OWN .. ":8443/x"), name .. ", another port of the approved host")
    end)

    -- Approved, but without TLS: the token stays, the request still goes out
    for _, plain in ipairs({ "http://git.example.org", "http://127.0.0.1:8080" }) do
      approved.providers[name].base_url = plain
      with(approved, nil, function(send)
        local given = send(urls.api(name) .. "/x")
        H.contains(given, plain, name .. ": " .. plain .. " is asked")
        lacks_every_token(given, name .. ", " .. plain)
      end)
    end

    -- Unusable: no request at all, neither to the instance nor to the public host
    with({ provider = name, providers = { [name] = { base_url = "ftp://git.example.org" } } }, nil, function(send)
      local given, _, err = send(urls.api(name) .. "/x")
      H.eq(given, nil, name .. ": an unusable base_url starts no process")
      H.contains(err, "providers." .. name .. ".base_url", name .. ": and the failure names the option")
    end)
  end

  -- A failure says nothing about the token ------------------------------------------
  -- The error that reaches the user, the debug lines and the request log, with every tool and every way to fail.
  local logfile = vim.fs.normalize(vim.fn.tempname()) .. "-request_log.json"
  local get_option = config.get_option
  config.get_option = function(key) return key == "logfile_path" and logfile or get_option(key) end
  local failures = {
    { ok = false, code = 22, stdout = "", stderr = "", timed_out = false },
    { ok = false, code = -1, stdout = "", stderr = "", timed_out = true },
    { ok = true, code = 0, signal = 9, stdout = "", stderr = "", timed_out = false },
    { ok = true, code = 0, stdout = '{"message":"Bad credentials"}\n401', stderr = "", timed_out = false },
  }
  for _, name in ipairs(urls.NAMES) do
    for _, tool in ipairs({ "gh", "curl", "wget" }) do
      for i, answer in ipairs(failures) do
        local opts = { provider = name, request_tool = tool, metrics = true }
        with(opts, nil, function(send, notes, spawned)
          local _, _, err = send(PUBLIC_API[name])
          H.eq(#spawned, 1, name .. "/" .. tool .. ": asked once")
          local label = ("%s/%s, failure %d"):format(name, tool, i)
          -- Only curl asks for the status; the last answer is a success to the other two.
          if i < 4 or spawned[1].argv[1] == "curl" then H.eq(type(err), "string", label .. ": an error arrives") end
          lacks_every_token(tostring(err), label .. ", the error")
          H.ok(#notes > 0, label .. ": there are debug lines to look at")
          lacks_every_token(vim.inspect(notes), label .. ", the debug lines")
        end, answer)
      end
    end
  end
  config.get_option = get_option
  -- Written behind vim.schedule, one entry per request; none may be missing.
  local logged, entries = "", 0
  local requests = #urls.NAMES * 3 * #failures
  vim.wait(10000, function()
    logged = vim.uv.fs_stat(logfile) and H.read(logfile) or ""
    local decoded, log = pcall(vim.json.decode, logged)
    entries = decoded and vim.tbl_count(log) or 0
    return entries >= requests
  end)
  H.eq(entries, requests, "every request is in the log")
  H.contains(logged, "gitlab.com", "the failed requests were logged")
  lacks_every_token(logged, "the request log")

  -- `gh` is still used, with its token, where nothing was moved ---------------------
  with({ request_tool = "gh" }, nil, function(send)
    local given, argv = send("https://api.github.com/repos/o/r")
    H.eq(argv[1], "gh", "gh stays the tool of the public host")
    H.eq(argv[3], "/repos/o/r", "asked by path")
    H.contains(given, TOKENS.github, "with the configured token")
  end)
  with({ request_tool = "gh", providers = { github = { base_url = OWN } } }, nil, function(send, notes)
    send(urls.api("github") .. "/a")
    send(urls.api("github") .. "/b")
    H.eq(#notes, 3, "gh's replacement is said once (the other two notes are curl's debug lines)")
    H.contains(notes[1].msg, "'gh' is not used", "and says what happened")
  end)

  -- Clone: gh would bring its login along -------------------------------------------
  with({ providers = { github = { base_url = OWN } } }, nil, function()
    local build = require("reposcope.providers.github.clone.clone_command").build_command
    H.eq(build("gh", OWN .. "/o/r", "/tmp/r")[1], "git", "git clones from an own instance, not gh")
    config.setup({})
    H.eq(build("gh", "https://github.com/o/r", "/tmp/r")[1], "gh", "gh still clones from github.com")
  end)
end
