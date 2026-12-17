defmodule Mix.Tasks.Lxr.Add.DocsTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Code.Common
  alias Igniter.Code.Module
  alias Igniter.Project.Deps
  alias Igniter.Project.MixProject
  alias Mix.Tasks.Lxr.Add.Docs

  @filter "filter_modules: fn _module, meta -> not Map.get(meta, :internal, false) end"

  defp add_docs(igniter), do: Igniter.compose_task(igniter, "lxr.add.docs", [])

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  defp tools(igniter) do
    {config, _binding} = Code.eval_string(content(igniter, ".check.exs"))
    Keyword.fetch!(config, :tools)
  end

  describe "ex_doc" do
    test "it adds ex_doc as a dev/test-only dependency" do
      igniter = add_docs(test_project())

      assert Deps.get_dep(igniter, :ex_doc) ==
               {:ok, ~s({:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false})}
    end

    test "it builds the docs with warnings as errors" do
      assert {:ex_doc, "mix docs --warnings-as-errors"} in tools(add_docs(test_project()))
    end

    test "it keeps an existing ex_doc tool" do
      igniter =
        test_project(files: %{".check.exs" => ~s([tools: [{:ex_doc, "mix docs"}]])})
        |> add_docs()

      assert {:ex_doc, "mix docs"} in tools(igniter)
      refute {:ex_doc, "mix docs --warnings-as-errors"} in tools(igniter)
    end

    test "it adds docs/0 with the internal-module filter" do
      mix_exs = content(add_docs(test_project()), "mix.exs")

      assert mix_exs =~ "docs: docs()"
      assert mix_exs =~ "defp docs do"
      assert mix_exs =~ ~s(main: "readme")
      assert mix_exs =~ ~s(extras: ["README.md"])
      assert mix_exs =~ @filter
    end

    test "it adds CHANGELOG.md to the extras when it exists" do
      igniter = test_project(files: %{"CHANGELOG.md" => "# Changelog\n"}) |> add_docs()

      assert content(igniter, "mix.exs") =~ ~s(extras: ["README.md", "CHANGELOG.md"])
    end

    test "it leaves out main and extras without a README" do
      mix_exs =
        test_project()
        |> Igniter.rm("README.md")
        |> apply_igniter!()
        |> add_docs()
        |> content("mix.exs")

      assert mix_exs =~ @filter
      refute mix_exs =~ "main:"
      refute mix_exs =~ "extras:"
    end

    test "it keeps an existing docs key and says how to filter internal modules" do
      igniter =
        test_project()
        |> MixProject.update(:project, [:docs], fn _ -> {:ok, {:code, ~s([main: "Foo"])}} end)
        |> apply_igniter!()
        |> add_docs()

      mix_exs = content(igniter, "mix.exs")
      assert mix_exs =~ ~s(docs: [main: "Foo"])
      refute mix_exs =~ "defp docs"
      assert Enum.any?(igniter.notices, &(&1 =~ "filter_modules"))
    end

    test "it keeps an existing private docs/0 and only adds the key" do
      mix_exs =
        test_project()
        |> Igniter.update_elixir_file("mix.exs", fn zipper ->
          {:ok, zipper} = Module.move_to_defmodule(zipper)
          {:ok, zipper} = Common.move_to_do_block(zipper)
          {:ok, Common.add_code(zipper, ~s(defp docs, do: [main: "Mine"]))}
        end)
        |> apply_igniter!()
        |> add_docs()
        |> content("mix.exs")

      assert mix_exs =~ "docs: docs()"
      assert mix_exs =~ ~s(defp docs, do: [main: "Mine"])
      refute mix_exs =~ "defp docs do"
    end

    test "a comment mentioning filter_modules doesn't count as a filter" do
      igniter =
        test_project()
        |> MixProject.update(:project, [:docs], fn _ -> {:ok, {:code, ~s([main: "Foo"])}} end)
        |> apply_igniter!()
        |> Igniter.update_elixir_file("mix.exs", fn zipper ->
          {:ok, zipper} = Module.move_to_defmodule(zipper)
          {:ok, zipper} = Common.move_to_do_block(zipper)
          {:ok, Common.add_code(zipper, "# TODO: add filter_modules\ndefp unused, do: :ok")}
        end)
        |> apply_igniter!()
        |> add_docs()

      assert Enum.any?(igniter.notices, &(&1 =~ "filter_modules"))
    end

    test "it finds a filter in a private docs/0" do
      igniter =
        test_project()
        |> MixProject.update(:project, [:docs], fn _ -> {:ok, {:code, "docs()"}} end)
        |> Igniter.update_elixir_file("mix.exs", fn zipper ->
          {:ok, zipper} = Module.move_to_defmodule(zipper)
          {:ok, zipper} = Common.move_to_do_block(zipper)
          {:ok, Common.add_code(zipper, "defp docs, do: [filter_modules: ~r/Test/]")}
        end)
        |> apply_igniter!()
        |> add_docs()

      refute Enum.any?(igniter.notices, &(&1 =~ "filter_modules"))
    end

    test "it says nothing about an existing docs key that filters modules" do
      igniter =
        test_project()
        |> MixProject.update(:project, [:docs], fn _ ->
          {:ok, {:code, "[filter_modules: fn _m, _meta -> true end]"}}
        end)
        |> apply_igniter!()
        |> add_docs()

      refute Enum.any?(igniter.notices, &(&1 =~ "filter_modules"))
    end
  end

  describe "doctor" do
    # The keyword list inside `%Doctor.Config{...}`, read without evaluating
    # it (doctor isn't loaded here).
    defp doctor_config(igniter) do
      {:%, _, [_struct, {:%{}, _, fields}]} =
        igniter |> content(".doctor.exs") |> Code.string_to_quoted!()

      fields
    end

    defp phoenix_project do
      test_project() |> Deps.add_dep({:phoenix, "~> 1.8"}) |> apply_igniter!()
    end

    test "it adds doctor as a dev/test-only dependency" do
      assert Deps.get_dep(add_docs(test_project()), :doctor) ==
               {:ok, ~s({:doctor, "~> 0.23", only: [:dev, :test], runtime: false})}
    end

    test "it requires full doc and spec coverage without Phoenix" do
      config = doctor_config(add_docs(test_project()))

      for key <- [
            :min_module_doc_coverage,
            :min_module_spec_coverage,
            :min_overall_doc_coverage,
            :min_overall_moduledoc_coverage,
            :min_overall_spec_coverage
          ] do
        assert config[key] == 100, "#{key} is #{inspect(config[key])}"
      end

      assert config[:raise] == true
      assert config[:exception_moduledoc_required] == true
      assert config[:struct_type_spec_required] == true
    end

    test "it sets low floors with Phoenix" do
      igniter = add_docs(phoenix_project())
      config = doctor_config(igniter)

      assert config[:min_overall_doc_coverage] == 45
      assert config[:min_overall_moduledoc_coverage] == 60
      assert config[:min_overall_spec_coverage] == 5
      assert config[:min_module_doc_coverage] == 0
      assert config[:min_module_spec_coverage] == 0
      assert config[:raise] == true
      assert content(igniter, ".doctor.exs") =~ "Raise"
    end

    for project <- [:test_project, :phoenix_project] do
      test "it keeps an existing .doctor.exs (#{project})" do
        existing = "%Doctor.Config{min_overall_doc_coverage: 80}\n"

        unquote(project)()
        |> Igniter.create_new_file(".doctor.exs", existing)
        |> apply_igniter!()
        |> add_docs()
        |> assert_unchanged(".doctor.exs")
      end
    end

    # `mix new` generates hello/0 without a spec, so a fresh project would
    # fail 100% spec coverage.
    test "it adds a spec to the generated hello/0" do
      lib = content(add_docs(test_project()), "lib/test.ex")

      assert lib =~ "@spec hello() :: :world\n  def hello do"
    end

    test "it adds the spec when hello/0 is the only expression in the module" do
      lib = "defmodule Test do\n  def hello do\n    :world\n  end\nend\n"

      igniter = test_project(files: %{"lib/test.ex" => lib}) |> add_docs()

      assert content(igniter, "lib/test.ex") =~ "@spec hello() :: :world\n  def hello do"
    end

    test "it keeps a hello/0 that has a spec" do
      lib =
        "defmodule Test do\n  @moduledoc \"Test.\"\n\n  @doc \"Hi.\"\n  @spec hello() :: atom()\n  def hello do\n    :world\n  end\nend\n"

      test_project(files: %{"lib/test.ex" => lib})
      |> add_docs()
      |> assert_unchanged("lib/test.ex")
    end

    test "it leaves a changed hello/0 alone" do
      lib =
        "defmodule Test do\n  @moduledoc \"Test.\"\n\n  @doc \"Hi.\"\n  def hello do\n    :mars\n  end\nend\n"

      test_project(files: %{"lib/test.ex" => lib})
      |> add_docs()
      |> assert_unchanged("lib/test.ex")
    end

    test "it does nothing without the generated module" do
      test_project()
      |> Igniter.rm("lib/test.ex")
      |> apply_igniter!()
      |> add_docs()
      |> refute_creates("lib/test.ex")
    end

    test "it adds no doctor tool to .check.exs" do
      names = add_docs(test_project()) |> tools() |> Enum.map(&elem(&1, 0))

      refute :doctor in names
    end
  end

  describe "the credo check" do
    @check "{Lxr.Credo.NoModuledocFalse, []}"

    @application """
    defmodule Test.Application do
      @moduledoc false

      use Application

      @impl true
      def start(_type, _args) do
        Supervisor.start_link([], strategy: :one_for_one, name: Test.Supervisor)
      end
    end
    """

    defp credo_project(files \\ %{}) do
      test_project(files: files) |> Deps.add_dep({:credo, "~> 1.7"}) |> apply_igniter!()
    end

    defp credo_checks(igniter) do
      {%{configs: [config | _rest]}, _binding} = Code.eval_string(content(igniter, ".credo.exs"))
      config.checks
    end

    test "it replaces @moduledoc false in the application module" do
      app = test_project(files: %{"lib/test/application.ex" => @application}) |> add_docs()

      application = content(app, "lib/test/application.ex")
      refute application =~ "@moduledoc false"
      assert application =~ ~r/@moduledoc "[^"]+"/
    end

    test "it leaves other @moduledoc false modules alone" do
      other = "defmodule Test.Other do\n  @moduledoc false\nend\n"

      test_project(files: %{"lib/test/other.ex" => other})
      |> add_docs()
      |> assert_unchanged("lib/test/other.ex")
    end

    test "it leaves @moduledoc false in a module nested in the application" do
      nested =
        String.replace(
          @application,
          "  @moduledoc false\n",
          ~s(  @moduledoc "Mine."\n\n  defmodule Inner do\n    @moduledoc false\n  end\n)
        )

      test_project(files: %{"lib/test/application.ex" => nested})
      |> add_docs()
      |> assert_unchanged("lib/test/application.ex")
    end

    test "it keeps a real application moduledoc" do
      documented = String.replace(@application, "@moduledoc false", ~s(@moduledoc "Mine."))

      test_project(files: %{"lib/test/application.ex" => documented})
      |> add_docs()
      |> assert_unchanged("lib/test/application.ex")
    end

    test "it says how to enable the check when credo isn't a dependency" do
      igniter = add_docs(test_project())

      refute Igniter.exists?(igniter, ".credo.exs")
      assert Enum.any?(igniter.notices, &(&1 =~ "Lxr.Credo.NoModuledocFalse" and &1 =~ "credo"))
    end

    test "it creates .credo.exs with the check when credo is a dependency" do
      igniter = add_docs(credo_project())

      assert credo_checks(igniter) == %{extra: [{Lxr.Credo.NoModuledocFalse, []}]}
      assert credo_runs?(credo_checks(igniter), Lxr.Credo.NoModuledocFalse)
      refute Enum.any?(igniter.notices, &(&1 =~ "Lxr.Credo.NoModuledocFalse"))
    end

    # What credo runs: its defaults merged with the project's checks.
    defp credo_runs?(checks, check) do
      base = %Credo.ConfigFile{checks: %{enabled: [{Credo.Check.Readability.Specs, []}]}}
      merged = Credo.ConfigFile.merge_checks(base, %Credo.ConfigFile{checks: checks})

      Keyword.has_key?(merged.enabled, check)
    end

    # `mix credo gen.config` writes `enabled:`, and credo ignores `extra:`
    # next to it.
    # The check only compiles when credo is loaded, so an LXR compiled
    # before credo was added lacks it and credo skips it as undefined.
    test "it recompiles LXR when credo is a dependency" do
      credo_project() |> add_docs() |> assert_has_task("deps.compile", ["lxr", "--force"])
    end

    test "it doesn't recompile LXR without credo" do
      refute {"deps.compile", ["lxr", "--force"]} in add_docs(test_project()).tasks
    end

    test "it adds the check to an existing enabled list" do
      credo_exs = """
      %{configs: [%{name: "default", checks: %{enabled: [{Credo.Check.Readability.ModuleDoc, []}], disabled: []}}]}
      """

      checks = credo_project(%{".credo.exs" => credo_exs}) |> add_docs() |> credo_checks()

      assert checks.enabled == [
               {Credo.Check.Readability.ModuleDoc, []},
               {Lxr.Credo.NoModuledocFalse, []}
             ]

      refute Map.has_key?(checks, :extra)
      assert credo_runs?(checks, Lxr.Credo.NoModuledocFalse)
    end

    test "it adds the check to extra when the checks map has no enabled list" do
      credo_exs = """
      %{configs: [%{name: "default", checks: %{disabled: [{Credo.Check.Readability.Specs, []}]}}]}
      """

      checks = credo_project(%{".credo.exs" => credo_exs}) |> add_docs() |> credo_checks()

      assert checks.extra == [{Lxr.Credo.NoModuledocFalse, []}]
      assert credo_runs?(checks, Lxr.Credo.NoModuledocFalse)
    end

    test "it appends the check to an existing extra list" do
      credo_exs = """
      %{configs: [%{name: "default", checks: %{extra: [{Credo.Check.Readability.Specs, []}]}}]}
      """

      checks = credo_project(%{".credo.exs" => credo_exs}) |> add_docs() |> credo_checks()

      assert checks.extra == [
               {Credo.Check.Readability.Specs, []},
               {Lxr.Credo.NoModuledocFalse, []}
             ]
    end

    test "it doesn't add the check twice" do
      credo_exs = """
      %{configs: [%{name: "default", checks: %{enabled: [#{@check}]}}]}
      """

      credo_project(%{".credo.exs" => credo_exs})
      |> add_docs()
      |> assert_unchanged(".credo.exs")
    end

    test "it keeps a list-form checks config and says what to add" do
      credo_exs = """
      %{configs: [%{name: "default", checks: [{Credo.Check.Readability.ModuleDoc, []}]}]}
      """

      igniter = credo_project(%{".credo.exs" => credo_exs}) |> add_docs()

      assert_unchanged(igniter, ".credo.exs")
      assert Enum.any?(igniter.notices, &(&1 =~ @check))
    end

    test "it adds the check to the config named default" do
      credo_exs = """
      %{
        configs: [
          %{name: "ci", checks: %{enabled: [{Credo.Check.Readability.Specs, []}]}},
          %{name: "default", checks: %{enabled: [{Credo.Check.Readability.ModuleDoc, []}]}}
        ]
      }
      """

      igniter = credo_project(%{".credo.exs" => credo_exs}) |> add_docs()
      {%{configs: [ci, default]}, _binding} = Code.eval_string(content(igniter, ".credo.exs"))

      assert ci.checks.enabled == [{Credo.Check.Readability.Specs, []}]

      assert default.checks.enabled == [
               {Credo.Check.Readability.ModuleDoc, []},
               {Lxr.Credo.NoModuledocFalse, []}
             ]
    end

    test "it adds the check to the first config when none is named default" do
      credo_exs = """
      %{configs: [%{name: "mine", checks: %{enabled: [{Credo.Check.Readability.Specs, []}]}}]}
      """

      checks = credo_project(%{".credo.exs" => credo_exs}) |> add_docs() |> credo_checks()

      assert checks.enabled == [
               {Credo.Check.Readability.Specs, []},
               {Lxr.Credo.NoModuledocFalse, []}
             ]
    end

    test "it keeps an enabled list built by code and says what to add" do
      credo_exs = """
      %{configs: [%{name: "default", checks: %{enabled: Enum.reverse([])}}]}
      """

      igniter = credo_project(%{".credo.exs" => credo_exs}) |> add_docs()

      assert_unchanged(igniter, ".credo.exs")
      assert Enum.any?(igniter.notices, &(&1 =~ @check))
    end

    test "it keeps a config without a checks key and says what to add" do
      credo_exs = ~s(%{configs: [%{name: "default", strict: true}]}\n)

      igniter = credo_project(%{".credo.exs" => credo_exs}) |> add_docs()

      assert_unchanged(igniter, ".credo.exs")
      assert Enum.any?(igniter.notices, &(&1 =~ @check))
    end

    test "it changes nothing when run a second time with credo" do
      credo_project(%{"lib/test/application.ex" => @application})
      |> add_docs()
      |> apply_igniter!()
      |> add_docs()
      |> assert_unchanged()
    end
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> add_docs()
    |> apply_igniter!()
    |> add_docs()
    |> assert_unchanged()
  end

  test "it is installed as a dev/test-only, non-runtime dependency" do
    info = Docs.info([], nil)

    assert info.only == [:dev, :test]
    assert info.dep_opts == [runtime: false]
  end

  test "its long docs include the example invocation" do
    assert Docs.Docs.long_doc() =~ Docs.Docs.example()
  end
end
