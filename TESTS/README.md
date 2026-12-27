# TESTS/

Headless spec suite. Nothing here touches the network, spawns a process, or
needs a picker backend — every spec drives a module directly and asserts on
what it returns, on the request it *would* have made, or on the lines it would
have rendered.

```
bash scripts/test.sh                 # every spec
bash scripts/test.sh --file config   # only spec files whose name contains "config"
bash scripts/test.sh --json ir.json  # also write the machine-readable result
```

The specs are run by [testing.nvim](https://github.com/WKDSteve/testing.nvim)
(configured in `.testing.lua`, dialect `h` = the project harness in
`TESTS/harness.lua`). Exit 0 is a pass; the runner prints one line per spec,
exits non-zero after reporting every spec that failed, and prints
`REPOSCOPE_TESTS_OK` as the last line of a complete green run. CI runs exactly
`scripts/test.sh`.

## lib.nvim and ui.nvim

Several modules require lib.nvim at module load, and `favorites_view.lua`
(exercised directly by `actions_spec.lua`) requires `ui.kit` the same
way, so the suite cannot run without either (nor without testing.nvim itself).
`scripts/test.sh` resolves each dependency in this order and exits 1, naming
all four places, when one is missing:

1. `$TESTING_NVIM_DIR` / `$LIB_NVIM_DIR` / `$UI_NVIM_DIR` / `$HOVER_NVIM_DIR`
2. `.deps/<name>` (what CI checks out)
3. a sibling checkout, `../<name>`
4. the lazy.nvim-managed copy under `stdpath("data")/lazy/<name>`

An override that is set but invalid is an error, never skipped. A sibling wins
over the plugin-manager copy on purpose: that one is often older than the
working checkout, and testing against a stale lib.nvim/ui.nvim gives
misleading failures.

hover.nvim is looked up the same way by `minimal_init.lua` (a missing one is
fatal there too), but only the test sheets put it on their runtimepath (see
"Test sheets" below).

## No network, no processes

The rule is absolute, and it is enforced by cutting each seam *before* the
module under test is required. Every module in this plugin binds its
dependencies to file-local upvalues at load time
(`local x = require("...").x`), so patching a field on an already-loaded module
is too late — the subject is still holding the original function. `H.with_stubs`
exists for exactly this: it replaces modules in `package.loaded`, unloads the
subject so the next `require` rebuilds it against the doubles, and afterwards
restores `package.loaded` to a whole-table snapshot so nothing leaks into a
later spec.

| Seam | Replaced in | Covers |
| --- | --- | --- |
| `lib.nvim.cross.uv.spawn_capture` | `request_tools_spec` | the only place `curl`/`gh`/`wget` reach the OS |
| `reposcope.network.request_tools.{gh,curl,wget}` | `http_client_spec` | tool selection and the auth header |
| `reposcope.network.clients.http_client` | `http_client_spec` | `api_client`'s `Accept` header and result flattening |
| `reposcope.network.clients.api_client` | `repository_fetcher_spec`, `new_search_spec`, `readme_fetcher_spec` | every search and README request |
| `reposcope.providers.*.readme.readme_fetcher` | `readme_manager_spec` | the managers' cache/freshness gating |
| `reposcope.providers.*.repositories.repository_fetcher` | `repository_manager_spec` | the managers' UUID gating |
| `reposcope.controllers.clone_executor` | `clone_spec` | the clone argv, without cloning |
| `lib.nvim.cross.run_argv` | `protection_spec` | the non-blocking shell entry point |
| `vim.ui.input` | `provider_controller_spec` | the clone-path prompt |
| `vim.health` | `health_spec` | `:checkhealth reposcope` |
| `ui.kit` | `actions_spec` | the three read-only floats, at their content boundary |

`init_spec.lua` is the one deliberate exception to "no real UI": it opens and
closes the actual Reposcope windows. Neovim builds floating windows perfectly
well headless, and a lifecycle test whose only evidence is "the double was
called" would not catch a window that fails to close.

Anything that writes to disk (README cache, favorites, session, query stats,
the request log) is redirected into a fixture directory under `TESTS/` first.
The user's real `stdpath("cache")` and `stdpath("data")` are never touched.

## The specs

The tables below group the specs by layer, smallest first, so a failure can be read
against the lowest thing that broke. They run in discovery order (sorted by path),
each file in its own nvim (`isolated = "file"`).

### Leaf utilities

| | |
| --- | --- |
| `core_utils_spec.lua` | the small pure helpers, including `ensure_string`'s handling of `vim.NIL` — what decoded JSON nulls arrive as |
| `utils_spec.lua` | `error` (the `Result` shape, and the argument-hole caveat in `safe_call`), `env`, `checks`' request-tool resolver, `os`, `debug`'s notification gate, and `progress` both with and without lib.nvim |
| `encoding_text_spec.lua` | URL encoding of the qualifier syntax, base64 round trips, and the line shaping (`center_text`, `cut_text_for_line`, `gen_padded_lines`) every window uses |
| `protection_spec.lua` | filename/path validation, `safe_mkdir`, the named-buffer registry, both debounce wrappers, and both shell entry points |

### Configuration and state

| | |
| --- | --- |
| `config_spec.lua` | the merge — `setup()` rebuilds from DEFAULTS on every call, so `setup({})` resets |
| `config_options_spec.lua` | `get_option`'s four computed answers (`request_tool`, `clone`, `logfile_path`, `cache_dir`) and the derived cache paths |
| `state_spec.lua` | the request registry's two-phase gate, the prompt's per-field text, and `ui_state`'s handles/invocation/reset surface |
| `session_state_spec.lua` | `:Reposcope session save\|restore\|clear` end to end, including a corrupt and a wrongly-typed session file |
| `new_search_spec.lua` | a new search, the start view and a provider switch forget the filter and sort mode, a refresh of the same search and a restored session apply theirs |
| `filter_and_sort_spec.lua` | filter and sort mode act together: undoing one keeps the other |
| `query_stats_spec.lua` | the persisted search-frequency counters and their stable ranking |
| `favorites_state_spec.lua` | persisted favorites: load/toggle, and that a corrupt favorites.json is backed up rather than silently discarded |
| `favorites_move_spec.lua` | favorites live under `stdpath("data")`: a file from the former place in the cache is moved once, never over a newer one |
| `favorites_provider_spec.lua` | a favorite is one provider's (and address's) repository: old files are assigned from their URL and lose nothing, and preview and clone ask the favorite's provider |
| `two_instances_spec.lua` | two Neovims on the same favorites, query statistics and README stamps: neither drops what the other wrote |

