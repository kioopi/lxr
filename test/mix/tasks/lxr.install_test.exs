defmodule Mix.Tasks.Lxr.InstallTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Project.Deps
  alias Mix.Tasks.Lxr.Install

  test "it sets up the ex_check quality gates" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    igniter
    |> assert_has_patch("mix.exs", """
    + |      precommit: ["check --except ex_unit_stale"],
    """)
    |> assert_has_patch("mix.exs", """
    + |      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false}
    """)
    |> assert_creates(".check.exs")
  end

  test "it fetches the dependencies it adds" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    assert {"deps.get", []} in igniter.tasks
  end

  test "it extracts gettext messages, which ex_check checks, in projects with gettext" do
    igniter =
      test_project()
      |> Deps.add_dep({:gettext, "~> 1.0"})
      |> Igniter.compose_task("lxr.install", [])

    assert Enum.take(igniter.tasks, -2) == [{"deps.get", []}, {"gettext.extract", []}]
  end

  test "it extracts no gettext messages in projects without gettext" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    refute {"gettext.extract", []} in igniter.tasks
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
