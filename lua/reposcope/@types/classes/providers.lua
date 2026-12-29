---@module 'reposcope.@types.classes.providers'
---@brief Type definitions for provider modules (contracts every backend — GitHub, GitLab, Codeberg — must implement).

---@class ReadmeFetcherModule
---@field fetch_raw fun(owner: string, repo: string, branch: string, cb: fun(success: boolean, content: string|nil, err: string|nil): nil): nil # Fetches the README using the provider's raw content URL
---@field fetch_api fun(owner: string, repo: string, branch: string, cb: fun(success: boolean, content: string|nil, err: string|nil): nil): nil Fetches the README from the provider's API (base64-encoded)

---@class ReadmeManagerModule
---@field fetch_for_selected fun(uuid: string): nil Fetches the README for the currently selected repository
---@field prefetch fun(repo: Repository, on_done?: fun(ok: boolean): nil): nil Fetches and caches (RAM + file) `repo`'s README in the background, without touching the preview or request_state; no-op if already fresh. For pre-caching upcoming list entries.

---@class ReadmeUrlBuilderModule
---@field get_urls fun(owner: string, repo: string, branch?: string): ReadmeURLs

---@class ClonerModule
---@field clone_repository fun(path: string, uuid: string): nil Starts the clone operation

---@class CloneInfo
---@field name string The name of the repository
---@field url string The repository's clone/web URL
---@field branch? string The repository's default branch, when the provider reported one
---@field label? string How a message names it: `owner/name`
---@field provider? string Whose cloner to use (default: the active provider)
---@field other_host? boolean Its instance is not the configured one: clone with git from the URL

---@class CloneManagerModule
---@field clone fun(path: string, uuid: string, infos?: CloneInfo): nil Starts a clone operation for `infos`, or for the selected repository

---@class CloneCommandBuilderModule
---@field build_command fun(clone_type: string, repo_url: string, output_dir: string, branch?: string): string[]

---@class QueryBuilderModule
---@field build fun(input: table<string, string>): string

---@class RepositoryFetcherModule
---@field build_url fun(query: string): string Builds the full provider API URL from the search query
---@field fetch_repositories fun(query: string, on_success: (fun(): nil), on_failure: (fun(): nil), on_superseded?: (fun(): nil)): nil Performs the API request and updates the cache

---@class RepositoryManagerModule
---@field fetch fun(query: string, uuid: string, on_success: (fun(): nil) | nil, on_failure: (fun(): nil) | nil): nil
---@field refresh_results fun(query: string, uuid: string, on_success: (fun(): nil) | nil, on_failure: (fun(): nil) | nil): nil Fetches repositories and updates the list UI

---@class ProviderEntrypoint The shape every `providers/<name>/entrypoint.lua` must export
---@field readme_manager ReadmeManagerModule
---@field repo_fetcher RepositoryManagerModule
---@field cloner CloneManagerModule
---@field query_builder QueryBuilderModule