### Caches

| | |
| --- | --- |
| `repository_cache_spec.lua` | what a decoded API response turns into, what the list buffer shows, and the fields the API omits |
| `filter_full_list_spec.lua` | a new filter searches all results and not what the filter before it left over |
| `repository_cache_selection_spec.lua` | resolving the selection out of the real list buffer, and the relevance snapshot behind `:Reposcope sort relevance` |
| `readme_cache_spec.lua` | RAM/disk tiering, the path sanitiser (a name off the network cannot escape the cache directory), the freshness sidecar, clearing, and the startup warm-up |

### Network stack

| | |
| --- | --- |
| `request_tools_spec.lua` | the argv `curl`/`gh`/`wget` would have run, the credential that must not appear in it, the 20s timeout, and the success/exit-code/timeout/metrics fan-out |
| `http_client_spec.lua` | tool selection incl. the `gh`→`curl` fallback for non-GitHub hosts, the per-provider auth header, and `api_client`'s `Accept` header |
| `fake_forge_spec.lua` | the local server of the `real-curl` and `real-wget` sheets: on 127.0.0.1 only, and gone when its stdin closes or the editor that started it is killed |

### Provider layer

| | |
| --- | --- |
| `query_builder_spec.lua` | prompt input to each forge's search syntax, and that a malformed input is an empty query rather than a crash |
| `query_order_spec.lua` | the same prompt builds the same query text, whatever order its fields were filled in |
| `provider_urls_spec.lua` | the central base URLs, their override by option and environment, and the guard against a hard-wired host elsewhere |
| `provider_base_url_spec.lua` | which `base_url` is accepted, that an unusable one asks nobody, and the places that must know the host: caches, browser page, clone archive, health |
| `provider_token_spec.lua` | that no token leaves for an address the user did not approve: per provider and request tool, over argv, stdin and environment; and that no error, debug line or log entry repeats one |
| `readme_urls_spec.lua` | the three providers' README URL builders (raw host vs. API endpoint) |
| `uri_names_spec.lua` | no call of a `vim.uri_*()` function, which Neovim 0.13 deprecated |
| `repository_fetcher_spec.lua` | all three search fetchers: the URL, and every response branch (transport error, undecodable body, wrong shape, empty result set, success incl. normalization) |
| `readme_fetcher_spec.lua` | all three README fetchers: both routes, the base64 decode, and each refusal |
| `readme_manager_spec.lua` | all three README managers as one contract (UUID gating, freshness short-circuit, raw→API fallback, the "user navigated away" race), plus GitHub's private-repository shortcut |
| `repository_manager_spec.lua` | all three search managers' gating and failure handling, and the shape of every provider entrypoint |
| `clone_spec.lua` | the three argv builders, the three clone managers, `clone_info`, the executor and what a failure is told as |

### Controllers

