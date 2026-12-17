# LXR Roadmap

LXR collects the tasks, helpers, agent rules and skills used in my Elixir
projects. It works on both sides of a project's life:

- **Before the project exists:** mise tasks, loaded via remote git include,
  create the outer directory and run `mix igniter.new`.
- **Inside the project:** LXR is a `:dev`/`:test` dependency. It brings Igniter
  tasks (`mix lxr.*`), usage rules and skills.

Every LXR task must be safe to run again. Running a task on an existing project
should bring that project up to the current baseline, not only set up new ones.

The original idea dump lives in [`vision.md`](vision.md).

---

## Architecture decisions

These are agreed. Record anything larger as an ADR under `docs/adr/` once that
exists.

1. **Two halves.**
   - `mise-tasks/` holds the bootstrap that runs before a project exists.
   - `lib/mix/tasks/` holds the Igniter tasks that run inside a project.
2. **Installing LXR means adding a mise include**, nothing else:
   ```toml
   [task_config]
   includes = ["~/.config/mise/tasks", "git::https://github.com/kioopi/lxr.git//mise-tasks?ref=vX.Y.Z"]
   ```
   - `includes` *replaces* the default task directories, so the local directory
     has to stay in the list.
   - mise caches remote includes, so a branch ref never updates. Pin tags:
     `bootstrap/install` and `lxr:update` default to the newest `vX.Y.Z` tag
     (`git ls-remote`, pre-releases skipped; `main` if there is none).
   - Task names use `:`. `mise-tasks/lxr/_default` becomes `lxr` and
     `mise-tasks/lxr/ash` becomes `lxr:ash`.
   - Task files need the executable bit committed to git.
3. **New projects get LXR through Igniter:**
   `mix igniter.new foo --install lxr@github:kioopi/lxr@vX.Y.Z`.
   - The mise task passes the same ref it was loaded from (the tag, or the
     commit, of the clone or of mise's cached git include), so the bootstrap
     and the dependency never drift apart. A development checkout installs
     `main`.
   - Igniter always writes `override: true`.
   - SSH git URLs break Igniter's parser. Use `github:`.
4. **The dependency shape in consumer projects** is
   `{:lxr, github: ..., only: [:dev, :test], runtime: false}`.
   - LXR's own `igniter` dependency becomes `optional: true, runtime: false`.
5. **Task naming:**
   - `lxr.install` is the entry point Igniter calls. It composes the others.
   - `lxr.add.<tool>` installs and configures one tool.
   - `lxr.gen.<thing>` generates files, such as `.reach.exs` or the ADR scaffold.
   - `lxr.quality` composes every quality task.
6. **The gates run on [ex_check](https://hex.pm/packages/ex_check), and one
   module owns them.** `Lxr.Check` sets up the aliases and adds tools to
   `.check.exs`; tasks never edit the aliases directly. (Before 2026-12-15
   `Lxr.Precommit` kept a fixed order of steps in the alias; tool `deps:` in
   `.check.exs` replace that ordering.)
   - `precommit: ["check --except ex_unit_stale"]` is the real alias; `ci` is
     `["precommit"]` unless a project already defines its own `ci`.
   - Phoenix generates a `precommit` alias. `Lxr.Check` replaces it when all
     its steps are covered by ex_check's curated tools (compile, deps.unlock,
     format, test) and otherwise keeps it with a notice.
   - ex_check runs `ex_unit` in `:test` and every other tool in `:dev`, so
     `preferred_envs` for the aliases does nothing. Tools are added as
     `only: [:dev, :test], runtime: false`.
   - Curated tools (dialyzer, doctor, ex_doc, sobelow, mix_audit,
     usage_rules, hex_audit, unused_deps, …) run as soon as their package is
     installed; `lxr.add.*` tasks mostly add the dependency and config.
     Tools ex_check doesn't know (six, crap, ex_dna, reach, argus) are added
     with `Lxr.Check.add_tool/2`.
   - Spike results (lxr itself, warm): the full gate takes about 10 s with
     ex_check vs 7–9 s sequentially (dialyzer sets the floor, each tool is
     its own `mix` process); the fast gate takes 3–4 s. The gain is the fast
     gate, `--retry`, `--fix` and `--format agent`, not speed on small
     projects. `hex_audit` needs the network.
7. **Rules and skills ship with the dependency.**
   - `usage-rules.md`, `usage-rules/*.md` and `usage-rules/skills/<name>/SKILL.md`
     are synced into projects by `mix usage_rules.sync` with
     `skills: [package_skills: [:lxr]]`.
   - Third-party skills are vendored and adapted, not installed live. Keep
     their MIT notices.
8. **The devcontainer is its own project.** LXR installs and uses it but does
   not contain it. See Phase 7.
9. **Architecture checks use reach, not boundary.** See the boundary note
   below.
10. **Tool versions live in the repo.** Each project (LXR included) pins
    Elixir and Erlang in its own `mise.toml`, the one source for CI and local
    work. The outer directory's `mise.toml` only holds what's outside the
    repo (env, outer-dir tasks).
11. **CI is a thin wrapper around mise tasks.** The workflow calls `ci:*` and
    `e2e` tasks, which run the same locally. LXR is hosted on GitHub
    (`kioopi/lxr`) and uses GitHub Actions.
12. **Agent rules come from LXR through usage_rules.** (decided 2026-12-15)
    - Projects use `AGENTS.md` as the usage_rules file, and `CLAUDE.md`
      contains `@AGENTS.md`.
    - LXR's standards live in its own `usage-rules.md` (main rules, inlined:
      short, always relevant) and sub-rules (`lxr:jj`, `lxr:phoenix`, …) that
      the task installing a tool adds. There's no separately generated
      preamble.
    - Big, advanced or occasional topics (TDD, ADRs, dependency updates) are
      skills, loaded on demand.
    - `package_skills: [:lxr]` copies *all* of LXR's skills (usage_rules can't
      select a subset), so LXR ships a curated core only: tdd, adr,
      elixir-deps-update, jujutsu. Other skills live elsewhere (a separate
      package, or personal installs).
    - Explicit dependency lists, not `:all`.
    - `Lxr.UsageRules` edits the config the way `Lxr.Precommit` edits the
      alias: it adds missing entries, never removes or overwrites, and running
      it again changes nothing.
    - `usage_rules.sync --check` is part of precommit, so rule updates in
      LXR (or any dependency) reach projects. Generated files (`AGENTS.md`,
      `.claude/skills/`) are committed.
