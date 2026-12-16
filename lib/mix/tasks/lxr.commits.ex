defmodule Mix.Tasks.Lxr.Commits.Docs do
  @moduledoc "Documentation strings for `mix lxr.commits`."

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Checks that commit messages are conventional commits"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.commits --since v0.1.0 -- origin/main..HEAD"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Checks commit messages with [committed](https://github.com/crate-ci/committed)
    against LXR's rules (`priv/committed.toml` in LXR), or the project's own
    `committed.toml` if it has one. `mix precommit` runs it, and so does
    `jj push` before it pushes.

    By default it checks the commits on no remote yet (`HEAD --not
    --remotes`). Arguments after `--` select other commits, as for
    `git rev-list`. Merge commits and commits without a description are
    never checked. With no repository or no commits it checks nothing and
    succeeds.

    ## Options

      * `--since <commit>`: never check this commit or its ancestors. Used
        for history from before a project adopted the rules.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

defmodule Mix.Tasks.Lxr.Commits do
  @shortdoc "#{__MODULE__.Docs.short_doc()}"

  @moduledoc __MODULE__.Docs.long_doc()

  use Mix.Task

  @impl Mix.Task
  def run(argv) do
    {opts, revs} = OptionParser.parse!(argv, strict: [since: :string])

    try do
      Lxr.Commits.lint(revs: revs, since: opts[:since])
    rescue
      e in Lxr.Commits.Error -> Mix.raise(e.message)
    end
    |> report()
  end

  defp report({:skip, reason}),
    do: Mix.shell().info("Commit messages: nothing to check (#{reason}).")

  defp report({:ok, count}),
    do: Mix.shell().info("Commit messages: #{commits(count)} checked, all conventional.")

  defp report({:error, failures}) do
    for failure <- failures do
      Mix.shell().error(
        "#{String.slice(failure.sha, 0, 12)} #{failure.subject}\n  #{failure.output}"
      )
    end

    Mix.shell().info("""
    Reword a commit with `jj describe -r <change>` (git: `git commit --amend`
    or `git rebase -i`). The rules are LXR's conventional commits; see its
    usage-rules.md.
    """)

    Mix.raise("#{commits(length(failures))} with a message that breaks the rules")
  end

  defp commits(1), do: "1 commit"
  defp commits(count), do: "#{count} commits"
end
