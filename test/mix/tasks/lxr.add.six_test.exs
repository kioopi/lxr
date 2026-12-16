defmodule Mix.Tasks.Lxr.Add.SixTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Project.Deps
  alias Igniter.Project.MixProject
  alias Mix.Tasks.Lxr.Add.Six

  defp add_six(igniter), do: Igniter.compose_task(igniter, "lxr.add.six", [])

  defp phoenix_project do
    test_project()
    |> Deps.add_dep({:phoenix, "~> 1.8"})
    |> apply_igniter!()
  end

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  defp tools(igniter) do
    {config, _binding} = Code.eval_string(content(igniter, ".check.exs"))
    Keyword.fetch!(config, :tools)
  end

  # One tool: no dependency for ex_check's retry mode to skip, and the retry
  # reruns the coverage check, not only the failed tests.
  defp ex_unit_tool(n),
    do: {:ex_unit, "mix six --minimum-coverage #{n}", retry: "mix six --minimum-coverage #{n}"}

  defp with_test_coverage(code) do
    test_project()
    |> MixProject.update(:project, [:test_coverage], fn _ -> {:ok, {:code, code}} end)
    |> apply_igniter!()
  end

  test "it adds six as a dev/test-only dependency" do
    igniter = add_six(test_project())

    assert Deps.get_dep(igniter, :six) ==
             {:ok, ~s({:six, "~> 0.4", only: [:dev, :test], runtime: false})}
  end

  test "it sets a 100% threshold without Phoenix" do
    igniter = add_six(test_project())

    assert content(igniter, "mix.exs") =~
             "test_coverage: [tool: Six, threshold: 100, minimum_coverage: 100]"

    assert ex_unit_tool(100) in tools(igniter)
  end

  test "it sets a 30% threshold with Phoenix" do
    igniter = add_six(phoenix_project())

    assert content(igniter, "mix.exs") =~
             "test_coverage: [tool: Six, threshold: 30, minimum_coverage: 30]"

    assert ex_unit_tool(30) in tools(igniter)
  end

  test "it runs the tests through six, with no separate six tool" do
    names = add_six(test_project()) |> tools() |> Enum.map(&elem(&1, 0))

    assert :ex_unit in names
    refute :six in names
  end

  test "it runs six in the test env" do
    mix_exs = content(add_six(test_project()), "mix.exs")

    assert mix_exs =~ "six: :test"
    assert mix_exs =~ ~s("six.detail": :test)
    assert mix_exs =~ ~s("six.html": :test)
  end

  test "it keeps preferred envs that are already set" do
    igniter =
      test_project()
      |> MixProject.update(:cli, [:preferred_envs, :six], fn _ ->
        {:ok, {:code, :dev}}
      end)
      |> apply_igniter!()
      |> add_six()

    mix_exs = content(igniter, "mix.exs")
    assert mix_exs =~ "six: :dev"
    refute mix_exs =~ "six: :test"
  end

  test "it ignores coverage output in .gitignore, once" do
    lines = content(add_six(test_project()), ".gitignore") |> String.split("\n")

    assert Enum.count(lines, &(&1 == "/cover/")) == 1
    assert Enum.count(lines, &(&1 == "/.six/")) == 1
  end

  test "it adds the lines to a .gitignore without a trailing newline" do
    igniter =
      test_project(files: %{".gitignore" => "/_build/"})
      |> add_six()

    assert content(igniter, ".gitignore") |> String.split("\n") |> Enum.take(3) ==
             ["/_build/", "", "# Coverage output (mix test --cover, mix six)."]

    assert content(igniter, ".gitignore") =~ "\n/cover/\n/.six/\n"
  end

  test "it keeps the line endings of a CRLF .gitignore" do
    igniter = test_project(files: %{".gitignore" => "/_build/\r\n"}) |> add_six()

    gitignore = content(igniter, ".gitignore")
    assert gitignore =~ "/cover/\r\n/.six/\r\n"
    refute gitignore =~ ~r/[^\r]\n/
  end

  test "it recognises other spellings of the ignored directories" do
    igniter = test_project(files: %{".gitignore" => "cover\n.six/\n"}) |> add_six()

    assert content(igniter, ".gitignore") == "cover\n.six/\n"
  end

  test "it adds only the missing line" do
    igniter = test_project(files: %{".gitignore" => "/cover/\n"}) |> add_six()

    assert content(igniter, ".gitignore") =~ ~r{/cover/\n\n# .*\n/\.six/\n$}
    refute content(igniter, ".gitignore") =~ "\n/cover/\n/.six/"
  end

  test "it creates .gitignore when missing" do
    test_project()
    |> Igniter.rm(".gitignore")
    |> apply_igniter!()
    |> add_six()
    |> assert_creates(".gitignore")
  end

  test "it keeps a test_coverage with another tool and adds no coverage gate" do
    igniter = with_test_coverage("[tool: ExCoveralls]") |> add_six()

    mix_exs = content(igniter, "mix.exs")
    assert mix_exs =~ "test_coverage: [tool: ExCoveralls]"
    refute mix_exs =~ "tool: Six"
    refute Igniter.exists?(igniter, ".check.exs")
    assert Enum.any?(igniter.notices, &(&1 =~ "tool: Six"))
  end

  test "it keeps a test_coverage without a tool and adds no coverage gate" do
    igniter = with_test_coverage("[summary: [threshold: 80]]") |> add_six()

    assert content(igniter, "mix.exs") =~ "test_coverage: [summary: [threshold: 80]]"
    refute Igniter.exists?(igniter, ".check.exs")
    assert Enum.any?(igniter.notices, &(&1 =~ "tool: Six"))
  end

  test "it adds the coverage gate to a test_coverage that uses six" do
    igniter = with_test_coverage("[tool: Six, threshold: 90]") |> add_six()

    assert content(igniter, "mix.exs") =~ "test_coverage: [tool: Six, threshold: 90]"
    assert ex_unit_tool(100) in tools(igniter)
  end

  test "it keeps an existing ex_unit tool and says how to run it through six" do
    igniter =
      test_project(files: %{".check.exs" => ~s([tools: [{:ex_unit, "mix test"}]])})
      |> add_six()

    assert {:ex_unit, "mix test"} in tools(igniter)
    assert Enum.any?(igniter.notices, &(&1 =~ "mix six --minimum-coverage 100"))
  end

  for tool <- [
        ~s({:ex_unit, ["mix", "test"]}),
        ~s({:ex_unit, false}),
        ~s({:ex_unit, "mix test", enabled: false}),
        ~S<{:ex_unit, System.get_env("TEST_CMD", "mix test")}>
      ] do
    test "it keeps #{tool} and says how to run it through six" do
      igniter =
        test_project(files: %{".check.exs" => "[tools: [#{unquote(tool)}]]"})
        |> add_six()

      assert content(igniter, ".check.exs") =~ unquote(tool)
      assert Enum.any?(igniter.notices, &(&1 =~ "mix six --minimum-coverage 100"))
    end
  end

  test "it never runs the code in .check.exs" do
    check_exs = ~S<[tools: [{:credo, File.read!("does-not-exist")}]]>

    igniter = test_project(files: %{".check.exs" => check_exs}) |> add_six()

    assert content(igniter, ".check.exs") =~
             ~s({:ex_unit, "mix six --minimum-coverage 100", retry: "mix six --minimum-coverage 100"})
  end

  test "it says nothing about an ex_unit tool that runs six" do
    igniter = test_project() |> add_six() |> apply_igniter!() |> add_six()

    assert igniter.notices == []
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> add_six()
    |> apply_igniter!()
    |> add_six()
    |> assert_unchanged()
  end

  test "it changes nothing when run a second time on a Phoenix project" do
    phoenix_project()
    |> add_six()
    |> apply_igniter!()
    |> add_six()
    |> assert_unchanged()
  end

  test "it is installed as a dev/test-only, non-runtime dependency" do
    info = Six.info([], nil)

    assert info.only == [:dev, :test]
    assert info.dep_opts == [runtime: false]
  end

  test "its long docs include the example invocation" do
    assert Six.Docs.long_doc() =~ Six.Docs.example()
    assert Six.Docs.long_doc() =~ Six.Docs.short_doc()
  end
end
