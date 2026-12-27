---@module 'reposcope.bindings.keymaps'
---@brief Definition of the keymaps for the Reposcope Plugin

---@class UIKeymaps: UIKeymapsModule
local M = {}

-- Vim Utilities
local tbl_extend = vim.tbl_extend
local list_extend = vim.list_extend
-- `vim.keymap.set` is not optional, but reading it through a file-local made
-- LuaLS treat the call sites below as nil-able; the two `del_km`/`set_km`
-- aliases stay for the other call shapes.
---@type fun(mode: string|string[], lhs: string, rhs: string|function, opts?: table)
local set_km = vim.keymap.set
local del_km = vim.keymap.del
local nvim_get_current_buf = vim.api.nvim_get_current_buf
local nvim_win_get_cursor = vim.api.nvim_win_get_cursor
local nvim_buf_is_valid = vim.api.nvim_buf_is_valid
local nvim_feedkeys = vim.api.nvim_feedkeys
local nvim_replace_termcodes = vim.api.nvim_replace_termcodes
--- Project dependencies
local cfg_get_option = require("reposcope.config").get_option
local ui_state = require("reposcope.state.ui.ui_state")
local fetch_readme_for_selected = require("reposcope.controllers.provider_controller").fetch_readme_for_selected
local start_clone = require("reposcope.controllers.provider_controller").start_clone
local open_viewer = require("reposcope.ui.actions.readme_viewer").open_viewer
local open_editor = require("reposcope.ui.actions.readme_editor").open_editor
local navigate_list_in_prompt = require("reposcope.ui.prompt.prompt_list_navigate").navigate_list_in_prompt
local navigate = require("reposcope.ui.prompt.prompt_focus").navigate
local notify = require("reposcope.utils.debug").notify
local flatten_table = require("reposcope.utils.core").flatten_table
local tbl_islist = require("reposcope.utils.core").tbl_islist

local _registry = {}
local map_over_bufs
local unmap_over_bufs

---Apply all UI-related keymaps
---@return nil
function M.set_ui_keymaps()
  M.set_close_ui_keymaps()
  M.set_prompt_keymaps()
end

---Remove all UI-related keymaps
---@return nil
function M.unset_ui_keymaps()
  M.unset_close_ui_keymaps()
  M.unset_prompt_keymaps()
end

---Sets the same keymap for multiple buffers.
---@param modes string|string[] Keymap modes (e.g. "n", "i", {"n", "i"})
---@param lhs string Key combination
---@param rhs string|function Action or callback
---@param bufs number[]|table|number List or map of buffer handles, or single buffer
---@param opts table? Keymap options
---@param tag string? Optional tag to store in registry
---@return nil
function map_over_bufs(modes, lhs, rhs, bufs, opts, tag)
  opts = opts or {}

  local resolved = {}

  if type(bufs) == "number" then
    table.insert(resolved, bufs)
  elseif tbl_islist(bufs) then
    resolved = bufs
  elseif type(bufs) == "table" then
    -- Named map: { prefix = 7, owner = 8, ... }
    for _, buf in pairs(bufs) do
      table.insert(resolved, buf)
    end
  end

  for i = 1, #resolved do
    local buf = resolved[i]
    if type(buf) == "number" and nvim_buf_is_valid(buf) then
      local map_opts = tbl_extend("force", opts, { buffer = buf })

      set_km(modes, lhs, rhs, map_opts)

      _registry[#_registry + 1] = {
        mode = modes,
        lhs = lhs,
        buffer = buf,
        tag = tag,
      }
    end
  end
end

---@private
---Unsets a keymap from one or more buffers
---@param mode string|string[] Keymap mode(s)
---@param lhs string Left-hand side keymap
---@param bufs number[]|table|number Buffers to remove keymap from
---@return nil
function unmap_over_bufs(mode, lhs, bufs)
  local resolved = {}

  if type(bufs) == "number" then
    table.insert(resolved, bufs)
  elseif tbl_islist(bufs) then
    resolved = bufs
  elseif type(bufs) == "table" then
    for _, buf in pairs(bufs) do
      table.insert(resolved, buf)
    end
  end

  for i = 1, #resolved do
    local buf = resolved[i]
    if type(buf) == "number" and nvim_buf_is_valid(buf) then
      local ok, err = pcall(del_km, mode, lhs, { buffer = buf })
      if not ok then notify("[reposcope] Failed to remove keymap: " .. tostring(err), 2) end
    end
  end