13. **Two gates: `mix quick` for development, `mix precommit` for done.**
    `quick` is `check --fix --only compiler --only formatter --only credo
    --only ex_unit_stale`: compiles, formats (fixing), credo, and only the
    tests affected by changes (`mix test --stale`, the `ex_unit_stale` tool,
    which `precommit` excludes). A tool with `enabled: false` never runs, not
    even with `--only`, hence `--except`.
14. **Conventional commits are part of the baseline.** (decided 2026-12-16;
    design: `docs/superpowers/specs/2026-12-16-conventional-commits-design.md`)
    - The rules live in one place, LXR's `priv/committed.toml`, checked with
      [committed](https://github.com/crate-ci/committed) (pinned in each
      project's `mise.toml`). A project's own `committed.toml` overrides them.
    - `mix lxr.commits` checks the commits on no remote yet (or a given
      range). Merge commits (allowed, so PRs can be merged on GitHub) and
      undescribed commits are skipped.
    - Three checkpoints: `mix precommit`, a `jj push` alias (jj runs no git
      hooks; `bootstrap/install` adds it to the user's jj config) and CI.
    - Existing history is never rewritten: `lxr.install` in a repository
      with commits adds `--since <HEAD>`. LXR itself starts at `v0.1.0`.
    - committed can't forbid capitalized subjects; lowercase is a usage rule.
15. **Coverage thresholds start where a fresh project is.** (decided
    2026-12-16) The gate has to pass on a freshly generated project.
    - Projects without Phoenix get 100% (a fresh `mix igniter.new` project
      is at 100%).
    - Phoenix projects get a floor just under a fresh project's coverage:
      30% for test coverage (a fresh Phoenix 1.8 project is at 31.6% as six
      counts lines, 35.3% as Mix does; mostly `CoreComponents`). The margin
      is small: a Phoenix release that adds untested generated code can
      push a fresh project under the floor, and e2e would catch that. The
      project raises it by hand as generated code gets tested or replaced;
      later installers (e.g.
      daisy_ui_components replacing `CoreComponents`) may raise it too.
    - Doc and spec coverage (doctor) follow the same rule.
    - Rejected: one low floor everywhere (drops the guard for plain
      projects for nothing), and 100% with generated Phoenix modules
      excluded (a module list that varies with Phoenix options).

---

## Phases

### Phase 0: Foundation
- [x] Project layout: `.mise/tasks/` (LXR development only, never
      published) exists. `mise-tasks/`, `usage-rules/`, `priv/templates/` and
      `bootstrap/` are created by the phase that first puts content in them.
- [x] Change the igniter dependency to `optional: true, runtime: false`
      (now igniter `~> 0.9`).
- [x] `Lxr.Precommit` helper with step ordering, plus tests (replaced by
      `Lxr.Check` in Phase 1).
- [x] Decide `precommit` vs `ci`: **`precommit` is the real alias**, and `ci`
      delegates to it.
- [x] LXR's own quality gate (`mix precommit`): compile, format, six (100%),
      credo, doctor (100% docs and specs), docs, dialyzer.
- [x] Credo check that forbids `@moduledoc false`:
      `Lxr.Credo.NoModuledocFalse` (id `LXR001`), enabled in LXR's own
      `.credo.exs`. credo is now an optional dependency of LXR, so the check
      compiles in consumer projects that have credo.
- [x] e2e harness, plain project: `mise run e2e` (`.mise/tasks/e2e`) generates
      a project with `mix igniter.new --install lxr@path:<checkout>` and runs
      its `mix precommit`. This is what catches upstream tools breaking.
- [x] e2e: Phoenix variant (`--variant phx`, no Ecto, needs the `phx_new`
      archive). Both variants run by default.
- [x] e2e asserts on the generated config (`test/e2e/assert_project.exs`):
      the aliases, the lxr dependency options, and the step order (since
      replaced: now the ex_check aliases and `.check.exs`).
- [x] Minimal `lxr.install`: baseline precommit steps (compile, format, test).
      Installed as `only: [:dev, :test], runtime: false`.
- [x] CI for LXR itself: `.github/workflows/ci.yml` (actionlint-clean) runs
      `mise run ci:setup`, `ci:check` (deps.get and the gate) and
      `e2e --variant plain|phx`. Tool versions come from `mise.toml`.
      First run on GitHub passed (2026-12-15): precommit about 3.5 min with a
      cold cache, e2e plain about 1 min, e2e phx about 2 min.
- [x] `docs/vision.md`: the original idea dump.

### Phase 1: Bootstrap
- [x] `mise run lxr <name>` (`mise-tasks/lxr/_default`) replaces
      `new-elixir-dir`, `new-elixir-project` and the inline `[tasks.lxr]`.
      The old tasks' bugs are fixed:
  - mix ran on the global Elixir. Now every mix call runs through
    `mise exec erlang@X elixir@Y`, after `mise install`.
  - `>> mise.toml` duplicated the config on re-runs. Now the outer
    `mise.toml` is only written if missing, and the task refuses to overwrite
    an existing project.
  - Versions now go into the **project's** `mise.toml`, and the outer one only
    sets env (decision 10).
  - `ls-remote | tail -1` could pick release candidates and didn't check the
    OTP suffix. Now `lxr:versions` resolves prefixes on whole components,
    skips RCs unless asked for, and builds Elixir for the Erlang major.
  - `--phx true|<args>` is split into `--phx` and `--phx-args`. mise needs the
    `=` form for values that start with `--`: `--phx-args=--no-ecto`.
  - `--extra` (packages for Igniter), `--vcs jj|git|none` (one first commit;
    igniter.new runs with `--no-git`), `--dir`, `--lxr` (install source, e.g.
    `path:` for development).
  - Missing `igniter_new` and `phx_new` archives are installed for the chosen
    Elixir version.
- [x] `mise run lxr:versions`: shows what a version spec resolves to (bats
      tested with fixture version lists).
- [x] `bootstrap/install [--mode git|clone] [--ref <ref>] [--path <checkout>]`:
      edits `task_config.includes` with `mise config set --append/--remove`.
  - **mise only loads `git::` includes with `experimental = true`**
    (found when verifying against GitHub). Without `--mode`, the script
    uses git mode if experimental is already on, and otherwise asks on the
    terminal: turn on experimental (git mode), or clone to
    `~/.local/share/lxr` and include that (clone mode). With no terminal, it
    stops and explains both options.
  - Keeps `~/.config/mise/tasks` when it creates the key, replaces only
    LXR's own entry, and is safe to re-run.
  - Warns about an inline `[tasks.lxr]` in the config.
  - Bats tests run against a temporary `MISE_GLOBAL_CONFIG_FILE`.
- [x] `mise run lxr:update [--ref <ref>]`: works out the mode from where it
      runs.
  - git mode: re-points the include and clears mise's
    `remote-git-tasks-cache`.
  - clone mode: moves `$LXR_HOME` to the ref.
  - Anything else is treated as a development checkout and left alone. A
    test covers this: a clean jj repo on a detached HEAD looked like a clone
    to an earlier version of the check.
- [x] e2e `bootstrap` variant: runs `mise run lxr` from the checkout (jj
      locally, git on CI) and checks the layout, the version pins and the
      first commit.
- [x] Verified against GitHub (2026-12-15, isolated config, cache and clone):
      `curl | bash` in both modes, tasks load (exec bits survive), and
      `lxr:update` works in both modes. With no mode and no terminal, the
      script stops and writes nothing. The interactive prompt is only tested
      through bats (`LXR_TTY`), not on a real terminal yet.
- [x] Switched the dev machine over (2026-12-15): clone mode, removed the
      inline `[tasks.lxr]` and `~/.config/mise/tasks/new-elixir-*` (backed up
      in `~/.local/share/lxr-migration-backup/`).
- [x] Conventional commits (decision 14): `priv/committed.toml`,
      `mix lxr.commits` in the gate, `lxr.install` pins committed and records
      a `--since` starting point, `mise run lxr` makes a conventional first
      commit and keeps `lxr.install`'s `mise.toml` pins, `lxr:push` behind a
      `jj push` alias, `ci:commits`, the rule in `usage-rules.md`.
- [x] Release task (design:
      `docs/superpowers/specs/2026-12-16-release-task-design.md`):
      `priv/release` and `priv/cliff.toml` (with a `ci` group), shared by LXR
      (`mise run release`) and libraries, which opt in with
      `mix lxr.gen.release`. First releases without a tag, a project's own
      `cliff.toml`, a `release:check` mise task for project checks, Hex
      steps only for packages. Bats tests against a throwaway project.
- [x] Tag defaults: `bootstrap/install` and `lxr:update` use the newest
      release tag; `mise run lxr` installs the ref it was loaded from.
- [ ] Cut `v0.2.0` with `mise run release 0.2.0`.
- [ ] Switch margaret_hamilton and mdex_block_tags to `mix lxr.gen.release`
      (margaret_hamilton's conformance report becomes its `release:check`
      task), and remove their `scripts/release`, `scripts/test/release` and
      `cliff.toml`.
- [ ] Extend `lxr.install` (the precommit baseline already exists, see Phase 0):
  - [x] sets up usage_rules (decision 12; design:
    `docs/superpowers/specs/2026-12-16-usage-rules-setup-design.md`):
    `Lxr.UsageRules` writes the `usage_rules:` config (the usage_rules
    installer writes nothing) with `{:lxr, sub_rules: []}` and
    `package_skills: [:lxr]`, keeping the sections an existing `AGENTS.md`
    has (Phoenix 1.8 writes its rules there); adds
    `{:usage_rules, "~> 1.3", only: [:dev, :test], runtime: false}`; puts
    `@AGENTS.md` into `CLAUDE.md`; queues `mix usage_rules.sync` after
    `deps.get`. Tool tasks add LXR sub-rules with `add_sub_rules/2`.
  - [x] `usage_rules.sync --check` runs in precommit automatically (a curated
    ex_check tool once usage_rules is installed)
  - [ ] extends `.gitignore` (mise local files, superpowers docs,
    `reach_report/`). `/cover/` and `/.six/` come from `lxr.add.six`.
  - ~~adds a CLAUDE.md/AGENTS.md preamble~~: replaced by LXR's own
    `usage-rules.md` (decision 12)
- [x] Gates on ex_check (decisions 6 and 13): `Lxr.Check` replaces
      `Lxr.Precommit`; `lxr.install` adds ex_check, `.check.exs`, and the
      `precommit`, `quick` and `ci` aliases. LXR's own gate runs on it too.
      Found by e2e: Igniter runs `deps.get` after an installer only before
      queued tasks, so `lxr.install` queues it; and ex_check's gettext tool
      fails on fresh Phoenix projects (POT files out of date), so
      `lxr.install` queues `gettext.extract` when gettext is a dependency.

### Phase 2: Quality core (`lxr.quality`)
Tools in `.check.exs` (curated ones in parentheses only need their package
or a tweaked command):
`{:ex_unit, "mix six --minimum-coverage 100", retry: "mix six --minimum-coverage 100"}`,
`{:crap, "mix crap", …}`, `{:credo, "mix credo --strict"}`,
(doctor), `{:ex_doc, "mix docs --warnings-as-errors"}`,
`{:sobelow, "mix sobelow --exit --skip --private"}`, (dialyzer),
`{:ex_dna, …}`, `{:reach, "mix reach.check --arch --smells"}`.
LXR's own `.check.exs` is the reference.

- [ ] **vibe_kit**: compose its installer (credo, dialyzer, ex_dna, reach,
      ex_slop). Copy its `dialyzer: [plt_add_apps: [:ex_unit]]` setting.
- [x] **six** (`mix lxr.add.six`, run by `lxr.quality`): coverage threshold
      (decision 15). Six from Hex; LXR writes the config itself
      (`test_coverage: [tool: Six, …]`, preferred envs, `.six/` in
      `.gitignore`), so projects need no git dependency on the fork.
  - The fork's `six.install` can still go upstream as a PR to
    typicalpixel/six; LXR can switch to it once it is released.
  - The tests run through six as one `:ex_unit` tool. A separate
    `{:six, "mix six --import-cover cover", deps: [:ex_unit]}` was dropped:
    ex_check's automatic retry runs only the failed tool, skips six for its
    unmet dependency and passes. The `retry:` is the same command, since
    `mix test --failed` passes a run that failed on coverage alone.
  - ex_crap needs exported coverage data. When it comes back, revisit: six
    does not enforce `minimum_coverage` under `--export-coverage`, and
    `--import-cover` ignores `test_coverage` (fix in the fork: read it in
    import mode too).
- [ ] **ex_crap** (deferred): `mix crap`. Needs `cover/default.coverdata`.
      It has no config file, only CLI flags (`--max-score`).
  - Blocked: 0.1.1 crashes in consumer projects with `:cover.start/0 is
    undefined`, because `mix crap` never loads the `:tools` application.
    Fix upstream: `Mix.ensure_application!(:tools)` in `Mix.Tasks.Crap.run/1`.
  - On a fresh Phoenix project only `CoreComponents.input/1` fails the
    default `--max-score 30` (score 156). Add ex_crap once the fix is
    released and daisy_ui_components replaces `CoreComponents`.
- [x] **docs** (`mix lxr.add.docs`, run by `lxr.quality`; design:
      `docs/superpowers/specs/2026-12-17-docs-setup-design.md`): one task
      for ex_doc, doctor and the `Lxr.Credo.NoModuledocFalse` check. Apps
      get it too (docs built and used internally).
  - ex_doc: `docs/0` (`main: "readme"`, extras, `filter_modules` dropping
    modules tagged `@moduledoc internal: true`; ex_doc passes the
    metadata through, confirmed 2026-12-17) and the gate tool
    `mix docs --warnings-as-errors`. References from public docs to
    internal modules warn and fail the gate, on purpose.
  - doctor (`~> 0.23`): `.doctor.exs` with 100% everywhere (specs too) in
    plain projects; low floors on Phoenix (decision 15; a fresh project is
    at 50% doc, 64% moduledoc, 10% spec coverage). No edits to generated
    Phoenix modules; LXR may get its own generators later.
  - doctor counts `@moduledoc false` as documented, so the credo check is
    enabled where credo is a dependency; otherwise a notice points to the
    credo/vibe_kit task. The `@moduledoc false` in Phoenix's
    `application.ex` is replaced with a real moduledoc.
- [x] **sobelow** (`mix lxr.add.sobelow`, run by `lxr.quality`; design:
      `docs/superpowers/specs/2026-12-17-sobelow-setup-design.md`; repo
      moved to `sobelow/sobelow`): every project kind, libraries included.
  - Gate tool `mix sobelow --exit --skip --private`: every confidence level
    fails; accepted findings get a `# sobelow_skip` comment with a reason
    (no `ignore:` list); `--private` keeps the gate off the network.
  - Projects without Phoenix get a `.sobelow-conf` with `router: :none`.
  - A fresh Phoenix 1.8 project fails only on `Config.CSP` (no
    Content-Security-Policy), so each router's `:browser` pipeline gets a
    `# sobelow_skip ["Config.CSP"]` comment until a real CSP replaces it
    (Phase 4).
  - LXR runs it too, with three skipped low-confidence findings.
- [ ] Every task updates config safely when re-run and has `Igniter.Test`
      tests.

#### Note: boundary (via ex_crap) vs reach
- **They overlap.** Both enforce which modules may depend on which, and both
  catch the "domain depends on web" kind of violation.
  - **boundary** (sasa1977, about 1k stars): a compiler. Rules are declared in
    code (`use Boundary, deps: [...], exports: [...]`) and violations show up
    as compiler warnings.
  - **reach**: rules are centralised in `.reach.exs` (layers, forbidden deps,
    public modules). It also detects smells. vibe_kit already brings it in.
- **Why ex_crap pulls boundary in.** ex_crap declares
  `{:boundary, "~> 0.10", runtime: false}` as a required dependency, but only
  uses it on itself: `use Boundary` in its own modules, plus its own
  `boundary.spec.check` / `boundary.spec.accept` tasks for checking its own
  structure.
- **Is that a problem?** Mostly no. Boundary only enforces anything if a
  project adds `compilers: [:boundary]` and `use Boundary` itself. The real
  costs are small:
  1. extra entries in the lock file
  2. stray `mix boundary.*` tasks that may tempt agents
  3. a version conflict, if a project ever adds boundary directly
- **Decision:** reach is the one architecture tool. Never enable the boundary
  compiler in LXR projects, and add a usage rule saying so.
- **Possible upstream PR:** make boundary `only: [:dev, :test]` in ex_crap,
  since only ex_crap's own repo needs it.

### Phase 3: Agent layer
- [ ] `usage-rules.md` with LXR's standards (the file exists; commit
      messages are done and reach projects with the usage_rules setup):
  - classic TDD
  - small iterations
  - domain/core work first, verified with tests and in iex, then UI
  - every module has a moduledoc and every public function has a doc
  - ADRs for decisions that are hard to reverse
  - up-to-date dependencies
  - jj as the VCS
- [ ] Sub-rules: `lxr:phoenix`, `lxr:ash`, `lxr:jj`, `lxr:daisyui`. Each is
      added to a project's config by the task that installs the matching tool.
- [ ] Vendored skills in `usage-rules/skills/` (curated core only, see
      decision 12):
  - [ ] jujutsu (danverbraganza/jujutsu-skill, MIT).
  - [ ] Zornek's tdd, adr and elixir-deps-update (zorn/dotfiles, MIT, partly
        derived from mattpocock/skills). They need adapting:
    - remove the hard-coded `~/.claude/skills/...` script path in
      elixir-deps-update
    - adapt the git branch, `gh` PR and worktrunk assumptions to jj
  - [ ] Review the rest of his skills (diff-review, grill, handoff, retro,
        to-spec, …) for a separate skill package or personal installs, not
        LXR itself.
