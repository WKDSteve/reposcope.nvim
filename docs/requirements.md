# Requirements

## Required

| | |
| --- | --- |
| Neovim | **0.11+** |
| [lib.nvim](https://github.com/WKDSteve/lib.nvim) | the command layer and notifications |
| [ui.nvim](https://github.com/WKDSteve/ui.nvim) | `ui.kit` backs the filter/sort prompts and the favorites/help views — `require("reposcope")`'s own top-level `require("reposcope.bindings.usrcmds")` reaches it before `setup()` ever runs, so it is required the moment this plugin loads, not just when those views open |
| `gh`, `curl` or `wget` | at least one of the three on `$PATH`; `request_tool` picks which |
| `git` | for cloning (the default `clone.type`) |

## Optional

Each detected at runtime and degrading to nothing when absent:

| | |
| --- | --- |
| `GITHUB_TOKEN` | Raises the GitHub API rate limit from 60 requests an hour to 5000. Not required, but the anonymous limit is easy to reach — see [authentication.md](authentication.md) |
| [hover.nvim](https://github.com/WKDSteve/hover.nvim) | `owner/repo` previews anywhere in any buffer |
| [images.nvim](https://github.com/WKDSteve/images.nvim) | The images a README references, drawn in the preview pane |
| [gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim) | Its `:Git dashboard` maintains the repositories you cloned |

`:checkhealth reposcope` reports which request tools resolved, which one is
configured, whether `GITHUB_TOKEN` is set, and how the image preview is wired.
