# LXR

A personal toolkit for setting up Elixir projects and keeping them on a shared
baseline: project scaffolding, quality tooling, agent rules and skills.

The idea: there's one place that records what a project should contain and how
it is set up, and tasks that apply that to new *and* existing projects.

> **Status: early (roadmap Phase 1).** The pieces below marked *planned* don't
> exist yet. See [`docs/roadmap.md`](docs/roadmap.md) for the plan and the
> decisions behind it.

## How it works

LXR has two halves:

1. **mise tasks, run before a project exists.** Installing LXR means adding
   this repo as a
   [mise remote task include](https://mise.jdx.dev/tasks/task-discovery.html#remote-git-includes).
   After that, `mise run lxr my_app` creates an outer directory and generates
   the project in it with `mix igniter.new`, adding LXR as a dependency. Tool
   versions are pinned in a `mise.toml` inside the project.
2. **An Elixir package used inside the project** as a `:dev`/`:test`,
   `runtime: false` dependency. It brings:
   - Igniter tasks (`mix lxr.*`) that install and configure tools. They are
     safe to run again, so re-running them brings an existing project up to
     the current baseline.
   - Usage rules and skills, synced into the project's `AGENTS.md` and
     `.claude/skills/` by `mix usage_rules.sync` (the setup exists; the
     rules and skills themselves are *planned, Phase 3*).

## Install

Requires [mise](https://mise.jdx.dev) and git.

```sh
curl -fsSL https://raw.githubusercontent.com/kioopi/lxr/main/bootstrap/install | bash
```

LXR's tasks are loaded through `task_config.includes` in your global mise
config (`~/.config/mise/config.toml`). There are two ways to do that, and the
script asks which one you want (or pass `--mode`):

- **`--mode git`**: include the tasks straight from GitHub:
  ```toml
  [task_config]
  includes = ["~/.config/mise/tasks", "git::https://github.com/kioopi/lxr.git//mise-tasks?ref=v0.2.0"]
  ```
  mise only loads `git::` includes with its **experimental** setting on, so
  this mode turns `experimental = true` on in your global config. If it's
  already on, the script uses this mode without asking.
- **`--mode clone`**: clone LXR to `~/.local/share/lxr` (or `$LXR_HOME`) and
  include `~/.local/share/lxr/mise-tasks`. No experimental setting needed.

Both modes install the newest release tag (`main` if there is none yet). To
pick another version, pass `--ref <branch|tag|commit>`, e.g.
`… | bash -s -- --mode clone --ref main`. `~/.config/mise/tasks` is listed
first because setting `includes` replaces mise's default task directories.
Running the script again only replaces LXR's entry.

If jj is installed, the script also adds a `jj push` alias to your jj
config: in LXR projects it checks the commit messages of what you're about
to push (see below), then runs `jj git push` with your arguments. Elsewhere
it's just `jj git push`. An existing `aliases.push` is left alone.

To update to the newest release, run `mise run lxr:update` (or
`lxr:update --ref <ref>`).
- In git mode, it clears mise's cached clone. mise never re-fetches it by
  itself.
- In clone mode, it moves the clone to the ref.

For LXR development, `bootstrap/install --path <checkout>` includes a local
checkout as it is. `lxr:update` never touches a checkout like that.

## Creating a project

```sh
mise run lxr my_app
mise run lxr my_app --elixir 1.20 --erlang 29
mise run lxr my_web --phx --extra tidewave,live_debugger
mise run lxr my_web --phx-args=--no-ecto      # phx.new args need the '=' form
mise run lxr:versions                         # what "latest" resolves to now
```

`mise run lxr my_app` creates:

```
my_app/              outer directory, not a repository (jj workspaces, notes)
├── mise.toml        env only (PROJECT_NAME)
└── my_app/          the project, generated with `mix igniter.new`
    └── mise.toml    the exact Elixir and Erlang versions
```

- **Versions:** `--elixir` and `--erlang` take a version or a prefix (`1.20`,
  `29`). `latest` means the newest stable release. Elixir is always resolved
  to a build for the chosen Erlang major (`-otp-29`).
- **Packages:** LXR is installed through Igniter (which runs
  `mix lxr.install`), plus any `--extra` packages.
- **VCS:** the project gets a jj repository (`--vcs jj`, the default), a git
  repository (`--vcs git`) or none (`--vcs none`). There's one first commit
  with the finished project in it.
- **More options:** `--dir` sets where the outer directory goes (default: the
  current directory). `--lxr` sets where LXR is installed from, e.g.
  `--lxr github:kioopi/lxr@<ref>` or `--lxr path:<checkout>`. By default
  it's the version of LXR the task itself comes from (its release tag or
  commit), so the project and your LXR tasks match.
- **Archives:** missing `igniter_new` and `phx_new` archives are installed
  for the chosen Elixir version.

Run `mise run lxr --help` for all flags.

## What exists today

- **`mix lxr.install`** sets up two quality gates on
  [ex_check](https://hex.pm/packages/ex_check), which runs the tools in
  parallel:
  - `mix precommit`: the full gate, run before calling a change done
  - `mix quick`: the fast gate (compile, format with fixes, credo, tests
    affected by changes), run often while working
  - `mix ci`: the same as `mix precommit`

  Igniter runs it automatically when LXR is installed:

  ```sh
  mix igniter.install lxr@github:kioopi/lxr
  # or, for a new project
  mix igniter.new my_app --install lxr@github:kioopi/lxr
  ```

- **A test coverage gate with [six](https://hex.pm/packages/six).**
  `mix lxr.install` runs `mix lxr.quality`, which runs `mix lxr.add.six`:
  `mix precommit` runs the tests with coverage and fails below the
  threshold. That is 100%, or 30% in projects that depend on Phoenix (a
  fresh Phoenix project is barely above that). Raise it in `test_coverage`
  in `mix.exs` and in `--minimum-coverage` in `.check.exs`. An existing
  `test_coverage` or `.check.exs` tool is never changed.

- **A documentation gate.** `mix lxr.quality` also runs `mix lxr.add.docs`:
  `mix precommit` builds the docs with
  [ex_doc](https://hex.pm/packages/ex_doc) (`--warnings-as-errors`) and
  checks doc and spec coverage with [doctor](https://hex.pm/packages/doctor):
  100%, or low floors in projects that depend on Phoenix (raise them in
  `.doctor.exs`). Modules tagged `@moduledoc internal: true` are left out of
  the generated docs. An existing `docs` setting or `.doctor.exs` is never
  changed.

- **A security gate with [sobelow](https://hex.pm/packages/sobelow).**
  `mix lxr.quality` also runs `mix lxr.add.sobelow`: `mix precommit` runs
  `mix sobelow --exit --skip --private`, and every finding fails it. A
  finding you accept gets a `# sobelow_skip ["<Check>"]` comment above the
  function, with a comment saying why it is safe. Projects without Phoenix
  get a `.sobelow-conf` with `router: :none`. In Phoenix projects each
  pipeline with `put_secure_browser_headers` but no Content-Security-Policy
  (`:browser` in a fresh project) gets a skip comment until a real one is
  set. An existing `.sobelow-conf` or `.check.exs` tool is never changed.

- **`Lxr.Credo.NoModuledocFalse`**: a credo check that forbids
  `@moduledoc false`. Every module gets a moduledoc, and internal modules are
  excluded from the published docs instead. Doctor doesn't catch this, which
  is why the check exists. `mix lxr.add.docs` enables it in projects that
  use credo.

- **Conventional commits.** `mix lxr.install` adds `mix lxr.commits` to
  `mix precommit` and pins [committed](https://github.com/crate-ci/committed)
  in the project's `mise.toml`. It checks that the commits not pushed yet
  are [conventional commits](https://www.conventionalcommits.org/), against
  the rules in LXR's `priv/committed.toml` (one place for every project; a
  project's own `committed.toml` overrides them). `jj push` runs the same
  check before pushing. In a project that already has history,
  `lxr.install` records the current commit as a starting point
  (`--since`), so older commits are never checked. The format is explained
  in `usage-rules.md`.

- **Agent rules through [usage_rules](https://hexdocs.pm/usage_rules).**
  `mix lxr.install` adds usage_rules and a `usage_rules:` config with LXR's
  main rules (`{:lxr, sub_rules: []}`) and skills, and runs
  `mix usage_rules.sync`, which writes them into `AGENTS.md`. `CLAUDE.md`
  includes `AGENTS.md`. Rules the project's `AGENTS.md` already has (Phoenix
  writes its own) stay in the config; an existing config only gains LXR's
  entry. `mix precommit` fails while the synced files are out of date, so
  run `mix usage_rules.sync` after updating LXR. Tasks that install a tool
  add LXR's matching sub-rule with `Lxr.UsageRules.add_sub_rules/2`.

- **`mix lxr.gen.release`** (opt-in, for libraries) adds
  `mise run release <version> [--dry-run]` to the project's `mise.toml`. It
  runs LXR's release script (`deps/lxr/priv/release`): bump the version,
  regenerate `CHANGELOG.md` with git-cliff, run the project's
  `release:check` task and `mix ci`, tag and push. LXR releases itself the
  same way (see Releasing below).

- **`Lxr.Check`**: the helper every LXR task uses for the gates. `setup/1`
  adds ex_check and the aliases; `add_tool/2` adds a tool to `.check.exs`;
  `get_tool/2` reads one without running the file.
  It never adds a tool twice and never overwrites tools or a `precommit`
  alias you changed by hand.

## Development

Tool versions are pinned in `mise.toml`.

```sh
mix deps.get
mix test
mix quick       # the fast gate; run it often while working
mix precommit   # the full gate; run it before calling a change done
mise run e2e    # end-to-end check against a freshly generated project
```

`mise run test:shell` runs the [bats](https://github.com/bats-core/bats-core)
tests for the shell scripts in `mise-tasks/`, `bootstrap/` and
`priv/release` (against a throwaway project; needs jj and git-cliff, pinned
in `mise.toml`).

`mix precommit` runs `mix check` (tools in `.check.exs`, in parallel):
compile warnings, formatting, 100% test coverage
([six](https://hex.pm/packages/six)), `credo --strict`, 100% doc and spec
coverage ([doctor](https://hex.pm/packages/doctor)), ex_doc warnings,
dialyzer, `hex.audit` (needs the network) and unused dependencies.
`mix precommit --retry` reruns only what failed.

`mise run e2e` generates a throwaway project with
`mix igniter.new --install lxr@path:<this checkout>` and runs that project's
`mix precommit`. By default it works in a temp dir and removes it on success;
a failed run keeps the project for inspection.

It generates three variants:
- `plain`: `mix igniter.new` without a framework
- `phx`: Phoenix without Ecto
- `bootstrap`: the full `mise run lxr` from this checkout, which also checks
  the outer/project layout, the version pins and the first commit

Before running each project's gate, it checks the project's generated config
(`test/e2e/assert_project.exs`). It needs the `igniter_new` and `phx_new` mix
archives.

- `--variant plain|phx|bootstrap|all`: which projects to generate (default `all`)
- `--dir <dir>`: generate into `<dir>/e2e_<variant>` instead
- `--keep`: keep the projects even when the run passes

CI (GitHub Actions, `.github/workflows/ci.yml`) only calls mise tasks, so
every CI step runs the same locally: `mise run ci:check` runs the gate and
the shell tests,
`mise run ci:commits` checks the commit messages of a push or pull request,
and `mise run e2e` runs the end-to-end check. `mise run ci:setup` installs the
mix archives; it's meant for fresh CI runners.

### Releasing

LXR is released with its own release script, `priv/release`, the same one
libraries get from `mix lxr.gen.release`. Check a release with a dry run
first; it changes nothing:

```sh
mise run release 0.2.0 --dry-run
```

It lists the commits since the last tag and prints the changelog section
they produce (git-cliff, rules in `priv/cliff.toml`; only conventional
commits are listed). If an entry is wrong, reword its commit
(`jj describe -r <change>`) and run the dry run again. Then:

```sh
mise run release 0.2.0
```

This refuses to run if the version isn't newer than `mix.exs`, its tag
exists, `main` is behind `origin`, a change to be released has no
description, or git and jj disagree. Otherwise it creates a
`chore(release): v0.2.0` change on top of `main`, bumps the version in `mix.exs`,
regenerates `CHANGELOG.md`, runs the project's `release:check` mise task (if
there is one) and `mix ci`, moves `main`, tags it, and pushes both. If a step
fails, nothing is pushed and it prints the `jj op restore` that undoes it.

Agents working in this repo: see `AGENTS.md` in the repository root.

## Layout

```
lxr/
├── lib/
│   ├── lxr/check.ex           # quality gate helper (ex_check)
│   ├── lxr/credo/             # credo checks for LXR projects
│   └── mix/tasks/             # Igniter tasks (mix lxr.*)
├── test/
│   ├── shell/                 # bats tests for mise-tasks/ and bootstrap/
│   └── e2e/                   # checks run inside e2e-generated projects
├── priv/committed.toml        # commit message rules for every project
├── priv/release               # the release script (mise run release)
├── priv/cliff.toml            # changelog rules for releases
├── mise-tasks/lxr/            # published mise tasks: lxr, lxr:versions, lxr:update, lxr:push
├── bootstrap/install          # adds the mise include
├── docs/                      # roadmap, vision
├── mise.toml                  # tool versions (Elixir, Erlang, bats)
├── .mise/tasks/               # tasks for developing LXR (e2e, ci:*, test:shell)
├── .github/workflows/ci.yml   # calls the ci:* and e2e tasks
├── usage-rules.md             # LXR's rules (commit messages); synced into projects later
└── usage-rules/skills/        # planned: vendored and own agent skills
```

`mise-tasks/` holds what users load through the mise include; `.mise/tasks/`
holds development tasks, which are never published.
