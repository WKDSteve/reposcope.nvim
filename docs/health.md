# Health check

```vim
:checkhealth reposcope
```

Reposcope ships a health provider ([`lua/reposcope/health.lua`](../lua/reposcope/health.lua))
that reports what it found in the environment. Everything it checks is a
runtime fact, so it is the fastest answer to "why is nothing happening" —
see [troubleshooting.md](troubleshooting.md) for the symptoms it does not
cover.

## What it reports

| Check | What a failure means |
| --- | --- |
| lib.nvim / ui.nvim installed | An `ERROR` names the missing plugin to install; both are required (see [requirements.md](requirements.md)), so the check stops there. ui.nvim's kit is built on lib.nvim, so without lib.nvim only lib.nvim is reported |
| Core modules loadable | An `ERROR` here means the plugin itself failed to load; nothing below it will be meaningful. Check `:messages` for the Lua error |
| `gh` / `curl` / `wget` installed | Each missing binary is reported individually. At least one must be present — that case is called out separately as its own `ERROR` |
| Configured request tool | The tool in use. A `request_tool` that is unknown or not installed is first replaced by the first installed one of `preferred_requesters`, so a `WARN` only shows when there is nothing to switch to and the value is not `gh`, `curl` or `wget`. See [configuration.md](configuration.md) |
| `GITHUB_TOKEN` set | `WARN` only: requests work without it, at GitHub's lower anonymous rate limit unless `gh` has its own login — see [authentication.md](authentication.md). Only the environment variable is checked, not `github_token` |
| Own instances | Only for a provider with a `base_url`: where it is, and whether its token is sent there (`INFO` with the reason when not). `ERROR` when the address cannot be used; nothing is requested from that provider then. See [configuration.md](configuration.md#own-instances) |
| `log_max`, `readme_precache_count` | `WARN` when the value is not a positive number (`log_max`) or not a number (`readme_precache_count`) |
| Prompt fields configured | `WARN` for each entry rejected the last time the prompt fields were set (`setup()`, `:Reposcope prompt`, `session restore`): an unknown name, or a non-table value. When every entry is rejected the prompt falls back to the defaults instead of opening with no fields at all |
| images.nvim present | `INFO` when it is missing: the `<C-p>` README image preview is unavailable and nothing else is affected |
| images.nvim remote images | `INFO` when installed but `display.remote.enabled` is off — the image preview needs it on. When on, the effective download cap is reported |
| hover.nvim | `INFO` when missing: no `owner/repo` preview under the cursor in other buffers |
| nvim-treesitter | `INFO` when missing: the README viewer then has no tree-sitter highlighting |
| `:Reposcope` command surface | Contributed by `lib.nvim`'s user-command composer: the subcommands actually registered. An `ERROR` when the installed lib.nvim has no composer (update it) |

## Notes on two of them

**The token warning is not an error on purpose.** Reposcope works with no
authentication at all through `curl` or `wget`; the token only raises the
rate limit. With `request_tool = "gh"` and no token, `gh` needs its own login
(`gh auth login`).

**The download cap is reported, not enforced here.** The transfer happens
inside images.nvim's own `remote.fetch`, which reads its own config, so
this check states the effective value rather than applying one — a cap on
this side would refuse to draw bytes that had already been paid for. The
measured README image is 232 kB on average and 925 kB at worst, so a
`max_bytes` around 1 MB is comfortable; images.nvim's own default is 20 MB.
