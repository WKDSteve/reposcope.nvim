-- The real curl and the real wget against a server of our own (`fake-forge` of `sheets.apps` in .testing.lua, a small
-- HTTP server on 127.0.0.1), reached through `providers.<name>.base_url`: what the stand-ins of
-- reposcope-request-tools cannot show is that the programs accept these arguments, that their answers fill the UI, and
-- which headers really leave the machine. `gh` is left out: it cannot be pointed at a plain local server.
-- No `feature`: a CI machine without wget reports the skip instead of failing (docs/SHEETS.md of testing.nvim).
-- The token is made up.

---Opens the UI, searches for `query` and waits for `count` results.
local function search(steps, query, count, note)
  local function add(step) steps[#steps + 1] = step end
  add({ keys = ":Reposcope start<CR>", note = note })
  add({ wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] })
  add({ input = query })
  add({ wait = ([[_G.typed("keywords", %q)]]):format(query) })
  add({ input = "<CR>" })
  -- The results of a search before this one are still in the list: the request of this one is what counts.
  add({ wait = ([[#_G.got("=%s") == 1]]):format(query), timeout = 15000, note = "the search reached the server" })
  add({
    wait = ([[#_G.list() == %d and _G.list()[1] ~= ""]]):format(count),
    timeout = 15000,
    note = "the list is filled",
  })
end

---Closes the UI and starts over with these options.
local function again(steps, opts, note)
  local function add(step) steps[#steps + 1] = step end
  add({ input = "<Esc>" })
  add({ wait = [[vim.fn.mode() == "n"]] })
  add({ keys = "<Esc>", note = "close the UI" })
  add({ wait = [[_G.rbuf("list") == nil or #vim.fn.win_findbuf(_G.rbuf("list")) == 0]] })
  add({
    lua = [[require("reposcope.cache.readme_cache").clear_all()
    require("reposcope.state.ui.prompt_state").set_field_text("keywords", "")
    _G.setup(_G.own(]] .. opts .. [[))]],
    note = note,
  })
end

local steps = {
  {
    lua = [[_G.real_request_tools = true
    dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    _G.link = vim.env.TESTING_APP_LINK

    -- No proxy and no settings of this machine, but a ~/.curlrc that follows redirects: a user may have one.
    for _, name in ipairs({ "http_proxy", "HTTP_PROXY", "all_proxy", "ALL_PROXY" }) do vim.env[name] = nil end
    vim.env.HOME, vim.env.CURL_HOME = _G.cache_home, _G.cache_home
    vim.fn.writefile({ "location" }, _G.cache_home .. "/.curlrc")

    ---Every request the server got so far, narrowed to paths holding `part` (plain).
    function _G.got(part)
      local path = vim.env.TESTING_APP_TEMP .. "/requests.jsonl"
      if not vim.uv.fs_stat(path) then return {} end
      local found = {}
      for _, line in ipairs(vim.fn.readfile(path)) do
        local request = vim.json.decode(line)
        if request.path:find(part, 1, true) then found[#found + 1] = request end
      end
      return found
    end

    ---The program that made the last request for `part`, by its User-Agent ("curl", "Wget").
    function _G.client(part)
      local all = _G.got(part)
      return #all > 0 and (all[#all].headers["user-agent"] or ""):match("^%a+") or nil
    end

    ---How many requests carried a credential.
    function _G.credentials()
      local n = 0
      for _, request in ipairs(_G.got("")) do
        if request.headers["private-token"] or request.headers["authorization"] then n = n + 1 end
      end
      return n
    end

    ---Options that put both providers on the server, with a token and its approval: the address is http.
    function _G.own(opts)
      local at = { base_url = _G.link, send_token = true }
      return vim.tbl_extend("force", {
        readme_precache_count = 0,
        gitlab_token = "glpat_invented",
        github_token = "gho_invented",
        providers = { gitlab = at, github = at },
      }, opts)
    end
    _G.setup(_G.own({ provider = "gitlab", request_tool = "curl" }))]],
    note = "both providers on the local server; request_tool = curl",
  },
}

search(steps, "lamp", 2, "a GitLab search through the real curl")
local function add(step) steps[#steps + 1] = step end
add({ expect = [[_G.has(_G.list()[1], "own/lantern: A lamp")]] })
add({ expect = [[_G.client("/api/v4/projects?search=lamp") == "curl"]], note = "curl asked the server" })
add({
  wait = [[_G.preview():find("The raw file.", 1, true) ~= nil]],
  timeout = 15000,
  note = "curl fetched the raw README",
})
add({ input = "<Down>", note = "to ember, which has no raw README" })
add({
  wait = [[_G.preview():find("From the API.", 1, true) ~= nil]],
  timeout = 15000,
  note = "curl reports the 404, the README comes from the API",
})
add({ expect = [[_G.client("/own/ember/-/raw/") == "curl" and _G.client("/projects/own%2Fember/") == "curl"]] })
add({
  expect = [[_G.has(require("reposcope.cache.readme_cache").get_file("own", "ember"), "From the API.")]],
  note = "and only that README is in the cache, not the 404 page",
})
add({
  lua = [[require("reposcope.providers.gitlab.repositories.repository_fetcher").fetch_repositories("limit",
    function() end, function() _G.refused = true end)]],
  note = "a search the server refuses with 403",
})
add({ wait = [[_G.refused and _G.noted("HTTP 403: Rate limit exceeded")]], timeout = 15000, note = "says why" })

again(steps, [[{ provider = "gitlab", request_tool = "wget" }]], "request_tool = wget")
search(steps, "warm", 2, "the same through the real wget")
add({ expect = [[_G.client("/api/v4/projects?search=warm") == "Wget"]], note = "wget asked the server" })
add({ wait = [[_G.preview():find("The raw file.", 1, true) ~= nil]], timeout = 15000, note = "and the raw README" })
add({ input = "<Down>", note = "to ember, which has no raw README" })
add({
  wait = [[_G.preview():find("From the API.", 1, true) ~= nil]],
  timeout = 15000,
  note = "wget fails on the 404, the README comes from the API",
})
add({
  expect = [[_G.client("/own/ember/-/raw/") == "Wget" and _G.client("/projects/own%2Fember/") == "Wget"
    and _G.client("/own/lantern/-/raw/") == "Wget"]],
})

again(steps, [[{ provider = "github", request_tool = "gh" }]], "GitHub on the own server, request_tool = gh")
search(steps, "torch", 1, "a GitHub Enterprise search")
add({ expect = [[_G.has(_G.list()[1], "corp/torch: On Enterprise")]] })
add({ expect = [[_G.client("/api/v3/search/repositories?q=torch") == "curl"]], note = "curl asked, not gh" })
add({
  wait = [[_G.preview():find("From Enterprise.", 1, true) ~= nil]],
  timeout = 15000,
  note = "the README comes from the API",
})

add({
  expect = [[#_G.got("") >= 8 and _G.credentials() == 0]],
  note = "no request carried a token: send_token does not count for an http address",
})
add({
  lua = [[require("reposcope.network.request_tools.curl").request("GET", _G.link .. "/moved",
    function(body, err) _G.moved = { body = body, err = err } end, { ["PRIVATE-TOKEN"] = "glpat_invented" })]],
  note = "curl itself, handed a token, on a page that redirects to another host",
})
add({ wait = [[_G.moved ~= nil]], timeout = 15000 })
add({
  expect = [[#_G.got("/moved") == 1 and _G.got("/moved")[1].headers["private-token"] == "glpat_invented"]],
  note = "the server does see a token that is sent (so the count above means something)",
})
add({ expect = [[_G.credentials() == 1 and #_G.got("/landed") == 0]], note = "the other host was never asked" })
add({
  expect = [[_G.moved.body == nil and _G.has(_G.moved.err, "HTTP 302: redirected, not followed")]],
  note = "and the redirect is an error, not an empty answer",
})
add({
  lua = [[require("reposcope.network.request_tools.curl").request("GET", _G.link .. "/moved",
    function(body, err) _G.followed = { body = body, err = err } end)]],
  note = "the same without a token",
})
add({ wait = [[_G.followed ~= nil]], timeout = 15000 })
add({
  expect = [[#_G.got("/landed") == 1 and _G.got("/landed")[1].at == "elsewhere"]],
  note = "follows, as this ~/.curlrc says: the redirect works, only a token stops it",
})

return {
  id = "reposcope.real-tools",
  title = "reposcope.nvim: the real curl and wget search and fetch READMEs from an own instance, without the token",
  app = "fake-forge",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    { lua = 'vim.fn.executable("curl") == 1', reason = "needs curl" },
    { lua = 'vim.fn.executable("wget") == 1', reason = "needs wget" },
  },
  steps = steps,
}
