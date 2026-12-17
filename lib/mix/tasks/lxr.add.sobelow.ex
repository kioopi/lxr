defmodule Mix.Tasks.Lxr.Add.Sobelow.Docs do
  @moduledoc """
  Documentation strings for `mix lxr.add.sobelow`.

  They live in their own module so that the task's docs are available even
  when Igniter is not installed and the fallback task is compiled instead.
  """

  @doc "One-line summary shown by `mix help`."
  @spec short_doc() :: String.t()
  def short_doc do
    "Adds sobelow's security checks to the gates"
  end

  @doc "An example invocation of the task."
  @spec example() :: String.t()
  def example do
    "mix lxr.add.sobelow"
  end

  @doc "Full task documentation, used as the task's moduledoc."
  @spec long_doc() :: String.t()
  def long_doc do
    """
    #{short_doc()}

    Installs [sobelow](https://hex.pm/packages/sobelow), a static security
    analysis for Elixir and Phoenix, and runs it in the quality gates as
    `mix sobelow --exit --skip --private`:

      * `--exit`: every finding fails the gate, whatever its confidence.
      * `--skip`: a finding is accepted with a `# sobelow_skip ["<Check>"]`
        comment above the function (or router pipeline), next to a comment
        saying why it is safe. There is no project-wide ignore list.
      * `--private`: no check for a newer sobelow version, so the gate
        doesn't need the network.

    In a Phoenix app sobelow checks the router (CSRF, security headers,
    Content-Security-Policy), templates (XSS), redirects and config
    secrets. Everywhere it checks for code execution, `String.to_atom`,
    `System.cmd`, path traversal and SQL injection.

    ## Phoenix projects

    A fresh Phoenix project sets no Content-Security-Policy, which sobelow
    reports (`Config.CSP`, high confidence) for every pipeline with
    `plug :put_secure_browser_headers`. Each such pipeline (`:browser` in a
    fresh project) gets a skip comment, so the gate passes:

    ```elixir
    # No Content-Security-Policy yet; see `mix help lxr.add.sobelow`.
    # sobelow_skip ["Config.CSP"]
    pipeline :browser do
    ```

    A real CSP has to allow the root layout's inline script (with a nonce
    or a hash); set one with `put_secure_browser_headers` and remove the
    comment. A pipeline that already sets a literal CSP (directly or
    through a module attribute), or skips `Config.CSP` or `Config`, is left
    alone. Without a router, a notice shows the lines to add.

    ## Projects without Phoenix

    `.sobelow-conf` sets `router: :none`, so sobelow doesn't warn that it
    can't find a router.

    ## Re-running

    It is safe to run again: an existing sobelow dependency, `:sobelow`
    tool in `.check.exs` and `.sobelow-conf` are kept, and the router
    comment is added only once.

    ## Example

    ```sh
    #{example()}
    ```
    """
  end
