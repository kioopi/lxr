# AGENTS.md

LXR is a personal toolkit for Elixir projects: project setup, quality tooling,
agent rules and skills. Read `docs/roadmap.md` for where it is going and which
decisions are already made. Read `docs/vision.md` for the original vision.

## How LXR is used

LXR has two halves:

1. **mise tasks** in `mise-tasks/` run *before* a project exists. Users load
   them with a mise remote git include and run `mise run lxr <name> …`.
   - They create an outer directory, then run `mix igniter.new` inside it,
     adding LXR as a dependency. The project's tool versions go in a
     `mise.toml` inside the project repo.
   - mise task names use `:` (`lxr:ash`). Task files must be executable and
     use `#USAGE` / `#MISE` headers.
2. **The Elixir package** runs *inside* a project as a `:dev`/`:test`
   dependency. It provides:
   - Igniter tasks in `lib/mix/tasks/` (`mix lxr.*`)
   - usage rules (`usage-rules.md`, `usage-rules/*.md`)
   - skills (`usage-rules/skills/<name>/SKILL.md`), synced into projects by
     `mix usage_rules.sync`

## Directory layout

- The jj/git repository is this directory.
- The parent directory (`../`) is the "outer" directory. It is **not** part
  of the repo and holds things that don't belong in it (jj workspaces, notes,
  its own `mise.toml` for env). Never put project files there.
- Tool versions (Elixir, Erlang) are pinned in `mise.toml` in this directory.
  CI and local work both use it.
- `.mise/tasks/` holds tasks for developing LXR (`e2e`, `ci:setup`,
  `ci:check`, `test:shell`). `.github/workflows/ci.yml` only calls those
  tasks; change the tasks, not the workflow.
  `mise-tasks/` holds the tasks published to users through the mise include
  (`lxr`, `lxr:versions`, `lxr:update`). Don't mix the two.
- `priv/release` is the release script, shared by LXR (`mise run release`,
  defined in `mise.toml`) and libraries (`mix lxr.gen.release`). It runs
  inside other projects from `deps/lxr/priv/`, so it must only rely on its
  own directory (for `cliff.toml`) and the current project.
- `bootstrap/install` is published too. It must work on its own, piped from
  `curl`, without the rest of the repo.
- The full planned layout is in `README.md` (Layout).

## Commands

```sh
mix deps.get
mix test
mix format
mix quick
mix precommit
mise run test:shell
mise run e2e
```

Run them from this directory; mise picks up the tool versions from
`mise.toml`.

**Run `mix quick` often while working** (compile, format with fixes, credo,
tests affected by your changes).

**Run `mix precommit` when you are done with a change and fix everything it
reports.** It runs `mix check` (ex_check, tools in `.check.exs`, in parallel):
compile warnings, formatting, 100% test coverage (six), credo, doc and spec
coverage (doctor), ex_doc warnings, dialyzer, security checks (sobelow),
`hex.audit` and unused deps.
`mix precommit --retry` reruns only what failed; `--format agent` prints
compact output for agents. `mix ci` is the same as `mix precommit`.

**Run `mise run e2e` after changing an Igniter task.** It generates a real
project with `mix igniter.new --install lxr@path:<this checkout>` and runs that
project's `mix precommit`. Unit tests with `Igniter.Test` don't catch
everything a real project hits (dependency resolution, compile in the
consumer, generated formatting). Use `--keep` to inspect the result.

## Writing shell scripts (mise-tasks/, bootstrap/, priv/release)

- Use bash with `set -euo pipefail`. mise passes flags as `usage_*`
  variables, and scripts that are also run directly must fall back to
  defaults when those are unset.
- Test them with bats in `test/shell/` (`mise run test:shell`). Never let a
  test touch the real user config: use `MISE_GLOBAL_CONFIG_FILE`, fixture
  files and `$BATS_TEST_TMPDIR`.
- A test that expects failure checks the exact exit status, not just non-zero.
  Otherwise "command not found" (127) passes it.
- Anything that needs the network or a full project generation belongs in
  `mise run e2e`, not in bats.

## Writing Igniter tasks

- Follow the structure of `lib/mix/tasks/lxr.install.ex`:
  - a separate `Docs` module
  - an `if Code.ensure_loaded?(Igniter)` guard
  - a fallback task that explains Igniter is required
- Naming:
  - `lxr.install` is the entry point.
  - `lxr.add.<tool>` installs one tool.
  - `lxr.gen.<thing>` generates files.
  - `lxr.quality` composes the quality tasks.
- **Tasks must be safe to re-run.** Running a task again on a project that
  already has the setup must change nothing, or only fill in what's missing.
  Use `on_exists: :skip`, `if_exists:` and similar options. Never blindly
  overwrite user config.
- Never edit the gate aliases directly. Go through `Lxr.Check`: `setup/1`
  for the aliases, `add_tool/2` for tools in `.check.exs`. Prefer ex_check's
  curated tools (they run once the package is installed); order with `deps:`.
- ex_check runs `ex_unit` in `:test` and other tools in `:dev`. Add tools as
  `only: [:dev, :test], runtime: false`.
- Every task has tests using `Igniter.Test` (`test_project/1`,
  `assert_creates/3`, `assert_has_patch/3`, `assert_unchanged/1`). Include a
  test that running the task a second time changes nothing.

## Standards

These are the standards LXR pushes onto other projects. LXR follows them too.

- **TDD:** write a failing test first, then the smallest change that makes it
  pass, one slice at a time.
- **Small iterations:** small, reviewable changes. In Phoenix or Ash work, do
  the domain/core first and verify it with tests and iex, then the UI.
- **Docs:**
  - Every module has a `@moduledoc`, internal ones included. Exclude internal
    modules from the published docs in `mix.exs` instead of using
    `@moduledoc false`.
  - Every public function has a `@doc` and a `@spec`. This includes the
    `Docs` helper modules of mix tasks.
  - Don't use `@moduledoc false`. Doctor doesn't catch it, so the
    `Lxr.Credo.NoModuledocFalse` credo check does.
- **ADRs:** record decisions that are hard to reverse in `docs/adr/`.
- **Architecture checks:** use reach (`.reach.exs`). Don't enable the boundary
  compiler (see the roadmap note).
- **Dependencies:** keep them up to date. Prefer hex releases; use git deps only
  where needed (e.g. forks waiting for upstream).

## Version control

- **Jujutsu (`jj`)** runs on top of git. The git working copy is often on a
  detached HEAD. This is normal; don't "fix" it with branches or resets.
- Use `git` only for read-only inspection.
- Commit messages are [conventional commits](https://www.conventionalcommits.org/)
  (`feat(scope): add x`; rules in `priv/committed.toml`, explained in
  `usage-rules.md`). `mix precommit` checks the commits not pushed yet
  (`mix lxr.commits`); push with `jj push`, which checks them first.
- Don't commit, describe or push unless asked.

## Third-party content

Vendored skills and rules (Zornek, jujutsu-skill, …) are MIT licensed. Keep
the upstream copyright notice and source in the skill's frontmatter or a
NOTICE file when copying or adapting them.
