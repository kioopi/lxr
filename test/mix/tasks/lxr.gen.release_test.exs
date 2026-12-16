defmodule Mix.Tasks.Lxr.Gen.ReleaseTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Project.Deps

  defp gen(igniter \\ test_project()) do
    Igniter.compose_task(igniter, "lxr.gen.release", [])
  end

  test "it adds a release task to mise.toml and pins git-cliff" do
    gen()
    |> assert_creates("mise.toml", """
    [tools]
    git-cliff = "#{Lxr.Release.git_cliff_version()}"

    [tasks.release]
    description = "Cut a release: bump the version, update CHANGELOG.md, run the gate, tag and push"
    file = "deps/lxr/priv/release"
    """)
  end

  test "it creates no CHANGELOG.md" do
    igniter = gen()

    refute Rewrite.has_source?(igniter.rewrite, "CHANGELOG.md")
  end

  test "it explains how to release" do
    gen()
    |> assert_has_notice(&(&1 =~ "mise run release <version> --dry-run"))
  end

  test "it warns that an existing CHANGELOG.md will be regenerated" do
    test_project(files: %{"CHANGELOG.md" => "# Changes\n"})
    |> gen()
    |> assert_unchanged("CHANGELOG.md")
    |> assert_has_notice(&(&1 =~ "regenerates CHANGELOG.md"))
  end

  test "it leaves an existing release task alone, with a notice" do
    test_project(files: %{"mise.toml" => "[tasks.release]\nrun = \"./my-release\"\n"})
    |> gen()
    |> assert_has_notice(&(&1 =~ "already has a release task"))
    |> then(fn igniter ->
      content = igniter.rewrite |> Rewrite.source!("mise.toml") |> Rewrite.Source.get(:content)
      assert content =~ ~s(run = "./my-release")
      refute content =~ "deps/lxr/priv/release"
    end)
  end

  test "it warns that a path dependency on LXR has no release script in deps/" do
    test_project()
    |> Deps.add_dep({:lxr, path: "../lxr", only: [:dev, :test], runtime: false})
    |> apply_igniter!()
    |> gen()
    |> assert_has_notice(&(&1 =~ "path dependency"))
  end

  test "it says nothing about path dependencies for a git dependency" do
    igniter =
      test_project()
      |> Deps.add_dep({:lxr, github: "kioopi/lxr", only: [:dev, :test], runtime: false})
      |> apply_igniter!()
      |> gen()

    refute Enum.any?(igniter.notices, &(&1 =~ "path dependency"))
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> gen()
    |> apply_igniter!()
    |> gen()
    |> assert_unchanged()
  end

  test "its long docs include the example invocation" do
    docs = Mix.Tasks.Lxr.Gen.Release.Docs

    assert docs.long_doc() =~ docs.short_doc()
    assert docs.long_doc() =~ docs.example()
  end
end
