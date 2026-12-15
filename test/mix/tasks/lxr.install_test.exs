defmodule Mix.Tasks.Lxr.InstallTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  test "it warns when run" do
    test_project()
    |> Igniter.compose_task("lxr.install", [])
    |> assert_has_warning("mix lxr.install is not yet implemented")
  end

  test "its long docs include the example invocation" do
    docs = Mix.Tasks.Lxr.Install.Docs

    assert docs.long_doc() =~ docs.short_doc()
    assert docs.long_doc() =~ docs.example()
  end
end
