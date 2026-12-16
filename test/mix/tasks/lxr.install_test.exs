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

    assert Enum.take(igniter.tasks, -3) ==
             [{"deps.get", []}, {"usage_rules.sync", []}, {"gettext.extract", []}]
  end

  test "it extracts no gettext messages in projects without gettext" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    refute {"gettext.extract", []} in igniter.tasks
  end

  test "it sets up usage_rules" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    assert Deps.get_dep(igniter, :usage_rules) ==
             {:ok, ~s({:usage_rules, "~> 1.3", only: [:dev, :test], runtime: false})}

    assert_creates(igniter, "CLAUDE.md", "@AGENTS.md\n")
  end

  test "it syncs the rules after fetching dependencies" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    assert Enum.take(igniter.tasks, -2) == [{"deps.get", []}, {"usage_rules.sync", []}]
  end

  test "its long docs mention usage_rules" do
    assert Install.Docs.long_doc() =~ "mix usage_rules.sync"
  end

  test "it sets up the coverage gate" do
    igniter = Igniter.compose_task(test_project(), "lxr.install", [])

    assert {:ok, "{:six" <> _rest} = Deps.get_dep(igniter, :six)

    check_exs = igniter.rewrite |> Rewrite.source!(".check.exs") |> Rewrite.Source.get(:content)
    assert check_exs =~ "--minimum-coverage 100"
  end

  test "its long docs mention the coverage gate" do
    assert Install.Docs.long_doc() =~ "six"
  end

  test "it changes nothing when run a second time on a Phoenix project" do
    test_project()
    |> Deps.add_dep({:phoenix, "~> 1.8"})
    |> apply_igniter!()
    |> Igniter.compose_task("lxr.install", [])
    |> apply_igniter!()
    |> Igniter.compose_task("lxr.install", [])
    |> assert_unchanged()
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

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  # A repository with one commit, outside LXR's own repository.
  defp git_repo do
    dir = Path.join(System.tmp_dir!(), "lxr-install-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)

    env = [
      {"GIT_AUTHOR_NAME", "test"},
      {"GIT_AUTHOR_EMAIL", "test@example.com"},
      {"GIT_COMMITTER_NAME", "test"},
      {"GIT_COMMITTER_EMAIL", "test@example.com"}
    ]

    {_out, 0} = System.cmd("git", ["init", "--quiet"], cd: dir)

    {_out, 0} =
      System.cmd("git", ["commit", "--quiet", "--allow-empty", "-m", "x"], cd: dir, env: env)

    dir
  end

  describe "commit messages" do
    test "it adds the commit check to the gate" do
      igniter = Igniter.compose_task(test_project(), "lxr.install", [])

      assert content(igniter, ".check.exs") =~ ~s({:commits, "mix lxr.commits"})
    end

    test "it exempts the history a repository already has" do
      dir = git_repo()

      igniter =
        test_project()
        |> Igniter.assign(:lxr_project_dir, dir)
        |> Igniter.compose_task("lxr.install", [])

      sha = Lxr.Commits.head(dir)
      assert content(igniter, ".check.exs") =~ ~s({:commits, "mix lxr.commits --since #{sha}"})
    end

    # Outside tests Igniter sets no :test_mode? at all. Without it Igniter
    # reads LXR's own files, so only check that the task runs.
    test "it works without Igniter's test mode" do
      dir = git_repo()

      igniter =
        test_project()
        |> Map.update!(:assigns, &Map.delete(&1, :test_mode?))
        |> Igniter.assign(:lxr_project_dir, dir)
        |> Igniter.compose_task("lxr.install", [])

      assert igniter.issues == []
    end

    # Pushed history is never checked anyway; a recorded sha would only
    # break shallow clones and rebased branches.
    test "it records no starting point when everything is pushed" do
      dir = git_repo()
      remote = dir <> ".git"
      on_exit(fn -> File.rm_rf!(remote) end)
      {_out, 0} = System.cmd("git", ["init", "--quiet", "--bare", remote])
      {_out, 0} = System.cmd("git", ["remote", "add", "origin", remote], cd: dir)
      {_out, 0} = System.cmd("git", ["push", "--quiet", "origin", "HEAD:main"], cd: dir)

      igniter =
        test_project()
        |> Igniter.assign(:lxr_project_dir, dir)
        |> Igniter.compose_task("lxr.install", [])

      assert content(igniter, ".check.exs") =~ ~s({:commits, "mix lxr.commits"})
    end

    test "it keeps an existing commit check and its starting point" do
      igniter =
        [files: %{".check.exs" => ~s([tools: [{:commits, "mix lxr.commits --since old"}]]\n)}]
        |> test_project()
        |> Igniter.assign(:lxr_project_dir, git_repo())
        |> Igniter.compose_task("lxr.install", [])

      check = content(igniter, ".check.exs")
      assert check =~ "--since old"
      assert check |> String.split("lxr.commits") |> length() == 2
    end

    test "it pins committed in mise.toml" do
      igniter = Igniter.compose_task(test_project(), "lxr.install", [])

      assert content(igniter, "mise.toml") =~
               ~s(committed = "#{Lxr.Commits.committed_version()}")
    end

    test "its long docs mention the commit check" do
      assert Install.Docs.long_doc() =~ "mix lxr.commits"
    end
  end
end
