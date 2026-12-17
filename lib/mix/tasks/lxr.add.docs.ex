defmodule Mix.Tasks.Lxr.Add.Docs.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.add.docs`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Adds the documentation gate: ex_doc, doctor and a credo check"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.add.docs"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Every module has a moduledoc and every public function has a doc, and
    the docs build without warnings. This applies to apps too: their docs
    are built and read internally even if they are never published.

    ## ex_doc

    Installs [ex_doc](https://hex.pm/packages/ex_doc) and runs
    `mix docs --warnings-as-errors` in the quality gates. `mix.exs` gets a
    `docs/0` with `README.md` as the main page and a `filter_modules` that
    leaves out modules tagged `@moduledoc internal: true`. Those modules
    keep their docs for `h/1` in IEx, but public docs must not reference
    them, or the docs build fails.

    ## Re-running

    It is safe to run again: an existing `docs` setting and an existing
    `:ex_doc` tool in `.check.exs` are kept. If the `docs` setting has no
    `filter_modules`, a notice shows the line to add.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Add.Docs do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias Igniter.Code.Common
    alias Igniter.Code.Function
    alias Igniter.Code.Module
    alias Igniter.Project.Deps
    alias Igniter.Project.MixProject

    @filter "filter_modules: fn _module, meta -> not Map.get(meta, :internal, false) end"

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
      ex_doc(igniter)
    end

    defp ex_doc(igniter) do
      igniter
      |> Deps.add_dep({:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false},
        on_exists: :skip
      )
      |> Lxr.Check.add_tool({:ex_doc, "mix docs --warnings-as-errors"})
      |> add_docs_config()
    end

    defp add_docs_config(igniter) do
      if docs_key?(igniter) do
        filter_notice(igniter)
      else
        igniter
        |> MixProject.update(:project, [:docs], fn nil -> {:ok, {:code, "docs()"}} end)
        |> add_docs_function()
      end
    end

    defp docs_key?(igniter) do
      with {:ok, project} <- Function.move_to_def(mix_exs(igniter), :project, 0),
           {:ok, _docs} <- Igniter.Code.Keyword.get_key(project, :docs) do
        true
      else
        _missing -> false
      end
    end

    defp filter_notice(igniter) do
      source = igniter |> Igniter.include_existing_file("mix.exs") |> mix_exs_content()

      if source =~ "filter_modules" do
        igniter
      else
        Igniter.add_notice(igniter, """
        Kept the `docs` setting in `mix.exs`. To leave modules tagged
        `@moduledoc internal: true` out of the generated docs, add:
        `#{@filter}`
        """)
      end
    end

    defp add_docs_function(igniter) do
      code = docs_function(igniter)

      Igniter.update_elixir_file(igniter, "mix.exs", fn zipper ->
        with {:ok, zipper} <- Module.move_to_defmodule(zipper),
             {:ok, zipper} <- Common.move_to_do_block(zipper) do
          {:ok, add_unless_defined(zipper, code)}
        end
      end)
    end

    # A project may already have a private docs/0 without the `docs` key.
    defp add_unless_defined(zipper, code) do
      case Function.move_to_defp(zipper, :docs, 0) do
        {:ok, _existing} -> zipper
        :error -> Common.add_code(zipper, code)
      end
    end

    defp docs_function(igniter) do
      extras = Enum.filter(["README.md", "CHANGELOG.md"], &Igniter.exists?(igniter, &1))

      pages =
        if "README.md" in extras,
          do: ~s(main: "readme",\nextras: #{inspect(extras)},\n),
          else: ""

      """
      defp docs do
        [
          #{pages}# Modules tagged `@moduledoc internal: true` keep their docs for IEx
          # but are left out of the generated docs.
          #{@filter}
        ]
      end
      """
    end

    defp mix_exs(igniter) do
      igniter
      |> Igniter.include_existing_file("mix.exs")
      |> Map.fetch!(:rewrite)
      |> Rewrite.source!("mix.exs")
      |> Rewrite.Source.get(:quoted)
      |> Sourceror.Zipper.zip()
    end

    defp mix_exs_content(igniter) do
      igniter.rewrite |> Rewrite.source!("mix.exs") |> Rewrite.Source.get(:content)
    end
  end
else
  defmodule Mix.Tasks.Lxr.Add.Docs do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.add.docs' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
