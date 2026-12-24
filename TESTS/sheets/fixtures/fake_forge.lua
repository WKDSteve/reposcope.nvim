-- TESTS/sheets/fixtures/fake_forge.lua -- a small forge for the test sheets that start the real curl and wget: it
-- speaks just enough HTTP, GitLab API and GitHub Enterprise API for a search and a README. Started as an app of
-- `sheets.apps` (.testing.lua):
--
--   nvim -l TESTS/sheets/fixtures/fake_forge.lua <log>
--
-- It listens on 127.0.0.1 only, on two ports the system picks: the forge, whose address is the first line on stdout,
-- and "elsewhere", another host as far as a client can tell, which a redirect points to. Every request becomes one
-- JSON line in <log>, written before the answer goes out: { at = "forge"|"elsewhere", method, path, headers } with
-- the header names in lower case. It ends when its stdin is closed, so also when the editor that started it is killed
-- (fake_forge_spec.lua).

local uv = vim.uv
local log_path = assert(_G.arg[1], "usage: fake_forge.lua <log>")

local base, elsewhere

---@param group string
---@param path string
---@param desc string
---@param branch? string
---@return table
local function project(group, path, desc, branch)
  return {
    path = path,
    description = desc,
    namespace = { path = group },
    http_url_to_repo = ("%s/%s/%s.git"):format(base, group, path),
    default_branch = branch or "main",
    star_count = 3,
    last_activity_at = "2026-01-01T00:00:00Z",
  }
end

---The one GitLab search with an answer is "Glühwürmchen & 50%", in the encoding it must arrive in: sent any other way it
---is a 400.
local SEARCH = "/api/v4/projects?search=%s&order_by=star_count&sort=desc&per_page=25"
local GLOW = SEARCH:gsub("%%s", function() return "Gl%C3%BChw%C3%BCrmchen%20%26%2050%25" end)

---What the forge answers: status, body, location. The two projects differ in where their README is: `glow` has the raw
---file, on a branch whose name needs encoding, `ember` only the API's.
---@param method string
---@param path string
---@return integer status
---@return string body
---@return string|nil location
local function answer(method, path)
  if method ~= "GET" then return 405, "only GET" end
  if path == SEARCH:format("limit") then return 403, vim.json.encode({ message = "Rate limit exceeded" }) end
  if path == SEARCH:format("broken") then return 500, vim.json.encode({ message = "Störung im Keller" }) end
  if path == GLOW then
    return 200,
      vim.json.encode({
        project("own", "glow", "Glüht – 50 % heller", "für/100%#1"),
        project("own", "ember", "Still warm"),
      })
  end
  if path:find("^/api/v4/projects%?search=") then return 400, vim.json.encode({ message = "unexpected search" }) end
  if path == "/own/glow/-/raw/f%C3%BCr/100%25%231/README.md" then
    return 200, "# glow\n\nGrüße aus der Datei: ß € „Zitat“ 日本 %20 &amp;\n"
  end
  if path == "/api/v4/projects/own%2Fember/repository/files/README.md?ref=main" then
    return 200,
      vim.json.encode({ content = vim.base64.encode("# ember\n\nGrüße aus der API: ß € „Zitat“ 日本\n") })
  end
  if path:find("^/api/v3/search/repositories%?q=") then
    local repo = {
      name = "torch",
      description = "On Enterprise",
      owner = { login = "corp" },
      html_url = base .. "/corp/torch",
      default_branch = "main",
      stargazers_count = 1,
      updated_at = "2026-01-01T00:00:00Z",
    }
    return 200, vim.json.encode({ total_count = 1, items = { repo } })
  end
  if path == "/api/v3/repos/corp/torch/readme?ref=main" then
    return 200, vim.json.encode({ content = vim.base64.encode("# torch\n\nFrom Enterprise.\n") })
  end
  if path == "/moved" then return 302, "", elsewhere .. "/landed" end
  return 404, "no such page"
end

---Answers one connection: one request, then it is closed.
---@param server uv.uv_tcp_t
---@param at "forge"|"elsewhere"
local function serve(server, at)
  local client = assert(uv.new_tcp())
  server:accept(client)
  local received, done = "", false
  client:read_start(function(err, chunk)
    if err or not chunk then
      if not client:is_closing() then client:close() end
      return
    end
    received = received .. chunk
    local head = received:match("^(.-)\r\n\r\n")
    if done or not head then return end
    done = true

    local method, path = head:match("^(%S+) (%S+)")
    local headers = {}
    for name, value in head:gmatch("\r\n([^:\r\n]+):%s*([^\r\n]*)") do
      headers[name:lower()] = value
    end
    local log = assert(io.open(log_path, "a"))
    log:write(vim.json.encode({ at = at, method = method, path = path, headers = headers }), "\n")
    log:close()

    local status, body, location = 200, "elsewhere", nil
    if at == "forge" then
      status, body, location = answer(method, path)
    end
    local lines = { ("HTTP/1.1 %d Fake"):format(status), "Content-Length: " .. #body, "Connection: close" }
    if location then lines[#lines + 1] = "Location: " .. location end
    client:write(table.concat(lines, "\r\n") .. "\r\n\r\n" .. body, function()
      if not client:is_closing() then client:close() end
    end)
  end)
end

---@param at "forge"|"elsewhere"
---@return string address
local function listen(at)
  local server = assert(uv.new_tcp())
  assert(server:bind("127.0.0.1", 0))
  assert(server:listen(16, function(err)
    assert(not err, err)
    serve(server, at)
  end))
  return ("http://127.0.0.1:%d"):format(server:getsockname().port)
end

elsewhere = listen("elsewhere")
base = listen("forge")

local ended = false
local stdin = assert(uv.new_pipe())
stdin:open(0)
stdin:read_start(function(err, chunk)
  if err or not chunk then ended = true end
end)

io.stdout:write(base, "\n")
io.stdout:flush()
vim.wait(2 ^ 31 - 1, function() return ended end, 100)
