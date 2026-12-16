defmodule Mix.Tasks.Lxr.Install.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.install`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Sets up a project with LXR's baseline tooling"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix igniter.install lxr@github:kioopi/lxr"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Igniter runs this task when LXR is installed into a project. It is safe
    to run again on an existing project: steps that are already there are
    left as they are.

    Currently it sets up the quality gates (see `Lxr.Check`), which run on
    ex_check:

      * `mix precommit`: the full gate, before a change counts as done
      * `mix quick`: the fast gate, often during development
      * `mix ci`: same as `mix precommit`

    `mix precommit` also checks that commit messages are conventional
    commits (`mix lxr.commits`), with
    [committed](https://github.com/crate-ci/committed), which is pinned in
    the project's `mise.toml`. In a repository that already has commits,
    those are exempt: if some are not pushed yet, the check gets
    `--since <the current commit>`.

    It also sets up [usage_rules](https://hexdocs.pm/usage_rules) (see
    `Lxr.UsageRules`): `mix usage_rules.sync` writes LXR's agent rules into
    `AGENTS.md` and copies LXR's skills into `.claude/skills/`, and
    `CLAUDE.md` includes `AGENTS.md`. Rules a project's `AGENTS.md` already
    has (Phoenix writes some) are kept. Run `mix usage_rules.sync` after
    updating LXR; `mix precommit` fails while the synced files are out of
    date.

    It adds LXR's quality tools through `mix lxr.quality`. Currently that is
    a test coverage gate with [six](https://hex.pm/packages/six): 100%, or
    30% in projects that depend on Phoenix (see `mix help lxr.add.six` for
    how to raise it).

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Install do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias Igniter.Project.Deps

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{
        group: :lxr,
        example: __MODULE__.Docs.example(),
        # Added to consumer projects as a dev/test-only, non-runtime dependency.
        only: [:dev, :test],
        dep_opts: [runtime: false],
        composes: ["lxr.quality"]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      igniter
      |> Lxr.Check.setup()
      |> Lxr.Check.add_tool(commits_tool(igniter))
      |> Lxr.Mise.pin_tool("committed", Lxr.Commits.committed_version())
      |> Lxr.UsageRules.setup()
      |> Igniter.compose_task("lxr.quality", [])
      # Igniter fetches dependencies added by an installer only before
      # queued tasks, so queue the fetch itself.
      |> Igniter.add_task("deps.get")
      # Needs usage_rules and LXR fetched; runs in its own mix process.
      |> Igniter.add_task("usage_rules.sync")
      |> extract_gettext()
    end

    # A repository with unpushed history gets a starting point: commits from
    # before the project adopted LXR are never checked. New projects from
    # `mise run lxr` get none; their repository is created afterwards.
    defp commits_tool(igniter) do
      case git_head(igniter) do
        nil -> {:commits, "mix lxr.commits"}
        sha -> {:commits, "mix lxr.commits --since #{sha}"}
      end
    end

    # The project directory is the current one; tests assign another, and
    # read no repository unless they do.
    defp git_head(igniter) do
      if igniter.assigns[:test_mode?] && not Map.has_key?(igniter.assigns, :lxr_project_dir) do
        nil
      else
        Lxr.Commits.starting_point(Map.get(igniter.assigns, :lxr_project_dir, File.cwd!()))
      end
    end

    # ex_check checks that gettext's POT files are up to date. Phoenix
    # generates them out of date, so extract once.
    defp extract_gettext(igniter) do
      if Deps.has_dep?(igniter, :gettext) do
        Igniter.add_task(igniter, "gettext.extract")
      else
        igniter
      end
    end
  end
else
  defmodule Mix.Tasks.Lxr.Install do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.install' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
