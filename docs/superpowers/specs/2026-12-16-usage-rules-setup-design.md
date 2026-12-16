# usage_rules setup in `lxr.install`: design

Date: 2026-12-16. Status: approved 2026-12-16.

## Intent

LXR's agent rules (`usage-rules.md`, later sub-rules such as `lxr:phoenix`)
and skills (`usage-rules/skills/`) should reach every LXR project, new and
existing, and stay current when the project updates LXR. Today nothing
carries them: the commit message rule in `usage-rules.md` reaches no
project. This change makes `lxr.install` set up
[usage_rules](https://hexdocs.pm/usage_rules) so that `mix usage_rules.sync`
writes LXR's rules into the project's `AGENTS.md` and copies LXR's skills,
and `mix precommit` fails when they are out of date.

It is the open "Extend `lxr.install`" item of roadmap Phase 1 and implements
decision 12. Phase 3 (the actual rules and skills) depends on it.

## Goals

- `lxr.install` adds the usage_rules dependency and writes a `usage_rules:`
  config into `mix.exs` that lists LXR's main rules (and none of its
  sub-rules: those come from the task that installs the matching tool).
- Nothing an agent sees today is lost: rules already synced into
  `AGENTS.md` (in particular the ones Phoenix 1.8 generates) stay.
- `CLAUDE.md` points Claude at `AGENTS.md` (`@AGENTS.md`).
- `mix usage_rules.sync` runs once at install; the gate checks it from then
  on.
- Later tasks can add their own sub-rules (`"lxr:phoenix"`, …) through one
  helper.
- Safe to re-run: a second run changes nothing.

## Non-goals

- Writing the rules and skills themselves (Phase 3).
- `.gitignore` additions (separate change, same roadmap item).
- Sub-rules per tool (`lxr:phoenix` etc.); this design only provides the
  helper they will use.
- LXR's own repository: its `AGENTS.md` stays hand-written. LXR doesn't
  take usage_rules as a dependency.
- A `mix lxr.add.usage_rules` task (approach B, below). Easy to add later.

## Anti-goals

- Removing or rewriting anything a project already has: config entries,
  hand-written `AGENTS.md`/`CLAUDE.md` text, rules synced before.
- `usage_rules: :all` or other implicit lists in new configs (decision 12:
  explicit lists).
- An install that leaves the gate red on a fresh project.

## What exists (checked 2026-12-16)

- **ex_check 0.17.1** has a curated tool
  `{:usage_rules, "mix usage_rules.sync --check", detect: [{:package, :usage_rules}]}`.
  Once usage_rules is a dependency, `mix precommit` runs it. Nothing to add
  to `.check.exs`.
