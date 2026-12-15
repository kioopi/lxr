if Code.ensure_loaded?(Credo.Check) do
  defmodule Lxr.Credo.NoModuledocFalse do
    @moduledoc """
    Credo check that forbids `@moduledoc false`.

    In LXR projects every module has a moduledoc, internal ones included.
    Modules that are not public API keep their moduledoc, so it is still
    readable with `h/1` in IEx, and are excluded from the published docs in
    `mix.exs` instead.

    Doctor counts `@moduledoc false` as documented, so this check closes that
    gap. `@doc false` on functions stays allowed.

    Enable it in `.credo.exs`:

        checks: %{extra: [{Lxr.Credo.NoModuledocFalse, []}]}
    """

    use Credo.Check,
      id: "LXR001",
      base_priority: :high,
      category: :readability,
      explanations: [
        check: """
        Every module needs a moduledoc, internal ones included.

        Instead of hiding a module with `@moduledoc false`, describe what it
        does and exclude it from the published docs in `mix.exs`, for example
        with ex_doc's `filter_modules` option.
        """
      ]

    @impl Credo.Check
    def run(%SourceFile{} = source_file, params) do
      issue_meta = IssueMeta.for(source_file, params)

      Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
    end

    defp traverse({:@, meta, [{:moduledoc, _, [false]}]} = ast, issues, issue_meta) do
      {ast, [issue_for(issue_meta, meta[:line]) | issues]}
    end

    defp traverse(ast, issues, _issue_meta), do: {ast, issues}

    defp issue_for(issue_meta, line_no) do
      format_issue(issue_meta,
        message: "Modules need a moduledoc; exclude internal modules from the docs instead.",
        trigger: "@moduledoc",
        line_no: line_no
      )
    end
  end
end
