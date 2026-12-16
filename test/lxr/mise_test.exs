defmodule Lxr.MiseTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  defp pin(files) do
    [files: files]
    |> test_project()
    |> Lxr.Mise.pin_tool("committed", "1.1.12")
  end

  test "creates mise.toml with the pin" do
    pin(%{})
    |> assert_creates("mise.toml", """
    [tools]
    committed = "1.1.12"
    """)
  end

  test "adds the pin to an existing [tools] table, keeping the rest" do
    igniter = pin(%{"mise.toml" => "# Tools\n[tools]\nelixir = \"1.20\"\n\n[env]\nX = \"1\"\n"})

    assert content(igniter, "mise.toml") ==
             "# Tools\n[tools]\ncommitted = \"1.1.12\"\nelixir = \"1.20\"\n\n[env]\nX = \"1\"\n"
  end

  test "adds a [tools] table to a file without one" do
    igniter = pin(%{"mise.toml" => "[env]\nX = \"1\"\n"})

    assert content(igniter, "mise.toml") ==
             "[env]\nX = \"1\"\n\n[tools]\ncommitted = \"1.1.12\"\n"
  end

  test "keeps an existing pin of the tool, whatever its version" do
    pin(%{"mise.toml" => "[tools]\ncommitted = \"1.0.0\"\n"})
    |> assert_unchanged("mise.toml")
  end

  test "does not mistake a pin in another table for the tool's" do
    igniter = pin(%{"mise.toml" => "[env]\ncommitted = \"x\"\n"})

    assert content(igniter, "mise.toml") =~ "[tools]\ncommitted = \"1.1.12\"\n"
  end

  test "changes nothing when run twice" do
    pin(%{"mise.toml" => "[tools]\nelixir = \"1.20\"\n"})
    |> apply_igniter!()
    |> Lxr.Mise.pin_tool("committed", "1.1.12")
    |> assert_unchanged()
  end

  describe "add_task/3" do
    defp add_task(files, name \\ "release") do
      [files: files]
      |> test_project()
      |> Lxr.Mise.add_task(name, ~s(file = "deps/lxr/priv/release"))
    end

    test "creates mise.toml with the task" do
      add_task(%{})
      |> assert_creates("mise.toml", """
      [tasks.release]
      file = "deps/lxr/priv/release"
      """)
    end

    test "appends the task to an existing file, keeping its content" do
      igniter = add_task(%{"mise.toml" => "# Tools\n[tools]\nelixir = \"1.20\"\n"})

      assert content(igniter, "mise.toml") ==
               "# Tools\n[tools]\nelixir = \"1.20\"\n\n[tasks.release]\nfile = \"deps/lxr/priv/release\"\n"
    end

    test "leaves an existing task of that name alone" do
      add_task(%{"mise.toml" => "[tasks.release]\nrun = \"./my-release\"\n"})
      |> assert_unchanged("mise.toml")
    end

    test "recognises a quoted table name" do
      add_task(%{"mise.toml" => "[tasks.\"release\"]\nrun = \"./my-release\"\n"})
      |> assert_unchanged("mise.toml")
    end

    test "has_task?/2 is false in a project without mise.toml" do
      refute Lxr.Mise.has_task?(test_project(), "release")
    end

    test "has_task?/2 sees a task added to the project" do
      assert add_task(%{}) |> Lxr.Mise.has_task?("release")
    end

    test "quotes a name with a colon" do
      add_task(%{}, "release:check")
      |> assert_creates("mise.toml", """
      [tasks."release:check"]
      file = "deps/lxr/priv/release"
      """)
    end
  end
end
