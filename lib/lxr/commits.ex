defmodule Lxr.Commits do
  @moduledoc """
  Checks that commit messages are [conventional commits](https://www.conventionalcommits.org/).

  The rules live in one place, LXR's `priv/committed.toml`, and are checked
  with [committed](https://github.com/crate-ci/committed). A project that
  needs different rules puts its own `committed.toml` in its root.

  `lint/1` picks the commits to check (by default those on no remote yet),
  leaves out merge commits and commits without a description, and runs
  committed on each. `mix lxr.commits` is its command line.
  """

  defmodule Error do
    @moduledoc "Raised when the commits can't be checked, e.g. committed is missing."
    defexception [:message]
  end

  @committed_version "1.1.12"

  @default_config Path.expand("../../priv/committed.toml", __DIR__)
  @external_resource @default_config

  @default_revs ["HEAD", "--not", "--remotes"]

  @typedoc "A commit whose message breaks the rules, with committed's explanation."
  @type failure :: %{sha: String.t(), subject: String.t(), output: String.t()}

  @typedoc "Options for `lint/1`."
  @type option ::
          {:dir, Path.t()}
          | {:revs, [String.t()]}
          | {:since, String.t() | nil}
          | {:committed, String.t()}

  @doc "The committed version LXR projects pin in their `mise.toml`."
  @spec committed_version() :: String.t()
  def committed_version, do: @committed_version

  @doc "The absolute path of LXR's rules, `priv/committed.toml`."
  @spec default_config() :: Path.t()
  def default_config, do: @default_config

  @doc """
  The rules for the project in `dir`: its own `committed.toml` if it has
  one, otherwise LXR's.
  """
  @spec config(Path.t()) :: Path.t()
  def config(dir) do
    own = Path.join(dir, "committed.toml")
    if File.exists?(own), do: own, else: default_config()
  end

  @doc """
  The full sha of `HEAD`, if `dir` is the top level of a git repository
  that has commits. `nil` otherwise, including when `dir` is only a
  directory inside some other repository.
  """
  @spec head(Path.t()) :: String.t() | nil
  def head(dir) do
    with {:ok, top} <- git(dir, ["rev-parse", "--show-toplevel"]),
         true <- Path.expand(top) == Path.expand(dir),
         {:ok, sha} <- git(dir, ["rev-parse", "--verify", "--quiet", "HEAD"]) do
      sha
    else
      _no_head -> nil
    end
  end

  @doc """
  Checks the commit messages of a repository.

  Options:

    * `:dir`: the repository (default: the current directory)
    * `:revs`: `git rev-list` arguments selecting the commits (default:
      `HEAD --not --remotes`, the commits on no remote yet)
    * `:since`: a commit; it and its ancestors are never checked
    * `:committed`: the committed executable (default: `"committed"`)

  Merge commits and commits without a description are never checked.
  Returns `{:skip, reason}` when there is nothing to check (no repository,
  no commits), `{:ok, count}` when every checked commit follows the rules,
  and `{:error, failures}` otherwise. Raises `Lxr.Commits.Error` when
  `:since` is unknown, the revisions are invalid or committed is missing.
  """
  @spec lint([option()]) :: {:ok, non_neg_integer()} | {:skip, String.t()} | {:error, [failure()]}
  def lint(opts \\ []) do
    dir = Keyword.get(opts, :dir, File.cwd!())

    with :ok <- check_repository(dir),
         [_ | _] = commits <- commits(dir, opts) do
      committed = find_committed(Keyword.get(opts, :committed, "committed"))
      config = config(dir)

      case Enum.flat_map(commits, &check(&1, committed, config, dir)) do
        [] -> {:ok, length(commits)}
        failures -> {:error, failures}
      end
    else
      {:skip, reason} -> {:skip, reason}
      [] -> {:skip, "no commits to check"}
    end
  end

  defp check_repository(dir) do
    cond do
      match?({:error, _}, git(dir, ["rev-parse", "--git-dir"])) ->
        {:skip, "not a git repository"}

      match?({:error, _}, git(dir, ["rev-parse", "--verify", "--quiet", "HEAD"])) ->
        {:skip, "the repository has no commits yet"}

      true ->
        :ok
    end
  end

  defp commits(dir, opts) do
    # `^since` goes first: a `--not` among the revisions would invert it.
    exclude = since(dir, opts[:since])
    revs = Keyword.get(opts, :revs, [])
    revs = if revs == [], do: @default_revs, else: revs
    format = "--format=%H%x1f%s%x1f%B%x1e"

    case git(dir, ["log", "--no-merges", format | exclude ++ revs]) do
      {:ok, out} -> parse(out)
      {:error, out} -> raise Error, "could not list the commits #{Enum.join(revs, " ")}: #{out}"
    end
  end

  defp since(_dir, nil), do: []

  defp since(dir, rev) do
    case git(dir, ["rev-parse", "--verify", "--quiet", rev <> "^{commit}"]) do
      {:ok, sha} ->
        ["^" <> sha]

      {:error, _out} ->
        raise Error,
              "unknown commit #{rev} (--since); was it rewritten? Update the starting point"
    end
  end

  defp parse(out) do
    out
    |> String.split("\x1e")
    |> Enum.map(&String.trim_leading/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&String.split(&1, "\x1f", parts: 3))
    |> Enum.reject(fn [_sha, _subject, body] -> String.trim(body) == "" end)
    |> Enum.map(fn [sha, subject, _body] -> %{sha: sha, subject: subject} end)
  end

  defp find_committed(name) do
    System.find_executable(name) ||
      raise Error,
            "#{name} is not installed; run `mise install` (LXR projects pin it in mise.toml)"
  end

  defp check(commit, committed, config, dir) do
    case System.cmd(committed, ["--config", config, commit.sha], cd: dir, stderr_to_stdout: true) do
      {_out, 0} -> []
      {out, _status} -> [Map.put(commit, :output, String.trim(out))]
    end
  end

  defp git(dir, args) do
    case System.cmd("git", args, cd: dir, stderr_to_stdout: true) do
      {out, 0} -> {:ok, String.trim(out)}
      {out, _status} -> {:error, String.trim(out)}
    end
  end
end
