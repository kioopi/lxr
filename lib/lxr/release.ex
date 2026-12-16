defmodule Lxr.Release do
  @moduledoc """
  LXR's shared release flow, which libraries opt into with
  `mix lxr.gen.release`.

  The release itself is a shell script, `priv/release`, which projects run
  as `mise run release <version>`. It bumps the version in `mix.exs`, regenerates
  `CHANGELOG.md` with [git-cliff](https://git-cliff.org) (rules in
  `priv/cliff.toml`), runs `mix ci`, then tags and pushes. This module holds
  what the Elixir side needs to know about it.
  """

  @git_cliff_version "2.14.2"

  @doc "The git-cliff version projects with the release task pin in their `mise.toml`."
  @spec git_cliff_version() :: String.t()
  def git_cliff_version, do: @git_cliff_version
end
