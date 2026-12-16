# Release task and tag defaults Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A shared, opt-in release command (`mise run release <version>`) for LXR and LXR libraries, and LXR defaults that pin release tags instead of `main`.

**Architecture:** The release script and changelog config live once in LXR's `priv/`. `mix lxr.gen.release` wires them into a project as a `file =` mise task pointing at `deps/lxr/priv/release`. LXR uses the same script for itself. `bootstrap/install`/`lxr:update` resolve the newest `v*` tag at run time; `mise run lxr` installs the ref of the checkout it runs from.

**Tech Stack:** bash + jj + git-cliff (script), bats (shell tests), Elixir/Igniter (`lxr.gen.release`), mise.

**Spec:** `docs/superpowers/specs/2026-12-16-release-task-design.md`

## Global Constraints

- Shell scripts: bash, `set -Eeuo pipefail` in `priv/release` (ERR trap), `set -euo pipefail` elsewhere; `usage_*` fallbacks when run directly; `#MISE`/`#USAGE` headers.
- bats tests never touch real user config: `MISE_GLOBAL_CONFIG_FILE`, `JJ_CONFIG`, `$BATS_TEST_TMPDIR`. Failure tests assert the exact exit status.
- `bootstrap/install` must work standalone, piped from curl.
- Igniter tasks: `Docs` module, `if Code.ensure_loaded?(Igniter)` guard, fallback task; re-runnable; `Igniter.Test` tests incl. a second-run test; 100% coverage, `@doc` + `@spec` on every public function, no `@moduledoc false`.
- Pinned versions: git-cliff `2.14.2`, jj `0.48.0`.
- Release commit message: `chore(release): vX.Y.Z`. Tags: `vX.Y.Z` (SemVer, optional `-pre`).
- Commits are conventional (`priv/committed.toml`). Don't push; the user cuts `v0.2.0` themselves at the end.
- `mix quick` while working, `mix precommit` + `mise run test:shell` before each commit; `mise run e2e --variant plain` after Task 4.

## Review Focus

1. **First release in a project whose `mix.exs` already says the version** (`0.1.0`, no tag): must release `0.1.0` without editing `mix.exs`, changelog from the whole history. → Task 2 tests "first release …".
2. **Running from a subdirectory or with the script under `deps/`:** the script must work on the project in the current directory, not the script's own repo. → Task 2 test "runs on the project in the current directory".
3. **`main@origin` missing (never pushed) vs behind:** a project's first push must not be refused. → Task 1 test "releases a project that was never pushed".
4. **No network / no tags when resolving the default ref:** `bootstrap/install` must fall back to `main` with a warning, not fail. → Task 6 test "falls back to main …".
5. **jj on CI:** pinning jj in `mise.toml` makes the e2e `bootstrap` variant use jj on runners, which then need an identity. → Task 1 step adds `JJ_USER`/`JJ_EMAIL` to the workflow env next to the git ones.

---

### Task 1: Port the release script with its tests

Behaviour parity with `~/projects/mdex_block_tags/scripts/release` (read it, and `scripts/test/release` there, first). Tests are bats against a tiny fixture project instead of a copy of the repo.

**Files:**
- Create: `priv/release` (executable), `priv/cliff.toml`
- Create: `test/shell/release.bats`, `test/shell/helpers/release_fixture.bash`
- Modify: `mise.toml` (pin `git-cliff = "2.14.2"`, `jj = "0.48.0"`), `.github/workflows/ci.yml` (env `JJ_USER: lxr-ci`, `JJ_EMAIL: lxr-ci@users.noreply.github.com`)

**Interfaces:**
- Produces: `priv/release <version> [--dry-run]`, run from inside a project; `priv/cliff.toml`.
- Produces (test helper): `make_project` → creates `$project` (jj colocated repo, `mix.exs` with `  @version "0.1.0"` and `aliases: [ci: ["format --check-formatted"]]`, a `.formatter.exs`, one `feat: add a module` commit tagged `v0.1.0`, a `fix: fix it` commit after, `main` bookmark, `origin` = bare repo at `$remote` with `main` pushed up to the tag); `release <args>` → runs `$root/priv/release` in `$project`, sets `$status`/`$output` (bats `run`). `JJ_CONFIG` points at a temp file with `user.name`/`user.email`.