end

---Action handlers for prompt keymaps, keyed by `PromptKeymapAction`.
---Each entry provides the callback (`rhs`), its modes, and a which-key description.
---@type table<PromptKeymapAction, { mode: string|string[], rhs: function, desc: string }>
local prompt_keymap_actions = {
  confirm = {
    mode = "i",
    desc = "Confirm prompt input",
    rhs = function() require("reposcope.ui.prompt.prompt_input").on_enter() end,
  },
  nav_up = {
    mode = { "n", "i" },
    desc = "Navigate list up",
    rhs = function()
      navigate_list_in_prompt("up")
      fetch_readme_for_selected()
    end,
  },
  nav_down = {
    mode = { "n", "i" },
    desc = "Navigate list down",
    rhs = function()
      navigate_list_in_prompt("down")
      fetch_readme_for_selected()
    end,
  },
  focus_next = {
    mode = { "n", "i" },
    desc = "Focus next prompt field",
    rhs = function() navigate("next") end,
  },
  focus_prev = {
    mode = { "n", "i" },
    desc = "Focus previous prompt field",
    rhs = function() navigate("prev") end,
  },
  open_viewer = {
    mode = { "n", "i" },
    desc = "Open README viewer",
    rhs = function() open_viewer() end,
  },
  open_editor = {
    mode = { "n", "i" },
    desc = "Open README editor",
    rhs = function() open_editor() end,
  },
  clone = {
    mode = { "n", "i" },
    desc = "Clone selected repository",
    rhs = function() start_clone() end,
  },
  backspace = {
    mode = { "n", "i" },
    desc = "Backspace",
    rhs = function()
      local buf = nvim_get_current_buf()
      local cursor_pos = nvim_win_get_cursor(0)

      if
        ui_state.buffers.prompt
        and buf == ui_state.buffers.prompt.keywords
        and cursor_pos[1] == 2
        and cursor_pos[2] == 0
      then
        notify("[reposcope] Backspace disabled in column 0 of line 2", 2)
      else
        -- "i": in front of what is already typed ahead, so a burst of <BS> (a held key) is checked against the
        -- cursor the one before left, not against a cursor that has not moved yet.
        nvim_feedkeys(nvim_replace_termcodes("<BS>", true, false, true), "ni", false)
      end
    end,
  },
  preview_scroll_down = {
    mode = { "n", "i" },
    desc = "Scroll README preview down",
    rhs = function() require("reposcope.ui.preview.preview_manager").scroll(1) end,
  },
  preview_scroll_up = {
    mode = { "n", "i" },
    desc = "Scroll README preview up",
    rhs = function() require("reposcope.ui.preview.preview_manager").scroll(-1) end,
  },
  preview_image = {
    mode = { "n", "i" },
    desc = "Show the README's image in the preview (needs images.nvim)",
    rhs = function() require("reposcope.ui.preview.preview_image").show() end,
  },
  help = {
    mode = "n",
    desc = "Show the keymap cheatsheet",
    rhs = function() require("reposcope.ui.actions.help_view").show() end,
  },
  toggle_favorite = {
    mode = { "n", "i" },
    desc = "Toggle favorite for selected repository",
    rhs = function()
      local repo = require("reposcope.cache.repository_cache").get_selected()
      if not repo then
        notify("[reposcope] No repository selected", 3)
        return
      end

      local is_fav = require("reposcope.state.favorites_state").toggle(repo)
      require("reposcope.ui.list.list_window").mark_favorites()
      require("reposcope.utils.debug").info(
        ("[reposcope] %s %s/%s %s favorites"):format(
          is_fav and "Added" or "Removed",
          repo.owner.login,
          repo.name,
          is_fav and "to" or "from"
        )
      )
    end,
  },
}

