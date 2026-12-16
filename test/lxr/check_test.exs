defmodule Lxr.CheckTest do
  use ExUnit.Case, async: true

  import Igniter.Test

  defp project_with_aliases(aliases_body) do
    test_project(
      files: %{
        "mix.exs" => """
        defmodule Test.MixProject do
          use Mix.Project

          def project do
            [app: :test, version: "0.1.0", elixir: "~> 1.17", deps: [], aliases: aliases()]
          end

          defp aliases do
            #{aliases_body}
          end
        end
        """
      }
    )
  end

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  defp tools(igniter) do
    {config, _binding} = igniter |> content(".check.exs") |> Code.eval_string()
    Keyword.fetch!(config, :tools)
  end

  defp alias_value(igniter, name) do
    {_ast, found} =
      igniter
      |> content("mix.exs")
      |> Code.string_to_quoted!()
      |> Macro.prewalk(nil, fn
        {^name, value} = node, nil when is_list(value) -> {node, value}
        node, acc -> {node, acc}
      end)

    found
  end

  describe "add_tool/2" do
    test "creates .check.exs with the tool" do
      igniter = test_project() |> Lxr.Check.add_tool({:six, "mix six"})

      assert tools(igniter) == [{:six, "mix six"}]
    end

    test "appends to an existing tool list" do
      igniter =
        test_project(files: %{".check.exs" => ~s([tools: [{:credo, "mix credo --strict"}]])})
        |> Lxr.Check.add_tool({:six, "mix six", deps: [:ex_unit]})

      assert tools(igniter) == [
               {:credo, "mix credo --strict"},
               {:six, "mix six", deps: [:ex_unit]}
             ]
    end

    test "writes trailing options without brackets when appending" do
      igniter =
        test_project(files: %{".check.exs" => ~s([tools: [{:credo, "mix credo --strict"}]])})
        |> Lxr.Check.add_tool({:six, "mix six", deps: [:ex_unit]})

      assert content(igniter, ".check.exs") =~ ~s({:six, "mix six", deps: [:ex_unit]})
    end

    test "writes trailing options without brackets in a new file" do
      igniter = test_project() |> Lxr.Check.add_tool({:six, "mix six", deps: [:ex_unit]})

      assert content(igniter, ".check.exs") =~ ~s({:six, "mix six", deps: [:ex_unit]})
    end

    test "leaves a tool that is already configured as it is" do
      igniter =
        test_project(files: %{".check.exs" => ~s([tools: [{:six, "mix six --custom"}]])})
        |> Lxr.Check.add_tool({:six, "mix six"})

      assert tools(igniter) == [{:six, "mix six --custom"}]
    end

    test "recognises configured tools of every tuple shape" do
      igniter =
        test_project(
          files: %{
            ".check.exs" => ~s([tools: [{:dialyzer, false}, {:six, "mix six", deps: [:ex_unit]}]])
          }
        )
        |> Lxr.Check.add_tool({:dialyzer, "mix dialyzer"})
        |> Lxr.Check.add_tool({:six, "mix six"})

      assert tools(igniter) == [{:dialyzer, false}, {:six, "mix six", deps: [:ex_unit]}]
    end

    test "appends after entries it does not recognise as tools" do
      igniter =
        test_project(files: %{".check.exs" => ~s([tools: [{"not_a_tool", "x"}]])})
        |> Lxr.Check.add_tool({:six, "mix six"})

      assert tools(igniter) == [{"not_a_tool", "x"}, {:six, "mix six"}]
    end

    test "adds a tools key to a config without one" do
      igniter =
        test_project(files: %{".check.exs" => ~s([parallel: true])})
        |> Lxr.Check.add_tool({:six, "mix six"})

      assert tools(igniter) == [{:six, "mix six"}]
    end
  end

  describe "setup/1" do
    test "adds ex_check as a dev/test-only, non-runtime dependency" do
      test_project()
      |> Lxr.Check.setup()
      |> assert_has_patch("mix.exs", """
      + |      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false}
      """)
    end

    test "adds the precommit, quick and ci aliases" do
      igniter = test_project() |> Lxr.Check.setup()

      assert alias_value(igniter, :precommit) == [Lxr.Check.precommit_command()]
      assert alias_value(igniter, :quick) == [Lxr.Check.quick_command()]
      assert alias_value(igniter, :ci) == ["precommit"]
    end

    test "configures the base tools both gates rely on" do
      igniter = test_project() |> Lxr.Check.setup()

      assert {:compiler, "mix compile --warnings-as-errors"} in tools(igniter)
      assert {:ex_unit_stale, "mix test --stale"} in tools(igniter)
    end

    test "replaces a precommit alias whose steps ex_check already covers" do
      igniter =
        project_with_aliases(
          ~s([precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]])
        )
        |> Lxr.Check.setup()

      assert alias_value(igniter, :precommit) == [Lxr.Check.precommit_command()]
    end

    test "replaces a single-string precommit alias ex_check covers" do
      igniter = project_with_aliases(~s([precommit: "test"])) |> Lxr.Check.setup()

      assert alias_value(igniter, :precommit) == [Lxr.Check.precommit_command()]
    end

    test "ignores the precommit entry of preferred_envs" do
      igniter =
        test_project(
          files: %{
            "mix.exs" => """
            defmodule Test.MixProject do
              use Mix.Project

              def project, do: [app: :test, version: "0.1.0", deps: []]

              def cli, do: [preferred_envs: [precommit: :test]]
            end
            """
          }
        )
        |> Lxr.Check.setup()

      assert alias_value(igniter, :precommit) == [Lxr.Check.precommit_command()]
    end

    test "keeps a precommit alias with non-string steps" do
      igniter =
        project_with_aliases(~s|[precommit: [&custom/1, "test"]]|)
        |> Lxr.Check.setup()

      assert Enum.any?(igniter.notices, &(&1 =~ "precommit"))
      assert igniter |> content("mix.exs") =~ ~s|precommit: [&custom/1, "test"]|
    end

    test "keeps a precommit alias that is not a literal" do
      igniter =
        project_with_aliases(~s"[precommit: precommit_steps()]")
        |> Lxr.Check.setup()

      assert Enum.any?(igniter.notices, &(&1 =~ "precommit"))
      assert igniter |> content("mix.exs") =~ "precommit: precommit_steps()"
    end

    test "keeps a custom precommit alias and says so" do
      igniter =
        project_with_aliases(~s([precommit: ["test", "my_custom.check"]]))
        |> Lxr.Check.setup()

      assert alias_value(igniter, :precommit) == ["test", "my_custom.check"]
      assert Enum.any?(igniter.notices, &(&1 =~ "precommit"))
    end

    test "changes nothing when run a second time" do
      test_project()
      |> Lxr.Check.setup()
      |> apply_igniter!()
      |> Lxr.Check.setup()
      |> assert_unchanged()
    end
  end

  describe "get_tool/2" do
    defp get_tool(check_exs, name) do
      test_project(files: %{".check.exs" => check_exs}) |> Lxr.Check.get_tool(name)
    end

    test "returns a configured tool" do
      assert get_tool(~s([tools: [{:ex_unit, "mix test", retry: "x"}]]), :ex_unit) ==
               {:ok, {:ex_unit, "mix test", retry: "x"}}
    end

    test "returns tools of every shape" do
      assert get_tool(~s([tools: [{:ex_unit, false}]]), :ex_unit) == {:ok, {:ex_unit, false}}

      assert get_tool(~s([tools: [{:ex_unit, ["mix", "test"]}]]), :ex_unit) ==
               {:ok, {:ex_unit, ["mix", "test"]}}
    end

    test "is :error for a tool that is not configured" do
      assert get_tool(~s([tools: [{:credo, "mix credo"}]]), :ex_unit) == :error
      assert get_tool(~s([parallel: true]), :ex_unit) == :error
      assert Lxr.Check.get_tool(test_project(), :ex_unit) == :error
    end

    test "skips entries that are not tools" do
      assert get_tool(~s([tools: ["x", {"y", 1}, {:ex_unit, "mix test"}]]), :ex_unit) ==
               {:ok, {:ex_unit, "mix test"}}
    end

    test "is :dynamic for a tool that is not a literal, without running it" do
      assert get_tool(~S<[tools: [{:ex_unit, File.read!("nope")}]]>, :ex_unit) == :dynamic
    end
  end
end
