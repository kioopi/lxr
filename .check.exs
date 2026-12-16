# Tools for the quality gates `mix precommit` and `mix quick` (ex_check).
# ex_check adds its curated tools on top (formatter, dialyzer, doctor,
# hex_audit, unused_deps, …); they run in parallel. See `mix help check`.
[
  tools: [
    # No --force: Elixir reports warnings of unchanged files too.
    {:compiler, "mix compile --warnings-as-errors"},
    {:credo, "mix credo --strict"},
    {:ex_doc, "mix docs --warnings-as-errors"},
    # Tests write coverage data; six enforces 100% from it. In import mode six
    # ignores `test_coverage` in mix.exs, hence the explicit minimum.
    {:ex_unit, "mix test --cover --export-coverage default", retry: "mix test --failed"},
    {:six, "mix six --import-cover cover --minimum-coverage 100", deps: [:ex_unit]},
    # Fast gate only (`mix quick`; `mix precommit` excludes it): tests affected
    # by changes since their last run.
    {:ex_unit_stale, "mix test --stale"},
    # Commit messages are conventional commits (rules: priv/committed.toml).
    # Everything up to v0.1.0 predates the rule.
    {:commits, "mix lxr.commits --since v0.1.0"}
  ]
]
