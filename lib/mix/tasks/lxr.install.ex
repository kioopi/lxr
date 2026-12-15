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

    Currently it adds the baseline `precommit` alias (see `Lxr.Precommit`):

      * `compile --warnings-as-errors`
      * `format --check-formatted`
      * `test`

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
      |> Lxr.Precommit.add_step("compile --warnings-as-errors")
      |> Lxr.Precommit.add_step("format --check-formatted")
      |> Lxr.Precommit.add_step("test")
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