| | |
| --- | --- |
| `controllers_spec.lua` | the list renderer, the post-search UI loader incl. the README pre-cache window, and the favourites start view |
| `provider_controller_spec.lua` | the dispatcher: the registry, the unknown-provider path, debounced README fetches with their skip counter, and the clone prompt |

### Metrics and repository maintenance

| | |
| --- | --- |
| `metrics_spec.lua` | the session counters, the bounded JSON request log, the totals read back from it, and `utils.stats`' aggregations |

### Wiring, health and the UI-facing actions

| | |
| --- | --- |
| `bindings_spec.lua` | every `:Reposcope` subcommand through a real `:` call, two-level completion through real `getcompletion()`, the keymap layer against real buffers, and the QuitPre autocmd |
| `health_spec.lua` | `:checkhealth reposcope` against a recorded `vim.health`, with the installed tools/token/images.nvim/prompt fields all scripted — so the result does not depend on the machine running the suite |
| `actions_spec.lua` | filtering, sorting, the prompt's collect/search path, `prompt_reload`, and the content of the favourites/help/filter floats |
| `readme_views_spec.lua` | the README editor and viewer: cache fallbacks, the HTML-goes-to-the-browser decision, the real viewer window and its `q` keymap |
| `preview_image_spec.lua` | `find_url`, the pure half of the README image preview: badge blocks are skipped and the first real raster URL is picked |
| `hover_spec.lua` | the hover.nvim contribution — the `owner/repo` slug test, that the cache source answers only for cached repositories, and the on-request fetch source (starts once per slug, at most four at a time, remembers failures for a while, re-asks hover only while the cursor is still on the slug, never loops on a RAM-only README, declines `..`, `__`, real paths and non-GitHub providers) |
| `list_manager_spec.lua` | `list_manager.update_list`'s deferred buffer write: the common case, and that a list buffer deleted before the scheduled write runs is skipped rather than raising |
| `list_window_spec.lua` | `list_window`'s viewport handling: `reveal_line` scrolls a selection below the fold into view |
| `ui_config_spec.lua` | `reposcope.ui.config`, the shared layout/theme singleton every `*_config` module derives its own geometry from: `recompute()`'s editor-size math, `update_layout()`'s width/height pin that survives a later `recompute()` while its own col/row override does not, and `update_theme()`'s dark/light/custom/invalid branches |
| `init_spec.lua` | `setup()` with each optional step switched off, and a real `open_ui()`/`close_ui()` round trip |
| `ui_lifecycle_spec.lua` | what is left on screen when something happens at the wrong moment: an answer after the close, a second start or close, an editor too small, a resize, a list that is gone or shorter than the selection |
| `session_restore_fields_spec.lua` | `session restore` with the UI open shows the fields of the session |
| `prompt_input_line_spec.lua` | a prompt field gets its input line back after `dd` or a joining `<BS>` |
| `prompt_field_cursor_spec.lua` | going back to a prompt field puts the cursor behind its text |
| `readme_editor_unmodified_spec.lua` | the buffer the README editor fills is not marked as modified |

## Findings pinned here

One defect is pinned with `BUG:`-marked assertions rather than fixed, so a change to it is a deliberate one. It is
described in full at the assertion; in short:

- **`utils/protection.lua` — `is_valid_path(path)` raises when its documented
  optional second argument is omitted.** `filename` is never assigned, the
  `nec_filename == false` early return does not fire for `nil`, and the error
  path concatenates the nil. No in-repo caller today; it is public API all the
  same. Pinned in `protection_spec.lua`.

Two further oddities are pinned as *documented behaviour*, not defects: the
GitHub search fetcher's "N repositories received" message collapses to the bare
count (`..` binds tighter than `or`), and `close_ui()` leaves dead buffer
handles in `ui_state.buffers` — harmless, because every reader validates first.

Two other defects this list used to carry here are fixed, not pinned, as of
the two commits right after this suite's initial round: `repository_fetcher.lua`
(GitHub and Codeberg) raising on a `vim.json.decode("null")` body is now the
same `type(parsed) ~= "table"` check the GitLab fetcher always used, and
GitLab's `PRIVATE-TOKEN` traveling in curl's argv was `lib.nvim`'s bug, fixed
upstream and caught up with here. Both specs now assert the corrected
behaviour instead of the old bug report — see `repository_fetcher_spec.lua`
and `request_tools_spec.lua`.

## Deliberately not covered

- **`@types/aliases.lua` and `@types/classes/*.lua`** (10 files) — pure
  `---@meta` annotations, no runtime code.
- **`plugin/reposcope.lua`** — a three-line `vim.health.registry` guard with no
  branch worth asserting; `health_spec.lua` covers what it registers.
