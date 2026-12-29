---@module 'reposcope.config.DEFAULTS'
---@brief Default values for all `ConfigOptions`, merged with user options in `setup()`.

---@type ConfigOptions
local defaults = {
  prompt_fields = { "prefix", "keywords", "owner", "language" }, -- Default fields for the prompt in the UI
  provider = "github", -- Default provider for Reposcope (GitHub)
  preferred_requesters = { "gh", "curl", "wget" }, -- Preferred tools for API requests
  request_tool = "gh", -- Default request tool (GitHub CLI)
  -- Placeholders: the real values (GITHUB_TOKEN/GITLAB_TOKEN/CODEBERG_TOKEN via
  -- reposcope.utils.env) are resolved once in config/init.lua, right after this
  -- table is required -- same spot and reason as `clone.std_dir` below: keeps
  -- requiring DEFAULTS.lua alone free of an env read, so this module stays pure
  -- data (LUA-06).
  github_token = "", -- Github authorization token (for higher request limits)
  gitlab_token = "", -- GitLab authorization token (for higher request limits)
  codeberg_token = "", -- Codeberg authorization token (for higher request limits)
  -- Per provider: `base_url` moves the provider to another host (GitHub Enterprise, a self-hosted GitLab or
  -- Forgejo, a local fake server); "" = the public host. The env var REPOSCOPE_<NAME>_BASE_URL does the same (see providers/urls.lua).
  -- `send_token`: the token above goes to the public host only; true also sends it to the `base_url` beside it (https only).
  providers = {
    github = { base_url = "", send_token = false },
    gitlab = { base_url = "", send_token = false },
    codeberg = { base_url = "", send_token = false },
  },
  results_limit = 25, -- Results per search, a whole number from 1; at most 100 (GitHub, GitLab) or 50 (Codeberg)
  layout = "default", -- Default UI layout
  clone = {
    -- Placeholder, overwritten in config/init.lua right after this table is
    -- required (via lib.nvim's env snapshot, not env_get("REPOS_DIR"): it's
    -- the one sanctioned place this specific env var is read, so it agrees
    -- with the $REPOS_DIR Tab-completion keyword offered in
    -- bindings/usrcmds.lua). Kept out of this table so requiring
    -- DEFAULTS.lua alone stays pure data (LUA-06).
    std_dir = "~/temp",
    type = "", -- Tool for cloning repositories (choose 'curl' or 'wget' for .zip repositories. 'gh' is possible. Default is 'git'.)
  },
  -- Register a hover.nvim source, so resting the cursor on `owner/repo`
  -- anywhere -- a plugin spec, a lockfile, a note -- previews that
  -- repository's cached README. An explicit `:Hover show` on an uncached
  -- `owner/repo` also fetches its README from GitHub, once, and caches it;
  -- nothing is ever fetched on its own. A no-op without hover.nvim installed.
  -- See docs/hover.md.
  hover = true,
  keymaps = {
    open = "<leader>rs", -- Set the keymap to open Reposcope
    close = "<leader>rc", -- Set the keymap to close Reposcope
  },
  keymap_opts = {
    silent = true, -- Silent option for open and close keymap
    noremap = true, -- noremap option for open and close keymap
    nowait = false, -- true: fire at once, without waiting for a longer mapping
  },
  prompt_keymaps = {
    confirm = "<CR>", -- Confirm prompt input
    nav_up = "<Up>", -- Navigate list up
    nav_down = "<Down>", -- Navigate list down
    focus_next = { "<C-w>", "<C-l>", "<Tab>" }, -- Focus next prompt field
    focus_prev = { "<C-h>", "<S-Tab>" }, -- Focus previous prompt field
    open_viewer = "<C-v>", -- Open README viewer
    open_editor = "<C-b>", -- Open README editor
    clone = "<C-c>", -- Clone selected repository
    backspace = "<BS>", -- Backspace (disabled at column 0, line 2)
    preview_scroll_down = "<C-d>", -- Scroll the README preview down (stays focused in the prompt)
    preview_scroll_up = "<C-u>", -- Scroll the README preview up (stays focused in the prompt)
    preview_image = "<C-p>", -- Draw the README's image over the preview; needs images.nvim with `display.remote.enabled = true`
    help = "?", -- Show the keymap cheatsheet (normal mode only, so "?" still types in insert mode)
    toggle_favorite = "<C-f>", -- Toggle favorite for the currently selected repository
  }, -- Set an action to `false` or `""` to disable it
  favorite_mark = "\u{2605} ", -- Shown in front of a favorited row of the list (drawn, not part of the row's text); "" hides it
  prompt_prefix_symbol = " " .. "\u{f002}" .. " ", -- Symbol shown in the `prefix` field; needs a Nerd Font. Set e.g. "> " for plain terminals

  -- Borders: any border `nvim_open_win` takes, a style name or a list of pieces; "none" draws none (and no title)
  -- Unset, the viewer has a single border and the stats window a rounded one, until 'winborder' is set.
  -- `border` is named in `KNOWN` of config/init.lua, as it has no value here.
  readme_viewer = {}, -- { border = ... } of the README viewer (`prompt_keymaps.open_viewer`)
  stats = {}, -- { border = ... } of the `:Reposcope stats` window

  -- Only change the following values in your setup({}) if you fully understand the impact; incorrect values may cause incomplete data or plugin crashes.
  metrics = false,
  log_max = 1000, -- Controls the size of the log file
  notify_messages = true, -- Also record popup notifications in `:messages` (without showing them there); false for noice-like UIs
  readme_precache_count = 5, -- After a search, pre-cache READMEs for this many top results (0 disables) so scrolling needs no fetch per row
}

return defaults
