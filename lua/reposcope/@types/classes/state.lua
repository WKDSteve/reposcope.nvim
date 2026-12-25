---@module 'reposcope.@types.classes.state'
---@brief Shared class definitions for UI, request, and popup state

---@class PopupsStateManagerModule
---@field stats StatsPopupState State for buffer and window for the stats popup

---@class StatsPopupState
---@field buf Reposcope.Buffer Buffer of the stats popup
---@field win Reposcope.Window of the stats popup

---@class PromptStateManagerModule
---@field set_field_text fun(field: string, text: string): nil Sets the current input text for a given prompt field
---@field get_field_text fun(field: string): string Retrieves the input text for a given prompt field

---@class PromptInputMap
---@field [PromptField] string?

---@class UIStateManagerModule
---@field invocation UIStateInvocation Invocation editor state before UI activation
---@field capture_invocation_state fun(): nil Captures the current window and cursor position for later restoration
---@field get_invocation_win fun(): number|nil Returns the window ID of the invocation state
---@field get_invocation_cursor fun(): UIStateCursor Returns the cursor position of the invocation state
---@field reset fun(tbl?: "buffers"|"windows"|"invocation"): nil Resets part or all of the UI state (default: all)
---
-- Buffers and windows
---@field buffers UIStateBuffers Buffer handles by role
---@field windows UIStateWindows Window handles by role
---@field get_buffers fun(): number[]|nil Returns all active buffer handles (if any)
---@field get_valid_buffer fun(buf_name: string): number|nil Returns the buffer number if valid and tracked
---@field get_windows fun(): number[]|nil Returns all active window handles (if any)
---
-- List UI State
---@field list UIStateList List-specific UI state (e.g. selection)
---@field is_closed fun(): boolean Whether the UI is not open (before the first start, after a close)
---@field set_closed fun(val: boolean): nil Told by open_ui/close_ui
---@field is_list_populated fun(): boolean Returns true if the list UI was populated at least once
---@field set_list_populated fun(val: boolean): nil Sets internal flag indicating list was populated

---@class UIStateInvocation
---@field win Reposcope.Window window ID before UI was opened
---@field cursor UIStateCursor cursor position before UI was opened

---@class UIStateCursor
---@field row integer|nil
---@field col integer|nil

---@class UIStateBuffers
---@field backg Reposcope.Buffer
---@field preview Reposcope.Buffer
---@field prompt PromptBufferMap|nil
---@field prompt_prefix Reposcope.Buffer
---@field list Reposcope.Buffer
---@field readme_viewer Reposcope.Buffer

---@class UIStateWindows
---@field backg Reposcope.Window
---@field preview Reposcope.Window
---@field prompt table|nil
---@field prompt_prefix Reposcope.Window
---@field list Reposcope.Window
---@field readme_viewer Reposcope.Window

---@class UIStateList
---@field last_selected_line integer|nil The last selected line number in the list

---@class RequestStateManagerModule
---@field register_request fun(uuid: string): nil Registers a new UUID in an inactive state
---@field start_request fun(uuid: string): nil Marks a registered UUID as active
---@field end_request fun(uuid: string): nil Marks a UUID request as completed
---@field is_registered fun(uuid: string): boolean Returns true if the UUID was registered
---@field is_request_active fun(uuid: string): boolean Returns true if UUID is active
---@field begin_search fun(): integer Marks the start of a repository search; the answers of all earlier ones are late from here on
---@field is_latest_search fun(search: integer): boolean Whether no later search was started and the provider is still the one asked
---@field clear_all_requests fun(): nil Clears all tracked UUID requests

---@class SessionStateModule
---@field save fun(): boolean Gathers the current search context and writes it to the session file
---@field restore fun(): boolean Reads the persisted session (if any) and re-applies it
---@field clear fun(): boolean Removes the persisted session file, if any

---@class SessionData
---@field provider string
---@field fields PromptField[]
---@field input table<string, string>
---@field query string
---@field filter_text string
---@field sort_mode "name"|"owner"|"stars"|"relevance"

---@class FavoritesStateModule
---@field load fun(): FavoriteRepo[] Loads favorites from disk (cached after first call)
---@field is_favorite fun(owner: string, name: string, src?: RepoSource): boolean Checks whether a repository is favorited (default source: the active provider)
---@field toggle fun(repo: Repository): boolean Toggles a repository's favorite status; returns the new state
---@field list fun(): FavoriteRepo[] Returns a deep copy of the persisted favorites list
---@field clear_all fun(): nil Removes all favorites

---@class QueryStatsModule
---@field load fun(): table<string, integer> Loads query run-counts from disk (cached after first call)
---@field record fun(query: string): nil Increments the persisted run-count for `query`
---@field top fun(n: integer): { query: string, count: integer }[] Returns the top `n` queries by run count, most-frequent first
---@field clear_all fun(): nil Removes all recorded query stats
