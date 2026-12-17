# sobelow setup (`lxr.add.sobelow`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `mix lxr.add.sobelow` adds sobelow to every LXR project's gate, and a fresh plain or Phoenix project still passes `mix precommit`.

**Architecture:** A new Igniter task in the shape of `lib/mix/tasks/lxr.add.docs.ex` (Docs module, `Code.ensure_loaded?(Igniter)` guard, fallback task). It adds the dependency, the gate tool via `Lxr.Check.add_tool/2`, a `.sobelow-conf` for projects without Phoenix, and a `# sobelow_skip ["Config.CSP"]` comment on Phoenix routers' `:browser` pipeline. `lxr.quality` composes it. LXR adopts it for its own gate.

**Tech Stack:** Elixir, Igniter (`~> 0.9`), Sourceror, ex_check, sobelow `~> 0.16`.

**Spec:** `docs/superpowers/specs/2026-12-17-sobelow-setup-design.md`

## Global Constraints

- Dependency, verbatim: `{:sobelow, "~> 0.20", only: [:dev, :test], runtime: false}`, added with `on_exists: :skip`.
- Gate tool, verbatim: `{:sobelow, "mix sobelow --exit --skip --private"}`, added only through `Lxr.Check.add_tool/2`.
- `.sobelow-conf` content for projects without `:phoenix` (`Deps.has_dep?(igniter, :phoenix)` false): `[router: :none]`, created only if the file doesn't exist (same `create_unless_exists/3` pattern as `lxr.add.docs`).
- Router comment, verbatim, two lines directly above `pipeline :browser do`, indented like the pipeline:
  `# No Content-Security-Policy yet; see `mix help lxr.add.sobelow`.`
  `# sobelow_skip ["Config.CSP"]`
- Never write `ignore:` into `.sobelow-conf`. Never overwrite an existing `.sobelow-conf`, `:sobelow` tool or sobelow dependency.
- Every task has `Igniter.Test` tests, including "running it a second time changes nothing".
- Docs: every module has a `@moduledoc`, every public function `@doc` and `@spec`; no `@moduledoc false`.
- Don't commit, describe or push: the user does that (AGENTS.md). Each task ends with `mix quick` passing instead.

## Review Focus

1. A router whose `:browser` pipeline already carries a `sobelow_skip` comment (any list) must not get a second one; re-running must not stack comments.
2. A pipeline that already sets a `content-security-policy` header (any case, e.g. in `put_secure_browser_headers(%{"content-security-policy" => ...})`) gets no comment.
3. A Phoenix project with no router file, or a router without a `:browser` pipeline (API-only), gets a notice with the two lines, not a crash.
4. A project with two routers (e.g. an admin router): every router with a `:browser` pipeline gets the comment; no interactive `select_router` prompt.
5. A non-Phoenix project with an existing `.sobelow-conf` (e.g. `[ignore: ["Config.HTTPS"]]`) keeps it unchanged.

Tests for each are listed in Tasks 1 and 2.

---

### Task 1: `lxr.add.sobelow` for all projects (dependency, tool, `.sobelow-conf`)

**Files:**
- Create: `lib/mix/tasks/lxr.add.sobelow.ex`
- Test: `test/mix/tasks/lxr.add.sobelow_test.exs`

**Interfaces:**
- Produces: `mix lxr.add.sobelow` (no options), module `Mix.Tasks.Lxr.Add.Sobelow` with `info/2` (`group: :lxr`, `only: [:dev, :test]`, `dep_opts: [runtime: false]`) and `igniter/1`; docs module `Mix.Tasks.Lxr.Add.Sobelow.Docs` with `short_doc/0`, `example/0`, `long_doc/0` (all `@spec ... :: String.t()`).
- `short_doc/0`: `"Adds sobelow's security checks to the gates"`.

- [ ] **Step 1: Write the failing tests**

Test helpers like `lxr.add.docs_test.exs` (`add_sobelow/1` via `Igniter.compose_task(igniter, "lxr.add.sobelow", [])`, `content/2`, `tools/1`). Tests:

