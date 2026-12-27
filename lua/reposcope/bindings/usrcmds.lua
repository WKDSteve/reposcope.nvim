---@module 'reposcope.bindings.usrcmds'
---@brief Registers the single `:Reposcope` user command and its subcommands.
---@description
--- Reposcope exposes all of its functionality through one dispatching command,
--- `:Reposcope <subcommand> [args]`, instead of a separate `:ReposcopeXxx`
--- command per action. Subcommands are declared in the `subcommands` table; each
--- entry provides a `desc`, a `run(args)` handler, and an optional `complete`
--- function for argument completion.
---
--- The dispatcher resolves the first token to a subcommand, forwards the
--- remaining `fargs` to its handler, and offers two-level shell completion:
--- subcommand names first, then per-subcommand argument completion (prompt
--- fields, directories, ...). Running `:Reposcope` with no subcommand prints the
--- list of available subcommands.

local composer = require("lib.nvim.bindings.usercmd.composer")
-- State and Cache
local display_repositories = require("reposcope.controllers.list_controller").display_repositories
-- Project Dependencies
local get_available_fields = require("reposcope.ui.prompt.prompt_config").get_available_fields
local reload_prompt = require("reposcope.ui.actions.prompt_reload").reload_prompt
local prompt_filter = require("reposcope.ui.actions.filter_prompt").prompt_filter
local apply_filter = require("reposcope.ui.actions.filter_repos").apply_filter
local fetch_readme_for_selected = require("reposcope.controllers.provider_controller").fetch_readme_for_selected
-- Debugging
local notify = require("reposcope.utils.debug").notify
local info = require("reposcope.utils.debug").info

---@internal
---Resets any active repository filter and shows all results, in the active sort mode.
---@return nil
local function run_filter_clear()
  apply_filter("") -- not only the list: the remembered text would come back with a saved session
  display_repositories()
  fetch_readme_for_selected()
  notify("[reposcope] Filter reset – showing all repositories", 2)
end

---@class ReposcopeSubcommand
---@field desc string Short description shown in the usage listing
---@field run fun(args: string[]): nil Handler receiving the arguments after the subcommand
---@field free? boolean The handler takes any number of words (without it, surplus words are refused)
---@field complete? fun(arglead: string): string[] Optional argument completion
---@field arg_name? string Name of the argument in the option float (default "arg"; only with `complete`)
---@field arg_desc? string One line for the option float: what the argument `complete` serves is (required with `complete`)

