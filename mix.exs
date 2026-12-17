defmodule Lxr.MixProject do
  use Mix.Project

  @version "0.1.0"

  def project do
    [
      app: :lxr,
      version: @version,
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      aliases: aliases(),
      test_coverage: [tool: Six, threshold: 100, minimum_coverage: 100],
      # test/e2e holds scripts run inside generated projects, not tests.
      test_ignore_filters: [~r{^test/e2e/}],
      dialyzer: [plt_add_apps: [:ex_unit, :mix, :credo, :igniter, :rewrite, :sourceror, :glob_ex]],
      name: "LXR",
      docs: docs()
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  def cli do
    [
      # No entries for precommit/quick: ex_check runs ex_unit in :test and the
      # other tools in the current env, whatever the alias's env is.
      preferred_envs: [
        six: :test,
        "six.detail": :test,
        "six.html": :test
      ]
    ]
  end

  defp deps do
    [
      # Optional: projects using LXR get igniter through `mix igniter.install`.
      {:igniter, "~> 0.9", optional: true, runtime: false},
      # Optional so that Lxr.Credo.* checks compile in projects that use credo.
      {:credo, "~> 1.7", optional: true, runtime: false},
      # Quality tooling. Also in :test, because `mix precommit` runs there.
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:doctor, "~> 0.23", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.20", only: [:dev, :test], runtime: false},
      {:six, "~> 0.4", only: [:dev, :test], runtime: false},
      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false}
    ]
  end

  # Both gates run on ex_check; tools are configured in .check.exs.
  defp aliases do
    [
      # The full gate: before a change counts as done.
      precommit: ["check --except ex_unit_stale"],
      # The fast gate: often during development.
      quick: ["check --fix --only compiler --only formatter --only credo --only ex_unit_stale"],
      ci: ["precommit"]
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: ["README.md", "docs/roadmap.md", "docs/vision.md"],
      # Modules tagged `@moduledoc internal: true` keep their docs for IEx
      # but are left out of the generated docs.
      filter_modules: fn _module, meta -> not Map.get(meta, :internal, false) end
    ]
  end
end
