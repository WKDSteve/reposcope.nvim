---@module 'reposcope.utils.debug'
---@brief Debug and notification utilities for Reposcope.
---@description
--- Provides utilities for conditional notifications, debug messages, and developer-mode
--- toggling. When `dev_mode` is enabled, debug logs and internal state information are printed
--- automatically. Includes metatable-based dynamic access, structured logging (`debugf`), and
--- runtime inspection helpers like `print_win_buf_state()`.

---@class DebugUtils : DebugUtilsModule
local M = {}

-- Messages are shown as a corner popup with a yankable history (lib.nvim.notify.popup)
-- instead of through vim.notify, so they never surface as a :messages / more-prompt.
---@type fun(msg: string, level?: integer, no_echo?: boolean)
local function notify(msg, level, no_echo)
  local ok, config = pcall(require, "reposcope.config")
  local messages = not no_echo and ok and config.options and config.options.notify_messages
  local delivered = pcall(
    function() require("lib.nvim.notify.popup").deliver(msg, level, { source = "reposcope", messages = messages }) end
  )
  -- lib.nvim is a hard dependency, but a message must survive its absence:
  -- this is also how "lib.nvim is missing" itself would be reported.
  if not delivered then vim.notify(msg, level) end
end

---@class DebugOptions
---@field dev_mode boolean Enables developer mode (default: false)
M.options = {
  dev_mode = false, -- Print all notifys
}

--- Dynamically provides access to debug_mode value via metatable.
--- The metatable ensures that access to debug_mode always returns the current value
setmetatable(M, {
  __index = function(_, key)
    -- If the requested key is 'dev_mode', return the current dev_mode value
    if key == "dev_mode" then return M.options.dev_mode end
  end,
})

---Checks if dev mode is enabled
---@return boolean
function M.is_dev_mode() return M.options.dev_mode end

---Toggle dev mode config option
---@return nil
function M.toggle_dev_mode() M.options.dev_mode = not M.options.dev_mode end

---Sets the debug mode to a specific value
---@return nil
function M.set_dev_mode(value) M.options.dev_mode = value end

---Sends a notification message with an optional log level.
---@param message string The notification message
---@param level? number Optional vim.log.levels (default: INFO)
---@return nil
---Shows a short notice whatever the dev mode: the answer to something the user
--- did (a favorite added, a list cleared), which `M.notify` at level INFO would
--- keep to dev mode.
---@param message string
---@return nil
function M.info(message)
  vim.schedule(function() notify(message, vim.log.levels.INFO) end)
end

---Like `M.info`, but only the toast (and its history): never written to
--- `:messages`, which echoes. For a notice right after a prompt (a clone's
--- start and end, after the path prompt): an echo stacked under the answered
--- prompt line stops the editor at a hit-enter prompt.
---@param message string
---@return nil
function M.toast(message)
  vim.schedule(function() notify(message, vim.log.levels.INFO, true) end)
end

---Says that something failed, as a toast like `M.toast`: no echo, so no hit-enter prompt, however long the reason is.
--- All of it is in the history (`:Reposcope messages`).
---@param message string One line for the toast
---@param details? string The whole text, when it is more than `message`; kept in the history only
---@return nil
function M.failure(message, details)
  vim.schedule(function()
    if details then
      pcall(
        function()
          require("lib.nvim.notify.popup").deliver(
            details,
            vim.log.levels.ERROR,
            { source = "reposcope", messages = false, toast_min_level = math.huge }
          )
        end
      )
    end
    notify(message, vim.log.levels.ERROR, true)
  end)
end

---@param message string The notification message
---@param level? number Optional vim.log.levels (default: INFO)
---@return nil
function M.notify(message, level)
  level = level or 2
  if M.is_dev_mode() or level >= 3 then vim.schedule(function() notify(message, level) end) end
end

---Enhanced Debugging Function for Flexible Logging
---@param msg string The debug message to display
---@param level number? The stack level to analyze (default is 2)
---@param log_level number? The log level (DEBUG by default)
---@param schedule boolean? Optional: Use vim.schedule for async notification
---@return nil
function M.debugf(msg, level, log_level, schedule)
  if M.is_dev_mode() then
    level = level or 2
    log_level = log_level or 1

    -- Fetching detailed caller information
    local info = debug.getinfo(level, "nSl")
    local function_name = info.name or "<unknown>"
    local source = info.short_src or info.source or "<unknown>"
    local line = info.currentline or -1

    -- Format the debug message
    local dmsg = string.format("%s -- called in function %s (%s:%d)", msg, function_name, source, line)

    -- Output the debug message
    if not schedule then
      notify(dmsg, log_level)
    else
      vim.schedule(function() notify(dmsg, log_level) end)
    end
  end
end

---Shows the current window/buffer state for debugging, in a read-only viewer
---panel (yankable) instead of the console.
---@return nil
function M.print_win_buf_state()
  local ui_state = require("reposcope.state.ui.ui_state")
  local lines = {}
  vim.list_extend(lines, vim.split("Buffers: " .. vim.inspect(ui_state.get_buffers()), "\n", { plain = true }))
  vim.list_extend(lines, vim.split("Windows: " .. vim.inspect(ui_state.get_windows()), "\n", { plain = true }))
  require("lib.nvim.output.viewer").show_lines("reposcope: window/buffer state", lines)
end

return M