- [ ] `lxr.gen.adr`: `docs/adr/` with a template, plus the ex_doc extras glob.
- [ ] Optional: a `lxr:skills` mise task for personal global skills, wrapping
      `npx skills add --copy` with `DISABLE_TELEMETRY=1`.

### Phase 4: Phoenix baseline
Covers everything in the "New Project Baseline" note, after which the note can
be deleted.
- [ ] tidewave, live_debugger, phoenix_test and phoenix_test_playwright, plus
      the e2e test setup (see frmn-play).
- [ ] daisy_ui_components: `@source` in app.css and `use DaisyUIComponents` in
      html_helpers. Better: a PR adding an installer upstream.
- [ ] `lxr.gen.reach`: a layered `.reach.exs` (runtime → web → domain) built
      from the app name, based on frmn_play.
- [ ] The usage_rules skill build for `phoenix-framework`.
- [ ] A real Content-Security-Policy for the `:browser` pipeline (an Igniter
      task, name open), with a nonce or hash for the root layout's inline
      theme script. It removes `lxr.add.sobelow`'s `Config.CSP` skip comment.

### Phase 5: Experimental tools (opt-in)
- [ ] **argus** (hex package **`argus_beam`**): needs Elixir 1.19 / OTP 28.
      Downloads engines on first run. Precommit step: `--fail-above 0`.
