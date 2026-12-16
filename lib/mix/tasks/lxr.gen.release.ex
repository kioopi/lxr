defmodule Mix.Tasks.Lxr.Gen.Release.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.gen.release`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Adds LXR's release task (mise run release) to a project"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.gen.release"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    For libraries: projects opt in by running this task, `mix lxr.install`
    doesn't. It adds a `release` task to the project's `mise.toml` that
    runs LXR's shared release script, `deps/lxr/priv/release`, and pins
    [git-cliff](https://git-cliff.org) there. It is safe to run again.

    Releasing then works like this:

    ```sh
    mise run release 0.2.0 --dry-run   # check the history, print the changelog section
    mise run release 0.2.0             # bump, changelog, mix ci, tag, push
    ```

    The release:

      * bumps the version in `mix.exs` (`@version` or an inline
        `version:`) and regenerates the whole `CHANGELOG.md` from the commit
        history (LXR's `priv/cliff.toml`, or the project's own `cliff.toml`). A hand-written changelog is
        replaced.
      * covers the whole history if the project has no `v*` tag yet. That
        first release may be the version `mix.exs` already has.
      * runs the project's `release:check` mise task, if there is one,
        before `mix ci`.
      * prints the Hex publishing steps if `mix.exs` has a `package:` entry.

    The task needs LXR in `deps/`, i.e. a git or Hex dependency. With a
    `path:` dependency there is no `deps/lxr`, and `mise run release` fails.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Gen.Release do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias Igniter.Project.Deps

    @task_body """
    description = "Cut a release: bump the version, update CHANGELOG.md, run the gate, tag and push"
    file = "deps/lxr/priv/release"
    """

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{group: :lxr, example: __MODULE__.Docs.example()}
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      igniter
      |> Lxr.Mise.pin_tool("git-cliff", Lxr.Release.git_cliff_version())
      |> add_release_task()
      |> warn_about_changelog()
      |> warn_about_path_dep()
      |> Igniter.add_notice("""
      Release with `mise run release <version> --dry-run` first: it checks the
      history and prints the changelog section. Then `mise run release <version>`.
      """)
    end

    defp add_release_task(igniter) do
      if Lxr.Mise.has_task?(igniter, "release") do
        Igniter.add_notice(igniter, """
        mise.toml already has a release task; left it as it is. LXR's release
        script is deps/lxr/priv/release.
        """)
      else
        Lxr.Mise.add_task(igniter, "release", @task_body)
      end
    end

    defp warn_about_changelog(igniter) do
      if Igniter.exists?(igniter, "CHANGELOG.md") do
        Igniter.add_notice(igniter, """
        Every release regenerates CHANGELOG.md from the commit history, so
        anything written there by hand is replaced.
        """)
      else
        igniter
      end
    end

    defp warn_about_path_dep(igniter) do
      case Deps.get_dep(igniter, :lxr) do
        {:ok, declaration} when is_binary(declaration) ->
          if declaration =~ "path:" do
            Igniter.add_notice(igniter, """
            LXR is a path dependency, so there is no deps/lxr/priv/release and
            `mise run release` won't work. Releases need LXR as a git or Hex
            dependency.
            """)
          else
            igniter
          end

        _ ->
          igniter
      end
    end
  end
else
  defmodule Mix.Tasks.Lxr.Gen.Release do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.gen.release' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
