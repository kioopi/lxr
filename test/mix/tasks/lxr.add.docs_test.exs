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

    test "it adds no doctor tool to .check.exs" do
      names = add_docs(test_project()) |> tools() |> Enum.map(&elem(&1, 0))

      refute :doctor in names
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
