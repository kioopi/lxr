# Conventional Commits Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every LXR project (LXR included) uses conventional commits, enforced by `mix lxr.commits` in `mix precommit`, in a `jj push` alias and in CI, with the rules in one `committed.toml` shipped in LXR.

**Architecture:** `Lxr.Commits` (pure Elixir plus `git` and `committed` calls) picks the commits to lint and runs [committed](https://github.com/crate-ci/committed) on each with `priv/committed.toml`. `mix lxr.commits` is its CLI. Everything else calls that task: the ex_check gate, the published mise task `lxr:push` (behind a `jj push` alias that `bootstrap/install` adds), and LXR's CI. `lxr.install` adds the gate tool (with a `--since` starting point for existing history) and pins committed in the project's `mise.toml`.

**Tech Stack:** Elixir 1.20, Igniter ~> 0.9, ex_check, committed 1.1.12 (mise, `aqua:crate-ci/committed`), bash + bats, jj 0.48, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-16-conventional-commits-design.md`

## Global Constraints

- committed version: `1.1.12`, defined once as `Lxr.Commits.committed_version/0`; LXR's `mise.toml` pin must equal it (a test enforces this).
- `priv/committed.toml` values exactly: `style = "conventional"`, `allowed_types = ["feat", "fix", "perf", "refactor", "docs", "test", "build", "ci", "ops", "style", "chore", "revert"]`, `imperative_subject = true`, `subject_not_punctuated = true`, `no_fixup = true`, `no_wip = true`, `merge_commit = false`, `subject_capitalized = false`, `subject_length = 72`, `line_length = 72`. No `allowed_scopes`, no `ignore_author_re`.
- Merge commits are never linted (`--no-merges`); commits with an empty description are never linted.
- A project's own `committed.toml` in its root overrides LXR's.
- Never fail for: not a git repository, no `HEAD`, nothing to lint. Print one note, exit 0.
- Always pass committed an explicit revision (it reads stdin when it's piped, and a port's stdin counts).
- First commit of `mise run lxr`: `chore: generate <name> with lxr`.
- jj alias: `aliases.push = ["util", "exec", "--", "mise", "run", "lxr:push", "--"]` in the user jj config.
- AGENTS.md rules apply: Igniter tasks safe to re-run, `Lxr.Check.add_tool/2` for gate tools, `@moduledoc`/`@doc`/`@spec` everywhere (no `@moduledoc false`), 100% coverage, bats tests never touch real user config, tests expecting failure check the exact exit status.
- Commit steps: only if the user has authorized commits for this work (AGENTS.md: "Don't commit … unless asked"). Messages below are already conventional.

## Review Focus

1. **`lxr.install` run inside a directory nested in another git repo** (e.g. `mise run lxr --dir ~/some-repo/x`, igniter.new runs before the project's own repo exists): `--since` must not record the *outer* repo's HEAD. Expect: only record HEAD when `git rev-parse --show-toplevel` equals the project root. Test in Task 4.
2. **e2e `plain`/`phx` projects**: `igniter.new` may `git init` (and commit, with a non-conventional message) before or after `lxr.install`. Expect: their `mix precommit` passes. Verify in Task 5 with `mise run e2e`; if igniter's commit predates `lxr.install`, the `--since` starting point covers it; if it comes after, the e2e harness must pass `--no-git` or the design needs revisiting: stop and report.
3. **committed not on `PATH` where the gate runs** (e2e projects run `mix precommit` directly; a fresh clone before `mise install`): expect the no-repo/no-history skip to happen *before* looking for committed, and otherwise a clear error naming `mise install`. Tests in Task 1.
4. **Existing bats tests touching the real `~/.config/jj/config.toml`** once `bootstrap/install` edits jj config: expect `JJ_CONFIG` exported in `setup()` of `install.bats` for *every* test. Test in Task 7.
5. **`--since` pointing to a commit that no longer exists** (rewritten by jj): expect a clear error naming the revision, exit non-zero, not a lint of the whole history. Test in Task 1.

---

## File Structure

- Create `priv/committed.toml`: the rules (one place).
- Create `lib/lxr/commits.ex`: `Lxr.Commits`, selecting and linting commits. No Igniter dependency.
- Create `lib/mix/tasks/lxr.commits.ex`: `mix lxr.commits` + `Docs` module. Plain `Mix.Task`.
- Create `lib/lxr/mise.ex`: `Lxr.Mise`, idempotent `[tools]` pins in a project's `mise.toml` (Igniter-guarded).
- Modify `lib/mix/tasks/lxr.install.ex`: add the commits gate tool and the committed pin.
- Modify `mise-tasks/lxr/_default`: merge pins into `mise.toml`, conventional first commit.
- Create `mise-tasks/lxr/push`: `lxr:push`.
- Modify `bootstrap/install`: `jj push` alias.
- Create `.mise/tasks/ci/commits`; modify `.github/workflows/ci.yml`.
- Create `usage-rules.md` (main LXR rules; this design adds its first section).
- Modify `mise.toml`, `.check.exs`, `AGENTS.md`, `README.md`, `docs/roadmap.md`, `test/e2e/assert_project.exs`, `.mise/tasks/e2e`.
- Tests: `test/lxr/commits_test.exs`, `test/mix/tasks/lxr.commits_test.exs`, `test/lxr/mise_test.exs`, `test/mix/tasks/lxr.install_test.exs`, `test/shell/push.bats`, `test/shell/install.bats`, `test/shell/lxr.bats`.

---

### Task 1: The rules and `Lxr.Commits`

**Files:**
- Create: `priv/committed.toml`, `lib/lxr/commits.ex`
- Modify: `mise.toml` (add `committed = "1.1.12"`)
- Test: `test/lxr/commits_test.exs`

**Interfaces:**
- Produces:
  - `Lxr.Commits.committed_version() :: String.t()`, returns `"1.1.12"`
  - `Lxr.Commits.default_config() :: Path.t()`, the absolute path of LXR's `priv/committed.toml`, computed at compile time as `Path.expand("../../priv/committed.toml", __DIR__)` with `@external_resource` (works both in LXR and in `deps/lxr`)
  - `Lxr.Commits.config(dir :: Path.t()) :: Path.t()`, `<dir>/committed.toml` if it exists, else `default_config()`
  - `Lxr.Commits.head(dir :: Path.t()) :: String.t() | nil`, full sha of `HEAD` only if `dir` is the top level of a git repo with a `HEAD`; else `nil`
  - `Lxr.Commits.lint(opts) :: {:ok, non_neg_integer()} | {:skip, String.t()} | {:error, [failure]}`, where `failure :: %{sha: String.t(), subject: String.t(), output: String.t()}`
    - opts: `dir:` (default `File.cwd!()`), `revs:` list of git rev-list args (default `["HEAD", "--not", "--remotes"]`), `since:` rev or `nil`, `committed:` executable name/path (default `"committed"`)
  - Raises `Lxr.Commits.Error` (an exception with `message`) for: unknown `since`, committed not found.

- [ ] **Step 1: Write the failing tests** in `test/lxr/commits_test.exs` (`async: true`; each test builds a repo in `tmp_dir` via a `git/2` helper with author/committer env set, `commit(dir, message)` using `--allow-empty`):
  - `"committed_version/0 matches the pin in LXR's mise.toml"`: `File.read!("mise.toml") =~ ~s(committed = "#{Lxr.Commits.committed_version()}")`
  - `"default_config/0 is LXR's rules"`: file exists, contains `style = "conventional"`, `subject_capitalized = false`, `subject_length = 72`, `merge_commit = false`
  - `"config/1 prefers the project's own committed.toml"`
  - `"lint/1 skips a directory that is not a git repository"` → `{:skip, _}`
  - `"lint/1 skips a repository without commits"` → `{:skip, _}`
  - `"lint/1 skips when there is nothing to lint"` (with a bare remote: `git init --bare`, push, then default revs) → `{:skip, _}`
  - `"lint/1 skips before looking for committed"`: not a repo + `committed: "no-such-binary"` → `{:skip, _}`, no raise
  - `"lint/1 accepts conventional commits"`: commits `feat: add a thing`, `fix(parser): handle empty input` → `{:ok, 2}`
  - `"lint/1 reports each failing commit"`: `feat: add a thing`, `Added stuff.` → `{:error, [%{subject: "Added stuff."}]}`
  - `"lint/1 enforces the style checks"`: each of `feat: Add x` (capitalized), `feat: add x.` (punctuated), `feat: added x` (not imperative), `wip: x`, `fixup! feat: add x`, `feat: ` + 70×`a` (too long), `nope: add x` (type) fails on its own
  - `"lint/1 skips undescribed commits"`: `git commit --allow-empty --allow-empty-message -m ""` → `{:ok, 0}` or `{:skip, _}` (pick one, document it)
  - `"lint/1 skips merge commits"`: a branch merged with `git merge --no-ff -m "Merge branch x"` → no failure for the merge
  - `"lint/1 lints only commits after since"`: `Bad one`, then `feat: add x`; `since:` sha of `Bad one` → `{:ok, 1}`
  - `"lint/1 raises for an unknown since"`: `since: "deadbeef"` → `assert_raise Lxr.Commits.Error, ~r/deadbeef/`
  - `"lint/1 raises when committed is missing"`: a repo with one commit, `committed: "no-such-binary"` → `assert_raise Lxr.Commits.Error, ~r/mise install/`
  - `"lint/1 lints the given revisions"`: `revs: ["#{a}..#{b}"]` lints only that range
  - `"head/1 is nil inside a nested directory of another repo"`: repo in `tmp_dir`, `head(Path.join(tmp_dir, "sub"))` → `nil` (Review Focus 1)

- [ ] **Step 2: Run** `mix test test/lxr/commits_test.exs`. Expected: FAIL, `Lxr.Commits` undefined.

- [ ] **Step 3: Write `priv/committed.toml`** with the Global Constraints values and a header comment (what it is; that a project's own `committed.toml` overrides it; that it is changed here, in LXR, for every project). Add `committed = "1.1.12"` to `mise.toml` with a comment, then run `mise install`.

- [ ] **Step 4: Implement `Lxr.Commits`.** Order inside `lint/1`: repo check (`git rev-parse --git-dir`) → `HEAD` check → resolve `since` (`git rev-parse --verify --quiet <since>^{commit}`, raise on failure) → list with `git log --no-merges --format=%H%x1f%s%x1f%B%x1e <revs> [^since]` → drop empty bodies → `{:skip, …}` if none → find committed (`System.find_executable/1`, raise with a hint to run `mise install`) → run `committed --config <config(dir)> <sha>` per commit with `cd: dir, stderr_to_stdout: true` → collect failures. `head/1` compares `git rev-parse --show-toplevel` (expanded) with `Path.expand(dir)`.

- [ ] **Step 5: Run** `mix test test/lxr/commits_test.exs`. Expected: PASS. If committed behaves differently from the spec for a case (e.g. exit codes, how the conventional subject is measured), adjust `priv/committed.toml` only within the spec's intent and note it in the commit message.

- [ ] **Step 6: Commit** `feat(commits): lint commit messages with committed`

### Task 2: `mix lxr.commits` and LXR's own gate

**Files:**
- Create: `lib/mix/tasks/lxr.commits.ex`
- Modify: `.check.exs`, `AGENTS.md` (Version control section)
- Test: `test/mix/tasks/lxr.commits_test.exs`

**Interfaces:**
- Consumes: `Lxr.Commits.lint/1`, `Lxr.Commits.Error`
- Produces: `mix lxr.commits [--since <rev>] [-- <git rev-list args>]`. Exit 0 on `{:ok, _}` and `{:skip, _}`; `Mix.raise` (exit 1) on errors or failures. `Mix.Tasks.Lxr.Commits.Docs` with `short_doc/0`, `example/0`, `long_doc/0` like `lxr.install`.

- [ ] **Step 1: Write the failing tests** (`async: false`, `File.cd!(tmp_repo, fn -> … end)`, capture with `ExUnit.CaptureIO`):
  - `"passes and says how many commits it checked"`: two good commits, no remote → output `=~ "2 commits"`
  - `"prints the skip note outside a repository"`
  - `"fails listing the bad commit and how to fix it"`: `assert_raise Mix.Error, ~r/Added stuff/`; output mentions `jj describe -r`
  - `"passes --since and the revisions after --"`: `run(["--since", sha, "--", "#{sha}..HEAD"])` lints only the later commit
  - `"turns Lxr.Commits.Error into a Mix error"`: `--since deadbeef` → `Mix.Error`
  - `"long docs include the example"`

- [ ] **Step 2: Run** `mix test test/mix/tasks/lxr.commits_test.exs`. Expected: FAIL.

- [ ] **Step 3: Implement** with `OptionParser.parse(argv, strict: [since: :string])` (the rest after `--` becomes `revs:`; empty rest means default revs). Failures print each `sha` (short), subject and committed's output, then one line: reword with `jj describe -r <change>` (or `git commit --amend` / `git rebase -i` in git repos).

- [ ] **Step 4: Run** the test file. Expected: PASS.

- [ ] **Step 5: LXR adopts it.** Add to `.check.exs`: `{:commits, "mix lxr.commits --since v0.1.0"}` with a comment (commit messages, rules in `priv/committed.toml`; everything up to v0.1.0 predates the rule). In `AGENTS.md` → Version control, add: commit messages are conventional commits (pointer to `usage-rules.md`, Task 9), `mix precommit` checks unpushed commits, push with `jj push`.

- [ ] **Step 6: Run** `mix precommit`. Expected: all tools pass, `commits` included (current unpushed commits must be conventional; reword them with `jj describe` if not, with the user's OK).

- [ ] **Step 7: Commit** `feat(commits): add mix lxr.commits and run it in precommit`

### Task 3: `Lxr.Mise`, tool pins in `mise.toml`

**Files:**
- Create: `lib/lxr/mise.ex` (inside `if Code.ensure_loaded?(Igniter)`)
- Test: `test/lxr/mise_test.exs`

**Interfaces:**
- Produces: `Lxr.Mise.pin_tool(igniter :: Igniter.t(), tool :: String.t(), version :: String.t()) :: Igniter.t()`

- [ ] **Step 1: Write the failing tests** (`Igniter.Test.test_project/1` with `files:`):
  - `"creates mise.toml with the pin"` → content contains `[tools]` and `committed = "1.1.12"`
  - `"adds the pin to an existing [tools] table, keeping the rest"`: `"# c\n[tools]\nelixir = \"1.20\"\n"` → keeps comment and elixir line, adds committed under `[tools]`
  - `"adds a [tools] table to a file without one"`: `"[env]\nX = \"1\"\n"`
  - `"keeps an existing pin of the tool, whatever its version"`: `committed = "1.0.0"` → `assert_unchanged`
  - `"changes nothing when run twice"`

- [ ] **Step 2: Run** `mix test test/lxr/mise_test.exs`. Expected: FAIL.

- [ ] **Step 3: Implement** with `Igniter.create_or_update_file/4` and a line-based text edit: a pin counts as present if a line in the `[tools]` table matches `^\s*"?<tool>"?\s*=`; insert directly after the `[tools]` header; append `\n[tools]\n…` if no table. No TOML library.

- [ ] **Step 4: Run** the test file. Expected: PASS.

- [ ] **Step 5: Commit** `feat(mise): pin tools in a project's mise.toml`

### Task 4: `lxr.install` sets it up

**Files:**
- Modify: `lib/mix/tasks/lxr.install.ex` (and its `Docs.long_doc/0`)
- Test: `test/mix/tasks/lxr.install_test.exs`

**Interfaces:**
- Consumes: `Lxr.Check.add_tool/2`, `Lxr.Mise.pin_tool/3`, `Lxr.Commits.head/1`, `Lxr.Commits.committed_version/0`
- Produces: the gate tool `{:commits, "mix lxr.commits"}` or `{:commits, "mix lxr.commits --since <sha>"}`. The HEAD comes from `igniter.assigns[:lxr_git_head]` if that key is set (tests), else `nil` when `igniter.assigns[:test_mode?]`, else `Lxr.Commits.head(File.cwd!())`.

- [ ] **Step 1: Write the failing tests:**
  - `"it adds the commit check to the gate"` → `.check.exs` contains `{:commits, "mix lxr.commits"}`
  - `"it records a starting point in a repository with history"`: `Igniter.assign(test_project(), :lxr_git_head, "abc123")` → contains `mix lxr.commits --since abc123`
  - `"it keeps an existing commit check"`: `.check.exs` already has `{:commits, "mix lxr.commits --since old"}` → `--since old` stays, no second entry
  - `"it pins committed in mise.toml"` → `mise.toml` contains `committed = "1.1.12"`
  - the existing `"it changes nothing when run a second time"` still passes
  - `"long docs mention the commit check"`

- [ ] **Step 2: Run** `mix test test/mix/tasks/lxr.install_test.exs`. Expected: new tests FAIL.

- [ ] **Step 3: Implement** in `igniter/1`: add the tool and the pin after `Lxr.Check.setup/1`. Update `long_doc/0` (commit messages, `--since`, the pin).

- [ ] **Step 4: Run** `mix test`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(install): check commit messages in new and existing projects`

### Task 5: `mise run lxr` and the e2e checks

**Files:**
- Modify: `mise-tasks/lxr/_default` (lines ~98–113), `test/e2e/assert_project.exs`, `.mise/tasks/e2e` (bootstrap checks)
- Test: `test/shell/lxr.bats` (if a test can cover the mise.toml merge without network; otherwise e2e only)

**Interfaces:**
- Consumes: the `mise.toml` pin from Task 4 (written during `igniter.new`).

- [ ] **Step 1: Write the failing checks:**
  - `assert_project.exs`: `.check.exs` has a `:commits` tool; `mise.toml` contains `committed = "<Lxr.Commits.committed_version()>"`
  - `.mise/tasks/e2e` bootstrap: `check "project pins committed"`, and the first commit's subject is exactly `chore: generate $app with lxr` (jj: `jj log -r @- -T description`; git: `git log -1 --format=%s`)

- [ ] **Step 2: Run** `mise run e2e --variant bootstrap`. Expected: FAIL on the committed pin (overwritten) and the commit subject.

- [ ] **Step 3: Implement** in `_default`: keep the header comment, but don't overwrite: if `mise.toml` is missing write the header plus an empty `[tools]`; otherwise prepend the header only if absent (builder's call); then set the pins with `mise config set --file "$project/mise.toml" tools.elixir "$elixir"` and `tools.erlang`. Change `message` to `chore: generate $name with lxr`.

- [ ] **Step 4: Run** `mise run e2e` (all variants). Expected: PASS, every variant's `mix precommit` includes `commits` and passes. Check Review Focus 2 and 3 here: look at what `lint` reports in the plain and phx projects (`--keep`). If committed is not on `PATH` inside the generated projects, run the projects' gate through `mise exec` in the e2e task (after `mise trust`/`mise install` in the project) rather than weakening the error.

- [ ] **Step 5: Run** `mise run test:shell`. Expected: PASS.

- [ ] **Step 6: Commit** `feat(bootstrap): conventional first commit, keep lxr.install's mise pins`

### Task 6: `lxr:push`

**Files:**
- Create: `mise-tasks/lxr/push` (executable bit committed)
- Test: `test/shell/push.bats`

**Interfaces:**
- Consumes: `mix lxr.commits -- <@ commit id> --not --remotes`
- Produces: `mise run lxr:push -- [jj git push args]`; exit 0 after a successful push, 1 when the lint fails (nothing pushed), jj's status otherwise.

- [ ] **Step 1: Write the failing bats tests** with stub `jj` and `mix` scripts in `$BATS_TEST_TMPDIR/bin` prepended to `PATH`; each stub appends its args to a log file; the stub `mix` exits with `$MIX_STATUS`:
  - `"in a non-LXR repo it just pushes, passing args through"`: run in a dir without `deps/lxr` → log has `jj git push --bookmark main --allow-new`, no `mix` call
  - `"in an LXR project it lints the commits to push, then pushes"`: dir with `deps/lxr/` → log has `mix lxr.commits -- <id> --not --remotes` before `jj git push`
  - `"when the lint fails it does not push"`: `MIX_STATUS=1` → `[ "$status" -eq 1 ]`, no `jj git push` in the log
  - `"it recognises LXR's own checkout"`: dir with `lib/mix/tasks/lxr.commits.ex`

- [ ] **Step 2: Run** `bats test/shell/push.bats`. Expected: FAIL (task missing).

- [ ] **Step 3: Implement**: bash, `set -euo pipefail`, `#MISE description=…`; `cd "$(jj root)"`; LXR project = `deps/lxr` dir or `lib/mix/tasks/lxr.commits.ex`; `at=$(jj log -r @ --no-graph -T commit_id)`; on lint failure print how to fix (`jj describe -r <change>`) and exit 1; then `exec jj git push "$@"`. Arguments: forward everything after `--` verbatim. Verify how mise passes them with and without a `#USAGE` header, including args starting with `--` (decision 2 notes the `=` form issue); if `#USAGE` can't pass arbitrary flags through, use no `#USAGE` arg spec and say why in a comment.

- [ ] **Step 4: Run** `mise run test:shell`. Expected: PASS. Then by hand in this repo: `mise run lxr:push -- --dry-run` lints and does a dry-run push.

- [ ] **Step 5: Commit** `feat(push): lint commits before jj git push`

### Task 7: `jj push` alias in `bootstrap/install`

**Files:**
- Modify: `bootstrap/install` (after the includes are set, before the final hints)
- Test: `test/shell/install.bats`

**Interfaces:**
- Produces: `aliases.push` in the user's jj config (`jj config set --user`), only if `jj` is on `PATH`.

- [ ] **Step 1: Write the failing tests.** First add `export JJ_CONFIG="$BATS_TEST_TMPDIR/jj/config.toml"` to `setup()` (Review Focus 4). Then:
  - `"adds the jj push alias"` → `jj config get aliases.push` equals `["util", "exec", "--", "mise", "run", "lxr:push", "--"]` (compare jj's printed form)
  - `"leaves a different push alias alone and warns"`: pre-set `aliases.push = ["git", "push"]` → unchanged, stderr `=~ "aliases.push"`, status 0
  - `"is safe to run twice"`: second run, same value, no warning
  - `"skips the alias without jj"`: `PATH` without jj (a stub dir with only `mise`, `git`) → status 0, no jj config file

- [ ] **Step 2: Run** `bats test/shell/install.bats`. Expected: new tests FAIL.

- [ ] **Step 3: Implement.** Print one line when the alias is added: `Added the jj alias 'jj push' (lints commit messages, then jj git push).`

- [ ] **Step 4: Run** `mise run test:shell`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(install): add a jj push alias that lints commits`

### Task 8: CI

**Files:**
- Create: `.mise/tasks/ci/commits`
- Modify: `.github/workflows/ci.yml` (`check` job)

**Interfaces:**
- Produces: `mise run ci:commits [--base <sha>] [--head <sha>]`: with both set and `base` not all zeros, `mix lxr.commits --since v0.1.0 -- <base>..<head>`; otherwise `mix lxr.commits --since v0.1.0`.

- [ ] **Step 1: Implement the task** (`#USAGE` flags `--base`, `--head`; same `cd` pattern as `ci:check`).
- [ ] **Step 2: Workflow:** `actions/checkout` with `fetch-depth: 0` in the `check` job; after `ci:check`, a step `mise run ci:commits --base "$BASE" --head "$HEAD"` with `env:` `BASE: ${{ github.event.pull_request.base.sha || github.event.before }}`, `HEAD: ${{ github.event.pull_request.head.sha || github.sha }}`. Run `actionlint` if available.
- [ ] **Step 3: Verify locally:** `mise run ci:commits --base v0.1.0 --head HEAD` passes; `mise run ci:commits --base 0000000000000000000000000000000000000000 --head HEAD` uses the default mode.
- [ ] **Step 4: Commit** `ci: lint commit messages of pushes and pull requests`

### Task 9: Usage rule and docs

**Files:**
- Create: `usage-rules.md`
- Modify: `README.md` (What exists today; Install: the `jj push` alias; Development), `AGENTS.md` (point to `usage-rules.md`), `docs/roadmap.md`

- [ ] **Step 1: Write `usage-rules.md`** with a "Commit messages" section: `type(scope)!: subject`; the allowed types, one line each on when to use them; scopes optional and free; breaking changes with `!` and a `BREAKING CHANGE:` footer; the style rules (lowercase, imperative, no trailing period, subject ≤ 72 columns incl. prefix, no WIP or fixup commits); examples (good and bad); how to fix a failing commit (`jj describe -r <change>`); push with `jj push`; agents don't describe or push unless asked and report a failing check instead of rewording.
- [ ] **Step 2: Roadmap:** decision 14 (conventional commits baseline: rules in `priv/committed.toml`, `mix lxr.commits`, three checkpoints, `--since`, merges allowed, decided 2026-12-16); a Phase 1 checklist entry; note in Phase 3 that `usage-rules.md` exists and reaches projects with the usage_rules setup; Phase 6: lint PR titles before merging, `ignore_author_re` for bots; release design: add a `ci` group to `cliff.toml`.
- [ ] **Step 3: Run** `mix precommit` (ex_doc picks up README changes). Expected: PASS.
- [ ] **Step 4: Commit** `docs: conventional commits rule, README and roadmap`
