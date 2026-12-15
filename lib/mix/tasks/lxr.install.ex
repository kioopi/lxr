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
        dep_opts: [runtime: false]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      igniter
      |> Lxr.Check.setup()
      # Igniter fetches dependencies added by an installer only before
      # queued tasks, so queue the fetch itself.
      |> Igniter.add_task("deps.get")
      |> extract_gettext()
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
