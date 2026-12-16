if Code.ensure_loaded?(Igniter) do
  defmodule Lxr.Mise do
    @moduledoc """
    Edits a project's `mise.toml`, where its tool versions are pinned.

    Edits are plain text, so comments and formatting stay as they are, and
    they only add what is missing: a pin that is already there is never
    changed.
    """

    @path "mise.toml"

    @doc """
    Pins `tool` at `version` in the `[tools]` table of `mise.toml`.

    Creates the file or the table if needed. If the table already pins
    `tool`, at any version, nothing changes.
    """
    @spec pin_tool(Igniter.t(), String.t(), String.t()) :: Igniter.t()
    def pin_tool(igniter, tool, version) do
      line = ~s(#{tool} = "#{version}")

      Igniter.create_or_update_file(igniter, @path, "[tools]\n#{line}\n", fn source ->
        content = Rewrite.Source.get(source, :content)
        Rewrite.Source.update(source, :content, pin(content, tool, line))
      end)
    end

    @doc """
    Adds the task `name` to `mise.toml`, as a `[tasks.<name>]` table with
    `body` as its contents.

    Creates the file if needed. If the file already defines a task called
    `name`, nothing changes. Names with a `:` are quoted in the table header.
    """
    @spec add_task(Igniter.t(), String.t(), String.t()) :: Igniter.t()
    def add_task(igniter, name, body) do
      table = "[tasks.#{toml_key(name)}]\n#{String.trim_trailing(body, "\n")}\n"

      Igniter.create_or_update_file(igniter, @path, table, fn source ->
        content = Rewrite.Source.get(source, :content)

        if has_task?(content, name),
          do: source,
          else:
            Rewrite.Source.update(
              source,
              :content,
              String.trim_trailing(content, "\n") <> "\n\n" <> table
            )
      end)
    end

    @doc "Whether `mise.toml` defines a task called `name`."
    @spec has_task?(Igniter.t() | String.t(), String.t()) :: boolean()
    def has_task?(%Igniter{} = igniter, name) do
      igniter = Igniter.include_existing_file(igniter, @path)

      case Rewrite.source(igniter.rewrite, @path) do
        {:ok, source} -> has_task?(Rewrite.Source.get(source, :content), name)
        _ -> false
      end
    end

    def has_task?(content, name) when is_binary(content) do
      header = ~r/^\s*\[tasks\.(?:"#{Regex.escape(name)}"|#{Regex.escape(name)})\]\s*$/m
      Regex.match?(header, content)
    end

    defp toml_key(name) do
      if Regex.match?(~r/^[A-Za-z0-9_-]+$/, name), do: name, else: ~s("#{name}")
    end

    defp pin(content, tool, line) do
      lines = String.split(content, "\n")

      case Enum.find_index(lines, &(String.trim(&1) == "[tools]")) do
        nil ->
          String.trim_trailing(content, "\n") <> "\n\n[tools]\n#{line}\n"

        header ->
          if pinned?(lines, header, tool),
            do: content,
            else: lines |> List.insert_at(header + 1, line) |> Enum.join("\n")
      end
    end

    defp pinned?(lines, header, tool) do
      key = ~r/^\s*"?#{Regex.escape(tool)}"?\s*=/

      lines
      |> Enum.drop(header + 1)
      |> Enum.take_while(&(not String.starts_with?(String.trim(&1), "[")))
      |> Enum.any?(&Regex.match?(key, &1))
    end
  end
end
