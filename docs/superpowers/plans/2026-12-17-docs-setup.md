# docs setup (`lxr.add.docs`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `mix lxr.install` gives every project the documentation standard as a gate (ex_doc without warnings, doctor coverage, no `@moduledoc false`) through a new `lxr.add.docs` task composed by `lxr.quality`.

**Architecture:** `lxr.add.docs` is one Igniter task in three parts (ex_doc, doctor, credo check), each a private pipeline step in `lib/mix/tasks/lxr.add.docs.ex`. It follows `lib/mix/tasks/lxr.add.six.ex` (Docs module, Igniter guard, fallback task, Phoenix detection with `Deps.has_dep?(igniter, :phoenix)`). `.check.exs` changes go only through `Lxr.Check.add_tool/2`.

**Tech Stack:** Elixir, Igniter 0.9, ex_check 0.17, ex_doc 0.40, doctor 0.23, credo 1.7.

**Spec:** `docs/superpowers/specs/2026-12-17-docs-setup-design.md`

## Global Constraints

- Dependencies, each `on_exists: :skip`:
  `{:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false}`,
  `{:doctor, "~> 0.23", only: [:dev, :test], runtime: false}`. credo is never added.
- `.check.exs` tool: `{:ex_doc, "mix docs --warnings-as-errors"}`. doctor is curated: no tool entry.
- Filter, verbatim: `filter_modules: fn _module, meta -> not Map.get(meta, :internal, false) end`.
- `.doctor.exs` plain: all five `min_*` thresholds 100, `exception_moduledoc_required: true`, `struct_type_spec_required: true`, `raise: true` (shape of LXR's own `.doctor.exs`).
- `.doctor.exs` Phoenix: `min_overall_doc_coverage: 45`, `min_overall_moduledoc_coverage: 60`, `min_overall_spec_coverage: 5`, `min_module_doc_coverage: 0`, `min_module_spec_coverage: 0`, plus a comment to raise them.
- Credo check entry: `{Lxr.Credo.NoModuledocFalse, []}`.
- Re-running changes nothing; existing `docs` key, `.doctor.exs`, `.check.exs` tool and unrecognized `.credo.exs` shapes are kept (with a notice where the spec says so).
- LXR standards: `@moduledoc`, `@doc` + `@spec` everywhere; six 100%; `mix precommit` green.
- Version control: jj. One change per task, but only describe/commit if the user has asked for commits in this session.

## Review Focus

1. Project with an existing `docs:` key but no `filter_modules` → kept, notice shows the filter line. (Task 1 test.)
2. Project without `README.md` → `docs/0` has no `main`/`extras` (otherwise ex_doc fails: missing extra). (Task 1 test.)
3. Project with an existing `.doctor.exs` (e.g. thresholds someone raised) → untouched on Phoenix and plain. (Task 2 test.)
4. Project with credo and a `.credo.exs` whose `checks` is a list (old format) or already contains the check → kept, no duplicate; notice only for the list form. (Task 3 tests.)
5. Project without `lib/<app>/application.ex` (no `mod:`) or whose application has a real moduledoc → no change. (Task 3 test.)

---

### Before Task 1

The working copy holds the spec, the roadmap edit and this plan. If commits are wanted: `jj describe -m "docs: docs setup design and plan" && jj new`.

### Task 1: `lxr.add.docs` with the ex_doc part, composed by `lxr.quality`

**Files:**
- Create: `lib/mix/tasks/lxr.add.docs.ex`
- Modify: `lib/mix/tasks/lxr.quality.ex` (compose `"lxr.add.docs"` after `"lxr.add.six"`, list it in `composes` and in `long_doc`)
- Test: `test/mix/tasks/lxr.add.docs_test.exs`, `test/mix/tasks/lxr.quality_test.exs`

**Interfaces:**
- Consumes: `Lxr.Check.add_tool/2`, `Lxr.Check.get_tool/2`.
- Produces: mix task `"lxr.add.docs"` (no args); `Mix.Tasks.Lxr.Add.Docs.Docs.short_doc/0`, `example/0` (`"mix lxr.add.docs"`), `long_doc/0`; `info/2` with `group: :lxr`, `only: [:dev, :test]`, `dep_opts: [runtime: false]`. `igniter/1` is a pipeline `ex_doc/1 |> doctor/1 |> credo_check/1` (later tasks add the last two).

- [ ] **Step 1: Write failing tests** (helpers `content/2`, `tools/1`, `phoenix_project/0` as in `lxr.add.six_test.exs`; `add_docs/1` composes the task):
  - "it adds ex_doc as a dev/test-only dependency": `Deps.get_dep(igniter, :ex_doc) == {:ok, ~s({:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false})}`
  - "it builds the docs with warnings as errors": `{:ex_doc, "mix docs --warnings-as-errors"} in tools(igniter)`
  - "it keeps an existing ex_doc tool": `.check.exs` with `{:ex_doc, "mix docs"}` → unchanged tool
  - "it adds docs/0 with the internal-module filter": `mix.exs` content contains `docs: docs()`, `main: "readme"`, `extras: ["README.md"]` and the filter line verbatim
  - "it adds CHANGELOG.md to the extras when it exists": `test_project(files: %{"CHANGELOG.md" => "# Changelog\n"})` → `extras: ["README.md", "CHANGELOG.md"]`
  - "it leaves out main and extras without a README": project with `README.md` removed → `docs/0` contains the filter but neither `main:` nor `extras:`
  - "it keeps an existing docs key": project with `docs: [main: "Foo"]` → `mix.exs` unchanged apart from deps; a notice contains `filter_modules`
  - "it changes nothing when run a second time": apply, compose again, `assert_unchanged/1`
  - "it is installed as a dev/test-only, non-runtime dependency" and "its long docs include the example invocation" (as in the six tests)
  - In `lxr.quality_test.exs`: "it sets up the docs gate": `{:ok, "{:ex_doc" <> _} = Deps.get_dep(igniter, :ex_doc)`; extend the long_doc test with `"lxr.add.docs"`.

- [ ] **Step 2: Run** `mix test test/mix/tasks/lxr.add.docs_test.exs test/mix/tasks/lxr.quality_test.exs`. Expected: FAIL (task `lxr.add.docs` not found).

- [ ] **Step 3: Implement** the task. `docs/0` is added with `MixProject.update(:project, [:docs], …)` writing `{:code, "docs()"}` only when the key is nil, plus `Igniter.Project.MixProject`/`Igniter.Code.Module` helpers to append `defp docs` to the `MixProject` module (check how Igniter adds a private function; `Igniter.Code.Common.add_code/2` on the module body works). README/CHANGELOG presence: `Igniter.exists?(igniter, path)`. The filter goes in with the spec's comment above it.

- [ ] **Step 4: Run** the same tests, then `mix quick`. Expected: PASS.

- [ ] **Step 5:** (if committing) `jj describe -m "feat(docs): add lxr.add.docs with the ex_doc gate" && jj new`

### Task 2: doctor part

**Files:**
- Modify: `lib/mix/tasks/lxr.add.docs.ex` (`doctor/1`, long_doc section)
- Test: `test/mix/tasks/lxr.add.docs_test.exs`

**Interfaces:**
- Consumes: Task 1's pipeline.
- Produces: `.doctor.exs` in projects.

- [ ] **Step 1: Write failing tests** (read `.doctor.exs` with `Code.string_to_quoted!/1` and pull the keyword list out of the `%Doctor.Config{}` AST, or match on content; doctor isn't a dependency of the test env's code path for `%Doctor.Config{}` eval, so don't eval):
  - "it adds doctor as a dev/test-only dependency": exact dep tuple from Global Constraints
  - "it requires full doc and spec coverage without Phoenix": the five `min_*` keys are 100; `raise: true`, `exception_moduledoc_required: true`, `struct_type_spec_required: true`
  - "it sets low floors with Phoenix": 45 / 60 / 5 / 0 / 0 exactly as in Global Constraints; content mentions raising them
  - "it keeps an existing .doctor.exs": project with `.doctor.exs` containing `min_overall_doc_coverage: 80` → file unchanged (plain and Phoenix)
  - "it adds no doctor tool to .check.exs": no tool named `:doctor`

- [ ] **Step 2: Run** `mix test test/mix/tasks/lxr.add.docs_test.exs`. Expected: the new tests FAIL.

- [ ] **Step 3: Implement** `doctor/1`: add dep; `Igniter.create_new_file(".doctor.exs", content, on_exists: :skip)`; content built from the threshold set chosen by `Deps.has_dep?(igniter, :phoenix)`, with a header comment like LXR's own file.

- [ ] **Step 4: Run** the tests, then `mix quick`. Expected: PASS.

- [ ] **Step 5:** (if committing) `jj describe -m "feat(docs): add doctor coverage thresholds" && jj new`

### Task 3: credo check part and the application moduledoc

**Files:**
- Modify: `lib/mix/tasks/lxr.add.docs.ex` (`credo_check/1`, long_doc section)
- Test: `test/mix/tasks/lxr.add.docs_test.exs`

**Interfaces:**
- Consumes: Task 1's pipeline.
- Produces: `.credo.exs` entry `{Lxr.Credo.NoModuledocFalse, []}`; real moduledoc in `lib/<app>/application.ex`.

- [ ] **Step 1: Write failing tests:**
  - "it replaces @moduledoc false in the application module": project with `lib/test/application.ex` containing `@moduledoc false` (app name from `test_project/0`) → file contains `@moduledoc """` (or a string moduledoc) and no `@moduledoc false`
  - "it leaves other @moduledoc false modules alone": `lib/test/other.ex` with `@moduledoc false` → unchanged
  - "it keeps a real application moduledoc": unchanged file
  - "it warns when credo isn't a dependency": no `.credo.exs` created; a notice mentions `Lxr.Credo.NoModuledocFalse` and credo/vibe_kit
  - "it creates .credo.exs with the check when credo is a dependency": project with `Deps.add_dep({:credo, "~> 1.7"})` → `.credo.exs` evals to a config whose default config has `checks: %{extra: [{Lxr.Credo.NoModuledocFalse, []}]}`
  - "it adds the check to an existing checks map": `.credo.exs` with `checks: %{enabled: [{Credo.Check.Readability.ModuleDoc, []}]}` → `extra` gains the check, `enabled` unchanged
  - "it doesn't add the check twice": `.credo.exs` already mentioning `Lxr.Credo.NoModuledocFalse` (in `enabled`, like LXR's own) → unchanged
  - "it keeps a list-form checks config with a notice": `checks: [{Credo.Check.Readability.ModuleDoc, []}]` → unchanged, notice contains `{Lxr.Credo.NoModuledocFalse, []}`
  - second-run test from Task 1 extended with credo present

- [ ] **Step 2: Run** the tests. Expected: the new tests FAIL.

- [ ] **Step 3: Implement** `credo_check/1`. Application file: `Igniter.Project.Application.app_name/1` gives the app; path `lib/<app>/application.ex`; if it exists, `Igniter.update_elixir_file/3` replacing the `@moduledoc false` attribute node with a string moduledoc. `.credo.exs`: Sourceror zipper on the file; "mentions the check" is any `{:__aliases__, _, [:Lxr, :Credo, :NoModuledocFalse]}` node; find the `checks:` key in the first config map; map form → add/extend `extra:`; anything else → notice.

- [ ] **Step 4: Run** the tests, then `mix quick`. Expected: PASS.

- [ ] **Step 5:** (if committing) `jj describe -m "feat(docs): enable the no-moduledoc-false credo check" && jj new`

### Task 4: usage rule, LXR's own docs, e2e

**Files:**
- Modify: `usage-rules.md` (internal-module rule), `mix.exs` (LXR's `docs/0` gets the filter verbatim), `test/e2e/assert_project.exs` (`expect_docs/2`), `docs/roadmap.md` (tick the docs item), `README.md` if it lists the tasks
- Test: `mise run e2e --variant plain`, `mise run e2e --variant phx`

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1:** Add to `usage-rules.md`, next to the docs standard: internal modules get `@moduledoc internal: true` (never `@moduledoc false`), and public docs don't backtick internal modules (that fails `mix docs --warnings-as-errors`).
- [ ] **Step 2:** Add `expect_docs(config, variant)` to `assert_project.exs`: `config[:docs]` has `filter_modules` (a function), `expect_dep(config[:deps], :ex_doc)` and `:doctor`, `{:ex_doc, "mix docs --warnings-as-errors"}` in `check_tools()`, `.doctor.exs` thresholds 100 (plain) or 45/60/5 (phx) read from `File.read!(".doctor.exs")`.
- [ ] **Step 3:** Run `mise run e2e --variant plain` and `mise run e2e --variant phx`. Expected: both generate, all project expectations met, `mix precommit` passes. On failure: `--keep` and inspect; a Phoenix doc warning or doctor floor miss changes the spec's numbers, so stop and report.
- [ ] **Step 4:** Add the filter to LXR's `mix.exs` `docs/0`; tick the roadmap item; run `mix precommit`. Expected: green.
- [ ] **Step 5:** (if committing) `jj describe -m "test(e2e): check the docs gate in generated projects" && jj new`