---Display order for `M.list_active_prompt_keymaps()` — cosmetic only (actual
--- keymap registration in `build_prompt_mappings` doesn't depend on order).
---@type PromptKeymapAction[]
local ACTION_ORDER = {
  "confirm",
  "nav_up",
  "nav_down",
  "focus_next",
  "focus_prev",
  "open_viewer",
  "open_editor",
  "clone",
  "backspace",
  "preview_scroll_up",
  "preview_scroll_down",
  "preview_image",
  "help",
  "toggle_favorite",
}

---@internal
---Builds the flat list of `{ mode, lhs, rhs, desc }` mappings from `config.prompt_keymaps`.
---An action is skipped entirely if its configured key(s) are `false`, `""`, or `nil`.
---@return { mode: string|string[], lhs: string, rhs: function, desc: string }[]
local function build_prompt_mappings()
  local configured = cfg_get_option("prompt_keymaps") or {}
  local mappings = {}

  for action, handler in pairs(prompt_keymap_actions) do
    local lhs_cfg = configured[action]
    if lhs_cfg and lhs_cfg ~= "" then
      local keys = type(lhs_cfg) == "table" and lhs_cfg or { lhs_cfg }
      for i = 1, #keys do
        mappings[#mappings + 1] = {
          mode = handler.mode,
          lhs = keys[i],
          rhs = handler.rhs,
          desc = handler.desc,
        }
      end
    end
  end

  return mappings
end

---Lists currently active prompt keymaps, grouped by action, in a stable
--- display order (`ACTION_ORDER`) — used by the `?` cheatsheet
--- (`reposcope.ui.actions.help_view`) so it never drifts from what
--- `set_prompt_keymaps()` actually registers. An action disabled via
--- `config.prompt_keymaps` (`false`/`""`) is omitted, matching
--- `build_prompt_mappings()`.
---@return { action: PromptKeymapAction, lhs: string[], mode: string|string[], desc: string }[]
function M.list_active_prompt_keymaps()
  local configured = cfg_get_option("prompt_keymaps") or {}
  local rows = {}

  for _, action in ipairs(ACTION_ORDER) do
    local handler = prompt_keymap_actions[action]
    local lhs_cfg = configured[action]
    if handler and lhs_cfg and lhs_cfg ~= "" then
      local keys = type(lhs_cfg) == "table" and lhs_cfg or { lhs_cfg }
      rows[#rows + 1] = { action = action, lhs = keys, mode = handler.mode, desc = handler.desc }
    end
  end

  return rows
end

---Set prompt-specific keymaps (confirm, navigation, viewer/editor, clone, backspace).
---Keys are read from `config.prompt_keymaps`; an action set to `false`/`""` is skipped.
---@return nil
function M.set_prompt_keymaps()
  local prompt_bufs = ui_state.buffers.prompt
  if type(prompt_bufs) ~= "table" then
    notify("[reposcope] prompt buffers missing or invalid in set_prompt_keymaps()", 1)
    return
  end

  local mappings = build_prompt_mappings()

  for field, buf in pairs(prompt_bufs) do
    if type(buf) == "number" and nvim_buf_is_valid(buf) then
      for i = 1, #mappings do
        local map = mappings[i]

        set_km(map.mode, map.lhs, map.rhs, { buffer = buf, silent = true, desc = map.desc })

        _registry[#_registry + 1] = {
          mode = map.mode,
          lhs = map.lhs,
          buffer = buf,
          tag = "reposcope_prompt_" .. field,
        }
      end
    end
  end
end

---Apply all keymaps for closing the UI to the relevant buffers.
---`<Esc>` and `<C-w>` in normal mode close the UI. In insert, terminal and visual mode `<Esc>` switches to normal
---mode and `<C-w>` does nothing. The prompt keymaps are set afterwards and win in the prompt fields: with the
---default `prompt_keymaps.focus_next`, `<C-w>` goes to the next field there.
---Registered keymaps are tagged as 'reposcope_ui' for later cleanup.
---@return nil
function M.set_close_ui_keymaps()
  local buffers = {
    ui_state.buffers.backg,
    ui_state.buffers.preview,
    ui_state.buffers.list,
  }

  local prompt_buffers_list = flatten_table(ui_state.buffers.prompt)
  list_extend(buffers, prompt_buffers_list)

  -- <Esc> close UI
  map_over_bufs(
    "n",
    "<Esc>",
    function() require("reposcope.init").close_ui() end,
    buffers,
    { silent = true, desc = "close the UI" },
    "reposcope_ui"
  )

  -- <Esc> -> Normal Mode
  map_over_bufs(
    { "i", "t", "v" },
    "<Esc>",
    "<C-\\><C-n>",
    buffers,
    { silent = true, desc = "Switch to normal mode" },
    "reposcope_ui"
  )

  -- <C-w> close UI
  map_over_bufs(
    "n",
    "<C-w>",
    function() require("reposcope.init").close_ui() end,
    buffers,
    { silent = true, desc = "Close Reposcope" },
    "reposcope_ui"
  )

  -- <C-w> -> No operations
  map_over_bufs(
    { "i", "t", "v" },
    "<C-w>",
    "<Nop>",
    buffers,
    { silent = true, noremap = true, desc = "Disabled" },
    "reposcope_ui"
  )
end

---@private
---@internal
---Clear all registered keymaps with optional tag.
---If no tag is provided, only 'reposcope_'-prefixed tags are accepted.
---A tag stands for its fields too: the prompt keymaps are registered as `reposcope_prompt_<field>`.
---@param tag string|nil
---@return nil
local function _clear_registered_keymaps(tag)
  if type(tag) ~= "string" or not tag:find("^reposcope_") then
    notify("[reposcope] Refusing to clear keymaps without valid reposcope_* tag", 3)
    return
  end

  local remaining = {}
  local unmap = unmap_over_bufs

  for i = 1, #_registry do
    local map = _registry[i]
    if map.tag == tag or vim.startswith(map.tag or "", tag .. "_") then
      unmap(map.mode, map.lhs, { map.buffer })
    else
      remaining[#remaining + 1] = map
    end
  end

  _registry = remaining
end

---Remove all prompt-specific keymaps
---@return nil
function M.unset_prompt_keymaps() _clear_registered_keymaps("reposcope_prompt") end

---Remove all ui-specific keymaps
---@return nil
function M.unset_close_ui_keymaps() _clear_registered_keymaps("reposcope_ui") end

---Declares and binds the user keymaps for opening/closing Reposcope.
---
---These two are the plugin's only *global* keymaps -- everything else in this
---file is buffer-local to Reposcope's own UI windows and is attached and
---detached with them, which is lifecycle management rather than a preset a
---user rebinds by name.
---
---Declared through `lib.nvim.bindings.keymap`'s registry, so `open`/`close`
---are named actions: `false` or `""` still disables one, and a wrong name is
---now reported instead of silently binding nothing.
---@param map_cfg? table Optional map override: { open = "...", close = "..." }
---@param opts? table Optional map opts (e.g. { silent = false })
---@return Lib.Keymap.Registered[]
function M.set_user_keymaps(map_cfg, opts)
  map_cfg = map_cfg or cfg_get_option("keymaps")
  opts = opts or cfg_get_option("keymap_opts")

  ---@param what "open"|"clos" The verb stem the error message appends "ing" to -- "clos" on purpose, so that "closing" comes out and not "closeing".
  ---@param fn_name string
  ---@return fun(): nil
  local function ui(what, fn_name)
    return function()
      local ok, err = pcall(function() require("reposcope.init")[fn_name]() end)
      if not ok then notify(("Error while %sing Reposcope: %s"):format(what, err), 4) end
    end
  end

  return require("lib.nvim.bindings.keymap").register("Reposcope", {
    prefix = "<leader>r",
    -- No which-key group: <leader>r is shared with other plugins' rename
    -- bindings, so the per-key descriptions label the two keys instead.
    order = { "open", "close" },
    actions = {
      open = { default = "<leader>rs", rhs = ui("open", "open_ui"), desc = "open the UI", opts = opts },
      close = { default = "<leader>rc", rhs = ui("clos", "close_ui"), desc = "Close Reposcope", opts = opts },
    },
  }, map_cfg)
end

return M
