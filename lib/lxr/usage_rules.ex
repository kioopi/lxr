if Code.ensure_loaded?(Igniter) do
  defmodule Lxr.UsageRules do
    @moduledoc """
    Sets up [usage_rules](https://hexdocs.pm/usage_rules) in a project, so
    that LXR's agent rules and skills reach it.

    `setup/1` adds the `usage_rules` dependency and a `usage_rules:` config in
    `project/0` of `mix.exs`. `mix usage_rules.sync` then writes LXR's rules
    into `AGENTS.md` and copies LXR's skills into `.claude/skills/`. Once
    usage_rules is installed, ex_check runs `mix usage_rules.sync --check` in
    `mix precommit`, so a project notices when an LXR update changed them.

    LXR's entry is `{:lxr, sub_rules: []}`: its main rules, and only the
    sub-rules that the tasks installing the matching tools add with
    `add_sub_rules/2`.

    Like `Lxr.Check`, it only adds: a config value a project already has is
    never changed or removed.
    """

    alias Igniter.Code.Common
    require Common
    alias Igniter.Code.Function
    alias Igniter.Code.Keyword, as: CodeKeyword
    alias Igniter.Code.List, as: CodeList
    alias Igniter.Project.Deps
    alias Igniter.Project.MixProject
    alias Sourceror.Zipper

    @lxr_entry "{:lxr, sub_rules: []}"
    @agents_md "AGENTS.md"

    @doc """
    Sets up usage_rules with LXR's rules and skills.

    A project without a `usage_rules:` config gets one that writes into
    `AGENTS.md`. An existing config gains LXR's entry and LXR's skills, and
    keeps everything else, including its `file:`. A config that already
    lists LXR in any form, or uses `usage_rules: :all`, keeps its rules.
    """
    @spec setup(Igniter.t()) :: Igniter.t()
    def setup(igniter) do
      igniter = include_agents_md(igniter)
      config = new_config(igniter)

      igniter
      |> Deps.add_dep({:usage_rules, "~> 1.3", only: [:dev, :test], runtime: false},
        on_exists: :skip
      )
      |> MixProject.update(:project, [:usage_rules], fn
        nil -> {:ok, {:code, config}}
        zipper -> {:ok, zipper}
      end)
      |> MixProject.update(:project, [:usage_rules, :usage_rules], &add_lxr_entry/1)
      |> MixProject.update(:project, [:usage_rules, :skills, :package_skills], &add_lxr_skills/1)
      |> include_agents_md_in_claude_md()
    end

    # Claude Code reads CLAUDE.md, not AGENTS.md: point it there, unless the
    # rules go into another file.
    defp include_agents_md_in_claude_md(igniter) do
      if rules_file(igniter) == @agents_md do
        Igniter.create_or_update_file(igniter, "CLAUDE.md", "@AGENTS.md\n", &prepend_include/1)
      else
        igniter
      end
    end

    defp prepend_include(source) do
      content = Rewrite.Source.get(source, :content)

      if "@AGENTS.md" in String.split(content, "\n"),
        do: source,
        else: Rewrite.Source.update(source, :content, "@AGENTS.md\n\n" <> content)
    end

    # The literal `file:` of the usage_rules config in mix.exs, following a
    # call to a private config function; nil if there is none.
    defp rules_file(igniter) do
      zipper =
        igniter.rewrite
        |> Rewrite.source!("mix.exs")
        |> Rewrite.Source.get(:quoted)
        |> Zipper.zip()

      with {:ok, config} <- move_to_config(zipper),
           {:ok, file} <- CodeKeyword.get_key(config, :file),
           {:ok, file} <- Common.expand_literal(file) do
        file
      else
        _none -> nil
      end
    end

    # The usage_rules config in project/0, following a call to a private
    # config function. Never creates anything.
    defp move_to_config(zipper) do
      with {:ok, project} <- Function.move_to_def(zipper, :project, 0),
           {:ok, config} <- CodeKeyword.get_key(project, :usage_rules) do
        {:ok, resolve_local_call(config)}
      end
    end

    defp resolve_local_call(zipper) do
      with {:ok, {name, 0}} <- Function.get_local_function_call(zipper),
           {:ok, module} <-
             Common.move_upwards(zipper, &Common.node_matches_pattern?(&1, {:defmodule, _, _})),
           {:ok, body} <- Function.move_to_defp(module, name, 0) do
        body
      else
        _not_a_call -> zipper
      end
    end

    @doc """
    Adds LXR sub-rules (e.g. `"phoenix"` for LXR's `usage-rules/phoenix.md`)
    to the project's LXR entry, `{:lxr, sub_rules: [...]}`.

    Tasks that install a tool call this for the matching sub-rule. Names
    already listed are skipped. A project without such an entry (no config,
    a bare `:lxr`, `"lxr:…"` entries, `usage_rules: :all`) chose its LXR
    rules itself, and nothing changes.
    """
    @spec add_sub_rules(Igniter.t(), [String.t()]) :: Igniter.t()
    def add_sub_rules(igniter, names) do
      Igniter.update_elixir_file(igniter, "mix.exs", fn zipper ->
        with {:ok, config} <- move_to_config(zipper),
             {:ok, rules} <- CodeKeyword.get_key(config, :usage_rules),
             {:ok, entry} <- CodeList.move_to_list_item(rules, &lxr_entry_with_options?/1),
             {:ok, sub_rules} <- entry |> entry_options() |> CodeKeyword.get_key(:sub_rules),
             true <- CodeList.list?(sub_rules) do
          append_missing(sub_rules, names)
        else
          _no_lxr_entry -> {:ok, zipper}
        end
      end)
    end

    defp lxr_entry_with_options?(zipper) do
      match?({key, _opts} when key == :lxr, literal_key(zipper))
    end

    defp literal_key(zipper) do
      case literal(Zipper.node(zipper)) do
        {key, opts} -> {literal(key), opts}
        other -> other
      end
    end

    # The options list of a `{:lxr, opts}` item.
    defp entry_options(entry) do
      entry |> Common.maybe_move_to_single_child_block() |> Zipper.down() |> Zipper.right()
    end

    defp append_missing(list, names) do
      Enum.reduce_while(names, {:ok, list}, fn name, {:ok, list} ->
        if CodeList.find_list_item_index(list, &(literal(Zipper.node(&1)) == name)) do
          {:cont, {:ok, list}}
        else
          {:cont, CodeList.append_to_list(list, name)}
        end
      end)
    end

    # A new config keeps every section AGENTS.md already has, so the first
    # sync removes nothing (Phoenix generates an AGENTS.md with its rules).
    defp new_config(igniter) do
      # LXR first, then packages in the order AGENTS.md has them.
      sections = [{"lxr", nil} | existing_sections(igniter)]
      groups = Enum.group_by(sections, &elem(&1, 0), &elem(&1, 1))

      entries =
        sections
        |> Enum.map(&elem(&1, 0))
        |> Enum.uniq()
        |> Enum.map_join(", ", &entry({&1, groups[&1]}))

      """
      [
        file: "AGENTS.md",
        usage_rules: [#{entries}],
        skills: [package_skills: [:lxr]]
      ]
      """
    end

    # One entry per package, naming exactly the sections it had: a bare
    # `:pkg` would pull in all its sub-rules, and `"pkg:sub"` entries next to
    # each other would each repeat its main rules. LXR's main rules are
    # always included.
    defp entry({"lxr", subs}), do: "{:lxr, sub_rules: #{inspect(Enum.reject(subs, &is_nil/1))}}"

    defp entry({pkg, subs}) do
      sub_rules = inspect(Enum.reject(subs, &is_nil/1))

      if nil in subs,
        do: "{:#{pkg}, sub_rules: #{sub_rules}}",
        else: "{:#{pkg}, main: false, sub_rules: #{sub_rules}}"
    end

    defp include_agents_md(igniter) do
      if Igniter.exists?(igniter, @agents_md),
        do: Igniter.include_existing_file(igniter, @agents_md),
        else: igniter
    end

    # The sections between AGENTS.md's usage-rules markers that sync can
    # resolve, as `{pkg, sub}` (`sub` is nil for a package's main rules).
    defp existing_sections(igniter) do
      with true <- Rewrite.has_source?(igniter.rewrite, @agents_md),
           content =
             igniter.rewrite |> Rewrite.source!(@agents_md) |> Rewrite.Source.get(:content),
           [_before, rest] <- String.split(content, "<!-- usage-rules-start -->", parts: 2),
           [section, _after] <- String.split(rest, "<!-- usage-rules-end -->", parts: 2) do
        section
        |> section_names()
        |> Enum.map(&split_name/1)
        |> Enum.filter(&resolvable?(igniter, &1))
      else
        _no_sections -> []
      end
    end

    # Top-level section names only: after a section's start marker, skip to
    # its end marker, so markers quoted inside its text are never seen.
    defp section_names(text) do
      case Regex.run(~r/<!-- (\S+)-start -->/, text, return: :index, capture: :all) do
        [{start, length}, {name_start, name_length}] ->
          name = binary_part(text, name_start, name_length)
          rest = binary_slice(text, (start + length)..-1//1)

          case String.split(rest, "<!-- #{name}-end -->", parts: 2) do
            [_body, after_end] -> [name | section_names(after_end)]
            [_unterminated] -> [name]
          end

        nil ->
          []
      end
    end

    defp split_name(name) do
      case String.split(name, ":", parts: 2) do
        [pkg] -> {pkg, nil}
        [pkg, sub] -> {pkg, sub}
      end
    end

    # Sync only resolves rules of top-level dependencies. usage_rules and LXR
    # are top-level once installed, but not fetched yet when this runs.
    defp resolvable?(_igniter, {pkg, _sub}) when pkg in ["usage_rules", "lxr"], do: true

    # Package names come from the project's own usage_rules config, at dev
    # time; there are only ever a handful of them.
    # sobelow_skip ["DOS.StringToAtom"]
    defp resolvable?(igniter, {pkg, sub}) do
      file = if sub, do: "deps/#{pkg}/usage-rules/#{sub}.md", else: "deps/#{pkg}/usage-rules.md"
      Deps.has_dep?(igniter, String.to_atom(pkg)) and Igniter.exists?(igniter, file)
    end

    defp add_lxr_entry(nil), do: {:ok, {:code, "[#{@lxr_entry}]"}}

    defp add_lxr_entry(zipper) do
      if CodeList.list?(zipper) and is_nil(CodeList.find_list_item_index(zipper, &lxr_entry?/1)) do
        CodeList.append_to_list(zipper, Sourceror.parse_string!(@lxr_entry))
      else
        {:ok, zipper}
      end
    end

    defp add_lxr_skills(nil), do: {:ok, {:code, "[:lxr]"}}

    defp add_lxr_skills(zipper) do
      if CodeList.list?(zipper) and
           is_nil(CodeList.find_list_item_index(zipper, &(atom(&1) == :lxr))) do
        CodeList.append_to_list(zipper, :lxr)
      else
        {:ok, zipper}
      end
    end

    # Any form of an LXR entry: `:lxr`, `"lxr"`, `"lxr:sub"`, `{:lxr, opts}`.
    defp lxr_entry?(zipper) do
      case literal(Zipper.node(zipper)) do
        :lxr -> true
        "lxr" -> true
        "lxr:" <> _sub -> true
        {key, _opts} -> literal(key) == :lxr
        _other -> false
      end
    end

    defp atom(zipper) do
      case literal(Zipper.node(zipper)) do
        atom when is_atom(atom) -> atom
        _other -> nil
      end
    end

    # Sourceror wraps literals in a block; list items may come either way.
    defp literal({:__block__, _meta, [value]}), do: value
    defp literal(value), do: value
  end
end
