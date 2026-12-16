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
    gates: the `:ex_unit` tool in `.check.exs` runs the tests through six
    (`mix six --minimum-coverage N`), which fails the gate when coverage is
    below the project's threshold. One tool, so a retry of `mix precommit`
    after a coverage failure checks coverage again.

    The threshold is 100%. Projects that depend on Phoenix start at 30%: six
    counts a fresh Phoenix project at about 32%, and its generated code is
    mostly untested. Raise it as tests are added, in two places:

      * `test_coverage` in `mix.exs` (`threshold` and `minimum_coverage`)
      * `--minimum-coverage` of the `:ex_unit` tool in `.check.exs`

    It is safe to run again: an existing `test_coverage` setting, an existing
    `:ex_unit` tool and existing preferred envs are kept as they are. six
    needs `tool: Six` in `test_coverage`: if the project's `test_coverage`
    has none or another tool, no coverage gate is added and a notice says
    so. `.gitignore` gets `/cover/` and `/.six/` if they are missing.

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

    alias Igniter.Code.Function
    alias Igniter.Code.Keyword, as: CodeKeyword
    alias Igniter.Project.Deps
    alias Igniter.Project.MixProject
    alias Sourceror.Zipper

    @preferred_envs [:six, :"six.detail", :"six.html"]
    @ignored ["/cover/", "/.six/"]
    @ignore_comment "# Coverage output (mix test --cover, mix six)."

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
      |> add_preferred_envs()
      |> add_gate(coverage_tool(igniter), threshold)
      |> ignore_coverage_output()
    end

    defp add_gate(igniter, :missing, threshold) do
      igniter
      |> MixProject.update(:project, [:test_coverage], fn _nil ->
        {:ok, {:code, "[tool: Six, threshold: #{threshold}, minimum_coverage: #{threshold}]"}}
      end)
      |> add_gate(:six, threshold)
    end

    defp add_gate(igniter, :six, threshold) do
      command = "mix six --minimum-coverage #{threshold}"

      igniter
      |> warn_about_ex_unit(command)
      # The retry is the same command: `mix test --failed` would pass a run
      # that failed on coverage alone.
      |> Lxr.Check.add_tool({:ex_unit, command, retry: command})
    end

    defp add_gate(igniter, :other, threshold) do
      Igniter.add_notice(igniter, """
      Kept `test_coverage` in `mix.exs`, which doesn't use six, and added no
      coverage gate. To add it, set `test_coverage: [tool: Six]` and run the
      tests in `.check.exs` through six:
      `{:ex_unit, "mix six --minimum-coverage #{threshold}", retry: "mix six --minimum-coverage #{threshold}"}`.
      """)
    end

    # The tool `test_coverage` in project/0 names: :missing (no
    # `test_coverage`), :six, or :other (another tool or none, i.e. Mix's).
    defp coverage_tool(igniter) do
      zipper =
        igniter
        |> Igniter.include_existing_file("mix.exs")
        |> Map.fetch!(:rewrite)
        |> Rewrite.source!("mix.exs")
        |> Rewrite.Source.get(:quoted)
        |> Zipper.zip()

      with {:ok, project} <- Function.move_to_def(zipper, :project, 0),
           {:ok, coverage} <- CodeKeyword.get_key(project, :test_coverage) do
        case CodeKeyword.get_key(coverage, :tool) do
          {:ok, %Zipper{node: {:__aliases__, _meta, [:Six]}}} -> :six
          _other -> :other
        end
      else
        _missing -> :missing
      end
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

    # An ex_unit tool that doesn't run six is kept, so say what to change.
    defp warn_about_ex_unit(igniter, six_command) do
      case Lxr.Check.get_tool(igniter, :ex_unit) do
        :error ->
          igniter

        {:ok, tool} ->
          if runs_six?(tool), do: igniter, else: ex_unit_notice(igniter, six_command)

        :dynamic ->
          ex_unit_notice(igniter, six_command)
      end
    end

    defp runs_six?(tool) do
      command = elem(tool, 1)
      opts = if tuple_size(tool) > 2, do: elem(tool, 2), else: []

      is_binary(command) and command =~ "mix six" and
        Keyword.get(opts, :enabled, true) != false
    end

    defp ex_unit_notice(igniter, six_command) do
      Igniter.add_notice(igniter, """
      Kept the `:ex_unit` tool in `.check.exs`. Unless it runs the tests
      through six, coverage is not checked. To check it, use:
      `{:ex_unit, "#{six_command}", retry: "#{six_command}"}`.
      """)
    end

    defp ignore_coverage_output(igniter) do
      new_file = Enum.join([@ignore_comment | @ignored], "\n") <> "\n"

      Igniter.create_or_update_file(igniter, ".gitignore", new_file, fn source ->
        content = Rewrite.Source.get(source, :content)
        newline = if content =~ "\r\n", do: "\r\n", else: "\n"
        present = content |> String.split(~r/\R/) |> Enum.map(&directory/1)

        case Enum.reject(@ignored, &(directory(&1) in present)) do
          [] ->
            source

          missing ->
            addition = Enum.join([@ignore_comment | missing], newline)
            updated = String.trim_trailing(content) <> newline <> newline <> addition <> newline
            Rewrite.Source.update(source, :content, updated)
        end
      end)
    end

    # `cover`, `/cover`, `cover/` and `/cover/` all ignore the directory.
    defp directory(line), do: line |> String.trim() |> String.trim("/")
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
