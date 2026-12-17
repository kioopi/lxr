# docs setup (`lxr.add.docs`): design

Status: draft 2026-12-17. Roadmap: Phase 2, "ex_doc" and "doctor";
decision 15.

## Intent

Every LXR project gets the documentation standard as a gate: every module
has a moduledoc, every public function has a doc (and, in plain projects,
a spec), and the docs build without warnings. Apps get this too: their docs
aren't published on Hex but are built and read internally. LXR's own project
already works this way; this task brings the same setup to the projects LXR
installs into.

## Goals

- One task, `mix lxr.add.docs`, for the three parts of the standard:
  ex_doc (the docs build), doctor (coverage) and the
  `Lxr.Credo.NoModuledocFalse` credo check (no `@moduledoc false`, which
  doctor counts as documented).
- `lxr.quality` composes it.
- Internal modules keep their moduledocs (for `h/1` in IEx) but are left out
  of the generated docs: `@moduledoc internal: true`, filtered on that
  metadata.
- A fresh plain project and a fresh Phoenix project both pass
  `mix precommit` after install (e2e).

## Non-goals

- Installing credo. The task enables the credo check only where credo is
  already a dependency; credo itself comes from a later task (vibe_kit).
- Writing moduledocs or docs into Phoenix's generated modules. If generated
  code should be better documented, LXR may ship its own generators later.
- `source_url` / `source_ref` and other publishing options. They belong to
  `lxr.gen.release` (libraries), not to the baseline.
- Options on the task. Thresholds are derived; users edit them by hand.

## Anti-goals

- Lowering a threshold someone raised, or rewriting a `docs/0` or
  `.doctor.exs` someone wrote. Re-running only fills in what's missing.
- Turning off ex_doc's "reference to a filtered module" warning. Public docs
  must not link to pages that don't exist; the usage rule says not to
  backtick internal modules in public docs.

## Spike results (2026-12-17, Phoenix 1.8.19 without Ecto, ex_doc 0.40.5, doctor 0.23)

- `mix docs --warnings-as-errors` passes on a fresh plain and a fresh
  Phoenix project, with the default config and with the `docs/0` below.
- `filter_modules` gets the module's docs-chunk metadata, so
  `@moduledoc internal: true` removes a module from the output.
- A backticked reference from a public doc to a filtered module warns
  ("reference to a filtered module") and so fails the gate.
- doctor on a fresh project:

  | fresh project | doc coverage | moduledoc coverage | spec coverage |
  |---|---|---|---|
  | plain | 100% | 100% | 0% (`hello/0` has a doc but no spec) |
  | Phoenix | 50.0% | 64.3% | 10.0% |

  On Phoenix several generated modules are at 0% doc coverage
  (`<App>Web`, `ErrorHTML`, `ErrorJSON`, `PageController`), so the
  per-module threshold has to be 0.
- (Found by e2e after approval.) The task adds `@spec hello() :: :world` to
  the unchanged `hello/0` that `mix new` generates, so plain projects can
  start at 100% spec coverage. A `hello/0` with a spec or another body is
  left alone.
- Phoenix (and `mix new --sup`) generate `@moduledoc false` only in
  `lib/<app>/application.ex`.

## Approaches

1. **One task for ex_doc, doctor and the credo check (chosen).** They enforce
   one standard; doctor without the credo check has a known hole.
2. Separate `lxr.add.ex_doc` and `lxr.add.doctor`. Rejected: three tasks for
   one rule, and a project could end up with half of it.

## What the task does

### ex_doc

- Dependency `{:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false}`
  (`on_exists: :skip`).
- `.check.exs` through `Lxr.Check.add_tool/2`:
  `{:ex_doc, "mix docs --warnings-as-errors"}`. (ex_doc is curated; this
  changes only the command. An existing `:ex_doc` tool is kept.)
- `mix.exs` `project/0`: `docs: docs()` and a private `docs/0`, only if
  there is no `docs` key:

  ```elixir
  defp docs do
    [
      main: "readme",
      extras: ["README.md"],
      # Modules tagged `@moduledoc internal: true` keep their docs for IEx
      # but are left out of the generated docs.
      filter_modules: fn _module, meta -> not Map.get(meta, :internal, false) end
    ]
  end
  ```

  `extras` also gets `CHANGELOG.md` when the file exists. If `README.md`
  doesn't exist, `main` and `extras` are left out (ex_doc's default main
  page is used).
- An existing `docs` key is kept, with a notice showing the
  `filter_modules` line to add if it has none.

### doctor

- Dependency `{:doctor, "~> 0.23", only: [:dev, :test], runtime: false}`
  (`on_exists: :skip`). doctor is curated; no `.check.exs` change.
- `.doctor.exs`, only if missing, in the shape of LXR's own:
  - plain projects: every threshold 100 (module and overall doc, moduledoc,
    module and overall spec), `exception_moduledoc_required: true`,
    `struct_type_spec_required: true`, `raise: true`.
  - Phoenix projects (`:phoenix` dependency): low floors just under a
    fresh project: `min_overall_doc_coverage: 45`,
    `min_overall_moduledoc_coverage: 60`, `min_overall_spec_coverage: 5`,
    `min_module_doc_coverage: 0`, `min_module_spec_coverage: 0`. A comment
    in the file says to raise them as generated code gets documented.

### credo check

- `lib/<app>/application.ex`: `@moduledoc false` is replaced with a short
  real moduledoc, whether or not credo is present (it's the standard
  either way). Other `@moduledoc false` modules are left for the check to
  report.
- credo is a dependency: `Lxr.Credo.NoModuledocFalse` is added to
  `.credo.exs`:
  - no `.credo.exs`: create a minimal one that adds the check on top of
    credo's defaults (`checks: %{extra: [{Lxr.Credo.NoModuledocFalse, []}]}`)
  - `.credo.exs` with a `checks` map that doesn't mention the check: add it
    to `enabled` if the map has that list (the shape `mix credo gen.config`
    writes; credo ignores `extra` next to `enabled`), otherwise to `extra`
    (found in the final review)
  - any other shape (list-form `checks`, code that isn't a literal): keep
    the file, and a notice shows the line to add
- credo is a dependency: `mix deps.compile lxr --force` is queued. The
  check module only compiles when credo is loaded, so an LXR compiled
  before credo was added lacks it and credo skips it as undefined (found by
  e2e).
- credo is not a dependency: a notice says the check isn't enabled and how
  to get it (install credo through the vibe_kit/credo task, then run
  `mix lxr.add.docs` again).

### usage rule

`usage-rules.md` gets the internal-module rule: mark internal modules with
`@moduledoc internal: true`, never `@moduledoc false`; don't backtick
internal modules in public docs. LXR's own `docs/0` adopts the same
`filter_modules`.

## Verification

- `Igniter.Test` tests for each part, plain and Phoenix fixtures, existing
  config kept, and a second run changes nothing.
- e2e (plain and phx): `assert_project.exs` checks the `docs` config,
  `.doctor.exs` thresholds and the `:ex_doc` tool; both projects pass
  `mix precommit`.

## Left to the builder

- Notice wording, the application moduledoc text, test fixture shapes.
- How `.credo.exs` is edited (Igniter/Sourceror on the map literal).
