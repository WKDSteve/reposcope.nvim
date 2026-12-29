---@module 'reposcope.@types.aliases'
---@brief Global type aliases for Reposcope

---@alias ListValueTypes "string" | "number" | "boolean" | "table" | "any"

---@alias ErrorType
---| "UnexpectedError"
---| "InvalidStateError"
---| "InvalidQueryError"
---| "NetworkError"
---| "FileReadError"
---| "JsonDecodeError"

---@alias ConfigOptionKey
---| "prompt_fields"
---| "provider"
---| "preferred_requesters"
---| "request_tool"
---| "github_token"
---| "gitlab_token"
---| "codeberg_token"
---| "providers"
---| "results_limit"
---| "layout"
---| "clone"
---| "hover"
---| "keymaps"
---| "keymap_opts"
---| "prompt_keymaps"
---| "prompt_prefix_symbol"
---| "metrics"
---| "cache_dir"
---| "logfile_path"
---| "log_max"
---| "notify_messages"
---| "readme_precache_count"
---| "readme_viewer"
---| "stats"

---@alias PromptField # The field key (e.g. "keywords", "owner")
---| "prefix"
---| "keywords"
---| "owner"
---| "language"
---| "topic"
---| "stars"

---@class PromptBufferMap
---@field prefix Reposcope.Buffer
---@field keywords Reposcope.Buffer
---@field owner Reposcope.Buffer
---@field language Reposcope.Buffer
---@field topic Reposcope.Buffer
---@field stars Reposcope.Buffer

---@alias RequestToolName
---| "gh"
---| "curl"
---| "wget"

---@alias PromptKeymapAction # A configurable prompt-buffer action (see `keymaps.lua`)
---| "confirm"
---| "nav_up"
---| "nav_down"
---| "focus_next"
---| "focus_prev"
---| "open_viewer"
---| "open_editor"
---| "clone"
---| "backspace"
---| "preview_scroll_up"
---| "preview_scroll_down"
---| "preview_image"
---| "help"
---| "toggle_favorite"

--- The UI layout. Only `"default"` is built; `setup()` reports any other value and keeps the default.
---@alias LayoutType
---| "default"

---@alias Reposcope.Buffer integer|nil
---@alias Reposcope.Window integer|nil

---@alias Query string # A query attached from prompt input fields and build to request provider

---@alias RequestMetricsData { successful: number, failed: number, cache_hitted: number, fcache_hitted: number }
---@alias UUID string A string in the format XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX (hexadecimal UUID)

---@alias ReadmeURLs { raw: string, api: string }

---@alias PromptInput string # The user-entered value

---@alias RepositoryApiResult { total_count: number, items: Repository[] }
