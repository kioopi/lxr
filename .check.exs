# Tools for the quality gates `mix precommit` and `mix quick` (ex_check).
# ex_check adds its curated tools on top (formatter, dialyzer, doctor,
# hex_audit, unused_deps, …); they run in parallel. See `mix help check`.
[
  tools: [
    # No --force: Elixir reports warnings of unchanged files too.
    {:compiler, "mix compile --warnings-as-errors"},
    {:credo, "mix credo --strict"},
    {:ex_doc, "mix docs --warnings-as-errors"},
    # The tests run through six, which enforces 100% coverage. One tool: a
    # separate six tool depending on ex_unit would be skipped (and pass) in
    # ex_check's retry mode, and `mix test --failed` as the retry would pass
    # a run that failed on coverage alone.
    {:ex_unit, "mix six --minimum-coverage 100", retry: "mix six --minimum-coverage 100"},
    # Fast gate only (`mix quick`; `mix precommit` excludes it): tests affected
    # by changes since their last run.
    {:ex_unit_stale, "mix test --stale"},
    # Commit messages are conventional commits (rules: priv/committed.toml).
    # Everything up to v0.1.0 predates the rule.
    {:commits, "mix lxr.commits --since v0.1.0"},
    # Security checks; accepted findings carry a `# sobelow_skip` comment
    # with a reason. --private skips the online version check.
    {:sobelow, "mix sobelow --exit --skip --private"}
  ]
]
