if Code.ensure_loaded?(Igniter) do
  defmodule Lxr.Precommit do
    @moduledoc """
    Manages the `precommit` mix alias, the single quality gate of a project.

    Every LXR task that adds a check goes through `add_step/2` instead of
    editing the alias itself. The helper keeps the steps in a fixed order (see
    `order/0`), so each tool's step lands in the same place whichever task
    installs it first.

    `add_step/2` also makes sure that:

      * `ci` exists as an alias that delegates to `precommit`, unless the
        project already defines its own `ci` alias
      * both aliases run in the `:test` environment (`cli[:preferred_envs]`)
    """

    alias Igniter.Code.Common
    alias Igniter.Code.List, as: CodeList
    alias Igniter.Project.MixProject
    alias Igniter.Project.TaskAliases

    # Task names in the order their steps should run. A step is ranked by its
    # task name, the first word of the step string.
    @order ~w(
      compile
      deps.unlock
      format
      test
      six
      crap
      credo
      doctor
      docs
      sobelow
      dialyzer
      ex_dna
      reach.check
      argus
    )

    @doc """
    Returns the task names known to LXR, in the order their steps run.

    Steps for tasks not in this list are appended to the end of the alias.
    """
    @spec order() :: [String.t()]
    def order, do: @order

    @doc """
    Adds `step` to the `precommit` alias at its canonical position.

    If the alias already contains a step for the same task, even with
    different arguments, the alias is left as it is. This keeps the task
    idempotent and respects arguments the user changed by hand.
    """
    @spec add_step(Igniter.t(), String.t()) :: Igniter.t()
    def add_step(igniter, step) when is_binary(step) do
      igniter
      |> TaskAliases.add_alias(:precommit, [step], if_exists: :ignore)
      |> TaskAliases.modify_existing_alias(:precommit, &insert_step(&1, step))
      |> TaskAliases.add_alias(:ci, ["precommit"], if_exists: :ignore)
      |> prefer_test_env(:precommit)
      |> prefer_test_env(:ci)
    end

    defp insert_step(zipper, step) do
      cond do
        CodeList.list?(zipper) -> insert_into_list(zipper, step)
        item_task_name(zipper) == task_name(step) -> {:ok, zipper}
        item_task_name(zipper) != nil -> {:ok, replace_with_list(zipper, step)}
        true -> :error
      end
    end

    # The alias is a single step string; turn it into an ordered list.
    defp replace_with_list(zipper, step) do
      {:__block__, _meta, [existing]} = zipper.node
      steps = Enum.sort_by([existing, step], &rank(task_name(&1)))

      Common.replace_code(zipper, inspect(steps))
    end

    defp insert_into_list(zipper, step) do
      name = task_name(step)

      if CodeList.find_list_item_index(zipper, &(item_task_name(&1) == name)) do
        {:ok, zipper}
      else
        rank = rank(name)

        case CodeList.move_to_list_item(zipper, &ranked_after?(&1, rank)) do
          {:ok, item} -> {:ok, Sourceror.Zipper.insert_left(item, string_node(step))}
          :error -> CodeList.append_to_list(zipper, step)
        end
      end
    end

    defp ranked_after?(node, rank) do
      case item_task_name(node) do
        nil -> false
        name -> rank(name) > rank
      end
    end

    defp item_task_name(zipper) do
      case zipper.node do
        {:__block__, _meta, [step]} when is_binary(step) -> task_name(step)
        _other -> nil
      end
    end

    defp task_name(step), do: step |> String.split(" ", parts: 2) |> hd()

    # Unknown tasks rank after every known one.
    defp rank(name), do: Enum.find_index(@order, &(&1 == name)) || length(@order)

    defp string_node(step), do: {:__block__, [delimiter: "\""], [step]}

    defp prefer_test_env(igniter, alias_name) do
      MixProject.update(igniter, :cli, [:preferred_envs, alias_name], fn
        nil -> {:ok, {:code, :test}}
        zipper -> {:ok, zipper}
      end)
    end
  end
end
