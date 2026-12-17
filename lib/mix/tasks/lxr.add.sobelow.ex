defmodule Mix.Tasks.Lxr.Add.Sobelow.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.add.sobelow`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Adds sobelow's security checks to the gates"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.add.sobelow"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Installs [sobelow](https://hex.pm/packages/sobelow), a static security
    analysis for Elixir and Phoenix, and runs it in the quality gates as
    `mix sobelow --exit --skip --private`:

      * `--exit`: every finding fails the gate, whatever its confidence.
      * `--skip`: a finding is accepted with a `# sobelow_skip ["<Check>"]`
        comment above the function (or router pipeline), next to a comment
        saying why it is safe. There is no project-wide ignore list.
      * `--private`: no check for a newer sobelow version, so the gate
        doesn't need the network.

    In a Phoenix app sobelow checks the router (CSRF, security headers,
    Content-Security-Policy), templates (XSS), redirects and config
    secrets. Everywhere it checks for code execution, `String.to_atom`,
    `System.cmd`, path traversal and SQL injection.

    ## Projects without Phoenix

    `.sobelow-conf` sets `router: :none`, so sobelow doesn't warn that it
    can't find a router.

    ## Re-running

    It is safe to run again: an existing sobelow dependency, `:sobelow`
    tool in `.check.exs` and `.sobelow-conf` are kept.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Add.Sobelow do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias Igniter.Project.Deps

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{
        group: :lxr,
        example: __MODULE__.Docs.example(),
        only: [:dev, :test],
        dep_opts: [runtime: false]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      igniter
      |> Deps.add_dep({:sobelow, "~> 0.20", only: [:dev, :test], runtime: false},
        on_exists: :skip
      )
      |> Lxr.Check.add_tool({:sobelow, "mix sobelow --exit --skip --private"})
      |> configure()
    end

    defp configure(igniter) do
      if Deps.has_dep?(igniter, :phoenix),
        do: igniter,
        else: create_unless_exists(igniter, ".sobelow-conf", "[router: :none]\n")
    end

    # `create_new_file/4` with `on_exists: :skip` still overwrites a file that
    # exists on disk but wasn't read into the igniter yet.
    defp create_unless_exists(igniter, path, content) do
      if Igniter.exists?(igniter, path),
        do: igniter,
        else: Igniter.create_new_file(igniter, path, content)
    end
  end
else
  defmodule Mix.Tasks.Lxr.Add.Sobelow do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.add.sobelow' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
