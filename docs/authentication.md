# Authentication

`reposcope.nvim` works out of the box — **no authentication is required** for basic usage.

With the `gh` request backend (the default when `gh` is installed), a token configured here is handed to `gh` as `GITHUB_TOKEN`:

```sh
export GITHUB_TOKEN=ghp_your_token_here
```

Without a configured token, `gh` runs with Neovim's environment and uses whatever login it finds there, such as one from `gh auth login`.

`curl` and `wget` use only the configured token; without one you get the lower anonymous rate limits.

---

## Recommended: Set it explicitly in `setup({ ... })`

In some systems or plugin managers, Neovim **does not inherit** environment variables defined in `.zshenv`, `.profile`, or GUI launch contexts.

To avoid issues, we recommend passing the token directly during setup:

```lua
require("reposcope").setup({
  github_token = os.getenv("GITHUB_TOKEN") or "gh__example_token", -- Explicitly forward the env variable
  ...
})
```

This ensures the token is correctly passed to internal request handlers, regardless of how Neovim was started.

If you do not set a token, `curl` or `wget` will still work — but you may hit GitHub's anonymous rate limits.

---

## Own instances

With `providers.<name>.base_url` set, the token is **not** sent to that address
unless `providers.<name>.send_token = true` is set beside it and the address is
`https://`. See [configuration.md](configuration.md#own-instances).
