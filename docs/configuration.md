# Configuration

`reposcope.nvim` is fully configurable. You can start with the defaults:

```lua
require("reposcope").setup({})
```

Or define a custom setup with fine-grained control:

```lua
require("reposcope").setup({
  prompt_fields = {
    "prefix", "owner", "keywords", "language", "topic", "stars"
  },                                        -- Prompt fields shown to the user
  provider = "github",                      -- Which backend to use: "github" (default), "gitlab", "codeberg"
  request_tool = "curl",                    -- Tool for API requests: "gh", "curl", "wget" ("gh" only works with provider = "github")
  layout = "default",                       -- Currently only "default" supported
  github_token = os.getenv("GITHUB_TOKEN"), -- If higher API limits are needed set the token here. If that doesn't work: see docs/authentication.md
  gitlab_token = os.getenv("GITLAB_TOKEN"),     -- Same as github_token, for provider = "gitlab"
  codeberg_token = os.getenv("CODEBERG_TOKEN"), -- Same as github_token, for provider = "codeberg"
  providers = {                             -- Own instances, see below; the token is not sent there unless send_token = true
    gitlab = { base_url = "https://git.example.org", send_token = false },
  },
  results_limit = 25,                       -- Maximum number of search results per query
  hover = true,                             -- Register the hover.nvim source; no-op without hover.nvim (see docs/hover.md)
  keymaps = {
    open = "<leader>rs",                    -- Mapping to open the UI (set to false/"" to disable)
    close = "<leader>rc",                   -- Mapping to close the UI (set to false/"" to disable)
  },
  prompt_keymaps = {
    open_viewer = "<C-v>",                  -- Rebind or set to false/"" to disable; see docs/BINDINGS.md
    preview_image = "<C-p>",                -- README image over the preview; needs images.nvim (see below)
    help = "?",                             -- Keymap cheatsheet (normal mode only)
  },
  favorite_mark = "\u{2605} ",               -- Drawn in front of a favorited row of the list; "" hides it
  prompt_prefix_symbol = " " .. "\u{f002}" .. " ", -- Symbol in the `prefix` field; needs a Nerd Font. Set e.g. "> " for plain terminals
  clone = {
    std_dir = "~/projects",                 -- Default directory to clone into
    type = "git",                           -- Clone method: "git", "gh", "wget", "curl"
  },
  metrics = true,                           -- Enables request timing and logging (for debugging)
  notify_messages = true,                   -- Also record popup notifications in `:messages` (never displayed there)
  readme_precache_count = 5,                -- Pre-cache READMEs for this many top search results (0 disables)
})
```

---

## Available Options

