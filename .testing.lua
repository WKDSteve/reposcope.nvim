-- .testing.lua -- configuration of testing.nvim for this project.
-- Written by `testing migrate`; edit freely (it is never overwritten). Every key is optional; the
-- keys are documented in testing.nvim's docs/CONFIG.md. Loading this file executes it (same trust
-- as running the specs).
return {
  -- Lua module root of the project.
  plugin = "reposcope",
  -- How the spec files are run: "auto" = sniffed per file, "h" = on the project's own TESTS/harness.lua,
  -- "script" = a self-running script in its own process.
  dialect = { ["TESTS/sheets_spec.lua"] = "busted", ["TESTS/fake_forge_spec.lua"] = "busted", ["*"] = "h" },
  -- Dependencies (directory names) put on the runtimepath: $<NAME>_DIR, .deps/<name>, ../<name>,
  -- stdpath('data')/lazy/<name>.
  deps = { "lib.nvim", "ui.nvim" },
  -- "none" = all specs in one nvim, "file" = one nvim per spec file
  -- (nothing leaks from one file into the next).
  -- "file" here because the specs call setup() and open floating windows, buffers and highlight
  -- groups they never close (148 state findings in one shared editor); one editor per file keeps
  -- that from reaching the next file.
  isolated = "file",
  -- All test sheets run in one spec file, one child editor each: the defaults of 10 s per case and 60 s per file
  -- are reached under load (fileops, 2026-11-07).
  timeouts = { case_ms = 30000, file_ms = 300000 },
  -- Environment variables the specs read; a child editor inherits an allowlist only (never secrets).
  -- HOVER_NVIM_DIR: the way hover.nvim reaches the test sheets from the worktree of `ci commit`, where it is no
  -- sibling (TESTS/minimal_init.lua finds it, only the sheets put it on their runtimepath).
  -- GITSUITE_NVIM_DIR, TERMINAL_NVIM_DIR: the same for TESTS/sheets/minit-listeners.lua.
  env_allow = { "MAGICK_*", "HOVER_NVIM_DIR", "GITSUITE_NVIM_DIR", "TERMINAL_NVIM_DIR" },
  -- Guards (docs/GUARDS.md): the suite is clean for all of them, so every one is an error.
  guards = {
    fs = "error",
    state = "error",
    scheduled_error = "error",
    prompt = "error",
    deprecation = "error",
    process_net = "error",
  },
  -- What the guards let through on purpose. Paths are relative to the project root (the runner is
  -- started from it by scripts/test.sh).
  guard_allow = {
    fs = {
      -- The specs create and remove these fixture directories inside the repository on purpose
      -- (one per spec that needs a cache, session or log file on disk).
      "TESTS/.fixture-clone",
      "TESTS/.fixture-config_options",
      "TESTS/.fixture-favorites_clear",
      "TESTS/.fixture-favorites_move",
      "TESTS/.fixture-favorites_provider",
      "TESTS/.fixture-favorites_state",
      "TESTS/.fixture-metrics",
      "TESTS/.fixture-new_search",
      "TESTS/.fixture-protection",
      "TESTS/.fixture-query_stats",
      "TESTS/.fixture-readme_cache",
      "TESTS/.fixture-session_state",
      "TESTS/.fixture-two_instances",
    },
    spawn = {
      -- sheets_spec.lua: every test sheet (TESTS/sheets/) runs in a child editor.
      "nvim",
    },
  },
  sheets = {
    apps = {
      -- The local server the real curl and wget talk to (TESTS/sheets/reposcope-real-curl.sheet.lua,
      -- reposcope-real-wget.sheet.lua): 127.0.0.1 only, a port the system picks. Its requests are logged into the folder
      -- of the run. curl and wget need no entry in `guard_allow`: a sheet starts them in its child editor, so
      -- `process_net` stays an error for every spec.
      ["fake-forge"] = {
        run = {
          "nvim",
          "-n",
          "-i",
          "NONE",
          "-u",
          "NONE",
          "-l",
          "TESTS/sheets/fixtures/fake_forge.lua",
          "${temp}/requests.jsonl",
        },
        ready = { stdout = "^http://127", as = "link" },
      },
    },
  },
  -- The runner counts which commands, keymaps and autocommands the specs exercise (docs/SURFACE.md of testing.nvim);
  -- `scripts/test.sh surface` compares that with surface.baseline.json (a regression gate, not a percentage).
  surface = { track = true },
  -- gated: a failed conformance check makes `scripts/test.sh conformance` exit 1 (docs/CONFORMANCE.md of testing.nvim)
  conformance = {
    gate = true,
    waivers = {
      {
        check = "K1",
        level = "warn",
        file = "lua/reposcope/init.lua",
        reason = "requiring the entry module registers :Reposcope; the command must exist for users who never call setup(), so it cannot move into setup()",
        expires = "2027-04-14",
      },
      {
        check = "K6",
        level = "warn",
        text = "GITHUB_TOKEN not set",
        reason = "environment: the token is optional and the minimal conformance editor has none; the health hint is correct",
        expires = "2027-04-14",
      },
    },
  },
  -- The pipeline is derived (`scripts/test.sh ci list`). The GitHub workflow is generated from `workflow`:
  -- `testing init --workflow=public --force` writes it (testing.nvim docs/WORKFLOW-CI.md), the step
  -- workflow-in-sync checks it.
  ci = {
    workflow = {
      name = "reposcope.nvim",
      layout = "hosted",
      -- the steps that depend on the platform: the windows and macOS legs run only these
      platform = { "suite", "conformance" },
      -- `testing ci land`: a check branch ci/** runs the hosted legs, main moves to a commit only once it is green there
      land = { mac_later = true },
      -- more checkouts below .deps/, not on the runtimepath of the specs
      checkouts = {
        {
          repo = "WKDSteve/hover.nvim",
          ref = "ci-verified",
          why = "TESTS/minimal_init.lua requires it; only the test sheets of the hover source load it.",
        },
      },
    },
    steps = {
      ["workflow-in-sync"] = { preset = "workflow-in-sync" },
    },
  },
}
