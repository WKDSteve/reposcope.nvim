# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in reposcope.nvim and where to
read more. How to use the commands is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Providers, tools and tokens](#providers-tools-and-tokens)
- [Family and companion plugins](#family-and-companion-plugins)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Prompt field** | One input box of the search UI: `prefix`, `keywords`, `owner`, `language`, `topic` or `stars`. `prefix` only shows the search symbol and is not part of the query. | [commands.md](commands.md#reposcope-prompt-fields) |
| **Filter** | A case-insensitive substring over `owner/name: description` that narrows the results already fetched. It sends no new search. | [commands.md](commands.md#reposcope-filter-text) |
| **Sort mode** | The order of the result list: `name`, `owner`, `stars`, or `relevance` (the order the provider returned). | [commands.md](commands.md#repository-list-sorting--filtering) |
| **Preview** | The pane that renders the README of the selected repository. | [UI.md](FEATURES/UI.md) |
| **README cache** | Fetched READMEs, kept in memory and on disk, so that they survive a restart. | [CACHE.md](FEATURES/CACHE.md) |
| **Stale README** | A cached README whose recorded repository timestamp differs from the current one. It is fetched again. | [configuration.md](configuration.md#readme-caching) |
| **Pre-caching** | Fetching the READMEs of the top results in the background after a search (`readme_precache_count`). | [configuration.md](configuration.md#readme-caching) |
| **Skipped README** | A fetch that was left out because the selection moved on before it started. `:Reposcope skipped-readmes` counts them. | [CACHE.md](FEATURES/CACHE.md#debounced-readme-fetches) |
| **Favorite** | A repository marked with `<C-f>`, saved with its provider, metadata and, if cached, its README. The same name on another provider is another favorite. Saved favorites are the start view. | [commands.md](commands.md#reposcope-favorites-listclear) |
| **Query history** | A run count per exact search query; `:Reposcope queries` shows the ten most frequent. It stays on your machine. | [commands.md](commands.md#reposcope-queries-listclear) |
| **Session** | Provider, prompt input, last query, filter and sort mode, saved only when you run `:Reposcope session save`. | [commands.md](commands.md#reposcope-session-saverestoreclear) |
| **Clone type** | The tool that fetches a repository (`clone.type`): `git` (default) and `gh` clone it, `curl` and `wget` only download a `.zip` archive. | [PROVIDERS.md](FEATURES/PROVIDERS.md#clone-repo-with-tool-of-choice-git-gh-curl-wget) |
| **`User ReposcopeCloned`** | The autocommand event after a successful `git` or `gh` clone, with the path and the URL. | [PROVIDERS.md](FEATURES/PROVIDERS.md#clone-repo-with-tool-of-choice-git-gh-curl-wget) |
| **Request log** | The record of requests and cache hits, written only with `metrics = true` and shown by `:Reposcope stats`. | [troubleshooting.md](troubleshooting.md#where-the-files-are) |
| **Developer mode** | Debug logging and internal output, switched with `:Reposcope toggle-dev`. | [troubleshooting.md](troubleshooting.md#developer-mode) |

## Providers, tools and tokens

| Term | Meaning here | More |
| --- | --- | --- |
| **Provider** | The forge that is searched: `github`, `gitlab` or `codeberg`. One is active at a time (option `provider`). | [PROVIDERS.md](FEATURES/PROVIDERS.md) |
| **Own instance** | A GitHub Enterprise Server, self-hosted GitLab, Forgejo or Gitea, set with `providers.<name>.base_url`. | [configuration.md](configuration.md#own-instances) |
| **Request tool** | The command-line program that asks the provider (`request_tool`): `gh` (GitHub only), `curl` or `wget`. `preferred_requesters` is the order tried when it is missing. | [configuration.md](configuration.md#available-options) |
| **Token** | The access token of a provider. It goes to the public host only, unless `send_token = true` is set beside an `https://` `base_url`. `wget` never sends it. | [authentication.md](authentication.md) |

## Family and companion plugins

| Term | Meaning here | More |
| --- | --- | --- |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Its kit (`ui.kit`) draws the filter prompt, the sort menu, the favorites list and the keymap cheatsheet. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
| **hover.nvim** | Optional. With it, `owner/repo` under the cursor previews the cached README of that repository. | [hover.md](hover.md) |
| **images.nvim** | Optional. With it, `<C-p>` draws an image of the README over the preview. | [configuration.md](configuration.md#readme-image-preview) |
