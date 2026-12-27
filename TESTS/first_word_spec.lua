-- TESTS/first_word_spec.lua — surplus words are refused and nothing runs.
--
-- `:Reposcope favorites clear bob/lantern` must not forget every favorite. Driven through the real `:Reposcope`
-- command; the state modules are recorders, so nothing is written or removed.

return function(H)
  local calls = {} ---@type string[]
  local function record(op)
    return function() calls[#calls + 1] = op end
  end

  local stubs = {
    ["reposcope.state.favorites_state"] = { clear_all = record("favorites_clear") },
    ["reposcope.state.query_stats"] = { clear_all = record("queries_clear") },
    ["reposcope.state.session_state"] = {
      clear = record("session_clear"),
      save = record("session_save"),
      restore = record("session_restore"),
    },
    ["reposcope.cache.repository_cache"] = {
      forget_favorites_view = function() return false end,
    },
    ["lib.nvim.notify.popup"] = { clear = record("messages_clear") },
    ["reposcope.init"] = { open_ui = record("start"), close_ui = record("close") },
  }
  local registry = "reposcope.bindings.usrcmds"
  local saved = { [registry] = package.loaded[registry] }
  for module, stub in pairs(stubs) do
    saved[module] = package.loaded[module]
    package.loaded[module] = stub
  end
  package.loaded[registry] = nil

  local notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function() end

  local ok, err = pcall(function()
    require(registry)

    ---@param cmd string
    ---@return string
    local function run(cmd)
      calls = {}
      -- A refusal may surface as an error of the command; the recorded calls are the verdict.
      pcall(vim.cmd, cmd)
      vim.wait(20)
      return table.concat(calls, " ; ")
    end

    H.eq(run("Reposcope favorites clear"), "favorites_clear", "control: favorites clear")
    H.eq(run("Reposcope session save"), "session_save", "control: session save")

    for _, cmd in ipairs({
      "Reposcope favorites clear bob/lantern",
      "Reposcope queries clear lamp",
      "Reposcope session clear now",
      "Reposcope messages clear now",
      "Reposcope close now",
      "Reposcope start now",
    }) do
      H.eq(run(cmd), "", "surplus: nothing runs for " .. cmd)
    end
  end)

  vim.notify = notify
  for module, value in pairs(saved) do
    package.loaded[module] = value
  end
  for module in pairs(stubs) do
    package.loaded[module] = saved[module]
  end
  package.loaded[registry] = saved[registry]
  pcall(vim.api.nvim_del_user_command, "Reposcope")
  H.ok(ok, tostring(err))
end
