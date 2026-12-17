defmodule Mix.Tasks.Lxr.Add.SobelowTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Project.Deps
  alias Mix.Tasks.Lxr.Add.Sobelow

  @tool {:sobelow, "mix sobelow --exit --skip --private"}

  defp add_sobelow(igniter), do: Igniter.compose_task(igniter, "lxr.add.sobelow", [])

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

  test "it adds sobelow as a dev/test-only dependency" do
    igniter = add_sobelow(test_project())

    assert Deps.get_dep(igniter, :sobelow) ==
             {:ok, ~s({:sobelow, "~> 0.20", only: [:dev, :test], runtime: false})}
  end

  test "it runs sobelow with skip comments and without the update check" do
    assert @tool in tools(add_sobelow(test_project()))
  end

  test "it keeps an existing sobelow tool" do
    igniter =
      test_project(files: %{".check.exs" => ~s([tools: [{:sobelow, "mix sobelow"}]])})
      |> add_sobelow()

    assert {:sobelow, "mix sobelow"} in tools(igniter)
    refute @tool in tools(igniter)
  end

  test "it tells sobelow there is no router without Phoenix" do
    igniter = add_sobelow(test_project())

    assert {[router: :none], _binding} = Code.eval_string(content(igniter, ".sobelow-conf"))
  end

  test "it keeps an existing .sobelow-conf" do
    conf = ~s([ignore: ["Config.HTTPS"]]\n)

    test_project(files: %{".sobelow-conf" => conf})
    |> add_sobelow()
    |> assert_unchanged(".sobelow-conf")
  end

  test "it writes no .sobelow-conf with Phoenix" do
    refute Igniter.exists?(add_sobelow(phoenix_project()), ".sobelow-conf")
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> add_sobelow()
    |> apply_igniter!()
    |> add_sobelow()
    |> assert_unchanged()
  end

  test "it is installed as a dev/test-only, non-runtime dependency" do
    info = Sobelow.info([], nil)

    assert info.only == [:dev, :test]
    assert info.dep_opts == [runtime: false]
  end

  test "its long docs include the example invocation" do
    assert Sobelow.Docs.long_doc() =~ Sobelow.Docs.example()
  end
end
