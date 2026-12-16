defmodule Lxr.UsageRulesTest do
  use ExUnit.Case, async: true

  import Igniter.Test

  # A project whose project/0 holds `extra` (keyword entries, as source) and
  # whose module also contains `defs` (extra function definitions).
  defp project(extra \\ "", defs \\ "", files \\ %{}, deps \\ []) do
    test_project(
      files:
        Map.put(files, "mix.exs", """
        defmodule Test.MixProject do
          use Mix.Project

          def project do
            [app: :test, version: "0.1.0", elixir: "~> 1.17", deps: deps()#{extra}]
          end

          defp deps do
            #{inspect(deps)}
          end

          #{defs}
        end
        """)
    )
  end

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  # The evaluated `usage_rules:` value of project/0, following a call to a
  # private zero-arity function.
  defp config(igniter) do
    {:defmodule, _, [_name, [do: {:__block__, _, body}]]} =
      igniter |> content("mix.exs") |> Code.string_to_quoted!()

    defs =
      for {kind, _, [{name, _, args}, [do: value]]} <- body,
          kind in [:def, :defp],
          args in [nil, []],
          into: %{},
          do: {name, value}

    value =
      case Keyword.get(defs.project, :usage_rules) do
        {name, _, args} when is_atom(name) and args in [nil, []] -> Map.fetch!(defs, name)
        value -> value
      end

    value && value |> Code.eval_quoted() |> elem(0)
  end

  describe "setup/1" do
    test "it adds usage_rules as a dev/test-only, non-runtime dependency" do
      igniter = Lxr.UsageRules.setup(project())

      assert content(igniter, "mix.exs") =~
               ~s({:usage_rules, "~> 1.3", only: [:dev, :test], runtime: false})
    end

    test "a project without a config gets AGENTS.md, LXR's main rules and LXR's skills" do
      igniter = Lxr.UsageRules.setup(project())

      assert config(igniter) == [
               file: "AGENTS.md",
               usage_rules: [{:lxr, sub_rules: []}],
               skills: [package_skills: [:lxr]]
             ]
    end

    test "an existing config gains the LXR entry and keeps everything else" do
      igniter =
        project(
          ~s(, usage_rules: [file: "CLAUDE.md", usage_rules: [:ash], skills: [location: ".agents/skills"]])
        )
        |> Lxr.UsageRules.setup()

      assert config(igniter) == [
               file: "CLAUDE.md",
               usage_rules: [:ash, {:lxr, sub_rules: []}],
               skills: [location: ".agents/skills", package_skills: [:lxr]]
             ]
    end

    test "an existing config without rules or skills gets LXR's" do
      igniter = Lxr.UsageRules.setup(project(~s(, usage_rules: [file: "AGENTS.md"])))

      assert config(igniter) == [
               file: "AGENTS.md",
               usage_rules: [{:lxr, sub_rules: []}],
               skills: [package_skills: [:lxr]]
             ]
    end

    test "a package_skills list with patterns gains :lxr" do
      igniter =
        project(~s(, usage_rules: [file: "AGENTS.md", skills: [package_skills: [~r/^ash/]]]))
        |> Lxr.UsageRules.setup()

      assert content(igniter, "mix.exs") =~ "package_skills: [~r/^ash/, :lxr]"
    end

    test "an existing package_skills list gains :lxr" do
      igniter =
        project(
          ~s(, usage_rules: [file: "AGENTS.md", usage_rules: [:lxr], skills: [package_skills: [:ash]]])
        )
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:skills] == [package_skills: [:ash, :lxr]]
    end

    for rules <- [
          ~s([:lxr]),
          ~s(["lxr:phoenix"]),
          ~s(["lxr"]),
          ~s([{:lxr, sub_rules: ["x"]}]),
          ":all"
        ] do
      test "a config that already lists LXR as #{rules} keeps its rules" do
        igniter =
          project(~s(, usage_rules: [file: "AGENTS.md", usage_rules: #{unquote(rules)}]))
          |> Lxr.UsageRules.setup()

        assert config(igniter)[:usage_rules] == Code.eval_string(unquote(rules)) |> elem(0)
      end
    end

    test "a config written through a private function is extended there" do
      igniter =
        project(
          ", usage_rules: usage_rules()",
          ~s(defp usage_rules, do: [file: "AGENTS.md", usage_rules: [:ash]])
        )
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] == [:ash, {:lxr, sub_rules: []}]
      refute content(igniter, "mix.exs") =~ ~r/def project do\s*\[[^\]]*usage_rules: \[/
    end

    test "it changes nothing when run a second time" do
      project()
      |> Lxr.UsageRules.setup()
      |> apply_igniter!()
      |> Lxr.UsageRules.setup()
      |> assert_unchanged()
    end
  end

  describe "setup/1 with an existing AGENTS.md" do
    # The shape phx_new 1.8 generates: project notes, then synced sections.
    defp agents_md(sections) do
      body =
        Enum.map_join(sections, "\n", fn {name, text} ->
          "<!-- #{name}-start -->\n#{text}\n<!-- #{name}-end -->"
        end)

      """
      This is a web application written using the Phoenix web framework.

      ## Project guidelines

      - Use `mix precommit` when you are done with all changes

      <!-- usage-rules-start -->
      #{body}
      <!-- usage-rules-end -->
      """
    end

    # Packages with rule files are top-level dependencies unless `deps` says
    # otherwise.
    defp with_agents_md(agents_md, rule_files, extra \\ "", deps \\ nil) do
      files = Map.new(rule_files, &{&1, "rules\n"}) |> Map.put("AGENTS.md", agents_md)

      deps =
        deps ||
          rule_files
          |> Enum.map(&(&1 |> Path.split() |> Enum.at(1) |> String.to_atom()))
          |> Enum.uniq()
          |> Enum.map(&{&1, "~> 1.0"})

      project(extra, "", files, deps)
    end

    @phoenix_files ["deps/phoenix/usage-rules/elixir.md", "deps/phoenix/usage-rules/phoenix.md"]

    test "a new config keeps the sections Phoenix put into AGENTS.md" do
      igniter =
        agents_md([{"phoenix:elixir", "elixir rules"}, {"phoenix:phoenix", "phoenix rules"}])
        |> with_agents_md(@phoenix_files)
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:phoenix, main: false, sub_rules: ["elixir", "phoenix"]}]
    end

    test "a package's main rules section keeps only the main rules" do
      igniter =
        agents_md([{"ash", "ash rules"}])
        |> with_agents_md(["deps/ash/usage-rules.md"])
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] == [{:lxr, sub_rules: []}, {:ash, sub_rules: []}]
    end

    test "a section whose rule file isn't in deps/ is dropped" do
      igniter =
        agents_md([{"phoenix:phoenix", "phoenix rules"}, {"phoenix:ecto", "ecto"}, {"gone", "x"}])
        |> with_agents_md(@phoenix_files)
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:phoenix, main: false, sub_rules: ["phoenix"]}]
    end

    test "usage_rules' own sections are kept, though usage_rules isn't fetched yet" do
      igniter =
        agents_md([{"usage_rules:elixir", "elixir"}])
        |> with_agents_md([])
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:usage_rules, main: false, sub_rules: ["elixir"]}]
    end

    test "LXR's own sections become the LXR entry, not extra entries" do
      igniter =
        agents_md([{"lxr", "main"}, {"lxr:phoenix", "phoenix"}])
        |> with_agents_md([])
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] == [{:lxr, sub_rules: ["phoenix"]}]
    end

    test "a package's main and sub-rule sections become one entry" do
      igniter =
        agents_md([{"ash", "main"}, {"ash:actions", "actions"}])
        |> with_agents_md(["deps/ash/usage-rules.md", "deps/ash/usage-rules/actions.md"])
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:ash, sub_rules: ["actions"]}]
    end

    test "a section of a package that isn't a top-level dependency is dropped" do
      igniter =
        agents_md([{"spark", "spark rules"}, {"phoenix:phoenix", "phoenix rules"}])
        |> with_agents_md(["deps/spark/usage-rules.md" | @phoenix_files], "", [
          {:phoenix, "~> 1.8"}
        ])
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:phoenix, main: false, sub_rules: ["phoenix"]}]
    end

    test "markers inside a section's text are not sections" do
      igniter =
        agents_md([{"phoenix:phoenix", "quoting <!-- ash-start --> and <!-- ash-end -->"}])
        |> with_agents_md(["deps/ash/usage-rules.md" | @phoenix_files])
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:phoenix, main: false, sub_rules: ["phoenix"]}]
    end

    test "an AGENTS.md without both usage-rules markers adds no sections" do
      for text <- [
            "# Notes\n\n<!-- phoenix:phoenix-start -->\nx\n<!-- phoenix:phoenix-end -->\n",
            "<!-- usage-rules-start -->\n<!-- phoenix:phoenix-start -->\nx\n<!-- phoenix:phoenix-end -->\n"
          ] do
        igniter = text |> with_agents_md(@phoenix_files) |> Lxr.UsageRules.setup()

        assert config(igniter)[:usage_rules] == [{:lxr, sub_rules: []}]
      end
    end

    test "a section without an end marker is the last one" do
      text =
        "<!-- usage-rules-start -->\n<!-- phoenix:phoenix-start -->\nx\n<!-- usage-rules-end -->\n"

      igniter = text |> with_agents_md(@phoenix_files) |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] ==
               [{:lxr, sub_rules: []}, {:phoenix, main: false, sub_rules: ["phoenix"]}]
    end

    test "an existing config ignores AGENTS.md" do
      igniter =
        agents_md([{"phoenix:phoenix", "phoenix rules"}])
        |> with_agents_md(
          @phoenix_files,
          ~s(, usage_rules: [file: "AGENTS.md", usage_rules: [:ash]])
        )
        |> Lxr.UsageRules.setup()

      assert config(igniter)[:usage_rules] == [:ash, {:lxr, sub_rules: []}]
    end
  end

  describe "setup/1 and CLAUDE.md" do
    test "it creates CLAUDE.md that includes AGENTS.md" do
      igniter = Lxr.UsageRules.setup(project())

      assert content(igniter, "CLAUDE.md") == "@AGENTS.md\n"
    end

    test "it puts @AGENTS.md at the top of an existing CLAUDE.md" do
      igniter =
        project("", "", %{"CLAUDE.md" => "# Notes\n\nmine\n"})
        |> Lxr.UsageRules.setup()

      assert content(igniter, "CLAUDE.md") == "@AGENTS.md\n\n# Notes\n\nmine\n"
    end

    test "it leaves a CLAUDE.md that already includes AGENTS.md alone" do
      project("", "", %{"CLAUDE.md" => "# Notes\n@AGENTS.md\n"})
      |> Lxr.UsageRules.setup()
      |> assert_unchanged("CLAUDE.md")
    end

    test "it leaves CLAUDE.md alone when the rules go into another file" do
      project(~s(, usage_rules: [file: "CLAUDE.md"]), "", %{"CLAUDE.md" => "x\n"})
      |> Lxr.UsageRules.setup()
      |> assert_unchanged("CLAUDE.md")
    end

    test "it reads the rules file from a private config function" do
      project(
        ", usage_rules: usage_rules()",
        ~s(defp usage_rules, do: [file: "CLAUDE.md"]),
        %{"CLAUDE.md" => "x\n"}
      )
      |> Lxr.UsageRules.setup()
      |> assert_unchanged("CLAUDE.md")
    end

    test "it follows a private config function to AGENTS.md" do
      igniter =
        project(", usage_rules: usage_rules()", ~s(defp usage_rules, do: [file: "AGENTS.md"]))
        |> Lxr.UsageRules.setup()

      assert content(igniter, "CLAUDE.md") == "@AGENTS.md\n"
    end

    test "it creates no CLAUDE.md when the rules go into another file" do
      igniter = Lxr.UsageRules.setup(project(~s(, usage_rules: [file: "RULES.md"])))

      refute Igniter.exists?(igniter, "CLAUDE.md")
    end
  end

  describe "add_sub_rules/2" do
    defp with_rules(rules) do
      project(~s(, usage_rules: [file: "AGENTS.md", usage_rules: #{rules}]))
    end

    test "it adds sub-rules to LXR's entry" do
      igniter = Lxr.UsageRules.setup(project()) |> Lxr.UsageRules.add_sub_rules(["phoenix"])

      assert config(igniter)[:usage_rules] == [{:lxr, sub_rules: ["phoenix"]}]
    end

    test "it adds only the missing ones" do
      igniter =
        with_rules(~s([:ash, {:lxr, sub_rules: ["phoenix"]}]))
        |> Lxr.UsageRules.add_sub_rules(["phoenix", "ash"])

      assert config(igniter)[:usage_rules] == [:ash, {:lxr, sub_rules: ["phoenix", "ash"]}]
    end

    for rules <- [~s([:lxr]), ~s(["lxr:x"]), ~s([{:lxr, main: false}]), ":all"] do
      test "it changes nothing with rules #{rules}" do
        igniter = with_rules(unquote(rules))

        assert config(Lxr.UsageRules.add_sub_rules(igniter, ["phoenix"])) == config(igniter)
      end
    end

    test "it changes nothing without a config" do
      igniter = Lxr.UsageRules.add_sub_rules(project(), ["phoenix"])

      assert config(igniter) == nil
    end
  end
end