- `"it adds sobelow as a dev/test-only dependency"`: `Deps.get_dep(igniter, :sobelow) == {:ok, ~s({:sobelow, "~> 0.20", only: [:dev, :test], runtime: false})}`.
- `"it runs sobelow with skip comments and without the update check"`: `{:sobelow, "mix sobelow --exit --skip --private"} in tools(igniter)`.
- `"it keeps an existing sobelow tool"`: with `.check.exs` = `[tools: [{:sobelow, "mix sobelow"}]]`, `{:sobelow, "mix sobelow"} in tools` and the LXR command is not.
- `"it tells sobelow there is no router without Phoenix"`: `assert_creates(igniter, ".sobelow-conf", "[router: :none]\n")` (adjust to the exact content you write, which may carry a one-line comment; then assert `Code.eval_string(content) |> elem(0) == [router: :none]`).
- `"it keeps an existing .sobelow-conf"` (Review Focus 5): file `[ignore: ["Config.HTTPS"]]` stays byte-identical.
- `"it writes no .sobelow-conf with Phoenix"`: `phoenix_project()` (as in `lxr.add.six_test.exs`: `Deps.add_dep({:phoenix, "~> 1.8"}) |> apply_igniter!()`) → `refute Igniter.exists?(igniter, ".sobelow-conf")`.
- `"it changes nothing when run a second time"` for `test_project()`.
- `"it is installed as a dev/test-only, non-runtime dependency"`: `info([], nil)` has `only: [:dev, :test]`, `dep_opts: [runtime: false]`.

- [ ] **Step 2: Run them to verify they fail**

Run: `mix test test/mix/tasks/lxr.add.sobelow_test.exs`
Expected: FAIL, `The task 'lxr.add.sobelow' could not be found`.

- [ ] **Step 3: Implement the task**

`igniter/1` pipes: add dep → `Lxr.Check.add_tool/2` → `.sobelow-conf` unless Phoenix. The `long_doc/0` covers: what sobelow checks per project kind, the command's three flags and why (`--exit`: every confidence level fails; `--skip`: `# sobelow_skip` comments with a reason are the way to accept a finding; `--private`: no network), the `.sobelow-conf`, the Phoenix CSP comment and that a real CSP is a later task, and re-running.

- [ ] **Step 4: Run the tests**

Run: `mix test test/mix/tasks/lxr.add.sobelow_test.exs`
Expected: PASS.

- [ ] **Step 5: `mix quick`**

Expected: passes.

---

### Task 2: The CSP skip comment on Phoenix routers

**Files:**
- Modify: `lib/mix/tasks/lxr.add.sobelow.ex`
- Test: `test/mix/tasks/lxr.add.sobelow_test.exs`

**Interfaces:**
- Consumes: Task 1's `igniter/1`; adds a step that runs only when `Deps.has_dep?(igniter, :phoenix)`.

- [ ] **Step 1: Write the failing tests**

`phoenix_router_project(router_source)` = `phoenix_project()` plus `lib/test_web/router.ex`. The default router source:

```elixir
defmodule TestWeb.Router do
  use TestWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :put_secure_browser_headers
  end
end
```

Tests:
- `"it skips the CSP check on the browser pipeline"`: the router's content contains, in order, `"  # No Content-Security-Policy yet; see `mix help lxr.add.sobelow`.\n  # sobelow_skip [\"Config.CSP\"]\n  pipeline :browser do"`.
- `"it adds the comment only once"` (Review Focus 1): apply, re-run, `assert_unchanged`; also a router that already has `# sobelow_skip ["Config.CSP", "Config.Headers"]` above the pipeline is unchanged.
- `"it leaves a pipeline that sets a CSP alone"` (Review Focus 2): `plug :put_secure_browser_headers, %{"Content-Security-Policy" => "default-src 'self'"}` → router unchanged.
- `"it explains the comment when there is no browser pipeline"` (Review Focus 3): API-only router (`pipeline :api`) and a Phoenix project with no router → no router change, and a notice containing `sobelow_skip ["Config.CSP"]` (check `igniter.notices`).
- `"it comments every router with a browser pipeline"` (Review Focus 4): a second router `lib/test_web/admin_router.ex` (`TestWeb.AdminRouter`) → both get the comment, and the task needs no input (the test would hang or raise on a prompt).

- [ ] **Step 2: Run them to verify they fail**

Run: `mix test test/mix/tasks/lxr.add.sobelow_test.exs`
Expected: the new tests FAIL (router unchanged, no notice).

- [ ] **Step 3: Implement**

