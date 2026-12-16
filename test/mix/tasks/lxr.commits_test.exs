defmodule Mix.Tasks.Lxr.CommitsTest do
  # Changes the current directory and PATH.
  use ExUnit.Case, async: false

  alias Mix.Tasks.Lxr.Commits, as: Task

  @env [
    {"GIT_AUTHOR_NAME", "test"},
    {"GIT_AUTHOR_EMAIL", "test@example.com"},
    {"GIT_COMMITTER_NAME", "test"},
    {"GIT_COMMITTER_EMAIL", "test@example.com"},
    {"GIT_CONFIG_GLOBAL", "/dev/null"},
    {"GIT_CONFIG_NOSYSTEM", "1"}
  ]

  setup_all do
    # Put the real committed first on PATH: mise's shim only resolves it
    # where a mise.toml pins it.
    {path, 0} = System.cmd("mise", ["which", "committed"])
    original = System.get_env("PATH")
    System.put_env("PATH", Path.dirname(String.trim(path)) <> ":" <> original)
    on_exit(fn -> System.put_env("PATH", original) end)
  end

  setup do
    dir = Path.join(System.tmp_dir!(), "lxr-commits-task-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Mix.shell(Mix.Shell.IO)
      File.rm_rf!(dir)
    end)

    %{dir: dir}
  end

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir, env: @env, stderr_to_stdout: true)
    String.trim(out)
  end

  defp repo(dir, messages) do
    git(dir, ["init", "--quiet", "--initial-branch=main"])
    # Root commits are never checked; start like `mix igniter.new` does.
    git(dir, ["commit", "--quiet", "--allow-empty", "-m", "🔥 initial commit 🔥"])

    for message <- messages do
      git(dir, ["commit", "--quiet", "--allow-empty", "-m", message])
      git(dir, ["rev-parse", "HEAD"])
    end
  end

  defp run_in(dir, argv), do: File.cd!(dir, fn -> Task.run(argv) end)

  defp output do
    receive_all([])
  end

  defp receive_all(acc) do
    receive do
      {:mix_shell, _kind, [line]} -> receive_all([line | acc])
    after
      0 -> acc |> Enum.reverse() |> Enum.join("\n")
    end
  end

  test "passes and says how many commits it checked", %{dir: dir} do
    repo(dir, ["feat: add a thing", "fix: handle a case"])

    run_in(dir, [])

    assert output() =~ "2 commits"
  end

  test "prints why it checked nothing outside a repository", %{dir: dir} do
    run_in(dir, [])

    assert output() =~ "not a git repository"
  end

  test "fails listing the bad commit and how to fix it", %{dir: dir} do
    repo(dir, ["feat: add a thing", "Added stuff"])

    assert_raise Mix.Error, ~r/1 commit/, fn -> run_in(dir, []) end

    out = output()
    assert out =~ "Added stuff"
    assert out =~ "jj describe -r"
  end

  test "passes --since and the revisions after --", %{dir: dir} do
    [old, _good] = repo(dir, ["Not conventional", "feat: add a thing"])

    run_in(dir, ["--since", old, "--", "HEAD"])

    assert output() =~ "1 commit"
  end

  test "turns an unknown --since into a Mix error", %{dir: dir} do
    repo(dir, ["feat: add a thing"])

    assert_raise Mix.Error, ~r/deadbeef/, fn -> run_in(dir, ["--since", "deadbeef"]) end
  end

  test "its long docs include the example" do
    assert Task.Docs.long_doc() =~ Task.Docs.example()
    assert Task.Docs.long_doc() =~ Task.Docs.short_doc()
  end
end
