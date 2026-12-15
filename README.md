# LXR

A personal toolkit for setting up Elixir projects and keeping them on a shared
baseline: project scaffolding, quality tooling, agent rules and skills.

The idea: there's one place that records what a project should contain and how
it is set up, and tasks that apply that to new *and* existing projects.

> **Status: early (roadmap Phase 0).** The pieces below marked *planned* don't
> exist yet. See [`docs/roadmap.md`](docs/roadmap.md) for the plan and the
> decisions behind it.

## How it works

LXR has two halves:

1. **mise tasks, run before a project exists** (*planned, Phase 1*).
   Installing LXR means adding this repo as a
   [mise remote task include](https://mise.jdx.dev/tasks/task-discovery.html#remote-git-includes).
   After that, `mise run lxr my_app` creates an outer directory and generates
   the project in it with `mix igniter.new`, adding LXR as a dependency. Tool
   versions are pinned in a `mise.toml` inside the project.
2. **An Elixir package used inside the project** as a `:dev`/`:test`,
   `runtime: false` dependency. It brings:
   - Igniter tasks (`mix lxr.*`) that install and configure tools. They are
     safe to run again, so re-running them brings an existing project up to
     the current baseline.
   - Usage rules and skills, synced into the project by
     `mix usage_rules.sync` (*planned, Phase 3*).

## What exists today

- **`mix lxr.install`** sets up the baseline `precommit` alias
  (`compile --warnings-as-errors`, `format --check-formatted`, `test`), adds
  `ci` as an alias for it, and makes both run in the `:test` environment.
  Igniter runs it automatically when LXR is installed:

  ```sh
  mix igniter.install lxr@github:kioopi/lxr
  # or, for a new project
  mix igniter.new my_app --install lxr@github:kioopi/lxr
  ```

- **`Lxr.Credo.NoModuledocFalse`**: a credo check that forbids
  `@moduledoc false`. Every module gets a moduledoc, and internal modules are
  excluded from the published docs instead. Doctor doesn't catch this, which
  is why the check exists.

- **`Lxr.Precommit.add_step/2`**: the helper every LXR task uses to add a
  check to `precommit`. It keeps steps in a fixed order, so each tool lands in
  the same place whichever task adds it first. It never adds a step twice and
  never overwrites steps you changed by hand.

## Development

Tool versions are pinned in `mise.toml`.

```sh
mix deps.get
mix test
mix precommit   # the full gate; run it before calling a change done
mise run e2e    # end-to-end check against a freshly generated project
```

`mix precommit` covers compile warnings, formatting, 100% test coverage
([six](https://hex.pm/packages/six)), `credo --strict`, 100% doc and spec
coverage ([doctor](https://hex.pm/packages/doctor)), ex_doc warnings and
dialyzer.

`mise run e2e` generates a throwaway project with
`mix igniter.new --install lxr@path:<this checkout>` and runs that project's
`mix precommit`. By default it works in a temp dir and removes it on success;
a failed run keeps the project for inspection.

It generates two variants, `plain` and `phx` (Phoenix without Ecto), and
checks each project's generated config (`test/e2e/assert_project.exs`) before
running its gate. It needs the `igniter_new` and `phx_new` mix archives.

- `--variant plain|phx|all`: which projects to generate (default `all`)
- `--dir <dir>`: generate into `<dir>/e2e_<variant>` instead
- `--keep`: keep the projects even when the run passes

CI (GitHub Actions, `.github/workflows/ci.yml`) only calls mise tasks, so
every CI step runs the same locally: `mise run ci:check` runs the gate, and
`mise run e2e` runs the end-to-end check. `mise run ci:setup` installs the
mix archives; it's meant for fresh CI runners.

Agents working in this repo: see `AGENTS.md` in the repository root.

## Layout

```
lxr/
├── lib/
│   ├── lxr/precommit.ex       # precommit alias helper
│   ├── lxr/credo/             # credo checks for LXR projects
│   └── mix/tasks/             # Igniter tasks (mix lxr.*)
├── test/
├── docs/roadmap.md
├── mise.toml                  # tool versions (Elixir, Erlang)
├── .mise/tasks/               # tasks for developing LXR itself (e2e, ci:*)
├── .github/workflows/ci.yml   # calls the ci:* and e2e tasks
├── mise-tasks/                # planned: published mise tasks (lxr, lxr:ash, …)
├── usage-rules.md             # planned: rules synced into projects
├── usage-rules/skills/        # planned: vendored and own agent skills
└── bootstrap/install          # planned: adds the mise include
```

`mise-tasks/` holds what users load through the mise include; `.mise/tasks/`
holds development tasks, which are never published.
