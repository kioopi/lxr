defmodule Mix.Tasks.Lxr.QualityTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Project.Deps
  alias Mix.Tasks.Lxr.Quality

  test "it sets up the six coverage gate" do
    igniter = Igniter.compose_task(test_project(), "lxr.quality", [])

    assert {:ok, "{:six" <> _rest} = Deps.get_dep(igniter, :six)
  end

  test "it sets up the docs gate" do
    igniter = Igniter.compose_task(test_project(), "lxr.quality", [])

    assert {:ok, "{:ex_doc" <> _rest} = Deps.get_dep(igniter, :ex_doc)
  end

  test "it sets up the sobelow gate" do
    igniter = Igniter.compose_task(test_project(), "lxr.quality", [])

    assert {:ok, "{:sobelow" <> _rest} = Deps.get_dep(igniter, :sobelow)
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> Igniter.compose_task("lxr.quality", [])
    |> apply_igniter!()
    |> Igniter.compose_task("lxr.quality", [])
    |> assert_unchanged()
  end

  test "it is installed as a dev/test-only, non-runtime dependency" do
    info = Quality.info([], nil)

    assert info.only == [:dev, :test]
    assert info.dep_opts == [runtime: false]
  end

  test "its long docs include the example invocation and the tasks it runs" do
    assert Quality.Docs.long_doc() =~ Quality.Docs.example()
    assert Quality.Docs.long_doc() =~ "lxr.add.six"
    assert Quality.Docs.long_doc() =~ "lxr.add.docs"
  end
end
