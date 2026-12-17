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
    `.doctor.exs` as the generated code gets documented. The `hello/0`
    that `mix new` generates gets the `@spec` it lacks, as long as it is
    unchanged.

    ## The credo check

    doctor counts `@moduledoc false` as documented, so the credo check
    `Lxr.Credo.NoModuledocFalse` forbids it. When credo is a dependency, the
    check is added to `.credo.exs` (created if missing, on top of credo's
    defaults), and LXR is recompiled: the check only compiles when credo is
    loaded. Without credo, a notice says how to get it; this task doesn't
    install credo. The `@moduledoc false` that Phoenix and `mix new --sup`
    put in `lib/<app>/application.ex` is replaced with a real moduledoc.

    ## Re-running

    It is safe to run again: an existing `docs` setting, `.doctor.exs` and
    `:ex_doc` tool in `.check.exs` are kept. If the `docs` setting has no
    `filter_modules`, a notice shows the line to add. The check is added to
    `.credo.exs` only once, and only to a `checks` map: to its `enabled`
    list if it has one (credo ignores `extra` next to `enabled`), otherwise
    to `extra`. For other shapes a notice shows the line to add.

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

    require Igniter.Code.Common
    alias Igniter.Code.Common
    alias Igniter.Code.Function
    alias Igniter.Code.List, as: CodeList
    alias Igniter.Code.Map, as: CodeMap
    alias Igniter.Code.Module
    alias Igniter.Code.Tuple, as: CodeTuple
    alias Igniter.Project.Deps
    alias Igniter.Project.MixProject
    alias Sourceror.Zipper

    @check "{Lxr.Credo.NoModuledocFalse, []}"

    @application_moduledoc ~s(@moduledoc "The OTP application: starts the supervision tree.")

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
      |> credo_check()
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
      # A `filter_modules:` key anywhere in mix.exs, e.g. in a private
      # docs/0. Comments aren't part of the AST, so they don't count.
      if Zipper.find(mix_exs(igniter), &filter_key?/1) do
        igniter
      else
        Igniter.add_notice(igniter, """
        Kept the `docs` setting in `mix.exs`. To leave modules tagged
        `@moduledoc internal: true` out of the generated docs, add:
        `#{@filter}`
        """)
      end
    end

    defp filter_key?({{:__block__, _, [:filter_modules]}, _value}), do: true
    defp filter_key?(_node), do: false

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
      |> spec_generated_hello()
    end

    # `mix new` generates `hello/0` (returning `:world`) with a doc but no
    # spec, so a fresh project would fail 100% spec coverage. Only that
    # unchanged function gets a spec.
    defp spec_generated_hello(igniter) do
      path = "lib/#{Igniter.Project.Application.app_name(igniter)}.ex"

      if Igniter.exists?(igniter, path),
        do: Igniter.update_elixir_file(igniter, path, &add_hello_spec/1),
        else: igniter
    end

    defp add_hello_spec(zipper) do
      with nil <- Zipper.find(zipper, &hello_spec?/1),
           %Zipper{} = hello <- Zipper.find(zipper, &generated_hello?/1) do
        {:ok, Common.add_code(hello, "@spec hello() :: :world", placement: :before)}
      else
        _spec_or_no_hello -> {:ok, zipper}
      end
    end

    defp hello_spec?({:@, _, [{:spec, _, [{:"::", _, [{:hello, _, _args}, _type]}]}]}), do: true
    defp hello_spec?(_node), do: false

    defp generated_hello?(
           {:def, _, [{:hello, _, args}, [{{:__block__, _, [:do]}, {:__block__, _, [:world]}}]]}
         )
         when args in [nil, []],
         do: true

    defp generated_hello?(_node), do: false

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

    # doctor counts `@moduledoc false` as documented; the credo check doesn't.
    defp credo_check(igniter) do
      igniter
      |> document_application()
      |> enable_credo_check()
    end

    # Phoenix and `mix new --sup` generate the application module with
    # `@moduledoc false`. Other modules are left for the check to report.
    defp document_application(igniter) do
      path = "lib/#{Igniter.Project.Application.app_name(igniter)}/application.ex"

      if Igniter.exists?(igniter, path),
        do: Igniter.update_elixir_file(igniter, path, &replace_moduledoc_false/1),
        else: igniter
    end

    # Only the application module's own moduledoc, not a nested module's.
    defp replace_moduledoc_false(zipper) do
      with {:ok, module} <- Module.move_to_defmodule(zipper),
           {:ok, body} <- Common.move_to_do_block(module),
           {:ok, found} <- Common.move_right(body, &moduledoc_false?(&1.node)) do
        {:ok, Common.replace_code(found, @application_moduledoc)}
      else
        _none -> {:ok, zipper}
      end
    end

    defp moduledoc_false?({:@, _, [{:moduledoc, _, [{:__block__, _, [false]}]}]}), do: true
    defp moduledoc_false?(_node), do: false

    defp enable_credo_check(igniter) do
      if Deps.has_dep?(igniter, :credo) do
        igniter
        |> add_check_to_credo_exs()
        # The check only compiles when credo is loaded: an LXR compiled
        # before credo was added lacks it, and credo skips it as undefined.
        |> Igniter.add_task("deps.compile", ["lxr", "--force"])
      else
        Igniter.add_notice(igniter, """
        credo is not a dependency, so the credo check that forbids
        `@moduledoc false` (Lxr.Credo.NoModuledocFalse) is not enabled.
        doctor counts such modules as documented. Install credo (the
        credo/vibe_kit setup), then run `mix lxr.add.docs` again.
        """)
      end
    end

    defp add_check_to_credo_exs(igniter) do
      if Igniter.exists?(igniter, ".credo.exs") do
        add_to_credo_exs(igniter)
      else
        Igniter.create_new_file(igniter, ".credo.exs", """
        # credo's default checks, plus LXR's.
        %{
          configs: [
            %{
              name: "default",
              checks: %{
                extra: [
                  # doctor counts `@moduledoc false` as documented.
                  #{@check}
                ]
              }
            }
          ]
        }
        """)
      end
    end

    defp add_to_credo_exs(igniter) do
      zipper = igniter |> source(".credo.exs") |> Zipper.zip()

      cond do
        Zipper.find(zipper, &check_alias?/1) ->
          igniter

        match?({:ok, _checks}, checks_map(zipper)) ->
          Igniter.update_elixir_file(igniter, ".credo.exs", &add_extra_check/1)

        true ->
          Igniter.add_notice(igniter, """
          Kept `.credo.exs`, whose checks aren't a map LXR can extend. To
          forbid `@moduledoc false`, add this to its checks:
          `#{@check}`
          """)
      end
    end

    # credo ignores `extra:` next to `enabled:` (the shape `mix credo
    # gen.config` writes), so the check joins `enabled` when there is one.
    defp add_extra_check(zipper) do
      check = Sourceror.parse_string!(@check)
      {:ok, checks} = checks_map(zipper)

      case map_value(checks, :enabled) do
        {:ok, enabled} ->
          CodeList.append_to_list(enabled, check)

        :error ->
          CodeMap.set_map_key(checks, :extra, [check], &CodeList.append_to_list(&1, check))
      end
    end

    defp check_alias?({:__aliases__, _, [:Lxr, :Credo, :NoModuledocFalse]}), do: true
    defp check_alias?(_node), do: false

    # The `checks` map of the config credo uses by default (named
    # "default", or else the first one) in `.credo.exs`, if LXR can
    # extend it: a map literal whose `enabled`, if present, is a list literal.
    defp checks_map(zipper) do
      with {:ok, configs} <- map_value(zipper, :configs),
           {:ok, config} <- default_config(configs),
           {:ok, checks} <- map_value(config, :checks),
           true <- Common.node_matches_pattern?(checks, {:%{}, _, _}),
           true <- enabled_list?(checks) do
        {:ok, checks}
      else
        _other -> :error
      end
    end

    defp default_config(configs) do
      with :error <- CodeList.move_to_list_item(configs, &default_name?/1) do
        CodeList.move_to_list_item(configs, fn _item -> true end)
      end
    end

    defp default_name?(config) do
      match?({:ok, %Zipper{node: {:__block__, _, ["default"]}}}, map_value(config, :name))
    end

    defp enabled_list?(checks) do
      case map_value(checks, :enabled) do
        {:ok, enabled} -> CodeList.list?(enabled)
        :error -> true
      end
    end

    defp map_value(zipper, key) do
      with true <- Common.node_matches_pattern?(zipper, {:%{}, _, _}),
           %Zipper{} = first <- Zipper.down(zipper),
           {:ok, pair} <- Common.move_right(first, &key?(&1, key)) do
        CodeTuple.tuple_elem(pair, 1)
      else
        _other -> :error
      end
    end

    defp key?(item, key) do
      CodeTuple.tuple?(item) and
        match?({:ok, %Zipper{node: {:__block__, _, [^key]}}}, CodeTuple.tuple_elem(item, 0))
    end

    defp source(igniter, path) do
      igniter
      |> Igniter.include_existing_file(path)
      |> Map.fetch!(:rewrite)
      |> Rewrite.source!(path)
      |> Rewrite.Source.get(:quoted)
    end

    defp mix_exs(igniter) do
      igniter
      |> Igniter.include_existing_file("mix.exs")
      |> Map.fetch!(:rewrite)
      |> Rewrite.source!("mix.exs")
      |> Rewrite.Source.get(:quoted)
      |> Sourceror.Zipper.zip()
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
