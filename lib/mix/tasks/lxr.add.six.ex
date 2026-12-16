defmodule Mix.Tasks.Lxr.Add.Six.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.add.six`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Adds a test coverage gate with six"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.add.six"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Installs [six](https://hex.pm/packages/six) and adds it to the quality
    gates: `mix precommit` runs the tests with coverage (`mix test --cover
    --export-coverage default`), then six fails the gate when coverage is
    below the project's threshold.

    The threshold is 100%. Projects that depend on Phoenix start at 30%: a
    fresh Phoenix project is at about 35%, and its generated code is mostly
    untested. Raise it as tests are added, in two places:

      * `test_coverage` in `mix.exs` (`threshold` and `minimum_coverage`)
      * `--minimum-coverage` of the `:six` tool in `.check.exs`, which six
        uses when it reads the exported coverage data

    It is safe to run again: an existing `test_coverage` setting, an existing
    `:ex_unit` or `:six` tool and existing preferred envs are kept as they
    are. `.gitignore` gets `/cover/` and `/.six/` if they are missing.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Add.Six do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias Igniter.Project.Deps
    alias Igniter.Project.MixProject

    @preferred_envs [:six, :"six.detail", :"six.html"]
    @ignored ["/cover/", "/.six/"]
    @ignore_comment "# Coverage data (mix test --cover) and six's report."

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
      threshold = threshold(igniter)

      igniter
      |> Deps.add_dep({:six, "~> 0.4", only: [:dev, :test], runtime: false}, on_exists: :skip)
      |> MixProject.update(:project, [:test_coverage], fn
        nil ->
          {:ok, {:code, "[tool: Six, threshold: #{threshold}, minimum_coverage: #{threshold}]"}}

        zipper ->
          {:ok, zipper}
      end)
      |> add_preferred_envs()
      |> warn_about_ex_unit()
      |> Lxr.Check.add_tool(
        {:ex_unit, "mix test --cover --export-coverage default", retry: "mix test --failed"}
      )
      |> Lxr.Check.add_tool(
        {:six, "mix six --import-cover cover --minimum-coverage #{threshold}", deps: [:ex_unit]}
      )
      |> ignore_coverage_output()
    end

    # Decision 15: start where a fresh project is.
    defp threshold(igniter) do
      if Deps.has_dep?(igniter, :phoenix), do: 30, else: 100
    end

    defp add_preferred_envs(igniter) do
      Enum.reduce(@preferred_envs, igniter, fn task, igniter ->
        MixProject.update(igniter, :cli, [:preferred_envs, task], fn
          nil -> {:ok, {:code, :test}}
          zipper -> {:ok, zipper}
        end)
      end)
    end

    # six reads the exported coverage data; an ex_unit tool that doesn't
    # export it is kept, so say what to change.
    defp warn_about_ex_unit(igniter) do
      case ex_unit_command(igniter) do
        command when is_binary(command) ->
          if command =~ "--export-coverage" do
            igniter
          else
            Igniter.add_notice(igniter, """
            Kept the `:ex_unit` tool in `.check.exs` (#{inspect(command)}). six
            reads exported coverage data: add `--cover --export-coverage default`
            to its command.
            """)
          end

        _other ->
          igniter
      end
    end

    defp ex_unit_command(igniter) do
      if Igniter.exists?(igniter, ".check.exs") do
        igniter
        |> Igniter.include_existing_file(".check.exs")
        |> Map.fetch!(:rewrite)
        |> Rewrite.source!(".check.exs")
        |> Rewrite.Source.get(:content)
        |> Code.eval_string()
        |> elem(0)
        |> Keyword.get(:tools, [])
        |> Enum.find_value(fn tool -> elem(tool, 0) == :ex_unit && elem(tool, 1) end)
      end
    end

    defp ignore_coverage_output(igniter) do
      new_file = Enum.join([@ignore_comment | @ignored], "\n") <> "\n"

      Igniter.create_or_update_file(igniter, ".gitignore", new_file, fn source ->
        content = Rewrite.Source.get(source, :content)
        lines = String.split(content, ~r/\R/)

        case Enum.reject(@ignored, &(&1 in lines)) do
          [] ->
            source

          missing ->
            addition = Enum.join([@ignore_comment | missing], "\n")

            Rewrite.Source.update(
              source,
              :content,
              String.trim_trailing(content) <> "\n\n" <> addition <> "\n"
            )
        end
      end)
    end
  end
else
  defmodule Mix.Tasks.Lxr.Add.Six do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.add.six' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
