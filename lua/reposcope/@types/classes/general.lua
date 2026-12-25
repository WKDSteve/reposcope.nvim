---@module 'reposcope.@types.classes.general'
---@brief General-purpose class definitions used across Reposcope
---@description
--- This module defines shared class structures for modules that do not have
--- dedicated type or class definition files. It is primarily intended for
--- lightweight functional modules that don't warrant their own types file.
--- All general-purpose or fallback class annotations should be placed here
--- to ensure consistent typing throughout the project.

---@class UIInitModule Functions to start and close the Reposcope UI
---@field setup fun(opts: table|nil): nil Initializes the UI and performs prechecks
---@field open_ui fun(): nil Opens the Reposcope UI: Captures caller position, calls the window factory functions and sets keymaps
---@field close_ui fun(): nil Closes the Reposcope UI: Set focus back to caller position, close all windows and unset keymaps
---@field setup_ui_close fun(): nil Sets up an AutoCmd for automatically closing all related UI windows (Reposcope UI)
---@field remove_ui_autocmd fun(): nil Removes the AutoCmd for automatically closing all related UI windows (Reposcope UI)

---@class UIKeymapsModule
---@field set_ui_keymaps fun(): nil Applies all UI-related keymaps
---@field unset_ui_keymaps fun(): nil Removes all UI-related keymaps
---@field set_prompt_keymaps fun(): nil Applies all prompt-related keymaps
---@field unset_prompt_keymaps fun(): nil Removes all prompt-related keymaps
---@field set_clone_keymaps fun(): nil Applies all clone-related keymaps
---@field unset_clone_keymaps fun(): nil Removes all clone-related keymaps
---@field set_user_keymaps fun(map_cfg?: table, opts?: table): nil Sets user keymaps for opening/closing Reposcope
---@field list_active_prompt_keymaps fun(): { action: PromptKeymapAction, lhs: string[], mode: string|string[], desc: string }[] Lists currently active prompt keymaps, grouped by action, in a stable display order

---@class ReposcopeHealthModule
---@field check fun(): nil Performs a health check for reposcope.nvim environment

---@class CloneInfoLookupModule Extracts {name, url} for the currently selected repository (provider-agnostic)
---@field get_clone_informations fun(): CloneInfo|nil

---@class CloneExecutorModule Executes a clone argv[] and records metrics (provider-agnostic)
---@field execute fun(cmd: string[], uuid: string, repo_name: string, repo_url?: string, repo_path?: string): nil

---@class CloneFailureModule What a failed clone is told as
---@field redact fun(text: string): string Without the login and the query of an address
---@field summary fun(output: string): string The one line that says what went wrong

---@class RepoUpdaterModule Bulk git fetch+pull for all repos in a directory (provider-agnostic)
---@field update_all fun(path: string|nil, on_complete?: fun(updated: integer, errors: string[]): nil): nil

---@class RepoActionsModule Single-repository git push/pull/fetch/update, triggered interactively
---@field push fun(repo: string, on_done: fun(ok: boolean, err: string|nil): nil): nil
---@field pull fun(repo: string, on_done: fun(ok: boolean, err: string|nil): nil): nil
---@field fetch fun(repo: string, on_done: fun(ok: boolean, err: string|nil): nil): nil
---@field update fun(repo: string, on_done: fun(ok: boolean, err: string|nil): nil): nil

---@class RepositoryUILoaderModule Populates the list UI and triggers a README load after a search (provider-agnostic)
---@field load_ui_after_fetch fun(): nil