---Subcommand registry. Each entry is dispatched by `:Reposcope <name>`.
---@type table<string, ReposcopeSubcommand>
local subcommands = {
  start = {
    desc = "Open the Reposcope UI",
    run = function()
      local ok, err = pcall(function() require("reposcope.init").open_ui() end)
      if not ok then notify("Error while opening reposcope: " .. err, 4) end
    end,
  },

  close = {
    desc = "Close all Reposcope windows and buffers",
    run = function()
      local ok, err = pcall(function() require("reposcope.init").close_ui() end)
      if not ok then notify("Error while closing reposcope: " .. err, 4) end
    end,
  },

  prompt = {
    desc = "Reload visible prompt fields (e.g. :Reposcope prompt prefix keywords)",
    run = function(args) reload_prompt(args) end,
    free = true,
    arg_desc = "Prompt fields to show (default: keywords owner language)",
    arg_name = "fields",
    complete = function()
      local fields = get_available_fields()
      table.insert(fields, "default: keywords owner language")
      return fields
    end,
  },

  sort = {
    desc = "Open an interactive menu to sort the repository list",
    run = function() require("reposcope.ui.actions.sort_prompt").prompt_sort() end,
  },

  filter = {
    desc = "Filter the repository list by substring (no args resets the list)",
    run = function(args) apply_filter(table.concat(args, " ")) end,
    free = true,
    arg_desc = "Substring of owner/name: description (omit to reset)",
    arg_name = "text",
    -- Completes against all results of the search, which is what a filter
    -- searches, also those the present filter hides. The filter is a
    -- substring over `owner/name: description`, so the owners and names in
    -- the current result set are the only candidates that can match anything
    -- -- guessing at one and getting an empty list back was the whole
    -- friction here.
    --
    -- Owners are offered alongside names because filtering to one owner is
    -- the common case and the owner is not the leading token of every entry.
    complete = function(arg_lead)
      local ok, cache = pcall(require, "reposcope.cache.repository_cache")
      if not ok then return {} end
      local items = cache.get_all_items()

      local lead = (arg_lead or ""):lower()
      local seen, out = {}, {}
      local function add(value)
        if type(value) == "string" and value ~= "" and not seen[value] then
          if lead == "" or value:lower():find(lead, 1, true) == 1 then
            seen[value] = true
            out[#out + 1] = value
          end
        end
      end

      for _, repo in ipairs(items) do
        add(repo.name)
        add(repo.owner and repo.owner.login)
      end
      table.sort(out)
      return out
    end,
  },

  ["filter-prompt"] = {
    desc = "Open a floating prompt to filter repositories interactively",
    run = function() prompt_filter() end,
  },

  ["filter-clear"] = {
    desc = "Clear the active filter and show the full list again",
    run = run_filter_clear,
  },

  stats = {
    desc = "Display collected request stats and metrics",
    run = function() require("reposcope.utils.stats").show_stats() end,
  },

  providers = {
    desc = "List available providers and show which one is active",
    run = function()
      local pc = require("reposcope.controllers.provider_controller")
      local active = pc.get_active_provider()
      local lines = {}
      for _, name in ipairs(pc.get_registered_providers()) do
        lines[#lines + 1] = (name == active and "* " or "  ") .. name
      end
      require("lib.nvim.output.viewer").show_lines("reposcope: providers", lines)
    end,
  },

  session = {
    desc = "Manage the persisted search session (:Reposcope session save|restore|clear)",
    run = function(args)
      local action = args[1]
      local session_state = require("reposcope.state.session_state")
      if action == "save" then
        session_state.save()
      elseif action == "restore" then
        session_state.restore()
      elseif action == "clear" then
        session_state.clear()
      else
        notify("[reposcope] Usage: :Reposcope session save|restore|clear", vim.log.levels.WARN)
      end
    end,
    arg_desc = "Save, restore or clear the persisted search session",
    arg_name = "action",
    complete = function() return { "save", "restore", "clear" } end,
  },

  favorites = {
    desc = "List or clear favorited repositories (:Reposcope favorites list|clear)",
    run = function(args)
      local action = args[1] or "list"
      if action == "list" then
        require("reposcope.ui.actions.favorites_view").show()
      elseif action == "clear" then
        require("reposcope.state.favorites_state").clear_all()
        -- The start view's result set was made of them: it goes too, on screen as well.
        if require("reposcope.cache.repository_cache").forget_favorites_view() then
          require("reposcope.ui.prompt.prompt_input").forget_filter_and_sort()
          local buf = require("reposcope.state.ui.ui_state").buffers.list
          if type(buf) == "number" and vim.api.nvim_buf_is_valid(buf) then
            vim.bo[buf].modifiable = true
            vim.api.nvim_buf_set_lines(buf, 0, -1, false, {})
            vim.bo[buf].modifiable = false
            require("reposcope.ui.preview.preview_manager").clear_preview()
          end
        end
        info("[reposcope] Favorites cleared.")
      else
        notify("[reposcope] Usage: :Reposcope favorites list|clear", vim.log.levels.WARN)
      end
    end,
    arg_desc = "list (default) shows the favorites, clear forgets them",
    arg_name = "action",
    complete = function() return { "list", "clear" } end,
  },

  queries = {
    desc = "Show your most-frequent search queries (:Reposcope queries list|clear)",
    run = function(args)
      local action = args[1] or "list"
      local query_stats = require("reposcope.state.query_stats")

      if action == "list" then
        local top = query_stats.top(10)
        if #top == 0 then
          notify("[reposcope] No recorded queries yet.", 2)
          return
        end
        local lines = {}
        for i, entry in ipairs(top) do
          lines[#lines + 1] = ("%2d. (%dx) %s"):format(i, entry.count, entry.query)
        end
        require("lib.nvim.output.viewer").show_lines("reposcope: top queries", lines)
      elseif action == "clear" then
        query_stats.clear_all()
        info("[reposcope] Query stats cleared.")
      else
        notify("[reposcope] Usage: :Reposcope queries list|clear", vim.log.levels.WARN)
      end
    end,
    arg_desc = "list (default) shows the top queries, clear forgets them",
    arg_name = "action",
    complete = function() return { "list", "clear" } end,
  },

  ["skipped-readmes"] = {
    desc = "Print the number of debounced (skipped) README fetches",
    run = function()
      print("Skipped readme fetches: ", require("reposcope.controllers.provider_controller").get_skipped_fetches())
    end,
  },

  messages = {
    desc = "Show reposcope's message history in a buffer (yankable); `clear` forgets it",
    run = function(args)
      local popup = require("lib.nvim.notify.popup")
      if args[1] == "clear" then
        popup.clear("reposcope")
      else
        popup.show_history("reposcope")
      end
    end,
    arg_desc = "Omit to show the message history, clear forgets it",
    arg_name = "action",
    complete = function() return { "clear" } end,
  },

  ["toggle-dev"] = {
    desc = "Toggle developer mode (debug logging, internal info)",
    run = function() require("reposcope.utils.debug").toggle_dev_mode() end,
  },

  ["print-dev"] = {
    desc = "Print whether developer mode is currently active",
    run = function() print("dev_mode:", require("reposcope.utils.debug").options.dev_mode) end,
  },
}

-- Composer's own bare-`:Reposcope` usage listing (subcommand + .desc per
-- line, derived from the same route tree below) replaces print_usage();
-- its own "unknown subcommand" error replaces the manual notify() above.

---Build one composer route per subcommand, forwarding the leftover tokens
--- into the unchanged entry.run(args). Where entry.complete exists, its
--- candidates are looked up fresh on every <Tab> request via a small custom
--- type per subcommand (not a static snapshot taken once at setup() time --
--- directory listings and prompt fields can both change during a session).
--- entry.complete itself is position-agnostic (offers the same candidates
--- regardless of how many tokens precede arg_lead, e.g. "prompt"'s
--- field-name list), so mapping it onto a single optional first-arg slot
--- recovers real completion there without changing dispatch -- the same
--- tradeoff already used elsewhere for this kind of completer (further
--- tokens still reach entry.run via ctx.rest, just without their own <Tab>
--- completion).
---@internal
---@return table[]
local function build_routes()
  local routes = {}
  for name, entry in pairs(subcommands) do
    local args
    if entry.complete then
      local type_name = "REPOSCOPE_" .. name:upper():gsub("%-", "_")
      composer.register_type(type_name, {
        desc = entry.arg_desc,
        validate = function(raw) return true, raw, nil end,
        complete = function(arg_lead)
          local ok, list = pcall(entry.complete, arg_lead)
          return (ok and list) or {}
        end,
      })
      args = { { name = entry.arg_name or "arg", type = type_name, optional = true } }
    end
    routes[#routes + 1] = {
      path = { name },
      args = args,
      desc = entry.desc,
      -- A word no argument takes is refused instead of dropped: `favorites clear one` must not forget them all.
      strict = not entry.free,
      run = function(ctx)
        local fargs = {}
        if args and ctx.args[args[1].name] ~= nil then fargs[1] = ctx.args[args[1].name] end
        for _, t in ipairs(ctx.rest) do
          fargs[#fargs + 1] = t
        end
        entry.run(fargs)
      end,
    }
  end
  return routes
end

---Registers the single dispatching `:Reposcope` user command. The
--- multi-repo git dashboard/update moved to gitsuite.nvim's `:Git dashboard`
--- (`:Git dashboard update` for the headless sweep) -- see that plugin's
--- `features/dashboard/` for the git-status/action panel this used to be.
local routes = build_routes()
composer.verb("Reposcope", {
  desc = "Reposcope: <subcommand> [args] (start, close, filter, prompt, ...)",
  routes = routes,
})