end

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Lxr.Add.Sobelow do
    @shortdoc "#{__MODULE__.Docs.short_doc()}"

    @moduledoc __MODULE__.Docs.long_doc()

    use Igniter.Mix.Task

    alias Igniter.Libs.Phoenix
    alias Igniter.Project.Deps

    @skip [
      "# No Content-Security-Policy yet; see `mix help lxr.add.sobelow`.",
      ~s(# sobelow_skip ["Config.CSP"])
    ]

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
      |> Deps.add_dep({:sobelow, "~> 0.20", only: [:dev, :test], runtime: false},
        on_exists: :skip
      )
      |> Lxr.Check.add_tool({:sobelow, "mix sobelow --exit --skip --private"})
      |> configure()
    end

    defp configure(igniter) do
      if Deps.has_dep?(igniter, :phoenix),
        do: skip_csp(igniter),
        else: create_unless_exists(igniter, ".sobelow-conf", "[router: :none]\n")
    end

    # A fresh Phoenix project has no Content-Security-Policy, which sobelow
    # reports with high confidence. Each pipeline sobelow would report gets a
    # visible skip comment until the project sets a CSP.
    defp skip_csp(igniter) do
      case Phoenix.list_routers(igniter) do
        {igniter, []} ->
          csp_notice(igniter)

        {igniter, routers} ->
          routers
          |> Enum.map(&router_path(igniter, &1))
          |> Enum.uniq()
          |> Enum.reduce(
            igniter,
            &Igniter.update_file(&2, &1, fn source -> skip_csp_in(source) end)
          )
      end
    end

    defp router_path(igniter, router) do
      {_igniter, source, _zipper} = Igniter.Project.Module.find_module!(igniter, router)
      Rewrite.Source.get(source, :path)
    end

    # Works on the file's text, parsed as plain Elixir AST, so line numbers
    # and comments match the content the comment is inserted into.
    defp skip_csp_in(source) do
      content = Rewrite.Source.get(source, :content)
      {ast, comments} = Code.string_to_quoted_with_comments!(content, columns: true)
      attrs = module_attrs(ast)
      comments = Map.new(comments, &{&1.line, &1.text})

      case Enum.filter(pipelines(ast), &(missing_csp?(&1, attrs) and not skipped?(&1, comments))) do
        [] -> source
        targets -> Rewrite.Source.update(source, :content, insert_skips(content, targets))
      end
    end

    defp pipelines(ast) do
      {_ast, pipelines} =
        Macro.prewalk(ast, [], fn
          {:pipeline, _meta, [_name, [do: _block]]} = pipeline, acc ->
            {pipeline, [pipeline | acc]}

          node, acc ->
            {node, acc}
        end)

      pipelines
    end

    defp module_attrs(ast) do
      {_ast, attrs} =
        Macro.prewalk(ast, %{}, fn
          {:@, _, [{name, _, [{:%{}, _, pairs}]}]} = node, acc ->
            {node, Map.put(acc, name, pairs)}

          node, acc ->
            {node, acc}
        end)

      attrs
    end

    # sobelow's rule (Sobelow.Config.CSP): a pipeline with the
    # `put_secure_browser_headers` plug is reported unless the plug sets a
    # literal, non-empty `content-security-policy`, directly or through a
    # module attribute.
    defp missing_csp?({:pipeline, _meta, [_name, [do: block]]}, attrs) do
      case Enum.find(plugs(block), &match?({:plug, _, [:put_secure_browser_headers | _]}, &1)) do
        nil ->
          false

        {:plug, _, [_plug]} ->
          true

        {:plug, _, [_plug, {:%{}, _, headers}]} ->
          csp_missing?(headers)

        {:plug, _, [_plug, {:@, _, [{name, _, ctx}]}]} when is_atom(ctx) ->
          csp_missing?(attrs[name])

        {:plug, _, [_plug, _dynamic]} ->
          true
      end
    end

    defp plugs({:__block__, _meta, plugs}), do: plugs
    defp plugs(plug), do: [plug]

    defp csp_missing?(nil), do: true

    defp csp_missing?(headers) do
      case Enum.find(headers, &csp_header?/1) do
        {_key, value} when is_binary(value) -> String.trim(value) == ""
        _missing_or_dynamic -> true
      end
    end

    defp csp_header?({key, _value}) when is_binary(key),
      do: String.downcase(key) == "content-security-policy"

    defp csp_header?(_pair), do: false

    # A `sobelow_skip` for `Config.CSP` (or all of `Config`) in the comment
    # block right above the pipeline. sobelow merges consecutive skip
    # comments, so a skip for other checks doesn't count.
    defp skipped?({:pipeline, meta, _args}, comments) do
      (meta[:line] - 1)
      |> Stream.iterate(&(&1 - 1))
      |> Stream.map(&comments[&1])
      |> Enum.take_while(& &1)
      |> Enum.any?(&skips_csp?/1)
    end

    defp skips_csp?(text) do
      text =~ ~r/^#\s*sobelow_skip\s*\[/ and
        ~r/"([^"]+)"/
        |> Regex.scan(text, capture: :all_but_first)
        |> List.flatten()
        |> Enum.any?(&(&1 in ["Config.CSP", "Config"]))
    end

    # Bottom-up, so earlier insertions don't move the later lines.
    defp insert_skips(content, pipelines) do
      pipelines
      |> Enum.map(fn {:pipeline, meta, _args} -> {meta[:line], meta[:column]} end)
      |> Enum.sort(:desc)
      |> Enum.reduce(String.split(content, "\n"), fn {line, column}, lines ->
        indent = String.duplicate(" ", column - 1)

        List.insert_at(lines, line - 1, Enum.map(@skip, &(indent <> &1)))
        |> List.flatten()
      end)
      |> Enum.join("\n")
    end

    defp csp_notice(igniter) do
      Igniter.add_notice(igniter, """
      sobelow reports a missing Content-Security-Policy in pipelines that use
      `plug :put_secure_browser_headers`. No Phoenix router was found, so
      nothing was skipped. Until the project sets a CSP, put these lines
      above each such pipeline:

      #{Enum.join(@skip, "\n")}
      """)
    end

    # `create_new_file/4` with `on_exists: :skip` still overwrites a file that
    # exists on disk but wasn't read into the igniter yet.
    defp create_unless_exists(igniter, path, content) do
      if Igniter.exists?(igniter, path),
        do: igniter,
        else: Igniter.create_new_file(igniter, path, content)
    end
  end
else
  defmodule Mix.Tasks.Lxr.Add.Sobelow do
    @shortdoc "#{__MODULE__.Docs.short_doc()} | Install `igniter` to use"

    @moduledoc __MODULE__.Docs.long_doc()

    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.shell().error("""
      The task 'lxr.add.sobelow' requires igniter. Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter/readme.html#installation
      """)

      exit({:shutdown, 1})
    end
  end
end
