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
      preferred_envs: [
        precommit: :test,
        ci: :test,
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
      {:six, "~> 0.4", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      precommit: [
        "compile --warnings-as-errors",
        "format --check-formatted",
        "six",
        "credo --strict",
        "doctor",
        "docs --warnings-as-errors",
        "dialyzer"
      ],
      ci: ["precommit"]
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: ["README.md", "docs/roadmap.md", "docs/vision.md"]
    ]
  end
end
