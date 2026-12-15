defmodule Mix.Tasks.Lxr.InstallTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Mix.Tasks.Lxr.Install

  test "it adds the baseline precommit steps" do
    test_project()
    |> Igniter.compose_task("lxr.install", [])
    |> assert_has_patch("mix.exs", """
    + |  defp aliases() do
    + |    [
    + |      precommit: ["compile --warnings-as-errors", "format --check-formatted", "test"],
    + |      ci: ["precommit"]
    + |    ]
    + |  end
    """)
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> Igniter.compose_task("lxr.install", [])
    |> apply_igniter!()
    |> Igniter.compose_task("lxr.install", [])
    |> assert_unchanged()
  end

  test "it is installed as a dev/test-only, non-runtime dependency" do
    info = Install.info([], nil)

    assert info.only == [:dev, :test]
    assert info.dep_opts == [runtime: false]
  end

  test "its long docs include the example invocation" do
    docs = Install.Docs

    assert docs.long_doc() =~ docs.short_doc()
    assert docs.long_doc() =~ docs.example()
  end
end