Every key `setup()` accepts, with the value it has when you don't pass one.
The authoritative list is
[`lua/reposcope/config/DEFAULTS.lua`](../lua/reposcope/config/DEFAULTS.lua),
typed as `ConfigOptions` in
[`lua/reposcope/@types/classes/configs.lua`](../lua/reposcope/@types/classes/configs.lua).

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `prompt_fields` | `string[]` | `{ "prefix", "keywords", "owner", "language" }` | Which input fields appear in the prompt UI. Choose from `prefix`, `keywords`, `owner`, `language`, `topic`, `stars` |
| `provider` | `string` | `"github"` | Active backend: `"github"`, `"gitlab"`, or `"codeberg"` |
| `request_tool` | `string` | `"gh"` | CLI tool to fetch data: `"gh"`, `"curl"`, `"wget"` (`"gh"` only supports `provider = "github"`, others fall back to `curl`). `"gh"` uses the configured token, else its own login — see [authentication.md](authentication.md) |
| `preferred_requesters` | `string[]` | `{ "gh", "curl", "wget" }` | Tools tried in this order when `request_tool` is not installed or not in this list |
| `github_token` | `string` | `$GITHUB_TOKEN` or `""` | GitHub personal access token; raises the API rate limit; also handed to the `gh` backend |
| `gitlab_token` | `string` | `$GITLAB_TOKEN` or `""` | GitLab personal access token, used when `provider = "gitlab"` |
| `codeberg_token` | `string` | `$CODEBERG_TOKEN` or `""` | Codeberg personal access token, used when `provider = "codeberg"` |
| `providers.<name>.base_url` | `string` | `""` | Per provider (`providers.github.base_url`, `providers.gitlab.base_url`, `providers.codeberg.base_url`): another host for search, README, clone archive and browser page; `""` keeps the public one. The environment variable `REPOSCOPE_<NAME>_BASE_URL` (e.g. `REPOSCOPE_GITLAB_BASE_URL`) does the same when the option is empty. See [Own instances](#own-instances) |
| `providers.<name>.send_token` | `boolean` | `false` | Per provider (`providers.github.send_token`, `providers.gitlab.send_token`, `providers.codeberg.send_token`): send its token to the `base_url` beside it as well. Without it the token goes to the public host only. See [Own instances](#own-instances) |
| `results_limit` | `number` | `25` | Number of search results requested per query, a whole number from 1 (`setup()` reports anything else and keeps the default). A search is one request, so the provider's largest page is the limit: 100 for GitHub and GitLab, 50 for Codeberg; a higher value asks for that many |
| `hover` | `boolean` | `true` | Register a [hover.nvim](https://github.com/WKDSteve/hover.nvim) source so `owner/repo` under the cursor previews that repository's cached README. An explicit `:Hover show` on an uncached `owner/repo` also fetches and caches its README (GitHub only); nothing is fetched automatically. A no-op without hover.nvim; see [hover.md](hover.md) |
| `layout` | `string` | `"default"` | UI layout style; only `"default"` is implemented, `setup()` reports any other value and keeps the default |
| `keymaps.open` | `string\|false` | `"<leader>rs"` | Keymap to open the Reposcope UI (`false`/`""` disables it) |
| `keymaps.close` | `string\|false` | `"<leader>rc"` | Keymap to close the UI cleanly (`false`/`""` disables it) |
| `keymap_opts` | `table` | `{ silent = true, noremap = true, nowait = false }` | Options of the two global keymaps above; only these three, others are ignored and reported |
| `prompt_keymaps` | `table` | see [BINDINGS.md](BINDINGS.md#12-prompt-buffers) | Per-action keymaps for the prompt buffers; set an action to `false`/`""` to disable it. The actions are the rows below |
| `prompt_keymaps.confirm` | `string\|string[]\|false` | `"<CR>"` | Starts the search with what the prompt fields hold (insert mode) |
| `prompt_keymaps.nav_up` | `string\|string[]\|false` | `"<Up>"` | Selects the list entry above and loads its README |
| `prompt_keymaps.nav_down` | `string\|string[]\|false` | `"<Down>"` | Selects the list entry below and loads its README |
| `prompt_keymaps.focus_next` | `string\|string[]\|false` | `{ "<C-w>", "<C-l>", "<Tab>" }` | Moves to the next prompt field |
| `prompt_keymaps.focus_prev` | `string\|string[]\|false` | `{ "<C-h>", "<S-Tab>" }` | Moves to the previous prompt field |
| `prompt_keymaps.open_viewer` | `string\|string[]\|false` | `"<C-v>"` | Opens the README viewer for the selected repository |
| `prompt_keymaps.open_editor` | `string\|string[]\|false` | `"<C-b>"` | Loads the cached README of the selected repository into a new listed buffer (no window) to edit; an HTML-like one opens the repository page in the browser instead |
| `prompt_keymaps.clone` | `string\|string[]\|false` | `"<C-c>"` | Clones the selected repository after asking for the target folder |
| `prompt_keymaps.backspace` | `string\|string[]\|false` | `"<BS>"` | Deletes a character like `<BS>`, except at column 0 of line 2 in the `keywords` field, where it does nothing but notify |
| `prompt_keymaps.preview_scroll_down` | `string\|string[]\|false` | `"<C-d>"` | Scrolls the README preview down while the cursor stays in the prompt |
| `prompt_keymaps.preview_scroll_up` | `string\|string[]\|false` | `"<C-u>"` | Scrolls the README preview up while the cursor stays in the prompt |
| `prompt_keymaps.preview_image` | `string\|string[]\|false` | `"<C-p>"` | Draws the image the README references over the preview; see [README Image Preview](#readme-image-preview) |
| `prompt_keymaps.help` | `string\|string[]\|false` | `"?"` | Shows the keymap cheatsheet (normal mode only) |
| `prompt_keymaps.toggle_favorite` | `string\|string[]\|false` | `"<C-f>"` | Adds the selected repository to the favorites, or removes it |
| `favorite_mark` | `string` | `"★ "` | Drawn in front of the row of a favorited repository in the list (virtual text, the row itself is unchanged); `""` hides it. Highlight group `ReposcopeFavorite` (default link `Special`) |
| `prompt_prefix_symbol` | `string` | a Nerd Font glyph | Symbol shown in the `prefix` field; e.g. `"> "` for terminals without an icon font |
| `clone.std_dir` | `string` | `$REPOS_DIR` or `"~/temp"` | Folder proposed when cloning a repository (`<C-c>`); the home folder is proposed when it does not exist |
| `clone.type` | `string` | `""` (→ `git`) | Tool used to perform the clone: `""`/`"git"`, `"gh"`, `"wget"`, or `"curl"` (the latter two pull a `.zip`). `gh` clones from GitHub only; GitLab and Codeberg repositories are cloned with `git` then |
| `readme_viewer.border` | `string\|table` | unset (single, until `'winborder'` is set) | Border of the README viewer; see [Borders](#borders) |
| `stats.border` | `string\|table` | unset (rounded, until `'winborder'` is set) | Border of the `:Reposcope stats` window; see [Borders](#borders) |
| `metrics` | `boolean` | `false` | Enable internal request logging and performance tracking; see [troubleshooting.md](troubleshooting.md) |
| `log_max` | `number` | `1000` | Cap on the request log's size, in entries |
| `notify_messages` | `boolean` | `true` | Reposcope's notifications are popups; with this on they are also written to `:messages` without showing there. Set `false` if a message UI such as noice.nvim would display that write again; see [troubleshooting.md](troubleshooting.md#messages) |
| `readme_precache_count` | `number` | `5` | After a search, pre-cache READMEs for this many top results in the background (`0` disables); see [README Caching](#readme-caching) |

> You can dynamically reload prompt fields with `:Reposcope prompt prefix topic`.

> GitLab's and Codeberg's search APIs only support a plain substring match
> (no `owner:`/`language:`-style qualifiers like GitHub's search) — with
> `provider = "gitlab"` or `provider = "codeberg"`, every non-empty prompt
> field is joined into one plain search string instead of being applied as a
> scoped filter.

---

## Borders

`readme_viewer.border` and `stats.border` take what `nvim_open_win` takes: a
style name (`"none"`, `"single"`, `"double"`, `"rounded"`, `"solid"`,
`"shadow"`, and `"bold"` where Neovim knows it) or a list of 1, 2, 4 or 8 border
pieces, see `:help nvim_open_win()`. `"none"` also drops the title of the
viewer. `setup()` reports anything else and leaves the option unset. Unset, the
window has our border until `'winborder'` is set, see
[Window borders](#window-borders).

```lua
require("reposcope").setup({
  readme_viewer = { border = "rounded" },
  stats = { border = "none" },
})
```

---

## Own instances

`providers.<name>.base_url` moves a provider to a server of your own: `github`
to a GitHub Enterprise Server, `gitlab` to a self-hosted GitLab, `codeberg` to
a Forgejo or Gitea.

```lua
require("reposcope").setup({
  provider = "gitlab",
  request_tool = "curl",
  gitlab_token = os.getenv("MY_GITLAB_TOKEN"),
  providers = {
    gitlab = {
      base_url = "https://git.example.org", -- without the API path
      send_token = true,                    -- only if gitlab_token is meant for that server
    },
  },
})
```

**What happens to the token.** A token configured here, or found in
`GITHUB_TOKEN`, `GITLAB_TOKEN` or `CODEBERG_TOKEN`, was issued for the public
host. It is never sent to another address unless you say so:

- Without `send_token = true` requests to a `base_url` carry no token at all.
- `send_token = true` sends the token of that provider, and only that one, to
  the `base_url` that stands beside it in `setup()`. An address that comes from
  `REPOSCOPE_<NAME>_BASE_URL` never gets a token.
- Only over `https://`. An `http://` address is asked without the token, also
  on `127.0.0.1`.
- Only to exactly that host and port. Requests with a token do not follow
  redirects; downloads of a clone archive follow them and carry no token.
- `gh` is not used for a `base_url` (it would attach whatever login it holds
  for that host): requests go through `curl`, and `clone.type = "gh"` clones
  with `git`. `wget` never sends a token, as before.

What `git`, `curl` and `wget` do by themselves with *their* per-host settings (a
git credential helper, `~/.netrc`, `~/.curlrc`) is up to those. `GH_HOST` is
`gh`'s own setting too: with no `base_url`, `gh` requests go to the host it names.
`:checkhealth reposcope` says for every moved provider whether its token is sent.

**Accepted values.** `https://` or `http://`, a host, optionally a port and a
path (an instance below `https://example.org/git`). Anything else (another
scheme, credentials in the URL, spaces, line breaks, a query) is reported by
`setup()`, and nothing is requested from that provider until it is fixed: it
does not fall back to the public host, which would send it your search text.

| Provider | API | README |
| --- | --- | --- |
| `github` | `<base_url>/api/v3` | API only; Enterprise answers its raw route with a redirect |
| `gitlab` | `<base_url>/api/v4` | `<base_url>/<group>/<project>/-/raw/...`, then the API |
| `codeberg` | `<base_url>/api/v1` | `<base_url>/<owner>/<repo>/raw/branch/...`, then the API |

**Not supported:** GitHub Enterprise Cloud with data residency (`*.ghe.com`,
whose API is on a host of its own), an API or raw host that is not below the
`base_url`, more than one instance per provider, a private certificate
authority other than through `curl`'s own configuration, and archive downloads
(`clone.type = "curl"`/`"wget"`) of repositories that need a login: the sign-in
page a server sends instead is reported and not kept as a `.zip`.

READMEs of an own instance are cached apart from those of the public host.
A favorite keeps the address it was made with. A saved session keeps only the
provider's name, so restoring it searches wherever that provider points then.

---

## README Caching

READMEs are cached in two levels (RAM and file, surviving restarts) and, as of
this feature, also tracked for **freshness**:

- **Staleness detection.** Each cached README records the repository's
  `updated_at` (GitHub/Codeberg) or `last_activity_at` (GitLab, mapped to the
  same field) at cache time. On the next visit, if the repository's current
  value differs, the cache is treated as a miss and the README is re-fetched
  — a repo that hasn't changed is never re-fetched, one that has always gets
  fresh content. Repos/providers without the field fall back to the old
  "trust the cache" behavior (nothing to compare against).
- **File cache.** READMEs cached on disk survive a restart and are read back
  on the first visit to a repository (one small file read). `setup()` does
  not pre-load them: that would read the whole cache, unbounded, on every start.
- **Result pre-caching.** `readme_precache_count` (default `5`) — after a
  search, the top N results' READMEs are fetched in the background (RAM +
  file only, no preview/UI interaction), so scrolling through them feels
  instant instead of triggering a fetch per row. Set to `0` to disable.

```lua
require("reposcope").setup({
  readme_precache_count = 5, -- 0 disables pre-caching
})
```

---

## README Image Preview

`<C-p>` in the prompt draws the screenshot or demo GIF a repository's README
references over the preview pane. It is a **soft dependency** on
[images.nvim](https://github.com/WKDSteve/images.nvim): without it every
other part of Reposcope works unchanged, and the key says what is missing.

```lua
require("reposcope").setup({
  prompt_keymaps = {
    preview_image = "<C-p>", -- false/"" disables the action entirely
  },
})
```

images.nvim needs remote images turned on — they are off by default there, on
the same privacy grounds mail clients block external images:

```lua
require("images").setup({
  display = {
    remote = {
      enabled = true,
      -- The download cap for one image. images.nvim's default is 20 MB, which
      -- is sane for a local hover and generous for a preview pane: README
      -- images measured 232 kB on average and 925 kB worst case.
      max_bytes = 1024 * 1024,
    },
  },
})
```

**Why a keypress and not part of the preview.** Measured on 2026-08-29 over 25
repositories (20 widely-used Neovim plugins plus five of this author's): only
**8 of 25** carried a real image once badges were excluded, and the ones that
did cost **883 ms and 232 kB on average**. That is a reasonable price for
something asked for and the wrong one for something that fires because the
selection moved.

Finding out that a repository has *no* image costs nothing at all: the check
runs against the README already sitting in Reposcope's own cache, so the
two-thirds case is answered locally with no request. Nothing is fetched until
`<C-p>` is pressed.

**No cache is added for this.** The image itself persists in images.nvim's
SHA256-keyed cache across restarts, and the detection result is derived from a
README this plugin already caches on disk — caching "this repository has no
image" would cache something that is free to recompute.

`:checkhealth reposcope` reports whether images.nvim is installed, whether
remote images are enabled, and the effective download cap.

> GitHub's **social preview card** was measured alongside this and
> rejected: `opengraph.githubassets.com` allows 100 unauthenticated requests
> per IP and then answers `429` with `Retry-After: 900`. `readme_precache_count`
> alone spends 5 of those per search.

## Window borders

The README viewer has a single border, the statistics window a rounded one. Both are defaults: set `'winborder'`
(Neovim 0.11) and they get that one.
`readme_viewer.border` and `stats.border` ([Borders](#borders)) name one per window and win over
`'winborder'`. The panes of the main window have no border.
