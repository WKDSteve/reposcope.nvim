# UI

The list/prompt/preview/background windows, their keymaps, colors, and the
help system built on top of them.

## Full UI (list, prompt, preview, background) in dynamic layout

Four coordinated floating windows — repository list, input prompt, README
preview, and a background layer — laid out and resized together, opened by
a single command and torn down together on close.

- **Module:** `ui/list/list_window.lua`, `ui/prompt/*`,
  `ui/preview/preview_window.lua`, `ui/background/background_window.lua`,
  `controllers/repository_ui_loader.lua`
- **Config:** `layout` (default `"default"`)
- **Usercmds:** `:Reposcope start` / `:Reposcope close` (see
  [commands.md](../commands.md))

## Filtering and sorting the result list

The list a search produced can be narrowed and reordered without
re-querying the provider. `:Reposcope filter {text}` is a
case-insensitive substring over `owner/name: description` and completes
against the names and owners in the results — the only candidates that
can match anything — so narrowing does not start with a guess.
`filter-prompt` is the same filter entered in a floating input,
`filter-clear` restores the full list, and `:Reposcope sort` opens a
selection menu for the sort mode. The two act together: `relevance` keeps
the filter, and clearing the filter keeps the sort mode. Both the active filter text and the sort
mode are part of what a saved session restores.

A new search (another query, or another provider) starts without them: its
results come unfiltered and in relevance order. `<CR>` on an unchanged prompt
refreshes the same search and applies the filter and sort mode again.

- **Module:** `ui/actions/filter_repos.lua`,
  `ui/actions/filter_prompt.lua`, `ui/actions/sort_prompt.lua`,
  `controllers/list_controller.lua`
