# Bindings Reference

Complete reference of all keymaps, user commands, and autocommands defined by
Reposcope.

## Table of Contents

- [1. Keymaps](#1-keymaps)
  - [1.1 Global (user-configurable)](#11-global-user-configurable)
  - [1.2 Prompt buffers](#12-prompt-buffers)
  - [1.3 Close-UI (all Reposcope buffers)](#13-close-ui-all-reposcope-buffers)
  - [1.4 Component-local](#14-component-local)
- [2. User Commands](#2-user-commands)
- [3. Autocommands](#3-autocommands)

---

## 1. Keymaps

### 1.1 Global (user-configurable)

Defined in [`lua/reposcope/bindings/keymaps.lua`](../lua/reposcope/bindings/keymaps.lua)
(`set_user_keymaps`), sourced from `config.keymaps` /
`config.keymap_opts` (see [`lua/reposcope/config/init.lua`](../lua/reposcope/config/init.lua)).
Mode: `n` (normal). Set `keymaps.open`/`keymaps.close` to `false` or `""` to
disable that mapping entirely.

| Key            | Action           | Default option    |
| -------------- | ---------------- | ------------------ |
| `<leader>rs`   | Open Reposcope   | `keymaps.open`     |
| `<leader>rc`   | Close Reposcope  | `keymaps.close`    |

Both keys and `silent`/`noremap`/`nowait` options can be overridden via `setup({ keymaps = {...}, keymap_opts = {...} })`;
other `keymap_opts` entries are ignored and reported.

### 1.2 Prompt buffers

Defined in [`lua/reposcope/bindings/keymaps.lua`](../lua/reposcope/bindings/keymaps.lua)
(`set_prompt_keymaps`), sourced from `config.prompt_keymaps`. Applied
buffer-local to all prompt field buffers (`ui_state.buffers.prompt`). Each
action can be rebound to a different key (or a list of keys), or disabled by
setting it to `false`/`""` in `setup({ prompt_keymaps = {...} })`.

| Action                 | Default key(s)                | Mode   | Description                                          |
| ---------------------- | ------------------------------ | ------ | ------------------------------------------------------ |
| `confirm`              | `<CR>`                         | i      | Confirm prompt input (`prompt_input.on_enter`)          |
| `nav_up`               | `<Up>`                         | n, i   | Navigate list up + fetch README for selected entry. A count moves that many entries (normal mode) |
| `nav_down`             | `<Down>`                       | n, i   | Navigate list down + fetch README for selected entry. A count moves that many entries (normal mode) |
| `focus_next`           | `<C-w>`, `<C-l>`, `<Tab>`      | n, i   | Focus next prompt field                                 |
| `focus_prev`           | `<C-h>`, `<S-Tab>`             | n, i   | Focus previous prompt field                             |
| `open_viewer`          | `<C-v>`                        | n, i   | Open README viewer                                      |
| `open_editor`          | `<C-b>`                        | n, i   | Open README editor                                      |
| `clone`                | `<C-c>`                        | n, i   | Clone selected repository (prompt for target dir, with directory completion; it names the repository, and that one is cloned even when the selection moves meanwhile) |
| `backspace`            | `<BS>`                         | n, i   | Backspace (disabled at column 0, line 2 of prompt)       |
| `preview_scroll_up`    | `<C-u>`                        | n, i   | Scroll the README preview up, without leaving the prompt |
| `preview_scroll_down`  | `<C-d>`                        | n, i   | Scroll the README preview down, without leaving the prompt |
| `preview_image`        | `<C-p>`                        | n, i   | Draw the README's screenshot over the preview — needs [images.nvim](https://github.com/WKDSteve/images.nvim) with `display.remote.enabled = true` |
| `help`                 | `?`                            | n      | Show the `?` keymap cheatsheet (normal mode only, so `?` still types in insert mode) |
| `toggle_favorite`      | `<C-f>`                        | n, i   | Toggle favorite for the currently selected repository: the row gets `favorite_mark` (default `★`) and a short notice (see `:Reposcope favorites`) |

**A count on `nav_up`/`nav_down`** moves that many entries at once, clamped
to the list bounds. Handled inside `navigate_list_in_prompt` itself — one
call moves `v:count1` rows — so the README is fetched once, after the move,
rather than once per intermediate entry. `v:count` is 0 in insert mode, where
these keys are also bound, so the behaviour there is unchanged.

All prompt keymaps carry a `desc` so they are picked up automatically by
[which-key](https://github.com/folke/which-key.nvim) if it's installed — no
extra registration needed. `reposcope.bindings.keymaps.list_active_prompt_keymaps()`
is the single source of truth both the `?` cheatsheet (`ui/actions/help_view.lua`)
and this table are derived from.

### 1.3 Close-UI (all Reposcope buffers)

Defined in [`lua/reposcope/bindings/keymaps.lua`](../lua/reposcope/bindings/keymaps.lua)
(`set_close_ui_keymaps`). Applied to background, preview, list, and all
prompt buffers.

| Key      | Mode         | Action                       |
| -------- | ------------ | ---------------------------- |
| `<Esc>`  | n            | Close Reposcope UI            |
| `<Esc>`  | i, t, v      | Switch to normal mode         |
| `<C-w>`  | n            | Close Reposcope UI            |
| `<C-w>`  | i, t, v      | No-op (`<Nop>`, disabled)     |

The prompt keymaps (1.2) are set after these and win in the prompt buffers. By
default `prompt_keymaps.focus_next` has `<C-w>`: in a prompt field it goes to
the next field (n, i) and closes the UI only from the list, the preview and the
background. With other keys for `focus_next`, `<C-w>` closes the UI from the
prompt fields, too (n).

### 1.4 Component-local

Not part of `set_ui_keymaps()` — each is set/unset by its own component
whenever it opens/closes.

| Key           | Mode | Where                                       | Action                                                    |
| ------------- | ---- | -------------------------------------------- | ---------------------------------------------------------- |
| `q`           | n    | [`ui/actions/readme_viewer.lua`](../lua/reposcope/ui/actions/readme_viewer.lua) (`nvim_buf_set_keymap`) | Closes the README viewer, restores prompt autocmds + prompt keymaps |
| `q`, `<Esc>`  | n    | [`utils/stats.lua`](../lua/reposcope/utils/stats.lua) | Closes the stats popup buffer/window                        |
| `q`, `<Esc>`  | n    | [`ui/actions/help_view.lua`](../lua/reposcope/ui/actions/help_view.lua) (via `ui.kit`'s `nice_quit`) | Closes the `?` keymap cheatsheet |
| `q`, `<Esc>`  | n    | [`ui/actions/favorites_view.lua`](../lua/reposcope/ui/actions/favorites_view.lua) (`ui.kit`'s viewer) | Closes the `:Reposcope favorites` popup |
The multi-repo git dashboard's own component-local keys (`m`/`M`/`p`/`P`/`f`/
`gp`/`gP`/`gf`/`gu`/`S`/`L`/`s`/`r`/`R`/`y`/`?`) moved along with the feature
itself to gitsuite.nvim's `:Git dashboard` — see that plugin's
[BINDINGS.md](https://github.com/WKDSteve/gitsuite.nvim/blob/main/docs/BINDINGS.md).

---

## 2. User Commands

Defined in [`lua/reposcope/bindings/usrcmds.lua`](../lua/reposcope/bindings/usrcmds.lua)
as subcommands of the single dispatcher `:Reposcope <subcommand> [args]`.
Running `:Reposcope` with no arguments prints this list. Tab-completion is
available for subcommand names and, where noted, their arguments.

| Subcommand         | Args                  | Description                                                           |
| ------------------- | --------------------- | ---------------------------------------------------------------------- |
| `start`             | –                      | Open the Reposcope UI                                                  |
| `close`             | –                      | Close all Reposcope windows and buffers                                |
| `prompt`            | `[field ...]`          | Reload visible prompt fields (default: `keywords owner language`)      |
| `sort`              | –                      | Open an interactive menu to sort the repository list                   |
| `filter`            | `[text]`               | Filter the repository list by substring (no args resets the list). Completes against the names and owners in the results of the search |
| `filter-prompt`     | –                      | Open a floating prompt to filter repositories interactively            |
| `filter-clear`      | –                      | Clear the active filter and show the full list again                   |
| `providers`         | –                      | List available providers and mark the active one                      |
| `session`           | `save`\|`restore`\|`clear` | Save, restore, or clear the persisted search session (provider, prompt input, query, filter, sort) |
| `favorites`         | `list`\|`clear`        | List favorited repositories in a popup, or clear all favorites        |
| `queries`           | `list`\|`clear`        | Show your top-10 most-frequent search queries, or clear the stats     |
| `stats`             | –                      | Display collected request stats and metrics                           |
| `skipped-readmes`   | –                      | Print the number of debounced (skipped) README fetches                |
| `messages`          | `clear`                | Show reposcope's message history in a buffer (yankable); `clear` forgets it |
| `toggle-dev`        | –                      | Toggle developer mode (debug logging, internal info)                  |
| `print-dev`         | –                      | Print whether developer mode is currently active                      |

`favorites`/`queries` are backed by
[`state/favorites_state.lua`](../lua/reposcope/state/favorites_state.lua) and
[`state/query_stats.lua`](../lua/reposcope/state/query_stats.lua) — both
single-JSON-file persistence following the same conventions as
`state/session_state.lua`; favorites live under `stdpath("data")`, query stats
under the plugin's cache directory. A favorite snapshots the
repository's metadata plus its README content (if already cached) at the
moment it's toggled, so viewing it later needs no live re-fetch. Query stats
are recorded automatically on every real search (`prompt_input.on_enter`) —
no opt-in needed, since it's local-only.

---

## 3. Autocommands

### Global

Defined in [`lua/reposcope/bindings/autocmds.lua`](../lua/reposcope/bindings/autocmds.lua),
registered via `reposcope.init`'s `setup_ui_close`.

| Event     | Pattern                | Group | Action                                                        |
| --------- | ----------------------- | ----- | ---------------------------------------------------------------- |
| `QuitPre` | (checked in callback)  | –     | If the closed window's buffer name matches `reposcope://*`, closes the whole UI |

### Prompt

Defined in [`lua/reposcope/ui/prompt/prompt_autocmds.lua`](../lua/reposcope/ui/prompt/prompt_autocmds.lua),
group `reposcope_prompt_autocmds` (cleared/recreated on setup, removed on `cleanup_autocmds`).

| Event(s)                                                    | Action                                                             |
| ------------------------------------------------------------ | ---------------------------------------------------------------------- |
| `TextChangedI`, `TextChangedP`, `TextChanged`                 | Reads line 2 of the active prompt buffer, stores it as that field's text |
| `CursorMoved`, `CursorMovedI`, `InsertEnter`, `InsertLeave`   | Locks the cursor to line 2 of the current prompt buffer                  |

### README viewer

A buffer-local, one-shot `BufWipeout` autocommand on the viewer buffer
([`ui/actions/readme_viewer.lua`](../lua/reposcope/ui/actions/readme_viewer.lua)) restores the
prompt keymaps and autocommands however the viewer is closed.

### Events Reposcope fires

| Event  | Pattern           | When                                                          |
| ------ | ----------------- | ------------------------------------------------------------- |
| `User` | `ReposcopeCloned` | After a successful `git` or `gh` clone; `data = { path, url }` |