- [ ] **Step 1: Write `priv/cliff.toml`** — copy of `~/projects/mdex_block_tags/cliff.toml` with `{ message = "^ci", group = "CI" }` and `{ message = "^revert", group = "Reverts" }` inserted before the `^chore` skip.
- [ ] **Step 2: Write the failing tests** in `test/shell/release.bats`, ported from the original test script, one `@test` each:
  - "prints usage without a version": status 1, output has `Usage`
  - "rejects a version that is not SemVer" (`banana`): status 1
  - "rejects a version that is not newer than mix.exs" (`0.1.0` with tag `v0.1.0` present): status 1
  - "rejects an unknown flag" (`--bogus`): status 1
  - "refuses a version whose tag already exists": status 1
  - "refuses a change without a description": status 1, output lists its change id
  - "refuses when main is behind main@origin": status 1
  - "releases a project that was never pushed" (no `main@origin`): dry run status 0
  - "dry run prints the changelog section and changes nothing": status 0; output has `## [0.2.0]` and `fix: fix it`; `mix.exs`, `CHANGELOG.md` absent/unchanged, jj op id unchanged, no tag, remote refs unchanged
  - "a failing gate pushes nothing and explains the undo": badly formatted file on `main`; status ≠ 0; output has `jj op restore <op>`; remote unchanged
  - "releases": status 0; `main` has `@version "0.2.0"`, `CHANGELOG.md` line 1 is `## [0.2.0] - <date>`, description `chore(release): v0.2.0`, tag `v0.2.0` on `main`, remote has `refs/heads/main` = main's commit and `refs/tags/v0.2.0`, `@` empty on top of `main`
  - "groups ci commits": a `ci: add a workflow` commit appears under `### CI` in the dry run
- [ ] **Step 3: Run** `bats test/shell/release.bats` — Expected: FAIL (`priv/release` missing).
- [ ] **Step 4: Port the script to `priv/release`.** Same checks, flow and messages as the original, with these changes only: `cd "$(jj root)"` uses the current directory (it already does; keep it); `git cliff` gets `--config "$cliff_config"` where `cliff_config` is `$PWD/cliff.toml` if present, else `<script dir>/cliff.toml`; the `main@origin` check is skipped when `main@origin` doesn't exist (the original already guards this — keep). Leave Hex output and the "no earlier tag" refusal as in the original for now (Task 2 changes them). `chmod +x`, and make sure the exec bit is tracked.
- [ ] **Step 5: Run** `bats test/shell/release.bats` — Expected: PASS. Then `mise run test:shell` — all pass.
- [ ] **Step 6: Pin tools and CI env** (`mise.toml`, workflow env as listed above); `mise install`; `mix precommit`.
- [ ] **Step 7: Commit** — `feat(release): add the shared release script`

### Task 2: Generalise the script for LXR projects

**Files:**
- Modify: `priv/release`, `test/shell/release.bats`

**Interfaces:**
- Consumes: Task 1's script and fixture helper.
- Produces: script behaviour that Task 3 and Task 5 rely on: project cliff override, `release:check` hook, Hex hint toggle, first release.

