defmodule LxrTest do
  use ExUnit.Case
  doctest Lxr

  test "greets the world" do
    assert Lxr.hello() == :world
  end
end
