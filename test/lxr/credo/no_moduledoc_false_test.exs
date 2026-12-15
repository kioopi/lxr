defmodule Lxr.Credo.NoModuledocFalseTest do
  use Credo.Test.Case

  alias Lxr.Credo.NoModuledocFalse

  test "reports a module that hides its docs with @moduledoc false" do
    """
    defmodule Hidden do
      @moduledoc false

      def run, do: :ok
    end
    """
    |> to_source_file()
    |> run_check(NoModuledocFalse)
    |> assert_issue(fn issue ->
      assert issue.line_no == 2
      assert issue.trigger == "@moduledoc"
    end)
  end

  test "reports every hidden module in a file, including nested ones" do
    """
    defmodule Outer do
      @moduledoc false

      defmodule Inner do
        @moduledoc false
      end
    end
    """
    |> to_source_file()
    |> run_check(NoModuledocFalse)
    |> assert_issues(fn issues -> assert length(issues) == 2 end)
  end

  test "accepts modules with a moduledoc" do
    """
    defmodule Documented do
      @moduledoc "Does things."
    end
    """
    |> to_source_file()
    |> run_check(NoModuledocFalse)
    |> refute_issues()
  end

  test "accepts @doc false on functions" do
    """
    defmodule Documented do
      @moduledoc "Does things."

      @doc false
      def internal, do: :ok
    end
    """
    |> to_source_file()
    |> run_check(NoModuledocFalse)
    |> refute_issues()
  end
end