- **`config/DEFAULTS.lua`** — a declarative table. Its values are asserted
  indirectly by every fallback in `config_spec`/`config_options_spec`.
- **`state/ui/stats_popup.lua`** — a two-field holder table.
- **`utils/spawn_env.lua`** — a single re-export of `lib.nvim.cross.run.env`;
  that it is what reaches the child is asserted in `request_tools_spec`.
- **`utils/stats.lua`'s `show_stats`/`close_stats`** — window choreography over
  `lib.nvim.window`; the two aggregations they display are covered in
  `metrics_spec`.
- **The window-building half of `ui/`** — `background_window`,
  `list/init`, `preview/{init,manager,window,banner}`,
  `prompt/{init,buffers,layout,manager,focus,list_navigate,autocmds}` and the
  `*_config` geometry modules. These are `nvim_open_win` choreography with no
  return value to assert; `init_spec.lua` drives all of them end to end via a
  real `open_ui()`/`close_ui()` round trip, and the parts with real logic
  (`list_window`'s viewport, `list_manager.update_list`'s deferred write,
  `prompt_config`'s field normalization, `prompt_input`'s collection) have
  their own specs.
- **`ui/preview/preview_image.lua` beyond `find_url`** — drawing needs
  images.nvim with remote images enabled and a real terminal graphics
  protocol.
- **The real requests and the real `git`** — every branch *around* them is
  covered through the seams listed above; only the syscall itself is absent,
  on purpose. `curl` and `wget` do run against a local server in two test
  sheets (below).

## Test sheets

`TESTS/sheets/*.sheet.lua` are the live checks of the hand checklist
(`ALL/manual-test-checklists/reposcope.md` in the tasks vault), written as
data for testing.nvim's `testing.sheet` (its `docs/SHEETS.md`) and run by
`sheets_spec.lua`, each in a child editor that is driven through the real
`:Reposcope` command and the real keys. Unlike the specs they do spawn that
child, but they never reach a host on the network either: `sheets/_helpers.lua` replaces the
three request tools with a fake that answers from a fixture and records every
URL, points `stdpath("cache")` and `stdpath("data")` at temp directories (no real
favorites, sessions or READMEs are read or written) and records what would go to the
browser. The hover sheets run the real hover.nvim: `minimal_init.lua` finds it
like the other dependencies but leaves it off the runtimepath of the specs.
Two sheets start the real request tools: `reposcope-real-curl.sheet.lua` and
`reposcope-real-wget.sheet.lua` talk to `sheets/fixtures/fake_forge.lua`, a small HTTP server on 127.0.0.1
(the app `fake-forge` of `sheets.apps` in `.testing.lua`), through
`providers.<name>.base_url`. The server logs every request with its headers, so
the sheets see what really left. `sheets/_own_instance.lua` keeps the proxy
variables and the `~/.curlrc`, `~/.wgetrc` and `~/.netrc` of the machine out of
it. Without its program a sheet is a skip with the reason, also in CI;
`reposcope-real-gh.sheet.lua` is always one, because `gh` cannot talk to a plain
local server.
`reposcope-archive-curl.sheet.lua` and `reposcope-archive-wget.sheet.lua` download
clone archives from the same server, which answers a branch it does not have with
an HTML error page.
`reposcope-clone-dashboard.sheet.lua` and `reposcope-clone-terminal-repos.sheet.lua`
clone from a bare repository in a temp folder (`sheets/_hosted.lua`) while the
panel of the real gitsuite.nvim or terminal.nvim is open.
`reposcope-clone-fail.sheet.lua` lets a clone from there fail.
`sheets/minit-listeners.lua` finds gitsuite.nvim and terminal.nvim (`$GITSUITE_NVIM_DIR`,
`$TERMINAL_NVIM_DIR`, `.deps/`, beside this checkout); without one its sheet is a
skip, which it is in CI.
What only a person can check (a real search with a token, cloning from the real hosts,
the `<C-p>` image) stays in the checklist.

## Adding a spec

Write `TESTS/<name>_spec.lua` returning `function(H) ... end` and add it to the
table of its layer above; testing.nvim discovers it by its suffix. Every spec file
runs in its own nvim (`isolated = "file"`), so no spec may rely on another having
run first. `H` is the harness:

- assertions: `eq`, `ok`, `falsy`, `contains`, `excludes`, `has`, `lacks`
  (`has`/`lacks` are for list membership, e.g. argv tables)
- `with_stubs(stubs, reload, fn)` — see "No network, no processes" above
- `fixture(name)` — a scratch directory inside the repository, plus its cleanup
- `read(path)` — a file back as one string
- `index_of(list, value)`, `drain(ticks)` — argv lookups, and yielding to the
  scheduler so a `vim.schedule`d effect has happened
