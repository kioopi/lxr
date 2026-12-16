# Release task and tag defaults: design

Date: 2026-12-16. Roadmap: Phase 1, "Release tags so `--ref` and
`--lxr …@<ref>` have something stable to pin".

## Intent

1. **One release command for LXR and the libraries built with it.**
   margaret_hamilton and mdex_block_tags each carry their own copy of
   `scripts/release` (plus `scripts/test/release` and `cliff.toml`). The
   copies are identical except for one project-specific step. LXR ships the
   script once; projects opt in and get updates with their LXR dependency.
2. **Stable defaults.** Installing LXR and creating a project should pin a
   released tag, not `main`. mise caches remote includes forever, so a
   branch ref is both unstable (whatever `main` was on first fetch) and
   frozen (never moves). Tags make "which LXR does this project use" a
   real answer.

## Goals

- `priv/release`: the shared release script, a generalised port of
  mdex_block_tags' `scripts/release`.
- `priv/cliff.toml`: the shared changelog config, with a `ci` group.
- `mix lxr.gen.release`: opt-in Igniter task that wires the script into a
  project.
- LXR releases itself with the same script (`mise run release`).
- `bootstrap/install` and `lxr:update` default to the newest release tag;
  `mise run lxr` installs the LXR ref it was itself loaded from.
- Switch margaret_hamilton and mdex_block_tags over (separate follow-up,
  in their repos, after LXR has a release containing this).

## Non-goals

- Release flow for applications (deploys: Phase 8, Xamal). Apps don't get
  this task.
- Adding the task in `lxr.install`. It is opt-in. A later `--lib` preset
  for `mise run lxr` may call `lxr.gen.release`; not now.
- Publishing to Hex from the script. It still only prints the steps.
- Choosing the version automatically from commit types. The user passes
  the version; the dry run shows the changes so they can decide.

## Anti-goals

- A release that pushes anything before every check has passed, or that
  leaves the repo in a state `jj op restore` can't undo.
- Projects silently running a different release script than their pinned
  LXR version (rules out a global `lxr:release` mise task).
- Making a release edit LXR's own scripts to bump hard-coded defaults.

## Approaches

The script lives once, in LXR's `priv/`. How a project runs it:

- **A. mise task pointing into `deps/lxr` (chosen).** `lxr.gen.release`
  adds to the project's `mise.toml`:
  ```toml
  [tasks.release]
  description = "Cut a release: bump the version, update CHANGELOG.md, run the gate, tag and push"
  file = "deps/lxr/priv/release"
  ```
  Verified with mise 2026.12.6: a `file =` task parses the script's
  `#USAGE` header, so `mise run release 0.3.0 --dry-run` and
  `mise run release --help` work. Same command as the libraries use today;
  shell scripts stay mise tasks.
- B. `mix lxr.release` wrapping the script: exists in every LXR project
  (not opt-in), runs `mix ci` from inside mix, and breaks the "shell is
  mise, mix is Igniter" split. Rejected.
- Rewriting the release in Elixir (throws away a tested script) and a
  global `lxr:release` mise task (runs the user's LXR, not the project's)
  were ruled out.

## Design

### `priv/release`

