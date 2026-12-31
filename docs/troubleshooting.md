# Troubleshooting & Debugging

## Common symptoms

| Symptom | Where to look |
| --- | --- |
| The preview stays empty | The repository has no README at the expected path, or the API request failed. `:Reposcope stats` shows whether the fetch was attempted |
| `gh`-backed requests fail | `gh` has neither a configured token nor a login of its own. Set `github_token` or run `gh auth login` — see [`authentication.md`](authentication.md) |
| A README looks out of date after fast scrolling | The fetch was debounced, not the cache stale. `:Reposcope skipped-readmes` prints the count |
| A clone is refused with "already exists" although nothing was cloned | Neovim was killed during a `curl`/`wget` download and left an empty `<repo>.zip`; the message says so and names the file. If no other download is running, delete it and clone again |
| A repository never leaves `diverged` in gitsuite.nvim's `:Git dashboard` | `pull --ff-only` refuses to rewrite local history. That one needs manual attention |
| Something is missing from the environment | `:checkhealth reposcope` — see [health.md](health.md) for what each line means |

## Messages

Reposcope's notifications (errors, warnings) appear as a
small popup in the top-right corner instead of `:messages` / a more-prompt, so
a long failure such as a failed request never steals focus. The popup is
colored by level and wraps long text. Every message is also kept in a history:
`:Reposcope messages` opens it in a buffer (`q` closes) so you can yank the
full text; `:Reposcope messages clear` forgets it. The popup and history come from [`lib.nvim.notify.popup`](https://github.com/WKDSteve/lib.nvim)
(toast from ui.nvim). Without `ui.nvim`/a UI, or when `ui.notify` is enabled, the
message goes through plain `vim.notify`.

Every message is also written to `:messages` (silently, no more-prompt) unless
`notify_messages = false`. A message UI that hooks Neovim's `ext_messages`
(noice.nvim and similar) still receives that write as an `echomsg` and may show
it as its own popup — set `notify_messages = false` there.

A failed clone is the exception: it comes right after the path prompt, where a
write to `:messages` would stop at a hit-enter prompt. The popup has the line
that says why, `:Reposcope messages` everything `git` (or `gh`, `curl`, `wget`)
wrote. A login or a signed query in an address is left out of both.
A password with a bare `/` in it is not recognised there and stays visible: write
the `/` as `%2F`, as an address needs it anyway.

## Developer mode

- `:Reposcope toggle-dev` enables debug logging and internal info printing;
  `:Reposcope print-dev` reports whether it is currently on.
- `require("reposcope.utils.debug").notify(...)` is the entry point for
  developer output from your own code.
- `metrics = true` in `setup()` enables request timing and logging.
- `:Reposcope stats` displays the collected request/cache metrics for the
  session.

## Where the files are

What Reposcope writes lives under `stdpath("cache")/reposcope`, except the
favorites (below) — run
`:echo stdpath("cache") .. "/reposcope"` to see the absolute path on your
system (it differs between Linux, macOS and Windows).

| Path (relative to `stdpath("cache")/reposcope`) | Contents |
| --- | --- |
| `data/readmes/` | The file-based README cache |
| `data/readme_meta.json` | README freshness metadata (`updated_at` per cached repository) |
| `data/session.json` | The session persisted by `:Reposcope session save` |
| `data/query_stats.json` | The per-query run counts behind `:Reposcope queries` |
| `logs/request_log.json` | The request log, written when `metrics = true` |

The favorites list, including each favorite's README snapshot, is
`stdpath("data")/reposcope/favorites.json`: emptying the cache keeps it. A file
from its former place, `data/favorites.json` in the table's folder, is moved
there on first use.

The request log holds one entry per `uuid:type` — `api_success`,
`api_failed`, `cache_hit`, `filecache_hit` — and each entry carries the
`query`, the `source` (the tool or cache layer that answered: `"curl"`,
`"gh"`, `"clone"`, `"ram"`, `"file"`), the `context`, and, where one
exists, the actual request or repository `url` in its own field. `log_max`
caps its size.

It is written compact (no line breaks), so opening it directly is not very
readable. If you have [`data.nvim`](https://github.com/WKDSteve/data.nvim)
installed, `:JSON pretty` on the buffer reformats it instantly, and `:JSON
lines`/`:JSON filter` flatten it down to one `path: value` line per entry —
handy for spotting which `query` kept missing the cache.

## Forcing a fresh README

There is no per-repository refresh command. The reset is at the cache
layer, in Lua:

```lua
-- One repository (target: "both" | "ram" | "file")
require("reposcope.cache.readme_cache").clear("owner", "repo", "both")

-- Everything: RAM, file cache, and the freshness metadata
require("reposcope.cache.readme_cache").clear_all()
```

Worth knowing if you want to bind your own "force refresh this repository"
key. In the normal case staleness detection handles this on its own — see
[`configuration.md`](configuration.md#readme-caching).