- **Usercmds:** `:Reposcope filter [text]`, `:Reposcope filter-prompt`,
  `:Reposcope filter-clear`, `:Reposcope sort` (see
  [commands.md](../commands.md#repository-list-sorting--filtering))

## Viewer/editor for README content

`<C-v>` opens the currently previewed README fullscreen for reading (or in
the system browser if the content looks like HTML); `<C-b>` instead drops
it into a hidden, named scratch buffer for scripting/exporting.

- **Module:** `ui/actions/readme_viewer.lua` (`M.open_viewer`),
  `ui/actions/readme_editor.lua` (`M.open_editor`)
- **Keymaps:** `<C-v>` (viewer), `<C-b>` (editor) — see
  [BINDINGS.md](../BINDINGS.md#1-keymaps)

## Help docs via `:h reposcope`

Full `:help`-integrated documentation shipped as a real Vim help file.

- **Module:** `doc/reposcope.txt`
- **Usercmds:** `:h reposcope`

## `?` keymap cheatsheet, generated from the same table that drives the actual bindings

Pressing `?` shows a popup listing every active prompt keymap and its
action, built from the exact same `ACTION_ORDER`/keymap table
`bindings/keymaps.lua` uses to bind the keys — so the cheatsheet can never
drift out of sync with what is actually bound.

- **Module:** `ui/actions/help_view.lua` (`M.show`), `bindings/keymaps.lua`
  (`ACTION_ORDER`)
- **Keymaps:** `?` (normal mode only) — see
  [BINDINGS.md](../BINDINGS.md#1-keymaps)

## Scroll the README preview (`<C-u>`/`<C-d>`) without leaving the prompt

Scrolls the preview window up/down while keeping keyboard focus in the
prompt, so browsing a long README needs no window switch.

- **Module:** `ui/prompt/prompt_manager.lua`, `ui/preview/preview_manager.lua`
- **Config:** `prompt_keymaps.preview_scroll_up`/`preview_scroll_down`
  (default `<C-u>`/`<C-d>`)

## README image in the preview (`<C-p>`, needs images.nvim)

Draws the screenshot or demo GIF a repository's README references over the
preview pane, instead of leaving the reader with link text. A soft dependency:
without [images.nvim](https://github.com/WKDSteve/images.nvim) everything
else works unchanged, and the key says what is missing.

**It is a keypress rather than part of the preview, and that came out of a
measurement** (2026-08-29, 25 repositories — 20 widely-used Neovim plugins and
five of this author's):

| | |
|---|---|
| carried a real image once badges were excluded | 8 of 25 |
| cost of the ones that did | 883 ms and 232 kB on average, 925 kB worst case |
| cost of finding out there is none | nothing |

Detection reads the README that `readme_cache` already holds, so the
two-thirds case with no image is answered locally, with no request and no
latency. Only an explicit `<C-p>` ever reaches the network.

The image itself lands in images.nvim's own SHA256-keyed cache, so a second
look at the same repository costs nothing either. This feature adds no cache
of its own — there is nothing left for one to hold.

Badges are excluded (shields.io and the rest), and only raster formats are
accepted: SVG display would make ImageMagick a requirement for the common
path, and badges are overwhelmingly SVG, so the two rules reinforce each
other. Relative paths (`./assets/demo.png`) are not resolved — measured at one
repository in 25, and that one carried an absolute URL as well.

The rejected alternative is recorded because it is the obvious thing to reach
for next: GitHub's **social preview card** (`opengraph.githubassets.com`)
allows 100 unauthenticated requests per IP and then answers `429` with
`Retry-After: 900`. `readme_precache_count` alone spends 5 of those per
search.

- **Module:** `ui/preview/preview_image.lua` (`M.find_url`, `M.show`, `M.clear`)
- **Config:** `prompt_keymaps.preview_image` (default `<C-p>`); needs
  images.nvim's own `display.remote.enabled = true`
- **Keymaps:** `<C-p>` — see [BINDINGS.md](../BINDINGS.md)
- **Health:** `:checkhealth reposcope` reports whether images.nvim is present,
  whether remote images are on, and the effective download cap

## List/preview highlight colors sourced from the active colortheme

List selection/text colors and preview highlighting read from the active
colortheme instead of fixed hex values, so a colorscheme switch via
`ui.config.update_theme()` is reflected without any Reposcope-specific
configuration.

- **Module:** `ui/config.lua` (`colortheme`, `update_theme`),
  `ui/list/list_config.lua`, `ui/preview/preview_config.lua`,
  `ui/background/background_config.lua`

## Configurable `prefix` field symbol (`prompt_prefix_symbol`)

The icon shown in the prompt's `prefix` field is a plain config string, so
a Nerd Font glyph can be swapped for `"> "` or anything else on terminals
without icon font support.

- **Config:** `prompt_prefix_symbol` (default a Nerd Font icon)

## Favorite repositories with persisted metadata + README snapshot (`<C-f>`, `:Reposcope favorites`)

Toggling a favorite snapshots the repository's metadata (owner, name,
description, URL, stars) and its README content (if already cached), so
viewing a favorite later needs no live re-fetch. Persisted as JSON under
`stdpath("data")`, so emptying the cache keeps the favorites.

- **Module:** `state/favorites_state.lua`, `ui/actions/favorites_view.lua`
- **Keymaps:** `<C-f>` (toggle) — see
  [BINDINGS.md](../BINDINGS.md#1-keymaps)
- **Usercmds:** `:Reposcope favorites list|clear` (see
  [commands.md](../commands.md))

## Start view — show favorites immediately on open instead of an empty prompt

`:Reposcope start` populates the repository list from persisted favorites
right away when any exist, feeding them through the same
`repository_cache`/`list_controller` path a real search result would use —
list navigation, preview, sorting and filtering all work identically on
this start view. It starts without the filter and sort mode of the last
search, and a filter or sort mode set on it is not part of a saved session,
which holds the last search.

- **Module:** `controllers/start_view_controller.lua`
  (`M.show_favorites_if_any`)
- **Config:** none — automatic whenever favorites exist.