- [ ] **Step 1: Write the failing tests:**
  - "first release without a tag covers the whole history": fixture without the `v0.1.0` tag; `release 0.1.0`; status 0; `mix.exs` unchanged (`0.1.0`); `CHANGELOG.md` has `## [0.1.0]` and both commits; tag `v0.1.0`
  - "first release may also bump the version": no tag, `release 0.2.0`; `@version "0.2.0"`
  - "first release refuses an older version": no tag, `release 0.0.9`; status 1
  - "dry run says it is the first release": no tag, `--dry-run` output contains `first release`
  - "a project cliff.toml overrides LXR's": project `cliff.toml` whose body template prints `PROJECT CLIFF`; dry run output contains it
  - "runs the project's release:check task first": project `mise.toml` with `[tasks."release:check"] run = "touch checked"`; after release `checked` exists (trust the fixture's `mise.toml` with `mise trust` in setup)
  - "a failing release:check aborts before tagging": `run = "exit 3"`; status ≠ 0; no tag; output has `jj op restore`
  - "prints Hex steps only for packages": fixture with `package: [...]` in `project/0` → output has `mix hex.publish`; without → it doesn't
  - "runs on the project in the current directory": copy `priv/release` + `priv/cliff.toml` to `$project/deps/lxr/priv/` and run that copy from `$project`; status 0, tags `$project`
- [ ] **Step 2: Run** `bats test/shell/release.bats` — Expected: the new tests FAIL.
- [ ] **Step 3: Implement in `priv/release`:**
  - First release (no `v*` tag below `main`): `last_tag` empty; version must be `>=` current (equal allowed only here; when equal, skip the `mix.exs` edit and its check); undescribed check over `::main ~ root()`; commit list `git log --oneline main`; changelog `git cliff [--unreleased] --tag "$tag"` without a range; dry run prints `first release`.
  - Before the gate: `if mise tasks info release:check >/dev/null 2>&1; then step ...; mise run release:check; fi`.
  - Hex block only when `grep -q '^\s*package:' mix.exs`; otherwise the "Released" summary alone.
- [ ] **Step 4: Run** `mise run test:shell` — Expected: PASS.
- [ ] **Step 5: Commit** — `feat(release): first releases, release:check hook, cliff override`

### Task 3: `mix lxr.gen.release`

**Files:**
- Create: `lib/lxr/release.ex`, `lib/mix/tasks/lxr.gen.release.ex`
- Modify: `lib/lxr/mise.ex`
- Test: `test/lxr/release_test.exs`, `test/lxr/mise_test.exs`, `test/mix/tasks/lxr.gen.release_test.exs`

**Interfaces:**
- Produces: `Lxr.Release.git_cliff_version() :: String.t()` → `"2.14.2"` (no Igniter guard, like `Lxr.Commits`).
- Produces: `Lxr.Mise.add_task(igniter :: Igniter.t(), name :: String.t(), body :: String.t()) :: Igniter.t()` — appends `[tasks.<name>]\n<body>` to `mise.toml` (creating the file) unless a `[tasks.<name>]` or `[tasks."<name>"]` table exists; text edit like `pin_tool`. Quote `name` in the header when it contains `:`.
- Produces: `mix lxr.gen.release` (group `:lxr`).

- [ ] **Step 1: Failing tests for `Lxr.Mise.add_task/3`:** creates `mise.toml` with the table; appends to an existing file keeping its content; leaves an existing `[tasks.release]` unchanged; quotes `release:check` as `[tasks."release:check"]`.
- [ ] **Step 2: Failing test** `Lxr.Release.git_cliff_version/0` "matches the pin in LXR's mise.toml" (same as the `committed` test).
- [ ] **Step 3: Failing tests for `lxr.gen.release`** (`test_project/1`, `Igniter.compose_task` or `Igniter.Test` task run):
  - adds to `mise.toml`:
    ```toml
    [tasks.release]
    description = "Cut a release: bump the version, update CHANGELOG.md, run the gate, tag and push"
    file = "deps/lxr/priv/release"
    ```
    and pins `git-cliff = "2.14.2"`
  - does not create `CHANGELOG.md`
  - with an existing `CHANGELOG.md`: adds a notice containing `regenerates CHANGELOG.md`
  - with an existing `[tasks.release]`: leaves it, adds a notice containing `already has a release task`
  - with `lxr` as a path dependency in `mix.exs`: adds a notice containing `path dependency`
  - always adds a notice explaining `mise run release <version> --dry-run`
  - running it twice: second run `assert_unchanged`
- [ ] **Step 4: Run** `mix test test/lxr test/mix/tasks/lxr.gen.release_test.exs` — Expected: FAIL.
- [ ] **Step 5: Implement** `Lxr.Release`, `Lxr.Mise.add_task/3`, and the task (structure of `lib/mix/tasks/lxr.install.ex`; `info/2` with `group: :lxr`; the Docs long doc explains opt-in for libraries, the first release, the overwrite of `CHANGELOG.md`, `release:check`, and that path dependencies aren't supported). Path dependency check: `Igniter.Project.Deps.get_dep(igniter, :lxr)` and look for `path:` in the returned source.
- [ ] **Step 6: Run** `mix test` then `mix precommit` — Expected: PASS.
- [ ] **Step 7: Commit** — `feat(gen.release): add mix lxr.gen.release`

### Task 4: e2e coverage for `lxr.gen.release`

**Files:**
- Modify: `.mise/tasks/e2e`, `test/e2e/assert_project.exs`

- [ ] **Step 1:** In the `plain` variant only, run `mix lxr.gen.release --yes` in the generated project before the assertions. In `assert_project.exs`, for `plain`, add `expect_release_task()`: `mise.toml` contains `file = "deps/lxr/priv/release"` and `git-cliff = "2.14.2"` (use `Lxr.Release.git_cliff_version/0`).
- [ ] **Step 2: Run** `mise run e2e --variant plain` — Expected: passes, including the new expectation (path dependency notice printed, as expected).
- [ ] **Step 3: Commit** — `test(e2e): check the release task in the plain variant`

### Task 5: LXR releases itself

**Files:**
- Modify: `mise.toml` (add `[tasks.release]` with `file = "priv/release"`), `README.md` (new "Releasing" section under Development; layout lists `priv/release`, `priv/cliff.toml`)

- [ ] **Step 1:** Add the task; run `mise run release 0.2.0 --dry-run` in the LXR repo. Expected: status 0, lists the changes since `v0.1.0`, prints a `## [0.2.0]` section with Features/Bug Fixes/CI/Documentation groups, changes nothing (`jj st` clean, no tag).
- [ ] **Step 2:** README "Releasing": dry run first, read the section, then `mise run release <version>`; what it refuses; `release:check`; libraries opt in with `mix lxr.gen.release`.
- [ ] **Step 3: Commit** — `build(release): release LXR with its own release task`

### Task 6: Tag defaults for `bootstrap/install` and `lxr:update`

**Files:**
- Modify: `bootstrap/install`, `mise-tasks/lxr/update`, `test/shell/install.bats`, `README.md` (Install)

**Interfaces:**
- Produces: in `bootstrap/install`, `latest_tag <repo>` → prints the newest `vX.Y.Z` tag from `git ls-remote --tags --refs <repo> 'v*'`, `sort -V`, pre-releases (`-`) skipped; empty on failure. `--ref` default = that tag, else `main` with a warning on stderr containing `using main`.

- [ ] **Step 1: Failing bats tests** (the fixture repo from `make_source_repo` has `v0.1.0`; add a `v0.2.0-rc.1` tag to it in these tests):
  - "without --ref, uses the newest release tag": clone mode → clone at `v0.1.0`; git mode with `LXR_REPO` → include `?ref=v0.1.0`
  - "skips pre-release tags": newest is still `v0.1.0`
  - "falls back to main when the repo has no tags or can't be reached": `LXR_REPO` pointing at a nonexistent path → `?ref=main`, output has `using main`, status 0
  - "lxr:update without --ref moves to the newest tag"
  - Update existing tests that asserted `?ref=main` without `--ref` (they now expect the tag, or pass `--ref main` explicitly).
- [ ] **Step 2: Run** `bats test/shell/install.bats` — Expected: new tests FAIL.
- [ ] **Step 3: Implement.** `bootstrap/install`: `ref=""`; after parsing, `ref=${ref:-$(latest_tag "$repo")}`, then the fallback. `lxr:update`: `#USAGE` default removed (help says "default: the newest release"); pass `--ref` to install only when given. Update both scripts' usage text and the curl examples in comments.
- [ ] **Step 4: Run** `mise run test:shell` — Expected: PASS.
- [ ] **Step 5: Commit** — `feat(install): default to the newest release tag`

### Task 7: `mise run lxr` installs its own ref

**Files:**
- Modify: `mise-tasks/lxr/_default`, `test/shell/lxr.bats`

**Interfaces:**
- Produces: in `_default`, `default_lxr_source` → `github:kioopi/lxr@<ref>` where `<ref>` is `git -C <checkout> describe --tags --exact-match --match 'v*'`, else `git -C <checkout> rev-parse HEAD`, but only when `<checkout>` is `$LXR_HOME` (default `~/.local/share/lxr`) or under `$(mise cache path)/remote-git-tasks-cache/`; otherwise `github:kioopi/lxr` and a notice on stderr containing `development checkout`. `<checkout>` = two levels up from the script, as in `lxr:update`. Explicit `--lxr`/`LXR_SOURCE` wins.
- Produces (test-only hook): with `LXR_PRINT_SOURCE=1` the script prints the resolved source and exits 0 right after argument parsing. Commented as test-only.

- [ ] **Step 1: Failing bats tests:**
  - "a clone on a tag installs that tag": copy `_default` into a fixture git repo at `$LXR_HOME/mise-tasks/lxr/`, tag `v0.1.0`; output `github:kioopi/lxr@v0.1.0`
  - "a clone between tags installs the commit": output `github:kioopi/lxr@<sha>`
  - "a development checkout keeps the default": run the repo's own `_default`; output `github:kioopi/lxr`, stderr notice
  - "--lxr wins": `usage_lxr=path:/x` → `path:/x`
- [ ] **Step 2: Run** `bats test/shell/lxr.bats` — Expected: FAIL.
- [ ] **Step 3: Implement** and update the `--lxr` help text ("default: the LXR version these tasks come from").
- [ ] **Step 4: Run** `mise run test:shell`; `mise run e2e --variant bootstrap` (uses `--lxr path:`, must still pass).
- [ ] **Step 5: Commit** — `feat(lxr): install the LXR version the task was loaded from`

### Task 8: Docs

**Files:**
- Modify: `docs/roadmap.md` (Phase 1 release item done except cutting `v0.2.0`; decisions 2 and 3 describe the tag defaults; Phase 2/3 untouched; "switch margaret_hamilton and mdex_block_tags over" added as an open item), `README.md` (Install/Creating a project defaults; "What exists today" gets `mix lxr.gen.release`), `AGENTS.md` (`priv/release` and the release tests in Commands/layout)

- [ ] **Step 1:** Edit the docs; `mix precommit` (ex_doc warnings) — PASS.
- [ ] **Step 2: Commit** — `docs: release task and tag defaults`

After Task 8: ask the user whether to cut `v0.2.0` (`mise run release 0.2.0`, which pushes `main` and the tag).
