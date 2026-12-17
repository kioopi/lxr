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

    ## doctor

    Installs [doctor](https://hex.pm/packages/doctor), which ex_check runs
    in the gates, and writes `.doctor.exs`. Doc, moduledoc and spec coverage
    must be 100%. Projects that depend on Phoenix start with low floors
    (45% doc, 60% moduledoc, 5% spec coverage overall, no per-module
    minimum), just under a fresh Phoenix project; raise them in
    `.doctor.exs` as the generated code gets documented.

    ## Re-running

    It is safe to run again: an existing `docs` setting, `.doctor.exs` and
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
      igniter
      |> ex_doc()
      |> doctor()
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

    defp doctor(igniter) do
      igniter
      |> Deps.add_dep({:doctor, "~> 0.23", only: [:dev, :test], runtime: false},
        on_exists: :skip
      )
      |> create_unless_exists(".doctor.exs", doctor_config(igniter))
    end

    # `create_new_file/4` with `on_exists: :skip` still overwrites a file that
    # exists on disk but wasn't read into the igniter yet.
    defp create_unless_exists(igniter, path, content) do
      if Igniter.exists?(igniter, path),
        do: igniter,
        else: Igniter.create_new_file(igniter, path, content)
    end

    # Decision 15: start where a fresh project is. A fresh Phoenix project is
    # at 50% doc, 64% moduledoc and 10% spec coverage, with several generated
    # modules at 0%.
    defp doctor_config(igniter) do
      if Deps.has_dep?(igniter, :phoenix) do
        doctor_config(
          {45, 60, 5, 0, 0},
          """
          # Low floors just under a fresh Phoenix project, whose generated code
          # is only partly documented. Raise them as that code gets documented
          # or replaced.
          """
        )
      else
        doctor_config({100, 100, 100, 100, 100}, "")
      end
    end

    defp doctor_config({doc, moduledoc, spec, module_doc, module_spec}, comment) do
      """
      # Doctor checks documentation coverage as part of `mix precommit`.
      # Every module needs a moduledoc and every public function a doc.
      #{comment}%Doctor.Config{
        ignore_modules: [],
        ignore_paths: [],
        min_module_doc_coverage: #{module_doc},
        min_module_spec_coverage: #{module_spec},
        min_overall_doc_coverage: #{doc},
        min_overall_moduledoc_coverage: #{moduledoc},
        min_overall_spec_coverage: #{spec},
        exception_moduledoc_required: true,
        raise: true,
        reporter: Doctor.Reporters.Full,
        struct_type_spec_required: true,
        umbrella: false
      }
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
