# sobelow setup (`lxr.add.sobelow`): design

Status: approved 2026-12-17. Roadmap: Phase 2, "sobelow"; decision 15.

## Intent

Every LXR project gets sobelow's security checks in `mix precommit`. It is
static and fast. Deliberate exceptions are `# sobelow_skip` comments next to
the code, so each one is visible and has a reason.

## What sobelow does per project kind (sobelow 0.16.0, checked 2026-12-17)

- **Phoenix app:** router checks (CSRF, headers, CSP), XSS, redirects,
  secrets, plus the generic checks. A fresh Phoenix 1.8 project (`--no-ecto`)
  fails on one finding: `Config.CSP` (missing Content-Security-Policy, high
  confidence) in the `:browser` pipeline.
- **Plain app or library:** only the generic checks (code execution,
  `String.to_atom`, `System.cmd`, traversal, SQL). It passes, but warns
  "cannot find the router" unless the router is set to `:none`. LXR itself
  has three low-confidence findings (`Code.eval_quoted` in `Lxr.Check`,
  `System.cmd` in `Lxr.Commits`, `String.to_atom` in `Lxr.UsageRules`).
- Without `--private`, sobelow checks hex.pm for a newer version on each run.

## Goals

- `mix lxr.add.sobelow`, composed by `lxr.quality`, for every project kind
  (libraries included).
- Dependency `{:sobelow, "~> 0.20", only: [:dev, :test], runtime: false}`.
- Gate tool `{:sobelow, "mix sobelow --exit --skip --private"}` via
  `Lxr.Check.add_tool/2`. It replaces ex_check's curated command
  (`mix sobelow --exit`): `--skip` enables skip comments, `--private` keeps
  the gate off the network.
- Projects without `:phoenix`: `.sobelow-conf` with `[router: :none]`.
- Phoenix projects: the router's `pipeline :browser` gets
  ```elixir
  # No Content-Security-Policy yet; see `mix help lxr.add.sobelow`.
  # sobelow_skip ["Config.CSP"]
  ```
  so a fresh project passes (decision 15).
- LXR itself runs sobelow in its own gate, with a `# sobelow_skip` and a
  reason for each of its three findings.
- e2e: the plain and Phoenix variants pass `mix precommit` with sobelow on.

## Non-goals

- A real CSP. Later, as its own Igniter task (roadmap: Phase 4). It needs a
  nonce or hash for the inline theme script in Phoenix 1.8's root layout.
- Umbrella projects (ex_check's curated tool scans them recursively; ours
  doesn't).
- An `--exit` threshold. Every confidence level fails the gate; exceptions
  are skip comments.

## Anti-goals

- Hiding findings project-wide: no `ignore:` in `.sobelow-conf`.
- Overwriting what a project has: an existing `.sobelow-conf`, `:sobelow`
  tool in `.check.exs` or sobelow dependency is kept, and the router comment
  is only added once.

## Approaches (for the fresh-Phoenix CSP finding)

1. Add a real CSP to the `:browser` pipeline. Fixes it, but edits generated
   code and must allow the layout's inline script. Deferred to a later task.
2. **A `# sobelow_skip ["Config.CSP"]` comment on the pipeline (chosen).**
   Visible, local, easy to remove; every other finding still fails.
3. `ignore: ["Config.CSP"]` in `.sobelow-conf`. Rejected: hidden and
   project-wide.

## Left to the builder

- Finding the router (Igniter's Phoenix helpers) and its `:browser`
  pipeline; when there is none, or the comment can't be placed, a notice
  shows the two lines to add.
- Not adding the comment when the pipeline already has a `sobelow_skip`
  comment or sets a `content-security-policy`.
- Changed after the final review (2026-12-17): the comment follows
  sobelow's own rule instead of the pipeline's name. Every pipeline with
  `plug :put_secure_browser_headers` and no literal, non-empty CSP (directly
  or through a module attribute) gets it; only a skip for `Config.CSP` or
  `Config` counts as existing; the notice is only for projects without a
  router.
- The roadmap update: Phase 2 sobelow done, the CSP task in Phase 4.
