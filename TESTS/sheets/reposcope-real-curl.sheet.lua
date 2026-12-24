-- The real curl against a server of our own (`fake-forge` of `sheets.apps` in .testing.lua, a small HTTP server on
-- 127.0.0.1), reached through `providers.<name>.base_url`: what the stand-ins of reposcope-request-tools cannot show is
-- that the program accepts these arguments, that its answers fill the UI, and which headers really leave the machine.
-- reposcope-real-wget is the same for wget, reposcope-real-gh says why there is none for gh.
-- No `feature`: a machine without curl reports the skip instead of failing (docs/SHEETS.md of testing.nvim).
-- The token is made up.

---Opens the UI, searches for `query`, which goes out as `encoded`, and waits for `count` results.
local function search(steps, query, encoded, count, note)
  local function add(step) steps[#steps + 1] = step end
  add({ keys = ":Reposcope start<CR>", note = note })
  add({ wait = [[_G.in_field("keywords") and vim.fn.mode() == "i"]] })
  add({ input = query })
  add({ wait = ([[_G.typed("keywords", %q)]]):format(query) })
  add({ input = "<CR>" })
  -- The results of a search before this one are still in the list: the request of this one is what counts.
  add({ wait = ([[#_G.got("=%s") == 1]]):format(encoded), timeout = 15000, note = "the search reached the server" })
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
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_own_instance.lua")
    _G.setup(_G.own({ provider = "gitlab", request_tool = "curl" }))]],
    note = "both providers on the local server; request_tool = curl",
  },
}

search(
  steps,
  "Glühwürmchen & 50%",
  "Gl%C3%BChw%C3%BCrmchen%20%26%2050%25",
  2,
  "a GitLab search through the real curl"
)
local function add(step) steps[#steps + 1] = step end
add({ expect = [[_G.has(_G.list()[1], "own/glow: Glüht – 50 % heller")]] })
add({ expect = [[_G.client("/api/v4/projects?search=Gl") == "curl"]], note = "curl asked the server" })
add({
  wait = [[_G.preview():find("Grüße aus der Datei: ß € „Zitat“ 日本 %20 &amp;", 1, true) ~= nil]],
  timeout = 15000,
  note = "curl fetched the raw README, from a branch with special characters",
})
add({ input = "<Down>", note = "to ember, which has no raw README" })
add({
  wait = [[_G.preview():find("Grüße aus der API: ß € „Zitat“ 日本", 1, true) ~= nil]],
  timeout = 15000,
  note = "curl reports the 404, the README comes from the API",
})
add({ expect = [[_G.client("/own/ember/-/raw/") == "curl" and _G.client("/projects/own%2Fember/") == "curl"]] })
add({
  expect = [[_G.has(require("reposcope.cache.readme_cache").get_file("own", "ember"), "Grüße aus der API")]],
  note = "and only that README is in the cache, not the 404 page",
})
add({ lua = [[_G.fetch("limit")]], note = "a search the server refuses with 403" })
add({ wait = [[_G.refused and _G.noted("HTTP 403: Rate limit exceeded")]], timeout = 15000, note = "says why" })
add({ lua = [[_G.fetch("broken")]], note = "a search the server fails with 500" })
add({ wait = [[_G.refused and _G.noted("HTTP 500: Störung im Keller")]], timeout = 15000, note = "says so" })

again(steps, [[{ provider = "github", request_tool = "gh" }]], "GitHub on the own server, request_tool = gh")
search(steps, "torch", "torch", 1, "a GitHub Enterprise search")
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
  id = "reposcope.real-curl",
  title = "reposcope.nvim: the real curl searches and fetches READMEs from an own instance, without the token",
  app = "fake-forge",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    { lua = 'vim.fn.executable("curl") == 1', reason = "needs curl" },
  },
  steps = steps,
}