- [ ] **burnish**: a formatter plugin. Conflicts with Styler; skip it if Styler
      is present. Needs one `mix format --force`. Very new (0.1.0).

### Phase 6: CI/CD
- [ ] CI steps as mise tasks (`ci:setup`, `ci:check`, `ci:test`, …), so they run
      the same locally and in CI.
- [ ] `lxr.gen.ci github|gitlab`: thin GitHub Actions or GitLab CI wrappers
      that install mise (e.g. `jdx/mise-action`) and call those tasks.
- [ ] Caching for deps, `_build` and the dialyzer PLTs.
- [ ] A dependency-update workflow (Dependabot as a signal, the
      elixir-deps-update skill for batching updates).
- [ ] Commit checks for generated projects' CI (`ci:commits` like LXR's),
      PR titles checked before a squash merge, and `ignore_author_re` for
      bots in `priv/committed.toml`.

### Phase 7: Devcontainer (separate project)
**To be discussed when we reach this phase.**

- The devcontainer gets its own repository and project. LXR only installs and
  configures it (`lxr.add.devcontainer` or a mise task). This keeps LXR's job
  narrow.
- Starting point: Peter Ullrich's devcontainer (pushin.eu/pjullrich/devcontainer):
  - Squid plus iptables domain allow-list, checked at startup
  - protected paths masked with bind mounts
  - per-project `.claude`
  - agents run as a non-root user
