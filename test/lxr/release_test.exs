defmodule Lxr.ReleaseTest do
  use ExUnit.Case, async: true

  describe "git_cliff_version/0" do
    test "matches the pin in LXR's mise.toml" do
      assert File.read!("mise.toml") =~ ~s(git-cliff = "#{Lxr.Release.git_cliff_version()}")
    end
  end
end
