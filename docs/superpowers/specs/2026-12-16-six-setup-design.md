# six setup (`lxr.add.six`): design

Status: approved 2026-12-16. Roadmap: Phase 2, "six"; decision 15.

## Intent

Every LXR project gets a coverage gate: `mix test` writes coverage data, and
six fails `mix precommit` when coverage falls below the project's threshold.
LXR's own project already works this way; this task brings the same setup to
the projects LXR installs into.

## Goals

- `mix lxr.add.six` installs and configures six from Hex.
- The threshold is 100%, or 30% when the project depends on `:phoenix`
  (decision 15: start where a fresh project is; raise by hand or through
  later installers).
- `lxr.quality` exists and composes `lxr.add.six`; `lxr.install` composes
  `lxr.quality`. (Decision 5. Later quality tasks join `lxr.quality`.)
- A fresh plain project and a fresh Phoenix project both pass
  `mix precommit` after install (e2e).

## Non-goals

- ex_crap (deferred: crashes without `:tools`; see roadmap).
- The fork's `six.install` and a git dependency on it.
- A threshold option on the task. The value is derived; users edit it by hand.

## Anti-goals

- Lowering a threshold someone raised. Re-running never changes an existing
  `test_coverage` or an existing `.check.exs` tool.

## Approaches

1. **LXR writes the config, six from Hex (chosen).** A few lines of Igniter;
   no git dependency in every project.
2. Compose the fork's `six.install` via a git dependency. Rejected: every
   project would depend on a personal branch until upstream merges it.
3. Wait for upstream to ship an installer. Rejected: blocks Phase 2.

## What the task does

- Dependency `{:six, "~> 0.4", only: [:dev, :test], runtime: false}`
  (`on_exists: :skip`).
- `mix.exs` `project/0`: `test_coverage: [tool: Six, threshold: N,
  minimum_coverage: N]`, only if there is no `test_coverage` key at all. An
  existing one (other tool, other values) is kept as it is.
  (Without `tool: Six`, Mix's own default threshold of 90% would fail a
  Phoenix project's tests.)
- `mix.exs` `cli/0`: `preferred_envs` `six`, `six.detail`, `six.html` → `:test`,
  each only if missing.
- `.check.exs` through `Lxr.Check.add_tool/2`:
  - `{:ex_unit, "mix test --cover --export-coverage default", retry: "mix test --failed"}`
  - `{:six, "mix six --import-cover cover --minimum-coverage N", deps: [:ex_unit]}`
    (in import mode six ignores `test_coverage`, hence the flag).
- If `.check.exs` already has an `:ex_unit` tool whose command lacks
  `--export-coverage`, it is kept and a notice says to add
  `--cover --export-coverage default` (six reads that data).
- `.gitignore`: lines `/cover/` and `/.six/`, each only if missing; the file
  is created if absent.

## Left to the builder

- Notice wording, test fixture shapes, module layout inside the task.
- How the `.gitignore` lines are detected (exact line match is fine).
