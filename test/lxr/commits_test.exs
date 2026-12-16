defmodule Lxr.CommitsTest do
  use ExUnit.Case, async: true

  alias Lxr.Commits

  # Outside this repository: ExUnit's tmp_dir lives inside it, and git
  # would find LXR's own repository from there.
  # The real binary: mise's shim only resolves it where a mise.toml pins
  # it, and the temporary repositories have none.
  setup_all do
    {path, 0} = System.cmd("mise", ["which", "committed"])
    %{committed: String.trim(path)}
  end

  setup do
    dir = Path.join(System.tmp_dir!(), "lxr-commits-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    %{tmp_dir: dir}
  end

  @env [
    {"GIT_AUTHOR_NAME", "test"},
    {"GIT_AUTHOR_EMAIL", "test@example.com"},
    {"GIT_COMMITTER_NAME", "test"},
    {"GIT_COMMITTER_EMAIL", "test@example.com"},
    {"GIT_CONFIG_GLOBAL", "/dev/null"},
    {"GIT_CONFIG_NOSYSTEM", "1"}
  ]

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir, env: @env, stderr_to_stdout: true)
    String.trim(out)
  end

  defp empty_repo(dir) do
    git(dir, ["init", "--quiet", "--initial-branch=main"])
    dir
  end

  # A repository with a root commit like the one `mix igniter.new` makes.
  defp init(dir) do
    empty_repo(dir)
    commit(dir, "🔥 initial commit 🔥")
    dir
  end

  defp commit(dir, message) do
    git(dir, ["commit", "--quiet", "--allow-empty", "--allow-empty-message", "-m", message])
    git(dir, ["rev-parse", "HEAD"])
  end

  describe "committed_version/0" do
    test "matches the pin in LXR's mise.toml" do
      assert File.read!("mise.toml") =~ ~s(committed = "#{Commits.committed_version()}")
    end
  end

  describe "default_config/0" do
    test "is LXR's rules" do
      config = File.read!(Commits.default_config())

      assert config =~ ~s(style = "conventional")
      assert config =~ "subject_capitalized = false"
      assert config =~ "subject_length = 72"
      assert config =~ "merge_commit = false"
    end
  end

  describe "config/1" do
    test "is LXR's rules when the project has none", %{tmp_dir: dir} do
      assert Commits.config(dir) == Commits.default_config()
    end

    test "prefers the project's own committed.toml", %{tmp_dir: dir} do
      File.write!(Path.join(dir, "committed.toml"), "style = \"none\"\n")

      assert Commits.config(dir) == Path.join(dir, "committed.toml")
    end
  end

  describe "head/1" do
    test "is the HEAD commit at the top of a repository", %{tmp_dir: dir} do
      init(dir)
      sha = commit(dir, "feat: add a thing")

      assert Commits.head(dir) == sha
    end

    test "is nil outside a repository", %{tmp_dir: dir} do
      assert Commits.head(dir) == nil
    end

    test "is nil in a repository without commits", %{tmp_dir: dir} do
      empty_repo(dir)

      assert Commits.head(dir) == nil
    end

    test "is nil inside a nested directory of another repository", %{tmp_dir: dir} do
      init(dir)
      commit(dir, "feat: add a thing")
      sub = Path.join(dir, "sub")
      File.mkdir_p!(sub)

      assert Commits.head(sub) == nil
    end
  end

  describe "starting_point/1" do
    test "is HEAD when some history is unpushed", %{tmp_dir: dir} do
      init(dir)

      assert Commits.starting_point(dir) == Commits.head(dir)
    end

    test "is nil outside a repository", %{tmp_dir: dir} do
      assert Commits.starting_point(dir) == nil
    end
  end

  describe "lint/1 skips" do
    test "a directory that is not a git repository", %{tmp_dir: dir, committed: committed} do
      assert {:skip, message} = Commits.lint(dir: dir, committed: committed)
      assert message =~ "not a git repository"
    end

    test "a repository without commits", %{tmp_dir: dir, committed: committed} do
      empty_repo(dir)

      assert {:skip, _message} = Commits.lint(dir: dir, committed: committed)
    end

    test "when every commit is on a remote", %{tmp_dir: dir, committed: committed} do
      remote = Path.join(dir, "remote.git")
      work = Path.join(dir, "work")
      File.mkdir_p!(work)
      git(dir, ["init", "--quiet", "--bare", remote])
      init(work)
      commit(work, "Not conventional")
      git(work, ["remote", "add", "origin", remote])
      git(work, ["push", "--quiet", "origin", "main"])

      assert {:skip, message} = Commits.lint(dir: work, committed: committed)
      assert message =~ "no commits to check"
    end

    # E.g. a shallow CI clone without the starting point, where everything
    # is pushed: nothing to check, so the unknown --since doesn't matter.
    test "with nothing to check, even for an unknown since", %{
      tmp_dir: dir,
      committed: committed
    } do
      remote = Path.join(dir, "remote.git")
      work = Path.join(dir, "work")
      File.mkdir_p!(work)
      git(dir, ["init", "--quiet", "--bare", remote])
      init(work)
      commit(work, "feat: add a thing")
      git(work, ["remote", "add", "origin", remote])
      git(work, ["push", "--quiet", "origin", "main"])

      assert {:skip, _message} = Commits.lint(dir: work, committed: committed, since: "deadbeef")
    end

    test "before looking for committed", %{tmp_dir: dir} do
      assert {:skip, _message} = Commits.lint(dir: dir, committed: "no-such-binary")
    end

    test "undescribed commits", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "")

      assert {:skip, _message} = Commits.lint(dir: dir, committed: committed)
    end
  end

  describe "lint/1 checks" do
    test "ignores root commits, which are generated scaffolding", %{
      tmp_dir: dir,
      committed: committed
    } do
      init(dir)
      commit(dir, "feat: add a thing")

      assert Commits.lint(dir: dir, committed: committed) == {:ok, 1}
    end

    test "accepts conventional commits", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "feat: add a thing")
      commit(dir, "fix(parser): handle empty input")

      assert Commits.lint(dir: dir, committed: committed) == {:ok, 2}
    end

    test "reports each failing commit", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "feat: add a thing")
      sha = commit(dir, "Added stuff.")

      assert {:error, [failure]} = Commits.lint(dir: dir, committed: committed)
      assert failure.sha == sha
      assert failure.subject == "Added stuff."
      assert failure.output != ""
    end

    for message <- [
          "feat: add a thing.",
          "feat: added a thing",
          "wip: add a thing",
          "fixup! feat: add a thing",
          "feat: add a subject line that keeps going and going and going well past the limit",
          "nope: add a thing"
        ] do
      test "rejects #{inspect(message)}", %{tmp_dir: dir, committed: committed} do
        init(dir)
        commit(dir, unquote(message))

        assert {:error, [_failure]} = Commits.lint(dir: dir, committed: committed)
      end
    end

    # committed can require capitals but not forbid them; lowercase is a
    # convention the usage rule asks for.
    test "accepts a capitalized subject", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "feat: Add a thing")

      assert Commits.lint(dir: dir, committed: committed) == {:ok, 1}
    end

    test "ignores merge commits", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "feat: add a thing")
      git(dir, ["checkout", "--quiet", "-b", "topic"])
      commit(dir, "fix: handle a case")
      git(dir, ["checkout", "--quiet", "main"])
      commit(dir, "docs: describe the thing")
      git(dir, ["merge", "--quiet", "--no-ff", "-m", "Merge branch 'topic'", "topic"])

      assert Commits.lint(dir: dir, committed: committed) == {:ok, 3}
    end

    test "only checks commits after since", %{tmp_dir: dir, committed: committed} do
      init(dir)
      old = commit(dir, "Not conventional")
      commit(dir, "feat: add a thing")

      assert Commits.lint(dir: dir, committed: committed, since: old) == {:ok, 1}
    end

    test "checks the given revisions", %{tmp_dir: dir, committed: committed} do
      init(dir)
      first = commit(dir, "Not conventional")
      commit(dir, "feat: add a thing")
      commit(dir, "fix: handle a case")

      assert Commits.lint(dir: dir, committed: committed, revs: ["#{first}..HEAD"]) == {:ok, 2}
    end

    test "uses the project's own committed.toml", %{tmp_dir: dir, committed: committed} do
      init(dir)

      File.write!(
        Path.join(dir, "committed.toml"),
        "style = \"none\"\nimperative_subject = false\nsubject_capitalized = false\n"
      )

      commit(dir, "anything goes")

      assert Commits.lint(dir: dir, committed: committed) == {:ok, 1}
    end
  end

  describe "lint/1 raises" do
    test "for an unknown since", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "feat: add a thing")

      assert_raise Commits.Error, ~r/deadbeef/, fn ->
        Commits.lint(dir: dir, committed: committed, since: "deadbeef")
      end
    end

    test "for revisions git doesn't know", %{tmp_dir: dir, committed: committed} do
      init(dir)
      commit(dir, "feat: add a thing")

      assert_raise Commits.Error, ~r/could not list the commits nope/, fn ->
        Commits.lint(dir: dir, committed: committed, revs: ["nope"])
      end
    end

    test "when committed is missing", %{tmp_dir: dir} do
      init(dir)
      commit(dir, "feat: add a thing")

      assert_raise Commits.Error, ~r/mise install/, fn ->
        Commits.lint(dir: dir, committed: "no-such-binary")
      end
    end
  end
end
