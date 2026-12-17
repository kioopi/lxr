defmodule Mix.Tasks.Lxr.Quality.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.quality`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Adds LXR's quality tools to the gates"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.quality"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Runs every LXR task that adds a quality tool to `mix precommit`.
    `mix lxr.install` runs it. Currently:

      * `mix lxr.add.six`: a test coverage gate
      * `mix lxr.add.docs`: the documentation gate (ex_doc, doctor and a
        credo check)
      * `mix lxr.add.sobelow`: security checks (sobelow)

    It is safe to run again; see each task for what it keeps.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Quality do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{
        group: :lxr,
        example: __MODULE__.Docs.example(),
        only: [:dev, :test],
        dep_opts: [runtime: false],
        composes: ["lxr.add.six", "lxr.add.docs", "lxr.add.sobelow"]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      igniter
      |> Igniter.compose_task("lxr.add.six", [])
      |> Igniter.compose_task("lxr.add.docs", [])
      |> Igniter.compose_task("lxr.add.sobelow", [])
    end
  end
else
  defmodule Mix.Tasks.Lxr.Quality do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.quality' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
