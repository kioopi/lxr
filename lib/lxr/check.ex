if Code.ensure_loaded?(Igniter) do
  defmodule Lxr.Check do
    @moduledoc """
    Sets up and extends a project's quality gates, which run on
    [ex_check](https://hexdocs.pm/ex_check).

    There are two gates, both mix aliases around `mix check`:

      * `mix precommit`: the full gate, run before a change counts as done.
        Every configured tool, in parallel, except the fast gate's
        stale-test tool.
      * `mix quick`: the fast gate, run often during development. Compiles,
        formats (fixing), runs credo and only the tests affected by changes
        (`mix test --stale`).

    `mix ci` delegates to `mix precommit`.

    Tools live in `.check.exs`. ex_check brings curated tools (formatter,
    ex_unit, credo, dialyzer, doctor, ex_doc, sobelow, usage_rules, …) that
    run as soon as their package is installed. LXR tasks add their own tools
    with `add_tool/2`, which never changes a tool that is already configured.
    """

    alias Igniter.Code.Common
    alias Igniter.Code.Keyword, as: CodeKeyword
    alias Igniter.Code.List, as: CodeList
    alias Igniter.Project.Deps
    alias Igniter.Project.TaskAliases

    @precommit "check --except ex_unit_stale"
    @quick "check --fix --only compiler --only formatter --only credo --only ex_unit_stale"

    # Tasks a generated precommit alias (e.g. Phoenix's) may use that the
    # curated ex_check tools already cover. Such an alias is replaced.
    @covered_tasks ~w(compile deps.unlock format test)

    @doc "The `mix check` invocation behind `mix precommit`."
    @spec precommit_command() :: String.t()
    def precommit_command, do: @precommit

    @doc "The `mix check` invocation behind `mix quick`."
    @spec quick_command() :: String.t()
    def quick_command, do: @quick

    @doc """
    Sets up ex_check and both gates in a project.

    Adds the `ex_check` dependency, the base tools both gates rely on, and
    the `precommit`, `quick` and `ci` aliases. An existing `precommit` alias
    is replaced only if all its steps are covered by ex_check's curated tools
    (like the one Phoenix generates); otherwise it is kept and a notice
    explains how to switch.
    """
    @spec setup(Igniter.t()) :: Igniter.t()
    def setup(igniter) do
      igniter
      |> Deps.add_dep({:ex_check, "~> 0.17", only: [:dev, :test], runtime: false},
        on_exists: :skip
      )
      # No --force (ex_check's default): Elixir reports warnings of
      # unchanged files too, and a full recompile on every run is slow.
      |> add_tool({:compiler, "mix compile --warnings-as-errors"})
      |> add_tool({:ex_unit_stale, "mix test --stale"})
      |> setup_precommit()
      |> TaskAliases.add_alias(:quick, [@quick], if_exists: :ignore)
      |> TaskAliases.add_alias(:ci, ["precommit"], if_exists: :ignore)
    end

    @doc """
    Adds `tool` to the `:tools` in `.check.exs`, creating the file if needed.

    `tool` is any ex_check tool tuple, e.g. `{:six, "mix six"}` or
    `{:six, "mix six", deps: [:ex_unit]}`. If a tool with the same name is
    already configured, in any form, it is left as it is.
    """
    @spec add_tool(Igniter.t(), tuple()) :: Igniter.t()
    def add_tool(igniter, tool) when is_tuple(tool) do
      name = elem(tool, 0)

      # A new file gets the tool directly; the updater only runs on existing ones.
      new_file = """
      # Tools for the quality gates `mix precommit` and `mix quick` (ex_check).
      # ex_check adds its curated tools on top; see `mix help check`.
      [tools: [#{source(tool)}]]
      """

      Igniter.create_or_update_elixir_file(igniter, ".check.exs", new_file, fn zipper ->
        # The value is only used when there is no :tools key yet.
        CodeKeyword.set_keyword_key(zipper, :tools, quoted([tool]), &add_to_tools(&1, name, tool))
      end)
    end

    defp add_to_tools(zipper, name, tool) do
      if CodeList.find_list_item_index(zipper, &(tool_name(&1) == name)) do
        {:ok, zipper}
      else
        CodeList.append_to_list(zipper, quoted(tool))
      end
    end

    # Parsed from source so tuples print as tuples, not as `key => value`.
    defp quoted(term), do: term |> source() |> Sourceror.parse_string!()

    # Elixir source for a term: trailing keyword options without brackets,
    # as people write them (`inspect/1` writes `[deps: [:ex_unit]]`).
    defp source(term), do: term |> Macro.escape() |> Macro.to_string()

    @doc """
    Returns the tool named `name` from `.check.exs`.

    `{:ok, tool}` for a configured tool, in any tuple shape (e.g.
    `{:ex_unit, "mix test", retry: "mix test --failed"}` or
    `{:ex_unit, false}`). `:dynamic` when the tool is configured with code
    that isn't a literal; that code is never run. `:error` when there is no
    such tool or no `.check.exs`.
    """
    @spec get_tool(Igniter.t(), atom()) :: {:ok, tuple()} | :dynamic | :error
    def get_tool(igniter, name) when is_atom(name) do
      with true <- Igniter.exists?(igniter, ".check.exs"),
           {:ok, zipper} <- check_exs(igniter),
           {:ok, tools} <- CodeKeyword.get_key(zipper, :tools),
           {:ok, tool} <- CodeList.move_to_list_item(tools, &(tool_name(&1) == name)) do
        literal_tool(tool.node)
      else
        _missing -> :error
      end
    end

    defp check_exs(igniter) do
      igniter
      |> Igniter.include_existing_file(".check.exs")
      |> Map.fetch!(:rewrite)
      |> Rewrite.source!(".check.exs")
      |> Rewrite.Source.get(:quoted)
      |> Sourceror.Zipper.zip()
      |> then(&{:ok, &1})
    end

    # Evaluates only what `Macro.quoted_literal?/1` accepts: no calls, no code.
    # sobelow_skip ["RCE.CodeModule"]
    defp literal_tool(node) do
      ast = node |> Sourceror.to_string() |> Code.string_to_quoted!()

      if Macro.quoted_literal?(ast) do
        {tool, _binding} = Code.eval_quoted(ast)
        {:ok, tool}
      else
        :dynamic
      end
    end

    defp tool_name(zipper), do: node_tool_name(zipper.node)

    # Two-element tuples can arrive wrapped in a block.
    defp node_tool_name(node) do
      case node do
        {:__block__, _, [{_, _} = tuple]} -> node_tool_name(tuple)
        {{:__block__, _, [name]}, _} when is_atom(name) -> name
        {:{}, _, [{:__block__, _, [name]} | _]} when is_atom(name) -> name
        _other -> nil
      end
    end

    defp setup_precommit(igniter) do
      case precommit_alias(igniter) do
        :missing -> TaskAliases.add_alias(igniter, :precommit, [@precommit])
        [@precommit] -> igniter
        steps -> if covered?(steps), do: replace_precommit(igniter), else: keep_precommit(igniter)
      end
    end

    defp replace_precommit(igniter) do
      TaskAliases.modify_existing_alias(igniter, :precommit, fn zipper ->
        {:ok, Common.replace_code(zipper, inspect([@precommit]))}
      end)
    end

    defp keep_precommit(igniter) do
      Igniter.add_notice(igniter, """
      Kept your custom `precommit` alias. LXR's gates run on ex_check:
      to switch, set `precommit: [#{inspect(@precommit)}]` and add your
      extra steps as tools in `.check.exs`.
      """)
    end

    defp covered?(steps) do
      is_list(steps) and
        Enum.all?(steps, fn step ->
          is_binary(step) and hd(String.split(step, " ", parts: 2)) in @covered_tasks
        end)
    end

    # The precommit alias in mix.exs as a list of its steps (:unknown for steps,
    # or a whole value, that aren't string literals), or :missing. Atom values
    # are skipped: `precommit: :test` is a preferred env, not an alias.
    defp precommit_alias(igniter) do
      {_ast, found} =
        igniter
        |> Igniter.include_existing_file("mix.exs")
        |> Map.fetch!(:rewrite)
        |> Rewrite.source!("mix.exs")
        |> Rewrite.Source.get(:quoted)
        |> Macro.prewalk(:missing, fn
          {{:__block__, _, [:precommit]}, {:__block__, _, [atom]}} = node, acc
          when is_atom(atom) ->
            {node, acc}

          {{:__block__, _, [:precommit]}, value} = node, :missing ->
            {node, literal(value)}

          node, acc ->
            {node, acc}
        end)

      found
    end

    defp literal({:__block__, _, [value]}) when is_binary(value), do: [value]

    defp literal({:__block__, _, [list]}) when is_list(list) do
      Enum.map(list, fn
        {:__block__, _, [value]} when is_binary(value) -> value
        _other -> :unknown
      end)
    end

    defp literal(_other), do: :unknown
  end
end