- Routers: `Igniter.Libs.Phoenix.list_routers/1` (not `select_router/2`, which prompts). For each, `Igniter.Project.Module.find_module!/2` and `Igniter.Code.Function.move_to_function_call(zipper, :pipeline, 2, &Function.argument_equals?(&1, 0, :browser))`.
- Skip when the pipeline's call has a leading comment containing `sobelow_skip` (Sourceror keeps comments in the node's `:leading_comments` metadata) or when any string in the pipeline matches `~r/content-security-policy/i`.
- Insert the two lines as text: take the pipeline call's `:line` from its metadata and its column for the indentation, and insert the lines before that line in the file's content (`Igniter.update_file/3` with `Rewrite.Source.update(source, :content, ...)`). Text insertion is deliberate: building comments into Sourceror's AST needs line bookkeeping that the formatter can scramble.
- When no router has a `:browser` pipeline, `Igniter.add_notice/2`: explain that sobelow reports a missing Content-Security-Policy, and give the two lines to put above the pipeline that serves HTML.

- [ ] **Step 4: Run the tests**

Run: `mix test test/mix/tasks/lxr.add.sobelow_test.exs`
Expected: PASS.

- [ ] **Step 5: `mix quick`**

Expected: passes.

---

### Task 3: `lxr.quality` composes it; e2e checks generated projects

**Files:**
- Modify: `lib/mix/tasks/lxr.quality.ex` (`composes:`, `igniter/1`, the task list in `long_doc/0`)
- Modify: `test/mix/tasks/lxr.quality_test.exs`
- Modify: `test/e2e/assert_project.exs`

- [ ] **Step 1: Write the failing tests**

- `lxr.quality_test.exs`: `"it sets up the sobelow gate"`: `{:ok, "{:sobelow" <> _} = Deps.get_dep(igniter, :sobelow)`. The existing re-run test covers idempotence.
- `assert_project.exs`: `expect_dep(config[:deps], :sobelow)` and an `expect_sobelow(variant)`: `{:sobelow, "mix sobelow --exit --skip --private"} in check_tools()`; for `plain`, `.sobelow-conf` evaluates to `[router: :none]`; for `phx`, `lib/<app>_web/router.ex` contains `# sobelow_skip ["Config.CSP"]`.

- [ ] **Step 2: Run the unit test to verify it fails**

Run: `mix test test/mix/tasks/lxr.quality_test.exs`
Expected: the new test FAILS (`:error`).

- [ ] **Step 3: Compose `lxr.add.sobelow` in `lxr.quality`** (after `lxr.add.docs`).

- [ ] **Step 4: Run the unit tests and e2e**

Run: `mix test` then `mise run e2e`
Expected: both PASS; both variants print "All N project expectations met" and their `mix precommit` passes with sobelow in the gate. If the phx variant fails on another sobelow finding, stop and report it: the spec assumes `Config.CSP` is the only one.

- [ ] **Step 5: `mix quick`**

---

### Task 4: LXR's own gate runs sobelow; roadmap

**Files:**
- Modify: `mix.exs` (deps), `.check.exs`
- Create: `.sobelow-conf`
- Modify: `lib/lxr/check.ex:~139`, `lib/lxr/commits.ex:~191`, `lib/lxr/usage_rules.ex:~253`
- Modify: `docs/roadmap.md`, `AGENTS.md` (the gate's tool list under "Run `mix precommit`")

- [ ] **Step 1: See it fail**

Add the dependency, the `.check.exs` tool and `.sobelow-conf` (the same values the task writes; running `mix lxr.add.sobelow` on LXR itself is fine if it produces exactly that). Run: `mix check --only sobelow`
Expected: FAIL with three findings: `RCE.CodeModule` (`Lxr.Check.literal_tool/1`), `CI.System` (`Lxr.Commits.check/…`), `DOS.StringToAtom` (`Lxr.UsageRules.resolvable?/…`).

- [ ] **Step 2: Skip each with a reason**

Above each function: a one-line comment saying why it is safe, then `# sobelow_skip ["<Check>"]` (the exact check names above). Read each function first; if one is genuinely unsafe, fix it instead and say so.

- [ ] **Step 3: Run the gate**

Run: `mix precommit`
Expected: PASS, sobelow included.

- [ ] **Step 4: Roadmap and AGENTS.md**

- `docs/roadmap.md` Phase 2: mark sobelow done with a short description in the style of the six/docs entries (task, command, `.sobelow-conf`, CSP comment, design doc path). Phase 2's tool list: `(sobelow)` becomes `{:sobelow, "mix sobelow --exit --skip --private"}`.
- Phase 4: new item "`lxr.gen.csp` (name open): a real Content-Security-Policy for the `:browser` pipeline, with a nonce for the root layout's inline script; removes `lxr.add.sobelow`'s `Config.CSP` skip."
- `AGENTS.md`: add sobelow to the list of what `mix precommit` checks.
