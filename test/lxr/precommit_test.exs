defmodule Lxr.PrecommitTest do
  use ExUnit.Case, async: true

  import Igniter.Test

  defp project_with_aliases(aliases_body) do
    test_project(
      files: %{
        "mix.exs" => """
        defmodule Test.MixProject do
          use Mix.Project

          def project do
            [
              app: :test,
              version: "0.1.0",
              elixir: "~> 1.17",
              deps: [],
              aliases: aliases()
            ]
          end

          defp aliases do
            #{aliases_body}
          end
        end
        """
      }
    )
  end

  defp mix_exs_ast(igniter) do
    igniter.rewrite
    |> Rewrite.source!("mix.exs")
    |> Rewrite.Source.get(:content)
    |> Code.string_to_quoted!()
  end

  # Returns the value of the first `key: value` pair found in `ast`.
  defp keyword_value(igniter, key), do: find_key(mix_exs_ast(igniter), key)

  # Like `keyword_value/2`, but only looks at the project's task aliases,
  # whether they live in `defp aliases` or inline under `aliases:`.
  defp alias_value(igniter, name) do
    ast = mix_exs_ast(igniter)

    {_ast, aliases} =
      Macro.prewalk(ast, nil, fn
        {:defp, _, [{:aliases, _, _}, [do: body]]} = node, nil -> {node, body}
        {:aliases, list} = node, nil when is_list(list) -> {node, list}
        node, acc -> {node, acc}
      end)

    find_key(aliases || flunk("no aliases found in mix.exs"), name)
  end

  defp find_key(ast, key) do
    {_ast, found} =
      Macro.prewalk(ast, nil, fn
        {^key, value} = node, nil -> {node, {:ok, value}}
        node, acc -> {node, acc}
      end)

    case found do
      {:ok, value} -> value
      nil -> flunk("no #{inspect(key)} key found in mix.exs")
    end
  end

  describe "order/0" do
    test "runs fast checks before tests and slow analysis last" do
      order = Lxr.Precommit.order()

      assert Enum.take(order, 4) == ["compile", "deps.unlock", "format", "test"]
      assert List.last(order) == "argus"
    end
  end

  describe "add_step/2" do
    test "creates the precommit alias when the project has none" do
      igniter = test_project() |> Lxr.Precommit.add_step("format --check-formatted")

      assert alias_value(igniter, :precommit) == ["format --check-formatted"]
    end

    test "inserts the step at its canonical position" do
      igniter =
        project_with_aliases(
          ~s([precommit: ["compile --warnings-as-errors", "test", "credo --strict"]])
        )
        |> Lxr.Precommit.add_step("format --check-formatted")
        |> Lxr.Precommit.add_step("six")

      assert alias_value(igniter, :precommit) == [
               "compile --warnings-as-errors",
               "format --check-formatted",
               "test",
               "six",
               "credo --strict"
             ]
    end

    test "appends steps for tasks it does not know" do
      igniter =
        project_with_aliases(~s([precommit: ["format", "test"]]))
        |> Lxr.Precommit.add_step("my_custom.check")

      assert alias_value(igniter, :precommit) == ["format", "test", "my_custom.check"]
    end

    test "keeps an existing step for the same task, even with different arguments" do
      igniter =
        project_with_aliases(~s([precommit: ["format --check-formatted", "test"]]))
        |> Lxr.Precommit.add_step("format")

      assert alias_value(igniter, :precommit) == ["format --check-formatted", "test"]
    end

    test "turns a single-string alias into an ordered list" do
      igniter =
        project_with_aliases(~s([precommit: "test"]))
        |> Lxr.Precommit.add_step("format --check-formatted")

      assert alias_value(igniter, :precommit) == ["format --check-formatted", "test"]
    end

    test "keeps a single-string alias for the same task as it is" do
      igniter =
        project_with_aliases(~s([precommit: "format --check-formatted"]))
        |> Lxr.Precommit.add_step("format")

      assert alias_value(igniter, :precommit) == "format --check-formatted"
    end

    test "skips over steps that are not plain strings when finding the position" do
      igniter =
        project_with_aliases(~s([precommit: [&custom/1, "test"]]))
        |> Lxr.Precommit.add_step("format")

      assert igniter |> alias_value(:precommit) |> Macro.to_string() ==
               ~s([&custom/1, "format", "test"])
    end

    test "leaves an alias alone that is not a literal list or string" do
      igniter =
        project_with_aliases(~s|[precommit: precommit_steps()]|)
        |> Lxr.Precommit.add_step("format")

      assert igniter |> alias_value(:precommit) |> Macro.to_string() == "precommit_steps()"
    end

    test "changes nothing when run a second time" do
      igniter =
        test_project()
        |> Lxr.Precommit.add_step("format --check-formatted")
        |> apply_igniter!()

      igniter
      |> Lxr.Precommit.add_step("format --check-formatted")
      |> assert_unchanged()
    end

    test "runs the precommit and ci aliases in the test environment" do
      igniter = test_project() |> Lxr.Precommit.add_step("format")

      preferred_envs = keyword_value(igniter, :preferred_envs)
      assert {:precommit, :test} in preferred_envs
      assert {:ci, :test} in preferred_envs
    end

    test "adds a ci alias that delegates to precommit" do
      igniter = test_project() |> Lxr.Precommit.add_step("format")

      assert alias_value(igniter, :ci) == ["precommit"]
    end

    test "leaves an existing ci alias alone" do
      igniter =
        project_with_aliases(~s([ci: ["credo"]]))
        |> Lxr.Precommit.add_step("format")

      assert alias_value(igniter, :ci) == ["credo"]
    end
  end
end
