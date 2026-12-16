# Conventional commits in LXR projects: design

Date: 2026-12-16. Status: draft, awaiting approval.

## Intent

Every LXR project (LXR included) writes its commit messages as
[conventional commits](https://www.conventionalcommits.org/). The point is
machine-readable history: changelogs (git-cliff), version bumps and the
planned release tooling become easy once messages follow one format.

The format is part of LXR's baseline, like the quality gates. Agents learn it
from a usage rule; a check enforces it. The rules live in **one place**, LXR,
and reach projects when they update the LXR dependency. Changing a rule later
means changing it in LXR, not in every project.

## Goals

- A usage rule that explains the format to agents (and humans).
- One `committed.toml` in LXR that defines the rules for every project.
- `mix lxr.commits`: lints commit messages with
  [committed](https://github.com/crate-ci/committed) against those rules.
- Three places run it:
  1. `jj push`: a jj alias that lints the commits about to be pushed and
     refuses to push if one fails. The main check.
  2. `mix precommit`: lints the commits not yet on any remote.
  3. CI: lints the pushed range. The backstop. (For LXR itself now; for
     generated projects once Phase 6 `lxr.gen.ci` exists.)
- `lxr.install` sets this up in new and existing projects, safely re-runnable.
- LXR itself follows it from `v0.1.0` on.

## Non-goals

- The release tooling (unified `scripts/release`, git-cliff config, `lxr.add.release`).
  Separate design, next. This design only makes its input reliable.
- Rewriting old history. Commits already on a remote are never linted.
- Enforcing anything at commit time. jj never runs git hooks, and jj changes
  are often described late.
- Guarding `jj git push` itself. jj can't wrap a built-in command;
  `jj git push` stays an unguarded escape hatch.
- CI for generated projects (Phase 6).

## Anti-goals

- Per-project copies of the rules that drift from LXR.
- A check that blocks work on a project with no remote or no VCS (fresh
  projects, the e2e projects, `--vcs none`).
- A Node dependency (commitlint) in Elixir projects.

## Constraints

- jj has no hooks and no versioned per-repo config. Repo config lives in
  `~/.config/jj/repos/<hash>/` and doesn't travel with a clone. So the alias
  must be in the user's jj config.
- Projects are jj-colocated (default), plain git (`--vcs git`) or have no
  repo (`--vcs none`). In a colocated repo git's `HEAD` is jj's `@-`, so the
  working-copy change is not part of git's history.
- committed (crate-ci, v1.1.12 is current) is in the mise registry
  (`aqua:crate-ci/committed`). It takes a single revision or a range
  (`main..HEAD`), `--config <path>`, and otherwise reads
  `<repo>/committed.toml`. If no revision is given and stdin is piped, it
  lints stdin: callers must always pass revisions explicitly (an Elixir port
  counts as piped stdin).
- LXR is a `:dev`/`:test`, `runtime: false` dependency. Its `priv/` is at
  `deps/lxr/priv/` in a project (in LXR itself, `priv/`). The hex package
  `files:` (if set) must include `priv`.
- Igniter tasks must be safe to re-run and never overwrite user config
  (AGENTS.md).
- `mise run lxr` writes the project's `mise.toml` with `cat >` **after**
  `mix igniter.new` has run `lxr.install`, so anything `lxr.install` adds to
  `mise.toml` is overwritten today.
- ex_check: tools in `.check.exs` go through `Lxr.Check.add_tool/2`.
  `mix quick` runs an explicit `--only` list, so a new tool runs in
  `precommit` only.

## Approaches

The question was where the rules and the lint logic live.

- **A. Copy into each project.** `lxr.install` writes `committed.toml` into
  the project; the alias, CI and precommit call `committed` directly. The
  simplest option, but a rule change never reaches existing projects
  (re-running skips existing files). Against "one place".
- **B. Ship it in the LXR dependency** (chosen). `committed.toml` lives in
  LXR's `priv/`; `mix lxr.commits` picks the range and runs committed with
  that config. Everything calls the mix task. Rules update with the
  dependency, and each project's rules match its LXR version (decision 3:
  bootstrap and dependency don't drift). Costs about a second per push for
  the mix task, and needs `deps.get` before the first push.
- **C. Ship it with the mise tasks.** Config and a `lxr:commits` task in the
  mise include; no mix. Fastest, but the rules follow the user's mise include
  version, not the project's dependency, and CI would need the include.

Chosen: **B**, by the user, 2026-12-16. It is also the pattern planned for
the shared release script: one copy in `deps/lxr/priv/`, called through a
thin task.

## Design

### 1. The rules: `priv/committed.toml`

All of committed's checks are on (user's decision: "add the additional
checks; if that causes problems we change it later"). Settings:

```toml
style = "conventional"
allowed_types = ["feat", "fix", "perf", "refactor", "docs", "test",
                 "build", "ci", "ops", "style", "chore", "revert"]
imperative_subject = true
subject_not_punctuated = true
no_fixup = true
no_wip = true
merge_commit = false         # allow merge commits (user's decision: PRs must be possible)
subject_capitalized = false  # my call: conventional style is lowercase ("feat: add x")
subject_length = 72          # my call, see below
line_length = 72
```

My calls, easy to revisit:

- `subject_capitalized = false`. committed's default (`true`) would require
  `feat: Add x`; the convention, and git-cliff's `upper_first` filter in the
  changelog, assume lowercase.
- `subject_length = 72` instead of the default 50. committed counts the
  `type(scope): ` prefix; real subjects from mdex_block_tags already exceed
  50 (`fix(marker): reject invalid attribute-name characters …`).
- Types: the groups in the existing `cliff.toml` plus `ci` and `revert`.
  The release design will add a `ci` group to `cliff.toml`.
- No `allowed_scopes`: any scope is allowed.
- Merge commits are allowed (user's decision, 2026-12-16), so GitHub pull
  requests can be merged with the button. Their messages ("Merge pull
  request #n …") aren't conventional, so `mix lxr.commits` skips merge
  commits (`--no-merges`) rather than relying on committed to do it
  (builder to check what committed does with a merge commit's message).
  A squash merge's subject is the PR title: it is linted like any commit
  by the push check on `main`, so PR titles must be conventional. Linting
  PR titles up front is left for later.
- No `ignore_author_re` yet; bots (Dependabot) come with Phase 6.

### 2. `mix lxr.commits [<revision or range>...]`

A plain Mix task (not Igniter) in `lib/mix/tasks/lxr.commits.ex`, with a
`Docs` module like the other tasks.

- **Config:** `committed.toml` in the project root if it exists (a
  project's deliberate override), otherwise LXR's
  `Application.app_dir(:lxr, "priv/committed.toml")` or the equivalent path
  that works when LXR is a `runtime: false` dependency (builder to verify;
  `:code.priv_dir(:lxr)` may not be available for `runtime: false` deps, in
  which case resolve via `Mix.Project.deps_paths()[:lxr]`, and in LXR itself
  via the project root).
- **Range:**
  - with arguments: lint exactly those revisions/ranges (used by CI and by
    `lxr:push`)
  - `--since <commit>`: never lint that commit or its ancestors. Applies
    in every mode.
  - without: the commits reachable from git `HEAD` that are on no remote
    (`git rev-list HEAD --not --remotes`). In a jj-colocated repo this
    leaves out the working-copy change. With no remote at all, that is the
    whole history (see "First commit" below).
- **Undescribed commits are skipped** in every mode (my call). jj refuses
  to push them anyway, and the release task checks for them separately. A
  commit with a description is linted, `wip` included. Agents don't
  describe commits unless asked, so their own work is skipped. A badly
  described local commit fails the gate, and the agent reports it rather
  than fixing it.
- **No commits to lint, not a git repository, or no `HEAD` yet:** print a
  short note and exit 0. Never fail a project for having no history.
- **committed missing from `PATH`:** fail with a message saying how to get
  it (`mise install`, the pin in `mise.toml`).
- Output: committed's own messages, plus one line per failing commit naming
  it and how to fix it (`jj describe -r <change>`).

How to turn a list of commits into committed calls (one call per commit,
or a computed range) is left to the builder.

### 3. Gate: `.check.exs`

`lxr.install` adds `{:commits, "mix lxr.commits"}` via
`Lxr.Check.add_tool/2`.

**Starting point for existing history** (user's decision, 2026-12-16): if
the project already is a git repository with commits when `lxr.install`
runs, the tool is added as `{:commits, "mix lxr.commits --since <HEAD sha>"}`.
Everything up to that commit is exempt, so adopting LXR never requires a
history rewrite. The exemption is visible in one place and can be removed
by hand. New projects from `mise run lxr` never get one: their repository is
created after `lxr.install` runs. Re-running `lxr.install` leaves an
existing `:commits` tool alone (`add_tool/2` already does that), so the
starting point never moves. In a jj repo the recorded commit is git's
`HEAD` (jj's `@-`). If it is later rewritten (it normally won't be, being
old), `--since` must fail clearly rather than lint everything: builder to
handle an unknown commit.

 It runs in `mix precommit` (and `mix ci`), not in
`mix quick`. LXR's own `.check.exs` gets the same tool.

### 4. Pinning committed in the project's `mise.toml`

- `lxr.install` adds `committed = "<version>"` under `[tools]` in the
  project's `mise.toml`: creates the file if missing, adds the line if
  `committed` is absent, never changes an existing pin. The version lives in
  one place in LXR (a module attribute or `priv/` file) and is also used by
  LXR's own `mise.toml`.
  Builder's call how to edit TOML (text edit via `Igniter.update_file`, or
  shelling out to `mise config set`); it must be idempotent and tested.
- `mise run lxr` must stop overwriting `mise.toml`: it adds the `elixir` and
  `erlang` pins (e.g. `mise config set --file`) and keeps the comment
  header, so the `committed` pin from `lxr.install` survives.

### 5. First commit

`mise run lxr`'s first commit message becomes conventional:
`chore: generate <name> with lxr`. Otherwise a fresh project (no remote, so
the whole history is linted) fails its own `mix precommit` right after
generation. The e2e `bootstrap` variant checks the message.

### 6. The push alias: `jj push`

- `bootstrap/install` adds to the user's jj config (`jj config set --user`):
  `aliases.push = ["util", "exec", "--", "mise", "run", "lxr:push", ...]`
  passing the user's arguments through (builder to work out argument
  passing through `jj util exec` and mise, including flags that start with
  `--`).
  - Only if `jj` is installed. Safe to re-run. If `aliases.push` already
    exists with a different value, leave it and warn (like the existing
    `[tasks.lxr]` warning).
  - bats tests use a temporary jj user config (`JJ_CONFIG`), never the real
    one.
- New published mise task `mise-tasks/lxr/push` (`lxr:push`):
  1. If the repo is not an LXR project, just run `jj git push "$@"`. An LXR
     project is one where `mix lxr.commits` is available: `deps/lxr`
     exists, or it is LXR's own checkout.
  2. Otherwise work out the commits that would be pushed:
     `remote_bookmarks()..@` minus undescribed changes (jj refuses to push
     undescribed commits anyway), run `jj git export`, and call
     `mix lxr.commits <commit ids>`.
  3. If it fails, don't push; print how to fix (`jj describe -r <change>`).
     If it passes, `jj git push "$@"`.
  Linting slightly more than a bookmark-restricted push would send
  (e.g. `jj push --bookmark x` while other local work exists) is accepted:
  it errs on the side of checking.
- bats tests for the task with a stub `mix`/`jj` on `PATH`.
- `lxr:update` and the README document `jj push`.

### 7. CI (LXR itself)

- `.github/workflows/ci.yml` stays a thin wrapper: a new step calls a mise
  task (e.g. `mise run ci:commits <range>`) that runs `mix lxr.commits`.
  - push: `${{ github.event.before }}..${{ github.sha }}` (a new branch has
    an all-zero `before`: fall back to the default `--not --remotes`
    behaviour or skip)
  - pull_request: `base.sha..head.sha`
- `actions/checkout` needs enough history for the range (`fetch-depth: 0`).
- committed comes from LXR's `mise.toml`, installed by `jdx/mise-action`.

### 8. The usage rule

- `usage-rules/conventional-commits.md` (or a section of LXR's main
  `usage-rules.md`; builder's call, following decision 12): the format,
  the allowed types and what each means, scopes, `!` and the
  `BREAKING CHANGE:` footer for breaking changes, the style checks above,
  examples, and how to fix a failing commit with `jj describe -r`.
- It reaches projects once the usage_rules setup in `lxr.install` exists
  (Phase 1, open). Until then, LXR's own `AGENTS.md` gets a short
  "Commit messages" section pointing at the format.

### 9. LXR adopts it

- LXR's `mise.toml` pins committed; its `.check.exs` runs `mix lxr.commits`.
- From `v0.1.0` on, LXR's own commits are conventional. History before it
  is on the remote and never linted.
- Docs: README (what exists, `jj push`), AGENTS.md (commit messages,
  `jj push`), roadmap (a decision entry and the checklist).

### 10. Tests

- `mix lxr.commits`: unit tests against temporary git repositories
  (good/bad messages, no remote, no repo, override `committed.toml`,
  committed missing). Needs committed on `PATH` in tests and CI (it is
  pinned in LXR's `mise.toml`). 100% coverage applies.
- `lxr.install`: `Igniter.Test` for the `.check.exs` tool and the
  `mise.toml` pin, including a second run that changes nothing and an
  existing different pin that stays.
- e2e: `assert_project.exs` checks the tool and the pin; each variant's
  `mix precommit` now runs the commit check (plain/phx: no repo or no
  history → passes with a note; bootstrap: the conventional first commit).

## Left to the builder

- How `mix lxr.commits` maps commits to committed invocations.
- Resolving LXR's `priv/` path for a `runtime: false` dependency.
- How `lxr.install` edits `mise.toml` (text vs. `mise config set`).
- Argument passing through `jj util exec` → `mise run lxr:push` → `jj git push`.
- Whether the usage rule is a sub-rule file or part of `usage-rules.md`.
- The order of the work (suggested: rules + `mix lxr.commits` + LXR's own
  gate first, then `lxr.install`, then `mise run lxr`, then `jj push`, then
  CI and docs).