- Changes for my setup:
  - mise tasks (`dc:up`, `dc:shell`, `dc:claude`, …) instead of Make
  - install tools with mise from `mise.toml`, so versions have one source,
    instead of a pinned `hexpm/elixir` image
  - mount the **outer directory**, since jj workspaces live there; this
    replaces Ullrich's git-worktree targets
  - install jj in the container
  - add hex.pm, GitHub, the Anthropic API and the argus engine host to the
    allow-list
- herdr: start with one pane per jj workspace, each running `mise run dc:claude`.
  The `herdr-containers` mod is young and unreviewed; look at it later.

### Phase 8: Deployment with Xamal
- [ ] `lxr.add.xamal`: add `{:xamal, "~> 0.7", only: [:dev, :test], runtime: false}`
      and run `mix xamal.init` (config stubs, hooks, release config, aliases).
  - Xamal (dmkenney, MIT) is like Kamal, but deploys Elixir releases with Caddy
    to systemd hosts over SSH. No Docker.
- [ ] Secrets handling (`.xamal/secrets`) and `.gitignore` entries.
- [ ] Wire deploys into the Phase 6 CI/CD tasks (deploy on tag or main).

### Phase 9: Ash wizard
- [ ] `mise run lxr:ash <name>`: an interactive wizard driven by Ash HQ's
      `data/installer.toml`, fetched at runtime so it stays in sync. It builds
      `mix igniter.new … --install … --auth-strategy … --setup --yes` and adds
      LXR.
- Implementation: either `elixir wizard.exs` with Owl, or `gum`.

### Later: integrations
Instrumentation (OpenTelemetry, PromEx), analytics, error tracking, and other
`lxr.add.*` tasks as needs come up.

---

## Upstream contributions that shrink LXR
- six: get the `six.install` installer merged.
- daisy_ui_components: an Igniter installer.
- ex_crap: load `:tools` in `mix crap`; make boundary dev/test-only.
- usage_rules: have the installer write the `usage_rules:` config.
