# Providers

Everything about *where* repositories and READMEs come from, and how a
found repository ends up as a local clone.

## GitHub repository search (field-based)

Structured prompt fields (`keywords`, `owner`, `language`, `topic`,
`stars`, ...) are translated into a real GitHub search query string, not a
single free-text box. The `owner` field becomes GitHub's `user:` qualifier, and
so does an `owner:name` typed into the keywords (not inside double quotes).

- **Module:** `providers/github/query_builder.lua` (`M.build`),
  `providers/github/repositories/repository_fetcher.lua`,
  `providers/github/repositories/repository_manager.lua`
- **Config:** `provider = "github"` (default), `results_limit`
- **Usercmds:** `:Reposcope prompt {fields}` to change which fields are
  shown (see [commands.md](../commands.md))

## GitLab provider support

Same search/README/clone lifecycle as GitHub, routed through GitLab's own
API and query grammar.

- **Module:** `providers/gitlab/query_builder.lua`,
  `providers/gitlab/repositories/repository_fetcher.lua`,
  `providers/gitlab/repositories/repository_manager.lua`,
  `providers/gitlab/entrypoint.lua`
- **Config:** `provider = "gitlab"`, `gitlab_token`, `results_limit`

## Codeberg provider support

Same search/README/clone lifecycle again, routed through Codeberg's
Gitea-based API.

- **Module:** `providers/codeberg/query_builder.lua`,
  `providers/codeberg/repositories/repository_fetcher.lua`,
  `providers/codeberg/repositories/repository_manager.lua`,
  `providers/codeberg/entrypoint.lua`
- **Config:** `provider = "codeberg"`, `codeberg_token`, `results_limit`

## Own instances (GitHub Enterprise Server, self-hosted GitLab, Forgejo)

`providers.<name>.base_url` moves every address of a provider to another host.
The token stays behind unless `providers.<name>.send_token = true`.

- **Module:** `providers/urls.lua` (`M.hosts`, `M.parse_base`,
  `M.may_send_token`), `network/clients/http_client.lua`
- **Config:** `providers.<name>.base_url`, `providers.<name>.send_token`; see
  [configuration.md](../configuration.md#own-instances)

## `:Reposcope providers` – list available/active providers

Prints every registered provider (`github`, `gitlab`, `codeberg`) with the
currently active one marked `*`.

- **Module:** `bindings/usrcmds.lua` (`subcommands.providers`),
  `controllers/provider_controller.lua` (`get_active_provider`,
  `get_registered_providers`)
- **Usercmds:** `:Reposcope providers` (see
  [BINDINGS.md](../BINDINGS.md#2-user-commands))
- **Docs:** [`docs/commands.md`](../commands.md) "`:Reposcope providers`"
  section.

## GitHub README rendering (raw + API fallback)

Fetches a repository's README as raw Markdown first, falling back to the
provider's content API when the raw fetch fails (private repos, missing
`README.md` at the expected path, rate limiting, ...).

- **Module:** `providers/github/readme/readme_fetcher.lua`,
  `providers/github/readme/readme_manager.lua`,
  `providers/github/readme/readme_urls.lua`

## Clone repo with tool of choice (`git`, `gh`, `curl`, `wget`)

Clones the selected repository using whichever tool is configured or
available — `git clone` by default, or `gh repo clone`/`curl`/`wget` (the
latter two pulling a `.zip` archive instead) when set explicitly.

- **Module:** `providers/github/clone/clone_manager.lua`,
  `providers/github/clone/clone_command.lua`,
  `controllers/clone_executor.lua`, `controllers/clone_info.lua`
  (equivalents under `providers/gitlab/clone/` and `providers/codeberg/clone/`)
- **Config:** `clone.std_dir` (target directory), `clone.type` (`""`
  default → `git`, or `curl`/`wget`/`gh`), `preferred_requesters`,
  `request_tool`
- **Keymaps:** `<C-c>` in the prompt (see
  [BINDINGS.md](../BINDINGS.md#1-keymaps))
- **Event:** after a successful `git`/`gh` clone `controllers/clone_executor.lua`
  fires `User ReposcopeCloned` with `data = { path, url }` (`path` = the new
  repository directory, `url` = its clone URL). Not fired on failure, nor for
  `curl`/`wget` (they only download an archive). gitsuite.nvim and terminal.nvim
  listen softly, so a clone shows up in their open panels without a restart.
