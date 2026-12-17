# LXR rules

Rules for projects set up with LXR.

## Documentation

Every module has a `@moduledoc`, and every public function has a `@doc`
and a `@spec`. `mix precommit` checks this (doctor), and builds the docs
with warnings as errors.

- Never use `@moduledoc false`. A credo check forbids it, since doctor
  counts it as documented.
- Internal modules (not public API) keep a real moduledoc and are tagged
  `@moduledoc internal: true`. The `filter_modules` in `docs/0` leaves them
  out of the generated docs; `h/1` in IEx still shows them.
- Public docs don't reference internal modules in backticks. ex_doc warns
  about references to filtered modules, which fails the gate. Describe the
  internal module in words, or make it public.

```elixir
defmodule MyApp.Parser.Tokens do
  @moduledoc "Splits input into tokens for `MyApp.Parser`."
  @moduledoc internal: true
end
```

## Commit messages

Commit messages are [conventional commits](https://www.conventionalcommits.org/).
Changelogs and releases are generated from them, so the format matters.

```
type(scope)!: subject

Optional body: why the change was made, wrapped at 72 columns.

BREAKING CHANGE: what breaks and how to migrate (only for breaking changes)
```

Types:

- `feat`: a new feature or capability
- `fix`: a bug fix
- `perf`: a performance improvement
- `refactor`: a code change that changes no behaviour
- `docs`: documentation only
- `test`: tests only
- `build`: the build, dependencies, tool versions
- `ci`: CI configuration and tasks
- `ops`: deployment and infrastructure
- `style`: formatting, no code change
- `chore`: anything else that doesn't belong in a changelog
- `revert`: reverts an earlier commit

The rules:

- The scope is optional and free-form: the area changed, e.g.
  `feat(parser): …`.
- Mark a breaking change with `!` after the type or scope, and explain it
  in a `BREAKING CHANGE:` footer.
- Write the subject in lowercase, in the imperative ("add", not "added" or
  "adds"), with no trailing period.
- The subject line is at most 72 columns, including the `type(scope): `
  prefix. So are body lines.
- No "WIP" or "fixup!" commits. Squash them before pushing.

Examples:

```
feat(auth): add password reset
fix: handle an empty input list
docs: explain the release process
refactor!: rename Foo.bar/1 to Foo.baz/1
```

Not allowed:

```
Added password reset          # no type, past tense
feat: added password reset    # not imperative
feat: add password reset.     # trailing period
wip: password reset           # unknown type, work in progress
```

How it is checked:

- `mix precommit` runs `mix lxr.commits`, which checks the commits that
  are on no remote yet. Commits without a description are skipped.
- `jj push` (an alias LXR's installer adds) runs the same check, then
  `jj git push`, and pushes nothing if a commit breaks the rules.
- CI checks the pushed commits.

To fix a commit, reword it: `jj describe -r <change> -m "fix: …"`.

Agents: don't describe, commit or push unless asked. If the check fails on
a commit, report it rather than rewording it yourself.
