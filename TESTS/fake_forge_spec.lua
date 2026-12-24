-- TESTS/fake_forge_spec.lua -- the local server of the test sheets with the real curl and wget
-- (TESTS/sheets/fixtures/fake_forge.lua) leaves nothing behind: it listens on 127.0.0.1 only and ends by itself, also
-- when the editor that started it is killed and nobody is left to stop it. Busted style: the cases carry the tags
-- @spawn and @network, which let their processes and connections through.
-- @cache-inputs TESTS/sheets/fixtures/fake_forge.lua
---@diagnostic disable: undefined-global
-- luacheck: read globals describe it

local uv = vim.uv
local this = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))
local script = vim.fs.dirname(this) .. "/sheets/fixtures/fake_forge.lua"

---The command that starts the server, with a request log of its own.
---@return string[]
local function command() return { vim.v.progpath, "-n", "-i", "NONE", "-u", "NONE", "-l", script, vim.fn.tempname() } end

---Whether something takes connections at `host`:`port`.
---@param host string
---@param port integer
---@return boolean
local function listens(host, port)
  local answered, connected = false, false
  local client = assert(uv.new_tcp())
  client:connect(host, port, function(err)
    answered, connected = true, err == nil
    client:close()
  end)
  assert(vim.wait(10000, function() return answered end, 10), "no answer to a connection on " .. host)
  return connected
end

---Starts `argv` with a pipe as stdin and answers it with the port of the address it writes.
---@param argv string[]
---@return vim.SystemObj process
---@return integer port
local function start(argv)
  local out = ""
  local process = vim.system(argv, {
    stdin = true,
    stdout = function(_, data) out = out .. (data or "") end,
  })
  vim.wait(20000, function() return out:find("\n", 1, true) ~= nil end, 20)
  -- on Windows each editor the line goes through may add a carriage return
  local port = out:match("^http://127%.0%.0%.1:(%d+)\r*\n$")
  if not port then process:kill("sigkill") end
  assert(port, "one line with the address on 127.0.0.1 expected, got " .. vim.inspect(out))
  return process, assert(tonumber(port))
end

describe("the fake forge", function()
  it("listens on 127.0.0.1 only and ends when its stdin is closed @spawn @network", function()
    local process, port = start(command())
    assert(listens("127.0.0.1", port), "it takes connections")
    for _, address in pairs(uv.interface_addresses()) do
      for _, entry in ipairs(address) do
        if not entry.internal and entry.family == "inet" then
          assert(not listens(entry.ip, port), "it is not reachable at an address of the network")
        end
      end
    end
    process:write(nil)
    local result = process:wait(20000)
    assert(result.code == 0 and result.signal == 0, "it ends by itself: " .. vim.inspect(result))
  end)

  it("ends when the editor that started it is killed @spawn @network", function()
    -- The editor in between hands the address on and then does nothing any more.
    local between = vim.fn.tempname() .. ".lua"
    vim.fn.writefile({
      "local argv = vim.json.decode(_G.arg[1])",
      "vim.system(argv, { stdin = true, stdout = function(_, data)",
      "  if data then io.stdout:write(data) io.stdout:flush() end",
      "end })",
      "vim.wait(120000, function() return false end)",
    }, between)
    local editor, port =
      start({ vim.v.progpath, "-n", "-i", "NONE", "-u", "NONE", "-l", between, vim.json.encode(command()) })
    assert(listens("127.0.0.1", port), "it takes connections")
    editor:kill("sigkill")
    assert(vim.wait(20000, function() return not listens("127.0.0.1", port) end, 100), "the server is still there")
  end)
end)