- **usage_rules 1.3.1** (`~> 1.3`):
  - Its installer (`usage_rules.install`) only prints a notice; it writes no
    config.
  - `sync` reads `usage_rules:` from `Mix.Project.config()`. It rewrites only
    the part of the target file between `<!-- usage-rules-start -->` and
    `<!-- usage-rules-end -->`. Text outside is kept. A file without markers
    gets the section appended.
  - Inside, each entry is a section `<!-- <name>-start -->` …
    `<!-- <name>-end -->` with a `## <name> usage` heading. Names are
    `pkg` or `pkg:sub_rule`.
  - The section is replaced by exactly what the config lists: entries not
    in the config disappear on the next sync.
  - A listed package that isn't a dependency is an error (sync fails).
    "Dependency" means a top-level dependency in `mix.exs` (and umbrella
    apps' deps); transitive packages are rejected.
  - A bare package entry (`:lxr`) means the main rules **plus all
    sub-rules** in `usage-rules/` (`sub_rules` defaults to `:all`). A string
    entry `"lxr:phoenix"` means main rules plus that sub-rule. Entries are
    not deduplicated: `[:lxr, "lxr:phoenix"]` writes the main section twice.
    `{:lxr, sub_rules: []}` means main rules only;
    `{:lxr, sub_rules: ["phoenix"]}` adds one sub-rule.
  - `package_skills: [:lxr]` with no skills in LXR is fine (no output).
- **phx_new 1.8.17** writes `AGENTS.md` (unless `--no-agents-md`): Phoenix's
  project notes, then a marked section with `phoenix:elixir`,
  `phoenix:phoenix`, and depending on options `phoenix:ecto`,
  `phoenix:html`, `phoenix:liveview`. The phoenix package (1.8.19) ships
  those as `usage-rules/*.md`, so the same names work as config entries.
  Without them in the config, the first sync would delete Phoenix's rules.
- `lxr.install` already queues `deps.get`, because Igniter fetches an
  installer's new dependencies only before queued tasks.

## Approaches

The *what* had three options; the user picked **A**:

- **A. Keep what's there (picked):** `:lxr` plus every section the
  existing `AGENTS.md` already holds; an existing config only gains `:lxr`.
  Nothing is lost; Phoenix projects keep a long `AGENTS.md`.
- B. A fixed set decided by LXR (e.g. usage_rules' builtin `:elixir`/`:otp`
  instead of Phoenix's copies). More control, overrides what Phoenix ships.
- C. Only `:lxr`, Phoenix rules moved to a `phoenix-framework` skill
  (Phase 4). Short `AGENTS.md`, but Phoenix projects lose their rules until
  Phase 4.

The *how* had two options; the user picked **A**:

- **A. A `Lxr.UsageRules` module called by `lxr.install` (picked).** Same
  shape as `Lxr.Check`; matches decision 12.
- B. The same module plus a `mix lxr.add.usage_rules` task composed by
  `lxr.install`. Fits `lxr.add.<tool>` naming, but nothing needs to run it
  alone yet; it can wrap A later.

Dropped: a `usage_rules:` config that calls LXR code at load time to compute
the list. LXR is `runtime: false` and dev/test-only, so `mix.exs` can't rely
on it, and it breaks "explicit lists".

## Design

### `Lxr.UsageRules` (`lib/lxr/usage_rules.ex`)

Inside `if Code.ensure_loaded?(Igniter)`, like `Lxr.Check`. Full moduledoc,
`@doc` and `@spec` on public functions.

**`setup/1`** does, in order:

1. Adds `{:usage_rules, "~> 1.3", only: [:dev, :test], runtime: false}`
   with `on_exists: :skip`.
2. Writes the config (below).
3. Handles `CLAUDE.md` (below), only when the config's file is
   `AGENTS.md`.

It queues nothing; `lxr.install` queues the sync (see Sync at install).

**`add_sub_rules/2`** (`igniter, ["phoenix", …]`) adds LXR sub-rule names
to the `sub_rules:` list of the `{:lxr, sub_rules: [...]}` entry, skipping
names already there. Later tool tasks use it (`lxr.add.phoenix` adds
`"phoenix"`). (Decided with the user, option A: one LXR entry whose
`sub_rules` list grows, so main rules are always there and sub-rules come
only from the task that installs the tool. The rejected option B, a bare
`:lxr`, would put every LXR sub-rule into every project.) If the config has
no `{:lxr, sub_rules: …}` entry (a bare `:lxr`, a string `"lxr:…"` entry,
or `usage_rules: :all`), it changes nothing: the project chose that itself.

### The config

Written into `project/0` in `mix.exs` as an inline keyword list, through
Igniter (`Igniter.Project.MixProject.update/4` or the same approach
`Lxr.Check` uses for aliases). No separate `usage_rules/0` function is
generated.

**No `usage_rules:` key yet:** write

```elixir
usage_rules: [
  file: "AGENTS.md",
  usage_rules: [{:lxr, sub_rules: []} | <existing sections>],
  skills: [package_skills: [:lxr]]
]
```

where `<existing sections>` come from the sections inside the
`usage-rules-start/end` markers of the project's current `AGENTS.md`,
grouped into one entry per package, in file order, naming exactly the
sections it had: `{:pkg, sub_rules: [subs]}` when the package's main
section was there, `{:pkg, main: false, sub_rules: [subs]}` when it wasn't
(a fresh Phoenix project gives
`{:phoenix, main: false, sub_rules: ["elixir", "phoenix", "html", "liveview"]}`).
Bare `:pkg` or `"pkg:sub"` entries are not used: a bare atom pulls in all
of a package's sub-rules, and string entries side by side each repeat the
package's main rules (corrected after the final review).

A section is kept only if sync can resolve it: the package is a
**top-level** dependency in `mix.exs` (sync rejects transitive ones;
found in the final review) and its
rule file is under `deps/` (`deps/<pkg>/usage-rules.md` or
`deps/<pkg>/usage-rules/<sub>.md`). Sections of `usage_rules` itself
(builtins) and of LXR are always kept, since neither is fetched yet at
install time; LXR's sections become LXR's entry (`lxr:<sub>` into its
`sub_rules`). No `AGENTS.md`, or no markers: just
`[{:lxr, sub_rules: []}]`.

**A `usage_rules:` key exists:** it is the source of truth; `AGENTS.md` is
not read.

- `file:` is never changed. A project that syncs into `CLAUDE.md` keeps
  doing so.
- `usage_rules:` gains `{:lxr, sub_rules: []}` unless it already has an
  LXR entry in any form (`:lxr`, `{:lxr, …}`, `"lxr:…"`) or is `:all`;
  those are the project's own choice and stay as they are. If the key is
  missing, it is added as `[{:lxr, sub_rules: []}]`.
- `skills:` gains `package_skills: [:lxr]`: the key is created if missing;
  `:lxr` is appended to an existing `package_skills` list if not in it.
  `location` and other skill keys are left alone.

### `CLAUDE.md`

Only when the config's `file:` is `"AGENTS.md"`:

- missing: create it with `@AGENTS.md\n`
- exists and has no line that is exactly `@AGENTS.md`: insert
  `@AGENTS.md` and a blank line at the top; the rest is unchanged
- exists with the line: unchanged

### Sync at install

`lxr.install` calls `Lxr.UsageRules.setup/1` after `Lxr.Check.setup/1`,
then queues `deps.get` (as today) and right after it `usage_rules.sync`,
both with `Igniter.add_task/2`. Queued tasks run in order, each in its own
`mix` process, so sync sees the fetched dependency and the new config.
Igniter only adds its own `deps.get` when `mix.exs` has pending changes, so
the explicit one is needed on re-runs and inside `igniter.new`.

The sync writes `AGENTS.md` and `.claude/skills/` (empty for now). These
generated files are committed (decision 12). In a fresh Phoenix project the
first sync adds a `## phoenix:… usage` heading to each Phoenix section; this
is a one-time, harmless change.

### The gate

Nothing to do: ex_check's curated `usage_rules` tool runs
`mix usage_rules.sync --check` in `mix precommit`. When LXR's rules change
and a project updates LXR, its precommit fails until it runs
`mix usage_rules.sync`. That is the intended way rule updates reach
projects.

### Docs

- `lxr.install`'s long doc gains a paragraph on usage_rules: what's
  configured, that `mix usage_rules.sync` regenerates `AGENTS.md` and
  skills, and that precommit checks it.
- README "What exists today" and the roadmap item are updated.

## Tests

`Igniter.Test` tests for `Lxr.UsageRules` (`test/lxr/usage_rules_test.exs`)
and in `lxr.install_test.exs`. One behaviour per test:

- adds the dependency (dev/test, runtime: false)
- new config with only `{:lxr, sub_rules: []}` when there is no
  `AGENTS.md`
- new config keeps Phoenix sections from an `AGENTS.md` with Phoenix's
  markers (fixture text shaped like phx_new 1.8's output, plus fixture
  files `deps/phoenix/usage-rules/*.md` in the test project)
- keeps a section of a transitive package whose rule file is in `deps/`
- drops a section whose rule file isn't in `deps/`
- existing config: adds `{:lxr, sub_rules: []}`, keeps `file:` and other
  entries
- existing config with a bare `:lxr`, or `usage_rules: :all`: unchanged
- existing `skills:` with `package_skills: [:ash]` gains `:lxr`;
  `location` kept
- `add_sub_rules/2` adds only missing names; changes nothing without a
  `{:lxr, sub_rules: …}` entry
- `CLAUDE.md`: created; prepended to existing content; unchanged when the
  line is there; untouched when the config's file is `CLAUDE.md`
- queues `usage_rules.sync` after `deps.get`
- second run changes nothing (`assert_unchanged`)

e2e (`test/e2e/assert_project.exs`, both `plain` and `phx`):

- `usage_rules` is a dev/test, runtime: false dependency
- the config lists `{:lxr, sub_rules: []}`; `phx` additionally lists the
  Phoenix sections
- `AGENTS.md` contains exactly one `<!-- lxr-start -->` section; `phx`
  still has its `phoenix:phoenix` section
- `CLAUDE.md` contains `@AGENTS.md`
- the project's `mix precommit` passes (it already runs), which includes
  `usage_rules.sync --check`

## Left to the builder

- Exact Igniter calls for editing the keyword list in `project/0` and
  parsing the markers in `AGENTS.md`.
- How the fallback (no Igniter) case looks: none needed beyond the existing
  guard, since `Lxr.UsageRules` is only called from Igniter tasks.
- Whether `usage_rules.sync` needs `--yes` when queued (check against a
  real `mix igniter.new` run in e2e).