Port of `~/projects/mdex_block_tags/scripts/release` (identical to
margaret_hamilton's except the conformance step). Keep its behaviour:

- `<version>` (leading `v` stripped), `--dry-run`, `-h/--help`;
  `#MISE`/`#USAGE` headers.
- Whole body in `main()` (jj rewrites files on disk; here the script sits
  in `deps/` or is LXR's own `priv/release`, which `jj new main` can
  rewrite, so keep the guard).
- Refuses: non-SemVer or not-newer version, existing tag, no single
  `main` bookmark, `main` behind `main@origin`, undescribed changes since
  the last tag, git refs disagreeing with jj, running from a secondary jj
  workspace (no `.git`).
- **First release (my call):** with no earlier `v*` tag below `main`, the
  script no longer refuses. The changelog covers the whole history
  (`git cliff` without a range; unconventional commits are filtered out),
  the undescribed-changes check covers `::main`, and the version may
  *equal* `@version` (a new project releasing the `0.1.0` its `mix.exs`
  already says; then `mix.exs` isn't edited). The dry run says "first
  release". With a tag, everything is as in the original.
- Records `jj op log` id; on failure prints `jj op restore <id>`.
- Creates `chore(release): vX.Y.Z` on top of `main`, bumps `@version` in
  `mix.exs`, regenerates `CHANGELOG.md` with git-cliff, runs the gate,
  `jj new`, moves `main`, sets the tag, `jj git push --bookmark main --tag`.

Changes from the original:

- **Project root:** `cd "$(jj root)"` from the current directory, not from
  the script's location (the script is in `deps/`).
- **cliff config:** the project's own `cliff.toml` if present, otherwise
  LXR's `priv/cliff.toml` (found relative to the script), passed with
  `git cliff --config`. Same override rule as `committed.toml`.
- **Project check hook:** if the project defines a mise task
  `release:check`, run `mise run release:check` before the gate; a failure
  aborts the release. (margaret_hamilton's conformance report goes there.)
- **Gate:** `mix ci` as today.
- **Hex hint:** print the Hex publishing steps only if `mix.exs` has a
  `package:` key; otherwise print just the "Released" summary.
- **Commit check:** the release commit must pass `mix lxr.commits`
  (`chore(release): v0.2.0` already does); no change expected.

### `priv/cliff.toml`

The libraries' `cliff.toml` plus `{ message = "^ci", group = "CI" }`
(before the `chore` skip). `revert` commits: group "Reverts". Otherwise
unchanged.

### `mix lxr.gen.release`

Igniter task, structured like `lxr.install` (Docs module, `Code.ensure_loaded?`
guard, fallback task). It:

- adds `[tasks.release]` (above) to the project's `mise.toml` via
  `Lxr.Mise` (extend it with a task-adding function if needed); leaves an
  existing `release` task alone with a notice;
- pins `git-cliff` in `mise.toml` (`Lxr.Mise.pin_tool`, version owned by
  LXR like `committed`'s);
- does **not** create `CHANGELOG.md` (my call). The script regenerates
  the whole file from history on every release (`git cliff -o`, as the
  libraries do today), so anything written by hand is replaced. If a
  `CHANGELOG.md` already exists, the task prints a notice saying so.
  `priv/cliff.toml` keeps the libraries' empty header, so their changelogs
  don't change shape;
- adds a "Releasing" section notice (the task prints how to release; it
  doesn't edit the README).

Re-running changes nothing. Tests with `Igniter.Test`, including the
second-run test. e2e: the `plain` variant runs `lxr.gen.release` and
`mise run release 0.1.1 --dry-run` is *not* run there (needs a tag and
history); the generated config is asserted in `assert_project.exs`.

### LXR's own release

`.mise/tasks/release` is a one-line wrapper (or `file =` entry in LXR's
`mise.toml`) running `priv/release`. git-cliff is pinned in LXR's
`mise.toml`. LXR has no `package:` in `mix.exs`, so no Hex hint. The
first release with this script is `v0.2.0`.

### Tests for the script

Port `scripts/test/release` (sandbox copy of the repo, local bare remote)
as a development task `.mise/tasks/test/release` in LXR, run in CI via
`ci:check` or its own step. It covers the refusals, dry run, a real
release, the `release:check` hook (pass and fail), the project
`cliff.toml` override and the Hex hint toggle. Pure-shell parts (argument
parsing, version comparison) may get bats tests in `test/shell/`.

### Tag defaults

- **`bootstrap/install`**: `--ref` defaults to the newest `v*` tag of the
  repo, from `git ls-remote --tags --refs "$repo" 'v*'`, sorted with
  `sort -V`, pre-releases skipped. Falls back to `main` with a warning if
  there is no tag or no network answer. Help text and README updated.
- **`lxr:update`**: same default (it calls `bootstrap/install`; pass no
  `--ref` and let install resolve it, or resolve it the same way).
- **`mise run lxr`**: `--lxr` defaults to `github:kioopi/lxr@<ref>`, where
  `<ref>` is the ref of the checkout the task runs from: the exact `v*`
  tag at its HEAD if there is one, otherwise its commit sha. Both the
  clone (`~/.local/share/lxr`) and the git include cache are git
  checkouts. A development checkout (neither) keeps today's default
  `github:kioopi/lxr` and says so; developers use `--lxr path:…`.
  Explicit `--lxr`/`LXR_SOURCE` always wins.
- Roadmap decision 2/3 and README updated accordingly.

## Constraints

- Shell: bash, `set -euo pipefail` (the original uses `-Eeuo` for the ERR
  trap; keep that), usage_* fallbacks, bats tests never touch real user
  config.
- `bootstrap/install` must still work standalone, piped from curl.
- Igniter task rules from `AGENTS.md`: re-runnable, `Igniter.Test` tests,
  100% coverage, docs and specs.
- git-cliff reads git refs; the jj/git consistency checks stay.

## Path dependencies (my call: unsupported)

`file = "deps/lxr/priv/release"` only exists when LXR is a git or Hex
dependency. With `lxr@path:…` (e2e, development) `deps/lxr` is missing
and `mise run release` fails with a missing file. That's accepted:
releases are cut in real projects, which use `github:`. `lxr.gen.release`
prints a notice when LXR is a path dependency; e2e asserts the generated
config only.

## Left to the builder

- Exact git-cliff version to pin.
- Whether LXR's own release entry is a `.mise/tasks` wrapper or a `file =`
  entry in `mise.toml`.
- How `Lxr.Mise` adds a task table (toml editing approach already used
  for `pin_tool`).
- Whether Igniter accepts `lxr@github:kioopi/lxr@<sha>`; if not, use the
  tag only and fall back to no ref for untagged checkouts.
